# Cadence 1.1 — fixes and improvements

The first release after 1.0 (the first TestFlight build). A set of small, independent changes, each built, tested and
reviewed on its own, in the order listed. The same rules apply as in `implementation-guideline.md`: plain code, behind
protocols where it touches the outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Know whether the API key still works

**Status:** planned

**Problem.** A key is checked with Anthropic only when it is saved. If it later stops working (revoked or deleted in
the Anthropic Console, or its workspace disabled), the app finds out only when an AI feature next uses it: grading a
written answer, rewriting a card or making cards from a PDF fails with *"Your API key was not accepted. Check it in
Settings."* Settings → AI meanwhile still says *"A key is saved on this device"*, as if all were well.

**What changes**
- **Settings → AI checks the key when it opens**, with the same check used when saving it (Anthropic's model list,
  which costs nothing and generates nothing). It checks at most once per opening, and not while a key is being
  typed.
- **A rejection is remembered when it happens.** Any request answered with "not accepted" (HTTP 401 or 403) records
  that the saved key was rejected, and when. A later request that succeeds, or saving a new key, clears it. It is kept
  on the device with the other AI settings, never in the key's Keychain item and never synced.
- **Settings shows one of these** in place of today's single line:

  | State | Shown |
  |---|---|
  | No key | "No key saved" (as now) |
  | Checking | "Checking the key…" |
  | Works | "Key works" (with a tick) |
  | Rejected | "This key is no longer accepted. Paste a new one, or check it in the Anthropic Console." (as a warning) |
  | Could not check | "Could not check the key just now (offline, or Anthropic is busy)." (no warning: the key may be fine) |

- **The AI features say so up front.** While the saved key is known to be rejected, grading falls back to self-grading
  at once with the reason, and *Make Cards* and *Suggest a Rewrite* show the reason instead of starting a request that
  will fail.
- **Billing problems stay separate.** A refusal for credit or spend limits (HTTP 402, or 400 with a billing reason)
  keeps its own message and does not mark the key as rejected.

**Not doing:** checking the key in the background on a timer, or on launch. Settings and the moment of use are
enough, and nothing is sent to Anthropic without the user doing something that needs it.

**Tests**
- The status for each answer to the check: accepted, rejected (401 and 403), offline, timed out, server error.
- A rejection during grading is remembered; a later success and saving a new key each clear it.
- A billing refusal does not mark the key as rejected.
- Opening Settings with no key makes no request.

**Done when:** revoking the key in the Anthropic Console and opening Settings shows it is no longer accepted, without
first trying an AI feature; and the AI features say the key is rejected instead of failing request by request.
