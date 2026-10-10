public import Domain
public import SwiftUI

public struct DeckEditorView: View {
    @State private var model: DeckEditorViewModel
    @FocusState private var focusedOutcome: UUID?

    /// Pass `nil` for `deck` to create a new one.
    public init(deck: Deck?, environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(
            initialValue: DeckEditorViewModel(
                deck: deck, decks: environment.decks, changes: changes, clock: environment.clock))
    }

    public var body: some View {
        Form {
            if !model.visibleIssues.isEmpty {
                ScaledSection { IssueList(messages: model.visibleIssues.map(\.message)) }
            }
            ScaledSection("Title") {
                TextField("Title", text: $model.draft.title, prompt: Text("e.g. Linear Algebra: Eigenvalues"))
                    .labelsHidden()
                    .themedField()
                    .accessibilityIdentifier("deckTitleField")
            }
            tagsSection
            outcomesSection
            examSection
        }
        .background(.pageBackground)
        .editorChrome(
            title: model.isNew ? "New Deck" : "Edit Deck", isDirty: model.isDirty, isSaving: model.isSaving,
            errorMessage: $model.errorMessage, save: model.save
        )
        #if os(macOS)
            .sheetSized(minWidth: 520, idealWidth: 560)
        #endif
    }

    private var tagsSection: some View {
        ScaledSection {
            if !model.draft.tags.isEmpty {
                FlowLayout {
                    ForEach(model.draft.tags, id: \.self) { tag in
                        TagChip(tag: tag) { model.removeTag(tag) }
                    }
                }
            }
            TextField("Add tag", text: $model.newTagText, prompt: Text("Add a tag, then press Return"))
                .labelsHidden()
                .themedField()
                .onSubmit(model.commitTagText)
                .onChange(of: model.newTagText) { _, text in
                    if text.contains(",") { model.commitTagText() }
                }
                .accessibilityIdentifier("deckTagField")
        } header: {
            Text("Topic tags")
        } footer: {
            Text("Separate tags with commas. Tags help you filter your library.")
        }
    }

    private var outcomesSection: some View {
        ScaledSection {
            ForEach(model.draft.outcomes) { outcome in
                HStack {
                    TextField(
                        "Learning outcome",
                        text: Binding(
                            get: { model.outcomeText(id: outcome.id) },
                            set: { model.setOutcomeText($0, id: outcome.id) }),
                        prompt: Text("What should you be able to do or explain?"), axis: .vertical
                    )
                    .labelsHidden()
                    .themedField()
                    .focused($focusedOutcome, equals: outcome.id)
                    Button(role: .destructive) {
                        model.removeOutcome(id: outcome.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove learning outcome")
                }
            }
            .onMove { model.draft.outcomes.move(fromOffsets: $0, toOffset: $1) }
            Button {
                focusedOutcome = model.addOutcome()
            } label: {
                Label("Add Learning Outcome", systemImage: "plus.circle")
            }
            .accessibilityIdentifier("addOutcomeButton")
        } header: {
            Text("Learning outcomes")
        } footer: {
            Text("Describe what you should know by the end. Later, these are used to judge when the deck is learnt.")
        }
    }

    private var examSection: some View {
        ScaledSection {
            Toggle("Set an exam date", isOn: Binding(get: { model.hasExamDate }, set: { model.hasExamDate = $0 }))
            if let date = model.draft.examDate {
                DatePicker(
                    "Exam date", selection: Binding(get: { date }, set: { model.draft.examDate = $0 }),
                    displayedComponents: .date)
            }
        } header: {
            Text("Exam")
        } footer: {
            Text("Optional. When set, the app will pace reviews towards this date.")
        }
    }
}
