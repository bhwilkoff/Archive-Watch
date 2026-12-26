#!/usr/bin/env bash
# Build a signed Android App Bundle and publish it to Google Play from the command line — no Android
# Studio, no manual upload (the Play analog of tools/submit-appstore.sh). Bumps versionCode, builds
# the release AAB with the upload key from the Keychain (tools/with_signing.sh), then uploads + releases
# via tools/play-publish.py (Google Play Developer API v3).
#
#   tools/submit-play.sh [--track production|internal|alpha|beta] [--notes "..."] [--rollout 0.1] [--draft] [--no-bump]
#
# One-time setup (the only thing not already in place):
#   A Google Play Developer API service-account JSON key, with release permission for the app granted
#   in Play Console (Users and permissions). It lives in the login Keychain
#   (tools/secrets.sh keychain-import-file PLAY_SERVICE_ACCOUNT_JSON FILE); the old
#   ~/.config/play/archivewatch-play.json or PLAY_SERVICE_ACCOUNT_JSON still work. It belongs in NO git repo.
set -euo pipefail
cd "$(dirname "$0")/.."

TRACK="internal"; NOTES=""; ROLLOUT=""; DRAFT=""; BUMP=1; LOCAL=0

# A release build is R8 plus a full Kotlin compile. On 2026-09-09 one of them
# took this Mac to 18% free memory and 7,002,846 pageouts while the owner was
# trying to use it for something else. So the DEFAULT is now to hand the build
# to CI, which also has no Play-signed copy in the way of the smoke test.
# `--local` still builds here for the cases where that is genuinely wanted.
while [ $# -gt 0 ]; do
  case "$1" in
    --track) TRACK="$2"; shift 2;;
    --local) LOCAL=1; shift;;
    --notes) NOTES="$2"; shift 2;;
    --rollout) ROLLOUT="$2"; shift 2;;
    --draft) DRAFT="--draft"; shift;;
    --no-bump) BUMP=0; shift;;
    *) echo "unknown arg: $1"; exit 1;;
  esac
done

