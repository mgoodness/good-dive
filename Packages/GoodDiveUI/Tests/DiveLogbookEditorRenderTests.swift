#if os(macOS)
    import AppKit
    import SwiftUI
    import Testing
    import GoodDiveDomain
    @testable import GoodDiveUI

    @Suite("Dive logbook editor headless render")
    @MainActor
    struct DiveLogbookEditorRenderTests {
        @Test("Logbook editor uses wide macOS dialog proportions capped to the window")
        func rendersLogbookEditor() async throws {
            let store = InMemoryGoodDiveStore()
            let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
            let teammate = Person(createdAt: diveUITestReference, name: "Alex")
            let label = Label(createdAt: diveUITestReference, name: "Training")
            try await store.saveDiveSite(site)
            try await store.savePerson(teammate)
            try await store.saveLabel(label)
            var dive = diveUITestDive(
                name: "Deep wall",
                diveNumber: 4,
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference),
                notes: "Great visibility",
                entry: .boat
            )
            dive.diveSiteID = site.id
            dive.teammateIDs = [teammate.id]
            dive.labelIDs = [label.id]
            try await store.saveDive(dive)

            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: dive.id,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()

            let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            hosting.layoutSubtreeIfNeeded()
            let size = hosting.fittingSize

            #expect(size.width >= 520)
            #expect(size.height > 0)
            #expect(size.height <= 720)
        }

        private func renderEditor(
            dive: Dive,
            units: UnitSystem = .metric
        ) async throws -> (NSHostingView<DiveLogbookEditorView>, DiveDetailViewModel) {
            let store = InMemoryGoodDiveStore()
            try await store.saveDive(dive)
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: dive.id,
                displayUnitSystem: units,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()
            let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            hosting.layoutSubtreeIfNeeded()
            return (hosting, model)
        }

        @Test("Weight carried section renders for empty, valid and imperial dives within the dialog bounds")
        func rendersWeightCarriedSection() async throws {
            let empty = diveUITestDive(
                name: "Empty", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
            var valid = empty
            valid.weightCarried = WeightCarried(
                total: Mass(grams: 8_500),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: 4_000), backplate: Mass(grams: 2_500),
                    trimPockets: Mass(grams: 2_000)
                ),
                note: "Steel plate"
            )
            valid.waterType = .brackish
            for (dive, units) in [(empty, UnitSystem.metric), (valid, .metric), (valid, .imperial)] {
                let (hosting, _) = try await renderEditor(dive: dive, units: units)
                #expect(hosting.fittingSize.width >= 520)
                #expect(hosting.fittingSize.height > 0)
                #expect(hosting.fittingSize.height <= 720)
            }
        }

        @Test("Air temperature renders in the Display unit with no unit picker, metric and imperial")
        func rendersAirTemperatureInDisplayUnit() async throws {
            var dive = diveUITestDive(name: "Warm", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
            dive.conditions.airTemperature = Temperature(centidegreesCelsius: 2_500)
            for (units, text) in [(UnitSystem.metric, "25"), (.imperial, "77")] {
                let (hosting, model) = try await renderEditor(dive: dive, units: units)
                #expect(model.logbookDraft.airTemperature == text)
                #expect(hosting.fittingSize.width >= 520)
                #expect(hosting.fittingSize.height <= 720)
            }
        }

        @Test("An invalid Weight carried draft disables Save through the form model")
        func invalidWeightCarriedBlocksSave() async throws {
            var draft = DiveLogbookDraft()
            draft.weightCarried.total = "8"
            draft.weightCarried.bucketTexts[.ditchable] = "1"
            let form = DiveLogbookEditorFormModel(draft: draft)
            #expect(!form.isValid)
            #expect(form.weightCarriedDistributionValidationMessage != nil)
        }

        @Test("Dive detail logbook card renders Weight carried and an overridden Water type")
        func rendersDetailWeightCarriedRows() async throws {
            let store = InMemoryGoodDiveStore()
            let imported = try diveUITestBundle(
                fingerprint: 0x6804,
                start: diveUITestReference,
                samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
            )
            var bundle = imported.bundle
            bundle.dive.weightCarried = WeightCarried(total: Mass(grams: 8_000), note: "Steel plate")
            bundle.dive.waterType = .brackish
            _ = try await store.upsertImportedBundle(bundle)
            let host = NSHostingView(
                rootView: DiveDetailContentView(
                    store: store,
                    editingService: nil,
                    diveID: imported.diveID,
                    displayUnitSystem: .metric,
                    onBack: {},
                    onOpenDive: { _ in }
                )
            )
            host.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width > 0)
            #expect(host.fittingSize.height > 0)

            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: imported.diveID,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()
            let logbook = try diveDetailContent(model).logbook
            #expect(logbook.weightCarriedText == "8 kg")
            #expect(logbook.waterTypeIsOverridden)
            #expect(logbook.importedWaterTypeText == "EN13319")
        }

        @Test("A dive with leadership and Own role opens the editor at the dialog bounds with them prefilled")
        func rendersLeadershipSection() async throws {
            let store = InMemoryGoodDiveStore()
            let coach = Person(createdAt: diveUITestReference, name: "Coach")
            try await store.savePerson(coach)
            var dive = diveUITestDive(
                name: "Course dive",
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference)
            )
            dive.leadership = DiveLeadership(role: .instructor, personID: coach.id)
            dive.ownRole = .student

            try await store.saveDive(dive)
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: dive.id,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()

            // With a role chosen the sheet also shows the Person picker and its
            // inline new-person field, so the bounds cover the expanded section.
            let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 520)
            #expect(hosting.fittingSize.height > 0)
            #expect(hosting.fittingSize.height <= 720)

            #expect(model.logbookDraft.leadershipRole == .instructor)
            #expect(model.logbookDraft.leadershipPersonID == coach.id)
            #expect(model.logbookDraft.ownRole == .student)
            #expect(model.allPeople.map(\.name) == ["Coach"])
        }

        @Test("A dive linked to a Trip opens the editor with its Trip and shows it on detail")
        func rendersTripLink() async throws {
            let store = InMemoryGoodDiveStore()
            let trip = Trip(
                createdAt: diveUITestReference,
                name: "Baja 2026",
                startDay: LocalDate(year: 2026, month: 1, day: 15),
                endDay: LocalDate(year: 2026, month: 1, day: 22)
            )
            try await store.saveTrip(trip)
            var dive = diveUITestDive(
                name: "Trip dive",
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference)
            )
            dive.tripID = trip.id
            try await store.saveDive(dive)
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: dive.id,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()

            let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 520)
            #expect(hosting.fittingSize.height > 0)
            #expect(hosting.fittingSize.height <= 720)

            #expect(model.logbookDraft.tripID == trip.id)
            #expect(model.allTrips.map(\.name) == ["Baja 2026"])
            #expect(try diveDetailContent(model).logbook.tripName == "Baja 2026")
        }

        @Test(
            "Dive detail renders the inherited Operator with its provenance and the clear-override action only when overridden"
        )
        func rendersOperatorProvenance() async throws {
            let store = InMemoryGoodDiveStore()
            let tripOperator = Operator(createdAt: diveUITestReference, name: "Sea of Cortez Divers")
            let operatorRecord = Operator(createdAt: diveUITestReference, name: "Cabo Day Boats")
            try await store.saveOperator(tripOperator)
            try await store.saveOperator(operatorRecord)
            let trip = Trip(createdAt: diveUITestReference, name: "Baja 2026", operatorID: tripOperator.id)
            try await store.saveTrip(trip)
            var dive = diveUITestDive(
                name: "Trip dive",
                startDateTime: LocalDateTime(storedWallClock: diveUITestReference)
            )
            dive.tripID = trip.id
            dive.operatorOverrideID = operatorRecord.id
            try await store.saveDive(dive)

            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: dive.id,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()

            // The editor shows the Operator picker with its inherited option and an
            // inline new-operator field; the sheet still fits its capped height.
            let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 520)
            #expect(hosting.fittingSize.height > 0)
            #expect(hosting.fittingSize.height <= 720)
            #expect(model.allOperators.map(\.name) == ["Cabo Day Boats", "Sea of Cortez Divers"])
            #expect(model.logbookDraft.operatorOverrideID == operatorRecord.id)

            // The detail card resolves the override, the suppressed inherited value
            // and the clear-override action for the row.
            let detailView = NSHostingView(
                rootView: DiveDetailContentView(
                    store: store,
                    editingService: DiveEditingService(store: store),
                    diveID: dive.id,
                    displayUnitSystem: .metric,
                    onBack: {},
                    onOpenDive: { _ in }
                )
            )
            detailView.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
            detailView.layoutSubtreeIfNeeded()
            #expect(detailView.fittingSize.width > 0)
            #expect(detailView.fittingSize.height > 0)
            let logbook = try diveDetailContent(model).logbook
            #expect(logbook.operatorName == "Cabo Day Boats")
            #expect(logbook.operatorIsOverridden)
            #expect(logbook.operatorSourceText == "Override · inherited Sea of Cortez Divers suppressed")

            // Clearing the override returns the Dive to the inherited Operator.
            #expect(await model.clearOperatorOverride())
            #expect(try await store.dive(id: dive.id)?.operatorOverrideID == nil)
            let inheritedLogbook = try diveDetailContent(model).logbook
            #expect(inheritedLogbook.operatorName == "Sea of Cortez Divers")
            #expect(!inheritedLogbook.operatorIsOverridden)
            #expect(inheritedLogbook.operatorSourceText == "Inherited from Baja 2026")
        }

        @Test("Cancel: an abandoned edit leaves the stored Dive and the next editor render unchanged")
        func cancelRender() async throws {
            var dive = diveUITestDive(
                name: "Cancel", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
            dive.weightCarried = WeightCarried(total: Mass(grams: 7_000))
            let (first, model) = try await renderEditor(dive: dive)
            // Edit the form model, then dismiss without saving.
            var form = DiveLogbookEditorFormModel(draft: model.logbookDraft)
            form.draft.weightCarried.total = "99"
            #expect(form.draft != model.logbookDraft)
            await model.reload()
            #expect(model.logbookDraft.weightCarried.total == "7")
            let second = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            second.layoutSubtreeIfNeeded()
            #expect(second.fittingSize == first.fittingSize)
        }

        @Test("Failure: after a failed save the editor still renders the unchanged draft within bounds")
        func failureRender() async throws {
            let inner = InMemoryGoodDiveStore()
            let dive = diveUITestDive(name: "Fail", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
            try await inner.saveDive(dive)
            let model = DiveDetailViewModel(
                store: FailingGasSupplyStore(inner: inner, failing: .saveDive),
                editingService: DiveEditingService(store: inner),
                diveID: dive.id,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()

            var draft = model.logbookDraft
            draft.weightCarried.total = "8"
            #expect(await model.saveLogbook(draft) == false)
            #expect(model.errorMessage == "Could not save logbook: Storage unavailable")
            #expect(model.logbookDraft.weightCarried.total.isEmpty)

            let after = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            after.layoutSubtreeIfNeeded()
            #expect(after.fittingSize.width >= 520)
            #expect(after.fittingSize.height > 0)
            #expect(after.fittingSize.height <= 720)
            #expect(try await inner.dive(id: dive.id)?.weightCarried == nil)
        }

        @Test("Imported Water type: the editor starts with no Override and offers the imported value")
        func importedWaterTypeRender() async throws {
            let store = InMemoryGoodDiveStore()
            let imported = try diveUITestBundle(
                fingerprint: 0x6805,
                start: diveUITestReference,
                samples: [diveUITestSample(0, depthMetres: 10, pressure: 200)]
            )
            _ = try await store.upsertImportedBundle(imported.bundle)
            let model = DiveDetailViewModel(
                store: store,
                editingService: DiveEditingService(store: store),
                diveID: imported.diveID,
                calendar: diveUITestCalendar(),
                locale: diveUITestLocale()
            )
            await model.reload()
            #expect(model.importedWaterType == .en13319)
            #expect(model.logbookDraft.waterTypeOverride == nil)
            let hosting = NSHostingView(rootView: DiveLogbookEditorView(model: model))
            hosting.layoutSubtreeIfNeeded()
            #expect(hosting.fittingSize.width >= 520)
            #expect(hosting.fittingSize.height > 0)
            #expect(hosting.fittingSize.height <= 720)
        }

        @Test("Override: an overridden Water type seeds the editor draft and renders within bounds")
        func waterTypeOverrideRender() async throws {
            var dive = diveUITestDive(
                name: "Override", startDateTime: LocalDateTime(storedWallClock: diveUITestReference))
            dive.waterType = .brackish
            let (hosting, model) = try await renderEditor(dive: dive)
            #expect(model.logbookDraft.waterTypeOverride == .brackish)
            #expect(hosting.fittingSize.width >= 520)
            #expect(hosting.fittingSize.height <= 720)

            // An invalid Weight carried entry beside the override still blocks Save.
            var draft = model.logbookDraft
            draft.weightCarried.total = "8"
            draft.weightCarried.bucketTexts[.ditchable] = "1"
            #expect(!DiveLogbookEditorFormModel(draft: draft).isValid)
        }
    }
#endif
