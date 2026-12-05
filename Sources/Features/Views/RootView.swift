import Domain
public import SwiftUI

#if os(iOS)
    import UIKit
#endif

/// Where the app opens when it is told to, for development and UI tests. Normally it opens on the library.
public enum StartScreen: Equatable, Sendable {
    /// The deck list, which an iPhone otherwise shows only after going back from Today.
    case decks
    /// A session of every active deck, as Today's Start Studying begins.
    case studying
    case deck(titled: String)
    case settings
    case needsAttention
    /// The sidebar's Curriculum view, on the Mac and iPad.
    case curriculumChecker
    case newDeck
    case welcome
    /// A new deck made from this PDF, as if it had been chosen with New Deck from a PDF.
    case newDeckFromPDF(Data, title: String)
}

/// What a session is asked to do: study `scope`, or let the user choose when it is nil; and whether it is practice.
private struct SessionRequest: Hashable {
    var scope: StudyScope?
    var isPractice = false
}

/// The app's main screen: the deck library or curriculum checks on the left, the one selected on the right.
public struct RootView: View {
    private enum Sheet: Identifiable {
        case newDeck
        case editDeck(Deck)
        case recentlyDeleted
        case needsAttention
        case settings
        case welcome
        /// The card of a tapped ambient notification, on the iPad and iPhone.
        case ambientQuestion

        var id: String {
            switch self {
            case .newDeck: "newDeck"
            case .editDeck(let deck): "edit-\(deck.id)"
            case .recentlyDeleted: "recentlyDeleted"
            case .needsAttention: "needsAttention"
            case .settings: "settings"
            case .welcome: "welcome"
            case .ambientQuestion: "ambientQuestion"
            }
        }
    }

    private let environment: AppEnvironment
    private let changes: ChangeTracker
    private let modes: ModeController
    private let ambient: AmbientViewModel
    private let appearance: AppearanceModel
    private let sync: SyncMonitor
    private let start: StartScreen?
    private let showsWelcome: Bool
    private var dismissals: Dismissals { environment.dismissals }
    /// The sidebar's widths. It opens wider as the text grows, but no wider than `sidebarMaxIdealWidth`, so large text
    /// leaves the deck page most of the window; it can still be dragged wider. Its rows wrap or shorten to fit.
    private static let sidebarMinWidth: CGFloat = 260
    private static let sidebarIdealWidth: CGFloat = 300
    private static let sidebarMaxIdealWidth: CGFloat = 380
    private static let sidebarMaxWidth: CGFloat = 420

    @Environment(\.textScale) private var textScale
    #if os(macOS)
        @Environment(\.openSettings) private var openSettings
    #endif
    @State private var hasStarted = false
    @State private var library: DeckLibraryViewModel
    @State private var today: TodayViewModel
    @State private var selection: UUID?
    @State private var sidebarView = SidebarView.decks
    @State private var curriculum: CurriculumListViewModel
    @State private var curriculumSelection: CurriculumSelection?
    /// Which column an iPhone shows, as it has room for only one: Today and decks are in the detail column, the
    /// deck list in the sidebar. It opens on Today. Wider screens show both, so ignore it.
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var session = SessionRequest()
    @State private var isChoosingPDFForNewDeck = false
    /// A PDF a new deck was just made from, for its page to start making cards from.
    @State private var startingPDF: PDFImport?
    @State private var sheet: Sheet?

    public init(
        environment: AppEnvironment, changes: ChangeTracker, modes: ModeController, ambient: AmbientViewModel,
        appearance: AppearanceModel, sync: SyncMonitor, start: StartScreen? = nil, showsWelcome: Bool = true
    ) {
        self.environment = environment
        self.changes = changes
        self.modes = modes
        self.ambient = ambient
        self.appearance = appearance
        self.sync = sync
        self.start = start
        self.showsWelcome = showsWelcome
        _library = State(
            initialValue: DeckLibraryViewModel(decks: environment.decks, changes: changes, clock: environment.clock))
        _today = State(initialValue: TodayViewModel(environment: environment))
        _curriculum = State(initialValue: CurriculumListViewModel(environment: environment, changes: changes))
    }

    /// The Curriculum Checker is on the Mac and iPad only: a revision guide and a report of many topics want a large
    /// screen.
    private var hasCurriculum: Bool {
        #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .pad
        #else
            true
        #endif
    }

