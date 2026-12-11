import CryptoKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Self-contained, checksummed local backup archive bundling `MoneySnapshot`
/// and all referenced receipt attachments.
struct LocalBackupArchive: Codable, Sendable {
    static let currentFormatVersion = 1
    static let maxArchiveBytes = 100 * 1024 * 1024 // 100 MB cap

    struct AttachmentEntry: Codable, Sendable, Equatable {
        let filename: String
        let sha256: String
        let data: Data
    }

    let formatVersion: Int
    let schemaVersion: Int
    let createdAt: Date
    let appVersion: String
    let snapshotJSON: Data
    let attachments: [AttachmentEntry]
    let sha256: String
}

/// Validated metadata shown to the user before replacing their local ledger.
struct LocalBackupPreview: Sendable {
    let createdAt: Date
    let appVersion: String
    let currencyCode: String
    let cardCount: Int
    let paymentCount: Int
    let billCount: Int
    let goalCount: Int
    let attachmentCount: Int
    let snapshot: MoneySnapshot
    let attachments: [LocalBackupArchive.AttachmentEntry]
}

enum LocalBackupError: LocalizedError, Equatable {
    case unreadableFile
    case fileTooLarge
    case unsupportedBackupFormat(Int)
    case unsupportedLedgerSchema(Int)
    case corruptedIntegrity
    case invalidAttachment(String)
    case invalidSnapshot
    case writeBlocked
    case activeSharedPlan

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            AppLanguage.localized("This file is not a valid Koppi backup.")
        case .fileTooLarge:
            AppLanguage.localized("This backup file is too large to import safely.")
        case .unsupportedBackupFormat(let version):
            AppLanguage.localized("This backup was created by a newer version of Koppi (format \(version)). Update Koppi to restore it.")
        case .unsupportedLedgerSchema(let version):
            AppLanguage.localized("This backup was created by a newer version of Koppi (schema \(version)). Update Koppi to restore it.")
        case .corruptedIntegrity:
            AppLanguage.localized("This backup failed integrity verification and cannot be restored.")
        case .invalidAttachment:
            AppLanguage.localized("An attachment inside this backup is damaged or invalid.")
        case .invalidSnapshot:
            AppLanguage.localized("This backup does not contain a valid Koppi ledger.")
        case .writeBlocked:
            AppLanguage.localized("Local storage is currently unavailable.")
        case .activeSharedPlan:
            AppLanguage.localized("Leave your shared plan before restoring a local backup.")
        }
    }
}

enum LocalBackupService {
    /// Creates a deterministic, SHA-256-verified backup archive including all referenced attachments.
    static func createArchive(
        from snapshot: MoneySnapshot,
        attachmentFolder: URL = AttachmentStore.directory,
        now: Date = .now,
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let snapshotJSON = try encoder.encode(snapshot)

        let referencedNames = Set(snapshot.payments.compactMap(\.attachmentFilename)).sorted()
        var attachments: [LocalBackupArchive.AttachmentEntry] = []
        var payloadBytes = snapshotJSON.count
        guard payloadBytes <= LocalBackupArchive.maxArchiveBytes else { throw LocalBackupError.fileTooLarge }
        for name in referencedNames {
            guard isSafeFilename(name),
                  let data = AttachmentStore.loadData(filename: name, in: attachmentFolder),
                  data.count <= AttachmentStore.maxStoredBytes else { throw LocalBackupError.invalidAttachment(name) }
            payloadBytes += data.count
            guard payloadBytes <= LocalBackupArchive.maxArchiveBytes else { throw LocalBackupError.fileTooLarge }
            attachments.append(
                LocalBackupArchive.AttachmentEntry(
                    filename: name,
                    sha256: digestHex(data),
                    data: data
                )
            )
        }

        let digest = computeArchiveDigest(
            formatVersion: LocalBackupArchive.currentFormatVersion,
            schemaVersion: snapshot.version,
            snapshotJSON: snapshotJSON,
            attachments: attachments
        )
        let archive = LocalBackupArchive(
            formatVersion: LocalBackupArchive.currentFormatVersion,
            schemaVersion: snapshot.version,
            createdAt: now,
            appVersion: appVersion,
            snapshotJSON: snapshotJSON,
            attachments: attachments,
            sha256: digest
        )
        let encoded = try encoder.encode(archive)
        guard encoded.count <= LocalBackupArchive.maxArchiveBytes else { throw LocalBackupError.fileTooLarge }
        return encoded
    }

