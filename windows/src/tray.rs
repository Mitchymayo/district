//! The tray icon and its menu.

use std::cell::RefCell;
use std::ptr::{null, null_mut};

use windows_sys::Win32::Foundation::{GetLastError, ERROR_ALREADY_EXISTS, HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::System::Threading::CreateMutexW;
use windows_sys::Win32::UI::HiDpi::{SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};
use windows_sys::Win32::UI::Shell::{Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NOTIFYICONDATAW};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

use crate::groups::{wide, Groups};

const TRAY: u32 = WM_APP + 1;
const PUT_BACK: usize = 100;
const LOGIN: usize = 101;
const QUIT: usize = 102;
const RUN: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";

thread_local! {
    static GROUPS: RefCell<Groups> = RefCell::default();
}

pub fn run() {
    unsafe {
        // One copy at a time. The mutex lives as long as the process.
        CreateMutexW(null(), 0, wide("com.mitchell.district").as_ptr());
        if GetLastError() == ERROR_ALREADY_EXISTS {
            return;
        }
        SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);

        let class = wide("District");
        let mut wc: WNDCLASSW = std::mem::zeroed();
        wc.lpfnWndProc = Some(on_message);
        wc.hInstance = GetModuleHandleW(null());
        wc.lpszClassName = class.as_ptr();
        RegisterClassW(&wc);
        let hwnd = CreateWindowExW(0, class.as_ptr(), class.as_ptr(), 0, 0, 0, 0, 0, null_mut(), null_mut(), wc.hInstance, null());
        Shell_NotifyIconW(NIM_ADD, &icon(hwnd));

        let mut msg: MSG = std::mem::zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            DispatchMessageW(&msg);
        }
        Shell_NotifyIconW(NIM_DELETE, &icon(hwnd));
    }
}

fn icon(hwnd: HWND) -> NOTIFYICONDATAW {
    let mut data: NOTIFYICONDATAW = unsafe { std::mem::zeroed() };
    data.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
    data.hWnd = hwnd;
    data.uID = 1;
    data.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    data.uCallbackMessage = TRAY;
    data.hIcon = drawn_icon();
    for (to, from) in data.szTip.iter_mut().zip(wide("District")) {
        *to = from;
    }
    data
}

/// Three panes, as a group looks. Mid grey with a light edge, so it shows on light and dark taskbars.
fn drawn_icon() -> HICON {
    const N: usize = 32;
    let panes = [(2, 2, 14, 28), (18, 2, 12, 13), (18, 17, 12, 13)];
    let mut pixels = vec![0u8; N * N * 4];
    for (x0, y0, w, h) in panes {
        for y in y0..y0 + h {
            for x in x0..x0 + w {
                let edge = x == x0 || y == y0 || x == x0 + w - 1 || y == y0 + h - 1;
                let shade = if edge { 235 } else { 120 };
                pixels[(y * N + x) * 4..][..4].copy_from_slice(&[shade, shade, shade, 255]);
            }
        }
    }
    let mask = [0u8; N * N / 8];
    unsafe { CreateIcon(null_mut(), N as i32, N as i32, 1, 32, mask.as_ptr(), pixels.as_ptr()) }
}

unsafe extern "system" fn on_message(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        TRAY if matches!(lparam as u32, WM_LBUTTONUP | WM_RBUTTONUP) => unsafe { menu(hwnd) },
        WM_DESTROY => unsafe { PostQuitMessage(0) },
        _ => {
            // Explorer restarted: the tray is empty and the icon has to be added again.
            thread_local!(static RESTARTED: u32 = unsafe { RegisterWindowMessageW(wide("TaskbarCreated").as_ptr()) });
            if msg == RESTARTED.with(|m| *m) {
                unsafe { Shell_NotifyIconW(NIM_ADD, &icon(hwnd)) };
            }
            return unsafe { DefWindowProcW(hwnd, msg, wparam, lparam) };
        }
    }
    0
}

unsafe fn menu(hwnd: HWND) {
    // Collected before the menu shows, so the menu itself cannot change the order.
    let found = GROUPS.with_borrow_mut(|g| g.suggested());
    let choice = unsafe {
        let menu = CreatePopupMenu();
        let add = |flags: u32, id: usize, text: &str| AppendMenuW(menu, flags, id, wide(&text.replace('&', "&&")).as_ptr());
        add(MF_STRING | MF_GRAYED, 0, if found.is_empty() { "No similar windows open right now" } else { "Suggested" });
        for (i, group) in found.iter().enumerate() {
            add(MF_STRING, i + 1, &group.title);
        }
        add(MF_SEPARATOR, 0, "");
        add(if GROUPS.with_borrow(|g| g.can_put_back()) { MF_STRING } else { MF_STRING | MF_GRAYED }, PUT_BACK, "Put Last Group Back");
        add(if starts_with_windows() { MF_STRING | MF_CHECKED } else { MF_STRING }, LOGIN, "Start with Windows");
        add(MF_SEPARATOR, 0, "");
        add(MF_STRING, QUIT, "Quit District");
        let mut at = POINT { x: 0, y: 0 };
        GetCursorPos(&mut at);
        // Without this the menu stays open when the user clicks somewhere else.
        SetForegroundWindow(hwnd);
        let choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, at.x, at.y, 0, hwnd, null());
        DestroyMenu(menu);
        choice as usize
    };
    match choice {
        0 => {}
        PUT_BACK => GROUPS.with_borrow_mut(|g| g.put_back()),
        LOGIN => set_starts_with_windows(!starts_with_windows()),
        QUIT => unsafe { _ = DestroyWindow(hwnd) },
        i => {
            if let Some(group) = found.get(i - 1) {
                GROUPS.with_borrow_mut(|g| g.arrange(group));
            }
        }
    }
}

fn starts_with_windows() -> bool {
    winreg::HKCU.open_subkey(RUN).and_then(|k| k.get_value::<String, _>("District")).is_ok()
}

fn set_starts_with_windows(on: bool) {
    let Ok((key, _)) = winreg::HKCU.create_subkey(RUN) else { return };
    if !on {
        let _ = key.delete_value("District");
    } else if let Ok(exe) = std::env::current_exe() {
        let _ = key.set_value("District", &format!("\"{}\"", exe.display()));
    }
}
