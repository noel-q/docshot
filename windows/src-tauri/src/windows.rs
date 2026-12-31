//! DocShot's own windows: the capture screen, the cards and the pins.

use crate::screen::Rect;
use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder};
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::UI::WindowsAndMessaging::*;

/// Every window has to pass the same switches, as they share one browser. The first three are Tauri's own defaults.
/// The last keeps the capture screen drawing while it waits off screen, so it appears at once.
const BROWSER: &str =
    "--disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection,CalculateNativeWinOcclusion";
/// Where the capture screen waits. Hidden windows stop drawing; one that is only out of sight does not.
const AWAY: i32 = -30000;

pub fn handle(window: &WebviewWindow) -> HWND {
    HWND(window.hwnd().map(|h| h.0).unwrap_or(std::ptr::null_mut()))
}

pub fn build(app: &AppHandle, label: &str, page: &str, transparent: bool, extra: WINDOW_EX_STYLE) -> tauri::Result<WebviewWindow> {
    let window = WebviewWindowBuilder::new(app, label, WebviewUrl::App(page.into()))
        .title("DocShot")
        .decorations(false)
        .shadow(false)
        .transparent(transparent)
        .visible(false)
        .focused(false)
        .skip_taskbar(true)
        .additional_browser_args(BROWSER)
        .build()?;
    let hwnd = handle(&window);
    unsafe {
        // A bare popup has no minimum size, so small pins fit. A tool window stays out of Alt+Tab.
        SetWindowLongPtrW(hwnd, GWL_STYLE, (WS_POPUP | WS_CLIPCHILDREN).0 as isize);
        let style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32 & !WS_EX_APPWINDOW.0 | (WS_EX_TOOLWINDOW | extra).0;
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, style as isize);
    }
    Ok(window)
}

/// The settings, in an ordinary window. One that is already open comes to the front.
pub fn settings(app: &AppHandle) -> tauri::Result<()> {
    if let Some(open) = app.get_webview_window("settings") {
        open.unminimize()?;
        return open.set_focus();
    }
    let window = WebviewWindowBuilder::new(app, "settings", WebviewUrl::App("settings.html".into()))
        .title("DocShot settings")
        .inner_size(560.0, 720.0)
        .min_inner_size(460.0, 320.0)
        .center()
        .additional_browser_args(BROWSER)
        .build()?;
    window.set_focus()
}

/// Shows a window on top, without taking the keyboard.
pub fn place(hwnd: HWND, r: Rect) {
    let _ = unsafe { SetWindowPos(hwnd, Some(HWND_TOPMOST), r.x, r.y, r.width, r.height, SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_FRAMECHANGED) };
}

pub fn park(hwnd: HWND, desktop: Rect) {
    place(hwnd, Rect { x: AWAY, y: AWAY, ..desktop });
}

pub fn hide(hwnd: HWND) {
    let _ = unsafe { ShowWindow(hwnd, SW_HIDE) };
}

pub fn bounds(hwnd: HWND) -> Rect {
    let mut r = RECT::default();
    let _ = unsafe { GetWindowRect(hwnd, &mut r) };
    Rect { x: r.left, y: r.top, width: r.right - r.left, height: r.bottom - r.top }
}

pub fn foreground() -> isize {
    unsafe { GetForegroundWindow().0 as isize }
}

pub fn activate(hwnd: isize) {
    if hwnd != 0 {
        let _ = unsafe { SetForegroundWindow(HWND(hwnd as *mut _)) };
    }
}

pub fn named(app: &AppHandle, label: &str) -> Result<WebviewWindow, String> {
    app.get_webview_window(label).ok_or_else(|| format!("The {label} window is missing"))
}
