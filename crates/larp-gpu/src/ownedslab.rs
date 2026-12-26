//! Host copies of memory the GPU owns outside the title's alias pool
//! (`crate::shadow`'s owned copies), placed in heaps shared by many.
//!
//! Each such copy was a committed buffer of its own. Making one is a call
//! into the kernel, 1 to 3 ms on an RTX 5060, on the title's render thread
//! that binds the view asking for it. A frame reset made about 210 of them
//! in one frame (190 to 370 ms of the reset's stall), and the world's entry
//! 2,320 (640 ms). Placing a buffer in a heap made already takes
//! microseconds.
//!
//! A copy is placed at the next free offset of the heap made last, and a
//! range is never placed twice: a heap is zeroed when it is made, so a copy
//! starts with zeroed bytes, as a committed buffer did. When a copy does not
//! fit, a new heap is made and the last one is let go here: each placed copy
//! holds its heap (`crate::poolheap::hold`), so a heap goes with the last
//! copy in it, after the card is done with that copy. A copy larger than
//! [`LARGEST`] is committed as before, and so is one whose heap or placement
//! the host refuses.
//!
//! **What heaps keep.** A copy that lives on keeps its whole heap, with the
//! ranges of copies gone before it. So the bytes of the copies alive
//! (`Counts::live`) and of the heaps they keep (`Counts::kept`) are
//! counted, and a heap is made only while the heaps kept, with it, stay
//! within twice the copies alive and [`SLACK`] ([`may_grow`]). Past that a
//! copy is committed on its own until copies are let go. So the heaps
//! kept never pass twice the most bytes of copies alive at once, the slack
//! and the heap being filled; a committed buffer each kept the bytes alive.
//!
//! **TENSOR: placed on 4 KiB.** D3D12 places a buffer on 64 KiB, and most
//! copies are small: some 6,100 of 16 to 21 KB made ready by one bind took
//! 448 MB of a 4 GB card for about 130 MB of bytes. A host with tight
//! alignment takes them on [`TIGHT`] ([`grain`], [`room`]).
//!
//! **TENSOR: ranges used again** (`LARP_COPY_SLAB_REUSE`, after VODKA 0.7.7,
//! where the copies' peak fell from 1,194 to 746 MB). Copies come and go as
//! the player moves, and a heap that was filled once stays while one copy in
//! it does. In nine minutes of play the copies grew from 310 to 438 MB, a
//! heap at a time, each made by a thread that records a list, on a card
//! already past its budget. So copies in the card's memory lie in heaps of
//! [`ROUND_HEAP`] whose ranges go round ([`Rounds`]):
//! - A copy takes the shortest *free* range that holds it.
//! - Its buffer holds the range (private data, [`Tag`]). When the host has
//!   destroyed the buffer and every submission under way then has finished,
//!   the range is *used*.
//! - A submission writes zeros into used ranges on the copy queue
//!   ([`to_zero`], `crate::host` `slabs_zero`), a little at a time, and once
//!   it has finished they are free.
//!
//! So a free range holds zeros, as a new heap does, and a range has no owner
//! while its zeros are written: they are ordered against no upload and no
//! shader. (VODKA gives a range out first and sends its zeros ahead of the
//! new owner's uploads.) One range after another in the same bytes needs no
//! aliasing barrier, being in different submissions (`crate::heaps` `Tiles`).
//! An empty heap is let go, but for one.
//!
//! **TENSOR: in the PC's memory too** (`LARP_SHARED_SLAB_REUSE`). A few copies
//! that stay keep every heap, so some minutes after the world's entry no more
//! heaps might be made ([`may_grow`]), and from then on each new copy was
//! committed. In 38 minutes on foot in Downtown 74 of 240 long frames had 40
//! to 417 of them, 0.43 ms each on average, on threads that record lists, and
//! the submission waited for those lists: 52 ms in the middle, and 110 where
//! the player had just been set down somewhere. So the ranges of these copies
//! go round as well. The CPU reaches them: a used range gets its zeros where
//! it is dropped ([`zero_here`]), on the thread that lets the host's objects
//! go, and is free at once.

use std::collections::{BTreeMap, BTreeSet};
use std::ffi::c_void;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::AcqRel, Ordering::Relaxed};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, PoisonError};

use windows::Win32::Graphics::Direct3D12::{
    D3D12_FEATURE, D3D12_HEAP_DESC, D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS, D3D12_HEAP_PROPERTIES,
    D3D12_HEAP_TYPE_DEFAULT, ID3D12Heap, ID3D12Resource,
};
use windows::core::{GUID, HRESULT, IUnknown, Interface};

/// The bytes of a heap.
const HEAP: u64 = 16 << 20;
/// The largest copy placed: one heap holds 16 of them at least.
const LARGEST: u64 = 1 << 20;
/// A buffer's placement alignment.
const ALIGN: u64 = 1 << 16;
/// The step copies in the card's memory are placed on where the host has tight alignment.
const TIGHT: u64 = 4 << 10;
/// What such a copy has past the title's last byte: views of it reach as far
/// (`crate::descriptor::host` `VIEW_SLACK`).
const PAST: u64 = 4 << 10;
/// What the heaps kept may hold past twice the copies alive.
const SLACK: u64 = 64 << 20;

/// The bytes of copies placed and alive, and of the heaps that hold them
/// (with the one placed in now).
#[derive(Default)]
struct Counts {
    live: AtomicU64,
    kept: AtomicU64,
}

static COUNTS: Counts = Counts {
    live: AtomicU64::new(0),
    kept: AtomicU64::new(0),
};

/// A heap's share of `Counts::kept`, given back when the last copy in it
/// and the heap's turn as the one placed in are over.
struct Book {
    counts: &'static Counts,
    /// The heap's bytes.
    heap: u64,
}

impl Book {
    fn new(counts: &'static Counts, heap: u64) -> Self {
        counts.kept.fetch_add(heap, Relaxed);
        Book { counts, heap }
    }
}

impl Drop for Book {
    fn drop(&mut self) {
        self.counts.kept.fetch_sub(self.heap, Relaxed);
    }
}

/// A copy's place: kept with the copy, it counts the copy's bytes as alive
/// and its heap as kept until the copy is let go.
pub(crate) struct Placed {
    /// TENSOR: none for a copy in a range that is used again: its buffer
    /// holds that ([`Range`]).
    book: Option<Arc<Book>>,
    bytes: u64,
}

