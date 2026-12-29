import Foundation

/// A cited manufacturer cylinder buoyancy preset. Signs follow the source
/// convention: positive floats, negative sinks in salt water; values are in
/// grams. The exact manufacturer model and its stated accessory configuration
/// are part of the preset.
public struct ManufacturerCylinderSpec: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    public let waterCapacityMillilitres: Int64
    public let servicePressureMillibars: Int64
    public let emptyBuoyancyGrams: Int64?
    public let fullBuoyancyGrams: Int64?
    public let reserve500PsiBuoyancyGrams: Int64?
    public let includedConfiguration: String
    public let source: String
    let aliases: [String]
}

/// Cited cylinder presets from manufacturer datasheets (see weighting
/// fixtures for primary-source URLs). Generic names such as "AL80" or "HP100"
/// deliberately do not resolve; exact manufacturer models are required.
public enum ManufacturerCylinderCatalog {
    public static let all: [ManufacturerCylinderSpec] = [
        ManufacturerCylinderSpec(
            id: "luxfer-s080",
            name: "Luxfer S080",
            waterCapacityMillilitres: 11_100,
            servicePressureMillibars: 207_000,
            emptyBuoyancyGrams: 2_000,
            fullBuoyancyGrams: -640,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "with valve",
            source:
                "Luxfer NA spec sheet rev 19A (XS Scuba reprint, https://scubaboard.com/community/attachments/luxfer-cylinder-spec-sheet-pdf.665275/)",
            aliases: ["Luxfer S080", "Luxfer S80", "S080"]
        ),
        ManufacturerCylinderSpec(
            id: "luxfer-lal80",
            name: "Luxfer LAL80",
            waterCapacityMillilitres: 11_100,
            servicePressureMillibars: 207_000,
            emptyBuoyancyGrams: nil,
            fullBuoyancyGrams: -770,
            reserve500PsiBuoyancyGrams: 1_540,
            includedConfiguration: "with valve",
            source:
                "XS Scuba/Luxfer spec sheet (https://scubaboard.com/community/attachments/luxfer-cylinder-spec-sheet-pdf.665275/)",
            aliases: ["Luxfer LAL80", "LAL80"]
        ),
        ManufacturerCylinderSpec(
            id: "catalina-s80",
            name: "Catalina S80",
            waterCapacityMillilitres: 11_100,
            servicePressureMillibars: 207_000,
            emptyBuoyancyGrams: 1_860,
            fullBuoyancyGrams: -730,
            reserve500PsiBuoyancyGrams: 1_270,
            includedConfiguration: "with valve",
            source:
                "Catalina Cylinders SCUBA specifications (https://www.catalinacylinders.com/wp-content/uploads/2019/04/SCUBA-.-Spec-.-4-10-19color.pdf)",
            aliases: ["Catalina S80", "Catalina AL80"]
        ),
        ManufacturerCylinderSpec(
            id: "catalina-c80",
            name: "Catalina C80",
            waterCapacityMillilitres: 10_300,
            servicePressureMillibars: 228_000,
            emptyBuoyancyGrams: 0,
            fullBuoyancyGrams: -2_630,
            reserve500PsiBuoyancyGrams: -590,
            includedConfiguration: "with valve",
            source:
                "Catalina Cylinders SCUBA specifications (https://www.catalinacylinders.com/wp-content/uploads/2019/04/SCUBA-.-Spec-.-4-10-19color.pdf)",
            aliases: ["Catalina C80", "C80"]
        ),
        ManufacturerCylinderSpec(
            id: "catalina-s63",
            name: "Catalina S63",
            waterCapacityMillilitres: 9_000,
            servicePressureMillibars: 207_000,
            emptyBuoyancyGrams: 820,
            fullBuoyancyGrams: -1_270,
            reserve500PsiBuoyancyGrams: 320,
            includedConfiguration: "with valve",
            source:
                "Catalina Cylinders SCUBA specifications (https://www.catalinacylinders.com/wp-content/uploads/2019/04/SCUBA-.-Spec-.-4-10-19color.pdf)",
            aliases: ["Catalina S63", "S63"]
        ),
        ManufacturerCylinderSpec(
            id: "catalina-s53",
            name: "Catalina S53",
            waterCapacityMillilitres: 7_600,
            servicePressureMillibars: 207_000,
            emptyBuoyancyGrams: 50,
            fullBuoyancyGrams: -1_720,
            reserve500PsiBuoyancyGrams: -360,
            includedConfiguration: "with valve",
            source:
                "Catalina Cylinders SCUBA specifications (https://www.catalinacylinders.com/wp-content/uploads/2019/04/SCUBA-.-Spec-.-4-10-19color.pdf)",
            aliases: ["Catalina S53", "S53"]
        ),
        ManufacturerCylinderSpec(
            id: "worthington-lp85",
            name: "Worthington LP85",
            waterCapacityMillilitres: 12_800,
            servicePressureMillibars: 182_000,
            emptyBuoyancyGrams: -320,
            fullBuoyancyGrams: -3_220,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "with valve",
            source:
                "Worthington Steel specifications (XS Scuba reprint, https://scubaboard.com/community/attachments/worthington_steel_specs-pdf.826256/)",
            aliases: ["Worthington LP85", "LP85"]
        ),
        ManufacturerCylinderSpec(
            id: "worthington-lp95",
            name: "Worthington LP95",
            waterCapacityMillilitres: 14_800,
            servicePressureMillibars: 182_000,
            emptyBuoyancyGrams: -1_360,
            fullBuoyancyGrams: -4_580,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "with valve",
            source:
                "Worthington Steel specifications (XS Scuba reprint, https://scubaboard.com/community/attachments/worthington_steel_specs-pdf.826256/)",
            aliases: ["Worthington LP95", "LP95"]
        ),
        ManufacturerCylinderSpec(
            id: "worthington-lp108",
            name: "Worthington LP108",
            waterCapacityMillilitres: 16_800,
            servicePressureMillibars: 182_000,
            emptyBuoyancyGrams: -1_180,
            fullBuoyancyGrams: -4_850,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "with valve",
            source:
                "Worthington Steel specifications (XS Scuba reprint, https://scubaboard.com/community/attachments/worthington_steel_specs-pdf.826256/)",
            aliases: ["Worthington LP108", "LP108"]
        ),
        ManufacturerCylinderSpec(
            id: "worthington-x7-100",
            name: "Worthington X7-100",
            waterCapacityMillilitres: 12_200,
            servicePressureMillibars: 237_000,
            emptyBuoyancyGrams: -1_130,
            fullBuoyancyGrams: -4_540,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "with valve",
            source:
                "Worthington Steel specifications (XS Scuba reprint, https://scubaboard.com/community/attachments/worthington_steel_specs-pdf.826256/)",
            aliases: ["Worthington X7-100", "X7-100"]
        ),
        ManufacturerCylinderSpec(
            id: "blue-steel-l85",
            name: "Blue Steel/Faber L85",
            waterCapacityMillilitres: 13_000,
            servicePressureMillibars: 182_000,
            emptyBuoyancyGrams: 1_050,
            fullBuoyancyGrams: -1_720,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "tank only (no valve or boot)",
            source:
                "Blue Steel 2025 specification (https://bluesteelscuba.com/wp-content/uploads/2025/09/Blue-Steel-Faber-Steel-Cylinder-Specifications-2025.pdf)",
            aliases: ["Blue Steel/Faber L85", "Blue Steel L85", "Faber L85", "L85"]
        ),
        ManufacturerCylinderSpec(
            id: "blue-steel-fx100",
            name: "Blue Steel/Faber FX100",
            waterCapacityMillilitres: 12_900,
            servicePressureMillibars: 237_000,
            emptyBuoyancyGrams: -270,
            fullBuoyancyGrams: -3_810,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "tank only (no valve or boot)",
            source:
                "Blue Steel 2025 specification (https://bluesteelscuba.com/wp-content/uploads/2025/09/Blue-Steel-Faber-Steel-Cylinder-Specifications-2025.pdf)",
            aliases: ["Blue Steel/Faber FX100", "Blue Steel FX100", "Faber FX100", "FX100"]
        ),
        ManufacturerCylinderSpec(
            id: "pst-e7-100",
            name: "PST E7-100 (HP100)",
            waterCapacityMillilitres: 12_730,
            servicePressureMillibars: 237_000,
            emptyBuoyancyGrams: -590,
            fullBuoyancyGrams: -3_990,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "cylinder + valve + boot",
            source:
                "PST Scuba 2007 product specifications (http://diver.net/chris/PST_Scuba_2007_Product_Specifications.pdf)",
            aliases: ["PST E7-100 (HP100)", "PST E7-100", "E7-100", "PST HP100", "HP100"]
        ),
        ManufacturerCylinderSpec(
            id: "pst-e8-130",
            name: "PST E8-130 (LP104)",
            waterCapacityMillilitres: 16_600,
            servicePressureMillibars: 237_000,
            emptyBuoyancyGrams: -2_180,
            fullBuoyancyGrams: -6_620,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "cylinder + valve + boot",
            source:
                "PST Scuba 2007 product specifications (http://diver.net/chris/PST_Scuba_2007_Product_Specifications.pdf)",
            aliases: ["PST E8-130 (LP104)", "PST E8-130", "E8-130", "LP104"]
        ),
        ManufacturerCylinderSpec(
            id: "pst-lp80",
            name: "PST LP-80",
            waterCapacityMillilitres: 12_860,
            servicePressureMillibars: 182_000,
            emptyBuoyancyGrams: -450,
            fullBuoyancyGrams: -3_180,
            reserve500PsiBuoyancyGrams: nil,
            includedConfiguration: "cylinder + valve + boot",
            source:
                "PST Scuba 2007 product specifications (http://diver.net/chris/PST_Scuba_2007_Product_Specifications.pdf)",
            aliases: ["PST LP-80", "PST LP80"]
        ),
    ]

