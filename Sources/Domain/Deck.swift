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

    /// How long a deleted deck stays in Recently Deleted.
    public static let retentionDays = 30
    public static let retentionPeriod = TimeInterval(retentionDays * 24 * 60 * 60)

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

    /// True once a deleted deck has been in Recently Deleted for the full retention period.
    public func isExpired(now: Date) -> Bool {
        purgeDate.map { $0 <= now } ?? false
    }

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
        return
            raw
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public func validationIssues() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        let normalizedTags = Self.normalizedTags(tags)
        if title.isBlank { issues.append(.deckTitleEmpty) }
        if title.trimmed.count > Self.maxTitleLength { issues.append(.deckTitleTooLong(max: Self.maxTitleLength)) }
        if normalizedTags.count > Self.maxTags { issues.append(.tooManyTags(max: Self.maxTags)) }
        if normalizedTags.contains(where: { $0.count > Self.maxTagLength }) {
            issues.append(.tagTooLong(max: Self.maxTagLength))
        }
        if outcomes.count > Self.maxOutcomes { issues.append(.tooManyOutcomes(max: Self.maxOutcomes)) }
        if outcomes.contains(where: { $0.text.isBlank }) { issues.append(.outcomeEmpty) }
        return issues
    }

    /// The deck as it should be stored: trimmed, tags normalised. Throws `AppError.validation` for the first problem.
    public func validatedForSave() throws -> Deck {
        if let issue = validationIssues().first { throw AppError.validation(issue.message) }
        var clean = self
        clean.title = title.trimmed
        clean.tags = Self.normalizedTags(tags)
        clean.outcomes = outcomes.map { LearningOutcome(id: $0.id, text: $0.text.trimmed) }
        return clean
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
