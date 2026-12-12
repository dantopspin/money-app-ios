# Working on this app

Native SwiftUI, iOS 27, Swift 6. README.md covers the product rules: money rules, motion, pill geometry, Liquid Glass.

Before you finish any change, run:

```sh
python3 Scripts/design_lint.py
```

It must report 0 problems. Each error names its fix:

- colours from `Palette`
- motion from the `Motion.swift` tokens
- haptics through `.haptic`
- type from `Typography`
- radii from `Metrics`
- modern APIs
- Buttons rather than tap gestures
- icon-only buttons need a name

If a line truly needs the raw form, end it with `// design-lint: ignore` and say why. GitHub runs the same check on every push.

## State

Model a screen's mode as one enum value, not several Bools that must agree.
A view shows at most one sheet: hold it as an optional enum and use `.sheet(item:)`.

The app's state machines, so you can find them:

- `AppRouter.sheet: AppSheet?`: the window-level sheet (Add, Voice, Snap, Import, Check list).
- `AppRouter.todayDestination: TodayDestination?`: what Today has pushed (Charts, or Settings as a full page). Settings hides the tab bar; `presentSettings()` closes any sheet and switches to Today first.
- `TodayView.sheet: TodaySheet?`: Today's one sheet: a card's editor, Reconcile, the purchase preview (`SpendingPreviewSheet`, saves nothing), the recap, or Add filled in from a Log again pill.
- Today's stack (`TodayCardStack` with a `hero`): the Today card in front, every card a strip behind it. "To spend" is in the pile only with 2+ cards you live on (`MoneyStore.todayStackSummaries`). The header shows only while a card is raised.
- `DeviceTilt`: on only while Today is what's on screen (`TodayView.tiltShouldRun`); `\.deviceTilt` is nil elsewhere, so cards stay still there.
- `MainTabView.isAddMenuOpen`: the + menu. The + tab never becomes `selectedTab`; picking it toggles the menu. Any sheet opening closes it.
- `AppRouter.opens`: 1 at launch, +1 per return from the background. Today's number rolls once per open (`rolledForOpen`), from the last figure seen, and not after less than 10 seconds away (`shouldRollOnOpen`).
- `OnboardingModel.step: OnboardingStep`: welcome → card → payday → bills → reveal, where setup ends. First payment, reminders and trial stay for demos and screenshots. `next()`/`back()` ignore a second tap within 350 ms. The plan is saved (`commit`) by `finishReveal`, which stays on reveal if saving fails. Until then, going to the background keeps a draft in `setup-draft.json`.
- `TourModel`: idle → playing (`begin` freezes a playlist) → idle (`end`). Present the tour only when `begin` returns true. While it plays, `AppRouter.isTouring` dims the tab bar and takes it out of hit testing and VoiceOver.
- `AppRouter.isArrivingFromOnboarding`: set when onboarding finishes; Today's card stack plays its arrival once and clears it.
- Onboarding heroes: `OnboardingHero` ids in `\.heroNamespace` (nil with Reduce Motion). Exactly one view per id per step, or the flight is undefined.
- `HoldToConfirmSheet.Phase`: idle → holding → working → done | failed. The action throws on failure; `onFinish` runs only after success, once the sheet is gone.
- `AddPaymentSheet.sheet: AddSheet?` (Say, Snap, New card, Date, Attachment preview) and `AddPaymentSheet.alert: AddAlert?` (Payment failed, Attachment failed); `PlanView.sheet`, `SettingsView.sheet`: one sheet each.
- `CardEditorSheet.saveGate: SaveGate` (idle → checkingEntitlement → blocked | idle), `CardEditorSheet.sheet: SubSheet?` (Reconcile), and `CardEditorSheet.dialog: Dialog?` (Archive, Delete, Goal change).
- `HistoryView.sheet: HistorySheet?` (Import, Edit payment) and `HistoryView.selectionMode: SelectionMode` (browsing | selecting(Set<Payment.ID>)).
- `SnapReceiptSheet.alert: SnapAlert?` (Camera denied, Camera restricted, Save failed); `SavingsGoalEditorSheet.alert: GoalAlert?` (Save failed, Delete failed).
- `WelcomeStep.phase: Phase` (initial → shown → counted → settled); `TourOverlay.phase: OverlayPhase` (hidden → visible → finishing).
- `PlanView.liveSetAside: Int?`: the split handle's value while dragging; the store saves once, on release. The drag is relative to where the handle was grabbed (`PlanSplitBar.dragStart`), and the − / + stepper under the bar commits one step at a time.
- `PurchaseManager.LoadState`, `SpeechCapture.Status`: loading and listening.

Async work in a view: after `Task.sleep`, stop if cancelled (`do { try await Task.sleep(...) } catch { return }`), so a cancelled task never changes state.

## Icons

Use `Image.app("symbol.name")` (and `Label { Text(...) } icon: { Image.app(...) }`), not `Image(systemName:)`. It shows our drawn icon when one exists (`AppIcons`), Apple's symbol otherwise. `AppIcons.usesDrawnIcons = false` switches the whole app back to Apple's.

New or changed drawn icons: edit `Design/Icons/source`, run the draw-icons build, then `python3 Scripts/make_symbols.py` to rebuild the custom SF Symbols in Assets › Icons.

## Motion

`docs/MOTION.md` is the spec: tokens by interaction, zoom sources, what's next. A sheet or push that comes from a visible control zooms from it: add the pair to `ZoomSource` (`matchedTransitionSource` on the control, `.navigationTransition(.zoom)` on the destination, the window namespace from `\.zoomNamespace`). Every new `transition` carries its Reduce Motion branch.

## Liquid Glass

- Controls and navigation only, never content. System bars, sheets and `.buttonStyle(.glass)` already have it.
- `.regular` glass by default: it blurs and adapts its foreground to whatever is behind it. `.clear` only over photos or video, with a dimming layer if text or symbols sit on it.
- Custom glass shapes that sit together go in one `GlassEffectContainer`. They merge into one piece at about twice the gap, so set `spacing` on purpose: equal to the gap keeps them apart, larger lets them join.
- Glass morphs only flow between shapes within the container's spacing; farther apart they fade in place. To slide a selection between buttons, move one view with `matchedGeometryEffect`.
- `AddMenu`: one container; the three icons are one piece of glass (`glassEffectUnion`), labels are separate pills.

## Design & Motion Skills

Installed from `emilkowalski/skills` into `.claude/skills/` (`npx skills@latest add emilkowalski/skills`; pinned in `skills-lock.json`).

When applying skills from `.claude/skills/` (`apple-design`, `review-animations`, `remove-animations`, `break-ui`, `learn-taste`):

- Translate all principles strictly into native SwiftUI using existing `Palette`, `Metrics`, and `docs/MOTION.md` tokens—ignore web/CSS/React idioms.
- Respect `accessibilityReduceMotion`, Dynamic Type (AX5), and `ContrastTests`; never touch protected monetization files (`TrialStep.swift`, `SubscriptionTerms.swift`, `ProPlansView.swift`, `PurchaseManager.swift`).
