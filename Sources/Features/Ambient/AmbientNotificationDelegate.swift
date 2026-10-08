public import Foundation
public import UserNotifications

/// Receives the answers given from ambient notifications, and shows notifications while the app is open too. It
/// must be the system's delegate from launch: iOS may start the app in the background just to hand it an answer,
/// before the library has opened, so answers wait until `onAnswer` is set.
@MainActor
public final class AmbientNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    /// Records an answer. Set once the library is open.
    public var onAnswer: ((AmbientAnswer) async -> Void)? {
        didSet { answerWaiting() }
    }

    private var waiting: [(AmbientAnswer, CheckedContinuation<Void, Never>)] = []

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let userInfo = response.notification.request.content.userInfo
        guard let answer = SystemAmbientNotifier.answer(action: action, userInfo: userInfo) else { return }
        await record(answer)
    }

    public nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    private func record(_ answer: AmbientAnswer) async {
        if let onAnswer {
            await onAnswer(answer)
        } else {
            await withCheckedContinuation { waiting.append((answer, $0)) }
        }
    }

    private func answerWaiting() {
        guard let onAnswer else { return }
        let answers = waiting
        waiting = []
        Task {
            for (answer, continuation) in answers {
                await onAnswer(answer)
                continuation.resume()
            }
        }
    }
}
