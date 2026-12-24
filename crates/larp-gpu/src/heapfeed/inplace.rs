//! TENSOR: `LARP_HEAP_IN_PLACE` (on by default, [`crate::live::Live`]): the
//! copy queue reads the transient pool's finished pages where the title wrote
//! them, and the title's thread copies nothing.
//!
//! [`super::written`] takes the bytes of an announced range into
//! write-combined upload memory on the announcing thread. For the transient
//! pool that is 80 to 100 pages of 128 KB a frame, 10.5 to 13.4 MB, on the
//! title's render thread: 2.84 ms of that thread's 10.1 ms (a trace in the
//! city, GTX 1650, i5-10400F). The snapshot buys nothing there: such a page
//! is final when it is announced and is written again only in its next
//! lifetime. The title's graphics heap is one pagefile section (`larp_hle`
//! `xmem`), D3D12 opens a view of a section as a heap
//! (`ID3D12Device3::OpenExistingHeapFromAddress`, see [`View`]), and a copy queued
//! from a buffer over it reads the page itself. The card pays the same: 13.1 MB in
//! 100 pages took the copy queue 1.18 ms from the section and 1.12 ms from
//! upload memory (a program of its own on that card).
//!
//! Only [`Event::TransientRelease`], [`Event::TransientRetired`] and
//! [`Event::TransientKick`], and only ranges over [`super::SMALL_MAX`] bytes.
//! A write-back or a flip may be followed by new bytes in the same place
//! before the card has read them, so those keep their snapshot, and small
//! ranges keep the coalescing that makes few copies of many.
//!
//! # The life of a page
//!
//! A copy in place reads the page after the announcement, so the title must
//! not write the page before that copy has run. It writes a page again once
//! it has taken it from its free list, which it does when the fence of the
//! enqueue that released the page has its value. Step by step:
//!
//! 1. The hooks announce the page a batch releases inside the title's
//!    enqueue, before the function that posts the batch runs (`apps/larp`
//!    `heap_events`: `enqueueing_lists`, `enqueueing_batch`). The batch's lists
//!    and the fence's `Signal` reach the queue after that, on the title's
//!    submit thread or later, on submit-ahead's. A page told at a kick or
//!    as retired is still held by its context, so its release comes later
//!    still.
//! 2. `Host::submit` takes every copy queued so far, all shards' under their
//!    locks at once (`take_all`), in the order of `SEQ`, and sends them to
//!    the copy queue ([`super::send`]). So a page's copy goes with the first
//!    host submission cut after its announcement: at the latest that of the
//!    lists of the batch that releases it.
//! 3. Before `Host::submit` hands the lists to their queue it signals the
//!    copy fence behind the copies and has the queue wait for the newest
//!    value (`Host::behind_copies`), on the late path and on the synchronous
//!    one. The submission's own fence is signalled behind its lists
//!    (`send_groups`, `send_lists`). When it is reached, every copy sent
//!    before the submission has run.
//! 4. The title hears of it only after that. A fence it signals waits behind
//!    what its queue holds (`queue.rs` `signal_now`), then behind the flights
//!    in the air (`late_signal`), and `relay_land` sets it, as it writes the
//!    lists' bottom-of-pipe values, once the card has reached the fence of
//!    each flight before it (`landable`). A synchronous submission has been
//!    waited for before the title's next call.
//!
//! So the title cannot learn that a submission reading the page has ended
//! before the copy that read the page has ended. Played on that card with
//! the release fence signalled right behind the wait for the copies and a
//! thread that spins on it and writes each page over at once: 129,000 pages of
//! 128 KB in 1,500 rounds, none read other than announced. With the pages
//! written over at the submission, or the wait left out, 85 % were.
//!
//! One path has no submission behind it: a batch whose lists do nothing on
//! the card (`execute_late_group` with an empty order), whose fence is set
//! as soon as nothing before it is in the air. The title may then write the
//! page before its copy has run, and that copy carries newer bytes. No list
//! sees them. The lists of the page's last lifetime have run: one submitted
//! after the announcement would have taken the copy with it (2), and those
//! before it stand in the line ahead of the fence (4). The lists of the next
//! lifetime follow an announcement of their own, whose copy has a later
//! number and is written over this one before they run. On the console the
//! card reads the page while the list runs, so the title can count on nothing
//! stricter.
//!
//! The title also gives pages back without an enqueue, with a batch it never
//! executes (`discarding`: an async context that recorded nothing more). Only
//! an earlier kick can have told a range of such a page. That kick's lists
//! read the range where it lies on the console, so the title keeps the page
//! until their fence, and here their flight has the copy before it (2, 3).
//!
//! # The switch, and today's path
//!
//! The switch may turn between any two announcements: a range queued stays
//! what it is, its source stays open for the run, and both kinds share one
//! order. The section is opened once, on a thread of its own (18 to 40 ms), at
//! the first page that asks; until then, and where it cannot be opened, where a
//! range lies outside what it shows or where the title has mapped other pages
//! ([`remapped`]), the bytes are taken into upload memory as before, counted
//! by reason ([`line`]). With `LARP_HEAP_CHECK`, `LARP_HEAP_DIRECT` or
//! `LARP_OPT_FEED_UNLOCKED=0` announcements never come this way, and
//! `LARP_HEAP_SCATTER`, whose shader reads its sources on the graphics queue,
//! refuses it.
//!
//! `LARP_HEAP_IN_PLACE_CHECK=1` (read once) proves it in the running game:
//! each page taken in place is kept as it was announced and compared when the
//! flight behind its copy lands, before the title is told ([`check`]).