impl Drop for Placed {
    fn drop(&mut self) {
        if let Some(book) = &self.book {
            book.counts.live.fetch_sub(self.bytes, Relaxed);
        }
    }
}

/// Whether the host places buffers on less than 64 KiB (`D3D12_FEATURE_D3D12_TIGHT_ALIGNMENT`, whose
/// data is the tier alone) and `LARP_TIGHT_COPIES` is not off.
fn tight() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    if let Some(on) = ON.get() {
        return *on;
    }
    // (With no host yet there is no copy either: the answer is not kept.)
    let Some(host) = crate::host::host() else { return false };
    *ON.get_or_init(|| {
        static ASKED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
        if !crate::perf_flags::env_bool(&ASKED, "LARP_TIGHT_COPIES", "small buffer copies on the card placed on 4 KiB") {
            return false;
        }
        let mut tier = 0i32;
        // SAFETY: a plain query into a dword of ours.
        let asked = unsafe {
            host.device.CheckFeatureSupport(D3D12_FEATURE(54), (&raw mut tier).cast(), size_of_val(&tier) as u32)
        };
        let on = asked.is_ok() && tier >= 1;
        tracing::info!(on, tier, "host copies: tight alignment of buffers");
        on
    })
}

/// The step copies in the card's memory are placed on.
pub(crate) fn grain() -> u64 {
    if tight() { TIGHT } else { ALIGN }
}

/// The bytes a copy in the card's memory of `len` bytes of the title's takes: on 64 KiB, or on
/// [`TIGHT`] with [`PAST`] bytes more where that is less.
pub(crate) fn room(len: u64) -> u64 {
    room_on(len, grain())
}

fn room_on(len: u64, grain: u64) -> u64 {
    let whole = len.next_multiple_of(ALIGN);
    if grain < ALIGN { (len + PAST).next_multiple_of(grain).min(whole) } else { whole }
}

/// Where in a heap whose next free offset is `next` a buffer of `size`
/// bytes goes (the offset, and the next free one after it), on `align`;
/// `None` if it does not fit.
fn fit(next: u64, size: u64, align: u64) -> Option<(u64, u64)> {
    let at = next.checked_next_multiple_of(align)?;
    let end = at.checked_add(size.checked_next_multiple_of(align)?)?;
    ends_in(at, size, HEAP).then_some((at, end))
}

/// TENSOR: whether the host places a buffer of `size` bytes at `at` in a heap of `heap`. One of more than 64 KiB it takes
/// for whole steps of 64 KiB, on 4 KiB too: at the heap's end it refused 335,872 bytes with 385,024 left, and all of 40
/// such in a dozen runs (`E_INVALIDARG`).
fn ends_in(at: u64, size: u64, heap: u64) -> bool {
    let size = if size > ALIGN { size.next_multiple_of(ALIGN) } else { size };
    at.checked_add(size).is_some_and(|end| end <= heap)
}

/// Whether one more heap of `heap` bytes may be made for a copy of `size`
/// bytes, with `live` bytes of copies alive and `kept` bytes of heaps kept.
fn may_grow(live: u64, kept: u64, size: u64, heap: u64) -> bool {
    kept.saturating_add(heap)
        <= live
            .saturating_add(size)
            .saturating_mul(2)
            .saturating_add(SLACK)
}

/// The heap placed in now, and its next free offset.
struct Now<H> {
    heap: H,
    next: u64,
    book: Arc<Book>,
}

/// The heaps copies are placed in, of `H` (a host heap; a stand-in in the
/// tests).
struct Slabs<H> {
    counts: &'static Counts,
    now: Option<Now<H>>,
}

impl<H: Clone> Slabs<H> {
    /// A heap and an offset in it on `align`, never placed before, for a buffer of
    /// `size` bytes, made by `make` if the last does not hold it; `None`
    /// for a copy to commit on its own.
    fn place(&mut self, size: u64, align: u64, make: impl FnOnce() -> Option<H>) -> Option<(H, u64, Placed)> {
        if size == 0 || size > LARGEST {
            return None;
        }
        let bytes = size.next_multiple_of(align);
        let counts = self.counts;
        if let Some(n) = self.now.as_mut()
            && let Some((at, end)) = fit(n.next, bytes, align)
        {
            n.next = end;
            counts.live.fetch_add(bytes, Relaxed);
            let placed = Placed {
                book: Some(n.book.clone()),
                bytes,
            };
            return Some((n.heap.clone(), at, placed));
        }
        // The last heap is let go here: the copies in it hold it.
        self.now = None;
        if !may_grow(counts.live.load(Relaxed), counts.kept.load(Relaxed), bytes, HEAP) {
            return None;
        }
        let heap = make()?;
        let book = Arc::new(Book::new(counts, HEAP));
        let (at, end) = fit(0, bytes, align)?;
        counts.live.fetch_add(bytes, Relaxed);
        let placed = Placed {
            book: Some(book.clone()),
            bytes,
        };
        self.now = Some(Now {
            heap: heap.clone(),
            next: end,
            book,
        });
        Some((heap, at, placed))
    }
}

/// TENSOR: whether copies in the card's memory lie in ranges that are used again.
static REUSE: crate::live::Live = crate::live::Live::new("LARP_COPY_SLAB_REUSE", true);

/// TENSOR: the bytes of a heap whose ranges are used again: small, so that one empties sooner and
/// little of the last one lies free.
const ROUND_HEAP: u64 = 4 << 20;
/// TENSOR: the most zeros a submission writes, and how long fewer than that wait for more (each time is
/// a list of the copy queue's).
const ZEROS_MOST: u64 = 1 << 20;
const ZEROS_WAIT_MS: u64 = 100;

fn lock<T>(of: &Mutex<T>) -> MutexGuard<'_, T> {
    of.lock().unwrap_or_else(PoisonError::into_inner)
}

/// TENSOR: a heap whose ranges are used again.
struct Round<H> {
    id: u64,
    heap: H,
    /// Its free ranges, offset to length, none touching another.
    free: BTreeMap<u64, u64>,
    /// Their bytes.
    free_bytes: u64,
    _book: Book,
}

