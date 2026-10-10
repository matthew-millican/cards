# ADR-011: A tapped ambient notification opens the card in the app

**Status:** accepted · 2026-10-10 (release 1.1). Replaces ADR-010.

**Context:** ADR-010 had ambient cards on the iPad and iPhone answered from the notification's own buttons. Using the 1.0 build showed it did not work: the buttons appear only when a notification is pressed and held, a notification cannot draw a formula, a card was cut to three options, the result arrived as a second notification, and tapping a notification crashed the app.

**Decisions**
- **A notification shows the question and nothing else.** Its title is the deck and its body the question as plain text. It has no buttons, no categories, and no follow-up result notification. It carries only its own id and its card's.
- **Tapping it opens the card in the app,** as in a study session: formulas drawn, every option, "I don't know", then the result and explanation, and one **Done** button. Done goes to the deck list, or back to the session if one was under way (the card is a sheet over whatever was on screen). The answered card's notification is removed.
- **Rated as on the Mac,** since the time to answer is now known: a slow right answer is *Hard*, a wrong answer or "I don't know" is *Again*, and ambient answers are never *Easy*. The review is recorded as an ambient review.
- **Multiple choice only,** on iOS as on the Mac.
- **A tap before the library has opened** waits: iOS may start the app just to hand it the tap, so the delegate holds it until the library is ready.
- **A card deleted since** (or one that is no longer multiple choice) opens the deck list with a note.
- **Planning is unchanged** from ADR-010: the next 60 cards by the Mac's rules, planned again when ambient mode is turned on, whenever the app is opened, and after an answer; permission asked the first time ambient mode is turned on.

**Not done:** answering without opening the app, and putting any answer on the notification.
