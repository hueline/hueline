import AppKit
import Observation
import Sparkle

/// Checks for new versions with Sparkle, only if the user asks for it or turns
/// on automatic checks.
///
/// Sparkle needs a feed address and a public key in Info.plist. A build without
/// them has no updater at all: nothing is started, no controls are shown and
/// nothing can connect to the internet.
@MainActor
@Observable
final class Updater: NSObject {
    /// A new version found by an automatic check. Shown as a quiet line in the
    /// panel and the settings window until the user has dealt with it.
    private(set) var availableVersion: String?
    /// False while a check or an installation is running.
    private(set) var canCheck = false
    /// Off until the user turns it on. Sparkle saves it.
    var checksAutomatically = false {
        didSet {
            guard checksAutomatically != oldValue else { return }
            controller?.updater.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?

    init?(bundle: Bundle = .main) {
        for key in ["SUFeedURL", "SUPublicEDKey"] {
            guard let value = bundle.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else { return nil }
        }
        super.init()

        // Starting the updater does not check anything by itself.
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self
        )
        self.controller = controller
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            // Sparkle changes it on the main thread.
            MainActor.assumeIsolated { self?.canCheck = change.newValue ?? false }
        }
    }

    /// Checks now and shows the result in Sparkle's window, in front. If an
    /// automatic check has already found a new version, shows that one.
    func check() {
        // As for the settings window: a request from the panel would otherwise
        // open Sparkle's window without the keyboard.
        NSApplication.shared.activate(ignoringOtherApps: true)
        controller?.updater.checkForUpdates()
    }
}

extension Updater: @MainActor SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Automatic checks never open a window, not even right after login. No
    /// notification either: that would need a permission.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        if !handleShowingUpdate { availableVersion = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
        // Once Sparkle's window is gone.
        DispatchQueue.main.async { NSApplication.shared.returnFocusIfWindowless() }
    }
}

extension NSApplication {
    /// An app without a Dock icon stays active without any window, and the
    /// keyboard would go nowhere. Gives it back to the app the menu bar belongs
    /// to, which is the one that was in front before.
    func returnFocusIfWindowless(closing closingWindow: NSWindow? = nil) {
        let hasWindow = windows.contains { $0 !== closingWindow && $0.isVisible && $0.styleMask.contains(.titled) }
        guard isActive, !hasWindow,
              let app = NSWorkspace.shared.menuBarOwningApplication, app != .current else { return }
        yieldActivation(to: app)
        app.activate(from: .current)
    }
}
