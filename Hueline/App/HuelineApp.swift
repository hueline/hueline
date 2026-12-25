import AppKit

/// Hueline runs as a menu bar–only app (LSUIElement = YES, no Dock icon).
///
/// It uses the AppKit app lifecycle: there is no window or menu scene to
/// declare, only the menu bar icon, the panel it opens and the settings window.
@main
enum HuelineApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // The application does not keep its delegate alive.
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlay: OverlayController?
    private var statusItem: StatusItemController?
    private var settings: SettingsWindowController?
    /// Nil in builds without a feed address and a public key.
    private var updater: Updater?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let overlay = OverlayController()
        let updater = Updater()
        let settings = SettingsWindowController(overlay: overlay, updater: updater)
        self.overlay = overlay
        self.settings = settings
        self.updater = updater
        statusItem = StatusItemController(overlay: overlay, updater: updater) { settings.show(on: $0) }
    }

    /// Opening Hueline again while it runs (Finder, Spotlight) shows the
    /// settings, so it can be reached even when its icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settings?.show(on: NSScreen.main)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Quitting in the middle of a drag.
        overlay?.isDraggingIntensity = false
    }
}
