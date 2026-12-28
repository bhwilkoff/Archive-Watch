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
- `lab.py` holds the scenarios. `report.py` makes the table in the run's summary. Each run keeps pictures, the readout, and what
  was asked of the line.

**What it cannot show**: Fire OS itself, the stick's own video chip, the speed of its storage, its heat, a real remote, and the
real archive.org. Those need the stick.
