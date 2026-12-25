import AppKit
import os

/// Hueline's menu bar icon, and the panel it opens.
///
/// Why an `NSStatusItem` instead of SwiftUI's `MenuBarExtra`: the text color
/// detection and the overlay's visibility both depend on the icon's window, so
/// Hueline must know exactly when the icon is highlighted, on which display it
/// was clicked and when the panel closes. `MenuBarExtra` reports none of that.
///
/// Opening:
/// - macOS 27 and later start an *expanded interface session* when the icon is
///   clicked and treat the panel like an open menu
///   (`NSStatusItemExpandedInterfaceDelegate`).
/// - Earlier versions, and presses that do not come from the mouse (such as
///   VoiceOver), send the button's action.
///
/// Closing with the icon: every click on the icon is reported exactly once, by
/// one of two sources (seen in the logs of real clicks on macOS 27.3):
/// - while a session is running, macOS reports nothing for a click on the icon,
///   so the open panel's mouse monitor handles it;
/// - without a session, the icon reports the click itself (a new session or
///   the action), so the monitor leaves it alone.
///
/// The panel exists only while it is open. Its event monitor and observers go
/// away with it, so a closed panel costs nothing.
@MainActor
final class StatusItemController: NSObject {
    private let overlay: OverlayController
    private let updater: Updater?
    private let item: NSStatusItem
    /// Opens the settings window on the given screen.
    private let openSettings: (NSScreen?) -> Void

    private var panel: HuelinePanel?
    /// The display whose menu bar the open panel belongs to.
    private var panelDisplayID: CGDirectDisplayID?
    private var clickMonitor: Any?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    /// When the panel was opened, on the clock of `NSEvent.timestamp`.
    private var openedAt: TimeInterval = 0

    #if DEBUG
    private let logger = Logger(subsystem: "io.github.hueline.Hueline", category: "Panel")
    private lazy var debugMenu = DebugMenu(overlay: overlay)
    #endif

    init(overlay: OverlayController, updater: Updater?, openSettings: @escaping (NSScreen?) -> Void) {
        self.overlay = overlay
        self.updater = updater
        self.openSettings = openSettings
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = item.button {
            let icon = NSImage(resource: .menuBarIcon)
            // A template: macOS draws it black or white, like the menu bar text.
            icon.isTemplate = true
            icon.accessibilityDescription = "Hueline"
            button.image = icon
            button.setAccessibilityLabel("Hueline")
            button.target = self
            button.action = #selector(buttonPressed)
        }
        if #available(macOS 27.0, *) { item.expandedInterfaceDelegate = self }
    }

    // MARK: Icon

    @objc private func buttonPressed() { iconPressed(from: "button action") }

    /// A press of the icon: closes the panel if it is open in that menu bar,
    /// opens it there otherwise. `startedSession`: macOS has just started a
    /// session for this press.
    private func iconPressed(from source: String, startedSession: Bool = false) {
        let location = panelLocation()
        let wasOpenHere = panel != nil && panelDisplayID == location?.displayID
        log("\(source): panel \(panel == nil ? "closed" : wasOpenHere ? "open here" : "open elsewhere")")
        // The new session belongs to the panel that opens next.
        close(endingSession: !startedSession)

        #if DEBUG
        // Option-click opens the Debug tools instead of the panel.
        if NSEvent.modifierFlags.contains(.option) {
            DispatchQueue.main.async { [self] in
                endSession()
                if let button = item.button { debugMenu.show(under: button) }
            }
            return
        }
        #endif

        if !wasOpenHere, let location {
            open(at: location)
        } else {
            endSessionSoon()
        }
    }

