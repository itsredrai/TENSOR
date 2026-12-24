//! TENSOR: a read that has waited long is run above normal priority, one at a
//! time.
//!
//! The readers run at normal priority, where the title's eight recording
//! threads are; its render thread, its jobs and the layer's translators run
//! above it. While the processor is full a reader stands ready without a core
//! for longer than it runs: in a recording of seven seconds with bursts of
//! texture levels the four ran for 1,260 ms and stood ready for 1,458, 32
//! times for more than 5 ms and up to 25 at a stretch. The levels of a burst
//! come later by that, and what is ahead of a car is drawn from the coarse
//! ones until then.
//!
//! So a read that waited [`LATE`] since the title submitted it ([`LATE_HIGH`]
//! in one of the two high classes) is run and landed above normal priority.
//! One reader at a time: a burst takes no more than one of the processor's
//! threads from those that record the frame. The audio's threads are above
//! either. A read that a reader takes sooner changes nothing.
//!
//! What to expect of it is little, and measured in a replay of that recording
//! only: with the busiest reader raised all the time the reads of a burst
//! were done 55 to 70 ms sooner (+- 35), about a frame, and its 25 frames
//! took 0.5 ms more each (+- 0.2); with another one raised neither stood out
//! of the noise. It bounds what a read waits where more of them come than in
//! that recording: VODKA's notes tell of fast drives that starved the storage.
//! (A read is late by its place in the queue as well: past the first
//! [`LATE`] of a burst nearly every one is, whether its reader found a core
//! or not, so that one reader is raised for about as long as the burst goes
//! on, as in that replay.)
//!
//! So it is off until a measurement in the world finds it worth its half a
//! millisecond of a burst's frames.
//!
//! After VODKA 0.7.6 ("urgent DirectStorage reader boost", @Elijah-J, #2619)
//! and its starvation fix of 0.7.4 (larpcity/larp #6659, #6758). There the
//! first of the readers alone may be raised, for the reading and decoding;
//! here it is whichever takes a late read, until the read's bytes are of use
//! to the title. As there, not on a processor with more than twelve threads
//! or with efficiency cores (the readers have those for themselves).
//!
//! `LARP_STORAGE_LATE=1` turns it on; without, the readers stay at normal
//! priority. The census says how long reads take from their submission, how
//! many were late and how many of those were raised ([`super::census`]).

use std::marker::PhantomData;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Duration;

use larp_gpu::live::Live;
use windows_sys::Win32::System::Threading::{
    GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_ABOVE_NORMAL, THREAD_PRIORITY_NORMAL,
};

static ON: Live = Live::new("LARP_STORAGE_LATE", false);

/// How long a read waits for a reader until it is late.
const LATE: Duration = Duration::from_millis(25);
/// The same for the classes High and Realtime.
const LATE_HIGH: Duration = Duration::from_millis(8);
/// The most hardware threads of a processor whose readers need this.
const THREADS: usize = 12;

/// Late reads, and those of them that were raised, since the census asked.
static COUNTS: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];

fn late(class: usize, waited: Duration) -> bool {
    waited >= if class >= 2 { LATE_HIGH } else { LATE }
}

/// Whether this processor is one of those this is for.
fn small() -> bool {
    static SMALL: OnceLock<bool> = OnceLock::new();
    *SMALL.get_or_init(|| {
        std::thread::available_parallelism().map_or(4, |n| n.get()) <= THREADS
            && crate::modules::placement::background_ecores_count() == 0
    })
}

/// While it lives, the reader that holds it runs above normal priority (not
/// `Send`: the priority is the thread's).
pub(super) struct Raised {
    taken: &'static AtomicBool,
    here: PhantomData<*const ()>,
}

impl Raised {
    /// Raises the calling reader, unless another is raised.
    fn take(taken: &'static AtomicBool) -> Option<Raised> {
        if taken.swap(true, Ordering::Acquire) {
            return None;
        }
        set_priority(THREAD_PRIORITY_ABOVE_NORMAL);
        Some(Raised { taken, here: PhantomData })
    }
}

impl Drop for Raised {
    fn drop(&mut self) {
        set_priority(THREAD_PRIORITY_NORMAL);
        self.taken.store(false, Ordering::Release);
    }
}

fn set_priority(priority: i32) {
    // SAFETY: the calling thread's pseudo-handle; a failure leaves it as it is.
    unsafe {
        SetThreadPriority(GetCurrentThread(), priority);
    }
}

/// On a reader, about to run a read of `class` that `waited` since the title
/// submitted it: raises it if the read is late. (Turned off meanwhile, the
/// reader goes back at the end of its read.)
pub(super) fn raise(class: usize, waited: Duration) -> Option<Raised> {
    static TAKEN: AtomicBool = AtomicBool::new(false);
    if !late(class, waited) {
        return None;
    }
    COUNTS[0].fetch_add(1, Ordering::Relaxed);
    let raised = (ON.on() && small()).then(|| Raised::take(&TAKEN)).flatten();
    if raised.is_some() {
        COUNTS[1].fetch_add(1, Ordering::Relaxed);
    }
    raised
}

/// Late reads and those raised since the last call.
pub(super) fn counts() -> [u64; 2] {
    COUNTS.each_ref().map(|n| n.swap(0, Ordering::Relaxed))
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows_sys::Win32::System::Threading::GetThreadPriority;

    #[test]
    fn a_read_is_late_by_its_class() {
        let ms = Duration::from_millis;
        for class in 0..2 {
            assert!(!late(class, ms(24)) && late(class, ms(25)), "{class}");
        }
        for class in 2..4 {
            assert!(!late(class, ms(7)) && late(class, ms(8)), "{class}");
        }
        assert!(raise(3, ms(1)).is_none());
    }

    #[test]
    fn one_reader_is_raised_at_a_time_and_goes_back() {
        static TAKEN: AtomicBool = AtomicBool::new(false);
        // SAFETY: the calling thread's pseudo-handle.
        let priority = || unsafe { GetThreadPriority(GetCurrentThread()) };
        let reader = || {
            let first = Raised::take(&TAKEN).expect("none is raised");
            assert_eq!(priority(), THREAD_PRIORITY_ABOVE_NORMAL);
            let other = || {
                assert!(Raised::take(&TAKEN).is_none());
                assert_eq!(priority(), THREAD_PRIORITY_NORMAL);
            };
            std::thread::scope(|scope| scope.spawn(other).join().expect("the other reader"));
            // (The one refused has not let the other one's go.)
            assert!(TAKEN.load(Ordering::Relaxed));
            drop(first);
            assert_eq!(priority(), THREAD_PRIORITY_NORMAL);
            assert!(Raised::take(&TAKEN).is_some());
        };
        std::thread::scope(|scope| scope.spawn(reader).join().expect("the reader"));
        assert!(!TAKEN.load(Ordering::Relaxed));
    }

    #[test]
    fn a_read_that_fails_badly_lowers_its_reader() {
        static TAKEN: AtomicBool = AtomicBool::new(false);
        let failed = std::thread::spawn(|| {
            let _raised = Raised::take(&TAKEN).expect("none is raised");
            std::panic::resume_unwind(Box::new(()));
        })
        .join();
        assert!(failed.is_err() && !TAKEN.load(Ordering::Relaxed));
    }
}
