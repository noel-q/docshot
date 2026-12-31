//! Whether Windows starts DocShot when someone signs in. Windows' own list is the only record, so this always agrees with
//! Task Manager, where it can be switched off too.

use crate::Outcome;
use std::path::Path;
use windows_registry::{CURRENT_USER, Type};

const ROOT: &str = r"Software\Microsoft\Windows\CurrentVersion";
/// The name the uninstaller looks for.
const NAME: &str = "DocShot";

struct StartUp {
    run: String,
    approved: String,
    program: String,
}

impl StartUp {
    fn new(root: &str, program: &str) -> Self {
        StartUp { run: format!(r"{root}\Run"), approved: format!(r"{root}\Explorer\StartupApproved\Run"), program: format!("\"{program}\"") }
    }

    fn here() -> Outcome<Self> {
        let program = std::env::current_exe().map_err(|e| e.to_string())?;
        Ok(Self::new(ROOT, &program.to_string_lossy()))
    }

    fn entry(&self) -> Option<String> {
        CURRENT_USER.open(&self.run).ok()?.get_string(NAME).ok()
    }

    fn is_on(&self) -> bool {
        // Task Manager leaves the entry and notes here that it is off, with an odd first number.
        let note = CURRENT_USER.open(&self.approved).and_then(|k| k.get_value(NAME)).ok();
        self.entry().is_some() && !note.is_some_and(|v| v.ty() == Type::Bytes && v.first().is_some_and(|b| b % 2 == 1))
    }

    fn set(&self, on: bool) -> windows_registry::Result<()> {
        let run = CURRENT_USER.create(&self.run)?;
        if on {
            run.set_string(NAME, &self.program)?;
        } else if self.entry().is_some() {
            run.remove_value(NAME)?;
        }
        if let Ok(note) = CURRENT_USER.options().read().write().open(&self.approved) {
            let _ = note.remove_value(NAME);
        }
        Ok(())
    }

    /// Points Windows at this copy if the one it would start has gone, such as after installing to another folder.
    fn repair(&self) {
        if self.entry().is_some_and(|e| !Path::new(e.trim_matches('"')).exists()) {
            let _ = CURRENT_USER.create(&self.run).and_then(|k| k.set_string(NAME, &self.program));
        }
    }
}

pub fn repair() {
    if let Ok(s) = StartUp::here() {
        s.repair();
    }
}

#[tauri::command]
pub fn starts_with_windows() -> Outcome<bool> {
    Ok(StartUp::here()?.is_on())
}

#[tauri::command]
pub fn start_with_windows(on: bool) -> Outcome<bool> {
    let s = StartUp::here()?;
    s.set(on).map_err(|e| e.message().to_string())?;
    Ok(s.is_on())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Uses a list of its own, never the one Windows starts things from.
    #[test]
    fn follows_task_manager_and_replaces_only_a_missing_program() {
        const TESTS: &str = r"Software\DocShotTauriTests";
        const HERE: &str = r"C:\Windows\explorer.exe";
        let _ = CURRENT_USER.remove_tree(TESTS);
        let s = StartUp::new(TESTS, HERE);
        let note = |first: u8| CURRENT_USER.create(&s.approved).unwrap().set_bytes(NAME, Type::Bytes, &[first, 0, 0, 0]).unwrap();
        assert!(!s.is_on());
        s.set(false).unwrap();
        s.repair();
        assert_eq!(s.entry(), None);
        s.set(true).unwrap();
        assert!(s.is_on());
        note(2);
        assert!(s.is_on());
        note(3);
        assert!(!s.is_on());
        s.set(true).unwrap();
        assert!(s.is_on());
        s.set(false).unwrap();
        assert!(!s.is_on() && s.entry().is_none());
        StartUp::new(TESTS, r"C:\Nowhere\docshot.exe").set(true).unwrap();
        s.repair();
        assert_eq!(s.entry(), Some(format!("\"{HERE}\"")));
        StartUp::new(TESTS, r"C:\Another\copy.exe").repair();
        assert_eq!(s.entry(), Some(format!("\"{HERE}\"")));
        CURRENT_USER.remove_tree(TESTS).unwrap();
    }
}
