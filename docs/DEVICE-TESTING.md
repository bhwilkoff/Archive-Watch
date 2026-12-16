# Testing on real devices

How this project verifies work on the owner's actual hardware, and the rules
that came from getting it wrong. Companion to `docs/IPHONE-12-AUDIT.md`,
`docs/IPAD-DESIGN.md` and `docs/TVOS-AUDIT.md`.

**The standing directive: the owner is never the tester.** A change ships when
a harness observed it on the glass — not when it compiled, and not when the app
reported its own success.

---

## 1. The fleet

Verified live 2026-09-11. Every row below answered a real query on that date,
not a recollection.

| Lease name | Device | UDID prefix | OS | Notes |
|---|---|---|---|---|
| `atv` | Ben Bedroom — Apple TV 4K (3rd gen) | `C3FBA9DE` | tvOS 27.2 (24K5093g) | The long-standing harness unit |
| `atv-kitchen4k` | **Kitchen 4K — Apple TV 4K (2nd gen)** | `e6ca4f86` | tvOS 27.3 (24K5286g) | Paired 2026-09-11 as "Fireplace TV"; renamed by the owner 2026-11-13 when the 4th gen took its place. `AppleTV11,1`: the oldest 4K silicon on the bench, the floor behind Decision 096's "Fireplace-class hardware constraint" (that name is historical). devicectl may show the old name until the box reconnects; use the UDID |
| `atv-fireplace` | **Fireplace — Apple TV 4K (4th gen)** | `00008150` | tvOS 27.2.1 (24K157) | Paired 2026-11-13. `AppleTV18,1`, the newest silicon in the house, and now the living-room TV the owner watches on: stop at once if they say they are watching. Address by UDID (`00008150-001A11061E01401C`) |
| `atv-movieroom` | **Movie Room — Apple TV 4K (3rd gen)** | `FE70998C` | **tvOS 26.6 (23L773)** | Paired 2026-09-11. The only unit NOT on tvOS 27 — it is the CONTROL for Decision 106's audio fault, which is 27-only |
| — | Kitchen — Apple TV HD (`AppleTV5,3`) | `855ab413` | tvOS 26.6 | **Not in use** (owner, 2026-11-13). Still paired; reads `unavailable` |
| `ipad` | iPad Pro 12.9 (5th gen) | `AC5377E9` | iPadOS 27.0 | Signed in as benwilkoff@gmail.com |
| `iphone` | iPhone 12 | `B4E756E2` | iOS 26.6.1 | Signed in as arlowilkoff@icloud.com — a **different Apple ID**, which is what makes it a real SharePlay peer |
| — | iPhone 15 Pro | `988DE0A7` | iOS 27.0 | Paired |

Two Apple IDs across the fleet is a feature, not an accident: SharePlay,
CloudKit sync and Sign in with Apple all behave differently between "two
devices, one account" and "two accounts".

**Three Apple TVs is now a feature too.** Two are on tvOS 27 and one is on
26.6, which is exactly the split Decision 106 had to reason about from a
single data point. Any tvOS-version-dependent claim can now be tested rather
than inferred. And the Fireplace unit is second-generation hardware, so a
change that is fine on the 3rd-gen units is not proven until it runs there.

### The non-Apple bench

| Device | Address | OS | State |
|---|---|---|---|
| Roku Streaming Stick 4K | `10.0.0.155` | Roku OS 15.3.4 | developer mode ON; sideloaded `Archive Watch 1.0.58` |
| Roku 2 XD (`3050X`, "Kitchen") | `10.0.0.81` | Roku OS **9.1.0** (final — never updates again) | developer mode ON; the LEGACY FLOOR. ARM11 600 MHz, 256 MB for the whole system, 720p UI. Sideload + playback verified 2026-09-11 |
| Google TV (SEI Dongle R 4K) | `10.0.0.55:5555` | Android 14 / API 34 | adb connected |
| Fire TV Stick 4K Max (`AFTKRT`) | `10.0.0.139:5555` | Fire OS 8 / Android 11 / API 30 | adb connected |
| Pixel 8a | `adb-3B211JEKB14516…_adb-tls-connect._tcp` | Android 17 / API 37 | adb over TLS |
| This Mac | — | macOS 27.0 (26A5425a) | Xcode 27.1 RC at /Applications/Xcode.app (public Xcode only, never a beta — owner 2026-10-08); `DEVELOPER_DIR` must point at it |

