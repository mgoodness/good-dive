# Shearwater Peregrine TX BLE protocol and Apple CoreBluetooth constraints

Research ticket for Good Dive v1 — direct BLE import in a native Swift / SwiftUI app on macOS, iOS and iPadOS.

- **Research date:** 2026-12-22
- **Method:** primary sources only — Shearwater manuals/support pages, libdivecomputer source, Subsurface source, Apple CoreBluetooth / Bundle Resources documentation, plus one raw third-party BLE capture of a real Peregrine TX session.
- **Confidence labels used below:**
  - **Stated** — explicit in a primary source.
  - **Observed** — raw device traffic in a capture, or behaviour encoded in an open-source implementation.
  - **Inference** — my reasoning from stated/observed facts; not stated by any source.

Versions pinned for citations:

| Source | Version / commit |
|---|---|
| libdivecomputer — release | `v0.9.0` (2025-06-30; first release listing Peregrine TX) |
| libdivecomputer — current | `master` @ `2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc` (2026-12-18) |
| Subsurface | `master` @ `e6ebf3c5e88ba4d0f94344528b6d00b360763e99` (2026-12-12) |
| libdc-swift (deepsealabs) | `1.24.0` / `main` @ `17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de` (2026-12-07) |
| Shearwater Peregrine TX manual | Doc. 16004-RevC (2024-04-23), corresponds to firmware V98; support page lists current firmware V104 (fetched 2026-12-22) |
| Diving Log BLE capture | 2026-07-11, libdivecomputer `0.10.0-devel` (`415778c3`), Diving Log 6.0.36.0 (Windows) |
| Apple documentation | fetched 2026-12-22 |

---

## 1. Answer in brief

