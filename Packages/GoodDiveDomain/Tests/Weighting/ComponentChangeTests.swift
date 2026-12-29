import Foundation
import Testing
import GoodDiveDomain

private let itemDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeCylinderSet(
    name: String,
    capacityMillilitres: Int64,
    pressureMillibars: Int64,
    preset: CylinderPreset,
    count: CylinderCount = .single
) -> CylinderSet {
    CylinderSet(
        label: name,
        cylinder: Cylinder(
            name: name,
            waterCapacity: Volume(millilitres: capacityMillilitres),
            ratedPressure: Pressure(millibars: pressureMillibars),
            preset: preset
        ),
        count: count,
        valveConfiguration: ValveConfiguration(connection: .din)
    )
}

private let catalinaAL80 = makeCylinderSet(
    name: "Catalina S80",
    capacityMillilitres: 11_100,
    pressureMillibars: 207_000,
    preset: .al80
)
private let pstHP100 = makeCylinderSet(
    name: "PST E7-100",
    capacityMillilitres: 12_730,
    pressureMillibars: 237_000,
    preset: .hp100
)
private let wetsuit = ExposureSuit(kind: .wetsuit, thicknessMillimetres: 5)
private let drysuit = ExposureSuit(
    kind: .drysuit,
    undergarment: Undergarment(name: "Heavyweight", thicknessMillimetres: 250)
)
private let steelRig = Rig(name: "Plate and wing", backplateMaterial: .stainlessSteel, wing: "Eclipse 30")
private let aluRig = Rig(name: "Plate and wing", backplateMaterial: .aluminium, wing: "Eclipse 30")
private let explorer9 = Accessory(
    id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A9")!,
    name: "Halcyon Explorer 9",
    category: .canisterLight
)
private let explorer45 = Accessory(
    id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A4")!,
    name: "Halcyon Explorer 4.5",
    category: .canisterLight
)

private func config(
    id: String = "00000000-0000-0000-0000-000000000001",
    name: String = "Config",
    cylinderSet: CylinderSet? = catalinaAL80,
    exposureSuit: ExposureSuit? = wetsuit,
    rig: Rig? = steelRig,
    accessories: [Accessory] = []
) -> EquipmentConfiguration {
    EquipmentConfiguration(
        id: UUID(uuidString: id)!,
        createdAt: itemDate,
        name: name,
        cylinderSet: cylinderSet,
        exposureSuit: exposureSuit,
        rig: rig,
        accessories: accessories
    )
}

