import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Gas plan cylinder-set catalog")
struct GasPlanCylinderCatalogTests {
    @Test("metric options use the D12 (24 L) · 200 bar label style and default to D12")
    func metricCatalog() {
        let options = GasPlanCylinderCatalog.options(for: .metric)

        let d12 = options.first { $0.preset == .twelveLitre && $0.count == .doubles }
        #expect(d12?.name == "D12 (24 L)")
        #expect(d12?.pickerLabel == "D12 (24 L) · 200 bar")
        #expect(d12?.ratedFillText == "200 bar")
        #expect(GasPlanCylinderCatalog.defaultOptionID(for: .metric) == d12?.id)

        let twelve = options.first { $0.preset == .twelveLitre && $0.count == .single }
        #expect(twelve?.pickerLabel == "12 L · 200 bar")

        let double15 = options.first { $0.preset == .fifteenLitre && $0.count == .doubles }
        #expect(double15?.pickerLabel == "D15 (30 L) · 200 bar")
    }

    @Test("imperial options use psi ratings and default to single AL80")
    func imperialCatalog() {
        let options = GasPlanCylinderCatalog.options(for: .imperial)

        let al80 = options.first { $0.preset == .al80 && $0.count == .single }
        #expect(al80?.pickerLabel == "AL80 (80 ft³) · 3000 psi")
        #expect(al80?.ratedFillText == "3000 psi")
        #expect(GasPlanCylinderCatalog.defaultOptionID(for: .imperial) == al80?.id)

        let d80 = options.first { $0.preset == .al80 && $0.count == .doubles }
        #expect(d80?.pickerLabel == "D80 (160 ft³) · 3000 psi")

        let hp100 = options.first { $0.preset == .hp100 && $0.count == .doubles }
        #expect(hp100?.pickerLabel == "DHP100 (200 ft³) · 3442 psi")
    }

    @Test("initial option honours an explicit default and falls back to the unit default for legacy installs")
    func initialOptionID() {
        let metricOptions = GasPlanCylinderCatalog.options(for: .metric)
        #expect(
            GasPlanCylinderCatalog.initialOptionID(
                for: .metric,
                options: metricOptions,
                defaultCylinder: nil
            ) == GasPlanCylinderCatalog.defaultOptionID(for: .metric)
        )
        #expect(
            GasPlanCylinderCatalog.initialOptionID(
                for: .metric,
                options: metricOptions,
                defaultCylinder: .fallback
            ) == "twelveLitre-1"
        )
        #expect(
            GasPlanCylinderCatalog.initialOptionID(
                for: .metric,
                options: metricOptions,
                defaultCylinder: DefaultCylinder(preset: .hp100, count: .single)
            ) == "hp100-1"
        )
        #expect(
            GasPlanCylinderCatalog.initialOptionID(
                for: .metric,
                options: metricOptions,
                defaultCylinder: DefaultCylinder(preset: .lp85, count: .single)
            ) == GasPlanCylinderCatalog.defaultOptionID(for: .metric)
        )

        let imperialOptions = GasPlanCylinderCatalog.options(for: .imperial)
        #expect(
            GasPlanCylinderCatalog.initialOptionID(
                for: .imperial,
                options: imperialOptions,
                defaultCylinder: DefaultCylinder(preset: .lp104, count: .doubles)
            ) == "lp104-2"
        )
    }

    @Test("catalog ids are unique and options expose a cylinder set labelled with the option name")
    func uniqueOptions() throws {
        for unitSystem in UnitSystem.allCases {
            let options = GasPlanCylinderCatalog.options(for: unitSystem)
            #expect(options.count >= 8)
            #expect(Set(options.map(\.id)).count == options.count)
            #expect(options.allSatisfy { $0.unitSystem == unitSystem })

            let option = try #require(options.first)
            let cylinderSet = option.cylinderSet
            #expect(cylinderSet.label == option.name)
            #expect(cylinderSet.count == option.count)
            #expect(cylinderSet.cylinder.preset == option.preset)
        }
    }
}
