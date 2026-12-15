#!/bin/bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
check_directory="$(mktemp -d -t squirky-audio-mapping)"
check_source="$check_directory/check.swift"
trap 'rm -f "$check_source"; rmdir "$check_directory"' EXIT
cat "$repo_root/Squirky/AudioVolumeMapping.swift" > "$check_source"
cat >> "$check_source" <<'SWIFT'
for step in 1...10000 {
    let position = 0.001 + 0.999 * Double(step)/10000
    let db = AudioVolumeMapping.managedDecibels(for: position)
    precondition(abs(AudioVolumeMapping.managedPosition(forDecibels: db)-position)<1e-12)
    precondition(abs(db-(-30+30*position))<1e-12)
}
precondition(abs(AudioVolumeMapping.managedDecibels(for: 0.5) + 15)<1e-12)
precondition(AudioVolumeMapping.managedPosition(forDecibels: -120)==0)
precondition(AudioVolumeMapping.managedDecibels(for: .nan)==(-30))
print("PASS: managed equal-dB calibration and 10000 round trips")
for current in [0.1, 0.25, 0.5, 0.75] {
    for step in [1.0/16, 1.0/64] {
        let raised = AudioVolumeMapping.managedPosition(after: step, from: current)
        let lowered = AudioVolumeMapping.managedPosition(after: -step, from: current)
        let db = AudioVolumeMapping.managedDecibels(for: current)
        precondition(abs(AudioVolumeMapping.managedDecibels(for: raised)-db-step*32)<1e-10)
        precondition(abs(AudioVolumeMapping.managedDecibels(for: lowered)-db+step*32)<1e-10)
        precondition(abs(AudioVolumeMapping.managedPosition(after: -step, from: raised)-current)<1e-10)
    }
}
for step in [1.0/16, 1.0/64] {
    for i in 0...10000 {
        let current = Double(i)/10000
        let raised = AudioVolumeMapping.managedPosition(after: step, from: current)
        let lowered = AudioVolumeMapping.managedPosition(after: -step, from: current)
        precondition(raised >= current && raised <= 1)
        precondition(lowered <= current && lowered >= 0)
    }
}
var keyLevel = 1.0
for _ in 0..<31 { keyLevel = AudioVolumeMapping.managedPosition(after: -1.0/16, from: keyLevel) }
precondition(keyLevel == 0)
precondition(AudioVolumeMapping.managedPosition(after: -1.0/16, from: 0)==0)
precondition(AudioVolumeMapping.managedPosition(after: 1.0/16, from: 0)>0)
precondition(AudioVolumeMapping.managedPosition(after: 1.0/16, from: 1)==1)
print("PASS: normal/fine keyboard dB steps, reversibility, reachable silence and unity")
let inputs = [-Double.infinity, Double.nan, -1, 0, 0.0001, 0.1, 0.5, 1, 2, Double.infinity]
for floor in [-Double.infinity, Double.nan, -200, -120, -60, -1, 0, 20] {
    for x in inputs {
        let value = AudioVolumeMapping.amplitude(for: x, minimumDecibels: floor)
        precondition(value.isFinite && value >= 0 && value <= 1)
    }
    var previous = 0.0
    for step in 0...10000 {
        let value = AudioVolumeMapping.amplitude(for: Double(step)/10000, minimumDecibels: floor)
        precondition(value >= previous)
        previous = value
    }
    precondition(AudioVolumeMapping.amplitude(for: 0, minimumDecibels: floor) == 0)
    precondition(AudioVolumeMapping.amplitude(for: 1, minimumDecibels: floor) == 1)
}
precondition(abs(AudioVolumeMapping.amplitude(for: 0.5) - pow(10, -30.0/20)) < 1e-12)
for range in [(-60.0, 0.0), (-25.0, 0.0), (-96.0, 6.0)] {
    for step in 0...10000 {
        let position = Double(step) / 10000
        let db = AudioVolumeMapping.decibels(for: position, minimumDecibels: range.0, maximumDecibels: range.1)
        let restored = AudioVolumeMapping.position(forDecibels: db, minimumDecibels: range.0, maximumDecibels: range.1)
        precondition(abs(restored - position) < 1e-12)
        if step > 0 {
            let prior = AudioVolumeMapping.decibels(for: Double(step - 1) / 10000, minimumDecibels: range.0, maximumDecibels: range.1)
            precondition(abs(db - prior - (range.1-range.0)/10000) < 1e-12)
        }
    }
}
precondition(AudioVolumeMapping.position(forDecibels: .nan) == 0)
precondition(AudioVolumeMapping.decibels(for: .nan) == -60)
print("PASS: 30003 dB round trips and uniform dB increments;")
print("PASS: 80008 monotonic samples, 80 finite/bounded edge cases, silence/unity endpoints, amplitude dB conversion")
SWIFT
swift "$check_source"
