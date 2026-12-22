# Gas-planning tables prototype (throwaway)

Primary source for the wayfinder ticket **Prototype the wetnotes-friendly gas planning table layout**.

Open `prototype/gas-planning-tables.html` in a browser (no server needed). Switch variants with `?variant=A|B|C`, the bottom bar, or the ←/→ keys; change unit/depth/cylinder/gas-rule/fill in the top-left controls. Use Print (Cmd/Ctrl+P) to judge each layout on paper — page size switches per variant (A: A6 portrait cards, B: A5 landscape sheet, C: A4 portrait summary).

Variants:

- **A — Wetnotes cards**: stacked A6 portrait cards, huge numbers, minimal ink.
- **B — Slate matrix**: one dense A5 landscape sheet — MG matrix + plan-number boxes + standard-gas strip.
- **C — In-app panels + print summary**: phone-sized app panels with explanations; print collapses to an A4 summary.

Sample data is generated from the settled GUE rules (CAT Minimum Gas, usable-gas rules, per-unit-system constants); cylinder table factors for AL80/HP100/LP104 come from the GUE research, other preset values are sample values.
