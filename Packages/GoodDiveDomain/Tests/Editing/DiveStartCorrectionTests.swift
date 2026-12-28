import Foundation
import Testing
import GoodDiveDomain

@Suite("Dive start correction")
struct DiveStartCorrectionTests {
    private let imported = LocalDateTime(year: 2026, month: 1, day: 15, hour: 9)
    private let corrected = LocalDateTime(year: 2026, month: 1, day: 15, hour: 14)
    private let newer = LocalDateTime(year: 2026, month: 1, day: 15, hour: 10)

    private func record(_ start: LocalDateTime?, fingerprint: UInt32 = 1) -> SourceRecord {
        SourceRecord(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: fingerprint),
            rawPNF: Data([1]),
            createdAt: Date(timeIntervalSince1970: 0),
            startDateTime: start,
            modelCode: 13,
            logversion: 17,
            sampleIntervalMilliseconds: 10_000,
            deviceDuration: DeviceDuration(seconds: 60),
            sampleCount: 1
        )
    }

    @Test("an untouched value resolves to itself")
    func untouched() {
        #expect(DiveStartCorrection.resolved(draft: imported, baseline: imported) == imported)
        #expect(!DiveStartCorrection.isCorrected(current: imported, baseline: imported))
    }

    @Test("an edited value is corrected")
    func edited() {
        #expect(DiveStartCorrection.isCorrected(current: corrected, baseline: imported))
        #expect(DiveStartCorrection.resolved(draft: corrected, baseline: imported) == corrected)
    }

    @Test("clearing reverts to the baseline, or to none without one")
    func clearing() {
        #expect(DiveStartCorrection.resolved(draft: nil, baseline: imported) == imported)
        #expect(DiveStartCorrection.resolved(draft: nil, baseline: nil) == nil)
    }

    @Test("a start can be given to a dive with none")
    func givenStart() {
        #expect(DiveStartCorrection.resolved(draft: corrected, baseline: nil) == corrected)
        #expect(DiveStartCorrection.isCorrected(current: corrected, baseline: nil))
    }

    @Test("re-import refreshes an uncorrected start and keeps a corrected one")
    func reimport() {
        #expect(DiveStartCorrection.afterReimport(current: imported, previousImported: imported, incoming: newer) == newer)
        #expect(DiveStartCorrection.afterReimport(current: corrected, previousImported: imported, incoming: newer) == corrected)
        #expect(DiveStartCorrection.afterReimport(current: imported, previousImported: imported, incoming: nil) == imported)
        #expect(DiveStartCorrection.afterReimport(current: nil, previousImported: nil, incoming: newer) == newer)
        #expect(DiveStartCorrection.afterReimport(current: corrected, previousImported: nil, incoming: newer) == corrected)
    }

    @Test("baseline comes from computer-backed dives only")
    func baseline() {
        let computer = Dive(id: UUID(), identityKind: .computerSource, createdAt: Date(timeIntervalSince1970: 0))
        let manual = Dive(id: UUID(), identityKind: .manual, createdAt: Date(timeIntervalSince1970: 0))
        let split = Dive(id: UUID(), identityKind: .splitDerived, createdAt: Date(timeIntervalSince1970: 0))
        let records = [record(newer, fingerprint: 2), record(imported)]
        #expect(DiveStartCorrection.baseline(for: computer, sourceRecords: records) == imported)
        #expect(DiveStartCorrection.baseline(for: manual, sourceRecords: records) == nil)
        #expect(DiveStartCorrection.baseline(for: split, sourceRecords: records) == nil)
        #expect(DiveStartCorrection.baseline(for: computer, sourceRecords: [record(nil)]) == nil)
    }
}
