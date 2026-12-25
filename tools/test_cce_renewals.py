#!/usr/bin/env python3
"""The Catalog of Copyright Entries renewal table: films renewed in print are
found; the public-domain canon (never renewed) is not; the parser reads both
the 1950s section format and the 1970s interleaved one."""
import datetime as dt
import re
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import corroborate_copyright as C
import fetch_cce_renewals as F
import audit_rights as A
import takedown_lib as T
from us_date import us_today

RENEWED = [("Frankenstein", 1931), ("The Invisible Man", 1933), ("Bride of Frankenstein", 1935),
           ("All Quiet on the Western Front", 1930), ("Flash Gordon", 1936), ("Batman", 1943), ("Jungle Jim", 1937),
           ("Spy Smasher", 1942), ("The Phantom", 1943), ("Laura", 1944)]
CANON = [("His Girl Friday", 1940), ("Detour", 1945), ("The Stranger", 1946), ("Meet John Doe", 1941),
         ("D.O.A.", 1949), ("It's a Wonderful Life", 1946), ("Scarlet Street", 1945), ("My Man Godfrey", 1936),
         ("Nothing Sacred", 1937), ("Frankenstein", 1910), ("Charade", 1963), ("Night of the Living Dead", 1968),
         ("A Star Is Born", 1937), ("Gulliver's Travels", 1939), ("Terror by Night", 1946), ("The Woman in Green", 1945)]
bad = [f"not found: {t} {y}" for t, y in RENEWED if not C.cce_renewal(t, y)]
bad += [f"false claim: {t} {y}" for t, y in CANON if C.cce_renewal(t, y)]

SAMPLE = """
ALL QUIET ON THE WESTERN FRONT, a
photoplay in fourteen reels by
Universal Pictures Corp.
© 17May30; LP1323. Universal Pic-
tures Co., Inc. (PWH); 26Mar58;
R211372.

The Swordsman. By Columbia Pictures
Corporation. 9 reels. 6 17Dec47; L1354.
Columbia Pictures Industries, Inc. (PWH);
8Jan75; R595026.

NEW FILM, a motion picture. © 3Jan58; LP9999.
"""
got = {(r["t"], r["y"], r["r"]) for r in F.parse(SAMPLE, "x")}
want = {("ALL QUIET ON THE WESTERN FRONT", 1930, "R211372"), ("The Swordsman", 1947, "R595026")}
if got != want:
    bad.append(f"parse: got {got}")
