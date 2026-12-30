# Good Dive

A personal dive logbook and gas planning app for GUE-style recreational and Fundamentals diving with the Shearwater Peregrine TX.

## Language

### Dives and records

**Dive**:
A logged dive as the user sees it — derived from one **Source record**, merged from several, or manually entered.
_Avoid_: Log, record

**Source record**:
The immutable computer-recorded dive as imported — raw samples and device fields — that derived dives reference.
_Avoid_: Raw dive, imported dive (for the internal record)

**Dive computer**:
A physical Shearwater unit identified by its serial, optionally given a user-chosen name; each **Source record** comes from exactly one.
_Avoid_: Device, computer (bare), unit

**Peripheral identifier**:
The CoreBluetooth identifier this device assigns to a **Dive computer**'s radio, mapped to the computer's serial after a successful connect and kept only on this device — never synced or archived.
_Avoid_: Device UUID, MAC address

**Preferred computer**:
The **Dive computer** the diver chose to connect to automatically when in range; a device-local setting, forgotten from the Import screen.
_Avoid_: Default device, favourite computer

**In-water window**:
The portion of a **Dive**'s samples deeper than the 0.75 m surface threshold, over which duration, average depth, temperature and SCR are computed.
_Avoid_: Bottom time

**Device duration**:
The dive time in the dive computer's closing record, distinct from the computed in-water duration.

**Dive split**:
A derived operation that cuts one **Source record** at a surface interval into two **Dives**.

**Dive merge**:
A derived operation that joins two or more **Dives** into one, re-timing and concatenating their sample streams.

**Dive deletion**:
The diver removing a **Dive** and its **Source records**, **Overrides**, **Gas supplies** and derivation records from the logbook; a hard delete with no tombstone, so a later import recreates the **Dive** if the **Dive computer** still holds it. Deleting a merged or split **Dive** removes its whole derivation group.
_Avoid_: Hide, archive, tombstone (that is the merge/split alias mechanism)

**Dive start**:
The clock reading at which a **Dive** began, as a **Local date-time**; imported from the computer and correctable by the diver.
_Avoid_: Start time, timestamp

**Dive number**:
The running count a **Dive computer** assigns to a dive, as it reported it on the **Source record**; the **Dive** carries an editable copy. Not unique: it repeats across computers, and a **Dive split** gives both halves one number.
_Avoid_: Dive ID, record ID, fingerprint (the fingerprint is the technical **Source record** identity)

**Clock sync**:
Writing the app device's current **Local date-time** to the dive computer's clock so future **Dives** record the correct **Dive start**; automatic at the start of an import when the Settings toggle is on (SPEC §4.3); there is no standalone action.
_Avoid_: Time sync, set time, correct clock

**Local date-time**:
A date and time of day with no time zone, shown identically wherever it is viewed.
_Avoid_: Instant, UTC time

**Local date**:
A calendar day with no time of day and no time zone, shown identically wherever it is viewed.
_Avoid_: Date (bare), day (bare)

### Metadata

**Dive site**:
A reusable named place where a dive happens: a name, optional location text, and optional coordinates.
_Avoid_: Location (for the entity), spot

**Person**:
A reusable person in the logbook: a name plus optional notes, referenced by a **Dive** as a **Teammate**, **Dive leader** or **Instructor**.
_Avoid_: Teammate (for the reusable record), buddy, contact

**Teammate**:
A **Person** who dives with the diver on a **Dive**; a **Dive** references zero or more.
_Avoid_: Buddy, partner, team member

**Dive leader**:
The **Person** who led or guided a **Dive**; optional, and a **Dive** has at most one of **Dive leader** or **Instructor**.
_Avoid_: Guide, divemaster, leader (bare)

**Instructor**:
The **Person** who taught a **Dive**, such as on a course dive; optional, and a **Dive** has at most one of **Dive leader** or **Instructor**.
_Avoid_: Teacher, course leader

**Own role**:
The part the diver logging the **Dive** played — **Dive leader**, **Instructor** or Student; unset for an ordinary recreational dive.
_Avoid_: Diver role, my role

