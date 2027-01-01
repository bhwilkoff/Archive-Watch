#!/usr/bin/env python3
"""A congressional hearing is not a vintage commercial. Run: python3 tools/test_hearings_are_not_ads.py"""
import collections, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import remediate_catalog as R

hearing = {"title": "Commercial Space Transportation", "contentType": "commercial", "year": 2009,
           "collections": ["us_congress", "usgovfilms", "newsandpublicaffairs", "aw_commercials"]}
ad = {"title": "Soap", "contentType": "commercial", "year": 1970, "collections": ["aw_commercials"]}
R.untag_hearings_as_ads([hearing, ad], collections.Counter())
bad = []
if hearing["contentType"] != "newsreel" or "aw_commercials" in hearing["collections"]:
    bad.append(f"a hearing still reads as a commercial: {hearing['contentType']}")
if ad["contentType"] != "commercial" or ad["collections"] != ["aw_commercials"]:
    bad.append("a real commercial was retyped")
print("FAIL " + "; ".join(bad) if bad else "PASS hearings are not commercials")
sys.exit(1 if bad else 0)
