# Changelog

## 0.1.0 (2026-12-30)

### What is in it

- **Direct BLE import** from the Peregrine TX: a pure-Swift SLIP/V1 client, LRE + XOR,
  PNF record decoding, manifest-driven incremental download, per-dive atomic commits,
  idempotent retry, and local diagnostics that hold no personal data.
- **The logbook**: reusable dive sites, people (teammates, plus a Dive leader or Instructor
  and your own role), operators and trips; conditions, entry, labels, the computer's water
  type with an override, and the weight carried; manual split and merge of dives; derived
  SCR, surface intervals and in-water window values; a profile with reasoned pressure gaps;
  filters by site, person, role, trip, operator, computer and date, with multi-select Add to
  Trip; and a dive-computer registry.
- **GUE gas planning**: SCR and planning SCR, CAT Minimum Gas with GUE's per-unit-system
  constants, All/Half/Thirds, minimum fill, team gas matching, cylinder and gas-mix presets,
  and per-cylinder-set planning tables.
- **Wetnotes printing**: Avery 5388 notecards, one cylinder-set table per card.
- **A logbook you can take away**: a local-first SwiftData store behind a `GoodDiveStore`
  seam, a versioned full-fidelity archive export and restore, and a logbook written by an
  older build rebuilt once through that archive instead of being replaced.

Released as 0.1.0: v1 is a deliberate promotion once the on-device gates pass.

<details><summary>All 113 commits</summary>

#### Features

