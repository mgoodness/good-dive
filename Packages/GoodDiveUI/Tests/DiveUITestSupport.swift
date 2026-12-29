import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI
#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
#endif

let diveUITestReference = Date(timeIntervalSince1970: 1_800_000_000)

func diveUITestUTC() -> TimeZone {
    TimeZone(secondsFromGMT: 0)!
}

func diveUITestCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = diveUITestUTC()
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
}

func diveUITestLocale() -> Locale {
    Locale(identifier: "en_US_POSIX")
}

@MainActor
func diveDetailContent(_ model: DiveDetailViewModel) throws -> DiveDetailPresentation {
    try #require(model.state.content)
}

func diveUITestDrysuitConfiguration(
    id: UUID = UUID(),
    createdAt: Date = Date(timeIntervalSince1970: 0)
) -> EquipmentConfiguration {
    EquipmentConfiguration(
        id: id,
        createdAt: createdAt,
        name: "D12 · Drysuit",
        cylinderSet: CylinderSet(
            cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
            count: .doubles,
            valveConfiguration: ValveConfiguration(connection: .din)
        ),
        exposureSuit: ExposureSuit(kind: .drysuit),
        rig: Rig(backplateMaterial: .stainlessSteel)
    )
}

func diveUITestGasSupplyDraft() -> DiveGasSupplyDraft {
    DiveGasSupplyDraft(
        id: UUID(),
        name: "12 L",
        preset: .twelveLitre,
        waterCapacityText: "12",
        ratedPressureText: "200",
        count: .single
    )
}

