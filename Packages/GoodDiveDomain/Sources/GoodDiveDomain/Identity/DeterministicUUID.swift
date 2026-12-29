import Foundation

/// The dive computer's serial number, e.g. the ASCII serial returned by RDBI or
/// the PNF final record.
///
/// Serial strings are canonicalised by trimming surrounding whitespace and
/// uppercasing ASCII so two imports of the same computer derive the same
/// deterministic UUID regardless of formatting noise.
public struct DiveComputerSerial: Hashable, Sendable, Codable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(try container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// User-facing serial label used when a **Dive computer** has no name.
    public var displayLabel: String {
        "Serial \(rawValue)"
    }
}

/// The 4-byte PNF fingerprint that identifies a dive on a computer
/// (ADR-0002). The bytes are the opening-record timestamp `raw[12..15]`,
/// big-endian, and are also the manifest entry's `+4` fingerprint.
public struct PNFFingerprint: Hashable, Sendable, Codable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// Creates a fingerprint from its four big-endian bytes.
    public init(bytes: [UInt8]) {
        precondition(bytes.count == 4, "PNF fingerprint must be exactly 4 bytes")
        self.rawValue =
            (UInt32(bytes[0]) << 24)
            | (UInt32(bytes[1]) << 16)
            | (UInt32(bytes[2]) << 8)
            | UInt32(bytes[3])
    }

    /// The four fingerprint bytes in big-endian order.
    public var bytes: [UInt8] {
        [
            UInt8(truncatingIfNeeded: rawValue >> 24),
            UInt8(truncatingIfNeeded: rawValue >> 16),
            UInt8(truncatingIfNeeded: rawValue >> 8),
            UInt8(truncatingIfNeeded: rawValue),
        ]
    }

    /// Lowercase hexadecimal representation of the four bytes.
    public var hexString: String {
        SHA256.hexString(bytes)
    }
}

/// Canonical identity of a computer-backed dive: `(dive computer serial,
/// 4-byte PNF fingerprint)` (ADR-0002).
public struct SourceRecordIdentity: Hashable, Sendable, Codable {
    public let computerSerial: DiveComputerSerial
    public let fingerprint: PNFFingerprint

    public init(computerSerial: DiveComputerSerial, fingerprint: PNFFingerprint) {
        self.computerSerial = computerSerial
        self.fingerprint = fingerprint
    }

    /// The deterministic, sync-safe UUID for this source record.
    public var deterministicUUID: UUID {
        DeterministicUUID.sourceRecord(serial: computerSerial, fingerprint: fingerprint)
    }
}

/// A split point in a source record's sample sequence: the 0-based index of the
/// first sample of the second half (SPEC §2.1 / §2.1 Dive split).
///
/// Using the immutable source-record sample index means two devices splitting
/// the same dive at the same surface interval derive the same identity.
public struct DiveSplitPoint: Hashable, Sendable, Codable {
    public let sampleIndex: Int

    public init(sampleIndex: Int) {
        self.sampleIndex = sampleIndex
    }
}

/// Deterministic UUID derivation for Good Dive's sync-safe identities.
///
/// **Permanent algorithm (v1)** — do not change; changing it breaks CloudKit
/// upsert convergence and archive restore identity:
///
/// - Namespace UUID: `6E9F1D4C-8B2A-4F7E-A3D5-C1B0E9A2F6D8` (16 raw bytes).
/// - Hash: `SHA-256(namespaceBytes || nameBytes)` where `nameBytes` is UTF-8.
/// - Take the first 16 digest bytes, set version nibble to `8` and variant bits
///   to RFC 4122/9562 (`10xxxxxx`), producing an RFC 9562 UUIDv8.
/// - Name layouts (all prefixes ASCII, UUIDs lowercase hyphenated, decimal
///   integers ASCII):
///   - source record: `good-dive:v1:source-record:` + canonical serial UTF-8 +
///     `0x00` + 4 big-endian fingerprint bytes
///   - split dive: `good-dive:v1:split:` + original dive UUID + `:` + sampleIndex
///   - alias: `good-dive:v1:alias:` + source dive UUID
///   - tombstone: `good-dive:v1:tombstone:` + absorbed dive UUID
///   - sample chunk: `good-dive:v1:sample-chunk:` + source record UUID + `:` + chunkIndex
///   - imported gas supply: `good-dive:v1:gas-supply:` + source record UUID + `:` + tankIndex
///   - transmitter: `good-dive:v1:transmitter:` + six-digit transmitter serial
///   - pressure gap: `good-dive:v1:pressure-gap:` + gas supply UUID + `:` + startSampleIndex + `:` + endSampleIndex + `:` + reason
///   - dive computer: `good-dive:v1:dive-computer:` + canonical serial UTF-8
public enum DeterministicUUID {
    /// The fixed v1 namespace for every deterministic Good Dive UUID.
    public static let namespace = UUID(uuidString: "6E9F1D4C-8B2A-4F7E-A3D5-C1B0E9A2F6D8")!

