import Foundation

/// Stable key for a buoyancy-affecting component, used to attach optional
/// user per-component offsets.
public struct WeightingComponentKey: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public static let cylinder = WeightingComponentKey("cylinder")
    public static let exposureSuit = WeightingComponentKey("exposureSuit")
    public static let undergarment = WeightingComponentKey("undergarment")
    public static let backplate = WeightingComponentKey("backplate")
    public static let canisterLight = WeightingComponentKey("canisterLight")
    public static let camera = WeightingComponentKey("camera")

    public static func accessory(_ name: String) -> WeightingComponentKey {
        WeightingComponentKey("accessory:\(ManufacturerCylinderCatalog.normalize(name))")
    }
}

/// Where a component-delta amount came from.
public enum WeightComponentDeltaSource: String, Codable, Sendable, CaseIterable {
    case manufacturer
    case userOffset
}

/// One changed-component delta row.
public struct WeightComponentDelta: Hashable, Sendable, Codable {
    public let key: WeightingComponentKey
    public let label: String
    /// Lead change in canonical grams (positive = more lead, negative = less).
    public let mass: Mass
    public let source: WeightComponentDeltaSource

    public init(
        key: WeightingComponentKey,
        label: String,
        mass: Mass,
        source: WeightComponentDeltaSource
    ) {
        self.key = key
        self.label = label
        self.mass = mass
        self.source = source
    }
}

/// Result of comparing an anchor configuration with the target configuration.
public struct ComponentChangeAnalysis: Hashable, Sendable, Codable {
    public let deltas: [WeightComponentDelta]
    public let changedComponents: [WeightingComponentKey]
    public let unknownComponents: [WeightingComponentKey]

    public var totalDelta: Mass {
        Mass(grams: deltas.reduce(Int64(0)) { $0 + $1.mass.grams })
    }

    public var isIdentical: Bool {
        changedComponents.isEmpty && unknownComponents.isEmpty
    }

    public var isWithheld: Bool {
        !unknownComponents.isEmpty
    }
}

/// Applies sourced manufacturer buoyancy deltas for known component changes,
/// optional user per-component offsets, and reports unknown changes that must
/// withhold a numeric recommendation (SPEC §2.3; ADR-0006).
public enum ComponentChangeAnalyzer {
    private struct Partial {
        var deltas: [WeightComponentDelta] = []
        var changed: [WeightingComponentKey] = []
        var unknown: [WeightingComponentKey] = []
    }

    public static func analyze(
        from source: EquipmentConfiguration?,
        to target: EquipmentConfiguration,
        offsets: [WeightingComponentKey: Mass] = [:]
    ) -> ComponentChangeAnalysis {
        let parts = [
            analyzeCylinder(
                source: source?.cylinderSet,
                target: target.cylinderSet,
                offsets: offsets
            ),
            analyzeExposureSuit(
                source: source?.exposureSuit,
                target: target.exposureSuit,
                offsets: offsets
            ),
            analyzeBackplate(
                source: source?.rig,
                target: target.rig,
                offsets: offsets
            ),
            analyzeAccessories(
                source: source?.accessories ?? [],
                target: target.accessories,
                offsets: offsets
            ),
        ]

        return ComponentChangeAnalysis(
            deltas: parts.flatMap(\.deltas),
            changedComponents: parts.flatMap(\.changed),
            unknownComponents: parts.flatMap(\.unknown)
        )
    }

    // MARK: - Cylinder

    private static func analyzeCylinder(
        source: CylinderSet?,
        target: CylinderSet?,
        offsets: [WeightingComponentKey: Mass]
    ) -> Partial {
        var result = Partial()
        guard !cylindersMatch(source, target) else { return result }
        result.changed.append(.cylinder)
        let label = "Cylinder: \(cylinderLabel(source)) → \(cylinderLabel(target))"
        if let offset = offsets[.cylinder] {
            result.deltas.append(
                WeightComponentDelta(key: .cylinder, label: label, mass: offset, source: .userOffset)
            )
            return result
        }
        let sourceBuoyancy = structuralCylinderBuoyancy(source)
        let targetBuoyancy = structuralCylinderBuoyancy(target)
        guard let sourceBuoyancy, let targetBuoyancy else {
            result.unknown.append(.cylinder)
            return result
        }
        result.deltas.append(
            WeightComponentDelta(
                key: .cylinder,
                label: label,
                mass: Mass(grams: targetBuoyancy.grams - sourceBuoyancy.grams),
                source: .manufacturer
            )
        )
        return result
    }

