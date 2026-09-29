import Domain
import SwiftUI

/// Placeholder shell. Deck management arrives in Stage 1.
struct RootView: View {
    @State private var mode: AppMode = .off

    var body: some View {
        NavigationSplitView {
            List {
                Label("Decks", systemImage: "rectangle.stack")
            }
            .navigationTitle("MasterOfCards")
        } detail: {
            VStack(spacing: 16) {
                Text("No decks yet")
                    .font(.title2)
                Picker("Mode", selection: $mode) {
                    Text("Off").tag(AppMode.off)
                    Text("Session").tag(AppMode.session)
                    Text("Ambient").tag(AppMode.ambient)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                .accessibilityIdentifier("modePicker")
            }
            .padding()
        }
    }
}

#Preview {
    RootView()
}
