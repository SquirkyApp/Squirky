#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
python3 - "$work" <<'PY'
from pathlib import Path
import sys
src=Path("Squirky/WindowAccess.swift").read_text()
for path in Path("Squirky").glob("*.swift"):
    if path.name!="WindowAccess.swift":
        assert "kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true" not in path.read_text(),path
# Replace system calls with a test double. No real permission requests.
Path(sys.argv[1],"Policy.swift").write_text(src.replace("AXIsProcessTrustedWithOptions(", "mockTrust(").replace("AXIsProcessTrusted()", "mockAny()").replace("NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.activationPolicy == .regular })", 'id == "test.first" || id == "test.second"'))
PY
cp Tests/WindowAccessChecks.swift "$work/main.swift"
xcrun swiftc "$work/Policy.swift" "$work/main.swift" -o "$work/check"
"$work/check"
