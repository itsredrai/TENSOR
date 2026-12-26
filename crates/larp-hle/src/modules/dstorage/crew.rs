//! TENSOR: many readers, few of them at work.
//!
//! A read waits for the disk far longer than the processor works on it, and
//! the disk answers many at once as fast as one. The four readers of a
//! processor with twelve threads asked it for one block each, and in the
//! scenes that cut from shot to shot the title hands over some thousand
//! blocks at a time and waits for the last of them: 0.47 ms of a block's 0.87
//! were the disk's. Measured on the disk of that PC (NVMe, 32 KB from all
//! over the title's largest file): 4 at once 170 to 310 MB a second, 16 at
//! once 610 to 820.
//!
//! So there are more readers than may work ([`readers`]): all of them ask the
//! disk, and one that has its block waits for its turn ([`turn`]) before it
//! unpacks it, writes it and hands its levels on. No more have their turn
//! than there were readers before, and half as many again while the queue is
//! long ([`LONG`]; no more than half of the processor's threads), so the
//! title's own threads keep their cores.
//!
//! `LARP_DSTORAGE_DEEP=0`: only as many readers take blocks as may work, as
//! before. `LARP_DSTORAGE_BURST=0`: a long queue allows no more. Both can be
//! turned while the title runs. `LARP_DSTORAGE_READERS`: how many there are.

use std::cell::Cell;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::sync::{Condvar, Mutex};

use larp_gpu::live::Live;

use super::census;

static DEEP: Live = Live::new("LARP_DSTORAGE_DEEP", true);
static BURST: Live = Live::new("LARP_DSTORAGE_BURST", true);

/// The most readers there are without being asked for: past this the disk
/// gives no more.
const READERS: usize = 16;
/// Reads waiting for a reader from which on the queue is long.
const LONG: usize = 64;

/// Reads the title submitted that no reader has taken, over every queue.
static WAITING: AtomicUsize = AtomicUsize::new(0);
/// How many may work, and how many while the queue is long.
static MAY_WORK: [AtomicUsize; 2] = [const { AtomicUsize::new(usize::MAX) }; 2];

/// How many readers to start where `workers` may work (`asked`: what the
/// launch says).
pub(super) fn readers(workers: usize, asked: Option<usize>) -> usize {
    asked.unwrap_or_else(|| (workers * 4).min(READERS)).clamp(workers, 64)
}

/// How many may work while the queue is long, of `parallelism` threads.
/// (Where the readers have the efficiency cores for themselves, `apart`, no
/// more than those.)
fn most(workers: usize, parallelism: usize, apart: bool) -> usize {
    if apart { workers } else { (workers + workers.div_ceil(2)).min(parallelism / 2).max(workers) }
}

/// `workers` may work from now on.
pub(super) fn open(workers: usize, parallelism: usize, apart: bool) {
    MAY_WORK[0].store(workers, Relaxed);
    MAY_WORK[1].store(most(workers, parallelism, apart), Relaxed);
}

/// How many may work now.
pub(super) fn may_work() -> usize {
    MAY_WORK[usize::from(WAITING.load(Relaxed) >= LONG && BURST.on())].load(Relaxed)
}

/// Whether the reader `index` takes blocks.
pub(super) fn takes(index: usize) -> bool {
    index < MAY_WORK[0].load(Relaxed) || DEEP.on()
}

/// `reads` wait for a reader now.
pub(super) fn waiting(reads: usize) {
    WAITING.store(reads, Relaxed);
}

struct Turns {
    /// How many have theirs, and how many wait for one.
    taken: Mutex<(usize, usize)>,
    over: Condvar,
}

impl Turns {
    const fn new() -> Turns {
        Turns { taken: Mutex::new((0, 0)), over: Condvar::new() }
    }

    fn take(&self, may_work: impl Fn() -> usize) {
        let mut taken = self.taken.lock().unwrap_or_else(|e| e.into_inner());
        if taken.0 >= may_work() {
            taken.1 += 1;
            taken = census::timed(census::TURN, || {
                self.over.wait_while(taken, |taken| taken.0 >= may_work()).unwrap_or_else(|e| e.into_inner())
            });
            taken.1 -= 1;
        }
        taken.0 += 1;
        // (More may work than when the others began to wait.)
        if taken.1 > 0 && taken.0 < may_work() {
            self.over.notify_one();
        }
    }

    fn give_back(&self) {
        let mut taken = self.taken.lock().unwrap_or_else(|e| e.into_inner());
        taken.0 -= 1;
        if taken.1 > 0 {
            self.over.notify_one();
        }
    }
}

static TURNS: Turns = Turns::new();

thread_local! {
    /// Whether this reader has its turn.
    static HAS: Cell<bool> = const { Cell::new(false) };
}

/// On a reader: what follows is the processor's work, until its [`Block`]
/// goes. Waits for its turn, unless it has it already.
pub(super) fn turn() {
    if !HAS.replace(true) {
        TURNS.take(may_work);
    }
}

/// A block a reader runs; its turn goes with it.
pub(super) struct Block;

impl Drop for Block {
    fn drop(&mut self) {
        if HAS.replace(false) {
            TURNS.give_back();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn there_are_four_readers_to_one_that_works_and_sixteen_at_most() {
        assert_eq!([1, 2, 4, 6, 16, 24].map(|n| readers(n, None)), [4, 8, 16, 16, 16, 24]);
        assert_eq!([Some(1), Some(10), Some(500)].map(|asked| readers(4, asked)), [4, 10, 64]);
    }

    #[test]
    fn a_long_queue_allows_half_as_many_again_and_half_of_the_processor_at_most() {
        assert_eq!(most(4, 12, false), 6);
        assert_eq!(most(4, 8, false), 4);
        assert_eq!(most(3, 8, false), 4);
        assert_eq!(most(2, 4, false), 2);
        assert_eq!(most(12, 16, false), 12);
        assert_eq!(most(4, 32, false), 6);
        assert_eq!(most(6, 20, true), 6);
    }

    #[test]
    fn no_more_work_at_once_than_may_and_all_get_their_turn() {
        static HERE: Turns = Turns::new();
        static AT_WORK: AtomicUsize = AtomicUsize::new(0);
        static MOST: AtomicUsize = AtomicUsize::new(0);
        static MAY: AtomicUsize = AtomicUsize::new(2);
        let block = || {
            HERE.take(|| MAY.load(Relaxed));
            MOST.fetch_max(AT_WORK.fetch_add(1, Relaxed) + 1, Relaxed);
            std::thread::sleep(Duration::from_millis(1));
            AT_WORK.fetch_sub(1, Relaxed);
            HERE.give_back();
        };
        let all = || {
            std::thread::scope(|scope| {
                for _ in 0..12 {
                    scope.spawn(|| (0..10).for_each(|_| block()));
                }
            });
        };
        all();
        assert_eq!(MOST.load(Relaxed), 2);
        // More may from now on, and those that wait hear of it.
        MAY.store(5, Relaxed);
        all();
        let most = MOST.load(Relaxed);
        assert!((3..=5).contains(&most), "{most}");
        assert_eq!(*HERE.taken.lock().unwrap(), (0, 0));
    }

    #[test]
    fn a_turn_is_taken_once_for_a_block_and_goes_with_it() {
        let taken = || HAS.get();
        {
            let _block = Block;
            assert!(!taken());
            turn();
            turn();
            assert!(taken());
        }
        assert!(!taken());
    }
}
