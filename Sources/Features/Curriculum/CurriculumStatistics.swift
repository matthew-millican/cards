import Domain
import SwiftUI

extension CurriculumReportViewModel.Group {
    /// The order of a bar's parts and its key: covered first, so a bar fills from the left as cards are added.
    static let barOrder: [Self] = [.covered, .needsWork, .partial, .missing]

    var symbol: String {
        switch self {
        case .missing: "xmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .needsWork: "arrow.clockwise.circle.fill"
        case .covered: "checkmark.circle.fill"
        }
    }

    var style: ThemeStyle {
        switch self {
        case .missing: .danger
        case .partial: .warning
        // The accent, not another warm colour, so it stands apart from Partly covered in every theme.
        case .needsWork: .accentFill
        case .covered: .success
        }
    }
}

extension CurriculumCoverage {
    static let barOrder: [Self] = [.covered, .partial, .missing]

    var group: CurriculumReportViewModel.Group {
        switch self {
        case .covered: .covered
        case .partial: .partial
        case .missing: .missing
        }
    }
}

/// How many of the guide's topics are in each group: a key with the counts, then a bar for all the topics and one
/// for each of the guide's sections.
struct CoverageView: View {
    let coverage: [CurriculumReportViewModel.Coverage]

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 12) {
            if let all = coverage.first {
                FlowLayout(spacing: 12) {
                    ForEach(CurriculumReportViewModel.Group.barOrder, id: \.self) { group in
                        Label("\(group.title) \(all.counts[group] ?? 0)", systemImage: group.symbol)
                            .foregroundStyle(group.style)
                    }
                }
                .scaledFont(.callout)
                .accessibilityElement(children: .combine)
            }
            ForEach(coverage) { part in
                ScaledVStack(alignment: .leading, spacing: 4) {
                    ScaledHStack(spacing: 8) {
                        Text(part.name).scaledFont(.callout, weight: .semibold)
                        Spacer(minLength: 0)
                        Text(total(part).counted("topic")).scaledFont(.callout).foregroundStyle(.secondaryText)
                    }
                    ProportionBar(
                        parts: CurriculumReportViewModel.Group.barOrder.map {
                            .init(value: Double(part.counts[$0] ?? 0), style: $0.style)
                        })
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(part.name)
                .accessibilityValue(summary(part))
            }
        }
    }

    private func total(_ part: CurriculumReportViewModel.Coverage) -> Int {
        part.counts.values.reduce(0, +)
    }

    /// "3 covered, 1 needs work, 2 missing"
    private func summary(_ part: CurriculumReportViewModel.Coverage) -> String {
        CurriculumReportViewModel.Group.barOrder.compactMap { group in
            part.counts[group].map { "\($0) \(group.title.lowercased())" }
        }
        .joined(separator: ", ")
    }
}

/// Each topic with cards, by how well its cards are remembered.
struct RememberedView: View {
    let topics: [CurriculumReportViewModel.TopicRow]

    var body: some View {
        PanelRows(items: topics) { row in
            let recall = row.recall ?? 0
            let percent = "\(Int((recall * 100).rounded()))%"
            ScaledVStack(alignment: .leading, spacing: 4) {
                ScaledHStack(spacing: 8) {
                    Text(row.topic.title)
                    Spacer(minLength: 0)
                    Text(percent).monospacedDigit().foregroundStyle(.secondaryText)
                }
                ProportionBar(
                    parts: [.init(value: recall, style: row.group == .needsWork ? row.group.style : .success)],
                    total: 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(row.topic.title)
            .accessibilityValue("\(percent) remembered")
        }
    }
}

/// Every check of the same guide, oldest first: how many of its topics the cards covered then.
struct HistoryView: View {
    let history: [CurriculumReportViewModel.PastCheck]
    /// The check whose report this is.
    let currentID: UUID

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 12) {
                ForEach(CurriculumCoverage.barOrder.map(\.group), id: \.self) { group in
                    Label(group.title, systemImage: group.symbol).foregroundStyle(group.style)
                }
            }
            .scaledFont(.callout)
            .accessibilityHidden(true)
            PanelRows(items: history) { past in
                let date = past.checkedAt.formatted(date: .abbreviated, time: .shortened)
                let covered = "\(past.counts[.covered] ?? 0) of \(past.counts.values.reduce(0, +)) covered"
                ScaledVStack(alignment: .leading, spacing: 4) {
                    ScaledHStack(spacing: 8) {
                        Text(past.id == currentID ? "\(date) (this check)" : date)
                        Spacer(minLength: 0)
                        Text(covered).foregroundStyle(.secondaryText)
                    }
                    .scaledFont(.callout)
                    ProportionBar(
                        parts: CurriculumCoverage.barOrder.map {
                            .init(value: Double(past.counts[$0] ?? 0), style: $0.group.style)
                        })
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(date)
                .accessibilityValue(
                    CurriculumCoverage.barOrder.map { "\(past.counts[$0] ?? 0) \($0.group.title.lowercased())" }
                        .joined(separator: ", "))
            }
        }
    }
}

/// A bar split into coloured parts in proportion to their values, out of `total` (their sum when nil). What is left
/// over shows the bar's empty colour.
struct ProportionBar: View {
    struct Part {
        let value: Double
        let style: ThemeStyle
    }

    private static let height: CGFloat = 10

    let parts: [Part]
    var total: Double?

    var body: some View {
        let whole = total ?? parts.map(\.value).reduce(0, +)
        GeometryReader { bar in
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Rectangle().fill(part.style).frame(width: whole > 0 ? bar.size.width * part.value / whole : 0)
                }
            }
        }
        .scaledFrame(minHeight: Self.height, maxHeight: Self.height)
        .background(.chip)
        .clipShape(Capsule())
    }
}
