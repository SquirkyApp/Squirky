// Useful monitor range: equal slider distances give equal dB changes.
#pragma once
#include <cmath>
namespace SquirkyAudio {
constexpr float minimumDecibels = -30.0f;
inline float decibels(float scalar) {
    if (!std::isfinite(scalar) || scalar <= 0) return minimumDecibels;
    return minimumDecibels * (1.0f - std::fmin(1.0f, scalar));
}
inline float amplitude(float scalar, bool muted) {
    if (muted || !std::isfinite(scalar) || scalar <= 0) return 0;
    return std::pow(10.0f, decibels(scalar) / 20.0f);
}
inline float position(float db) {
    if (!std::isfinite(db) || db <= minimumDecibels) return 0;
    return std::fmin(1.0f, (db - minimumDecibels) / -minimumDecibels);
}
}
