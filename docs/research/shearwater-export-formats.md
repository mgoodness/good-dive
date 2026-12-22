# Shearwater Cloud / Desktop export formats for Peregrine TX dives

**Research ticket:** "Research Shearwater Cloud and Desktop export formats" (Good Dive v1 spec, ticket "Research Shearwater Cloud and Desktop export formats").
**Researched:** 2026-12-22.
**Question:** what export formats do Shearwater Cloud (macOS / iOS / iPadOS) and Shearwater Desktop produce for Peregrine TX dives, and how well does each preserve the data Good Dive needs?

**Versions in play at the time of research**

| Component | Version | Evidence |
| --- | --- | --- |
| Shearwater Cloud Desktop (macOS/Windows) | 2.12.10, release notes dated 2026-06-15 | [S2], [S3] (current installer URLs) |
| Shearwater Cloud (iOS/iPadOS) | 2.12.10, App Store date 2026-06-18 | App Store metadata retrieved 2026-12-22 [S10] |
| Dive Shearwater (new mobile app) | 2.0.3, release notes 2026-11-27 | [S6], [S10] |
| Shearwater Desktop (legacy) | 3.1.5, 2017-09-11, unsupported | [S1], [S19] |
| Peregrine TX firmware | 104 (manual Doc. 16004-RevC, 2024-04-23) | [S7], [S8] |

