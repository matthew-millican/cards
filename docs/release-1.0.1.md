# Cadence 1.0.1 — urgent patch: choosing pages in a long PDF

**Status:** built (2026-10-09). Version 1.0.1, build 2.

**Problem.** Choosing the pages to make cards from used two steppers, one click per page, so narrowing a 600-page
textbook to a chapter took hundreds of clicks. The page pictures were 54 × 70 points, too small to tell whether the
right page was chosen.

**What changed** (Make Cards from a PDF)
- **Pages are typed.** *From page* and *To page* are number fields, so a range is a few keystrokes. The steppers stay
  beside them for single steps. A number that is not a page of the document is not taken, and the field returns to its
  page when it is left. On the iPhone, the number pad has a Done button above it.
- **Pages the wrong way round are put right.** From 300 to 200 becomes 200 to 300 when the field is left. The choice
  is read the same either way in the meantime.
- **The page pictures are about twice the size,** sharp on a high-resolution screen, and captioned "Page 250".
- **Clicking a picture opens that page full size,** with *Previous* and *Next* (the left and right arrow keys on a
  keyboard) to look through the pages around it, so the chapter's first page can be found and confirmed.

**Not changed:** how pages are sent, chunked, estimated or paid for; 1.0's behaviour otherwise.

**Tests:** typed numbers are taken only inside the document's pages; reversed pages are put the right way round.
Checked by hand in the iPhone simulator; to be checked on the Mac and iPad by the owner (typing a range, the Return
and Tab keys, the larger preview and its arrow keys).

**Not in this patch:** the fixes listed in `docs/release-1.1.md`.
