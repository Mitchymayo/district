import AppKit
import Carbon.HIToolbox
import ServiceManagement

/// One row of the shortcut table: the action, its menu title and its key.
struct Binding {
    let action: Action
    let title: String
    let keyCode: Int
    let menuKey: String
    var withCommand = false
}

/// Defaults match Rectangle's, so the same muscle memory works: Control + Option + key.
let bindings: [[Binding]] = [
    [
        Binding(action: .leftHalf, title: "Left Half", keyCode: kVK_LeftArrow, menuKey: "\u{F702}"),
        Binding(action: .rightHalf, title: "Right Half", keyCode: kVK_RightArrow, menuKey: "\u{F703}"),
        Binding(action: .topHalf, title: "Top Half", keyCode: kVK_UpArrow, menuKey: "\u{F700}"),
        Binding(action: .bottomHalf, title: "Bottom Half", keyCode: kVK_DownArrow, menuKey: "\u{F701}"),
    ],
    [
        Binding(action: .topLeft, title: "Top Left", keyCode: kVK_ANSI_U, menuKey: "u"),
        Binding(action: .topRight, title: "Top Right", keyCode: kVK_ANSI_I, menuKey: "i"),
        Binding(action: .bottomLeft, title: "Bottom Left", keyCode: kVK_ANSI_J, menuKey: "j"),
        Binding(action: .bottomRight, title: "Bottom Right", keyCode: kVK_ANSI_K, menuKey: "k"),
    ],
    [
        Binding(action: .firstThird, title: "First Third", keyCode: kVK_ANSI_D, menuKey: "d"),
        Binding(action: .centerThird, title: "Center Third", keyCode: kVK_ANSI_F, menuKey: "f"),
        Binding(action: .lastThird, title: "Last Third", keyCode: kVK_ANSI_G, menuKey: "g"),
        Binding(action: .firstTwoThirds, title: "First Two Thirds", keyCode: kVK_ANSI_E, menuKey: "e"),
        Binding(action: .lastTwoThirds, title: "Last Two Thirds", keyCode: kVK_ANSI_T, menuKey: "t"),
    ],
    [
        Binding(action: .maximize, title: "Maximize", keyCode: kVK_Return, menuKey: "\r"),
        Binding(action: .center, title: "Center", keyCode: kVK_ANSI_C, menuKey: "c"),
        Binding(action: .restore, title: "Restore", keyCode: kVK_Delete, menuKey: "\u{8}"),
    ],
    [
        Binding(action: .nextDisplay, title: "Next Display", keyCode: kVK_RightArrow, menuKey: "\u{F703}",
                withCommand: true),
        Binding(action: .prevDisplay, title: "Previous Display", keyCode: kVK_LeftArrow, menuKey: "\u{F702}",
                withCommand: true),
    ],
]

extension Binding {
    /// The shortcut as it is written on a Mac: ⌃⌥← and so on.
    var shortcut: String {
        let keys = ["\u{F702}": "←", "\u{F703}": "→", "\u{F700}": "↑", "\u{F701}": "↓", "\r": "↩", "\u{8}": "⌫"]
        return "⌃⌥" + (withCommand ? "⌘" : "") + (keys[menuKey] ?? menuKey.uppercased())
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let panel = GlassPanel(width: 286)
    private var failedShortcuts: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerHotKeys()
        buildMenu()
        WindowMover.requestTrust()
        DragSnapper.shared.start()
        // The first look at the open windows is slow (about 80 ms); do it now, not when the panel opens.
        if WindowMover.isTrusted { DispatchQueue.main.async { _ = WindowGroups.suggested() } }
        if DragSnapper.shared.isEnabled, !UserDefaults.standard.bool(forKey: "askedAboutNativeTiling") {
            offerToTurnOffNativeTiling()
        }
    }

