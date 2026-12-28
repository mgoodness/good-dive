# Dive deletion is a hard delete; re-import recreates the dive

The diver can delete a **Dive** (GLOSSARY "Dive deletion"). It is a hard delete: the dive, its **Source records**, sample chunks, **Overrides**, **Gas supplies** (with their Pressure gaps) and derivation records are removed, and no tombstone or "never import" memory is left behind. Deletion means "clear it so I can re-import": the next import of the same computer recreates the dive with the same canonical identity (ADR-0002) while the computer still holds it. A diver who never wants a dive back removes it from the computer.

Deleting a merged or split dive deletes its whole derivation group: the derivation record, the aliases and tombstones of absorbed originals, the absorbed original dives and their Source records, and the other half of a split. Leaving any alias or tombstone would make import resolve the originals to a dive that no longer exists (ADR-0005), so the originals are recreated from the computer instead. Other dives, their Overrides, logbook metadata (Dive sites, Teammates, Labels), Transmitters (shared by serial, ADR-0013) and Weight checks are untouched; a Weight check linked to a deleted dive keeps its link value.

`DiveDeletionService` composes the existing `GoodDiveStore` deletes, so the in-memory and SwiftData stores satisfy one contract test. The diver confirms first, the dialog states that the dive can be re-imported if it is still on the computer and names the group for a merged or split dive, and there is no undo, trash or restore-from-deleted.

**Sync and restore.** Deletion is local intent and is accepted as such, not guarded against:

- **CloudKit (ADR-0008).** The store holds no deletion marker, so a deletion propagates as the container mirrors record deletes, the same behaviour ADR-0011 already relies on when it says deletions propagate. The store contract tests pass against SwiftData with CloudKit disabled; propagation between devices is not exercised by an automated test and has not been verified on two devices. A second device that imports the same dive before the deletion arrives recreates it; reconcile (ADR-0008) unions duplicates by canonical identity and never deletes.
- **Archive restore (ADR-0011).** Restore reconciles by canonical identity and never deletes existing data, so restoring an older archive brings a deleted dive back.

**Considered Options**

- Tombstone keyed by canonical identity so sync, restore and re-import cannot resurrect the dive — rejected: the diver's goal is to clear a dive so it can be imported again, and a tombstone would block exactly that. Tombstones stay the merge/split alias mechanism (ADR-0005).
- Keep the Source record so the dive can be re-derived — rejected: the computer is the source of truth for re-import, and a retained Source record with no dive would be an orphan that import treats as already imported.
- Delete only the derived dive of a merged or split group — rejected: the leftover aliases and tombstones resolve a re-import to the deleted dive, so the originals could never come back.

Supersedes nothing; cites ADR-0005, ADR-0008 and ADR-0011. ADR-0005 and ADR-0013 keep Source records, raw samples and Overrides untouched by edits and by Gas supply deletion; Dive deletion is neither, and it is the only operation that removes them.
