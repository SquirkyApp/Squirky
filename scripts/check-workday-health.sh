#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
from pathlib import Path
import json
import runpy
import tempfile
from unittest.mock import patch

run = runpy.run_path("scripts/workday-health.py")["run"]

def simulate(folder, samples, times, wall):
    with patch("time.sleep"), patch("time.monotonic", side_effect=times), patch("time.time", side_effect=wall), \
         patch.dict(run.__globals__, diagnostics=folder.parent, health=dict(
             sample=iter(samples).__next__, input_clock=lambda: iter([0, 90]).__next__)):
        run(folder, 60, 30)

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    # Run the production interval count with a synthetic clock and one PID.
    target = root / "day"
    times = list(range(1, 28802, 30))
    samples = [(7, 100 + i % 3, i * .03) for i in range(len(times))]
    with patch("time.sleep"), patch("time.monotonic", side_effect=times), patch("time.time", side_effect=times), \
         patch.dict(run.__globals__, diagnostics=root, health=dict(
             sample=iter(samples).__next__, input_clock=lambda: lambda: 50)):
        run(target, 28800, 30)
    day = json.loads((target / "report.json").read_text())
    assert day["status"] == "complete" and day["samples"] == 961
    assert day["idle_seconds"] == 28800 and day["idle_cpu_percent_one_core"] == .1
    diagnostic = root / "zone-tabs.json"
    diagnostic.write_text('{"groups":2,"secret":"ignore","reservedWindows":true}')
    samples = [(2, 80, 2), (2, 120, 2.9), (2, 90, 3), (2, 95, 3.03)]
    dest = root / "good"
    simulate(dest, samples, [1,31,61,91], [1,31,3661,3691])
    report = json.loads((dest/"report.json").read_text())
    assert report["status"] == "complete" and report["gaps"] == 1
    assert report["measured_seconds"] == 60 and report["idle_seconds"] == 30
    assert report["cpu_percent_one_core"] == 1.55 and report["idle_cpu_percent_one_core"] == .1
    rows = [json.loads(line) for line in (dest/"samples.jsonl").read_text().splitlines()]
    assert len(rows) == 4 and rows[2]["gap"]
    assert all(r["groups"] == 2 and "secret" not in r and "reservedWindows" not in r for r in rows)
    diagnostic.write_text("{")
    dest = root / "invalidated"
    try:
        simulate(dest, [samples[0], (3, 20, 1)], [1,31], [1,31])
    except SystemExit:
        pass
    else:
        raise AssertionError("App replacement invalidates a run")
    report = json.loads((dest/"report.json").read_text())
    assert report["status"] == "interrupted" and report["samples"] == 1
    try:
        simulate(dest, [], [], [])
    except FileExistsError:
        pass
    else:
        raise AssertionError("Never overwrite previous evidence")
print("PASS: workday checkpoints, sleep exclusion, restart, redaction and duplicate runs")
PY
