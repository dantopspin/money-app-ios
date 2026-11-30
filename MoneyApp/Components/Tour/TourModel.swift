import SwiftUI

/// Collects where each tour stop sits on screen. Put one in the environment
/// above the views that carry `.tourStop(_:)`.
@MainActor @Observable
final class TourModel {
    fileprivate(set) var stops: [Int: TourStop] = [:]
    fileprivate(set) var frames: [Int: CGRect] = [:]

    /// The stops that are on screen now, in play order.
    var orderedStops: [TourStop] {
        stops.keys.sorted().compactMap { order in
            frames[order] == nil ? nil : stops[order]
        }
    }

    func frame(for stop: TourStop) -> CGRect? { frames[stop.order] }

    fileprivate func register(_ stop: TourStop, frame: CGRect) {
        stops[stop.order] = stop
        frames[stop.order] = frame
    }

    fileprivate func remove(_ order: Int) {
        stops[order] = nil
        frames[order] = nil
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
            // Global coordinates: the tour draws in a full-screen cover that
            // ignores the safe area, so its space is the screen's.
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
