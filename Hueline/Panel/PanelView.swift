import AppKit
import SwiftUI

/// The contents of the panel: on/off switch, theme grid, intensity, Settings, Quit.
struct PanelView: View {
    @Bindable var overlay: OverlayController
    let updater: Updater?
    let keyboard: KeyboardUse
    /// The display the panel was opened on; previews show its variant.
    let displayID: CGDirectDisplayID
    let openSettings: () -> Void
    let showUpdate: () -> Void

    @FocusState private var focusedStop: PanelStop?
    /// The theme the keyboard was on last; nil means the selected theme.
    @State private var lastFocusedThemeID: Theme.ID?
    /// Follows the macOS setting while the panel is open.
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency

    /// The theme is on, but macOS draws an opaque menu bar over it.
    private var isThemeHidden: Bool {
        #if DEBUG
        if overlay.simulatesHiddenTheme { return overlay.isEnabled }
        #endif
        return overlay.isEnabled && reducesTransparency
    }

    private var focus: PanelFocus {
        PanelFocus(stop: $focusedStop, keyboard: keyboard)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Hueline").font(.headline)
                Spacer()
                Toggle("Enable Hueline", isOn: $overlay.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .keyboardStop(.enabled, focus, cornerRadius: 11)
            }

            if isThemeHidden { HiddenThemeNotice(focus: focus) }
            if let version = updater?.availableVersion {
                UpdateNotice(version: version, showUpdate: showUpdate, focus: focus)
            }

            Group {
                ThemeGrid(overlay: overlay, textColor: overlay.textColor(for: displayID), focus: focus)
                Divider()
                IntensityControl(overlay: overlay, focus: focus)
            }
            .disabled(!overlay.isEnabled)

            Divider()
            MenuRows(focus: focus, openSettings: openSettings)
        }
        .padding(14)
        .frame(width: 320)
        .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
            // Shift-Tab arrives as the "back tab" character.
            moveFocus(backwards: press.modifiers.contains(.shift))
            return .handled
        }
        .onKeyPress(keys: [.space, .return]) { _ in use(keyboard.wantedStop) }
        // Not `defaultFocus`: the panel would start on the switch, its first stop.
        .onAppear { focus.move(to: firstStop) }
        .onChange(of: focusedStop) { _, stop in
            // Also moved by VoiceOver.
            guard let stop else { return }
            keyboard.wantedStop = stop
            if case .theme(let id) = stop { lastFocusedThemeID = id }
        }
        // The themes and the slider cannot hold the focus while Hueline is off.
        .onChange(of: overlay.isEnabled) {
            if focusedStop.map(stops.contains) != true { focus.move(to: firstStop) }
        }
        .onChange(of: keyboard.isActive) { _, isActive in
            if isActive {
                if focusedStop == nil { focus.move(to: firstStop) }
            } else {
                // After a click the ring starts at the selected theme again.
                lastFocusedThemeID = nil
                if case .theme = focusedStop { focus.move(to: selectedThemeStop) }
            }
        }
        // The first Tab shows the ring where the focus already is. The system
        // reports only changes, so the focus is given once more: VoiceOver then
        // reads the control and is on it.
        .onChange(of: keyboard.firstTabs) {
            let stop = focusedStop ?? firstStop
            focusedStop = nil
            Task { focus.move(to: stop) }
        }
    }

    private var selectedThemeStop: PanelStop { .theme(overlay.selectedTheme.id) }
    private var firstStop: PanelStop { overlay.isEnabled ? selectedThemeStop : .enabled }

    /// Where Tab stops now, from top to bottom. The themes are one stop.
    private var stops: [PanelStop] {
        var stops: [PanelStop] = [.enabled]
        if isThemeHidden { stops.append(.hiddenThemeNotice) }
        if updater?.availableVersion != nil { stops.append(.updateNotice) }
        if overlay.isEnabled {
            if case .theme(let id) = keyboard.wantedStop {
                stops.append(.theme(id))
            } else {
                stops.append(lastFocusedThemeID.map(PanelStop.theme) ?? selectedThemeStop)
            }
            stops.append(.intensity)
        }
        return stops + [.settings, .quit]
    }

    /// Space or Return on `stop`.
    private func use(_ stop: PanelStop?) -> KeyPress.Result {
        switch stop {
        case .enabled: overlay.isEnabled.toggle()
        case .hiddenThemeNotice: SystemSettings.openReduceTransparency()
        case .updateNotice: showUpdate()
        case .theme(let id):
            overlay.selectedThemeID = id
            // The system does not report that the focused theme is now selected.
            overlay.selectedTheme.announceAsSelected()
        case .settings: openSettings()
        case .quit: NSApplication.shared.terminate(nil)
        case .intensity, nil: return .ignored
        }
        return .handled
    }

    /// Tab is handled here, because the system would stop at every theme.
    private func moveFocus(backwards: Bool) {
        let stops = stops
        guard let index = stops.firstIndex(where: { $0 == keyboard.wantedStop }) else {
            focus.move(to: firstStop)
            return
        }
        focus.move(to: stops[(index + (backwards ? stops.count - 1 : 1)) % stops.count])
    }
}

