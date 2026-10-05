import Foundation
import Testing

@testable import Features

@Suite("Flow layout")
struct FlowArrangementTests {
    private let chip = CGSize(width: 40, height: 10)
    private let toggle = CGSize(width: 50, height: 10)

    private func chips(_ count: Int) -> [CGSize] { Array(repeating: chip, count: count) }

    private func arrange(
        _ sizes: [CGSize], width: CGFloat = 100, maxLines: Int? = 2, isExpanded: Bool = false
    ) -> (positions: [CGPoint?], toggle: CGPoint?) {
        FlowArrangement(width: width, spacing: 5, maxLines: maxLines, isExpanded: isExpanded)
            .positions(of: sizes, toggle: toggle)
    }

    @Test("items wrap onto new lines when they reach the width")
    func wraps() {
        let result = arrange(chips(5), maxLines: nil)
        #expect(
            result.positions == [
                CGPoint(x: 0, y: 0), CGPoint(x: 45, y: 0), CGPoint(x: 0, y: 15), CGPoint(x: 45, y: 15),
                CGPoint(x: 0, y: 30),
            ])
        #expect(result.toggle == nil)
    }

    @Test("when everything fits in the allowed lines, nothing is hidden and there is no toggle")
    func fits() {
        let result = arrange(chips(4))
        #expect(result.positions.allSatisfy { $0 != nil })
        #expect(result.toggle == nil)
    }

    @Test("too many items are cut back so the toggle ends the last allowed line")
    func collapsed() {
        let result = arrange(chips(10))
        let shown = result.positions.compactMap { $0 }
        // Two chips on the first line, one on the second, and the toggle beside it.
        #expect(shown.count == 3)
        #expect(result.positions.suffix(7).allSatisfy { $0 == nil })
        #expect(shown.map(\.y).max() == 15)
        #expect(result.toggle == CGPoint(x: 45, y: 15))
    }

    @Test("expanded, every item is shown and the toggle follows them")
    func expanded() {
        let result = arrange(chips(10), isExpanded: true)
        #expect(result.positions.allSatisfy { $0 != nil })
        #expect(result.toggle != nil)
        #expect(result.toggle?.y ?? 0 > result.positions.compactMap { $0 }.map(\.y).min() ?? 0)
    }

    @Test("without a line limit nothing is ever hidden")
    func unlimited() {
        let result = arrange(chips(30), maxLines: nil)
        #expect(result.positions.allSatisfy { $0 != nil })
        #expect(result.toggle == nil)
    }

    @Test("the size is that of the shown items only")
    func size() {
        let result = arrange(chips(10))
        let size = FlowArrangement(width: 100, spacing: 5).size(of: chips(10), positions: result.positions)
        #expect(size.height == 25)
        #expect(size.width <= 100)
    }
}
