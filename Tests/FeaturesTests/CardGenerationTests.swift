import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Cards from a PDF")
struct CardGenerationTests {
    private let harness = Harness()

    private func pdf(pages: Int) throws -> PDFImport {
        try PDFImport(data: TestPDF.make(pages: pages), title: "Lecture 3")
    }

    /// A model for a 45-page PDF and a deck with one outcome.
    private func model(pages: Int = 45, outcomes: [String] = ["Find a mean"]) async throws
        -> (CardGenerationViewModel, Deck)
    {
        let deck = harness.deck("Statistics", outcomes: outcomes)
        try await harness.store.save(deck)
        return (
            try CardGenerationViewModel(pdf: pdf(pages: pages), deck: deck, environment: harness.environment()), deck
        )
    }

    // MARK: The PDF

    @Test("a PDF is read for its pages and whether they hold text; a scan has none")
    func readsPDF() throws {
        let lecture = try pdf(pages: 3)
        #expect(lecture.pageCount == 3)
        #expect(lecture.allPages == 1...3)
        #expect(lecture.hasText)
        #expect(try !PDFImport(data: TestPDF.make(pages: 2, hasText: false), title: "Scan").hasText)
    }

    @Test("a password-protected PDF and a file that is not a PDF are refused with a plain reason")
    func refusesUnusableFiles() {
        #expect(
            throws: AppError.validation("This PDF is protected by a password. Remove the password, then try again.")
        ) {
            try PDFImport(data: TestPDF.make(pages: 1, password: "secret"), title: "Locked")
        }
        #expect(throws: AppError.validation("This file is not a PDF that can be opened.")) {
            try PDFImport(data: Data("not a pdf".utf8), title: "Notes")
        }
    }

    @Test("pages are split into chunks of at most 20, in order, covering every page once")
    func chunks() async throws {
        let lecture = try pdf(pages: 45)
        #expect(try await lecture.chunks(of: 1...45) == [1...20, 21...40, 41...45])
        #expect(try await lecture.chunks(of: 5...5) == [5...5])
        #expect(try await lecture.chunks(of: 3...22) == [3...22])
    }

    @Test("a chunk too large to send is halved until it fits")
    func largeChunksAreSplit() async throws {
        let data = TestPDF.make(pages: 20)
        let whole = try await PDFImport(data: data, title: "Lecture 3").data(for: 1...20).count
        let lecture = try PDFImport(data: data, title: "Lecture 3", largestChunk: whole - 1)
        #expect(try await lecture.chunks(of: 1...20) == [1...10, 11...20])
    }

    @Test("a page too large to send even by itself is named, so it can be left out")
    func pageTooLarge() async throws {
        let lecture = try PDFImport(data: TestPDF.make(pages: 3), title: "Scan", largestChunk: 1)
        await #expect {
            try await lecture.chunks(of: 1...3)
        } throws: { error in
            (error as? AppError)?.userMessage.hasPrefix("Page 1 is too large to send (") == true
        }
    }

    @Test("a chunk's PDF holds exactly its pages")
    func chunkData() async throws {
        let part = try PDFImport(data: await pdf(pages: 30).data(for: 21...30), title: "Part")
        #expect(part.pageCount == 10)
    }

    @Test("a typed page number is taken only if it is a page of the PDF")
    func typedPages() async throws {
        let (model, _) = try await model(pages: 600)
        #expect(model.page(typed: "250") == 250)
        #expect(model.page(typed: " 7 ") == 7)
        #expect(model.page(typed: "1") == 1)
        #expect(model.page(typed: "600") == 600)
        for typed in ["0", "601", "-3", "2.5", "abc", ""] { #expect(model.page(typed: typed) == nil, "\(typed)") }
    }

    @Test("pages chosen the wrong way round are put the right way round")
    func ordersPages() async throws {
        let (model, _) = try await model(pages: 600)
        model.firstPage = 300
        model.lastPage = 200
        #expect(model.pages == 200...300, "the choice reads the same either way")
        model.orderPages()
        #expect(model.firstPage == 200 && model.lastPage == 300)
        model.orderPages()
        #expect(model.firstPage == 200 && model.lastPage == 300, "already in order, so unchanged")
    }

    // MARK: Estimating

    @Test("the estimate adds up every chunk, and says whether it fits in what is left of the monthly limit")
    func estimate() async throws {
        let (model, _) = try await model()
        await model.estimate()
        #expect(
            model.phase
                == .estimated(
                    FakeGenerator.chunkEstimate + FakeGenerator.chunkEstimate
                        + FakeGenerator.chunkEstimate))
        #expect(model.isAffordable)

        harness.gradingSettings.addSpend(harness.gradingSettings.monthlyCap - 0.1, at: harness.clock.now)
        #expect(!model.isAffordable)
    }

    @Test("changing a choice after estimating means estimating again")
    func choiceChangeResetsEstimate() async throws {
        let (model, _) = try await model()
        await model.estimate()
        model.lastPage = 10
        #expect(model.phase == .choosing)
    }

    // MARK: Generating

    @Test("a run that makes no cards says so, giving each reason for those left out once")
    func noCards() async throws {
        let (model, _) = try await model(pages: 5)
        let reasons = ["it had no correct option", "it had no question", "it had no correct option"]
        await harness.generator.respond(with: GenerationResult(cards: [], leftOut: reasons))
        await model.estimate()
        await model.generate()

        #expect(model.madeInRun == 0)
        #expect(model.leftOutText == "3 suggestions were left out: it had no correct option; it had no question.")
    }

    @Test("a run where the AI returns nothing at all has no reasons to give")
    func nothingBack() async throws {
        let (model, _) = try await model(pages: 5)
        await harness.generator.respond(with: GenerationResult(cards: []))
        await model.estimate()
        await model.generate()
        #expect(model.madeInRun == 0)
        #expect(model.leftOutText == nil)
    }

    @Test("trying again keeps the choices, and a second run adds to the cards already made")
    func chooseAgain() async throws {
        let (model, _) = try await model(pages: 5)
        model.guidance = "Back-off"
        model.amount = .thorough
        await model.estimate()
        await model.generate()
        #expect(model.madeInRun == 1)

        model.chooseAgain()
        #expect(model.phase == .choosing)
        #expect(model.guidance == "Back-off" && model.amount == .thorough && model.pages == 1...5)
        await model.estimate()
        await model.generate()
        #expect(model.draft.suggestions.count == 2)
        #expect(model.madeInRun == 1, "counts the latest run only")
    }

    @Test("each chunk's cards join the deck's draft, linked to the deck's outcomes and to their pages")
    func generates() async throws {
        let (model, deck) = try await model()
        await model.estimate()
        await model.generate()

        #expect(model.phase == .finished)
        #expect(model.draft.suggestions.count == 3)
        #expect(model.draft.unusable == 3)
        let first = try #require(model.draft.suggestions.first?.card)
        #expect(first.deckID == deck.id)
        #expect(first.outcomeIDs == [deck.outcomes[0].id])
        #expect(first.source == CardSource(document: "Lecture 3", pages: 1...1))
        #expect(try harness.drafts.draft(for: deck.id) == model.draft, "saved as it goes")

        let requests = await harness.generator.requests
        #expect(requests.map(\.pages) == [1...20, 21...40, 41...45])
        #expect(requests.allSatisfy { $0.learningOutcomes == ["Find a mean"] && $0.documentTitle == "Lecture 3" })
    }

    @Test("without aiming at outcomes, none are sent and none are linked")
    func withoutOutcomes() async throws {
        let (model, _) = try await model(pages: 5)
        model.aimsAtOutcomes = false
        await model.estimate()
        await model.generate()
        #expect(model.draft.suggestions.first?.card.outcomeIDs == [])
        #expect(await harness.generator.requests.first?.learningOutcomes == [])
    }

    @Test("a failure keeps the chunks already done, notes the pages left, and they can be tried again")
    func failureAndRetry() async throws {
        let (model, _) = try await model()
        await harness.generator.fail(onCall: 2)
        await model.estimate()
        await model.generate()

        #expect(model.draft.suggestions.count == 1)
        #expect(model.draft.failedPages == [21...40, 41...45])
        #expect(model.errorMessage == GradingProblem.offline.message)

        await model.retryFailedPages()
        #expect(model.draft.suggestions.count == 3)
        #expect(model.draft.failedPages.isEmpty)
    }

    @Test("a new import adds to suggestions already waiting for the deck")
    func addsToExistingDraft() async throws {
        let (first, deck) = try await model(pages: 5)
        await first.estimate()
        await first.generate()
        let second = try CardGenerationViewModel(pdf: pdf(pages: 5), deck: deck, environment: harness.environment())
        #expect(second.draft.suggestions.count == 1)
        await second.estimate()
        await second.generate()
        #expect(second.draft.suggestions.count == 2)
    }

    @Test("pages an earlier import did not read are not offered again, since they belong to another PDF")
    func earlierUnreadPagesAreDropped() async throws {
        let (first, deck) = try await model()
        await harness.generator.fail(onCall: 2)
        await first.estimate()
        await first.generate()
        #expect(first.draft.failedPages == [21...40, 41...45])

        let second = try CardGenerationViewModel(pdf: pdf(pages: 5), deck: deck, environment: harness.environment())
        #expect(second.draft.suggestions.count == 1, "the suggestions are kept")
        #expect(second.draft.failedPages.isEmpty)
    }

    @Test("Stop finishes the pages being read and keeps their cards, then notes the rest")
    func stopFinishesCurrentChunk() async throws {
        let (model, _) = try await model()
        await model.estimate()
        await harness.generator.run({ model.stop() }, duringCall: 1)
        await model.generate()

        #expect(model.draft.suggestions.count == 1)
        #expect(model.draft.failedPages == [21...40, 41...45])
        #expect(model.errorMessage == nil)
        #expect(await harness.generator.requests.count == 1)
    }

    @Test("unread pages are described with the verb agreeing")
    func notRead() {
        #expect(PageRanges.notRead([5...5]) == "Page 5 was not read.")
        #expect(PageRanges.notRead([21...40, 41...45]) == "Pages 21–40 and 41–45 were not read.")
    }

    @Test("drafts of decks deleted for good are removed; those in Recently Deleted are kept")
    func orphanDrafts() async throws {
        let kept = harness.deck("Kept")
        let binned = harness.deck("Binned")
        try await harness.store.save(kept)
        try await harness.store.save(binned)
        try await harness.store.softDelete(id: binned.id, at: harness.clock.now)
        let gone = UUID()
        for deckID in [kept.id, binned.id, gone] { try harness.drafts.save(SuggestionDraft(deckID: deckID)) }

        try await harness.drafts.removeOrphans(decks: harness.store)
        #expect(try harness.drafts.draft(for: kept.id) != nil)
        #expect(try harness.drafts.draft(for: binned.id) != nil)
        #expect(try harness.drafts.draft(for: gone) == nil)
    }
}

