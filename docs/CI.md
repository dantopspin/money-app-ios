# CI acceleration and acceptance gates

## Workflow

- Draft PR / branch push: design lint. PRs additionally check protected monetization paths against their merge base.
- Meaningful checkpoint: dispatch **Build, test and screenshots** on the branch, select `tests` for a build and the entire regression suite without screenshots. Supply an optional space-separated screen list (today, history, plan, add, addmenu, checklist, settings) for targeted light/dark images. No reduced test selection in this version.
- Final acceptance: mark PR ready for review. The ready-for-review event and subsequent pushes run the full build, test suite and all light/dark screenshots automatically. Main code pushes also run the full workflow. Do not merge until this succeeds for the current revision, and interactive QA is signed off. A draft skipped job is not acceptance. Manual dispatch on a branch is supplementary, not a substitute for the ready PR run.
- Keep the existing required check names if configured. Repository administrators must verify required checks and enforce the ready-for-review workflow, including up-to-date branch policy where appropriate. The connector could not read branch protection; this PR does not configure it.

## Cache and performance

The previous unconditional remote DerivedData cache restore cost 252–474 seconds in recent jobs. Default to a clean workspace build; benchmark opt-in remote cache via manual dispatch. Its key includes Xcode, simulator SDK, architecture and project hash; no broad cross-toolchain fallback. No persistent runner directory is assumed or configured. If runner administrators confirm dedicated trusted persistent storage, benchmark isolated local DerivedData in a follow-up. Simulator reuse only avoids a redundant boot of the selected already-booted device. No parallel-test changes until test isolation is audited.

## Evidence

Screenshot artifacts are named for the tested revision and run attempt; the former shared force-pushed screenshots branch is no longer updated by this workflow. Full captures include all seven application screens, eight onboarding steps and tour in light and dark (32 PNGs); targeted captures include both appearances. Full-screen screenshots do not prove interaction, AX5, scroll position or glass/motion quality. Capture wait intervals are retained until there is a reliable app readiness signal. Download the revision-specific build/test logs and screenshots from Actions. The job summary reports unique Swift compiler warning count, test summary and screenshot count; Actions exposes per-step timings.

Baseline (PR 41 run 47049653561): total 18m11s, restore 4m12s, build 3m49s, test stage 4m44s, screenshot stage 3m30s. Latest PR 42 restore 7m54s. These are measured, not promises of future savings. Compare cold build and opt-in cache runs before enabling caching by default.

## Rollout

This infrastructure-only draft PR must itself receive a manually dispatched full run and a ready-for-review full run before merge. Verify YAML/workflow syntax, event paths, protected-file guard and artifact completeness. Existing PR branches must incorporate this change after it lands to benefit. No product or monetization changes.
