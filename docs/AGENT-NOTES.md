# Agent notes: the rules that are Archive Watch's own

Moved word for word from `AGENTS.md` on December 22, 2026, when it was cut to
the facts every session needs. These rules bind exactly as if they were still
there. The method every app shares is `docs/AGENT-RULES.md`.

## Which skill, for this app

| When | Skill |
|---|---|
| Starting any feature change | `feature-shipping-discipline` |
| Proposing UI / IA work | `binding-design-doc-discipline` |
| Designing any view (tvOS or web) | `mobile-first-density-design` + `native-platform-first` |
| Adding a list / grid / sheet / shelf | `universal-feature-states` |
| Logging an architecture decision | `architectural-decision-log` |
| Any UI change on any platform | its binding design doc FIRST (list under "Binding design docs" below), then the platform skill: `tvos-platform-patterns`, `ios-production-gotchas`, `macos-platform-patterns`, `android-production-gotchas` / `androidtv-compose-focus`, `roku-brightscript-app`, `smarttv-web-app` / `web-platform-patterns` |
| Any tvOS focus / animation bug | `docs/tvos-playbook.md` first; then the relevant `all-ios-skills:*` |
| Shipping any user-facing feature | `cross-platform-parity-discipline` — update `PARITY.md` in the same change set |
| Any macOS app work (shell / player / hero / browse) | consult `docs/macOS-DESIGN.md` (Part B) first; then `macos-native-app-shell` |
| macOS Creation Studio (editor / engine) work | consult `docs/macOS-DESIGN.md` (Part A) first; then `macos-creation-studio-engine` |
| Submitting any Apple App Store build | DEFAULT = the cloud workflow `gh workflow run appstore-build.yml` (the dev Mac's beta OS can't ship locally); see `apple-app-store-cli-submission` + `docs/mac-app-store-submission.md` |
| User pushback after 3+ iterations of "still broken" | `3d-feature-debug-loop` |

iOS framework depth lives under `all-ios-skills:<name>` — most still
apply to tvOS (`swiftui-patterns`, `swiftui-navigation`, `swiftdata`,
`ios-networking`, `swiftui-liquid-glass`, `app-intents`,
`app-store-review`, `codable-patterns`, etc.). Design skills live
under `KUI:<name>`. The enabled plugins' skills list is the source of truth —
don't enumerate skills in this file beyond the triggers above.

### Archive Watch-specific guardrails (tvOS)

These came from real iteration on this project and are not in any
global skill. The fuller catalog of tvOS patterns is in
`docs/tvos-playbook.md` — read it before iterating on focus,
sidebar, navigation, or animation bugs.

- **Never `buttonStyle(.plain)` on tvOS** — destroys focusability.
  Use `.borderless` or a custom `ButtonStyle`.
- **SourceKit phantom errors are stale index, not real.** Cross-file
  "Cannot find … in scope" warnings on tvOS often disappear after a
  clean build. Trust `xcodebuild`, not the editor squiggles.
- **`@Query` macro can cascade unrelated "Cannot find X in scope"
  errors** across views in the same file. If you see a cascade of
  resolution errors after touching a view that uses `@Query`, the
  macro is the cause — move data fetching out of that view (see
  commit `e62601c`).
- **Reset a tab's `NavigationPath` when the user leaves it via the
  sidebar** — otherwise tab state pollutes the next visit (commit
  `a8188fe`).
- **Initial-focus views (`HeroCarousel`, first-tab landings) must
  imperatively claim focus on appear** — relying on default focus
  alone is unreliable on tvOS (commit `1f789b1`).
- **Consolidate Home-only components inside `HomeView.swift`**
  when SourceKit cannot resolve them cleanly across split files
  (commit `f7fe380`).

## Binding design docs

Quote the rule before proposing any new view / sheet / overlay / shelf;
if no rule fits, add the rule first (`binding-design-doc-discipline`).

`docs/tvOS-DESIGN.md` · `docs/iOS-DESIGN.md` · `docs/IPAD-DESIGN.md` ·
`docs/macOS-DESIGN.md` (Part A Creation Studio, Part B app shell) ·
`docs/ANDROID-DESIGN.md` · `docs/TV-DESIGN.md` (Android TV + web-TV) ·
`docs/ROKU-DESIGN.md` · `docs/WEB-DESIGN.md` · `docs/PULSE.md` +
`docs/PULSE-ANALYTICS.md` · `docs/CAPTIONS.md` · `docs/SHAREPLAY.md` ·
`docs/PLAYLIST-SHARING.md`. tvOS focus/animation lore that predates the
design doc: `docs/tvos-playbook.md`.

