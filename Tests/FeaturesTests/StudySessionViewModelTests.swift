import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Study session: answering")
struct StudySessionAnsweringTests {
    @Test("starting a session with cards shows the first question")
    func startsAsking() async throws {
        let (harness, _) = try await harnessWithCards(2)
        let model = session(harness)
        await model.start()
        #expect(currentQuestion(model)?.prompt == "Q0")
        #expect(model.totalCards == 2)
    }

    @Test("with nothing to study the session finishes immediately")
    func emptySession() async throws {
        let model = session(Harness())
        await model.start()
        #expect(model.phase == .finished)
        #expect(model.results.total == 0)
        #expect(model.nextDue == nil)
    }

    @Test("a question lists all its options, shuffled, with the correct one among them")
    func optionsPresented() async throws {
        let (harness, _) = try await harnessWithCards()
        let model = session(harness)
        await model.start()
        let question = try #require(currentQuestion(model))
        #expect(Set(question.options.map(\.text)) == ["A", "B"])
        #expect(question.options.contains { $0.id == question.correctOptionID })
    }

    @Test("a correct answer is saved with the right outcome and schedules the card at least a day away")
    func correctAnswer() async throws {
        let (harness, deck) = try await harnessWithCards()
        let model = session(harness)
        await model.start()
        let question = try #require(currentQuestion(model))
        harness.clock.advance(seconds: 10)
        try await model.choose(correctOption(question))

        let events = try await harness.store.events(deckID: deck.id)
        let event = try #require(events.first)
        #expect(event.outcome == .correct)
        #expect(event.rating == .good)
        #expect(event.selectedOptionID == question.correctOptionID)
        #expect(event.responseTime == 10)
        let state = try #require(try await harness.store.memoryStates()[question.card.id])
        #expect(state.dueAt >= harness.clock.now.addingTimeInterval(86_400))
        #expect(model.results.correct == 1)
        #expect(model.phase == .revealed(question, chosen: question.correctOptionID, outcome: .correct))
    }

