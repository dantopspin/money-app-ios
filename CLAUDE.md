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
