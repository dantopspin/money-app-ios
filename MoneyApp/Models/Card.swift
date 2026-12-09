import Foundation

/// Any place money sits: bank, credit card, cash, savings, e-wallet.
struct Card: Identifiable, Hashable, Codable, Sendable {
    enum Tint: String, CaseIterable, Codable, Hashable, Sendable {
        case violet, ink, lavender, bone, mint, ocean, sun, berry
    }

    let id: UUID
    var name: String
    var currencyCode: String
    var tint: Tint
    var lastFour: String?
    /// Sets the card's starting point. It is never money in.
    var openingBalance: Int
    /// Dated corrections, separate from income and spending.
    var balanceAdjustments: [BalanceAdjustment]?
    /// Whether this card's money is part of the daily number. A credit card or a
    /// savings pot is usually tracked but not lived on.
    var isSpendable: Bool
    /// Retired accounts keep all historical transactions and balances but are excluded
    /// from new transactions, Quick Log, capture, and default-account selection.
    var isArchived: Bool?

    var isActive: Bool { isArchived != true }

    init(
        id: UUID = UUID(),
        name: String,
        currencyCode: String,
        tint: Tint,
        lastFour: String? = nil,
        openingBalance: Int,
        isSpendable: Bool = true,
        isArchived: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.currencyCode = currencyCode
        self.tint = tint
        self.lastFour = lastFour
        self.openingBalance = openingBalance
        self.isSpendable = isSpendable
        self.isArchived = isArchived
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, currencyCode, tint, lastFour, openingBalance, isSpendable, balanceAdjustments, isArchived
    }

    /// Cards saved before spendable existed were all lived on, so they stay that way.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        currencyCode = try container.decode(String.self, forKey: .currencyCode)
        tint = try container.decode(Tint.self, forKey: .tint)
        lastFour = try container.decodeIfPresent(String.self, forKey: .lastFour)
        openingBalance = try container.decode(Int.self, forKey: .openingBalance)
        balanceAdjustments = try container.decodeIfPresent([BalanceAdjustment].self, forKey: .balanceAdjustments)
        isSpendable = try container.decodeIfPresent(Bool.self, forKey: .isSpendable) ?? true
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived)
    }
}

struct BalanceAdjustment: Hashable, Codable, Sendable {
    let date: Date
    let delta: Money
    let planDelta: Money?
    var recordedBalance: Money? = nil
    var actualBalance: Money? = nil
    var note: String? = nil
}
