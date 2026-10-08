public import Foundation

/// Copies of the library's database files, taken each time the app opens it, before anything can change it.
/// iCloud deletes a synced library from the device when it decides the account has changed, and changes not yet
/// uploaded would go with it; these copies mean nothing is lost for good. The newest `keepCount` are kept.
public struct LibraryCopies: Sendable {
    public static let keepCount = 3

    /// The library's main file. Its companions (the same name ending "-wal" and "-shm") are copied with it.
    public let library: URL
    public let directory: URL

    public init(library: URL, directory: URL) {
        self.library = library
        self.directory = directory
    }

    /// Copies the library into a folder named for `now`, then removes the oldest copies beyond `keepCount`. Does
    /// nothing if there is no library yet.
    public func copyBeforeOpening(now: Date) throws {
        guard FileManager.default.fileExists(atPath: library.path) else { return }
        let folder = directory.appending(path: Self.folderName(for: now))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in [library] + ["-wal", "-shm"].map({ URL(fileURLWithPath: library.path + $0) })
        where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.copyItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
        for old in try copies().dropFirst(Self.keepCount) { try FileManager.default.removeItem(at: old) }
    }

    /// The copies' folders, newest first.
    public func copies() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.hasDirectoryPath }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// A name that sorts in time order, such as "2026-10-08 14.05.09" (in UTC).
    private static func folderName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter.string(from: date)
    }
}
