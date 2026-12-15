// Real WriteMix and hardware-output callback path, in RAM with no HAL initialization.
#include "ProxyAudioDevice.h"
#include "AudioRingBuffer.h"
#include "VolumeCurve.h"
#include <cassert>
#include <cstdio>
#include <cmath>
int main() {
    auto driver=static_cast<AudioServerPlugInDriverRef>(ProxyAudio_Create(nullptr,kAudioServerPlugInTypeUUID));
    auto *engine=ProxyAudioDevice::deviceForDriver(driver);
    engine->inputBuffer=new AudioRingBuffer(8,88200);
    engine->workBuffer=new Byte[8*32768];
    engine->outputDevice.sampleRate=48000;
    engine->outputDevice.bufferFrameSize=512;
    engine->outputDevice.safetyOffset=0;
    engine->gDevice_SampleRate=48000;
    engine->gVolume_Output_L_Value=.5f;
    engine->gVolume_Output_R_Value=.4375f;
    engine->gMute_Output_Mute=false;
    engine->inputOutputSampleDeltaValid=true;
    engine->inputOutputSampleDelta=0;
    Float32 input[1024]; for(int i=0;i<512;++i){input[i*2]=.25f;input[i*2+1]=-.5f;}
    AudioServerPlugInIOCycleInfo cycle={};cycle.mOutputTime.mSampleTime=1024;
    assert(engine->DoIOOperation(driver,3,4,1,kAudioServerPlugInIOOperationWriteMix,512,&cycle,input,nullptr)==noErr);
    Float32 output[1024]={};AudioBufferList buffers={1,{{2,sizeof(output),output}}};
    AudioTimeStamp time={};time.mSampleTime=1024;
    assert(engine->outputDeviceIOProc(0,nullptr,nullptr,nullptr,&buffers,&time)==noErr);
    for(int i=0;i<512;++i){assert(std::abs(output[i*2]-.25f*SquirkyAudio::amplitude(.5f,false)*float(i+1)/960.f)<1.e-7f);assert(std::abs(output[i*2+1]+.5f*SquirkyAudio::amplitude(.4375f,false)*float(i+1)/960.f)<1.e-7f);}
    std::puts("Actual engine WriteMix -> ring buffer -> hardware callback: 512 nonzero stereo frames and independent 20ms ramped gains passed (RAM only)");
}
