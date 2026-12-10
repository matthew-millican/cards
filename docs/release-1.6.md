# Cadence 1.6 — fixes and improvements

The release after 1.5. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Charts in cards

**Status:** built (2026-12-04). Line and bar charts checked in the iPhone simulator; the Mac built and tested, not looked at. Points and marks are objects, `{"x": 1, "y": 2}` and `{"axis": "x", "value": 5, "label": "…"}`, not pairs, so the API can enforce the same shape in the generator's reply (ADR-012). The demo data has a "Machine learning" deck with two chart cards.

**Idea.** Some questions are about a trend: why validation loss rises while training loss falls, how a distribution
changes with a parameter. A chart says that better than words, and the AI should be able to draw one when it makes
cards, as it writes maths. Proposed by the owner (2026-12-04).

**Decision (2026-12-04).** A chart is written in the card's text as a small description, and the app draws it
natively, as it does LaTeX (ADR-004). Not images: cropping figures from PDFs needs figures found reliably and images
stored and synced, a much larger change, left for later.

**How a chart is written**
- A fenced block in card text, beside Markdown and LaTeX:

  ````
  ```chart
  {"type": "line", "title": "Training and validation loss", "illustrative": true,
   "x": {"label": "Epoch"}, "y": {"label": "Loss"},
   "series": [{"name": "Training", "points": [{"x": 1, "y": 2.1}, {"x": 10, "y": 0.3}]},
              {"name": "Validation", "points": [{"x": 1, "y": 2.2}, {"x": 10, "y": 1.4}]}],
   "marks": [{"axis": "x", "value": 5, "label": "Overfitting starts"}]}
  ```
  ````

- **Fields:** `type` (`line`, `bar` or `scatter`); `title` (optional); `x` and `y`, each with a `label`; `series`, one
  to four, each with a `name` and its `points` (numbers; for a bar chart the x values may be category names);
  `marks` (optional), each a vertical line at an `x` or a horizontal one at a `y`, with a `label`; `illustrative`
  (optional, default false).
- **Limits:** at most 4 series and 100 points in all, so a chart stays readable on a phone.
- It is plain text, so sync, backups, export and editing are unchanged, and a chart can be fixed by hand.

**How it is drawn**
- With **Swift Charts**, on the Mac, iPad and iPhone: lines, bars or points, the title above, axis labels, a legend
  when there is more than one series, and the marks as rule lines with their labels.
- In the theme's colours and at the user's text size, like the rest of the card; the width of the card, at a fixed
  aspect ratio that grows with the text size.
- **"Illustrative"** under the chart when `illustrative` is true: the shape matters, not the numbers, and it must
  never be mistaken for data from the document.
- **VoiceOver** reads the chart's title and type and its series, and Swift Charts' audio graph lets the trend be heard.
- Where charts are allowed: the question, the explanation and the reference answer. Not in answer options, where a
  chart would be too small to choose between, nor in grading notes.

