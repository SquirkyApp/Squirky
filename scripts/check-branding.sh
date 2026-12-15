#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library Squirky/Branding.swift Tests/BrandingChecks.swift -o "$work/check"
"$work/check" "$@"
