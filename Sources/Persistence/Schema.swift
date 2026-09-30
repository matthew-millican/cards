import Foundation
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
    /// Creates the app's model container. Pass `inMemory: true` for tests and previews.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(
            for: schema, migrationPlan: CardsMigrationPlan.self, configurations: [configuration])
    }
}
