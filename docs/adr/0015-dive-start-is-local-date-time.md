# A dive's start is a local date-time, not an instant

A **Dive start** is the clock reading where the diver was, with no time zone, and is displayed identically on every device through a fixed UTC calendar. The PNF opening timestamp is already that: seconds since 1970 on the computer's local wall clock, so the app never converts it, and a diver who forgot to change the computer's zone fixes the **Dive** by editing the **Dive start** (a logbook field, ADR-0007) with the imported value kept as the baseline. This follows Subsurface ("it's always local time"), divejson (a wall clock with an unknown instant stays a local date-time rather than inventing an offset) and libdivecomputer, which reports `DC_TIMEZONE_NONE` for every Shearwater model except Teric/Tern/Perdix 3 on logversion 9 and later. The computer-reported UTC offset is deliberately not used.

**Considered Options**

- Storing a time zone per Dive and rendering in it — rejected: a Peregrine reports no zone, the instant stays wrong when the computer's clock was never changed, and the diver's real fix is correcting the clock reading, not labelling it.
- Rendering the stored instant in the device's current zone (the previous behaviour) — rejected: it shifts every imported dive by the device's offset.

**Consequences**

- A re-import refreshes a **Dive start** only while it still equals the start previously imported from that **Source record**; a corrected start is left alone, and no "edited" flag is stored.
- Surface intervals between **Dives** logged in different zones are wrong until both are corrected; accepted, as in Subsurface.
- A zone can be added later without migrating stored values, because the stored value is the wall clock.
- Manual **Dives** created before this decision hold a real instant and shift by the device's offset once rendered through the fixed calendar; the diver corrects them with the editor, as an automatic conversion could double-apply across synced devices.
