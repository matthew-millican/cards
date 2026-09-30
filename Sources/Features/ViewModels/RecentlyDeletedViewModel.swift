public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class RecentlyDeletedViewModel {
    public struct Row: Identifiable, Equatable, Sendable {
        public let deck: Deck
        public let daysRemaining: Int
        public var id: UUID { deck.id }
    }

    public private(set) var rows: [Row] = []
    public var errorMessage: String?

    private let decks: any DeckRepository
    private let changes: ChangeTracker
    private let clock: any AppClock

    public init(decks: any DeckRepository, changes: ChangeTracker, clock: any AppClock) {
        self.decks = decks
        self.changes = changes
        self.clock = clock
    }

    public func load() async {
        do {
            try await decks.purgeExpired(now: clock.now)
            let now = clock.now
            rows = try await decks.deletedDecks().map { Row(deck: $0, daysRemaining: $0.daysUntilPurge(now: now) ?? 0) }
        } catch {
            errorMessage = DeckLibraryViewModel.message(for: error)
        }
    }

    public func restore(_ deck: Deck) async {
        await perform { try await self.decks.restore(id: deck.id, at: self.clock.now) }
    }

    /// Permanently deletes the deck and its cards. Cannot be undone.
    public func deletePermanently(_ deck: Deck) async {
        await perform { try await self.decks.purge(id: deck.id) }
    }

    private func perform(_ work: () async throws -> Void) async {
        do {
            try await work()
            changes.didChange()
            await load()
        } catch {
            errorMessage = DeckLibraryViewModel.message(for: error)
        }
    }
}
