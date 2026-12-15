#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import contextlib
import io
import json
import runpy
import tempfile
from pathlib import Path
from unittest.mock import patch

main = runpy.run_path("scripts/pilot-health.py")["main"]

def measure(ages, samples):
    output = io.StringIO()
    with tempfile.TemporaryDirectory() as home, patch.object(Path, "home", return_value=Path(home)), \
         patch("sys.argv", ["pilot-health", "--seconds", "10", "--interval", "5"]), \
         patch("time.sleep"), patch("time.monotonic", side_effect=[0,0,0,5,5,5,10,10,10]), \
         patch.dict(main.__globals__, input_clock=lambda: iter(ages).__next__, sample=iter(samples).__next__), \
         contextlib.redirect_stdout(output):
        main()
    return json.loads(output.getvalue())

samples = [(1, 150, 0), (1, 200, .25), (1, 100, .27)]
mixed = measure([12, 13], samples)
assert mixed["idle_seconds"] == 5 and mixed["idle_cpu_percent_one_core"] == .4
assert mixed["cpu_percent_one_core"] == 2.7 and mixed["rss_peak_kib"] == 200
assert measure([0, 0], samples)["idle_cpu_percent_one_core"] is None
try:
    measure([20], [samples[0], (2, 100, .2)])
except SystemExit as stop:
    assert "restarted" in str(stop)
else:
    raise AssertionError("Restarted process must invalidate the sample")
print("PASS: measured idle time, mixed use, no eligible samples and process restart")
PY
