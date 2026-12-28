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

- [ ] Open the Import flow and start a scan.
- [ ] Confirm the Peregrine TX is discovered with its advertised Shearwater
      serial service / local name (`Peregrine` / `Peregrine TX` as reported)
      and a changing RSSI; nearby unrelated BLE devices are ignored.
- [ ] Turn Bluetooth off (or deny permission) and confirm the UI shows a
      recoverable state with a retry path, not a crash or silent spinner.
- [ ] Restore Bluetooth/permission and confirm scanning recovers.
- [ ] Outcome: `________________`

## 2. Connect

- [ ] Connect to the discovered device and confirm GATT service discovery and
      notification subscription on the Shearwater serial service
      (`FE25C237-0ECE-443C-B0AA-E02033E7029D`).
- [ ] Confirm the handshake reads RDBI `0x8010` serial, `0x8011` firmware,
      `0x8060` model (`13` for Peregrine TX), and `0x8021` log-upload base
      address (`0x80000000`).
- [ ] Confirm an unsupported/unknown model or malformed response would be
      refused with no partial import (if a safe negative test is available;
      otherwise verify the identity shown matches the physical device).
- [ ] Confirm disconnect during handshake surfaces a clear recovery state.
- [ ] Outcome: `________________`

## 3. Manifest

- [ ] Fetch the manifest page (`0x35` observed 9-byte upload-init variant and
      `0x36` block reads, honouring the device-reported max response length,
      expected `0x82` = 130 bytes for manifests).
- [ ] Confirm the manifest lists the expected dives (fingerprint + address)
      and reports deleted slots if any; opaque trailing bytes do not break
      parsing.
- [ ] On a incremental re-check, confirm the known-fingerprint stop skips
      already-seen entries while still discovering new manifest entries.
- [ ] Exit the manifest upload (`0x37` → `77 00`) and confirm the session
      remains healthy for dive download.
- [ ] Outcome: `________________`

## 4. Download

- [ ] Download one dive: confirm compressed upload-init (`0x35 10 24 ...`),
      block numbering from 1, per-block LRE/XOR decode, and final decompressed
      PNF stream parse; verify depth/duration/sample count, final PNF model
      byte 13, and canonical identity (serial + fingerprint) look correct in
      the UI.
- [ ] Confirm block size honours the device-reported max response (`0x92` =
      146 bytes for dives) and completes without protocol errors.
- [ ] Download the full set of new dives; then run the import again and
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
- [ ] Confirm it redacts personal content and uses the anonymised/zeroed serial
      convention for anything shared, keeps at most the last 10 sessions, and
      can be cleared.
- [ ] Confirm permission-denied / Bluetooth-off / timeout states expose plain
      recovery guidance in the diagnostics/UI.
- [ ] Close/end the session cleanly (`0x2E 0x90 0x20 0x00` WDBI end-session)
      and confirm disconnect is clean; no lingering scan/connection.
- [ ] Outcome: `________________`

## 6. Clock sync

- [ ] Note the dive computer's displayed clock, then run **Sync computer clock**
      from the Import screen and confirm the inline success status.
- [ ] Confirm the dive computer's clock now shows this device's local time
      (minute resolution) and keeps advancing after a reconnect.
- [ ] Run it while the dive computer is out of range and confirm the plain
      connection-timeout message, with the last import summary untouched.
- [ ] Confirm the diagnostics card lists the run as a `clock sync` session.
- [ ] Outcome: `________________`

## 7. End-of-session experiment (#88)

> Debug-only. After a Clock sync the computer shows "Wait Cmnd" (3 min), and
> after an import "Sent Dive" (10 min), so it may never act on the end-of-session
> WDBI `0x9020`. Switch the end-of-session behaviour with the
> `GOODDIVE_END_SESSION` environment variable (Xcode scheme) or
> `defaults write <bundle id> debug.endSessionStrategy <value>`. Unset or an
> invalid value means the shipped `immediate` behaviour.

Values: `immediate` (write `0x9020`, close at once), `settle:<ms>` (write,
wait, then close; try `settle:1500`), `readReply` (write, read and record the
reply, then close; a silent computer costs the 10 s read timeout).

- [ ] Run Clock sync with `settle:1500`. Note whether "Wait Cmnd" clears
      promptly. If it does, the write was dropped by the immediate close.
- [ ] Run Clock sync with `readReply`. In the diagnostics card, read the
      `end-session reply` step: `ok` means the computer accepted `0x9020`;
      an error code or a timeout is the computer's answer.
- [ ] Repeat the better variant on an import that downloads a dive.
- [ ] Outcome: `________________`

## 8. Reporting

- [ ] Record the observed firmware/logversion, app build, host OS, and each
      section outcome on the release ticket.
- [ ] If firmware/protocol behaviour differs from the transcript fixtures,
      note the exact command/response shape (anonymised) and open a follow-up
      ticket; do not commit raw capture data.
