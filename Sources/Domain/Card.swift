public import Foundation

public struct ChoiceOption: Sendable, Equatable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

/// What the card asks and how it is answered. Text fields may contain Markdown and LaTeX.
public enum CardContent: Sendable, Equatable, Codable {
    /// Exactly one option is correct.
    case multipleChoice(prompt: String, options: [ChoiceOption], correctOptionID: UUID)
    case freeText(prompt: String, referenceAnswer: String, gradingNotes: String?)

    public var prompt: String {
        switch self {
        case .multipleChoice(let prompt, _, _): prompt
        case .freeText(let prompt, _, _): prompt
        }
    }

    public var kind: CardKind {
        switch self {
        case .multipleChoice: .multipleChoice
        case .freeText: .freeText
        }
    }
}

public enum CardKind: String, Sendable, Codable, CaseIterable {
    case multipleChoice
    case freeText
}

/// Where a card came from: the document it was made from, and the pages it draws on.
public struct CardSource: Sendable, Equatable, Codable {
    /// The document's title, or its file name when it has none.
    public var document: String
    /// Page numbers as the document's own viewer shows them, starting at 1.
    public var pages: ClosedRange<Int>

    public init(document: String, pages: ClosedRange<Int>) {
        self.document = document
        self.pages = pages
    }
}

public struct Card: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var deckID: UUID
    public var content: CardContent
    /// Shown after answering. May contain Markdown and LaTeX.
    public var explanation: String?
    /// Learning outcomes of the parent deck that this card evidences.
    public var outcomeIDs: [UUID]
    /// Suspended cards are never scheduled.
    public var suspended: Bool
    /// Whether ambient mode may ask it. Only multiple-choice cards are asked there; the user can leave out those
    /// that need working through.
    public var showsInAmbient: Bool
    /// The document the card was made from, if it was made from one.
    public var source: CardSource?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        deckID: UUID,
        content: CardContent,
        explanation: String? = nil,
        outcomeIDs: [UUID] = [],
        suspended: Bool = false,
        showsInAmbient: Bool = true,
        source: CardSource? = nil,
        createdAt: Date,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.deckID = deckID
        self.content = content
        self.explanation = explanation
        self.outcomeIDs = outcomeIDs
        self.suspended = suspended
        self.showsInAmbient = showsInAmbient
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

extension Card {
    private enum CodingKeys: String, CodingKey {
        case id, deckID, content, explanation, outcomeIDs, suspended, showsInAmbient, source, createdAt, updatedAt
    }

    /// Backups made before `showsInAmbient` was added have no such value: those cards are asked, as they were.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        deckID = try values.decode(UUID.self, forKey: .deckID)
        content = try values.decode(CardContent.self, forKey: .content)
        explanation = try values.decodeIfPresent(String.self, forKey: .explanation)
        outcomeIDs = try values.decode([UUID].self, forKey: .outcomeIDs)
        suspended = try values.decode(Bool.self, forKey: .suspended)
        showsInAmbient = try values.decodeIfPresent(Bool.self, forKey: .showsInAmbient) ?? true
        source = try values.decodeIfPresent(CardSource.self, forKey: .source)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
    }
}

extension Card {
    public static let minOptions = 2
    public static let maxOptions = 6

    public func validationIssues() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if content.prompt.isBlank { issues.append(.promptEmpty) }

        switch content {
        case .multipleChoice(_, let options, let correctOptionID):
            if options.count < Self.minOptions { issues.append(.tooFewOptions(min: Self.minOptions)) }
            if options.count > Self.maxOptions { issues.append(.tooManyOptions(max: Self.maxOptions)) }
            if options.contains(where: { $0.text.isBlank }) { issues.append(.optionEmpty) }
            let texts = options.map { $0.text.trimmed.lowercased() }.filter { !$0.isEmpty }
            if Set(texts).count != texts.count { issues.append(.duplicateOptions) }
            if !options.contains(where: { $0.id == correctOptionID }) { issues.append(.noCorrectOption) }
        case .freeText(_, let referenceAnswer, _):
            if referenceAnswer.isBlank { issues.append(.referenceAnswerEmpty) }
        }
        return issues
    }

    /// The card as it should be stored: trimmed, linked only to outcomes that exist on `deck`.
    /// Throws `AppError.validation` for the first problem.
    public func validatedForSave(in deck: Deck) throws -> Card {
        if let issue = validationIssues().first { throw AppError.validation(issue.message) }
        var clean = self
        switch content {
        case .multipleChoice(let prompt, let options, let correct):
            clean.content = .multipleChoice(
                prompt: prompt.trimmed,
                options: options.map { ChoiceOption(id: $0.id, text: $0.text.trimmed) },
                correctOptionID: correct)
        case .freeText(let prompt, let reference, let notes):
            clean.content = .freeText(
                prompt: prompt.trimmed, referenceAnswer: reference.trimmed, gradingNotes: notes?.trimmedOrNil)
        }
        clean.explanation = explanation?.trimmedOrNil
        let validOutcomes = Set(deck.outcomes.map(\.id))
        clean.outcomeIDs = outcomeIDs.filter(validOutcomes.contains)
        return clean
    }
}
