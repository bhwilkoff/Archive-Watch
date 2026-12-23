# The press page

Each app with a website has one at `/press/`: what it is, its facts, its
screenshots, its icon, and the owner's words once there are any.

| File | Holds | Written by |
|---|---|---|
| `press/_press.json` | Facts, links, screenshots, and the app's own colors and type | Agents, each claim with its source |
| `press/_owner.md` | One line, paragraph, who it is for, quote, announcement | The owner only |
| `press/index.html` | The page | `python3 tools/press_page.py` |

Start from `_owner.md` here and the `_press.json` in `example/`.

**Facts.** The `line`, every fact, link, and `about` block has a `source`:
`{"file": "docs/...", "says": "words that are in that file"}` (`says` may be
a list), or `{"url": "..."}` for a public record such as a store listing. Use
the app's published listing and its own docs. Show no address the site does
not already show. Name only screenshots that exist.

**Owner's words.** Leave the slots empty. An empty slot puts a comment in the
page and shows a visitor nothing. Text with no dated owner line fails the
build. The check cannot tell who typed a dated line; that rule is people's.

**Check.** `python3 tools/test_press_page.py`, run in CI, fails on an undated
slot, a claim its source no longer makes, a missing picture, a new address,
low contrast, or a page edited by hand.
