#!/usr/bin/env python3
"""What the TV lab measured, as a table: report.py RESULTS_DIR (one folder a run, each with result.json)."""
import json, sys
from pathlib import Path

runs = {p.parent.name: json.loads(p.read_text()) for p in sorted(Path(sys.argv[1]).glob("*/result.json"))}
print("## The film on a slow line\n")
print("| Run | Line | Stops before | Stops in all | Usual gap | Stopped for | Memory ahead (least, most) | Saved (most) | Heap (most of cap) | App memory (most) | Crashed |")
print("|---|---|---|---|---|---|---|---|---|---|---|")
for name, r in runs.items():
    if "stops" not in r:
        continue
    s = r["samples"] or [{}]
    top = lambda k, f=max: f([x[k] for x in s if x.get(k) is not None] or [0])
    gaps = sorted(r["seconds_between_stops"])
    print(f"| {name} | {r['line']} | {r['stops_before_the_slow_stretch']} | {len(r['stops'])} | "
          f"{str(gaps[len(gaps) // 2]) + ' s' if gaps else ''} | {r['stopped_for_s']} s | {top('memory_ahead_s', min)} to {top('memory_ahead_s')} s | "
          f"{top('saved_mb')} MB | {top('heap_mb')} of {top('heap_max_mb')} MB | {top('app_mb')} MB | {r['crashed']} |")
print("\n## Every check\n\n| Run | Check | | Measured |\n|---|---|---|---|")
bad = 0
for name, r in runs.items():
    for c in r["checks"]:
        bad += not c["ok"]
        print(f"| {name} | {c['name']} | {'ok' if c['ok'] else '**no**'} | {c['note'][:220].replace('|', '/')} |")
    if r.get("broke"):
        bad += 1
        print(f"| {name} | the run itself | **no** | {r['broke'][:220]} |")
print(f"\n{len(runs)} runs, {bad} checks failed")
