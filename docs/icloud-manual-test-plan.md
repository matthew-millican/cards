# iCloud sync: manual test plan

CloudKit cannot run in CI or unit tests, so these are run by hand on real devices before Stage 11 closes, and again
before any release. Use the development environment (any build from Xcode or `make run`).

**Before starting:** note the library's counts (decks, cards, reviews in Settings → Data → Diagnostics), and check
that "Copies Before Opening" (beside the library, in `~/Library/Containers/com.mdm.Cards/Data/Library/Application
Support/`) gains a copy each time Cadence opens, keeping three.

## On one Mac

1. **First launch with sync on.** Settings → Data → iCloud says "Syncing with your iCloud account." The library's
   counts are unchanged. In the CloudKit Console (development, private database, your account), `CD_DeckRecord`
   and the other record types appear with your records.
2. **Sync off.** Turn it off, quit and reopen: Settings says sync is off, the sidebar shows nothing, the library is
   unchanged. Turn it back on, quit and reopen: syncing again, nothing duplicated.
3. **Signed out of iCloud.** Sign out (System Settings), open Cadence: the sidebar says "Not syncing: signed out of
   iCloud" and **the library is all there**. Sign back in, reopen: syncing again.
4. **iCloud turned off for Cadence** (System Settings → Apple Account → iCloud → apps): same as 3.
5. **Account changed while open.** Sign out with Cadence open: the sidebar says "iCloud account changed". Quit and
   reopen: the library is all there and not syncing.
6. **A different account.** With a test Apple account, open Cadence: "Not syncing: different iCloud account". The
   library is all there. Settings offers "Keep on This Device Only" and "Switch to This Account's Library"; check both
   (after reopening, the second shows the test account's library, and your own is still in your iCloud and the
   copy before opening). Sign back in to your own account.
7. **Storage full** (if a nearly full account is available): Settings shows "Your iCloud storage is full…" and the
   sidebar says so; changes stay on the device.

## Across two devices (the Mac and an iPad or iPhone, once Stage 9 is built; or two Macs)

8. **Changes arrive.** Add a deck and cards on one device: they appear on the other within a minute or so, and
   Settings shows "Last change from another device".
9. **Studying.** Study on one device, open the other: same due cards, same history, same streak.
10. **Offline on both.** Turn off Wi-Fi on both, review the same card on each, turn Wi-Fi back on: both devices end
    with both reviews and the same schedule (rebuilt from both), and nothing is duplicated.
11. **The same backup imported on both** before they sync: after syncing there is one copy of each deck.
12. **Delete on one, edit on the other** while offline: after syncing the result is consistent (the deck is in
    Recently Deleted, or restored, but not half of each).
13. **Purge.** Delete a deck for good on one device: it disappears from the other.

## Restoring a copy before opening (if ever needed)

Quit Cadence, move the library's `default.store`, `default.store-wal` and `default.store-shm` aside, copy the three
files from the chosen copy's folder in their place, turn sync off in Settings if the copy should not be merged
with iCloud, and open Cadence.

## Before a release (TestFlight)

Deploy the development schema to production in the CloudKit Console (Schema → Deploy Schema Changes), then repeat
1, 8 and 9 with a TestFlight build.
