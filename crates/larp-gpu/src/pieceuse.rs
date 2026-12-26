//! TENSOR: on a card that cannot hold all of the streamed geometry, the heaps no frame reads leave it first
//! (`LARP_GEOMETRY_BY_USE=1`, a live switch; off by default: at the canal and by the sea it gained nothing).
//!
//! The title keeps the models it may need again for as long as its streaming pool has room. On the console that
//! costs nothing. Here each of them has a copy on the card (`crate::pieces`), at the priority of the render
//! targets: 519 MB after six minutes of play and 853 after fifty, on a card of 4 GB. What lay there for no frame
//! pushed out textures that every frame reads.
//!
//! So a thread looks every second which 64 KiB of the pieces' buffers were named since the last look
//! (`crate::pieces` `named`: each lookup of a host copy, and the staged views the lists took). A heap of the
//! pieces' own (`crate::heaps` `Kind::CardTilesFixed`) of which nothing was named for [`WAIT`] looks gets the
//! lowest priority: where the system must make room, it takes that heap before any texture. Named again, it gets
//! the priority of the render targets back at the next look, and the system fetches it.
//!
//! Which buffer a program picks by an index it computes no list tells. Where such a one runs, every view it may pick
//! is named every [`PICKED_EVERY`] looks (`crate::draw` `each_picked`; `LARP_GEOMETRY_PICKED=0`, a live switch, leaves
//! that out).
//!
//! Nothing of the picture depends on any of it. A heap in the PC's memory holds the same bytes and is read there:
//! slower, never wrong.
//!
//! **Against moving the same heaps back and forth.** A heap that falls moves only once the system wants its room.
//! One that fell and is read again waits twice as long the next time, up to [`WAIT_MOST`] looks. At most [`FALLS`]
//! bytes of heaps fall and [`RISES`] rise at a look. While hardly any heap is read (a menu, a loading screen, a
//! cut to black) none counts as unread.
//!
//! Turned off again it gives every heap its priority back and leaves it there. While it is on, the line "geometry by
//! use" says how much of the geometry the frames name, and how much of it could leave if its memory went in steps of
//! 64 KiB, of 256 KiB, of a chunk or of a heap.

use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::{
    D3D12_RESIDENCY_PRIORITY, D3D12_RESIDENCY_PRIORITY_HIGH, D3D12_RESIDENCY_PRIORITY_MINIMUM, ID3D12Device1,
    ID3D12Heap, ID3D12Pageable,
};
use windows::core::Interface;

use crate::live::Live;

static ON: Live = Live::new("LARP_GEOMETRY_BY_USE", false);
static PICKED: Live = Live::new("LARP_GEOMETRY_PICKED", true);

/// Between two looks.
const EVERY: Duration = Duration::from_secs(1);
/// The looks a heap goes unread before it falls: at first, and at most.
const WAIT: u32 = 20;
const WAIT_MOST: u32 = 160;
/// The most bytes of heaps that fall at a look, and that rise: what lay in the PC's memory comes back over the bus.
const FALLS: u64 = 16 << 20;
const RISES: u64 = 64 << 20;
/// While fewer than one heap in so many is read, none counts as unread.
const QUIET: usize = 16;
/// Looks between two at which the views a program may pick are named: fewer than [`WAIT`], and a part of [`SAID_EVERY`].
const PICKED_EVERY: u64 = 10;
/// Looks between two lines of the log.
const SAID_EVERY: u64 = 30;
/// Looks for which what was raised counts as on its way back ([`coming_back`]).
const COMES: usize = 10;
/// The steps the line counts unread bytes on, besides a chunk and a heap.
const STEPS: [u64; 2] = [64 << 10, 256 << 10];

/// The MiB of the fed graphics heap written since the last line of the log, a bit each.
static FED: [AtomicU64; 8] = [const { AtomicU64::new(0) }; 8];

/// Its heaps of [`FED_HEAP`] (`crate::poolheap` `fed_row`) written since [`Idle`] first looked, a bit each.
static FED_HEAPS: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];
const FED_HEAP: u64 = 4 << 20;

