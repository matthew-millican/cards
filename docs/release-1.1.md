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

---

## 2. Draw the common LaTeX commands the renderer lacks

**Status:** planned

**Problem.** Card maths is drawn by SwiftMath (ADR-004), which does not know some everyday LaTeX commands. A formula
using any of them is not drawn at all: `$P(E_1),\dots,P(E_n)$` fails because of `\dots`, and `\dfrac` has turned up
in real cards too. The card editor lists such formulas under "LaTeX problems", but that is easy to miss, and cards
made from PDFs use these commands too, since the AI writes ordinary LaTeX.

**Commands found missing** (checked against SwiftMath 1.7.3), and what each is drawn as instead:

| Written | Drawn as | Note |
|---|---|---|
| `\dots`, `\dotsc` | `\ldots` | dots on the line, as in a list |
| `\dotsb`, `\dotsm` | `\cdots` | centred dots, between operators |
| `\implies` | `\Rightarrow` | |
| `\varnothing` | `\emptyset` | a slightly different glyph |
| `\dfrac`, `\tfrac` | `\frac` | display and text sizes are not distinguished |
| `\boldsymbol{…}` | `\mathbf{…}` | upright bold, where LaTeX keeps letters italic |
| `\operatorname{…}` | `\mathrm{…}` | operator spacing is approximate |
| `\lvert`, `\rvert` | `|` | |
| `\lVert`, `\rVert` | `\|` | |

**What changes**
- **The rendering code swaps these commands** for the ones in the table, just before drawing, so cards are drawn as
  written without anyone editing them. The card's text is never changed: export, sync and editing keep exactly what
  was typed.
- A command is swapped only as a whole word (`\dots` but not `\dotsxyz`), and only inside maths.
- The "LaTeX problems" check draws formulas the same way, so it no longer flags these commands.
- **The card generator's prompt** asks for LaTeX the app can draw, naming the table above, as a second line of
  defence. Its version (`GenerationPrompt.version`) goes up.

**Not doing:** adding commands to SwiftMath itself, or a general LaTeX-to-LaTeX translator. The table is kept short
and grows when a missing command turns up in real cards.

**Tests**
- Each command in the table draws, and draws the same as its stand-in.
- A longer command sharing a prefix (`\dotsx`, `\impliesto`) is left alone, and text outside maths is untouched.
- The "LaTeX problems" check passes for each command in the table.
- The card's stored text is unchanged after it is drawn.

**Done when:** the card in the problem above draws its formula, and none of the commands in the table appears under
"LaTeX problems".

---

## 3. Removing a learning outcome crashes on the Mac

**Status:** planned

**Problem.** In the deck editor, clicking the minus button beside a learning outcome crashes Cadence on the Mac.
Reported from the 1.0 TestFlight build; it did not happen in the iPhone simulator.

**Cause (confirmed by the 1.0 crash report from TestFlight).** Each outcome's text field is bound into the list of
outcomes by its position (`ForEach($model.draft.outcomes)`). When an outcome is removed while its field is being
edited, the Mac's text field (`SystemTextField`) reads its value once more through that binding as the window
redraws, at a position that no longer exists, and Swift stops the app: "index out of range" in
`Array._checkSubscript`, reached from `Binding.subscript` and `TextField.state`. iOS does not read the field again
that way, which is why only the Mac crashes. **The card editor's answer options use the same pattern**
(`ForEach(Array($model.options.enumerated()))` with a minus button) and are expected to crash the same way.

**What changes**
- The outcome and option fields are bound by id instead of position: each field reads and writes the item with its
  id, and a write for an item that has gone is ignored. Removing an item while its field is being edited is then
  safe on every platform.
- Check the answer options on the Mac before and after the change, since they are expected to crash too.

**Tests**
- The view models: removing an outcome or option and then writing to it changes nothing and does not stop the app.
- A UI test on the Mac: add an outcome, type in it, and remove it while it is being edited; the same for an answer
  option. Both leave the editor open with the item gone.

**Done when:** outcomes and answer options can be removed on the Mac while being edited, with no crash, and the
crash no longer appears in the Organizer for builds after the fix.
