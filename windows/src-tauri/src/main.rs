#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod clipboard;
mod screen;
mod shortcuts;
mod windows;

use ::windows::Win32::UI::WindowsAndMessaging::{WINDOW_EX_STYLE, WS_EX_NOACTIVATE};
use screen::{Point, Rect};
use serde::Serialize;
use std::collections::HashMap;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicIsize, AtomicU32, Ordering::SeqCst};
use std::time::Instant;
use tauri::ipc::{InvokeBody, Request, Response};
use tauri::menu::{CheckMenuItem, Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, State, WebviewWindow, WindowEvent, Wry};
use tauri_plugin_dialog::{DialogExt, MessageDialogKind};

type Outcome<T = ()> = Result<T, String>;

#[derive(Default)]
struct Shared {
    /// The frozen desktop, until the capture screen collects it.
    pixels: Mutex<Vec<u8>>,
    /// PNGs for the cards and pins, by name.
    images: Mutex<HashMap<String, Vec<u8>>>,
    /// The size each pin started at.
    pins: Mutex<HashMap<String, (i32, i32)>>,
    next_pin: AtomicU32,
    /// The window that was in use, which gets the keyboard back.
    previous: AtomicIsize,
    /// Where cards go: the monitor that was in use.
    corner: Mutex<Option<Rect>>,
    capturing: AtomicBool,
    started: Mutex<Option<Instant>>,
}

#[derive(Clone, Serialize)]
struct Shot {
    mode: String,
    width: i32,
    height: i32,
    monitors: Vec<Rect>,
    windows: Vec<Rect>,
    pointer: Point,
}

fn log(shared: &Shared, what: &str) {
    if std::env::var_os("DOCSHOT_LOG").is_some() {
        let since = shared.started.lock().unwrap().map(|t| t.elapsed().as_millis()).unwrap_or(0);
        eprintln!("{since} ms {what}");
    }
}

/// Freezes the desktop and hands it to the capture screen. `mode` is `region`, `edit` or `monitor`.
pub fn take(app: &AppHandle, mode: &str) {
    let shared = app.state::<Shared>();
    if shared.capturing.load(SeqCst) {
        return;
    }
    *shared.started.lock().unwrap() = Some(Instant::now());
    let (app, mode) = (app.clone(), mode.to_string());
    // Off the main thread, which has to stay free to run the windows.
    std::thread::spawn(move || {
        let shared = app.state::<Shared>();
        let area = screen::desktop();
        let origin = Point { x: area.x, y: area.y };
        let cursor = screen::cursor();
        let pixels = match screen::pixels(area) {
            Ok(p) => p,
            Err(e) => return app.dialog().message(e).title("DocShot").kind(MessageDialogKind::Error).show(|_| {}),
        };
        let own = windows::named(&app, "overlay").map(|w| windows::handle(&w).0 as isize).unwrap_or(0);
        let shot = Shot {
            mode,
            width: area.width,
            height: area.height,
            monitors: screen::monitors(origin),
            windows: screen::windows(origin, &[own]),
            pointer: Point { x: cursor.x - origin.x, y: cursor.y - origin.y },
        };
        *shared.pixels.lock().unwrap() = pixels;
        *shared.corner.lock().unwrap() = Some(screen::work_area());
        shared.previous.store(windows::foreground(), SeqCst);
        log(&shared, "frozen");
        let _ = app.emit_to("overlay", "shortcut", shot);
    });
}

#[tauri::command]
fn frame_pixels(shared: State<Shared>) -> Response {
    Response::new(std::mem::take(&mut *shared.pixels.lock().unwrap()))
}

#[tauri::command]
async fn reveal(app: AppHandle, shared: State<'_, Shared>) -> Outcome {
    let overlay = windows::named(&app, "overlay")?;
    let hwnd = windows::handle(&overlay);
    shared.capturing.store(true, SeqCst);
    let _ = app.emit_to("cards", "capturing", true);
    windows::place(hwnd, screen::desktop());
    windows::activate(hwnd.0 as isize);
    let _ = overlay.set_focus();
    let _ = overlay.as_ref().set_focus();
    log(&shared, "shown");
    Ok(())
}

