# Cadence 1.2 — fixes and improvements

The release after 1.1. A set of small, independent changes, each built, tested and reviewed on its own, in the order
listed. The same rules apply as in `implementation-guideline.md`: plain code, behind protocols where it touches the
outside world, `make check` green, and docs and ADRs kept up to date.

Each item has a status: *planned*, *built* (with the date) or *dropped* (with the reason).

---

## 1. Remove "I actually knew this"

**Status:** planned

**Problem.** After a written answer is graded by AI, a grade below Good offers **I actually knew this**, which records
the card as Good whatever the grade said. The owner does not want it (decided 2026-10-10).

**What changes**
- The button is removed from the graded-answer screen (`WrittenAnswerViews.swift`). A low grade is accepted with
  **Continue** only.
- **"I got this wrong" stays,** on a grade of Good or better, so a generous grade can still be corrected downwards.
- `StudySessionViewModel.override(knewIt:)` only ever marks an answer wrong, so it becomes `markWrong()`, recording
  *Again* with the review marked as overridden, as now.
- Reviews already saved with an "I knew it" override are kept as they are; the `overridden` flag stays in the data,
  since "I got this wrong" still uses it.
- The guideline (§ on grading) and ADR-006 say the user can only mark a graded answer wrong, not raise it.

**Not changing:** self-grading when AI grading fails (I got it / Partly / I got it wrong).

**Tests**
- A low grade offers Continue only; a grade of Good or better offers Continue and "I got this wrong".
- "I got this wrong" saves *Again*, marked as overridden.

**Done when:** a written answer graded below Good shows no "I actually knew this", and "I got this wrong" still works
on a good grade.

---

## 2. The buttons beside Continue line up with it on the Mac

**Status:** planned

**Problem.** On the Mac, after a written answer is graded, **I got this wrong** (and, until item 1, **I actually knew
this**) sits beside **Continue** but not level with it. Reported from using 1.1.

**Likely cause.** `ContinueButton` (`QuestionView.swift`) has padding above it, to keep it apart from the explanation
over it. In the graded-answer screen it shares a row (`FittingStack`) with the other button, so the padding pushes
Continue down and the other button sits higher.

**What changes**
- The space above belongs to the row, not to Continue: Continue loses its own top padding, and the screens that need
  the gap (the multiple-choice result and the graded answer) put it above the row instead.
- Check every screen that uses Continue looks as before apart from this.

**Tests:** none; layout. Checked by eye on the Mac and the iPhone, at the standard and largest text sizes.

**Done when:** on the Mac, Continue and the button beside it sit on one line, with the same gap above the row as
there is now above Continue.
