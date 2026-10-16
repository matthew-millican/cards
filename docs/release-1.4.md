# Cadence 1.4 — fixes and improvements

The release after 1.3. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. A tapped notification's card goes blank on the iPhone

**Status:** built (2026-10-16). iOS only. To confirm on a real iPhone.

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

**Status:** built (2026-10-16). iOS only. Also: the first notification is never planned sooner than a minute ahead, so a card that is due at once is still delivered.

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

**Status:** built (2026-10-16). Checked in the iPhone simulator beside Today's Back button: same chevron, same colour.

**Problem.** 1.3 item 4 gave "What to study" a ✕ to leave it. Everywhere else in the app the way back is the round
**Back** button with a chevron (‹), so the ✕ looks out of place. Reported from TestFlight with a screenshot (1.3).

**What changes**
- The ✕ becomes the same chevron as the Back button elsewhere (`chevron.left`, in the same place), read by VoiceOver
  as "Back". It does what it does now: leaves "What to study" without starting a session.
- Once a session has started there is still no Back button; End Session is the way out.

**Tests:** none; checked by hand on the iPhone, beside a deck page's Back button.

**Done when:** "What to study" has the same Back button as the rest of the app.

---

## 4. Choose exactly how many cards to make from a document

**Status:** built (2026-10-16). Checked in the iPhone simulator. `GenerationPrompt.version` is now 3, for all of 1.4's changes to it (items 4 to 6).

**Problem.** A dense one-page tutorial, with several questions' worth in it, gave a single card even on
**Thorough**. Reported from using 1.3.

**Cause.** The number of cards asked for comes from the pages chosen (`GenerationAmount.cards(forPages:)`): Key ideas
½ a card per page, Standard 1, Thorough 2. One page on Thorough asks for about 2. The generator's instructions
(`GenerationPrompt`) say to write about that many, "fewer if the pages hold less worth learning. Never pad", so it
wrote one. The rates suit ordinary lecture slides; for a dense page the page count says little.

**What changes**
- **A fourth choice, "Exactly",** beside Key ideas, Standard and Thorough, with a stepper for how many cards, from 1
  to 50. It starts at what the chosen pages would give on Standard. "How many" becomes a menu rather than segments,
  since four segments are cut off at larger text sizes. Like the other choices on this screen, it is not remembered
  between uses.
- **The instructions for it** ask for exactly that many cards, one idea each, and fewer only if the pages do not hold
  that many separate things worth asking. `GenerationPrompt.version` goes up.
- **When fewer come back,** the screen says so: "Made 4 of the 6 cards asked for: the pages did not hold more."
- **Across chunks** (a long PDF is sent in parts of at most 20 pages), the number is shared out by each part's pages,
  every part asking for at least one, and the shares adding up to the number chosen.
- **The cost estimate** shown before making cards follows the number.
- The other three choices behave as now.

**Tests**
- The shares across chunks add up to the number and follow the pages; no part asks for none.
- The request for "Exactly" carries the number, and the prompt for it asks for exactly that many.
- The cost estimate grows with the number.
- The note appears when fewer cards come back than asked for, and not otherwise.
- The number is kept between 1 and 50.

**Done when:** a one-page tutorial set to "Exactly 6" gives six cards, or fewer with a note saying why.

---

## 5. Cards made from a document stand on their own

**Status:** built (2026-10-16): the generator's and Suggest a Rewrite's instructions (versions 3 and 2). Not yet tried against the API: the manual check before and after is to do, with the user's key.

**Problem.** Cards made from a textbook can depend on a worked example in it without saying what the example was:
"Why does model B (P(red)=0.8) have perplexity 1.89 on the test set, though the branching factor is still 3?" Months
later, "model B" means nothing. Reported from using 1.3 (Speech and Language Processing, p. 86).

