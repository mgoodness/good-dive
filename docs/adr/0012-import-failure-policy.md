# Import fails per dive, strictly on identity, tolerantly on additive fields

Import commits **one dive at a time and only whole**: a dive's PNF stream must decompress and parse completely before a Source record is written; a failed or interrupted dive is discarded rather than half-stored, while dives completed earlier in the session stay saved. A retry is a fresh manifest-driven pass that skips already-imported dives by canonical identity — there is no mid-dive resume. Import is **strict on identity and protocol** (an unrecognised model, malformed RDBI response, unknown protocol variant, or unconfirmable device is refused with no partial import) and **tolerant on additive content** (a known Peregrine TX with a newer logversion parses through version gates and skipped unknown record types with a non-blocking warning; only absent or corrupt required records fail that one dive). Re-running a BLE session is idempotent by canonical identity (already-imported dives are skipped). Boundary-set failures (Bluetooth off, permission denied, file access) are presented as states with a recovery path, not error alerts.

**Considered Options**

- Best-effort parsing of unknown protocol variants — rejected: silently mis-parsing a firmware revision would corrupt Source records that ADR-0003 keeps immutable.
- Resuming a partially downloaded dive across BLE sessions — rejected: the protocol's transfer has no checkpoint at the record level, and the manifest pass already makes retries cheap and idempotent.
