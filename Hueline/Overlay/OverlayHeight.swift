import CoreGraphics

/// How tall the overlay is, from the sizes macOS reports for a screen.
///
/// A pure calculation without any screen, so `scripts/check-overlay-height.sh`
/// can check displays that are not available for testing.
enum OverlayHeight {
    /// The menu bar of a notched display is about 1 pt taller than the notch.
    /// A larger difference than this means there is no notch the overlay
    /// should line up with.
    static let maximumNotchDifference: CGFloat = 2

    /// - Parameters:
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top`; 0 on a display without
    ///     a camera in the screen area.
    ///   - menuBarHeight: height of the menu bar while it is shown.
    ///
    /// - **Notch**: the overlay ends where the safe area ends, so no color
    ///   shows under the notch or under panels drawn in line with it.
    /// - **Camera cutout** (menu bar clearly taller than the safe area) and
    ///   **displays without a camera**: the overlay covers the whole menu bar;
    ///   ending at the safe area would leave an uncolored strip below it.
    static func height(safeAreaTop: CGFloat, menuBarHeight: CGFloat) -> CGFloat {
        guard safeAreaTop > 0, safeAreaTop < menuBarHeight,
              menuBarHeight - safeAreaTop <= maximumNotchDifference
        else { return menuBarHeight }
        return safeAreaTop
    }
}
