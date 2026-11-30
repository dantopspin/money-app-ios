import Testing
@testable import MoneyApp

struct AmountInputTests {
    private func typed(_ keys: [AmountInput.Key], digits: Int = 2) -> AmountInput {
        var input = AmountInput(fractionDigits: digits)
        for key in keys { input.press(key) }
        return input
    }

    @Test func wholeNumber() {
        #expect(typed([.digit(1), .digit(2)]).minorUnits == 1_200)
    }

    @Test func decimals() {
        #expect(typed([.digit(4), .decimal, .digit(5)]).minorUnits == 450)
        #expect(typed([.digit(4), .decimal, .digit(5), .digit(0)]).minorUnits == 450)
    }

    @Test func refusesThirdDecimal() {
        var input = typed([.digit(1), .decimal, .digit(9), .digit(9)])
        let accepted = input.press(.digit(9))
        #expect(!accepted)
        #expect(input.minorUnits == 199)
    }

    @Test func decimalFirstBecomesZeroPoint() {
        #expect(typed([.decimal, .digit(5)]).text == "0.5")
    }

    @Test func leadingZeroIsReplaced() {
        #expect(typed([.digit(0), .digit(7)]).text == "7")
    }

    @Test func deleteRemovesLastCharacter() {
        #expect(typed([.digit(1), .digit(2), .delete]).minorUnits == 100)
    }

    @Test func noDecimalForYen() {
        var input = AmountInput(fractionDigits: 0)
        let accepted = input.press(.decimal)
        #expect(!accepted)
        input.press(.digit(5))
        #expect(input.minorUnits == 5)
    }

    @Test func capsWholeDigits() {
        var input = AmountInput(fractionDigits: 2)
        for _ in 0..<AmountInput.maxWholeDigits { input.press(.digit(9)) }
        let accepted = input.press(.digit(9))
        #expect(!accepted)
    }

    @Test func roundTripsFromMoney() {
        let input = AmountInput(money: Money(minorUnits: 1_250, currencyCode: "GBP"))
        #expect(input.text == "12.5")
        #expect(input.minorUnits == 1_250)
    }
}
