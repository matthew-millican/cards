import Domain
import Foundation
import Testing

@testable import Features

/// Remembers what would have been sent as notifications.
actor FakeNotifier: AmbientNotifier {
    private let isAllowed: Bool
    private(set) var scheduled: [AmbientNotification] = []
    private(set) var results: [String] = []

    init(isAllowed: Bool = true) { self.isAllowed = isAllowed }

    func requestPermission() async -> Bool { isAllowed }
    func schedule(_ notifications: [AmbientNotification]) async { scheduled = notifications }
    func sendResult(title: String, body: String) async { results.append(title) }
}

@MainActor
@Suite("Ambient cards as notifications")
struct AmbientNotificationTests {
    private let harness = Harness()

    /// A deck with one multiple-choice card of four options, the first correct, and a written card.
    private func deckWithCards() async throws -> (Deck, Card) {
        let deck = harness.deck("Statistics")
        try await harness.store.save(deck)
        let options = ["4", "3", "5", "6"].map { ChoiceOption(text: "$\($0)$") }
        let card = Card(
            deckID: deck.id,
            content: .multipleChoice(prompt: "What is $2+2$?", options: options, correctOptionID: options[0].id),
            explanation: "Add them.", createdAt: harness.clock.now)
        try await harness.store.save(card)
        try await harness.store.save(harness.freeTextCard(deckID: deck.id))
        return (deck, card)
    }

    @Test("a card with four options is asked with its correct answer and two others, as plain text")
    func threeOptions() async throws {
        let (_, card) = try await deckWithCards()
        var random = SystemRandomNumberGenerator()
        let notification = try #require(
            AmbientNotification(card: card, deckTitle: "Statistics", at: harness.clock.now, using: &random))

