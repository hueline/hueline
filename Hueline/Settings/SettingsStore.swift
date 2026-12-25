import Foundation

/// What Hueline remembers between launches. The default values are the state
/// of a first launch, and what "Reset to Defaults" goes back to.
struct SavedSettings: Equatable, Sendable {
    var themeID = Theme.default.id
    var opacityLevel = OpacityLevel(step: 0)
    var isEnabled = true
}

/// The part of `UserDefaults` that `SettingsStore` needs, so the settings
/// check can use a store in memory and never touches the user's settings.
@MainActor
protocol SettingsStorage: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: SettingsStorage {}

/// Saves the settings on this Mac only (`UserDefaults`).
///
/// A change is handed to macOS at once, so it survives Hueline being killed.
/// Only while the Intensity slider is being dragged is saving put off until it
/// rests for a moment or is released.
@MainActor
final class SettingsStore {
    enum Key {
        static let theme = "selectedTheme"
        static let intensity = "intensityStep"
        static let enabled = "isEnabled"
    }

    /// How long the slider must rest during a drag before its stop is saved.
    static let dragSaveDelay: TimeInterval = 0.5

    private let storage: SettingsStorage
    /// What is in the storage, so that only real changes are written.
    private var saved = SavedSettings()
    private var pending: SavedSettings?
    private var pendingWork: DispatchWorkItem?

    init(storage: SettingsStorage = UserDefaults.standard) {
        self.storage = storage
    }

    /// Reads the saved settings. A missing value means the default. A value of
    /// the wrong type, a stop that does not exist or a theme that is not in
    /// `themeIDs` is removed, and the default is used instead.
    func load(themeIDs: Set<String>) -> SavedSettings {
        var settings = SavedSettings()
        read(Key.theme) { (id: String) in
            guard themeIDs.contains(id) else { return false }
            settings.themeID = id
            return true
        }
        read(Key.intensity) { (step: Int) in
            guard (0...OpacityLevel.lastStep).contains(step) else { return false }
            settings.opacityLevel = OpacityLevel(step: step)
            return true
        }
        read(Key.enabled) { (isEnabled: Bool) in
            settings.isEnabled = isEnabled
            return true
        }
        saved = settings
        return settings
    }

    /// Hands a stored value to `use`, which returns false if it is not usable.
    private func read<Value>(_ key: String, use: (Value) -> Bool) {
        guard let object = storage.object(forKey: key) else { return }
        guard let value = object as? Value, use(value) else {
            storage.removeObject(forKey: key)
            return
        }
    }

    /// Saves `settings` now, or, during a drag, once the slider rests.
    func save(_ settings: SavedSettings, whileDragging: Bool = false) {
        pendingWork?.cancel()
        pending = settings
        guard whileDragging else { return savePending() }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.savePending() }
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dragSaveDelay, execute: work)
    }

    /// Writes what `save(_:whileDragging:)` has put off, if anything.
    func savePending() {
        pendingWork?.cancel()
        pendingWork = nil
        guard let settings = pending else { return }
        pending = nil
        if settings.themeID != saved.themeID { storage.set(settings.themeID, forKey: Key.theme) }
        if settings.opacityLevel != saved.opacityLevel { storage.set(settings.opacityLevel.step, forKey: Key.intensity) }
        if settings.isEnabled != saved.isEnabled { storage.set(settings.isEnabled, forKey: Key.enabled) }
        saved = settings
    }
}
