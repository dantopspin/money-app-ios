# Koppi (iOS)

Native SwiftUI personal finance app built around one clear daily question: *"How much can I safely spend today?"*
Targets **iOS 18.0+** (iPhone-only, `TARGETED_DEVICE_FAMILY = 1`) with Swift 6, Liquid Glass on iOS 26+, and zero third-party dependencies.

## Run it

1. Open `MoneyApp.xcodeproj` in Xcode 26/27 or later.
2. Under **Signing & Capabilities**, pick your team for both the **MoneyApp** and **MoneyWidgetExtension** targets (`com.dantopspin.moneyapp`).
   - **App Groups** (`group.com.dantopspin.moneyapp`) on both targets for read-only widget snapshots and coordinated quick-add queue requests.
   - Local-first JSON persistence (`money.json` + private `Attachments/` directory); private iCloud personal sync and shared plans are gated off in this release.
3. Run on a physical iPhone for haptics, Face ID, Shortcuts/Wallet automations, and real scroll physics.
4. Run unit & StoreKit integration tests with `⌘U` (`MoneyAppTests`) and `python3 Scripts/design_lint.py` (must report 0 problems).

Purchases work locally from Xcode using `Products.storekit`: monthly (`com.dantopspin.moneyapp.pro.monthly`), annual (`com.dantopspin.moneyapp.pro.yearly`), welcome annual (`pro.annual.welcome`), and non-consumable lifetime (`pro.lifetime`), with no introductory trials. Real prices come from App Store Connect.

The project uses synchronized folders, so new files in `MoneyApp/`, `MoneyWidget/`, `Shared/` or `MoneyAppTests/` are picked up automatically. `Shared/` builds into both the app and the widget.

## Before App Store submission

- Verify all 4 StoreKit products in App Store Connect (`com.dantopspin.moneyapp.pro.monthly`, `com.dantopspin.moneyapp.pro.yearly`, `pro.annual.welcome` in one subscription group, and `pro.lifetime` as a non-consumable).
- Pro gates Apple Pay Auto-Catch, Bank SMS capture, Receipt Snap, and creation of more than two cards; existing cards remain editable and usable after expiration.
- Verify legal links (`LegalLinks.privacy`, `LegalLinks.terms`), App Store Connect privacy disclosures, and physical-device QA (Face ID, Sandbox StoreKit, EN/RU/KK localization, AX1–AX5, Reduce Motion, and VoiceOver).
- Run both Debug and Release builds with zero Swift compiler warnings and zero `Scripts/design_lint.py` problems.

On first launch you go through onboarding. To see the spec's worked example instead, open **Settings** (top-left on Today) and tap **Load the sample month**. It shows a £2,000 plan with £700 spent, rent £550, phone £24 and gym £26, and 13 days left. The daily number is £53.85, and after the £12 lunch the ring shows £41.85.

## Native by default

The feel that the HTML mockups couldn't reach comes from using system components:

| What | How |
| --- | --- |
| Tab bar | System `TabView` with Liquid Glass: Today, History, Plan. Charts opens from Today's header. It shrinks on scroll and gets the vertical bar on iPhone Duo. Its trailing circle is + (`AppTab.add`): it never becomes the selected tab, it opens `AddMenu`, a glass bar that grows up out of it with Type it, Say it and Snap it. Search lives in History (`.searchable` with category and card suggestions). |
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
- **A short first-run tour** of two stops, skippable, shown once. TipKit is configured but no tip is written yet, so the one tip on Today is a fixed card.
- **Main currency** is picked on the first screen.
- **Charts:** from the chart button on Today. Insight tiles with honest thresholds.
- **Settings:** reminders, a Haptics toggle and voice language.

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

A = (L − K − S_before − B_unpaid) ÷ D

K is what Plan's split puts aside before payday (0 unless you drag the handle). It can't exceed what isn't already billed or spent.

The number is fixed at the start of the day. Paying a bill that's due today doesn't lower it. When you go over, the ring turns red and the caption shows tomorrow's new number. The tests cover the worked example, bills paid today and earlier, money in and moves, going over, rounding and the last day.

### Pay cycles

