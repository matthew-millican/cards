public import Domain
public import Foundation

/// An ambient card as a notification, on the iPad and iPhone, where an app cannot put anything on screen by
/// itself. It is answered from the notification's buttons, so it has at most `maxOptions` options.
public struct AmbientNotification: Equatable, Sendable {
    /// A notification has room for four buttons, and one is "I don't know".
    public static let maxOptions = 3

    public let id: String
    public let time: Date
    public let cardID: UUID
    public let deckID: UUID
    public let deckTitle: String
    /// The question, as plain text: a notification cannot draw maths.
    public let prompt: String
    public let options: [ChoiceOption]
    public let correctOptionID: UUID
    public let explanation: String?

    /// A notification as it was sent, put back together from what the system hands back with an answer.
    init(
        id: String, time: Date, cardID: UUID, deckID: UUID, deckTitle: String, prompt: String,
        options: [ChoiceOption], correctOptionID: UUID, explanation: String?
    ) {
        self.id = id
        self.time = time
        self.cardID = cardID
        self.deckID = deckID
        self.deckTitle = deckTitle
        self.prompt = prompt
        self.options = options
        self.correctOptionID = correctOptionID
        self.explanation = explanation
    }

    /// `card` asked at `time`. A card with more options than fit is asked with its correct answer and others
    /// chosen at random, in a random order: a little easier, which ambient answers allow for, being lighter
    /// evidence.
    public init?(
        card: Card, deckTitle: String, at time: Date, using random: inout some RandomNumberGenerator
    ) {
        guard case .multipleChoice(let prompt, let options, let correctOptionID) = card.content,
            let correct = options.first(where: { $0.id == correctOptionID })
        else { return nil }
        let others = options.filter { $0.id != correctOptionID }.shuffled(using: &random)
        let chosen = ([correct] + others.prefix(Self.maxOptions - 1)).shuffled(using: &random)
        self.init(
            id: "ambient-\(card.id.uuidString)-\(Int(time.timeIntervalSince1970))", time: time, cardID: card.id,
            deckID: card.deckID, deckTitle: deckTitle, prompt: RichTextParser.plainText(prompt),
            options: chosen.map { ChoiceOption(id: $0.id, text: RichTextParser.plainText($0.text)) },
            correctOptionID: correctOptionID, explanation: card.explanation.map(RichTextParser.plainText))
    }
}

/// An answer given from an ambient notification.
public struct AmbientAnswer: Equatable, Sendable {
    public let notification: AmbientNotification
    /// The option chosen; nil for "I don't know".
    public let chosen: UUID?

    public init(notification: AmbientNotification, chosen: UUID?) {
        self.notification = notification
        self.chosen = chosen
    }

    public var outcome: ReviewOutcome {
        guard let chosen else { return .dontKnow }
        return chosen == notification.correctOptionID ? .correct : .incorrect
    }
}

/// Shows ambient cards as notifications. Behind a protocol, like every service outside the app.
public protocol AmbientNotifier: Sendable {
    /// Asks the user, the first time, whether the app may send notifications. True if it may.
    func requestPermission() async -> Bool
    /// Replaces every ambient notification still to come with `notifications`.
    func schedule(_ notifications: [AmbientNotification]) async
    /// Says straight away how an answer went.
    func sendResult(title: String, body: String) async
}
