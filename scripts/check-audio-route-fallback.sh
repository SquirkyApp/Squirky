#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-route-check.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/AudioRouteFallback.swift" "$repo/Tests/AudioRouteFallbackChecks.swift" -o "$work/test"
"$work/test"
