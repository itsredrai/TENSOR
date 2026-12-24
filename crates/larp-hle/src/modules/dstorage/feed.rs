//! TENSOR: the title thread that hands its file reads over, kept from
//! starving.
//!
//! Two threads of the title submit reads. One that records the frame submits
//! those of the texture levels, above normal priority, and hardly waits for a
//! core. The other gathers the reads of the file streamer, submits them in
//! batches and looks for finished ones, in a loop that waits a millisecond at
//! a time. The title runs it at idle priority, and the console always has a
//! core to spare for that. Here it stands ready without one while the
//! processor is full: 7 ms at an average wake-up in one recording (every
//! eighth over 10 ms, the longest a quarter of a second), 1 ms in another
//! that had a fifth of the processor idle. What it loads comes later by that
//! at each of its steps, and it needs 1 % of a core.
//!
//! So a thread that submits at idle priority goes to normal, where the
//! workers are ([`ahead`]) and a thread waits about a millisecond on a full
//! processor. The title has other idle threads (`aiNavThread`, which take
//! what the rest leaves over), and they are to stay idle: should one of them
//! submit a read of its own, its processor time tells it from the storage
//! thread and it is put back for good ([`look`]).
//!
//! `LARP_STORAGE_FEED=0` leaves every thread as the title set it.

use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use windows_sys::Win32::Foundation::FILETIME;
use windows_sys::Win32::System::Threading::{
    GetCurrentThread, GetCurrentThreadId, GetThreadPriority, GetThreadTimes, OpenThread, SetThreadPriority,
    THREAD_PRIORITY_IDLE, THREAD_PRIORITY_NORMAL, THREAD_QUERY_LIMITED_INFORMATION, THREAD_SET_LIMITED_INFORMATION,
};

/// How often the processor time of a thread taken up is looked at.
const EVERY: Duration = Duration::from_secs(10);

/// A thread that submitted at idle priority. (Its handle keeps its id from
/// going to another.)
struct Fed {
    id: u32,
    thread: OwnedHandle,
    /// The last look at its processor time, and what it was.
    looked: Instant,
    spent: Duration,
    /// Found to do more than submit reads: it stays idle.
    back: bool,
}

static FED: Mutex<Vec<Fed>> = Mutex::new(Vec::new());

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var("LARP_STORAGE_FEED").map_or(true, |v| v.trim() != "0");
        tracing::info!(on, "dstorage: a title thread that submits at idle priority goes to normal (LARP_STORAGE_FEED)");
        on
    })
}

/// The calling thread, one of the title's, submits: from idle priority it
/// goes to normal.
pub(super) fn ahead() {
    // SAFETY: the calling thread's pseudo-handle.
    if !on() || unsafe { GetThreadPriority(GetCurrentThread()) } != THREAD_PRIORITY_IDLE {
        return;
    }
    // SAFETY: a plain call.
    let id = unsafe { GetCurrentThreadId() };
    let mut fed = FED.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(known) = fed.iter().find(|t| t.id == id) {
        // (Idle again because the title set it so, or because of [`look`].)
        if !known.back {
            set_priority(&known.thread, THREAD_PRIORITY_NORMAL);
        }
        return;
    }
    // SAFETY: the calling thread's own id.
    let handle = unsafe { OpenThread(THREAD_QUERY_LIMITED_INFORMATION | THREAD_SET_LIMITED_INFORMATION, 0, id) };
    if handle.is_null() {
        return;
    }
    // SAFETY: a handle just opened that nothing else owns.
    let thread = unsafe { OwnedHandle::from_raw_handle(handle) };
    set_priority(&thread, THREAD_PRIORITY_NORMAL);
    let spent = processor_time(&thread);
    fed.push(Fed { id, thread, looked: Instant::now(), spent, back: false });
    drop(fed);
    tracing::info!(thread = id, "dstorage: the title's idle thread that submits its reads runs at normal priority");
}