@Suite("Weighting component changes")
struct ComponentChangeTests {
    @Test("identical configurations have no component delta")
    func identicalConfiguration() {
        let analysis = ComponentChangeAnalyzer.analyze(from: config(), to: config())
        #expect(analysis.isIdentical)
        #expect(analysis.isWithheld == false)
        #expect(analysis.deltas.isEmpty)
        #expect(analysis.totalDelta == Mass(grams: 0))

        // Wing/harness names are not weight deltas when the backplate is unchanged.
        let differentWing = config(rig: Rig(name: "Other wing", backplateMaterial: .stainlessSteel, wing: "Eclipse 40"))
        #expect(ComponentChangeAnalyzer.analyze(from: config(), to: differentWing).isIdentical)

        // Duplicate cylinder components within tolerance compare as the same part.
        let nearDuplicateCylinder = makeCylinderSet(
            name: "Catalina S80",
            capacityMillilitres: 11_150,
            pressureMillibars: 207_400,
            preset: .al80
        )
        #expect(
            ComponentChangeAnalyzer.analyze(
                from: config(),
                to: config(cylinderSet: nearDuplicateCylinder)
            ).isIdentical
        )
    }

    @Test("known cylinder swaps use cited manufacturer empty buoyancy")
    func cylinderSwap() {
        let analysis = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(cylinderSet: pstHP100)
        )
        #expect(analysis.unknownComponents.isEmpty)
        #expect(analysis.changedComponents == [.cylinder])
        #expect(analysis.totalDelta == Mass(grams: -2_450))
        #expect(analysis.deltas.first?.source == .manufacturer)

        // Doubles scale the per-cylinder structural buoyancy.
        let singlePst = config(
            cylinderSet: makeCylinderSet(
                name: "PST E7-100", capacityMillilitres: 12_730, pressureMillibars: 237_000, preset: .hp100))
        let doublesPst = config(
            cylinderSet: makeCylinderSet(
                name: "PST E7-100", capacityMillilitres: 12_730, pressureMillibars: 237_000, preset: .hp100,
                count: .doubles))
        #expect(
            ComponentChangeAnalyzer.analyze(from: singlePst, to: doublesPst).totalDelta
                == Mass(grams: -590)
        )

        // Adding/removing a known cylinder is also a known structural change.
        let noCylinder = config(cylinderSet: nil)
        #expect(
            ComponentChangeAnalyzer.analyze(from: noCylinder, to: singlePst).totalDelta
                == Mass(grams: -590)
        )
        #expect(
            ComponentChangeAnalyzer.analyze(from: singlePst, to: noCylinder).totalDelta
                == Mass(grams: 590)
        )
    }

    @Test("known backplate and canister-light changes use manufacturer buoyancy")
    func backplateAndLightDeltas() {
        let aluToSteel = ComponentChangeAnalyzer.analyze(
            from: config(rig: aluRig),
            to: config(rig: steelRig)
        )
        #expect(aluToSteel.changedComponents == [.backplate])
        #expect(aluToSteel.totalDelta == Mass(grams: -1_450))

        let noPlate = config(rig: Rig(name: "Soft BCD", backplateMaterial: nil))
        #expect(
            ComponentChangeAnalyzer.analyze(from: noPlate, to: config(rig: steelRig)).totalDelta
                == Mass(grams: -2_220)
        )

        let addLight = ComponentChangeAnalyzer.analyze(
            from: config(accessories: []),
            to: config(accessories: [explorer9])
        )
        #expect(addLight.changedComponents == [.canisterLight])
        #expect(addLight.totalDelta == Mass(grams: -1_300))

        let removeLight = ComponentChangeAnalyzer.analyze(
            from: config(accessories: [explorer9]),
            to: config(accessories: [])
        )
        #expect(removeLight.totalDelta == Mass(grams: 1_300))

        let swapLight = ComponentChangeAnalyzer.analyze(
            from: config(accessories: [explorer45]),
            to: config(accessories: [explorer9])
        )
        #expect(swapLight.totalDelta == Mass(grams: -500))

        // Same accessory model under a different UUID/order is unchanged.
        let sameLightNewID = Accessory(name: "Halcyon Explorer 9", category: .canisterLight)
        #expect(
            ComponentChangeAnalyzer.analyze(
                from: config(accessories: [explorer9]),
                to: config(accessories: [sameLightNewID])
            ).isIdentical
        )
    }

    @Test("unknown wetsuit, drysuit, undergarment, camera and unspecced cylinder changes withhold")
    func unknownChangesWithhold() {
        let suitChange = ComponentChangeAnalyzer.analyze(
            from: config(exposureSuit: wetsuit),
            to: config(exposureSuit: drysuit)
        )
        #expect(suitChange.isWithheld)
        #expect(suitChange.unknownComponents.contains(.exposureSuit))
        #expect(suitChange.unknownComponents.contains(.undergarment))

        let drysuitA = ExposureSuit(
            kind: .drysuit, undergarment: Undergarment(name: "Light", thicknessMillimetres: 150))
        let drysuitB = ExposureSuit(
            kind: .drysuit, undergarment: Undergarment(name: "Heavy", thicknessMillimetres: 300))
        let undergarmentChange = ComponentChangeAnalyzer.analyze(
            from: config(exposureSuit: drysuitA),
            to: config(exposureSuit: drysuitB)
        )
        #expect(undergarmentChange.unknownComponents == [.undergarment])

        let camera = Accessory(name: "Nauticam NA-A7CII", category: .camera)
        let cameraChange = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(accessories: [camera])
        )
        #expect(cameraChange.unknownComponents == [.camera])
        #expect(cameraChange.isWithheld)

        let unspeccedA = makeCylinderSet(
            name: "Mystery tank",
            capacityMillilitres: 11_000,
            pressureMillibars: 200_000,
            preset: .custom
        )
        let unspeccedB = makeCylinderSet(
            name: "Other mystery tank",
            capacityMillilitres: 11_000,
            pressureMillibars: 200_000,
            preset: .custom
        )
        let unspeccedChange = ComponentChangeAnalyzer.analyze(
            from: config(cylinderSet: unspeccedA),
            to: config(cylinderSet: unspeccedB)
        )
        #expect(unspeccedChange.unknownComponents == [.cylinder])

        // Cited spec with no published empty buoyancy cannot supply a structural delta.
        let lal80 = makeCylinderSet(
            name: "Luxfer LAL80",
            capacityMillilitres: 11_100,
            pressureMillibars: 207_000,
            preset: .al80
        )
        let lal80Change = ComponentChangeAnalyzer.analyze(
            from: config(cylinderSet: catalinaAL80),
            to: config(cylinderSet: lal80)
        )
        #expect(lal80Change.unknownComponents == [.cylinder])
    }

    @Test("user per-component offsets resolve unknown changes or replace known deltas")
    func userComponentOffsets() {
        let camera = Accessory(name: "Nauticam NA-A7CII", category: .camera)
        let cameraChange = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(accessories: [camera]),
            offsets: [.camera: Mass(grams: -300)]
        )
        #expect(cameraChange.isWithheld == false)
        #expect(cameraChange.totalDelta == Mass(grams: -300))
        #expect(cameraChange.deltas.first?.source == .userOffset)

        let suitChange = ComponentChangeAnalyzer.analyze(
            from: config(exposureSuit: wetsuit),
            to: config(exposureSuit: drysuit),
            offsets: [
                .exposureSuit: Mass(grams: -500),
                .undergarment: Mass(grams: -700),
            ]
        )
        #expect(suitChange.isWithheld == false)
        #expect(suitChange.totalDelta == Mass(grams: -1_200))
        #expect(suitChange.deltas.allSatisfy { $0.source == .userOffset })

        let lightOffset = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(accessories: [explorer9]),
            offsets: [.canisterLight: Mass(grams: 250)]
        )
        #expect(lightOffset.totalDelta == Mass(grams: 250))
        #expect(lightOffset.deltas.first?.source == .userOffset)

        let tray = Accessory(name: "GoPro tray", category: .other)
        let trayOffset = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(accessories: [tray]),
            offsets: [.accessory("GoPro tray"): Mass(grams: -120)]
        )
        #expect(trayOffset.totalDelta == Mass(grams: -120))
        #expect(trayOffset.isWithheld == false)
    }

    @Test("known-component offsets, nil cylinders, unspecced tolerance and unknown canister lights")
    func offsetsAndCylinderEdges() {
        let cylinderOffset = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(cylinderSet: pstHP100),
            offsets: [.cylinder: Mass(grams: -100)]
        )
        #expect(cylinderOffset.totalDelta == Mass(grams: -100))
        #expect(cylinderOffset.deltas.first?.source == .userOffset)

        let backplateOffset = ComponentChangeAnalyzer.analyze(
            from: config(rig: aluRig),
            to: config(rig: steelRig),
            offsets: [.backplate: Mass(grams: -50)]
        )
        #expect(backplateOffset.totalDelta == Mass(grams: -50))
        #expect(backplateOffset.deltas.first?.source == .userOffset)

        let noCylinders = ComponentChangeAnalyzer.analyze(
            from: config(cylinderSet: nil),
            to: config(cylinderSet: nil)
        )
        #expect(noCylinders.isIdentical)

        let unspeccedA = makeCylinderSet(
            name: "Mystery tank",
            capacityMillilitres: 11_000,
            pressureMillibars: 200_000,
            preset: .custom
        )
        let unspeccedNear = makeCylinderSet(
            name: "Mystery tank",
            capacityMillilitres: 11_050,
            pressureMillibars: 200_500,
            preset: .custom
        )
        #expect(
            ComponentChangeAnalyzer.analyze(
                from: config(cylinderSet: unspeccedA),
                to: config(cylinderSet: unspeccedNear)
            ).isIdentical
        )
        let unspeccedFarCapacity = makeCylinderSet(
            name: "Mystery tank",
            capacityMillilitres: 11_500,
            pressureMillibars: 200_000,
            preset: .custom
        )
        #expect(
            ComponentChangeAnalyzer.analyze(
                from: config(cylinderSet: unspeccedA),
                to: config(cylinderSet: unspeccedFarCapacity)
            ).unknownComponents == [.cylinder]
        )
        let unspeccedFarPressure = makeCylinderSet(
            name: "Mystery tank",
            capacityMillilitres: 11_000,
            pressureMillibars: 202_000,
            preset: .custom
        )
        #expect(
            ComponentChangeAnalyzer.analyze(
                from: config(cylinderSet: unspeccedA),
                to: config(cylinderSet: unspeccedFarPressure)
            ).unknownComponents == [.cylinder]
        )

        let unknownLight = Accessory(name: "Generic canister", category: .canisterLight)
        let unknownLightAnalysis = ComponentChangeAnalyzer.analyze(
            from: config(),
            to: config(accessories: [unknownLight])
        )
        #expect(unknownLightAnalysis.unknownComponents == [.canisterLight])
        #expect(unknownLightAnalysis.isWithheld)
    }
}
