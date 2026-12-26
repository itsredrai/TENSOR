//! TENSOR: a core for the thread somebody waits for.
//!
//! The title's submitting thread is time critical and has a core whenever it wants one. The storage's readers, the
//! makers, the compaction and the title's jobs, which hold the same locks, run at normal priority or one above it,
//! with more threads ready than there are cores. One that loses its core with such a lock held gets it back after
//! a turn of the threads before it, and until then the submission stands, whatever its own priority. On an i5-10400F
//! with 16 threads at work, three of which take one lock for 20 microseconds of each 200, a time critical thread that
//! asks for it once a millisecond waited over a millisecond 53 times of 3000, 23 ms the longest. With the holder
//! raised it never did, and the longest wait was 0.7 ms (the measurement at the end). Whether the long frames stand at
//! this their line has to tell (`super`).
//!
//! So whoever finds a lock held raises its holder above all of these threads until the lock is let go ([`Holder`]).
//! It costs the holder one exchange of a word in a lock nobody waits for, and a waiter some microseconds. What a
//! holder waits for in turn it raises in the same way. Raised as well is a thread that makes a texture another one
//! already waits for (`crate::texevents::Hosted::texture`).
//!
//! Off (everybody holds locks at a priority of his own) until a drive's long frames have told that they stand at these locks:
//! with threads that sleep between two pieces of work, as jobs do, the longest wait was 1 to 2 ms with it and without.
//! `LARP_LOCK_LENDS=1` turns it on. It does not reach a texture made ahead of its first asker, nor what a holder waits for in a
//! lock of another kind.

use std::sync::atomic::{AtomicI32, AtomicU32, AtomicU64, Ordering::*};

use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
use windows_sys::Win32::System::Threading::{
    GetCurrentThread, GetCurrentThreadId, GetThreadPriority, OpenThread, SetThreadPriority, THREAD_PRIORITY_HIGHEST,
    THREAD_QUERY_LIMITED_INFORMATION, THREAD_SET_LIMITED_INFORMATION,
};

static ON: crate::live::Live = crate::live::Live::new("LARP_LOCK_LENDS", cfg!(test));

/// Holders raised since the last present, for the line of a long frame.
static LENT: AtomicU64 = AtomicU64::new(0);

pub(super) fn lent() -> u64 {
    LENT.swap(0, Relaxed)
}

/// A holder's id is below these.
const RAISING: u64 = 1 << 32;
const RAISED: u64 = 1 << 33;

/// Who holds a thing others wait for.
pub(crate) struct Holder {
    /// The thread's id, 0 for nobody, and how far a waiter is with raising it. While it is [`RAISING`] the holder
    /// stays: the priority a waiter found is taken back by the holder itself, on its way out, and by nobody else.
    state: AtomicU64,
    /// The priority it had.
    was: AtomicI32,
    waiters: AtomicU32,
}

impl Holder {
    pub(crate) const fn new() -> Holder {
        Holder { state: AtomicU64::new(0), was: AtomicI32::new(0), waiters: AtomicU32::new(0) }
    }

    /// The calling thread has the thing. (One of several that waited: the others wait on.)
    pub(crate) fn took(&self) {
        // SAFETY: plain calls.
        let (id, me) = unsafe { (u64::from(GetCurrentThreadId()), GetCurrentThread()) };
        // (Read ahead of the store's arrival it may miss a waiter that comes this moment and sees nobody yet: that one
        // waits as without all this.)
        if self.waiters.load(Relaxed) != 0
            && let Some(was) = raise(me)
        {
            self.was.store(was, Relaxed);
            self.state.store(id | RAISED, Release);
        } else {
            self.state.store(id, Release);
        }
    }

