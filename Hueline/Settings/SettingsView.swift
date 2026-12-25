import AppKit
import SwiftUI

/// The contents of the settings window.
struct SettingsView: View {
    let overlay: OverlayController
    let launchAtLogin: LaunchAtLogin
    /// Nil in builds that cannot update themselves: no update controls then.
    let updater: Updater?

    @State private var isConfirmingReset = false

    private var unchangedSettings: String {
        updater == nil ? "Launch at login is not changed." : "Launch at login and automatic update checks are not changed."
    }

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding { launchAtLogin.isOn } set: { launchAtLogin.set($0) })
                if let message = launchAtLogin.message {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if launchAtLogin.offersSystemSettings {
                            Button("Open Login Items Settings…") { launchAtLogin.openSystemSettings() }
                        }
                    }
                    .font(.callout)
                }
            }

            if let updater { UpdateSection(updater: updater) }

            // The setting exists since macOS 26. macOS has no documented way to
            // read it, so this line is always here instead of a warning.
            if #available(macOS 26.0, *) {
                Section {
                    LabeledContent {
                        Button("Open Menu Bar Settings…") { SystemSettings.openMenuBar() }
                    } label: {
                        Text("Theme not visible?")
                        Text("Turn off “Show menu bar background”.")
                    }
                }
            }

            Section {
                LabeledContent {
                    Button("Reset to Defaults…") { isConfirmingReset = true }
                } label: {
                    Text("Reset")
                    Text("Theme, Intensity and on/off")
                }
            }

            Section {
                LabeledContent {
                    Text("Version \(AppInfo.version)").textSelection(.enabled)
                } label: {
                    HStack(spacing: 10) {
                        Image(nsImage: NSApplication.shared.applicationIconImage)
                            .resizable()
                            .frame(width: 48, height: 48)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Hueline")
                            Text("Keeps your menu bar readable on any wallpaper, and makes it look good.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                LabeledContent("License", value: "GPL-3.0")
                if let licenses = AppInfo.thirdPartyLicensesURL {
                    LabeledContent("Third-party licenses") {
                        Button("Show") { NSWorkspace.shared.open(licenses) }
                            .accessibilityLabel("Show third-party licenses")
                    }
                }
                LabeledContent("Source code") { Link("GitHub", destination: AppInfo.repositoryURL) }
                LabeledContent("New versions") { Link("View Releases", destination: AppInfo.releasesURL) }
            } header: {
                Text("About")
            } footer: {
                Text(AppInfo.privacy(canUpdate: updater != nil))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .alert("Reset to defaults?", isPresented: $isConfirmingReset) {
            Button("Reset", role: .destructive) { overlay.resetToDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Hueline is turned on with the Midnight Blue theme at the lowest Intensity. \(unchangedSettings)")
        }
    }
}

/// Automatic checks (off by default) and a check on request.
private struct UpdateSection: View {
    @Bindable var updater: Updater

    var body: some View {
        Section {
            Toggle("Automatically check for updates", isOn: $updater.checksAutomatically)
            if let version = updater.availableVersion {
                LabeledContent("Version \(version) is available.") {
                    Button("Update…") { updater.check() }
                }
            } else {
                LabeledContent("Updates") {
                    Button("Check for Updates…") { updater.check() }
                        .disabled(!updater.canCheck)
                }
            }
        }
    }
}

/// Facts about the app shown in the settings.
enum AppInfo {
    /// The version in the app bundle, for example "0.1.0 (1)".
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        return (info?["CFBundleVersion"] as? String).map { "\(version) (\($0))" } ?? version
    }

    static var thirdPartyLicensesURL: URL? {
        Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt")
    }

    /// Only a build with an updater (a feed address in Info.plist) can go online.
    static func privacy(canUpdate: Bool) -> String {
        canUpdate
            ? "Hueline only goes online to check for updates, and only if you allow it."
            : "Hueline never connects to the internet."
    }

    /// Both open in the browser, not in Hueline.
    static let repositoryURL = URL(string: "https://github.com/hueline/hueline")!
    static let releasesURL = URL(string: "https://github.com/hueline/hueline/releases")!
}
