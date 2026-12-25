import AppKit
import Observation
import SwiftUI

/// Whether the panel is being used with the keyboard. The focus ring is shown
/// only then: opening the panel or clicking in it with the mouse shows none.
@MainActor
@Observable
final class KeyboardUse {
    fileprivate(set) var isActive = false
    /// Counts the Tabs that only showed the focus ring.
    fileprivate(set) var firstTabs = 0
    /// Where the focus is or is about to be. SwiftUI's own focus state changes
    /// only with the next update, too late for keys that are pressed quickly.
    @ObservationIgnored var wantedStop: PanelStop?
}

/// The window of Hueline's panel: borderless, with the system's menu material,
/// placed right under the menu bar.
///
/// It never activates Hueline (the app in front stays in front) but can become
/// the key window, so the keyboard works. Its class is unrelated to the status
/// item window, so `MenuBarState` cannot mistake it for the menu bar icon.
final class HuelinePanel: NSPanel {
    private static let cornerRadius: CGFloat = 12
    /// Gap between the menu bar and the panel, and to the screen edges.
    private static let menuBarGap: CGFloat = 5
    private static let screenMargin: CGFloat = 8

    /// Called when the user presses Esc.
    var onEscape: (() -> Void)?

    private let keyboard: KeyboardUse

    init(keyboard: KeyboardUse, content: some View) {
        self.keyboard = keyboard
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        level = .popUpMenu
        // Also usable while a full-screen app is in front.
        collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        title = "Hueline"

        let background = NSVisualEffectView()
        background.material = .menu
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask

        let hosting = NSHostingView(rootView: content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                // Not during SwiftUI's layout pass.
                DispatchQueue.main.async { self?.fit(contentHeight: height) }
            }
            .frame(maxHeight: .infinity, alignment: .top))
        let size = hosting.fittingSize
        // Both start at the final size: autoresizing would add any difference.
        background.frame = NSRect(origin: .zero, size: size)
        hosting.frame = background.bounds
        hosting.autoresizingMask = [.width, .height]
        background.addSubview(hosting)
        contentView = background
        setContentSize(size)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// SwiftUI tells VoiceOver about focus and value changes only after its
    /// accessibility elements have been asked for once. Asking right away
    /// makes sure that the first Tab in a new panel is not missed.
    override func becomeKey() {
        super.becomeKey()
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        for view in contentView?.subviews ?? [] { _ = view.accessibilityChildren() }
    }

    /// Esc closes the panel whatever has the keyboard focus. Tab, Space,
    /// Return and the arrow keys show the focus ring, a click hides it.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            if event.keyCode == Key.escape {
                onEscape?()
                return
            }
            if !keyboard.isActive, Key.focusKeys.contains(event.keyCode) {
                keyboard.isActive = true
                // The first Tab goes to where the focus already is (the
                // selected theme) instead of past it. The other keys act.
                if event.keyCode == Key.tab {
                    keyboard.firstTabs += 1
                    return
                }
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            keyboard.isActive = false
        default:
            break
        }
        super.sendEvent(event)
    }

    /// Virtual key codes; the same on every keyboard layout.
    private enum Key {
        static let escape: UInt16 = 53
        static let tab: UInt16 = 48
        /// Tab, Space, Return, Enter and the arrow keys.
        static let focusKeys: Set<UInt16> = [tab, 49, 36, 76, 123, 124, 125, 126]
    }

    /// Places the panel under `menuBar`, centered on `anchorX` but always
    /// fully inside `screenFrame`.
    func place(under menuBar: NSRect, anchorX: CGFloat, screenFrame: NSRect) {
        let lowest = screenFrame.minX + Self.screenMargin
        let highest = max(lowest, screenFrame.maxX - Self.screenMargin - frame.width)
        let x = min(max(anchorX - frame.width / 2, lowest), highest)
        setFrameOrigin(NSPoint(x: x.rounded(), y: (menuBar.minY - Self.menuBarGap - frame.height).rounded()))
    }

    /// Follows the contents when a line appears or disappears while the panel
    /// is open. The top edge stays under the menu bar.
    private func fit(contentHeight: CGFloat) {
        let height = contentHeight.rounded(.up)
        guard contentView != nil, height > 0, abs(height - frame.height) >= 1 else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
        invalidateShadow()
    }

    /// A stretchable rounded rectangle; it also shapes the window's shadow.
    private static var roundedMask: NSImage {
        let side = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }
}
