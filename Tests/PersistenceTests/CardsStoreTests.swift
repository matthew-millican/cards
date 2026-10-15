import Domain
import Foundation
import Testing

@testable import Persistence

extension SwiftDataSuite {
    @Suite("CardsStore")
    struct CardsStoreTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        private func makeStore() throws -> CardsStore { try SwiftDataSuite.makeStore() }

        private func makeDeck(_ title: String = "Stats", outcomes: [LearningOutcome] = []) -> Deck {
            Deck(
                title: title, tags: ["maths"], outcomes: outcomes, examDate: now.addingTimeInterval(86_400),
                createdAt: now)
        }

        private func mcCard(deckID: UUID, outcomeIDs: [UUID] = [], prompt: String = "$1+1$?") -> Card {
            let options = [ChoiceOption(text: "1"), ChoiceOption(text: "2")]
            return Card(
                deckID: deckID,
                content: .multipleChoice(prompt: prompt, options: options, correctOptionID: options[1].id),
                explanation: "Because.", outcomeIDs: outcomeIDs, createdAt: now)
        }

        private func freeCard(deckID: UUID) -> Card {
            Card(
                deckID: deckID,
                content: .freeText(
                    prompt: "Define variance.", referenceAnswer: "E[(X-μ)²]", gradingNotes: "accept any form"),
                createdAt: now)
        }

        @Test("a card left out of ambient mode is saved so, and can be put back")
        func showsInAmbient() async throws {
            let store = try makeStore()
            let deck = makeDeck()
            try await store.save(deck)
            var card = mcCard(deckID: deck.id)
            card.showsInAmbient = false
            try await store.save(card)
            #expect(try await store.card(id: card.id)?.showsInAmbient == false)

            card.showsInAmbient = true
            try await store.save(card)
            #expect(try await store.card(id: card.id)?.showsInAmbient == true)
        }

        @Test("a card's source is saved with it, can be cleared, and goes when the card is deleted")
        func cardSource() async throws {
            let store = try makeStore()
            let deck = makeDeck()
            try await store.save(deck)
            var card = mcCard(deckID: deck.id)
            card.source = CardSource(document: "Lecture 3.pdf", pages: 12...13)
            try await store.save(card)
            #expect(try await store.card(id: card.id)?.source == card.source)
            #expect(try await store.cards(deckID: deck.id).first?.source == card.source)

            card.source = nil
            try await store.save(card)
            #expect(try await store.card(id: card.id)?.source == nil)

            card.source = CardSource(document: "Lecture 3.pdf", pages: 4...4)
            try await store.save(card)
            try await store.delete(id: card.id)
            try await store.save(card)  // saved again with the same id
            #expect(try await store.card(id: card.id)?.source == card.source)
        }

