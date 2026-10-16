import Domain
import SwiftUI

/// Making cards for a deck from a PDF: choose the pages and what to make, see the cost, then generate. When it is
/// done, the suggestions are reviewed before any is added.
struct PDFImportView: View {
    /// The section that shows the cost, the progress and the results, scrolled to whenever they change.
    private static let resultsID = "results"

    @State private var model: CardGenerationViewModel
    /// The page being looked at larger, if any.
    @State private var previewedPage: PreviewedPage?
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
        @Environment(\.openSettings) private var openSettings
    #endif
    private let onReview: () -> Void

    /// `onReview` opens the review of the suggestions once they are ready.
    init(model: CardGenerationViewModel, onReview: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onReview = onReview
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                Form {
                    documentSection
                    pagesSection
                    choicesSection
                    resultsSection.id(Self.resultsID)
                }
                .formStyle(.grouped)
                .onChange(of: model.phase) {
                    // Once the new rows are laid out, so the scroll reaches them.
                    Task { withAnimation { scroller.scrollTo(Self.resultsID, anchor: .top) } }
                }
            }
            .background(.pageBackground)
            .disabled(model.isWorking)
            .themedToolbar()
            .sheetTitle("Make Cards from a PDF")
            .errorAlert($model.errorMessage)
            .sheet(item: $previewedPage) { PagePreviewSheet(pdf: model.pdf, page: $0.number).themedSheet() }
        }
        .sheetActions(status: { status }, { actions })
        .interactiveDismissDisabled(model.isWorking)
        #if os(macOS)
            .sheetSized(minWidth: 560, idealHeight: 640)
        #endif
    }

    // MARK: Sections

    private var documentSection: some View {
        ScaledSection {
            Label(model.pdf.title, systemImage: "doc.richtext").scaledFont(.headline)
            Text("\(model.pdf.pageCount.counted("page")), for “\(model.deck.title)”").foregroundStyle(.secondaryText)
            if !model.pdf.hasText {
                Label(
                    """
                    This looks like a scan: its pages are pictures, so reading them costs more and may be less \
                    reliable.
                    """,
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.warning)
            }
        }
    }

    private var pagesSection: some View {
        ScaledSection {
            PageNumberField(
                title: "From page", page: $model.firstPage, pages: model.pdf.allPages, onLeave: model.orderPages)
            PageNumberField(
                title: "To page", page: $model.lastPage, pages: model.pdf.allPages, onLeave: model.orderPages)
            ScaledHStack(spacing: 24) {
                PageThumbnail(pdf: model.pdf, page: model.pages.lowerBound) {
                    previewedPage = PreviewedPage(number: model.pages.lowerBound)
                }
                PageThumbnail(pdf: model.pdf, page: model.pages.upperBound) {
                    previewedPage = PreviewedPage(number: model.pages.upperBound)
                }
            }
            .frame(maxWidth: .infinity)
        } header: {
            Text("Pages")
        } footer: {
            Text(
                """
                \(model.pages.count) of \(model.pdf.pageCount.counted("page")). Type the page numbers, and click a \
                page to see it larger and look through the pages around it.
                """)
        }
    }

    private var choicesSection: some View {
        ScaledSection {
            labelled("Kinds of card") {
                SegmentedChoice(selection: $model.kinds, options: GenerationKinds.allCases, title: \.title)
            }
            // A menu, not segments: four would be cut off at larger text sizes.
            MenuPicker(
                title: "How many", selection: $model.amount,
                options: GenerationAmount.allCases.map { PickerOption(value: $0, title: $0.title) })
            if model.amount == .exactly {
                Stepper(
                    model.exactCount.counted("card"), value: $model.exactCount, in: CardGenerationViewModel.exactCounts)
            }
            if !model.deck.outcomes.isEmpty {
                Toggle("Aim the cards at this deck's learning outcomes", isOn: $model.aimsAtOutcomes)
            }
            TextField(
                "Anything else", text: $model.guidance,
                prompt: Text("Anything else? For example: focus on definitions"), axis: .vertical
            )
            .labelsHidden()
            .themedField()
        } header: {
            Text("What to make")
        } footer: {
            let cards = model.cardsWanted.counted("card")
            Text("\(model.amount == .exactly ? cards : "About \(cards)"). Every one is yours to review first.")
        }
    }

    /// A choice with its name above it.
    private func labelled(_ title: String, @ViewBuilder choice: () -> some View) -> some View {
        ScaledVStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(.secondaryText)
            choice().accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        ScaledSection {
            switch model.phase {
            case .choosing:
                Text("Work out the cost before making anything.").foregroundStyle(.secondaryText)
            case .estimating:
                ProgressView("Counting the pages…")
            case .estimated(let estimate):
                estimateRows(estimate)
            case .generating(let pages, let finished, let total):
                ProgressView(value: Double(finished), total: Double(total)) {
                    Text("Reading pages \(pages.lowerBound)–\(pages.upperBound)…")
                }
                Text(model.suggestionCount).foregroundStyle(.secondaryText)
            case .finished:
                GenerationResultRows(model: model)
            }
        } header: {
            Text(resultsTitle)
        } footer: {
            Text(
                """
                Working out the cost and making cards send the chosen pages to Anthropic, along with the deck's \
                learning outcomes when cards are aimed at them. Nothing else from your library is sent.
                """)
        }
    }

    private var resultsTitle: String {
        switch model.phase {
        case .choosing, .estimating, .estimated: "Cost"
        case .generating: "Progress"
        case .finished: "Results"
        }
    }

    @ViewBuilder
    private func estimateRows(_ estimate: GenerationEstimate) -> some View {
        let dollars = FloatingPointFormatStyle<Double>.Currency(code: "USD")
        LabeledContent("Estimated cost") { Text(estimate.cost, format: dollars) }
        LabeledContent("Left of this month's AI limit") { Text(model.remainingBudget, format: dollars) }
        if !model.isAffordable {
            Label(
                "That is more than is left of this month's limit. Choose fewer pages, or raise the limit in Settings.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.warning)
            #if os(macOS)
                Button("Open Settings") { openSettings() }
            #endif
        }
    }

    // MARK: Actions

    /// What is happening, beside the buttons, so it shows however far the sheet is scrolled.
    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .choosing:
            EmptyView()
        case .estimating:
            Text("Counting the pages…").foregroundStyle(.secondaryText)
        case .estimated(let estimate):
            if model.isAffordable {
                Text("About \(estimate.cost.formatted(.currency(code: "USD")))").foregroundStyle(.secondaryText)
            } else {
                Text("More than is left this month").foregroundStyle(.warning)
            }
        case .generating(let pages, _, _):
            ScaledHStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(
                    model.isStopping
                        ? "Stopping after pages \(pages.lowerBound)–\(pages.upperBound)…"
                        : "Reading pages \(pages.lowerBound)–\(pages.upperBound)…"
                )
                .foregroundStyle(.secondaryText)
            }
        case .finished:
            if model.madeInRun == 0 {
                Text("No cards were made").foregroundStyle(.danger)
            } else {
                Text(model.suggestionCount).foregroundStyle(.secondaryText)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch model.phase {
        case .choosing:
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Work Out the Cost") { Task { await model.estimate() } }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("estimateButton")
        case .estimating:
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        case .estimated:
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Make Cards") { Task { await model.generate() } }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.isAffordable)
                .accessibilityIdentifier("generateButton")
        case .generating:
            Button("Stop") { model.stop() }
                .keyboardShortcut(.cancelAction)
                .disabled(model.isStopping)
                .help("Stops after the pages being read now. Cards already made are kept.")
        case .finished:
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Review Suggestions", action: onReview)
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .disabled(model.draft.suggestions.isEmpty)
                .accessibilityIdentifier("reviewSuggestionsButton")
        }
    }
}

