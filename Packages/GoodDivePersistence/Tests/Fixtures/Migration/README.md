# Legacy store fixtures

SwiftData stores written by builds that predate a model change, checked in so
the migration path is tested against a store it did not create. A store built
in-process by the current model classes always carries the current model
hashes, so it can never reproduce a real upgrade — that false green is what
shipped the empty-logbook bug (#112).

Tests copy a fixture into a temporary directory before opening it. Never open
one in place: opening a store rewrites its SQLite journal siblings.

## `LegacyV1Store.store`

A local (CloudKit-disabled) store written by the build at `main` before the
Teammate → Person rename (#104), so it stamps the v1 model hashes with a
`1.0.0` version identifier.

- **Provenance:** written from `main` at commit
  `b42458e2d82902d3a3304a3d0bc94508852bec5b` (pre-#104) through that build's
  own `SwiftDataGoodDiveStore.local(url:)`, driven by a throwaway
  `LegacyFixtureGenerator` test that is deliberately not in the repo: it only
  compiles against `main` before the rename, so keeping it here would mean
  keeping the retired schema alive forever.
- **SHA-256:** `f492c06f7a2ed7e81649d314a43360a79abe6155d8376df18bc5bddc638eb61f`.
  Diff it against a copied fixture before believing a migration change: a store
  edited by hand would test a shape no build ever wrote. Regenerating it means
  repeating the steps above on a fresh `main` worktree and updating this hash
  in the same commit, so the change is reviewable.
- **Shape:** a single `.store` file. The connection was closed, the WAL
  checkpointed (`PRAGMA wal_checkpoint(TRUNCATE)`) and the empty `-wal`/`-shm`
  siblings removed, so the fixture is one self-contained file.
- **Contents** (synthetic only; no personal data):
  - Dive site `Legacy Site`.
  - Teammate row `Legacy Person` (notes `Buddy`), which v2 must adopt as a
    Person with the same ID.
  - Labels `Training` and `Cave`.
  - Dive computer serial `LEGACY-0001` (name `Legacy Computer`, model
    `Peregrine TX`, firmware `105`).
  - Two dives, `Legacy Dive 1` and `Legacy Dive 2`, both at `Legacy Site`,
    linked to `Legacy Person` and labelled `Training` (dive 2 also `Cave`).
    `Legacy Dive 1` is `computerSource`-identified from the one source record.
  - One source record (fingerprint `0x4C454741`, 900 synthetic PNF bytes,
    three sample chunks, logversion 17) plus its three sample chunks.
  - Settings: team size 2, imperial Display unit.
