//! TENSOR: on a full card, room for what every frame needs.
//!
//! What a card has no room for lies in the PC's memory, and the card reads it over the bus: 0.4 to 0.5 ms a frame
//! for each megabyte of render targets, next to nothing for one of streamed textures. The residency priorities
//! (`crate::hostmem`) say what leaves the card first. They do not say where a new object goes. Measured on a GTX
//! 1650 with a model of the game's memory:
//!
//! - While the process has less on the card than its budget, a new object pushes out what has a lower priority. The
//!   world keeps the card a little past the budget (the system fills every free range with what waits outside), and
//!   then a new object goes where there is room, to the PC's memory, whatever its priority.
//! - What lies there comes back only into ranges that become free, every few seconds, by priority and then by age.
//!   Nothing is pushed out for it: a higher priority, `Evict` and `MakeResident`, a memory reservation change nothing.
//! - A range that has just become free goes to the next object made.
//!
//! So a change of the upscaler's mode in the middle of play, which makes all render targets anew (250 to 400 MB
//! with the upscaler's own), left them in the PC's memory: 155 to 231 ms a frame for 27 minutes where 60 to 110 had
//! been before. A buffer of 45 MB made late stayed there to the end of a run.
//!
//! The cure for both: with every submission held back and the card idle, let go of the streamed textures (`Evict`: their
//! bytes stay where they are until somebody needs the room), make heaps on the card in their place, and take the
//! textures back, which now lie outside where they have no room. That is 100 to 250 ms. The heaps are the room. The
//! card's memory is given out in one range an object, and what was let go of lies in heaps of 4 to 16 MB between other
//! things: of eight pieces of 64 MB none lay on the card in the game when they were made (the new targets came back to
//! it in the 2 to 8 seconds after), so a piece that would lie outside is let go of and smaller ones are made.
//!
//! - At a change of the mode they are kept until the new targets are made, and a piece is let go just ahead of each
//!   ([`for_new`]): of 410 MB none came to lie outside, where 405 had. What is left of it goes in two steps ([`left`]),
//!   and then the textures come back (`crate::heapuse` `Fill`).
//! - Where a thread that looks once a second finds memory of high priority that stays outside, they go at once, and the
//!   system gives the room to what waits, by priority: 239 MB were back on the card within five seconds.
//!
//! `LARP_CARD_ROOM=0` (a live switch) leaves all to the system.

use std::fmt::Write;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use crate::host::Host;
use crate::live::Live;

static ON: Live = Live::new("LARP_CARD_ROOM", true);
/// For the bench: room is made once each time this is turned on.
static NOW: Live = Live::new("LARP_CARD_ROOM_NOW", false);
/// Whether room for what lies outside is taken from the shadow maps no list uses, too, ahead of all else
/// (`crate::resource` `idle_maps`), and how much of it at most. Off: what it brings in the game is not measured.
static MAPS: Live = Live::new("LARP_CARD_ROOM_MAPS", false);
const OF_MAPS: u64 = 256 << 20;

/// For the bench: while this is on, 96 MB of the card are held by heaps nobody uses, to see what the last hundred
/// megabytes are worth.
static BALLAST: Live = Live::new("LARP_CARD_BALLAST", false);

struct Ballast(Vec<ID3D12Heap>);
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Ballast {}

/// Once a second: takes or lets go of the [`BALLAST`].
pub(crate) fn ballast(host: &Host) {
    static HELD: Mutex<Ballast> = Mutex::new(Ballast(Vec::new()));
    let mut held = HELD.lock().unwrap_or_else(PoisonError::into_inner);
    if BALLAST.on() == !held.0.is_empty() {
        return;
    }
    if !held.0.is_empty() {
        held.0.clear();
        return;
    }
    let desc = D3D12_HEAP_DESC {
        SizeInBytes: 16 << 20,
        Properties: D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() },
        Flags: D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS,
        ..Default::default()
    };
    held.0.extend((0..6).filter_map(|_| crate::hostmem::create_heap(&host.device, &desc, true).ok()));
    tracing::info!(heaps = held.0.len(), "card memory: ballast of 16 MB heaps held (LARP_CARD_BALLAST)");
}

/// The heaps that hold room, by size: as many of the largest as the card has ranges for, then of the next (module
/// comment). The large ones are for the title's largest buffers and the fed graphics heap, the small ones for the
/// targets.
const PIECES_OF: [u64; 5] = [64 << 20, 32 << 20, 16 << 20, 8 << 20, 4 << 20];
/// The room for a change of the mode: the targets (at most 331 MB), the upscaler's own (93) and the title's two
/// largest buffers (69), which it makes anew some seconds later.
const FOR_CHANGE: u64 = 512 << 20;
/// The most room made for what lies outside, and what is made beyond what lies there.
const MOST: u64 = 512 << 20;
const SPARE: u64 = 32 << 20;
/// The system takes what was let go of off the process's account within some 10 ms; till then it says the budget is used
/// up, and a new heap goes outside.
const LETS_GO: Duration = Duration::from_millis(20);
/// So much of high priority outside is worth a room (`LARP_CARD_ROOM_LEAST_MB`). 16 MB lay outside for a minute at no
/// cost (71 ms a frame, the camera at rest), and of 11 rooms made for less than 24 MB three halved it and three left more
/// outside: after one of those a frame took 112 ms, for good.
const WORTH: u64 = 24 << 20;

