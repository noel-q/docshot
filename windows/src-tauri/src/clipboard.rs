//! Puts a picture on the clipboard in the two forms apps look for.

use windows::Win32::Foundation::{HANDLE, HWND};
use windows::Win32::System::DataExchange::*;
use windows::Win32::System::Memory::{GMEM_MOVEABLE, GlobalAlloc, GlobalLock, GlobalUnlock};
use windows::Win32::System::Ole::CF_DIB;
use windows::core::{Error, Result, w};

/// `png` keeps exact pixels for apps that take it. The bitmap covers everything else, such as Paint.
pub fn copy(owner: HWND, png: &[u8], rgba: &[u8], width: u32, height: u32) -> Result<()> {
    let bitmap = bitmap(rgba, width, height);
    unsafe {
        open(owner)?;
        let result = (|| {
            EmptyClipboard()?;
            put(CF_DIB.0 as u32, &bitmap)?;
            put(RegisterClipboardFormatW(w!("PNG")), png)
        })();
        let _ = CloseClipboard();
        result
    }
}

/// Another app can be holding the clipboard for a moment, so this tries for up to half a second.
unsafe fn open(owner: HWND) -> Result<()> {
    let mut last = Ok(());
    for _ in 0..25 {
        last = unsafe { OpenClipboard(Some(owner)) };
        if last.is_ok() {
            return last;
        }
        std::thread::sleep(std::time::Duration::from_millis(20));
    }
    last
}

unsafe fn put(format: u32, bytes: &[u8]) -> Result<()> {
    unsafe {
        let memory = GlobalAlloc(GMEM_MOVEABLE, bytes.len())?;
        let to = GlobalLock(memory) as *mut u8;
        if to.is_null() {
            return Err(Error::from_win32());
        }
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), to, bytes.len());
        let _ = GlobalUnlock(memory);
        // Windows owns the memory from here.
        SetClipboardData(format, Some(HANDLE(memory.0)))?;
    }
    Ok(())
}

/// A device-independent bitmap: a 40 byte header, then BGRA rows from the bottom up.
fn bitmap(rgba: &[u8], width: u32, height: u32) -> Vec<u8> {
    let mut out = Vec::with_capacity(40 + rgba.len());
    for v in [40, width, height, 1 | 32 << 16, 0, rgba.len() as u32, 0, 0, 0, 0] {
        out.extend_from_slice(&v.to_le_bytes());
    }
    for row in rgba.chunks_exact(width as usize * 4).rev() {
        for p in row.chunks_exact(4) {
            out.extend_from_slice(&[p[2], p[1], p[0], p[3]]);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn bitmap_is_bgra_from_the_bottom_up() {
        let out = super::bitmap(&[1, 2, 3, 255, 4, 5, 6, 255], 1, 2);
        assert_eq!(out.len(), 48);
        assert_eq!(&out[40..], &[6, 5, 4, 255, 3, 2, 1, 255]);
        assert_eq!(&out[12..16], &[1, 0, 32, 0]);
    }
}
