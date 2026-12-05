import SwiftUI

/// The Curriculum view's detail column: the chosen check's report, or a way to start one.
struct CurriculumDetailView: View {
    let selection: UUID?
    let hasChecks: Bool
    let environment: AppEnvironment
    let changes: ChangeTracker
    /// Opens a new check, repeating the given one or, given nil, from scratch.
    let onNewCheck: (UUID?) -> Void

    var body: some View {
        NavigationStack {
            if let selection {
                CurriculumReportView(checkID: selection, environment: environment, changes: changes) {
                    onNewCheck(selection)
                }
            } else {
                EmptyState(
                    hasChecks ? "No check selected" : "Check your decks against a revision guide",
                    systemImage: "list.bullet.clipboard",
                    description: "See which of an exam's topics your cards cover, which they miss, and which need work."
                ) {
                    Button("New Check…") { onNewCheck(nil) }
                }
                .background(.pageBackground)
            }
        }
        .id(selection)
    }
}
