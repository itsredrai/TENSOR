//! TENSOR: `LARP_UPLOAD_BEHIND` (on by default, [`crate::live::Live`]): the
//! bytes of a write lock that one of the title's threads of raised priority
//! closes are read into upload memory by a thread of the layer's.
//!
//! A close sends the whole buffer up ([`super::owned_upload`]): 72-74 buffer
//! objects and 8 taken buffers a frame in the town, 23 MB, read from title
//! memory by the thread that closed the lock: 6.1 ms a frame over all threads
//! in a trace (GTX 1650, i5-10400F, 56.6 ms a frame). Half of it fell on the
//! threads a frame hangs on: 1.11 ms on the title's render thread, which runs
//! only 6.3 ms a frame, and 1.85 on the eight threads that record its lists.
//! These now cut the piece, put the upload in [`LINE`] and go on; the thread
//! `larp-upload` reads the bytes and queues the upload.
//!
//! `handover_speed` below, twelve closes of 5.4 MB together: 0.05 ms of the
//! closing thread instead of 1.41, and all of it up 1.11 ms after the first.
//!
//! **Why the title cannot tell.** The bytes are read at some time between the
//! close and the beginning of the next submission. On the console no copy is
//! made: the GPU reads this memory itself, when the lists run, so what the
//! title writes there after the close and before a list has run is seen by that
//! list. The title therefore leaves the bytes alone until the lists that use
//! them have run, or means them to be seen; either way what is read later is
//! what the console's GPU would have found.
//!
//! **What a submission waits for.** The upload of every close that returned
//! before it: [`settle`] ahead of its first look for uploads and of its lists'
//! steps, which copy in title memory (`Host::submit`). What nobody has begun
//! the submitting thread reads itself, and it waits only for what is being read.
//! A close that comes later in the submission goes with the next one if it is
//! not read by the last look, as before if its thread was late. Of two uploads
//! of one copy the one queued later holds the later bytes, as before
//! ([`super::in_turn`]): whoever does the work takes the copy's turn for the
//! read and the queueing. What a submission itself sends up (an object used
//! under an open lock, `super::object_used_open`) is never handed over.
//!
//! **Which closes.** Those of threads the title runs at a raised priority
//! ([`raised`]) and of [`LEAST`] bytes or more: waking a thread costs the
//! closing one about 4 us, the time of a read of 25 KB. The title's job threads,
//! at the normal priority, read their own: they do so side by side, and one
//! thread for all of them would be late. For the same reason a line of [`MOST`]
//! uploads takes no more: a submission may find it full, and reads a buffer of
//! 0.5 MB in 0.1 ms.
//!
//! Not in a diagnostics build, whose check wants the bytes of the close itself.

use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering::*};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock, PoisonError};

use super::{Shadow, Upload};
use crate::staging::Piece;

static BEHIND: crate::live::Live = crate::live::Live::new("LARP_UPLOAD_BEHIND", true);

/// The shortest copy whose upload is handed over.
const LEAST: u64 = 64 << 10;
/// The most uploads in the line.
const MOST: usize = 12;

/// Jobs in the order they were put: done by a thread of their own
/// ([`Line::work`]) and by whoever cannot go on without them
/// ([`Line::settle`]).
struct Line<J> {
    state: Mutex<State<J>>,
    /// Jobs put and not done yet.
    left: AtomicUsize,
    /// A job was put.
    come: Condvar,
    /// A job was done.
    done: Condvar,
}

struct State<J> {
    /// Those nobody has begun, each with its number.
    jobs: VecDeque<(u64, J)>,
    /// The number of the last job put: they count up.
    put: u64,
    /// The numbers of those being done.
    doing: Vec<u64>,
    /// The thread ends once the line is empty (tests).
    ended: bool,
}

/// A job being done, until this is dropped.
struct Doing<'a, J>(&'a Line<J>, u64);

impl<J> Drop for Doing<'_, J> {
    fn drop(&mut self) {
        self.0.state().doing.retain(|&number| number != self.1);
        // After the job: whoever finds none left finds what it left behind.
        self.0.left.fetch_sub(1, Release);
        self.0.done.notify_all();
    }
}

