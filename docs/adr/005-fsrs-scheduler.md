# ADR-005: FSRS-6 scheduler, ported and checked against the reference

**Status:** accepted · 2026-10-03

**Decision:** `Scheduling.FSRS` is our own port of FSRS-6 (default parameters) from the open-source reference implementation, py-fsrs. Two pure functions: `review(_:rating:at:)` returns a card's next `MemoryState`, and `retrievability(of:at:)` gives its recall probability.

**Simplifications, deliberately:**
- **No learning steps.** A card is rescheduled by whole days, at least one day ahead. A card answered wrongly in a session is shown again later in that session (the session's job), and that second review uses FSRS's same-day formulas.
- **No interval fuzzing.** Two users, so there is no clumping problem, and results are deterministic.
- **Fixed default parameters.** Personalised optimisation needs far more review history than we will have.
- **Named constants** instead of the reference's `w[0]…w[20]`, so the formulas can be read.
- Elapsed time is whole days, as in the reference, so results match it exactly.

**How it is verified:** `FSRSTests` compares every review in eight scenarios (first reviews, a streak, a lapse, a late review, same-day reviews) and ten retrievability values against output from py-fsrs at commit `9446cb0` with learning steps and fuzzing off. Changing any constant by 0.0001 makes these tests fail.

**Consequences:** card state can always be rebuilt by replaying the review log through `review`, so improving the scheduler later is safe.