A pay period is a cycle, not a one-off. `CycleRoller` runs when the app opens and when it comes back to the front: if payday has passed it closes the cycle, keeps a summary of it, moves every repeating bill to its next due date with its paid mark cleared, and opens the next cycle. It loops, so a phone left closed across three paydays catches up in one go.

Payday and its rhythm are set in onboarding and can be changed afterwards in Settings › Your plan.

### Where L comes from

L is derived, not typed: the spendable cash the cycle opened with, plus money that has arrived since. So a refund or a side payment mid-cycle raises the daily number instead of only showing on a card, and the next cycle opens with whatever is actually left.

Only cards marked *money you live on* count. A credit card or a savings pot still shows in Cards and in History; it just isn't money to share out. Overdrawn opens the cycle at 0, never below.

Plans saved before this keep the figure that was typed in, and take up the derived one at their first rollover.

A new move is one atomic record with source and destination cards and both actual amounts. It changes both balances, never spending S or income; crossing the spendable boundary changes L. Legacy one-sided records remain unchanged. Dated bank-balance corrections are separate from payments and affect current-cycle L without rewriting opening balances. Unrated obligations reserve the available budget until cached or fresh rates can value them.

### Where the money you can spend is counted from

The top tile of Today's card stack totals the cards marked *money I live on*, not every card. Summing a credit card's debt into "money you have" made that tile show less than the single card beneath it and called a liability spending money. Cards that are tracked rather than lived on still show their balance, captioned so.

Existing cards all count as lived on; nothing changes under anyone silently. The switch is on each card in Settings and in Settings › Your plan.

### If the saved file can't be read

A file that is there and won't open is never treated as a first run. It is moved aside under a dated name, the backup written at the last good load is tried, and failing that the app starts empty and says so. Nothing is overwritten. "Delete all data" leaves nothing behind — not the sample month.

## Invariants

The rules the code relies on but nothing enforced, now written down and tested.

**Checked over every case** (`InvariantTests`; the space is small enough that passing is a proof):
- Onboarding steps form one line: next and back are inverses, and the progress dots count 0–3 across the four setup steps.
- The window shows one sheet, the last one asked for, and Add's zoom source only while Add is up. Every sequence of up to five moves is checked.
- "Opens" counts returns from the background only. Every sequence of up to eight scene changes is checked.
- Days left is never 0 and counts today: every day of 2026, against every payday up to 62 days ahead.

**Checked on random inputs** (`PropertyTests`, seeded so a failure reruns the same way):
- The keypad amount is never negative and never past 12 whole digits.
- Typed digits are the amount, Delete undoes the last digit, and editing opens on the saved amount.
- Export then import keeps every payment's amount, direction and note.
- Daily rounding is within half a minor unit per day.
- Spending today, or paying a bill due today, never changes today's number.
- Putting K aside lowers each day by K ÷ D.
- The split handle stays in range, snaps to a step, and further right never puts less aside.
- Card balances equal a plain sum, and a change shows straight away rather than a cached number.

**Checked across time** (`CycleRolloverTests`; every other suite pins `now` inside one plan window, which is how a frozen number went unnoticed):
- Walking 120 days through four paydays, the daily number is never the whole cycle limit, today always falls inside the plan, and spending still moves the number.
- Repeating bills advance exactly once per cycle and come back unpaid; a bill not yet due is left where it is.
- A cycle opens with the cash that is actually there, income mid-cycle raises it, cards not lived on stay out, and overdrawn opens at 0.
- Each rhythm rolls its own length, "Varies" carries the last cycle's, and a plan with no rhythm saved infers one.

**Checked against damage** (`PersistenceSafetyTests`):
- Truncating the saved file at any point never reads as a first run.
- An unreadable file is kept aside, not overwritten; a good backup is used instead.
- Deleting all data leaves nothing, and files saved before cycles existed still open.

**Counterexamples found and fixed:**
- 999,999,999,999 × 999,999,999,999 on the keypad overflowed `Int`: a wrong amount, and a crash on the next +. Results are now capped.
- A note with a line break (possible from Shortcuts) split its row in two on import. Records now split only outside quotes.
- A quote mid-field (`5" screen`) swallowed the rest of the row on import. A quote now opens a field only at its start.