    /// Derives the canonical UUID for a computer-backed source record.
    public static func sourceRecord(serial: DiveComputerSerial, fingerprint: PNFFingerprint) -> UUID {
        var name = Array("good-dive:v1:source-record:".utf8)
        name.append(contentsOf: Array(serial.rawValue.utf8))
        name.append(0x00)
        name.append(contentsOf: fingerprint.bytes)
        return uuid(fromNameBytes: name)
    }

    /// Derives the canonical UUID for a computer-backed source record.
    public static func sourceRecord(_ identity: SourceRecordIdentity) -> UUID {
        sourceRecord(serial: identity.computerSerial, fingerprint: identity.fingerprint)
    }

    /// Derives the deterministic UUID for the second half of a split dive from
    /// the original dive identity and its split point.
    public static func splitDive(originalDiveID: UUID, splitPoint: DiveSplitPoint) -> UUID {
        let name = "good-dive:v1:split:\(originalDiveID.uuidString.lowercased()):\(splitPoint.sampleIndex)"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of an alias record for a source identity.
    public static func alias(sourceDiveID: UUID) -> UUID {
        let name = "good-dive:v1:alias:\(sourceDiveID.uuidString.lowercased())"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of a tombstone record for an absorbed dive.
    public static func tombstone(absorbedDiveID: UUID) -> UUID {
        let name = "good-dive:v1:tombstone:\(absorbedDiveID.uuidString.lowercased())"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of an immutable sample chunk keyed by
    /// source-record identity and chunk index.
    public static func sampleChunk(sourceRecordID: UUID, chunkIndex: Int) -> UUID {
        let name = "good-dive:v1:sample-chunk:\(sourceRecordID.uuidString.lowercased()):\(chunkIndex)"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of an imported gas supply keyed by
    /// source-record identity and 0-based tank index.
    public static func gasSupply(sourceRecordID: UUID, tankIndex: Int) -> UUID {
        let name = "good-dive:v1:gas-supply:\(sourceRecordID.uuidString.lowercased()):\(tankIndex)"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of a physical Swift transmitter from its
    /// six-digit serial number, so the same sender converges across dives and
    /// devices.
    public static func transmitter(serialNumber: String) -> UUID {
        let normalized = serialNumber.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let name = "good-dive:v1:transmitter:\(normalized)"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of a dive computer registry record from
    /// its canonical serial, so two devices converge on one record.
    public static func diveComputer(serial: DiveComputerSerial) -> UUID {
        let name = "good-dive:v1:dive-computer:\(serial.rawValue)"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    /// Derives the deterministic UUID of a pressure-gap run keyed by gas
    /// supply identity, inclusive sample range and gap reason.
    public static func pressureGap(
        gasSupplyID: UUID,
        startSampleIndex: Int,
        endSampleIndex: Int,
        reason: PressureGapReason
    ) -> UUID {
        let name =
            "good-dive:v1:pressure-gap:\(gasSupplyID.uuidString.lowercased()):\(startSampleIndex):\(endSampleIndex):\(reason.rawValue)"
        return uuid(fromNameBytes: Array(name.utf8))
    }

    private static func uuid(fromNameBytes name: [UInt8]) -> UUID {
        let namespaceBytes = [
            UInt8(truncatingIfNeeded: namespace.uuid.0),
            namespace.uuid.1, namespace.uuid.2, namespace.uuid.3,
            namespace.uuid.4, namespace.uuid.5, namespace.uuid.6, namespace.uuid.7,
            namespace.uuid.8, namespace.uuid.9, namespace.uuid.10, namespace.uuid.11,
            namespace.uuid.12, namespace.uuid.13, namespace.uuid.14, namespace.uuid.15,
        ]
        var input = Data(capacity: 16 + name.count)
        input.append(contentsOf: namespaceBytes)
        input.append(contentsOf: name)

        var digest = SHA256.hash(input)
        digest[6] = (digest[6] & 0x0F) | 0x80  // RFC 9562 UUIDv8
        digest[8] = (digest[8] & 0x3F) | 0x80  // RFC 4122/9562 variant

        return UUID(
            uuid: (
                digest[0], digest[1], digest[2], digest[3],
                digest[4], digest[5], digest[6], digest[7],
                digest[8], digest[9], digest[10], digest[11],
                digest[12], digest[13], digest[14], digest[15]
            ))
    }
}
