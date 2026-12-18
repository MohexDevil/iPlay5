# AI detail

This is a small spatial residual network for restoring softened contours in decoded video. Four learned 3×3 filters share weights with their rotations and reflections. Each of the 16 responses uses a pair of opposing ReLUs. A learned 1×1 projection combines them into a luma correction. There are 28 learned scalar parameters. Each filter works on neighbor differences from the center pixel so uniform areas stay unchanged.

The app evaluates the model in `stream_fragment` during Y′CbCr conversion. It adds eight neighboring luma samples and, with bicubic scaling, one linear center sample. MetalFX uses the enhanced input at the source or cropped size. The model has no previous-frame dependencies, GPU readbacks, separate render pass or extra frame buffer. The correction is limited to 6% of the luma range and cannot increase existing overshoot beyond local extrema. Color conversion, PQ handling, frame interpolation inputs, motion estimates and network settings remain separate.

## Reproduction

The model was trained on 24 procedurally generated clips with slanted edges, texture, strokes and moving geometry. Targets are area-sampled clean references. Inputs are H.264 and H.265 reconstructions with varying quantization and blur, including high-quality clips with no additional blur. Training samples 336,000 local patches, using Adam for 5,000 steps. No gameplay, uploaded images or external model weights are required.

From the repository root, run the following with Python 3, NumPy, SciPy and FFmpeg with libx264 and libx265. The measured environment used NumPy 2.3.5, SciPy 1.17.0 and FFmpeg 7.1.5. Encoders and floating-point implementations may produce small differences across platforms.

```sh
# Evaluate the shipped weights without modifying the project.
OPENBLAS_NUM_THREADS=1 python3 scripts/ai-detail/train.py

# Retrain and replace App/Streaming/AIDetailWeights.h.
OPENBLAS_NUM_THREADS=1 python3 scripts/ai-detail/train.py --export

# Exercise the same scalar model as the Metal shader.
c++ -std=c++17 -O2 Tests/AIDetail/main.cpp -o /tmp/ai-detail-tests
/tmp/ai-detail-tests
```

## Held-out measurements

Each row uses eight additional synthetic scenes, four frames each (seeds 923–930). The metric is luma PSNR in dB, calculated from the aggregate mean squared error before display upscaling. Higher values indicate closer agreement with the clean reference. Blur is the standard deviation in pixels of the Gaussian applied before encoding. CRF controls encoder quality and does not represent a network bitrate.

| Codec | Blur | CRF | Off | Balanced | Strong |
|---|---:|---:|---:|---:|---:|
| H.264 | 0 | 18 | 39.997 | 39.998 | 39.601 |
| H.264 | 0.5 | 24 | 31.438 | 32.289 | 32.643 |
| H.264 | 0.6 | 32 | 26.573 | 26.885 | 27.013 |
| H.265 | 0 | 18 | 43.509 | 42.970 | 42.083 |
| H.265 | 0.5 | 24 | 32.707 | 33.757 | 34.208 |
| H.265 | 0.6 | 32 | 28.332 | 28.954 | 29.241 |

The softened inputs improved on this metric. Processing can reduce fidelity on already sharp images, especially with Strong. This is why the control defaults to Off. The measurements cover synthetic 8-bit luma before scaling. They do not predict perceived game quality, HDR fidelity, GPU time, latency or display FPS on an iPhone or iPad. Compare the same scene with fixed stream settings on the target device.
