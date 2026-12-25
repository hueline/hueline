import Foundation

/// A menu bar theme: one style for white menu bar text and one for black.
///
/// Built-in themes are JSON files in `Hueline/Themes/BuiltIn/`, one file per
/// theme. The same format is meant to become the `.hueline` sharing format,
/// so it is kept small and readable. Example:
///
/// ```json
/// {
///   "formatVersion": 1,
///   "id": "example",
///   "name": "Example",
///   "category": "minimal",
///   "author": "Hueline",
///   "version": "1.0",
///   "forLightText": { "fill": { "type": "solid", "color": "#26292E" }, "opacity": 0.7 },
///   "forDarkText":  { "fill": { "type": "solid", "color": "#CDD2D9" }, "opacity": 0.62 }
/// }
/// ```
///
/// The built-in themes use soft gradients of a few tones of one color family
/// (also the "solid" looking ones), so the theme's own tones stay dominant
/// over colorful wallpapers.
struct Theme: Equatable, Sendable, Identifiable, Codable {
    /// Highest theme file format this version of Hueline can read.
    static let supportedFormatVersion = 1

    /// Version of the file format (not of the theme). Files with a newer
    /// format are skipped instead of being misread.
    var formatVersion: Int

    /// Stable identifier, used to remember the selected theme. Lowercase
    /// letters, digits and hyphens.
    var id: String
    var name: String
    var category: Category
    var author: String
    /// The theme's own version, chosen by its author (for example "1.0").
    var version: String

    /// Used while macOS draws **white** menu bar text (dark wallpaper behind
    /// the menu bar), so this style is dark.
    var forLightText: OverlayStyle
    /// Used while macOS draws **black** menu bar text (light wallpaper behind
    /// the menu bar), so this style is light.
    var forDarkText: OverlayStyle

    enum Category: String, Sendable, Codable, CaseIterable {
        case minimal, gradient, retro, playful

        var displayName: String { rawValue.capitalized }
    }

    func style(for textColor: MenuBarTextColor) -> OverlayStyle {
        switch textColor {
        case .light: forLightText
        case .dark: forDarkText
        }
    }
}

extension Theme {
    enum LoadError: Error, CustomStringConvertible {
        case unsupportedFormat(Int)
        case invalidID(String)
        case emptyName

        var description: String {
            switch self {
            case .unsupportedFormat(let version):
                "Format version \(version) is not supported (this Hueline reads up to \(Theme.supportedFormatVersion))"
            case .invalidID(let id):
                "ID \"\(id)\" must be non-empty and use only lowercase letters, digits and hyphens"
            case .emptyName:
                "Name must not be empty"
            }
        }
    }

    /// Decodes and validates one theme file.
    static func decode(from data: Data) throws -> Theme {
        let theme = try JSONDecoder().decode(Theme.self, from: data)
        guard (1...supportedFormatVersion).contains(theme.formatVersion) else {
            throw LoadError.unsupportedFormat(theme.formatVersion)
        }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
        guard !theme.id.isEmpty, theme.id.allSatisfy(allowed.contains) else { throw LoadError.invalidID(theme.id) }
        guard !theme.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw LoadError.emptyName }
        return theme
    }

    /// The default theme, Midnight Blue: a soft gradient of deep night blues
    /// (light-text style) and clear indigo blues (dark-text style). It is
    /// defined in code, not in a file, so Hueline always has a working theme
    /// even if a theme file is missing or broken.
    static let `default` = Theme(
        formatVersion: 1,
        id: "midnight-blue",
        name: "Midnight Blue",
        category: .minimal,
        author: "Hueline",
        version: "1.0",
        forLightText: OverlayStyle(
            fill: .linearGradient(angle: 90, stops: [
                OverlayStyle.GradientStop(color: RGBColor(hex: "#1D2C7A")!, position: 0),
                OverlayStyle.GradientStop(color: RGBColor(hex: "#1D3A8B")!, position: 0.5),
                OverlayStyle.GradientStop(color: RGBColor(hex: "#173260")!, position: 1),
            ]),
            opacity: 0.73
        ),
        forDarkText: OverlayStyle(
            fill: .linearGradient(angle: 90, stops: [
                OverlayStyle.GradientStop(color: RGBColor(hex: "#A3AEF6")!, position: 0),
                OverlayStyle.GradientStop(color: RGBColor(hex: "#8C9FF4")!, position: 0.5),
                OverlayStyle.GradientStop(color: RGBColor(hex: "#A6A8F3")!, position: 1),
            ]),
            opacity: 0.75
        )
    )
}