@MainActor
@Suite("Reviewing suggested cards")
struct SuggestedCardsTests {
    private let harness = Harness()

    private func card(_ question: String, deckID: UUID) -> Card {
        let options = [ChoiceOption(text: "Yes"), ChoiceOption(text: "No")]
        return Card(
            deckID: deckID,
            content: .multipleChoice(prompt: question, options: options, correctOptionID: options[0].id),
            source: CardSource(document: "Lecture 3", pages: 2...2), createdAt: harness.clock.now)
    }

    /// A deck with one card already, and a draft of three suggestions.
    private func model() async throws -> (SuggestedCardsViewModel, Deck) {
        let deck = harness.deck("Statistics")
        try await harness.store.save(deck)
        try await harness.store.save(card("What is the mean?", deckID: deck.id))
        var draft = SuggestionDraft(deckID: deck.id)
        draft.suggestions = ["What is the mean?", "What is a median?", "What is the median?"].map {
            Suggestion(card: card($0, deckID: deck.id))
        }
        try harness.drafts.save(draft)
        let model = SuggestedCardsViewModel(
            deck: deck, draft: draft, environment: harness.environment(), changes: harness.changes)
        await model.load()
        return (model, deck)
    }

    @Test("a suggestion like a card in the deck, or like an earlier suggestion, is flagged")
    func duplicates() async throws {
        let (model, _) = try await model()
        let problems = model.draft.suggestions.map(model.problems(with:))
        #expect(problems[0] == ["The deck already has a card like this."])
        #expect(problems[1].isEmpty)
        #expect(problems[2] == ["Another suggestion asks much the same."])
    }

