# Coding standards

Read this before reviewing a change, or before writing code in an area whose
rules you have not met yet. It is the entry point, not the archive: each rule
below names the file that owns it, and those files stay the source of truth.

Mechanical rules are checked by tooling — do not spend review attention on
them. What follows is the residue no check can cover: the conventions this
codebase chose, and the traps it paid for.

## Checked by tooling — skip in review

| Concern | Where it runs |
| --- | --- |
| Swift formatting, 4-space indent, 120 columns | `swift format lint --strict --recursive Packages App` (CI and `prek.toml`), configured by `.swift-format` |
| Warnings are errors in Domain, Import, Persistence | `scripts/check-coverage.sh <package>` (`-Xswiftc -warnings-as-errors`) |
| Coverage floors: Domain/Import ≥95%, Persistence ≥90% | same script, which also requires the SwiftData sources to be present |
| YAML, workflows, shell, secrets, prose | the global `prek` hooks (`zizmor`, `actionlint`, `codespell`) |

## Judgement calls — review these

- **Render tests assert drawn text only.** A test asserts `Text` the view draws
  itself — never a control's label (`ProgressView(_:)`'s caption is drawn by
  AppKit on macOS) and never a `.menu` `Picker`'s option labels. Assert the
  option *data* in a view-model test instead. Owner:
  `docs/testing/README.md` §"Control labels are not drawn text" and §"Render
  tests and `.menu` pickers".
- **Loading before display.** One `LoadState<Presentation>` per store-backed
  view model, rendered through `LoadStateView`; no per-screen `isLoading`
  booleans or optional-model gates. Owner: `Packages/GoodDiveUI/README.md`.
- **Nothing fails silently.** A store that cannot be opened reports
  `GoodDiveStoreSetup.unavailable` and the app shows the unavailable-logbook
  screen; there is no substitute store and no placeholder content standing in
  for data that failed to load. Owner: `SPEC.md` §Migrations, ADR-0019.
- **Tests carry their own clock and their own store.** Injected `Date`, no
  `sleep`, no network, no hardware; when a test needs a store shape an older
  build wrote, it opens a *copy* of a checked-in fixture rather than writing one
  with today's classes, because a store written at test time can never reproduce
  that shape — the false green that hid the empty-logbook bug. Owner:
  `docs/testing/README.md` §"Schema changes and logbook compatibility",
  ADR-0019.
- **Vocabulary comes from `GLOSSARY.md`.** If a concept you need is missing
  there, that is a signal to define it, not to invent a synonym. Owner:
  `docs/agents/domain.md`.
- **Duplication is a defect when two copies can disagree.** The Trip→Operator
  resolution was the standing example: one rule, three implementations, two
  styles. It now builds its map in one place, `EffectiveOperator.tripOperatorIDs(from:)`.
  Prefer one function both callers use over two that happen to match.

## Where the rest lives

- `README.md` — build, test and CI commands, coverage gates, golden snapshots.
- `docs/testing/README.md` — render-test and fixture conventions.
- `Packages/GoodDiveUI/README.md` — UI structure, loading rule, dialog forms.
- `docs/adr/` — the decisions, with their consequences; ADR-0019 and ADR-0011
  govern persistence and the archive.
- `docs/agents/` — issue tracker, triage labels, domain docs, live-store
  procedure, prior art.
- `SPEC.md` — the product behaviour of record; if code and SPEC disagree, that
  is a finding, not a style note.