**Method and confidence labels.** Every claim below is tagged with a bracketed source. Where a claim is my inference from sources rather than an explicit statement, it is marked **inference**. A claim verified by reading a real exported file is marked **verified sample**. Sample files examined are real Shearwater Cloud exports hosted in public repositories: mostly Petrel 3, Perdix 2 and Perdix 3, plus three genuine **Peregrine TX UDDF** exports [S15], [S16]. No raw Peregrine TX `.db` or `.xml` sample was found (see [Dead ends](#dead-ends-and-open-questions)).

---

## 1. TL;DR

1. **The only documented export a Good Dive user can get from iPhone/iPadOS is the SQLite database** (`Profile → Options → Export Database`, which hands a `.db` to the OS share sheet), plus the "Export account" ZIP that contains that database [S1], [S2]. Individual XML / UDDF / CSV / DL7 / PDF exports are documented as **Desktop** features [S2].
2. **The SQLite `.db` is by far the richest and the only format that carries everything on the Good Dive list**: per-sample depth/temperature, gas mixes, mode, salinity/density, average depth and min/avg/max temperature (in `log_data.calculated_values_from_samples`, not `dive_details`), AI pressure time series, transmitter serials and labels, and a stable unique dive id (`log_data.log_id = dive_details.DiveId`) plus the device's 4-byte dive fingerprint [S12], [S13], [S14].
3. **UDDF (desktop, per dive)** is a good second source: it preserves timestamp (but see the `Z`-is-local trap), duration, max + average depth, density, temperature, gas mix, AI pressure time series with tank labels (`ref="T1"`), and the same stable dive id (`<dive id>` = `DiveId`). It loses transmitter serials and the Air/Nitrox/3GasNx sub-mode (only a proprietary `-ShearwaterDiveModeType:6-` note) [S13], [S16], [S17].
4. **Shearwater XML (desktop, per dive)** is poorer and brittle: no average depth, no salinity, no gas list, no dive-mode header, no transmitter labels/serials, no unique dive id, no per-sample CNS/GF99/ceiling; `startDate` is culture-formatted with no timezone; the file declares `encoding="utf-16"` while the bytes are ASCII [S13], [S14].
5. **CSV, CSV Summaries and DAN DL7 exist only on Desktop and their field layout is not publicly documented** in Shearwater sources; no sample was found. **PDF** is human-readable only. **FIT is not produced by any Shearwater app** — no official source mentions a FIT export; only Garmin's FIT SDK describes FIT [S2], [S18].
6. **Legacy Shearwater Desktop 3.1.5** is unsupported, predates the Peregrine TX, and its only officially documented export is a SQLite database (`File > Export Database`) for import into Shearwater Cloud [S1], [S19]. Not a practical path for Peregrine TX.
7. **Native Swift parsing is realistic with zero third-party dependencies**: system `SQLite3` + system `zlib` (gzip) + a hand-written 32-byte big-endian PNF record decoder for `.db` (and the Desktop `File Source` `.swlogdata` export, which is exactly the decompressed PNF stream [S14]); `Foundation.XMLParser` for UDDF if a desktop-export route is also supported. Details in [§6](#6-parsing-complexity-in-native-swift).

---

## 2. What each Shearwater application can export

### 2.1 Shearwater Cloud Desktop (macOS/Windows)

Official sources documenting exports:

| Export | Where it is stated | Notes |
| --- | --- | --- |
| **Shearwater XML** | Release notes 2.0.3 (2018-03-13): "Basic export support for Dan(DL7), UDDF, CSV, XML and SQLite"; 2.7.2 "XML Export support DCIEM information" [S2] | One dive per file (verified sample: root `<dive version="3">` containing one `<diveLog>` [S13], [S14]) |
| **UDDF** | 2.0.3; 2.9.0 "Added more fields and data for UDDF export"; 2.9.7 "Shearwater UDDF can now export and reimport most dive details"; 2.12.0 "Fixed UDDF Surface Pressure issue" [S2] | Files declare `version="3.2.3"`, generator `Shearwater Cloud Desktop` [S13], [S15], [S16] |
| **Database (SQLite `.db`)** | 2.0.3 (SQLite); 2.7.2 "Added Selected Dive Logs Database Exporter"; 2.10.2 "Profile options to Export Database has been added to the Desktop profile menu to match Mobile" [S2] | Whole account: FAQ "File → Export Whole Database"; FAQ also documents "File → Export Database" and "File → Import Database" [S1] |
| **DAN DL7** | 2.0.3 "Dan(DL7)" [S2] | No public field spec found (§4.6) |
| **CSV / CSV Summaries** | 2.0.3 (CSV); 2.7.2 "CSV Export support DCIEM information"; 2.8.1 "CSV Export time gap fixed"; 2.9.7 "Export dives to CSV Summaries feature"; 2.12.2 "Fixed CSV export issue where commas in numbers were breaking the CSV in other languages" [S2] | Columns not documented (§4.5) |
| **File Source** | 2.9.7: "Export selected dive logs as File Source option added. This exports the raw data that was imported into the app instead of an exported format." [S2] | Verified sample: `.swlogdata` file is the decompressed PNF byte stream, byte-for-byte identical to `log_data.data_bytes_1` after the 4-byte length + gzip [S14] |
| **PDF** | 2.9.7 PDF overhaul; print-to-PDF features documented on the Cloud PDF page [S2], [S9] | Human-readable only; no structured data |
| **Account ZIP** | FAQ: Profile → Options → hamburger → Export account → ZIP containing a sync report and the Shearwater database [S1] | Same on desktop and mobile |

The exact desktop menu text is only partly documented. The official FAQ names `File → Export Whole Database`, `File → Export Database`, and `File → Import Shearwater Database` [S1]; release notes name the feature ("Selected Dive Logs Database Exporter", "CSV Summaries", "File Source") without menu paths [S2]. The per-dive format list (XML, UDDF, DL7, CSV) comes from the 2.0.3 release note [S2] and the 2.12.10 UDDF export `generator` block [S16].

### 2.2 Shearwater Cloud Mobile (iOS/iPadOS)

Documented exports:

- **Export Database to OS sharing**: release notes 2.7.2 "Mobile: Profile Option Menu now has Export Database to OS Sharing options" [S2]. This is the `.db` SQLite file handed to the iOS share sheet.
- **Export account**: FAQ "How do I export my account on Shearwater Cloud App mobile?": "In the Shearwater app, click on profile. Click on Options. Click on the Hamburger menu in the top right. You will see Export account, which will download a ZIP file to your mobile, and you will be prompted to email the folder… Exporting your account exports a ZIP file with a sync report and your Shearwater database" [S1].
- **No other export is documented for mobile.** Every per-dive XML / UDDF / CSV / DL7 / PDF export entry in the 2.12.10 release notes is prefixed "Desktop:" or "Mac:" (e.g. "Desktop: Export dives to CSV Summaries feature", "Desktop: XML Export support DCIEM information", "Desktop: Shearwater UDDF can now export…") [S2]. The FAQ's generic sentence "You can export Shearwater dives as XML files or UDDF files" appears under "Can I manually add dives…" and does not name a platform [S1]. **Inference:** on iOS/iPadOS the practical export to Good Dive is the SQLite `.db` (directly or inside the account ZIP).
- The iOS supported-computer list includes **Peregrine TX** [S1], and the Shearwater Cloud iOS app is at 2.12.10 (2026-06-18) [S10].

**Risk: Shearwater Cloud mobile is being replaced by Dive Shearwater.** Shearwater's own page says "Shearwater Cloud will be eventually deprecated, we recommend users to use Dive Shearwater as this will be our new supported app" [S4]. The current Peregrine TX support page instructs mobile firmware updates via **Dive Shearwater** [S8]. Dive Shearwater's release notes list only "Avelo Export added" (V1.0.3) and no UDDF/XML/CSV/database export [S6]; its support FAQ says there is no UDDF **import** and says nothing about file export [S5]. **Not found:** any documented Dive Shearwater file export. **Inference:** a Good Dive iOS import strategy that depends on Shearwater's own exports is fragile; direct BLE download (separate ticket) may be the durable path.

### 2.3 Legacy Shearwater Desktop (3.1.5)

- Official status: "Shearwater Desktop app version 3.1.5 … is not supported anymore as we have migrated to our new Shearwater Cloud app. You need to switch to cloud app 2.10.2 for Mac/Windows and mobile." [S1]
- Officially documented export: **SQLite database** — "Press File > Export Database", then Shearwater Cloud "File > Import Database" [S1].
- Last release note archived: Shearwater Desktop 3.1.5, September 11, 2017, "Support for NERD 2" — it predates the Peregrine TX (2024 manual) [S19], [S7].
- Shearwater Cloud release notes 2.0.3: "Import support for Shearwater Desktop dives (swlogzp)" [S2].
- Subsurface also imports the legacy database directly: it detects `system`/`dbVersion` tables and reads `dive_info JOIN dive_logs`, plus `dive_log_records` columns including `fractionO2`, `fractionHe`, `currentCircuitSetting`, `aiSensor0_PressurePSI`, `aiSensor1_PressurePSI`, `waterTemp`, `averagePPO2`, `currentNdl`, `CNSPercent`, `decoCeiling`, `firstStopDepth`, `firstStopTime` [S12, `core/import-shearwater.cpp`, `shearwater_dive()`]. So the legacy DB was decoded SQL, not the modern `sw-pnf` blob.
- **Not found:** official Shearwater documentation of per-dive XML/CSV/DL7 export in Shearwater Desktop 3.x. A 2009 Diving Log forum thread (secondary, user report) says Shearwater Desktop 1.0 exported XML, CSV, and a database `.dat`; not relied on here.
- **Inference:** Shearwater Desktop is not a viable Peregrine TX path; its logs are imported into Cloud and then exported from Cloud.

---

## 3. Export workflows (exact user steps as documented)

### macOS — Shearwater Cloud Desktop

1. Download and run Shearwater Cloud Desktop 2.12.10 (`ShearwaterCloudInstaller_2.12.10.dmg`, from the Shearwater download page) [S1], [S3].
2. Download the dives from the Peregrine TX over Bluetooth (`Connect → Download Dives`; documented in the Peregrine TX manual §13.1) [S7].
3. For one or more dives: select the dive(s) and choose the export format (XML / UDDF / DL7 / CSV / File Source). Release notes describe a "Selected Dive Logs Database Exporter" and the "File Source" export [S2]; the FAQ names the whole-account path **File → Export Whole Database** and import **File → Import Shearwater Database** [S1].
4. For the whole database: **File → Export Whole Database** (SQLite `.db`) [S1].
5. For an account ZIP: Profile → Options → hamburger → **Export account** [S1].

### iOS / iPadOS — Shearwater Cloud Mobile

1. Shearwater Cloud iOS 2.12.10 (iPhone/iPad, iOS 13+; Peregrine TX supported) [S1], [S10].
2. Download the dives over Bluetooth from the Peregrine TX (manual §13.2) [S7].
3. **Profile → Options → Export** (release notes: "Export Database to OS Sharing options") → share/save the `.db` file to Files or straight into Good Dive [S2].
4. **Profile → Options → hamburger → Export account** → ZIP (sync report + database); the app "will download a ZIP file to your mobile, and you will be prompted to email the folder" [S1].

**Verified sample caveat:** no iOS-exported `.db` was examined; the mobile export's schema is assumed to match the macOS export because both are the same app version line (2.12.10) [S10], [S2]. **Untested.**

---

## 4. Format-by-format fidelity

### 4.1 SQLite database export (`.db`)

**Container / shape (verified sample, Shearwater Cloud Desktop 2.12.10, macOS, Perdix 3 dives)** [S13], [S14]:

- SQLite 3 file. Tables observed: `log_data`, `dive_details`, `dive_logs` (305 columns declared, 0 rows in 2.12.10), `dive_log_records` (48 columns declared, 0 rows in 2.12.10), `DeletedLogs`, `dive_site`, `SWC_TableVersion`, sync metadata tables (`SyncV3MetadataDiveLog` with `CreatedDevice`, `SyncV3MetadataDiveDetail`, `SyncV3MetadataDelete`), `StoredDiveComputer`, `CustomDiveComputer`, `IdToDiveComputer` [S13 fixtures `perdix3-deco-dive-11.db`, `perdix3-dives-1-and-8.db`].
- **The modern dive is a BLOB, not rows.** One row per dive in `log_data`; `log_id` is the key; `format = 'sw-pnf'`; `format_version = 0`; `data_bytes_1` = 4-byte little-endian uncompressed length followed by one gzip member whose output is the **Petrel Native Format (PNF)** stream of 32-byte records [S13], [S14]. `dive_logs` and `dive_log_records` are empty in every 2.12.10 export examined [S13].
- Subsurface detects this database by the table `SyncV3MetadataDiveLog` + `CreatedDevice` and imports `dive_details JOIN log_data WHERE format='sw-pnf'`, decompressing with zlib (`inflateInit2(16 + MAX_WBITS)`) and handing the PNF stream to libdivecomputer's Shearwater parser [S12, `core/file.cpp` lines 131–172; `core/import-shearwater.cpp` lines 481–621].
- `dive_details` (57 columns) holds the diver-typed logbook fields (Site, Location, Buddy, Notes, EnvironmentNotes, GasNotes, GearNotes, IssueNotes, Visibility, AirTemperature, Weather, Platform, Weight, Dress, Apparatus, ThermalComfort, Workload, Problems, Malfunctions, Symptoms, ExposureToAltitude, GNSS fields, Other1–3, TankSize), `DiveNumber`, `DiveDate`, `Depth`, `SerialNumber`, `DiveLengthTime`, `Tank1PressureStart`…`Tank4PressureEnd`, `TankProfileData` (JSON), `AverageDepth`, `AverageTemp`, `MinTemp`, `MaxTemp`, `EndGF99` [S13].
- `log_data.calculated_values_from_samples` is a JSON summary: `AverageDepth`, `AverageTemp`, `MinTemp`, `MaxTemp`, `EndGF99`, `MinNDL`, `MaxDecoObligation`, Avelo fields [S13], [S14].

**Important trap (verified in both public DB samples):** `dive_details.AverageDepth`, `AverageTemp`, `MinTemp`, `MaxTemp` are all **`0.0`** in the real exports; the populated averages/extrema are in `log_data.calculated_values_from_samples` [S13 fixtures; S14 `3.db` — all 86 rows have 0.0 in `dive_details`, while `calculated_values_from_samples` has e.g. `AverageDepth 13.04`, `AverageTemp 24.27`, `MinTemp 23`, `MaxTemp 28`]. Good Dive must read the JSON (or derive from samples), not those columns.

**Field evidence (PNF is the source of truth):**

| Good Dive field | Present in `.db`? | Where / how | Citation |
| --- | --- | --- | --- |
| Dive timestamp | Yes | `dive_details.DiveDate` (local wall-clock string) and PNF opening record 0 bytes 12–15 (epoch seconds); timezone offset is in opening record 5 bytes 26–29 (minutes, signed) with DST flag at byte 30 but its meaning is unresolved in the sources | [S13], [S11 `shearwater_predator_parser.c`], divejson db-mapping |
| Duration | Yes | `dive_details.DiveLengthTime` (seconds, string); PNF closing record 0 bytes 6–8 (24-bit big-endian seconds) | [S13], [S11 line 755–759] |
| Max depth | Yes | `dive_details.Depth`; PNF closing 0 bytes 4–5, tenths of m or ft divided by 10 | [S13], [S11 line 761–767] |
| Average depth | Yes (in JSON) | `log_data.calculated_values_from_samples.AverageDepth` (`dive_details.AverageDepth` is 0.0) | [S13], [S14] |
| Salinity / water type | Yes | PNF opening record 3 bytes 3–4 = density in kg/m³: 1000 fresh, 1020 EN13319, 1030 salt; also `TankProfileData.TankData[].Salinity`; libdivecomputer maps 1000 → fresh else salt | [S11 lines 804–810, `shearwater_predator_parser.c`], [S14 AI DB JSON], [S7 salinity settings] |
| Temperature | Yes | Per-sample PNF sample byte 14 (signed whole °C, or °F for imperial); summary in `calculated_values_from_samples` (`AverageTemp`, `MinTemp`, `MaxTemp`) | [S11 sample loop], [S13] |
| Gas mix | Yes | PNF opening 0 bytes 20–29 (10 O₂ slots) + opening 0 bytes 30–31 / opening 1 bytes 1–8 (He) + opening 4 bytes 17–18 enable mask; `TankProfileData.GasProfiles[].O2Percent/.HePercent` | [S11 `shearwater_predator_parser.c` cache], [S13], [S14] |
| Dive mode | Yes | PNF opening 4 byte 1: 0 CC, 1 OC Tec, 2 Gauge, 3 PPO2, 4 SC, 5 CC2, 6 OC Rec, 7 Freedive, 12 Avelo | [S11 `shearwater_predator_parser.c` cache], divejson db-mapping |
| AI pressures — start/end | Yes | `TankProfileData.TankData[]` has `StartPressurePSI`, `EndPressurePSI`; `dive_details.Tank1PressureStart/End`…`Tank4PressureStart/End`; PNF sample pressure words; libdivecomputer also exposes tank begin/end as `DC_FIELD_TANK` (bar) | [S14 AI DB `#86`: T1 2363.97→2060 psi, T2 2748.03→2222 psi], [S13], [S11 line 778–792] |
| AI pressures — time series | Yes | PNF sample bytes 28–29 (tank 0) and 20–21 (tank 1); extended sample `0xE1` for tanks 2–3 when logversion ≥ 13; values are 12-bit count of **2 psi** with top 4 bits transmitter battery; ≥ `0xFFF0` are status sentinels (AI off, no comms, not paired) | [S11 lines 1020–1075], [S14 AI sample verified: 0x0639 → 3186 psi ≈ 220 bar], [S13] |
| Tank serials / labels | Yes | `TankProfileData.TankData[].DiveTransmitter {TankIndex, IsOn, UnformattedSerialNumber, Name}`; PNF opening 5 (tank 0/1 serial, max, reserve), opening 6/7 (enabled, 2-char name, tank 2/3 serial, max, reserve) — verified in an AI sample: serials `245129`, `129000`, names `T1`, `T2`, max 3365, reserve 725; a real Cloud DB shows `653021`/`O2` and `830616`/`D1` | [S14 AI DB and PNF decode], [S11 lines 584–612] |
| Unique dive id | Yes | `log_data.log_id` = `dive_details.DiveId` (primary key); plus the device's 4-byte dive fingerprint at byte offset 12 of the PNF stream (libdivecomputer's fingerprint; Subsurface hashes it to a diveid, "libdivecomputer's Shearwater fingerprint, which a Bluetooth download hashes the same way") | [S13], [S12 `import-shearwater.cpp` lines 486, 604], [S11 `shearwater_petrel.c` line 128] |
| Dive-number vs dive-id split | Yes | `dive_details.DiveNumber` is the user-visible number (editable in Cloud); `log_id` is identity; the computer's own counter is PNF opening 0 bytes 2–3 | [S13], divejson db-mapping |

Extra data present in `.db` but not on the Good Dive list: CNS start/end and per-sample, GF99, ceiling, surface pressure, battery voltage, O₂ sensor millivolts, setpoint, gas time, SAC, sample interval (`sampleRateMs` in `dive_logs`; the PNF interval is opening 5 bytes 23–24 for logversion ≥ 9), firmware, model, `DeletedLogs` table [S13], [S11], [S14].

Older/other `format` tags: release notes mention `sw-predator` ("Predator dives stored as 'sw-predator' format", 2.9.3) and 2.9.0 changed the database data representation [S2]. Third-party sources also report `sw-clouddb` for older decoded dives; not independently verified here [S13 doc only].

### 4.2 UDDF (Desktop, per-dive export)

**Shape (verified sample, Shearwater Cloud Desktop 2.12.10 and 2.12.5)** [S13], [S15], [S16]:

- XML; root `<uddf version="3.2.3" xmlns="http://www.streit.cc/uddf/3.2/">`; `<generator><name>Shearwater Cloud Desktop</name>`, manufacturer id `Shearwater_Research_Inc`, `<version>2.12.10</version>` (or 2.12.5 — export app version) [S16].
- One `<dive id="…">` per file in every sample; `<divecomputer id="Peregrine TX_9FF9BEC7">` with `<name>Peregrine TX</name>`, `<model>Peregrine TX</model>`, `<serialnumber>9FF9BEC7</serialnumber>`, `<notes><para>FirmV:…</para><para>LogV:…</para></notes>` [S16], [S13].
- `gasdefinitions/mix id="OC1:21/00"` with `<o2>0.21</o2>`, `<he>0</he>`, `<maximumpo2>1</maximumpo2>`; `decomodel/buehlmann id="zhl16c"` with `gradientfactorlow/high` [S16].
- `<informationbeforedive>` holds `<divenumber>`, `<datetime>`, `<surfaceintervalbeforedive><passedtime>`, `<surfacepressure>` (Pa), `<airtemperature>` (K), `<equipmentused><link ref="…">` [S15], [S16].
- Six `<tankdata>` blocks (one per tank slot; unused slots are `0`/`0`), each `<tankpressurebegin>` / `<tankpressureend>` in **Pa** [S16], [S17 tankdata].
- `<samples>` has one `<waypoint>` per sample with `<divetime>` (s), `<depth>` (m), `<temperature>` (K), `<calculatedpo2>`, `<gradientfactor>`, `<cns>`, `<nodecotime>` (s), `<switchmix ref="OC1:21/00"/>`, `<divemode type="opencircuit"/>`, and **`<tankpressure ref="T1">` in Pa** [S16]. A Peregrine TX dive (346 waypoints) has 346 `<tankpressure ref="T1">` elements with values such as `22256284` (222.56 bar) and `2.239418E+07` (223.94 bar) [S16].
- `<informationafterdive>`: `<greatestdepth>` (m), `<diveduration>` (s), `<averagedepth>` (m), `<visibility>`, `<notes>` (Summary/Environment/Gas/Gear/Issues paragraphs), `<anysymptoms>`, `<observations><notes>` carrying `-ShearwaterDiveModeType:6-` and `-ShearwaterOCRecSubModeType:2-` [S16], [S13].
- `<tablegeneration><calculateprofile><profile id="profile_…"><density>1030</density><decomodel>zhl16c</decomodel></profile>` [S16]. Peregrine TX samples show `<density>1000</density>` (fresh) and `1030` (salt) [S15].
- `<divesite><site id="…"><name>…</name><geography><location>…</location></geography>` and the buddy as an unresolved `<link ref="Vincent"/>` [S15].

**Field fidelity (vs Good Dive list):**

| Field | UDDF (Shearwater Cloud Desktop) | Evidence |
| --- | --- | --- |
| Dive timestamp | `<datetime>` ISO 8601 with a trailing `Z`. **The `Z` is the local wall clock, not UTC**: the UDDF fixture `2026-09-08T15:18:10Z` matches `dive_details.DiveDate = 2026-09-08 15:18:10`; a Peregrine TX UDDF `2026-06-22T10:28:23Z` matches its export file name `…#132 2026-6-22 10-28-23.uddf` | [S13], [S16] |
| Duration | `<diveduration>` seconds | [S13], [S16], [S17] |
| Max depth | `<greatestdepth>` metres | [S16], [S17] |
| Average depth | `<averagedepth>` metres (matches `calculated_values_from_samples.AverageDepth`) | [S13], [S16] |
| Salinity / water type | `<tablegeneration><calculateprofile><profile><density>` kg/m³ (1000/1030 observed; 1020 per the device setting) — not on the dive itself | [S16], [S15], [S17 density] |
| Temperature | `<temperature>` per waypoint in Kelvin (e.g. `309.15`); no summary min/avg/max element | [S16], [S17 units] |
| Gas mix | `<gasdefinitions><mix>` with fractions, `<switchmix ref>` per waypoint (change of mix) | [S16], [S17] |
| Dive mode | `<divemode type="opencircuit">` (UDDF vocabulary: `apnea`, `opencircuit`, `semiclosedcircuit`, `closedcircuit`; no gauge); the device's Air/Nitrox/3GasNx/Gauge sub-mode only survives in the proprietary `<observations><notes>` markers (`-ShearwaterDiveModeType:6-`, `-ShearwaterOCRecSubModeType:2-`) | [S16], [S17 divemode] |
| AI pressures — start/end | `<tankdata><tankpressurebegin>/<tankpressureend>` per tank, in Pa (e.g. `22256284` / `4840121.5`) | [S16], [S17 tankdata] |
| AI pressures — time series | `<tankpressure ref="T1">` per waypoint in Pa (`ref` is the tank **label**, e.g. `T1`/`O2`/`D1`, taken from the transmitter name); no `<tank id>` declaration in the samples examined | [S16], [S15], [S17 tankpressure] |
| Tank serials / labels | Label only (`ref="T1"`); **no transmitter serial number** in UDDF | [S16], [S15] |
| Unique dive id | `<dive id="1588035071788880690">`, equal to `log_data.log_id` / `dive_details.DiveId` in the matching database export (`perdix3-dives-1-and-8.db`) | [S13] |

**Parsing quirks** (spec vs actual file, verified): UDDF defines SI units — Pa, K, m, s, kg/m³ [S17 units]. Shearwater Cloud Desktop writes `calculatedpo2` in **bar** (spec says Pascal: `1.27e5`) and `gradientfactor` / `gradientfactorlow/high` in **whole percent** (spec says a fraction, example `0.8`) [S16 vs S17 calculatedpo2, gradientfactor; also S13 `docs/uddf-mapping.md` "Generators this reader knows"]. In the fixture, `<calculatedpo2>0.399999976</calculatedpo2>` and `<gradientfactorlow>50</gradientfactorlow>` confirm this [S13].

### 4.3 Shearwater XML (Desktop, per-dive export)

**Shape (verified sample, 2.12.10 and other raw exports)** [S13], [S14]:

- `<dive xmlns:xsd="…" xmlns:xsi="…" version="3">` with one `<diveLog>` child; no namespace of its own [S13].
- **Encoding declaration mismatch**: header is `<?xml version="1.0" encoding="utf-16"?>` while the bytes are ASCII (verified: `file` reports "XML 1.0 document text, ASCII text"; hex begins `3c3f786d6c…`) [S13], [S14 `ai86.xml`]. A parser handed the raw bytes fails; decode as UTF-8 and fix the declaration or parse decoded text (**inference** from the bytes and standard XML behaviour; divejson's mapping states the same [S13]).
- `startDate` / `endDate` are culture-formatted, e.g. `10/26/2026 3:03:23 PM` — no timezone, no epoch [S13], [S14]. `number` is the dive number, `surfaceMins` the surface interval in minutes.
- Header has `gfMin`, `gfMax`, `decoModel`, `vpmbConservatism`, `startSurfacePressure`/`endSurfacePressure`, `startCns`/`endCns`, battery voltages, `computerSerial`, `computerModel`, `computerFirmware`, `computerSoftwareVersion`, `logVersion`, `product`, `features`, `imperialUnits`, `maxDepth`, `maxTime` [S13], [S14].
- Per sample (`<diveLogRecord>`): `currentTime` (ms), `currentDepth`, `firstStopDepth`, `ttsMins`, `averagePPO2`, `fractionO2`, `fractionHe`, `firstStopTime`, `currentNdl`, `currentCircuitSetting` (e.g. `OC/BO`, `CC/BO`), `currentCcrModeSettings`, `waterTemp`, `gasSwitchNeeded`, `externalPPO2`, `setPointType`, `circuitSwitchType`, `sensor1..3Millivolts`, `batteryVoltage`, `tank0pressurePSI`…`tank3pressurePSI`, `gasTime`, `sac`, `sad` [S13], [S14].

**Field fidelity:**

| Field | Shearwater XML | Evidence |
| --- | --- | --- |
| Dive timestamp | `startDate` culture-formatted local wall clock, no timezone; `endDate` likewise | [S13], [S14] |
| Duration | `maxTime` seconds | [S13], [S14] |
| Max depth | `maxDepth` (m or ft per `imperialUnits`) | [S13], [S14] |
| Average depth | **Absent** (not a header field; not in any sample) | [S13], [S14], [S13 `docs/shearwater-xml-mapping.md`] |
| Salinity / water type | **Absent** (no element) | [S14 `ai86.xml` tag list], [S13] |
| Temperature | `waterTemp` per sample (whole degrees, °C or °F); no min/avg/max summary | [S13], [S14] |
| Gas mix | `fractionO2` / `fractionHe` per sample (fractions, e.g. `0.21`), no gas-list element; gas switches must be derived by comparing consecutive samples | [S13], [S14], [S12 `xslt/shearwater.xslt`] |
| Dive mode | No header field; `currentCircuitSetting` per sample (`OC/BO`, `CC/BO`, …); Air/Nitrox/3GasNx/Gauge is **not** recorded | [S14], [S13] |
| AI pressures — start/end | No start/end summary; can take first/last numeric per-sample values | [S14] |
| AI pressures — time series | `tank0pressurePSI`…`tank3pressurePSI` per sample, in **PSI** (verified: `tank1pressurePSI` 2748 matches DB `Tank2PressureStart` 2748.03; `tank0pressurePSI` 2364 matches 2363.97); non-numeric strings `"AI is off"`, `"N/A"`, `"No comms for 30s"`, `"No comms for 90s +"` appear | [S14 `ai86.xml` vs `3.db`] |
| Tank serials / labels | **Absent** (no tank serial or name elements) | [S14 tag list], [S13] |
| Unique dive id | **Absent**; only `number` + `computerSerial` + `startDate` | [S13], [S14] |
| Other missing vs `.db` | no per-sample CNS, GF99 or ceiling; no gas list; no salinity; no mode in header | [S13 `docs/shearwater-xml-mapping.md`], [S14] |

Note the label trap: `tankNpressurePSI` really is PSI in the raw Shearwater export (verified), even though Subsurface's `xslt/shearwater.xslt` multiplies it by 2 when importing (`tank0pressurePSI * 2 div 14.5037738007`) [S12, lines 191–198]. That XSLT looks like a legacy bug rather than evidence of 2-psi units; do not copy it (**inference**).

### 4.4 File Source (`.swlogdata`)

- Release notes 2.9.7: "Export selected dive logs as File Source option added. This exports the raw data that was imported into the app instead of an exported format." [S2]
- **Verified sample:** a `.swlogdata` file (`sf_1593299881749981553_Petrel 3[B97F2EB9]#1 …swlogdata`, 4608 bytes) is **byte-for-byte identical** to `log_data.data_bytes_1` after the 4-byte length prefix and gzip decompression (4608 bytes = 144 × 32-byte PNF records) [S14].
- So: raw unpackaged PNF, decoded by the same PNF decoder as `.db`; no `dive_details` logbook fields, no `calculated_values_from_samples` JSON, no `log_id`. Device serial/model/firmware are in the PNF `0xFF` final record; the 4-byte fingerprint is at offset 12 [S11], [S12].
- Desktop-only ("Export selected dive logs"); per dive.
- **Inference:** useful as a raw fixture or backup, not as the primary Good Dive import (the `.db` carries the same bytes plus metadata and ids).

### 4.5 CSV and CSV Summaries

- Only existence and change notes are documented: "Basic export support for … CSV" (2.0.3); "CSV Export support DCIEM information" (2.7.2); "CSV Export time gap fixed" (2.8.1); "Export dives to CSV Summaries feature" (2.9.7); "CO2 CSV export for CCR Controller dive computers" (2.7.2); "Fixed CSV export issue where commas in numbers were breaking the CSV in other languages" (2.12.2) [S2].
- **Not found:** any official column list or sample file for the Shearwater CSV / CSV Summaries output. Could be profile rows or one row per dive; unknown from primary sources.
- **Inference:** likely unsuitable for AI time series/tank serials given the name "CSV Summaries"; treat as human/spreadsheet convenience only until a sample is obtained.

### 4.6 DAN DL7

- Shearwater Cloud Desktop has offered "Dan(DL7)" export since 2.0.3 [S2].
- **No public official specification located.** DAN's DL7 documentation is not published by Shearwater, and a primary DAN document was not found online. Third-party dive-log software vendors describe DL7 as a DAN text exchange format for Project Dive Exploration (PDE), with documentation historically distributed as a DAN Word document. No DL7 sample file was found in the searches run.
- **Inference:** avoid as a Good Dive import format: low fidelity for Shearwater-specific fields (transmitter serial/label), proprietary/unpublished layout, no test fixtures.

### 4.7 PDF

- Print-to-PDF 2.9.7 with templates, batching and font selection; documented on the Cloud PDF page [S2], [S9].
- Human-readable only; not a data interchange format. **Inference:** no use to Good Dive except optional export of Good Dive's own tables.

### 4.8 FIT — not produced by Shearwater

- Garmin's FIT protocol is "designed specifically for the storing and sharing of data that originates from sport, fitness and health devices" and is documented by the Garmin FIT SDK [S18].
- **Not found:** FIT in the Shearwater Cloud 2.12.10 release notes (searched for "FIT"), the Shearwater Cloud FAQ, the Peregrine TX manual, the Dive Shearwater release notes, or the Peregrine TX support page [S1], [S2], [S4]–[S8].
- **Conclusion:** no Shearwater export produces `.fit`. FIT is irrelevant to a Shearwater-export import path (it would only matter if Good Dive exported FIT itself, which is out of scope here).

### 4.9 Legacy Shearwater Desktop database

- SQLite; Subsurface detects it via a `system` table containing `dbVersion` and reads `dive_info JOIN dive_logs` plus `dive_log_records` (decoded rows, not PNF blobs), including AI pressure columns `aiSensor0_PressurePSI`, `aiSensor1_PressurePSI` and gas fractions per record [S12, `core/file.cpp` 131–164; `core/import-shearwater.cpp` `shearwater_dive()`].
- Official documented path is File > Export Database → Shearwater Cloud import [S1].
- **Inference:** readable with the same SQLite tooling, but since the last legacy app (2017) cannot download a Peregrine TX (2024), it only matters for migrating old dives; out of scope for Peregrine TX import.

---

## 5. Required-field fidelity matrix

Legend: ✅ present and reliable; ⚠️ present with caveats / needs work; ❌ absent or not documented; — not applicable.

| Good Dive field | `.db` (SQLite) | UDDF 3.2.3 (Desktop) | Shearwater XML (Desktop) | File Source `.swlogdata` | CSV / DL7 |
| --- | --- | --- | --- | --- | --- |
| Dive timestamp | ✅ `DiveDate` + PNF opening 0 bytes 12–15 (local wall clock) | ✅ `datetime`, but `Z` = local wall clock, not UTC | ⚠️ culture-formatted string, no TZ | ✅ PNF opening 0 bytes 12–15 | ❌ undocumented |
| Duration | ✅ `DiveLengthTime` / closing 0 | ✅ `diveduration` | ✅ `maxTime` | ✅ closing 0 | ❌ undocumented |
| Max depth | ✅ `Depth` / closing 0 | ✅ `greatestdepth` | ✅ `maxDepth` | ✅ closing 0 | ❌ undocumented |
| Average depth | ✅ `calculated_values_from_samples.AverageDepth` (⚠️ `dive_details.AverageDepth` is 0) | ✅ `averagedepth` | ❌ absent | ❌ must be computed from samples | ❌ undocumented |
| Water type / salinity | ✅ PNF opening 3 (1000/1020/1030) + `TankProfileData.Salinity` | ⚠️ `<density>` under `tablegeneration/calculateprofile`, not on the dive | ❌ absent | ✅ PNF opening 3 | ❌ undocumented |
| Temperature | ✅ per-sample + `AverageTemp`/`MinTemp`/`MaxTemp` in JSON (⚠️ detail columns 0) | ⚠️ per-waypoint Kelvin; no min/avg/max summary | ⚠️ per-sample only; no summary | ✅ per-sample | ❌ undocumented |
| Gas mix | ✅ 10 slots O₂/He + enable mask + `GasProfiles` | ✅ `gasdefinitions/mix` + `switchmix` | ⚠️ fractions per sample; no gas list | ✅ gas list | ❌ undocumented |
| Dive mode | ✅ opening 4 byte 1 (up to OC Rec vs Gauge vs Freedive) | ⚠️ `divemode` open/closed/etc. + proprietary `-ShearwaterDiveModeType` notes; no gauge vocabulary | ❌ no header mode (only `currentCircuitSetting` per sample) | ✅ opening 4 | ❌ undocumented |
| AI pressures — start/end | ✅ `TankProfileData` + `TankNPressureStart/End` + PNF | ✅ `tankdata` begin/end (Pa) | ⚠️ derive from first/last numeric sample | ✅ PNF | ❌ undocumented |
| AI pressures — time series | ✅ PNF samples (tanks 0–1) + `0xE1` (tanks 2–3) | ✅ `<tankpressure>` per waypoint (Pa) | ✅ `tankNpressurePSI` per sample (PSI) | ✅ PNF | ❌ undocumented |
| Tank serials / labels | ✅ PNF opening 5–7 + `DiveTransmitter` JSON | ⚠️ label only (`ref="T3"` etc.); no serial | ❌ absent | ✅ PNF | ❌ undocumented |
| Unique dive id | ✅ `log_id`/`DiveId`, plus PNF fingerprint at offset 12 | ✅ `<dive id>` = `DiveId` | ❌ absent (`number` + serial + date only) | ⚠️ fingerprint only (offset 12) | ❌ undocumented |
| iOS/iPadOS availability | ✅ documented mobile export | ❌ desktop only | ❌ desktop only | ❌ desktop only | ❌ desktop only |

---

## 6. Parsing complexity in native Swift

### 6.1 SQLite `.db` + PNF (primary recommendation)

**Dependencies:** system `libsqlite3` (`import SQLite3`), system `zlib` for the gzip member (`inflateInit2(16 + MAX_WBITS)`, exactly as Subsurface does [S12, `shearwater_cloud_uncompress()`]), and a small pure-Swift big-endian record decoder. No third-party packages needed.

**Steps (all verified against real exports):**

1. **Sniff** the SQLite header and check for `log_data` with `log_id`, `file_name`, `format`, `format_version`, `data_bytes_1` (and optionally `SyncV3MetadataDiveLog` + `CreatedDevice`, which Subsurface uses [S12, `core/file.cpp` 132]). Reject other SQLite files (Suunto DM4/DM5, Seac, etc.).
2. **Open a read-only connection** and harden against an untrusted file. divejson's security notes (independent, [S13 `docs/shearwater-db-mapping.md`]) recommend `PRAGMA trusted_schema=OFF`, `PRAGMA query_only=ON`, `PRAGMA quick_check`, `cell_size_check=ON`, rejecting virtual tables/views/generated columns, and bounding statement runtime via a progress handler. These are advisories, not Shearwater statements, but they are sensible for a file shared from Files/Mail.
3. **Join** `dive_details d JOIN log_data l ON d.DiveId = l.log_id WHERE l.format = 'sw-pnf'` (Subsurface uses exactly this join [S12, `import-shearwater.cpp` line 548]). Read logbook columns + `TankProfileData` (JSON) + `calculated_values_from_samples` (JSON) directly with `JSONDecoder`.
4. **Uncompress** `data_bytes_1`: read `UInt32` little-endian at offset 0 (`n`), then gunzip `blob[4...]` to exactly `n` bytes; `n` must be a multiple of 32 [S13], [S14]. (Bounds: cap `n`, e.g. Subsurface caps at 16 MiB [S12, line 481]; divejson caps at 4 MiB per log.)
5. **Walk 32-byte PNF records** (byte 0 = type): `0x10`–`0x19` opening 0–9, `0x01` dive sample, `0xE1` extended sample (tanks 2–3, logversion ≥ 13), `0x20`–`0x29` closing 0–9, `0x30` info event, `0xFF` final record (serial/model/firmware), all-zero padding skipped [S11], [S13], [S14]. Record offsets are documented in libdivecomputer [S11 `shearwater_predator_parser.c`].
6. **Required records:** opening 0–4 and closing 0 must exist; libdivecomputer errors otherwise [S11 `shearwater_predator_parser.c` cache].
7. **Identity:** `log_id` for duplicate checking against previous imports; PNF fingerprint (`bytes[12..15]` of the log) to match the same dive downloaded directly over BLE, because libdivecomputer reports that same 4-byte fingerprint for a Bluetooth download and Subsurface hashes it into a stable `diveid` [S12 line 604; S11 `shearwater_petrel.c` line 128].

**Version/sentinel traps to encode in tests:**

- Log version (`opening 4 byte 16`) drives feature availability: tank pressure from ≥ 7 (2 tanks), tank 2–3 from ≥ 13, HP CCR from ≥ 14, sample interval from opening 5 bytes 23–24 when ≥ 9, timezone offset when ≥ 9 (decoded by third-party mapping but not applied — meaning unresolved) [S11], [S13].
- Tank pressure: 12-bit value × 2 psi, top 4 bits = transmitter battery level; `0xFFFF` AI off, `0xFFFE`/`0xFFFD` no comms, `0xFFFC` transmitter not paired [S11], [S13].
- Depth: tenths of m (or tenths of ft if imperial, × 0.3048); temperature: signed whole °C with a `+102` wrap for negatives (libdivecomputer) [S11].
- Gas O₂/He are integer percent; `99/0` is not 100% [S11], [S13].
- Salinity density: 1000 fresh, 1020 EN13319, 1030 salt [S13], [S14]; device settings are Fresh / EN13319 (default) / Salt [S7].
- `dive_details.AverageDepth` etc. are 0.0; use `calculated_values_from_samples` or derive from samples [S13], [S14].
- Sample time is not stored per sample in PNF: sample index × interval (opening 5 bytes 23–24, else 10 000 ms) [S11], [S13].
- Other `log_data` blobs (`data_bytes_2`, `data_bytes_3`) exist in the fixtures (108 and 374 bytes) and their meaning is undocumented — do not rely on them [S13].

### 6.2 UDDF (second source, desktop)

**Dependencies:** `Foundation.XMLParser` (or `XMLDocument`) only. Straightforward tree walk with namespace `http://www.streit.cc/uddf/3.2/` (the XSD is 3.2.2, the file declares 3.2.3 — the namespace is the same `.../3.2/`) [S16], [S17].

**Work:** map `<dive id>`, `<divenumber>`, `<datetime>` (strip `Z`, treat as local — do not convert to UTC), `<surfaceintervalbeforedive><passedtime>`, `<surfacepressure>` (Pa), `<tankdata>` begin/end (Pa), per-waypoint depth/divetime/temperature(K)/switchmix/divemode/calculatedpo2(bar, despite spec Pascal)/gradientfactor(percent, despite spec fraction)/cns/nodecotime/tankpressure(Pa, `ref` = tank label), `<greatestdepth>`, `<diveduration>`, `<averagedepth>`, `<tablegeneration><calculateprofile><profile><density>`, `<observations><notes>` for `-ShearwaterDiveModeType:` / `-ShearwaterOCRecSubModeType:`, `<divesite>` name/location, `<notes>` paragraphs [S16], [S17]. Medium complexity; no binary parsing.

### 6.3 Shearwater XML (cheap but lossy)

**Dependencies:** `Foundation.XMLParser` only.

**Work / pitfalls:**

- Decode bytes as UTF-8 (BOM allowed) and rewrite the declared `encoding="utf-16"` to UTF-8 before parsing, or parse from a decoded string; a parser given the raw bytes rejects it [S13], [S14].
- Parse `startDate`/`endDate` culture-formatted (`10/26/2026 3:03:23 PM`) — ambiguous day/month for days ≤ 12; no timezone [S13], [S14].
- Treat `tankNpressurePSI` as a number in **PSI** (not the raw 2-psi PNF unit), with string sentinels `"AI is off"`, `"N/A"`, `"No comms for 30s"`, `"No comms for 90s +"`; `gasTime`/`sac` also carry strings [S14].
- No average depth, salinity, gas list, header mode, tank serial/label, or stable dive id: derive average depth from samples if needed, and dedupe on `(computerSerial, startDate, number)` (fragile if `startDate` is re-formatted or edited) [S13], [S14].

### 6.4 File Source `.swlogdata`

**Dependencies:** same PNF decoder as `.db` (zlib not even needed — the file is already decompressed). No metadata; no logbook fields; identity only via the fingerprint at offset 12 [S14], [S12].

### 6.5 CSV / DL7 / PDF / FIT

- CSV: no schema published; avoid. DL7: unpublished, no fixtures; avoid. PDF: not machine-readable. FIT: not emitted by Shearwater [S2], [S18].
- **Dependencies for the avoid list:** none recommended.

### 6.6 Swift dependency summary

| Format | Required system frameworks | Third-party deps | Effort |
| --- | --- | --- | --- |
| `.db` + PNF | `SQLite3`, `zlib` (gzip), Foundation | none | High (PNF decoder + schema/quirk handling), one-time |
| `.swlogdata` | Foundation | none | Medium (reuse PNF decoder) |
| UDDF | `Foundation.XMLParser` | none | Medium (units + quirks) |
| XML | `Foundation.XMLParser` | none | Low–medium, but low fidelity |
| CSV/DL7 | — | — | Not recommended (no spec/fixtures) |

---

## 7. Recommendation for Good Dive

1. **Primary import format: Shearwater Cloud SQLite database (`.db`)** — whole database, selected dives, or the account ZIP. It is the only format documented on iPhone/iPadOS (via `Profile → Options → Export Database` / OS share sheet and Export account), and it is the only format that carries every field Good Dive needs, including AI pressure time series, transmitter serials and labels, salinity, average depth, dive mode, and the stable `DiveId` [S1], [S2], [S13], [S14].
2. **Use `log_data.log_id` / `dive_details.DiveId` for duplicate detection**, and store the PNF fingerprint (bytes 12–15 of the decompressed log) too: it matches the fingerprint libdivecomputer reports for a direct Bluetooth download [S12], [S11], [S14].
3. **Read summaries from `log_data.calculated_values_from_samples`** (or compute from samples), because `dive_details.AverageDepth`/temperature columns are 0.0 in real exports [S13], [S14].
4. **Optional secondary import: Shearwater Cloud Desktop UDDF** — accept it if the user exports per-dive files from a Mac (it preserves averages, density, AI time series with tank labels, and `DiveId`), being careful about the local-wall-clock `Z`, Kelvin/Pa units, and bar/percent quirks [S16], [S17].
5. **Do not rely on Shearwater XML** for data fidelity or duplicate detection; it lacks average depth, salinity, mode, tank serials/labels and any unique id, and has an encoding/date-parsing hazard [S13], [S14].
6. **Do not build CSV/DL7/PDF/FIT importers.** No primary spec or sample exists for Shearwater's CSV/DL7; FIT is not produced; PDF is for humans [S2], [S18].
7. **Keep the PNF decoder independent of the container** so it can also read `.swlogdata` (File Source) and, if the separate BLE ticket picks that route, the raw log downloaded over CoreBluetooth (the same PNF record stream, per libdivecomputer's device download and Subsurface's comparison) [S11], [S12], [S14].
8. **Watch Dive Shearwater.** Shearwater says Shearwater Cloud "will be eventually deprecated"; Dive Shearwater currently has no documented file export and no UDDF import [S4], [S5], [S6]. Good Dive should not assume Shearwater's own database export will remain available on iOS forever; direct BLE (ticket "Research Shearwater Peregrine TX BLE protocol and Apple CoreBluetooth constraints") is the hedge.

---

## 8. Dead ends and open questions

**Dead ends**

- **No public official specification for Shearwater CSV or DAN DL7 exports.** The 2.12.10 release notes only name the formats and fixes; no column or record layout is published, and no sample CSV/DL7 export was found in the public repositories searched. A 2006 DAN DL7 document is referenced in Diving Log forum threads but was not retrieved.
- **No FIT export anywhere in Shearwater's apps.** Searched release notes, FAQs, manual, and support pages.
- **No Shearwater Desktop 3.x export documentation** beyond File > Export Database (SQLite) for migration to Cloud [S1], [S19]. A secondary forum post from 2009 describes Shearwater Desktop 1.0 XML/CSV/DAT export, but that is 15 years out of date and not a primary source.
- **No raw Peregrine TX `.db` or `.xml` sample** was found in public repositories; the `.db`/`.xml`/`.swlogdata` samples examined are Petrel 3, Perdix 2, and Perdix 3. `format` and parser are model-independent in Shearwater Cloud and libdivecomputer treats Peregrine TX as `DC_FAMILY_SHEARWATER_PETREL` model 13 [S11, `descriptor.c` 381, `shearwater_common.h` 55], but this is **inference**.
- **No iOS-exported `.db` sample** was examined; the iOS database schema is assumed to match macOS (same 2.12.10 app line) but is **untested** here [S2], [S10].

**Open questions**

1. **Does the iOS/iPadOS Shearwater Cloud database export match the macOS schema exactly?** Not stated by Shearwater. The mobile export is documented [S2] and the macOS schema is verified [S13], but no mobile-generated file was available.
2. **What can Dive Shearwater export?** Its release notes list "Avelo Export" only [S6]; the support page has no export FAQ (only "no UDDF import") [S5]. Unclear whether a CSV/UDDF/DB export exists or is planned.
3. **UDDF multi-dive export:** every UDDF file examined holds exactly one `<dive>` [S13], [S15], [S16]. The release notes mention "Mac multiple file UDDF export" (2.5.9) and "Mac: Fixed issue on multiple dive exports" (2.9.3) [S2], which suggests multi-select produces multiple single-dive files rather than one container; not stated explicitly.
4. **UDDF `divemode` for Gauge/Freedive and Subsurface's XSLT ×2 tank pressure.** Raw XML tank pressure is verified PSI [S14]; Subsurface's XSLT multiplies by 2 [S12]. Either a Subsurface bug or a variant not seen. Not resolved.
5. **XML date culture dependence and `utf-16` declaration** are observed in every sample [S13], [S14]; no Shearwater statement explains them, and whether non-US locales change the date shape (e.g. day-first) is untested.
6. **PNF tank/transmitter details for Peregrine TX specifically:** the PNF opening 5–7 serial/name/max/reserve layout is verified on an AI Perdix 2/Petrel 3 sample and decoded by libdivecomputer [S11], [S14]; a Peregrine TX `.db` decode was not available to confirm identical `TankProfileData` / transmitter fields. The Peregrine TX manual confirms up to 4 transmitters and logging of pressure, GTR and SAC [S7].
7. **Leading zeros in transmitter serials:** release notes 2.12.0 mention a fix for "transmitter serial numbers correctly, including out leading '0' characters" [S2]; how the serial is represented in `TankProfileData` vs PNF BCD for older exports is untested.
8. **What are `log_data.data_bytes_2` and `data_bytes_3`?** Present (108 and 374 bytes) in the fixtures; meaning undocumented in the sources examined [S13].
9. **Time zone:** PNF opening 5 bytes 26–29 carries a signed minute offset and byte 30 a DST flag, but no sample resolves how the flag applies; a third-party mapping marks it decoded but not applied [S13]. Safest: keep the wall-clock local time, as Shearwater's own UDDF and XML do.
10. **Shearwater Cloud deprecation timing:** "eventually deprecated" [S4]; no date found.
11. **Older database formats (`sw-clouddb`, `sw-predator`)** are mentioned in release notes (`sw-predator`) and third-party sources (`sw-clouddb`) but not documented in detail; pre-2.9.0 exports may use them [S2], [S13]. Good Dive may ignore them for a new Peregrine TX user unless importing historical data.

---

## 9. Source index

- **[S1]** Shearwater Research, "SHEARWATER CLOUD" support/FAQ page — https://shearwater.com/pages/shearwater-cloud (accessed 2026-12-22). Used for: supported computers incl. Peregrine TX, Export Database/Whole Database/Import Database, Export account desktop & mobile, Legacy Desktop 3.1.5 status, XML/UDDF sentence.
- **[S2]** Shearwater Research, "Shearwater Cloud Desktop Release Notes 2.12.10" (2026-06-15) — https://downloads.shearwater.com/swc_release_notes/desktop_pdf/Shearwater-Cloud-Desktop-Release-Notes_2.12.10.pdf. Used for: every format feature and fix quoted in §2 and §4, `sw-predator`, Mobile Export Database, UDDF/XML/CSV/DL7/SQLite/File Source history.
- **[S3]** Shearwater download manifest — https://downloads.shearwater.com/cloud_reference.json (2.12.10 `.exe`, `.dmg`, `.apk`, release-notes PDF).
- **[S4]** Shearwater Research, "Dive Shearwater" page — https://shearwater.com/pages/dive-shearwater (Cloud eventual deprecation, no UDDF import, no desktop version).
- **[S5]** Shearwater Research, "Dive Shearwater Support" — https://shearwater.com/pages/dive-shearwater-support (migration guide, no UDDF import; supported iOS list).
- **[S6]** Shearwater Research, "Dive Shearwater Release Notes" — https://shearwater.com/pages/dive-shearwater-release-notes (V1.0.1–V2.0.3; "Avelo Export added" V1.0.3; no file export listed).
- **[S7]** Shearwater Research, "Peregrine TX Manual", Doc. 16004-RevC, 2024-04-23 — https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf. Used for: 4-transmitter AI, logging of pressure/GTR/SAC, dive-log display list, 1000 h at 10 s (max 2 s log rate), salinity settings Fresh/EN13319/Salt, modes Air/Nitrox/3GasNx/Gauge, Cloud Desktop/Mobile download sections.
- **[S8]** Shearwater Research, "PEREGRINE TX Support" — https://shearwater.com/pages/peregrine-tx-support (firmware 104, current mobile app guidance).
- **[S9]** Shearwater Research, "Cloud PDF" — https://shearwater.com/pages/cloud-pdf.
- **[S10]** Apple iTunes Search API results for "Dive Shearwater" and "Shearwater Cloud" retrieved 2026-12-22: Shearwater Cloud `research.shearwater.cloud` version 2.12.10 (2026-06-18); Dive Shearwater `com.shearwater.dive` version 2.0.3 (2026-11-30).
- **[S11]** libdivecomputer, commit `2f47aea` (2026-12-18) — https://github.com/libdivecomputer/libdivecomputer: `src/shearwater_predator_parser.c` (PNF record types, cache/opening/closing, sample fields, tank pressure/status, salinity/divemode/decomodel fields, tank begin/end), `src/shearwater_petrel.c` (`buf + 12` fingerprint), `src/shearwater_common.h` (`PEREGRINE_TX 13`), `src/shearwater_common.c` (hardware 0x1712 → Peregrine TX), `src/descriptor.c` line 381, `include/libdivecomputer/parser.h` (`dc_tank_t` has no serial/name field).
- **[S12]** Subsurface, commit `e6ebf3c` (2026-12-19) — https://github.com/subsurface/subsurface: `core/file.cpp` (Shearwater / Cloud DB detection, lines 131–172), `core/import-shearwater.cpp` (`shearwater_dive()` legacy DB, `shearwater_cloud_uncompress()` 4-byte length + gzip, `shearwater_cloud_log_data()` `sw-pnf` join, fingerprint → SHA1 diveid line 604, `parse_shearwater_buffer`/`parse_shearwater_cloud_buffer`), `xslt/shearwater.xslt` (XML import mapping; tank pressure ×2 at lines 191–198), `dives/TestDiveShearwaterCloud*.db` and derivative XML.
- **[S13]** divejson-py, commit `d9f15d3` (2026-12-05) — https://github.com/divejson/divejson-py. Real reduced exports from Shearwater Cloud Desktop 2.12.10: `fixtures/shearwater_db/perdix3-deco-dive-11.db`, `perdix3-dives-1-and-8.db`; `fixtures/shearwater_xml/perdix3-deco-dive-11.xml`, `perdix3-dive-8.xml`; `fixtures/uddf/shearwater-cloud.uddf`, `shearwater-cloud-cns.uddf`; `fixtures/README.md`; `docs/shearwater-db-mapping.md`, `docs/shearwater-xml-mapping.md`, `docs/uddf-mapping.md` (independent third-party analysis, used only as corroboration).
- **[S14]** justinw3053/JuSt-DIVE, commit `3c24707` (2026-07-29) — https://github.com/justinw3053/JuSt-DIVE: `Shearwater/shearwater_2026-07-15.db` (86 real dives, 1 AI dive with transmitters `653021`/`O2`, `830616`/`D1`); `Shearwater_xml/Petrel 3[B97F2EB9]#46_2025-10-26.xml` (non-AI), `#86_2026-07-14.xml` (AI: numeric `tank0/tank1pressurePSI`, status strings); `Shearwater_source/sf_1593299881749981553_…swlogdata` (byte-identical to decompressed `data_bytes_1`).
- **[S15]** Flipez/ruby-uddf, commit `bec817c` (2025-08-24) — https://github.com/Flipez/ruby-uddf: `test_files/v323/realworld/Peregrine TX[93CBB2BB]#148_2025-06-26.uddf` and `#140_2025-03-21.uddf` (Shearwater Cloud Desktop 2.12.5, per-waypoint `tankpressure ref="T1"`, density 1000/1030, site, buddy link).
- **[S16]** Kieran2k15/reeflection, commit `ecccda2` (2026-12-13) — https://github.com/Kieran2k15/reeflection: `api/internal/dive/testdata/Peregrine TX[9FF9BEC7]#132 2026-6-22 10-28-23.uddf` (Shearwater Cloud Desktop 2.12.10, 346 waypoints with `tankpressure ref="T1"` in Pa, 6 `tankdata` blocks, density 1030, `-ShearwaterDiveModeType:6-`, averagedepth 13.9357567).
- **[S17]** UDDF 3.2.3 specification — https://streit.cc/resources/UDDF/v3.2.3/en/ (units, dive, divemode, density, tankdata, tankpressure, calculatedpo2, gradientfactor, nodecotime, diveduration, greatestdepth, averagedepth, datetime, tank). XSD copy 3.2.2 at divejson `tests/fixtures/uddf_3.2.2.xsd`.
- **[S18]** Garmin FIT SDK overview — https://developer.garmin.com/fit/overview/ (FIT purpose).
- **[S19]** Shearwater community blog, "Release Notes Shearwater Desktop 3.1.5", September 11, 2017 (archived) — https://web.archive.org/web/2024id_/https://shearwater.com/blogs/community/release-notes-shearwater-desktop-3-1-5.
