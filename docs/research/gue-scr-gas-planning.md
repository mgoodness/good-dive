# GUE SCR formula and gas-planning table conventions

**Good Dive v1 — wayfinder research**
Researched 2026-12-22. Primary sources only, with explicit flags where a GUE document is only available through a third-party copy.

**Question:** What are the exact GUE (Global Underwater Explorers) formulas and standard conventions, in Imperial and Metric units, for Surface Consumption Rate (SCR) calculation and gas-planning tables covering recreational/Fundamentals and doubles diving?

**Short answer:** GUE defines SCR as gas volume consumed per minute at the surface and computes it as `volume consumed ÷ (time of exposure × average depth in ATA)`, converting pressure to gas volume with water capacity × pressure (metric) or by GUE tank factors in ft³ per 100 psi (imperial, doubles double the factor). GUE's current Minimum Gas method is the **CAT** formula (`C × A × T`: 2 divers' consumption × average ascent pressure × ascent time at 3 m/min / 10 ft/min plus 1 minute), with a 500 psi / 40 bar floor. GUE uses thirds, halves, or all of *usable gas* (fill − minimum gas), with a special Cave 1 rule of 1/3 of 2/3. "Half+200"/"Half+15 bar" is **not** a GUE rule. GUE's standard recreational gas is 32% nitrox, not EAN36.

---

## Quick reference (implementation summary)

| Item | Metric (GUE) | Imperial (GUE) | Source |
|---|---|---|---|
| SCR definition | volume of gas consumed per minute at the surface (L/min) | same, in ft³/min | [S7] p. 47; [S8] card 19 |
| SCR formula | `SCR = (ΔP ÷ ΔT) × (1 ÷ D_ATA) × V_cyl` = free litres ÷ (time × ATA) | `SCR = gas volume used ÷ (time × ATA)`, where `ft³ = Δpsi ÷ 100 × tank factor` | [S7] p. 47; [S8] cards 17, 20, 21; [S5] pp. 121–122 |
| Typical SCR used for planning | **20 L/min** per diver | **0.75 ft³/min** per diver | [S7] p. 47; [S8] card 22; [S9]; [S12] |
| Tank conversion | free litres = bar × water capacity (L); doubles add water capacities | ft³ = psi ÷ 100 × tank factor; tank factor = (rated volume ÷ rated pressure) × 100; doubles = 2 × single factor | [S7] p. 49; [S5] pp. 122, 126 (Table 11.1); [S12]; [S8] card 33 |
| Minimum Gas formula | `MG = C × A × T` | `MG = C × A × T` | [S2] p. 9; [S8] card 25 |
| Minimum Gas C | 2 divers × 20 L/min = **40 L/min** | 2 divers × 0.75 ft³/min = **1.5 ft³/min** | [S8] cards 25, 27, 34; [S2] p. 9 |
| Minimum Gas A | `(max depth ATA + 1 ATA) ÷ 2` (minimum-deco dive); `(max depth ATA + first gas switch ATA) ÷ 2` (deco dive) | same in ATA; for minimum-deco dives: `(max depth ÷ 33 + 1 + 1) ÷ 2` | [S2] p. 9; [S8] card 28; [S9] |
| Minimum Gas T | `max depth ÷ 3 m/min + 1 min` (no safety stop) | `max depth ÷ 10 ft/min + 1 min` (no safety stop) | [S2] p. 9; [S8] card 29; [S9] |
| Minimum Gas floor | never below **40 bar** | never below **500 psi** | [S7] p. 51 n. 5; [S8] card 31 |
| Usable gas | `fill − minimum gas`; then 1/3, 1/2, or all of that remainder | same | [S7] p. 51 |
| Turn pressure | fill − usable share; pressures in 10 bar steps | fill − usable share; pressures rounded down to 100 psi / divisible-by-3 fill | [S7] pp. 57–58; [S5] pp. 123–127 |
| Cave 1 reserve | reserve 1/3 of total, then 1/3 of the remaining 2/3 is usable for penetration | same; minimum start volume 100 ft³ | [S1] §3.2.10.4; [S2] p. 9; [S3] p. 6 |
| Cave 2 reserve | max 1/3 of total gas supply for penetration; minimum start 140 ft³/4000 L | same | [S1] §3.2.11.4 |

> **Two different meanings of "average depth" (do not conflate):**
> 1. **Bottom-gas consumption / SCR measurement:** the average depth of the diver's exposure window (from a fixed-depth swim or an averaging computer/watch) — [S5] p. 121; [S7] p. 47.
> 2. **Minimum Gas A:** the average *pressure of the ascent* — arithmetic mean of max depth (or first gas switch) and the next gas source / surface — [S2] p. 9; [S8] card 28. This is *not* the dive's average depth.

---

## Source ledger

**Primary GUE-published documents (official host unless noted):**

