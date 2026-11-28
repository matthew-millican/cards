# Cadence 1.5 — fixes and improvements

The release after 1.4. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Offer to turn a well-known multiple-choice card into a written one

**Status:** planned

**Idea.** Once a multiple-choice card is easy, picking the right option says little: it may be recognised rather than
recalled. Writing the answer is the harder, better test. Proposed by the owner (2026-11-28).

**Decisions (2026-11-28)**
- The card is **converted**: the same card becomes written, keeping its history; there is no second copy.
- The conversion goes through the **card editor, already filled in**, to adjust and save; no AI is used, so it costs
  nothing.

**When it is offered**
- After a **correct answer in a study session** (not practice, not ambient mode), on the result screen, when the
  card is well known: its **last 3 session reviews were all correct and rated Good or Easy**, and its **stability is
  at least 21 days** (the scheduler's estimate of how long it is remembered; the same 21 days as a "durable" card in
  §4.3 of the guideline).
- At most once per card: **Not Now** hides the offer for that card until it has been reviewed well 3 more times.
  This is kept on the device with the other dismissals, not synced.

**What it looks like**
- Under the explanation, a line and two buttons: "You know this one well. Try writing the answer instead?" —
  **Make It Written…** and **Not Now**. Continue stays the main button, so the session is not held up.
- **Make It Written…** opens the card editor for the card, switched to **Written**, with:
  - the question as it was (it often needs rewording, such as "Which of these…", which the editor makes plain with a
    note above the question: "Reword the question so it makes sense without options");
  - the **reference answer** set to the correct option's text;
  - the explanation, outcomes and source kept; the grading notes empty.
- **Saving** converts the card: it becomes written, and its **schedule starts over**
  (`ReviewRepository.resetSchedule`, as when a rewrite changes a card's meaning), since writing the answer is much
  harder than choosing it. Its history is kept. **Cancel** changes nothing.
- The session carries on with the next card; the converted card is not asked again in it.

**Side effects, accepted**
- The card leaves ambient mode, which asks multiple-choice cards only.
- Its learning outcome's "% remembered" dips until the written card is answered, as a card started over counts as not
  yet remembered (1.1 item 5).
- Written answers are graded by AI with the user's key; without one, the user marks their own answer.

**Not doing:** an AI conversion (possible later, as an option beside the editor); converting written cards to
multiple choice; offering it in ambient mode.

**Tests**
- The offer appears only when the last 3 session reviews were correct and Good or Easy and stability is at least 21
  days; not after a wrong answer, in practice, or in ambient mode.
- Not Now hides it for that card until 3 more good reviews.
- The editor opens as a written card with the question, the correct option as the reference answer, and the
  explanation, outcomes and source kept.
- Saving makes the card written and starts its schedule over, keeping its history; cancelling changes nothing.
- Manual: answer a well-known card in a session, convert it, and see it come back as a new written card.

**Done when:** a multiple-choice card answered well several times over offers to become written, and accepting it
leaves one written card with its history, asked afresh.
