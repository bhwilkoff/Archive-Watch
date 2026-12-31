#!/usr/bin/env python3
"""Roku device harness — deploy, drive, and OBSERVE the channel on real hardware.

The owner's rule for this repo is that a platform is verified on the glass, never
by the app's own report (see docs/DEVICE-TESTING.md and the tvOS/Android
harnesses this one is modelled on). Roku gives us four channels, and this file
wraps all four so a run is one command:

  deploy   sideload a zip of roku/ via the developer web installer (digest auth)
  keys     press remote keys over ECP  (Home, Up, Down, Left, Right, Select, Back, …)
  type     enter text a character at a time through ECP Lit_ codes
  shot     pull a screenshot of the RUNNING DEV CHANNEL as a PNG/JPEG
  log      capture the BrightScript debug console (telnet 8085) for N seconds
  launch   launch the dev channel, optionally with deep-link params
  info     device-info, active-app, and the ECP mode

MEASURED CONSTRAINTS on this device (Streaming Stick 4K, Roku OS 15.3.4):

* **ECP must be PERMISSIVE.** With `ecp-setting-mode` = `limited`, `/keypress`
  returns **403** and `/query/apps` refuses outright, while `/query/device-info`
  and `/query/active-app` still answer — so a naive reachability check passes
  while every input is silently rejected. `info` prints the mode for exactly
  this reason. The setting lives on the device at
  Settings → System → Advanced system settings → Control by mobile apps →
  Network access → Permissive.
* **The screenshot utility only captures a sideloaded DEV channel.** With no dev
  channel installed it answers "Screenshot not ok" and `/pkgs/dev.jpg` 404s.
  That is not a broken harness; it means there is nothing of ours on screen.
* The debug console on 8085 is a plain telnet stream with NO request/response —
  it emits whatever the channel prints. It is our logcat, and the only way to
  read what the channel thinks it is doing.

Usage:
  python3 tools/roku.py info
  python3 tools/roku.py deploy [--dir roku]
  python3 tools/roku.py keys Home Down Down Select
  python3 tools/roku.py type "sherlock"
  python3 tools/roku.py shot NAME
  python3 tools/roku.py log 20
  python3 tools/roku.py launch [--params 'contentId=abc&mediaType=movie']

Env: AW_ROKU_HOST (default 10.0.0.155).

The developer password is never written here. It comes from AW_ROKU_PASS or ROKU_DEV_PASS, or the Keychain, where it is
saved once (the command asks for it, and the item is then read without a prompt):
  security add-generic-password -U -s roku-dev -a rokudev -w
"""
import argparse
import datetime
import io
import json
import os
import re
import socket
import subprocess
import sys
import time
import urllib.parse
import zipfile

HOST = os.environ.get("AW_ROKU_HOST", "10.0.0.155")
USER = os.environ.get("AW_ROKU_USER", "rokudev")
ECP = f"http://{HOST}:8060"
DEV = f"http://{HOST}"
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QA_DIR = os.path.join(REPO, "build", "qa", f"roku-{datetime.date.today().isoformat()}")

# ECP key names we use. Roku also accepts Lit_<urlencoded char> for text.
# ECP key names are a CLOSED set. Roku answers 200 for a name it does not
# recognise and does nothing, so `keys OK` looked like a working press for
# thirty-odd ticks while the app never saw it — every OK assertion in the
# harness was vacuous. `ok` is an alias for Select; an unknown name now raises.
KEYS = {"home": "Home", "rev": "Rev", "fwd": "Fwd", "play": "Play", "select": "Select",
        "ok": "Select",
        "left": "Left", "right": "Right", "down": "Down", "up": "Up", "back": "Back",
        "instantreplay": "InstantReplay", "info": "Info", "backspace": "Backspace",
        "search": "Search", "enter": "Enter", "star": "Info"}


def curl(*args, timeout=30, binary=False, config=None):
    r = subprocess.run(["curl", "-s", "--max-time", str(timeout), *args],
                       input=config.encode() if config else None,
                       capture_output=True, timeout=timeout + 15)
    return r.stdout if binary else r.stdout.decode(errors="replace")


def password():
    """The developer password: the environment, else the Keychain item `roku-dev`."""
    found = os.environ.get("AW_ROKU_PASS") or os.environ.get("ROKU_DEV_PASS")
    if not found:
        try:
            found = subprocess.run(["security", "find-generic-password", "-s", "roku-dev", "-a", USER, "-w"],
                                   stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                   timeout=20).stdout.rstrip("\n")
        except (OSError, subprocess.TimeoutExpired):
            found = ""
    if not found:
        sys.exit("no Roku developer password: set AW_ROKU_PASS, or run "
                 f"`security add-generic-password -U -s roku-dev -a {USER} -w`")
    return found


