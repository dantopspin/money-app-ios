import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct TransferQuoteTests {
    private var rates: RateTable {
        RateTable(base: "USD", rates: ["KZT": 450], updatedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func autoFillAndManualOverride() {
        let model = AddPaymentModel(editing: nil, currencyCode: "USD")
        model.kind = .move
        model.press(.digit(2))
        model.updateTransferQuote(from: "USD", to: "KZT", rates: rates)
        #expect(model.receivedMajor == 900)
        model.press(.digit(0))
        model.updateTransferQuote(from: "USD", to: "KZT", rates: rates)
        #expect(model.receivedMajor == 9000)
        model.setReceivedManually(8800)
        model.updateTransferQuote(from: "USD", to: "KZT", rates: rates)
        #expect(model.receivedMajor == 8800)
    }

    @Test func offlineManualEntry() {
        let model = AddPaymentModel(editing: nil, currencyCode: "USD")
        model.kind = .move
        model.press(.digit(2))
        model.updateTransferQuote(from: "USD", to: "KZT", rates: nil)
        #expect(model.receivedMajor == nil)
        model.setReceivedManually(890)
        model.updateTransferQuote(from: "USD", to: "KZT", rates: nil)
        #expect(model.receivedMajor == 890)
    }
}
