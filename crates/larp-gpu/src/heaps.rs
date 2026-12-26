//! Host buffers cut from heaps of ours, for the buffers a frame makes and
//! lets go.
//!
//! A committed buffer is an allocation of the graphics kernel's on
//! Microsoft's runtime (`crate::made`): made and freed every frame by the
//! hundred, they keep the card at paging work. A placed buffer is a piece of
//! a heap that stays: making one maps nothing, and letting it go gives its
//! piece back for the next. vkd3d-proton cuts its buffers so by itself.
//!
//! A piece is whole multiples of 64 KiB, the alignment D3D12 places a
//! buffer on; it is given back when the host destroys the buffer, by a
//! private-data object of the buffer's that the host releases then (as
//! `crate::host`'s `Gone`). The layer lets a buffer go only once the
//! submissions that name it have finished (`crate::host::retire`, a list's
//! reset), so a piece is never taken again while the card may use it.
//!
//! What a piece holds when it is taken again is what the buffer before it
//! held: a committed buffer starts zeroed, a placed one does not. So only
//! buffers whose taker writes every byte it reads later are cut here: upload
//! memory the CPU fills, read-back buffers a copy fills, ray tracing's
//! structures, scratch, decoded inputs, instance arrays and compacted sizes
//! (zeroed by their maker), and a list's indirect arguments. Host copies of
//! title memory, which are read where nothing was written, stay committed
//! (the fed graphics heap's is placed over a heap of its own, new and
//! zeroed: `Host::uav_buffer_in_heap`).
//!
//! A piece may also be taken with no buffer in it ([`Tiles`]): the memory
//! that tiles of a reserved buffer are mapped to, ray tracing's structure
//! memory and positions' pool (`crate::sparse`), whose takers write every
//! byte before it is read too. Those two never move and lie in small card
//! heaps of their own ([`Kind::CardTilesFixed`], [`FIXED_TILE_HEAP`]).
//!
//! **Heaps go back.** A piece is taken from the fullest heap that has room
//! for it, so that pieces gather in few heaps and the others empty. A heap
//! with every piece free is released, but for one spare of each kind kept
//! empty for the next buffers (uploads keep a bounded burst reserve): made and let go every frame, they would
//! otherwise make and release a heap at the boundary. When memory use
//! reaches the target on a tight-budget card, the sweep can release a card
//! spare that has stayed empty for several seconds. A heap's number stays
//! its own while it lives (pieces name it); a released
//! one's number is taken by the next heap made. Releasing is safe once every
//! piece is free: a buffer's piece is given back when the host destroys the
//! buffer, and a [`Tiles`] only once no tile is mapped to it and no
//! submission may use it.
//!
//! **The lock.** `POOLS` protects the table of heaps and their free pieces.
//! The driver call that makes a heap is made outside the pool lock; the heap is
//! installed under the lock afterwards, its number looked for again there
//! ([`take`]). A heap is released after the lock is let go ([`put_back`]).
//! A taker that holds a lock of its own has the heap made before it takes that
//! ([`ready_for`]).

use std::collections::BTreeMap;
use std::ffi::c_void;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
use windows::core::{GUID, HRESULT, IUnknown, Interface};

/// A heap's size, and the largest buffer cut from one (larger ones are
/// committed, as before).
const HEAP: u64 = 128 << 20;
const MOST: u64 = 32 << 20;
/// What a buffer is placed on (`D3D12_DEFAULT_RESOURCE_PLACEMENT_ALIGNMENT`).
const STEP: u64 = 64 << 10;
/// Let buffers made every frame keep reusing the spare under pressure.
const SPARE_IDLE_MS: u64 = 5_000;

/// A heap's size for [`Kind::CardTilesFixed`]. Port of the standalone
/// fixed-heap sizing of LarpCity PR #5692 (commit `15e0c686`), without the
/// PR's chunk moves. Its chunks are the ray tracing structures' single
/// tiles (`crate::rt` `BLOCK_CHUNK`, 64 KiB) and the positions' pool's
/// 1 MiB (`crate::rt` `POOL_CHUNK`), let go in no order and never moved, so
/// a heap goes back only once its last chunk does. Among the frame's
/// buffers in the card's [`HEAP`]s they kept those from emptying; in heaps
/// of 16 MiB of their own a 6 GB card still kept 13 of them with 125-145 MB
/// free after the world loaded. In 4 MiB heaps: 39 heaps holding 15-38 MB
/// free, about 90 MB back to the texture streamer, fps unchanged (#5692).
pub(crate) const FIXED_TILE_HEAP: u64 = 4 << 20;

/// TENSOR: the size those heaps are made in: `LARP_PIECE_HEAP_MB`, 1, 2 or 4; [`FIXED_TILE_HEAP`] unless set. In smaller
/// ones less stays free beside streamed geometry's chunks, and there are more of them, each named by every submission.
fn fixed_heap() -> u64 {
    static SIZE: std::sync::OnceLock<u64> = std::sync::OnceLock::new();
    *SIZE.get_or_init(|| fixed_heap_of(std::env::var("LARP_PIECE_HEAP_MB").ok().as_deref()))
}

fn fixed_heap_of(asked: Option<&str>) -> u64 {
    asked.and_then(|v| v.trim().parse::<u64>().ok()).filter(|mb| [1, 2, 4].contains(mb)).map_or(FIXED_TILE_HEAP, |mb| mb << 20)
}

/// TENSOR: the bytes of those heaps, and what of them no chunk holds, for the line of the card's memory.
pub(crate) fn fixed_heaps_free() -> [u64; 2] {
    pools()[Kind::CardTilesFixed as usize].heaps.iter().flatten().fold([0, 0], |[all, free], h| [all + h.size, free + h.free_bytes])
}

/// Where a buffer's memory is and how it is reached.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(usize)]
pub(crate) enum Kind {
    /// The card's memory; shaders may write it.
    Card = 0,
    /// Upload memory, mapped for writing.
    Upload = 1,
    /// Read-back memory.
    ReadBack = 2,
    /// System memory the CPU maps (write-back) and shaders read and write
    /// (`Host::shared_buffer`'s).
    Shared = 3,
    /// The card's memory for [`Tiles`] of chunks that never move: ray
    /// tracing's structures and positions' pool (`crate::sparse`), in heaps
    /// of [`FIXED_TILE_HEAP`] apart from the buffers a frame makes (LarpCity
    /// #5692). Chosen by [`tiles`] and [`rt_slab_kind`] only; callers ask for [`Kind::Card`].
    CardTilesFixed = 4,
}

