//! District for Windows: click the tray icon to see groups of windows that belong together,
//! and click a group to lay it out side by side. Windows already snaps single windows itself.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(windows)]
mod groups;
#[cfg(windows)]
mod tray;

fn main() {
    #[cfg(windows)]
    tray::run();
    #[cfg(not(windows))]
    eprintln!("This is the Windows version. The Mac version is built with ../build.sh.");
}
