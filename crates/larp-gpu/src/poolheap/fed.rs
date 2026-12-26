//! TENSOR: the parts of the title's graphics heap that hold nothing take no memory of the card.
//!
//! The heap's card buffer (`crate::heapfeed`) lies over a row of heaps of 4 MB ([`super::fed_row`]). In ten minutes of play
//! 15 of the 44 were never written after the first fill, 60 MB, and four of them at the most are the card's own. The title
//! lays the heap out for the most it may ever need.
//!
//! So a minute after the world is there each part is asked for three things: that it was zeros at the first fill, that
//! nothing was written to it since (no copy of the feed's, no program's or list's write, not one of the title's frame heaps
//! the card alone writes), and that title memory holds zeros there now. Such a part's tiles are mapped to one heap of zeros
//! all of them share, on the graphics queue ahead of the next submission's lists, and its own heap goes once that submission
//! has finished. A read finds what it found before.
//!
//! The first write to such a part ([`touched`]) makes a new heap for it, zeros too, and maps its tiles there ahead of the
//! write: a copy of the feed's runs behind the mapping on the copy queue, and a list's write is said while the list is
//! recorded. That part then stays. A part's mark is set before the parts left out are read, and those are said before the
//! marks are read again, so one of the two sees the other.

use std::sync::atomic::Ordering::SeqCst;

use super::*;

/// `LARP_FED_HEAP_ZEROS=1` (a live switch); turned off again, the parts left out stay so until written.
///
/// Off: in eleven minutes of the city it left no part out, and a write can still reach the heap all of them share: a copy of
/// the feed's right after a list has brought the part back ([`go_up`] says nothing of its mapping then), and any write where
/// no heap can be made for the part.
static ON: crate::live::Live = crate::live::Live::new("LARP_FED_HEAP_ZEROS", false);

/// The most parts there are marks for: a longer row is left as it is.
const PARTS: u32 = 128;

/// A bit for each part.
struct Marks([AtomicU64; 2]);

impl Marks {
    const fn new() -> Marks {
        Marks([const { AtomicU64::new(0) }; 2])
    }

    fn get(&self) -> u128 {
        u128::from(self.0[0].load(SeqCst)) | u128::from(self.0[1].load(SeqCst)) << 64
    }

    fn add(&self, marks: u128) {
        self.0[0].fetch_or(marks as u64, SeqCst);
        self.0[1].fetch_or((marks >> 64) as u64, SeqCst);
    }

    fn take(&self, marks: u128) {
        self.0[0].fetch_and(!(marks as u64), SeqCst);
        self.0[1].fetch_and(!((marks >> 64) as u64), SeqCst);
    }

    fn set(&self, marks: u128) {
        self.0[0].store(marks as u64, SeqCst);
        self.0[1].store((marks >> 64) as u64, SeqCst);
    }
}

/// Written since the first fill; zeros at it; on the heap of zeros now.
static TOUCHED: Marks = Marks::new();
static EMPTY: Marks = Marks::new();
static LEFT: Marks = Marks::new();
/// A part's bytes; 0: no row yet, or one too long.
static PART: AtomicU64 = AtomicU64::new(0);

/// A buffer over the row from its tile `first` on.
struct Over {
    buffer: ID3D12Resource,
    first: u32,
    tiles: u32,
}

struct Fed {
    over: Vec<Over>,
    row: Row,
    /// The heap each part lies in now.
    heaps: Vec<ID3D12Heap>,
    /// Made with the first part left out.
    zeros: Option<ID3D12Heap>,
}
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Fed {}

static FED: Mutex<Option<Fed>> = Mutex::new(None);

fn fed() -> std::sync::MutexGuard<'static, Option<Fed>> {
    FED.lock().unwrap_or_else(|e| e.into_inner())
}