### The Roku 2 XD is the floor, and it is worth keeping

It is the oldest thing this project supports and the only device that says
so out loud. Two faults hid until it ran the channel, and neither was
visible on any modern player:

* **`continue for`** — 34 uses across 6 components, newer than the firmware.
  The install refused exactly those six by name. `tools/test_roku_legacy_syntax.py`
  now reports them and asserts its finding against the device's own verdict.
* **`roDeviceInfo.GetOSVersion()`** — used to GUARD the newer memory APIs, and
  itself newer than 9.1. The guard written to protect old players was what
  killed the channel on one. Ask whether a COMPONENT exists; never ask the
  firmware its version to decide whether you may ask it something.

**Verified on it, 2026-09-11:** install success, channel launches, Home
renders with real posters, and **The General played 6m40s continuously at
exactly 1.00x real time, `error="false"`, no stalls** — read from
`/query/media-player`, because a Roku screenshot shows a black video plane.

It also named its own optimisation: "Loaded texture (500 x 750) larger than
the UI resolution (1280 x 720)". Bounding the tile decode (`loadWidth`/
`loadHeight`) took oversized-texture warnings 17 -> 6 on the same drive.

### Pairing a new Apple TV (Xcode 26)

**Window → Devices and Simulators is GONE in Xcode 26.** The pathway is
**Xcode → Open Developer Tool → Device Hub**, then the **+** button →
**Pair Nearby Device…** → the **Apple TV** tab. On the TV, go to
**Settings → General → Remote Devices** and leave that screen open; the TV
then appears in the dialog's list, and selecting it and pressing Next puts a
six-digit code on the TV.

Two traps worth knowing. `devicectl manage pair` cannot start this — it answers
"The specified device was not found" for a TV that is not already on that
Remote Devices screen, because Xcode is what triggers the pairing, not the TV.
And once paired, a TV reads `available (paired)` with `tunnelState:
disconnected` until something talks to it; addressing it BY NAME can fail with
"multiple devices have the name", so **address a TV by its UDID** and allow a
long timeout on the first call, which is what actually establishes the tunnel.

**`unavailable` with `transport None` is the MAC not finding the TV — not the
TV.** 2026-09-24, both Ben Bedroom (tvOS 27.2) and Movie Room (26.6) read
`tunnel unavailable, transport None` after each had connected earlier that
day, while the iPad read `localNetwork`; every install answered
`CoreDeviceError 4016` with `CurrentlyAssertableStates = ()`. The TVs were
awake (`wake_tv()` True) and advertising `_remotepairing._tcp`. None of these
restored it: the lease + wake + long-timeout UDID call, `devicectl device
reboot` (it needs the same connection), or restarting CoreDeviceService. An
earlier note here blamed the tvOS 27.2 update and prescribed re-pairing; Movie
Room on 26.6 in the same state disproves that. **RESOLVED 2026-09-24 by restarting
the Mac** (the owner restarted and updated it to macOS 27.2): every TV read
`available (paired)` straight afterwards and the documented lease + wake + UDID
install worked first time. The update also removed the Metal toolchain, so the
first tvOS build failed until `xcodebuild -downloadComponent MetalToolchain`.

**Movie Room was never in the tvOS provisioning profile** (MIInstallerErrorDomain
13, "This provisioning profile cannot be installed on this device"). Fixed
2026-09-24 by building once against it: `xcodebuild ... -destination
id=FE70998C-0E9E-5763-B421-D2977E16FB59 -allowProvisioningUpdates
-allowProvisioningDeviceRegistration build`, which registers the device and
regenerates the profile; the generic-destination build then installs there too.

## 2. Device leases — sharing hardware with another session

Several Claude Code sessions run against this Mac at once (Archive Watch and
Tidbits Trivia). They contend for the same physical devices, and the failure
mode is silent: a second session installs over your build, or launches an app
while you are mid-screenshot, and you diagnose a bug that does not exist.

`tools/devlease.py` is a cooperative lease protocol, adopted verbatim from the
Tidbits Trivia session so both sides speak it identically:

