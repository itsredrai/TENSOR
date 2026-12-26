//! TENSOR: what stands between the pieces of work of a frame, written down for the bench (`LARP_WAITS_TRACE=1`, a live
//! switch).
//!
//! On a GTX 1650 only a barrier makes the next dispatch wait for the one before, and each one empties the card. Turned
//! on, the calls of the next [`FRAMES`] frames go to `waits-<n>.txt` beside the card's times (`LARP_CARD_TIMES_DIR`):
//! every barrier call with its entries as the title made them, every draw and dispatch with the views it binds, what the
//! layer records of its own (by its place in the code), and the order the lists were submitted in. Which waits order
//! nothing is found from that file. Turned off and on again it writes the next one.
//!
//! A line is the list's number, a letter, and what the letter's caller says ([`say`]).

use std::fmt::Write;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering::Relaxed};

/// The frames written down at once.
const FRAMES: u32 = 6;
/// No more text than this is kept.
const MOST: usize = 48 << 20;

static TRACE: crate::live::Live = crate::live::Live::new("LARP_WAITS_TRACE", false);
static NOW: AtomicBool = AtomicBool::new(false);
static LEFT: AtomicU32 = AtomicU32::new(0);
static TEXT: Mutex<String> = Mutex::new(String::new());

/// Whether calls are written down now.
#[inline(always)]
pub(crate) fn on() -> bool {
    NOW.load(Relaxed)
}

/// Adds a line of list `list` under `letter`.
#[inline(always)]
pub(crate) fn say(list: u64, letter: char, what: impl FnOnce(&mut String)) {
    if on() {
        add(list, letter, what);
    }
}

#[cold]
fn add(list: u64, letter: char, what: impl FnOnce(&mut String)) {
    let mut line = String::new();
    what(&mut line);
    let mut text = TEXT.lock().unwrap_or_else(|e| e.into_inner());
    if text.len() + line.len() < MOST {
        let _ = writeln!(text, "{list}\t{letter}\t{line}");
    }
}

/// A picture was presented: a frame ends here.
pub(crate) fn presented() {
    if !on() {
        if !TRACE.on() {
            LEFT.store(FRAMES, Relaxed);
        } else if LEFT.load(Relaxed) != 0 && crate::cardzones::folder().is_some() {
            NOW.store(true, Relaxed);
        }
        return;
    }
    add(0, 'F', |_| {});
    if LEFT.fetch_sub(1, Relaxed) > 1 {
        return;
    }
    NOW.store(false, Relaxed);
    let text = std::mem::take(&mut *TEXT.lock().unwrap_or_else(|e| e.into_inner()));
    static WRITTEN: AtomicU32 = AtomicU32::new(0);
    let Some(folder) = crate::cardzones::folder() else { return };
    let file = folder.join(format!("waits-{}.txt", WRITTEN.fetch_add(1, Relaxed)));
    let _ = std::thread::Builder::new().name("larp-waits".into()).spawn(move || match std::fs::write(&file, text) {
        Ok(()) => tracing::info!("the waits of {FRAMES} frames are in {}", file.display()),
        Err(e) => tracing::warn!("the waits of some frames could not be written to {}: {e}", file.display()),
    });
}
