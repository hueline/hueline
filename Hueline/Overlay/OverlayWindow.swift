import AppKit

/// The borderless, transparent, click-through window that sits behind the
/// menu bar of one display.
///
/// Window level: `mainMenu - 1` (23), chosen in the Step 1 feasibility test.
/// It is behind the system menu bar (text and icons stay on top) but above
/// normal and floating app windows, so app windows cannot cover the layer.
final class OverlayWindow: NSPanel {
    static let windowLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)

    /// Visible on every Space, hidden by Mission Control/Exposé, skipped by
    /// window cycling, and never shown on full-screen Spaces: macOS draws an
    /// opaque menu bar background there, and no strip may be left behind.
    static let collectionBehavior: NSWindow.CollectionBehavior =
        [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]

    /// Duration of the fade when the menu bar slides in.
    private static let fadeInDuration: TimeInterval = 0.2

    private let overlayView: OverlayView

    /// Changes the style; `animated` cross-fades while the window is on screen.
    func setStyle(_ style: OverlayStyle, animated: Bool) {
        overlayView.setStyle(style, animated: animated)
    }

    /// Fades out the bottom edge (notched displays).
    var fadesBottomEdge: Bool {
        get { overlayView.fadesBottomEdge }
        set { overlayView.fadesBottomEdge = newValue }
    }

    init(style: OverlayStyle) {
        overlayView = OverlayView(style: style)
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        contentView = overlayView
        level = Self.windowLevel
        collectionBehavior = Self.collectionBehavior
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
    }

    /// Orders the window in, optionally fading in with the menu bar.
    func show(fadeIn: Bool) {
        orderFrontRegardless()
        if fadeIn { overlayView.fadeIn(duration: Self.fadeInDuration) }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// AppKit normally pushes windows out from under the menu bar; keep our frame.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func isAccessibilityElement() -> Bool { false }
}
