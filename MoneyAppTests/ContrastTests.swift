import SwiftUI
import Testing
import UIKit
@testable import MoneyApp

/// The README promises every text colour clears 4.5:1 on the page and on cards,
/// in light and dark, and 7:1 with Increase Contrast on. It said so while three
/// of them sat at 4.0–4.4, because nothing checked.
///
/// This reads the colours as the app resolves them at runtime, so it covers the
/// compiled asset catalog rather than a copy of the numbers.
@MainActor
struct ContrastTests {
    /// Every surface text is set on.
    static let backgrounds: [(name: String, color: Color)] = [
        ("ground", Palette.ground),
        ("paper", Palette.paper),
        ("bone", Palette.bone),
        ("lavender", Palette.lavender),
    ]

    static let textColors: [(name: String, color: Color)] = [
        ("ink", Palette.ink),
        ("iron", Palette.iron),
        ("violetText", Palette.violetText),
        ("careText", Palette.careText),
        ("ok", Palette.ok),
        ("over", Palette.over),
    ]

    /// Hairlines, rings and fills carry meaning without carrying words, so they
    /// answer to the 3:1 bar for graphics rather than the 4.5:1 one for text.
    static let graphicColors: [(name: String, color: Color)] = [
        ("ash", Palette.ash),
        ("violet", Palette.violet),
    ]

    static let traits: [(name: String, value: UITraitCollection)] = [
        ("light", UITraitCollection {
            $0.userInterfaceStyle = .light
            $0.accessibilityContrast = .normal
        }),
        ("dark", UITraitCollection {
            $0.userInterfaceStyle = .dark
            $0.accessibilityContrast = .normal
        }),
        ("light + increase contrast", UITraitCollection {
            $0.userInterfaceStyle = .light
            $0.accessibilityContrast = .high
        }),
        ("dark + increase contrast", UITraitCollection {
            $0.userInterfaceStyle = .dark
            $0.accessibilityContrast = .high
        }),
    ]

