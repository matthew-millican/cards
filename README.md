# Cadence

A flash card app for Mac, iPad and iPhone, built to help me study for my MSc in Data Science at the University of
Edinburgh. Course material in data science is full of definitions, derivations and formulas that need to be
remembered, not just read once, so Cadence schedules each card for when it is about to be forgotten, draws the maths
properly, and can turn lecture notes and textbook pages into cards.

## What it does

- **Spaced repetition.** Every review updates the card's schedule with FSRS, a modern scheduling model, so cards come
  back just before they would be forgotten. Decks can have an exam date, and new cards are paced to be learnt by it.
- **Multiple-choice and written cards.** Card text is Markdown with LaTeX maths (`$…$` and `$$…$$`), drawn natively.
  Every card has an "I don't know", which shows the answer and counts as a miss.
- **Written answers graded by AI.** A written answer is graded by Anthropic's Claude against the card's reference
  answer and grading notes, with feedback on what was covered and missed. The grade can be overruled.
- **Cards from PDFs.** Choose pages from lecture slides or a textbook, and Claude suggests cards from them, aimed at
  the deck's learning outcomes; every suggestion is reviewed before it is added.
- **Learning outcomes.** Each deck lists what it should teach, and shows how well each outcome is remembered and
  whether the deck looks learnt.
- **Three ways to study.** Study sessions; ambient mode, where a quick question appears now and then while working (a
  floating card on the Mac, a notification on the iPad and iPhone); or off.
- **Cards that need attention.** Cards that keep being missed, or where one wrong option keeps being chosen, are
  flagged, with a suggested rewrite.
- **Synced through iCloud.** Decks, cards and review history sync between devices through the user's own iCloud
  account. There is no account to make and no server.

## Privacy

Everything stays on the device and in the user's own iCloud. The AI features use the user's own Anthropic API key,
kept in the Keychain, and send only what a feature needs (the card and answer being graded, or the chosen PDF pages)
straight to Anthropic, with a monthly spending limit set in the app. No analytics, no tracking.

## Status

A personal project, in use and tested through TestFlight. Changes after the first release are described in
[docs/release-1.1.md](docs/release-1.1.md) and the release notes after it.

## Building it

Requirements:
- Xcode (current release), Swift 6
- `brew install swiftlint xcodegen`
- For iPad and iPhone builds, the iOS platform (Xcode › Settings › Components)

Commands: `make build` · `make run` (build and open the Mac app) · `make test` · `make lint` · `make check`
(everything CI runs) · `make ui-test` (end-to-end UI tests on the Mac; needs a desktop session)

The Xcode project is generated: run `make project`, then open `Cards.xcodeproj`. Edit `project.yml`, not the project
file. (The project and its targets are still named Cards, the app's working name.)

## How it is built

Cadence was built with Claude: written with Claude Code, from a staged plan and design decisions worked out together,
with every change reviewed, tested and tried on real devices along the way.

SwiftUI on macOS 15 and iOS 18, SwiftData with CloudKit, Swift 6 with strict concurrency, and Swift Testing. The code
is one Swift package in modules (Domain, Persistence, Scheduling, Grading, Features), with thin app targets.

- [implementation-guideline.md](implementation-guideline.md): the staged plan, scope and decisions
- [docs/adr](docs/adr): architecture decision records

## Licence

MIT: see [LICENSE](LICENSE).
