import Foundation

extension StringProtocol {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isBlank: Bool { trimmed.isEmpty }

    /// The trimmed text, or nil if nothing is left.
    public var trimmedOrNil: String? { isBlank ? nil : trimmed }
}

extension Int {
    /// The number with its noun in the right form: "1 card", "0 cards", "3 cards".
    public func counted(_ noun: String) -> String {
        self == 1 ? "1 \(noun)" : "\(self) \(noun)s"
    }
}