/// A page opened larger, so the sheet can be shown for it.
private struct PreviewedPage: Identifiable {
    let number: Int
    var id: Int { number }
}

extension GenerationKinds {
    var title: String {
        switch self {
        case .multipleChoice: "Multiple choice"
        case .written: "Written"
        case .both: "Both"
        }
    }
}

extension GenerationAmount {
    var title: String {
        switch self {
        case .keyIdeas: "Key ideas"
        case .standard: "Standard"
        case .thorough: "Thorough"
        case .exactly: "Exactly"
        }
    }
}

/// Page ranges in words, such as "Pages 21–40 and 41–45".
enum PageRanges {
    /// Says the pages were not read, such as "Page 5 was not read." or "Pages 21–40 were not read."
    static func notRead(_ ranges: [ClosedRange<Int>]) -> String {
        let isOnePage = ranges.count == 1 && ranges[0].count == 1
        return text(ranges) + (isOnePage ? " was not read." : " were not read.")
    }

    static func text(_ ranges: [ClosedRange<Int>]) -> String {
        let parts = ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }
        let pages = parts.count == 1 && ranges[0].count == 1 ? "Page" : "Pages"
        return "\(pages) " + ListFormatter.localizedString(byJoining: parts)
    }
}

/// What came of making cards: how many, why any were left out, pages that could not be read, and the way to go again.
private struct GenerationResultRows: View {
    let model: CardGenerationViewModel

    var body: some View {
        if model.madeInRun == 0 {
            Label("No cards were made", systemImage: "xmark.circle.fill").foregroundStyle(.danger)
        } else {
            Label(model.suggestionCount, systemImage: "checkmark.circle.fill").foregroundStyle(.success)
            if model.amount == .exactly && model.madeInRun < model.exactCount {
                Text("Made \(model.madeInRun) of the \(model.exactCount) cards asked for: the pages did not hold more.")
                    .foregroundStyle(.secondaryText)
            }
        }
        if let leftOut = model.leftOutText {
            Text(leftOut).foregroundStyle(.secondaryText)
        } else if model.madeInRun == 0 && model.draft.failedPages.isEmpty {
            Text("The AI found nothing to make cards from in these pages.").foregroundStyle(.secondaryText)
        }
        if !model.draft.failedPages.isEmpty {
            Label(PageRanges.notRead(model.draft.failedPages), systemImage: "xmark.circle")
                .foregroundStyle(.warning)
            Button("Try Those Pages Again") { Task { await model.retryFailedPages() } }
        }
        // Back to the choices as they were, to change the pages, amount or guidance and go again.
        Button(model.madeInRun == 0 ? "Change and Try Again" : "Make More") { model.chooseAgain() }
            .accessibilityIdentifier("chooseAgainButton")
    }
}
