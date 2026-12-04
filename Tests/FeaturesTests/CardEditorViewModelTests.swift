import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("CardEditorViewModel")
struct CardEditorViewModelTests {
    private func setUp(outcomes: [String] = ["O1", "O2"]) async throws -> (Harness, Deck) {
        let harness = Harness()
        let deck = harness.deck("D", outcomes: outcomes)
        try await harness.store.save(deck)
        return (harness, deck)
    }

    private func editor(_ harness: Harness, _ deck: Deck, card: Card? = nil) -> CardEditorViewModel {
        CardEditorViewModel(
            deck: deck, card: card, cards: harness.store, changes: harness.changes, clock: harness.clock)
    }

    @Test("new card defaults to multiple choice with four blank options")
    func defaults() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        #expect(model.isNew)
        #expect(model.kind == .multipleChoice)
        #expect(model.options.count == 4)
        #expect(!model.isDirty)
    }

    @Test("an incomplete MC card is refused and issues appear only after trying to save")
    func refusesIncomplete() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        #expect(model.visibleIssues.isEmpty)
        #expect(await model.save() == false)
        #expect(model.visibleIssues.contains(.promptEmpty))
        #expect(model.visibleIssues.contains(.optionEmpty))
        #expect(model.visibleIssues.contains(.noCorrectOption))
    }

    @Test("a complete MC card saves with the right answer marked and linked outcomes")
    func savesMultipleChoice() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.prompt = "What is $2+2$?"
        for (index, text) in ["3", "4", "5", "6"].enumerated() { model.options[index].text = text }
        model.correctOptionID = model.options[1].id
        model.toggleOutcome(deck.outcomes[1].id)
        #expect(await model.save())

        let saved = try #require(try await harness.store.cards(deckID: deck.id).first)
        guard case .multipleChoice(let prompt, let options, let correct) = saved.content else {
            Issue.record("expected multiple choice")
            return
        }
        #expect(prompt == "What is $2+2$?")
        #expect(options.first { $0.id == correct }?.text == "4")
        #expect(saved.outcomeIDs == [deck.outcomes[1].id])
    }

    @Test("the ambient setting loads with the card, and turning it off saves it and counts as an edit")
    func ambientSetting() async throws {
        let (harness, deck) = try await setUp()
        var card = harness.mcCard(deckID: deck.id)
        try await harness.store.save(card)
        #expect(editor(harness, deck, card: card).showsInAmbient)

        let model = editor(harness, deck, card: card)
        model.showsInAmbient = false
        #expect(model.isDirty)
        #expect(await model.save())
        card = try #require(try await harness.store.card(id: card.id))
        #expect(!card.showsInAmbient)
        #expect(!editor(harness, deck, card: card).showsInAmbient)
    }

    @Test("a free-text card needs a reference answer and saves grading notes")
    func savesFreeText() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.kind = .freeText
        model.prompt = "Define a group."
        #expect(await model.save() == false)
        #expect(model.visibleIssues == [.referenceAnswerEmpty])
        model.referenceAnswer = "A set with an associative operation, identity and inverses."
        model.gradingNotes = "Must mention inverses."
        #expect(await model.save())
        let saved = try #require(try await harness.store.cards(deckID: deck.id).first)
        #expect(saved.content.kind == .freeText)
    }

    @Test("options can be added up to 6 and removed down to 2; removing the correct one clears it")
    func optionLimits() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.addOption()
        model.addOption()
        model.addOption()
        #expect(model.options.count == 6)
        #expect(!model.canAddOption)
        model.correctOptionID = model.options[0].id
        model.removeOption(id: model.options[0].id)
        #expect(model.correctOptionID == nil)
        while model.canRemoveOption { model.removeOption(id: model.options[0].id) }
        #expect(model.options.count == 2)
        model.removeOption(id: model.options[0].id)
        #expect(model.options.count == 2)
    }

    @Test("a field still showing a removed option reads nothing, and writing to it changes nothing")
    func removedOptionIsLeftAlone() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        let removed = model.options[0].id
        let kept = model.options[1].id
        model.removeOption(id: removed)
        #expect(model.optionText(id: removed) == "")
        model.setOptionText("late edit", id: removed)
        model.setOptionText("changed", id: kept)
        #expect(model.options.map(\.text).contains("late edit") == false)
        #expect(model.optionText(id: kept) == "changed")
    }

    @Test("editing an existing card keeps its identity and suspended flag, and tracks unsaved edits")
    func editExisting() async throws {
        let (harness, deck) = try await setUp()
        var card = harness.mcCard(deckID: deck.id, prompt: "Old")
        card.suspended = true
        try await harness.store.save(card)
        let model = editor(harness, deck, card: card)
        #expect(!model.isNew)
        #expect(!model.isDirty)
        model.prompt = "New"
        #expect(model.isDirty)
        #expect(await model.save())
        let saved = try #require(try await harness.store.cards(deckID: deck.id).first)
        #expect(saved.id == card.id)
        #expect(saved.suspended)
        #expect(saved.content.prompt == "New")
        #expect(try await harness.store.cards(deckID: deck.id).count == 1)
    }

    @Test("switching kind keeps the prompt and shared fields")
    func switchKind() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.prompt = "Shared prompt"
        model.explanation = "Shared explanation"
        model.kind = .freeText
        #expect(model.prompt == "Shared prompt")
        #expect(model.currentCard.explanation == "Shared explanation")
    }

    @Test("LaTeX problems are reported as warnings but do not block saving")
    func formattingWarnings() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.kind = .freeText
        model.prompt = "Evaluate $\\frac{1$"
        model.referenceAnswer = "Fine: $x^2$"
        #expect(model.formattingWarnings.count == 1)
        #expect(await model.save())
    }

    @Test("valid LaTeX produces no warnings; currency is not treated as maths")
    func noFalseWarnings() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.prompt = "It costs $5 and $10; also $\\sqrt{x}$"
        #expect(model.formattingWarnings.isEmpty)
    }

    @Test("notation written outside $…$ is flagged, word by word, and the same inside $…$ is not")
    func mathsOutsideDollars() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        model.prompt = "The chain rule gives P(w_1:n) from P(w_k|w_{k-1}), with x^{2} and \\frac{a}{b} too."
        let flagged = ["P(w_1:n)", "P(w_k|w_{k-1})", "x^{2}", "\\frac{a}{b}"]
        #expect(model.formattingWarnings == flagged.map { "\"\($0)\": looks like maths outside $…$" })

        model.prompt = "Write $P(w_k \\mid w_{k-1})$ and $x_1$ in file_name for $5."
        #expect(model.formattingWarnings.isEmpty)
    }

    @Test("a chart that can't be drawn, or one in an option, is a formatting problem; a good one is not")
    func chartProblems() async throws {
        let (harness, deck) = try await setUp()
        let model = editor(harness, deck)
        let good =
            #"{"type": "bar", "x": {"label": "Day"}, "y": {"label": "Sales"}, "#
            + #""series": [{"name": "A", "points": [{"x": "Mon", "y": 3}]}]}"#
        model.prompt = "How did sales go?\n```chart\n\(good)\n```"
        #expect(model.formattingWarnings.isEmpty)

        model.prompt = "How?\n```chart\n{\"type\": \"pie\"}\n```"
        #expect(model.formattingWarnings == ["Chart: It is not a chart description the app can read."])

        model.prompt = "How did sales go?"
        model.options[0].text = "```chart\n\(good)\n```"
        #expect(model.formattingWarnings == ["Chart: Charts can't go in answer options or grading notes."])
    }
}
