# Cards

Staged plan: `implementation-guideline.md` (source of truth for scope and decisions).

- Swift 6 strict concurrency, SwiftUI multiplatform (macOS 15+, iOS 18+ on iPad and iPhone), SwiftData, Swift Testing.
- Modules (one Swift package): Domain (no deps) ← Persistence, Features (SwiftUI screens, view models, rendering). Scheduling, Grading and Ambient modules are added in the stage that needs them. App targets are thin shells.
- Everything external (clock, LLM, notifications, storage) goes behind a protocol.
- Never log card content or answers at info level or above. API key lives only in Keychain.
- Commands: `make build|test|ui-test|lint|check`. `check` is the gate before every commit; do not pipe it through `grep`/`tail` in a way that hides its exit code.
- Each stage must end with a runnable app on the Mac, green CI, and updated docs/ADRs. The iPad and iPhone are built last (Stage 9); until then keep shared code free of Mac-only APIs.
- The Xcode project is generated from `project.yml` (XcodeGen, `make project`); never hand-edit or commit `.xcodeproj`.
- Card text is Markdown + LaTeX (`$…$`, `$$…$$`), rendered by `Features/Rendering` (ADR-004).
- swift-format owns formatting; SwiftLint rules that conflict with it are disabled in `.swiftlint.yml`.
- SwiftData tests must stay `.serialized` (concurrent container creation crashes the test process).
- iPad/iPhone (iOS) code cannot be compile-checked until the iOS platform is installed; keep platform-specific code behind `#if os(...)`.
- Code standard: very high quality and very readable. Plain over clever: no unnecessarily complex patterns (clever generics, deep protocol hierarchies, closure chains, custom operators, builder/wrapper tricks) where simple code works. Least code that fully solves the problem; no speculative abstractions, magic layout numbers, dead code, duplicated boilerplate or narrating comments (see "Code standards" in the guideline). Review diffs for this before committing.
