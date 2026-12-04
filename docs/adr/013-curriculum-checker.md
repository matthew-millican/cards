# ADR-013: Curriculum Checker

**Status:** accepted · 2026-12-04 (release 1.6)

**Context:** A course's revision guide lists the topics for the exam. Checking it against the decks by hand is slow,
and the AI can read both and say what is covered, what is missing and what needs more work.

**Decisions**
- **One request, not an agent.** The guide (a PDF document block, or text) and every chosen card's question and answer
  go in one streamed request, with a reply format the API enforces: a summary and the guide's topics, each covered,
  partial or missing, with the numbers of its cards and a note. The cards of several decks fit easily; seeing them all
  at once matches topics by meaning, where a search tool would miss cards worded differently and cost more. A request
  over 400,000 input tokens is refused, asking for fewer decks.
- **Cards are sent as short numbers**, mapped back to ids in the app, so the reply stays small and a number it invents
  is simply dropped. A topic left without cards counts as missing.
- **"Needs work" is worked out by the app**, not the AI: a covered or partly covered topic whose cards are less than
  60% remembered on average, by the same measure as a learning outcome (`CardRecall`). Study history is not sent, and
  the report stays current as the user studies without paying again.
- **Kept on the device, not synced:** the latest check and its guide, as files beside the suggestion drafts
  (`CurriculumChecks`), so the report reopens free and Check Again reuses the guide. One check, no history.
- **Word and PowerPoint are not read:** the API takes neither; the screen says to export them as PDF.
- **Cost first**, as when making cards: Work Out the Cost uses the free counting endpoint, then Check runs it within
  the monthly AI limit, with the model chosen for making cards.

**Not done:** batching for libraries too large for one request (ask for the topics, then send cards in batches against
them; release-1.6 item 2); acting on the report, such as studying weak topics or suggesting cards for gaps.
