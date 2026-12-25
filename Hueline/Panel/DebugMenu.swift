#if DEBUG
import AppKit

/// Debug builds only: test tools, kept out of the panel. Option-click the menu
/// bar icon to open them.
@MainActor
final class DebugMenu: NSObject {
    private let overlay: OverlayController

    init(overlay: OverlayController) {
        self.overlay = overlay
    }

    func show(under button: NSView) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: "Force Variant"))
        let choices: [(String, MenuBarTextColor?)] = [("Auto", nil), ("Light Text", .light), ("Dark Text", .dark)]
        for (title, color) in choices {
            let item = NSMenuItem(title: title, action: #selector(forceVariant), keyEquivalent: "")
            item.target = self
            item.representedObject = color?.rawValue
            item.state = overlay.forcedTextColor == color ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let hidden = NSMenuItem(title: "Simulate Hidden Theme", action: #selector(toggleHiddenTheme), keyEquivalent: "")
        hidden.target = self
        hidden.state = overlay.simulatesHiddenTheme ? .on : .off
        menu.addItem(hidden)
        menu.addItem(.separator())
        let detected = NSMenuItem(title: detectedTextColors, action: nil, keyEquivalent: "")
        detected.isEnabled = false
        menu.addItem(detected)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 5 : -5), in: button)
    }

    @objc private func forceVariant(_ sender: NSMenuItem) {
        overlay.forcedTextColor = (sender.representedObject as? String).flatMap(MenuBarTextColor.init)
    }

    @objc private func toggleHiddenTheme() { overlay.simulatesHiddenTheme.toggle() }

    /// The detected menu bar text color of each display.
    private var detectedTextColors: String {
        let names = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
            screen.displayID.map { ($0, screen.localizedName) }
        })
        let entries = overlay.textColors.sorted { $0.key < $1.key }.map { id, color in
            "\(names[id] ?? "Display \(id)"): \(color.rawValue) text"
        }
        return "Detected: " + (entries.isEmpty ? "none" : entries.joined(separator: ", "))
    }
}
#endif