    /// Bound allocation even if an imported file changes size after inspection.
    static func readArchive(at url: URL, maximumBytes: Int = LocalBackupArchive.maxArchiveBytes) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: min(1_048_576, maximumBytes - data.count + 1)), !chunk.isEmpty {
            guard chunk.count <= maximumBytes - data.count else { throw LocalBackupError.fileTooLarge }
            data.append(chunk)
        }
        return data
    }

    /// Validates format version, SHA-256 checksum, attachment integrity, and ledger schema
    /// without mutating any local state.
    static func inspect(_ data: Data) throws -> LocalBackupPreview {
        guard data.count <= LocalBackupArchive.maxArchiveBytes else {
            throw LocalBackupError.fileTooLarge
        }

        // Probe formatVersion first so future formats produce a clear version error
        // even if new required fields were added.
        struct FormatProbe: Decodable {
            let formatVersion: Int?
            let schemaVersion: Int?
        }
        guard let probe = try? JSONDecoder().decode(FormatProbe.self, from: data),
              let formatVersion = probe.formatVersion else {
            throw LocalBackupError.unreadableFile
        }
        if formatVersion > LocalBackupArchive.currentFormatVersion || formatVersion < 1 {
            throw LocalBackupError.unsupportedBackupFormat(formatVersion)
        }
        if let schemaVersion = probe.schemaVersion, schemaVersion > MoneySnapshot.currentVersion {
            throw LocalBackupError.unsupportedLedgerSchema(schemaVersion)
        }

        guard let archive = try? JSONDecoder().decode(LocalBackupArchive.self, from: data) else {
            throw LocalBackupError.unreadableFile
        }
        if archive.schemaVersion > MoneySnapshot.currentVersion {
            throw LocalBackupError.unsupportedLedgerSchema(archive.schemaVersion)
        }

        // Verify top-level archive integrity.
        let expectedDigest = computeArchiveDigest(
            formatVersion: archive.formatVersion,
            schemaVersion: archive.schemaVersion,
            snapshotJSON: archive.snapshotJSON,
            attachments: archive.attachments
        )
        guard expectedDigest == archive.sha256 else {
            throw LocalBackupError.corruptedIntegrity
        }

        // Verify every bundled attachment's filename safety, size cap, and individual checksum.
        var seenFiles = Set<String>()
        for entry in archive.attachments {
            guard isSafeFilename(entry.filename),
                  seenFiles.insert(entry.filename).inserted,
                  entry.data.count <= AttachmentStore.maxStoredBytes,
                  digestHex(entry.data) == entry.sha256 else {
                throw LocalBackupError.invalidAttachment(entry.filename)
            }
        }

        // Decode and validate the financial snapshot.
        let snapshot: MoneySnapshot
        do {
            snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: archive.snapshotJSON)
        } catch let error as MoneySnapshot.TooNew {
            throw LocalBackupError.unsupportedLedgerSchema(error.version)
        } catch {
            throw LocalBackupError.invalidSnapshot
        }

        guard !snapshot.plan.currencyCode.isEmpty,
              snapshot.cards.allSatisfy({ !$0.currencyCode.isEmpty }) else {
            throw LocalBackupError.invalidSnapshot
        }

        return LocalBackupPreview(
            createdAt: archive.createdAt,
            appVersion: archive.appVersion,
            currencyCode: snapshot.plan.currencyCode,
            cardCount: snapshot.cards.count,
            paymentCount: snapshot.payments.count,
            billCount: snapshot.bills.count,
            goalCount: snapshot.savingsGoals.count,
            attachmentCount: archive.attachments.count,
            snapshot: snapshot,
            attachments: archive.attachments
        )
    }

    static func cleanupTemporaryBackups() {
        let dir = FileManager.default.temporaryDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for url in files where url.lastPathComponent.hasPrefix("Koppi-Backup-") && url.pathExtension == "json" {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func isSafeFilename(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.contains("..")
    }

    private static func digestHex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func computeArchiveDigest(
        formatVersion: Int,
        schemaVersion: Int,
        snapshotJSON: Data,
        attachments: [LocalBackupArchive.AttachmentEntry]
    ) -> String {
        var hasher = SHA256()
        hasher.update(data: Data("koppi-backup-v\(formatVersion)-schema-\(schemaVersion):".utf8))
        hasher.update(data: snapshotJSON)
        for entry in attachments.sorted(by: { $0.filename < $1.filename }) {
            hasher.update(data: Data("|\(entry.filename):\(entry.sha256)".utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Shareable backup file written with complete file protection in the temporary directory.
struct LocalBackupFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let stamp = ISO8601DateFormatter().string(from: .now).replacingOccurrences(of: ":", with: "-")
            let url = FileManager.default.temporaryDirectory.appending(path: "Koppi-Backup-\(stamp).json")
            try file.data.write(to: url, options: [.atomic, .completeFileProtection])
            return SentTransferredFile(url)
        }
    }
}