    @Test("questions count as the same when they share most of their words, whatever the case or punctuation")
    func nearDuplicates() {
        #expect(DuplicateCheck.isNearDuplicate("What is the MEAN?", "what is the mean"))
        #expect(DuplicateCheck.isNearDuplicate("What is a median?", "What is the median?"))
        #expect(!DuplicateCheck.isNearDuplicate("What is a mean?", "What is a median?"))
        #expect(!DuplicateCheck.isNearDuplicate("What is the mean?", "What is the variance of X?"))
        #expect(!DuplicateCheck.isNearDuplicate("", ""))
    }

    @Test("keeping and discarding are saved to the draft at once, and the filters show each kind")
    func keepAndDiscard() async throws {
        let (model, deck) = try await model()
        let first = try #require(model.draft.suggestions.first)
        model.setKept(false, for: first.id)
        #expect(model.keptCount == 2)
        #expect(try harness.drafts.draft(for: deck.id)?.suggestions.first?.isKept == false)

        model.filter = .discarded
        #expect(model.visibleSuggestions.map(\.id) == [first.id])
        model.filter = .problems
        #expect(model.visibleSuggestions.count == 2)
        model.setKeptForVisible(false)
        #expect(model.keptCount == 1)
    }

    @Test("an edited card replaces its suggestion and is kept")
    func edit() async throws {
        let (model, _) = try await model()
        var edited = try #require(model.draft.suggestions.last?.card)
        model.setKept(false, for: edited.id)
        edited.explanation = "Clearer now."
        model.replace(edited)
        #expect(model.draft.suggestions.last == Suggestion(card: edited))
    }

