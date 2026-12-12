import Foundation
import Testing
@testable import MoneyApp

struct SpokenPaymentParserTests {
    @Test("Kazakh conjunction and salary with narrow nonbreaking thousands separator")
    func kazakhAmounts() {
        let items = SpokenPaymentParser.parse("кофе 4\u{202F}500 теңге және жалақы 12000", fractionDigits: 2)
        #expect(items.map(\.minorUnits) == [450_000, 1_200_000])
        #expect(items.map(\.kind) == [.moneyOut, .moneyIn])
    }

    @Test("The examples under the mic are understood in every language", arguments: ["en", "ru", "kk"])
    func shownExamples(language: String) throws {
        let locale = Locale(identifier: language)
        func items(_ example: String.LocalizationValue) -> [SpokenPayment] {
            SpokenPaymentParser.parse(AppLanguage.localized(LocalizedStringResource(example), locale: locale), fractionDigits: 2)
        }
        #expect(items("Coffee 4.50").map(\.category) == [.eatingOut])
        #expect(items("Salary 2000").map(\.kind) == [.moneyIn])
        let netflix = try #require(items("Netflix 10.99 every month").first)
        #expect(netflix.note == "Netflix")
        #expect(netflix.repeats == .monthly)
        #expect(items("Lunch 9, taxi 12 and parking 3").count == 3)
    }

    @Test("Three payments in one sentence, one repeating")
    func threeAtOnce() {
        let items = SpokenPaymentParser.parse("Coffee 4.50, taxi 12 and Netflix 10.99 every month", fractionDigits: 2)
        #expect(items.map(\.note) == ["Coffee", "Taxi", "Netflix"])
        #expect(items.map(\.minorUnits) == [450, 1_200, 1_099])
        #expect(items.map(\.category) == [.eatingOut, .transport, .fun])
        #expect(items[2].repeats == .monthly)
        #expect(items.allSatisfy { $0.kind == .moneyOut })
    }

    @Test("Salary is money in")
    func income() {
        let items = SpokenPaymentParser.parse("Salary 2000", fractionDigits: 2)
        #expect(items.count == 1)
        #expect(items[0].kind == .moneyIn)
        #expect(items[0].minorUnits == 200_000)
        #expect(items[0].category == .income)
    }

    @Test("Currency symbols and filler words are dropped from the note")
    func filler() {
        let items = SpokenPaymentParser.parse("I spent £9.80 on lunch; parking 3", fractionDigits: 2)
        #expect(items.map(\.note) == ["Lunch", "Parking"])
        #expect(items.map(\.minorUnits) == [980, 300])
    }

    @Test("Decimal comma and thousands groups")
    func separators() {
        #expect(SpokenPaymentParser.parse("Kofe 4,50", fractionDigits: 2).first?.minorUnits == 450)
        #expect(SpokenPaymentParser.parse("Rent 10,500", fractionDigits: 2).first?.minorUnits == 1_050_000)
        #expect(SpokenPaymentParser.parse("Rent 1 200", fractionDigits: 2).first?.minorUnits == 120_000)
    }

    @Test("Chunks without a number are ignored")
    func noNumber() {
        #expect(SpokenPaymentParser.parse("um, coffee 3, thanks", fractionDigits: 2).count == 1)
        #expect(SpokenPaymentParser.parse("hello there", fractionDigits: 2).isEmpty)
    }

    @Test("Oversized spoken amounts do not crash")
    func rejectsOverflow() {
        #expect(SpokenPaymentParser.parse("Rent 9223372036854775807", fractionDigits: 2).isEmpty)
        #expect(SpokenPaymentParser.parse("Rent 9223372036854775807,999", fractionDigits: 2).isEmpty)
        #expect(SpokenPaymentParser.parse("Coffee 4", fractionDigits: -1).isEmpty)
    }

    @Test("Yen has no decimals")
    func yen() {
        #expect(SpokenPaymentParser.parse("Ramen 1200", fractionDigits: 0).first?.minorUnits == 1_200)
    }
    @Test(arguments: ["зарплата", "аванс", "доход", "перевели", "получил"])
    func russianIncome(keyword: String) throws {
        let item = try #require(SpokenPaymentParser.parse("\(keyword) 300000", fractionDigits: 2).first)
        #expect(item.kind == .moneyIn)
        #expect(item.category == .income)
        #expect(item.minorUnits == 30_000_000)
    }

    @Test(arguments: ["продукты", "еда", "такси", "транспорт", "кафе", "аренда", "коммуналка", "связь", "здоровье", "подписки"])
    func russianCategories(keyword: String) throws {
        let expected: [String: SpendCategory] = ["продукты": .groceries, "еда": .groceries, "такси": .transport, "транспорт": .transport, "кафе": .eatingOut, "аренда": .bills, "коммуналка": .bills, "связь": .bills, "здоровье": .health, "подписки": .bills]
        let category = try #require(expected[keyword])
        let item = try #require(SpokenPaymentParser.parse("\(keyword) 1200", fractionDigits: 2).first)
        #expect(item.kind == .moneyOut)
        #expect(item.category == category)
    }

    @Test func russianRepeats() {
        let items = SpokenPaymentParser.parse("аренда 100000 каждый месяц; связь 3000 ежемесячно; такси 1200 каждую неделю", fractionDigits: 2)
        #expect(items.map(\.repeats) == [.monthly, .monthly, .weekly])
        #expect(items.map(\.note) == ["Аренда", "Связь", "Такси"])
    }
}