fn worth() -> u64 {
    static LEAST: OnceLock<u64> = OnceLock::new();
    *LEAST.get_or_init(|| {
        let asked = std::env::var("LARP_CARD_ROOM_LEAST_MB").ok().and_then(|v| v.trim().parse::<u64>().ok());
        asked.map_or(WORTH, |mb| mb.clamp(1, 4096) << 20)
    })
}
/// This much of lower priority outside while the process may have this much more on the card: the room is there, but in
/// ranges too small. (After changes of the mode 340 to 440 MB waited so.)
const WAITING: u64 = 96 << 20;
const UNUSED: u64 = 64 << 20;

// ---------------------------------------------------------------------------------------------------------------
// What lies outside

/// The process's memory that asked for the card and lies in the PC's memory, in bytes by residency priority: the lowest,
/// low, normal, high and above. Of the lowest is what no frame reads (`crate::pieceuse`, depths out of use): that it lies
/// outside is as it should be, and nothing is done about it.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct Outside {
    pub(crate) least: u64,
    pub(crate) low: u64,
    pub(crate) normal: u64,
    pub(crate) high: u64,
}

/// `D3DKMT_QUERYSTATISTICS`, for the questions of [`ask`].
#[repr(C)]
struct Statistics {
    kind: u32,
    adapter: [u32; 2],
    process: isize,
    result: [u64; 97],
    /// Which memory: a segment, or a group of them.
    which: u32,
}

const _: () = assert!(size_of::<Statistics>() == 808);

/// The kernel's answer to the question `kind` about memory `which`: under a microsecond. None where it does not say.
fn ask(host: &Host, kind: u32, process: isize, which: u32) -> Option<[u64; 97]> {
    type Query = unsafe extern "system" fn(*mut Statistics) -> i32;
    static QUERY: OnceLock<Option<Query>> = OnceLock::new();
    let query = (*QUERY.get_or_init(|| {
        use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
        let name: Vec<u16> = "gdi32.dll\0".encode_utf16().collect();
        // SAFETY: a library every process has, a name that ends in zero, and the function's own signature.
        unsafe {
            let library = LoadLibraryW(name.as_ptr());
            let found = (!library.is_null()).then(|| GetProcAddress(library, c"D3DKMTQueryStatistics".as_ptr().cast())).flatten()?;
            Some(std::mem::transmute::<unsafe extern "system" fn() -> isize, Query>(found))
        }
    }))?;
    // SAFETY: a plain query of a live device.
    let adapter = unsafe { host.device.GetAdapterLuid() };
    let mut asked = Statistics { kind, adapter: [adapter.LowPart, adapter.HighPart as u32], process, result: [0; 97], which };
    // SAFETY: the structure the call fills, of the size and with the fields it knows.
    (unsafe { query(&mut asked) } == 0).then_some(asked.result)
}

/// What lies outside now ([`Outside`]).
pub(crate) fn outside(host: &Host) -> Option<Outside> {
    let [minimum, low, normal, high, maximum] = moved_off(host)?;
    Some(Outside { least: minimum, low, normal, high: high + maximum })
}

/// Of it, what is of the lowest class.
pub(crate) fn lowest_outside(host: &Host) -> Option<u64> {
    moved_off(host).map(|[minimum, ..]| minimum)
}

/// What was moved off the card, by priority class: minimum, low, normal, high, maximum.
fn moved_off(host: &Host) -> Option<[u64; 5]> {
    /// `D3DKMT_QUERYSTATISTICS_PROCESS_SEGMENT_GROUP`, of `GetCurrentProcess()`, the card's own memory.
    const GROUP: u32 = 9;
    // Budget, asked for, used, then the classes.
    let [budget, _, _, minimum, low, normal, high, maximum, ..] = ask(host, GROUP, -1, 0)?;
    (budget != 0).then_some([minimum, low, normal, high, maximum])
}

// ---------------------------------------------------------------------------------------------------------------
// Making room

/// The card's own memory as the kernel has it: how much there is, and how much lies in it, of all programs, with what
/// was let go of and still lies there.
pub(crate) fn card(host: &Host) -> Option<[u64; 2]> {
    /// `D3DKMT_QUERYSTATISTICS_SEGMENT`: one of the adapter's kinds of memory. The PC's, too, are such.
    const SEGMENT: u32 = 3;
    (0..8)
        .map_while(|segment| ask(host, SEGMENT, 0, segment))
        .filter_map(|[limit, _, lies, _, _, aperture, ..]| (aperture as u32 == 0).then_some([limit, lies]))
        .max()
}

/// A piece of room on the card, until it is dropped.
#[derive(Debug)]
struct Piece {
    _heap: ID3D12Heap,
    size: u64,
}

fn piece(device: &ID3D12Device, size: u64) -> windows::core::Result<Piece> {
    let desc = D3D12_HEAP_DESC {
        SizeInBytes: size,
        Properties: D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() },
        Alignment: 0,
        Flags: D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS | D3D12_HEAP_FLAG_CREATE_NOT_RESIDENT | D3D12_HEAP_FLAG_CREATE_NOT_ZEROED,
    };
    let mut heap: Option<ID3D12Heap> = None;
    // SAFETY: plain creation; the out pointer is ours.
    unsafe { device.CreateHeap(&desc, &mut heap) }?;
    let heap = heap.ok_or_else(|| windows::core::Error::from_hresult(windows::Win32::Foundation::E_POINTER))?;
    let objects = [Some(heap.cast::<ID3D12Pageable>()?)];
    let priorities = [D3D12_RESIDENCY_PRIORITY_HIGH];
    // SAFETY: one live heap and one priority; nothing is ever placed in it.
    unsafe {
        device.cast::<ID3D12Device1>()?.SetResidencyPriority(1, objects.as_ptr(), priorities.as_ptr())?;
        device.MakeResident(&objects)?;
    }
    Ok(Piece { _heap: heap, size })
}

