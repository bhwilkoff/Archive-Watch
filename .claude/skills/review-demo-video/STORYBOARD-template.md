# Storyboard: [video name]

Copy this file next to the recordings and fill it in **before filming**.
The `review-demo-video` skill explains each part.

## The reviewer's checklist

One row per item the reviewer's checklist says about the video. A row
with no scene is a gap to fix before filming.

| Checklist item | Scene that proves it | Timestamp in the final video |
|---|---|---|
| Hosted on YouTube, public or unlisted | (upload) | |
| Consent screen, every scope fully expanded and readable | | |
| Scopes shown match the Data Access page and the app's request | | |
| Every requested scope shown working end to end | | |
| Write/delete scopes: the change shown in the user's own account | | |
| Live app: unverified scopes only on a hidden test route | | |
| Every OAuth client in the project accounted for | | |

## Before filming

- Test account: [address], approved by the owner on [date]
- App's grants on that account revoked: [yes, date]
- Review routes: [`?review=...`] force `prompt=consent`
- App state reset so each scene's button is really there: [what]

## Scenes

Write the caption as one plain sentence about what the scene proves. The
story only moves forward.

| # | Part · step | Window | Caption | Must be visible |
|---|---|---|---|---|
| card | Intro | | What the video shows, which scopes, which test account | |
| card | Part 1 | | What the part shows, its scope, its test route | |
| 1 | Part 1 · Step 1 of N | app tab | | |
| 2 | Part 1 · Step 2 of N | Google's pop-up | | every requested scope, expanded |
| card | Closing | | What the app never does; privacy policy | |

## Step log (seconds since each take started)

| Take | Step | Seconds |
|---|---|---|
| | | |

## Review gate (step 6), filled in from the 1 fps sheet

| # | What the scene shows | Matches its caption | Moves forward | No overlay or personal data | Hold OK |
|---|---|---|---|---|---|
| 1 | | | | | |
