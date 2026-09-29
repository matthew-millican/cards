# MasterOfCards

Flash card app for Mac and iPad with spaced repetition, LLM-graded free-text answers, and session/ambient/off modes.

See [implementation-guideline.md](implementation-guideline.md) for the staged plan and [docs/adr](docs/adr) for decisions.

## Requirements
- Xcode (current release), Swift 6
- `brew install swiftlint xcodegen`

## Commands
`make build` · `make test` · `make lint` · `make check`

The Xcode project is generated: run `make project`, then open `MasterOfCards.xcodeproj`. Edit `project.yml`, not the project file.
iPad builds need the iOS platform installed (Xcode › Settings › Components).
