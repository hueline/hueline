import Foundation

/// The user's opacity setting, called "Intensity" in the panel: one of eleven stops between a theme's own
/// opacity (0, "Subtle") and fully opaque (10, "Solid").
///
/// The setting is relative to each style: `opacity = default + fraction ×
/// (1 − default)`. The theme's own opacity is already close to the lowest
/// readable one, so no style can go below its contrast limit, and both
/// variants use the whole range of the slider. `scripts/check-themes.sh`
/// checks every theme at every stop.
struct OpacityLevel: Equatable, Sendable {
    /// Index of the last stop ("Solid").
    static let lastStep = 10

    static let allLevels = (0...lastStep).map(OpacityLevel.init(step:))

    /// The stop, from 0 to `lastStep`.
    let step: Int

    init(step: Int) {
        self.step = min(max(step, 0), Self.lastStep)
    }

    /// 0 at the theme's own opacity, 1 when fully opaque.
    var fraction: Double { Double(step) / Double(Self.lastStep) }

    var percent: Int { Int((fraction * 100).rounded()) }

    /// `style` at this level.
    func applied(to style: OverlayStyle) -> OverlayStyle {
        var style = style
        style.opacity = min(1, style.opacity + fraction * (1 - style.opacity))
        return style
    }
}