#if os(macOS)
/// Source-level access for the claims a headless render cannot make.
///
/// `ImageRenderer` draws only what SwiftUI lays out for it, so a `.menu`
/// `Picker`'s options (laid out while the menu is open) and its
/// `.accessibilityIdentifier` (SwiftUI builds no accessibility tree without an
/// accessibility client) are outside a render test's reach. The identifier in
/// the view source is then where a render test pins a picker's identity; see
/// `docs/testing/README.md`.
enum GoodDiveUISource {
    /// The source text of a view under `Sources/GoodDiveUI`.
    static func text(_ relativePath: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // GoodDiveUI package
            .appendingPathComponent("Sources/GoodDiveUI")
            .appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// True when `relativePath` attaches `identifier` to a `Picker` declaration
    /// in that view.
    static func picker(_ relativePath: String, declares identifier: String) throws -> Bool {
        picker(declares: identifier, in: try text(relativePath))
    }

    static func picker(declares identifier: String, in source: String) -> Bool {
        let marker = ".accessibilityIdentifier(\"\(identifier)\")"
        var searchStart = source.startIndex
        while let declaration = source.range(of: "Picker(", range: searchStart..<source.endIndex) {
            let argumentsStart = source.index(declaration.lowerBound, offsetBy: "Picker".count)
            guard let end = modifierChainEnd(after: argumentsStart, in: source) else {
                return false
            }
            if source[declaration.lowerBound..<end].contains(marker) { return true }
            searchStart = end
        }
        return false
    }

    /// The end of a `Picker(` declaration: its balanced arguments and trailing
    /// closure, plus the single-line `.modifier(...)` lines that follow it.
    private static func modifierChainEnd(
        after start: String.Index,
        in source: String
    ) -> String.Index? {
        guard let argumentsEnd = balancedEnd(from: start, in: source) else { return nil }
        var cursor = argumentsEnd
        if let next = firstNonWhitespace(from: cursor, in: source), source[next] == "{" {
            guard let closureEnd = balancedEnd(from: next, in: source) else { return nil }
            cursor = closureEnd
        }
        while cursor < source.endIndex {
            if source[cursor] == "\n" {
                cursor = source.index(after: cursor)
                continue
            }
            let lineEnd = source[cursor...].firstIndex(of: "\n") ?? source.endIndex
            let line = source[cursor..<lineEnd]
            guard line.trimmingCharacters(in: .whitespaces).hasPrefix(".") else { break }
            cursor = lineEnd < source.endIndex ? source.index(after: lineEnd) : lineEnd
        }
        return cursor
    }

    /// The index just after the bracket that closes the one at `start`,
    /// counting `(`/`{` and `)`/`}` together.
    private static func balancedEnd(
        from start: String.Index,
        in source: String
    ) -> String.Index? {
        var depth = 0
        var index = start
        while index < source.endIndex {
            switch source[index] {
            case "(", "{":
                depth += 1
            case ")", "}":
                depth -= 1
            default:
                break
            }
            if depth == 0 { return source.index(after: index) }
            index = source.index(after: index)
        }
        return nil
    }

    private static func firstNonWhitespace(
        from start: String.Index,
        in source: String
    ) -> String.Index? {
        var index = start
        while index < source.endIndex, source[index].isWhitespace {
            index = source.index(after: index)
        }
        return index < source.endIndex ? index : nil
    }
}

@MainActor
func dialogHost<Content: View>(_ dialog: Content) -> NSSize {
    let hosting = NSHostingView(rootView: dialog)
    hosting.layoutSubtreeIfNeeded()
    return hosting.fittingSize
}

/// Renders `view` to a PDF and returns its extracted text.
///
/// `ImageRenderer` can produce an empty first frame for views that contain a
/// `ProgressView` (observed on the macOS CI runner), so an empty result is
/// retried with a fresh renderer before giving up.
@MainActor
func renderedPDFText<Content: View>(
    _ view: Content,
    size: CGSize,
    attempts: Int = 5
) -> String {
    var text = ""
    for _ in 0..<attempts {
        text = renderPDFTextOnce(view, size: size)
        if !text.isEmpty { break }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    return text
}

@MainActor
private func renderPDFTextOnce<Content: View>(_ view: Content, size: CGSize) -> String {
    let renderer = ImageRenderer(content: view)
    let data = NSMutableData()
    var mediaBox = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data as CFMutableData),
          let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
    else { return "" }
    renderer.render { _, render in
        context.beginPDFPage(nil)
        render(context)
        context.endPDFPage()
        context.closePDF()
    }
    return PDFDocument(data: data as Data)?.string ?? ""
}
#endif

func diveUITestDate(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    _ hour: Int = 0,
    _ minute: Int = 0,
    _ second: Int = 0
) -> Date {
    let components = DateComponents(
        year: year,
        month: month,
        day: day,
        hour: hour,
        minute: minute,
        second: second
    )
    return diveUITestCalendar().date(from: components)!
}

func diveUITestSample(
    _ seconds: Int64,
    depthMetres: Decimal,
    pressure: Decimal? = nil,
    gap: PressureGapReason? = nil,
    temperatureCelsius: Decimal? = nil,
    tankSlot: TankSlot = .t1
) -> DiveSample {
    var tanks: [GasSupplyPressureSample] = []
    if let gap {
        tanks.append(GasSupplyPressureSample(tankSlot: tankSlot, reading: .gap(gap)))
    } else if let pressure {
        tanks.append(
            GasSupplyPressureSample(
                tankSlot: tankSlot,
                reading: .pressure(
                    UnitConversion.pressure(pressure, in: .bar),
                    battery: .normal
                )
            )
        )
    }
    return DiveSample(
        timeMilliseconds: seconds * 1_000,
        depth: UnitConversion.depth(depthMetres, in: .metres),
        temperature: temperatureCelsius.map {
            UnitConversion.temperature($0, in: .celsius)
        },
        gasSupplyPressures: tanks
    )
}

func diveUITestDive(
    id: UUID = UUID(),
    name: String? = nil,
    diveNumber: Int? = nil,
    siteName: String? = nil,
    teammateNames: [String] = [],
    labelNames: [String] = [],
    startDateTime: LocalDateTime? = nil,
    notes: String? = nil,
    entry: Entry? = nil,
    conditions: DiveConditions = DiveConditions(),
    identityKind: DiveIdentityKind = .manual,
    sourceRecordIDs: [UUID] = [],
    equipmentConfigurationID: UUID? = nil,
    weightCheckID: UUID? = nil,
    waterType: WaterType? = nil,
    createdAt: Date = diveUITestReference
) -> Dive {
    _ = siteName
    _ = teammateNames
    _ = labelNames
    return Dive(
        id: id,
        identityKind: identityKind,
        sourceRecordIDs: sourceRecordIDs,
        createdAt: createdAt,
        startDateTime: startDateTime,
        unitSystem: .metric,
        waterType: waterType,
        name: name,
        diveNumber: diveNumber,
        notes: notes,
        conditions: conditions,
        entry: entry,
        equipmentConfigurationID: equipmentConfigurationID,
        weightCheckID: weightCheckID
    )
}

struct DiveUITestImported {
    let bundle: SourceRecordBundle
    let diveID: UUID
    let sourceID: UUID
    let supplyID: UUID

