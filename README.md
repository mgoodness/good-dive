# App navigation & layout prototype (throwaway)

Primary source for the wayfinder ticket **Prototype the app navigation and platform-specific layout across macOS, iOS, and iPadOS**.

Open `prototype/app-layout.html` in a browser (no server needed). Switch variants with `?variant=A|B|C`, the bottom bar, or ←/→ keys; switch platform (macOS window / iPhone / iPad) with the top-left toggle. Screens: dive log, dive detail (profile, metadata, weight check, SCR), equipment & weighting (configurations, weight recommendation, weight-check entry, pre-dive lookup), gas plan (Minimum Gas + planning table), import (BLE + diagnostics), settings (units, body mass, planning SCR, sync/export).

Variants (structurally different navigation):

- **A — Sidebar / tabs**: macOS & iPad sidebar (Dive log, Equipment & weights, Gas plan, Import, Settings) with toolbar; iPhone bottom tab bar with pushed dive detail.
- **B — Hub + subnav**: home dashboard card grid (weight recommendation & pre-dive lookup hero, latest gas plan, import, recent dives); pill subnav into sections; same cards on every platform.
- **C — Three-pane workspace**: icon rail + list column + detail column + contextual inspector (weight check, recommendation, plan inputs); iPhone collapses the rail and stacks list/detail (inspector as a sheet in the real app).

All content is sample data; no persistence.

## Outcome — Variant A chosen (sidebar / tabs), iPad mini supported

Variant A is the chosen navigation/layout structure. iPad mini (744 pt portrait / 1133 pt landscape) is a supported target: on widths below ~900 pt the sidebar collapses to a 72 pt icon rail so content keeps its width; both orientations supported. iPhone uses the bottom tab bar; macOS keeps the full sidebar + toolbar.

## Gas plan screen prototype

`prototype/gas-plan-screen.html` explores the Gas plan screen inside chosen Variant A, with three variants (?variant=1|2|3): plan list + print-notecards sheet; table-first with inline cylinder-set checkboxes; card studio with live 3×5 notecard preview. Multi-select cylinder sets → one full cylinder-set table per Avery 5388 notecard; no weight recommendation print output.

BLE-only import: the Import screen shows the Bluetooth import flow, summary and local diagnostics — no Shearwater `.db` file import.
