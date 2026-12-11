import AppKit

/// Screen geometry shared by the hotkeys and drag snapping.
enum Screens {
    /// Displays ordered left to right, then bottom to top.
    static func ordered() -> [NSScreen] {
        NSScreen.screens.sorted {
            $0.frame.minX != $1.frame.minX ? $0.frame.minX < $1.frame.minX : $0.frame.minY < $1.frame.minY
        }
    }

    /// Accessibility and Quartz use the top-left of the primary display with y growing down.
    /// AppKit uses the bottom-left with y growing up. The flip is its own inverse.
    static func flip(_ r: CGRect) -> CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: r.minX, y: primaryTop - r.maxY, width: r.width, height: r.height)
    }

    static func flip(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
    }

    /// The area windows may be snapped into: the visible frame (no menu bar or Dock),
    /// minus the Stage Manager strip when that screen is showing one.
    static func usableFrame(of screen: NSScreen) -> CGRect {
        guard StageManager.reservesStrip(on: screen) else { return screen.visibleFrame }
        return Layout.reservingStrip(screen.visibleFrame, width: StageManager.stripWidth,
                                     onRight: StageManager.stripOnRight)
    }

    static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }
    }
}

/// Reads Stage Manager's state so snapped windows leave its strip of recent apps uncovered.
/// A window that overlaps the strip makes macOS slide the strip off screen.
enum StageManager {
    /// Width kept clear for the strip. Same default Rectangle uses.
    static let stripWidth: CGFloat = 190

    private static let domain = "com.apple.WindowManager" as CFString

    private static func flag(_ key: String) -> Bool {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain) as? Bool ?? false
    }

    /// Stage Manager is switched on.
    static var isOn: Bool { flag("GloballyEnabled") }

    /// "Show recent apps in Stage Manager" is off, so there is no strip to protect.
    static var stripHidden: Bool { flag("AutoHide") }

    /// The strip sits on the left unless the Dock is there, in which case it moves to the right.
    static var stripOnRight: Bool {
        CFPreferencesAppSynchronize("com.apple.dock" as CFString)
        return CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String == "left"
    }

    /// True when this screen has a strip with at least one app in it.
    static func reservesStrip(on screen: NSScreen) -> Bool {
        guard isOn, !stripHidden else { return false }
        guard let thumbnails = stripThumbnails() else { return true } // cannot tell: play safe
        let onRight = stripOnRight
        let screens = NSScreen.screens
        // Each thumbnail belongs to the screen whose strip edge it is closest to. When the
        // strip is slid away, its thumbnails sit just past that edge, so nearness still works.
        func distance(_ thumb: CGRect, _ s: NSScreen) -> CGFloat? {
            let frame = Screens.flip(s.frame) // Quartz coordinates, like the thumbnails
            guard thumb.maxY > frame.minY, thumb.minY < frame.maxY else { return nil }
            return abs(thumb.midX - (onRight ? frame.maxX : frame.minX))
        }
        return thumbnails.contains { thumb in
            guard let mine = distance(thumb, screen) else { return false }
            return !screens.contains { other in
                other != screen && (distance(thumb, other) ?? .infinity) < mine
            }
        }
    }

    /// Frames of the strip's app thumbnails (Quartz coordinates), or nil if the window list
    /// could not be read. Only the owner name and bounds are used, which need no permission.
    private static func stripThumbnails() -> [CGRect]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              !list.isEmpty else { return nil }
        return list.compactMap { info in
            guard info[kCGWindowOwnerName as String] as? String == "WindowManager",
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return rect
        }
    }
}

/// macOS's own drag-to-edge tiling, which fights District's drag snapping when both are on.
enum NativeTiling {
    private static let domain = "com.apple.WindowManager" as CFString
    private static let keys = ["EnableTilingByEdgeDrag", "EnableTopTilingByEdgeDrag"]

    /// The settings default to on when they have never been changed.
    static var edgeDragIsOn: Bool {
        CFPreferencesAppSynchronize(domain)
        return keys.contains { CFPreferencesCopyAppValue($0 as CFString, domain) as? Bool ?? true }
    }

    /// Same as switching off "Drag windows to screen edges to tile" and "Drag windows to
    /// menu bar to fill screen" in System Settings > Desktop & Dock.
    static func turnOffEdgeDrag() {
        for key in keys { CFPreferencesSetAppValue(key as CFString, kCFBooleanFalse, domain) }
        CFPreferencesAppSynchronize(domain)
    }
}