    @Test("Every text colour clears 4.5:1 on every surface, and 7:1 with Increase Contrast")
    func textMeetsItsFloor() {
        splitBarCompositeContrast()
        for trait in Self.traits {
            let floor = trait.name.contains("contrast") ? 7.0 : 4.5
            for text in Self.textColors {
                for background in Self.backgrounds {
                    let ratio = Self.ratio(text.color, on: background.color, in: trait.value)
                    #expect(
                        ratio >= floor,
                        "\(text.name) on \(background.name), \(trait.name): \(Self.rounded(ratio)) is under \(floor)"
                    )
                }
            }
        }
    }

    // The split bar is drawn directly on Palette.ground, not an opaque card.
    private func splitBarCompositeContrast() {
        for trait in Self.traits {
            let floor = trait.name.contains("contrast") ? 7.0 : 4.5
            let ground = Self.components(of: Palette.ground, in: trait.value)
            let ink = Self.components(of: Palette.ink, in: trait.value)
            for (name, color, opacity) in [("Bills", Palette.care, 0.18), ("Put aside", Palette.ok, 0.22)] {
                let fill = Self.components(of: color, in: trait.value)
                let alpha = fill.alpha * opacity
                let surface = Self.rgbLuminance(
                    red: fill.red * alpha + ground.red * (1 - alpha),
                    green: fill.green * alpha + ground.green * (1 - alpha),
                    blue: fill.blue * alpha + ground.blue * (1 - alpha)
                )
                let foreground = Self.rgbLuminance(red: ink.red, green: ink.green, blue: ink.blue)
                let ratio = (max(surface, foreground) + 0.05) / (min(surface, foreground) + 0.05)
                #expect(ratio >= floor, "\(name), \(trait.name): \(Self.rounded(ratio)) is under \(floor)")
            }
        }
    }

    /// Onboarding's dark steps force `.dark` over `Palette.obsidian`, whatever the
    /// phone is set to, so they are their own surface. Welcome's "I already use
    /// another app" sat on it in `ash` at 1.6:1 — a control you could not see, and
    /// the only way past the paywall at the end of the flow.
    @Test("Text on onboarding's dark steps clears 4.5:1")
    func onboardingDarkStepsReadable() {
        let dark = UITraitCollection {
            $0.userInterfaceStyle = .dark
            $0.accessibilityContrast = .normal
        }
        for text in [("iron", Palette.iron), ("ink", Palette.ink), ("inkInverse", Palette.inkInverse)] {
            // inkInverse sits on the button's ink fill, not on the page.
            let background = text.0 == "inkInverse" ? Palette.ink : Palette.obsidian
            let ratio = Self.ratio(text.1, on: background, in: dark)
            #expect(ratio >= 4.5, "\(text.0) on onboarding dark: \(Self.rounded(ratio))")
        }
    }

    @Test("Hairlines and the ring clear 3:1 with Increase Contrast on")
    func graphicsMeetTheirFloor() {
        for trait in Self.traits where trait.name.contains("contrast") {
            for graphic in Self.graphicColors {
                for background in Self.backgrounds {
                    let ratio = Self.ratio(graphic.color, on: background.color, in: trait.value)
                    #expect(
                        ratio >= 3,
                        "\(graphic.name) on \(background.name), \(trait.name): \(Self.rounded(ratio)) is under 3"
                    )
                }
            }
        }
    }

    @Test("Every card tint has readable primary and composited secondary text in light and dark")
    func cardTintsMeetTheirFloor() {
        for trait in Self.traits where !trait.name.contains("contrast") {
            for tint in Card.Tint.allCases {
                let background = Self.components(of: tint.background, in: trait.value)
                for (name, foreground) in [("primary", tint.foreground), ("secondary", tint.secondaryForeground)] {
                    let front = Self.components(of: foreground, in: trait.value)
                    let alpha = front.alpha
                    let composited = (
                        red: front.red * alpha + background.red * (1 - alpha),
                        green: front.green * alpha + background.green * (1 - alpha),
                        blue: front.blue * alpha + background.blue * (1 - alpha)
                    )
                    let first = Self.rgbLuminance(red: composited.red, green: composited.green, blue: composited.blue)
                    let second = Self.rgbLuminance(red: background.red, green: background.green, blue: background.blue)
                    let ratio = (max(first, second) + 0.05) / (min(first, second) + 0.05)
                    #expect(ratio >= 4.5, "\(tint), \(name), \(trait.name): \(Self.rounded(ratio)) is under 4.5")
                }
            }
        }
    }

    @Test("Card gradient endpoints preserve text contrast")
    func cardGradientContrast() {
        for trait in Self.traits where !trait.name.contains("contrast") {
            for tint in Card.Tint.allCases {
                for color in [tint.background, tint.surfaceEndColor(increasedContrast: false),
                              tint.surfaceSheenColor(dark: trait.name == "dark")] {
                    let back = Self.components(of: color, in: trait.value)
                    for foreground in [tint.foreground, tint.secondaryForeground] {
                        let front = Self.components(of: foreground, in: trait.value)
                        let first = Self.rgbLuminance(red: front.red * front.alpha + back.red * (1 - front.alpha),
                            green: front.green * front.alpha + back.green * (1 - front.alpha),
                            blue: front.blue * front.alpha + back.blue * (1 - front.alpha))
                        let second = Self.rgbLuminance(red: back.red, green: back.green, blue: back.blue)
                        #expect((max(first, second) + 0.05) / (min(first, second) + 0.05) >= 4.5)
                    }
                }
            }
        }
    }

    private static func components(of color: Color, in traits: UITraitCollection) -> (red: Double, green: Double, blue: Double, alpha: Double) {
        let resolved = UIColor(color).resolvedColor(with: traits)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (Double(red), Double(green), Double(blue), Double(alpha))
    }

    private static func rgbLuminance(red: Double, green: Double, blue: Double) -> Double {
        func channel(_ value: Double) -> Double {
            value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    // MARK: WCAG relative luminance

    static func ratio(_ foreground: Color, on background: Color, in traits: UITraitCollection) -> Double {
        let first = luminance(of: foreground, in: traits)
        let second = luminance(of: background, in: traits)
        let lighter = max(first, second)
        let darker = min(first, second)
        return (lighter + 0.05) / (darker + 0.05)
    }

    static func luminance(of color: Color, in traits: UITraitCollection) -> Double {
        let resolved = UIColor(color).resolvedColor(with: traits)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func channel(_ value: CGFloat) -> Double {
            let value = Double(value)
            return value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    static func rounded(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
