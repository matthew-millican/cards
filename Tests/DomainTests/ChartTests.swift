import Testing

@testable import Domain

@Suite("Charts in card text")
struct ChartTests {
    private let line = """
        {"type": "line", "title": "Loss", "illustrative": true, "x": {"label": "Epoch"}, "y": {"label": "Loss"},
         "series": [{"name": "Training", "points": [{"x": 1, "y": 2.1}, {"x": 10, "y": 0.3}]},
                    {"name": "Validation", "points": [{"x": 1, "y": 2.2}, {"x": 10, "y": 1.4}]}],
         "marks": [{"axis": "x", "value": 5, "label": "Overfitting starts"}]}
        """

    private func reason(_ json: String) -> String? {
        if case .failure(let problem) = ChartSpec.parse(json) { problem.reason } else { nil }
    }

    /// A chart of one series with `points` points, of `type`, whose x values are `x`.
    private func chart(_ type: String = "line", x: [String], marks: String = "[]") -> String {
        let points = x.enumerated().map { "{\"x\": \($0.element), \"y\": \($0.offset)}" }.joined(separator: ", ")
        return """
            {"type": "\(type)", "x": {"label": "x"}, "y": {"label": "y"},
             "series": [{"name": "A", "points": [\(points)]}], "marks": \(marks)}
            """
    }

    @Test("a line, bar or scatter chart is read, with its title, series and marks")
    func reads() throws {
        let spec = try ChartSpec.parse(line).get()
        #expect(spec.type == .line)
        #expect(spec.title == "Loss")
        #expect(spec.illustrative == true)
        #expect(spec.series.map(\.name) == ["Training", "Validation"])
        #expect(spec.marks?.first == ChartSpec.Mark(axis: .x, value: .number(5), label: "Overfitting starts"))

        let bars = try ChartSpec.parse(chart("bar", x: ["\"Mon\"", "\"Tue\""])).get()
        #expect(bars.hasCategories)
        #expect(try !ChartSpec.parse(chart("scatter", x: ["1", "2.5"])).get().hasCategories)
    }

    @Test("a chart that breaks the rules is refused with a reason")
    func refused() {
        #expect(reason("not json") == "It is not a chart description the app can read.")
        #expect(reason(#"{"type": "pie", "x": {"label": "a"}, "y": {"label": "b"}, "series": []}"#) != nil)
        #expect(reason(chart(x: [])) == "Every series needs at least one point.")
        #expect(reason(chart(x: (0...100).map(String.init))) == "A chart has at most 100 points in all.")
        #expect(reason(chart(x: ["\"Mon\""])) == "A line chart needs numbers for its x values.")
        #expect(reason(chart("bar", x: ["1", "\"Tue\""])) == "The x values must be all numbers or all names.")
        let wrongMark = chart(x: ["1"], marks: #"[{"axis": "y", "value": "high", "label": "Too high"}]"#)
        #expect(reason(wrongMark) == "The mark \"Too high\" is not on the chart's axes.")
    }

    @Test("one to four series")
    func seriesCount() {
        let series = (1...5).map { #"{"name": "S\#($0)", "points": [{"x": 1, "y": 1}]}"# }
        func chart(_ count: Int) -> String {
            let chosen = series.prefix(count).joined(separator: ",")
            return #"{"type": "line", "x": {"label": "x"}, "y": {"label": "y"}, "series": [\#(chosen)]}"#
        }
        #expect(reason(chart(0)) == "A chart has 1 to 4 series.")
        #expect(reason(chart(4)) == nil)
        #expect(reason(chart(5)) == "A chart has 1 to 4 series.")
    }

    @Test("a chart written as a block reads back the same")
    func block() throws {
        let spec = try ChartSpec.parse(line).get()
        let block = spec.block
        #expect(block.hasPrefix("```chart\n") && block.hasSuffix("\n```"))
        let json = String(block.dropFirst("```chart\n".count).dropLast("\n```".count))
        #expect(try ChartSpec.parse(json).get() == spec)
    }

    @Test("its stand-in names it when it has a title")
    func placeholder() {
        #expect(ChartSpec.placeholder(titled: "Loss") == "[chart: Loss]")
        #expect(ChartSpec.placeholder(titled: "  ") == "[chart]")
        #expect(ChartSpec.placeholder(titled: nil) == "[chart]")
    }
}