/// The parts of `part` bytes that `[at, at + len)` meets, a bit each.
fn parts_of(at: u64, len: u64, part: u64) -> u128 {
    let (first, last) = (at / part, (at + len.max(1) - 1) / part);
    if first >= u64::from(PARTS) {
        return 0;
    }
    let to_last = u128::MAX >> (127 - last.min(127));
    to_last & u128::MAX << first
}

fn each(mut marks: u128) -> impl Iterator<Item = u32> {
    std::iter::from_fn(move || {
        let next = marks.trailing_zeros();
        marks &= marks.wrapping_sub(1);
        (next < 128).then_some(next)
    })
}

/// Where part `part` of a row in pieces of `piece` tiles lies in a buffer of `tiles` tiles from the row's tile `first` on:
/// the buffer's first tile of it, how many, and the first one's place in the part.
fn within(part: u32, piece: u32, first: u32, tiles: u32) -> Option<(u32, u32, u32)> {
    let from = (part * piece).max(first);
    let to = ((part + 1) * piece).min(first + tiles);
    (from < to).then(|| (from - first, to - from, from - part * piece))
}

/// The row was made and `buffer`, the heap's card buffer, lies over all of it.
pub(super) fn begun(buffer: &ID3D12Resource, row: &Tiled, tiles: u32) {
    TOUCHED.set(0);
    EMPTY.set(0);
    LEFT.set(0);
    let fits = row.row.ends.is_empty() && row.heaps.len() <= PARTS as usize;
    PART.store(if fits { u64::from(row.row.piece) * PAGE as u64 } else { 0 }, SeqCst);
    *fed() = Some(Fed {
        over: vec![Over { buffer: buffer.clone(), first: 0, tiles }],
        row: row.row.clone(),
        heaps: row.heaps.to_vec(),
        zeros: None,
    });
}

/// A buffer that shows `bytes` of the row from its tile `first` on ([`super::buffer_over`]), wherever its parts lie.
pub(crate) fn over(host: &crate::host::Host, first: u32, bytes: u64) -> Option<ID3D12Resource> {
    let mut fed = fed();
    let fed = fed.as_mut()?;
    let row = Tiled { heaps: Arc::from(fed.heaps.clone()), row: fed.row.clone() };
    let buffer = buffer_over(host, &row, first, bytes)?;
    let tiles = u32::try_from(bytes.div_ceil(PAGE as u64)).ok()?;
    fed.over.push(Over { buffer: buffer.clone(), first, tiles });
    Some(buffer)
}

/// Whether title memory `[from, from + len)` holds zeros alone; not, where it cannot be read.
fn zeros(from: usize, len: usize) -> bool {
    const STEP: usize = 64 << 10;
    let mut read = vec![0u64; STEP / 8];
    (0..len).step_by(STEP).all(|at| {
        let n = STEP.min(len - at);
        // (What a short last read leaves as it was is zeros too: every step before it was.)
        crate::safecopy::copy_known((from + at) as *const u8, read.as_mut_ptr().cast(), n) && read.iter().all(|&word| word == 0)
    })
}

/// Of the parts `asked`, those whose title memory holds zeros alone, for a heap of `len` bytes at `start`. (Past the
/// heap's end the row holds zeros nobody writes.)
fn zeros_in(start: usize, len: usize, part: usize, asked: u128) -> u128 {
    each(asked)
        .filter(|&n| {
            let from = n as usize * part;
            from >= len || zeros(start + from, part.min(len - from))
        })
        .fold(0, |all, n| all | 1 << n)
}

/// The heap `[start, start + len)` goes up whole for the first time.
pub(crate) fn filled(start: usize, len: usize) {
    let part = PART.load(SeqCst) as usize;
    if part == 0 || !ON.on() {
        return;
    }
    let all = parts_of(0, len as u64, part as u64);
    EMPTY.set(zeros_in(start, len, part, all));
}

