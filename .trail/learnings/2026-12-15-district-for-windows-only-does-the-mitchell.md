---
title: District for Windows only does the suggested groups
author: Mitchell
date: 2026-12-15
branch: windows
cost: { minutes: 56, tokens: 395277 }
id: l-d75d8fc7
scope: repo
status: active
src: agent
touches:
  - ".github/workflows/windows.yml"
  - README.md
  - windows/FIRST-RUN.md
  - windows/verify/scale.py
  - windows/src/groups.rs
  - windows/verify/drive.py
  - windows/.gitignore
  - windows/Cargo.lock
  - windows/Cargo.toml
  - windows/src/layout.rs
---

## Decided
Windows already snaps single windows, so the Windows version is a tray menu with the suggested groups and Put Last Group Back. The grouping and layout rules are the Mac ones, with the same test cases.

## Watch out
Raising windows one by one leaves them behind the window that had the focus. The first one is brought forward, and each other one is placed right behind the one before it. The positions were all correct when this was wrong, so check what is on top, not only the frames.

In the code: windows/src/groups.rs (arrange), windows/verify/drive.py (on_top).
