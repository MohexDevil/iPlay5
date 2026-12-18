#pragma once

// Shared by the Metal fragment and CPU regression tests. Each learned 3x3
// kernel is mirrored about its axis, then evaluated at four rotations.
// Differences from the center remove DC. The activation is a pair of ReLUs
// with opposite signs, which treats light and dark contours equally.
static inline float ai_direction(float a, float b, float c, float d, float e) {
    float result = 0.0f;
#define AI_KERNEL(k0, k1, k2, k3, k4, threshold, gain) \
    { \
        float v = k0 * a + k1 * b + k2 * c + k3 * d + k4 * e; \
        result += gain * (v - clamp(v, -threshold, threshold)); \
    }
#include "AIDetailWeights.h"
#undef AI_KERNEL
    return result;
}

// Work in encoded luma. Normalize contrast for video-range Y' and return a
// correction in texture units. Never move beyond either local extremum.
static inline float ai_detail_delta(float nw, float n, float ne, float w, float center,
                                    float e, float sw, float s, float se, float range, float base) {
    float inverse = 1.0f / range;
    nw = (nw - center) * inverse;
    n = (n - center) * inverse;
    ne = (ne - center) * inverse;
    w = (w - center) * inverse;
    e = (e - center) * inverse;
    sw = (sw - center) * inverse;
    s = (s - center) * inverse;
    se = (se - center) * inverse;

    float delta = ai_direction(nw + ne, n, w + e, sw + se, s)
                + ai_direction(ne + se, e, n + s, nw + sw, w)
                + ai_direction(sw + se, s, w + e, nw + ne, n)
                + ai_direction(nw + sw, w, n + s, ne + se, e);
    float lo = min(min(min(nw, ne), min(sw, se)), min(min(n, s), min(w, e)));
    float hi = max(max(max(nw, ne), max(sw, se)), max(max(n, s), max(w, e)));
    // Preserve the original scaler, including any existing Catmull-Rom
    // overshoot. Constrain only the additional correction.
    float lower = min(0.0f, center - base + min(lo, 0.0f) * range);
    float upper = max(0.0f, center - base + max(hi, 0.0f) * range);
    return clamp(clamp(delta, -0.06f, 0.06f) * range, lower, upper);
}
