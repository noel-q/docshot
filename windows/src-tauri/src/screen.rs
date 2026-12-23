//! What is on the desktop: its pixels, monitors and windows. All positions start at the desktop's top left corner.

use serde::Serialize;
use std::ffi::c_void;
use windows::Win32::Foundation::{HWND, LPARAM, POINT, RECT};
use windows::Win32::Graphics::Dwm::{DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS, DwmGetWindowAttribute};
use windows::Win32::Graphics::Gdi::*;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::BOOL;

#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

impl Rect {
    fn from(r: RECT, origin: Point) -> Self {
        Rect { x: r.left - origin.x, y: r.top - origin.y, width: r.right - r.left, height: r.bottom - r.top }
    }
}

#[derive(Clone, Copy, Debug, Default, Serialize)]
pub struct Point {
    pub x: i32,
    pub y: i32,
}

/// The rectangle round every monitor, in Windows' own coordinates, where the main monitor starts at 0, 0.
pub fn desktop() -> Rect {
    unsafe {
        Rect {
            x: GetSystemMetrics(SM_XVIRTUALSCREEN),
            y: GetSystemMetrics(SM_YVIRTUALSCREEN),
            width: GetSystemMetrics(SM_CXVIRTUALSCREEN),
            height: GetSystemMetrics(SM_CYVIRTUALSCREEN),
        }
    }
}

pub fn cursor() -> Point {
    let mut p = POINT::default();
    let _ = unsafe { GetCursorPos(&mut p) };
    Point { x: p.x, y: p.y }
}

/// The part of the monitor under the cursor that the taskbar leaves free, in Windows' own coordinates.
pub fn work_area() -> Rect {
    let p = cursor();
    let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
    let found = unsafe {
        GetMonitorInfoW(MonitorFromPoint(POINT { x: p.x, y: p.y }, MONITOR_DEFAULTTONEAREST), &mut info)
    };
    if found.as_bool() { Rect::from(info.rcWork, Point::default()) } else { desktop() }
}

/// The desktop's pixels as RGBA, top row first.
pub fn pixels(area: Rect) -> Result<Vec<u8>, String> {
    let (w, h) = (area.width, area.height);
    let mut rgba = vec![0u8; w as usize * h as usize * 4];
    unsafe {
        let screen = GetDC(None);
        let dc = CreateCompatibleDC(Some(screen));
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: w,
                biHeight: -h,
                biPlanes: 1,
                biBitCount: 32,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits: *mut c_void = std::ptr::null_mut();
        let copied = CreateDIBSection(Some(dc), &info, DIB_RGB_COLORS, &mut bits, None, 0).and_then(|bitmap| {
            let old = SelectObject(dc, bitmap.into());
            let result = BitBlt(dc, 0, 0, w, h, Some(screen), area.x, area.y, SRCCOPY);
            if result.is_ok() {
                let _ = GdiFlush();
                let bgra = std::slice::from_raw_parts(bits as *const u8, rgba.len());
                for (to, from) in rgba.chunks_exact_mut(4).zip(bgra.chunks_exact(4)) {
                    to.copy_from_slice(&[from[2], from[1], from[0], 255]);
                }
            }
            SelectObject(dc, old);
            let _ = DeleteObject(bitmap.into());
            result
        });
        let _ = DeleteDC(dc);
        ReleaseDC(None, screen);
        copied.map_err(|e| format!("Couldn't capture the screen: {e}"))?;
    }
    Ok(rgba)
}

pub fn monitors(origin: Point) -> Vec<Rect> {
    unsafe extern "system" fn add(_: HMONITOR, _: HDC, r: *mut RECT, list: LPARAM) -> BOOL {
        unsafe { (*(list.0 as *mut Vec<RECT>)).push(*r) };
        true.into()
    }
    let mut list: Vec<RECT> = Vec::new();
    let _ = unsafe { EnumDisplayMonitors(None, None, Some(add), LPARAM(&mut list as *mut _ as isize)) };
    list.into_iter().map(|r| Rect::from(r, origin)).collect()
}

/// The windows someone can see and might want to capture, front to back.
pub fn windows(origin: Point, skip: &[isize]) -> Vec<Rect> {
    unsafe extern "system" fn add(window: HWND, list: LPARAM) -> BOOL {
        unsafe { (*(list.0 as *mut Vec<HWND>)).push(window) };
        true.into()
    }
    let mut list: Vec<HWND> = Vec::new();
    let _ = unsafe { EnumWindows(Some(add), LPARAM(&mut list as *mut _ as isize)) };
    list.into_iter()
        .filter(|w| !skip.contains(&(w.0 as isize)))
        .filter_map(visible_bounds)
        .map(|r| Rect::from(r, origin))
        .filter(|r| r.width >= 20 && r.height >= 20)
        .collect()
}

fn visible_bounds(window: HWND) -> Option<RECT> {
    unsafe {
        if !IsWindowVisible(window).as_bool() || IsIconic(window).as_bool() {
            return None;
        }
        // Cloaked windows count as visible but aren't drawn: other virtual desktops, sleeping Store apps.
        let mut cloaked = 0u32;
        let _ = DwmGetWindowAttribute(window, DWMWA_CLOAKED, &mut cloaked as *mut _ as *mut c_void, 4);
        if cloaked != 0 {
            return None;
        }
        let mut name = [0u16; 64];
        let length = GetClassNameW(window, &mut name) as usize;
        let class = String::from_utf16_lossy(&name[..length]);
        let style = GetWindowLongPtrW(window, GWL_EXSTYLE) as u32;
        // Click-through layers, such as a graphics driver's overlay, would hide everything under them.
        if class == "Progman" || class == "WorkerW" || style & WS_EX_TRANSPARENT.0 != 0 {
            return None;
        }
        // Small helper windows are skipped, but the taskbar and open menus are worth capturing.
        let wanted = class == "Shell_TrayWnd" || class == "Shell_SecondaryTrayWnd" || class == "#32768";
        if style & WS_EX_TOOLWINDOW.0 != 0 && !wanted {
            return None;
        }
        // The frame as drawn. GetWindowRect includes an invisible border for resizing.
        let mut r = RECT::default();
        let size = size_of::<RECT>() as u32;
        if DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS, &mut r as *mut _ as *mut c_void, size).is_err() {
            GetWindowRect(window, &mut r).ok()?;
        }
        Some(r)
    }
}
