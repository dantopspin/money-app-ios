import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct LocalizationAuditTests {
    private let systemLocale = Locale(identifier: "en_US")
    private let counts = [0, 1, 2, 4, 5, 11, 12, 21, 22, 25, 101]

    private func makeStore() -> MoneyStore {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let card1 = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 200_000, isSpendable: true)
        let card2 = Card(name: "Savings", currencyCode: "USD", tint: .mint, openingBalance: 500_000, isSpendable: false)
        let card3 = Card(name: "Credit", currencyCode: "USD", tint: .berry, openingBalance: -15_000, isSpendable: true)
        let payment = Payment(kind: .moneyOut, amount: Money(minorUnits: 4_500, currencyCode: "USD"), category: .groceries, cardID: card1.id, note: "", date: now)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 150_000, currencyCode: "USD"),
            start: now,
            end: calendar.date(byAdding: .day, value: 14, to: now)!,
            cycleOpeningCash: 185_000
        )
        let snapshot = MoneySnapshot(
            cards: [card1, card2, card3],
            payments: [payment],
            bills: [],
            plan: plan,
            checkItems: []
        )
        return MoneyStore(snapshot: snapshot, now: now, calendar: calendar)
    }

    @Test func liveLanguageSwitchingUpdatesCategoriesSummariesAndTokensImmediately() {
        let store = makeStore()
        let payment = store.payments[0]
        let en = AppLanguage.english.effectiveLocale(systemLocale: systemLocale)
        let ru = AppLanguage.russian.effectiveLocale(systemLocale: systemLocale)
        let kk = AppLanguage.kazakh.effectiveLocale(systemLocale: systemLocale)

        // Category names
        #expect(store.categoryName(.groceries, locale: en) == "Food shop")
        #expect(store.categoryName(.groceries, locale: ru) == "Продукты")
        #expect(store.categoryName(.groceries, locale: kk) == "Азық-түлік")
        #expect(store.categoryName(.groceries, locale: en) == "Food shop")

        // Display titles & history tokens
        #expect(store.displayTitle(for: payment, locale: en) == "Food shop")
        #expect(store.displayTitle(for: payment, locale: ru) == "Продукты")
        #expect(store.displayTitle(for: payment, locale: kk) == "Азық-түлік")

        let token = HistoryToken.category(.groceries)
        #expect(store.historyTokenTitle(token, locale: en) == "Food shop")
        #expect(store.historyTokenTitle(token, locale: ru) == "Продукты")
        #expect(store.historyTokenTitle(token, locale: kk) == "Азық-түлік")

        // Today stack summaries invalidate cleanly on locale change without rebuilding financial balances
        _ = store.balance(of: store.cards[0])
        let balancesBefore = store.balancesBuildCount

        let summariesEN = store.todayStackSummaries(locale: en)
        let summariesRU = store.todayStackSummaries(locale: ru)
        let summariesKK = store.todayStackSummaries(locale: kk)

        #expect(summariesEN.first?.name == "To spend")
        #expect(summariesRU.first?.name != summariesEN.first?.name)
        #expect(summariesKK.first?.name != summariesEN.first?.name)
        #expect(summariesKK.first?.name != summariesRU.first?.name)

        // Tracked card and negative card captions localize per locale
        let trackedEN = summariesEN.first(where: { $0.name == "Savings" })?.caption
        let trackedRU = summariesRU.first(where: { $0.name == "Savings" })?.caption
        let trackedKK = summariesKK.first(where: { $0.name == "Savings" })?.caption
        #expect(trackedEN == "Tracked, not spent from")
        #expect(trackedRU != trackedEN && trackedRU != nil)
        #expect(trackedKK != trackedEN && trackedKK != trackedRU && trackedKK != nil)

        // Unrelated financial balance cache was not rebuilt by locale switching
        #expect(store.balancesBuildCount == balancesBefore)
    }

    @Test func pluralizationGrammarAcrossRepresentativeCounts() {
        let en = Locale(identifier: "en_US")
        let ru = Locale(identifier: "ru_RU")
        let kk = Locale(identifier: "kk_KZ")

        let templates: [(Int) -> LocalizedStringResource] = [
            { "^[\($0) day](inflect: true)" },
            { "^[\($0) bill](inflect: true)" },
            { "Add ^[\($0) payment](inflect: true)" },
            { "Delete ^[\($0) payment](inflect: true)?" },
            { "^[\($0) card](inflect: true) tracked but not counted" },
            { "^[\($0) card](inflect: true) waiting for rates" },
            { "^[\($0) item](inflect: true) in other currencies not counted yet" },
            { "^[\($0) selected](inflect: true)" },
            { "Payday in ^[\($0) day](inflect: true)" },
            { "Backup restored (^[\($0) payment](inflect: true))." },
        ]

        for template in templates {
            for count in counts {
                for locale in [en, ru, kk] {
                    let rendered = inflected(template(count), locale: locale)
                    #expect(!rendered.contains("^["), "Raw inflection syntax leaked for count \(count) in \(locale.identifier): \(rendered)")
                    #expect(!rendered.contains("inflect:"), "Raw inflect marker leaked for count \(count) in \(locale.identifier): \(rendered)")
                    #expect(!rendered.isEmpty)
                }
            }
        }

        // Verify exact English singular/plural
        #expect(inflected("^[\(1) day](inflect: true)", locale: en) == "1 day")
        #expect(inflected("^[\(2) day](inflect: true)", locale: en) == "2 days")
        #expect(inflected("^[\(1) bill](inflect: true)", locale: en) == "1 bill")
        #expect(inflected("^[\(5) bill](inflect: true)", locale: en) == "5 bills")
        #expect(inflected("Add ^[\(1) payment](inflect: true)", locale: en) == "Add 1 payment")
        #expect(inflected("Add ^[\(5) payment](inflect: true)", locale: en) == "Add 5 payments")

        // Verify Russian one (1, 21, 101), few (2, 4, 22), many (0, 5, 11, 12, 25)
        for n in [1, 21, 101] {
            #expect(inflected("^[\(n) day](inflect: true)", locale: ru) == "\(n) день")
            #expect(inflected("^[\(n) bill](inflect: true)", locale: ru) == "\(n) счёт")
            #expect(inflected("Add ^[\(n) payment](inflect: true)", locale: ru) == "Добавить \(n) платёж")
            #expect(inflected("^[\(n) card](inflect: true) tracked but not counted", locale: ru).hasPrefix("\(n) карта "))
        }
        for n in [2, 4, 22] {
            #expect(inflected("^[\(n) day](inflect: true)", locale: ru) == "\(n) дня")
            #expect(inflected("^[\(n) bill](inflect: true)", locale: ru) == "\(n) счёта")
            #expect(inflected("Add ^[\(n) payment](inflect: true)", locale: ru) == "Добавить \(n) платежа")
            #expect(inflected("^[\(n) card](inflect: true) tracked but not counted", locale: ru).hasPrefix("\(n) карты "))
        }
        for n in [0, 5, 11, 12, 25] {
            #expect(inflected("^[\(n) day](inflect: true)", locale: ru) == "\(n) дней")
            #expect(inflected("^[\(n) bill](inflect: true)", locale: ru) == "\(n) счетов")
            #expect(inflected("Add ^[\(n) payment](inflect: true)", locale: ru) == "Добавить \(n) платежей")
            #expect(inflected("^[\(n) card](inflect: true) tracked but not counted", locale: ru).hasPrefix("\(n) карт "))
        }

        // Verify Kazakh forms
        for n in counts {
            #expect(inflected("^[\(n) day](inflect: true)", locale: kk) == "\(n) күн")
            #expect(inflected("^[\(n) bill](inflect: true)", locale: kk) == "\(n) шот")
            #expect(inflected("Add ^[\(n) payment](inflect: true)", locale: kk) == "\(n) төлем қосу")
            #expect(inflected("^[\(n) card](inflect: true) tracked but not counted", locale: kk).hasPrefix("\(n) карта "))
        }
    }

    @Test func historyNaturalLanguageSearchConditionsLocalizeCleanly() {
        let store = makeStore()
        let en = Locale(identifier: "en_US")
        let ru = Locale(identifier: "ru_RU")
        let kk = Locale(identifier: "kk_KZ")

        let parsedEN = store.parsedNaturalSearch("groceries yesterday", locale: en)
        let parsedRU = store.parsedNaturalSearch("продукты вчера", locale: ru)
        let parsedKK = store.parsedNaturalSearch("азық-түлік кеше", locale: kk)

        #expect(parsedEN.conditions.contains(.category(.groceries)))
        #expect(parsedRU.conditions.contains(.category(.groceries)))
        #expect(parsedKK.conditions.contains(.category(.groceries)))

        let labelEN = parsedEN.conditions.compactMap { if case .dateRange(_, let label) = $0 { return label } else { return nil } }.first
        let labelRU = parsedRU.conditions.compactMap { if case .dateRange(_, let label) = $0 { return label } else { return nil } }.first
        let labelKK = parsedKK.conditions.compactMap { if case .dateRange(_, let label) = $0 { return label } else { return nil } }.first
        #expect(labelEN == AppLanguage.localized("Yesterday", locale: en))
        #expect(labelRU == AppLanguage.localized("Yesterday", locale: ru))
        #expect(labelKK == AppLanguage.localized("Yesterday", locale: kk))
        #expect(labelEN != labelRU)
        #expect(labelRU != labelKK)
    }

    @Test func errorAndRecoveryMessagesLocalizeAcrossLanguages() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: AppLanguage.storageKey)
        defer {
            if let previous { defaults.set(previous, forKey: AppLanguage.storageKey) }
            else { defaults.removeObject(forKey: AppLanguage.storageKey) }
        }

        var backupErrors: [AppLanguage: String] = [:]
        var attachmentErrors: [AppLanguage: String] = [:]
        for lang in [AppLanguage.english, .russian, .kazakh] {
            defaults.set(lang.rawValue, forKey: AppLanguage.storageKey)
            backupErrors[lang] = LocalBackupError.corruptedIntegrity.errorDescription ?? ""
            attachmentErrors[lang] = AttachmentStore.AttachmentError.tooLarge.errorDescription ?? ""
        }

        #expect(backupErrors[.english] != backupErrors[.russian])
        #expect(backupErrors[.russian] != backupErrors[.kazakh])
        #expect(attachmentErrors[.english] != attachmentErrors[.russian])
        #expect(attachmentErrors[.russian] != attachmentErrors[.kazakh])
    }

    @Test func languageSwitchingPreservesCurrencyBalancesAndAllowance() {
        let store = makeStore()
        let card = store.cards[0]
        let initialCurrency = store.currencyCode
        let initialAllowance = store.allowance.dailyAmount
        let initialBalance = store.balance(of: card)
        let initialPaymentAmount = store.payments[0].amount

        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: AppLanguage.storageKey)
        defer {
            if let previous { defaults.set(previous, forKey: AppLanguage.storageKey) }
            else { defaults.removeObject(forKey: AppLanguage.storageKey) }
        }

        for lang in [AppLanguage.russian, .kazakh, .english] {
            defaults.set(lang.rawValue, forKey: AppLanguage.storageKey)
            let locale = lang.effectiveLocale(systemLocale: systemLocale)
            _ = store.todayStackSummaries(locale: locale)
            #expect(store.currencyCode == initialCurrency)
            #expect(store.allowance.dailyAmount == initialAllowance)
            #expect(store.balance(of: card) == initialBalance)
            #expect(store.payments[0].amount == initialPaymentAmount)
        }
    }

    @Test func stringCatalogsAreCompleteAndPreserveGlossary() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let repoRoot = testFile.deletingLastPathComponent().deletingLastPathComponent()

        for relativePath in ["MoneyApp/Localizable.xcstrings", "MoneyWidget/Localizable.xcstrings"] {
            let url = repoRoot.appending(path: relativePath)
            let data = try Data(contentsOf: url)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let strings = try #require(json?["strings"] as? [String: [String: Any]])
            #expect(!strings.isEmpty)

            var missing: [String] = []
            var rawInflect: [String] = []

            for (key, entry) in strings {
                if (entry["shouldTranslate"] as? Bool) == false { continue }
                let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
                for lang in ["en", "ru", "kk"] {
                    guard let loc = localizations[lang] else {
                        missing.append("\(relativePath): \(key) [\(lang)]")
                        continue
                    }
                    if let unit = loc["stringUnit"] as? [String: Any],
                       let val = unit["value"] as? String {
                        if val.isEmpty {
                            missing.append("\(relativePath): \(key) [\(lang) empty]")
                        }
                        if lang != "en" && val.contains("inflect:") {
                            rawInflect.append("\(relativePath): \(key) [\(lang)]")
                        }
                    } else if let variations = loc["variations"] as? [String: Any],
                              let plural = variations["plural"] as? [String: [String: Any]] {
                        #expect(!plural.isEmpty, "Empty plural variations for \(key) [\(lang)]")
                        for (_, formEntry) in plural {
                            if let unit = formEntry["stringUnit"] as? [String: Any],
                               let val = unit["value"] as? String,
                               lang != "en",
                               val.contains("inflect:") {
                                rawInflect.append("\(relativePath): \(key) [\(lang) plural]")
                            }
                        }
                    } else {
                        missing.append("\(relativePath): \(key) [\(lang) invalid]")
                    }
                }
            }

            #expect(missing.isEmpty, "Missing catalog localizations: \(missing.prefix(10))")
            #expect(rawInflect.isEmpty, "Raw inflect syntax in RU/KK: \(rawInflect.prefix(10))")

            if relativePath == "MoneyApp/Localizable.xcstrings" {
                let planEntry = try #require(strings["settings.membership.plan"]?["localizations"] as? [String: [String: Any]])
                let enPlan = (planEntry["en"]?["stringUnit"] as? [String: Any])?["value"] as? String
                let ruPlan = (planEntry["ru"]?["stringUnit"] as? [String: Any])?["value"] as? String
                let kkPlan = (planEntry["kk"]?["stringUnit"] as? [String: Any])?["value"] as? String
                #expect(enPlan == "Plan")
                #expect(ruPlan == "Тариф")
                #expect(kkPlan == "Тариф")
            }
        }
    }
}
