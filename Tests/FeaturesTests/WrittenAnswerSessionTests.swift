import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Study session: written answers")
struct WrittenAnswerSessionTests {
    private let rateLimited = Result<Grade, AppError>.failure(.grading(.rateLimited))

    // swiftlint:disable large_tuple
    /// A session over a deck with one free-text card, already showing that card.
    private func askingWrittenCard(
        outcomes: [LearningOutcome] = [], linked: Bool = false, notes: String? = nil
    ) async throws -> (harness: Harness, model: StudySessionViewModel, deck: Deck) {
        let harness = Harness()
        var deck = harness.deck("Deck")
        deck.outcomes = outcomes
        try await harness.store.save(deck)
        let card = harness.freeTextCard(
            deckID: deck.id, prompt: "Define a group.", reference: "A set with an operation.", notes: notes,
            outcomeIDs: linked ? outcomes.map(\.id) : [])
        try await harness.store.save(card)
        let model = session(harness)
        await model.start()
        return (harness, model, deck)
    }

    // swiftlint:enable large_tuple

    private func lastEvent(_ harness: Harness, _ deck: Deck) async throws -> ReviewEvent {
        try #require(try await harness.store.events(deckID: deck.id).last)
    }

    // MARK: Grading

    @Test("a written card asks for a typed answer, not options")
    func asksForAnswer() async throws {
        let (_, model, _) = try await askingWrittenCard()
        let question = try #require(currentQuestion(model))
        #expect(question.kind == .freeText(referenceAnswer: "A set with an operation."))
        #expect(question.options.isEmpty)
    }

    @Test("submitting sends the card, notes, linked outcomes and answer to the grader and shows the grade")
    func gradesAnswer() async throws {
        let outcome = LearningOutcome(text: "Define a group")
        let (harness, model, _) = try await askingWrittenCard(
            outcomes: [outcome], linked: true, notes: "Mention inverses.")
        await model.submitAnswer("  A set with a binary operation.  ")

        let request = try #require(await harness.grader.requests.first)
        #expect(request.prompt == "Define a group.")
        #expect(request.referenceAnswer == "A set with an operation.")
        #expect(request.gradingNotes == "Mention inverses.")
        #expect(request.learningOutcomes == ["Define a group"])
        #expect(request.answer == "A set with a binary operation.")
        guard case .reviewing(_, let answer) = model.phase else {
            Issue.record("expected the graded answer to be shown, got \(model.phase)")
            return
        }
        #expect(answer.grade == FakeGrader.defaultGrade)
        #expect(answer.problem == nil)
    }

    @Test("a blank answer is not submitted")
    func blankAnswer() async throws {
        let (harness, model, _) = try await askingWrittenCard()
        await model.submitAnswer("   \n ")
        #expect(currentQuestion(model) != nil)
        #expect(await harness.grader.requests.isEmpty)
    }

