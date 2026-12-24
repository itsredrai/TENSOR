//! The engine captions the game's window `AURA-LAUNCHER` and gives it no icon, so on the taskbar
//! the game looks like another launcher. It gets the game's name and our icon instead.

use std::{sync::Arc, thread, time::Duration};

const ENGINE_CAPTION: &str = "AURA-LAUNCHER";
const CAPTION: &str = "Grand Theft Auto VI";

/// Watches the windows of process `pid` for as long as the returned value is kept.
pub fn watch(pid: u32) -> Arc<()> {
    let running = Arc::new(());
    let alive = Arc::downgrade(&running);
    thread::spawn(move || {
        while alive.upgrade().is_some() {
            rename(pid);
            thread::sleep(Duration::from_millis(500));
        }
    });
    running
}

#[cfg(windows)]
fn rename(pid: u32) {
    use windows::{
        Win32::{
            Foundation::{HWND, LPARAM, WPARAM},
            UI::WindowsAndMessaging::{
                EnumWindows, GetWindowTextW, GetWindowThreadProcessId, ICON_BIG, ICON_SMALL, SMTO_ABORTIFHUNG,
                SendMessageTimeoutW, WM_SETICON, WM_SETTEXT,
            },
        },
        core::{BOOL, HSTRING},
    };

    struct Search {
        pid: u32,
        found: Vec<HWND>,
    }
    unsafe extern "system" fn visit(window: HWND, search: LPARAM) -> BOOL {
        // SAFETY: `search` is the one `rename` passes, which outlives the enumeration.
        let search = unsafe { &mut *(search.0 as *mut Search) };
        let (mut owner, mut text) = (0, [0u16; 64]);
        // SAFETY: both buffers are ours.
        let len = unsafe {
            GetWindowThreadProcessId(window, Some(&mut owner));
            if owner != search.pid { 0 } else { GetWindowTextW(window, &mut text) }
        };
        if String::from_utf16_lossy(&text[..len as usize]) == ENGINE_CAPTION {
            search.found.push(window);
        }
        true.into()
    }

    let mut search = Search { pid, found: Vec::new() };
    let caption = HSTRING::from(CAPTION);
    // A busy game must not hold the launcher up: a message it does not take is sent again
    // at the next look, as the caption, sent last, is then still the engine's.
    let send = |window, message, wide: usize, long: isize| {
        // SAFETY: the caption outlives the call; Windows copies it to the other process.
        unsafe { SendMessageTimeoutW(window, message, WPARAM(wide), LPARAM(long), SMTO_ABORTIFHUNG, 1000, None) }
    };
    // SAFETY: `search` outlives the call.
    let _ = unsafe { EnumWindows(Some(visit), LPARAM(&raw mut search as isize)) };
    for window in search.found {
        for (kind, size) in [(ICON_BIG, 32), (ICON_SMALL, 16)] {
            if let Some(icon) = own_icon(size) {
                send(window, WM_SETICON, kind as usize, icon);
            }
        }
        send(window, WM_SETTEXT, 0, caption.as_ptr() as isize);
    }
}

/// The launcher's icon, shared by the system and never freed. Windows of other processes
/// can use it while the launcher runs.
#[cfg(windows)]
fn own_icon(size: i32) -> Option<isize> {
    use windows::{
        Win32::{
            System::LibraryLoader::GetModuleHandleW,
            UI::WindowsAndMessaging::{IMAGE_ICON, LR_SHARED, LoadImageW},
        },
        core::PCWSTR,
    };
    /// Where tauri-build puts `icons/icon.ico`.
    const ICON: usize = 32512;
    // SAFETY: a resource of this executable, by its number.
    unsafe {
        let module = GetModuleHandleW(PCWSTR::null()).ok()?;
        let icon = LoadImageW(Some(module.into()), PCWSTR(ICON as *const u16), IMAGE_ICON, size, size, LR_SHARED).ok()?;
        Some(icon.0 as isize)
    }
}

#[cfg(not(windows))]
fn rename(_: u32) {}

#[cfg(all(test, windows))]
#[test]
fn the_engine_window_gets_the_name_of_the_game() {
    use windows::{
        Win32::UI::WindowsAndMessaging::{
            CreateWindowExW, DestroyWindow, DispatchMessageW, GetWindowTextW, MSG, PM_REMOVE, PeekMessageW,
            WINDOW_EX_STYLE, WS_OVERLAPPEDWINDOW,
        },
        core::{HSTRING, w},
    };
    let caption = HSTRING::from(ENGINE_CAPTION);
    // SAFETY: a hidden window of this thread, which also takes its messages and destroys it.
    unsafe {
        let make = |text: &HSTRING| {
            CreateWindowExW(WINDOW_EX_STYLE(0), w!("STATIC"), text, WS_OVERLAPPEDWINDOW, 0, 0, 100, 100, None, None, None, None)
                .unwrap()
        };
        let read = |window| {
            let mut text = [0u16; 64];
            let len = GetWindowTextW(window, &mut text) as usize;
            String::from_utf16_lossy(&text[..len])
        };
        let (game, other) = (make(&caption), make(&HSTRING::from("Something else")));
        let watching = watch(std::process::id());
        for _ in 0..200 {
            let mut message = MSG::default();
            while PeekMessageW(&mut message, None, 0, 0, PM_REMOVE).as_bool() {
                DispatchMessageW(&message);
            }
            if read(game) == CAPTION {
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(read(game), CAPTION);
        assert_eq!(read(other), "Something else");
        drop(watching);
        DestroyWindow(game).unwrap();
        DestroyWindow(other).unwrap();
    }
}
