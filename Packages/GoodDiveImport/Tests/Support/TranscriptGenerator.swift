import Foundation
@testable import GoodDiveImport

/// Deterministically builds `transcripts/manifest-two-dives.json` from
/// anonymised observed PNF fixtures using the public protocol encoders.
/// No raw capture data is involved.
enum TranscriptGenerator {
    static let sourceDivePaths = [
        "observed/peregrine-tx/dives/dive-21.pnf",
        "observed/peregrine-tx/dives/dive-22.pnf",
    ]
    static let relativeAddresses: [UInt32] = [0x0017_7220, 0x0023_4560]
    static let manifestSize = 0x0600
    static let manifestBlockDataSize = 128
    static let manifestAddress: UInt32 = 0xE000_0000
    static let observedUploadInitVariant: BleV1Commands.UploadInitVariant = .observed

    static func generate() throws -> TranscriptFixture {
        let summary = try FixtureLoader.loadObservedSummary()
        var diveDatas: [Data] = []
        var parsedDives: [PNFParsedDive] = []
        var sourceSHA256: [String] = []
        for path in sourceDivePaths {
            let data = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(path))
            diveDatas.append(data)
            parsedDives.append(try PNFDecoder.decode(data))
            let summaryPath = path.replacingOccurrences(of: "observed/peregrine-tx/", with: "")
            let expectedHash = summary.dives.first { $0.file == summaryPath }?.sha256 ?? ""
            sourceSHA256.append(expectedHash)
        }

        let manifestData = manifestPage(parsedDives: parsedDives)
        var exchanges: [TranscriptFixture.Exchange] = []

        exchanges.append(
            try exchange(
                name: "rdbi-serial",
                requestPayload: [0x22, 0x80, 0x10],
                responsePayload: [0x62, 0x80, 0x10] + Array("00000000".utf8)
            ))
        exchanges.append(
            try exchange(
                name: "rdbi-firmware",
                requestPayload: [0x22, 0x80, 0x11],
                responsePayload: [0x62, 0x80, 0x11] + Array("V105 Classic".utf8)
            ))
        exchanges.append(
            try exchange(
                name: "rdbi-model",
                requestPayload: [0x22, 0x80, 0x60],
                responsePayload: [0x62, 0x80, 0x60, 0x0D]
            ))
        exchanges.append(
            try exchange(
                name: "rdbi-log-upload",
                requestPayload: [0x22, 0x80, 0x21],
                responsePayload: [0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80]
            ))

        let manifestInit = try BleV1Commands.uploadInitRequest(
            variant: observedUploadInitVariant,
            compressed: false,
            address: manifestAddress,
            size: UInt32(manifestSize)
        )
        exchanges.append(
            try exchange(
                name: "manifest-init",
                requestPayload: [UInt8](manifestInit),
                responsePayload: [0x75, 0x10, 0x82]
            ))

        let manifestBlocks = manifestData.count / manifestBlockDataSize
        for blockIndex in 0..<manifestBlocks {
            let sequence = UInt8(blockIndex + 1)
            let start = blockIndex * manifestBlockDataSize
            let chunk = [UInt8](manifestData[start..<(start + manifestBlockDataSize)])
            exchanges.append(
                try exchange(
                    name: "manifest-block-\(sequence)",
                    requestPayload: [0x36, sequence],
                    responsePayload: [0x76, sequence] + chunk
                ))
        }

        exchanges.append(
            try exchange(
                name: "manifest-exit",
                requestPayload: [0x37],
                responsePayload: [0x77, 0x00]
            ))

