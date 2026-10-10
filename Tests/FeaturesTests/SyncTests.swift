import CloudKit
import CoreData
import Foundation
import Synchronization
import Testing

@testable import Features

/// An iCloud account with a scripted status, signed in as `signedIn`.
private struct FakeAccount: ICloudAccount {
    var answer = ICloudStatus.available
    var signedIn: Data? = Data("alex".utf8)

    func status() async -> ICloudStatus { answer }
    func identity() -> Data? { signedIn }
    func isSameAccount(_ identity: Data, as other: Data) -> Bool { identity == other }
}

@MainActor
@Suite("Deciding whether to sync at launch")
struct SyncLaunchTests {
    private let settings = SyncSettings(defaults: Harness.freshDefaults())

    @Test("the first launch syncs, and remembers the account")
    func firstLaunch() async {
        #expect(await SyncLaunch.decide(settings: settings, account: FakeAccount()) == .syncing)
        #expect(settings.account == Data("alex".utf8))
    }

    @Test("the same account syncs again")
    func sameAccount() async {
        settings.account = Data("alex".utf8)
        #expect(await SyncLaunch.decide(settings: settings, account: FakeAccount()) == .syncing)
    }

    @Test("a different account does not sync, and the library's own account is kept")
    func differentAccount() async {
        settings.account = Data("alex".utf8)
        let other = FakeAccount(signedIn: Data("sam".utf8))
        #expect(await SyncLaunch.decide(settings: settings, account: other) == .differentAccount)
        #expect(settings.account == Data("alex".utf8))
    }

    @Test("signed out, or with iCloud unavailable, it does not sync")
    func iCloudUnavailable() async {
        for status in [ICloudStatus.noAccount, .restricted, .unavailable] {
            let account = FakeAccount(answer: status)
            #expect(await SyncLaunch.decide(settings: settings, account: account) == .iCloudUnavailable(status))
        }
    }

    @Test("turned off, it does not sync, whatever iCloud says")
    func turnedOff() async {
        settings.isOn = false
        #expect(await SyncLaunch.decide(settings: settings, account: FakeAccount()) == .off)
    }

    @Test("when the device cannot say which account is signed in, it syncs: the copy before opening covers it")
    func unknownAccount() async {
        settings.account = Data("alex".utf8)
        let unknown = FakeAccount(signedIn: nil)
        #expect(await SyncLaunch.decide(settings: settings, account: unknown) == .syncing)
        #expect(settings.account == Data("alex".utf8))
    }
}

@MainActor
@Suite("Sync while open")
struct SyncMonitorTests {
    private let settings = SyncSettings(defaults: Harness.freshDefaults())
    private let changes = ChangeTracker()
    private let repairs = RepairCount()

    private func monitor(_ state: SyncState = .syncing, account: FakeAccount = FakeAccount()) -> SyncMonitor {
        let repairs = repairs
        return SyncMonitor(state: state, settings: settings, account: account, changes: changes, repairDelay: .zero) {
            repairs.count.withLock { $0 += 1 }
        }
    }

    @Test("changes arriving from another device are put right once, then the screens reload")
    func repairsAfterChangesArrive() async {
        let monitor = monitor()
        let arrived = Date(timeIntervalSince1970: 1_800_000_000)
        monitor.syncEnded(at: arrived, type: .import, error: nil)
        monitor.syncEnded(at: arrived, type: .import, error: nil)
        monitor.syncEnded(at: arrived, type: .export, error: nil)
        await monitor.pendingRepair?.value

        #expect(monitor.lastChangeArrived == arrived)
        #expect(repairs.count.withLock { $0 } == 1)
        #expect(changes.revision == 1)
    }

    @Test("full storage, even reported record by record, shows until this device's changes reach iCloud")
    func storageFull() {
        let monitor = monitor()
        let partial = CKError(
            .partialFailure,
            userInfo: [CKPartialErrorsByItemIDKey: [CKRecord.ID(recordName: "deck"): CKError(.quotaExceeded)]])
        monitor.syncEnded(at: .now, type: .export, error: partial)
        #expect(monitor.problem == .storageFull)
        #expect(monitor.notice == "iCloud storage is full")

        monitor.syncEnded(at: .now, type: .import, error: nil)
        monitor.syncEnded(at: .now, type: .export, error: CKError(.networkUnavailable))
        #expect(monitor.problem == .storageFull, "downloads and passing trouble do not clear it")

        monitor.syncEnded(at: .now, type: .export, error: nil)
        #expect(monitor.problem == nil)
    }

    @Test("after a different account signed in, the user keeps the library here or switches to that account's")
    func choicesAfterDifferentAccount() {
        settings.account = Data("alex".utf8)
        let monitor = monitor(.differentAccount)
        #expect(monitor.notice == "Not syncing: different iCloud account")

        monitor.switchToThisAccount()
        #expect(settings.account == nil, "the next launch takes on the account signed in then")
        #expect(monitor.changesNextLaunch)

        monitor.keepOnThisDevice()
        #expect(!settings.isOn)
    }

    @Test("a change applies from the next launch only while it differs from how the library was opened")
    func changesNextLaunch() {
        let monitor = monitor()
        monitor.isOn = false
        #expect(monitor.changesNextLaunch)
        monitor.isOn = true
        #expect(!monitor.changesNextLaunch)
    }

    @Test("iCloud saying the account changed counts only for signing out or a different account")
    func accountChange() async {
        settings.account = Data("alex".utf8)
        let same = monitor()
        await same.accountMayHaveChanged()
        #expect(!same.accountChanged, "the same account, as after the Mac wakes")
        #expect(same.notice == nil)

        let unknown = monitor(account: FakeAccount(signedIn: nil))
        await unknown.accountMayHaveChanged()
        #expect(!unknown.accountChanged, "the device cannot say who is signed in")

        let other = monitor(account: FakeAccount(signedIn: Data("sam".utf8)))
        await other.accountMayHaveChanged()
        #expect(other.accountChanged)
        #expect(other.notice == "iCloud account changed")

        let signedOut = monitor(account: FakeAccount(answer: .noAccount, signedIn: nil))
        await signedOut.accountMayHaveChanged()
        #expect(signedOut.accountChanged)
    }

    @Test("sync turned off by choice needs no attention")
    func offNeedsNoAttention() {
        #expect(monitor(.off).notice == nil)
        #expect(monitor(.iCloudUnavailable(.noAccount)).notice == "Not syncing: signed out of iCloud")
    }
}

private final class RepairCount: Sendable {
    let count = Mutex(0)
}
