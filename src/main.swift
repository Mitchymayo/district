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

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let permissionItem = NSMenuItem(title: "", action: #selector(openAccessibility), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let dragItem = NSMenuItem(title: "Snap by Dragging to Edges", action: #selector(toggleDragSnap),
                                      keyEquivalent: "")
    private var failedShortcuts: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        registerHotKeys()
        buildMenu()
        WindowMover.requestTrust()
        DragSnapper.shared.start()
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

        let menu = NSMenu()
        menu.delegate = self
        permissionItem.target = self
        menu.addItem(permissionItem)
        menu.addItem(.separator())

        for group in bindings {
            for binding in group {
                let item = NSMenuItem(title: binding.title, action: #selector(runAction(_:)),
                                      keyEquivalent: binding.menuKey)
                item.keyEquivalentModifierMask = binding.withCommand ? [.control, .option, .command]
                                                                     : [.control, .option]
                item.representedObject = binding.action.rawValue
                item.target = self
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        if !failedShortcuts.isEmpty {
            let warning = NSMenuItem(title: "Shortcut already taken: " + failedShortcuts.joined(separator: ", "),
                                     action: nil, keyEquivalent: "")
            warning.isEnabled = false
            menu.addItem(warning)
            menu.addItem(.separator())
        }

        dragItem.target = self
        menu.addItem(dragItem)
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Quit District", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        if WindowMover.isTrusted {
            permissionItem.title = "Accessibility: On"
            permissionItem.isEnabled = false
        } else {
            permissionItem.title = "Turn On Accessibility…"
            permissionItem.isEnabled = true
        }
        dragItem.state = DragSnapper.shared.isEnabled ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func runAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = Action(rawValue: raw) else { return }
        // The menu closing hands focus back to the previous app; act after that happens.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { WindowMover.perform(action) }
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
