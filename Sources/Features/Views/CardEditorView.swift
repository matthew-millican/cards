public import Domain
public import SwiftUI

public struct CardEditorView: View {
    @State private var model: CardEditorViewModel

    /// Pass `nil` for `card` to create a new card in `deck`.
    public init(deck: Deck, card: Card?, environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(
            initialValue: CardEditorViewModel(
                deck: deck, card: card, cards: environment.cards, changes: changes, clock: environment.clock))
    }

    /// Makes a multiple-choice card written, from a study session; `onSaved` is called once it has been.
    init(
        writtenVersionOf card: Card, deck: Deck, environment: AppEnvironment, changes: ChangeTracker,
        onSaved: @escaping @MainActor () -> Void
    ) {
        _model = State(
            initialValue: CardEditorViewModel(
                writtenVersionOf: card, deck: deck, cards: environment.cards, reviews: environment.reviews,
                changes: changes, clock: environment.clock, onSaved: onSaved))
    }

    /// Edits a suggested card that is not in the deck yet; saving hands it back through `onSave`.
    init(
        suggestion card: Card, deck: Deck, environment: AppEnvironment, changes: ChangeTracker,
        onSave: @escaping @MainActor (Card) -> Void
    ) {
        _model = State(
            initialValue: CardEditorViewModel(
                suggestion: card, deck: deck, changes: changes, clock: environment.clock, onSave: onSave))
    }

    public var body: some View {
        Form {
            if let source = model.source {
                ScaledSection {
                    Label("Made from \(source.citation)", systemImage: "doc.richtext").foregroundStyle(.secondaryText)
                }
            }
            if !model.visibleIssues.isEmpty {
                ScaledSection { IssueList(messages: model.visibleIssues.map(\.message)) }
            }
            if model.isMakingWritten {
                ScaledSection {
                    Label(
                        """
                        The correct option is now the reference answer. Reword the question so it makes sense \
                        without options. Saving starts this card's schedule over.
                        """,
                        systemImage: "pencil.line"
                    )
                    .foregroundStyle(.secondaryText)
                }
            } else {
                ScaledSection {
                    SegmentedChoice(
                        selection: $model.kind, options: CardKind.allCases,
                        title: { $0 == .multipleChoice ? "Multiple choice" : "Free text" }
                    )
                    .accessibilityLabel("Card type")
                    .accessibilityIdentifier("cardKindPicker")
                }
            }
            ScaledSection {
                MathTextEditor(title: "Question", text: $model.prompt, prompt: "Write the question")
                FormattingHelp()
            }
            if model.kind == .multipleChoice {
                optionsSection
                ambientSection
            } else {
                freeTextSection
            }
            ScaledSection {
                MathTextEditor(
                    title: "Explanation (optional)", text: $model.explanation, prompt: "Shown after you answer",
                    minHeight: 50)
            } footer: {
                if model.explanation.isBlank {
                    Text("Worth adding: this is what you see after a wrong answer or \"I don't know\".")
                }
            }
            if !model.deck.outcomes.isEmpty { outcomesSection }
            if !model.formattingWarnings.isEmpty {
                ScaledSection("Formatting problems") { IssueList(messages: model.formattingWarnings, color: .warning) }
            }
        }
        .background(.pageBackground)
        #if os(iOS)
            .toolbar { FormatBar() }
        #endif
        .editorChrome(
            title: model.isMakingWritten ? "Make It Written" : model.isNew ? "New Card" : "Edit Card",
            isDirty: model.isDirty, isSaving: model.isSaving,
            errorMessage: $model.errorMessage, save: model.save
        )
        #if os(macOS)
            .sheetSized(minWidth: 560, idealWidth: 620, idealHeight: 640)
        #endif
    }

    private var optionsSection: some View {
        ScaledSection {
            ForEach(Array(model.options.enumerated()), id: \.element.id) { index, option in
                let isCorrect = model.correctOptionID == option.id
                ScaledVStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Button {
                            model.correctOptionID = option.id
                        } label: {
                            Image(systemName: isCorrect ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isCorrect ? ThemeStyle.success : ThemeStyle.secondaryText)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(
                            isCorrect ? "Option \(index + 1), correct" : "Mark option \(index + 1) as correct")
                        OptionField(
                            number: index + 1,
                            text: Binding(
                                get: { model.optionText(id: option.id) },
                                set: { model.setOptionText($0, id: option.id) }))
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
                    if option.text.contains("$") { RichText(option.text, size: 15).scaledPadding(.leading, 28) }
                }
            }
            .onMove { model.options.move(fromOffsets: $0, toOffset: $1) }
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

    private var ambientSection: some View {
        ScaledSection {
            Toggle("Show in ambient mode", isOn: $model.showsInAmbient)
                .accessibilityIdentifier("showsInAmbientToggle")
        } footer: {
            Text("Turn off for a card that needs working through: it is then asked only in study sessions.")
        }
    }

    private var freeTextSection: some View {
        ScaledSection {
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

    private var outcomesSection: some View {
        ScaledSection {
            ForEach(model.deck.outcomes) { outcome in
                let isSelected = model.selectedOutcomeIDs.contains(outcome.id)
                Button {
                    model.toggleOutcome(outcome.id)
                } label: {
                    Label {
                        Text(outcome.text).foregroundStyle(.primaryText).multilineTextAlignment(.leading)
                    } icon: {
                        Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                            .foregroundStyle(isSelected ? ThemeStyle.accentText : ThemeStyle.secondaryText)
                    }
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        } header: {
            Text("Learning outcomes this card tests")
        } footer: {
            Text("Linking cards to outcomes lets the app tell which outcomes are well covered.")
        }
    }
}

/// The text field of one answer option. It has its own selection, so ⌘B and ⌘I format this option's text.
private struct OptionField: View {
    let number: Int
    @Binding var text: String
    @State private var selection: TextSelection?

    var body: some View {
        TextField(
            "Option \(number)", text: $text, selection: $selection, prompt: Text("Option \(number)"), axis: .vertical
        )
        .formatsMarkdown(text: $text, selection: $selection)
        .labelsHidden()
        .autocorrectionDisabled()
        .themedField()
        .accessibilityIdentifier("option-\(number)")
    }
}
