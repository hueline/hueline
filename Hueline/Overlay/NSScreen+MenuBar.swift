import AppKit

extension NSScreen {
    /// Stable identifier of the display behind this screen.
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// Space reserved for the menu bar at the top of the screen, in points.
    ///
    /// The visible frame excludes the menu bar (the Dock is never at the top),
    /// so the gap at the top is the menu bar height, including the notch area.
    /// Note: when the menu bar hides automatically, notched displays still
    /// reserve the notch area (32 pt), so a non-zero value does not prove that
    /// the menu bar is visible.
    var reservedMenuBarHeight: CGFloat {
        max(0, frame.maxY - visibleFrame.maxY)
    }

    /// This screen's frame in Core Graphics window coordinates (origin at the
    /// top-left of the main display, y pointing down), as used by
    /// `CGWindowListCopyWindowInfo`.
    var cgFrame: CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? frame.height
        return CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
    }
}
