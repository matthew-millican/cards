# Cadence 1.1 — fixes and improvements

The first release after 1.0 (the first TestFlight build). A set of small, independent changes, each built, tested and
reviewed on its own, in the order listed. The same rules apply as in `implementation-guideline.md`: plain code, behind
protocols where it touches the outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

**Decisions (2026-10-10).** 1.1 ships as one release, built in this order, one commit per item: 3, 7, 2, 5, 6, 4, 1.
The crash and the smallest changes come first, and the largest piece, 4, is built once the rest is safe.

---

## 1. Know whether the API key still works

**Status:** built (2026-10-10). To check by hand: revoke the key in the Anthropic Console, open Settings → AI (it should say the key is no longer accepted), then try Make Cards (it should say so at once).

**Problem.** A key is checked with Anthropic only when it is saved. If it later stops working (revoked or deleted in
the Anthropic Console, or its workspace disabled), the app finds out only when an AI feature next uses it: grading a
written answer, rewriting a card or making cards from a PDF fails with *"Your API key was not accepted. Check it in
Settings."* Settings → AI meanwhile still says *"A key is saved on this device"*, as if all were well.

**What changes**
- **Settings → AI checks the key when it opens**, with the same check used when saving it (Anthropic's model list,
  which costs nothing and generates nothing). It checks at most once per opening, and not while a key is being
  typed.
- **A rejection is remembered when it happens.** Any request answered with "not accepted" (HTTP 401 or 403) records
  that the saved key was rejected, and when. While it is remembered, the key is not sent again; Settings finding it
  works, or saving a new key, clears it. It is kept on the device with the other AI settings, never in the key's
  Keychain item and never synced.
- **Settings shows one of these** in place of today's single line:

  | State | Shown |
  |---|---|
  | No key | "No key saved" (as now) |
  | Checking | "Checking the key…" |
  | Works | "Key works" (with a tick) |
  | Rejected | "This key is no longer accepted. Paste a new one, or check it in the Anthropic Console." (as a warning) |
  | Could not check | "Could not check the key just now (offline, or Anthropic is busy)." (no warning: the key may be fine) |

- **The AI features say so up front.** While the saved key is known to be rejected, grading falls back to self-grading
  at once with the reason, and *Make Cards* and *Suggest a Rewrite* show the reason instead of starting a request that
  will fail.
- **Billing problems stay separate.** A refusal for credit or spend limits (HTTP 402, or 400 with a billing reason)
  keeps its own message and does not mark the key as rejected.

**Not doing:** checking the key in the background on a timer, or on launch. Settings and the moment of use are
enough, and nothing is sent to Anthropic without the user doing something that needs it.

**Tests**
- The status for each answer to the check: accepted, rejected (401 and 403), offline, timed out, server error.
- A rejection during grading is remembered, and the key is not sent again; Settings finding it works and saving a
  new key each clear it.
- A billing refusal does not mark the key as rejected.
- Opening Settings with no key makes no request.

**Done when:** revoking the key in the Anthropic Console and opening Settings shows it is no longer accepted, without
first trying an AI feature; and the AI features say the key is rejected instead of failing request by request.

---

## 2. Draw the common LaTeX commands the renderer lacks

**Status:** built (2026-10-10)

**Problem.** Card maths is drawn by SwiftMath (ADR-004), which does not know some everyday LaTeX commands. A formula
using any of them is not drawn at all: `$P(E_1),\dots,P(E_n)$` fails because of `\dots`, and `\dfrac` has turned up
in real cards too. The card editor lists such formulas under "LaTeX problems", but that is easy to miss, and cards
made from PDFs use these commands too, since the AI writes ordinary LaTeX.

**Commands found missing** (checked against SwiftMath 1.7.3), and what each is drawn as instead:

| Written | Drawn as | Note |
|---|---|---|
| `\dots`, `\dotsc` | `\ldots` | dots on the line, as in a list |
| `\dotsb`, `\dotsm` | `\cdots` | centred dots, between operators |
| `\implies` | `\Rightarrow` | |
| `\varnothing` | `\emptyset` | a slightly different glyph |
| `\dfrac`, `\tfrac` | `\frac` | display and text sizes are not distinguished |
| `\boldsymbol{…}` | `\mathbf{…}` | upright bold, where LaTeX keeps letters italic |
| `\operatorname{…}` | `\mathrm{…}` | operator spacing is approximate |
| `\lvert`, `\rvert` | `|` | |
| `\lVert`, `\rVert` | `\|` | |

**What changes**
- **The rendering code swaps these commands** for the ones in the table, just before drawing, so cards are drawn as
  written without anyone editing them. The card's text is never changed: export, sync and editing keep exactly what
  was typed.
