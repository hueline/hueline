// Theme check: decodes every built-in theme file with the app's own model,
// prints the worst-case contrast ratio of every color of every style, checks
// all styles at every stop of the opacity slider and checks that broken theme
// files are skipped instead of crashing.
// Run it with scripts/check-themes.sh.
import Foundation

let themesFolder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var failures: [String] = []

// MARK: Built-in themes

let urls = ((try? FileManager.default.contentsOfDirectory(at: themesFolder, includingPropertiesForKeys: nil)) ?? [])
    .filter { $0.pathExtension == "json" }
let loaded = ThemeLibrary.load(urls, excludingIDs: [Theme.default.id]) { failures.append($0) }
let themes = ThemeLibrary.sorted([Theme.default] + loaded)
if loaded.count != urls.count { failures.append("Loaded \(loaded.count) of \(urls.count) theme files") }

func pad(_ text: String, _ width: Int) -> String { text.padding(toLength: width, withPad: " ", startingAt: 0) }

print("Worst-case contrast (minimum \(ThemeContrast.minimumRatio):1)")
print("forLightText: white text over the style on a white wallpaper")
print("forDarkText:  black text over the style on a black wallpaper")
print("")
print(pad("Theme", 16) + pad("Variant", 14) + pad("Color", 9) + pad("Opacity", 9) + pad("Ratio", 9) + "Result")
for theme in themes {
    for result in ThemeContrast.results(for: theme) {
        let variant = result.textColor == .light ? "forLightText" : "forDarkText"
        let ratio = String(format: "%.2f:1", result.ratio)
        print(pad(theme.id, 16) + pad(variant, 14) + pad(result.color.hex, 9)
            + pad(String(format: "%.2f", result.opacity), 9) + pad(ratio, 9) + (result.passes ? "pass" : "FAIL"))
        if !result.passes { failures.append("\(theme.id) \(variant) \(result.color.hex): \(ratio)") }
    }
}

// MARK: Summary per theme

print("")
print("Summary: lowest ratio per style (colors between gradient stops included), and the lowest opacity that still passes")
print(pad("Theme", 16) + pad("Light text: opacity / lowest / min opacity", 46) + "Dark text: opacity / lowest / min opacity")
var lowest: (String, Double) = ("", .infinity)
for theme in themes {
    var columns: [String] = []
    for textColor in [MenuBarTextColor.light, .dark] {
        let style = theme.style(for: textColor)
        let ratio = ThemeContrast.lowestRatio(for: style, textColor: textColor)
        let minimum = ThemeContrast.minimumOpacity(for: style, textColor: textColor).map { String(format: "%.0f%%", $0 * 100) } ?? "none"
        let variant = textColor == .light ? "forLightText" : "forDarkText"
        if ratio < lowest.1 { lowest = ("\(theme.id) \(variant)", ratio) }
        columns.append(String(format: "%.0f%% / %.2f:1 / %@", style.opacity * 100, ratio, minimum))
    }
    print(pad(theme.id, 16) + pad(columns[0], 46) + columns[1])
}
print(String(format: "Lowest ratio overall: %.2f:1 (%@)", lowest.1, lowest.0))

// MARK: Every stop of the opacity slider

print("")
print("Opacity slider: lowest ratio of each style at every stop (0% = the theme's own opacity)")
print(pad("Theme", 16) + pad("Variant", 14) + OpacityLevel.allLevels.map { pad("\($0.percent)%", 7) }.joined())
var checkedCombinations = 0
for theme in themes {
    for textColor in [MenuBarTextColor.light, .dark] {
        let variant = textColor == .light ? "forLightText" : "forDarkText"
        let defaultOpacity = theme.style(for: textColor).opacity
        var row = pad(theme.id, 16) + pad(variant, 14)
        var previousOpacity = -1.0
        for level in OpacityLevel.allLevels {
            let style = level.applied(to: theme.style(for: textColor))
            let ratio = ThemeContrast.lowestRatio(for: style, textColor: textColor)
            row += pad(String(format: "%.2f", ratio), 7)
            checkedCombinations += 1
            if ratio < ThemeContrast.minimumRatio {
                failures.append("\(theme.id) \(variant) at \(level.percent)%: \(String(format: "%.2f:1", ratio))")
            }
            // No dead zone and never below the theme's own opacity.
            let opacity = style.opacity
            if opacity < defaultOpacity || opacity <= previousOpacity {
                failures.append("\(theme.id) \(variant) at \(level.percent)%: opacity \(opacity) does not increase")
            }
            previousOpacity = opacity
        }
        if abs(previousOpacity - 1) > 1e-9 { failures.append("\(theme.id) \(variant): last stop is not opaque") }
        print(row)
    }
}
print("Checked \(checkedCombinations) combinations (\(themes.count) themes × 2 variants × \(OpacityLevel.allLevels.count) stops)")

