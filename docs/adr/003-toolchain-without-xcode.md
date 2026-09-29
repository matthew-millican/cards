# ADR-003: Package-first scaffolding

**Status:** accepted · 2026-09-29

Xcode was not installed at project start, so Stage 0 begins with the Swift package only. Tests are written with Swift Testing; they compile with the Command Line Tools but only run once Xcode is installed. The macOS and iPad app shells are added after installing Xcode.
