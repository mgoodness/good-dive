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
- **User-facing archives:** `~/Library/Containers/com.gooddive.GoodDive/Data/Documents/GoodDive-archive-*.zip`.

## The rule

Never point a build at the live store until the fixture tests are green. A
launch that opens it can migrate, checkpoint or rewrite it, and the failure mode
this repo already shipped once is silent: an in-memory substitute showing an
empty logbook while the real file sat unread.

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

Real migration evidence lives in
`Packages/GoodDivePersistence/Tests/Fixtures/Migration/`, with provenance and a
SHA-256 in its README. Generate a fixture from `main` (any pre-#104 commit) in a
scratch worktree, with synthetic data only, and update the hash in the same
commit. A store written by today's classes carries today's model hashes and can
never reproduce a real upgrade.
