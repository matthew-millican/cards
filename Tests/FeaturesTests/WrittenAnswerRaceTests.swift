import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Study session: things happening at the same time")
struct WrittenAnswerRaceTests {
    private func askingWrittenCard(_ harness: Harness, _ environment: AppEnvironment) async throws
        -> StudySessionViewModel
    {
        let deck = harness.deck()
        try await harness.store.save(deck)
        try await harness.store.save(harness.freeTextCard(deckID: deck.id))
        let model = StudySessionViewModel(environment: environment)
        await model.start()
        return model
    }

    @Test("a grade that arrives after the session was ended does not bring the question back")
    func gradeAfterSessionEnded() async throws {
        let harness = Harness()
        let grader = GatedGrader()
        let model = try await askingWrittenCard(harness, harness.environment(grader: grader))

        let submitting = Task { await model.submitAnswer("answer") }
        await grader.gate.untilWaiting()
        await model.endSession()
        #expect(model.phase == .finished)

        await grader.gate.open()
        await submitting.value
        #expect(model.phase == .finished)
    }

    @Test("pressing Continue twice saves the review once")
    func doubleAccept() async throws {
        let harness = Harness()
        let reviews = GatedReviewRepository(store: harness.store)
        let model = try await askingWrittenCard(harness, harness.environment(reviews: reviews))
        await model.submitAnswer("answer")

        let first = Task { await model.accept() }
        await reviews.gate.untilWaiting()
        await model.accept()
        await reviews.gate.open()
        await first.value

        let deck = try #require(try await harness.store.decks().first)
        #expect(try await harness.store.events(deckID: deck.id).count == 1)
        #expect(model.results.total == 1)
    }

    @Test("ending the session while a graded answer is being saved keeps the session ended")
    func endWhileSaving() async throws {
        let harness = Harness()
        let reviews = GatedReviewRepository(store: harness.store)
        let model = try await askingWrittenCard(harness, harness.environment(reviews: reviews))
        await model.submitAnswer("answer")

        let saving = Task { await model.accept() }
        await reviews.gate.untilWaiting()
        await model.endSession()
        await reviews.gate.open()
        await saving.value

        #expect(model.phase == .finished)
        let deck = try #require(try await harness.store.decks().first)
        #expect(try await harness.store.events(deckID: deck.id).count == 1)
    }

    @Test("the stored response time is how long the answer took to write, not the grading and reading after")
    func responseTimeIsWritingTime() async throws {
        let harness = Harness()
        let grader = GatedGrader()
        let model = try await askingWrittenCard(harness, harness.environment(grader: grader))

        harness.clock.advance(seconds: 40)
        let submitting = Task { await model.submitAnswer("answer") }
        await grader.gate.untilWaiting()
        harness.clock.advance(seconds: 6)
        await grader.gate.open()
        await submitting.value
        harness.clock.advance(seconds: 30)
        await model.accept()

        let deck = try #require(try await harness.store.decks().first)
        #expect(try await harness.store.events(deckID: deck.id).first?.responseTime == 40)
    }
}
