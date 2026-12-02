import SwiftUI

/// Where each tour stop sits on screen, plus the playlist for a running tour.
/// Put one in the environment above the views that carry `.tourStop(_:)`.
///
/// States: idle (stops register as they appear) → playing (`begin` froze a
/// playlist) → idle again (`end`). The playlist is frozen so a stop that scrolls
/// away or disappears mid-tour keeps its place in the order.
@MainActor @Observable
final class TourModel {
    // Not observed: frames change on every scroll, and nothing should redraw for that.
    // Only an active tour observes frame changes through frameRevision.
    @ObservationIgnored private var stops: [Int: TourStop] = [:]
    @ObservationIgnored private var frames: [Int: CGRect] = [:]
    @ObservationIgnored private var frozenFrames: [Int: CGRect] = [:]

    /// The stops a running tour plays, in order. Empty when no tour is running.
    private(set) var playlist: [TourStop] = []
    private(set) var frameRevision = 0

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
        return !playlist.isEmpty
    }

    func end() {
        playlist = []
        frozenFrames = [:]
    }

    /// The live frame when the view is still on screen, else where it was when the tour began.
    func frame(for stop: TourStop) -> CGRect? {
        _ = frameRevision
        return frames[stop.order] ?? frozenFrames[stop.order]
    }


    func register(_ stop: TourStop, frame: CGRect) {
        let changed = frames[stop.order] != frame
        stops[stop.order] = stop
        frames[stop.order] = frame
        if changed, !playlist.isEmpty { frameRevision &+= 1 }
        updateHasStops()
    }

    fileprivate func remove(_ order: Int) {
        stops[order] = nil
        let removed = frames.removeValue(forKey: order) != nil
        if removed, !playlist.isEmpty { frameRevision &+= 1 }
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
