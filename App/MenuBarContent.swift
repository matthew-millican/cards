#if os(macOS)
    import Domain
    import Features
    import SwiftUI

    /// The menu bar menu: turn ambient mode on or off, see when the next card comes, and pause.
    struct MenuBarContent: View {
        let modes: ModeController
        let ambient: AmbientViewModel
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Toggle("Ambient Mode", isOn: Binding(get: { modes.isAmbientOn }, set: { modes.setAmbient($0) }))
            if modes.mode == .ambient, let next = ambient.nextCardAt {
                Text(ambient.isPaused ? "Paused" : "Next card \(next, format: .relative(presentation: .named))")
            }
            if modes.mode == .ambient {
                if ambient.isPaused {
                    Button("Resume") { ambient.resume() }
                } else {
                    Button("Pause for 1 Hour") { ambient.pause(hours: 1) }
                }
            }
            Divider()
            Button("Open Cards") { show() }
            Button("Quit Cards") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }

        private func show() {
            openWindow(id: CardsApp.mainWindowID)
            NSApplication.shared.activate()
        }
    }
#endif
