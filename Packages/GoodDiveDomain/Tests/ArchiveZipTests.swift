import Foundation
import Testing
import GoodDiveDomain

@Suite("Archive zip container")
struct ArchiveZipTests {
    @Test("writes a deterministic stored-entry zip and reads entries back")
    func deterministicRoundTrip() throws {
        let entries = [
            ZipEntry(path: "tables/dives.json", data: Data("[]".utf8)),
            ZipEntry(path: "manifest.json", data: Data("{\"schemaVersion\":1}".utf8)),
        ]

        let archive = try ZipArchive(entries: entries)
        let encoded = try archive.encoded()
        let reversedArchive = try ZipArchive(entries: entries.reversed())
        let reversedEncoded = try reversedArchive.encoded()

        #expect(encoded == reversedEncoded)
        #expect(archive.paths == ["manifest.json", "tables/dives.json"])

        let decoded = try ZipArchive.read(encoded)
        #expect(decoded.paths == archive.paths)
        #expect(decoded.entry(named: "manifest.json") == Data("{\"schemaVersion\":1}".utf8))
        #expect(decoded.entry(named: "tables/dives.json") == Data("[]".utf8))
        #expect(decoded.entry(named: "missing") == nil)
    }

    @Test("zip writer rejects invalid entry definitions")
    func writerValidation() throws {
        #expect(throws: ZipArchiveError.invalidFormat("Zip entry path must not be empty")) {
            _ = try ZipArchive(entries: [ZipEntry(path: "", data: Data())])
        }
        let longPath = String(repeating: "a", count: Int(UInt16.max) + 1)
        #expect(throws: ZipArchiveError.entryTooLarge(longPath)) {
            _ = try ZipArchive(entries: [ZipEntry(path: longPath, data: Data())])
        }
        #expect(throws: ZipArchiveError.duplicateEntry("a.txt")) {
            _ = try ZipArchive(entries: [
                ZipEntry(path: "a.txt", data: Data("1".utf8)),
                ZipEntry(path: "a.txt", data: Data("2".utf8)),
            ])
        }

        let tooMany = (0...Int(UInt16.max)).map {
            ZipEntry(path: "entry-\($0)", data: Data())
        }
        let archive = try ZipArchive(entries: tooMany)
        #expect(throws: ZipArchiveError.entryTooLarge("Too many zip entries")) {
            _ = try archive.encoded()
        }
    }

    @Test("zip reader rejects malformed, corrupt and unsupported archives")
    func readerValidation() throws {
        let base = try ZipArchive(
            entries: [
                ZipEntry(path: "a.txt", data: Data("hello".utf8)),
                ZipEntry(path: "b.txt", data: Data("world".utf8)),
            ]
        ).encoded()

        #expect(throws: ZipArchiveError.invalidFormat("Zip too small to contain an end record")) {
            _ = try ZipArchive.read(Data([0x00, 0x01]))
        }

        let noEOCD = Data(repeating: 0, count: 64)
        #expect(throws: ZipArchiveError.invalidFormat("End of central directory record not found")) {
            _ = try ZipArchive.read(noEOCD)
        }

        // EOCD starts at count - 22. Fields: +4 disk number, +6 central disk,
        // +12 central size, +16 central offset.
        var multiDisk = [UInt8](base)
        multiDisk[base.count - 22 + 4] = 1
        #expect(throws: ZipArchiveError.invalidFormat("Multi-disk zip archives are not supported")) {
            _ = try ZipArchive.read(Data(multiDisk))
        }

        var badCentralOffset = [UInt8](base)
        badCentralOffset.writeUInt32(0xFFFF_FFFF, at: base.count - 22 + 16)
        #expect(throws: ZipArchiveError.invalidFormat("Central directory lies outside the archive")) {
            _ = try ZipArchive.read(Data(badCentralOffset))
        }

        let centralOffset = Int(readUInt32([UInt8](base), at: base.count - 22 + 16))

        var badCentralSignature = [UInt8](base)
        badCentralSignature[centralOffset] = 0
        #expect(throws: ZipArchiveError.invalidFormat("Invalid central directory entry")) {
            _ = try ZipArchive.read(Data(badCentralSignature))
        }

        var deflated = [UInt8](base)
        deflated[centralOffset + 10] = 8
        deflated[centralOffset + 11] = 0
        #expect(throws: ZipArchiveError.unsupportedCompressionMethod(8)) {
            _ = try ZipArchive.read(Data(deflated))
        }

        var truncatedName = [UInt8](base)
        truncatedName.writeUInt16(0xFFFF, at: centralOffset + 28)
        #expect(throws: ZipArchiveError.invalidFormat("Central directory entry is truncated")) {
            _ = try ZipArchive.read(Data(truncatedName))
        }

        var badUTF8 = [UInt8](base)
        badUTF8[centralOffset + 46] = 0xFF
        #expect(throws: ZipArchiveError.invalidFormat("Zip entry path is not valid UTF-8")) {
            _ = try ZipArchive.read(Data(badUTF8))
        }

        var mismatchedSizes = [UInt8](base)
        mismatchedSizes.writeUInt32(6, at: centralOffset + 20)
        #expect(throws: ZipArchiveError.invalidFormat("Stored entry has mismatched sizes: a.txt")) {
            _ = try ZipArchive.read(Data(mismatchedSizes))
        }

        var badLocalHeader = [UInt8](base)
        badLocalHeader[0] = 0
        #expect(throws: ZipArchiveError.invalidFormat("Invalid local file header for a.txt")) {
            _ = try ZipArchive.read(Data(badLocalHeader))
        }

        var dataOutside = [UInt8](base)
        dataOutside.writeUInt32(0x00FF_FFFF, at: centralOffset + 20)
        dataOutside.writeUInt32(0x00FF_FFFF, at: centralOffset + 24)
        #expect(throws: ZipArchiveError.invalidFormat("Zip entry data lies outside the archive: a.txt")) {
            _ = try ZipArchive.read(Data(dataOutside))
        }

        var mismatchedName = [UInt8](base)
        mismatchedName[30] = 0x78  // local name for entry "a.txt" becomes "x.txt"
        #expect(throws: ZipArchiveError.invalidFormat("Local and central entry names differ for a.txt")) {
            _ = try ZipArchive.read(Data(mismatchedName))
        }

        var badChecksum = [UInt8](base)
        let nameLength = Int(readUInt16(badChecksum, at: 26))
        badChecksum[30 + nameLength] ^= 0xFF
        #expect(throws: ZipArchiveError.checksumMismatch("a.txt")) {
            _ = try ZipArchive.read(Data(badChecksum))
        }

        // A trailing EOCD comment is still a valid archive.
        var commented = [UInt8](base)
        commented.append(contentsOf: Array("ok".utf8))
        let oldCount = commented.count - 2
        commented.writeUInt16(2, at: oldCount - 22 + 20)
        let decoded = try ZipArchive.read(Data(commented))
        #expect(decoded.entry(named: "a.txt") == Data("hello".utf8))
    }
}

private func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
    UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
}

private func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    UInt32(bytes[offset])
        | (UInt32(bytes[offset + 1]) << 8)
        | (UInt32(bytes[offset + 2]) << 16)
        | (UInt32(bytes[offset + 3]) << 24)
}

private extension Array where Element == UInt8 {
    mutating func writeUInt16(_ value: UInt16, at offset: Int) {
        self[offset] = UInt8(truncatingIfNeeded: value)
        self[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    mutating func writeUInt32(_ value: UInt32, at offset: Int) {
        self[offset] = UInt8(truncatingIfNeeded: value)
        self[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
        self[offset + 2] = UInt8(truncatingIfNeeded: value >> 16)
        self[offset + 3] = UInt8(truncatingIfNeeded: value >> 24)
    }
}
