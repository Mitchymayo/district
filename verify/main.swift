import CoreGraphics
import Foundation

// Checks for the layout maths. Built and run by build.sh; a failure stops the build.
var failures = 0
func expect(_ got: CGRect?, _ want: CGRect, _ name: String) {
    if got != want {
        failures += 1
        print("FAIL \(name): got \(String(describing: got)), want \(want)")
    }
}

// A 1440x875 visible area that starts 25pt up (Dock at the bottom), on a display left of the origin.
let vf = CGRect(x: -1440, y: 25, width: 1440, height: 875)
let win = CGRect(x: -1000, y: 200, width: 600, height: 400)

expect(Layout.frame(for: .leftHalf, visible: vf, window: win), CGRect(x: -1440, y: 25, width: 720, height: 875), "leftHalf")
expect(Layout.frame(for: .rightHalf, visible: vf, window: win), CGRect(x: -720, y: 25, width: 720, height: 875), "rightHalf")
// Odd height: the bottom row gets 437, the top row gets the extra pixel (438).
expect(Layout.frame(for: .topHalf, visible: vf, window: win), CGRect(x: -1440, y: 462, width: 1440, height: 438), "topHalf")
expect(Layout.frame(for: .bottomHalf, visible: vf, window: win), CGRect(x: -1440, y: 25, width: 1440, height: 437), "bottomHalf")
expect(Layout.frame(for: .topLeft, visible: vf, window: win), CGRect(x: -1440, y: 462, width: 720, height: 438), "topLeft")
expect(Layout.frame(for: .topRight, visible: vf, window: win), CGRect(x: -720, y: 462, width: 720, height: 438), "topRight")
expect(Layout.frame(for: .bottomLeft, visible: vf, window: win), CGRect(x: -1440, y: 25, width: 720, height: 437), "bottomLeft")
expect(Layout.frame(for: .bottomRight, visible: vf, window: win), CGRect(x: -720, y: 25, width: 720, height: 437), "bottomRight")
expect(Layout.frame(for: .firstThird, visible: vf, window: win), CGRect(x: -1440, y: 25, width: 480, height: 875), "firstThird")
expect(Layout.frame(for: .centerThird, visible: vf, window: win), CGRect(x: -960, y: 25, width: 480, height: 875), "centerThird")
expect(Layout.frame(for: .lastThird, visible: vf, window: win), CGRect(x: -480, y: 25, width: 480, height: 875), "lastThird")
expect(Layout.frame(for: .firstTwoThirds, visible: vf, window: win), CGRect(x: -1440, y: 25, width: 960, height: 875), "firstTwoThirds")
expect(Layout.frame(for: .lastTwoThirds, visible: vf, window: win), CGRect(x: -960, y: 25, width: 960, height: 875), "lastTwoThirds")
expect(Layout.frame(for: .maximize, visible: vf, window: win), vf, "maximize")
expect(Layout.frame(for: .center, visible: vf, window: win), CGRect(x: -1020, y: 263, width: 600, height: 400), "center")

// A window bigger than the screen is shrunk to fit when centred.
let huge = CGRect(x: 0, y: 0, width: 3000, height: 2000)
expect(Layout.frame(for: .center, visible: vf, window: huge), vf, "center clamps")

// Thirds on a width that does not divide by 3: the zones must tile with no gap or overlap.
let odd = CGRect(x: 0, y: 0, width: 1000, height: 600)
let a = Layout.frame(for: .firstThird, visible: odd, window: win)!
let b = Layout.frame(for: .centerThird, visible: odd, window: win)!
let c = Layout.frame(for: .lastThird, visible: odd, window: win)!
if a.maxX != b.minX || b.maxX != c.minX || c.maxX != odd.maxX {
    failures += 1
    print("FAIL thirds do not tile: \(a) \(b) \(c)")
}

// Not fixed zones.
for action in [Action.restore, .nextDisplay, .prevDisplay] where Layout.frame(for: action, visible: vf, window: win) != nil {
    failures += 1
    print("FAIL \(action) should have no fixed frame")
}

// Moving a left half to a bigger display keeps it a left half.
let small = CGRect(x: 0, y: 0, width: 1000, height: 600)
let big = CGRect(x: 1000, y: -200, width: 2000, height: 1200)
expect(Layout.moved(CGRect(x: 0, y: 0, width: 500, height: 600), from: small, to: big),
       CGRect(x: 1000, y: -200, width: 1000, height: 1200), "moved left half")
// A window hanging off the source screen is pulled fully onto the target.
expect(Layout.moved(CGRect(x: 800, y: 300, width: 500, height: 600), from: small, to: big),
       CGRect(x: 2000, y: -200, width: 1000, height: 1200), "moved clamps")

// Display cycling wraps, and does nothing with one display.
if Layout.displayIndex(from: 0, count: 1, forward: true) != nil { failures += 1; print("FAIL single display") }
if Layout.displayIndex(from: 1, count: 2, forward: true) != 0 { failures += 1; print("FAIL wrap forward") }
if Layout.displayIndex(from: 0, count: 3, forward: false) != 2 { failures += 1; print("FAIL wrap back") }

// Stage Manager strip: 190pt kept clear on the left (or right when the Dock is on the left).
let wide = CGRect(x: 0, y: 0, width: 1512, height: 900)
expect(Layout.reservingStrip(wide, width: 190, onRight: false), CGRect(x: 190, y: 0, width: 1322, height: 900), "strip left")
expect(Layout.reservingStrip(wide, width: 190, onRight: true), CGRect(x: 0, y: 0, width: 1322, height: 900), "strip right")
expect(Layout.reservingStrip(CGRect(x: 0, y: 0, width: 500, height: 900), width: 190, onRight: false),
       CGRect(x: 0, y: 0, width: 500, height: 900), "strip skipped on a narrow screen")
// A left half next to the strip starts after it.
expect(Layout.frame(for: .leftHalf, visible: Layout.reservingStrip(wide, width: 190, onRight: false), window: win),
       CGRect(x: 190, y: 0, width: 661, height: 900), "leftHalf beside strip")

// Drag zones on a 1512x982 screen.
let scr = CGRect(x: 0, y: 0, width: 1512, height: 982)
func zone(_ x: CGFloat, _ y: CGFloat, _ want: Action?, _ name: String) {
    let got = Layout.edgeAction(cursor: CGPoint(x: x, y: y), screen: scr)
    if got != want {
        failures += 1
        print("FAIL zone \(name): got \(String(describing: got)), want \(String(describing: want))")
    }
}
zone(700, 500, nil, "middle")
zone(0, 500, .leftHalf, "left edge")
zone(1511, 500, .rightHalf, "right edge")
zone(700, 981, .maximize, "top edge")
zone(0, 981, .topLeft, "top-left corner")
zone(10, 981, .topLeft, "top edge near left corner")
zone(0, 960, .topLeft, "left edge near top corner")
zone(1511, 981, .topRight, "top-right corner")
zone(0, 0, .bottomLeft, "bottom-left corner")
zone(1511, 10, .bottomRight, "right edge near bottom corner")
zone(300, 0, .firstThird, "bottom edge, left")
zone(756, 0, .centerThird, "bottom edge, middle")
zone(1200, 0, .lastThird, "bottom edge, right")
zone(20, 500, nil, "just inside the left edge")

if failures > 0 {
    print("✗ \(failures) layout check(s) failed")
    exit(1)
}
print("✓ layout checks passed")