impl<H> Round<H> {
    fn empty(&self) -> bool {
        self.free_bytes == ROUND_HEAP
    }
}

/// TENSOR: those heaps, and all their free ranges in order of length: length, heap, offset.
struct Heaps<H> {
    heaps: Vec<Round<H>>,
    free: BTreeSet<(u64, u64, u64)>,
    next: u64,
}

impl<H: Clone> Heaps<H> {
    fn add(&mut self, heap: H, book: Book) {
        let id = self.next;
        self.next += 1;
        self.free.insert((ROUND_HEAP, id, 0));
        self.heaps.push(Round { id, heap, free: BTreeMap::from([(0, ROUND_HEAP)]), free_bytes: ROUND_HEAP, _book: book });
    }

    /// `bytes` of the shortest free range that holds them, of the oldest heap that has one so short:
    /// the heap, its number, the offset.
    fn take(&mut self, bytes: u64) -> Option<(H, u64, u64)> {
        let &(len, id, at) = self.free.range((bytes, 0, 0)..).find(|&&(_, _, at)| ends_in(at, bytes, ROUND_HEAP))?;
        let round = self.heaps.iter_mut().find(|h| h.id == id)?;
        self.free.remove(&(len, id, at));
        round.free.remove(&at);
        if len > bytes {
            self.free.insert((len - bytes, id, at + bytes));
            round.free.insert(at + bytes, len - bytes);
        }
        round.free_bytes -= bytes;
        Some((round.heap.clone(), id, at))
    }

    /// `[at, at + bytes)` of heap `id` is free. The heap itself if that leaves it empty and `spare` others are
    /// too: for the caller to let go outside the lock.
    fn give(&mut self, id: u64, mut at: u64, bytes: u64, spare: usize) -> Option<Round<H>> {
        let n = self.heaps.iter().position(|h| h.id == id)?;
        let round = &mut self.heaps[n];
        round.free_bytes += bytes;
        let mut len = bytes;
        if let Some((&before, &l)) = round.free.range(..at).next_back()
            && before + l == at
        {
            round.free.remove(&before);
            self.free.remove(&(l, id, before));
            at = before;
            len += l;
        }
        if let Some(l) = round.free.remove(&(at + len)) {
            self.free.remove(&(l, id, at + len));
            len += l;
        }
        round.free.insert(at, len);
        self.free.insert((len, id, at));
        if !round.empty() || self.heaps.iter().filter(|h| h.id != id && h.empty()).count() < spare {
            return None;
        }
        self.free.remove(&(len, id, at));
        Some(self.heaps.swap_remove(n))
    }
}

/// TENSOR: the heaps whose ranges are used again (module comment), of `H`.
struct Rounds<H: Clone + 'static> {
    counts: &'static Counts,
    /// How many empty heaps stay.
    spare: usize,
    /// Writes zeros into a used range that no submission may use any more, where the CPU reaches the
    /// heaps; none where a submission has to.
    zero: Option<fn(&H, u64, u64)>,
    heaps: Mutex<Heaps<H>>,
    /// Held while a heap is made, outside the lock of `heaps`: who finds no
    /// room meanwhile waits for that one.
    making: Mutex<()>,
    /// The used ranges, and their bytes.
    used: Mutex<Vec<Range<H>>>,
    used_bytes: AtomicU64,
}

/// TENSOR: a range of one of those heaps: a copy's, or on its way back.
struct Range<H: Clone + 'static> {
    of: &'static Rounds<H>,
    heap: H,
    id: u64,
    at: u64,
    bytes: u64,
    /// It holds zeros. Dropped, it is free then, and else used (or gets them there: `Rounds::zero`).
    zeros: bool,
}

impl<H: Clone + 'static> Drop for Range<H> {
    fn drop(&mut self) {
        let of = self.of;
        if !self.zeros && let Some(zero) = of.zero {
            zero(&self.heap, self.at, self.bytes);
            self.zeros = true;
        }
        if self.zeros {
            let empty = lock(&of.heaps).give(self.id, self.at, self.bytes, of.spare);
            of.counts.live.fetch_sub(self.bytes, Relaxed);
            drop(empty);
            return;
        }
        // (No call of D3D12's here: the host may be destroying the buffer.)
        let used = Range { of, heap: self.heap.clone(), id: self.id, at: self.at, bytes: self.bytes, zeros: false };
        of.used_bytes.fetch_add(self.bytes, Relaxed);
        lock(&of.used).push(used);
    }
}

impl<H: Clone + 'static> Rounds<H> {
    const fn new(counts: &'static Counts, spare: usize, zero: Option<fn(&H, u64, u64)>) -> Self {
        Rounds {
            counts,
            spare,
            zero,
            heaps: Mutex::new(Heaps { heaps: Vec::new(), free: BTreeSet::new(), next: 0 }),
            making: Mutex::new(()),
            used: Mutex::new(Vec::new()),
            used_bytes: AtomicU64::new(0),
        }
    }

    fn cut(&'static self, heaps: &mut Heaps<H>, bytes: u64) -> Option<Range<H>> {
        let (heap, id, at) = heaps.take(bytes)?;
        self.counts.live.fetch_add(bytes, Relaxed);
        Some(Range { of: self, heap, id, at, bytes, zeros: true })
    }

    /// A free range on `align` for a buffer of `size` bytes, of a heap made by `make` if none has one;
    /// None for a copy to commit on its own.
    fn place(&'static self, size: u64, align: u64, make: impl FnOnce() -> Option<H>) -> Option<Range<H>> {
        if size == 0 || size > LARGEST {
            return None;
        }
        let bytes = size.next_multiple_of(align);
        if let Some(range) = self.cut(&mut lock(&self.heaps), bytes) {
            return Some(range);
        }
        let _making = lock(&self.making);
        if let Some(range) = self.cut(&mut lock(&self.heaps), bytes) {
            return Some(range);
        }
        if !may_grow(self.counts.live.load(Relaxed), self.counts.kept.load(Relaxed), bytes, ROUND_HEAP) {
            return None;
        }
        let heap = make()?;
        let book = Book::new(self.counts, ROUND_HEAP);
        let mut heaps = lock(&self.heaps);
        heaps.add(heap, book);
        self.cut(&mut heaps, bytes)
    }

    /// Used ranges to write zeros into, the oldest: `most` bytes of them at most, but one if there is any.
    fn to_zero(&self, most: u64) -> Vec<Range<H>> {
        let mut used = lock(&self.used);
        let mut bytes = 0;
        let within = |range: &&Range<H>| {
            bytes += range.bytes;
            bytes <= most
        };
        let n = used.iter().take_while(within).count().max(1).min(used.len());
        let ranges: Vec<Range<H>> = used.drain(..n).collect();
        self.used_bytes.fetch_sub(ranges.iter().map(|r| r.bytes).sum(), Relaxed);
        ranges
    }
}