    /// macOS has its own drag-to-edge tiling. With both on, two previews show and the
    /// window gets placed twice, so let the user pick one.
    private func offerToTurnOffNativeTiling() {
        guard NativeTiling.edgeDragIsOn else { return }
        UserDefaults.standard.set(true, forKey: "askedAboutNativeTiling")
        let alert = NSAlert()
        alert.messageText = "Turn off macOS edge tiling?"
        alert.informativeText = "macOS also tiles windows you drag to a screen edge, and it clashes with "
            + "District's drag snapping. District can switch the macOS version off. You can switch it back on "
            + "in System Settings > Desktop & Dock > Windows."
        alert.addButton(withTitle: "Turn Off macOS Tiling")
        alert.addButton(withTitle: "Keep Both")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NativeTiling.turnOffEdgeDrag() }
    }

    @objc private func toggleDragSnap() {
        DragSnapper.shared.isEnabled.toggle()
        if DragSnapper.shared.isEnabled { offerToTurnOffNativeTiling() }
    }

    private func registerHotKeys() {
        for binding in bindings.joined() {
            var modifiers = UInt32(controlKey | optionKey)
            if binding.withCommand { modifiers |= UInt32(cmdKey) }
            let ok = HotKeys.register(keyCode: UInt32(binding.keyCode), modifiers: modifiers) {
                WindowMover.perform(binding.action)
            }
            if !ok { failedShortcuts.append(binding.title) }
        }
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "rectangle.split.2x2", accessibilityDescription: "District")
            image?.isTemplate = true
            button.image = image
            if image == nil { button.title = "D" }
        }

        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        panel.toggle(under: button) { [weak self] in self?.rows() ?? [] }
    }

    /// Everything the panel shows, read fresh each time it opens.
    private func rows() -> [GlassRow] {
        var rows: [GlassRow] = []
        if WindowMover.isTrusted {
            rows.append(.action(title: "Accessibility: On", enabled: false, run: {}))
        } else {
            rows.append(.action(title: "Turn On Accessibility…", run: { [weak self] in self?.openAccessibility() }))
        }
        rows.append(.separator)
        if WindowMover.isTrusted { rows += suggestedRows() }
        for group in bindings {
            for binding in group {
                rows.append(.action(title: binding.title, detail: binding.shortcut, run: {
                    // The panel never takes focus from the app in front; wait for it to close, then act.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { WindowMover.perform(binding.action) }
                }))
            }
            rows.append(.separator)
        }
        if !failedShortcuts.isEmpty {
            rows.append(.note("Shortcut already taken: " + failedShortcuts.joined(separator: ", ")))
            rows.append(.separator)
        }
        rows.append(.action(title: "Snap by Dragging to Edges", checked: DragSnapper.shared.isEnabled,
                            run: { [weak self] in self?.toggleDragSnap() }))
        rows.append(.action(title: "Restore Size When Dragged Away", checked: DragSnapper.shared.restoresSize,
                            run: { DragSnapper.shared.restoresSize.toggle() }))
        rows.append(.action(title: "Launch at Login", checked: SMAppService.mainApp.status == .enabled,
                            run: { [weak self] in self?.toggleLogin() }))
        rows.append(.action(title: "Quit District", run: { NSApp.terminate(nil) }))
        return rows
    }

    /// Groups of similar windows. A click lays the group out side by side.
    private func suggestedRows() -> [GlassRow] {
        var rows: [GlassRow] = [.header("Suggested")]
        let groups = WindowGroups.suggested()
        for group in groups {
            rows.append(.action(title: group.title, detail: "\(group.windows.count)", run: {
                // Unlike a snap, this does not depend on which app is in front, so it starts at once.
                DispatchQueue.main.async { WindowGroups.arrange(group) }
            }))
        }
        if groups.isEmpty { rows.append(.note("No similar windows open right now.")) }
        if WindowGroups.canPutBack {
            rows.append(.action(title: "Put Last Group Back", run: { WindowGroups.putBack() }))
        }
        rows.append(.separator)
        return rows
    }

    @objc private func openAccessibility() {
        WindowMover.requestTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("District: launch at login failed: \(error.localizedDescription)")
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
