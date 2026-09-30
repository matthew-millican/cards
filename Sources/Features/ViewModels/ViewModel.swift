import Domain

/// Plumbing shared by the view models: a user-facing error message, and change notification after writes.
@MainActor
protocol ViewModel: AnyObject {
    var errorMessage: String? { get set }
    var changes: ChangeTracker { get }
}

extension ViewModel {
    /// Runs `work`. On failure, shows the error and returns false.
    @discardableResult
    func attempt(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch {
            errorMessage = (error as? AppError)?.userMessage ?? "Something went wrong."
            return false
        }
    }

    /// Like `attempt`, and tells other screens that the data changed.
    @discardableResult
    func mutate(_ work: () async throws -> Void) async -> Bool {
        let succeeded = await attempt(work)
        if succeeded { changes.didChange() }
        return succeeded
    }
}
