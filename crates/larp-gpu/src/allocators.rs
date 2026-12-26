//! The host's command allocators, shared by the lists a thread records one
//! after another in a frame.
//!
//! D3D12's rules: an allocator backs any number of lists, but only one of
//! them may be recording at a time; it may be reset only once the card
//! runs no list recorded from it; a list may be reset onto any allocator of
//! its type once it is closed, its earlier submission still running or
//! not. Its memory grows with what is recorded and is reused, not given
//! back, at its reset.
//!
//! So an allocator is taken by a thread for the frame (`crate::queue`'s
//! presents) it is taken in, and every list that thread opens in that frame
//! records from it while no other list is recording from it (a second list
//! the thread has open at the same time takes a second allocator). Each
//! list opened on it holds a [`Lease`] until its recording is done with:
//! the list is opened again (its submission has finished by then), given
//! back once its flight has landed, or dropped. When the frame has moved on
//! and every lease is back, the allocator is reset and kept for the next
//! thread that needs one. The lists the card may still run hold their
//! leases, and only those: that is what keeps an allocator from being reset
//! under them, whichever thread recorded, submitted or landed them.
//!
//! TENSOR: an allocator keeps the memory of the most that was ever recorded
//! from it (on a GTX 1650 about 1 KiB of the card's and 0.7 KiB of the PC's
//! for a dispatch), and lists of one command and of a thousand take turns
//! on them, so each of the 176 alive came to hold what the longest lists
//! need. One that held more than [`limit`] commands is therefore let go
//! instead of reset, and a new one made in its place ([`tidy`]): the driver
//! keeps the memory and gives it to whichever allocator grows next, and all
//! of them together hold about what the frames in flight recorded. A list
//! that is to lie idle leaves such an allocator ([`Lease::leave`]). Only on
//! a card that is short of memory, or of what the processor sees of it
//! ([`short`]).
//!
//! TENSOR: with all of them kept they still come to hold more for as long as
//! the game is played, by the rare heavy frames: the driver's small pieces on
//! the card were 21 to 31 MB a few minutes into 22 runs, 57 at the most after
//! changes of the upscaler's mode, and 98 after 50 minutes. So one in use for
//! [`LIVES`] is made anew, a few a second, on the thread nothing waits for
//! ([`renew_old`]).

use std::cell::RefCell;
use std::sync::atomic::{
    AtomicBool, AtomicU32, AtomicU64,
    Ordering::{Acquire, Relaxed, Release},
};
use std::sync::{Arc, Mutex, OnceLock};

use windows::Win32::Graphics::Direct3D12::*;

/// The kinds of allocator: direct lists, copy queue lists, and compute queue lists.
pub(crate) const DIRECT: usize = 0;
pub(crate) const COPY: usize = 1;
pub(crate) const COMPUTE: usize = 2;
const KINDS: [D3D12_COMMAND_LIST_TYPE; 3] = [
    D3D12_COMMAND_LIST_TYPE_DIRECT,
    D3D12_COMMAND_LIST_TYPE_COPY,
    D3D12_COMMAND_LIST_TYPE_COMPUTE,
];

/// One allocator and what it is used for.
struct Pooled {
    allocator: ID3D12CommandAllocator,
    kind: usize,
    /// An exclusive native recording. Check busy allocators without
    /// acquiring their lease-state locks.
    recording: AtomicBool,
    fill: Fill,
    /// TENSOR: when it was first taken ([`clock`]), 0 before that ([`old`]).
    since: AtomicU64,
    state: Mutex<State>,
}

// SAFETY: D3D12 allocators may be used from any thread; every use of this
// one (a list opened on it, its reset) is claimed under `state` first, so
// two threads never use it at once.
unsafe impl Send for Pooled {}
// SAFETY: as above.
unsafe impl Sync for Pooled {}

#[derive(Default)]
struct State {
    /// Leases out: lists recorded from it since its reset whose recording
    /// is not done with.
    leases: u32,
    /// In a thread's allocators for the frame ([`Taken`]): lists may still
    /// be opened on it.
    taken: bool,
    /// The last frame a list was opened on it, for the counts.
    frame: u64,
}

