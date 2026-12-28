# Dive roles, operators and trips use Person, Operator and Trip entities

A **Dive** may record one **Dive leader** or one **Instructor** (never both), each a reference to a reusable **Person**; **Person** replaces **Teammate** as the reusable people record, and **Teammate** becomes a role a **Person** holds on a **Dive**. A **Dive** also carries an optional **Own role** (Dive leader, Instructor or Student; unset for an ordinary recreational dive) and an optional **Operator** override whose effective value is derived live from its **Trip**'s **Operator** when the Dive has none. A **Trip** is a flat reusable entity — required name, optional **Local date** start and end days, one optional **Operator**, optional location text and notes — and parent/side trips and multi-part trips are deferred.

Prior art is in [`docs/research/dive-leader-and-trip-metadata.md`](../research/dive-leader-and-trip-metadata.md). Leader models split: UDDF, Submersion, Divebase and DeepSix use reusable people with per-dive roles; Subsurface, MacDive, Diving Log and BlueDive use free text. GUE Standards v10.4 §4.1.3.1(b) requires Active Dive Leaders to log 12 dives a year "as a dive leader", so the diver's own role is recorded separately as **Own role**; GUE treats Dive Leader and Instructor as distinct roles, so one optional relationship carries the role plus the **Person**. No surveyed source inherits metadata from a trip to its dives; this deliberately deviates for **Operator** only, because a trip's operator usually applies to all its dives while a per-dive override still covers a multi-centre trip without copying one value into two places.

**Considered Options**

- Two independent optional Dive leader and Instructor fields — rejected: a Dive has at most one, and one optional relationship carrying role + **Person** cannot hold an invalid "both" state.
- Keeping **Teammate** as the reusable person record — rejected: a guide, instructor or teammate is a role, not a kind of person; the same **Person** can be a teammate on one Dive, Dive leader on another and Instructor on a third. The rename is a schema/archive migration cost.
- Separate people rosters for teammates, Dive leaders and Instructors — rejected: the same person in several roles would need duplicate records.
- Free-text Dive leader, Instructor or Operator strings — rejected: strings cannot be renamed or filtered (ADR-0007).
- Operator only on the Dive — rejected: the diver wants a trip's operator to apply to its dives. Operator only on the Trip — rejected: a multi-centre trip uses different operators; a per-Dive override handles that. Copying the Trip operator onto Dives at link time — rejected: two sources of truth drift; the effective value is derived live.
- Deriving Trip dates from member Dive starts — rejected: a Trip can exist before its dives or bracket travel days; Submersion, Diving Log, Divebase and UDDF store dates on a manual trip entity.
- Trip as a Label or an auto-grouped view — rejected: a Trip carries an operator, dates and location, which tags cannot.
- Multiple operators per Trip, parent/side trips, multi-part trips — deferred; these can be added later with optional additive fields or a Trippart entity.

**Consequences**

- The Teammate entity becomes **Person** across the domain, SwiftData store and archive; this is a breaking rename, so it takes a migration stage under ADR-0011 (and an old archive's teammates table restores as Person). ADR-0008 forbids field renames after production, so either complete the rename before the CloudKit production schema is fixed or add a new Person record and migrate values additively.
- Effective Operator is computed (Dive override ?? Trip operator), never copied at link time: changing a Trip's Operator updates every linked Dive without an override; unlinking drops the inherited value; the override survives. Filtering by Operator matches the effective value.
- One Operator per Trip and at most one Dive override in v1; **Operator type** is an optional closed enum (Dive shop / Resort / Liveaboard / Other) on the Operator, used for display and filtering only.
- A Dive belongs to at most one Trip; deleting a Trip unlinks its Dives, deleting an Operator clears Trip references and Dive overrides, and deleting a Person unlinks it from Teammates, Dive leader and Instructor. Manual Trip linking and Dive log filters by Trip, Dive leader, Instructor and Operator.
- Merge keeps the earliest Dive's values and absorbed Dives only fill blanks; split halves keep Trip, leadership, Own role and Operator override (ADR-0005). New fields are additive optional values in the archive (ADR-0011) apart from the Person rename.
- Dive type and purpose use existing **Labels**; course/certification metadata, current/swell and boat/captain/vessel are deferred (course/certification has its own ticket).