// MARK: - Keyboard

/// What can have the keyboard focus in the panel.
enum PanelStop: Hashable {
    case enabled, hiddenThemeNotice, updateNotice, theme(Theme.ID), intensity, settings, quit
}

/// The panel's keyboard focus, and whether its ring is shown.
struct PanelFocus {
    let stop: FocusState<PanelStop?>.Binding
    let keyboard: KeyboardUse

    @MainActor func move(to stop: PanelStop) {
        keyboard.wantedStop = stop
        self.stop.wrappedValue = stop
    }

    @MainActor func showsRing(_ stop: PanelStop) -> Bool { keyboard.isActive && self.stop.wrappedValue == stop }
}

extension View {
    /// Lets a control have the keyboard focus, with a focus ring around it.
    @MainActor
    func keyboardStop(
        _ stop: PanelStop, _ focus: PanelFocus, cornerRadius: CGFloat = 6, distance: CGFloat = 4
    ) -> some View {
        keyboardFocus(stop, focus)
            .focusRing(focus.showsRing(stop), cornerRadius: cornerRadius, distance: distance)
    }

    /// Lets a control have the keyboard focus; it draws the ring itself.
    /// `PanelView` handles Tab, Space and Return.
    /// macOS leaves switches and buttons out of the Tab order unless "Keyboard
    /// navigation" is on in System Settings.
    @MainActor
    func keyboardFocus(_ stop: PanelStop, _ focus: PanelFocus) -> some View {
        self
            // One stop, also with "Keyboard navigation" on.
            .focusable(false)
            .focusable(interactions: .edit)
            .focusEffectDisabled()
            .focused(focus.stop, equals: stop)
    }

    /// A focus ring around the view that does not change the layout.
    func focusRing(
        _ isShown: Bool, cornerRadius: CGFloat, distance: CGFloat, color: Color = .keyboardFocusRing
    ) -> some View {
        overlay {
            if isShown {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(color, lineWidth: 3)
                    .padding(-distance)
            }
        }
    }
}

extension Color {
    static var keyboardFocusRing: Color { Color(nsColor: .keyboardFocusIndicatorColor) }
}

// MARK: - Themes

/// All themes, one row per category (more rows if a category grows).
///
/// The grid is one Tab stop: the arrow keys move the focus between the themes,
/// Space or Return applies the theme it is on. The theme itself has the focus,
/// so the ring, what VoiceOver reads and what its "press" command applies are
/// always the same theme.
private struct ThemeGrid: View {
    let overlay: OverlayController
    let textColor: MenuBarTextColor
    let focus: PanelFocus

