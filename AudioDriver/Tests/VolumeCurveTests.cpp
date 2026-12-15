#include "VolumeCurve.h"
#include <cassert>
#include <cstdio>
#include <limits>
int main() {
    using SquirkyAudio::amplitude;
    assert(amplitude(0, false) == 0);
    assert(amplitude(1, false) == 1);
    assert(amplitude(-1, false) == 0);
    assert(amplitude(2, false) == 1);
    assert(amplitude(1, true) == 0);
    assert(amplitude(std::numeric_limits<float>::quiet_NaN(), false) == 0);
    assert(std::abs(amplitude(0.5f, false) - std::pow(10.f,-15.f/20.f)) < 1.e-7f);
    float previous = 0;
    for (int i=0; i<=10000; ++i) {
        float gain=amplitude(float(i)/10000, false);
        assert(gain>=previous && gain>=0 && gain<=1);
        previous=gain;
    }
    assert(std::abs(amplitude(.25f, false) - std::pow(10.f,-22.5f/20.f)) < 1.e-7f);
    assert(std::abs(amplitude(.75f, false) - std::pow(10.f,-7.5f/20.f)) < 1.e-7f);
    for (int i=1; i<=10000; ++i) {
        float p=.001f + .999f*float(i)/10000;
        float db=SquirkyAudio::decibels(p);
        assert(std::abs(SquirkyAudio::position(db)-p)<1.e-6f);
        assert(std::abs(std::pow(10.f,db/20.f)-amplitude(p,false))<1.e-6f);
    }
    std::puts("Squirky driver curve: endpoints, mute, non-finite input, 10,001 samples, equal-dB calibration and 10,000 dB round trips passed");
}
