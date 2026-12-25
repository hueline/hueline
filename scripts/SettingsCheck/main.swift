// Settings check: first launch, normal saving, unknown themes, broken values,
// reset, saving during a slider drag, and the "Launch at login" switch.
// Uses a store in memory and a stand-in login item, so it never touches the
// user's settings or login items. Run it with scripts/check-settings.sh.
import Foundation
import ServiceManagement

/// Stores values the way UserDefaults returns them, and counts the writes.
@MainActor
final class MemoryStorage: SettingsStorage {
    var values: [String: Any] = [:]
    var writes = 0
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) {
        writes += 1
        values[key] = value.map { $0 as AnyObject }
    }
    func removeObject(forKey key: String) { values[key] = nil }
}

/// A login item that answers as told.
@MainActor
final class FakeLoginItem: LoginItem {
    /// What macOS answers while another copy's login item is in the way.
    static let notPermitted = NSError(domain: SMAppServiceErrorDomain, code: Int(EPERM))
    static let otherError = NSError(
        domain: SMAppServiceErrorDomain, code: kSMErrorInvalidSignature,
        userInfo: [NSLocalizedDescriptionKey: "Invalid signature"])
    var error = otherError
    var status: SMAppService.Status = .notRegistered
    var statusAfterRegister: SMAppService.Status = .enabled
    var failsToRegister = false
    var failsToUnregister = false
    var calls = 0
    func register() throws {
        calls += 1
        if failsToRegister { throw error }
        status = statusAfterRegister
    }
    func unregister() throws {
        calls += 1
        if failsToUnregister { throw error }
        status = .notRegistered
    }
}

typealias Key = SettingsStore.Key
let themeIDs: Set<String> = [Theme.default.id, "ocean", "neon"]
let defaults = SavedSettings()
var failures = 0

@MainActor func check(_ name: String, _ passes: Bool) {
    print("\(passes ? "pass" : "FAIL")  \(name)")
    if !passes { failures += 1 }
}

/// What a new launch reads from `storage`.
@MainActor func relaunch(_ storage: MemoryStorage) -> SavedSettings {
    SettingsStore(storage: storage).load(themeIDs: themeIDs)
}

// MARK: First launch

var storage = MemoryStorage()
check("First launch: Midnight Blue, lowest Intensity, on",
      relaunch(storage) == defaults && defaults.themeID == "midnight-blue"
        && defaults.opacityLevel.step == 0 && defaults.isEnabled)
check("First launch writes nothing", storage.writes == 0 && storage.values.isEmpty)

// MARK: Normal saving

var store = SettingsStore(storage: storage)
var settings = store.load(themeIDs: themeIDs)
settings.themeID = "ocean"
store.save(settings)
check("A theme change is written at once, and only the theme", storage.writes == 1 && relaunch(storage) == settings)
settings.opacityLevel = OpacityLevel(step: 7)
store.save(settings)
settings.isEnabled = false
store.save(settings)
check("Theme, Intensity and off are remembered", relaunch(storage) == settings && storage.writes == 3)
store.save(settings)
check("Saving the same settings again writes nothing", storage.writes == 3)
check("Every stop is remembered", OpacityLevel.allLevels.allSatisfy { level in
    settings.opacityLevel = level
    store.save(settings)
    return relaunch(storage) == settings
})

// MARK: Reset

store.save(SavedSettings())
check("Reset is remembered", relaunch(storage) == defaults)

// MARK: Unknown theme and broken values

@MainActor func stored(_ values: [String: Any]) -> MemoryStorage {
    let storage = MemoryStorage()
    storage.values = values.mapValues { $0 as AnyObject }
    return storage
}
storage = stored([Key.theme: "removed-theme", Key.intensity: 4, Key.enabled: false])
var expected = SavedSettings(themeID: defaults.themeID, opacityLevel: OpacityLevel(step: 4), isEnabled: false)
check("Unknown theme: default theme, other settings kept", relaunch(storage) == expected)
check("Unknown theme is removed from the storage", storage.values[Key.theme] == nil && storage.values.count == 2)

let brokenThemes: [Any] = ["", 5, true, ["ocean"], Data([1, 2]), Date()]
check("Broken theme values", brokenThemes.allSatisfy { relaunch(stored([Key.theme: $0])) == defaults })
let brokenSteps: [Any] = [-1, 11, Int.max, 3.5, Double.nan, Double.infinity, "5", "abc", [3], Data()]
check("Broken Intensity values", brokenSteps.allSatisfy { relaunch(stored([Key.intensity: $0])) == defaults })
let brokenSwitches: [Any] = ["maybe", 7, -1, 0.5, [false], Data()]
check("Broken on/off values", brokenSwitches.allSatisfy { relaunch(stored([Key.enabled: $0])) == defaults })
storage = stored([Key.theme: 1, Key.intensity: "x", Key.enabled: "x", "unrelated": 1])
check("All broken: defaults, and other keys are left alone",
      relaunch(storage) == defaults && Array(storage.values.keys) == ["unrelated"])

