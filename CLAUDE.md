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

- `AppRouter.sheet: AppSheet?`: the window-level sheet (Add, Voice, Check list, Settings).
- `AppRouter.opens`: 1 at launch, +1 per return from the background. Today's number rolls once per open (`rolledForOpen`), from the last figure seen.
- `OnboardingModel.step: OnboardingStep`: welcome → card → payday → bills → reveal → first payment → reminders → trial. `next()`/`back()` ignore a second tap within 350 ms. The plan is saved (`commit`) when leaving reveal.
- `TourModel`: idle → playing (`begin` freezes a playlist) → idle (`end`). Present the tour only when `begin` returns true.
- `HoldToConfirmSheet.Phase`: idle → holding → working → done | failed. The action throws on failure; `onFinish` runs only after success, once the sheet is gone.
- `AddPaymentSheet.capture: CaptureMode?`, `PlanView.sheet`, `SettingsView.sheet`: one sheet each.
- `PurchaseManager.LoadState`, `SpeechCapture.Status`: loading and listening.

Async work in a view: after `Task.sleep`, stop if cancelled (`do { try await Task.sleep(...) } catch { return }`), so a cancelled task never changes state.

## Icons

Use `Image.app("symbol.name")` (and `Label { Text(...) } icon: { Image.app(...) }`), not `Image(systemName:)`. It shows our drawn icon when one exists (`AppIcons`), Apple's symbol otherwise. `AppIcons.usesDrawnIcons = false` switches the whole app back to Apple's.

New or changed drawn icons: edit `Design/Icons/source`, run the draw-icons build, then `python3 Scripts/make_symbols.py` to rebuild the custom SF Symbols in Assets › Icons.
