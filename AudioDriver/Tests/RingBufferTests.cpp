#include "AudioRingBuffer.h"
#include <cassert>
#include <cstdio>
int main(){
    AudioRingBuffer ring(8,32);
    const float first[]={.1f,-.1f,.2f,-.2f,.3f,-.3f};
    const float second[]={.4f,-.4f,.5f,-.5f,.6f,-.6f};
    assert(ring.Store(reinterpret_cast<const Byte *>(first),3,0));
    assert(ring.Store(reinterpret_cast<const Byte *>(second),3,3));
    float read[12]={};ring.Fetch(reinterpret_cast<Byte *>(read),6,0);
    for(int i=0;i<6;++i) assert(read[i]==first[i]);
    for(int i=0;i<6;++i) assert(read[6+i]==second[i]);
    ring.Clear();assert(ring.Store(reinterpret_cast<const Byte *>(first),3,0));
    ring.Fetch(reinterpret_cast<Byte *>(read),3,0);
    for(int i=0;i<6;++i) assert(read[i]==first[i]);
    std::puts("Ring cold start: first chunk at sample-time zero survives subsequent chunks and restart");
}
