# Versioned full-fidelity export archive and additive migrations

CloudKit is not a backup — private data counts against the user's iCloud quota and deletions propagate — so v1 ships a full-fidelity export/restore: a zip containing a versioned `manifest.json` (schema version, export date, app version), JSON tables for every entity (including durable `dive-derivations.json` split/merge recipes), and the raw source-record files (PNF blobs). Saved Gas plans are out of scope for v1 and are neither persisted nor exported (SPEC §1, §5.3). Restore validates the schema version, reconciles by canonical identity, and never deletes existing data without confirmation; a CSV summary export is optional. Settings exposes both export and restore (merge or replace with deletion confirmation). Local schema evolution uses SwiftData `VersionedSchema` with `SchemaMigrationPlan`; the CloudKit production schema is additive-only from day one, with a schema-version attribute on root records so older clients can ignore newer records.

**Considered Options**

- Relying on CloudKit/iCloud as the backup — rejected: it propagates deletions and is tied to an Apple account.
- CSV-only export — rejected: loses samples, identities, score provenance and relationships.
- A custom proprietary binary format — rejected: JSON + raw files is inspectable, diffable and trivially consumable by a future non-Apple tool.
