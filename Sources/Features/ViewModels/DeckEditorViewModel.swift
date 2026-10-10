public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class DeckEditorViewModel: ViewModel {
    public var draft: Deck
    public var newTagText = ""
    public private(set) var showIssues = false
    public private(set) var isSaving = false
    public var errorMessage: String?

    public let isNew: Bool
    let changes: ChangeTracker
    private let original: Deck
    private let decks: any DeckRepository
    private let clock: any AppClock

    /// Pass `nil` to create a new deck.
    public init(deck: Deck?, decks: any DeckRepository, changes: ChangeTracker, clock: any AppClock) {
        let starting = deck ?? Deck(title: "", createdAt: clock.now)
        self.draft = starting
        self.original = starting
        self.isNew = deck == nil
        self.decks = decks
        self.changes = changes
        self.clock = clock
    }

    public var issues: [ValidationIssue] { draft.validationIssues() }
    /// Issues to display; empty until the user has tried to save.
    public var visibleIssues: [ValidationIssue] { showIssues ? issues : [] }
    public var isDirty: Bool { draft != original || !newTagText.isEmpty }

    /// Turns text typed in the tag field (comma or newline separated) into tags.
    public func commitTagText() {
        let parts = newTagText.split(whereSeparator: { $0 == "," || $0.isNewline }).map(String.init)
        newTagText = ""
        draft.tags = Deck.normalizedTags(draft.tags + parts)
    }

    public func removeTag(_ tag: String) {
        draft.tags.removeAll { $0 == tag }
    }

    @discardableResult
    public func addOutcome() -> UUID {
        let outcome = LearningOutcome(text: "")
        draft.outcomes.append(outcome)
        return outcome.id
    }

    public func removeOutcome(id: UUID) {
        draft.outcomes.removeAll { $0.id == id }
    }

    /// The text of an outcome, found by id: a field still on screen after its outcome was removed reads nothing.
    public func outcomeText(id: UUID) -> String {
        draft.outcomes.first { $0.id == id }?.text ?? ""
    }

    /// Changes the text of an outcome. A write for an outcome that has been removed is ignored.
    public func setOutcomeText(_ text: String, id: UUID) {
        guard let index = draft.outcomes.firstIndex(where: { $0.id == id }) else { return }
        draft.outcomes[index].text = text
    }

    public var hasExamDate: Bool {
        get { draft.examDate != nil }
        set { draft.examDate = newValue ? draft.examDate ?? clock.now.addingTimeInterval(30 * 86_400) : nil }
    }

    /// Returns true if the deck was saved.
    public func save() async -> Bool {
        commitTagText()
        showIssues = true
        guard issues.isEmpty else { return false }
        isSaving = true
        defer { isSaving = false }
        var deck = draft
        deck.updatedAt = clock.now
        return await mutate { try await decks.save(deck) }
    }
}
