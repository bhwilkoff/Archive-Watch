#!/usr/bin/env python3
"""A Roku row or tile draws nothing until its init() has finished.

Measures: the list writes a component's fields while init() may still be
running, so their observers can meet nodes that are not set yet. Guards that
named some of the nodes missed others, and 1.0.82 crashed in setSize on m.meta
(PosterTile) and m.tileRule (GridTile). For every component with itemContent,
each observer must return until m.ready, and init() must set m.ready after its
last FindNode and before its first call to an observer.

If it fails: put `if m.ready <> true then return` first in the handler, or move
`m.ready = true` below the line that finds the node.

    python3 tools/test_roku_tile_init.py
"""
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

COMPONENTS = Path(__file__).resolve().parent.parent / "roku/components"
GATE = "if m.ready <> true"

fails, seen = [], 0
for xml in sorted(COMPONENTS.glob("*.xml")):
    fields = list(ET.parse(xml).getroot().iter("field"))
    if not any(f.get("id") == "itemContent" and f.get("onChange") for f in fields):
        continue
    seen += 1
    code = "\n".join(l for l in xml.with_suffix(".brs").read_text().splitlines()
                     if not l.lstrip().startswith("'"))
    subs = {m[1]: m[2] for m in re.finditer(r"(?ms)^sub (\w+)\(\)\n(.*?)^end sub", code)}
    handlers = {f.get("onChange") for f in fields if f.get("onChange")}
    for name in sorted(handlers):
        if not subs.get(name, "").lstrip().startswith(GATE):
            fails.append(f"{xml.stem}.{name} draws before init() has finished")
    init = subs.get("init", "")
    ready = init.find("m.ready = true")
    calls = [m.start() for n in handlers for m in re.finditer(rf"\b{n}\(\)", init)]
    finds = [m.start() for m in re.finditer(r"FindNode\(", init)]
    if ready < 0 or (finds and ready < max(finds)) or (calls and ready > min(calls)):
        fails.append(f"{xml.stem}.init() sets m.ready in the wrong place")

if not seen:
    fails.append("no component with itemContent was found")
for f in fails:
    print("FAIL " + f)
if not fails:
    print(f"PASS {seen} row and tile components draw only once init() has finished")
sys.exit(1 if fails else 0)
