import CloudKit
public import Foundation
import Synchronization

/// What iCloud says about this device's account.
public enum ICloudStatus: Equatable, Sendable {
    case available
    case noAccount
    /// Not allowed on this device, such as by parental controls or a work profile.
    case restricted
    /// iCloud did not answer, or answered that it cannot be used just now.
    case unavailable
}

/// This device's iCloud account. Behind a protocol so the decisions made at launch can be tested without iCloud.
public protocol ICloudAccount: Sendable {
    /// Whether iCloud can be used now. The device answers without the network.
    func status() async -> ICloudStatus
    /// The signed-in account, as data to keep and compare with on a later launch. Nil if the device cannot say.
    func identity() -> Data?
    func isSameAccount(_ identity: Data, as other: Data) -> Bool
}

/// The account as CloudKit and the system see it.
public struct CloudKitAccount: ICloudAccount {
    /// How long to wait for iCloud's answer at launch before opening the library without sync.
    private static let timeout = Duration.seconds(3)

    private let containerID: String

    public init(containerID: String) {
        self.containerID = containerID
    }

    public func status() async -> ICloudStatus {
        let container = CKContainer(identifier: containerID)
        // The first answer wins: iCloud's, or "unavailable" once the time is up, so a slow answer cannot hold up
        // the launch.
        return await withCheckedContinuation { continuation in
            let answer = FirstAnswer(continuation)
            Task { answer.give(Self.status(of: try? await container.accountStatus())) }
            Task {
                try? await Task.sleep(for: Self.timeout)
                answer.give(.unavailable)
            }
        }
    }

    public func identity() -> Data? {
        FileManager.default.ubiquityIdentityToken.flatMap {
            try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
        }
    }

    /// The system's account tokens are compared with `isEqual`, as Apple advises, not byte for byte.
    public func isSameAccount(_ identity: Data, as other: Data) -> Bool {
        guard let first = Self.token(from: identity), let second = Self.token(from: other) else { return false }
        return first.isEqual(second)
    }

    private static func token(from data: Data) -> NSObject? {
        guard let current = FileManager.default.ubiquityIdentityToken as? NSObject else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClasses: [type(of: current)], from: data) as? NSObject
    }

    private static func status(of status: CKAccountStatus?) -> ICloudStatus {
        switch status {
        case .available: .available
        case .noAccount: .noAccount
        case .restricted: .restricted
        default: .unavailable
        }
    }
}

/// Hands on only the first of several answers.
private final class FirstAnswer: Sendable {
    private let continuation: Mutex<CheckedContinuation<ICloudStatus, Never>?>

    init(_ continuation: CheckedContinuation<ICloudStatus, Never>) {
        self.continuation = Mutex(continuation)
    }

    func give(_ status: ICloudStatus) {
        let waiting = continuation.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        waiting?.resume(returning: status)
    }
}
