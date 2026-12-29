#!/usr/bin/env python3
"""Publish an Archive Watch update to the Amazon Appstore (Fire TV) via the API.

    python3 tools/submit-amazon.py --check                  # can we authenticate yet?
    python3 tools/submit-amazon.py --apk path/to.apk        # upload, leave edit OPEN
    python3 tools/submit-amazon.py --apk path/to.apk --commit   # upload AND submit

RESOLVED 2026-09-09 — it was ONE missing mapping, not a permission
  For five weeks every scope answered `invalid_scope` and this file concluded the
  account could not reach the API. That was wrong, and the wrong conclusion was
  the expensive part: it said "Do NOT re-walk the console nav", so nobody looked
  again.

  The cause: **My Settings > API Access** (developer.amazon.com/apps-and-games/
  console/api-access/home.html) read "No Security Profile Attached" for BOTH the
  App Submission API and the Reporting API. A security profile has to be MAPPED
  to each API; creating one and enabling Login with Amazon is not enough. Two
  clicks — select the existing profile, Attach — and both scopes were granted
  immediately:

      adx_reporting::appstore:marketer   GRANTED   (Vitals / Reporting)
      appstore::apps:readwrite           GRANTED   (this tool)
      --check                            auth OK for amzn1.devportal.mobileapp...

  WHAT WAS DISPROVEN ALONG THE WAY, so nobody re-walks it:
    * "The API Access page does not exist in this console." It does, under
      My Settings > Enterprise Security Features. Two earlier walks missed it.
    * "The page appears once the app is LIVE." The app went live 2026-09-01 and
      the scope was still refused; going live was never the gate.
    * "/settings/console/apiaccess" — genuinely 404s. The real paths are
      /apps-and-games/console/api-access/home.html (mapping) and
      /reporting/console/appstore/apiaccess (the Vitals API Explorer).

  A support case is NOT needed and never was.

CONSTRAINTS THAT SHAPED THIS TOOL
  * APK only. The App Submission API does NOT accept App Bundles, which is why
    the Amazon flavor ships an APK while Play gets an AAB.
  * Edits are staged: create -> upload -> (commit). Without --commit the edit
    is left OPEN so it can be eyeballed in the console first. That default is
    deliberate: this code path has never been exercised against the live API,
    because the scope has never been granted.

Credentials live OUTSIDE the repo at ~/.config/amazon/appstore.json (chmod 600),
the same pattern as the Play service account and the ASC key. Never commit them.
amazon-release.yml runs this in CI with GitHub's own copy (Decision 213).
"""

# THE PUBLIC LISTING URL. Archive Watch is live as ASIN B0HHBW6X29, so
# https://www.amazon.com/dp/B0HHBW6X29 is the canonical page. Link to
# https://www.amazon.com/gp/mas/dl/android?p=com.archivewatch.app instead: it
# resolves to the same listing, survives an ASIN change, and on a Fire device
# opens the Appstore app rather than a web page. Neither URL appears anywhere
# in the developer console -- it is derived from the package name, which is why
# the console is the wrong place to go looking for it.

import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

CRED = os.environ.get("AMAZON_APPSTORE_JSON",
                      os.path.expanduser("~/.config/amazon/appstore.json"))
API = "https://developer.amazon.com/api/appstore/v1"


def creds():
    try:
        return json.load(open(CRED))
    except OSError:
        pass
    import keychain
    found = keychain.json_item("AMAZON_APPSTORE_JSON")
    if found is None:
        sys.exit("No Amazon credentials: tools/secrets.sh keychain-import-file AMAZON_APPSTORE_JSON FILE")
    return found


def token(c):
    data = urllib.parse.urlencode({
        "grant_type": "client_credentials",
        "client_id": c["client_id"],
        "client_secret": c["client_secret"],
        "scope": "appstore::apps:readwrite",
    }).encode()
    req = urllib.request.Request(
        "https://api.amazon.com/auth/o2/token", data=data,
        headers={"Content-Type": "application/x-www-form-urlencoded"})
    try:
        return json.load(urllib.request.urlopen(req, timeout=40))["access_token"]
    except urllib.error.HTTPError as e:
        body = e.read().decode()
        if "invalid_scope" in body:
            sys.exit(
                "invalid_scope — this account still cannot reach the App Submission API.\n"
                "  Everything on our side is already done (Admin owner, security profile,\n"
                "  Login with Amazon enabled). The app was still awaiting review as of\n"
                "  2026-08-31; re-run this once it is LIVE. See the docstring for why.")
        sys.exit(f"token failed: HTTP {e.code} {body[:300]}")


