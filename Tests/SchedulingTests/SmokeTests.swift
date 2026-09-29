import Testing

@testable import Scheduling

@Suite("Scheduling")
struct SmokeTests {
    @Test("module links")
    func moduleLinks() {
        #expect(SchedulingModule.name == "Scheduling")
    }
}
