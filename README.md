# App navigation & layout prototype (throwaway)

Primary source for the wayfinder ticket **Prototype the app navigation and platform-specific layout across macOS, iOS, and iPadOS**.

Open `prototype/app-layout.html` in a browser (no server needed). Switch variants with `?variant=A|B|C`, the bottom bar, or ←/→ keys; switch platform (macOS window / iPhone / iPad) with the top-left toggle. Screens: dive log, dive detail (profile, metadata, weight check, SCR), equipment & weighting (configurations, weight recommendation, weight-check entry, pre-dive lookup), gas plan (Minimum Gas + planning table), import (BLE + `.db` file + diagnostics), settings (units, body mass, planning SCR, sync/export).

Variants (structurally different navigation):

- **A — Sidebar / tabs**: macOS & iPad sidebar (Dive log, Equipment & weights, Gas plan, Import, Settings) with toolbar; iPhone bottom tab bar with pushed dive detail.
- **B — Hub + subnav**: home dashboard card grid (weight recommendation & pre-dive lookup hero, latest gas plan, import, recent dives); pill subnav into sections; same cards on every platform.
- **C — Three-pane workspace**: icon rail + list column + detail column + contextual inspector (weight check, recommendation, plan inputs); iPhone collapses the rail and stacks list/detail (inspector as a sheet in the real app).

All content is sample data; no persistence.
