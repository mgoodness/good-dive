import Foundation
import GoodDiveDomain
import Observation

/// `@MainActor` view model for the Variant A app shell.
///
/// The shell owns:
/// - section selection and the pushed route stack (`AppSection` / `AppRoute`),
/// - the `GoodDiveStore` seam (never SwiftData model classes, ADR-0008),
/// - persisted `AppSettings` edits,
/// - the non-blocking sync-status chip state and the Settings export action.
///
/// Feature screens (#40–#43) read the store and this model from the SwiftUI
/// environment and call `openDive(id:)` / `returnToDiveLog()` for navigation.
@MainActor
@Observable
public final class AppShellViewModel {
    @ObservationIgnored public let store: any GoodDiveStore
    @ObservationIgnored public let exportService: any ExportArchiveService
    @ObservationIgnored public let restoreService: any ArchiveRestoreService
    @ObservationIgnored let editingService: DiveEditingService
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let locale: Locale
    /// Shared dive-log view model so the log keeps its loaded rows across
    /// section switches and opens with dives already listed.
    @ObservationIgnored let diveLogModel: DiveLogViewModel

    /// Currently selected sidebar/tab section.
    public var selectedSection: AppSection
    /// Pushed routes inside the content navigation stack.
    public var path: [AppRoute]
    private var loadState = LoadStateStore<AppSettings>()
    /// Loaded shell settings presentation; `.initialLoading` until the
    /// initial settings load completes. A reload keeps the loaded settings
    /// visible while refreshing and never re-enters `.initialLoading`.
    var state: LoadState<AppSettings> { loadState.state }
    /// Error from a settings reload after `.loaded`; loaded settings stay visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    /// Persisted preferences, loaded on launch and saved on every edit.
    public var settings: AppSettings { state.content ?? AppSettings() }
    /// Registry rows shown in the Settings "Dive computers" list.
    public private(set) var diveComputers: [DiveComputerSettingsRow] = []
    /// Last failure loading or updating the dive computer registry, if any.
    public private(set) var diveComputersErrorMessage: String?
    /// Informational sync state; never blocks local-first behaviour.
    public var syncStatus: SyncStatus
    /// Last settings persistence/load error, if any.
    public var errorMessage: String?
    /// Result message from the last export attempt, if any.
    public var exportMessage: String?
    /// URL of the most recently exported archive.
    public var lastExportedArchiveURL: URL?
    /// True while an archive export is in progress.
    public var isExporting: Bool = false
    /// Result message from the last restore attempt, if any.
    public var restoreMessage: String?
    /// True while an archive restore is in progress.
    public var isRestoring: Bool = false
    /// Pending replace-mode deletion confirmation, if required.
    public var pendingRestoreConfirmation: ArchiveRestoreConfirmation?
    @ObservationIgnored private var pendingRestoreData: Data?
    @ObservationIgnored private var pendingRestoreMode: ArchiveRestoreMode = .merge

    public init(
        store: any GoodDiveStore = InMemoryGoodDiveStore(),
        initialSection: AppSection = .diveLog,
        syncStatus: SyncStatus = .localOnly,
        exportService: any ExportArchiveService = UnavailableExportArchiveService(),
        restoreService: any ArchiveRestoreService = UnavailableArchiveRestoreService(),
        editingService: DiveEditingService? = nil,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) {
        let resolvedEditingService = editingService ?? DiveEditingService(store: store)
        self.store = store
        self.editingService = resolvedEditingService
        self.calendar = calendar
        self.locale = locale
        self.diveLogModel = DiveLogViewModel(
            store: store,
            editingService: resolvedEditingService,
            calendar: calendar,
            locale: locale
        )
        self.selectedSection = initialSection
        self.path = []
        self.syncStatus = syncStatus
        self.exportService = exportService
        self.restoreService = restoreService
    }

    /// The screen currently visible in the content column.
    public var screen: AppScreen {
        path.last?.screen ?? .section(selectedSection)
    }

    /// Section highlighted in the sidebar/tab bar (dive detail highlights Dive log).
    public var highlightedSection: AppSection {
        screen.highlightedSection
    }

    /// Reconciles duplicate same-identity rows on launch, then loads persisted
    /// settings. Failures keep the defaults so the offline app stays usable.
    public func load() async {
        await loadSettings()
    }

    /// Loads the shell and the initial dive-log rows before the shell chrome is
    /// shown, so the Dive log opens with its dives already listed.
    func bootstrap() async {
        await loadSettings()
        await diveLogModel.reload()
    }

    private func loadSettings() async {
        loadState.beginLoad()
        var reconcileError: String?
        if let reconciler = store as? any ReconcileRunning {
            do {
                try await reconciler.runReconcile(now: Date())
            } catch {
                reconcileError = "Could not reconcile dives: \(error.localizedDescription)"
            }
        }
        do {
            let stored = try await store.settings() ?? AppSettings()
            applySettings(stored)
            errorMessage = reconcileError
        } catch {
            loadState.fail("Could not load settings: \(error.localizedDescription)")
        }
    }

