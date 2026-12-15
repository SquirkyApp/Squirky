#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-meeting.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/MeetingMode.swift" \
    "$repo/Tests/MeetingModeChecks.swift" -o "$work/check"
"$work/check"