/// How many [`Kind`]s there are.
const KINDS: usize = 5;

/// A heap's size on a card with under [`SMALL_CARD`] of its own memory. A
/// heap goes back only when every piece of it is free, and the buffers a
/// frame makes come and go a few megabytes at a time: half the size lets a
/// heap empty sooner, and the spare kept empty is half as large.
/// (LarpCity PR #5691.)
const SMALL_CARD_HEAP: u64 = 64 << 20;
const SMALL_CARD: u64 = 10 << 30;

/// TENSOR: on a card with less memory of its own than this ([`tight_card`]), and on one with less than
/// [`SPLIT_CARD`], geometry's chunks lie in small heaps too ([`FIXED_TILE_HEAP`]), and the card's
/// other buffers in heaps of [`TIGHT_CARD_HEAP`]. On a
/// GTX 1650 (4 GB) with everything in heaps of 64 MiB, streamed geometry let go left up to 340 MB
/// of them free and none empty, while the card was 200-300 MB over its budget and Windows moved
/// what every frame reads (the fed graphics heap's 174 MB) into the PC's memory.
const TIGHT_CARD: u64 = 5 << 30;
const TIGHT_CARD_HEAP: u64 = 32 << 20;

/// Whether the card is one of those (`LARP_SMALL_HEAPS`: 1 any card, 0 none).
pub(crate) fn tight_card() -> bool {
    static TIGHT: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    by_card(&TIGHT, is_tight)
}

/// TENSOR: on a card with less memory of its own than this what is large lies in small heaps, too: once such a card is
/// full, a heap that left it comes back into ranges that become free, up to some 40 MB, and a graphics heap of one 174 MB
/// or a pool of one 400 never does. What such a card does *not* do is what costs time in play for the sake of a card
/// that is always full (a room, geometry watched for its use): those ask [`tight_card`].
const SPLIT_CARD: u64 = 10 << 30;

/// Whether the card is one of those (`LARP_SMALL_HEAPS` as for [`tight_card`]).
pub(crate) fn split_card() -> bool {
    static SPLIT: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    by_card(&SPLIT, is_split)
}

/// TENSOR: as [`split_card`], for the title's alias pool: every card that shares it (`crate::cardmem` `share_pool`, a
/// budget under 14 GB, that of a card of 12).
const SPLIT_POOL: u64 = 15 << 30;

pub(crate) fn split_pool() -> bool {
    static SPLIT: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    by_card(&SPLIT, |dedicated| dedicated != 0 && dedicated < SPLIT_POOL)
}

/// TENSOR: whether memory nobody uses is given back to be made anew at the next peak: on a [`tight_card`] at any time, on
/// a [`split_card`] while it is past its target.
pub(crate) fn gives_back() -> bool {
    tight_card() || split_card() && crate::cardmem::figures().is_some_and(|f| f.used >= f.target())
}

/// `LARP_SMALL_HEAPS`, else what `is` says of the adapter's memory; kept in `known` for the run.
fn by_card(known: &std::sync::OnceLock<bool>, is: impl Fn(u64) -> bool) -> bool {
    if let Some(&known) = known.get() {
        return known;
    }
    let asked = std::env::var("LARP_SMALL_HEAPS").ok().and_then(|v| v.trim().parse::<u32>().ok());
    // (Before the host is made nothing is known, and nothing is kept.)
    let Some(answer) = asked.map(|n| n != 0).or_else(|| crate::host::host().map(|h| is(h.adapter_memory()))) else {
        return false;
    };
    *known.get_or_init(|| answer)
}

fn is_tight(dedicated: u64) -> bool {
    dedicated != 0 && dedicated < TIGHT_CARD
}

fn is_split(dedicated: u64) -> bool {
    dedicated != 0 && dedicated < SPLIT_CARD
}

/// TENSOR: the largest piece cut from a heap of `kind`: two of them fit one heap.
fn most_of(kind: Kind) -> u64 {
    if kind == Kind::Card { MOST.min(heap_size_of(kind) / 2) } else { MOST }
}

/// The heap size for a card of `dedicated` bytes of its own memory (0:
/// unknown).
/// (LarpCity PR #5691.)
fn heap_size_for(dedicated: u64) -> u64 {
    if dedicated != 0 && dedicated < SMALL_CARD { SMALL_CARD_HEAP } else { HEAP }
}

/// The heaps' size for the run, by the adapter's memory at the first heap.
/// (LarpCity PR #5691.)
fn heap_size() -> u64 {
    static SIZE: std::sync::OnceLock<u64> = std::sync::OnceLock::new();
    if let Some(&size) = SIZE.get() {
        return size;
    }
    // Before the host is made the default, not kept: each heap keeps its own size.
    let Some(host) = crate::host::host() else { return HEAP };
    *SIZE.get_or_init(|| heap_size_for(host.adapter_memory()))
}

/// The size of a new heap of `kind`: [`FIXED_TILE_HEAP`] for tiles that
/// never move, else [`heap_size`] (smaller on a card under [`SMALL_CARD`]).
fn heap_size_of(kind: Kind) -> u64 {
    match kind {
        Kind::CardTilesFixed => fixed_heap(),
        Kind::Card if split_card() => TIGHT_CARD_HEAP,
        _ => heap_size(),
    }
}

impl Kind {
    /// Where its heaps lie, for `crate::hostmem`.
    fn place(self) -> crate::hostmem::Place {
        if self.on_card() { crate::hostmem::Place::Card } else { crate::hostmem::Place::Pc }
    }

    /// Whether its heaps are in the card's own memory.
    fn on_card(self) -> bool {
        matches!(self, Kind::Card | Kind::CardTilesFixed)
    }
}

struct Heap {
    heap: ID3D12Heap,
    /// Its size ([`heap_size_of`] its kind).
    size: u64,
    /// Free pieces: offset to length, none touching another.
    free: BTreeMap<u64, u64>,
    /// Their bytes.
    free_bytes: u64,
    /// When a DEFAULT or upload heap became completely free, cleared on reuse.
    empty_since: Option<u64>,
}

impl Heap {
    fn empty(&self) -> bool {
        self.free_bytes == self.size
    }
}

#[derive(Default)]
struct Pool {
    /// By number; `None`: released, the number free for the next heap made.
    heaps: Vec<Option<Heap>>,
    growth: Growth,
}

