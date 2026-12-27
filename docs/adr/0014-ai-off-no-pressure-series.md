# AI-off dives have no pressure series

A PNF opening record's `aiMode == .off` means air integration was off for the whole dive, so its per-sample `0xFFFF` pressure words are not missing readings in a series — there is no pressure series. Import stores no pressure samples and no **Pressure gaps** for such a dive, and the UI omits the pressure chart, pressure readings and derived gas-supply start/end pressure rows.

The **Gas supply** record (cylinder set and gas mix) is still kept for SCR and planning, and manual Start pressure / End pressure Overrides remain available for SCR. **Pressure gaps** are reserved for breaks in an active pressure series — no signal, not paired, out of range, or one Gas supply's AI-off sentinel while another Gas supply is active. Existing imports are normalised once at launch: sentinel readings are stripped from stored sample chunks and the record's Pressure gaps are deleted, while the immutable raw PNF and Gas supply records stay.

**Considered Options**

- Treat every `0xFFFF` sentinel as an `.aiOff` Pressure gap — rejected: a whole-dive AI-off series becomes noise gaps across the entire profile where no pressure series existed.
- Remove the Gas supply entirely on AI-off dives — rejected: the diver still needs the cylinder and gas mix for SCR and planning, and may enter pressures manually.
- Re-derive samples from raw PNF on every load — rejected: one-shot cleanup keeps stored data small and deterministic; raw PNF stays available for re-import.
