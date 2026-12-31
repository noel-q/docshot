//! The keys DocShot answers to while other apps are in front.
//!
//! Windows sends a shortcut to the thread that asked for it, so one thread does nothing else. The pages decide which keys
//! are wanted; this holds them, and keeps trying for any that another app has.

use crate::Outcome;
use serde::Deserialize;
use std::collections::{HashMap, HashSet};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Mutex, OnceLock};
use tauri::{AppHandle, Emitter};
use windows::Win32::Foundation::{LPARAM, WPARAM};
use windows::Win32::System::Threading::GetCurrentThreadId;
use windows::Win32::UI::Input::KeyboardAndMouse::*;
use windows::Win32::UI::WindowsAndMessaging::*;

/// A key with what is held down, and what it is for. Keys go by what they type without Shift, or by name.
#[derive(Clone, Debug, Deserialize, Eq, Hash, PartialEq)]
pub struct Binding {
    command: String,
    ctrl: bool,
    shift: bool,
    alt: bool,
    key: String,
}

enum Ask {
    /// Everything wanted by one page: `anywhere` or `card`.
    Hold(String, Vec<Binding>),
    /// Let go of everything while someone chooses a shortcut, so pressing one only chooses it.
    Pause(bool),
    IsFree(Binding, Sender<bool>),
}

/// The thread's number, for waking it, and where to leave what it is asked.
static THREAD: OnceLock<(u32, Mutex<Sender<Ask>>)> = OnceLock::new();
/// Wanted shortcuts that another app has.
static TAKEN: Mutex<Vec<String>> = Mutex::new(Vec::new());
const TRIAL: i32 = 9999;
const RETRY_MS: u32 = 5000;

pub fn start(app: AppHandle) {
    let (ready, started) = channel();
    std::thread::spawn(move || {
        let (send, asked) = channel();
        // Asking for a message gives the thread somewhere to receive them.
        let _ = unsafe { PeekMessageW(&mut MSG::default(), None, 0, 0, PM_NOREMOVE) };
        let _ = THREAD.set((unsafe { GetCurrentThreadId() }, Mutex::new(send)));
        let _ = ready.send(());
        run(&app, &asked);
    });
    let _ = started.recv();
}

fn ask(what: Ask) {
    if let Some((thread, send)) = THREAD.get() {
        let _ = send.lock().unwrap().send(what);
        let _ = unsafe { PostThreadMessageW(*thread, WM_APP, WPARAM(0), LPARAM(0)) };
    }
}

#[tauri::command]
pub fn hold_keys(group: String, keys: Vec<Binding>) {
    ask(Ask::Hold(group, keys));
}

#[tauri::command]
pub fn pause_keys(paused: bool) {
    ask(Ask::Pause(paused));
}

/// Whether Windows would give DocShot this one now.
#[tauri::command]
pub async fn key_is_free(key: Binding) -> Outcome<bool> {
    let (answer, answered) = channel();
    ask(Ask::IsFree(key, answer));
    answered.recv().map_err(|e| e.to_string())
}

#[tauri::command]
pub fn keys_taken() -> Vec<String> {
    TAKEN.lock().unwrap().clone()
}

/// Windows' own number for a key. None when this keyboard hasn't got it.
fn code(name: &str) -> Option<u32> {
    let mut letters = name.encode_utf16();
    if let (Some(letter), None) = (letters.next(), letters.next()) {
        let found = unsafe { VkKeyScanW(letter) };
        // The high part says what else has to be held. A key that needs Shift for this isn't the one that was meant.
        return (0..0x100).contains(&found).then_some(found as u32);
    }
    let key = match name {
        "Escape" => VK_ESCAPE,
        "Enter" => VK_RETURN,
        "Tab" => VK_TAB,
        "Delete" => VK_DELETE,
        "Backspace" => VK_BACK,
        "Insert" => VK_INSERT,
        "ArrowLeft" => VK_LEFT,
        "ArrowRight" => VK_RIGHT,
        "ArrowUp" => VK_UP,
        "ArrowDown" => VK_DOWN,
        "Home" => VK_HOME,
        "End" => VK_END,
        "PageUp" => VK_PRIOR,
        "PageDown" => VK_NEXT,
        "PrintScreen" => VK_SNAPSHOT,
        "Pause" => VK_PAUSE,
        "ScrollLock" => VK_SCROLL,
        _ => {
            let n: u32 = name.strip_prefix('F')?.parse().ok()?;
            return (1..=24).contains(&n).then(|| VK_F1.0 as u32 + n - 1);
        }
    };
    Some(key.0 as u32)
}

