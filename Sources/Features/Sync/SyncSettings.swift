public import Foundation

/// Whether the library syncs with iCloud, and with which account it last did. Kept on this device. `UserDefaults`
/// is documented as thread-safe, which is why this is safe to share.
public struct SyncSettings: @unchecked Sendable {
    private static let isOnKey = "sync.isOn"
    private static let accountKey = "sync.account"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// On unless the user turned it off.
    public var isOn: Bool {
        get { defaults.object(forKey: Self.isOnKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.isOnKey) }
    }

    /// The iCloud account the library last synced with, as `ICloudAccount.identity()` gave it.
    public var account: Data? {
        get { defaults.data(forKey: Self.accountKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.accountKey) }
    }
}