use std::os::windows::io::{AsRawHandle, OwnedHandle};
use std::sync::OnceLock;
use std::sync::atomic::{
    AtomicBool, AtomicU8, AtomicU64,
    Ordering::{AcqRel, Acquire, Relaxed, Release},
};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
use windows::core::Interface;
use windows_sys::Win32::System::Memory::{
    FILE_MAP_ALL_ACCESS, MEMORY_MAPPED_VIEW_ADDRESS, MapViewOfFile, UnmapViewOfFile,
};

use super::{Event, Queued};

pub(super) mod check;

static IN_PLACE: crate::live::Live = crate::live::Live::new("LARP_HEAP_IN_PLACE", true);

/// A section of the title's physical pages, as the runtime hands it out
/// ([`section_from`]).
pub struct TitleSection {
    /// The section, by a handle the receiver owns.
    pub handle: OwnedHandle,
    /// Its bytes, every page of them committed.
    pub bytes: u64,
    /// Title memory `[from, to)`: the stretch over which views show the
    /// section's pages in their order.
    pub from: usize,
    pub to: usize,
    /// The offset of `from` in the section.
    pub offset: u64,
}

/// What section shows title memory at an address, or why none can be handed
/// out.
pub type SectionShown = fn(address: usize) -> Result<TitleSection, &'static str>;

/// [`SectionShown`], once `larp_hle` gives it ([`section_from`]).
static SHOWN: OnceLock<SectionShown> = OnceLock::new();

/// `larp_hle` gives the way to ask what section shows title memory.
pub fn section_from(shown: SectionShown) {
    let _ = SHOWN.set(shown);
}

/// Title memory `[from, to)` and where a section holds it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Stretch {
    from: usize,
    to: usize,
    offset: u64,
}

impl Stretch {
    /// What of it lies in `[start, end)`.
    fn within(self, start: usize, end: usize) -> Option<Stretch> {
        let (from, to) = (self.from.max(start), self.to.min(end));
        (from < to).then(|| Stretch { from, to, offset: self.offset + (from - self.from) as u64 })
    }

    /// The offset of `[from, to)` in the section, if it holds all of it.
    fn offset_of(&self, from: usize, to: usize) -> Option<u64> {
        (self.from <= from && from < to && to <= self.to).then(|| self.offset + (from - self.from) as u64)
    }
}

/// The title's section, open as a heap for the run.
struct Source {
    shows: Stretch,
    buffer: ID3D12Resource,
    /// What the buffer is placed in, which the buffer does not keep.
    _heap: ID3D12Heap,
    _view: View,
    _section: OwnedHandle,
}

