import Foundation
import Testing
import GoodDiveDomain

private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(T.self, from: data)
}

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Equipment, weighting and metadata model")
struct EquipmentAndMetadataModelTests {
    @Test("equipment configuration composes cylinder set, exposure suit, rig and accessories")
    func equipmentConfigurationComposesComponents() throws {
        let cylinder = Cylinder(
            name: "HP100",
            waterCapacity: Volume(millilitres: 12_730),
            ratedPressure: Pressure(millibars: 237_000),
            nominalGasVolume: Volume(millilitres: 2_831_685),
            preset: .hp100,
            gueTankFactor: GUETankFactor(hundredths: 300)
        )
        let configuration = EquipmentConfiguration(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            createdAt: referenceDate,
            name: "Cold water doubles",
            cylinderSet: CylinderSet(
                cylinder: cylinder,
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
            ),
            exposureSuit: ExposureSuit(
                kind: .drysuit,
                thicknessMillimetres: nil,
                undergarment: Undergarment(name: "Heavyweight", thicknessMillimetres: 250)
            ),
            rig: Rig(
                name: "Backplate and wing",
                backplateMaterial: .stainlessSteel,
                wing: "Eclipse 40",
                harness: "DIR"
            ),
            accessories: [
                Accessory(
                    id: UUID(uuidString: "22222222-2222-3333-4444-555555555555")!,
                    name: "Canister light",
                    category: .canisterLight
                )
            ]
        )

        #expect(configuration.name == "Cold water doubles")
        #expect(configuration.exposureSuit?.kind == .drysuit)
        #expect(configuration.exposureSuit?.undergarment?.name == "Heavyweight")
        #expect(configuration.rig?.backplateMaterial == .stainlessSteel)
        #expect(configuration.accessories.first?.category == .canisterLight)
        #expect(try roundTrip(configuration) == configuration)
    }

    @Test("weight checks carry distribution buckets, gas state, outcome and optional dive link")
    func weightCheckCarriesDistributionGasStateAndOutcome() throws {
        let distribution = WeightDistribution(
            ditchable: Mass(grams: 4_000),
            backplate: Mass(grams: 4_000),
            trimPockets: Mass(grams: 6_000)
        )
        #expect(distribution.total == Mass(grams: 14_000))

        let check = WeightCheck(
            id: UUID(uuidString: "33333333-2222-3333-4444-555555555555")!,
            createdAt: referenceDate,
            dateTime: referenceDate,
            linkedDiveID: UUID(uuidString: "44444444-2222-3333-4444-555555555555")!,
            notes: "Neutral at 3 m with 50 bar",
            equipmentConfigurationID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            waterType: .salt,
            totalWeight: Mass(grams: 14_000),
            distribution: distribution,
            tankGasState: .pressure(Pressure(millibars: 5_000_000)),
            outcome: .neutral(stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 5_000_000)),
            provenance: .userEntered,
            isConfirmed: true,
            isPinned: false,
            isExcluded: false
        )

