# Financial release gates

- Transfers: temporarily disable new one-sided moves. Existing move records remain intact. Before enabling, implement an atomic source/destination record with both amounts, versioned migration, edit/delete/undo, export, shared-plan policy and spendable-account boundary tests. Do not infer missing destinations for legacy moves.
- Recurring bills: historical deletion must not clear the current occurrence. Full occurrence model still needs stable occurrence IDs, schedule anchors, overdue handling, advance/skip/pay semantics and migration tests.
- Persistence: verify interrupted writes, deletion, protected-file access and recovery on a real device.
- CloudKit: validate partial failures, token durability, conflicts and account changes on two devices. A failed record download must not advance the token.
- Integration: reconcile older PRs #7 and #8 against current main rather than blindly merging overlapping patches. Require build/test and design lint on the final combined revision.
