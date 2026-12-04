import Foundation

/// A chart in card text: a line, bar or scatter chart written as JSON in a ```` ```chart ```` block, and drawn natively
/// (ADR-012). The same shape is what the card generator returns, so both are read by this one type.
public struct ChartSpec: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case line
        case bar
        case scatter
    }

    /// A value on the x axis, or a mark's position: a number, or for a bar chart a category such as "Monday".
    public enum Value: Codable, Equatable, Hashable, Sendable {
        case number(Double)
        case category(String)

        public init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let number = try? value.decode(Double.self) {
                self = .number(number)
            } else {
                self = .category(try value.decode(String.self))
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var value = encoder.singleValueContainer()
            switch self {
            case .number(let number): try value.encode(number)
            case .category(let category): try value.encode(category)
            }
        }

        var isNumber: Bool {
            if case .number = self { true } else { false }
        }
    }

    public struct Axis: Codable, Equatable, Sendable {
        public var label: String

        public init(label: String) {
            self.label = label
        }
    }

    public struct Point: Codable, Equatable, Sendable {
        public var x: Value
        public var y: Double

        public init(x: Value, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct Series: Codable, Equatable, Sendable {
        public var name: String
        public var points: [Point]

        public init(name: String, points: [Point]) {
            self.name = name
            self.points = points
        }
    }

    /// Which axis a mark is placed on.
    public enum MarkAxis: String, Codable, Sendable {
        case x
        case y
    }

    /// A labelled line across the chart: upright at an x value, or level at a y value.
    public struct Mark: Codable, Equatable, Sendable {
        public var axis: MarkAxis
        public var value: Value
        public var label: String

        public init(axis: MarkAxis, value: Value, label: String) {
            self.axis = axis
            self.value = value
            self.label = label
        }
    }

    public var type: Kind
    public var title: String?
    /// True when the shape matters and the numbers are made up to show it, not taken from a source.
    public var illustrative: Bool?
    public var x: Axis
    public var y: Axis
    public var series: [Series]
    public var marks: [Mark]?

    public init(
        type: Kind, title: String? = nil, illustrative: Bool? = nil, x: Axis, y: Axis, series: [Series],
        marks: [Mark]? = nil
    ) {
        self.type = type
        self.title = title
        self.illustrative = illustrative
        self.x = x
        self.y = y
        self.series = series
        self.marks = marks
    }

    /// Kept small enough to read on a phone.
    public static let maxSeries = 4
    public static let maxPoints = 100

    /// The chart a block's JSON describes, or why it cannot be drawn.
    public static func parse(_ json: String) -> Result<ChartSpec, ChartProblem> {
        let spec: ChartSpec
        do {
            spec = try JSONDecoder().decode(ChartSpec.self, from: Data(json.utf8))
        } catch {
            return .failure(ChartProblem(reason: "It is not a chart description the app can read."))
        }
        if let problem = spec.problem { return .failure(problem) }
        return .success(spec)
    }

    /// Why the chart cannot be drawn, if it breaks the rules that keep it readable; nil if it is fine.
    public var problem: ChartProblem? {
        let points = series.flatMap(\.points)
        let reason: String? =
            if series.isEmpty || series.count > Self.maxSeries {
                "A chart has 1 to \(Self.maxSeries) series."
            } else if series.contains(where: \.points.isEmpty) {
                "Every series needs at least one point."
            } else if points.count > Self.maxPoints {
                "A chart has at most \(Self.maxPoints) points in all."
            } else if !points.allSatisfy(\.y.isFinite) {
                "Every y value must be a number."
            } else if !hasConsistentX(points) {
                type == .bar
                    ? "The x values must be all numbers or all names."
                    : "A \(type.rawValue) chart needs numbers for its x values."
            } else if let mark = (marks ?? []).first(where: { !fits($0) }) {
                "The mark \"\(mark.label)\" is not on the chart's axes."
            } else {
                nil
            }
        return reason.map(ChartProblem.init)
    }

    /// The chart as a block for card text.
    public var block: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = (try? encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "```chart\n\(json)\n```"
    }

    /// Whether the x values are categories, as only a bar chart's may be.
    public var hasCategories: Bool {
        series.flatMap(\.points).contains { !$0.x.isNumber }
    }

    /// A short stand-in for where a chart cannot be drawn: "[chart: Training loss]", or "[chart]" without a title.
    public static func placeholder(titled title: String?) -> String {
        guard let title = title?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return "[chart]" }
        return "[chart: \(title)]"
    }

    private func hasConsistentX(_ points: [Point]) -> Bool {
        let numbers = points.filter(\.x.isNumber).count
        return type == .bar ? numbers == 0 || numbers == points.count : numbers == points.count
    }

    private func fits(_ mark: Mark) -> Bool {
        switch mark.axis {
        case .y: mark.value.isNumber
        case .x: mark.value.isNumber == !hasCategories
        }
    }
}

/// Why a chart cannot be drawn, for the card and the editor.
public struct ChartProblem: Error, Equatable, Sendable {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }
}
