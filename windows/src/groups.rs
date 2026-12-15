//! Finds the open windows and lays a group out.

use std::collections::HashMap;
use std::ptr::null_mut;

use district::layout::{fitted, snug, Rect, Size};
use district::similar::{self, Window};
use windows_sys::core::BOOL;
use windows_sys::Win32::Foundation::{CloseHandle, HWND, LPARAM, RECT};
use windows_sys::Win32::Graphics::Dwm::{DwmGetWindowAttribute, DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS};
use windows_sys::Win32::Graphics::Gdi::{GetMonitorInfoW, MonitorFromWindow, MONITORINFO, MONITOR_DEFAULTTONEAREST};
use windows_sys::Win32::Storage::FileSystem::{GetFileVersionInfoSizeW, GetFileVersionInfoW, VerQueryValueW};
use windows_sys::Win32::System::Threading::{OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

pub fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain([0]).collect()
}

pub struct Group {
    pub title: String,
    pub windows: Vec<HWND>,
}

#[derive(Default)]
pub struct Groups {
    /// The last group laid out and where its windows were, so it can be put back.
    last: Vec<(HWND, WINDOWPLACEMENT)>,
    /// Sizes apps refused to go below, so the next layout is right the first time.
    needs: HashMap<String, Size>,
    names: HashMap<String, String>,
}

impl Groups {
    pub fn can_put_back(&self) -> bool {
        self.last.iter().any(|(hwnd, _)| unsafe { IsWindow(*hwnd) != 0 })
    }

    pub fn suggested(&mut self) -> Vec<Group> {
        let (mut handles, mut windows) = (Vec::new(), Vec::new());
        for hwnd in open_windows() {
            let Some(path) = program(hwnd) else { continue };
            let exe = path.rsplit('\\').next().unwrap_or(&path).to_string();
            let app = self.names.entry(path.clone()).or_insert_with(|| app_name(&path).unwrap_or_else(|| exe.trim_end_matches(".exe").to_string()));
            windows.push(Window { app: app.clone(), exe });
            handles.push(hwnd);
        }
        let found = similar::suggestions(&windows);
        found.iter().map(|s| Group { title: similar::title(s, &windows), windows: s.members.iter().map(|&i| handles[i]).collect() }).collect()
    }

    /// Brings the group together on the screen its front window is on.
    pub fn arrange(&mut self, group: &Group) {
        let windows: Vec<HWND> = group.windows.iter().copied().filter(|&w| unsafe { IsWindow(w) != 0 && IsHungAppWindow(w) == 0 }).collect();
        if windows.len() < 2 {
            return;
        }
        let Some(area) = work_area(windows[0]) else { return };
        self.last = windows.iter().map(|&w| (w, placement(w))).collect();
        let apps: Vec<String> = windows.iter().map(|&w| program(w).unwrap_or_default()).collect();
        for &w in &windows {
            // A maximized window has to be an ordinary one before it can be placed.
            if unsafe { IsZoomed(w) } != 0 {
                unsafe { ShowWindow(w, SW_RESTORE) };
            }
        }

        // Apps can refuse to get as small as asked, and there is no way to know before trying.
        // Shrinking a neighbour can reveal its limit too, hence up to three rounds.
        let mut needs: Vec<Size> = apps.iter().map(|a| self.needs.get(a).copied().unwrap_or_default()).collect();
        let mut targets = Vec::new();
        for _ in 0..3 {
            targets = fitted(&needs, area);
            windows.iter().zip(&targets).for_each(|(&w, &t)| place(w, t));
            let before = needs.clone();
            for (i, &w) in windows.iter().enumerate() {
                let Some(now) = frame(w) else { continue };
                if now.w > targets[i].w {
                    needs[i].0 = now.w;
                }
                if now.h > targets[i].h {
                    needs[i].1 = now.h;
                }
                if needs[i] != (0, 0) {
                    self.needs.insert(apps[i].clone(), needs[i]);
                }
            }
            if needs == before {
                break;
            }
        }
        let sizes: Vec<Size> = windows.iter().zip(&targets).map(|(&w, t)| frame(w).map_or((t.w, t.h), |f| (f.w, f.h))).collect();
        for (i, t) in snug(&targets, &sizes, area).into_iter().enumerate() {
            if t != targets[i] {
                place(windows[i], t);
            }
        }
        // The first window comes to the front, and each of the others goes right behind the one
        // before it. Raising them one by one leaves them behind the window that was in front.
        unsafe { SetForegroundWindow(windows[0]) };
        for pair in windows.windows(2) {
            unsafe { SetWindowPos(pair[1], pair[0], 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE) };
        }
    }

    pub fn put_back(&mut self) {
        for (hwnd, placement) in self.last.drain(..) {
            unsafe { SetWindowPlacement(hwnd, &placement) };
        }
    }
}

fn placement(hwnd: HWND) -> WINDOWPLACEMENT {
    let mut p: WINDOWPLACEMENT = unsafe { std::mem::zeroed() };
    p.length = size_of::<WINDOWPLACEMENT>() as u32;
    unsafe { GetWindowPlacement(hwnd, &mut p) };
    p
}

fn rect(r: RECT) -> Rect {
    Rect::new(r.left, r.top, r.right - r.left, r.bottom - r.top)
}

/// The frame as it is seen. Windows also gives ordinary windows an invisible border.
pub fn frame(hwnd: HWND) -> Option<Rect> {
    let mut r: RECT = unsafe { std::mem::zeroed() };
    let ok = unsafe { DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS as u32, (&mut r as *mut RECT).cast(), size_of::<RECT>() as u32) };
    (ok == 0).then(|| rect(r))
}