/// The section, whole, in a view of our own: what the heap is opened from.
///
/// Opened from the section itself (`OpenExistingHeapFromFileMapping`) the heap
/// is the same, but Windows (11, build 26300) never lets go of that section
/// again. Its 194 MB stay charged to the commit limit when the buffer, the
/// heap, the title's views and the handle are gone and when the process has
/// ended, until the PC starts anew: some sixty starts of the game took 12 GB,
/// and then the title's memory was refused ("the paging file is too small").
/// Told by a program of its own that opens a section either way and ends:
/// 194 MB stay each time, whether it closes everything or is stopped, and none
/// by way of a view. The card reads through the view what the title writes
/// through its own: 600 rounds of new bytes and a copy of 16 MB, none read other
/// than written, at the same speed.
struct View(usize);

impl View {
    fn of(section: &OwnedHandle) -> Result<View, String> {
        // SAFETY: a view of all of a live section, where the system finds room.
        let view = unsafe { MapViewOfFile(section.as_raw_handle(), FILE_MAP_ALL_ACCESS, 0, 0, 0) };
        if view.Value.is_null() {
            return Err(format!("no view of its section ({})", std::io::Error::last_os_error()));
        }
        Ok(View(view.Value as usize))
    }
}

impl Drop for View {
    fn drop(&mut self) {
        // SAFETY: the view [`View::of`] made, and nothing reads there any more.
        unsafe { UnmapViewOfFile(MEMORY_MAPPED_VIEW_ADDRESS { Value: self.0 as *mut _ }) };
    }
}

static SOURCE: OnceLock<Source> = OnceLock::new();

/// Where the opening of the section stands.
static STATE: AtomicU8 = AtomicU8::new(UNASKED);
const UNASKED: u8 = 0;
const OPENING: u8 = 1;
const OPEN: u8 = 2;
const REFUSED: u8 = 3;

/// The title mapped other pages into the heap ([`remapped`]).
static REMAPPED: AtomicBool = AtomicBool::new(false);

/// The events read in place, in the order they are counted.
const EVENTS: [Event; 3] = [Event::TransientRelease, Event::TransientKick, Event::TransientRetired];

/// Why a range of [`EVENTS`] went through upload memory all the same.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(usize)]
enum Why {
    /// `LARP_HEAP_IN_PLACE` is off.
    Off,
    /// The section is not open yet.
    Opening,
    /// It could not be opened (said once, [`ask`]).
    Refused,
    /// The range is not in the stretch it shows.
    Outside,
    /// The title mapped other pages into the heap.
    Remapped,
}
const WHYS: usize = 5;

/// Since the last frame line: per event of [`EVENTS`] the ranges read in
/// place and their bytes, then per [`Why`] the ranges that were not and
/// theirs.
static COUNTS: [AtomicU64; 2 * (EVENTS.len() + WHYS)] = [const { AtomicU64::new(0) }; 2 * (EVENTS.len() + WHYS)];

fn count(at: usize, bytes: usize) {
    COUNTS[2 * at].fetch_add(1, Relaxed);
    COUNTS[2 * at + 1].fetch_add(bytes as u64, Relaxed);
}

/// Where the copy queue finds title memory `[from, to)`, announced as
/// `event`: the buffer over the title's section and the offset in it. `None`:
/// the caller takes the bytes into upload memory.
pub(super) fn source(event: Event, from: usize, to: usize) -> Option<(ID3D12Resource, u64)> {
    let which = EVENTS.iter().position(|&e| e == event)?;
    let why = if !IN_PLACE.on() {
        Why::Off
    } else if REMAPPED.load(Acquire) {
        Why::Remapped
    } else {
        match STATE.load(Acquire) {
            OPEN => {
                if let Some(s) = SOURCE.get()
                    && let Some(offset) = s.shows.offset_of(from, to)
                {
                    count(which, to - from);
                    drain_stores();
                    return Some((s.buffer.clone(), offset));
                }
                Why::Outside
            }
            REFUSED => Why::Refused,
            UNASKED => {
                ask(from);
                Why::Opening
            }
            _ => Why::Opening,
        }
    };
    count(EVENTS.len() + why as usize, to - from);
    None
}

/// The announcing thread's own streamed stores reach memory before the range
/// is queued: the card is no thread, and no lock orders it behind them.
/// (Plain stores do that on their own, and the card's reads look through the
/// processor's caches.)
fn drain_stores() {
    #[cfg(target_arch = "x86_64")]
    // SAFETY: SSE is part of x86-64.
    unsafe {
        std::arch::x86_64::_mm_sfence()
    };
    #[cfg(not(target_arch = "x86_64"))]
    std::sync::atomic::fence(std::sync::atomic::Ordering::SeqCst);
}