// MARK: Slider drag

func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

storage = MemoryStorage()
store = SettingsStore(storage: storage)
settings = store.load(themeIDs: themeIDs)
for step in 1...9 {
    settings.opacityLevel = OpacityLevel(step: step)
    store.save(settings, whileDragging: true)
}
check("Nothing is written while the slider moves", storage.writes == 0)
store.savePending()
check("Releasing the slider writes the last stop once", storage.writes == 1 && relaunch(storage) == settings)
wait(SettingsStore.dragSaveDelay + 0.2)
check("No second write afterwards", storage.writes == 1)
settings.opacityLevel = OpacityLevel(step: 3)
store.save(settings, whileDragging: true)
wait(SettingsStore.dragSaveDelay + 0.2)
check("Resting during a drag writes the stop", storage.writes == 2 && relaunch(storage) == settings)
settings.opacityLevel = OpacityLevel(step: 6)
store.save(settings, whileDragging: true)
settings.themeID = "neon"
store.save(settings)
check("Another change during a drag writes both", relaunch(storage) == settings)

// MARK: Launch at login

var item = FakeLoginItem()
var login = LaunchAtLogin(item: item)
check("Login: off at first, nothing registered", !login.isOn && login.message == nil && item.calls == 0)
item.status = .notFound
login.refresh()
check("Login: a login item macOS has never seen is off, without a message", !login.isOn && login.message == nil)
login.set(true)
check("Login: turning on", login.isOn && login.message == nil)
login.set(false)
check("Login: turning off", !login.isOn && login.message == nil)
item.status = .enabled
login.refresh()
check("Login: turned on in System Settings", login.isOn)
item.status = .requiresApproval
login.refresh()
check("Login: turned off in System Settings", !login.isOn && login.needsApproval && login.message != nil)
item.status = .enabled
login.refresh()
check("Login: allowed again, message gone", login.isOn && !login.needsApproval && login.message == nil)

item = FakeLoginItem()
item.statusAfterRegister = .requiresApproval
login = LaunchAtLogin(item: item)
login.set(true)
check("Login: macOS wants approval: off, with a message", !login.isOn && login.needsApproval && login.message != nil)
item = FakeLoginItem()
item.failsToRegister = true
login = LaunchAtLogin(item: item)
login.set(true)
check("Login: registering fails: off, with macOS's reason and no button",
      !login.isOn && !login.offersSystemSettings
          && login.message == "macOS could not turn on launch at login. (Invalid signature)")
login.refresh()
check("Login: the message stays when the window becomes active", login.message != nil)
item.failsToRegister = false
login.set(true)
check("Login: the next attempt works, message gone", login.isOn && login.message == nil)
item.failsToUnregister = true
login.set(false)
check("Login: turning off fails: still on, with a message", login.isOn && login.message != nil)
item.failsToRegister = true
login.set(true)
check("Login: an error although already on is no failure", login.isOn && login.message == nil)

item = FakeLoginItem()
item.failsToRegister = true
item.error = FakeLoginItem.notPermitted
login = LaunchAtLogin(item: item)
login.set(true)
check("Login: not permitted: off, says what to do, with a button",
      !login.isOn && !login.needsApproval && login.offersSystemSettings
          && login.message?.contains("Remove Hueline from Login Items") == true)
login.refresh()
check("Login: not permitted: message and button stay when the window becomes active",
      login.offersSystemSettings && login.message != nil)
item.error = FakeLoginItem.otherError
login.set(true)
check("Login: another error next: its own message, no button",
      !login.offersSystemSettings && login.message?.contains("Invalid signature") == true)
item.error = FakeLoginItem.notPermitted
login.set(true)
item.failsToRegister = false
login.set(true)
check("Login: works after the old item is removed, message and button gone",
      login.isOn && !login.offersSystemSettings && login.message == nil)
item.failsToUnregister = true
login.set(false)
check("Login: turning off not permitted: the usual message, no button",
      login.isOn && !login.offersSystemSettings
          && login.message?.hasPrefix("macOS could not turn off launch at login.") == true)

print(failures == 0 ? "\nAll settings checks passed." : "\n\(failures) settings check(s) FAILED.")
exit(failures == 0 ? 0 : 1)
