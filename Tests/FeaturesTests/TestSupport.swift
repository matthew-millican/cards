import Domain
import Foundation

@testable import Features

/// A clock the test can move.
final class TestClock: AppClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }

    var now: Date { lock.withLock { current } }

    func advance(days: Double) { advance(seconds: days * 86_400) }

    func advance(seconds: Double) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

/// A repository that can be told to fail, to exercise error paths.
actor FailingDeckRepository: DeckRepository {
    func decks() async throws -> [Deck] { throw AppError.storage("boom") }
    func deletedDecks() async throws -> [Deck] { throw AppError.storage("boom") }
    func deck(id: UUID) async throws -> Deck? { throw AppError.storage("boom") }
    func save(_ deck: Deck) async throws { throw AppError.storage("boom") }
    func softDelete(id: UUID, at date: Date) async throws { throw AppError.storage("boom") }
    func restore(id: UUID, at date: Date) async throws { throw AppError.storage("boom") }
    func purge(id: UUID) async throws { throw AppError.storage("boom") }
    func purgeExpired(now: Date) async throws -> Int { throw AppError.storage("boom") }
    func cardCounts() async throws -> [UUID: Int] { throw AppError.storage("boom") }
}

/// A review repository whose writes fail.
actor FailingReviewRepository: ReviewRepository {
    func record(_ event: ReviewEvent, state: MemoryState) async throws { throw AppError.storage("boom") }
    func memoryStates() async throws -> [UUID: MemoryState] { [:] }
    func events(deckID: UUID) async throws -> [ReviewEvent] { [] }
    func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws { throw AppError.storage("boom") }
}

@MainActor
struct Harness {
    let clock = TestClock()
    let store: InMemoryStore
    let changes = ChangeTracker()

    init(decks: [Deck] = [], cards: [Card] = []) {
        store = InMemoryStore(decks: decks, cards: cards)
    }

    func deck(_ title: String = "Deck", tags: [String] = [], outcomes: [String] = [], status: DeckStatus = .active)
        -> Deck
    {
        Deck(
            title: title, tags: tags, outcomes: outcomes.map { LearningOutcome(text: $0) }, status: status,
            createdAt: clock.now)
    }

    func mcCard(deckID: UUID, prompt: String = "Q?", outcomeIDs: [UUID] = []) -> Card {
        let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B")]
        return Card(
            deckID: deckID,
            content: .multipleChoice(prompt: prompt, options: options, correctOptionID: options[0].id),
            outcomeIDs: outcomeIDs, createdAt: clock.now)
    }

    var environment: AppEnvironment {
        AppEnvironment(decks: store, cards: store, reviews: store, clock: clock)
    }

    func library() -> DeckLibraryViewModel {
        DeckLibraryViewModel(decks: store, changes: changes, clock: clock)
    }
}