- A command is swapped only as a whole word (`\dots` but not `\dotsxyz`), and only inside maths.
- The "LaTeX problems" check draws formulas the same way, so it no longer flags these commands.
- **The card generator's prompt** asks for LaTeX the app can draw, naming the table above, as a second line of
  defence. Its version (`GenerationPrompt.version`) goes up.

**Not doing:** adding commands to SwiftMath itself, or a general LaTeX-to-LaTeX translator. The table is kept short
and grows when a missing command turns up in real cards.

**Tests**
- Each command in the table draws, and draws the same as its stand-in.
- A longer command sharing a prefix (`\dotsx`, `\impliesto`) is left alone, and text outside maths is untouched.
- The "LaTeX problems" check passes for each command in the table.
- The card's stored text is unchanged after it is drawn.

**Done when:** the card in the problem above draws its formula, and none of the commands in the table appears under
"LaTeX problems".

---

## 3. Removing a learning outcome crashes on the Mac

**Status:** built (2026-10-10). Still to check by hand on the Mac: removing an outcome and an answer option while typing in it.

**Problem.** In the deck editor, clicking the minus button beside a learning outcome crashes Cadence on the Mac.
Reported from the 1.0 TestFlight build; it did not happen in the iPhone simulator.

**Cause (confirmed by the 1.0 crash report from TestFlight).** Each outcome's text field is bound into the list of
outcomes by its position (`ForEach($model.draft.outcomes)`). When an outcome is removed while its field is being
edited, the Mac's text field (`SystemTextField`) reads its value once more through that binding as the window
redraws, at a position that no longer exists, and Swift stops the app: "index out of range" in
`Array._checkSubscript`, reached from `Binding.subscript` and `TextField.state`. iOS does not read the field again
that way, which is why only the Mac crashes. **The card editor's answer options use the same pattern**
(`ForEach(Array($model.options.enumerated()))` with a minus button) and are expected to crash the same way.

**What changes**
- The outcome and option fields are bound by id instead of position: each field reads and writes the item with its
  id, and a write for an item that has gone is ignored. Removing an item while its field is being edited is then
  safe on every platform.
- Check the answer options on the Mac before and after the change, since they are expected to crash too.

**Tests**
- The view models: removing an outcome or option and then writing to it changes nothing and does not stop the app.
- A UI test on the Mac: add an outcome, type in it, and remove it while it is being edited; the same for an answer
  option. Both leave the editor open with the item gone.

**Done when:** outcomes and answer options can be removed on the Mac while being edited, with no crash, and the
crash no longer appears in the Organizer for builds after the fix.

---

## 4. Ambient mode on the iPhone and iPad: open the question in the app

**Status:** built (2026-10-10). iOS only (iPhone and iPad). Replaces the answer-from-the-notification design of
ADR-010, which does not work (see ADR-011). The sheet, the result and Done were checked in the iPhone simulator. The
crash was not reproduced, so its cause is unconfirmed: the code that handled a tap is gone, but tapping a real
notification on an iPhone, from a closed app, is the check that matters.

**Problem.** Seen on the iPhone with the 1.0 TestFlight build:
- **Tapping an ambient notification crashes Cadence.** The cause is not confirmed: no crash report was to hand. The
  code that handles a tap (`AmbientNotificationDelegate`) ignores anything that is not an answer button, so the crash is
  suspected to be in how the delegate is called (an isolation check on the main actor) rather than in the answer.
  First step: read the crash report (Xcode → Window → Organizer → Crashes, iOS), and reproduce it in the simulator by
  sending a notification with `xcrun simctl push`.
- **The answers cannot be seen or read.** Answers are buttons on the notification, shown only when it is pressed and
  held, and maths in them is plain LaTeX source: a notification cannot draw a formula.
- **It is not how people use notifications.** The question is tiny, the options are cut to three, and the result
  arrives as a second notification.

**Decision (2026-10-09, from using the 1.0 build).** A notification shows the question, and tapping it opens Cadence at
that question, as in a study session. The answer is given in the app.

**What changes**
- **The notification** keeps its planning (60 ahead, the interval, active hours, daily cap and pauses) and its
  content: the deck's title, and the question as plain text. It has **no answer buttons**: no categories, no actions,
  no "I don't know" action, no follow-up result notification.
- **Tapping it opens the question**, straight from a closed app, a background app or an open one: the card as in a
  session, with its maths drawn, every option (not three), and "I don't know". If a study session is under way, the
  question is shown over it, and finishing returns to the session.
