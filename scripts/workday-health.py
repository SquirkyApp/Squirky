"""One bounded run. Save aggregate data locally, including partial evidence on interruption."""
import argparse
import datetime
import json
import os
from pathlib import Path
import runpy
import statistics
import time

health = runpy.run_path(str(Path(__file__).with_name("pilot-health.py")))
diagnostics = Path.home() / "Library/Application Support/Squirky/Diagnostics"


def write_report(folder, result):
    tmp = folder / "report.tmp"
    tmp.write_text(json.dumps(result, indent=2) + "\n")
    tmp.replace(folder / "report.json")


def run(folder, seconds, interval):
    folder.mkdir(mode=0o700, parents=True, exist_ok=False)
    age = health["input_clock"]()
    result = dict(status="running", started=datetime.datetime.now().astimezone().isoformat(),
                  target_seconds=seconds, interval=interval)
    write_report(folder, result)
    rss = []
    cpu = idle = idle_cpu = elapsed = 0.0
    previous = None
    gaps = 0
    try:
        with (folder / "samples.jsonl").open("x", buffering=1) as log:
            while True:
                pid, memory, used = health["sample"]()
                now = time.monotonic()
                wall = time.time()
                row = dict(timestamp=round(wall, 2), rss_kib=memory)
                if previous:
                    if pid != previous_pid or used < previous_cpu:
                        raise SystemExit("Squirky process changed during measurement.")
                    duration = now - previous
                    if duration > interval + 2 or abs(wall - previous_wall - duration) > 2:
                        gaps += 1
                        row["gap"] = True
                    elif duration > 0:
                        delta = used - previous_cpu
                        elapsed += duration
                        cpu += delta
                        row.update(seconds=round(duration, 3), cpu_percent=round(100 * delta / duration, 3),
                                   idle=age() >= duration + 8)
                        if row["idle"]:
                            idle += duration
                            idle_cpu += delta
                previous, previous_wall, previous_pid, previous_cpu = now, wall, pid, used
                rss.append(memory)
                try:
                    state = json.loads((diagnostics / "zone-tabs.json").read_bytes())
                    for key in ("groups", "reservedWindows", "reservationFailures"):
                        if isinstance(state, dict) and type(state.get(key)) is int:
                            row[key] = state[key]
                except (OSError, ValueError):
                    pass
                print(json.dumps(row), file=log)
                result.update(samples=len(rss), measured_seconds=round(elapsed, 2), gaps=gaps,
                              latest_timestamp=row["timestamp"], rss_start_kib=rss[0], rss_latest_kib=memory,
                              rss_peak_kib=max(rss), rss_median_kib=statistics.median(rss),
                              cpu_percent_one_core=round(100 * cpu / elapsed, 3) if elapsed else None,
                              idle_seconds=round(idle, 2),
                              idle_cpu_percent_one_core=round(100 * idle_cpu / idle, 3) if idle else None)
                if elapsed >= seconds:
                    result["status"] = "complete"
                write_report(folder, result)
                if elapsed >= seconds:
                    return
                time.sleep(min(interval, seconds - elapsed))
    except (Exception, SystemExit, KeyboardInterrupt) as error:
        result.update(status="interrupted", reason=str(error) if isinstance(error, SystemExit) else type(error).__name__)
        write_report(folder, result)
        raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--seconds", type=int, default=28800)
    parser.add_argument("--interval", type=int, default=30)
    args = parser.parse_args()
    if not 1 <= args.interval <= args.seconds <= 86400:
        parser.error("Invalid interval or duration")
    os.umask(0o077)
    run(args.folder, args.seconds, args.interval)
