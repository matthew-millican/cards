import Domain
import Foundation
import Observation

@MainActor
@Observable
final class BackupViewModel: ViewModel {
    var document = BackupDocument()
    var isExporting = false
    var isImporting = false
    /// A summary of the last import, shown until dismissed.
    var notice: String?
    var errorMessage: String?

    let changes: ChangeTracker
    private let service: BackupService

    init(environment: AppEnvironment, changes: ChangeTracker) {
        service = BackupService(
            decks: environment.decks, cards: environment.cards, reviews: environment.reviews, clock: environment.clock)
        self.changes = changes
    }

    func export(includingHistory: Bool) async {
        await attempt {
            document = BackupDocument(data: try await service.export(includingHistory: includingHistory))
            isExporting = true
        }
    }

    /// Shows an error if the backup file could not be saved. Cancelling the dialog is not a failure.
    func exported(_ result: Result<URL, any Error>) {
        guard case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled else { return }
        errorMessage = "The backup file could not be saved."
    }

    func restore(from picked: Result<URL, any Error>) async {
        // The file picker reports "Cancel" as a failure, so there is nothing to do for any failure.
        guard case .success(let url) = picked else { return }
        await mutate {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            notice = try await service.restore(from: Data(contentsOf: url)).summary
        }
    }
}

extension RestoreResult {
    var summary: String {
        var sentences = [imported.isEmpty ? "No new decks were added." : "Added \(Self.decks(imported.count))."]
        switch skipped.count {
        case 0: break
        case 1: sentences.append("1 deck was already in your library and was left as it is.")
        case let count: sentences.append("\(count) decks were already in your library and were left as they are.")
        }
        return sentences.joined(separator: " ")
    }

    private static func decks(_ count: Int) -> String { count == 1 ? "1 deck" : "\(count) decks" }
}
