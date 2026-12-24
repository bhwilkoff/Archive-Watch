#!/usr/bin/env python3
"""Roku's copy of the copy-plan rule runs only on a Roku (contentId selftest:copyplan): its
cases must be the ones test_copy_plan.py holds Swift to. Text only, so it runs anywhere."""
import re
from pathlib import Path

R = Path(__file__).resolve().parent.parent
main = (R / "tools/test_copy_plan.py").read_text()
brs = (R / "roku/components/CopyPlan.brs").read_text()
wants = re.findall(r'check\("([^"]+)", .*?\[((?:"[^"]*"(?:, )?)*)\]\)\n', main[main.index("var bad"):], re.S)[:-1]
assert wants, "no cases read out of test_copy_plan.py"
for want in wants:
    line = " ".join(w.split(":")[-1] for w in re.findall(r'"([^"]*)"', want[1]))
    assert f'w: "{line}"' in brs, f"Roku's CopyPlan has no case answering {line!r}"
print(f"PASS: Roku's CopyPlan answers the same {len(wants)} cases")