#[derive(Clone, Copy, Default, Debug, PartialEq, Eq)]
enum Growth {
    #[default]
    Ready,
    RetryAfter(u64),
    Unsupported,
}

impl Growth {
    fn allowed(self, now: u64) -> bool {
        match self {
            Self::Ready => true,
            Self::RetryAfter(deadline) => now >= deadline,
            Self::Unsupported => false,
        }
    }

    fn failed(self, error: Option<HRESULT>, now: u64) -> Self {
        if self != Self::Unsupported && error == Some(HRESULT(crate::object::E_OUTOFMEMORY)) {
            Self::RetryAfter(now.saturating_add(1_000))
        } else {
            Self::Unsupported
        }
    }
}

// SAFETY: D3D12 heaps are free-threaded.
unsafe impl Send for Pool {}

static POOLS: Mutex<[Pool; KINDS]> = Mutex::new([const { Pool { heaps: Vec::new(), growth: Growth::Ready } }; KINDS]);

/// Buffers placed, buffers given back, pieces lost (a buffer that took no
/// private data), heaps released.
static COUNT: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];

fn pools() -> std::sync::MutexGuard<'static, [Pool; KINDS]> {
    POOLS.lock().unwrap_or_else(|e| e.into_inner())
}

// Adapted from iPixzl/larp's upload burst handling. Keep VODKA's
// five independent heap kinds, variable sizes and card pressure policy.
static GROWTH: [Mutex<()>; KINDS] = [const { Mutex::new(()) }; KINDS];
const UPLOAD_LIMIT: usize = 8;
const UPLOAD_IDLE_MS: u64 = 10_000;
static PRESSURE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

fn needs_room(pool: &Pool) -> bool {
    pool.growth == Growth::Ready && !PRESSURE.load(Ordering::Relaxed)
        && pool.heaps.iter().flatten().flat_map(|h| h.free.values()).map(|n| n / MOST).sum::<u64>() < 2
}

fn request_growth(device: &ID3D12Device) {
    use std::sync::{OnceLock, mpsc};
    static WORKER: OnceLock<Option<mpsc::SyncSender<()>>> = OnceLock::new();
    let worker = WORKER.get_or_init(|| {
        let (tx, rx) = mpsc::sync_channel(1);
        let device = device.clone();
        let work = move || {
            while rx.recv().is_ok() {
                let _growth = GROWTH[Kind::Upload as usize].lock().unwrap_or_else(|e| e.into_inner());
                let needed = needs_room(&pools()[Kind::Upload as usize]);
                if needed {
                    let _ = grow(&device, Kind::Upload, 0);
                }
            }
        };
        std::thread::Builder::new().name("larp-upload-heaps".into()).spawn(work).ok().map(|_| tx)
    });
    if let Some(tx) = worker {
        let _ = tx.try_send(());
    }
}

/// TENSOR: whether two more empty upload heaps stay for minutes ([`trim_upload`]). `LARP_UPLOAD_HEAPS_STAY=0`: they go
/// after ten seconds, too.
///
/// The next burst of streaming needs again what the last one left, and a heap of 64 MB takes 50 to 103 ms while the title
/// runs: memory of the PC is dear then (of 16 GB 5 MB were free at one look, all else had to be taken from Windows' cache
/// page by page). Its own thread makes it, but others wait beside it: the submission stood 84 and 93 ms at the textures'
/// levels while one was made in 81 and 86, and buffers and textures of 0.3 to 0.6 ms took up to 60.
static STAY: crate::live::Live = crate::live::Live::new("LARP_UPLOAD_HEAPS_STAY", true);
const UPLOAD_STAY_MS: u64 = 300_000;

/// Whether an upload heap empty since `since` goes, of `empty` such: two stay for good, two more (`stay`) as long as they
/// were used within minutes, any others for ten seconds.
fn trim_upload(empty: usize, since: Option<u64>, now: u64, pressure: bool, stay: bool) -> bool {
    let idle = if stay && empty <= 4 { UPLOAD_STAY_MS } else { UPLOAD_IDLE_MS };
    pressure || (empty > 2 && since.is_some_and(|t| now.saturating_sub(t) >= idle))
}

/// TENSOR: since the last [`upload_line`]: upload heaps made, the microseconds that took, and those let go.
static UPLOAD_HEAPS: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];

/// TENSOR: the upload heaps, for the line of the PC's memory.
pub(crate) fn upload_line() -> String {
    let [made, us, gone] = UPLOAD_HEAPS.each_ref().map(|n| n.swap(0, Ordering::Relaxed));
    let [all, empty] = {
        let pools = pools();
        let heaps = pools[Kind::Upload as usize].heaps.iter().flatten();
        heaps.fold([0, 0], |[all, empty], h| [all + 1, empty + usize::from(h.empty())])
    };
    let short = if PRESSURE.load(Ordering::Relaxed) { ", none stays: the system is short of memory" } else { "" };
    format!("{all}, {empty} of them empty, {made} made in {} ms, {gone} let go{short}", us / 1_000)
}

/// Trim one cold spare per tick, or all empty uploads under memory pressure.
/// Freeing a heap can enter the driver, so release after unlocking the table.
pub(crate) fn second() {
    if !crate::perf_flags::upload_heap_retain() && !crate::perf_flags::heap_grow_one() {
        return;
    }
    let pressure = crate::host::host().and_then(|h| h.video_memory())
        .is_some_and(|[_, _, budget, used]| budget > 0 && used > budget / 4 * 3);
    PRESSURE.store(pressure, Ordering::Relaxed);
    if !crate::perf_flags::upload_heap_retain() {
        return;
    }
    let (now, stay) = (crate::host::now_ms(), STAY.on());
    let mut retired = Vec::new();
    {
        let mut pools = pools();
        let pool = &mut pools[Kind::Upload as usize];
        let empty = pool.heaps.iter().flatten().filter(|h| h.empty()).count();
        for slot in &mut pool.heaps {
            if slot.as_ref().is_some_and(|h| h.empty() && trim_upload(empty, h.empty_since, now, pressure, stay)) {
                retired.extend(slot.take());
                if !pressure {
                    break;
                }
            }
        }
    }
    if !retired.is_empty() {
        retire_uploads(retired);
    }
}

