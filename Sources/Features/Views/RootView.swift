import Domain
public import SwiftUI

/// The app's main screen: deck library on the left, selected deck on the right.
public struct RootView: View {
    private enum Sheet: Identifiable {
        case newDeck
        case editDeck(Deck)
        case recentlyDeleted

        var id: String {
            switch self {
            case .newDeck: "newDeck"
            case .editDeck(let deck): "edit-\(deck.id)"
            case .recentlyDeleted: "recentlyDeleted"
            }
        }
    }

    private let environment: AppEnvironment
    @State private var changes: ChangeTracker
    @State private var library: DeckLibraryViewModel
    @State private var selection: UUID?
    @State private var sheet: Sheet?
    // Placeholder until Stage 2/4 make modes real.
    @State private var mode: AppMode = .off

    public init(environment: AppEnvironment) {
        self.environment = environment
        let tracker = ChangeTracker()
        _changes = State(initialValue: tracker)
        _library = State(
            initialValue: DeckLibraryViewModel(decks: environment.decks, changes: tracker, clock: environment.clock))
    }

    public var body: some View {
        NavigationSplitView {
            DeckLibraryView(
                model: library,
                selection: $selection,
                now: environment.clock.now,
                onNewDeck: { sheet = .newDeck },
                onEditDeck: { sheet = .editDeck($0) },
                onShowDeleted: { sheet = .recentlyDeleted }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) { modeBar }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
        } detail: {
            if let selection {
                NavigationStack {
                    DeckDetailView(deckID: selection, environment: environment, changes: changes)
                }
                .id(selection)
            } else {
                ContentUnavailableView(
                    "Select a deck", systemImage: "rectangle.stack",
                    description: Text("Choose a deck from the list, or create a new one."))
            }
        }
        .task(id: changes.revision) {
            await library.load()
            if let selection, !library.rows.contains(where: { $0.id == selection }) { self.selection = nil }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .newDeck:
                DeckEditorView(deck: nil, environment: environment, changes: changes)
            case .editDeck(let deck):
                DeckEditorView(deck: deck, environment: environment, changes: changes)
            case .recentlyDeleted:
                RecentlyDeletedView(environment: environment, changes: changes)
            }
        }
    }

    private var modeBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Mode", selection: $mode) {
                Text("Off").tag(AppMode.off)
                Text("Session").tag(AppMode.session)
                Text("Ambient").tag(AppMode.ambient)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Study mode")
            .accessibilityIdentifier("modePicker")
            Text("Study modes arrive in the next stages.").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.bar)
    }
}
