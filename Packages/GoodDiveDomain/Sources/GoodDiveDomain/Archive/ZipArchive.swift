import Foundation

/// One file inside a `ZipArchive`.
public struct ZipEntry: Equatable, Sendable {
    public let path: String
    public let data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }
}

/// Errors thrown by the pure-Swift zip container.
public enum ZipArchiveError: Error, Equatable, Sendable {
    case invalidFormat(String)
    case duplicateEntry(String)
    case unsupportedCompressionMethod(UInt16)
    case checksumMismatch(String)
    case entryTooLarge(String)
}

/// Deterministic, pure-Swift ZIP container used by the export archive.
///
/// **Compression choice (documented):** entries are stored with method `0`
/// (no compression). ZIP stored entries are valid, universally readable ZIP
/// archives, keep the writer and reader dependency-free on Linux and macOS,
/// and are byte-for-byte deterministic. Deflate is deliberately not used
/// because macOS and Linux Foundation expose no shared, dependency-free zip
/// API and compression is not required for archive correctness or fidelity.
/// The reader accepts stored entries only and rejects other methods with a
/// clear error.
public struct ZipArchive: Equatable, Sendable {
    public let entries: [ZipEntry]

    public var paths: [String] { entries.map(\.path) }

    public init(entries: [ZipEntry]) throws {
        var seen = Set<String>()
        for entry in entries {
            guard !entry.path.isEmpty else {
                throw ZipArchiveError.invalidFormat("Zip entry path must not be empty")
            }
            guard entry.path.utf8.count <= Int(UInt16.max) else {
                throw ZipArchiveError.entryTooLarge(entry.path)
            }
            guard entry.data.count <= Int(UInt32.max) else {
                throw ZipArchiveError.entryTooLarge(entry.path)
            }
            guard seen.insert(entry.path).inserted else {
                throw ZipArchiveError.duplicateEntry(entry.path)
            }
        }
        self.entries = entries.sorted {
            $0.path.utf8.lexicographicallyPrecedes($1.path.utf8)
        }
    }

    public func entry(named path: String) -> Data? {
        entries.first { $0.path == path }?.data
    }

    /// Encodes every entry as a stored ZIP with fixed timestamps and sorted
    /// paths, so equal contents always produce identical bytes.
    public func encoded() throws -> Data {
        guard entries.count <= Int(UInt16.max) else {
            throw ZipArchiveError.entryTooLarge("Too many zip entries")
        }

        var output: [UInt8] = []
        var centralDirectory: [UInt8] = []
        var centralEntries: [(name: [UInt8], crc: UInt32, size: UInt32, offset: UInt32)] = []

        for entry in entries {
            let name = Array(entry.path.utf8)
            let data = Array(entry.data)
            let crc = ZipArchive.crc32(entry.data)
            let size = UInt32(data.count)
            let offset = UInt32(output.count)

            output.appendUInt32(0x0403_4B50)  // local file header
            output.appendUInt16(20)  // version needed to extract
            output.appendUInt16(0x0800)  // UTF-8 filename flag
            output.appendUInt16(0)  // compression method: stored
            output.appendUInt16(0)  // mod time: 00:00:00
            output.appendUInt16(0x0021)  // mod date: 1980-01-01
            output.appendUInt32(crc)
            output.appendUInt32(size)
            output.appendUInt32(size)
            output.appendUInt16(UInt16(name.count))
            output.appendUInt16(0)  // extra length
            output.append(contentsOf: name)
            output.append(contentsOf: data)

            centralEntries.append((name: name, crc: crc, size: size, offset: offset))
        }

        let centralOffset = UInt32(output.count)
        for item in centralEntries {
            centralDirectory.appendUInt32(0x0201_4B50)  // central header
            centralDirectory.appendUInt16(20)  // version made by
            centralDirectory.appendUInt16(20)  // version needed
            centralDirectory.appendUInt16(0x0800)  // UTF-8 flag
            centralDirectory.appendUInt16(0)  // stored
            centralDirectory.appendUInt16(0)  // mod time
            centralDirectory.appendUInt16(0x0021)  // mod date
            centralDirectory.appendUInt32(item.crc)
            centralDirectory.appendUInt32(item.size)
            centralDirectory.appendUInt32(item.size)
            centralDirectory.appendUInt16(UInt16(item.name.count))
            centralDirectory.appendUInt16(0)  // extra length
            centralDirectory.appendUInt16(0)  // comment length
            centralDirectory.appendUInt16(0)  // disk number start
            centralDirectory.appendUInt16(0)  // internal attributes
            centralDirectory.appendUInt32(0)  // external attributes
            centralDirectory.appendUInt32(item.offset)
            centralDirectory.append(contentsOf: item.name)
        }

        output.append(contentsOf: centralDirectory)
        output.appendUInt32(0x0605_4B50)  // end of central directory
        output.appendUInt16(0)  // disk number
        output.appendUInt16(0)  // central directory start disk
        output.appendUInt16(UInt16(entries.count))
        output.appendUInt16(UInt16(entries.count))
        output.appendUInt32(UInt32(centralDirectory.count))
        output.appendUInt32(centralOffset)
        output.appendUInt16(0)  // comment length

        return Data(output)
    }

