//! TENSOR: what the title streams, counted in any build with
//! `LARP_DSTORAGE_COUNT=1` (off by default): one line every 30 seconds while
//! requests run. It tells a title that loads the same things again and again
//! from one that loads new ones, and workers that have much to do from
//! workers that wait for the title:
//! - the requests by kind, their destination bytes and their files' bytes;
//! - how many were made before and how long ago: the same place of the same
//!   file with the same sizes (a request with its source in the title's memory
//!   has no such name);
//! - the workers' time by stage, waiting for their turn ([`super::crew`]) and
//!   asleep for want of requests, in milliseconds a second over all of them
//!   (sixteen workers have 16000);
//! - how often the title submits and how often it looks for a finished batch;
//! - how long a request takes from its submission until its bytes are in place
//!   (their levels queued for the card), and how many waited so long for a
//!   worker that they were late ([`super::late`]).
//!
//! Diagnostics builds say more about each stage ([`super::stats`]).

use std::cell::Cell;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use super::{BCPACK, Request, ZLIB, fingerprint};

/// The stages [`timed`] knows besides `stats::Phase`'s five: the end of a mip
/// buffer's read (its detiling, its copy queued), the wait for a request, and
/// that for a turn.
pub(super) const LANDING: usize = 5;
pub(super) const ASLEEP: usize = 6;
pub(super) const TURN: usize = 7;
const STAGES: [&str; 8] = ["read", "inflate", "unpack", "write", "store", "landing", "asleep", "their turn"];

const KINDS: [&str; 3] = ["plain", "zlib", "BCPack"];
/// How long ago a request was made before, by upper ends in seconds. Past the
/// last one it counts as new.
const AGES: [u64; 4] = [5, 30, 60, 120];
/// The time from line to line.
const EVERY: Duration = Duration::from_secs(30);

static NS: [AtomicU64; STAGES.len()] = [const { AtomicU64::new(0) }; STAGES.len()];
static SUBMITS: AtomicU64 = AtomicU64::new(0);
static LOOKS: AtomicU64 = AtomicU64::new(0);
static COUNT: Mutex<Option<Count>> = Mutex::new(None);

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_DSTORAGE_COUNT").is_ok_and(|v| v.trim() == "1"))
}

/// Runs `f`, a worker's `stage` (`stats::Phase` or one of the three here); a
/// stage inside it takes its own time.
pub(super) fn timed<T>(stage: usize, f: impl FnOnce() -> T) -> T {
    if on() { clocked(stage, f) } else { f() }
}

fn clocked<T>(stage: usize, f: impl FnOnce() -> T) -> T {
    thread_local! {
        /// Nanoseconds of the stages inside the one this thread runs.
        static INSIDE: Cell<u64> = const { Cell::new(0) };
    }
    let before = INSIDE.replace(0);
    let start = Instant::now();
    let result = f();
    let whole = start.elapsed().as_nanos() as u64;
    NS[stage].fetch_add(whole.saturating_sub(INSIDE.get()), Relaxed);
    INSIDE.set(before + whole);
    result
}

/// The title submits a batch.
pub(super) fn submitted() {
    if on() {
        SUBMITS.fetch_add(1, Relaxed);
    }
}

/// The title asks whether a batch is done.
pub(super) fn looked() {
    if on() {
        LOOKS.fetch_add(1, Relaxed);
    }
}

/// A worker has run `request`, which still has its file, and which the title
/// submitted at `submitted`.
pub(super) fn finished(request: &Request, ok: bool, submitted: Instant) {
    if !on() {
        return;
    }
    let now = Instant::now();
    let kind = match request.options {
        o if o & BCPACK != 0 => 2,
        o if o & ZLIB != 0 => 1,
        _ => 0,
    };
    let name = request.file_source().map(|file| {
        // SAFETY: the request holds its file until it is let go.
        let generation = unsafe { &*file }.state.generation;
        fingerprint(&(generation, request.offset, request.source_size, request.destination_size))
    });
    let mut count = COUNT.lock().unwrap_or_else(|e| e.into_inner());
    let count = count.get_or_insert_with(|| Count::new(now));
    count.add(kind, name, request.source_size, request.destination_size, now);
    count.failed += u64::from(!ok);
    let took = now.saturating_duration_since(submitted);
    count.took += took;
    count.longest = count.longest.max(took);
    if now.duration_since(count.since) >= EVERY {
        let take = |n: &AtomicU64| n.swap(0, Relaxed);
        let line = count.line(now, NS.each_ref().map(take), take(&SUBMITS), take(&LOOKS), super::late::counts());
        tracing::info!("{line}");
    }
}

/// How many requests, and their destination bytes.
#[derive(Clone, Copy, Default)]
struct Sum {
    requests: u64,
    bytes: u64,
}

/// The requests since the last line.
struct Count {
    since: Instant,
    kinds: [Sum; KINDS.len()],
    /// By [`AGES`], and last the new ones.
    again: [Sum; AGES.len() + 1],
    file_bytes: u64,
    memory: u64,
    failed: u64,
    /// From their submission until they were done: all together, and the
    /// longest.
    took: Duration,
    longest: Duration,
    /// When each was made last (kept from line to line, as long as [`AGES`]
    /// goes).
    last: HashMap<u64, Instant>,
}