    @Test("answering quickly is rated easy and answering slowly is rated hard")
    func responseTimeRatings() async throws {
        let (harness, deck) = try await harnessWithCards(2)
        let model = session(harness)
        await model.start()
        harness.clock.advance(seconds: 2)
        try await model.choose(correctOption(try #require(currentQuestion(model))))
        model.next()
        harness.clock.advance(seconds: 40)
        try await model.choose(correctOption(try #require(currentQuestion(model))))
        #expect(try await harness.store.events(deckID: deck.id).map(\.rating) == [.easy, .hard])
    }

    @Test("a wrong answer is rated again and the card comes back once in the same session")
    func wrongAnswerRetried() async throws {
        let (harness, deck) = try await harnessWithCards()
        let model = session(harness)
        await model.start()
        let question = try #require(currentQuestion(model))
        try await model.choose(wrongOption(question))
        #expect(model.results.incorrect == 1)
        #expect(model.totalCards == 2)

        model.next()
        let retry = try #require(currentQuestion(model))
        #expect(retry.card.id == question.card.id)
        try await model.choose(wrongOption(retry))
        model.next()
        #expect(model.phase == .finished)
        #expect(try await harness.store.events(deckID: deck.id).map(\.rating) == [.again, .again])
    }

    @Test("'I don't know' counts as incorrect: rated again, recorded as don't-know, answer shown, card retried")
    func dontKnow() async throws {
        let (harness, deck) = try await harnessWithCards()
        let model = session(harness)
        await model.start()
        let question = try #require(currentQuestion(model))
        await model.dontKnow()

        let event = try #require(try await harness.store.events(deckID: deck.id).first)
        #expect(event.outcome == .dontKnow)
        #expect(event.rating == .again)
        #expect(event.selectedOptionID == nil)
        #expect(model.phase == .revealed(question, chosen: nil, outcome: .dontKnow))
        #expect(model.results.dontKnow == 1)
        #expect(model.totalCards == 2)
    }

    @Test("'I don't know' leaves the same memory state as a wrong answer")
    func dontKnowSchedulesLikeWrong() async throws {
        let (wrongHarness, _) = try await harnessWithCards()
        let wrongModel = session(wrongHarness)
        await wrongModel.start()
        try await wrongModel.choose(wrongOption(try #require(currentQuestion(wrongModel))))

        let (unknownHarness, _) = try await harnessWithCards()
        let unknownModel = session(unknownHarness)
        await unknownModel.start()
        await unknownModel.dontKnow()

        let wrongState = try #require(try await wrongHarness.store.memoryStates().values.first)
        let unknownState = try #require(try await unknownHarness.store.memoryStates().values.first)
        #expect(wrongState.stability == unknownState.stability)
        #expect(wrongState.difficulty == unknownState.difficulty)
    }

    @Test("answering twice records only one review")
    func doubleAnswerIgnored() async throws {
        let (harness, deck) = try await harnessWithCards()
        let model = session(harness)
        await model.start()
        let question = try #require(currentQuestion(model))
        try await model.choose(correctOption(question))
        try await model.choose(correctOption(question))
        await model.dontKnow()
        #expect(try await harness.store.events(deckID: deck.id).count == 1)
    }

    @Test("next() does nothing until the answer has been shown")
    func nextNeedsReveal() async throws {
        let (harness, _) = try await harnessWithCards(2)
        let model = session(harness)
        await model.start()
        let first = try #require(currentQuestion(model))
        model.next()
        #expect(currentQuestion(model) == first)
    }

    @Test("a failed save shows the question again, with an error and no tally")
    func saveFailure() async throws {
        let (harness, _) = try await harnessWithCards()
        let model = StudySessionViewModel(environment: harness.environment(reviews: FailingReviewRepository()))
        await model.start()
        let question = try #require(currentQuestion(model))
        try await model.choose(correctOption(question))
        #expect(model.phase == .asking(question))
        #expect(model.errorMessage != nil)
        #expect(model.results.total == 0)
    }
}

@MainActor
@Suite("Study session: finishing")
struct StudySessionFinishingTests {
    @Test("after every card is answered correctly the session finishes with the next review date")
    func finishesWithNextDue() async throws {
        let (harness, _) = try await harnessWithCards(2)
        let model = session(harness)
        await model.start()
        for _ in 0..<2 {
            try await model.choose(correctOption(try #require(currentQuestion(model))))
            model.next()
        }
        #expect(model.phase == .finished)
        #expect(model.results.correct == 2)
        let nextDue = try #require(model.nextDue)
        #expect(nextDue >= harness.clock.now.addingTimeInterval(86_400))
    }

    @Test("a studied card is not offered again until it is due")
    func studiedCardNotDueYet() async throws {
        let (harness, _) = try await harnessWithCards()
        let first = session(harness)
        await first.start()
        try await first.choose(correctOption(try #require(currentQuestion(first))))

        let second = session(harness)
        await second.start()
        #expect(second.phase == .finished)

        harness.clock.advance(days: 30)
        let later = session(harness)
        await later.start()
        #expect(currentQuestion(later) != nil)
    }

    @Test("ending early finishes the session")
    func endEarly() async throws {
        let (harness, _) = try await harnessWithCards(3)
        let model = session(harness)
        await model.start()
        await model.endSession()
        #expect(model.phase == .finished)
    }

    @Test("restarting returns to setup")
    func restart() async throws {
        let (harness, _) = try await harnessWithCards()
        let model = session(harness)
        await model.start()
        await model.endSession()
        model.restart()
        #expect(model.phase == .setup)
    }
}

@MainActor
@Suite("Study session: scope and limits")
struct StudySessionScopeTests {
    @Test("only active decks are offered, and their tags")
    func choices() async throws {
        let harness = Harness()
        try await harness.store.save(harness.deck("Active", tags: ["maths"]))
        try await harness.store.save(harness.deck("Done", tags: ["old"], status: .completed))
        try await harness.store.save(harness.deck("Archived", tags: ["shelved"], status: .archived))
        let model = session(harness)
        await model.loadChoices()
        #expect(model.availableDecks.map(\.title) == ["Active"])
        #expect(model.availableTags == ["maths"])
    }

    @Test("the scope limits which decks are studied; completed and archived decks never are")
    func scopes() async throws {
        let harness = Harness()
        let algebra = harness.deck("Algebra", tags: ["maths"])
        let stats = harness.deck("Stats", tags: ["maths", "data"])
        let history = harness.deck("History")
        let done = harness.deck("Done", tags: ["maths"], status: .completed)
        for deck in [algebra, stats, history, done] {
            try await harness.store.save(deck)
            try await harness.store.save(harness.mcCard(deckID: deck.id, prompt: deck.title))
        }
        func studied(_ scope: StudyScope) async -> Set<String> {
            harness.clock.advance(days: 60)  // earlier passes answered these cards, so make them due again
            let model = session(harness)
            model.scope = scope
            await model.start()
            var titles: Set<String> = []
            while let question = currentQuestion(model) {
                titles.insert(question.prompt)
                await model.dontKnow()
                model.next()
            }
            return titles
        }
        #expect(await studied(.allDecks) == ["Algebra", "Stats", "History"])
        #expect(await studied(.deck(stats.id)) == ["Stats"])
        #expect(await studied(.tag("maths")) == ["Algebra", "Stats"])
    }

    @Test("suspended cards are not studied, but free-text cards are")
    func skipsSuspended() async throws {
        let (harness, deck) = try await harnessWithCards()
        var suspended = harness.mcCard(deckID: deck.id, prompt: "suspended")
        suspended.suspended = true
        let freeText = Card(
            deckID: deck.id, content: .freeText(prompt: "free", referenceAnswer: "x", gradingNotes: nil),
            createdAt: harness.clock.now)
        try await harness.store.save(suspended)
        try await harness.store.save(freeText)
        let model = session(harness)
        await model.start()
        #expect(model.totalCards == 2)
    }

    @Test("the session size and new-card limit cap the queue")
    func limits() async throws {
        let (harness, _) = try await harnessWithCards(10)
        let limitedByNew = session(harness)
        limitedByNew.newCardLimit = 3
        await limitedByNew.start()
        #expect(limitedByNew.totalCards == 3)

        // The limits are remembered between sessions, so the new-card limit is raised again here.
        let limitedBySize = session(harness)
        limitedBySize.newCardLimit = 10
        limitedBySize.sessionSize = 4
        await limitedBySize.start()
        #expect(limitedBySize.totalCards == 4)
    }

    @Test("cards not yet seen come before cards that are due")
    func newCardsFirst() async throws {
        let (harness, deck) = try await harnessWithCards(2)
        let seen = try #require(try await harness.store.cards(deckID: deck.id).first { $0.content.prompt == "Q0" })
        let now = harness.clock.now
        let due = MemoryState(
            stability: 1, difficulty: 5, lastReviewedAt: now.addingTimeInterval(-2 * 86_400),
            dueAt: now.addingTimeInterval(-86_400))
        try await harness.store.restore(events: [], states: [seen.id: due])
        let model = session(harness)
        await model.start()
        #expect(currentQuestion(model)?.prompt == "Q1")
        #expect(model.totalCards == 2)
    }
}

@MainActor
@Suite("Study session: exam dates")
struct StudySessionExamTests {
    private func examDeck(_ harness: Harness, inDays days: Double, cards: Int) async throws -> Deck {
        var deck = harness.deck("Exam")
        deck.examDate = harness.clock.now.addingTimeInterval(days * 86_400)
        try await harness.store.save(deck)
        for _ in 0..<cards { try await harness.store.save(harness.mcCard(deckID: deck.id)) }
        return deck
    }

    @Test("a deck behind on introducing its cards gets more new cards than the usual limit")
    func pacedNewCards() async throws {
        let harness = Harness()
        _ = try await examDeck(harness, inDays: 12, cards: 30)
        let model = session(harness)
        model.sessionSize = 50
        model.newCardLimit = 10
        await model.start()
        #expect(model.totalCards == 15)
    }

    @Test("a review close to the exam is scheduled no further out than the time left allows")
    func cappedInterval() async throws {
        let harness = Harness()
        let deck = try await examDeck(harness, inDays: 2, cards: 1)
        let model = session(harness)
        await model.start()
        try await model.choose(correctOption(#require(currentQuestion(model))))

        let card = try #require(try await harness.store.cards(deckID: deck.id).first)
        let state = try #require(try await harness.store.memoryStates()[card.id])
        #expect(state.dueAt.timeIntervalSince(state.lastReviewedAt) == 86_400)
    }
}
