import Foundation

struct ObservedSummary: Decodable {
    struct Anonymisation: Decodable {
        let timestampOffsetSeconds: Int
        let deviceSerial: String

        enum CodingKeys: String, CodingKey {
            case timestampOffsetSeconds = "timestamp_offset_s"
            case deviceSerial = "device_serial"
        }
    }

    struct Dive: Decodable {
        let file: String
        let bytes: Int
        let sha256: String
        let timestampUTC: UInt32
        let unitsImperial: UInt8
        let densityKgM3: UInt16
        let diveMode: UInt8
        let aiMode: UInt8
        let logVersion: UInt8
        let maxDepthRaw: UInt16
        let diveTimeSeconds: UInt32
        let samples: Int
        let model: UInt8
        let firmwareBCD: UInt8

        enum CodingKeys: String, CodingKey {
            case file
            case bytes
            case sha256
            case timestampUTC = "timestamp_utc_offset"
            case unitsImperial = "units_imperial"
            case densityKgM3 = "density_kg_m3"
            case diveMode = "divemode"
            case aiMode = "ai_mode"
            case logVersion = "logversion"
            case maxDepthRaw = "max_depth_raw"
            case diveTimeSeconds = "dive_time_s"
            case samples
            case model
            case firmwareBCD = "firmware_bcd"
        }
    }

    let anonymisation: Anonymisation
    let dives: [Dive]
}

struct ObservedProvenance: Decodable {
    let sourceBranch: String
    let sourceCommit: String
    let sourcePath: String
    let copiedTo: String
    let fixtureCount: Int
}

struct LoadedObservedFixture {
    let summary: ObservedSummary.Dive
    let data: Data
}

struct SyntheticManifest: Decodable {
    let source: String
    let fixtures: [SyntheticFixture]
}

struct GNSSExpectation: Decodable {
    let status: UInt8
    let latitudeRaw: Int32
    let longitudeRaw: Int32
}

struct SyntheticExpectation: Decodable {
    let timestampUnix: UInt32?
    let maxDepthRaw: Int?
    let deviceDurationSeconds: Int?
    let model: Int?
    let firmwareBCD: Int?
    let units: String?
    let logversion: Int?
    let aiMode: String?
    let diveMode: String?
    let intervalMs: Int?
    let samples: Int?
    let densityKgM3: Int?
    let tankNames: [String?]?
    let tankSerials: [UInt32?]?
    let pressureTankIndices: [[Int]]?
    let gasMixIndices: [Int]?
    let openingGNSS: GNSSExpectation?
    let closingGNSS: GNSSExpectation?
    let error: String?
}

struct SyntheticFixture: Decodable {
    let id: String
    let file: String
    let source: String
    let purpose: String
    let units: Int?
    let logversion: Int?
    let ai: String?
    let tanks: [String]?
    let sha256: String
    let kind: String?
    let expected: SyntheticExpectation
}

struct LoadedSyntheticFixture {
    let fixture: SyntheticFixture
    let data: Data
    let fileURL: URL
}

enum FixtureLoader {
    static var importRoot: URL {
        guard let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            fatalError("Fixtures resource directory missing from test bundle")
        }
        return url.appendingPathComponent("import")
    }

    static var observedRoot: URL {
        importRoot.appendingPathComponent("observed/peregrine-tx")
    }

    static var syntheticRoot: URL {
        importRoot.appendingPathComponent("synthetic")
    }

    static func loadObservedSummary() throws -> ObservedSummary {
        let url = observedRoot.appendingPathComponent("summary.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(ObservedSummary.self, from: data)
    }

    static func loadObservedProvenance() throws -> ObservedProvenance {
        let url = observedRoot.appendingPathComponent("PROVENANCE.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(ObservedProvenance.self, from: data)
    }

    static func loadObserved() throws -> [LoadedObservedFixture] {
        let summary = try loadObservedSummary()
        return try summary.dives.map { dive in
            let url = observedRoot.appendingPathComponent(dive.file)
            return LoadedObservedFixture(summary: dive, data: try Data(contentsOf: url))
        }
    }

    static func loadSyntheticManifest() throws -> SyntheticManifest {
        let url = syntheticRoot.appendingPathComponent("manifest.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(SyntheticManifest.self, from: data)
    }

    static func loadSynthetic() throws -> [LoadedSyntheticFixture] {
        let manifest = try loadSyntheticManifest()
        return try manifest.fixtures.map { fixture in
            let url = syntheticRoot.appendingPathComponent(fixture.file)
            return LoadedSyntheticFixture(
                fixture: fixture,
                data: try Data(contentsOf: url),
                fileURL: url
            )
        }
    }

    static func syntheticFixture(id: String) throws -> LoadedSyntheticFixture {
        let all = try loadSynthetic()
        guard let match = all.first(where: { $0.fixture.id == id }) else {
            throw FixtureLoaderError.missingFixture(id)
        }
        return match
    }
}

enum FixtureLoaderError: Error, Equatable {
    case missingFixture(String)
}
