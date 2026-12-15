#pragma once
#include <cmath>
#include <cstdint>
#include <algorithm>
namespace SquirkyAudio {
// Audio-thread state only. No allocation, timer or additional lock in the callback.
class GainRamp {
    double current = 0, target = 0, increment = 0;
    uint32_t remaining = 0;
public:
    void reset() { current = target = increment = 0; remaining = 0; }
    void setTarget(float value, double sampleRate) {
        const double next = std::isfinite(value) ? std::clamp(double(value), 0.0, 1.0) : 0;
        if (next == target) return;
        target = next;
        const double rate = std::isfinite(sampleRate) ? std::clamp(sampleRate, 8000.0, 384000.0) : 48000;
        remaining = uint32_t(std::ceil(rate * .020));
        increment = (target - current) / remaining;
    }
    float next() {
        if (remaining && --remaining == 0) current = target;
        else if (remaining) current = std::clamp(current + increment, std::min(current, target), std::max(current, target));
        return float(current);
    }
};
}
