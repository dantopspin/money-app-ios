import SwiftUI

extension EnvironmentValues {
    /// RootView's namespace for sheets that grow out of the button that opened
    /// them (the system zoom transition). Nil in previews: buttons then do nothing extra.
    @Entry var sheetZoomNamespace: Namespace.ID?
}

extension View {
    /// Marks this button as where a sheet zooms out of.
    @ViewBuilder
    func sheetZoomSource(_ id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// The presented side: grow out of `sourceID` when there is one, or slide up as usual.
    @ViewBuilder
    func zoomsFrom(_ sourceID: String?, in namespace: Namespace.ID) -> some View {
        if let sourceID {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }
}
