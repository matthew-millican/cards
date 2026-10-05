import Domain
import Features
import Grading
import Persistence
import SwiftUI

@main
struct CardsApp: App {
    static let mainWindowID = "main"

    @State private var startup = Startup.make()

    var body: some Scene {
        #if os(macOS)
            Window("Cards", id: Self.mainWindowID) { content }
                .defaultSize(width: 1000, height: 700)
                .commands { textSizeCommands }
            MenuBarExtra("Cards", systemImage: "rectangle.stack") {
                if case .ready(let app) = startup { MenuBarContent(modes: app.modes, ambient: app.ambient) }
            }
        #else
            WindowGroup { content }
        #endif
    }

    /// Debug builds only: `-OpenDeck <title>`, `-OpenSettings`, `-OpenNeedsAttention` or `-OpenNewDeck`
    /// start on that screen.
    private var startScreen: StartScreen? {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-OpenDeck"), arguments.indices.contains(index + 1) {
                return .deck(titled: arguments[index + 1])
            }
            if arguments.contains("-OpenSettings") { return .settings }
            if arguments.contains("-OpenNeedsAttention") { return .needsAttention }
            if arguments.contains("-OpenNewDeck") { return .newDeck }
            if arguments.contains("-OpenWelcome") { return .welcome }
        #endif
        return nil
    }

    private var isDemoOrTest: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-UITests") || arguments.contains("-DemoData")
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

    @ViewBuilder
    private var content: some View {
        switch startup {
        case .ready(let app):
            RootView(
                environment: app.environment, changes: app.changes, modes: app.modes, ambient: app.ambient,
                appearance: app.appearance, start: startScreen, showsWelcome: !isDemoOrTest
            )
            .textSized(by: app.appearance)
            .task {
                _ = try? await app.environment.snapshots?.snapshotIfDue()
                await seedDemoData(app)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Cards can't open your library", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
            .padding()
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
    #if os(macOS)
        let panel: AmbientPanelController
    #endif

    init(environment: AppEnvironment) {
        self.environment = environment
        changes = ChangeTracker()
        ambient = AmbientViewModel(environment: environment, changes: changes)
        modes = ModeController(ambient: ambient)
        appearance = AppearanceModel()
        #if os(macOS)
            panel = AmbientPanelController(model: ambient, appearance: appearance)
        #endif
    }
}

private enum Startup {
    case ready(AppParts)
    case failed(String)

    /// Daily copies of the library, kept in the app's own Application Support folder.
    private static func snapshots(of store: CardsStore) -> BackupSnapshots {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return BackupSnapshots(
            service: BackupService(decks: store, cards: store, reviews: store, clock: SystemClock()), decks: store,
            directory: support.appending(path: "Backups"), clock: SystemClock())
    }

    @MainActor
    static func make() -> Startup {
        // UI tests and demo data launch with a throwaway database, no Keychain and a stand-in grader.
        let arguments = ProcessInfo.processInfo.arguments
        let isUITest = arguments.contains("-UITests") || arguments.contains("-DemoData")
        do {
            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(inMemory: isUITest))
            let keys: any APIKeyStore = isUITest ? InMemoryKeyStore() : KeychainKeyStore()
            let settings = GradingSettings()
            let grader: any AnswerGrader = isUITest ? UITestGrader() : AnthropicGrader(keys: keys, settings: settings)
            let improver: any CardImprover =
                isUITest ? UITestImprover() : AnthropicCardImprover(keys: keys, settings: settings)
            return .ready(
                AppParts(
                    environment: AppEnvironment(
                        decks: store, cards: store, reviews: store, grader: grader, improver: improver, apiKeys: keys,
                        gradingSettings: settings, snapshots: isUITest ? nil : snapshots(of: store))))
        } catch {
            return .failed("The database could not be opened (\(String(describing: type(of: error)))).")
        }
    }
}
