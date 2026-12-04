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

**Status:** built (2026-12-04). Choosing a guide from Files, the cost, the check, the report, a topic's cards and Check
Again checked in the iPhone simulator with the demo stand-in checker (`-DemoData -OpenCurriculumChecker`); the Mac
built and tested, not looked at; not yet run against the real API. A new check is started from the report's first
section, so the action bar keeps to Close and Check Again and fits on an iPhone (ADR-013).

**Idea.** A course's exam revision guide lists every topic to be comfortable with. Checking it against the decks by
hand is slow. Upload the guide, choose decks, and have the AI say what is covered, what is missed, and what needs more
work. Proposed by the owner (2026-12-04).

**Decisions (2026-12-04)**
- The **latest check is kept** on the device, to reopen without paying again, and can be run again.
- **A report, no actions yet:** it says what is missing and what needs work; acting on it is up to the user. Studying
  just the weak topics, or suggesting cards for the gaps, may follow later.

**Where it is**
- In the deck library's More menu, on the Mac, iPad and iPhone: **Curriculum Checker…**, a sheet of that name, which
  opens on the latest check if there is one (with **Check Again**, and **Check Another Guide or Decks…** in the report), or starts a new one. The name is
  the owner's (2026-12-04).

**Starting a check**
- **The guide:** a PDF, or a plain-text or Markdown file, chosen from Files. Word and PowerPoint are not read: the API
  takes neither, and iOS cannot open them; the screen says to export them as PDF, which both do. A PDF is limited as
  when making cards (the API's size and page limits); a longer one is refused with that reason.
- **The decks:** a list of the active decks to tick, all ticked at first. At least one.
- **Cost first:** **Work Out the Cost** counts the request with the API's free counting, then **Check** runs it, as
  when making cards; the monthly AI limit applies. If the cards are too many to send in one request, it says so and
  asks for fewer decks.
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
  or last answered wrongly, count as 0%; 1.1 item 5). It costs nothing and is the same on every device.

**The report**
- The date, the guide's name, the decks checked, and the summary at the top.
- The topics grouped: **Missing**, **Partly covered**, **Needs work**, **Covered**, each group with its count; each
  topic with its note and how many cards cover it, and how well they are remembered.
- Selecting a topic lists its cards; selecting a card opens it in the card editor.
- Card numbers the reply names that do not exist are ignored; a topic left with no cards counts as missing.
- A note at the foot: the check is the AI's reading of the guide and the cards, and can be wrong.

**Kept on the device**
- The latest check, as a file with the app's other data (like suggestion drafts), not synced: the guide's name, the
  decks, the date, the summary and topics, and the card ids. Cards deleted since are left out when it is reopened.
- **Check Again** runs it again with the same guide and decks; the guide is kept with the check for that, and removed
  when a new check replaces it.

**Privacy**
- This sends card text to Anthropic, which until now only grading and rewrites did. The privacy note in Settings → AI
  says so, and the check's screen says what is sent before the first check.

**Not doing:** Word and PowerPoint files; a history of checks; studying weak topics or suggesting cards for gaps (later).
Nor an agentic check, where the AI searches the cards with a tool: the cards of several decks fit easily in one
request, and seeing them all at once matches topics by meaning, where a search would miss cards worded differently,
cost more and take longer (decided 2026-12-04).

**If the cards ever outgrow one request:** rather than refusing, check in two steps: ask for the guide's topics, then
send the cards in batches against that fixed list (the guide cached between them), and merge the answers in the app.
Not built until it is needed.

**Tests**
- The request: the guide first, then each deck with its outcomes and numbered cards, as JSON values; no explanations.
- A reply becomes topics with their cards; unknown card numbers are dropped; a topic with no cards left is missing.
- Needs work: a covered topic whose cards average under 60% needs work, over it does not; failed and new cards count
  as 0%.
- The latest check is saved and reopened, without cards deleted since; Check Again sends the same guide and decks.
- Refused with a reason: no deck ticked, a file that is not a PDF or text, a PDF over the limits, too many cards.
- The cost is worked out before checking, and the monthly limit stops a check that would go over.
- Manual, on the Mac and the iPhone (a few cents of API credit): the user's own revision guide against their decks.

**Done when:** the Curriculum Checker checks a revision guide against chosen decks on every device, the report shows what is
covered, partly covered, missing and needs work with the cards behind each, and the latest check can be reopened.

---

## 3. Your answer, after grading

**Status:** built (2026-12-04). Checked in the iPhone simulator with the stand-in grader; the Mac built, not looked at.

Once a written answer is graded, the screen showed the grade, the feedback, the reference answer and the explanation,
but not what the user wrote, so there was nothing to compare against. A "Your answer" disclosure now sits below the
explanation, closed so it does not push Continue further down, and opens to show the answer as written (Markdown and
maths rendered). When grading fails, it starts open, as judging the answer yourself means reading it again.

**Done when:** a graded or ungraded written answer can be read again on its review screen, on every device.
