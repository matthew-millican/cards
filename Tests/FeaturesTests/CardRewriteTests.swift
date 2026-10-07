import Domain
import Foundation
import Scheduling
import Testing

@testable import Features

@MainActor
@Suite("Card rewrite")
struct CardRewriteTests {
    private let harness = Harness()

    private func problem(_ deck: Deck) async throws -> CardHealth {
        let detail = DeckDetailViewModel(
            deckID: deck.id, decks: harness.store, cards: harness.store, reviews: harness.store,
            changes: harness.changes, clock: harness.clock, dismissals: Dismissals(defaults: Harness.freshDefaults()),
            settings: harness.studySettings)
        await detail.load()
        return try #require(detail.needsAttention.first)
    }

    private func model(
        _ health: CardHealth, in deck: Deck, improver: FakeImprover = FakeImprover()
    ) -> CardRewriteViewModel {
        CardRewriteViewModel(
            health: health, deck: deck, environment: harness.environment(improver: improver), changes: harness.changes)
    }

    private func proposed(_ model: CardRewriteViewModel) throws -> CardRewrite {
        guard case .proposed(let rewrite) = model.phase else {
            throw AppError.validation("no suggestion")
        }
        return rewrite
    }

    @Test("a suggestion is requested with the card, its outcomes and the evidence, and shown for review")
    func suggests() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let improver = FakeImprover()
        let rewrite = model(try await problem(deck), in: deck, improver: improver)
        await rewrite.suggest()

        let request = try #require(await improver.requests.first)
        #expect(request.card.id == card.id)
        #expect(request.evidence.first?.hasPrefix("Reviewed 5 times") == true)
        #expect(try proposed(rewrite).card.content.prompt == "Better: Hard one?")
        #expect(!rewrite.startsOver)
    }

    @Test("using the version saves the new wording and keeps the card's progress")
    func keepsProgress() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let rewrite = model(try await problem(deck), in: deck)
        await rewrite.suggest()
        await rewrite.apply()

        #expect(rewrite.isApplied)
        let saved = try #require(try await harness.store.card(id: card.id))
        #expect(saved.content.prompt == "Better: Hard one?")
        #expect(saved.updatedAt == harness.clock.now)
        #expect(try await harness.store.memoryStates()[card.id] != nil)
    }

    @Test("starting over forgets the schedule but keeps the history")
    func startsOver() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let health = try await problem(deck)
        var changed = card
        changed.content = .freeText(prompt: "New", referenceAnswer: "Answer", gradingNotes: nil)
        let result = CardRewrite(
            card: changed, rationale: "Different.", changesMeaning: true, model: "m", promptVersion: 1)
        let rewrite = model(health, in: deck, improver: FakeImprover(result: .success(result)))
        await rewrite.suggest()
        #expect(rewrite.startsOver)

        await rewrite.apply()
        #expect(try await harness.store.memoryStates()[card.id] == nil)
        #expect(try await harness.store.events(deckID: deck.id).count == 5)
    }

    @Test("the user can overrule the suggestion about starting over")
    func overrulesStartingOver() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let rewrite = model(try await problem(deck), in: deck)
        await rewrite.suggest()
        rewrite.startsOver = true
        await rewrite.apply()
        #expect(try await harness.store.memoryStates()[card.id] == nil)
    }

    @Test("a reworded card is judged on how it does afterwards, not on its old answers")
    func freshEvidence() async throws {
        let (deck, _) = try await harness.deckWithProblemCard()
        let rewrite = model(try await problem(deck), in: deck)
        await rewrite.suggest()
        await rewrite.apply()

        let detail = DeckDetailViewModel(
            deckID: deck.id, decks: harness.store, cards: harness.store, reviews: harness.store,
            changes: harness.changes, clock: harness.clock, dismissals: Dismissals(defaults: Harness.freshDefaults()),
            settings: harness.studySettings)
        await detail.load()
        #expect(detail.needsAttention.isEmpty)
    }

    @Test("a failed request shows the reason and nothing is changed")
    func failure() async throws {
        let (deck, card) = try await harness.deckWithProblemCard()
        let improver = FakeImprover(result: .failure(.grading(.noAPIKey)))
        let rewrite = model(try await problem(deck), in: deck, improver: improver)
        await rewrite.suggest()

        #expect(rewrite.phase == .idle)
        #expect(rewrite.errorMessage == GradingProblem.noAPIKey.message)
        await rewrite.apply()
        #expect(!rewrite.isApplied)
        #expect(try await harness.store.card(id: card.id)?.content.prompt == "Hard one?")
    }

    @Test("a failed save keeps the suggestion on screen")
    func saveFailure() async throws {
        let (deck, _) = try await harness.deckWithProblemCard()
        let health = try await problem(deck)
        let rewrite = CardRewriteViewModel(
            health: health, deck: deck, environment: harness.environment(reviews: FailingReviewRepository()),
            changes: harness.changes)
        await rewrite.suggest()
        rewrite.startsOver = true
        await rewrite.apply()
        #expect(!rewrite.isApplied)
        #expect(rewrite.errorMessage != nil)
        #expect(try proposed(rewrite).rationale == "Clearer.")
    }

    @Test("the differences list every part of the card and mark what changed")
    func differences() {
        let old = harness.mcCard(deckID: UUID(), prompt: "Old?")
        var new = old
        if case .multipleChoice(_, let options, let correct) = old.content {
            new.content = .multipleChoice(
                prompt: "New?", options: options + [ChoiceOption(text: "C")], correctOptionID: correct)
        }
        new.explanation = "Because."

        let rows = CardDifference.between(old, new)
        #expect(rows.map(\.title) == ["Question", "Option 1", "Option 2", "Option 3", "Explanation"])
        #expect(rows.map(\.isChanged) == [true, false, false, true, true])
        #expect(rows[1].after == "✓ A")
        #expect(rows[3].before == "None")
    }
}
