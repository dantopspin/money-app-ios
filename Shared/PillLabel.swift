import SwiftUI

/// Content for a pill (capsule) with optical corrections instead of equal padding.
///
/// A pill's rounded ends take visual space away, so equal padding makes the text
/// look jammed against one end and pushes the icon off-centre. This view:
/// - keeps the icon **concentric** with its rounded end: the icon is a 1-line-height
///   square, with the vertical padding on every side of it (`py`), including the outer edge;
/// - gives the text end extra room: `px + r · (1 − π/4)`, the area of the corner the
///   rounding cuts away (about 21% of the radius);
/// - sets the icon–text gap to `max(py, px − (lineHeight − capHeight) / 2)`, so the
///   gap is measured to the letters, not to the empty space above them.
///
/// Icon on the leading or trailing side; leading/trailing flip for right-to-left
/// languages. Sizes scale with Dynamic Type. The caller adds the capsule background.
struct PillLabel: View {
    enum IconPlacement {
        case leading
        case trailing
    }

    /// Line height and cap height as a share of the font size.
    struct FontMetrics {
        let size: Double
        let lineRatio: Double
        let capRatio: Double

        /// Medeo Sans, measured from the font file: (1005 + 295) / 1000 and 710 / 1000.
        static func medeo(_ size: Double) -> FontMetrics {
            FontMetrics(size: size, lineRatio: 1.3, capRatio: 0.71)
        }

        /// SF Pro (system font, used in the widget).
        static func system(_ size: Double) -> FontMetrics {
            FontMetrics(size: size, lineRatio: 1.193, capRatio: 0.705)
        }
    }

    let title: Text
    var systemImage: String?
    var placement: IconPlacement = .leading
    var font: Font
    var metrics: FontMetrics
    private var systemWeight: Font.Weight? = nil
    /// Space above and below the text line (`py`). Total height = line height + 2·py.
    var vertical: Double = 8
    /// Base space at the text end (`px`), before the rounded-end correction.
    var horizontal: Double = 12

    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0

    var body: some View {
        let lineHeight = metrics.size * metrics.lineRatio * scale
        let capHeight = metrics.size * metrics.capRatio * scale
        let py = vertical * scale
        let px = horizontal * scale
        let radius = (lineHeight + 2 * py) / 2
        let textEnd = px + radius * (1 - .pi / 4)
        let gap = max(py, px - (lineHeight - capHeight) / 2)
        let iconEnd = py
        let hasIcon = systemImage != nil

        HStack(spacing: gap) {
            if let systemImage, placement == .leading {
                icon(systemImage, size: lineHeight)
            }
            title
                .lineLimit(1)
                .fixedSize()
            if let systemImage, placement == .trailing {
                icon(systemImage, size: lineHeight)
            }
        }
        .font(systemWeight.map { Font.system(size: metrics.size * scale, weight: $0) } ?? font)
        .frame(height: lineHeight)
        .padding(.vertical, py)
        .padding(.leading, hasIcon && placement == .leading ? iconEnd : textEnd)
        .padding(.trailing, hasIcon && placement == .trailing ? iconEnd : textEnd)
    }

    /// Horizontal inset for text-only pill content you can't wrap (a TextField):
    /// the base padding plus the rounded-end correction r · (1 − π/4).
    static func textInset(height: Double, base: Double = 12) -> Double {
        base + height / 2 * (1 - .pi / 4)
    }

    private func icon(_ name: String, size: Double) -> some View {
        Image(systemName: name)
            .imageScale(.medium)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension PillLabel {
    /// Pill in Medeo Sans (app content).
    init(
        _ title: LocalizedStringResource,
        systemImage: String? = nil,
        placement: IconPlacement = .leading,
        size: Double = 15,
        weight: Font.Weight = .medium,
        vertical: Double = 8,
        horizontal: Double = 12
    ) {
        self.title = Text(title)
        self.systemImage = systemImage
        self.placement = placement
        self.font = .custom("Medeo Sans", size: size, relativeTo: .subheadline).weight(weight)
        self.metrics = .medeo(size)
        self.vertical = vertical
        self.horizontal = horizontal
    }

    /// Pill with text that isn't a localization key (a card name, an amount).
    init(
        verbatim title: String,
        systemImage: String? = nil,
        placement: IconPlacement = .leading,
        size: Double = 15,
        weight: Font.Weight = .medium,
        vertical: Double = 8,
        horizontal: Double = 12
    ) {
        self.title = Text(verbatim: title)
        self.systemImage = systemImage
        self.placement = placement
        self.font = .custom("Medeo Sans", size: size, relativeTo: .subheadline).weight(weight)
        self.metrics = .medeo(size)
        self.vertical = vertical
        self.horizontal = horizontal
    }
}

extension PillLabel {
    /// Pill in the system font (the widget, which doesn't bundle Medeo).
    init(
        system title: LocalizedStringResource,
        systemImage: String? = nil,
        placement: IconPlacement = .leading,
        size: Double = 12,
        weight: Font.Weight = .semibold,
        vertical: Double = 6,
        horizontal: Double = 10
    ) {
        self.title = Text(title)
        self.systemImage = systemImage
        self.placement = placement
        self.font = .system(size: size, weight: weight)
        self.systemWeight = weight
        self.metrics = .system(size)
        self.vertical = vertical
        self.horizontal = horizontal
    }
}

#Preview("Pills") {
    VStack(spacing: 12) {
        PillLabel("Eating out", systemImage: "fork.knife")
            .background(.fill.tertiary, in: .capsule)
        PillLabel("Next", systemImage: "chevron.forward", placement: .trailing)
            .background(.fill.tertiary, in: .capsule)
        PillLabel("Early guess", size: 13, vertical: 3, horizontal: 6)
            .background(.fill.tertiary, in: .capsule)
    }
    .padding()
}
