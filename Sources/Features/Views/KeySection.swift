import SwiftUI

/// The Anthropic API key: whether it works, and where to paste a new one.
struct KeySection: View {
    @Bindable var model: SettingsViewModel

    @ViewBuilder
    private var statusLabel: some View {
        switch model.keyStatus {
        case .noKey:
            Label("No key saved", systemImage: "key").foregroundStyle(.secondaryText)
        case .checking:
            Label("Checking the key…", systemImage: "key").foregroundStyle(.secondaryText)
        case .works:
            Label("Key works", systemImage: "checkmark.seal.fill").foregroundStyle(.success)
        case .rejected:
            Label(
                "This key is no longer accepted. Paste a new one, or check it in the Anthropic Console.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.warning)
        case .couldNotCheck:
            Label(
                "Could not check the key just now (offline, or Anthropic is busy).", systemImage: "key"
            )
            .foregroundStyle(.secondaryText)
        }
    }

    var body: some View {
        ScaledSection {
            statusLabel
            SecureField("API key", text: $model.keyDraft, prompt: Text("Paste your Anthropic API key"))
                .labelsHidden()
                .themedField()
                .accessibilityIdentifier("apiKeyField")
            FittingStack {
                Button("Check and Save") { Task { await model.saveKey() } }
                    .disabled(model.keyDraft.isBlank)
                    .accessibilityIdentifier("saveKeyButton")
                if model.hasKey {
                    Button("Remove Key", role: .destructive) { Task { await model.removeKey() } }
                }
            }
            if let notice = model.notice { Text(notice).foregroundStyle(.secondaryText) }
        } header: {
            Text("Anthropic API key")
        } footer: {
            Text(
                """
                Written answers are graded by Anthropic's AI. The key stays in this device's Keychain and is sent \
                only to Anthropic. Create a key just for this app at console.anthropic.com, and set a spend limit \
                there as a safety net.
                """)
        }
        // Once each time the AI settings are opened.
        .task { await model.checkSavedKey() }
    }
}