/// Pieces of `room` bytes in all, or as much of it as finds a range on the card; those of one size side by side where
/// the card has them so.
fn pieces(host: &Host, room: u64) -> Vec<Piece> {
    let high = || outside(host).map_or(0, |out| out.high);
    let (mut made, mut all): (Vec<Piece>, u64) = (Vec::new(), 0);
    for size in PIECES_OF {
        while all + size <= room {
            let before = high();
            let piece = match piece(&host.device, size) {
                Ok(piece) => piece,
                Err(error) => {
                    tracing::warn!(%error, size_mb = size >> 20, "room on the card: no heap for it");
                    return made;
                }
            };
            if high() >= before + size / 2 {
                // It lies in the PC's memory: the card has no range of this size left.
                break;
            }
            all += size;
            made.push(piece);
        }
    }
    made
}

/// How many pieces there are of each size, for the log.
fn told_by_size(pieces: &[Piece]) -> String {
    PIECES_OF.map(|size| format!("{}x{}", pieces.iter().filter(|piece| piece.size == size).count(), size >> 20)).join(" ")
}

/// `heaps` resident again. The lists to come name what lies in them, so this does not give up on a PC short of
/// memory for a moment: the room made (`pieces`) goes first.
fn back(device: &ID3D12Device, heaps: &[Option<ID3D12Pageable>], pieces: &mut Vec<Piece>) -> bool {
    if heaps.is_empty() {
        return true;
    }
    let started = Instant::now();
    loop {
        // SAFETY: live heaps, each let go of once in [`make`].
        match unsafe { device.MakeResident(heaps) } {
            Ok(()) => return true,
            Err(error) if !pieces.is_empty() => {
                tracing::warn!(%error, pieces = pieces.len(), "room on the card: given up again, the system is short of memory");
                pieces.clear();
            }
            Err(error) if started.elapsed() > Duration::from_secs(10) => {
                tracing::error!(%error, heaps = heaps.len(), "room on the card: the system does not take back what was let go");
                return false;
            }
            Err(_) => std::thread::sleep(Duration::from_millis(5)),
        }
    }
}

/// What [`make`] did, for the log.
#[derive(Debug, Default)]
struct Made {
    pieces: Vec<Piece>,
    /// Their bytes, and how many there are of each size.
    room: u64,
    sizes: String,
    /// The heaps let go of for it.
    heaps: usize,
    /// The bytes of the idle shadow maps let go of ahead of them, and of the pieces made in their place.
    maps: [u64; 2],
    /// Waiting for the card to be idle, making the pieces, and taking the rest back, in milliseconds.
    ms: [u64; 3],
}

/// Makes `room` bytes of room on the card at the cost of the streamed textures (module comment), and of the streamed
/// geometry where that is of lower priority too; with `at_once` it is let go of again before anybody else makes
/// anything. None where the card did not come to rest, or there is nothing to take the room from.
fn make(host: &Host, room: u64, at_once: bool) -> Option<Made> {
    let started = Instant::now();
    let pageables = |heaps: Vec<ID3D12Heap>| -> Vec<Option<ID3D12Pageable>> {
        heaps.into_iter().filter_map(|heap| heap.cast::<ID3D12Pageable>().ok()).map(Some).collect()
    };
    // (Looked up before the rest: one that a list names meanwhile is resident again before any list runs.)
    let (maps, maps_bytes) = if at_once && MAPS.on() { crate::resource::idle_maps() } else { (Vec::new(), 0) };
    host.at_rest(|| {
        let mut made = Made::default();
        made.ms[0] = started.elapsed().as_millis() as u64;
        // (What is taken back first gets the room there is.)
        let geometry =
            if crate::hostmem::geometry_high() { Vec::new() } else { pageables(crate::heaps::streamed_geometry()) };
        let textures = pageables(crate::texheap::holding(D3D12_RESIDENCY_PRIORITY_HIGH));
        made.heaps = geometry.len() + textures.len();
        if made.heaps == 0 {
            return None;
        }
        let at = Instant::now();
        // The maps by themselves first: while the textures are still resident the pieces take the maps' ranges, not theirs.
        // SAFETY: live textures with memory of their own, resident since they were made, that nothing on the card uses:
        // it is at rest until this returns, and by then they are resident again.
        let maps_gone = !maps.is_empty()
            && match unsafe { host.device.Evict(&maps) } {
                Ok(()) => true,
                Err(error) => {
                    tracing::warn!(%error, "room on the card: the system lets go of no shadow map");
                    false
                }
            };
        if maps_gone {
            std::thread::sleep(LETS_GO);
            made.pieces = pieces(host, maps_bytes.min(OF_MAPS));
            made.maps = [maps_bytes, made.pieces.iter().map(|piece| piece.size).sum()];
        }
        for heaps in [&geometry, &textures] {
            // SAFETY: live heaps, resident since they were made, that nothing on the card uses: it is at rest until
            // this returns.
            if !heaps.is_empty()
                && let Err(error) = unsafe { host.device.Evict(heaps) }
            {
                // (It is refused as a whole: the first are given back.)
                tracing::warn!(%error, "room on the card: the system lets go of nothing");
                if std::ptr::eq(heaps, &textures) {
                    back(&host.device, &geometry, &mut made.pieces);
                }
                if maps_gone {
                    back(&host.device, &maps, &mut made.pieces);
                }
                return None;
            }
        }
        std::thread::sleep(LETS_GO);
        made.pieces.extend(pieces(host, room));
        made.ms[1] = at.elapsed().as_millis() as u64;
        let at = Instant::now();
        back(&host.device, &geometry, &mut made.pieces);
        back(&host.device, &textures, &mut made.pieces);
        if maps_gone {
            // (Last, and while the pieces are there still: they go to the PC's memory.)
            back(&host.device, &maps, &mut made.pieces);
        }
        made.sizes = told_by_size(&made.pieces);
        made.room = made.pieces.iter().map(|piece| piece.size).sum();
        if at_once {
            made.pieces.clear();
        }
        made.ms[2] = at.elapsed().as_millis() as u64;
        Some(made)
    })
    .flatten()
}