/// Releasing a 128 MiB heap may block in the driver. Keep the sweep off the
/// presentation thread, with a bounded backlog and a synchronous fallback.
fn retire_uploads(heaps: Vec<Heap>) {
    use std::sync::{OnceLock, mpsc};
    static REAPER: OnceLock<Option<mpsc::SyncSender<Vec<Heap>>>> = OnceLock::new();
    let release_all = |batch: Vec<Heap>| {
        for heap in batch {
            release(Kind::Upload, Some(heap));
        }
    };
    let worker = REAPER.get_or_init(|| {
        let (tx, rx) = mpsc::sync_channel(1);
        std::thread::Builder::new().name("larp-upload-release".into())
            .spawn(move || rx.into_iter().for_each(release_all)).ok().map(|_| tx)
    });
    match worker {
        Some(tx) => match tx.try_send(heaps) {
            Ok(()) => {}
            Err(mpsc::TrySendError::Full(batch) | mpsc::TrySendError::Disconnected(batch)) => release_all(batch),
        },
        None => release_all(heaps),
    }
}

/// A piece of `len` bytes of a heap of `kind`: the heap, its number and the
/// offset. Taken from the fullest heap with a free piece that long (module
/// comment, "Heaps go back"), first fit within it; a heap is made when none
/// has room.
///
/// `POOLS` protects the table only: the heap is made outside the pool lock, so
/// that a creation (a driver call of 128 MiB) never holds up the buffers the
/// host gives back ([`put_back`]) or another take that finds room. The made
/// heap is then installed under the lock, in a free number looked for again
/// (one may have been released meanwhile), with its first piece cut from it.
/// A heap is in `POOLS` only once installed, so nothing cuts from it or
/// releases it before. Only misses serialize, and only within the same kind.
#[track_caller]
fn take(device: &ID3D12Device, kind: Kind, len: u64) -> Option<(ID3D12Heap, usize, u64)> {
    let one = crate::perf_flags::heap_grow_one();
    let mut growth = None;
    loop {
        let mut pools = pools();
        let pool = &mut pools[kind as usize];
        let fullest = pool
            .heaps
            .iter()
            .enumerate()
            .filter_map(|(i, h)| {
                let h = h.as_ref()?;
                let (&at, &n) = h.free.iter().find(|&(_, &n)| n >= len)?;
                Some((h.free_bytes, i, at, n))
            })
            .min_by_key(|&(free, ..)| free);
        if let Some((_, i, at, n)) = fullest
            && let Some(h) = pool.heaps[i].as_mut()
        {
            h.free.remove(&at);
            if n > len {
                h.free.insert(at + len, n - len);
            }
            h.free_bytes -= len;
            h.empty_since = None;
            let result = (h.heap.clone(), i, at);
            let ahead = one && kind == Kind::Upload && len >= MOST / 2 && needs_room(pool);
            drop(pools);
            if ahead {
                request_growth(device);
            }
            return Some(result);
        }
        if pool.growth != Growth::Ready && !pool.growth.allowed(crate::host::now_ms()) {
            return None;
        }
        if !one || growth.is_some() {
            break;
        }
        // Recheck after waiting. Another allocator may have installed a
        // heap or the GPU may have finished using a piece in the meantime.
        drop(pools);
        growth = Some(GROWTH[kind as usize].lock().unwrap_or_else(|e| e.into_inner()));
    }
    let made = grow(device, kind, len)?;
    drop(growth);
    if one && kind == Kind::Upload && len >= MOST / 2 && heap_size_of(kind) - len < 2 * MOST {
        request_growth(device);
    }
    Some(made)
}

/// TENSOR: `chunks` pieces of `chunk` bytes for `pool` can be taken from the card's heaps after this without one being
/// made: called with no lock held, ahead of the locks a taker holds ([`tiles`] under `crate::sparse`'s, and that under
/// `crate::pieces`'), which every submission takes too. A heap made onto a full card waits for the system to make room, 5
/// to 48 ms and more, and all that time no submission was prepared. Somebody else may take the pieces before the caller
/// does: then a heap is made as before.
pub(crate) fn ready_for(device: &ID3D12Device, pool: crate::hostmem::Pool, chunk: u64, chunks: u64) {
    if chunk == 0 || !chunk.is_multiple_of(STEP) || chunk > most_of(Kind::Card) {
        return;
    }
    let kind = fixed_kind(Kind::Card, pool, chunk);
    // (Where the last heap could not be made, the one who takes says so and waits its second.)
    let short = || {
        let pools = pools();
        let pool = &pools[kind as usize];
        let free = pool.heaps.iter().flatten().filter(|h| h.free_bytes >= chunk).flat_map(|h| h.free.values().copied());
        !enough(free, chunk, chunks) && pool.growth.allowed(crate::host::now_ms())
    };
    if !short() {
        return;
    }
    let _growth = GROWTH[kind as usize].lock().unwrap_or_else(|e| e.into_inner());
    // (A heap holds one chunk at the least, so as many looks as chunks are enough.)
    for _ in 0..chunks {
        if !short() || grow(device, kind, 0).is_none() {
            return;
        }
    }
}

/// Whether `chunks` pieces of `chunk` bytes fit the free ranges of the lengths `free`.
fn enough(free: impl IntoIterator<Item = u64>, chunk: u64, chunks: u64) -> bool {
    let mut fit = 0;
    chunks == 0
        || free.into_iter().any(|len| {
            fit += len / chunk;
            fit >= chunks
        })
}

/// TENSOR: the heaps of streamed geometry on the card, for `crate::room`.
pub(crate) fn streamed_geometry() -> Vec<ID3D12Heap> {
    pools()[Kind::CardTilesFixed as usize].heaps.iter().flatten().map(|h| h.heap.clone()).collect()
}

/// TENSOR: whether upload and read-back heaps are made without being filled with zeros first ([`skips_zeros`]).
/// `LARP_HEAPS_NOT_ZEROED=0`: with, as before.
static NOT_ZEROED: crate::live::Live = crate::live::Live::new("LARP_HEAPS_NOT_ZEROED", true);

/// Whether the zeros of a new heap of `kind` are for nobody: the CPU or a copy writes what is read of an upload or
/// read-back buffer, and all but the first in a piece find there what the one before it left (module comment). What
/// shaders write (the card's heaps, [`Kind::Shared`]) keeps them: a program that reads ahead of its writes would show it.
fn skips_zeros(kind: Kind) -> bool {
    matches!(kind, Kind::Upload | Kind::ReadBack)
}

