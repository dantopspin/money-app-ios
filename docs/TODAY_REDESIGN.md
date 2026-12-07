# Today redesign: build spec

Source of truth for the look: the "Today screen redesign" canvas, artboard **Original · Today is a card**.
Follow `CLAUDE.md` throughout: colours from `Palette`, type from `Typography`, radii and spacing from `Metrics`, motion from `Motion.swift`, haptics through `.haptic`, Buttons rather than tap gestures. `python3 Scripts/design_lint.py` must report 0 problems.

## Screen, top to bottom

1. **Toolbar.** No change except the eye (hide amounts) button, which leaves the toolbar. Leading: Settings. Trailing: Charts and Check list (with badge).
2. **Date line.** `Saturday, 5 December`. No "days to payday" here: it moves onto the Today card.
3. **Card stack** (`TodayCardStack`). The front card is a new **Today card**. Your real cards sit behind it as Wallet strips. Fan-out on pull, raise on tap and the zoom into the card editor all stay.
4. **Log again.** A header, then a horizontal row of chips that each re-log a recent payment in one tap.
5. **Due before payday.** Bills in a 2-column grid of tiles, each with its own Mark paid button.

`TodayPaymentsSection`, `TipCard` and the two "waiting for a rate" notices are not on the default screen. Keep the notices, but show them one at a time in the slot under the stack, with rates first, then payday, then cycle summary, then setup.

## Today card

- Fill `Palette.violetText`, radius 24, padding 20/22, height 220 (36 pt less in total than the first mockup).
- Row 1: `Today` (rowValue, white) on the left. On the right, a capsule `27 days to payday` (caption, white at 16% fill).
- Amount: `TodayAmountView`'s amount on violet, 64 pt, white whole part, `#C9C2FF` symbol and decimals. The once-per-open roll is kept.
- `left to spend today` (rowDetail).
- Bottom: a 6 pt white bar on a white-22% track, then `$4.50 spent` on the left and `$637.37 a day` on the right.
- Over budget: switch the fill to `Palette.over`, the label to `You're over today`, and the bottom line to `Tomorrow you can spend …` (copy from `AllowanceCaption`).
- Shadow: violet at 35% in Light Mode, **12% in Dark Mode**. Add both values to `Palette`/`Metrics`; don't hard-code them.
- VoiceOver: one element, keeping `TodayAmountView`'s existing label.

## Guardrails

### 1. Stack rule: hide the aggregate with one card

The aggregate card ("To spend") shows only when the user has **2 or more spendable cards**.

- 1 spendable card: the stack is that card's strip, then the Today card. This is exactly the canvas.
- 2+ spendable cards: the strips go `To spend` (aggregate), then each card, then Today in front.
- Implement this in `MoneyStore.cardSummaries`: prepend `all` only when `cards.count(where: \.isSpendable) >= 2`. `TodayCardStack.hasAggregate` already reads `cards.first?.id == .all`, so the layout follows.
- If a filter or `raisedCard` is `.all` while the aggregate is hidden, reset it to `nil`. The `onChange(of: store.cards.map(\.id))` in `TodayView` is the place for this.
- Tests: 0, 1, 2 and 3 spendable cards, plus 1 spendable card with 1 tracked card (aggregate hidden in that case).

### 2. Log again: one tap must be safe

- **Items:** the 3 most frequent distinct `(note, amount, category)` spending payments from the last 30 days in the target card's currency, most frequent first, with ties broken by most recent (`QuickLogRanking`). The card isn't part of the key: the header's card picker decides where a pill logs. Hide the whole section when there are none.
- **Tap:** log a copy dated now, through the existing `store.duplicate(_:)`.
- **Haptic:** `.haptic(.impact(weight: .light), trigger: loggedCount)` on the row, and nothing extra on top of the save's own feedback.
- **Undo:** use the existing `UndoAccessory` in the tab bar accessory. It already floats above the tab bar, so don't build a second toast.
  - Add `UndoableChange.quickLogged(Payment)` so the message reads `Logged Coffee $4.50`. Its undo behaves like `.saved`.
  - Add `Metrics.quickLogUndoWindow = .seconds(4)` and give `offerUndo(_:window:)` a window parameter that defaults to `Metrics.undoWindow`. Other saves keep their 5 s window.
- **Accidental taps while swiping:** the row is a `ScrollView(.horizontal)` and each chip is a `Button`. The system already cancels a button press once a drag starts, so don't add a gesture.
- **Chip:** 44 pt tall, capsule, `Palette.paper`, a 32 pt icon circle, the name (rowDetail medium) and the amount (rowDetail semibold, `Palette.iron`).
- **Accessibility:** label `Log Coffee, $4.50, to Bank of America again`. The undo announcement comes from `UndoAccessory`.

### 3. Narrow screens and RU/KK

The app ships `en`, `ru` and `kk` (`Localizable.xcstrings`).

- **Log again header:** wrap it in `ViewThatFits(in: .horizontal)`. First choice is one line (`Log again` on the left, subtitle on the right). The fallback is a `VStack` with the subtitle under the title. Test on iPhone SE (375 pt) in RU and KK, and at AX sizes.
- **Bill tile button:** use a compact verb, `Paid` (ru `Оплачено`, kk `Төленді`). Add `lineLimit(1)` and `minimumScaleFactor(0.85)` as a backstop; never wrap. VoiceOver keeps the full action: `accessibilityLabel("Mark Rent paid")`.
- **Bill grid:** at accessibility text sizes, and when a tile is narrower than 150 pt, fall back to one column. Use `ViewThatFits` or `dynamicTypeSize.isAccessibilitySize`.
- **New strings:** add every new string to the catalog with ru and kk values: `Log again`, `One tap, saved to %@`, `Logged %@ %@`, `Paid`, `left to spend today`, `%lld days to payday`, `Due before payday`. "Mark paid" currently has no ru or kk entry either.

## Bottom clearance

- `MainTabView` provides `tabBarClearance` from the measured bar height plus 12 pt (zero when Settings is shown). Today applies it via `.contentMargins(.bottom, tabBarClearance, for: .scrollContent)` and `.contentMargins(.bottom, tabBarClearance, for: .scrollIndicators)`. History and Plan use the same environment value. Do not add fixed bottom safe-area padding.
- On a 402×874 screen with one card, the bill tiles end about 31 pt above the tab bar without scrolling. Keep that true when changing the card height.

## Done when

- `design_lint.py` reports 0 problems, and the existing `InvariantTests`, `PropertyTests` and `ContrastTests` pass.
- New tests cover the stack rule (above) and the Log again ranking (ties, the 30-day cutoff, transfers excluded).
- Manual check on device: iPhone SE in RU and KK, AX5, Dark Mode, Reduce Motion, VoiceOver through the stack, Log again and Undo.
- Not touched: `TrialStep.swift`, `SubscriptionTerms.swift`, `ProPlansView.swift`, `PurchaseManager.swift`.