// ---------------------------------------------------------------------------------------------------------------
// A change of the mode

/// The room kept for what a change of the mode makes.
struct Kept {
    /// The largest first.
    pieces: Vec<Piece>,
    /// Bytes of the pieces let go of that nothing was made for yet.
    open: u64,
    /// When the change was, and when something was last made of it.
    since: Option<Instant>,
    last: Option<Instant>,
    /// Only [`LATE`] of it is left.
    late: bool,
    /// What was made of it so far: objects and bytes.
    made: [u64; 2],
    /// For the log, at some of them: milliseconds since the change, megabytes made, and those all textures of the title's
    /// with memory of their own take: whether the old mode's targets are still there.
    course: String,
}

static KEPT: Mutex<Kept> =
    Mutex::new(Kept { pieces: Vec::new(), open: 0, since: None, last: None, late: false, made: [0; 2], course: String::new() });
/// [`Kept::pieces`], for those who make something at any other time.
static PIECES: AtomicUsize = AtomicUsize::new(0);

fn kept() -> MutexGuard<'static, Kept> {
    KEPT.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Which of the pieces of the sizes `held` (the largest first) go for `bytes` made next, where `open` bytes of those let
/// go of before are still to be taken: the smallest that holds an object; for a larger one as many of the largest as are
/// that large together (those made one after the other mostly lie side by side), for `many` small ones of the smallest.
fn give(open: &mut u64, held: &[u64], bytes: u64, many: bool) -> std::ops::Range<usize> {
    let none = held.len()..held.len();
    // (The rest of a piece in use is counted on for whatever fits it, but not to its last bytes. Kept for small ones only,
    // the room was gone after 330 to 380 MB of 512, and the two large buffers made last found none.)
    let small = !many && bytes <= 4 << 20;
    if !many && bytes + (256 << 10) <= *open {
        *open -= bytes;
        return none;
    }
    let mut sum = 0;
    let mut enough = |&size: &u64| {
        sum += size;
        sum >= bytes
    };
    let gone = if many {
        held.iter().rposition(enough).unwrap_or(0)..held.len()
    } else if let Some(at) = held.iter().rposition(|&size| size >= bytes) {
        at..at + 1
    } else {
        0..held.iter().position(&mut enough).map_or(held.len(), |at| at + 1)
    };
    let left = held[gone.clone()].iter().sum::<u64>().saturating_sub(bytes);
    *open = if small { left } else { left.max(*open) };
    gone
}

/// What the title's textures with memory of their own take on the card, its targets among them.
fn targets() -> u64 {
    crate::hostmem::held(crate::hostmem::Pool::Textures, crate::hostmem::Place::Card)
}

/// Something of `bytes` that stays on the card is made next, on this thread: of the room kept for a change of the mode,
/// what it takes is let go. Costs nothing at any other time.
#[inline]
pub(crate) fn for_new(bytes: u64) {
    if PIECES.load(Relaxed) != 0 {
        let_go_for(bytes, false);
    }
}

/// [`for_new`] for many small objects of `bytes` together.
#[inline]
pub(crate) fn for_many(bytes: u64) {
    if PIECES.load(Relaxed) != 0 {
        let_go_for(bytes, true);
    }
}

/// [`for_new`] for a texture of `desc` with memory of its own.
#[inline]
pub(crate) fn for_texture(device: &ID3D12Device, desc: &D3D12_RESOURCE_DESC) {
    if PIECES.load(Relaxed) != 0 {
        // SAFETY: a plain query on a live device.
        let_go_for(unsafe { device.GetResourceAllocationInfo(0, &[*desc]) }.SizeInBytes, false);
    }
}

#[cold]
fn let_go_for(bytes: u64, many: bool) {
    let mut kept = kept();
    let bytes = bytes.next_multiple_of(64 << 10);
    let held: Vec<u64> = kept.pieces.iter().map(|piece| piece.size).collect();
    let which = give(&mut kept.open, &held, bytes, many);
    if !which.is_empty() {
        // (What fits the rest of a piece in use does not keep the room any longer: heaps of 4 MB are made as one drives.)
        kept.last = Some(Instant::now());
    }
    if kept.made[0].is_multiple_of(16) && kept.course.len() < 700 {
        let ms = kept.since.map_or(0, |since| since.elapsed().as_millis());
        let (made, all) = (kept.made[1] >> 20, targets() >> 20);
        let _ = write!(kept.course, "{ms}:{made}/{all} ");
    }
    kept.made[0] += 1;
    kept.made[1] += bytes;
    let gone: Vec<Piece> = kept.pieces.drain(which).collect();
    PIECES.store(kept.pieces.len(), Relaxed);
    // (Before the caller makes it, and before another's caller takes the next: the range that becomes free is this one's.)
    drop(gone);
}

/// Whether the module works on this card: one of less than 5 GB, for which its rules were measured.
pub(crate) fn for_this_card() -> bool {
    crate::heaps::tight_card() && crate::cardmem::tight_budget()
}

