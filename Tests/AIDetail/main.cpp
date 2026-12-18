#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <iostream>
#include <random>

using std::clamp;
using std::max;
using std::min;
#include "../../App/Streaming/AIDetail.h"

using Patch = std::array<float, 9>;

static float predict(const Patch &p, float base, float range = 1.0f) {
    return ai_detail_delta(p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], range, base);
}

static void closeEnough(float value, float expected) {
    assert(std::isfinite(value) && std::abs(value - expected) < 0.000002f);
}

int main() {
    // Independent predictions from NumPy, including a softened stroke.
    Patch left = {.10f,.18f,.83f, .10f,.18f,.83f, .10f,.18f,.83f};
    Patch right = {.10f,.78f,.82f, .10f,.78f,.82f, .10f,.78f,.82f};
    Patch slope = {.12f,.20f,.35f, .13f,.28f,.68f, .15f,.81f,.92f};
    closeEnough(predict(left, left[4]), -.01952001f);
    closeEnough(predict(right, right[4]), .0050866f);
    closeEnough(predict(slope, slope[4]), -.02717594f);
    closeEnough(predict(left, .05f), 0); // preserve existing bicubic overshoot
    closeEnough(predict(right, .90f), 0);
    for (int k = 0; k < 1024; ++k) {
        Patch flat;
        flat.fill(k / 1023.0f);
        assert(predict(flat, flat[4]) == 0);
    }

    std::mt19937 random(31);
    std::uniform_real_distribution<float> uniform(0, 1);
    for (int i = 0; i < 10000; ++i) {
        Patch p, rotated, negative, limited;
        for (auto &value : p) value = uniform(random);
        for (int k = 0; k < 9; ++k) {
            rotated[k] = p[(2 - k % 3) * 3 + k / 3];
            negative[k] = 1 - p[k];
            limited[k] = (16 + 219 * p[k]) / 255;
        }
        float change = predict(p, p[4]);
        closeEnough(predict(rotated, rotated[4]), change);
        closeEnough(predict(negative, negative[4]), -change);
        closeEnough(predict(limited, limited[4], 219.f / 255) * 255 / 219, change);
        auto [lo, hi] = std::minmax_element(p.begin(), p.end());
        for (float base : {p[4], uniform(random) * 1.2f - .1f}) {
            float delta = predict(p, base);
            assert(std::abs(delta) <= .06f);
            for (float strength : {0.f, .65f, 1.f}) {
                float out = base + strength * delta;
                assert(out >= min(base, *lo) - 1e-6f && out <= max(base, *hi) + 1e-6f);
                if (strength == 0) assert(out == base);
            }
        }
    }
    std::cout << "Verified AI model reference values, flat fields, orientation, contrast, luma range and correction bounds.\n";
}