/// Bytes `[at, at + len)` of the fed graphics heap go up (`crate::heapfeed` `send`).
pub(crate) fn fed_written(at: u64, len: u64) {
    let last = at + len.max(1) - 1;
    mark(&FED, at >> 20, last >> 20);
    mark(&FED_HEAPS, at / FED_HEAP, last / FED_HEAP);
}

/// Sets the bits `first` to `last` of `words`, as far as they go.
fn mark(words: &[AtomicU64], first: u64, last: u64) {
    for n in first..=last {
        let Some(word) = words.get((n / 64) as usize) else { return };
        let bit = 1u64 << (n % 64);
        if word.load(Relaxed) & bit == 0 {
            word.fetch_or(bit, Relaxed);
        }
    }
}

/// How many of the first `n` bits of `words` are not set.
fn unmarked(words: &[AtomicU64], n: u64) -> u64 {
    (0..n).filter(|n| words.get((n / 64) as usize).is_some_and(|word| word.load(Relaxed) >> (n % 64) & 1 == 0)).count() as u64
}

/// Whether one of the ranges `read`, in order and apart from one another, holds a byte of `[from, to)`.
pub(crate) fn touches(read: &[(usize, usize)], from: usize, to: usize) -> bool {
    let next = read.partition_point(|range| range.1 <= from);
    read.get(next).is_some_and(|range| range.0 < to)
}

/// Says once a minute how much of the card's large buffers no frame uses, and does nothing about it: copies of title
/// memory of 1 MB and more (`crate::shadow` `large_copies`), and heaps of the title's graphics heap that were filled once
/// and never written again. On the thread of `crate::room`'s looks.
#[derive(Default)]
pub(crate) struct Idle {
    /// Looks in a row that found the world drawn: a menu names none of it.
    world: u32,
    said: Option<Instant>,
    /// The marks of the graphics heap are of what was written after its first fill.
    fed: bool,
}

impl Idle {
    const WORLD: u32 = 30;
    const EVERY: Duration = Duration::from_secs(60);
    /// The frames after which a copy counts as unnamed, as for the shadow maps (`crate::resource`).
    const UNNAMED: u64 = 300;
    /// How many of the largest are said by address.
    const SAID: usize = 5;

    /// One look, at `draws` a frame.
    pub(crate) fn look(&mut self, draws: u64) {
        self.world = if draws >= crate::room::WORLD_DRAWS { self.world.saturating_add(1) } else { 0 };
        if self.world < Self::WORLD || self.said.is_some_and(|at| at.elapsed() < Self::EVERY) {
            return;
        }
        self.said = Some(Instant::now());
        // (What a list reaches by a staged view, or a program by an index it computes, names no copy.)
        let mut read: Vec<(usize, usize)> = Vec::new();
        let mut note = |at: u64, bytes: u64| read.push((at as usize, (at + bytes) as usize));
        crate::descriptor::stage::each_buffer(&mut note);
        crate::draw::each_picked(&mut note);
        let mut copies = crate::shadow::large_copies(&crate::shadow::joined(read));
        let mb_of = |is: &dyn Fn(&crate::shadow::Large) -> bool| copies.iter().filter(|c| is(c)).map(|c| c.len).sum::<u64>() >> 20;
        let [all, card, pc] = [mb_of(&|_| true), mb_of(&|c| c.card), mb_of(&|c| !c.card)];
        let [unnamed_card, unnamed_pc] = [true, false].map(|on| mb_of(&|c| c.card == on && c.unnamed > Self::UNNAMED));
        let count = copies.len();
        copies.retain(|c| c.unnamed > Self::UNNAMED);
        copies.sort_unstable_by_key(|c| std::cmp::Reverse(c.len));
        let largest: Vec<String> = copies
            .iter()
            .take(Self::SAID)
            .map(|c| format!("{:#x} {} MB {} frames{}", c.start, c.len >> 20, c.unnamed, if c.card { "" } else { " (PC)" }))
            .collect();
        // (The writes are noted on a small card only: -1 on others, and before the first fill is behind.)
        let heaps = crate::heapfeed::card_buffer().map_or(0, |(_, _, bytes)| bytes.div_ceil(FED_HEAP));
        let unwritten = if self.fed { unmarked(&FED_HEAPS, heaps) as i64 } else { -1 };
        if !self.fed && heaps != 0 && crate::heaps::tight_card() {
            FED_HEAPS.iter().for_each(|word| word.store(0, Relaxed));
            self.fed = true;
        } else if self.fed {
            crate::heapfeed::leave_zeros_out();
        }
        tracing::info!(
            copies = count,
            copies_mb = all,
            on_card_mb = card,
            in_pc_mb = pc,
            unnamed = copies.len(),
            unnamed_on_card_mb = unnamed_card,
            unnamed_in_pc_mb = unnamed_pc,
            largest = %largest.join(", "),
            fed_heaps = heaps,
            fed_heaps_unwritten = unwritten,
            fed_heap_by_card_mb = crate::heapfeed::cards_own_bytes() >> 20,
            "large buffers by use: copies of title memory of 1 MB and more, and of them those no frame named for {} frames; \
             4 MB heaps of the title's graphics heap, and of them those never written since the first of these lines",
            Self::UNNAMED
        );
    }
}

