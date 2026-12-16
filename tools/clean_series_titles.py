#!/usr/bin/env python3
"""Run the uploader-title rules over television's own files.

Films pass through remediate_catalog at every publish. A show's page reads
series/{slug}.json, which the TV builders write from archive.org and TVmaze and
no cleaner ever read. Runs in tv-canonical after the builders and before the
commit, so a show found next week is cleaned the day it arrives. Idempotent.

  tools/clean_series_titles.py [--dry-run]
"""
import argparse
import json
import sys
from pathlib import Path

import uploader_titles as U

SERIES = Path(__file__).resolve().parent.parent / "series"


def clean_spine(d):
    """Clean a spine in place -> how many titles changed. Its id and file name,
    which links and favorites carry, never change with them."""
    n = 0
    for row in [d] + [e for s in d.get("seasons") or [] for e in s.get("episodes") or []]:
        t = row.get("title")
        if t and (c := U.clean(t, {"archiveID": row.get("archiveID")})) != t:
            row["title"] = c
            n += 1
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    dry = ap.parse_args().dry_run
    total = files = 0
    for f in sorted(SERIES.glob("*.json")):
        raw = f.read_text(encoding="utf-8")
        d = json.loads(raw)
        if n := clean_spine(d):
            total, files = total + n, files + 1
            if not dry:
                indent = None if "\n" not in raw.strip() else 2 if raw.startswith('{\n  "') else 1
                f.write_text(json.dumps(d, ensure_ascii=False, indent=indent) + ("\n" if raw.endswith("\n") else ""),
                             encoding="utf-8")
    print(f"[series-titles] {'would clean' if dry else 'cleaned'} {total} title(s) in {files} file(s)")


if __name__ == "__main__":
    sys.exit(main())
