# App Review notes — Koppi 1.0

No login or developer account is required. Create a card, enter the balance and payday, add bills, and see the daily allowance. Choose Continue with Free on the subscription screen; manual logging, cards, budgets and the widget remain available.

## Daily number

The daily allowance is (cycle limit minus set-aside money, prior spending and bills reserved at the start of today) divided by remaining days including today. Today's everyday spending is subtracted from that allowance. A reserved bill paid today is not counted twice. Amounts use minor units with integer rounding. See AllowanceCalculator.swift.

## Pro (StoreKit 2)

Pro unlocks only Apple Pay capture using a user-created personal automation, receipt scanning, and creating more than two cards. Existing cards remain usable after access expires. All products are direct-to-paid; prices come from StoreKit. On the first explicit dismissal of the paywall by a free user, the app may display a one-time annual welcome subscription offer. It renews at the displayed welcome annual price; there is no countdown, trial, or forced purchase. Continue with Free dismisses immediately. This presentation is recorded locally (Guideline 2.5.19 review note). To test Apple Pay capture, subscribe, open Settings > Shortcuts setup guide, create a Transaction automation in Shortcuts, select supported cards and add Catch an Apple Pay payment. Map Amount, Merchant and Currency when available. The app does not read Wallet history or install automations itself. Confirm captured payments in Check. Availability depends on supported Wallet transactions and Shortcuts. To test Snap, select Snap in the add menu, choose a receipt photo and verify its recognized amount and merchant before saving. Receipt OCR uses Vision on device.

## Permission and privacy

The reminders introduction has a single Continue action, which invokes the system notification permission alert if not previously decided. Declining does not block onboarding. No analytics or tracking SDK is included. Privacy manifests are included in both the app and widget. Spend Together is not exposed in 1.0.

## Submission configuration

Before submitting, enable GitHub Pages for dantopspin/koppi-legal and verify https://dantopspin.github.io/koppi-legal/privacy.html and https://dantopspin.github.io/koppi-legal/support.html return public HTTPS pages. Enter them in App Store Connect. Native offline Privacy, Terms and Help pages are in Settings. Support contact: Imagine Inc., 3762663087@qq.com. APP_STORE_ID is set to 6842592539 in the app target's Debug and Release build settings; verify the write-review link when the listing is available, and publish the same privacy URL in App Store Connect. Confirm live product pricing and absence of introductory offers in App Store Connect; Products.storekit is for local testing only. Confirm App Privacy disclosures against the release build, including exchange-rate network requests and speech recognition behavior. Verify manifests in an archive.
