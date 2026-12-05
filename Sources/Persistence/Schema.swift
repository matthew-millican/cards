public import Foundation
public import SwiftData

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [SchemaV4.DeckRecord.self, SchemaV4.CardRecord.self] }
}

/// Adds the review log and per-card scheduling state. The v1 models are unchanged.
enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    static var models: [any PersistentModel.Type] {
        SchemaV1.models + [SchemaV4.ReviewEventRecord.self, SchemaV4.MemoryStateRecord.self]
    }
}

/// Adds the written answers behind free-text reviews. Existing models are unchanged.
enum SchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    static var models: [any PersistentModel.Type] { SchemaV2.models + [SchemaV4.ReviewDetailRecord.self] }
}

// Version 4, which added card sources, is in SchemaV4.swift with the frozen records of versions 1 to 4.
// Version 5, the first that iCloud synced, is in SchemaV5.swift with its frozen records.

// Version 6, which gave every record a copy id, is in SchemaV6.swift with its frozen records.
// Version 7, which let a card be left out of ambient mode, is in SchemaV7.swift with its frozen records.

/// Adds curriculum checks and their guides. Existing records are unchanged. The records are in `Records.swift`.
enum SchemaV8: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(8, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [
            DeckRecord.self, CardRecord.self, ReviewEventRecord.self, MemoryStateRecord.self,
            ReviewDetailRecord.self, CardSourceRecord.self, CurriculumCheckRecord.self, CurriculumGuideRecord.self,
        ]
    }
}

/// Add each new `VersionedSchema` to `schemas` and describe its migration in `stages`.
/// Never edit a released schema in place: freeze its records first, as `SchemaV4` to `SchemaV7` do.
enum CardsMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self,
            SchemaV8.self,
        ]
    }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
            .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
            .lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self),
        ]
    }
}

public enum PersistenceController {
    /// Where the library is kept on this device.
    public static var libraryURL: URL { ModelConfiguration(schema: Schema(versionedSchema: SchemaV8.self)).url }

    /// Creates the app's model container. Pass `inMemory: true` for tests and previews, or `storeURL` to
    /// place the database at a specific file (tests); otherwise the library is at `libraryURL`. The library syncs
    /// with the iCloud container `iCloudContainer` when one is given, and never otherwise.
    public static func makeContainer(
        inMemory: Bool = false, storeURL: URL? = nil, iCloudContainer: String? = nil
    ) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV8.self)
        let iCloud = iCloudContainer.map { ModelConfiguration.CloudKitDatabase.private($0) } ?? .none
        // In-memory stores get a unique name so concurrently created containers (parallel tests,
        // previews) never share or contend for the same store.
        let configuration =
            inMemory
            ? ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration(schema: schema, url: storeURL ?? libraryURL, cloudKitDatabase: iCloud)
        return try ModelContainer(
            for: schema, migrationPlan: CardsMigrationPlan.self, configurations: [configuration])
    }
}