    private func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        let text = message()
        logger.notice("\(text, privacy: .public)")
        #endif
    }

    // MARK: Panel

    private func open(at location: Location) {
        openedAt = ProcessInfo.processInfo.systemUptime
        // The highlighted icon must not be read as a text color.
        overlay.isTextColorReadingPaused = true

        let keyboard = KeyboardUse()
        let panel = HuelinePanel(keyboard: keyboard, content: PanelView(
            overlay: overlay, updater: updater, keyboard: keyboard, displayID: location.displayID,
            openSettings: { [weak self] in self?.settingsPressed(on: location.displayID) },
            showUpdate: { [weak self] in self?.updatePressed() }
        ))
        panel.onEscape = { [weak self] in self?.close(because: "Esc") }
        panel.place(under: location.menuBar, anchorX: location.icon.midX, screenFrame: location.screenFrame)
        self.panel = panel
        panelDisplayID = location.displayID
        startWatchingForDismissal()
        panel.makeKeyAndOrderFront(nil)
        // After the click: the button removes its own highlight when it ends.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel != nil else { return }
            self.item.button?.highlight(true)
        }
        log("Panel opened on display \(location.displayID) at \(NSStringFromRect(panel.frame))")
    }

    private func settingsPressed(on displayID: CGDirectDisplayID) {
        // The window first, so the keyboard goes straight from the panel to it.
        openSettings(NSScreen.screens.first { $0.displayID == displayID })
        close(because: "settings")
    }

    private func updatePressed() {
        updater?.check()
        close(because: "update")
    }

    private func close(because reason: String = "icon", endingSession: Bool = true) {
        guard let panel else { return }
        // A drag cut short (by Esc, for example) may not report its end.
        overlay.isDraggingIntensity = false
        // Cleared first: ending the session calls back into this method.
        self.panel = nil
        panelDisplayID = nil
        stopWatchingForDismissal()
        panel.orderOut(nil)
        panel.onEscape = nil
        panel.contentView = nil
        item.button?.highlight(false)
        if endingSession { endSession() }
        // Reads the text color again once the icon has settled.
        overlay.isTextColorReadingPaused = false
        log("Panel closed (\(reason))")
    }

    private func endSession() {
        if #available(macOS 27.0, *) { item.expandedInterfaceSession?.cancel() }
    }

    private var isSessionRunning: Bool {
        if #available(macOS 27.0, *) { return item.expandedInterfaceSession != nil }
        return false
    }

    /// Ends a session macOS started for a press that did not open the panel.
    /// Not at once: this can run while macOS is still starting the session.
    private func endSessionSoon() {
        DispatchQueue.main.async { [weak self] in
            if let self, self.panel == nil { self.endSession() }
        }
    }

    private struct Location {
        let displayID: CGDirectDisplayID
        let menuBar: NSRect
        let screenFrame: NSRect
        /// The icon in this menu bar.
        let icon: NSRect
    }

    /// The icon's place in every menu bar. The icon has one window, in the menu
    /// bar of the active display; the other menu bars show a copy at the same
    /// distance from their right edge.
    private func iconLocations() -> [Location] {
        guard let window = item.button?.window?.frame else { return [] }
        let locations = MenuBarState.current().compactMap { state -> Location? in
            guard let screen = NSScreen.screens.first(where: { $0.displayID == state.displayID }) else { return nil }
            return Location(displayID: state.displayID, menuBar: state.frame, screenFrame: screen.frame, icon: window)
        }
        let home = locations.first { $0.menuBar.minX <= window.midX && window.midX < $0.menuBar.maxX && $0.menuBar.intersects(window) }
        return locations.map { location in
            guard let home, home.displayID != location.displayID else { return location }
            let x = location.menuBar.maxX - (home.menuBar.maxX - window.minX)
            let copy = NSRect(x: x, y: location.menuBar.minY, width: window.width, height: location.menuBar.height)
            return Location(
                displayID: location.displayID, menuBar: location.menuBar, screenFrame: location.screenFrame, icon: copy
            )
        }
    }

    /// The menu bar the icon was pressed in: the one under the mouse, else the
    /// one that holds the icon's window.
    private func panelLocation() -> Location? {
        let locations = iconLocations()
        return locations.first { $0.menuBar.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation) }
            ?? locations.first { $0.menuBar.intersects($0.icon) && $0.icon == item.button?.window?.frame }
            ?? locations.first
    }

    // MARK: Dismissal

    /// Closes the panel on a click outside it, when another app or another
    /// window of Hueline comes to the front, when its Space is left and when the
    /// displays change.
    private func startWatchingForDismissal() {
        // Clicks in other apps, the menu bar and the desktop. Watching the
        // mouse needs no permission (only watching the keyboard does).
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseDownOutsidePanel(at: event.timestamp) }
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        observe(workspaceCenter, NSWorkspace.didActivateApplicationNotification) { [weak self] in
            let current = NSWorkspace.shared.frontmostApplication?.processIdentifier
            if current != frontmost, current != ProcessInfo.processInfo.processIdentifier { self?.close(because: "another app came to the front") }
        }
        observe(workspaceCenter, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in
            if self?.panel?.isOnActiveSpace == false { self?.close(because: "Space changed") }
        }
        // The mouse monitor does not see clicks in Hueline's own windows.
        // Titled: the settings window and the updater's windows.
        observe(.default, NSWindow.didBecomeKeyNotification) { [weak self] in
            if NSApplication.shared.keyWindow?.styleMask.contains(.titled) == true {
                self?.close(because: "another Hueline window")
            }
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.close(because: "displays changed")
        }
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name, action: @escaping @MainActor @Sendable () -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        }
        observers.append((center, token))
    }

    private func stopWatchingForDismissal() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
    }

    /// A mouse press outside the open panel. `timestamp` is when it happened.
    func mouseDownOutsidePanel(at timestamp: TimeInterval) {
        // The click that opened the panel can still arrive here.
        guard panel != nil, timestamp > openedAt else { return }
        guard isMouseOnIcon(of: panelDisplayID) else {
            // Includes the icon in another menu bar: that click also starts a
            // session there, which opens the panel again on that display.
            close(because: "click outside")
            return
        }
        if isSessionRunning { iconPressed(from: "mouse monitor") }
    }

    private func isMouseOnIcon(of displayID: CGDirectDisplayID?) -> Bool {
        iconLocations().contains {
            $0.displayID == displayID && $0.icon.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation)
        }
    }
}

@available(macOS 27.0, *)
extension StatusItemController: @MainActor NSStatusItemExpandedInterfaceDelegate {
    func statusItem(
        _ statusItem: NSStatusItem, didBegin expandedInterfaceSession: NSStatusItemExpandedInterfaceSession
    ) {
        iconPressed(from: "session began", startedSession: true)
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        // Also called when Hueline ends the session itself; the panel is
        // already gone then.
        guard panel != nil else { return }
        // When the click also moves the icon to another display, macOS can end
        // the new session at once. The panel the user just asked for stays; the
        // next click on the icon is then reported as a new session.
        let age = ProcessInfo.processInfo.systemUptime - openedAt
        if age < 0.3, isMouseOnIcon(of: panelDisplayID) {
            log("session ended while opening, panel kept")
            return
        }
        close(because: "session ended by macOS")
    }
}
