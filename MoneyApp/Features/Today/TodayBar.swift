import SwiftUI

/// Today's bar: a 10 pt lavender track and a fill for what's left of today's money.
/// Today shows it under the number; onboarding's reveal flies one day of your money
/// into its fill (`hero`), so the bar is born from your own inputs.
struct TodayBar: View {
    let progress: Double
    var tint: Color = Palette.violet
    /// The fill's end of a shared-element flight. While one can fly in, the track
    /// doesn't clip, or the arriving fill would be cut off outside it.
    var hero: Hero?

    var body: some View {
        let track = Capsule()
            .fill(Palette.lavender)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * min(max(progress, 0), 1))
                        .hero(hero)
                }
            }
        if hero == nil {
            track.clipShape(.capsule)
        } else {
            track
        }
    }
}
