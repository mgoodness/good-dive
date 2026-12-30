# Good Dive

A personal native app for macOS, iOS and iPadOS (including iPad mini) for GUE-style recreational and Fundamentals diving with the **Shearwater Peregrine TX**: direct Bluetooth LE dive import, a full dive logbook, GUE SCR and gas planning, empirical weight recommendations, and printable wetnotes gas-plan cards.

The complete v1 behaviour is specified in [`SPEC.md`](SPEC.md); vocabulary is defined in [`GLOSSARY.md`](GLOSSARY.md), and architectural decisions live in [`docs/adr/`](docs/adr/).

## Status

The **v1 specification is implemented** on `main` (all build tickets resolved; see [`docs/testing/qa-pass.md`](docs/testing/qa-pass.md) for the QA record), and the first release is **`v0.1.0`**: v1 is a promotion once the on-device gates pass, and part of the spec ships with its UI hidden — weight checks and their recommendations, equipment configurations ([#69](https://github.com/mgoodness/good-dive/issues/69)), and CloudKit sync itself ([#91](https://github.com/mgoodness/good-dive/issues/91)). [`SPEC.md`](SPEC.md) marks each **Post-v1 (UI hidden)**, and per-dive weight is recorded as **weight carried**.

Everything else still open is either on the [**`post-v1`** label](https://github.com/mgoodness/good-dive/labels/post-v1) — parent and side trips, UDDF import/export, firmware guidance — or scope added after the baseline and not built yet (#26 GPS tracking, #53 dive-site conditions import, #60 multi-edit, #64 profile highlights, #101 course metadata), which enters [`SPEC.md`](SPEC.md) as it lands.

It is a personal, sideloaded app — not an App Store product — so the on-device gates (CloudKit production schema and a physical Peregrine TX smoke test) remain manual.

## What it does

- **Direct BLE import** from the Peregrine TX, foreground and user-initiated: pure-Swift SLIP/V1 protocol client, LRE + XOR decompression, and a 32-byte PNF record decoder. Manifest-driven incremental download, per-dive atomic commits, idempotent retry, imported/refreshed/skipped summary, local diagnostics (no personal data), and explicit Bluetooth permission states.
- **Dive log & detail** — reusable dive sites, people (teammates, plus a **Dive leader** or **Instructor** and your own role), operators and trips; notes, conditions, entry, labels, the computer's water type with an override, and the **weight carried**; profile with reasoned pressure gaps; derived in-water window values (duration, average depth, temperature, tank start/end pressure, SCR), device duration shown when it differs, and surface intervals; a dive-computer registry, and filters by site, person, role, trip, operator, computer and date with multi-select Add to Trip. Manual dive split at surface intervals and manual merge of 2+ dives, with unmerge/unsplit while logbook edits permit.
- **GUE gas planning** — SCR and planning SCR (default, recent-dive 75th-percentile aggregate, or override); CAT Minimum Gas with GUE's per-unit-system constants (never converted between systems); All/Half/Thirds gas rules, minimum fill, team gas matching, cylinder/gas-mix presets (including Triox 30/30 and 21/35), the 2021 standard-gas reference, and per-cylinder-set planning tables.
- **Weight carried** — the total actually dived, in canonical units, with optional ditchable / backplate / trim-pocket buckets that must sum to it, and a note; the imported water type shows beside it and can be overridden. Weight recommendations — anchor checks, sourced deltas and the offline pre-dive lookup — are built and tested but hidden in `0.1.0`.
- **Wetnotes print** — Avery 5388 3×5" notecard printing (3 cards per US Letter portrait sheet at 100% scale), one cylinder-set table per card, no footer, grouped turn-pressure headers.
- **Storage & sync** — canonical SI fixed-point units, a local-first SwiftData store behind a `GoodDiveStore` seam (optional relationships, no unique constraints, additive schema), deterministic identities from computer serial + PNF fingerprint, a deterministic reconcile pass, and a versioned full-fidelity zip export/restore archive with byte-exact PNF files. CloudKit sync is wired to the same seam but **not enabled in `0.1.0`** ([#91](https://github.com/mgoodness/good-dive/issues/91)); until it is, schema changes stay free — additive or renaming — and enabling it freezes the model to additive-only. A logbook this build can open — including one written by an older build that only lacked additive models — opens straight into the current schema; a file it would only appear to open (another app's store, or one whose contents cannot be read) shows an unavailable-logbook screen instead of a substitute store.

**Out of scope for v1**: other dive computers, decompression/CNS/OTU planning, dive-site maps/photos/social features, non-GUE gas rules, saved gas plans, UDDF import and export, parent and side trips, weight checks and their recommendations (per-dive *weight carried* is in), firmware flashing, CloudKit sync until the on-device gates pass, and a public App Store release.

## Requirements

- **macOS 15+** / **iOS & iPadOS 18+** (Swift 6 with strict concurrency; deployment targets are declared in `App/GoodDive.xcodeproj` and the package manifests)
- **Xcode** (verified on Xcode 27.x) and a Swift 6.2+ toolchain
- For the coverage gates: **Python 3** (CI's Linux Swift container installs it)
- A **Shearwater Peregrine TX** for real imports; everything else works offline with no hardware

Local builds need no Apple Developer Program membership: the default entitlements carry only sandbox + Bluetooth, so a free Personal Team or "Sign to Run Locally" (ad-hoc) works out of the box. CloudKit sync is opt-in and needs a paid Apple Developer Program team, the separate `App/GoodDive-CloudKit.entitlements` file (see [Building and running](#building-and-running)), and a deployed production schema; the app remains fully functional offline or signed out of iCloud, with a subtle sync-status chip. Any build whose running process lacks the CloudKit entitlement (unsigned, ad-hoc, "Sign to Run Locally", free Personal Team, or tests) automatically uses the local on-disk SwiftData store and shows the local-only chip without touching CloudKit; local and CloudKit configurations share the same store URL, so data logged local-only is picked up by a later signed build.

## Repository layout

```
App/                     Xcode app project (macOS, iOS, iPadOS) + CoreBluetooth transport + sync wiring
Packages/
  GoodDiveDomain/        pure Swift: units, entities, identities, GUE gas planning, weighting,
                         metadata, dive editing (split/merge, in-water window), archive, store protocol
  GoodDiveImport/        pure Swift: PNF decoder, LRE/XOR, manifest parser, BLE V1 client + session,
                         import pipeline, diagnostics, fixtures (observed + synthetic + transcripts)
  GoodDivePersistence/   SwiftData models, CloudKit-compatible schema, store identity guard,
                         reconcile, SwiftDataGoodDiveStore
  GoodDiveUI/            shared SwiftUI app shell (Variant A navigation), screens and view models
docs/
  adr/                   architecture decision records 0001–0020
  testing/               CI gates, golden-snapshot workflow, manual CloudKit / Peregrine TX checklists
  agents/                issue-tracker, triage-label and domain conventions
scripts/                 check-coverage.sh + coverage_gate.py (coverage thresholds),
                         release-artifact.sh + release-notes.sh (the macOS release artifact)
SPEC.md, GLOSSARY.md     product/architecture specification and ubiquitous language
```

The packages are pure-Swift libraries with no SwiftUI/SwiftData/CoreBluetooth dependency where the spec requires them to run under `swift test` on Linux; `GoodDivePersistence` owns SwiftData; `GoodDiveUI` holds the shared SwiftUI views; the thin `App` target wires platform permissions, CoreBluetooth and CloudKit.

## Building and running

Open `App/GoodDive.xcodeproj`, select the `GoodDive` scheme, and pick the `My Mac`, an iOS Simulator, or an iPad simulator destination.

Command-line equivalents:

```sh
# App builds (no signing)
xcodebuild -project App/GoodDive.xcodeproj -scheme GoodDive \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build

xcodebuild -project App/GoodDive.xcodeproj -scheme GoodDive \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Bluetooth requires `NSBluetoothAlwaysUsageDescription` (iOS/iPadOS and macOS). macOS sandboxed builds use `App/GoodDive/GoodDive.entitlements` by default, which carries only `com.apple.security.app-sandbox` and `com.apple.security.device.bluetooth` — no iCloud keys. Local builds therefore run with a free Personal Team or "Sign to Run Locally" (ad-hoc) without a paid team, provisioning profile, or signing complaints.

CloudKit sync is an explicit opt-in for paid Apple Developer Program teams. Switch the app target's `CODE_SIGN_ENTITLEMENTS` to `App/GoodDive-CloudKit.entitlements` (as the project-relative value `GoodDive-CloudKit.entitlements`), which adds `com.apple.developer.icloud-services` (`CloudKit`) and `com.apple.developer.icloud-container-identifiers` (`iCloud.com.gooddive.GoodDive`) on top of sandbox + Bluetooth. That file lives next to the project rather than inside the synchronized `App/GoodDive/` folder, so it is never bundled as an app resource. Register the iCloud container `iCloud.com.gooddive.GoodDive` for the bundle ID and sign with a paid team whose provisioning profile grants those entitlements.

Do not ad-hoc sign or use "Sign to Run Locally" with the CloudKit entitlement file: macOS rejects an ad-hoc signed app carrying restricted CloudKit entitlements at launch (amfid `AppleMobileFileIntegrityError` -424), so it never starts. The app probes for the CloudKit entitlement at runtime and automatically uses the local store whenever the running process lacks it (see [`docs/testing/cloudkit-manual.md`](docs/testing/cloudkit-manual.md)).

## Testing

All automated suites are deterministic Swift Testing suites with no network, hardware or real clocks:

```sh
swift test --package-path Packages/GoodDiveDomain
swift test --package-path Packages/GoodDiveImport
swift test --package-path Packages/GoodDivePersistence
swift test --package-path Packages/GoodDiveUI
```

Coverage gates (SPEC §7) run the suite once with coverage and check the thresholds:

```sh
bash scripts/check-coverage.sh GoodDiveDomain    # ≥95% overall, gas ≥95%, weighting ≥95%, archive/reconcile ≥95%
bash scripts/check-coverage.sh GoodDiveImport    # ≥95%
bash scripts/check-coverage.sh GoodDivePersistence  # ≥90% (incl. SwiftData on macOS)
```

`scripts/check-coverage.sh` also passes `-Xswiftc -warnings-as-errors` for domain, import and persistence, so warnings fail the gates. (The manifests intentionally do not use `.treatAllWarnings(as: .error)`, which conflicts with Xcode's `-suppress-warnings` on local package dependencies and breaks the app build.)

### CI

`.github/workflows/ci.yml` defines the required **`swift test`** check:

- **Linux Swift container** (`swift:6.4.4`) — `GoodDiveDomain`, `GoodDiveImport`, and the pure `GoodDivePersistence` contract/reconcile path.
- **macOS runner** — all packages (including SwiftData and `GoodDiveUI`) plus the macOS and iOS Simulator app builds.

All actions are pinned to full commit SHAs. A PR that changes only docs skips the two Swift runners (the `changes` job in `ci.yml`; see [`docs/testing/README.md`](docs/testing/README.md)). Any other change needs both runners to succeed, plus the three release gates beside them: `pr-title` (the title is the changelog line), `version agreement` (`version.txt` and `MARKETING_VERSION` follow the last release) and `release-scripts` (the shell the release workflow runs, tested without a tag). Golden snapshots are updated only via the reviewed-diff **Golden snapshots** workflow (`GOODDIVE_UPDATE_SNAPSHOTS=1` / `GOODDIVE_UPDATE_TRANSCRIPT=1`), documented in [`docs/testing/golden-snapshots.md`](docs/testing/golden-snapshots.md).

`main` is gated by the `protect-main` ruleset: `swift test` is required, changes arrive through a PR, history is linear (squash only), and force-pushes and branch deletion are rejected. The PR title becomes the squashed commit, so it must read as a Conventional Commit. Merge settings, the dependency bot and the apply script are recorded in [`docs/agents/repo-hardening.md`](docs/agents/repo-hardening.md).

Swift formatting is part of the required check: the macOS job runs `swift format lint --strict --recursive Packages App`, configured by [`.swift-format`](.swift-format), and `prek.toml` runs the same lint on staged files. Style is a check, not a review opinion.

Waiting on a run by hand is the slow way round:

```sh
scripts/watch-ci.sh 110      # a PR number or a branch; prints one line per job, exits non-zero on red
scripts/ci-failures.sh       # only the ✘ / error lines from the latest run, prefixes stripped
```

A test helper that dies from a signal leaves no summary line, so the macOS job
keeps its own evidence: a failed run uploads `diagnostics-swift-test-macos-<sha>-attempt-<n>`
(crash reports plus the test output, with the tests that had started).
`persistence-crash-loop` turns a one-off crash into a rate — dispatch
`gh-personal workflow run ci.yml --ref <branch> -f loop_runs=20`, default N is
10 — and the same loop runs locally as
`scripts/persistence-loop.sh --runs 20`. See
[`docs/testing/README.md`](docs/testing/README.md) §Crash diagnostics.


### Releases

Versions come from Conventional Commits, not from anyone typing a number.
`.github/workflows/release-please.yml` runs
[release-please](https://github.com/googleapis/release-please) on every push to
`main`; it opens one PR titled `chore(main): release X.Y.Z` whose diff is
`CHANGELOG.md`, `.release-please-manifest.json` and whichever of `version.txt`
and `MARKETING_VERSION` the new number changes, and merging it creates the
`vX.Y.Z` tag plus a **draft** GitHub release carrying the changelog — the tag is
immediate, the notes are published when you have read them. `main` squash-merges
with the PR title as the commit subject, so a title that is not a Conventional
Commit is caught by the required `pr-title` check instead of silently producing
no release. Releases run on a **0.x line** until v1 is earned — `v0.1.0` is the
first tag, a `feat:` moves the patch and a breaking change the minor, and
`Release-As: 1.0.0` in a commit body is the one deliberate way to promote — so
the app's `MARKETING_VERSION` says `0.1.0` too, and `version agreement` fails if
the version files stop following the tag. The tag then builds the macOS artifact:
`.github/workflows/release-macos.yml` archives, ad-hoc signs and verifies the app
and attaches `GoodDive-<version>.zip` (plus the one-time Gatekeeper step) to that
same draft — hardened and sandboxed, but not notarised, so the first launch takes
a right-click → **Open**. It never publishes. The App identity, the one-time
setup script, the config's settings of record and why each is what it is live in
[`docs/agents/releases.md`](docs/agents/releases.md).

### Manual checklists (before releases)

- [`docs/testing/cloudkit-manual.md`](docs/testing/cloudkit-manual.md) — CloudKit production schema deployment, two-device convergence, concurrent-edit LWW/union, offline/signed-out behaviour, archive restore on a fresh install.
- [`docs/testing/peregrine-tx-manual.md`](docs/testing/peregrine-tx-manual.md) — local-only smoke test against a physical Peregrine TX (scan, connect, manifest, download, diagnostics). Never commit raw traces or device serials.

## Documentation map

| Read this | For |
| --- | --- |
| [`SPEC.md`](SPEC.md) | Product and architecture specification (domain invariants, import protocol, GUE calculations, UI, testing) |
| [`GLOSSARY.md`](GLOSSARY.md) | Canonical terms and the synonyms to avoid |
| [`docs/adr/`](docs/adr/) | Why the architecture and calculations are the way they are (14 ADRs) |
| [`docs/testing/`](docs/testing/) | Test gates, QA record, golden snapshots and manual checklists |
| [`docs/agents/`](docs/agents/) | Issue-tracker, triage-label, domain-doc, live-store, repo-gating and release-flow conventions for contributors/agents |
| [`Packages/GoodDiveUI/README.md`](Packages/GoodDiveUI/README.md) | Navigation model, routes and environment seams of the shared UI package |

## Data, privacy and licensing notes

- Everything is local-first. Dives, equipment, checks, gas plans and notecard printing work with no network; sync is opportunistic through the user's private CloudKit database.
- Diagnostics are local-only, hold no dive content/sites/teammates/notes/pressure profiles, keep roughly the last ten sessions, and are excluded from CloudKit and the export archive.
- The PNF import decoder is pure Swift with no libdivecomputer/LGPL dependency. The import test fixtures include anonymised captures from a personal Peregrine TX (see the fixture READMEs for provenance and sha256 hashes).
