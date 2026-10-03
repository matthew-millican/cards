/// The models that can grade answers. Each is known to support structured output and has a known price.
public enum GradingModel: String, CaseIterable, Sendable {
    case haiku = "claude-haiku-4-5"
    case sonnet = "claude-sonnet-5-5"

    public var displayName: String {
        switch self {
        case .haiku: "Claude Haiku 4.5 (cheapest)"
        case .sonnet: "Claude Sonnet 5.5"
        }
    }

    /// How hard the model thinks before answering, where the model takes the setting. Grading needs little.
    public var effort: String? {
        switch self {
        case .haiku: nil
        case .sonnet: "low"
        }
    }

    /// US dollars per million input tokens.
    public var inputPrice: Double {
        switch self {
        case .haiku: 1
        case .sonnet: 2
        }
    }

    /// US dollars per million output tokens.
    public var outputPrice: Double {
        switch self {
        case .haiku: 5
        case .sonnet: 10
        }
    }

    /// For example "$1 in, $5 out per million tokens".
    public var priceDescription: String {
        "$\(inputPrice.formatted()) in, $\(outputPrice.formatted()) out per million tokens"
    }

    public func cost(inputTokens: Int, outputTokens: Int) -> Double {
        (Double(inputTokens) * inputPrice + Double(outputTokens) * outputPrice) / 1_000_000
    }
}
