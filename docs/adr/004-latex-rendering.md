# ADR-004: LaTeX rendering with SwiftMath

**Status:** accepted · 2026-09-30

**Decision:** Card text is Markdown (inline only) with LaTeX in `$…$` (inline) and `$$…$$` (display). LaTeX is rendered natively with [SwiftMath](https://github.com/mgriebling/SwiftMath), composed into SwiftUI `Text` as template images so formulas flow with the text and take its colour. Parsing of `$` delimiters is our own (`RichTextParser`) and treats prose such as "costs $5 and $10" as plain text; `\$` is a literal dollar.

**Alternatives considered:** KaTeX in a web view — full LaTeX coverage and identical look, but a web view per card is heavy, inline flow with native text is awkward, and it cannot produce images for notifications without a web snapshot.

**Why SwiftMath:** native, offline, fast, shared by Mac and iPad, and `MTMathImage` output can later be attached to iPad notifications (which cannot render LaTeX themselves) in Stage 5.

**Consequences:** SwiftMath covers the common maths subset, not all of LaTeX (no arbitrary packages, limited environments). Invalid LaTeX is shown as red source text, and editors show a warning. VoiceOver reads the raw source. Re-evaluate if real decks hit unsupported commands.
