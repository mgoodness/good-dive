# Source records stay immutable; trims, splits, and merges are derived

Every imported dive is stored as an immutable **Source record** — raw PNF samples plus the device's closing-record fields, including its **Device duration** — and everything Good Dive shows is derived from it. Duration, average depth, temperature summaries, tank start/end pressures, and SCR are computed over the **In-water window** (samples deeper than 0.75 m), so the trailing depth-0 samples a Peregrine TX logs during End Dive Delay never dilute a dive's statistics; trimming is a view, not a deletion. Splits at surface intervals (≥ 60 s, ≥ 3 samples per side) and merges of selected dives are derived operations referencing their source records, with deterministic derived identities and absorbed-identity aliases so re-import and CloudKit sync converge instead of resurrecting originals; both are undoable.

**Considered Options**

- Overwriting the sample list with trimmed values (Subsurface's model) — rejected: discards the device duration and the trailing samples, so trimming cannot be reversed.
- Storing merges/splits as destructive edits to dive rows — rejected: re-importing the original computer record would resurrect it as a duplicate, and two devices doing the same operation could not converge deterministically.
- Computing averages from the device's summary fields — rejected: libdivecomputer exposes no average depth for Shearwater, and device summaries cannot account for mid-dive surface intervals.
