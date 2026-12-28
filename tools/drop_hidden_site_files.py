#!/usr/bin/env python3
"""The site serves no file of a title the catalog hides (Decisions 027, 175).

deploy-pages copies the tree and unpacks every subtitle folder ever made, so two
kinds of file outlived their title:

    subs/<id>/            the subtitles of a film the rights audit or a removal hides
    series/<slug>.json    the spine of a show hidden under a claim, and the
                          subtitles of its episodes

Run on the built site, once the catalog is fetched. Git and the subtitle release
are not touched, so a title that returns has its files back at the next deploy.
A film hidden because its file is dead keeps its subtitles: that says nothing
against the film. Refuses when more than half the subtitle folders would go,
which is a broken catalog and not a rights decision.

    python3 tools/drop_hidden_site_files.py --site _site
"""
import argparse
import json
import re
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import takedown_lib

REPO = Path(__file__).resolve().parent.parent
MOST = 0.5
REASONS = {"takedown", "series_claim", "hate_propaganda", "slur_title", "racist_film"}
SUBS = re.compile(r"/subs/([^/]+)/")


def hidden_for_rights(it) -> bool:
    """audit_rights stamps `rightsAudit` with the bucket it hides for, and with
    `unhidden_<bucket>` when it shows the title again."""
    if not it or not it.get("excluded"):
        return False
    stamp = it.get("rightsAudit") or ""
    return (it.get("excludedReason") in REASONS or bool(it.get("copyrightClaimEvidence"))
            or bool(stamp and not stamp.startswith("unhidden_")))


def episodes(spine) -> set:
    return {str(e.get("archiveID")) for s in spine.get("seasons") or [] for e in s.get("episodes") or []}


def plan(items, table, subs, spines) -> tuple[set, set]:
    """(subtitle folders, spine slugs) to leave out. `subs` is the folder names,
    `spines` is {slug: spine}."""
    by = {it.get("archiveID"): it for it in items}
    gone_slugs = {s for s in takedown_lib.hidden_series_slugs(items) if s in spines}
    gone_slugs |= {s for s in spines if f"series:{s}" in table}
    served, of_hidden = set(), set()
    for slug, spine in spines.items():
        (of_hidden if slug in gone_slugs else served).update(episodes(spine))
    for it in items:
        m = SUBS.search(it.get("subtitleHLS") or "")
        if m and not it.get("excluded"):
            served.add(m.group(1))
    out = set()
    for d in subs:
        it = by.get(d)
        if takedown_lib.blocked(d, table):
            out.add(d)
        elif d in served or (it and not it.get("excluded")):
            continue
        elif d in of_hidden or hidden_for_rights(it):
            out.add(d)
    return out, gone_slugs


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--site", default="_site")
    ap.add_argument("--catalog", default=str(REPO / "catalog.json"))
    args = ap.parse_args()
    site = Path(args.site)
    cat = json.loads(Path(args.catalog).read_text(encoding="utf-8"))
    items = cat["items"] if isinstance(cat, dict) else cat
    subs = {p.name for p in (site / "subs").iterdir() if p.is_dir()} if (site / "subs").is_dir() else set()
    # The copy in git keeps an episode hidden since the last rebuild: the app database
    # had dropped two Our Gang shorts and the site still played them (Decision 211).
    gone = takedown_lib.strip_spines(takedown_lib.load(REPO), site)["episodes"]
    spines, files = {}, {}
    for f in sorted((site / "series").glob("*.json")):
        spine = json.loads(f.read_text(encoding="utf-8"))
        slug = spine.get("seriesID") or f.stem
        spines[slug], files[slug] = spine, f
    out, slugs = plan(items, takedown_lib.load(REPO), subs, spines)
    if len(out) > MOST * len(subs):
        print(f"::error::{len(out)} of {len(subs)} subtitle folders belong to hidden titles; "
              "that is a broken catalog. Nothing was removed.")
        return 1
    for d in out:
        shutil.rmtree(site / "subs" / d)
    for slug in slugs:
        files[slug].unlink()
    print(f"[site] left out: {len(out)} of {len(subs)} subtitle folders, {len(slugs)} of {len(spines)} spines, "
          f"{gone} episodes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
