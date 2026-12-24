import Foundation
import Testing
import GoodDiveDomain

@Suite("Gas mixes and GUE standard gases")
struct StandardGasTests {
    @Test("gas-mix presets include NX32, Triox 30/30, 21/35, trimix and deco mixes; EAN36 is not a GUE standard")
    func presets() {
        #expect(GasMixCatalog.definitions.count == 9)
        #expect(GasMixCatalog.defaultRecreationalPreset == .nx32)

        let nx32 = GasMixCatalog.mix(for: .nx32)
        #expect(nx32?.oxygenPercent == Decimal(32))
        #expect(nx32?.heliumPercent == Decimal(0))
        #expect(nx32?.preset == .nx32)

        let triox3030 = GasMixCatalog.mix(for: .triox30_30)
        #expect(triox3030?.oxygenPercent == Decimal(30))
        #expect(triox3030?.heliumPercent == Decimal(30))
        #expect(triox3030?.isTriox == true)
        #expect(GasMixCatalog.definition(for: .triox30_30)?.category == .triox)

        let triox2135 = GasMixCatalog.mix(for: .normoxicTriox21_35)
        #expect(triox2135?.oxygenPercent == Decimal(21))
        #expect(triox2135?.heliumPercent == Decimal(35))
        #expect(triox2135?.isTriox == true)
        #expect(GasMixCatalog.definition(for: .normoxicTriox21_35)?.category == .triox)
        #expect(GasMixCatalog.definition(for: .normoxicTriox21_35)?.name.contains("Triox") == true)

        #expect(GasMixCatalog.mix(for: .mix18_45)?.isTriox == false)
        #expect(GasMixCatalog.mix(for: .mix15_55)?.heliumPercent == Decimal(55))
        #expect(GasMixCatalog.mix(for: .mix12_65)?.heliumPercent == Decimal(65))
        #expect(GasMixCatalog.mix(for: .air)?.oxygenPercent == Decimal(21))
        #expect(GasMixCatalog.mix(for: .deco50)?.oxygenPercent == Decimal(50))
        #expect(GasMixCatalog.mix(for: .oxygen)?.oxygenPercent == Decimal(100))
        #expect(GasMixCatalog.mix(for: .custom) == nil)

        let ean36 = GasMix(oxygenPercent: 36, heliumPercent: 0)
        #expect(GasMixCatalog.preset(matching: ean36) == .custom)
        #expect(GasMixCatalog.definition(for: .custom) == nil)
        #expect(GasMixCatalog.definitions.allSatisfy { $0.mix != ean36 })

        #expect(GasMixCatalog.preset(matching: GasMix(oxygenPercent: 32, heliumPercent: 0)) == .nx32)
        #expect(GasMix(oxygenPercent: 21, heliumPercent: 35).isTriox)
        #expect(!GasMix(oxygenPercent: 20, heliumPercent: 35).isTriox)
        #expect(!GasMix(oxygenPercent: 30, heliumPercent: 0).isTriox)
    }

    @Test("GUE 2021 standard-gas reference table has the five depth rows, pO2 and END values")
    func standardGasTable() {
        let rows = GUEStandardGases.table2021
        #expect(rows.count == 5)

        #expect(rows[0].minimumDepthMetres == 0 && rows[0].maximumDepthMetres == 30)
        #expect(rows[0].minimumDepthFeet == 0 && rows[0].maximumDepthFeet == 100)
        #expect(rows[0].mix.oxygenPercent == Decimal(32) && rows[0].mix.heliumPercent == Decimal(0))
        #expect(rows[0].maximumPO2Bar == Decimal(string: "1.28")!)
        #expect(rows[0].endMetres == 30 && rows[0].endFeet == 100)
        #expect(rows[0].category == .recreational)

        #expect(rows[1].minimumDepthMetres == 30 && rows[1].maximumDepthMetres == 45)
        #expect(rows[1].minimumDepthFeet == 100 && rows[1].maximumDepthFeet == 150)
        #expect(rows[1].mix.oxygenPercent == Decimal(21) && rows[1].mix.heliumPercent == Decimal(35))
        #expect(rows[1].maximumPO2Bar == Decimal(string: "1.15")!)
        #expect(rows[1].endMetres == 27 && rows[1].endFeet == 90)
        #expect(rows[1].category == .triox)
        #expect(rows[1].mix.isTriox)

        #expect(rows[2].mix.oxygenPercent == Decimal(18) && rows[2].mix.heliumPercent == Decimal(45))
        #expect(rows[2].maximumPO2Bar == Decimal(string: "1.26")!)
        #expect(rows[2].endMetres == 28 && rows[2].endFeet == 85)

        #expect(rows[3].mix.oxygenPercent == Decimal(15) && rows[3].mix.heliumPercent == Decimal(55))
        #expect(rows[3].maximumPO2Bar == Decimal(string: "1.27")!)
        #expect(rows[3].endMetres == 22 && rows[3].endFeet == 73)

        #expect(rows[4].minimumDepthMetres == 75 && rows[4].maximumDepthMetres == 92)
        #expect(rows[4].minimumDepthFeet == 250 && rows[4].maximumDepthFeet == 300)
        #expect(rows[4].mix.oxygenPercent == Decimal(12) && rows[4].mix.heliumPercent == Decimal(65))
        #expect(rows[4].maximumPO2Bar == Decimal(string: "1.22")!)
        #expect(rows[4].endMetres == 20 && rows[4].endFeet == 64)

        #expect(rows.allSatisfy { $0.mix.oxygenPercent != Decimal(36) })
    }
}
