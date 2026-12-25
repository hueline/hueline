import Foundation

/// Worst-case readability check for theme styles (WCAG contrast ratio).
///
/// The overlay is translucent, so what is behind the menu bar text is the
/// overlay blended with the wallpaper. macOS picks the text color from the
/// wallpaper alone, so the worst case is a wallpaper of the same color as the
/// text:
/// - `forLightText` (white text): the style over a **white** wallpaper;
/// - `forDarkText` (black text): the style over a **black** wallpaper.
///
/// Blending is done on gamma-encoded sRGB values, as the window server
/// composites windows. Every gradient stop is checked, and also the colors
/// between two stops: a blend of two bright colors can be darker than both.
enum ThemeContrast {
    /// WCAG AA for normal text.
    static let minimumRatio = 4.5

    struct Result: Sendable {
        let themeID: String
        let textColor: MenuBarTextColor
        let color: RGBColor
        let opacity: Double
        let ratio: Double

        var passes: Bool { ratio >= ThemeContrast.minimumRatio }
    }

    /// One result per color of each of the theme's two styles.
    static func results(for theme: Theme) -> [Result] {
        MenuBarTextColor.allCases.flatMap { textColor in
            let style = theme.style(for: textColor)
            var seen = Set<String>()
            let colors = style.fill.colors.filter { seen.insert($0.hex).inserted }
            return colors.map { color in
                Result(
                    themeID: theme.id, textColor: textColor, color: color, opacity: style.opacity,
                    ratio: worstCaseRatio(color: color, opacity: style.opacity, textColor: textColor)
                )
            }
        }
    }

    /// The lowest ratio anywhere in `style`, including the colors between
    /// gradient stops.
    static func lowestRatio(for style: OverlayStyle, textColor: MenuBarTextColor) -> Double {
        sampledColors(of: style.fill)
            .map { worstCaseRatio(color: $0, opacity: style.opacity, textColor: textColor) }
            .min() ?? 0
    }

    /// The fill's colors plus evenly spaced samples between gradient stops.
    /// Core Animation blends stops on gamma-encoded sRGB values, as here.
    static func sampledColors(of fill: OverlayStyle.Fill) -> [RGBColor] {
        let colors = fill.colors
        let samples = 32
        return colors + zip(colors, colors.dropFirst()).flatMap { first, second in
            (1..<samples).map { index in
                let t = Double(index) / Double(samples)
                func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
                return RGBColor(
                    red: mix(first.red, second.red), green: mix(first.green, second.green),
                    blue: mix(first.blue, second.blue)
                )
            }
        }
    }

    /// The lowest opacity (to 0.001) at which `style` still meets
    /// `minimumRatio` everywhere for `textColor`, or nil if even 100% fails.
    /// Theme opacities are chosen from it (see the theme rules in CLAUDE.md).
    static func minimumOpacity(for style: OverlayStyle, textColor: MenuBarTextColor) -> Double? {
        func passes(_ opacity: Double) -> Bool {
            lowestRatio(for: OverlayStyle(fill: style.fill, opacity: opacity), textColor: textColor) >= minimumRatio
        }
        guard passes(1) else { return nil }
        var low = 0.0, high = 1.0
        while high - low > 0.0005 {
            let middle = (low + high) / 2
            if passes(middle) { high = middle } else { low = middle }
        }
        return (high * 1000).rounded(.up) / 1000
    }

    static func worstCaseRatio(color: RGBColor, opacity: Double, textColor: MenuBarTextColor) -> Double {
        let text: Double = textColor == .light ? 1 : 0
        // The wallpaper behind is the same color as the text.
        func blend(_ component: Double) -> Double { opacity * component + (1 - opacity) * text }
        let background = RGBColor(red: blend(color.red), green: blend(color.green), blue: blend(color.blue))
        return contrastRatio(relativeLuminance(background), relativeLuminance(RGBColor(red: text, green: text, blue: text)))
    }

    /// WCAG 2 relative luminance of an sRGB color.
    static func relativeLuminance(_ color: RGBColor) -> Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    static func contrastRatio(_ first: Double, _ second: Double) -> Double {
        (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
}