- **[S1]** GUE, *General Training Standards, Policies, and Procedures*, Version 10.4 (© 2026 GUE), 162 pp. https://www.gue.com/files/Standards_and_Procedures/GUE-Standards-v10.4.pdf (downloaded 2026-12-22; v9, v9.2, v10.1 also public on gue.com).
- **[S2]** GUE, *Standard Operating Procedures*, Version 3.0 (© 2017 GUE), member/student-only on gue.com. Verbatim text mirrored at https://pdfcoffee.com/gue-sopsv30-pdf-free.html (pp. 5, 9, 28). Also confirmed by GUE instructor trainer Mer (Wet Rocks Diving) that SOP v3.0 was released February 2017 and is member-only: https://www.wetrocksdiving.com/?p=4013 [S20].
- **[S3]** GUE, *Standard Operating Procedures*, Version 1.0 (© 2011 GUE, by Dan MacKay), 8 pp.; copy at https://telagakura.net/web/resources/training/guesop.pdf (p. 6, "Gas Planning – Cave 1").
- **[S4]** GUE, *Procedural Changes August 2005* ("Gas Management – Minimum Gas Nomenclature"), https://www.gue.com/files/aug2005changes.pdf.
- **[S5]** Jarrod Jablonski, *Getting Clear on the Basics: The Fundamentals of Technical Diving*, GUE, © 2000, 2001; PDF copy at http://www.amnesy.it/images/Pagine%20Membri/Narkosub%20Web/Downloads/MANUALI/DIR/DIR-%20Jablonski-Fundamentals%20of%20Technichal%20Diving%20(Eng).pdf. Quoted by printed page: p. 27 (ideal vs real gas), pp. 121–127 (Ch. 11 Managing Breathing Gas Supplies, incl. Table 11.1 p. 126), p. 113 (Tables 10.1 and 10.2 standard mixes), pp. 21–36 (nitrox, incl. NOAA Nitrox I/II and NDL/EAD tables). *Copy, not a gue.com host.*
- **[S6]** Jarrod Jablonski, *Doing It Right: The Fundamentals of Better Diving*, GUE; PDF copy at https://www.divetable.eu/77_rest.pdf. Edition/year not printed in the extracted text. Quoted by chapter/section: Ch. 3 "Gas Management" (p. 37), Ch. 6 "Cylinders"/"Choosing A Cylinder" (pp. 104–112), Ch. 10 "Diving Beyond the Range of One's Gas Mixture" (p. 164). *Copy, not a gue.com host.*
- **[S7]** GUE Fundamentals course download, *Supplemental Reading & Worksheets* (contents list "Surface Consumption Rate — By Bob Sherwood"; "Gas management"; "Gas planning"), pp. 46–60. Third-party verbatim copy "Fundies Book2" at https://studylib.net/doc/8722770/fundies-book2. Edition/date not stated; the method (9 m/min ascent, 30 L/min per-diver stressed SCR, minimum-deco stops) matches the **pre-2017** method, before SOP v3.0 introduced CAT with a 3 m/min / 10 ft/min linear ascent [S2] p. 28. *Copy of member-only GUE course material.*
- **[S8]** "GUE – Fundamentals – Gas Management & Buoyancy" flashcard deck (Cliff Lewis), 34 cards, https://www.brainscape.com/flashcards/gue-fundamentals-gas-management-buoyancy-10076011/packs/17966793 — verbatim GUE Fundamentals course-material Q&A (cards 17–34 quoted below). *Third-party copy.*
- **[S9]** Richard Lundgren (GUE Board member and Instructor Trainer), "The Thought Process Behind GUE's CCR Configuration", InDEPTH (GUE's online magazine), 2020-01-02, https://indepthmag.com/the-thinking-behind-gues-closed-circuit-rebreather-configuration/.
- **[S10]** Richard Walker (GUE instructor evaluator), "Standard Gases: The Simplicity of Everyone Singing the Same Song", InDEPTH, 2021-11-29, https://indepthmag.com/standard-gases-the-advantages-of-having-everyone-singing-the-same-song/ (table image https://indepthmag.com/wp-content/uploads/2021/12/Table.jpg).
- **[S11]** Fan Ping, "Plan The Shoot, Shoot The Plan", InDEPTH, 2022-09-16, https://indepthmag.com/plan-the-shoot-and-shoot-the-plan/.
- **[S12]** Delia Milliron, "Battlefield Calculations", © 2004 (author described as former GUE instructor on ScubaBoard; paper describes GUE tank factors and GUE SCR practice), copy at https://scubaboard.com/community/attachments/battlefieldcalculationsdeliamilliron-pdf.94374/. *Copy; not a gue.com host.*
- **[S13]** GUE Store, "Gas Management Program (for Windows)", https://www.gue.com/store/software/gas-management-program-windows.
- **[S14]** GUE Store, "DecoPlanner 4", https://www.gue.com/store/software/decoplanner-4.
- **[S15]** GUE, "Standards and Procedures" landing page, https://www.gue.com/diver-training/standards-and-procedures; GUE public course pages: Fundamentals https://www.gue.com/diver-training/explore-gue-courses/foundational/fundamentals, Rec 1 https://www.gue.com/diver-training/explore-gue-courses/recreational/rec-1, Diver Training equipment section https://www.gue.com/diver-training#equipment. (Checked: no tank-size list, no gas formula on these pages.)
- **[S16]** "GUE Fundamentals Class Preparation Guide" / "About These Materials Read Me" (GUE Fundamentals course download contents: Workbook, Worksheets, Supplemental Reading articles, and a Minimum Deco Table for dive planning), copy at https://www.scribd.com/document/849358167/About-These-Materials-Read-Me. *Third-party uploaded copy of GUE course material.*
- **[S24]** Rich Walker, "Rules of Thumb 2: Further Mysteries of Ratio Deco Revealed", InDEPTH, 2021-06-02, https://indepthmag.com/rules-of-thumb-2-further-mysteries-of-ratio-deco-revealed/ — uses 21/35 or 18/45 bottom gas, nitrox 50% switched at 21 m/70 ft, and GUE's default 20/85 gradient factors.

**Secondary corroboration only (not used as the basis for any number unless stated):**

- **[S17]** Scuba Scribbles, "How to Calculate SAC Rate" (2025-01-20), https://www.scubascribbles.com/how-to-calculate-sac-rate/ — quotes "1-Surface-Consumption-Imperial.pdf" used in GUE Fundamentals: "GUE considers a good SAC rate to be anything below 0.75 ft3/min and anything above 1.0 ft3/min to be poor."
- **[S18]** GUE Fundamentals class notes (botai.ee, updated 2024-07-09), https://botai.ee/archives/fundamentals — student notes reproducing the CAT formula, an MGR table and SCR table (no affiliation stated).
- **[S19]** ScubaBoard, "CAT calculation for GUE Fundies" (2017), https://scubaboard.com/community/threads/cat-calculation-for-gue-fundies.542191/ and "DIR-GUE – Min gas (MGR) table?" (2021), https://scubaboard.com/community/threads/min-gas-mgr-table.608919/ — posts by GUE instructors (e.g. rjack321, C Dub); commentary only.
- **[S20]** Mer (GUE instructor trainer), "Updated GUE Minimum Gas Method", Wet Rocks Diving, 2017-04-18, https://www.wetrocksdiving.com/?p=4013 — confirms SOP v3.0 was released February 2017 and is member-only on gue.com. (Also cited inline under [S2].)
- **[S21]** Anton van Rosmalen & Robert Leenen, "GUE Gasmanagement" (Dutch), https://www.frogkick.nl/files/gue_gasmanagement.pdf — community worked-example tables (secondary; old method).
- **[S22]** Wikipedia, "Scuba gas planning" and "Glossary of underwater diving terminology: H–O" (Half+15 bar / Half+200), which cite Steve Lewis, "Stage-bottle logic" (2017), https://decodoppler.wordpress.com/2017/03/08/stage-bottle-logic/ — used only to establish that Half+200 is a cave-stage convention from outside GUE.
- **[S23]** UTD, *Gas planning worksheet 2020*, https://utdscubadiving.com/wp-content/uploads/UTD-Gas-planning-worksheet-2020.pdf — used only to distinguish UTD's Rock Bottom from GUE's CAT.

---

## 1. Definitions and naming

### 1.1 SCR vs SAC vs RMV

- GUE Fundamentals calls the surface-referenced consumption **SCR (Surface Consumption Rate)**: "The volume of gas consumed in 1 minute whilst at the surface" ([S8] card 19), and notes it "is also sometimes known as surface air consumption (SAC)" ([S7] p. 47).
- GUE's 2001 technical textbook uses **SAC rate** / **RMV** ("respiratory per minute volume") and describes establishing "a baseline consumption rate that is calculated at a constant depth … usually 10 minutes" or by "average depth of a particular dive" ([S5] p. 121).
- GUE's *Doing It Right* treats "gas" as the general term (air, nitrox, or trimix) ([S6] Ch. 3 "Gas Management", p. 37). For the product, **SCR** is the label used in GUE Fundamentals and in the current SOP minimum-gas section.

### 1.2 "Rock bottom" → "Minimum Gas" (2005)

- GUE's August 2005 procedural change: "Historically this quantity has been known as 'rock bottom'. Going forward GUE will refer to this volume as 'minimum gas'; this nomenclature more accurately reflects the concept of a reserve volume." It defines the requirement as "a supply of breathing gas sufficient to surface from max depth/distance while sharing gas with an out of gas diver" ([S4]).
- Current GUE standards (v10.4 §2.2(c), p. 13): "All open-circuit dives must be terminated when any member of the team reaches 'minimum gas'; this requires that each diver carry a supply that allows two divers sharing gas to reach the surface or another breathable gas supply. All rebreather dives must be terminated when any member of the team reaches 'bailout minimum gas'…" ([S1]).
- **Inference:** "Rock Bottom" and "Minimum Gas" are synonyms in GUE usage; the newer term is preferred, but GUE course materials and even current third-party material still use "MGR" (minimum gas reserve) and "rock bottom".

---

## 2. SCR: formula, cylinder conversion, measurement

### 2.1 Metric formula (stated)

GUE Fundamentals (metric) gives ("Surface Consumption Rate", Bob Sherwood):

> `SCR = (ΔP ÷ ΔT) × (1 ÷ D_ATA) × V_cyl`
> — equivalently, free litres consumed ÷ (time × average depth in ATA)

Worked example: "Consider a diver wearing a single 12 L cylinder. The diver uses 100 bar in 20 minutes while swimming at 20 m."
- `100 bar ÷ 20 min = 5 bar/min` at depth;
- `5 bar ÷ 3 ata = 1.666 bar/min` at the surface;
- `1.666 bar/min × 12 L = 20 L/min` ([S7] p. 47).

Also stated: `Volume needed = Time × SCR × Depth in ATA`; `Pressure needed = Volume needed ÷ Tank volume` ([S7] p. 50). And `Time = (bar × tank volume) ÷ (SCR × depth ATA)`; `Time = L ÷ (SCR × depth ATA)` ([S7] p. 52). Depth in ATA is `depth(m) ÷ 10 + 1` ([S5] p. 122; [S18]).

### 2.2 Imperial formula (stated)

GUE's imperial conversion uses a **tank factor** ("GUE factor"): ft³ per 100 psi.

- GUE Fundamentals flashcards: "Cylinder Pressure (PSI) / 100 × TF = Gas Volume (FT3)" ([S8] card 17); e.g. AL80 TF 2.5: `2000 psi ÷ 100 × 2.5 = 50 ft³` ([S8] card 17).
- `SCR = volume consumed ÷ (time of consumption × average depth in ATA)`: 2500 psi in 30 min at 60 ft on an AL80 → `2500 ÷ 100 × 2.5 = 62.5 ft³`; `62.5 ÷ (30 × 3) = 0.69 ft³/min` ([S8] card 21).
- The same example in metric (135 bar in 30 min at 20 m on 12 L) gives `135 × 12 = 1620 L`; `1620 ÷ (30 × 3) = 18 L/min` ([S18], restating the GUE Fundamentals example; cf. [S8] card 21).
- GUE's 2001 textbook gives the same computation with an AL80: `80 ft³ ÷ 3000 psi = 0.027 ft³/psi`; 12.5 psi at the surface × 0.027 = 0.33 ft³ ([S5] p. 122). Note this uses 80 ft³/3000 psi, whereas Milliron uses ~77 ft³/3000 psi → 2.5 ft³/100 psi ([S12]); see §7.

### 2.3 Single tank vs doubles conversion

**Metric (stated):**
- "Rated tank capacities are given in liters (L) at atmospheric pressure (1 atm or 1 bar). For example, double 12L tanks hold 2 × 12 = 24L per bar of fill pressure. Filled to 200 bar, then, they contain 4800 L of gas" ([S12]).
- GUE Fundamentals: "one can calculate the liters of 50 bar in a 12 L as follows: 50 bar × 12 L = 600 L"; "1200 L ÷ 12 L = 100 bar" ([S7] p. 49).
- GUE's *Getting Clear*: "an 11L cylinder will hold 11L of water. These measurements are not dependent on pressure" ([S5] p. 122).

**Imperial (stated):**
- GUE Factor = `ft³/100 psi`, "rounded to the nearest whole number (tank size/rated pressure × 100 psi)" — Table 11.1 is for **twin tank configurations** and says "Divide by 2 for single" ([S5] p. 126). Values printed in the 2001 edition:

| Twin cylinder (as printed) | Rated pressure | Twin GUE Factor | Single (÷2) |
|---|---:|---:|---:|
| HP80 | 3500 psi | 5 | 2.5 |
| HP100 | 3500 psi | 6 | 3 |
| HP120 | 3500 psi | 7 | 3.5 |
| LP80 | 2640 psi | 6 | 3 |
| LP95 | 2640 psi | 7 | 3.5 |
| LP104 | 2640 psi | 8 | 4 |
| LP121 | 2640 psi | 9 | 4.5 |

([S5] p. 126, Table 11.1; printed cylinder labels and pressures are as in the 2001 book. Modern HP cylinders are commonly rated 3442 psi; applying GUE's formula to 3442 psi gives HP100 = 2.9 single / 5.8 twin, which rounds to the same 3 / 6.)

- AL80: Milliron gives "an Al 80 holds approximately 77 cf at its rated pressure of 3000 psi. Its GUE tank factor is … 2.5 cf per 100 psi" ([S12]); GUE Fundamentals flashcards use TF 2.5 single, 5.0 double ([S8] cards 17, 33). Double 2000 psi → `2000 ÷ 100 × 5 = 100 ft³` ([S8] card 33).
- Double LP104: "GUE tank factor 8 cf per 100 psi" ([S12], confirming Table 11.1).

**Stated doubles rule for minimum gas:** "Shown below is the minimum gas (bar) for single tank divers. [Double tank divers should halve the listed pressure.]" ([S7] p. 51). This is the same statement as "double the tank factor" / "double the water capacity": the same gas volume produces half the pressure reading in identical doubles.

**Not printed in the reviewed GUE sources:** a GUE factor for LP85, HP130, or other modern cylinders. Applying GUE's own formula (rounded to nearest whole number) gives LP85 = 3.2 → 3 single / 6.4 → 6 twin; HP130 at 3442 psi = 3.78 → 4 / 7.55 → 8 ([S5] formula, **inference**).

### 2.4 Compressibility / Z-factor handling

- **Stated:** GUE explicitly treats breathing gas as an ideal/linear gas for planning: "we imagine that each additional 100psi (6.8 bar) is the same amount of gas at any pressure in our cylinder. In reality, however, this quantity becomes less as the tank fills with gas. Beyond the tank's rated pressure, molecular action increases the measured pressure with less actual gas supply. These ideal gas laws (as opposed to real gas laws) are an example of the manner in which we simplify 'reality' for the ease of measurement." ([S5] p. 27).
- **Not found:** any Z-factor, compressibility table, or real-gas correction in GUE's SCR formulas, tank-factor tables, or minimum-gas formula ([S5] pp. 121–127; [S7] pp. 47–60; [S8] cards 17–34; [S2] p. 9; [S1]).
- **Stated:** GUE's gas-blending software *does* use real gas laws: "Do you not have the time to do continuous blending calculations or using real gas laws in your head? GMP will do the math for you" ([S13]). GMP is built into DecoPlanner 4 ([S13], [S14]).
- **Inference for Good Dive:** follow GUE's planning formulas with linear conversion (ideal gas): `free litres = bar × water capacity`; `ft³ = psi ÷ 100 × tank factor`. Do not add a Z-factor to SCR or minimum-gas calculations; if a "real gas" blend calculator is ever added, treat it as a separate blending feature.

### 2.5 Average-depth and time basis

**Measuring SCR (stated):**
- "The most accurate way to calculate your working SCR is to swim at a fixed depth for a fixed period of time or to use a meter to calculate the average depth for a given period of time" ([S7] p. 47).
- GUE's 2001 textbook: stay "at a constant depth for a fixed time, usually 10 minutes" or "calculate (or estimate) the average depth of a particular dive and measure gas consumption over time." It warns: "Average depth estimates can be less accurate as they approximate the average depth in a multilevel profile (unless, where available, calculations are done with an averaging meter/watch)" ([S5] p. 121).
- **Time basis for SCR:** "time of exposure" over which the pressure drop was measured ([S7] p. 47) / "time of consumption" ([S8] card 20). GUE does not define a separate "runtime vs bottom time" rule for the SCR formula; the measured window and average depth must cover the same interval. **Inference:** if pressure readings span descent-to-ascent, the time is total elapsed exposure and the average depth is the mean depth over that same window; if measured at a fixed depth, the time is the fixed sample time.
- **GUE planning form:** SCR is called "working" or "deco" SCR depending on the activity; "Divers need to know their working and deco SCR" ([S7] p. 47).

**Planning gas for a segment (stated):**
- `Volume needed = Time × SCR × Depth in ATA`; `Pressure needed = Volume needed ÷ Tank volume` ([S7] p. 50). Time is the segment's planned time at that depth, and depth is the segment's planned average depth (or a conservative depth — see below).
- GUE's Fundamentals minimum-gas example uses the dive's **maximum depth** conservatively: "24 m average depth, so use 30 m (round up to be conservative)" and "The rounding accounts for the fact that the team may, in fact, be slightly deeper when encountering a problem. Therefore, it is best to be conservative and round to the max depth of the dive and to allow some leeway during the planning." ([S7] pp. 52, footnote 6).
- **Minimum Gas average depth is different:** "A stands for average depth (between maximum depth and the surface for minimum decompression dives, or maximum depth and the first gas switch depth for decompression dives)" ([S2] p. 9). GUE Fundamentals flashcards: "Take the maximum depth in meters / feet, halve it and then convert it to atmospheres" ([S8] card 28). That equals `(max depth ATA + 1 ATA) ÷ 2` for minimum-deco dives ([S8] card 25; [S18]).
- **Runtime in cave/tech plans (stated example):** GUE's published cave-photography dive plan uses GUE EDGE with "Exposure: Max depth … average depth …; 20 min on DPV to jump … turn at 100 min. Total runtime 180 min" and a second plan with "Total runtime: 70 min" and gas checkpoints "260 bar to start, 170 bar to finish shot 1, 80 bar to finish shot 2" ([S11]). GUE's deco planning uses DecoPlanner with Bühlmann 20/85 gradient factors and tracks unadjusted decompression profiles ([S1] §2.1.4(j), p. 12).

### 2.6 Typical values, thresholds, team conventions

- **Default planning SCR:** 20 L/min (metric) or 0.75 ft³/min (imperial) per diver ([S9]; [S7] p. 47; [S8] card 22; [S12] "An average surface consumption rate (SCR) for a working diver … is 0.75 cf per minute (20 L per minute)").
- **Why:** GUE Fundamentals card: "20l/min or 0.75cuft/min - used because it is an appropriate average for divers with good foundational skills and because we don't always know the individual SCRs for our team" ([S8] card 22).
- **Conservatism:** "Use 0.75cuft/minute as a reasonable average, but add conservatism where factors (such as stress or cold) require. Then double the figure to account for 2 divers sharing" ([S8] card 27). A GUE instructor on ScubaBoard describes 0.75 as "at MINIMUM" ([S19]); that is instructor commentary, not a GUE document.
- **Thresholds (metric, stated):** "A SCR between 12 and 15 is considered good. A SCR between 15 and 20 is considered average. A SCR rate between 20 and 25 is considered poor" (L/min) ([S7] p. 47).
- **Thresholds (imperial, secondary quote of GUE worksheet):** "GUE considers a good SAC rate to be anything below 0.75 ft3/min and anything above 1.0 ft3/min to be poor" (quoted from GUE Fundamentals "1-Surface-Consumption-Imperial.pdf" by [S17]). The imperial PDF itself was not publicly retrievable; the metric thresholds are primary.
- **Team convention (stated):**
  - Minimum gas is sized for **two divers sharing one supply**, not for the team's pooled gas: "each diver carry a supply that allows two divers sharing gas to reach the surface…" ([S1] §2.2(c)).
  - "The whole team must start their ascent to the surface" when any diver reaches minimum gas ([S8] card 24; [S1] §2.2(c)).
  - For gas matching, "The team agrees on a common volume of usable gas and that no one can use more than this volume. This usable volume is based upon the diver with the least amount of gas" ([S5] p. 123); "Divers in a team must reserve sufficient gas to account for differences in gas consumption; this ensures that the diver with the greatest consumption can be brought to the starting point with the supply of gas reserved in a team members cylinders" ([S7] p. 57).
  - GUE's DPV academic topics explicitly list "Gas planning, gas matching, and gas management" ([S1] §3.1.13.6(h), p. 52); Cave 1/2 standards say "normal gas matching rules still apply for similar/dissimilar tank configurations" ([S2] p. 9; [S3] p. 6).
- **Unclear from the sources:** what to do when team members have *different measured SCRs* for minimum gas. GUE's materials use a common team SCR (default 0.75/20) and gas matching by volume; no GUE document reviewed says "use the highest team member's SCR" for C. That would be a conservative **inference**, not a stated GUE rule.

---

## 3. Minimum Gas (CAT / rock bottom)

### 3.1 The current GUE formula (CAT) — stated

GUE SOP v3.0 (2017), "Gas Planning — Open Water":

> "Any time a dive team is planning a dive in an open water environment, the team should reserve enough gas to safely manage an out-of-gas (OOG) scenario. This amount, known as minimum gas, is the amount of gas required for two divers to ascend from the bottom to the first available gas source. Minimum gas is calculated using the CAT formula, where:
> - **C** stands for consumption for 2 divers (except when planning rebreather dives).
> - **A** stands for average depth (between maximum depth and the surface for minimum decompression dives, or maximum depth and the first gas switch depth for decompression dives)
> - **T** stands for time (needed to travel between the maximum depth and the next available gas source at 3 m/min or 10 ft/min).
> Further planning will depend on environmental conditions and the type of the dive. Depending on these factors, planning can be based on all usable, half usable, or one third usable gas rules." ([S2] p. 9)

SOP v3.0 Change Log (Feb 2017): "The use of the CAT Formula, a simplified method of memorizing the gas planning steps" and "an ascent is to be calculated based on a linear ascent speed of 3 m/min or 10 ft/min. This rate should provide sufficient reserves for a team that is sharing gas and unable to maintain a normal ascent rate of 9 m/min or 30 ft/min." ([S2] p. 28).

### 3.2 Constants and exact inputs

| Input | Value / derivation | Source |
|---|---|---|
| C (2 divers) | `2 × 20 L/min = 40 L/min` metric; `2 × 0.75 ft³/min = 1.5 ft³/min` imperial | [S8] cards 25, 27, 34; [S2] p. 9 |
| Per-diver SCR | 20 L/min or 0.75 ft³/min default; add conservatism for stress/cold | [S9]; [S8] card 27; [S7] p. 47 |
| A (min-deco dive) | `(max depth ATA + 1 ATA) ÷ 2` = `max depth/20 + 1` metric; `max depth/66 + 1` imperial | [S2] p. 9; [S8] card 28; [S18] |
| A (deco dive) | `(max depth ATA + first gas switch ATA) ÷ 2` | [S2] p. 9 |
| T | `depth ÷ 3 m/min + 1 min` metric; `depth ÷ 10 ft/min + 1 min` imperial | [S8] card 29; [S7] p. 50 (1 minute to deal with emergency); [S18] |
| Ascent rate in formula | 3 m/min or 10 ft/min linear, all the way to surface / first gas source | [S2] pp. 9, 28 |
| Problem-solving allowance | +1 minute before ascent | [S8] card 29; [S7] p. 50; [S9] (for BMG: "One minute should be added for the adverse event") |
| Gas switch allowance | +1 minute (BMG / deco gas switch) | [S9] |
| Safety stop | Not included in CAT | [S2] p. 9 (T is travel only); [S8] card 25 (T = 10'/min + 1 minute) |
| Floor | Never below 40 bar (metric); never below 500 psi (imperial) | [S7] p. 51 n. 5; [S8] card 31 |

**Stated definition of T vs "+1 minute":** SOP v3.0 defines T as "time (needed to travel between the maximum depth and the next available gas source at 3 m/min or 10 ft/min)" and does not explicitly mention the extra problem-solving minute in that sentence ([S2] p. 9). GUE Fundamentals course material explicitly adds it: "T=10'/min ascent + 1 minute for emergency" and "Use 10 feet/minute as an ascent rate, but also add at least 1 minute to share gas prior to starting the ascent" ([S8] cards 25, 29). For BMG the GUE InDEPTH article states: "One minute should be added for the adverse event (the bailout) and one minute additionally for performing the gas switch" ([S9]). **Conclusion:** for open-circuit Minimum Gas, use `T = depth/ascent rate + 1 min`; for a rebreather BMG or a switch to a deco gas, add the extra switch minute (and any deco time before the switch, [S9]).

### 3.3 Worked examples

**Metric, single 12 L, 30 m (GUE Fundamentals method/table):**
- `MG volume ≈ 1200 L`; `1200 L ÷ 12 L = 100 bar`; `1200 L ÷ 15 L = 80 bar` ([S7] p. 50).
- CAT derivation (derived from [S2]/[S8]): `C = 40 L/min`, `A = (4 + 1)/2 = 2.5 ATA`, `T = 30/3 + 1 = 11 min` → `40 × 2.5 × 11 = 1100 L` → in 12 L = 91.7 bar → round up to **100 bar**.
- GUE course-notes MGR table (2024, secondary): 30 m → 1100 L / 12 L → 100 bar; 20 m → 640 L → 60 bar; 10 m → 300 L → 40 bar (floor) ([S18]).

**Imperial, single AL80, 100 ft (GUE Fundamentals flashcard worked answer):**
- `C = 2 × 0.75 = 1.5 ft³/min`
- `A = (100 ft ÷ 33 + 1 + 1) ÷ 2 ≈ 2.5 ATA` (card says 100 ft = 5 ATA, 5/2 = 2.5)
- `T = 1 min + 100 ft ÷ 10 ft/min = 11 min`
- `MG = 1.5 × 2.5 × 11 = 41.25 ft³`
- `41.25 ft³ ÷ 2.5 × 100 = 1650 psi` ([S8] card 34)
- Using exact AL80 volume (77.4 ft³ at 3000 psi) instead of the rounded 2.5 factor would give `41.25 ÷ 77.4 × 3000 ≈ 1599 psi` (≈1600 psi); this is a rounding difference discussed in §7.

**Imperial, 80 ft, single AL80 (student-notes example, secondary):**
- `A = ((80 ÷ 2) ÷ 33) + 1 = 2.2 ATA`; `T = 80/10 + 1 = 9 min`; `MG = 1.5 × 2.2 × 9 = 29.7 ft³`; `29.7 ÷ 2.5 × 100 ≈ 1188 psi` (≈1200 psi) ([S18]).

**Doubles:**
- GUE Fundamentals rule: "Double tank divers should halve the listed pressure" ([S7] p. 51). Example: 30 m minimum gas for a single 12 L is 100 bar; for double 12 L it is **50 bar** (same 1200 L over 24 L). In imperial: 41.25 ft³ in double AL80s (TF 5) = `41.25 ÷ 5 × 100 = 825 psi` (vs 1650 psi single) (**inference** from [S5] Table 11.1 / [S7] p. 51).
- **Ambiguity (see §7):** the 40 bar / 500 psi floor conflicts with "halve the listed pressure" at shallow depths; the printed table does not reconcile them.

### 3.4 The older GUE Fundamentals method (pre-2017, still in some course material)

The GUE Fundamentals "Supplemental Reading & Worksheets" copy gives a segment-by-segment minimum-gas calculation that predates the CAT simplification:

- For an 18 m dive: SCR **30 L/min per diver** (60 L/min for two, described as "a useful guesstimate"), **1 minute at depth**, ascent **9 m/min**, "Minimum deco, i.e. 30 second stops at 9 m, 6 m & 3 m", 30-second ascents between stops ([S7] p. 50).
- Table layout: `Depth | Time | SCR | Data (ATA) | Liters`; rows: 18 m (1 min × 60 × 2.8 = 168 L), ascent 18→9 m (1 min × 60 × 2.35 = 144 L), 9 m (1 min × 60 × 1.9 = 114 L), 6 m (1 × 60 × 1.6 = 96 L), 3 m (1 × 60 × 1.3 = 78 L) → total **597 or 600 L** ([S7] p. 50).
- Student exercise: repeat for 30 m → "For two divers to safely ascend from 30m, it takes approximately 1200 liters" → 12 L = 100 bar; 15 L = 80 bar ([S7] pp. 50, 54).
- Minimum gas table (verbatim, metric, single tanks):

| Depth | 11 L | 12 L | 15 L | 18 L |
|---|---:|---:|---:|---:|
| 0–18 m | 60 bar | 50 bar | 40 bar⁵ | 40 bar |
| 18–30 m | 110 bar | 100 bar | 80 bar | 70 bar |

  "Shown below is the minimum gas (bar) for single tank divers. [Double tank divers should halve the listed pressure.]" Footnote 5: "Never use less than 40 bar Minimum Gas. Also be aware that gauges may become inaccurate in the lower regions. Adjust this figure as necessary." ([S7] p. 51)

**Reconciliation (inference):** the older method used a stressed 30 L/min per diver plus the 9 m/min ascent and minimum-deco stops; CAT uses the 20 L/min default SCR plus a slower 3 m/min (10 ft/min) ascent and one problem-solving minute, with no stop. Both land at roughly 1100–1200 L for a 30 m/100 ft dive (40–41 ft³), which is why the "100 bar in 12 L" (metric) and "1650 psi in AL80" (imperial) numbers recur across revisions.

### 3.5 Deco/tech and rebreather differences

- **Open-circuit minimum gas** is sized to "the first available gas source" — surface for minimum-deco dives, or the first gas switch for decompression dives ([S2] p. 9).
- **Rebreather Bailout Minimum Gas (BMG):** one diver's consumption (not two), `BMG = C × AvP × T`; "Any decompression time required before the gas switch (first available gas source) must be added to the total time. One minute should be added for the adverse event (the bailout) and one minute additionally for performing the gas switch" ([S9]).
- GUE standards require rebreather dives to be terminated at "bailout minimum gas", which is an open-circuit supply for one diver to reach the surface or another breathable gas supply ([S1] §2.2(c)).
- GUE's current deco reference standard is DecoPlanner with Bühlmann 20/85 GF, "unadjusted decompression profiles" ([S1] §2.1.4(j), p. 12); DecoPlanner 4 includes the Gas Management Program ([S14]).

### 3.6 Rounding and floors

- **Minimum gas volume:** round **up** to a conservative, easily readable value: 597 L → "597 or 600"; 1400 L ÷ 12 L = 116.7 bar → "117 bar (120 bar)" ([S7] pp. 50, 52); 41.25 ft³ → 1650 psi ([S8] card 34).
- **Minimum gas pressure:** table values in 10 bar steps (metric) ([S7] p. 51); GUE's imperial worked answer uses 1650 psi ([S8] card 34) while other GUE-adjacent examples round to 1700 psi / nearest 50–100 psi ([S19], [S18]). **Not found:** a single GUE written rounding granularity for imperial minimum gas; the safe rule is round up to the next 50 or 100 psi.
- **Floor:** "Never use less than 40 bar Minimum Gas" ([S7] p. 51 n. 5); "What is the lowest value we can use for minimum gas? 500 psi" ([S8] card 31). Note these floors are not exact conversions (500 psi = 34.5 bar; 40 bar = 580 psi) — GUE states them separately per unit system.
- **Depth rounding for planning:** "24 m average depth, so use 30 m (round up to be conservative)"; "round to the max depth of the dive" ([S7] p. 52 n. 6).
- **Decimal convention:** GUE works in whole bars / 10-bar gauge increments and whole/hundred psi; gas percentages are analyzed to one decimal place on labels ([S2] p. 8, "Gas Analysis"), not relevant to SCR arithmetic.

---

## 4. Gas-management rules and usable gas

### 4.1 Usable gas (stated)

GUE Fundamentals defines three rules, all applied **after subtracting minimum gas**:

- ⅓ Rule: `Usable = ⅓ (Fill Pressure − Minimum Gas)`
- ½ Rule: `Usable = ½ (Fill Pressure − Minimum Gas)`
- All usable: `Usable = Fill Pressure − Minimum Gas`

> "Depending upon the dive, individuals may choose to use different gas rules … a drift dive in which the team is picked up by a boat does not require as much reserve as a dive in which the team would like to return to the boat. We refer to the former situation (drift diving) as an 'all usable' dive while the latter situation (prefer to return to the boat) is referred to as a '½ usable'. In situations where the dive team must return to the starting point the '⅓ rule' is used." ([S7] p. 51)

Minimum fill pressure for a desired usable gas:
- ⅓ Rule: `Minimum Fill Pressure = 3 × bar Needed + Minimum Gas`
- ½ Rule: `Minimum Fill Pressure = 2 × bar Needed + Minimum Gas`
- All usable: `Minimum Fill Pressure = bar Needed + Minimum Gas` ([S7] p. 53)

Worked example: 25 min drift dive at 18 m average, SCR 20 L/min, single 12 L → `25 × 20 × 2.8 = 1400 L`; `1400 ÷ 12 = 117 bar (120 bar)`; all-usable minimum fill = `120 + 50 = 170 bar` ([S7] p. 53).

### 4.2 Rule of Thirds (stated)

GUE's 2001 textbook:

- "In overhead diving such as cave, wreck, or ice, the initial one third is used for penetration, while the remaining two thirds are reserved for return and emergencies." "Ocean dives that necessitate additional gas reserves require that divers initiate their ascent with at least one third of their starting volume still remaining." ([S5] p. 123).
- Similar tanks procedure: "Determine the tank with the lowest pressure. Round this pressure down to the first number evenly divisible by three. Calculate one third of this adjusted volume. Subtract this value from every diver's available pressure." Example: team fills 3200/3100/3300 psi → lowest 3100 → round to 3000 → one third 1000 psi; everyone limited to 1000 psi of penetration ([S5] p. 123–124).
- Metric version: "Round the lesser pressure down to the first number divisible by 3 (for example 220 bar would round down to 210 bar) and divide by 3. Divers use intervals of 10 bar because these can be easily read on a pressure gauge." Example: Diver A 220 bar, Diver B 230 bar, twin 16 L → 220 → 210 ÷ 3 = 70 bar; A turn 150 bar, B turn 160 bar ([S7] p. 57).
- Imperial rounding: "Rather than divide amounts less than one hundred psi, divers round their fill pressure DOWN to the first number evenly divisible by three. So, 3,100psi rounds to 3,000psi. One third of this is 1,000psi … 3,100psi − 1,000psi = 2,100psi turn pressure." ([S5] p. 123).

### 4.3 Gas matching with dissimilar tanks (stated)

- "3000psi (207bar) is not the same volume in different cylinders, making discussions about usable air in psi or bar nearly meaningless. Instead, divers must convert psi or bar to a universal value that can be related to various cylinders." ([S5] p. 124).
- Thirds calculations "must be based on the diver with the lowest volume" ([S5] p. 125).
- Imperial example (GUE factors): twin 95 ft³ at 3600 psi (TF 7 → 252 ft³) vs twin 121 ft³ at 3000 psi (TF 9 → 270 ft³); 95s have less gas → `3600 ÷ 3 = 1200 psi` (84 ft³) usable; 121s: `84 ÷ 9 × 100 = 933 psi`, rounded down to 900 psi; turn pressures 2400 psi and 2100 psi ([S5] pp. 126–127).
- Metric example: 12 L at 180 bar (2160 L) vs 15 L at 150 bar (2250 L) → 12 L is limiting; `180 ÷ 3 = 60 bar` = 720 L; `720 ÷ 15 = 48 bar` for the 15 L diver ([S5] p. 127).
- GUE Fundamentals student exercise: twin 12s at 200 bar and twin 15s at 200 bar, average depth 24 m (use 30 m), SCR 20 L/min; ½ rule. Diver A: `200 − 50 = 150 bar × 24 L = 3600 L`; half = 1800 L = 70 bar (round down); turn = 200 − 70 = 130 bar. Diver B: `200 − 40 = 160 × 30 = 4800 L`; half = 1800 L = 60 bar (use lowest volume); turn = 200 − 60 = 140 bar. Time to turn: A `70 × 24 ÷ (20 × 3.4) = 25 min`; B `60 × 30 ÷ (20 × 3.4) = 26 min` ([S7] p. 52).

### 4.4 Cave-specific rules (stated)

- **Cave 1:** "Maximum of 1/3 of 2/3 of the total gas supply can be used for penetration"; "Minimum 100 ft³/2800 L of gas is required to begin a Cave 1 dive" ([S1] §3.2.10.4, p. 92). GUE SOP v3.0 details the calculation: start with at least 2800 L/100 ft³; "reserve 1/3 of this total gas as reserve"; subtract that; "1/3 of the usable gas volume from the preceding calculation may be used for the penetration phase"; normal gas matching rules still apply ([S2] p. 9; [S3] p. 6).
- **Cave 2:** "Maximum of 1/3 of the total gas supply can be used for cave penetration"; "Minimum 140 ft³/4000 L of gas is required to begin a Cave 2 training dive" ([S1] §3.2.11.4, p. 96).
- **GUE's position on experience:** "In general, experienced divers (such as Cave 2 level and above), employ the rule of thirds, which can be modified to be as conservative as the environmental conditions demand. However, when planning Cave 1 dives more gas is needed to accommodate for divers who are still building their skills and awareness." ([S2] p. 9).

### 4.5 Half+200 / Half+15 bar is not a GUE convention

- **Not found:** no GUE Standards, SOP, or GUE-published gas-planning text reviewed uses "Half+200" or "Half+15 bar" ([S1], [S2], [S3], [S5], [S7], [S8]).
- GUE SOP v3.0's rules are "all usable, half usable, or one third usable gas" ([S2] p. 9); GUE Fundamentals defines "½ Rule: Usable = ½ (Fill Pressure − Minimum Gas)" ([S7] p. 51) — i.e., **half of the gas remaining after minimum gas**, not half the fill plus a fixed pressure.
- The "Half+15 bar (half+200 psi)" rule is a cave stage-cylinder convention documented outside GUE: "the cylinder is breathed down to half of its starting pressure plus 200 psi (or 15 bar), so that a stage cylinder filled to 3000 psi would be breathed down to 1700 psi before being dropped" ([S22], citing Steve Lewis, "Stage-bottle logic", 2017).
- **Implementation implication:** if Good Dive offers a "half" rule for GUE, implement GUE's `½ (fill − minimum gas)`; if it offers "Half+200", label it as a separate, non-GUE cave-stage rule.

### 4.6 Reserve margins in GUE recreational practice

- GUE's 2001 textbook: "Commonly, divers strive to return to their dive boat with 500psi/35bar remaining in their tanks" ([S5] p. 123).
- *Doing It Right* new-diver benchmark: "Always able to return to the boat with the requested minimum supply (usually 500-750psi)" ([S6] Ch. 3 "Gas Management", p. 37).
- Current GUE replaces a fixed 500 psi recreational reserve with **minimum gas**: the calculated two-diver ascent reserve, with 500 psi / 40 bar as the *floor*, not the target ([S1] §2.2(c); [S7] p. 51; [S8] card 31).
- GUE's standards also cap pO₂ and END for gas choices: working pO₂ ≤ 1.4 ATA/bar, resting ≤ 1.6; END ≤ 100 ft/30 m (helium assumed the only non-narcotic) ([S1] §2.2(a),(b), p. 13).

---

## 5. Standard GUE gases and cylinders

### 5.1 Gases (stated)

**Current GUE standard bottom gases** (InDEPTH 2021, GUE's online magazine, table image):

| Depth range (m) | Depth range (ft) | Gas [O₂/He] | pO₂ (bar) | END |
|---|---|---|---|---:|
| 0–30 m | 0–100 ft | 32/0 (NX32) | 1.28 | 30 m/100 ft |
| 30–45 m | 100–150 ft | 21/35 | 1.15 | 27 m/90 ft |
| 45–60 m | 150–200 ft | 18/45 | 1.26 | 28 m/85 ft |
| 60–75 m | 200–250 ft | 15/55 | 1.27 | 22 m/73 ft |
| 75–92 m | 250–300 ft | 12/65 | 1.22 | 20 m/64 ft |

([S10] table image; article text: "GUE standard gases are designed to maintain a maximum PO₂ of 1.2-1.3 bar for the working portion of the dive and an equivalent narcotic depth (END) ≤ 30 m/100 ft. PO2s are then boosted during ascent to a maximum of 1.4 bar for deep decompression, and 1.6 for 6m/20 ft decompression, using standard deco mixes.")

**Recreational gas:**
- "This is most easily accomplished by diving GUE's standard 32% mixture on dives that are shallower than 100' (30m)" ([S6] Ch. 10, p. 164).
- GUE Open Water Diver certification is "while using nitrox or air within minimum decompression limits" ([S1] §3.1.3.1, p. 25).
- **EAN36:** not in the 2021 GUE standard bottom-gas table ([S10]) nor in GUE's standard deco usage described there. GUE's 2001 textbook discusses 32% and 36% as the two early "standard" nitrox mixes (NOAA Nitrox I/II) and gives NDL/EAD tables for 32% and 36% ([S5] pp. 21–36), but GUE's own recommendation is 32% ([S6] p. 164). **Conclusion:** 32% (NX32) is the GUE standard recreational gas; air is permitted within MDLs; 36% is not a current GUE standard gas.

**Historical standard mixes (2001 textbook):**
- Bottom mixes Table 10.1: 32% (0–100 ft), 21/35 (100–150 ft), 18/45 (160–200 ft), 15/55 (210–250 ft), 10/70 (260–400 ft) ([S5] p. 113, Table 10.1; decoded from the page image text).
- Decompression mixes Table 10.2: 100% O₂ at 20 ft/6 m; 50% O₂ at 70 ft/21 m; 25/35 at 120 ft/36 m; 21/35 at 190 ft/57 m ([S5] p. 113, Table 10.2).
- Current GUE-published examples still use 50% nitrox switched at 21 m/70 ft ([S24]); GUE's standard-gas article refers to 6 m/20 ft decompression at a maximum pO₂ of 1.6 ([S10]), and the 2001 textbook lists 100% O₂ at 20 ft/6 m ([S5] p. 113).

### 5.2 Standard single/doubles cylinders (stated)

GUE's public Standards v10.4 does **not** list cylinder sizes; it only says "Consult course-specific standards and your instructor to verify size requirements" ([S1] Appendix A, p. 160). GUE's public equipment page describes configurations but not sizes ([S15]).

GUE's books give these conventions:
- "Most shallow open water diving requires a limited air supply, which makes aluminum 80cf cylinders nearly ideal." ([S6] Ch. 6 "Cylinders", p. 104).
- "For ocean diving in a wet suit, twin aluminum 80's are the cylinders of choice." ([S6] Ch. 6 "Choosing A Cylinder", p. 108).
- "Most people find that Pressed Steel 104cf steel tanks are great for cave or cold water diving, where heavy thermal insulation and dry suits offset negative weighting. For longer dives or larger divers, 120's are also a popular choice." ([S6] p. 108).
- "individuals often prefer larger volume, lower pressure, steel cylinders … these generally have a working pressure of 2,640 psi." ([S6] p. 108).
- Decompression/stage bottles: "cylinders as small as 40cf are usually perfectly adequate for most ocean decompressions, with 80cf cylinders being the permissible upper limit"; cave oxygen bottles steel 72s or 95s; nitrox mixes AL80s; "all stage bottles … should be aluminum 80's or their international equivalent." ([S6] pp. 111–112).
- Metric equivalents in GUE's 2001 book: common singles 11 L (AL80) and 12 L; doubles 2×12 L, 2×15 L, etc. ([S5] pp. 122, 127; [S7] pp. 49–51, 57–58).

**Conclusion for Good Dive:** GUE's canonical US singles are AL80 (~11 L); doubles are 2×AL80 (ocean wetsuit) and 2×LP104/HP100-class steel (cave/cold water), with 2×12 L, 2×15 L, 2×18 L common metric doubles ([S6] pp. 104–112; [S5] p. 127; [S7] pp. 51, 57). No official "GUE standard tank list" exists in the public Standards.

---

## 6. Gas-planning tables: canonical layouts and examples

### 6.1 What GUE publishes (and does not)

- GUE's public site publishes **Standards/Procedures**, not gas tables ([S15]). GUE's Fundamentals course download contains a Workbook, Worksheets, Supplemental Reading, and a Minimum Deco Table ([S16]; [S7] contents).
- The only GUE-source table of minimum gas by depth × cylinder available verbatim is the metric single-tank table in [S7] p. 51 (reproduced above). A GUE instructor states GUE deliberately avoids publishing a fixed MGR table so divers learn the calculation ([S19]); this is commentary, and the course workbook does contain a limited table, so treat "GUE publishes no minimum-gas table" as not strictly true.
- GUE's Fundamentals course material teaches a segment table with columns **Depth | Time | SCR | Data (ATA) | Liters** ([S7] p. 54), and a minimum-gas table with rows by **depth band** and columns by **cylinder size** ([S7] p. 51).
- GUE's cave/tech plan format is **GUE EDGE** (Goals, Unified Team, Equipment match, Exposure, Decompression, Gas, Environment), with segment times, depths, total runtime, and gas pressures ([S11]).

### 6.2 Table A — Minimum Gas matrix (verbatim GUE Fundamentals, metric, singles)

Source: [S7] p. 51. Doubles: "halve the listed pressure". Floor: 40 bar.

| Depth band | 11 L | 12 L | 15 L | 18 L |
|---|---:|---:|---:|---:|
| 0–18 m | 60 bar | 50 bar | 40 bar | 40 bar |
| 18–30 m | 110 bar | 100 bar | 80 bar | 70 bar |

*Note:* The 2024 student-notes table [S18] gives slightly different volumes (10 m 300 L, 20 m 640 L, 30 m 1100 L; 12 L → 40/60/100 bar), consistent with the newer CAT calculation rather than the older 1200 L worksheet. Treat exact table cells as revision-dependent; the formula, 40 bar floor, and the "halve for doubles" rule are the stable parts.

### 6.3 Table B — Minimum Gas segment worksheet (verbatim layout, older method)

Source: [S7] pp. 50, 54. This is the layout GUE Fundamentals students complete for the 18 m and 30 m worked exercises.

| Depth | Time (min) | SCR (L/min, 2 divers) | Data (ATA) | Liters |
|---|---:|---:|---:|---:|
| 18 m | 1 | 60 | 2.8 | 168 |
| ascent 18→9 m | 1 | 60 | 2.35 | 144 |
| 9 m | 0.5 + 0.5 | 60 | 1.9 | 114 |
| 6 m | 0.5 + 0.5 | 60 | 1.6 | 96 |
| 3 m | 0.5 + 0.5 | 60 | 1.3 | 78 |
| **Minimum gas** | | | | **597 or 600 L** |

The parenthetical time in the original is "0.5 + (0.5)" representing a 30-second stop plus 30 seconds of movement ([S7] p. 50).

### 6.4 Table C — SCR and per-depth consumption table (derived, GUE formulas)

This layout is not printed as a single GUE table in the public excerpts, but it follows directly from GUE's stated formulas (`SCR × ATA`, and `÷ cylinder volume` for bar) and matches the tables GUE students construct ([S7] p. 47; [S18]; community example [S21] uses the same shape). **Derived example**, SCR 20 L/min:

| Depth | ATA | Gas use (L/min) | Single 12 L (bar/min) | Double 12 L (bar/min) |
|---:|---:|---:|---:|---:|
| 0 m | 1 | 20 | 1.67 | 0.83 |
| 10 m | 2 | 40 | 3.33 | 1.67 |
| 20 m | 3 | 60 | 5.00 | 2.50 |
| 30 m | 4 | 80 | 6.67 | 3.33 |
| 40 m | 5 | 100 | 8.33 | 4.17 |

For a 5-minute segment, multiply by 5 (30 m single 12 L ≈ 33 bar; double 12 L ≈ 17 bar). Community tables typically round these to 5 bar ([S21] Table 2 shows D12 at 30 m as 15 bar/5 min, 12 L at 30 m as 35 bar/5 min; [S21] is secondary).

### 6.5 Table D — Dive-plan and turn-pressure layout (GUE Fundamentals worked example)

Source: [S7] p. 52 (example) and pp. 57–60 (thirds). Columns required by the GUE exercise:

| Segment / item | Depth | Average depth | Time | SCR | ATA | Gas used | Remaining / turn | Minimum gas |
|---|---|---|---|---:|---:|---:|---:|---:|
| Diver A, twin 12 L, fill 200 bar | max/avg given | 24 m avg for bottom (3.4 ATA); MG uses 30 m | t | 20 L/min | 3.4 | 20 × 3.4 × t | turn 130 bar | 50 bar |
| Diver B, twin 15 L, fill 200 bar | max/avg given | 24 m avg for bottom (3.4 ATA); MG uses 30 m | t | 20 L/min | 3.4 | 20 × 3.4 × t | turn 140 bar | 40 bar |

GUE's published cave plan example (InDepth) shows the same fields in prose/table form:
- "SCR = 20L/min, ATA = 4 … 4400/20/4 = 55min" (bailout gas duration);
- GUE EDGE entries: "Max depth 28m, average depth 20m; 20 min on DPV to jump, 20 min swim to shoot location, turn at 100 min. Total runtime 180 min"; "Gas: … 5.7L AL tank filled with oxygen to 200 bar";
- second dive: "Max depth 22m, average depth 18m; 10 min to location one, 20 min for shot 1; 5 min to location two, 30 min for shot two, 5 min to cavern. Total runtime: 70 min"; "Gas: 260 bar to start, 170 bar to finish shot 1, 80 bar to finish shot 2" ([S11]).

**Stated columns for a GUE-style plan (synthesis of [S7], [S11], [S8]):** segment name; depth (max); average or planned depth; segment time; cumulative runtime; SCR; ATA; gas volume/segment; cylinder pressure consumed; remaining pressure; minimum gas; turn pressure; reserve remaining.

### 6.6 Table E — Standard gas table (GUE 2021)

See §5.1 ([S10]). For a planning table, pair each depth range with gas, pO₂, and END.

---

## 7. Contradictions, discrepancies, and how to resolve them

1. **Old GUE Fundamentals method vs current CAT.** The Fundamentals worksheet copy uses 30 L/min per diver, 9 m/min ascent, and minimum-deco stops; SOP v3.0 (2017) / current Fundamentals flashcards use 20 L/min (0.75 ft³/min), 3 m/min (10 ft/min), +1 min, and no stops ([S7] p. 50 vs [S2] p. 9; [S8] cards 25–34). **Resolution:** CAT is the current GUE method (explicit in SOP v3.0 and its 2017 change log, [S2] pp. 9, 28); treat the worksheet as pre-2017 GUE course material. Both give a similar 30 m result (~1200 L vs ~1100 L), so the older table is still usable as a sanity check.
2. **1200 L vs 1100 L at 30 m (metric).** Older GUE Fundamentals worksheet: 1200 L → 100 bar in 12 L ([S7] p. 50). CAT with 20 L/min, 3 m/min, +1 min: 1100 L → 92 bar → 100 bar rounded ([S8] cards 25–34; [S18]). **Resolution:** both round to 100 bar in 12 L; the underlying volume differs by ~8%. Implement CAT; expect older tables to show 1200 L.
3. **40 bar vs 500 psi floors.** GUE states 40 bar ([S7] p. 51 n. 5) and 500 psi ([S8] card 31) separately; they are not conversions of each other (40 bar ≈ 580 psi; 500 psi ≈ 34.5 bar). **Resolution:** use 40 bar in metric and 500 psi in imperial, as GUE does; do not convert the floor.
4. **"Double tank divers should halve the listed pressure" vs the floor.** At 0–18 m, the metric table's single 12 L value is 50 bar; halving for D12 gives 25 bar, below the 40 bar floor ([S7] p. 51). **Unclear from the sources** whether the floor is applied after halving. Applying the floor as a final gauge-pressure minimum is consistent with the stated rationale (gauge inaccuracy) but is an **inference**; flag this decision in the product.
5. **GUE tank factor vs actual cylinder capacity.** GUE's textbook uses 80 ft³/3000 psi = 0.027 ft³/psi ([S5] p. 122); Milliron/GUE Fundamentals use an AL80 as ~77 ft³/3000 psi = 2.5 ft³/100 psi ([S12]; [S8] cards 17, 33). For 41.25 ft³ minimum gas, TF 2.5 gives 1650 psi; exact 77.4 ft³ gives ~1599 psi ([S8] card 34; derived). **Resolution:** GUE course materials use the rounded tank factor (2.5 for AL80); use the GUE factor for "GUE mode", and optionally show an exact-capacity mode as a separate column (not GUE's stated convention).
6. **Rated pressures in the 2001 GUE Factor table vs modern cylinders.** Table 11.1 lists HP80/100/120 at 3500 psi and LP80/95/104/121 at 2640 psi ([S5] p. 126); modern HP tanks are commonly 3442 psi. **Resolution:** applying GUE's formula at 3442 psi rounds to the same factors for HP100 (3/6); do not change the rounded GUE factors without documenting the cylinder's actual rating.
7. **Standard gases: 2001 vs 2021; 32% vs 36%.** 2001 textbook lists 10/70 for 260–400 ft and 25/35 as a deco mix ([S5] Tables 10.1–10.2); 2021 InDEPTH table lists 12/65 for 75–92 m and the article refers to a 50% nitrox decompression mix ([S10]). **Resolution:** use the 2021 table for current GUE standard bottom gases; keep 2001 as historical. 36% is not a GUE standard gas ([S6] p. 164; [S10]); it appears only as NOAA Nitrox II in the 2001 nitrox chapter ([S5] pp. 21–36).
8. **"Half usable" vs "Half+200".** GUE's ½ rule is `½ (fill − minimum gas)` ([S7] p. 51); Half+200 is a cave stage rule from outside GUE ([S22]). **Resolution:** do not label Half+200 as GUE.
9. **GUE "no fixed table" vs published course table.** Instructor commentary says GUE does not publish a fixed MGR table ([S19]); GUE Fundamentals course material contains a single-tank table ([S7] p. 51). **Resolution:** the public gue.com site publishes no gas table ([S15]); the course download does contain one. Treat table values as course-reference examples, not a public standard.
10. **Rounding granularity.** GUE table values are in 10-bar steps ([S7]); imperial examples use 50 psi (1650 psi, [S8] card 34), 100 psi (Getting Clear, [S5] pp. 123–127), or "round up" to readable increments ([S18]). **Not found:** one universal GUE imperial rounding rule. Resolve conservatively: round required gas up (to next 50 or 100 psi) and allowable/turn gas down (to next 100 psi or next lower 10 bar), documenting the chosen granularity.

---

## 8. Implementation notes for Good Dive (inference, not GUE text)

These are recommendations derived from the sources above; label them as product decisions, not GUE requirements.

1. **Model units explicitly.** Metric: depth in m, pressure in bar, cylinder water capacity in L (doubles = sum), gas volume in free L, SCR in L/min. Imperial: depth in ft, pressure in psi, cylinder rated volume in ft³ + rated pressure in psi (derive tank factor), gas volume in ft³, SCR in ft³/min.
2. **Do not convert constants across unit systems.** Store the GUE constants per system: `{SCR: 20 L/min, ascent: 3 m/min, floor: 40 bar}` and `{SCR: 0.75 ft³/min, ascent: 10 ft/min, floor: 500 psi}`. 20 L/min is not exactly 0.75 ft³/min, and 40 bar is not 500 psi; GUE publishes both independently ([S7], [S8], [S9]).
3. **Minimum Gas calculator:** inputs: max depth, gas source depth (0 for min-deco; first gas-switch depth for deco), unit SCR per diver (default 20/0.75, editable), number of divers (fixed 2 for OC MG; 1 for BMG), problem-solving minutes (default 1), gas-switch minutes (default 0 for OC min-deco, 1 for BMG/deco switch). Compute:
   - `A = (ATA(max depth) + ATA(next gas source)) / 2`
   - `T = (max depth − next gas source depth) / ascent rate + problem minutes + switch minutes`
   - `MG_volume = A × T × SCR_per_diver × divers`
   - `MG_pressure = MG_volume / cylinder_volume × conversion`, rounded up; apply floor last.
4. **Cylinder conversion:** metric `L = bar × V_water`; imperial `ft³ = psi / 100 × TF`, `TF = rated_ft³ / rated_psi × 100`, doubles TF = 2× single. Store/display the rounded GUE factor (2.5 AL80, 5 double AL80; 3 HP100/LP85 single, 6 double; 4 LP104/HP130 single, 8 double) and, if needed, an exact factor column.
5. **Usable/turn pressure:** compute `usable = fill − MG`; then apply `× 1/3`, `× 1/2`, or `× 1` according to the chosen rule; turn pressure = `fill − selected share`; round turn pressure down to the next 10 bar (metric) or 100 psi (imperial), consistent with GUE examples ([S7] pp. 57–58; [S5] pp. 123–127). Never let usable gas go negative; show "insufficient gas" when fill ≤ MG.
6. **Tables to ship:**
   - *Minimum Gas matrix* (depth bands × cylinder) per unit system, with doubles columns or a "×2 cylinders" toggle, and a visible floor marker.
   - *Segment consumption table* (segment, depth, avg depth, time, SCR, ATA, L or ft³, bar or psi consumed, cumulative runtime).
   - *Dive plan* aligned to GUE EDGE fields (goals/team/equipment/exposure/deco/gas/environment) and total runtime, with gas checkpoints.
   - *Gas rules selector*: All usable / Half usable / Thirds, computed from `fill − MG`, not from fill. Cave 1 variant: `reserve 1/3 of total, usable penetration = 1/3 of remainder`.
7. **Surface labels clearly:** "GUE CAT method (SOP v3.0)" vs "pre-2017 GUE Fundamentals method (9 m/min, min-deco stops)" vs "non-GUE (Half+200 / UTD rock bottom)". Keep them separate in UI and exports.
8. **Gas mixes:** default recreational 32% nitrox (NX32); do not offer EAN36 as a GUE standard; allow air within MDLs as GUE's Open Water standard permits ([S1] §3.1.3.1; [S6] p. 164; [S10]).

---

## 9. Dead ends and open questions

- **GUE SOP v3.0 is member-only on gue.com.** The verbatim Gas Planning section was read from a third-party mirror ([S2]); the 2017 release date and member-only status are confirmed by a GUE instructor trainer ([S20]). Official GUE-hosted SOP URL/login not publicly accessible. **Open question:** whether a newer SOP (post-v3.0) has changed the CAT constants, the +1 minute, or the 500 psi/40 bar floor. GUE's public Standards v10.4 does not contain the formula ([S1]).
- **GUE Fundamentals course download is member-only.** The "Supplemental Reading & Worksheets" text and flashcard Q&A were read from third-party copies ([S7], [S8]); the current official download (workbook, worksheets, Supplemental Reading, Minimum Deco Table) is described in course-preparation material but not publicly retrievable. **Open question:** which table values the 2026 course download uses (1100 L vs 1200 L at 30 m; exact imperial minimum-gas table cells).
- **No publicly available GUE imperial minimum-gas matrix.** The metric matrix is reproduced from [S7]; the imperial equivalents are represented only by worked examples (100 ft/AL80 → 1650 psi; 80 ft/AL80 → 1188 psi) ([S8] card 34; [S18]). **Open question:** exact imperial table column set (cylinder names vs tank factors) and rounding granularity.
- **No GUE-published gas-planning table beyond the minimum-gas matrix.** GUE publishes GUE EDGE/field-plan examples ([S11]) and the Fundamentals segment worksheet ([S7]), but no official "depth vs runtime vs turn pressure" matrix on gue.com. The GUE Gas Management Program (GMP) is a paid Windows tool, currently built into DecoPlanner 4 ([S13], [S14]); its internal tables were not inspected (not public).
- **GUE Z-factor handling for planning is not stated beyond the ideal-gas simplification.** No GUE document reviewed gives a Z-factor table for planning; only GMP's blending description mentions "real gas laws" ([S13]). **Open question:** whether GMP/DecoPlanner applies real-gas corrections to gas-volume totals (not observable without running the software).
- **Team SCR when individual SCRs differ.** GUE's stated convention is a common/default 0.75/20 SCR and volume-based gas matching, not an explicit "use the highest SCR" rule ([S5] p. 123; [S7] p. 57; [S8] card 22). **Open question:** whether current GUE course materials instruct using the highest team SCR for C.
- **"Average depth" source.** GUE says a fixed-depth sample or an averaging meter/watch is most accurate; it does not mandate one computer algorithm (e.g., time-weighted vs arithmetic mean of samples) ([S5] p. 121; [S7] p. 47). **Open question:** how GUE's current e-learning defines the average-depth display for SCR exercises.
- **End of research.** No Subsurface/Shearwater implementation was needed as a fallback; the GUE primary/course sources supplied the numbers. UTD's rock-bottom method (1.0 ft³/min, 30 ft/min, 1-minute stops at 10-ft intervals, [S23]) is different from GUE's CAT and should not be merged into a "GUE" preset.
- **What was not found at all:** an official GUE public list of standard single/double cylinder sizes (Standards Appendix A defers to course/instructor, [S1] p. 160; public equipment page has no sizes, [S15]); any GUE use of "Half+200/Half+15 bar" ([S22] attributes it outside GUE); any GUE standard gas at 36% ([S10]; [S6] p. 164).