**Counterexample kept on purpose:** money put aside is checked against what's free only when you set it. Spend more afterwards and the daily number can go below 0 while money is still put aside. That matches the spec (you spent past the plan), and a test pins it so changing it is a decision.

## Deferred for post-1.0

- Private iCloud personal synchronization (disabled at runtime; local backup & restore with SHA-256 verification ships in 1.0).
- Native iPad multi-column layout (`TARGETED_DEVICE_FAMILY = 1` iPhone-only for 1.0).
- Native Apple Pay immediate system confirmation (gated off in Release pending real-world Wallet Transaction automation validation on hardware; silent Check list capture is the default).

## Design lint

Run `python3 Scripts/design_lint.py` before you commit; GitHub runs it on every push. It keeps the code on the design system, and each error says how to fix it. The idea comes from [outtrue](https://github.com/jakubkrehel/outtrue), which does the same for React and Tailwind.

| Rule | Catches | Use instead |
| --- | --- | --- |
| `no-raw-colors` | `Color(red:)`, `.red`, `UIColor` | `Palette` / `Card.Tint` |
| `no-raw-animation` | `.spring(`, `.easeIn…`, default `withAnimation {}` | Motion tokens |
| `no-raw-haptics` | `.sensoryFeedback(` | `.haptic(_:trigger:)`, which follows the Haptics setting |
| `no-raw-font-sizes` | `.system(size:)`, `.custom(` | Typography tokens (they scale with Dynamic Type) |
| `no-raw-radii` | `cornerRadius: 12` | `Metrics.*Radius` |
| `no-deprecated` | `foregroundColor`, `NavigationView`, `tabItem`, GCD… | modern API |
| `no-tap-gesture-buttons` | `.onTapGesture {` | `Button` |
| `icon-button-label` | a Button whose label is only an Image | a titled button or `.accessibilityLabel` |

`python3 Scripts/design_lint.py --list` prints the rules. To allow one line, end it with `// design-lint: ignore` and say why.

## Motion rules

The rules live in `DesignSystem/Motion.swift`; use its tokens and never a raw spring.

- **Frequency decides motion.** Typing an amount, picking a category and stepping chart periods change instantly. The 0.97 press scale and the haptic are the feedback. Live dictation shows words as they arrive, without animating them.
- **Every animation stays under 300 ms:** press 0.15 s, small changes 0.22 s, things appearing 0.3 s, card follow-through 0.35 s. Only the once-per-install onboarding reveals take 0.7 s.
- **Springs only, never ease-in.** They start fast like a strong ease-out and keep their speed when you interrupt them. There are no keyframes.
- **Nothing grows from zero.** Elements enter at 0.95–0.98 scale with an 8 pt rise (`.appRise`). State swaps ("can spend" ↔ "over") use a blurred crossfade.
- **Animate the thing that changed, not the container.** No list or chart re-animates as a whole.
- **Reduce Motion:** numbers crossfade instead of rolling, presses dim instead of scaling, and onboarding steps fade instead of sliding. Pointer hover (iPad) uses `hoverEffect`, which never sticks on touch.
- **Check everything** with Simulator → Debug → Slow Animations, then look again the next day.
- **SF Symbol effects only where they do a job:**
  - Live status: the waveform moves while listening, the receipt symbol pulses while reading, and the sync and rates arrows turn while working.
  - Confirmation: ticks draw themselves in on "Building your plan" and when the Check list is cleared.
  - A count changing: the Check list tray bounces.

  Frequent taps get none. Symbol effects follow Reduce Motion automatically.

## Pill geometry

Custom pills (category chips, the card picker, badges, the widget's Add button) use `Shared/PillLabel.swift` instead of equal padding:

- **Icon end:** the icon is a square one line high, with the vertical padding on all four sides of it, so it sits concentric with the rounded end.
- **Text end:** the base padding plus r · (1 − π/4), about 21% of the radius, to make up for the space the rounding takes.
- **Icon–text gap:** max(py, px − (line height − cap height) / 2), measured to the letters rather than the line box.

Line and cap heights are measured from the fonts (Medeo Sans 1.3 and 0.71; SF Pro 1.193 and 0.705) and scale with Dynamic Type. Leading and trailing flip for right-to-left languages. System controls (bordered "Mark paid", Liquid Glass buttons) keep Apple's own geometry, and centred labels need no correction.

## Shared plans, rates, widget and purchases

| Feature | How it works |
| --- | --- |
| **Shared plans** | Plan → Spend together → Invite someone. This uses iCloud zone sharing, so there's no server of ours and no sign-up. Everyone sees the same daily number, and each payment shows who added it. The owner's limit and dates apply to everyone. It syncs when the app opens, after every change, and on Sync now. Your cards stay private. |
| **Exchange rates** | Daily rates for every currency (KZT and UZS included) from open.er-api.com, cached for offline use. A card in another currency is typed in its own currency and fixed in the plan currency at that day's rate. Without rates, the payment waits and Today says so; it's never counted 1:1. |
| **Widget** | Home Screen (small, medium) and Lock Screen (circular, rectangular, inline). It shows the bill-aware number and switches to tomorrow's number at midnight without opening the app. The medium widget has an "Add payment" button. |
| **Reminders** | Local notifications, no server. The evening before each unpaid bill, the next morning's number (quiet: no sound). Rebuilt whenever the data changes, so they're never stale. Settings → Reminders, which the system's Settings also links to. |
| **Quick actions** | Touch and hold the app icon: Add a payment, Say payments, Check list. Hidden until onboarding is done. |
| **Cards** | Tap a card on Today to open your cards as a Wallet-style stack. Tap one and it rises to the top: the cards above tuck behind it, the cards below drop away, and its payments slide up underneath. Built with `visualEffect` offsets, so nothing re-lays out mid-animation. With Reduce Motion on, the other cards fade instead. Adapted from Balaji Venkatesh's Apple Wallet animation. |
| **History week strip** | A week of days pinned above History: swipe back through weeks, tap a day to jump to it. Dots mark days with spending; future days are dimmed. Hidden while searching or filtering. Adapted from Balaji Venkatesh's horizontal calendar, without its endless-scroll trick: weeks run from your first payment to this week. |
| **Pull to refresh** | On Today: fresh exchange rates and the shared plan, with the system refresh control. |
| **Card zoom** | The tapped card grows into the Wallet with the system zoom transition (`matchedTransitionSource` + `.navigationTransition(.zoom)`), the native version of the App Store card effect. Swipe down or back to shrink it home. |
| **Ratings** | The system review sheet, only when a saved payment's Undo has just closed, after 5 active days and 10 payments, once per version and 120 days apart. Never during onboarding, and no "Enjoying the app?" pre-prompt. |
| **Date range** | History's calendar button opens a small popover (zooming out of the button, a popover on iPhone too): Last 7 days, This month, Last month, Last 3 months, or any From–To. The title's subtitle then shows the range and what went out in it. |
| **Notices** | If pull to refresh can't update rates or sync the shared plan, the bottom accessory says so with Try again, and VoiceOver reads it. Background retries stay silent. |
| **Pro plans** | Settings → See Pro plans uses a shared three-tier StoreKit paywall with billed prices, renewal terms, Restore, Terms and Privacy. |
| **Welcome sheets** | `FeatureIntroSheet`: Apple's "Welcome to…" layout (icon, title, three points, privacy note, Continue), revealed in order with a short rise. Shown once after joining a shared plan ("Welcome to Alex's plan"); reuse it for What's new from 1.1. Adapted from Balaji Venkatesh's Apple-style onboarding. |
| **Undo** | Saves and deletes both show Undo in the tab bar for a few seconds. Shaking the phone also works ("Undo Delete Coffee"). An undone delete marks its bill paid again. |
| **Purchases** | StoreKit 2. Prices and verified entitlements come from the App Store. It handles Restore, Manage subscription, Ask to Buy and renewals, and shows the renewal terms App Review asks for. |

## Accessibility

- VoiceOver reads a payment as "Coffee, spent £4.50". Card, time and who added it are under More Content.
- After a save or delete, VoiceOver says how much is left today.
- On Today, Magic Tap (two-finger double-tap) opens Add payment.
- In the card carousel, swipe up or down to move between cards.
- Voice Control understands "Profile", "Inbox" and "Microphone" for the toolbar icons.
- At accessibility text sizes, payment rows and day headers stack instead of truncating.
- Decimal pads have a Done button, because they have no return key.
- Every text colour passes 4.5:1 on the page, on cards, on bone and on lavender, in light and dark. With Increase Contrast on, text colours reach 7:1 and hairlines and the ring 3:1. `ContrastTests` resolves each colour through the compiled asset catalog and fails the build otherwise — it was claimed for a while when three colours sat at 4.0.
- Light and dark follow the system setting by default, and Settings › Appearance can pin either.

## Not adopted

Samples reviewed and left out, so nobody re-adds them:

- **Custom tab bars** (iOS 26 recreation, X-style, Instagram-style, prominent-button). Each hides the system tab bar and redraws it, several by reaching into `UISegmentedControl`'s private subviews. The system `TabView` already gives Liquid Glass, drag between tabs, the search tab, minimise on scroll, VoiceOver, Dynamic Type and iPhone Duo's side bar. The HIG code audit flags hand-built bars.
- **Kavsoft folder (Nov 2026).** Taken: the App Store zoom idea (as the system transition), the rating helper (rewritten to the HIG: no custom pre-alert), the notification priming sample (examples now arrive like banners; the button opens Settings if notifications were refused, and says Continue if they're already on), and on a second, line-by-line pass: CustomMenu's popover technique (History's date range), MinimalPaywallView's `SubscriptionStoreView` (Settings → See Pro plans), LGToasts' idea (failure notices in the bottom accessory) and ToolBarCustomizations' `navigationSubtitle` (payday on Today, range total on History). Left out:
  - Tab and bottom bars (AnimatedTabBar, CXTabBar, FXTabbar, CustomGlassTabBar, CustomBottomBar, MorphingTabBarEffect, SafariBottomBar): they read `UITabBar`'s private subviews or replace the system bar.
  - Toast overlays (LGToasts' view itself, DynamicIslandToast, MToasts): notices reuse the bottom accessory instead of a second floating layer; the island toast uses extra windows and island guesses; MToasts is macOS.
  - Custom menus (GlassMenuEffect, PinterestMenu, MView): system `Menu` and context menus already get Liquid Glass, VoiceOver and keyboard support.
  - Headers and toolbars (TelegramHeader, ScrollToolBarEffect, StickyHeaderList, ThreadsDismiss, RSSheet): the system bars, section headers, sheets and swipe-back cover them.
  - Onboarding and coach marks (iOSStyleOnBoarding, macOnBoarding, LPOnBoarding, XcodeOnBoarding, User-Tutorial-Screen, HView, PermissionAnimation, CompactNotificationView): the questionnaire onboarding does this job. The two-stop tour is as far as covering the app goes.
  - Splash screen: the HIG says a launch screen isn't for branding.
  - Theme picker (ATPicker): Settings › Appearance is a plain segmented control and needs no component.
  - PayWallEffect: a spinning 3D ring of symbols on a looping linear animation; decoration, and the HIG warns against mistaking that for delight.
  - iOSStyleOnBoarding: a "What's new" tour of screenshots. Worth it once there's a 1.1 to show; there's nothing new in 1.0. For text-only news, `FeatureIntroSheet` already covers it.
  - TickPickerView: a ruler dial. Typing an amount is faster and exact.
  - Version check: the App Store updates apps automatically; a "please update" prompt is noise.
  - Login, QR scanner, recorder, glass segmented control, tick picker, notes keyboard bar: no accounts, nothing to scan, Voice has its own mic, and the system segmented picker, keypad and keyboard Done already cover the rest.
- **Gooey Dynamic Island pull-to-refresh.** It finds the `UIScrollView` by walking superviews, guesses the island from safe-area numbers and needs a Metal shader. It breaks on devices without an island and on iPhone Duo. The system refresh control is used instead.

## Licences

Medeo Sans is under the SIL Open Font License 1.1. See `LICENSES/MedeoSans-OFL.txt`.
