# GUE calculations use GUE's per-unit-system conventions

Good Dive computes **SCR** and **Minimum Gas** with GUE's published formulas and constants, keeping each unit system's constants and rounding distinct instead of converting them: 20 L/min vs. 0.75 ft³/min, 40 bar vs. 500 psi, 3 m/min vs. 10 ft/min. It follows GUE's ideal-gas (linear) conversions — water capacity × bar in metric, GUE's rounded tank factor per 100 psi in Imperial — with no Z-factor, and implements only the current CAT Minimum Gas method (SOP v3.0) for open-circuit minimum-deco dives; Half+200/Half+15 bar, the pre-2017 method, cave rules and deco gas switches are out of scope for v1. Each dive and **Gas plan** pins the unit system it is evaluated in, so changing the display preference never silently recomputes a plan's numbers.

**Considered Options**

- Canonical SI with converted Imperial constants — rejected: GUE's constants are not conversions of each other (40 bar ≈ 580 psi; 20 L/min ≈ 0.71 ft³/min) and converting them breaks GUE's published outputs.
- Offering Half+200/Half+15 bar as a GUE rule — rejected: it is a non-GUE cave-stage convention, and GUE's ½ rule is `½ (fill − Minimum Gas)`.
- Adding a Z-factor / real-gas correction — rejected: GUE's SCR and Minimum Gas formulas treat gas as ideal/linear.
