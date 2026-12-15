#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
driver="${1:-/tmp/SquirkyAudio-build/SquirkyAudio.driver}"
out="${2:-/tmp/SquirkyAudio-Local.pkg}"
stage="$(mktemp -d -t squirky-audio-pkg)"
trap 'rm -rf "$stage"' EXIT
codesign --verify --strict "$driver"
mkdir -p "$stage/Library/Audio/Plug-Ins/HAL"
ditto "$driver" "$stage/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver"
pkgbuild --root "$stage" --ownership recommended --scripts "$repo/scripts/installer-audio" --identifier org.squirky.AudioDriver.local --version 1.2.0 --install-location / "$out"
shasum -a 256 "$out"
printf 'Installer prepared, not installed: %s\n' "$out"