// MARK: Broken theme files are rejected

// A fixed valid theme (independent of the built-in files), broken one way per case.
let valid = """
    {
      "formatVersion": 1,
      "id": "sample",
      "name": "Sample",
      "category": "minimal",
      "author": "Hueline",
      "version": "1.0",
      "forLightText": { "fill": { "type": "solid", "color": "#26292E" }, "opacity": 0.72 },
      "forDarkText": { "fill": { "type": "solid", "color": "#CDD2D9" }, "opacity": 0.64 }
    }
    """
guard (try? Theme.decode(from: Data(valid.utf8))) != nil else { fatalError("The sample theme must be valid") }
let broken: [(String, String)] = [
    ("not JSON", "{ this is not json"),
    ("missing field", valid.replacingOccurrences(of: "\"name\": \"Sample\",", with: "")),
    ("bad color", valid.replacingOccurrences(of: "#26292E", with: "#26292")),
    ("sign in a color", valid.replacingOccurrences(of: "#26292E", with: "#+2629E")),
    ("opacity out of range", valid.replacingOccurrences(of: "0.64", with: "1.5")),
    ("unknown fill type", valid.replacingOccurrences(of: "\"solid\", \"color\": \"#26292E\"", with: "\"radial\", \"color\": \"#26292E\"")),
    ("newer format", valid.replacingOccurrences(of: "\"formatVersion\": 1", with: "\"formatVersion\": 2")),
    ("bad ID", valid.replacingOccurrences(of: "\"sample\"", with: "\"Sample Theme\"")),
    ("one gradient stop", """
        {"formatVersion":1,"id":"x","name":"X","category":"gradient","author":"a","version":"1",
         "forLightText":{"fill":{"type":"linearGradient","angle":90,"stops":[{"color":"#000000","position":0}]},"opacity":0.8},
         "forDarkText":{"fill":{"type":"solid","color":"#FFFFFF"},"opacity":0.6}}
        """),
    ("unordered stops", """
        {"formatVersion":1,"id":"x","name":"X","category":"gradient","author":"a","version":"1",
         "forLightText":{"fill":{"type":"linearGradient","angle":90,"stops":[{"color":"#000000","position":1},{"color":"#111111","position":0}]},"opacity":0.8},
         "forDarkText":{"fill":{"type":"solid","color":"#FFFFFF"},"opacity":0.6}}
        """),
]

print("")
print("Broken theme files (each must be skipped with a message)")
let brokenFolder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try? FileManager.default.removeItem(at: brokenFolder)
try! FileManager.default.createDirectory(at: brokenFolder, withIntermediateDirectories: true)
for (index, (label, text)) in broken.enumerated() {
    let url = brokenFolder.appendingPathComponent("broken-\(index).json")
    try! Data(text.utf8).write(to: url)
    var messages: [String] = []
    let result = ThemeLibrary.load([url]) { messages.append($0) }
    let ok = result.isEmpty && messages.count == 1
    print(pad(label, 22) + (ok ? "skipped: " + messages[0] : "NOT SKIPPED"))
    if !ok { failures.append("Broken file not skipped: \(label)") }
}
// A missing file is skipped, the rest still load.
let missing = themesFolder.appendingPathComponent("does-not-exist.json")
var skipped: [String] = []
let partial = ThemeLibrary.load([missing] + urls) { skipped.append($0) }
// The message must not contain the folder: it can include the user's name.
let missingOK = partial.count == urls.count && skipped.count == 1 && !skipped[0].contains("/")
print(pad("missing file", 22) + (missingOK ? "skipped, others loaded" : "WRONG"))
if !missingOK { failures.append("Missing file handling") }

print("")
if failures.isEmpty {
    print("All checks passed (\(themes.count) themes).")
} else {
    print("FAILED:")
    failures.forEach { print("  - \($0)") }
    exit(1)
}
