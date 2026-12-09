import AppIntents
import Foundation
import WidgetKit

/// Queued quick-add request written by the interactive widget and validated/committed
/// through `MoneyStore` (never bypassing transaction validation).
struct PendingWidgetQuickAdd: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let presetID: UUID
    let title: String
    let amountMinorUnits: Int
    let currencyCode: String
    let categoryRaw: String
    let requestedAt: Date

    static var queueURL: URL {
        SharedContainer.url.appending(path: "pending-widget-quickadd.json")
    }

    static func loadQueue(from url: URL = queueURL) -> [PendingWidgetQuickAdd] {
        guard let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([PendingWidgetQuickAdd].self, from: data) else {
            return []
        }
        return items
    }

    /// Appends a request with duplicate-execution protection (ignores identical preset taps within 5 seconds).
    @discardableResult
    static func enqueue(_ item: PendingWidgetQuickAdd, at url: URL = queueURL) -> Bool {
        var queue = loadQueue(from: url)
        if queue.contains(where: {
            $0.presetID == item.presetID && abs(item.requestedAt.timeIntervalSince($0.requestedAt)) < 5
        }) {
            return false
        }
        queue.append(item)
        guard let data = try? JSONEncoder().encode(queue) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func clearQueue(at url: URL = queueURL) {
        try? FileManager.default.removeItem(at: url)
    }
}

/// Interactive WidgetKit intent for one-tap preset logging.
/// Respects biometric lock (refuses silent logging when locked) and routes mutations
/// through `MoneyStore` validation via the App Group queue.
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
        // Respect biometric protection: do not silently log from a locked widget.
        if WidgetSnapshot.load()?.isBiometricLockEnabled == true {
            return .result()
        }
        let item = PendingWidgetQuickAdd(
            id: UUID(),
            presetID: uuid,
            title: title,
            amountMinorUnits: amountMinorUnits,
            currencyCode: currencyCode,
            categoryRaw: categoryRaw,
            requestedAt: .now
        )
        if PendingWidgetQuickAdd.enqueue(item) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.quickAddWidgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
        }
        return .result()
    }
}