/// TENSOR: how much is in an allocator, in commands of the title's lists
/// (draws, dispatches, copies, not barriers: what `crate::host::HostList`
/// counts as it records them). Changed by the one list recording from the
/// allocator, as it closes, and at the allocator's reset.
#[derive(Default)]
struct Fill {
    /// Since its reset.
    now: AtomicU32,
    /// The most there was at once: what its memory goes by, as a reset
    /// gives none of it back.
    most: AtomicU32,
}

impl Fill {
    /// `commands` more are in it: by how much the most went up.
    fn add(&self, commands: u32) -> u32 {
        let now = self.now.load(Relaxed).saturating_add(commands);
        let most = self.most.load(Relaxed);
        self.now.store(now, Relaxed);
        if now > most {
            self.most.store(now, Relaxed);
        }
        now.saturating_sub(most)
    }

    /// The allocator was reset.
    fn empty(&self) {
        self.now.store(0, Relaxed);
    }

    fn most(&self) -> u32 {
        self.most.load(Relaxed)
    }
}

impl Drop for Pooled {
    fn drop(&mut self) {
        COUNTS[ALIVE].fetch_sub(1, Relaxed);
        COUNTS[HELD].fetch_sub(u64::from(self.fill.most()), Relaxed);
    }
}

/// What a list holds of the allocator it was opened on, until its recording
/// is done with: dropped, it gives the allocator back.
pub(crate) struct Lease {
    pooled: Arc<Pooled>,
    /// The list is recording (opened and not closed yet).
    recording: AtomicBool,
}

impl Lease {
    /// The list was closed: the allocator may take another list.
    pub(crate) fn closed(&self) {
        self.closed_with(0);
    }

    /// TENSOR: [`Lease::closed`] for a list `commands` were recorded into
    /// ([`Fill`]).
    pub(crate) fn closed_with(&self, commands: u32) {
        if self.recording.swap(false, Relaxed) {
            let grown = self.pooled.fill.add(commands);
            COUNTS[HELD].fetch_add(u64::from(grown), Relaxed);
            COUNTS[COMMANDS].fetch_add(u64::from(commands), Relaxed);
            self.pooled.recording.store(false, Release);
        }
    }

    /// TENSOR: gives the allocator back, as a drop does, once `list`, closed
    /// and about to lie idle, is off it: opened on one that holds nothing and
    /// closed again. Microsoft's runtime keeps the allocator a list was last
    /// opened on until the list is opened on another (closing it changes
    /// nothing): one let go of ([`tidy`]) would live on with all its memory
    /// until the last of the lists it took is used again, seconds later or
    /// never, and end on the thread that records that list.
    pub(crate) fn leave(self, list: &ID3D12GraphicsCommandList) {
        // (Where none is let go of for what it holds the list may stay, and where one is made anew for its age, on one that is
        // not near its end: a list idle for longer than the rest of it keeps one let go of till its next use. With a limit it
        // always leaves: one that holds little now is taken again, holds too much and is let go of, and the list would keep it
        // all the same. In a drive of 15 minutes the driver held 457 MB of the card so, and 348 where every list left.)
        let near = old(self.pooled.since.load(Relaxed), clock(), lives() / 4 * 3);
        if (limit() == 0 && !near) || self.recording.load(Relaxed) {
            return;
        }
        let kind = self.pooled.kind;
        let mut nothing = NOTHING[kind].lock().unwrap_or_else(|e| e.into_inner());
        if nothing.is_none() {
            *nothing = make(kind).ok();
        }
        // (With none to be had the list stays where it is.)
        let Some(empty) = &*nothing else { return };
        // SAFETY: a closed list of ours whose recording is done with, onto an
        // allocator of its type that no other list records from (the lock)
        // and the card runs nothing from.
        let left = unsafe {
            list.Reset(&empty.allocator, None)
                .and_then(|()| list.Close())
                .and_then(|()| empty.allocator.Reset())
        };
        if let Err(e) = left {
            crate::host::fail(format_args!("a host command list given back did not leave its allocator ({e})"));
        }
    }
}

impl Drop for Lease {
    fn drop(&mut self) {
        let mut state = lock(&self.pooled);
        if *self.recording.get_mut() {
            self.pooled.recording.store(false, Release);
        }
        state.leases -= 1;
        if state.leases == 0 && !state.taken {
            drop(state);
            free(self.pooled.clone());
        }
    }
}

