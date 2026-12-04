# Cadence 1.6 — fixes and improvements

The release after 1.5. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Charts in cards

**Status:** planned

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
   "series": [{"name": "Training", "points": [[1, 2.1], [5, 0.9], [10, 0.3]]},
              {"name": "Validation", "points": [[1, 2.2], [5, 1.1], [10, 1.4]]}],
   "marks": [{"x": 5, "label": "Overfitting starts"}]}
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

**Docs:** ADR-004 (card text rendering) is extended, or a new ADR records the chart format and why not images.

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
