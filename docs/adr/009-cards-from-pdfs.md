# ADR-009: Making cards from PDFs

**Status:** accepted · 2026-10-07

**Decision:** The user chooses a PDF and some of its pages; the app sends the pages to the Anthropic Messages API in chunks and gets back suggested cards, which the user reviews before any is added to the deck.

**How**
- **Chunks of up to 20 pages, split on the device** with PDFKit, one request each, one at a time. Twenty pages is well inside the API's limit of 100 pages a request, but page count alone does not keep a request under its other limit of 32 MB: scanned or photo-heavy pages can be several MB each, and the PDF grows by a third when encoded. So each chunk's PDF is measured before it is sent, and one larger than 23.25 MB (32 MB, less 1 MB for the rest of the request, before encoding) is halved, and halved again, until it fits. A single page too large to send by itself is named, so the user can choose pages without it. If Anthropic still refuses a request as too large (413), the user is told that, not that the request was refused.
- The chunks make page references exact (each chunk's first page is known, and the model counts the excerpt's pages from 1), bound the cost of a retry, give honest progress, and let the spend limit be checked before every chunk.
- **The PDF goes as a base64 `document` block** before the instructions, as Anthropic recommends. The Files API is not used, since nothing needs to stay on Anthropic's servers. Prompt caching is not used: chunks share only the instructions, which are below the size caching applies to.
- **The reply is streamed** so a long reply cannot time out on a quiet connection, and read as JSON in a strict schema (structured output). Citations were not used: they cannot be combined with structured output, and the schema carries the pages instead.
- **Every suggestion is validated like a card typed in the editor.** Invalid ones are counted and reported, never dropped silently. Page numbers outside the chunk are held to it, and outcome positions that do not exist are dropped.
- **The cost is estimated first** with Anthropic's free token-counting endpoint, plus about 300 output tokens per expected card, and compared with what is left of the monthly limit. Making cards is disabled when the estimate does not fit.
- **Generation has its own model setting**, defaulting to Sonnet, because choosing what is worth learning and writing good distractors is a quality task. It shares the monthly spend limit with grading and rewrites.

**Nothing is added unreviewed**
- Suggestions go into a **draft per deck**, a JSON file in Application Support written after every chunk and every change, so a quit or a crash never loses a generation that was paid for. Stop finishes the chunk being read, so cards already paid for are kept. Stopping or a failure keeps finished chunks and notes the pages left, which can be retried while the PDF is open; a later import starts without them, since they belong to the earlier PDF. A deck's draft goes when the deck is deleted for good (checked at launch). A reply that fails part way still counts the tokens it used towards the monthly limit.
- The review shows each suggestion's answer, kind, source pages, outcomes, and warnings: a near-duplicate of a card in the deck or of another suggestion (by shared words, ignoring short ones), and LaTeX that cannot be drawn. The user keeps, discards or edits each one.
- **Add N Cards** saves the kept cards in one transaction (`CardRepository.saveAll`): all of them or none.

**Provenance:** cards remember their document and pages (`CardSource`), kept in a new `CardSourceRecord` table (schema v4), so no existing record changed. The source is shown in the card editor, after answering, and on the deck's card list, and travels in backups.

**Privacy:** the chosen pages and the file's name are sent, twice (to count, then to make cards), with the deck's learning outcomes when cards are aimed at them. Settings and the import sheet say so.

**Not done:** dropping a PDF on the Today screen, which would need a choice of deck first.
