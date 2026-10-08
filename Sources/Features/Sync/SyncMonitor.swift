import CloudKit
import CoreData
public import Foundation
public import Observation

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
    /// A problem iCloud reported that the user can do something about, such as full storage.
    public private(set) var problem: String?
    /// The iCloud account changed while the app was open. What happens to the library is asked at the next launch.
    public private(set) var accountChanged = false
    /// True once the user has changed something that applies when Cards next opens.
    public private(set) var changesNextLaunch = false

    /// Whether the library should sync, from the next launch.
    public var isOn: Bool {
        didSet {
            settings.isOn = isOn
            changesNextLaunch = true
        }
    }

    private let settings: SyncSettings
    private let changes: ChangeTracker
    private let repair: @Sendable () async -> Void
    /// How long to wait after changes arrive before putting the library right, so a burst of changes is dealt with
    /// once.
    private let repairDelay: Duration
    private(set) var pendingRepair: Task<Void, Never>?

    public init(
        state: SyncState, settings: SyncSettings, changes: ChangeTracker, repairDelay: Duration = .seconds(2),
        repair: @escaping @Sendable () async -> Void
    ) {
        self.state = state
        self.settings = settings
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
            let isImport = event.type == .import
            let error = event.error
            MainActor.assumeIsolated { self?.syncEnded(at: ended, isImport: isImport, error: error) }
        }
        center.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.accountChanged = true }
        }
    }

    /// Keeps this library on this device without syncing: the choice after a different account signed in.
    public func keepOnThisDevice() {
        isOn = false
    }

    /// Syncs this library with the account now signed in, from the next launch: it joins that account's library.
    public func syncWithThisAccount() {
        settings.account = nil
        changesNextLaunch = true
    }

    /// One iCloud import or export has finished. Exports are the device's own changes going up; imports bring
    /// other devices' changes down.
    func syncEnded(at date: Date, isImport: Bool, error: (any Error)?) {
        problem = error.flatMap(Self.problem)
        guard error == nil, isImport else { return }
        lastChangeArrived = date
        pendingRepair?.cancel()
        pendingRepair = Task {
            try? await Task.sleep(for: repairDelay)
            guard !Task.isCancelled else { return }
            await repair()
            changes.didChange()
        }
    }

    /// What the user can do about an iCloud error. Nil for passing trouble, such as no network, which iCloud
    /// retries by itself.
    static func problem(for error: any Error) -> String? {
        switch (error as? CKError)?.code {
        case .quotaExceeded: "Your iCloud storage is full, so changes stay on this device until there is room."
        case .notAuthenticated: "Not signed in to iCloud, so nothing is syncing."
        default: nil
        }
    }

    // MARK: What to show

    /// A short line for the sidebar when sync needs attention. Nil when all is well or sync is off by choice.
    public var notice: String? {
        if accountChanged { return "iCloud account changed" }
        if problem != nil { return "iCloud storage is full" }
        switch state {
        case .syncing, .off: return nil
        case .iCloudUnavailable(.noAccount): return "Not syncing: signed out of iCloud"
        case .iCloudUnavailable: return "Not syncing: iCloud unavailable"
        case .differentAccount: return "Not syncing: different iCloud account"
        case .couldNotStart: return "Not syncing: iCloud could not start"
        }
    }

    /// What sync is doing, in a sentence for Settings.
    public var status: String {
        if accountChanged {
            return "Your iCloud account changed. Quit and reopen Cards to choose what happens to this library."
        }
        switch state {
        case .syncing: return "Syncing with your iCloud account."
        case .off: return "Sync is off. Your library is kept on this device only."
        case .iCloudUnavailable(.noAccount):
            return "Not signed in to iCloud, so your library is kept on this device until you sign in."
        case .iCloudUnavailable(.restricted):
            return "iCloud is not allowed on this device, so your library is kept on this device only."
        case .iCloudUnavailable:
            return "iCloud did not answer when Cards opened, so your library is not syncing until Cards next opens."
        case .couldNotStart:
            return "Sync could not start, so your library is kept on this device. Cards tries again when it next opens."
        case .differentAccount:
            return """
                A different iCloud account is signed in from the one this library synced with, so it is not \
                syncing.
                """
        }
    }
}
