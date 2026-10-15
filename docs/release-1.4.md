# Cadence 1.4 — fixes and improvements

The release after 1.3. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. A tapped notification's card goes blank on the iPhone

**Status:** planned. iOS only.

**Problem.** Tapping an ambient notification opens its card, which shows for a moment and then goes blank: the sheet
stays up with nothing in it. Reported from TestFlight with a screenshot on 2026-10-15 (build 1.2 or 1.3). The crash
of 1.2 item 4 no longer happens.

**Cause (from the code).** Tapping a notification brings Cadence to the front. Whenever the app becomes active, it
plans the ambient notifications again (`CardsApp`: on `scenePhase` becoming `.active`, `ambient.setRunning(_:)`), and
`AmbientViewModel.setRunning` starts by clearing the card on screen (`phase = .idle`). That is right on the Mac, where
turning ambient mode off or on should hide its card, but on iOS the only card on screen is the one a notification
opened. The tap opens the card, the app becomes active a moment later, and the card is cleared, leaving the sheet
empty (`AmbientQuestionView` shows nothing for `.idle`).

**What changes**
- On the iPad and iPhone, planning notifications again leaves the opened card alone: `setRunning` clears the card on
  screen only on the Mac, where it is the ambient card itself.
- Turning ambient mode off on iOS while a card is open leaves it open to be answered; its answer is still recorded.
- The sheet closes itself if the card is ever cleared some other way, rather than staying up empty.

**Tests**
- With a card opened from a notification, planning again (as when the app becomes active) leaves it open, and
  answering it still records the review and removes the notification.
- On the Mac, turning ambient mode off still hides its card.
- Manual, on a real iPhone: tap a notification with Cadence closed, in the background and open; the card stays up
  until it is answered and Done is tapped.

**Done when:** a tapped notification's card stays on screen on the iPhone until it is answered and closed.