    @Test("nothing is saved until the user accepts or overrides the grade")
    func nothingSavedYet() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        await model.submitAnswer("answer")
        #expect(try await harness.store.events(deckID: deck.id).isEmpty)
        #expect(model.results.total == 0)
    }

    // MARK: Accepting and overriding

    @Test("accepting saves the grader's verdict: the score sets the rating and the answer and grade are kept")
    func accept() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        await model.submitAnswer("my answer")
        await model.accept()

        let event = try await lastEvent(harness, deck)
        #expect(event.rating == .good)  // a score of 0.8
        #expect(event.outcome == .correct)
        #expect(event.freeText == FreeTextAnswer(text: "my answer", grade: FakeGrader.defaultGrade, overridden: false))
        #expect(event.selectedOptionID == nil)
        #expect(model.results.correct == 1)
        #expect(model.phase == .finished)
    }

    @Test("a score of 0.2 is rated again, counted incorrect, and the card comes back once")
    func lowScore() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        let low = Grade(
            score: 0.2, feedback: "No.", matchedPoints: [], missingPoints: ["all"], model: "m", promptVersion: 1)
        await harness.grader.respond(with: .success(low))
        await model.submitAnswer("wrong")
        await model.accept()

        let event = try await lastEvent(harness, deck)
        #expect(event.rating == .again)
        #expect(event.outcome == .incorrect)
        #expect(model.results.incorrect == 1)
        #expect(currentQuestion(model) != nil)
        #expect(model.totalCards == 2)
    }

    @Test("'I actually knew this' overrides a poor grade with good and marks it overridden")
    func overrideKnewIt() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        let low = Grade(
            score: 0.3, feedback: "No.", matchedPoints: [], missingPoints: ["x"], model: "m", promptVersion: 1)
        await harness.grader.respond(with: .success(low))
        await model.submitAnswer("terse")
        await model.override(knewIt: true)

        let event = try await lastEvent(harness, deck)
        #expect(event.rating == .good)
        #expect(event.outcome == .correct)
        #expect(event.freeText?.overridden == true)
        #expect(event.freeText?.grade == low)
    }

    @Test("'I got this wrong' overrides a good grade with again")
    func overrideWrong() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        await model.submitAnswer("lucky")
        await model.override(knewIt: false)
        let event = try await lastEvent(harness, deck)
        #expect(event.rating == .again)
        #expect(event.outcome == .incorrect)
        #expect(event.freeText?.overridden == true)
    }

    // MARK: When grading fails

    @Test("a grading failure shows the reason and does not lose the answer")
    func gradingFails() async throws {
        let (harness, model, _) = try await askingWrittenCard()
        await harness.grader.respond(with: rateLimited)
        await model.submitAnswer("my answer")
        guard case .reviewing(_, let answer) = model.phase else {
            Issue.record("expected the review screen, got \(model.phase)")
            return
        }
        #expect(answer.grade == nil)
        #expect(answer.text == "my answer")
        #expect(answer.problem == GradingProblem.rateLimited.message)
        #expect(model.errorMessage == nil)
    }

    @Test("after a failure the answer can be graded again")
    func regrade() async throws {
        let (harness, model, _) = try await askingWrittenCard()
        await harness.grader.respond(with: rateLimited)
        await model.submitAnswer("my answer")
        await harness.grader.respond(with: .success(FakeGrader.defaultGrade))
        await model.regrade()
        guard case .reviewing(_, let answer) = model.phase else {
            Issue.record("expected the review screen, got \(model.phase)")
            return
        }
        #expect(answer.grade == FakeGrader.defaultGrade)
        #expect(await harness.grader.requests.count == 2)
    }

    @Test("without grading the user judges their own answer, and no grade is stored")
    func selfGrade() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        await harness.grader.respond(with: rateLimited)
        await model.submitAnswer("my answer")
        await model.selfGrade(.hard)

        let event = try await lastEvent(harness, deck)
        #expect(event.rating == .hard)
        #expect(event.outcome == .correct)
        #expect(event.freeText == FreeTextAnswer(text: "my answer", grade: nil, overridden: false))
    }

    @Test("accepting and overriding are refused when there is no grade, and self-grading when there is one")
    func wrongControlsIgnored() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        await harness.grader.respond(with: rateLimited)
        await model.submitAnswer("answer")
        await model.accept()
        await model.override(knewIt: true)
        #expect(try await harness.store.events(deckID: deck.id).isEmpty)

        await harness.grader.respond(with: .success(FakeGrader.defaultGrade))
        await model.regrade()
        await model.selfGrade(.good)
        #expect(try await harness.store.events(deckID: deck.id).isEmpty)
    }

    @Test("a failed save keeps the graded answer on screen so it can be tried again")
    func saveFailure() async throws {
        let harness = Harness()
        let deck = harness.deck()
        try await harness.store.save(deck)
        try await harness.store.save(harness.freeTextCard(deckID: deck.id))
        let model = StudySessionViewModel(environment: harness.environment(reviews: FailingReviewRepository()))
        await model.start()
        await model.submitAnswer("answer")
        await model.accept()
        guard case .reviewing = model.phase else {
            Issue.record("expected the review screen to stay, got \(model.phase)")
            return
        }
        #expect(model.errorMessage != nil)
        #expect(model.results.total == 0)
    }

    // MARK: I don't know, and ending

    @Test("'I don't know' on a written card is saved as don't-know without calling the grader")
    func dontKnowSkipsGrading() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        let question = try #require(currentQuestion(model))
        await model.dontKnow()

        let event = try await lastEvent(harness, deck)
        #expect(event.outcome == .dontKnow)
        #expect(event.rating == .again)
        #expect(event.freeText == nil)
        #expect(await harness.grader.requests.isEmpty)
        #expect(model.phase == .revealed(question, chosen: nil, outcome: .dontKnow))
    }

    @Test("ending the session saves a graded answer that has not been accepted yet")
    func endSessionSavesGradedAnswer() async throws {
        let (harness, model, deck) = try await askingWrittenCard()
        await model.submitAnswer("answer")
        await model.endSession()
        #expect(try await harness.store.events(deckID: deck.id).count == 1)
        #expect(model.phase == .finished)
    }

    @Test("a session mixes multiple-choice and written cards")
    func mixedSession() async throws {
        let harness = Harness()
        let deck = harness.deck()
        try await harness.store.save(deck)
        try await harness.store.save(harness.mcCard(deckID: deck.id, prompt: "MC"))
        var written = harness.freeTextCard(deckID: deck.id, prompt: "Written")
        written.createdAt = harness.clock.now.addingTimeInterval(1)
        try await harness.store.save(written)

        let model = session(harness)
        await model.start()
        await model.choose(try correctOption(try #require(currentQuestion(model))))
        model.next()
        let second = try #require(currentQuestion(model))
        #expect(second.prompt == "Written")
        await model.submitAnswer("answer")
        await model.accept()
        #expect(model.phase == .finished)
        #expect(model.results.correct == 2)
    }
}
