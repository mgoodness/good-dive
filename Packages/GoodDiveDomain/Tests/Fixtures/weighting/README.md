# Weighting fixtures

Every JSON entry carries a primary `source` citation and a `basis` of
`manufacturer`, `physics`, or `good-dive-convention`. No numeric fixture value
is uncited. Fixture sets cover:

- `gas-densities.json` / `gas-mass.json` — SPEC §2.3 gas densities and
  `water capacity × pressure × density` gas mass (Air Liquide element densities
  at 15 °C).
- `water-type-deltas.json` / `water-brackish.json` — water density deltas
  with the ~10% lead self-displacement correction (lead 11.35 kg/L, NIST) and
  the withheld missing-body-mass / Brackish states.
- `cylinder-buoyancy-specs.json`, `backplate-buoyancy-specs.json`,
  `canister-light-buoyancy-specs.json` — manufacturer datasheet buoyancy
  values (Luxfer, Catalina, Worthington, Blue Steel/Faber, PST, Halcyon).
- `configurations.json` — representative configurations (single AL80 +
  wetsuit; doubles HP100 + drysuit/undergarment; sidemount with two
  transmitters; AL80 + wetsuit + canister light).
- `weight-checks.json` / `anchor-sets.json` — neutral/overweighted/
  underweighted standalone and dive-linked checks, legacy imported records,
  recency, pin/exclude/Override, disagreement spread and mixed water/gas sets.

## Provenance and the Brackish gap

The weighting research fact sheet (`/tmp/weighting-deltas.md`, referenced by
issue #8 §6 and SPEC §9) is not committed. Its manufacturer and physics
numbers were ported here with the primary-source URLs cited on each entry.

SPEC §2.3 fixes Fresh 1000, EN13319 1020 and Salt 1030 kg/m³ but names
Brackish without a density. No value is invented: `WaterType.brackish` has no
committed density, so a cross-water delta involving Brackish is withheld with
`unknownWaterDensity` unless the caller explicitly supplies a documented
`brackishDensityKilogramsPerCubicMetre`. The fixture cites documented regional
examples (Scubapro Aladin Square: Baltic ≈1004, Black Sea ≈1012 kg/m³; EOS-80
S=10/S=20 at 20 °C ≈1005.79/1013.36 kg/m³) and only uses 1004 when explicitly
provenanced. Exact-config Brackish anchors need no water delta and remain
numeric.
