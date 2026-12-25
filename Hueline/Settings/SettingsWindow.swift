import AppKit
import SwiftUI

/// The settings window. Hueline has no main menu, so the window handles ⌘W
/// itself.
final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Caps Lock counts as a modifier and makes the letter uppercase.
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Opens the settings window, at most one at a time.
///
/// Like the panel, the window and its views exist only while it is open.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let overlay: OverlayController
    private let updater: Updater?
    private var window: SettingsWindow?
    private var launchAtLogin: LaunchAtLogin?

    init(overlay: OverlayController, updater: Updater?) {
        self.overlay = overlay
        self.updater = updater
    }

    /// Brings the settings window to the front. A new window is centered on
    /// `screen`; an open one stays where it is.
    func show(on screen: NSScreen?) {
        let window = window ?? makeWindow(on: screen)
        self.window = window
        // Not `activate()`: macOS ignored that request when it came from the
        // panel, and the window opened without the keyboard.
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Also in front when macOS does not let Hueline become active.
        window.orderFrontRegardless()
    }

    private func makeWindow(on screen: NSScreen?) -> SettingsWindow {
        let launchAtLogin = LaunchAtLogin()
        self.launchAtLogin = launchAtLogin

        let content = NSHostingController(rootView: SettingsView(overlay: overlay, launchAtLogin: launchAtLogin, updater: updater))
        // The window grows when a message appears.
        content.sizingOptions = .preferredContentSize
        let window = SettingsWindow(contentViewController: content)
        window.styleMask = [.titled, .closable]
        window.title = "Hueline Settings"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        // Opens on the Space in use, also next to a full-screen app.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.setContentSize(content.view.fittingSize)
        if let area = (screen ?? NSScreen.main)?.visibleFrame {
            window.setFrameOrigin(NSPoint(
                x: (area.midX - window.frame.width / 2).rounded(),
                y: (area.midY - window.frame.height / 2 + area.height / 8).rounded()
            ))
        }
        return window
    }

    /// The user may have changed the login item in System Settings meanwhile.
    func windowDidBecomeKey(_ notification: Notification) { launchAtLogin?.refresh() }

    func windowWillClose(_ notification: Notification) {
        let closed = window
        window?.delegate = nil
        window = nil
        launchAtLogin = nil
        NSApplication.shared.returnFocusIfWindowless(closing: closed)
    }
}
