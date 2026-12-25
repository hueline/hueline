// Theme preview: renders every built-in theme, both variants, at menu bar
// size over four backgrounds into one PNG. Uses the app's own theme model,
// so the colors, opacities and gradient geometry match the app.
// Run it with scripts/render-theme-preview.sh.
import AppKit
import ImageIO

let themesFolder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let scale = CGFloat(Double(CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "2") ?? 2)

// MARK: Themes

let urls = ((try? FileManager.default.contentsOfDirectory(at: themesFolder, includingPropertiesForKeys: nil)) ?? [])
    .filter { $0.pathExtension == "json" }
let themes = ThemeLibrary.sorted(
    [Theme.default] + ThemeLibrary.load(urls, excludingIDs: [Theme.default.id]) { print("warning: \($0)") }
)

// MARK: Layout (points)

let stripSize = CGSize(width: 1512, height: 33)   // menu bar of a 1512-point-wide display
let margin: CGFloat = 40
let labelColumn: CGFloat = 86                      // background names left of the strips
let columnGap: CGFloat = 48
let stripGap: CGFloat = 4
let titleHeight: CGFloat = 26
let rowGap: CGFloat = 26
let headerHeight: CGFloat = 92

enum Background: String, CaseIterable {
    case white = "White", black = "Black", midGray = "Mid gray", pattern = "Pattern"
}

let columnWidth = labelColumn + stripSize.width
let blockHeight = titleHeight + CGFloat(Background.allCases.count) * (stripSize.height + stripGap) - stripGap
var pageSize = CGSize(
    width: margin * 2 + columnWidth * 2 + columnGap,
    height: margin * 2 + headerHeight + CGFloat(themes.count) * (blockHeight + rowGap) - rowGap
)

// MARK: Drawing helpers

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
/// Creates a drawing context for a page of `size` points and makes it current.
func makeContext(_ size: CGSize) -> CGContext {
    guard let context = CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
        bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fatalError("Could not create the drawing context") }
    context.scaleBy(x: scale, y: scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    return context
}
var context = makeContext(pageSize)

/// Converts a rectangle given from the top of the page into drawing coordinates (y up).
@MainActor func rect(x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) -> CGRect {
    CGRect(x: x, y: pageSize.height - top - height, width: width, height: height)
}

func gray(_ value: CGFloat) -> CGColor { CGColor(srgbRed: value, green: value, blue: value, alpha: 1) }

func draw(_ text: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor) {
    NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
    ]).draw(at: point)
}

func textWidth(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> CGFloat {
    NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
}

/// Fills `area` with an overlay style (fill + opacity), like the app's overlay layer.
@MainActor func drawStyle(_ style: OverlayStyle, in area: CGRect) {
    context.saveGState()
    context.clip(to: area)
    context.setAlpha(style.opacity)
    switch style.fill {
    case .solid(let color):
        context.setFillColor(color.cgColor)
        context.fill(area)
    case .linearGradient(let angle, let stops):
        let gradient = CGGradient(
            colorsSpace: sRGB, colors: stops.map(\.color.cgColor) as CFArray,
            locations: stops.map { CGFloat($0.position) }
        )!
        let points = OverlayStyle.gradientPoints(angle: angle, size: area.size, flipped: false)
        func place(_ unit: CGPoint) -> CGPoint {
            CGPoint(x: area.minX + unit.x * area.width, y: area.minY + unit.y * area.height)
        }
        context.drawLinearGradient(
            gradient, start: place(points.start), end: place(points.end),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    context.restoreGState()
}

/// A colorful, textured test background, generated here (no image files):
/// a multi-hue gradient with soft diagonal waves and fine noise.
let patternImage: CGImage = {
    let width = Int(stripSize.width * scale), height = Int(stripSize.height * scale)
    var pixels = [UInt8](repeating: 255, count: width * height * 4)
    let hues: [(Double, Double, Double)] = [
        (0.10, 0.36, 0.42), (0.86, 0.45, 0.35), (0.93, 0.78, 0.38), (0.48, 0.32, 0.62), (0.45, 0.72, 0.86),
    ]
    var seed: UInt32 = 12345
    func noise() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed >> 8) / Double(1 << 24) - 0.5
    }
    for y in 0..<height {
        for x in 0..<width {
            let position = Double(x) / Double(width - 1) * Double(hues.count - 1)
            let index = min(Int(position), hues.count - 2)
            let t = position - Double(index)
            let wave = 0.10 * sin(Double(x + 2 * y) / (18 * Double(scale)))
            let grain = 0.06 * noise()
            let (a, b) = (hues[index], hues[index + 1])
            let components = [a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t]
            for channel in 0..<3 {
                let value = min(max(components[channel] + wave + grain, 0), 1)
                pixels[(y * width + x) * 4 + channel] = UInt8(value * 255)
            }
        }
    }
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
    )!
}()

@MainActor func drawBackground(_ background: Background, in area: CGRect) {
    switch background {
    case .white: context.setFillColor(gray(1)); context.fill(area)
    case .black: context.setFillColor(gray(0)); context.fill(area)
    case .midGray: context.setFillColor(gray(0.5)); context.fill(area)
    case .pattern: context.draw(patternImage, in: area)
    }
}

