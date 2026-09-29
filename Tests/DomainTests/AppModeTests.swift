import Foundation
import Testing

@testable import Domain

@Suite("AppMode")
struct AppModeTests {
    @Test("cannot transition to the same mode")
    func sameModeIsIllegal() {
        for mode in [AppMode.off, .session, .ambient] {
            #expect(!mode.canTransition(to: mode))
        }
    }

    @Test("all distinct transitions are allowed")
    func distinctModesAllowed() {
        #expect(AppMode.off.canTransition(to: .session))
        #expect(AppMode.session.canTransition(to: .ambient))
        #expect(AppMode.ambient.canTransition(to: .off))
    }

    @Test("only session mode allows free-text cards")
    func freeTextOnlyInSession() {
        #expect(AppMode.session.allowsFreeTextCards)
        #expect(!AppMode.ambient.allowsFreeTextCards)
        #expect(!AppMode.off.allowsFreeTextCards)
    }

    @Test("round-trips through Codable")
    func codable() throws {
        let data = try JSONEncoder().encode(AppMode.ambient)
        #expect(try JSONDecoder().decode(AppMode.self, from: data) == .ambient)
    }
}
