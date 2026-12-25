import AppKit
import Observation
import os

private let logger = Logger(subsystem: "io.github.hueline.Hueline", category: "Overlay")

/// Decides when and where overlays are shown.
///
/// Keeps one overlay window per display that has a menu bar, places it over
/// that menu bar, and shows it only while the menu bar is on screen. Driven
/// entirely by system notifications: nothing runs while nothing changes.
@MainActor
@Observable
final class OverlayController {
    /// The user's choices: read once at launch, before the first overlay is
    /// drawn, and saved on every change.
    private var settings: SavedSettings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings, whileDragging: isDraggingIntensity)
            if settings.isEnabled != oldValue.isEnabled { update() }
            // An intensity change skips the cross-fade, so the menu bar
            // follows the slider.
            applyStyles(animated: settings.opacityLevel == oldValue.opacityLevel || settings.themeID != oldValue.themeID)
        }
    }

    var isEnabled: Bool {
        get { settings.isEnabled }
        set { settings.isEnabled = newValue }
    }

    /// Built-in themes, the default theme first. Loaded once at launch.
    let themes: [Theme]

    var selectedThemeID: Theme.ID {
        get { settings.themeID }
        set { settings.themeID = newValue }
    }

    var selectedTheme: Theme {
        themes.first { $0.id == selectedThemeID } ?? Theme.default
    }

    /// How far every theme is moved from its own opacity toward opaque. One
    /// setting for all themes.
    var opacityLevel: OpacityLevel {
        get { settings.opacityLevel }
        set { settings.opacityLevel = newValue }
    }

    /// Set while the Intensity slider is being dragged, so that not every stop
    /// on the way is saved. The last one is saved when the drag ends.
    @ObservationIgnored var isDraggingIntensity = false {
        didSet {
            if !isDraggingIntensity { store.savePending() }
        }
    }

    /// Back to the state of a first launch: theme, Intensity and on/off.
    func resetToDefaults() { settings = SavedSettings() }

    /// Set while the menu bar icon is highlighted (panel open): detected text
    /// colors are kept as they are, and read again afterwards.
    @ObservationIgnored var isTextColorReadingPaused: Bool {
        get { textColorMonitor.isPaused }
        set { textColorMonitor.isPaused = newValue }
    }

    /// Settled menu bar text color per display, as detected.
    private(set) var textColors: [CGDirectDisplayID: MenuBarTextColor] = [:]

    #if DEBUG
    /// Debug only: use this variant on every display instead of the detected
    /// one. Never saved.
    var forcedTextColor: MenuBarTextColor? {
        didSet {
            if forcedTextColor != oldValue { applyStyles(animated: true) }
        }
    }

    /// Debug only: show the panel's line about a hidden theme without turning
    /// on "Reduce transparency". Never saved.
    var simulatesHiddenTheme = false
    #endif

    /// One overlay window per display, keyed by display ID.
    @ObservationIgnored private var windows: [CGDirectDisplayID: OverlayWindow] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var presentationObservation: NSKeyValueObservation?
    @ObservationIgnored private var updateIsScheduled = false
    @ObservationIgnored private var scheduledFadeIn = false
    @ObservationIgnored private let textColorMonitor = MenuBarTextColorMonitor()
    @ObservationIgnored private let store: SettingsStore

    init(store: SettingsStore = SettingsStore()) {
        let themes = ThemeLibrary.builtInThemes { message in
            logger.error("\(message, privacy: .public)")
        }
        self.themes = themes
        self.store = store
        settings = store.load(themeIDs: Set(themes.map(\.id)))
        #if DEBUG
        logger.info("Themes: \(self.themes.map(\.id).joined(separator: ", "), privacy: .public)")
        #endif

        let center = NotificationCenter.default
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        // Resolution, arrangement, displays added/removed, mirroring, main
        // display moved, menu bar auto-hide or Dock changes.
        observe(center, NSApplication.didChangeScreenParametersNotification)
        // Displays can be rearranged while the Mac sleeps.
        observe(workspaceCenter, NSWorkspace.didWakeNotification)
        // Back from another user account (fast user switching).
        observe(workspaceCenter, NSWorkspace.sessionDidBecomeActiveNotification)
        // Switching Spaces or apps.
        observe(workspaceCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(workspaceCenter, NSWorkspace.didActivateApplicationNotification)

        // The menu bar slid in or out: Hueline's status item window becomes
        // visible or occluded. Other windows (including overlays) are ignored.
        observeStatusItemWindow(NSWindow.didChangeOcclusionStateNotification, fadeIn: true)
        // The status item window is placed in the menu bar shortly after launch
        // (and moves when other menu bar icons come and go).
        observeStatusItemWindow(NSWindow.didMoveNotification, fadeIn: false)

        // Auto-hide mode on the desktop changes the presentation options.
        presentationObservation = NSApplication.shared.observe(
            \.currentSystemPresentationOptions
        ) { [weak self] _, _ in
            Task { @MainActor in self?.scheduleUpdate() }
        }

        textColorMonitor.onChange = { [weak self] in self?.applyStyles(animated: true) }

        update()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleUpdate() }
        })
    }

    private func observeStatusItemWindow(_ name: Notification.Name, fadeIn: Bool) {
        observers.append(NotificationCenter.default.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] notification in
            let className = notification.object.map { String(describing: type(of: $0)) } ?? ""
            guard MenuBarState.isStatusItemWindowClass(className) else { return }
            MainActor.assumeIsolated { self?.scheduleUpdate(fadeIn: fadeIn) }
        })
    }

    /// Coalesces bursts of notifications (one menu bar slide reports several
    /// status item windows) into a single update on the next run loop turn.
    private func scheduleUpdate(fadeIn: Bool = false) {
        scheduledFadeIn = scheduledFadeIn || fadeIn
        guard !updateIsScheduled else { return }
        updateIsScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let fadeIn = self.scheduledFadeIn
                self.updateIsScheduled = false
                self.scheduledFadeIn = false
                self.update(fadeIn: fadeIn)
            }
        }
    }

    /// Brings the overlay windows in line with the screens and menu bars.
    /// - Parameter fadeIn: fade in briefly when an overlay appears, to match
    ///   the menu bar sliding in.
    private func update(fadeIn: Bool = false) {
        let states = MenuBarState.current()
        let wantedIDs = Set(states.map(\.displayID))

        textColorMonitor.refresh(
            statusItemWindows: states.compactMap(\.statusItemWindow),
            displaysWithMenuBar: wantedIDs
        )
        syncTextColors()

        // Remove windows of displays that are gone or have no menu bar.
        for (id, window) in windows where !wantedIDs.contains(id) {
            window.orderOut(nil)
            windows[id] = nil
        }

        for state in states {
            let window = windows[state.displayID] ?? OverlayWindow(style: style(for: state.displayID))
            windows[state.displayID] = window

            // Never leave a colored strip where the menu bar is not shown.
            guard isEnabled, state.isShown else {
                window.orderOut(nil)
                continue
            }
            let frame = state.overlayFrame
            if window.frame != frame {
                window.setFrame(frame, display: false)
            }
            window.fadesBottomEdge = frame.height < state.frame.height
            if !window.isVisible {
                window.show(fadeIn: fadeIn)
            }
        }

        applyStyles(animated: true)

        #if DEBUG
        logger.info("""
            Overlays: enabled=\(self.isEnabled) \
            \(states.map(self.describe).joined(separator: "; "), privacy: .public)
            """)
        #endif
    }

    #if DEBUG
    private func describe(_ state: MenuBarState) -> String {
        "\(state.displayID): shown=\(state.isShown) follows=\(state.followsMenuBar) "
            + "text=\(textColor(for: state.displayID).rawValue) \(NSStringFromRect(state.frame))"
            + (state.safeAreaTop > 0 ? " safeAreaTop=\(state.safeAreaTop) overlay=\(NSStringFromRect(state.overlayFrame))" : "")
    }
    #endif

    /// The text color whose variant is used on a display: forced (Debug), else
    /// detected, else the color detected on another display, else white text.
    func textColor(for displayID: CGDirectDisplayID) -> MenuBarTextColor {
        #if DEBUG
        if let forcedTextColor { return forcedTextColor }
        #endif
        let detected = textColors
        return detected[displayID]
            ?? NSScreen.screens.first?.displayID.flatMap { detected[$0] }
            ?? detected.values.sorted { $0.rawValue < $1.rawValue }.first
            ?? .light
    }

    private func style(for displayID: CGDirectDisplayID) -> OverlayStyle {
        opacityLevel.applied(to: selectedTheme.style(for: textColor(for: displayID)))
    }

    /// Gives every overlay the selected theme's variant for its display's
    /// menu bar text color. Windows that already show it are left alone.
    private func applyStyles(animated: Bool) {
        syncTextColors()
        for (displayID, window) in windows {
            window.setStyle(style(for: displayID), animated: animated)
        }
    }

    /// Copies the detected colors into the observed property the panel uses.
    private func syncTextColors() {
        if textColors != textColorMonitor.colors { textColors = textColorMonitor.colors }
    }
}
