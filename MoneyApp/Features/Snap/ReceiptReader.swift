import Foundation
import Vision

/// On-device text recognition (Vision) for a receipt photo. Nothing leaves the phone.
enum ReceiptReader {
    static func read(imageData: Data, fractionDigits: Int) async throws -> ReceiptReading {
        try await PurchaseManager.requireActivePro()
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: imageData)
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        return ReceiptParser.parse(lines: lines, fractionDigits: fractionDigits)
    }
}
