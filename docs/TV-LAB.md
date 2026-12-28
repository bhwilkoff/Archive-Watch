# The TV lab

Whole films played on virtual televisions on GitHub, over a line we slow down and break. Workflow: `.github/workflows/tv-lab.yml`.
The tools are in `tools/tv_lab/`.

**When**: a change to how Android plays a film. Run it with `gh workflow run tv-lab.yml -f before=<commit>`. It takes about 45
minutes and blocks no merge. It exists because the owner asked for it (2026-12-28: *"Can you use GitHub runners to make sure that
everything runs as it should?"*). The rule for everything else stands: real devices, never emulators.

**What it is**
- `archive_stand_in.py` answers as archive.org does: a slow redirect to a storage node, a connection reset now and then, and
  silence on one that nobody reads (Decision 021). The speed follows a profile. The real archive.org is never asked for a film.
- The app is the store's own build (R8, `timing`), before and after the change, with one readout added to both (`add_probe.py`).
- The Fire TV device is Android 11 with 2 GB, as a Fire TV Stick 4K (2nd gen) has. One app gets 192 MB. Amazon does not
  print that number, so it is our assumption.
- An Android TV image has no root, so the test build itself says what it holds on the storage, and trusts the stand-in.
- `lab.py` holds the scenarios. `report.py` makes the table in the run's summary. Each run keeps pictures, the readout, and what
  was asked of the line.

**What it cannot show**: Fire OS itself, the stick's own video chip, the speed of its storage, its heat, a real remote, and the
real archive.org. Those need the stick.

## What it measured for Decision 212, 2026-12-28

A film of 0.8 Mbps (360p) on 5 Mbps that falls to 0.48, and one of 10 Mbps on 60 that falls to 6. Four good minutes, ten slow
ones, two good. A connection is reset every 97 s. The televisions ran it five times, with the same result each time.

| Run | Before: stops | Before: stood still | After: stops |
|---|---|---|---|
| Fire TV, 360p | 24 to 26, about 20 s apart | 205 to 210 s | 0 |
| Fire TV, high quality | 29, about 20 s apart | 243 to 245 s | 0 |
| Google TV, 360p | 22 to 25 | 184 to 203 s | 0 |
| Phone, 360p, 6 slow minutes, memory only | 13 (one run) | 110 s | 3, 76 to 79 s in all |
| Fire TV, slow from the second minute for 14 minutes | not run | | 2, after 13 minutes |
| Fire TV, 640 MB free, so nothing is saved, 7 slow minutes | not run | | 0, with 8 minutes in memory |

- The app's own memory stayed the same: at most 64 MB of its 192 before and 68 after.
- Jumps, a four minute pause, leaving and coming back, another copy, subtitles, the cache cleared, a film larger than its
  gigabyte, and the space coming back afterward all passed on both televisions. A jump back of 50 s asked archive.org for nothing.
- With the storage filled to the last byte mid-film, the live app closed: saving the viewer's place threw. The film now goes on.
- A season ran into its next episode every time. In one run of ten, the first episode paused for 0.1 s three seconds in.
- **Found, and not part of this change:** on Android 11, Back needs two presses to close Player Options after a choice in it.
  The live app does the same.
