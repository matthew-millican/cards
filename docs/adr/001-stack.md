# ADR-001: Native SwiftUI multiplatform, local-only

**Status:** accepted · 2026-09-29

**Decision:** Swift 6 + SwiftUI + SwiftData targeting macOS and iPadOS (and, from 2026-10-08, the iPhone too). Data is local-only (no sync, no deck sharing). JSON export/import exists for personal backup.

**Why:** Ambient mode needs native OS features (floating panels, menu bar, local notifications). Two users, so a server or sync layer is not justified.

**Consequences:** Backup is the user's responsibility until automatic snapshots land (Stage 8). No CloudKit, so no paid developer account is needed to work on the Mac.
