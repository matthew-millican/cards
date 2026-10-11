public import Foundation
public import UserNotifications

/// Receives the taps on ambient notifications, and shows notifications while the app is open too. It must be the
/// system's delegate from launch: iOS may start the app just to hand it a tap, before the library has opened, so a
/// tap waits until `onOpen` is set.
///
/// It conforms on the main actor, so the system's callbacks, and their completion handlers, run on the main thread:
/// iOS updates the app's snapshot when a callback completes, and stops the app if that is not on the main thread.
@MainActor
public final class AmbientNotificationDelegate: NSObject, @MainActor UNUserNotificationCenterDelegate {
    /// Opens the tapped notification's card. Set once the library is open.
    public var onOpen: ((AmbientNotificationTap) async -> Void)? {
        didSet { openWaiting() }
    }

    private var waiting: AmbientNotificationTap?

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo
        guard let tap = SystemAmbientNotifier.tap(action: action, userInfo: userInfo) else { return }
        await open(tap)
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    private func open(_ tap: AmbientNotificationTap) async {
        if let onOpen {
            await onOpen(tap)
        } else {
            waiting = tap
        }
    }

    private func openWaiting() {
        guard let onOpen, let tap = waiting else { return }
        waiting = nil
        Task { await onOpen(tap) }
    }
}