#[tauri::command]
async fn conceal(app: AppHandle, shared: State<'_, Shared>) -> Outcome {
    let hwnd = windows::handle(&windows::named(&app, "overlay")?);
    // Only while DocShot still has the keyboard: if someone has moved on, they stay where they went.
    if windows::foreground() == hwnd.0 as isize {
        windows::activate(shared.previous.load(SeqCst));
    }
    windows::park(hwnd, screen::desktop());
    shared.capturing.store(false, SeqCst);
    let _ = app.emit_to("cards", "capturing", false);
    Ok(())
}

/// A picture sent from a page: RGBA in the body, its size and other details in the headers.
fn picture<'a>(request: &'a Request<'_>) -> Outcome<(&'a [u8], u32, u32)> {
    let InvokeBody::Raw(rgba) = request.body() else { return Err("Expected pixels".into()) };
    let (width, height) = (number(request, "width")? as u32, number(request, "height")? as u32);
    if width == 0 || height == 0 || rgba.len() != width as usize * height as usize * 4 {
        return Err("The picture's size doesn't match its pixels".into());
    }
    Ok((rgba, width, height))
}

fn text<'a>(request: &'a Request<'_>, name: &str) -> Outcome<&'a str> {
    request.headers().get(name).and_then(|v| v.to_str().ok()).ok_or_else(|| format!("Missing {name}"))
}

fn number(request: &Request<'_>, name: &str) -> Outcome<i32> {
    text(request, name)?.parse().map_err(|_| format!("Bad {name}"))
}

fn png(rgba: &[u8], width: u32, height: u32) -> Outcome<Vec<u8>> {
    let mut out = Vec::new();
    let mut encoder = png::Encoder::new(&mut out, width, height);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.set_compression(png::Compression::Fast);
    encoder.write_header().and_then(|mut w| w.write_image_data(rgba)).map_err(|e| e.to_string())?;
    Ok(out)
}

#[tauri::command]
async fn copy(app: AppHandle, shared: State<'_, Shared>, request: Request<'_>) -> Outcome {
    let (rgba, width, height) = picture(&request)?;
    let owner = windows::handle(&windows::named(&app, "overlay")?);
    clipboard::copy(owner, &png(rgba, width, height)?, rgba, width, height).map_err(|e| e.to_string())?;
    log(&shared, "copied");
    Ok(())
}

#[tauri::command]
async fn save(app: AppHandle, request: Request<'_>) -> Outcome<bool> {
    let (rgba, width, height) = picture(&request)?;
    let mut dialog = app.dialog().file().set_file_name(text(&request, "name")?).add_filter("PNG image", &["png"]);
    if let Ok(cards) = windows::named(&app, "cards") {
        dialog = dialog.set_parent(&cards);
    }
    if let Ok(folder) = app.path().picture_dir() {
        dialog = dialog.set_directory(folder);
    }
    let Some(file) = dialog.blocking_save_file() else { return Ok(false) };
    let path = file.into_path().map_err(|e| e.to_string())?;
    std::fs::write(path, png(rgba, width, height)?).map_err(|e| e.to_string())?;
    Ok(true)
}

/// Keeps a card's picture where its page can load it.
#[tauri::command]
async fn card_image(shared: State<'_, Shared>, request: Request<'_>) -> Outcome {
    let (rgba, width, height) = picture(&request)?;
    let image = png(rgba, width, height)?;
    shared.images.lock().unwrap().insert(text(&request, "id")?.into(), image);
    Ok(())
}

#[tauri::command]
fn card_gone(shared: State<Shared>, id: String) {
    shared.images.lock().unwrap().remove(&id);
}

/// Sizes the card window to what is in it, in the bottom right corner. No height hides it.
#[tauri::command]
async fn cards_fit(app: AppHandle, shared: State<'_, Shared>, width: i32, height: i32) -> Outcome {
    let hwnd = windows::handle(&windows::named(&app, "cards")?);
    if height <= 0 {
        windows::hide(hwnd);
        return Ok(());
    }
    let area = shared.corner.lock().unwrap().unwrap_or_else(screen::work_area);
    let height = height.min(area.height);
    windows::place(hwnd, Rect { x: area.x + area.width - width, y: area.y + area.height - height, width, height });
    Ok(())
}

