# ADR-002: Modular Swift package, protocol-bounded dependencies

**Status:** accepted · 2026-09-29

**Decision:** Modules `Domain`, `Persistence`, `Scheduling`, `Grading`, `Ambient` in one Swift package; app targets are thin shells. Domain depends on nothing. Clock, LLM, notifications and storage sit behind protocols. Swift 6 strict concurrency; SwiftData with a versioned schema from v1.

**Why:** Keeps the scheduler and grading logic testable without UI or network, and lets schema and scheduler change safely (append-only review log).
