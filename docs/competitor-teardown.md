# Competitor teardown: Traty and Qalta (screen recordings, 29 Nov 2026)

## What they do well

**Traty**
- The first screen asks for language and currency.
- Cards sit in a deck, and the Add sheet has a calculator keypad.
- The Analytics tab has a limit donut and "Left for today".

**Qalta**
- Voice is the first thing it offers, with a "What can you say?" sheet of examples.
- It scans receipts and has an Apple Pay automation.
- It has an insights grid, period steppers and CSV import.

## Where they fall down

| Problem | Seen in | What we do instead |
| --- | --- | --- |
| A tutorial of 8 coach-mark overlays, each with Skip | Traty, 0:08–1:00 | A two-stop tour, skippable, shown once, after onboarding has already explained the number. Shorter, not different in kind. |
| Expenses figure under the card clipped ("5 200" cut by the segment control) | Traty, 0:56+ | Amounts shrink to fit and are never clipped. |
| "$250,0..." truncated in insight tiles | Qalta, 1:40 | Tiles scale the number down; there is no ellipsis. |
| "100% weekend spending" after one payment | Qalta, 1:40 | Biggest day and weekend share wait for 7 days and 10 payments. Before that, a "More soon" tile shows progress. |
| "Left for today" = limit ÷ days, so it ignores bills | Traty, 0:58 | Bills are counted before they're due (A = (L − S − B) ÷ D), so the number is safe to spend. |
| Must sign in with Apple or Google before using it | Qalta, 0:46 | No account needed. |
| Stats with citations shown before the app gives you anything | Qalta, 0:14–0:28 | The person's own daily number, worked out from their answers. |
| Voice failed with "Voice input unavailable. Please try again." | Qalta, 1:08 | The same sentence can be typed into the same parser, and the error message suggests typing it. |
| "Ask ChatGPT" sends you out of the app | Qalta, 1:38 | Siri answers "How much can I spend today?" in the app. |
| Defaults to "Uncategorized" | Both | "What for" is guessed from the note and from past payments. |

## What we added to beat them

1. **Calculator keypad (+ − × ÷).** It shows the sum above the live result, never goes below zero, and lets yen be multiplied by decimals. Covered by tests.
2. **Say it.** It uses on-device speech, and the mic level animates. "Coffee 4.50, taxi 12 and Netflix 10.99 every month" becomes 3 cards to check, and repeating items also become bills. Typing the same sentence works too. Covered by tests.
3. **Snap it.** The camera or a photo is read on the phone with Vision. The parser finds the shop and the TOTAL line and skips subtotal and VAT. When it isn't sure, the amount is orange with "Check this". Covered by tests.
4. **Siri and Shortcuts.**
   - "How much can I spend today", "Log a payment" (it understands whole sentences).
   - "Catch an Apple Pay payment" for the Wallet transaction automation. Caught payments land in the Check list and are flagged when they may be a copy.
5. **A two-stop tour** rather than eight. Honest note: this is the same pattern, cut down. TipKit is configured and no tip is written yet.
6. **First screen.** Pick your main currency: the region's own first, then common ones, then all ISO currencies.
7. **Insight tiles.** Daily average (over tracked days), biggest buy, biggest day and weekend share, with thresholds.
8. **Settings.** Theme (System / Light / Dark) and a Haptics toggle that every haptic respects.

## Round 2: the remaining gaps closed

| Gap | They have | We now have |
| --- | --- | --- |
| Creating cards | Traty: 6 coach marks (name, colour, icon, balance) | One screen where the card updates live as you type. 8 colours. Long-press a card for Edit or New, or use the dashed "New card" tile at the end of the stack or "New card" in the Add sheet's card menu. |
| Debts | Traty and Qalta: "Owed to me" / "I owe" | Plan → Debts: two-way switch, due dates, overdue in amber, swipe for "Paid back". Never changes the daily number (covered by a test). |
| Net worth | Traty: manual snapshot each month | Plan → Your total: cards + things you own + owed to you − you owe. Updates on its own, with no snapshots to remember. |
| Import | Traty and Qalta: beta | Bank and app CSVs: comma, semicolon or tab; signed amounts or paid in/out; English and Russian headers; the whole file decides between US and UK dates; copies are skipped. Also reachable from empty History. Covered by tests. |
| Export | Traty and Qalta: CSV | Settings → Your data → Export. Opens in Numbers or Excel and reads back through our importer (round-trip test). |
| Charts period | Qalta: ‹ This month › | ‹ › steps through earlier periods. "8% less than the period before" appears only once there's enough data. |
| Voice language | Qalta: forced in onboarding | It defaults to the phone's language. Settings → Voice language lets you change it. |

## Round 3: the last four gaps closed

| Gap | They have | We now have |
| --- | --- | --- |
| Shared budgets | Qalta "Space", Traty shared accounts (need their account system) | iCloud sharing with no sign-up. Invite through Messages or Mail. Everyone sees the same daily number, and each payment shows who added it. |
| Exchange rates | Qalta "live rates", Traty per-account currency | Every currency, cached offline. Each payment keeps its own rate, and nothing is counted 1:1 while rates are missing. |
| Widget | Traty | Home Screen and Lock Screen. It shows the bill-aware number and rolls over at midnight. |
| Real prices | Both, through the App Store | StoreKit 2: local prices, trial eligibility, Restore and Manage, and the App Review terms. |

## Still behind (next)

- Goals (savings targets). v1.2.
- Backup of your own data to iCloud. Only shared plans use iCloud so far.
