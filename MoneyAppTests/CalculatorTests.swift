import Testing
@testable import MoneyApp

/// The keypad's + − × ÷. Both competitors have a calculator; ours must never
/// produce a wrong or negative amount.
struct CalculatorTests {
    private func typed(_ keys: [AmountInput.Key], digits: Int = 2) -> AmountInput {
        var input = AmountInput(fractionDigits: digits)
        for key in keys { input.press(key) }
        return input
    }

    @Test("12 + 4.50 = 16.50")
    func add() {
        let input = typed([.digit(1), .digit(2), .operation(.add), .digit(4), .decimal, .digit(5)])
        #expect(input.minorUnits == 1_650)
        #expect(input.pendingExpression?.lhs == 1_200)
    }

    @Test("Split a 45 bill three ways: 45 ÷ 3 = 15")
    func divide() {
        #expect(typed([.digit(4), .digit(5), .operation(.divide), .digit(3)]).minorUnits == 1_500)
    }

    @Test("4.50 × 3 = 13.50")
    func multiply() {
        #expect(typed([.digit(4), .decimal, .digit(5), .operation(.multiply), .digit(3)]).minorUnits == 1_350)
    }

    @Test("10 ÷ 3 rounds to 3.33")
    func divideRounds() {
        #expect(typed([.digit(1), .digit(0), .operation(.divide), .digit(3)]).minorUnits == 333)
    }

    @Test("Never negative: 5 − 8 = 0")
    func clampsAtZero() {
        #expect(typed([.digit(5), .operation(.subtract), .digit(8)]).minorUnits == 0)
    }

    @Test("Divide by zero keeps the left side")
    func divideByZero() {
        #expect(typed([.digit(9), .operation(.divide), .digit(0)]).minorUnits == 900)
    }

    @Test("Chained: 10 + 5 + 2.50 = 17.50")
    func chained() {
        let input = typed([.digit(1), .digit(0), .operation(.add), .digit(5), .operation(.add), .digit(2), .decimal, .digit(5)])
        #expect(input.minorUnits == 1_750)
    }

    @Test("Pressing another operator swaps it")
    func swapOperator() {
        let input = typed([.digit(9), .operation(.add), .operation(.subtract), .digit(4)])
        #expect(input.minorUnits == 500)
    }

    @Test("Delete after an operator goes back to the first number")
    func deleteOperator() {
        let input = typed([.digit(1), .digit(2), .decimal, .digit(5), .operation(.add), .delete])
        #expect(input.pendingExpression == nil)
        #expect(input.text == "12.5")
        #expect(input.minorUnits == 1_250)
    }

    @Test("An operator with nothing typed is refused")
    func operatorFirst() {
        var input = AmountInput(fractionDigits: 2)
        let accepted = input.press(.operation(.add))
        #expect(!accepted)
    }

    @Test("Equals commits a sequential calculation")
    func equalsCommits() {
        var input = typed([.digit(1), .digit(0), .operation(.divide), .digit(3)])
        let accepted = input.press(.equals)
        #expect(accepted)
        #expect(input.minorUnits == 333)
        #expect(input.pendingExpression == nil)
        #expect(input.canCommit)
    }

    @Test("Zero divisor and incomplete expressions cannot be saved")
    func invalidExpressions() {
        var input = typed([.digit(9), .operation(.divide)])
        #expect(!input.canCommit)
        let zeroAccepted = input.press(.digit(0))
        #expect(zeroAccepted)
        #expect(!input.canCommit)
        let equalsAccepted = input.press(.equals)
        #expect(!equalsAccepted)
        let operatorAccepted = input.press(.operation(.add))
        #expect(!operatorAccepted)
    }

    @Test("Yen can still be multiplied by a decimal: ¥1000 × 1.5 = ¥1500")
    func yenMultiply() {
        let input = typed([.digit(1), .digit(0), .digit(0), .digit(0), .operation(.multiply), .digit(1), .decimal, .digit(5)], digits: 0)
        #expect(input.minorUnits == 1_500)
    }
}
