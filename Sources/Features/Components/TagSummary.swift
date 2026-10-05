import SwiftUI

/// A deck's tags on one line, such as `#maths #exam`. When they do not all fit, the last ones are replaced by a count
/// of how many are hidden: `#maths + 2 more`.
struct TagSummary: View {
    let tags: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((0...tags.count).reversed(), id: \.self) { shown in line(showing: shown) }
        }
        .accessibilityLabel("Tags: " + tags.joined(separator: ", "))
    }

    private func line(showing shown: Int) -> some View {
        // Fixed width, so a line that is too long does not fit, instead of being cut off with "…".
        Text(Self.text(for: tags, showing: shown)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }

    /// The first `shown` tags, then how many are left out.
    nonisolated static func text(for tags: [String], showing shown: Int) -> String {
        var parts = tags.prefix(shown).map { "#\($0)" }
        if shown < tags.count { parts.append("+ \(tags.count - shown) more") }
        return parts.joined(separator: " ")
    }
}
