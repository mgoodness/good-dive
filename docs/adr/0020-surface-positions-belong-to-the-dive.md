# Surface positions belong to the Dive, not its Dive site

Location capture (#26) adds a **Surface position** to the **Dive** model rather than writing positions back onto the **Dive site**. A **Dive** gains an ordered list of **Surface position** records — coordinates, reported horizontal accuracy, when it was recorded, an optional role (**Entry position** / **Exit position**) and a source (recorded by the diver, or derived from a **Surface track**) — while the **Dive site** keeps its own single optional **Dive site coordinates**, entered by hand or taken from the current location. A recorded **Surface position** never writes to a **Dive site**: the site is a reusable place the diver owns, and where one dive broke the surface is a fact about that dive. Capture in this increment is manual and iPhone/iPad only, on an explicit tap, under *When In Use* authorization with no background mode; the PNF decoder keeps parsing logversion ≥ 17 GNSS records but nothing surfaces them yet.

The site-versus-dive split follows the only prior art that stores both: Submersion keeps `DiveSites.latitude/longitude` independently of `dives.entry*/exit*` (`lib/core/database/tables/site_tables.dart`, `dive_tables.dart`), while MacDive's tracked locations only ever *propose* site coordinates (`ios_01_07_track.php`); Subsurface stores a position on the dive site alone (`Documentation/user-manual.txt`, §GPS). Sources checked 2026-12-29, gathered in [`docs/research/dive-location-capture.md`](../research/dive-location-capture.md).

**Considered Options**

- **Coordinates on the Dive site only** — simplest, but a boat dive's entry and exit are different points and neither is the site; it also makes the reusable place mutable by a one-off fact.
- **Recording a position automatically writes the site's coordinates** — rejected: linking a dive or capturing a fix would silently move a reusable place, and the site's position would then depend on the last dive that happened there.
- **Surfacing the PNF opening/closing GNSS records now** — rejected for this increment: the decoder already parses them (logversion ≥ 17), but the Peregrine TX reports status 0 and no real capture exists, so it would add a provenance axis (computer-reported versus user-recorded, precedence, read-only rendering) for a value that can never appear. Revisit when a GNSS-capable computer is supported.
- **Recording a Surface track now** — deferred to a follow-up ticket in the same v1 increment: it needs `UIBackgroundModes: location`, `allowsBackgroundLocationUpdates` and a day-scale recording session with its own battery and lifecycle costs. The model is shaped for it already: an ordered list with a `source` lets derivation add positions without touching the manual path.
- **A bare coordinate pair with no accuracy or timestamp** — rejected: a boat-based fix can be tens of metres out, so accuracy is displayed and worse than 100 m is flagged; the timestamp is what later lets a **Surface track** be matched to a dive by time.
- **Reverse-geocoding a fix into the site's location text** — rejected: a network call and an opinion about naming, for a field the diver owns.

**Consequences**

- Derivation from a **Surface track** fills `Entry position` and `Exit position` **null-only**, so a position the diver recorded or a computer reported is never overwritten — Submersion's `setDiveGps` rule, and its 30-minute tolerance with no interpolation across an interior hole wider than 2× tolerance, are the reference behaviour.
- No "Always" authorization is ever requested: a foreground-started stream continues in the background under *When In Use* once background updates are enabled (Apple, *Requesting authorization to use location services*).
- macOS never captures, though Core Location is available there (`requestWhenInUseAuthorization`, macOS 10.15+): a Mac's fix is wherever the laptop is, and a silently wrong position is worse than an empty field. macOS shows and edits positions.
- Location never blocks logging, import or editing; denied or restricted authorization leaves the fields empty with a one-line reason.
- Persistence is additive and optional on the **Dive**, so no SwiftData migration is needed (ADR-0008), and the archive schema version advances with the older-archive restore test of SPEC §7.3 (ADR-0011).
- UDDF can express only one `<geography>` position per `<site>` or `<trippart>` ([geography](https://www.streit.cc/resources/UDDF/v3.2.2/en/geography.html), checked 2026-12-29), so **Dive site coordinates** round-trip through #24/#25 and **Surface position**s cannot be exported in that format — a documented loss, not a defect.
- A map view of sites and positions stays a separate ticket in the v1 increment; this ADR deliberately settles no map provider.