* add workspace and CI foundation ([85bcec6](https://github.com/mgoodness/good-dive/commit/85bcec6358942f8b82366aefc2aad865c59ba9a6))
* **app:** show an unavailable-logbook screen instead of a substitute store ([#112](https://github.com/mgoodness/good-dive/issues/112)) ([5a8cd08](https://github.com/mgoodness/good-dive/commit/5a8cd08505806282e6c44ce119fec453b6ddb3b5))
* dive leadership, operators and trips ([#103](https://github.com/mgoodness/good-dive/issues/103)) ([983f8d4](https://github.com/mgoodness/good-dive/commit/983f8d48ec0db6a80b3ce8e9b6bb10f2fb96003c))
* **dive:** record Dive leader, Instructor and Own role ([#106](https://github.com/mgoodness/good-dive/issues/106)) ([8bb4568](https://github.com/mgoodness/good-dive/commit/8bb456808708402311f42150395c1241d8f62946))
* **domain:** add canonical fixed-point units and UnitConversion ([05d3a51](https://github.com/mgoodness/good-dive/commit/05d3a515ddd1a127bbc77edce9ef14ac60fd5a16))
* **domain:** add entity model, deterministic identities and GoodDiveStore ([1de7956](https://github.com/mgoodness/good-dive/commit/1de795622165f7889349f2be04392e831ec287d7))
* **domain:** add metadata model with entities, display rules and inheritance ([8f9890a](https://github.com/mgoodness/good-dive/commit/8f9890a5a6532977e522f28d7e94a08fc821f200))
* **domain:** add versioned export archive and restore ([7ecbfe7](https://github.com/mgoodness/good-dive/commit/7ecbfe7cf26608998586d3a9dd3ee353eacd9371))
* **domain:** implement dive editing rules ([286faf9](https://github.com/mgoodness/good-dive/commit/286faf95621cefc50edab368372cd419ad5e6f30))
* **domain:** implement GUE gas rules, SCR and planning tables ([d2cd38f](https://github.com/mgoodness/good-dive/commit/d2cd38fe34daaa24c9f50a5497eac013138daca2))
* **domain:** implement weighting model with sourced deltas and fixtures ([4cf6685](https://github.com/mgoodness/good-dive/commit/4cf66853cafbf0d6018b86e360934e1e875337b7))
* **domain:** persist configurable default cylinder in app settings ([4f5ae26](https://github.com/mgoodness/good-dive/commit/4f5ae262b07228f58f143e31b62c2d9d8f5119bd))
* **domain:** recompute derived gas-plan outputs on archive restore ([87e4534](https://github.com/mgoodness/good-dive/commit/87e4534b9cf01c1866acf6e8870881a4f25ffdcb))
* **domain:** treat dive start as a zone-free local date-time ([515e7a5](https://github.com/mgoodness/good-dive/commit/515e7a5fda1c569c46252c21d25a9635b07a83c6)), refs [#77](https://github.com/mgoodness/good-dive/issues/77)
* **gas-plan:** persist Planning SCR Override and remove Settings field ([#97](https://github.com/mgoodness/good-dive/issues/97)) ([13c7920](https://github.com/mgoodness/good-dive/commit/13c7920aaa3e835b9c0129079e6b04d21bd034b0))
* hide Equipment & weights and weight checks from v1; purge stored checks ([16495ae](https://github.com/mgoodness/good-dive/commit/16495ae8ea07cb61f73206d80008d287b44c1eb1)), refs [#69](https://github.com/mgoodness/good-dive/issues/69)
* **import:** add a debug end-of-session strategy for the Sent List hang ([633c3d0](https://github.com/mgoodness/good-dive/commit/633c3d04fcea3d7dd3a109f679705e3cece6d3dc)), refs [#88](https://github.com/mgoodness/good-dive/issues/88)
* **import:** add BLE V1 client, fake transport and transcript replay ([32d58b1](https://github.com/mgoodness/good-dive/commit/32d58b1a3f260191499347a7bfdb0a88a9f859b5))
* **import:** add end-to-end import pipeline with diagnostics ([07671e0](https://github.com/mgoodness/good-dive/commit/07671e073b700faf4a208b464ba75f942ddd1013))
* **import:** add manual Clock sync to the Import screen ([d2355a5](https://github.com/mgoodness/good-dive/commit/d2355a5a8f3ed0b456b8ad13233452401c6f9e17))
* **import:** add PNF decoder, LRE/XOR compression, manifest parser and fixtures ([4018d30](https://github.com/mgoodness/good-dive/commit/4018d3037708bf8feea48f75ce0b13a9cb71abf2))
* **import:** guard imports by naming unknown dive computers ([5e2a99c](https://github.com/mgoodness/good-dive/commit/5e2a99ce08bbd1e95f130a9d484d9a01fb157cd5))
* **import:** implement BLE import UI flow and diagnostics ([a9996bd](https://github.com/mgoodness/good-dive/commit/a9996bda1f5a2d9814f2e73011646a25472c85bc))
* **import:** name dives by dive number and start on the Import screen ([4c83d13](https://github.com/mgoodness/good-dive/commit/4c83d131c954150bf7934474d60bf318ef6758b3)), refs [#93](https://github.com/mgoodness/good-dive/issues/93)
* **import:** pick a computer from a full scan and prefer it ([cd4ac06](https://github.com/mgoodness/good-dive/commit/cd4ac066e957f4527e98f3742bf5e829ebe1e05d))
* **import:** sync computer clock on import with a Settings toggle ([a7b8bfc](https://github.com/mgoodness/good-dive/commit/a7b8bfcf453112c13194da5b1abb0390337dafe9)), refs [#83](https://github.com/mgoodness/good-dive/issues/83)
* let the diver delete a dive and its derivation group ([693f78e](https://github.com/mgoodness/good-dive/commit/693f78e3a893f6367f1a71bfd0105103594c12ad)), refs [#89](https://github.com/mgoodness/good-dive/issues/89)
* **logbook:** let the diver correct a dive's start time ([064aee0](https://github.com/mgoodness/good-dive/commit/064aee037feae472d88f38a31af3a21ac5e63e77)), refs [#80](https://github.com/mgoodness/good-dive/issues/80)
* **logbook:** record weight carried per dive ([db94380](https://github.com/mgoodness/good-dive/commit/db9438034b24d308f870f79812a5a607fee7c3bf))
* **operators:** add reusable Operator records ([#107](https://github.com/mgoodness/good-dive/issues/107)) ([4e57ca1](https://github.com/mgoodness/good-dive/commit/4e57ca121696d5985dcf66142168086fad7e4778))
* **operators:** inherit Trip operator with a Dive override ([#109](https://github.com/mgoodness/good-dive/issues/109)) ([f7b6f71](https://github.com/mgoodness/good-dive/commit/f7b6f71be1346dcadb8f0700db08ad958a0480d2))
* **people:** manage Person records from Settings ([#105](https://github.com/mgoodness/good-dive/issues/105)) ([9dcc9eb](https://github.com/mgoodness/good-dive/commit/9dcc9eb0c55c3a460ce5e4ff364ba31bfae4e6e4))
* **persistence:** add SwiftData + CloudKit store, reconcile pass and migrations ([463e507](https://github.com/mgoodness/good-dive/commit/463e5076a5ea0a6c75938c7a4adf13f4b07462f3))
* **profile:** add labelled axes and depth-under-pointer readout ([#65](https://github.com/mgoodness/good-dive/issues/65)) ([dc47de5](https://github.com/mgoodness/good-dive/commit/dc47de5971abc754d11c20a1d5e0b3706807e8b6))
* record weight carried per dive; hide weight checks from v1 ([6e81f9e](https://github.com/mgoodness/good-dive/commit/6e81f9ec530eb4734b606c8e383bb4c43f084eb7))
* **registry:** add dive computer registry, archive table and backfill ([eb1e452](https://github.com/mgoodness/good-dive/commit/eb1e452f4902e07676aacaab09fada4def518920))
* **registry:** show computer names on dives and manage them in Settings ([c1886f2](https://github.com/mgoodness/good-dive/commit/c1886f27289105cc4d157ead55356a662fe48809))
* **settings:** hide the Body mass field until [#67](https://github.com/mgoodness/good-dive/issues/67) ([6417e0b](https://github.com/mgoodness/good-dive/commit/6417e0b23003ca3e01304066af7ea40d035ee907))
* store visibility as a canonical distance in the Display unit ([583f0e5](https://github.com/mgoodness/good-dive/commit/583f0e5e452a1b2f8a767034827846fae32a51ca)), refs [#79](https://github.com/mgoodness/good-dive/issues/79)
* **trips:** add reusable Trips and Dive trip links ([#108](https://github.com/mgoodness/good-dive/issues/108)) ([75558ca](https://github.com/mgoodness/good-dive/commit/75558ca6b2f83a862d0d86c7953fb2bd72ecc292))
* **trips:** add Trip management and Dive link surfaces ([#108](https://github.com/mgoodness/good-dive/issues/108)) ([157cb6b](https://github.com/mgoodness/good-dive/commit/157cb6b7d1a19ca6cdd1dc9001960c6413088bb5))
* **trips:** show Trip notes in the management list ([#108](https://github.com/mgoodness/good-dive/issues/108)) ([b064dd7](https://github.com/mgoodness/good-dive/commit/b064dd7e9004991bfff8173b070c557f4c84dd07))
* **ui:** add shared macOS editor dialog components ([36641ad](https://github.com/mgoodness/good-dive/commit/36641ad34565c96c2e27385fa2fbf420046f469a))
* **ui:** add validated logbook editor form model ([573635e](https://github.com/mgoodness/good-dive/commit/573635edddab9535f52cc24113bcd2e381c96f02))
* **ui:** add validated metadata editor form models ([7035377](https://github.com/mgoodness/good-dive/commit/7035377a9057cfca646346a874a79e9f51718561))
* **ui:** allow deleting a gas supply from dive detail ([53a6863](https://github.com/mgoodness/good-dive/commit/53a68637987f6b31dbceca445fee19a8a9e633ff))
* **ui:** apply configured default cylinder in settings and new supplies ([de85dad](https://github.com/mgoodness/good-dive/commit/de85dad7ea4706ee21fa1c5aac95d61e4b5b294c))
* **ui:** choose a cylinder set when adding a gas supply ([bbfd1e9](https://github.com/mgoodness/good-dive/commit/bbfd1e984339b048e918f24caca7ae7d4f385f69))
* **ui:** implement dive log and dive detail ([80a63ad](https://github.com/mgoodness/good-dive/commit/80a63ad23c8426c9063f5d201c5c44b334c08c27))
* **ui:** implement equipment and weights UI ([9243f06](https://github.com/mgoodness/good-dive/commit/9243f06c2aead58ee005b1dd499a591f3c12b14d))
* **ui:** implement gas plan screen and Avery 5388 notecard print ([0f3b33d](https://github.com/mgoodness/good-dive/commit/0f3b33da11238b6a82d5f66f51ca3f2c211ac19d))
* **ui:** implement Variant A app shell and navigation ([10ce09c](https://github.com/mgoodness/good-dive/commit/10ce09c2be1d8708bcca8acc66c67642a2a183ea))
* **ui:** map metadata validation failures to inline-friendly messages ([9b035fc](https://github.com/mgoodness/good-dive/commit/9b035fccdef71f861c208661078c6cfd8bfd7b79))
* **ui:** preselect configured default cylinder in gas plan ([b8abcab](https://github.com/mgoodness/good-dive/commit/b8abcabd777fd55dc5108bfb502330dec001c0b0))
* **ui:** rebuild Settings screen layout as a grouped form ([#97](https://github.com/mgoodness/good-dive/issues/97)) ([bb01335](https://github.com/mgoodness/good-dive/commit/bb0133528ec8b42f4251fda9eaafce2b0c97df8c))
* **ui:** restyle dive logbook editor dialog with shared sheet ([474e091](https://github.com/mgoodness/good-dive/commit/474e0910592141ac6d0f014f14eaf96384ec8c18))
* **ui:** restyle equipment configuration editor dialog ([a083a91](https://github.com/mgoodness/good-dive/commit/a083a91b98baac364560f272fd8b3c877ed7de34))
* **ui:** restyle gas supply cylinder editor sheet with validation ([dfeec7e](https://github.com/mgoodness/good-dive/commit/dfeec7e5697d087f073850c65f0bfd361adf4f89))
* **ui:** restyle metadata add/edit dialogs with shared editor sheet ([56a8c49](https://github.com/mgoodness/good-dive/commit/56a8c49ea24c31895fad437bc54f0fb47e647080))

#### Bug Fixes

* address code-review findings for weight carried and hidden weight checks ([d8558a1](https://github.com/mgoodness/good-dive/commit/d8558a115f66d52975444f3ac227536626450da8))
* **ci:** enforce package warnings-as-errors in test gate ([a978b27](https://github.com/mgoodness/good-dive/commit/a978b27147a0fff8df6a260fe55b7338f8622010))
* **ci:** make coverage gates and schema test runner-portable ([b4cc8ea](https://github.com/mgoodness/good-dive/commit/b4cc8eaa9d5ff3aae8193813aa505ffbc9ab87cd))
* close code-review standards and spec findings ([0b5c61e](https://github.com/mgoodness/good-dive/commit/0b5c61e2bcd84054b972ba150e15f10ba90630e4))
* close full-spec QA pass gaps ([a439fb9](https://github.com/mgoodness/good-dive/commit/a439fb9474aa5690372f95fe2332c406a8f50f47))
* confirm dive deletion with the plan captured at the button ([a1efd36](https://github.com/mgoodness/good-dive/commit/a1efd361b63847400a06fc38239eb45de98ef7e3)), refs [#89](https://github.com/mgoodness/good-dive/issues/89)
* correct the merged-dive deletion message and tidy review findings ([15e7274](https://github.com/mgoodness/good-dive/commit/15e7274e51cdaad56ee19d549ab98dc87c992043)), refs [#89](https://github.com/mgoodness/good-dive/issues/89)
* **dive-log:** sync display units into shared dive log model ([#66](https://github.com/mgoodness/good-dive/issues/66)) ([dbdb00f](https://github.com/mgoodness/good-dive/commit/dbdb00f624bd73377a7ca8fc1d8c86a0514beaea))
* **domain:** keep the persisted startTime key for Dive and SourceRecord ([38b1147](https://github.com/mgoodness/good-dive/commit/38b1147647a570fd4a6c55edcdb96a14a8505b6e))
* drop deleted dive rows before the log reload finishes ([ced1282](https://github.com/mgoodness/good-dive/commit/ced1282d6a209825fdd744e40c8f2db0446f372b)), refs [#89](https://github.com/mgoodness/good-dive/issues/89)
* **gas-plan:** bound Rational decimal import to stop Int128 overflow when aggregating SCR ([3755eb7](https://github.com/mgoodness/good-dive/commit/3755eb72ddddd20695fe7c4a25e113d4b1fc0306))
* **gas-plan:** include all valid-SCR dives in log-derived Planning SCR ([3cd4fcc](https://github.com/mgoodness/good-dive/commit/3cd4fcc5ecd3274b0afe2cbbb51fd995dbce86c0))
* gate CloudKit store on iCloud entitlement ([7249011](https://github.com/mgoodness/good-dive/commit/72490118ab83aac680d292a3408504cbe25aa4b9))
* ignore only a legacy visibility string on decode ([40a8262](https://github.com/mgoodness/good-dive/commit/40a8262c21f7fe3e7e80d83e48bc3838a3236b0e))
* **import:** align Clock sync copy with the glossary ([240f931](https://github.com/mgoodness/good-dive/commit/240f931b339280527eeb72f1416347fa7e79570d))
* **import:** cover connect cancel context and read app context once ([caad033](https://github.com/mgoodness/good-dive/commit/caad0334f1dab965cb45958af15e082777b397ed))
* **import:** drop AI-off pressure series and gaps ([c586182](https://github.com/mgoodness/good-dive/commit/c58618257e90fc5a25e3cab6299aa1e3fc93e393))
* **import:** end the session when an import is cancelled ([4254102](https://github.com/mgoodness/good-dive/commit/42541028963227d6e4cd187a63d5ed860564fbc1))
* **import:** record failed connect attempts in diagnostics ([2fe95a4](https://github.com/mgoodness/good-dive/commit/2fe95a437435070959e2e3127cb8c50056ce3271))
* **import:** record real app, OS and device in import diagnostics ([79f833e](https://github.com/mgoodness/good-dive/commit/79f833e275c6132ad50dc25f9b202566fd7e626b))
* **import:** skip clock sync with a warning when the setting is unreadable ([eeb2a97](https://github.com/mgoodness/good-dive/commit/eeb2a97a40e303c24b974e43ef4c7301ac2c12d1))
* **import:** wait for the last write before closing the BLE link ([c8bfee2](https://github.com/mgoodness/good-dive/commit/c8bfee229173c0d642ed7e8a1ab61c1c7d5587d7)), refs [#88](https://github.com/mgoodness/good-dive/issues/88)
* **logbook:** accept gram rounding in Weight carried bucket sum ([b7bd984](https://github.com/mgoodness/good-dive/commit/b7bd98467672733c097283773183664cb8769753))
* **persistence:** rebuild a pre-rename logbook through the archive ([#112](https://github.com/mgoodness/good-dive/issues/112)) ([bc38f54](https://github.com/mgoodness/good-dive/commit/bc38f54454bf98f98aab4d8272ec49dbf3a9ab3a))
* **persistence:** rebuild a pre-rename logbook through the archive, never a substitute store ([#112](https://github.com/mgoodness/good-dive/issues/112)) ([6ec5ff1](https://github.com/mgoodness/good-dive/commit/6ec5ff1e70e9090f1b3786a96281013b5d48e09a))
* **persistence:** refuse an unreadable store instead of opening it ([#112](https://github.com/mgoodness/good-dive/issues/112)) ([c852662](https://github.com/mgoodness/good-dive/commit/c852662a39557f64835cb0aa6ea8d0c3e122f2ce))
* **profile:** address review findings for profile chart tickets ([#63](https://github.com/mgoodness/good-dive/issues/63), [#65](https://github.com/mgoodness/good-dive/issues/65)) ([bf8f738](https://github.com/mgoodness/good-dive/commit/bf8f738e3fe6b9ea2083075b213e533dd5eca799))
* **profile:** close chart at surfacing and anchor descent over real time ([#63](https://github.com/mgoodness/good-dive/issues/63)) ([9a0b727](https://github.com/mgoodness/good-dive/commit/9a0b727e40e99967686ebf9dc4ff683c23875598))
* **profile:** start chart at surface and trim trailing surface tail ([#62](https://github.com/mgoodness/good-dive/issues/62)) ([505ea5b](https://github.com/mgoodness/good-dive/commit/505ea5b91ab2a4b1c7d3ab3c6ac85b9c3465d224))
* remove deleted rows from the log when leaving the detail screen ([d907de5](https://github.com/mgoodness/good-dive/commit/d907de5e805969cf4fda49a4e57f36260b770ec5)), refs [#89](https://github.com/mgoodness/good-dive/issues/89)
* **repo:** apply the review findings on the hardening script and docs ([#131](https://github.com/mgoodness/good-dive/issues/131)) ([#137](https://github.com/mgoodness/good-dive/issues/137)) ([946f2b2](https://github.com/mgoodness/good-dive/commit/946f2b22f5505b3459bb3e96d43525d35acad1fc))
* **repo:** what a squash merge writes, and a skipped job in watch-ci ([#131](https://github.com/mgoodness/good-dive/issues/131)) ([#136](https://github.com/mgoodness/good-dive/issues/136)) ([b339398](https://github.com/mgoodness/good-dive/commit/b339398e92fa42e91b56428a2a0b9676cf3d06e2))
* resolve integration/polish spec and standards review findings ([c1b775e](https://github.com/mgoodness/good-dive/commit/c1b775ed3c3f33c1a2d24b90cf4bf05cfa648eae))
* resolve review findings for gas supply, tank volume and gas plan batch ([81b1af6](https://github.com/mgoodness/good-dive/commit/81b1af61976866b08661559c834f70561ad82eec))
* split CloudKit entitlements from local-dev defaults ([3300391](https://github.com/mgoodness/good-dive/commit/3300391a7f0d16059e35954abc80d0b95333a465))
* **store:** keep deleted gas supplies deleted across re-import ([de0b3f7](https://github.com/mgoodness/good-dive/commit/de0b3f7839c629fcc60bb266346823a5ee663873))
* **ui:** address polish-3 review findings ([#61](https://github.com/mgoodness/good-dive/issues/61), [#62](https://github.com/mgoodness/good-dive/issues/62)) ([2a41b3a](https://github.com/mgoodness/good-dive/commit/2a41b3ae93f2cae81c1648f44323753418bc2c24))
* **ui:** align dive overview logbook row order with edit dialog ([9708abd](https://github.com/mgoodness/good-dive/commit/9708abd55baf176bea61e020c11a3a2325745527))
* **ui:** draw the loading caption as text so load-state render tests stop flaking ([#115](https://github.com/mgoodness/good-dive/issues/115)) ([e07d01a](https://github.com/mgoodness/good-dive/commit/e07d01ae230c3a2c7d8914abc7648eff6299d44d))
* **ui:** draw the loading caption as text so load-state render tests stop flaking ([#115](https://github.com/mgoodness/good-dive/issues/115)) ([d5f528f](https://github.com/mgoodness/good-dive/commit/d5f528ff6640738ffd5c2ea883b03d66ea1ff13b))
* **ui:** format gas plan selector labels as Name · volume@pressure ([6bbf57e](https://github.com/mgoodness/good-dive/commit/6bbf57e1dc28b9264f2f79f7cb21ccfe330aaa30))
* **ui:** import GoodDiveImport in ImportScreen ([7226cfc](https://github.com/mgoodness/good-dive/commit/7226cfca9b7804362e4241cad5dec31047f0cbe9))
* **ui:** load store-backed screen fields before display ([#61](https://github.com/mgoodness/good-dive/issues/61)) ([ba92280](https://github.com/mgoodness/good-dive/commit/ba9228011a91bdad48167588a3943598b61c3692))
* **ui:** make pre-dive lookup sheet dismissible and align sheet dismiss shortcuts ([f25feb9](https://github.com/mgoodness/good-dive/commit/f25feb975923365ab276ceced05f5513015d1059))
* **ui:** open dive log with preloaded dives ([c2ea830](https://github.com/mgoodness/good-dive/commit/c2ea8307601932280b6f0ab574feacce8b940c12))
* **ui:** open gas plan with configured default cylinder immediately ([64cb758](https://github.com/mgoodness/good-dive/commit/64cb758aa53f9afd2ff37fbdbe5a5c9e2214bcaa))
* **ui:** remove rated fill caption from gas plan picker ([b37a4f4](https://github.com/mgoodness/good-dive/commit/b37a4f4b049e2d75c68c6b3cce121b2a77083c3a))
* **ui:** remove shared Liquid Glass capsule behind sync chip ([#98](https://github.com/mgoodness/good-dive/issues/98)) ([0cdcde7](https://github.com/mgoodness/good-dive/commit/0cdcde7a38c946e1369395f8450e853cea14e252))
* **ui:** round-trip logbook overrides without drift and prefill derived duration/depth ([caa5022](https://github.com/mgoodness/good-dive/commit/caa50222212c212c5d600fc902dd6b090602e920))
* **ui:** show nominal tank gas volume in imperial tank displays ([9449868](https://github.com/mgoodness/good-dive/commit/9449868da8f58740561b7689ac3f20e67eaeb24e))
* **ui:** show one sync status chip as a toolbar status item ([#98](https://github.com/mgoodness/good-dive/issues/98)) ([3739f44](https://github.com/mgoodness/good-dive/commit/3739f448cd56c5e8bebade613e8e32139dd8f250))
* **ui:** show scan guidance only when import is idle ([d257dc5](https://github.com/mgoodness/good-dive/commit/d257dc533a003d35d3f85f251e1adee0bdc4c8bf))
* **ui:** use an iOS-available button style for the dive start revert ([ad817ec](https://github.com/mgoodness/good-dive/commit/ad817ece720beaa90a7e0b07fc0d4c95056302dd))
* **ui:** use UIPrintInteractionController.canPrint for iOS printing ([3cd2b66](https://github.com/mgoodness/good-dive/commit/3cd2b667a85912fb93279dcd10dc0255553192da))

</details>