impl Count {
    fn new(now: Instant) -> Count {
        Count {
            since: now,
            kinds: Default::default(),
            again: Default::default(),
            file_bytes: 0,
            memory: 0,
            failed: 0,
            took: Duration::ZERO,
            longest: Duration::ZERO,
            last: HashMap::new(),
        }
    }

    /// A request known again by `name` (none from the title's memory).
    fn add(&mut self, kind: usize, name: Option<u64>, source: u32, destination: u32, now: Instant) {
        let add = |to: &mut Sum| {
            to.requests += 1;
            to.bytes += u64::from(destination);
        };
        add(&mut self.kinds[kind]);
        let Some(name) = name else {
            self.memory += 1;
            return;
        };
        self.file_bytes += u64::from(source);
        let ago = self.last.insert(name, now).map(|before| now.duration_since(before).as_secs());
        let age = ago.and_then(|s| AGES.iter().position(|&end| s < end)).unwrap_or(AGES.len());
        add(&mut self.again[age]);
    }

    /// The line for the time since the last one, with the nanoseconds by
    /// stage, the title's calls and the late requests (and those raised); the
    /// next begins at `now`.
    fn line(&mut self, now: Instant, ns: [u64; STAGES.len()], submits: u64, looks: u64, late: [u64; 2]) -> String {
        let seconds = now.duration_since(self.since).as_secs_f64().max(0.001);
        let mb = |bytes: u64| bytes as f64 / 1e6;
        let sum = |name: &str, s: Sum| format!("{name} {} ({:.1} MB)", s.requests, mb(s.bytes));
        let kinds: Vec<String> = KINDS.iter().zip(self.kinds).map(|(name, s)| sum(name, s)).collect();
        let ages = AGES.iter().map(|end| format!("under {end} s")).chain(["longer ago or never".to_string()]);
        let again: Vec<String> = ages.zip(self.again).map(|(name, s)| sum(&name, s)).collect();
        let a_second = |n: u64| n as f64 / seconds;
        let stages: Vec<String> =
            STAGES.iter().zip(ns).map(|(name, ns)| format!("{name} {:.0}", a_second(ns) / 1e6)).collect();
        let requests: u64 = self.kinds.iter().map(|s| s.requests).sum();
        let ms = |time: Duration| time.as_secs_f64() * 1e3;
        let line = format!(
            "dstorage count, last {seconds:.1} s: {:.0} requests a second: {}; {:.1} MB of files, {} requests from the \
             title's memory, {} failed; made before: {}; workers' ms a second: {}; the title submits {:.1} and looks \
             {:.0} times a second; a request takes {:.1} ms from its submission, {:.0} at most, {} were late, {} of \
             them run above normal priority",
            a_second(requests),
            kinds.join(", "),
            mb(self.file_bytes),
            self.memory,
            self.failed,
            again.join(", "),
            stages.join(", "),
            a_second(submits),
            a_second(looks),
            ms(self.took) / requests.max(1) as f64,
            ms(self.longest),
            late[0],
            late[1],
        );
        let mut last = std::mem::take(&mut self.last);
        last.retain(|_, at| now.duration_since(*at).as_secs() < AGES[AGES.len() - 1]);
        *self = Count { last, ..Count::new(now) };
        line
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeats_are_counted_by_how_long_ago_they_were_made() {
        let start = Instant::now();
        let at = |s: u64| start + Duration::from_secs(s);
        let mut count = Count::new(start);
        count.add(1, Some(7), 500, 1000, at(0));
        count.add(1, Some(7), 500, 1000, at(4));
        count.add(1, Some(7), 500, 1000, at(24));
        count.add(2, Some(8), 500, 3000, at(25));
        count.add(0, None, 500, 500, at(26));
        (count.took, count.longest) = (Duration::from_millis(60), Duration::from_millis(31));
        assert_eq!(count.again.map(|s| s.requests), [1, 1, 0, 0, 2]);
        assert_eq!(count.kinds.map(|s| s.bytes), [500, 3000, 3000]);
        assert_eq!((count.file_bytes, count.memory), (2000, 1));

        // What was made is known over a line, and forgotten in time.
        let line = count.line(at(30), [0, 3_000_000_000, 0, 0, 0, 0, 0, 0], 60, 3000, [2, 1]);
        let parts = [
            "last 30.0 s: 0 requests",
            "longer ago or never 2 (0.0 MB)",
            "inflate 100,",
            "submits 2.0 and looks 100 ",
            "takes 12.0 ms from its submission, 31 at most, 2 were late, 1 of them run",
        ];
        for part in parts {
            assert!(line.contains(part), "{part} in {line}");
        }
        count.add(1, Some(7), 500, 1000, at(74));
        count.add(1, Some(8), 500, 3000, at(134));
        assert_eq!(count.again.map(|s| s.requests), [0, 0, 1, 1, 0]);
        count.line(at(300), [0; STAGES.len()], 0, 0, [0; 2]);
        assert!(count.last.is_empty() && count.longest.is_zero());
    }

    #[test]
    fn a_stage_does_not_count_the_ones_inside_it() {
        let ns = |stage: usize| NS[stage].load(Relaxed);
        let before = (ns(3), ns(1));
        clocked(3, || clocked(1, || std::thread::sleep(Duration::from_millis(80))));
        let (outer, inner) = (ns(3) - before.0, ns(1) - before.1);
        assert!(inner >= 70_000_000 && outer < inner, "outer {outer} ns, inner {inner} ns");
    }
}