# Printed as they are in the volumes, OCR and all (Decision 179).
SERIAL = """
THE ADVENTURES OF FRANK MERRIWELL, a
series of photoplays by Universal
Productions. 2 reels each, © Uni-
versal Pictures Co., Inc. (PWH)
Between savage foes. © 27Feb36;

LP6166. 30Jan64; R331016. .

The crash in the chasm. © 13Mar36;

LP6208. 27Feb64; R332765. .
Imprisoned in a dungeon. © 4Mar36;
LP6184, 27Feb64; R332763.


AFTER THE THIN MAN, a photoplay in
twelve reels by Metro-Goldwyn-Mayer
Corp. ©21Dec36; 16821. Metro-Gold-
wyn-Mayer, Inc. (PWH); 27Dec63;
R328940.


KANSAS CYCLONE, a photoplay in six reels by Republic Productions. © 24Junt1; L10615.
Repix, Inc. (PWH); 29May69; R460000.


THE SECRET CODE, a series of photoplays
by Columbia Pictures Corp. 2 reels
each (no.1, 3 reels) © Columbia
Pictures Industries, Inc. (PWH)

Chap. no.
1. Enemy passport.
2h Aug70; R490023.
5. Wireless warning. © 20ctH2;
L11625. 21Sep70; R494658.
6. Flaming oil. © 90ct42; 111626.
21Sep70; R494659.


FIERY DANGER. See
LOST CITY OF THE JUNGLE. 5.


SPY SMASHER, a series of photoplays by
Republic Productions. 2 reels
each (no.1, 3 reels) © Repix, Inc. (PWH)

Chap. no.
1-6. © 4Apr}2; 111235. 23May69;
R462316.


THE IRON CLAW. See
SPY SMASHER. Chap. no.3.


PARAMOUNT NEWS, a series of motion pictures by Paramount.
© Paramount Pictures Corp. (PWH)
506. © 30Oct36; MP6936. 28Sep64; R345642.


PARAMOUNT SOUND NEWS,

A series of newsreels by Publix Corp. 1 reel each.
Renewed by Paramount Pictures Corp. (PWH)
88. © 4Jun30; M1737. 5Jul57; R194827.


FOLIES PARISIENNE, a photoplay in two
reels by Universal Pictures Co.
© 9Apr40O; LP9529. Universal Pictures, Inc. (PWH); 2May67; R408977.
THEY HAD TO SEE PARIS, a photoplay in ten reels by Fox Film Corp.
© 11Sep29; L675. Twentieth Century-Fox Film Corp. (PWH); 5Nov56; R179928.
"""
rows = F.parse(SERIAL, "x")
by = {(r["t"].upper(), r.get("s", "").upper()): r for r in rows}
SEEN = [("BETWEEN SAVAGE FOES", "THE ADVENTURES OF FRANK MERRIWELL", 1936, "R331016"),
        ("THE CRASH IN THE CHASM", "THE ADVENTURES OF FRANK MERRIWELL", 1936, "R332765"),
        ("IMPRISONED IN A DUNGEON", "THE ADVENTURES OF FRANK MERRIWELL", 1936, "R332763"),
        ("AFTER THE THIN MAN", "", 1936, "R328940"),
        ("KANSAS CYCLONE", "", 1941, "R460000"),       # "24Junt1"
        ("ENEMY PASSPORT", "THE SECRET CODE", 1942, "R490023"),         # its date lost, and the header's only chapter
        ("WIRELESS WARNING", "THE SECRET CODE", 1942, "R494658"),       # "20ctH2"
        ("FLAMING OIL", "THE SECRET CODE", 1942, "R494659"),            # "90ct42"
        ("SPY SMASHER", "SPY SMASHER", 1942, "R462316"),                # "4Apr}2"
        ("THE IRON CLAW", "SPY SMASHER", 1942, "R462316"),              # named only by its cross-reference
        ("FOLIES PARISIENNE", "", 1940, "R408977"),                     # "9Apr40O"
        ("THEY HAD TO SEE PARIS", "", 1929, "R179928")]
for t, sr, y, r in SEEN:
    got = by.get((t, sr))
    if not got or (got["y"], got["r"]) != (y, r):
        bad.append(f"serial parse: {t} / {sr}: {got}")
if by.get(("FLAMING OIL", "THE SECRET CODE"), {}).get("sr") != 1:
    bad.append("a series of photoplays must read as a serial")
if by.get(("PARAMOUNT NEWS", "PARAMOUNT NEWS"), {}).get("sr"):
    bad.append("a newsreel's numbered issues are not one work")
if ("PARAMOUNT SOUND NEWS", "PARAMOUNT SOUND NEWS") not in by:
    bad.append("a series header on the line under its title")
# The renewal date fixes a year OCR ruined, and overrules one it misread.
d = lambda s: F.DATE.search(s)
for raw, renewed, want in [("4Junt0", (1968, 6, 19), 1940), ("2Oct4O", (1970, 9, 21), 1942), ("16Ju145", (1971, 5, 27), 1943),
                           ("31Mar59", (1966, 12, 8), 1939), ("8Dec39", (1966, 12, 7), 1939)]:
    got = F.original_year(d(raw), renewed)[0]
    if got != want:
        bad.append(f"year {raw} renewed {renewed}: {got}, want {want}")

