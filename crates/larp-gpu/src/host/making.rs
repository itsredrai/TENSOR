//! TENSOR: what is made on the host device in a frame, for the line of a long one ([`super::Meter`]).
//!
//! On a card past its budget the system makes room for each new object first: 5 to 48 ms where one takes 0.06 to
//! 0.6. Of 295 long frames of one session 88 had more than 40 ms of it, on whatever threads, and a sum did not say
//! of what: so objects are counted by kind ([`MakingOf`]), the longest is named, and one whose making is not over
//! when the frame ends is told as such ([`under_way`]). A creation of 0.6 s was in the line of the frame after.
//!
//! Atomics only: threads that make things never wait for each other here.

use std::fmt::Write;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

/// What is being made.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(usize)]
pub(crate) enum MakingOf {
    /// A streamed texture, with the heap it lies in where there was no room for it (`crate::texheap`).
    Streamed = 0,
    /// A texture object of the title's, its render targets among them.
    Object,
    /// A buffer in a heap that is there, or without memory yet.
    Buffer,
    /// A buffer with memory of its own: a call into the kernel each.
    OwnBuffer,
    /// A buffer that a list's copy goes through ([`super::HostList::through`]); counted as one of the two above too.
    Through,
    /// A small heap for geometry and ray tracing (`crate::heaps` `CardTilesFixed`).
    GeometryHeap,
    /// Another heap in the card's memory.
    CardHeap,
    /// A heap in the PC's memory for what the CPU sends the card (`crate::heaps` `Upload`).
    UploadHeap,
    /// Another heap in the PC's memory.
    PcHeap,
}

const KINDS: usize = 9;
/// Each with its name in the line.
const ALL: [(MakingOf, &str); KINDS] = [
    (MakingOf::Streamed, "streamed"),
    (MakingOf::Object, "object"),
    (MakingOf::Buffer, "buffer"),
    (MakingOf::OwnBuffer, "own_buffer"),
    (MakingOf::Through, "through"),
    (MakingOf::GeometryHeap, "geometry_heap"),
    (MakingOf::CardHeap, "card_heap"),
    (MakingOf::UploadHeap, "upload_heap"),
    (MakingOf::PcHeap, "pc_heap"),
];

/// Microseconds and a kind in one word, never 0; the word of the more microseconds is the larger.
fn marked(us: u64, what: MakingOf) -> u64 {
    (us << 4) | (what as u64 + 1)
}

/// [`marked`] back; none of 0.
fn unmarked(mark: u64) -> Option<(u64, MakingOf)> {
    let at = (mark & 15).checked_sub(1)?;
    Some((mark >> 4, ALL.get(at as usize)?.0))
}

/// When each of the makings under way began, with its kind ([`marked`]); 0: a free place. (More than there are
/// places for at once are counted all the same when they end.)
struct Open([AtomicU64; 32]);

impl Open {
    const fn new() -> Open {
        Open([const { AtomicU64::new(0) }; 32])
    }

    fn enter(&self, began: u64, what: MakingOf) -> Option<usize> {
        let mark = marked(began, what);
        self.0.iter().position(|place| place.load(Relaxed) == 0 && place.compare_exchange(0, mark, Relaxed, Relaxed).is_ok())
    }

    fn leave(&self, place: Option<usize>) {
        if let Some(place) = place {
            self.0[place].store(0, Relaxed);
        }
    }

    /// When the oldest began, and its kind.
    fn oldest(&self) -> Option<(u64, MakingOf)> {
        self.0.iter().map(|place| place.load(Relaxed)).filter(|&mark| mark != 0).min().and_then(unmarked)
    }
}

static OPEN: Open = Open::new();
/// Since the last [`take`], by kind: how many, and their microseconds; and the longest one ([`marked`]).
static MADE: [[AtomicU64; 2]; KINDS] = [const { [const { AtomicU64::new(0) }; 2] }; KINDS];
static LONGEST: AtomicU64 = AtomicU64::new(0);

