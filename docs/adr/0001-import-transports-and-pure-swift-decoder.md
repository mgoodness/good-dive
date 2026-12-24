# Import transport: direct BLE with a pure-Swift PNF decoder

Good Dive v1 imports Peregrine TX dives **only over Bluetooth LE**, with the protocol and PNF parser reimplemented in pure Swift (libdivecomputer as a reference only, no code copied or linked, no LGPL obligations). This is the durable path: Shearwater Cloud is being deprecated in favour of Dive Shearwater, which documents no export, so file-based import would rest on a format Shearwater may retire. Dropping Shearwater Cloud `.db` file import also removes the SQLite/gzip reader, schema-quirk handling, file validation and per-row isolation, and the `.db`-only metadata (`DiveId` alias, legacy logbook strings) — one transport and one pipeline. The cost accepted: only dives still on the computer's log can be imported, and there is no file fallback if a BLE session fails.

**Considered Options**

- Also supporting Shearwater Cloud `.db` file import (previously chosen, now dropped) — rejected: more code, tests and error states for a format whose vendor is deprecating its exporter, and it was only ever a fallback for dives no longer on the computer.
- Linking libdivecomputer via a Swift wrapper (LibDCSwift) — rejected: LGPL-2.1 obligations on iOS, and no dynamic-framework requirement when the surface is small.
