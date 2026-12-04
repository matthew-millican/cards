# ADR-012: Charts in card text

**Status:** accepted · 2026-12-04 (release 1.6)

**Context:** Some cards are about a trend or a shape, such as how validation loss turns while training loss falls.
A chart shows that better than words, and the AI should be able to add one when it makes cards, as it writes maths
(ADR-004).

**Decisions**
- **Written in the card's text, drawn natively.** A chart is a block in card text: a line ```` ```chart ````, the chart
  as JSON, and a line ```` ``` ````. `ChartSpec` (Domain) reads it; `ChartBlockView` draws it with Swift Charts, in the
  theme's colours and at the user's text size, on the Mac, iPad and iPhone. Being text, it needs nothing new for sync,
  backups, export or editing.
- **A small format:** `type` (line, bar or scatter), `title`, `illustrative`, `x` and `y` with labels, one to four
  `series` of `{x, y}` points (a bar chart's x may be names), and `marks` (`{axis, value, label}`), at most 100
  points. Points and marks are objects, not pairs, so the API can enforce the same shape in the card generator's
  reply (structured outputs cannot constrain a pair).
- **"Illustrative"** is shown under a chart whose numbers only show a shape, so it is not taken for data.
- **Where:** the question, the reference answer and the explanation; not options or grading notes. The editor lists
  a chart that cannot be drawn, or one where charts cannot go, under "Formatting problems".
- **Where it cannot be drawn:** a notification shows "[chart]", a list of cards "[chart: title]".
- **The card generator** returns charts in optional `question_chart` and `explanation_chart` fields of its reply,
  which the API enforces; the app writes them into the text. A chart over the limits is dropped and the card kept.
  Suggest a Rewrite is told the block format.
- **VoiceOver:** a card with a chart is read part by part; the chart gets a description (type, title, axes, series)
  and Swift Charts' own data elements.

**Not done:** images, such as figures cropped from a PDF, which need figures found reliably and images stored and
synced; other chart kinds (pie, area, histograms).
