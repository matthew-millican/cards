import Domain
import Foundation
import Scheduling

/// Ambient mode on the iPad and iPhone: cards planned ahead as notifications, each opening its card when tapped.
extension AmbientViewModel {
    /// How many notifications are planned ahead: iOS keeps at most 64 waiting.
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
            let notifications: [AmbientNotification] =
                ranked.isEmpty
                ? []
                : times.enumerated().compactMap { index, time in
                    let card = ranked[index % ranked.count]
                    return AmbientNotification(card: card, deckTitle: deckTitles[card.deckID] ?? "", at: time)
                }
            settings.plannedTimes = passedToday + notifications.map(\.time)
            await notifier.schedule(notifications)
            nextCard = AmbientSchedule.nextCard(
                now: now, lastShown: passedToday.max(), shownToday: passedToday.count, config: config)
        }
    }

    /// Opens the question of a notification the user tapped, as in a study session, to be answered with `choose` or
    /// `dontKnow`. A card deleted since, or one that no longer has options, is let go, with a note.
    public func open(_ tap: AmbientNotificationTap) async {
        guard phase == .idle else { return }
        await attempt {
            guard let card = try await cards.card(id: tap.cardID), card.content.kind == .multipleChoice,
                let deck = try await decks.deck(id: card.deckID), !deck.isDeleted
            else {
                cardIsGone = true
                return
            }
            states = try await reviews.memoryStates()
            examDates[deck.id] = deck.examDate
            errorMessage = nil
            openedNotificationID = tap.notificationID
            shownAt = clock.now
            phase = .asking(Question(card: card))
        }
    }

    /// Takes the answered card's notification off the screen, and, while ambient mode is on, plans the cards again,
    /// since this one is no longer due.
    func finishNotification() async {
        guard let notifier, let id = openedNotificationID else { return }
        openedNotificationID = nil
        await notifier.remove(id: id)
        if isRunning { await planNotifications(isOn: true) }
    }
}
