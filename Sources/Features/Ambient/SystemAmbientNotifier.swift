import Foundation
import UserNotifications

/// Ambient cards as the system's notifications. A notification carries only its own id and its card's: tapping it
/// opens the card in the app.
public struct SystemAmbientNotifier: AmbientNotifier {
    private static let idKey = "id"
    private static let cardIDKey = "cardID"

    public init() {}

    public func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public func schedule(_ notifications: [AmbientNotification]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for notification in notifications {
            let content = UNMutableNotificationContent()
            content.title = notification.deckTitle
            content.body = notification.prompt
            content.userInfo = [Self.idKey: notification.id, Self.cardIDKey: notification.cardID.uuidString]
            let when = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: notification.time)
            try? await center.add(
                UNNotificationRequest(
                    identifier: notification.id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    public func remove(id: String) async {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }

    /// The notification the user tapped, or nil for any other response, such as dismissing it.
    public static func tap(action: String, userInfo: [AnyHashable: Any]) -> AmbientNotificationTap? {
        guard action == UNNotificationDefaultActionIdentifier, let id = userInfo[idKey] as? String,
            let cardID = (userInfo[cardIDKey] as? String).flatMap(UUID.init(uuidString:))
        else { return nil }
        return AmbientNotificationTap(notificationID: id, cardID: cardID)
    }

    /// What a notification carries, as the system hands it back with a tap.
    static func userInfo(for notification: AmbientNotification) -> [AnyHashable: Any] {
        [idKey: notification.id, cardIDKey: notification.cardID.uuidString]
    }
}