impl<J> Line<J> {
    const fn new() -> Self {
        Line {
            state: Mutex::new(State { jobs: VecDeque::new(), put: 0, doing: Vec::new(), ended: false }),
            left: AtomicUsize::new(0),
            come: Condvar::new(),
            done: Condvar::new(),
        }
    }

    fn state(&self) -> MutexGuard<'_, State<J>> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// `job` goes to the end of the line, or back to the caller where `most`
    /// wait in it.
    fn put(&self, job: J, most: usize) -> Result<(), J> {
        {
            let mut state = self.state();
            if state.jobs.len() >= most {
                return Err(job);
            }
            state.put += 1;
            let number = state.put;
            state.jobs.push_back((number, job));
            self.left.fetch_add(1, Release);
        }
        self.come.notify_one();
        Ok(())
    }

    /// Does the first job of the line (there is one).
    fn step<'a>(&'a self, mut state: MutexGuard<'a, State<J>>, run: &impl Fn(J)) -> MutexGuard<'a, State<J>> {
        let (number, job) = state.jobs.pop_front().expect("a job in the line");
        state.doing.push(number);
        drop(state);
        {
            let _doing = Doing(self, number);
            run(job);
        }
        self.state()
    }

    /// The thread: does the jobs as they come.
    fn work(&self, run: impl Fn(J)) {
        let mut state = self.state();
        loop {
            if !state.jobs.is_empty() {
                state = self.step(state, &run);
            } else if state.ended {
                return;
            } else {
                state = self.come.wait(state).unwrap_or_else(PoisonError::into_inner);
            }
        }
    }

    /// Returns with every job done that was put before the call: does those
    /// nobody has begun and waits for the others. How many it did.
    fn settle(&self, run: impl Fn(J)) -> usize {
        let mut did = 0;
        // (A caller that knows of a job put, by whatever way it knows, finds it
        // counted here, or done.)
        if self.left.load(Acquire) == 0 {
            return did;
        }
        let mut state = self.state();
        let last = state.put;
        loop {
            if state.jobs.front().is_some_and(|&(number, _)| number <= last) {
                state = self.step(state, &run);
                did += 1;
            } else if state.doing.iter().any(|&number| number <= last) {
                state = self.done.wait(state).unwrap_or_else(PoisonError::into_inner);
            } else {
                return did;
            }
        }
    }
}

/// The upload of a closed write lock: its piece is cut, its bytes are not read.
struct Job {
    copy: Arc<Shadow>,
    piece: Piece,
}

// SAFETY: the piece's memory is written only by the thread that does the job, and
// nothing else reads or writes it before the upload is queued; the rest is shared
// between threads as it is.
unsafe impl Send for Job {}

static LINE: Line<Job> = Line::new();

/// Since the last line: uploads handed over, their bytes, those the submitting
/// thread did, and its longest [`settle`] in microseconds.
static COUNTS: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];

fn up(job: Job) {
    super::upload_in_turn(&job.copy, job.piece, Upload::Written, true);
}

/// Hands the upload of a close on `copy`, whose piece is cut, over; or gives
/// the piece back, and the caller reads the bytes itself.
pub(super) fn give(copy: &Arc<Shadow>, piece: Piece) -> Result<(), Piece> {
    if cfg!(feature = "diagnostics") || copy.len < LEAST || !BEHIND.on() || !raised() || !running() {
        return Err(piece);
    }
    LINE.put(Job { copy: copy.clone(), piece }, MOST).map_err(|job| job.piece)?;
    COUNTS[0].fetch_add(1, Relaxed);
    COUNTS[1].fetch_add(copy.len, Relaxed);
    Ok(())
}

