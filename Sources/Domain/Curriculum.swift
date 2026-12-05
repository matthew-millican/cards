public import Foundation

/// An exam revision guide to check decks against: a PDF, or plain text such as Markdown.
public enum CurriculumGuide: Sendable, Equatable {
    case pdf(Data)
    case text(String)
}

/// What the AI is given to check decks against a revision guide.
public struct CurriculumCheckRequest: Sendable, Equatable {
    /// A card as sent: a short number standing for it, its question and its answer. Explanations are not sent, to
    /// keep the request small.
    public struct CardEntry: Sendable, Equatable {
        public var number: Int
        public var question: String
        public var answer: String

        public init(number: Int, question: String, answer: String) {
            self.number = number
            self.question = question
            self.answer = answer
        }
    }

    public struct DeckEntry: Sendable, Equatable {
        public var title: String
        public var outcomes: [String]
        public var cards: [CardEntry]

        public init(title: String, outcomes: [String], cards: [CardEntry]) {
            self.title = title
            self.outcomes = outcomes
            self.cards = cards
        }
    }

    public var guide: CurriculumGuide
    public var decks: [DeckEntry]

    public init(guide: CurriculumGuide, decks: [DeckEntry]) {
        self.guide = guide
        self.decks = decks
    }
}

/// How much of a guide's topic the cards cover.
public enum CurriculumCoverage: String, Codable, Sendable, CaseIterable {
    case covered
    case partial
    case missing
}

/// The AI's reading of a guide against the cards.
public struct CurriculumReply: Sendable, Equatable {
    public struct Topic: Sendable, Equatable {
        public var title: String
        /// The guide's heading the topic sits under, if it has one.
        public var section: String?
        public var coverage: CurriculumCoverage
        /// The numbers of the cards that cover it, as in the request.
        public var cardNumbers: [Int]
        /// One sentence: what the cards test, what is missing, or what to add.
        public var note: String

        public init(title: String, section: String?, coverage: CurriculumCoverage, cardNumbers: [Int], note: String) {
            self.title = title
            self.section = section
            self.coverage = coverage
            self.cardNumbers = cardNumbers
            self.note = note
        }
    }

    public var summary: String
    /// In the guide's order.
    public var topics: [Topic]

    public init(summary: String, topics: [Topic]) {
        self.summary = summary
        self.topics = topics
    }
}

/// A finished check of decks against a revision guide, kept in the library.
public struct CurriculumCheck: Identifiable, Equatable, Sendable {
    public struct Topic: Codable, Equatable, Sendable {
        public var title: String
        public var section: String?
        public var coverage: CurriculumCoverage
        /// The cards that cover it, by id, so the check still names them after other cards change.
        public var cardIDs: [UUID]
        public var note: String

        public init(title: String, section: String?, coverage: CurriculumCoverage, cardIDs: [UUID], note: String) {
            self.title = title
            self.section = section
            self.coverage = coverage
            self.cardIDs = cardIDs
            self.note = note
        }
    }

    public var id: UUID
    public var checkedAt: Date
    /// The guide it was made from, kept apart from its checks so that checking it again shares it.
    public var guideID: UUID
    /// The guide's file name, to show which guide was checked.
    public var guideName: String
    public var deckIDs: [UUID]
    public var summary: String
    /// In the guide's order.
    public var topics: [Topic]

    public init(
        id: UUID = UUID(), checkedAt: Date, guideID: UUID, guideName: String, deckIDs: [UUID], summary: String,
        topics: [Topic]
    ) {
        self.id = id
        self.checkedAt = checkedAt
        self.guideID = guideID
        self.guideName = guideName
        self.deckIDs = deckIDs
        self.summary = summary
        self.topics = topics
    }
}

/// Checks decks against a revision guide with an AI.
public protocol CurriculumChecker: Sendable {
    /// What checking `request` is expected to cost. It is sent to be counted, but nothing is checked or charged.
    /// Throws `AppError.grading` if it cannot be counted.
    func estimate(_ request: CurriculumCheckRequest) async throws -> GenerationEstimate
    /// Throws `AppError.grading` if no usable reply comes back.
    func check(_ request: CurriculumCheckRequest) async throws -> CurriculumReply
}
