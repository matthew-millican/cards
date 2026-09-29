# MasterOfCards

Staged plan: `implementation-guideline.md` (source of truth for scope and decisions).

- Swift 6 strict concurrency, SwiftUI multiplatform (macOS 15+, iOS 18+), SwiftData, Swift Testing.
- Modules: Domain (no deps) ← Persistence, Scheduling, Grading, Ambient. UI lives in app targets.
- Everything external (clock, LLM, notifications, storage) goes behind a protocol.
- Never log card content or answers at info level or above. API key lives only in Keychain.
- Commands: `make build|test|lint|check`.
- Each stage must end with a runnable app on Mac and iPad, green CI, and updated docs/ADRs.
- The Xcode project is generated from `project.yml` (XcodeGen, `make project`); never hand-edit or commit `.xcodeproj`.
