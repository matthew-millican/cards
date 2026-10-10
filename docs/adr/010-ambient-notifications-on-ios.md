# ADR-010: Ambient cards as notifications on the iPad and iPhone

**Status:** superseded by [ADR-011](011-ambient-notifications-open-the-card.md) · was accepted 2026-10-08 (Stage 9). The planning below still stands; answering from the notification does not.

**Context:** On the Mac, ambient mode puts a small card on screen every so often. iOS lets no app put anything on screen by itself, and an app in the background cannot keep a timer running, so on the iPad and iPhone ambient cards must be notifications scheduled ahead of time. iOS keeps at most 64 waiting, and a notification has room for four buttons.

**Decisions**
- **Planned ahead:** the next 60 cards are planned by the same rules as on the Mac (interval, active hours, daily cap, pause; `AmbientSchedule.upcoming`) and scheduled as notifications, leaving room for results. They are planned again when ambient mode is turned on, whenever the app is opened, and after every answer. The cards are chosen when they are planned, so a card can be asked a little out of date; with fewer cards than times, they take turns. Notifications that have gone out today count towards the daily cap.
- **Three options and "I don't know":** a card with more than three options is asked with its correct answer and two others chosen at random, in a random order (decided by the owner over asking it in the app or leaving it out). That is a little easier than the card itself, which ambient answers allow for: they are already lighter evidence.
- **Answered from the notification:** each notification has a category of its own, since a category's buttons are fixed and each card's options differ, and it carries everything needed to record its answer, so it can be answered after the app was closed. iOS may start the app in the background just to hand it an answer; the answer waits until the library is open.
- **Rated Good or Again:** a notification cannot tell how long the answer took, so a right answer is *Good* and any other *Again* (on the Mac, a slow right answer is *Hard*). Ambient answers are never *Easy*, as before.
- **The result as a notification:** "Correct", or "The answer: …", with the card's explanation, straight after answering.
- **Plain text:** notifications cannot draw maths, so plain arithmetic shows as ordinary text and other formulas as their LaTeX source. Drawing formulas as images in notifications (ADR-004) is left for later.
- **Permission** is asked the first time ambient mode is turned on. Without it nothing is planned, and the ambient status says how to turn notifications on.
- **Planned again only while on:** after an answer, and after a change of setting, only while ambient mode is on; an answer given after it was turned off is still recorded. Notifications already on screen keep their buttons when the rest are replanned, and an answer to a card deleted since is let go.

**Not done:** an in-app list of recent ambient answers; opening the app on a card when its notification is tapped.
