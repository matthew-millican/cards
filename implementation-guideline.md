# Flash Card Study App — Implementation Guideline

**Targets:** macOS (Matthew's laptop), iPadOS (partner's iPad) and iOS on the iPhone (added 2026-10-08)
**Stack:** Swift 6, SwiftUI multiplatform, SwiftData, Xcode
**Decisions made:** native SwiftUI · data on the device, synced through the user's own iCloud (Stage 11; no login, server or deck sharing) · direct-to-LLM with per-user API key in Keychain · cheapest model for grading (default `claude-haiku-4-5`, configurable) with an in-app monthly spend cap · ambient mode = floating panel/notifications on Mac, notifications on iPad and iPhone that open the card when tapped · Markdown + LaTeX in cards · single-correct MC only · optional exam target dates per deck · ambient answers are lighter evidence

---

## 1. Product summary

A personal study app. A **Deck** has a title, topic tags and user-written **learning outcomes**. A deck holds **Cards** of two types: multiple choice (MC) and free text. Free-text answers are graded by an LLM. The app runs in one of three **modes**: Session, Ambient, Off. It schedules cards intelligently, flags poorly performing cards, and suggests when a deck is learnt.

## 2. Architecture principles ("enterprise-grade, personal scale")

| Concern | Decision |
|---|---|
| Structure | One Xcode project with a local Swift package split into modules: `Domain` (pure Swift models and rules, no UI, no persistence), `Persistence` (SwiftData), `Scheduling` (FSRS), `Grading` (LLM), `Ambient`, `Features` (SwiftUI screens). App targets are thin shells. |
| Dependency direction | UI → Domain ← Persistence/Scheduling/Grading. Domain depends on nothing. Everything external (LLM, clock, notifications, storage) sits behind a protocol so it can be faked in tests. |
| Concurrency | Swift 6 strict concurrency on from day one. Actors for the scheduler and LLM client; `@MainActor` view models. |
| State | `@Observable` view models, unidirectional data flow, explicit `AppMode` state machine. |
| Persistence | SwiftData with an explicit `VersionedSchema` and migration plan from v1, so schema changes never destroy data. |
| Secrets | API key stored only in Keychain. Never logged, never in UserDefaults, never in the repo. |
| Logging | `os.Logger` with categories. No card content or answers in logs at `.info` or above. |
| Testing | Unit tests for Domain, Scheduling and Grading (with mocked network). In-memory SwiftData for persistence tests. XCUITest smoke flows on both platforms. Target ≥85% coverage on non-UI modules. |
| Quality gates | SwiftLint + swift-format, warnings-as-errors, GitHub Actions (or local `make check`) running build + test for both destinations on every push. |
| Docs | ADRs (`docs/adr/`) for every non-trivial decision, plus a short README and CLAUDE.md with the build/test commands. |
| Accessibility | Dynamic Type, VoiceOver labels, keyboard-first on Mac, and full keyboard use on iPad (and iPhone, with a hardware keyboard). Built in from Stage 1, not retrofitted. |
| Data ownership | On the device, and from Stage 11 in the user's private iCloud database. **Export/import (JSON) remains the backup story**. It is built early (Stage 2), not last. |

### Code standards

The bar is **very high quality, very readable code**. High specification means *clear and correct*, never clever, and never more code than the problem needs. Every change is held to this:

**Readability comes first**
- **Code is read far more often than it is written.** Someone new to the project should be able to follow any file from top to bottom without detective work. If it takes effort to understand, it is not finished.
- **Plain beats clever.** No unnecessarily complex patterns: no clever generics, deep protocol hierarchies, heavy closure chains, custom operators, result-builder or property-wrapper tricks, or metaprogramming where ordinary code does the job. If there is a simpler way to do it, use it. Any complexity that remains needs a one-line *why*, or an ADR if it is architectural.
- **Names carry the meaning.** Types, functions and variables are named for what they are and do, consistently across the codebase. Comments explain *why*, never *what*; no narrating comments and no restating the signature.
- **Small, single-purpose types and functions** with straightforward control flow (early returns, no deep nesting). If something needs a paragraph to explain, split it.
- **Tests read like specifications:** one behaviour per test, a descriptive name, and arrange / act / assert that a reader can see at a glance.

**Lean and efficient**
- **Write the least code that fully solves the problem.** No speculative abstractions, options, parameters or protocols "for later". Add structure when a second real use appears (protocols at external boundaries are the exception, per the table above).
- **Prefer the platform's own behaviour over hand-tuned workarounds.** No magic numbers to nudge layouts into place; if a fix needs a constant, derive it from what it must match and say why in one line. (Example: a placeholder must use the same font and inset as the text it stands in for.)
- **No dead code, duplicated boilerplate, or defensive code for states that cannot happen.** Repeated patterns get extracted once they repeat; unreachable fallbacks (`?? UUID()`) get deleted.
- **Efficient by default, not prematurely optimised:** do no repeated work in view bodies, cache only where measured or plainly needed (e.g. rendered maths), and keep main-actor work small.

**Enforced**
- **Reviewed for all of the above before every commit**, alongside `make check`. "It works" is not sufficient if it is longer, harder to read or more convoluted than it needs to be, and code that fails this review is reworked, not merged.

## 3. Domain model (v1)

```
Deck        id, title, tags[String], learningOutcomes[LearningOutcome],
            status (active | completed | archived), examDate? (optional), createdAt, completedAt?, updatedAt
LearningOutcome  id, text, order
Card        id, deckID, kind (multipleChoice | freeText), prompt, explanation?,
            outcomeIDs[]   // which outcomes this card evidences
            createdAt, updatedAt, suspended: Bool,
            // MC:   options[{id,text}], correctOptionIDs[] (start with single-correct)
            // Free: referenceAnswer, gradingNotes? (rubric hints for the LLM)
            memoryState: {stability, difficulty, dueAt?, lastReviewedAt?, state}  // FSRS
ReviewEvent (append-only log — the source of truth for all analytics)
            id, cardID, deckID, timestamp, mode (session|ambient), kind,
            outcome: correct|incorrect|dontKnow (MC) or score 0…1 | dontKnow (free text),
            fsrsRating (again|hard|good|easy), responseTimeMs, selectedOptionID?,
            userAnswerText? (free text), llmFeedback?, gradingModel?, gradingPromptVersion?
Settings    activeMode, ambient config, LLM model name, daily limits
```

Design notes:
- **Every card links to ≥1 learning outcome** (recommended, not enforced). This is what turns "learning outcomes" from decoration into a measurable thing. See §4.
- **"I don't know" is its own outcome (`dontKnow`), not just a wrong answer.** It is scored as incorrect (§4.2) but stored separately, because "I knowingly had no idea" and "I confidently picked the wrong option" are different signals for card health and analytics (§4.4).
- `ReviewEvent` is immutable. Card memory state can always be rebuilt by replaying events, which makes scheduler changes safe.

## 4. Scoring, ranking and learning evaluation (my recommendation — please confirm)

You asked for input here. There are three separate questions, and I'd answer them separately.

### 4.1 Scheduling — which card next: **FSRS**
Use the **Free Spaced Repetition Scheduler (FSRS)**. It is the current open standard, and it is what modern Anki uses. It is better than SM-2 or a Leitner box system. Each card keeps two numbers, **stability** (how long the memory lasts) and **difficulty**. From those the app computes **retrievability**, the probability you'd recall the card right now.
- Implement it in the `Scheduling` module behind a `Scheduler` protocol, and validate it against published reference test vectors. I'd write our own implementation (it is a small set of formulas) instead of taking a dependency.
- Ranking for "what to show next" is by **lowest retrievability first** (most at risk of being forgotten). New cards are interleaved up to a daily new-card limit, and cards from the same deck are mixed with other active decks if the user picks "all decks".
- Suspended cards, and cards in completed or archived decks, are never scheduled.