**Operator**:
A reusable business that ran or hosted a **Dive** or **Trip** — a dive shop, resort, liveaboard or other operator — with a name, an optional **Operator type**, optional location text and notes. A **Trip** or **Dive** references one; a **Dive** with none of its own takes its **Trip**'s **Operator**.
_Avoid_: Dive centre, dive base, shop (bare)

**Operator type**:
The kind of **Operator** — Dive shop, Resort, Liveaboard or Other; optional.
_Avoid_: Operator category, business type

**Trip**:
A reusable grouping of **Dives** with a required name, optional start and end **Local date**s, an optional **Operator**, optional location text and notes; a **Dive** belongs to at most one **Trip**.
_Avoid_: Excursion, group

**Label**:
A flat, user-defined classification tag applied to **Dives** for filtering and querying.
_Avoid_: Tag

**Reusable metadata record**:
A **Dive site**, **Person**, **Operator**, **Trip** or **Label** — a user-owned record created in Good Dive, referenced by id from **Dives**, and listed by name wherever the app offers one for selection.
_Avoid_: Metadata record (bare), entity

**Entry**:
How a dive entered the water — Shore, Boat, or Other.
_Avoid_: Platform, mode

### Location

**Surface position**:
A point on the water's surface associated with a **Dive**, recorded by the diver or derived from a **Surface track**: coordinates, the reported horizontal accuracy, and when it was recorded. It is the only position a **Dive** can carry, because a fix needs the sky.
_Avoid_: GPS point, fix, waypoint, location

**Entry position**:
The **Surface position** where a **Dive** entered the water; optional, at most one per **Dive**.
_Avoid_: Start point, entry GPS

**Exit position**:
The **Surface position** where a **Dive** ended; optional, at most one per **Dive**.
_Avoid_: End point, exit GPS

**Surface track**:
A recorded series of **Surface position**s across a diving day, from which **Entry position**s and **Exit position**s are derived by their timestamps; no link to a **Dive** is stored.
_Avoid_: GPS track, route, path

**Dive site coordinates**:
The optional single position naming where a **Dive site** is, entered by hand or taken from the current location; a **Dive site** never takes its position from a **Dive**'s **Surface position**.
_Avoid_: Site GPS, spot position

### Imported dives

**Gas supply**:
A breathing-gas source used on a dive — a single cylinder, a doubles set, or a stage — carrying its own **Cylinder set** and, when air integration was active, pressure series.
_Avoid_: Tank, cylinder (when meaning the supply as a whole)

**Transmitter**:
A Shearwater Swift air-integration sender, identified by its six-digit serial and paired to a dive computer tank slot (T1–T4), that feeds one pressure series into a **Gas supply**.
_Avoid_: Tank, sensor

**Pressure gap**:
A break in an active pressure series where a **Transmitter** was expected but sent no reading — out of range, no signal, not paired, or one **Gas supply**'s AI off while another is active — preserved with its reason and never interpolated. AI off for the whole dive has no pressure series and therefore no Pressure gap.
_Avoid_: Pressure dropout, missing pressure

**Override**:
A user-entered value that takes precedence over an imported or derived value while the original is preserved.
_Avoid_: Edit, correction

### Cylinders and gas

**Cylinder**:
A physical gas cylinder with a **Water capacity**, a rated pressure and a **Nominal gas volume**.
_Avoid_: Tank

**Water capacity**:
The internal volume of a **Cylinder** — shown in litres in metric (e.g. 12 L, AL80 11.1 L).
_Avoid_: Tank size (in imperial), cylinder volume

**Nominal gas volume**:
The gas volume a **Cylinder** holds at its rated pressure — shown in cubic feet in imperial (e.g. AL80 80 ft³, HP100 100 ft³); metric presets derive it from water capacity × rated pressure.
_Avoid_: Water capacity, tank size (for water capacity)

**Cylinder set**:
A **Cylinder** and its count — a single or a doubles set — together with its valve/manifold configuration, as a unit of gas capacity and cylinder-assembly buoyancy/weight.
_Avoid_: Twinset, doubles (as the type name)

