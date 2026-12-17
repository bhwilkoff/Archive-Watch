#!/usr/bin/env python3
"""The remux carries one picture and one sound, whatever else the file holds.

A HandBrake file's chapter list is a `text` track; with it in the init segment
AVFoundation refuses the stream (-12862) and the film never starts on tvOS 27.
Builds such a file with ffmpeg and reads it with the app's own MP4Fragmenter.
Run on a Mac: python3 tools/test_fragmenter_tracks.py
"""
import pathlib, subprocess, sys, tempfile
ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "ArchiveWatch/ArchiveWatch/Networking/MP4Fragmenter.swift"
MAIN = '''
import Foundation
let d = FileManager.default.contents(atPath: CommandLine.arguments[1])!
let m = try MP4Fragmenter.parse(head: d)
let head = MP4Fragmenter.initSegment(m)
func has(_ s: String) -> Bool { head.range(of: Data(s.utf8)) != nil }
print(m.tracks.map(\\.handler).joined(separator: ","), has("tref"), m.tracks[0].samples.count)
'''
def run(*a):
    r = subprocess.run(a, capture_output=True, text=True)
    if r.returncode: print(r.stderr[-900:]); sys.exit(1)
    return r.stdout.strip()
with tempfile.TemporaryDirectory() as t:
    d = pathlib.Path(t)
    (d / "ch.txt").write_text(";FFMETADATA1\n" + "".join(
        f"[CHAPTER]\nTIMEBASE=1/1\nSTART={i*2}\nEND={i*2+2}\ntitle=Reel {i+1}\n" for i in range(3)))
    film = ["-f", "lavfi", "-i", "testsrc=size=160x120:rate=24:duration=6", "-f", "lavfi", "-i", "sine=duration=6"]
    run("ffmpeg", "-v", "error", *film, "-i", str(d / "ch.txt"), "-map", "0:v", "-map", "1:a", "-map", "1:a", "-map_metadata", "2",
        "-c:v", "libx264", "-c:a", "aac", "-movflags", "+faststart", str(d / "chapters.mp4"))
    run("ffmpeg", "-v", "error", *film, "-c:v", "libx264", "-c:a", "aac", "-movflags", "+faststart", str(d / "plain.mp4"))
    (d / "main.swift").write_text(MAIN)
    run("xcrun", "swiftc", str(SRC), str(d / "main.swift"), "-o", str(d / "t"))
    kinds = run("ffprobe", "-v", "error", "-show_entries", "stream=codec_type", "-of", "csv=p=0", str(d / "chapters.mp4")).split()
    got, plain = run(str(d / "t"), str(d / "chapters.mp4")), run(str(d / "t"), str(d / "plain.mp4"))
ok = True
for name, good in [("the file really has chapters and two sounds", sorted(kinds) == ["audio", "audio", "data", "video"]),
                   ("one picture, one sound, no chapter reference", got == "vide,soun false 144"),
                   ("CONTROL: a plain film is unchanged", plain == "vide,soun false 144")]:
    ok &= good; print("PASS" if good else "FAIL", name, "" if good else f"{kinds} | {got} | {plain}")
sys.exit(not ok)
