---
title: "End Stage Manager's slide by hiding the joining app for a moment after the click"
author: Mitchell
date: 2026-12-15
branch: smooth-groups
cost: { minutes: 115, tokens: 179945 }
id: l-f93414ee
scope: repo
status: active
src: agent
touches:
  - src/WindowGroups.swift
  - src/Screens.swift
---

## Decided
With Stage Manager on, nearly all of the wait for a suggested group was macOS's own half-second slide. After the Shift-click, once the window has left its thumbnail, District hides the joining app and shows it again as soon as it is gone. macOS drops the slide and the window is in place. In a VM: 2 windows 507 to 127 ms, 4 windows 592 to 148 ms (medians, 10 runs each). The group's first window is treated last, because hiding the app that holds the stage alone hands the stage to another app.
Clicks go out in one batch, and an app with two windows gets a second click at once instead of after 0.7 s.
## Tried and ruled out
- During the slide, moving, resizing, raising or activating the window: no effect. Minimize and restore: no effect.
- Hide and show with no gap: either nothing happens or the window stays hidden. Wait until it is really gone from the window list.
- A speed setting for Stage Manager: none found.
## Watch out
- This is not the old "hide and unhide" that failed: that was tried instead of the click, this comes after it.
- The Shift-click puts the joining app in front, so "skip the app in front" is the wrong guard. Skip the group's first window.
- Apps with a full-screen window or a window on another display keep the slide. That guard has not been tested on real hardware.
- Two windows of one app coming out of the strip together still take about 500 ms.
In the code: bringIn and blink in src/WindowGroups.swift, addToStage in src/Screens.swift.
