# ADR-006: Grading written answers with the Anthropic API

**Status:** accepted · 2026-10-03

**Decision:** `Grading.AnthropicGrader` sends each written answer to the Anthropic Messages API over plain HTTPS (`URLSession`; Swift has no official SDK) and gets back a validated JSON grade. The app talks to Anthropic directly with the user's own API key; there is no server of ours.

**How it works**
- **Model:** `claude-haiku-4-5` by default, the cheapest current model ($1 / $5 per million input / output tokens), or `claude-sonnet-5-5` ($2 / $10), chosen in Settings. Only models known to support structured output are offered. A grade costs about $0.002.
- **Structured output:** `output_config.format` with a JSON schema returns `score`, `feedback`, `matched_points` and `missing_points`. The schema cannot limit the score to 0...1, so the grader checks it, and any reply that is cut short, refused or malformed is an `unusableResponse`.
- **Prompt injection:** the question, reference answer, notes, outcomes and the student's answer travel as fields of one JSON object, so the answer cannot close a delimiter or pose as an instruction. The system prompt also says to treat them as material to grade. The prompt carries a version number stored with every grade.
- **Failures:** rate limits, server errors and timeouts are retried twice with a short wait. Everything else fails at once with a readable message, and the study flow lets the user try again or judge their own answer, so a session is never blocked.
- **User in control:** the user can accept the grade or, when it is Good or better, mark the answer wrong (I got this wrong); a low grade cannot be raised (since 1.2). A review is saved only when they choose.
- **Key:** kept in the Keychain on this device only (never synced), checked against Anthropic (a free request) before it is saved, and never logged. Nothing about an answer is logged either.

**Spend control, in two layers**
1. A monthly cap (default $5; raised to $10 on 2026-10-08, once PDF generation shared it) counted on the device from the token usage in each reply, with the model's price. At the cap, grading stops and the user self-grades.
2. The real limit is one the user sets in the Anthropic Console on a key made for this app. The in-app total is per device and can be bypassed; the Console limit cannot.

**Verified how:** the grader is tested against a scripted network (request shape, retries, each failure, the cap, injection). It has **not** been run against the live API, which needs a key; the first real use is the live check.
