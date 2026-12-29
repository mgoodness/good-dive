#if canImport(SwiftData)
    import Testing
    import GoodDiveDomain
    import GoodDiveStoreContract
    @testable import GoodDivePersistence

    @Suite("GoodDiveStore contract (SwiftData)")
    struct SwiftDataContractTests {
        private let contract = GoodDiveStoreContract {
            try SwiftDataGoodDiveStore.inMemory()
        }

        @Test("an empty store starts empty")
        func emptyStoreStartsEmpty() async throws {
            try await contract.emptyStoreStartsEmpty()
        }

        @Test("dive CRUD and ordering")
        func diveCRUDAndOrdering() async throws {
            try await contract.diveCRUDAndOrdering()
        }

        @Test("dive queries filter by metadata and dates")
        func diveQueriesFilterByMetadataAndDates() async throws {
            try await contract.diveQueriesFilterByMetadataAndDates()
        }

        @Test("dive leadership and Own role persist, filter and survive re-import")
        func diveLeadershipAndOwnRolePersist() async throws {
            try await contract.diveLeadershipAndOwnRolePersist()
        }

        @Test("dive Operator override resolves the effective Operator and survives re-import")
        func diveOperatorOverrideResolvesEffectiveOperator() async throws {
            try await contract.diveOperatorOverrideResolvesEffectiveOperator()
        }

        @Test("source record bundle upsert is idempotent and preserves logbook")
        func sourceRecordBundleUpsertIsIdempotentAndPreservesLogbook() async throws {
            try await contract.sourceRecordBundleUpsertIsIdempotentAndPreservesLogbook()
        }

        @Test("re-import keeps a corrected dive start")
        func reimportKeepsCorrectedDiveStart() async throws {
            try await contract.reimportKeepsCorrectedDiveStart()
        }

        @Test("source record bundle commits atomically and rejects invalid chunks")
        func sourceRecordBundleCommitsAtomicallyAndRejectsInvalidChunks() async throws {
            try await contract.sourceRecordBundleCommitsAtomicallyAndRejectsInvalidChunks()
        }

        @Test("alias resolution and tombstone visibility")
        func aliasResolutionAndTombstoneVisibility() async throws {
            try await contract.aliasResolutionAndTombstoneVisibility()
        }

        @Test("gas data CRUD and child queries")
        func gasDataCRUDAndChildQueries() async throws {
            try await contract.gasDataCRUDAndChildQueries()
        }

        @Test("re-import does not resurrect a deleted gas supply")
        func reimportDoesNotResurrectDeletedGasSupply() async throws {
            try await contract.reimportDoesNotResurrectDeletedGasSupply()
        }

        @Test("deleting a primary gas supply promotes the earliest remaining supply")
        func deleteGasSupplyPromotesEarliestRemainingPrimary() async throws {
            try await contract.deleteGasSupplyPromotesEarliestRemainingPrimary()
        }

        @Test("equipment, weight checks and metadata CRUD")
        func equipmentWeightChecksAndMetadataCRUD() async throws {
            try await contract.equipmentWeightChecksAndMetadataCRUD()
        }

        @Test("operator records support CRUD")
        func operatorRecordsCRUD() async throws {
            try await contract.operatorRecordsCRUD()
        }

        @Test("trip records support CRUD and dive links")
        func tripRecordsCRUD() async throws {
            try await contract.tripRecordsCRUD()
        }

        @Test("deleting a Person unlinks teammates, Dive leader and Instructor and bumps revisions")
        func deletingPersonUnlinksAndBumpsRevisions() async throws {
            try await contract.deletingPersonUnlinksAndBumpsRevisions()
        }

        @Test("deleting an Operator clears Trip references and Dive overrides")
        func deletingOperatorClearsTripAndDiveOverrides() async throws {
            try await contract.deletingOperatorClearsTripAndDiveOverrides()
        }

        @Test("deleting a Trip unlinks its Dives without deleting them")
        func deletingTripUnlinksDives() async throws {
            try await contract.deletingTripUnlinksDives()
        }

        @Test("overrides persist across reimport")
        func overridesPersistAcrossReimport() async throws {
            try await contract.overridesPersistAcrossReimport()
        }

        @Test("split/merge derivation records round-trip")
        func derivationRecordsCRUD() async throws {
            try await contract.derivationRecordsCRUD()
        }

        @Test("dive deletion allows reimport")
        func diveDeletionAllowsReimport() async throws {
            try await contract.diveDeletionAllowsReimport()
        }

        @Test("merged dive deletion removes the derivation group")
        func mergedDiveDeletionRemovesGroup() async throws {
            try await contract.mergedDiveDeletionRemovesGroup()
        }

        @Test("dive computer registry persists name and metadata")
        func diveComputerRegistryPersistsNameAndMetadata() async throws {
            try await contract.diveComputerRegistryPersistsNameAndMetadata()
        }

        @Test("settings round-trip")
        func settingsRoundTrip() async throws {
            try await contract.settingsRoundTrip()
        }
    }
#endif
