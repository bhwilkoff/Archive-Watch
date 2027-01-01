#!/usr/bin/env python3
"""Public Domain Day says the same thing on every app: the reminders are the
owner's approved A wording, to the letter, and no class is older than 1923."""
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
DOC = (REPO / "docs/PUBLIC-DOMAIN-DAY-COPY.md").read_text()
SWIFT = (REPO / "ArchiveWatch/ArchiveWatch/Services/PublicDomainReminders.swift").read_text()
KOTLIN = (REPO / "android/app/src/main/java/app/archivewatch/android/data/PublicDomainDay.kt").read_text()
CARD = (REPO / "android/app/src/main/java/app/archivewatch/android/ui/PublicDomainReminderCard.kt").read_text()
TAXONOMY = (REPO / "ArchiveWatch/ArchiveWatch/Models/Taxonomy.swift").read_text()

want = re.findall(r"^- A: \*\*(.+?)\*\* / (.+)$", DOC, re.M)
assert len(want) == 3, "the document's three A reminders"
button = re.search(r"^- Button: (.+)$", DOC, re.M)[1]
line = re.search(r"^- Line under it: (.+)$", DOC, re.M)[1]
after = re.search(r"^- After tapping: (.+)$", DOC, re.M)[1]


def missing(text, strings):
    return [s for s in strings if f'"{s}"' not in text]


words = [s for pair in want for s in pair] + [line]
assert missing(SWIFT.replace("Tonight would", "Tonight could"), words), "the control: one changed word is caught"
bad = [f"Swift: {s}" for s in missing(SWIFT, words + [button, after])]
bad += [f"Kotlin: {s}" for s in missing(KOTLIN, words)] + [f"Kotlin card: {s}" for s in missing(CARD, [button, after])]
days = [(2026, 12, 30), (2027, 1, 1), (2027, 1, 6)]
if [tuple(map(int, m)) for m in re.findall(r"year: (\d+), month: (\d+), day: (\d+)", SWIFT)][:3] != days:
    bad.append("Swift: the three days")
if [tuple(map(int, m)) for m in re.findall(r"Reminder\(\d+_\d, (\d+), (\d+), (\d+)", KOTLIN)] != days:
    bad.append("Kotlin: the three days")
# One clock for the age line on every app: the pipeline's US date (tools/us_date.py).
roku = (REPO / "roku/components/Capability.brs").read_text()
if "function AWLastPublicDomainYear()" not in roku or "d.AsSeconds() - 8 * 3600" not in roku:
    bad.append("Roku: the age line reads the US date")
for name in ("HomeTask.brs", "BrowseScreen.brs"):
    text = (REPO / "roku/components" / name).read_text()
    if "AWLastPublicDomainYear()" not in text or "GetYear() - 96" in text:
        bad.append(f"Roku {name}: computes its own age line")
if "firstClass = 1923" not in TAXONOMY or "FIRST_CLASS = 1923" not in KOTLIN:
    bad.append("the first class is 1923 on both")
print("\n".join(bad) or "PASS: three reminders, the button and the calendar match the document")
sys.exit(1 if bad else 0)