/// Moves a window so that what is seen of it fills `target`.
fn place(hwnd: HWND, target: Rect) {
    // Twice, because on a screen with another scaling the border changes after the first move.
    for _ in 0..2 {
        let mut outer: RECT = unsafe { std::mem::zeroed() };
        unsafe { GetWindowRect(hwnd, &mut outer) };
        let (outer, seen) = (rect(outer), frame(hwnd).unwrap_or(rect(outer)));
        if seen == target {
            return;
        }
        let (left, top) = (seen.x - outer.x, seen.y - outer.y);
        unsafe {
            SetWindowPos(
                hwnd,
                null_mut(),
                target.x - left,
                target.y - top,
                target.w + outer.w - seen.w,
                target.h + outer.h - seen.h,
                SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER,
            )
        };
    }
}

/// The part of the window's screen that the taskbar leaves free.
fn work_area(hwnd: HWND) -> Option<Rect> {
    let mut info: MONITORINFO = unsafe { std::mem::zeroed() };
    info.cbSize = size_of::<MONITORINFO>() as u32;
    let ok = unsafe { GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mut info) };
    (ok != 0).then(|| rect(info.rcWork))
}

/// Ordinary windows, front to back. Minimized, full-screen and hidden ones are left out.
fn open_windows() -> Vec<HWND> {
    unsafe extern "system" fn add(hwnd: HWND, list: LPARAM) -> BOOL {
        if unsafe { is_ordinary(hwnd) } {
            unsafe { &mut *(list as *mut Vec<HWND>) }.push(hwnd);
        }
        1
    }
    let mut list: Vec<HWND> = Vec::new();
    unsafe { EnumWindows(Some(add), &mut list as *mut Vec<HWND> as LPARAM) };
    list
}

unsafe fn is_ordinary(hwnd: HWND) -> bool {
    unsafe {
        if IsWindowVisible(hwnd) == 0 || IsIconic(hwnd) != 0 || GetWindowTextLengthW(hwnd) == 0 || !GetWindow(hwnd, GW_OWNER).is_null() {
            return false;
        }
        let style = GetWindowLongW(hwnd, GWL_STYLE) as u32;
        // Tool windows are palettes and overlays. A window that cannot be resized does not fit a layout.
        if GetWindowLongW(hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOOLWINDOW != 0 || style & WS_THICKFRAME == 0 {
            return false;
        }
        // Windows on another virtual desktop, and store apps that are asleep, are "cloaked".
        let mut cloaked = 0u32;
        DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED as u32, (&mut cloaked as *mut u32).cast(), 4);
        cloaked == 0
    }
}

/// The full path of the program a window belongs to.
fn program(hwnd: HWND) -> Option<String> {
    let mut pid = 0;
    unsafe { GetWindowThreadProcessId(hwnd, &mut pid) };
    let path = path_of(pid)?;
    if !path.ends_with("\\ApplicationFrameHost.exe") {
        return Some(path);
    }
    // Store apps share this host; the app itself owns a window inside it.
    struct Search {
        host: u32,
        app: u32,
    }
    unsafe extern "system" fn look(child: HWND, data: LPARAM) -> BOOL {
        let search = unsafe { &mut *(data as *mut Search) };
        let mut pid = 0;
        unsafe { GetWindowThreadProcessId(child, &mut pid) };
        if pid != search.host {
            search.app = pid;
        }
        (search.app == 0) as BOOL
    }
    let mut search = Search { host: pid, app: 0 };
    unsafe { EnumChildWindows(hwnd, Some(look), &mut search as *mut Search as LPARAM) };
    path_of(search.app)
}

fn path_of(pid: u32) -> Option<String> {
    unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if process.is_null() {
            return None;
        }
        let mut path = [0u16; 1024];
        let mut len = path.len() as u32;
        let ok = QueryFullProcessImageNameW(process, 0, path.as_mut_ptr(), &mut len);
        CloseHandle(process);
        (ok != 0).then(|| String::from_utf16_lossy(&path[..len as usize]))
    }
}

/// The name a program gives itself, such as "Google Chrome" for chrome.exe.
fn app_name(path: &str) -> Option<String> {
    unsafe {
        let path = wide(path);
        let size = GetFileVersionInfoSizeW(path.as_ptr(), null_mut());
        let mut data = vec![0u8; size as usize];
        if size == 0 || GetFileVersionInfoW(path.as_ptr(), 0, size, data.as_mut_ptr().cast()) == 0 {
            return None;
        }
        let (mut value, mut len) = (null_mut(), 0u32);
        if VerQueryValueW(data.as_ptr().cast(), wide("\\VarFileInfo\\Translation").as_ptr(), &mut value, &mut len) == 0 || len < 4 {
            return None;
        }
        let lang = std::slice::from_raw_parts(value as *const u16, 2);
        let key = format!("\\StringFileInfo\\{:04x}{:04x}\\FileDescription", lang[0], lang[1]);
        if VerQueryValueW(data.as_ptr().cast(), wide(&key).as_ptr(), &mut value, &mut len) == 0 || len < 2 {
            return None;
        }
        let text = String::from_utf16_lossy(std::slice::from_raw_parts(value as *const u16, len as usize));
        let text = text.trim_end_matches('\0').trim();
        (!text.is_empty()).then(|| text.to_string())
    }
}
