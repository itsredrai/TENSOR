//! TENSOR: `LARP_BURY_BEHIND` (on by default, [`crate::live::Live`]): what no
//! submission uses any more is let go of by a thread nobody waits for.
//!
//! A host object the layer lets go of while the card may still use it waits
//! ([`Waiting`]) for the submission that was the newest at that moment
//! ([`super::retire`]; what the sweep lets go of waits 64 submissions longer,
//! [`super::sweepfree`]). When that submission has finished, the thread that
//! landed it let the object go itself ([`super::bury`]): the relay. It does so
//! after it has woken whoever waits for the card, but it is one thread, and the
//! next flight lands only once the drops are done: the title's memory, its
//! fences and its waiters stand behind them. In the town (a trace, GTX 1650,
//! i5-10400F, 56.6 ms a frame; the samples whose stack is known) `bury` was
//! 0.57 of the 1.02 ms a frame the relay spent landing flights. A map that is
//! closed or a part of the city that is left behind lets go of hundreds of
//! resources at once, and the driver takes back each one's memory inside the
//! release.
//!
//! `bury_speed` below: finding what is due among 3,000 waiting objects costs a
//! landing 58 us split in two and 8 us from the front (unoptimised build).
//!
//! **The rule of when stays as it was**: an object leaves [`Waiting`] only when
//! `FINISHED` has reached its number, on the same call as before. Only who runs
//! its drop changes. Nothing waits for a drop: a settle is for title memory, a
//! fence, a value or the count of lists in the air, and the drops already ran
//! after its waiters were woken. A submission that is waited for (a present that
//! is read back) still lets go of its own before it returns.
//!
//! The thread has the relay's own priority. A release takes the driver's locks
//! and that of the allocator of placed resources, and a thread that is making a
//! texture must not wait for one that holds them and gets no processor.
//!
//! No more than [`MOST`] objects wait for the thread. Past that whoever lands
//! flights lets go of its own, as before: memory never comes back slower than
//! the relay alone gave it back.
//!
//! `LARP_OPT_RELEASE_HELD=1` (opt-in) hands resources to a reaper of its own
//! (`crate::renderopt::reap`); this thread then only passes them on.

use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Condvar, Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::Instant;

use super::Retired;

static BEHIND: crate::live::Live = crate::live::Live::new("LARP_BURY_BEHIND", true);

/// The most objects given to the thread and not let go of yet.
const MOST: usize = 16_384;

/// Objects that wait for a submission each, those of the earliest in front.
///
/// Taking the ones that are due moves nothing else. (It was a vector split in
/// two at every landing: every object still waiting was moved, into a vector
/// grown anew.)
pub(super) struct Waiting<T> {
    objects: VecDeque<(u64, T)>,
}

/// The room [`Waiting`] keeps once a burst has gone through it.
const KEPT_ROOM: usize = 8192;

impl<T> Waiting<T> {
    pub(super) const fn new() -> Self {
        Waiting { objects: VecDeque::new() }
    }

    /// `object` waits for submission `number`. The caller reads the number under
    /// the lock this lies behind, so it never falls from one call to the next.
    /// (One that did waits as long as the object before it: longer, never
    /// shorter.)
    pub(super) fn put(&mut self, number: u64, object: T) {
        let number = self.objects.back().map_or(number, |&(last, _)| number.max(last));
        self.objects.push_back((number, object));
    }

    /// Takes those whose submission is `finished` or one before it, in the order
    /// they came.
    pub(super) fn due(&mut self, finished: u64) -> Vec<T> {
        let n = self.objects.partition_point(|&(number, _)| number <= finished);
        let due = self.objects.drain(..n).map(|(_, object)| object).collect();
        if self.objects.capacity() > 4 * KEPT_ROOM && self.objects.len() < KEPT_ROOM {
            self.objects.shrink_to(KEPT_ROOM);
        }
        due
    }
}

/// What was given to the thread.
struct Yard<T> {
    waiting: Vec<T>,
    /// Since when the first of them waits.
    since: Option<Instant>,
    /// Those waiting and those the thread is letting go of now.
    count: usize,
}

impl<T> Yard<T> {
    const fn new() -> Self {
        Yard { waiting: Vec::new(), since: None, count: 0 }
    }