**Cause.** The generator's instructions (`GenerationPrompt`) say a card "should stand on its own: never write
'according to the text', 'in the lecture' or 'as shown above'". That bans phrases, not the dependence: a card can
avoid them all and still lean on a name, label or example only the document explains.

**What changes in the generator's instructions** (`GenerationPrompt.version` goes up)
- **The test, stated:** someone who knows the subject but has never seen this document must be able to understand and
  answer every question.
- **Names from the document are defined or left out:** labels such as "model B", "Experiment 2", "Table 3", "the
  corpus", "the example above" are explained in the question itself or not used; any values the question relies on
  are written into it.
- **The idea before the example:** ask about the principle; use a worked example only when it is what should be
  learnt, and then set it up briefly in the question.
- **One bad and one good example** in the instructions, the card above and its rewrite: "A language model over three
  colours gives red probability 0.8. On a test set that is mostly red, why is its perplexity about 1.9 although the
  branching factor is 3?"
- **A last check before replying:** read each question as someone who has not read the document, and rewrite or
  drop any that fail.
- **References to the document belong in the explanation,** which is read after answering, where "the textbook's
  example" can help; the card's source is already shown with it.

**What changes in Suggest a Rewrite** (`RewritePrompt.version` goes up)
- The same test is part of what it checks, so it can repair a card that leans on its source, adding the setup the
  question needs. It is given the card's source, where there is one, to name in the explanation if useful.

**Not changing:** cards already made, unless the user asks for a rewrite.

**Tests**
- The prompts state the test, the rule on names and the example pair, and their versions went up.
- Manual, costing a few cents of the user's API credit: make cards from the same textbook pages before and after the
  change, and compare a dozen questions by hand for ones that need the document to be understood. Then ask Suggest a
  Rewrite to fix the card above.

**Done when:** cards made from a textbook no longer refer to its examples, figures or labels without saying what they
are, and Suggest a Rewrite fixes one that does.

---

## 6. Cards made by AI write their maths as LaTeX again

**Status:** built (2026-10-16). The instructions are in the same change as item 5 (prompt versions 3 and 2); the warning lists each word outside `$…$` that looks like maths. Whether version 2 was the cause is still to confirm with a run against the API.

**Problem.** Cards made from documents have stopped putting their maths between `$…$`, so it shows as raw text:
"The chain rule writes P(w_1:n) as a product of P(w_k|w_{k-1})…", with underscores and braces on show. Reported
from using 1.3 (a written card, in the reference answer).

**Likely cause (to confirm).** The generator's instruction is one line, "Write mathematics as LaTeX between $ signs",
which since 1.1 (release 1.1 item 2, prompt version 2) is followed by a long list of LaTeX commands the app cannot
draw. The list may read as "LaTeX is risky here", and "mathematics" may not be taken to cover notation in a sentence,
such as P(w_k|w_{k-1}). First step: make cards from the same pages with prompt versions 1 and 2, and see whether
version 2 is where it stopped.

**What changes**
- **A firmer instruction** in `GenerationPrompt` (version goes up), in every text field (question, options, reference
  answer, grading notes, explanation): every formula, variable, probability, subscript or symbol is LaTeX between
  `$…$`, even a short one inside a sentence, such as $P(w_k \mid w_{k-1})$; plain-text notation such as P(w_1:n)
  shows as raw characters. With one example of each.
- **The list of commands to avoid** is dropped, so LaTeX no longer reads as risky: the app draws those commands
  anyway since 1.1.
- **The same instruction** in `RewritePrompt`, so Suggest a Rewrite turns raw notation into LaTeX.
- **A warning in the card editor and in the review of suggested cards:** text outside `$…$` that looks like maths
  (`_{`, `^{`, a backslash command such as `\frac`, or a letter followed by `_` and a digit) is listed under "LaTeX
  problems", as "Looks like maths outside $…$", so it is caught before the card is saved.

**Not changing:** cards already made, unless the user asks for a rewrite.

