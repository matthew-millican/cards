public import Domain
public import Foundation

/// An ambient card as a notification, on the iPad and iPhone, where an app cannot put anything on screen by
/// itself. It shows the question; tapping it opens the app at the card.
public struct AmbientNotification: Equatable, Sendable {
    public let id: String
    public let time: Date
    public let cardID: UUID
    public let deckTitle: String
    /// The question, as plain text: a notification cannot draw maths.
    public let prompt: String

    /// `card` asked at `time`. Nil unless it is a multiple-choice card: ambient mode asks only those.
    public init?(card: Card, deckTitle: String, at time: Date) {
        guard case .multipleChoice(let prompt, _, _) = card.content else { return nil }
        id = "ambient-\(card.id.uuidString)-\(Int(time.timeIntervalSince1970))"
        self.time = time
        cardID = card.id
        self.deckTitle = deckTitle
        self.prompt = RichTextParser.plainText(prompt)
    }
}

/// A notification the user tapped: which one it was, and the card to open.
public struct AmbientNotificationTap: Equatable, Sendable {
    public let notificationID: String
    public let cardID: UUID

    public init(notificationID: String, cardID: UUID) {
        self.notificationID = notificationID
        self.cardID = cardID
    }
}

/// Shows ambient cards as notifications. Behind a protocol, like every service outside the app.
public protocol AmbientNotifier: Sendable {
    /// Asks the user, the first time, whether the app may send notifications. True if it may.
    func requestPermission() async -> Bool
    /// Replaces every ambient notification still to come with `notifications`.
    func schedule(_ notifications: [AmbientNotification]) async
    /// Takes a notification off the screen once its card has been answered.
    func remove(id: String) async
}
