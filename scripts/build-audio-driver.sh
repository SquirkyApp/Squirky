#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-/tmp/SquirkyAudio-build}"
identity="${SQUIRKY_SIGN_IDENTITY:--}"
bundle="$out/SquirkyAudio.driver"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources/English.lproj" "$bundle/Contents/Resources/Licenses"
src="$repo/AudioDriver"
xcrun clang++ -std=c++17 -O2 -I"$src/Driver" "$src/Tests/VolumeCurveTests.cpp" -o "$out/curve-tests"
"$out/curve-tests"
xcrun clang++ -std=c++17 -O2 -I"$src/Driver" "$src/Tests/PCMOutputTests.cpp" -o "$out/pcm-tests"
"$out/pcm-tests"
xcrun clang++ -std=c++17 -O2 -I"$src/Driver" "$src/Tests/RingBufferTests.cpp" "$src/Driver/AudioRingBuffer.cpp" -o "$out/ring-tests"
"$out/ring-tests"
xcrun clang++ -std=c++17 -O2 -fblocks -DDEBUG=0 -arch arm64 -mmacosx-version-min=12.0 -bundle \
  -I"$src/Driver" -I"$src/Shared" -I"$src/Driver/PublicUtility" \
  "$src/Driver/ProxyAudioDevice.cpp" "$src/Driver/AudioRingBuffer.cpp" "$src/Driver/utilities.cpp" \
  "$src/Shared/AudioDevice.cpp" "$src/Driver/PublicUtility/CAHostTimeBase.cpp" \
  "$src/Driver/PublicUtility/CAMutex.cpp" "$src/Driver/PublicUtility/CADebugPrintf.cpp" \
  "$src/Driver/PublicUtility/CADebugMacros.cpp" \
  -framework CoreAudio -framework CoreFoundation -framework CoreServices -framework ApplicationServices -framework IOKit \
  -o "$bundle/Contents/MacOS/SquirkyAudio"
cp "$src/Driver/Info.plist" "$bundle/Contents/Info.plist"
cp "$src/Driver/English.lproj/Localizable.strings" "$bundle/Contents/Resources/English.lproj/Localizable.strings"
cp "$src/Driver/DeviceIcon.icns" "$bundle/Contents/Resources/DeviceIcon.icns"
cp "$src/UNLICENSE" "$src/THIRD-PARTY-NOTICES.md" "$bundle/Contents/Resources/Licenses/"
cp "$src/Driver/PublicUtility/"*.h "$bundle/Contents/Resources/Licenses/"
codesign --force --sign "$identity" "$bundle"
codesign --verify --strict "$bundle"
xcrun clang++ -std=c++17 -O2 -I"$src/Driver" -framework CoreAudio -framework CoreFoundation "$src/Tests/DriverPropertyTests.cpp" -o "$out/property-tests"
"$out/property-tests" "$bundle/Contents/MacOS/SquirkyAudio"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$bundle/Contents/Info.plist"
file "$bundle/Contents/MacOS/SquirkyAudio"
printf 'Built (not installed): %s\n' "$bundle"

xcrun clang++ -std=c++17 -O2 -fblocks -DDEBUG=0 -arch arm64 -mmacosx-version-min=12.0 \
  -I"$src/Driver" -I"$src/Shared" -I"$src/Driver/PublicUtility" \
  "$src/Tests/EnginePCMTests.cpp" "$src/Driver/ProxyAudioDevice.cpp" "$src/Driver/AudioRingBuffer.cpp" "$src/Driver/utilities.cpp" \
  "$src/Shared/AudioDevice.cpp" "$src/Driver/PublicUtility/CAHostTimeBase.cpp" \
  "$src/Driver/PublicUtility/CAMutex.cpp" "$src/Driver/PublicUtility/CADebugPrintf.cpp" \
  "$src/Driver/PublicUtility/CADebugMacros.cpp" \
  -framework CoreAudio -framework CoreFoundation -framework CoreServices -framework ApplicationServices -framework IOKit \
  -o "$out/engine-tests"
"$out/engine-tests"
