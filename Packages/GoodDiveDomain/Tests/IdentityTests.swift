import Foundation
import Testing
@testable import GoodDiveDomain

private func uuid(_ string: String) -> UUID {
    UUID(uuidString: string)!
}

@Suite("Deterministic identity")
struct IdentityTests {
    @Test("SHA-256 matches published test vectors")
    func sha256MatchesKnownVectors() {
        #expect(SHA256.hexDigest(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(
            SHA256.hexDigest(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("source-record identity derives a stable namespace UUID from serial and fingerprint")
    func sourceRecordIdentityIsStable() {
        // Expected values computed independently with Python's hashlib from the
        // documented v1 namespace and name layout.
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x6553_F100)
        )
        #expect(identity.deterministicUUID == uuid("d134c5cc-5ed8-803a-b1f2-61e450c2490c"))
        #expect(
            DeterministicUUID.sourceRecord(
                serial: DiveComputerSerial("00000000"), fingerprint: PNFFingerprint(rawValue: 0))
                == uuid("5eba8e54-f7e6-846c-b078-4d57d13f2d8d"))
        #expect(
            DeterministicUUID.sourceRecord(
                serial: DiveComputerSerial("ABC123"), fingerprint: PNFFingerprint(rawValue: 0x0102_0304))
                == uuid("c794b385-9b34-8654-a4d4-ddcdaba8857e"))
        #expect(
            DeterministicUUID.sourceRecord(
                serial: DiveComputerSerial("ABC123"), fingerprint: PNFFingerprint(rawValue: 0x0102_0305))
                == uuid("2069b6ea-47c9-8742-af0f-5e047e7eadd4"))
    }

    @Test("serial normalization and fingerprint byte order are part of the stable name")
    func identityNameEncodingIsCanonical() {
        let normalized = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("  abc123\n"),
            fingerprint: PNFFingerprint(bytes: [0x01, 0x02, 0x03, 0x04])
        )
        let plain = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("ABC123"),
            fingerprint: PNFFingerprint(rawValue: 0x0102_0304)
        )
        #expect(normalized == plain)
        #expect(normalized.deterministicUUID == plain.deterministicUUID)
        #expect(plain.fingerprint.bytes == [0x01, 0x02, 0x03, 0x04])
        #expect(plain.fingerprint.hexString == "01020304")
        #expect(PNFFingerprint(rawValue: 0x0102_0304).rawValue == 0x0102_0304)
    }

    @Test("derived split, alias, tombstone and sample-chunk identities are deterministic and distinct")
    func derivedIdentitiesAreDeterministic() {
        let base = uuid("11111111-2222-3333-4444-555555555555")
        let split = DeterministicUUID.splitDive(originalDiveID: base, splitPoint: DiveSplitPoint(sampleIndex: 42))
        let splitAtIndex43 = DeterministicUUID.splitDive(
            originalDiveID: base, splitPoint: DiveSplitPoint(sampleIndex: 43))

        #expect(split == uuid("1172b94b-8c47-8fc1-bab3-b6c5de90d904"))
        #expect(splitAtIndex43 == uuid("a66a6fff-39a6-84ed-a119-8d5a5dd9c3d2"))
        #expect(split != splitAtIndex43)
        #expect(split != base)

        #expect(DeterministicUUID.alias(sourceDiveID: base) == uuid("1e4b221f-957b-8c68-9db9-776221cb7da3"))
        #expect(DeterministicUUID.tombstone(absorbedDiveID: base) == uuid("548ea964-aba6-82a2-97ef-dba1bb6b27a1"))
        #expect(
            DeterministicUUID.sampleChunk(sourceRecordID: base, chunkIndex: 0)
                == uuid("c49aa9f0-5637-8a2a-9cf0-518419767d99"))
        #expect(
            DeterministicUUID.sampleChunk(sourceRecordID: base, chunkIndex: 1)
                == uuid("8c713f7b-b98d-8190-87a1-a5d886ce80b8"))
        // Expected values computed independently with Python's hashlib from
        // the documented v1 namespace and transmitter serial name layout.
        #expect(DeterministicUUID.transmitter(serialNumber: "210634") == uuid("6d67db38-acc1-8158-b47a-ee9317d0b4eb"))
        #expect(DeterministicUUID.transmitter(serialNumber: " 012345 ") == uuid("045f47f6-8bea-8573-9500-2659a365f605"))
    }

    @Test("derived UUIDs carry the RFC 9562 version 8 and variant bits")
    func derivedUUIDsUseVersion8Variant() {
        let id = DeterministicUUID.sourceRecord(
            serial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x6553_F100)
        )
        let bytes = id.uuid
        #expect((bytes.6 & 0xF0) == 0x80)
        #expect((bytes.8 & 0xC0) == 0x80)
    }
}

@Suite("Dive computer identity")
struct DiveComputerIdentityTests {
    @Test("dive computer identity derives a stable UUID from the canonical serial")
    func diveComputerIdentityIsStable() {
        // Expected values computed independently with Python's hashlib from
        // the documented v1 namespace and dive-computer name layout.
        #expect(
            DeterministicUUID.diveComputer(serial: DiveComputerSerial("00000000"))
                == uuid("3097260e-917e-86b6-b51c-bfb0bb8d999b")
        )
        #expect(
            DeterministicUUID.diveComputer(serial: DiveComputerSerial("ABC123"))
                == uuid("0caf0e31-d2bc-83ae-80ba-951590455eb4")
        )
        let normalized = DiveComputer(serial: DiveComputerSerial("  abc123\n"), name: "Backup")
        let plain = DiveComputer(serial: DiveComputerSerial("ABC123"))
        #expect(normalized.id == plain.id)
        #expect(plain.id == uuid("0caf0e31-d2bc-83ae-80ba-951590455eb4"))
    }
}
