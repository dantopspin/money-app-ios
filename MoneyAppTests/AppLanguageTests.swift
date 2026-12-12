import Foundation
import Testing
@testable import MoneyApp

struct AppLanguageTests {
    @Test func effectiveLocaleOverridesLanguageWhilePreservingRegionAndCurrencyFormat() {
        let ukEnglish = Locale(identifier: "en_GB")

        // Follow System returns the exact system locale
        #expect(AppLanguage.system.effectiveLocale(systemLocale: ukEnglish) == ukEnglish)

        // Switching to Russian preserves GB region & currency formatting
        let ruInUK = AppLanguage.russian.effectiveLocale(systemLocale: ukEnglish)
        #expect(ruInUK.language.languageCode?.identifier == "ru")
        #expect(ruInUK.region?.identifier == "GB")

        // Switching to Kazakh preserves GB region & currency formatting
        let kkInUK = AppLanguage.kazakh.effectiveLocale(systemLocale: ukEnglish)
        #expect(kkInUK.language.languageCode?.identifier == "kk")
        #expect(kkInUK.region?.identifier == "GB")

        // Money formatting with GBP stays GBP regardless of app language
        let money = Money(minorUnits: 12_345, currencyCode: "GBP")
        let formattedEN = money.formatted(locale: AppLanguage.english.effectiveLocale(systemLocale: ukEnglish))
        let formattedRU = money.formatted(locale: ruInUK)
        let formattedKK = money.formatted(locale: kkInUK)
        #expect(formattedEN.contains("123"))
        #expect(formattedRU.contains("123"))
        #expect(formattedKK.contains("123"))
    }

    @Test func eagerStringsFollowSelectedLanguageImmediately() {
        let system = Locale(identifier: "en_US")
        for (language, expected) in [(AppLanguage.english, "Save"), (.russian, "Сохранить"), (.kazakh, "Сақтау"), (.english, "Save")] {
            #expect(AppLanguage.localized("Save", locale: language.effectiveLocale(systemLocale: system)) == expected)
        }
    }

    @Test func applySystemDefaultsPersistsAndClearsAppleLanguages() {
        let suiteName = "AppLanguageTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        AppLanguage.kazakh.applySystemDefaults(defaults)
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["kk"])

        AppLanguage.russian.applySystemDefaults(defaults)
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["ru"])

        AppLanguage.system.applySystemDefaults(defaults)
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] == nil)
    }
}