def dev_curl(*args, timeout=60, binary=False, passwd=False):
    """curl against the developer web server, which wants digest auth. `passwd` adds the form field some of its
    pages also ask for. The password goes to curl on stdin, never on a command line."""
    def quoted(value):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'

    secret = password()
    config = f"user = {quoted(f'{USER}:{secret}')}\n"
    if passwd:
        config += f"form = {quoted(f'passwd={secret}')}\n"
    return curl("--digest", *args, "-K", "-", timeout=timeout, binary=binary, config=config)


# ------------------------------------------------------------------ commands

def cmd_info(_args):
    xml = curl(f"{ECP}/query/device-info")
    keep = ("model-name", "software-version", "ui-resolution", "ecp-setting-mode",
            "developer-enabled", "power-mode", "user-device-location")
    for line in xml.splitlines():
        tag = line.strip().lstrip("<").split(">")[0]
        if tag in keep:
            print(line.strip())
    mode = "permissive" if "<ecp-setting-mode>permissive" in xml else "LIMITED"
    if mode != "permissive":
        print("\n!! ECP is not permissive — /keypress will 403 and this harness cannot")
        print("   drive the remote. Settings > System > Advanced system settings >")
        print("   Control by mobile apps > Network access > Permissive")
    print("\nactive-app:", curl(f"{ECP}/query/active-app").replace("\n", " ")[:220])


def zip_channel(src_dir):
    """Zip the channel with the manifest at the ARCHIVE ROOT.

    Roku rejects a zip whose manifest sits inside a top-level folder — the
    installer reports a vague failure rather than naming the cause, so build
    the archive by walking the directory rather than zipping the folder.
    """
    buf = io.BytesIO()
    src = os.path.join(REPO, src_dir)
    if not os.path.isfile(os.path.join(src, "manifest")):
        raise SystemExit(f"no manifest at {src}/manifest — Roku needs it at the zip root")
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(src):
            dirs[:] = [d for d in dirs if not d.startswith(".")]
            for f in files:
                # Documentation is not channel content. Roku static analysis
                # reports fonts/LICENSE.md as "Package contains extraneous
                # file", and the OFL obligation is met the way every app meets
                # it — the notice is ON SCREEN in Options, and the full text
                # stays in the public repo beside the fonts.
                if f.startswith(".") or f.endswith((".swp", ".orig", ".md")):
                    continue
                full = os.path.join(root, f)
                z.write(full, os.path.relpath(full, src))
        # Shared editorial data is packaged from its ONE home in the repo
        # rather than copied into roku/, so the collection titles and blurbs
        # can never drift from what the other platforms show.
        shared = os.path.join(REPO, "shared", "editorial", "collection_metadata.json")
        if os.path.isfile(shared):
            # Under data/, not the package ROOT: Roku static analysis
            # reports a root-level file it does not recognise as
            # "Package contains extraneous file".
            z.write(shared, "data/collections.json")
    return buf.getvalue()


def installer_messages(html):
    """Roku's real verdict lives in a JSON blob the page hands its own JS.

    Scraping the rendered HTML does not work: the page's JavaScript contains
    the words "error" and "success" in a comment, so any substring test over
    the raw response is true no matter what happened. Each message carries its
    own `type`, and that is the only trustworthy signal.
    """
    out = []
    for m in re.finditer(r'\{"text":"((?:[^"\\]|\\.)*)","text_type":"[^"]*","type":"([a-z]+)"\}', html):
        text = m.group(1).encode().decode("unicode_escape").strip()
        out.append((m.group(2), text))
    if out:
        return out
    # OS 9.1 has no JSON blob: its page writes each message into a hidden
    # <font color="red"> element "so old scripts can continue to work", with
    # "Install Failure: ..." and the compile errors in the same place.
    for m in re.finditer(r'<font color="red">(.*?)</font>', html, re.S):
        text = re.sub(r"<[^>]+>", " ", m.group(1)).strip()
        if text:
            out.append(("error" if "fail" in text.lower() else "success", text))
    return out


def post_install(submit, zip_path=None):
    args = ["-F", f"mysubmit={submit}"]
    args += ["-F", f"archive=@{zip_path}"] if zip_path else ["-F", "archive="]
    return dev_curl(*args, f"{DEV}/plugin_install", timeout=180, passwd=True)


