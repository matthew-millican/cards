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
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        deckID: UUID,
        content: CardContent,
        explanation: String? = nil,
        outcomeIDs: [UUID] = [],
        suspended: Bool = false,
        createdAt: Date,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.deckID = deckID
        self.content = content
        self.explanation = explanation
        self.outcomeIDs = outcomeIDs
        self.suspended = suspended
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

extension Card {
    public static let minOptions = 2
    public static let maxOptions = 6

    public func validationIssues() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        if blank(content.prompt) { issues.append(.promptEmpty) }

        switch content {
        case .multipleChoice(_, let options, let correctOptionID):
            if options.count < Self.minOptions { issues.append(.tooFewOptions(min: Self.minOptions)) }
            if options.count > Self.maxOptions { issues.append(.tooManyOptions(max: Self.maxOptions)) }
            if options.contains(where: { blank($0.text) }) { issues.append(.optionEmpty) }
            let normalized = options.map {
                $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }.filter { !$0.isEmpty }
            if Set(normalized).count != normalized.count { issues.append(.duplicateOptions) }
            if !options.contains(where: { $0.id == correctOptionID }) { issues.append(.noCorrectOption) }
        case .freeText(_, let referenceAnswer, _):
            if blank(referenceAnswer) { issues.append(.referenceAnswerEmpty) }
        }
        return issues
    }

    /// A copy with whitespace trimmed, ready to store.
    public func cleaned() -> Card {
        func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        func trimOptional(_ text: String?) -> String? {
            guard let text else { return nil }
            let trimmed = trim(text)
            return trimmed.isEmpty ? nil : trimmed
        }
        var copy = self
        switch content {
        case .multipleChoice(let prompt, let options, let correct):
            copy.content = .multipleChoice(
                prompt: trim(prompt),
                options: options.map { ChoiceOption(id: $0.id, text: trim($0.text)) },
                correctOptionID: correct)
        case .freeText(let prompt, let reference, let notes):
            copy.content = .freeText(
                prompt: trim(prompt), referenceAnswer: trim(reference), gradingNotes: trimOptional(notes))
        }
        copy.explanation = trimOptional(explanation)
        return copy
    }
}