/// Bytes `[at, at + len)` of the heap are about to be written: by a copy that goes up next, or by the list being recorded.
/// True where a part of them had no memory of its own: its mapping waits for [`super::send`].
#[inline]
pub(crate) fn touched(at: u64, len: u64) -> bool {
    let part = PART.load(Relaxed);
    if part == 0 {
        return false;
    }
    let parts = parts_of(at, len, part);
    if TOUCHED.get() & parts != parts {
        TOUCHED.add(parts);
    }
    LEFT.get() & parts != 0 && come_back(parts)
}

/// As [`touched`], for the copies of one drain of the feed: `first`, that of the first fill, which marks nothing.
pub(crate) fn go_up(copies: impl Iterator<Item = (u64, u64)>, first: bool) -> bool {
    let part = PART.load(Relaxed);
    if part == 0 {
        return false;
    }
    let parts = copies.filter(|&(_, len)| !first || len < part).fold(0, |all, (at, len)| all | parts_of(at, len, part));
    if TOUCHED.get() & parts != parts {
        TOUCHED.add(parts);
    }
    LEFT.get() & parts != 0 && come_back(parts)
}

/// Part `n` of `fed` lies in `heap` from the next submission on.
fn lay(fed: &mut Fed, n: u32, heap: &ID3D12Heap) {
    let old = std::mem::replace(&mut fed.heaps[n as usize], heap.clone());
    let mut mappings = MAPPINGS.lock().unwrap_or_else(|e| e.into_inner());
    for over in &fed.over {
        let Some((at, tiles, from)) = within(n, fed.row.piece, over.first, over.tiles) else { continue };
        // (The buffer holds the heap it held by this number no longer; the mapping does until it has run.)
        hold_as(&over.buffer, heap, n as usize);
        mappings.push(Mapping {
            resource: over.buffer.clone(),
            heap: heap.clone(),
            ranges: vec![(from, tiles)],
            skips: Vec::new(),
            at,
            tiles,
            old: Some(old.clone()),
        });
    }
    drop(mappings);
    MAPPINGS_DUE.store(true, Release);
}

fn heap(host: &crate::host::Host, piece: u32) -> Option<ID3D12Heap> {
    let made = heaps_in_row(host, crate::hostmem::Pool::FedHeap, u64::from(piece) * PAGE as u64, piece, "a part of the title's graphics heap")?;
    made.heaps.first().cloned()
}

/// The parts of `parts` that are left out get memory of their own. Whether there were any.
#[cold]
fn come_back(parts: u128) -> bool {
    let Some(host) = crate::host::host() else { return false };
    let mut fed = fed();
    let Some(fed) = fed.as_mut() else { return false };
    let parts = LEFT.get() & parts;
    for n in each(parts) {
        let Some(own) = heap(host, fed.row.piece) else {
            tracing::warn!(part = n, "fed graphics heap: no memory for a part that is written now: what is written there is lost");
            continue;
        };
        lay(fed, n, &own);
        LEFT.take(1 << n);
    }
    if parts != 0 {
        tracing::info!(
            parts = parts.count_ones(),
            left_out = LEFT.get().count_ones(),
            "fed graphics heap: parts that held nothing are written and have memory of their own again"
        );
    }
    parts != 0
}

/// Leaves out the parts that hold nothing (module comment) of the heap `[start, start + len)`, of which `own` are the
/// ranges the card alone writes, by address.
pub(crate) fn leave_out(start: usize, len: usize, own: &[(usize, usize)]) {
    let part = PART.load(SeqCst);
    if part == 0 || !ON.on() {
        return;
    }
    let own = own
        .iter()
        .filter(|&&(from, to)| from >= start && to > from)
        .fold(0, |all, &(from, to)| all | parts_of((from - start) as u64, (to - from) as u64, part));
    let may = || EMPTY.get() & !TOUCHED.get() & !LEFT.get() & !own;
    let asked = may();
    if asked == 0 {
        return;
    }
    let empty = zeros_in(start, len, part as usize, asked);
    // (Two at the least: the heap of zeros takes as much as one.)
    if empty.count_ones() < 2 {
        return;
    }
    let Some(host) = crate::host::host() else { return };
    let mut fed = fed();
    let Some(fed) = fed.as_mut() else { return };
    if fed.zeros.is_none() {
        fed.zeros = heap(host, fed.row.piece);
    }
    let Some(zeros) = fed.zeros.clone() else { return };
    LEFT.add(empty);
    // A write said since has its mark by now, or finds the part left out and waits for the lock.
    let written = TOUCHED.get() & empty;
    LEFT.take(written);
    let parts = empty & !written;
    for n in each(parts) {
        lay(fed, n, &zeros);
    }
    let mb = |parts: u32| u64::from(parts) * part >> 20;
    tracing::info!(
        parts = parts.count_ones(),
        of = fed.heaps.len(),
        mb = mb(parts.count_ones().saturating_sub(1)),
        written_since_the_fill_mb = mb(TOUCHED.get().count_ones()),
        "fed graphics heap: parts that hold zeros and were never written share one heap of zeros, their own are given back \
         (LARP_FED_HEAP_ZEROS)"
    );
}

