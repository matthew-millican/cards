# ADR-008: iCloud sync instead of an email login

**Status:** accepted · 2026-10-07 (to be built in Stage 11)

**Context:** An email + one-time passcode login was requested. The app has been local-only: no server, and nothing leaves the device except requests to the AI. A passcode login needs a server to send emails, check codes and hold accounts, so it only earns its cost if signing in does something. The purpose agreed with the owner is **syncing decks between the owner's own devices** (Mac and iPad). The app is, and will stay, Apple-only.

**Options considered**
- **Email + passcode with a hosted service** (such as Supabase): accounts, codes and a database for sync. Works beyond Apple devices, but adds a third-party service, a privacy policy to keep, a server-side schema to migrate, and a sync engine to write and secure.
- **Email + passcode with our own server** (such as Cloudflare Workers and an email-sending service): full control, but sign-in security, abuse limits and sync all become ours to build and run.
- **iCloud (CloudKit) through SwiftData:** each person's library lives in their own private iCloud database, using the Apple account their devices are already signed in to.

**Decision:** iCloud sync, and **no login**. The Apple account is the identity, so there is no sign-in screen, no password or code, and no server, account store or email service to run, pay for or secure. The owner and their partner have separate libraries automatically, because they have separate Apple accounts.

**Consequences**
- Requires the Apple Developer Program, which iCloud needs.
- The schema must suit CloudKit: no unique constraints (uniqueness is enforced by the app, merging records with the same `id`), and every attribute optional or defaulted.
- Two devices can change a card's scheduling state while offline. Review events are append-only and never conflict, so a card's state is rebuilt by replaying its events whenever sync changes them.
- The API key, the app's settings and the monthly AI spend stay per device.
- The library can only be reached from the owner's Apple devices, and decks cannot be shared with other people. Neither was asked for.
- Sync can be turned off, and the app stays fully usable without iCloud. Daily local snapshots continue.