    private static func cylindersMatch(_ lhs: CylinderSet?, _ rhs: CylinderSet?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (left?, right?):
            guard left.count == right.count,
                left.valveConfiguration == right.valveConfiguration
            else {
                return false
            }
            let leftSpec = ManufacturerCylinderCatalog.resolve(left.cylinder)
            let rightSpec = ManufacturerCylinderCatalog.resolve(right.cylinder)
            if leftSpec != nil || rightSpec != nil {
                return leftSpec?.id == rightSpec?.id
            }
            let leftName = ManufacturerCylinderCatalog.normalize(left.cylinder.name)
            let rightName = ManufacturerCylinderCatalog.normalize(right.cylinder.name)
            return leftName == rightName
                && left.cylinder.preset == right.cylinder.preset
                && abs(left.cylinder.waterCapacity.millilitres - right.cylinder.waterCapacity.millilitres)
                    <= WeightingConstants.capacityToleranceMillilitres
                && abs(left.cylinder.ratedPressure.millibars - right.cylinder.ratedPressure.millibars)
                    <= WeightingConstants.pressureToleranceMillibars
        case (nil, _?), (_?, nil):
            return false
        }
    }

    private static func structuralCylinderBuoyancy(_ cylinderSet: CylinderSet?) -> Mass? {
        guard let cylinderSet else { return Mass(grams: 0) }
        guard let spec = ManufacturerCylinderCatalog.resolve(cylinderSet.cylinder),
            let empty = spec.emptyBuoyancyGrams
        else {
            return nil
        }
        return Mass(grams: empty * Int64(cylinderSet.count.cylinderCount))
    }

    private static func cylinderLabel(_ cylinderSet: CylinderSet?) -> String {
        guard let cylinderSet else { return "none" }
        let countPrefix = cylinderSet.count == .doubles ? "2× " : ""
        return "\(countPrefix)\(cylinderSet.cylinder.name)"
    }

    // MARK: - Exposure suit

    private static func analyzeExposureSuit(
        source: ExposureSuit?,
        target: ExposureSuit?,
        offsets: [WeightingComponentKey: Mass]
    ) -> Partial {
        var result = Partial()
        let sourceShell = SuitShell(suit: source)
        let targetShell = SuitShell(suit: target)
        if sourceShell != targetShell {
            result.changed.append(.exposureSuit)
            let label = "Exposure suit: \(shellLabel(source)) → \(shellLabel(target))"
            if let offset = offsets[.exposureSuit] {
                result.deltas.append(
                    WeightComponentDelta(
                        key: .exposureSuit,
                        label: label,
                        mass: offset,
                        source: .userOffset
                    )
                )
            } else {
                result.unknown.append(.exposureSuit)
            }
        }

        if source?.undergarment != target?.undergarment {
            result.changed.append(.undergarment)
            let label =
                "Undergarment: \(source?.undergarment?.name ?? "none") → \(target?.undergarment?.name ?? "none")"
            if let offset = offsets[.undergarment] {
                result.deltas.append(
                    WeightComponentDelta(
                        key: .undergarment,
                        label: label,
                        mass: offset,
                        source: .userOffset
                    )
                )
            } else {
                result.unknown.append(.undergarment)
            }
        }
        return result
    }

    private struct SuitShell: Equatable {
        let kind: ExposureSuitKind?
        let thicknessMillimetres: Int?

        init(suit: ExposureSuit?) {
            kind = suit?.kind
            thicknessMillimetres = suit?.thicknessMillimetres
        }
    }

    private static func shellLabel(_ suit: ExposureSuit?) -> String {
        guard let suit else { return "none" }
        switch suit.kind {
        case .wetsuit:
            return "wetsuit \(suit.thicknessMillimetres.map(String.init) ?? "?") mm"
        case .drysuit:
            return "drysuit"
        }
    }

    // MARK: - Backplate / rig

    private static func analyzeBackplate(
        source: Rig?,
        target: Rig?,
        offsets: [WeightingComponentKey: Mass]
    ) -> Partial {
        var result = Partial()
        let sourceMaterial = source?.backplateMaterial
        let targetMaterial = target?.backplateMaterial
        guard sourceMaterial != targetMaterial else { return result }
        result.changed.append(.backplate)
        let label = "Backplate: \(materialLabel(sourceMaterial)) → \(materialLabel(targetMaterial))"
        if let offset = offsets[.backplate] {
            result.deltas.append(
                WeightComponentDelta(key: .backplate, label: label, mass: offset, source: .userOffset)
            )
            return result
        }
        let sourceBuoyancy = ManufacturerBackplateCatalog.resolve(material: sourceMaterial)?.buoyancyGrams ?? 0
        let targetBuoyancy = ManufacturerBackplateCatalog.resolve(material: targetMaterial)?.buoyancyGrams ?? 0
        result.deltas.append(
            WeightComponentDelta(
                key: .backplate,
                label: label,
                mass: Mass(grams: targetBuoyancy - sourceBuoyancy),
                source: .manufacturer
            )
        )
        return result
    }

    private static func materialLabel(_ material: BackplateMaterial?) -> String {
        guard let material else { return "none" }
        switch material {
        case .stainlessSteel: return "stainless steel"
        case .aluminium: return "aluminium"
        }
    }

    // MARK: - Accessories

    private static func analyzeAccessories(
        source: [Accessory],
        target: [Accessory],
        offsets: [WeightingComponentKey: Mass]
    ) -> Partial {
        var result = Partial()
        var sourceGroups: [String: [Accessory]] = [:]
        for accessory in source {
            sourceGroups[groupKey(accessory), default: []].append(accessory)
        }
        var targetGroups: [String: [Accessory]] = [:]
        for accessory in target {
            targetGroups[groupKey(accessory), default: []].append(accessory)
        }

        let keys = Set(sourceGroups.keys).union(targetGroups.keys).sorted()
        for key in keys {
            let sourceItems = sourceGroups[key] ?? []
            let targetItems = targetGroups[key] ?? []
            let countDifference = targetItems.count - sourceItems.count
            guard countDifference != 0, let reference = targetItems.first ?? sourceItems.first else {
                continue
            }
            let direction = countDifference > 0 ? "add" : "remove"
            let componentKey: WeightingComponentKey
            switch reference.category {
            case .canisterLight:
                componentKey = .canisterLight
            case .camera:
                componentKey = .camera
            case .other:
                componentKey = .accessory(reference.name)
            }
            result.changed.append(componentKey)
            let label = "\(reference.category.rawValue) \(direction): \(reference.name)"

            if let offset = offsets[componentKey] {
                result.deltas.append(
                    WeightComponentDelta(
                        key: componentKey,
                        label: label,
                        mass: Mass(grams: offset.grams * Int64(countDifference)),
                        source: .userOffset
                    )
                )
                continue
            }

            switch reference.category {
            case .canisterLight:
                if let spec = ManufacturerCanisterLightCatalog.resolve(reference) {
                    result.deltas.append(
                        WeightComponentDelta(
                            key: componentKey,
                            label: label,
                            mass: Mass(grams: spec.buoyancyGrams * Int64(countDifference)),
                            source: .manufacturer
                        )
                    )
                } else {
                    result.unknown.append(componentKey)
                }
            case .camera, .other:
                result.unknown.append(componentKey)
            }
        }
        return result
    }

    private static func groupKey(_ accessory: Accessory) -> String {
        "\(accessory.category.rawValue):\(ManufacturerCylinderCatalog.normalize(accessory.name))"
    }
}
