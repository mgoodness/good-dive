# Golden snapshot update workflow

Golden fixture updates are never made by hand and never happen implicitly:
tests run read-only in CI, and updates always produce a reviewed diff.

## Planning tables (`Packages/GoodDiveDomain/Tests/Fixtures/tables/`)

One JSON snapshot per cylinder preset per unit system, produced by
`PlanningTableGenerator`. In CI `PlanningTableTests` decodes every committed
snapshot and fails on any byte-level semantic change.

To regenerate after an intentional planning-table change:

```sh
GOODDIVE_UPDATE_SNAPSHOTS=1 swift test --package-path Packages/GoodDiveDomain --filter PlanningTableTests
git diff -- Packages/GoodDiveDomain/Tests/Fixtures/tables
```

Review every changed row against the worked examples and SPEC §5.3, run
`swift test --package-path Packages/GoodDiveDomain`, and commit the snapshot
diff together with the code change.

## BLE transcript (`Packages/GoodDiveImport/Tests/Fixtures/import/transcripts/`)

`manifest-two-dives.json` is generated deterministically from the two
anonymised observed dives `dive-21.pnf` and `dive-22.pnf`; a sidecar
`manifest-two-dives.sha256` pins its SHA-256. To regenerate after an
intentional protocol-encoder change:

```sh
GOODDIVE_UPDATE_TRANSCRIPT=1 swift test --package-path Packages/GoodDiveImport --filter transcriptFixtureMatchesGenerator
git diff -- Packages/GoodDiveImport/Tests/Fixtures/import/transcripts
```

The command rewrites `manifest-two-dives.json` and
`manifest-two-dives.sha256` together. Review the wire-level diff, then run
`swift test --package-path Packages/GoodDiveImport`.

## GitHub Actions update path

Actions → **Golden snapshots** → Run workflow (`workflow_dispatch`) choose
`all`, `planning-tables`, or `transcript`. The job runs the same update
commands, verifies the resulting fixtures pass without update flags, writes the
diff to the step summary, and opens a pull request
(`chore/golden-snapshots-<run id>`) for review. Nothing is merged
automatically.

## GUE and weighting fixtures

`Packages/GoodDiveDomain/Tests/Fixtures/gue/manifest.json` and
`Packages/GoodDiveDomain/Tests/Fixtures/weighting/*.json` are authored
data, not generated snapshots. Every entry must keep its primary `source`
citation and allowed `basis` (`gue-stated | good-dive-convention` for GUE;
`manufacturer | physics | good-dive-convention` for weighting); the fixture
tests enforce this and recompute expected values from the pure functions.
