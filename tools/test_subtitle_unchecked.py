#!/usr/bin/env python3
"""A subtitle file reaches a viewer only after it has been read.

2026-12-16: Moulin Rouge's "English" file was Russian and its "Spanish" one
belonged to another film. 1,466 archive.org files had no checked copy, and
Android played every one. Network-free.

Run: python3 tools/test_subtitle_unchecked.py
"""
import pathlib, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import build_subtitle_assets as B  # noqa: E402

B.SUBS_DIR = pathlib.Path(tempfile.mkdtemp())
fails = 0
def check(name, cond):
    global fails
    print(("PASS " if cond else "FAIL ") + name); fails += not cond

def srt(line, n=60, step=10):
    t = lambda s: f"{s//3600:02d}:{s//60%60:02d}:{s%60:02d}"
    return "\n".join(f"{i+1}\n{t(i*step)},000 --> {t(i*step+4)},000\n{line} {i}\n" for i in range(n))
EN = srt("And what have you done with the money that you promised").encode()
RU = srt("Я не знаю что с вами делать сегодня вечером").encode("cp1251")
EARLY = srt("And what have you done with the money that you promised", n=20, step=2).encode()
def film(aid, *caps):
    return {"archiveID": aid, "downloadURL": "https://archive.org/download/x/x.mp4", "runtimeSeconds": 650,
            "captions": [dict(c) for c in caps]}
def cap(lang="en", url="https://archive.org/download/x/x.srt", **k): return {"lang": lang, "url": url, "format": "srt", **k}
serve = lambda raw, gone=False: (lambda url, session: (raw, gone))

f = film("good", cap())
check("CONTROL: a real English file is published", B.build_for(f, None, serve(EN)) == "built"
      and f["captions"][0]["vttURL"].endswith("/good/en.vtt") and f.get("subtitleHLS"))
f = film("russian", cap())
check("an 'English' file in Russian is dropped", B.build_for(f, None, serve(RU)) == "empty" and "captions" not in f)
f = film("other", cap())
check("a file that ends a tenth of the way in is another film's", B.build_for(f, None, serve(EARLY)) == "empty")
f = film("outage", cap())
check("an outage condemns nothing", B.build_for(f, None, serve(None)) == "waiting" and len(f["captions"]) == 1)
f = film("gone", cap())
check("a file that is gone is dropped", B.build_for(f, None, serve(None, True)) == "empty")
f = film("mixed", cap("fr", vttURL="https://archivewatch.org/subs/mixed/fr.vtt"), cap())
f["subtitleHLS"] = "https://archivewatch.org/subs/mixed/master.m3u8"
B.build_for(f, None, serve(RU))
check("a bad file leaves with the checked one kept", [c["lang"] for c in f["captions"]] == ["fr"] and f["subtitleHLS"])
(B.SUBS_DIR / "timed").mkdir(); (B.SUBS_DIR / "timed" / "en.vtt").write_text(B.srt_to_vtt(EN.decode()) + "NOTE corrected\n")
f = film("timed", cap())
def never(url, session): raise AssertionError("fetched the uncorrected source")
check("a published, corrected file is adopted and never overwritten", B.build_for(f, None, never) == "built"
      and "NOTE corrected" in (B.SUBS_DIR / "timed" / "en.vtt").read_text())
check("a film whose captions are all published is not asked again",
      not B.unchecked(film("x", cap(vttURL="https://archivewatch.org/subs/x/en.vtt"))) and B.unchecked(film("x", cap())))
# The afternoon's own mistakes (2026-12-16).
short = "WEBVTT\n\n" + "\n".join(f"{i//6:02d}:{i%6*10:02d}.000 --> {i//6:02d}:{i%6*10+4:02d}.500\nAnd what have you done with it {i}\n" for i in range(60))
f = film("short", cap(url="https://archive.org/download/x/x.vtt"))
check("a WebVTT that leaves the hours off is read, and published with them", B.build_for(f, None, serve(short.encode())) == "built"
      and "00:09:50.000 --> 00:09:54.500" in (B.SUBS_DIR / "short" / "en.vtt").read_text())
you = "WEBVTT\n\n" + "\n".join(f"{i//2:02d}:{i%2*30:02d}.000 --> {i//2:02d}:{i%2*30+3:02d}.000\nyou\n" for i in range(20))
f = film("silent", cap(url="https://archive.org/download/x/x.vtt"))
check("'you' every thirty seconds is a silent film, not subtitles", B.build_for(f, None, serve(you.encode())) == "empty")
(B.SUBS_DIR / "old").mkdir(); (B.SUBS_DIR / "old" / "en.vtt").write_text("WEBVTT\n\n1\n00:00:04.000 --> 00:00:06.000\n" + "\ufffd" * 40)
f = film("old", cap(vttURL=B.PAGES_BASE + "/old/en.vtt"))
check("a bad file already published is found", B.recheck(f) == 1 and B.unchecked(f))
check("  ...and its source, read properly, saves it", B.build_for(f, None, serve(EN)) == "built"
      and "\ufffd" not in (B.SUBS_DIR / "old" / "en.vtt").read_text())
f = film("timed", cap(vttURL=B.PAGES_BASE + "/timed/en.vtt"))
check("CONTROL: a good published file is left alone", B.recheck(f) == 0 and "NOTE corrected" in (B.SUBS_DIR / "timed" / "en.vtt").read_text())
import build_sqlite as Q  # noqa: E402
raw = cap("es", url="https://archive.org/download/x/raw.srt")
done = cap("en", vttURL="https://archivewatch.org/subs/x/en.vtt")
blob = Q._slim_for_blob({"archiveID": "x", "captions": [done, raw]})["captions"]
check("the apps are given the checked copy, and never an unread file",
      [(c["lang"], c["url"], c["format"]) for c in blob] == [("en", done["vttURL"], "vtt")])
check("a film with only unread files offers none", "captions" not in Q._slim_for_blob({"archiveID": "x", "captions": [raw]}))
check("CONTROL: the pipeline's own record keeps its source", done["url"].endswith("x.srt") and done["format"] == "srt")
import datetime  # noqa: E402
import audit_dead_subtitles as D  # noqa: E402
day = datetime.date(2026, 12, 16)
check("a file built today is not judged missing before the website has it", D.just_built({"subtitleBuiltAt": "2026-12-16"}, day))
check("CONTROL: after two days a 404 counts, and so does one with no date",
      not D.just_built({"subtitleBuiltAt": "2026-12-14"}, day) and not D.just_built({}, day))
sys.exit(1 if fails else 0)
