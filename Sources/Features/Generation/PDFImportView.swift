import Domain
import SwiftUI

/// Making cards for a deck from a PDF: choose the pages and what to make, see the cost, then generate. When it is
/// done, the suggestions are reviewed before any is added.
struct PDFImportView: View {
    /// The size of the page thumbnails before the text size is applied.
    private static let thumbnailSize = CGSize(width: 54, height: 70)

    @State private var model: CardGenerationViewModel
    /// The generation in progress, so Stop can cancel it.
    @State private var generation: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var textScale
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
            Form {
                documentSection
                pagesSection
                choicesSection
                costSection
            }
            .formStyle(.grouped)
            .background(.pageBackground)
            .disabled(model.isWorking)
            .themedToolbar()
            .navigationTitle("Make Cards from a PDF")
            .errorAlert($model.errorMessage)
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
            Text("\(model.pdf.pageCount) pages, for “\(model.deck.title)”").foregroundStyle(.secondaryText)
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
            ScaledHStack(spacing: 16) {
                thumbnail(of: model.pages.lowerBound)
                thumbnail(of: model.pages.upperBound)
                ScaledVStack(alignment: .leading, spacing: 8) {
                    Stepper("From page \(model.firstPage)", value: $model.firstPage, in: model.pdf.allPages)
                    Stepper("To page \(model.lastPage)", value: $model.lastPage, in: model.pdf.allPages)
                }
            }
        } header: {
            Text("Pages")
        } footer: {
            Text("\(model.pages.count) of \(model.pdf.pageCount) pages")
        }
    }

    private func thumbnail(of page: Int) -> some View {
        model.pdf.thumbnail(ofPage: page, size: Self.thumbnailSize)?
            .resizable()
            .scaledToFit()
            .frame(width: Self.thumbnailSize.width * textScale, height: Self.thumbnailSize.height * textScale)
            .overlay(Rectangle().strokeBorder(.outline))
            .accessibilityHidden(true)
    }

    private var choicesSection: some View {
        ScaledSection {
            SegmentedChoice(selection: $model.kinds, options: GenerationKinds.allCases, title: \.title)
                .accessibilityLabel("Kinds of card")
            SegmentedChoice(selection: $model.amount, options: GenerationAmount.allCases, title: \.title)
                .accessibilityLabel("How many cards")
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
            Text("About \(model.amount.cards(forPages: model.pages.count)) cards. Every one is yours to review first.")
        }
    }

    @ViewBuilder
    private var costSection: some View {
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
                Text(suggestionCount).foregroundStyle(.secondaryText)
            case .finished:
                finishedRows
            }
        } header: {
            Text("Cost")
        } footer: {
            Text(
                """
                Working out the cost and making cards send the chosen pages to Anthropic, along with the deck's \
                learning outcomes when cards are aimed at them. Nothing else from your library is sent.
                """)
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

    @ViewBuilder
    private var finishedRows: some View {
        Label(suggestionCount, systemImage: "checkmark.circle.fill").foregroundStyle(.success)
        if model.draft.unusable > 0 {
            Text("\(model.draft.unusable) suggestions were not valid cards, so were left out.")
                .foregroundStyle(.secondaryText)
        }
        if !model.draft.failedPages.isEmpty {
            Label(PageRanges.text(model.draft.failedPages) + " could not be read.", systemImage: "xmark.circle")
                .foregroundStyle(.warning)
            Button("Try Those Pages Again") { start { await model.retryFailedPages() } }
        }
    }

    private var suggestionCount: String {
        let count = model.draft.suggestions.count
        return count == 1 ? "1 suggestion ready to review" : "\(count) suggestions ready to review"
    }

    // MARK: Actions

    /// What is happening, beside the buttons, so it shows however far the sheet is scrolled.
    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .choosing, .finished:
            EmptyView()
        case .estimating:
            Text("Counting the pages…").foregroundStyle(.secondaryText)
        case .estimated(let estimate):
            Text("About \(estimate.cost.formatted(.currency(code: "USD")))").foregroundStyle(.secondaryText)
        case .generating(let pages, _, _):
            ScaledHStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading pages \(pages.lowerBound)–\(pages.upperBound)…").foregroundStyle(.secondaryText)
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
            Button("Make Cards") { start { await model.generate() } }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.isAffordable)
                .accessibilityIdentifier("generateButton")
        case .generating:
            Button("Stop") { generation?.cancel() }
                .keyboardShortcut(.cancelAction)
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

    private func start(_ work: @escaping @MainActor () async -> Void) {
        generation = Task { await work() }
    }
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
        }
    }
}

/// Page ranges in words, such as "Pages 21–40 and 41–45".
enum PageRanges {
    static func text(_ ranges: [ClosedRange<Int>]) -> String {
        let parts = ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }
        let pages = parts.count == 1 && ranges[0].count == 1 ? "Page" : "Pages"
        return "\(pages) " + ListFormatter.localizedString(byJoining: parts)
    }
}