#[cfg(test)]
mod tests {
    use windows::core::Interface;

    use super::*;

    const MB: u64 = 1 << 20;

    #[test]
    fn a_range_marks_the_parts_it_meets() {
        assert_eq!(parts_of(0, 1, 4 * MB), 1);
        assert_eq!(parts_of(4 * MB - 1, 2, 4 * MB), 0b11);
        assert_eq!(parts_of(4 * MB, 8 * MB, 4 * MB), 0b110);
        assert_eq!(parts_of(4 * MB, 0, 4 * MB), 0b10);
        assert_eq!(parts_of(0, 174 * MB, 4 * MB), (1 << 44) - 1);
        assert_eq!(parts_of(127 * 4 * MB, 40 * MB, 4 * MB), 1 << 127);
        assert_eq!(parts_of(128 * 4 * MB, 1, 4 * MB), 0);
        assert_eq!(each(0b1010 | 1 << 127).collect::<Vec<_>>(), [1, 3, 127]);
        assert_eq!(each(0).count(), 0);
    }

    #[test]
    fn a_part_is_found_in_every_buffer_over_the_row() {
        // The heap's own buffer, 174 MB in parts of 64 tiles: the last part is short.
        assert_eq!(within(0, 64, 0, 2784), Some((0, 64, 0)));
        assert_eq!(within(43, 64, 0, 2784), Some((2752, 32, 0)));
        assert_eq!(within(44, 64, 0, 2784), None);
        // One that begins two lines later shows the first part from its third tile on.
        assert_eq!(within(0, 64, 2, 2782), Some((0, 62, 2)));
        assert_eq!(within(1, 64, 2, 2782), Some((62, 64, 0)));
        assert_eq!(within(43, 64, 2, 2782), Some((2750, 32, 0)));
    }

    #[test]
    fn only_zeros_count_as_nothing() {
        let mut memory = vec![0u8; 5 << 16];
        let at = memory.as_ptr() as usize;
        assert!(zeros(at, memory.len()) && zeros(at, 100));
        assert_eq!(zeros_in(at, memory.len(), 2 << 16, 0b1111), 0b1111);
        *memory.last_mut().unwrap() = 1;
        assert!(!zeros(at, memory.len()) && zeros(at, memory.len() - 1));
        // Part 3 lies past the end.
        assert_eq!(zeros_in(at, memory.len(), 2 << 16, 0b1111), 0b1011);
    }

    #[test]
    fn marks_come_and_go_by_part() {
        let marks = Marks::new();
        marks.add(1 | 1 << 100);
        marks.add(1 << 63);
        marks.take(1);
        assert_eq!(marks.get(), 1 << 100 | 1 << 63);
        marks.set(5);
        assert_eq!(marks.get(), 5);
    }

