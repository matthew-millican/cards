import Domain
import Scheduling
import SwiftUI

/// Asks the AI for a better version of a problem card and shows it next to the current one, to accept or discard.
struct CardRewriteView: View {
    @State private var model: CardRewriteViewModel
    @Environment(\.dismiss) private var dismiss
    private let onApplied: () -> Void

    init(
        health: CardHealth, deck: Deck, environment: AppEnvironment, changes: ChangeTracker,
        onApplied: @escaping () -> Void
    ) {
        _model = State(
            initialValue: CardRewriteViewModel(health: health, deck: deck, environment: environment, changes: changes))
        self.onApplied = onApplied
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .idle: idle
                case .loading: ProgressView("Asking the AI…").frame(maxWidth: .infinity, maxHeight: .infinity)
                case .proposed(let rewrite): proposal(rewrite)
                }
            }
            .themedToolbar()
            .navigationTitle("Suggested rewrite")
            .toolbar { ToolbarItem(placement: .cancellationAction) { ToolbarButton("Close") { dismiss() } } }
            .task { await model.suggest() }
            .onChange(of: model.isApplied) { _, applied in
                if applied {
                    dismiss()
                    onApplied()
                }
            }
            .errorAlert($model.errorMessage)
        }
        #if os(macOS)
            .scaledFrame(minWidth: 560, minHeight: 600)
        #endif
    }

    private var idle: some View {
        ContentUnavailableView {
            Label("No suggestion", systemImage: "wand.and.stars")
        } description: {
            Text("The AI could not suggest a rewrite just now.")
        } actions: {
            Button("Try Again") { Task { await model.suggest() } }
        }
    }

    private func proposal(_ rewrite: CardRewrite) -> some View {
        Form {
            ScaledSection("Why") { Text(rewrite.rationale) }
            ScaledSection("Changes") {
                ForEach(CardDifference.between(model.health.card, rewrite.card)) { row in difference(row) }
            }
            ScaledSection {
                SegmentedChoice(
                    selection: $model.startsOver, options: [false, true], title: { $0 ? "Start over" : "Keep it" }
                )
                .accessibilityLabel("Your progress on this card")
            } footer: {
                Text(
                    model.startsOver
                        ? "The meaning changed, so the card will be studied as new. Its earlier answers are kept."
                        : "Only the wording changed, so what you have already learned still counts.")
            }
            ScaledSection {
                Button("Use This Version") { Task { await model.apply() } }
                    .keyboardShortcut(.defaultAction)
                Button("Try Again") { Task { await model.suggest() } }
                Button("Discard") { model.discard() }
            }
        }
        .formStyle(.grouped)
        .background(.pageBackground)
    }

    private func difference(_ row: CardDifference) -> some View {
        ScaledVStack(alignment: .leading, spacing: 6) {
            Text(row.title).scaledFont(.subheadline).foregroundStyle(.secondaryText)
            if row.isChanged {
                RichText(row.before, size: 14).foregroundStyle(.secondaryText).strikethrough()
                RichText(row.after, size: 14)
                    .scaledPadding(6)
                    .background(.successFill, in: RoundedRectangle(cornerRadius: 6))
            } else {
                RichText(row.after, size: 14)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
