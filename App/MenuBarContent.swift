#if os(macOS)
    import Domain
    import Features
    import SwiftUI

    /// The menu bar menu: switch mode, see when the next card comes, and pause.
    struct MenuBarContent: View {
        let modes: ModeController
        let ambient: AmbientViewModel
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Picker("Mode", selection: Binding(get: { modes.mode }, set: { select($0) })) {
                ForEach(ModeController.available, id: \.self) { Text($0.rawValue.capitalized) }
            }
            .pickerStyle(.inline)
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

        private func select(_ mode: AppMode) {
            modes.select(mode)
            if mode == .session { show() }
        }

        private func show() {
            openWindow(id: CardsApp.mainWindowID)
            NSApplication.shared.activate()
        }
    }
#endif
