public import Domain
public import SwiftUI

public struct DeckEditorView: View {
    @State private var model: DeckEditorViewModel
    @State private var confirmDiscard = false
    @FocusState private var focusedOutcome: UUID?
    @Environment(\.dismiss) private var dismiss

    /// Pass `nil` for `deck` to create a new one.
    public init(deck: Deck?, environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(
            initialValue: DeckEditorViewModel(
                deck: deck, decks: environment.decks, changes: changes, clock: environment.clock))
    }

    public var body: some View {
        NavigationStack {
            Form {
                if !model.visibleIssues.isEmpty {
                    Section { IssueList(messages: model.visibleIssues.map(\.message)) }
                }
                titleSection
                tagsSection
                outcomesSection
                examSection
            }
            .formStyle(.grouped)
            .navigationTitle(model.isNew ? "New Deck" : "Edit Deck")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbarContent }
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
            .frame(minWidth: 520, idealWidth: 560, minHeight: 560, idealHeight: 640)
        #endif
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var titleSection: some View {
        Section("Title") {
            TextField("Title", text: $model.draft.title, prompt: Text("e.g. Linear Algebra: Eigenvalues"))
                .labelsHidden()
                .accessibilityIdentifier("deckTitleField")
        }
    }

    private var tagsSection: some View {
        Section {
            if !model.draft.tags.isEmpty {
                FlowLayout {
                    ForEach(model.draft.tags, id: \.self) { tag in
                        TagChip(tag: tag) { model.removeTag(tag) }
                    }
                }
            }
            TextField("Add tag", text: $model.newTagText, prompt: Text("Add a tag, then press Return"))
                .labelsHidden()
                .onSubmit { model.commitTagText() }
                .onChange(of: model.newTagText) { _, value in
                    if value.contains(",") { model.commitTagText() }
                }
                .accessibilityIdentifier("deckTagField")
        } header: {
            Text("Topic tags")
        } footer: {
            Text("Separate tags with commas. Tags help you filter your library.")
        }
    }

    private var outcomesSection: some View {
        Section {
            ForEach($model.draft.outcomes) { $outcome in
                HStack {
                    TextField(
                        "Learning outcome", text: $outcome.text,
                        prompt: Text("What should you be able to do or explain?"), axis: .vertical
                    )
                    .labelsHidden()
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
            .onMove { model.moveOutcomes(from: $0, to: $1) }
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
        Section {
            Toggle("Set an exam date", isOn: Binding(get: { model.hasExamDate }, set: { model.hasExamDate = $0 }))
            if let date = model.draft.examDate {
                DatePicker(
                    "Exam date",
                    selection: Binding(get: { date }, set: { model.draft.examDate = $0 }),
                    displayedComponents: .date)
            }
        } header: {
            Text("Exam")
        } footer: {
            Text("Optional. When set, the app will pace reviews towards this date.")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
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
            .accessibilityIdentifier("saveDeckButton")
        }
    }
}