    @Test("adding saves only the kept cards, in the order suggested, then clears the draft")
    func addsKeptCards() async throws {
        let (model, deck) = try await model()
        model.setKept(false, for: try #require(model.draft.suggestions.first).id)
        harness.clock.advance(seconds: 60)
        await model.addKeptCards()

        #expect(model.isDone)
        let questions = try await harness.store.cards(deckID: deck.id).map(\.content.prompt)
        #expect(questions == ["What is the mean?", "What is a median?", "What is the median?"])
        let added = try await harness.store.cards(deckID: deck.id).dropFirst()
        #expect(added.allSatisfy { $0.source == CardSource(document: "Lecture 3", pages: 2...2) })
        #expect(try harness.drafts.draft(for: deck.id) == nil)
    }

    @Test("if any kept card cannot be saved, none are, and the draft stays")
    func allOrNothing() async throws {
        let (model, deck) = try await model()
        var broken = try #require(model.draft.suggestions.last?.card)
        broken.content = .freeText(prompt: "", referenceAnswer: "", gradingNotes: nil)
        model.replace(broken)
        await model.addKeptCards()

        #expect(!model.isDone)
        #expect(model.errorMessage != nil)
        #expect(try await harness.store.cards(deckID: deck.id).count == 1)
        #expect(try harness.drafts.draft(for: deck.id) != nil)
    }

    @Test("discarding the draft adds nothing and removes it")
    func discardDraft() async throws {
        let (model, deck) = try await model()
        model.discardDraft()
        #expect(model.isDone)
        #expect(try await harness.store.cards(deckID: deck.id).count == 1)
        #expect(try harness.drafts.draft(for: deck.id) == nil)
    }
}