    /// Takes `objects`, unless more than `most` would then not be let go of yet:
    /// the caller gets them back.
    fn give(&mut self, mut objects: Vec<T>, most: usize) -> Option<Vec<T>> {
        if self.count + objects.len() > most {
            return Some(objects);
        }
        self.count += objects.len();
        if self.waiting.is_empty() {
            self.waiting = objects;
            self.since = Some(Instant::now());
        } else {
            self.waiting.append(&mut objects);
        }
        None
    }

    /// All that waits, with the moment the first was given. They count as not
    /// let go of until [`Yard::gone`].
    fn take(&mut self) -> Option<(Vec<T>, Instant)> {
        let since = self.since.take()?;
        Some((std::mem::take(&mut self.waiting), since))
    }

    fn gone(&mut self, n: usize) {
        self.count -= n;
    }
}

static YARD: Mutex<Yard<Retired>> = Mutex::new(Yard::new());
static WAKE: Condvar = Condvar::new();

/// Since the last line ([`line`]): objects given to the thread, the most of
/// them not let go of at once, the longest from giving to gone (microseconds),
/// objects the caller kept because the yard was full.
static COUNTS: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];

fn yard() -> MutexGuard<'static, Yard<Retired>> {
    YARD.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Whether the thread is there, started at the first ask.
fn running() -> bool {
    static STARTED: OnceLock<bool> = OnceLock::new();
    *STARTED.get_or_init(|| {
        std::thread::Builder::new()
            .name("larp-bury".into())
            .spawn(worker)
            .inspect_err(|e| tracing::warn!(error = %e, "no thread to let go of host objects: whoever lands flights does"))
            .is_ok()
    })
}

/// Gives `objects`, whose submissions have finished, to the thread. Those it
/// does not take come back for the caller to let go of: with the switch off,
/// without the thread, or with [`MOST`] waiting already.
pub(super) fn give(objects: Vec<Retired>) -> Option<Vec<Retired>> {
    if objects.is_empty() {
        return None;
    }
    if !BEHIND.on() || !running() {
        return Some(objects);
    }
    let n = objects.len() as u64;
    let (back, count) = {
        let mut yard = yard();
        (yard.give(objects, MOST), yard.count as u64)
    };
    if back.is_some() {
        COUNTS[3].fetch_add(n, Relaxed);
    } else {
        COUNTS[0].fetch_add(n, Relaxed);
        COUNTS[1].fetch_max(count, Relaxed);
        WAKE.notify_one();
    }
    back
}

/// The thread. It never ends; the process ends it.
fn worker() {
    use windows::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_ABOVE_NORMAL};
    // SAFETY: sets the priority of this thread only.
    unsafe {
        let _ = SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
    }
    loop {
        let (objects, since) = {
            let mut yard = yard();
            loop {
                if let Some(all) = yard.take() {
                    break all;
                }
                yard = WAKE.wait(yard).unwrap_or_else(PoisonError::into_inner);
            }
        };
        let n = objects.len();
        super::let_go(objects);
        yard().gone(n);
        COUNTS[2].fetch_max(since.elapsed().as_micros() as u64, Relaxed);
    }
}

