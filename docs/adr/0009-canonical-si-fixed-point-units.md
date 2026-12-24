# Canonical SI fixed-point units with preserved source values

Good Dive stores canonical SI values as fixed-point integers — depth in millimetres, pressure in millibar, temperature in 0.01 °C, volume in millilitres, mass in grams — converted through one tested `UnitConversion` module using exact factors (1 psi = 0.0689475729 bar, 1 ft = 0.3048 m, 1 lb = 0.45359237 kg), so floating-point drift cannot creep in across platforms or devices. Alongside canonical values it preserves the raw imported values in their native units with the source-unit flag, and user-entered values with the unit they were entered in. Display converts canonical to the user's preference and rounds for display only; changing the unit preference never rewrites a stored value, and GUE plan constants stay pinned to the plan's unit system (ADR-0004).

**Considered Options**

- Storing `Double` values in SI — rejected: binary floating-point round-trips risk drift and cross-device comparison noise.
- Storing only the entered unit and converting on read — rejected: every computation would depend on each record's unit, and the GUE constant pinning already needs a canonical base.
