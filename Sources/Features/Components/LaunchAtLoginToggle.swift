#if os(macOS)
    import ServiceManagement
    import SwiftUI

    /// Opens the app when the user logs in, so ambient mode keeps going without having to start it.
    struct LaunchAtLoginToggle: View {
        @State private var isEnabled = SMAppService.mainApp.status == .enabled

        var body: some View {
            Toggle(
                "Open Cadence when I log in",
                isOn: Binding(
                    get: { isEnabled },
                    set: { wanted in
                        if wanted {
                            try? SMAppService.mainApp.register()
                        } else {
                            try? SMAppService.mainApp.unregister()
                        }
                        isEnabled = SMAppService.mainApp.status == .enabled
                    }))
        }
    }
#endif