// A zero reservation installs a whole spare. Failure to make a speculative
// heap must never blacklist normal allocations.
fn grow(device: &ID3D12Device, kind: Kind, len: u64) -> Option<(ID3D12Heap, usize, u64)> {
    let size = heap_size_of(kind);
    let mut desc = D3D12_HEAP_DESC {
        SizeInBytes: size,
        Properties: match kind {
            Kind::Card | Kind::CardTilesFixed => {
                D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() }
            }
            Kind::Upload => D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_UPLOAD, ..Default::default() },
            Kind::ReadBack => D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() },
            Kind::Shared => D3D12_HEAP_PROPERTIES {
                Type: D3D12_HEAP_TYPE_CUSTOM,
                CPUPageProperty: D3D12_CPU_PAGE_PROPERTY_WRITE_BACK,
                MemoryPoolPreference: D3D12_MEMORY_POOL_L0,
                ..Default::default()
            },
        },
        Alignment: 0,
        Flags: D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS,
    };
    // TENSOR: (The small heaps are streamed geometry's.)
    let stays = kind.on_card() && (kind != Kind::CardTilesFixed || crate::hostmem::geometry_high());
    let what = match kind {
        Kind::CardTilesFixed => crate::host::MakingOf::GeometryHeap,
        Kind::Card => crate::host::MakingOf::CardHeap,
        Kind::Upload => crate::host::MakingOf::UploadHeap,
        Kind::ReadBack | Kind::Shared => crate::host::MakingOf::PcHeap,
    };
    let create = |desc: &D3D12_HEAP_DESC| {
        crate::hostmem::create_heap_of(what, device, desc, stays && crate::hostmem::hot_level() != 0)
    };
    let began = crate::host::now_us();
    let plain = desc.Flags;
    if skips_zeros(kind) && NOT_ZEROED.on() {
        desc.Flags = plain | D3D12_HEAP_FLAG_CREATE_NOT_ZEROED;
    }
    let mut made = create(&desc);
    // (A runtime of before Windows 10 2004 does not know the flag and refuses it.)
    if desc.Flags != plain && made.as_ref().is_err_and(|e| e.code() != HRESULT(crate::object::E_OUTOFMEMORY)) {
        desc.Flags = plain;
        made = create(&desc);
    }
    let error = made.as_ref().err().map(|e| e.code());
    let Ok(heap) = made else {
        if len == 0 {
            return None;
        }
        let mut pools = pools();
        let pool = &mut pools[kind as usize];
        let previous = pool.growth;
        pool.growth = previous.failed(error, crate::host::now_ms());
        let state = pool.growth;
        drop(pools);
        if previous == Growth::Ready || (previous != state && state == Growth::Unsupported) {
            tracing::warn!(kind = kind as usize, ?error, ?state, "heap growth failed, falling back to committed buffers");
        }
        return None;
    };
    if kind == Kind::Upload {
        UPLOAD_HEAPS[0].fetch_add(1, Ordering::Relaxed);
        UPLOAD_HEAPS[1].fetch_add(crate::host::now_us().saturating_sub(began), Ordering::Relaxed);
    }
    crate::made::at("heap of placed buffers", size);
    crate::hostmem::heap_of_pieces(kind.place(), size);
    // Streamed geometry's pieces are the most of these heaps.
    if stays {
        crate::hostmem::keep_on_card(&heap, size);
    }
    crate::host::name(&heap, || "a heap of placed buffers".into());
    let mut free = BTreeMap::new();
    if size > len {
        free.insert(len, size - len);
    }
    let made = Heap { heap: heap.clone(), size, free, free_bytes: size - len, empty_since: (len == 0).then(crate::host::now_ms) };
    let mut pools = pools();
    let pool = &mut pools[kind as usize];
    if len != 0 && matches!(pool.growth, Growth::RetryAfter(_)) {
        pool.growth = Growth::Ready;
    }
    let number = match pool.heaps.iter().position(Option::is_none) {
        Some(i) => {
            pool.heaps[i] = Some(made);
            i
        }
        None => {
            pool.heaps.push(Some(made));
            pool.heaps.len() - 1
        }
    };
    Some((heap, number, 0))
}

/// Gives a placed buffer's piece back ([`put_back`]), counted.
fn give(kind: Kind, heap: usize, at: u64, len: u64) {
    put_back(kind, heap, at, len);
    COUNT[1].fetch_add(1, Ordering::Relaxed);
}

/// A piece free again: joined with the free pieces beside it. A heap it
/// leaves empty is released unless it is its kind's spare (module comment,
/// "Heaps go back").
fn put_back(kind: Kind, heap: usize, mut at: u64, mut len: u64) {
    let retain = kind == Kind::Upload && crate::perf_flags::upload_heap_retain();
    let released = {
        let mut pools = pools();
        let pool = &mut pools[kind as usize];
        let Some(Some(h)) = pool.heaps.get_mut(heap) else { return };
        h.free_bytes += len;
        if let Some((&before, &n)) = h.free.range(..at).next_back()
            && before + n == at
        {
            h.free.remove(&before);
            at = before;
            len += n;
        }
        if let Some(&n) = h.free.get(&(at + len)) {
            h.free.remove(&(at + len));
            len += n;
        }
        h.free.insert(at, len);
        if !h.empty() {
            return;
        }
        if kind == Kind::Card || retain {
            h.empty_since = Some(crate::host::now_ms());
        }
        if retain && pool.heaps.iter().flatten().filter(|h| h.empty()).count() <= UPLOAD_LIMIT {
            return;
        }
        if pool.heaps.iter().enumerate().any(|(i, h)| i != heap && h.as_ref().is_some_and(Heap::empty)) {
            pool.heaps[heap].take()
        } else {
            None
        }
    };
    // Dropped outside the lock: the host's release of the heap.
    release(kind, released);
}

fn release(kind: Kind, released: Option<Heap>) {
    if let Some(h) = released {
        crate::hostmem::heap_of_pieces_gone(kind.place(), h.size);
        COUNT[3].fetch_add(1, Ordering::Relaxed);
        if kind == Kind::Upload {
            UPLOAD_HEAPS[2].fetch_add(1, Ordering::Relaxed);
        }
        drop(h);
    }
}

fn spare_idle(empty_since: Option<u64>, now: u64) -> bool {
    empty_since.is_some_and(|since| now.saturating_sub(since) >= SPARE_IDLE_MS)
}

