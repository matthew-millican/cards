/// Whether the library syncs with iCloud while the app is open, and if not, why not.
public enum SyncState: Equatable, Sendable {
    case syncing
    /// Turned off in Settings.
    case off
    /// A throwaway library, for UI tests and demo data, which never syncs.
    case throwaway
    case iCloudUnavailable(ICloudStatus)
    /// A different iCloud account is signed in from the one the library last synced with.
    case differentAccount
    /// The library could not be opened with iCloud, so it was opened without.
    case couldNotStart
}

/// Decides, before the library is opened, whether it syncs this time.
public enum SyncLaunch {
    /// iCloud deletes a synced library from the device when it is opened after the iCloud account changed, so the
    /// library syncs only when iCloud is available and the account is the one it last synced with. The first time,
    /// or when the device cannot say which account is signed in, it syncs: the copy taken before opening covers
    /// that. Remembers the account when it syncs.
    public static func decide(settings: SyncSettings, account: some ICloudAccount) async -> SyncState {
        guard settings.isOn else { return .off }
        let status = await account.status()
        guard status == .available else { return .iCloudUnavailable(status) }
        let current = account.identity()
        if let current, let last = settings.account, !account.isSameAccount(last, as: current) {
            return .differentAccount
        }
        if let current { settings.account = current }
        return .syncing
    }
}
