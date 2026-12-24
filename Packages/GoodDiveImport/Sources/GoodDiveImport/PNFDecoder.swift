import Foundation

/// Decodes a decompressed PNF record stream into domain-neutral value types.
public enum PNFDecoder {
    /// Decompresses LRE/XOR blocks and parses the resulting PNF stream.
    public static func decode(compressedBlocks: [Data]) throws -> PNFParsedDive {
        let data = try PNFCompression.decompress(compressedBlocks)
        return try decode(data)
    }

    /// Parses a decompressed PNF record stream (32-byte record grid).
    public static func decode(_ data: Data) throws -> PNFParsedDive {
        guard !data.isEmpty else {
            throw PNFError.emptyStream
        }
        guard data.count % 32 == 0 else {
            throw PNFError.invalidLength(data.count)
        }

        let bytes = Array(data)
        let recordCount = bytes.count / 32
        var openingOffsets: [UInt8: Int] = [:]
        var closingOffsets: [UInt8: Int] = [:]
        var finalOffset: Int?

        for slot in 0..<recordCount {
            let base = slot * 32
            if isZeroRecord(bytes, base: base) {
                continue
            }
            let type = bytes[base]
            if (0x10...0x19).contains(type) {
                openingOffsets[type] = base
            } else if (0x20...0x29).contains(type) {
                closingOffsets[type] = base
            } else if type == 0xFF {
                finalOffset = base
            }
        }

        for type in UInt8(0x10)...UInt8(0x14) {
            if openingOffsets[type] == nil {
                throw PNFError.missingRequiredRecord(type)
            }
        }
        for type in UInt8(0x20)...UInt8(0x24) {
            if closingOffsets[type] == nil {
                throw PNFError.missingRequiredRecord(type)
            }
        }

        let open0 = openingOffsets[0x10]!
        let open1 = openingOffsets[0x11]!
        let open2 = openingOffsets[0x12]!
        let open3 = openingOffsets[0x13]!
        let open4 = openingOffsets[0x14]!
        let close0 = closingOffsets[0x20]!

        let timestamp = readUInt32(bytes, at: open0 + 12)
        let rawDiveNumber = readUInt16(bytes, at: open0 + 2)
        let diveNumber: Int? = rawDiveNumber == 0 ? nil : Int(rawDiveNumber)
        let fingerprint = Array(bytes[(open0 + 12)..<(open0 + 16)])
        let unitsRaw = bytes[open0 + 8]
        guard let units = PNFUnits(rawValue: unitsRaw) else {
            throw PNFError.unsupportedUnits(unitsRaw)
        }
        let logVersion = bytes[open4 + 16]
        let aiModeRaw = logVersion >= 7 ? bytes[open4 + 28] : 0
        let aiMode = PNFAIMode(rawValue: aiModeRaw)
        let gtrMode = bytes[open4 + 29]
        let gasMask = readUInt16(bytes, at: open4 + 17)

        var interval: UInt32 = 10_000
        if logVersion >= 9, let open5 = openingOffsets[0x15] {
            let raw = readUInt16(bytes, at: open5 + 23)
            if raw != 0 {
                interval = UInt32(raw)
            }
        }

        var oxygenPercent = [UInt8](repeating: 0, count: 10)
        for index in 0..<10 {
            oxygenPercent[index] = bytes[open0 + 20 + index]
        }
        var heliumPercent = [UInt8](repeating: 0, count: 10)
        for index in 0..<2 {
            heliumPercent[index] = bytes[open0 + 30 + index]
        }
        for index in 2..<10 {
            heliumPercent[index] = bytes[open1 + 1 + (index - 2)]
        }

        var tankEnabled: [Bool?] = [nil, nil, nil, nil]
        var tankName: [String?] = [nil, nil, nil, nil]
        var tankSerial: [UInt32?] = [nil, nil, nil, nil]
        var tankMax: [UInt16?] = [nil, nil, nil, nil]
        var tankReserve: [UInt16?] = [nil, nil, nil, nil]

        if logVersion >= 9, let open5 = openingOffsets[0x15] {
            tankSerial[0] = readBCD(bytes, at: open5 + 1, length: 3)
            tankMax[0] = readUInt16(bytes, at: open5 + 6)
            tankReserve[0] = readUInt16(bytes, at: open5 + 8)
            tankSerial[1] = readBCD(bytes, at: open5 + 10, length: 3)
            tankMax[1] = readUInt16(bytes, at: open5 + 15)
            tankReserve[1] = readUInt16(bytes, at: open5 + 17)
        }

        if logVersion >= 13 {
            if let open6 = openingOffsets[0x16] {
                tankEnabled[0] = bytes[open6 + 19] != 0
                tankName[0] = decodeTankName(bytes, at: open6 + 20)
                tankEnabled[1] = bytes[open6 + 22] != 0
                tankName[1] = decodeTankName(bytes, at: open6 + 23)
                tankSerial[2] = readBCD(bytes, at: open6 + 25, length: 3)
                tankMax[2] = readUInt16(bytes, at: open6 + 28)
                tankReserve[2] = readUInt16(bytes, at: open6 + 30)
            }
            if let open7 = openingOffsets[0x17] {
                tankEnabled[2] = bytes[open7 + 1] != 0
                tankName[2] = decodeTankName(bytes, at: open7 + 2)
                tankSerial[3] = readBCD(bytes, at: open7 + 4, length: 3)
                tankMax[3] = readUInt16(bytes, at: open7 + 7)
                tankReserve[3] = readUInt16(bytes, at: open7 + 9)
                tankEnabled[3] = bytes[open7 + 11] != 0
                tankName[3] = decodeTankName(bytes, at: open7 + 12)
            }
        }

        let sidemountMode = gtrMode.nonzeroBitCount >= 2
        let tanks = (0..<4).map { index in
            PNFTank(
                index: index,
                isEnabled: tankEnabled[index],
                name: tankName[index],
                serial: tankSerial[index],
                maxPressure: tankMax[index],
                reservePressure: tankReserve[index],
                isSidemount: sidemountMode && (gtrMode & UInt8(1 << index)) != 0
            )
        }

        var samples: [PNFSample] = []
        var events: [PNFInfoEvent] = []
        var sampleGasUses: [(o2: UInt8, he: UInt8, isCCR: Bool)] = []
        var timeMilliseconds: UInt32 = 0
        var derivedDiveMode: PNFDiveMode = .ocTec

        for slot in 0..<recordCount {
            let base = slot * 32
            if isZeroRecord(bytes, base: base) {
                continue
            }
            let type = bytes[base]
            switch type {
            case 0x01:
                timeMilliseconds &+= interval
                let status = bytes[base + 12]
                let isCCR = status & 0x10 == 0
                if isCCR {
                    derivedDiveMode = status & 0x08 != 0 ? .sc : .cc
                }
                let gasO2 = bytes[base + 8]
                let gasHe = bytes[base + 9]
                if gasO2 != 0 || gasHe != 0 {
                    sampleGasUses.append((gasO2, gasHe, isCCR))
                }
                let rbtRaw = bytes[base + 22]
                let rbt = rbtRaw < 0xF0 ? rbtRaw : nil
                var temperature = Int(Int8(bitPattern: bytes[base + 14]))
                if temperature < 0 {
                    temperature += 102
                    if temperature > 0 {
                        temperature = 0
                    }
                }
                var pressures: [PNFTankPressure] = []
                if logVersion >= 7 {
                    let tankBase = aiMode == .hpccr ? 4 : 0
                    let offsets = [28, 20]
                    for (index, offset) in offsets.enumerated() {
                        let raw = readUInt16(bytes, at: base + offset)
                        pressures.append(decodePressure(raw, tankIndex: tankBase + index))
                    }
                }
                samples.append(
                    PNFSample(
                        timeMilliseconds: timeMilliseconds,
                        depthRaw: readUInt16(bytes, at: base + 1),
                        decoStopDepthRaw: readUInt16(bytes, at: base + 3),
                        timeToSurfaceMinutes: readUInt16(bytes, at: base + 5),
                        circuitPPO2Hundredths: bytes[base + 7],
                        gasO2Percent: gasO2,
                        gasHePercent: gasHe,
                        decoStopTimeMinutes: bytes[base + 10],
                        statusFlags: status,
                        temperatureRaw: temperature,
                        setpointHundredths: bytes[base + 19],
                        cnsHundredths: bytes[base + 23],
                        rbtMinutes: rbt,
                        pressures: pressures
                    )
                )
            case 0xE1:
                if !samples.isEmpty {
                    var pressures: [PNFTankPressure] = []
                    if logVersion >= 13 {
                        for index in 0..<2 {
                            let raw = readUInt16(bytes, at: base + 1 + index * 2)
                            pressures.append(decodePressure(raw, tankIndex: 2 + index))
                        }
                    }
                    if logVersion >= 14 {
                        for index in 0..<2 {
                            let raw = readUInt16(bytes, at: base + 5 + index * 2)
                            if raw != 0 {
                                pressures.append(decodePressure(raw, tankIndex: 4 + index))
                            }
                        }
                    }
                    if !pressures.isEmpty {
                        samples[samples.count - 1].pressures.append(contentsOf: pressures)
                    }
                }
            case 0x30:
                let eventType = bytes[base + 1]
                var bearing: UInt32?
                var bookmark: UInt32?
                if eventType == 38 {
                    let w1 = readUInt32(bytes, at: base + 8)
                    let w2 = readUInt32(bytes, at: base + 12)
                    if w1 != 0xFFFF_FFFF {
                        bearing = w1
                    }
                    bookmark = w2
                }
                events.append(
                    PNFInfoEvent(
                        eventType: eventType,
                        timestamp: readUInt32(bytes, at: base + 4),
                        compassBearing: bearing,
                        bookmarkTag: bookmark
                    )
                )
            default:
                break
            }
        }

        let diveMode: PNFDiveMode
        if logVersion >= 8 {
            diveMode = PNFDiveMode(rawValue: bytes[open4 + 1])
        } else {
            diveMode = derivedDiveMode
        }

        let gasMixes = (0..<10).compactMap { index -> PNFGasMix? in
            let oxygen = oxygenPercent[index]
            let helium = heliumPercent[index]
            let isDiluent = index >= 5
            let isEnabled = (gasMask & UInt16(1 << index)) != 0
            let isUsed = sampleGasUses.contains {
                $0.o2 == oxygen && $0.he == helium && $0.isCCR == isDiluent
            }
            if oxygen == 0 && helium == 0 {
                return nil
            }
            if !isEnabled && !isUsed {
                return nil
            }
            if isDiluent && !diveMode.isCCR {
                return nil
            }
            return PNFGasMix(
                index: index,
                oxygenPercent: oxygen,
                heliumPercent: helium,
                isDiluent: isDiluent,
                isEnabled: isEnabled,
                isUsedInSamples: isUsed
            )
        }

        var openingGNSS: PNFGNSSPosition?
        if logVersion >= 17, let open9 = openingOffsets[0x19] {
            openingGNSS = decodeGNSS(bytes, base: open9)
        }
        var closingGNSS: PNFGNSSPosition?
        if logVersion >= 17, let close9 = closingOffsets[0x29] {
            closingGNSS = decodeGNSS(bytes, base: close9)
        }

        let maxDepthRaw = readUInt16(bytes, at: close0 + 4)
        let duration =
            UInt32(bytes[close0 + 6]) << 16
            | UInt32(bytes[close0 + 7]) << 8
            | UInt32(bytes[close0 + 8])

        var serial: UInt32?
        var firmwareBCD: UInt8?
        var model: UInt8?
        if let finalOffset {
            serial = readUInt32(bytes, at: finalOffset + 2)
            firmwareBCD = bytes[finalOffset + 10]
            model = bytes[finalOffset + 13]
        }

        return PNFParsedDive(
            timestampUnix: timestamp,
            diveNumber: diveNumber,
            fingerprint: fingerprint,
            units: units,
            gfLow: bytes[open0 + 4],
            gfHigh: bytes[open0 + 5],
            waterDensityKgM3: readUInt16(bytes, at: open3 + 3),
            decompressionModel: PNFDecompressionModel(rawValue: bytes[open2 + 18]),
            vpmConservatism: bytes[open2 + 19],
            atmosphericPressureMbar: readUInt16(bytes, at: open1 + 16),
            logVersion: logVersion,
            diveMode: diveMode,
            aiMode: aiMode,
            gtrMode: gtrMode,
            sampleIntervalMilliseconds: interval,
            gasMixes: gasMixes,
            tanks: tanks,
            maxDepthRaw: maxDepthRaw,
            deviceDurationSeconds: duration,
            samples: samples,
            events: events,
            openingGNSS: openingGNSS,
            closingGNSS: closingGNSS,
            serial: serial,
            firmwareBCD: firmwareBCD,
            model: model
        )
    }

