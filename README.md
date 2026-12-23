# Gas-planning tables prototype (throwaway)

Primary source for the wayfinder ticket **Prototype the wetnotes-friendly gas planning table layout**.

Open `prototype/gas-planning-tables.html` in a browser (no server needed). Switch variants with `?variant=A|B|C`, the bottom bar, or the ←/→ keys; change unit/depth/cylinder/gas-rule/fill in the top-left controls. Use Print (Cmd/Ctrl+P) to judge each layout on paper — page size switches per variant (A: A6 portrait cards, B: A5 landscape sheet, C: A4 portrait summary).

Variants:

- **A — Wetnotes cards**: stacked A6 portrait cards, huge numbers, minimal ink.
- **B — Slate matrix**: one dense A5 landscape sheet — MG matrix + plan-number boxes + standard-gas strip.
- **C — In-app panels + print summary**: phone-sized app panels with explanations; print collapses to an A4 summary.

Sample data is generated from the settled GUE rules (CAT Minimum Gas, usable-gas rules, per-unit-system constants); cylinder table factors for AL80/HP100/LP104 come from the GUE research, other preset values are sample values.

## Variant D — chosen column set

Variants include **D — Cylinder-set planning table** (the chosen column set): given a cylinder set and fill, rows of max depth in 3 m / 10 ft increments with columns Minimum gas, Usable gas, Consumption (per 5 min), Max gas time, and Turn pressures for All usable / ½ usable / ⅓ usable.

## Notecards — the wetnotes print

`prototype/gas-planning-notecards.html` is the refined wetnotes print: multi-select cylinder sets, **one full cylinder-set table per Avery 3×5" notecard** on Avery template 5388 (5"×3" cards, 3 per US Letter portrait sheet, 1" top/bottom margins, 1.75" left/right, print at 100%). No weight recommendation card.

## Refinements

- **Fill = the cylinder's rated pressure** for all planning (no fill input/override).
- **Notecards**: no footer on the card; column headers are multi-row (stacked labels + a grouped Turn pressure super-header) so the table gets more width and larger type.