def call(tok, method, path, body=None, ctype="application/json", etag=None,
         soft=False):
    """One authenticated API call. Returns (json_or_bytes, etag)."""
    url = f"{API}{path}"
    headers = {"Authorization": f"Bearer {tok}", "Accept": "application/json"}
    if body is not None:
        headers["Content-Type"] = ctype
    if etag:
        headers["If-Match"] = etag
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        r = urllib.request.urlopen(req, timeout=600)
        raw = r.read()
        tag = r.headers.get("ETag")
        try:
            return json.loads(raw), tag
        except ValueError:
            return raw, tag
    except urllib.error.HTTPError as e:
        detail = e.read().decode()[:400]
        if soft:
            return None, None
        sys.exit(f"{method} {path} -> HTTP {e.code}: {detail}")


def open_edit(tok, app):
    """The app's currently-open edit, or a new one.

    Amazon allows ONE open edit per app, so a run that failed after opening
    one (an upload rejected by a manifest rule, say) leaves it behind and the
    next `POST /edits` answers 409. Reusing it is both what the console does
    and the only way a retry can work."""
    cur, _ = call(tok, "GET", f"/applications/{app}/edits", soft=True)
    eid = (cur or {}).get("id") if isinstance(cur, dict) else None
    if eid:
        print(f"edit {eid} reused (already open)")
        return eid
    edit, _ = call(tok, "POST", f"/applications/{app}/edits")
    eid = edit.get("id") if isinstance(edit, dict) else None
    if not eid:
        sys.exit(f"could not read an edit id from: {str(edit)[:200]}")
    print(f"edit {eid} opened")
    return eid


