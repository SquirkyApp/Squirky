#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-brightness-controller.XXXXXX)"
trap 'rm -rf "$work"' EXIT
# Requires one connected Samsung LS49A950U for production target discovery.
# Injected hardware and overlay sinks prevent I2C writes and visible dimming.
xcrun swiftc -parse-as-library "$repo/Squirky/MonitorBrightness.swift" \
    "$repo/Tests/BrightnessControllerLifecycle.swift" -o "$work/test"
"$work/test"
