import AppKit

/// The pages of System Settings with the two macOS settings that can hide the
/// theme behind an opaque menu bar.
@MainActor
enum SystemSettings {
    /// Accessibility → Display, with "Reduce transparency".
    static func openReduceTransparency() {
        open("com.apple.Accessibility-Settings.extension?Seeing_Display")
    }

    /// Menu Bar, with "Show menu bar background".
    static func openMenuBar() {
        open("com.apple.ControlCenter-Settings.extension")
    }

    private static func open(_ page: String) {
        guard let url = URL(string: "x-apple.systempreferences:" + page) else { return }
        NSWorkspace.shared.open(url)
    }
}