/// Queues a copy numbered `seq` of `len` bytes to offset `at` of the card
/// buffer, read in place from `offset` of `buffer`. It joins the copy before
/// it in the queue as pieces of one staging arena do
/// ([`super::merge_if_next`]): when both read and write on where that one ends
/// and no copy anywhere was numbered between the two.
pub(super) fn queue<B: PartialEq>(queued: &mut Vec<Queued<B>>, seq: u64, buffer: B, offset: u64, at: u64, len: u64) {
    let joined = super::merge_if_next(queued, seq, |q| q.seq, |prev| {
        let follows =
            prev.in_place && prev.buffer == buffer && prev.offset + prev.len == offset && prev.at + prev.len == at;
        if follows {
            prev.len += len;
        }
        follows
    });
    if !joined {
        // No staging cut (`pieces`), nothing to extend (`room`, `data`).
        queued.push(Queued { seq, buffer, offset, arena: None, data: 0, at, len, pieces: 0, room: 0, in_place: true });
    }
}

/// The title mapped other pages, or none, at title memory `[at, at + len)`
/// (`larp_hle` `xmem`; not told where a view only moves over the same pages).
/// In the fed heap's range that ends the reads in place for the run: the
/// section opened no longer shows what the title writes there. What was
/// queued before is right as it is, since the section holds the pages it was
/// announced in. (The title maps its graphics heap once, at the start: this
/// is for a build that does not.)
pub fn remapped(at: usize, len: usize) {
    let Some((start, end)) = super::range() else { return };
    if meets(at, len, start, end) && !REMAPPED.swap(true, AcqRel) {
        tracing::info!(
            "the title's graphics heap: other pages mapped at {at:#x}+{len:#x}, inside it; its pages go through upload \
             memory from now on (LARP_HEAP_IN_PLACE)"
        );
    }
}

/// Whether `[at, at + len)` and `[start, end)` share a byte.
fn meets(at: usize, len: usize, start: usize, end: usize) -> bool {
    len != 0 && at < end && at.saturating_add(len) > start
}

/// Has the section that shows title memory at `at` opened, once, on a thread
/// of its own: the caller is a title thread in the middle of its frame, and
/// the opening takes 18 to 40 ms (every page of the section is locked in
/// memory), ten times that beside a build that takes every core. Lists are
/// executed as ever meanwhile, but a thread that makes or frees a host buffer
/// stands until it is done. The first page comes in the title's first frames,
/// where that is not seen; with the switch off at the start it comes when it
/// is first turned on.
fn ask(at: usize) {
    if STATE.compare_exchange(UNASKED, OPENING, AcqRel, Relaxed).is_err() {
        return;
    }
    let opening = move || {
        let began = std::time::Instant::now();
        let state = match open(at) {
            Ok(source) => {
                let shows = source.shows;
                tracing::info!(
                    "the title's graphics heap: its section is open to the card in {:.1} ms; the copy queue reads \
                     finished transient pages of {:#x}+{:#x} in place (LARP_HEAP_IN_PLACE)",
                    began.elapsed().as_secs_f64() * 1e3,
                    shows.from,
                    shows.to - shows.from,
                );
                if SOURCE.set(source).is_ok() { OPEN } else { REFUSED }
            }
            Err(why) => {
                tracing::info!("the title's graphics heap: its pages go through upload memory, not read in place: {why}");
                REFUSED
            }
        };
        STATE.store(state, Release);
    };
    if let Err(e) = std::thread::Builder::new().name("larp-heap-open".into()).spawn(opening) {
        tracing::info!("the title's graphics heap: its pages go through upload memory, no thread to open its section ({e})");
        STATE.store(REFUSED, Release);
    }
}

