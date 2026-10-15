# Cadence 1.3 — fixes and improvements

The release after 1.2. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Choose which cards ambient mode asks

**Status:** built (2026-10-15). Before releasing: add `CD_showsInAmbient` (INT64, queryable, sortable) to `CD_CardRecord` in the CloudKit Console, in Development and then deployed to Production.

**Problem.** Some multiple-choice cards need working through. Asked in passing, in ambient mode, there is no time to,
so the answer comes from remembering which option was right last time rather than from the material. Such cards
belong in study sessions only. Reported from using 1.2.

**Decisions (2026-10-15)**
- Each multiple-choice card has a **Show in ambient mode** setting, on by default, that **syncs with the card**: turned
  off on the Mac, the iPhone's notifications stop asking it too, and it survives export and backups.
- **Later no longer skips a card by itself** (1.2 item 3). It only sends the card to the back. After three Laters
  the card **suggests** turning it off instead, so the user decides and no card disappears unexplained.

**What changes**
- **On the ambient card:** a **Don't Show in Ambient Mode** button beside Later, on the Mac's card and on the card a
  tapped notification opens on the iPad and iPhone. It turns the setting off, hides the card, and is not a review.
- **After three Laters:** the card shows a line, "You've put this off a few times. Leave it to study sessions?", with
  the same button. Answering the card, in any mode, resets the count (kept on the device, as now).
- **In the card editor:** a **Show in ambient mode** switch for multiple-choice cards, so a card can be turned back on
  (and off by hand). Written cards are never asked in ambient mode, so they do not show it.