def cmd_deploy(args):
    blob = zip_channel(args.dir)
    tmp = "/tmp/aw-roku.zip"
    open(tmp, "wb").write(blob)
    print(f"packaged {args.dir} → {len(blob)/1024:.0f} KB")

    out = post_install("Replace", tmp)
    msgs = installer_messages(out)
    # "Identical to previous version -- not replacing" compares against the
    # last UPLOAD, not the last successful INSTALL — so after a compile failure
    # a corrected build can be refused as identical while nothing is installed
    # at all. Delete and install fresh when that happens.
    if any("identical" in t.lower() for _, t in msgs):
        print("   (identical upload refused — deleting and installing fresh)")
        post_install("Delete")
        out = post_install("Install", tmp)
        msgs = installer_messages(out)

    errors = [t for kind, t in msgs if kind == "error"]
    if errors:
        print("DEPLOY FAILED:")
        for t in errors:
            for line in t.splitlines():
                if line.strip():
                    print("   ", line.strip())
        sys.exit(1)
    # An EMPTY message list is not a pass. The installer answers 200 with a
    # full HTML page in several conditions (a digest re-challenge, a changed
    # page shape, a refused upload), and reading "no errors" off a response we
    # could not parse is how a stale channel ran for two whole test cycles
    # while every deploy printed OK.
    if not msgs:
        print("DEPLOY UNVERIFIED: the installer returned no parseable message.")
        print("   response head:", out[:400].replace("\n", " "))
        sys.exit(1)
    if not any("success" in t.lower() or "received" in t.lower() for _, t in msgs):
        print("DEPLOY UNVERIFIED: no success message. Installer said:")
        for _, t in msgs:
            print("   ", t)
        sys.exit(1)
    for kind, t in msgs:
        print("   ", t)
    print("deploy OK")


