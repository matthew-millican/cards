import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("ModeController")
struct ModeControllerTests {
    private let harness = Harness()

    private func makeController(_ defaults: UserDefaults = Harness.freshDefaults()) -> ModeController {
        harness.modes(ambient: harness.ambient(), defaults: defaults)
    }

    @Test("starts off when nothing was saved")
    func startsOff() {
        #expect(makeController().mode == .off)
    }

    @Test("ambient is remembered on the next launch; a session never is")
    func persists() {
        let defaults = Harness.freshDefaults()
        let controller = makeController(defaults)
        controller.setAmbient(true)
        #expect(makeController(defaults).mode == .ambient)
        controller.startSession()
        #expect(makeController(defaults).mode == .ambient)
        controller.endSession()
        controller.setAmbient(false)
        #expect(makeController(defaults).mode == .off)
    }

    @Test("a session pauses ambient cards, and ending it brings them back")
    func sessionPausesAmbient() async {
        let ambient = harness.ambient()
        let modes = harness.modes(ambient: ambient)
        modes.setAmbient(true)
        while ambient.nextCardAt == nil { await Task.yield() }

        modes.startSession()
        #expect(modes.mode == .session)
        #expect(modes.isAmbientOn)
        #expect(ambient.nextCardAt == nil)

        modes.endSession()
        #expect(modes.mode == .ambient)
        while ambient.nextCardAt == nil { await Task.yield() }
    }

    @Test("turning ambient off during a session takes effect when it ends")
    func ambientOffDuringSession() {
        let modes = makeController()
        modes.setAmbient(true)
        modes.startSession()
        modes.setAmbient(false)
        #expect(!modes.isAmbientOn)
        #expect(modes.mode == .session)
        modes.endSession()
        #expect(modes.mode == .off)
    }

    @Test("a saved mode that is unknown, or a saved session, falls back to off")
    func badSavedValue() {
        let defaults = Harness.freshDefaults()
        defaults.set("nonsense", forKey: "appMode")
        #expect(makeController(defaults).mode == .off)
        defaults.set("session", forKey: "appMode")
        #expect(makeController(defaults).mode == .off)
    }

    @Test("the ambient status says what ambient mode is doing, and why a card waits")
    func ambientStatus() async {
        let ambient = harness.ambient()
        let modes = harness.modes(ambient: ambient)
        let now = harness.clock.now
        #expect(modes.ambientStatus(now: now).hasPrefix("A quick card"))

        // Active hours that start after now, so the next card waits for them.
        let hour = Calendar.current.component(.hour, from: now)
        ambient.config.activeFromHour = hour < 23 ? hour + 1 : 0
        ambient.config.activeUntilHour = hour < 23 ? 24 : 23
        modes.setAmbient(true)
        while ambient.nextCard == nil { await Task.yield() }
        #expect(modes.ambientStatus(now: now).contains("Cards come between"))

        modes.startSession()
        #expect(modes.ambientStatus(now: now) == "Resumes after this session")
        modes.endSession()

        ambient.config.activeFromHour = 0
        ambient.config.activeUntilHour = 24
        while ambient.nextCard?.reason != .interval { await Task.yield() }
        #expect(modes.ambientStatus(now: now) == "Next card in 30 minutes")
    }
}