/// Releases a cold, fully empty DEFAULT heap under local memory pressure.
/// The pool lock covers the age check and removal, so a racing allocation
/// either gets the heap and clears its age or searches for another one.
pub(crate) fn trim_idle_card_spare() {
    if !crate::cardmem::tight_budget() || !crate::cardmem::figures().is_some_and(|f| f.used >= f.target()) {
        return;
    }
    let now = crate::host::now_ms();
    let released = {
        let mut pools = pools();
        pools[Kind::Card as usize].heaps.iter_mut()
            .find(|h| h.as_ref().is_some_and(|h| spare_idle(h.empty_since, now)))
            .and_then(Option::take)
    };
    release(Kind::Card, released);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn transient_memory_pressure_does_not_disable_a_pool_for_the_session() {
        let oom = Some(HRESULT(crate::object::E_OUTOFMEMORY));
        let cooling = Growth::Ready.failed(oom, 100);
        assert!(!cooling.allowed(1099));
        assert!(cooling.allowed(1100));
        let unsupported = cooling.failed(None, 1100);
        assert!(!unsupported.allowed(u64::MAX));
        assert_eq!(unsupported.failed(oom, 1200), Growth::Unsupported);
    }

    #[test]
    fn upload_bursts_hold_spares_only_while_useful() {
        assert!(!trim_upload(3, Some(20), UPLOAD_IDLE_MS + 19, false, false));
        assert!(trim_upload(3, Some(20), UPLOAD_IDLE_MS + 20, false, false));
        assert!(!trim_upload(2, Some(20), UPLOAD_IDLE_MS + 20, false, false));
        assert!(trim_upload(1, Some(20), 20, true, false));
    }

    #[test]
    fn two_more_upload_heaps_stay_while_they_were_used_lately() {
        for empty in [3, 4] {
            assert!(!trim_upload(empty, Some(20), UPLOAD_STAY_MS + 19, false, true));
            assert!(trim_upload(empty, Some(20), UPLOAD_STAY_MS + 20, false, true));
        }
        assert!(trim_upload(5, Some(20), UPLOAD_IDLE_MS + 20, false, true));
        assert!(!trim_upload(2, Some(20), UPLOAD_STAY_MS + 20, false, true));
        // Where the system is short of memory none does.
        assert!(trim_upload(1, Some(20), 20, true, true));
    }

    #[test]
    fn trim_requires_a_continuously_empty_spare() {
        assert!(!spare_idle(None, 20_000));
        assert!(!spare_idle(Some(1_000), 999));
        assert!(!spare_idle(Some(1_000), 1_000 + SPARE_IDLE_MS - 1));
        assert!(spare_idle(Some(1_000), 1_000 + SPARE_IDLE_MS));
        assert!(!spare_idle(Some(6_001), 6_001));
    }

    #[test]
    fn fixed_chunks_have_small_card_heaps_of_their_own() {
        assert!(Kind::CardTilesFixed.on_card() && Kind::Card.on_card());
        assert!(!Kind::Upload.on_card() && !Kind::ReadBack.on_card() && !Kind::Shared.on_card());
        assert!(matches!(Kind::CardTilesFixed.place(), crate::hostmem::Place::Card));
        assert_eq!(Kind::CardTilesFixed as usize, KINDS - 1);
        assert_eq!(heap_size_of(Kind::CardTilesFixed), FIXED_TILE_HEAP);
        assert_eq!(heap_size_of(Kind::Card), if split_card() { TIGHT_CARD_HEAP } else { heap_size() });
        // (LarpCity PR #5691: HEAP on a large card, SMALL_CARD_HEAP under 10 GiB.)
        assert!(heap_size() == HEAP || heap_size() == SMALL_CARD_HEAP);
        // The fixed chunks (a structure's 64 KiB tile, the positions' pool's 1 MiB) fit,
        // several of the largest to a heap.
        assert!(FIXED_TILE_HEAP < HEAP && FIXED_TILE_HEAP.is_multiple_of(STEP));
        assert!(FIXED_TILE_HEAP >= 4 * (1 << 20));
        assert_eq!(fixed_kind(Kind::Card, crate::hostmem::Pool::RayTracing, 1 << 20), Kind::CardTilesFixed);
        assert_eq!(fixed_kind(Kind::Card, crate::hostmem::Pool::RayTracing, 64 << 10), Kind::CardTilesFixed);
        // Geometry's chunks keep the card's buffer heaps (they are not fixed upstream either),
        // and so does anything larger than a fixed heap.
        // (TENSOR: but on a card under 10 GB, whose are the test below's.)
        assert_eq!(fixed_kind_on(Kind::Card, crate::hostmem::Pool::Geometry, 4 << 20, false), Kind::Card);
        assert_eq!(fixed_kind(Kind::Card, crate::hostmem::Pool::RayTracing, 8 << 20), Kind::Card);
        assert_eq!(fixed_kind(Kind::Upload, crate::hostmem::Pool::RayTracing, 1 << 20), Kind::Upload);
    }

    #[test]
    fn the_small_heaps_have_a_size_a_chunk_fits() {
        assert_eq!(fixed_heap_of(None), FIXED_TILE_HEAP);
        assert_eq!([Some("1"), Some("2"), Some(" 4 ")].map(fixed_heap_of), [1 << 20, 2 << 20, 4 << 20]);
        assert_eq!([Some("3"), Some("0"), Some("8"), Some("no")].map(fixed_heap_of), [FIXED_TILE_HEAP; 4]);
    }

    #[test]
    fn only_what_the_cpu_or_a_copy_fills_goes_without_zeros() {
        assert!(skips_zeros(Kind::Upload) && skips_zeros(Kind::ReadBack));
        assert!(!skips_zeros(Kind::Card) && !skips_zeros(Kind::CardTilesFixed) && !skips_zeros(Kind::Shared));
    }

    #[test]
    fn what_is_free_is_counted_in_whole_chunks() {
        const MB: u64 = 1 << 20;
        assert!(!enough([], MB, 1) && enough([], MB, 0));
        // Three ranges of a chunk and a half hold three chunks, not four.
        assert!(enough([MB + MB / 2; 3], MB, 3) && !enough([MB + MB / 2; 3], MB, 4));
        assert!(!enough([MB - STEP; 8], MB, 1));
        // A whole small heap holds four of streamed geometry's.
        assert!(enough([FIXED_TILE_HEAP], MB, 4) && !enough([FIXED_TILE_HEAP], MB, 5));
    }

    #[test]
    fn a_tight_card_keeps_geometry_in_small_heaps() {
        use crate::hostmem::Pool as Of;
        assert!(is_tight(4 << 30) && !is_tight(6 << 30) && !is_tight(0));
        assert_eq!(fixed_kind_on(Kind::Card, Of::Geometry, 1 << 20, true), Kind::CardTilesFixed);
        assert_eq!(fixed_kind_on(Kind::Card, Of::Geometry, 1 << 20, false), Kind::Card);
        assert_eq!(fixed_kind_on(Kind::Card, Of::Geometry, 8 << 20, true), Kind::Card);
        assert_eq!(fixed_kind_on(Kind::Card, Of::Copies, 1 << 20, true), Kind::Card);
        assert_eq!(fixed_kind_on(Kind::Upload, Of::Geometry, 1 << 20, true), Kind::Upload);
        assert_eq!(TIGHT_CARD_HEAP % STEP, 0);
        assert_eq!(most_of(Kind::Upload), MOST);
        assert!(most_of(Kind::Card) >= FIXED_TILE_HEAP);
    }

    #[test]
    fn a_ray_tracing_slab_goes_to_a_fixed_heap() {
        assert_eq!(slab_kind(4 << 20, false, true), Some(Kind::CardTilesFixed));
        assert_eq!(slab_kind(4 << 20, false, false), Some(Kind::Card));
    }

    #[test]
    fn a_slab_of_its_own_is_committed() {
        for size in [(2 << 20) + 256, 4 << 20, 9 << 20] {
            assert_eq!(slab_kind(size, true, true), None);
            assert_eq!(slab_kind(size, true, false), Some(Kind::Card));
        }
    }

    #[test]
    fn other_pools_and_sizes_are_unchanged() {
        for size in [1 << 20, FIXED_TILE_HEAP - 256, FIXED_TILE_HEAP + 256] {
            assert_eq!(slab_kind(size, false, true), Some(Kind::Card));
        }
        assert_eq!(fixed_kind(Kind::Card, crate::hostmem::Pool::Copies, FIXED_TILE_HEAP), Kind::Card);
    }

    #[test]
    fn cards_under_ten_gb_get_small_heaps_and_those_under_five_all_else() {
        // As the adapter says it: a card of 8 GB has a little less, one of 10 GB 9.9 or so.
        let of = |tenths: u64| (is_tight((tenths << 30) / 10), is_split((tenths << 30) / 10));
        assert_eq!(of(40), (true, true));
        for tenths in [60, 80, 99] {
            assert_eq!(of(tenths), (false, true), "{tenths}");
        }
        assert_eq!(of(100), (false, false));
        assert_eq!(of(120), (false, false));
        assert!(!is_split(0));
    }

    #[test]
    fn small_cards_get_smaller_buffer_heaps_that_still_hold_the_largest_buffer() {
        // (LarpCity PR #5691.)
        assert_eq!(heap_size_for(6 << 30), SMALL_CARD_HEAP);
        assert_eq!(heap_size_for(12 << 30), HEAP);
        assert_eq!(heap_size_for(0), HEAP);
        assert!(SMALL_CARD_HEAP >= 2 * MOST);
        assert_eq!(SMALL_CARD_HEAP % STEP, 0);
    }
}

