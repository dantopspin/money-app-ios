# Personal iCloud sync — staged design

Status: foundation only. No CloudKit calls, UI promises, uploads, or changes to saved financial data in this PR.

## Boundaries
Use a separate private CloudKit record zone (proposed name PersonalLedger) in the existing container. Never share this zone. Keep the local snapshot and SnapshotWriter as the durable offline source. Do not enable SharedPlanService as part of personal sync. Device-only biometrics, notification permission, local capture setup, and StoreKit state do not sync.

## Before enabling
Reconcile pending savings/subscription schema changes; define stable wire versions and migration fixtures. Establish an explicit opt-in, account identity binding, sign-out/account-change isolation, and a separate destructive cloud deletion flow. Never treat missing network responses as empty remote data. Do not advertise live sync until device QA passes.

## Record reconciliation
Persist a common ancestor or version per record, plus durable deletion markers, in the same atomic local persistence boundary as the financial changes. A missing record in a partial download is not a deletion. Three-way merge identical changes and single-sided edits; surface divergent changes and edit/delete conflicts without overwriting either side. Transfers remain one record with both legs. Validate a whole candidate ledger before publishing it; account references, currency, recurring series, and cycle state can have cross-record invariants. Do not independently merge derived totals.

Cloud writes require server change-tag compare-and-swap, confirmed per-record results, retry/backoff, and durable checkpoints only after successful local commits. Stage remote changes off the live store; check the local revision and account session again before committing. A failed commit must not acknowledge remote changes. Initial migration must distinguish genuinely empty data from failed reads and sample/onboarding data; never automatically replace a nonempty ledger on either device.

## Release gates
Two real devices on one Apple account: first enable, offline concurrent edits, delete/edit conflict, account change, interrupted upload/download, partial failure, quota and permission errors, app kill during commit, reinstall, downgrade, duplicate transfers, currency and cycle consistency, and delete-all semantics. Test with production CloudKit schema and entitlements before enabling. No automatic upload in the foundation PR.
