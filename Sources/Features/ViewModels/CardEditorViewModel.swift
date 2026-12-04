public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class CardEditorViewModel: ViewModel {
    public var kind = CardKind.multipleChoice
    public var prompt = ""
    public var explanation = ""
    public var options = (0..<4).map { _ in ChoiceOption(text: "") }
    public var correctOptionID: UUID?
    public var referenceAnswer = ""
    public var gradingNotes = ""
    public var selectedOutcomeIDs: Set<UUID> = []
    /// Whether ambient mode may ask the card. Only multiple-choice cards are asked there.
    public var showsInAmbient = true

    public private(set) var showIssues = false
    public private(set) var isSaving = false
    public var errorMessage: String?

    public let deck: Deck
    public let isNew: Bool
    /// A multiple-choice card being made written: the kind is fixed, and saving starts the card's schedule over.
    public let isMakingWritten: Bool
    let changes: ChangeTracker
    private let cardID: UUID
    private let createdAt: Date
    private let suspended: Bool
    /// Where the card came from. Editing keeps it: the card still draws on the same pages.
    public let source: CardSource?
    /// Stands in for "no option chosen", so `currentCard` stays valid (and stable) while the user hasn't picked.
    private let noSelection = UUID()
    /// Where a finished card goes: into the deck, or back to the review of suggested cards.
    private let store: @MainActor (Card) async throws -> Void
    private let clock: any AppClock
    /// The card as first loaded, to detect unsaved edits.
    private var baseline: Card?

    /// Pass `nil` for `card` to create a new card in `deck`.
    public convenience init(
        deck: Deck, card: Card?, cards: any CardRepository, changes: ChangeTracker, clock: any AppClock
    ) {
        self.init(deck: deck, card: card, changes: changes, clock: clock) { try await cards.save($0) }
    }

    /// Makes a multiple-choice card written: the correct option becomes the reference answer, and the question,
    /// explanation, outcomes and source are kept. Saving converts the card and starts its schedule over, keeping its
    /// history, since recalling an answer is a harder test than recognising it.
    public convenience init(
        writtenVersionOf card: Card, deck: Deck, cards: any CardRepository, reviews: any ReviewRepository,
        changes: ChangeTracker, clock: any AppClock, onSaved: @escaping @MainActor () -> Void
    ) {
        self.init(deck: deck, card: card, changes: changes, clock: clock, makingWritten: true) { written in
            try await cards.save(written)
            try await reviews.resetSchedule(cardID: written.id)
            onSaved()
        }
    }

    /// Edits a suggested card that is not in the deck yet. Saving hands the card to `onSave`, cleaned and checked
    /// as the deck would, instead of adding it.
    public convenience init(
        suggestion card: Card, deck: Deck, changes: ChangeTracker, clock: any AppClock,
        onSave: @escaping @MainActor (Card) -> Void
    ) {
        self.init(deck: deck, card: card, changes: changes, clock: clock) { onSave(try $0.validatedForSave(in: deck)) }
    }

    private init(
        deck: Deck, card: Card?, changes: ChangeTracker, clock: any AppClock, makingWritten: Bool = false,
        store: @escaping @MainActor (Card) async throws -> Void
    ) {
        self.deck = deck
        self.isNew = card == nil
        isMakingWritten = makingWritten
        self.cardID = card?.id ?? UUID()
        self.createdAt = card?.createdAt ?? clock.now
        self.suspended = card?.suspended ?? false
        self.source = card?.source
        self.store = store
        self.changes = changes
        self.clock = clock

        switch card?.content {
        case .multipleChoice(let prompt, let options, let correct)?:
            self.prompt = prompt
            self.options = options
            correctOptionID = correct
        case .freeText(let prompt, let reference, let notes)?:
            kind = .freeText
            self.prompt = prompt
            referenceAnswer = reference
            gradingNotes = notes ?? ""
        case nil:
            break
        }
        explanation = card?.explanation ?? ""
        selectedOutcomeIDs = Set(card?.outcomeIDs ?? [])
        showsInAmbient = card?.showsInAmbient ?? true
        if makingWritten, let correct = options.first(where: { $0.id == correctOptionID }) {
            kind = .freeText
            referenceAnswer = correct.text
        }
        // Taken after any change above, which the user did not make: closing straight away asks nothing.
        baseline = currentCard
    }

    /// The card as currently entered (not yet cleaned or validated).
    public var currentCard: Card {
        let content: CardContent
        switch kind {
        case .multipleChoice:
            content = .multipleChoice(
                prompt: prompt, options: options, correctOptionID: correctOptionID ?? noSelection)
        case .freeText:
            content = .freeText(prompt: prompt, referenceAnswer: referenceAnswer, gradingNotes: gradingNotes)
        }
        // Keep outcome order stable: the deck's own order.
        let outcomeIDs = deck.outcomes.map(\.id).filter(selectedOutcomeIDs.contains)
        return Card(
            id: cardID,
            deckID: deck.id,
            content: content,
            explanation: explanation,
            outcomeIDs: outcomeIDs,
            suspended: suspended,
            showsInAmbient: showsInAmbient,
            source: source,
            createdAt: createdAt,
            updatedAt: createdAt)
    }

    public var issues: [ValidationIssue] { currentCard.validationIssues() }
    public var visibleIssues: [ValidationIssue] { showIssues ? issues : [] }
    public var isDirty: Bool { currentCard != baseline }

    /// Problems with the formatting (formulas, charts) in any field, for display as warnings. They do not block saving.
    public var formattingWarnings: [String] {
        FormattingCheck.problems(in: currentCard)
    }

    // MARK: Options

    public var canAddOption: Bool { options.count < Card.maxOptions }
    public var canRemoveOption: Bool { options.count > Card.minOptions }

    public func addOption() {
        guard canAddOption else { return }
        options.append(ChoiceOption(text: ""))
    }

    public func removeOption(id: UUID) {
        guard canRemoveOption else { return }
        options.removeAll { $0.id == id }
        if correctOptionID == id { correctOptionID = nil }
    }

    /// The text of an option, found by id: a field still on screen after its option was removed reads nothing.
    public func optionText(id: UUID) -> String {
        options.first { $0.id == id }?.text ?? ""
    }

    /// Changes the text of an option. A write for an option that has been removed is ignored.
    public func setOptionText(_ text: String, id: UUID) {
        guard let index = options.firstIndex(where: { $0.id == id }) else { return }
        options[index].text = text
    }

    public func toggleOutcome(_ id: UUID) {
        if selectedOutcomeIDs.contains(id) {
            selectedOutcomeIDs.remove(id)
        } else {
            selectedOutcomeIDs.insert(id)
        }
    }

    /// Returns true if the card was saved.
    public func save() async -> Bool {
        showIssues = true
        guard issues.isEmpty else { return false }
        isSaving = true
        defer { isSaving = false }
        var card = currentCard
        card.updatedAt = clock.now
        return await mutate { try await store(card) }
    }
}