/// The piece a placed buffer lies in, given back when the host destroys the
/// buffer: private data of the buffer, a minimal COM object (its first
/// field the table of `IUnknown`'s three methods). Its bytes are counted in
/// `pool` (`crate::hostmem`) while it is taken.
#[repr(C)]
struct Piece {
    methods: &'static Methods,
    refs: AtomicU32,
    pool: crate::hostmem::Pool,
    kind: Kind,
    heap: usize,
    at: u64,
    len: u64,
}

#[repr(C)]
struct Methods {
    query: unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT,
    add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
    release: unsafe extern "system" fn(*mut c_void) -> u32,
}

static METHODS: Methods = Methods { query: Piece::query, add_ref: Piece::add_ref, release: Piece::release };

/// The key of a [`Piece`] in a buffer's private data.
const KEY: GUID = GUID::from_u128(0x8f3a_2c51_6d0b_4e7a_9c14_5b2e_71d8_a6f3);

impl Piece {
    unsafe extern "system" fn query(this: *mut c_void, iid: *const GUID, out: *mut *mut c_void) -> HRESULT {
        if out.is_null() {
            return windows::Win32::Foundation::E_POINTER;
        }
        // SAFETY: the caller's pointers; `this` is a live `Piece`.
        unsafe {
            if !iid.is_null() && *iid == IUnknown::IID {
                Piece::add_ref(this);
                *out = this;
                return windows::Win32::Foundation::S_OK;
            }
            *out = std::ptr::null_mut();
        }
        windows::Win32::Foundation::E_NOINTERFACE
    }

    unsafe extern "system" fn add_ref(this: *mut c_void) -> u32 {
        // SAFETY: a live `Piece`.
        unsafe { &*this.cast::<Piece>() }.refs.fetch_add(1, Ordering::Relaxed) + 1
    }

    unsafe extern "system" fn release(this: *mut c_void) -> u32 {
        // SAFETY: a live `Piece`.
        let left = unsafe { &*this.cast::<Piece>() }.refs.fetch_sub(1, Ordering::AcqRel) - 1;
        if left == 0 {
            // SAFETY: the last reference: made by `Box::into_raw` in `buffer`.
            let piece = unsafe { Box::from_raw(this.cast::<Piece>()) };
            crate::hostmem::piece_back(piece.pool, piece.kind.place(), piece.len);
            give(piece.kind, piece.heap, piece.at, piece.len);
        }
        left
    }
}

