public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class DeckLibraryViewModel: ViewModel {
    public struct Row: Identifiable, Equatable, Sendable {
        public let deck: Deck
        public let cardCount: Int
        public var id: UUID { deck.id }
    }

    public private(set) var rows: [Row] = []
    public private(set) var deletedCount = 0
    public private(set) var hasLoaded = false
    public var searchText = ""
    public var statusFilter = DeckStatus.active
    public var selectedTag: String?
    public var errorMessage: String?

    let changes: ChangeTracker
    private let decks: any DeckRepository
    private let clock: any AppClock

    public init(decks: any DeckRepository, changes: ChangeTracker, clock: any AppClock) {
        self.decks = decks
        self.changes = changes
        self.clock = clock
    }

    /// Rows matching the status, tag and search filters. Search looks at title, tags and outcomes.
    public var visibleRows: [Row] {
        let query = searchText.trimmed
        return rows.filter { row in
            let deck = row.deck
            return deck.status == statusFilter
                && (selectedTag.map(deck.tags.contains) ?? true)
                && (query.isEmpty
                    || deck.title.localizedStandardContains(query)
                    || deck.tags.contains { $0.localizedStandardContains(query) }
                    || deck.outcomes.contains { $0.text.localizedStandardContains(query) })
        }
    }

    /// Tags used by decks in the current status filter, alphabetically.
    public var availableTags: [String] {
        Set(rows.filter { $0.deck.status == statusFilter }.flatMap(\.deck.tags)).sorted()
    }

    public func load() async {
        await attempt {
            try await decks.purgeExpired(now: clock.now)
            let counts = try await decks.cardCounts()
            rows = try await decks.decks().map { Row(deck: $0, cardCount: counts[$0.id] ?? 0) }
            deletedCount = try await decks.deletedDecks().count
            if let selectedTag, !availableTags.contains(selectedTag) { self.selectedTag = nil }
            hasLoaded = true
        }
    }

    public func setStatus(_ status: DeckStatus, for deck: Deck) async {
        await mutate { try await decks.save(deck.withStatus(status, at: clock.now)) }
    }

    /// Creates an empty deck titled `title` (shortened if too long), or returns nil and shows why it could not be.
    public func createDeck(titled title: String) async -> Deck? {
        let deck = Deck(title: String(title.trimmed.prefix(Deck.maxTitleLength)), createdAt: clock.now)
        return await mutate { try await decks.save(deck) } ? deck : nil
    }

    /// Moves the deck to Recently Deleted.
    public func delete(_ deck: Deck) async {
        await mutate { try await decks.softDelete(id: deck.id, at: clock.now) }
    }
}
