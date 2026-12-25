// Looks at a running Hueline from outside, for scripts/launch-test.sh. Nothing
// in the app itself is made for this test.
//
// The overlay, the panel and the settings window are found in the public window
// list, which needs no permission. The icon and the themes are reached through
// the accessibility interface; the caller needs that permission, not Hueline.
//
// Usage: launch-test <overlay|icon|panel|settings|quit> <pid>
//        launch-test theme <pid> <name>
// Exit code: 0 done or found, 1 not found, 2 no accessibility permission,
// 64 wrong usage.
import AppKit
import ApplicationServices

let arguments = CommandLine.arguments
guard arguments.count >= 3, let pid = pid_t(arguments[2]) else {
    print("Usage: launch-test <overlay|icon|panel|settings|quit> <pid> | theme <pid> <name>")
    exit(64)
}

/// Tries for up to `seconds`; macOS needs a moment to show a window.
func wait(seconds: Double = 10, until condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !condition() {
        if Date() > end { return false }
        Thread.sleep(forTimeInterval: 0.25)
    }
    return true
}

func finish(_ isDone: Bool) -> Never { exit(isDone ? 0 : 1) }

// MARK: Window list

/// The bounds of Hueline's windows on screen at one window level.
func windows(at level: CGWindowLevelKey, offset: Int = 0) -> [CGRect] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { info in
        guard (info[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid,
              info[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(level)) + offset,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary
        else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }
}

// MARK: Accessibility

let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 5)

func requirePermission() {
    guard AXIsProcessTrusted() else {
        print("No accessibility permission")
        exit(2)
    }
}

func value(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success ? result : nil
}

func elements(_ attribute: String, of element: AXUIElement) -> [AXUIElement] {
    value(attribute, of: element) as? [AXUIElement] ?? []
}

func element(_ attribute: String, of parent: AXUIElement) -> AXUIElement? {
    guard let result = value(attribute, of: parent), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
    return (result as! AXUIElement)
}

/// The first element below `parent` that is called `name`.
func find(_ name: String, below parent: AXUIElement, depth: Int = 12) -> AXUIElement? {
    guard depth > 0 else { return nil }
    for child in elements("AXChildren", of: parent) {
        if ["AXDescription", "AXTitle"].contains(where: { value($0, of: child) as? String == name }) { return child }
        if let match = find(name, below: child, depth: depth - 1) { return match }
    }
    return nil
}

/// Hueline's icon in the menu bar.
func icon() -> AXUIElement? {
    element("AXExtrasMenuBar", of: app).flatMap { find("Hueline", below: $0) }
}

/// Only sends the press. Whether it did something is checked by its effect.
func press(_ element: AXUIElement) {
    let result = AXUIElementPerformAction(element, "AXPress" as CFString)
    if result != .success { print("Press returned \(result.rawValue)") }
}

// MARK: Commands

switch arguments[1] {
case "overlay":
    // Right behind the menu bar, across the whole main display, at its top.
    let display = CGDisplayBounds(CGMainDisplayID())
    finish(wait {
        windows(at: .mainMenuWindow, offset: -1).contains {
            $0.minX == display.minX && $0.minY == display.minY && $0.width == display.width && $0.height > 0
        }
    })
case "icon":
    requirePermission()
    finish(wait { icon() != nil })
case "panel":
    requirePermission()
    guard wait(until: { icon() != nil }), let icon = icon() else { finish(false) }
    press(icon)
    finish(wait { !windows(at: .popUpMenuWindow).isEmpty })
case "theme":
    requirePermission()
    guard arguments.count == 4 else { exit(64) }
    var tile: AXUIElement?
    _ = wait {
        let parents = elements("AXWindows", of: app) + [element("AXFocusedWindow", of: app)].compactMap { $0 } + [app]
        tile = parents.lazy.compactMap { find(arguments[3], below: $0) }.first
        return tile != nil
    }
    guard let tile else { finish(false) }
    press(tile)
    finish(true)
case "settings":
    finish(wait { !windows(at: .normalWindow).isEmpty })
case "quit":
    guard let running = NSRunningApplication(processIdentifier: pid) else { finish(false) }
    // The same request as "Quit" in the Dock or at logout, not a kill.
    _ = running.terminate()
    finish(wait { kill(pid, 0) != 0 })
default:
    exit(64)
}
