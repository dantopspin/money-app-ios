import Foundation
import Testing
@testable import MoneyApp

struct CSVImporterTests {
    @Test("Monzo-style: signed amount, comma delimiter, ISO dates")
    func signedAmounts() throws {
        let csv = """
        Date,Name,Category,Amount
        2026-11-01,Pret A Manger,Eating out,-4.50
        2026-11-02,Salary,Income,2100.00
        2026-11-03,"Tesco, Express",Groceries,-12.30
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.rows.count == 3)
        #expect(result.skippedLines == 0)
        #expect(result.rows[0].minorUnits == 450)
        #expect(!result.rows[0].isMoneyIn)
        #expect(result.rows[0].category == .eatingOut)
        #expect(result.rows[1].isMoneyIn)
        #expect(result.rows[1].category == .income)
        #expect(result.rows[2].note == "Tesco, Express")
        #expect(result.rows[2].category == .groceries)
    }

    @Test("Bank-style: semicolons, paid out / paid in columns, dd.MM.yyyy, comma decimals")
    func debitCredit() throws {
        let csv = """
        Дата;Описание;Списание;Зачисление
        05.11.2026;Magnum;1 250,50;
        06.11.2026;Зарплата;;350 000,00
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.rows.count == 2)
        #expect(result.rows[0].minorUnits == 125_050)
        #expect(!result.rows[0].isMoneyIn)
        #expect(result.rows[1].minorUnits == 35_000_000)
        #expect(result.rows[1].isMoneyIn)
    }

    @Test("US dates are decided by the whole file")
    func usDates() throws {
        let csv = """
        Date,Description,Amount
        11/03/2026,Coffee,-3.00
        11/28/2026,Lunch,-12.00
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        let calendar = Calendar(identifier: .gregorian)
        #expect(calendar.component(.month, from: result.rows[0].date) == 11)
        #expect(calendar.component(.day, from: result.rows[0].date) == 3)
    }

    @Test("Type column flips the sign of positive amounts")
    func typeColumn() throws {
        let csv = """
        date,type,amount,note
        2026-11-01,expense,9.99,Netflix
        2026-11-02,income,50,Refund
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(!result.rows[0].isMoneyIn)
        #expect(result.rows[1].isMoneyIn)
    }

    @Test("Unreadable lines are counted, not fatal")
    func skipsBadLines() throws {
        let csv = """
        Date,Amount,Description
        2026-11-01,-5.00,Coffee
        2026-11-02,,Nothing
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.rows.count == 1)
        #expect(result.skippedLines == 1)
    }

    @Test("Missing columns give a clear error")
    func errors() {
        #expect(throws: CSVImporter.ImportError.noDateColumn) {
            try CSVImporter.parse("Name,Amount\nCoffee,1\n", fractionDigits: 2)
        }
        #expect(throws: CSVImporter.ImportError.noAmountColumn) {
            try CSVImporter.parse("Date,Name\n2026-11-01,Coffee\n", fractionDigits: 2)
        }
        #expect(throws: CSVImporter.ImportError.empty) {
            try CSVImporter.parse("Date,Amount\n", fractionDigits: 2)
        }
    }

    @Test("Amount formats", arguments: [
        ("£1,234.56", 2, 123_456),
        ("1 234,56 ₸", 2, 123_456),
        ("1.234,56", 2, 123_456),
        ("-12.5", 2, -1_250),
        ("(7.00)", 2, -700),
        ("1,500", 2, 150_000),
        ("12,50", 2, 1_250),
        ("1500", 0, 1_500),
        ("1.234", 3, 1_234),
    ])
    func amounts(raw: String, digits: Int, expected: Int) {
        #expect(CSVImporter.parseAmount(raw, fractionDigits: digits) == expected)
    }

    @Test("Amounts outside integer storage are rejected instead of trapping")
    func rejectsOverflow() throws {
        #expect(CSVImporter.parseAmount(String(Int.max), fractionDigits: 2) == nil)
        #expect(CSVImporter.parseAmount("92233720368547758.08", fractionDigits: 2) == nil)
        #expect(CSVImporter.parseAmount("10", fractionDigits: -1) == nil)
        #expect(CSVImporter.parseAmount("10", fractionDigits: 100) == nil)
        let csv = "Date,Amount\n2026-11-01,9223372036854775807\n2026-11-02,-2.50"
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.skippedLines == 1)
        #expect(result.rows.map(\.minorUnits) == [250])
    }

    @Test("UTF-8 BOM does not hide a quoted date header")
    func byteOrderMark() throws {
        let csv = "\u{FEFF}\"Date\",Amount\n2026-11-01,-2.50"
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.rows.count == 1)
    }

    @Test("Explicit currencies preserve minor units and transfers are not income")
    func currencyAndTransfers() throws {
        let csv = """
        Date,Amount,Currency,Type,Description
        2026-11-01,-1200,JPY,expense,Ramen
        2026-11-02,-1.234,KWD,expense,Coffee
        2026-11-03,50,GBP,move,Transfer
        2026-11-04,25,GBP,income,Refund
        """
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.skippedLines == 1)
        #expect(result.rows.map(\.minorUnits) == [1200, 1234, 2500])
        #expect(result.rows.map(\.currencyCode) == ["JPY", "KWD", "GBP"])
        #expect(result.rows.last?.isMoneyIn == true)
    }

    @Test("Quoted fields keep commas and escaped quotes")
    func quotedFields() {
        #expect(CSVImporter.fields(of: #"a,"b, c","say ""hi""",d"#, delimiter: ",") == ["a", "b, c", #"say "hi""#, "d"])
    }
}

