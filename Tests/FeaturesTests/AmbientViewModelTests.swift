import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Ambient mode")
struct AmbientViewModelTests {
    private let harness = Harness()

    /// A deck with one multiple-choice card, ready to be shown.
    private func deckWithCard(
        _ title: String = "Deck", tags: [String] = [], prompt: String = "Q?"
    ) async throws -> (Deck, Card) {
        let deck = harness.deck(title, tags: tags)
        let card = harness.mcCard(deckID: deck.id, prompt: prompt)
        try await harness.store.save(deck)
        try await harness.store.save(card)
        return (deck, card)
    }

    private func shownQuestion(_ model: AmbientViewModel) -> Question? {
        if case .asking(let question) = model.phase { question } else { nil }
    }

    private func correctOption(_ question: Question) throws -> ChoiceOption {
        try #require(question.options.first { $0.id == question.correctOptionID })
    }

    @Test("Later hides the card and sends it to the back, so the other cards have a turn first")
    func later() async throws {
        let (deck, _) = try await deckWithCard(prompt: "First")
        var second = harness.mcCard(deckID: deck.id, prompt: "Second")
        second.createdAt = harness.clock.now.addingTimeInterval(1)
        try await harness.store.save(second)
        let model = harness.ambient()

        await model.showNextCard()
        #expect(shownQuestion(model)?.prompt == "First")
        model.later()
        #expect(model.phase == .idle)
        await model.showNextCard()
        #expect(shownQuestion(model)?.prompt == "Second")
    }

    @Test("a card put off three times is no longer asked; one put off twice still is")
    func skippedAfterThreePutOffs() async throws {
        let (_, card) = try await deckWithCard(prompt: "Long one")
        let model = harness.ambient()

        for _ in 1...2 {
            await model.showNextCard()
            #expect(shownQuestion(model)?.card.id == card.id)
            model.later()
        }
        await model.showNextCard()
        #expect(shownQuestion(model)?.card.id == card.id, "put off twice, it is still asked")
        model.later()

        await model.showNextCard()
        #expect(model.phase == .idle, "with only a skipped card in scope, nothing is shown")
        #expect(harness.ambientSettings.isSkipped(card.id))
    }

    @Test("answering a skipped card in a study session lets ambient mode ask it again")
    func sessionClearsPutOffs() async throws {
        let (_, card) = try await deckWithCard()
        for _ in 1...AmbientSettings.putOffsBeforeSkipping { harness.ambientSettings.recordPutOff(card.id) }
        #expect(harness.ambientSettings.isSkipped(card.id))

        let session = StudySessionViewModel(environment: harness.environment())
        await session.start()
        guard case .asking(let question) = session.phase else {
            Issue.record("no card in the session")
            return
        }
        try await session.choose(correctOption(question))
        #expect(!harness.ambientSettings.isSkipped(card.id))
    }

    @Test("a multiple-choice card is shown, and written cards never are")
    func showsOnlyMultipleChoice() async throws {
        let deck = harness.deck()
        try await harness.store.save(deck)
        try await harness.store.save(harness.freeTextCard(deckID: deck.id))
        let model = harness.ambient()
        await model.showNextCard()
        #expect(model.phase == .idle)

        try await harness.store.save(harness.mcCard(deckID: deck.id, prompt: "Pick one"))
        await model.showNextCard()
        #expect(shownQuestion(model)?.prompt == "Pick one")
    }

