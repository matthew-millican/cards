public import Foundation

/// A dictionary-backed implementation of the repositories with the same rules as the real store.
/// For SwiftUI previews and unit tests; nothing is persisted.
public actor InMemoryStore: DeckRepository, CardRepository, ReviewRepository, CurriculumCheckRepository {
    private var deckStore: [UUID: Deck] = [:]
    private var cardStore: [UUID: Card] = [:]
    private var stateStore: [UUID: MemoryState] = [:]
    private var eventStore: [ReviewEvent] = []
    private var checkStore: [UUID: CurriculumCheck] = [:]
    private var guideStore: [UUID: CurriculumGuide] = [:]

    public init(decks: [Deck] = [], cards: [Card] = []) {
        deckStore = Dictionary(uniqueKeysWithValues: decks.map { ($0.id, $0) })
        cardStore = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
    }

    // MARK: DeckRepository

    public func decks() async throws -> [Deck] {
        deckStore.values.filter { !$0.isDeleted }.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func deletedDecks() async throws -> [Deck] {
        deckStore.values.filter(\.isDeleted).sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    public func deck(id: UUID) async throws -> Deck? { deckStore[id] }

    public func save(_ deck: Deck) async throws {
        let clean = try deck.validatedForSave()
        deckStore[clean.id] = clean
        let valid = Set(clean.outcomes.map(\.id))
        for id in cardStore.keys where cardStore[id]?.deckID == clean.id {
            cardStore[id]?.outcomeIDs.removeAll { !valid.contains($0) }
        }
    }

    public func softDelete(id: UUID, at date: Date) async throws {
        try update(id) {
            $0.deletedAt = date
            $0.updatedAt = date
        }
    }

    public func restore(id: UUID, at date: Date) async throws {
        try update(id) {
            $0.deletedAt = nil
            $0.updatedAt = date
        }
    }

    public func purge(id: UUID) async throws {
        guard deckStore[id] != nil else { throw AppError.notFound }
        remove(deckID: id)
    }

    @discardableResult
    public func purgeExpired(now: Date) async throws -> Int {
        let expired = deckStore.values.filter { $0.isExpired(now: now) }
        for deck in expired { remove(deckID: deck.id) }
        return expired.count
    }

    public func cardCounts() async throws -> [UUID: Int] {
        cardStore.values.reduce(into: [:]) { $0[$1.deckID, default: 0] += 1 }
    }

    // MARK: CardRepository

    public func card(id: UUID) async throws -> Card? { cardStore[id] }

    public func cards(deckID: UUID) async throws -> [Card] {
        cardStore.values.filter { $0.deckID == deckID }.sorted { $0.createdAt < $1.createdAt }
    }

    public func save(_ card: Card) async throws {
        guard let deck = deckStore[card.deckID] else { throw AppError.notFound }
        let clean = try card.validatedForSave(in: deck)
        cardStore[clean.id] = clean
    }

    public func saveAll(_ cards: [Card]) async throws {
        var clean: [Card] = []
        for card in cards {
            guard let deck = deckStore[card.deckID] else { throw AppError.notFound }
            clean.append(try card.validatedForSave(in: deck))
        }
        for card in clean { cardStore[card.id] = card }
    }

    public func delete(id: UUID) async throws {
        guard cardStore.removeValue(forKey: id) != nil else { throw AppError.notFound }
        stateStore[id] = nil
        eventStore.removeAll { $0.cardID == id }
    }

    // MARK: ReviewRepository

    public func record(_ event: ReviewEvent, state: MemoryState) async throws {
        guard cardStore[event.cardID] != nil else { throw AppError.notFound }
        eventStore.append(event)
        stateStore[event.cardID] = state
    }

    public func memoryStates() async throws -> [UUID: MemoryState] { stateStore }

    public func events(deckID: UUID) async throws -> [ReviewEvent] {
        eventStore.filter { $0.deckID == deckID }.sorted { $0.reviewedAt < $1.reviewedAt }
    }

    public func resetSchedule(cardID: UUID) async throws {
        guard cardStore[cardID] != nil else { throw AppError.notFound }
        stateStore[cardID] = nil
    }

    public func restore(events: [ReviewEvent], states: [UUID: MemoryState]) async throws {
        eventStore += events
        stateStore.merge(states) { _, restored in restored }
    }

    // MARK: CurriculumCheckRepository

    public func curriculumChecks() async throws -> [CurriculumCheck] {
        checkStore.values.sorted { $0.checkedAt > $1.checkedAt }
    }

    public func curriculumGuide(id: UUID) async throws -> CurriculumGuide? { guideStore[id] }

    public func save(_ check: CurriculumCheck, guide: CurriculumGuide?) async throws {
        if let guide { guideStore[check.guideID] = guide }
        checkStore[check.id] = check
    }

    public func deleteCurriculumCheck(id: UUID) async throws {
        guard let check = checkStore.removeValue(forKey: id) else { throw AppError.notFound }
        if !checkStore.values.contains(where: { $0.guideID == check.guideID }) { guideStore[check.guideID] = nil }
    }

    // MARK: Helpers

    private func update(_ id: UUID, _ change: (inout Deck) -> Void) throws {
        guard var deck = deckStore[id] else { throw AppError.notFound }
        change(&deck)
        deckStore[id] = deck
    }

    private func remove(deckID: UUID) {
        deckStore[deckID] = nil
        for card in cardStore.values where card.deckID == deckID { stateStore[card.id] = nil }
        cardStore = cardStore.filter { $0.value.deckID != deckID }
        eventStore.removeAll { $0.deckID == deckID }
    }
}