    private static func isZeroRecord(_ bytes: [UInt8], base: Int) -> Bool {
        bytes[base..<(base + 32)].allSatisfy { $0 == 0 }
    }

    private static func decodePressure(_ raw: UInt16, tankIndex: Int) -> PNFTankPressure {
        if raw >= 0xFFF0 {
            let reason: PNFPressureGapReason
            switch raw {
            case 0xFFFF: reason = .aiOff
            case 0xFFFE: reason = .noSignal90Seconds
            case 0xFFFD: reason = .noSignal30Seconds
            case 0xFFFC: reason = .transmitterNotPaired
            default: reason = .unknown(raw)
            }
            return PNFTankPressure(tankIndex: tankIndex, rawWord: raw, value: .gap(reason), batteryLevel: nil)
        }
        let batteryBits = UInt8((raw >> 12) & 0x0F)
        let pressureUnits = Int(raw & 0x0FFF)
        return PNFTankPressure(
            tankIndex: tankIndex,
            rawWord: raw,
            value: .pressure(psi: pressureUnits * 2),
            batteryLevel: PNFBatteryLevel(rawValue: batteryBits)
        )
    }

    private static func decodeTankName(_ bytes: [UInt8], at offset: Int) -> String? {
        let filtered = [bytes[offset], bytes[offset + 1]].filter { $0 != 0 && $0 != 0x20 }
        guard !filtered.isEmpty else {
            return nil
        }
        return String(bytes: filtered, encoding: .ascii)
    }

    private static func readBCD(_ bytes: [UInt8], at offset: Int, length: Int) -> UInt32? {
        var value: UInt32 = 0
        for index in 0..<length {
            let byte = bytes[offset + index]
            let high = byte >> 4
            let low = byte & 0x0F
            guard high <= 9, low <= 9 else {
                return nil
            }
            value = value * 100 + UInt32(high) * 10 + UInt32(low)
        }
        return value
    }

    private static func decodeGNSS(_ bytes: [UInt8], base: Int) -> PNFGNSSPosition {
        PNFGNSSPosition(
            status: bytes[base + 16],
            latitudeRaw: Int32(bitPattern: readUInt32(bytes, at: base + 21)),
            longitudeRaw: Int32(bitPattern: readUInt32(bytes, at: base + 25))
        )
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) << 24
            | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8
            | UInt32(bytes[offset + 3])
    }
}