    /// Publishes loaded settings and keeps the shared dive-log model's display
    /// units in sync, so its first appearance formats with the current
    /// preference without waiting for a change event (ADR-0009).
    private func applySettings(_ settings: AppSettings) {
        loadState.succeed(settings)
        diveLogModel.displayUnitSystem = settings.displayUnitSystem
    }

    // MARK: Navigation

    /// Switches to a top-level section and clears any pushed route.
    public func select(_ section: AppSection) {
        selectedSection = section
        path = []
    }

    /// Pushes dive detail from the dive log (SPEC §6.2).
    public func openDive(id: UUID) {
        if selectedSection != .diveLog {
            selectedSection = .diveLog
            path = []
        }
        let route = AppRoute.diveDetail(id: id)
        if path.last != route {
            path.append(route)
        }
    }

    /// Pops the top route, if any.
    public func navigateBack() {
        if !path.isEmpty {
            path.removeLast()
        }
    }

    /// Returns to the Dive log root (the "‹ Dive log" back control).
    public func returnToDiveLog() {
        selectedSection = .diveLog
        path = []
    }

    // MARK: Settings

    public func setDisplayUnitSystem(_ unitSystem: UnitSystem) async {
        await mutateSettings { current in
            var updated = current
            updated.displayUnitSystem = unitSystem
            return updated
        }
    }

    /// Saves a body mass as canonical grams; changing display units never
    /// rewrites it (ADR-0009).
    public func setBodyMass(_ mass: Mass?) async {
        await mutateSettings { current in
            var updated = current
            updated.bodyMass = mass
            return updated
        }
    }

    public func setPlanningSCR(_ scr: SCR?) async {
        await mutateSettings { current in
            var updated = current
            updated.defaultPlanningSCR = scr
            return updated
        }
    }

    public func setTeamSize(_ teamSize: Int) async {
        let clamped = max(1, teamSize)
        await mutateSettings { current in
            var updated = current
            updated.teamSize = clamped
            return updated
        }
    }

    /// Marks the default Cylinder as explicitly chosen, even when the user
    /// picks 12 L single, so the Gas plan honours it from then on.
    public func setDefaultCylinder(_ defaultCylinder: DefaultCylinder) async {
        await mutateSettings { current in
            var updated = current
            updated.defaultCylinder = defaultCylinder
            updated.hasExplicitDefaultCylinder = true
            return updated
        }
    }

    /// Returns the default Cylinder to the legacy/unset unit-default behaviour.
    public func clearExplicitDefaultCylinder() async {
        await mutateSettings { current in
            var updated = current
            updated.defaultCylinder = .fallback
            updated.hasExplicitDefaultCylinder = false
            return updated
        }
    }


    /// Turns the automatic **Clock sync** at the start of each import on or off.
    public func setSyncComputerClockOnImport(_ enabled: Bool) async {
        await mutateSettings { current in
            var updated = current
            updated.syncComputerClockOnImport = enabled
            return updated
        }
    }

    // MARK: Dive computers (ADR-0016)

    /// Loads every registry record with its connect metadata, last-seen date
    /// and visible dive count, sorted by display label.
    public func loadDiveComputers() async {
        do {
            let computers = try await store.allDiveComputers()
            let sourceRecords = try await store.allSourceRecords()
            let visibleDives = try await store.dives()
            var recordSerials: [UUID: DiveComputerSerial] = [:]
            for record in sourceRecords {
                recordSerials[record.id] = record.computerSerial
            }
            var counts: [DiveComputerSerial: Int] = [:]
            for dive in visibleDives {
                for serial in dive.computerSerials(sourceRecordSerials: recordSerials) {
                    counts[serial, default: 0] += 1
                }
            }
            let rows = computers.map { computer in
                let normalized = DiveComputer.normalizedName(computer.name)
                return DiveComputerSettingsRow(
                    id: computer.id,
                    serial: computer.serial,
                    name: normalized,
                    displayName: DiveComputer.displayName(
                        serial: computer.serial,
                        name: normalized
                    ),
                    model: Self.nonBlank(computer.model),
                    firmware: Self.nonBlank(computer.firmware),
                    lastSeen: computer.lastSeen,
                    lastSeenText: computer.lastSeen.map {
                        DiveDisplayFormat.dateTime($0, calendar: calendar, locale: locale)
                    },
                    diveCount: counts[computer.serial] ?? 0
                )
            }.sorted { lhs, rhs in
                let comparison = lhs.displayName.localizedCaseInsensitiveCompare(
                    rhs.displayName
                )
                if comparison == .orderedSame {
                    return lhs.serial.rawValue < rhs.serial.rawValue
                }
                return comparison == .orderedAscending
            }
            diveComputers = rows
            diveComputersErrorMessage = nil
        } catch {
            diveComputersErrorMessage =
                "Could not load dive computers: \(error.localizedDescription)"
        }
    }

    /// Sets or clears a computer's user-chosen name; clearing restores the
    /// "Serial …" label while leaving its metadata and dives untouched.
    public func renameDiveComputer(
        _ serial: DiveComputerSerial,
        to name: String?
    ) async {
        await writeComputerName(DiveComputer.normalizedName(name), for: serial, action: "rename")
    }