- **In the deck's card list:** a small mark on cards left out of ambient mode, so they can be found.
- **Ambient mode** (the Mac's cards and the planned notifications) leaves out cards with the setting off. If every
  card in scope is off, it shows nothing, as when there are no cards.
- **The 1.2 auto-skip goes:** `AmbientSettings.isSkipped` and the filtering on it are removed; the put-off count stays,
  for the suggestion.

**The data**
- `Card` gains `showsInAmbient: Bool`, true by default.
- **A new database version (V7)** adds the field to the card record with a default of true, so existing cards keep
  being asked. Migrating from V6 is lightweight; the V6 schema is frozen as V4 and V5 are.
- **iCloud:** the new field (`CD_showsInAmbient`) is added to `docs/cloudkit-schema.ckdb`, and to the Development and
  Production schemas in the CloudKit Console **before** the build is released (the 1.0 sync failure came from missing
  fields). The schema test covers it.
- **Backups and export:** the field is written, and read when present; files without it (older versions) mean true.
  The backup format version stays 1, since older versions ignore a field they do not know.
- **Older versions on another device:** a device still on 1.2 ignores the setting, and keeps asking such cards, until
  it is updated. Noted in the release notes.

**Possible later:** the card generator marking involved multi-step questions as not for ambient mode when it writes
them. Not in 1.3.

**Tests**
- A card with the setting off is never shown on the Mac, nor planned as a notification; turning it back on brings it
  back.
- Don't Show in Ambient Mode turns the setting off, saves the card, hides it, and records no review.
- Three Laters show the suggestion; answering the card clears the count; Later alone never hides a card for good.
- The editor's switch appears for multiple-choice cards only and saves the setting.
- Migration from V6 keeps every card, with the setting on; a backup without the field restores with it on, and a
  backup with it off restores it off.
- The CloudKit schema test includes the new field.

**Done when:** a card turned off from the ambient card, on any device, is no longer asked in ambient mode on the
Mac, iPad or iPhone, can be turned back on in the card editor, and three Laters suggest turning a card off rather than
hiding it.

---

## 2. Delete everything in Recently Deleted at once

**Status:** built (2026-10-15).

**Problem.** Recently Deleted empties itself after 30 days, but emptying it sooner means **Delete Now** on each deck
in turn, with a confirmation for every one. Reported from using 1.2.

**What changes**
- A **Delete All** button in Recently Deleted (beside Done, in the sheet's actions), shown only when the list is not
  empty.
- It asks once, naming how many: "Permanently delete 4 decks and their cards? This cannot be undone." (one deck reads
  "1 deck"), with **Delete All** as the destructive choice and Cancel.
- It deletes every deck in the list with its cards, sources and review history, the same as Delete Now does for one
  (`DeckRepository.purge`), then shows the list empty.
- If one deck cannot be deleted, the rest still are, the list reloads to show what is left, and the error says so.
- With sync on, the deletions reach the other devices as Delete Now's do.

**Not changing:** Restore and Delete Now on each deck; the 30 days before a deck is deleted by itself.

**Tests**
- Delete All removes every deck in the list, with its cards and history, and leaves decks not in the list alone.
- A failure part-way still deletes the others, reports the error, and the list shows what is left.
- The button is hidden when the list is empty.

**Done when:** Recently Deleted can be emptied with one button and one confirmation.

---

## 3. Autocorrect when typing a written answer

**Status:** built (2026-10-15). To check by hand with Auto-Correction on and off.

**Problem.** Typing an answer to a written card has autocorrect turned off, whatever the user has chosen for their
device, so typing slips stay in the answer. Reported from using 1.2.

**Cause.** Every card-text field turns autocorrect off (`MathTextEditor`), because it would "fix" LaTeX such as
`\frac` while a card is written. The answer field uses the same editor, so it is off there too, although answers are
mostly plain prose.

**What changes**
- The answer field ("Your answer") leaves autocorrect to the system, so it follows the user's own setting: on the
  iPhone and iPad, Settings → General → Keyboard → Auto-Correction; on the Mac, the system's Keyboard setting to
  correct spelling automatically (and Edit → Spelling and Grammar while typing). On when it is on, off when it is off.
- The same for the spelling suggestions the keyboard offers.
- **The card editor's fields keep autocorrect off,** as now: questions, options, explanations and reference answers
  are where LaTeX is written.
- An answer with LaTeX in it can be corrected wrongly; the user can undo a correction as anywhere else, or turn
  autocorrect off on their device. The grader judges meaning, so a stray correction rarely matters.

**Tests:** none; the system decides. Checked by hand on the iPhone with Auto-Correction on and off, and on the Mac.

**Done when:** a typing slip in a written answer is corrected on a device with autocorrect on, and left alone on one
with it off.

---

## 4. A way back from "What to study" on the iPhone

**Status:** built (2026-10-15). Checked in the iPhone simulator. iOS shows Cancel as ✕ in the bar's round button, which cut the word off.

**Problem.** On the iPhone, **Choose What to Study…** opens the "What to study" screen with no way back: no back
button, no Cancel. The only way out is to start a session. Reported from TestFlight with a screenshot (1.2).

**Cause.** `StudyView` hides the back button on iOS (`navigationBarBackButtonHidden`) so that a session under way is
not left running out of sight; it is ended with End Session. The same view shows "What to study" before the session
starts, so the button is hidden there too, where there is nothing to lose.

**What changes**
- "What to study" has a **Cancel** button in the navigation bar (the cancel position), which closes it and goes back
  to where it was opened from (Today, or the deck), as Done does at the end of a session.
- The back button stays hidden: going back would leave the app in study mode with nothing on screen. Cancel is the
  way out before a session starts, End Session once it has.
- On the iPad the same Cancel shows; on the Mac nothing changes.

**Tests:** none for the view itself; checked by hand on the iPhone: open Choose What to Study… from Today and
Cancel, then start a session and see that it still has no back button.

**Done when:** "What to study" can be left without starting a session on the iPhone, and a session under way still
ends only with End Session.

---

## 5. Settings follows the text size on the iPhone and iPad

**Status:** built (2026-10-15). Cause found in the simulator: every sheet on iOS took the device's own text size, not the app's (Cadence's own spacing still grew, the text did not). Fixed for all sheets in `themedSheet`; Settings and New Deck checked at 130–150%, live as the slider moves.

**Problem.** On the iPhone, moving the **Text size** slider in Settings resizes text throughout the app, but not in
Settings itself: at 115% its text stays at the standard size, the sample sentence included. Reported from TestFlight
with a screenshot (1.2).

**Cause (to confirm first).** The text size reaches the app's screens as the iOS text size (`dynamicTypeSize`) and a
scale for Cadence's own fonts (`textScale`), both set once around the app (`styled(by:)`). Settings on iOS is a sheet
holding a `TabView`, with each tab a `Form`. Either the sheet or the tabs do not pass the size on, or they pass it on
only when Settings is next opened. First step: in the simulator, move the slider, then close and reopen Settings, to
see which; and check the app's other sheets (New Card, New Deck) do follow it.

**What changes**
- Settings applies the text size inside the sheet, around the tabs, as the app's main screen does, so every tab
  resizes as the slider moves. If the other sheets turn out the same, the fix goes where all sheets are styled
  (`themedSheet`) rather than in Settings alone.
- The slider's sample sentence shows the size chosen, as it does on the Mac.

**Tests:** none; layout. Checked by hand on the iPhone and iPad: move the slider and see Settings' text, and the
other sheets', change with it, at the smallest and largest sizes.

**Done when:** Settings on the iPhone and iPad resizes with the slider, as the rest of the app does.
