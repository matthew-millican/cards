public import Domain
public import Foundation

/// A card the AI suggested for a deck, and whether the user means to keep it.
public struct Suggestion: Codable, Equatable, Sendable, Identifiable {
    /// The card as it would be added: in the deck, linked to its outcomes and its source pages.
    public var card: Card
    public var isKept = true
    public var id: UUID { card.id }

    public init(card: Card, isKept: Bool = true) {
        self.card = card
        self.isKept = isKept
    }
}

/// The suggestions for one deck that have not been added or discarded yet.
public struct SuggestionDraft: Codable, Equatable, Sendable {
    public var deckID: UUID
    public var suggestions: [Suggestion] = []
    /// Suggestions the AI made that were not valid cards, so were left out.
    public var unusable = 0
    /// Pages whose request failed, so they can be tried again.
    public var failedPages: [ClosedRange<Int>] = []

    public init(deckID: UUID) {
        self.deckID = deckID
    }
}

/// Suggested cards waiting for review, kept as a file per deck, so a quit or a crash never loses a generation that
/// was paid for. Files are written whole, so a crash mid-write leaves the previous version.
public struct SuggestionDrafts: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func draft(for deckID: UUID) throws -> SuggestionDraft? {
        let url = file(for: deckID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(SuggestionDraft.self, from: Data(contentsOf: url))
    }

    public func save(_ draft: SuggestionDraft) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(draft).write(to: file(for: draft.deckID), options: .atomic)
    }

    public func remove(deckID: UUID) throws {
        let url = file(for: deckID)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    /// Removes the drafts of decks that no longer exist, such as ones deleted for good. Decks in Recently Deleted
    /// keep theirs, in case they are restored.
    public func removeOrphans(decks: any DeckRepository) async throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let kept = Set(try await (decks.decks() + decks.deletedDecks()).map(\.id))
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            guard let deckID = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                !kept.contains(deckID)
            else { continue }
            try FileManager.default.removeItem(at: file)
        }
    }

    private func file(for deckID: UUID) -> URL {
        directory.appending(path: "\(deckID.uuidString).json")
    }
}
