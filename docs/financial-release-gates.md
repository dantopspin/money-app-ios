# Financial release gates

- Transfers: atomic two-sided records carry source and destination amounts, with legacy one-sided records preserved. Verify edit/delete/undo, export and spendable-boundary accounting; moves never enter S. Balance corrections are dated, separate from payments, and affect L only on spendable cards. Unknown FX obligations hold available funds until valued. Verify persisted payday prompts and exact-amount bill linking with undo.
- Recurring bills: historical deletion must not clear the current occurrence. Full occurrence model still needs stable occurrence IDs, schedule anchors, overdue handling, advance/skip/pay semantics and migration tests.
- Persistence: verify interrupted writes, deletion, protected-file access and recovery on a real device.
- CloudKit: validate partial failures, token durability, conflicts and account changes on two devices. A failed record download must not advance the token.
- Integration: reconcile older PRs #7 and #8 against current main rather than blindly merging overlapping patches. Require build/test and design lint on the final combined revision.
