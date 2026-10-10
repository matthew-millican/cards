import SwiftMath
import SwiftUI

/// A LaTeX expression rendered to a template image (it takes the surrounding text colour).
struct RenderedMath {
    let image: Image
    /// How far the formula extends below the text baseline, for inline alignment.
    let descent: CGFloat
}

/// Renders LaTeX with SwiftMath. All calls are on the main actor because SwiftMath draws with
/// AppKit/UIKit views; results are cached because SwiftUI re-evaluates view bodies often.
@MainActor
enum MathRenderer {
    private struct Key: Hashable {
        let latex: String
        let fontSize: CGFloat
        let display: Bool
    }

    private static var cache: [Key: RenderedMath] = [:]
    private static let cacheLimit = 500

    /// Returns nil if the LaTeX cannot be parsed or drawn.
    static func render(_ original: String, fontSize: CGFloat, display: Bool) -> RenderedMath? {
        let latex = LaTeXSubstitutions.drawable(original)
        let key = Key(latex: latex, fontSize: fontSize, display: display)
        if let hit = cache[key] { return hit }

        let mode: MTMathUILabelMode = display ? .display : .text
        let renderer = MTMathImage(latex: latex, fontSize: fontSize, textColor: MTColor.black, labelMode: mode)
        let (error, native) = renderer.asImage()
        guard error == nil, let native else { return nil }

        let result = RenderedMath(
            image: templateImage(native),
            descent: descent(latex: latex, fontSize: fontSize, mode: mode))
        if cache.count >= cacheLimit { cache.removeAll(keepingCapacity: true) }
        cache[key] = result
        return result
    }

    /// A short, user-facing reason the LaTeX is invalid, or nil if it parses.
    static func validationError(_ latex: String) -> String? {
        var error: NSError?
        _ = MTMathListBuilder.build(fromString: LaTeXSubstitutions.drawable(latex), error: &error)
        guard let error else { return nil }
        return error.localizedDescription
    }

    private static func descent(latex: String, fontSize: CGFloat, mode: MTMathUILabelMode) -> CGFloat {
        let label = MTMathUILabel()
        label.latex = latex
        label.fontSize = fontSize
        label.labelMode = mode
        #if os(macOS)
            label.frame = CGRect(origin: .zero, size: label.fittingSize)
            label.layout()
        #else
            label.frame = CGRect(origin: .zero, size: label.intrinsicContentSize)
            label.layoutSubviews()
        #endif
        return label.displayList?.descent ?? fontSize * 0.2
    }

    private static func templateImage(_ native: MTImage) -> Image {
        #if os(macOS)
            native.isTemplate = true
            return Image(nsImage: native)
        #else
            return Image(uiImage: native.withRenderingMode(.alwaysTemplate))
        #endif
    }
}