/// Sample menu bar content in the variant's text color.
@MainActor func drawMenuBarText(in area: CGRect, color: NSColor) {
    let size: CGFloat = 13
    let baseline = area.minY + (area.height - 16) / 2
    var x = area.minX + 16
    draw("\u{F8FF}", at: CGPoint(x: x, y: baseline), size: 15, color: color)
    x += 32
    draw("Finder", at: CGPoint(x: x, y: baseline), size: size, weight: .bold, color: color)
    x += textWidth("Finder", size: size, weight: .bold) + 20
    for item in ["File", "Edit", "View", "Go", "Window", "Help"] {
        draw(item, at: CGPoint(x: x, y: baseline), size: size, color: color)
        x += textWidth(item, size: size) + 20
    }
    let clock = "Mon 21:00"
    draw(clock, at: CGPoint(x: area.maxX - 16 - textWidth(clock, size: size), y: baseline), size: size, color: color)
}

// MARK: Page

context.setFillColor(gray(0.96))
context.fill(CGRect(origin: .zero, size: pageSize))

let ink = NSColor(white: 0.12, alpha: 1)
let secondaryInk = NSColor(white: 0.42, alpha: 1)
draw("Hueline built-in themes", at: rect(x: margin, top: margin, width: 0, height: 26).origin, size: 22, weight: .semibold, color: ink)
draw(
    "Each strip is a menu bar (1512 × 33 pt) with the theme over a white, black, mid-gray and colorful background. "
        + "Left: forLightText (white menu bar text). Right: forDarkText (black menu bar text). "
        + "Ratios: worst-case contrast from scripts/check-themes.sh.",
    at: rect(x: margin, top: margin + 34, width: 0, height: 16).origin, size: 13, color: secondaryInk
)
for (index, title) in ["forLightText — white menu bar text", "forDarkText — black menu bar text"].enumerated() {
    let x = margin + CGFloat(index) * (columnWidth + columnGap) + labelColumn
    draw(title, at: rect(x: x, top: margin + 62, width: 0, height: 18).origin, size: 15, weight: .semibold, color: ink)
}

for (row, theme) in themes.enumerated() {
    let top = margin + headerHeight + CGFloat(row) * (blockHeight + rowGap)
    for (column, textColor) in [MenuBarTextColor.light, .dark].enumerated() {
        let style = theme.style(for: textColor)
        let left = margin + CGFloat(column) * (columnWidth + columnGap)
        let lowest = ThemeContrast.lowestRatio(for: style, textColor: textColor)
        let isDefault = theme.id == Theme.default.id
        let title = "\(theme.name)\(isDefault ? " (default)" : "")"
        draw(title, at: rect(x: left + labelColumn, top: top, width: 0, height: 18).origin, size: 14, weight: .semibold, color: ink)
        let details = "\(theme.category.displayName) · \(textColor == .light ? "forLightText" : "forDarkText") · "
            + String(format: "opacity %.0f%% · lowest %.2f:1", style.opacity * 100, lowest)
        draw(
            details,
            at: rect(x: left + labelColumn + textWidth(title, size: 14, weight: .semibold) + 12, top: top + 1, width: 0, height: 16).origin,
            size: 12, color: secondaryInk
        )
        for (index, background) in Background.allCases.enumerated() {
            let stripTop = top + titleHeight + CGFloat(index) * (stripSize.height + stripGap)
            let area = rect(x: left + labelColumn, top: stripTop, width: stripSize.width, height: stripSize.height)
            drawBackground(background, in: area)
            drawStyle(style, in: area)
            drawMenuBarText(in: area, color: textColor == .light ? .white : .black)
            draw(background.rawValue, at: CGPoint(x: left, y: area.minY + 9), size: 11, color: secondaryInk)
        }
    }
}

// MARK: Output

@MainActor func writePNG(_ context: CGContext, to url: URL) {
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
    else { fatalError("Could not create the PNG") }
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(url.path)") }
    print("Wrote \(url.path) (\(image.width) × \(image.height) px, \(themes.count) themes)")
}
writePNG(context, to: outputURL)

// MARK: Pattern sheet
// Only the colorful background, every theme stacked, both variants side by
// side: the hardest case for telling themes apart at a glance.

let sheetRow = stripSize.height + 6
let nameColumn: CGFloat = 130
pageSize = CGSize(
    width: margin * 2 + nameColumn + stripSize.width * 2 + columnGap,
    height: margin * 2 + 40 + CGFloat(themes.count) * sheetRow
)
context = makeContext(pageSize)
context.setFillColor(gray(0.96))
context.fill(CGRect(origin: .zero, size: pageSize))
for (index, title) in ["forLightText over the colorful background", "forDarkText over the colorful background"].enumerated() {
    let x = margin + nameColumn + CGFloat(index) * (stripSize.width + columnGap)
    draw(title, at: rect(x: x, top: margin, width: 0, height: 18).origin, size: 15, weight: .semibold, color: ink)
}
for (row, theme) in themes.enumerated() {
    let top = margin + 40 + CGFloat(row) * sheetRow
    for (column, textColor) in [MenuBarTextColor.light, .dark].enumerated() {
        let area = rect(
            x: margin + nameColumn + CGFloat(column) * (stripSize.width + columnGap), top: top,
            width: stripSize.width, height: stripSize.height
        )
        drawBackground(.pattern, in: area)
        drawStyle(theme.style(for: textColor), in: area)
        drawMenuBarText(in: area, color: textColor == .light ? .white : .black)
        if column == 0 {
            draw(theme.name, at: CGPoint(x: margin, y: area.minY + 9), size: 13, weight: .semibold, color: ink)
        }
    }
}
writePNG(context, to: outputURL.deletingLastPathComponent().appendingPathComponent("themes-pattern.png"))
