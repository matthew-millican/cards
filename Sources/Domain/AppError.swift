/// Errors that can be surfaced to the user. Internal failures are wrapped into one of these at module
/// boundaries; never expose raw underlying errors.
public enum AppError: Error, Sendable, Equatable {
    case validation(String)
    case notFound
    case storage(String)
    case grading(GradingProblem)

    public var userMessage: String {
        switch self {
        case .validation(let message): message
        case .notFound: "That item could not be found."
        case .storage:
            "Something went wrong with your library. Try again, or check Diagnostics in Settings."
        case .grading(let problem): problem.message
        }
    }
}
