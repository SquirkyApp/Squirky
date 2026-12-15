#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-workspace-frames.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/WorkspaceFrameWriter.swift" \
    "$repo/Tests/WorkspaceFrameChecks.swift" -o "$work/check"
"$work/check"
