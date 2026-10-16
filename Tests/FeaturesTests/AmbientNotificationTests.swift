import Domain
import Foundation
import Testing
import UserNotifications

@testable import Features

/// Remembers what would have been sent as notifications.
actor FakeNotifier: AmbientNotifier {
    private let isAllowed: Bool
    private(set) var scheduled: [AmbientNotification] = []
    private(set) var removed: [String] = []

    init(isAllowed: Bool = true) { self.isAllowed = isAllowed }

    func requestPermission() async -> Bool { isAllowed }
    func schedule(_ notifications: [AmbientNotification]) async { scheduled = notifications }
    func remove(id: String) async { removed.append(id) }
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

    @Test("a notification shows the question as plain text, and only multiple-choice cards have one")
    func plainQuestion() async throws {
        let (deck, card) = try await deckWithCards()
        let notification = try #require(
            AmbientNotification(card: card, deckTitle: "Statistics", at: harness.clock.now))
        #expect(notification.prompt == "What is 2 + 2?")
        #expect(notification.deckTitle == "Statistics")
        #expect(AmbientNotification(card: harness.freeTextCard(deckID: deck.id), deckTitle: "", at: .now) == nil)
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

    /// Ambient settings that allow a card at any hour, so the interval alone decides.
    private func allDay() {
        var config = AmbientConfig()
        config.activeFromHour = 0
        config.activeUntilHour = 24
        harness.ambientSettings.config = config
    }

    @Test("turned on with nothing shown today, the first card comes one interval later, and planning again keeps it")
    func firstCardAfterOneInterval() async throws {
        _ = try await deckWithCards()
        allDay()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let interval = TimeInterval(harness.ambientSettings.config.intervalMinutes * 60)
        let turnedOn = harness.clock.now

        await ambient.planNotifications(isOn: true)
        #expect(await notifier.scheduled.first?.time == turnedOn.addingTimeInterval(interval))
        #expect(ambient.nextCard?.time == turnedOn.addingTimeInterval(interval))

        harness.clock.advance(seconds: 300)
        await ambient.planNotifications(isOn: true)
        #expect(await notifier.scheduled.first?.time == turnedOn.addingTimeInterval(interval), "opening the app")

        await ambient.planNotifications(isOn: false)
        #expect(harness.ambientSettings.turnedOnAt == nil)
    }

    @Test("no notification is planned for a time already past, which iOS may never deliver")
    func neverInThePast() async throws {
        _ = try await deckWithCards()
        allDay()
        let now = harness.clock.now
        harness.ambientSettings.turnedOnAt = now.addingTimeInterval(-86_400)
        let notifier = FakeNotifier()

        await harness.ambient(notifier: notifier).planNotifications(isOn: true)
        let first = try #require(await notifier.scheduled.first?.time)
        #expect(first >= now.addingTimeInterval(AmbientViewModel.leadTime))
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

    /// Plans the notifications and returns the first, as the user taps it.
    private func tappedNotification(_ ambient: AmbientViewModel, _ notifier: FakeNotifier) async throws
        -> AmbientNotificationTap
    {
        await ambient.planNotifications(isOn: true)
        let notification = try #require(await notifier.scheduled.first)
        let userInfo = SystemAmbientNotifier.userInfo(for: notification)
        return try #require(
            SystemAmbientNotifier.tap(action: UNNotificationDefaultActionIdentifier, userInfo: userInfo))
    }

    @Test("tapping a notification gives its card, and any other response gives nothing")
    func tap() async throws {
        let (_, card) = try await deckWithCards()
        let notification = try #require(
            AmbientNotification(card: card, deckTitle: "Statistics", at: harness.clock.now))
        let userInfo = SystemAmbientNotifier.userInfo(for: notification)

        let tap = SystemAmbientNotifier.tap(action: UNNotificationDefaultActionIdentifier, userInfo: userInfo)
        #expect(tap == AmbientNotificationTap(notificationID: notification.id, cardID: card.id))
        #expect(SystemAmbientNotifier.tap(action: UNNotificationDismissActionIdentifier, userInfo: userInfo) == nil)
        #expect(SystemAmbientNotifier.tap(action: UNNotificationDefaultActionIdentifier, userInfo: [:]) == nil)
    }

    @Test("a tapped notification opens its card with every option, and an answer is recorded as an ambient review")
    func opensAndAnswers() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let tap = try await tappedNotification(ambient, notifier)

        await ambient.open(tap)
        guard case .asking(let question) = ambient.phase else {
            Issue.record("not asking: \(ambient.phase)")
            return
        }
        #expect(question.card.id == card.id)
        #expect(question.options.count == 4, "every option, not three")

        harness.clock.advance(seconds: 2)
        let correct = try #require(question.options.first { $0.id == question.correctOptionID })
        await ambient.choose(correct)

        let events = try await harness.store.events(deckID: card.deckID)
        #expect(events.map(\.mode) == [.ambient])
        #expect(events.map(\.outcome) == [.correct])
        #expect(events.first?.responseTime == 2)
        #expect(try await harness.store.memoryStates()[card.id] != nil)
        #expect(await notifier.removed == [tap.notificationID], "its notification is taken off the screen")
        guard case .revealed = ambient.phase else {
            Issue.record("not revealed: \(ambient.phase)")
            return
        }
    }

    @Test("a notification's answer is rated by how long it took, never easy, and a wrong one is again")
    func rating() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let tap = try await tappedNotification(ambient, notifier)

        func answer(afterSeconds seconds: Double, correct: Bool) async throws {
            await ambient.open(tap)
            guard case .asking(let question) = ambient.phase else {
                Issue.record("not asking")
                return
            }
            harness.clock.advance(seconds: seconds)
            let option = question.options.first { ($0.id == question.correctOptionID) == correct }
            await ambient.choose(try #require(option))
            ambient.dismiss()
        }
        try await answer(afterSeconds: 1, correct: true)
        try await answer(afterSeconds: 30, correct: true)
        try await answer(afterSeconds: 1, correct: false)

        let events = try await harness.store.events(deckID: card.deckID)
        #expect(events.map(\.rating) == [.good, .hard, .again])
    }

    @Test("the app becoming active, which plans the notifications again, leaves a tapped card open")
    func cardSurvivesReplanning() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let tap = try await tappedNotification(ambient, notifier)

        await ambient.open(tap)
        ambient.setRunning(true)
        guard case .asking = ambient.phase else {
            Issue.record("the card was cleared: \(ambient.phase)")
            return
        }
        await ambient.dontKnow()
        #expect(try await harness.store.events(deckID: card.deckID).count == 1)
        #expect(await notifier.removed == [tap.notificationID])
    }

    @Test("tapping again while a card is open is not a second review")
    func secondTap() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let tap = try await tappedNotification(ambient, notifier)

        await ambient.open(tap)
        await ambient.dontKnow()
        await ambient.open(tap)
        guard case .revealed = ambient.phase else {
            Issue.record("the answer was replaced: \(ambient.phase)")
            return
        }
        #expect(try await harness.store.events(deckID: card.deckID).count == 1)
    }

    @Test("closing the card without answering records nothing and leaves its notification")
    func closedUnanswered() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let tap = try await tappedNotification(ambient, notifier)

        await ambient.open(tap)
        ambient.dismiss()
        #expect(ambient.phase == .idle)
        #expect(try await harness.store.events(deckID: card.deckID).isEmpty)
        #expect(await notifier.removed.isEmpty)
    }

    @Test("a card deleted since is let go, with a note and no error")
    func deletedCard() async throws {
        let (_, card) = try await deckWithCards()
        let notifier = FakeNotifier()
        let ambient = harness.ambient(notifier: notifier)
        let tap = try await tappedNotification(ambient, notifier)
        try await harness.store.delete(id: card.id)

        await ambient.open(tap)
        #expect(ambient.phase == .idle)
        #expect(ambient.cardIsGone)
        #expect(ambient.errorMessage == nil)
        ambient.acknowledgeGoneCard()
        #expect(!ambient.cardIsGone)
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
