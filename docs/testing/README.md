# Testing and release gates

Good Dive ships deterministic, offline tests in CI; nothing in the automated
suite uses the network, iCloud, Bluetooth hardware, or real clocks.

## Automated gates (CI)

The required `swift test` check runs two jobs (`.github/workflows/ci.yml`):

- **Linux Swift container (`swift:6.4.4`)** — `GoodDiveDomain`,
  `GoodDiveImport`, and the pure `GoodDivePersistence` reconcile pass /
  in-memory `GoodDiveStore` contract.
- **macOS runner** — every package, including `GoodDivePersistence` with
  SwiftData and `GoodDiveUI`, plus the app builds for macOS and the iOS
  Simulator.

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

### Golden snapshots

See [golden-snapshots.md](golden-snapshots.md). Snapshots are only updated
through `GOODDIVE_UPDATE_SNAPSHOTS=1` / `GOODDIVE_UPDATE_TRANSCRIPT=1` with a
reviewed diff, locally or via the manual **Golden snapshots** GitHub Actions
workflow, which opens a pull request for the regenerated fixtures.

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
