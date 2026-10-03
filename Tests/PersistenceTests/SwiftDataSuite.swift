import Persistence
import SwiftData
import Testing

/// Every SwiftData test lives under this suite. Creating containers concurrently intermittently crashes the
/// test process, so the whole group runs one test at a time.
@Suite("SwiftData", .serialized)
enum SwiftDataSuite {
    static func makeStore() throws -> CardsStore {
        CardsStore(modelContainer: try PersistenceController.makeContainer(inMemory: true))
    }
}
