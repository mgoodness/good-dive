# Testing and release gates

Good Dive ships deterministic, offline tests in CI; nothing in the automated
suite uses the network, iCloud, Bluetooth hardware, or real clocks.

## Automated gates (CI)

The required `swift test` check runs the jobs in `.github/workflows/ci.yml`:

- **`changes`** — decides whether the change can affect the Swift build. A PR
touching only docs, `README.md`, `CHANGELOG.md`, `SPEC.md`, `AGENTS.md`,
`GLOSSARY.md`, `CODING_STANDARDS.md` or `.github/rulesets/` skips the two
runners below; anything else, any `push` to `main` and any `workflow_dispatch`
runs them. The allowlist is the docs set, so an unexpected path defaults to
needing CI.
- **Linux Swift container (`swift:6.4.4`)** — `GoodDiveDomain`,
  `GoodDiveImport`, and the pure `GoodDivePersistence` reconcile pass /
  in-memory `GoodDiveStore` contract.
- **macOS runner** — every package, including `GoodDivePersistence` with
  SwiftData and `GoodDiveUI`, plus the app builds for macOS and the iOS
  Simulator.
- **`pr-title`** — the PR title must read as a Conventional Commit, because it
  becomes the commit on `main` and the changelog line; a push to `main` skips it.
- **`version agreement`** — `version.txt` and `MARKETING_VERSION` must equal the
  last released version.
