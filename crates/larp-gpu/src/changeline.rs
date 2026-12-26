//! TENSOR: a change of the upscaler's mode in the middle of play, in one line of the log: how long it took, and where the
//! time went.
//!
//! The parts follow each other on the title's thread, but for `after_ms`:
//!
//! - `begin_ms`: from the present before the reset to the title's new sizes. The title's wait for the card, and the old
//!   targets let go of.
//! - `room_ms`: the layer's part of taking the sizes, nearly all of it `crate::room`'s.
//! - `callbacks_ms`: from there to the new pool's reservation.
//! - `pages_ms`: from there to the last page the title mapped into it, `pages` of them; `mapping_ms` of it in the layer
//!   (`larp_hle` `xmem`), the rest is the title's own.
//! - `objects_ms`: from there to the first submission: the title's objects and views, and what the first lists name.
//!   `layout_ms` of it is the pool's layout on the card (`crate::poolheap`).
//! - `first_ms`: from there to the present.
//! - `after_ms`: the frame after, which is a long one too.
//!
//! `given_back` counts the textures and buffers that were not made anew (`crate::recycle`), `made` what was, by kind, on
//! whatever threads.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::Instant;

/// The size the title draws at, once it was told one ([`draws`]): its width in the upper half.
static DRAWN: AtomicU64 = AtomicU64::new(0);

/// The title is told to draw at this size from now on.
pub(crate) fn draws(width: i32, height: i32) {
    DRAWN.store((width.max(0) as u64) << 32 | height.max(0) as u64, Relaxed);
}

/// The size drawn, `[0, 0]` where it is not known.
pub(crate) fn drawn() -> [u32; 2] {
    let drawn = DRAWN.load(Relaxed);
    [(drawn >> 32) as u32, drawn as u32]
}

/// Places in [`Change::at`]; the first is when the title came for the new sizes.
const ROOM: usize = 1;
const POOL: usize = 2;
const PAGE: usize = 3;
const SENT: usize = 4;
const PLACES: usize = 5;

struct Change {
    from: [u32; 2],
    /// When each part ended.
    at: [Option<Instant>; PLACES],
    pages: u64,
    mapping_ns: u64,
    layout_us: u64,
    given: [u64; 2],
    /// Its frame, once it is presented: its [`parts`], and what was made in it.
    frame: Option<([f64; PLACES + 1], String)>,
}

static NOW: Mutex<Option<Change>> = Mutex::new(None);
/// Whether there is one, and whether nothing was sent in it yet: for those who are called all the time.
static UNDER_WAY: AtomicBool = AtomicBool::new(false);
static UNSENT: AtomicBool = AtomicBool::new(false);

fn now() -> MutexGuard<'static, Option<Change>> {
    NOW.lock().unwrap_or_else(PoisonError::into_inner)
}

/// The title is about to take new sizes, as the layer asked it to.
pub(crate) fn begins() {
    *now() = Some(Change {
        from: drawn(),
        at: [Some(Instant::now()), None, None, None, None],
        pages: 0,
        mapping_ns: 0,
        layout_us: 0,
        given: [0; 2],
        frame: None,
    });
    UNSENT.store(true, Relaxed);
    UNDER_WAY.store(true, Relaxed);
}

fn note(what: impl FnOnce(&mut Change)) {
    if UNDER_WAY.load(Relaxed)
        && let Some(change) = &mut *now()
        && change.frame.is_none()
    {
        what(change);
    }
}

/// Room was made on the card, or none was needed.
pub(crate) fn room_made() {
    note(|change| change.at[ROOM] = Some(Instant::now()));
}

/// The title reserved its alias pool.
pub fn pool_reserved() {
    note(|change| change.at[POOL] = Some(Instant::now()));
}

/// The title mapped `pages` physical pages in a call that began at `since`.
pub fn pages_mapped(pages: usize, since: Instant) {
    note(|change| {
        let now = Instant::now();
        change.pages += pages as u64;
        change.mapping_ns += (now - since).as_nanos() as u64;
        change.at[PAGE] = Some(now);
    });
}

