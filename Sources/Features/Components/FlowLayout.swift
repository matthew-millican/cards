import SwiftUI

/// Marks the one child of a `FlowLayout` that expands and collapses it, such as a "Show all" button.
private struct FlowToggleKey: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    /// Makes this the "Show all" control of the `FlowLayout` it is in. It is shown only when lines are being hidden.
    func flowToggle() -> some View {
        layoutValue(key: FlowToggleKey.self, value: true)
    }
}

/// Where each item goes when laid out left to right, wrapping onto new lines within `width`.
struct FlowArrangement {
    let width: CGFloat
    let spacing: CGFloat
    var maxLines: Int?
    var isExpanded = false

    /// Positions for `sizes`, in order, with nil for an item that is hidden. `toggle` is the size of the "Show all"
    /// control, if there is one.
    ///
    /// When everything fits in `maxLines` lines the toggle is hidden. Otherwise, collapsed, the items that do not fit
    /// are hidden and the toggle ends the last line; expanded, every item is shown and the toggle follows them.
    func positions(of sizes: [CGSize], toggle: CGSize?) -> (positions: [CGPoint?], toggle: CGPoint?) {
        let all = flow(sizes)
        guard let maxLines, let toggle, all.lines > maxLines else {
            return (all.origins, nil)
        }
        if isExpanded {
            let withToggle = flow(sizes + [toggle])
            return (Array(withToggle.origins.dropLast()), withToggle.origins.last ?? nil)
        }
        var shown = sizes.count
        while shown > 0, flow(Array(sizes.prefix(shown)) + [toggle]).lines > maxLines {
            shown -= 1
        }
        let collapsed = flow(Array(sizes.prefix(shown)) + [toggle])
        let hidden = [CGPoint?](repeating: nil, count: sizes.count - shown)
        return (Array(collapsed.origins.dropLast()) + hidden, collapsed.origins.last ?? nil)
    }

    /// The overall size of the shown items.
    func size(of sizes: [CGSize], positions: [CGPoint?]) -> CGSize {
        var width: CGFloat = 0
        var height: CGFloat = 0
        for (size, origin) in zip(sizes, positions) {
            guard let origin else { continue }
            width = max(width, origin.x + size.width)
            height = max(height, origin.y + size.height)
        }
        return CGSize(width: width, height: height)
    }

    private func flow(_ sizes: [CGSize]) -> (origins: [CGPoint?], lines: Int) {
        var origins: [CGPoint?] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var lines = sizes.isEmpty ? 0 : 1
        for size in sizes {
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
                lines += 1
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, lines)
    }
}

/// Lays children out left to right, wrapping onto new lines. Used for tag chips. With `maxLines` set, a child marked
/// `flowToggle()` expands and collapses it.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var maxLines: Int?
    var isExpanded = false

    private struct Arrangement {
        let origins: [CGPoint?]
        let size: CGSize
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            if let origin {
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
            } else {
                // A hidden child is moved well away and given no room, so it is neither seen nor reached.
                subviews[index].place(at: CGPoint(x: -100_000, y: -100_000), proposal: ProposedViewSize(.zero))
            }
        }
    }

    /// The origin of each child, in order, with the toggle in its place among them.
    private func arrange(width: CGFloat, subviews: Subviews) -> Arrangement {
        let toggleIndex = subviews.indices.first { subviews[$0][FlowToggleKey.self] }
        let itemIndices = subviews.indices.filter { $0 != toggleIndex }
        let sizes = itemIndices.map { subviews[$0].sizeThatFits(.unspecified) }
        let toggleSize = toggleIndex.map { subviews[$0].sizeThatFits(.unspecified) }

        let flow = FlowArrangement(width: width, spacing: spacing, maxLines: maxLines, isExpanded: isExpanded)
        let result = flow.positions(of: sizes, toggle: toggleSize)
        var origins = [CGPoint?](repeating: nil, count: subviews.count)
        for (position, index) in itemIndices.enumerated() { origins[index] = result.positions[position] }
        if let toggleIndex { origins[toggleIndex] = result.toggle }

        let allSizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return Arrangement(
            origins: origins, size: flow.size(of: allSizes, positions: origins))
    }
}
