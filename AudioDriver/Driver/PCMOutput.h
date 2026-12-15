#pragma once
#include <CoreAudio/CoreAudio.h>
#include <cstring>
#include <cmath>
#include <limits>
#include "GainRamp.h"
namespace SquirkyAudio {
inline bool supportedPCM(const AudioStreamBasicDescription &f) {
    const auto required=kAudioFormatFlagIsFloat|kAudioFormatFlagIsPacked;
    bool nativeEndian=(f.mFormatFlags & kAudioFormatFlagIsBigEndian)==kAudioFormatFlagsNativeEndian;
    UInt32 frameBytes=(f.mFormatFlags&kAudioFormatFlagIsNonInterleaved)?4:f.mChannelsPerFrame*4;
    return f.mFormatID==kAudioFormatLinearPCM && (f.mFormatFlags&required)==required
        && nativeEndian && f.mBitsPerChannel==32 && f.mChannelsPerFrame>0 && f.mChannelsPerFrame<=32
        && f.mBytesPerFrame==frameBytes && f.mFramesPerPacket==1 && f.mBytesPerPacket==frameBytes
        && std::isfinite(f.mSampleRate) && f.mSampleRate>0;
}
inline void clearOutput(AudioBufferList *outputs) {
    if (!outputs) return;
    for (UInt32 i=0;i<outputs->mNumberBuffers;++i) {
        auto &b=outputs->mBuffers[i];
        if (b.mData && b.mDataByteSize) std::memset(b.mData,0,b.mDataByteSize);
    }
}
inline bool outputFrames(const AudioBufferList *outputs, UInt32 capacity, UInt32 &frames) {
    if (!outputs || outputs->mNumberBuffers==0 || outputs->mNumberBuffers>32) return false;
    frames=0; UInt32 channels=0;
    for (UInt32 i=0;i<outputs->mNumberBuffers;++i) {
        const auto &b=outputs->mBuffers[i];
        if (!b.mData || b.mNumberChannels==0 || b.mNumberChannels>32) return false;
        UInt32 frameBytes=b.mNumberChannels*sizeof(Float32);
        if (b.mDataByteSize%frameBytes!=0) return false;
        UInt32 n=b.mDataByteSize/frameBytes;
        if (n==0 || n>capacity || (i>0 && n!=frames)) return false;
        frames=n; channels+=b.mNumberChannels;
        if (channels>32) return false;
    }
    return true;
}
inline bool renderStereo(const Float32 *input, UInt32 inputFrames, AudioBufferList *outputs, float left, float right) {
    UInt32 frames=0;
    if (!input || !outputFrames(outputs,inputFrames,frames)) return false;
    UInt32 channelOffset=0;
    for (UInt32 i=0;i<outputs->mNumberBuffers;++i) {
        auto &b=outputs->mBuffers[i]; auto *samples=static_cast<Float32 *>(b.mData);
        for (UInt32 f=0;f<frames;++f) {
            for (UInt32 channel=0;channel<b.mNumberChannels;++channel) {
                UInt32 source=channelOffset+channel;
                samples[f*b.mNumberChannels+channel]=source<2?input[f*2+source]*(source==0?left:right):0.f;
            }
        }
        channelOffset+=b.mNumberChannels;
    }
    return true;
}
inline bool renderStereoRamped(const Float32 *input, UInt32 inputFrames, AudioBufferList *outputs,
                               GainRamp &left, GainRamp &right) {
    UInt32 frames=0;
    if (!input || !outputFrames(outputs,inputFrames,frames)) return false;
    for (UInt32 f=0; f<frames; ++f) {
        const float gains[2]={left.next(),right.next()};
        UInt32 channelOffset=0;
        for (UInt32 i=0; i<outputs->mNumberBuffers; ++i) {
            auto &b=outputs->mBuffers[i]; auto *samples=static_cast<Float32 *>(b.mData);
            for (UInt32 channel=0; channel<b.mNumberChannels; ++channel) {
                const UInt32 source=channelOffset+channel;
                samples[f*b.mNumberChannels+channel]=source<2 ? input[f*2+source]*gains[source] : 0;
            }
            channelOffset+=b.mNumberChannels;
        }
    }
    return true;
}

}
