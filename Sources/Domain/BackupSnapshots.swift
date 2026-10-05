public import Foundation

/// Keeps a copy of the whole library, with review history, once a day in a folder on this device, so a bad edit,
/// import or bug can be undone. A snapshot is an ordinary backup file, so it can be restored with Import Library.
public struct BackupSnapshots: Sendable {
    public struct Snapshot: Equatable, Sendable {
        public let url: URL
        public let takenAt: Date
    }

    /// How many snapshots are kept. Older ones are deleted.
    public static let keepCount = 14

    private static let filePrefix = "Cards-"
    private static let fileExtension = "json"

    /// The folder the snapshots are kept in.
    public let directory: URL

    private let service: BackupService
    private let decks: any DeckRepository
    private let clock: any AppClock

    public init(service: BackupService, decks: any DeckRepository, directory: URL, clock: any AppClock) {
        self.service = service
        self.decks = decks
        self.directory = directory
        self.clock = clock
    }

    /// Takes a snapshot unless one was already taken today or the library is empty. Returns whether it did.
    @discardableResult
    public func snapshotIfDue() async throws -> Bool {
        let now = clock.now
        let alreadyToday = try snapshots().first.map { Calendar.current.isDate($0.takenAt, inSameDayAs: now) } ?? false
        guard !alreadyToday, try await !decks.decks().isEmpty else { return false }
        try await takeSnapshot()
        return true
    }

    /// Takes a snapshot now, whether or not one was taken today.
    public func takeSnapshot() async throws {
        let data = try await service.export(includingHistory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: Self.fileName(for: clock.now)), options: .atomic)
        try prune()
    }

    /// The snapshots on this device, newest first.
    public func snapshots() throws -> [Snapshot] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return files.compactMap { url in
            Self.date(fromFileName: url.lastPathComponent).map { Snapshot(url: url, takenAt: $0) }
        }
        .sorted { $0.takenAt > $1.takenAt }
    }

    private func prune() throws {
        for old in try snapshots().dropFirst(Self.keepCount) { try FileManager.default.removeItem(at: old.url) }
    }

    // MARK: File names

    /// For example `Cards-20261005-153000.json`, in UTC so the names sort in time order.
    private static func fileName(for date: Date) -> String {
        "\(filePrefix)\(formatter.string(from: date)).\(fileExtension)"
    }

    private static func date(fromFileName name: String) -> Date? {
        guard name.hasPrefix(filePrefix), name.hasSuffix(".\(fileExtension)") else { return nil }
        return formatter.date(from: String(name.dropFirst(filePrefix.count).dropLast(fileExtension.count + 1)))
    }

    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }
}
