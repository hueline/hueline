// Overlay height check: runs the app's own calculation with the sizes of known
// displays, including ones that are not available for testing.
// Run it with scripts/check-overlay-height.sh.
import CoreGraphics
import Foundation

let cases: [(label: String, safeAreaTop: CGFloat, menuBar: CGFloat, expected: CGFloat)] = [
    ("notched display", 32, 33, 32),
    ("notched display, other scaling", 38, 39, 38),
    ("camera cutout", 40, 45, 45),
    ("no camera, 30 pt menu bar", 0, 30, 30),
    ("no camera, 24 pt menu bar", 0, 24, 24),
    // Edges of the rule.
    ("difference exactly 2 pt", 32, 34, 32),
    ("difference just over 2 pt", 32, 34.5, 34.5),
    ("safe area as tall as the menu bar", 33, 33, 33),
    ("safe area taller than the menu bar", 38, 33, 33),
]

var failures = 0
for test in cases {
    let height = OverlayHeight.height(safeAreaTop: test.safeAreaTop, menuBarHeight: test.menuBar)
    let passes = height == test.expected
    if !passes { failures += 1 }
    let label = test.label.padding(toLength: 36, withPad: " ", startingAt: 0)
    print("\(label) safe area \(test.safeAreaTop), menu bar \(test.menuBar) -> \(height) (expected \(test.expected)) \(passes ? "pass" : "FAIL")")
}
print(failures == 0 ? "All \(cases.count) checks passed." : "FAILED: \(failures) of \(cases.count)")
exit(failures == 0 ? 0 : 1)
