#!/usr/bin/env python3
"""The Mac job's change filter cannot skip a guarded file, and does skip a web change."""
import re
import subprocess
from pathlib import Path

import mac_tests as M

ROOT = Path(__file__).resolve().parent.parent
tracked = subprocess.run(["git", "-c", "core.quotePath=false", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
tests = M.mac_tests()
assert {"tools/test_swift_rules.py", "tools/test_copy_plan.py"} <= set(tests), tests

# Every Apple source, harness and Mac test boots a Mac.
must = [p for p in tracked if p.startswith("ArchiveWatch/") or p.startswith("tools/") and p.endswith(".swift")] + tests
assert len(must) > 100
missed = [p for p in must if not M.needs_mac([p])]
assert not missed, missed

# Every repository file a Mac test names in its own text is covered (paths built at run
# time are caught by `mac_tests.py trace` on the Mac).
for t in tests + ["tools/test_share_crossplatform.sh"]:
    code = re.sub(r'(?m)^\s*#.*$|"""(?:.|\n)*?"""', "", (ROOT / t).read_text())   # prose names files too
    named = [s for s in re.findall(r"""["' ]([\w./-]+\.\w+)""", code) if s in tracked]
    loose = [s for s in named if not M.guarded(s)]
    assert not loose, f"{t} names {loose}"

# A web, Android, Roku, pipeline or docs change does not; one guarded file among them does.
web = ["watch.js", "watch.css", "index.html", "sw.js", "js/drivesync.js", "worker/src/mcp.js",
       "android/app/build.gradle.kts", "roku/components/CopyPlan.brs", "tools/build_catalog_index.py", "DECISIONS.md"]
assert not M.needs_mac(web), [p for p in web if M.guarded(p)]
assert M.needs_mac(web + ["ArchiveWatch/ArchiveWatch/Services/TitleOrder.swift"])
assert M.needs_mac([]), "an unreadable change must build"

# The workflow asks this file, and anything but a plain "false" builds.
wf = (ROOT / ".github/workflows/tests.yml").read_text()
assert "python3 tools/mac_tests.py changed" in wf and "needs.changes.outputs.mac != 'false'" in wf
# git quotes a non-ASCII name unless told not to, and a quoted name matches nothing.
assert "git -c core.quotePath=false diff" in wf and "git diff" not in wf
assert "run_all_tests.sh linux" in wf and "run_all_tests.sh mac" in wf
print(f"PASS: {len(must)} guarded files boot the Mac; {len(web)} web and other files do not")
