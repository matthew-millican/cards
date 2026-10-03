# ADR-007: Problem cards and AI rewrite suggestions

**Status:** accepted · 2026-10-03

**Decision:** The app flags cards that keep being answered badly, shows the evidence, and can ask the AI for a better version. Nothing changes without the user accepting it.

**Detecting problem cards** (`Scheduling.CardHealth`, pure and unit tested)
- A card is flagged for any of: a **leech** (4 lapses, a lapse being an Again after an answer that was not Again), **often wrong** (under 50% right over the last 10 reviews, once it has 5), a **trap option** (one wrong option is at least 3 of the recent wrong choices and 60% of them), or a **repeated mistake** (the grader notes the same missed point 3 times in the recent reviews).
- Only reviews since the card was last edited count. A reworded card is judged on how it does afterwards, so a fresh rewrite is not flagged straight away from answers to the old wording. A side effect is that editing for any reason, including a typo, clears the old evidence.
- Advice differs by cause: mostly wrong answers suggest rewording, mostly "I don't know" suggests a better explanation or splitting the card, and a trap option suggests checking that option.
- "Dismiss" hides a card until it is reviewed again. It is kept on the device, like the "Not yet" for a deck that looks learnt.

**Rewrite suggestions** (`Grading.AnthropicCardImprover`)
- The Anthropic plumbing (key, spend cap, retries, structured output) moved out of the grader into one `AnthropicClient`, so grading and rewriting share it and one monthly spend total.
- The card, its outcomes and the evidence travel as JSON fields, as for grading, and the reply is a JSON schema that differs by card kind. A reply that is not a valid card of the same kind is unusable.
- Multiple-choice options keep their identity by position, so earlier answers still point at the option they meant.
- The model also says whether the **meaning** changed. The user then chooses, with that as the default: **keep** the card's progress (only the wording changed) or **start over** (the schedule is forgotten and the card is studied as new; its review history is kept). The choice is explicit and the user can overrule the AI.

**Not built:** suggesting extra cards for a weakly covered outcome (listed as optional in the guideline).

**Verified how:** against a scripted network and a fake improver, not the live API.
