import Foundation
import Testing
import GoodDiveDomain

@Suite("Weighting JSON fixtures")
struct WeightingFixtureTests {
    @Test("every weighting fixture entry carries a source and allowed basis")
    func fixtureProvenanceIntegrity() throws {
        let entries = try WeightFixtures.rawEntries()
        #expect(entries.count > 40)
        let allowedBases: Set<String> = ["manufacturer", "physics", "good-dive-convention"]
        for entry in entries {
            #expect(!entry.id.isEmpty, "\(entry.file) entry id")
            #expect(!entry.source.isEmpty, "\(entry.file):\(entry.id) source")
            #expect(allowedBases.contains(entry.basis), "\(entry.file):\(entry.id) basis \(entry.basis)")
        }
        let files = try WeightFixtures.jsonFileNames
        #expect(
            files == [
                "anchor-sets.json",
                "backplate-buoyancy-specs.json",
                "canister-light-buoyancy-specs.json",
                "configurations.json",
                "cylinder-buoyancy-specs.json",
                "gas-densities.json",
                "gas-mass.json",
                "water-brackish.json",
                "water-type-deltas.json",
                "weight-checks.json",
            ])
        let readme = try String(
            contentsOf: WeightFixtures.rootURL.appendingPathComponent("README.md"),
            encoding: .utf8
        )
        #expect(readme.contains("Brackish"))
        #expect(readme.contains("unknownWaterDensity"))
    }

    @Test("gas density fixtures match the pure gas-density function")
    func gasDensityFixtures() throws {
        let file = try WeightFixtures.load("gas-densities.json", as: WeightFixtureFile<GasDensityFixtureEntry>.self)
        #expect(file.set == "gas-densities")
        #expect(file.entries.count == 7)
        for entry in file.entries {
            let expected = try #require(Decimal(string: entry.expected.densityKilogramsPerCubicMetre))
            #expect(WeightingDeltas.gasDensity(for: entry.gasMix()) == expected, "\(entry.id)")
        }
    }

    @Test("gas mass fixtures match the pure gas-mass function")
    func gasMassFixtures() throws {
        let file = try WeightFixtures.load("gas-mass.json", as: WeightFixtureFile<GasMassFixtureEntry>.self)
        #expect(file.set == "gas-mass")
        #expect(file.entries.count == 8)
        for entry in file.entries {
            let mass = WeightingDeltas.gasMass(
                gasMix: entry.gasMix(),
                waterCapacity: Volume(millilitres: entry.inputs.waterCapacityMillilitres),
                cylinderCount: entry.inputs.cylinderCount,
                pressure: Pressure(millibars: entry.inputs.pressureMillibars)
            )
            #expect(mass == Mass(grams: entry.expected.massGrams), "\(entry.id)")
        }
    }

    @Test("water-type delta and Brackish fixtures match the pure water function")
    func waterTypeFixtures() throws {
        let files = [
            try WeightFixtures.load("water-type-deltas.json", as: WeightFixtureFile<WaterTypeFixtureEntry>.self),
            try WeightFixtures.load("water-brackish.json", as: WeightFixtureFile<WaterTypeFixtureEntry>.self),
        ]
        let entries = files.flatMap(\.entries)
        #expect(entries.count == 12)
        for entry in entries {
            let result = WeightingDeltas.waterTypeDelta(
                from: WaterType(rawValue: entry.inputs.sourceWaterType)!,
                to: WaterType(rawValue: entry.inputs.targetWaterType)!,
                bodyMass: entry.inputs.bodyMassGrams.map { Mass(grams: $0) },
                dryGearMass: entry.inputs.dryGearMassGrams.map { Mass(grams: $0) },
                anchorWeight: Mass(grams: entry.inputs.anchorWeightGrams),
                displacedVolume: entry.inputs.displacedVolumeMillilitres.map {
                    Volume(millilitres: $0)
                },
                brackishDensityKilogramsPerCubicMetre: entry.inputs.brackishDensityKilogramsPerCubicMetre
            )
            #expect(result.delta == entry.expected.deltaGrams.map { Mass(grams: $0) }, "\(entry.id)")
            #expect(
                result.withheldReason?.rawValue == entry.expected.withheldReason,
                "\(entry.id) withheldReason"
            )
        }
    }

    @Test("manufacturer cylinder buoyancy spec fixtures match the catalog")
    func cylinderSpecFixtures() throws {
        let file = try WeightFixtures.load(
            "cylinder-buoyancy-specs.json",
            as: WeightFixtureFile<CylinderSpecFixtureEntry>.self
        )
        #expect(file.entries.count == ManufacturerCylinderCatalog.all.count)
        for entry in file.entries {
            let spec = try #require(ManufacturerCylinderCatalog.resolve(entry.cylinder()), "\(entry.id)")
            #expect(spec.id == entry.id)
            #expect(spec.emptyBuoyancyGrams == entry.expected.emptyBuoyancyGrams, "\(entry.id) empty")
            #expect(spec.fullBuoyancyGrams == entry.expected.fullBuoyancyGrams, "\(entry.id) full")
            #expect(
                spec.reserve500PsiBuoyancyGrams == entry.expected.reserve500PsiBuoyancyGrams,
                "\(entry.id) reserve"
            )
            #expect(spec.includedConfiguration == entry.inputs.includedConfiguration)
        }
    }

    @Test("manufacturer backplate and canister light fixtures match the catalog")
    func backplateAndLightFixtures() throws {
        let backplates = try WeightFixtures.load(
            "backplate-buoyancy-specs.json",
            as: WeightFixtureFile<BackplateSpecFixtureEntry>.self
        )
        #expect(backplates.entries.count == ManufacturerBackplateCatalog.all.count)
        for entry in backplates.entries {
            let spec = try #require(ManufacturerBackplateCatalog.all.first { $0.id == entry.id }, "\(entry.id)")
            #expect(spec.material.rawValue == entry.inputs.material)
            #expect(spec.size == entry.inputs.size)
            #expect(spec.buoyancyGrams == entry.expected.buoyancyGrams)
        }

        let lights = try WeightFixtures.load(
            "canister-light-buoyancy-specs.json",
            as: WeightFixtureFile<CanisterLightSpecFixtureEntry>.self
        )
        #expect(lights.entries.count == ManufacturerCanisterLightCatalog.all.count)
        for entry in lights.entries {
            let accessory = Accessory(
                name: entry.inputs.name,
                category: AccessoryCategory(rawValue: entry.inputs.category) ?? .other
            )
            let spec = try #require(ManufacturerCanisterLightCatalog.resolve(accessory), "\(entry.id)")
            #expect(spec.id == entry.id)
            #expect(spec.weightGrams == entry.expected.weightGrams)
            #expect(spec.buoyancyGrams == entry.expected.buoyancyGrams)
        }
    }

    @Test("representative configuration fixtures decode to domain configurations")
    func configurationFixtures() throws {
        let file = try WeightFixtures.load(
            "configurations.json",
            as: WeightFixtureFile<ConfigurationFixtureEntry>.self
        )
        #expect(file.entries.count == 4)
        for entry in file.entries {
            let configuration = entry.configuration()
            #expect(configuration.id.uuidString.lowercased() == entry.inputs.uuid.lowercased())
            #expect(configuration.name == entry.inputs.name)
            #expect(configuration.cylinderSet?.cylinder.name == entry.inputs.cylinder.name)
            #expect(
                configuration.cylinderSet?.count.cylinderCount == entry.inputs.cylinder.count
            )
            #expect(
                configuration.cylinderSet?.valveConfiguration.hasIsolationManifold
                    == entry.inputs.cylinder.hasIsolationManifold
            )
            #expect(
                ManufacturerCylinderCatalog.resolve(configuration.cylinderSet!)?.id
                    == entry.expected.resolvedCylinderSpecID
            )
            #expect(
                ManufacturerBackplateCatalog.resolve(rig: configuration.rig)?.buoyancyGrams
                    == entry.expected.backplateBuoyancyGrams
            )
            #expect(configuration.accessories.count == entry.expected.accessoryCount)
            let transmitters = entry.transmitters()
            #expect(transmitters.count == entry.expected.transmitterCount)
            #expect(Set(transmitters.map(\.tankSlot)).count == transmitters.count)
        }
    }

    @Test("weight check fixtures decode standalone, dive-linked, outcomes and legacy records")
    func weightCheckFixtures() throws {
        let file = try WeightFixtures.load(
            "weight-checks.json",
            as: WeightFixtureFile<WeightCheckFixtureEntry>.self
        )
        #expect(file.entries.count == 5)
        var outcomes: Set<String> = []
        var sawStandalone = false
        var sawDiveLinked = false
        var sawLegacy = false
        for entry in file.entries {
            let check = entry.weightCheck()
            #expect(check.id.uuidString.lowercased() == entry.inputs.uuid.lowercased())
            #expect(check.distribution.total == Mass(grams: entry.expected.distributionTotalGrams))
            #expect((check.distribution.total == check.totalWeight) == entry.expected.distributionMatchesTotal)
            if let linked = entry.inputs.linkedDiveUUID {
                #expect(check.linkedDiveID == UUID(uuidString: linked))
                sawDiveLinked = true
            } else {
                #expect(check.linkedDiveID == nil)
                sawStandalone = true
            }
            switch check.outcome {
            case .neutral:
                outcomes.insert("neutral")
            case .overweighted(let amount):
                outcomes.insert("overweighted")
                #expect(amount == Mass(grams: 2_000))
            case .underweighted(let amount):
                outcomes.insert("underweighted")
                #expect(amount == Mass(grams: 1_500))
            }
            if check.provenance == .legacyImported {
                #expect(check.isConfirmed == false)
                sawLegacy = true
            }
        }
        #expect(outcomes == ["neutral", "overweighted", "underweighted"])
        #expect(sawStandalone && sawDiveLinked && sawLegacy)
    }

    @Test("anchor-set fixtures match selection, median and disagreement rules")
    func anchorSetFixtures() throws {
        let file = try WeightFixtures.load(
            "anchor-sets.json",
            as: WeightFixtureFile<AnchorSetFixtureEntry>.self
        )
        #expect(file.entries.count == 5)
        for entry in file.entries {
            let selection = WeightAnchorSelector.select(
                from: entry.checks(),
                configurationID: entry.configurationID(),
                waterType: entry.waterType(),
                overrides: entry.overrides()
            )
            #expect(selection.anchorCheckIDs.map { $0.uuidString.lowercased() } == entry.expected.selectedIDs)
            #expect(selection.eligibleCount == entry.expected.eligibleCount, "\(entry.id)")
            #expect(selection.excludedCount == entry.expected.excludedCount, "\(entry.id)")
            #expect(selection.ineligibleOutcomeCount == entry.expected.ineligibleOutcomeCount, "\(entry.id)")
            #expect(selection.unconfirmedCount == entry.expected.unconfirmedCount, "\(entry.id)")

            let weights = selection.anchors.map(\.effectiveWeight)
            #expect(WeightMath.median(of: weights) == entry.expected.medianGrams.map { Mass(grams: $0) })
            let spreadGrams = (weights.map(\.grams).max() ?? 0) - (weights.map(\.grams).min() ?? 0)
            let spread = Mass(grams: spreadGrams)
            let exceeds = WeightRounding.exceedsOneIncrement(
                spread: spread,
                unitSystem: entry.displayUnitSystem()
            )
            #expect(exceeds == entry.expected.disagreement, "\(entry.id) disagreement")
            if let expectedSpread = entry.expected.disagreementSpreadGrams {
                #expect(spreadGrams == expectedSpread, "\(entry.id) spread")
            }
        }
    }
}
