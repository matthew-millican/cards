public import Foundation

public enum DeckStatus: String, Sendable, Codable, CaseIterable {
    case active
    case completed
    case archived
}

public struct LearningOutcome: Sendable, Equatable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

public struct Deck: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var title: String
    public var tags: [String]
    /// Ordered as the user wrote them.
    public var outcomes: [LearningOutcome]
    public var status: DeckStatus
    /// Optional target date of an exam; used by exam-aware scheduling (Stage 6).
    public var examDate: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    /// Non-nil means the deck is in "Recently Deleted" and is purged after `Deck.retentionPeriod`.
    public var deletedAt: Date?

    public static let retentionPeriod: TimeInterval = 30 * 24 * 60 * 60

    public init(
        id: UUID = UUID(),
        title: String,
        tags: [String] = [],
        outcomes: [LearningOutcome] = [],
        status: DeckStatus = .active,
        examDate: Date? = nil,
        createdAt: Date,
        updatedAt: Date? = nil,
        completedAt: Date? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.tags = tags
        self.outcomes = outcomes
        self.status = status
        self.examDate = examDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.completedAt = completedAt
        self.deletedAt = deletedAt
    }

    public var isDeleted: Bool { deletedAt != nil }

    /// The moment a deleted deck will be permanently removed, if it is deleted.
    public var purgeDate: Date? { deletedAt?.addingTimeInterval(Self.retentionPeriod) }
}

extension Deck {
    public static let maxTitleLength = 120
    public static let maxTags = 20
    public static let maxTagLength = 40
    public static let maxOutcomes = 50

    /// Lower-cased, whitespace-collapsed, de-duplicated tags, preserving first-seen order.
    public static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in raw {
            let cleaned =
                tag
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
                .lowercased()
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else { continue }
            result.append(cleaned)
        }
        return result
    }

    public func validationIssues() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { issues.append(.deckTitleEmpty) }
        if trimmed.count > Self.maxTitleLength { issues.append(.deckTitleTooLong(max: Self.maxTitleLength)) }
        if Self.normalizedTags(tags).count > Self.maxTags { issues.append(.tooManyTags(max: Self.maxTags)) }
        if tags.contains(where: { $0.trimmingCharacters(in: .whitespaces).count > Self.maxTagLength }) {
            issues.append(.tagTooLong(max: Self.maxTagLength))
        }
        if outcomes.count > Self.maxOutcomes { issues.append(.tooManyOutcomes(max: Self.maxOutcomes)) }
        if outcomes.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            issues.append(.outcomeEmpty)
        }
        return issues
    }

    /// A copy with whitespace trimmed and tags normalised, ready to store.
    public func cleaned() -> Deck {
        var copy = self
        copy.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.tags = Self.normalizedTags(tags)
        copy.outcomes = outcomes.compactMap { outcome in
            let text = outcome.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : LearningOutcome(id: outcome.id, text: text)
        }
        return copy
    }
}

extension Deck {
    /// A copy moved to `newStatus`, with `completedAt` and `updatedAt` kept consistent.
    /// Completing records the time; reopening (active) clears it; archiving leaves it as is.
    public func withStatus(_ newStatus: DeckStatus, at date: Date) -> Deck {
        var copy = self
        copy.status = newStatus
        copy.updatedAt = date
        switch newStatus {
        case .completed: copy.completedAt = date
        case .active: copy.completedAt = nil
        case .archived: break
        }
        return copy
    }

    /// Whole days (rounded up) before a deleted deck is purged; nil if the deck is not deleted.
    public func daysUntilPurge(now: Date) -> Int? {
        guard let purgeDate else { return nil }
        let seconds = purgeDate.timeIntervalSince(now)
        return max(0, Int((seconds / 86_400).rounded(.up)))
    }
}

extension Deck {
    /// Calendar days from `now` to the exam date: positive in the future, 0 on the day, negative after.
    /// Nil if the deck has no exam date.
    public func daysUntilExam(now: Date, calendar: Calendar = .current) -> Int? {
        guard let examDate else { return nil }
        let from = calendar.startOfDay(for: now)
        let to = calendar.startOfDay(for: examDate)
        return calendar.dateComponents([.day], from: from, to: to).day
    }
}
