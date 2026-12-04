import Domain
import Features
import Grading
import Persistence
import SwiftData
import SwiftUI

#if os(iOS)
    import UserNotifications
#endif

@main
struct CardsApp: App {
    static let mainWindowID = "main"

    @State private var startup = Startup.opening
    #if os(iOS)
        /// The system's notification delegate from launch, as taps on ambient notifications need (see
        /// `AmbientNotificationDelegate`).
        private let notifications = AmbientNotificationDelegate()
        @Environment(\.scenePhase) private var scenePhase

        init() {
            UNUserNotificationCenter.current().delegate = notifications
        }
    #endif

    var body: some Scene {
        #if os(macOS)
            Window("Cadence", id: Self.mainWindowID) { content }
                .defaultSize(width: 1000, height: 700)
                // Opens at launch even if it was closed when the app last quit, so the app never starts with no window.
                .defaultLaunchBehavior(.presented)
                .commands {
                    textSizeCommands
                    FormatCommands()
                }
            Settings {
                if case .ready(let app) = startup {
                    SettingsView(
                        environment: app.environment, ambient: app.ambient, appearance: app.appearance,
                        changes: app.changes, sync: app.sync
                    )
                    .styled(by: app.appearance)
                }
            }
            // Settings opens when asked for, not because it was open when the app last quit.
            .restorationBehavior(.disabled)
            MenuBarExtra("Cadence", systemImage: "rectangle.stack") {
                if case .ready(let app) = startup { MenuBarContent(modes: app.modes, ambient: app.ambient) }
            }
        #else
            WindowGroup { content }
                .commands { FormatCommands() }
        #endif
    }

    /// Debug builds only: `-OpenDecks`, `-StartStudying`, `-OpenDeck <title>`, `-OpenSettings`, `-OpenNeedsAttention`,
    /// `-OpenCurriculumChecker`, `-OpenNewDeck` or `-OpenWelcome` start on that screen, and `-OpenSamplePDF` makes a
    /// new deck from a sample PDF.
    private var startScreen: StartScreen? {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-OpenDeck"), arguments.indices.contains(index + 1) {
                return .deck(titled: arguments[index + 1])
            }
            if arguments.contains("-OpenDecks") { return .decks }
            if arguments.contains("-StartStudying") { return .studying }
            if arguments.contains("-OpenSettings") { return .settings }
            if arguments.contains("-OpenNeedsAttention") { return .needsAttention }
            if arguments.contains("-OpenCurriculumChecker") { return .curriculumChecker }
            if arguments.contains("-OpenNewDeck") { return .newDeck }
            if arguments.contains("-OpenWelcome") { return .welcome }
            if arguments.contains("-OpenSamplePDF") {
                return .newDeckFromPDF(SamplePDF.make(), title: "Sample Lecture")
            }
        #endif
        return nil
    }

    /// Debug builds only: `-DemoData` fills a throwaway database with sample decks, `-SeedDemoData` adds them to the
    /// real library, and `-RemoveDemoData` takes them out again (see the Makefile).
    private func seedDemoData(_ app: AppParts) async {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-RemoveDemoData") {
                try? await DemoData.remove(from: app.environment)
            } else if arguments.contains("-DemoData") || arguments.contains("-SeedDemoData") {
                try? await DemoData.seed(into: app.environment, now: Date())
            }
            app.changes.didChange()
        #endif
    }

    #if os(macOS)
        private var appearance: AppearanceModel? {
            if case .ready(let app) = startup { app.appearance } else { nil }
        }

        @CommandsBuilder
        private var textSizeCommands: some Commands {
            CommandGroup(after: .toolbar) {
                Button("Make Text Bigger") { appearance?.grow() }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(appearance?.canGrow != true)
                Button("Make Text Smaller") { appearance?.shrink() }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(appearance?.canShrink != true)
            }
        }
    #endif

    private var content: some View {
        Group {
            switch startup {
            case .opening:
                ProgressView()
            case .ready(let app):
                ready(app)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Cadence can't open your library", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                }
                .padding()
            }
        }
        .task {
            if case .opening = startup { startup = await Startup.make() }
        }
    }

    private func ready(_ app: AppParts) -> some View {
        RootView(
            environment: app.environment, changes: app.changes, modes: app.modes, ambient: app.ambient,
            appearance: app.appearance, sync: app.sync, start: startScreen, showsWelcome: !Startup.usesThrowawayLibrary
        )
        .styled(by: app.appearance)
        #if os(iOS)
            // Ambient cards are notifications planned ahead, so they are planned again whenever the app is opened.
            .onChange(of: scenePhase) {
                if scenePhase == .active { app.ambient.setRunning(app.modes.mode == .ambient) }
            }
        #endif
        .task {
            #if os(iOS)
                notifications.onOpen = { await app.ambient.open($0) }
            #endif
            _ = try? await app.environment.snapshots?.snapshotIfDue()
            try? await app.environment.drafts.removeOrphans(decks: app.environment.decks)
            await seedDemoData(app)
        }
    }
}

/// What the app is made of, built once at launch.
@MainActor
private struct AppParts {
    let environment: AppEnvironment
    let changes: ChangeTracker
    let ambient: AmbientViewModel
    let modes: ModeController
    let appearance: AppearanceModel
    let sync: SyncMonitor
    #if os(macOS)
        let panel: AmbientPanelController
    #endif