fn register(id: i32, b: &Binding) -> bool {
    let Some(code) = code(&b.key) else { return false };
    let mut held = MOD_NOREPEAT;
    for (on, flag) in [(b.ctrl, MOD_CONTROL), (b.shift, MOD_SHIFT), (b.alt, MOD_ALT)] {
        if on {
            held |= flag;
        }
    }
    unsafe { RegisterHotKey(None, id, held, code) }.is_ok()
}

fn run(app: &AppHandle, asked: &Receiver<Ask>) {
    let mut wanted: HashMap<String, Vec<Binding>> = HashMap::new();
    let mut held: HashMap<i32, Binding> = HashMap::new();
    let (mut paused, mut next) = (false, 1);
    unsafe { SetTimer(None, 0, RETRY_MS, None) };
    let mut message = MSG::default();
    while unsafe { GetMessageW(&mut message, None, 0, 0) }.0 > 0 {
        if message.message == WM_HOTKEY {
            if let Some(b) = held.get(&(message.wParam.0 as i32)) {
                crate::pressed(app, &b.command);
            }
            continue;
        }
        while let Ok(what) = asked.try_recv() {
            match what {
                Ask::Hold(group, keys) => drop(wanted.insert(group, keys)),
                Ask::Pause(now) => paused = now,
                Ask::IsFree(b, answer) => {
                    let ours = held.values().any(|h| (h.ctrl, h.shift, h.alt, &h.key) == (b.ctrl, b.shift, b.alt, &b.key));
                    let free = ours || register(TRIAL, &b);
                    if free && !ours {
                        let _ = unsafe { UnregisterHotKey(None, TRIAL) };
                    }
                    let _ = answer.send(free);
                }
            }
        }
        // Also on every tick, as another app may let go of one at any time, such as when ShareX closes.
        let all: HashSet<&Binding> = if paused { HashSet::new() } else { wanted.values().flatten().collect() };
        held.retain(|id, b| {
            let keep = all.contains(b);
            if !keep {
                let _ = unsafe { UnregisterHotKey(None, *id) };
            }
            keep
        });
        let missing: Vec<Binding> = all.into_iter().filter(|b| !held.values().any(|h| h == *b)).cloned().collect();
        let mut taken = Vec::new();
        for b in missing {
            if register(next, &b) {
                held.insert(next, b);
                next = next % (TRIAL - 1) + 1;
            } else {
                taken.push(b.command);
            }
        }
        taken.sort();
        let changed = {
            let mut now = TAKEN.lock().unwrap();
            let changed = !paused && *now != taken;
            if changed {
                *now = taken;
            }
            changed
        };
        if changed {
            let _ = app.emit("keys-taken", ());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_are_found_by_name_and_by_what_they_type() {
        assert_eq!(code("c"), Some('C' as u32));
        assert_eq!(code("PrintScreen"), Some(0x2C));
        assert_eq!(code("F5"), Some(0x74));
        assert_eq!(code("F24"), Some(0x87));
        assert_eq!(code(" "), Some(0x20));
        for wrong in ["F25", "F0", "Banana", ""] {
            assert_eq!(code(wrong), None, "{wrong}");
        }
    }
}
