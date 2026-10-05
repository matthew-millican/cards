import SwiftUI

/// Counts and settings for a bug report. It shows no card content, answers or keys.
struct DiagnosticsView: View {
    @State private var model: DiagnosticsViewModel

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
            .task { await model.load() }
            .errorAlert($model.errorMessage)
        }
        .sheetActions {
            Button("Copy") { copy() }.disabled(model.report == nil)
            SheetDoneButton()
        }
        #if os(macOS)
            .sheetSized(minWidth: 480)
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
