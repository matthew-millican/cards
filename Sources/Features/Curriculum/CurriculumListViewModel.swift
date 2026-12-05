public import Domain
public import Observation

/// The curriculum checks in the sidebar, newest first.
@MainActor
@Observable
public final class CurriculumListViewModel: ViewModel {
    public private(set) var checks: [CurriculumCheck] = []
    public private(set) var hasLoaded = false
    public var errorMessage: String?
    let changes: ChangeTracker
    private let repository: any CurriculumCheckRepository

    public init(environment: AppEnvironment, changes: ChangeTracker) {
        repository = environment.curriculumChecks
        self.changes = changes
    }

    public func load() async {
        await attempt { checks = try await repository.curriculumChecks() }
        hasLoaded = true
    }

    public func delete(_ check: CurriculumCheck) async {
        await mutate { try await repository.deleteCurriculumCheck(id: check.id) }
    }

    /// "24 topics · 3 missing", as the AI found them.
    static func topicSummary(of check: CurriculumCheck) -> String {
        let topics = check.topics.count.counted("topic")
        let missing = check.topics.count { $0.coverage == .missing }
        return missing == 0 ? "\(topics), none missing" : "\(topics) · \(missing) missing"
    }
}