#[tauri::command]
async fn card_hover(app: AppHandle, over: bool) {
    shortcuts::hover_card(&app, over);
}

/// Opens a picture on top of other windows. `x` and `y` are from the desktop's top left corner.
#[tauri::command]
async fn pin(app: AppHandle, shared: State<'_, Shared>, request: Request<'_>) -> Outcome {
    let (rgba, width, height) = picture(&request)?;
    let desktop = screen::desktop();
    let (x, y) = (desktop.x + number(&request, "x")?, desktop.y + number(&request, "y")?);
    let label = format!("pin-{}", shared.next_pin.fetch_add(1, SeqCst));
    shared.images.lock().unwrap().insert(label.clone(), png(rgba, width, height)?);
    let (width, height) = (width as i32, height as i32);
    shared.pins.lock().unwrap().insert(label.clone(), (width, height));
    let window = windows::build(&app, &label, "pin.html", true, WS_EX_NOACTIVATE).map_err(|e| e.to_string())?;
    windows::place(windows::handle(&window), Rect { x, y, width, height });
    Ok(())
}

#[tauri::command]
fn pin_drag(window: WebviewWindow) -> Outcome {
    window.start_dragging().map_err(|e| e.to_string())
}

/// Resizes a pin round the pointer, so what is being looked at stays put.
#[tauri::command]
fn pin_zoom(window: WebviewWindow, shared: State<Shared>, factor: f64) -> Outcome {
    let (width, height) = *shared.pins.lock().unwrap().get(window.label()).ok_or("Not a pin")?;
    let hwnd = windows::handle(&window);
    windows::place(hwnd, zoomed(windows::bounds(hwnd), (width, height), screen::cursor(), factor));
    Ok(())
}

fn zoomed(now: Rect, original: (i32, i32), about: Point, factor: f64) -> Rect {
    let before = now.width as f64 / original.0 as f64;
    let after = (before * factor).clamp(0.2, 5.0);
    let keep = |start: i32, about: i32| about - ((about - start) as f64 * after / before).round() as i32;
    Rect {
        x: keep(now.x, about.x),
        y: keep(now.y, about.y),
        width: ((original.0 as f64 * after).round() as i32).max(1),
        height: ((original.1 as f64 * after).round() as i32).max(1),
    }
}

#[tauri::command]
fn pin_close(window: WebviewWindow) -> Outcome {
    window.destroy().map_err(|e| e.to_string())
}

/// Present while someone has turned PrtScn off, so it stays off after a restart.
fn print_screen_off(app: &AppHandle) -> Option<std::path::PathBuf> {
    app.path().app_config_dir().ok().map(|d| d.join("print-screen-off"))
}

fn tray(app: &AppHandle) -> tauri::Result<()> {
    let wanted = !print_screen_off(app).is_some_and(|f| f.exists());
    let has_key = wanted && shortcuts::use_print_screen(app);
    let has_fallback = shortcuts::use_fallback(app);
    let hint = match (has_key, has_fallback) {
        (true, _) => "DocShot: press PrtScn",
        (_, true) => "DocShot: press Ctrl+Shift+Alt+S",
        _ => "DocShot: click for a screenshot",
    };
    let shoot = MenuItem::with_id(app, "take", "Take a screenshot", true, None::<&str>)?;
    let key = CheckMenuItem::with_id(app, "print-screen", "Use PrtScn", true, has_key, None::<&str>)?;
    let quit = MenuItem::with_id(app, "quit", "Quit DocShot", true, None::<&str>)?;
    let menu = Menu::with_items(app, &[&shoot, &key, &PredefinedMenuItem::separator(app)?, &quit])?;
    TrayIconBuilder::with_id("tray")
        .icon(app.default_window_icon().cloned().ok_or(tauri::Error::WindowNotFound)?)
        .tooltip(hint)
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(move |app, event| match event.id().as_ref() {
            "take" => take(app, "region"),
            "print-screen" => switch_print_screen(app, &key),
            "quit" => app.exit(0),
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = event {
                take(tray.app_handle(), "region");
            }
        })
        .build(app)?;
    Ok(())
}

