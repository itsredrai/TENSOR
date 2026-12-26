//! TENSOR: what a submission waits for inside its stages, for the line of a long frame.
//!
//! The stage "levels" (`Host::texture_send` up to the slots) took 15 to 63 ms of single frames in which next to
//! nothing was made and the host's calls were short. It asks for locks that the storage's readers, the title's
//! threads and the compaction hold as well, waits for a texture another thread is making, and records two lists;
//! none of these had a figure of its own. So each lock it shares with them is one that knows its name
//! ([`Lock`]) and counts what a submission waited for it, in any of its stages, and the stage's own parts are
//! timed one by one ([`Parts`]), with the time its thread was on a core. A lock that is free costs what it did; the
//! parts are some ten readings of the clock in a submission that sends levels.

use std::ops::{Deref, DerefMut};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError, TryLockError};
use std::time::Instant;

pub(crate) mod lent;

/// The locks that are told apart.
#[derive(Clone, Copy)]
pub(crate) enum Of {
    /// The textures' registry (`crate::texevents`).
    Registry,
    /// The levels and exchanges that wait for a submission (`crate::mips`).
    Ops,
    /// The handles (`crate::mips`).
    Handles,
}

const LOCKS: [&str; 3] = ["registry", "ops", "handles"];

/// Microseconds submissions waited for each since the last present, and how often.
static WAITED: [[AtomicU64; 2]; LOCKS.len()] = [const { [const { AtomicU64::new(0) }; 2] }; LOCKS.len()];

/// A mutex that counts what a submission waits for it, and whose holder has a core while anybody waits ([`lent`]).
pub(crate) struct Lock<T> {
    of: Of,
    holder: lent::Holder,
    inner: Mutex<T>,
}

pub(crate) struct Guard<'a, T> {
    lock: &'a Lock<T>,
    /// (Until it goes.)
    inner: Option<MutexGuard<'a, T>>,
}

impl<T> Deref for Guard<'_, T> {
    type Target = T;
    fn deref(&self) -> &T {
        self.inner.as_ref().expect("held until the guard goes")
    }
}

impl<T> DerefMut for Guard<'_, T> {
    fn deref_mut(&mut self) -> &mut T {
        self.inner.as_mut().expect("held until the guard goes")
    }
}

impl<T> Drop for Guard<'_, T> {
    fn drop(&mut self) {
        let was = self.lock.holder.leave();
        // (First the lock, then the core.)
        drop(self.inner.take());
        lent::back_to(was);
    }
}

/// So often a lock that is held is looked at again, some 2 microseconds, before its holder is raised.
const LOOKS: u32 = 60;

impl<T> Lock<T> {
    pub(crate) const fn new(of: Of, value: T) -> Lock<T> {
        Lock { of, holder: lent::Holder::new(), inner: Mutex::new(value) }
    }

    /// (A thread that panicked with the lock held leaves it as it was.)
    pub(crate) fn lock(&self) -> Guard<'_, T> {
        self.try_lock().unwrap_or_else(|| self.lock_held(crate::submitzones::submitting()))
    }

    fn lock_held(&self, counted: bool) -> Guard<'_, T> {
        let began = counted.then(Instant::now);
        let looked = (0..LOOKS).find_map(|_| {
            std::hint::spin_loop();
            self.try_lock()
        });
        let guard = looked.unwrap_or_else(|| {
            self.taken(self.holder.wait(|| self.inner.lock().unwrap_or_else(PoisonError::into_inner)))
        });
        if let Some(began) = began {
            let [us, times] = &WAITED[self.of as usize];
            us.fetch_add(began.elapsed().as_micros() as u64, Relaxed);
            times.fetch_add(1, Relaxed);
        }
        guard
    }

    /// Nothing where another thread has it.
    pub(crate) fn try_lock(&self) -> Option<Guard<'_, T>> {
        match self.inner.try_lock() {
            Ok(guard) => Some(self.taken(guard)),
            Err(TryLockError::Poisoned(e)) => Some(self.taken(e.into_inner())),
            Err(TryLockError::WouldBlock) => None,
        }
    }

    fn taken<'a>(&'a self, inner: MutexGuard<'a, T>) -> Guard<'a, T> {
        self.holder.took();
        Guard { lock: self, inner: Some(inner) }
    }
}

/// What submissions waited for since the last present, as `registry=34.2/3`: milliseconds, and how often. Only
/// those of a tenth and more; and behind them how many holders were raised, for whomever.
pub(crate) fn waited() -> String {
    let all = WAITED.each_ref().map(|lock| lock.each_ref().map(|n| n.swap(0, Relaxed)));
    let told = all.iter().zip(LOCKS).filter(|([us, _], _)| *us >= 100);
    let mut told: Vec<String> = told.map(|([us, times], name)| format!("{name}={:.1}/{times}", *us as f64 / 1e3)).collect();
    match lent::lent() {
        0 => {}
        raised => told.push(format!("raised={raised}")),
    }
    told.join(" ")
}

/// The parts of the stage "levels", in the order they come in.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Part {
    /// What the compaction moved is shown; the kept textures' trim where no thread has it.
    Moves,
    /// The frame's share is taken out of what waits.
    Take,
    /// Each operation's texture is asked for: one another thread is making is waited for.
    Textures,
    /// A list of the copy queue's; those that have run leave their allocators.
    UpList,
    /// The levels are recorded into it, and it is sent.
    Up,
    /// The graphics queue goes behind the copies.
    Behind,
    /// A list of the graphics queue's, as above.
    List,
    /// Recorded: barriers, copies, dispatches.
    Record,
    /// Closed, and sent where it is not to go with others.
    Send,
    /// The registry and the handles are told.
    Told,
    /// What the lists read goes to where it is kept until they have run.
    LetGo,
}

