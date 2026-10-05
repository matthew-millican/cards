import Domain

/// A view model that can show the user an error message.
@MainActor
protocol ErrorReporting: AnyObject {
    var errorMessage: String? { get set }
}

extension ErrorReporting {
    /// Runs `work`. On failure, shows the error and returns false. Cancellation, such as a screen closing while it
    /// loads, is not shown as an error.
    @discardableResult
    func attempt(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch is CancellationError {
            return false
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    static func message(for error: any Error) -> String {
        (error as? AppError)?.userMessage ?? "Something went wrong."
    }
}

/// A view model whose writes change data other screens show.
@MainActor
protocol ViewModel: ErrorReporting {
    var changes: ChangeTracker { get }
}

extension ViewModel {
    /// Like `attempt`, and tells other screens that the data changed.
    @discardableResult
    func mutate(_ work: () async throws -> Void) async -> Bool {
        let succeeded = await attempt(work)
        if succeeded { changes.didChange() }
        return succeeded
    }
}
