import AppKit
import CoreGraphics

/// What the system menu bar is doing on one screen, as far as Hueline can
/// tell without extra permissions.
struct MenuBarState {
    let displayID: CGDirectDisplayID

    /// Where the menu bar is when it is shown, in global screen coordinates.
    let frame: NSRect

    /// Whether the menu bar is on screen right now.
    let isShown: Bool

    /// True when Hueline's status item is in this screen's menu bar, so
    /// `isShown` follows the menu bar sliding in and out (auto-hide modes).
    let followsMenuBar: Bool

    /// Hueline's status item window in this screen's menu bar, if any. Its
    /// appearance tells which text color macOS uses in this menu bar.
    let statusItemWindow: NSWindow?

    /// Height of the screen's top safe area (`NSScreen.safeAreaInsets.top`):
    /// the part beside a notch or camera cutout, 0 on displays without one.
    let safeAreaTop: CGFloat
}

extension MenuBarState {
    /// Where the overlay goes: the menu bar's frame, except on notched
    /// displays, where it is only as tall as the notch (top-aligned). The
    /// height comes from `OverlayHeight`.
    ///
    /// Third-party notch apps draw panels in line with the notch, often wider
    /// than it. The menu bar is 1 pt taller than the notch, so a full-height
    /// overlay left a colored row under the part of such a panel that sticks
    /// out past the notch. One fixed rule covers every such app without
    /// watching their windows: the overlay ends where the notch ends. Behind
    /// the notch the color is drawn but not visible (camera housing), so the
    /// notch's own outline shapes the edge; no mask or corner radius needed.
    var overlayFrame: NSRect {
        let height = OverlayHeight.height(safeAreaTop: safeAreaTop, menuBarHeight: frame.height)
        return NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
    }
}

extension MenuBarState {
    /// Last known full menu bar height per display. The system menu bar
    /// window leaves the window list while it is slid away.
    @MainActor private static var knownHeights: [CGDirectDisplayID: CGFloat] = [:]

    /// Reads the current menu bar state of every screen that has a menu bar.
    ///
    /// Full-screen Spaces are not handled here: overlays never appear there
    /// (`.fullScreenNone`), because macOS draws an opaque menu bar background
    /// in full screen that would hide the overlay anyway.
    ///
    /// Signals (all public, no permissions):
    /// - **Hueline's status item window** (its menu bar icon) is reported as
    ///   occluded while the menu bar is slid away and visible again when it
    ///   slides in. `NSWindow.didChangeOcclusionStateNotification` reports the
    ///   change, so nothing is polled.
    /// - **Auto-hide is on** for a screen when any of these holds (none of
    ///   them depends on which app is frontmost):
    ///   - the space macOS reserves at the top is smaller than the menu bar
    ///     (0 on regular displays, the 32 pt notch area on notched ones);
    ///   - the system `Menubar` window is not on screen (slid away);
    ///   - presentation options say auto-hide.
    /// - **Window list** (owner, layer and bounds only): the system `Menubar`
    ///   window gives the exact menu bar height.
    @MainActor
    static func current() -> [MenuBarState] {
        let windows = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        let options = NSApplication.shared.currentSystemPresentationOptions
        let presentationAutoHides = options.contains(.autoHideMenuBar) || options.contains(.hideMenuBar)

        return NSScreen.screens.compactMap { screen in
            guard let displayID = screen.displayID else { return nil }
            let statusWindow = statusItemWindow(on: screen)
            let systemMenuBarHeight = systemMenuBarHeight(on: screen, in: windows)
            if let systemMenuBarHeight { knownHeights[displayID] = systemMenuBarHeight }
            let reserved = screen.reservedMenuBarHeight

            // A screen has a menu bar if macOS reserves space for it, shows a
            // system menu bar window on it, or Hueline's icon is on it.
            guard reserved > 0 || systemMenuBarHeight != nil || statusWindow != nil else { return nil }

            let height = knownHeights[displayID] ?? max(reserved, NSStatusBar.system.thickness)
            let frame = NSRect(
                x: screen.frame.minX, y: screen.frame.maxY - height,
                width: screen.frame.width, height: height
            )

            let autoHides = reserved < height || systemMenuBarHeight == nil || presentationAutoHides
            let isShown: Bool
            if let statusWindow {
                // Where the menu bar cannot hide, stay visible even if the icon
                // reports occluded (macOS may have collapsed or hidden it).
                isShown = !autoHides || statusWindow.occlusionState.contains(.visible)
            } else {
                // No live signal: stay hidden wherever the menu bar can hide.
                isShown = !autoHides
            }

            return MenuBarState(
                displayID: displayID, frame: frame,
                isShown: isShown, followsMenuBar: statusWindow != nil,
                statusItemWindow: statusWindow, safeAreaTop: screen.safeAreaInsets.top
            )
        }
    }

    /// True for a notification object that is a status item window.
    nonisolated static func isStatusItemWindowClass(_ className: String) -> Bool {
        className.contains("NSStatusBarWindow")
    }

    /// Hueline's own status item window in the menu bar of `screen`.
    @MainActor
    private static func statusItemWindow(on screen: NSScreen) -> NSWindow? {
        let topBand = screen.frame.maxY - 60
        return NSApplication.shared.windows.first { window in
            isStatusItemWindowClass(String(describing: type(of: window)))
                && window.frame.minY >= topBand
                && window.frame.minX >= screen.frame.minX
                && window.frame.maxX <= screen.frame.maxX
        }
    }

    /// Height of the on-screen system `Menubar` window on `screen` (owner
    /// "Window Server", main menu level), or nil if it is not on screen.
    private static func systemMenuBarHeight(on screen: NSScreen, in windows: [[String: Any]]) -> CGFloat? {
        let target = screen.cgFrame
        let mainMenuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        for info in windows {
            guard
                (info[kCGWindowOwnerName as String] as? String) == "Window Server",
                (info[kCGWindowLayer as String] as? Int) == mainMenuLevel,
                let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                bounds.width == target.width,
                bounds.minX == target.minX,
                bounds.height > 0,
                // Displays can be stacked with the same width. The menu bar
                // moves by at most its own height while it slides in or out.
                abs(bounds.minY - target.minY) <= bounds.height
            else { continue }
            return bounds.height
        }
        return nil
    }
}
