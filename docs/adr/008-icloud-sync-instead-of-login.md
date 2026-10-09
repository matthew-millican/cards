# ADR-008: iCloud sync instead of an email login

**Status:** accepted · 2026-10-07 · built on the Mac 2026-10-08 (Stage 11)

**Context:** An email + one-time passcode login was requested. The app has been local-only: no server, and nothing leaves the device except requests to the AI. A passcode login needs a server to send emails, check codes and hold accounts, so it only earns its cost if signing in does something. The purpose agreed with the owner is **syncing decks between the owner's own devices** (Mac and iPad). The app is, and will stay, Apple-only.

**Options considered**
- **Email + passcode with a hosted service** (such as Supabase): accounts, codes and a database for sync. Works beyond Apple devices, but adds a third-party service, a privacy policy to keep, a server-side schema to migrate, and a sync engine to write and secure.
- **Email + passcode with our own server** (such as Cloudflare Workers and an email-sending service): full control, but sign-in security, abuse limits and sync all become ours to build and run.
- **iCloud (CloudKit) through SwiftData:** each person's library lives in their own private iCloud database, using the Apple account their devices are already signed in to.

**Decision:** iCloud sync, and **no login**. The Apple account is the identity, so there is no sign-in screen, no password or code, and no server, account store or email service to run, pay for or secure. The owner and their partner have separate libraries automatically, because they have separate Apple accounts.

**Consequences**
- Requires the Apple Developer Program, which iCloud needs.
- The schema must suit CloudKit: no unique constraints (uniqueness is enforced by the app, merging records with the same `id`), and every attribute optional or defaulted.
- Two devices can change a card's scheduling state while offline. Review events are append-only and never conflict, so a card's state is rebuilt by replaying its events when sync brings reviews it was not built from (each state records how many reviews built it; a reset records when, so earlier reviews stay left out).
- The API key, the app's settings and the monthly AI spend stay per device.
- The library can only be reached from the owner's Apple devices, and decks cannot be shared with other people. Neither was asked for.
- Sync can be turned off, and the app stays fully usable without iCloud. Daily local snapshots continue.

**Built (2026-10-08)**
- The container is `iCloud.com.mdm.Cards` (the user's private database only). Containers cannot be deleted or renamed; switching later would mean every device uploading its library again to a new one.
- Schema version 5 has no unique values and a default for every value. Versions 1 to 4 were frozen first (`SchemaV4.swift`), and the migration is tested against a real version 4 database.
- After changes arrive (`NSPersistentCloudKitContainer` import events), `SyncRepairer` merges copies of the same record and rebuilds incomplete schedules, on its own context so the store stays free (about 5 s for 60,000 reviews).
- **Every device keeps the same copy.** Each record has a random copy id (schema version 6) that syncs with it. Copies are merged by keeping the most recently updated, then the lowest copy id, so two devices merging at once never delete different copies and lose them all. Copies with the same copy id (the migration gives existing records one per kind) are all kept.
- **Reviews of deleted cards are not cleaned up.** A card deleted on one device while another reviews it offline leaves that review behind. Removing reviews whose card is missing is not safe: iCloud can deliver a card's reviews before the card itself, and deleting them then would delete them everywhere. They are invisible and small.

**The iCloud schema is kept by hand.** iCloud's development environment learns a field only when a record carrying it is uploaded, and production changes only when development is deployed, so a new field on a record nobody has changed since is missing from both, and iCloud refuses those records (`BAD_REQUEST`). This happened with version 6's copy ids: reviews synced, decks and cards did not. `docs/cloudkit-schema.ckdb` is the schema iCloud must have, and a test fails if any record or value in the database is missing from it. When the records change: update the file, bring the Development schema up to it in the CloudKit Console (or `xcrun cktool import-schema`), then Deploy Schema Changes to Production, before releasing the build.

**The library can be deleted from the device by iCloud.** SwiftData's sync (`NSPersistentCloudKitContainer`) deletes a synced library from the device when it is opened after the iCloud account changed: signing out, another account, or iCloud turned off for the app. Apple says this is deliberate. The data comes back from iCloud for the same account, but changes not yet uploaded are lost, and iCloud has wrongly reported accounts as unavailable. Safeguards:
1. **A copy before every launch:** the library's files are copied before it is opened, and the latest three are kept (`LibraryCopies`, in "Copies Before Opening" beside the library). Restoring one is by hand for now (see the manual test plan).
2. **The account is checked before opening:** the device is asked for iCloud's status (no network needed; three seconds at most). The library opens with iCloud only when it is available; otherwise it opens without, which does not trigger the deletion.
3. **The same account only:** the system's account token is kept when the library syncs. If a different account is signed in, the library opens without iCloud and Settings asks: keep it on this device only, or switch this device to the new account's library. Switching cannot merge the two: opening with the new account makes iCloud replace the library on the device with that account's, so this library stays in the old account's iCloud and in the copy before opening. If the device cannot say which account it is, it syncs, and the copy covers it.
4. **Sync can be turned off** in Settings; it applies from the next launch, and opens the library without iCloud.
5. **If the library cannot be opened with iCloud,** it is opened without, and Settings says so.

**Not built:** telling the user how many decks arrived on the first sync ("12 decks from your other devices were added"): a deck count cannot tell decks that arrived from ones made on this device. Restoring a copy before opening from inside the app.