/// The title is about to make its targets anew for another mode of the upscaler: on a full card, room is made for them.
/// On the title's thread, with no lock of the layer's held.
pub(crate) fn before_change() {
    if !ON.on() || !LOOKS.load(Relaxed) || !for_this_card() {
        return;
    }
    let Some(host) = crate::host::host() else { return };
    // (Behind another program's window the budget is a few hundred megabytes, and the card is that one's.)
    let used = crate::cardmem::usage();
    if used.is_none_or(|[used, budget]| used + FOR_CHANGE < budget || budget < host.adapter_memory() / 2) {
        return;
    }
    // (Where the system does not say what lies outside, [`looks`] would never let the rest go.)
    let Some(before) = outside(host) else { return };
    {
        // A second change before anything was made after the first: the room is there.
        let mut kept = kept();
        if !kept.pieces.is_empty() && !kept.late && kept.made == [0; 2] {
            (kept.since, kept.last) = (Some(Instant::now()), None);
            return;
        }
    }
    // (The room is taken from the textures, which are of high priority while the card is being filled: that ends, and does
    // not begin from here on.)
    {
        let mut kept = kept();
        (kept.since, kept.last, kept.late) = (Some(Instant::now()), None, false);
        kept.course.clear();
    }
    crate::heapuse::stop_filling();
    // (What is left of the room of a change just before this one stays.)
    let missing = FOR_CHANGE.saturating_sub(kept().pieces.iter().map(|piece| piece.size).sum());
    let Some(made) = make(host, missing, false) else {
        tracing::warn!("room on the card: none could be made for the change of the mode");
        // (The change goes on all the same: [`looks`] ends it, and the card is filled only then.)
        if PIECES.load(Relaxed) == 0 {
            kept().made = [0; 2];
        }
        return;
    };
    let after = outside(host).unwrap_or_default();
    let mut kept = kept();
    tracing::info!(
        room_mb = made.room >> 20,
        pieces = made.sizes,
        heaps = made.heaps,
        wait_ms = made.ms[0],
        made_ms = made.ms[1],
        back_ms = made.ms[2],
        outside_before_mb = %before,
        outside_mb = %after,
        textures_mb = targets() >> 20,
        "room on the card: kept for what the new mode makes"
    );
    kept.pieces.extend(made.pieces);
    kept.pieces.sort_by_key(|piece| std::cmp::Reverse(piece.size));
    (kept.open, kept.since, kept.last, kept.late, kept.made) = (0, Some(Instant::now()), None, false, [0; 2]);
    PIECES.store(kept.pieces.len(), Relaxed);
}

/// Draws a frame from which on a frame shows the world: the pause menu has two, the town 5,000.
const WORLD_DRAWS: u64 = 400;
/// The new targets are made as the first frames of the world are drawn, and two large buffers (69 MB) 4 to 5 seconds
/// later. So this long after the last of the first the room goes but for as much as those take, and the rest this long
/// after the last of all, or after this long in the menu.
const SETTLED: Duration = Duration::from_millis(1500);
const LATE: u64 = 80 << 20;
const QUIET: Duration = Duration::from_secs(6);
const LONGEST: Duration = Duration::from_secs(600);

/// How much of the room is kept on: `draws` a frame lately, the time since the change and since the last object made of
/// it.
fn left(draws: u64, since: Duration, last: Option<Duration>) -> u64 {
    let quiet = last.unwrap_or(since);
    match draws >= WORLD_DRAWS {
        _ if since > LONGEST => 0,
        true if since > QUIET && quiet > QUIET => 0,
        true if quiet > SETTLED => LATE,
        _ => u64::MAX,
    }
}

/// How many of the pieces of the sizes `held` (the largest first) hold `bytes` together.
fn first(held: &[u64], bytes: u64) -> usize {
    let mut sum = 0;
    held.iter()
        .take_while(|&&size| {
            let short = sum < bytes;
            sum += size;
            short
        })
        .count()
}

/// What the last large buffers do not need goes.
fn let_go_most() {
    let mut kept = kept();
    if std::mem::replace(&mut kept.late, true) {
        return;
    }
    let held: Vec<u64> = kept.pieces.iter().map(|piece| piece.size).collect();
    let gone = kept.pieces.split_off(first(&held, LATE));
    PIECES.store(kept.pieces.len(), Relaxed);
    let [objects, bytes] = kept.made;
    let ms = kept.since.map_or(0, |since| since.elapsed().as_millis() as u64);
    let course = std::mem::take(&mut kept.course);
    let gone_mb = gone.iter().map(|piece| piece.size).sum::<u64>() >> 20;
    drop(gone);
    CHANGES.fetch_add(1, Relaxed);
    // (Last: who sees that the change is over sees that it was counted, too.)
    drop(kept);
    tracing::info!(objects, made_mb = bytes >> 20, gone_mb, after_ms = ms, course, "room on the card: the new mode's targets are made");
}

fn let_go_rest(why: &str) {
    let mut kept = kept();
    let rest = std::mem::take(&mut kept.pieces);
    PIECES.store(0, Relaxed);
    let [objects, bytes] = kept.made;
    let ms = kept.since.take().map_or(0, |since| since.elapsed().as_millis() as u64);
    let rest_mb = rest.iter().map(|piece| piece.size).sum::<u64>() >> 20;
    drop(rest);
    CHANGES.fetch_add(1, Relaxed);
    drop(kept);
    tracing::info!(objects, made_mb = bytes >> 20, rest_mb, after_ms = ms, why, "room on the card: the change of the mode is through");
}

/// How often room kept for a change was let go of, and whether the card is one's now: its targets are not made yet.
static CHANGES: AtomicUsize = AtomicUsize::new(0);

pub(crate) fn changes() -> (usize, bool) {
    let kept = kept();
    (CHANGES.load(Relaxed), kept.since.is_some() && !kept.late)
}

// ---------------------------------------------------------------------------------------------------------------
// What came to lie outside