        for (diveIndex, diveData) in diveDatas.enumerated() {
            let absoluteAddress = PNFManifestDive.pnfBaseAddress + relativeAddresses[diveIndex]
            let diveInit = try BleV1Commands.uploadInitRequest(
                variant: observedUploadInitVariant,
                compressed: true,
                address: absoluteAddress,
                size: 0x00FF_FFFF
            )
            exchanges.append(
                try exchange(
                    name: "dive-\(diveIndex + 1)-init",
                    requestPayload: [UInt8](diveInit),
                    responsePayload: [0x75, 0x10, 0x92]
                ))
            let blocks = PNFCompression.compress(diveData, maxTokensPerBlock: 128)
            for (blockIndex, block) in blocks.enumerated() {
                let sequence = UInt8(truncatingIfNeeded: blockIndex + 1)
                exchanges.append(
                    try exchange(
                        name: "dive-\(diveIndex + 1)-block-\(sequence)",
                        requestPayload: [0x36, sequence],
                        responsePayload: [0x76, sequence] + [UInt8](block)
                    ))
            }
            exchanges.append(
                try exchange(
                    name: "dive-\(diveIndex + 1)-exit",
                    requestPayload: [0x37],
                    responsePayload: [0x77, 0x00]
                ))
        }

        exchanges.append(
            try exchange(
                name: "end-session",
                requestPayload: [UInt8](BleV1Commands.endSessionRequest()),
                responsePayload: nil
            ))

        return TranscriptFixture(
            provenance: .init(
                generator: "Tests/Support/TranscriptGenerator.swift",
                sourceDives: sourceDivePaths,
                sourceSha256: sourceSHA256,
                deviceSerial: "00000000",
                timestampOffsetSeconds: summary.anonymisation.timestampOffsetSeconds,
                uploadInitVariant: "observed",
                note:
                    "Generated deterministically from anonymised observed PNF only; no raw capture data. Regenerate with GOODDIVE_UPDATE_TRANSCRIPT=1 swift test --package-path Packages/GoodDiveImport --filter transcriptFixtureMatchesGenerator"
            ),
            exchanges: exchanges
        )
    }

    /// Builds a one-page manifest (48 × 32-byte records) with live entries
    /// for the supplied dives in order and zero-filled remaining slots.
    static func manifestPage(parsedDives: [PNFParsedDive]) -> Data {
        var bytes = [UInt8](repeating: 0, count: 48 * 32)
        for (index, dive) in parsedDives.enumerated() {
            let base = index * 32
            bytes[base] = 0xA5
            bytes[base + 1] = 0xC4
            bytes.setUInt32BE(at: base + 4, value: dive.timestampUnix)
            bytes.setUInt32BE(at: base + 20, value: relativeAddresses[index])
        }
        return Data(bytes)
    }

    /// Builds a manifest page from explicit fingerprint/address entries.
    static func manifestPage(entries: [PNFManifestDive]) -> Data {
        var bytes = [UInt8](repeating: 0, count: 48 * 32)
        for (index, entry) in entries.enumerated() {
            let base = index * 32
            bytes[base] = 0xA5
            bytes[base + 1] = 0xC4
            bytes.setUInt32BE(at: base + 4, value: entry.fingerprint)
            bytes.setUInt32BE(at: base + 20, value: entry.address)
        }
        return Data(bytes)
    }

    static func exchange(
        name: String,
        requestPayload: [UInt8],
        responsePayload: [UInt8]?
    ) throws -> TranscriptFixture.Exchange {
        let packet = try BleV1Packet.encodeRequest(payload: Data(requestPayload))
        let writes = try BleSegmentation.encodeWrites(frame: SLIP.encode(packet))
        var reads: [String] = []
        if let responsePayload {
            let responsePacket = devicePacket(payload: Data(responsePayload))
            let notifications = try BleSegmentation.encodeSegments(
                frame: SLIP.encode(responsePacket),
                payloadSize: 75
            )
            reads = notifications.map(\.hexString)
        }
        return TranscriptFixture.Exchange(
            name: name,
            writes: writes.map(\.hexString),
            reads: reads
        )
    }

    static func devicePacket(payload: Data) -> Data {
        Data([0x01, 0xFF, UInt8(payload.count + 1), 0x00]) + payload
    }
}

private extension Array where Element == UInt8 {
    mutating func setUInt32BE(at offset: Int, value: UInt32) {
        self[offset] = UInt8((value >> 24) & 0xFF)
        self[offset + 1] = UInt8((value >> 16) & 0xFF)
        self[offset + 2] = UInt8((value >> 8) & 0xFF)
        self[offset + 3] = UInt8(value & 0xFF)
    }
}
