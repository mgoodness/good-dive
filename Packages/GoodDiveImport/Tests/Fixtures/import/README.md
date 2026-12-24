# Import fixtures

All fixtures under this directory are committed for deterministic, offline tests.

- `observed/peregrine-tx/` — 61 anonymised PNF dives + `summary.json` + `README.md` + `PROVENANCE.json`. Device serial is zeroed (`00000000`) and opening timestamps/fingerprints are shifted by `-31622400 s` (-366 days). Copied from `research/peregrine-tx-fixtures` at commit `bdde824a1e8514601df9471b992f1ba39eda4634`; see `observed/peregrine-tx/README.md`.
- `synthetic/` — hand-built PNF streams and a corrupt LRE block with `manifest.json` expectations; covers metric units, AI sentinels/Pressure gaps, `0xE1` tanks 2–3, multi-transmitter tank serials (tanks T1–T4), logversion gates 7/8/9/13/14/17, gas mixes and failure cases.
- `transcripts/manifest-two-dives.json` (+ `manifest-two-dives.sha256`) — anonymised BLE V1 wire transcript (serial `00000000`, shifted fingerprints/timestamps, blocks re-encoded from the anonymised `dive-21.pnf` and `dive-22.pnf` PNF streams; no raw capture data). Generated deterministically by `Tests/Support/TranscriptGenerator.swift` using the public protocol encoders; the sidecar pins its SHA-256. Provenance details and the regeneration command (`GOODDIVE_UPDATE_TRANSCRIPT=1 swift test --package-path Packages/GoodDiveImport --filter transcriptFixtureMatchesGenerator`) are in `transcripts/README.md`.
