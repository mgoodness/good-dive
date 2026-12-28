# Dive computers are a registry keyed by serial

A **Dive computer** is a first-class record keyed by its canonical serial (deterministic UUID derived from it, as in ADR-0002), holding a user-editable name plus model, firmware and last-seen date refreshed on every connect. It syncs through CloudKit and is added to the export archive as an additive table. Dives and **Source records** keep referencing the bare serial with no foreign key, and the name is looked up live, so renaming updates every dive and existing dives get the name once it is set. A one-time backfill creates an unnamed record per serial already on **Source records**.

The serial is only readable over RDBI after connecting, because an advertisement carries just the shared service UUID, the generic local name and a per-phone CoreBluetooth identifier (SPEC §4.4: never trust the advertised name). So the wrong-computer guard runs after `fetchDeviceInfo()` and before the manifest: a known serial proceeds, an unnamed one requires a name first, and cancelling disconnects with nothing downloaded. Scan-time preference uses a device-local, unsynced map from peripheral identifier to serial. The RDBI serial is the only identity source; ADR-0018 records why the PNF final-record serial is not compared with it.

**Considered Options**

- Storing the computer name on each dive — rejected: a rename would have to rewrite every dive and existing dives would never get the name.
- Refusing unknown serials outright — rejected: a first-time user has an empty registry.
- Identifying computers at scan time by advertised name — rejected: every unit advertises `Peregrine`.

**Consequences**

- Archive `schemaVersion` bumps for the new table (ADR-0011).
- Two devices that backfill or name the same serial converge on one record; concurrent renames resolve last-writer-wins.
- Forgetting a name only clears it; the record stays while dives reference the serial.