fn lock(pooled: &Pooled) -> std::sync::MutexGuard<'_, State> {
    pooled.state.lock().unwrap_or_else(|e| e.into_inner())
}

/// Allocators reset, with no list recorded from them, by kind. TENSOR: with
/// a [`limit`] they lie by what they hold ([`Fill`]), the most last, where
/// [`take`] takes them: the others then need not grow.
static FREE: Mutex<[Vec<Arc<Pooled>>; 3]> = Mutex::new([Vec::new(), Vec::new(), Vec::new()]);

/// TENSOR: allocators no lease and no thread holds that held too much
/// ([`limit`]), until [`tidy`].
static FULL: Mutex<Vec<Arc<Pooled>>> = Mutex::new(Vec::new());
/// With so many in [`FULL`] the thread that adds one tidies: without
/// `crate::host::late` no other thread does.
const FULL_MOST: usize = 64;

/// TENSOR: of each kind an allocator nothing is ever run from, made when it
/// is first needed: where idle lists are left ([`Lease::leave`]).
static NOTHING: [Mutex<Option<Arc<Pooled>>>; 3] = [const { Mutex::new(None) }; 3];

/// TENSOR: the most commands an allocator may have held and still be reset
/// and kept. In a model run over twelve captured frames of the city (a
/// hundred lists with work in each, of 1 to 1,300 draws and dispatches,
/// 10,000 a frame) allocators that are all kept hold the memory of 200,000
/// to 290,000 commands, a third of them dispatches. Let go above 384 they
/// hold 26,000 to 40,000 and seven a frame are made anew; above 256 20,000
/// to 31,000 and twelve; above 512 31,000 to 48,000 and five.
const KEPT_MOST: u32 = 384;

/// The switch for the bench, live: off, every one is kept.
static LIMITED: crate::live::Live = crate::live::Live::new("LARP_ALLOCATORS_LIMITED", true);

/// TENSOR: the number of commands `LARP_SMALL_ALLOCATORS` names, [`KEPT_MOST`]
/// for `1` or `on` and, where it is not set, on a card that is [`short`]; 0
/// (`0` or `off`, and on the other cards): every allocator is kept. In two
/// drives of a quarter of an hour, the same way, the driver held 351 MB of a
/// GTX 1650's memory with it, no more from the sixth minute on, and 440
/// without, more with every minute; of its pieces the processor sees 5 of
/// 64 KB for 1,188.
fn limit() -> u32 {
    static LIMIT: OnceLock<u32> = OnceLock::new();
    if !LIMITED.on() {
        return 0;
    }
    *LIMIT.get_or_init(|| {
        let short = crate::host::host().is_none_or(|h| short(h.adapter_memory(), h.card_mapped_supported()));
        let limit = limit_of(std::env::var("LARP_SMALL_ALLOCATORS").ok().as_deref(), short);
        tracing::info!(
            limit,
            "command allocators: one that held more commands than this is let go, not kept (LARP_SMALL_ALLOCATORS; 0: all are kept)"
        );
        limit
    })
}

/// Whether what the allocators hold is missed on a card with `memory` bytes of its own: there is little of it, or the
/// processor sees 256 MB of it alone (`!whole`: no resizable BAR), in which the driver's pieces take the place of what
/// is written there in every frame.
fn short(memory: u64, whole: bool) -> bool {
    memory < 7 << 30 || !whole
}

fn limit_of(asked: Option<&str>, short: bool) -> u32 {
    match asked.map(str::trim) {
        None | Some("") => if short { KEPT_MOST } else { 0 },
        Some(v) if v == "0" || v.eq_ignore_ascii_case("off") => 0,
        Some(v) => v.parse::<u32>().ok().filter(|&n| n > 1).unwrap_or(KEPT_MOST),
    }
}

/// Whether an allocator that held `most` commands is let go at `limit`.
fn too_much(most: u32, limit: u32) -> bool {
    limit != 0 && most > limit
}

/// TENSOR: how long an allocator is kept from the first it was taken, and the
/// least time between two made anew, in milliseconds: the 180 of them are none
/// older than three minutes ([`renew_old`]).
const LIVES: u64 = 120_000;
const RENEWED_EVERY: u64 = 250;

