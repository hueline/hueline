import Foundation

/// The color macOS uses for menu bar text and icons on one display.
enum MenuBarTextColor: String, Sendable, CaseIterable {
    /// White text: macOS judged the area behind the menu bar to be dark.
    case light
    /// Black text: macOS judged the area behind the menu bar to be light.
    case dark
}