GRADLE="android/app/build.gradle.kts"
# Play caps release notes at 500 characters and enforces it at COMMIT — the
# very last call, after the bundle is built and uploaded. A 513-character note
# cost a seven-minute CI run on 2026-09-13 and burned a versionCode with it.
# Checked HERE, before anything is bumped, built or dispatched, because that is
# the only place where failing costs nothing.
if [ -n "$NOTES" ]; then
  N=${#NOTES}
  if [ "$N" -gt 500 ]; then
    echo "Release notes are $N characters; Play's limit is 500."
    echo "Shorten by $((N - 500)) and re-run — nothing has been built or bumped yet."
    exit 1
  fi
fi

# The Play service account: the environment, else the login Keychain (tools/keychain.py), else the old file.
KEY="${PLAY_SERVICE_ACCOUNT_JSON:-$HOME/.config/play/archivewatch-play.json}"
if [ -z "${PLAY_SERVICE_ACCOUNT_JSON:-}" ] && [ ! -f "$KEY" ] && ! python3 tools/keychain.py has PLAY_SERVICE_ACCOUNT_JSON; then
  echo "No Play service account: tools/secrets.sh keychain-import-file PLAY_SERVICE_ACCOUNT_JSON FILE"; exit 1
fi

# Bump versionCode (+1) — Play rejects any previously-uploaded versionCode, even unreleased ones.
if [ "$BUMP" = 1 ]; then
  CUR="$(grep -E '^\s*versionCode\s*=' "$GRADLE" | head -1 | sed -E 's/[^0-9]//g')"
  NEW=$((CUR + 1))
  /usr/bin/sed -i '' -E "s/(versionCode[[:space:]]*=[[:space:]]*)[0-9]+/\1$NEW/" "$GRADLE"
  echo "versionCode $CUR → $NEW"
fi

if [ "$LOCAL" -eq 0 ]; then
  echo "Handing this to CI so it does not run on your machine."
  echo "  (pass --local to build here instead)"
  ARGS=(-f "track=$TRACK")
  [ -n "$NOTES" ]   && ARGS+=(-f "notes=$NOTES")
  [ -n "$ROLLOUT" ] && ARGS+=(-f "rollout=$ROLLOUT")
  gh workflow run play-release.yml "${ARGS[@]}"
  echo
  echo "Watch it:   gh run watch \$(gh run list --workflow=play-release.yml --limit 1 --json databaseId -q '.[0].databaseId')"
  echo "Then, after using the internal build on a real device:"
  echo "  gh workflow run play-release.yml -f promote=<versionCode>"
  exit 0
fi

VN="$(grep -E '^\s*versionName\s*=' "$GRADLE" | head -1 | sed -E 's/.*"(.*)".*/\1/')"
VC="$(grep -E '^\s*versionCode\s*=' "$GRADLE" | head -1 | sed -E 's/[^0-9]//g')"
echo "Building Android $VN (versionCode $VC) …"

# GOOGLE flavor — Play is this flavor's store. The amazon flavor is the
# GMS-free Fire TV build and must never be uploaded here (Decision 047 §6.6).
python3 tools/devlease.py build -- tools/with_signing.sh sh -c 'cd android && ./gradlew --quiet bundleGoogleRelease'
AAB="android/app/build/outputs/bundle/googleRelease/app-google-release.aab"
[ -f "$AAB" ] || { echo "AAB not produced at $AAB"; exit 1; }
echo "signed AAB: $AAB ($(du -h "$AAB" | cut -f1))"

# ---- RELEASE SMOKE TEST (skip with AW_SKIP_SMOKE=1) --------------------------
# Google Play rejected vc43 for "crashes after opening": R8 removed the no-arg
# constructor of androidx.work.impl.WorkDatabase_Impl, which Room instantiates
# reflectively, so the app died in InitializationProvider on every launch. Only
# the RELEASE build minifies, so every debug install looked perfect and nothing
# in the build or the test suite could see it. The only thing that catches this
# class of defect is running the shipping artifact on a real device — so the
# ship script now does, before it uploads anything.
if [ "${AW_SKIP_SMOKE:-0}" != "1" ]; then
  ADB="${ADB:-$HOME/Library/Android/sdk/platform-tools/adb}"
  # Try every attached device, not just the first: the first may hold a
  # Play-signed or other-flavour copy of the same package, and installing over
  # it fails (INSTALL_FAILED_UPDATE_INCOMPATIBLE). Picking one device blindly
  # turned a passing smoke test into a failed SHIP.
  # Two agent sessions share this bench through one adb daemon, so a device can
  # be mid-test for another repo. Skip any device that is LEASED elsewhere
  # (tools/devlease.py, protocol shared with Tidbits-Trivia) rather than
  # force-stopping a peer's app and calling the result a smoke test.
  leased_elsewhere() {   # $1 = adb serial
    python3 - "$1" <<'PY' 2>/dev/null || return 1
import sys, os
sys.path.insert(0, "tools")
try:
    import devlease
except Exception:
    sys.exit(1)                       # no lease tooling: behave as before
KEYS = {"10.0.0.139:5555": "firetv", "10.0.0.55:5555": "androidtv"}
dev = KEYS.get(sys.argv[1])
if not dev:
    sys.exit(1)
held = devlease.read(dev)
if held and held.get("pid") != os.getpid():
    print(f"{dev} held by {held.get('owner')} — {held.get('task') or 'unnamed'}")
    sys.exit(0)
sys.exit(1)
PY
  }
  SMOKE_SERIAL=""
  for CAND in $("$ADB" devices | awk 'NR>1 && $2=="device" {print $1}'); do
    if HOLDER=$(leased_elsewhere "$CAND"); then
      echo "  skipping $CAND — $HOLDER"; continue
    fi
    SMOKE_SERIAL="$CAND"; break
  done
  if [ -z "$SMOKE_SERIAL" ]; then
    echo "SMOKE TEST SKIPPED — no adb device attached."
    echo "  A release build has shipped broken before precisely because nobody ran it."
    echo "  Connect a device, or re-run with AW_SKIP_SMOKE=1 to accept that risk."
    exit 1
  fi
  echo "Smoke-testing the RELEASE build on $SMOKE_SERIAL …"
  python3 tools/devlease.py build -- tools/with_signing.sh sh -c 'cd android && ./gradlew --quiet assembleGoogleRelease'
  APK="android/app/build/outputs/apk/google/release/app-google-release.apk"
  [ -f "$APK" ] || { echo "release APK not produced at $APK"; exit 1; }
  INSTALLED=""
  for CAND in $("$ADB" devices | awk 'NR>1 && $2=="device" {print $1}'); do
    # Re-check the lease HERE too. The selection loop above skips a leased
    # device, but this loop used to install on the first device that would
    # accept the APK — so a peer's leased Fire TV got the release build
    # installed and launched anyway (observed 2026-09-03, mid-audit). A lease
    # that is honoured in one loop and ignored in the next is not an interlock.
    if HOLDER=$(leased_elsewhere "$CAND"); then
      echo "  skipping $CAND — $HOLDER"; continue
    fi
    if "$ADB" -s "$CAND" install -r "$APK" >/dev/null 2>&1; then
      SMOKE_SERIAL="$CAND"; INSTALLED=1; break
    fi
    echo "  (could not install on $CAND — trying the next device)"
  done
  if [ -z "$INSTALLED" ]; then
    echo "SMOKE TEST FAILED — the release APK would not install on any attached device."
    echo "  A Play-signed or other-flavour copy of com.archivewatch.app is usually the cause:"
    echo "  uninstall it on the test device and retry."
    exit 1
  fi
  echo "  installed on $SMOKE_SERIAL"
  "$ADB" -s "$SMOKE_SERIAL" logcat -c >/dev/null 2>&1
  # Launch, tolerating the launcher's own exit code: `monkey` returns non-zero
  # on Fire OS even when it works (it never foregrounds there), and under
  # `set -euo pipefail` that killed the whole SHIP right after a SUCCESSFUL
  # install. The verdict comes from the checks below — a crash log, and
  # whether the activity resumed — never from the launcher's status.
  "$ADB" -s "$SMOKE_SERIAL" shell monkey -p com.archivewatch.app -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
  "$ADB" -s "$SMOKE_SERIAL" shell monkey -p com.archivewatch.app -c android.intent.category.LEANBACK_LAUNCHER 1 >/dev/null 2>&1 || true
  "$ADB" -s "$SMOKE_SERIAL" shell am start -n com.archivewatch.app/app.archivewatch.android.MainActivity >/dev/null 2>&1 || true
  sleep 14
  CRASHES="$("$ADB" -s "$SMOKE_SERIAL" logcat -d 2>/dev/null | grep -c 'FATAL EXCEPTION' || true)"
  if [ "$CRASHES" != "0" ]; then
    echo "SMOKE TEST FAILED — the release build crashed on launch. NOT uploading."
    "$ADB" -s "$SMOKE_SERIAL" logcat -d 2>/dev/null | grep -A 12 'FATAL EXCEPTION' | head -20
    exit 1
  fi
  RESUMED="$("$ADB" -s "$SMOKE_SERIAL" shell dumpsys activity activities 2>/dev/null | grep -c 'com.archivewatch.app/app.archivewatch.android.MainActivity' || true)"
  [ "$RESUMED" = "0" ] && { echo "SMOKE TEST FAILED — no crash, but the app is not on screen."; exit 1; }
  echo "smoke test PASSED — release build launched, 0 fatal exceptions."
fi
# -----------------------------------------------------------------------------

# Ensure a local venv with the Google API libs (gitignored; keeps system Python clean).
VENV="tools/.play-venv"
if [ ! -x "$VENV/bin/python" ]; then
  echo "Creating $VENV with google-api-python-client + google-auth …"
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q --upgrade pip google-api-python-client google-auth
fi

ARGS=(--track "$TRACK")
[ -n "$NOTES" ] && ARGS+=(--notes "$NOTES")
[ -n "$ROLLOUT" ] && ARGS+=(--rollout "$ROLLOUT")
[ -n "$DRAFT" ] && ARGS+=("$DRAFT")
[ -f "$KEY" ] && export PLAY_SERVICE_ACCOUNT_JSON="$KEY"
"$VENV/bin/python" tools/play-publish.py "$AAB" "${ARGS[@]}"

echo "✓ Android $VN (versionCode $VC) published to the '$TRACK' track."