    public var body: some View {
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            sidebar
                // Its own file picker: the window's one is for importing a library.
                .fileImporter(isPresented: $isChoosingPDFForNewDeck, allowedContentTypes: [.pdf]) { result in
                    if case .success(let url) = result { Task { await newDeck { try PDFImport(url: url) } } }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if hasCurriculum {
                        SegmentedChoice(selection: $sidebarView, options: SidebarView.allCases, title: \.title)
                            .accessibilityLabel("Show")
                            .scaledPadding(.horizontal, 12)
                            .scaledPadding(.top, 8)
                            .background(.pageBackground)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        if let notice = sync.notice { SyncNotice(text: notice, onShow: showSettings) }
                        AmbientBar(modes: modes)
                    }
                }
                .navigationSplitViewColumnWidth(
                    min: Self.sidebarMinWidth,
                    ideal: min(Self.sidebarIdealWidth * textScale, Self.sidebarMaxIdealWidth),
                    max: Self.sidebarMaxWidth * textScale)
        } detail: {
            if sidebarView == .curriculum {
                curriculumDetail
            } else if modes.mode == .session {
                NavigationStack {
                    StudyView(
                        environment: environment, changes: changes, scope: session.scope,
                        isPractice: session.isPractice
                    ) {
                        modes.endSession()
                    }
                }
                .id(session)
            } else if let selection {
                NavigationStack {
                    DeckDetailView(
                        deckID: selection, environment: environment, changes: changes, startingPDF: $startingPDF,
                        onStudy: { study(.deck(selection)) },
                        onPractise: { startSession(SessionRequest(scope: .deck(selection), isPractice: true)) })
                }
                .id(selection)
            } else {
                NavigationStack {
                    TodayView(
                        model: today, onStudy: study, onSelectDeck: { selection = $0 }, onNewDeck: { sheet = .newDeck })
                }
            }
        }
        .task(id: changes.revision) {
            await library.load()
            await today.load()
            if hasCurriculum { await curriculum.load() }
            openStartScreen()
            if let selection, !library.rows.contains(where: { $0.id == selection }) { self.selection = nil }
            if case .check(let id) = curriculumSelection, !curriculum.checks.contains(where: { $0.id == id }) {
                curriculumSelection = nil
            }
        }
        .onChange(of: selection) { _, newSelection in
            guard newSelection != nil else { return }
            modes.endSession()
            // On an iPhone, which shows one column at a time, choosing a deck opens its page.
            compactColumn = .detail
        }
        .onChange(of: curriculumSelection) { if curriculumSelection != nil { compactColumn = .detail } }
        // Going back to the list on a narrow screen leaves nothing chosen, so the same one can be opened again.
        .onChange(of: compactColumn) {
            if compactColumn == .sidebar {
                selection = nil
                curriculumSelection = nil
            }
        }
        .sheet(item: $sheet, onDismiss: sheetDismissed, content: { sheetContent($0).themedSheet() })
        #if os(iOS)
            // A tapped ambient notification opens its card over whatever is on screen.
            .onChange(of: ambient.phase) {
                switch ambient.phase {
                case .asking: sheet = .ambientQuestion
                // Never left up empty.
                case .idle: if sheet?.id == Sheet.ambientQuestion.id { sheet = nil }
                case .revealed: break
                }
            }
            .onChange(of: ambient.cardIsGone) { if ambient.cardIsGone { showDeckList() } }
            .alert("That card is no longer there", isPresented: cardIsGone) { Button("OK") {} }
        #endif
    }

    private func sheetDismissed() {
        changes.didChange()
        #if os(iOS)
            // A sheet swapped for a notification's card closes too; the card stays open then.
            if sheet?.id != Sheet.ambientQuestion.id { ambient.dismiss() }
        #endif
    }

    #if os(iOS)
        private var cardIsGone: Binding<Bool> {
            Binding(get: { ambient.cardIsGone }, set: { if !$0 { ambient.acknowledgeGoneCard() } })
        }

        /// Closes the card of a notification and, unless a session is under way to go back to, shows the deck list.
        private func finishAmbientQuestion() {
            ambient.dismiss()
            sheet = nil
            if modes.mode != .session { showDeckList() }
        }
    #endif

    private func showDeckList() {
        selection = nil
        compactColumn = .sidebar
    }

    /// Opens the screen the app was told to start on, or the welcome the first time the library is empty, once the
    /// library has loaded.
    private func openStartScreen() {
        guard !hasStarted else { return }
        let isFirstRun = showsWelcome && library.rows.isEmpty && dismissals.dismissedAt(Dismissals.welcomeKey) == nil
        let screen = start ?? (isFirstRun ? .welcome : nil)
        if case .deck(let title) = screen {
            // Demo data may still be loading, so try again when the library next changes.
            guard let row = library.rows.first(where: { $0.deck.title == title }) else { return }
            selection = row.id
        }
        hasStarted = true
        if let screen { show(screen) }
    }

    /// Opens `screen`, once the library has loaded. A deck is already selected by then.
    private func show(_ screen: StartScreen) {
        switch screen {
        case .deck: break
        case .decks: compactColumn = .sidebar
        case .studying: study(.allDecks)
        case .settings: showSettings()
        case .needsAttention: sheet = .needsAttention
        case .curriculumChecker: if hasCurriculum { sidebarView = .curriculum }
        case .newDeck: sheet = .newDeck
        case .welcome: sheet = .welcome
        case .newDeckFromPDF(let data, let title): Task { await newDeck { try PDFImport(data: data, title: title) } }
        }
    }

    /// The Mac's Settings window, or a sheet on the iPad.
    private func showSettings() {
        #if os(macOS)
            openSettings()
        #else
            sheet = .settings
        #endif
    }

    /// Makes a deck named after the PDF that `open` opens, opens the deck, and starts making cards from the PDF.
    private func newDeck(fromPDF open: () throws -> PDFImport) async {
        do {
            let pdf = try open()
            guard let deck = await library.createDeck(titled: pdf.title) else { return }
            startingPDF = pdf
            selection = deck.id
        } catch {
            library.errorMessage = DeckLibraryViewModel.message(for: error)
        }
    }

    /// Shows the Today screen, leaving any session.
    private func showToday() {
        selection = nil
        modes.endSession()
        compactColumn = .detail
    }

    /// Opens a session of `scope`, or, given nil, one where the user chooses what to study.
    private func study(_ scope: StudyScope?) {
        startSession(SessionRequest(scope: scope))
    }

    private func startSession(_ request: SessionRequest) {
        session = request
        modes.startSession()
    }

    private func finishWelcome(thenCreateDeck: Bool) {
        dismissals.dismiss(Dismissals.welcomeKey, at: environment.clock.now)
        sheet = thenCreateDeck ? .newDeck : nil
    }
}

