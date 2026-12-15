#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-capture-trigger.XXXXXX)"
trap 'rm -rf "$work"' EXIT
cp "$repo/Tests/CaptureTriggerChecks.swift" "$work/main.swift"
xcrun swiftc "$repo/Squirky/CaptureTrigger.swift" "$work/main.swift" -o "$work/check"
"$work/check"
