import Domain
public import SwiftUI

/// The app's main screen: deck library on the left, selected deck on the right.
public struct RootView: View {
    private enum Sheet: Identifiable {
        case newDeck
        case editDeck(Deck)
        case recentlyDeleted
        case settings

        var id: String {
            switch self {
            case .newDeck: "newDeck"
            case .editDeck(let deck): "edit-\(deck.id)"
            case .recentlyDeleted: "recentlyDeleted"
            case .settings: "settings"
            }
        }
    }

    private let environment: AppEnvironment
    @State private var changes: ChangeTracker
    @State private var library: DeckLibraryViewModel
    @State private var selection: UUID?
    @State private var sheet: Sheet?
    @State private var modes = ModeController()
    @State private var backup: BackupViewModel

    public init(environment: AppEnvironment) {
        self.environment = environment
        let tracker = ChangeTracker()
        _changes = State(initialValue: tracker)
        _backup = State(initialValue: BackupViewModel(environment: environment, changes: tracker))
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
                onShowDeleted: { sheet = .recentlyDeleted },
                onExport: { includingHistory in Task { await backup.export(includingHistory: includingHistory) } },
                onImport: { backup.isImporting = true },
                onShowSettings: { sheet = .settings }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) { modeBar }
            .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 420)
        } detail: {
            if modes.mode == .session {
                NavigationStack {
                    StudyView(environment: environment) { modes.select(.off) }
                }
            } else if let selection {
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
        .fileExporter(
            isPresented: $backup.isExporting, document: backup.document, contentType: .json,
            defaultFilename: "Cards backup"
        ) { backup.exported($0) }
        .fileImporter(isPresented: $backup.isImporting, allowedContentTypes: [.json]) { picked in
            Task { await backup.restore(from: picked) }
        }
        .errorAlert($backup.errorMessage)
        .alert("Import complete", isPresented: $backup.notice.isPresent()) {
            Button("OK") {}
        } message: {
            Text(backup.notice ?? "")
        }
        .onChange(of: selection) { _, newSelection in
            if newSelection != nil { modes.select(.off) }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .newDeck:
                DeckEditorView(deck: nil, environment: environment, changes: changes)
            case .editDeck(let deck):
                DeckEditorView(deck: deck, environment: environment, changes: changes)
            case .recentlyDeleted:
                RecentlyDeletedView(environment: environment, changes: changes)
            case .settings:
                SettingsView(environment: environment)
            }
        }
    }

    private var modeBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Mode", selection: Binding(get: { modes.mode }, set: { modes.select($0) })) {
                ForEach(ModeController.available, id: \.self) { Text($0.rawValue.capitalized) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel("Study mode")
            .accessibilityIdentifier("modePicker")
            Text("Ambient mode arrives in a later stage.").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.bar)
    }
}
