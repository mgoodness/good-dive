# CloudKit manual release checklist

**When:** before every TestFlight/App Store release (and whenever the SwiftData
schema, reconcile pass, archive restore, or sync status changes).

**Why manual:** CI has no iCloud account, no network, and no CloudKit
environment; all automated persistence tests use in-memory/local SwiftData
stores. This checklist covers the Apple-account, CloudKit-console and
multi-device behaviour CI cannot reach.

Record the following on the release ticket (or issue #44) with the result of
each section:

- App version/build: `________________`
- Device A model + OS version: `________________`
- Device B model + OS version: `________________`
- iCloud account condition (same paid Apple Developer team / TestFlight or
  App Store build / environment): `________________`
- Date and tester: `________________`
- Overall outcome: PASS / FAIL (attach screenshots or console output for any
  failure)

## 0. Prerequisites

- [ ] Paid Apple Developer Program membership, the iCloud container
      `iCloud.com.gooddive.GoodDive` registered for the bundle ID, and a build
      signed with the iCloud/CloudKit entitlement for the production
      container. CloudKit is opt-in: point the app target's
      `CODE_SIGN_ENTITLEMENTS` at `App/GoodDive-CloudKit.entitlements`
      (project-relative value `GoodDive-CloudKit.entitlements`). The default
      `App/GoodDive/GoodDive.entitlements` intentionally carries only sandbox +
      Bluetooth so local free-Personal-Team and "Sign to Run Locally" builds
      work without CloudKit.

> **Unsigned / ad-hoc builds:** an unsigned, ad-hoc, or "Sign to Run Locally"
> build has no iCloud entitlement embedded. An ad-hoc signed app must not
> carry the CloudKit entitlement at all — macOS rejects it at launch (amfid
> `AppleMobileFileIntegrityError` -424, "adhoc signed but contains restricted
> entitlements"). The app probes `com.apple.developer.icloud-services` at
> launch and automatically uses the local on-disk SwiftData store with the
> local-only sync chip, without constructing a `CKContainer`. CloudKit sync
> (and this checklist) requires a real build signed with a paid development
> team whose provisioning profile includes the CloudKit entitlements, plus a
> deployed CloudKit container.
>
> The local-only and CloudKit configurations share the same on-disk store URL
> (`Application Support/GoodDive/GoodDive.store`), so dives logged in an
> unsigned build are carried into a later signed build rather than orphaned.
- [ ] Both devices are signed into iCloud and have network access unless a
      step explicitly turns it off.
- [ ] The build under test is a distribution/TestFlight or App Store build (or
      otherwise explicitly uses the CloudKit **production** environment).
- [ ] A known set of test fixtures/dives is available for both devices (the
      same computer serial + fingerprint, plus distinct logbook edits).

## 1. Production schema deployment verified in CloudKit Console

- [ ] Open CloudKit Console for the Good Dive container and select the
      **Production** environment (not Development).
- [ ] Confirm every record type and field in the deployed production schema
      matches the current `GoodDiveSchemaV1` SwiftData models (including the
      `schemaVersion` root attribute, optional/defaulted attributes, and
      relationship inverses). Compare against the schema report from the
      build's tests.
- [ ] If the build adds fields/record types, deploy the schema changes to
      production **before** installing the TestFlight/App Store build and
      verify the deploy completed with no pending changes.
- [ ] Launch the build and confirm initial saves sync without a
      "schema not deployed" / CloudKit error.
- [ ] Outcome: `________________`

## 2. Two-device same-dive import convergence

- [ ] Put **both** devices in airplane mode (offline, no network).
- [ ] On each device import the same dive identity (same computer serial +
      PNF fingerprint) through the deterministic fixture/import path.
- [ ] Confirm each device has its own local copy before syncing, with the same
      canonical identity.
- [ ] Add a distinct label on Device A and a distinct teammate/label on
      Device B for that dive while still offline.
- [ ] Turn networking back on for both devices and wait for sync to settle.
- [ ] Confirm each device converges to **one** dive for that canonical
      identity (no duplicate rows), with the deterministic reconcile winner
      (earliest `createdAt`, then lowest UUID), and that labels/teammates are
      unioned across both devices.
- [ ] Verify an alias/tombstone exists for any absorbed duplicate identity
      and that re-importing the same dive does not recreate a second row.
- [ ] Outcome: `________________`

## 3. Concurrent logbook edit LWW + union

- [ ] With both devices synced, put both offline.
- [ ] On Device A edit scalar dive metadata (for example notes or dive name)
      and add label `A-only`.
- [ ] On Device B edit the same scalar field differently and add teammate
      `B-only` (and a different label).
- [ ] Bring both online; allow both devices to finish syncing and refresh.
- [ ] Confirm the scalar field resolves to the container's last-writer-wins
      value consistently on both devices (the later edit), with no crash or
      stuck sync chip.
- [ ] Confirm collection fields (labels, teammates, source references) are the
      **union** of both devices rather than one side overwriting the other.
- [ ] Confirm the sync-status chip settles to its synced state on both devices.
- [ ] Outcome: `________________`

## 4. Offline / signed-out behaviour + sync status

- [ ] With the app signed out of iCloud (or in airplane mode on both devices),
      verify dives, equipment, weight checks/recommendations, gas plans,
      notecard display, and archive export all still work.
- [ ] Confirm the sync-status chip is subtle and informational (no blocking
      alerts or error dialogs), and communicates the offline/signed-out state.
- [ ] Create/edit a dive while signed out, then sign back in / restore network
      and confirm pending local data uploads and settles without manual repair.
- [ ] Confirm pre-dive weight lookup works offline, including no-anchor,
      withheld, and low-confidence states.
- [ ] Outcome: `________________`

## 5. Archive restore on a fresh install

> Restore validation and reconciliation are implemented in `ArchiveRestorer`
> and covered by automated round-trip tests. Settings → Sync & backup exposes
> **Restore archive…** with merge/replace mode; replace shows the deletion
> confirmation before deleting anything.

- [ ] On Device A export a full-fidelity archive (manifest + JSON tables + raw
      PNF blobs + optional CSV) from a store containing at least one
      computer-backed dive, one manual dive, labels/teammates/sites, weight
      check/recommendation, gas plan, and an override.
- [ ] Install a fresh build / erase app data on a clean device or second
      device so the local store is empty.
- [ ] Restore the archive in **merge** mode. Confirm the manifest schema
      version is accepted, all entities reappear, raw PNF bytes match the
      exported file (hash), overrides survive, and restore is idempotent on a
      second run.
- [ ] Restore into a store that has an extra local dive, using **replace**
      mode without confirmation: confirm the app reports the deletion plan and
      changes nothing.
- [ ] Confirm replace mode with explicit confirmation deletes only the
      planned records and leaves the archive contents intact.
- [ ] Confirm the CSV summary opens and contains the expected dive rows.
- [ ] With CloudKit active on the fresh install, confirm restored records sync
      cleanly and do not duplicate an existing synced dive of the same
      canonical identity.
- [ ] Outcome: `________________`

## 6. Dive deletion (#89, ADR-0017)

> Dive deletion is a hard delete with no tombstone. ADR-0017 records
> propagation as unverified; record the outcome here and update the ADR.

- [ ] With both devices synced, delete a plain imported dive on Device A.
      Confirm it disappears from Device B's log and detail, and that its
      source record and sample chunks are gone on both.
- [ ] Repeat for a merged dive and a split dive. Confirm the whole derivation
      group (originals, aliases, tombstones, derivation record) is gone on
      Device B and nothing resolves a re-import to a missing dive.
- [ ] Put Device B offline, delete a dive on Device A, then bring B online.
      Confirm the deletion lands on B and the sync chip settles.
- [ ] Put Device B offline, delete a dive on Device A, import the same dive
      on B, then bring B online. Record the outcome (the dive should exist
      once; reconcile unions duplicates and never deletes).
- [ ] After deleting a dive on Device A, import it again on A. Confirm it is
      recreated with the same canonical identity and Device B shows one copy.
- [ ] Restore an archive exported before the deletion. Confirm the dive
      returns (ADR-0011: restore never deletes) and syncs without duplicating.
- [ ] Other dives, Overrides and logbook metadata are unchanged on both
      devices after each deletion.
- [ ] Outcome: `________________`

## 7. Dive computer registry convergence (#84, tracked by #91)

> The registry is keyed by canonical serial with a deterministic UUID
> (ADR-0016); dives keep referencing the bare serial and look names up live.
> This section is the two-device check for that record.

- [ ] Deploy the additive `DiveComputerEntity` record type to the **Production**
      CloudKit schema before installing the build (see §1).
- [ ] Start from a store with dives from at least one computer serial and no
      registry records yet (pre-#84 data or a pre-bump archive). Launch the
      build on both devices and confirm each device backfills exactly one
      unnamed `DiveComputer` record per serial, with the same deterministic
      record id and `lastSeen` equal to that serial's latest dive date.
- [ ] With both devices offline, name the same serial on Device A and Device B
      (same or different names). Bring both online and let sync settle.
      Confirm both devices converge on **one** record for that serial (no
      duplicate), the name resolves to the last writer consistently, and every
      dive from that serial shows the live name.
- [ ] Rename the computer on Device A and confirm Device B updates every dive
      from that serial without rewriting dive rows.
- [ ] Clear the name (**Forget name**) on Device A; confirm Device B shows the
      unnamed serial and that the record and its dives remain.
- [ ] Connect the computer once more and confirm model, firmware and last-seen
      refresh without clearing a user-chosen name.
- [ ] Outcome: `________________`

## 8. Reporting

- [ ] Attach app version/build, both device models and OS versions, CloudKit
      environment, and each section's outcome to the release ticket (and link
      issue #44 if this checklist changes).
- [ ] For any failure, attach a non-sensitive diagnostic extract (no raw
      serials, personal content, or archive with personal data) and note the
      device/OS combination.
