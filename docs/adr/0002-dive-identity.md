# Canonical dive identity

A dive's canonical identity is the pair (dive computer serial, 4-byte PNF fingerprint). Both travel in every BLE download, and libdivecomputer/Subsurface hash the same fingerprint, so repeated imports of the same dive match. The primary key is derived deterministically from that pair so two devices importing the same dive before CloudKit sync converge on one row by upsert instead of duplicating; manually created dives use a local UUID.

**Considered Options**

- Shearwater Cloud's `DiveId` as identity — rejected: it exists only inside a `.db` export, which v1 no longer imports (and would have been owned by a third-party app).
- Random UUID with fuzzy duplicate matching — rejected: two devices could mint different identities for the same dive, and sync would keep both.