/// A buffer of `size` bytes of `kind` for `pool`, placed in a heap of ours,
/// starting in `state` with `flags`; `None` where it is too large for one
/// or no heap can be made (the caller makes a committed one, as before).
/// Its bytes are not zeroed.
#[track_caller]
pub(crate) fn buffer(
    device: &ID3D12Device,
    kind: Kind,
    pool: crate::hostmem::Pool,
    size: u64,
    state: D3D12_RESOURCE_STATES,
    flags: D3D12_RESOURCE_FLAGS,
) -> Option<ID3D12Resource> {
    let len = size.max(1).next_multiple_of(STEP);
    if len > most_of(kind) {
        return None;
    }
    let (heap, number, at) = take(device, kind, len)?;
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: size.max(1),
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: flags,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: a heap of ours and a piece of it nothing else lies in.
    let placed = unsafe { device.CreatePlacedResource(&heap, at, &desc, state, None, &mut made) };
    let Some(buffer) = placed.as_ref().ok().and(made) else {
        give(kind, number, at, len);
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| {
            tracing::warn!(
                error = ?placed.err(),
                size,
                kind = kind as usize,
                "a buffer could not be placed in a heap of ours: committed instead (said once)"
            );
        });
        return None;
    };
    let piece = Box::into_raw(Box::new(Piece {
        methods: &METHODS,
        refs: AtomicU32::new(1),
        pool,
        kind,
        heap: number,
        at,
        len,
    }));
    // SAFETY: a COM object of ours, its first field its method table; the
    // `IUnknown` made here owns the reference it was made with.
    let unknown = unsafe { IUnknown::from_raw(piece.cast()) };
    // SAFETY: a plain call on a live buffer; the host takes a reference of
    // its own, and releases it when it destroys the buffer.
    if unsafe { buffer.SetPrivateDataInterface(&KEY, &unknown) }.is_err() {
        // The piece is given back when `unknown` goes, right here: keep it
        // out of the heap instead, so that nothing else is placed in it
        // while this buffer lives.
        std::mem::forget(unknown);
        COUNT[2].fetch_add(1, Ordering::Relaxed);
    }
    // Counted while taken; a lost piece stays counted, as it stays taken.
    crate::hostmem::piece(pool, kind.place(), len);
    COUNT[0].fetch_add(1, Ordering::Relaxed);
    Some(buffer)
}

/// A piece of a heap of ours with no buffer placed in it: memory that tiles of a reserved
/// resource are mapped to (`crate::sparse`). Counted in its pool (`crate::hostmem`) while it is
/// held, and given back when it is dropped: its holder drops it only once no tile is mapped to
/// it and no submission that may use it is running, so a piece is never another buffer's while
/// the card may reach it through a mapping.
/// A piece that was one buffer's is another's only in a later submission: D3D12 needs no
/// aliasing barrier there ("the synchronization definition of ExecuteCommandLists is equivalent
/// to an aliasing barrier", `CreatePlacedResource`), and a buffer needs no initialization.
pub(crate) struct Tiles {
    heap: ID3D12Heap,
    number: usize,
    at: u64,
    len: u64,
    kind: Kind,
    pool: crate::hostmem::Pool,
}

// SAFETY: D3D12 heaps are free-threaded.
unsafe impl Send for Tiles {}
// SAFETY: as above.
unsafe impl Sync for Tiles {}

impl Tiles {
    /// The heap it lies in.
    pub(crate) fn heap(&self) -> &ID3D12Heap {
        &self.heap
    }

    /// Its offset in the heap, in bytes (on 64 KiB, a tile's size).
    pub(crate) fn at(&self) -> u64 {
        self.at
    }

    /// TENSOR: whether the heap is one of [`Kind::CardTilesFixed`], which holds nothing but such pieces.
    pub(crate) fn apart(&self) -> bool {
        self.kind == Kind::CardTilesFixed
    }
}

impl Drop for Tiles {
    fn drop(&mut self) {
        crate::hostmem::piece_back(self.pool, self.kind.place(), self.len);
        put_back(self.kind, self.number, self.at, self.len);
    }
}

/// A piece of `len` bytes (whole 64 KiB tiles, at most the largest piece a buffer is cut from)
/// of a heap of `kind` for `pool`, with no buffer in it; `None` where it is larger or no heap
/// has room and none can be made.
pub(crate) fn tiles(device: &ID3D12Device, kind: Kind, pool: crate::hostmem::Pool, len: u64) -> Option<Tiles> {
    if len == 0 || !len.is_multiple_of(STEP) || len > most_of(kind) {
        return None;
    }
    let kind = fixed_kind(kind, pool, len);
    let (heap, number, at) = take(device, kind, len)?;
    crate::hostmem::piece(pool, kind.place(), len);
    Some(Tiles { heap, number, at, len, kind, pool })
}

/// The kind a chunk of `len` bytes for `pool` asked of `kind` is taken from: the card's
/// chunks of ray tracing (the structures' and positions' pool's, `crate::sparse`, which never
/// move) go to heaps of their own of [`FIXED_TILE_HEAP`] (LarpCity #5692, `15e0c686`); the
/// rest as asked.
/// TENSOR: on a [`split_card`], streamed geometry's chunks as well.
fn fixed_kind(kind: Kind, pool: crate::hostmem::Pool, len: u64) -> Kind {
    fixed_kind_on(kind, pool, len, split_card())
}

fn fixed_kind_on(kind: Kind, pool: crate::hostmem::Pool, len: u64, split: bool) -> Kind {
    use crate::hostmem::Pool as Of;
    match kind {
        Kind::Card if len <= fixed_heap() && (matches!(pool, Of::RayTracing) || split && matches!(pool, Of::Geometry)) => {
            Kind::CardTilesFixed
        }
        kind => kind,
    }
}

/// Only structure slabs opt into this route. A scratch buffer or title
/// block of exactly the same size still belongs to the general card heaps.
/// An own slab has a single long-lived occupant, even if exactly 4 MiB.
pub(crate) fn rt_slab_kind(size: u64, own: bool) -> Option<Kind> {
    static ENABLED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    let enabled = *ENABLED.get_or_init(|| {
        !std::env::var("LARP_RT_SLAB_HEAPS").is_ok_and(|v| v.trim() == "0")
    });
    slab_kind(size, own, enabled)
}

fn slab_kind(size: u64, own: bool, enabled: bool) -> Option<Kind> {
    if !enabled {
        Some(Kind::Card)
    } else if own {
        None
    } else if size == FIXED_TILE_HEAP {
        Some(fixed_kind(Kind::Card, crate::hostmem::Pool::RayTracing, size))
    } else {
        Some(Kind::Card)
    }
}

/// For the line of `crate::made`: buffers placed and given back since the
/// start, pieces lost, heaps held, heaps released since the start.
pub(crate) fn counts() -> [u64; 5] {
    let heaps = pools().iter().map(|p| p.heaps.iter().flatten().count() as u64).sum();
    [
        COUNT[0].load(Ordering::Relaxed),
        COUNT[1].load(Ordering::Relaxed),
        COUNT[2].load(Ordering::Relaxed),
        heaps,
        COUNT[3].load(Ordering::Relaxed),
    ]
}
