import Foundation
import Testing
import GoodDiveDomain

@Suite("Weighting manufacturer component catalog")
struct ComponentCatalogTests {
    @Test("cylinder presets resolve exact manufacturer specs, not generic size names")
    func cylinderCatalog() {
        #expect(ManufacturerCylinderCatalog.all.count >= 12)
        let catalina = Cylinder(
            name: "Catalina S80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: Pressure(millibars: 207_000),
            preset: .al80
        )
        let catalinaSpec = ManufacturerCylinderCatalog.resolve(catalina)
        #expect(catalinaSpec?.id == "catalina-s80")
        #expect(catalinaSpec?.emptyBuoyancyGrams == 1_860)
        #expect(catalinaSpec?.fullBuoyancyGrams == -730)

        let pst = Cylinder(
            name: "PST E7-100",
            waterCapacity: Volume(millilitres: 12_730),
            ratedPressure: Pressure(millibars: 237_000),
            preset: .hp100
        )
        let pstSpec = ManufacturerCylinderCatalog.resolve(pst)
        #expect(pstSpec?.id == "pst-e7-100")
        #expect(pstSpec?.emptyBuoyancyGrams == -590)
        #expect(pstSpec?.fullBuoyancyGrams == -3_990)

        let pstAlias = Cylinder(
            name: "PST E7-100 (HP100)",
            waterCapacity: Volume(millilitres: 12_730),
            ratedPressure: Pressure(millibars: 237_000),
            preset: .hp100
        )
        #expect(ManufacturerCylinderCatalog.resolve(pstAlias)?.id == "pst-e7-100")

        // Unspecced / ambiguous cylinder names never match a manufacturer spec.
        let unspecced = Cylinder(
            name: "AL80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: Pressure(millibars: 207_000),
            preset: .al80
        )
        #expect(ManufacturerCylinderCatalog.resolve(unspecced) == nil)

        // A matching name with out-of-tolerance capacity is not the same part.
        let wrongCapacity = Cylinder(
            name: "Catalina S80",
            waterCapacity: Volume(millilitres: 13_000),
            ratedPressure: Pressure(millibars: 207_000),
            preset: .al80
        )
        #expect(ManufacturerCylinderCatalog.resolve(wrongCapacity) == nil)

        // LAL80 publishes full buoyancy only; structural empty remains unresolved.
        let lal80 = Cylinder(
            name: "Luxfer LAL80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: Pressure(millibars: 207_000),
            preset: .al80
        )
        let lal80Spec = ManufacturerCylinderCatalog.resolve(lal80)
        #expect(lal80Spec?.id == "luxfer-lal80")
        #expect(lal80Spec?.emptyBuoyancyGrams == nil)
        #expect(lal80Spec?.fullBuoyancyGrams == -770)
        #expect(lal80Spec?.reserve500PsiBuoyancyGrams == 1_540)
    }

    @Test("backplate presets use Halcyon official weights as in-water negative buoyancy")
    func backplateCatalog() {
        #expect(ManufacturerBackplateCatalog.all.count == 6)
        let standardSteel = ManufacturerBackplateCatalog.resolve(material: .stainlessSteel)
        #expect(standardSteel?.id == "halcyon-steel-standard")
        #expect(standardSteel?.buoyancyGrams == -2_220)
        let standardAlu = ManufacturerBackplateCatalog.resolve(material: .aluminium)
        #expect(standardAlu?.id == "halcyon-aluminium-standard")
        #expect(standardAlu?.buoyancyGrams == -770)

        let steel = BackplateMaterial.stainlessSteel
        let alu = BackplateMaterial.aluminium
        let rig = Rig(name: "Plate and wing", backplateMaterial: steel, wing: "Eclipse 30", harness: "DIR")
        #expect(ManufacturerBackplateCatalog.resolve(rig: rig)?.id == "halcyon-steel-standard")
        #expect(
            ManufacturerBackplateCatalog.resolve(rig: Rig(backplateMaterial: alu))?.id == "halcyon-aluminium-standard")
        #expect(ManufacturerBackplateCatalog.resolve(rig: nil) == nil)
        #expect(ManufacturerBackplateCatalog.resolve(rig: Rig(name: "Soft BCD", backplateMaterial: nil)) == nil)
    }

    @Test("canister light presets resolve exact Halcyon models; cameras are unspecced")
    func canisterLightCatalog() {
        #expect(ManufacturerCanisterLightCatalog.all.count == 5)
        let explorer9 = Accessory(name: "Halcyon Explorer 9", category: .canisterLight)
        let spec = ManufacturerCanisterLightCatalog.resolve(explorer9)
        #expect(spec?.id == "halcyon-explorer-9")
        #expect(spec?.buoyancyGrams == -1_300)
        #expect(spec?.weightGrams == 2_600)
        let explorer45 = Accessory(name: "Halcyon Explorer 4.5", category: .canisterLight)
        #expect(ManufacturerCanisterLightCatalog.resolve(explorer45)?.buoyancyGrams == -800)
        let apollo = Accessory(name: "Halcyon Apollo 13.5", category: .canisterLight)
        #expect(ManufacturerCanisterLightCatalog.resolve(apollo)?.buoyancyGrams == -1_500)
        let proteus = Accessory(name: "Halcyon Proteus 6", category: .canisterLight)
        #expect(ManufacturerCanisterLightCatalog.resolve(proteus)?.buoyancyGrams == -1_400)

        let unspeccedLight = Accessory(name: "Canister light", category: .canisterLight)
        #expect(ManufacturerCanisterLightCatalog.resolve(unspeccedLight) == nil)
        let camera = Accessory(name: "Halcyon Explorer 9", category: .camera)
        #expect(ManufacturerCanisterLightCatalog.resolve(camera) == nil)
    }
}
