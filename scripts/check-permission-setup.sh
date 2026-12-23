#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
sed '/^struct PermissionSetup:/,$d' Squirky/PermissionSetup.swift > "$work/main.swift"
cat >> "$work/main.swift" <<'SWIFT'
enum DeskSettings {
    enum Page { case privacy }
    static func show(_ page: Page) { fatalError("No real UI in policy tests") }
}
for (initial, response, effective, expected, prompts, denied) in [
    (true, false, true, true, 0, 0),
    (false, true, true, true, 1, 0),
    (false, false, false, false, 1, 1),
    (false, true, false, false, 1, 1),
    (false, false, true, true, 1, 0)
] {
    var calls = 0, setups = 0
    let allowed = CapturePermission.request(check: { calls == 0 ? initial : effective },
        prompt: { calls += 1; return response }, denied: { setups += 1 })
    precondition(allowed == expected && calls == prompts && setups == denied)
}
print("Passed capture preflight, first grant, denied, pending relaunch and independent settings change")
SWIFT
swift "$work/main.swift"
