# Koppi — Design Composition & Interaction Architecture

This document defines the composition, layout, interaction, and visual density rules that keep Koppi feeling like one calm, native iOS personal finance application.

It complements `docs/MOTION.md` and the protected design-system tokens (`Palette.swift`, `Metrics.swift`, `Typography.swift`, `Motion.swift`, `PressableButtonStyle.swift`).

---

## 1. Financial Information Hierarchy (D01, D02)

- **Today** leads with one question: *how much can I safely spend today?*
  1. Date line + balance-masking control.
  2. `TodayCardStack` (daily allowance front card + spendable/tracked account cards).
  3. Conditional action prompts (`paydayPrompt`, `QuickLogSection`, `CycleSummaryCard`, `SetupGuideCard`).
  4. `BillsDueSection` (collapses completely when zero unpaid bills remain in the cycle).
  5. `TodayPaymentsSection` (today's recorded transactions).
- **Plan** prioritizes financial horizon and obligations:
  1. Payday countdown + `Edit plan` action.
  2. `Your total` (Net Worth summary card).
  3. Six-tile planning hub (`Savings goals`, `Subscriptions`, `Upcoming bills`, `Recurring income`, `Debts`, `Category limits`).
  4. `Bills before payday` with quick `+ Bill` creation.
- **History** leads with search, filter chips, optional interpreted natural-language conditions, and the `WeekStrip` pinned via `.koppiSafeAreaBar(edge: .top)`, followed by chronological `DaySection` groups.

---

## 2. Adaptive-Layout-First Financial Readability (D03, D08)

Authoritative monetary amounts must remain legible across narrow iPhones, Dynamic Type `AX1–AX5`, and high-denomination currencies (`£1,250.00`, `1 250 000 ₸`, `¥1,500,000`, `₩1,500,000`, `Rp 15.000.000`).

- **Stack before shrinking**: At accessibility text sizes (and narrow horizontal containers), switch row layouts from `HStackLayout` to `VStackLayout` via `AnyLayout` so titles and amounts each get full width.
- **Monospaced single-line amounts**: Apply `.monospacedDigit()`, `.lineLimit(1)`, and `.layoutPriority(1)` to row/card monetary figures, reserving `.minimumScaleFactor(0.7–0.75)` only as a last-resort safeguard against clipping.
- **Content-aware bill layouts**:
  - **0 outstanding bills**: Collapse the entire `Due before payday` section (heading, grid, and section spacing) smoothly.
  - **1 outstanding bill** (non-AX): Use a compact full-width horizontal card rather than a half-empty two-column grid.
  - **2+ outstanding bills**: Use a balanced two-column grid (single column at `AX1–AX5`).

---

## 3. Shared Transaction & Bill Interaction Contract (D04, D05, D11, D12)

- **Single transaction row contract (`HistoryRow` + `PaymentRow`)**: Both `HistoryView` and `TodayPaymentsSection` share tap-to-edit, swipe-to-delete, swipe-to-copy, long-press context menu (Edit, Copy, Save/Edit favorite, Delete), and medium impact haptic on confirmed deletion.
- **Permission parity**: `MoneyStore.canDeletePayment(_:)` (`!isWriteBlocked && payment.addedBy == nil`) is the single source of truth shared by UI affordances and `MoneyStore.delete(_:)`. Shared-plan partner payments never expose a no-op Delete affordance.
- **Bill completion choreography**: Marking a bill paid commits immediately to `MoneyStore` (never delaying financial writes for animation), triggers a single confirmed `.haptic(.success, trigger:)` on both Today (`BillTile`) and Plan (`PlanBillRow`), shows a brief green `"Paid ✓"` state (`180 ms`, `150 ms` under Reduce Motion), and dismisses smoothly with `.appSmooth` (`300 ms`) — collapsing the section when the final bill completes and restoring on Undo.
- **Press feedback**: Eligible custom cards/tiles inside `ScrollView` (e.g., `PlanView` hub tiles and Net Worth card, action pills) use `.buttonStyle(.pressableAction)` (`0.96` scale, `.appPress`). Native `List` rows retain native system highlight.

---

## 4. Unified Native Scrolling Contract

Every vertical scroll surface keeps its native SwiftUI primitive (`ScrollView`, `List`, or `Form`) and native OS physics while adopting `.koppiScrollSurface(_:reservesTabBarClearance:)` from `TabBarScrollClearance.swift`:

| Surface | Primitive | Soft Top | Soft Bottom | Tab-Bar Clearance |
|---|---|---|---|---|
| `.dashboard` | `ScrollView` | Yes | Yes | Content + Indicators |
| `.collectionList` | `List` (behind `AppTabBar`) | Yes | Yes | Indicators + `TabBarPushedListClearance()` |
| `.detailList` | `List` / `Form` / `ScrollView` (Settings) | Yes | No | None (`0`) |
| `.modalForm(bounceBasedOnSize:)` | `Form` / `ScrollView` (Sheets) | Yes | No | None (`0`) |

All programmatic scrolls (`scrollPosition.scrollTo`, `proxy.scrollTo`) must respect `@Environment(\.accessibilityReduceMotion)` (`withAnimation(reduceMotion ? nil : .appSmooth)` or `.appSnappy`).

---

## 5. Contextual Empty States, Headings & Geometry (D06, D07, D09)

- **Empty states by context**:
  - *Full-screen / primary list empty*: `AppEmptyState` with icon, concise title/description, and a 44pt CTA when actionable.
  - *Subsection card empty* (e.g. `TodayPaymentsSection`, `PlanView` bills card): Compact inline presentation inside `GroupedCard` / `Palette.paper` so surrounding sections stay calm and proportional.
  - *Search / filter empty*: Clear "No matching payments" with one-tap `Clear filters`.
  - *Unavailable / error / recovery*: Explicit actionable recovery without fabricating zero balances.
- **Heading semantics**: Dashboard sections use `SectionHeader` (`.font(.sectionTitle)` + `.accessibilityAddTraits(.isHeader)`). Settings sections use `SettingsHeader`. Native `List` section headers remain native where appropriate.
- **Justified geometry**: Preserve established `Metrics.cardRadius`, `Metrics.iconTileRadius`, `Metrics.chipRadius`, and capsule action buttons; never flatten component-specific radii mechanically.
