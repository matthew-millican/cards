import Foundation

extension StringProtocol {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isBlank: Bool { trimmed.isEmpty }

    /// The trimmed text, or nil if nothing is left.
    public var trimmedOrNil: String? { isBlank ? nil : trimmed }
}
