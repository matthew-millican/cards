import SwiftUI

/// A page number typed on the keyboard, with a stepper for single steps. A number that is not a page of the document
/// is not taken; the field returns to its page when it is left, and `onLeave` then runs.
struct PageNumberField: View {
    private static let fieldWidth: CGFloat = 84

    let title: String
    @Binding var page: Int
    let pages: ClosedRange<Int>
    let onLeave: () -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        ScaledHStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 0)
            TextField(title, text: $text)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .themedField()
                .scaledFrame(minWidth: Self.fieldWidth, maxWidth: Self.fieldWidth)
                .accessibilityLabel(title)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
            Stepper(title, value: $page, in: pages).labelsHidden()
        }
        .onAppear { text = String(page) }
        .onChange(of: page) {
            if Int(text.trimmed) != page { text = String(page) }
        }
        .onChange(of: text) {
            if let typed = Int(text.trimmed), pages.contains(typed) { page = typed }
        }
        .onChange(of: isFocused) {
            guard !isFocused else { return }
            text = String(page)
            onLeave()
        }
        #if os(iOS)
            // The number pad has no Return key.
            .toolbar {
                if isFocused {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { isFocused = false }
                    }
                }
            }
        #endif
    }
}

/// A page's picture, which opens it larger.
struct PageThumbnail: View {
    /// The size before the text size is applied: a page of the usual shape.
    private static let size = CGSize(width: 104, height: 135)

    let pdf: PDFImport
    let page: Int
    let onOpen: () -> Void
    @Environment(\.textScale) private var textScale

    var body: some View {
        Button(action: onOpen) {
            ScaledVStack(spacing: 6) {
                // Drawn at twice the size, so it is sharp on a high-resolution screen.
                pdf.thumbnail(ofPage: page, size: CGSize(width: Self.size.width * 2, height: Self.size.height * 2))?
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.size.width * textScale, height: Self.size.height * textScale)
                    .overlay(Rectangle().strokeBorder(.outline))
                Text("Page \(page)").scaledFont(.caption).foregroundStyle(.secondaryText)
            }
        }
        .buttonStyle(.plain)
        .help("Show page \(page) larger")
        .accessibilityLabel("Page \(page), show larger")
    }
}

/// One page of the PDF at a readable size, with buttons to step through its pages, so the pages chosen can be checked.
struct PagePreviewSheet: View {
    /// The size the page is drawn at, which the screen then scales to fit.
    private static let pictureSize = CGSize(width: 1000, height: 1300)

    let pdf: PDFImport
    @State private var page: Int

    init(pdf: PDFImport, page: Int) {
        self.pdf = pdf
        _page = State(initialValue: page)
    }

    var body: some View {
        NavigationStack {
            pdf.thumbnail(ofPage: page, size: Self.pictureSize)?
                .resizable()
                .scaledToFit()
                .overlay(Rectangle().strokeBorder(.outline))
                .scaledPadding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.pageBackground)
                .accessibilityLabel("Page \(page) of \(pdf.pageCount)")
                .themedToolbar()
                .sheetTitle("Page \(page) of \(pdf.pageCount)")
        }
        .sheetActions {
            Button("Previous") { page -= 1 }
                .disabled(page <= 1)
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { page += 1 }
                .disabled(page >= pdf.pageCount)
                .keyboardShortcut(.rightArrow, modifiers: [])
            SheetDoneButton()
        }
        #if os(macOS)
            .sheetSized(minWidth: 520, idealWidth: 640, idealHeight: 780)
        #endif
    }
}