/// The uploads of all closes that have returned are queued once this returns.
/// (Whether or not the switch is on: it may have been.) Held meanwhile: the
/// submission lock, which nobody waits for inside a read or a queueing.
pub(super) fn settle() {
    if LINE.left.load(Acquire) == 0 {
        return;
    }
    let since = std::time::Instant::now();
    COUNTS[2].fetch_add(LINE.settle(up) as u64, Relaxed);
    COUNTS[3].fetch_max(since.elapsed().as_micros() as u64, Relaxed);
}

/// Whether the title runs the calling thread at a raised priority: its render
/// thread and those that record its lists, above normal. Its job threads run at
/// the normal one. Not its submitting thread (time critical): it would soon wait
/// for what it handed over. Asked of the system once a thread.
fn raised() -> bool {
    use windows_sys::Win32::System::Threading::{
        GetCurrentThread, GetThreadPriority, THREAD_PRIORITY_ABOVE_NORMAL, THREAD_PRIORITY_HIGHEST,
    };
    thread_local! {
        static RAISED: std::cell::Cell<Option<bool>> = const { std::cell::Cell::new(None) };
    }
    RAISED.with(|raised| {
        raised.get().unwrap_or_else(|| {
            // SAFETY: the calling thread's own handle.
            let priority = unsafe { GetThreadPriority(GetCurrentThread()) };
            let is = (THREAD_PRIORITY_ABOVE_NORMAL..=THREAD_PRIORITY_HIGHEST).contains(&priority);
            raised.set(Some(is));
            is
        })
    })
}

/// Whether the thread is there; the first caller starts it.
fn running() -> bool {
    static STARTED: OnceLock<bool> = OnceLock::new();
    *STARTED.get_or_init(|| {
        let started = std::thread::Builder::new().name("larp-upload".into()).spawn(worker);
        if let Err(e) = &started {
            tracing::warn!("no thread for the uploads of closed write locks ({e}): whoever closes one makes its upload");
        }
        started.is_ok()
    })
}

/// The thread. It never ends; the process ends it.
fn worker() {
    use windows_sys::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_HIGHEST};
    // Over the threads it works for: a read once begun may be waited for by a
    // submission, and there are more of those threads than processors.
    // SAFETY: the priority of this thread only.
    unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST) };
    LINE.work(up);
}

