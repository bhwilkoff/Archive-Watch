#!/usr/bin/env python3
"""NASA titles lose the tape number and keep the words (2026-12-16)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nasa_titles as N  # noqa: E402
import remediate_catalog as R  # noqa: E402

CASES = [
    ("jsc2023m000160 NASAs SpaceX Crew-6 Flight Day 3 Highlights 230904.",
     "jsc2023m000160_NASAs_SpaceX_Crew-6_Flight_Day_3_Highlights_230904", "NASA's SpaceX Crew-6 Flight Day 3 Highlights"),
    ("iss059m261301459 JSC", "iss059m261301459_JSC_2019_0510_SpaceCast-Weekly", "SpaceCast-Weekly"),
    ("iss061m263121559", "iss061m263121559_2019_1108_SpaceCast_weekly", "SpaceCast weekly, November 8"),
    ("iss059m261441525 5-24-19 CSA InFlight Event Astronaut David SaintJacques",
     "iss059m261441525_5-24-19_CSA_InFlight_Event_Astronaut_David_SaintJacques", "CSA InFlight Event Astronaut David SaintJacques"),
    ("jsc2019m000710 Designing-Flames-Aboard-ISS", "jsc2019m000710_Designing-Flames-Aboard-ISS", "Designing Flames Aboard ISS"),
    ("jsc2018m000179Go For Launch-Thumbnail THUMB.jpg", "jsc2018m000179_Go_For_Launch-MXF.mxf", "Go For Launch"),
    ("iss067m261451759 Boeing OFT-2 Undocking 220525.", "iss067m261451759_Boeing_OFT-2_Undocking", "Boeing OFT-2 Undocking"),
    ("Issues of the Day", "issues-of-the-day", None),
    ("ISS: A Tour", "iss-tour", None),
]
fails = [(t, N.clean(t, a), want) for t, a, want in CASES if N.clean(t, a) != want]
# The cleaner's own second pass must leave the result alone.
for t, a, want in CASES:
    if want:
        it = {"archiveID": a, "title": t}
        R.sanitize_title(it)
        once = it["title"]
        R.sanitize_title(it)
        if once != want or it["title"] != once:
            fails.append(("remediate", once, it["title"], want))
for f in fails:
    print("FAIL", f)
print("ok" if not fails else f"{len(fails)} failed")
sys.exit(bool(fails))
