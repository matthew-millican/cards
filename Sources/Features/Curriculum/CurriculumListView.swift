import Domain
import SwiftUI

/// What the sidebar lists: decks, or curriculum checks on the Mac and iPad.
enum SidebarView: CaseIterable {
    case decks
    case curriculum

    var title: String {
        switch self {
        case .decks: "Decks"
        case .curriculum: "Curriculum"
        }
    }
}

/// What the Curriculum view shows beside its list: a check's report, or a new check, perhaps repeating one.
enum CurriculumSelection: Hashable {
    case check(UUID)
    case new(repeating: UUID?)
}

/// The sidebar's Curriculum view: every curriculum check, newest first.
struct CurriculumListView: View {
    @Bindable var model: CurriculumListViewModel
    @Binding var selection: CurriculumSelection?

    @State private var checkPendingDelete: CurriculumCheck?

    var body: some View {
        List {
            ForEach(model.checks) { check in
                let isSelected = selection == .check(check.id)
                Button {
                    selection = .check(check.id)
                } label: {
                    CheckRow(check: check, isSelected: isSelected)
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .contextMenu {
                    Button("Check Again") { selection = .new(repeating: check.id) }
                    Divider()
                    Button("Delete…", role: .destructive) { checkPendingDelete = check }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        checkPendingDelete = check
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.plain)
        .background(.pageBackground)
        .overlay {
            // The page beside the list says what a check is and offers to start one.
            if model.hasLoaded, model.checks.isEmpty {
                EmptyState("No checks yet", systemImage: "list.bullet.clipboard")
            }
        }
        .navigationTitle("Curriculum")
        .toolbar {
            ToolbarItem {
                Button {
                    selection = .new(repeating: nil)
                } label: {
                    Label("New Check", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
                .help("Check your decks against a revision guide (⌘N)")
                .accessibilityIdentifier("newCheckButton")
            }
        }
        .confirmationDialog(
            "Delete this check?", isPresented: $checkPendingDelete.isPresent(), titleVisibility: .visible,
            presenting: checkPendingDelete
        ) { check in
            Button("Delete Check", role: .destructive) {
                if selection == .check(check.id) { selection = nil }
                Task { await model.delete(check) }
            }
        } message: { _ in
            Text("It is deleted from all your devices. This cannot be undone.")
        }
        .errorAlert($model.errorMessage)
    }
}

private struct CheckRow: View {
    let check: CurriculumCheck
    let isSelected: Bool

    var body: some View {
        let secondary: ThemeStyle = isSelected ? .onAccent : .secondaryText
        ScaledVStack(alignment: .leading, spacing: 4) {
            Text(check.guideName).scaledFont(.headline).lineLimit(2)
                .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
            Text(check.checkedAt.formatted(date: .abbreviated, time: .shortened))
                .scaledFont(.callout)
                .foregroundStyle(secondary)
            Text(CurriculumListViewModel.topicSummary(of: check))
                .scaledFont(.callout)
                .foregroundStyle(secondary)
        }
        .sidebarRow(isSelected: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("checkRow")
    }
}