/// For the frame-rate line, per frame since the last one.
pub(super) fn line(frames: f64) {
    let [handed, bytes, own, longest] = COUNTS.each_ref().map(|c| c.swap(0, Relaxed));
    if handed + own == 0 {
        return;
    }
    tracing::debug!(
        "uploads of closed write locks made behind the title's back (LARP_UPLOAD_BEHIND): {:.1} a frame ({:.2} MB), {:.1} \
         of them by the submission that needed them; {:.2} ms the longest a submission took over them",
        handed as f64 / frames,
        bytes as f64 / 1e6 / frames,
        own as f64 / frames,
        longest as f64 / 1e3,
    );
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::AtomicBool;
    use std::time::{Duration, Instant};

    use super::*;

    impl<J> Line<J> {
        fn end(&self) {
            self.state().ended = true;
            self.come.notify_all();
        }
    }

    /// Several closers and as many submissions at once, with the thread there and
    /// the line often full: a job is done once, and by the end of a settle that
    /// began after it was put.
    #[test]
    fn a_submission_goes_on_with_the_uploads_of_all_closes_before_it() {
        const CLOSERS: usize = 4;
        const EACH: usize = 500;
        let line: Line<usize> = Line::new();
        let done: Vec<AtomicBool> = (0..CLOSERS * EACH).map(|_| AtomicBool::new(false)).collect();
        let run = |job: usize| {
            if job % 5 == 0 {
                std::thread::yield_now();
            }
            assert!(!done[job].swap(true, AcqRel), "job {job} was done twice");
        };
        std::thread::scope(|s| {
            let thread = s.spawn(|| line.work(run));
            let closers: Vec<_> = (0..CLOSERS)
                .map(|closer| {
                    let (line, done, run) = (&line, &done, &run);
                    s.spawn(move || {
                        for i in 0..EACH {
                            if let Err(job) = line.put(closer * EACH + i, 6) {
                                run(job);
                            }
                            if i % 3 == closer % 3 {
                                line.settle(run);
                                let mine = &done[closer * EACH..=closer * EACH + i];
                                assert!(mine.iter().all(|d| d.load(Acquire)), "gone on without the upload of a close");
                            }
                        }
                    })
                })
                .collect();
            for closer in closers {
                closer.join().unwrap();
            }
            line.settle(run);
            assert!(done.iter().all(|d| d.load(Acquire)));
            assert_eq!(line.left.load(Acquire), 0);
            line.end();
            thread.join().unwrap();
        });
    }

    #[test]
    fn a_full_line_gives_the_job_back_and_a_settle_empties_it_with_no_thread_there() {
        let line: Line<u32> = Line::new();
        for job in 0..3 {
            assert_eq!(line.put(job, 3), Ok(()));
        }
        assert_eq!(line.put(3, 3), Err(3));
        let order = Mutex::new(Vec::new());
        assert_eq!(line.settle(|job| order.lock().unwrap().push(job)), 3);
        assert_eq!(*order.lock().unwrap(), [0, 1, 2]);
        assert_eq!(line.settle(|_| unreachable!("nothing was left")), 0);
        assert_eq!(line.put(4, 3), Ok(()));
        assert_eq!(line.left.load(Acquire), 1);
    }

    /// `cargo test -p larp-gpu handover_speed -- --ignored --nocapture`: what a frame's
    /// closes cost the render thread (8 of 545 KB and 4 of 250, from memory into
    /// write-combined memory), read by itself and handed over, and how long after the
    /// last close a submission can go on.
    #[test]
    #[ignore = "a measurement"]
    fn handover_speed() {
        use windows_sys::Win32::System::Memory::{MEM_COMMIT, MEM_RESERVE, PAGE_READWRITE, PAGE_WRITECOMBINE, VirtualAlloc};
        const SIZES: [usize; 12] = [545_000, 545_000, 250_000, 545_000, 545_000, 250_000, 545_000, 545_000, 250_000, 545_000, 545_000, 250_000];
        const STRIDE: usize = 1 << 20;
        const FRAMES: usize = 60;
        let title = vec![1u8; 16 * SIZES.len() * STRIDE];
        // SAFETY: new memory of our own, kept to the end of the process.
        let upload = unsafe {
            VirtualAlloc(std::ptr::null(), SIZES.len() * STRIDE, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE | PAGE_WRITECOMBINE)
        } as usize;
        assert_ne!(upload, 0);
        let line: Line<(usize, usize)> = Line::new();
        let read = |(frame, n): (usize, usize)| {
            let from = &title[(frame % 16 * SIZES.len() + n) * STRIDE..][..SIZES[n]];
            // SAFETY: the piece of this close in the memory made above.
            let into = unsafe { std::slice::from_raw_parts_mut((upload + n * STRIDE) as *mut u8, SIZES[n]) };
            assert!(crate::host::read_title(from.as_ptr(), into));
        };
        let mut took = [[Duration::ZERO; 2]; 2];
        std::thread::scope(|s| {
            let thread = s.spawn(|| line.work(read));
            for frame in 0..2 * FRAMES {
                let handed = frame % 2;
                let at = Instant::now();
                for n in 0..SIZES.len() {
                    if handed == 0 {
                        read((frame, n));
                    } else if let Err(job) = line.put((frame, n), MOST) {
                        read(job);
                    }
                }
                took[handed][0] += at.elapsed();
                line.settle(read);
                took[handed][1] += at.elapsed();
            }
            line.end();
            thread.join().unwrap();
        });
        let ms = |way: usize, k: usize| took[way][k].as_secs_f64() * 1e3 / FRAMES as f64;
        println!(
            "a frame's {} closes ({} KB): {:.2} ms of the closing thread read by itself, {:.2} handed over; all up after \
             {:.2} and {:.2}",
            SIZES.len(),
            SIZES.iter().sum::<usize>() / 1000,
            ms(0, 0),
            ms(1, 0),
            ms(0, 1),
            ms(1, 1)
        );
    }
}
