"""Train and evaluate the local luma restoration network. No downloaded dataset.

Use OPENBLAS_NUM_THREADS=1 python3 scripts/ai-detail/train.py --export
with NumPy, SciPy and FFmpeg (libx264 and libx265). Without --export the
script evaluates the checked-in weights on the held-out clips only.
"""
import argparse
from pathlib import Path
import re
import subprocess

import numpy as np
from scipy.ndimage import gaussian_filter

HEADER = Path(__file__).resolve().parents[2] / 'App/Streaming/AIDetailWeights.h'
H, W = 144, 256


def scene(seed):
    # Analytic geometry, fine texture, slanted edges and thin HUD-like marks.
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[:H * 2, :W * 2] / 2
    canvas = np.full(x.shape, rng.uniform(.12, .88))
    for period in [7, 19, 98]:
        angle = rng.uniform(0, np.pi)
        canvas += rng.uniform(.01, .1) * np.sin(
            (np.cos(angle) * x + np.sin(angle) * y) * (2 * np.pi / period))
    canvas += gaussian_filter(rng.normal(0, .08, canvas.shape), rng.uniform(.6, 2))
    for k in range(50):
        a = 0 if k % 3 == 0 else rng.uniform(0, np.pi)
        u, v = x - rng.uniform(0, W), y - rng.uniform(0, H)
        w = rng.uniform(2, 32)
        h = rng.uniform(.4, 2 if k % 2 else 20)
        if k % 5:
            mask = ((abs(u * np.cos(a) + v * np.sin(a)) < w)
                    & (abs(v * np.cos(a) - u * np.sin(a)) < h))
        else:
            mask = abs(np.sqrt(u * u + v * v) - w) < h
        canvas[mask] = rng.random()
    # Downsample the clean reference with 2x2 area integration.
    return canvas.clip(0, 1).reshape(H, 2, W, 2).mean(axis=(1, 3))