    /// Clears a computer's user-chosen name only (ADR-0016).
    public func forgetDiveComputerName(_ serial: DiveComputerSerial) async {
        await writeComputerName(nil, for: serial, action: "forget")
    }

    private func writeComputerName(
        _ name: String?,
        for serial: DiveComputerSerial,
        action: String
    ) async {
        do {
            try await store.setDiveComputerName(name, for: serial)
            diveComputersErrorMessage = nil
            await loadDiveComputers()
            await diveLogModel.reload()
        } catch {
            diveComputersErrorMessage =
                "Could not \(action) dive computer name: \(error.localizedDescription)"
        }
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }

    private func mutateSettings(_ transform: (AppSettings) -> AppSettings) async {
        let updated = transform(settings)
        do {
            try await store.saveSettings(updated)
            applySettings(updated)
            errorMessage = nil
        } catch {
            errorMessage = "Could not save settings: \(error.localizedDescription)"
        }
    }

    // MARK: Presentation helpers

    /// Body mass formatted for the current display unit preference. Changing
    /// units converts only this displayed copy; the stored canonical value stays intact.
    public var bodyMassDisplayText: String {
        guard let mass = settings.bodyMass else { return "" }
        let unit = settings.displayUnitSystem.massUnit
        let displayed = UnitConversion.displayMass(
            mass,
            in: unit,
            roundingIncrement: Decimal(sign: .plus, exponent: -1, significand: 1)
        )
        return Self.format(displayed)
    }

    /// Planning SCR formatted as stored (blank means the GUE default applies).
    public var planningSCRDisplayText: String {
        guard let scr = settings.defaultPlanningSCR else { return "" }
        return Self.format(scr.value)
    }

    /// Unit system the Planning SCR field is currently expressed in.
    public var planningSCRUnitSystem: UnitSystem {
        settings.defaultPlanningSCR?.unitSystem ?? settings.displayUnitSystem
    }

    /// Unit symbol shown beside the Planning SCR field.
    public var planningSCRUnitSymbol: String {
        planningSCRUnitSystem.scrUnitSymbol
    }

    /// Unit symbol shown beside the body-mass field.
    public var bodyMassUnitSymbol: String {
        settings.displayUnitSystem.massUnit.symbol
    }

    private static func format(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue
    }

    // MARK: Sync and archive

    public func updateSyncStatus(_ status: SyncStatus) {
        syncStatus = status
    }

    /// Restores an archive file into the store; replace mode returns a
    /// confirmation request without deleting anything until confirmed.
    public func restoreArchive(from url: URL, mode: ArchiveRestoreMode = .merge) async {
        do {
            let data = try Data(contentsOf: url)
            await restoreArchiveData(data, mode: mode)
        } catch {
            restoreMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    /// Restores archive bytes; exposed for file-picker and tests.
    public func restoreArchiveData(_ data: Data, mode: ArchiveRestoreMode = .merge) async {
        guard !isRestoring else { return }
        isRestoring = true
        defer { isRestoring = false }
        pendingRestoreData = data
        pendingRestoreMode = mode
        do {
            let outcome = try await restoreService.restore(
                archiveData: data,
                mode: mode,
                confirmDeletions: false
            )
            await handleRestoreOutcome(outcome)
        } catch {
            pendingRestoreConfirmation = nil
            restoreMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    /// Performs the pending replace-mode restore after explicit confirmation.
    public func confirmPendingRestore() async {
        guard let data = pendingRestoreData,
              pendingRestoreConfirmation != nil,
              !isRestoring
        else { return }
        isRestoring = true
        defer { isRestoring = false }
        do {
            let outcome = try await restoreService.restore(
                archiveData: data,
                mode: pendingRestoreMode,
                confirmDeletions: true
            )
            await handleRestoreOutcome(outcome)
        } catch {
            pendingRestoreConfirmation = nil
            restoreMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    public func cancelPendingRestore() {
        pendingRestoreConfirmation = nil
        restoreMessage = "Restore cancelled — no data was changed."
    }

    private func handleRestoreOutcome(_ outcome: ArchiveRestoreOutcome) async {
        switch outcome {
        case .restored(let report):
            pendingRestoreConfirmation = nil
            restoreMessage =
                "Restored archive from \(report.appVersion) (schema \(report.schemaVersion))"
            if let stored = try? await store.settings() {
                applySettings(stored)
            }
        case .requiresConfirmation(let confirmation):
            pendingRestoreConfirmation = confirmation
            restoreMessage =
                "Restore needs confirmation to delete \(confirmation.deletionPlan.totalCount) existing records."
        }
    }

    /// Runs the injected export archive action and records its outcome.
    public func exportArchive() async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        do {
            let url = try await exportService.exportArchive()
            lastExportedArchiveURL = url
            exportMessage = "Exported archive to \(url.lastPathComponent)"
        } catch {
            lastExportedArchiveURL = nil
            exportMessage = "Export failed: \(error.localizedDescription)"
        }
    }
}