1. **GATT:** The Peregrine TX exposes the Shearwater "serial over BLE" service `fe25c237-0ece-443c-b0aa-e02033e7029d` (Subsurface labels it "Shearwater (Perdix/Teric/Peregrine/Tern)") with a single characteristic, observed as `27b7570b-359e-45a3-91bb-cf7e70049bd2` with **Write / WriteWithoutResponse / Notify**, carrying both directions. Subsurface and libdc-swift both select the characteristic on that service by properties rather than hard-coding the UUID; libdivecomputer has no GATT layer at all. ([Subsurface `core/qt-ble.cpp` L183](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L183), [Diving Log capture lines 27–30](https://www.divinglog.com/phpbb/download/file.php?id=1177), [Subsurface `core/qt-ble.cpp` L335–345, L845–885](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L335-L345))
2. **Framing:** SLIP (`C0` END, `DB` ESC, `DC`/`DD` escaped END/ESC) carrying a 4-byte packet header, plus — for V1 protocol devices like the Peregrine TX — a **2-byte BLE segmentation prefix (total frames, frame index)** at the start of every GATT write and every notification. libdivecomputer writes **20-byte GATT chunks** (2 prefix + 18 SLIP bytes) so the default ATT MTU (23 → 20-byte payload) is sufficient; it reads into a 514-byte buffer (maximum ATT MTU 517 → 514-byte payload). ([libdivecomputer `src/shearwater_common.c` L31–52, L161–250, L255–355, @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L31-L52), [commit `06120b0a3a`](https://github.com/libdivecomputer/libdivecomputer/commit/06120b0a3a))
3. **Command sequence:** RDBI read (0x22) serial/firmware/model or hardware/log-upload descriptor → download 0x600-byte manifest from `0xE0000000` uncompressed → for each new manifest record, upload-init (0x35), block-fetch (0x36) loop, upload-exit (0x37) a dive compressed from `base_addr + address` with size `0xFFFFFF` → write data-item `0x9020` with `00` to end the session. Compression is a 9-bit zero-run code followed by a 32-byte XOR delta. ([libdivecomputer `src/shearwater_petrel.c` L34–40, L123, L163–229, L254–347](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L163-L229), [same file `src/shearwater_common.c` L103–158, L441–585](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L441-L585))
4. **Log format:** Petrel Native Format (PNF), 32-byte records. A decompressed dive is a sequence of typed 32-byte records: opening records 0x10–0x19, samples 0x01, extended samples 0xE1 (tanks 2–3), info events 0x30, closing records 0x20–0x29 and a final record 0xFF. Depth/temperature/time/units/gases/salinity/deco model/GF/dive mode are all in header, closing and sample records. ([libdivecomputer `src/shearwater_predator_parser.c` L39–64, L365–748, L779–880, L930–1175 @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L39-L64))
5. **Air Integration:** The Swift transmitter does **not** speak BLE. It transmits pressure over one-way 38 kHz RF to the Peregrine TX, which logs it; BLE import reads the logged pressure samples and transmitter metadata. Pressure samples encode battery level in the top 4 bits and pressure in 2 psi units in the low 12 bits, with `0xFFFF`/`0xFFFE`/`0xFFFD`/`0xFFFC` as status codes. Four transmitters are supported; tanks 0–1 are in the 0x01 sample, tanks 2–3 in 0xE1 records (logversion ≥ 13). ([manual Rev C §10.1, §10.2, §12.3](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf), [libdivecomputer parser L483–540, L1047–1128](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1047-L1128))
6. **Apple constraints:** iOS/iPadOS need `NSBluetoothAlwaysUsageDescription` (missing key crashes the app), `bluetooth-central` background mode for background BLE work (iOS/iPadOS/visionOS only), and optionally state restoration; macOS needs `NSBluetoothAlwaysUsageDescription` (macOS 11+) and, if sandboxed (required for the Mac App Store), `com.apple.security.device.bluetooth`; macOS has no Background Modes capability. CoreBluetooth gives `maximumWriteValueLength(for:)` and `canSendWriteWithoutResponse`, not a raw ATT MTU. State restoration relaunch rules have tightened in iOS 26/iPadOS 26 (only AccessorySetupKit-configured apps are relaunched). ([Apple Core Bluetooth](https://developer.apple.com/documentation/corebluetooth), [Apple TN3115](https://developer.apple.com/documentation/technotes/tn3115-bluetooth-state-restoration-app-relaunch-rules), [Apple UIBackgroundModes](https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes))
7. **Libraries/licensing:** libdivecomputer is **LGPL-2.1-or-later**; the practical Swift option is deepsealabs' **LibDCSwift** (LGPL-2.1, iOS 16+/macOS 13+), which already wraps libdivecomputer and CoreBluetooth. Subsurface (GPL-2.0) and BlueDive (source-available, static linking) are reference implementations, not drop-in permissively-licensed dependencies. LGPL §6 permits dynamic linking, or static linking only with relinkable materials; on iOS, dynamic code must be packaged as an embedded framework, not a loose `.dylib`. ([libdivecomputer COPYING](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/COPYING), [Apple Placing content in a bundle](https://developer.apple.com/documentation/bundleresources/placing-content-in-a-bundle), [BlueDive LICENSE](https://github.com/houle988/BlueDive/blob/main/LICENSE))

---

## 2. Device identity (do not identify by advertised name)

**Stated / source-level facts:**

- libdivecomputer's device descriptor lists `"Shearwater", "Peregrine TX", DC_FAMILY_SHEARWATER_PETREL, 13, DC_TRANSPORT_BLE`. Peregrine TX is BLE-only. The preceding models (Peregrine, Perdix 2, Tern, Tern TX) are also `DC_TRANSPORT_BLE` in the same table. ([`src/descriptor.c` L376–381 @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/descriptor.c#L376-L381))
- Peregrine TX support was added in libdivecomputer `v0.9.0` (release notes: "Shearwater: Tern, Tern TX, Peregrine TX"). Commit `b0a5ce7def` says "Both models are compatible with the previous models. The only surprise is that the Tern TX has the same model number as the Tern, while the Peregrine TX received a new model number." ([libdivecomputer NEWS v0.9.0](https://github.com/libdivecomputer/libdivecomputer/blob/v0.9.0/NEWS), [commit `b0a5ce7def`](https://github.com/libdivecomputer/libdivecomputer/commit/b0a5ce7def))
- `v0.9.0` mapped **hardware type** (RDBI `0x8050`, 2 bytes) to a model number. Peregrine TX hardware types are `0x1712` and `0x813A`; the latter was added after a firmware update report. ([`v0.9.0 src/shearwater_common.c` `shearwater_common_get_model`](https://github.com/libdivecomputer/libdivecomputer/blob/v0.9.0/src/shearwater_common.c), [commit `91e279b1e4`](https://github.com/libdivecomputer/libdivecomputer/commit/91e279b1e4))
- Current `master` instead reads **model** directly with RDBI `0x8060` (1 byte): "The Shearwater dive computers support reading the model number directly with the RDBI command 0x8060. This previously unknown feature eliminates the need to first read the hardware type and then map it onto the corresponding model number." ([commit `f351434cff`](https://github.com/libdivecomputer/libdivecomputer/commit/f351434cff), [`src/shearwater_petrel.c` L194 @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L194), [`src/shearwater_common.h` L34–43](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.h#L34-L43))
- Firmware v102 changed hardware type on at least one model: commit `75ecac9dbd` — "After updating the firmware to version 102, the hardware type of the dive computer appears to change as well. This is an unfortunate change, because the model is no longer detected correctly until the table is fully updated." ([commit `75ecac9dbd`](https://github.com/libdivecomputer/libdivecomputer/commit/75ecac9dbd))
- Model numbers are also in the log's **final record** byte +13 (`0xFF` record): libdivecomputer overwrites the parser model with `data[parser->final + 13]`. ([parser L696–704 @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L696-L704))

**Observed in a Peregrine TX capture (FW V102, 2026-07-11):**

- Advertised/paired device name is **"Peregrine"** (not "Peregrine TX"). Hardware RDBI `0x8050` returned `0x813A`. Firmware RDBI `0x8011` returned ASCII `"V102 Classic"`. The decoded dive's final record had model byte `13` and firmware BCD byte `0xA2` (102). Serial string was ASCII `"9A4E9B50"`. ([Diving Log capture lines 17, 29, 43, 1110–1117](https://www.divinglog.com/phpbb/download/file.php?id=1177))
- Subsurface's name-matching table maps `"Peregrine"` to model `"Peregrine"`; there is no `"Peregrine TX"` entry in that name table. ([`core/btdiscovery.cpp` L64–88 @e6ebf3c](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/btdiscovery.cpp#L64-L88))

**Inference:** Identify the computer after connecting, not by advertised name: read model `0x8060` where available (or fall back to hardware `0x8050` + mapping), and use the parser's final-record model byte as a cross-check. Treat hardware type as firmware-dependent and unstable.

---

## 3. GATT profile, connection and pairing

### 3.1 Services and characteristic

**Stated (service selection in Subsurface):**

- Known serial-service UUID list contains `fe25c237-0ece-443c-b0aa-e02033e7029d` → `"Shearwater (Perdix/Teric/Peregrine/Tern)"`, and a separate `1aa44039-1667-4b29-87cc-dfecaaf31d97` → `"Shearwater (Perdix 3)"`. ([`core/qt-ble.cpp` L183–184 @e6ebf3c](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L183-L184))
- libdc-swift's known-service list contains the same two Shearwater UUIDs (the first labelled `Perdix/Teric`). ([`Sources/LibDCSwift/BLEManager.swift` L176–177 @17c0afb](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Sources/LibDCSwift/BLEManager.swift#L176-L177))

**Observed in the Peregrine TX capture:**

- After connect, three GATT services were found: standard `00001800-…` (Generic Access), `00001801-…` (Generic Attribute), and `fe25c237-0ece-443c-b0aa-e02033e7029d`. ([Diving Log capture lines 24–28](https://www.divinglog.com/phpbb/download/file.php?id=1177))
- The Shearwater service had **one** characteristic: `27b7570b-359e-45a3-91bb-cf7e70049bd2` with properties **Write / WriteWithoutResponse / Notify**. Notifications were enabled successfully. Descriptor logs from Subsurface show CCCD `00002902-…` and a `00002901-…` descriptor on the same characteristic. ([Diving Log capture lines 28–30](https://www.divinglog.com/phpbb/download/file.php?id=1177), [Subsurface issue #4552 log](https://github.com/subsurface/subsurface/issues/4552), [libdivecomputer issue #11 log](https://github.com/libdivecomputer/libdivecomputer/issues/11))

**Stated (how implementations choose the characteristic):**

- Subsurface does not hard-code the characteristic UUID; it iterates the preferred service's characteristics and takes the first with Notify or Indicate plus a descriptor, writes `0100` to its CCCD for Notify (or `0200` for Indicate), and then uses that characteristic for both writes and notifications. Writes use WriteWithoutResponse when the characteristic offers it, otherwise WriteWithResponse. ([`core/qt-ble.cpp` L335–370, L845–895 @e6ebf3c](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L335-L370))
- libdivecomputer itself has **no** GATT discovery or UUID table: its BLE transport is supplied by the host app as a `dc_iostream` (with BLE-specific ioctls for characteristic read/write and authentication in `ble.h`). The UUIDs live in the app, not the library. ([`include/libdivecomputer/ble.h` L38–61 @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/include/libdivecomputer/ble.h#L38-L61), [libdivecomputer NEWS v0.9.0](https://github.com/libdivecomputer/libdivecomputer/blob/v0.9.0/NEWS))
- libdc-swift also selects by properties, not UUID: pass 1 picks the first characteristic with `.writeWithoutResponse` / `.notify` (the common case); pass 2 only fills in `.write` / `.indicate` if pass 1 found nothing. ([`Sources/LibDCSwift/BLEManager.swift` L1235–1275 @17c0afb](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Sources/LibDCSwift/BLEManager.swift#L1235-L1275))

**Note on confidence:** `27b7570b-…` appears in two independent captured logs (a Peregrine TX on Windows and a Perdix 2 on Linux) and in 2018–2019 Subsurface/Diving Log logs, but not in any Shearwater document I could find. Discover the characteristic by its service + properties rather than relying solely on the UUID constant, and use the UUID as a sanity check.

### 3.2 Enabling Bluetooth on the computer

- The Peregrine TX menu has a surface-only **Start Bluetooth** item: "Bluetooth is used for both firmware uploading and dive log downloading. Use this option to initialize Bluetooth on your dive computer." ([manual Rev C §11.1, §11.5, §13](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))
- Shearwater's app guides describe the first-time flow: enable Bluetooth on the phone, press "Add Dive Computer", start Bluetooth on the computer, tap the computer when it appears. Future connections: open the app and start Bluetooth on the computer; "Auto Connect" makes it automatic. On Apple devices, the troubleshooting step for failed auto-connect is "remove the dive computer and re-add the dive computer" in the app. ([Shearwater Bluetooth Guide Mobile](https://shearwater.com/pages/bluetooth-guide-mobile), [Bluetooth Guide Desktop](https://shearwater.com/pages/bluetooth-guide-desktop))
- There is a known ordering trap: a libdivecomputer issue reporter found "it works if you start the download in Diving Log and THEN 'Start Bluetooth' on the dive computer". This is an observed user report on a Perdix AI, not a vendor requirement. ([libdivecomputer issue #11 comment](https://github.com/libdivecomputer/libdivecomputer/issues/11))

### 3.3 Pairing and bonding

**Stated / documented:**

- For Peregrine TX, the documented app flow has **no in-app PIN or code comparison**: start Bluetooth on the computer, select the computer in the app. By contrast, Shearwater documents a new pairing flow for **Perdix 3** with "New Pairing" and code confirmation on both sides, and notes "We changed the Bluetooth connection process on Perdix 3". ([manual §13.1–13.2](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf), [Shearwater Perdix 3 support](https://shearwater.com/pages/perdix-3-support))
- Apple's platform security guide defines pairing (creating shared keys) and bonding (storing them in a secure location on iOS/iPadOS/macOS/tvOS/watchOS), and states for BLE: "Pairings require a user response, including all non-MITM pairing modes". It also documents BLE address randomization and resolvable private addresses generated from an identity-resolving key exchanged during pairing. ([Apple Platform Security — Bluetooth security](https://support.apple.com/guide/security/bluetooth-security-sec82597d97e/web))
- CoreBluetooth's documented API surface for a central (`CBCentralManager`, `CBPeripheral`, delegates, characteristics) has **no pairing/bonding/unpair methods**. Security is system-managed; apps interact with characteristics and the OS performs pairing when the peripheral requires encrypted access. ([`CBCentralManager`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager), [`CBPeripheral`](https://developer.apple.com/documentation/corebluetooth/cbperipheral), [`CBPeripheralDelegate`](https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate))
- For sandboxed macOS apps, the App Sandbox entitlement is `com.apple.security.device.bluetooth` ("A Boolean value indicating whether your app may interact with Bluetooth devices"); Apple's instruction is to enable App Sandbox, then under Hardware select Bluetooth. ([Apple entitlements: `com.apple.security.device.bluetooth`](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.bluetooth))

**Observed in the Windows capture:**

- Before connecting, the log shows `Is paired=True`, `Protection level=Encryption`; Diving Log unpairs, then pairs with `Custom Pairing Kind: ConfirmOnly`, empty PIN, `Pairing device=Paired`. The same capture also shows the computer advertising under the name "Peregrine". ([Diving Log capture lines 14–23](https://www.divinglog.com/phpbb/download/file.php?id=1177))
- Subsurface forces `RandomAddress` for Shearwater devices on non-Apple platforms, because BlueZ needs to know address type; for Apple platforms its code notes: "This MAC-based fallback must NOT be used on macOS/iOS, where CoreBluetooth identifies peripherals by UUID rather than MAC address. On those platforms `address()` is always null." ([`core/qt-ble.cpp` L661–667, L687–717 @e6ebf3c](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L661-L667))

**Inference:** On Apple platforms you do not implement pairing. CoreBluetooth exposes the peripheral by a system-assigned UUID, the OS handles LE pairing/bonding (likely Just Works / ConfirmOnly given the observed empty-PIN pairing), and an app cannot programmatically unpair. If pairing state gets wedged, the recovery path is user-driven: remove the app's stored device and/or "Forget This Device" in system Bluetooth settings. Apple's CoreBluetooth docs do not expose bonding state or security level to the app.

---

## 4. BLE transport framing

### 4.1 Protocol variant selection

- libdivecomputer has two protocol variants. `V1` is the default; `V2` is selected only when `model == PERDIX3`. The Peregrine TX model is 13, Perdix 3 is 14, so the Peregrine TX uses **V1**. ([`src/shearwater_common.h` L45–58](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.h#L45-L58), [`src/shearwater_common.c` L72–96](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L72-L96))
- This explains two differences from Perdix 3 that matter: V1 uses a 1-byte length field and **does** have the 2-byte BLE segmentation prefix; V2 has a 16-bit length field and no BLE prefix. ([commit `b924092061` / `661cb6e502`](https://github.com/libdivecomputer/libdivecomputer/commit/661cb6e502), [same file L164–170](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L164-L170))

### 4.2 SLIP + packet header

Constants from `src/shearwater_common.c` @2f47aea:

| Item | Value |
|---|---|
| SLIP END | `0xC0` |
| SLIP ESC | `0xDB` |
| Escaped END | `0xDC` |
| Escaped ESC | `0xDD` |
| V1 max payload | `254` |
| V1 host→device header | `FF 01 <len+1> 00 <payload>` |
| V1 device→host header | `01 FF <len> 00 <payload>` where `len = payload length + 1` |
| Commands | RDBI `0x22`→`0x62`, WDBI `0x2E`→`0x6E`, upload init `0x35`→`0x75`, upload data `0x36`→`0x76`, upload exit `0x37`→`0x77`, NAK `0x7F` |

Sources: [L31–69](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L31-L69), [L357–438 (transfer)](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L357-L438). There is no checksum, CRC or sequence number in the packet layer; integrity relies on the link and the header length check ([L370–438](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L370-L438)).

### 4.3 BLE segmentation prefix and chunk size

- When the transport is BLE and the protocol is not V2, `shearwater_common_slip_write` prepends 2 bytes to every GATT write: byte 0 = total number of BLE packets/frames making up this SLIP frame, byte 1 = index of this packet starting at 0. Sizing counts the trailing `C0` and escape expansion. The write buffer is 20 bytes, so each frame carries at most 18 SLIP-encoded bytes after the 2-byte prefix. ([`src/shearwater_common.c` L161–250](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L161-L250))
- The corresponding read buffer is 514 bytes; for every read chunk the code skips the first 2 bytes (`offset = 2`) and then de-SLIPs, relying on the `C0` END rather than the prefix count. It does not validate the read prefix. ([same file L255–355](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L255-L355))
- Commit `06120b0a3a` rationale: "For maximum compatibility, use the minimum ATT MTU size (23 bytes) for sending and the maximum ATT MTU size (517 bytes) for receiving. The corresponding payload size is always 3 bytes smaller (20 and 514 bytes)." It changed the write buffer from 32 to 20 bytes and the read buffer from 256 to 514. ([commit `06120b0a3a`](https://github.com/libdivecomputer/libdivecomputer/commit/06120b0a3a))

**Important version note:** libdivecomputer `v0.9.0`'s `shearwater_common.c` used `unsigned char buffer[32]` for BLE writes, not 20. If you vendor `v0.9.0`, its BLE writes can exceed the default ATT payload of 20 on Apple platforms. Use master (post-`06120b0a3a`) or cap writes at 20 bytes yourself. ([`v0.9.0 src/shearwater_common.c` L136–240](https://github.com/libdivecomputer/libdivecomputer/blob/v0.9.0/src/shearwater_common.c#L136-L240), [commit `06120b0a3a`](https://github.com/libdivecomputer/libdivecomputer/commit/06120b0a3a))

### 4.4 Observed real Peregrine TX frames

All hex below is from the Diving Log capture (after pairing, CCCD enabled at 00:03.853):

| Step | Direction | Bytes |
|---|---|---|
| RDBI serial (`0x8010`) | host→device | `01 00 FF 01 04 00 22 80 10 C0` |
| serial response | device→host | `01 00 01 FF 0C 00 62 80 10 39 41 34 34 45 39 42 35 30 C0` (ASCII `9A4E9B50`) |
| RDBI firmware (`0x8011`) | host→device | `01 00 FF 01 04 00 22 80 11 C0` |
| firmware response | device→host | `01 00 01 FF 10 00 62 80 11 56 31 30 32 20 43 6C 61 73 73 69 63 C0` (`V102 Classic`) |
| RDBI hardware (`0x8050`) | host→device | `01 00 FF 01 04 00 22 80 50 C0` |
| hardware response | device→host | `01 00 01 FF 06 00 62 80 50 81 3A C0` (`0x813A`) |
| RDBI log-upload descriptor (`0x8021`) | host→device | `01 00 FF 01 04 00 22 80 21 C0` |
| descriptor response | device→host | `01 00 01 FF 0D 00 62 80 21 01 80 00 00 00 00 02 00 80 C0` (`base_addr = 0x80000000`) |
| upload init, manifest | host→device | `01 00 FF 01 0B 00 35 00 34 E0 00 00 00 00 06 00 C0` (flag `00`, addr `0xE0000000`, size `0x000600`) |
| init response | device→host | `01 00 01 FF 04 00 75 10 82 C0` (length nibble 1, max block `0x82` = 130) |
| fetch block 1 | host→device | `01 00 FF 01 03 00 36 01 C0` |
| block 1 response (chunk 0 of 2) | device→host | `02 00 01 FF 83 00 76 01 A5 C4 00 26 …` (77 bytes total; BLE prefix `02 00` = 2 chunks, index 0) |
| block 1 response (chunk 1 of 2) | device→host | `02 01 … C0` (prefix `02 01`, SLIP END `C0`) |
| upload exit | host→device | `01 00 FF 01 02 00 37 C0` |
| exit response | device→host | `01 00 01 FF 03 00 77 00 C0` |
| dive upload init (compressed) | host→device | `01 00 FF 01 0B 00 35 10 34 80 0B CC 00 FF FF FF C0` (flag `0x10`, addr `0x800BCC00`, size `0xFFFFFF`) |
| dive init response | device→host | `01 00 01 FF 04 00 75 10 92 C0` (max block `0x92` = 146) |
| dive block chunks | device→host | 3 notifications prefixed `03 00`, `03 01`, `03 02`, each 77 bytes |
| end session (WDBI `0x9020`) | host→device | `01 00 FF 01 05 00 2E 90 20 00 C0` (no response requested) |

Sources: [Diving Log capture lines 38–50, 51–53, 54–58, 89–92, 1110–1117](https://www.divinglog.com/phpbb/download/file.php?id=1177). Note a `read` log line shows the complete packet including its 2-byte BLE prefix; the first chunk of a multi-chunk response has prefix `02 00`/`03 00`.

**Stated (setup sequence):** Before the first command libdivecomputer configures 115200 8N1 (a no-op over BLE, but the iostream API requires it), sets a 3000 ms timeout, sleeps 300 ms, and purges both directions. ([`src/shearwater_common.c` L72–100](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L72-L100))

**Inference / caution (multi-frame host writes):** In master's `slip_write`, `nframes` is computed as `ceil(count / 20)` (count includes the final `C0` and escape expansion), while the loop actually flushes at 20 buffer bytes = 2 prefix + 18 payload bytes. For a request whose encoded length is 19–20 bytes the declared frame count could disagree with the number of actual GATT writes. This is never exercised by libdivecomputer's downloader, whose largest request (`upload init`) is 17 hex bytes and fits one write. **Keep every host→device request to one 20-byte write (≤18 encoded bytes after the prefix) or verify multi-frame host writes against hardware.** ([same file L161–250](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L161-L250))

---

## 5. Command sequence to enumerate and download dives

### 5.1 Command payloads

| Command | Host payload | Device response payload | Notes |
|---|---|---|---|
| RDBI | `22 <id hi> <id lo>` | `62 <id hi> <id lo> <data>` | `n == 3 && response[0] == 0x7F && response[1] == 0x22` is a NAK with error code at `response[2]`; mapped to `DC_STATUS_UNSUPPORTED` |
| WDBI | `2E <id hi> <id lo> [data]` | `6E <id hi> <id lo>` | NAK `7F 2E <code>` |
| Upload init | `35 <compression flag> 34 <addr:4 BE> <size:3 BE>` | `75 <n<<4> <max block length: n BE>` | flag `0x10` = compressed, `0x00` = raw; `size` 3 bytes big-endian; `0xFFFFFF` means until end of object |
| Upload data | V1: `36 <seq>` | `76 <seq> <data>` | `seq` starts at 1; libdivecomputer increments an `unsigned char` |
| Upload exit | `37` | `77 00` | must be `n == 2` and `response[1] == 0x00` |

Sources: [`src/shearwater_common.c` L54–69, L441–585, L589–690](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L589-L690). The upload-init response length is variable: high nibble of byte 1 gives the byte count of the big-endian max-block field (max 4 bytes). ([commit `661cb6e502`](https://github.com/libdivecomputer/libdivecomputer/commit/661cb6e502))

### 5.2 Data item IDs

| ID | Constant | Size / encoding | Source |
|---|---|---|---|
| `0x8010` | `ID_SERIAL` | 8 ASCII hex chars, converted to a 4-byte number | [`src/shearwater_common.h` L34–40](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.h#L34-L40), [`src/shearwater_petrel.c` L162–178](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L162-L178) |
| `0x8011` | `ID_FIRMWARE` | variable ASCII, e.g. `V102 Classic`; variable-size RDBI added in `db25c15c8f` | [same `petrel.c` L180–190](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L180-L190), [commit `db25c15c8f`](https://github.com/libdivecomputer/libdivecomputer/commit/db25c15c8f) |
| `0x8050` | `ID_HARDWARE` | 2 bytes BE; used by `v0.9.0` to map to model | [v0.9.0 `shearwater_common.c`](https://github.com/libdivecomputer/libdivecomputer/blob/v0.9.0/src/shearwater_common.c), [capture line 45](https://www.divinglog.com/phpbb/download/file.php?id=1177) |
| `0x8060` | `ID_MODEL` | 1 byte; used by current master | [commit `f351434cff`](https://github.com/libdivecomputer/libdivecomputer/commit/f351434cff), [`src/shearwater_petrel.c` L192–199](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L192-L199) |
| `0x8021` | `ID_LOGUPLOAD` | 9 bytes; `base_addr = uint32_be(response + 1)` | [`src/shearwater_common.h` L36](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.h#L36), [capture lines 49–50](https://www.divinglog.com/phpbb/download/file.php?id=1177) |
| `0x9030` | `ID_TIME_LOCAL` | 4 bytes: Unix time, computer-local | [`src/shearwater_common.h` L42–45](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.h#L42-L45), [`shearwater_common_timesync_local` L700–735](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L700-L735) |
| `0x9031/2/3` | `ID_TIME_UTC/OFFSET/DST` | 4 bytes each: UTC time, timezone offset in minutes, DST | [`shearwater_common_timesync_utc` L737–800](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L737-L800) |

(Line numbers in `shearwater_common.h`: `ID_SERIAL 0x8010`, `ID_FIRMWARE 0x8011`, `ID_LOGUPLOAD 0x8021`, `ID_HARDWARE 0x8050`, `ID_MODEL 0x8060`, `ID_TIME_LOCAL 0x9030`, `ID_TIME_UTC 0x9031`, `ID_TIME_OFFSET 0x9032`, `ID_TIME_DST 0x9033`.)

### 5.3 Session flow (libdivecomputer `shearwater_petrel_device_foreach`)

1. **RDBI serial** (`0x8010`, exact 8 bytes), convert ASCII hex to a 4-byte serial.
2. **RDBI firmware** (`0x8011`, variable length up to 12 in master), parse the leading digits after `V` into a firmware number.
3. **RDBI model** (`0x8060` in master; `0x8050` hardware in `v0.9.0`).
4. **RDBI log-upload descriptor** (`0x8021`, 9 bytes); `base_addr = uint32_be(response+1)`.
   - `0x80000000` → PNF ("new Petrel Native Format with final record"), use as-is.
   - `0xC0000000`, `0x90000000`, `0xDD000000` → "Predator-Like Format", set `base_addr = 0xC0000000`.
   - anything else → `DC_STATUS_DATAFORMAT` ("Unknown logbook format").
5. **Manifest loop:** `shearwater_common_download(MANIFEST_ADDR = 0xE0000000, MANIFEST_SIZE = 0x600, compression = 0)`. Walk 32-byte records:
   - header `uint16_be` at offset 0: `0xA5C4` = live dive; `0x5A23` = deleted dive (skip, count it); any other value stops processing this page.
   - at offset +4, 4-byte fingerprint; if equal to the configured fingerprint, stop (incremental download).
   - at offset +20, 4-byte big-endian dive address relative to `base_addr`.
   - Page size is `0x600` = 48 × `0x20` records; continue downloading pages while a page contained 48 records.
6. **Dive loop:** for each non-deleted manifest record, `shearwater_common_download(base_addr + address, DIVE_SIZE = 0xFFFFFF, compression = 1)`; decompress (LRE then XOR); call back with the raw decompressed data. The fingerprint passed to the callback is `buf + 12` for 4 bytes (the start-time/fingerprint field in opening record 0).
7. **Exit each upload** with `37`; on completion (or for the next dive) loop to step 6.
8. **Close:** send WDBI `0x9020` with one data byte `00` and no response (`2E 90 20 00`). The observed Windows session then disconnects.

Sources: [`src/shearwater_petrel.c` L34–40, L120–130, L162–229, L234–350](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L234-L350), [`src/shearwater_common.c` L441–585](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L441-L585), [capture lines 49–53, 89–92, 362–366, 1110–1117](https://www.divinglog.com/phpbb/download/file.php?id=1177).

**Observed timings/sizes in the Peregrine TX capture:** manifest = 12 blocks of 128 data bytes (init max block `0x82` = 130 including `76 seq`), returning the full 1536-byte manifest; each dive = compressed blocks of 144 data bytes (init max `0x92` = 146 including `76 seq`), ~67 blocks for a dive that decompressed to 16,128 bytes (372 samples); five dives downloaded in about 1 minute 40 seconds. ([capture lines 92–362, 1110–1117](https://www.divinglog.com/phpbb/download/file.php?id=1177); the 16,128-byte / 372-sample figures are from decoding that capture with the libdivecomputer algorithm — **observed**.)

**Timesync (optional, not needed to import):** current master compares `model` to `TERIC`, `TERN`, `PERDIX3` and uses `ID_TIME_UTC`/offset/DST for those, otherwise `ID_TIME_LOCAL`. Peregrine TX is model 13, so it falls in the `ID_TIME_LOCAL` branch. ([`src/shearwater_petrel.c` L365–380](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_petrel.c#L365-L380))

### 5.4 Compression

- **LRE (zero-run):** interpret the payload as a stream of 9-bit values, most-significant bit first. A value with bit 8 set emits its low 8 bits as a literal byte. Value `0` ends the stream. Any other value (1–255) emits that many zero bytes. The total bit count must be a multiple of 9. ([`src/shearwater_common.c` L103–147](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L103-L147))
- **XOR delta:** after LRE, for `i = 32 .. size-1`, `data[i] ^= data[i-32]`. The first 32 bytes are unchanged. ([same file L149–159](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L149-L159))
- For compressed uploads, the LRE stream can signal end-of-stream before `size` bytes are consumed; libdivecomputer stops fetching blocks when the LRE decoder sets `done`. ([`src/shearwater_common.c` L505–567](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_common.c#L505-L567))

---

## 6. Binary dive log format (PNF)

### 6.1 Record grid and record types

- PNF is selected when the first two bytes of the dive buffer are **not** `0xFFFF` (the Petrel/Peregrine family always uses PNF; `pnf = petrel ? array_uint16_be(data) != 0xFFFF : 0`). The dive is a flat array of **32-byte records** walked from offset 0 to `size`. ([parser L365–430 @2f47aea](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L365-L430))
- Record type is byte 0 of each 32-byte record in PNF (`type = pnf ? data[offset] : 0x01`). Unknown record types are skipped by the loop. ([parser L431](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L431))

| Type | Meaning |
|---|---|
| `0x01` | Dive sample |
| `0x02` | Freedive sample (four 8-byte samples packed in one 32-byte record) |
| `0x03` | Avelo sample (added on master; not relevant to Peregrine TX) |
| `0x10`–`0x19` | Opening records 0–9 |
| `0x20`–`0x29` | Closing records 0–9 |
| `0x30` | Info event (compass bearing / bookmark) |
| `0xE1` | Extended dive sample (tank pressures for tanks 2–3 and HP CCR tanks 4–5) |
| `0xFF` | Final record (device model, serial, firmware) |

Source: [parser L39–64](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L39-L64). In the observed FW V102 Peregrine TX dive, records `0x10`–`0x19` and `0x20`–`0x29` were all present (plus many unknown types `0x51`, `0x70`–`0x75`, `0x80`–`0x87`, `0xA0`, `0xA1` that libdivecomputer ignores). ([observed decode of Diving Log capture](https://www.divinglog.com/phpbb/download/file.php?id=1177))

### 6.2 Header (opening) records — what libdivecomputer reads

Offsets are from the start of the 32-byte record. All multi-byte integers are big-endian. `opening[n]` is the offset of record `0x10+n`.

| Record | Field | Offset | Encoding |
|---|---|---|---|
| `0x10` | Date/time | +12 (4 bytes) | uint32 Unix ticks; parsed with `dc_datetime_gmtime` (UTC) |
| `0x10` | Units | +8 | `0` = metric, `1` = imperial |
| `0x10` | GF low/high | +4, +5 | bytes (for Bühlmann GF deco model) |
| `0x10` | Gas O2 percentages (mixes 0–9) | +20..+29 | one byte per mix, percent (e.g. 21) |
| `0x10` | Gas He for mixes 0–1 | +30, +31 | percent |
| `0x11` | Gas He for mixes 2–9 | +1..+8 | percent |
| `0x11` | Atmospheric pressure | +16 (2 bytes) | uint16, mbar; libdivecomputer reports `/1000.0` |
| `0x12` | Decompression model | +18 | 0 GF/Bühlmann, 1 VPM-B, 2 VPM-B+GF, 3 DCIEM |
| `0x13` | Water density | +3 (2 bytes) | uint16 kg/m³; `1000` → fresh, anything else → salt; value emitted as density |
| `0x13` | O2 sensor calibration base | +6 | bitmask + three uint16 BE values (CCR only) |
| `0x14` | Log version | +16 | byte (see §6.7) |
| `0x14` | Gas on/off bitmask | +17 (2 bytes) | uint16; bit `i` = gas `i` enabled |
| `0x14` | AI mode | +28 | `0` off, `4` HP CCR, `5` on (`6` on/GPS in master) |
| `0x14` | GTR mode | +29 | byte; `popcount >= 2` → sidemount; bits 0–3 mark tanks 0–3 sidemount |
| `0x14` | Dive mode | +1 | read for `logversion >= 8` |
| `0x15` | Sample interval | +23 (2 bytes) | uint16 milliseconds (default 10000; observed 10000) |
| `0x15` | Tank 0 serial | +1 (3 bytes) | BCD → decimal (6 digits) |
| `0x15` | Tank 0 max pressure | +6 (2 bytes) | uint16 (raw; see §6.6, observed psi) |
| `0x15` | Tank 0 reserve pressure | +8 (2 bytes) | uint16 (raw; observed psi) |
| `0x15` | Tank 1 serial / max / reserve | +10 (3), +15 (2), +17 (2) | as tank 0 |
| `0x15` | Teric timezone/DST | +26 (int32), +30 (byte) | only used when `model == TERIC && logversion >= 9` |
| `0x16` | Tank 0 enabled, name | +19, +20..+21 | byte, 2 ASCII chars (e.g. `T1`), `logversion >= 13` |
| `0x16` | Tank 1 enabled, name | +22, +23..+24 | byte, 2 ASCII chars, `logversion >= 13` |
| `0x16` | Tank 2 serial / max / reserve | +25 (3), +28 (2), +30 (2) | `logversion >= 13` |
| `0x17` | Tank 2 enabled, name | +1, +2..+3 | `logversion >= 13` |
| `0x17` | Tank 3 serial / max / reserve / enabled / name | +4 (3), +7 (2), +9 (2), +11, +12..+13 | `logversion >= 13` |

Sources: [parser L321–330 (datetime)](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L321-L330), [L545–640 (opening records)](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L545-L640), [L654–760 (required records, model, fields)](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L654-L760), [L900–920 (sample interval)](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L900-L920). Records `0x10`–`0x14` are required (missing → `DC_STATUS_DATAFORMAT`); records `0x15`–`0x19` are optional. ([parser L650–664](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L650-L664))

**Observed in the capture (record 0x14 fields):** logversion `17`, gas bitmask `0x0001` (gas 0 on), AI mode `5` (on), GTR mode `1` (T1 for GTR/SAC), units `0` (metric), GF `50/85`, density `1020`, atmospheric from record `0x11`; sample interval `10000` ms; tank 0 serial `210634`, max `3002`, reserve `725`; tanks 1–3 disabled with names `T2`/`T3`/`T4`; gas 0 O2 `21`, He `0`. ([decode of Diving Log capture, records 0–9](https://www.divinglog.com/phpbb/download/file.php?id=1177))

### 6.3 Closing and final records

| Record | Field | Offset | Encoding |
|---|---|---|---|
| `0x20` (closing 0) | Max depth | +4 (2 bytes) | uint16; PNF divides by 10 (0.1 m or 0.1 ft depending on units) |
| `0x20` (closing 0) | Dive time | +6 (3 bytes) | uint24 BE seconds in PNF |
| `0xFF` (final) | Serial | +2 (4 bytes) | uint32 BE |
| `0xFF` (final) | Firmware | +10 | BCD byte (e.g. `0xA2` → 102) |
| `0xFF` (final) | Model | +13 | byte (13 = Peregrine TX) |

Sources: [parser L779–792](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L779-L792), [L696–704](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L696-L704), [`src/array.c` `bcd2dec` L380–383](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/array.c#L380-L383). In the capture, closing 0 held raw depth `206` → 20.6 m and dive time `3111` s (51:51); the final record held serial `2588842832`, model `13`, firmware BCD `0xA2`. ([decode of capture](https://www.divinglog.com/phpbb/download/file.php?id=1177))

### 6.4 Dive sample record `0x01` (32 bytes)

Byte offsets from the start of the record (including type byte at 0); this is the parser's `offset + pnf + N` layout with `pnf = 1`.

| Offset | Field | Encoding / units |
|---|---|---|
| 0 | Record type | `0x01` |
| 1–2 | Depth | uint16 BE, 0.1 m (metric) or 0.1 ft (imperial) |
| 3–4 | Deco stop depth | uint16 BE; 0 = no deco stop → reported as NDL |
| 5–6 | Time to surface | uint16 BE minutes |
| 7 | Circuit PPO2 | byte / 100 (CCR only) |
| 8 | Gas O2 | percent (byte) |
| 9 | Gas He | percent (byte) |
| 10 | Deco stop time | byte minutes |
| 12 | Status flags | bit 0 `GASSWITCH`, bit 1 `PPO2_EXTERNAL`, bit 2 `SETPOINT_HIGH`, bit 3 `SC`, bit 4 `OC`; `ccr = (status & OC) == 0` |
| 14 | Temperature | signed byte, °C (metric) or °F (imperial); libdivecomputer has a negative-temperature correction (`if < 0 then += 102; clamp > 0 to 0`) |
| 13, 15, 16 | O2 sensor cells | bytes × calibration (CCR only) |
| 19 | Setpoint | byte / 100 (CCR, Petrel family) |
| 23 | CNS | byte / 100 |
| 28–29 | Tank 0 (T1) pressure | uint16 BE, see §6.6 |
| 20–21 | Tank 1 (T2) pressure | uint16 BE, see §6.6 |
| 22 | RBT / GTR | byte minutes; libdivecomputer reports only when `< 0xF0` |

Sources: [parser L938–1090](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L938-L1090) (depth L943, temperature L951, status L966, CNS L1009, gas L1014–1015, deco L1032–1044, tank idx `{27,19}` L1050, pressure L1062, RBT L1081). In the captured dive, the first sample's T1 field was `0xFFFE` (no comms 90 s+) before settling at `0x0572` (= 1394 × 2 psi = 2788 psi), T2 was `0xFFFF` (AI off), and the RBT byte was `0xFA` → `0xF9`. ([decode of capture](https://www.divinglog.com/phpbb/download/file.php?id=1177))

### 6.5 Extended sample record `0xE1`

- Record offsets 1–2 and 3–4 (parser `offset + pnf + i*2`, `i = 0,1`; `pnf = 1` skips the type byte) hold tank 2 and tank 3 pressure words when `logversion >= 13`. Same encoding/special codes as tanks 0–1; tank IDs `2 + i`. ([parser L1101–1116](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1101-L1116))
- Record offsets 5–6 and 7–8 (`offset + pnf + 4 + i*2`) hold HP CCR tanks 4 (diluent) and 5 (oxygen) when `logversion >= 14`. ([parser L1117–1128](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1117-L1128))
- The observed Peregrine TX dive had **no** `0xE1` records because only T1 was active; T2–T4 had no pressure samples. ([decode of capture](https://www.divinglog.com/phpbb/download/file.php?id=1177))

### 6.6 Air Integration (Swift transmitter) data

**What the AI system is (vendor):**

- "Data is transmitted using low-frequency (38kHz) radio frequency communications. A receiver in the Peregrine TX accepts this data and formats it for display." "The communication is one-way. The transmitter sends data to the Peregrine TX, but the dive computer does not send any data to the transmitter." ([manual Rev C §10.1](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))
- The Peregrine TX supports up to **4 transmitters**, each with a unique **6-digit serial number**; you pair by entering the serial under System Setup → AI Setup → Tx Setup (`T1 Serial #`), one-time and permanently stored. AI mode Off powers the subsystem down; AI mode On adds about 10% power consumption (or ~25% when searching for a paired transmitter). ([manual §10.2, §12.3](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf), [Shearwater AI Quick Start Guide](https://shearwater.com/pages/ai-quickstart-guide))
- Pressure is transmitted roughly every 5 seconds; transmitter turns on with pressure >3.5 bar (50 psi) and off after 2 minutes without pressure. ([manual §10.2, §10.8](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))
- Features and logged data include pressure, GTR and SAC, sidemount support, reserve/critical pressure warnings. ([manual §10](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))

**Binary encoding (libdivecomputer):**

- 16-bit pressure word: values `>= 0xFFF0` are special codes — `0xFFFF` AI is off, `0xFFFE` no comms for 90 s+, `0xFFFD` no comms for 30 s, `0xFFFC` transmitter not paired. Regular values: top 4 bits = battery level (`0` normal, `1` critical, `2` warning), low 12 bits = pressure in units of 2 psi. libdivecomputer masks `& 0x0FFF` (ignores battery bits) and reports `pressure * 2 * PSI / BAR`. ([parser L483–502, L1050–1069](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1050-L1069))
- Tank 0/1 words are in sample record `0x01` at offsets 28–29 and 20–21 respectively; tank 2/3 words are in `0xE1` at record offsets 1–2 and 3–4. Only tanks with at least one non-zero regular pressure sample become "active" and are exposed (`DC_FIELD_TANK_COUNT` counts active tanks only; a tank configured but never received will not be reported). ([parser L494–505, L735–746, L1050–1069, L1101–1116](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1050-L1116))
- Tank metadata: 6-digit BCD serial for tanks 0/1 (opening `0x15`), tanks 2/3 (opening `0x16`/`0x17` for `logversion >= 13`); 2-character tank name for all four (`T1`–`T4` or `S1`/`B1`/`O1`/`D1` per manual rename options) in opening `0x16`/`0x17`. `pressure_max` and `pressure_reserve` are parsed into internal fields but are not included in `DC_FIELD_TANK` output. ([parser L605–637, L805–827](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L605-L637), [manual §10.3, §12.3](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))
- **Inference on max/reserve units:** the captured tanks held `0x0BBA` (3002) and `0x02D5` (725). The manual's rated-pressure example uses 207 bar (207 × 14.5038 ≈ 3002 psi) and its default reserve is "50 bar (725 psi)". This strongly indicates both fields are stored as **psi**, not bar or 2-psi units. No comment in libdivecomputer states the units.
- AI mode (`opening[4]+28`) selects which tank IDs the sample pressure words map to: `AI_HPCCR` (4) remaps tanks 0–1 to IDs 4–5; `AI_ON` (5) uses 0–1; `AI_ON_GPS` (6) exists in master for Swift GPS. GTR mode (`+29`) with two or more bits marks sidemount tanks; `popcount >= 2` triggers sidemount usage on the selected tanks. ([parser L571–603, L90–92](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L571-L603))
- **Observed:** the capture's dive had AI mode 5, GTR mode 1, T1 serial 210634, T1 max 3002, T1 reserve 725, T1 name `T1`; T2–T4 disabled. ([decode of capture](https://www.divinglog.com/phpbb/download/file.php?id=1177))

**What libdivecomputer does not expose:** there is no SAC field in the parser or `dc_sample_value_t` handling in `shearwater_predator_parser.c`; only pressure (`DC_SAMPLE_PRESSURE`) and RBT/GTR (`DC_SAMPLE_RBT`). Although the manual says the computer logs SAC, its binary location/encoding was **not found** in the sources reviewed. ([parser L1047–1084](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1047-L1084), [manual §10](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))

### 6.7 Log version gating and observed version

`logversion` is read from opening record `0x14` at byte +16; the parser then gates fields:

| Condition | Effect |
|---|---|
| `>= 7` | AI mode (`opening[4]+28`) and sample pressure words are parsed |
| `>= 8` | Dive mode read from `opening[4]+1` |
| `>= 9` | Sample interval from `opening[5]+23`; tank serials for tanks 0/1; Teric timezone offset/DST |
| `>= 13` | Tank 2/3 metadata (opening 6/7) and `0xE1` tank 2/3 pressure words |
| `>= 14` | HP CCR tank 4/5 pressure words in `0xE1` |
| `>= 17` | GNSS fix in opening/closing record 9 (master; for GNSS-capable models/transmitters) |

Sources: [parser L900–920, L565–640, L1101–1128](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L900-L920); [master `NRECORDS 10`, `OPENING_8/9`, `CLOSING_8/9`, `M_AVELO`, `AI_ON_GPS`](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L39-L64). **Observed:** the captured Peregrine TX dive (FW V102) had logversion **17** and included opening/closing records `0x18`/`0x19` and `0x28`/`0x29`. libdivecomputer `v0.9.0`'s parser only knows `NRECORDS 8` and silently skips unknown record types, so it can still parse the core fields, but it does not interpret records 8/9.

### 6.8 Dive mode, gas mixes and deco model

- **Dive modes** (`divemode` constants): `M_CC=0`, `M_OC_TEC=1`, `M_GAUGE=2`, `M_PPO2=3`, `M_SC=4`, `M_CC2=5`, `M_OC_REC=6`, `M_FREEDIVE=7` (master adds `M_AVELO=12`). Mapping to libdivecomputer: CC/CC2 → `DC_DIVEMODE_CCR`, SC → SCR, OC_TEC/OC_REC → OC, GAUGE/PPO2 → GAUGE, FREEDIVE → FREEDIVE. Mode comes from header byte `opening[4]+1` when `logversion >= 8`, otherwise derived from sample status bits (`ccr = (status & OC) == 0`, `SC` bit distinguishes SCR). ([parser L62–86, L838–862](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L838-L862))
- **Gas mixes:** up to 10 fixed mixes (indices 0–9) from `opening[0]`/`opening[1]` (O2/He percent); mixes 5–9 are diluent mixes. A gas is active if it is enabled in the `opening[4]` bitmask or appears in a sample gas-change; mixes with O2=0 and He=0 are dropped; diluent mixes are dropped in non-CCR modes. `ngasmixes` ≤ 20. (`NFIXED 10`, `NGASMIXES 20`.) ([parser L545–563, L593–595, L722–733, L793–801](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L722-L733))
- **Deco model:** `GF=0` → `DC_DECOMODEL_BUHLMANN` with `params.gf.low/high` at `opening[0]+4,+5`; `VPMB=1`/`VPMB_GFS=2` → VPM with conservatism at `opening[2]+19`; `DCIEM=3` → DCIEM. ([parser L863–880](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L863-L880))
- **Salinity:** density `1000` → fresh, otherwise salt; the raw density (e.g. 1020 in the capture) is also emitted. Manual: settings are Fresh / EN13319 (default) / Salt; this only affects displayed depth, not decompression. So libdivecomputer collapses the default EN13319 setting into "salt". ([parser L828–836](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L828-L836), [manual §12.1](https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf))
- **Info event `0x30`:** event byte at +1; when event == 38 (`INFO_EVENT_TAG_LOG`), word at +8 is compass bearing (if not `0xFFFFFFFF`) and word at +12 is a bookmark tag. ([parser L1156–1174](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/src/shearwater_predator_parser.c#L1156-L1174))

---

## 7. Apple CoreBluetooth constraints (macOS, iOS, iPadOS)

### 7.1 Platform matrix

| Topic | iOS / iPadOS | macOS (native) | iPad app on macOS | Mac Catalyst |
|---|---|---|---|---|
| Bluetooth usage description | `NSBluetoothAlwaysUsageDescription` required (iOS/iPadOS 13+); missing key crashes app | `NSBluetoothAlwaysUsageDescription` required (macOS 11+) | Inherits iOS app's key | Adds macOS key; sandbox + hardened runtime auto-added |
| Runtime permission | System prompt; user can revoke in Settings → Privacy & Security → Bluetooth; denied → `CBManagerState.unauthorized` | macOS Privacy & Security → Bluetooth list ("Allow apps to use Bluetooth on this Mac") | — | macOS TCC |
| Sandbox entitlement | none required | `com.apple.security.device.bluetooth` if sandboxed; App Sandbox required for Mac App Store | — | auto sandbox |
| Background BLE | `UIBackgroundModes` = `bluetooth-central` (iOS/iPadOS/visionOS) | Background Modes capability not available for macOS apps | "Core Bluetooth background execution modes aren't supported in iPad apps running on macOS" | no macOS background mode |
| State restoration relaunch | `CBCentralManagerOptionRestoreIdentifierKey` + `willRestoreState`; TN3115 rules; iOS 26+ AccessorySetupKit-only | Symbol availability lists macOS 10.13+, but Apple describes restoration as an iOS feature — unclear | — | unclear |

Sources: [NSBluetoothAlwaysUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription), [NSBluetoothPeripheralUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothperipheralusagedescription), [Core Bluetooth overview](https://developer.apple.com/documentation/corebluetooth), [Configuring background execution modes](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes), [UIBackgroundModes](https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes), [com.apple.security.device.bluetooth](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.bluetooth), [Configuring the macOS App Sandbox](https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox), [Apple Support: Bluetooth privacy on iPhone/iPad](https://support.apple.com/en-us/102267), [Apple Support: Change Privacy & Security settings on Mac](https://support.apple.com/guide/mac-help/mchl211c911f/mac), [TN3115](https://developer.apple.com/documentation/technotes/tn3115-bluetooth-state-restoration-app-relaunch-rules)

### 7.2 Permissions and Info.plist / entitlements

- **iOS/iPadOS:** `NSBluetoothAlwaysUsageDescription` — "A message that tells people why the app needs access to Bluetooth… This key is required if your app uses the device's Bluetooth interface." Only for deployment targets before iOS 13 do you also need `NSBluetoothPeripheralUsageDescription`. Apple's Core Bluetooth overview: "Your app will crash if its `Info.plist` doesn't include usage description keys for the types of data it needs to access. To access Core Bluetooth APIs on apps linked on or after iOS 13, include the `NSBluetoothAlwaysUsageDescription` key." ([NSBluetoothAlwaysUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription), [Core Bluetooth overview](https://developer.apple.com/documentation/corebluetooth))
- **Permission prompt:** Starting iOS 13/iPadOS 13, an app must ask permission to use Bluetooth; the prompt includes the purpose string; users can revoke in Settings → Privacy & Security → Bluetooth. A denied app sees `CBManagerState.unauthorized` ("the application isn't authorized to use the Bluetooth low energy role"). ([Apple Support 102267](https://support.apple.com/en-us/102267), [`CBManagerState.unauthorized`](https://developer.apple.com/documentation/corebluetooth/cbmanagerstate/unauthorized))
- **macOS:** `NSBluetoothAlwaysUsageDescription` lists macOS 11.0+ as a supported platform and says the key is required if the app uses the device's Bluetooth interface. macOS exposes a Bluetooth privacy list in System Settings ("Allow apps to use Bluetooth on this Mac"). ([NSBluetoothAlwaysUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription), [Apple Support Mac privacy guide](https://support.apple.com/guide/mac-help/mchl211c911f/mac))
- **macOS sandbox:** `com.apple.security.device.bluetooth` ("A Boolean value indicating whether your app may interact with Bluetooth devices", macOS 10.7+) is required for a sandboxed app. App Sandbox is "an App Store requirement for any app that you submit to the Mac App Store"; Mac Catalyst automatically adds App Sandbox and Hardened Runtime to the macOS target. An unsandboxed Developer ID app does not use this entitlement, but still needs the usage description and the user's Bluetooth privacy grant. ([entitlement doc](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.bluetooth), [Configuring the macOS App Sandbox](https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox), [App Sandbox](https://developer.apple.com/documentation/security/app-sandbox))
- **Real-world example (Subsurface):** iOS `Info.plist.in` has `UIBackgroundModes` = `bluetooth-central`, `NSBluetoothAlwaysUsageDescription`, and the legacy `NSBluetoothPeripheralUsageDescription`; the macOS plist has `NSBluetoothAlwaysUsageDescription`. The repository's only macOS entitlements file is a dev file with `com.apple.security.cs.disable-library-validation`, and no App Sandbox entitlement is configured in the repo's macOS build. ([`packaging/ios/Info.plist.in` L43–49](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/packaging/ios/Info.plist.in#L43-L49), [`cmake/Modules/MacOSXBundleInfo.plist.in` L39–40](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/cmake/Modules/MacOSXBundleInfo.plist.in#L39-L40), [`entitlements-mac-dev.plist`](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/entitlements-mac-dev.plist))

### 7.3 Scanning, connecting and identifying

- **Service-filtered scan is the recommended default:** Apple says "The recommended practice is to populate the `serviceUUIDs` parameter rather than leaving it `nil`", and for background scanning it is mandatory: "To do this, your app must explicitly scan for one or more services by specifying them in the `serviceUUIDs` parameter. The CBCentralManager scan option has no effect while scanning in the background." ([`scanForPeripherals(withServices:options:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals(withservices:options:))
- **Duplicates option:** `CBCentralManagerScanOptionAllowDuplicatesKey` disables coalescing of repeated discoveries; Apple warns it hurts battery life and says it is ignored in the background. ([option doc](https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerscanoptionallowduplicateskey), [archived background guide](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html))
- **Connection attempts do not time out:** `connect(_:options:)` "Attempts to connect to a peripheral don't time out. To explicitly cancel a pending connection to a peripheral, call `cancelPeripheralConnection(_:)`." Canceling is nonblocking and does not guarantee physical disconnect because other apps may still hold a connection. ([`connect(_:options:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/connect(_:options:)), [`cancelPeripheralConnection(_:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/cancelperipheralconnection(_:)))
- **Re-finding a known device:** `retrievePeripherals(withIdentifiers:)` returns known peripherals by identifier; `retrieveConnectedPeripherals(withServices:)` returns system-connected peripherals matching services, including those connected by other apps, and you must still call `connect` locally. ([`retrievePeripherals(withIdentifiers:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/retrieveperipherals(withidentifiers:)), [`retrieveConnectedPeripherals(withServices:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/retrieveconnectedperipherals(withservices:)))
- **Identifiers are system-assigned UUIDs, not MACs:** "The first time a local manager encounters a peer, the system assigns the peer a UUID, represented by a new UUID object. Peers use UUID instances to identify themselves…" Subsurface's code confirms: on macOS/iOS "CoreBluetooth identifies peripherals by UUID rather than MAC address. On those platforms `address()` is always null." ([`CBPeer.identifier`](https://developer.apple.com/documentation/corebluetooth/cbpeer/identifier), [`core/qt-ble.cpp` L687–717 @e6ebf3c](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L687-L717))
- **Identifier stability caveat:** Apple's doc does not promise the UUID is stable across reinstalls or that it is visible to other apps. libdc-swift notes iOS "can rotate the [Suunto] Nautic's CBPeripheral UUID across sessions" and calls `retrieveConnectedPeripherals(withServices:)` to reconcile. For Shearwater, store the device serial/model/firmware alongside the UUID and re-discover by service + identity read after connecting. ([libdc-swift `BLEManager.swift` L856–868](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Sources/LibDCSwift/BLEManager.swift#L856-L868), [`CBPeer.identifier`](https://developer.apple.com/documentation/corebluetooth/cbpeer/identifier))

### 7.4 MTU, write length and flow control

- **No raw ATT MTU API in the reviewed docs:** CoreBluetooth exposes `CBPeripheral.maximumWriteValueLength(for:)` — "The maximum amount of data, in bytes, you can send to a characteristic in a single write type." (`CBCharacteristicWriteType` = `.withResponse` / `.withoutResponse`). I found no public Core Bluetooth property exposing the ATT MTU itself. ([`maximumWriteValueLength(for:)`](https://developer.apple.com/documentation/corebluetooth/cbperipheral/maximumwritevaluelength(for:)), [`CBCharacteristicWriteType`](https://developer.apple.com/documentation/corebluetooth/cbcharacteristicwritetype))
- **Write-type length restrictions are real:** `CBCharacteristicWriteType` says there are restrictions on the length of data you can write and points to the Bluetooth 4.0 spec (Vol 3, Part G §4.9.3–4 for with-response; §4.9.1–2 for without-response), with the tip: "When you write with a response, you can write a characteristic value that's longer than permitted when you write without a response." ([`CBCharacteristicWriteType`](https://developer.apple.com/documentation/corebluetooth/cbcharacteristicwritetype))
- **Write semantics:** with-response calls `peripheral(_:didWriteValueFor:error:)`; without-response "doesn't guarantee success" and gives no error callback. `canSendWriteWithoutResponse` indicates readiness; when it becomes false, a flush sets it true and calls `peripheralIsReady(toSendWriteWithoutResponse:)`. ([`writeValue(_:for:type:)`](https://developer.apple.com/documentation/corebluetooth/cbperipheral/writevalue(_:for:type:)), [`canSendWriteWithoutResponse`](https://developer.apple.com/documentation/corebluetooth/cbperipheral/cansendwritewithoutresponse))
- **Implementation evidence:** libdc-swift (1.24.0) chooses `.withoutResponse` if the characteristic supports it, otherwise `.withResponse`; before `.withoutResponse` writes it chunks to `peripheral.maximumWriteValueLength(for: .withoutResponse)` because "CoreBluetooth silently truncates a .withoutResponse write larger than maximumWriteValueLength rather than splitting it". It also notes that `canSendWriteWithoutResponse` can remain false (including after backgrounding), so it waits 0.5 s then writes anyway. Treat that 0.5 s policy as library behaviour, not an Apple guarantee. ([libdc-swift `BLEManager.swift` L283–392](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Sources/LibDCSwift/BLEManager.swift#L283-L392))
- **Fit with Shearwater:** libdivecomputer master sends at most 20 bytes per BLE write (2-byte prefix + 18 SLIP bytes); 20 bytes is the ATT payload at the minimum MTU of 23. So a Swift implementation does not need MTU negotiation for host→device requests; write 20-byte chunks and check `maximumWriteValueLength(for:) >= 20`. For device→host, notifications may be larger (observed 77-byte notifications with a negotiated MTU on Windows). Subsurface appends each `characteristicChanged` value as one packet, and libdivecomputer skips the first 2 bytes of each read chunk — i.e. the implementation assumes one GATT notification per `didUpdateValueFor` callback. Apple's docs do not state a packetisation guarantee. Under that assumption, accumulate bytes, strip the 2-byte prefix from each notification, and de-SLIP across notifications; the SLIP END (`C0`), not the prefix count, ends a frame. ([commit `06120b0a3a`](https://github.com/libdivecomputer/libdivecomputer/commit/06120b0a3a), [`writeValue(_:for:type:)`](https://developer.apple.com/documentation/corebluetooth/cbperipheral/writevalue(_:for:type:)), [Subsurface `core/qt-ble.cpp` L97–112](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/core/qt-ble.cpp#L97-L112), [capture lines 54–58](https://www.divinglog.com/phpbb/download/file.php?id=1177))
- **Notification enabling:** `setNotifyValue(_:for:)` enables notifications (not indications when both are offered) and the peripheral calls `peripheral(_:didUpdateNotificationStateFor:error:)`; then `peripheral(_:didUpdateValueFor:error:)` on changes. `CBPeripheralDelegate` has no required methods. ([`setNotifyValue(_:for:)`](https://developer.apple.com/documentation/corebluetooth/cbperipheral/setnotifyvalue(_:for:)), [`CBPeripheralDelegate`](https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate))
- **Disconnect invalidation:** after `centralManager(_:didDisconnectPeripheral:error:)`, "All services, characteristics, and characteristic descriptors become invalidated after it disconnects." You must rediscover on the next connection. ([`centralManager(_:didDisconnectPeripheral:error:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:diddisconnectperipheral:error:)))

### 7.5 Background execution

- **iOS/iPadOS:** Declare `UIBackgroundModes` with `bluetooth-central` ("Uses Bluetooth LE accessories — The app communicates with a Bluetooth accessory while in the background", platforms iOS, iPadOS, visionOS). With this mode, "while your app is in the background you can still discover and connect to peripherals, and explore and interact with peripheral data", and the system wakes the app for `CBCentralManagerDelegate`/`CBPeripheralDelegate` callbacks. Background scanning requires service UUIDs; duplicate filtering is ignored; the scan interval increases when all scanning apps are backgrounded. ([`UIBackgroundModes`](https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes), [Configuring background execution modes](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes), [archived Core Bluetooth background guide](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html))
- **Time budget on wake-ups:** Apple's archived guide states "Upon being woken up, an app has around 10 seconds to complete a task. Ideally, it should complete the task as fast as possible and allow itself to be suspended again. Apps that spend too much time executing in the background can be throttled back by the system or killed." (Archived 2013 guide; still the only explicit number found.) For a foreground-initiated long BLE download that continues after backgrounding, the current docs do not state a clear budget — see Open questions. ([archived guide](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html))
- **Extra time:** `UIApplication.beginBackgroundTask(withName:expirationHandler:)` requests "additional background execution time"; "Apps running background tasks have a finite amount of time in which to run them. (You can find out the maximum background time available using the `backgroundTimeRemaining` property.) If you don't call endBackgroundTask(_:) for each task before time expires, the system kills the app." ([`beginBackgroundTask`](https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)))
- **iOS 26+ Live Activity exception:** Apple's Core Bluetooth overview states: "In iOS 26 and later, your app can continue certain activities in the background if the app starts a Live Activity before it goes to the background. If your app has an instantiated CBManager and starts a Live Activity, it can use the same privileges while in the background that it uses when it is in the foreground. This means activities like scanning without providing service UUID's and scanning with duplicates filter disabled will be allowed while in the background." ([Core Bluetooth overview](https://developer.apple.com/documentation/corebluetooth))
- **macOS:** "The Background Modes capability isn't available for macOS apps." The `bluetooth-central` mode's platform list is iOS, iPadOS, visionOS only. Apple's Core Bluetooth overview adds: "Core Bluetooth background execution modes aren't supported in iPad apps running on macOS." ([Configuring background execution modes](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes), [`UIBackgroundModes`](https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes), [Core Bluetooth overview](https://developer.apple.com/documentation/corebluetooth))
- **Library ownership:** libdc-swift deliberately removed its own `beginBackgroundTask` call: "Background execution time is the host app's concern, not this library's." Plan background-task ownership in Good Dive's Swift layer. ([libdc-swift `BLEManager.swift` L1008–1020](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Sources/LibDCSwift/BLEManager.swift#L1008-L1020))

### 7.6 State preservation and restoration

- **Opt-in:** Pass `CBCentralManagerOptionRestoreIdentifierKey` in `CBCentralManager` init options; "Providing this key causes Core Bluetooth to call `centralManager(_:willRestoreState:)` with the preserved state when restoration is available." The UID must be identical across executions. ([`CBCentralManagerOptionRestoreIdentifierKey`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionrestoreidentifierkey), [`centralManager(_:willRestoreState:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:willrestorestate:)))
- **What is restored:** For a `CBCentralManager`, the system keeps track of the services it was scanning for (and scan options), peripherals it was trying to connect to or had connected to, and characteristics it was subscribed to. Restored-state dictionary keys include `CBCentralManagerRestoredStatePeripheralsKey` (array of `CBPeripheral`s, with services/characteristics/notification states restored when possible) and `CBCentralManagerRestoredStateScanServicesKey`. ([archived background guide — State Preservation and Restoration](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html), [`CBCentralManagerRestoredStatePeripheralsKey`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerrestoredstateperipheralskey), [`centralManager(_:willRestoreState:)`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:willrestorestate:)))
- **SwiftUI / scene lifecycle:** "In scene-based apps that adopt `UISceneDelegate`, `launchOptions` is always `nil` on launch, so `UIApplicationLaunchOptionsBluetoothCentralsKey` is not available to deliver identifiers. Persist the UID yourself (for example, in `UserDefaults`) and pass it to `init(delegate:queue:options:)` on every launch." ([`CBCentralManagerOptionRestoreIdentifierKey`](https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionrestoreidentifierkey))
- **Relaunch rules (TN3115):** Bluetooth State Restoration on iOS relaunches an app in the background only when it is waiting on a specific Bluetooth event and the event occurs. It will relaunch after the app is removed from memory or crashed; it will **not** relaunch after a user force-quit or a Bluetooth power toggle; it relaunches after Control Center Bluetooth toggle and Airplane Mode toggle (with caveats); after device restart it does not relaunch until first unlock. **"Starting in iOS 26 and iPadOS 26, only apps that use AccessorySetupKit to setup Bluetooth accessories will be relaunched."** ([TN3115](https://developer.apple.com/documentation/technotes/tn3115-bluetooth-state-restoration-app-relaunch-rules))
- **AccessorySetupKit:** available for iOS/iPadOS 18+, "Enable privacy-preserving discovery and configuration of accessories… user consent and control for Bluetooth, Wi-Fi, and Local Network permissions". It is not available on macOS. ([AccessorySetupKit](https://developer.apple.com/documentation/accessorysetupkit))
- **macOS ambiguity:** `CBCentralManagerOptionRestoreIdentifierKey` and `CBCentralManagerRestoredStatePeripheralsKey` list macOS 10.13+ in their platform availability, and `centralManager(_:willRestoreState:)` lists macOS 10.7+. However, Apple's prose — the archived "Core Bluetooth Background Processing for iOS Apps" guide, its "State Preservation and Restoration" section, and TN3115 — describes restoration and background relaunch as an **iOS** feature; I found no Apple document describing a macOS relaunch for Bluetooth restoration. Treat macOS restoration as **unverified** and design the macOS app to keep its central manager alive while the app is running rather than relying on relaunch. ([key doc](https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionrestoreidentifierkey), [restored peripherals key](https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerrestoredstateperipheralskey), [TN3115](https://developer.apple.com/documentation/technotes/tn3115-bluetooth-state-restoration-app-relaunch-rules))

---

## 8. Existing open-source libraries and licence implications

### 8.1 Landscape

| Project | Licence | Platforms / approach | Notes for Good Dive |
|---|---|---|---|
| **libdivecomputer** | LGPL-2.1-or-later (`COPYING` LGPL-2.1; source headers "either version 2.1 … or any later version") | C library, automake; supports iOS, Android, BLE according to project site; host app supplies BLE iostream. Peregrine TX supported since `v0.9.0` | The reference protocol/parser implementation. `v0.9.0` predates the 20-byte BLE write fix, variable-length packets, `ID_MODEL`, and manifest-deleted fix; use current master or vendor carefully. ([COPYING](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/COPYING), [libdivecomputer.org](https://libdivecomputer.org/), [NEWS](https://github.com/libdivecomputer/libdivecomputer/blob/master/NEWS)) |
| **LibDCSwift** (`deepsealabs/libdc-swift`) | LGPL-2.1 | Swift package, iOS 16+/macOS 13+, Swift 5.10+; vendors libdivecomputer as a C target, bridges libdivecomputer to a `CBCentralManager` in `BLEManager.swift`; `LibDCBridge` product is `.dynamic`, `LibDCSwift` is an auto library product | Closest existing Swift/iOS/macOS binding. Implements service discovery by properties, restore identifier + `willRestoreState`, 20-byte-safe write chunking, `maximumWriteValueLength` handling. Shearwater service list entry says `Perdix/Teric`. ([Package.swift](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Package.swift), [BLEManager.swift](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Sources/LibDCSwift/BLEManager.swift), [README](https://github.com/deepsealabs/libdc-swift)) |
| **divehub/libdivecomputer-swift** | No licence file found in repo (GitHub reports no licence) | Swift interface to C libdivecomputer, iOS 15+/macOS 12+; "host app owns its Bluetooth central, scanning, and connections"; initial connection path supports Shearwater BLE | Useful design reference (protocol/parser stays in C; host owns central), but licence status must be clarified before reuse. ([Package.swift](https://github.com/divehub/libdivecomputer-swift/blob/main/Package.swift), [README](https://github.com/divehub/libdivecomputer-swift)) |
| **Subsurface** | GPL-2.0 | C++/Qt desktop + Subsurface-mobile; iOS build script cross-compiles libdivecomputer `--enable-static --disable-shared` for arm64/iphoneos (default deployment target 17.0), uses Qt Bluetooth (`qt-ble.cpp`) | Reference for iOS build flags, Info.plist keys, service UUIDs, Qt BLE quirks. GPL-2.0 obligations apply if any code is derived from it; not a library to link into a closed app. ([LICENSE](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/LICENSE), [`packaging/ios/ios-build-subsurface.sh` L127–148](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/packaging/ios/ios-build-subsurface.sh#L127-L148)) |
| **BlueDive** | BlueDive Source Available License (BDSAL) v1.0 | SwiftUI iOS/iPadOS/macOS; libdivecomputer source included in `Packages/DiveComputerKit` and **linked statically**; includes attribution and puts libdivecomputer under LGPL-2.1-or-later | Provides a concrete static-linking LGPL §6 compliance model: full app source published in the repo and a relink procedure described in its licence. Not open source under OSI terms. ([README](https://github.com/houle988/BlueDive), [`LICENSE`](https://github.com/houle988/BlueDive/blob/main/LICENSE)) |
| **Profundum** (`diveprofundum/profundum`) | MIT (app) | SwiftUI iOS/macOS; libdivecomputer built as an XCFramework from a submodule; CoreBluetooth layer in package | Example of MIT app + LGPL lib via XCFramework; would still need LGPL compliance for the combined distribution. ([README](https://github.com/diveprofundum/profundum)) |

### 8.2 LGPL-2.1 static vs dynamic linking on iOS

LGPL-2.1 §6 ("As an exception to the Sections above…") permits combining a proprietary "work that uses the Library" with the Library if the terms of the proprietary work:

> "permit modification of the work for the customer's own use and reverse engineering for debugging such modifications."

and you give prominent notice and supply a copy of the licence, and then do one of:

> "a) Accompany the work with the complete corresponding machine-readable source code for the Library including whatever changes were used in the work … and, if the work is an executable linked with the Library, with the complete machine-readable 'work that uses the Library', as object code and/or source code, so that the user can modify the Library and then relink to produce a modified executable containing the modified Library."
>
> "b) Use a suitable shared library mechanism for linking with the Library. A suitable mechanism is one that (1) uses at run time a copy of the library already present on the user's computer system, rather than copying library functions into the executable, and (2) will operate properly with a modified version of the library, if the user installs one, as long as the modified version is interface-compatible with the version that the work was made with."
>
> "c) Accompany the work with a written offer, valid for at least three years, to give the same user the materials specified in Subsection 6a, above…"

Source: [`COPYING` §6](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/COPYING). libdivecomputer's source headers add "or (at your option) any later version", so the project is LGPL-2.1-or-later (not LGPL-3.0).

**Apple packaging constraints that shape the choice:**

- iOS/watchOS/tvOS: "support third-party frameworks but don't support third-party standalone dynamic libraries, which are those outside a framework bundle, typically with the `.dylib` filename extension. The only exception to this rule is the Swift system libraries provided by Xcode." Framework/dynamic-library bundle location on iOS is `Frameworks/`; on macOS `Contents/Frameworks/`. ([Apple: Placing content in a bundle](https://developer.apple.com/documentation/bundleresources/placing-content-in-a-bundle))
- Apple TN2435 similarly says standalone `.dylib` files are unsupported on iOS/watchOS/tvOS and that a framework bundle wraps a dynamic library; embedding a **static** library in a framework bundle is not supported ("Found an unexpected Mach-O header code: 0x72613c21"). ([Apple TN2435: Embedding Frameworks In An App](https://developer.apple.com/library/archive/technotes/tn2435/_index.html))
- Therefore the LGPL §6(b) "shared library mechanism" route on iOS means an embedded **dynamic framework** (not a bare `.dylib`) that the user could in principle replace and re-sign. The static route means §6(a)/§6(c) materials: object code and/or source plus a workable relink path.

**How projects handle it:**

- **LibDCSwift** is LGPL-2.1 itself and exposes `LibDCBridge` as an explicit `.dynamic` library product; consumers that leave it dynamic can replace the framework. Note the `LibDCSwift` product itself has no explicit type in `Package.swift`, so a consumer must check whether static or dynamic linkage was chosen. ([Package.swift](https://github.com/deepsealabs/libdc-swift/blob/17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de/Package.swift))
- **BlueDive** statically links libdivecomputer but publishes the complete app source in the repository and states in its licence: "As provided by section 6 of the LGPL-2.1, the complete source code of BlueDive is available in this repository, so that anyone may modify libdivecomputer and relink it with BlueDive to produce a modified application… The restrictions of this license (BDSAL) do not limit this right to modify the library and relink it for one's own use". ([BlueDive LICENSE](https://github.com/houle988/BlueDive/blob/main/LICENSE))
- **Subsurface** statically links libdivecomputer into a GPL-2.0 app and publishes the full source; GPL-2.0 already requires source availability. ([`packaging/ios/ios-build-subsurface.sh` L146–148](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/packaging/ios/ios-build-subsurface.sh#L146-L148), [Subsurface LICENSE](https://github.com/subsurface/subsurface/blob/e6ebf3c5e88ba4d0f94344528b6d00b360763e99/LICENSE))
- The LGPL §6 preamble also requires that the proprietary terms permit reverse engineering for debugging modifications, and §6 notes that a conflict with proprietary library restrictions means you cannot use both together. Distribution through Apple's stores involves Apple's own terms; whether those terms satisfy §6 is a legal question this research does not resolve — **get counsel before shipping a closed-source app with LGPL code**. The sources reviewed only establish the licence text and the packaging mechanics; they do not provide an Apple-vs-LGPL compatibility ruling. ([`COPYING` §6](https://github.com/libdivecomputer/libdivecomputer/blob/2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc/COPYING))

### 8.3 Practical options (inference)

1. **Native Swift implementation + own parser** (no LGPL dependency): reimplement the SLIP/2-byte-prefix transport, RDBI/WDBI/upload commands, LRE+XOR decompression and PNF parser from the documented protocol. Avoids LGPL entirely; requires maintaining the format and firmware-compat checks yourself. The protocol is small (5 commands, one record format) and fully observable in libdivecomputer/Subsurface.
2. **LibDCSwift + libdivecomputer**, keeping the LGPL part in a separate embedded dynamic framework and shipping licence text, notices and corresponding source for the exact vendored commit. Fastest route to broad device support; gives the cleanest LGPL compliance story on iOS. Mind that libdc-swift's default branch is pinned to a fork of libdivecomputer and its release notes track upstream fixes.
3. **Vendor libdivecomputer source directly** (as BlueDive does) and publish relink materials; more control, more compliance work. Use master/current rather than `v0.9.0` because of the BLE write-size and variable-length issues noted above.

---

## 9. Dead ends and open questions

1. **No Shearwater-published BLE protocol/GATT specification found.** Manuals and support pages describe the user flow (Start Bluetooth, Add Dive Computer, Forget Computer) but not UUIDs, characteristic properties, packet framing, or log format. All protocol detail here comes from libdivecomputer/Subsurface source and raw captures.
2. **Characteristic UUID provenance.** `27b7570b-359e-45a3-91bb-cf7e70049bd2` appears only in captured logs (Peregrine TX and Perdix 2) and third-party implementations, not in a vendor document. Subsurface and libdc-swift discover the characteristic by properties. Verify on a physical Peregrine TX before relying on the UUID alone.
3. **Advertising contents.** I found no source stating whether the Peregrine TX advertises service UUID `fe25c237-…` in its advertising packet/scan response, nor whether the advertised name is always `"Peregrine"` (observed) or can be `"Peregrine TX"`. This matters because iOS background scanning requires service UUIDs in `scanForPeripherals(withServices:)`. libdc-swift scans with the known service UUID list by default (implying it works for the devices it supports), but that is not a vendor statement. Hardware sniff test needed.
4. **Pairing/bonding specifics on Apple platforms.** Observed Windows behaviour is `Protection level=Encryption` and `ConfirmOnly` pairing with empty PIN. Whether the Peregrine TX's GATT characteristic actually requires encryption (forcing a bond on iOS) versus the Windows stack bonding proactively is not documented. CoreBluetooth exposes no bonding state or pairing API; on iOS 26+ background relaunch requires AccessorySetupKit, and whether the Peregrine TX works with AccessorySetupKit (as opposed to CoreBluetooth-only pairing) was not tested or documented.
5. **Multi-frame host→device BLE prefix.** All libdivecomputer requests fit in a single 20-byte write, so the multi-frame host prefix path is untested. The master code computes `nframes = ceil(count/20)` while flushing at 18 payload bytes per frame; the correct host-side counting rule for requests longer than one frame is unclear. Keep host requests to one write or test against hardware.
6. **`v0.9.0` vs master.** `v0.9.0` (the first release with Peregrine TX) uses a 32-byte BLE write buffer, a fixed-size RDBI firmware expectation, hardware-based model mapping, and has a manifest deleted-count bug fixed in master. Master is the safer protocol reference but is unreleased as of this research (`0.10.0-devel`). Pin a commit and re-test.
7. **Log version across firmware.** Manual Rev C corresponds to FW V98; support page lists current FW V104; the one capture was FW V102 with logversion 17 and opening/closing records 8–9. Whether logversion and record layout change between V98/V100/V102/V104 is unknown. Parse by version gates and skip unknown record types.
8. **Manifest record fields beyond the ones libdivecomputer uses.** libdivecomputer only relies on record header (`0xA5C4`/`0x5A23`), fingerprint at +4, and address at +20. In the capture, offset 4 equals the dive's opening-0 timestamp (`0x6A4E328E`) and other bytes resemble duration/max depth/dive number, but libdivecomputer does not decode them, so treat the rest as opaque unless verified.
9. **Tank `pressure_max` / `pressure_reserve` units.** Values in the capture (3002, 725) match the manual's 207 bar and default 50 bar expressed in psi, but no source comment states the units and libdivecomputer does not expose these fields. `pressure_max`/`pressure_reserve` also have no per-tank documentation.
10. **SAC not found in binary format.** Manual says the computer logs SAC, and the dive-log review screen lists average SAC; libdivecomputer exposes only pressure and RBT/GTR from `0x01`. The SAC encoding/location in PNF was not found.
11. **RBT special-code threshold.** libdivecomputer treats bytes `< 0xF0` as RBT minutes and `>= 0xF0` as special codes (`0xFF`…`0xFB`). The captured Peregrine TX had RBT byte `0xFA`→`0xF9` in early samples, which looks like a real 250-minute reading and is therefore suppressed by libdivecomputer. Unclear whether the special-code range is larger (e.g. `0xFB`–`0xFF` only) or whether the field means something else at logversion 17.
12. **macOS state restoration.** Symbol availability lists macOS 10.13+ for the restore identifier and restored-state keys, but Apple's prose (archived guide, TN3115) frames restoration/relaunch as iOS. No Apple source was found confirming macOS Bluetooth relaunch. Do not rely on it on macOS.
13. **Background duration for a long download.** Apple's only explicit budget is the archived "around 10 seconds" per wake-up; current docs do not state whether a download started in the foreground continues indefinitely after backgrounding with `bluetooth-central`. The observed capture's five-dive download took ~1m40s, longer than 10 seconds. Test on device; options include keeping the download foreground, `beginBackgroundTask` (finite), and iOS 26+ Live Activity foreground privileges.
14. **`divehub/libdivecomputer-swift` licence.** No licence file or licence section was found in the repository; GitHub reports no licence. Cannot treat it as reusable without clarification.
15. **CoreBluetooth identifier stability.** Apple only states the system assigns a UUID the first time a local manager encounters a peer; it does not promise persistence across reinstalls or across apps. libdc-swift's code notes UUID rotation for another device family. Whether a Peregrine TX's `CBPeripheral.identifier` is stable in practice on iOS/macOS needs testing; keep serial/model as the durable identity.
16. **Avelo/GNSS additions in master.** Master's parser adds records 8/9, Avelo sample type 0x03, GNSS fix decoding at logversion ≥ 17, and `AI_ON_GPS` (6). These are outside the Peregrine TX/Swift-transmitter scope; the observed Peregrine TX logversion 17 dive did contain records 8/9 but no GNSS fix (status 0). Not investigated further.

---

## 10. Source index

**Shearwater**

- Peregrine TX Operating Instructions, Doc. 16004-RevC (2024-04-23; firmware V98): <https://cdn.shopify.com/s/files/1/0838/3732/1530/files/Peregrine_TX_Manual_RevC_51037c95-4e6b-4c53-b0cf-516a926361ce.pdf?v=1715718477>
- Peregrine TX support page (current firmware V104): <https://shearwater.com/pages/peregrine-tx-support>
- Bluetooth Guide Mobile: <https://shearwater.com/pages/bluetooth-guide-mobile>
- Bluetooth Guide Desktop: <https://shearwater.com/pages/bluetooth-guide-desktop>
- Perdix 3 support (new pairing flow contrast): <https://shearwater.com/pages/perdix-3-support>
- AI Quick Start Guide: <https://shearwater.com/pages/ai-quickstart-guide>
- Shearwater Cloud supported computers: <https://shearwater.com/pages/shearwater-cloud>

**libdivecomputer**

- Repository: <https://github.com/libdivecomputer/libdivecomputer>
- `master` @ `2f47aea81f7400c4d6236fd25d5b2c1ffc92c0fc` (2026-12-18): `src/shearwater_common.c`, `src/shearwater_common.h`, `src/shearwater_petrel.c`, `src/shearwater_predator_parser.c`, `src/descriptor.c`, `src/array.c`, `include/libdivecomputer/ble.h`, `COPYING`, `NEWS`
- `v0.9.0` tag (2025-06-30): <https://github.com/libdivecomputer/libdivecomputer/tree/v0.9.0>
- Relevant commits: `b0a5ce7def` (Peregrine TX/Tern TX), `91e279b1e4` (hardware 0x813A), `75ecac9dbd` (firmware 102 hardware type change), `f351434cff` (ID_MODEL 0x8060), `db25c15c8f` (variable-size RDBI), `06120b0a3a` (BLE 20/514 MTU), `661cb6e502` (variable-size upload init response), `b924092061` (Perdix 3 / V2)
- Issue #11 (Perdix AI BLE log, includes characteristic UUID and pairing): <https://github.com/libdivecomputer/libdivecomputer/issues/11>
- Project site (supported platforms incl. iOS, transports incl. BLE): <https://libdivecomputer.org/>

**Subsurface**

- Repository @ `e6ebf3c5e88ba4d0f94344528b6d00b360763e99` (2026-12-12): <https://github.com/subsurface/subsurface>
- `core/qt-ble.cpp`, `core/btdiscovery.cpp`, `packaging/ios/Info.plist.in`, `packaging/ios/ios-build-subsurface.sh`, `cmake/Modules/MacOSXBundleInfo.plist.in`, `entitlements-mac-dev.plist`, `LICENSE`
- Issue #4552 (Perdix 2 BLE log with characteristic UUID/CCCD): <https://github.com/subsurface/subsurface/issues/4552>

**Captures and third-party implementations**

- Diving Log forum attachment (Peregrine TX BLE session, 2026-07-11): <https://www.divinglog.com/phpbb/download/file.php?id=1177>
- LibDCSwift 1.24.0 (`deepsealabs/libdc-swift`) @ `17c0afbaa28ad9e6b4e5ebe58145d5458f1fc7de`: <https://github.com/deepsealabs/libdc-swift>
- divehub/libdivecomputer-swift: <https://github.com/divehub/libdivecomputer-swift>
- BlueDive and licence: <https://github.com/houle988/BlueDive>, <https://github.com/houle988/BlueDive/blob/main/LICENSE>
- Profundum: <https://github.com/diveprofundum/profundum>

**Apple**

- Core Bluetooth overview: <https://developer.apple.com/documentation/corebluetooth>
- `CBCentralManager`, `CBPeripheral`, `CBCharacteristic`, `CBCentralManagerDelegate`, `CBPeripheralDelegate`, `CBPeer.identifier`, `CBManagerState.unauthorized`: <https://developer.apple.com/documentation/corebluetooth>
- `scanForPeripherals(withServices:options:)`: <https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals(withservices:options:)>
- `connect(_:options:)`, `cancelPeripheralConnection(_:)`, `retrievePeripherals(withIdentifiers:)`, `retrieveConnectedPeripherals(withServices:)`: <https://developer.apple.com/documentation/corebluetooth/cbcentralmanager>
- `maximumWriteValueLength(for:)`, `writeValue(_:for:type:)`, `canSendWriteWithoutResponse`, `setNotifyValue(_:for:)`: <https://developer.apple.com/documentation/corebluetooth/cbperipheral>
- `CBCharacteristicWriteType`: <https://developer.apple.com/documentation/corebluetooth/cbcharacteristicwritetype>
- `CBCentralManagerOptionRestoreIdentifierKey`: <https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionrestoreidentifierkey>
- `centralManager(_:willRestoreState:)`, `CBCentralManagerRestoredStatePeripheralsKey`: <https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate>
- TN3115 Bluetooth State Restoration app relaunch rules: <https://developer.apple.com/documentation/technotes/tn3115-bluetooth-state-restoration-app-relaunch-rules>
- Archived Core Bluetooth Programming Guide — "Core Bluetooth Background Processing for iOS Apps": <https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html>
- `NSBluetoothAlwaysUsageDescription`: <https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription>
- `NSBluetoothPeripheralUsageDescription`: <https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothperipheralusagedescription>
- `UIBackgroundModes`: <https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes>
- Configuring background execution modes: <https://developer.apple.com/documentation/xcode/configuring-background-execution-modes>
- `com.apple.security.device.bluetooth`: <https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.device.bluetooth>
- Configuring the macOS App Sandbox: <https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox>
- App Sandbox: <https://developer.apple.com/documentation/security/app-sandbox>
- AccessorySetupKit: <https://developer.apple.com/documentation/accessorysetupkit>
- Placing content in a bundle: <https://developer.apple.com/documentation/bundleresources/placing-content-in-a-bundle>
- TN2435 Embedding Frameworks In An App: <https://developer.apple.com/library/archive/technotes/tn2435/_index.html>
- `beginBackgroundTask(withName:expirationHandler:)`: <https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)>
- Apple Support 102267 — Bluetooth privacy on iPhone/iPad: <https://support.apple.com/en-us/102267>
- Apple Platform Security — Bluetooth security: <https://support.apple.com/guide/security/bluetooth-security-sec82597d97e/web>
- Apple Support — Change Privacy & Security settings on Mac: <https://support.apple.com/guide/mac-help/mchl211c911f/mac>