/// One look: what lies outside, and how much more the process may have on the card by its budget.
#[derive(Debug, Clone, Copy, Default)]
struct Look {
    out: Outside,
    unused: u64,
}

/// Decides from look to look, a second apart, whether room is made.
#[derive(Debug, Default)]
struct Watch {
    /// Looks in a row that found what stays on the card outside, and those that found the card in pieces.
    high: u32,
    gaps: u32,
    /// For memory that may wait, and for what every frame needs: looks to go before the next room, those the next time
    /// after it waits, and how much lay outside when room was last made for it, and the least that did since. (In one for
    /// both, rooms for textures that did not help kept what every frame needs outside for up to ten minutes.)
    rest: [u32; 2],
    pause: [u32; 2],
    last: [Option<(u64, u64)>; 2],
    /// Since the last room for what every frame needs, the looks in a row that found at most half of it outside: now, and
    /// the most there were.
    held: [u32; 2],
}

impl Watch {
    /// Looks in a row before anything is done, and between two rooms: at least, at most. (Memory of high priority that
    /// leaves the card is mostly back by itself in 1 to 10 seconds.)
    const HIGH: u32 = 12;
    const GAPS: u32 = 12;
    const LEAST: u32 = 20;
    const LONGEST: u32 = 600;
    /// What a room for what every frame needs has to bring, in bytes times seconds on the card. A room stops the game
    /// for 100 to 400 ms, and a megabyte outside costs 0.4 to 0.5 ms a frame. (On a card 600 MB over its budget 8 to
    /// 40 MB came back for a look or two and were out again: that counted as help, and the game was stopped 19 times in
    /// 35 minutes for nothing.)
    const PAYS: u64 = 600 << 20;

    /// The bytes of room to make now, none: nothing to do.
    fn step(&mut self, look: Look) -> Option<u64> {
        let out = look.out;
        let lies = [out.low + out.normal, out.high];
        for kind in 0..2 {
            // (Only the first looks after a room tell what it did: later the amount moves by itself.)
            if let Some((_, least)) = &mut self.last[kind]
                && self.pause[kind].saturating_sub(self.rest[kind]) < Self::HIGH
            {
                *least = (*least).min(lies[kind]);
            }
        }
        let held = if self.last[1].is_some_and(|(bytes, _)| out.high <= bytes / 2) { self.held[0].saturating_add(1) } else { 0 };
        self.held = [held, self.held[1].max(held)];
        self.high = if out.high >= worth() { self.high + 1 } else { 0 };
        self.gaps = if lies[0] >= WAITING && look.unused >= UNUSED { self.gaps + 1 } else { 0 };
        self.rest = self.rest.map(|looks| looks.saturating_sub(1));
        let high = self.high >= Self::HIGH && self.rest[1] == 0;
        if !high && (self.gaps < Self::GAPS || self.rest[0] != 0) {
            return None;
        }
        // One that did little is not soon repeated. (The least that lay outside since says so: as much out again later is
        // a new trouble.) After one for the one kind the other waits, too, but not longer than it must.
        let kind = usize::from(high);
        let helped = self.last[kind].is_none_or(|(bytes, least)| {
            if high { bytes.saturating_mul(self.held[1].into()) >= Self::PAYS } else { least <= bytes / 4 * 3 }
        });
        self.pause[kind] = if helped { Self::LEAST } else { (self.pause[kind].max(Self::LEAST) * 2).min(Self::LONGEST) };
        self.rest = self.rest.map(|looks| looks.max(Self::LEAST));
        self.rest[kind] = self.pause[kind];
        self.last[kind] = Some((lies[kind], lies[kind]));
        if high {
            self.held = [0; 2];
        }
        (self.high, self.gaps) = (0, 0);
        Some(if high { (out.high + SPARE).min(MOST) } else { MOST })
    }
}

/// What the last look found outside, in bytes, for the summary line: low, normal, high; and the rooms made so far.
static SEEN: [AtomicU64; 4] = [const { AtomicU64::new(0) }; 4];
/// Of the first of them, what no frame reads ([`Outside::least`]).
static SEEN_IDLE: AtomicU64 = AtomicU64::new(0);

pub(crate) fn idle_seen() -> u64 {
    SEEN_IDLE.load(Relaxed) >> 20
}

/// Megabytes outside the card at the last look, by priority (low/normal/high), and how often room was made.
pub(crate) fn seen() -> ([u64; 3], u64) {
    let [low, normal, high, times] = SEEN.each_ref().map(|n| n.load(Relaxed));
    ([low, normal, high].map(|bytes| bytes >> 20), times)
}

impl std::fmt::Display for Outside {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}/{}/{}", (self.least + self.low) >> 20, self.normal >> 20, self.high >> 20)
    }
}

/// Whether the thread of [`looks`] runs: without it nobody would let the room of a change go.
static LOOKS: AtomicBool = AtomicBool::new(false);

/// Starts the looks, once, where the card is small. On one of 5 to 10 GB they only look, for the summary line
/// (`LARP_CARD_LOOKS=0`: not there).
pub(crate) fn start() {
    static LOOKS_ONLY: Live = Live::new("LARP_CARD_LOOKS", true);
    static STARTED: std::sync::Once = std::sync::Once::new();
    STARTED.call_once(|| {
        if !for_this_card() && !(crate::cardmem::tight_budget() && LOOKS_ONLY.on()) {
            return;
        }
        if let Err(error) = std::thread::Builder::new().name("larp-card-room".into()).spawn(looks) {
            tracing::warn!(%error, "room on the card: no thread for the looks");
        }
    });
}

