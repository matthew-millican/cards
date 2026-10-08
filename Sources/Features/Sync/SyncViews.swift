import Domain
import SwiftUI

/// The sidebar's line when iCloud sync needs attention, leading to Settings.
struct SyncNotice: View {
    let text: String
    let onShow: () -> Void

    var body: some View {
        Button(action: onShow) {
            Label(text, systemImage: "exclamationmark.icloud")
                .scaledFont(.callout)
                .foregroundStyle(.warning)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaledPadding(12)
        .background(.pageBackground)
        .overlay(alignment: .top) { Rectangle().fill(.divider).frame(height: 1) }
        .help("Open Settings to see what is happening with iCloud")
    }
}

/// Settings' iCloud section: sync on or off, what it is doing, and the choice after a different account signed in.
struct ICloudSection: View {
    @Bindable var sync: SyncMonitor

    var body: some View {
        ScaledSection {
            Toggle("Sync with iCloud", isOn: $sync.isOn)
            Text(sync.status).foregroundStyle(.secondaryText)
            if let problem = sync.problem {
                Label(problem.message, systemImage: "exclamationmark.icloud").foregroundStyle(.warning)
            }
            if let arrived = sync.lastChangeArrived {
                LabeledContent("Last change from another device") {
                    Text(arrived.formatted(date: .abbreviated, time: .shortened))
                }
            }
            if sync.state == .differentAccount, !sync.changesNextLaunch { accountChoice }
            if sync.changesNextLaunch { nextLaunch }
        } header: {
            Text("iCloud")
        } footer: {
            Text(
                """
                Decks, cards and review history sync between your devices signed in to the same Apple account. \
                Settings, your API key and AI spending stay on each device. Each time Cadence opens it keeps a copy \
                of the library on this device first, and the latest \(LibraryCopies.keepCount) are kept.
                """)
        }
    }

    private var accountChoice: some View {
        ScaledVStack(alignment: .leading, spacing: 8) {
            Text(
                """
                Keep this library on this device without syncing, or switch this device to the library of the \
                account signed in now. Switching replaces what this device shows: this library stays in the other \
                account's iCloud, and a copy is kept on this device.
                """)
            FittingStack {
                Button("Keep on This Device Only") { sync.keepOnThisDevice() }
                Button("Switch to This Account's Library") { sync.switchToThisAccount() }
            }
        }
    }

    private var nextLaunch: some View {
        FittingStack {
            Label("Takes effect when Cadence next opens.", systemImage: "arrow.clockwise")
            #if os(macOS)
                Button("Quit Cadence") { NSApplication.shared.terminate(nil) }
            #endif
        }
    }
}
