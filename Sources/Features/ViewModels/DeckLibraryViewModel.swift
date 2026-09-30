public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class DeckLibraryViewModel {
    public struct Row: Identifiable, Equatable, Sendable {
        public let deck: Deck
        public let cardCount: Int
        public var id: UUID { deck.id }
    }

    public enum StatusFilter: String, CaseIterable, Identifiable, Sendable {
        case active = "Active"
        case completed = "Completed"
        case archived = "Archived"

        public var id: String { rawValue }

        var status: DeckStatus {
            switch self {
            case .active: .active
            case .completed: .completed
            case .archived: .archived
            }
        }
    }

    public private(set) var rows: [Row] = []
    public private(set) var deletedCount = 0
    public private(set) var hasLoaded = false
    public var searchText = ""
    public var statusFilter: StatusFilter = .active
    public var selectedTag: String?
    public var errorMessage: String?

    private let decks: any DeckRepository
    private let changes: ChangeTracker
    private let clock: any AppClock

    public init(decks: any DeckRepository, changes: ChangeTracker, clock: any AppClock) {
        self.decks = decks
        self.changes = changes
        self.clock = clock
    }

    /// Rows matching the status, tag and search filters. Search looks at title, tags and outcomes.
    public var visibleRows: [Row] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.filter { row in
            guard row.deck.status == statusFilter.status else { return false }
            if let selectedTag, !row.deck.tags.contains(selectedTag) { return false }
            guard !query.isEmpty else { return true }
            return row.deck.title.localizedStandardContains(query)
                || row.deck.tags.contains { $0.localizedStandardContains(query) }
                || row.deck.outcomes.contains { $0.text.localizedStandardContains(query) }
        }
    }

    /// Tags used by decks in the current status filter, alphabetically.
    public var availableTags: [String] {
        let inStatus = rows.filter { $0.deck.status == statusFilter.status }
        return Set(inStatus.flatMap(\.deck.tags)).sorted()
    }

    public func count(for filter: StatusFilter) -> Int {
        rows.filter { $0.deck.status == filter.status }.count
    }

    public func load() async {
        do {
            try await decks.purgeExpired(now: clock.now)
            let all = try await decks.decks()
            let counts = try await decks.cardCounts()
            rows = all.map { Row(deck: $0, cardCount: counts[$0.id] ?? 0) }
            deletedCount = try await decks.deletedDecks().count
            if let selectedTag, !availableTags.contains(selectedTag) { self.selectedTag = nil }
            hasLoaded = true
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    public func setStatus(_ status: DeckStatus, for deck: Deck) async {
        do {
            try await decks.save(deck.withStatus(status, at: clock.now))
            changes.didChange()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// Moves the deck to Recently Deleted.
    public func delete(_ deck: Deck) async {
        do {
            try await decks.softDelete(id: deck.id, at: clock.now)
            changes.didChange()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    static func message(for error: any Error) -> String {
        (error as? AppError)?.userMessage ?? "Something went wrong."
    }
}
