import Foundation

/// Errors from manifest parsing.
public enum PNFManifestError: Error, Equatable, Sendable {
    /// The manifest page was empty or its length was not a multiple of the
    /// 32-byte record size.
    case invalidLength(Int)
}

/// A live entry in the dive-computer manifest page.
public struct PNFManifestDive: Equatable, Sendable {
    /// Base address reported by RDBI `0x8021` for PNF.
    public static let pnfBaseAddress: UInt32 = 0x8000_0000

    /// Four-byte fingerprint at record offset +4 (the dive's opening-record-0
    /// timestamp, big-endian).
    public let fingerprint: UInt32
    /// Address at record offset +20, relative to the upload base address.
    public let address: UInt32

    public init(fingerprint: UInt32, address: UInt32) {
        self.fingerprint = fingerprint
        self.address = address
    }

    /// Resolves the record's relative address against an upload base address.
    public func absoluteAddress(baseAddress: UInt32 = PNFManifestDive.pnfBaseAddress) -> UInt32 {
        baseAddress &+ address
    }
}

/// Parsed view of one 32-byte-record manifest page.
public struct PNFManifest: Equatable, Sendable {
    public static let liveHeader: UInt16 = 0xA5C4
    public static let deletedHeader: UInt16 = 0x5A23

    /// Live dive entries in page order; deleted (`0x5A23`) records are
    /// counted but omitted.
    public let dives: [PNFManifestDive]
    /// Number of deleted (`0x5A23`) records skipped before the page stopped.
    public let deletedCount: Int
    /// Number of slots processed before an unrecognised header or end of
    /// data.
    public let parsedSlotCount: Int
    /// Total 32-byte slots present in the supplied page data.
    public let slotCount: Int

    /// True when every slot on the supplied page held a recognised header.
    /// Callers continue fetching manifest pages while a page is full.
    public var isFull: Bool {
        parsedSlotCount == slotCount && slotCount > 0
    }

    /// Parses a manifest page. Only the record header (+0), fingerprint (+4),
    /// and address (+20) are interpreted; all remaining bytes are opaque.
    /// A header other than `0xA5C4` or `0x5A23` stops processing of the page.
    public static func parse(_ data: Data) throws -> PNFManifest {
        let slotSize = 32
        guard !data.isEmpty, data.count % slotSize == 0 else {
            throw PNFManifestError.invalidLength(data.count)
        }

        let bytes = Array(data)
        let slotCount = bytes.count / slotSize
        var dives: [PNFManifestDive] = []
        var deletedCount = 0
        var parsedSlotCount = 0

        for slot in 0..<slotCount {
            let base = slot * slotSize
            let header = UInt16(bytes[base]) << 8 | UInt16(bytes[base + 1])
            switch header {
            case liveHeader:
                let fingerprint = Self.readUInt32(bytes, at: base + 4)
                let address = Self.readUInt32(bytes, at: base + 20)
                dives.append(PNFManifestDive(fingerprint: fingerprint, address: address))
                parsedSlotCount += 1
            case deletedHeader:
                deletedCount += 1
                parsedSlotCount += 1
            default:
                return PNFManifest(
                    dives: dives,
                    deletedCount: deletedCount,
                    parsedSlotCount: parsedSlotCount,
                    slotCount: slotCount
                )
            }
        }

        return PNFManifest(
            dives: dives,
            deletedCount: deletedCount,
            parsedSlotCount: parsedSlotCount,
            slotCount: slotCount
        )
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) << 24
            | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8
            | UInt32(bytes[offset + 3])
    }
}
