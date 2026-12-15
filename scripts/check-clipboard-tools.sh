#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-clipboard.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macos12.0" "$repo/Squirky/ClipboardTools.swift" "$repo/Tests/ClipboardToolsChecks.swift" -o "$work/check"
"$work/check"
