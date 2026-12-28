# The RDBI serial is the only Dive computer identity source

A **Dive computer** is identified by the serial the RDBI handshake returns (`0x8010`, hex-ASCII text). That serial is the canonical identity of every **Source record** from that computer — the pair `(serial, PNF fingerprint)` (ADR-0002) — the registry key (ADR-0016), and the value a **Dive** looks its name up by. The app never trusts the advertised name (SPEC §4.4) and does not map hardware IDs to models.

The PNF final record also carries a 4-byte serial field, and `PNFDecoder` parses it (SPEC §2.2). The importer does not read that value, does not compare it with the RDBI serial, and does not refuse or warn on a mismatch. The RDBI serial is read once per connection, before any dive is downloaded, so a dive cannot arrive before its **Dive computer** is known. A second serial would let a firmware that writes a different or zero value into the final record block a valid import, and it would not change the identity of any **Source record** already stored.

**Considered Options**

- Compare the PNF final-record serial with the RDBI serial at import and refuse or warn on a mismatch — rejected: the RDBI serial already identifies the **Dive computer** before download, a mismatch adds no information about which unit sent the dive, and zero or differing firmware values would block correct imports.
- Use the PNF final-record serial as the identity source when the handshake serial is absent or zero — rejected: the handshake must succeed to read the manifest, so the app never imports a **Dive** without an RDBI serial; two sources for one identity would also need a tie-break rule.

Cites ADR-0002 and ADR-0016; settles the "reconcile the PNF final-record serial (`UInt32`) with the RDBI serial string" line of issue #48. No code change: this records the behaviour the code already has.