    /// Reads a stored-entry ZIP archive. Corrupt, truncated or unsupported
    /// archives throw `ZipArchiveError` rather than trapping.
    public static func read(_ data: Data) throws -> ZipArchive {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw ZipArchiveError.invalidFormat("Zip too small to contain an end record")
        }

        let minimumEOCD = max(0, bytes.count - 22 - Int(UInt16.max))
        var eocdOffset: Int?
        var search = bytes.count - 22
        while search >= minimumEOCD {
            if uint32(bytes, at: search) == 0x0605_4B50 {
                let commentLength = Int(uint16(bytes, at: search + 20))
                if search + 22 + commentLength == bytes.count {
                    eocdOffset = search
                    break
                }
            }
            search -= 1
        }
        guard let eocd = eocdOffset else {
            throw ZipArchiveError.invalidFormat("End of central directory record not found")
        }

        let diskNumber = uint16(bytes, at: eocd + 4)
        let centralDisk = uint16(bytes, at: eocd + 6)
        let entriesOnDisk = uint16(bytes, at: eocd + 8)
        let totalEntries = uint16(bytes, at: eocd + 10)
        let centralSize = Int(uint32(bytes, at: eocd + 12))
        let centralOffset = Int(uint32(bytes, at: eocd + 16))

        guard diskNumber == 0, centralDisk == 0, entriesOnDisk == totalEntries else {
            throw ZipArchiveError.invalidFormat("Multi-disk zip archives are not supported")
        }
        guard centralOffset >= 0, centralSize >= 0, centralOffset + centralSize <= bytes.count else {
            throw ZipArchiveError.invalidFormat("Central directory lies outside the archive")
        }

        var entries: [ZipEntry] = []
        var cursor = centralOffset
        for _ in 0..<Int(totalEntries) {
            guard cursor + 46 <= bytes.count,
                uint32(bytes, at: cursor) == 0x0201_4B50
            else {
                throw ZipArchiveError.invalidFormat("Invalid central directory entry")
            }
            let method = uint16(bytes, at: cursor + 10)
            guard method == 0 else {
                throw ZipArchiveError.unsupportedCompressionMethod(method)
            }
            let crc = uint32(bytes, at: cursor + 16)
            let compressedSize = Int(uint32(bytes, at: cursor + 20))
            let uncompressedSize = Int(uint32(bytes, at: cursor + 24))
            let nameLength = Int(uint16(bytes, at: cursor + 28))
            let extraLength = Int(uint16(bytes, at: cursor + 30))
            let commentLength = Int(uint16(bytes, at: cursor + 32))
            let localOffset = Int(uint32(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            let nextCursor = nameEnd + extraLength + commentLength
            guard nameEnd <= bytes.count, nextCursor <= bytes.count else {
                throw ZipArchiveError.invalidFormat("Central directory entry is truncated")
            }
            guard let path = String(bytes: bytes[nameStart..<nameEnd], encoding: .utf8) else {
                throw ZipArchiveError.invalidFormat("Zip entry path is not valid UTF-8")
            }
            guard compressedSize == uncompressedSize else {
                throw ZipArchiveError.invalidFormat("Stored entry has mismatched sizes: \(path)")
            }
            guard localOffset >= 0, localOffset + 30 <= bytes.count,
                uint32(bytes, at: localOffset) == 0x0403_4B50
            else {
                throw ZipArchiveError.invalidFormat("Invalid local file header for \(path)")
            }
            let localNameLength = Int(uint16(bytes, at: localOffset + 26))
            let localExtraLength = Int(uint16(bytes, at: localOffset + 28))
            let localNameStart = localOffset + 30
            let localNameEnd = localNameStart + localNameLength
            let dataStart = localNameEnd + localExtraLength
            let dataEnd = dataStart + compressedSize
            guard localNameEnd <= bytes.count,
                dataStart <= bytes.count,
                dataEnd <= bytes.count
            else {
                throw ZipArchiveError.invalidFormat("Zip entry data lies outside the archive: \(path)")
            }
            guard bytes[localNameStart..<localNameEnd] == bytes[nameStart..<nameEnd] else {
                throw ZipArchiveError.invalidFormat("Local and central entry names differ for \(path)")
            }

            let entryData = Data(bytes[dataStart..<dataEnd])
            guard crc32(entryData) == crc else {
                throw ZipArchiveError.checksumMismatch(path)
            }
            entries.append(ZipEntry(path: path, data: entryData))
            cursor = nextCursor
        }

        return try ZipArchive(entries: entries)
    }

    /// Standard ZIP CRC-32 (IEEE 802.3 polynomial, reflected).
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ crcTable[index]
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 {
            if crc & 1 == 1 {
                crc = (crc >> 1) ^ 0xEDB8_8320
            } else {
                crc >>= 1
            }
        }
        return crc
    }

    private static func uint16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

}

private extension Array where Element == UInt8 {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 24))
    }
}
