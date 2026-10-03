import Domain
import Features
import Grading
import Persistence
import SwiftUI

@main
struct CardsApp: App {
    @State private var startup = Startup.make()

    var body: some Scene {
        WindowGroup {
            switch startup {
            case .ready(let environment):
                RootView(environment: environment)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Cards can't open your library", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                }
                .padding()
            }
        }
        #if os(macOS)
            .defaultSize(width: 1000, height: 700)
        #endif
    }
}

/// Builds the app's dependencies once at launch.
private enum Startup {
    case ready(AppEnvironment)
    case failed(String)

    static func make() -> Startup {
        // UI tests launch with -UITests: a throwaway database, no Keychain and a stand-in grader.
        let isUITest = ProcessInfo.processInfo.arguments.contains("-UITests")
        do {
            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(inMemory: isUITest))
            let keys: any APIKeyStore = isUITest ? InMemoryKeyStore() : KeychainKeyStore()
            let settings = GradingSettings()
            let grader: any AnswerGrader = isUITest ? UITestGrader() : AnthropicGrader(keys: keys, settings: settings)
            return .ready(
                AppEnvironment(
                    decks: store, cards: store, reviews: store, grader: grader, apiKeys: keys, gradingSettings: settings
                ))
        } catch {
            return .failed("The database could not be opened (\(String(describing: type(of: error)))).")
        }
    }
}
