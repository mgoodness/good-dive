import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("App shell view model")
@MainActor
struct AppShellViewModelTests {
    @Test("Starts in Dive log with default settings and local-only sync")
    func defaults() async {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store)
        await model.load()

        #expect(model.selectedSection == .diveLog)
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.diveLog))
        #expect(model.settings == AppSettings())
        #expect(model.syncStatus == .localOnly)
        #expect(model.errorMessage == nil)
    }

    @Test("Bootstrap preloads dive-log rows into the shell-owned shared model")
    func bootstrapPreloadsDiveLog() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = diveUITestDive(
            name: "Preloaded dive",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 9, 0))
        )
        try await store.saveDive(dive)

        let model = AppShellViewModel(store: store)
        #expect(model.diveLogModel.state.isInitialLoading)
        #expect(model.diveLogModel.state.content == nil)

        await model.bootstrap()

        #expect(model.state.content != nil)
        #expect(model.diveLogModel.state.content != nil)
        #expect(model.diveLogModel.state.content?.rows.map(\.diveID) == [dive.id])

        let shared = model.diveLogModel
        model.select(.gasPlan)
        model.select(.diveLog)
        #expect(model.diveLogModel === shared)
        #expect(model.diveLogModel.state.content?.rows.map(\.diveID) == [dive.id])
    }

    @Test("Loads persisted settings from the store")
    func loadsPersistedSettings() async throws {
        let store = InMemoryGoodDiveStore()
        let persisted = AppSettings(
            displayUnitSystem: .imperial,
            bodyMass: UnitConversion.mass(190, in: .pounds),
            defaultPlanningSCR: SCR(value: Decimal(string: "0.8")!, unitSystem: .imperial),
            teamSize: 3
        )
        try await store.saveSettings(persisted)

        let model = AppShellViewModel(store: store)
        await model.load()

        #expect(model.settings == persisted)
    }

    private func importDepthDive(
        into store: InMemoryGoodDiveStore,
        fingerprint: UInt32
    ) async throws -> DiveUITestImported {
        let start = diveUITestDate(2026, 1, 15, 9, 0)
        let imported = try diveUITestBundle(
            fingerprint: fingerprint,
            start: start,
            samples: [
                diveUITestSample(0, depthMetres: 5, pressure: 200),
                diveUITestSample(600, depthMetres: 20, pressure: 160),
            ]
        )
        _ = try await store.upsertImportedBundle(imported.bundle)
        return imported
    }

    @Test("Bootstrap seeds the shared dive log with persisted imperial display units")
    func bootstrapSeedsImperialDiveLog() async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveSettings(AppSettings(displayUnitSystem: .imperial))
        let imported = try await importDepthDive(into: store, fingerprint: 0x6601)

        let model = AppShellViewModel(store: store)
        await model.bootstrap()

        #expect(model.diveLogModel.displayUnitSystem == .imperial)
        let row = try #require(
            model.diveLogModel.state.content?.rows.first { $0.diveID == imported.diveID }
        )
        #expect(row.maxDepthText == "66 ft")
    }

    @Test("Changing display units reformats shared dive-log rows")
    func changingDisplayUnitsReformatsDiveLog() async throws {
        let store = InMemoryGoodDiveStore()
        let imported = try await importDepthDive(into: store, fingerprint: 0x6602)
        let model = AppShellViewModel(store: store)
        await model.bootstrap()

        func maxDepthText(afterSetting unit: UnitSystem) async throws -> String {
            await model.setDisplayUnitSystem(unit)
            #expect(model.diveLogModel.displayUnitSystem == unit)
            await model.diveLogModel.reload()
            let row = try #require(
                model.diveLogModel.state.content?.rows.first { $0.diveID == imported.diveID }
            )
            return row.maxDepthText
        }

        #expect(try await maxDepthText(afterSetting: .metric) == "20 m")
        #expect(try await maxDepthText(afterSetting: .imperial) == "66 ft")
        #expect(try await maxDepthText(afterSetting: .metric) == "20 m")
    }

    @Test("Selecting a section switches content and clears the pushed path")
    func selectSection() {
        let model = AppShellViewModel(store: InMemoryGoodDiveStore())
        model.select(.gasPlan)
        #expect(model.selectedSection == .gasPlan)
        #expect(model.screen == .section(.gasPlan))
        #expect(model.highlightedSection == .gasPlan)

        model.openDive(id: UUID())
        #expect(model.path.count == 1)
        model.select(.settings)
        #expect(model.selectedSection == .settings)
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.settings))
    }

    @Test("Dive detail is pushed from Dive log and back returns to the log")
    func pushesDiveDetail() {
        let model = AppShellViewModel(store: InMemoryGoodDiveStore())
        let diveID = UUID()

        model.select(.gasPlan)
        model.openDive(id: diveID)

        #expect(model.selectedSection == .diveLog)
        #expect(model.path == [.diveDetail(id: diveID)])
        #expect(model.screen == .diveDetail(id: diveID))
        #expect(model.highlightedSection == .diveLog)

        model.navigateBack()
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.diveLog))

        model.openDive(id: diveID)
        model.returnToDiveLog()
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.diveLog))
    }

    @Test("People management is pushed from Settings and back returns to Settings")
    func pushesPeopleManagement() {
        let model = AppShellViewModel(store: InMemoryGoodDiveStore())
        #expect(model.selectedSection == .diveLog)

        model.openPeople()

        #expect(model.selectedSection == .settings)
        #expect(model.path == [.managePeople])
        #expect(model.screen == .managePeople)
        #expect(model.highlightedSection == .settings)

        model.navigateBack()
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.settings))
    }

    @Test("Operator management is pushed from Settings and back returns to Settings")
    func pushesOperatorManagement() {
        let model = AppShellViewModel(store: InMemoryGoodDiveStore())
        #expect(model.selectedSection == .diveLog)

        model.openOperators()

        #expect(model.selectedSection == .settings)
        #expect(model.path == [.manageOperators])
        #expect(model.screen == .manageOperators)
        #expect(model.highlightedSection == .settings)

        model.navigateBack()
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.settings))
    }

    @Test("Trip management is pushed from Settings and back returns to Settings")
    func pushesTripManagement() {
        let model = AppShellViewModel(store: InMemoryGoodDiveStore())
        #expect(model.selectedSection == .diveLog)

        model.openTrips()

        #expect(model.selectedSection == .settings)
        #expect(model.path == [.manageTrips])
        #expect(model.screen == .manageTrips)
        #expect(model.highlightedSection == .settings)

        model.navigateBack()
        #expect(model.path.isEmpty)
        #expect(model.screen == .section(.settings))
    }

    @Test("Settings edits persist through the store")
    func persistsSettingsEdits() async throws {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store)
        await model.load()

        await model.setDisplayUnitSystem(.imperial)
        #expect(model.settings.displayUnitSystem == .imperial)
        #expect(try await store.settings()?.displayUnitSystem == .imperial)

        let mass = UnitConversion.mass(190, in: .pounds)
        await model.setBodyMass(mass)
        #expect(model.settings.bodyMass == mass)
        #expect(try await store.settings()?.bodyMass == mass)

        let scr = SCR(value: Decimal(string: "0.8")!, unitSystem: .imperial)
        await model.setPlanningSCR(scr)
        #expect(model.settings.defaultPlanningSCR == scr)
        #expect(try await store.settings()?.defaultPlanningSCR == scr)

        await model.setTeamSize(4)
        #expect(model.settings.teamSize == 4)
        #expect(try await store.settings()?.teamSize == 4)

        await model.setTeamSize(0)
        #expect(model.settings.teamSize == 1)

        await model.setBodyMass(nil)
        #expect(model.settings.bodyMass == nil)
        await model.setPlanningSCR(nil)
        #expect(model.settings.defaultPlanningSCR == nil)
    }

    @Test("Settings dive computers list shows metadata and dive counts and supports rename and forget")
    func diveComputerSettingsList() async throws {
        let store = InMemoryGoodDiveStore()
        let namedSerial = DiveComputerSerial("ABC123")
        let unnamedSerial = DiveComputerSerial("ZZ999")
        let seen = diveUITestDate(2026, 4, 2, 14, 30)
        try await store.upsertDiveComputerMetadata(
            serial: namedSerial,
            model: "Peregrine TX",
            firmware: "V105",
            lastSeen: seen
        )
        try await store.setDiveComputerName("My Peregrine TX", for: namedSerial)
        try await store.upsertDiveComputerMetadata(
            serial: unnamedSerial,
            model: "Peregrine TX",
            firmware: "V106",
            lastSeen: seen.addingTimeInterval(1_800)
        )

        let start = diveUITestDate(2026, 4, 2, 9, 0)
        let namedImport1 = try diveUITestBundle(
            fingerprint: 0x5001,
            start: start,
            samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)],
            serial: namedSerial
        )
        _ = try await store.upsertImportedBundle(namedImport1.bundle)
        let namedImport2 = try diveUITestBundle(
            fingerprint: 0x5002,
            start: start.addingTimeInterval(600),
            samples: [diveUITestSample(0, depthMetres: 12, pressure: 200)],
            serial: namedSerial
        )
        _ = try await store.upsertImportedBundle(namedImport2.bundle)
        let unnamedImport = try diveUITestBundle(
            fingerprint: 0x5003,
            start: start.addingTimeInterval(1_200),
            samples: [diveUITestSample(0, depthMetres: 8, pressure: 200)],
            serial: unnamedSerial
        )
        _ = try await store.upsertImportedBundle(unnamedImport.bundle)
        let manual = diveUITestDive(
            name: "Manual dive",
            startDateTime: LocalDateTime(storedWallClock: start.addingTimeInterval(1_800))
        )
        try await store.saveDive(manual)

        let shell = AppShellViewModel(
            store: store,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await shell.bootstrap()
        await shell.loadDiveComputers()

        #expect(shell.diveComputers.map(\.serial) == [namedSerial, unnamedSerial])
        let namedRow = try #require(shell.diveComputers.first { $0.serial == namedSerial })
        #expect(namedRow.displayName == "My Peregrine TX")
        #expect(namedRow.name == "My Peregrine TX")
        #expect(namedRow.model == "Peregrine TX")
        #expect(namedRow.firmware == "V105")
        #expect(namedRow.lastSeen == seen)
        #expect(namedRow.lastSeenText == "2026-04-02 14:30")
        #expect(namedRow.diveCount == 2)
        #expect(namedRow.diveCountText == "2 dives")
        #expect(namedRow.canForgetName == true)

        let unnamedRow = try #require(shell.diveComputers.first { $0.serial == unnamedSerial })
        #expect(unnamedRow.displayName == "Serial ZZ999")
        #expect(unnamedRow.name == nil)
        #expect(unnamedRow.diveCount == 1)
        #expect(unnamedRow.diveCountText == "1 dive")
        #expect(unnamedRow.canForgetName == false)

        // Renaming updates the list and every dive of that serial in the log.
        await shell.renameDiveComputer(namedSerial, to: "  Renamed computer  ")
        let renamedRow = try #require(shell.diveComputers.first { $0.serial == namedSerial })
        #expect(renamedRow.displayName == "Renamed computer")
        #expect(renamedRow.name == "Renamed computer")
        #expect(try await store.diveComputer(serial: namedSerial)?.name == "Renamed computer")
        for diveID in [namedImport1.diveID, namedImport2.diveID] {
            let row = try #require(
                shell.diveLogModel.state.content?.rows.first { $0.diveID == diveID }
            )
            #expect(row.computerName == "Renamed computer")
        }
        #expect(try await store.dives().count == 4)

        // Forgetting the name restores the Serial fallback and leaves metadata
        // and dives untouched.
        await shell.forgetDiveComputerName(namedSerial)
        let forgottenRow = try #require(shell.diveComputers.first { $0.serial == namedSerial })
        #expect(forgottenRow.displayName == "Serial ABC123")
        #expect(forgottenRow.name == nil)
        #expect(forgottenRow.model == "Peregrine TX")
        #expect(forgottenRow.firmware == "V105")
        #expect(forgottenRow.diveCount == 2)
        let logRow = try #require(
            shell.diveLogModel.state.content?.rows.first { $0.diveID == namedImport1.diveID }
        )
        #expect(logRow.computerName == "Serial ABC123")
        #expect(try await store.diveComputer(serial: namedSerial)?.model == "Peregrine TX")
        #expect(try await store.dives().count == 4)
        #expect(try await store.dive(id: manual.id) != nil)
    }

    @Test("Sync computer clock on import defaults off and persists when toggled")
    func syncComputerClockOnImportPersists() async throws {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store)
        await model.load()
        #expect(model.settings.syncComputerClockOnImport == false)

        await model.setSyncComputerClockOnImport(true)
        #expect(model.settings.syncComputerClockOnImport == true)
        #expect(try await store.settings()?.syncComputerClockOnImport == true)

        await model.setSyncComputerClockOnImport(false)
        #expect(try await store.settings()?.syncComputerClockOnImport == false)
    }

    @Test("Default cylinder edits persist and mark an explicit choice")
    func defaultCylinderEditsPersist() async throws {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store)
        await model.load()
        #expect(model.settings.defaultCylinder == .fallback)
        #expect(model.settings.hasExplicitDefaultCylinder == false)

        let cylinder = DefaultCylinder(preset: .hp100, count: .doubles)
        await model.setDefaultCylinder(cylinder)

        #expect(model.settings.defaultCylinder == cylinder)
        #expect(model.settings.hasExplicitDefaultCylinder == true)
        #expect(try await store.settings()?.defaultCylinder == cylinder)
        #expect(try await store.settings()?.hasExplicitDefaultCylinder == true)

        // Choosing the 12 L single fallback is still an explicit choice.
        await model.setDefaultCylinder(.fallback)
        #expect(model.settings.defaultCylinder == .fallback)
        #expect(model.settings.hasExplicitDefaultCylinder == true)

        // Clearing returns to the legacy/unset unit-default behaviour.
        await model.clearExplicitDefaultCylinder()
        #expect(model.settings.defaultCylinder == .fallback)
        #expect(model.settings.hasExplicitDefaultCylinder == false)
        #expect(try await store.settings()?.hasExplicitDefaultCylinder == false)
    }

    @Test("Changing display units never rewrites stored body mass (ADR-0009)")
    func unitChangeDoesNotRewriteBodyMass() async throws {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store)
        await model.load()

        await model.setBodyMass(UnitConversion.mass(190, in: .pounds))
        let stored = try #require(try await store.settings()?.bodyMass)

        await model.setDisplayUnitSystem(.metric)
        let after = try #require(try await store.settings()?.bodyMass)

        #expect(after == stored)
        #expect(after == Mass(grams: 86_183))
    }

    @Test("Sync status updates and remains informational only (offline-first)")
    func syncStatusIsInformational() async {
        let store = InMemoryGoodDiveStore()
        let model = AppShellViewModel(store: store, syncStatus: .unavailable(reason: "Signed out of iCloud"))
        await model.load()

        #expect(model.selectedSection == .diveLog)
        model.select(.gasPlan)
        #expect(model.selectedSection == .gasPlan)
        await model.setTeamSize(3)
        #expect(model.settings.teamSize == 3)

        let syncedAt = Date(timeIntervalSince1970: 1_000)
        model.updateSyncStatus(.synced(lastSynced: syncedAt))
        #expect(model.syncStatus == .synced(lastSynced: syncedAt))
    }

    @Test("Sync status exposes subtle chip labels for every state")
    func syncStatusPresentation() {
        let date = Date(timeIntervalSince1970: 1_000)
        #expect(SyncStatus.localOnly.chipLabel == "Local only")
        #expect(SyncStatus.syncing(lastSynced: nil).chipLabel == "Syncing…")
        #expect(SyncStatus.synced(lastSynced: date).chipLabel == "Synced")
        #expect(SyncStatus.unavailable(reason: "Signed out").chipLabel == "Sync unavailable")
        #expect(SyncStatus.synced(lastSynced: date).lastSynced == date)
        #expect(SyncStatus.localOnly.lastSynced == nil)
        #expect(SyncStatus.unavailable(reason: "Signed out").settingsDetail.contains("Signed out"))
        #expect(SyncStatus.synced(lastSynced: date).settingsDetail == "On")
        #expect(SyncStatus.localOnly.settingsDetail == "Off · on this device only")
    }

    @Test("Launch load reconciles duplicate same-identity dives deterministically")
    func launchReconcile() async throws {
        let store = InMemoryGoodDiveStore()
        let sourceID = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
        let olderID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let newerID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let labelA = UUID(uuidString: "00000000-0000-0000-0000-0000000000b1")!
        let labelB = UUID(uuidString: "00000000-0000-0000-0000-0000000000b2")!
        let older = Dive(
            id: olderID,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceID],
            createdAt: Date(timeIntervalSince1970: 100),
            labelIDs: [labelA]
        )
        let newer = Dive(
            id: newerID,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceID],
            createdAt: Date(timeIntervalSince1970: 200),
            labelIDs: [labelB]
        )
        try await store.saveDive(older)
        try await store.saveDive(newer)
        #expect(try await store.dives().count == 2)

        let model = AppShellViewModel(store: store)
        await model.load()

        let remaining = try await store.dives()
        #expect(remaining.count == 1)
        #expect(remaining.first?.id == olderID)
        #expect(remaining.first?.labelIDs == [labelA, labelB].sorted { $0.uuidString < $1.uuidString })
        #expect(try await store.alias(sourceIdentity: newerID)?.resolvedDiveIDs == [olderID])
        #expect(try await store.tombstone(absorbedDiveID: newerID)?.mergedIntoDiveID == olderID)
    }

    @Test("Export archive action uses the injected service")
    func exportArchiveSucceeds() async {
        let exporter = FakeArchiveExporter(result: .success(URL(fileURLWithPath: "/tmp/archive.zip")))
        let model = AppShellViewModel(store: InMemoryGoodDiveStore(), exportService: exporter)
        await model.exportArchive()

        #expect(await exporter.callCount == 1)
        #expect(model.lastExportedArchiveURL == URL(fileURLWithPath: "/tmp/archive.zip"))
        #expect(model.exportMessage != nil)
        #expect(model.isExporting == false)
    }

    @Test("Export archive failure surfaces a message without blocking the shell")
    func exportArchiveFailure() async {
        let exporter = FakeArchiveExporter(result: .failure(ExportArchiveError.unavailable))
        let model = AppShellViewModel(store: InMemoryGoodDiveStore(), exportService: exporter)
        await model.exportArchive()

        #expect(model.lastExportedArchiveURL == nil)
        #expect(model.exportMessage != nil)
        #expect(model.isExporting == false)
        #expect(model.screen == .section(.diveLog))
    }

    @Test("Restore archive action merges, gates replace deletions behind confirmation and reports errors")
    @MainActor
    func restoreArchiveFlows() async throws {
        let archiveStore = InMemoryGoodDiveStore()
        let archivedDive = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c1")!,
            identityKind: .manual,
            createdAt: Date(timeIntervalSince1970: 1_000),
            name: "Archived dive"
        )
        try await archiveStore.saveDive(archivedDive)
        let archiveData = try await ArchiveExporter().export(
            from: archiveStore,
            exportedAt: Date(timeIntervalSince1970: 2_000),
            appVersion: "1.0.0"
        )

        let targetStore = InMemoryGoodDiveStore()
        let existingDive = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000c2")!,
            identityKind: .manual,
            createdAt: Date(timeIntervalSince1970: 1_500),
            name: "Existing dive"
        )
        try await targetStore.saveDive(existingDive)
        let model = AppShellViewModel(
            store: targetStore,
            restoreService: StoreArchiveRestoreService(
                store: targetStore,
                now: { Date(timeIntervalSince1970: 3_000) }
            )
        )
        await model.load()

        await model.restoreArchiveData(archiveData)
        #expect(model.pendingRestoreConfirmation == nil)
        #expect(model.restoreMessage?.contains("Restored archive") == true)
        #expect(Set(try await targetStore.allDives().map(\.id)) == [archivedDive.id, existingDive.id])

        // Replace without confirmation reports the deletion plan and changes nothing.
        await model.restoreArchiveData(archiveData, mode: .replace)
        #expect(model.pendingRestoreConfirmation?.deletionPlan.diveIDs == [existingDive.id])
        #expect(try await targetStore.dive(id: existingDive.id) != nil)

        model.cancelPendingRestore()
        #expect(model.pendingRestoreConfirmation == nil)
        #expect(try await targetStore.dive(id: existingDive.id) != nil)

        await model.restoreArchiveData(archiveData, mode: .replace)
        await model.confirmPendingRestore()
        #expect(model.pendingRestoreConfirmation == nil)
        #expect(try await targetStore.dive(id: existingDive.id) == nil)
        #expect(try await targetStore.dive(id: archivedDive.id) == archivedDive)

        await model.restoreArchiveData(Data("not an archive".utf8))
        #expect(model.restoreMessage?.contains("Restore failed") == true)
    }
}

private actor FakeArchiveExporter: ExportArchiveService {
    let result: Result<URL, any Error>
    private(set) var callCount = 0

    init(result: Result<URL, any Error>) {
        self.result = result
    }

    func exportArchive() async throws -> URL {
        callCount += 1
        return try result.get()
    }
}
