import Domain
import Foundation
import UserNotifications

/// Ambient cards as the system's notifications. Each notification has a category of its own, because a category's
/// buttons are fixed and each card's options differ. Everything a notification needs to be answered travels in it,
/// so it can be answered even after the app was closed.
public struct SystemAmbientNotifier: AmbientNotifier {
    private static let dontKnowAction = "dontKnow"
    private static let optionActionPrefix = "option:"

    public init() {}

    public func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public func schedule(_ notifications: [AmbientNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        // Notifications already on screen keep their buttons, so they can still be answered.
        let delivered = await center.deliveredNotifications().compactMap {
            Self.notification(from: $0.request.content.userInfo)
        }
        center.setNotificationCategories(Set((delivered + notifications).map(Self.category)))
        for notification in notifications {
            let content = UNMutableNotificationContent()
            content.title = notification.deckTitle
            content.body = notification.prompt
            content.categoryIdentifier = notification.id
            content.userInfo = Self.userInfo(for: notification)
            let when = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: notification.time)
            try? await center.add(
                UNNotificationRequest(
                    identifier: notification.id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    public func sendResult(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// The answer a button gave, or nil for any other response, such as opening the app or dismissing.
    public static func answer(action: String, userInfo: [AnyHashable: Any]) -> AmbientAnswer? {
        guard let notification = notification(from: userInfo) else { return nil }
        if action == dontKnowAction { return AmbientAnswer(notification: notification, chosen: nil) }
        guard action.hasPrefix(optionActionPrefix),
            let chosen = UUID(uuidString: String(action.dropFirst(optionActionPrefix.count)))
        else { return nil }
        return AmbientAnswer(notification: notification, chosen: chosen)
    }

    private static func category(for notification: AmbientNotification) -> UNNotificationCategory {
        let options = notification.options.map {
            UNNotificationAction(identifier: optionActionPrefix + $0.id.uuidString, title: $0.text)
        }
        let dontKnow = UNNotificationAction(identifier: dontKnowAction, title: "I don't know")
        return UNNotificationCategory(
            identifier: notification.id, actions: options + [dontKnow], intentIdentifiers: [])
    }

    // MARK: What a notification carries

    static func userInfo(for notification: AmbientNotification) -> [String: Any] {
        [
            "id": notification.id, "time": notification.time.timeIntervalSince1970,
            "cardID": notification.cardID.uuidString, "deckID": notification.deckID.uuidString,
            "deckTitle": notification.deckTitle, "prompt": notification.prompt,
            "optionIDs": notification.options.map(\.id.uuidString), "optionTexts": notification.options.map(\.text),
            "correctOptionID": notification.correctOptionID.uuidString,
            "explanation": notification.explanation ?? "",
        ]
    }

    static func notification(from userInfo: [AnyHashable: Any]) -> AmbientNotification? {
        guard let id = userInfo["id"] as? String, let time = userInfo["time"] as? TimeInterval,
            let cardID = (userInfo["cardID"] as? String).flatMap(UUID.init(uuidString:)),
            let deckID = (userInfo["deckID"] as? String).flatMap(UUID.init(uuidString:)),
            let correctOptionID = (userInfo["correctOptionID"] as? String).flatMap(UUID.init(uuidString:)),
            let optionIDs = userInfo["optionIDs"] as? [String], let optionTexts = userInfo["optionTexts"] as? [String]
        else { return nil }
        let options = zip(optionIDs, optionTexts).compactMap { id, text in
            UUID(uuidString: id).map { ChoiceOption(id: $0, text: text) }
        }
        let explanation = userInfo["explanation"] as? String
        return AmbientNotification(
            id: id, time: Date(timeIntervalSince1970: time), cardID: cardID, deckID: deckID,
            deckTitle: userInfo["deckTitle"] as? String ?? "", prompt: userInfo["prompt"] as? String ?? "",
            options: options, correctOptionID: correctOptionID,
            explanation: explanation?.isEmpty == false ? explanation : nil)
    }
}