    /// `preferences` is where the mode, appearance and sync choice are kept, the same as `environment`'s other
    /// choices. `sync` is what was decided about iCloud before `container`, the library, was opened.
    init(
        environment: AppEnvironment, preferences: UserDefaults, sync: SyncState, account: any ICloudAccount,
        container: ModelContainer
    ) {
        self.environment = environment
        changes = ChangeTracker()
        self.sync = SyncMonitor(
            state: sync, settings: SyncSettings(defaults: preferences), account: account, changes: changes
        ) {
            _ = try? await SyncRepairer(modelContainer: container).repair()
        }
        self.sync.start()
        ambient = AmbientViewModel(environment: environment, changes: changes)
        modes = ModeController(ambient: ambient, defaults: preferences)
        appearance = AppearanceModel(defaults: preferences)
        #if os(macOS)
            panel = AmbientPanelController(model: ambient, appearance: appearance)
        #endif
    }
}

private enum Startup {
    case opening
    case ready(AppParts)
    case failed(String)

    /// Ambient cards are the system's notifications on the iPad and iPhone; the Mac shows its own card.
    private static var ambientNotifier: (any AmbientNotifier)? {
        #if os(iOS)
            SystemAmbientNotifier()
        #else
            nil
        #endif
    }

    /// Where the library syncs: the user's private database in this iCloud container.
    private static let iCloudContainer = "iCloud.com.mdm.Cards"

    /// The app's own Application Support folder.
    private static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    /// Daily copies of the library.
    private static func snapshots(of store: CardsStore) -> BackupSnapshots {
        BackupSnapshots(
            service: BackupService(decks: store, cards: store, reviews: store, clock: SystemClock()), decks: store,
            directory: support.appending(path: "Backups"), clock: SystemClock())
    }

    /// Suggested cards waiting for review. A throwaway library keeps its drafts in a throwaway folder too.
    private static func drafts(throwaway: Bool) -> SuggestionDrafts {
        SuggestionDrafts(directory: folder("Drafts", throwaway: throwaway))
    }

    /// The latest curriculum check. A throwaway library keeps it in a throwaway folder too.
    private static func curriculumChecks(throwaway: Bool) -> CurriculumChecks {
        CurriculumChecks(directory: folder("Curriculum", throwaway: throwaway))
    }

    private static func folder(_ name: String, throwaway: Bool) -> URL {
        throwaway
            ? FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
            : support.appending(path: name)
    }

    /// UI tests and demo data launch with a throwaway database, no Keychain and a stand-in grader.
    static var usesThrowawayLibrary: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-UITests") || arguments.contains("-DemoData")
    }

    /// Where the user's choices are kept. UI tests use a set of their own that starts empty, so a test run never
    /// changes the user's theme, mode or study rules. Demo data keeps the user's own, so it looks as they chose.
    private static func preferences() -> UserDefaults {
        let testSuite = "uitests"
        guard ProcessInfo.processInfo.arguments.contains("-UITests"), let tests = UserDefaults(suiteName: testSuite)
        else { return .standard }
        tests.removePersistentDomain(forName: testSuite)
        return tests
    }

    /// The library, with iCloud when `sync` says so. If it cannot be opened with iCloud, it is opened without, and
    /// `sync` says so.
    private static func openLibrary(throwaway: Bool, sync: inout SyncState) throws -> ModelContainer {
        if sync == .syncing {
            if let synced = try? PersistenceController.makeContainer(iCloudContainer: iCloudContainer) { return synced }
            sync = .couldNotStart
        }
        return try PersistenceController.makeContainer(inMemory: throwaway)
    }

    /// Decides about iCloud and takes a copy of the library, both before the library is opened (see `SyncLaunch`
    /// and `LibraryCopies`), then opens it. A copy that fails does not stop the library opening, and nor does
    /// iCloud: if it cannot be opened with iCloud, it is opened without.
    @MainActor
    static func make() async -> Startup {
        let throwaway = usesThrowawayLibrary
        let preferences = preferences()
        var sync =
            throwaway
            ? SyncState.throwaway
            : await SyncLaunch.decide(
                settings: SyncSettings(defaults: preferences), account: CloudKitAccount(containerID: iCloudContainer))
        if !throwaway {
            let copies = LibraryCopies(
                library: PersistenceController.libraryURL, directory: support.appending(path: "Copies Before Opening"))
            try? copies.copyBeforeOpening(now: Date())
        }
        do {
            let container = try openLibrary(throwaway: throwaway, sync: &sync)
            let store = CardsStore(modelContainer: container)
            let keys: any APIKeyStore = throwaway ? InMemoryKeyStore() : KeychainKeyStore()
            let settings = GradingSettings(defaults: preferences)
            let grader: any AnswerGrader = throwaway ? UITestGrader() : AnthropicGrader(keys: keys, settings: settings)
            let improver: any CardImprover =
                throwaway ? UITestImprover() : AnthropicCardImprover(keys: keys, settings: settings)
            let generator: any CardGenerator =
                throwaway ? UITestGenerator() : AnthropicCardGenerator(keys: keys, settings: settings)
            let curriculumChecker: any CurriculumChecker =
                throwaway ? UITestCurriculumChecker() : AnthropicCurriculumChecker(keys: keys, settings: settings)
            return .ready(
                AppParts(
                    environment: AppEnvironment(
                        decks: store, cards: store, reviews: store, grader: grader, improver: improver,
                        generator: generator, curriculumChecker: curriculumChecker, apiKeys: keys,
                        preferences: preferences, drafts: drafts(throwaway: throwaway),
                        curriculumChecks: curriculumChecks(throwaway: throwaway),
                        snapshots: throwaway ? nil : snapshots(of: store),
                        ambientNotifier: ambientNotifier),
                    preferences: preferences, sync: sync, account: CloudKitAccount(containerID: iCloudContainer),
                    container: container))
        } catch {
            return .failed("The database could not be opened (\(String(describing: type(of: error)))).")
        }
    }
}