C._CCE = {}
for r in rows + [{"t": "THE RAVEN", "y": 1942, "reg": "M1", "r": "R1", "rl": 1, "vol": "x"},
                 {"t": "A MOTH", "y": 1941, "reg": "L1", "r": "R2", "rl": 7, "vol": "x"},
                 {"t": "2/68 by Vitaphone Corp", "y": 1934, "reg": "L1", "r": "R5", "vol": "x"},
                 {"t": "Chapter 1", "s": "BATMAN", "ch": "1", "sr": 1, "y": 1943, "r": "R3", "reg": "", "vol": "x"},
                 {"t": "The electrical brain", "s": "BATMAN", "ch": "1", "sr": 1, "y": 1943, "r": "R4", "reg": "", "vol": "x"}]:
    C._CCE.setdefault(C.norm_title(r.get("s") or r["t"]), []).append(r)
    if r.get("s"):
        C._CCE.setdefault("\0" + C.norm_title(r["s"]), []).append(r)
CASES = [("Spy Smasher", 1942, None, None, True), ("Spy Smasher", 1944, None, None, False),
         ("The Secret Code", 1942, None, None, True),
         ("Secret Code", 1918, None, None, False),                # same name, another year
         ("Wireless Warning", 1942, None, None, False),           # a chapter's name is not a film of that name
         ("The Iron Claw", 1942, None, None, False),
         ("Paramount News", 1936, None, None, False),             # a renewed issue says nothing of the rest
         ("The Raven", 1942, 92, "feature-film", False),          # Le Corbeau is not the one-reel The Raven
         ("The Raven", 1942, 9, "animation", True),
         ("A Moth", 1941, 7, "animation", False),                 # a cartoon is not a piece of a photoplay
         ("A Moth", 1941, 12, "feature-film", True),              # a fragment of the film still is the film
         ("\ub9c8\ubd80\uc81c \ubc15\uc0ac 2", 1933, None, None, False)]    # another script keys as its digits
for t, y, m, k, want in CASES:
    if bool(C.cce_renewal(t, y, m, k)) != want:
        bad.append(f"match {t} {y} {m} {k}: want {want}")
if not C.cce_chapter("Batman", "The electrical brain", None, 1943):
    bad.append("a chapter on record must be found")
if not C.cce_chapter("Batman", "", 1, 1943):
    bad.append("a chapter on record must be found by its number")
if C.cce_chapter("Batman", "The bat's cave", 2, 1943) or C.cce_chapter("Flash Gordon", "The electrical brain", 1, 1943):
    bad.append("a chapter not on record must not be claimed")

# A damaged "a" before "photoplay" ("2", "a2", "&") left the whole description in
# the title, so "Up for Murder" and "Dude Ranch" (both 1931) were served as free.
GARBLED = """
UP FOR MURDER, a2 photoplay in seven
reels by Universal Pictures Corp.
\u00a9 27May31; LP2256. Universal Pic-
tures Co., Inc. (PWH); 20May59;
R236907.

DUDE RANCH, 2 photoplay in seven reels
by Paramount Publix Corp.
\u00a9 15May31; L2220. Emka, Ltd. (PWH);
8Sep58; R221061.

THE SAILOR TAKES A WIFE, @ Peetu ey
in 10 reels by Loew's Inc. \u00a9 28Dec45;
L13. Loew's Inc. (PWH); 5Jan73; R543210.
"""
got = {r["t"] for r in F.parse(GARBLED, "x")}
if got != {"UP FOR MURDER", "DUDE RANCH", "THE SAILOR TAKES A WIFE"}:
    bad.append(f"garbled: got {sorted(got)}")
# The trim must not cut a title, or give a trailer's renewal to the film.
for raw, want in (("LIGHTS, ACTION, LUCAS! in one reel b", "LIGHTS, ACTION, LUCAS!"),
                  ("STARK MAD, announcement trailer in one reel by Warner Bros",
                   "STARK MAD, announcement trailer in one reel by Warner Bros")):
    if F.STUCK.sub("", raw) != want:
        bad.append(f"trim {raw!r}: got {F.STUCK.sub('', raw)!r}")
C._CCE = None
# The last nine were read on the scanned page: the OCR text cannot be parsed.
for t in ("Up for Murder", "Dude Ranch", "A Connecticut Yankee", "Border Law", "Dishonored", "Hash House Blues",
          "Lawyer's Secret", "Soda Poppa", "Trader Hound", "Ambassador Bill", "Jazz Mad"):
    if not C.cce_renewal(t, 1931):
        bad.append(f"not found in the committed table: {t} 1931")

