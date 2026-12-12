import AppIntents
import Foundation
import WidgetKit

/// Queued quick-add request written by the interactive widget and validated/committed
/// through `MoneyStore` (never bypassing transaction validation).
///
/// Uses one atomic file per request inside `queueDirectory` coordinated via `NSFileCoordinator`,
/// so simultaneous taps or crashes never clobber or duplicate queued entries.
struct PendingWidgetQuickAdd: Codable, Equatable, Sendable, Identifiable {
    /// Stable idempotency ID — becomes the logged `Payment.id` so a crash between
    /// saving `money.json` and removing the queue file can never duplicate an expense.
    let id: UUID
    let presetID: UUID
    let title: String
    let amountMinorUnits: Int
    let currencyCode: String
    let categoryRaw: String
    let requestedAt: Date
    var ledgerID: UUID? = nil

    static var queueDirectory: URL {
        SharedContainer.url.appending(path: "QuickAddQueue", directoryHint: .isDirectory)
    }

    /// Legacy single-file path cleaned up during migration and full erasure.
    static var legacyQueueURL: URL {
        SharedContainer.url.appending(path: "pending-widget-quickadd.json")
    }

    static func loadQueue(in directory: URL = queueDirectory) -> [PendingWidgetQuickAdd] {
        var result: [PendingWidgetQuickAdd] = []
        let coordinator = NSFileCoordinator()
        var coordError: NSError?
        coordinator.coordinate(readingItemAt: directory, options: [], error: &coordError) { url in
            guard let files = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
                return
            }
            let decoder = JSONDecoder()
            for file in files where file.pathExtension == "json" {
                if let data = try? Data(contentsOf: file),
                   let item = try? decoder.decode(PendingWidgetQuickAdd.self, from: data) {
                    result.append(item)
                }
            }
        }
        return result.sorted { $0.requestedAt < $1.requestedAt || ($0.requestedAt == $1.requestedAt && $0.id.uuidString < $1.id.uuidString) }
    }

    /// Atomically writes one per-request entry under file coordination with duplicate-tap protection.
    @discardableResult
    static func enqueue(_ item: PendingWidgetQuickAdd, in directory: URL = queueDirectory) -> Bool {
        var wrote = false
        let coordinator = NSFileCoordinator()
        var coordError: NSError?
        coordinator.coordinate(writingItemAt: directory, options: .forMerging, error: &coordError) { url in
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
                let decoder = JSONDecoder()
                for file in files where file.pathExtension == "json" {
                    if let data = try? Data(contentsOf: file),
                       let existing = try? decoder.decode(PendingWidgetQuickAdd.self, from: data) {
                        if existing.id == item.id ||
                           (existing.ledgerID == item.ledgerID && existing.presetID == item.presetID && abs(item.requestedAt.timeIntervalSince(existing.requestedAt)) < 5) {
                            return
                        }
                    }
                }
                let data = try JSONEncoder().encode(item)
                let target = url.appending(path: "\(item.id.uuidString).json")
                try data.write(to: target, options: .atomic)
                wrote = true
            } catch {
                wrote = false
            }
        }
        return wrote
    }

    /// Removes only a single processed entry after durable ledger commit.
    static func remove(id: UUID, in directory: URL = queueDirectory) throws {
        let coordinator = NSFileCoordinator()
        var coordError: NSError?
        var removeError: Error?
        coordinator.coordinate(writingItemAt: directory, options: .forDeleting, error: &coordError) { url in
            let target = url.appending(path: "\(id.uuidString).json")
            do {
                try FileManager.default.removeItem(at: target)
            } catch CocoaError.fileNoSuchFile {
                return
            } catch {
                removeError = error
            }
        }
        if let coordError { throw coordError }
        if let removeError { throw removeError }
    }

    /// Removes all queued entries and the legacy file; throws on failure for crash-safe erasure.
    static func deleteAll(in directory: URL = queueDirectory) throws {
        let coordinator = NSFileCoordinator()
        var coordError: NSError?
        var removeError: Error?
        coordinator.coordinate(writingItemAt: directory, options: .forDeleting, error: &coordError) { url in
            do {
                try FileManager.default.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {
                // Already absent.
            } catch {
                removeError = error
            }
        }
        if let coordError { throw coordError }
        if let removeError { throw removeError }
        do {
            try FileManager.default.removeItem(at: legacyQueueURL)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}

/// Interactive WidgetKit intent for one-tap preset logging.
/// Fails CLOSED when widget snapshot is missing or biometric lock is enabled.
struct QuickAddWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Quick add preset"
    static let description = IntentDescription("Logs a saved quick-add expense preset in Koppi.")
    static let isDiscoverable = false

    @Parameter(title: "Preset ID")
    var presetID: String

    @Parameter(title: "Title")
    var title: String

    @Parameter(title: "Amount Minor Units")
    var amountMinorUnits: Int

    @Parameter(title: "Currency Code")
    var currencyCode: String

    @Parameter(title: "Category")
    var categoryRaw: String

    init() {
        self.presetID = UUID().uuidString
        self.title = ""
        self.amountMinorUnits = 0
        self.currencyCode = "GBP"
        self.categoryRaw = "other"
    }

    init(preset: WidgetSnapshot.QuickAddPreset) {
        self.presetID = preset.id.uuidString
        self.title = preset.title
        self.amountMinorUnits = preset.amountMinorUnits
        self.currencyCode = preset.currencyCode
        self.categoryRaw = preset.categoryRaw
    }

    func perform() async throws -> some IntentResult {
        guard amountMinorUnits > 0, let uuid = UUID(uuidString: presetID) else {
            return .result()
        }
        // Fail CLOSED when snapshot is missing or biometric lock is not explicitly disabled.
        guard let snapshot = WidgetSnapshot.load(),
              snapshot.isBiometricLockEnabled == false,
              snapshot.quickAddPresets?.contains(where: {
                  $0.id == uuid && $0.title == title && $0.amountMinorUnits == amountMinorUnits &&
                  $0.currencyCode == currencyCode && $0.categoryRaw == categoryRaw
              }) == true else {
            return .result()
        }
        let item = PendingWidgetQuickAdd(
            id: UUID(),
            presetID: uuid,
            title: title,
            amountMinorUnits: amountMinorUnits,
            currencyCode: currencyCode,
            categoryRaw: categoryRaw,
            requestedAt: .now,
            ledgerID: snapshot.ledgerID
        )
        if PendingWidgetQuickAdd.enqueue(item) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.quickAddWidgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
        }
        return .result()
    }
}
