import Foundation
import Testing
@testable import GoodDiveImport

@Suite("Manifest")
struct ManifestTests {
    @Test func parsesLiveAndDeletedRecordsInOrder() throws {
        var page = Data()
        page.append(Self.record(header: 0xA5C4, fingerprint: 0x6A4E328E, address: 0x00177220, fill: 0x11))
        page.append(Self.record(header: 0x5A23, fingerprint: 0x12345678, address: 0x00223344, fill: 0x22))
        page.append(Self.record(header: 0xA5C4, fingerprint: 0x00000001, address: 0x00000040, fill: 0xFF))
        // Zero-filled slots stop processing of the page.
        page.append(Data(count: 32 * 3))

        let manifest = try PNFManifest.parse(page)
        #expect(
            manifest.dives == [
                PNFManifestDive(fingerprint: 0x6A4E328E, address: 0x00177220),
                PNFManifestDive(fingerprint: 0x00000001, address: 0x00000040),
            ])
        #expect(manifest.deletedCount == 1)
        #expect(manifest.parsedSlotCount == 3)
        #expect(manifest.slotCount == 6)
        #expect(!manifest.isFull)
    }

    @Test func unrecognisedHeaderStopsPage() throws {
        var page = Data()
        page.append(Self.record(header: 0xA5C4, fingerprint: 1, address: 2))
        page.append(Self.record(header: 0xDEAD, fingerprint: 3, address: 4))
        page.append(Self.record(header: 0xA5C4, fingerprint: 5, address: 6))

        let manifest = try PNFManifest.parse(page)
        #expect(manifest.dives == [PNFManifestDive(fingerprint: 1, address: 2)])
        #expect(manifest.deletedCount == 0)
        #expect(manifest.parsedSlotCount == 1)
    }

    @Test func fullPageReportsFull() throws {
        var page = Data()
        for index in 0..<48 {
            page.append(
                Self.record(
                    header: index == 7 ? 0x5A23 : 0xA5C4,
                    fingerprint: UInt32(index),
                    address: UInt32(index * 32)
                ))
        }
        let manifest = try PNFManifest.parse(page)
        #expect(manifest.dives.count == 47)
        #expect(manifest.deletedCount == 1)
        #expect(manifest.parsedSlotCount == 48)
        #expect(manifest.slotCount == 48)
        #expect(manifest.isFull)
    }

    @Test func opaqueRemainderDoesNotAffectParsing() throws {
        var first = Self.record(header: 0xA5C4, fingerprint: 0xCAFEBABE, address: 0x01020304, fill: 0x00)
        var second = first
        for index in 0..<32 {
            if index == 0 || index == 1 || (4..<8).contains(index) || (20..<24).contains(index) {
                continue
            }
            first[index] = 0xAA
            second[index] = UInt8((index * 13) & 0xFF)
        }
        let manifest = try PNFManifest.parse(first + second)
        let expected = PNFManifestDive(fingerprint: 0xCAFEBABE, address: 0x01020304)
        #expect(manifest.dives == [expected, expected])
    }

    @Test func resolvesAbsoluteAddressAgainstBase() {
        let dive = PNFManifestDive(fingerprint: 0x11223344, address: 0x00177220)
        #expect(dive.absoluteAddress(baseAddress: 0x80000000) == 0x80177220)
        #expect(PNFManifestDive.pnfBaseAddress == 0x80000000)
    }

    @Test func rejectsLengthNotMultipleOf32() {
        #expect(throws: PNFManifestError.invalidLength(33)) {
            try PNFManifest.parse(Data(count: 33))
        }
    }

    @Test func rejectsEmptyPage() {
        #expect(throws: PNFManifestError.invalidLength(0)) {
            try PNFManifest.parse(Data())
        }
    }

    static func record(header: UInt16, fingerprint: UInt32, address: UInt32, fill: UInt8 = 0) -> Data {
        var bytes = [UInt8](repeating: fill, count: 32)
        bytes[0] = UInt8((header >> 8) & 0xFF)
        bytes[1] = UInt8(header & 0xFF)
        bytes[4] = UInt8((fingerprint >> 24) & 0xFF)
        bytes[5] = UInt8((fingerprint >> 16) & 0xFF)
        bytes[6] = UInt8((fingerprint >> 8) & 0xFF)
        bytes[7] = UInt8(fingerprint & 0xFF)
        bytes[20] = UInt8((address >> 24) & 0xFF)
        bytes[21] = UInt8((address >> 16) & 0xFF)
        bytes[22] = UInt8((address >> 8) & 0xFF)
        bytes[23] = UInt8(address & 0xFF)
        return Data(bytes)
    }
}
