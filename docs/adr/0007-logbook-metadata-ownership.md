# Logbook metadata is Good Dive-owned

Logbook fields (notes, site, teammates, conditions, entry, labels, **Weight carried**) are created and owned in Good Dive — BLE import carries only the computer's own data (timestamps, dive number, profile, gas, water type), so there is no vendor logbook to seed or overwrite. Measured and computer fields stay locked to the source per ADR-0003. **Dive site**, **Teammate**, and **Label** are reusable entities (rename once, updates every dive); **Entry** is a closed enum (Shore / Boat / Other), not an entity, because it has no per-item attributes.

**Considered Options**

- Seeding logbook fields from a Shearwater Cloud `.db` import — dropped along with file import; BLE has no logbook fields to seed.
- Keeping superseded gear fields (Dress, Apparatus, Weight, TankSize) as read-only imported strings — moot without `.db` import; **Equipment configuration** and **Weight check** own those concepts.
- Making Entry a reusable entity — rejected: a fixed three-value enum with no attributes needs no entity.
- Free-text buddy strings — rejected: a single team string cannot be filtered or renamed, so **Teammates** are entities like sites.