/// The section that shows title memory at `at`, opened as a heap with one
/// buffer over all of it.
fn open(at: usize) -> Result<Source, String> {
    let (start, end) = super::range().ok_or("it has no card buffer")?;
    if crate::host::heap_scatter_on() {
        return Err("LARP_HEAP_SCATTER reads its sources in a shader on the graphics queue".into());
    }
    let shown = SHOWN.get().ok_or("the runtime hands out no section")?;
    let section = shown(at)?;
    let shows = Stretch { from: section.from, to: section.to, offset: section.offset }
        .within(start, end)
        .ok_or("the section shown there is not the heap's")?;
    // The whole section is locked in the PC's memory for the run: the title's
    // is the heap's own (194 MB, the heap 182 MB of it).
    if section.bytes > 2 * (end - start) as u64 {
        return Err(format!("its section has {} MB, far more than the heap", section.bytes / 1_000_000));
    }
    let host = crate::host::host().ok_or("no host device")?;
    let device = host.device.cast::<ID3D12Device3>().map_err(|e| format!("no ID3D12Device3 ({e})"))?;
    let mut existing = D3D12_FEATURE_DATA_EXISTING_HEAPS::default();
    // SAFETY: the feature's own structure and its size.
    let asked = unsafe {
        device.CheckFeatureSupport(
            D3D12_FEATURE_EXISTING_HEAPS,
            (&raw mut existing).cast(),
            size_of::<D3D12_FEATURE_DATA_EXISTING_HEAPS>() as u32,
        )
    };
    if asked.is_err() || !existing.Supported.as_bool() {
        return Err("the device opens no existing memory as a heap".into());
    }
    let view = View::of(&section.handle)?;
    // SAFETY: the start of a view of our own, kept for as long as the heap.
    let heap: ID3D12Heap = unsafe { device.OpenExistingHeapFromAddress(view.0 as *const _) }
        .map_err(|e| format!("its section could not be opened as a heap ({e})"))?;
    // SAFETY: a plain query.
    let made = unsafe { heap.GetDesc() };
    if made.SizeInBytes < section.bytes {
        return Err(format!("the heap opened has {} of the section's {} bytes", made.SizeInBytes, section.bytes));
    }
    // A buffer carries the flag exactly where its heap is shared across
    // adapters, as a heap over existing memory is.
    let across = made.Flags.0 & D3D12_HEAP_FLAG_SHARED_CROSS_ADAPTER.0 != 0;
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: section.bytes,
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: if across { D3D12_RESOURCE_FLAG_ALLOW_CROSS_ADAPTER } else { D3D12_RESOURCE_FLAG_NONE },
        ..Default::default()
    };
    let mut buffer: Option<ID3D12Resource> = None;
    // Common: a copy list takes it to its copy source state on its own.
    // SAFETY: a plain creation in a live heap of at least that size.
    unsafe { device.CreatePlacedResource(&heap, 0, &desc, D3D12_RESOURCE_STATE_COMMON, None, &mut buffer) }
        .map_err(|e| format!("no buffer over its section ({e})"))?;
    let buffer = buffer.ok_or("no buffer over its section")?;
    crate::host::note_buffer("the title's graphics heap, in place", &buffer, section.bytes);
    Ok(Source { shows, buffer, _heap: heap, _view: view, _section: section.handle })
}

/// Behind the feed's frame line: of the transient ranges in it, those the copy
/// queue read in place, by event, and those that went through upload memory
/// all the same, by reason.
pub(super) fn line(frames: f64) {
    let c = COUNTS.each_ref().map(|c| c.swap(0, Relaxed));
    if c.iter().any(|&n| n != 0) {
        let of = |i: usize| format!("{:.1} ({:.2})", c[2 * i] as f64 / frames, c[2 * i + 1] as f64 / 1e6 / frames);
        let why = |w: Why| of(EVENTS.len() + w as usize);
        tracing::debug!(
            "  of the transient ranges per frame, read in place by the copy queue (MB): releases {}, kicks {}, retired pages \
             {}; through upload memory all the same: {} with LARP_HEAP_IN_PLACE off, {} before the title's section was open, \
             {} as it could not be opened, {} outside what it shows, {} since other pages were mapped there (ranges of {} \
             bytes or less go with the small writes and are in none of these)",
            of(0),
            of(1),
            of(2),
            why(Why::Off),
            why(Why::Opening),
            why(Why::Refused),
            why(Why::Outside),
            why(Why::Remapped),
            super::SMALL_MAX,
        );
    }
    check::line();
}

#[cfg(test)]
mod tests;