/// TENSOR: [`LIVES`], or the seconds `LARP_ALLOCATOR_S` names, in
/// milliseconds; 0: an allocator is kept for good.
fn lives() -> u64 {
    static ASKED: OnceLock<u64> = OnceLock::new();
    *ASKED.get_or_init(|| {
        let asked = std::env::var("LARP_ALLOCATOR_S").ok();
        let lives = asked.and_then(|v| v.trim().parse::<u64>().ok()).map_or(LIVES, |s| s.saturating_mul(1000));
        tracing::info!(
            seconds = lives / 1000,
            "command allocators: one in use for longer than this is made anew (LARP_ALLOCATOR_S; 0: kept for good)"
        );
        lives
    })
}

/// Milliseconds since this was first asked, and one: never 0.
fn clock() -> u64 {
    static START: OnceLock<std::time::Instant> = OnceLock::new();
    START.get_or_init(std::time::Instant::now).elapsed().as_millis() as u64 + 1
}

/// Whether an allocator first taken at `since` (0: never yet, it holds
/// nothing) is made anew at `now`.
fn old(since: u64, now: u64, lives: u64) -> bool {
    lives != 0 && since != 0 && now.saturating_sub(since) > lives
}

/// TENSOR: makes one allocator anew that lies free and is [`old`], if none was
/// for [`RENEWED_EVERY`]. The longest idle lie first in [`FREE`] and go
/// first: no list would bring those back to [`free`]. A free one is reset, the
/// card runs nothing from it, and no idle list keeps it alive
/// ([`Lease::leave`]).
fn renew_old() {
    static RENEWED: AtomicU64 = AtomicU64::new(0);
    let (now, lives) = (clock(), lives());
    let then = RENEWED.load(Relaxed);
    if lives == 0
        || now.saturating_sub(then) < RENEWED_EVERY
        || RENEWED.compare_exchange(then, now, Relaxed, Relaxed).is_err()
    {
        return;
    }
    let found = {
        let mut free = FREE.lock().unwrap_or_else(|e| e.into_inner());
        free.iter_mut().find_map(|kind| {
            let at = kind.iter().position(|p| old(p.since.load(Relaxed), now, lives))?;
            Some(kind.remove(at))
        })
    };
    let Some(pooled) = found else { return };
    let kind = pooled.kind;
    // The old one first, as in [`tidy`].
    drop(pooled);
    COUNTS[LET_GO].fetch_add(1, Relaxed);
    if let Ok(new) = make(kind) {
        // It holds nothing: first, for a frame that needs more of them.
        FREE.lock().unwrap_or_else(|e| e.into_inner())[kind].insert(0, new);
    }
}

/// TENSOR: lets go of the allocators in [`FULL`] and makes as many new ones
/// for [`FREE`]. For the thread that takes landed lists back
/// (`crate::host`'s lander), which nothing waits for: a thread that records
/// finds the new ones made.
pub(crate) fn tidy() {
    let full = std::mem::take(&mut *FULL.lock().unwrap_or_else(|e| e.into_inner()));
    for pooled in full {
        let kind = pooled.kind;
        // The old one first: the driver has its memory for the next to grow.
        // (No idle list keeps it alive: [`Lease::leave`].)
        drop(pooled);
        COUNTS[LET_GO].fetch_add(1, Relaxed);
        // (If none can be made, the list that finds none kept asks again,
        // and says so.)
        if let Ok(new) = make(kind) {
            keep(new);
        }
    }
    renew_old();
}

/// Puts an empty allocator with the free ones of its kind.
fn keep(pooled: Arc<Pooled>) {
    let most = pooled.fill.most();
    let mut free = FREE.lock().unwrap_or_else(|e| e.into_inner());
    let free = &mut free[pooled.kind];
    let at = if limit() == 0 { free.len() } else { free.partition_point(|p| p.fill.most() <= most) };
    free.insert(at, pooled);
}

