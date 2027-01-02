#!/usr/bin/env python3
"""Count Gradle's JUnit XML and name what failed, with its message.

    kotlin_results.py RESULTS_DIR [COUNTS_FILE]

COUNTS_FILE gets "pass skip fail" for tools/test_studio_all.sh.
"""
import glob
import sys
import xml.etree.ElementTree as ET


def read(results):
    passed = skipped = 0
    lines, failed = [], 0
    for path in sorted(glob.glob(results + "/*.xml")):
        for case in ET.parse(path).getroot().findall("testcase"):
            name = f"{(case.get('classname') or '').split('.')[-1]}.{case.get('name') or ''}"
            bad = case.find("failure")
            if bad is None:
                bad = case.find("error")
            if case.find("skipped") is not None:
                skipped += 1
                lines.append(f"   SKIPPED {name}")
            elif bad is not None:
                failed += 1
                lines.append(f"   FAIL {name}")
                # Message, then the frames that point into this app.
                trace = (bad.text or "").splitlines()
                ours = [t for t in trace[1:] if "app.archivewatch" in t]
                lines.append(f"        {(bad.get('message') or (trace[0] if trace else ''))[:600]}")
                lines.extend(f"        {t.strip()}" for t in ours[:4])
            else:
                passed += 1
    return passed, skipped, failed, lines


if __name__ == "__main__":
    passed, skipped, failed, lines = read(sys.argv[1])
    print("\n".join(lines + [f"   kotlin: pass={passed} skip={skipped} fail={failed}"]))
    if len(sys.argv) > 2:
        with open(sys.argv[2], "w") as out:
            out.write(f"{passed} {skipped} {failed}\n")