/// The bytes raised at the last [`COMES`] looks.
static COMING: AtomicU64 = AtomicU64::new(0);

/// How many bytes of heaps read again got their priority back in the last seconds. Until the system has fetched them they
/// lie outside the card at high priority, and nothing is wrong (`crate::room`).
pub(crate) fn coming_back() -> u64 {
    COMING.load(Relaxed)
}

/// What is known of a heap from one look to the next.
struct Kept {
    bytes: u64,
    /// Looks since it was last read.
    unread: u32,
    /// The looks it goes unread before it falls.
    wait: u32,
    /// It has the lowest priority.
    low: bool,
}

/// What a look changes.
#[derive(Default)]
struct Changes {
    /// Heaps that get the lowest priority, and their bytes.
    falls: Vec<usize>,
    fallen: u64,
    /// Heaps that get the render targets': those read again, and those a look sees first (a heap that fell, emptied
    /// and was taken for a new chunk still has the lowest).
    rises: Vec<usize>,
    /// The bytes of those read again.
    back: u64,
}

/// The heaps, by their address.
#[derive(Default)]
struct Uses(HashMap<usize, Kept>);

impl Uses {
    /// One look: the heaps there are, the bytes of each and whether it was read since the last look; none where
    /// nothing tells, and it stays as it is. With `on` false none stays low.
    fn step(&mut self, heaps: &[(usize, u64, Option<bool>)], on: bool) -> Changes {
        let there: HashSet<usize> = heaps.iter().map(|h| h.0).collect();
        self.0.retain(|heap, _| there.contains(heap));
        let [read, unread] = [true, false].map(|is| heaps.iter().filter(|h| h.2 == Some(is)).count());
        let quiet = read * QUIET < read + unread;
        let mut changes = Changes::default();
        let mut unread: Vec<(u32, usize)> = Vec::new();
        for &(heap, bytes, read) in heaps {
            let k = self.0.entry(heap).or_insert_with(|| {
                changes.rises.push(heap);
                Kept { bytes, unread: 0, wait: WAIT, low: false }
            });
            if read != Some(false) || !on {
                k.unread = 0;
                if k.low && (!on || changes.back < RISES) {
                    k.low = false;
                    if read.is_some_and(|read| read) {
                        k.wait = (k.wait * 2).min(WAIT_MOST);
                    }
                    changes.back += bytes;
                    changes.rises.push(heap);
                }
            } else if !quiet {
                k.unread += 1;
                if !k.low && k.unread >= k.wait {
                    unread.push((k.unread, heap));
                }
            }
        }
        // (Those unread for longest first.)
        unread.sort_unstable_by(|a, b| b.cmp(a));
        for (_, heap) in unread {
            if changes.fallen >= FALLS {
                break;
            }
            if let Some(k) = self.0.get_mut(&heap) {
                k.low = true;
                changes.fallen += k.bytes;
                changes.falls.push(heap);
            }
        }
        changes
    }

    /// The bytes of those with the lowest priority.
    fn low(&self) -> u64 {
        self.0.values().filter(|k| k.low).map(|k| k.bytes).sum()
    }
}

