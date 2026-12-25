# Imported readings are immutable; overrides are separate

Imported AI pressure series and computer-measured dive fields are stored as immutable source data, with every user correction kept in a separate **Override** carrying its own source and time. Missing AI samples keep their sentinel reason as gaps rather than zero values, and gas-supply start/end pressures derive from the first/last valid reading unless overridden. Re-importing a dive refreshes only source-derived fields and preserves user-edited logbook fields and overrides.

**Considered Options**

- Editing imported values in place — rejected: destroys provenance and lets re-import clobber user data.
