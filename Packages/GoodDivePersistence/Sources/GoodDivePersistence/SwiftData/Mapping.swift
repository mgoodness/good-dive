#if canImport(SwiftData)
    import Foundation
    import GoodDiveDomain

    /// Current additive schema version stamped on every root record.
    ///
    /// Optional/defaulted fields added after v1 decode absent as their default and
    /// keep this version (ADR-0011); a breaking change older clients cannot safely
    /// ignore (a rename, a removal, a required field) is delivered by an archive
    /// rebaseline, not by a `SchemaMigrationPlan` stage — see ADR-0019 and #112. It
    /// is 2 since `TeammateEntity` became `PersonEntity`.
    let goodDiveCurrentSchemaVersion = 2
    let goodDiveSettingsRecordID = UUID(uuidString: "00000000-0000-0000-0000-0000000005E7")!

    func encodeJSON<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)) ?? Data()
    }

    func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }

    func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data, default fallback: T) -> T {
        decodeJSON(type, from: data) ?? fallback
    }

    func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return decodeJSON(type, from: data)
    }

    private func fallbackCylinderSet() -> CylinderSet {
        CylinderSet(
            cylinder: Cylinder(
                name: "",
                waterCapacity: Volume(millilitres: 0),
                ratedPressure: Pressure(millibars: 0)
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
    }

    private func fallbackGasMix() -> GasMix {
        GasMix(oxygenPercent: 0, heliumPercent: 0)
    }

    private func fallbackWeightDistribution() -> WeightDistribution {
        WeightDistribution(
            ditchable: Mass(grams: 0),
            backplate: Mass(grams: 0),
            trimPockets: Mass(grams: 0)
        )
    }

    private func fallbackPlanningSCR() -> PlanningSCR {
        PlanningSCR(scr: SCR(value: Decimal(20), unitSystem: .metric), origin: .gueDefault)
    }

    // MARK: - Dive

    extension DiveRecord {
        func apply(_ dive: Dive) {
            id = dive.id
            identityKindRaw = dive.identityKind.rawValue
            sourceRecordIDsData = encodeJSON(dive.sourceRecordIDs)
            createdAt = dive.createdAt
            startTime = dive.startDateTime?.storedWallClock
            unitSystemRaw = dive.unitSystem.rawValue
            waterTypeRaw = dive.waterType?.rawValue
            name = dive.name
            diveNumber = dive.diveNumber
            diveSiteID = dive.diveSiteID
            teammateIDsData = encodeJSON(dive.teammateIDs)
            labelIDsData = encodeJSON(dive.labelIDs)
            notes = dive.notes
            conditionsWeather = dive.conditions.weather
            conditionsVisibilityData = dive.conditions.visibility.map { encodeJSON($0) }
            conditionsAirTemperatureData = dive.conditions.airTemperature.map { encodeJSON($0) }
            entryRaw = dive.entry?.rawValue
            weightCarriedData = dive.weightCarried.map { encodeJSON($0) }
            equipmentConfigurationID = dive.equipmentConfigurationID
            weightCheckID = dive.weightCheckID
            leadershipRoleRaw = dive.leadership?.role.rawValue
            leadershipPersonID = dive.leadership?.personID
            ownRoleRaw = dive.ownRole?.rawValue
            tripID = dive.tripID
            operatorOverrideID = dive.operatorOverrideID
            logbookRevision = dive.logbookRevision
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Dive {
            Dive(
                id: id,
                identityKind: DiveIdentityKind(rawValue: identityKindRaw) ?? .manual,
                sourceRecordIDs: decodeJSON([UUID].self, from: sourceRecordIDsData, default: []),
                createdAt: createdAt,
                startDateTime: startTime.map(LocalDateTime.init(storedWallClock:)),
                unitSystem: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
                waterType: waterTypeRaw.flatMap(WaterType.init(rawValue:)),
                name: name,
                diveNumber: diveNumber,
                diveSiteID: diveSiteID,
                teammateIDs: decodeJSON([UUID].self, from: teammateIDsData, default: []),
                labelIDs: decodeJSON([UUID].self, from: labelIDsData, default: []),
                notes: notes,
                conditions: DiveConditions(
                    weather: conditionsWeather,
                    visibility: decodeJSON(Depth.self, from: conditionsVisibilityData),
                    airTemperature: decodeJSON(Temperature.self, from: conditionsAirTemperatureData)
                ),
                entry: entryRaw.flatMap(Entry.init(rawValue:)),
                weightCarried: decodeJSON(WeightCarried.self, from: weightCarriedData),
                equipmentConfigurationID: equipmentConfigurationID,
                weightCheckID: weightCheckID,
                leadership: toDomainLeadership(),
                ownRole: ownRoleRaw.flatMap(OwnRole.init(rawValue:)),
                tripID: tripID,
                operatorOverrideID: operatorOverrideID,
                logbookRevision: logbookRevision
            )
        }

        /// Rebuilds the single optional leadership relationship; a role without a
        /// Person (or vice versa) is not a valid relationship and decodes as unset.
        private func toDomainLeadership() -> DiveLeadership? {
            guard let role = leadershipRoleRaw.flatMap(DiveLeadershipRole.init(rawValue:)),
                let personID = leadershipPersonID
            else {
                return nil
            }
            return DiveLeadership(role: role, personID: personID)
        }
    }

    // MARK: - Source records and sample chunks

    extension SourceRecordEntity {
        func apply(_ record: SourceRecord) {
            id = record.id
            computerSerialRaw = record.computerSerial.rawValue
            fingerprintRaw = Int64(record.fingerprint.rawValue)
            rawPNF = record.rawPNF
            createdAt = record.createdAt
            startTime = record.startDateTime?.storedWallClock
            modelCode = record.modelCode
            firmwareVersion = record.firmwareVersion
            firmwareNumber = record.firmwareNumber
            logversion = record.logversion
            sampleIntervalMilliseconds = record.sampleIntervalMilliseconds
            sourceUnitSystemRaw = record.sourceUnitSystem?.rawValue
            densityKilogramsPerCubicMetre = record.densityKilogramsPerCubicMetre
            deviceDurationSeconds = record.deviceDuration?.seconds
            deviceMaxDepthMillimetres = record.deviceMaxDepth?.millimetres
            deviceAverageDepthMillimetres = record.deviceAverageDepth?.millimetres
            diveNumber = record.diveNumber
            sampleCount = record.sampleCount
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> SourceRecord {
            SourceRecord(
                computerSerial: DiveComputerSerial(computerSerialRaw),
                fingerprint: PNFFingerprint(rawValue: UInt32(truncatingIfNeeded: fingerprintRaw)),
                rawPNF: rawPNF,
                createdAt: createdAt,
                startDateTime: startTime.map(LocalDateTime.init(storedWallClock:)),
                modelCode: modelCode,
                firmwareVersion: firmwareVersion,
                firmwareNumber: firmwareNumber,
                logversion: logversion,
                sampleIntervalMilliseconds: sampleIntervalMilliseconds,
                sourceUnitSystem: sourceUnitSystemRaw.flatMap(UnitSystem.init(rawValue:)),
                densityKilogramsPerCubicMetre: densityKilogramsPerCubicMetre,
                deviceDuration: deviceDurationSeconds.map { DeviceDuration(seconds: $0) },
                deviceMaxDepth: deviceMaxDepthMillimetres.map { Depth(millimetres: $0) },
                deviceAverageDepth: deviceAverageDepthMillimetres.map { Depth(millimetres: $0) },
                diveNumber: diveNumber,
                sampleCount: sampleCount
            )
        }
    }

    // MARK: - Dive computers

    extension DiveComputerEntity {
        /// Seeds a newly inserted row with its canonical serial and deterministic
        /// id before the caller writes only the fields it owns.
        func initializeIdentityIfNeeded(serial: DiveComputerSerial) {
            guard serialRaw.isEmpty else { return }
            serialRaw = serial.rawValue
            id = DeterministicUUID.diveComputer(serial: serial)
        }

        func apply(_ computer: DiveComputer) {
            id = computer.id
            serialRaw = computer.serial.rawValue
            name = computer.name
            model = computer.model
            firmware = computer.firmware
            lastSeen = computer.lastSeen
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> DiveComputer {
            DiveComputer(
                serial: DiveComputerSerial(serialRaw),
                name: name,
                model: model,
                firmware: firmware,
                lastSeen: lastSeen
            )
        }
    }

    extension SampleChunkEntity {
        func apply(_ chunk: SampleChunk) {
            id = chunk.id
            sourceRecordID = chunk.sourceRecordID
            chunkIndex = chunk.chunkIndex
            payload = chunk.payload
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> SampleChunk {
            SampleChunk(sourceRecordID: sourceRecordID, chunkIndex: chunkIndex, payload: payload)
        }
    }

    // MARK: - Gas data

    extension GasSupplyEntity {
        func apply(_ supply: GasSupply) {
            id = supply.id
            diveID = supply.diveID
            sourceRecordID = supply.sourceRecordID
            roleRaw = supply.role.rawValue
            gasMixData = encodeJSON(supply.gasMix)
            cylinderSetData = encodeJSON(supply.cylinderSet)
            transmitterID = supply.transmitterID
            createdAt = supply.createdAt
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> GasSupply {
            GasSupply(
                id: id,
                diveID: diveID,
                sourceRecordID: sourceRecordID,
                role: GasSupplyRole(rawValue: roleRaw) ?? .primary,
                gasMix: decodeJSON(GasMix.self, from: gasMixData, default: fallbackGasMix()),
                cylinderSet: decodeJSON(CylinderSet.self, from: cylinderSetData, default: fallbackCylinderSet()),
                transmitterID: transmitterID,
                createdAt: createdAt
            )
        }
    }

    extension TransmitterEntity {
        func apply(_ transmitter: Transmitter) {
            id = transmitter.id
            serialNumber = transmitter.serialNumber
            tankSlotRaw = transmitter.tankSlot.rawValue
            createdAt = transmitter.createdAt
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Transmitter {
            Transmitter(
                id: id,
                serialNumber: serialNumber,
                tankSlot: TankSlot(rawValue: tankSlotRaw) ?? .t1,
                createdAt: createdAt
            )
        }
    }

    extension PressureGapEntity {
        func apply(_ gap: PressureGap) {
            id = gap.id
            gasSupplyID = gap.gasSupplyID
            sourceRecordID = gap.sourceRecordID
            startSampleIndex = gap.startSampleIndex
            endSampleIndex = gap.endSampleIndex
            reasonRaw = gap.reason.rawValue
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> PressureGap {
            PressureGap(
                id: id,
                gasSupplyID: gasSupplyID,
                sourceRecordID: sourceRecordID,
                startSampleIndex: startSampleIndex,
                endSampleIndex: endSampleIndex,
                reason: PressureGapReason(rawValue: reasonRaw) ?? .aiOff
            )
        }
    }

    extension DiveDerivationEntity {
        func apply(_ record: DiveDerivationRecord) {
            id = record.id
            kindRaw = record.kind.rawValue
            payload = encodeJSON(record)
            createdAt = record.createdAt
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> DiveDerivationRecord? {
            decodeJSON(DiveDerivationRecord.self, from: payload)
        }
    }

    // MARK: - Equipment and weight checks

    extension EquipmentConfigurationEntity {
        func apply(_ configuration: EquipmentConfiguration) {
            id = configuration.id
            createdAt = configuration.createdAt
            name = configuration.name
            cylinderSetData = configuration.cylinderSet.map { encodeJSON($0) }
            exposureSuitData = configuration.exposureSuit.map { encodeJSON($0) }
            rigData = configuration.rig.map { encodeJSON($0) }
            accessoriesData = encodeJSON(configuration.accessories)
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> EquipmentConfiguration {
            EquipmentConfiguration(
                id: id,
                createdAt: createdAt,
                name: name,
                cylinderSet: decodeJSON(CylinderSet.self, from: cylinderSetData),
                exposureSuit: decodeJSON(ExposureSuit.self, from: exposureSuitData),
                rig: decodeJSON(Rig.self, from: rigData),
                accessories: decodeJSON([Accessory].self, from: accessoriesData, default: [])
            )
        }
    }

    extension WeightCheckEntity {
        func apply(_ check: WeightCheck) {
            id = check.id
            createdAt = check.createdAt
            dateTime = check.dateTime
            linkedDiveID = check.linkedDiveID
            notes = check.notes
            equipmentConfigurationID = check.equipmentConfigurationID
            waterTypeRaw = check.waterType.rawValue
            totalWeightGrams = check.totalWeight.grams
            distributionData = encodeJSON(check.distribution)
            tankGasStateData = encodeJSON(check.tankGasState)
            outcomeData = encodeJSON(check.outcome)
            provenanceRaw = check.provenance.rawValue
            isConfirmed = check.isConfirmed
            isPinned = check.isPinned
            isExcluded = check.isExcluded
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> WeightCheck {
            WeightCheck(
                id: id,
                createdAt: createdAt,
                dateTime: dateTime,
                linkedDiveID: linkedDiveID,
                notes: notes,
                equipmentConfigurationID: equipmentConfigurationID,
                waterType: WaterType(rawValue: waterTypeRaw) ?? .fresh,
                totalWeight: Mass(grams: totalWeightGrams),
                distribution: decodeJSON(
                    WeightDistribution.self, from: distributionData, default: fallbackWeightDistribution()),
                tankGasState: decodeJSON(TankGasState.self, from: tankGasStateData, default: .full),
                outcome: decodeJSON(
                    WeightCheckOutcome.self, from: outcomeData, default: .neutral(stopDepth: nil, reserveGas: nil)),
                provenance: WeightCheckProvenance(rawValue: provenanceRaw) ?? .userEntered,
                isConfirmed: isConfirmed,
                isPinned: isPinned,
                isExcluded: isExcluded
            )
        }
    }

    // MARK: - Metadata

    extension DiveSiteEntity {
        func apply(_ site: DiveSite) {
            id = site.id
            createdAt = site.createdAt
            name = site.name
            location = site.location
            coordinatesData = site.coordinates.map { encodeJSON($0) }
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> DiveSite {
            DiveSite(
                id: id,
                createdAt: createdAt,
                name: name,
                location: location,
                coordinates: decodeJSON(GeoCoordinates.self, from: coordinatesData)
            )
        }
    }

    extension PersonEntity {
        func apply(_ person: Person) {
            id = person.id
            createdAt = person.createdAt
            name = person.name
            notes = person.notes
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Person {
            Person(id: id, createdAt: createdAt, name: name, notes: notes)
        }
    }

    extension OperatorEntity {
        func apply(_ operatorRecord: Operator) {
            id = operatorRecord.id
            createdAt = operatorRecord.createdAt
            name = operatorRecord.name
            typeRawValue = operatorRecord.type?.rawValue
            location = operatorRecord.location
            notes = operatorRecord.notes
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Operator {
            Operator(
                id: id,
                createdAt: createdAt,
                name: name,
                type: typeRawValue.flatMap(OperatorType.init(rawValue:)),
                location: location,
                notes: notes
            )
        }
    }

    extension TripEntity {
        func apply(_ trip: Trip) {
            id = trip.id
            createdAt = trip.createdAt
            name = trip.name
            startDayData = trip.startDay.map { encodeJSON($0) }
            endDayData = trip.endDay.map { encodeJSON($0) }
            operatorID = trip.operatorID
            location = trip.location
            notes = trip.notes
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Trip {
            Trip(
                id: id,
                createdAt: createdAt,
                name: name,
                startDay: decodeJSON(LocalDate.self, from: startDayData),
                endDay: decodeJSON(LocalDate.self, from: endDayData),
                operatorID: operatorID,
                location: location,
                notes: notes
            )
        }
    }

    extension LabelEntity {
        func apply(_ label: Label) {
            id = label.id
            createdAt = label.createdAt
            name = label.name
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Label {
            Label(id: id, createdAt: createdAt, name: name)
        }
    }

    // MARK: - Overrides, aliases, tombstones, settings

    extension OverrideEntity {
        func apply(_ override: Override) {
            id = override.id
            targetID = override.targetID
            fieldKey = override.fieldKey
            valueData = encodeJSON(override.value)
            sourceRaw = override.source.rawValue
            recordedAt = override.recordedAt
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> Override {
            Override(
                id: id,
                targetID: targetID,
                fieldKey: fieldKey,
                value: decodeJSON(OverrideValue.self, from: valueData, default: .text("")),
                source: OverrideSource(rawValue: sourceRaw) ?? .userEntered,
                recordedAt: recordedAt
            )
        }
    }

    extension IdentityAliasEntity {
        func apply(_ alias: IdentityAlias) {
            id = alias.id
            sourceIdentity = alias.sourceIdentity
            resolvedDiveIDsData = encodeJSON(alias.resolvedDiveIDs)
            kindRaw = alias.kind.rawValue
            createdAt = alias.createdAt
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> IdentityAlias {
            IdentityAlias(
                sourceIdentity: sourceIdentity,
                resolvedDiveIDs: decodeJSON([UUID].self, from: resolvedDiveIDsData, default: []),
                kind: AliasKind(rawValue: kindRaw) ?? .mergedIntoPrimary,
                createdAt: createdAt
            )
        }
    }

    extension DiveTombstoneEntity {
        func apply(_ tombstone: DiveTombstone) {
            id = tombstone.id
            absorbedDiveID = tombstone.absorbedDiveID
            mergedIntoDiveID = tombstone.mergedIntoDiveID
            createdAt = tombstone.createdAt
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> DiveTombstone {
            DiveTombstone(
                absorbedDiveID: absorbedDiveID,
                mergedIntoDiveID: mergedIntoDiveID,
                createdAt: createdAt
            )
        }
    }

    extension AppSettingsEntity {
        func apply(_ settings: AppSettings) {
            displayUnitSystemRaw = settings.displayUnitSystem.rawValue
            bodyMassData = settings.bodyMass.map { encodeJSON($0) }
            defaultPlanningSCRData = settings.defaultPlanningSCR.map { encodeJSON($0) }
            teamSize = settings.teamSize
            defaultCylinderPresetRaw = settings.defaultCylinder.preset.rawValue
            defaultCylinderCountRaw = settings.defaultCylinder.count.rawValue
            defaultCylinderExplicit = settings.hasExplicitDefaultCylinder
            syncComputerClockOnImport = settings.syncComputerClockOnImport
            schemaVersion = goodDiveCurrentSchemaVersion
        }

        func toDomain() -> AppSettings {
            AppSettings(
                displayUnitSystem: UnitSystem(rawValue: displayUnitSystemRaw) ?? .metric,
                bodyMass: decodeJSON(Mass.self, from: bodyMassData),
                defaultPlanningSCR: decodeJSON(SCR.self, from: defaultPlanningSCRData),
                teamSize: teamSize,
                defaultCylinder: DefaultCylinder(
                    preset: CylinderPreset(rawValue: defaultCylinderPresetRaw) ?? .twelveLitre,
                    count: CylinderCount(rawValue: defaultCylinderCountRaw) ?? .single
                ),
                hasExplicitDefaultCylinder: defaultCylinderExplicit,
                syncComputerClockOnImport: syncComputerClockOnImport
            )
        }
    }
#endif
