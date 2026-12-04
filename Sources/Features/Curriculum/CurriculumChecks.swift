public import Domain
public import Foundation

/// A finished check of decks against a revision guide, as kept on the device.
public struct CurriculumCheck: Codable, Equatable, Sendable {
    public struct Topic: Codable, Equatable, Sendable {
        public var title: String
        public var section: String?
        public var coverage: CurriculumCoverage
        /// The cards that cover it, by id, so the check still names them after other cards change.
        public var cardIDs: [UUID]
        public var note: String
    }

    public var checkedAt: Date
    /// The guide's file name, to show which guide was checked.
    public var guideName: String
    public var deckIDs: [UUID]
    public var summary: String
    public var topics: [Topic]
}

/// The latest curriculum check and the guide it was made from, kept as files with the app's other data, not synced,
/// so it can be reopened without paying again and checked again with the same guide. Files are written whole, so a
/// crash mid-write leaves the previous check.
public struct CurriculumChecks: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var checkFile: URL { directory.appending(path: "latest.json") }
    private var pdfFile: URL { directory.appending(path: "guide.pdf") }
    private var textFile: URL { directory.appending(path: "guide.txt") }

    public func latest() throws -> CurriculumCheck? {
        guard FileManager.default.fileExists(atPath: checkFile.path) else { return nil }
        return try JSONDecoder().decode(CurriculumCheck.self, from: Data(contentsOf: checkFile))
    }

    /// The guide the latest check was made from; nil if there is none.
    public func guide() throws -> CurriculumGuide? {
        if FileManager.default.fileExists(atPath: pdfFile.path) { return .pdf(try Data(contentsOf: pdfFile)) }
        if FileManager.default.fileExists(atPath: textFile.path) {
            return .text(try String(contentsOf: textFile, encoding: .utf8))
        }
        return nil
    }

    /// Keeps `check` as the latest, with its guide, replacing the previous check and guide.
    public func save(_ check: CurriculumCheck, guide: CurriculumGuide) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in [pdfFile, textFile] where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        switch guide {
        case .pdf(let data): try data.write(to: pdfFile, options: .atomic)
        case .text(let text): try Data(text.utf8).write(to: textFile, options: .atomic)
        }
        try JSONEncoder().encode(check).write(to: checkFile, options: .atomic)
    }
}
