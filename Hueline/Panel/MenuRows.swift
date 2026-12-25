import AppKit
import SwiftUI

/// "Settings…" and "Quit Hueline" at the bottom of the panel. The row under the
/// mouse is filled like an item in a macOS menu.
struct MenuRows: View {
    let focus: PanelFocus
    let openSettings: () -> Void

    /// One value for both rows, so only one of them can be highlighted. It goes
    /// away with the panel.
    @State private var highlighted: PanelStop?
    /// Where the rows are in the panel.
    @State private var frame = CGRect.zero

    /// How far a row reaches beyond its text. The box ends 5 pt from the edge of
    /// the panel, and the rows touch each other, as in a menu.
    private static let reach = CGSize(width: 9, height: 4)

    var body: some View {
        VStack(spacing: 0) {
            row(.settings, "Settings…", action: openSettings)
                .keyboardShortcut(",")
            row(.quit, "Quit Hueline") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .background {
            RowUnderMouse(count: Self.stops.count, frame: frame) { index in
                highlighted = index.map { Self.stops[$0] }
            }
            .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        // The text stays where it would be without the boxes.
        .padding(.horizontal, -Self.reach.width)
        .padding(.vertical, -Self.reach.height)
    }

    /// From top to bottom.
    private static let stops: [PanelStop] = [.settings, .quit]

    private func row(_ stop: PanelStop, _ title: String, action: @escaping () -> Void) -> some View {
        let isHighlighted = highlighted == stop
        return Button(action: action) {
            Text(title)
                // Around the text; in the text's color where the ring's own
                // color would disappear in the box.
                .focusRing(
                    focus.showsRing(stop), cornerRadius: 6, distance: 4,
                    color: isHighlighted ? MenuHighlight.text : .keyboardFocusRing
                )
                .padding(.horizontal, Self.reach.width)
                .padding(.vertical, Self.reach.height)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if isHighlighted {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(MenuHighlight.fill)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(isHighlighted ? AnyShapeStyle(MenuHighlight.text) : AnyShapeStyle(.primary))
        .keyboardFocus(stop, focus)
    }
}

/// The system's colors for a selected menu item. They follow the accent color
/// and are read again every time a row is drawn.
@MainActor
private enum MenuHighlight {
    static var text: Color { Color(nsColor: .selectedMenuItemTextColor) }

    /// The system's own color, except where its text would be hard to read on
    /// it (white on yellow): then only as much darker as needed.
    static var fill: Color {
        Color(nsColor: NSColor(name: nil) { _ in
            readable(.selectedContentBackgroundColor, under: .selectedMenuItemTextColor)
        })
    }

    private static nonisolated func readable(_ fill: NSColor, under text: NSColor) -> NSColor {
        let minimum = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? ThemeContrast.minimumRatio : 3
        guard let textLuminance = luminance(text) else { return fill }
        for step in 0...20 {
            guard let darker = fill.blended(withFraction: Double(step) / 20, of: .black),
                  let fillLuminance = luminance(darker) else { return fill }
            if ThemeContrast.contrastRatio(textLuminance, fillLuminance) >= minimum { return step == 0 ? fill : darker }
        }
        return fill
    }

    private static nonisolated func luminance(_ color: NSColor) -> Double? {
        guard let color = color.usingColorSpace(.sRGB) else { return nil }
        return ThemeContrast.relativeLuminance(
            RGBColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
        )
    }
}

/// Reports which of `count` equally tall rows the mouse is on.
///
/// Every event only asks where the mouse is now, so a late or missing event
/// from another row cannot leave a highlight behind. Works although Hueline is
/// never the active app while the panel is open, and costs nothing while the
/// mouse is elsewhere.
private struct RowUnderMouse: NSViewRepresentable {
    let count: Int
    /// A change means that the rows have moved: a new panel gets its layout in
    /// several steps, and a line can appear above the rows. AppKit does not
    /// reliably tell the view about it.
    let frame: CGRect
    let onChange: (Int?) -> Void

    func makeNSView(context: Context) -> RowTrackingView { RowTrackingView(count: count) }

    func updateNSView(_ view: RowTrackingView, context: Context) {
        view.onChange = onChange
        view.frameInPanel = frame
    }
}

private final class RowTrackingView: NSView {
    var onChange: ((Int?) -> Void)?
    var frameInPanel = CGRect.zero {
        didSet { if frameInPanel != oldValue { trackRows() } }
    }

    private let count: Int
    private var row: Int?
    /// The row the mouse was on when no button was pressed.
    private var rowBeforePress: Int?

    init(count: Int) {
        self.count = count
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    /// Clicks belong to the buttons.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        trackRows()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackRows()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackRows()
    }

    private func trackRows() {
        trackingAreas.forEach(removeTrackingArea)
        guard window != nil, !bounds.isEmpty else { return }
        for row in 0..<count {
            addTrackingArea(NSTrackingArea(
                rect: rect(ofRow: row),
                options: [.mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag, .activeAlways],
                owner: self
            ))
        }
        // The mouse can already be on a row when the panel opens or the rows
        // move. Not at once: the panel is not in its place yet, or SwiftUI is
        // still busy with the layout.
        DispatchQueue.main.async { [weak self] in self?.update() }
    }

    override func mouseEntered(with event: NSEvent) { update() }
    override func mouseExited(with event: NSEvent) { update() }
    override func mouseMoved(with event: NSEvent) { update() }

    private func update() {
        var current = rowUnderMouse
        if NSEvent.pressedMouseButtons == 0 {
            rowBeforePress = current
        } else if current != rowBeforePress {
            // Dragging from elsewhere, for example from the slider.
            current = nil
        }
        guard current != row else { return }
        row = current
        onChange?(current)
    }

    private var rowUnderMouse: Int? {
        guard let window, window.isVisible else { return nil }
        let mouse = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return (0..<count).first { isMousePoint(mouse, in: rect(ofRow: $0)) }
    }

    private func rect(ofRow row: Int) -> NSRect {
        let height = bounds.height / CGFloat(count)
        return NSRect(x: 0, y: CGFloat(row) * height, width: bounds.width, height: height)
    }
}
