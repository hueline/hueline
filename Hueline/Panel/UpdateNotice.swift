import SwiftUI

/// One line above the themes after an automatic check has found a new version.
struct UpdateNotice: View {
    let version: String
    let showUpdate: () -> Void
    let focus: PanelFocus

    var body: some View {
        HStack(spacing: 6) {
            Text("Version \(version) is available.")
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            Button("Update…", action: showUpdate)
                .controlSize(.small)
                .fixedSize()
                .keyboardStop(.updateNotice, focus)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .contain)
    }
}
