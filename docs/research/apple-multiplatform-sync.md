# Apple multiplatform sync for Good Dive v1

**Research ticket:** SwiftData + CloudKit vs. alternatives for Apple multiplatform sync  
**Date:** 2026-12-22  
**Scope:** personal macOS / iOS / iPadOS SwiftUI app; relational dive metadata plus time-series depth/pressure sample arrays (roughly 1–10 s samples across hundreds of dives).  
**Sources:** Apple Developer Documentation, WWDC transcripts, Apple sample code, GRDB / Harmony / SQLiteData documentation, Swift Forums. All URLs are listed in [Sources](#sources).

## Answer in one line

Use **SwiftData + CloudKit** if the v1 goal is the smallest amount of sync code and the schema can be designed around CloudKit's constraints from day one; use **Core Data + CloudKit** if the app needs older OS support or more container/history/sharing control with the same sync engine; use **CKSyncEngine + SQLite/GRDB** only if the team is willing to own the local schema, record mapping, conflict merge, migrations, and sync state in exchange for deterministic record IDs and full control over large time-series storage.

All three require a **paid Apple Developer Program membership** for the iCloud/CloudKit capability, and a TestFlight/App Store build requires the **CloudKit schema to be deployed to production**. There is no free-personal-team path for CloudKit. See [Provisioning, sideloading, and TestFlight](#4-provisioning-sideloading-and-testflight).

---

## 1. Options at a glance

Apple's own decision guide distinguishes three levels of control: `NSPersistentCloudKitContainer` (managed, local replica, public/private/shared databases), `CKSyncEngine` (engine schedules sync, app supplies records and handles events, private/shared databases), and raw `CKDatabase`/`CKOperation` (full control, most work) [S29].

| | SwiftData + CloudKit | Core Data + CloudKit | CKSyncEngine + SQLite/GRDB |
|---|---|---|---|
| Availability | SwiftData iOS 17.0+ / macOS 14.0+ [S1][S13] | `NSPersistentCloudKitContainer` iOS 13.0+ / macOS 10.15+ [S5] | `CKSyncEngine` iOS 17.0+ / macOS 14.0+ [S26] |
| Sync implementation | SwiftData uses `NSPersistentCloudKitContainer` internally [S1] | `NSPersistentCloudKitContainer` [S5] | App implements local store + delegate; `CKSyncEngine` schedules CloudKit record/zone changes [S26] |
| Schema ownership | SwiftData `@Model`; CloudKit schema generated and mirrored | Core Data model; CloudKit schema generated and mirrored | App defines both SQLite schema and `CKRecord` schema/mapping |
| Local store | SwiftData default store [S10] | Core Data SQLite store [S4] | App-owned local store (e.g., SQLite via GRDB); `CKSyncEngine` tracks sync state, not the app database [S26] |
| CloudKit sync scope | Private database, managed via `ModelConfiguration(cloudKitDatabase:)` [S1][S14] | Private, public, or shared, per store/configuration [S5][S29] | Private and shared databases; Apple says don't use it for the public database [S26] |
| Conflict handling | Automatic last-writer-wins via `NSPersistentCloudKitContainer` [S6] | Automatic last-writer-wins [S6] | App handles `serverRecordChanged` and merges; engine does not [S26][S27] |
| Schema migration | `VersionedSchema` + `SchemaMigrationPlan`; CloudKit schema is additive only [S1][S8] | Core Data migration; CloudKit schema is additive only [S2][S7] | App owns local migrations and record schema compatibility [S26][S34] |
| Large sample payloads | Record limit 1 MB excluding assets [S15]; Core Data auto-asset externalization applies to the underlying store (inference: same Core Data mirroring path) [S3][S6] | Automatic asset externalization string/binary/transformable fields [S3][S6] | Explicit `CKAsset` or multiple records; local SQLite design is unrestricted |
| SwiftUI reactivity | `@Query` and SwiftData observation | `@FetchRequest` + remote-change/history handling [S37] | GRDB `ValueObservation` / SQLiteData `@FetchAll` [S31][S34] |
| Sharing (future) | Not documented in SwiftData's sync article | `NSPersistentCloudKitContainer` supports shared databases [S5][S29] | `CKSyncEngine` supports shared database instances [S26] |

### What "managed sync" actually gives you

`NSPersistentCloudKitContainer` keeps a local store and a CloudKit database in sync in the background. A local fetch returns the local store's current data **without querying CloudKit** for pending server changes; saves are written locally and recorded in persistent history, then exported when the system allows it [S17]. Imports are scheduled at first launch after install, on activation, and on push notification for private/shared databases [S17]. There is **no app API to configure the timing**; the system decides when exports and imports run [S18].

`CKSyncEngine` is deliberately lower-level: it manages scheduling, subscriptions, change tokens, and batching, but the app owns local persistence, the mapping from local rows to `CKRecord`, and conflict resolution [S26]. Apple's sample stores its "database" as a JSON file and notes that this is "not a very efficient way to store data, but this is a sample app" [S28].

---

## 2. Schema constraints and migrations

### 2.1 SwiftData + CloudKit

Apple's current SwiftData/CloudKit article states that SwiftData uses `NSPersistentCloudKitContainer` for the sync itself, and documents these limitations [S1]:

| SwiftData construct | CloudKit limitation (Apple's words) |
|---|---|
| `@Attribute(.unique)` | "The framework synchronizes changes concurrently and at opportune times, which means CloudKit is unable to enforce the `unique` property option." [S1] |
| `@Relationship` | "The iCloud servers don't guarantee atomic processing of relationship changes, so CloudKit requires all relationships to be optional." Inverse must be explicit if SwiftData cannot infer it; CloudKit processes changes in indeterminate order. [S1] |
| `.deny` delete rule | "The framework doesn't immediately synchronize changes, meaning CloudKit is unable to support the `Schema.Relationship.DeleteRule.deny` delete rule." [S1] |

Apple also states: "CloudKit schemas are additive only, which means you're unable to delete model types or change existing model attributes after you promote a schema to production." [S1]

**Optional/default attribute requirement.** Apple's SwiftData CloudKit article does **not** list this rule. The Core Data runtime error, however, is reported verbatim by developers using SwiftData with CloudKit:

> `CloudKit integration requires that all attributes be optional, or have a default value set. The following attributes are marked non-optional but do not have a default value: ...`

This appears in Apple Developer Forums reports, including a 2026 thread where an App Store user hit it during migration [S40]. Treat it as **reported runtime behavior of the underlying Core Data mirroring**, not a documented bullet in Apple's SwiftData article. The practical implication is still clear: every stored property needs either an optional type or a default value on the property itself.

**Unique constraints and `#Unique`.** `@Attribute(.unique)` is documented as unenforceable with CloudKit [S1]. The iOS 18 `#Unique` macro creates a (possibly compound) uniqueness constraint and performs a local upsert on collision [S9]; Apple's CloudKit article still says unique constraints are not supported, and the iOS 18 session does not qualify `#Unique` as CloudKit-compatible [S1][S9]. **Not found:** an explicit Apple statement on `#Unique` + CloudKit. Because `#Unique` is a unique constraint and CloudKit cannot enforce unique constraints [S1], the safe reading is that it is **not compatible** with CloudKit sync; developer reports on Apple's forums say the same [S40]. Verify with a build before relying on it.

**Enums and Codable values.** SwiftData persists Codable enums/structs using their codable representation; an Apple engineer at the WWDC26 SwiftData lab said Codable values can be persisted, but encoded data is opaque to predicates and sorting, and recommended modeling queryable parts as explicit SwiftData models if you need predicates/sorts [S12]. The `@Attribute(.codable)` option is documented as "Uses the property's codable representation to store the property" and is **iOS 27.0+ / macOS 27.0+** [S13]. Raw-representable enum predicates were highlighted as new in the 2026 releases at the same lab [S12].

CloudKit's supported record field types are `NSString`, `NSNumber`, `NSData`, `NSDate`, `NSArray`, `CLLocation`, `CKAsset`, and `CKRecord.Reference`; `NSData` fields are not searchable, and large binary data should use `CKAsset` [S15]. **Inference:** a Codable enum stored as encoded `Data` maps into a CloudKit record as an opaque `NSData`-like field, so it will not be queryable server-side and counts toward the 1 MB record limit; storing the enum's raw `String`/`Int` value gives a predictable queryable CloudKit field. Apple does not document the exact SwiftData-to-CloudKit field mapping for Codable enums (see [Dead ends and open questions](#7-dead-ends-and-open-questions)).

**Indexes.** `#Index` (single or compound local indexes) was introduced in iOS 18 and "makes queries for specified key paths faster and more efficient" [S9]. Apple's CloudKit limitations table does not mention indexes, and `#Index` is local schema metadata; no Apple statement says it conflicts with CloudKit. **Not found:** an explicit CloudKit compatibility note for `#Index`.

**Custom data stores.** iOS 18 adds the `DataStore` protocol for custom SwiftData stores; Apple states that the default store supports "migration, history tracking, and CloudKit sync," which a custom store would have to provide itself [S10]. **Inference:** a custom SwiftData store that writes GRDB or another database does not inherit CloudKit sync.

### 2.2 Core Data + CloudKit

Core Data documents the same CloudKit-compatible model rules [S2]:

| Core Data model element | CloudKit limitation |
|---|---|
| Entities | "Unique constraints aren't supported." |
| Attributes | `Undefined` and `objectID` attribute types aren't supported. |
| Relationships | "All relationships must be optional. Due to operation size limitations, CloudKit may not save relationship changes atomically. All relationships must have an inverse, in case the records synchronize out of order. CloudKit doesn't support the Deny deletion rule." |
| Configurations | "Entities in a configuration must not have relationships to entities in another configuration." |

Additional Core Data-specific constraints:

- **Ordered relationships** are listed among the unsupported CloudKit features in Apple's debugging technote: "avoid using the unsupported features, such as unique constraints and ordered relationships" [S18]. Store an explicit order/index attribute instead.
- Core Data does **not** use `CKRecord.Reference` for relationships "because this field limits the number of references to 750, and cannot represent many-to-many relationships" [S3]. One-to-one/one-to-many relationships are stored as foreign-key fields; many-to-many relationships use a `CDMR` join record [S3].
- `CKRecord.Reference` itself can only link records in the same record zone [S15], and the archived CloudKit Web Services limits page gives a maximum of 750 source references to a single target where the action is delete-self [S39].
- Core Data's automatic asset externalization adds a second field `CD_<attribute>_ckAsset` for variable-length String, Binary Data, and Transformable attributes, and switches to the asset when the value grows beyond the record budget [S3][S6]. This is the mechanism that lets Core Data mirror large values despite CloudKit's 1 MB record limit [S3][S15].

**Core Data advantages over SwiftData at the CloudKit layer** (all documented, not inferences):

- Model configurations let you mirror a subset of entities to CloudKit while keeping other stores local [S4].
- `NSPersistentCloudKitContainer` exposes `canUpdateRecord(forManagedObjectWith:)`, `canDeleteRecord(forManagedObjectWith:)`, and `canModifyObjects(in:)` for per-record permission checks [S5].
- Query generations can pin a context to a consistent store snapshot while CloudKit imports happen [S37].
- Persistent history and remote-change notifications let the app merge relevant remote changes into the view context instead of reloading everything [S37].
- Sharing is part of the container's documented API surface [S5].
- Core Data has been available since iOS 13 / macOS 10.15, versus SwiftData's iOS 17 / macOS 14 [S5][S1].

These are the trade-offs for SwiftData's simpler API: SwiftData exposes `@Attribute(.allowsCloudEncryption)` (iOS 17+) [S13] and the iOS 18 history API [S9], but it does not document equivalents for query generations, `canDeleteRecord`, or CloudKit sharing. **Inference:** if Good Dive ever needs CloudKit sharing or fine-grained record permissions, Core Data or CKSyncEngine is the documented path.

### 2.3 CKSyncEngine + SQLite/GRDB

`CKSyncEngine` does not see SwiftData or Core Data models at all; it deals in `CKRecord` and `CKRecordZone` [S26]. Therefore:

- CloudKit's model constraints (unique constraints, optional relationships, delete rules) do **not** apply to the SQLite schema; they apply to whatever `CKRecord` shape the app chooses.
- CloudKit's record constraints still apply: supported field types, 1 MB record size excluding assets, 256 fields per record type, 1000 record zones per container, and per-request batching [S15][S18][S26].
- The app must design the local schema, migration, record ID mapping, change tracking, and conflict merge itself [S26].
- `CKSyncEngine` requires CloudKit and Remote notifications entitlements [S26].

**GRDB itself has no built-in sync.** GRDB's maintainer, Gwendal Roué, states on Swift Forums: "GRDB does not ship with any built-in sync mechanism, but ships with the tools that make it possible to implement one" [S31]. GRDB's README contains no CloudKit sync feature [S32]. The tools he points to are database observation (`ValueObservation`), transactions, and a dedicated write type that enforces sync invariants; he also notes the hardest part is designing a sync protocol that handles conflict and guarantees convergence [S31].

Two community options are worth naming because they are built on the same stack:

| Library | What it is | Documented constraints |
|---|---|---|
| **Harmony** | "CloudKit sync for GRDB and only GRDB", requirements iOS 17.0+ / macOS 14.0+; it uses `CKSyncEngine` internally [S33] | Writes must go through Harmony's write methods; direct GRDB writes are not seen by sync. "Harmony does not support usage of foreign keys in GRDB" because CloudKit is eventually consistent and records can arrive out of order [S33]. |
| **SQLiteData 1.x** (Point-Free) | A SwiftData-style layer over SQLite/GRDB with a `SyncEngine` that is "a wrapper around CloudKit's CKSyncEngine"; includes CloudKit sync and sharing [S34][S35] | Tables need a single, non-compound, globally unique primary key (e.g. UUID, not autoincrement); record names must be ASCII, under 255 characters, and not start with underscore; `UNIQUE` constraints other than the primary key are rejected; `ON DELETE` supports only CASCADE, SET NULL, SET DEFAULT; adding columns requires nullable or `ON CONFLICT REPLACE DEFAULT`; removing/renaming columns or renaming tables is disallowed; reserved CloudKit field names are forbidden [S34]. |

SQLiteData's conflict handling is a **field-wise last-edit-wins** strategy that is "currently not customizable" [S34]; a 2025 release moved its earlier record-level last-wins behavior to the field level [S41]. Harmony's README does not document its conflict policy [S33].

**Inference:** SQLiteData is the closest drop-in "SwiftData alternative with CloudKit sync" if the team wants SQLite control and is willing to accept its primary-key/no-unique/migration rules. Harmony is smaller in scope and more restrictive (no foreign keys, write-through API).

### 2.4 Migrations

**SwiftData local migration.** SwiftData offers `VersionedSchema` and `SchemaMigrationPlan` to order schema versions and define stages [S8]. Apple's WWDC23 session shows lightweight stages for changes such as renaming a property with `@Attribute(originalName:)`, and custom stages when data must be transformed first (the example deduplicates trips before adding a uniqueness constraint) [S8]. WWDC25 adds class inheritance in iOS 26 with a lightweight migration stage from the prior version [S11]. The iOS 18 `#Unique` and `#Index` macros were incorporated into a new versioned schema with another custom deduplication stage [S11].

**CloudKit schema evolution is the hard constraint.** Apple is explicit that CloudKit's production schema is additive:

- "You can't delete a record type or modify any existing attributes after you promote a development schema to production." [S2]
- "What is supported in CloudKit is adding new fields to existing record types and adding new record types. You cannot modify or delete existing record types or fields." [S7]
- The Core Data migration session adds that lightweight migration "only materializes schema changes in the local store file" and does not change the CloudKit schema; you still must materialize changes in the CloudKit development environment and promote them to production [S7].
- Apple's documented strategies for handling production schema evolution are: use a **new store/container** for a major change, **add new fields incrementally**, or include a **version attribute** from the outset and filter records by version so older clients do not fetch incompatible records [S2].

**Inference for renames:** a SwiftData `@Attribute(originalName:)` renames the local attribute, but the mirrored CloudKit field name is derived from the attribute name and production fields cannot be modified or deleted [S3][S2]. Renaming therefore likely leaves the old CloudKit field in place and creates a new field; Apple does not document a rename mapping for SwiftData/CloudKit. Treat a rename as an additive field change plus a data backfill, not as a CloudKit rename.

**TestFlight / App Store trap.** If a debug build syncs but a TestFlight or App Store build does not, Apple says it is "most likely because you haven't deployed your CloudKit schema to the production environment" [S18]. The deployment copies record types, fields, and indexes but not records, and requires privileges to edit the production environment [S22].

**Reported migration failure mode.** A 2026 Apple Developer Forums report describes an app that had shipped without CloudKit, then added CloudKit-compatible attributes and a migration stage; users updating from older versions hit "CloudKit integration requires that all attributes be optional, or have a default value set" before migration completed, because the container appears to validate CloudKit compatibility against the older schema [S40]. **Not found:** an Apple document describing this ordering or a supported remedy. It is a reason to design the CloudKit-compatible schema before shipping, or to test upgrades from every prior store version (see [Dead ends and open questions](#7-dead-ends-and-open-questions)).

---

## 3. Large time-series arrays alongside relational dive data

### 3.1 The hard numbers

| Limit | Value | Source |
|---|---|---|
| Maximum `CKRecord` size | **1 MB**, excluding `CKAsset` fields; all other data types count | `CKRecord` documentation [S15]; TN3164 repeats it [S18] |
| `CKAsset` size | **No numeric limit in current `CKAsset` documentation** [S16]; archived CloudKit Web Services pages say 50 MB maximum asset file [S39] and 15 MB maximum per upload token [S39-upload] | Current docs are silent; archived pages disagree |
| Core Data asset externalization threshold | Approximately **750 KB** per variable-length value, or when the total record exceeds 1 MB | WWDC19 session 202 [S6]; "Reading CloudKit Records for Core Data" [S3] |
| Fields per record type | 256 | TN3164 [S18] |
| Record zones per container | 1000 | TN3164 [S18] |
| Records per CKSyncEngine request batch | 250 saves + deletes combined; an oversized batch fails with `CKError.Code.limitExceeded` | `CKSyncEngine` documentation [S26] |
| CloudKit storage quota | Private database data "counts toward the user's iCloud storage quota"; `quotaExceeded` is a user-quota error in the private database | `CKContainer` documentation [S19]; `CKError.quotaExceeded` [S42] |
| Throttling | CloudKit rate-limits requests and returns `retryAfter`; bulk population in a short time can trigger throttles | TN3162 [S38]; TN3164 [S18] |

**Important size consequence.** A single dive's sample array can easily fit in one record if it is stored as a compact binary/Data value: for example, 30 minutes at 1-second sampling is 1,800 samples; two 64-bit values per sample is ~28.8 KB before encoding, far below the 1 MB record limit [S15]. At 10 Hz for an hour, 36,000 samples × 16 bytes is ~576 KB, still below 1 MB. At higher rates/channels, the record crosses the threshold and Core Data's externalization (or an explicit `CKAsset` in CKSyncEngine) takes over [S3][S6][S16]. **Inference:** the per-dive sample payload is not the primary CloudKit size problem for 1–10 s dive sampling; the number of records and the sync/conflict behavior are the bigger design levers.

### 3.2 How each option stores large values

**Core Data + CloudKit.** Variable-length String, Binary Data, and Transformable attributes generate both a normal field and a `CD_<attribute>_ckAsset` field; when a value grows too large for the 1 MB record limit, Core Data automatically converts it to an external asset and the record carries the asset reference instead [S3]. WWDC19 describes the threshold as "approximately larger than 750 kilobytes, or if the total size of the record exceeds CloudKit's maximum 1 megabyte limit" [S6]. The record and asset are saved/fetched together by CloudKit; when a record with an asset is fetched, the asset is downloaded to a staging area unless the fetch excludes it with `desiredKeys` [S16]. **Inference:** a large sample blob embedded in a dive entity will be transferred to every device that imports that dive record, even if the UI only needs metadata; the app cannot request "metadata only" through SwiftData's default store APIs as documented.

**SwiftData + CloudKit.** `@Attribute(.externalStorage)` is documented only as "Stores the property's value as binary data adjacent to the model storage" (iOS 17+) [S13]. Apple's reference says nothing about CloudKit, `CKAsset`, or a size threshold. **Inference (not stated by Apple):** `.externalStorage` is a local file-layout decision; it does not by itself avoid uploading the value through CloudKit. Because SwiftData uses `NSPersistentCloudKitContainer` [S1], a large SwiftData Data/Codable attribute that maps to a Core Data variable-length attribute should follow Core Data's automatic asset externalization [S3][S6], but Apple does not document the SwiftData attribute-to-CloudKit-field mapping. This is an open verification item.

**CKSyncEngine + SQLite/GRDB.** The app chooses the record shape. `CKSyncEngine` returns `CKRecord` objects from the app's `nextRecordZoneChangeBatch` delegate, so the app can put small metadata in record fields and a large sample blob in a `CKAsset` (or split samples across multiple records). `CKAsset` is the documented way to store files/photos/large binary data and is excluded from the 1 MB record limit [S15][S16]. The app must also decide how to handle asset staging, orphaned assets, and downloads (CloudKit stores the asset's data separately and only returns a staging URL on fetch [S16]).

### 3.3 Relational dive metadata plus time-series samples: three viable shapes

1. **One dive record with an embedded sample blob.** Metadata fields plus one Data/Binary attribute (or `CKAsset`). Minimal record count; one record per dive. Changes to any sample rewrite the whole blob (or replace the asset), and conflict resolution is at the whole-attribute/record level. **Inference:** simplest for read-mostly imported dives; poor if samples are edited incrementally on multiple devices.
2. **One sample row/record per sample (or per sample chunk).** A `DiveSample` entity/table with a relationship to `Dive`, indexed by dive ID and timestamp. Queries can aggregate/filter samples locally; SwiftData `#Index` helps local fetch performance (iOS 18) [S9]; GRDB/SQLite indexes are standard SQLite. But hundreds of dives × hundreds-to-thousands of samples becomes tens or hundreds of thousands of records. `CKSyncEngine` sends at most 250 records per request [S26], and CloudKit throttles bulk changes [S18][S38]. **Inference:** good for querying/editing individual samples, but CloudKit record overhead and initial-import time are the cost.
3. **Hybrid: one dive record + chunked sample assets (e.g., one immutable asset per sample block/segment).** Keeps record count low, makes most sample records append-only/immutable, and confines conflicts to metadata or chunk boundaries. `CKSyncEngine` can implement this directly with `CKAsset`; SwiftData/CloudKit can approximate it with a `DiveSampleChunk` entity whose Data attribute externalizes [S3][S16]. **Inference:** likely the best balance for Good Dive if sample uploads are large or arrive in batches.

### 3.4 Query performance and sync latency

- **Local queries do not hit CloudKit.** With `NSPersistentCloudKitContainer`, a fetch returns the local store's data without querying CloudKit for pending remote changes [S17]. SwiftData uses that container [S1]. `CKSyncEngine` similarly leaves local queries to the app's store; GRDB/SQLiteData queries are local SQLite [S26][S34].
- **SwiftData indexes:** `#Index` (iOS 18) creates single or compound local indexes for frequently sorted/filtered key paths [S9]. `@Query` and `#Predicate` drive local fetches; `#Expression` (iOS 18) adds richer predicates [S9].
- **CloudKit server-side query indexes:** CloudKit indexes all fields of queryable types during development; before production you should enable indexing only for fields used in queries [S15]. `NSData` fields are not searchable [S15]. **Inference:** if sample arrays are stored as opaque Data/Codable fields, they cannot be searched or filtered by CloudKit predicates; metadata fields used for filtering should be separate primitive fields.
- **Sync is system-scheduled, not immediate.** `NSPersistentCloudKitContainer` export/import scheduling is controlled by the system (`dasd`, `apsd`, `cloudd`) and there is no API to configure timing [S17][S18]. Imports happen on first launch after install, on activation, and on push notification for private/shared databases [S17]. "When your data synchronizes but not immediately, it is most likely that the system intentionally defers the synchronization" [S18].
- **CKSyncEngine latency:** "the engine's sync schedule is indeterminate"; if the app needs immediate sync, call `fetchChangesWithOptions` or `sendChangesWithOptions` [S26]. Automatic syncs are delayed when there is no network, low power, or heavy load [S26].
- **Platform differences:** Apple engineers at the WWDC26 SwiftData lab noted that watches are aggressive about battery/network throttling, phones thermally throttle sync when hot/busy, and missed push notifications or wrong entitlements are common causes of long sync lag [S12]. They recommended checking entitlements first, then backgrounding/foregrounding devices to trigger more aggressive sync during testing, and capturing sysdiagnoses if needed [S12].
- **Throttling on bulk import:** "populating a large dataset in a short time frame to your Core Data store may trigger rate limit throttles, and you might be able to avoid that by separating the dataset in batches and populating them lazily, or by shipping the dataset as a local store, and then gradually moving the data to the CloudKit-backed store if necessary" [S18]. CloudKit throttles are documented in TN3162 and respect a `retryAfter` value; there is no app API to configure the throttle expiry [S38][S18].
- **CloudKit quota:** private database data counts against the user's iCloud storage quota [S19], and hitting it returns `quotaExceeded` (private database = user doesn't have enough iCloud storage) [S42]. The record/asset overhead of CloudKit storage is not documented, so exact storage for hundreds of thousands of records cannot be calculated from Apple's docs (see [Dead ends and open questions](#7-dead-ends-and-open-questions)).

### 3.5 SwiftData/Core Data asset handling caveats

- **`@Attribute(.externalStorage)` is local-only per Apple's doc** [S13]. Apple does not document that it triggers `CKAsset`; Core Data's own asset externalization is driven by size during mirroring [S3][S6]. Do not assume `.externalStorage` reduces the CloudKit payload.
- **Core Data's asset externalization is transparent but observable in the CloudKit record:** the record can contain the original field, the `_ckAsset` field, or both; when inspecting records directly you must check both [S3][S6]. If Good Dive later reads CloudKit records directly (e.g. for sharing or a companion service), account for this pairing.
- **Assets may be downloaded with the record:** `CKAsset` documentation says saving a record with an asset saves both, and fetching the record returns both unless `desiredKeys` excludes the asset [S16]. **Inference:** for automatic Core Data/SwiftData sync, the app does not control `desiredKeys` per fetch, so a large sample asset is likely downloaded on every device as part of import. If that is unacceptable, keep metadata and samples in separate records and make the sample record lazy/on-demand in the app's own design (CKSyncEngine) or accept it as a trade-off.

---

## 4. Provisioning, sideloading, and TestFlight

### 4.1 iCloud/CloudKit requires a paid Apple Developer Program membership

Apple's capability tables make this explicit:

- **iOS/iPadOS:** "iCloud: CloudKit" is available to **ADP** (Apple Developer Program) and **ADEP** (Enterprise Program), not to the free **Apple Developer** account tier [S23].
- **macOS:** "iCloud: CloudKit" is available to **ADP** and **Developer ID**, not to the free **Apple Developer** tier [S24].
- **App Groups** are supported for ADP and ADEP on iOS/iPadOS, ADP and Developer ID on macOS, **and** the free Apple Developer tier on both platforms [S23][S24]. App Groups alone therefore can be used with a free personal team, but they do not grant CloudKit.
- Apple's SwiftData CloudKit article says: "The iCloud capability requires an active Apple Developer account with admin permissions." [S1]
- Apple's CloudKit setup article says: "verify that your Apple Developer Program membership is active and has admin permissions" [S21].

**Free personal-team limits** (for non-CloudKit local testing only): "You can register up to 10 App IDs, which expire after 7 days. You can register up to 3 devices, which expire after 7 days. You can install up to 3 apps per device. Provisioning profiles that enable apps to be installed on a device will expire 7 days from issuance." [S25] To build and test more advanced capabilities, you must join the Apple Developer Program [S25]. TestFlight is listed as an Apple Developer Program benefit, not a free-account benefit [S25].

**Consequence for Good Dive:** all three sync options (SwiftData + CloudKit, Core Data + CloudKit, CKSyncEngine) require the CloudKit entitlement, so they cannot be tested on a device with a free personal team. Plan for a paid membership before the first device sync test.

### 4.2 Sideloading and development builds

- **iOS/iPadOS sideloading via Xcode** with a paid ADP development provisioning profile can carry the iCloud/CloudKit entitlement [S23]. A free personal team cannot [S23][S25].
- **macOS direct distribution** (Developer ID) can carry iCloud/CloudKit [S24]. A free personal team cannot [S24].
- **Container/App ID association:** the CloudKit container must be associated with the app's App ID. If not, sync logs show a permission failure such as `"Invalid bundle ID for container"` [S18]. To fix it, confirm iCloud is enabled and the container is selected for the App ID, then refresh the provisioning profile in Xcode's Signing & Capabilities (or recreate the manual profile) [S18].
- **Entitlements per target:** all targets/processes that access a CloudKit-backed store need the same appropriate CloudKit entitlement. Apple engineers at the WWDC26 SwiftData lab: "the CloudKit entitlement that's used is appropriate for all of those reading from that app group... they all need to have that same entitlement"; they recommended not giving widgets/extensions the CloudKit entitlement, and instead having the app own sync with a separate local configuration/app-group store for local sharing [S12].
- **Do not sync one store from two persistent containers/processes.** `NSPersistentCloudKitContainer` cannot have the app and an extension both syncing the same store in the same process/containers; Apple says to have the app in charge of synchronization [S18]. For a SwiftData app with widgets/extensions, this means the app should own the CloudKit-backed store (or use separate configurations/stores) [S12][S18].
- **App Groups:** on iOS/iPadOS the group identifier must begin with `group.` and be registered; on macOS, app groups can also use the `<Developer team ID>.<group name>` convention [S30]. App Groups are supported on the free tier [S23][S24], so a local app-group store can be developed without CloudKit; a CloudKit-backed app-group store still needs the paid entitlement [S12][S23].
- **Simulator limitations:** the simulator works only with the CloudKit **development** environment [S19]. Apple's CKSyncEngine sample README says `CKSyncEngine` relies on remote notifications and "Simulators cannot register for remote push notifications, so running this sample on a real device or Mac is required for this app to properly sync" [S28]. Plan device/Mac testing for sync, not just simulator.

### 4.3 TestFlight and App Store

- **TestFlight requires Apple Developer Program membership** [S25].
- **CloudKit production environment is mandatory for distribution:** "Apps in the App Store can access only the production environment" [S22]. TestFlight/App Store builds that haven't had their schema deployed fail to sync even when debug builds work [S18].
- **Deploying the schema** copies record types, fields, and indexes from development to production but not records; you need privileges to edit the production environment (team administrator or granted admin) [S22]. Production schema changes are additive: you cannot delete record types/fields, and every deployment merges additive changes [S22][S2].
- **Development vs production entitlement:** CloudKit uses the `com.apple.developer.icloud-container-environment` entitlement from the provisioning profile to choose the development or production server [S19].
- **TestFlight / App Store build still uses the same iCloud capability and App ID association** [S20][S21]. Xcode's iCloud capability registers the container with the App ID and manages provisioning [S20].

**Practical checklist for Good Dive:**

1. Enroll in the Apple Developer Program with an admin-capable account before device sync work [S1][S21][S25].
2. Create the iCloud container and enable CloudKit + Background Modes (Remote notifications) on the app target [S1][S20].
3. On iOS/iPadOS, ensure the App ID has iCloud/CloudKit enabled and the container selected; refresh provisioning after changes [S18].
4. Test sync on real devices/Mac, not only the simulator [S19][S28].
5. Initialize the development schema during development (`initializeCloudKitSchema` in SwiftData/Core Data, or just-in-time saves in CKSyncEngine) [S1][S15].
6. Before TestFlight, deploy the schema to production in CloudKit Console [S22]; repeat for every additive schema change [S2].

---

## 5. Multi-device conflicts and offline-first behavior

### 5.1 SwiftData and Core Data with CloudKit

**Conflict resolution is automatic last-writer-wins.** Apple's Core Data/CloudKit session states: "Conflict resolution is implemented automatically by NSPersistentCloudKitContainer using a last writer wins merge policy" [S6]. SwiftData uses the same container for sync [S1], so SwiftData inherits this behavior. Apple's current documentation does not describe a configurable conflict policy for SwiftData/Core Data with CloudKit, and does not document the exact granularity (per attribute vs per record) in the current pages; the WWDC19 example discusses collisions on flat attribute values and recommends modeling values as separate relationship contributions to get merge-by-accumulation behavior [S6]. **Inference:** treat it as last-writer-wins at the attribute level for practical planning, but do not build a correctness guarantee on undocumented granularity.

**Same dive imported on Mac and iPhone before sync completes.** Because CloudKit cannot enforce unique constraints [S1][S2], both devices can create their own `Dive` record for the same physical dive. LWW does not merge two different records; after sync, both records exist. Apple's guidance in TN3164 points to a "Remove duplicate data" article for avoiding duplicates [S18], and Core Data's older iCloud guide (now retired) describes the required pattern: choose a property or hash of properties as a unique ID, group/fetch duplicates, and choose a **deterministic winner** so every peer deletes the same records [S39-retired]. **Inference:** for SwiftData, the practical design is a stable `sourceDiveID` (e.g., a hash/UUID from the dive computer import) plus app-level deduplication on launch and on remote-change notifications, with a deterministic winner rule (e.g., earliest import date, then lowest UUID). Do not use `@Attribute(.unique)` or `#Unique` for this with CloudKit [S1][S9].

**UI updates after remote import.** `NSPersistentCloudKitContainer` posts `NSPersistentStoreRemoteChange` notifications and records changes in persistent history; Apple recommends consuming the history and merging relevant changes into the view context, or resetting/refetching [S37][S18]. SwiftData's `@Query` reacts to changes in the local context/store, but **not found:** a SwiftData-specific document describing how to consume remote change history for deduplication. **Inference:** if Good Dive needs reliable post-sync deduplication, an app-level "reconcile after sync" pass (or a Core Data history consumer) is safer than assuming `@Query` alone will surface every remote import event.

**Offline behavior.** Writes go to the local store first; fetches return the local store's data even when CloudKit has unsynchronized changes [S17]. Sync is scheduled by the system and can be deferred arbitrarily based on system conditions; there is no app API to control timing [S18]. An active iCloud account is required for the private database; without one, private-database access errors [S19]. **Not found:** an explicit Apple statement on whether a SwiftData `ModelContainer` with `cloudKitDatabase: .automatic` loads successfully when the user is signed out of iCloud. `ModelConfiguration(cloudKitDatabase: .none)` explicitly disables managed sync [S14]. **Inference:** design the app to function with iCloud disabled/signed out and surface sync status; don't assume sync availability.

### 5.2 CKSyncEngine + SQLite/GRDB

`CKSyncEngine` gives the app conflict errors rather than resolving them:

- When a save fails because another device changed the record, the engine delivers a `failedRecordSaves` entry with `CKError.Code.serverRecordChanged` and the server record; the app must merge the server record into local data and re-add the pending save [S26][S27].
- The engine automatically handles only transient errors such as `.notAuthenticated`, `.accountTemporarilyUnavailable`, `.networkFailure`, `.networkUnavailable`, `.requestRateLimited`, `.serviceUnavailable`, and `.zoneBusy` [S26].
- It does not handle errors requiring application-specific logic, and explicitly calls out `.serverRecordChanged` as the app's responsibility [S26].
- Apple's WWDC23 CKSyncEngine sample exercises conflict resolution by having device B save the same record after device A; the save fails with `serverRecordChanged`, and the sample's conflict code prefers the server data [S27].

**Deterministic record IDs are the key lever.** `CKRecord.ID` is a record name + zone; the app chooses it when creating records. **Inference (not a documented requirement):** if both devices derive the `CKRecord.ID` for a dive from the same stable dive identity (e.g., `sourceDiveID`), the second save collides on the same record and produces a `serverRecordChanged` conflict the app can merge, instead of creating two records. If the app lets each device generate a random UUID, the same-dive import produces duplicates just like SwiftData/Core Data. This is the main correctness advantage of controlling the sync layer for Good Dive's "same dive imported on two devices offline" scenario.

**Merging strategy choices.** The app can implement per-field merge, server-wins, local-wins, or domain-specific merge on the `serverRecord` from `serverRecordChanged` [S26][S27]. For samples, an append-only/chunked record design plus deterministic chunk keys makes most conflicts impossible; only dive metadata needs a merge rule. SQLiteData already implements a field-wise last-edit-wins strategy with per-column timestamps, not customizable [S34][S41]. Harmony does not document its conflict policy [S33].

**Offline behavior.** `CKSyncEngine` is designed to sync when conditions allow: automatic sync is delayed with no network, low power, or heavy load [S26]. Pending changes are recorded in the engine's state, and the app must persist the opaque state serialization across launches [S26]. If the user is signed out or has disabled sync, the engine stays dormant and starts syncing once an account is available [S26]. The engine emits `accountChange` events for sign-in, sign-out, and account switches; the app is responsible for deleting/replacing local data appropriately on sign-out or account switch [S26]. **Inference:** a local SQLite database written first and reconciled by `CKSyncEngine` is offline-first by construction, but the app must implement the account-change cleanup, queueing, and conflict merge that `NSPersistentCloudKitContainer` otherwise does for it.

**CKSyncEngine testing caveat.** The engine relies on remote push notifications for change delivery; the simulator cannot register for remote push, so Apple's sample requires a real device or Mac for proper sync testing [S28]. Manual `fetchChanges`/`sendChanges` calls are available [S26], but automatic delivery testing needs a device.

---

## 6. Fit for Good Dive v1

**Inference and recommendation (not an Apple statement):**

Good Dive's data splits into two very different workloads:

1. **Relational dive metadata** — dives, sites, buddies, equipment, tags; modest row counts; benefits from SwiftData/Core Data relationships and `@Query`/`@FetchRequest`.
2. **Time-series depth/pressure samples** — many values per dive, mostly append-only/immutable, rarely edited after import; read for charts and summary statistics.

Given those workloads and the "personal app, SwiftUI, macOS/iOS/iPadOS, offline-first" constraints:

- **Choose SwiftData + CloudKit if:** the v1 schema can be CloudKit-compatible from the first release (all stored properties defaulted/optional; all relationships optional with explicit inverses; no `.unique`/`#Unique`; no `.deny`; enums stored as raw strings/ints where queryable; explicit sort/order attributes), the sample payload per dive stays comfortably under the 1 MB record budget or externalizes to a `CKAsset`, and duplicate-dive reconciliation can be an app-level deterministic dedupe pass. This gives the least sync code and the most SwiftUI-native experience. Accept that conflict resolution is last-writer-wins and that schema changes after production are additive only.
- **Choose Core Data + CloudKit if:** you need iOS 13/macOS 10.15 support, CloudKit sharing, record permission checks, query generations, or more control over multiple stores/configurations, and you are willing to work with Core Data's model editor/`NSManagedObject` APIs. It uses the same sync engine and has the same CloudKit schema constraints, so it is not a way to escape unique-constraint or additive-schema limits.
- **Choose CKSyncEngine + GRDB/SQLiteData if:** you want SQLite to own the time-series tables and indexes, deterministic `CKRecord.ID` deduplication for same-dive imports, and explicit control over asset/chunk storage and conflict merge. Budget for owning the sync layer: record mapping, state serialization, account-change cleanup, background behavior, migration compatibility, and conflict tests. SQLiteData reduces the boilerplate and documents field-wise last-edit-wins plus CloudKit sharing; Harmony is a smaller CloudKit-on-GRDB layer but forbids foreign keys and requires write-through. Plain GRDB has no built-in sync at all.

**A design that minimizes the hardest risks** (inference): model each dive's samples as **append-only chunks** (a `DiveSampleChunk` entity/table with `diveID`, `chunkIndex`, and a compressed Data/asset payload), keep the dive metadata in a separate parent record, and key chunks deterministically by dive identity + chunk index. This keeps individual records small, avoids rewriting a huge sample blob on metadata edits, makes most sample records immutable, and localizes conflicts to metadata. With SwiftData, this means a child entity with a Data attribute; with CKSyncEngine, it means a `CKAsset` or Data field per chunk with a deterministic record name. Test the record-size boundary and the automatic asset externalization behavior on the actual payload before committing.

**Do not assume** that SwiftData/Core Data will deduplicate dives, that `.externalStorage` changes CloudKit transfer, that `#Unique` works with CloudKit, or that sample arrays will sync quickly on first launch. Those are the areas where the sources are silent or where the documented behavior points the other way.

---

## 7. Dead ends and open questions

1. **Maximum `CKAsset` size is not documented in current Apple docs.** `CKAsset` [S16] and `CKRecord` [S15] state the 1 MB record limit excludes assets but give no asset maximum. Archived CloudKit Web Services pages say 50 MB maximum asset file [S39] and 15 MB maximum per upload token [S39-upload]. **Unclear from current sources.** Do not design to a hard 50 MB or 15 MB ceiling without testing; keep chunk sizes well below either.
2. **`#Unique` + CloudKit has no explicit Apple compatibility statement.** Apple says unique constraints aren't supported by CloudKit [S1][S2], and `#Unique` is a unique constraint [S9], but no Apple page says "#Unique is unsupported with CloudKit." Developer reports say it doesn't work [S40]. **Inference:** treat as unsupported; verify with a test container before relying on it.
3. **Whether SwiftData Codable/array attributes automatically externalize to `CKAsset`** is not documented. SwiftData uses `NSPersistentCloudKitContainer` [S1], and Core Data externalizes large variable-length attributes [S3][S6], but Apple does not publish the SwiftData attribute-to-Core Data-attribute mapping. **Inference:** likely, but unverified; test the exact Good Dive sample attribute.
4. **Whether `@Attribute(.externalStorage)` affects CloudKit payload or record shape** is not documented. Apple's entire reference is "Stores the property's value as binary data adjacent to the model storage" [S13]. **Inference:** local layout only.
5. **LWW conflict granularity for SwiftData/Core Data** (per attribute vs per record) is not stated in current Apple docs. WWDC19 describes last-writer-wins and flat-value collisions [S6]. **Inference:** per-attribute in practice, but not a documented guarantee.
6. **`@Attribute(originalName:)` rename vs CloudKit field immutability** is not documented. Local rename is supported [S8]; CloudKit production fields cannot be modified/deleted [S2]. **Inference:** a rename creates a new CloudKit field and leaves the old one; verify by inspecting the CloudKit schema after a release.
7. **SwiftData class inheritance (iOS 26) with CloudKit** is not documented in either the SwiftData CloudKit article or the WWDC25 inheritance session [S1][S11]. **Not found.** Treat CloudKit compatibility of inheritance as unknown until tested.
8. **SwiftData custom data store + CloudKit** is not documented as automatic; Apple says the default store supports CloudKit sync [S10]. **Inference:** a custom store must implement sync (or use CKSyncEngine) itself.
9. **Migrating an already-shipped SwiftData store to CloudKit** has a reported failure mode where old-schema stores fail the CloudKit compatibility check before migration [S40]. No Apple documentation or officially stated remedy was found. **Open question:** whether staging a local-only compatible schema before enabling CloudKit is required/supported.
10. **macOS "Background Modes" requirement for SwiftData CloudKit.** SwiftData's article lists Background Modes with Remote notifications [S1]; the macOS supported capabilities table does not list a "Background modes" row, while it does list Push notifications [S24]. Xcode's iCloud setup adds Push Notifications automatically [S20]. **Unclear** exactly which macOS capability checkbox is required; verify in Xcode's macOS Signing & Capabilities UI.
11. **CloudKit per-record storage overhead and rate-limit thresholds** are not published. TN3162/TN3164 describe throttles and quota but give no per-record overhead or request-rate numbers [S38][S18]. **Not found.** Cannot calculate exact iCloud quota consumption for 100k sample records from Apple's docs.
12. **Batch limits for `NSPersistentCloudKitContainer`** are not documented in the current pages; the 250-record request limit is stated in `CKSyncEngine` docs [S26]. **Not found** for SwiftData/Core Data. **Inference:** the underlying CloudKit limit applies, but the automatic mirroring batches are opaque.
13. **Does SwiftData expose a supported way to consume remote change history for deduplication?** SwiftData's history API is documented for local history (iOS 18) [S9], but CloudKit remote-history integration is not spelled out, and no Apple document was found describing a supported post-import dedupe hook. **Open question.**
14. **Testing CKSyncEngine push delivery in simulator** is not supported [S28]; manual fetch/send may exercise logic but not the automatic path [S26]. **Practical dead end:** use a real device or Mac for end-to-end sync tests.
15. **No Apple sample or official integration exists for CKSyncEngine + GRDB.** GRDB maintainer states GRDB has no built-in sync [S31]; Harmony and SQLiteData are community libraries [S33][S34]. **Not found** in Apple docs.
16. **CloudKit Console schema deployment for SwiftData:** the development schema must be initialized via a Core Data `NSPersistentCloudKitContainer` stack in a `DEBUG` block [S1]; this is unusual and easy to miss. The exact behavior when both SwiftData and Core Data touch the same store is warned about in Apple's steps ("unload the persistent store before creating an instance of ModelContainer to avoid both frameworks attempting to sync") [S1]. Follow the sample code literally.
17. **Retired documentation:** Apple's archival "Using Core Data with iCloud" guide (including deterministic duplicate-removal code) is marked retired and is not current CloudKit guidance [S39-retired]. It is useful only as historical algorithm guidance; prefer TN3164's pointer to "Remove duplicate data" and design app-level dedupe around current APIs.

---

## Sources

All URLs retrieved 2026-12-22. Apple documentation pages carry a 2026 copyright and were read live; WWDC transcripts are from Apple's video pages.

| ID | Source |
|---|---|
| S1 | Apple, *Syncing model data across a person's devices* — https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices |
| S2 | Apple, *Creating a Core Data Model for CloudKit* — https://developer.apple.com/documentation/coredata/creating-a-core-data-model-for-cloudkit |
| S3 | Apple, *Reading CloudKit Records for Core Data* — https://developer.apple.com/documentation/coredata/reading-cloudkit-records-for-core-data |
| S4 | Apple, *Setting Up Core Data with CloudKit* — https://developer.apple.com/documentation/coredata/setting-up-core-data-with-cloudkit |
| S5 | Apple, *NSPersistentCloudKitContainer* — https://developer.apple.com/documentation/coredata/nspersistentcloudkitcontainer |
| S6 | Apple, WWDC19 session 202, *Using Core Data With CloudKit* — https://developer.apple.com/videos/play/wwdc2019/202/ |
| S7 | Apple, WWDC22 session 10120, *Evolve your Core Data schema* — https://developer.apple.com/videos/play/wwdc2022/10120/ |
| S8 | Apple, WWDC23 session 10195, *Model your schema with SwiftData* — https://developer.apple.com/videos/play/wwdc2023/10195/ |
| S9 | Apple, WWDC24 session 10137, *What's new in SwiftData* — https://developer.apple.com/videos/play/wwdc2024/10137/ |
| S10 | Apple, WWDC24 session 10138, *Create a custom data store with SwiftData* — https://developer.apple.com/videos/play/wwdc2024/10138/ |
| S11 | Apple, WWDC25 session 291, *SwiftData: Dive into inheritance and schema migration* — https://developer.apple.com/videos/play/wwdc2025/291/ |
| S12 | Apple, WWDC26 session 8017, *SwiftData Group Lab* — https://developer.apple.com/videos/play/wwdc2026/8017/ |
| S13 | Apple, *Schema.Attribute.Option* and option pages — https://developer.apple.com/documentation/swiftdata/schema/attribute/option ; `externalStorage` — https://developer.apple.com/documentation/swiftdata/schema/attribute/option/externalstorage ; `allowsCloudEncryption` — https://developer.apple.com/documentation/swiftdata/schema/attribute/option/allowscloudencryption ; `codable` — https://developer.apple.com/documentation/swiftdata/schema/attribute/option/codable ; `unique` — https://developer.apple.com/documentation/swiftdata/schema/attribute/option/unique |
| S14 | Apple, *ModelConfiguration.CloudKitDatabase* — https://developer.apple.com/documentation/swiftdata/modelconfiguration/cloudkitdatabase-swift.struct |
| S15 | Apple, *CKRecord* — https://developer.apple.com/documentation/cloudkit/ckrecord |
| S16 | Apple, *CKAsset* — https://developer.apple.com/documentation/cloudkit/ckasset |
| S17 | Apple, TN3163, *Understanding the synchronization of NSPersistentCloudKitContainer* — https://developer.apple.com/documentation/technotes/tn3163-understanding-the-synchronization-of-nspersistentcloudkitcontainer |
| S18 | Apple, TN3164, *Debugging the synchronization of NSPersistentCloudKitContainer* — https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer |
| S19 | Apple, *CKContainer* — https://developer.apple.com/documentation/cloudkit/ckcontainer |
| S20 | Apple, *Configuring iCloud services* — https://developer.apple.com/documentation/xcode/configuring-icloud-services |
| S21 | Apple, *Enabling CloudKit in Your App* — https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app |
| S22 | Apple, *Deploying an iCloud Container's Schema* — https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema |
| S23 | Apple, *Supported capabilities (iOS)* — https://developer.apple.com/help/account/reference/supported-capabilities-ios/ |
| S24 | Apple, *Supported capabilities (macOS)* — https://developer.apple.com/help/account/reference/supported-capabilities-macos/ |
| S25 | Apple, *Developer account overview* — https://developer.apple.com/help/account/basics/about-your-developer-account/ |
| S26 | Apple, *CKSyncEngine* — https://developer.apple.com/documentation/cloudkit/cksyncengine-4b4w9 |
| S27 | Apple, WWDC23 session 10188, *Sync to iCloud with CKSyncEngine* — https://developer.apple.com/videos/play/wwdc2023/10188/ |
| S28 | Apple sample, *sample-cloudkit-sync-engine* README — https://github.com/apple/sample-cloudkit-sync-engine |
| S29 | Apple, *Deciding whether CloudKit is right for your app* — https://developer.apple.com/documentation/cloudkit/deciding-whether-cloudkit-is-right-for-your-app |
| S30 | Apple, *Configuring app groups* — https://developer.apple.com/documentation/xcode/configuring-app-groups |
| S31 | Swift Forums, *Taking GRDB beyond local* (Gwendal Roué, GRDB maintainer) — https://forums.swift.org/t/taking-grdb-beyond-local/75247 |
| S32 | GRDB.swift README — https://github.com/groue/GRDB.swift |
| S33 | Harmony README and source — https://github.com/aaronpearce/Harmony |
| S34 | Point-Free, *SQLiteData documentation: Getting started with CloudKit* (v1.13.0) — https://swiftpackageindex.com/pointfreeco/sqlite-data/1.13.0/documentation/sqlitedata/cloudkitsync |
| S35 | Point-Free blog, *SQLiteData 1.0: An alternative to SwiftData with CloudKit sync and sharing* — https://www.pointfree.co/blog/posts/184-sqlitedata-1-0-an-alternative-to-swiftdata-with-cloudkit-sync-and-sharing |
| S37 | Apple, *Syncing a Core Data Store with CloudKit* — https://developer.apple.com/documentation/coredata/syncing-a-core-data-store-with-cloudkit |
| S38 | Apple, TN3162, *Understanding CloudKit throttles* — https://developer.apple.com/documentation/technotes/tn3162-understanding-cloudkit-throttles |
| S39 | Apple, *CloudKit Web Services Reference: Data Size Limits* (archived, 2016) — https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/PropertyMetrics.html |
| S39-upload | Apple, *CloudKit Web Services Reference: Uploading Assets* (archived; 15 MB upload-token file limit) — https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/UploadAssets.html |
| S39-retired | Apple, *Using the SQLite Store with iCloud* (retired documentation) — https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/UsingCoreDataWithiCloudPG/UsingSQLiteStoragewithiCloud/UsingSQLiteStoragewithiCloud.html |
| S40 | Apple Developer Forums, SwiftData tag, report "SwiftData with CloudKit failing to migrate schema" (Nov 2026; user-reported Core Data error text) — https://developer.apple.com/forums/tags/swiftdata |
| S41 | Point-Free, *New: Field-level CloudKit record merging* discussion — https://github.com/pointfreeco/sqlite-data/discussions/95 |
| S42 | Apple, *CKError.Code.quotaExceeded* — https://developer.apple.com/documentation/cloudkit/ckerror/quotaexceeded |

### Source hierarchy notes

- Apple documentation and WWDC transcripts are treated as authoritative for stated behavior and constraints.
- Apple Developer Forums threads are used only where a runtime error string or behavior is reported by a developer and Apple documentation is silent; they are labelled as reported behavior, not Apple statements.
- SQLiteData/Harmony/GRDB pages are primary sources for those libraries' own behavior, not for Apple platform behavior.
- Archived/retired Apple pages are used only where current documentation is silent (asset size limits, historical dedupe algorithm), and are labelled as archived/retired.