/// Resets an allocator no lease and no thread holds and keeps it for reuse.
/// (Nothing else can reach it: no thread takes it, no list is on it.)
/// TENSOR: one that held too much goes to [`tidy`] instead.
fn free(pooled: Arc<Pooled>) {
    if too_much(pooled.fill.most(), limit()) {
        let waiting = {
            let mut full = FULL.lock().unwrap_or_else(|e| e.into_inner());
            full.push(pooled);
            full.len()
        };
        if waiting >= FULL_MOST {
            tidy();
        }
        return;
    }
    // SAFETY: every list recorded from it since its reset gave its lease
    // back: none is recording, and none the card may still run.
    if let Err(e) = unsafe { pooled.allocator.Reset() } {
        crate::host::fail(format_args!("a command allocator did not reset ({e})"));
    }
    COUNTS[RESET].fetch_add(1, Relaxed);
    pooled.fill.empty();
    keep(pooled);
}

/// A thread's allocators for the frame, by kind.
struct Taken {
    frame: u64,
    by_kind: [Vec<Arc<Pooled>>; 3],
}

fn drain_preserving_capacity<T>(items: &mut Vec<T>, mut consume: impl FnMut(T)) {
    for item in items.drain(..) {
        consume(item);
    }
}

#[cfg(test)]
mod tests {
    use super::{Fill, KEPT_MOST, drain_preserving_capacity, limit_of, old, short, too_much};

    #[test]
    fn an_allocator_holds_the_most_that_was_in_it_at_once() {
        let fill = Fill::default();
        assert_eq!(fill.add(40), 40);
        assert_eq!(fill.add(60), 60);
        fill.empty();
        assert_eq!(fill.most(), 100);
        // What fits in the memory it kept adds none.
        assert_eq!(fill.add(30), 0);
        assert_eq!(fill.add(90), 20);
        assert_eq!(fill.most(), 120);
    }

    #[test]
    fn only_an_allocator_over_the_limit_is_let_go() {
        assert!(!too_much(0, 384));
        assert!(!too_much(384, 384));
        assert!(too_much(385, 384));
        // The switch off: every one is kept.
        assert!(!too_much(u32::MAX, 0));
    }

    #[test]
    fn an_allocator_is_old_by_when_it_was_first_taken() {
        assert!(!old(1, 120_001, 120_000));
        assert!(old(1, 120_002, 120_000));
        // Never taken, it holds nothing; the switch off: kept for good.
        assert!(!old(0, 900_000, 120_000));
        assert!(!old(1, u64::MAX, 0));
    }

    #[test]
    fn the_switch_is_on_off_or_a_number_of_commands() {
        for card in [true, false] {
            for v in [Some("1"), Some("on")] {
                assert_eq!(limit_of(v, card), KEPT_MOST, "{v:?}");
            }
            for v in [Some("0"), Some(" 0 "), Some("off"), Some("OFF")] {
                assert_eq!(limit_of(v, card), 0, "{v:?}");
            }
            assert_eq!(limit_of(Some("128 "), card), 128);
        }
        // Not set: by the card.
        assert_eq!([None, Some("")].map(|v| [true, false].map(|card| limit_of(v, card))), [[KEPT_MOST, 0]; 2]);
        // A small one, one whose memory the processor sees 256 MB of, and one that is neither.
        assert!(short(4 << 30, true) && short(8 << 30, false) && !short(8 << 30, true));
    }

    #[test]
    fn draining_allocators_keeps_the_per_kind_vector_allocation() {
        let mut allocators = Vec::with_capacity(8);
        allocators.extend([1, 2, 3]);
        let allocation = allocators.as_ptr();
        let capacity = allocators.capacity();
        let mut released = Vec::new();

        drain_preserving_capacity(&mut allocators, |allocator| released.push(allocator));

        assert_eq!(released, [1, 2, 3]);
        assert!(allocators.is_empty());
        assert_eq!(allocators.as_ptr(), allocation);
        assert_eq!(allocators.capacity(), capacity);
    }
}

impl Taken {
    /// The frame moved on (or the thread ends): its allocators take no
    /// more lists, and those with no lease out are reset.
    fn let_go(&mut self) {
        for kind in &mut self.by_kind {
            drain_preserving_capacity(kind, |pooled| {
                let mut state = lock(&pooled);
                state.taken = false;
                if state.leases == 0 {
                    drop(state);
                    free(pooled);
                }
            });
        }
    }
}

impl Drop for Taken {
    fn drop(&mut self) {
        self.let_go();
    }
}

