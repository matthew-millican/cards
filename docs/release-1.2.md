# Cadence 1.2 — fixes and improvements

The release after 1.1. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Remove "I actually knew this"

**Status:** built (2026-10-11).

**Problem.** After a written answer is graded by AI, a grade below Good offers **I actually knew this**, which records
the card as Good whatever the grade said. The owner does not want it (decided 2026-10-10).

**What changes**
- The button is removed from the graded-answer screen (`WrittenAnswerViews.swift`). A low grade is accepted with
  **Continue** only.
- **"I got this wrong" stays,** on a grade of Good or better, so a generous grade can still be corrected downwards.
- `StudySessionViewModel.override(knewIt:)` only ever marks an answer wrong, so it becomes `markWrong()`, recording
  *Again* with the review marked as overridden, as now.
- Reviews already saved with an "I knew it" override are kept as they are; the `overridden` flag stays in the data,
  since "I got this wrong" still uses it.
- The guideline (§ on grading) and ADR-006 say the user can only mark a graded answer wrong, not raise it.

**Not changing:** self-grading when AI grading fails (I got it / Partly / I got it wrong).

**Tests**
- A low grade offers Continue only; a grade of Good or better offers Continue and "I got this wrong".
- "I got this wrong" saves *Again*, marked as overridden.

**Done when:** a written answer graded below Good shows no "I actually knew this", and "I got this wrong" still works
on a good grade.

---

## 2. The buttons beside Continue line up with it on the Mac

**Status:** built (2026-10-11). Not yet checked by eye on the Mac.

**Problem.** On the Mac, after a written answer is graded, **I got this wrong** (and, until item 1, **I actually knew
this**) sits beside **Continue** but not level with it. Reported from using 1.1.

**Likely cause.** `ContinueButton` (`QuestionView.swift`) has padding above it, to keep it apart from the explanation
over it. In the graded-answer screen it shares a row (`FittingStack`) with the other button, so the padding pushes
Continue down and the other button sits higher.

**What changes**
- The space above belongs to the row, not to Continue: Continue loses its own top padding, and the screens that need
  the gap (the multiple-choice result and the graded answer) put it above the row instead.
- Check every screen that uses Continue looks as before apart from this.

**Tests:** none; layout. Checked by eye on the Mac and the iPhone, at the standard and largest text sizes.

**Done when:** on the Mac, Continue and the button beside it sit on one line, with the same gap above the row as
there is now above Continue.

---

## 3. Ambient mode stops asking a card you keep putting off

**Status:** built (2026-10-11). Mac only. The skipping is replaced in 1.3 (item 1): Later only sends a card to the back, and three Laters suggest leaving it out of ambient mode.

**Problem.** A card that takes too long to answer in passing, better suited to a study session, kept coming back in
ambient mode, and was put off with **Later** each time. That is by design today: Later lets the card come back at
the next ambient card (`AmbientViewModel.later()`), and since ambient mode always shows the most worthwhile card, the
same one is chosen again until it is answered. Reported from using 1.1.

**Decision (2026-10-10).** Later sends the card to the back, and a card put off three times is left to study
sessions. No per-card setting (which would need a new synced field and an iCloud schema change).

**What changes**
- **Later sends the card to the back:** it counts as shown, so every other card in scope has a turn before it can
  come back, as with a card that was answered.
- **Put off three times, it is skipped:** ambient mode no longer asks it. The three need not be in a row.
- **It comes back after a study session:** answering the card in a session clears its count, so ambient mode can ask
  it again. A card is not dropped from ambient mode for good.
- The counts are kept on this device with the other ambient settings, not synced, and never in the card.
- If every card in scope has been skipped, ambient mode shows nothing, as when there are no cards, rather than
  bringing a skipped card back.

**Not doing:** an "Include in ambient mode" switch per card; changing which card is most worthwhile.

**Tests**
- After Later, every other card is shown before the same card again.
- A card put off three times is not shown again; one put off twice still is.
- Answering it in a session clears the count, and ambient mode can show it again.
- With only skipped cards in scope, no card is shown.

**Done when:** a card put off with Later three times stops appearing in ambient mode on the Mac, and comes back after
it has been answered in a study session.

---

## 4. Tapping an ambient notification crashes Cadence on the iPhone

**Status:** built (2026-10-11). iOS only. To confirm on a real iPhone: the simulator never showed the crash.

**Problem.** Tapping an ambient notification on the iPhone still crashes Cadence in 1.1 (build 3), with the new
design of 1.1 item 4. Reported from TestFlight on 2026-10-10 with a crash log: an iPhone 16 Pro on iOS 26.6.2,
the app launched by the tap and stopped 0.16 seconds later. The crash in 1.0 when a notification was tapped was very
likely the same.

**Cause (from the crash log).** The crash is in UIKit, not in Cadence's own code: an assertion that UIKit work runs
on the main thread fails. Thread 2, a background thread of Swift's task pool, runs the Objective-C wrapper of
`AmbientNotificationDelegate.userNotificationCenter(_:didReceive:)` as it hands back to iOS (the completion handler
of the system's callback). iOS then updates the app's snapshot and state restoration
(`_updateSnapshotAndStateRestorationWithAction`), which must happen on the main thread. It runs on the background
thread because the delegate's methods are `nonisolated async`, so their completion runs wherever the task ended.

**What changes**
- The delegate conforms to `UNUserNotificationCenterDelegate` on the main actor (`@MainActor
  UNUserNotificationCenterDelegate`, an isolated conformance), and its methods are no longer `nonisolated`. The
  system's callbacks, and their completion, then run on the main thread. This was checked to compile for iOS;
  making the methods main-actor isolated without it does not compile, as the notification types are not `Sendable`.
- The same applies to `willPresent`, which shows notifications while the app is open.
- The tap is handed on as now: it waits until the library is open, then opens the card.

**Tests**
- No unit test can show the thread the system calls back on. Manual, on a real iPhone (the simulator did not show
  the crash): tap a notification with Cadence closed, in the background and open; and a second time on the same
  notification.

**Done when:** tapping an ambient notification on the iPhone opens its card, from a closed app too, with no crash in
TestFlight's crash reports for the build with the fix.

**Decided (2026-10-11):** it goes out with the rest of 1.2, not on its own as 1.1.1.
