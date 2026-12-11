import AppKit

/// The translucent preview that shows where a dragged window will land.
final class Footprint {
    private let window: NSWindow

    init() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces]

        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.borderWidth = 2
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
        view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor
        window.contentView = view
    }

    func show(_ frame: CGRect) {
        window.setFrame(frame.insetBy(dx: 5, dy: 5), display: true)
        window.orderFrontRegardless()
    }

    func hide() {
        window.orderOut(nil)
    }
}

/// Watches the mouse and snaps a window when it is dragged to a screen edge.
/// The monitors only observe events; they cannot block or change them.
final class DragSnapper {
    static let shared = DragSnapper()

    private enum State {
        case idle
        case pressed(at: CGPoint)   // mouse is down, nothing decided yet
        case watching               // a window is under the cursor; is it being moved?
        case moving                 // yes: show previews at the edges
        case ignored                // a resize, a click in content, or no window
    }

    private var monitors: [Any] = []
    private var state = State.idle
    private var window: AXUIElement?
    private var startFrame = CGRect.zero
    private var lastCheck: TimeInterval = 0
    private var target: CGRect?
    private var usableCache: [NSScreen: CGRect] = [:]
    private let footprint = Footprint()

    private static let defaultsKey = "dragSnapEnabled"

    var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.defaultsKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.defaultsKey)
            newValue ? start() : stop()
        }
    }

    func start() {
        guard monitors.isEmpty, isEnabled else { return }
        let add = { (mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) in
            if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) {
                self.monitors.append(monitor)
            }
        }
        add(.leftMouseDown) { [weak self] _ in self?.mouseDown() }
        add(.leftMouseDragged) { [weak self] event in self?.mouseDragged(event) }
        add(.leftMouseUp) { [weak self] _ in self?.mouseUp() }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        reset()
    }

    private func reset() {
        footprint.hide()
        state = .idle
        window = nil
        target = nil
        usableCache.removeAll()
    }

    private func mouseDown() {
        reset()
        state = .pressed(at: NSEvent.mouseLocation)
    }

    private func mouseDragged(_ event: NSEvent) {
        let cursor = NSEvent.mouseLocation
        switch state {
        case .idle, .ignored:
            return

        case .pressed(let origin):
            guard hypot(cursor.x - origin.x, cursor.y - origin.y) > 4 else { return }
            guard WindowMover.isTrusted, let hit = WindowMover.window(at: origin),
                  let frame = WindowMover.frame(of: hit) else {
                state = .ignored
                return
            }
            window = hit
            startFrame = frame
            lastCheck = event.timestamp
            state = .watching

        case .watching:
            // Reading a frame asks the other app, so do it at most 20 times a second.
            guard event.timestamp - lastCheck > 0.05, let window else { return }
            lastCheck = event.timestamp
            guard let frame = WindowMover.frame(of: window) else {
                state = .ignored
                return
            }
            if abs(frame.width - startFrame.width) > 2 || abs(frame.height - startFrame.height) > 2 {
                state = .ignored // the user is resizing, not moving
            } else if abs(frame.minX - startFrame.minX) > 2 || abs(frame.minY - startFrame.minY) > 2 {
                state = .moving
                updatePreview(cursor)
            }

        case .moving:
            updatePreview(cursor)
        }
    }

    private func updatePreview(_ cursor: CGPoint) {
        guard let screen = Screens.screen(containing: cursor),
              let action = Layout.edgeAction(cursor: cursor, screen: screen.frame) else {
            target = nil
            footprint.hide()
            return
        }
        let usable = usableCache[screen] ?? Screens.usableFrame(of: screen)
        usableCache[screen] = usable
        let frame = Layout.frame(for: action, visible: usable, window: startFrame)
        if frame != target {
            target = frame
            if let frame { footprint.show(frame) } else { footprint.hide() }
        }
    }

    private func mouseUp() {
        defer { reset() }
        guard case .moving = state, let window, let target else { return }
        let before = startFrame
        // Give the app a moment to finish its own handling of the drop.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            WindowMover.snap(window, to: target, before: before)
        }
    }
}
