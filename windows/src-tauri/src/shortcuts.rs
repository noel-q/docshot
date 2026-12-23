//! The keys DocShot answers to while other apps are in front.

use tauri::{AppHandle, Emitter};
use tauri_plugin_global_shortcut::{Code, GlobalShortcutExt, Modifiers, Shortcut, ShortcutState};

/// Always there, because another app often owns PrtScn.
fn fallback() -> Shortcut {
    Shortcut::new(Some(Modifiers::CONTROL | Modifiers::SHIFT | Modifiers::ALT), Code::KeyS)
}

fn print_screen() -> [(Shortcut, &'static str); 3] {
    [
        (Shortcut::new(None, Code::PrintScreen), "region"),
        (Shortcut::new(Some(Modifiers::SHIFT), Code::PrintScreen), "edit"),
        (Shortcut::new(Some(Modifiers::CONTROL), Code::PrintScreen), "monitor"),
    ]
}

/// The card's keys. They belong to DocShot only while the pointer is over a card, so the app in use keeps its own.
fn card() -> [(Shortcut, &'static str); 6] {
    let ctrl = |code| Shortcut::new(Some(Modifiers::CONTROL), code);
    [
        (ctrl(Code::KeyC), "copy"),
        (ctrl(Code::KeyE), "edit"),
        (ctrl(Code::KeyP), "pin"),
        (ctrl(Code::KeyS), "save"),
        (ctrl(Code::KeyR), "again"),
        (Shortcut::new(None, Code::Escape), "close"),
    ]
}

pub fn plugin() -> tauri::plugin::TauriPlugin<tauri::Wry> {
    tauri_plugin_global_shortcut::Builder::new()
        .with_handler(|app, pressed, event| {
            if event.state() != ShortcutState::Pressed {
                return;
            }
            if *pressed == fallback() {
                crate::take(app, "region");
            } else if let Some((_, mode)) = print_screen().iter().find(|(s, _)| s == pressed) {
                crate::take(app, mode);
            } else if let Some((_, action)) = card().iter().find(|(s, _)| s == pressed) {
                let _ = app.emit_to("cards", "card-key", action);
            }
        })
        .build()
}

pub fn use_fallback(app: &AppHandle) -> bool {
    app.global_shortcut().register(fallback()).is_ok()
}

/// Takes PrtScn if it is free. The Shift and Ctrl versions are a bonus, so losing one of those doesn't matter.
pub fn use_print_screen(app: &AppHandle) -> bool {
    let [(main, _), rest @ ..] = print_screen();
    if app.global_shortcut().register(main).is_err() {
        return false;
    }
    for (shortcut, _) in rest {
        let _ = app.global_shortcut().register(shortcut);
    }
    true
}

pub fn leave_print_screen(app: &AppHandle) {
    release(app, &print_screen());
}

pub fn hover_card(app: &AppHandle, over: bool) {
    release(app, &card());
    if over {
        for (shortcut, _) in card() {
            let _ = app.global_shortcut().register(shortcut);
        }
    }
}

fn release(app: &AppHandle, shortcuts: &[(Shortcut, &str)]) {
    for (shortcut, _) in shortcuts {
        if app.global_shortcut().is_registered(*shortcut) {
            let _ = app.global_shortcut().unregister(*shortcut);
        }
    }
}