### 4.2 Turning an answer into a rating
*(Stage 2 uses fixed multiple-choice speed thresholds: a correct answer within 4 seconds is Easy, 20 seconds or more is Hard, otherwise Good. They are constants in `ReviewOutcome` and are meant to be tuned from real use; the "deck-adaptive" version in the table below needs review history first.)*
| Card | Signal | FSRS rating |
|---|---|---|
| MC | wrong | Again |
| MC | **"I don't know"** | Again (counts as incorrect) |
| MC | correct, slow (> deck-adaptive threshold) | Hard |
| MC | correct, normal | Good |
| MC | correct, fast | Easy |
| Free text | **"I don't know"** (no LLM call) | Again (counts as incorrect) |
| Free text | LLM score < 0.4 | Again |
| Free text | 0.4–0.65 | Hard |
| Free text | 0.65–0.9 | Good |
| Free text | > 0.9 | Easy |

**"I don't know" (decided).** Every card, in every mode, offers an **I don't know** action next to the answer controls (session: a button plus a keyboard shortcut; Mac ambient panel: a button plus a key; iPad and iPhone: a button on the card a tapped notification opens). Choosing it:
1. Records the review as **incorrect** (FSRS rating *Again*) with outcome `dontKnow`, in full weight in every mode, including ambient.
2. **Immediately reveals the answer and the explanation:** the correct option for MC, or the reference answer for free text, plus the card's explanation if it has one. For free-text cards it skips the LLM call, so it costs nothing.
3. Shows the answer in the same screen the user would have seen after answering, so the experience is "I'll see what I missed", not a penalty screen. There is no confirmation dialog, and skipping can't be undone (the review is logged).