```python
import devlease
with devlease.lease("atv", task="what you are doing", ttl=1500, wait=900):
    ...   # the device is yours for the whole block
```

State lives in `~/.device-lease/<device>.json`, is pid-scoped, and expires.
**Never steal a lease.** If it is held, wait or work on something else.

### The lease lesson, learned the hard way

Hold the lease for **the whole run, in a single process** — install, launch,
screenshot, assert. Taking a lease per invocation leaves gaps between calls,
and the other session grabbed the Apple TV in exactly one of those gaps.

## 3. devicectl recipes

Requires `DEVELOPER_DIR` exported into the subprocess — it is not inherited
from a plain `os.environ` copy if the parent shell never set it.

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

xcrun devicectl list devices
xcrun devicectl device install app --device <UDID> /path/ArchiveWatch.app
xcrun devicectl device info apps --device <UDID>          # VERIFY the version
xcrun devicectl device process launch --device <UDID> --terminate-existing <bundle>
xcrun devicectl device process launch --device <UDID> --console <bundle>   # readable log
xcrun devicectl device capture screenshot --device <UDID> --destination out.png   # 3840x2160 on ATV
# There is no `openURL` subcommand (Xcode 27 beta). Open a URL by launching the
# app that should receive it; for the web app on a phone that is Safari:
xcrun devicectl device process launch --device <UDID> --payload-url 'https://archivewatch.org/#/library' com.apple.mobilesafari
# Pixel / Android Chrome:  adb -s <serial> shell am start -a android.intent.action.VIEW -d '<url>' com.android.chrome
#                          adb -s <serial> exec-out screencap -p > out.png
```

Gotchas, each of which cost a debugging cycle:

- **Environment variables are JSON**, not `-e KEY=VALUE`. The flag form fails
  with `NSCocoaErrorDomain 3840`.
- **The iOS bundle id is `app.archivewatch.tvos`** on every Apple platform —
  they share one App Store record (Decision 042). Guessing `.ios` yields a
  silent "app not found" that looks like a failed install.
- **A test is not over because a terminate command RAN.** `devicectl device
  process terminate` takes **`--pid`** (from `devicectl device info processes`),
  NOT `--bundle-identifier` — given the wrong flag it prints its usage text and
  exits, which looks like output and is not success. Verify by asking the
  DEVICE what is still running (`info processes | grep -c` must be 0), never by
  the terminate's own output, and never by counting lines. A film was left
  playing on the owner's bedroom Apple TV twice this way (2026-09-17,
  2026-09-18).
- **Installs work while the Apple TV sleeps; launches do not** ("System is
  asleep"), and there is no wake verb. `atv_scenario.wake_tv()` handles it.
- **There is no touch injection.** Interaction is deep links, launch
  environment hooks (`AW_START_TAB`, `AW_START_ITEM`), and on-device audit
  modes (`AW_UI_AUDIT=1`) — not synthesized taps.

## 4. Verify the artifact, never the build

**`| tail` on an `xcodebuild` invocation once hid a `BUILD FAILED`** and nearly
had a fix reported as verified. Two rules:

```bash
xcodebuild ... 2>&1 | grep -E "^e: |error: |BUILD SUCCEEDED|BUILD FAILED"
```

and, after installing, read the version back off the device with
`devicectl device info apps` rather than inferring it from a successful build.
A stale build on one device is invisible and explains symptoms it did not
cause: the Apple TV sat three builds behind the iPad through an entire
SharePlay debugging session.

## 5. Judge pixels with OCR, not by eye

Two black screenshots were once read as "playback is broken". OCR showed the
film's opening credits — it was a dark scene. Screenshots are evidence only
once something has *read* them.

This cuts both ways for focus-driven UI: focus is invisible to a screenshot,
which has misled in both directions (a rendered-but-unreachable EPG; a
"broken" Surprise that worked). Assert where a navigation **lands**, not that a
screen drew.

## 6. Schemes

The macOS app is a **separate scheme**. `-scheme ArchiveWatch` with
`-destination generic/platform=macOS` fails with "Unable to find a destination
matching the provided destination specifier", which reads like a toolchain
problem and is not.

```bash
xcodebuild -scheme "ArchiveWatch"       -destination 'generic/platform=tvOS'
xcodebuild -scheme "ArchiveWatch"       -destination 'generic/platform=iOS'
xcodebuild -scheme "Archive Watch Mac"  -destination 'generic/platform=macOS'
```

## 7. What cannot be automated here

- **Passcodes and passwords.** Entering credentials into any field is out of
  scope for the agent, including when the owner supplies them. Device unlock,
  Apple ID sign-in and portal passwords are owner steps.

  **ANDROID NEEDS EXACTLY ONE OF THEM, AND ASKING TWICE IS A BUG.** The Pixel
  has a secure keyguard, so `wm dismiss-keyguard` does not open it — what it
  does is stop a dismissed keyguard RE-ENGAGING. The protocol (owner,
  2026-08-28: *"never ask for repeated unlocks"*) is therefore:

      adb -s <dev> shell svc power stayon true          # 15 = all charge modes
      adb -s <dev> shell settings put system screen_off_timeout 1800000

  With those set, the owner unlocks ONCE and the screen never sleeps again, so
  every later run wakes into an unlocked device. `gtv_scenario.launch()` does
  the wake + dismiss + Back sequence on every launch.

  **Check `svc power stayon` BEFORE reporting a device as locked.** On
  2026-09-14 the setting had been lost (timeout back to 120 s), the phone
  re-locked mid-run, and the owner was told "the phone is locked" three times
  across one session — for a condition the repo already knew how to prevent
  and which they had explicitly asked never to be asked about again. The
  protocol existed only as a comment inside `tools/gtv_scenario.py`, which is
  why it was not found. That is what this entry is for.

  This does NOT change the credential rule: the agent still never draws the
  pattern or types the passcode, whoever offers it. A locked device
  INSTALLS fine and refuses to launch (`FBSOpenApplicationErrorDomain error 7`,
  "Locked"), which arrives as an empty console plus an empty screenshot — i.e.
  as several unrelated failures and two VACUOUS passes. `download_audit.py`
  probes for it and names the condition once. `devicectl device simulate
  biometrics` is not supported on this iPad; opening the Device Hub screen
  viewer (`open "devices://device/open?id=<UDID>"`) DOES wake it to the
  passcode prompt, which is as far as automation goes.
- **FaceTime call placement between two Apple IDs.** The app's own sharing
  controller can start the call; verifying the *system's* call UI cannot be
  driven from here.
- **Store submission review outcomes.** The build uploads; a human submits.

## 8. Harnesses in the repo

| Harness | What it proves |
|---|---|
| `tools/ios_scenario.py` | iPhone/iPad flows, deep-link driven |
| `tools/atv_scenario.py` | Apple TV wake, launch, screenshot, OCR |
| `tools/devlease.py` | Cooperative device sharing between sessions |
| `FunctionalAudit.swift` (`AW_UI_AUDIT=1`) | 44 on-device tvOS assertions |
| `tools/test_catalog_audit.swift` | The same checks against the live published DB, from the Mac |
| `tools/test_home_screen_probe.py` | The backgrounded-launch guard — written to FAIL against the old code first |
| `tools/verify_tv_focus.sh`, `tv_browser_tests.js` | Focus reachability on TV surfaces |
| `tools/download_audit.py` + `DownloadAudit.swift` (`AW_DOWNLOAD_AUDIT`) | Offline downloads end to end: a real archive.org transfer, the file on disk, AVFoundation decoding it, removal — and the offline surfaces by OCR |

### 8a. iPhone launch doors (DEBUG builds only)

Pass as `-e '{...}'` to `devicectl device process launch` (or `env=` in
`tools/ios_scenario.launch`). They exist so a sweep reaches every surface
without a tap on the owner's device (2026-09-27 design loop). The iPhone 12 is
the rapid-iteration device (owner: "Use the iPhone 12 as the testing device
for rapid iteration").

| Door | What it does |
|---|---|
| `AW_START_TAB=home\|browse\|channels\|search\|library` | lands on a tab |
| `AW_START_ITEM=<archiveID>` | opens that Detail; with `AW_AUTOPLAY=1` plays it |
| `AW_MUTE=1` | the player is silent (use it: never play audio at the owner) |
| `AW_CHANNELS_MODE=onNow\|guide` | Channels' phone view |
| `AW_TUNE_CHANNEL=<id>`, `AW_SURF=N` | tunes a channel; changes channel N times, 6 s apart |
| `AW_OPEN_SCHEDULE=<channel id>` | a channel's day schedule |
| `AW_BROWSE_SCOPE=tv\|collections`, `AW_BROWSE_FILTER=type=…,decade=…` | Browse scope and chips |
| `AW_SEARCH=<query>` | types a search |
| `AW_OPEN_COLLECTION=<id>`, `AW_OPEN_CATEGORY=<contentType>` | a collection or category grid |
| `AW_OPEN_SETTINGS=1` | the Settings sheet |
| `AW_HOME_SCROLL=categories\|decades` | Home scrolled to a row |
| `AW_TYPE_SIZE=xxxLarge\|accessibility2\|accessibility3` | the whole app at that Dynamic Type size |
| `AW_NO_SYNC=1` | nothing leaves the device for this launch (iPhone and Apple TV) |
| `AW_TEST_SWEEP=<id,id>` | removes every "Play audit" list and those titles' watch history, and logs `AWLIST sweep ... listsLeft= historyLeft=` (iPhone and Apple TV) |
| `AW_TEST_LIST=<Play audit name>\|<id,id>` | Apple TV only: makes that list and opens it, because the remote cannot type. `AW_MUTE=1` silences its player too |

Picture-in-picture is exercised by playing a film (`AW_AUTOPLAY` + `AW_MUTE`),
launching another app (`com.apple.Preferences`) so PiP starts automatically,
then launching Archive Watch again WITHOUT `--terminate-existing`; judge motion
by differencing two screenshots of the PiP window. Restore needs a tap and is
not automated.

### 8b. Pressing an Apple TV's remote

Measured on Fireplace, 2026-11-04, each one read as a product defect first:

- `atvremote select` sends the press and waits for the reply before the
  release. On a loaded Mac that gap is a LONG press: Play did nothing and a
  poster opened its context menu, while up, down and left all worked. Send
  both halves together over one connection (`asyncio.gather` of
  `api.hid_command(True, c)` and `(False, c)`): 15 ms, and select works.
- With the transport bar hidden, right is skip ahead and select is pause. The
  bar lasts about five seconds, and a screenshot takes about that long, so
  press `up`, `right`, `select` inside one connection.
- A launch with `--terminate-existing` over an open player can come up on the
  tvOS Home screen. Read the screen before pressing anything: a select there
  opens whichever app has focus. **The check must fail closed**: press only when
  text expected from our own page is read off the screen. On 2026-12-16 a script
  that pressed without looking opened the owner's Photos app and captured family
  pictures (deleted). `frame_is_home_screen` is not that check: it answers "not
  home" when it cannot read the frame, and it does not know other apps. The same
  goes for keeping a picture: an iPad launch left the owner's Home screen up, and
  the capture was of that. Keep a frame only when our own words are on it, and
  stop if a device keeps leaving our app: someone is using it.

## 9. Severing the network without severing yourself

To prove something works offline, deny the network to the APP'S PROCESS:

```bash
sandbox-exec -p '(version 1)(allow default)(deny network*)' "$APP/Contents/MacOS/$BIN"
```

**Never `networksetup -setairportpower en0 off`.** This Mac's default route IS
en0, so switching Wi-Fi off cuts the agent session driving the test, and there
is nothing left to switch it back on with. The sandbox profile is also the
better experiment: the machine stays connected, so a pass cannot be explained
by the network having been down for unrelated reasons.

Two things to know. `sandbox-exec` collides with the **App Sandbox
entitlement**, so run an ad-hoc re-signed copy (`codesign --force --deep --sign
-`) with that entitlement stripped — note this moves the container, so prepare
and assert in the SAME configuration. And always carry a **negative control**:
the audit fetches archive.org and requires it to FAIL, because "it played" is
otherwise equally consistent with the severing not having happened.

A physical iPhone/iPad cannot be put into airplane mode from here at all. There
the offline proof is structural — assert that the URL handed to AVFoundation is
`file://`, which cannot reach the network — plus `AW_FORCE_OFFLINE=1` to render
the offline UI for a screenshot. That hook fakes the STATE, never the response
to it.

A regression test is only known to work once it has been checked to **fail**
against the code that had the bug.