    @Test("nothing is shown when no card is due")
    func nothingDue() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient()
        await model.showNextCard()
        try await model.choose(correctOption(#require(shownQuestion(model))))
        model.dismiss()

        await model.showNextCard()
        #expect(model.phase == .idle)
    }

    @Test("a quick correct answer is saved as an ambient review, rated good rather than easy")
    func correctAnswer() async throws {
        let (deck, card) = try await deckWithCard()
        let model = harness.ambient()
        await model.showNextCard()
        let question = try #require(shownQuestion(model))
        harness.clock.advance(seconds: 1)
        try await model.choose(correctOption(question))

        #expect(model.phase == .revealed(question, chosen: try correctOption(question).id, outcome: .correct))
        let event = try #require(try await harness.store.events(deckID: deck.id).first)
        #expect(event.mode == .ambient)
        #expect(event.rating == .good)
        #expect(event.cardID == card.id)
        #expect(try await harness.store.memoryStates()[card.id] != nil)
    }

    @Test("a wrong answer and 'I don't know' are rated again, and the answer is shown")
    func wrongAnswers() async throws {
        let (deck, _) = try await deckWithCard("A")
        let (otherDeck, _) = try await deckWithCard("B")
        let model = harness.ambient()

        await model.showNextCard()
        let first = try #require(shownQuestion(model))
        await model.choose(try #require(first.options.first { $0.id != first.correctOptionID }))
        model.dismiss()
        await model.showNextCard()
        await model.dontKnow()

        let events = try await harness.store.events(deckID: deck.id) + harness.store.events(deckID: otherDeck.id)
        #expect(Set(events.map(\.outcome)) == [.incorrect, .dontKnow])
        #expect(events.allSatisfy { $0.rating == .again && $0.mode == .ambient })
    }

    @Test("a failed save shows the question again, with an error")
    func saveFailure() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient(reviews: FailingReviewRepository())
        await model.showNextCard()
        let question = try #require(shownQuestion(model))
        try await model.choose(correctOption(question))
        #expect(model.phase == .asking(question))
        #expect(model.errorMessage != nil)
    }

    @Test("a card that was ignored is not shown again until the others have had a turn")
    func ignoredCardsRotate() async throws {
        _ = try await deckWithCard(prompt: "First")
        _ = try await deckWithCard("Other", prompt: "Second")
        let model = harness.ambient()

        await model.showNextCard()
        let first = shownQuestion(model)?.prompt
        model.dismiss()
        await model.showNextCard()
        let second = shownQuestion(model)?.prompt
        #expect(Set([first, second]) == ["First", "Second"])

        model.dismiss()
        await model.showNextCard()
        #expect(shownQuestion(model) != nil)
    }

    @Test("a card answered earlier comes back once it is due, in the same run")
    func dueAgain() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient()
        await model.showNextCard()
        try await model.choose(correctOption(#require(shownQuestion(model))))
        model.dismiss()

        harness.clock.advance(days: 60)
        await model.showNextCard()
        #expect(shownQuestion(model) != nil)
    }

    @Test("a card load that is cancelled, because ambient mode was turned off, shows nothing")
    func cancelledLoad() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient()
        let loading = Task { await model.showNextCard() }
        loading.cancel()
        await loading.value
        #expect(model.phase == .idle)
    }

    @Test("changing a setting keeps the card on screen and the interval running from the last card")
    func configChangeKeepsTimer() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient()
        model.config.activeFromHour = 0
        model.config.activeUntilHour = 24
        let start = harness.clock.now
        model.setRunning(true)
        await model.showNextCard()
        harness.clock.advance(seconds: 20 * 60)

        model.config.intervalMinutes = 60
        for _ in 0..<1000 where model.nextCardAt != start.addingTimeInterval(3600) { await Task.yield() }
        #expect(model.nextCardAt == start.addingTimeInterval(3600))
        #expect(shownQuestion(model) != nil)
        model.setRunning(false)
    }

    @Test("an error from one card is not shown on the next")
    func errorIsClearedForNextCard() async throws {
        _ = try await deckWithCard(prompt: "First")
        _ = try await deckWithCard("Other", prompt: "Second")
        let model = harness.ambient(reviews: FailingReviewRepository())
        await model.showNextCard()
        try await model.choose(correctOption(#require(shownQuestion(model))))
        #expect(model.errorMessage != nil)

        model.dismiss()
        await model.showNextCard()
        #expect(model.errorMessage == nil)
    }

    @Test("only decks in the chosen scope are used")
    func scope() async throws {
        let (_, _) = try await deckWithCard("Maths", tags: ["maths"], prompt: "Maths?")
        let (history, _) = try await deckWithCard("History", prompt: "History?")
        let model = harness.ambient()
        model.config.scope = .deck(history.id)
        await model.showNextCard()
        #expect(shownQuestion(model)?.prompt == "History?")

        model.dismiss()
        model.config.scope = .tag("maths")
        await model.showNextCard()
        #expect(shownQuestion(model)?.prompt == "Maths?")
    }

    @Test("each card shown is counted towards the day, and the config is remembered")
    func countsAndRemembers() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient()
        model.config.dailyCap = 7
        await model.showNextCard()
        #expect(harness.ambientSettings.shownCount(on: harness.clock.now) == 1)
        #expect(harness.ambientSettings.config.dailyCap == 7)
    }

    @Test("the count of cards shown starts again on a new day")
    func countResetsEachDay() {
        let settings = AmbientSettings(defaults: Harness.freshDefaults())
        let today = harness.clock.now
        settings.recordShown(on: today)
        settings.recordShown(on: today)
        let tomorrow = today.addingTimeInterval(86_400)
        #expect(settings.shownCount(on: today) == 2)
        #expect(settings.shownCount(on: tomorrow) == 0)

        settings.recordShown(on: tomorrow)
        #expect(settings.shownCount(on: tomorrow) == 1)
    }

    @Test("starting schedules a card one interval away, and stopping clears it and hides any card")
    func schedule() async throws {
        _ = try await deckWithCard()
        let model = harness.ambient()
        model.config.activeFromHour = 0
        model.config.activeUntilHour = 24
        model.setRunning(true)
        while model.nextCardAt == nil { await Task.yield() }
        let interval = TimeInterval(model.config.intervalMinutes * 60)
        #expect(model.nextCardAt == harness.clock.now.addingTimeInterval(interval))

        await model.showNextCard()
        model.setRunning(false)
        #expect(model.nextCardAt == nil)
        #expect(model.phase == .idle)
    }

    @Test("pausing holds cards back until the pause ends, and resuming clears it")
    func pausing() {
        let model = harness.ambient()
        #expect(!model.isPaused)
        model.pause(hours: 4)
        #expect(model.isPaused)
        #expect(model.config.pausedUntil == harness.clock.now.addingTimeInterval(4 * 3600))
        harness.clock.advance(seconds: 5 * 3600)
        #expect(!model.isPaused)
        model.pause(hours: 1)
        model.resume()
        #expect(!model.isPaused)
    }
}