    /// Resolves an exact manufacturer part by name + capacity/pressure within
    /// tolerance. Any unknown or generic cylinder returns nil.
    public static func resolve(_ cylinder: Cylinder) -> ManufacturerCylinderSpec? {
        let name = normalize(cylinder.name)
        guard let spec = all.first(where: { $0.aliases.contains(where: { normalize($0) == name }) }) else {
            return nil
        }
        let capacityDifference = abs(cylinder.waterCapacity.millilitres - spec.waterCapacityMillilitres)
        let pressureDifference = abs(cylinder.ratedPressure.millibars - spec.servicePressureMillibars)
        guard capacityDifference <= WeightingConstants.capacityToleranceMillilitres,
            pressureDifference <= WeightingConstants.pressureToleranceMillibars
        else {
            return nil
        }
        return spec
    }

    /// Resolves the cylinder component of a cylinder set.
    public static func resolve(_ cylinderSet: CylinderSet) -> ManufacturerCylinderSpec? {
        resolve(cylinderSet.cylinder)
    }

    static func normalize(_ value: String) -> String {
        String(value.lowercased().filter { $0.isLetter || $0.isNumber })
    }
}

/// A cited Halcyon backplate preset; negative grams sink in salt water.
public struct ManufacturerBackplateSpec: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    public let material: BackplateMaterial
    public let size: String
    public let buoyancyGrams: Int64
    public let source: String
}