/// Whether a change is under way: for the callers of [`pages_mapped`].
#[inline]
pub fn under_way() -> bool {
    UNDER_WAY.load(Relaxed)
}

/// The pool's layout on the card was made, in this time.
pub(crate) fn laid_out(took: std::time::Duration) {
    note(|change| change.layout_us += took.as_micros() as u64);
}

/// An object of `bytes` was not made anew.
pub(crate) fn given_back(bytes: u64) {
    note(|change| {
        change.given[0] += 1;
        change.given[1] += bytes;
    });
}

/// A submission begins.
#[inline]
pub(crate) fn sends() {
    if UNSENT.load(Relaxed) {
        UNSENT.store(false, Relaxed);
        crate::recycle::sent();
        note(|change| change.at[SENT] = Some(Instant::now()));
    }
}

/// Milliseconds from each part's end to the next one's, a part that was not seen ending with the one before it; first and
/// last the presents.
fn parts(before: Instant, at: &[Option<Instant>; PLACES], after: Instant) -> [f64; PLACES + 1] {
    let mut last = before;
    let mut part = |end: Option<Instant>| {
        let end = end.unwrap_or(last).max(last);
        let ms = (end - last).as_secs_f64() * 1e3;
        last = end;
        ms
    };
    let mut parts = [0.0; PLACES + 1];
    for (ms, end) in parts.iter_mut().zip(at) {
        *ms = part(*end);
    }
    parts[PLACES] = part(Some(after));
    parts
}

/// A frame was presented, the one `before` it, `made` in it. Says the line at the one after the change's.
pub(crate) fn frame(presented: Instant, before: Instant, made: impl FnOnce() -> String) {
    if !UNDER_WAY.load(Relaxed) {
        return;
    }
    let mut now = now();
    let Some(change) = &mut *now else { return };
    // (Presents of the frames before the reset may come after it began.)
    if change.at[SENT].is_none() {
        return;
    }
    let Some((parts, made)) = &change.frame else {
        change.frame = Some((parts(before, &change.at, presented), made()));
        return;
    };
    let [begin, room, callbacks, pages, objects, first] = parts.map(told);
    let ([from_w, from_h], [w, h]) = (change.from, drawn());
    tracing::info!(
        ms = told(parts.iter().sum()),
        from = format_args!("{from_w}x{from_h}"),
        to = format_args!("{w}x{h}"),
        begin_ms = begin,
        room_ms = room,
        callbacks_ms = callbacks,
        pages_ms = pages,
        pages = change.pages,
        mapping_ms = told(change.mapping_ns as f64 / 1e6),
        objects_ms = objects,
        layout_ms = told(change.layout_us as f64 / 1e3),
        first_ms = first,
        after_ms = told((presented - before).as_secs_f64() * 1e3),
        given_back = change.given[0],
        given_back_mb = change.given[1] >> 20,
        made,
        "upscaler: the change of the mode took"
    );
    *now = None;
    UNDER_WAY.store(false, Relaxed);
}

/// To a tenth.
fn told(ms: f64) -> f64 {
    (ms * 10.0).round() / 10.0
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    /// The parts add up to the whole; one that was not seen takes nothing, nor does one noted out of its turn.
    #[test]
    fn the_parts_of_a_change_add_up() {
        let start = Instant::now();
        let at = |ms: u64| start + Duration::from_millis(ms);
        let whole = [Some(at(10)), Some(at(30)), Some(at(35)), Some(at(60)), Some(at(100))];
        assert_eq!(parts(start, &whole, at(150)), [10.0, 20.0, 5.0, 25.0, 40.0, 50.0]);
        let some = [Some(at(10)), Some(at(30)), None, None, Some(at(20))];
        assert_eq!(parts(start, &some, at(150)), [10.0, 20.0, 0.0, 0.0, 0.0, 120.0]);
    }
}
