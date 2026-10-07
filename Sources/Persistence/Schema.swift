public import Foundation
public import SwiftData

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [DeckRecord.self, CardRecord.self] }
}

/// Adds the review log and per-card scheduling state. The v1 models are unchanged.
enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    static var models: [any PersistentModel.Type] {
        SchemaV1.models + [ReviewEventRecord.self, MemoryStateRecord.self]
    }
}

/// Adds the written answers behind free-text reviews. Existing models are unchanged.
enum SchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    static var models: [any PersistentModel.Type] { SchemaV2.models + [ReviewDetailRecord.self] }
}

/// Adds where cards made from a document came from. Existing models are unchanged.
enum SchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    static var models: [any PersistentModel.Type] { SchemaV3.models + [CardSourceRecord.self] }
}

/// Add each new `VersionedSchema` to `schemas` and describe its migration in `stages`.
/// Never edit a released schema in place.
enum CardsMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self] }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        ]
    }
}

public enum PersistenceController {
    /// Creates the app's model container. Pass `inMemory: true` for tests and previews, or `storeURL` to
    /// place the database at a specific file (tests); otherwise the default app location is used.
    public static func makeContainer(inMemory: Bool = false, storeURL: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV4.self)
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
