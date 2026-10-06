#if os(macOS)
    import SwiftUI

    /// The foot of the sidebar: ambient mode's switch, and what it is doing.
    struct AmbientBar: View {
        /// How often the "next card in…" wording is brought up to date.
        private static let refreshInterval: TimeInterval = 30

        let modes: ModeController
        let ambient: AmbientViewModel

        var body: some View {
            ScaledHStack(spacing: 12) {
                ScaledVStack(alignment: .leading, spacing: 2) {
                    Text("Ambient mode").scaledFont(.headline)
                    TimelineView(.periodic(from: .now, by: Self.refreshInterval)) { _ in
                        Text(status).scaledFont(.caption).foregroundStyle(.secondaryText)
                    }
                }
                Spacer(minLength: 0)
                Toggle("Ambient mode", isOn: Binding(get: { modes.isAmbientOn }, set: { modes.setAmbient($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityIdentifier("ambientSwitch")
            }
            .scaledPadding(12)
            .background(.pageBackground)
            .overlay(alignment: .top) { Rectangle().fill(.divider).frame(height: 1) }
            .help("Ambient mode shows a quick question now and then while you work.")
        }

        private var status: String {
            if !modes.isAmbientOn { return "A quick card now and then while you work" }
            if modes.mode == .session { return "Resumes after this session" }
            if ambient.isPaused { return "Paused" }
            guard let next = ambient.nextCardAt else { return "On" }
            return "Next card \(next.formatted(.relative(presentation: .named)))"
        }
    }
#endif
