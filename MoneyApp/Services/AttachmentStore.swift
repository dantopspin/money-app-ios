import Foundation
import ImageIO
import UIKit

/// Local-first private storage for transaction receipt/image attachments.
/// Keeps image payloads out of `money.json`, downsamples safely via ImageIO thumbnailing
/// (never decoding full raw bitmaps into UIKit memory), stages writes atomically with
/// temp cleanup, enforces size limits, and cleans up on delete.
enum AttachmentStore {
    static let maxRawBytes = 10 * 1024 * 1024 // 10 MB input cap
    static let maxStoredBytes = 2 * 1024 * 1024 // 2 MB compressed JPEG cap
    static let maxDimension: Int = 1600

    static var directory: URL {
        URL.documentsDirectory.appending(path: "Attachments", directoryHint: .isDirectory)
    }

    enum AttachmentError: LocalizedError {
        case tooLarge
        case invalidImage

        var errorDescription: String? {
            switch self {
            case .tooLarge: AppLanguage.localized("Attachment is too large (maximum 10 MB).")
            case .invalidImage: AppLanguage.localized("Could not read image attachment.")
            }
        }
    }

    static func saveImageData(_ data: Data, id: UUID = UUID(), in folder: URL = directory) throws -> String {
        guard data.count <= maxRawBytes else { throw AttachmentError.tooLarge }
        let compressed = try downsampleToJPEG(from: data)
        guard compressed.count <= maxStoredBytes else { throw AttachmentError.tooLarge }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let filename = "\(id.uuidString).jpg"
        let tempURL = folder.appending(path: ".\(id.uuidString)-\(UUID().uuidString).tmp")
        let targetURL = folder.appending(path: filename)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try compressed.write(to: tempURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if FileManager.default.fileExists(atPath: targetURL.path(percentEncoded: false)) {
            _ = try FileManager.default.replaceItemAt(targetURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: targetURL)
        }
        return filename
    }

    static func saveRawSyncedData(_ data: Data, filename: String, in folder: URL = directory) throws {
        guard data.count <= maxStoredBytes, !filename.contains("/"), !filename.contains("..") else {
            throw AttachmentError.tooLarge
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tempURL = folder.appending(path: ".sync-\(UUID().uuidString).tmp")
        let targetURL = folder.appending(path: filename)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try data.write(to: tempURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if FileManager.default.fileExists(atPath: targetURL.path(percentEncoded: false)) {
            _ = try FileManager.default.replaceItemAt(targetURL, withItemAt: tempURL)
        } else {
            try FileManager.default.moveItem(at: tempURL, to: targetURL)
        }
    }

    /// Downsamples, compresses, and writes image data off `@MainActor`.
    nonisolated static func saveImageDataAsync(_ data: Data, id: UUID = UUID(), in folder: URL = directory) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try saveImageData(data, id: id, in: folder)
        }.value
    }

    /// Loads and prepares a display-ready `UIImage` off `@MainActor`.
    nonisolated static func loadImageAsync(filename: String, in folder: URL = directory) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let data = loadData(filename: filename, in: folder),
                  let image = UIImage(data: data) else { return nil }
            return image.preparingForDisplay() ?? image
        }.value
    }

    static func loadData(filename: String, in folder: URL = directory) -> Data? {
        guard !filename.contains("/"), !filename.contains("..") else { return nil }
        return try? Data(contentsOf: folder.appending(path: filename))
    }

    static func delete(filename: String, in folder: URL = directory) {
        guard !filename.contains("/"), !filename.contains("..") else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: filename))
    }

    static func deleteAll(in folder: URL = directory) throws {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    /// Removes orphaned attachment files that are no longer referenced by any payment.
    static func pruneOrphans(keeping referenced: Set<String>, in folder: URL = directory) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for url in files where !referenced.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Downsamples directly from compressed bytes using ImageIO thumbnailing without
    /// allocating a full-resolution UIImage bitmap in memory.
    private static func downsampleToJPEG(from data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw AttachmentError.invalidImage
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw AttachmentError.invalidImage
        }
        let image = UIImage(cgImage: thumbnail)
        for quality in [CGFloat(0.75), 0.55, 0.35] {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= maxStoredBytes {
                return jpeg
            }
        }
        throw AttachmentError.tooLarge
    }
}
