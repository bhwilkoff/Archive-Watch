# Reviewing design and copy

For the reader who judges a changed screen or sentence. The standard it serves is `docs/TESTING.md`.

The owner, December 22, 2026: "There is no perfect version that can be used for tests. ... We should measure whether or not the designs and copy meet the documented expectations."

**Judge the screen against what is written, not against how it looked before.** A difference from the last version is not a finding. A preference with no document behind it is not a finding either; if it matters, propose the rule.

## Before judging

1. Look at the drawn screen, at phone size and one large size, in light and dark. Code is not a screen. If you have no picture, say which screens you did not see, and do not pass them.
2. Look at `docs/images/judge/control.png` first and answer the questions for it. It is a screen made wrong on purpose. Whoever asked for the review checks those answers against `docs/images/judge/control-answers.md`, which the reader does not open. If the reader missed any, the review does not count.

The fleet plugin does the same by itself for layout. Its readers (`layout.py`) first judge two pages of the plugin's own, one
right and one with its words against its cards, and when they get either wrong, no answer of theirs counts.

## The questions

Each is yes, no, or could not see. A no needs all three: **where** (the screen and element, or the file and line), **the expectation** (the document and its words, quoted), and **the fix** in one sentence.

| # | Question | Where the expectation is written |
|---|---|---|
| 1 | Is every control, sheet, menu, and gesture the platform's own, unless a document says why not? | `native-platform-first`; the platform's page in `docs/platforms/`; the app's `*-DESIGN.md` |
| 2 | Is there one clear main action? | the app's `*-DESIGN.md` |
| 3 | Is the hierarchy made with type and space, with no more than six levels, and no tinted boxes, extra rules, or badges? | `mobile-first-density-design`, rules 1 and 2; `docs/platforms/design-system.md` |
| 4 | Does it work at 375 px: nothing cut off, covered, or too small to press? | `docs/platforms/design-system.md`; `mobile-first-density-design` |
| 5 | Do color, type, and icons come from the tokens and the platform's icon set? | `AGENTS.md`, Shared design system |
| 6 | Are loading, empty, error, and offline each designed, and does each say what to do next? | `universal-feature-states` |
| 7 | Is every caption a refusal, a warning, or a fact the person could not see for themselves? | `mobile-first-density-design`, rule 7 |
| 8 | Do the words follow the writing guide: its refused words, no em dashes, no run of short commands, the Oxford comma? | `docs/maintaining/WRITING.md` |
| 9 | Would it read as the owner's own sentence? | `docs/maintaining/WRITING.md`; `docs/human-shaped/PRINCIPLES.md`, principle 13 |
| 10 | Does it add to what a person can do, leave the decision with them, and pretend nothing? | `docs/human-shaped/PRINCIPLES.md`, principles 2, 11, 12, and 13 |

An app's own design document wins over the shared ones. A skill named here is in `.claude/skills/` or in the plugin of the same name.

## After judging

The report ends with a table: the screen, its files, the picture that was opened, and Pass, Finding, or Later. The fleet's
merge step reads the table from a comment under `Screens at <commit>` and checks it against the pictures that were opened.

"Not seen" is a failure, not a footnote. `grid.py` in the fleet plugin lists every screen from the code on every device the
app is built for.

**A merge is held only for what the change brought** (Decision 078). `merge.py` needs a fresh picture of each changed screen,
and `compare.py` shows a reader that did not build it the screen before and after. A fault in both goes on the app's fix
list, `docs/fix-list.json`, and merges; a new one holds. Your `Finding` rows are checked against the before picture in the
same way. **A store release is held** until what changed since the last version has passed, every screen has a current
picture, and no finding is open, on a picture or on the fix list. **An audit is not finished** until every pair has passed: a
picture made since the code last changed it, no plain layout fault, and newcomers who know what the screen is for.

What the screen is mainly for, and where a person would tap for everything else, is asked of readers who know what a
newcomer knows (`purpose.py` in the fleet plugin), against the screen's section in `docs/SCREENS.md`. Read that section as
the reviewer: is each row true, is each goal what that person would say, and is `From` the real way here? A quiet control
with a plain name or a standard symbol, in the platform's place for it, is not a finding. Neither is one that needs its own
next screen to explain it. A line of explanation added to a screen is one, unless it is a refusal, a warning, or a fact the
person cannot find by looking.

A no at level 2 or 3 holds the merge, when the change brought it. When the same no comes back twice, it becomes a measured test with an `EXPECTS:` line, so nobody has to notice it a third time.
