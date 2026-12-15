#!/usr/bin/env python3
"""Read-only local pilot measurement. Does not change settings or send data."""
import argparse
import ctypes
import json
import statistics
import subprocess
import time
from pathlib import Path


def input_clock():
    # Query only elapsed time since activity. Never read input contents.
    cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    age = cg.CGEventSourceSecondsSinceLastEventType
    age.restype = ctypes.c_double
    age.argtypes = [ctypes.c_int32, ctypes.c_uint32]
    return lambda: min(age(0, kind) for kind in (1, 3, 25, 10, 22))


def sample():
    rows = subprocess.check_output(["/bin/ps", "-axo", "pid=,rss=,time=,comm="], text=True)
    matches = [row.split(None, 3) for row in rows.splitlines()
               if row.endswith("/Applications/Squirky.app/Contents/MacOS/Squirky")]
    if len(matches) != 1:
        raise SystemExit("Expected one installed Squirky process.")
    pid, rss, cpu, _ = matches[0]
    seconds = 0.0
    for part in cpu.split(":"):
        seconds = 60 * seconds + float(part)
    return pid, int(rss), seconds


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--interval", type=int, default=5)
    args = parser.parse_args()
    if not 1 <= args.interval <= args.seconds <= 86400:
        parser.error("Use 1 ≤ interval ≤ seconds ≤ 86400.")
    age = input_clock()
    idle_seconds = idle_cpu = 0.0
    pid, rss, cpu = sample()
    samples = [rss]
    start = previous = time.monotonic()
    previous_cpu = cpu
    while time.monotonic() - start < args.seconds:
        time.sleep(min(args.interval, max(0, args.seconds - (time.monotonic() - start))))
        current, rss, used = sample()
        if pid != current or used < cpu:
            raise SystemExit("Squirky restarted during measurement.")
        now = time.monotonic()
        duration = now - previous
        if duration <= args.interval + 1 and age() >= 8 + duration:
            idle_cpu += used - previous_cpu
            idle_seconds += duration
        previous, previous_cpu = now, used
        samples.append(rss)
    elapsed = time.monotonic() - start
    result = dict(seconds=round(elapsed, 1), cpu_percent_one_core=round(100 * (used - cpu) / elapsed, 2),
                  rss_start_kib=samples[0], rss_end_kib=samples[-1], rss_peak_kib=max(samples),
                  rss_median_kib=statistics.median(samples))
    result["idle_seconds"] = round(idle_seconds, 1)
    result["idle_cpu_percent_one_core"] = round(100 * idle_cpu / idle_seconds, 2) if idle_seconds else None
    report = Path.home() / "Library/Application Support/Squirky/Diagnostics/zone-tabs.json"
    if report.is_file():
        state = json.loads(report.read_bytes())
        for key in ("groups", "reservationFailures", "reservedWindows"):
            if type(state.get(key)) is int:
                result[key] = state[key]
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