**Default cylinder**:
The **Cylinder** preset and single/doubles count the diver explicitly configures in Settings for new **Gas supplies**, new **Equipment configurations**, and the **Gas plan** picker. Until explicitly chosen, new Gas supplies and Equipment configurations use the 12 L single fallback while the Gas plan keeps its unit-based default (metric D12 (24 L), imperial AL80).
_Avoid_: Preferred tank, usual cylinder

**Gas mix**:
A breathing-gas composition given as O₂/He percentages, optionally carrying a named preset such as NX32.
_Avoid_: Gas (when meaning composition)

**Triox**:
A GUE helium-based breathing gas with at least 21% O₂ and some helium — e.g. 30/30, 21/35.
_Avoid_: Helitrox

**GUE tank factor**:
GUE's Imperial conversion of cylinder pressure to gas volume, in ft³ per 100 psi.
_Avoid_: Factor

### Consumption and planning

**SCR**:
Surface consumption rate — the volume of gas a diver consumes per minute at the surface.
_Avoid_: SAC, RMV

**Planning SCR**:
The per-diver **SCR** a **Gas plan** is calculated with: a GUE default, an aggregate of recent dives, or an **Override**.

**Minimum Gas**:
The reserve required for two divers sharing gas to ascend from a dive's max depth to the next gas source.
_Avoid_: Rock Bottom, MGR

**Usable gas**:
Starting fill minus **Minimum Gas**, of which all, half, or one third may be used according to the **Gas rule**.
_Avoid_: Reserve

**Gas rule**:
The share of **Usable gas** a plan may consume — All usable, Half usable, or Thirds.
_Avoid_: Reserve rule

**Average depth**:
The mean depth of a dive or plan segment over its exposure window.

**Ascent average depth**:
The **Minimum Gas** term `A` — the arithmetic mean of max depth and the next gas source in ATA, not a dive's **Average depth**.
_Avoid_: Average depth (for this term)

**Gas plan**:
A pre-dive plan of segments, depths, times, **Planning SCR**, **Gas rule**, **Minimum Gas**, and turn pressures.
_Avoid_: Dive plan

### Weighting

**Equipment configuration**:
A named reusable set of gear components — **Cylinder set**, **Exposure suit**, **Rig**, and **Accessory** items — attached to dives and **Weight checks**.
_Avoid_: Kit, setup, profile

**Exposure suit**:
A wetsuit, specified by thickness, or a drysuit with its undergarment.
_Avoid_: Suit

**Rig**:
The diver's backplate, BCD, wing, and harness configuration.
_Avoid_: BCD (for the whole rig)

**Accessory**:
An optional buoyancy-affecting gear item such as a canister light or camera.
_Avoid_: Gear

**Water type**:
The water density class in which a dive or **Weight check** takes place — Fresh, EN13319, Salt, or Brackish.
_Avoid_: Salinity (for this concept)

**Weight carried**:
The total weight a diver carried on a **Dive**, recorded as logbook metadata with optional distribution and a **Water type**; not a **Weight check**.
_Avoid_: Ballast, weighting (for this record)

**Weight check**:
A logged observation of the weight in an **Equipment configuration** and **Water type**, its distribution and tank gas state, and the resulting buoyancy outcome: neutral, overweighted, or underweighted by an amount. Separate from **Weight carried**, which records what was worn on a Dive without a buoyancy outcome.
_Avoid_: Weight log, weight test

**Distribution bucket**:
One of the three places weight is placed on the diver — ditchable, backplate / P-weight, trim pockets — whose masses make up the distribution of a **Weight check** or **Weight carried**.
_Avoid_: Slot, pocket (for the general concept)

**Anchor check**:
A neutral **Weight check** whose configuration and water type feed a **Weight recommendation**.
_Avoid_: Baseline

**Weight recommendation**:
The suggested total weight for an **Equipment configuration** and **Water type**, derived from **Anchor checks** plus computed deltas for water type, gas state, and known component changes.
_Avoid_: Chart, weight chart