/// Starts the looks, once, on a card whose geometry lies in small heaps of its own (`crate::heaps` `tight_card`),
/// where heaps have priorities at all.
pub(crate) fn start() {
    static STARTED: std::sync::Once = std::sync::Once::new();
    if STARTED.is_completed() || crate::host::host().is_none() {
        return;
    }
    STARTED.call_once(|| {
        // (Where the geometry is at its pool's own priority none of it is raised or lowered.)
        if !crate::heaps::tight_card()
            || crate::hostmem::hot_level() == 0
            || !crate::hostmem::geometry_high()
            || !crate::pieces::keep_marks()
        {
            return;
        }
        if let Err(error) = std::thread::Builder::new().name("larp-piece-use".into()).spawn(looks) {
            tracing::warn!(%error, "geometry by use: no thread for the looks, every heap keeps its priority");
        }
    });
}

/// Gives `heaps` the residency priority `priority`.
fn tell(host: &crate::host::Host, heaps: &[ID3D12Heap], priority: D3D12_RESIDENCY_PRIORITY) {
    if heaps.is_empty() {
        return;
    }
    let Ok(device) = host.device.cast::<ID3D12Device1>() else { return };
    let objects: Vec<Option<ID3D12Pageable>> =
        heaps.iter().filter_map(|heap| heap.cast::<ID3D12Pageable>().ok()).map(Some).collect();
    let priorities = vec![priority; objects.len()];
    // SAFETY: live heaps, and as many priorities.
    let told = unsafe { device.SetResidencyPriority(objects.len() as u32, objects.as_ptr(), priorities.as_ptr()) };
    if let Err(error) = told {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::warn!(%error, "geometry by use: the system refused a priority (said once)"));
    }
}

/// A heap at a look: its bytes, and the newest mark of what lies in it; none where something of it is no piece's.
struct Seen {
    bytes: u64,
    newest: Option<u32>,
    heap: ID3D12Heap,
}

/// The bytes of `chunks` (address, bytes) in steps of `step`, at most a chunk, whose newest mark `is` so.
fn of_steps(chunks: &[(u64, u64)], step: u64, is: &dyn Fn(u32) -> bool) -> u64 {
    let one = |&(at, bytes): &(u64, u64)| {
        let step = step.min(bytes);
        (0..bytes / step).filter(|n| is(crate::pieces::newest(at + n * step, step))).count() as u64 * step
    };
    chunks.iter().map(one).sum()
}

