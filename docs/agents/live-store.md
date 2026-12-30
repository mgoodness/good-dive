# The live store

The developer's real logbook is the highest-consequence file this repo touches.
This page exists so that no agent has to rediscover it from a chat log.

## Where it is

- **Source of truth (sandboxed build):**
  `~/Library/Containers/com.gooddive.GoodDive/Data/Library/Application Support/GoodDive/`
  — `GoodDive.store` plus its `-wal`/`-shm` siblings.
- **Not the source of truth:** `~/Library/Application Support/GoodDive/` is a
  stale copy written by an earlier ad-hoc (unsigned) build. It held 34 dives,
  0 people and 0 labels at last check, and opening *it* proves nothing about
  the sandboxed store.
- **Pre-change forensic copy:** `~/gooddive-forensics-20261229-075635/{sandboxed,unsandboxed}/`,
  taken before the rebaseline work began. Copy from it rather than from the
  live store when you need a pre-migration shape.
- **The rebaseline backup:** `GoodDive-pre-rebaseline-<stamp>.store` beside the
  store. The maintainer's copy carries a `README-backup.md` with the same warning
  as below; a backup kept anywhere else needs that note put with it.
- **User-facing archives:** `~/Library/Containers/com.gooddive.GoodDive/Data/Documents/GoodDive-archive-*.zip`.

## The rule

Never point a build at the live store until the persistence suites are green
(`bash scripts/check-coverage.sh GoodDivePersistence`). A launch that opens it
can migrate, checkpoint or rewrite it, and the failure mode this repo already
shipped once is silent: an in-memory substitute showing an empty logbook while
the real file sat unread.

## The repro, over a copy

1. Copy `GoodDive.store` **with** its `-wal` and `-shm` siblings to a temp dir.
   Missing siblings are how a copy opens as a truncated store.
2. Drive the factory over the copy from a throwaway Swift Testing file under
   `Packages/GoodDivePersistence/Tests/`:
   `swift test --package-path Packages/GoodDivePersistence --filter <name>`.
3. Print the dive, person and label counts, compare against the numbers above,
   then delete the throwaway file.

Red looks like `backend=InMemoryGoodDiveStore, dives=0`; that is the bug, not a
copy problem.

## Fixtures

A store shape a build has shipped gets a checked-in fixture under
`Packages/GoodDivePersistence/Tests/Fixtures/`, with provenance and a SHA-256 in
its README, and tests copy it to a temp directory before opening it. Generate it
from the build that wrote that shape in a scratch worktree, with synthetic data
only, and update the hash in the same commit. The test target declares
`resources: [.copy("Fixtures")]` so `Bundle.module` can find it; the manifest
dropped that entry with the last fixture, so add it back in the same commit as
the new one. A store written by today's classes carries today's model hashes and
can never reproduce a real upgrade. None is checked in today: the only one this
repo kept existed for the Teammate → Person rebaseline, and it was deleted with
that code (#119).

## The pre-rebaseline backup is not a restore path

The one launch that rebuilt a pre-rename logbook left
`GoodDive-pre-rebaseline-<stamp>.store` (with its `-wal`/`-shm` siblings) beside
the store in the container's `Application Support/GoodDive/`. **This build
cannot read it faithfully**: its people are `TeammateEntity` rows, no current
schema declares that entity, so opening it drops them and shows a logbook
missing every person — the same silent substitution this page warns about.
Restoring one needs a build from #112's generation, not this one. Keep it as
evidence of what the store held, never as the thing to restore from.