    var dive: Dive { bundle.dive }
    var record: SourceRecord { bundle.sourceRecord }
    var supply: GasSupply { bundle.gasSupplies[0] }
}

func diveUITestBundle(
    fingerprint: UInt32,
    start: Date,
    samples: [DiveSample],
    dive: Dive? = nil,
    deviceDuration: Int? = 600,
    deviceMaxDepthMetres: Decimal? = 20,
    sourceDiveNumber: Int? = nil,
    pressureGaps: [PressureGap] = [],
    serial: DiveComputerSerial = DiveComputerSerial("00000000")
) throws -> DiveUITestImported {
    let fp = PNFFingerprint(rawValue: fingerprint)
    let identity = SourceRecordIdentity(computerSerial: serial, fingerprint: fp)
    let recordID = identity.deterministicUUID
    let record = SourceRecord(
        computerSerial: serial,
        fingerprint: fp,
        rawPNF: Data([0x10, 0x01, 0x02, 0x03]),
        createdAt: start,
        startDateTime: LocalDateTime(storedWallClock: start),
        modelCode: 13,
        firmwareVersion: "V105",
        firmwareNumber: 105,
        logversion: 17,
        sampleIntervalMilliseconds: 10_000,
        sourceUnitSystem: .metric,
        densityKilogramsPerCubicMetre: 1_020,
        deviceDuration: deviceDuration.map { DeviceDuration(seconds: $0) },
        deviceMaxDepth: deviceMaxDepthMetres.map {
            UnitConversion.depth($0, in: .metres)
        },
        deviceAverageDepth: nil,
        diveNumber: sourceDiveNumber,
        sampleCount: samples.count
    )
    var resolvedDive = dive ?? Dive(
        id: recordID,
        identityKind: .computerSource,
        sourceRecordIDs: [recordID],
        createdAt: start,
        startDateTime: LocalDateTime(storedWallClock: start),
        unitSystem: .metric,
        waterType: .en13319
    )
    if resolvedDive.sourceRecordIDs.isEmpty {
        resolvedDive.sourceRecordIDs = [recordID]
    }
    let chunks = try SampleSeriesCodec.encode(samples, sourceRecordID: recordID)
    let supplyID = DeterministicUUID.gasSupply(sourceRecordID: recordID, tankIndex: 0)
    let supply = GasSupply(
        id: supplyID,
        diveID: resolvedDive.id,
        sourceRecordID: recordID,
        role: .primary,
        gasMix: GasMix(oxygenPercent: 32, heliumPercent: 0, preset: .nx32),
        cylinderSet: CylinderSet(
            cylinder: CylinderPresetCatalog.cylinder(for: .twelveLitre),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        ),
        createdAt: start
    )
    let gaps = pressureGaps.map { gap in
        var resolved = gap
        resolved.gasSupplyID = supplyID
        resolved.sourceRecordID = recordID
        return resolved
    }
    let bundle = SourceRecordBundle(
        sourceRecord: record,
        dive: resolvedDive,
        sampleChunks: chunks,
        gasSupplies: [supply],
        pressureGaps: gaps
    )
    return DiveUITestImported(
        bundle: bundle,
        diveID: resolvedDive.id,
        sourceID: recordID,
        supplyID: supplyID
    )
}
