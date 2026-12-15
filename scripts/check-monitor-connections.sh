#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-monitor-connections.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/AudioRouteFallback.swift" "$repo/Squirky/MonitorConnectionRules.swift" "$repo/Tests/MonitorConnectionChecks.swift" -o "$work/test"
"$work/test"
