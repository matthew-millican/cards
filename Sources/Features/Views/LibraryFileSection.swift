import Domain
import SwiftUI

/// Settings' section for the library as a file: exporting it, with its review history, and importing one, such as
/// an automatic backup or a library from another Apple account.
struct LibraryFileSection: View {
    @State private var model: BackupViewModel

    init(environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(initialValue: BackupViewModel(environment: environment, changes: changes))
    }

    // Each dialog is on its own button: on a section, the system hands it to every row, and none is shown.
    var body: some View {
        ScaledSection {
            Button("Export Library…") { Task { await model.export() } }
                .fileExporter(
                    isPresented: $model.isExporting, document: model.document, contentType: .json,
                    defaultFilename: "Cadence backup"
                ) { model.exported($0) }
                .errorAlert($model.errorMessage)
            Button("Import Library…") { model.isImporting = true }
                .fileImporter(isPresented: $model.isImporting, allowedContentTypes: [.json]) { picked in
                    Task { await model.restore(from: picked) }
                }
                .alert("Import complete", isPresented: $model.notice.isPresent()) {
                    Button("OK") {}
                } message: {
                    Text(model.notice ?? "")
                }
        } header: {
            Text("Library file")
        } footer: {
            Text(
                """
                Export saves every deck, card and review to a file. Import adds the decks from a file that are not \
                already in your library, such as an automatic backup or a library from another Apple account.
                """)
        }
    }
}