thread_local! {
    static TAKEN: RefCell<Taken> = const { RefCell::new(Taken { frame: 0, by_kind: [Vec::new(), Vec::new(), Vec::new()] }) };
}

/// Opens a list on an allocator of `kind` of this thread's (`with` resets a
/// list onto it, or makes one on it): the lease it holds, and what `with`
/// gave.
fn open_with<T>(
    kind: usize,
    with: impl FnOnce(&ID3D12CommandAllocator) -> windows::core::Result<T>,
) -> windows::core::Result<(Lease, T)> {
    let frame = crate::queue::presented();
    let pooled = TAKEN
        .try_with(|taken| -> windows::core::Result<Arc<Pooled>> {
            let mut taken = taken.borrow_mut();
            if taken.frame != frame {
                taken.let_go();
                taken.frame = frame;
            }
            let found = taken.by_kind[kind].iter().rev().find(|p| claim(p, frame)).cloned();
            match found {
                Some(p) => Ok(p),
                None => {
                    let p = take(kind, true)?;
                    claim(&p, frame);
                    taken.by_kind[kind].push(p.clone());
                    Ok(p)
                }
            }
        })
        .unwrap_or_else(|_| {
            // The thread is ending: one allocator for this list alone.
            let p = take(kind, false)?;
            claim(&p, frame);
            Ok(p)
        })?;
    let lease = Lease { pooled, recording: AtomicBool::new(true) };
    COUNTS[LISTS].fetch_add(1, Relaxed);
    let made = with(&lease.pooled.allocator)?;
    Ok((lease, made))
}

/// Claims `pooled` for a list to record on, if none is recording on it.
fn claim(pooled: &Pooled, frame: u64) -> bool {
    if pooled.recording.load(Relaxed) || pooled.recording.swap(true, Acquire) {
        return false;
    }
    let mut state = lock(pooled);
    state.leases += 1;
    if state.frame != frame {
        state.frame = frame;
        COUNTS[USED].fetch_add(1, Relaxed);
    }
    true
}

/// A new allocator of `kind`.
fn make(kind: usize) -> windows::core::Result<Arc<Pooled>> {
    let Some(host) = crate::host::host() else {
        return Err(windows::core::Error::empty());
    };
    crate::made::at(if kind == COPY { "copy command allocator" } else { "command allocator" }, 0);
    // SAFETY: plain object creation.
    let allocator: ID3D12CommandAllocator = unsafe { host.device.CreateCommandAllocator(KINDS[kind]) }?;
    COUNTS[ALIVE].fetch_add(1, Relaxed);
    Ok(Arc::new(Pooled {
        allocator,
        kind,
        recording: AtomicBool::new(false),
        fill: Fill::default(),
        since: AtomicU64::new(0),
        state: Mutex::default(),
    }))
}

/// A reset allocator of `kind`, kept or made, taken by a thread (`taken`)
/// or by one list alone.
fn take(kind: usize, taken: bool) -> windows::core::Result<Arc<Pooled>> {
    let kept = FREE.lock().unwrap_or_else(|e| e.into_inner())[kind].pop();
    let pooled = match kept {
        Some(p) => p,
        None => make(kind)?,
    };
    lock(&pooled).taken = taken;
    if pooled.since.load(Relaxed) == 0 {
        pooled.since.store(clock(), Relaxed);
    }
    Ok(pooled)
}

/// Opens the closed list `list`, of `kind`, for recording on one of this
/// thread's allocators: the lease it holds until its recording is done
/// with. The list's earlier submission need not have finished.
pub(crate) fn open(kind: usize, list: &ID3D12GraphicsCommandList) -> windows::core::Result<Lease> {
    // SAFETY: a closed list of ours, onto an allocator of its type no other
    // list is recording on.
    open_with(kind, |allocator| unsafe { list.Reset(allocator, None) }).map(|(lease, ())| lease)
}

/// A new list of `kind`, open for recording on one of this thread's
/// allocators, and its lease.
pub(crate) fn create(kind: usize, device: &ID3D12Device) -> windows::core::Result<(Lease, ID3D12GraphicsCommandList)> {
    // SAFETY: plain object creation, on an allocator of its type no other
    // list is recording on.
    open_with(kind, |allocator| unsafe { device.CreateCommandList(0, KINDS[kind], allocator, None) })
}