fn looks() {
    let mut uses = Uses::default();
    // The marks' count at the last looks, oldest first.
    let mut looked: VecDeque<u32> = VecDeque::new();
    let mut raised: VecDeque<u64> = VecDeque::new();
    let (mut look, mut fell, mut back) = (0u64, 0u64, 0u64);
    loop {
        std::thread::sleep(EVERY);
        if !ON.on() && uses.0.values().all(|kept| !kept.low) {
            uses.0.clear();
            looked.clear();
            raised.clear();
            COMING.store(0, Relaxed);
            continue;
        }
        let Some(host) = crate::host::host() else { continue };
        // What the lists reach by a staged view they took is named here.
        crate::descriptor::stage::each_buffer(crate::pieces::named);
        let pieces = crate::pieces::spread_names();
        let since = looked.back().copied().unwrap_or(0);
        // (Nothing is old before there were as many looks.)
        let old = if looked.len() == WAIT as usize { looked.front().copied().unwrap_or(0) } else { 0 };
        looked.push_back(crate::pieces::mark_now());
        if looked.len() > WAIT as usize {
            looked.pop_front();
        }
        // (The pieces' lock is never taken under the chunks'.)
        let starts: HashMap<u64, u64> = crate::pieces::reserved_at().into_iter().collect();
        let mut held: Vec<(Option<u64>, u64, ID3D12Heap)> = Vec::new();
        crate::sparse::each_chunk(|buffer, at, bytes, heap| {
            held.push((starts.get(&buffer).map(|start| start + at), bytes, heap.clone()));
        });
        // The pieces' chunks: address and bytes.
        let chunks: Vec<(u64, u64)> = held.iter().filter_map(|&(at, bytes, _)| Some((at?, bytes))).collect();
        look += 1;
        let said = look.is_multiple_of(SAID_EVERY) && !chunks.is_empty();
        let by_lists = if said { of_steps(&chunks, STEPS[0], &|mark| mark >= since) } else { 0 };
        if look.is_multiple_of(PICKED_EVERY) && PICKED.on() {
            crate::draw::each_picked(crate::pieces::named);
        }
        let mut heaps: HashMap<usize, Seen> = HashMap::new();
        for (at, bytes, heap) in held {
            // (Not a piece's: ray tracing's, or of a buffer made since.)
            let newest = at.map(|at| crate::pieces::newest(at, bytes));
            heaps
                .entry(heap.as_raw() as usize)
                .and_modify(|seen| seen.newest = seen.newest.zip(newest).map(|(a, b)| a.max(b)))
                .or_insert_with(|| {
                    // SAFETY: a plain query of a live heap.
                    let desc = unsafe { heap.GetDesc() };
                    Seen { bytes: desc.SizeInBytes, newest, heap }
                });
        }
        // (While the card is filled again every priority stays: `crate::heapuse` tells by the lowest class what lies
        // outside.)
        let changes = if crate::heapuse::filling() {
            Changes::default()
        } else {
            let list: Vec<(usize, u64, Option<bool>)> =
                heaps.iter().map(|(&raw, seen)| (raw, seen.bytes, seen.newest.map(|mark| mark >= since))).collect();
            uses.step(&list, ON.on())
        };
        let of = |raws: &[usize]| -> Vec<ID3D12Heap> {
            raws.iter().filter_map(|raw| heaps.get(raw)).map(|seen| seen.heap.clone()).collect()
        };
        tell(host, &of(&changes.rises), D3D12_RESIDENCY_PRIORITY_HIGH);
        tell(host, &of(&changes.falls), D3D12_RESIDENCY_PRIORITY_MINIMUM);
        raised.push_back(changes.back);
        if raised.len() > COMES {
            raised.pop_front();
        }
        COMING.store(raised.iter().sum(), Relaxed);
        (fell, back) = (fell + changes.fallen, back + changes.back);
        if !said {
            continue;
        }
        let chunk_bytes = chunks.iter().map(|chunk| chunk.1).sum::<u64>();
        let named = of_steps(&chunks, STEPS[0], &|mark| mark >= since);
        let unread = [STEPS[0], STEPS[1], u64::MAX].map(|step| of_steps(&chunks, step, &|mark| mark < old));
        let bytes_of =
            |is: &dyn Fn(&Seen) -> bool| heaps.values().filter(|seen| is(seen)).map(|seen| seen.bytes).sum::<u64>();
        let fed_written = FED.iter().map(|word| word.swap(0, Relaxed).count_ones()).sum::<u32>();
        tracing::info!(
            pieces_mb = pieces >> 20,
            chunks_mb = chunk_bytes >> 20,
            heaps = heaps.len(),
            heaps_mb = bytes_of(&|_| true) >> 20,
            named_mb = by_lists >> 20,
            picked_too_mb = named.saturating_sub(by_lists) >> 20,
            unread_64k_mb = unread[0] >> 20,
            unread_256k_mb = unread[1] >> 20,
            unread_chunks_mb = unread[2] >> 20,
            unread_heaps_mb = bytes_of(&|seen| seen.newest.is_some_and(|mark| mark < old)) >> 20,
            low_mb = uses.low() >> 20,
            low_outside_mb = crate::room::lowest_outside(host).unwrap_or(0) >> 20,
            fell_mb = fell >> 20,
            back_mb = back >> 20,
            fed_heap_written_mb = fed_written,
            fed_heap_by_card_mb = crate::heapfeed::cards_own_bytes() >> 20,
            "geometry by use: the pieces, their chunks and heaps; what the lists named since the last look, and what more a \
             program may have picked; what none named for {} s in steps of 64 KiB, 256 KiB, a chunk, a heap; the heaps at \
             the lowest priority for it",
            u64::from(WAIT) * EVERY.as_secs()
        );
        (fell, back) = (0, 0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const HEAP: u64 = 4 << 20;

    #[test]
    fn heaps_never_written_are_counted() {
        let words = [const { AtomicU64::new(0) }; 2];
        // A graphics heap of 174 MB: 44 heaps.
        assert_eq!(unmarked(&words, 44), 44);
        mark(&words, 0, 0);
        mark(&words, 10, 12);
        mark(&words, 12, 12);
        assert_eq!(unmarked(&words, 44), 40);
        mark(&words, 60, 70);
        assert_eq!((unmarked(&words, 44), unmarked(&words, 128)), (40, 113));
        // Past what there are bits for nothing is noted, and nothing counted.
        mark(&words, 127, 500);
        assert_eq!(unmarked(&words, 1000), 112);
    }

    #[test]
    fn a_range_read_names_what_it_touches() {
        let read = [(100, 200), (300, 400)];
        assert!(touches(&read, 0, 101) && touches(&read, 199, 250) && touches(&read, 150, 160) && touches(&read, 0, 1000));
        assert!(!touches(&read, 0, 100) && !touches(&read, 200, 300) && !touches(&read, 400, 500) && !touches(&[], 0, 9));
    }

    /// `n` heaps, of which the first `read` were read.
    fn heaps(n: usize, read: usize) -> Vec<(usize, u64, Option<bool>)> {
        (1..=n).map(|heap| (heap, HEAP, Some(heap <= read))).collect()
    }

    #[test]
    fn a_heap_unread_for_a_while_falls_and_comes_back_for_longer() {
        let mut uses = Uses::default();
        // (Heaps seen first are told the targets' priority.)
        assert_eq!(uses.step(&heaps(4, 4), true).rises.len(), 4);
        for _ in 1..WAIT {
            assert!(uses.step(&heaps(4, 3), true).falls.is_empty());
        }
        assert_eq!(uses.step(&heaps(4, 3), true).falls, [4]);
        assert_eq!(uses.low(), HEAP);
        let again = uses.step(&heaps(4, 4), true);
        assert_eq!((again.rises, again.back), (vec![4], HEAP));
        for _ in 1..2 * WAIT {
            assert!(uses.step(&heaps(4, 3), true).falls.is_empty());
        }
        assert_eq!(uses.step(&heaps(4, 3), true).falls, [4]);
    }

    #[test]
    fn a_few_megabytes_move_at_a_look() {
        let mut uses = Uses::default();
        for _ in 0..WAIT {
            uses.step(&heaps(100, 50), true);
        }
        assert_eq!(uses.low(), FALLS);
        for _ in 0..WAIT {
            assert!(uses.step(&heaps(100, 50), true).fallen <= FALLS);
        }
        assert_eq!(uses.low(), 50 * HEAP);
        assert_eq!(uses.step(&heaps(100, 100), true).back, RISES);
        assert_eq!(uses.low(), 50 * HEAP - RISES);
    }

    #[test]
    fn nothing_is_unread_while_hardly_anything_is_read() {
        let mut uses = Uses::default();
        for _ in 0..3 * WAIT {
            assert!(uses.step(&heaps(100, 3), true).falls.is_empty());
        }
        // Heaps of which nothing tells whether they are read do not count as read.
        let mut uses = Uses::default();
        let others = (201..=300).map(|heap| (heap, HEAP, None));
        let all: Vec<_> = heaps(100, 3).into_iter().chain(others).collect();
        for _ in 0..3 * WAIT {
            assert!(uses.step(&all, true).falls.is_empty());
        }
    }

    #[test]
    fn a_heap_of_which_nothing_tells_never_falls() {
        let mut uses = Uses::default();
        for _ in 0..3 * WAIT {
            assert!(uses.step(&[(1, HEAP, Some(true)), (2, HEAP, None)], true).falls.is_empty());
        }
    }

    #[test]
    fn switched_off_none_stays_low() {
        let mut uses = Uses::default();
        for _ in 0..3 * WAIT {
            uses.step(&heaps(100, 50), true);
        }
        assert_eq!(uses.low(), 50 * HEAP);
        assert_eq!(uses.step(&heaps(100, 50), false).back, 50 * HEAP);
        assert_eq!(uses.low(), 0);
        assert!((0..3 * WAIT).all(|_| uses.step(&heaps(100, 50), false).falls.is_empty()));
    }
}