    private static let columns = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sections, id: \.category) { section in
                VStack(alignment: .leading, spacing: 5) {
                    Text(section.category.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                        ForEach(section.rows, id: \.first?.id) { row in
                            GridRow {
                                ForEach(row) { theme in tile(theme) }
                                ForEach(row.count..<Self.columns, id: \.self) { _ in
                                    Color.clear.gridCellUnsizedAxes(.vertical)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            moveFocus(press.key)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Themes")
    }

    private func tile(_ theme: Theme) -> some View {
        ThemeTile(theme: theme, textColor: textColor, isSelected: theme.id == overlay.selectedTheme.id) {
            overlay.selectedThemeID = theme.id
            focus.move(to: .theme(theme.id))
        }
        // The ring is around strip and name, so it differs from the selection outline.
        .keyboardStop(.theme(theme.id), focus, cornerRadius: 8, distance: 6)
    }

    private struct CategorySection {
        let category: Theme.Category
        let rows: [[Theme]]
    }

    private var sections: [CategorySection] {
        Theme.Category.allCases.compactMap { category in
            let themes = overlay.themes.filter { $0.category == category }
            guard !themes.isEmpty else { return nil }
            let rows = stride(from: 0, to: themes.count, by: Self.columns).map {
                Array(themes[$0..<min($0 + Self.columns, themes.count)])
            }
            return CategorySection(category: category, rows: rows)
        }
    }

    private func moveFocus(_ key: KeyEquivalent) {
        guard case .theme(let start) = focus.keyboard.wantedStop else { return }
        let rows = sections.flatMap(\.rows)
        guard let row = rows.firstIndex(where: { $0.contains { $0.id == start } }),
              let column = rows[row].firstIndex(where: { $0.id == start }) else { return }
        let target: Theme
        switch key {
        case .leftArrow, .rightArrow:
            let all = rows.flatMap { $0 }
            guard let index = all.firstIndex(where: { $0.id == start }) else { return }
            target = all[min(max(index + (key == .leftArrow ? -1 : 1), 0), all.count - 1)]
        default:
            let next = min(max(row + (key == .upArrow ? -1 : 1), 0), rows.count - 1)
            target = rows[next][min(column, rows[next].count - 1)]
        }
        focus.move(to: .theme(target.id))
    }
}

extension Theme {
    /// Makes VoiceOver say, for example, "Ocean, selected". Nothing happens
    /// while VoiceOver is off.
    fileprivate func announceAsSelected() {
        var text = AttributedString("\(name), selected")
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
    }
}

/// One theme: a miniature menu bar in the theme's colors, and its name.
private struct ThemeTile: View {
    let theme: Theme
    let textColor: MenuBarTextColor
    let isSelected: Bool
    let select: () -> Void

    private static let cornerRadius: CGFloat = 5
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: select) {
            VStack(spacing: 4) {
                MenuBarStrip(fill: theme.style(for: textColor).fill, textColor: textColor)
                    .frame(height: 22)
                    .clipShape(shape)
                    .overlay(border)
                    .overlay {
                        // The selection outline sits just outside the strip.
                        if isSelected {
                            RoundedRectangle(cornerRadius: Self.cornerRadius + 2.5, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 2)
                                .padding(-3)
                        }
                    }
                    .dimmedWhileOff()
                HStack(spacing: 3) {
                    if isSelected {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                    }
                    Text(theme.name)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(.primary.opacity(isEnabled ? 1 : 0.9))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(ThemeTileButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.name)
        .accessibilityHint("Applies this theme")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
    }

    private var border: some View {
        let isIncreased = contrast == .increased
        return shape.strokeBorder(.primary.opacity(isIncreased ? 1 : 0.15), lineWidth: isIncreased ? 1 : 0.5)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous) }
}

/// Like `.plain`, but without its strong dimming of a disabled button: the
/// theme names stay readable while Hueline is off.
private struct ThemeTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// Dims the pictures and the slider while Hueline is off, less with "Increase
/// contrast". Text is not dimmed with it.
private struct DimmedWhileOff: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.opacity(isEnabled ? 1 : contrast == .increased ? 0.7 : 0.45)
    }
}

extension View {
    fileprivate func dimmedWhileOff() -> some View { modifier(DimmedWhileOff()) }
}

/// The theme's real gradient, with bars standing in for menu bar text in the
/// color macOS uses with this variant.
private struct MenuBarStrip: View {
    let fill: OverlayStyle.Fill
    let textColor: MenuBarTextColor

    var body: some View {
        GeometryReader { proxy in
            gradient(size: proxy.size)
        }
        .overlay {
            HStack(spacing: 4) {
                bar(5)
                bar(12)
                bar(9)
                Spacer(minLength: 0)
                bar(5)
                bar(10)
            }
            .padding(.horizontal, 7)
        }
        .accessibilityHidden(true)
    }

    private func bar(_ width: CGFloat) -> some View {
        Capsule()
            .fill(textColor == .light ? Color.white : Color.black)
            .opacity(0.85)
            .frame(width: width, height: 3)
    }

    @ViewBuilder
    private func gradient(size: CGSize) -> some View {
        switch fill {
        case .solid(let color):
            Color(cgColor: color.cgColor)
        case .linearGradient(let angle, let stops):
            let points = OverlayStyle.gradientPoints(angle: angle, size: size, flipped: true)
            LinearGradient(
                stops: stops.map { Gradient.Stop(color: Color(cgColor: $0.color.cgColor), location: $0.position) },
                startPoint: UnitPoint(x: points.start.x, y: points.start.y),
                endPoint: UnitPoint(x: points.end.x, y: points.end.y)
            )
        }
    }
}

// MARK: - Intensity

/// The intensity slider (`OpacityLevel`): eleven stops from the theme's own opacity to opaque,
/// with a light haptic tick on the trackpad at every stop.
private struct IntensityControl: View {
    let overlay: OverlayController
    let focus: PanelFocus
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 2) {
            Text("Intensity")
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(isEnabled ? 1 : 0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: step, in: 0...Double(OpacityLevel.lastStep), step: 1) { Text("Intensity") } onEditingChanged: { isEditing in
                overlay.isDraggingIntensity = isEditing
            }
                .labelsHidden()
                .controlSize(.small)
                .accessibilityValue(spokenValue)
                .dimmedWhileOff()
                // The slider itself has the focus, not the stack around it:
                // VoiceOver reads name and value only from the focused element.
                .focusable(interactions: .edit)
                .focusEffectDisabled()
                .focused(focus.stop, equals: .intensity)
                .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in change(to: overlay.opacityLevel.step - 1) }
                .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in change(to: overlay.opacityLevel.step + 1) }
            HStack {
                Text("Subtle")
                Spacer()
                Text("Solid")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        .focusRing(focus.showsRing(.intensity), cornerRadius: 6, distance: 4)
    }

    /// Read by VoiceOver, for example "step 1 of 11, Subtle".
    private var spokenValue: String {
        let step = overlay.opacityLevel.step
        let position = "step \(step + 1) of \(OpacityLevel.allLevels.count)"
        return switch step {
        case 0: "\(position), Subtle"
        case OpacityLevel.lastStep: "\(position), Solid"
        default: position
        }
    }

    private var step: Binding<Double> {
        Binding {
            Double(overlay.opacityLevel.step)
        } set: { value in
            _ = change(to: Int(value.rounded()))
        }
    }

    /// Applies a stop. The tick is felt only when the stop really changes, and
    /// macOS skips it by itself on hardware without haptic feedback.
    private func change(to step: Int) -> KeyPress.Result {
        let level = OpacityLevel(step: step)
        if level != overlay.opacityLevel {
            overlay.opacityLevel = level
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return .handled
    }
}
