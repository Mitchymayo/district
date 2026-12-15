---
title: "Suggested groups match similar apps only, and join Stage Manager with a hidden Shift-click"
author: Mitchell
date: 2026-12-15
branch: suggested-groups
cost: { minutes: 3, tokens: 19167 }
id: l-cb592253
scope: repo
status: active
replaces: l-8014100e
src: agent
touches:
  - src/Screens.swift
---

## Decided
Groups are by kind of app, then several windows of one app. Mitchell asked for similar apps only, not shared title words. "Tabs" means app windows, not browser tabs.
With Stage Manager on, windows are brought together with a real Shift-click on the strip thumbnail. The pointer is hidden for it (about 35 ms) and put back, because Mitchell noticed the jump.
## Tried and ruled out
- Title topics: "Claude" in terminal and browser titles joined unrelated windows.
- Pointer-free ways to join a stage on macOS 27, all without effect: raising or activating, the strip's own add-to-stage action (reports success), a press with Shift held, a click sent only to the strip's process, hide and unhide, minimize and restore.
- Switching Stage Manager off and on around the layout: it splits the windows again.
## Watch out
- A window from another display lands in the strip. Move it straight to its final zone, then add it; a stop in the centre looked like a repeated action.
- Hiding the pointer from a background app needs a private setting. If it goes away the pointer only becomes visible again.
In the code: src/Similar.swift, src/WindowGroups.swift, StageManager.addToStage and HiddenPointer in src/Screens.swift.
