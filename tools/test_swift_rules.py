#!/usr/bin/env python3
"""Offline checks of shipped Swift that had no runner: each compiles the app's own
file with its harness and runs it. If one fails, a viewer gets a dead AirPlay or
archive.org link, a playlist link a browser cannot open, a wrong subtitle or rights
verdict, a frozen Top Shelf, or sound out of step after the remux. Fix the Swift.

    python3 tools/test_swift_rules.py
"""
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = "ArchiveWatch/ArchiveWatch"
CASES = {
    "airplay_routing": ([f"{APP}/Networking/AirPlayRouting.swift"], ["/no-live-check"]),
    "archive_link": ([f"{APP}/Services/ArchiveLink.swift"], []),
    "playlist_share_roundtrip": ([f"{APP}/Services/PlaylistShare.swift"], []),
    "studio_rights": ([f"{APP}/Studio/StudioRights.swift"], []),
    "topshelf_rotation": (["ArchiveWatch/ArchiveWatchTopShelf/TopShelfRotation.swift"], ["topshelf.json"]),
    "subtitle_sources": ([f"{APP}/Networking/OpenSubtitlesClient.swift", f"{APP}/Services/SubtitleStore.swift",
                          f"{APP}/Services/AutoCaptions.swift", f"{APP}/Services/AudioConverterFeed.swift"], []),
    "fragmenter_alignment": ([f"{APP}/Networking/MP4Fragmenter.swift"], ["HEAD"]),
    "fragmenter_audio_offset": ([f"{APP}/Networking/MP4Fragmenter.swift"], ["HEAD"]),
}


def head_file(tmp):
    """The ftyp and moov of a generated picture-and-sound MP4, what the fragmenter reads."""
    mp4 = tmp / "f.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=s=320x180:r=24:d=20",
                    "-f", "lavfi", "-i", "sine=d=20", "-c:v", "libx264", "-g", "48", "-bf", "2",
                    "-c:a", "aac", "-shortest", str(mp4)], check=True, timeout=120)
    data, at, head = mp4.read_bytes(), 0, b""
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        if kind in (b"ftyp", b"moov"):
            head += data[at:at + size]
        at += size
    (tmp / "head.mp4").write_bytes(head)
    return str(tmp / "head.mp4")


def main():
    if not shutil.which("xcrun"):
        print("SKIP: needs a Mac (the Tests workflow runs this on one)")
        return 0
    failed = []
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        head = head_file(tmp)
        for name, (sources, args) in CASES.items():
            # main.swift for the two that use top-level code, -parse-as-library for @main.
            src = (ROOT / f"tools/test_{name}.swift").read_text()
            entry = tmp / name / "main.swift"
            entry.parent.mkdir()
            flags = []
            if "@main" in src:
                entry = entry.with_name(f"{name}.swift")
                flags = ["-parse-as-library"]
            entry.write_text(src)
            exe = str(tmp / name / "t")
            run = subprocess.run(["xcrun", "swiftc", *flags, *sources, str(entry), "-o", exe],
                                 cwd=ROOT, capture_output=True, text=True, timeout=240)
            if run.returncode == 0:
                run = subprocess.run([exe, *[head if a == "HEAD" else a for a in args]],
                                     cwd=ROOT, capture_output=True, text=True, timeout=60)
            print(f"{'ok  ' if run.returncode == 0 else 'FAIL'} {name}")
            if run.returncode:
                failed.append(name)
                print((run.stdout + run.stderr)[-2000:])
        share = subprocess.run(["bash", "tools/test_share_crossplatform.sh"], cwd=ROOT,
                               capture_output=True, text=True, timeout=240)
        print(f"{'ok  ' if share.returncode == 0 else 'FAIL'} share_crossplatform")
        if share.returncode:
            failed.append("share_crossplatform")
            print((share.stdout + share.stderr)[-2000:])
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
