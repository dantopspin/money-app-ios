import SwiftUI

/// One end of a shared-element flight: the same `id` in the same namespace on two
/// views, one leaving and one arriving in the same animation, and SwiftUI flies one
/// into the other (`matchedGeometryEffect`). Used where a thing persists across
/// screens that aren't a navigation push (onboarding's steps). Pushes and sheets use
/// `ZoomSource` and `navigationTransition(.zoom)` instead.
struct Hero {
    let id: String
    let namespace: Namespace.ID
}

extension EnvironmentValues {
    /// Onboarding's shared-element namespace. Nil with Reduce Motion (nothing flies),
    /// in previews, and outside onboarding.
    @Entry var heroNamespace: Namespace.ID?
}

extension View {
    /// Marks this view as one end of `hero`'s flight; does nothing when `hero` is nil.
    @ViewBuilder
    func hero(_ hero: Hero?) -> some View {
        if let hero {
            matchedGeometryEffect(id: hero.id, in: hero.namespace)
        } else {
            self
        }
    }
}