If a card has no written explanation, the reveal shows the answer alone, and the card editor nudges the author to write an explanation (a non-blocking hint, since the explanation is what the user sees when they don't know). An optional on-demand "Explain this" LLM button for cards without an explanation is a Stage 3 stretch.

The user can **override** a generous verdict with one tap ("I got this wrong"); since 1.2 a low grade cannot be raised. Overrides are stored, and they also help tune the thresholds and prompt later. **Ambient reviews are lighter evidence** (decided): a correct ambient answer is capped at Good (never Easy), a wrong one counts in full, and ambient reviews do not count towards the "deck learnt" evidence rule in §4.3 (only session reviews do).

### 4.3 "Has the deck been learnt?" — outcome-based mastery
A deck is **suggested as learnt** when *all* of these hold (thresholds are settings with sensible defaults):
1. **Coverage:** every learning outcome has ≥ *N* (default 3) active cards.
2. **Retention:** for every outcome, the mean predicted retrievability of its cards ≥ 0.90.
3. **Durability:** ≥ 80% of cards have stability ≥ 21 days (they've survived real spacing, not just cramming).
4. **Evidence:** every card reviewed ≥ 3 times in session mode, across ≥ 2 different days, with no lapse in the last 2 reviews.

The app shows a per-outcome **mastery bar**, so the user sees *which outcome is weak*, not only a deck percentage. It only ever **suggests**. The user decides to mark the deck completed, and completed decks can be reopened.

*(Optional later idea: an LLM "outcome check" that asks 2–3 fresh synthesis questions per outcome, generated on demand, as a final exam before completion. It is listed as a stretch in Stage 8.)*

### 4.3a Exam target dates (optional, per deck)
A deck may have an exam date. When set:
- The scheduler caps intervals so that every card is due for at least one review in the final days before the exam (default: no interval extends past ~70% of the time remaining, and a final-review pass in the last week). FSRS's target retention is nudged up (e.g. 0.90 → 0.95) as the date approaches.
- New-card introduction is paced so that all cards are introduced with enough time to be reviewed at least 3 times (the deck dashboard warns if the pace is too slow).
- The deck dashboard shows days remaining, an "on track / behind" indicator, and predicted mastery on exam day.
- After the exam date passes, the deck reverts to normal scheduling and the app prompts to mark it completed or set a new date. Decks with no date behave exactly as in §4.1.

### 4.4 Card health — "this card may need rewriting"
Flag a card as a **problem card** when either holds:
- **Leech:** ≥ 4 lapses (Again after being learnt).
- **Persistently poor:** ≥ 5 reviews and rolling accuracy < 50%, or the LLM regularly marks the same *kind* of error.
- **"I don't know" handling:** a `dontKnow` counts as a lapse and lowers accuracy exactly like a wrong answer, so these cards reach the thresholds above. But the evidence view reports **don't-know rate separately**, and the advice differs: a card that is mostly *wrong* may be misleading or ambiguous (rewrite it), while a card that is mostly *I don't know* is usually hard or not yet taught (add or improve the explanation, split it into easier cards, or revisit the source material). Suggested actions reflect that split.

Surface it in a "Needs attention" list with the evidence (accuracy, lapse count, common wrong answer). Offer actions: **Edit**, **Suspend**, **Ask AI for a rewrite suggestion** (LLM proposes clearer wording or better MC distractors, and the user accepts or rejects), **Dismiss**. Distractor analysis for MC, where one wrong option is chosen suspiciously often, is included.

---

## 5. Modes

`AppMode = .off | .session(scope) | .ambient(config)` is a single explicit state machine owned by a `ModeController` in the app layer. It persists across launches, and only legal transitions are allowed.

| Mode | Behaviour |
|---|---|
| **Off** | No cards shown, no notifications scheduled, no LLM calls. Menu bar item / settings still reachable. |
| **Session** | Full-window study flow. Cards one by one, MC and free text, each with an **I don't know** option, ending in a summary screen. |
| **Ambient** | MC only. Mac: a small non-activating floating panel (or notification, user's choice) at a configurable interval, answerable from the keyboard (1–4, with a key for **I don't know**). iPad and iPhone: interactive local notifications with answer buttons. Ambient turns off automatically outside configured active hours. |

**Platform constraints to plan around (ambient on the iPad and iPhone; since 1.1 a notification shows only the question and opens the card in the app when tapped, ADR-011, so the limit on action buttons below no longer applies):** iOS does not allow an app to pop up UI on its own. Delivery is via scheduled local notifications only, with a hard limit of 64 pending notifications, ≤4 action buttons, and no guarantee of exact timing. **"I don't know" takes one of those action slots**, so an ambient notification on the iPad or iPhone can show at most **3 answer options + I don't know**. Cards with 4 or more options are shown as tap-to-open (the notification opens the app on that card, which has the full set of options and the I-don't-know button), or are skipped for ambient on iOS, a choice to settle in Stage 5 and record in an ADR. Because actions can't display a reveal inline, choosing I don't know on the iPad or iPhone follows the same follow-up as any other answer (see Stage 5). The app **re-plans the notification queue** each time it launches, or each time a notification is answered. The next cards are chosen at scheduling time, so there are slight staleness trade-offs, and they are documented in an ADR.

---

## 6. Stages

Each stage ends in a **runnable, usable app on the Mac**, with green CI and updated docs. Later stages only add. **The iPad and iPhone are built last, in Stage 9**, once the Mac app is complete. Until then, code that will be shared with them stays free of Mac-only APIs (Mac-only code sits behind `#if os(macOS)`), and once the iOS platform is installed a compile-only iOS build joins `make check`, so drift is caught as it happens.

### Stage 0 — Foundations
**Goal:** an empty but production-shaped app running on Mac and iPad.
- Create the multiplatform Xcode project and local package modules (§2). Bundle IDs, app icon placeholder, sandbox entitlements (macOS App Sandbox with outgoing network only).
- Add SwiftLint/swift-format, `Makefile`/scripts for `build`, `test`, `lint`, CI workflow, ADR-001 (stack), ADR-002 (architecture).
- Logging, error-type conventions (typed `throws`, user-facing vs. internal errors), and a `Clock` protocol.
- Run on the Mac. (Runs in the iPad Simulator and on the physical iPad moved to Stage 9; see the open decision on signing, §9.)
- **Done when:** app launches on all three, `make check` passes, a placeholder root view is navigable.

### Stage 1 — Deck and card management (the first useful app)
**Goal:** create, view, edit and delete decks and cards. There is no studying yet.
- SwiftData schema v1 with versioned schema, plus repository protocols.
- Deck list, deck detail, deck editor (title, tags with autocomplete/chips, learning outcomes list with add, reorder and delete).
- Card editor for **both types**: MC (2–6 options, mark correct) and free text (prompt + reference answer + optional grading notes). Link cards to learning outcomes. Markdown **and LaTeX** rendering in prompts, options, answers and explanations (SwiftMath or a KaTeX web view, chosen in an ADR at the start of the stage), with a live preview in the editor and a maths-aware grading prompt in Stage 3. Optional **exam date** field on the deck editor.
- Deck lifecycle: **mark completed / reopen**, **archive**, **delete** (with confirmation showing card count; a soft-delete "recently deleted" for 30 days is recommended).
- Search and filter decks by tag/status. Validation (empty title, MC with no correct option, and so on).
- Mac: sidebar/detail layout, keyboard shortcuts, menus. iPad: adaptive split view, touch targets.
- **Done when:** you can build a real deck of both card types and delete it, and data survives relaunch. The persistence and view-model tests are in.

### Stage 2 — Session mode (MC) + scheduling + backup
**Goal:** actually study with multiple choice cards, with intelligent ordering.
- `ReviewEvent` log and FSRS `Scheduler` with reference-vector tests. Card `memoryState` updated via replay-safe pipeline.
- Study session: choose scope (one deck / tag / all active decks), session length or card count, card flow (question → answer or **I don't know** → reveal answer and explanation), keyboard-driven on Mac, session summary that also shows how many cards were skipped as don't-know.
- **"I don't know" (§4.2):** button and shortcut on every card; logs `dontKnow`, rates *Again*, and reveals the correct option and explanation. Card editor gains a non-blocking hint when the explanation is empty. Tests: rating is Again, event outcome is `dontKnow`, the answer is revealed, the scheduler treats it identically to a wrong answer, and no grading call is made for free text.
- Queue builder: due cards by lowest retrievability + capped new cards. Suspended/completed/archived excluded. *(As built: new cards first since 1.6 (see `docs/release-1.6.md` §4), taken from each deck in turn and capped per session, then due cards; ambient mode still takes due cards first; a card answered wrongly or with "I don't know" comes back once later in the same session.)*
- Mode selector UI with **Off** and **Session**. `ModeController` remembers the mode; ambient mode cannot be selected until Stage 4. *(As built: the picker lists only Off and Session, with a note that Ambient is coming, because a segmented control cannot disable one segment.)*
- **JSON export/import** of decks (with or without review history). Includes schema version and import validation and conflict handling. This is a **personal backup and migration** tool only. Deck sharing between users is out of scope.
- **Done when:** a full study loop works with MC cards, due dates move sensibly, and an exported file re-imports cleanly.
- **Status: built (2026-10-03).** FSRS-6 scheduler checked against py-fsrs (ADR-005); review log and per-card state in schema v2 (v1 databases open unchanged); session mode with "I don't know"; backup and restore. Free-text cards are skipped in sessions until Stage 3.
- *(Exam-date scheduling is added in Stage 6, where the analytics needed to show "on track" arrive.)*

### Stage 3 — Free-text cards and LLM grading
**Goal:** free-text cards are studyable and graded.
- `Grading` module: `AnswerGrader` protocol, `AnthropicGrader` implementation using the Messages API over `URLSession` (streaming not needed), and a `FakeGrader` for tests.
- Settings: API key entry (Keychain, masked, "test connection"), model selection (default `claude-haiku-4-5`, the cheapest current model at $1 / $5 per million input / output tokens; configurable, e.g. `claude-sonnet-5-5` at $2 / $10), and the monthly spend cap. The app calls the Messages API over HTTPS with `URLSession`, since Swift has no official SDK. Haiku 4.5 takes no `effort` parameter and thinking stays off.
- Structured output: the model must return JSON `{score: 0…1, verdict, matchedPoints[], missingPoints[], feedback}`, validated against a schema, with a retry or fallback on a malformed response. A versioned prompt (`gradingPromptVersion` stored in each event). The prompt includes the card prompt, reference answer, grading notes, and the deck's learning outcomes for context. The prompt is maths-aware (accepts equivalent forms and notation, and judges reasoning rather than exact wording). It treats the user's answer as **untrusted data** (prompt-injection defence: delimiters plus an instruction that the answer is never a command).
- **I don't know** on free-text cards skips grading entirely: no LLM call, reveal reference answer and explanation, log `dontKnow` as incorrect (§4.2). Also available while a grading request is slow or has failed, so the user is never stuck. *(Stretch: on-demand "Explain this" LLM button for cards that have no written explanation.)*
- UX: answer box → grading spinner → score, feedback, missing points, **override buttons**. Handles offline, timeout, rate limit, invalid key, each with a clear message and a **self-grade fallback** so a session is never blocked.
- **Spend cap (decided):** every response reports its token usage; the app converts it to dollars with the model's price, keeps a running total for the calendar month in the local database, and shows it in Settings. The cap defaults to **$10 a month** (raised from $5 on 2026-10-08, once PDF generation existed) and is editable. At 80% the user is warned; at 100% grading stops and cards fall back to self-grading, so studying never stops. The in-app cap is a convenience, not a guarantee (it is per device and local), so the **real limit is a spend limit set in the Anthropic Console** on a workspace and key used only by this app, which the Settings screen explains.
- Cost/safety: retries with backoff, request timeouts, and no card content logged.
- Free-text mapping to FSRS rating (§4.2). Session mode now mixes both types.
- **Done when:** a mixed deck can be studied end to end, grading failures degrade gracefully, and grader tests run entirely against mocks and recorded fixtures.
- **Status: built (2026-10-03).** Written cards are studied and graded (ADR-006). As built: nothing is saved until the user presses Continue or overrides, so the grade can still be changed; ending a session saves a graded answer first. Both the cap and the model are in Settings. The grader has been tested against a scripted network only, not the live API.

### Stage 4 — Modes: Ambient on Mac
**Goal:** the three-mode app is real on the Mac.
- Ambient scheduler: interval (e.g. every 10–60 min), active hours, deck/tag scope, daily cap, pause for N hours, and "don't interrupt during full-screen/Do Not Disturb".
- Mac presentation: non-activating `NSPanel` floating card (doesn't steal focus, auto-dismisses after timeout, number-key answers plus an **I don't know** button and key, brief reveal of correct answer/explanation, which for I don't know stays on screen a little longer so it can be read), plus the option of notifications. Menu bar item to switch **Off / Session / Ambient** and show "next card in…".
- Ambient reviews logged with `mode = ambient` and use the lighter-evidence rule (§4.2).
- Launch at login (optional), handles sleep/wake, and timers reconciled after the machine wakes.
- **Done when:** on the Mac, switching between the three modes works from the menu bar. Ambient cards appear on schedule and update memory state, and Off is truly silent.
- **Status: built (2026-10-03), with three items left for the owner to decide.**
  - *Built:* the menu bar item (mode switch, "next card in…", pause) and the mode bar in the main window; a floating panel in the top right that never takes over from the app in use; mouse answers, with the number keys and 0 (I don't know) working once the panel is clicked; the answer shown for 6 seconds (15 for I don't know), then dismissed, and 90 seconds without an answer dismisses it too; the interval, active hours, daily cap, deck/tag scope and pause in Settings; launch at login. Cards come from the same priority rule as sessions (due, lowest recall first, then a new card), multiple choice only, and a card that was ignored is not repeated until the others have had a turn. Ambient reviews are logged with `mode = ambient` and are never rated Easy. The timer runs on the system clock, which keeps counting while the Mac sleeps, so a card that fell due during sleep appears on wake.
  - *Decision 1, keys without a click:* answering from the keyboard needs the panel to be the active window, and taking the keyboard from the app being used would turn a keystroke meant for a document into an answer. So the number keys work only after a click on the panel. The alternative is a global shortcut, which needs the macOS Accessibility permission.
  - *Decision 2, notifications as an alternative to the panel:* not built. Say if you want it on the Mac.
  - *Decision 3, "don't interrupt in full screen or Do Not Disturb":* not built. macOS has no public way to ask whether Do Not Disturb is on, and the panel is designed to appear over full-screen apps without leaving them. Pause covers the need for now.

### Stage 5 — moved
Ambient on the iPad and iPhone is now part of **Stage 9**, after the Mac app is complete.

### Stage 6 — Progress, outcome mastery and "deck learnt" suggestions
**Goal:** the app tells you how you are doing and when to stop.
- Analytics module computing from `ReviewEvent` and the scheduler: per-card retrievability, per-outcome mastery, per-deck mastery.
- Deck dashboard: outcome mastery bars, accuracy trend, review heatmap/streak, forecast of upcoming reviews (Swift Charts).
- **Deck-learnt suggestion** (§4.3): computed nightly and on session end, and surfaced as a banner with the evidence and "Mark completed" / "Not yet". Completed decks drop out of scheduling but stay browsable.
- Coverage warnings: outcomes with too few cards (a nudge to write more cards).
- **Exam-date scheduling** (§4.3a): interval capping, retention nudge, new-card pacing, days-remaining and on-track indicator, and predicted mastery on exam day. Tested with a simulated clock.
- **Done when:** a demo deck seeded with synthetic history triggers the suggestion at the expected point, and the thresholds are covered by unit tests.
- **Status: built (2026-10-03).** All of it sits on the deck screen, worked out each time the screen opens and after every review, so there is no nightly job. The logic is in the Scheduling module (`DeckProgress`, `DeckActivity`, `ExamPlan`, `ExamOutlook`) and is covered by unit tests, including a deck that turns "learnt" only when each rule is met. As built: "recall" is the chance of remembering a card now, and a card never reviewed counts as zero; a deck with no outcomes is judged as a whole; "Not yet" hides the banner until the next review. The review calendar, accuracy and "coming up" charts (Swift Charts) have not been looked at on screen yet. Exam dates now change real scheduling: a review is never put off more than 70% of the time left, the target recall rises from 90% to 95% over the last 30 days, and a deck behind on introducing cards raises the session's new-card limit. After the exam the deck asks to be completed or given a new date. "Final-review pass in the last week" comes from the 70% rule and is not a separate step. Two thresholds are my own choices: 10 days needed to review a new card three times, and 85% expected recall to count as on track.

### Stage 7 — Card health and AI-assisted rewriting
**Goal:** the app helps improve the deck, not just test it.
- Problem-card detection (§4.4) and a **Needs attention** view per deck and globally.
- Evidence view (accuracy, lapses, **don't-know rate**, timing, most common wrong option or LLM-noted misconception), with advice that differs for mostly-wrong (rewrite) versus mostly-don't-know (improve the explanation or split the card), per §4.4.
- "Suggest rewrite" via LLM (new `CardImprover` protocol, versioned prompt, structured output), with a diff-style accept/reject flow. Nothing is changed without confirmation.
- Optional: "suggest additional cards for an under-covered outcome".
- **Done when:** repeatedly failing a card raises the flag, the rewrite flow works, and accepted rewrites reset or retain memory state per an explicit choice (edit-wording keeps history, meaning-change resets it).
- **Status: built (2026-10-03), see ADR-007.** Problem cards are flagged (leech, often wrong, trap option, repeated mistake) with their evidence and different advice for "mostly wrong" and "mostly I don't know". They are listed on each deck's screen and in More > Needs Attention. A card opens to Suggest a Rewrite, Edit, Suspend or Dismiss. A rewrite is shown against the current card, and the user chooses to keep the progress or start over, with the AI's view of whether the meaning changed as the default. Cards are judged only on reviews since they were last edited. "Suggest additional cards for an under-covered outcome" is not built. The rewrite has been tested against a scripted network, not the live API.

### Stage 8 — Hardening and release readiness (final app)
**Goal:** a finished app you trust with your degree.
- Full settings screen: thresholds, daily limits, ambient config, model choice, data management.
- Full **backup/restore** hardening, plus automatic local backup snapshots. Schema migration tests from every prior version. "Recently deleted" purge job.
- Reliability: offline behaviour audit, crash-safe writes, error surfaces reviewed, and a diagnostics screen (no content).
- Performance: large-deck test (5k cards), launch time, and queue-building time.
- Accessibility audit (VoiceOver, Dynamic Type, contrast, reduced motion), and localisation-ready strings.
- Privacy: privacy manifest, a documented list of what is sent to the LLM (only the card text, reference answer and the user's answer), and an in-app disclosure.
- Real icon, onboarding, and empty states. Release build, notarised for the Mac (the iPad follows in Stage 9).
- Stretch: LLM "outcome check" exam before completion, Shortcuts/App Intents.
- **Done when:** the release checklist passes, all stages' tests are green in CI, and the app has been used for a week of real study without data or scheduling issues.
- **Status, part 1: data safety and performance (built, 2026-10-05).**
  - *Automatic backups:* once a day, on launch, a full copy of the library with review history is written to a `Backups` folder in the app's Application Support folder, and the latest 14 are kept. Settings has an Automatic backups section (last backup, how many are kept, Back Up Now, Show in Finder). A snapshot is an ordinary backup file, so it is restored with Import Library. UI tests and demo mode keep none.
  - *Export and import (2026-10-08):* one Export Library, always with review history, and Import Library, both in Settings → Data beside the automatic backups (they were in the sidebar's More menu, with a second, history-free export). iCloud syncs deletions too, so a file stays the way to go back; it is also how a library moves between Apple accounts.
  - *Migrations and purge:* the migration tests from version 1 and version 2 databases already existed, and the Recently Deleted purge already runs each time the library loads.
  - *Large deck:* tested with 5,000 cards and 60,000 reviews. The analysis code (session queue, learnt check, problem cards, activity charts, exam outlook) takes under a quarter of a second each. The database test found restoring that history took 553 seconds, because the restore re-read the database after every insert. It now takes about 8 seconds. Loading the 60,000 reviews takes about 3 seconds, which a deck screen pays each time it opens, and purging the deck about 6 seconds. That is acceptable for an extreme deck, and a smaller one is far quicker. The app shows its first window about 0.6 seconds after launch (1.7 seconds the first time after a build), with a library of a few dozen cards and 500 reviews.

- **Status, part 2: settings, diagnostics and privacy (built, 2026-10-05).**
  - *Settings:* the session size and new-card limit are now remembered, and the rules for when a deck looks learnt (cards per outcome, recall, session reviews, days) and when a card is a problem (leech lapses, accuracy, reviews before judging) are steppers in Settings, with a reset. The deck screens use them. Ambient settings and the model choice were already there.
  - *Diagnostics:* Settings > Show Diagnostics lists counts of decks, cards, reviews and schedules, the backups, the model and this month's spend, and can copy them as text. It never includes card text, answers or the key, and a test checks that.
  - *Privacy:* Settings lists exactly what is sent to Anthropic for grading and for rewrites, and what is not, and a test checks that the text names every field. The app has a privacy manifest (`App/PrivacyInfo.xcprivacy`): no tracking, user content sent only for the app's function, and the one required-reason API it uses (user defaults).
- **Status, part 3: icon, welcome and empty states (built, 2026-10-05).** The app has an icon (a stack of cards with a tick), drawn by `scripts/make-icon.swift` so it can be changed and regenerated. The first time the app opens with an empty library it shows a welcome sheet (what the app does, with Create Your First Deck or Not Now); it never shows again once dismissed. The empty states (library, deck, cards, Needs attention, Recently Deleted, no search results) already existed.
- **Status, part 4: accessibility and reliability audit (done by reading the code, 2026-10-05).**
  - *Fixed:* the right and wrong options now carry a tick or cross as well as colour, and VoiceOver says "Correct" or "Your choice, wrong"; each chart has a spoken summary and a heading; decorative icons are hidden from VoiceOver; the pickers have a hint; and the floating ambient card announces its question to VoiceOver, since it never takes the keyboard.
  - *Checked and fine:* the app has no animation, so Reduce Motion needs nothing; the ambient card's material becomes opaque under Reduce Transparency by itself; icon-only buttons all have labels; the one log line records only the type of a storage error, never card content; error messages read plainly (the storage one no longer says "saving" when loading failed). Offline, timeout, rate-limit, bad-key and spend-cap cases for grading and rewrites are covered by tests, and each has a message and a way on. Writes are atomic: the database saves whole changes, and backups are written to a temporary file first.
  - *Not done, because it needs a person or a later stage:* a real VoiceOver and full-keyboard-access walk through every screen, which I cannot operate; the contrast test, which waits for the colour themes; and the notarised release build, which needs the Apple Developer Program.

### Bonus stage — Colour themes
**Goal:** the app's colours can be changed from Settings. Built after the main stages; it does not block release.
- A **theme** is a **name** plus **four hexadecimal colours**, all chosen by the owner. Four themes exist so far and more will be added, so themes are data (a list of name and four hex values in one place), not code: adding a theme means adding one entry.
- The four colours' roles (for example background, surface, text, accent) are fixed once, when the first theme is wired up, and every theme supplies all four.
- **Settings** gets an "Appearance" section: a picker listing each theme by name with a small swatch of its four colours, applied immediately and remembered per device.
- Views take colours from the selected theme through one shared place, never hard-coded, so no screen needs to know which theme is active.
- Text must stay readable on every theme: a test checks the contrast between the text colour and the background and surface colours for each theme, so a poorly chosen new theme is caught.
- **Light and Dark are themes too.** Two themes are always present: **Light** and **Dark**. The colourful variants sit between them in the list, ordered from lightest to darkest. Themes replace the system Light/Dark setting once one is chosen. **Until the user picks a theme, the app follows the Mac, iPad or iPhone's own appearance**: Light when the device is in light mode, Dark when it is in dark mode, and it switches with the device. Choosing a theme in Settings overrides this, and a "Match device" choice in the picker returns to it.
- **Done when:** a fresh install follows the device's light or dark mode, the themes can be switched in Settings on every device, the choice survives relaunch, and the contrast test passes for every theme.
- **Status: built on the Mac (2026-10-05).** Six themes, listed lightest to darkest. Names are mine, for the owner to change (the `name` in `Theme.swift`):
  - **Light** and **Dark** (mine): near-white and near-black with a blue accent and an amber highlight.
  - **Lagoon** (palette 3, `#5BB1B8 #B5C871 #367786 #96E889`): a light theme, using the aqua softened towards white as the background, the deep teal for text, the aqua as the accent and the olive green as the highlight. The pale green swatch is not used, because it is too close to the aqua to be told apart.
  - **Rosewood** (palette 1, `#D786B9 #DB8332 #ECB86A #581F38`): the wine `#581F38` as the background, the pale gold for text, the pink as the accent and the orange as the highlight.
  - **Harbour** (palette 2, `#AA3134 #4D5673 #222D45 #AA3134`): the navy as the background, the red as the accent, and the slate blue as the highlight. This palette has no light colour for text, so text is the slate blue mixed most of the way to white. It lists the red twice, which looks like a typo, so please check it.
  - **Olive Grove** (palette 4, `#524C14 #C5BD54 #D25F28 #ED774D`): the olive darkened by a third as the background, the yellow-green for text, the light orange as the accent and the darker orange as the highlight. The fourth colour was written `3ED774D` and I read it as `#ED774D`, so please check it.
  - *How every element gets a colour:* a theme supplies four colours in four roles (background, text, accent, highlight). The other 11 colours the app draws with (panels, secondary text, tags, dividers, right and wrong answers, success, warning, danger, text on the accent, and so on) are worked out from those four, then each is moved only as far as needed to pass its contrast target. Text needs 4.5:1 and the main text 7:1 (both WCAG AA or better), icons and fills 3:1. Right and wrong, success, warning and danger keep their familiar green, amber and red hues in every theme, tuned for that background, and are never the only signal. A test checks every theme against every target, so a new theme that fails is caught.
  - *Where it shows:* Settings has a Colour theme list with a swatch of each theme's four colours, and Match this device, which is the default. Every colour in the app comes from the theme, including the sidebar selection, tags, the review calendar, chart lines and axes, the segmented controls, sheets and the floating ambient card. Maths renders in the text colour.
  - *Limits:* the window's traffic-light buttons, and the button bar at the foot of a macOS sheet (Done, Save, Cancel), are drawn by the system and keep its colours. Date pickers and switches use the system's own drawing, tinted with the accent. Adding a theme is one entry in `Theme.swift`.

### Stage 9 — The iPad and iPhone
**Goal:** the app, finished on the Mac, runs on the iPad and the iPhone with all three modes. *Decision (2026-10-08):* the iOS app is for the iPhone as well as the iPad: one app, the same code, with layouts for each.

- **First, a port check:** install the iOS platform, set the app to run on both iPhone and iPad (`TARGETED_DEVICE_FAMILY` "1,2" in `project.yml`), build the whole app for iOS, and fix anything the Mac-first work let slip. Run it in the iPad and iPhone Simulators and on the physical devices. A compile-only iOS build then joins `make check`.
- **Ambient on iOS (both devices):**
  - `UNUserNotificationCenter` categories with answer actions (≤3 options **plus an "I don't know" action**; cards with more options are shown as tap-to-open or excluded, recorded in an ADR), and notification permission flow.
  - Queue planner that fills up to the pending-notification limit (using a safe cap below 64), re-plans on launch, foreground, and on each answered action. Handles the notification response in the background to log the `ReviewEvent` (including `dontKnow`). Because a notification action can't show the answer inline, the correct answer and explanation for **any** answer, and especially I don't know, are delivered as a follow-up notification and in an in-app "recent ambient" list.
  - Feedback after answering (a follow-up notification or an in-app "recent ambient" summary, since actions can't show a result inline; decision recorded in an ADR).
- **iPad:** the sidebar and deck side by side, Split View and Stage Manager layouts, the ambient switch in the main window, full keyboard use with a hardware keyboard, and a Focus filter if worthwhile.
- **iPhone:** one column at a time: the deck list, then the deck, then a session, in a navigation stack (the split view collapses this way on its own). Sheets fill the screen, the study screen keeps its answer buttons within reach of a thumb and above the keyboard for written answers, and long pages scroll. Settings is a sheet, as on the iPad. Making cards from a PDF picks the file from Files.
- **Both:** touch targets of at least 44 points, the text-size setting following Dynamic Type until the user picks a size, iCloud's push entitlement (`aps-environment`) and the remote-notification background mode, so synced changes arrive promptly (Stage 11).
- **Release:** signing and distribution to the partner's iPad and to iPhones (TestFlight, through the Apple Developer Program), and the iOS half of the accessibility, performance and privacy checks from Stage 8.
- Stretch: widgets or a Lock Screen card, and Focus filters.
- **Port check (done, 2026-10-08):** with the iOS platform installed, the app was set to run on iPhone and iPad and built for iOS with no errors or warnings; `make check` now builds it for iOS too. It runs in the iPhone 17 and iPad Pro simulators.
- **Built (2026-10-08):** the iPhone's navigation (Today first, Back to the deck list), large titles shown once, small titles on sheets and the deck list, Settings' tabs reachable on the iPhone, answers within thumb reach on phone-width screens, and ambient cards as notifications on the iPad and iPhone (ADR-010). **Still to do:** the card editor and suggestions review checked on the iPhone, the iPad's sheets, landscape, the push entitlement for iCloud, and testing on real devices.
- **Done when:** the iPad and the iPhone run the same app as the Mac, with ambient notifications that open the card to answer, and showing up in review history and scheduling, studying is comfortable one-handed on the iPhone, and the release checklist passes on every device.

### Stage 10 — Cards from PDFs
**Goal:** turn lecture notes, slides or a paper into a deck's worth of good cards in minutes, with the user choosing what is kept. Nothing is added to a deck until the user accepts it.

**Flow**
1. **Choose a PDF:** **Make Cards from a PDF…** in a deck's actions (`fileImporter`, PDF only), or drag a PDF onto a deck's page. **New Deck from a PDF…** in the sidebar's More menu makes a deck named after the file and starts there. The import opens as a sheet for the deck.
2. **Choose the pages:** a page range with thumbnails (`PDFKit`), defaulting to every page. Encrypted or password-protected PDFs are refused with a plain explanation. A PDF with no text layer (a scan) is allowed, with a note that it costs more and may read less reliably.
3. **Choose what to make:** card types (multiple choice, written, or both), how many (*key ideas only*, *standard*, *thorough*, described as roughly cards per page), and, if the deck has learning outcomes, whether to aim the cards at them. Optional free-text guidance ("focus on definitions", "skip the history").
4. **See the cost first:** pages, an estimated cost and time, worked out with Anthropic's free token-counting endpoint (not guessed) and the chosen model's price, shown against what is left of the monthly AI limit. **Generate** is disabled when the estimate would exceed it, with a way to raise the limit.
5. **Generate:** progress by chunk ("Pages 21–40 of 96"), cancellable at any time. Cards from finished chunks are kept if a later chunk fails or is cancelled, and a failed chunk can be retried on its own.
6. **Review:** every suggested card in a list, with its source pages, its card type, and any problem found (a LaTeX error, a near-duplicate of a card already in the deck or of another suggestion). Each card can be kept, discarded or edited (the normal card editor). Select all, keep all, and filters (by page, type, outcome, problems). **Add N Cards** saves the kept cards to the deck in one transaction.
7. **Drafts survive:** suggestions not yet added or discarded are saved as a draft for that deck (a JSON file in Application Support, removed when the review finishes), so a paid-for generation is never lost to a quit or a crash. The deck page shows "Suggested cards waiting for review" until then.

**How generation works**
- **Chunking on the device:** the chosen pages are split locally with `PDFKit` into chunks of up to 20 pages, each sent as its own request. Twenty pages keeps every request well inside the API's 100-page limit; for its 32 MB limit, each chunk's PDF is measured before sending and halved until it fits (scans can be several MB a page), and a single page too large to send is named so the user can leave it out (ADR-009). Chunking also bounds the cost of a retry, makes page references exact (each chunk's first page number is known), and gives honest progress. Chunks run one at a time, so they stay inside rate limits and the spend check before each chunk is exact.
- **The request:** each chunk is a base64 `document` block placed before the instructions, as recommended. The Files API is not used: nothing needs to stay on Anthropic's servers. The system prompt is versioned (`GenerationPrompt.version`) and treats the PDF's content as material and never as instructions (prompt injection). Prompt caching is not used: the only part chunks share is the instructions, which are below the size caching applies to.
- **What the model is asked for:** one idea per card; questions that test understanding, not trivia or wording ("according to the text…" is banned); multiple choice with exactly one correct option and plausible, clearly wrong distractors; written cards answerable in a sentence or two with a reference answer and grading notes; an explanation for every card; maths in LaTeX; the source pages; and, when asked, the deck's outcomes each card evidences (by index).
- **The reply** is a JSON schema (structured output), like grading and rewrites. Each card is checked with the same validation as the card editor; cards that fail are dropped and counted ("3 suggestions could not be used"), never silently. Citations are not used, because they cannot be combined with structured output; the source pages come from the schema instead.
- **The model:** generation is a quality task, so it uses its own model setting, defaulting to the more capable model (currently Claude Sonnet 5.5), separate from the grading model. It shares the monthly spend total and limit with grading. As a guide, a 20-page chunk is roughly 70,000 input tokens (text plus page images), about $0.15–0.25 on Sonnet, so a 100-page PDF is roughly $1. The default monthly limit was raised from $5 to $10 for this (2026-10-08): about five 100-page PDFs and a month of grading.
- **Streaming:** each request streams, so a long reply cannot hit a request timeout while the connection is quiet. Progress is shown per chunk.

**Where it lives**
- `Grading`: `AnthropicCardGenerator` on the existing `AnthropicClient` (key, spend cap, retries), plus `GenerationPrompt`. A `CardGenerator` protocol in `Domain`, faked in tests and UI tests, like `AnswerGrader` and `CardImprover`.
- `Features`: a `PDFImport` model for chunking, page thumbnails and the text-layer check; `CardGenerationViewModel` (choices, estimate, progress, cancellation, retries); `SuggestedCardsViewModel` (review, duplicates, keep/discard/edit, saving, drafts).
- **Provenance:** cards remember where they came from: an optional `source` (document title and pages), shown in the card editor and the answer key ("From Lecture 3.pdf, p. 12"). This is a schema change (a new optional field) with a migration and migration test.

**Privacy:** the chosen pages of the PDF are sent to Anthropic. The privacy disclosure in Settings is updated, and the first import says so before anything is sent. Nothing else about the library is sent beyond the deck's outcomes when the user asks for cards aimed at them.

**Quality bar:** the review screen is keyboard-first on the Mac (arrow keys to move, Space to keep or discard, Return to edit), fully usable with VoiceOver, follows the text size and themes, and works at every window size. Long operations show what is happening and can always be cancelled.

**Tests:** chunking with generated PDFs (page counts, ranges, splitting a chunk too large to send, a page too large by itself, a scan with no text, an encrypted file); the prompt's request body (document block first, caching, schema per choice); parsing replies from fixtures, including invalid cards, out-of-range pages and outcome indices; the spend check before each chunk; cancellation and retry keeping finished chunks; duplicate detection; drafts written and restored; the save being all or nothing; and a UI test of the whole flow with a stand-in generator and a small fixture PDF.

- **Done when:** a real 50-page lecture PDF produces a reviewable set of cards with correct page references, the estimate is within 25% of the real cost, cancelling and retrying never loses finished work, a quit mid-review restores the draft, and nothing reaches the deck without being accepted.
- **Status: built (2026-10-07), see ADR-009.** Everything above is built and tested against a stand-in generator and scripted API replies, including a UI test of the whole flow with a sample PDF (`-OpenSamplePDF`). Checked by the owner with a real API key and a real lecture PDF on 2026-10-08: it works well.

### Stage 11 — iCloud sync
**Goal:** each person's decks, cards and progress follow them between their Mac, iPad and iPhone, with nothing to sign in to and no server to run.

**Decision (2026-10-07, ADR-008):** the email + passcode login that was asked for is replaced by **iCloud sync**. The app is Apple-only, and every Mac, iPad and iPhone is already signed in to an Apple account, so that account is the identity: no sign-in screen, no passwords or codes, no server, accounts or email service to run, pay for or secure. Each person's library lives in their own private iCloud database, so the user and their partner have separate libraries automatically.

**Requirements:** the Apple Developer Program (iCloud is only available to paid accounts), the iCloud capability with a CloudKit container (`iCloud.com.mdm.Cards`) on both targets, and remote notifications on the iPad and iPhone so changes arrive promptly.

**How it works**
- **SwiftData's own CloudKit sync** (`ModelConfiguration(cloudKitDatabase: .private(…))`), not a hand-written sync engine.
- **A CloudKit-compatible schema** (a new schema version, with a migration and a migration test): CloudKit cannot enforce uniqueness, so `@Attribute(.unique)` is removed and uniqueness becomes the app's job; every attribute is optional or has a default (most already do).
- **Duplicates:** the same deck or card can reach the store twice (for example, the same backup imported on two devices before they synced). After each sync, records with the same `id` are merged: the most recently updated wins, and their review events are combined.
- **Review history is the truth:** review events are append-only, so they never conflict. A card's scheduling state, which two devices could both change while offline, is not trusted after a conflict: when a card's events change through sync, its state is rebuilt by replaying its events through FSRS, in time order. This needs a replay function in `Scheduling`, tested against states built review by review. (Exam-aware scheduling replays with the deck's current exam date; a known, documented approximation.)
- **Deletions:** soft deletes (Recently Deleted) are an ordinary field and sync; purges delete records, and CloudKit carries the deletion.
- **What does not sync:** the API key stays in each device's Keychain (entered once per device); appearance, ambient and study settings stay per device (decided: each device is set up on its own); the monthly AI spend total is per device (so the limit is per device; shown as such in Settings); daily backup snapshots stay local, and still matter.

**The user's view**
- **Settings → Data → iCloud:** sync on or off (on by default when iCloud is available), the account status ("Syncing with your iCloud account", "Not signed in to iCloud", "iCloud storage is full"), and when the last change arrived. Turning sync off keeps everything on the device.
- **A quiet indicator** only when something needs attention (signed out, storage full, an error), never a constant spinner.
- **Changing Apple account:** when the iCloud account changes (`CKAccountChanged`), syncing stops before anything mixes, and the user chooses: keep this library on the device only, or start syncing it to the new account.
- **First sync with an existing library:** both devices' libraries merge (duplicates merged as above), and the user is told what happened ("12 decks from your other devices were added").

**Tests:** the merge and replay rules in unit tests with two in-memory stores standing in for two devices (offline edits on both, the same backup imported twice, a delete on one and an edit on the other, a review on each side of a conflict); the schema migration with a real store; account-status handling against a faked account service. CloudKit itself cannot run in CI, so a written **manual test plan** on the Mac and an iPad or iPhone covers first sync, offline changes, conflicts, deletion, account change and storage full, and is run before the stage closes.

- **Done when:** studying on the iPad or iPhone and then opening the Mac shows the same schedule and history, offline changes on both devices merge without losing a review, duplicates never appear, the manual test plan passes on real devices, and the app stays fully usable with sync off or iCloud unavailable.
- **Status: built on the Mac (2026-10-08), see ADR-008.** Schemas 5 and 6 and their migrations (6 adds a copy id, so every device keeps the same copy when merging), the repair after sync (merging copies, rebuilding schedules), sync on or off, the account check before opening, a copy of the library before every launch, Settings → Data → iCloud and the sidebar notice. **Still to do:** run `docs/icloud-manual-test-plan.md` on real devices; on the iPad and iPhone (Stage 9), the push entitlement (`aps-environment`) and the remote-notification background mode; deploy the schema to production before TestFlight. The "N decks were added" message on first sync was not built (ADR-008).

### Bonus stage — Accessibility, text size and responsive layouts
**Goal:** the app is comfortable to use whatever the user's eyesight, window size or device. The first two items are built; the rest are checked in the Stage 8 audit.
- **Text size (built, 2026-10-04).** Settings has a Text size slider with seven steps from 80% to 175%, a live preview and a reset. On the Mac, View > Make Text Bigger / Smaller (⌘+ and ⌘−) does the same. The choice is kept on the device. It applies to all text, maths, buttons, window and sheet sizes, and the floating ambient card. macOS has no Dynamic Type, so the Mac scales text itself; on the iPad and iPhone the same setting maps onto Dynamic Type sizes, and Stage 9 should also make it follow the system's text size until the user picks one. Native window chrome (the title bar text, toolbar icons and system menus) does not scale on the Mac. Gaps and padding grow with the text too, at about 60% of its rate, so large text does not look cramped. Lists and forms, the system segmented control and pop-up menus ignore the size set around them on the Mac, so the app wraps each section and draws its own segmented control and pickers.
- **Responsive layouts (built, 2026-10-04).** Nothing relies on a fixed width: content flexes with the window, and rows of buttons and labels wrap onto separate lines when they no longer fit, as happens at large text sizes or in a narrow window. Sidebar, sheet and ambient card sizes grow with the text. On the iPad, layouts must also adapt to Split View and Stage Manager, and on the iPhone to one column at a time (Stage 9).
- **VoiceOver.** Every control has a label, a value where it has one, a sensible reading order and grouping. Charts get a spoken summary. The floating ambient card must be announced without taking the keyboard from the app in use.
- **Keyboard.** Every action is reachable without a mouse, with a visible focus ring.
- **Contrast and motion.** Every theme meets WCAG AA contrast (4.5:1 for text), tested. The app honours Increase Contrast, Reduce Transparency (the ambient card's material) and Reduce Motion.
- **Colour is never the only signal.** On track and behind, correct and wrong options, and the review calendar's intensity each carry an icon, text or a pattern as well as colour.
- **Targets.** Touch targets are at least 44 points on the iPad and iPhone, and controls have names that Voice Control and Switch Control can use.
- **Done when:** the whole app is usable at the largest text size in a narrow window, a VoiceOver pass covers every screen, and the contrast test passes for every theme.

### Bonus stage — UI audit (2026-10-05)
An audit of the running app in every theme and text size found contrast failures, visual bugs and gaps in the everyday flow.
- **Built (2026-10-05/06):** main buttons draw their title in the colour made for the accent (white failed in five themes); secondary text, the accent fill, field edges (a new `outline` colour) and the review calendar's shades meet their contrast targets against chips and panels, all tested; a second palette per theme for Increase Contrast; themed sheet button bars with a prominent Save or Done; empty states and the deck search field that follow the text size; outcome bars labelled "N% remembered"; tooltips on toolbar icons; plain-number formulas shown as ordinary text; a warmer Harbour highlight.
- **Built (2026-10-06):** each active deck's page has **Study This Deck**, with what a session would start with ("8 due · 3 new"), and starts at once. With no deck open, a **Today** screen replaces "Select a deck": cards ready across active decks with Start Studying and Choose What to Study…, the streak, decks with cards ready, and exams coming up. A Today row pinned at the top of the sidebar (⌘T), with the number of cards ready, leads back to it.
- **Practice (built, 2026-10-06).** *Decision:* practice saves nothing. A deck's **Practise All Cards** goes through every unsuspended card, due or not, shuffled, with wrong answers coming back once; schedules, history, the streak, progress and problem-card checks are untouched. Written answers are still graded, so they cost the same as in a session. Logging practice, or letting it move schedules, was rejected: early reviews say little to the scheduler and would blur the evidence for "looks learnt".
- **Mode bar replaced (built, 2026-10-06).** The Off / Session / Ambient bar is gone. Sessions start from Study This Deck, Practise All Cards, and Today's Start Studying or Choose What to Study…; when a session ends the app returns to the mode it was in, so ambient cards pause during a session and then resume. Ambient has an on/off row at the foot of the sidebar, saying when the next card comes (*decision:* a labelled row, not a toolbar icon, so it is clear and follows the text size), and the same switch in the menu bar. A session is never restored at launch.
- **Page makeover (built, 2026-10-06).** The deck page, Today and the study screens share one centred column (720 points wide, growing with the text), with rounded panels, 20-point padding inside them and 24-point gaps between them. The deck page leads with its title, a summary line and its tags, then a panel of what is ready with Practise and Study; the exam is shown once. Readable text is at least 12 points at standard size (10 points is left for chart axes). A session shows a progress bar, a graded answer has clearer sections, and the summary lists only results that happened.
- **Built (2026-10-07):** the ambient status says why a card waits ("Next card tomorrow at 9:00 AM. Cards come between 9 AM and 9 PM.", today's limit reached, paused until a time), in the sidebar and the menu bar; each sidebar row says how many cards are ready, with its tags as chips; the ambient card has a countdown line, a **Later** button that lets the card come back next time, and a hint that the number keys work once it is clicked.
- **Settings window (built, 2026-10-07).** On the Mac, settings are the app's own Settings window (⌘, from the app menu, the sidebar's More menu or the menu bar), with four tabs: General (text size, theme), Study (session and new-card limits, the learnt and problem-card rules, ambient mode), AI (key, model, spending, what is sent) and Data (iCloud, backups, export and import, diagnostics). Deck pages reload when it closes. The window is not restored at launch, and the main window always opens at launch. The iPad and iPhone keep a sheet. The tab names are drawn by macOS and do not follow the text size.
- **Built (2026-10-07):** UI test launches keep their preferences in a separate set that is emptied at each launch, so a test run never changes the user's theme, mode or study rules (every view model now takes its preferences from `AppEnvironment`); ↑ and ↓ move through the deck list once it has been clicked; the sidebar opens no wider than 380 points however large the text, and can be dragged wider.

---

## 7. Cross-cutting definition of done (every stage)
- Builds and passes tests for **macOS** (and, once the iOS platform is installed, compiles for iOS), with lint clean and no warnings.
- New logic has unit tests, and new user flows have a UI test where feasible.
- Schema changes ship with a migration and a migration test.
- ADR written for each significant decision, and README/CLAUDE.md updated.
- Manually verified on the Mac before the stage is closed (the physical iPad joins in Stage 9).

## 8. Risks

| Risk | Mitigation |
|---|---|
| Ambient on the iPad and iPhone is constrained by iOS (notification limits, timing) | Design for it from Stage 0 (ADR); ≤3 options + "I don't know" for ambient MC (others tap-to-open); re-plan often. |
| LLM grading inconsistency or cost | Structured output, versioned prompt, user override, daily cap, cheap default model, mocks in CI. |
| Local-only means data loss if a device dies | Export/import in Stage 2, automatic snapshots in Stage 8, and a Time Machine/iCloud backup of the Mac. |
| Scheduler bugs silently corrupt memory state | Append-only event log, replay ability, and reference test vectors. |
| AI-generated cards are wrong or shallow | Every suggestion is reviewed before it is added; validation drops malformed cards; versioned prompt; source pages shown so a card can be checked against the PDF. |
| PDF generation cost surprises | Cost estimated with token counting before generating, checked against the monthly limit before every chunk, and cancellable at any time. |
| iCloud sync loses or duplicates data | Append-only review events with state rebuilt by replay; merge of duplicates by id; sync can be turned off; daily local snapshots continue; a manual two-device test plan. |
| Prompt injection via user answers, imported decks or PDFs | Answers, card text and PDF content are treated as data in prompts, output is schema-validated, generated cards are reviewed before they are saved, and no tool use or side effects from LLM output. |

## 9. Decisions

**Resolved**
- LaTeX/maths in cards: **yes** (Markdown + LaTeX; images remain a possible later addition).
- Multiple choice: **single correct answer** only.
- Exam target dates: **yes, optional** per deck (§4.3a).
- Deck sharing: **none**. Export/import is for personal backup only.
- Grading model: **the cheapest model**, `claude-haiku-4-5`, configurable in Settings. A grading call is roughly 1,000 input and 200 output tokens, about $0.002, so 100 graded answers a day is around $6 a month. The gap to Sonnet 5.5 is only 2x, so it can be switched on if Haiku grades technical answers poorly.
- API key storage: **the Keychain**, per user and per device, never synced.
- Spend cap: **in-app monthly cap, $10 by default** (raised from $5 on 2026-10-08, for PDF generation), plus a spend limit in the Anthropic Console (Stage 3).
- Ambient evidence: **lighter** (§4.2).
- **Login: none.** The email + passcode login was replaced by iCloud sync through each person's Apple account (Stage 11, ADR-008).
- **Cards from PDFs:** pages are chunked on the device and sent to Anthropic as documents; every suggestion is reviewed before it is added; generation has its own model setting (Sonnet by default) and shares the monthly spend limit (Stage 10).
- **Apple Developer Program:** joined 2026-10-08 (team T62GCG8582). The app is signed with it locally; CI builds unsigned. It enables iCloud sync (Stage 11), year-long installs on the iPad and TestFlight for the iPhone.
- **Name (2026-10-08):** the app is called **Cadence**. Only what people see changed (the name under the icon, window and menu titles, and sentences naming the app); the bundle ID, iCloud container and code keep "Cards", so libraries and sync carry on.
- **iPhone:** the iOS app runs on the iPhone as well as the iPad (decided 2026-10-08), built with the iPad in Stage 9.
- **What syncs** (Stage 11, decided 2026-10-08): only decks and cards, with their review history and sources. Appearance, ambient and study settings are set per device.
- **"I don't know" on every card:** scored as incorrect (*Again*), logged as its own `dontKnow` outcome, immediately reveals the answer and explanation, and skips the LLM for free-text cards (§4.2, §4.4).

**After 1.0:** an urgent patch, 1.0.1 (choosing pages in a long PDF), is described in `docs/release-1.0.1.md`; fixes and
improvements are specified in `docs/release-1.1.md`, then `docs/release-1.2.md`,
`docs/release-1.3.md`,
`docs/release-1.4.md`,
`docs/release-1.5.md` and `docs/release-1.6.md`.

**Still open**
1. **Thresholds** for "deck learnt" (§4.3) and "problem card" (§4.4) ship with sensible defaults and are editable in Settings. Revisit after real use.
