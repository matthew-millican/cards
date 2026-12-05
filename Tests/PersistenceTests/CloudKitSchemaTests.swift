import Foundation
import SwiftData
import Testing

@testable import Persistence

/// iCloud refuses a record with a field its schema lacks, and its production schema changes only when the
/// development schema is deployed. `docs/cloudkit-schema.ckdb` is the schema iCloud must have; this keeps it in step
/// with the database, so a change to the records is not released without the schema to sync them.
@Suite("iCloud schema")
struct CloudKitSchemaTests {
    @Test("every record and every value in the database has its place in the iCloud schema")
    func schemaCoversEveryField() throws {
        let file = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/cloudkit-schema.ckdb")
        let schema = try String(contentsOf: file, encoding: .utf8)

        for entity in Schema(versionedSchema: SchemaV8.self).entities {
            let start = try #require(
                schema.range(of: "RECORD TYPE CD_\(entity.name) ("), "CD_\(entity.name) is missing")
            let recordType = schema[start.upperBound...].prefix { $0 != ";" }
            for attribute in entity.attributes {
                #expect(
                    recordType.contains("CD_\(attribute.name) "), "CD_\(entity.name) has no CD_\(attribute.name)")
            }
        }
    }
}
