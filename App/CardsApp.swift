import Domain
import Features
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
        do {
            // UI tests launch with -UITests so they run against a throwaway in-memory database.
            let inMemory = ProcessInfo.processInfo.arguments.contains("-UITests")
            let store = CardsStore(modelContainer: try PersistenceController.makeContainer(inMemory: inMemory))
            return .ready(AppEnvironment(decks: store, cards: store, reviews: store))
        } catch {
            return .failed("The database could not be opened (\(String(describing: type(of: error)))).")
        }
    }
}