/// The menu has already flipped its tick, so that says what was asked for.
fn switch_print_screen(app: &AppHandle, item: &CheckMenuItem<Wry>) {
    let on = item.is_checked().unwrap_or(false);
    let file = print_screen_off(app);
    if on {
        if let Some(f) = file {
            let _ = std::fs::remove_file(f);
        }
        if !shortcuts::use_print_screen(app) {
            let _ = item.set_checked(false);
            app.dialog()
                .message("Another app is using PrtScn, such as ShareX or Snipping Tool. Close it or change its shortcut, then try again. Until then, press Ctrl+Shift+Alt+S.")
                .title("DocShot")
                .show(|_| {});
            return;
        }
    } else {
        shortcuts::leave_print_screen(app);
        if let Some(f) = file {
            let _ = f.parent().map(std::fs::create_dir_all);
            let _ = std::fs::write(f, "");
        }
    }
    if let Some(tray) = app.tray_by_id("tray") {
        let _ = tray.set_tooltip(Some(if on { "DocShot: press PrtScn" } else { "DocShot: press Ctrl+Shift+Alt+S" }));
    }
}

fn main() {
    tauri::Builder::default()
        // First, so a second copy hands over before it does anything. `docshot --capture` asks the running one for a screenshot.
        .plugin(tauri_plugin_single_instance::init(|app, args, _| {
            for (flag, mode) in [("--capture", "region"), ("--capture=edit", "edit"), ("--capture=monitor", "monitor")] {
                if args.iter().any(|a| a == flag) {
                    take(app, mode);
                }
            }
        }))
        .plugin(shortcuts::plugin())
        .plugin(tauri_plugin_dialog::init())
        .manage(Shared::default())
        .register_uri_scheme_protocol("docshot", |context, request| {
            let images = &context.app_handle().state::<Shared>().images;
            let found = images.lock().unwrap().get(request.uri().path().trim_start_matches('/')).cloned();
            tauri::http::Response::builder()
                .status(if found.is_some() { 200 } else { 404 })
                .header("Content-Type", "image/png")
                .body(found.unwrap_or_default())
                .unwrap()
        })
        .invoke_handler(tauri::generate_handler![
            frame_pixels, reveal, conceal, copy, save, card_image, card_gone, cards_fit, card_hover, pin, pin_drag, pin_zoom, pin_close
        ])
        .on_window_event(|window, event| {
            if let (WindowEvent::Destroyed, true) = (event, window.label().starts_with("pin-")) {
                let shared = window.state::<Shared>();
                shared.images.lock().unwrap().remove(window.label());
                shared.pins.lock().unwrap().remove(window.label());
            }
        })
        .setup(|app| {
            let app = app.handle();
            let overlay = windows::build(app, "overlay", "overlay.html", false, WINDOW_EX_STYLE(0))?;
            windows::park(windows::handle(&overlay), screen::desktop());
            windows::build(app, "cards", "cards.html", true, WS_EX_NOACTIVATE)?;
            tray(app)?;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("DocShot couldn't start");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_pin_grows_round_the_pointer_within_limits() {
        let now = Rect { x: 100, y: 100, width: 200, height: 100 };
        let about = Point { x: 200, y: 150 };
        assert_eq!(zoomed(now, (200, 100), about, 2.0), Rect { x: 0, y: 50, width: 400, height: 200 });
        assert_eq!(zoomed(now, (200, 100), about, 100.0).width, 1000);
        assert_eq!(zoomed(now, (200, 100), about, 0.01).width, 40);
    }

    #[test]
    fn the_desktop_can_be_captured() {
        let area = screen::desktop();
        let pixels = screen::pixels(area).unwrap();
        assert_eq!(pixels.len(), area.width as usize * area.height as usize * 4);
        assert!(pixels.chunks_exact(4).all(|p| p[3] == 255));
        assert!(!screen::monitors(Point { x: area.x, y: area.y }).is_empty());
    }
}
