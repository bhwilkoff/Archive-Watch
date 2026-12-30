# What a test is for

The owner, December 22, 2026: "Each test should be looking for something specific rather than just making sure the code exists or doesn't throw an error." And: "If this test failed, what would we do differently? Also, what is this test actually measuring?"

The audit that day broke code on purpose in seven apps. Tests noticed 75 percent of the breaks in rules, 14 percent of the breaks in screens, and 2 percent of the changed sentences. One test passed with its feature broken, and failed when a variable was renamed.

**A test counts when it has been seen to fail for the right reason.**

## The card

Every new test carries three lines in the comment above it. A test that was here before the standard may be moved or edited without them, as long as the edit does not leave it unable to fail.

```js
// MEASURES (feature): Share still works where the browser has no share sheet: the link is copied
// IF RED (2): hold the merge; Share would do nothing on most computers
// SEEN RED: js/api.js: `await navigator.clipboard.writeText(url)` -> `await null`
test('Share copies the link when there is no share sheet', ...
```

- **MEASURES** says what a person would see, hear, lose, or be told, and which kind it is: `feature`, `function` (a rule underneath), `design`, or `copy`.
- **IF RED** says what we would do, and how much it matters.
- **SEEN RED** is the break: a product file, the text in it now, and the text that breaks it.
- **EXPECTS**, for design and copy, names the document and quotes the words the test holds the app to.

| Level | If it fails, we... | Examples |
|---|---|---|
| **3** | stop the release | the app does not open; a recording, an account, or money is lost; private or unlicensed content shows |
| **2** | fix it before merging | a feature, a layout, or a sentence a person would notice is wrong |
| **1** | fix it when we next touch that code | an internal rule, an edge case |
| **0** | do nothing | delete the test |

## The rules

1. **Test the result where a person meets it.** Use the drawn page or the real device for design, copy, and journeys, and plain code tests for rules.
2. **No test only checks that something exists, has a type, or does not crash.** A crash that really happened is the exception: check what the person sees instead of the crash.
3. **No test reads source code to prove behavior.** A rule about the source itself, such as no secrets, is allowed with a `SOURCE RULE:` line that says why.
4. **Design and copy are held to what is written down, never to a saved picture or a pinned sentence.** The apps keep improving, so a better screen must not turn a test red. If no document says it, write the rule first.
5. **A picture is a tool, not a test.** Measure what was drawn.
6. **A skipped test is not a pass, and a test no workflow runs does not count.**
7. **A failing check blocks merging.** Fix the app, or fix the test, the same day.
8. **Delete a test that cannot fail or that nobody would act on,** with one line of reason in the commit. A test that has never failed is not useless for that: break the feature and see.

## The proof

```bash
python3 tools/testproof.py prove js/api.test.js "Share copies the link when there is no share sheet"
python3 tools/testproof.py check     # the cards of every test changed since the last commit
python3 tools/testproof.py audit     # every test in the repository that looks unable to fail
```

`prove` copies the repository to a scratch folder, sees the test pass, makes the break, and requires one of the test's own assertions to fail. A break that throws, or that stops the code from loading, proves nothing, and it says so. The checkout is never edited. Tests in JavaScript, Python, Swift, Kotlin, and C# work the same way; a `RUN:` line on the card names the command when the usual one is wrong. A test that cannot run on your computer, such as one that needs a browser you have not installed, exits with 75. `prove` then names it and leaves it to CI.

`check` runs in the Git pre-commit hook, in the fleet plugin's commit guard, and in CI. CI also runs `prove` on every new test, and on every test whose SEEN RED file changed. If the quoted line itself changed, that is a warning, not a failure. The shared workflow proves JavaScript and Python; it names the Swift, Kotlin, and C# tests it could not prove, and an app proves those in its own build job.

**Never push a commit that is meant to fail.** Prove a test red on your own machine, and if only CI can run it, say it was
not seen red. Before any push, run `python3 tools/preflight.py`; both are in `docs/BEFORE-YOU-PUSH.md`.

## Design and copy

What can be measured is a test: nothing runs off a phone, controls fit a thumb, no word the writing guide refuses. `tools/test_web_screen.py` is the example to copy.

What takes judgment goes to a second reader, never the author: the `test-judge` agent, with `docs/DESIGN-COPY-REVIEW.md`. It also breaks the change once in a way the author did not.

## What a report says

A loop or a pull request reports in this order: what a person can now see or do; what was seen working, and where; which level 2 and 3 tests were added, by kind; what is still red. Never the number of tests.

## What the tools cannot see

`check` and `audit` read text. They miss a weak check that looks strong, and they can name a good test by mistake, so read a test before deleting it. One break proves a test can fail, not that it catches every break. The commit guard cannot see a file the same command is about to write; CI does.