/// Lives while a host texture, buffer or heap is made.
pub(crate) struct Making {
    began: u64,
    what: MakingOf,
    place: Option<usize>,
}

impl Making {
    /// A buffer is made that takes no memory of its own.
    #[inline]
    pub(crate) fn begin() -> Making {
        Making::of(MakingOf::Buffer)
    }

    #[inline]
    pub(crate) fn of(what: MakingOf) -> Making {
        let began = super::now_us();
        Making { began, what, place: OPEN.enter(began, what) }
    }
}

impl Drop for Making {
    fn drop(&mut self) {
        let us = super::now_us().saturating_sub(self.began);
        let [count, sum] = &MADE[self.what as usize];
        count.fetch_add(1, Relaxed);
        sum.fetch_add(us, Relaxed);
        LONGEST.fetch_max(marked(us, self.what), Relaxed);
        OPEN.leave(self.place);
    }
}

/// The oldest making that is not over: for how many microseconds it has gone on, and of what.
pub(super) fn under_way() -> Option<(u64, MakingOf)> {
    OPEN.oldest().map(|(began, what)| (super::now_us().saturating_sub(began), what))
}

/// What ended since the last [`take`].
pub(super) struct Made {
    by: [[u64; 2]; KINDS],
    pub(super) longest: Option<(u64, MakingOf)>,
}

pub(super) fn take() -> Made {
    Made {
        by: MADE.each_ref().map(|kind| kind.each_ref().map(|n| n.swap(0, Relaxed))),
        longest: unmarked(LONGEST.swap(0, Relaxed)),
    }
}

impl Made {
    pub(super) fn count(&self) -> u64 {
        self.by.iter().map(|[count, _]| count).sum()
    }

    /// Of all threads together, and a heap made for an object counts in both, as a buffer to copy through does.
    pub(super) fn us(&self) -> u64 {
        self.by.iter().map(|[_, us]| us).sum()
    }

    /// Those there are any of, as `streamed=12/340.5`: how many, and their milliseconds.
    pub(super) fn kinds(&self) -> String {
        let mut told = String::new();
        for ((_, name), [count, us]) in ALL.iter().zip(self.by).filter(|(_, [count, _])| *count != 0) {
            let apart = if told.is_empty() { "" } else { " " };
            let _ = write!(told, "{apart}{name}={count}/{:.1}", us as f64 / 1e3);
        }
        told
    }
}

pub(super) fn ms(of: Option<(u64, MakingOf)>) -> f64 {
    of.map_or(0.0, |(us, _)| us as f64 / 1e3)
}

pub(super) fn name(of: Option<(u64, MakingOf)>) -> &'static str {
    of.map_or("none", |(_, what)| ALL[what as usize].1)
}

/// How many lines of long frames are said in [`WINDOW_MS`]; the rest are counted and told together.
const LINES: u32 = 5;
const WINDOW_MS: u64 = 5_000;

/// Which of the lines of long frames are said. `N`: the parts of a frame.
pub(super) struct HitchLines<const N: usize> {
    /// When the first line of the window was said.
    from: Option<u64>,
    said: u32,
    left: Option<LeftOut<N>>,
}

/// The lines not said: how many, their frames' microseconds together, and the longest frame with its parts.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct LeftOut<const N: usize> {
    pub(super) lines: u32,
    pub(super) us: u64,
    pub(super) worst_us: u64,
    pub(super) parts: [u64; N],
}

impl<const N: usize> HitchLines<N> {
    pub(super) const fn new() -> Self {
        HitchLines { from: None, said: 0, left: None }
    }

    fn ended(&self, now: u64) -> bool {
        self.from.is_none_or(|from| now.saturating_sub(from) >= WINDOW_MS)
    }

