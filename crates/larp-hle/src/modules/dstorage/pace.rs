//! TENSOR: how the title's reads keep up with its scenes: a line in the log
//! every ten seconds while a scene or a script films
//! (`crate::vehicle::is_scene`), in any build.
//!
//! The title hands its reads over in batches and sees a batch only once its
//! last read is in place, so what counts is how long a batch takes; and the
//! time from there to its next one is the title's own.
//!
//! `LARP_DSTORAGE_SCENES=0`: no lines, and nothing is counted.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use super::{Request, crew};

/// The time from line to line.
const EVERY: Duration = Duration::from_secs(10);

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_DSTORAGE_SCENES").map_or(true, |v| v.trim() != "0"))
}

/// Times by quarters of a doubling, in microseconds, and the longest.
struct Times {
    counts: [AtomicU64; Times::STEPS],
    longest: AtomicU64,
}

impl Times {
    const STEPS: usize = 112;

    const fn new() -> Times {
        Times { counts: [const { AtomicU64::new(0) }; Times::STEPS], longest: AtomicU64::new(0) }
    }

    fn add(&self, time: Duration) {
        let us = time.as_micros().clamp(1, 1 << 27) as u64;
        let step = ((us as f64).log2() * 4.0) as usize;
        self.counts[step.min(Self::STEPS - 1)].fetch_add(1, Relaxed);
        self.longest.fetch_max(us, Relaxed);
    }

    /// Since the last call: how many, the middle one (to a tenth or so) and
    /// the longest, in milliseconds.
    fn take(&self) -> (u64, f64, f64) {
        let counts = self.counts.each_ref().map(|n| n.swap(0, Relaxed));
        let longest = self.longest.swap(0, Relaxed) as f64 / 1e3;
        let all: u64 = counts.iter().sum();
        let mut before = 0;
        let middle = counts.iter().position(|&n| {
            before += n;
            before * 2 >= all
        });
        let ms = |step: usize| ((step as f64 + 0.5) / 4.0).exp2() / 1e3;
        (all, if all == 0 { 0.0 } else { middle.map_or(0.0, ms).min(longest) }, longest)
    }
}

/// From a read's submission until its bytes are in place, from a batch's
/// until the title may see it, and from there to its next submission.
static READS: Times = Times::new();
static BATCHES: Times = Times::new();
static BETWEEN: Times = Times::new();
static SHARED: AtomicU64 = AtomicU64::new(0);
static FILES: AtomicU64 = AtomicU64::new(0);
static UNPACKED: AtomicU64 = AtomicU64::new(0);
static QUEUE: AtomicU64 = AtomicU64::new(0);
/// A scene was on when the title submitted, since the last line.
static SCENE: AtomicBool = AtomicBool::new(false);
static SINCE: Mutex<Option<Instant>> = Mutex::new(None);
/// When the title could see its last batch, until it submits another.
static SEEN: Mutex<Option<Instant>> = Mutex::new(None);

/// The title submits, and `waiting` reads wait for a reader now.
pub(super) fn submitted(waiting: usize) {
    if !on() {
        return;
    }
    QUEUE.fetch_max(waiting as u64, Relaxed);
    if let Some(seen) = SEEN.lock().unwrap_or_else(|e| e.into_inner()).take() {
        BETWEEN.add(seen.elapsed());
    }
    if crate::vehicle::is_scene() {
        SCENE.store(true, Relaxed);
    }
}

/// The title may see the batch it submitted at `submitted`.
pub(super) fn batch(submitted: Instant) {
    if on() {
        BATCHES.add(submitted.elapsed());
        *SEEN.lock().unwrap_or_else(|e| e.into_inner()) = Some(Instant::now());
    }
}

/// A reader has run `request`, submitted at `submitted`; `shared`: one of
/// several that were read at once ([`super::ahead`]).
pub(super) fn finished(request: &Request, shared: bool, submitted: Instant) {
    if !on() {
        return;
    }
    READS.add(submitted.elapsed());
    SHARED.fetch_add(u64::from(shared), Relaxed);
    FILES.fetch_add(u64::from(request.source_size), Relaxed);
    UNPACKED.fetch_add(u64::from(request.destination_size), Relaxed);
    let Ok(mut since) = SINCE.try_lock() else { return };
    let now = Instant::now();
    let passed = now.duration_since(*since.get_or_insert(now));
    if passed < EVERY {
        return;
    }
    *since = Some(now);
    drop(since);
    let line = line(passed);
    if SCENE.swap(false, Relaxed) {
        tracing::info!("{line}");
    }
}

/// The line for the time since the last one, from where all counts begin
/// anew.
pub(super) fn line(passed: Duration) -> String {
    let (reads, middle, longest) = READS.take();
    let (batches, batch, longest_batch) = BATCHES.take();
    let (_, between, longest_between) = BETWEEN.take();
    let mb = |bytes: &AtomicU64| bytes.swap(0, Relaxed) as f64 / 1e6;
    format!(
        "storage in a scene, last {:.0} s: {reads} reads ({} beside another), {middle:.0} ms in the middle and {longest:.0} at \
         worst from their submission; {batches} batches, {batch:.0} ms in the middle and {longest_batch:.0} at worst, and from one to the \
         next the title takes {between:.0} and {longest_between:.0}; {:.0} MB of files, {:.0} MB unpacked; longest queue \
         {}, {} at work now",
        passed.as_secs_f64(),
        SHARED.swap(0, Relaxed),
        mb(&FILES),
        mb(&UNPACKED),
        QUEUE.swap(0, Relaxed),
        crew::may_work(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_middle_and_the_longest_of_the_times_are_told() {
        let times = Times::new();
        assert_eq!(times.take(), (0, 0.0, 0.0));
        for ms in [1, 2, 40, 41, 300] {
            times.add(Duration::from_millis(ms));
        }
        let (all, middle, longest) = times.take();
        assert_eq!((all, longest), (5, 300.0));
        assert!((34.0..=48.0).contains(&middle), "{middle}");
        assert_eq!(times.take().0, 0);
        // Neither a time of nothing nor one of hours is lost.
        times.add(Duration::ZERO);
        times.add(Duration::from_secs(10_000));
        assert_eq!(times.take().0, 2);
    }
}
