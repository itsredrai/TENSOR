//! The game's window is called TENSOR and has our icon, whichever engine made it. AURA's calls it `AURA-LAUNCHER` and
//! gives it none; ours up to 1.8.0 let it go by the game's name, or by `larp` where the game makes no window itself.

use std::{sync::Arc, thread, time::Duration};

const CAPTION: &str = "T E N S O R";
/// What the engines call the game's window.
const ENGINE_CAPTIONS: [&str; 4] = [CAPTION, "Grand Theft Auto VI", "larp", "AURA-LAUNCHER"];

/// Watches the windows of process `pid` for as long as the returned value is kept.
pub fn watch(pid: u32) -> Arc<()> {
    let running = Arc::new(());
    let alive = Arc::downgrade(&running);
    thread::spawn(move || {
        let mut done = Vec::new();
        while alive.upgrade().is_some() {
            dress(pid, &mut done);
            thread::sleep(Duration::from_millis(500));
        }
    });
    running
}

/// Gives each of the game's windows its name and icon, once: those that have both are kept in `done`.
#[cfg(windows)]
fn dress(pid: u32, done: &mut Vec<isize>) {
    use windows::{
        Win32::{
            Foundation::{HWND, LPARAM, WPARAM},
            UI::WindowsAndMessaging::{
                EnumWindows, GetWindowTextW, GetWindowThreadProcessId, ICON_BIG, ICON_SMALL, SMTO_ABORTIFHUNG,
                SendMessageTimeoutW, WM_GETICON, WM_SETICON, WM_SETTEXT,
            },
        },
        core::{BOOL, HSTRING},
    };

    struct Search {
        pid: u32,
        found: Vec<HWND>,
    }
    unsafe extern "system" fn visit(window: HWND, search: LPARAM) -> BOOL {
        // SAFETY: `search` is the one `dress` passes, which outlives the enumeration.
        let search = unsafe { &mut *(search.0 as *mut Search) };
        let (mut owner, mut text) = (0, [0u16; 64]);
        // SAFETY: both buffers are ours.
        let len = unsafe {
            GetWindowThreadProcessId(window, Some(&mut owner));
            if owner != search.pid { 0 } else { GetWindowTextW(window, &mut text) }
        };
        if ENGINE_CAPTIONS.contains(&String::from_utf16_lossy(&text[..len as usize]).as_str()) {
            search.found.push(window);
        }
        true.into()
    }

    let mut search = Search { pid, found: Vec::new() };
    let caption = HSTRING::from(CAPTION);
    // A busy game must not hold the launcher up: what it does not answer is sent again at the next look.
    let send = |window, message, wide: usize, long: isize| {
        let mut answer = 0;
        // SAFETY: the caption and `answer` outlive the call; Windows copies the caption to the other process.
        let taken = unsafe {
            SendMessageTimeoutW(window, message, WPARAM(wide), LPARAM(long), SMTO_ABORTIFHUNG, 1000, Some(&mut answer))
        };
        (taken.0 != 0).then_some(answer)
    };
    // SAFETY: `search` outlives the call.
    let _ = unsafe { EnumWindows(Some(visit), LPARAM(&raw mut search as isize)) };
    for window in search.found {
        if done.contains(&(window.0 as isize)) {
            continue;
        }
        let icons = [(ICON_BIG, 32), (ICON_SMALL, 16)].into_iter().all(|(kind, size)| {
            // One of the engine's own stays: it is there after the launcher is closed too.
            match (send(window, WM_GETICON, kind as usize, 0), own_icon(size)) {
                (Some(0), Some(icon)) => send(window, WM_SETICON, kind as usize, icon).is_some(),
                (answer, _) => answer.is_some(),
            }
        });
        if icons && send(window, WM_SETTEXT, 0, caption.as_ptr() as isize).is_some() {
            done.push(window.0 as isize);
        }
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
fn dress(_: u32, _: &mut Vec<isize>) {}

#[cfg(all(test, windows))]
#[test]
fn the_window_of_any_engine_is_called_tensor() {
    use windows::{
        Win32::UI::WindowsAndMessaging::{
            CreateWindowExW, DestroyWindow, DispatchMessageW, GetWindowTextW, MSG, PM_REMOVE, PeekMessageW,
            WINDOW_EX_STYLE, WS_OVERLAPPEDWINDOW,
        },
        core::{HSTRING, w},
    };
    // SAFETY: hidden windows of this thread, which also takes their messages and destroys them.
    unsafe {
        let make = |text: &str| {
            let text = HSTRING::from(text);
            CreateWindowExW(WINDOW_EX_STYLE(0), w!("STATIC"), &text, WS_OVERLAPPEDWINDOW, 0, 0, 100, 100, None, None, None, None)
                .unwrap()
        };
        let read = |window| {
            let mut text = [0u16; 64];
            let len = GetWindowTextW(window, &mut text) as usize;
            String::from_utf16_lossy(&text[..len])
        };
        let (games, other) = (ENGINE_CAPTIONS.map(make), make("Something else"));
        let watching = watch(std::process::id());
        for _ in 0..200 {
            let mut message = MSG::default();
            while PeekMessageW(&mut message, None, 0, 0, PM_REMOVE).as_bool() {
                DispatchMessageW(&message);
            }
            if games.iter().all(|game| read(*game) == CAPTION) {
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        assert!(games.iter().all(|game| read(*game) == CAPTION));
        assert_eq!(read(other), "Something else");
        drop(watching);
        for window in games.into_iter().chain([other]) {
            DestroyWindow(window).unwrap();
        }
    }
}