/// TENSOR: the range a buffer lies in, as private data of the buffer: a minimal COM object, as
/// `crate::heaps`' `Piece`. The host lets it go as it destroys the buffer.
#[repr(C)]
struct Tag<H: Clone + 'static> {
    methods: &'static Methods,
    refs: AtomicU32,
    range: Range<H>,
}

#[repr(C)]
struct Methods {
    query: unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT,
    add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
    release: unsafe extern "system" fn(*mut c_void) -> u32,
}

/// The key of a [`Tag`] in a buffer's private data.
const KEY: GUID = GUID::from_u128(0x41d7_90be_5c3a_4b18_a6e2_0f7d_93b4_c85a);

impl<H: Clone + 'static> Tag<H> {
    const METHODS: Methods = Methods { query: Self::query, add_ref: Self::add_ref, release: Self::release };

    fn of(range: Range<H>) -> IUnknown {
        let tag = Box::into_raw(Box::new(Tag { methods: &Self::METHODS, refs: AtomicU32::new(1), range }));
        // SAFETY: a COM object of ours, its first field its method table; the
        // `IUnknown` made here owns the reference it was made with.
        unsafe { IUnknown::from_raw(tag.cast()) }
    }

    unsafe extern "system" fn query(this: *mut c_void, iid: *const GUID, out: *mut *mut c_void) -> HRESULT {
        if out.is_null() {
            return windows::Win32::Foundation::E_POINTER;
        }
        // SAFETY: the caller's pointers; `this` is a live `Tag`.
        unsafe {
            if !iid.is_null() && *iid == IUnknown::IID {
                Self::add_ref(this);
                *out = this;
                return windows::Win32::Foundation::S_OK;
            }
            *out = std::ptr::null_mut();
        }
        windows::Win32::Foundation::E_NOINTERFACE
    }

    unsafe extern "system" fn add_ref(this: *mut c_void) -> u32 {
        // SAFETY: a live `Tag`.
        unsafe { &*this.cast::<Self>() }.refs.fetch_add(1, Relaxed) + 1
    }

    unsafe extern "system" fn release(this: *mut c_void) -> u32 {
        // SAFETY: a live `Tag`.
        let left = unsafe { &*this.cast::<Self>() }.refs.fetch_sub(1, AcqRel) - 1;
        if left == 0 {
            // SAFETY: the last reference: made by `Box::into_raw` in `of`.
            let tag = unsafe { Box::from_raw(this.cast::<Self>()) };
            // Used once no submission under way now may still use the buffer.
            crate::host::retire(tag.range);
        }
        left
    }
}

/// TENSOR: a heap of [`ROUNDS`] and a buffer over the whole of it, by which zeros are written: the bytes
/// are the same for every buffer that lies there, in any state (D3D12's "Memory Aliasing and Data
/// Inheritance"). (Let go in this order.)
struct Memory {
    whole: ID3D12Resource,
    heap: ID3D12Heap,
    /// Where the CPU maps `whole`, in the PC's memory; else 0.
    data: usize,
}

static ROUNDS: Rounds<Arc<Memory>> = Rounds::new(&COUNTS, 1, None);

/// TENSOR: whether copies in the PC's memory lie in ranges that are used again.
static SHARED_REUSE: crate::live::Live = crate::live::Live::new("LARP_SHARED_SLAB_REUSE", true);
/// TENSOR: the empty heaps of theirs that stay, for the hundreds of copies the next street asks for in one frame.
const SHARED_SPARE: usize = 4;
static SHARED_ROUNDS: Rounds<Arc<Memory>> = Rounds::new(&SHARED_COUNTS, SHARED_SPARE, Some(zero_here));

/// TENSOR: zeros into `bytes` at `at` of a heap in the PC's memory.
fn zero_here(memory: &Arc<Memory>, at: u64, bytes: u64) {
    // SAFETY: a range of the heap, which is mapped whole while `memory` lives; the buffer that lay there is gone, and
    // so is every submission that may have used it.
    unsafe { std::ptr::write_bytes((memory.data as *mut u8).add(at as usize), 0, bytes as usize) };
}

/// TENSOR: zeros to copy from, as many as the longest range has.
fn zeros() -> Option<&'static ID3D12Resource> {
    static ZEROS: OnceLock<Option<ID3D12Resource>> = OnceLock::new();
    ZEROS.get_or_init(|| crate::host::host()?.uav_buffer(crate::hostmem::Pool::Copies, LARGEST)).as_ref()
}

/// TENSOR: a buffer of zeros to copy from, and how many bytes it has.
pub(crate) fn zeros_to_copy() -> Option<(&'static ID3D12Resource, u64)> {
    zeros().map(|zeros| (zeros, LARGEST))
}

fn memory(shared: bool) -> Option<Arc<Memory>> {
    // (Here, not at a submission. Without them no range could be used again.)
    if !shared {
        zeros()?;
    }
    let heap = make(shared, ROUND_HEAP)?;
    let whole = crate::host::host()?.uav_buffer_on(&heap, 0, ROUND_HEAP, false)?;
    let mut data = std::ptr::null_mut();
    if shared {
        // SAFETY: a live buffer in memory the CPU maps, mapped until it goes.
        unsafe { whole.Map(0, None, Some(&mut data)) }.ok()?;
        if data.is_null() {
            return None;
        }
    }
    Some(Arc::new(Memory { whole, heap, data: data as usize }))
}

/// TENSOR: `range` is `buffer`'s until the host destroys that. False if the host does not take it so.
fn give_to(buffer: &ID3D12Resource, mut range: Range<Arc<Memory>>) -> bool {
    range.zeros = false;
    let tag = Tag::of(range);
    // SAFETY: a plain call on a live buffer; the host takes a reference of
    // its own, and releases it when it destroys the buffer.
    if let Err(error) = unsafe { buffer.SetPrivateDataInterface(&KEY, &tag) } {
        // Nothing tells when the card is done with the buffer: the range is
        // given up, and its heap with it.
        std::mem::forget(tag);
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::warn!(%error, "host copies: a buffer does not take its range: made on its own (said once)"));
        return false;
    }
    true
}

