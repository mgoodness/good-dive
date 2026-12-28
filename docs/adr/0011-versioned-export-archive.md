# Versioned full-fidelity export archive and additive migrations

CloudKit is not a backup — private data counts against the user's iCloud quota and deletions propagate — so v1 ships a full-fidelity export/restore: a zip containing a versioned `manifest.json` (schema version, export date, app version), JSON tables for every entity (including durable `dive-derivations.json` split/merge recipes), and the raw source-record files (PNF blobs). Saved Gas plans are out of scope for v1 and are neither persisted nor exported (SPEC §1, §5.3). Restore validates the schema version, reconciles by canonical identity, and never deletes existing data without confirmation; a CSV summary export is optional. Settings exposes both export and restore (merge or replace with deletion confirmation). Local schema evolution uses SwiftData `VersionedSchema` with `SchemaMigrationPlan`; the CloudKit production schema is additive-only from day one, with a schema-version attribute on root records so older clients can ignore newer records. Additive optional/defaulted attributes (for example `AppSettings.hasExplicitDefaultCylinder` / `defaultCylinderExplicit`) stay on the current schema version and decode absent as their default, so older values and archives remain compatible without a migration stage; bump the schema version and add a migration stage only when older clients cannot safely ignore a change (rename, removal, or required non-defaulted field).


**Addendum: visibility.** `conditions.visibility` changed from a free-text string to a canonical distance object (`{"millimetres": n}`). No visibility data existed, so no archive `schemaVersion` bump is made: the field is optional, a legacy string decodes as absent, and no released client holds archives in the old shape. The SwiftData record keeps its old `conditionsVisibility` string attribute (unused) and adds `conditionsVisibilityData`, keeping the CloudKit schema additive.

**Considered Options**

- Relying on CloudKit/iCloud as the backup — rejected: it propagates deletions and is tied to an Apple account.
- CSV-only export — rejected: loses samples, identities, score provenance and relationships.
- A custom proprietary binary format — rejected: JSON + raw files is inspectable, diffable and trivially consumable by a future non-Apple tool.
