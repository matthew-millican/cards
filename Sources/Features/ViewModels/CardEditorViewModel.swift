public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class CardEditorViewModel {
    public var kind: CardKind
    public var prompt: String
    public var explanation: String
    public var options: [ChoiceOption]
    public var correctOptionID: UUID?
    public var referenceAnswer: String
    public var gradingNotes: String
    public var selectedOutcomeIDs: Set<UUID>

    public private(set) var showIssues = false
    public private(set) var isSaving = false
    public var errorMessage: String?

    public let deck: Deck
    public let isNew: Bool
    private let cardID: UUID
    private let createdAt: Date
    private let suspended: Bool
    private let cards: any CardRepository
    private let changes: ChangeTracker
    private let clock: any AppClock
    /// The card as first loaded, to detect unsaved edits.
    private var baseline: Card?

    /// Pass `nil` for `card` to create a new card in `deck`.
    public init(deck: Deck, card: Card?, cards: any CardRepository, changes: ChangeTracker, clock: any AppClock) {
        self.deck = deck
        self.cardID = card?.id ?? UUID()
        self.createdAt = card?.createdAt ?? clock.now
        self.suspended = card?.suspended ?? false
        self.isNew = card == nil
        self.cards = cards
        self.changes = changes
        self.clock = clock

        switch card?.content {
        case .multipleChoice(let prompt, let options, let correct):
            kind = .multipleChoice
            self.prompt = prompt
            self.options = options
            correctOptionID = correct
            referenceAnswer = ""
            gradingNotes = ""
        case .freeText(let prompt, let reference, let notes):
            kind = .freeText
            self.prompt = prompt
            self.options = Self.blankOptions(4)
            correctOptionID = nil
            referenceAnswer = reference
            gradingNotes = notes ?? ""
        case nil:
            kind = .multipleChoice
            prompt = ""
            options = Self.blankOptions(4)
            correctOptionID = nil
            referenceAnswer = ""
            gradingNotes = ""
        }
        explanation = card?.explanation ?? ""
        selectedOutcomeIDs = Set(card?.outcomeIDs ?? [])
        baseline = currentCard
    }

    private static let noCorrectOption = UUID(uuidString: "00000000-0000-0000-0000-000000000000") ?? UUID()

    private static func blankOptions(_ count: Int) -> [ChoiceOption] {
        (0..<count).map { _ in ChoiceOption(text: "") }
    }

    /// The card as currently entered (not yet cleaned or validated).
    public var currentCard: Card {
        let content: CardContent
        switch kind {
        case .multipleChoice:
            // A fixed id that matches no option makes "no correct option" a validation issue while
            // keeping `currentCard` stable between reads (needed for `isDirty`).
            content = .multipleChoice(
                prompt: prompt, options: options, correctOptionID: correctOptionID ?? Self.noCorrectOption)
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
            createdAt: createdAt,
            updatedAt: createdAt)
    }

    public var issues: [ValidationIssue] { currentCard.validationIssues() }
    public var visibleIssues: [ValidationIssue] { showIssues ? issues : [] }
    public var isDirty: Bool { currentCard != baseline }

    /// Problems with LaTeX in any field, for display as warnings. They do not block saving.
    public var latexWarnings: [String] {
        var fields: [String] = [prompt, explanation]
        switch kind {
        case .multipleChoice: fields += options.map(\.text)
        case .freeText: fields += [referenceAnswer, gradingNotes]
        }
        var seen = Set<String>()
        var warnings: [String] = []
        for field in fields {
            for segment in RichTextParser.parse(field) {
                let latex: String
                switch segment {
                case .inlineMath(let value), .displayMath(let value): latex = value
                case .text: continue
                }
                if let problem = MathRenderer.validationError(latex), seen.insert(latex).inserted {
                    warnings.append("\"\(latex)\": \(problem)")
                }
            }
        }
        return warnings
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

    public func moveOptions(from offsets: IndexSet, to destination: Int) {
        var moved = options
        let moving = offsets.map { moved[$0] }
        let offsetBefore = offsets.filter { $0 < destination }.count
        for index in offsets.sorted(by: >) { moved.remove(at: index) }
        moved.insert(contentsOf: moving, at: destination - offsetBefore)
        options = moved
    }

    public func toggleOutcome(_ id: UUID) {
        if selectedOutcomeIDs.contains(id) {
            selectedOutcomeIDs.remove(id)
        } else {
            selectedOutcomeIDs.insert(id)
        }
    }

    // MARK: Saving

    /// Returns true if the card was saved.
    public func save() async -> Bool {
        showIssues = true
        guard issues.isEmpty else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            var toSave = currentCard
            toSave.updatedAt = clock.now
            try await cards.save(toSave)
            changes.didChange()
            return true
        } catch {
            errorMessage = DeckLibraryViewModel.message(for: error)
            return false
        }
    }
}
