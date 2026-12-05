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

    private func newCheck(repeating checkID: UUID? = nil) async -> NewCurriculumCheckViewModel {
        let model = NewCurriculumCheckViewModel(
            repeating: checkID, environment: harness.environment(), changes: harness.changes)
        await model.load()
        return model
    }

    /// A new check with a guide chosen and its cost worked out.
    private func estimated() async throws -> NewCurriculumCheckViewModel {
        let model = await newCheck()
        model.chooseGuide(at: try guideFile())
        await model.estimate()
        return model
    }

    /// A check of a guide against every deck, run and kept, with `reply` as the AI's.
    private func check(replying reply: CurriculumReply) async throws -> CurriculumCheck {
        await harness.curriculumChecker.respond(with: reply)
        return try #require(await estimated().runCheck())
    }

    private func report(of check: CurriculumCheck) async -> CurriculumReportViewModel {
        let model = CurriculumReportViewModel(checkID: check.id, environment: harness.environment())
        await model.load()
        return model
    }

    @Test("a new check starts with every active deck chosen and no guide")
    func startsNew() async throws {
        let statistics = try await deck("Statistics").deck
        var archived = harness.deck("Old")
        archived.status = .archived
        try await harness.store.save(archived)

        let model = await newCheck()
        #expect(model.phase == .choosing)
        #expect(model.chosenDeckIDs == [statistics.id])
        #expect(model.guide == nil && !model.canEstimate)
    }

    @Test("choosing tags chooses the decks with any of them, and choosing none chooses every deck")
    func tags() async throws {
        var decks: [Deck] = []
        for (title, tags) in [("Statistics", ["maths", "exam"]), ("Probability", ["maths"]), ("Essays", ["writing"])] {
            let deck = harness.deck(title, tags: tags)
            try await harness.store.save(deck)
            decks.append(deck)
        }
        let model = await newCheck()
        #expect(model.tags == ["exam", "maths", "writing"])

        model.toggleTag("exam")
        #expect(model.chosenDeckIDs == [decks[0].id])
        model.toggleTag("writing")
        #expect(model.chosenDeckIDs == [decks[0].id, decks[2].id])
        model.toggleTag("exam")
        model.toggleTag("writing")
        #expect(model.chosenDeckIDs == Set(decks.map(\.id)))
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
        await harness.curriculumChecker.count(NewCurriculumCheckViewModel.maxInputTokens + 1)
        let model = try await estimated()
        #expect(model.phase == .choosing)
        #expect(model.errorMessage == "The chosen decks have too many cards to check at once. Choose fewer decks.")
    }

    @Test("a check is kept with its guide, its cards named by id; a topic whose cards the reply invented is missing")
    func runs() async throws {
        let saved = try await deck("Statistics")
        let check = try await check(
            replying: CurriculumReply(
                summary: "Mostly covered.",
                topics: [
                    .init(title: "Means", section: "Basics", coverage: .covered, cardNumbers: [1, 2], note: "Yes."),
                    .init(title: "Variance", section: nil, coverage: .covered, cardNumbers: [99], note: "Made up."),
                ]))

        #expect(try await harness.store.curriculumChecks() == [check])
        #expect(check.guideName == "Guide")
        #expect(check.summary == "Mostly covered.")
        #expect(check.topics.map(\.cardIDs) == [[saved.choice.id, saved.written.id], []])
        #expect(check.topics.map(\.coverage) == [.covered, .missing])
        #expect(try await harness.store.curriculumGuide(id: check.guideID) == .text("1. Means\n2. Variance"))
        #expect(CurriculumListViewModel.topicSummary(of: check) == "2 topics · 1 missing")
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
        let check = try await check(
            replying: CurriculumReply(
                summary: "",
                topics: [
                    .init(title: "Known", section: nil, coverage: .covered, cardNumbers: [1], note: ""),
                    .init(title: "Weak", section: nil, coverage: .covered, cardNumbers: [2], note: ""),
                    .init(title: "Half", section: nil, coverage: .partial, cardNumbers: [1], note: ""),
                    .init(title: "Gap", section: nil, coverage: .missing, cardNumbers: [], note: ""),
                ]))
        let model = await report(of: check)

        let groups = model.groups.map { ($0.group, $0.topics.map(\.topic.title)) }
        #expect(groups.map(\.0) == [.missing, .partial, .needsWork, .covered])
        #expect(groups.map(\.1) == [["Gap"], ["Half"], ["Weak"], ["Known"]])
        #expect(model.groups[2].topics.first?.cards == [saved.written], "a card never reviewed counts as 0%")
        #expect(model.remembered.first?.topic.title == "Weak", "least remembered first")
        #expect(model.remembered.count == 3, "a topic without cards has nothing to remember")
    }

    @Test("coverage is counted for all topics, then for each section in the guide's order, without its numbering")
    func coverageBySection() async throws {
        _ = try await deck("Statistics")
        let check = try await check(
            replying: CurriculumReply(
                summary: "",
                topics: [
                    .init(title: "Means", section: "1 Basics", coverage: .missing, cardNumbers: [], note: ""),
                    .init(title: "Tests", section: "2.1. Inference", coverage: .missing, cardNumbers: [], note: ""),
                    .init(title: "Modes", section: "1 Basics", coverage: .missing, cardNumbers: [], note: ""),
                    .init(title: "Odds", section: nil, coverage: .missing, cardNumbers: [], note: ""),
                ]))
        let coverage = await report(of: check).coverage
        #expect(coverage.map(\.name) == ["All topics", "Basics", "Inference", "Other"])
        #expect(coverage.map { $0.counts[.missing] } == [4, 2, 1, 1])
    }

    @Test("Check Again sends the same guide and decks, shares the guide, and keeps the earlier check in the history")
    func checkAgain() async throws {
        let statistics = try await deck("Statistics").deck
        _ = try await deck("Probability")
        await harness.curriculumChecker.respond(
            with: CurriculumReply(
                summary: "",
                topics: [.init(title: "Means", section: nil, coverage: .covered, cardNumbers: [1], note: "")]))
        let first = try await estimated()
        first.chosenDeckIDs = [statistics.id]
        await first.estimate()
        let earlier = try #require(await first.runCheck())

        harness.clock.advance(seconds: 60)
        let again = await newCheck(repeating: earlier.id)
        let request = try #require(await harness.curriculumChecker.estimates.last)
        #expect(request.guide == .text("1. Means\n2. Variance"))
        #expect(request.decks.map(\.title) == ["Statistics"])
        let later = try #require(await again.runCheck())

        #expect(try await harness.store.curriculumChecks().map(\.id) == [later.id, earlier.id])
        #expect(later.guideID == earlier.guideID && later.guideName == "Guide")
        let history = await report(of: later).history
        #expect(history.map(\.id) == [earlier.id, later.id])
        #expect(history.map { $0.counts[.covered] } == [1, 1])
    }

    @Test("deleting a check keeps a guide another check shares, and the last one takes the guide with it")
    func delete() async throws {
        _ = try await deck("Statistics")
        let first = try await check(replying: CurriculumReply(summary: "", topics: []))
        let second = try #require(await newCheck(repeating: first.id).runCheck())
        let list = CurriculumListViewModel(environment: harness.environment(), changes: harness.changes)
        await list.load()
        #expect(list.checks.count == 2)

        await list.delete(first)
        #expect(try await harness.store.curriculumGuide(id: first.guideID) != nil)
        await list.delete(second)
        #expect(try await harness.store.curriculumGuide(id: first.guideID) == nil)
        await list.load()
        #expect(list.checks.isEmpty)
    }

    @Test("a guide that cannot be used is refused with the reason")
    func badGuides() async throws {
        let model = await newCheck()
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
