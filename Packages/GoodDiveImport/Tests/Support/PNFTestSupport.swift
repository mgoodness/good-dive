import Foundation

private extension Array where Element == UInt8 {
    mutating func set16(at offset: Int, _ value: UInt16) {
        self[offset] = UInt8((value >> 8) & 0xFF)
        self[offset + 1] = UInt8(value & 0xFF)
    }

    mutating func set32(at offset: Int, _ value: UInt32) {
        self[offset] = UInt8((value >> 24) & 0xFF)
        self[offset + 1] = UInt8((value >> 16) & 0xFF)
        self[offset + 2] = UInt8((value >> 8) & 0xFF)
        self[offset + 3] = UInt8(value & 0xFF)
    }

    mutating func setBytes(at offset: Int, _ bytes: [UInt8]) {
        for (index, byte) in bytes.enumerated() {
            self[offset + index] = byte
        }
    }
}

/// Builds synthetic 32-byte PNF record streams for tests. Independent of the
/// production decoder.
enum PNFTest {
    static let recordSize = 32

    static func record(_ type: UInt8) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: recordSize)
        bytes[0] = type
        return bytes
    }

    static func setting32(_ record: [UInt8], at offset: Int, _ value: UInt32) -> [UInt8] {
        var result = record
        result.set32(at: offset, value)
        return result
    }

    static func opening0(
        timestamp: UInt32 = 1_766_486_121,
        diveNumber: UInt16 = 0,
        units: UInt8 = 0,
        gfLow: UInt8 = 50,
        gfHigh: UInt8 = 85,
        oxygenPercent: [UInt8] = [21, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        heliumPercent: [UInt8] = [0, 0]
    ) -> [UInt8] {
        var r = record(0x10)
        r.set16(at: 2, diveNumber)
        r[4] = gfLow
        r[5] = gfHigh
        r[8] = units
        r.set32(at: 12, timestamp)
        r.setBytes(at: 20, oxygenPercent)
        r.setBytes(at: 30, heliumPercent)
        return r
    }

    static func opening1(
        atmosphericMbar: UInt16 = 1013,
        heliumPercent2to9: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 0]
    ) -> [UInt8] {
        var r = record(0x11)
        r.setBytes(at: 1, heliumPercent2to9)
        r.set16(at: 16, atmosphericMbar)
        return r
    }

    static func opening2(decoModel: UInt8 = 0, conservatism: UInt8 = 0) -> [UInt8] {
        var r = record(0x12)
        r[18] = decoModel
        r[19] = conservatism
        return r
    }

    static func opening3(densityKgM3: UInt16 = 1020) -> [UInt8] {
        var r = record(0x13)
        r.set16(at: 3, densityKgM3)
        return r
    }

    static func opening4(
        logVersion: UInt8 = 17,
        diveMode: UInt8 = 6,
        aiMode: UInt8 = 5,
        gtrMode: UInt8 = 1,
        gasMask: UInt16 = 0x0001
    ) -> [UInt8] {
        var r = record(0x14)
        r[1] = diveMode
        r[16] = logVersion
        r.set16(at: 17, gasMask)
        r[28] = aiMode
        r[29] = gtrMode
        return r
    }

    static func opening5(
        intervalMs: UInt16 = 10_000,
        tank0Serial: [UInt8] = [0x21, 0x06, 0x34],
        tank0Max: UInt16 = 3002,
        tank0Reserve: UInt16 = 725,
        tank1Serial: [UInt8] = [0, 0, 0],
        tank1Max: UInt16 = 0,
        tank1Reserve: UInt16 = 0
    ) -> [UInt8] {
        var r = record(0x15)
        r.setBytes(at: 1, tank0Serial)
        r.set16(at: 6, tank0Max)
        r.set16(at: 8, tank0Reserve)
        r.setBytes(at: 10, tank1Serial)
        r.set16(at: 15, tank1Max)
        r.set16(at: 17, tank1Reserve)
        r.set16(at: 23, intervalMs)
        return r
    }

    static func opening6(
        tank0Enabled: UInt8 = 1,
        tank0Name: [UInt8] = [0x54, 0x31],
        tank1Enabled: UInt8 = 0,
        tank1Name: [UInt8] = [0x54, 0x32],
        tank2Serial: [UInt8] = [0, 0, 0],
        tank2Max: UInt16 = 0,
        tank2Reserve: UInt16 = 0
    ) -> [UInt8] {
        var r = record(0x16)
        r[19] = tank0Enabled
        r.setBytes(at: 20, tank0Name)
        r[22] = tank1Enabled
        r.setBytes(at: 23, tank1Name)
        r.setBytes(at: 25, tank2Serial)
        r.set16(at: 28, tank2Max)
        r.set16(at: 30, tank2Reserve)
        return r
    }

    static func opening7(
        tank2Enabled: UInt8 = 0,
        tank2Name: [UInt8] = [0x54, 0x33],
        tank3Serial: [UInt8] = [0, 0, 0],
        tank3Max: UInt16 = 0,
        tank3Reserve: UInt16 = 0,
        tank3Enabled: UInt8 = 0,
        tank3Name: [UInt8] = [0x54, 0x34]
    ) -> [UInt8] {
        var r = record(0x17)
        r[1] = tank2Enabled
        r.setBytes(at: 2, tank2Name)
        r.setBytes(at: 4, tank3Serial)
        r.set16(at: 7, tank3Max)
        r.set16(at: 9, tank3Reserve)
        r[11] = tank3Enabled
        r.setBytes(at: 12, tank3Name)
        return r
    }

    static func closing0(maxDepthRaw: UInt16 = 510, diveTimeSeconds: UInt32 = 3528) -> [UInt8] {
        var r = record(0x20)
        r.set16(at: 4, maxDepthRaw)
        r[6] = UInt8((diveTimeSeconds >> 16) & 0xFF)
        r[7] = UInt8((diveTimeSeconds >> 8) & 0xFF)
        r[8] = UInt8(diveTimeSeconds & 0xFF)
        return r
    }

    static func sample(
        depthRaw: UInt16 = 100,
        decoStopDepthRaw: UInt16 = 0,
        timeToSurfaceMinutes: UInt16 = 0,
        circuitPPO2: UInt8 = 0,
        gasO2: UInt8 = 21,
        gasHe: UInt8 = 0,
        decoStopTimeMinutes: UInt8 = 0,
        statusFlags: UInt8 = 0x12,
        temperatureRaw: UInt8 = 74,
        setpoint: UInt8 = 0,
        cns: UInt8 = 0,
        rbt: UInt8 = 0xFF,
        tank0Word: UInt16 = 0xFFFF,
        tank1Word: UInt16 = 0xFFFF
    ) -> [UInt8] {
        var r = record(0x01)
        r.set16(at: 1, depthRaw)
        r.set16(at: 3, decoStopDepthRaw)
        r.set16(at: 5, timeToSurfaceMinutes)
        r[7] = circuitPPO2
        r[8] = gasO2
        r[9] = gasHe
        r[10] = decoStopTimeMinutes
        r[12] = statusFlags
        r[14] = temperatureRaw
        r[19] = setpoint
        r.set16(at: 20, tank1Word)
        r[22] = rbt
        r[23] = cns
        r.set16(at: 28, tank0Word)
        return r
    }

    static func extended(
        tank2Word: UInt16 = 0xFFFF,
        tank3Word: UInt16 = 0xFFFF,
        tank4Word: UInt16 = 0,
        tank5Word: UInt16 = 0
    ) -> [UInt8] {
        var r = record(0xE1)
        r.set16(at: 1, tank2Word)
        r.set16(at: 3, tank3Word)
        r.set16(at: 5, tank4Word)
        r.set16(at: 7, tank5Word)
        return r
    }

    static func final(
        serial: UInt32 = 0,
        firmwareBCD: UInt8 = 0xA5,
        model: UInt8 = 13
    ) -> [UInt8] {
        var r = record(0xFF)
        r.set32(at: 2, serial)
        r[10] = firmwareBCD
        r[13] = model
        return r
    }

    static func baseOpening(
        logVersion: UInt8 = 17,
        units: UInt8 = 0,
        diveMode: UInt8 = 6,
        aiMode: UInt8 = 5,
        gtrMode: UInt8 = 1,
        gasMask: UInt16 = 0x0001,
        diveNumber: UInt16 = 0,
        opening5Record: [UInt8]? = nil,
        opening6Record: [UInt8]? = nil,
        opening7Record: [UInt8]? = nil
    ) -> [[UInt8]] {
        var records = [
            opening0(diveNumber: diveNumber, units: units),
            opening1(),
            opening2(),
            opening3(),
            opening4(
                logVersion: logVersion,
                diveMode: diveMode,
                aiMode: aiMode,
                gtrMode: gtrMode,
                gasMask: gasMask
            ),
        ]
        if let opening5Record {
            records.append(opening5Record)
        } else {
            records.append(opening5())
        }
        if let opening6Record {
            records.append(opening6Record)
        } else {
            records.append(opening6())
        }
        if let opening7Record {
            records.append(opening7Record)
        } else {
            records.append(opening7())
        }
        return records
    }

    static func baseClosing(
        maxDepthRaw: UInt16 = 510,
        diveTimeSeconds: UInt32 = 3528,
        includeFinal: Bool = true
    ) -> [[UInt8]] {
        var records = [
            closing0(maxDepthRaw: maxDepthRaw, diveTimeSeconds: diveTimeSeconds),
            record(0x21),
            record(0x22),
            record(0x23),
            record(0x24),
        ]
        if includeFinal {
            records.append(final())
        }
        return records
    }

    static func stream(_ records: [[UInt8]]) -> Data {
        Data(records.flatMap { $0 })
    }
}
