---
title: Suggested groups join Stage Manager by Shift-clicking its strip
author: Mitchell
date: 2026-12-15
branch: suggested-groups
cost: { minutes: 7, tokens: 146472 }
id: l-8014100e
scope: repo
status: active
src: agent
touches:
  - src/Screens.swift
---

## Decided
"Organize tabs by similarity" means open app windows, not browser tabs (Mitchell chose this). Groups come from shared title words across different apps, then kind of app, then same app.
With Stage Manager on, windows are brought together with a real Shift-click on the strip thumbnail, then the pointer is put back.
## Tried and ruled out
- Raising or activating windows: swaps the stage, never shows two apps together.
- The strip's AXAddToStage action: returns success and does nothing (macOS 27).
- Sending the click only to the WindowManager process: ignored.
## Watch out
- A window moved from another display lands in the strip, so move it first and add it second.
- The user's own name appears in terminal and browser titles and makes false topics, so it is ignored.
In the code: src/Similar.swift, src/WindowGroups.swift, StageManager.addToStage in src/Screens.swift. Strip items list window numbers in AXWindowsIDs.
