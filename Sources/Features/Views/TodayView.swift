import Domain
import Scheduling
import SwiftUI

/// Shown when no deck is open: what is ready to study, the streak, the decks with cards ready and the exams coming.
struct TodayView: View {
    let model: TodayViewModel
    /// Starts a session of `scope`, or, given nil, lets the user choose what to study.
    private let onStudy: (StudyScope?) -> Void
    private let onSelectDeck: (UUID) -> Void
    private let onNewDeck: () -> Void

    /// `model` is loaded by the main window, which also shows its count in the sidebar.
    init(
        model: TodayViewModel, onStudy: @escaping (StudyScope?) -> Void, onSelectDeck: @escaping (UUID) -> Void,
        onNewDeck: @escaping () -> Void
    ) {
        self.model = model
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
                PageColumn {
                    PageHeader(title: "Today") {
                        FittingStack(spacing: 12) {
                            Text(model.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            if model.streak > 0 {
                                Label("\(model.streak) day streak", systemImage: "flame.fill")
                                    .foregroundStyle(.highlight)
                            }
                        }
                    }
                    ReadyPanel(ready: model.ready) {
                        Button("Choose What to Study…") { onStudy(nil) }
                            .accessibilityIdentifier("chooseStudyButton")
                        Button("Start Studying") { onStudy(.allDecks) }
                            .buttonStyle(.prominent)
                            .keyboardShortcut(.defaultAction)
                            .disabled(model.ready.total == 0)
                            .accessibilityIdentifier("studyAllButton")
                    }
                    if !model.decksWithCards.isEmpty {
                        Panel("Ready to study") {
                            PanelRows(items: model.decksWithCards) { line in
                                row(line.deck.title, opening: line.deck) {
                                    Text(line.ready.summary).foregroundStyle(.secondaryText)
                                }
                            }
                        }
                    }
                    if !model.exams.isEmpty {
                        Panel("Exams coming up") {
                            PanelRows(items: model.exams) { exam in
                                row(exam.deck.title, opening: exam.deck) { ExamBadge(days: exam.daysLeft) }
                            }
                        }
                    }
                }
                // Hidden behind a spinner until loaded, rather than replaced by one: on iOS the page must be there
                // from the start for its large title to shrink into the bar as it scrolls.
                .opacity(model.hasLoaded ? 1 : 0)
                .overlay { if !model.hasLoaded { ProgressView() } }
            }
        }
        .background(.pageBackground)
        .navigationTitle("Today")
        .errorAlert(Bindable(model).errorMessage)
    }

    private func row(_ title: String, opening deck: Deck, @ViewBuilder detail: () -> some View) -> some View {
        Button {
            onSelectDeck(deck.id)
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(title).scaledFont(.title3)
                Spacer()
                detail()
                Image(systemName: "chevron.right").foregroundStyle(.secondaryText).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