/// For the frame-rate line, per frame since the last one.
pub(super) fn line(frames: f64) {
    let [given, most, longest, kept] = COUNTS.each_ref().map(|c| c.swap(0, Relaxed));
    if given + kept == 0 {
        return;
    }
    tracing::debug!(
        "host objects let go of behind the landings (LARP_BURY_BEHIND): {:.1} a frame, at most {most} at once, {:.2} ms the \
         longest from a landing to the last one gone; {:.1} a frame by whoever landed them, the thread having too many",
        given as f64 / frames,
        longest as f64 / 1e3,
        kept as f64 / frames,
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_object_leaves_only_once_its_submission_has_finished() {
        let mut waiting = Waiting::new();
        for (number, object) in [(3, 'a'), (3, 'b'), (5, 'c'), (9, 'd')] {
            waiting.put(number, object);
        }
        assert!(waiting.due(2).is_empty());
        assert_eq!(waiting.due(3), ['a', 'b']);
        assert!(waiting.due(4).is_empty(), "each is given out once");
        assert_eq!(waiting.due(8), ['c']);
        waiting.put(9, 'e');
        assert_eq!(waiting.due(u64::MAX), ['d', 'e']);
        assert!(waiting.due(u64::MAX).is_empty());
    }

    #[test]
    fn a_number_that_falls_waits_longer_and_never_shorter() {
        let mut waiting = Waiting::new();
        waiting.put(7, 'a');
        waiting.put(6, 'b');
        waiting.put(8, 'c');
        assert!(waiting.due(6).is_empty());
        assert_eq!(waiting.due(7), ['a', 'b']);
        assert_eq!(waiting.due(8), ['c']);
    }

    /// The old way: a vector split in two at every landing.
    fn split(waiting: &mut Vec<(u64, Box<u64>)>, finished: u64) -> Vec<(u64, Box<u64>)> {
        let (due, kept) = std::mem::take(waiting).into_iter().partition(|(at, _)| *at <= finished);
        *waiting = kept;
        due
    }

    #[test]
    fn the_same_objects_leave_at_the_same_landings_as_before() {
        let (mut old, mut new) = (Vec::new(), Waiting::new());
        let (mut number, mut finished, mut seed) = (1u64, 0u64, 7u64);
        for object in 0..20_000u64 {
            seed = seed.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
            match seed >> 60 {
                0 => number += 1,
                1 if finished < number => {
                    finished += 1 + (seed >> 32) % (number - finished);
                    let then: Vec<u64> = split(&mut old, finished).into_iter().map(|(_, object)| *object).collect();
                    let now: Vec<u64> = new.due(finished).into_iter().map(|object: Box<u64>| *object).collect();
                    assert_eq!(then, now);
                }
                _ => {
                    old.push((number, Box::new(object)));
                    new.put(number, Box::new(object));
                }
            }
        }
        assert_eq!(split(&mut old, u64::MAX).len(), new.due(u64::MAX).len());
    }

    #[test]
    fn the_yard_counts_what_is_in_hand_and_refuses_past_its_most() {
        let mut yard = Yard::new();
        assert!(yard.take().is_none());
        assert!(yard.give(vec![1, 2, 3], 5).is_none());
        assert!(yard.give(vec![4], 5).is_none());
        let (all, _) = yard.take().expect("four wait");
        assert_eq!(all, [1, 2, 3, 4]);
        // In hand they still count.
        assert_eq!(yard.give(vec![5, 6], 5), Some(vec![5, 6]));
        assert!(yard.give(vec![5], 5).is_none());
        yard.gone(4);
        assert!(yard.give(vec![6, 7, 8, 9], 5).is_none());
        assert_eq!(yard.give(vec![10], 5), Some(vec![10]));
        assert_eq!(yard.take().map(|(all, _)| all), Some(vec![5, 6, 7, 8, 9]));
        assert!(yard.take().is_none());
    }

    /// `cargo test -p larp-gpu --release bury_speed -- --ignored --nocapture`:
    /// one landing with some 3,000 objects waiting, 300 of them due.
    #[test]
    #[ignore = "a measurement"]
    fn bury_speed() {
        const LANDINGS: u64 = 4000;
        const EACH: u64 = 300;
        const AIR: u64 = 10;
        let mut old: Vec<(u64, Box<u64>)> = Vec::new();
        let mut new: Waiting<Box<u64>> = Waiting::new();
        let mut took = [std::time::Duration::ZERO; 2];
        for number in 1..=LANDINGS {
            for object in 0..EACH {
                old.push((number, Box::new(object)));
                new.put(number, Box::new(object));
            }
            let finished = number.saturating_sub(AIR);
            let at = Instant::now();
            let due = std::hint::black_box(split(&mut old, finished));
            took[0] += at.elapsed();
            drop(due);
            let at = Instant::now();
            let due = std::hint::black_box(new.due(finished));
            took[1] += at.elapsed();
            drop(due);
        }
        let us = |k: usize| took[k].as_secs_f64() * 1e6 / LANDINGS as f64;
        println!("taking what is due, a landing: {:.2} us split in two, {:.2} us from the front", us(0), us(1));
    }
}
