import SwiftUI

/// One stop on the first-run tour: what to point at and what to say.
struct TourStop {
    /// Stops play in this order, lowest first. Gaps are fine.
    let order: Int
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var shape: TourShape = .roundedRect
    /// Extra room around the highlighted view, in points.
    var inset: CGFloat = 12
}

enum TourShape {
    case circle, capsule, roundedRect

    var shape: AnyShape {
        switch self {
        case .circle: AnyShape(.circle)
        case .capsule: AnyShape(.capsule)
        case .roundedRect: AnyShape(.rect(cornerRadius: Metrics.cardRadius))
        }
    }
}
