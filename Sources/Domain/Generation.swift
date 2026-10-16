public import Foundation

/// Which kinds of card to make from a document.
public enum GenerationKinds: String, Sendable, Codable, CaseIterable {
    case multipleChoice
    case written
    case both
}

/// How many cards to make from a document.
public enum GenerationAmount: String, Sendable, Codable, CaseIterable {
    case keyIdeas
    case standard
    case thorough

    /// Roughly how many cards each page of an ordinary lecture document should give.
    public var cardsPerPage: Double {
        switch self {
        case .keyIdeas: 0.5
        case .standard: 1
        case .thorough: 2
        }
    }

    /// Roughly how many cards to make from `pageCount` pages: at least one.
    public func cards(forPages pageCount: Int) -> Int {
        max(1, Int((Double(pageCount) * cardsPerPage).rounded()))
    }
}

/// What the AI is given to make cards from some pages of a document.
public struct GenerationRequest: Sendable {
    /// A PDF holding only these pages.
    public var document: Data
    /// The whole document's title, or its file name.
    public var documentTitle: String
    /// Where `document`'s pages sit in the whole document, counted from 1.
    public var pages: ClosedRange<Int>
    public var kinds: GenerationKinds
    public var amount: GenerationAmount
    /// The deck's learning outcomes, when the cards should be aimed at them; empty otherwise.
    public var learningOutcomes: [String]
    /// Anything else the user asked for, such as "focus on definitions".
    public var guidance: String?

    public init(
        document: Data, documentTitle: String, pages: ClosedRange<Int>, kinds: GenerationKinds,
        amount: GenerationAmount, learningOutcomes: [String], guidance: String?
    ) {
        self.document = document
        self.documentTitle = documentTitle
        self.pages = pages
        self.kinds = kinds
        self.amount = amount
        self.learningOutcomes = learningOutcomes
        self.guidance = guidance
    }
}

/// A card the AI suggests, not yet in any deck.
public struct SuggestedCard: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var content: CardContent
    public var explanation: String?
    /// The pages of the whole document the card draws on.
    public var pages: ClosedRange<Int>
    /// Positions in the request's `learningOutcomes` of the outcomes the card evidences.
    public var outcomeIndices: [Int]

    public init(
        id: UUID = UUID(), content: CardContent, explanation: String?, pages: ClosedRange<Int>, outcomeIndices: [Int]
    ) {
        self.id = id
        self.content = content
        self.explanation = explanation
        self.pages = pages
        self.outcomeIndices = outcomeIndices
    }
}

/// The cards suggested for some pages.
public struct GenerationResult: Sendable, Equatable {
    public var cards: [SuggestedCard]
    /// Why each suggestion that was not a valid card was left out, one per card, such as "it had no correct option".
    public var leftOut: [String]

    public init(cards: [SuggestedCard], leftOut: [String] = []) {
        self.cards = cards
        self.leftOut = leftOut
    }
}

/// What making cards from some pages is expected to cost.
public struct GenerationEstimate: Sendable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    /// US dollars.
    public var cost: Double

    public init(inputTokens: Int, outputTokens: Int, cost: Double) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cost = cost
    }

    public static func + (lhs: GenerationEstimate, rhs: GenerationEstimate) -> GenerationEstimate {
        GenerationEstimate(
            inputTokens: lhs.inputTokens + rhs.inputTokens, outputTokens: lhs.outputTokens + rhs.outputTokens,
            cost: lhs.cost + rhs.cost)
    }

    public static let zero = GenerationEstimate(inputTokens: 0, outputTokens: 0, cost: 0)
}

/// Makes cards from documents with an AI.
public protocol CardGenerator: Sendable {
    /// What generating from `request` is expected to cost. The pages are sent to be counted, but nothing is
    /// generated or charged. Throws `AppError.grading` if they cannot be counted.
    func estimate(_ request: GenerationRequest) async throws -> GenerationEstimate
    /// Throws `AppError.grading` if no usable reply comes back.
    func generate(_ request: GenerationRequest) async throws -> GenerationResult
}
