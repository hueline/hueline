import SwiftUI

/// One line above the themes while "Reduce transparency" is on: macOS then
/// draws an opaque menu bar over the theme, and Hueline would look broken.
///
/// "Show menu bar background" has the same effect, but macOS has no documented
/// way to read it, so it is not detected; the settings window has a permanent
/// "Theme not visible?" line for it.
struct HiddenThemeNotice: View {
    let focus: PanelFocus

    var body: some View {
        HStack(spacing: 6) {
            Text("A macOS setting is hiding your theme.")
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            Button("Open Settings…") { SystemSettings.openReduceTransparency() }
                .controlSize(.small)
                .fixedSize()
                .keyboardStop(.hiddenThemeNotice, focus)
                .accessibilityHint("Opens Accessibility, Display in System Settings")
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .contain)
    }
}
