import SwiftUI

/// A deck's tags as chips on one line. When they do not all fit, the last ones are replaced by a count of how many
/// are hidden: `maths` `+ 2 more`.
struct TagSummary: View {
    let tags: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((0...tags.count).reversed(), id: \.self) { shown in line(showing: shown) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tags: " + tags.joined(separator: ", "))
    }

    private func line(showing shown: Int) -> some View {
        ScaledHStack(spacing: 4) {
            ForEach(tags.prefix(shown), id: \.self) { tag in
                // The chip keeps its own text colour, so it stays readable on a selected row.
                Text(tag)
                    .foregroundStyle(.primaryText)
                    .scaledPadding(.horizontal, 6)
                    .scaledPadding(.vertical, 2)
                    .background(.chip, in: Capsule())
            }
            if let more = Self.moreLabel(for: tags, showing: shown) { Text(more) }
        }
        // Fixed width, so a line that is too long does not fit, instead of being cut off with "…".
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }

    /// How many tags are left out when only the first `shown` are drawn; nil when none are.
    nonisolated static func moreLabel(for tags: [String], showing shown: Int) -> String? {
        shown < tags.count ? "+ \(tags.count - shown) more" : nil
    }
}
