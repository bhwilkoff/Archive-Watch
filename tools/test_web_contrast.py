#!/usr/bin/env python3
"""Text on the web viewer's colors reads at 4.5:1 (WCAG 1.4.3). If this fails,
a link or a button label is hard to read: change the token in watch.css."""
import re
import sys
from pathlib import Path

css = (Path(__file__).resolve().parent.parent / "watch.css").read_text()
tokens = dict(re.findall(r"(--[\w-]+):\s*(#[0-9A-Fa-f]{6})\b", css))


def light(hex_):
    parts = [int(hex_[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    r, g, b = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in parts]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def ratio(a, b):
    hi, lo = sorted((light(a), light(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


assert ratio("#0047FF", "#0A0A0A") < 4.5, "control: the fill blue fails as text"
bad = [f"{fg} on {bg}: {ratio(tokens[fg], tokens[bg]):.2f}" for fg, bg in
       (("--color-link", "--bg"), ("--color-link", "--bg-raise"), ("--on-primary", "--color-primary"),
        ("--text-dim", "--bg-raise")) if ratio(tokens[fg], tokens[bg]) < 4.5]
for rule in re.findall(r"[^{}]*\{[^{}]*\}", css):
    body = rule[rule.index("{"):]
    if re.search(r"background:\s*var\(--color-primary\)", body) and re.search(r"(?<![-\w])color:\s*(#fff\b|white)", body):
        bad.append("white text on orange: " + rule[:rule.index("{")].strip().splitlines()[-1])
print("\n".join(bad) or "PASS web text contrast")
sys.exit(bool(bad))
