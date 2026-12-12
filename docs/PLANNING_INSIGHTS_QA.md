# Planning and insights verification

Use fictional accounts on the MoneyApp scheme. Run PlanningInsightsTests, SubscriptionPriceChangeTests, RecurringSuggestionsTests, SpendingPreviewTests, PerformanceCacheTests and StoreKitProIntegrationTests. Test English, Russian and Kazakh on compact iOS 18 layouts, larger text, VoiceOver, hidden balances and Reduce Motion.

## Subscriptions

- Enter three matching monthly expenses on 1 January, 1 February and 3 March 2025. Use $12.99 twice and $15.99 once. Check for 1 April, the last amount, and an explanation of the earlier amount. Check again after a fourth charge at $15.99.
- The detector requires three entries in 280 days, a matching normalized merchant, category and currency, and consistent timing. Allow up to 10% variation or one stable price change up to 30%. Dates are estimates. Verify declining a suggestion saves nothing.
- Create two active series with the same name, interval and price. Expect both flagged for review. Check that cancelling one stays an explicit user action. A linked monthly renewal rising by $3 should show an estimated $36 annual increase.

## Spending preview

Start with seven days and $700 after bills. Enter $20 for a purchase, $50 extra savings, three extra days and a $50 unpaid bill due on the original planning date. Expect $40 left today, $580 left after commitments and $64.44 tomorrow. Reset the extra assumptions and confirm the purchase input stays. Closing the sheet must leave the ledger unchanged.

The delay is capped at 14 calendar days. It extends the current plan without assumed income. The projection holds the existing spending pace constant. Test a weekly payment with the second occurrence exactly on the extended boundary. Only the first is reserved. Test a missing foreign rate and a decimal comma.

## Recaps

Compare two equal windows with at least three transactions in a category in both. A drop from $30 to $22.50 should show a $7.50 decrease. Check that missing rates suppress the comparison. In the 30-day view compare daily averages with and without spending on weekends, including a daylight-saving transition. The bill ratio uses linked bill payments and entries categorized as Pay. Verify gifts and refunds do not increase the denominator.

## Membership

Check a free account with three grocery entries and one with six ordinary expenses without attachments. Verify the suggestion describes the feature and opens the matching Pro screen only on tap. Test both exit controls, cancellation, pending transactions, successful purchase, restore and expiry. Dismissing without purchasing pauses recap suggestions for 14 days. Check that hiding survives relaunch and can be reversed under Membership. Confirm no promotional card during masking, overspending, unresolved amounts, pending review or shared editing. With both lifetime and subscription access, verify Apple subscription management remains available.

No conversion tracking is added. Measure outcomes separately using consented usability sessions or App Store Connect aggregate reports.