        #expect(notification.options.count == 3)
        #expect(notification.options.contains { $0.id == notification.correctOptionID && $0.text == "4" })
        #expect(notification.prompt == "What is 2 + 2?")
        #expect(notification.explanation == "Add them.")
    }

    @Test("turned on, multiple-choice cards are planned ahead in turn; turned off, they are taken away")
    func plansAndClears() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)

        await ambient.planNotifications(isOn: true)
        let planned = await notifier.scheduled
        #expect(planned.count == AmbientViewModel.plannedAhead)
        #expect(planned.allSatisfy { $0.cardID == card.id }, "the written card is never asked")
        #expect(planned.map(\.time) == planned.map(\.time).sorted())
        #expect(ambient.nextCard?.time == planned.first?.time)

        await ambient.planNotifications(isOn: false)
        #expect(await notifier.scheduled.isEmpty)
        #expect(ambient.nextCard == nil)
    }

    @Test("without permission for notifications, nothing is planned and it says so")
    func noPermission() async throws {
        _ = try await deckWithCards()
        let notifier = FakeNotifier(isAllowed: false)
        let ambient = harness.ambient(notifier: notifier)

        await ambient.planNotifications(isOn: true)
        #expect(await notifier.scheduled.isEmpty)
        #expect(!ambient.notificationsAllowed)
    }

    @Test("notifications that have gone out today count towards the daily cap")
    func sentCountTowardsCap() async throws {
        _ = try await deckWithCards()
        var config = AmbientConfig()
        config.activeFromHour = 0
        config.activeUntilHour = 24
        config.dailyCap = 3
        harness.ambientSettings.config = config
        let now = harness.clock.now
        harness.ambientSettings.plannedTimes = [now.addingTimeInterval(-7200), now.addingTimeInterval(-3600)]
        let notifier = FakeNotifier()

        await harness.ambient(notifier: notifier).planNotifications(isOn: true)
        let today = await notifier.scheduled.filter { Calendar.current.isDate($0.time, inSameDayAs: now) }
        #expect(today.count == 1)
    }

    @Test("an answer from a notification is recorded as an ambient review, then the result is sent and cards replanned")
    func answers() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        await ambient.planNotifications(isOn: true)
        let notification = try #require(await notifier.scheduled.first)
        let wrong = try #require(notification.options.first { $0.id != notification.correctOptionID })

        await ambient.answerFromNotification(
            AmbientAnswer(notification: notification, chosen: notification.correctOptionID))
        await ambient.answerFromNotification(AmbientAnswer(notification: notification, chosen: wrong.id))
        await ambient.answerFromNotification(AmbientAnswer(notification: notification, chosen: nil))

        let events = try await harness.store.events(deckID: card.deckID)
        #expect(events.map(\.rating) == [.good, .again, .again])
        #expect(events.map(\.outcome) == [.correct, .incorrect, .dontKnow])
        #expect(events.allSatisfy { $0.mode == .ambient })
        #expect(await notifier.results == ["Correct", "The answer: 4", "The answer: 4"])
        #expect(try await harness.store.memoryStates()[card.id] != nil)
    }

    @Test("a notification survives the trip through the system, and its buttons give the answer chosen")
    func roundTrip() async throws {
        let (_, card) = try await deckWithCards()
        var random = SystemRandomNumberGenerator()
        let sent = try #require(AmbientNotification(card: card, deckTitle: "Statistics", at: .now, using: &random))
        let userInfo = SystemAmbientNotifier.userInfo(for: sent)
        let option = try #require(sent.options.last)

        let answer = SystemAmbientNotifier.answer(action: "option:\(option.id.uuidString)", userInfo: userInfo)
        #expect(answer?.notification.cardID == sent.cardID)
        #expect(answer?.notification.options == sent.options)
        #expect(answer?.chosen == option.id)
        #expect(SystemAmbientNotifier.answer(action: "dontKnow", userInfo: userInfo)?.outcome == .dontKnow)
        #expect(
            SystemAmbientNotifier.answer(action: "com.apple.UNNotificationDefaultActionIdentifier", userInfo: userInfo)
                == nil)
    }

    @Test("with ambient mode off, changing its settings plans nothing")
    func settingsWhileOff() async throws {
        _ = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        ambient.setRunning(false)
        ambient.config.intervalMinutes = 45
        ambient.pause(hours: 1)
        ambient.resume()
        try await Task.sleep(for: .milliseconds(200))
        #expect(await notifier.scheduled.isEmpty)
    }

    @Test("an answer given after ambient mode was turned off is recorded, but plans nothing")
    func answerWhileOff() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        await ambient.planNotifications(isOn: true)
        let notification = try #require(await notifier.scheduled.first)
        ambient.setRunning(false)
        try await Task.sleep(for: .milliseconds(200))

        await ambient.answerFromNotification(AmbientAnswer(notification: notification, chosen: nil))
        #expect(try await harness.store.events(deckID: card.deckID).count == 1)
        #expect(await notifier.scheduled.isEmpty)
    }

    @Test("an answer to a card deleted since is let go, without an error")
    func answerForDeletedCard() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        await ambient.planNotifications(isOn: true)
        let notification = try #require(await notifier.scheduled.first)
        try await harness.store.delete(id: card.id)

        await ambient.answerFromNotification(AmbientAnswer(notification: notification, chosen: nil))
        #expect(ambient.errorMessage == nil)
        #expect(await notifier.results.isEmpty)
    }

    @Test("without permission for notifications, the ambient status says how to turn them on")
    func statusWithoutPermission() async throws {
        _ = try await deckWithCards()
        let ambient = harness.ambient(notifier: FakeNotifier(isAllowed: false))
        let modes = harness.modes(ambient: ambient)
        modes.setAmbient(true)
        await ambient.planNotifications(isOn: true)
        #expect(
            modes.ambientStatus(now: harness.clock.now)
                == "Notifications are off for Cadence. Turn them on in Settings.")
    }

    @Test("Markdown markers are left out of a notification's text")
    func plainMarkdown() {
        #expect(RichTextParser.plainText("The **mean** of *two* numbers, $2+2$") == "The mean of two numbers, 2 + 2")
    }
}
