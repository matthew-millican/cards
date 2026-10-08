# Cards

Flash card app for Mac, iPad and iPhone with spaced repetition, LLM-graded free-text answers, and session/ambient/off modes.

See [implementation-guideline.md](implementation-guideline.md) for the staged plan and [docs/adr](docs/adr) for decisions.

## Requirements
- Xcode (current release), Swift 6
- `brew install swiftlint xcodegen`

## Commands
`make build` · `make run` (build and open the Mac app) · `make test` · `make lint` · `make check` (everything CI runs) · `make ui-test` (end-to-end UI tests on the Mac; needs a desktop session)

The Xcode project is generated: run `make project`, then open `Cards.xcodeproj`. Edit `project.yml`, not the project file.
iPad and iPhone builds need the iOS platform installed (Xcode › Settings › Components).
