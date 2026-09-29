/// Errors that can be surfaced to the user. Internal failures are wrapped
/// into one of these at module boundaries; never expose raw underlying errors.
public enum AppError: Error, Sendable, Equatable {
    case validation(String)
    case notFound
    case storage(String)
    case network(String)
    case grading(String)

    public var userMessage: String {
        switch self {
        case .validation(let message): message
        case .notFound: "That item could not be found."
        case .storage: "Something went wrong saving your data."
        case .network: "The network request failed. Check your connection."
        case .grading: "The answer could not be graded right now."
        }
    }
}