@MainActor
struct CSVImportOccurrencesTests {
    @Test("Statement occurrences are matched one for one")
    func occurrences() throws {
        let store = MoneyStore.sample()
        let card = try #require(store.defaultCard)
        let row = ImportedRow(date: store.now, minorUnits: 123, isMoneyIn: false, note: "Occurrence fixture", category: .other)
        store.payments = []
        #expect(store.newImportRows([row, row], currencyCode: card.currencyCode, cardID: card.id).count == 2)
        #expect(store.importPayments([row], into: card.id) == 1)
        #expect(store.newImportRows([row, row], currencyCode: card.currencyCode, cardID: card.id).count == 1)
        #expect(store.importPayments([row, row], into: card.id) == 1)
        #expect(store.importPayments([row, row], into: card.id) == 0)
        #expect(store.importPayments([row, row, row], into: card.id) == 1)
    }
}

struct CSVExporterTests {
    @Test("Spreadsheet-safe text is reversible only for marked Koppi exports")
    func safeText() throws {
        let card = Card(name: "=Card", currencyCode: "GBP", tint: .violet, openingBalance: 0)
        let notes = ["=1+1", "+SUM(A1)", "-text", "@name", "\tformula", "\rformula", "O\u{27}Brien", "\u{27}=literal", "line\rbreak"]
        let payments = notes.map { Payment(amount: Money(minorUnits: 450, currencyCode: "GBP"), category: .other, cardID: card.id, note: $0, date: .now) }
        let csv = CSVExporter.csv(payments: payments, cards: [card])
        #expect(csv.hasPrefix("\u{FEFF}"))
        #expect(csv.contains("\r\n"))
        #expect(csv.contains(",-4.50,"))
        #expect(!csv.contains(",=1+1,"))
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(Set(result.rows.map(\.note)) == Set(notes))
        let bank = try CSVImporter.parse("Date,Amount,Note\n2026-11-01,-1,\u{27}=literal", fractionDigits: 2)
        #expect(bank.rows.first?.note == "\u{27}=literal")
    }

    @Test("UTF-16 and Windows-1251 statements decode")
    func encodings() throws {
        let text = "Дата;Сумма\n01.11.2026;-4 500,00"
        for encoding in [String.Encoding.utf16, .windowsCP1251] {
            let data = try #require(text.data(using: encoding))
            let decoded = try #require(CSVImporter.decode(data))
            #expect(try CSVImporter.parse(decoded, fractionDigits: 2).rows.first?.minorUnits == 450_000)
        }
    }

    @Test("Export reads back through the importer")
    func roundTrip() throws {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 0)
        let date = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 9)))
        let payments = [
            Payment(amount: Money(minorUnits: 450, currencyCode: "GBP"), category: .eatingOut, cardID: card.id, note: "Coffee, oat milk", date: date),
            Payment(kind: .moneyIn, amount: Money(minorUnits: 210_000, currencyCode: "GBP"), category: .income, cardID: card.id, note: "Pay", date: date),
        ]
        let csv = CSVExporter.csv(payments: payments, cards: [card])
        let result = try CSVImporter.parse(csv, fractionDigits: 2)
        #expect(result.rows.count == 2)
        #expect(result.rows.map(\.minorUnits).sorted() == [450, 210_000])
        #expect(result.rows.contains { $0.note == "Coffee, oat milk" && !$0.isMoneyIn })
        #expect(result.rows.contains { $0.note == "Pay" && $0.isMoneyIn })
    }

    @Test("Plain amounts keep each currency's decimals", arguments: [
        (Money(minorUnits: 5, currencyCode: "GBP"), "0.05"),
        (Money(minorUnits: 123_456, currencyCode: "GBP"), "1234.56"),
        (Money(minorUnits: 1_500, currencyCode: "JPY"), "1500"),
        (Money(minorUnits: 1_234, currencyCode: "KWD"), "1.234"),
    ])
    func plain(money: Money, expected: String) {
        #expect(CSVExporter.plain(money) == expected)
    }
}