        @Test("saving several cards saves all of them, or none if any is invalid")
        func saveAll() async throws {
            let store = try makeStore()
            let deck = makeDeck()
            try await store.save(deck)
            let good = [mcCard(deckID: deck.id, prompt: "One?"), mcCard(deckID: deck.id, prompt: "Two?")]
            try await store.saveAll(good)
            #expect(try await store.cards(deckID: deck.id).count == 2)

            let invalid = Card(
                deckID: deck.id, content: .freeText(prompt: "", referenceAnswer: "", gradingNotes: nil), createdAt: now)
            await #expect(throws: AppError.self) {
                try await store.saveAll([mcCard(deckID: deck.id, prompt: "Three?"), invalid])
            }
            #expect(try await store.cards(deckID: deck.id).count == 2)
        }

        @Test("a saved deck is read back unchanged, including outcomes and exam date")
        func deckRoundTrip() async throws {
            let store = try makeStore()
            let deck = makeDeck(outcomes: [LearningOutcome(text: "Define variance")])
            try await store.save(deck)
            #expect(try await store.deck(id: deck.id) == deck)
            #expect(try await store.decks() == [deck])
        }

        @Test("saving again updates in place instead of duplicating")
        func updateInPlace() async throws {
            let store = try makeStore()
            var deck = makeDeck()
            try await store.save(deck)
            deck.title = "Statistics"
            deck.updatedAt = now.addingTimeInterval(10)
            try await store.save(deck)
            let all = try await store.decks()
            #expect(all.count == 1)
            #expect(all.first?.title == "Statistics")
        }

        @Test("saving cleans the deck: trims title and normalises tags")
        func savesCleaned() async throws {
            let store = try makeStore()
            var deck = makeDeck(" Stats  ")
            deck.tags = ["  Maths", "maths"]
            try await store.save(deck)
            let saved = try #require(try await store.deck(id: deck.id))
            #expect(saved.title == "Stats")
            #expect(saved.tags == ["maths"])
        }

        @Test("invalid deck and card are rejected with a validation error")
        func rejectsInvalid() async throws {
            let store = try makeStore()
            await #expect(throws: AppError.validation(ValidationIssue.deckTitleEmpty.message)) {
                try await store.save(makeDeck(" "))
            }
            let deck = makeDeck()
            try await store.save(deck)
            var bad = freeCard(deckID: deck.id)
            bad.content = .freeText(prompt: "", referenceAnswer: "x", gradingNotes: nil)
            await #expect(throws: AppError.validation(ValidationIssue.promptEmpty.message)) {
                try await store.save(bad)
            }
        }

        @Test("both card kinds round-trip")
        func cardRoundTrip() async throws {
            let store = try makeStore()
            let deck = makeDeck()
            try await store.save(deck)
            let multiChoice = mcCard(deckID: deck.id)
            let free = freeCard(deckID: deck.id)
            try await store.save(multiChoice)
            try await store.save(free)
            let cards = try await store.cards(deckID: deck.id)
            #expect(Set(cards.map(\.id)) == [multiChoice.id, free.id])
            #expect(cards.first { $0.id == multiChoice.id } == multiChoice)
            #expect(cards.first { $0.id == free.id } == free)
        }

        @Test("a card cannot be saved into a deck that does not exist")
        func orphanCard() async throws {
            let store = try makeStore()
            await #expect(throws: AppError.notFound) {
                try await store.save(mcCard(deckID: UUID()))
            }
        }

        @Test("cards only link to outcomes that exist on their deck")
        func outcomeLinksFiltered() async throws {
            let store = try makeStore()
            let outcome = LearningOutcome(text: "O1")
            let deck = makeDeck(outcomes: [outcome])
            try await store.save(deck)
            try await store.save(mcCard(deckID: deck.id, outcomeIDs: [outcome.id, UUID()]))
            let card = try #require(try await store.cards(deckID: deck.id).first)
            #expect(card.outcomeIDs == [outcome.id])
        }

        @Test("removing an outcome from a deck unlinks it from cards")
        func outcomeRemovalUnlinks() async throws {
            let store = try makeStore()
            let keep = LearningOutcome(text: "keep")
            let drop = LearningOutcome(text: "drop")
            var deck = makeDeck(outcomes: [keep, drop])
            try await store.save(deck)
            try await store.save(mcCard(deckID: deck.id, outcomeIDs: [keep.id, drop.id]))
            deck.outcomes = [keep]
            try await store.save(deck)
            let card = try #require(try await store.cards(deckID: deck.id).first)
            #expect(card.outcomeIDs == [keep.id])
        }

        @Test("deleting a card removes only that card")
        func deleteCard() async throws {
            let store = try makeStore()
            let deck = makeDeck()
            try await store.save(deck)
            let first = mcCard(deckID: deck.id)
            let second = freeCard(deckID: deck.id)
            try await store.save(first)
            try await store.save(second)
            try await store.delete(id: first.id)
            #expect(try await store.cards(deckID: deck.id).map(\.id) == [second.id])
            await #expect(throws: AppError.notFound) { try await store.delete(id: first.id) }
        }

        @Test("soft delete hides the deck, keeps its cards, and restore brings it back")
        func softDeleteAndRestore() async throws {
            let store = try makeStore()
            let deck = makeDeck()
            try await store.save(deck)
            try await store.save(mcCard(deckID: deck.id))

            try await store.softDelete(id: deck.id, at: now)
            #expect(try await store.decks().isEmpty)
            #expect(try await store.deletedDecks().map(\.id) == [deck.id])
            #expect(try await store.cards(deckID: deck.id).count == 1)

            try await store.restore(id: deck.id, at: now)
            #expect(try await store.decks().map(\.id) == [deck.id])
            #expect(try await store.deletedDecks().isEmpty)
        }

        @Test("purge removes the deck and all its cards, and leaves other decks alone")
        func purgeCascades() async throws {
            let store = try makeStore()
            let doomed = makeDeck("Doomed")
            let safe = makeDeck("Safe")
            try await store.save(doomed)
            try await store.save(safe)
            try await store.save(mcCard(deckID: doomed.id))
            try await store.save(freeCard(deckID: doomed.id))
            try await store.save(mcCard(deckID: safe.id))

            try await store.purge(id: doomed.id)
            #expect(try await store.deck(id: doomed.id) == nil)
            #expect(try await store.cards(deckID: doomed.id).isEmpty)
            #expect(try await store.cards(deckID: safe.id).count == 1)
        }

        @Test("purgeExpired removes only decks deleted 30+ days ago")
        func purgeExpired() async throws {
            let store = try makeStore()
            let old = makeDeck("Old")
            let recent = makeDeck("Recent")
            let live = makeDeck("Live")
            for deck in [old, recent, live] { try await store.save(deck) }
            try await store.save(mcCard(deckID: old.id))
            try await store.softDelete(id: old.id, at: now)
            try await store.softDelete(id: recent.id, at: now.addingTimeInterval(20 * 86_400))

            let removed = try await store.purgeExpired(now: now.addingTimeInterval(31 * 86_400))
            #expect(removed == 1)
            #expect(try await store.deck(id: old.id) == nil)
            #expect(try await store.cards(deckID: old.id).isEmpty)
            #expect(try await store.deletedDecks().map(\.id) == [recent.id])
            #expect(try await store.decks().map(\.id) == [live.id])
        }

        @Test("card counts are per deck")
        func cardCounts() async throws {
            let store = try makeStore()
            let first = makeDeck("A")
            let second = makeDeck("B")
            let empty = makeDeck("C")
            for deck in [first, second, empty] { try await store.save(deck) }
            try await store.save(mcCard(deckID: first.id))
            try await store.save(freeCard(deckID: first.id))
            try await store.save(mcCard(deckID: second.id))
            let counts = try await store.cardCounts()
            #expect(counts == [first.id: 2, second.id: 1])
        }

        @Test("operations on missing decks report notFound")
        func missing() async throws {
            let store = try makeStore()
            await #expect(throws: AppError.notFound) { try await store.softDelete(id: UUID(), at: now) }
            await #expect(throws: AppError.notFound) { try await store.restore(id: UUID(), at: now) }
            await #expect(throws: AppError.notFound) { try await store.purge(id: UUID()) }
        }
    }
}
