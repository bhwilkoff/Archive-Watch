#!/usr/bin/env python3
"""
What every agent reads at the start stays short, in one place, and safe for the owner's Mac.

AGENTS.md holds the app's own facts and docs/AGENT-RULES.md the method every app shares.
This file is the template's and is the same in every app.

MEASURES (function): an agent starts with this app's facts, the shared method once, and no leave to start a simulator on the owner's Mac
IF RED (2): shorten AGENTS.md, or move the rule to its one home, before merging; a session would start on a long, doubled, or unsafe set of rules
SEEN RED: CLAUDE.md: `@docs/AGENT-RULES.md` -> `@docs/OTHER-RULES.md`

Run: python3 tools/test_agent_rules.py   (exit 0 = pass)
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIMIT = 8_000         # AGENTS.md alone
START_LIMIT = 15_000  # CLAUDE.md and everything it imports: a log imported whole breaks this
SAME = 60             # characters in a row that count as the same rule written twice
RULES = "docs/AGENT-RULES.md"
READ_BY_AGENTS = ["AGENTS.md", "AGENTS-SHORT.md", "CLAUDE.md", "GEMINI.md", RULES, "docs/AGENT-NOTES.md"]
CREATED_LATER = {"docs/DATA-CONTRACT.md", "docs/SESSION-LOG.md", "docs/IPAD-DESIGN.md"}

DEVICE = r"(?<![-\w])(?:simulators?|emulators?|sims?|avds?)(?![-\w])"
START = re.compile(rf"\b(?:boot|launch|run|start|open|use|pick|choose|select)(?:s|ing)?\b[^.;]*{DEVICE}"
                   rf"|{DEVICE}[^.;]*\b(?:boot|launch|run|start|open|use)(?:s|ing)?\b"
                   r"|\bsimctl (?:boot|launch|install)\b|\bemulator -avd\b", re.I)
REFUSED = re.compile(rf"\b(?:never|no|do not|don't)\b[^.;]*(?:{DEVICE}|\bsimctl)|{DEVICE}[^.;]*\bnever\b"
                     r"|\bonly in (?:cloud )?CI\b", re.I)
LIMITED = re.compile(r"\bat a time\b|\bmore than\b|\btwo\b|\bparallel\b", re.I)  # a limit is still leave

fails = []


def check(ok, what, detail=""):
    print(f"  {'PASS' if ok else 'FAIL'}  {what}" + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        fails.append(what)


def read(name):
    path = ROOT / name
    return path.read_text() if path.is_file() else ""


def flat(text):
    return re.sub(r"[\s*`]+", " ", text).strip().lower()


def shared_run(a, b, n=SAME):
    """The first n characters that both texts hold, however their lines are wrapped."""
    a, b = flat(a), flat(b)
    seen = {b[i:i + n] for i in range(len(b) - n + 1)}
    return next((a[i:i + n] for i in range(len(a) - n + 1) if a[i:i + n] in seen), "")


def repeated_sections(text):
    """`## ` sections that come twice in one file, by heading or by what they say."""
    text = re.sub(r"^```.*?^```", lambda m: m.group().replace("#", ""), text, flags=re.M | re.S)
    seen, twice = set(), []
    for part in re.split(r"^(?=## )", text, flags=re.M)[1:]:
        head, _, body = part.partition("\n")
        keys = {flat(head)} | ({flat(body)} if len(flat(body)) > SAME else set())
        if keys & seen:
            twice.append(head.strip())
        seen |= keys
    return twice


def simulator_leave(text):
    """Sentences that let an agent start a simulator or emulator."""
    sentences = re.split(r"(?<=[.;:!?])\s+(?=[A-Z*`-])|\n\s*(?:[-*|#]|\d+\.)\s*|\n\s*\n", text)
    return [flat(s) for s in sentences if START.search(flat(s))
            and (LIMITED.search(flat(s)) or not REFUSED.search(flat(s)))]


def imports(name, seen=None):
    """The file and every file its @lines bring in."""
    seen = {} if seen is None else seen
    path = (ROOT / name).resolve()
    if path in seen or not path.is_file():
        return seen
    text = path.read_text()
    seen[path] = len(text.encode())
    for line in re.findall(r"^@(\S+)\s*$", text, re.M):
        imports(path.parent / line, seen)
    return seen


# The simulator reader is the one part that can miss quietly, so it is held to sentences
# these files really carried, and to the ones that replaced them.
for said in ("**Simulator/emulator discipline:** boot ONE at a time; parallel-booting wedges both.",
             "Never run more than one simulator.", "`simctl launch` opens any screen."):
    check(simulator_leave(said), f"reads as leave: {said[:50]}")
for said in ("Simulators and emulators run only in cloud CI, never on the owner's computer.",
             "Test on real devices only, never emulators.", "The simulator is lenient about the filesystem."):
    check(not simulator_leave(said), f"reads as no leave: {said[:50]}")

agents, rules = read("AGENTS.md"), read(RULES)
size = len(agents.encode())
check(0 < size <= LIMIT, f"AGENTS.md is at most {LIMIT:,} bytes", f"{size:,} bytes")
check(bool(rules), f"{RULES} is here")
check(RULES in agents, f"AGENTS.md tells every agent to read {RULES}")
twice = shared_run(agents, rules)
check(not twice, f"AGENTS.md repeats nothing from {RULES}", f'both say "{twice}"')

for name in READ_BY_AGENTS:
    leave = simulator_leave(read(name))
    check(not leave, f"{name} gives no leave to start a simulator", " / ".join(leave)[:300])
    again = repeated_sections(read(name))
    check(not again, f"{name} holds each section once", ", ".join(again))

loaded = imports("CLAUDE.md")
names = {str(p.relative_to(ROOT.resolve())) for p in loaded}
check({"AGENTS.md", RULES} <= names, "CLAUDE.md loads both files", ", ".join(sorted(names)))
check(sum(loaded.values()) <= START_LIMIT, f"what Claude Code loads at the start is at most {START_LIMIT:,} bytes",
      ", ".join(f"{p.name} {n:,}" for p, n in loaded.items()))
if read("GEMINI.md"):
    names = {str(p.relative_to(ROOT.resolve())) for p in imports("GEMINI.md")}
    check({"AGENTS.md", RULES} <= names, "GEMINI.md loads both files", ", ".join(sorted(names)))

linked = set(re.findall(r"`((?:docs|tools|\.claude)/[^`\s<>*{}]+)`", agents))
linked |= set(re.findall(r"\]\(((?:docs|tools|\.claude)/[^)\s#]+)", agents))
gone = sorted(p for p in linked if p not in CREATED_LATER and not (ROOT / p.rstrip("/")).exists())
check(not gone, "every doc and tool AGENTS.md names exists", ", ".join(gone))

print(f"\n{'FAIL' if fails else 'PASS'}: {len(fails)} failure(s)")
sys.exit(1 if fails else 0)