- **`release-scripts`** — the shell the release workflow runs, tested without
  waiting for a tag: `scripts/release-scripts.tests.sh` (the notes annotation and
  `release-artifact.sh`'s refusals).

A dispatch-only **`persistence-crash-loop`** job also lives in `ci.yml` and is
not part of the required check (see §Crash diagnostics below).

Those release gates are [`docs/agents/releases.md`](../agents/releases.md)'s to
describe; this list only says they are part of the required check.

All actions are pinned to full commit SHAs and the test gates keep
warnings-as-errors on domain/import/persistence via
`scripts/check-coverage.sh`, which passes `-Xswiftc -warnings-as-errors` to
`swift test`. The package manifests intentionally do not use
`.treatAllWarnings(as: .error)`: Xcode's app-target build adds
`-suppress-warnings` to local package dependency targets, and Swift rejects
the conflicting options. Keeping the enforcement on the test command keeps
the Xcode app builds working while CI and local coverage runs still fail on
any package warning.

### Coverage gates

`scripts/check-coverage.sh <Package>` runs
`swift test --enable-code-coverage -Xswiftc -warnings-as-errors` once, locates
the newest `.build/**/codecov/<Package>.json` (Python 3 is required; the Linux
CI job installs `python3`), and enforces the SPEC §7 thresholds through
`scripts/coverage_gate.py`:

- `GoodDiveDomain`: **≥ 95 % lines** overall, gas/planning **≥ 95 %**,
  weighting **≥ 95 %**, archive + reconcile **≥ 95 %**.
- `GoodDiveImport`: **≥ 95 % lines**.
- `GoodDivePersistence`: **≥ 90 % lines** (on macOS this includes all
  SwiftData sources; on Linux the pure package subset is checked).

The gate script fails if it matches too few files or a required source file is
missing, so a changed coverage-report layout cannot silently pass. Run it
locally with:

```sh
bash scripts/check-coverage.sh GoodDiveDomain
bash scripts/check-coverage.sh GoodDiveImport
bash scripts/check-coverage.sh GoodDivePersistence
```

The import suite's test execution is currently well under the ~5 s budget
(build time excluded); the golden 61-dive decode and pipeline checks are in
memory and fixture-driven.

### Crash diagnostics and the Persistence crash loop

A test helper killed by a signal prints no summary line, so a failed step names
no test. Two paths cover that (#130):

- **A failed macOS job uploads what names the crash.** `scripts/check-coverage.sh`
  tee's its test output when `GOODDIVE_TEST_LOG` is set, and a `if: failure()` step
  in the macOS job runs `scripts/collect-test-diagnostics.sh`, which copies the
  last three hours of crash reports (`.ips`/`.crash`/`.spin`/`.hang` from
  `~/Library/Logs/DiagnosticReports` and `/Library/Logs/DiagnosticReports`, after
  waiting briefly for ReportCrash to write it) and every retained test output
  into an artifact named `diagnostics-swift-test-macos-<sha>-attempt-<n>`.
  Its `summary.txt` lists the tests each run had started; the backtrace in the
  `.ips` says where it died.
- **`persistence-crash-loop` repeats the Persistence target in one job** and
  fails on the first crash, so one occurrence becomes a rate instead of ten
  queued full runs. Dispatch with
  `gh-personal workflow run ci.yml --ref <branch> -f loop_runs=20`; the default
  N is **10**, `loop_runs=0` skips the job, and one run is a few seconds once
  the package is built, so a default dispatch finishes in about two minutes.
  Locally the same loop is `scripts/persistence-loop.sh --runs 20`.

The loop runs the identical command the gate runs — coverage instrumentation
included — and is not part of the required `swift test` check: the gate runs the
suite once, and the loop answers "how often", not "does it pass". Neither skips
nor retries a test to reach green.

### Golden snapshots

See [golden-snapshots.md](golden-snapshots.md). Snapshots are only updated
through `GOODDIVE_UPDATE_SNAPSHOTS=1` / `GOODDIVE_UPDATE_TRANSCRIPT=1` with a
reviewed diff, locally or via the manual **Golden snapshots** GitHub Actions
workflow, which opens a pull request for the regenerated fixtures.

## Render tests and `.menu` pickers

`GoodDiveUI`'s macOS render tests draw a SwiftUI view with `ImageRenderer` and
read the text back out of the PDF. A `.menu` `Picker` is only partly visible to
that, and which part depends on the OS:

- **The picker's title is drawn; its selected value and menu content are not
  reliable.** `ImageRenderer` draws the label passed to `Picker(_:selection:)`,
  but the selected value and the options are laid out by the AppKit-backed menu
  control, which the macOS 26 image behind `macos-latest` omits headlessly and
  macOS 27 draws. A render test therefore never asserts an option label, a
  selected value, or their absence; it asserts the drawn body `Text` around the
  picker and the picker's own title. `GasPlanScreenRenderTests` is the example
  for a picker whose title is hidden: it asserts the selected label on the view
  model that feeds the picker.
- **Its accessibility identifier is unreadable at runtime.** SwiftUI builds no
  accessibility tree without an accessibility client, so a headless
  `NSHostingView` exposes no children and `.accessibilityIdentifier` cannot be
  read at test time. A render test pins the identifier in the view source with
  `GoodDiveUISource.picker(_:in:declares:)` in `Tests/DiveUITestSupport.swift`,
  which finds the `Picker` inside the named view function or computed property
  — `tripPicker` in `DiveLogContentView.swift`, for example — and checks the
  modifier on it. A picker built by the shared `FilterMenuPicker` passes the
  identifier as an argument, so the scan also accepts `identifier: "…"`
  within the declaration.

Which options a menu lists is data, so `DiveLogViewModelTests` covers the
people, Trip and Operator lists and `OperatorFormTests.offersEveryType` covers
every Operator type. The menu's own reset copy (`All trips`, `Choose a trip`)
is a `Text` literal with no other source of truth, so nothing asserts it. Keep
`renderedPDFText`'s retry loop: it tolerates an empty first frame from
`ProgressView`.

## Control labels are not drawn text

A render test asserts only text the view draws itself. A label handed to a
control is not that text: on macOS `ProgressView(_:)`'s label is drawn by the
AppKit-backed spinner, so whether `ImageRenderer` picks it up depends on the OS
version and on what other renders are in flight. That made every load-state
assertion intermittently red on the macOS 26 runner until `LoadingView` drew its
caption as a plain `Text` beside the spinner (#115, #117).

So when a test needs a control's copy, either draw that copy as `Text` in the
view, or assert it on the value that feeds the control — never on the label the
control was handed. The rule lives here because the next person to add a loading
state, a spinner or a labelled control will otherwise re-derive it from a flaky
run.

## Schema changes and logbook compatibility

The SwiftData model is not frozen yet. CloudKit is still to be enabled (#91),
and enabling it is what pins the schema to additive-only changes, so until then
a schema change — additive or a rename — may land (ADR-0008, ADR-0011).

A rename cannot use a staged `SchemaMigrationPlan` here: the old schema was
never frozen, so a store a shipped build wrote carries per-entity model hashes
that match no declared version and the staged manager refuses it. That gap was
bridged once by a one-time rebuild on launch, for the Teammate → Person rename:
the logbook was rebuilt through the export archive into a clean store, and that
rebaseline is retired (#112, #119) along with its pre-rename fixture. The store
now opens with the current schema alone, and a file it would only *appear* to
open — no entity this build declares, or metadata that cannot be read — shows
the unavailable-logbook screen rather than being silently replaced by an empty
logbook (`StoreIdentity`, `StoreFactoryTests`).

Any store shape a build has shipped and later breaks needs a **checked-in
fixture** under `Packages/GoodDivePersistence/Tests/Fixtures/`, with provenance
in its README, plus `resources: [.copy("Fixtures")]` in the test target so
`Bundle.module` can load it. A store written at test time by the current model
classes always carries the current hashes, so it can never test an upgrade —
that false green hid the empty-logbook bug the last fixture once caught.

## QA pass record

See [qa-pass.md](qa-pass.md) for the issue #45 full-spec QA checklist, golden
and notecard verification evidence, fixture coverage, and decisions/follow-ups.

## Manual checklists (never in CI)

- [cloudkit-manual.md](cloudkit-manual.md) — CloudKit schema deployment,
  two-device convergence, concurrent edits, offline/signed-out behaviour, and
  archive restore on a fresh install. Run before releases.
- [peregrine-tx-manual.md](peregrine-tx-manual.md) — local-only smoke test
  against a physical Shearwater Peregrine TX (scan, connect, manifest,
  download, diagnostics). Run before releases only; never commit raw traces or
  device serials.
