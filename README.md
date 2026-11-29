# Money app (working name)

Native SwiftUI prototype of the "How much can I spend today?" app from spec v3.1.
Targets iOS 27 with Swift 6 and Liquid Glass. It has no third-party dependencies.

## Run it

1. Open `MoneyApp.xcodeproj` in Xcode 27 or later.
2. Select the **MoneyApp** target, then **Signing & Capabilities**, and pick your team.
3. Run it on your iPhone. The simulator won't give you haptics, real scroll physics or glass refraction.
4. Run the money-rule tests with ⌘U.

The project uses synchronized folders, so new files in `MoneyApp/` or `MoneyAppTests/` are picked up automatically.

On first launch you go through onboarding. To see the spec's worked example instead, open **Settings** (top-left on Today) and tap **Load the sample month**. It shows a £2,000 plan with £700 spent, rent £550, phone £24 and gym £26, and 13 days left. The daily number is £53.85, and after the £12 lunch the ring shows £41.85.

## Native by default

The feel that the HTML mockups couldn't reach comes from using system components:

| What | How |
| --- | --- |
| Tab bar | System `TabView` with Liquid Glass. It shrinks on scroll and gets the vertical bar on iPhone Duo. "Add" is a tab that opens the sheet. |
| Scrolling | Real `ScrollView` and `List` physics, soft scroll-edge effects, and a paging card stack (`scrollTargetBehavior(.viewAligned)`). |
| Lists | Inset-grouped `List` with system spacing, swipe actions, context menus with previews, and `searchable`. |
| Sheets | System sheets with detents and a grabber. The main button sits in `safeAreaBar` and stays reachable. |
| Touch | Every tap reacts on finger-down: 0.97 scale and a light haptic (`PressableButtonStyle`). Reduce Motion dims instead of scaling. |
| Numbers | `contentTransition(.numericText)` rolls the digits. Amounts shrink to fit and are never cut off. |
| Haptics | `sensoryFeedback` on keys, saves, selection, mark paid, the Check list and onboarding steps. |
| Type | Medeo Sans for content, with every size tied to a text style for Dynamic Type. System chrome (nav titles, tab bar, alerts) stays in SF. |

## Beyond the competition

See `docs/competitor-teardown.md` for the Traty and Qalta comparison. Added since then:

- **Calculator keypad:** + − × ÷, with the sum shown above the result.
- **Say it:** on-device speech. "Coffee 4.50, taxi 12, Netflix 10.99 every month" becomes 3 cards, and repeating items become bills. You can also type the same sentence.
- **Snap it:** a receipt photo is read on device with Vision. It finds the shop and the TOTAL line and flags a total it isn't sure of.
- **Siri and Shortcuts:** "How much can I spend today", "Log a payment", and "Catch an Apple Pay payment" for the Wallet transaction automation, which feeds the Check list.
- **TipKit tips** instead of a blocking tutorial.
- **Main currency** is picked on the first screen.
- **Charts:** insight tiles with honest thresholds.
- **Settings:** theme and a Haptics toggle.

## Layout

```
MoneyApp/
  App/            entry point, tabs, router, undo accessory
  DesignSystem/   palette, type, metrics, springs, button styles
  Models/         Money (integer minor units), Payment, Bill, Card, plan, check items
  Logic/          daily-number rules, payday forecast, keypad input (all unit tested)
  Store/          @Observable store, JSON persistence, sample month
  Features/       Today, History, Plan, Charts, Add, CheckList, Settings, Onboarding
  Resources/      asset catalog (light/dark brand colours), Medeo Sans
MoneyAppTests/    Swift Testing suites for the money rules
```

## Money rules

`AllowanceCalculator` implements the spec's binding rule:

A = (L − S_before − B_unpaid) ÷ D

The number is fixed at the start of the day. Paying a bill that's due today doesn't lower it. When you go over, the ring turns red and the caption shows tomorrow's new number. The tests cover the worked example, bills paid today and earlier, money in and moves, going over, rounding and the last day.

## Not built yet

- StoreKit. The trial screen shows `[PRICE]` placeholders.
- Exchange rates. "All cards" only adds up cards in the plan currency.
- Bank-alert catching. Apple Pay works through the Shortcuts automation above.
- Debts, net worth, CSV import and a choice of chart period.
- Widget, Shortcuts, shared plans, goals, import and iCloud.
- Data is saved as a JSON file in Documents. SwiftData and CloudKit come later.
- App icon artwork and the final app name. The display name is "Money" and the bundle ID is `com.dantopspin.moneyapp`.

## Licences

Medeo Sans is under the SIL Open Font License 1.1. See `LICENSES/MedeoSans-OFL.txt`.