fn looks() {
    LOOKS.store(true, Relaxed);
    let mut watch = Watch::default();
    let (mut frames, mut draws) = (crate::queue::presented(), crate::draw::drawn());
    // What the last room was made for, told once it has had its time.
    let mut told: Option<(u32, Outside)> = None;
    let mut now = false;
    let mut changing = false;
    loop {
        std::thread::sleep(if changing { Duration::from_millis(250) } else { Duration::from_secs(1) });
        let Some(host) = crate::host::host() else { continue };
        let (frame, drawn) = (crate::queue::presented(), crate::draw::drawn());
        let a_frame = drawn.saturating_sub(draws) / frame.saturating_sub(frames).max(1);
        (frames, draws) = (frame, drawn);
        let out = outside(host);
        if let Some(out) = &out {
            for (seen, bytes) in SEEN.iter().zip([out.least + out.low, out.normal, out.high]) {
                seen.store(bytes, Relaxed);
            }
            SEEN_IDLE.store(out.least, Relaxed);
        }
        // (The rules below were measured on 4 GB.)
        if !for_this_card() {
            continue;
        }
        // (Ahead of all else: the room of a change goes whatever the system answers.)
        let (since, last) = {
            let kept = kept();
            (kept.since.map(|t| t.elapsed()), kept.last.map(|t| t.elapsed()))
        };
        changing = since.is_some();
        if let Some(since) = since {
            let left = left(a_frame, since, last);
            if left == 0 || !ON.on() {
                let_go_rest(if left == 0 { "drawn" } else { "switched off" });
                watch = Watch { rest: [8; 2], ..Watch::default() };
            } else if left == LATE {
                let_go_most();
            }
            continue;
        }
        let Some(out) = out else { continue };
        let [used, budget] = crate::cardmem::usage().unwrap_or_default();
        if let Some((looks, before)) = told.take() {
            if looks == 0 {
                tracing::info!(
                    outside_before_mb = %before,
                    outside_mb = %out,
                    idle_outside_before_mb = before.least >> 20,
                    idle_outside_mb = out.least >> 20,
                    used_mb = used >> 20,
                    budget_mb = budget >> 20,
                    "room on the card: ten seconds later"
                );
            } else {
                told = Some((looks - 1, before));
            }
        }
        // (Behind another program's window the system gives the card to that one: a budget of a few hundred megabytes.)
        if !ON.on() || budget < host.adapter_memory() / 2 {
            watch = Watch::default();
            continue;
        }
        // (While the card is being filled the textures outside count as of high priority.)
        if crate::heapuse::filling() {
            continue;
        }
        let asked = NOW.on() && !std::mem::replace(&mut now, NOW.on());
        now &= NOW.on();
        // (Geometry that is read again is on its way back by itself.)
        let high = out.high.saturating_sub(crate::pieceuse::coming_back());
        let look = Look { out: Outside { high, ..out }, unused: budget.saturating_sub(used) };
        let Some(room) = watch.step(look).or(asked.then_some(MOST)) else { continue };
        let Some(made) = make(host, room, true) else {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| tracing::warn!(outside_mb = %out, "room on the card: none could be made for what lies outside (said once)"));
            continue;
        };
        SEEN[3].fetch_add(1, Relaxed);
        tracing::info!(
            outside_mb = %out,
            used_mb = used >> 20,
            budget_mb = budget >> 20,
            asked_mb = room >> 20,
            room_mb = made.room >> 20,
            maps_mb = made.maps[0] >> 20,
            maps_room_mb = made.maps[1] >> 20,
            idle_outside_mb = out.least >> 20,
            pieces = made.sizes,
            heaps = made.heaps,
            wait_ms = made.ms[0],
            made_ms = made.ms[1],
            back_ms = made.ms[2],
            "room on the card: made for what lies outside (low/normal/high priority)"
        );
        told = Some((10, out));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MB: u64 = 1 << 20;

    fn look(low: u64, normal: u64, high: u64, unused: u64) -> Look {
        Look { out: Outside { least: 0, low: low * MB, normal: normal * MB, high: high * MB }, unused: unused * MB }
    }

    #[test]
    fn room_is_made_for_what_stays_outside_and_not_for_a_moment() {
        let mut watch = Watch::default();
        for _ in 0..Watch::HIGH - 1 {
            assert_eq!(watch.step(look(600, 0, 45, 0)), None);
        }
        // It went by itself.
        assert_eq!(watch.step(look(600, 0, 0, 0)), None);
        for _ in 0..Watch::HIGH - 1 {
            assert_eq!(watch.step(look(600, 0, 45, 0)), None);
        }
        assert_eq!(watch.step(look(600, 0, 45, 0)), Some(77 * MB), "45 MB and some to spare");
        // Nothing soon after, and nothing at all once it is back.
        for _ in 0..200 {
            assert_eq!(watch.step(look(645, 0, 0, 0)), None);
        }
    }

    #[test]
    fn what_does_not_help_is_not_soon_repeated() {
        let mut watch = Watch::default();
        let mut at = Vec::new();
        for second in 0..4000u32 {
            if watch.step(look(900, 400, 700, 0)).is_some() {
                at.push(second);
            }
        }
        let apart: Vec<u32> = at.windows(2).map(|w| w[1] - w[0]).collect();
        assert_eq!(&apart[..5], [20, 40, 80, 160, 320]);
        assert!(apart[5..].iter().all(|&n| n == Watch::LONGEST), "{apart:?}");
        // The most room at once.
        assert_eq!(Watch { high: Watch::HIGH - 1, ..Watch::default() }.step(look(0, 0, 3000, 0)), Some(MOST));
    }

    #[test]
    fn rooms_for_textures_do_not_hold_up_what_every_frame_needs() {
        // 400 MB of textures no room brings back, and at second 640 targets of 45 MB go out, for a minute at a time.
        let mut watch = Watch::default();
        let (mut high, mut out, mut waited) = (0, false, Vec::new());
        for second in 0..2000u32 {
            if second >= 640 && !out && (second - 640).is_multiple_of(60) {
                (out, high) = (true, second);
            }
            let room = watch.step(look(400, 0, if out { 45 } else { 0 }, 100));
            if out && room == Some(77 * MB) {
                waited.push(second - high);
                out = false;
            }
        }
        assert!(waited.len() > 20 && waited.iter().all(|&s| s <= 32), "{waited:?}");
    }

    #[test]
    fn the_same_trouble_again_later_is_a_new_one() {
        // 45 MB are out again 40 s after each room had brought them back: each time it takes the looks it takes, no more.
        let mut watch = Watch::default();
        let (mut rooms, mut out, mut longest, mut next) = (0, 0, 0, 0u32);
        for second in 0..3600u32 {
            let trouble = second >= next;
            out = if trouble { out + 1 } else { 0 };
            longest = longest.max(out);
            if watch.step(look(600, 0, if trouble { 45 } else { 0 }, 0)).is_some() {
                rooms += 1;
                next = second + 40;
            }
        }
        assert_eq!((rooms, longest), (71, 12));
    }

    #[test]
    fn what_comes_back_for_a_moment_only_did_not_help() {
        // A card far over its budget: 24 MB are out, and back for three looks in every twenty.
        let mut watch = Watch::default();
        let rooms = (0..2100u32).filter(|second| watch.step(look(400, 120, if second % 20 < 3 { 0 } else { 24 }, 0)).is_some()).count();
        assert!((2..=9).contains(&rooms), "{rooms} in 35 minutes");
    }

    #[test]
    fn a_card_in_pieces_is_gathered() {
        let mut watch = Watch::default();
        for _ in 0..Watch::GAPS - 1 {
            assert_eq!(watch.step(look(440, 57, 0, 170)), None);
        }
        assert_eq!(watch.step(look(440, 57, 0, 170)), Some(MOST));
        // Over the budget nothing of lower priority comes back, whatever is gathered.
        let mut watch = Watch::default();
        assert!((0..100).all(|_| watch.step(look(440, 57, 0, 0)).is_none()));
    }

    #[test]
    fn a_piece_goes_ahead_of_what_does_not_fit_what_is_open() {
        let mut open = 0;
        let mut held: Vec<u64> = [64, 32, 16, 8, 8, 8, 4, 4].map(|mb| mb * MB).to_vec();
        let mut gone = |open: &mut u64, bytes: u64, many: bool| -> Vec<u64> {
            let which = give(open, &held, bytes, many);
            held.drain(which).map(|size| size / MB).collect()
        };
        // Two targets of 1.5 MB fit a piece of 4; the third needs the next.
        let size = MB + MB / 2;
        assert_eq!(gone(&mut open, size, false), [4]);
        assert_eq!(gone(&mut open, size, false), []);
        assert_eq!(gone(&mut open, size, false), [4]);
        // One of 5.6 MB gets a piece that holds it, though 2.5 are open; what is left of either is for small ones.
        assert_eq!(gone(&mut open, 5 * MB + 600 * 1024, false), [8]);
        assert_eq!(open, 2 * MB + MB / 2);
        // A large one takes the smallest that holds it, many small ones the smallest there are.
        assert_eq!(gone(&mut open, 24 * MB, false), [32]);
        assert_eq!(gone(&mut open, 30 * MB, true), [16, 8, 8]);
        // One larger than any takes the largest, and with none left nothing goes.
        assert_eq!(give(&mut 0, &[32, 32, 16, 8, 8].map(|mb| mb * MB), 45 * MB, false), 0..2);
        assert_eq!(gone(&mut open, 96 * MB, false), [64]);
        assert_eq!(gone(&mut open, 96 * MB, false), []);
        assert_eq!(gone(&mut open, 96 * MB, true), []);
    }

    #[test]
    fn the_room_goes_in_two_steps_once_the_world_is_drawn() {
        let s = Duration::from_secs;
        assert_eq!(left(2, s(60), None), u64::MAX, "the pause menu");
        assert_eq!(left(5000, s(1), Some(s(0))), u64::MAX, "still being made");
        assert_eq!(left(5000, s(4), Some(s(2))), LATE);
        assert_eq!(left(5000, s(10), Some(s(5))), LATE);
        assert_eq!(left(5000, s(10), Some(s(1))), u64::MAX, "the last large ones");
        assert_eq!(left(5000, s(10), Some(s(7))), 0);
        assert_eq!(left(5000, s(10), None), 0, "nothing was made of it");
        assert_eq!(left(2, s(601), None), 0);
        // The largest pieces stay, as many as hold it.
        let held = [32, 16, 16, 8, 8, 8, 4].map(|mb| mb * MB);
        assert_eq!(first(&held, LATE), 5);
        assert_eq!((first(&held, 32 * MB), first(&held, 33 * MB), first(&held, 1000 * MB), first(&[], LATE)), (1, 2, 7, 0));
    }

    /// The question's structure as the kernel's headers have it (`d3dkmthk.h`), asked of this process.
    #[test]
    fn the_question_has_the_kernels_shape() {
        assert_eq!(std::mem::offset_of!(Statistics, adapter), 4);
        assert_eq!(std::mem::offset_of!(Statistics, process), 16);
        assert_eq!(std::mem::offset_of!(Statistics, result), 24);
        assert_eq!(std::mem::offset_of!(Statistics, which), 800);
    }
}
