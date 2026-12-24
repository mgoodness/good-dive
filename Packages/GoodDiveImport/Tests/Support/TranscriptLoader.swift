import Foundation

struct TranscriptFixture: Codable, Equatable {
    struct Provenance: Codable, Equatable {
        let generator: String
        let sourceDives: [String]
        let sourceSha256: [String]
        let deviceSerial: String
        let timestampOffsetSeconds: Int
        let uploadInitVariant: String
        let note: String
    }

    struct Exchange: Codable, Equatable {
        let name: String
        /// Full host→device BLE GATT writes (2-byte prefix + SLIP bytes), hex.
        let writes: [String]
        /// Device→host BLE notification chunks (2-byte prefix + SLIP bytes), hex.
        let reads: [String]
    }

    let provenance: Provenance
    let exchanges: [Exchange]
}

extension FixtureLoader {
    static var transcriptsRoot: URL {
        importRoot.appendingPathComponent("transcripts")
    }

    /// Source-tree location used only by the transcript generator test when
    /// `GOODDIVE_UPDATE_TRANSCRIPT=1` is set.
    static var sourceTranscriptsRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/import/transcripts")
    }

    static func loadTranscript() throws -> TranscriptFixture {
        let url = transcriptsRoot.appendingPathComponent("manifest-two-dives.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(TranscriptFixture.self, from: data)
    }
}
