#!/usr/bin/env python3
"""New titles stay clean: the TV pass, the publish-time watch, and their place in the workflows."""
from pathlib import Path

import audit_served_titles as A
import clean_series_titles as C

spine = {"seriesID": "crusade-1951", "title": "CRUSADE IN THE PACIFIC",
         "seasons": [{"episodes": [{"archiveID": "a@e1", "title": "THE PIGEONS FROM HELL"}, {"archiveID": "a@e2", "title": "Fine"}]}]}
assert C.clean_spine(spine) == 2 and C.clean_spine(spine) == 0, "two cleaned, then nothing left to do"
assert spine["title"] == "Crusade in the Pacific" and spine["seriesID"] == "crusade-1951", "its address never moves"

rows = [("a", "Metropolis"), ("b", "SHOUTED TITLE HERE LOUD"), ("c", "Trip to Japan 75482"), ("d", "Film.mp4"),
        ("e", "Home Movie: 004389"), ("f", "1984"), ("g", "Nasa Report")]
found = {k: [i for _, i in v] for k, v in A.audit(rows).items() if v}
assert found == {"shouted": ["b"], "stock or asset number": ["c"], "file name": ["d"], "acronym cased as a word": ["g"]}, found

flows = Path(__file__).resolve().parent.parent / ".github/workflows"
pub, tv = (flows / "publish-db.yml").read_text(), (flows / "tv-canonical.yml").read_text()
assert pub.index("tools/remediate_catalog.py") < pub.index("tools/build_sqlite.py --aliases-out") < pub.index("audit_served_titles.py"), \
    "films are cleaned before the database is built, and the database is checked after"
assert tv.index("build_bundle_series.py --scan") < tv.index("clean_series_titles.py") < tv.index("git push"), \
    "a show's titles are cleaned after the builders and before the commit"
print("PASS: the TV pass, the watch and their order")
