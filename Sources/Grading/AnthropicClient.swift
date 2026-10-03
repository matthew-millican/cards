import Domain
import Foundation

/// Sends a request to the Anthropic Messages API for the AI features, with the user's key, the model they chose and
/// their monthly spend limit. Each feature supplies its own instructions and reply format.
struct AnthropicClient {
    /// What the model replied, and which model that was.
    struct Reply {
        let text: String
        let model: GradingModel
    }

    private let keys: any APIKeyStore
    private let settings: GradingSettings
    private let http: any HTTPClient
    private let clock: any AppClock
    private let retryDelays: [Duration]

    /// `retryDelays` is how long to wait before each retry of a request that failed for a temporary reason.
    init(
        keys: any APIKeyStore, settings: GradingSettings, http: any HTTPClient, clock: any AppClock,
        retryDelays: [Duration]
    ) {
        self.keys = keys
        self.settings = settings
        self.http = http
        self.clock = clock
        self.retryDelays = retryDelays
    }

    /// Asks the model for a reply in the JSON `schema`. Throws `AppError.grading` if that cannot be done.
    func complete(system: String, user: String, schema: [String: Any]) async throws -> Reply {
        guard let key = try keys.load(), !key.isEmpty else { throw AppError.grading(.noAPIKey) }
        let now = clock.now
        guard settings.spent(inMonthOf: now) < settings.monthlyCap else { throw AppError.grading(.spendLimitReached) }

        let model = settings.model
        let data = try await send(
            try messageRequest(system: system, user: user, schema: schema, model: model, key: key))
        guard let reply = try? Self.decoder.decode(MessagesReply.self, from: data) else {
            throw AppError.grading(.unusableResponse)
        }
        // The reply is paid for even if it turns out to be unusable.
        settings.addSpend(
            model.cost(inputTokens: reply.usage.inputTokens, outputTokens: reply.usage.outputTokens), at: now)
        guard reply.stopReason == "end_turn", let text = reply.content.first(where: { $0.type == "text" })?.text else {
            throw AppError.grading(.unusableResponse)
        }
        return Reply(text: text, model: model)
    }

    /// The reply's text read as `Fields`, or `unusableResponse` if it is not in the format asked for.
    func fields<Fields: Decodable>(_ type: Fields.Type, in reply: Reply) throws -> Fields {
        guard let fields = try? Self.decoder.decode(type, from: Data(reply.text.utf8)) else {
            throw AppError.grading(.unusableResponse)
        }
        return fields
    }

    /// Checks that `key` is accepted, without spending anything.
    func verifyKey(_ key: String) async throws {
        var request = Self.request(to: "/v1/models?limit=1", key: key)
        request.httpMethod = "GET"
        _ = try await send(request)
    }

    // MARK: Request

    private func messageRequest(
        system: String, user: String, schema: [String: Any], model: GradingModel, key: String
    ) throws -> URLRequest {
        var outputConfig: [String: Any] = ["format": ["type": "json_schema", "schema": schema]]
        if let effort = model.effort { outputConfig["effort"] = effort }
        // Room for any thinking the model does before it writes its reply, which counts towards this limit.
        let body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 4096,
            "system": system,
            "messages": [["role": "user", "content": user]],
            "output_config": outputConfig,
        ]
        var urlRequest = Self.request(to: "/v1/messages", key: key)
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
        return urlRequest
    }

    private static func request(to path: String, key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com" + path) ?? URL(fileURLWithPath: "/"))
        request.timeoutInterval = 30
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        return request
    }

    // MARK: Sending

    /// Sends the request, retrying after temporary failures, and returns the body of a successful response.
    private func send(_ request: URLRequest) async throws -> Data {
        for delay in retryDelays {
            let result = await attempt(request)
            if case .success(let data) = result { return data }
            if case .failure(let problem) = result, !problem.isTemporary { throw AppError.grading(problem) }
            try await Task.sleep(for: delay)
        }
        switch await attempt(request) {
        case .success(let data): return data
        case .failure(let problem): throw AppError.grading(problem)
        }
    }

    private func attempt(_ request: URLRequest) async -> Result<Data, GradingProblem> {
        do {
            let (data, response) = try await http.send(request)
            if response.statusCode == 200 { return .success(data) }
            return .failure(Self.problem(forStatus: response.statusCode))
        } catch let error as URLError {
            switch error.code {
            case .timedOut: return .failure(.timedOut)
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return .failure(.offline)
            default: return .failure(.serviceUnavailable)
            }
        } catch {
            return .failure(.serviceUnavailable)
        }
    }

    private static func problem(forStatus status: Int) -> GradingProblem {
        switch status {
        case 401, 403: .invalidAPIKey
        case 429: .rateLimited
        case 500...599: .serviceUnavailable
        case 400, 402, 404, 413: .requestRejected
        default: .unusableResponse
        }
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()
}

/// The parts of a Messages API reply that are read.
private struct MessagesReply: Decodable {
    let content: [ContentBlock]
    let usage: TokenUsage
    let stopReason: String?
}

private struct ContentBlock: Decodable {
    let type: String
    let text: String?
}

private struct TokenUsage: Decodable {
    let inputTokens: Int
    let outputTokens: Int
}

extension GradingProblem {
    /// Worth trying again after a short wait.
    fileprivate var isTemporary: Bool {
        switch self {
        case .rateLimited, .serviceUnavailable, .timedOut: true
        case .noAPIKey, .invalidAPIKey, .offline, .spendLimitReached, .requestRejected, .unusableResponse: false
        }
    }
}
