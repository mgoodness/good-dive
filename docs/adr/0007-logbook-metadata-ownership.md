# Logbook metadata is Good Dive-owned

Logbook fields (notes, site, teammates, Dive leader, Instructor, Own role, Operator, Trip, conditions, entry, labels, **Weight carried**) are created and owned in Good Dive — BLE import carries only the computer's own data (timestamps, dive number, profile, gas, water type), so there is no vendor logbook to seed or overwrite. Measured and computer fields stay locked to the source per ADR-0003. **Dive site**, **Person**, **Operator**, **Trip**, and **Label** are reusable entities (rename once, updates every dive); **Teammate**, **Dive leader**, and **Instructor** are roles a **Person** holds on a **Dive**, not separate records. **Entry**, **Operator type**, and **Own role** are closed enums, not entities, because they have no per-item attributes. Operator inheritance from a Trip and the Trip model are recorded in ADR-0019.

**Considered Options**

- Seeding logbook fields from a Shearwater Cloud `.db` import — dropped along with file import; BLE has no logbook fields to seed.
- Keeping superseded gear fields (Dress, Apparatus, Weight, TankSize) as read-only imported strings — moot without `.db` import; **Equipment configuration** and **Weight check** own those concepts.
- Making Entry or Operator type a reusable entity — rejected: fixed value sets with no attributes need no entity.
- Free-text buddy, leader, instructor or operator strings — rejected: a single string cannot be filtered or renamed, so **Person** and **Operator** are entities like sites, with **Teammate**, **Dive leader** and **Instructor** as roles on a **Dive**.
