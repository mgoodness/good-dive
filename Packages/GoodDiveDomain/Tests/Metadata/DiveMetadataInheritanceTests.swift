import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(T.self, from: data)
}

@Suite("Merge and split metadata inheritance and restoration")
struct DiveMetadataInheritanceTests {
    @Test("dives order for merge by earliest start time, then createdAt, then UUID")
    func mergeOrdering() {
        let early = Dive(
            id: makeID("03"), createdAt: referenceDate.addingTimeInterval(20),
            startDateTime: LocalDateTime(storedWallClock: referenceDate))
        let tieLaterCreated = Dive(
            id: makeID("02"), createdAt: referenceDate.addingTimeInterval(10),
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(10)))
        let tieEarlierCreated = Dive(
            id: makeID("04"), createdAt: referenceDate.addingTimeInterval(5),
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(10)))
        let sameCreatedLowID = Dive(
            id: makeID("01"), createdAt: referenceDate.addingTimeInterval(5),
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(10)))
        let undated = Dive(id: makeID("05"), createdAt: referenceDate, startDateTime: nil)

        let ordered = DiveMetadataInheritance.orderedForMerge([
            undated, tieLaterCreated, early, sameCreatedLowID, tieEarlierCreated,
        ])
        #expect(
            ordered.map(\.id) == [
                early.id, sameCreatedLowID.id, tieEarlierCreated.id, tieLaterCreated.id, undated.id,
            ])

        // Undated ties fall through to createdAt then UUID, and dated dives stay first.
        let undatedLow = Dive(id: makeID("06"), createdAt: referenceDate, startDateTime: nil)
        let undatedHigh = Dive(id: makeID("07"), createdAt: referenceDate, startDateTime: nil)
        #expect(
            DiveMetadataInheritance.orderedForMerge([undatedHigh, undatedLow]).map(\.id) == [
                undatedLow.id, undatedHigh.id,
            ])
        #expect(DiveMetadataInheritance.orderedForMerge([undated, early]).map(\.id) == [early.id, undated.id])
        #expect(DiveMetadataInheritance.orderedForMerge([early, undated]).map(\.id) == [early.id, undated.id])
    }

    @Test("earliest metadata wins and absorbed dives only fill blank fields, including collections")
    func mergeInheritance() throws {
        let site = makeID("10")
        let teammateA = makeID("21")
        let teammateB = makeID("22")
        let teammateC = makeID("23")
        let labelA = makeID("31")
        let labelB = makeID("32")
        let config = makeID("40")
        let weightCheck = makeID("41")

        let primary = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            name: "   ",
            diveNumber: nil,
            diveSiteID: nil,
            teammateIDs: [teammateB],
            labelIDs: [labelB],
            notes: "Earliest notes",
            conditions: DiveConditions(
                weather: "  ",
                visibility: UnitConversion.depth(30, in: .metres),
                airTemperature: nil
            ),
            entry: nil,
            equipmentConfigurationID: nil,
            weightCheckID: nil
        )
        var absorbed = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(100)),
            name: "Absorbed name",
            diveNumber: 9,
            diveSiteID: site,
            teammateIDs: [teammateA, teammateC],
            labelIDs: [labelA],
            notes: "Absorbed notes",
            conditions: DiveConditions(
                weather: "Sunny",
                visibility: UnitConversion.depth(5, in: .metres),
                airTemperature: UnitConversion.temperature(Decimal(70), in: .fahrenheit)
            ),
            entry: .boat,
            equipmentConfigurationID: config,
            weightCheckID: weightCheck
        )
        absorbed.logbookRevision = 3

        let metadata = DiveMetadataInheritance.mergedMetadata(from: [absorbed, primary])
        #expect(metadata.name == "Absorbed name")
        #expect(metadata.diveNumber == 9)
        #expect(metadata.diveSiteID == site)
        #expect(metadata.notes == "Earliest notes")
        #expect(metadata.conditions.weather == "Sunny")
        #expect(metadata.conditions.visibility == UnitConversion.depth(30, in: .metres))
        #expect(metadata.conditions.airTemperature == UnitConversion.temperature(Decimal(70), in: .fahrenheit))
        #expect(metadata.entry == .boat)
        #expect(metadata.equipmentConfigurationID == config)
        #expect(metadata.weightCheckID == weightCheck)
        // Primary collections win; absorbed dives only fill blank fields.
        #expect(metadata.teammateIDs == [teammateB])
        #expect(metadata.labelIDs == [labelB])

        // Absorbed dive records are not mutated.
        #expect(absorbed.name == "Absorbed name")
        #expect(absorbed.logbookRevision == 3)

        // Applying merged metadata leaves identity/source/time/provenance fields intact.
        let mergedDive = metadata.applied(to: primary)
        #expect(mergedDive.id == primary.id)
        #expect(mergedDive.sourceRecordIDs == primary.sourceRecordIDs)
        #expect(mergedDive.startDateTime == primary.startDateTime)
        #expect(mergedDive.name == "Absorbed name")
        #expect(mergedDive.notes == "Earliest notes")
        #expect(try roundTrip(metadata) == metadata)
    }

    @Test("merge falls back to later dives when earlier ones are blank and keeps the earliest non-blank")
    func mergeBlankChain() {
        let first = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            name: "",
            notes: nil,
            entry: nil
        )
        let second = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(60)),
            name: "Second",
            notes: "Second notes",
            entry: .shore
        )
        let third = Dive(
            id: makeID("03"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(120)),
            name: "Third",
            notes: "Third notes",
            entry: .boat
        )

        let metadata = DiveMetadataInheritance.mergedMetadata(from: [third, first, second])
        #expect(metadata.name == "Second")
        #expect(metadata.notes == "Second notes")
        #expect(metadata.entry == .shore)

        // Absorbed collections fill a blank primary collection only.
        let collectionPrimary = Dive(
            id: makeID("11"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            teammateIDs: [],
            labelIDs: []
        )
        let collectionAbsorbed = Dive(
            id: makeID("12"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(60)),
            teammateIDs: [makeID("21")],
            labelIDs: [makeID("31")]
        )
        let filled = DiveMetadataInheritance.mergedMetadata(from: [collectionPrimary, collectionAbsorbed])
        #expect(filled.teammateIDs == [collectionAbsorbed.teammateIDs[0]])
        #expect(filled.labelIDs == [collectionAbsorbed.labelIDs[0]])

        // Empty metadata defaults for no dives and single-dive plans are handled.
        let empty = DiveMetadataInheritance.mergedMetadata(from: [])
        #expect(empty.name == nil)
        #expect(empty.teammateIDs.isEmpty)
        #expect(empty.labelIDs.isEmpty)
        #expect(DiveMetadataInheritance.planMerge(of: []) == nil)
        #expect(DiveMetadataInheritance.planMerge(of: [first]) == nil)
    }

    @Test("unmerge restores each source dive's own fields")
    func unmergeRestoresSourceMetadata() throws {
        let site = makeID("10")
        let teammateA = makeID("21")
        let teammateB = makeID("22")
        let primary = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            name: nil,
            teammateIDs: [teammateA],
            notes: "Primary notes",
            entry: nil,
            logbookRevision: 1
        )
        let absorbed = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(100)),
            name: "Absorbed",
            diveNumber: 5,
            diveSiteID: site,
            teammateIDs: [teammateB],
            notes: "Absorbed notes",
            entry: .other
        )

        let plan = DiveMetadataInheritance.planMerge(of: [primary, absorbed])!
        #expect(plan.primaryDiveID == primary.id)
        #expect(plan.orderedSourceMetadata.map(\.diveID) == [primary.id, absorbed.id])
        #expect(plan.orderedSourceMetadata.map(\.id) == [primary.id, absorbed.id])
        #expect(plan.mergedMetadata.name == "Absorbed")
        #expect(plan.mergedMetadata.notes == "Primary notes")
        #expect(plan.mergedMetadata.entry == .other)
        #expect(try roundTrip(plan) == plan)

        // The merged row inherited absorbed blanks and may have been edited since.
        var merged = plan.mergedMetadata.applied(to: primary)
        merged.notes = "Edited merged notes"
        merged.logbookRevision = 2

        let restored = DiveMetadataInheritance.restoreUnmerged([merged, absorbed], plan: plan)
        let restoredPrimary = restored.first { $0.id == primary.id }
        let restoredAbsorbed = restored.first { $0.id == absorbed.id }

        #expect(restoredPrimary?.name == nil)
        #expect(restoredPrimary?.diveNumber == nil)
        #expect(restoredPrimary?.diveSiteID == nil)
        #expect(restoredPrimary?.teammateIDs == [teammateA])
        #expect(restoredPrimary?.notes == "Primary notes")
        #expect(restoredPrimary?.entry == nil)
        #expect(restoredPrimary?.logbookRevision == 2)

        #expect(restoredAbsorbed == absorbed)
        #expect(restoredPrimary?.id == primary.id)
        #expect(restoredPrimary?.startDateTime == primary.startDateTime)

        // Dives not in the plan pass through unchanged.
        let unrelated = Dive(
            id: makeID("99"), createdAt: referenceDate, startDateTime: LocalDateTime(storedWallClock: referenceDate))
        let passthrough = DiveMetadataInheritance.restoreUnmerged([unrelated], plan: plan)
        #expect(passthrough == [unrelated])
    }

    @Test("split gives both halves the original metadata independently, and unsplit restores the original's own fields")
    func splitInheritanceAndRestoration() throws {
        let site = makeID("10")
        let teammate = makeID("21")
        let label = makeID("31")
        let original = Dive(
            id: makeID("01"),
            identityKind: .computerSource,
            sourceRecordIDs: [makeID("90")],
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site,
            teammateIDs: [teammate],
            labelIDs: [label],
            notes: "Original notes",
            conditions: DiveConditions(weather: "Sunny", visibility: UnitConversion.depth(20, in: .metres)),
            entry: .shore
        )

        let plan = DiveMetadataInheritance.planSplit(of: original)
        #expect(plan.originalDiveID == original.id)
        #expect(plan.originalMetadata == DiveMetadata(dive: original))
        #expect(plan.inheritedMetadata == DiveMetadata(dive: original))
        #expect(try roundTrip(plan) == plan)

        let secondHalfID = DeterministicUUID.splitDive(
            originalDiveID: original.id,
            splitPoint: DiveSplitPoint(sampleIndex: 50)
        )
        let secondHalfBase = Dive(
            id: secondHalfID,
            identityKind: .splitDerived,
            sourceRecordIDs: original.sourceRecordIDs,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(600))
        )
        var firstHalf = plan.inheritedMetadata.applied(to: original)
        var secondHalf = plan.inheritedMetadata.applied(to: secondHalfBase)

        #expect(DiveMetadata(dive: firstHalf) == DiveMetadata(dive: secondHalf))
        #expect(firstHalf.diveSiteID == site)
        #expect(secondHalf.teammateIDs == [teammate])
        #expect(secondHalf.labelIDs == [label])

        // Halves are independently editable.
        firstHalf.name = "First half"
        secondHalf.notes = "Second half notes"
        #expect(firstHalf.name == "First half")
        #expect(secondHalf.name == nil)

        // Unsplit puts the retained original dive back to its own pre-split fields.
        let restored = DiveMetadataInheritance.restoreUnsplit(firstHalf, plan: plan)
        #expect(restored.id == original.id)
        #expect(restored.name == nil)
        #expect(restored.notes == "Original notes")
        #expect(restored.conditions == original.conditions)
        #expect(restored.entry == .shore)
        #expect(restored.sourceRecordIDs == original.sourceRecordIDs)
        #expect(restored.identityKind == .computerSource)
    }

    @Test("merge keeps the earliest leadership and Own role; absorbed dives only fill blanks")
    func mergeLeadershipAndOwnRole() throws {
        let leader = DiveLeadership(role: .diveLeader, personID: makeID("51"))
        let instructor = DiveLeadership(role: .instructor, personID: makeID("52"))

        let earliest = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            leadership: nil,
            ownRole: .diveLeader
        )
        let absorbed = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(100)),
            leadership: instructor,
            ownRole: .student
        )

        // The earliest dive's own role wins; its blank leadership is filled by the absorbed dive.
        let merged = DiveMetadataInheritance.mergedMetadata(from: [absorbed, earliest])
        #expect(merged.leadership == instructor)
        #expect(merged.ownRole == .diveLeader)

        // When the earliest dive has leadership of its own, it wins.
        var leadingEarliest = earliest
        leadingEarliest.leadership = leader
        let keptEarliest = DiveMetadataInheritance.mergedMetadata(from: [absorbed, leadingEarliest])
        #expect(keptEarliest.leadership == leader)
        #expect(keptEarliest.ownRole == .diveLeader)

        // A merge plan captures both before applying, so Unmerge restores each side.
        let plan = try #require(DiveMetadataInheritance.planMerge(of: [leadingEarliest, absorbed]))
        #expect(plan.mergedMetadata.leadership == leader)
        #expect(plan.orderedSourceMetadata.first?.metadata.leadership == leader)
        #expect(plan.orderedSourceMetadata.last?.metadata.leadership == instructor)

        // Applying merged metadata carries the fields onto the merged row.
        let applied = plan.mergedMetadata.applied(to: leadingEarliest)
        #expect(applied.leadership == leader)
        #expect(applied.ownRole == .diveLeader)
    }

    @Test("a split copies leadership and Own role to both halves and Unsplit restores the original")
    func splitLeadershipAndOwnRole() throws {
        let leadership = DiveLeadership(role: .instructor, personID: makeID("61"))
        let original = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            leadership: leadership,
            ownRole: .student
        )
        let plan = DiveMetadataInheritance.planSplit(of: original)
        #expect(plan.inheritedMetadata.leadership == leadership)
        #expect(plan.inheritedMetadata.ownRole == .student)
        #expect(plan.originalMetadata == plan.inheritedMetadata)

        let secondHalfBase = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(600))
        )
        let firstHalf = plan.inheritedMetadata.applied(to: original)
        let secondHalf = plan.inheritedMetadata.applied(to: secondHalfBase)
        #expect(firstHalf.leadership == leadership)
        #expect(secondHalf.leadership == leadership)
        #expect(firstHalf.ownRole == .student)
        #expect(secondHalf.ownRole == .student)

        // Unsplit restores the retained dive's values even after an edit cleared them.
        var edited = firstHalf
        edited.leadership = nil
        edited.ownRole = nil
        let restored = DiveMetadataInheritance.restoreUnsplit(edited, plan: plan)
        #expect(restored.leadership == leadership)
        #expect(restored.ownRole == .student)

        #expect(try roundTrip(plan) == plan)
    }

    @Test("merge keeps the earliest Trip link; a split copies it to both halves and Unsplit restores it")
    func mergeAndSplitTripLink() throws {
        let tripA = makeID("71")
        let tripB = makeID("72")
        let earliest = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate)
        )
        let absorbed = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(100)),
            tripID: tripB
        )

        // The earliest dive's blank Trip is filled by the absorbed dive.
        let merged = DiveMetadataInheritance.mergedMetadata(from: [absorbed, earliest])
        #expect(merged.tripID == tripB)

        // When the earliest dive has its own Trip, it wins.
        var earliestWithTrip = earliest
        earliestWithTrip.tripID = tripA
        let plan = try #require(DiveMetadataInheritance.planMerge(of: [earliestWithTrip, absorbed]))
        #expect(plan.mergedMetadata.tripID == tripA)
        #expect(plan.orderedSourceMetadata.first?.metadata.tripID == tripA)
        #expect(plan.orderedSourceMetadata.last?.metadata.tripID == tripB)

        // Applying merged metadata carries the Trip onto the merged row.
        #expect(plan.mergedMetadata.applied(to: earliestWithTrip).tripID == tripA)

        // A split copies the Trip onto both halves and Unsplit restores the original.
        let splitPlan = DiveMetadataInheritance.planSplit(of: earliestWithTrip)
        #expect(splitPlan.inheritedMetadata.tripID == tripA)
        let secondHalfBase = Dive(
            id: makeID("03"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(600))
        )
        #expect(splitPlan.inheritedMetadata.applied(to: earliestWithTrip).tripID == tripA)
        #expect(splitPlan.inheritedMetadata.applied(to: secondHalfBase).tripID == tripA)

        var edited = splitPlan.inheritedMetadata.applied(to: earliestWithTrip)
        edited.tripID = nil
        #expect(DiveMetadataInheritance.restoreUnsplit(edited, plan: splitPlan).tripID == tripA)
        #expect(try roundTrip(splitPlan) == splitPlan)
    }

    @Test("merge keeps the earliest Operator override; a split copies it to both halves and Unsplit restores it")
    func mergeAndSplitOperatorOverride() throws {
        let operatorA = makeID("81")
        let operatorB = makeID("82")
        let earliest = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate)
        )
        let absorbed = Dive(
            id: makeID("02"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(100)),
            operatorOverrideID: operatorB
        )

        // The earliest dive's blank override is filled by the absorbed dive.
        let merged = DiveMetadataInheritance.mergedMetadata(from: [absorbed, earliest])
        #expect(merged.operatorOverrideID == operatorB)

        // When the earliest dive has its own override, it wins.
        var earliestWithOverride = earliest
        earliestWithOverride.operatorOverrideID = operatorA
        let plan = try #require(DiveMetadataInheritance.planMerge(of: [earliestWithOverride, absorbed]))
        #expect(plan.mergedMetadata.operatorOverrideID == operatorA)
        #expect(plan.orderedSourceMetadata.first?.metadata.operatorOverrideID == operatorA)
        #expect(plan.orderedSourceMetadata.last?.metadata.operatorOverrideID == operatorB)
        #expect(plan.mergedMetadata.applied(to: earliestWithOverride).operatorOverrideID == operatorA)

        // A split copies the override onto both halves and Unsplit restores it.
        let splitPlan = DiveMetadataInheritance.planSplit(of: earliestWithOverride)
        #expect(splitPlan.inheritedMetadata.operatorOverrideID == operatorA)
        let secondHalfBase = Dive(
            id: makeID("03"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(600))
        )
        #expect(splitPlan.inheritedMetadata.applied(to: secondHalfBase).operatorOverrideID == operatorA)

        var edited = splitPlan.inheritedMetadata.applied(to: earliestWithOverride)
        edited.operatorOverrideID = nil
        #expect(DiveMetadataInheritance.restoreUnsplit(edited, plan: splitPlan).operatorOverrideID == operatorA)
        #expect(try roundTrip(splitPlan) == splitPlan)
    }

    @Test("derivation metadata persisted before leadership existed decodes with both fields unset")
    func legacyDerivationPayloadDecodes() throws {
        let record = DiveDerivationRecord(
            splitRecord: DiveSplitRecord(
                originalDiveID: makeID("01"),
                secondHalfDiveID: makeID("02"),
                splitPoint: DiveSplitPoint(sampleIndex: 10),
                candidate: DiveSplitCandidate(
                    splitPoint: DiveSplitPoint(sampleIndex: 10),
                    surfaceRunStartIndex: 0,
                    surfaceRunEndIndex: 5,
                    surfaceDuration: DeviceDuration(seconds: 120),
                    firstHalfSampleCount: 10,
                    secondHalfSampleCount: 20
                ),
                metadataPlan: DiveMetadataInheritance.planSplit(
                    of: Dive(
                        id: makeID("01"),
                        createdAt: referenceDate,
                        startDateTime: LocalDateTime(storedWallClock: referenceDate)
                    )),
                originalDive: Dive(id: makeID("01"), createdAt: referenceDate),
                secondHalfDive: Dive(id: makeID("02"), createdAt: referenceDate),
                firstHalfRevision: 0,
                secondHalfRevision: 0,
                aliasSourceIdentities: [],
                createdAt: referenceDate
            ))

        // Strip the keys a pre-change build never wrote, at every nesting level.
        func strippingNewKeys(_ value: Any) -> Any {
            if let dictionary = value as? [String: Any] {
                var stripped = dictionary
                stripped.removeValue(forKey: "leadership")
                stripped.removeValue(forKey: "ownRole")
                stripped.removeValue(forKey: "tripID")
                stripped.removeValue(forKey: "operatorOverrideID")
                return stripped.mapValues(strippingNewKeys)
            }
            if let array = value as? [Any] {
                return array.map(strippingNewKeys)
            }
            return value
        }
        let encoded = try JSONEncoder().encode(record)
        let legacyObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let legacyData = try JSONSerialization.data(withJSONObject: strippingNewKeys(legacyObject))

        let decoded = try JSONDecoder().decode(DiveDerivationRecord.self, from: legacyData)
        let plan = try #require(decoded.splitRecord?.metadataPlan)
        #expect(plan.originalMetadata.leadership == nil)
        #expect(plan.originalMetadata.ownRole == nil)
        #expect(plan.inheritedMetadata.leadership == nil)
        #expect(plan.inheritedMetadata.ownRole == nil)
        #expect(decoded.splitRecord?.originalDive.leadership == nil)
        #expect(decoded.splitRecord?.originalDive.ownRole == nil)
        #expect(plan.originalMetadata.tripID == nil)
        #expect(plan.inheritedMetadata.tripID == nil)
        #expect(decoded.splitRecord?.originalDive.tripID == nil)
        #expect(plan.originalMetadata.operatorOverrideID == nil)
        #expect(plan.inheritedMetadata.operatorOverrideID == nil)
        #expect(decoded.splitRecord?.originalDive.operatorOverrideID == nil)
    }

    @Test("undo warns once logbook revision changed since the derived operation")
    func undoRevisionRule() {
        #expect(!MetadataUndo.requiresConfirmation(operationRevision: 2, currentRevision: 2))
        #expect(MetadataUndo.requiresConfirmation(operationRevision: 2, currentRevision: 3))
    }
}
