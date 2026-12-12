# Localization & In-App Language Switcher

Koppi supports **English (`en`)**, **Russian (`ru`)**, **Kazakh (`kk`)**, and **Follow System** via `AppLanguage` (`MoneyApp/Services/AppLanguage.swift`).

## How It Works

- **Immediate in-app switching**: `MoneyApp` injects `appLanguage.effectiveLocale(systemLocale:)` into SwiftUI's `\.locale` environment at the root `WindowGroup`, updating navigation titles, tabs, sheets, alerts, onboarding, and financial views immediately without restarting.
- **Currency & regional format independence**: `AppLanguage.effectiveLocale(systemLocale:)` preserves the device's `Locale.Components` (region, currency, numbering system, calendar) and overrides only `languageComponents`. Switching from English to Russian or Kazakh never alters the user's plan currency, card currencies, or regional number formatting.
- **Persistence**: Stored in `@AppStorage("appLanguage")` and mirrored to `AppleLanguages` in `UserDefaults.standard` so UIKit/system-provided sheets align on subsequent launches.

## Adding Text

Add every new text to the catalog in all three languages. Two checks run in CI:

- `Scripts/check_localizations.py`: each catalog entry has Russian and Kazakh. Needs no build.
- `Scripts/check_extracted_strings.py <derived data>`: each text the compiler found in the code is in the catalog. Run it after a build.

## System-Level Limitations (Widgets & App Intents)

- **WidgetKit (`MoneyWidgetExtension`)**: Widget extensions run in a separate system process and resolve `LocalizedStringResource` / `MoneyWidget/Localizable.xcstrings` using the iOS per-app language setting (**iOS Settings → Apps → Koppi → Language**), not SwiftUI's in-app `\.locale` environment.
- **Siri & Shortcuts (`AppIntents`)**: Intent titles, descriptions, parameter prompts, and Spotlight indexing are resolved by the OS using the system/per-app language setting in iOS Settings.
- Settings → Preferences documents this behavior concisely in its footer so users know where to change widget and Siri language if desired.
