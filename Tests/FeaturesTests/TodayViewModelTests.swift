import Domain
import Foundation
import Scheduling
import Testing

@testable import Features

@MainActor
@Suite("TodayViewModel")
struct TodayViewModelTests {
    @Test("counts what is ready across active decks, lists those decks most first, and skips other decks")
    func ready() async throws {
        let harness = Harness()
        let big = harness.deck("Big")
        let small = harness.deck("Small")
        let empty = harness.deck("Empty")
        let completed = harness.deck("Done", status: .completed)
        for deck in [big, small, empty, completed] { try await harness.store.save(deck) }
        for _ in 0..<3 { try await harness.store.save(harness.mcCard(deckID: big.id)) }
        try await harness.store.save(harness.mcCard(deckID: small.id))
        try await harness.store.save(harness.mcCard(deckID: completed.id))

        let today = TodayViewModel(environment: harness.environment())
        await today.load()
        #expect(today.ready == StudyQueue.Ready(due: 0, new: 4))
        #expect(today.decksWithCards.map(\.deck.title) == ["Big", "Small"])
        #expect(today.readyByDeck[big.id] == StudyQueue.Ready(due: 0, new: 3))
        #expect(today.readyByDeck[empty.id]?.total == 0)
        #expect(today.readyByDeck[completed.id] == nil)
        #expect(today.hasActiveDecks)
    }

    @Test("a review today and yesterday makes a two-day streak")
    func streak() async throws {
        let harness = Harness()
        let deck = harness.deck()
        let card = harness.mcCard(deckID: deck.id)
        try await harness.store.save(deck)
        try await harness.store.save(card)
        try await harness.recordReview(card, .correct, daysAgo: 1)
        try await harness.recordReview(card, .correct, daysAgo: 0)

        let today = TodayViewModel(environment: harness.environment())
        await today.load()
        #expect(today.streak == 2)
    }

    @Test("exams still to come are listed soonest first; past exams are not")
    func exams() async throws {
        let harness = Harness()
        var later = harness.deck("Later")
        later.examDate = harness.clock.now.addingTimeInterval(20 * 86_400)
        var sooner = harness.deck("Sooner")
        sooner.examDate = harness.clock.now.addingTimeInterval(3 * 86_400)
        var past = harness.deck("Past")
        past.examDate = harness.clock.now.addingTimeInterval(-3 * 86_400)
        for deck in [later, sooner, past] { try await harness.store.save(deck) }

        let today = TodayViewModel(environment: harness.environment())
        await today.load()
        #expect(today.exams.map(\.deck.title) == ["Sooner", "Later"])
        #expect(today.exams.map(\.daysLeft) == [3, 20])
    }

    @Test("with no active decks there is nothing to study")
    func noDecks() async throws {
        let harness = Harness()
        try await harness.store.save(harness.deck("Done", status: .completed))
        let today = TodayViewModel(environment: harness.environment())
        await today.load()
        #expect(today.hasLoaded)
        #expect(!today.hasActiveDecks)
        #expect(today.ready.total == 0)
    }
}