- **After answering**, the same result screen as in a session: right or wrong, the answer, the explanation.
  Its one button, **Done**, goes to the deck list. Closing the app instead is fine: nothing is left running, and the
  review is already saved.
- **The review is rated as on the Mac**, now that the time to answer is known: a slow right answer is *Hard*, a wrong
  or "I don't know" is *Again*, never *Easy*. (The notification version could only say *Good* or *Again*.)
- **Once answered, its notification is removed** from Notification Centre. A notification for a card since deleted
  opens the deck list, with a note that the card is gone.
- **The code gets smaller:** answering from a notification, the per-notification categories, keeping the buttons of
  delivered notifications when replanning, the answers that wait for the library to open, and the result
  notification all go. A tap carries only the card's id.
- **Ambient mode stays multiple choice only** (decided 2026-10-09), on iOS as on the Mac: written cards are not asked.

**Not doing:** answering without opening the app, or putting any answer on the notification.

**Tests**
- Tapping a notification (for a card, and for a card since deleted) gives the right screen request, and any other
  response, such as dismissing it, gives none.
- Answering records an ambient review with the measured time, rated by the Mac's rules; a second tap on the same
  notification is not a second review.
- The answered notification is removed; replanning no longer registers categories.
- Manual, on a device and in the simulator (`xcrun simctl push`): tap from a closed app, a background app and an open
  one; with a session under way; after the card was deleted; on the iPad.

**Done when:** tapping a notification on the iPhone and iPad opens Cadence at the question, with formulas drawn and
every option, the result follows, Done returns to the deck list, and it works from a closed app, with no crash.
ADR-010 is replaced by a new ADR recording this.

---

## 5. A card you got wrong does not count as remembered

**Status:** built (2026-10-10)

**Problem.** A learning outcome's "% remembered" is the average chance of recalling its cards right now, as the
scheduler (FSRS) estimates it, and a card never reviewed counts as 0%. The estimate falls away from the moment a card
was last seen, so at the moment of review it is 100% **whatever the answer was**. Marking a card "I don't know" (or
answering it wrongly) takes it from 0% to 100% at once, and it still reads 77% a day later and 66% after three, although
the scheduler knows the memory is weak (it brings the card back soon). So answering every card "I don't know" raises
the outcome's percentage, where it should not move. Reported from using 1.0.

| First answer | Right after | After 1 day | After 3 days | After 7 days |
|---|---|---|---|---|
| "I don't know" or wrong | 100% | 77% | 66% | 58% |
| Hard | 100% | 92% | 83% | 75% |
| Good | 100% | 95% | 88% | 81% |
| Easy | 100% | 98% | 95% | 91% |

**What changes**
- **A card counts as remembered only if its latest review was a recall.** If its latest review was wrong or "I don't
  know", it counts as 0%, as a card never reviewed does, until it is next answered correctly. After a correct answer it
  counts by the scheduler's estimate as now (so a card answered correctly decays over the days after, as it should).
- **Any review mode counts,** the session's and ambient mode's alike: the latest review decides.
- **A card with a schedule but no recorded reviews** (restored from a file made without history) is counted as it is
  now, since there is no review to judge it by.
- **The same figure feeds the "looks learnt" check.** Its "remembered" requirement uses the same average, so a failed
  card cannot count towards a deck being learnt either. Its other requirements are unchanged.

**Not changing**
- The scheduler and when cards are due. A failed card is still scheduled to come back soon.
- The study queue's ordering, and the exam panel's "recall on the day": those use the scheduler's raw estimate on
  purpose. The exam projection assumes you keep up with reviews, so a failed card's projection is worth a second look
  once this is built (to decide then).

**Tests**
- A card whose only review is "I don't know", and one whose only review is wrong, count as 0%; the outcome's
  percentage does not rise when they are answered.
- After a later correct review the same card counts by the scheduler's estimate; after a later wrong one it is 0%
  again.
- An outcome with one remembered card and one failed card shows about half the remembered card's figure.
- An ambient review decides in the same way as a session's.
- A card with a schedule and no reviews is counted as before; a card never reviewed is 0%.
- A deck whose only unremembered card was failed is not "remembered", so not learnt.

**Done when:** marking every card in an outcome "I don't know" leaves its percentage at 0%, and answering them correctly
raises it.

---

## 6. Format card text with the keyboard: ⌘B, ⌘I and more

**Status:** built (2026-10-10). Checked in the iPhone simulator (bold, italic, both, removing one). To check by hand: ⌘B and ⌘I and the Format menu on the Mac and on an iPad with a keyboard, the bar above the keyboard, and undo after formatting.