def cmd_zip(args):
    """Write the sideload zip + a version.json beside it. The SAME source and
    the same walk as `deploy`, so the file a viewer downloads from
    archivewatch.org/roku-legacy/ is exactly what the store package was built
    from — only the encryption differs, and a sideload needs none."""
    data = zip_channel(args.dir)
    out = args.out
    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    with open(out, "wb") as fh:
        fh.write(data)
    man = {}
    with open(os.path.join(REPO, args.dir, "manifest"), encoding="utf-8") as fh:
        for line in fh:
            if "=" in line and not line.startswith("#"):
                k, v = line.rstrip("\n").split("=", 1)
                man[k.strip()] = v.strip()
    ver = {"version": f"{man.get('major_version','0')}.{man.get('minor_version','0')}.{int(man.get('build_version','0') or 0)}",
           "build_version": man.get("build_version"), "bytes": len(data),
           "built_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}
    with open(os.path.join(os.path.dirname(out) or ".", "version.json"), "w", encoding="utf-8") as fh:
        json.dump(ver, fh, indent=1)
    print(f"wrote {out} ({len(data) // 1024} KB) version {ver['version']}")


def cmd_playstate(_args):
    """Roku's OWN account of playback — the trustworthy oracle.

    A screenshot cannot prove a film is playing: on several Roku SoCs the video
    plane is not composited into `screencap`, so a black frame means nothing.
    `/query/media-player` reports the state, the codec, and a position that has
    to ADVANCE between samples, which is the only claim worth making.
    """
    import xml.etree.ElementTree as ET
    prev = None
    for i in range(3):
        xml = curl(f"{ECP}/query/media-player")
        try:
            root = ET.fromstring(xml)
        except Exception:
            print("media-player unavailable:", xml[:120]); return
        state = root.get("state"); err = root.get("error")
        posn = (root.findtext("position") or "?").strip()
        dur = (root.findtext("duration") or "?").strip()
        fmt_el = root.find("format")
        codec = f"{fmt_el.get('video')}/{fmt_el.get('audio')} {fmt_el.get('video_res')}" if fmt_el is not None else "?"
        moved = "" if prev is None else ("  advanced" if posn != prev else "  STALLED")
        print(f"state={state} error={err} position={posn} duration={dur} [{codec}]{moved}")
        prev = posn
        if i < 2:
            time.sleep(5)


def press(key, settle=0.9):
    if key.lower() in KEYS:
        name = KEYS[key.lower()]
    elif key.startswith("Lit_"):
        name = key
    elif key in KEYS.values():
        name = key
    else:
        raise SystemExit(
            f"unknown ECP key {key!r}. Roku returns HTTP 200 for a name it does "
            f"not know and does nothing, so this would have looked like a press. "
            f"Valid: {', '.join(sorted(set(KEYS.values())))}")
    code = curl("-o", "/dev/null", "-w", "%{http_code}", "-X", "POST",
                f"{ECP}/keypress/{name}").strip()
    # ECP answers 200 or 202 (accepted, queued) for a keypress; both are fine.
    if not code.startswith("2"):
        raise SystemExit(f"keypress {name} → HTTP {code} (is ECP permissive?)")
    time.sleep(settle)


def cmd_keys(args):
    for k in args.keys:
        press(k, settle=args.settle)
        print("pressed", k)


def cmd_type(args):
    for ch in args.text:
        press("Lit_" + urllib.parse.quote(ch), settle=0.35)
    print(f"typed {args.text!r}")


def cmd_shot(args):
    os.makedirs(QA_DIR, exist_ok=True)
    page = dev_curl("-F", "mysubmit=Screenshot", "-F", "archive=",
                    f"{DEV}/plugin_inspect", timeout=90, passwd=True)
    if "Screenshot ok" not in page:
        print("screenshot not taken — is a DEV channel installed and running?")
        sys.exit(1)
    raw = dev_curl(f"{DEV}/pkgs/dev.jpg", timeout=90, binary=True)
    if len(raw) < 4000:
        print(f"screenshot came back empty ({len(raw)} bytes)")
        sys.exit(1)
    path = os.path.join(QA_DIR, args.name + ".jpg")
    open(path, "wb").write(raw)
    print(path, f"{len(raw)/1024:.0f} KB")


def cmd_log(args):
    """Drain the BrightScript console for N seconds. It is a push-only stream:
    nothing is sent, and whatever the channel printed arrives as it happens."""
    os.makedirs(QA_DIR, exist_ok=True)
    path = os.path.join(QA_DIR, "console.log")
    deadline = time.time() + args.seconds
    got = []
    try:
        s = socket.create_connection((HOST, 8085), timeout=5)
    except OSError as e:
        raise SystemExit(f"cannot reach the debug console on {HOST}:8085 — {e}")
    s.settimeout(2)
    while time.time() < deadline:
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            continue
        except OSError:
            break
        if not chunk:
            break
        text = chunk.decode(errors="replace")
        got.append(text)
        sys.stdout.write(text)
        sys.stdout.flush()
    s.close()
    with open(path, "a") as f:
        f.write("".join(got))


def cmd_launch(args):
    app = args.app or "dev"
    # /launch on a channel that is ALREADY RUNNING resumes it: the process,
    # its parsed index and its screens survive. Every data verification
    # (index, featured.json, pools) needs a cold start, so go Home first.
    # Measured 2026-09-05: three "relaunches" kept a 26,749-item index in
    # memory while the CDN served 26,743.
    press("Home", settle=3.0)
    url = f"{ECP}/launch/{app}"
    if args.params:
        url += "?" + args.params
    code = curl("-o", "/dev/null", "-w", "%{http_code}", "-X", "POST", url).strip()
    print(f"launch {app} → HTTP {code}")
    if code != "200":
        sys.exit(1)
    time.sleep(args.settle)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("info").set_defaults(fn=cmd_info)
    sub.add_parser("playstate").set_defaults(fn=cmd_playstate)
    d = sub.add_parser("deploy"); d.add_argument("--dir", default="roku"); d.set_defaults(fn=cmd_deploy)
    z = sub.add_parser("zip"); z.add_argument("--dir", default="roku")
    z.add_argument("--out", default="build/roku-legacy/archivewatch-roku.zip"); z.set_defaults(fn=cmd_zip)
    k = sub.add_parser("keys"); k.add_argument("keys", nargs="+")
    k.add_argument("--settle", type=float, default=0.9); k.set_defaults(fn=cmd_keys)
    t = sub.add_parser("type"); t.add_argument("text"); t.set_defaults(fn=cmd_type)
    s = sub.add_parser("shot"); s.add_argument("name"); s.set_defaults(fn=cmd_shot)
    l = sub.add_parser("log"); l.add_argument("seconds", type=int, nargs="?", default=15)
    l.set_defaults(fn=cmd_log)
    la = sub.add_parser("launch"); la.add_argument("--app", default="dev")
    la.add_argument("--params", default=""); la.add_argument("--settle", type=float, default=6)
    la.set_defaults(fn=cmd_launch)
    args = ap.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
