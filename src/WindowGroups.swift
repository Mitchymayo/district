import AppKit
import ApplicationServices

/// The window's number in the system window list. Not in Apple's public headers, but long used by
/// window managers (Rectangle included). Needed to find a window in the Stage Manager strip.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Finds groups of similar windows and lays a group out side by side.
enum WindowGroups {
    struct Group {
        let title: String
        let windows: [AXUIElement]
    }

    /// The last group laid out and where its windows were, so it can be put back.
    private static var lastMove: [(window: AXUIElement, frame: CGRect)] = []
    static var canPutBack: Bool { !lastMove.isEmpty }

    // MARK: - Finding groups

    static func suggested() -> [Group] {
        let open = openWindows()
        return Similar.suggestions(for: open.map(\.info)).map { suggestion in
            var apps: [String] = []
            for i in suggestion.members where !apps.contains(open[i].info.app) { apps.append(open[i].info.app) }
            let list = apps.joined(separator: ", ")
            return Group(title: list == suggestion.name ? list : "\(suggestion.name): \(list)",
                         windows: suggestion.members.map { open[$0].window })
        }
    }

    /// Ordinary windows of every app in the Dock, front to back. Minimized and full-screen ones are left out.
    private static func openWindows() -> [(window: AXUIElement, info: WindowInfo)] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let order = list.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        var found: [(window: AXUIElement, info: WindowInfo, rank: Int)] = []

        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isHidden {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            // This runs as the panel opens, so a hung app gets very little time.
            AXUIElementSetMessagingTimeout(element, 0.1)
            guard let windows = WindowMover.attribute(element, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            let category = app.bundleURL.flatMap { Bundle(url: $0) }?
                .object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String ?? ""
            for window in windows {
                guard WindowMover.attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
                      WindowMover.attribute(window, kAXMinimizedAttribute) as? Bool != true,
                      !WindowMover.isFullScreen(window) else { continue }
                let info = WindowInfo(app: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "",
                                      category: category)
                let rank = id(of: window).flatMap { order.firstIndex(of: $0) } ?? Int.max
                found.append((window, info, rank))
            }
        }
        return found.sorted { $0.rank < $1.rank }.map { ($0.window, $0.info) }
    }

    private static func id(of window: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(window, &id) == .success ? id : nil
    }

    // MARK: - Laying a group out

    /// Brings the group together on the display its front window is on, then gives each window a zone.
    static func arrange(_ group: Group) {
        let before = group.windows.compactMap { window in WindowMover.frame(of: window).map { (window: window, frame: $0) } }
        guard let first = before.first, let screen = WindowMover.screen(for: first.frame) else { return }
        lastMove = before
        bringForward(first.window)

        let place = { fit(before, on: screen, needs: before.map { _ in .zero }, passes: 3) }
        guard StageManager.isOn else { place(); return }
        // Give Stage Manager time to switch to the first window before adding the others.
        DispatchQueue.main.asyncAfter(deadline: .now() + stageDelay) {
            let others = before.dropFirst()
            // A window arriving from another display goes into this display's strip, not on stage,
            // so move those over first and add them from there.
            // They go straight to their final zone, so nothing visibly hops twice.
            let usable = Screens.usableFrame(of: screen)
            let away = zip(before, Layout.zones(for: before.count)).dropFirst()
                .filter { WindowMover.screen(for: $0.0.frame) != screen }
            for (item, zone) in away {
                guard let target = Layout.frame(for: zone, visible: usable, window: item.frame) else { continue }
                WindowMover.snap(item.window, to: target, before: item.frame)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (away.isEmpty ? 0 : stageDelay)) {
                addToStage(others.map(\.window), then: place)
            }
        }
    }

    /// Places the group, then checks the size each window really took. Apps can refuse to get as
    /// small as asked, and there is no way to know before trying, so the layout is worked out again
    /// with what was learned. Shrinking a neighbour can reveal its limit too, hence three passes.
    private static func fit(_ group: [(window: AXUIElement, frame: CGRect)], on screen: NSScreen,
                            needs: [CGSize], passes: Int) {
        // Read now, not earlier: the strip can come or go as windows join the stage.
        let targets = Layout.fitted(needs: needs, visible: Screens.usableFrame(of: screen))
        for (item, target) in zip(group, targets).reversed() {
            WindowMover.snap(item.window, to: target, before: WindowMover.frame(of: item.window) ?? item.frame)
            AXUIElementPerformAction(item.window, kAXRaiseAction as CFString)
        }
        if let first = group.first { bringForward(first.window) }
        guard passes > 1 else { return }

        // Some apps settle on their size a moment after being asked.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            var learned = needs
            for (i, item) in group.enumerated() {
                guard let size = WindowMover.frame(of: item.window)?.size else { continue }
                if size.width > targets[i].width + 2 { learned[i].width = size.width }
                if size.height > targets[i].height + 2 { learned[i].height = size.height }
            }
            if learned != needs { fit(group, on: screen, needs: learned, passes: passes - 1) }
        }
    }

    static func putBack() {
        for item in lastMove { WindowMover.snap(item.window, to: item.frame, before: item.frame) }
        lastMove = []
    }

    private static func bringForward(_ window: AXUIElement) {
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success else { return }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// Stage Manager's switching animation.
    private static let stageDelay = 0.7

    /// Stage Manager shows one set of windows at a time, and raising a window swaps the set. Adding
    /// one to the current set takes a Shift-click on its thumbnail in the strip.
    private static func addToStage(_ windows: [AXUIElement], then done: @escaping () -> Void) {
        guard let window = windows.first else { done(); return }
        let rest = Array(windows.dropFirst())
        guard let number = id(of: window), StageManager.addToStage(number) else {
            addToStage(rest, then: done) // already on stage, or not in a strip
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + stageDelay) { addToStage(rest, then: done) }
    }
}
