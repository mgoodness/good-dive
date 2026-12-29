import Foundation
import GoodDiveDomain

struct SimulatedStoreFailure: Error, LocalizedError {
    var errorDescription: String? { "Storage unavailable" }
}

/// Shared toggle for simulating read failures in view-model load-state tests.
actor StoreReadFailureSwitch {
    private var failing = false

    func setFailing(_ value: Bool) {
        failing = value
    }

    func isFailing() -> Bool {
        failing
    }
}

/// Test double forwarding every store call to `inner` except one Gas-supply
/// operation, which always fails, to verify view-model error handling.
struct FailingGasSupplyStore: GoodDiveStore {
    enum FailingOperation {
        case save
        case delete
        case readAll
        case saveDive
    }

    let inner: InMemoryGoodDiveStore
    let failingOperation: FailingOperation
    let readFailureSwitch: StoreReadFailureSwitch?

    init(
        inner: InMemoryGoodDiveStore,
        failing operation: FailingOperation,
        readFailureSwitch: StoreReadFailureSwitch? = nil
    ) {
        self.inner = inner
        self.failingOperation = operation
        self.readFailureSwitch = readFailureSwitch
    }

    private func failReadIfNeeded() async throws {
        if failingOperation == .readAll {
            throw SimulatedStoreFailure()
        }
        if let readFailureSwitch, await readFailureSwitch.isFailing() {
            throw SimulatedStoreFailure()
        }
    }

    func saveDive(_ dive: Dive) async throws {
        if failingOperation == .saveDive { throw SimulatedStoreFailure() }
        try await inner.saveDive(dive)
    }
    func dive(id: UUID) async throws -> Dive? {
        try await failReadIfNeeded()
        return try await inner.dive(id: id)
    }
    func dives(matching query: DiveQuery) async throws -> [Dive] {
        try await failReadIfNeeded()
        return try await inner.dives(matching: query)
    }
    func deleteDive(id: UUID) async throws { try await inner.deleteDive(id: id) }

    func saveSourceRecord(_ record: SourceRecord) async throws { try await inner.saveSourceRecord(record) }
    func sourceRecord(id: UUID) async throws -> SourceRecord? { try await inner.sourceRecord(id: id) }
    func allSourceRecords() async throws -> [SourceRecord] { try await inner.allSourceRecords() }
    func deleteSourceRecord(id: UUID) async throws { try await inner.deleteSourceRecord(id: id) }
    func saveSampleChunk(_ chunk: SampleChunk) async throws { try await inner.saveSampleChunk(chunk) }
    func sampleChunks(sourceRecordID: UUID) async throws -> [SampleChunk] {
        try await inner.sampleChunks(sourceRecordID: sourceRecordID)
    }
    func deleteSampleChunk(id: UUID) async throws { try await inner.deleteSampleChunk(id: id) }
    func deleteSampleChunks(sourceRecordID: UUID) async throws {
        try await inner.deleteSampleChunks(sourceRecordID: sourceRecordID)
    }
    func upsertImportedBundle(_ bundle: SourceRecordBundle) async throws -> SourceRecordUpsertOutcome {
        try await inner.upsertImportedBundle(bundle)
    }

    func saveDiveComputer(_ computer: DiveComputer) async throws {
        try await inner.saveDiveComputer(computer)
    }
    func diveComputer(serial: DiveComputerSerial) async throws -> DiveComputer? {
        try await inner.diveComputer(serial: serial)
    }
    func allDiveComputers() async throws -> [DiveComputer] {
        try await inner.allDiveComputers()
    }
    func deleteDiveComputer(serial: DiveComputerSerial) async throws {
        try await inner.deleteDiveComputer(serial: serial)
    }
    func setDiveComputerName(_ name: String?, for serial: DiveComputerSerial) async throws {
        try await inner.setDiveComputerName(name, for: serial)
    }
    func upsertDiveComputerMetadata(
        serial: DiveComputerSerial,
        model: String?,
        firmware: String?,
        lastSeen: Date
    ) async throws {
        try await inner.upsertDiveComputerMetadata(
            serial: serial,
            model: model,
            firmware: firmware,
            lastSeen: lastSeen
        )
    }

    func saveGasSupply(_ supply: GasSupply) async throws {
        if failingOperation == .save { throw SimulatedStoreFailure() }
        try await inner.saveGasSupply(supply)
    }
    func gasSupply(id: UUID) async throws -> GasSupply? { try await inner.gasSupply(id: id) }
    func gasSupplies(diveID: UUID) async throws -> [GasSupply] {
        try await inner.gasSupplies(diveID: diveID)
    }
    func allGasSupplies() async throws -> [GasSupply] { try await inner.allGasSupplies() }
    func deleteGasSupply(id: UUID) async throws {
        if failingOperation == .delete { throw SimulatedStoreFailure() }
        try await inner.deleteGasSupply(id: id)
    }

    func saveTransmitter(_ transmitter: Transmitter) async throws {
        try await inner.saveTransmitter(transmitter)
    }
    func transmitter(id: UUID) async throws -> Transmitter? { try await inner.transmitter(id: id) }
    func allTransmitters() async throws -> [Transmitter] { try await inner.allTransmitters() }
    func deleteTransmitter(id: UUID) async throws { try await inner.deleteTransmitter(id: id) }
    func savePressureGap(_ gap: PressureGap) async throws { try await inner.savePressureGap(gap) }
    func pressureGap(id: UUID) async throws -> PressureGap? { try await inner.pressureGap(id: id) }
    func pressureGaps(gasSupplyID: UUID) async throws -> [PressureGap] {
        try await inner.pressureGaps(gasSupplyID: gasSupplyID)
    }
    func allPressureGaps() async throws -> [PressureGap] { try await inner.allPressureGaps() }
    func deletePressureGap(id: UUID) async throws { try await inner.deletePressureGap(id: id) }

