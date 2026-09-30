public import Domain
public import Foundation
public import Observation

@MainActor
@Observable
public final class DeckEditorViewModel {
    public var draft: Deck
    public var newTagText = ""
    public private(set) var showIssues = false
    public private(set) var isSaving = false
    public var errorMessage: String?

    public let isNew: Bool
    private let original: Deck
    private let decks: any DeckRepository
    private let changes: ChangeTracker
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

    // MARK: Tags

    /// Turns text typed in the tag field (comma or newline separated) into tags.
    public func commitTagText() {
        let parts = newTagText.split(whereSeparator: { $0 == "," || $0.isNewline }).map(String.init)
        newTagText = ""
        draft.tags = Deck.normalizedTags(draft.tags + parts)
    }

    public func removeTag(_ tag: String) {
        draft.tags.removeAll { $0 == tag }
    }

    // MARK: Outcomes

    @discardableResult
    public func addOutcome(text: String = "") -> UUID {
        let outcome = LearningOutcome(text: text)
        draft.outcomes.append(outcome)
        return outcome.id
    }

    public func removeOutcome(id: UUID) {
        draft.outcomes.removeAll { $0.id == id }
    }

    public func moveOutcomes(from offsets: IndexSet, to destination: Int) {
        var outcomes = draft.outcomes
        let moving = offsets.map { outcomes[$0] }
        let offsetBefore = offsets.filter { $0 < destination }.count
        for index in offsets.sorted(by: >) { outcomes.remove(at: index) }
        outcomes.insert(contentsOf: moving, at: destination - offsetBefore)
        draft.outcomes = outcomes
    }

    // MARK: Exam date

    public var hasExamDate: Bool {
        get { draft.examDate != nil }
        set {
            if newValue {
                draft.examDate = draft.examDate ?? clock.now.addingTimeInterval(30 * 86_400)
            } else {
                draft.examDate = nil
            }
        }
    }

    // MARK: Saving

    /// Returns true if the deck was saved.
    public func save() async -> Bool {
        commitTagText()
        showIssues = true
        guard issues.isEmpty else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            var toSave = draft
            toSave.updatedAt = clock.now
            try await decks.save(toSave)
            changes.didChange()
            return true
        } catch {
            errorMessage = DeckLibraryViewModel.message(for: error)
            return false
        }
    }
}
