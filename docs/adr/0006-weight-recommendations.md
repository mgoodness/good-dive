# Weight recommendations come from logged checks plus computed deltas

Good Dive never recommends weight from generic charts: every **Weight recommendation** is anchored in the diver's own neutral **Weight checks** — the median of the most recent 3 for the exact **Equipment configuration** and **Water type** — and adjusted only by deltas it can source: water-type density difference over displaced volume (with the lead self-displacement correction), gas-state gas mass from cylinder capacity and gas mix, and manufacturer buoyancy specs for cylinder, backplate and light presets. Changes with no primary constant (wetsuit compression, drysuit/undergarment, camera rigs, unspecced cylinders) withhold the number and prompt for a new check instead of guessing; imported Shearwater `Weight` values are legacy records until confirmed as rated checks; values are stored canonically in kg and rounded to 1 lb / 0.5 kg for display.

**Brackish water density:** SPEC §2.3 names **Brackish** as a **Water type** but pins no numeric density. Good Dive does not invent one: an exact-configuration Brackish anchor needs no water-type delta and remains numeric, while any cross-water-type delta involving Brackish is withheld with `unknownWaterDensity` unless a documented brackish density is explicitly supplied (`brackishDensityKilogramsPerCubicMetre`). The UI prompts to log a target-water check or supply that density. Regional examples (Baltic ≈1004, Black Sea ≈1012 kg/m³) are cited in the weighting fixtures but are never assumed.

**Considered Options**

- Generic weight charts by body weight and suit thickness — rejected: the effort's weighting posture is empirical logged checks, and charts ignore individual buoyancy.
- Nearest-configuration lookup without deltas — rejected: a salt-vs-fresh or full-vs-reserve tank difference is several kilograms, and guessing there is worse than asking for a check.
- Computing every delta from physics — rejected: wetsuit compression and drysuit buoyancy have no primary per-kg constants in the sources.
