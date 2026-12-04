import Domain
import Foundation
import PDFKit

/// Reads a revision guide the user chose: a PDF, or a plain-text or Markdown file.
enum CurriculumGuideFile {
    /// The API's limits for a PDF in one request.
    static let maxPDFBytes = 30_000_000
    static let maxPDFPages = 600
    /// About as much text as a long guide holds.
    static let maxTextCharacters = 400_000

    /// The guide in the file at `url`, which may be outside the app's sandbox, as Files gives it. Throws
    /// `AppError.validation` with the reason when it cannot be used.
    static func read(_ url: URL) throws -> CurriculumGuide {
        let isShared = url.startAccessingSecurityScopedResource()
        defer { if isShared { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw AppError.validation("The file could not be opened.")
        }
        return url.pathExtension.lowercased() == "pdf" ? try pdf(data) : try text(data)
    }

    static func pdf(_ data: Data) throws -> CurriculumGuide {
        guard let document = PDFDocument(data: data) else {
            throw AppError.validation("This file is not a PDF that can be opened.")
        }
        if document.isLocked {
            throw AppError.validation("This PDF is protected by a password. Remove the password, then try again.")
        }
        if data.count > maxPDFBytes || document.pageCount > maxPDFPages {
            throw AppError.validation(
                "This PDF is too large to check at once (at most \(maxPDFPages) pages and 30 MB). Use a shorter guide.")
        }
        return .pdf(data)
    }

    static func text(_ data: Data) throws -> CurriculumGuide {
        guard let text = String(data: data, encoding: .utf8), !text.isBlank else {
            throw AppError.validation(
                "This file is not a PDF or a text file. Export a Word or PowerPoint file as a PDF, then choose that.")
        }
        guard text.count <= maxTextCharacters else {
            throw AppError.validation("This guide is too long to check at once. Use a shorter guide.")
        }
        return .text(text)
    }
}
