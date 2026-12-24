#!/usr/bin/env python3
"""tools/asc_build_exists.py stops an upload only when App Store Connect already has that build number on a platform
being built. A stand-in for the ASC client holds one Mac upload of build 49 and answers as ASC does: a query with no
platform filter returns it whatever is being built. Run: python3 tools/test_asc_build_exists.py

MEASURES (function): an iPhone upload goes ahead when only the Mac has that build number, and a number already taken on a platform being built is refused before the archive
IF RED (2): hold the merge; a store upload is refused for no reason, or fails after the whole archive
SEEN RED: tools/asc_build_exists.py: `f"&filter[preReleaseVersion.platform]={PLATFORMS[p]}&limit=1"` -> `f"&limit=1"`
"""
import contextlib
import io
import os
import sys
import types
import urllib.parse

UPLOADED = {("49", "MAC_OS")}


def api(method, path):
    query = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(path).query))
    if path.startswith("/v1/apps?"):
        return {"data": [{"id": "1"}]}
    platform = query.get("filter[preReleaseVersion.platform]")
    return {"data": [{"id": b + p} for b, p in UPLOADED
                     if b == query["filter[version]"] and platform in (None, p)]}


sys.modules["asc_certs"] = types.SimpleNamespace(api=api)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc_build_exists  # noqa: E402

failed = 0
for args, want, what in [
    (["49", "ios"], 0, "iOS goes ahead when only the Mac has 49"),
    (["49", "tvos"], 0, "tvOS goes ahead when only the Mac has 49"),
    (["49", "mac"], 1, "the Mac is refused its own 49"),
    (["49", "all"], 1, "all platforms are refused when one of them has 49"),
    (["49"], 1, "no platform named means all of them"),
    (["50", "all"], 0, "a new number goes ahead"),
]:
    sys.argv = ["asc_build_exists.py", "1.0.48", *args]
    with contextlib.redirect_stdout(io.StringIO()) as out:
        got = asc_build_exists.main()
    ok = got == want
    failed += not ok
    print(f"{'ok  ' if ok else 'FAIL'} {what}" + ("" if ok else f": exit {got}, {out.getvalue().strip()}"))
    assert ok or not os.environ.get("TESTPROOF"), what



def down(method, path):
    raise SystemExit("ASC 503")          # what asc_certs.api does with an HTTP error


asc_build_exists.C.api = down
sys.argv = ["asc_build_exists.py", "1.0.48", "49", "ios"]
with contextlib.redirect_stdout(io.StringIO()):
    try:
        got = asc_build_exists.main()
    except SystemExit as e:
        got = e.code
ok = got == 0
failed += not ok
print(f"{'ok  ' if ok else 'FAIL'} an App Store Connect error does not stop the build")
assert ok or not os.environ.get("TESTPROOF"), "an ASC error stopped the build"

print(f"{7 - failed}/7 passed")
sys.exit(1 if failed else 0)
