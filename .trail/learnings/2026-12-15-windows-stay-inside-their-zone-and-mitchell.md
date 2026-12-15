---
title: "Windows stay inside their zone, and a group's neighbours start exactly where the last one ends"
author: Mitchell
date: 2026-12-15
branch: snug-edges
cost: { minutes: 21, tokens: 42085 }
id: l-f3316ab8
scope: repo
status: active
src: agent
touches:
  - src/WindowMover.swift
  - src/Layout.swift
  - src/WindowGroups.swift
---

## Decided
Terminals only take whole characters and round up, so one came out 664 points wide in a 661 point half and covered its neighbour. A window that spills over by a little is now asked for slightly less until it fits. In a group, the neighbour then starts where it ends, and spare points go to the screen edge.
## Tried and ruled out
- Ignoring overlaps of 1 or 2 points: Mitchell noticed them.
## Watch out
- A window that will not shrink after three tries has reached its minimum size. It gets its zone back and the group layout makes room.
- The late check after a group lands must compare with the frames really given, not the even split, or it lays the group out again for nothing.
- The soft shadow on the inactive window is drawn by macOS for the active one. District cannot turn it off for other apps.
In the code: keepInside in src/WindowMover.swift, snug in src/Layout.swift, place and settle in src/WindowGroups.swift.