    /// It lets go of it; to be called ahead of that. The priority it goes back to with [`back_to`] behind it.
    pub(crate) fn leave(&self) -> Option<i32> {
        let mut state = self.state.load(Relaxed);
        let mut looked = 0u32;
        loop {
            if state & RAISING != 0 {
                // (Two calls of the system away.)
                looked += 1;
                if looked < 256 { std::hint::spin_loop() } else { std::thread::yield_now() }
                state = self.state.load(Acquire);
                continue;
            }
            match self.state.compare_exchange_weak(state, 0, AcqRel, Acquire) {
                Ok(_) => break,
                Err(now) => state = now,
            }
        }
        (state & RAISED != 0).then(|| self.was.load(Relaxed))
    }

    /// `wait`, for as long as another thread has the thing: that one is raised meanwhile.
    pub(crate) fn wait<R>(&self, wait: impl FnOnce() -> R) -> R {
        if !ON.on() {
            return wait();
        }
        struct Waiter<'a>(&'a Holder);
        impl Drop for Waiter<'_> {
            fn drop(&mut self) {
                self.0.waiters.fetch_sub(1, Relaxed);
            }
        }
        self.waiters.fetch_add(1, SeqCst);
        let _waiter = Waiter(self);
        self.raise_holder();
        wait()
    }

    /// Whether nobody has it, as far as this thread can tell.
    pub(crate) fn nobody(&self) -> bool {
        self.state.load(Relaxed) == 0
    }

    fn raise_holder(&self) {
        let state = self.state.load(Acquire);
        if state == 0 || state & (RAISING | RAISED) != 0 {
            return;
        }
        // SAFETY: a plain call; the id is of a thread that held the thing a moment ago.
        let thread =
            unsafe { OpenThread(THREAD_QUERY_LIMITED_INFORMATION | THREAD_SET_LIMITED_INFORMATION, 0, state as u32) };
        if thread.is_null() {
            return;
        }
        if self.state.compare_exchange(state, state | RAISING, AcqRel, Relaxed).is_ok() {
            // (It has the thing until this is through.)
            let was = raise(thread);
            if let Some(was) = was {
                self.was.store(was, Relaxed);
            }
            self.state.store(if was.is_some() { state | RAISED } else { state }, Release);
        }
        // SAFETY: opened above.
        unsafe { CloseHandle(thread) };
    }
}

/// Raises a thread that is below what it is raised to: the priority it had.
fn raise(thread: HANDLE) -> Option<i32> {
    // SAFETY: the calling thread's pseudo-handle, or an open one with the rights for both. (Of a thread it cannot
    // tell the priority of the system names one higher than all.)
    let was = unsafe {
        let was = GetThreadPriority(thread);
        (was < THREAD_PRIORITY_HIGHEST && SetThreadPriority(thread, THREAD_PRIORITY_HIGHEST) != 0).then_some(was)
    };
    if was.is_some() {
        LENT.fetch_add(1, Relaxed);
    }
    was
}

/// The calling thread goes back to what [`Holder::leave`] told.
pub(crate) fn back_to(was: Option<i32>) {
    if let Some(was) = was {
        // SAFETY: the calling thread's pseudo-handle.
        unsafe { SetThreadPriority(GetCurrentThread(), was) };
    }
}

#[cfg(test)]
mod tests {
    use super::super::{Lock, Of};
    use super::*;
    use std::sync::atomic::AtomicBool;
    use std::time::{Duration, Instant};

    fn priority() -> i32 {
        // SAFETY: the calling thread's pseudo-handle.
        unsafe { GetThreadPriority(GetCurrentThread()) }
    }