**Tests**
- The maths-outside-`$` warning finds `P(w_k|w_{k-1})`, `x^{2}` and `\frac{a}{b}` outside `$…$`, and not the same
  inside it, nor ordinary text with an underscore in a word (`file_name`) or a price (`$5`).
- The prompts carry the instruction and their versions went up.
- Manual, costing a few cents of API credit: make cards from the same textbook pages before and after, and check the
  maths is drawn.

**Done when:** cards made from a maths-heavy document draw their notation, and a card with raw notation is flagged
in the editor.

---

## 7. When no cards come back, say so and offer to try again

**Status:** built (2026-10-16). Make More checked in the iPhone simulator; the red "no cards" state is covered by tests (the demo generator always returns cards).

**Problem.** Making cards from a PDF can end with none: "0 suggestions ready to review", shown in green with a tick
as if all went well, and "1 suggestion was not a valid card, so was left out." The only way on is Close, and making
cards from the same pages again means starting over. Reported from using 1.3, with a screenshot (9 pages, Key ideas,
guidance "I need a couple of cards regarding back-off.").

**What changes**
- **No cards is shown as a problem:** in red, with a cross, "No cards were made", in the Results section and beside the
  buttons, in place of the green "0 suggestions ready to review".
- **Why, where it is known:** when suggestions were left out, the line says what was wrong with them, from the card's
  own checks: "1 suggestion was left out: it had no correct option." With several, the reasons are listed once each.
  When the model returned none at all, it says so: "The AI found nothing to make cards from in these pages."
- **Try again, with changes:** a **Change and Try Again** button returns to the choices with the same pages, kinds,
  amount and guidance filled in, to be changed or kept, then Work Out the Cost and Make Cards as before. It costs
  another request, as the estimate shows. Close stays.
- **Also when some cards came back:** the same button, named **Make More**, so another set can be made from the same
  pages (for example with different guidance). Cards already made are kept in the draft, and new ones are added to
  them.

**Not changing:** how cards are checked, and what counts as a valid card.

**Tests**
- A run that ends with no cards is reported as a problem, with the reasons of any left out, or the note that none
  came back.
- Change and Try Again keeps the pages and choices, and returns to choosing; a second run adds to the draft.
- The reason line lists each kind of problem once.

**Done when:** a run that makes no cards says so in red, says why where it can, and can be tried again with changed
choices without starting over.

---

## 8. New cards from every deck, not only the oldest

**Status:** built (2026-10-16). The decks take turns in the order of their oldest new cards, which is the order they were filled.

**Problem.** With four decks of about 30 new cards each, sessions of all decks gave almost only the first deck's
cards, with the odd one from the others. Reported from using 1.3.

**Cause.** A session takes due cards first, then new cards up to the new-card limit (10 by default), **oldest first
across all decks** (`StudyQueue.build`). The first deck's cards were made first, so they fill every new-card place
until that deck has none left; meanwhile they come back as reviews, and the other decks wait.

**What changes**
- **New cards are taken from each deck in turn:** one from each deck in scope, then a second from each, and so on,
  oldest first within a deck (cards in a deck often build on each other). With four decks and a limit of 10, that is
  two or three from each.
- The decks take turns in the order they were made, so the result is the same each time for the same cards.
- **Unchanged:** due cards still come first, those most likely to be forgotten leading, whichever deck they are from;
  the new-card limit and session size; decks with an exam still get the extra new cards they need to stay on pace;
  a session of one deck is as before.
- The "ready" counts on Today and each deck do not change: they count new cards, not which ones.

**Tests**
- Four decks of new cards and a limit of 10 give two or three from each, oldest first within each deck.
- A deck with fewer new cards than its turns gives what it has, and the others fill the places.
- One deck alone gives its oldest cards first, as before; due cards still come before new ones.

**Done when:** a session of several decks with new cards starts cards from each of them, not only the oldest deck.
