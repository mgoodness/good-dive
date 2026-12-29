import Foundation
import Testing
@testable import GoodDiveImport

@Suite("Synthetic record streams")
struct SyntheticRecordStreamTests {
    @Test func pressureWordsDecodeSentinelsAndStripBatteryBits() throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, aiMode: 5)
                + [
                    PNFTest.sample(tank0Word: 0x2572, tank1Word: 0xFFFE),
                    PNFTest.sample(tank0Word: 0xFFFD, tank1Word: 0xFFFC),
                    PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFF0),
                    PNFTest.sample(tank0Word: 0x0572, tank1Word: 0x3572),
                    PNFTest.sample(tank0Word: 0x1000, tank1Word: 0x2001),
                ]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.samples.count == 5)

        let s0 = dive.samples[0]
        #expect(s0.pressures.map(\.tankIndex) == [0, 1])
        #expect(s0.pressures[0].rawWord == 0x2572)
        #expect(s0.pressures[0].value == .pressure(psi: 2788))
        #expect(s0.pressures[0].batteryLevel == .warning)
        #expect(s0.pressures[1].value == .gap(.noSignal90Seconds))
        #expect(s0.pressures[1].batteryLevel == nil)

        #expect(dive.samples[1].pressures[0].value == .gap(.noSignal30Seconds))
        #expect(dive.samples[1].pressures[1].value == .gap(.transmitterNotPaired))
        #expect(dive.samples[1].pressures[1].batteryLevel == nil)

        #expect(dive.samples[2].pressures[0].value == .gap(.aiOff))
        #expect(dive.samples[2].pressures[1].value == .gap(.unknown(0xFFF0)))

        #expect(dive.samples[3].pressures[0].value == .pressure(psi: 2788))
        #expect(dive.samples[3].pressures[0].batteryLevel == .normal)
        #expect(dive.samples[3].pressures[1].value == .pressure(psi: 2788))
        #expect(dive.samples[3].pressures[1].batteryLevel == .unknown(3))

        #expect(dive.samples[4].pressures[0].value == .pressure(psi: 0))
        #expect(dive.samples[4].pressures[0].batteryLevel == .critical)
        #expect(dive.samples[4].pressures[1].value == .pressure(psi: 2))
        #expect(dive.samples[4].pressures[1].batteryLevel == .warning)
    }

    @Test func pressureGapLabels() {
        #expect(PNFPressureGapReason.aiOff.label == "AI off")
        #expect(PNFPressureGapReason.noSignal90Seconds.label == "No signal 90 s+")
        #expect(PNFPressureGapReason.noSignal30Seconds.label == "No signal 30 s")
        #expect(PNFPressureGapReason.transmitterNotPaired.label == "Transmitter not paired")
        #expect(PNFPressureGapReason.unknown(0xFFF0).label == "Unknown AI status 0xFFF0")
    }

    @Test func logversionGate7ControlsAIModeAndPressureWords() throws {
        let sample = PNFTest.sample(statusFlags: 0x12, tank0Word: 0x0572, tank1Word: 0x1001)
        let below = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 6, aiMode: 5)
                + [sample]
                + PNFTest.baseClosing()
        )
        let diveBelow = try PNFDecoder.decode(below)
        #expect(diveBelow.aiMode == .off)
        #expect(diveBelow.samples[0].pressures.isEmpty)

        let atGate = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 7, aiMode: 5)
                + [sample]
                + PNFTest.baseClosing()
        )
        let diveAtGate = try PNFDecoder.decode(atGate)
        #expect(diveAtGate.aiMode == .on)
        #expect(diveAtGate.samples[0].pressures.count == 2)
        #expect(diveAtGate.samples[0].pressures[1].value == .pressure(psi: 2))
    }

    @Test func logversionGate8ControlsDiveMode() throws {
        let headerMode = PNFTest.baseOpening(logVersion: 8, diveMode: 6)
        let atGate = PNFTest.stream(
            headerMode + [PNFTest.sample(statusFlags: 0x00)] + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(atGate).diveMode == .ocRec)

        let below = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 7, diveMode: 6)
                + [PNFTest.sample(statusFlags: 0x00)]
                + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(below).diveMode == .cc)

        let scr = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 7, diveMode: 6)
                + [PNFTest.sample(statusFlags: 0x08)]
                + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(scr).diveMode == .sc)

        let oc = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 7, diveMode: 6)
                + [PNFTest.sample(statusFlags: 0x12)]
                + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(oc).diveMode == .ocTec)
    }

    @Test func logversionGate9ControlsSampleInterval() throws {
        let below = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 8, opening5Record: PNFTest.opening5(intervalMs: 2000))
                + [PNFTest.sample(), PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(below).sampleIntervalMilliseconds == 10_000)

        let atGate = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 9, opening5Record: PNFTest.opening5(intervalMs: 2000))
                + [PNFTest.sample(), PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(atGate)
        #expect(dive.sampleIntervalMilliseconds == 2000)
        #expect(dive.samples.map(\.timeMilliseconds) == [2000, 4000])

        let zeroInterval = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, opening5Record: PNFTest.opening5(intervalMs: 0))
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(zeroInterval).sampleIntervalMilliseconds == 10_000)

        var openingWithout5 = PNFTest.baseOpening()
        openingWithout5.remove(at: 5)  // opening 0x15
        let missing = PNFTest.stream(
            openingWithout5 + [PNFTest.sample()] + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(missing).sampleIntervalMilliseconds == 10_000)
    }

    @Test func tankMetadataGatesAtLogversion9And13() throws {
        let opening6 = PNFTest.opening6(
            tank0Enabled: 1,
            tank0Name: [0x54, 0x31],
            tank1Enabled: 1,
            tank1Name: [0x54, 0x32],
            tank2Serial: [0x98, 0x76, 0x54],
            tank2Max: 3500,
            tank2Reserve: 500
        )
        let opening7 = PNFTest.opening7(
            tank2Enabled: 1,
            tank2Name: [0x53, 0x31],
            tank3Serial: [0x01, 0x23, 0x45],
            tank3Max: 3100,
            tank3Reserve: 450,
            tank3Enabled: 0,
            tank3Name: [0x42, 0x31]
        )
        let opening5 = PNFTest.opening5(
            intervalMs: 10_000,
            tank0Serial: [0x21, 0x06, 0x34],
            tank0Max: 3002,
            tank0Reserve: 725,
            tank1Serial: [0x11, 0x22, 0x33],
            tank1Max: 3100,
            tank1Reserve: 600
        )

        let below9 = PNFTest.stream(
            PNFTest.baseOpening(
                logVersion: 8,
                opening5Record: opening5,
                opening6Record: opening6,
                opening7Record: opening7
            )
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let diveBelow9 = try PNFDecoder.decode(below9)
        #expect(diveBelow9.tanks.count == 4)
        #expect(
            diveBelow9.tanks.allSatisfy {
                $0.serial == nil && $0.maxPressure == nil && $0.reservePressure == nil
                    && $0.isEnabled == nil && $0.name == nil
            })

        let at9 = PNFTest.stream(
            PNFTest.baseOpening(
                logVersion: 9,
                opening5Record: opening5,
                opening6Record: opening6,
                opening7Record: opening7
            )
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let diveAt9 = try PNFDecoder.decode(at9)
        #expect(diveAt9.tanks[0].serial == 210_634)
        #expect(diveAt9.tanks[0].maxPressure == 3002)
        #expect(diveAt9.tanks[0].reservePressure == 725)
        #expect(diveAt9.tanks[1].serial == 112_233)
        #expect(diveAt9.tanks[0].name == nil)
        #expect(diveAt9.tanks[2].serial == nil)

        let at13 = PNFTest.stream(
            PNFTest.baseOpening(
                logVersion: 13,
                opening5Record: opening5,
                opening6Record: opening6,
                opening7Record: opening7
            )
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let diveAt13 = try PNFDecoder.decode(at13)
        #expect(diveAt13.tanks[0].isEnabled == true)
        #expect(diveAt13.tanks[0].name == "T1")
        #expect(diveAt13.tanks[1].isEnabled == true)
        #expect(diveAt13.tanks[1].name == "T2")
        #expect(diveAt13.tanks[2].isEnabled == true)
        #expect(diveAt13.tanks[2].name == "S1")
        #expect(diveAt13.tanks[2].serial == 987_654)
        #expect(diveAt13.tanks[2].maxPressure == 3500)
        #expect(diveAt13.tanks[2].reservePressure == 500)
        #expect(diveAt13.tanks[3].isEnabled == false)
        #expect(diveAt13.tanks[3].name == "B1")
        #expect(diveAt13.tanks[3].serial == 12_345)
        #expect(diveAt13.tanks[3].maxPressure == 3100)
        #expect(diveAt13.tanks[3].reservePressure == 450)
    }

    @Test func tankNameAndSerialDefensiveCases() throws {
        let opening6 = PNFTest.opening6(
            tank0Name: [0x00, 0x00],
            tank2Serial: [0x0A, 0x00, 0x00]
        )
        let opening7 = PNFTest.opening7(tank2Name: [0x20, 0x00], tank3Name: [0x31, 0x32])
        let stream = PNFTest.stream(
            PNFTest.baseOpening(
                logVersion: 13,
                opening6Record: opening6,
                opening7Record: opening7
            )
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.tanks[0].name == nil)
        #expect(dive.tanks[2].name == nil)
        #expect(dive.tanks[2].serial == nil)
        #expect(dive.tanks[3].name == "12")
    }

    @Test func sidemountFromGtrMode() throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, gtrMode: 0x03)
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.isSidemount)
        #expect(dive.tanks.map(\.isSidemount) == [true, true, false, false])

        let notSidemount = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, gtrMode: 0x01)
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        #expect(try !PNFDecoder.decode(notSidemount).isSidemount)
    }

    @Test func extendedSampleGate13And14AndTankMapping() throws {
        let sample = PNFTest.sample(tank0Word: 0x0572, tank1Word: 0x1001)
        let ext = PNFTest.extended(
            tank2Word: 0x2005,
            tank3Word: 0x3003,
            tank4Word: 0x4007,
            tank5Word: 0xFFFF
        )

        let below13 = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 12)
                + [sample, ext]
                + PNFTest.baseClosing()
        )
        let dive12 = try PNFDecoder.decode(below13)
        #expect(dive12.samples[0].pressures.map(\.tankIndex) == [0, 1])

        let at13 = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 13)
                + [sample, ext]
                + PNFTest.baseClosing()
        )
        let dive13 = try PNFDecoder.decode(at13)
        #expect(dive13.samples[0].pressures.map(\.tankIndex) == [0, 1, 2, 3])
        #expect(dive13.samples[0].pressures[2].value == .pressure(psi: 10))
        #expect(dive13.samples[0].pressures[2].batteryLevel == .warning)
        #expect(dive13.samples[0].pressures[3].value == .pressure(psi: 6))
        #expect(dive13.samples[0].pressures[3].batteryLevel == .unknown(3))

        let at14 = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 14)
                + [sample, ext]
                + PNFTest.baseClosing()
        )
        let dive14 = try PNFDecoder.decode(at14)
        #expect(dive14.samples[0].pressures.map(\.tankIndex) == [0, 1, 2, 3, 4, 5])
        #expect(dive14.samples[0].pressures[4].value == .pressure(psi: 14))
        #expect(dive14.samples[0].pressures[5].value == .gap(.aiOff))

        // Extended sample before any sample record is ignored safely.
        let orphan = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17)
                + [ext, sample]
                + PNFTest.baseClosing()
        )
        let diveOrphan = try PNFDecoder.decode(orphan)
        #expect(diveOrphan.samples.count == 1)
        #expect(diveOrphan.samples[0].pressures.map(\.tankIndex) == [0, 1])

        // HP CCR remaps the sample record's tank words to tank IDs 4/5.
        let hpccr = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, aiMode: 4)
                + [sample]
                + PNFTest.baseClosing()
        )
        let diveHPCCR = try PNFDecoder.decode(hpccr)
        #expect(diveHPCCR.samples[0].pressures.map(\.tankIndex) == [4, 5])
    }

    @Test func unknownRecordTypesAndZeroRecordsAreSkipped() throws {
        let unknownTypes: [UInt8] = [
            0x02, 0x03, 0x30, 0x51, 0x70, 0x71, 0x75, 0x80, 0x87, 0xA0, 0xA1,
        ]
        var extra: [[UInt8]] = []
        for type in unknownTypes {
            var record = PNFTest.record(type)
            record[1] = 0xAA
            record[20] = 0x55
            extra.append(record)
        }
        extra.append([UInt8](repeating: 0, count: 32))
        let stream = PNFTest.stream(
            PNFTest.baseOpening()
                + extra
                + [PNFTest.sample()]
                + [PNFTest.record(0x30)]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.samples.count == 1)
        #expect(dive.samples[0].timeMilliseconds == 10_000)
        #expect(dive.deviceDurationSeconds == 3528)
    }

    @Test func gasMixesFilterAndTrackEnabledAndActiveOC() throws {
        let opening0 = PNFTest.opening0(
            oxygenPercent: [21, 32, 0, 30, 26, 21, 10, 0, 0, 0],
            heliumPercent: [0, 0]
        )
        let opening1 = PNFTest.opening1(heliumPercent2to9: [0, 20, 0, 0, 0, 0, 0, 0])
        let opening4 = PNFTest.opening4(
            logVersion: 17,
            diveMode: 6,
            gasMask: (1 << 0) | (1 << 1) | (1 << 2) | (1 << 5) | (1 << 6)
        )
        let stream = PNFTest.stream(
            [
                opening0,
                opening1,
                PNFTest.opening2(),
                PNFTest.opening3(),
                opening4,
                PNFTest.opening5(),
                PNFTest.opening6(),
                PNFTest.opening7(),
                PNFTest.sample(gasO2: 21, gasHe: 0, statusFlags: 0x12),
                PNFTest.sample(gasO2: 30, gasHe: 20, statusFlags: 0x12),
            ]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.gasMixes.map(\.index) == [0, 1, 3])
        #expect(dive.gasMixes[0].oxygenPercent == 21)
        #expect(dive.gasMixes[0].heliumPercent == 0)
        #expect(dive.gasMixes[0].isEnabled)
        #expect(dive.gasMixes[0].isUsedInSamples)
        #expect(dive.gasMixes[0].isDiluent == false)
        #expect(dive.gasMixes[1].oxygenPercent == 32)
        #expect(!dive.gasMixes[1].isUsedInSamples)
        #expect(dive.gasMixes[2].index == 3)
        #expect(dive.gasMixes[2].heliumPercent == 20)
        #expect(!dive.gasMixes[2].isEnabled)
        #expect(dive.gasMixes[2].isUsedInSamples)
    }

    @Test func gasMixesKeepDiluentsInCCRMode() throws {
        let opening0 = PNFTest.opening0(
            oxygenPercent: [0, 0, 0, 0, 0, 21, 0, 0, 0, 0]
        )
        let opening1 = PNFTest.opening1(heliumPercent2to9: [0, 0, 0, 35, 0, 0, 0, 0])
        let opening4 = PNFTest.opening4(
            logVersion: 17,
            diveMode: 0,
            gasMask: 1 << 5
        )
        let stream = PNFTest.stream(
            [
                opening0,
                opening1,
                PNFTest.opening2(),
                PNFTest.opening3(),
                opening4,
                PNFTest.opening5(),
                PNFTest.opening6(),
                PNFTest.opening7(),
                PNFTest.sample(gasO2: 21, gasHe: 35, statusFlags: 0x00),
            ]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.diveMode == .cc)
        #expect(dive.gasMixes.map(\.index) == [5])
        #expect(dive.gasMixes[0].isDiluent)
        #expect(dive.gasMixes[0].heliumPercent == 35)
    }

    @Test func gnssGateAtLogversion17() throws {
        var opening9 = PNFTest.record(0x19)
        opening9[16] = 3
        opening9 = PNFTest.setting32(opening9, at: 21, UInt32(bitPattern: Int32(-3_386_880)))
        opening9 = PNFTest.setting32(opening9, at: 25, UInt32(bitPattern: Int32(15_120_000)))
        var closing9 = PNFTest.record(0x29)
        closing9[16] = 1
        closing9 = PNFTest.setting32(closing9, at: 21, 1234)
        closing9 = PNFTest.setting32(closing9, at: 25, 5678)

        let below = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 16)
                + [opening9, PNFTest.sample()]
                + PNFTest.baseClosing()
                + [closing9]
        )
        let diveBelow = try PNFDecoder.decode(below)
        #expect(diveBelow.openingGNSS == nil)
        #expect(diveBelow.closingGNSS == nil)

        let at17 = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17)
                + [opening9, PNFTest.sample()]
                + PNFTest.baseClosing()
                + [closing9]
        )
        let dive = try PNFDecoder.decode(at17)
        let opening = try #require(dive.openingGNSS)
        #expect(opening.status == 3)
        #expect(opening.hasFix)
        #expect(opening.latitudeRaw == -3_386_880)
        #expect(abs(opening.latitudeDegrees - (-33.8688)) < 1e-9)
        #expect(opening.longitudeRaw == 15_120_000)
        #expect(abs(opening.longitudeDegrees - 151.2) < 1e-9)
        let closing = try #require(dive.closingGNSS)
        #expect(closing.status == 1)
        #expect(!closing.hasFix)
    }

    @Test func infoEventsDecodeTagBearingAndOtherTypes() throws {
        var tagEvent = PNFTest.record(0x30)
        tagEvent[1] = 38
        tagEvent = PNFTest.setting32(tagEvent, at: 4, 1000)
        tagEvent = PNFTest.setting32(tagEvent, at: 8, 270)
        tagEvent = PNFTest.setting32(tagEvent, at: 12, 42)

        var noBearing = PNFTest.record(0x30)
        noBearing[1] = 38
        noBearing = PNFTest.setting32(noBearing, at: 4, 2000)
        noBearing = PNFTest.setting32(noBearing, at: 8, 0xFFFF_FFFF)
        noBearing = PNFTest.setting32(noBearing, at: 12, 7)

        var other = PNFTest.record(0x30)
        other[1] = 11
        other = PNFTest.setting32(other, at: 4, 3000)

        let stream = PNFTest.stream(
            PNFTest.baseOpening()
                + [PNFTest.sample(), tagEvent, noBearing, other]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.events.count == 3)
        #expect(dive.events[0].eventType == 38)
        #expect(dive.events[0].timestamp == 1000)
        #expect(dive.events[0].compassBearing == 270)
        #expect(dive.events[0].bookmarkTag == 42)
        #expect(dive.events[1].compassBearing == nil)
        #expect(dive.events[1].bookmarkTag == 7)
        #expect(dive.events[2].eventType == 11)
        #expect(dive.events[2].compassBearing == nil)
        #expect(dive.events[2].bookmarkTag == nil)
    }

    @Test func temperatureCorrectionAndCCRFields() throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17)
                + [
                    PNFTest.sample(
                        circuitPPO2: 98,
                        statusFlags: 0x00,
                        temperatureRaw: 0xFB,
                        setpoint: 130
                    ),
                    PNFTest.sample(
                        statusFlags: 0x12,
                        temperatureRaw: 0x95
                    ),
                ]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.samples[0].temperatureRaw == 0)
        #expect(dive.samples[0].isCCR)
        #expect(dive.samples[0].circuitPPO2Hundredths == 98)
        #expect(dive.samples[0].setpointHundredths == 130)
        #expect(dive.samples[1].temperatureRaw == -5)
        #expect(!dive.samples[1].isCCR)
    }

    @Test func enumRawValuesAndUnknownCases() throws {
        for raw in [UInt8(0), 1, 2, 3, 4, 5, 6, 7, 12, 99] {
            #expect(PNFDiveMode(rawValue: raw).rawValue == raw)
        }
        #expect(PNFDiveMode(rawValue: 0).isCCR)
        #expect(PNFDiveMode(rawValue: 4).isCCR)
        #expect(PNFDiveMode(rawValue: 5).isCCR)
        #expect(!PNFDiveMode(rawValue: 6).isCCR)
        #expect(PNFDiveMode(rawValue: 99) == .unknown(99))

        for raw in [UInt8(0), 4, 5, 6, 9] {
            #expect(PNFAIMode(rawValue: raw).rawValue == raw)
        }
        #expect(PNFAIMode(rawValue: 0) == .off)
        #expect(PNFAIMode(rawValue: 4) == .hpccr)
        #expect(PNFAIMode(rawValue: 5) == .on)
        #expect(PNFAIMode(rawValue: 6) == .onGPS)
        #expect(PNFAIMode(rawValue: 9) == .unknown(9))

        for raw in [UInt8(0), 1, 2, 3, 9] {
            #expect(PNFDecompressionModel(rawValue: raw).rawValue == raw)
        }
        #expect(PNFDecompressionModel(rawValue: 0) == .buhlmann)
        #expect(PNFDecompressionModel(rawValue: 1) == .vpmB)
        #expect(PNFDecompressionModel(rawValue: 2) == .vpmBGf)
        #expect(PNFDecompressionModel(rawValue: 3) == .dciem)
        #expect(PNFDecompressionModel(rawValue: 9) == .unknown(9))

        for raw in [UInt8(0), 1, 2, 3] {
            #expect(PNFBatteryLevel(rawValue: raw).rawValue == raw)
        }
        #expect(PNFBatteryLevel(rawValue: 0) == .normal)
        #expect(PNFBatteryLevel(rawValue: 1) == .critical)
        #expect(PNFBatteryLevel(rawValue: 2) == .warning)
        #expect(PNFBatteryLevel(rawValue: 3) == .unknown(3))
    }

    @Test func decompressionModelAndVPMParamsDecoded() throws {
        let cases: [(UInt8, PNFDecompressionModel)] = [
            (0, .buhlmann), (1, .vpmB), (2, .vpmBGf), (3, .dciem), (9, .unknown(9)),
        ]
        for (raw, expected) in cases {
            let stream = PNFTest.stream(
                [
                    PNFTest.opening0(),
                    PNFTest.opening1(),
                    PNFTest.opening2(decoModel: raw, conservatism: 3),
                    PNFTest.opening3(),
                    PNFTest.opening4(logVersion: 17),
                    PNFTest.opening5(),
                    PNFTest.opening6(),
                    PNFTest.opening7(),
                    PNFTest.sample(),
                ]
                    + PNFTest.baseClosing()
            )
            let dive = try PNFDecoder.decode(stream)
            #expect(dive.decompressionModel == expected)
            #expect(dive.vpmConservatism == 3)
        }
    }

    @Test func syntheticFixturesMatchManifestExpectations() throws {
        for loaded in try FixtureLoader.loadSynthetic() {
            let fixture = loaded.fixture
            let expected = fixture.expected
            switch fixture.kind ?? "pnf" {
            case "compressed-block":
                #expect(throws: PNFCompressionError.bitCountNotMultipleOfNine(blockIndex: 0, byteCount: 1)) {
                    try PNFCompression.decodeBlock(loaded.data)
                }
            default:
                if let error = expected.error {
                    try assertFixtureError(id: fixture.id, expected: error, data: loaded.data)
                    continue
                }
                let dive = try PNFDecoder.decode(loaded.data)
                if let value = expected.timestampUnix {
                    #expect(dive.timestampUnix == value, "\(fixture.id) timestamp")
                }
                if let value = expected.maxDepthRaw {
                    #expect(Int(dive.maxDepthRaw) == value, "\(fixture.id) maxDepth")
                }
                if let value = expected.deviceDurationSeconds {
                    #expect(Int(dive.deviceDurationSeconds) == value, "\(fixture.id) duration")
                }
                if let value = expected.model {
                    #expect(dive.model.map(Int.init) == value, "\(fixture.id) model")
                }
                if let value = expected.firmwareBCD {
                    #expect(dive.firmwareBCD.map(Int.init) == value, "\(fixture.id) firmware")
                }
                if let value = expected.units {
                    #expect(dive.units == (value == "metric" ? .metric : .imperial), "\(fixture.id) units")
                }
                if let value = expected.logversion {
                    #expect(Int(dive.logVersion) == value, "\(fixture.id) logversion")
                }
                if let value = expected.aiMode {
                    #expect(describe(dive.aiMode) == value, "\(fixture.id) ai mode")
                }
                if let value = expected.diveMode {
                    #expect(describe(dive.diveMode) == value, "\(fixture.id) dive mode")
                }
                if let value = expected.intervalMs {
                    #expect(Int(dive.sampleIntervalMilliseconds) == value, "\(fixture.id) interval")
                }
                if let value = expected.samples {
                    #expect(dive.samples.count == value, "\(fixture.id) samples")
                }
                if let value = expected.densityKgM3 {
                    #expect(Int(dive.waterDensityKgM3) == value, "\(fixture.id) density")
                }
                if let value = expected.tankNames {
                    if value.isEmpty {
                        #expect(dive.tanks.allSatisfy { $0.name == nil }, "\(fixture.id) tank names")
                    } else {
                        #expect(dive.tanks.map(\.name) == value, "\(fixture.id) tank names")
                    }
                }
                if let value = expected.tankSerials {
                    #expect(dive.tanks.map(\.serial) == value, "\(fixture.id) tank serials")
                }
                if let value = expected.pressureTankIndices {
                    #expect(
                        dive.samples.map { $0.pressures.map(\.tankIndex) } == value,
                        "\(fixture.id) pressure tank indices"
                    )
                }
                if let value = expected.gasMixIndices {
                    #expect(dive.gasMixes.map(\.index) == value, "\(fixture.id) gas mix indices")
                }
                if let value = expected.openingGNSS {
                    let gnss = try #require(dive.openingGNSS, "\(fixture.id) opening GNSS")
                    #expect(gnss.status == value.status)
                    #expect(gnss.latitudeRaw == value.latitudeRaw)
                    #expect(gnss.longitudeRaw == value.longitudeRaw)
                }
                if let value = expected.closingGNSS {
                    let gnss = try #require(dive.closingGNSS, "\(fixture.id) closing GNSS")
                    #expect(gnss.status == value.status)
                    #expect(gnss.latitudeRaw == value.latitudeRaw)
                    #expect(gnss.longitudeRaw == value.longitudeRaw)
                }
            }
        }
    }

    @Test func syntheticAISentinelFixturePreservesReasonsAndBatteryBits() throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "ai-sentinels")
        let dive = try PNFDecoder.decode(fixture.data)
        #expect(dive.samples.count == 4)
        #expect(dive.samples[0].pressures[0].value == .pressure(psi: 2788))
        #expect(dive.samples[0].pressures[0].batteryLevel == .warning)
        #expect(dive.samples[0].pressures[1].value == .gap(.aiOff))
        #expect(dive.samples[1].pressures[0].value == .gap(.noSignal90Seconds))
        #expect(dive.samples[1].pressures[1].value == .gap(.noSignal30Seconds))
        #expect(dive.samples[2].pressures[0].value == .gap(.transmitterNotPaired))
        #expect(dive.samples[2].pressures[1].value == .gap(.unknown(0xFFF0)))
        #expect(dive.samples[3].pressures[0].value == .pressure(psi: 2788))
        #expect(dive.samples[3].pressures[0].batteryLevel == .normal)
        #expect(dive.samples[3].pressures[1].value == .pressure(psi: 2))
        #expect(dive.samples[3].pressures[1].batteryLevel == .critical)
    }

    @Test func syntheticE1FixtureAttachesTank2And3IncludingGaps() throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "e1-tanks-2-3")
        let dive = try PNFDecoder.decode(fixture.data)
        #expect(dive.samples.count == 2)
        #expect(dive.samples[0].pressures.map(\.tankIndex) == [0, 1, 2, 3])
        #expect(dive.samples[0].pressures[2].value == .pressure(psi: 2788))
        #expect(dive.samples[0].pressures[2].batteryLevel == .warning)
        #expect(dive.samples[0].pressures[3].value == .gap(.noSignal90Seconds))
        #expect(dive.samples[1].pressures[2].value == .gap(.transmitterNotPaired))
        #expect(dive.samples[1].pressures[3].value == .pressure(psi: 10))
        #expect(dive.samples[1].pressures[3].batteryLevel == .critical)
    }

    @Test func syntheticMetricFixtureKeepsUnitsFlagAndFreshWater() throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "metric-units")
        let dive = try PNFDecoder.decode(fixture.data)
        #expect(dive.units == .metric)
        #expect(dive.waterDensityKgM3 == 1000)
        #expect(dive.waterType == .fresh)
        #expect(dive.samples[0].depthRaw == 123)
        #expect(dive.samples[0].temperatureRaw == 22)
    }

    private func assertFixtureError(id: String, expected: String, data: Data) throws {
        switch id {
        case "truncated-33-bytes":
            #expect(expected == "invalidLength(33)")
            #expect(throws: PNFError.invalidLength(33)) {
                try PNFDecoder.decode(data)
            }
        case "missing-required-record":
            #expect(expected == "missingRequiredRecord(0x10)")
            #expect(throws: PNFError.missingRequiredRecord(0x10)) {
                try PNFDecoder.decode(data)
            }
        default:
            Issue.record("unexpected fixture error expectation \(id): \(expected)")
        }
    }

    private func describe(_ mode: PNFAIMode) -> String {
        switch mode {
        case .off: "off"
        case .hpccr: "hpccr"
        case .on: "on"
        case .onGPS: "onGPS"
        case .unknown(let raw): "unknown(\(raw))"
        }
    }

    private func describe(_ mode: PNFDiveMode) -> String {
        switch mode {
        case .cc: "cc"
        case .ocTec: "ocTec"
        case .gauge: "gauge"
        case .ppo2: "ppo2"
        case .sc: "sc"
        case .cc2: "cc2"
        case .ocRec: "ocRec"
        case .freedive: "freedive"
        case .avelo: "avelo"
        case .unknown(let raw): "unknown(\(raw))"
        }
    }
}
