#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d /tmp/squirky-screenshot-document.XXXXXX)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library "$repo"/Squirky/MacshotCore/*.swift \
  "$repo/Squirky/ScreenshotDocument.swift" "$repo/Tests/ScreenshotDocumentChecks.swift" -o "$work/check"
"$work/check"
