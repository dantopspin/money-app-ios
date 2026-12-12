# Plan recovery release checks

Use fictional accounts only. Run PlanBehaviorTests, EntitlementGatingTests and StoreKitProIntegrationTests in the MoneyApp scheme on macOS. The local Products.storekit configuration exercises simulated transactions. Validate production identifiers, storefront prices, renewal disclosures, restore and revocation separately in the sandbox and TestFlight.

## Expected balances

Start with $1,000 on a spendable account, a separate tracked account at zero, ten days left, no bills or reserve. Each row starts fresh.

| Scenario | Previous after-bills pool | Expected pool | Expected left today |
| --- | ---: | ---: | ---: |
| $100 tracked charge and full payoff | $800 | $900 | $0 |
| $100 tracked charge and half payoff | $850 | $900 | $0 |
| Pay $100 of pre-existing debt | $900 | $900 | $90 |
| Three days later correct to $900, then import that missing $100 as already included | $800 | $900 | $128.57 |

Only the portion of tracked debt created by this cycle’s charges can offset a repayment. The app infers this from a negative tracked balance. Repayments cover previous debt first. A transfer exceeding the outstanding debt still reduces available funds. Recheck mixed debt, same-time entries, edited transfers and currency rounding. There is no new snapshot schema. Calculations for existing records can change when the plan is recomputed.

## Device checks

- Compare Today, the widget and History after restart, rollover, undo and encrypted backup restore. A payoff stays a transfer. Confirm the original expense appears once.
- Try a partial overlap, a genuine additional purchase and a skipped row. Confirm the residual correction and repeat the file. Replacement requires the account and frozen correction to be in the plan currency. A fully replaced adjustment with a note retains a zero-value receipt. Save a test backup before exercising this path.
- Verify review cancellation leaves the account untouched. Change the ledger from a widget with the sheet open and confirm stale data cannot overwrite the new balance. Check the seven-day pause and independent acknowledgements for two accounts. Try masking, shared editing and read-only mode.
- At compact width and large type, check English, Russian and Kazakh with VoiceOver. Try cash, two accounts, tracked-only funds, a variable date, no bills, and a setup import. No bills expires at the next cycle.
- Open Pro with loaded, missing and offline prices. Check both exits directly return to the initiating feature. Open the annual offer explicitly. Cancel a purchase and retry. Confirm a pending transaction never grants access and an active subscription restores. Try hiding recap tips and reopening the app.
