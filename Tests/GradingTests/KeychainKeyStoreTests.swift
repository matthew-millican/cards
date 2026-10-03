import Foundation
import Testing

@testable import Grading

@Suite("KeychainKeyStore")
struct KeychainKeyStoreTests {
    @Test("a saved key is read back, replaced by a newer one, and gone after delete")
    func roundTrip() throws {
        // A throwaway service name keeps this away from the app's real key.
        let store = KeychainKeyStore(service: "com.mdm.Cards.tests.\(UUID().uuidString)")
        defer { try? store.delete() }

        #expect(try store.load() == nil)
        try store.save("sk-first")
        #expect(try store.load() == "sk-first")
        try store.save("sk-second")
        #expect(try store.load() == "sk-second")
        try store.delete()
        #expect(try store.load() == nil)
        try store.delete()
    }
}
