import Domain
import SwiftUI

/// A new curriculum check: choose a guide and decks, see the cost, then check.
struct NewCurriculumCheckView: View {
    @State private var model: NewCurriculumCheckViewModel
    @State private var isChoosingGuide = false
    private let onChecked: (CurriculumCheck) -> Void

    /// `repeating` is a check to make again with the same guide and decks.
    init(
        repeating checkID: UUID?, environment: AppEnvironment, changes: ChangeTracker,
        onChecked: @escaping (CurriculumCheck) -> Void
    ) {
        _model = State(
            initialValue: NewCurriculumCheckViewModel(repeating: checkID, environment: environment, changes: changes))
        self.onChecked = onChecked
    }

    var body: some View {
        PageColumn {
            PageHeader(title: "New Check") {
                Text("See how well your decks cover an exam's revision guide, topic by topic.")
            }
            Panel(
                "Revision guide",
                note: """
                    The topics for the exam, as a PDF or a text file. Export a Word or PowerPoint file as a PDF first.
                    """
            ) {
                if let name = model.guideName {
                    Label(name, systemImage: "doc.text").scaledFont(.headline)
                }
                Button(model.guideName == nil ? "Choose a Guide…" : "Choose Another Guide…") { isChoosingGuide = true }
                    .accessibilityIdentifier("chooseGuideButton")
            }
            Panel("Decks to check") {
                if model.decks.isEmpty {
                    Text("There are no active decks to check.").foregroundStyle(.secondaryText)
                }
                ForEach(model.decks) { deck in
                    Toggle(deck.title, isOn: chosen(deck))
                }
            }
            Panel(
                "Cost",
                note: """
                    Working out the cost and checking send the guide, and the chosen decks' titles, learning outcomes, \
                    questions and answers, to Anthropic. Explanations and your study history are not sent.
                    """
            ) {
                cost
            }
        }
        .disabled(model.isWorking)
        .navigationTitle("New Check")
        .fileImporter(isPresented: $isChoosingGuide, allowedContentTypes: [.pdf, .plainText]) { result in
            if case .success(let url) = result { model.chooseGuide(at: url) }
        }
        .task { await model.load() }
        .errorAlert($model.errorMessage)
    }

    private func chosen(_ deck: Deck) -> Binding<Bool> {
        Binding(
            get: { model.chosenDeckIDs.contains(deck.id) },
            set: { isOn in
                if isOn { model.chosenDeckIDs.insert(deck.id) } else { model.chosenDeckIDs.remove(deck.id) }
            })
    }

    @ViewBuilder
    private var cost: some View {
        switch model.phase {
        case .choosing:
            Text("Work out the cost before checking.").foregroundStyle(.secondaryText)
            Button("Work Out the Cost") { Task { await model.estimate() } }
                .buttonStyle(.prominent)
                .disabled(!model.canEstimate)
                .accessibilityIdentifier("estimateCheckButton")
        case .estimating:
            ProgressView("Counting…")
        case .estimated(let estimate):
            let dollars = FloatingPointFormatStyle<Double>.Currency(code: "USD")
            LabeledContent("Estimated cost") { Text(estimate.cost, format: dollars) }
            LabeledContent("Left of this month's AI limit") { Text(model.remainingBudget, format: dollars) }
            if !model.isAffordable {
                Label(
                    "That is more than is left of this month's limit. Choose fewer decks, or raise the limit in "
                        + "Settings.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.warning)
            }
            Button("Check") {
                Task {
                    if let check = await model.runCheck() { onChecked(check) }
                }
            }
            .buttonStyle(.prominent)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.isAffordable)
            .accessibilityIdentifier("runCheckButton")
        case .checking:
            ProgressView("Checking the guide against your cards…")
        }
    }
}
