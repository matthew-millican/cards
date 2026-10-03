import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("ModeController")
struct ModeControllerTests {
    private func freshDefaults() -> UserDefaults {
        let name = "cards-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("starts off when nothing was saved")
    func startsOff() {
        #expect(ModeController(defaults: freshDefaults()).mode == .off)
    }

    @Test("switching between off and session works and is remembered on the next launch")
    func persists() {
        let defaults = freshDefaults()
        let controller = ModeController(defaults: defaults)
        controller.select(.session)
        #expect(controller.mode == .session)
        #expect(ModeController(defaults: defaults).mode == .session)
        controller.select(.off)
        #expect(ModeController(defaults: defaults).mode == .off)
    }

    @Test("ambient mode cannot be selected yet")
    func ambientIsUnavailable() {
        let controller = ModeController(defaults: freshDefaults())
        controller.select(.ambient)
        #expect(controller.mode == .off)
    }

    @Test("a saved mode that is unavailable or unknown falls back to off")
    func badSavedValue() {
        let defaults = freshDefaults()
        defaults.set("ambient", forKey: "appMode")
        #expect(ModeController(defaults: defaults).mode == .off)
        defaults.set("nonsense", forKey: "appMode")
        #expect(ModeController(defaults: defaults).mode == .off)
    }
}
