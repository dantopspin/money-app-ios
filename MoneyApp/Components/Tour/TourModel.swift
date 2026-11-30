import SwiftUI

/// Where each tour stop sits on screen, plus the playlist for a running tour.
/// Put one in the environment above the views that carry `.tourStop(_:)`.
///
/// States: idle (stops register as they appear) → playing (`begin` froze a
/// playlist) → idle again (`end`). The playlist is frozen because UIKit takes the
/// screen under a full-screen cover out of the hierarchy, so stops fire
/// `onDisappear` while the tour is showing them.
@MainActor @Observable
final class TourModel {
    // Not observed: frames change on every scroll, and nothing should redraw for that.
    // The overlay reads them when the playlist (observed) changes.
    @ObservationIgnored private var stops: [Int: TourStop] = [:]
    @ObservationIgnored private var frames: [Int: CGRect] = [:]
    @ObservationIgnored private var frozenFrames: [Int: CGRect] = [:]
    /// Where the screen carrying the stops sat when the tour began. Frames are
    /// handed out relative to it, so the highlight lands on the stop even if the
    /// whole screen was offset at that moment (a transition, a bar settling).
    @ObservationIgnored private var origin: CGPoint = .zero

    /// The stops a running tour plays, in order. Empty when no tour is running.
    private(set) var playlist: [TourStop] = []

    /// Whether any stop is laid out. Written only when it flips, so Today redraws once, not per scroll.
    private(set) var hasStops = false

    /// Freezes the stops that are visibly on screen, in play order.
    /// Returns false when there is nothing to show, so no empty tour opens.
    func begin(visibleIn screen: CGRect) -> Bool {
        playlist = stops.keys.sorted().compactMap { order in
            guard let frame = frames[order], let stop = stops[order] else { return nil }
            // At least a sliver must be visible, or the highlight points at nothing.
            let visible = frame.intersection(screen)
            return visible.isNull || visible.height < 24 || visible.width < 24 ? nil : stop
        }
        frozenFrames = frames
        origin = screen.origin
        return !playlist.isEmpty
    }

    func end() {
        playlist = []
        frozenFrames = [:]
    }

    /// The live frame when the view is still on screen, else where it was when the tour began.
    func frame(for stop: TourStop) -> CGRect? {
        (frames[stop.order] ?? frozenFrames[stop.order])?.offsetBy(dx: -origin.x, dy: -origin.y)
    }


    fileprivate func register(_ stop: TourStop, frame: CGRect) {
        stops[stop.order] = stop
        frames[stop.order] = frame
        updateHasStops()
    }

    fileprivate func remove(_ order: Int) {
        stops[order] = nil
        frames[order] = nil
        updateHasStops()
    }

    private func updateHasStops() {
        if hasStops == frames.isEmpty { hasStops = !frames.isEmpty }
    }
}

extension EnvironmentValues {
    @Entry var tour: TourModel?
}

private struct TourStopModifier: ViewModifier {
    let stop: TourStop
    @Environment(\.tour) private var tour

    func body(content: Content) -> some View {
        content
            // Window coordinates. The overlay converts them into its own space,
            // so safe areas and bars on either side don't shift the highlight.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                tour?.register(stop, frame: frame)
            }
            .onDisappear { tour?.remove(stop.order) }
    }
}

extension View {
    /// Marks this view as a stop on the first-run tour.
    func tourStop(_ stop: TourStop) -> some View {
        modifier(TourStopModifier(stop: stop))
    }
}