**Problem.** Card text is Markdown, so bold and italic are written by hand: `**bold**`, `*italic*`. There is no way
to select a word and make it bold, as in any other editor, and the editor's only hint is a note under the field.

**Possible?** Yes. The text editor can now report what is selected, on both the Mac (macOS 15) and iOS (18): the app
targets both versions, and the call was checked to compile for both. Formatting changes the Markdown in the text; the
text stays what it is stored as, so sync, export and rendering are unchanged.

**What changes**
- **⌘B makes the selection bold, ⌘I italic**, in every field that takes card text: the question, the explanation,
  the reference answer, the grading notes and the answer options.
- **Pressing it again removes the formatting.** The asterisks around the selection are read as a run: one is italic,
  two is bold, three is both, so each can be removed alone (bold and italic can be combined).
- **Only bold and italic in 1.1** (decided 2026-10-10). Code, strikethrough and inline maths are left for later, so
  there are no key clashes with the Mac's menus to settle now. Underline is left out: Markdown has none.
- **With nothing selected,** the shortcut inserts an empty pair of markers and places the cursor between them, ready
  to type.
- **Spaces stay outside the markers:** selecting " word " makes " **word** ", since Markdown does not draw bold or
  italic that touches a space inside the markers.
- **Not inside maths:** a selection inside `$…$` is left alone, as `*` and `**` mean something else to LaTeX.
- **On the Mac,** a **Format** menu holds Bold and Italic with their keys, so they can be found, and
  it acts on the field being edited. **On the iPad,** the keys work with a hardware keyboard. **On the iPhone,** and
  the iPad's on-screen keyboard, a small bar above the keyboard has the same buttons (B and I).
- The note under the field says what the keys are.

**To check first.** Changing the text from code can break undo in the system's editors: ⌘Z might undo more than the
formatting, or nothing. If it does, formatting ⌘B again reverses it as a fallback, and the editor would move to a
direct text-view wrapper, which supports undo properly, as a larger change.

**Not doing:** showing bold and italic as you type (a rich-text editor), lists and headings, and formatting in the
deck's title or outcomes, which are plain text.

**Tests**
- Each action on a selection: wrap, unwrap, bold on italic text and the reverse, both together and either removed
  alone, surrounding spaces kept outside, an empty selection, a selection inside maths left alone.
- The keyboard shortcuts and the on-screen buttons call the same code, so they cannot differ.
- Manual on each platform: ⌘B and ⌘I, the Format menu on the Mac, the bar on the iPhone, undo after formatting.

**Done when:** selecting a word in a card's question and pressing ⌘B or ⌘I formats it, pressing it again undoes that,
on the Mac and iPad with a keyboard, and the same buttons work on the iPhone.

---

## 7. Ambient card: leave the answer up long enough to read

**Status:** built (2026-10-10)

**Problem.** On the Mac, after an ambient card is answered, the card shows the answer and explanation for a fixed
time and then disappears. For a right or wrong answer that time is 6 seconds, which is too short to read a
paragraph of explanation. Only "I don't know" gets longer (15 seconds). (`AmbientCardView`: `answerTime`,
`dontKnowAnswerTime`; an unanswered card waits 90 seconds.)

**What changes**
- **15 seconds for every answer:** right, wrong or "I don't know". The two constants become one.
- The countdown bar stays, so the user can see how long is left.

**Not changing:** the 90 seconds a card waits for an answer, and the iPhone and iPad (a notification stays until
it is dismissed). No setting, and no scaling to the length of the explanation: one plain number.

**Tests**
- None: the time is one constant in the view, with no logic left to test.

**Done when:** a correct answer with a few sentences of explanation stays long enough to read.

---

## 8. "iCloud account changed" shows when it has not

**Status:** built (2026-10-10). Added to 1.1 after it was specified.

**Problem.** The Mac's sidebar said "iCloud account changed" with the same account signed in throughout. The app
listened for the system's `CKAccountChanged` message and showed the notice whenever it came, but iCloud sends it for
much more than a change of account: the Mac waking, iCloud reconnecting or being briefly unavailable, the account's
sign-in being renewed. Sync itself was unaffected; only the notice, and Settings' advice to quit and reopen, were wrong.

**What changes**
- When the message comes, the app asks whether anyone is signed in, and compares the account signed in now with the
  one the library syncs with, the same comparison made at launch (ADR-008).
- Only **signing out** or **a different account** shows the notice. When the device cannot say which account is
  signed in, nothing is shown.

**Tests:** the same account, an account the device cannot name, a different account, and signing out.

**Done when:** the notice no longer appears with the same account, and step 5 of `docs/icloud-manual-test-plan.md`
(signing out with Cadence open) still shows it.