/// On a worker, before a request: a thread taken up that does more than
/// submit reads goes back to idle priority.
pub(super) fn look() {
    let Ok(mut fed) = FED.try_lock() else { return };
    for t in fed.iter_mut().filter(|t| !t.back) {
        let wall = t.looked.elapsed();
        if wall < EVERY {
            continue;
        }
        let spent = processor_time(&t.thread);
        // (One the title has given another priority since is as it wants it.)
        t.back = priority(&t.thread) == THREAD_PRIORITY_NORMAL && !light(spent.saturating_sub(t.spent), wall);
        t.looked = Instant::now();
        t.spent = spent;
        if t.back {
            set_priority(&t.thread, THREAD_PRIORITY_IDLE);
            tracing::info!(thread = t.id, "dstorage: that thread does more than submit reads: back to idle priority");
        }
    }
}

/// Whether a thread that spent this much processor time only submits reads:
/// under a quarter of a core. That takes a few hundredths of one, and a
/// thread with work of its own takes all it can get.
fn light(spent: Duration, wall: Duration) -> bool {
    spent * 4 < wall
}

fn priority(thread: &OwnedHandle) -> i32 {
    // SAFETY: an open handle with the right to ask.
    unsafe { GetThreadPriority(thread.as_raw_handle()) }
}

fn set_priority(thread: &OwnedHandle, priority: i32) {
    // SAFETY: an open handle with the right to set the thread's priority.
    unsafe { SetThreadPriority(thread.as_raw_handle(), priority) };
}

/// A thread's processor time so far.
fn processor_time(thread: &OwnedHandle) -> Duration {
    let [mut made, mut ended, mut kernel, mut user] = [FILETIME::default(); 4];
    // SAFETY: an open handle with the right to ask, and room for the times.
    unsafe { GetThreadTimes(thread.as_raw_handle(), &mut made, &mut ended, &mut kernel, &mut user) };
    let ticks = |t: FILETIME| (u64::from(t.dwHighDateTime) << 32) | u64::from(t.dwLowDateTime);
    Duration::from_nanos((ticks(kernel) + ticks(user)) * 100)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A thread of `priority` submits: the priority it has after that, and
    /// when it is set to idle and submits once more (found by a look to have
    /// work of its own, with `works`).
    fn after(priority: i32, works: bool) -> (i32, i32) {
        std::thread::spawn(move || {
            // SAFETY: this thread's pseudo-handle, here and below.
            let set = |priority: i32| unsafe { SetThreadPriority(GetCurrentThread(), priority) };
            let get = || unsafe { GetThreadPriority(GetCurrentThread()) };
            set(priority);
            ahead();
            let first = get();
            let id = unsafe { GetCurrentThreadId() };
            for t in FED.lock().unwrap().iter_mut().filter(|t| t.id == id) {
                t.back = works;
            }
            set(THREAD_PRIORITY_IDLE);
            ahead();
            (first, get())
        })
        .join()
        .unwrap()
    }

    #[test]
    fn a_thread_that_submits_at_idle_priority_goes_to_normal_unless_it_was_put_back() {
        assert_eq!(after(THREAD_PRIORITY_IDLE, false), (THREAD_PRIORITY_NORMAL, THREAD_PRIORITY_NORMAL));
        assert_eq!(after(THREAD_PRIORITY_IDLE, true), (THREAD_PRIORITY_NORMAL, THREAD_PRIORITY_IDLE));
        for other in [-2, -1, 1, 2] {
            assert_eq!(after(other, false).0, other);
        }
    }

    #[test]
    fn a_thread_that_works_is_told_from_one_that_submits_reads() {
        let wall = Duration::from_secs(10);
        assert!(light(Duration::ZERO, wall));
        assert!(light(Duration::from_millis(500), wall));
        assert!(!light(Duration::from_secs(3), wall));
        assert!(!light(Duration::from_secs(10), wall));
    }
}
