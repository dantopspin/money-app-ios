import Foundation
import UIKit

/// Local-first private storage for transaction receipt/image attachments.
/// Keeps image payloads out of `money.json`, enforces size limits, and cleans up on delete.
enum AttachmentStore {
    static let maxRawBytes = 10 * 1024 * 1024 // 10 MB input cap
    static let maxStoredBytes = 2 * 1024 * 1024 // 2 MB compressed JPEG cap
    static let maxDimension: CGFloat = 1600

    static var directory: URL {
        URL.documentsDirectory.appending(path: "Attachments", directoryHint: .isDirectory)
    }

    enum AttachmentError: LocalizedError {
        case tooLarge
        case invalidImage

        var errorDescription: String? {
            switch self {
            case .tooLarge: String(localized: "Attachment is too large (maximum 10 MB).")
            case .invalidImage: String(localized: "Could not read image attachment.")
            }
        }
    }

    static func saveImageData(_ data: Data, id: UUID = UUID(), in folder: URL = directory) throws -> String {
        guard data.count <= maxRawBytes else { throw AttachmentError.tooLarge }
        let compressed = try compressJPEG(from: data)
        guard compressed.count <= maxStoredBytes else { throw AttachmentError.tooLarge }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let filename = "\(id.uuidString).jpg"
        let url = folder.appending(path: filename)
        try compressed.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return filename
    }

    static func saveRawSyncedData(_ data: Data, filename: String, in folder: URL = directory) throws {
        guard data.count <= maxStoredBytes, !filename.contains("/"), !filename.contains("..") else {
            throw AttachmentError.tooLarge
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: filename)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func loadData(filename: String, in folder: URL = directory) -> Data? {
        guard !filename.contains("/"), !filename.contains("..") else { return nil }
        return try? Data(contentsOf: folder.appending(path: filename))
    }

    static func delete(filename: String, in folder: URL = directory) {
        guard !filename.contains("/"), !filename.contains("..") else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: filename))
    }

    static func deleteAll(in folder: URL = directory) {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Removes orphaned attachment files that are no longer referenced by any payment.
    static func pruneOrphans(keeping referenced: Set<String>, in folder: URL = directory) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for url in files where !referenced.contains(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func compressJPEG(from data: Data) throws -> Data {
        guard let image = UIImage(data: data) else { throw AttachmentError.invalidImage }
        let size = image.size
        let longest = max(size.width, size.height)
        let target: UIImage
        if longest > maxDimension, longest > 0 {
            let scale = maxDimension / longest
            let newSize = CGSize(width: size.width * scale, height: size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: newSize)
            target = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        } else {
            target = image
        }
        for quality in [CGFloat(0.75), 0.55, 0.35] {
            if let jpeg = target.jpegData(compressionQuality: quality), jpeg.count <= maxStoredBytes {
                return jpeg
            }
        }
        throw AttachmentError.tooLarge
    }
}