/// TENSOR: a used range that a submission writes zeros into ([`to_zero`]).
pub(crate) struct ToZero(Range<Arc<Memory>>);

impl ToZero {
    /// A buffer, and the offset and the length of the range in it.
    pub(crate) fn place(&self) -> (&ID3D12Resource, u64, u64) {
        (&self.0.heap.whole, self.0.at, self.0.bytes)
    }

    /// The zeros are sent: to be dropped once the submission that writes them has finished.
    pub(crate) fn sent(mut self) -> Self {
        self.0.zeros = true;
        self
    }
}

/// TENSOR: for `crate::host` `slabs_zero`, at a submission: the used ranges to write zeros into with it,
/// if there are enough or they waited, and a buffer of zeros as long as any of them.
pub(crate) fn to_zero() -> Option<(&'static ID3D12Resource, Vec<ToZero>)> {
    static LAST: AtomicU64 = AtomicU64::new(0);
    let used = ROUNDS.used_bytes.load(Relaxed);
    if used == 0 {
        return None;
    }
    let now = crate::host::now_ms();
    if used < ZEROS_MOST && now.saturating_sub(LAST.load(Relaxed)) < ZEROS_WAIT_MS {
        return None;
    }
    LAST.store(now, Relaxed);
    let from = zeros()?;
    Some((from, ROUNDS.to_zero(ZEROS_MOST).into_iter().map(ToZero).collect()))
}

// The two heap types have different budgets and mapping requirements.
// Do not let system memory occupancy prevent a VRAM allocation or vice
// versa. These never reuse a range, so a partial copy still starts zeroed.
static SHARED_COUNTS: Counts = Counts {
    live: AtomicU64::new(0),
    kept: AtomicU64::new(0),
};
static SLABS: Mutex<Slabs<ID3D12Heap>> = Mutex::new(Slabs { counts: &COUNTS, now: None });
static SHARED: Mutex<Slabs<ID3D12Heap>> = Mutex::new(Slabs { counts: &SHARED_COUNTS, now: None });

/// A buffer of `size` bytes for a copy in the card's memory, all zeros, that `buffer` places at an
/// offset on [`grain`] of a heap shared with others; None to commit on its own.
fn on_card(size: u64, buffer: impl FnOnce(&ID3D12Heap, u64) -> Option<ID3D12Resource>) -> Option<(ID3D12Resource, Placed)> {
    let align = grain();
    if REUSE.on() {
        let range = ROUNDS.place(size, align, || memory(false))?;
        let buffer = buffer(&range.heap.heap, range.at)?;
        return give_to(&buffer, range).then_some((buffer, Placed { book: None, bytes: 0 }));
    }
    let (heap, at, placed) = lock(&SLABS).place(size, align, || make(false, HEAP))?;
    let buffer = buffer(&heap, at)?;
    crate::poolheap::hold(&buffer, &heap).then_some((buffer, placed))
}

/// A buffer for a copy of memory the GPU owns (`crate::shadow` `owned_copy`), or None to commit on its own.
pub(crate) fn owned_buffer(size: u64) -> Option<(ID3D12Resource, Placed)> {
    on_card(size, |heap, at| crate::host::host()?.owned_title_buffer(size, Some((heap, at, grain() < ALIGN))))
}

/// Adapted from larpcity/larp#5400. Retain the heap on the resource
/// itself before publishing it, including when it is a staging buffer
/// whose lifetime can extend past the shadow's.
pub(crate) fn shadow_buffer(size: u64, shared: bool) -> Option<(ID3D12Resource, Placed)> {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    if size == 0 || size > LARGEST || !crate::perf_flags::env_bool(&ON, "LARP_SHADOW_SLABS", "pool small shadow buffers") {
        return None;
    }
    let (buffer, placed) = if shared && SHARED_REUSE.on() {
        let range = SHARED_ROUNDS.place(size, ALIGN, || memory(true))?;
        let buffer = crate::host::host()?.uav_buffer_on(&range.heap.heap, range.at, size, false)?;
        give_to(&buffer, range).then_some((buffer, Placed { book: None, bytes: 0 }))?
    } else if shared {
        let (heap, offset, placed) = lock(&SHARED).place(size, ALIGN, || make(true, HEAP))?;
        let buffer = crate::host::host()?.uav_buffer_on(&heap, offset, size, false)?;
        crate::poolheap::hold(&buffer, &heap).then_some((buffer, placed))?
    } else {
        on_card(size, |heap, at| crate::host::host()?.uav_buffer_on(heap, at, size, grain() < ALIGN))?
    };
    crate::host::note_buffer(if shared { "shared" } else { "unordered access" }, &buffer, size);
    Some((buffer, placed))
}

fn properties(shared: bool) -> D3D12_HEAP_PROPERTIES {
    use windows::Win32::Graphics::Direct3D12::{
        D3D12_CPU_PAGE_PROPERTY_WRITE_BACK, D3D12_HEAP_TYPE_CUSTOM, D3D12_MEMORY_POOL_L0,
    };
    if shared {
        D3D12_HEAP_PROPERTIES {
            Type: D3D12_HEAP_TYPE_CUSTOM,
            CPUPageProperty: D3D12_CPU_PAGE_PROPERTY_WRITE_BACK,
            MemoryPoolPreference: D3D12_MEMORY_POOL_L0,
            ..Default::default()
        }
    } else {
        D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() }
    }
}