    /// Asked at every frame: what was left out in a window that is over, once.
    pub(super) fn over(&mut self, now: u64) -> Option<LeftOut<N>> {
        if self.left.is_none() || !self.ended(now) {
            return None;
        }
        self.from = None;
        self.left.take()
    }

    /// Whether the line of a frame of `us` microseconds is said now.
    pub(super) fn say(&mut self, now: u64, us: u64, parts: &[u64; N]) -> bool {
        if self.ended(now) {
            (self.from, self.said) = (Some(now), 0);
        }
        if self.said < LINES {
            self.said += 1;
            return true;
        }
        let left = self.left.get_or_insert(LeftOut { lines: 0, us: 0, worst_us: 0, parts: *parts });
        left.lines += 1;
        left.us += us;
        if us > left.worst_us {
            (left.worst_us, left.parts) = (us, *parts);
        }
        false
    }
}

/// What the whole PC did so far: the time its processors stood idle, in units of 100 ns, and the pages of memory read
/// back from the disk, and in how many reads (a file read through the system's cache counts too, a megabyte a read).
/// One query of a microsecond or some more a frame; `GetSystemTimes` takes 0.4 ms for the idle time alone (an
/// i5-10400F), and says the same to a tenth of a core.
#[derive(Clone, Copy)]
pub(super) struct Pc {
    at: std::time::Instant,
    idle: u64,
    pages: u32,
    reads: u32,
}

impl Pc {
    pub(super) fn now() -> Option<Pc> {
        #[link(name = "ntdll", kind = "raw-dylib")]
        unsafe extern "system" {
            fn NtQuerySystemInformation(class: u32, info: *mut std::ffi::c_void, len: u32, told: *mut u32) -> i32;
        }
        const SYSTEM_PERFORMANCE_INFORMATION: u32 = 2;
        /// Its beginning, and room for the rest of it.
        #[repr(C)]
        struct Performance {
            idle: u64,
            _transfers: [u64; 3],
            _before: [u32; 12],
            pages_read: u32,
            page_reads: u32,
            _rest: [u32; 106],
        }
        let mut p = Performance { idle: 0, _transfers: [0; 3], _before: [0; 12], pages_read: 0, page_reads: 0, _rest: [0; 106] };
        let mut told = 0;
        // SAFETY: a plain query that fills no more than the length given.
        let status = unsafe {
            NtQuerySystemInformation(SYSTEM_PERFORMANCE_INFORMATION, (&raw mut p).cast(), size_of::<Performance>() as u32, &mut told)
        };
        (status >= 0).then(|| Pc { at: std::time::Instant::now(), idle: p.idle, pages: p.pages_read, reads: p.page_reads })
    }

