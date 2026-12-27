# Imported readings are immutable; overrides are separate

Imported AI pressure series and computer-measured dive fields are stored as immutable source data, with every user correction kept in a separate **Override** carrying its own source and time. When air integration is active, missing AI samples keep their sentinel reason as gaps rather than zero values; an AI-off dive has no pressure series and imports no pressure samples or Pressure gaps (ADR-0014). Gas-supply start/end pressures derive from the first/last valid reading unless overridden. Re-importing a dive refreshes only source-derived fields and preserves user-edited logbook fields and overrides.

**Drafting rule for Overrides.** Editors prefill derived or imported values (for example in-water duration, average depth and start/end pressures) so the user can see and edit them. Display rounding never turns a prefilled value into an Override: an Override is created or updated only when the user changes the value from its canonical derived/imported baseline, and clearing it reverts to the derived value. Saving an untouched prefilled value preserves the stored canonical quantity.

**User-managed gas supplies.** Gas supplies (their **Cylinder set**, primary role and existence), Transmitters and Pressure gaps are user-managed after the first import of a source identity; see ADR-0013. Re-import refreshes only source-derived Dive fields and sample chunks, preserving cylinder edits, deleted supplies and the primary-supply invariant.

**Considered Options**

- Editing imported values in place — rejected: destroys provenance and lets re-import clobber user data.
