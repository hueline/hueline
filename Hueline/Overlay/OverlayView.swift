import AppKit
#if DEBUG
import os
#endif

/// Renders an `OverlayStyle`.
///
/// Uses a Core Animation gradient layer instead of custom drawing: a style is
/// applied once and the window server keeps showing it without redrawing (no
/// timers, ~0% CPU while idle). A solid fill is a gradient with one color.
///
/// Layers: the view's own layer is a container whose opacity is only used to
/// fade the overlay in; `fillLayer` holds the fill and the style's opacity.
/// On a notched display a gradient mask on the container fades out the
/// bottom edge. The notch needs no mask: the overlay is as tall as the notch
/// there, and the color behind the camera housing is simply not visible, so
/// the housing's own outline shapes the color's edge.
final class OverlayView: NSView {
    /// Length of the cross-fade when the style changes (theme or variant).
    static let transitionDuration: TimeInterval = 0.3

    private(set) var style: OverlayStyle
    private let fillLayer = CAGradientLayer()

    /// Fades out the bottom edge (see `bottomFadeHeight`). Set on notched
    /// displays, where the overlay ends just above the bottom of the menu bar.
    var fadesBottomEdge = false {
        didSet {
            guard fadesBottomEdge != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            updateFadeMask()
            CATransaction.commit()
        }
    }

    /// On notched displays the overlay is as tall as the notch, 1 pt shorter
    /// than the menu bar, so its bottom edge sits just above the bottom of the
    /// menu bar. A soft edge (fading to transparent over this height) keeps
    /// that 1 pt row from reading as a hard line, for example above a window
    /// placed right under the menu bar.
    static let bottomFadeHeight: CGFloat = 2
    #if DEBUG
    private var loggedGeometry = false
    #endif

    init(style: OverlayStyle) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(fillLayer)
        applyStyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Whether a style change may cross-fade: not with "Reduce motion" on and
    /// not in Low Power Mode. Read when a change happens, so nothing has to
    /// watch either setting.
    private static var allowsCrossFade: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// Changes the style, optionally with a short cross-fade. The fade is
    /// skipped while the window is not on screen and when `allowsCrossFade` is
    /// false. Core Animation runs it in the window server, not in Hueline.
    func setStyle(_ newStyle: OverlayStyle, animated: Bool) {
        guard newStyle != style else { return }
        style = newStyle
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if animated, window?.isVisible == true, Self.allowsCrossFade {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = Self.transitionDuration
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer?.add(transition, forKey: "styleTransition")
        } else {
            // A cross-fade still running would hide the new style until it ends.
            layer?.removeAnimation(forKey: "styleTransition")
        }
        applyStyle()
        CATransaction.commit()
    }

    /// Fades the whole overlay in from transparent. Core Animation runs this
    /// in the window server, not in Hueline's process.
    func fadeIn(duration: TimeInterval) {
        guard let layer else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.toValue = 1
        animation.duration = duration
        layer.add(animation, forKey: "fadeIn")
    }

    override func layout() {
        super.layout()
        #if DEBUG
        if !loggedGeometry, let layer {
            loggedGeometry = true
            Logger(subsystem: "io.github.hueline.Hueline", category: "Overlay").info("""
                Overlay layer: geometryFlipped=\(layer.isGeometryFlipped) \
                contentsFlipped=\(self.fillLayer.contentsAreFlipped())
                """)
        }
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillLayer.frame = bounds
        // The gradient direction depends on the aspect ratio.
        updateGradientPoints()
        updateFadeMask()
        CATransaction.commit()
    }

    private func applyStyle() {
        switch style.fill {
        case .solid(let color):
            fillLayer.colors = [color.cgColor, color.cgColor]
            fillLayer.locations = [0, 1]
        case .linearGradient(_, let stops):
            fillLayer.colors = stops.map(\.color.cgColor)
            fillLayer.locations = stops.map { NSNumber(value: $0.position) }
        }
        fillLayer.opacity = Float(style.opacity)
        updateGradientPoints()
    }

    /// Sets the gradient's start and end points for a CSS-style angle.
    private func updateGradientPoints() {
        guard case .linearGradient(let angle, _) = style.fill else {
            fillLayer.startPoint = CGPoint(x: 0, y: 0.5)
            fillLayer.endPoint = CGPoint(x: 1, y: 0.5)
            return
        }
        let points = OverlayStyle.gradientPoints(angle: angle, size: bounds.size, flipped: fillLayer.contentsAreFlipped())
        fillLayer.startPoint = points.start
        fillLayer.endPoint = points.end
    }

    /// Fades the bottom `bottomFadeHeight` points to transparent, or removes
    /// the mask when `fadesBottomEdge` is off.
    private func updateFadeMask() {
        guard let layer else { return }
        guard fadesBottomEdge, bounds.height > 0 else {
            layer.mask = nil
            return
        }
        let fadeMask = (layer.mask as? CAGradientLayer) ?? CAGradientLayer()
        fadeMask.frame = bounds
        let opaque = CGColor(gray: 0, alpha: 1), clear = CGColor(gray: 0, alpha: 0)
        fadeMask.colors = [clear, opaque, opaque]
        let fade = min(1, Self.bottomFadeHeight / bounds.height)
        fadeMask.locations = [0, NSNumber(value: Double(fade)), 1]
        // Unit coordinates: y up unless the layer's contents are flipped.
        let flipped = fillLayer.contentsAreFlipped()
        fadeMask.startPoint = CGPoint(x: 0.5, y: flipped ? 1 : 0)
        fadeMask.endPoint = CGPoint(x: 0.5, y: flipped ? 0 : 1)
        layer.mask = fadeMask
    }
}