**When it cannot be drawn**
- A block that is not valid JSON, or breaks the format or limits, is shown as "Chart can't be drawn" in the card, and
  the editor lists the reason under the formatting problems (the "LaTeX problems" section, renamed "Formatting
  problems"), as for LaTeX.
- The editor's preview draws charts as they are typed.

**Elsewhere in the app**
- **Ambient notifications** cannot draw charts: the notification shows "[chart]" in its place; tapping it opens the
  card, which draws it. The Mac's ambient card draws it.
- **The deck's card list** shows "[chart: title]" in a row, rather than a chart squeezed into a line.
- **Grading** a written answer sends the card's text as now; the grader reads the chart's description.

**The AI**
- **Making cards from a PDF:** the reply format, which the API enforces, gains an optional `chart` for the question
  and one for the explanation, each with the chart's fields as above. The app writes a chart it receives into the
  card's text as a chart block, so the AI never writes chart JSON inside a string, where a stray quote would break
  it, and the structure is guaranteed. A chart that breaks the limits is left out, and the card kept without it.
- The generator's instructions say when to use one: only when a trend or shape is what the card is about; one chart
  a card at most; marked `illustrative` unless the numbers come from the document; never in options.
  `GenerationPrompt.version` goes up.
- Suggest a Rewrite is told the same, so it keeps a card's chart, or adds one where it helps.

**Docs:** ADR-012 records the chart format and why not images.

**Tests**
- The format: a valid chart of each type parses; missing fields, a wrong type, too many series or points, bad JSON
  and a chart in an option are each refused with a reason.
- The editor lists a chart's problem under formatting problems, and none for a valid one.
- Card text with a chart and maths together splits into the right parts.
- Notification text and the card list show "[chart]" and "[chart: title]".
- A chart in the generator's reply becomes a chart block in the question or explanation; one over the limits is
  dropped and the card kept.
- The generator's and rewriter's instructions describe the format, and their versions went up.
- Manual, on the Mac and the iPhone: a line, bar and scatter chart in a question and an explanation, at the standard
  and largest text sizes, in a light and a dark theme, with VoiceOver; and cards made from a document with a trend in
  it (a few cents of API credit).

**Done when:** a card can hold a line, bar or scatter chart that draws natively on every device, the AI adds one when
a trend is the point, and a broken chart is caught in the editor.

---

## 2. Curriculum Checker: is everything in the revision guide covered?

**Status:** reworked (2026-12-05), after a first version built 2026-12-04 as a sheet that kept only the latest check.
The owner found a sheet the wrong home for something to come back to, and wanted every check kept, synced, with
statistics in the report, on the Mac and iPad only.

**Idea.** A course's exam revision guide lists every topic to be comfortable with. Checking it against the decks by
hand is slow. Upload the guide, choose decks, and have the AI say what is covered, what is missed, and what needs more
work. Proposed by the owner (2026-12-04).

**Decisions**
- **Every check is kept and synced** through iCloud with the library, guides included, so the Mac and iPad show the
  same history (2026-12-05; the first version kept only the latest check, on the device).
- **The Mac and iPad only** (2026-12-05): a guide and a report of many topics want a large screen. The iPhone does not
  show it.
- **A report, no actions yet:** it says what is missing and what needs work; acting on it is up to the user. Studying
  just the weak topics, or suggesting cards for gaps, may follow later.
- **Statistics, not a graph of topics and cards** (2026-12-05): a node-and-line graph of dozens of topics and hundreds
  of cards would be a tangle, unreadable to VoiceOver and not something Swift Charts draws. Bars say the same plainly.

**Where it is**
- A **Decks | Curriculum** switch at the top of the sidebar. Curriculum lists the checks, newest first, as the deck
  list does decks: the guide's name, the date, and how many topics are covered ("18 of 24 topics covered"). Selecting
  one opens its report as a page, as a deck opens its page. **New Check** (+) opens the setup in a sheet, as New Deck
  does.
- A check is deleted from its row (right-click, or swipe on the iPad), after confirming. Its guide goes with it unless
  another check uses it.

**Starting a check** (the New Check sheet)
- **The guide:** a PDF, or a plain-text or Markdown file, chosen from Files. Word and PowerPoint are not read: the API
  takes neither; the page says to export them as PDF, which both do. A PDF is limited as when making cards (the API's
  size and page limits); a longer one is refused with that reason.
- **The decks:** the active decks to tick, all ticked at first. At least one. Choosing tags ticks just the decks with
  any of them; choosing none ticks every deck again.
- **Cost first:** **Work Out the Cost** counts the request with the API's free counting, then **Check** runs it, as
  when making cards; the monthly AI limit applies. If the cards are too many to send in one request, it says so and
  asks for fewer decks.
- When the check is done, the sheet closes and its report opens, at the top of the list.
- It uses the model chosen for making cards (Sonnet by default).

**What is sent** (as JSON values, so nothing in them can pass for an instruction)
- The guide.
- For each chosen deck: its title and learning outcomes; and for each card, a short number for it, its question, and
  its answer (the correct option, or the reference answer). Explanations are not sent, to keep the request small.
- Nothing about how well cards are remembered: the app works that out itself (below).

**What comes back** (a reply format the API enforces)
- A **summary**: two or three sentences on how well the decks cover the guide.
- The guide's **topics**, in the guide's order, each with: its title (and section, where the guide has them); whether
  it is **covered**, **partly covered** or **missing** from the cards; the numbers of the cards that cover it; and a
  one-sentence **note**, such as what part of a partly covered topic has no cards.

**Needs work, worked out by the app**
- A covered or partly covered topic **needs work** when its cards are not well remembered: their average chance of
  being recalled now is under 60%, by the same measure as a learning outcome's "% remembered" (cards never reviewed,
  or last answered wrongly, count as 0%; 1.1 item 5). It costs nothing, is the same on every device, and stays
  current as the user studies.

**The report** (a page)
- The guide's name as the title; the date and the decks checked (as a count, listed on request when there are
  several); the summary.
- **Coverage:** a bar for all topics, split into Missing, Partly covered, Needs work and Covered, with a bar for each of
  the guide's sections under it when it has more than one, so a weak part of the syllabus stands out. Sections are
  named without the guide's numbering ("2.1 Models" is "Models").
- **Remembered:** each topic with cards, weakest first, by how well its cards are remembered, with a line at 60%.
- **Over time:** when the same guide (by name) has been checked before, its covered, partly covered and missing
  topics at each check, so the effect of new cards shows.
