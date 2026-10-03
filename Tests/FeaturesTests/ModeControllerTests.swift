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

    @Test("switching between off and session works and is remembered on the next launch")
    func persists() {
        let defaults = Harness.freshDefaults()
        let controller = makeController(defaults)
        controller.select(.session)
        #expect(controller.mode == .session)
        #expect(makeController(defaults).mode == .session)
        controller.select(.off)
        #expect(makeController(defaults).mode == .off)
    }

    @Test("ambient mode starts the card schedule, and leaving it stops it")
    func ambientRunsTheSchedule() async {
        let ambient = harness.ambient()
        let modes = harness.modes(ambient: ambient)
        modes.select(.ambient)
        #expect(modes.mode == .ambient)
        while ambient.nextCardAt == nil { await Task.yield() }
        modes.select(.session)
        #expect(ambient.nextCardAt == nil)
    }

    @Test("a saved mode that is unknown falls back to off")
    func badSavedValue() {
        let defaults = Harness.freshDefaults()
        defaults.set("nonsense", forKey: "appMode")
        #expect(makeController(defaults).mode == .off)
    }
}
