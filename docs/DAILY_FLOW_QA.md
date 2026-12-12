# Daily flow verification

Run DailyFlowTests, FinancialCorrectnessTests, CycleRolloverTests, ManualCategorySelectionTests and SpendingPreviewTests in the native MoneyApp scheme. Use synthetic accounts and a test backup.

## Compact iPhone, English, Russian and Kazakh

1. Record a $300 Pay on a second spendable USD account, $20 Gift, $5 Refund and $90 on a tracked business account. Cross payday. Expect $300 on the second account. Verify editing opens a fresh transaction, cancellation adds nothing, and confirming once removes the suggestion. A second eligible Pay in the previous period or a scheduled Pay this period suppresses the shortcut.
2. Use two adjacent seven-day periods with $8 then $6 in expenses. Expect $2 less. Try a shorter period and an unresolved foreign expense. Expect no comparison. Older archives without rate status are excluded. Check that the Plan button opens bills and reserve controls without moving money. The previous period is a snapshot taken at rollover.
3. Record Café Moon on a second account, then Café Moon Gifts. Enter cafe moon. Verify the exact merchant wins and the account changes only after tapping. Change category manually. Confirm completion keeps the category and amount. Try a different currency and confirm the account stays put. Search for Кофйеня after recording Кофейня. No suggestion should reveal history under masking.
4. Run VoiceOver, large text and Reduce Motion. Check focus and keyboard reachability in Add, hide and reveal balances on Today, and check masking in History. Check the Plan tab after opening a deeper Plan screen.
5. Profile a Release build with Instruments on a physical iPhone. Compare first note keystroke, empty History search, repeated Today redraws and return after several missed cycles. Use the same ledger and device for both builds. Distinguish time in SwiftUI layout from ranking and ledger work.