    /// From `before` to `now`: how many cores stood idle, and as many reads and megabytes of pages as fall on a time
    /// of `over`, so that a frame can be held against the time before it.
    pub(super) fn line(now: Option<Pc>, before: Option<Pc>, over: std::time::Duration) -> String {
        let (Some(now), Some(before)) = (now, before) else { return String::new() };
        let wall = (now.at - before.at).as_secs_f64().max(1e-6);
        let share = |now: u32, before: u32| f64::from(now.wrapping_sub(before)) * over.as_secs_f64() / wall;
        format!(
            "idle_cores={:.1} page_reads={:.0} page_mb={:.1}",
            now.idle.saturating_sub(before.idle) as f64 / 1e7 / wall,
            share(now.reads, before.reads),
            share(now.pages, before.pages) / 256.0
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn idle_cores_and_page_reads_are_told_over_the_time_between() {
        let (at, ms) = (std::time::Instant::now(), std::time::Duration::from_millis);
        let before = Pc { at, idle: 90_000_000, pages: u32::MAX, reads: 1_000 };
        let now = Pc { at: at + ms(100), idle: 91_200_000, pages: 1_279, reads: 1_160 };
        assert_eq!(Pc::line(Some(now), Some(before), ms(100)), "idle_cores=1.2 page_reads=160 page_mb=5.0");
        // As much as falls on half of that time.
        assert_eq!(Pc::line(Some(now), Some(before), ms(50)), "idle_cores=1.2 page_reads=80 page_mb=2.5");
        assert_eq!(Pc::line(Some(now), None, ms(50)), "");
        let (one, other) = (Pc::now().unwrap(), Pc::now().unwrap());
        assert!(one.idle > 0 && other.idle >= one.idle && one.reads > 0 && one.pages >= one.reads);
    }

    #[test]
    fn a_mark_holds_the_time_and_the_kind() {
        for (at, &(what, name)) in ALL.iter().enumerate() {
            assert_eq!(what as usize, at, "{name}");
            assert_eq!(unmarked(marked(0, what)), Some((0, what)));
            assert_eq!(unmarked(marked(1_007_000, what)), Some((1_007_000, what)));
        }
        assert_eq!(unmarked(0), None);
        // The longer one is the larger whatever the kinds.
        assert!(marked(41, MakingOf::Streamed) > marked(40, MakingOf::PcHeap));
    }

    #[test]
    fn the_oldest_making_under_way_is_told() {
        let open = Open::new();
        assert_eq!(open.oldest(), None);
        let first = open.enter(100, MakingOf::GeometryHeap);
        let second = open.enter(90, MakingOf::Streamed);
        let third = open.enter(250, MakingOf::Buffer);
        assert_eq!(open.oldest(), Some((90, MakingOf::Streamed)));
        open.leave(second);
        assert_eq!(open.oldest(), Some((100, MakingOf::GeometryHeap)));
        open.leave(first);
        open.leave(third);
        assert_eq!(open.oldest(), None);
        // More than there are places for: not told, and nothing else goes wrong.
        let places: Vec<Option<usize>> = (0..33).map(|n| open.enter(n, MakingOf::Buffer)).collect();
        assert!(places[..32].iter().all(Option::is_some) && places[32].is_none());
        places.into_iter().for_each(|place| open.leave(place));
        assert_eq!(open.oldest(), None);
    }

    #[test]
    fn the_kinds_made_are_told_with_their_time() {
        let mut made = Made { by: [[0; 2]; KINDS], longest: Some((48_250, MakingOf::GeometryHeap)) };
        assert_eq!((made.kinds().as_str(), made.count(), made.us()), ("", 0, 0));
        made.by[MakingOf::Streamed as usize] = [12, 340_500];
        made.by[MakingOf::GeometryHeap as usize] = [2, 60_000];
        assert_eq!(made.kinds(), "streamed=12/340.5 geometry_heap=2/60.0");
        assert_eq!((made.count(), made.us()), (14, 400_500));
        assert_eq!((ms(made.longest), name(made.longest)), (48.25, "geometry_heap"));
        assert_eq!((ms(None), name(None)), (0.0, "none"));
    }

    #[test]
    fn five_long_frames_are_said_and_the_rest_told_together() {
        let mut lines = HitchLines::<2>::new();
        assert!((0..5).all(|n| lines.say(1_000 + 100 * n, 100_000, &[1, 2])));
        assert!(!lines.say(1_500, 100_000, &[3, 4]));
        assert!(!lines.say(1_600, 700_000, &[5, 6]));
        assert!(!lines.say(1_700, 90_000, &[7, 8]));
        assert_eq!(lines.over(5_999), None);
        let left = LeftOut { lines: 3, us: 890_000, worst_us: 700_000, parts: [5, 6] };
        assert_eq!(lines.over(6_000), Some(left));
        assert_eq!(lines.over(6_001), None);
        // A new window, and a quiet one leaves nothing to tell.
        assert!(lines.say(6_002, 100_000, &[1, 2]));
        assert_eq!(lines.over(20_000), None);
        assert!((0..5).all(|n| lines.say(20_000 + n, 100_000, &[1, 2])) && !lines.say(20_010, 1, &[1, 2]));
    }
}
