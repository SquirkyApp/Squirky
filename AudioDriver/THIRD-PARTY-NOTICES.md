# Squirky Audio provenance

Driver/, Shared/: derived from Brian Kendall's Proxy Audio Device,
https://github.com/briankendall/proxy-audio-device at
`d3d8c8c0343845e03fd95e6764f0fa9853d88e10`.
The upstream root Unlicense is retained in UNLICENSE.

Driver/PublicUtility/: Apple CoreAudio Utility Classes. Each original file retains
its complete Apple copyright, permission notice, and disclaimer. These notices
are also copied into the built driver's Resources/Licenses directory. No Apple
endorsement is claimed.

Squirky modifications: distinct bundle/device/box identity and display names;
HAL scalar/decibel getters, setters and conversion properties aligned to uniform dB steps; PCM amplitude formula corrected to 10^(dB/20) with a -60 to 0 dB curve and exact
zero mute; control-property discovery restored (upstream's early return disabled
all controls); no automatic first/default-device routing; self/legacy-proxy target
UIDs rejected; virtual and aggregate targets refused; null target readback handled; array deallocation corrected.
Internal upstream C++ symbols remain to keep the fork auditable.

Output PCM routing now tracks channels across non-interleaved buffers; callback
frame counts and null inputs are bounded, outputs clear on early return, and
unsupported non-native Float32 PCM formats are refused before IO starts. Control
property change notifications use the control main element.

The ring buffer now treats an empty frame range as empty, preserving the first
chunk whose valid sample time is zero when the second chunk arrives.
