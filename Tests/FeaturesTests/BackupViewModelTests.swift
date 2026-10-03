import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("BackupViewModel")
struct BackupViewModelTests {
    private func model(_ harness: Harness) -> BackupViewModel {
        BackupViewModel(environment: harness.environment(), changes: harness.changes)
    }

    private func file(containing text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "backup-\(UUID().uuidString).json")
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test("exporting prepares a JSON document and opens the save dialog")
    func export() async throws {
        let harness = Harness()
        try await harness.store.save(harness.deck("Maths"))
        let backup = model(harness)
        await backup.export(includingHistory: false)
        #expect(backup.isExporting)
        #expect((String(data: backup.document.data, encoding: .utf8) ?? "").contains("Maths"))
    }

    @Test("restoring a file adds its decks, reports what happened and refreshes other screens")
    func restore() async throws {
        let source = Harness()
        try await source.store.save(source.deck("Imported"))
        let sourceModel = model(source)
        await sourceModel.export(includingHistory: false)
        let url = try file(containing: (String(data: sourceModel.document.data, encoding: .utf8) ?? ""))
        defer { try? FileManager.default.removeItem(at: url) }

        let target = Harness()
        let backup = model(target)
        let revision = target.changes.revision
        await backup.restore(from: .success(url))

        #expect(try await target.store.decks().map(\.title) == ["Imported"])
        #expect(backup.notice == "Added 1 deck.")
        #expect(target.changes.revision == revision + 1)
    }

    @Test("a file that is not a backup shows an error and changes nothing")
    func badFile() async throws {
        let url = try file(containing: "not json")
        defer { try? FileManager.default.removeItem(at: url) }
        let harness = Harness()
        let backup = model(harness)
        await backup.restore(from: .success(url))
        #expect(backup.errorMessage == "This file is not a Cards backup.")
        #expect(backup.notice == nil)
    }

    @Test("cancelling the file picker does nothing")
    func cancelled() async {
        let backup = model(Harness())
        await backup.restore(from: .failure(CocoaError(.userCancelled)))
        #expect(backup.errorMessage == nil)
        #expect(backup.notice == nil)
    }

    @Test("a failed export shows an error, but cancelling the save dialog does not")
    func exportResult() {
        let backup = model(Harness())
        backup.exported(.failure(CocoaError(.userCancelled)))
        #expect(backup.errorMessage == nil)
        backup.exported(.failure(CocoaError(.fileWriteNoPermission)))
        #expect(backup.errorMessage == "The backup file could not be saved.")
        backup.errorMessage = nil
        backup.exported(.success(URL(fileURLWithPath: "/tmp/backup.json")))
        #expect(backup.errorMessage == nil)
    }

    @Test("the import summary says what was added and what was left alone")
    func summaries() {
        #expect(RestoreResult(imported: ["A"]).summary == "Added 1 deck.")
        #expect(
            RestoreResult(imported: ["A", "B"], skipped: ["C"]).summary
                == "Added 2 decks. 1 deck was already in your library and was left as it is.")
        #expect(
            RestoreResult(skipped: ["C", "D"]).summary
                == "No new decks were added. 2 decks were already in your library and were left as they are.")
        #expect(RestoreResult().summary == "No new decks were added.")
    }
}
