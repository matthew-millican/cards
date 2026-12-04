import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Curriculum Checker")
struct CurriculumCheckerTests {
    private let harness = Harness()

    private struct SavedDeck {
        let deck: Deck
        let choice: Card
        let written: Card
    }

    /// A deck with a multiple-choice card and a written one, made in that order, and a suspended card.
    private func deck(_ title: String) async throws -> SavedDeck {
        let deck = harness.deck(title, outcomes: ["Find a mean"])
        try await harness.store.save(deck)
        var choice = harness.mcCard(deckID: deck.id, prompt: "\(title) choice?")
        choice.explanation = "Not sent."
        var written = harness.freeTextCard(deckID: deck.id, prompt: "\(title) written?", reference: "Because.")
        written.createdAt = harness.clock.now.addingTimeInterval(1)
        var suspended = harness.mcCard(deckID: deck.id, prompt: "Suspended?")
        suspended.suspended = true
        for card in [choice, written, suspended] { try await harness.store.save(card) }
        return SavedDeck(deck: deck, choice: choice, written: written)
    }

    /// A guide in a text file of its own.
    private func guideFile(_ text: String = "1. Means\n2. Variance", named name: String = "Guide.md") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "guide-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func model() async -> CurriculumCheckerViewModel {
        let model = CurriculumCheckerViewModel(environment: harness.environment())
        await model.load()
        return model
    }

    /// A model with a guide chosen and its cost worked out.
    private func estimated() async throws -> CurriculumCheckerViewModel {
        let model = await model()
        model.chooseGuide(at: try guideFile())
        await model.estimate()
        return model
    }

    @Test("with no check yet, a new one starts with every active deck chosen and no guide")
    func startsNew() async throws {
        let statistics = try await deck("Statistics").deck
        var archived = harness.deck("Old")
        archived.status = .archived
        try await harness.store.save(archived)

        let model = await model()
        #expect(model.phase == .choosing)
        #expect(model.chosenDeckIDs == [statistics.id])
        #expect(model.guide == nil && !model.canEstimate)
    }

    @Test("the request sends the guide and each chosen deck's cards, numbered, with their answers and no explanations")
    func request() async throws {
        let choice = try await deck("Statistics").choice
        _ = try await deck("Probability")
        let model = try await estimated()

        let request = try #require(await harness.curriculumChecker.estimates.last)
        #expect(request.guide == .text("1. Means\n2. Variance"))
        #expect(request.decks.map(\.title).sorted() == ["Probability", "Statistics"])
        let cards = request.decks.flatMap(\.cards)
        #expect(cards.map(\.number) == [1, 2, 3, 4])
        let statistics = try #require(request.decks.first { $0.title == "Statistics" })
        #expect(statistics.outcomes == ["Find a mean"])
        #expect(statistics.cards.map(\.question) == ["Statistics choice?", "Statistics written?"])
        guard case .multipleChoice(_, let options, let correct) = choice.content else { return }
        #expect(statistics.cards.map(\.answer) == [options.first { $0.id == correct }?.text, "Because."])
        guard case .estimated = model.phase else {
            Issue.record("not estimated: \(model.phase)")
            return
        }
    }

    @Test("a check too large to send in one request is refused, asking for fewer decks")
    func tooLarge() async throws {
        _ = try await deck("Statistics")
        await harness.curriculumChecker.count(CurriculumCheckerViewModel.maxInputTokens + 1)
        let model = try await estimated()
        #expect(model.phase == .choosing)
        #expect(model.errorMessage == "The chosen decks have too many cards to check at once. Choose fewer decks.")
    }

    @Test("a check is kept, its cards named by id; a topic whose cards the reply invented is missing")
    func runs() async throws {
        let saved = try await deck("Statistics")
        await harness.curriculumChecker.respond(
            with: CurriculumReply(
                summary: "Mostly covered.",
                topics: [
                    .init(title: "Means", section: "Basics", coverage: .covered, cardNumbers: [1, 2], note: "Yes."),
                    .init(title: "Variance", section: nil, coverage: .covered, cardNumbers: [99], note: "Made up."),
                ]))
        let model = try await estimated()
        await model.runCheck()

        #expect(model.phase == .report)
        let check = try #require(try harness.curriculumChecks.latest())
        #expect(check.guideName == "Guide")
        #expect(check.summary == "Mostly covered.")
        #expect(check.topics.map(\.cardIDs) == [[saved.choice.id, saved.written.id], []])
        #expect(check.topics.map(\.coverage) == [.covered, .missing])
        #expect(try harness.curriculumChecks.guide() == .text("1. Means\n2. Variance"))
    }

    @Test("topics are grouped: missing, partly covered, needs work (cards under 60% remembered), covered")
    func groups() async throws {
        let saved = try await deck("Statistics")
        let remembered = MemoryState(
            stability: 30, difficulty: 5, lastReviewedAt: harness.clock.now, dueAt: harness.clock.now)
        try await harness.store.record(
            ReviewEvent(
                cardID: saved.choice.id, deckID: saved.deck.id, reviewedAt: harness.clock.now, mode: .session,
                outcome: .correct, rating: .good, responseTime: 3, selectedOptionID: nil),
            state: remembered)
        await harness.curriculumChecker.respond(
            with: CurriculumReply(
                summary: "",
                topics: [
                    .init(title: "Known", section: nil, coverage: .covered, cardNumbers: [1], note: ""),
                    .init(title: "Weak", section: nil, coverage: .covered, cardNumbers: [2], note: ""),
                    .init(title: "Half", section: nil, coverage: .partial, cardNumbers: [1], note: ""),
                    .init(title: "Gap", section: nil, coverage: .missing, cardNumbers: [], note: ""),
                ]))
        let model = try await estimated()
        await model.runCheck()

        let groups = model.groups.map { ($0.group, $0.topics.map(\.topic.title)) }
        #expect(groups.map(\.0) == [.missing, .partial, .needsWork, .covered])
        #expect(groups.map(\.1) == [["Gap"], ["Half"], ["Weak"], ["Known"]])
        #expect(model.groups[2].topics.first?.cards == [saved.written], "a card never reviewed counts as 0%")
    }

    @Test("the latest check is reopened, and Check Again sends the same guide and decks")
    func checkAgain() async throws {
        let statistics = try await deck("Statistics").deck
        _ = try await deck("Probability")
        let first = try await estimated()
        first.chosenDeckIDs = [statistics.id]
        await first.estimate()
        await first.runCheck()

        let reopened = await model()
        #expect(reopened.phase == .report)
        #expect(reopened.check?.deckIDs == [statistics.id])
        await reopened.checkAgain()
        let request = try #require(await harness.curriculumChecker.estimates.last)
        #expect(request.guide == .text("1. Means\n2. Variance"))
        #expect(request.decks.map(\.title) == ["Statistics"])
        guard case .estimated = reopened.phase else {
            Issue.record("not estimated: \(reopened.phase)")
            return
        }
    }

    @Test("a guide that cannot be used is refused with the reason")
    func badGuides() async throws {
        let model = await model()
        let folder = FileManager.default.temporaryDirectory.appending(path: "guides-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let binary = folder.appending(path: "Guide.docx")
        try Data([0xFF, 0xFE, 0x00, 0xD8]).write(to: binary)
        model.chooseGuide(at: binary)
        #expect(model.errorMessage?.contains("Export a Word or PowerPoint file as a PDF") == true)

        let locked = folder.appending(path: "Locked.pdf")
        try TestPDF.make(pages: 1, password: "secret").write(to: locked)
        model.chooseGuide(at: locked)
        #expect(model.errorMessage == "This PDF is protected by a password. Remove the password, then try again.")

        let pdf = folder.appending(path: "Revision guide.pdf")
        try TestPDF.make(pages: 2).write(to: pdf)
        model.chooseGuide(at: pdf)
        #expect(model.guideName == "Revision guide")
        guard case .pdf = model.guide else {
            Issue.record("not a PDF guide")
            return
        }
    }
}
