import Domain
public import Foundation
import PDFKit
public import SwiftUI

/// A PDF chosen for making cards: its pages, whether they hold text, and the parts of it to send.
@MainActor
public final class PDFImport {
    /// The most pages sent in one request. Well inside the API's limit of 100, and small enough to keep a retry
    /// cheap; large enough that most lectures take only a few requests.
    nonisolated static let pagesPerChunk = 20

    /// The largest a chunk's PDF may be. A request may be at most 32 MB, the PDF grows by a third when it is encoded
    /// for sending, and 1 MB is left for the rest of the request.
    nonisolated static let largestChunk = (32_000_000 - 1_000_000) / 4 * 3

    /// The file's name without its extension, which is what the user knows it by.
    public let title: String
    public let pageCount: Int
    /// False for a scan: its pages are only pictures, which cost more to read and may be read less reliably.
    public let hasText: Bool
    private let document: PDFDocument
    private let largestChunk: Int

    /// Opens the PDF at `url`, which may be outside the app's sandbox (one the user picked). Throws
    /// `AppError.validation` with a plain reason if it cannot be used.
    public convenience init(url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            throw AppError.validation("The file could not be read.")
        }
        try self.init(data: data, title: url.deletingPathExtension().lastPathComponent)
    }

    /// `largestChunk` is only changed by tests, so that they need no huge PDFs.
    init(data: Data, title: String, largestChunk: Int = PDFImport.largestChunk) throws {
        guard let document = PDFDocument(data: data) else {
            throw AppError.validation("This file is not a PDF that can be opened.")
        }
        guard !document.isEncrypted || !document.isLocked else {
            throw AppError.validation("This PDF is protected by a password. Remove the password, then try again.")
        }
        guard document.pageCount > 0 else { throw AppError.validation("This PDF has no pages.") }
        self.document = document
        self.title = title
        self.largestChunk = largestChunk
        pageCount = document.pageCount
        hasText = (0..<document.pageCount).contains { index in
            !(document.page(at: index)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Every page, counted from 1 as a PDF viewer shows them.
    public var allPages: ClosedRange<Int> { 1...pageCount }

    /// A small picture of a page, counted from 1.
    public func thumbnail(ofPage page: Int, size: CGSize) -> Image? {
        guard let pdfPage = document.page(at: page - 1) else { return nil }
        #if os(macOS)
            return Image(nsImage: pdfPage.thumbnail(of: size, for: .cropBox))
        #else
            return Image(uiImage: pdfPage.thumbnail(of: size, for: .cropBox))
        #endif
    }

    /// `pages` split into consecutive runs, each sent as one request: at most `pagesPerChunk` pages, halved until
    /// the run's PDF is no larger than `largestChunk`. Throws `AppError.validation` naming a page too large to send
    /// even by itself.
    func chunks(of pages: ClosedRange<Int>) throws -> [ClosedRange<Int>] {
        let runs = stride(from: pages.lowerBound, through: pages.upperBound, by: Self.pagesPerChunk).map { first in
            first...min(first + Self.pagesPerChunk - 1, pages.upperBound)
        }
        return try runs.flatMap(fitted)
    }

    /// `pages` as they are if small enough to send, or else split in half, and each half again, until they are.
    private func fitted(_ pages: ClosedRange<Int>) throws -> [ClosedRange<Int>] {
        let size = data(for: pages).count
        guard size > largestChunk else { return [pages] }
        guard pages.count > 1 else {
            let shown = Int64(size).formatted(.byteCount(style: .file))
            throw AppError.validation(
                "Page \(pages.lowerBound) is too large to send (\(shown)). Choose pages without it.")
        }
        let middle = pages.lowerBound + pages.count / 2
        return try fitted(pages.lowerBound...(middle - 1)) + fitted(middle...pages.upperBound)
    }

    /// A PDF holding only `pages`, counted from 1.
    func data(for pages: ClosedRange<Int>) -> Data {
        let part = PDFDocument()
        for page in pages {
            guard let copy = document.page(at: page - 1)?.copy() as? PDFPage else { continue }
            part.insert(copy, at: part.pageCount)
        }
        return part.dataRepresentation() ?? Data()
    }
}