# The claim lapses with the year in the United States, not on the runner's clock.
for when, year in (("2027-01-01T07:59", 2026), ("2027-01-01T08:00", 2027)):
    now = dt.datetime.fromisoformat(when + "+00:00")
    if us_today(now).year != year:
        bad.append(f"us_today at {when}Z: want {year}")
# The "until" lines (episode takedowns) lapse on the same clock.
real = T.us_today
T.us_today = lambda: dt.date(2026, 12, 31)
if not any(v.get("until") == 2027 for v in T.load().values()):
    bad.append("a takedown until 2027 must still hold on December 31, 2026 in the US")
T.us_today = real
film = {"archiveID": "x", "title": "Dude Ranch", "year": 1931, "contentType": "feature-film",
        "copyrightClaimEvidence": {"via": "renewal"}}
for age_line, hidden in ((2026 - 95, True), (2027 - 95, False)):
    A.PD_BY_AGE = age_line
    if (A.bucket(film)[1] == "hide") != hidden:
        bad.append(f"1931 film with a renewal, age line {age_line}: want hidden={hidden}")

# 1950 sits on both sides: renewals filed in 1977 are only in print, those filed
# from 1978 only online, so a 1950 film is asked both.
import json, tempfile
C._CCE = None
film50 = lambda i, t, y=1950: {"archiveID": i, "title": t, "year": y, "contentType": "feature-film"}
asked_online = [film50("printed", "Winchester '73"), film50("registered-before", "Winchester '73", 1951),
                film50("online", "Only Online"), film50("neither", "No Such Renewal Anywhere")]
# Stamped by the online check alone, as every 1950 title was.
for it in asked_online:
    it.update(copyrightChecked="2026-12-01", copyrightRule=C.RULE, copyrightCheckedFor=C._asked(it))
keep = C.CATALOG, C.usco_search, C.wikidata_claims, C.office_answers_as_expected
with tempfile.TemporaryDirectory() as tmp:
    C.CATALOG = Path(tmp) / "catalog.json"
    C.CATALOG.write_text(json.dumps({"items": asked_online}))
    online = {"hit": {"registration_number": "RE0000000001", "type_of_work_to_english": "Motion Pictures",
                      "title_concatenated": "Only Online", "registration_date": "1978-01-05"}}
    C.usco_search = lambda t: [online] if t == "Only Online" else []
    C.wikidata_claims = lambda q, i: {}
    C.office_answers_as_expected = lambda: True
    C.main()
    after = {i["archiveID"]: i for i in json.loads(C.CATALOG.read_text())["items"]}
C.CATALOG, C.usco_search, C.wikidata_claims, C.office_answers_as_expected = keep
for i, want in (("printed", "Catalog of Copyright"), ("registered-before", "Catalog of Copyright"),
                ("online", "Copyright Office renewal"), ("neither", None)):
    via = (after[i].get("copyrightClaimEvidence") or {}).get("via", "")
    if (want not in via) if want else via:
        bad.append(f"1950 film {i}: want {want}, got {via!r}")
if C.targets([after["neither"]], dt.date.today()):
    bad.append("a 1950 title with no claim must not be asked again the same day")

# A claim lapses by the year its own entry prints, not the year on the upload:
# Ride Him, Bosko is dated 1932 and was published in January 1933.
for entry_year, upload_year, age_line, hidden in ((1933, 1932, 2028 - 95, True), (1933, 1932, 2029 - 95, False),
                                                  (1949, 1950, 2045 - 95, False), (1949, 1950, 2044 - 95, True)):
    A.PD_BY_AGE = age_line
    it = {"archiveID": "x", "title": "T", "year": upload_year, "contentType": "animation",
          "copyrightClaimEvidence": {"via": "renewal", "year": entry_year}}
    if (A.bucket(it)[1] == "hide") != hidden:
        bad.append(f"entry {entry_year}, upload {upload_year}, age line {age_line}: want hidden={hidden}")