def put_apk(tok, app, eid, path, add=False):
    """REPLACE the listing's APK by default; --add uploads an extra one.

    Replace is the right verb for shipping a new build and add is almost
    never right, because Amazon orders a multi-APK listing by minSdk: "an APK
    with higher minSDK version must have a higher version code". Uploading
    the 2026-09-10 fix (vc57, minSdk 23) alongside the broken vc49 (minSdk
    29) was refused for exactly that reason — and replacing it is what was
    meant anyway, since one minSdk-23 APK covers every device the other did."""
    with open(path, "rb") as f:
        blob = f.read()
    listed, _ = call(tok, "GET", f"/applications/{app}/edits/{eid}/apks", soft=True)
    existing = listed if isinstance(listed, list) else []
    name = os.path.basename(path)
    if add or not existing:
        print(f"uploading {name} ({len(blob) // 1024 // 1024} MB) …")
        up, _ = call(tok, "POST", f"/applications/{app}/edits/{eid}/apks/upload",
                     body=blob, ctype="application/octet-stream")
        print(f"uploaded: {str(up)[:160]}")
        return
    if len(existing) > 1:
        sys.exit(f"{len(existing)} APKs in this edit — replace is ambiguous; "
                 f"resolve it in the console or pass --add deliberately.")
    apk_id = existing[0].get("id") or existing[0].get("apkId")
    _, tag = call(tok, "GET", f"/applications/{app}/edits/{eid}/apks/{apk_id}")
    print(f"replacing APK {apk_id} with {name} ({len(blob) // 1024 // 1024} MB) …")
    rep, _ = call(tok, "PUT",
                  f"/applications/{app}/edits/{eid}/apks/{apk_id}/replace",
                  body=blob, ctype="application/octet-stream", etag=tag)
    print(f"replaced: {str(rep)[:160]}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="verify auth and stop")
    ap.add_argument("--status", action="store_true",
                    help="report the open edit and the APKs in it, and stop. "
                         "Four users on the 2026-09-11 Reddit thread could not "
                         "install because the LIVE binary is vc49 (minSdk 29); "
                         "'has the fix shipped yet' is the question this answers "
                         "without hand-rolling an API call.")
    ap.add_argument("--apk", help="APK to upload as a new version")
    ap.add_argument("--notes", help="'Recent changes' for the en-US listing. "
                    "Amazon refuses the commit without them "
                    "(error_release_notes_incomplete).")
    ap.add_argument("--commit", action="store_true",
                    help="submit the edit for review (default: leave it open)")
    ap.add_argument("--add", action="store_true",
                    help="upload as an ADDITIONAL APK instead of replacing the "
                         "listing's one (rarely right — see put_apk)")
    a = ap.parse_args()

    c = creds()
    app = c["app_id"]
    tok = token(c)
    print(f"auth OK for {app}")
    if a.status:
        cur, _ = call(tok, "GET", f"/applications/{app}/edits", soft=True)
        if not cur or not cur.get("id"):
            print("no open edit — whatever is live is all there is")
            return 0
        print(f"open edit {cur['id']} status={cur.get('status')}")
        apks, _ = call(tok, "GET",
                       f"/applications/{app}/edits/{cur['id']}/apks", soft=True)
        for k in (apks or []):
            print(f"  APK versionCode={k.get('versionCode')} id={k.get('id')}")
        return 0
    if a.check or not a.apk:
        if not a.apk and not a.check:
            print("nothing to do — pass --apk to upload a build")
        return 0
    if not os.path.exists(a.apk):
        sys.exit(f"no such APK: {a.apk}")
    if a.apk.endswith(".aab"):
        sys.exit("App Bundles are not supported by this API — build the APK "
                 "(./gradlew assembleAmazonRelease).")

    # A binary that the Appstore would hide from Fire OS 7 must never be
    # uploaded. On 2026-09-10 the LIVE build was minSdk 29 — "Fire TV (98):
    # 38 selected" in the console — and users reported every one of their
    # devices as incompatible. The fix existed, unuploaded, for five weeks.
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from audit_fire_tv_manifest import audit as fire_tv_audit
    try:
        findings = fire_tv_audit(a.apk)
    except RuntimeError as e:
        sys.exit(f"cannot audit the APK, so it does not ship: {e}")
    if findings:
        print("refusing to upload — this build would lose Fire TV devices:",
              file=sys.stderr)
        for f in findings:
            print(f"  - {f}", file=sys.stderr)
        sys.exit(1)
    print("fire-tv manifest audit: OK")

    eid = open_edit(tok, app)
    put_apk(tok, app, eid, a.apk, add=a.add)

    if not a.commit:
        print(f"\nedit {eid} left OPEN — review it in the console, then re-run "
              f"with --commit, or commit it there.")
        return 0

    # "Recent changes" live on each language's LISTING, not the edit, and a
    # commit without them is refused (error_release_notes_incomplete —
    # 2026-09-25, the first submission since Decision 111 that needed them).
    if a.notes:
        lst, ltag = call(tok, "GET", f"/applications/{app}/edits/{eid}/listings/en-US")
        if not isinstance(lst, dict):
            sys.exit(f"could not read the en-US listing: {str(lst)[:200]}")
        lst["recentChanges"] = a.notes
        call(tok, "PUT", f"/applications/{app}/edits/{eid}/listings/en-US",
             body=json.dumps(lst).encode(), etag=ltag)
        print("en-US recent changes set")

    # The commit is conditional on the edit's current ETag; fetch it fresh so we
    # can never commit a version of the edit we did not just build.
    _, tag = call(tok, "GET", f"/applications/{app}/edits/{eid}")
    call(tok, "POST", f"/applications/{app}/edits/{eid}/commit", body=b"", etag=tag)
    print(f"edit {eid} COMMITTED — Amazon review begins.")
    _refresh_pulse()
    return 0


def _refresh_pulse():
    """Ask Pulse to re-read the stores now, so the page shows this release
    today rather than at tomorrow's reading. Best effort: a release never
    fails because a dashboard could not be poked."""
    import subprocess
    try:
        subprocess.run(["gh", "workflow", "run", "pulse.yml", "-f",
                        "only=apple_stores,play_stores,amazon_live,roku_engagement,manual_stores,play_crashes"],
                       check=False, timeout=60, capture_output=True)
        print("asked Pulse to re-read the stores")
    except Exception:                                # noqa: BLE001
        pass


if __name__ == "__main__":
    sys.exit(main())
