public import Foundation

/// Which kinds of card to make from a document.
public enum GenerationKinds: String, Sendable, Codable, CaseIterable {
    case multipleChoice
    case written
    case both
}

/// How many cards to make from a document: about so many a page, or exactly the number the user chose.
public enum GenerationAmount: String, Sendable, Codable, CaseIterable {
    case keyIdeas
    case standard
    case thorough
    case exactly

    /// Roughly how many cards each page of an ordinary lecture document should give. For `exactly`, which takes the
    /// user's number, it is the rate that number starts from: Standard's.
    public var cardsPerPage: Double {
        switch self {
        case .keyIdeas: 0.5
        case .standard, .exactly: 1
        case .thorough: 2
        }
    }

    /// Roughly how many cards to make from `pageCount` pages: at least one.
    public func cards(forPages pageCount: Int) -> Int {
        max(1, Int((Double(pageCount) * cardsPerPage).rounded()))
    }

    /// `total` cards shared out across parts of a document by their pages, each part asking for at least one. The
    /// shares add up to `total` unless there are more parts than that.
    public static func share(_ total: Int, across parts: [ClosedRange<Int>]) -> [Int] {
        let pages = parts.map(\.count)
        let allPages = Double(pages.reduce(0, +))
        let exact = pages.map { Double(total) * Double($0) / max(allPages, 1) }
        var shares = exact.map { max(1, Int($0)) }
        // What is left goes to the parts furthest below their exact share, the earlier part first on a tie.
        let remainders = exact.indices.map { exact[$0] - Double(shares[$0]) }
        let byRemainder = remainders.indices.sorted {
            remainders[$0] == remainders[$1] ? $0 < $1 : remainders[$0] > remainders[$1]
        }
        for index in byRemainder.prefix(max(0, total - shares.reduce(0, +))) { shares[index] += 1 }
        return shares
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
    /// How many cards to make from these pages, and whether that is the user's own number, to be met if the pages
    /// allow, rather than a guide.
    public var cardsWanted: Int
    public var isExact: Bool
    /// The deck's learning outcomes, when the cards should be aimed at them; empty otherwise.
    public var learningOutcomes: [String]
    /// Anything else the user asked for, such as "focus on definitions".
    public var guidance: String?

    public init(
        document: Data, documentTitle: String, pages: ClosedRange<Int>, kinds: GenerationKinds, cardsWanted: Int,
        isExact: Bool = false, learningOutcomes: [String], guidance: String?
    ) {
        self.document = document
        self.documentTitle = documentTitle
        self.pages = pages
        self.kinds = kinds
        self.cardsWanted = cardsWanted
        self.isExact = isExact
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
