#if DEBUG
    import CoreGraphics
    import CoreText
    import Foundation

    /// A short lecture as a PDF, drawn by the app, so UI tests and demos can make cards from a PDF without a file
    /// dialog. Debug builds only.
    enum SamplePDF {
        private static let pages = [
            "The mean of a list of numbers is their sum divided by how many there are.",
            "The median is the middle value once the numbers are in order.",
            "The variance measures how far the numbers spread from their mean.",
        ]

        static func make() -> Data {
            let data = NSMutableData()
            var page = CGRect(x: 0, y: 0, width: 612, height: 792)
            guard let consumer = CGDataConsumer(data: data),
                let context = CGContext(consumer: consumer, mediaBox: &page, nil)
            else { return Data() }
            for text in pages {
                context.beginPDFPage(nil)
                context.textPosition = CGPoint(x: 72, y: 700)
                CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text)), context)
                context.endPDFPage()
            }
            context.closePDF()
            return data as Data
        }
    }
#endif