# Candidates read in the entry itself (2026-12-24): found, under the year the
# entry gives, and the ones read and refused are cleared for their own upload only.
C._CCE = None
for t, y, term in (("Business and Pleasure", 1932, 1931), ("Ride Him, Bosko", 1932, 1933), ("The Green Hornet", 1940, 1939),
                   ("Cat-Tastrophy", 1949, 1947), ("Dog Collared", 1951, 1949), ("Harvey", 1950, 1950),
                   ("Mystery at the Burlesque", 1949, 1949), ("Frankenstein's Cat", 1942, 1942)):
    got = (C.cce_renewal(t, y) or {}).get("year")
    if got != term:
        bad.append(f"read entry {t} {y}: term year {got}, want {term}")
for t, y in (("The Dark Hour", 1936), ("War Dogs", 1942), ("Madame Bovary", 1947)):
    if C.cce_renewal(t, y, 70, "feature-film"):
        bad.append(f"refused candidate matched: {t} {y}")
for i in ("65944-breakthrough-vwr", "campeon-a-la-fuerza-1950", "0812_County_Fair_Livestock_Judging_stock_shots_00_25_11_00"):
    if i not in A.copyright_overrides():
        bad.append(f"a wrong match is not cleared: {i}")

# An upload that wraps the film's name in its series, or sets a second-language name
# beside it, is still that film: eleven renewed 1931 films played on that (2026-12-25).
def named(title, year, minutes):
    return C.cce_renewal_any({"title": title, "year": year, "runtimeMinutes": minutes, "contentType": None})
for t, y, mins in (("Betty Boop: Bimbo's Express", 1931, 6), ("Betty Boop in Kitty From Kansas City", 1931, 7),
                   ('Fleischer Screen Song "That Old Gang of Mine"', 1931, 7),
                   ("City Streets - Las calles de la ciudad", 1931, 81), ("The Guilty - John Reinhardt", 1947, 70)):
    if not named(t, y, mins):
        bad.append(f"renewed film not seen inside its upload's title: {t}")
for t, y, mins in (("The Hurricane Express - The Wrecker", 1932, 29),       # a chapter; the renewal is a feature
                   ("The Life of Riley - Babs and Simon Step Out", 1949, 22),   # television; the renewal is the film
                   ("City Streets - Las calles de la ciudad", 1931, None)):     # no length to judge by
    if named(t, y, mins):
        bad.append(f"wrong renewal read inside a title: {t}")

# A claim stored before evidence carried a year prints it in `via`. It may hold
# longer than the upload's year, never shorter: singapore-sue-1931 is (1932).
for entry_year, upload_year, age_line, hidden in ((1932, 1931, 2027 - 95, True), (1932, 1931, 2028 - 95, False),
                                                  (1931, 1932, 2027 - 95, True)):
    A.PD_BY_AGE = age_line
    it = {"archiveID": "x", "title": "T", "year": upload_year, "contentType": "animation",
          "copyrightClaimEvidence": {"via": f"Catalog of Copyright Entries: renewal R1 of LP1 ({entry_year})"}}
    if (A.bucket(it)[1] == "hide") != hidden:
        bad.append(f"stored claim {entry_year}, upload {upload_year}, age line {age_line}: want hidden={hidden}")

# An entry with no readable registration number cites the renewal alone, and a
# claim stored as "of  (year)" is rewritten the same way.
for t, y in (("Hic-Cups The Champ", 1932), ("All's Well That Ends Well", 1940), ("The Inheritance", 1947)):
    via = (C.cce_renewal(t, y) or {}).get("via", "")
    if re.search(r"renewal \S+ of", via) or not A._PRINTED_YEAR.search(via):
        bad.append(f"evidence line for {t}: {via!r}")
stored = [{"copyrightClaimEvidence": {"via": "Catalog of Copyright Entries: renewal R239387 of  (1932)"}}, {}]
if C.tidy_claims(stored) != 1 or C.tidy_claims(stored) or \
        stored[0]["copyrightClaimEvidence"]["via"] != "Catalog of Copyright Entries: renewal R239387 (1932)":
    bad.append(f"a stored line is not tidied once: {stored[0]}")