/// A new list of `kind`, closed, on no allocator ([`open`] opens it).
pub(crate) fn closed_list(kind: usize, device: &ID3D12Device) -> windows::core::Result<ID3D12GraphicsCommandList> {
    use windows::core::Interface;
    // SAFETY: plain object creation.
    unsafe { device.cast::<ID3D12Device4>()?.CreateCommandList1(0, KINDS[kind], D3D12_COMMAND_LIST_FLAG_NONE) }
}

const USED: usize = 0;
const RESET: usize = 1;
const LISTS: usize = 2;
const SKIPPED: usize = 3;
const ALIVE: usize = 4;
const LET_GO: usize = 5;
const COMMANDS: usize = 6;
const HELD: usize = 7;
/// Since the last report: allocators a list was opened on in a frame
/// (counted once a frame each), allocator resets, lists opened on them,
/// host lists a submission did not send as they held nothing
/// ([`skipped`]); and allocators alive. TENSOR: allocators let go
/// ([`tidy`]) and commands recorded since the last report; and the commands
/// the allocators alive hold the memory of ([`Fill`]).
static COUNTS: [AtomicU64; 8] = [const { AtomicU64::new(0) }; 8];

/// TENSOR: the allocators alive, and the commands they hold the memory of
/// (for the card memory's line, `crate::cardmem`).
pub(crate) fn held() -> [u64; 2] {
    [ALIVE, HELD].map(|i| COUNTS[i].load(Relaxed))
}

/// A submission did not send a host list: it was given back with nothing
/// recorded since (a title list submitted again with no reset).
pub(crate) fn skipped() {
    COUNTS[SKIPPED].fetch_add(1, Relaxed);
}

/// Since the last report (diagnostics): host lists sent that hold no work
/// by `crate::host::HostList::untouched` (no draw, dispatch, copy, clear,
/// texture state or bottom-of-pipe write; barriers on no texture and state
/// alone do not count).
#[cfg(feature = "diagnostics")]
static UNTOUCHED: AtomicU64 = AtomicU64::new(0);

/// A host list with no work by that measure was sent (diagnostics).
#[cfg(feature = "diagnostics")]
pub(crate) fn sent_untouched() {
    UNTOUCHED.fetch_add(1, Relaxed);
}

/// The report's line, per frame (every build, beside the host objects
/// made). TENSOR: over the frames since the last line, as the counts are:
/// the line comes every five seconds, and divided by the frames of the last
/// one its figures came out five times too high.
pub(crate) fn log() {
    static SEEN: AtomicU64 = AtomicU64::new(0);
    let now = crate::queue::presented();
    let frames = now.saturating_sub(SEEN.swap(now, Relaxed)).max(1) as f64;
    let [used, reset, lists, skipped, let_go, commands] =
        [USED, RESET, LISTS, SKIPPED, LET_GO, COMMANDS].map(|i| COUNTS[i].swap(0, Relaxed));
    let [alive, holding] = held();
    let free = FREE.lock().unwrap_or_else(|e| e.into_inner()).iter().map(Vec::len).sum::<usize>();
    #[cfg(feature = "diagnostics")]
    let untouched = format!(
        "; host lists sent that hold no work (no draw, dispatch, copy, clear, texture state or bottom-of-pipe write) {:.1}",
        UNTOUCHED.swap(0, Relaxed) as f64 / frames
    );
    #[cfg(not(feature = "diagnostics"))]
    let untouched = "";
    tracing::debug!(
        "command allocators a frame: {:.1} recorded into, {:.1} lists opened on them ({:.1} an allocator), {:.1} reset, \
         {:.2} let go for new ones (held over {} commands, or in use over {} s); {alive} alive, {free} of them \
         reset and free; \
         {:.0} commands recorded a frame, the memory of {holding} held (a dispatch takes about 1 KiB of the card's); \
         host lists not sent as they held nothing {:.1}{untouched}",
        used as f64 / frames,
        lists as f64 / frames,
        lists as f64 / used.max(1) as f64,
        reset as f64 / frames,
        let_go as f64 / frames,
        limit(),
        lives() / 1000,
        commands as f64 / frames,
        skipped as f64 / frames,
    );
}
