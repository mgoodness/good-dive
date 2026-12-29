#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Settings screen headless render")
    @MainActor
    struct SettingsScreenRenderTests {
        private func loadedShell(
            settings: AppSettings = AppSettings(),
            syncStatus: SyncStatus = .localOnly,
            configure: (InMemoryGoodDiveStore) async throws -> Void = { _ in }
        ) async throws -> (AppShellViewModel, InMemoryGoodDiveStore) {
            let store = InMemoryGoodDiveStore()
            try await store.saveSettings(settings)
            try await configure(store)
            let shell = AppShellViewModel(store: store, syncStatus: syncStatus)
            await shell.load()
            await shell.loadDiveComputers()
            return (shell, store)
        }

        private func renderedContent(
            shell: AppShellViewModel,
            store: InMemoryGoodDiveStore,
            size: CGSize = CGSize(width: 900, height: 2600)
        ) -> String {
            let content = VStack(alignment: .leading, spacing: 0) {
                SettingsFormContent(
                    settings: shell.settings,
                    bodyMassText: .constant(""),
                    restoreMode: .constant(.merge),
                    onRename: { _ in },
                    onPresentRestoreImporter: {}
                )
            }
            .environment(shell)
            .environment(\.goodDiveStore, store)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            return renderedPDFText(content, size: size)
        }

        @Test("Loaded Settings sections render every row label, hint and caption")
        func rendersAllSections() async throws {
            let (shell, store) = try await loadedShell(
                settings: AppSettings(
                    displayUnitSystem: .metric,
                    bodyMass: Mass(grams: 82_000)
                ),
                syncStatus: .synced(lastSynced: diveUITestDate(2026, 8, 12, 9, 14))
            )
            let text = renderedContent(shell: shell, store: store)

            for section in [
                "Units & profile", "Import", "People", "Operators", "Trips", "Dive computers", "iCloud sync",
                "Archive",
            ] {
                #expect(text.contains(section), "missing section title: \(section)")
            }
            for label in [
                "Display units",
                "Team size",
                "Default cylinder",
                "Sync clock on import",
                "Manage people",
                "Manage operators",
                "Manage trips",
                "iCloud sync",
                "Last synced",
                "Account",
                "Restore mode",
                "Export archive…",
                "Restore archive…",
            ] {
                #expect(text.contains(label), "missing label: \(label)")
            }
            for hint in [
                "Divers on the team, including you",
                "Sets the computer's clock to this device's local time at the start of each import.",
                "Create, rename and delete reusable people without editing a dive.",
                "Create, edit and delete dive shops, resorts and liveaboards.",
                "Create, edit and delete the trips that group your dives.",
                "Versioned zip: JSON + raw PNF",
            ] {
                #expect(text.contains(hint), "missing hint or caption: \(hint)")
            }
            for oldCopy in [
                "Diver body mass (optional)",
                "Body mass",
                "Optional",
                "Default planning SCR",
                "Team size default",
                "Sync & backup",
                "Sync computer clock on import",
                "Versioned zip (JSON + raw PNF)",
                "Planning SCR",
                "Forget name",
            ] {
                #expect(!text.contains(oldCopy), "stale copy still rendered: \(oldCopy)")
            }
        }

        @Test("Imperial Settings hides the Body mass field too")
        func rendersImperialUnits() async throws {
            let (shell, store) = try await loadedShell(
                settings: AppSettings(displayUnitSystem: .imperial)
            )
            let text = renderedContent(shell: shell, store: store)

            #expect(!text.contains("Planning SCR"))
            #expect(!text.contains("Body mass"))
            #expect(!text.contains("Optional"))
            #expect(text.contains("Team size"))
        }

        @Test("Dive computer rows render name or Unnamed, named serial, and two detail lines")
        func rendersDiveComputerRows() async throws {
            let namedSerial = DiveComputerSerial("12345678")
            let unnamedSerial = DiveComputerSerial("87654321")
            let imported = try diveUITestBundle(
                fingerprint: 0x6804,
                start: diveUITestReference,
                samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)],
                serial: namedSerial
            )
            let (shell, store) = try await loadedShell { store in
                _ = try await store.upsertImportedBundle(imported.bundle)
                try await store.upsertDiveComputerMetadata(
                    serial: namedSerial,
                    model: "Peregrine TX",
                    firmware: "105",
                    lastSeen: diveUITestReference
                )
                try await store.setDiveComputerName("Perry", for: namedSerial)
                try await store.upsertDiveComputerMetadata(
                    serial: unnamedSerial,
                    model: "Peregrine TX",
                    firmware: "103",
                    lastSeen: diveUITestReference
                )
            }
            let text = renderedContent(shell: shell, store: store)

            #expect(text.contains("Perry"))
            #expect(text.contains("Serial 12345678"))
            #expect(text.contains("Unnamed"))
            #expect(!text.contains("Serial 87654321"))
            #expect(text.contains("Model Peregrine TX · Firmware 105"))
            #expect(text.contains("Model Peregrine TX · Firmware 103"))
            #expect(text.contains("· 1 dive"))
            #expect(text.contains("· 0 dives"))
            #expect(text.contains("Rename"))
            #expect(text.contains("Forget"))
            #expect(!text.contains("Forget name"))
        }

        @Test("Reload and save errors render as banners above the form sections")
        func rendersErrorsAtTop() async throws {
            let inner = InMemoryGoodDiveStore()
            try await inner.saveSettings(AppSettings())
            let failureSwitch = StoreReadFailureSwitch()
            let store = FailingGasSupplyStore(
                inner: inner,
                failing: .save,
                readFailureSwitch: failureSwitch
            )
            let shell = AppShellViewModel(store: store)
            await shell.load()
            await failureSwitch.setFailing(true)
            await shell.load()
            shell.errorMessage = "Could not save settings: Storage unavailable"
            let text = renderedContent(
                shell: shell,
                store: inner,
                size: CGSize(width: 900, height: 2600)
            )

            let reloadMessage = "Could not load settings: Storage unavailable"
            let saveMessage = "Could not save settings: Storage unavailable"
            #expect(text.contains(reloadMessage))
            #expect(text.contains(saveMessage))
            let firstSection = try #require(text.range(of: "Units & profile"))
            let reloadRange = try #require(text.range(of: reloadMessage))
            let saveRange = try #require(text.range(of: saveMessage))
            #expect(reloadRange.lowerBound < firstSection.lowerBound)
            #expect(saveRange.lowerBound < firstSection.lowerBound)
        }

        @Test("Settings content renders at iPhone, iPad mini and macOS widths")
        func rendersAtAllWidths() async throws {
            for width in [392.0, 744.0, 1180.0] {
                let (shell, store) = try await loadedShell()
                let size = CGSize(width: width, height: 2600)
                let text = renderedContent(shell: shell, store: store, size: size)
                for label in [
                    "Display units",
                    "Team size",
                    "Default cylinder",
                    "Sync clock on import",
                    "Restore mode",
                ] {
                    #expect(text.contains(label), "missing label at width \(width): \(label)")
                }
                #expect(text.contains("Divers on the team, including you"))
                #expect(!text.contains("Body mass"))

                let hosting = NSHostingView(
                    rootView: SettingsScreen()
                        .environment(shell)
                        .environment(\.goodDiveStore, store)
                )
                hosting.frame = NSRect(origin: .zero, size: size)
                hosting.layoutSubtreeIfNeeded()
                #expect(hosting.fittingSize.width > 0)
                #expect(hosting.fittingSize.height > 0)
            }
        }
    }
#endif
