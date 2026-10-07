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

    public private(set) var showIssues = false
    public private(set) var isSaving = false
    public var errorMessage: String?

    public let deck: Deck
    public let isNew: Bool
    let changes: ChangeTracker
    private let cardID: UUID
    private let createdAt: Date
    private let suspended: Bool
    /// Where the card came from. Editing keeps it: the card still draws on the same pages.
    private let source: CardSource?
    /// Stands in for "no option chosen", so `currentCard` stays valid (and stable) while the user hasn't picked.
    private let noSelection = UUID()
    private let cards: any CardRepository
    private let clock: any AppClock
    /// The card as first loaded, to detect unsaved edits.
    private var baseline: Card?

    /// Pass `nil` for `card` to create a new card in `deck`.
    public init(deck: Deck, card: Card?, cards: any CardRepository, changes: ChangeTracker, clock: any AppClock) {
        self.deck = deck
        self.isNew = card == nil
        self.cardID = card?.id ?? UUID()
        self.createdAt = card?.createdAt ?? clock.now
        self.suspended = card?.suspended ?? false
        self.source = card?.source
        self.cards = cards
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
            source: source,
            createdAt: createdAt,
            updatedAt: createdAt)
    }

    public var issues: [ValidationIssue] { currentCard.validationIssues() }
    public var visibleIssues: [ValidationIssue] { showIssues ? issues : [] }
    public var isDirty: Bool { currentCard != baseline }

    /// Problems with LaTeX in any field, for display as warnings. They do not block saving.
    public var latexWarnings: [String] {
        let fields =
            [prompt, explanation] + (kind == .multipleChoice ? options.map(\.text) : [referenceAnswer, gradingNotes])
        var seen = Set<String>()
        return fields.flatMap(RichTextParser.parse).compactMap(\.latex).compactMap { latex in
            guard let problem = MathRenderer.validationError(latex), seen.insert(latex).inserted else { return nil }
            return "\"\(latex)\": \(problem)"
        }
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
        return await mutate { try await cards.save(card) }
    }
}