fn make(shared: bool, bytes: u64) -> Option<ID3D12Heap> {
    let host = crate::host::host()?;
    let counts = if shared { &SHARED_COUNTS } else { &COUNTS };
    let desc = D3D12_HEAP_DESC {
        SizeInBytes: bytes,
        Properties: properties(shared),
        Alignment: 0,
        Flags: D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS,
    };
    let stays = !shared && crate::hostmem::heap_stays(crate::hostmem::Pool::Copies);
    let heap = match crate::hostmem::create_heap(&host.device, &desc, stays) {
        Ok(heap) => heap,
        Err(error) => {
            static SAID: [std::sync::Once; 2] = [const { std::sync::Once::new() }; 2];
            SAID[usize::from(shared)].call_once(|| {
                tracing::warn!(?error, shared, "host copies: no heap to place them in: each is made on its own (said once)")
            });
            return None;
        }
    };
    crate::hostmem::heap(crate::hostmem::Pool::Copies, &heap);
    crate::host::name(&heap, || if shared { "shared buffer copies".to_owned() } else { "GPU buffer copies".to_owned() });
    tracing::debug!(
        shared,
        live_mb = counts.live.load(Relaxed) >> 20,
        kept_mb = (counts.kept.load(Relaxed) + bytes) >> 20,
        "host copies: a heap made for buffer copies"
    );
    Some(heap)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn counts() -> &'static Counts {
        Box::leak(Box::default())
    }

    #[test]
    fn shared_placements_match_the_committed_buffer_mapping_and_have_their_own_budget() {
        use windows::Win32::Graphics::Direct3D12::*;
        let shared = properties(true);
        assert_eq!(shared.Type, D3D12_HEAP_TYPE_CUSTOM);
        assert_eq!(shared.CPUPageProperty, D3D12_CPU_PAGE_PROPERTY_WRITE_BACK);
        assert_eq!(shared.MemoryPoolPreference, D3D12_MEMORY_POOL_L0);
        assert_eq!(properties(false).Type, D3D12_HEAP_TYPE_DEFAULT);
        assert!(!std::ptr::eq(&COUNTS, &SHARED_COUNTS));
        assert!(shadow_buffer(0, true).is_none());
        assert!(shadow_buffer(LARGEST + 1, false).is_none());
    }

    #[test]
    fn copies_are_placed_one_after_another_on_64_kib() {
        assert_eq!(fit(0, 1, ALIGN), Some((0, ALIGN)));
        assert_eq!(fit(ALIGN, 3 * ALIGN, ALIGN), Some((ALIGN, 4 * ALIGN)));
        assert_eq!(fit(ALIGN + 1, ALIGN, ALIGN), Some((2 * ALIGN, 3 * ALIGN)));
    }

    #[test]
    fn copies_on_a_tight_host_are_placed_on_4_kib_with_room_past_their_end() {
        assert_eq!(fit(TIGHT, 1, TIGHT), Some((TIGHT, 2 * TIGHT)));
        // Never more than on 64 KiB, never less than the copy, and 4 KiB past it where 64 KiB had that.
        for len in [1, 256, 4095, 4096, 4097, 20_000, 61_440, 61_441, 65_535, 65_536, 65_537, 300_000, 1 << 20] {
            let (tight, whole) = (room_on(len, TIGHT), room_on(len, ALIGN));
            assert_eq!(whole, len.next_multiple_of(ALIGN));
            assert!(tight >= len && tight <= whole && tight.is_multiple_of(TIGHT), "{len}: {tight} of {whole}");
            assert!(tight == whole || tight >= len + PAST, "{len}: {tight} of {whole}");
        }
        assert_eq!((room_on(20_000, TIGHT), room_on(65_000, TIGHT)), (24 << 10, 64 << 10));
    }

    #[test]
    fn a_large_copy_stays_off_the_last_64_kib_of_a_heap() {
        // As the host refused and took them.
        assert!(!ends_in(3_809_280, 335_872, ROUND_HEAP) && !ends_in(4_071_424, 106_496, ROUND_HEAP));
        assert!(ends_in(3_801_088, 335_872, ROUND_HEAP) && ends_in(ROUND_HEAP - TIGHT, TIGHT, ROUND_HEAP));
        assert!(ends_in(0, LARGEST, ROUND_HEAP) && ends_in(ROUND_HEAP - ALIGN, ALIGN, ROUND_HEAP));
        assert_eq!(fit(HEAP - 100 * 1024, 80 * 1024, TIGHT), None);
    }

    #[test]
    fn a_copy_that_does_not_fit_asks_for_a_new_heap() {
        assert_eq!(fit(HEAP - ALIGN, ALIGN, ALIGN), Some((HEAP - ALIGN, HEAP)));
        assert_eq!(fit(HEAP - ALIGN, ALIGN + 1, ALIGN), None);
        assert_eq!(fit(HEAP, 1, ALIGN), None);
        assert_eq!(fit(u64::MAX - 1, ALIGN, ALIGN), None);
    }

    #[test]
    fn the_largest_copy_fits_a_fresh_heap_many_times() {
        const { assert!(LARGEST <= HEAP / 16) };
        assert_eq!(fit(0, LARGEST, ALIGN), Some((0, LARGEST)));
    }

    #[test]
    fn copies_and_heaps_are_counted_until_let_go() {
        let c = counts();
        let mut slabs = Slabs::<u32> {
            counts: c,
            now: None,
        };
        let a = slabs.place(1, ALIGN, || Some(1)).unwrap();
        let b = slabs.place(ALIGN + 1, ALIGN, || unreachable!()).unwrap();
        assert_eq!((a.0, a.1, b.0, b.1), (1, 0, 1, ALIGN));
        assert_eq!(
            (c.live.load(Relaxed), c.kept.load(Relaxed)),
            (3 * ALIGN, HEAP)
        );
        assert!(slabs.place(LARGEST + 1, ALIGN, || unreachable!()).is_none());
        drop((a, b));
        assert_eq!(c.live.load(Relaxed), 0);
        // The heap placed in now is still kept.
        assert_eq!(c.kept.load(Relaxed), HEAP);
        slabs.now = None;
        assert_eq!(c.kept.load(Relaxed), 0);
    }

    /// Places 200,000 copies of 64 KiB, the `n`th let go `life(n)` copies
    /// later (never for `None`), and checks after each that the heaps kept
    /// stay within twice the most copies alive so far, the slack and the
    /// heap being filled. Returns the copies placed, those left to commit,
    /// and the bytes of copies alive and of heaps kept at the end.
    fn churn(life: impl Fn(u32) -> Option<u32>) -> (u32, u32, u64, u64) {
        let c = counts();
        let mut slabs = Slabs::<u32> {
            counts: c,
            now: None,
        };
        let mut alive: std::collections::BTreeMap<u32, Vec<Placed>> = Default::default();
        let mut forever = Vec::new();
        let (mut placed, mut committed, mut most) = (0, 0, 0);
        for n in 0..200_000u32 {
            alive.remove(&n);
            match slabs.place(ALIGN, ALIGN, || Some(n)) {
                Some((_, _, p)) => {
                    placed += 1;
                    match life(n) {
                        Some(l) => alive.entry(n + l.max(1)).or_default().push(p),
                        None => forever.push(p),
                    }
                }
                None => committed += 1,
            }
            let (live, kept) = (c.live.load(Relaxed), c.kept.load(Relaxed));
            most = most.max(live);
            assert!(
                kept <= 2 * most + SLACK + HEAP,
                "kept {kept} most alive {most} at {n}"
            );
        }
        (
            placed,
            committed,
            c.live.load(Relaxed),
            c.kept.load(Relaxed),
        )
    }

    fn rounds() -> &'static Rounds<u32> {
        Box::leak(Box::new(Rounds::new(counts(), 1, None)))
    }

    /// The copy in `range` goes: its range is used.
    fn copy_gone(mut range: Range<u32>) {
        range.zeros = false;
        drop(range);
    }

    /// The zeros of up to `most` bytes of used ranges are written.
    fn write_zeros(rounds: &'static Rounds<u32>, most: u64) {
        for mut range in rounds.to_zero(most) {
            assert!(!range.zeros);
            range.zeros = true;
        }
    }

    #[test]
    fn a_range_is_given_out_again_once_it_holds_zeros() {
        let rounds = rounds();
        let place = |size| rounds.place(size, TIGHT, || Some(7)).unwrap();
        let (a, b, c) = (place(5 * TIGHT), place(TIGHT + 1), place(TIGHT));
        assert_eq!((a.at, b.at, c.at), (0, 5 * TIGHT, 7 * TIGHT));
        copy_gone(b);
        assert_eq!(rounds.used_bytes.load(Relaxed), 2 * TIGHT);
        // Used: not to be had, and still counted.
        let d = place(2 * TIGHT);
        assert_eq!(d.at, 8 * TIGHT);
        assert_eq!(rounds.counts.live.load(Relaxed), 10 * TIGHT);
        write_zeros(rounds, u64::MAX);
        assert_eq!((rounds.used_bytes.load(Relaxed), rounds.counts.live.load(Relaxed)), (0, 8 * TIGHT));
        // The shortest range that holds the copy is the one that came back; its rest is the next one's.
        let (e, f) = (place(TIGHT), place(TIGHT));
        assert_eq!((e.at, f.at), (5 * TIGHT, 6 * TIGHT));
        // A buffer the host refused never used its range.
        drop(f);
        assert_eq!((rounds.used_bytes.load(Relaxed), place(TIGHT).at), (0, 6 * TIGHT));
        drop((a, c, d, e));
    }

    #[test]
    fn empty_heaps_are_let_go_but_for_one() {
        let rounds = rounds();
        let mut made = 0;
        let mut copies: Vec<Range<u32>> = (0..12)
            .map(|_| {
                rounds.place(LARGEST, ALIGN, || {
                    made += 1;
                    Some(made)
                })
            })
            .map(Option::unwrap)
            .collect();
        assert_eq!((made, rounds.counts.kept.load(Relaxed)), (3, 3 * ROUND_HEAP));
        copies.drain(..).for_each(copy_gone);
        assert_eq!(rounds.counts.kept.load(Relaxed), 3 * ROUND_HEAP);
        // A little at a time, but one range however long.
        write_zeros(rounds, 1);
        assert_eq!(rounds.used_bytes.load(Relaxed), 11 * LARGEST);
        write_zeros(rounds, 3 * LARGEST);
        assert_eq!(rounds.used_bytes.load(Relaxed), 8 * LARGEST);
        write_zeros(rounds, u64::MAX);
        assert_eq!((rounds.counts.live.load(Relaxed), rounds.counts.kept.load(Relaxed)), (0, ROUND_HEAP));
        assert!(rounds.to_zero(u64::MAX).is_empty());
        // The one left holds the next copy.
        assert!(rounds.place(LARGEST, ALIGN, || unreachable!()).is_some());
    }

    /// Heaps the CPU reaches, a byte for each 64 KiB: a used range is zeroed where it is dropped and is the next
    /// copy's at once, with no submission, and the empty heaps that may stay do.
    #[test]
    fn a_range_the_cpu_reaches_is_free_as_soon_as_it_is_dropped() {
        type Bytes = Arc<Mutex<Vec<u8>>>;
        const PAGES: usize = (ROUND_HEAP / ALIGN) as usize;
        fn zero(heap: &Bytes, at: u64, bytes: u64) {
            lock(heap)[(at / ALIGN) as usize..((at + bytes) / ALIGN) as usize].fill(0);
        }
        let rounds: &'static Rounds<Bytes> = Box::leak(Box::new(Rounds::new(counts(), 2, Some(zero))));
        let made = std::cell::Cell::new(0);
        let place = |size| {
            let range = rounds
                .place(size, ALIGN, || {
                    made.set(made.get() + 1);
                    Some(Arc::new(Mutex::new(vec![0; PAGES])))
                })
                .unwrap();
            let pages = (range.at / ALIGN) as usize..((range.at + range.bytes) / ALIGN) as usize;
            let mut held = lock(&range.heap);
            assert!(held[pages.clone()].iter().all(|&b| b == 0), "another copy's bytes at {pages:?}");
            held[pages].fill(1);
            drop(held);
            range
        };
        let gone = |mut range: Range<Bytes>| {
            range.zeros = false;
            drop(range);
        };
        let (a, b, c) = (place(ALIGN), place(3 * ALIGN), place(1));
        gone(b);
        assert_eq!((rounds.used_bytes.load(Relaxed), rounds.counts.live.load(Relaxed)), (0, 2 * ALIGN));
        assert!(rounds.to_zero(u64::MAX).is_empty());
        let (d, e) = (place(2 * ALIGN), place(ALIGN));
        assert_eq!((d.at, e.at, made.get()), (ALIGN, 3 * ALIGN, 1));
        [a, c, d, e].into_iter().for_each(gone);
        // As a drive does it: copies come and go by the hundred, and one in seven stays for long. None is refused (as
        // [`copies_kept_for_good_fall_back_to_their_own_buffers`] has them), and the heaps follow the copies alive.
        let mut alive = std::collections::VecDeque::new();
        let mut long = std::collections::VecDeque::new();
        for n in 0..20_000 {
            if n % 7 == 0 { long.push_back(place(ALIGN)) } else { alive.push_back(place(ALIGN)) }
            if alive.len() > 300 {
                alive.pop_front().into_iter().for_each(gone);
            }
            if long.len() > 1_000 {
                long.pop_front().into_iter().for_each(gone);
            }
        }
        let (live, kept) = (rounds.counts.live.load(Relaxed), rounds.counts.kept.load(Relaxed));
        assert_eq!(live, (alive.len() + long.len()) as u64 * ALIGN);
        assert!(kept <= live + SLACK, "kept {kept} for {live}");
        assert!(made.get() < 60, "{} heaps made", made.get());
        alive.drain(..).chain(long.drain(..)).for_each(gone);
        assert_eq!((rounds.counts.live.load(Relaxed), rounds.counts.kept.load(Relaxed)), (0, 2 * ROUND_HEAP));
    }

    /// Copies of all sizes made, let go and their ranges zeroed in any order, against the bytes of the
    /// heaps: a range given out holds zeros and is nobody else's, and nothing is lost.
    #[test]
    fn a_copy_never_finds_another_ones_bytes() {
        use std::collections::HashMap;
        const PAGES: usize = (ROUND_HEAP / TIGHT) as usize;
        let rounds = rounds();
        let mut seed = 0x9e37_79b9_7f4a_7c15u64;
        let mut next = move |n: u64| {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            seed % n
        };
        // What the card's memory holds, by page: 0, or the copy that wrote it last.
        let mut memory: HashMap<u32, Vec<u32>> = HashMap::new();
        let pages = |r: &Range<u32>| (r.at / TIGHT) as usize..((r.at + r.bytes) / TIGHT) as usize;
        let mut alive: Vec<(u32, Range<u32>)> = Vec::new();
        let mut sent: Vec<Range<u32>> = Vec::new();
        let (mut heaps, mut most) = (0, 0);
        for copy in 1..40_000u32 {
            let size = if next(8) == 0 { 1 + next(LARGEST) } else { 1 + next(40 << 10) };
            let range = rounds.place(size, TIGHT, || {
                heaps += 1;
                memory.insert(heaps, vec![0; PAGES]);
                Some(heaps)
            });
            let range = range.expect("the heaps kept stay within the bound");
            assert!(range.bytes >= size && range.at.is_multiple_of(TIGHT) && range.at + range.bytes <= ROUND_HEAP);
            let held = &mut memory.get_mut(&range.heap).unwrap()[pages(&range)];
            assert!(held.iter().all(|&by| by == 0), "copy {copy} found the bytes of {held:?}");
            held.fill(copy);
            alive.push((copy, range));
            // As many go as come, once there are some 60 MB.
            while alive.len() > 600 + next(200) as usize {
                let (copy, range) = alive.swap_remove(next(alive.len() as u64) as usize);
                assert!(memory[&range.heap][pages(&range)].iter().all(|&by| by == copy), "copy {copy} was written over");
                copy_gone(range);
            }
            if next(4) == 0 {
                // The submission before has finished: its ranges are free. Another writes its zeros.
                sent.clear();
                sent = rounds.to_zero(ZEROS_MOST);
                for range in &mut sent {
                    memory.get_mut(&range.heap).unwrap()[pages(range)].fill(0);
                    range.zeros = true;
                }
            }
            let out: u64 = alive.iter().map(|(_, r)| r).chain(&sent).map(|r| r.bytes).sum();
            assert_eq!(rounds.counts.live.load(Relaxed), out + rounds.used_bytes.load(Relaxed));
            most = most.max(rounds.counts.live.load(Relaxed));
        }
        // Without ranges used again the heaps made would hold every copy ever made: some 3 GB.
        assert!(u64::from(heaps) * ROUND_HEAP < 3 * most, "{heaps} heaps for {most} bytes at most");
        alive.drain(..).for_each(|(_, range)| copy_gone(range));
        sent.clear();
        write_zeros(rounds, u64::MAX);
        assert_eq!((rounds.counts.live.load(Relaxed), rounds.counts.kept.load(Relaxed)), (0, ROUND_HEAP));
    }

    #[test]
    fn a_range_stays_its_buffers_until_the_last_holder_goes() {
        let rounds = rounds();
        let mut range = rounds.place(TIGHT, TIGHT, || Some(1)).unwrap();
        range.zeros = false;
        let tag = Tag::of(range);
        // The host's reference, and one asked for.
        let (host, asked) = (tag.clone(), tag.cast::<IUnknown>().unwrap());
        assert!(tag.cast::<ID3D12Heap>().is_err());
        drop((tag, asked));
        assert_eq!(rounds.used_bytes.load(Relaxed), 0);
        drop(host);
        // (At once: no submission is under way in the tests.)
        assert_eq!(rounds.used_bytes.load(Relaxed), TIGHT);
    }

    /// Copies let go after a few hundred others, as a frame's are: all are
    /// placed.
    #[test]
    fn short_lived_copies_are_all_placed() {
        let (placed, committed, _, kept) = churn(|n| Some(200 + n % 300));
        assert_eq!((placed, committed), (200_000, 0));
        // The copies of about two heaps alive at the end.
        assert!(kept <= 3 * HEAP, "kept {kept}");
    }

    /// Lifetimes from one copy to about 100,000, spread: the heaps kept stay
    /// within the bound, and every copy is placed or committed.
    #[test]
    fn staggered_lifetimes_stay_within_the_bound() {
        let (placed, committed, _, _) = churn(|n| Some(n.wrapping_mul(2_654_435_761) % 100_000));
        assert_eq!(placed + committed, 200_000);
    }

    /// One copy in seven kept for good pins every heap: past the bound the
    /// rest are committed on their own, and the heaps kept stay within it.
    #[test]
    fn copies_kept_for_good_fall_back_to_their_own_buffers() {
        let (placed, committed, _, _) = churn(|n| (n % 7 != 0).then_some(300));
        assert!(
            placed > 0 && committed > 0,
            "placed {placed} committed {committed}"
        );
    }
}
