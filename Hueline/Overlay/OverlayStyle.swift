import CoreGraphics
import Foundation

/// What the overlay draws behind the menu bar: a fill and an opacity.
///
/// A theme has two styles, one for white and one for black menu bar text
/// (see `Theme`). The model uses only Foundation and Core Graphics and is
/// `Codable`, so the app, the theme files and the scripts in `scripts/`
/// (theme check, theme preview) share it.
struct OverlayStyle: Equatable, Sendable {
    var fill: Fill

    /// Opacity of the whole layer, from 0 (invisible) to 1 (opaque).
    var opacity: Double
}

extension OverlayStyle {
    enum Fill: Equatable, Sendable {
        case solid(RGBColor)
        /// A CSS-style linear gradient: `angle` in degrees, where 0 points
        /// from bottom to top and 90 from left to right (clockwise).
        case linearGradient(angle: Double, stops: [GradientStop])

        /// Every color the fill shows, used by the contrast check.
        var colors: [RGBColor] {
            switch self {
            case .solid(let color): [color]
            case .linearGradient(_, let stops): stops.map(\.color)
            }
        }
    }

    struct GradientStop: Equatable, Sendable, Codable {
        var color: RGBColor
        /// Position along the gradient line, from 0 (start) to 1 (end).
        var position: Double
    }
}

extension OverlayStyle {
    /// Start and end points in the layer's unit coordinates for a CSS angle
    /// (0° = bottom to top, 90° = left to right). As in CSS, the gradient line
    /// is long enough for the first and last colors to reach the corners.
    static func gradientPoints(angle: Double, size: CGSize, flipped: Bool) -> (start: CGPoint, end: CGPoint) {
        guard size.width > 0, size.height > 0 else { return (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)) }
        let radians = angle * .pi / 180
        // Direction in a y-up coordinate system.
        let dx = sin(radians), dy = cos(radians)
        let halfLength = (abs(size.width * dx) + abs(size.height * dy)) / 2
        func unit(_ sign: Double) -> CGPoint {
            let x = size.width / 2 + sign * dx * halfLength
            let y = size.height / 2 + sign * dy * halfLength
            let unitY = y / size.height
            return CGPoint(x: x / size.width, y: flipped ? 1 - unitY : unitY)
        }
        return (unit(-1), unit(1))
    }
}

/// An opaque sRGB color, written as `"#RRGGBB"` in theme files.
struct RGBColor: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Parses `#RRGGBB` (the `#` is required, letters in either case).
    init?(hex: String) {
        // Digits checked first: the integer parser also accepts a sign.
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    var hex: String {
        func byte(_ component: Double) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

// MARK: - Theme file format

extension RGBColor: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = RGBColor(hex: text) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Color \"\(text)\" is not in #RRGGBB format"
            )
        }
        self = color
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

extension OverlayStyle: Codable {
    private enum CodingKeys: String, CodingKey { case fill, opacity }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fill = try container.decode(Fill.self, forKey: .fill)
        opacity = try container.decode(Double.self, forKey: .opacity)
        guard (0...1).contains(opacity) else {
            throw DecodingError.dataCorruptedError(
                forKey: .opacity, in: container, debugDescription: "Opacity must be between 0 and 1"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(fill, forKey: .fill)
        try container.encode(opacity, forKey: .opacity)
    }
}

extension OverlayStyle.Fill: Codable {
    private enum CodingKeys: String, CodingKey { case type, color, angle, stops }

    /// Upper limit on gradient stops, to keep theme files simple.
    static let maximumStops = 8

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "solid":
            self = .solid(try container.decode(RGBColor.self, forKey: .color))
        case "linearGradient":
            let angle = try container.decode(Double.self, forKey: .angle)
            let stops = try container.decode([OverlayStyle.GradientStop].self, forKey: .stops)
            guard angle.isFinite else {
                throw DecodingError.dataCorruptedError(forKey: .angle, in: container, debugDescription: "Angle must be a number")
            }
            guard (2...Self.maximumStops).contains(stops.count) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .stops, in: container, debugDescription: "A gradient needs 2 to \(Self.maximumStops) stops"
                )
            }
            let positions = stops.map(\.position)
            guard positions.allSatisfy({ (0...1).contains($0) }), positions == positions.sorted() else {
                throw DecodingError.dataCorruptedError(
                    forKey: .stops, in: container,
                    debugDescription: "Stop positions must be between 0 and 1, in increasing order"
                )
            }
            self = .linearGradient(angle: angle, stops: stops)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container,
                debugDescription: "Unknown fill type \"\(type)\" (expected \"solid\" or \"linearGradient\")"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .solid(let color):
            try container.encode("solid", forKey: .type)
            try container.encode(color, forKey: .color)
        case .linearGradient(let angle, let stops):
            try container.encode("linearGradient", forKey: .type)
            try container.encode(angle, forKey: .angle)
            try container.encode(stops, forKey: .stops)
        }
    }
}
