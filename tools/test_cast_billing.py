#!/usr/bin/env python3
"""The stars first, and never another film's (tools/cast_billing.py)."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from cast_billing import billed  # noqa: E402

tmdb = [{"name": n, "order": i, "id": i, "character": c} for i, (n, c) in enumerate(
    [("Cary Grant", "Walter"), ("Rosalind Russell", "Hildy"), ("Ralph Bellamy", "Bruce"), ("Ralph Dunn", "Man (uncredited)"),
     ("Pat West", "Warden"), ("Théodor Pištěk", "Man")])]
extras = [{"name": "Ralph Dunn", "order": 0, "profilePath": "/kept.jpg"}, {"name": "Pat West", "order": 1}]
new, _ = billed(extras, list(reversed(tmdb)))
assert [c["name"] for c in new[:2]] == ["Cary Grant", "Rosalind Russell"] and [c["order"] for c in new] == list(range(6))
assert new[3]["profilePath"] == "/kept.jpg", "a photo we hold survives"
assert billed([{"name": "Paul Winfield"}, {"name": "Rita Tushingham"}], tmdb) == (None, "a different cast")
assert billed(extras + [{"name": "Cary Grant"}] + [{"name": f"Z{i}"} for i in range(9)], tmdb)[0], "three shared names prove a film"
assert billed([{"name": "Theodor Pistek"}], tmdb)[0], "an accent is not a different actor"
assert billed(new, tmdb) == (None, "already so"), "the second run changes nothing"
assert billed(extras, None) == (None, "no credits") and billed(extras, []) == (None, "no credits")
assert len(billed([{"name": "A0"}], [{"name": f"A{i}", "order": i} for i in range(30)])[0]) == 10
print("PASS: the stars first, the same film only")
