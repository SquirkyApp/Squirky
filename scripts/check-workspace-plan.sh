#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-workspace-plan.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo/Squirky/WorkspacePlan.swift" "$repo/Tests/WorkspacePlanChecks.swift" -o "$work/test"
"$work/test"
