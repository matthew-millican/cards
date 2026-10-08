import Domain
public import Foundation
public import Observation

/// What is in the library and how the app is set up, with no card content or answers, so it is safe to copy into a
/// bug report.
public struct DiagnosticsReport: Equatable, Sendable {
    public var appVersion = ""
    public var systemVersion = ""
    public var activeDecks = 0
    public var completedDecks = 0
    public var archivedDecks = 0
    public var recentlyDeletedDecks = 0
    public var cards = 0
    public var suspendedCards = 0
    public var sessionReviews = 0
    public var ambientReviews = 0
    public var scheduledCards = 0
    public var backupsKept: Int?
    public var lastBackup: Date?
    public var hasAPIKey = false
    public var model = ""
    public var spentThisMonth = 0.0
    public var monthlyCap = 0.0

    /// The report as plain text, one fact to a line.
    public var text: String {
        var lines = [
            "Cadence \(appVersion), \(systemVersion)",
            "Decks: \(activeDecks) active, \(completedDecks) completed, \(archivedDecks) archived, "
                + "\(recentlyDeletedDecks) recently deleted",
            "Cards: \(cards), of which \(suspendedCards) suspended, \(scheduledCards) with a schedule",
            "Reviews: \(sessionReviews) in sessions, \(ambientReviews) ambient",
        ]
        if let backupsKept {
            let last = lastBackup?.formatted(date: .abbreviated, time: .shortened) ?? "none yet"
            lines.append("Backups: \(backupsKept) kept, last \(last)")
        }
        let spent = spentThisMonth.formatted(.currency(code: "USD"))
        let cap = monthlyCap.formatted(.currency(code: "USD"))
        lines.append("AI: \(hasAPIKey ? "key saved" : "no key"), model \(model), \(spent) of \(cap) used this month")
        return lines.joined(separator: "\n")
    }
}

@MainActor
@Observable
public final class DiagnosticsViewModel: ErrorReporting {
    public private(set) var report: DiagnosticsReport?
    public private(set) var isLoading = false
    public var errorMessage: String?

    private let environment: AppEnvironment

    public init(environment: AppEnvironment) {
        self.environment = environment
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        await attempt { report = try await makeReport() }
    }

    private func makeReport() async throws -> DiagnosticsReport {
        var report = DiagnosticsReport()
        let info = Bundle.main.infoDictionary
        report.appVersion =
            "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        report.systemVersion = ProcessInfo.processInfo.operatingSystemVersionString

        let decks = try await environment.decks.decks()
        report.activeDecks = decks.count { $0.status == .active }
        report.completedDecks = decks.count { $0.status == .completed }
        report.archivedDecks = decks.count { $0.status == .archived }
        report.recentlyDeletedDecks = try await environment.decks.deletedDecks().count
        for deck in decks {
            let cards = try await environment.cards.cards(deckID: deck.id)
            report.cards += cards.count
            report.suspendedCards += cards.count { $0.suspended }
            let events = try await environment.reviews.events(deckID: deck.id)
            report.sessionReviews += events.count { $0.mode == .session }
            report.ambientReviews += events.count { $0.mode == .ambient }
        }
        report.scheduledCards = try await environment.reviews.memoryStates().count

        if let snapshots = try environment.snapshots?.snapshots() {
            report.backupsKept = snapshots.count
            report.lastBackup = snapshots.first?.takenAt
        }
        let settings = environment.gradingSettings
        report.hasAPIKey = try environment.apiKeys.load()?.isEmpty == false
        report.model = settings.model.rawValue
        report.spentThisMonth = settings.spent(inMonthOf: environment.clock.now)
        report.monthlyCap = settings.monthlyCap
        return report
    }
}
