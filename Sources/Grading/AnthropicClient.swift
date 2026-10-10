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

    /// One part of the user's message.
    enum Content {
        case text(String)
        /// A PDF, which the model reads as text and as page images.
        case pdf(Data)
    }

    /// What is asked of the model: instructions, the message, the reply format, and how long a reply may be.
    struct Request {
        let system: String
        let content: [Content]
        let schema: [String: Any]
        let model: GradingModel
        /// Room for any thinking the model does before it writes its reply, which counts towards this limit.
        let maxTokens: Int
        /// Read the reply as it is written, for replies long enough to outlast a quiet connection.
        var isStreamed = false
    }

    /// Enough for a graded answer or a rewritten card, with room to think.
    static let shortReplyTokens = 4096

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

    /// Asks the grading model for a short reply in the JSON `schema`. Throws `AppError.grading` if that cannot be
    /// done.
    func complete(system: String, user: String, schema: [String: Any]) async throws -> Reply {
        try await complete(
            Request(
                system: system, content: [.text(user)], schema: schema, model: settings.model,
                maxTokens: Self.shortReplyTokens))
    }

    /// Sends `request` and returns the reply's text. The reply is paid for, and counted towards the monthly limit,
    /// even if it turns out to be unusable. Throws `AppError.grading` if a usable reply cannot be had.
    func complete(_ request: Request) async throws -> Reply {
        let key = try loadKey()
        let now = clock.now
        guard settings.spent(inMonthOf: now) < settings.monthlyCap else { throw AppError.grading(.spendLimitReached) }

        let urlRequest = try Self.request(to: "/v1/messages", key: key, body: messageBody(request))
        let data = try await sendWithSavedKey(urlRequest, isStreamed: request.isStreamed)
        let decoded =
            request.isStreamed
            ? Self.reply(fromEventStream: data)
            : try? Self.decoder.decode(MessagesReply.self, from: data)
        guard let reply = decoded else { throw AppError.grading(.unusableResponse) }
        settings.addSpend(
            request.model.cost(inputTokens: reply.usage.inputTokens, outputTokens: reply.usage.outputTokens), at: now)
        guard reply.stopReason == "end_turn", let text = reply.content.first(where: { $0.type == "text" })?.text else {
            throw AppError.grading(.unusableResponse)
        }
        return Reply(text: text, model: request.model)
    }

    /// How many input tokens `request` would use, counted by the API without generating or charging anything.
    func countInputTokens(_ request: Request) async throws -> Int {
        let key = try loadKey()
        var body = messageBody(request)
        // The counting endpoint takes the message, not the settings for the reply.
        for setting in ["max_tokens", "output_config", "stream"] { body[setting] = nil }
        let data = try await sendWithSavedKey(
            try Self.request(to: "/v1/messages/count_tokens", key: key, body: body), isStreamed: false)
        guard let count = try? Self.decoder.decode(TokenCount.self, from: data) else {
            throw AppError.grading(.unusableResponse)
        }
        return count.inputTokens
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
        _ = try await send(request, isStreamed: false)
    }

    // MARK: Request

    private func loadKey() throws -> String {
        guard let key = try keys.load(), !key.isEmpty else { throw AppError.grading(.noAPIKey) }
        // A key known to be refused is not sent again: the user is told at once, and Settings checks it afresh.
        guard settings.keyRejectedAt == nil else { throw AppError.grading(.invalidAPIKey) }
        return key
    }

    private func messageBody(_ request: Request) -> [String: Any] {
        var outputConfig: [String: Any] = ["format": ["type": "json_schema", "schema": request.schema]]
        if let effort = request.model.effort { outputConfig["effort"] = effort }
        var body: [String: Any] = [
            "model": request.model.rawValue,
            "max_tokens": request.maxTokens,
            "system": request.system,
            "messages": [["role": "user", "content": request.content.map(Self.block)]],
            "output_config": outputConfig,
        ]
        if request.isStreamed { body["stream"] = true }
        return body
    }

    private static func block(_ content: Content) -> [String: Any] {
        switch content {
        case .text(let text):
            ["type": "text", "text": text]
        case .pdf(let data):
            [
                "type": "document",
                "source": ["type": "base64", "media_type": "application/pdf", "data": data.base64EncodedString()],
            ]
        }
    }

    private static func request(to path: String, key: String, body: [String: Any]) throws -> URLRequest {
        var request = request(to: path, key: key)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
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

    /// Sends a request made with the saved key, and remembers whether Anthropic accepted that key.
    private func sendWithSavedKey(_ request: URLRequest, isStreamed: Bool) async throws -> Data {
        do {
            let data = try await send(request, isStreamed: isStreamed)
            settings.keyRejectedAt = nil
            return data
        } catch {
            if case AppError.grading(.invalidAPIKey) = error { settings.keyRejectedAt = clock.now }
            throw error
        }
    }

    /// Sends the request, retrying after temporary failures, and returns the body of a successful response.
    private func send(_ request: URLRequest, isStreamed: Bool) async throws -> Data {
        for delay in retryDelays {
            let result = await attempt(request, isStreamed: isStreamed)
            if case .success(let data) = result { return data }
            if case .failure(let problem) = result, !problem.isTemporary { throw AppError.grading(problem) }
            try await Task.sleep(for: delay)
        }
        switch await attempt(request, isStreamed: isStreamed) {
        case .success(let data): return data
        case .failure(let problem): throw AppError.grading(problem)
        }
    }

    private func attempt(_ request: URLRequest, isStreamed: Bool) async -> Result<Data, GradingProblem> {
        do {
            let (data, response) = try await isStreamed ? http.stream(request) : http.send(request)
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
        case 400, 402, 404: .requestRejected
        case 413: .requestTooLarge
        default: .unusableResponse
        }
    }

    // MARK: Replies

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    /// A streamed reply put back together from its events: the text as it was written, the tokens used, and why it
    /// stopped. A stream that reported an error or never finished has no stop reason, but its tokens are still
    /// counted, since they are paid for.
    private static func reply(fromEventStream data: Data) -> MessagesReply? {
        var text = ""
        var usage = TokenUsage(inputTokens: 0, outputTokens: 0)
        var stopReason: String?
        guard let stream = String(bytes: data, encoding: .utf8) else { return nil }
        for line in stream.split(separator: "\n") where line.hasPrefix("data:") {
            guard let event = try? decoder.decode(StreamEvent.self, from: Data(line.dropFirst(5).utf8)) else {
                continue
            }
            switch event.type {
            case "message_start":
                usage.inputTokens = event.message?.usage.inputTokens ?? 0
            case "content_block_delta" where event.delta?.type == "text_delta":
                text += event.delta?.text ?? ""
            case "message_delta":
                stopReason = event.delta?.stopReason
                usage.outputTokens = event.usage?.outputTokens ?? usage.outputTokens
            case "error":
                return MessagesReply(content: [], usage: usage, stopReason: nil)
            default:
                break
            }
        }
        return MessagesReply(content: [ContentBlock(type: "text", text: text)], usage: usage, stopReason: stopReason)
    }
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
    var inputTokens: Int
    var outputTokens: Int
}

private struct TokenCount: Decodable {
    let inputTokens: Int
}

/// One event of a streamed reply. Only the parts that are read are listed.
private struct StreamEvent: Decodable {
    struct Message: Decodable {
        let usage: TokenUsage
    }

    struct Delta: Decodable {
        let type: String?
        let text: String?
        let stopReason: String?
    }

    struct OutputUsage: Decodable {
        let outputTokens: Int
    }

    let type: String
    let message: Message?
    let delta: Delta?
    let usage: OutputUsage?
}

extension GradingProblem {
    /// Worth trying again after a short wait.
    fileprivate var isTemporary: Bool {
        switch self {
        case .rateLimited, .serviceUnavailable, .timedOut: true
        case .noAPIKey, .invalidAPIKey, .offline, .spendLimitReached, .requestRejected, .requestTooLarge,
            .unusableResponse:
            false
        }
    }
}