extension RootView {
    @ViewBuilder
    private var sidebar: some View {
        switch sidebarView {
        case .decks:
            DeckLibraryView(
                model: library,
                selection: $selection,
                isShowingToday: selection == nil && modes.mode != .session && compactColumn == .detail,
                cardsReady: today.ready.total,
                readyByDeck: today.readyByDeck,
                now: environment.clock.now,
                onShowToday: showToday,
                onNewDeck: { sheet = .newDeck },
                onEditDeck: { sheet = .editDeck($0) },
                onShowDeleted: { sheet = .recentlyDeleted },
                onShowAttention: { sheet = .needsAttention },
                onNewDeckFromPDF: { isChoosingPDFForNewDeck = true },
                onShowSettings: showSettings
            )
        case .curriculum:
            CurriculumListView(model: curriculum, selection: $curriculumSelection)
        }
    }

    /// The chosen check's report, a new check, or a way to start one.
    private var curriculumDetail: some View {
        NavigationStack {
            switch curriculumSelection {
            case .check(let id):
                CurriculumReportView(checkID: id, environment: environment, changes: changes) {
                    curriculumSelection = .new(repeating: id)
                }
            case .new(let repeating):
                NewCurriculumCheckView(repeating: repeating, environment: environment, changes: changes) {
                    curriculumSelection = .check($0.id)
                }
            case nil:
                EmptyState(
                    curriculum.checks.isEmpty ? "Check your decks against a revision guide" : "No check selected",
                    systemImage: "list.bullet.clipboard",
                    description: "See which of an exam's topics your cards cover, which they miss, and which need work."
                ) {
                    Button("New Check") { curriculumSelection = .new(repeating: nil) }
                }
                .background(.pageBackground)
            }
        }
        .id(curriculumSelection)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .newDeck:
            DeckEditorView(deck: nil, environment: environment, changes: changes)
        case .editDeck(let deck):
            DeckEditorView(deck: deck, environment: environment, changes: changes)
        case .recentlyDeleted:
            RecentlyDeletedView(environment: environment, changes: changes)
        case .needsAttention:
            NeedsAttentionView(environment: environment, changes: changes)
        case .settings:
            // The iPad has no Settings window, so there the settings are a sheet.
            NavigationStack {
                SettingsView(
                    environment: environment, ambient: ambient, appearance: appearance, changes: changes, sync: sync
                )
                .themedToolbar()
                .sheetTitle("Settings")
                // Done goes in the bar at the top, leaving the foot of the sheet to the settings' tabs.
                .toolbar { ToolbarItem(placement: .confirmationAction) { SheetDoneButton() } }
            }
        case .ambientQuestion:
            #if os(iOS)
                AmbientQuestionView(model: ambient, onDone: finishAmbientQuestion)
            #endif
        case .welcome:
            WelcomeView(
                onCreateDeck: { finishWelcome(thenCreateDeck: true) }, onSkip: { finishWelcome(thenCreateDeck: false) })
        }
    }
}