    func saveDiveDerivation(_ record: DiveDerivationRecord) async throws {
        try await inner.saveDiveDerivation(record)
    }
    func diveDerivation(id: UUID) async throws -> DiveDerivationRecord? {
        try await inner.diveDerivation(id: id)
    }
    func allDiveDerivations() async throws -> [DiveDerivationRecord] {
        try await inner.allDiveDerivations()
    }
    func deleteDiveDerivation(id: UUID) async throws { try await inner.deleteDiveDerivation(id: id) }

    func saveEquipmentConfiguration(_ configuration: EquipmentConfiguration) async throws {
        try await inner.saveEquipmentConfiguration(configuration)
    }
    func equipmentConfiguration(id: UUID) async throws -> EquipmentConfiguration? {
        try await inner.equipmentConfiguration(id: id)
    }
    func allEquipmentConfigurations() async throws -> [EquipmentConfiguration] {
        try await failReadIfNeeded()
        return try await inner.allEquipmentConfigurations()
    }
    func deleteEquipmentConfiguration(id: UUID) async throws {
        try await inner.deleteEquipmentConfiguration(id: id)
    }

    func saveWeightCheck(_ check: WeightCheck) async throws { try await inner.saveWeightCheck(check) }
    func weightCheck(id: UUID) async throws -> WeightCheck? { try await inner.weightCheck(id: id) }
    func weightCheck(forDiveID diveID: UUID) async throws -> WeightCheck? {
        try await inner.weightCheck(forDiveID: diveID)
    }
    func allWeightChecks() async throws -> [WeightCheck] { try await inner.allWeightChecks() }
    func deleteWeightCheck(id: UUID) async throws { try await inner.deleteWeightCheck(id: id) }

    func saveDiveSite(_ site: DiveSite) async throws { try await inner.saveDiveSite(site) }
    func diveSite(id: UUID) async throws -> DiveSite? { try await inner.diveSite(id: id) }
    func allDiveSites() async throws -> [DiveSite] {
        try await failReadIfNeeded()
        return try await inner.allDiveSites()
    }
    func deleteDiveSite(id: UUID) async throws { try await inner.deleteDiveSite(id: id) }
    func savePerson(_ person: Person) async throws { try await inner.savePerson(person) }
    func person(id: UUID) async throws -> Person? { try await inner.person(id: id) }
    func allPeople() async throws -> [Person] { try await inner.allPeople() }
    func deletePerson(id: UUID) async throws { try await inner.deletePerson(id: id) }
    func saveOperator(_ operatorRecord: Operator) async throws {
        try await inner.saveOperator(operatorRecord)
    }
    func `operator`(id: UUID) async throws -> Operator? { try await inner.operator(id: id) }
    func allOperators() async throws -> [Operator] { try await inner.allOperators() }
    func deleteOperator(id: UUID) async throws { try await inner.deleteOperator(id: id) }
    func saveTrip(_ trip: Trip) async throws { try await inner.saveTrip(trip) }
    func trip(id: UUID) async throws -> Trip? { try await inner.trip(id: id) }
    func allTrips() async throws -> [Trip] { try await inner.allTrips() }
    func deleteTrip(id: UUID) async throws { try await inner.deleteTrip(id: id) }
    func saveLabel(_ label: Label) async throws { try await inner.saveLabel(label) }
    func label(id: UUID) async throws -> Label? { try await inner.label(id: id) }
    func allLabels() async throws -> [Label] {
        try await failReadIfNeeded()
        return try await inner.allLabels()
    }
    func deleteLabel(id: UUID) async throws { try await inner.deleteLabel(id: id) }

    func saveOverride(_ override: Override) async throws { try await inner.saveOverride(override) }
    func override(id: UUID) async throws -> Override? { try await inner.override(id: id) }
    func overrides(targetID: UUID) async throws -> [Override] {
        try await inner.overrides(targetID: targetID)
    }
    func allOverrides() async throws -> [Override] { try await inner.allOverrides() }
    func deleteOverride(id: UUID) async throws { try await inner.deleteOverride(id: id) }

    func saveAlias(_ alias: IdentityAlias) async throws { try await inner.saveAlias(alias) }
    func alias(sourceIdentity: UUID) async throws -> IdentityAlias? {
        try await inner.alias(sourceIdentity: sourceIdentity)
    }
    func allAliases() async throws -> [IdentityAlias] { try await inner.allAliases() }
    func deleteAlias(sourceIdentity: UUID) async throws {
        try await inner.deleteAlias(sourceIdentity: sourceIdentity)
    }
    func saveTombstone(_ tombstone: DiveTombstone) async throws {
        try await inner.saveTombstone(tombstone)
    }
    func tombstone(absorbedDiveID: UUID) async throws -> DiveTombstone? {
        try await inner.tombstone(absorbedDiveID: absorbedDiveID)
    }
    func allTombstones() async throws -> [DiveTombstone] { try await inner.allTombstones() }
    func deleteTombstone(absorbedDiveID: UUID) async throws {
        try await inner.deleteTombstone(absorbedDiveID: absorbedDiveID)
    }

    func saveSettings(_ settings: AppSettings) async throws { try await inner.saveSettings(settings) }
    func settings() async throws -> AppSettings? {
        try await failReadIfNeeded()
        return try await inner.settings()
    }
}