const PARTS: [&str; Part::LetGo as usize + 1] =
    ["moves", "take", "textures", "up_list", "up", "behind", "list", "record", "send", "told", "let_go"];

/// Microseconds in each since the last present; and the cycles its thread ran for in all of them.
static SPENT: [AtomicU64; PARTS.len()] = [const { AtomicU64::new(0) }; PARTS.len()];
static RAN: AtomicU64 = AtomicU64::new(0);

/// One going through the stage "levels", until it goes.
pub(crate) struct Parts {
    part: Part,
    since: Instant,
    ran: u64,
}

pub(crate) fn parts() -> Parts {
    Parts { part: Part::Moves, since: Instant::now(), ran: cycles() }
}

impl Parts {
    /// The part it is in ends, and `next` begins.
    pub(crate) fn to(&mut self, next: Part) {
        let now = Instant::now();
        SPENT[self.part as usize].fetch_add((now - self.since).as_micros() as u64, Relaxed);
        (self.part, self.since) = (next, now);
    }
}

impl Drop for Parts {
    fn drop(&mut self) {
        self.to(self.part);
        RAN.fetch_add(cycles().saturating_sub(self.ran), Relaxed);
    }
}

/// The parts since the last present as `take=31.0 record=2.2 ran=3.4`, the longest first: milliseconds, those of
/// one and more, and the time on a core in all parts. Where the stage took far longer than its thread ran, it stood in
/// the parts told.
pub(crate) fn levels() -> String {
    let mut by: Vec<(u64, &str)> = SPENT.each_ref().map(|us| us.swap(0, Relaxed)).into_iter().zip(PARTS).collect();
    let ran = RAN.swap(0, Relaxed);
    by.retain(|&(us, _)| us >= 1000);
    if by.is_empty() {
        return String::new();
    }
    by.sort_by_key(|&(us, _)| std::cmp::Reverse(us));
    by.push((us_of(ran), "ran"));
    by.iter().map(|(us, name)| format!("{name}={:.1}", *us as f64 / 1e3)).collect::<Vec<_>>().join(" ")
}

/// The cycles the calling thread was on a core for so far (some 0.3 microseconds to ask).
fn cycles() -> u64 {
    // (The `windows-sys` module that has it is not among this crate's.)
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn QueryThreadCycleTime(thread: windows_sys::Win32::Foundation::HANDLE, cycles: *mut u64) -> i32;
    }
    let mut cycles = 0;
    // SAFETY: the calling thread's pseudo-handle and room for the figure, which a refusal leaves at 0.
    unsafe { QueryThreadCycleTime(windows_sys::Win32::System::Threading::GetCurrentThread(), &mut cycles) };
    cycles
}

/// Those cycles in microseconds: they go by the processor's steady clock, whose speed is told by how far it came
/// since this was first asked.
fn us_of(cycles: u64) -> u64 {
    // SAFETY: every 64-bit processor has it.
    let clock = || unsafe { std::arch::x86_64::_rdtsc() };
    static FIRST: OnceLock<(Instant, u64)> = OnceLock::new();
    let (at, count) = *FIRST.get_or_init(|| {
        let first = (Instant::now(), clock());
        std::thread::sleep(std::time::Duration::from_millis(1));
        first
    });
    let (us, counted) = (at.elapsed().as_micros() as f64, clock().saturating_sub(count));
    (cycles as f64 * us / counted.max(1) as f64) as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    /// (One test: the figures are everybody's.)
    #[test]
    fn a_submission_tells_the_lock_it_waited_for_and_the_part_it_stood_in() {
        static LOCK: Lock<u32> = Lock::new(Of::Ops, 0);
        let held_for = |ms| {
            let (has, had) = std::sync::mpsc::channel();
            let holder = std::thread::spawn(move || {
                let mut guard = LOCK.lock();
                has.send(()).unwrap();
                std::thread::sleep(std::time::Duration::from_millis(ms));
                *guard += 1;
            });
            had.recv().unwrap();
            assert!(LOCK.try_lock().is_none());
            holder
        };
        // Outside a submission nobody counts.
        let holder = held_for(5);
        assert_eq!(*LOCK.lock(), 1);
        holder.join().unwrap();
        assert!(!waited().contains("ops"));
        let holder = held_for(20);
        let mut parts = parts();
        parts.to(Part::Take);
        assert_eq!(*LOCK.lock_held(true), 2);
        parts.to(Part::Told);
        drop(parts);
        holder.join().unwrap();
        let told = waited();
        assert!(told.contains("ops=") && told.contains("/1"), "{told}");
        assert!(!waited().contains("ops="));
        let told = levels();
        assert!(told.starts_with("take=") && told.contains(" ran="), "{told}");
        assert!(told.split("ran=").nth(1).unwrap().parse::<f64>().unwrap() < 8.0, "{told}");
        assert_eq!(levels(), "");
    }

    #[test]
    fn a_thread_at_work_is_told_to_run() {
        us_of(0);
        let (began, before) = (Instant::now(), cycles());
        while us_of(cycles() - before) < 3_000 {
            std::hint::spin_loop();
        }
        assert!(began.elapsed().as_micros() >= 2_700, "{:?}", began.elapsed());
    }
}
