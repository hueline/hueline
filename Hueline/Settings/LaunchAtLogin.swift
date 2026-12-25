import Observation
import ServiceManagement

/// macOS's login item for Hueline. A protocol, so the settings check can test
/// `LaunchAtLogin` without registering anything.
@MainActor
protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

/// The real login item: Hueline itself.
struct MainAppLoginItem: LoginItem {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

/// The "Launch at login" switch.
///
/// Hueline keeps no record of its own: the switch shows what macOS reports, so
/// it stays right when the user changes the login item in System Settings.
/// Nothing is registered until the user turns the switch on.
@MainActor
@Observable
final class LaunchAtLogin {
    /// True only if macOS will really open Hueline at login.
    private(set) var isOn = false
    /// Shown under the switch when macOS did not do what was asked.
    private(set) var message: String?
    /// The user has to allow Hueline in System Settings first.
    private(set) var needsApproval = false
    /// macOS refused to add Hueline. The usual cause is a login item of another
    /// copy with a different signature, which the user has to remove.
    private(set) var isRefused = false
    /// The message asks for a step in System Settings → Login Items.
    var offersSystemSettings: Bool { needsApproval || isRefused }

    @ObservationIgnored private let item: LoginItem

    init(item: LoginItem = MainAppLoginItem()) {
        self.item = item
        refresh()
    }

    /// Reads the current state. macOS does not report changes, so this is
    /// called whenever the settings window opens or becomes active.
    func refresh() {
        let status = item.status
        // A failure message stays until the state changes or a new attempt.
        if isOn != (status == .enabled) || needsApproval != (status == .requiresApproval) { clearMessage() }
        isOn = status == .enabled
        needsApproval = status == .requiresApproval
        if needsApproval {
            message = "Hueline is not allowed to open at login. Turn it on in System Settings → General → Login Items."
        }
    }

    func set(_ on: Bool) {
        clearMessage()
        var failure: Error?
        do {
            if on { try item.register() } else { try item.unregister() }
        } catch {
            failure = error
        }
        refresh()
        // What counts is the resulting state, not the error: registering twice,
        // for example, reports an error although everything is as wanted.
        guard isOn != on, !needsApproval else { return }
        if on, let failure, Self.isNotPermitted(failure) {
            isRefused = true
            message = "macOS could not turn on launch at login. Remove Hueline from Login Items in System Settings, then try again."
            return
        }
        let action = on ? "turn on" : "turn off"
        message = "macOS could not \(action) launch at login." + (failure.map { " (\($0.localizedDescription))" } ?? "")
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    private func clearMessage() {
        message = nil
        isRefused = false
    }

    /// "Operation not permitted". Told by its code, because the text is translated.
    private static func isNotPermitted(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == SMAppServiceErrorDomain && error.code == Int(EPERM)
    }
}