# A title one year below the age line is asked too, and held only when its printed
# entry dates it on the line (Decision 203). An upload's year is often one early.
C._CCE = None


def run(uploads, age_line):
    """What the check and then the audit do with these uploads: the hidden ids."""
    keep = C.CATALOG, C.usco_search, C.wikidata_claims, C.office_answers_as_expected, A.PD_BY_AGE
    with tempfile.TemporaryDirectory() as tmp:
        C.CATALOG = Path(tmp) / "catalog.json"
        C.CATALOG.write_text(json.dumps({"items": [
            {"archiveID": i, "title": t, "year": y, "contentType": k, "fileRuntimeSeconds": m * 60, "runtimeSeconds": m * 60}
            for i, t, y, k, m in uploads]}))
        C.usco_search = lambda t: []
        C.wikidata_claims = lambda q, i: {}
        C.office_answers_as_expected = lambda: True
        A.PD_BY_AGE = age_line
        C.main()
        items = json.loads(C.CATALOG.read_text())["items"]
        siblings = A.copyright_siblings(items)   # as --apply judges them
        hidden = {i["archiveID"] for i in items if A.bucket_in(i, siblings)[1] == "hide"}
    C.CATALOG, C.usco_search, C.wikidata_claims, C.office_answers_as_expected, A.PD_BY_AGE = keep
    return hidden


# Dated 1930 on the upload, and their title cards read MCMXXXI.
LATE = [("royal", "The Royal Family of Broadway", 1930, "feature-film", 80),
        ("gravy", "Laughing Gravy", 1930, "short-film", 31)]
# Registered in 1931, but the title card reads MCMXXX: public domain since 2026.
# Murder! is Hitchcock's (registered 1930); the 1931 renewal is Murder by the Clock.
FREE_1930 = [("pay", "The Devil to Pay!", 1930, "feature-film", 72),
             ("fiddle", "Fiddlesticks", 1930, "animation", 6), ("pan", "Playful Pan", 1930, "animation", 7),
             ("cabaret", "The Devil's Cabaret", 1930, "short-film", 16),
             ("dogs", "The Big Dog House", 1930, "short-film", 16),
             ("barber", "The Village Barber", 1930, "animation", 6),
             ("cuckoo", "Cuckoo Murder Case", 1930, "animation", 7), ("fists", "Flying Fists", 1930, "animation", 6),
             ("murder", "Murder!", 1930, "feature-film", 102)]
got = run(LATE + FREE_1930, 2026 - 95)
if got != {"royal", "gravy"}:
    bad.append(f"1930 uploads, 2026: hidden {sorted(got)}, want ['gravy', 'royal']")
if run(LATE, 2027 - 95):
    bad.append("a 1931 film is still held after January 1, 2027")
# Registered in 1932 and uploaded as 1931: still held after January 1, 2027.
NEXT = [("sue", "Singapore Sue", 1931, "short-film", 9), ("rio", "Girl of the Rio", 1931, "feature-film", 68),
        ("spooks", "Spooks", 1931, "animation", 8)]
# Public domain that day: a 1931 film with its own 1931 renewal, and any 1930 upload.
THEN_FREE = [("ranch", "Dude Ranch", 1931, "feature-film", 70), ("oswald", "Spooks", 1930, "animation", 6),
             ("sue30", "Singapore Sue", 1930, "short-film", 9),
             ("long", "Spooks", 1931, "feature-film", 70)]     # not the one-reel cartoon
got = run(NEXT + THEN_FREE, 2027 - 95)
if got != {"sue", "rio", "spooks"}:
    bad.append(f"1931 uploads, 2027: hidden {sorted(got)}, want ['rio', 'spooks', 'sue']")
if run(NEXT, 2028 - 95):
    bad.append("a 1932 film is still held after January 1, 2028")

for b in bad:
    print("FAIL", b)
print(f"{'PASS' if not bad else 'FAIL'}: {len(RENEWED)} renewals, {len(CANON)} canon controls, {len(SEEN)} printed entries, "
      f"{len(CASES)} matches")
sys.exit(1 if bad else 0)
