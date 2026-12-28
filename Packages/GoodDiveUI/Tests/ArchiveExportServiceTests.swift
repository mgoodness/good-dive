import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Store-backed archive export service")
struct ArchiveExportServiceTests {
    @Test("exports the store's archive zip to the destination directory and returns its URL")
    func exportsArchiveZip() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000a1")!,
            identityKind: .manual,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            startDateTime: LocalDateTime(storedWallClock: Date(timeIntervalSince1970: 1_700_100_000)),
            name: "Garden Wall"
        )
        try await store.saveDive(dive)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("good-dive-export-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let exportedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let service = StoreExportArchiveService(
            store: store,
            directory: directory,
            appVersion: "1.2.3",
            now: { exportedAt }
        )
        let url = try await service.exportArchive()

        #expect(url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
        #expect(url.pathExtension == "zip")
        #expect(FileManager.default.fileExists(atPath: url.path))

        let data = try Data(contentsOf: url)
        #expect(data.starts(with: Array("PK".utf8)))
        let zip = try ZipArchive.read(data)
        let manifestData = try #require(zip.entry(named: "manifest.json"))
        let manifest = try JSONDecoder().decode(ArchiveManifest.self, from: manifestData)
        #expect(manifest.schemaVersion == ArchiveManifest.currentSchemaVersion)
        #expect(manifest.exportDate == exportedAt)
        #expect(manifest.appVersion == "1.2.3")
        let divesData = try #require(zip.entry(named: "tables/dives.json"))
        let archivedDives = try JSONDecoder().decode([Dive].self, from: divesData)
        #expect(archivedDives == [dive])
    }
}