    /// Every byte of the heap reads the same before a part is left out, while it is, and after it is written, through the
    /// heap's own buffer and through one that begins a line later.
    #[test]
    #[ignore = "requires a D3D12 device"]
    fn what_the_card_reads_stays_the_same() {
        use windows::Win32::Graphics::Direct3D12::*;
        const LEN: usize = 18 << 20;
        const PIECE: usize = 4 << 20;
        let host = crate::host::host().unwrap();
        let mut title: Vec<u8> = vec![0; LEN];
        title[..2 * PIECE].iter_mut().enumerate().for_each(|(i, byte)| *byte = (i * 7 + i / 251) as u8);
        let start = title.as_ptr() as usize;
        // SAFETY: objects of this test's, which waits for the card after each list.
        let run = |record: &dyn Fn(&ID3D12GraphicsCommandList)| unsafe {
            send(host);
            let queue = host.graphics_queue();
            let fence: ID3D12Fence = host.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
            let allocator: ID3D12CommandAllocator = host.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
            let list: ID3D12GraphicsCommandList =
                host.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None).unwrap();
            record(&list);
            list.Close().unwrap();
            queue.ExecuteCommandLists(&[Some(list.cast().unwrap())]);
            queue.Signal(&fence, 1).unwrap();
            while fence.GetCompletedValue() < 1 {
                host.device.GetDeviceRemovedReason().unwrap();
                std::thread::yield_now();
            }
        };
        let write = |to: &ID3D12Resource, at: usize, bytes: &[u8]| {
            let (from, data) = host.upload_buffer(crate::hostmem::Pool::Upload, bytes.len() as u64).unwrap();
            // SAFETY: the mapped buffer is that large; the list runs before it goes.
            unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), data, bytes.len()) };
            run(&|list| unsafe { list.CopyBufferRegion(to, at as u64, &from, 0, bytes.len() as u64) });
        };
        let reads = |from: &ID3D12Resource, title: &[u8]| {
            let to = host.read_back_buffer(crate::hostmem::Pool::ReadBack, title.len() as u64).unwrap();
            run(&|list| unsafe { list.CopyBufferRegion(&to, 0, from, 0, title.len() as u64) });
            let mut data = std::ptr::null_mut();
            // SAFETY: a read-back buffer the card is through with, that large.
            let read = unsafe {
                to.Map(0, None, Some(&mut data)).unwrap();
                std::slice::from_raw_parts(data.cast::<u8>(), title.len())
            };
            read == title
        };
        let held = || crate::hostmem::held(crate::hostmem::Pool::FedHeap, crate::hostmem::Place::Card) >> 20;

        let own = fed_row(host, LEN as u64).unwrap();
        filled(start, LEN);
        assert_eq!(EMPTY.get(), 0b11100);
        assert!(!go_up([(0, LEN as u64)].into_iter(), true));
        assert_eq!(TOUCHED.get(), 0);
        write(&own, 0, &title);
        let later = over(host, 1, (LEN - PAGE) as u64).unwrap();
        assert!(reads(&own, &title) && reads(&later, &title[PAGE..]));
        assert_eq!(held(), 18);

        // The last part, half as long, is written with zeros; the first is the card's own.
        assert!(!touched(4 * PIECE as u64 + 100, 16));
        leave_out(start, LEN, &[(start, start + 100)]);
        assert_eq!(LEFT.get(), 0b01100);
        assert!(reads(&own, &title) && reads(&later, &title[PAGE..]));
        assert_eq!(held(), 14);
        // Not a second time.
        leave_out(start, LEN, &[]);
        assert_eq!((LEFT.get(), held()), (0b01100, 14));

        let at = 3 * PIECE + 12_000;
        title[at..at + 64].fill(9);
        assert!(go_up([(at as u64, 64)].into_iter(), false) && !go_up([(at as u64, 64)].into_iter(), false));
        write(&own, at, &title[at..at + 64]);
        assert_eq!((LEFT.get(), held()), (0b00100, 18));
        assert!(reads(&own, &title) && reads(&later, &title[PAGE..]));
        let after = over(host, 2, (LEN - 2 * PAGE) as u64).unwrap();
        assert!(reads(&after, &title[2 * PAGE..]));
    }
}
