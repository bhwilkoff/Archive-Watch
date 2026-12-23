#!/usr/bin/env python3
"""A damaged MP4 from archive.org must not end the app.

Builds a small film with ffmpeg, damages its index the ways an upload can be
damaged, and reads each with the app's own MP4Fragmenter: every one has to end
in an error or a plan, never a trap. Run on a Mac.
"""
import pathlib, shutil, struct, subprocess, sys, tempfile
ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "ArchiveWatch/ArchiveWatch/Networking/MP4Fragmenter.swift"
MAIN = '''
import Foundation
let d = FileManager.default.contents(atPath: CommandLine.arguments[1])!
do { let m = try MP4Fragmenter.parse(head: d); _ = MP4Fragmenter.plan(m); _ = MP4Fragmenter.initSegment(m); print("read") }
catch { print("refused") }
'''
if not shutil.which("xcrun"):
    print("SKIP: needs a Mac (the Tests workflow runs this on one)")
    sys.exit(0)


def damaged(data):
    """(name, bytes) for each kind of damage."""
    def at(tag):
        return data.index(tag.encode())
    def put(offset, value):
        return data[:offset] + struct.pack(">I", value) + data[offset + 4:]
    for tag, skip in (("stco", 8), ("stsz", 12), ("stts", 8), ("ctts", 8), ("stss", 8), ("stsc", 8)):
        if tag.encode() in data:
            yield f"{tag} count", put(at(tag) + skip, 0xFFFFFFFF)
    yield "stts delta", put(at("stts") + 16, 0xFFFFFFFF)
    yield "zero timescale", put(at("mdhd") + 16, 0)
    mdia = at("mdia") - 4
    yield "64-bit box size", data[:mdia] + struct.pack(">I4sQ", 1, b"mdia", 2**64 - 1) + data[mdia + 16:]
    moov = at("moov") - 4
    for cut in range(moov, len(data), 37):
        yield f"cut at {cut}", data[:cut]


with tempfile.TemporaryDirectory() as t:
    d = pathlib.Path(t)
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=160x120:rate=24:duration=2",
                    "-f", "lavfi", "-i", "sine=duration=2", "-c:v", "libx264", "-bf", "2", "-c:a", "aac",
                    "-movflags", "+faststart", str(d / "good.mp4")], check=True, timeout=120)
    (d / "main.swift").write_text(MAIN)
    subprocess.run(["xcrun", "swiftc", str(SRC), str(d / "main.swift"), "-o", str(d / "t")], check=True, timeout=240)
    good = (d / "good.mp4").read_bytes()
    head = good[:good.index(b"mdat") - 4]

    def read(blob):
        (d / "x.mp4").write_bytes(blob)
        try:
            r = subprocess.run([str(d / "t"), str(d / "x.mp4")], capture_output=True, text=True, timeout=30)
        except subprocess.TimeoutExpired:
            return "hung"
        return r.stdout.strip() if r.returncode == 0 else f"crashed ({r.returncode})"

    # The chapter list as an hour-long film has it: one entry per twenty minutes.
    # Only the picture and the sound are played, so it must not refuse the film.
    (d / "ch.txt").write_text(";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1\nSTART=0\nEND=2\ntitle=Reel 1\n")
    subprocess.run(["ffmpeg", "-v", "error", "-i", str(d / "good.mp4"), "-i", str(d / "ch.txt"), "-map", "0:v", "-map", "0:a",
                    "-map_metadata", "1", "-c", "copy", "-movflags", "+faststart", str(d / "ch.mp4")], check=True, timeout=120)
    chapters = (d / "ch.mp4").read_bytes()
    chapters = chapters[:chapters.index(b"mdat") - 4]
    trak = chapters.rindex(b"trak")
    text = chapters.index(b"text", chapters.index(b"hdlr", trak))
    # HandBrake's clock (1/1000 s), and twenty minutes on it.
    for at, value in ((chapters.index(b"mdhd", trak) + 16, 1000), (chapters.index(b"stts", text) + 16, 1_200_000)):
        chapters = chapters[:at] + struct.pack(">I", value) + chapters[at + 4:]

    bad = []
    if read(head) != "read":
        bad.append("CONTROL: the undamaged film is read")
    if read(chapters) != "read":
        bad.append("a film with a chapter longer than ten minutes is read")
    cases = list(damaged(head))
    for name, blob in cases:
        got = read(blob)
        if got not in ("read", "refused"):
            bad.append(f"{name}: {got}")
    print("\n".join("FAIL " + b for b in bad) or f"PASS {len(cases)} damaged files, none ended the app")
    sys.exit(bool(bad))
