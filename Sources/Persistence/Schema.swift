public import Foundation
public import SwiftData

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [DeckRecord.self, CardRecord.self] }
}

/// Add each new `VersionedSchema` to `schemas` and describe its migration in `stages`.
/// Never edit a released schema in place.
enum CardsMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

public enum PersistenceController {
    /// Creates the app's model container. Pass `inMemory: true` for tests and previews, or `storeURL` to
    /// place the database at a specific file (tests); otherwise the default app location is used.
    public static func makeContainer(inMemory: Bool = false, storeURL: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        // In-memory stores get a unique name so concurrently created containers (parallel tests,
        // previews) never share or contend for the same store.
        let configuration =
            inMemory
            ? ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true)
            : storeURL.map { ModelConfiguration(schema: schema, url: $0) } ?? ModelConfiguration(schema: schema)
        return try ModelContainer(
            for: schema, migrationPlan: CardsMigrationPlan.self, configurations: [configuration])
    }
}
