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
| Button response | 100–160 ms | `appTouchDown` 0.10 s in, `appRelease` 0.16 s out; `appPress` 0.15 s for continuous input |
| Icon state change, selection, a number after a save | 150–250 ms | `appSnappy` 0.22 s |
| Things appearing, leaving, moving | 250–300 ms | `appSmooth` 0.30 s |
| Menu morph (glass reshaping) | 250–400 ms | `appMorph` 0.32 s (new) |
| Card expansion, stack follow-through | 350–500 ms | `appCard` 0.35 s, bounce 0.12 |
| Rare good moments | ~400 ms | `appCelebrate` 0.40 s |
| Screen transition, sheet | 300–450 ms | System (`navigationTransition(.zoom)`, sheets) |
| Onboarding step handover, hero flights between steps | 300–450 ms | `appStep` 0.40 s (new) |
| Container opening out of its stand-in (calendar tile, money into days) | 350–500 ms | `appExpand` 0.45 s, bounce 0.08 (new) |
| Onboarding illustration, result reveal | 600–1,000 ms | `appHero` 0.70 s |

Sequences (Welcome, the reveal, Card's stack) step with `await animation.run { … }`:
the next beat starts when the last one has logically finished, so beats can't drift out
of step with the springs. A `.delay` inside the animation is the only pause, and it's
there to read the beat, not to wait for a timer.

`.appRise` checks Reduce Motion inside the transition (a custom `Transition`), so every
caller fades without its own branch.

All springs: they start at full speed and keep velocity when interrupted, so every
animation can be reversed mid-flight and rapid repeated taps never queue.

Rules that stay: frequency decides motion (typing an amount doesn't animate), transform
and opacity only, no ease-in, no perpetual animation except while something is
genuinely in progress (listening, syncing, reading a receipt).

**One tap, one haptic.** A pressable control already ticks on touch-down; do not add a second selection tick for the same tap. Distinct errors, save confirmations and hold-repeat steps may have their own feedback. Drag feedback marks endpoints and meaningful milestones, not every snapped step.

For frequent interaction sequences, prefer `.logicallyComplete` to `.removed` to avoid waiting for the spring's settling tail. Use `.removed` when the visual handoff genuinely requires it. Guard completions against superseded selections and generations.

## Spatial continuity: zoom sources

`DesignSystem/ZoomTransitions.swift` holds one window namespace (`zoomNamespace`, set in
`RootView`) and the ids that pair a `matchedTransitionSource` with its
`.navigationTransition(.zoom)`:

| From | To | Id |
| --- | --- | --- |
| Tab bar + | Add, Say it, Snap it sheets | `ZoomSource.add` |
| Today toolbar tray | Check list sheet | `ZoomSource.checkList` |
| Today toolbar chart | Charts (push) | `ZoomSource.charts` |
| Today toolbar profile | Settings (native push, preserves Back) | System |
| A card in the stack | Card editor | `ZoomSource.card(uuid)` |
| Stack's + Card | New card editor | `ZoomSource.card("new")` |
| History dates button | Date range sheet | existing, local |
| Plan payday pill | Edit plan sheet | `ZoomSource.payday` (window namespace, local fallback for previews) |

Swiping a sheet down shrinks it back into its source interactively. With no source
on screen (widget link, notification) the system falls back to the plain sheet.

## Screen by screen, by priority

### P0 — done in this change

- **Sheets and pushes from Today and the tab bar** zoom from their control (table above).
- **+ menu**: the solid violet/ink button is isolated from the menu's own
  translucent glass container. The menu enters with a short offset and opacity,
  opacity only with Reduce Motion; the dark close fill cannot become a menu glass source.
- **Card stack**:
  - negative native scroll offset drives bounded, rubber-band fan-out only when
    pulled past the top; normal scrolling leaves internal card geometry unchanged.
    No effect while raised or with Reduce Motion. The aggregate gap never compresses.
  - one selection binding drives the raised card, tucked deck and payment panel in
    the same interruptible appCard transaction (appSmooth with Reduce Motion).
    The panel's actual intrinsic height is measured in the deck layout, including
    AX text, before positioning the tucked cards; no completion or height callback.
  - foreground uses a height-bounded rounded clip instead of an alpha mask. The
    panel slides from behind the card with opacity; the header crossfades.
    Today's hero holds its draw order below the raised card and panel.
  - the shared tab host overlays the floating bar on a full-bleed viewport.
    Scroll content margins or a trailing List section (never both) reserve the
    measured bar height plus breathing room. Indicators use the same clearance.
    Transient accessories remain separate from the bar's layout;
  - the card editor zooms out of the card it edits.
- **Performance**: signed pull offsets remain isolated in `StackStretch`. Device
  tilt pauses during scrolling (including deceleration) and while a card is raised;
  live tilt shadows are off while raised. Physical ProMotion profiling remains a
  device QA check.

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

## Onboarding: one object becoming clearer (done)

Onboarding was eight replaced screens with full-width pushes. It's now one space: what
persists flies between steps (`matchedGeometryEffect`, `OnboardingHero` ids, namespace
in `\.heroNamespace`) and everything else hands over with a 28 pt directional blend.
The push moved the heroes off with the page, so it had to go.

| Step | Purpose | Motion | Hero in → out |
| --- | --- | --- | --- |
| Welcome | The promise: one safe number | Three cards land scattered; the top one counts up; as it lands the loose cards square up into a tidy stack. Many balances, one number | — → `money` |
| Card | What's on your main card | Welcome's card becomes the form. Behind it, Today's "All cards" card rises (first visit), its total rolling as you type: Today's stack, assembled | `money` → `money` |
| Payday | When the money has to last until | The card shrinks to a mini card at the top. A calendar tile opens out into the picker (first visit, `appExpand`); the icon bounces on each date change | `money` → `money` |
| Bills | What's already spoken for | The card opens into a money bar; each bill carves a red segment, the violet rest is free | `money` → `money` |
| Reveal | **Signature.** Your number, from your inputs | Bills leave the bar → the free part divides into one slice per day → the first slice flies into Today's bar fill as the number rolls up. About 2.2 s, completion-driven | `money` in; `day` (slice → bar fill); → `figure` |
| First payment | The aha: logging moves the number | The same figure card; a tap rolls the number down, shortens the bar, the row rises in | `figure` in |
| Reminders, Pro | Permission and plan | Unchanged (Keep). Pro waits on Dan's reference paywalls | — |
| → Today | The number you already know | No roll-up from zero (`TodayAmountView.markSeen`); cards rise into place one by one (`KeyframeAnimator`, 60 ms apart) | — |

No extra steps and no waits: the footer button works during every animation. Reduce
Motion: no namespace is passed, so nothing flies; steps crossfade; the sum shows whole.
VoiceOver: the reveal shows its end state and reads the sum as one sentence.

## Audit: keep, refine, replace, add

| Area | Verdict | What changed or why not |
| --- | --- | --- |
| Card stack raise / collapse | Refine | Payments measured (no overlap at large text); card and peek scale with Dynamic Type; VoiceOver order follows the pile |
| Stack pull fan-out (PR #2) | Keep | Driven by scroll overscroll, only the stack redraws |
| Floating tab bar, selection | Keep | Glass pill and matched selection already right; Wallet doesn't animate tab icons |
| + menu morph (PR #2) | Refine | VoiceOver focus lands on Type it; page behind hidden from VoiceOver |
| Plan drag, stepper | Refine | Cancelled drags clean up (`@GestureState`); release recomputes from the gesture |
| Payment save | Replace | Was outside any animation. Now one transaction: row rises, numbers roll, bar moves, + bounces with a light tap |
| Rolling amounts | Keep | `rollingNumber` everywhere money changes |
| Sheets and pushes | Keep | Zoom from source (PR #2) |
| Hold to confirm | Refine | Letting go early is a light tap, not the error haptic |
| First-run tour | Refine | Tab bar dims and stops taking taps and VoiceOver while it runs |
| Onboarding | Replace | See above |
| Empty, loading, error states | Keep | Already `ContentUnavailableView`, `appRise`, honest copy; no change needed for continuity |

## Investigated, not bugs

- Hold to confirm timing: completion is a cancellable task, not the gesture, so a
  cancelled press can't leave it mid-hold. Scene changes release it. Correct as is.
- View invalidation while dragging: the Plan hero reads `live` (it must); the stack pull
  writes only `StackStretch`. No wider redraws found.

## The card stack under one light (done)

Today's cards behave like objects on a table, without any motion of their own while
the phone and the money stay still.

- **Touch** (`TouchLean`, `DeviceTilt.press`): hold on the pile for 0.25 s to pick it
  up (one light haptic), then move: it leans toward the finger and the sheen and
  shadow follow, eased with `appPress`; letting go springs back with `appCard`. A
  tap still opens a card and a swipe still scrolls (moving 10 pt before the lift
  gives up). Once lifted, the page doesn't scroll and the card under the finger
  isn't tapped on release. Behind Today's card the strips have no long-press menu
  for this reason. Off with Reduce Motion.
- **Tilt** (`DeviceTilt`, `CardTilt`, `MovingSheen`, `TiltShadow`): gravity from Core
  Motion at 30 Hz, no permission. The rest position follows the hand slowly (0.5% a
  sample, about 7 s), so any grip is level but a tilt is felt; ±0.25 g is a full tilt,
  low-passed and rounded to 1/50 so a still phone redraws nothing. Cards lean up to 5° / 7°, less the deeper they sit;
  the tint's own sheen slides along the card (same stops and colours, so contrast is
  unchanged); a soft shadow falls away from the light. Render-only: layout, hit
  areas and VoiceOver frames don't move. Runs only while Today is what's on screen
  and the app is active; off with Reduce Motion and Low Power Mode.
- **Raising a card**: from rest the deck moves on the tap (no wait for a payments
  panel that isn't there); Today's card fades out in `appSnappy` while it slides in
  behind the last tucked card, so it never shows through. Putting back keeps the
  three beats: panel out (`appSnappy`), deck (`appCard`), nothing to bring in.
- **Strips' depth**: deeper cards are narrower, but only their shape narrows
  (surface, sheen, mask and strokes); their words keep their size and sit
  `Metrics.cardContentInset` from the edges of the card in front.
- **Assembly**: the stagger gathers pace (60, 50, 40, 35, then 30 ms) instead of
  ticking in even steps.
- **Putting a card back**: the payments panel leaves in `appPress`, quicker than it
  arrives (`appSmooth`), so the deck starts moving sooner.
- **The + menu** keeps `appMorph` (0.32 s): it's one piece of glass changing shape,
  the documented exception to "under 300 ms", like a sheet.
- **A payment lands** (`StackImpact`, `StackHit`, `ImpactTag`): the card it came
  from dips 3 pt and springs back, Today's card gives to 97.5%, the numbers roll
  (`.numericText` on Today's amount and the card balance), and "−£4.50" sits on the
  card's top edge while Undo is offered. The hit is a spring on a stored value
  (`appPress` in, `appCard` back), so a quick run of payments picks up mid-motion
  instead of restarting. One haptic: the press that caused it. With Reduce Motion
  nothing moves; the numbers still change and Undo still speaks.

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

Draft CI runs lint; ready-for-review CI builds, tests and captures light/dark screenshots (see `docs/CI.md`), but it can't judge motion. On a
physical iPhone, check each P0 item with Slow Animations, Reduce Motion, the largest
text size and VoiceOver, and profile Today while pulling the stack (Instruments →
SwiftUI: only `TodayCardStack` should update per frame).

### Batch 3 polish

- The + glyph settles from 88% to full size once per router lifetime using `appCard`; the 62 pt hit target stays fixed. Reduce Motion skips the settle. No repeating pulse.
- Card sheen is a static, low-opacity top-edge stroke; increased contrast and Bone retain their existing border. Peeks show name and balance, and editing is available only on the settled raised face.
- Settings uses the native push rather than a leading toolbar zoom that can hide Back.

### Liquid Glass interaction reference

[Liquid Glass UI](https://liquidglass.onemorethink.dev/docs) is a web interaction
reference, not a dependency. Its [Tabs](https://liquidglass.onemorethink.dev/docs/tabs)
illustrate a moving selection highlight independent of the content. Koppi keeps
its existing capsule, local `appSnappy` spring and instant tab viewport switch;
transaction suppression belongs to the viewport, not the entire button action.
Keep the approved icons, fixed hit areas, AX layout and Reduce Motion static pill.
Native menus, sheet zoom, card materials, hold confirmation and independent Undo
accessories remain unchanged. Do not import WebGL, hover/pull gestures, shaders,
new spring constants or custom menu replacements. Native visual verification:
rapid alternating tabs, retap, external routes, AX stacked layout and Reduce Motion;
verify that only the selection highlight travels and the viewport never slides.