public enum ManufacturerBackplateCatalog {
    public static let all: [ManufacturerBackplateSpec] = [
        ManufacturerBackplateSpec(
            id: "halcyon-steel-standard",
            name: "Halcyon stainless steel backplate, standard",
            material: .stainlessSteel,
            size: "standard",
            buoyancyGrams: -2_220,
            source: "Halcyon official product page (https://www.halcyon.net/products/halcyon-stainless-steel-backplate)"
        ),
        ManufacturerBackplateSpec(
            id: "halcyon-steel-small",
            name: "Halcyon stainless steel backplate, small",
            material: .stainlessSteel,
            size: "small",
            buoyancyGrams: -1_830,
            source: "Halcyon official product page (https://www.halcyon.net/products/halcyon-stainless-steel-backplate)"
        ),
        ManufacturerBackplateSpec(
            id: "halcyon-steel-long",
            name: "Halcyon stainless steel backplate, long",
            material: .stainlessSteel,
            size: "long",
            buoyancyGrams: -2_520,
            source: "Halcyon official product page (https://www.halcyon.net/products/halcyon-stainless-steel-backplate)"
        ),
        ManufacturerBackplateSpec(
            id: "halcyon-aluminium-standard",
            name: "Halcyon aluminium backplate, standard",
            material: .aluminium,
            size: "standard",
            buoyancyGrams: -770,
            source: "Halcyon official product page (https://www.halcyon.net/products/halcyon-aluminum-backplate)"
        ),
        ManufacturerBackplateSpec(
            id: "halcyon-aluminium-small",
            name: "Halcyon aluminium backplate, small",
            material: .aluminium,
            size: "small",
            buoyancyGrams: -610,
            source: "Halcyon official product page (https://www.halcyon.net/products/halcyon-aluminum-backplate)"
        ),
        ManufacturerBackplateSpec(
            id: "halcyon-aluminium-long",
            name: "Halcyon aluminium backplate, long",
            material: .aluminium,
            size: "long",
            buoyancyGrams: -870,
            source: "Halcyon official product page (https://www.halcyon.net/products/halcyon-aluminum-backplate)"
        ),
    ]

