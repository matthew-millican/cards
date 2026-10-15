public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class RecentlyDeletedViewModel: ViewModel {
    public struct Row: Identifiable, Equatable, Sendable {
        public let deck: Deck
        public let daysRemaining: Int
        public var id: UUID { deck.id }
    }

    public private(set) var rows: [Row] = []
    public var errorMessage: String?

    let changes: ChangeTracker
    private let decks: any DeckRepository
    private let clock: any AppClock

    public init(decks: any DeckRepository, changes: ChangeTracker, clock: any AppClock) {
        self.decks = decks
        self.changes = changes
        self.clock = clock
    }

    public func load() async {
        await attempt {
            try await decks.purgeExpired(now: clock.now)
            let now = clock.now
            rows = try await decks.deletedDecks().map { Row(deck: $0, daysRemaining: $0.daysUntilPurge(now: now) ?? 0) }
        }
    }

    public func restore(_ deck: Deck) async {
        if await mutate({ try await decks.restore(id: deck.id, at: clock.now) }) { await load() }
    }

    /// Permanently deletes the deck and its cards. Cannot be undone.
    public func deletePermanently(_ deck: Deck) async {
        if await mutate({ try await decks.purge(id: deck.id) }) { await load() }
    }

    /// Permanently deletes every deck here, with their cards. A deck that cannot be deleted is reported, and does not
    /// stop the others. Cannot be undone.
    public func deleteAll() async {
        for row in rows { await mutate { try await decks.purge(id: row.deck.id) } }
        await load()
    }
}
