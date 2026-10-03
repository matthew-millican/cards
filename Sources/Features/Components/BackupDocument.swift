import SwiftUI
import UniformTypeIdentifiers

/// The backup file as the system file dialogs see it.
struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]

    let data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
