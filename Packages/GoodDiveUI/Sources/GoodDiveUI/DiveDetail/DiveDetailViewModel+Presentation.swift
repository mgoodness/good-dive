import Foundation
import GoodDiveDomain

extension DiveDetailViewModel {
    // MARK: Presentation helpers

    func collectOverrides(
        dive: Dive,
        sourceRecordIDs: [UUID],
        supplyIDs: [UUID]
    ) async throws -> [Override] {
        var targets = Set(sourceRecordIDs)
        targets.insert(dive.id)
        targets.formUnion(supplyIDs)
        var collected: [Override] = []
        for target in targets {
            collected.append(contentsOf: try await store.overrides(targetID: target))
        }
        return collected.sorted { lhs, rhs in
            if lhs.recordedAt != rhs.recordedAt {
                return lhs.recordedAt < rhs.recordedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    func presentOverride(_ override: Override) -> OverrideProvenancePresentation {
        OverrideProvenancePresentation(
            id: override.id,
            fieldLabel: DiveDisplayFormat.overrideField(override.fieldKey),
            valueText: DiveDisplayFormat.overrideValue(override.value, in: displayUnitSystem),
            sourceText: DiveDisplayFormat.overrideSource(override.source),
            recordedAtText: DiveDisplayFormat.dateTime(
                override.recordedAt,
                calendar: calendar,
                locale: locale
            )
        )
    }

    func presentDerived(
        summary: DerivedDiveSummary?,
        surfaceInterval: DiveSurfaceInterval?,
        overrides: [OverrideProvenancePresentation],
        hasGasSupplies: Bool
    ) -> DerivedValuesPresentation {
        guard let summary else {
            return DerivedValuesPresentation(
                inWaterDurationText: nil,
                deviceDurationText: nil,
                deviceDurationDiffers: false,
                averageDepthText: nil,
                meanTemperatureText: nil,
                temperatureRangeText: nil,
                surfaceIntervalText: surfaceInterval.map { DiveDisplayFormat.duration($0.duration) },
                gasSupplyStartPressureText: nil,
                gasSupplyEndPressureText: nil,
                scr: .unavailable,
                overrideProvenance: overrides
            )
        }
        let deviceDiffers = summary.deviceDurationDiffers
        let deviceDurationText: String?
        if deviceDiffers, let deviceDuration = summary.deviceDuration {
            deviceDurationText = DiveDisplayFormat.duration(deviceDuration)
        } else {
            deviceDurationText = nil
        }
        var temperatureRangeText: String?
        if let minimum = summary.minimumTemperature,
           let maximum = summary.maximumTemperature,
           minimum != maximum
        {
            let minText = DiveDisplayFormat.temperature(minimum, in: displayUnitSystem)
            let maxText = DiveDisplayFormat.temperature(maximum, in: displayUnitSystem)
            temperatureRangeText = "\(minText) – \(maxText)"
        }
        let scrResult = summary.scrResult
        let scrPresentation: SCRPresentation
        if let scr = scrResult.scr {
            scrPresentation = SCRPresentation(
                isAvailable: true,
                valueText: DiveDisplayFormat.scr(scr),
                unavailableReasons: [],
                isOverridden: !scrResult.appliedOverrides.isEmpty
            )
        } else {
            scrPresentation = SCRPresentation(
                isAvailable: false,
                valueText: nil,
                unavailableReasons: scrResult.unavailableReasons.map(
                    DiveDisplayFormat.scrUnavailableReason
                ),
                isOverridden: !scrResult.appliedOverrides.isEmpty
            )
        }
        return DerivedValuesPresentation(
            inWaterDurationText: DiveDisplayFormat.duration(summary.duration),
            deviceDurationText: deviceDurationText,
            deviceDurationDiffers: deviceDiffers,
            averageDepthText: summary.averageDepth.map {
                DiveDisplayFormat.depth($0, in: displayUnitSystem)
            },
            meanTemperatureText: summary.meanTemperature.map {
                DiveDisplayFormat.temperature($0, in: displayUnitSystem)
            },
            temperatureRangeText: temperatureRangeText,
            surfaceIntervalText: surfaceInterval.map { DiveDisplayFormat.duration($0.duration) },
            gasSupplyStartPressureText: hasGasSupplies
                ? summary.gasSupplyStartPressure.map { DiveDisplayFormat.pressure($0, in: displayUnitSystem) }
                : nil,
            gasSupplyEndPressureText: hasGasSupplies
                ? summary.gasSupplyEndPressure.map { DiveDisplayFormat.pressure($0, in: displayUnitSystem) }
                : nil,
            scr: scrPresentation,
            overrideProvenance: overrides
        )
    }

    func presentWeightCheck(
        _ check: WeightCheck,
        configurationName: String
    ) -> WeightCheckSummaryPresentation {
        let distribution = check.distribution
        let distributionText = [
            "Ditchable \(DiveDisplayFormat.weight(distribution.ditchable, in: displayUnitSystem))",
            "Backplate \(DiveDisplayFormat.weight(distribution.backplate, in: displayUnitSystem))",
            "Trim \(DiveDisplayFormat.weight(distribution.trimPockets, in: displayUnitSystem))",
            "Ankle/other \(DiveDisplayFormat.weight(distribution.ankleOther, in: displayUnitSystem))",
        ].joined(separator: " · ")
        let provenanceText: String?
        if check.provenance == .legacyImported, !check.isConfirmed {
            provenanceText = "Legacy imported (unconfirmed)"
        } else {
            provenanceText = nil
        }
        return WeightCheckSummaryPresentation(
            id: check.id,
            configurationName: configurationName,
            dateTimeText: DiveDisplayFormat.dateTime(
                check.dateTime,
                calendar: calendar,
                locale: locale
            ),
            waterTypeText: DiveDisplayFormat.waterType(check.waterType),
            totalWeightText: DiveDisplayFormat.weight(check.totalWeight, in: displayUnitSystem),
            distributionText: distributionText,
            tankGasStateText: DiveDisplayFormat.tankGasState(
                check.tankGasState,
                in: displayUnitSystem
            ),
            outcomeText: DiveDisplayFormat.weightOutcome(
                check.outcome,
                in: displayUnitSystem
            ),
            provenanceText: provenanceText,
            notes: nonBlank(check.notes)
        )
    }

    func presentWeightCarriedDetail(_ carried: WeightCarried) -> String? {
        var parts: [String] = []
        if let distribution = carried.distribution {
            let buckets: [(String, Mass)] = [
                ("Ditchable", distribution.ditchable),
                ("Backplate", distribution.backplate),
                ("Trim", distribution.trimPockets),
                ("Ankle/other", distribution.ankleOther),
            ]
            parts.append(
                buckets
                    .map { "\($0.0) \(DiveDisplayFormat.weightCarried($0.1, in: displayUnitSystem))" }
                    .joined(separator: " · ")
            )
        }
        if let note = nonBlank(carried.note) {
            parts.append(note)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " — ")
    }

    func presentEquipment(
        _ configuration: EquipmentConfiguration
    ) -> EquipmentSummaryPresentation {
        var components: [String] = []
        if let cylinderSet = configuration.cylinderSet {
            let count = cylinderSet.count == .doubles ? "doubles" : "single"
            components.append("\(cylinderSet.cylinder.name) \(count)")
        }
        if let suit = configuration.exposureSuit {
            switch suit.kind {
            case .drysuit:
                if let undergarment = suit.undergarment?.name, !undergarment.isEmpty {
                    components.append("Drysuit (\(undergarment))")
                } else {
                    components.append("Drysuit")
                }
            case .wetsuit:
                if let thickness = suit.thicknessMillimetres {
                    components.append("\(thickness) mm wetsuit")
                } else {
                    components.append("Wetsuit")
                }
            }
        }
        if let rig = configuration.rig {
            if let name = nonBlank(rig.name) {
                components.append(name)
            } else if let material = rig.backplateMaterial {
                components.append(material == .stainlessSteel ? "Stainless plate" : "Aluminium plate")
            }
        }
        for accessory in configuration.accessories {
            components.append(accessory.name)
        }
        return EquipmentSummaryPresentation(
            id: configuration.id,
            name: configuration.name,
            components: components
        )
    }

    func presentSourceRecord(_ record: SourceRecord) -> ImportedRecordPresentation {
        let modelText: String
        if record.modelCode == 13 {
            modelText = "Peregrine TX"
        } else if let code = record.modelCode {
            modelText = "Model \(code)"
        } else {
            modelText = "Dive computer"
        }
        return ImportedRecordPresentation(
            id: record.id,
            modelText: modelText,
            serialText: record.computerSerial.rawValue,
            firmwareText: nonBlank(record.firmwareVersion),
            logversionText: record.logversion.map(String.init),
            deviceDurationText: record.deviceDuration.map(DiveDisplayFormat.duration),
            deviceMaxDepthText: record.deviceMaxDepth.map {
                DiveDisplayFormat.depth($0, in: displayUnitSystem)
            },
            readOnlyNote: "Imported data is read-only"
        )
    }

    func nonBlank(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func format(_ value: Decimal) -> String {
        DisplayNumber.string(value, maxFractionDigits: 2)
    }
}
