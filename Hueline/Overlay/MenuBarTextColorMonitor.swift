import AppKit
import os

/// Reads the menu bar text color that macOS has already chosen, per display.
///
/// Method: macOS gives Hueline's status item button (its menu bar icon) the
/// same appearance as the menu bar it sits in: `darkAqua` while the menu bar
/// text is white, `aqua` while it is black. The button's `effectiveAppearance`
/// is observed with key-value observing, so nothing is polled and nothing runs
/// while the color does not change. No permissions, no private API.
///
/// Only the menu bar's own appearance counts. On every update the button
/// briefly takes the app's appearance (`aqua`/`darkAqua`, which follows the
/// system light/dark mode) and then the menu bar's vibrant appearance
/// (`vibrantLight` = black text, `vibrantDark` = white text). Non-vibrant
/// readings are ignored once a vibrant one has been seen, so system dark
/// mode cannot be mistaken for white menu bar text.
///
/// Hueline has one status item window, and macOS moves it into the menu bar
/// of the active display. While it moves, the button already takes the
/// appearance of the display it is moving to before the window reports the
/// new position, so a reading cannot be credited to a display at the moment
/// it arrives. Instead, every appearance change or window move restarts one
/// short timer (`settleDelay`); when the timer fires, the window has settled
/// and its current appearance is credited to the display it is on. Other
/// displays keep their last known color. This also absorbs the short flips
/// seen during wallpaper transitions. The timer exists only while something
/// is changing.
///
/// Highlighting the icon (while it is pressed or Hueline's panel is open) also
/// makes the button switch appearances about a dozen times. Nothing is read
/// during that time (`isPaused`, and highlighted buttons are skipped): the last
/// known color stays, and it is read again after the panel has closed.
@MainActor
final class MenuBarTextColorMonitor {
    /// Quiet time after the last appearance change or window move before the
    /// color is read and applied. Chosen from measurements.
    static let settleDelay: TimeInterval = 0.6

    /// Settled text color per display.
    private(set) var colors: [CGDirectDisplayID: MenuBarTextColor] = [:]

    /// Called after a settled color changed.
    var onChange: (() -> Void)?

    /// While true, appearance changes are ignored and `colors` stays as it is.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            if isPaused {
                settleWork?.cancel()
                settleWork = nil
            } else {
                scheduleSettle()
            }
        }
    }

    /// Status item buttons and their observations, keyed by the button.
    private var buttons: [ObjectIdentifier: NSView] = [:]
    private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var settleWork: DispatchWorkItem?
    /// Set once the menu bar's vibrant appearance has been seen. Until then
    /// (for example if a macOS version never uses it), plain `aqua` and
    /// `darkAqua` readings are accepted as a fallback.
    private var hasSeenVibrantAppearance = false

    #if DEBUG
    private let logger = Logger(subsystem: "io.github.hueline.Hueline", category: "TextColor")
    private var lastRawChange: Date?
    #endif

    /// Attaches to Hueline's status item windows and forgets displays that
    /// no longer have a menu bar. Call whenever the menu bars change
    /// (including when the status item window moves).
    func refresh(statusItemWindows: [NSWindow], displaysWithMenuBar: Set<CGDirectDisplayID>) {
        var current: [ObjectIdentifier: NSView] = [:]
        for window in statusItemWindows {
            if let button = Self.statusItemButton(in: window) { current[ObjectIdentifier(button)] = button }
        }

        for (key, observation) in observations where current[key] == nil {
            observation.invalidate()
            observations[key] = nil
        }
        for (key, button) in current where observations[key] == nil {
            observations[key] = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] button, _ in
                // AppKit reports appearance changes on the main thread.
                MainActor.assumeIsolated { self?.appearanceChanged(button) }
            }
        }
        buttons = current

        for displayID in colors.keys where !displaysWithMenuBar.contains(displayID) {
            colors[displayID] = nil
        }

        // A window that moved, or a display without a color yet: read again
        // once things are quiet.
        if buttons.values.contains(where: { reading(of: $0).map { colors[$0.displayID] != $0.color } ?? false }) {
            scheduleSettle()
        }

        #if DEBUG
        logger.info("""
            Status item windows: \(statusItemWindows.map { NSStringFromRect($0.frame) }
                .joined(separator: "; "), privacy: .public)
            """)
        #endif
    }

    private func appearanceChanged(_ button: NSView) {
        if Self.isVibrant(button.effectiveAppearance) { hasSeenVibrantAppearance = true }
        #if DEBUG
        let now = Date()
        let sincePrevious = lastRawChange.map { String(format: "%.3f s", now.timeIntervalSince($0)) } ?? "first"
        lastRawChange = now
        let display = button.window?.screen?.displayID.map(String.init) ?? "none"
        logger.info("""
            Raw appearance: \(button.effectiveAppearance.name.rawValue, privacy: .public) \
            = \(Self.textColor(for: button.effectiveAppearance).rawValue, privacy: .public) text\
            \(Self.isVibrant(button.effectiveAppearance) ? "" : " (app appearance)", privacy: .public), \
            window on display \(display, privacy: .public) (since previous: \(sincePrevious, privacy: .public))
            """)
        #endif
        scheduleSettle()
    }

    /// Restarts the quiet-time timer.
    private func scheduleSettle() {
        guard !isPaused else { return }
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.settleWork = nil
                self?.applySettledReadings()
            }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay, execute: work)
    }

    /// Credits each button's current appearance to the display it is on now.
    private func applySettledReadings() {
        var changed = false
        for button in buttons.values {
            guard let (displayID, color) = reading(of: button), colors[displayID] != color else { continue }
            colors[displayID] = color
            changed = true
            #if DEBUG
            logger.info("Text color \(displayID): \(color.rawValue, privacy: .public) (applied)")
            #endif
        }
        if changed { onChange?() }
    }

    /// The display a button is on and the text color its appearance means,
    /// or nil while the button is highlighted or shows the app's appearance
    /// instead of the menu bar's.
    private func reading(of button: NSView) -> (displayID: CGDirectDisplayID, color: MenuBarTextColor)? {
        // The icon is pressed; releasing it changes the appearance again,
        // which starts a new reading.
        if (button as? NSStatusBarButton)?.isHighlighted == true { return nil }
        let appearance = button.effectiveAppearance
        if Self.isVibrant(appearance) {
            hasSeenVibrantAppearance = true
        } else if hasSeenVibrantAppearance {
            return nil
        }
        guard let displayID = button.window?.screen?.displayID else { return nil }
        return (displayID, Self.textColor(for: appearance))
    }

    /// True for the menu bar's own (vibrant) appearance.
    nonisolated static func isVibrant(_ appearance: NSAppearance) -> Bool {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return match == .vibrantLight || match == .vibrantDark
    }

    /// `darkAqua` (and its high-contrast and vibrant forms) means white text.
    nonisolated static func textColor(for appearance: NSAppearance) -> MenuBarTextColor {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return (match == .darkAqua || match == .vibrantDark) ? .light : .dark
    }

    /// The status bar button inside a status item window, or the window's
    /// content view if no button is found.
    private static func statusItemButton(in window: NSWindow) -> NSView? {
        guard let content = window.contentView else { return nil }
        var queue: [NSView] = [content]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if view is NSStatusBarButton { return view }
            queue.append(contentsOf: view.subviews)
        }
        return content
    }
}