## Shared design system

**Brand chrome** (used in both dashboard + tvOS):

```css
:root {
  --color-primary:    #FF5C35;  /* marquee orange (Feature Film + CTA) */
  --color-accent:     #0047FF;  /* fills; links on a dark canvas use --color-link (WEB-DESIGN 6.1) */
  --color-bg:         #FFFFFF;
  --color-text:       #0A0A0A;
  --color-border:     #E0E0E0;
}
```

**Per-category semantic accents** (content meaning only, see
DECISIONS 013): Feature Film `#FF5C35`, Classic TV `#2D5BFF`,
Silent Era `#C9A66B`, Animation `#FF4D8D`, Newsreel `#8A8F98`,
Documentary `#3FA796`, Ephemeral `#7C5BBA`, Short Film `#E8A317`.

The split is binding — never use a brand color for content meaning,
never use a semantic color for chrome.

**Typography hierarchy**: three weights × two sizes = six levels.
Refuse a seventh; refactor instead. See `mobile-first-density-design`
for the discipline.

**Density rule**: density comes from removing chrome, not adding
decoration. On tvOS the analogue is *focus does the work* — the
focused card is the chrome; surrounding cards should be quiet.

## Standing instructions

- **Read the relevant skill before re-deriving a pattern.** The
  plugin skills exist because the patterns came from real iteration.
- **Commit messages quote the user's request verbatim** when
  applicable. See `feature-shipping-discipline`.
- **DECISIONS.md leads with WHY, not WHAT** for entries 016+;
  entries 001–015 use the older Decision / Rationale / Alternatives /
  Trade-offs format and remain as-is — append-only is the rule.
- **Don't add features beyond what's requested.** Fix only the bug.
- **Don't refactor surrounding code.** Scoped diffs.
- **Default to writing no comments.** Only add one when the WHY is
  non-obvious — a hidden constraint, a subtle invariant, a workaround
  for a specific bug.
- **Only essential information on screen.** Owner, 2026-09-22: *"You and I are
  having a conversation, but not everything I say or what you discover needs to
  be listed in the interface. Only essential information should be displayed,
  anything additional just reads as noise."* A caption earns its place only if
  it is a REFUSAL (why a control is disabled), a WARNING the host would not
  otherwise know, or a fact they cannot discover by looking. Cut anything that
  explains a control's own behavior, restates what just happened, or justifies
  a design decision — that reasoning belongs in the design doc and the code
  comments, which is where it is read on purpose.
- **No AI-written lists or copy in the product.** Owner, 2026-09-26: *"I don't
  want AI making lists and writing copy. Any time we can use metadata or user
  copy/categorization from archive.org."* Lists, notes, blurbs and shelf
  membership come from data: archive.org metadata (subjects, collections,
  descriptions), uploaders' and reviewers' own words, archive.org users' lists
  and favorites, TMDb/Wikidata facts, or rules over those fields (genre ×
  decade). A human editor may write; a model may not.
- **Side doors stay out of the way.** Owner, 2026-09-26: finding and playing
  films is the core; feeds for other apps (IPTV playlists/guides) and assistant
  access (MCP) must not distract from it — documented on the website, never a
  button, row or menu item in the apps' main surfaces.
- **US English everywhere we write prose.** Owner, 2026-09-22, on finding
  "programme" on a label. This binds hardest on **anything a person reads on
  a screen** — labels, warnings, rights sentences, the privacy policy — and
  applies to comments, design docs and commit messages too, because the owner
  reads those. `program`, `color`, `behavior`, `license` (noun and verb),
  `canceled`, `normalize`, `catalog`, `centered`.
  **Two deliberate exceptions**: strings that MATCH SOMEBODY ELSE'S DATA stay
  as that data spells them — the Party-Play keyword lists contain both `color`
  and `colour` because archive.org's own metadata does, and dropping one would
  narrow the search; and framework identifiers (`labelLarge`, `LabelList`) are
  names, not words. `tools/test_us_english.py` checks user-facing strings on
  every platform and carries the exception list.
- **No emojis in code or commits** unless explicitly requested.
