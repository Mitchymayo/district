# District

A small macOS menu bar app that snaps windows into place: halves, quarters, thirds, full screen. Use a keyboard shortcut, or drag a window to a screen edge.

Written in Swift with AppKit. It builds with one shell script and does not need Xcode.

## What it does

- **Shortcuts:** hold Control and Option, then press a key.

  | Key | Action |
  |---|---|
  | Arrow keys | Left, right, top or bottom half |
  | U / I / J / K | Top left, top right, bottom left, bottom right |
  | D / F / G | First, center or last third |
  | E / T | First or last two thirds |
  | Return | Maximize |
  | C | Center |
  | Delete | Restore the size and place the window had before |
  | Command + Left / Right arrow | Previous or next display |

- **Drag to an edge:** drag a window to the left or right edge for a half, a corner for a quarter, the top edge to maximize, or the bottom edge for a third. A preview shows where it will land.
- **Drag away to undo:** drag a snapped window out of its zone and it goes back to the size it had before. You can switch this off in the menu.
- **Stage Manager:** if Stage Manager is on and showing recent apps, snapped windows leave that strip uncovered.
- **Suggested groups:** the menu bar panel lists open windows that look like they belong together: the same kind of app (chat, code, web), or several windows of one app. Click a group to lay up to four windows side by side. "Put Last Group Back" returns them to where they were.
- **Menu bar:** every action is also in the menu, with switches for drag snapping, restoring the old size and launch at login.

The shortcuts are the same as [Rectangle](https://github.com/rxhanson/Rectangle)'s defaults. They cannot be changed yet.

## Requirements

- macOS 14 or later.
- Xcode Command Line Tools: `xcode-select --install`.

## Build and run

```sh
./setup-signing.sh   # once
./build.sh
open build/District.app
```

On first launch, macOS asks you to allow District under System Settings > Privacy & Security > Accessibility. It cannot move windows without that.

`setup-signing.sh` makes a self-signed certificate in a keychain of its own (`~/Library/Keychains/district-signing.keychain-db`) and adds that keychain to your search list. Signing every build with the same certificate means macOS keeps the Accessibility permission when you rebuild. If you skip it, `build.sh` still works, but you have to grant the permission again after each build. To remove the keychain: `security delete-keychain ~/Library/Keychains/district-signing.keychain-db`.

The app is not notarized, so build it yourself rather than downloading a copy.

## macOS edge tiling

macOS has its own drag-to-edge tiling, and it clashes with District's. On first launch District offers to switch the macOS version off. You can switch it back on under System Settings > Desktop & Dock > Windows.

## Permissions and privacy

District uses the Accessibility permission to read and set window positions, to list open windows for the suggested groups, and to watch for mouse drags. It makes no network connections and stores nothing except its own settings.

## Windows

Windows already snaps single windows, so `windows/` holds only the suggested groups, for Windows 10 and 11. Click the tray icon, pick a group, and up to four windows are laid out side by side. "Put Last Group Back" returns them to where they were.

```sh
cd windows && cargo build --release
```

GitHub Actions builds it on every change and uses it with a real mouse on a Windows desktop (`windows/verify/drive.py`), at 100% and 150% scaling. First run: [windows/FIRST-RUN.md](windows/FIRST-RUN.md).

## Status

A personal project, shared as is. Tested on one MacBook Pro running macOS 27. Moving windows between displays is written but has not been tested on a second display.

Known limits:

- Some apps refuse sizes below their minimum, so such a window can be larger than its zone. Terminals snap to whole character cells, so they can end a few points short of it. A suggested group makes the neighbors fit either way; if the screen is too small for all of them, they overlap in the middle.
- With Stage Manager on, District brings a suggested group together by Shift-clicking the strip of recent apps for you, with the pointer hidden for that instant. It then hides and shows the joining apps for a moment, which skips most of Stage Manager's half-second slide; apps with a full-screen window or a window on another display keep the slide. If the strip is hidden or a window is not in it, that window may stay in its own set.
- Full-screen windows cannot be moved.
- The old size comes back only for windows District snapped since it was opened.

## How it is laid out

- `src/Layout.swift`: the geometry, with no system calls. `verify/main.swift` checks it on every build.
- `src/WindowMover.swift`: reads and moves windows through the Accessibility API.
- `src/Similar.swift`: decides which windows are alike, from the kind of app. Also checked on every build.
- `src/WindowGroups.swift`: lists open windows and lays a group out.
- `src/DragSnap.swift`: drag detection, the preview, and giving a window its old size back.
- `src/Screens.swift`: display geometry, Stage Manager and the macOS tiling settings.
- `src/HotKeys.swift`: global shortcuts.
- `src/main.swift`: the menu bar item and the shortcut table.

## Credits

District is written from scratch. Its way of moving windows and its default shortcuts follow [Rectangle](https://github.com/rxhanson/Rectangle) by Ryan Hanson (MIT). The notice is in `LICENSE-THIRD-PARTY.md`.

## License

MIT. See `LICENSE`.
