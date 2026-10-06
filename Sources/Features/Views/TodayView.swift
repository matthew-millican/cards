import Domain
import Scheduling
import SwiftUI

extension StudyQueue.Ready {
    /// For example "8 due · 3 new".
    var summary: String {
        let parts = [due > 0 ? "\(due) due" : nil, new > 0 ? "\(new) new" : nil].compactMap { $0 }
        return parts.isEmpty ? "Nothing due right now" : parts.joined(separator: " · ")
    }
}

/// Shown when no deck is open: what is ready to study, the streak, the decks with cards ready and the exams coming.
struct TodayView: View {
    @State private var model: TodayViewModel
    private let changes: ChangeTracker
    /// Starts a session of `scope`, or, given nil, lets the user choose what to study.
    private let onStudy: (StudyScope?) -> Void
    private let onSelectDeck: (UUID) -> Void
    private let onNewDeck: () -> Void

    init(
        environment: AppEnvironment, changes: ChangeTracker, onStudy: @escaping (StudyScope?) -> Void,
        onSelectDeck: @escaping (UUID) -> Void, onNewDeck: @escaping () -> Void
    ) {
        _model = State(initialValue: TodayViewModel(environment: environment))
        self.changes = changes
        self.onStudy = onStudy
        self.onSelectDeck = onSelectDeck
        self.onNewDeck = onNewDeck
    }

    var body: some View {
        Group {
            if model.hasLoaded, !model.hasActiveDecks {
                EmptyState(
                    "Nothing to study", systemImage: "rectangle.stack",
                    description: "Create a deck, or reopen a completed one, to start studying."
                ) {
                    Button("New Deck", action: onNewDeck)
                }
            } else {
                Form {
                    readySection
                    if !model.decksWithCards.isEmpty { decksSection }
                    if !model.exams.isEmpty { examsSection }
                }
                .formStyle(.grouped)
            }
        }
        .background(.pageBackground)
        .navigationTitle("Today")
        .task(id: changes.revision) { await model.load() }
        .errorAlert($model.errorMessage)
    }

    private var readySection: some View {
        ScaledSection {
            ScaledVStack(alignment: .leading, spacing: 10) {
                Text(model.ready.total == 1 ? "1 card ready" : "\(model.ready.total) cards ready")
                    .scaledFont(.title, weight: .bold)
                Text(model.ready.summary).foregroundStyle(.secondaryText)
                if model.streak > 0 {
                    Label("\(model.streak) day streak", systemImage: "flame.fill").foregroundStyle(.highlight)
                }
                FittingStack {
                    Button("Start Studying") { onStudy(.allDecks) }
                        .buttonStyle(.prominent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.ready.total == 0)
                        .accessibilityIdentifier("studyAllButton")
                    Button("Choose What to Study…") { onStudy(nil) }
                }
            }
            .scaledPadding(.vertical, 8)
        }
    }

    private var decksSection: some View {
        ScaledSection("Ready to study") {
            ForEach(model.decksWithCards) { line in
                row(line.deck.title, opening: line.deck) {
                    Text(line.ready.summary).foregroundStyle(.secondaryText)
                }
            }
        }
    }

    private var examsSection: some View {
        ScaledSection("Exams coming up") {
            ForEach(model.exams) { exam in
                row(exam.deck.title, opening: exam.deck) { ExamBadge(days: exam.daysLeft) }
            }
        }
    }

    private func row(_ title: String, opening deck: Deck, @ViewBuilder detail: () -> some View) -> some View {
        Button {
            onSelectDeck(deck.id)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer()
                detail()
                Image(systemName: "chevron.right").foregroundStyle(.secondaryText).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