- The topics grouped: **Missing**, **Partly covered**, **Needs work**, **Covered**, each group with its count; each
  topic with its note, how many cards cover it and how well they are remembered. Selecting a topic lists its cards;
  selecting a card opens it in the card editor.
- **Check Again** (toolbar) opens the New Check sheet with the same guide and decks, as they are now, and works out its cost.
  The old check is kept.
- Card numbers the reply names that do not exist are ignored; a topic left with no cards counts as missing. Cards
  deleted since are left out.
- A note at the foot: the check is the AI's reading of the guide and the cards, and can be wrong.
- Charts are in the theme's colours, with a symbol beside each group so colour is not the only cue, and VoiceOver reads
  each chart as a summary ("4 missing, 3 partly covered, …").

**Kept in the library** (schema version 8)
- A check: its date, the guide's name, the decks, the summary and the topics with their card ids.
- A guide, apart from its checks, so Check Again shares it rather than storing the PDF again. Large guides sync as
  iCloud assets.
- Both sync like decks; copies that arrive twice are merged (`SyncRepairer`). They are not in backups, which hold the
  decks, cards and study history; a report can be made again from those.
- The first version's file (on the device) is not carried over: it only ever held one test check.
- **Before the TestFlight build:** deploy the iCloud schema (Schema → Deploy Schema Changes), as for any schema
  change.

**Privacy**
- This sends card text to Anthropic, which until now only grading and rewrites did. The privacy note in Settings → AI
  says so, and the New Check sheet says what is sent.

**Not doing:** Word and PowerPoint files; the iPhone; a graph of topics and cards (above); studying weak topics or
suggesting cards for gaps (later). Nor an agentic check, where the AI searches the cards with a tool: the cards of
several decks fit easily in one request, and seeing them all at once matches topics by meaning, where a search would
miss cards worded differently, cost more and take longer (decided 2026-12-04).

**If the cards ever outgrow one request:** rather than refusing, check in two steps: ask for the guide's topics, then
send the cards in batches against that fixed list (the guide cached between them), and merge the answers in the app.
Not built until it is needed.

**Tests**
- The request: the guide first, then each deck with its outcomes and numbered cards, as JSON values; no explanations.
- A reply becomes topics with their cards; unknown card numbers are dropped; a topic with no cards left is missing.
- Needs work: a covered topic whose cards average under 60% needs work, over it does not; failed and new cards count
  as 0%.
- Choosing tags ticks the decks with any of them.
- Checks are kept newest first; Check Again sends the same guide and decks and shares the guide; deleting a check
  keeps a guide another check uses; copies from a sync are merged; a version 7 library upgrades.
- The coverage by section and the history of a guide add up.
- Refused with a reason: no deck ticked, a file that is not a PDF or text, a PDF over the limits, too many cards.
- The cost is worked out before checking, and the monthly limit stops a check that would go over.
- Manual, on the Mac and the iPad (a few cents of API credit): the user's own revision guide against their decks;
  the report on the other device after syncing.

**Done when:** on the Mac and iPad, the Curriculum view lists every check, synced; a new check runs from a sheet,
like a new deck; the report shows coverage by section, how well topics are remembered and progress over time, with the cards
behind each topic.

---

## 3. Your answer, after grading

**Status:** built (2026-12-04). Checked in the iPhone simulator with the stand-in grader; the Mac built, not looked at.

Once a written answer is graded, the screen showed the grade, the feedback, the reference answer and the explanation,
but not what the user wrote, so there was nothing to compare against. A "Your answer" disclosure now sits below the
explanation, closed so it does not push Continue further down, and opens to show the answer as written (Markdown and
maths rendered). When grading fails, it starts open, as judging the answer yourself means reading it again.

**Done when:** a graded or ungraded written answer can be read again on its review screen, on every device.

---

## 4. Cards not yet seen before cards that are due

**Status:** built (2026-12-10).

A deck part-way through, with cards not yet seen, started each session with the cards that were due again, so the
unseen ones waited until the reviews were done. A study session now takes the new cards first (still up to the
new-card limit, 10 by default, and from each deck in turn), then the due cards, least likely to be remembered first.
The session size (20 by default) applies to the whole queue, so with the defaults a session still has room for at
least 10 due cards; those it leaves out stay due for the next one. Ambient mode keeps due cards first, as it has no
daily new-card limit and would otherwise show only new cards.

**Tests**
- Asked for, new cards come before due cards, up to the new-card limit, and the session size leaves out the last due
  cards.
- A session shows a card not yet seen before one that is due.

**Done when:** on every device, a study session shows a deck's unseen cards before its due ones.
