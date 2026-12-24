# BLE V1 transcript fixtures

## `manifest-two-dives.json`

An anonymised, wire-level BLE V1 replay transcript: every host→device GATT write chunk (2-byte `(total, index)` segmentation prefix + SLIP bytes) and every device→host notification chunk, grouped into one named exchange per command. It contains no raw PacketLogger capture.

### Provenance

- **Source dives:** `Packages/GoodDiveImport/Tests/Fixtures/import/observed/peregrine-tx/dives/dive-21.pnf` and `dive-22.pnf` — already anonymised observed fixtures (device serial `00000000`, opening timestamps/fingerprints shifted by `-31622400 s` = -366 days; see `observed/peregrine-tx/README.md` and `PROVENANCE.json`). Their sha256 values are recorded in `provenance.sourceSha256`.
- **Generator:** `Tests/Support/TranscriptGenerator.swift` builds the file deterministically from those two anonymised PNF files using the package's public protocol encoders: raw manifest blocks of 128 bytes from a 48-slot manifest page and LRE-compressed dive blocks of at most 144 bytes (`PNFCompression.compress(..., maxTokensPerBlock: 128)`). No raw capture data is read.
- **Integrity:** `manifest-two-dives.sha256` is a standard `sha256sum -c`-compatible line pinning the committed transcript's SHA-256; `FixtureIntegrityTests` verifies it and the source-dive hashes against the files. Updating the transcript rewrites both files together.
- **Regenerate / verify:**
  - `GOODDIVE_UPDATE_TRANSCRIPT=1 swift test --package-path Packages/GoodDiveImport --filter transcriptFixtureMatchesGenerator` rewrites this file and `manifest-two-dives.sha256`.
  - Without the environment variable the same test regenerates the transcript in memory and asserts it equals the committed fixture, so the fixture cannot drift from the anonymised PNF sources.
- **Wire shape:**
  - Device serial RDBI `0x8010` response `00000000`; firmware `0x8011` response `V105 Classic`; model `0x8060` response `13`; log-upload `0x8021` response base address `0x80000000`.
  - Manifest: upload init with the observed 9-byte `0x35 00 24 <addr:4> <size:2>` variant (address `0xE0000000`, size `0x0600`), 12 raw blocks of 128 data bytes (device max response `0x82` = 130), exit `0x37` → `77 00`.
  - Two dives: manifest addresses `0x00177220` and `0x00234560` (absolute `base_addr + address`), upload init with the observed 9-byte compressed variant (`0x35 10 24 <addr:4> <size:2 0xFFFF>`), `0x36 <seq>` blocks from sequence 1 until the LRE terminator (device max response `0x92` = 146), exit `0x37` → `77 00`.
  - Session close: WDBI `2E 90 20 00` (no response requested).
  - Multi-chunk device responses use 77-byte notifications (2-byte prefix + 75 SLIP bytes), matching the observed capture.
