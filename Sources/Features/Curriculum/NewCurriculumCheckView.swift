import Domain
import SwiftUI

/// A new curriculum check, in a sheet: choose a guide and decks, see the cost, then check.
struct NewCurriculumCheckView: View {
    @State private var model: NewCurriculumCheckViewModel
    @State private var isChoosingGuide = false
    @Environment(\.dismiss) private var dismiss
    private let onChecked: (CurriculumCheck) -> Void

    /// `repeating` is a check to make again with the same guide and decks. `onChecked` is given the new check once
    /// it is kept, and the sheet closes.
    init(
        repeating checkID: UUID?, environment: AppEnvironment, changes: ChangeTracker,
        onChecked: @escaping (CurriculumCheck) -> Void
    ) {
        _model = State(
            initialValue: NewCurriculumCheckViewModel(repeating: checkID, environment: environment, changes: changes))
        self.onChecked = onChecked
    }

    var body: some View {
        NavigationStack {
            Form {
                guideSection
                decksSection
                costSection
            }
            .formStyle(.grouped)
            .background(.pageBackground)
            .disabled(model.isWorking)
            .themedToolbar()
            .sheetTitle("New Check")
            .errorAlert($model.errorMessage)
        }
        .sheetActions(status: { status }, { actions })
        .interactiveDismissDisabled(model.isWorking)
        .fileImporter(isPresented: $isChoosingGuide, allowedContentTypes: [.pdf, .plainText]) { result in
            if case .success(let url) = result { model.chooseGuide(at: url) }
        }
        .task { await model.load() }
        #if os(macOS)
            .sheetSized(minWidth: 520, idealWidth: 560, idealHeight: 640)
        #endif
    }

    private var guideSection: some View {
        ScaledSection {
            if let name = model.guideName {
                Label(name, systemImage: "doc.text").scaledFont(.headline)
            }
            Button(model.guideName == nil ? "Choose a Guide…" : "Choose Another Guide…") { isChoosingGuide = true }
                .accessibilityIdentifier("chooseGuideButton")
        } header: {
            Text("Revision guide")
        } footer: {
            Text("The topics for the exam, as a PDF or a text file. Export a Word or PowerPoint file as a PDF first.")
        }
    }

    private var decksSection: some View {
        ScaledSection {
            if model.decks.isEmpty {
                Text("There are no active decks to check.").foregroundStyle(.secondaryText)
            }
            if !model.tags.isEmpty {
                FlowLayout {
                    ForEach(model.tags, id: \.self) { tag in
                        TagButton(tag: tag, isSelected: model.chosenTags.contains(tag)) { model.toggleTag(tag) }
                            .accessibilityLabel("Choose decks tagged \(tag)")
                    }
                }
            }
            ForEach(model.decks) { deck in
                Toggle(deck.title, isOn: chosen(deck))
            }
        } header: {
            Text("Decks to check")
        } footer: {
            if !model.tags.isEmpty { Text("Choose tags to check only the decks with them.") }
        }
    }

    private var costSection: some View {
        ScaledSection {
            if case .estimated(let estimate) = model.phase {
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
            } else {
                Text("Work out the cost before checking.").foregroundStyle(.secondaryText)
            }
        } header: {
            Text("Cost")
        } footer: {
            Text(
                """
                Working out the cost and checking send the guide, and the chosen decks' titles, learning outcomes, \
                questions and answers, to Anthropic. Explanations and your study history are not sent.
                """)
        }
    }

    private func chosen(_ deck: Deck) -> Binding<Bool> {
        Binding(
            get: { model.chosenDeckIDs.contains(deck.id) },
            set: { isOn in
                if isOn { model.chosenDeckIDs.insert(deck.id) } else { model.chosenDeckIDs.remove(deck.id) }
            })
    }

    /// What is happening, beside the buttons.
    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .choosing:
            EmptyView()
        case .estimated(let estimate):
            if model.isAffordable {
                Text("About \(estimate.cost.formatted(.currency(code: "USD")))").foregroundStyle(.secondaryText)
            } else {
                Text("More than is left this month").foregroundStyle(.warning)
            }
        case .estimating:
            ScaledHStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Counting…").foregroundStyle(.secondaryText)
            }
        case .checking:
            ScaledHStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking the guide against your cards…").foregroundStyle(.secondaryText)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Cancel") { dismiss() }
            .keyboardShortcut(.cancelAction)
            .disabled(model.isWorking)
        if case .estimated = model.phase {
            Button("Check") {
                Task {
                    guard let check = await model.runCheck() else { return }
                    onChecked(check)
                    dismiss()
                }
            }
            .buttonStyle(.prominent)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.isAffordable)
            .accessibilityIdentifier("runCheckButton")
        } else {
            Button("Work Out the Cost") { Task { await model.estimate() } }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canEstimate)
                .accessibilityIdentifier("estimateCheckButton")
        }
    }
}
