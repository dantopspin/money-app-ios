import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// Built only when the person actually shares, so opening Settings stays instant.
struct PaymentsCSVFile: Transferable {
    let payments: [Payment]
    let cards: [Card]
    var customCategories: [CustomCategory] = []

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = URL.temporaryDirectory.appending(path: "Payments-\(UUID().uuidString).csv")
            try CSVExporter.csv(payments: file.payments, cards: file.cards, customCategories: file.customCategories).write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}
