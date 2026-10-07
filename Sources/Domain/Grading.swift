/// How a written answer was judged against the reference answer.
public struct Grade: Equatable, Sendable, Codable {
    /// From 0 (nothing right) to 1 (fully correct and complete).
    public var score: Double
    public var feedback: String
    public var matchedPoints: [String]
    public var missingPoints: [String]
    /// Which model graded it, and which version of the grading prompt it was given.
    public var model: String
    public var promptVersion: Int

    public init(
        score: Double, feedback: String, matchedPoints: [String], missingPoints: [String], model: String,
        promptVersion: Int
    ) {
        self.score = score
        self.feedback = feedback
        self.matchedPoints = matchedPoints
        self.missingPoints = missingPoints
        self.model = model
        self.promptVersion = promptVersion
    }
}

/// What the user wrote for a free-text card, and how it was judged.
public struct FreeTextAnswer: Equatable, Sendable, Codable {
    public var text: String
    /// The grader's verdict; nil if grading was unavailable and the user judged their own answer.
    public var grade: Grade?
    /// True if the user replaced the grader's verdict with their own.
    public var overridden: Bool

    public init(text: String, grade: Grade?, overridden: Bool = false) {
        self.text = text
        self.grade = grade
        self.overridden = overridden
    }
}

extension Rating {
    /// The rating a graded free-text answer earns: below 0.4 again, up to 0.65 hard, up to 0.9 good, above easy.
    public init(score: Double) {
        switch score {
        case ..<0.4: self = .again
        case ..<0.65: self = .hard
        case ...0.9: self = .good
        default: self = .easy
        }
    }
}

public struct GradingRequest: Sendable {
    public var prompt: String
    public var referenceAnswer: String
    public var gradingNotes: String?
    public var learningOutcomes: [String]
    public var answer: String

    public init(
        prompt: String, referenceAnswer: String, gradingNotes: String?, learningOutcomes: [String], answer: String
    ) {
        self.prompt = prompt
        self.referenceAnswer = referenceAnswer
        self.gradingNotes = gradingNotes
        self.learningOutcomes = learningOutcomes
        self.answer = answer
    }
}

public protocol AnswerGrader: Sendable {
    /// Throws `AppError.grading` if the answer cannot be graded.
    func grade(_ request: GradingRequest) async throws -> Grade
    /// Checks that `key` is accepted, without spending anything.
    func verifyKey(_ key: String) async throws
}

/// Where the grading service's API key is kept.
public protocol APIKeyStore: Sendable {
    func load() throws -> String?
    func save(_ key: String) throws
    func delete() throws
}

/// Why a request to the AI, such as grading an answer or suggesting a rewrite, could not be completed.
public enum GradingProblem: Error, Sendable, Equatable {
    case noAPIKey
    case invalidAPIKey
    case rateLimited
    case serviceUnavailable
    case offline
    case timedOut
    case spendLimitReached
    case requestRejected
    case requestTooLarge
    case unusableResponse

    public var message: String {
        switch self {
        case .noAPIKey:
            "Add your Anthropic API key in Settings to use the AI features, such as grading written answers."
        case .invalidAPIKey: "Your API key was not accepted. Check it in Settings."
        case .rateLimited: "Anthropic is limiting requests right now. Try again in a moment."
        case .serviceUnavailable: "The AI service is busy. Try again in a moment."
        case .offline: "You appear to be offline."
        case .timedOut: "The request took too long."
        case .spendLimitReached: "You have reached this month's AI spend limit. You can raise it in Settings."
        case .requestRejected:
            "Anthropic refused the request. Check your account's billing and credit, or try another model in Settings."
        case .requestTooLarge: "This was too large for Anthropic to accept. With a PDF, choose fewer pages."
        case .unusableResponse: "The AI's reply could not be understood."
        }
    }
}
