import CoreGraphics
import CoreText
import Foundation

/// Real PDFs for tests, drawn with Core Graphics.
enum TestPDF {
    /// A PDF of `pages` pages. With `hasText`, each page has a line of text; without, only a shape, like a scan.
    /// With a `password`, it cannot be opened without it.
    static func make(pages: Int, hasText: Bool = true, password: String? = nil) -> Data {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let protection: [CFString: Any]? =
            password.map { [kCGPDFContextUserPassword: $0, kCGPDFContextOwnerPassword: $0] }
        guard let consumer = CGDataConsumer(data: data),
            let context = CGContext(consumer: consumer, mediaBox: &page, protection as CFDictionary?)
        else { return Data() }
        for number in 1...pages {
            context.beginPDFPage(nil)
            if hasText {
                let line = CTLineCreateWithAttributedString(
                    NSAttributedString(string: "Page \(number): the mean is the sum divided by the count."))
                context.textPosition = CGPoint(x: 72, y: 700)
                CTLineDraw(line, context)
            } else {
                context.fill(CGRect(x: 72, y: 600, width: 200, height: 100))
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }
}