def transcode(frames, codec, crf):
    # Keep Y' in legal video range. Neutral chroma, no RGB round trip.
    yuv = np.full((len(frames), H * 3 // 2, W), 128, np.uint8)
    yuv[:, :H] = (frames * 219 + 16).round()
    ff = ['ffmpeg', '-hide_banner', '-loglevel', 'error', '-threads', '1']
    encoder = ff + ['-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-s', f'{W}x{H}',
                    '-i', '-', '-c:v', 'libx' + codec, '-preset', 'fast',
                    '-threads', '1', '-crf', str(crf)]
    if codec == '265':
        encoder += ['-x265-params', 'pools=none:frame-threads=1:log-level=error']
    stream = subprocess.run(encoder + ['-f', 'hevc' if codec == '265' else 'h264', '-'],
                            input=yuv.tobytes(), check=True, stdout=subprocess.PIPE)
    decoded = subprocess.run(ff + ['-i', '-', '-pix_fmt', 'yuv420p', '-f', 'rawvideo', '-'],
                             input=stream.stdout, check=True, stdout=subprocess.PIPE)
    y = np.frombuffer(decoded.stdout, np.uint8).reshape(yuv.shape)[:, :H]
    return (y.astype(np.float32) - 16) / 219


def samples(seed, sigma, codec, crf, length):
    # Moving sequence. Test scenes use seeds disjoint from training.
    base = scene(seed)
    target = np.stack([np.roll(base, (i // 2, i), (0, 1)) for i in range(length)])
    src = transcode(gaussian_filter(target, (0, sigma, sigma)), codec, crf)
    patches = np.lib.stride_tricks.sliding_window_view(src, (3, 3), axis=(1, 2))
    return patches.reshape(-1, 9), target[:, 1:-1, 1:-1].reshape(-1)


def features(patches):
    # Four rotations share weights. Reflection symmetry ties the left/right taps.
    nw, n, ne, w, _, e, sw, s, se = (patches - patches[:, 4:5]).T
    axial = np.stack([n, e, s, w], axis=1)
    corners = np.stack([nw + ne, ne + se, sw + se, nw + sw], axis=1)
    sides = np.stack([w + e, n + s, w + e, n + s], axis=1)
    return np.stack([corners, axial, sides, np.roll(corners, 2, 1),
                     np.roll(axial, 2, 1)], axis=2).reshape(-1, 5)


def train():
    rng = np.random.default_rng(31337)
    inputs, labels = [], []
    for i in range(24):
        sigma = [0, .45, 0, 0, .56, 0][i % 6]
        p, y = samples(100 + i, sigma, '265' if i % 2 else '264',
                       int(rng.integers(12, 20) if not sigma else rng.integers(18, 34)), 5)
        indices = rng.choice(len(p), size=14000, replace=False)
        inputs.append(p[indices])
        labels.append(y[indices] - p[indices, 4])
    x = features(np.concatenate(inputs)).reshape(-1, 4, 5)
    y = np.concatenate(labels).astype(np.float32)
    # 4 learned kernels x 4 orientations. Each activation is an odd pair of
    # ReLUs. Train all coefficients, thresholds and the 1x1 projection with Adam.
    params = rng.normal(0, .22, (7, 4)).astype(np.float32)
    params[5] = [.01, .02, .04, .09]
    m, v = np.zeros_like(params), np.zeros_like(params)
    for step in range(1, 5001):
        idx = rng.integers(len(x), size=1024)
        patch = x[idx].reshape(-1, 5)
        z = patch @ params[:5]
        a = z - np.clip(z, -params[5], params[5])
        residual = (a @ params[6]).reshape(-1, 4).sum(axis=1)
        grad = np.repeat((residual - y[idx]) / len(idx), 4)
        dz = grad[:, None] * params[6] * (np.abs(z) > params[5])
        g = np.vstack([patch.T @ dz, -(np.sign(z) * dz).sum(axis=0), a.T @ grad])
        m = .9 * m + .1 * g
        v = .999 * v + .001 * g * g
        lr = .003 * (.05 + .95 * (1 - step / 5000))
        params -= lr * (m / (1 - .9 ** step)) / (np.sqrt(v / (1 - .999 ** step)) + 1e-8)
        params[5] = np.maximum(params[5], .002)
    return params


def export(params):
    lines = ['// Generated by scripts/ai-detail/train.py --export.',
             '// Five tied 3x3 weights, activation threshold and output weight per kernel.']
    for row in params.T:
        lines.append('AI_KERNEL(' + ', '.join(f'{k:.9f}f' for k in row) + ')')
    HEADER.write_text('\n'.join(lines) + '\n')


def evaluate():
    weights = re.findall(r'AI_KERNEL\(([^)]+)\)', HEADER.read_text())
    params = np.array([[float(v.strip().rstrip('f')) for v in row.split(',')]
                       for row in weights], dtype=np.float32).T
    assert params.shape == (7, 4)
    for codec in ('264', '265'):
        for sigma, crf in [(0, 18), (.5, 24), (.6, 32)]:
            errors = np.zeros(3)
            for seed in range(923, 931):
                p, y = samples(seed, sigma, codec, crf, 4)
                z = features(p) @ params[:5]
                a = z - np.clip(z, -params[5], params[5])
                pred = (a @ params[6]).reshape(-1, 4).sum(axis=1)
                center = p[:, 4]
                restored = np.clip(center + np.clip(pred, -.06, .06),
                                   p.min(axis=1), p.max(axis=1))
                for k, strength in enumerate([0, .65, 1]):
                    out = center + strength * (restored - center)
                    errors[k] += np.mean((out - y) ** 2) / 8
            print(f'H.{codec}, blur {sigma}, CRF {crf}, Y PSNR (dB) off/balanced/strong:',
                  np.round(-10 * np.log10(errors), 3))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--export', action='store_true')
    if parser.parse_args().export:
        export(train())
    evaluate()
