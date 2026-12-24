# Peregrine TX BLE capture fixtures (ticket #10)

Primary-source fixtures captured from the user's Shearwater Peregrine TX over BLE using an iOS PacketLogger trace (two sessions in one `.pklg`). The raw trace (~27 MB) is kept locally and **not committed** (it contains unrelated nearby-device names and the full device serial); only the anonymised fixtures below are committed.

## What the trace contains

- **Session 1 — firmware update:** RDBI reads reported `V102 Classic`; manifest read (`0x35` init with compression flag `0x00`, address `0xE0000000`, size `0x0600`); then command `0x34` followed by 388 `0x36` block requests writing the firmware image. Firmware writes used **multi-frame BLE writes** (2-byte segmentation prefix `(36, index)` across 36 BLE packets) — confirms the multi-frame host→device prefix semantics.
- **Session 2 — dive download:** RDBI reads reported `V105 Classic`; manifest read (34 valid `0xA5C4` records of 48 32-byte slots; remaining slots zero); then **61 dives** downloaded: 34 addresses from the manifest plus 27 additional older dives requested by address (not present in the downloaded manifest page — the phone app appears to have reused previously known addresses). Each dive: `0x35` upload-init (compression flag `0x10`, address `0x80xxxxxx`, 2-byte size field), then `0x36` block-fetch commands numbered from 1 until the LRE stream terminates, then `0x37` exit.

## Protocol facts confirmed / corrected by the trace

- Outgoing init payload observed as 9 bytes: `35 <compression> 24 <addr4 BE> <size2 BE>` (e.g. `35 10 24 80 17 72 20 48 68`), i.e. the third byte is `0x24` and the size field is 2 bytes in this firmware/app combination (libdivecomputer `master` sends `0x34` and a 3-byte size).
- Block response payload: `0x76 <block#>` + data. Manifest block responses carry 128 data bytes (response length 130); dive block responses carry up to 144 data bytes (response length 146); final block shorter.
- **LRE decompression is per block** (each block's data is an independent 9-bit stream; bit count multiple of 9), appending to one output buffer; a zero-length run ends the stream. After all blocks, XOR delta (`data[i] ^= data[i-32]`, i ≥ 32) over the whole buffer yields a valid PNF stream that is a multiple of 32 bytes.
- BLE GATT: characteristic value handle `0x000d`, notifications `0x1b`, write commands `0x52`; ATT notifications up to 77 bytes across 3-frame segmented SLIP packets; HCI ACL fragmentation must be reassembled before SLIP (PB flags).
- Manifest record (32 bytes): header `0xA5C4` (deleted `0x5A23`), big-endian fingerprint at +4, address at +20 (`base_addr 0x80000000 + address`).

## Dive fixtures (`dives/dive-01.pnf` … `dive-61.pnf`)

All 61 dives decompress to valid PNF streams. Common fields: device model **13** (Peregrine TX), firmware byte **0xA5** (105), **logversion 17**, dive mode **6** (OC Rec), unit flag **1 (imperial)**, AI mode **0 (off)** — no transmitter serials (`000000`) and all pressure words `0xFFFF`; densities 1020 (51 dives) / 1030 (10 dives); 63–563 samples; raw sizes 3.8–23.8 KB. `summary.json` lists per-file bytes, sha256, shifted timestamp, depth, duration, sample count and decoded camera fields.

## Anonymisation

- **Device serial** in the final `0xFF` record zeroed (`00000000`).
- **Timestamps**: opening-record-0 timestamp (also the 4-byte PNF fingerprint) shifted by **-31,622,400 s (-366 days)** consistently across all dives; original range Nov 2025 – Dec 2026 becomes Nov 2024 – Dec 2025.
- No site/buddy/notes exist in PNF; sample data (depth/temp/gas) is retained as recorded.

## Known gaps (not supplied by this capture)

- **No metric dives** — all 61 are imperial (unit flag 1).
- **No AI data** — AI off for all 61: no transmitter serials, pressure series, dropouts, or doubles/two-transmitter dives.
- **One dive-log firmware/logversion** (V105 / logversion 17); V102 appears only in the pre-update RDBI reads.
- Synthetic fixtures (AI sentinels, metric flag, multi-tank `0xE1`) are needed alongside these observed dives.