        #expect(check.waterType == .salt)
        #expect(check.totalWeight == distribution.total)
        #expect(check.tankGasState == .pressure(Pressure(millibars: 5_000_000)))
        #expect(
            check.outcome == .neutral(stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 5_000_000)))
        #expect(try roundTrip(check) == check)

        let under = WeightCheckOutcome.underweighted(amount: Mass(grams: 1_000))
        #expect(under == .underweighted(amount: Mass(grams: 1_000)))
        let over = WeightCheckOutcome.overweighted(amount: Mass(grams: 500))
        #expect(over == .overweighted(amount: Mass(grams: 500)))
        #expect(TankGasState.full == .full)
        #expect(TankGasState.reserve == .reserve)
        #expect(TankGasState.empty == .empty)
    }

    @Test("anchor checks and weight recommendations expose their basis and withholding state")
    func anchorChecksAndRecommendations() throws {
        let anchor = AnchorCheck(
            weightCheckID: UUID(uuidString: "33333333-2222-3333-4444-555555555555")!,
            equipmentConfigurationID: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            waterType: .salt,
            totalWeight: Mass(grams: 14_000),
            checkedAt: referenceDate
        )
        #expect(anchor.id == anchor.weightCheckID)

        let recommendation = WeightRecommendation(
            equipmentConfigurationID: anchor.equipmentConfigurationID,
            waterType: .salt,
            status: .available,
            recommendedWeight: Mass(grams: 14_000),
            anchorCheckIDs: [anchor.weightCheckID],
            isLowConfidence: false,
            withheldReason: nil,
            deltas: [
                WeightDelta(
                    kind: .waterType,
                    label: "Salt vs fresh",
                    mass: Mass(grams: 2_000)
                )
            ]
        )
        #expect(recommendation.status == .available)
        #expect(recommendation.recommendedWeight == Mass(grams: 14_000))
        #expect(recommendation.anchorCheckIDs == [anchor.weightCheckID])
        #expect(recommendation.deltas.first?.kind == .waterType)
        #expect(try roundTrip(recommendation) == recommendation)

        let withheld = WeightRecommendation(
            equipmentConfigurationID: anchor.equipmentConfigurationID,
            waterType: .salt,
            status: .withheld,
            recommendedWeight: nil,
            anchorCheckIDs: [],
            isLowConfidence: false,
            withheldReason: .unknownComponentChange,
            deltas: []
        )
        #expect(withheld.recommendedWeight == nil)
        #expect(withheld.withheldReason == .unknownComponentChange)
    }

    @Test("metadata entities are reusable named values and entry is a closed enum")
    func metadataEntitiesAndEntry() throws {
        let site = DiveSite(
            id: UUID(uuidString: "55555555-2222-3333-4444-555555555555")!,
            createdAt: referenceDate,
            name: "Monterey Breakwater",
            location: "Monterey, CA",
            coordinates: GeoCoordinates(
                latitude: Decimal(string: "36.6094")!,
                longitude: Decimal(string: "-121.8830")!
            )
        )
        let person = Person(
            id: UUID(uuidString: "66666666-2222-3333-4444-555555555555")!,
            createdAt: referenceDate,
            name: "Sam",
            notes: "GUE-F"
        )
        let label = Label(
            id: UUID(uuidString: "77777777-2222-3333-4444-555555555555")!,
            createdAt: referenceDate,
            name: "Training"
        )

        #expect(site.name == "Monterey Breakwater")
        #expect(site.coordinates?.latitude == Decimal(string: "36.6094")!)
        #expect(person.name == "Sam")
        #expect(label.name == "Training")
        #expect(Entry.allCases == [.shore, .boat, .other])
        #expect(try roundTrip(site) == site)
        #expect(try roundTrip(person) == person)
        #expect(try roundTrip(label) == label)
    }

    @Test("app settings retain display units, body mass, planning SCR and team size")
    func appSettingsRetainProfileValues() throws {
        let settings = AppSettings(
            displayUnitSystem: .imperial,
            bodyMass: UnitConversion.mass(Decimal(180), in: .pounds),
            defaultPlanningSCR: SCR(value: Decimal(string: "0.75")!, unitSystem: .imperial),
            teamSize: 2
        )
        #expect(settings.displayUnitSystem == .imperial)
        #expect(settings.bodyMass == Mass(grams: 81_647))
        #expect(settings.defaultPlanningSCR?.unitSystem == .imperial)
        #expect(settings.teamSize == 2)
        #expect(try roundTrip(settings) == settings)
    }

    @Test("app settings default cylinder defaults to 12 L single and round-trips")
    func appSettingsDefaultCylinder() throws {
        let defaults = AppSettings()
        #expect(defaults.defaultCylinder == DefaultCylinder(preset: .twelveLitre, count: .single))
        #expect(defaults.defaultCylinder == .fallback)
        #expect(defaults.hasExplicitDefaultCylinder == false)

        var settings = defaults
        settings.defaultCylinder = DefaultCylinder(preset: .hp100, count: .doubles)
        settings.hasExplicitDefaultCylinder = true
        #expect(try roundTrip(settings) == settings)

        let legacyJSON = Data(#"{"displayUnitSystem":"imperial","teamSize":3}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decoded.defaultCylinder == .fallback)
        #expect(decoded.hasExplicitDefaultCylinder == false)
        #expect(decoded.displayUnitSystem == .imperial)
        #expect(decoded.teamSize == 3)

        let cylinderWithoutExplicitFlag = Data(
            #"{"defaultCylinder":{"preset":"hp100","count":2}}"#.utf8
        )
        let decodedCylinder = try JSONDecoder().decode(
            AppSettings.self,
            from: cylinderWithoutExplicitFlag
        )
        #expect(decodedCylinder.defaultCylinder == DefaultCylinder(preset: .hp100, count: .doubles))
        #expect(decodedCylinder.hasExplicitDefaultCylinder == false)
    }

    @Test("app settings clock sync on import defaults off, decodes missing key as false and round-trips")
    func appSettingsClockSyncOnImport() throws {
        #expect(AppSettings().syncComputerClockOnImport == false)

        var settings = AppSettings()
        settings.syncComputerClockOnImport = true
        #expect(try roundTrip(settings) == settings)
        #expect(try roundTrip(settings).syncComputerClockOnImport == true)

        let legacyJSON = Data(#"{"teamSize":3}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decoded.syncComputerClockOnImport == false)
    }

    @Test("identity aliases and tombstones derive deterministic record IDs")
    func aliasAndTombstoneRecords() throws {
        let absorbedID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let mergedID = UUID(uuidString: "AAAAAAAA-2222-3333-4444-555555555555")!

        let alias = IdentityAlias(
            sourceIdentity: absorbedID,
            resolvedDiveIDs: [mergedID],
            kind: .mergedIntoPrimary,
            createdAt: referenceDate
        )
        #expect(alias.id == DeterministicUUID.alias(sourceDiveID: absorbedID))
        #expect(alias.sourceIdentity == absorbedID)
        #expect(alias.resolvedDiveIDs == [mergedID])
        #expect(alias.kind == .mergedIntoPrimary)
        #expect(try roundTrip(alias) == alias)

        let splitAlias = IdentityAlias(
            sourceIdentity: absorbedID,
            resolvedDiveIDs: [
                absorbedID,
                DeterministicUUID.splitDive(originalDiveID: absorbedID, splitPoint: DiveSplitPoint(sampleIndex: 42)),
            ],
            kind: .split,
            createdAt: referenceDate
        )
        #expect(splitAlias.resolvedDiveIDs.count == 2)

        let tombstone = DiveTombstone(
            absorbedDiveID: absorbedID,
            mergedIntoDiveID: mergedID,
            createdAt: referenceDate
        )
        #expect(tombstone.id == DeterministicUUID.tombstone(absorbedDiveID: absorbedID))
        #expect(tombstone.absorbedDiveID == absorbedID)
        #expect(tombstone.mergedIntoDiveID == mergedID)
        #expect(try roundTrip(tombstone) == tombstone)
    }
}
