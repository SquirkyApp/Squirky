#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d -t squirky-project-launcher)"
trap '/usr/bin/find "$work" -depth -delete' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/ProjectLauncher.swift" "$repo/Tests/ProjectLauncherChecks.swift" -o "$work/test"
"$work/test"
