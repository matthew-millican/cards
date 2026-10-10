import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("DeckEditorViewModel")
struct DeckEditorViewModelTests {
    /// Adds an outcome the way the UI does (blank), then types its text.
    private func addOutcome(_ text: String, to model: DeckEditorViewModel) -> UUID {
        let id = model.addOutcome()
        model.draft.outcomes[model.draft.outcomes.count - 1].text = text
        return id
    }

    private func editor(_ harness: Harness, deck: Deck? = nil) -> DeckEditorViewModel {
        DeckEditorViewModel(deck: deck, decks: harness.store, changes: harness.changes, clock: harness.clock)
    }

    @Test("a new editor starts empty, clean and new")
    func startsEmpty() {
        let model = editor(Harness())
        #expect(model.isNew)
        #expect(model.draft.title.isEmpty)
        #expect(!model.isDirty)
        #expect(model.visibleIssues.isEmpty)
    }

    @Test("issues stay hidden until the first save attempt, and an invalid save is refused")
    func issuesAfterSaveAttempt() async throws {
        let harness = Harness()
        let model = editor(harness)
        #expect(model.visibleIssues.isEmpty)
        #expect(await model.save() == false)
        #expect(model.visibleIssues == [.deckTitleEmpty])
        #expect(try await harness.store.decks().isEmpty)
    }

    @Test("saving stores a cleaned deck and notifies listeners")
    func saves() async throws {
        let harness = Harness()
        let model = editor(harness)
        model.draft.title = "  Topology "
        model.newTagText = "Maths, Year 1 ,maths"
        let outcomeID = addOutcome("Define compactness", to: model)
        let before = harness.changes.revision
        #expect(await model.save())
        let saved = try #require(try await harness.store.decks().first)
        #expect(saved.title == "Topology")
        #expect(saved.tags == ["maths", "year 1"])
        #expect(saved.outcomes.map(\.id) == [outcomeID])
        #expect(harness.changes.revision == before + 1)
    }

    @Test("tag text is split on commas and newlines, normalised and de-duplicated")
    func tagEntry() {
        let model = editor(Harness())
        model.newTagText = "A, b\nC"
        model.commitTagText()
        #expect(model.draft.tags == ["a", "b", "c"])
        #expect(model.newTagText.isEmpty)
        model.newTagText = "a"
        model.commitTagText()
        #expect(model.draft.tags == ["a", "b", "c"])
        model.removeTag("b")
        #expect(model.draft.tags == ["a", "c"])
    }

    @Test("outcomes can be added and removed")
    func outcomes() {
        let model = editor(Harness())
        let first = addOutcome("one", to: model)
        let second = addOutcome("two", to: model)
        #expect(model.draft.outcomes.map(\.text) == ["one", "two"])
        model.removeOutcome(id: first)
        #expect(model.draft.outcomes.map(\.id) == [second])
    }

    @Test("a field still showing a removed outcome reads nothing, and writing to it changes nothing")
    func removedOutcomeIsLeftAlone() {
        let model = editor(Harness())
        let first = addOutcome("one", to: model)
        let second = addOutcome("two", to: model)
        model.removeOutcome(id: first)
        #expect(model.outcomeText(id: first) == "")
        model.setOutcomeText("late edit", id: first)
        model.setOutcomeText("changed", id: second)
        #expect(model.draft.outcomes.map(\.text) == ["changed"])
    }

    @Test("exam date is optional: enabling defaults to 30 days ahead, disabling clears it")
    func examDate() {
        let harness = Harness()
        let model = editor(harness)
        #expect(!model.hasExamDate)
        model.hasExamDate = true
        #expect(model.draft.examDate == harness.clock.now.addingTimeInterval(30 * 86_400))
        model.hasExamDate = false
        #expect(model.draft.examDate == nil)
    }

    @Test("editing an existing deck reports dirty state and saves in place")
    func editExisting() async throws {
        let harness = Harness()
        let deck = harness.deck("Before")
        try await harness.store.save(deck)
        let model = editor(harness, deck: deck)
        #expect(!model.isNew)
        #expect(!model.isDirty)
        model.draft.title = "After"
        #expect(model.isDirty)
        #expect(await model.save())
        let all = try await harness.store.decks()
        #expect(all.map(\.title) == ["After"])
    }

    @Test("removing an outcome in the editor unlinks it from cards")
    func removingOutcomeUnlinks() async throws {
        let harness = Harness()
        let deck = harness.deck("D", outcomes: ["keep", "drop"])
        let card = harness.mcCard(deckID: deck.id, outcomeIDs: deck.outcomes.map(\.id))
        let store = InMemoryStore(decks: [deck], cards: [card])
        let model = DeckEditorViewModel(deck: deck, decks: store, changes: harness.changes, clock: harness.clock)
        model.removeOutcome(id: deck.outcomes[1].id)
        #expect(await model.save())
        #expect(try await store.cards(deckID: deck.id).first?.outcomeIDs == [deck.outcomes[0].id])
    }
}
