import SwiftUI

/// Counts and settings for a bug report. It shows no card content, answers or keys.
struct DiagnosticsView: View {
    @State private var model: DiagnosticsViewModel
    @Environment(\.dismiss) private var dismiss

    init(environment: AppEnvironment) {
        _model = State(initialValue: DiagnosticsViewModel(environment: environment))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let report = model.report {
                    ScrollView {
                        Text(report.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .scaledPadding(16)
                    }
                } else {
                    ProgressView("Counting…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .scaledFont(.body)
            .themedToolbar()
            .navigationTitle("Diagnostics")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    ToolbarButton("Copy") { copy() }.disabled(model.report == nil)
                }
                ToolbarItem(placement: .confirmationAction) { ToolbarButton("Done") { dismiss() } }
            }
            .task { await model.load() }
            .errorAlert($model.errorMessage)
        }
        #if os(macOS)
            .scaledFrame(minWidth: 480, minHeight: 360)
        #endif
    }

    private func copy() {
        guard let text = model.report?.text else { return }
        #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #else
            UIPasteboard.general.string = text
        #endif
    }
}
