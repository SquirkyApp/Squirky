// Exercise the compiled HAL interface in this process without Initialize/StartIO.
#include <CoreAudio/AudioServerPlugIn.h>
#include <dlfcn.h>
#include <cassert>
#include <cstdio>
#include "VolumeCurve.h"
#include <initializer_list>
#include <unistd.h>
int main(int argc, char **argv) {
    assert(argc==2);
    void *bundle=dlopen(argv[1], RTLD_NOW|RTLD_LOCAL);
    if (!bundle) { std::fprintf(stderr, "%s\n", dlerror()); return 1; }
    using Factory=void *(*)(CFAllocatorRef, CFUUIDRef);
    auto factory=reinterpret_cast<Factory>(dlsym(bundle,"ProxyAudio_Create"));
    assert(factory);
    auto driver=reinterpret_cast<AudioServerPlugInDriverRef>(factory(nullptr,kAudioServerPlugInTypeUUID));
    assert(driver);
    for (AudioObjectID object : {5u,6u}) {
        AudioObjectPropertyAddress scalar={kAudioLevelControlPropertyScalarValue,kAudioObjectPropertyScopeGlobal,0};
        assert((*driver)->HasProperty(driver,object,getpid(),&scalar));
        Boolean writable=false;
        assert((*driver)->IsPropertySettable(driver,object,getpid(),&scalar,&writable)==noErr && writable);
    }
    for (AudioObjectID object : {5u,6u}) {
        AudioObjectPropertyAddress convert={kAudioLevelControlPropertyConvertScalarToDecibels,kAudioObjectPropertyScopeGlobal,0};
        UInt32 size=sizeof(Float32);
        Float32 db=.5f;
        assert((*driver)->GetPropertyData(driver,object,getpid(),&convert,0,nullptr,sizeof(db),&size,&db)==noErr);
        assert(std::abs(db-SquirkyAudio::decibels(.5f))<1.e-5f);
        convert.mSelector=kAudioLevelControlPropertyConvertDecibelsToScalar;
        Float32 scalar=SquirkyAudio::decibels(.5f);
        assert((*driver)->GetPropertyData(driver,object,getpid(),&convert,0,nullptr,sizeof(scalar),&size,&scalar)==noErr);
        assert(std::abs(scalar-.5f)<1.e-5f);
        assert(std::abs(SquirkyAudio::amplitude(scalar,false)-std::pow(10.f,-15.f/20.f))<1.e-7f);
        AudioObjectPropertyAddress range={kAudioLevelControlPropertyDecibelRange,kAudioObjectPropertyScopeGlobal,0};
        AudioValueRange bounds={}; size=sizeof(bounds);
        assert((*driver)->GetPropertyData(driver,object,getpid(),&range,0,nullptr,sizeof(bounds),&size,&bounds)==noErr);
        assert(bounds.mMinimum==-30 && bounds.mMaximum==0);
    }
    AudioObjectPropertyAddress mute={kAudioBooleanControlPropertyValue,kAudioObjectPropertyScopeGlobal,0};
    assert((*driver)->HasProperty(driver,7,getpid(),&mute));
    std::puts("Compiled HAL callbacks: left/right volume and master mute advertised; volume writable. scalar .5 <-> -15 dB agrees with PCM amplitude .177828. No initialization or audio writes.");
}
