import Domain
import Foundation
import Testing

@Suite("Backup snapshots")
struct BackupSnapshotsTests {
    private final class MovableClock: AppClock, @unchecked Sendable {
        private let lock = NSLock()
        private var current = Date(timeIntervalSince1970: 1_800_000_000)
        var now: Date { lock.withLock { current } }
        func advance(days: Double) { lock.withLock { current = current.addingTimeInterval(days * 86_400) } }
    }

    private struct Setup {
        let store: InMemoryStore
        let clock = MovableClock()
        let directory = FileManager.default.temporaryDirectory.appending(path: "cards-snapshots-\(UUID().uuidString)")
        let snapshots: BackupSnapshots

        init(decks: [Deck] = [Deck(title: "Maths", createdAt: Date(timeIntervalSince1970: 1_800_000_000))]) {
            store = InMemoryStore(decks: decks)
            snapshots = BackupSnapshots(
                service: BackupService(decks: store, cards: store, reviews: store, clock: clock),
                decks: store, directory: directory, clock: clock)
        }
    }

    @Test("the first snapshot is taken, and a second the same day is not")
    func oncePerDay() async throws {
        let setup = Setup()
        #expect(try await setup.snapshots.snapshotIfDue())
        #expect(try await !setup.snapshots.snapshotIfDue())
        #expect(try setup.snapshots.snapshots().count == 1)
    }

    @Test("a new day takes a new snapshot")
    func nextDay() async throws {
        let setup = Setup()
        try await setup.snapshots.snapshotIfDue()
        setup.clock.advance(days: 1)
        #expect(try await setup.snapshots.snapshotIfDue())
        #expect(try setup.snapshots.snapshots().count == 2)
    }

    @Test("an empty library is not worth a snapshot")
    func emptyLibrary() async throws {
        let setup = Setup(decks: [])
        #expect(try await !setup.snapshots.snapshotIfDue())
        #expect(try setup.snapshots.snapshots().isEmpty)
    }

    @Test("only the newest snapshots are kept")
    func pruning() async throws {
        let setup = Setup()
        for _ in 0..<(BackupSnapshots.keepCount + 3) {
            try await setup.snapshots.takeSnapshot()
            setup.clock.advance(days: 1)
        }
        let kept = try setup.snapshots.snapshots()
        #expect(kept.count == BackupSnapshots.keepCount)
        #expect(
            kept.first?.takenAt
                == Date(timeIntervalSince1970: 1_800_000_000 + Double(BackupSnapshots.keepCount + 2) * 86_400))
    }

    @Test("a snapshot is a backup file that restores into an empty library")
    func restores() async throws {
        let setup = Setup()
        try await setup.snapshots.takeSnapshot()
        let file = try #require(try setup.snapshots.snapshots().first)

        let empty = InMemoryStore()
        let service = BackupService(decks: empty, cards: empty, reviews: empty, clock: setup.clock)
        let result = try await service.restore(from: Data(contentsOf: file.url))
        #expect(result.imported == ["Maths"])
    }

    @Test("other files in the folder are ignored")
    func ignoresOtherFiles() async throws {
        let setup = Setup()
        try await setup.snapshots.takeSnapshot()
        try Data().write(to: setup.directory.appending(path: "notes.txt"))
        try Data().write(to: setup.directory.appending(path: "Cards-garbage.json"))
        #expect(try setup.snapshots.snapshots().count == 1)
    }
}
