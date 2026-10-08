import Domain
import Foundation
import Scheduling

/// Ambient mode on the iPad and iPhone: cards planned ahead as notifications, answered from their buttons.
extension AmbientViewModel {
    /// How many notifications are planned ahead: iOS keeps at most 64 waiting, and a few stay free for results.
    static let plannedAhead = 60

    /// Plans the next cards as notifications, by the same rules as on the Mac, replacing those still to come; or,
    /// turned off, removes them. Notifications that have gone out today count towards the daily cap.
    func planNotifications(isOn: Bool) async {
        guard let notifier else { return }
        guard isOn else {
            await notifier.schedule([])
            settings.plannedTimes = []
            nextCard = nil
            return
        }
        notificationsAllowed = await notifier.requestPermission()
        guard notificationsAllowed else {
            nextCard = nil
            return
        }
        let now = clock.now
        let passedToday = settings.plannedTimes.filter { $0 <= now && Calendar.current.isDate($0, inSameDayAs: now) }
        let times = AmbientSchedule.upcoming(
            Self.plannedAhead, now: now, lastShown: passedToday.max(), shownToday: passedToday.count, config: config)
        await attempt {
            let candidates = try await ambientCards()
            let deckTitles = Dictionary(candidates.map { ($0.card.deckID, $0.deckTitle) }) { first, _ in first }
            let ranked = StudyQueue.build(
                cards: candidates.map(\.card), states: states, at: now, limit: Self.plannedAhead,
                newCardLimit: Self.plannedAhead, fsrs: fsrs)
            // With fewer cards than times, the cards take turns.
            var random = SystemRandomNumberGenerator()
            let notifications: [AmbientNotification] =
                ranked.isEmpty
                ? []
                : times.enumerated().compactMap { index, time in
                    let card = ranked[index % ranked.count]
                    return AmbientNotification(
                        card: card, deckTitle: deckTitles[card.deckID] ?? "", at: time, using: &random)
                }
            settings.plannedTimes = passedToday + notifications.map(\.time)
            await notifier.schedule(notifications)
            nextCard = AmbientSchedule.nextCard(
                now: now, lastShown: passedToday.max(), shownToday: passedToday.count, config: config)
        }
    }

    /// Records an answer given from a notification, says how it went, and, while ambient mode is on, plans the cards
    /// again. A notification cannot tell how long the answer took, so a right answer counts as Good, and any other as
    /// Again. An answer to a card deleted since is let go.
    public func answerFromNotification(_ answer: AmbientAnswer) async {
        guard let notifier else { return }
        let notification = answer.notification
        guard (try? await cards.card(id: notification.cardID)) != nil else { return }
        let now = clock.now
        let rating: Rating = answer.outcome == .correct ? .good : .again
        let saved = await mutate {
            let examDate = try await decks.deck(id: notification.deckID)?.examDate
            let state = fsrs.review(
                try await reviews.memoryStates()[notification.cardID], rating: rating, at: now, examDate: examDate)
            let event = ReviewEvent(
                cardID: notification.cardID, deckID: notification.deckID, reviewedAt: now, mode: .ambient,
                outcome: answer.outcome, rating: rating, responseTime: now.timeIntervalSince(notification.time),
                selectedOptionID: answer.chosen)
            try await reviews.record(event, state: state)
        }
        guard saved else { return }
        await notifier.sendResult(title: Self.resultTitle(for: answer), body: notification.explanation ?? "")
        if isRunning { await planNotifications(isOn: true) }
    }

    /// "Correct", or the right answer.
    static func resultTitle(for answer: AmbientAnswer) -> String {
        let notification = answer.notification
        guard answer.outcome != .correct else { return "Correct" }
        let correct = notification.options.first { $0.id == notification.correctOptionID }?.text ?? ""
        return "The answer: \(correct)"
    }
}
