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
            .navigationTitle("Suggested rewrite")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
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
            Section("Why") { Text(rewrite.rationale) }
            Section("Changes") {
                ForEach(CardDifference.between(model.health.card, rewrite.card)) { row in difference(row) }
            }
            Section {
                Picker("Your progress on this card", selection: $model.startsOver) {
                    Text("Keep it").tag(false)
                    Text("Start over").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(
                    model.startsOver
                        ? "The meaning changed, so the card will be studied as new. Its earlier answers are kept."
                        : "Only the wording changed, so what you have already learned still counts.")
            }
            Section {
                Button("Use This Version") { Task { await model.apply() } }
                    .keyboardShortcut(.defaultAction)
                Button("Try Again") { Task { await model.suggest() } }
                Button("Discard") { model.discard() }
            }
        }
        .formStyle(.grouped)
    }

    private func difference(_ row: CardDifference) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.title).scaledFont(.subheadline).foregroundStyle(.secondary)
            if row.isChanged {
                RichText(row.before, size: 14).foregroundStyle(.secondary).strikethrough()
                RichText(row.after, size: 14)
                    .padding(6)
                    .background(.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 6))
            } else {
                RichText(row.after, size: 14)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
