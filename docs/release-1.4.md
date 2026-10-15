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

---

## 2. The first ambient card on the iPhone: "Next card in 0 seconds"

**Status:** planned. iOS only.

**Problem.** Turning ambient mode on, on the iPhone, says "Next card in 0 seconds", and it keeps saying so. Reported
from TestFlight with a screenshot on 2026-10-15.

**Cause (from the code).** The notifications are planned from the last card shown today
(`AmbientViewModel.planNotifications`, `AmbientSchedule.upcoming`). With none shown yet today there is no last card,
so the first is planned for **now**, and the status shows that time. Worse, it is added to iOS as a notification at
a time that has passed by the time iOS has it, which iOS may never deliver; the first card can then be missing. On
the Mac the first card comes one interval after ambient mode is turned on (`setRunning` sets `lastShown` to now).

**What changes**
- As on the Mac, the first card comes **one interval after ambient mode is turned on**. The time it was turned on is
  kept on the device; notifications are planned from the later of that and the last card shown today.
- Planning again when the app is opened does not push the first card back: it plans from the time ambient mode was
  turned on, not from the time the app was opened.
- The status never shows a time that has passed: it says when the next planned notification is due.

**Tests**
- Turned on with nothing shown today, the first card is one interval later, and the status says so.
- Planning again a few minutes later keeps the same first time.
- With cards shown today, the next is an interval after the last, as now.

**Done when:** turning ambient mode on, on the iPhone, says "Next card in 30 minutes" (with a 30-minute interval) and
a notification arrives then.

---

## 3. "What to study" leaves with the app's Back button, not ✕

**Status:** planned. iOS.

**Problem.** 1.3 item 4 gave "What to study" a ✕ to leave it. Everywhere else in the app the way back is the round
**Back** button with a chevron (‹), so the ✕ looks out of place. Reported from TestFlight with a screenshot (1.3).

**What changes**
- The ✕ becomes the same chevron as the Back button elsewhere (`chevron.left`, in the same place), read by VoiceOver
  as "Back". It does what it does now: leaves "What to study" without starting a session.
- Once a session has started there is still no Back button; End Session is the way out.

**Tests:** none; checked by hand on the iPhone, beside a deck page's Back button.

**Done when:** "What to study" has the same Back button as the rest of the app.
