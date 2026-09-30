public import Domain
public import SwiftUI

public struct CardEditorView: View {
    @State private var model: CardEditorViewModel
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss

    /// Pass `nil` for `card` to create a new card in `deck`.
    public init(deck: Deck, card: Card?, environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(
            initialValue: CardEditorViewModel(
                deck: deck, card: card, cards: environment.cards, changes: changes, clock: environment.clock))
    }

    public var body: some View {
        NavigationStack {
            Form {
                if !model.visibleIssues.isEmpty {
                    Section { IssueList(messages: model.visibleIssues.map(\.message)) }
                }
                Section {
                    Picker("Card type", selection: $model.kind) {
                        Text("Multiple choice").tag(CardKind.multipleChoice)
                        Text("Free text").tag(CardKind.freeText)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("cardKindPicker")
                }
                Section {
                    MathTextEditor(title: "Question", text: $model.prompt, prompt: "Write the question")
                    FormattingHelp()
                }
                switch model.kind {
                case .multipleChoice: optionsSection
                case .freeText: freeTextSection
                }
                explanationSection
                if !model.deck.outcomes.isEmpty { outcomesSection }
                if !model.latexWarnings.isEmpty {
                    Section("LaTeX problems") {
                        IssueList(messages: model.latexWarnings, color: .orange)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(model.isNew ? "New Card" : "Edit Card")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if model.isDirty { confirmDiscard = true } else { dismiss() }
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            if await model.save() { dismiss() }
                        }
                    }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(model.isSaving)
                    .accessibilityIdentifier("saveCardButton")
                }
            }
            .interactiveDismissDisabled(model.isDirty)
            .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .alert("Couldn't save", isPresented: errorBinding) {
                Button("OK") { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        #if os(macOS)
            .frame(minWidth: 560, idealWidth: 620, minHeight: 640, idealHeight: 760)
        #endif
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var optionsSection: some View {
        Section {
            ForEach(Array($model.options.enumerated()), id: \.element.id) { index, $option in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Button {
                            model.correctOptionID = option.id
                        } label: {
                            Image(systemName: model.correctOptionID == option.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(model.correctOptionID == option.id ? Color.green : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(
                            model.correctOptionID == option.id
                                ? "Option \(index + 1), correct" : "Mark option \(index + 1) as correct")
                        TextField(
                            "Option \(index + 1)", text: $option.text, prompt: Text("Option \(index + 1)"),
                            axis: .vertical
                        )
                        .labelsHidden()
                        .accessibilityIdentifier("option-\(index + 1)")
                        if model.canRemoveOption {
                            Button(role: .destructive) {
                                model.removeOption(id: option.id)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove option \(index + 1)")
                        }
                    }
                    if option.text.contains("$") || option.text.contains("*") {
                        RichText(option.text, size: 15).padding(.leading, 28)
                    }
                }
            }
            .onMove { model.moveOptions(from: $0, to: $1) }
            if model.canAddOption {
                Button {
                    model.addOption()
                } label: {
                    Label("Add Option", systemImage: "plus.circle")
                }
            }
        } header: {
            Text("Answer options")
        } footer: {
            Text("Tap the circle to mark the one correct answer.")
        }
    }

    private var freeTextSection: some View {
        Section {
            MathTextEditor(
                title: "Reference answer", text: $model.referenceAnswer, prompt: "What a full, correct answer says")
            MathTextEditor(
                title: "Grading notes (optional)", text: $model.gradingNotes,
                prompt: "Key points the answer must include, or things to accept", minHeight: 50)
        } header: {
            Text("Answer")
        } footer: {
            Text("Your answers will be graded against this by an AI, so be specific about what counts as correct.")
        }
    }

    private var explanationSection: some View {
        Section {
            MathTextEditor(
                title: "Explanation (optional)", text: $model.explanation,
                prompt: "Shown after you answer", minHeight: 50)
        }
    }

    private var outcomesSection: some View {
        Section {
            ForEach(model.deck.outcomes) { outcome in
                Button {
                    model.toggleOutcome(outcome.id)
                } label: {
                    HStack {
                        Image(
                            systemName: model.selectedOutcomeIDs.contains(outcome.id)
                                ? "checkmark.square.fill" : "square"
                        )
                        .foregroundStyle(model.selectedOutcomeIDs.contains(outcome.id) ? Color.accentColor : .secondary)
                        Text(outcome.text).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.selectedOutcomeIDs.contains(outcome.id) ? .isSelected : [])
            }
        } header: {
            Text("Learning outcomes this card tests")
        } footer: {
            Text("Linking cards to outcomes lets the app tell which outcomes are well covered.")
        }
    }
}
