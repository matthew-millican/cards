import Charts
import Domain
import SwiftUI

/// A chart from card text, drawn with Swift Charts in the theme's colours and at the user's text size; or, when the
/// description cannot be drawn, a line saying why.
struct ChartBlockView: View {
    /// The chart's height at the standard text size; it grows with the text.
    private static let height: CGFloat = 200
    /// Text sizes at the standard text size: axis and mark labels, the title, and a chart that can't be drawn.
    private static let labelSize: CGFloat = 11
    private static let titleSize: CGFloat = 15
    private static let problemSize: CGFloat = 14
    /// Colours for up to `ChartSpec.maxSeries` series, from the theme, so they suit light and dark alike.
    private static let seriesStyles: [ThemeStyle] = [.accentText, .highlight, .success, .danger]

    let json: String
    @Environment(\.textScale) private var scale

    var body: some View {
        switch ChartSpec.parse(json) {
        case .success(let spec):
            chart(spec)
        case .failure(let problem):
            Label("Chart can't be drawn: \(problem.reason)", systemImage: "chart.xyaxis.line")
                .font(.system(size: Self.problemSize * scale))
                .foregroundStyle(.danger)
        }
    }

    private func chart(_ spec: ChartSpec) -> some View {
        ScaledVStack(alignment: .leading, spacing: 6) {
            if let title = spec.title, !title.isEmpty {
                Text(title).font(.system(size: Self.titleSize * scale, weight: .semibold))
            }
            Chart {
                ForEach(Array(spec.series.enumerated()), id: \.offset) { _, series in
                    ForEach(Array(series.points.enumerated()), id: \.offset) { _, point in
                        mark(for: point, in: series, of: spec)
                    }
                }
                ForEach(Array((spec.marks ?? []).enumerated()), id: \.offset) { _, mark in
                    rule(for: mark, of: spec)
                }
            }
            .chartXAxisLabel(spec.x.label)
            .chartYAxisLabel(spec.y.label)
            .chartXAxis { AxisMarks { axisMark } }
            .chartYAxis { AxisMarks { axisMark } }
            .chartForegroundStyleScale(
                domain: spec.series.map(\.name), range: Array(Self.seriesStyles.prefix(spec.series.count))
            )
            .chartLegend(spec.series.count > 1 ? .visible : .hidden)
            .font(.system(size: Self.labelSize * scale))
            .frame(height: Self.height * scale)
            if spec.illustrative == true {
                Text("Illustrative: the shape matters, not the numbers.")
                    .font(.system(size: Self.labelSize * scale))
                    .foregroundStyle(.secondaryText)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.description(of: spec))
    }

    @AxisMarkBuilder
    private var axisMark: some AxisMark {
        AxisGridLine()
        AxisTick()
        AxisValueLabel().font(.system(size: Self.labelSize * scale))
    }

    @ChartContentBuilder
    private func mark(
        for point: ChartSpec.Point, in series: ChartSpec.Series, of spec: ChartSpec
    ) -> some ChartContent {
        let y = PlottableValue.value(spec.y.label, point.y)
        switch (spec.type, point.x) {
        case (.bar, .category(let x)):
            BarMark(x: .value(spec.x.label, x), y: y)
                .foregroundStyle(by: .value("Series", series.name))
                .position(by: .value("Series", series.name))
        case (.bar, .number(let x)):
            BarMark(x: .value(spec.x.label, x), y: y)
                .foregroundStyle(by: .value("Series", series.name))
                .position(by: .value("Series", series.name))
        case (.line, .number(let x)):
            LineMark(x: .value(spec.x.label, x), y: y)
                .foregroundStyle(by: .value("Series", series.name))
                .symbol(by: .value("Series", series.name))
        case (.scatter, .number(let x)):
            PointMark(x: .value(spec.x.label, x), y: y)
                .foregroundStyle(by: .value("Series", series.name))
        case (.line, .category), (.scatter, .category):
            // Refused when the chart is read (`ChartSpec.problem`), so never drawn.
            PointMark(x: .value(spec.x.label, 0), y: y).opacity(0)
        }
    }

    @ChartContentBuilder
    private func rule(for mark: ChartSpec.Mark, of spec: ChartSpec) -> some ChartContent {
        switch (mark.axis, mark.value) {
        case (.x, .number(let x)):
            RuleMark(x: .value(spec.x.label, x)).ruled(mark.label, size: Self.labelSize * scale)
        case (.x, .category(let x)):
            RuleMark(x: .value(spec.x.label, x)).ruled(mark.label, size: Self.labelSize * scale)
        case (.y, .number(let y)):
            RuleMark(y: .value(spec.y.label, y)).ruled(mark.label, size: Self.labelSize * scale)
        case (.y, .category):
            // Refused when the chart is read (`ChartSpec.problem`), so never drawn.
            RuleMark(y: .value(spec.y.label, 0)).opacity(0)
        }
    }

    /// What VoiceOver says before the chart's own elements: "Line chart, Training loss: Loss against Epoch, 2 series,
    /// Training and Validation. Illustrative."
    static func description(of spec: ChartSpec) -> String {
        let kind = "\(spec.type.rawValue.capitalized) chart"
        let named = spec.title.flatMap { $0.isEmpty ? nil : "\(kind), \($0)" } ?? kind
        let names = ListFormatter.localizedString(byJoining: spec.series.map(\.name))
        let series = spec.series.count == 1 ? "" : ", \(spec.series.count) series, \(names)"
        let illustrative = spec.illustrative == true ? " Illustrative." : ""
        return "\(named): \(spec.y.label) against \(spec.x.label)\(series).\(illustrative)"
    }
}

extension RuleMark {
    /// A dashed line with its label at the top.
    fileprivate func ruled(_ label: String, size: CGFloat) -> some ChartContent {
        foregroundStyle(ThemeStyle.secondaryText)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .annotation(position: .top, alignment: .leading) {
                Text(label).font(.system(size: size)).foregroundStyle(.secondaryText)
            }
    }
}
