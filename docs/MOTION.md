# Motion and interaction spec

Reference: Apple Wallet (screen recording, 30 Nov 2026). We take its interaction
quality, not its look: Palette, Metrics, Typography and `Image.app` icons stay ours.

What Wallet does that we measure ourselves against:

1. **Everything comes from somewhere.** The Orders sheet grows out of its toolbar
   button and shrinks back into it; the ••• menu is the button's glass reshaped.
2. **One object, one identity.** A tapped card is the same card at the top of the
   detail page; the others leave downward, they don't fade.
3. **The stack is physical.** Pull past the top and the cards fan apart under your
   finger, then settle with the scroll view's own spring.
4. **Toolbars morph, they don't swap.** Glass groups reshape as the page changes.
5. **Numbers and icons change in place.** Nothing blinks.

## Tokens (`DesignSystem/Motion.swift`)

| Interaction | Range | Token |
| --- | --- | --- |
| Button response | 100–150 ms | `appPress` 0.15 s |
| Icon state change, selection, a number after a save | 150–250 ms | `appSnappy` 0.22 s |
| Things appearing, leaving, moving | 250–300 ms | `appSmooth` 0.30 s |
| Menu morph (glass reshaping) | 250–400 ms | `appMorph` 0.32 s (new) |
| Card expansion, stack follow-through | 350–500 ms | `appCard` 0.35 s, bounce 0.12 |
| Rare good moments | ~400 ms | `appCelebrate` 0.40 s |
| Screen transition, sheet | 300–450 ms | System (`navigationTransition(.zoom)`, sheets) |
| Onboarding illustration, result reveal | 600–1,000 ms | `appHero` 0.70 s |

All springs: they start at full speed and keep velocity when interrupted, so every
animation can be reversed mid-flight and rapid repeated taps never queue.

Rules that stay: frequency decides motion (typing an amount doesn't animate), transform
and opacity only, no ease-in, no perpetual animation except while something is
genuinely in progress (listening, syncing, reading a receipt).

## Spatial continuity: zoom sources

`DesignSystem/ZoomTransitions.swift` holds one window namespace (`zoomNamespace`, set in
`RootView`) and the ids that pair a `matchedTransitionSource` with its
`.navigationTransition(.zoom)`:

| From | To | Id |
| --- | --- | --- |
| Tab bar + | Add, Say it, Snap it sheets | `ZoomSource.add` |
| Today toolbar tray | Check list sheet | `ZoomSource.checkList` |
| Today toolbar chart | Charts (push) | `ZoomSource.charts` |
| Today toolbar profile | Settings (push) | `ZoomSource.settings` |
| A card in the stack | Card editor | `ZoomSource.card(uuid)` |
| Stack's + Card | New card editor | `ZoomSource.card("new")` |
| History dates button | Date range sheet | existing, local |

Swiping a sheet down shrinks it back into its source interactively. With no source
on screen (widget link, notification) the system falls back to the plain sheet.

## Screen by screen, by priority

### P0 — done in this change

- **Sheets and pushes from Today and the tab bar** zoom from their control (table above).
- **+ menu**: the menu is the +'s glass reshaped. No view transition of our own on
  top of the container morph (Apple's "Applying Liquid Glass to custom views"
  pattern); `glassEffectID`s give the + and each menu piece an identity; labels
  `materialize` in place; `appMorph` timing.
- **Card stack**:
  - pull past the top to fan the cards apart (a fifth of the pull per card, capped),
    following the scroll view's rubber band, so release settles with system physics;
  - a raised card's payments slide out from behind that card (z between the raised
    card and the tucked ones) instead of rising from the screen edge;
  - the header's "Cards" / card name interpolates; "+ Card" / "Done" blur-replace;
  - the card editor zooms out of the card it edits.
- **Performance**: the pull is stored in `StackStretch`, read only by the stack, so a
  pull reruns the stack's body and nothing else on Today.

### P1 — next

- **Card detail as a page** (Wallet's biggest move): tapping a card should push a
  card page whose card is the same view (`matchedTransitionSource` on the stack card,
  zoom destination), with its full payment history, instead of the inline raise.
  Needs a design board first.
- **Toolbar morph on a raised card**: move "Done" into the navigation bar as a close
  button so the bar's glass group reshapes, as Wallet's does.
- **Save a payment**: the saved amount should travel to Today's number
  (`matchedGeometryEffect` across the sheet dismissal isn't possible; use the
  existing roll on Today plus a one-shot `symbolEffect(.bounce)` on the + as the
  sheet shrinks into it).
- **Check list**: confirmed rows leave toward the tray (offset up-right + opacity)
  rather than the default removal.

### P2

- **Charts**: bars grow from the baseline on first appear only (`appSmooth`, staggered
  30 ms, capped at 7).
- **Onboarding reveal**: already staged with `appHero`; replace the `Task.sleep`
  stage timer with a `KeyframeAnimator` timeline so the reveal can't be desynced by
  a slow frame, and so interrupting it lands on the final state.
- **Spending bar on Today**: when a save pushes it over, a single `PhaseAnimator`
  pulse in `over`, gated by Reduce Motion.

## Accessibility

- Reduce Motion: zooms cross-fade (system); the stack doesn't fan; the payments
  panel and header swap cross-fade; glass morphs are reduced by the system. Every
  new `transition` has its Reduce Motion branch in the same line.
- VoiceOver: no motion carries meaning on its own. Zoomed sheets keep their titles;
  the stack's raise is announced by its hint and `isSelected` trait.
- Dynamic Type: no animation depends on fixed text sizes.
- Interrupted gestures and rapid taps: springs only, no completion-chained timers,
  so a second tap reverses the first mid-flight.

## Checking

CI builds, tests and screenshots every push, but it can't judge motion. On a
physical iPhone, check each P0 item with Slow Animations, Reduce Motion, the largest
text size and VoiceOver, and profile Today while pulling the stack (Instruments →
SwiftUI: only `TodayCardStack` should update per frame).