    public static func resolve(material: BackplateMaterial?) -> ManufacturerBackplateSpec? {
        guard let material else { return nil }
        return all.first { $0.material == material && $0.size == "standard" }
    }

    public static func resolve(rig: Rig?) -> ManufacturerBackplateSpec? {
        resolve(material: rig?.backplateMaterial)
    }
}

/// A cited Halcyon canister-light preset; negative grams sink in salt water.
public struct ManufacturerCanisterLightSpec: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let name: String
    public let weightGrams: Int64
    public let buoyancyGrams: Int64
    public let source: String
    let aliases: [String]
}

public enum ManufacturerCanisterLightCatalog {
    public static let all: [ManufacturerCanisterLightSpec] = [
        ManufacturerCanisterLightSpec(
            id: "halcyon-explorer-4-5",
            name: "Halcyon Explorer 4.5",
            weightGrams: 1_800,
            buoyancyGrams: -800,
            source: "Halcyon HID & Halogen Primary Light Owner's Manual (2008), cited in weighting fact sheet §5.4",
            aliases: ["Halcyon Explorer 4.5", "Explorer 4.5"]
        ),
        ManufacturerCanisterLightSpec(
            id: "halcyon-explorer-9",
            name: "Halcyon Explorer 9",
            weightGrams: 2_600,
            buoyancyGrams: -1_300,
            source:
                "Halcyon HID & Halogen Primary Light Owner's Manual (2008) and NiMH canister product page (https://www.halcyon.net/products/halcyon-nimh-canister)",
            aliases: ["Halcyon Explorer 9", "Explorer 9"]
        ),
        ManufacturerCanisterLightSpec(
            id: "halcyon-explorer-13-5",
            name: "Halcyon Explorer 13.5",
            weightGrams: 3_500,
            buoyancyGrams: -1_500,
            source:
                "Halcyon HID & Halogen Primary Light Owner's Manual (2008) and NiMH canister product page (https://www.halcyon.net/products/halcyon-nimh-canister)",
            aliases: ["Halcyon Explorer 13.5", "Explorer 13.5"]
        ),
        ManufacturerCanisterLightSpec(
            id: "halcyon-apollo-13-5",
            name: "Halcyon Apollo 13.5",
            weightGrams: 3_500,
            buoyancyGrams: -1_500,
            source: "Halcyon Apollo manual (2008), cited in weighting fact sheet §5.4",
            aliases: ["Halcyon Apollo 13.5", "Apollo 13.5"]
        ),
        ManufacturerCanisterLightSpec(
            id: "halcyon-proteus-6",
            name: "Halcyon Proteus 6",
            weightGrams: 4_500,
            buoyancyGrams: -1_400,
            source: "Halcyon HID & Halogen Primary Light Owner's Manual (2008), cited in weighting fact sheet §5.4",
            aliases: ["Halcyon Proteus 6", "Proteus 6"]
        ),
    ]

    public static func resolve(_ accessory: Accessory) -> ManufacturerCanisterLightSpec? {
        guard accessory.category == .canisterLight else { return nil }
        let name = ManufacturerCylinderCatalog.normalize(accessory.name)
        return all.first { spec in
            spec.aliases.contains { ManufacturerCylinderCatalog.normalize($0) == name }
        }
    }
}
