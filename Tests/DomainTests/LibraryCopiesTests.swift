import Domain
import Foundation
import Testing

@Suite("Copies before opening")
struct LibraryCopiesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "cards-copies-\(UUID().uuidString)")
    private var copies: LibraryCopies {
        LibraryCopies(library: folder.appending(path: "default.store"), directory: folder.appending(path: "Copies"))
    }

    @Test("the library and its companion files are copied, and only the newest three copies are kept")
    func copiesAndKeepsThree() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["default.store", "default.store-wal", "default.store-shm"] {
            try Data(name.utf8).write(to: folder.appending(path: name))
        }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for launch in 0..<5 { try copies.copyBeforeOpening(now: start.addingTimeInterval(Double(launch) * 60)) }

        let kept = try copies.copies()
        #expect(kept.map(\.lastPathComponent) == ["2027-01-15 08.04.00", "2027-01-15 08.03.00", "2027-01-15 08.02.00"])
        let newest = try FileManager.default.contentsOfDirectory(atPath: kept[0].path).sorted()
        #expect(newest == ["default.store", "default.store-shm", "default.store-wal"])
        #expect(try Data(contentsOf: kept[0].appending(path: "default.store")) == Data("default.store".utf8))
    }

    @Test("with no library yet, nothing is copied")
    func noLibrary() throws {
        try copies.copyBeforeOpening(now: Date())
        #expect(!FileManager.default.fileExists(atPath: copies.directory.path))
    }
}
