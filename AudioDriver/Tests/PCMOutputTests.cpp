#include "PCMOutput.h"
#include <cassert>
#include <cstdio>
struct TwoBuffers { UInt32 count; AudioBuffer buffers[2]; };
int main() {
    using namespace SquirkyAudio;
    AudioStreamBasicDescription format={48000,kAudioFormatLinearPCM,kAudioFormatFlagIsFloat|kAudioFormatFlagIsPacked|kAudioFormatFlagsNativeEndian,8,1,8,2,32,0};
    assert(supportedPCM(format));
    format.mFormatFlags|=kAudioFormatFlagIsNonInterleaved; format.mBytesPerPacket=format.mBytesPerFrame=4;
    assert(supportedPCM(format));
    format.mBitsPerChannel=16; assert(!supportedPCM(format));
    const float input[]={1,10,2,20,3,30};
    float left[]={-99,0,0,0,-99},right[]={-88,0,0,0,-88};
    TwoBuffers split={2,{{1,12,left+1},{1,12,right+1}}};
    auto *outputs=reinterpret_cast<AudioBufferList *>(&split);
    assert(renderStereo(input,3,outputs,.5f,.25f));
    assert(left[1]==.5f && left[2]==1 && left[3]==1.5f);
    assert(right[1]==2.5f && right[2]==5 && right[3]==7.5f);
    assert(left[0]==-99 && left[4]==-99 && right[0]==-88 && right[4]==-88);
    float interleaved[]={-77,0,0,0,0,0,0,-77};
    TwoBuffers joined={1,{{2,24,interleaved+1},{0,0,nullptr}}};
    outputs=reinterpret_cast<AudioBufferList *>(&joined);
    assert(renderStereo(input,3,outputs,.5f,.25f));
    assert(interleaved[1]==.5f && interleaved[2]==2.5f && interleaved[5]==1.5f && interleaved[6]==7.5f);
    assert(interleaved[0]==-77 && interleaved[7]==-77);
    joined.buffers[0].mDataByteSize=23; UInt32 frames=0; assert(!outputFrames(outputs,3,frames));
    joined.buffers[0].mDataByteSize=24; assert(!outputFrames(outputs,2,frames));
    split.buffers[1].mDataByteSize=8; assert(!outputFrames(reinterpret_cast<AudioBufferList *>(&split),3,frames));
    clearOutput(outputs); for (int i=1;i<=6;++i) assert(interleaved[i]==0);
    assert(interleaved[0]==-77 && interleaved[7]==-77);
    // Split and interleaved callbacks must advance each channel once per frame.
    GainRamp l, r; l.setTarget(1, 48000); r.setTarget(.5f,48000);
    assert(renderStereoRamped(input,3,outputs,l,r));
    assert(std::abs(interleaved[1]-1.f/960)<1.e-7f);
    assert(std::abs(interleaved[2]-10.f*.5f/960)<1.e-7f);
    split.buffers[1].mDataByteSize=12;
    GainRamp sl, sr; sl.setTarget(1,48000); sr.setTarget(.5f,48000);
    assert(renderStereoRamped(input,3,reinterpret_cast<AudioBufferList *>(&split),sl,sr));
    for(int f=0;f<3;++f){assert(left[f+1]==interleaved[f*2+1]);assert(right[f+1]==interleaved[f*2+2]);}
    float prior=l.next();
    for(int f=4;f<960;++f){float v=l.next();assert(v>=prior && v<=1);prior=v;}
    assert(l.next()==1);
    l.setTarget(.2f,48000); prior=l.next();
    for(int f=1;f<960;++f){float v=l.next();assert(v<=prior && v>=.2f);prior=v;}
    assert(l.next()==.2f);
    l.setTarget(.8f,48000); for(int f=0;f<10;++f) l.next();
    prior=l.next(); l.setTarget(.4f,48000); assert(l.next()>prior);
    l.reset(); assert(l.next()==0);
    std::puts("PCM routing: interleaved and split stereo, channel gains, canaries, frame limits and unsupported formats passed");
}
