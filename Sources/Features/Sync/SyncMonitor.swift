import CloudKit
import CoreData
public import Foundation
public import Observation

/// A problem iCloud reported that the user can do something about.
public enum SyncProblem: Equatable, Sendable {
    case storageFull
    case signedOut

    public var message: String {
        switch self {
        case .storageFull: "Your iCloud storage is full, so changes stay on this device until there is room."
        case .signedOut: "Not signed in to iCloud, so nothing is syncing."
        }
    }
}

/// What iCloud sync is doing while the app is open, and the user's choices about it, which apply from the next
/// launch because the library's sync is set when it is opened. After changes arrive from another device, it puts
/// the library right (see `SyncRepairer`) and tells the screens to reload.
@MainActor
@Observable
public final class SyncMonitor {
    /// What was decided when the library was opened.
    public let state: SyncState
    /// When changes last arrived from another device.
    public private(set) var lastChangeArrived: Date?
    /// A problem iCloud reported, until this device's changes next reach iCloud.
    public private(set) var problem: SyncProblem?
    /// The iCloud account changed while the app was open. What happens to the library is asked at the next launch.
    public private(set) var accountChanged = false
    /// Whether the library should sync, from the next launch.
    public var isOn: Bool {
        didSet { settings.isOn = isOn }
    }

    /// True when something the user chose differs from how the library was opened, so applies when Cards next
    /// opens.
    public var changesNextLaunch: Bool { isOn != (state != .off) || isSwitchingAccount }

    private var isSwitchingAccount = false

    private let settings: SyncSettings
    private let account: any ICloudAccount
    private let changes: ChangeTracker
    private let repair: @Sendable () async -> Void
    /// How long to wait after changes arrive before putting the library right, so a burst of changes is dealt with
    /// once.
    private let repairDelay: Duration
    private(set) var pendingRepair: Task<Void, Never>?

    public init(
        state: SyncState, settings: SyncSettings, account: any ICloudAccount, changes: ChangeTracker,
        repairDelay: Duration = .seconds(2), repair: @escaping @Sendable () async -> Void
    ) {
        self.state = state
        self.settings = settings
        self.account = account
        self.changes = changes
        self.repairDelay = repairDelay
        self.repair = repair
        isOn = settings.isOn
    }

    /// Starts listening to iCloud while the library syncs.
    public func start() {
        guard state == .syncing else { return }
        let center = NotificationCenter.default
        let syncEvents = NSPersistentCloudKitContainer.eventChangedNotification
        center.addObserver(forName: syncEvents, object: nil, queue: .main) { [weak self] notification in
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event,
                let ended = event.endDate
            else { return }
            let type = event.type
            let error = event.error
            MainActor.assumeIsolated { self?.syncEnded(at: ended, type: type, error: error) }
        }
        center.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.accountMayHaveChanged() }
        }
    }

    /// iCloud says something about the account changed. It says so for much more than a change of account, such as
    /// the Mac waking or iCloud reconnecting, so only signing out, or a different account from the library's,
    /// counts. When the device cannot say which account is signed in, nothing is said.
    func accountMayHaveChanged() async {
        if await account.status() == .noAccount {
            accountChanged = true
            return
        }
        guard let signedIn = account.identity(), let libraryAccount = settings.account else { return }
        if !account.isSameAccount(signedIn, as: libraryAccount) { accountChanged = true }
    }

    /// Keeps this library on this device without syncing: the choice after a different account signed in.
    public func keepOnThisDevice() {
        isOn = false
    }

    /// Shows the library of the account now signed in, from the next launch. iCloud then replaces this library on
    /// this device with that account's: this one stays in the other account's iCloud and in the copy kept before
    /// opening.
    public func switchToThisAccount() {
        settings.account = nil
        isSwitchingAccount = true
    }

    /// One iCloud import or export has finished. Imports bring other devices' changes down; exports take this
    /// device's up, so a successful one means nothing is held up any more.
    func syncEnded(at date: Date, type: NSPersistentCloudKitContainer.EventType, error: (any Error)?) {
        if let error {
            if let problem = Self.problem(for: error) { self.problem = problem }
            return
        }
        switch type {
        case .export:
            problem = nil
        case .import:
            lastChangeArrived = date
            pendingRepair?.cancel()
            pendingRepair = Task {
                try? await Task.sleep(for: repairDelay)
                guard !Task.isCancelled else { return }
                await repair()
                changes.didChange()
            }
        default:
            break
        }
    }

    /// What the user can do something about in an iCloud error. iCloud often reports a problem as a partial
    /// failure, with the reason given for each record, so those reasons are looked at too. Nil for passing trouble,
    /// such as no network, which iCloud retries by itself.
    static func problem(for error: any Error) -> SyncProblem? {
        guard let error = error as? CKError else { return nil }
        let reasons = error.partialErrorsByItemID?.values.compactMap { ($0 as? CKError)?.code } ?? []
        let codes = [error.code] + reasons
        if codes.contains(.quotaExceeded) { return .storageFull }
        if codes.contains(.notAuthenticated) { return .signedOut }
        return nil
    }

    // MARK: What to show

    /// A short line for the sidebar when sync needs attention. Nil when all is well or sync is off by choice.
    public var notice: String? {
        if accountChanged { return "iCloud account changed" }
        switch problem {
        case .storageFull: return "iCloud storage is full"
        case .signedOut: return "Not syncing: signed out of iCloud"
        case nil: break
        }
        switch state {
        case .syncing, .off, .throwaway: return nil
        case .iCloudUnavailable(.noAccount): return "Not syncing: signed out of iCloud"
        case .iCloudUnavailable: return "Not syncing: iCloud unavailable"
        case .differentAccount: return "Not syncing: different iCloud account"
        case .couldNotStart: return "Not syncing: iCloud could not start"
        }
    }

    /// What sync is doing, in a sentence for Settings.
    public var status: String {
        if accountChanged {
            return "Your iCloud account changed. Quit and reopen Cadence to choose what happens to this library."
        }
        switch state {
        case .syncing: return "Syncing with your iCloud account."
        case .off: return "Sync is off. Your library is kept on this device only."
        case .throwaway: return "This is a sample library, which never syncs."
        case .iCloudUnavailable(.noAccount):
            return "Not signed in to iCloud, so your library is kept on this device until you sign in."
        case .iCloudUnavailable(.restricted):
            return "iCloud is not allowed on this device, so your library is kept on this device only."
        case .iCloudUnavailable:
            return "iCloud did not answer when Cadence opened, so your library is not syncing until Cadence next opens."
        case .couldNotStart:
            return
                "Sync could not start, so your library is kept on this device. Cadence tries again when it next opens."
        case .differentAccount:
            return """
                A different iCloud account is signed in from the one this library synced with, so it is not \
                syncing.
                """
        }
    }
}