    #[test]
    fn a_holder_somebody_waits_for_is_raised_until_it_lets_go() {
        static LOCK: Lock<Vec<i32>> = Lock::new(Of::Ops, Vec::new());
        // (As the storage's readers are in the handles' lock, and as a job of the title's is.)
        for own in [1, 0, -1] {
            let (has, had) = std::sync::mpsc::channel();
            let holder = std::thread::spawn(move || {
                back_to(Some(own));
                let mut guard = LOCK.lock();
                assert_eq!(priority(), own);
                has.send(()).unwrap();
                let began = Instant::now();
                while priority() == own && began.elapsed() < Duration::from_secs(10) {
                    std::thread::sleep(Duration::from_millis(1));
                }
                guard.push(priority());
                drop(guard);
                priority()
            });
            had.recv().unwrap();
            assert_eq!(LOCK.lock().pop(), Some(THREAD_PRIORITY_HIGHEST));
            assert_eq!(holder.join().unwrap(), own);
        }
        assert_eq!(LOCK.holder.state.load(Relaxed), 0);
        assert_eq!(LOCK.holder.waiters.load(Relaxed), 0);
    }

    #[test]
    fn every_thread_ends_at_a_priority_of_its_own_whoever_raised_it() {
        static OUTER: Lock<u64> = Lock::new(Of::Ops, 0);
        static INNER: Lock<u64> = Lock::new(Of::Registry, 0);
        let threads: Vec<_> = (0..8)
            .map(|i| {
                std::thread::spawn(move || {
                    let own = i % 3 - 1;
                    back_to(Some(own));
                    for n in 0..4_000u32 {
                        // (One inside the other, as an exchange takes them.)
                        let mut outer = (n % 2 == 0).then(|| OUTER.lock());
                        *INNER.lock() += 1;
                        if let Some(outer) = &mut outer {
                            **outer += 1;
                        }
                        drop(outer);
                        assert_eq!(priority(), own);
                    }
                })
            })
            .collect();
        threads.into_iter().for_each(|t| t.join().unwrap());
        assert_eq!((*OUTER.lock(), *INNER.lock()), (16_000, 32_000));
    }

    /// What a thread that is always given a core waits for one that is not:
    /// `cargo test -- --ignored --nocapture what_a_busy_processor_does`.
    #[test]
    #[ignore = "a measurement, with every core at work for some seconds"]
    fn what_a_busy_processor_does_to_a_waiter() {
        static LOCK: Lock<u64> = Lock::new(Of::Ops, 0);
        static STOP: AtomicBool = AtomicBool::new(false);
        let work = |us: u64| {
            let began = Instant::now();
            while began.elapsed() < Duration::from_micros(us) {
                std::hint::spin_loop();
            }
        };
        let cores = std::thread::available_parallelism().unwrap().get();
        let busy: Vec<_> = (0..cores + 4)
            .map(|i| {
                std::thread::spawn(move || {
                    while !STOP.load(Relaxed) {
                        // Three of them take the lock for 20 microseconds of each 200.
                        if i < 3 {
                            let mut guard = LOCK.lock();
                            work(20);
                            *guard += 1;
                        }
                        work(180);
                    }
                })
            })
            .collect();
        back_to(Some(windows_sys::Win32::System::Threading::THREAD_PRIORITY_TIME_CRITICAL));
        for (name, on) in [("own", false), ("lent", true), ("own", false), ("lent", true)] {
            crate::live::turn([("LARP_LOCK_LENDS".to_owned(), on)].into());
            let mut waits: Vec<u64> = (0..1500)
                .map(|_| {
                    std::thread::sleep(Duration::from_millis(1));
                    let began = Instant::now();
                    drop(LOCK.lock());
                    began.elapsed().as_micros() as u64
                })
                .collect();
            waits.sort_unstable();
            let over = waits.iter().filter(|&&us| us >= 1000).count();
            let sum: u64 = waits.iter().sum();
            println!(
                "{name}: mean {} us, of 1000 the 990th {} us, the longest {} us, {over} of {} over 1 ms",
                sum / waits.len() as u64,
                waits[waits.len() * 99 / 100],
                waits[waits.len() - 1],
                waits.len()
            );
        }
        crate::live::turn(Default::default());
        STOP.store(true, Relaxed);
        busy.into_iter().for_each(|t| t.join().unwrap());
    }
}
