# Peregrine TX physical-device manual smoke test

**When:** before releases only, on a developer machine with a physical
Shearwater Peregrine TX and working Bluetooth. **Never run in CI** and never
commit raw BLE captures, PacketLogger traces, or the real device serial.

Automated CI replays the anonymised transcript with a scripted fake transport
and the 61 anonymised observed dives, so those paths are already covered
offline. This checklist validates the one thing CI cannot: real BLE transport
and firmware behaviour.

Record on the release ticket (or issue #44):

- App version/build: `________________`
- Host Mac/iOS model + OS version: `________________`
- Peregrine TX firmware (from RDBI `0x8011`, e.g. `V105 Classic`): `________________`
- Device serial handling (zeroed/anonymised in any shared artifact): `________________`
- Date and tester: `________________`
- Overall outcome: PASS / FAIL (attach local diagnostics summary only after
  checking it contains no personal content)

## 0. Safety and provenance

- [ ] Keep any raw PacketLogger/`.pklg` trace and the real serial **local
      only**; do not add them to the repository, CI artifacts, or tickets.
- [ ] Use a device with a known dive log (at least two dives) and enough
      battery for the session.
- [ ] Ensure Bluetooth permission is granted to the app on the host; be ready
      to toggle Bluetooth/permission for the failure-state checks.
- [ ] Do not update firmware during this smoke test unless separately planned;
      record the observed firmware string and logversion instead.

## 1. Scan

- [x] Open the Import flow and start a scan.
- [x] Confirm the Peregrine TX is discovered with its advertised Shearwater
      serial service / local name (`Peregrine` / `Peregrine TX` as reported)
      and a changing RSSI; nearby unrelated BLE devices are ignored.
- [x] With only this computer in range, confirm no picker appears and no
      **Prefer** toggle is shown: one match connects on its own, now after the
      ~2 s scan settle window (#87).
- [x] Turn Bluetooth off (or deny permission) and confirm the UI shows a
      recoverable state with a retry path, not a crash or silent spinner.
- [x] Restore Bluetooth/permission and confirm scanning recovers.
- [ ] Outcome: `________________`

## 2. Connect

- [x] Connect to the discovered device and confirm GATT service discovery and
      notification subscription on the Shearwater serial service
      (`FE25C237-0ECE-443C-B0AA-E02033E7029D`).
- [x] Confirm the handshake reads RDBI `0x8010` serial, `0x8011` firmware,
      `0x8060` model (`13` for Peregrine TX), and `0x8021` log-upload base
      address (`0x80000000`).
- [x] Confirm an unsupported/unknown model or malformed response would be
      refused with no partial import (if a safe negative test is available;
      otherwise verify the identity shown matches the physical device).
- [x] Confirm disconnect during handshake surfaces a clear recovery state.
- [ ] Outcome: `________________`

## 3. Manifest

- [x] Fetch the manifest page (`0x35` observed 9-byte upload-init variant and
      `0x36` block reads, honouring the device-reported max response length,
      expected `0x82` = 130 bytes for manifests).
- [x] Confirm the manifest lists the expected dives (fingerprint + address)
      and reports deleted slots if any; opaque trailing bytes do not break
      parsing.
- [x] On a incremental re-check, confirm the known-fingerprint stop skips
      already-seen entries while still discovering new manifest entries.
- [x] Exit the manifest upload (`0x37` → `77 00`) and confirm the session
      remains healthy for dive download.
- [ ] Outcome: `________________`

## 4. Download

- [x] Download one dive: confirm compressed upload-init (`0x35 10 24 ...`),
      block numbering from 1, per-block LRE/XOR decode, and final decompressed
      PNF stream parse; verify depth/duration/sample count, final PNF model
      byte 13, and canonical identity (serial + fingerprint) look correct in
      the UI.
- [x] Confirm block size honours the device-reported max response (`0x92` =
      146 bytes for dives) and completes without protocol errors.
- [x] Download the full set of new dives; then run the import again and
      confirm it is idempotent (0 new dives, existing records untouched).
- [ ] If cancellation or disconnect is safe to test (e.g. cancel after the
      first completed dive), confirm completed dives remain saved and the
      interrupted dive is not half-stored, with a retry path.
- [ ] Confirm a corrupt/failed dive would fail alone without stopping the
      rest of the batch (covered by fake transport; note any real-device
      divergence).
- [ ] Outcome: `________________`

## 5. Diagnostics

- [ ] Open the local diagnostics export/log and confirm it records the session
      steps: identity reads, manifest/download commands, byte counts, per-dive
      success/failure, and duration.
- [x] Confirm the diagnostics entry records the real app version/build, OS
      version and device name (e.g. `App: 1.0 (1); OS: Version 27.3.1 (Build 26C91)`;
      `Device: name=…`), never `App: unknown; OS: unknown` (#95).
- [ ] Confirm it redacts personal content and uses the anonymised/zeroed serial
      convention for anything shared, keeps at most the last 10 sessions, and
      can be cleared. (The device name on macOS is the computer's name, so
      treat it as machine-identifying when sharing.)
- [ ] Confirm permission-denied / Bluetooth-off / timeout states expose plain
      recovery guidance in the diagnostics/UI.
- [ ] Close/end the session cleanly (`0x2E 0x90 0x20 0x00` WDBI end-session)
      and confirm disconnect is clean; no lingering scan/connection.
- [ ] Outcome: `________________`

## 6. Clock sync on import

- [x] Set the dive computer's clock a few minutes off, turn on Settings →
      Import → **Sync computer clock on import**, then run an import.
- [x] Confirm the import summary shows the clock-synced note and the dive
      computer's clock now shows this device's local time (minute resolution)
      and keeps advancing after a reconnect.
- [x] Confirm the diagnostics entry lists `WDBI 0x9030` right after the four
      handshake `RDBI` steps and before the manifest download.
- [x] With the toggle off, confirm the import sends no `WDBI 0x9030` and the
      dive computer's clock is unchanged.
- [ ] Outcome: `________________`

## 7. End-of-session (#88, fixed)

> Root cause, confirmed on a Peregrine TX (firmware `V105 Classic`): the link
> closed straight after the end-of-session WDBI `0x9020`, a write-without-
> response, so the computer never saw it and stayed in "Wait Cmnd" (3 min after
> Clock sync) or "Sent Dive" (10 min after an import). A 100 ms wait before
> disconnecting cleared it; the CoreBluetooth transport now waits until 500 ms
> have passed since its last write before it closes (`WriteFlushPolicy`).

- [x] After an import that downloads a dive, and after a manifest-only one,
      the computer returns to its normal screen and accepts a new connection.
- [ ] Outcome: `________________`

Debug-only experiment switch (off by default): set `GOODDIVE_END_SESSION`
(Xcode scheme) or `defaults write <bundle id> debug.endSessionStrategy <value>`
to `immediate`, `settle:<ms>` (extra wait inside the session) or `readReply`
(read and record the computer's reply to `0x9020` in the diagnostics card).

## 8. Dive computer registry and import guard (#48: #84–#87)

> The guard prompt, registry list and dive labels are the #48 slices; none of
> them trusts the advertised name. The upgrade/archive items need no radio and
> can be done before the hardware session.

- [x] On a store where this computer's serial is not named yet, start an
      import: the Import screen prompts to name the computer and shows
      "Serial …" (never the advertised name).
- [x] **Cancel** the prompt: the session disconnects cleanly with nothing
      downloaded or written (no new dive, no registry record), and the
      computer returns to its normal screen rather than staying in
      "Wait Cmnd".
- [x] Retry and name it (e.g. "My Peregrine TX"): the import completes and
      Settings → Dive computers shows the record with name, serial, model,
      firmware, last-seen and dive count.
- [x] Run another import: no naming prompt; last-seen refreshes and the
      user-chosen name stays.
- [x] Dive detail and log rows show the computer's name; manual dives show
      none; the log's computer filter lists only that computer's dives.
- [x] Rename it in Settings: every dive shows the new name live, without a
      re-import. **Forget name** returns them to "Serial …" and keeps the
      record and its dives.
- [x] Launch over a pre-#84 store (or restore a pre-bump archive): exactly
      one unnamed record is created per serial, last-seen = that serial's
      latest dive date, model/firmware blank; relaunching adds none.
- [x] Export the archive: `manifest.json` has the bumped `schemaVersion` and
      `tables/dive-computers.json` is present; restoring it round-trips the
      registry. Unzipped, it contains no Bluetooth peripheral identifiers and
      no preferred-computer setting (both device-local only).
- [ ] Outcome: `________________`

## 9. Reporting

- [ ] Record the observed firmware/logversion, app build, host OS, and each
      section outcome on the release ticket.
- [ ] If firmware/protocol behaviour differs from the transcript fixtures,
      note the exact command/response shape (anonymised) and open a follow-up
      ticket; do not commit raw capture data.
- [ ] Record the outcome of the deferred two-computer and CloudKit checks
      separately when they are run.

## Deferred checks (not part of the single-device pass)

**Two-computer picker** — needs a second Shearwater advertising the serial
service in range, or a BLE peripheral emulator on another Mac/iOS device
advertising `FE25C237-0ECE-443C-B0AA-E02033E7029D`:

- [ ] With a second advertiser in range, start a scan and confirm the picker
      lists both computers with their signal strength and connects to
      neither; choose the Peregrine TX.
- [ ] Choose with **Prefer the computer I choose** on, scan again, and
      confirm it connects to that computer without asking; **Forget** on the
      Import screen restores the picker.
- [ ] With a preferred computer out of range and only a non-preferred one in
      range, confirm the picker is shown instead of a silent auto-connect.

**CloudKit registry convergence** — run `docs/testing/cloudkit-manual.md` §7
on two iCloud-signed devices; tracked by issue #91.
