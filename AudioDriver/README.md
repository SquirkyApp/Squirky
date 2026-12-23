# Squirky Audio

Squirky' own stereo HAL audio device forwards PCM to the explicitly chosen
physical output and exposes writable channel volume and master mute to CoreAudio.
It includes the Proxy Audio Device engine directly in this repository, without
requiring its settings app or legacy installed driver. See THIRD-PARTY-NOTICES.md.

Build locally (Apple Silicon, macOS 12+):

```sh
SQUIRKY_SIGN_IDENTITY='<local signing identity or SHA>' bash scripts/build-audio-driver.sh
```

Without the variable, the build uses an ad-hoc signature. Output defaults to
`/tmp/SquirkyAudio-build/SquirkyAudio.driver`; optional first argument changes
the output directory. It runs curve tests and compiled HAL property-discovery
tests without calling Initialize, StartIO, or changing audio output. Build does
not install, restart CoreAudio, or uninstall any existing software. For distribution, use the [team release process](../docs/project/TEAM-INSTALL.md).
Full DMGs sign and notarize the Apple silicon installer before embedding
it in the app. Never distribute a local test package.

Bundle ID: `org.squirky.AudioDriver`
Device UID: `SquirkyAudioDevice_UID`
Box UID: `SquirkyAudioBox_UID`
Display name: `Squirky Audio`

## Main app control contract

Use public CoreAudio calls, with status checks on every call. Identify the box
via `kAudioHardwarePropertyTranslateUIDToBox` on the system object, passing its
CFString UID as the qualifier. Do not assume stable AudioObjectID numbers.
All following box properties use global scope, main element:

1. Write positive `SInt32(getpid())` to `kAudioObjectPropertyIdentify` to register
   the configurator. Repeat registration immediately before each sequence.
2. Write a CFString `outputDevice=<physical output UID>` to
   `kAudioObjectPropertyName`. Its data size is `sizeof(CFStringRef)`, not string
   byte length. The UID must be a currently observed hardware output, never this
   driver, Proxy Audio Device, an aggregate, or a multi-output device.
3. Read back by writing SInt32 `-1` to Identify, then reading Name as CFString.
   An empty string means no configured target. Release the returned CFString.
4. Optional settings use the same Name string protocol:
   `outputDeviceBufferFrameSize=512` (read selector -2),
   `deviceName=Squirky Audio` (-3),
   `outputDeviceActiveCondition=2` (-4; 0 target active, 1 user active, 2 always),
   `outputDeviceHideWhenUnavailable=0` (-5).

The engine retains the configured target UID across reconnection and CoreAudio
restart. It stays silent when the target is absent. It never automatically picks
the default device or first output, including on its first launch. Setting the
system default media and system-sound device to this virtual device is a
separate explicit main-app action after the physical target has been verified.
Apps pinned to another output remain outside this route.

The app writes matching nominal dB values while retaining stereo offsets.
Driver 1.2.0 maps nonzero scalar positions uniformly across -30...0 dB;
zero and mute are exact silence. At 25%, 50%, 75% amplitude is approximately
7.50%, 17.78%, 42.17%; full output remains unity. HAL conversions and the app
use the same mapping. This replaces 1.1.0's square-law curve, whose equal slider
movements still produced unequal dB changes. The original -60...0 dB range
was too quiet through much of its travel on the owner's Samsung.

Per-channel gain changes fade over 20ms in the PCM callback, across buffer
boundaries and both split/interleaved output. The ramp uses no allocations,
timers or additional locks; mute and zero silence immediately. Keyboard steps
are 2 dB normally, 0.5 dB with Option–Shift. These are signal-level guarantees;
equal perceived loudness still needs listening acceptance on the monitor.

## Installation and removal

A privileged installer must copy the complete signed bundle to
`/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver`, owned by root:wheel, then
restart CoreAudio or restart the Mac. This repository's build script does neither.
Before removal, explicitly restore a physical or built-in output for both media
and system sounds; only then remove this exact bundle. Keep Proxy Audio Device
available until Squirky routing, mute, keyboard input, and reconnect behavior
have passed on the user's monitor. No automatic uninstall of upstream apps is
part of the driver.
