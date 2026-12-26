//! Where the card's time goes: as zones in the profiler (builds that are
//! its client, `larp_tracy::ON`), and in any build with
//! `LARP_CARD_TIMES` set as sums by what ran, printed with the frame
//! line ([`report`]). Nothing otherwise.
//!
//! A host list recorded while a profiler is connected, or with the sums
//! on, takes a timestamp
//! of the card's clock at its start ([`START`]) and wherever the work
//! recorded into it becomes another kind ([`mark`]): draws into another set of targets, dispatches of
//! another program, work of the layer's own, the title's next render
//! phase ([`title_records`]). Each of these places ends the host's render
//! pass anyway, or follows a call that did. The list's close takes the last
//! one and copies them all into a buffer of the list's that stays mapped.
//!
//! Nothing waits for them. When the list's flight lands
//! ([`landed`], the thread that lands flights) the values are there, and
//! each stretch between two of them goes to the profiler as a zone on the
//! row of the host queue that ran the list, inside a zone for the title's
//! phase where one was named.
//!
//! What a zone's length is: the time between two timestamps on one queue.
//! The card runs both queues at once, so a zone holds whatever the other
//! queue's work took from it.
//! A list holds at most [`limit`] marks; what it records past them is in
//! the last zone.
//!
//! The layer's own lists, those no title list is recorded into, take
//! timestamps the same way ([`layer`]): each is one kind of work under a
//! name of its own, its first timestamp at its start, the last at its
//! close ([`layer_close`]). They are the sends ahead of a submission's
//! lists on the graphics queue (uploads into texture objects, the texture
//! events' uploads, readback objects' bytes,
//! card copies brought up to date, copies between card copies), and among
//! its lists on its queue the title's waits recorded again, the state
//! preludes, the copies back behind the lists, the compare of card copies,
//! and the present's copy. Their marks are kept on the thread that
//! prepares the submission ([`LAYERS`]) and go with its flight
//! ([`layers_sent`]), whose landing lands them in the order the queues ran
//! them ([`layers_landed`]). The time between two lists' zones on a queue
//! is the card idle, or lists that take no timestamps: the copy queue's
//! (below), those of the layer's that are no flight's (the relay's fetch of card
//! copies' pieces, frame generation's), and every list of a submission
//! that was waited for at once, which lands nothing.
//!
//! The copy queue's lists take none. Its timestamps are a query heap of
//! their own kind, and under vkd3d-proton the copy queue is the card's
//! transfer-only queue family where it has one (`device.c`,
//! `VKD3D_QUEUE_FAMILY_TRANSFER`), while the runtime resets and reads a
//! timestamp heap with `vkCmdResetQueryPool` and
//! `vkCmdCopyQueryPoolResults` in the list's own command buffer
//! (`command.c`, `d3d12_command_list_EndQuery`, `_ResolveQueryData`),
//! commands Vulkan allows on graphics and compute queues only. With them
//! on the copy queue's lists the card stopped at the third frame on the
//! NVIDIA driver. What the copy queue costs the host queues is in the time
//! their submissions stand behind a wait for it ([`behind`]).
//!
//! The sums (`LARP_CARD_TIMES`, [`times`]): each stretch between two
//! timestamps is added to its mark's name when the list lands, by queue, and
//! the frame line is followed by the heaviest forty. Dispatches go under
//! their program, and with the sums on so do draws, under their pipeline's
//! programs (not their set of targets, the profiler's coarser zones): a
//! timestamp wherever the draws change pipeline. Under vkd3d-proton that
//! does not end its render pass: a timestamp whose index the list has not
//! used yet is written inside the open pass, its reset moved to the list's
//! start (`d3d12_command_list_EndQuery`). A stretch runs to the
//! next mark, so it holds what the title recorded after the work it is
//! named for (clears, copies, barriers) and the layer's own work there.
//! Marks a full list could not take are counted ([`FULL`]): their work is
//! in the stretch of the list's last mark. With the sums on, the time
//! between the end of one list and the start of the next on a queue goes
//! there too ([`BETWEEN`], [`between`]): what no timestamp accounts for.
//! It is told apart by how the next list came to the queue ([`sending`]):
//! between two lists of one submission, which the queue had together;
//! before a submission's first list, the part before the submission was
//! sent, where the queue had nothing to run, and the part after, where it
//! had the list and did not begin it, by the waits the queue was told to
//! make ahead of the submission ([`behind`]: for the copy queue's fence,
//! the other queue's, the relay's fetch), with how long the submission
//! had been sent when the list ahead of it ended: one sent long before
//! did not stand for work that was sent just ahead of it. What else stands where the queue
//! had the list: lists that take no timestamps, the host's own step from
//! one list to the next, and the read-back of the list before, which is
//! behind its last timestamp. That last is measured: one
//! close in [`PROBE_EVERY`] reads its timestamps back twice with a
//! timestamp between, and the report scales what the first took.

use crate::host::HostList;
use std::borrow::Cow;
use std::cell::{Cell, RefCell};
use std::sync::atomic::{AtomicU8, AtomicU32, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use windows::Win32::Graphics::Direct3D12::{
    D3D12_COMMAND_LIST_TYPE_DIRECT, D3D12_HEAP_FLAG_NONE, D3D12_HEAP_PROPERTIES, D3D12_HEAP_TYPE_READBACK,
    D3D12_QUERY_DATA_PIPELINE_STATISTICS1, D3D12_QUERY_HEAP_DESC, D3D12_QUERY_HEAP_TYPE_PIPELINE_STATISTICS1,
    D3D12_QUERY_HEAP_TYPE_TIMESTAMP, D3D12_QUERY_TYPE_PIPELINE_STATISTICS1, D3D12_QUERY_TYPE_TIMESTAMP, D3D12_RESOURCE_DESC,
    D3D12_RESOURCE_DIMENSION_BUFFER,
    D3D12_RESOURCE_STATE_COPY_DEST, D3D12_TEXTURE_LAYOUT_ROW_MAJOR, ID3D12GraphicsCommandList, ID3D12QueryHeap,
    ID3D12Resource,
};
use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
use windows::core::Interface;

/// The mark at the start of a list ([`own`]): what the title records before
/// its first draw or dispatch there (clears, copies, barriers).
pub(crate) const START: &str = "list start, before a draw or dispatch";

/// Whether the card's time is summed by what ran (`LARP_CARD_TIMES`
/// set and not 0).
#[inline(always)]
pub(crate) fn times() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    if let Some(&on) = ON.get() {
        return on;
    }
    times_init(&ON)
}

#[cold]
#[inline(never)]
fn times_init(on: &OnceLock<bool>) -> bool {
    *on.get_or_init(|| std::env::var("LARP_CARD_TIMES").is_ok_and(|value| !value.is_empty() && value != "0"))
}

/// TENSOR: whether each stretch also counts what the card made in it (`LARP_CARD_STATS=1`, beside `LARP_CARD_TIMES`
/// and with `LARP_CARD_TIMES_DIR`): pixels shaded, triangles, mesh threads, in `counts-N.tsv` beside the times. The
/// counting takes time of its own on the card: of such a run the counts are of use, the times are not.
fn counts() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| times() && std::env::var("LARP_CARD_STATS").is_ok_and(|v| v.trim() == "1"))
}

/// What is told of the counts of a stretch, in this order.
const COUNTED: [&str; 6] = ["pixels", "triangles in", "triangles drawn", "mesh threads", "mesh triangles", "vertices"];

/// [`COUNTED`] of what the card counted.
fn counted(c: &D3D12_QUERY_DATA_PIPELINE_STATISTICS1) -> [u64; 6] {
    [c.PSInvocations, c.CInvocations, c.CPrimitives, c.MSInvocations, c.MSPrimitives, c.VSInvocations]
}

/// Whether lists take timestamps at all in this run.
#[inline(always)]
fn on() -> bool {
    larp_tracy::ON || times()
}

/// Whether a draw is marked by its pipeline and not by its targets.
#[inline(always)]
pub(crate) fn draws_by_pipeline() -> bool {
    times()
}

/// Marks a list keeps: one timestamp each and one at the close. By
/// pipeline a list marks far more often than for the profiler's zones.
fn limit() -> usize {
    if times() { 4095 } else { 255 }
}

/// TENSOR: the marks one timestamp heap of a list holds: a list with more takes another heap, up to [`limit`]
/// marks in all. A heap lies on the card at 16 bytes a timestamp and 8 more beside it, and every one of the some
/// 600 lists a game comes to have keeps its own: each with room for 4,095 marks they took 62 MB of a GTX 1650's
/// 4 GB in every run that measures, and the title's textures lay in the PC's memory for it. With 254 a heap
/// takes 8 KB there: 5 MB for all lists, 10 to 20 once most have needed two to four.
/// `LARP_CARD_TIMES_ROOM=4095`: as it was.
fn room() -> usize {
    static ROOM: OnceLock<usize> = OnceLock::new();
    *ROOM.get_or_init(|| room_of(std::env::var("LARP_CARD_TIMES_ROOM").ok().as_deref()))
}

fn room_of(asked: Option<&str>) -> usize {
    asked.and_then(|v| v.trim().parse().ok()).map_or(254, |marks: usize| marks.clamp(1, 4095))
}

/// TENSOR: the heap mark `at` of a list lies in, and its place there.
fn place(at: usize, room: usize) -> (usize, usize) {
    (at / room, at % room)
}

/// TENSOR: how many of `marks` marks (at least one) the last heap of a list holds, and which that is: the close's
/// timestamp follows them there, also in a heap that is full of marks.
fn last_of(marks: usize, room: usize) -> (usize, usize) {
    let last = (marks - 1) / room;
    (last, marks - last * room)
}

/// Marks not taken since the last report because their list was full.
static FULL: AtomicU64 = AtomicU64::new(0);

/// Frames presented since the last report: what the sums are divided by.
/// (The frame line's own count is of its last second only, and the line
/// and the report come every five.)
static FRAMES: AtomicU64 = AtomicU64::new(0);

/// At each frame presented.
#[inline(always)]
pub(crate) fn frame() {
    if times() && !settles() {
        FRAMES.fetch_add(1, Ordering::Relaxed);
    }
}

/// TENSOR: `LARP_CARD_TIMES_LEVERS=1` (beside `LARP_CARD_TIMES_DIR`): the reports go with the bench's levers and not with
/// the frame line. Each is of what ran between two moves of theirs, without the first [`SETTLES`] behind a move, and
/// names the levers it ran under. So many versions of a program are timed one after the other in seconds.
fn by_levers() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| times() && dump_dir().is_some() && std::env::var("LARP_CARD_TIMES_LEVERS").is_ok_and(|v| v.trim() == "1"))
}

/// What the card runs this long after a move of the levers may have been recorded before it.
const SETTLES: std::time::Duration = std::time::Duration::from_millis(600);

/// The levers' text since their last move, and when that was.
static LEVERS: Mutex<(String, Option<std::time::Instant>)> = Mutex::new((String::new(), None));

/// Whether the levers moved a moment ago: nothing is summed then.
#[inline(always)]
fn settles() -> bool {
    by_levers() && LEVERS.lock().unwrap_or_else(|e| e.into_inner()).1.is_some_and(|moved| moved.elapsed() < SETTLES)
}

/// The levers now say `text`: the report of what ran under the last ones.
pub(crate) fn levers(text: &str) {
    if !by_levers() {
        return;
    }
    let text = text.trim().replace(['\r', '\n', '\t'], ";");
    let ran = std::mem::replace(&mut *LEVERS.lock().unwrap_or_else(|e| e.into_inner()), (text, Some(std::time::Instant::now()))).0;
    report_of(&ran);
    // (What is not summed is no gap between lists.)
    for spans in &SPANS {
        spans.lock().unwrap_or_else(|e| e.into_inner()).reach = 0;
    }
}

thread_local! {
    /// What the title is recording on this thread ([`title_records`]).
    static SCOPE: Cell<Option<&'static str>> = const { Cell::new(None) };
}

/// Says what the title records on this thread from here on (`None`:
/// nothing named), and what was said before: the name of a zone around
/// the work recorded meanwhile. For a hook around a stretch of the
/// title's recording, which puts back what it got.
pub fn title_records(what: Option<&'static str>) -> Option<&'static str> {
    SCOPE.replace(what)
}

/// What [`title_records`] said last on this thread.
pub(crate) fn recording() -> Option<&'static str> {
    SCOPE.get()
}

/// Whether the names given to [`title_records`] go anywhere in this run.
pub fn names_phases() -> bool {
    on()
}

/// The timestamps of a list and where they are read.
struct Stamps {
    heap: ID3D12QueryHeap,
    /// Room for the heap's timestamps twice: a close reads them back into
    /// the first half, and a close that measures the read-back
    /// ([`PROBE_EVERY`]) into the second half first.
    back: ID3D12Resource,
    /// `back`, mapped for as long as it lives.
    at: *const u64,
    /// The heap's timestamps: the bytes of half of `back`, over 8.
    count: u32,
    counts: Option<Counts>,
}

impl Stamps {
    /// The marks it holds: beside them the close's timestamp and a measured read-back's.
    fn room(&self) -> usize {
        self.count as usize - 2
    }
}

/// TENSOR: the counts of a list's marks ([`counts`]), mark `i` at query `i`, and where they are read.
struct Counts {
    heap: ID3D12QueryHeap,
    back: ID3D12Resource,
    /// `back`, mapped for as long as it lives.
    at: *const D3D12_QUERY_DATA_PIPELINE_STATISTICS1,
}

/// A place in a list where its work became another kind.
struct Mark {
    scope: Option<&'static str>,
    name: Cow<'static, str>,
    /// The draws and dispatches recorded under it ([`OnList::under`]).
    draws: u32,
}

#[derive(Default)]
struct Marks {
    /// TENSOR: of one size ([`room`]), kept over resets; the first is made at the first mark and each other once
    /// those before it are full.
    stamps: Vec<Stamps>,
    /// Mark `i` is at timestamp `i` ([`place`]).
    marks: Vec<Mark>,
    /// Whether this recording takes timestamps: a profiler was connected
    /// at its first mark.
    on: bool,
    /// Timestamps the close copied out (0: none): one for each mark and
    /// the close's.
    closed: usize,
    /// The close measured its read-back ([`PROBE_EVERY`]): one more
    /// timestamp is behind those, taken after a read-back.
    probed: bool,
}

// SAFETY: the pointer is into a mapped buffer the struct owns.
unsafe impl Send for Marks {}

/// A host list's marks.
#[derive(Default)]
pub(crate) struct OnList {
    /// What the last mark was for (0: none since the reset).
    key: AtomicU64,
    /// Calls of [`mark`] since the last mark was taken: its draws.
    under: AtomicU32,
    marks: Mutex<Marks>,
}

impl OnList {
    fn marks(&self) -> std::sync::MutexGuard<'_, Marks> {
        self.marks.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// For a list taken into use again.
    pub(crate) fn reset(&self) {
        if !on() {
            return;
        }
        self.key.store(0, Ordering::Relaxed);
        self.under.store(0, Ordering::Relaxed);
        let mut m = self.marks();
        m.marks.clear();
        (m.on, m.closed, m.probed) = (false, 0, false);
    }
}

/// A heap of `count` timestamps for a list and its read-back buffer: one
/// for each mark the list may take, the close's, and the one a close that
/// measures its read-back takes. `counting`: with the counts of its marks.
fn stamps(count: u32, counting: bool) -> Option<Stamps> {
    let device = &crate::host::host()?.device;
    let mut heap: Option<ID3D12QueryHeap> = None;
    let mut back: Option<ID3D12Resource> = None;
    let readback = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: u64::from(count) * 8 * 2,
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        ..Default::default()
    };
    let mut at = std::ptr::null_mut();
    // SAFETY: plain object creation; a read-back buffer may stay mapped.
    unsafe {
        device
            .CreateQueryHeap(
                &D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: count, NodeMask: 0 },
                &mut heap,
            )
            .ok()?;
        device
            .CreateCommittedResource(&readback, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COPY_DEST, None, &mut back)
            .ok()?;
        back.as_ref()?.Map(0, None, Some(&mut at)).ok()?;
    }
    crate::hostmem::committed(crate::hostmem::Pool::Diagnostics, &readback, back.as_ref()?);
    let counts = if counting { counts_of(count) } else { None };
    Some(Stamps { heap: heap?, back: back?, at: at.cast(), count, counts })
}

/// TENSOR: room for the counts of `count` marks.
fn counts_of(count: u32) -> Option<Counts> {
    let device = &crate::host::host()?.device;
    let mut heap: Option<ID3D12QueryHeap> = None;
    let mut back: Option<ID3D12Resource> = None;
    let readback = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: u64::from(count) * size_of::<D3D12_QUERY_DATA_PIPELINE_STATISTICS1>() as u64,
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        ..Default::default()
    };
    let mut at = std::ptr::null_mut();
    // SAFETY: plain object creation; a read-back buffer may stay mapped.
    let made = unsafe {
        device
            .CreateQueryHeap(
                &D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_PIPELINE_STATISTICS1, Count: count, NodeMask: 0 },
                &mut heap,
            )
            .and_then(|()| {
                device.CreateCommittedResource(&readback, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COPY_DEST, None, &mut back)
            })
            .and_then(|()| back.as_ref().map_or(Ok(()), |back| back.Map(0, None, Some(&mut at))))
    };
    if let Err(error) = made {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::warn!(%error, "LARP_CARD_STATS: the card counts nothing (said once)"));
        return None;
    }
    crate::hostmem::committed(crate::hostmem::Pool::Diagnostics, &readback, back.as_ref()?);
    Some(Counts { heap: heap?, back: back?, at: at.cast() })
}

/// Before work of kind `what` (not 0) is recorded into `list`: a mark
/// named by `name` if the last one was for another kind or under another
/// phase of the title's.
#[inline(always)]
pub(crate) fn mark(list: &HostList, what: u64, name: impl FnOnce() -> Cow<'static, str>) {
    if !on() {
        return;
    }
    let scope = SCOPE.get();
    let key = (what ^ scope.map_or(0, |s| (s.as_ptr() as u64).rotate_left(32))) | 1;
    if list.zones.key.load(Ordering::Relaxed) != key {
        marked(&list.list, &list.zones, key, scope, name());
    }
    list.zones.under.fetch_add(1, Ordering::Relaxed);
}

/// [`mark`] for work of the layer's own, by its name.
#[inline(always)]
pub(crate) fn own(list: &HostList, name: &'static str) {
    mark(list, name.as_ptr() as u64, || Cow::Borrowed(name));
}

/// A mark of `zones`, the marks of `list`, open.
fn marked(
    list: &ID3D12GraphicsCommandList,
    zones: &OnList,
    key: u64,
    scope: Option<&'static str>,
    name: Cow<'static, str>,
) {
    zones.key.store(key, Ordering::Relaxed);
    let mut m = zones.marks();
    if m.marks.is_empty() {
        m.on = times() || larp_tracy::connected();
        if m.on && m.stamps.is_empty() {
            m.stamps.extend(stamps_for(list));
            m.on = !m.stamps.is_empty();
        }
    }
    if !m.on {
        return;
    }
    let at = m.marks.len();
    if at >= limit() {
        FULL.fetch_add(1, Ordering::Relaxed);
        return;
    }
    let (heap, slot) = place(at, m.stamps[0].room());
    if heap == m.stamps.len() {
        let Some(more) = stamps_for(list) else {
            FULL.fetch_add(1, Ordering::Relaxed);
            return;
        };
        m.stamps.push(more);
    }
    let under = zones.under.swap(0, Ordering::Relaxed);
    if let Some(last) = m.marks.last_mut() {
        last.draws = under;
    }
    // SAFETY: an open list and its own heaps; the counts of the mark before were begun with it.
    unsafe {
        end_count(list, &m);
        let stamps = &m.stamps[heap];
        list.EndQuery(&stamps.heap, D3D12_QUERY_TYPE_TIMESTAMP, slot as u32);
        if let Some(counts) = &stamps.counts {
            list.BeginQuery(&counts.heap, D3D12_QUERY_TYPE_PIPELINE_STATISTICS1, slot as u32);
        }
    }
    m.marks.push(Mark { scope, name, draws: 0 });
}

/// TENSOR: a heap for [`room`] marks of `list`, with the counts where they are asked for.
fn stamps_for(list: &ID3D12GraphicsCommandList) -> Option<Stamps> {
    // SAFETY: a plain question to an open list.
    let direct = unsafe { list.GetType() } == D3D12_COMMAND_LIST_TYPE_DIRECT;
    stamps(room().min(limit()) as u32 + 2, counts() && direct)
}

/// TENSOR: ends the count begun with the last of `m`'s marks, if one was.
///
/// # Safety
/// `list` is open, `m` its marks, and the last one's count was not ended.
unsafe fn end_count(list: &ID3D12GraphicsCommandList, m: &Marks) {
    let Some(at) = m.marks.len().checked_sub(1) else { return };
    let (heap, slot) = place(at, m.stamps[0].room());
    if let Some(counts) = &m.stamps[heap].counts {
        // SAFETY: the caller's.
        unsafe { list.EndQuery(&counts.heap, D3D12_QUERY_TYPE_PIPELINE_STATISTICS1, slot as u32) };
    }
}

/// At the close of `list`, behind everything recorded into it: the last
/// timestamp, and all of them into the list's buffer.
pub(crate) fn close(list: &HostList) {
    if !on() {
        return;
    }
    close_on(&list.list, &list.zones);
}

/// Instead of [`close`], for a list with no work of the card's: its marks go. A count begun with the last one is ended
/// first, or the list does not close.
pub(crate) fn leave(list: &HostList) {
    if !on() {
        return;
    }
    {
        let m = list.zones.marks();
        if m.on && m.closed == 0 {
            // SAFETY: an open list and its own heap; the count was begun with the last mark.
            unsafe { end_count(&list.list, &m) };
        }
    }
    list.zones.reset();
}

/// [`close`] of `list`, whose marks are `zones`.
fn close_on(list: &ID3D12GraphicsCommandList, zones: &OnList) {
    let mut m = zones.marks();
    let count = m.marks.len();
    if !m.on || count == 0 {
        return;
    }
    let under = zones.under.swap(0, Ordering::Relaxed);
    if let Some(last) = m.marks.last_mut() {
        last.draws = under;
    }
    // One close in so many measures what the read-back takes: the same
    // read-back first, into the buffer's second half, and a timestamp
    // behind it. The read-back that counts then takes that timestamp too.
    let probed = times() && PROBES.fetch_add(1, Ordering::Relaxed) % PROBE_EVERY == 0;
    let room = m.stamps[0].room();
    let (last, held) = last_of(count, room);
    // SAFETY: an open list, its own heaps and read-back buffers.
    unsafe {
        end_count(list, &m);
        list.EndQuery(&m.stamps[last].heap, D3D12_QUERY_TYPE_TIMESTAMP, held as u32);
        let marks = |heap: usize| (if heap == last { held } else { room }) as u32;
        for (heap, stamps) in m.stamps[..=last].iter().enumerate() {
            if let Some(counts) = &stamps.counts {
                list.ResolveQueryData(&counts.heap, D3D12_QUERY_TYPE_PIPELINE_STATISTICS1, 0, marks(heap), &counts.back, 0);
            }
        }
        // (Of the last heap the close's timestamp too, and `more`.)
        let read_back = |second: bool, more: u32| {
            for (heap, stamps) in m.stamps[..=last].iter().enumerate() {
                let (more, to) = (if heap == last { 1 + more } else { 0 }, if second { u64::from(stamps.count) * 8 } else { 0 });
                list.ResolveQueryData(&stamps.heap, D3D12_QUERY_TYPE_TIMESTAMP, 0, marks(heap) + more, &stamps.back, to);
            }
        };
        if probed {
            read_back(true, 0);
            list.EndQuery(&m.stamps[last].heap, D3D12_QUERY_TYPE_TIMESTAMP, held as u32 + 1);
        }
        read_back(false, u32::from(probed));
    }
    (m.closed, m.probed) = (count + 1, probed);
}

/// A list's read-back of its timestamps is on the card behind its last
/// timestamp, in the time before the next list ([`between`]). One close in
/// this many measures it, on lists as they come.
const PROBE_EVERY: u64 = 8;

/// The closes since the start, for [`PROBE_EVERY`].
static PROBES: AtomicU64 = AtomicU64::new(0);

/// What the measured read-backs took since the last report, per host queue.
static READ_BACKS: [Mutex<Sum>; 2] = [const { Mutex::new(Sum::NONE) }; 2];

/// A list of the layer's own ([`layer`]), one recording of it: its one
/// mark, the host queue that runs it, and where among its submission's
/// lists it runs.
pub(crate) struct Layer {
    /// The list, for [`layer_close`] to find it by.
    list: usize,
    zones: OnList,
    queue: usize,
    /// Sent to the graphics queue at once, ahead of its submission's
    /// lists; else among them, on the submission's queue.
    ahead: bool,
    /// Coalesced onto the front of the submission's `ExecuteCommandLists`
    /// batch (before title list 0's own sync/prelude lists).
    prepended: bool,
    /// Among them: before the submission's title list of this place in
    /// the order they run (their number: behind all of them). Set by
    /// [`layers_before`].
    at: Option<usize>,
    /// Sent ahead: how it was sent, a submission of its own. Among the
    /// submission's lists, it is sent as they are.
    sent: Sending,
}

thread_local! {
    /// The layer's own lists recorded on this thread for the submission
    /// it prepares, in the order they were closed ([`layers_sent`] takes
    /// them).
    static LAYERS: RefCell<Vec<Layer>> = const { RefCell::new(Vec::new()) };
}

/// Layers whose runs were read, or will not be: their timestamps are
/// used again by the next [`layer`].
static SPARE: Mutex<Vec<Layer>> = Mutex::new(Vec::new());

/// At the start of `list`, a list of the layer's own, open and recorded
/// while a submission is prepared on this thread (or, the present's copy,
/// right before it): its first timestamp, under `name`. `ahead`: the list
/// goes to the graphics queue at once, ahead of the submission's lists;
/// else it runs among them. [`layer_close`] takes its last.
pub(crate) fn layer(list: &ID3D12GraphicsCommandList, ahead: bool, name: &'static str) {
    if !on() || !(times() || larp_tracy::connected()) {
        return;
    }
    let spare = SPARE.lock().unwrap_or_else(|e| e.into_inner()).pop();
    let mut layer = match spare {
        Some(layer) => layer,
        None => {
            // One mark, the close's, and a measured read-back's.
            let Some(stamps) = stamps(3, false) else {
                return;
            };
            let zones = OnList::default();
            zones.marks().stamps = vec![stamps];
            Layer { list: 0, zones, queue: 0, ahead: false, prepended: false, at: None, sent: Sending::default() }
        }
    };
    layer.zones.reset();
    (layer.list, layer.queue, layer.ahead, layer.prepended, layer.at) =
        (list.as_raw() as usize, crate::queues::GRAPHICS, ahead, false, None);
    layer.sent = Sending::default();
    marked(list, &layer.zones, name.as_ptr() as u64 | 1, None, Cow::Borrowed(name));
    LAYERS.with(|l| l.borrow_mut().push(layer));
}

/// Before `list`, a list of the layer's own that [`layer`] began, is
/// closed: [`close`] for it.
pub(crate) fn layer_close(list: &ID3D12GraphicsCommandList) {
    if !on() {
        return;
    }
    let at = list.as_raw() as usize;
    LAYERS.with(|layers| {
        if let Some(layer) = layers.borrow_mut().iter_mut().rev().find(|x| x.list == at && x.zones.marks().closed == 0) {
            close_on(list, &layer.zones);
            // (A send ahead goes to its queue right after its close.)
            if layer.ahead
                && times()
                && let Some(host) = crate::host::host()
            {
                layer.sent = Sending::now(host, crate::queues::GRAPHICS);
            }
        }
    });
}

/// A wait a host queue was told to make before it runs what is sent to it
/// from then on ([`behind`]): for the copy queue's fence.
pub(crate) const WAIT_COPY: u8 = 1;
/// For the other host queue's fence.
pub(crate) const WAIT_OTHER: u8 = 2;
/// The compute queue's, for the relay's fetch of card copies.
pub(crate) const WAIT_FETCH: u8 = 4;

/// The waits (`WAIT_`) put on each host queue since a submission's first
/// lists were last sent to it.
static WAITS: [AtomicU8; 2] = [const { AtomicU8::new(0) }; 2];

/// Host queue `queue` was told to make the wait `what` (a `WAIT_`): the
/// next submission sent to it stands behind it. With the sums on only.
pub(crate) fn behind(queue: usize, what: u8) {
    if times() {
        WAITS[queue].fetch_or(what, Ordering::Relaxed);
    }
}

/// What a submission stood behind, for the report: the waits `behind`
/// (`WAIT_` bits) put on its queue ahead of it.
fn behind_name(behind: u8) -> &'static str {
    match behind {
        0 => "no wait put on the queue",
        WAIT_COPY => "behind a wait for the copy queue",
        WAIT_OTHER => "behind a wait for the other queue",
        WAIT_FETCH => "behind a wait for the relay's fetch",
        _ => "behind waits of several kinds",
    }
}

/// How lists came to their queue: the submission they were sent as, by a
/// number of its own (0: none taken); what the queue's clock read before
/// the call that sent its first lists (0: not read); and the waits put on
/// the queue ahead of them (`WAIT_` bits).
#[derive(Clone, Copy, Default)]
pub(crate) struct Sending {
    submission: u64,
    clock: u64,
    behind: u8,
}

impl Sending {
    /// A submission about to go to host queue `queue`.
    fn now(host: &crate::host::Host, queue: usize) -> Self {
        static SUBMISSIONS: AtomicU64 = AtomicU64::new(0);
        Sending {
            submission: SUBMISSIONS.fetch_add(1, Ordering::Relaxed) + 1,
            clock: host.queue_clock(queue).map_or(0, |(now, _)| now),
            behind: WAITS[queue].swap(0, Ordering::Relaxed),
        }
    }
}

thread_local! {
    /// How the submission this thread prepares was sent, from its first
    /// lists' send on.
    static SENT: Cell<Sending> = const { Cell::new(Sending { submission: 0, clock: 0, behind: 0 }) };
}

/// Before lists of the submission this thread prepares go to host queue
/// `queue`: noted at the first of them, for the time between lists
/// ([`between`]). With the sums on only.
pub(crate) fn sending(host: &crate::host::Host, queue: usize) {
    if !times() {
        return;
    }
    if SENT.get().submission == 0 {
        SENT.set(Sending::now(host, queue));
    } else {
        // A wait put between a submission's sends holds lists inside it,
        // not the next submission.
        WAITS[queue].store(0, Ordering::Relaxed);
    }
}

/// What [`sending`] noted for the submission this thread prepared, for its
/// flight, which lands its lists with it ([`landed`]).
pub(crate) fn sent_at() -> Sending {
    SENT.take()
}

/// In a submission's preparing on host queue `queue`, once the lists of
/// the layer's own that run before its title list of place `run` (in the
/// order they run) are recorded: those not placed yet are placed there.
pub(crate) fn layers_before(run: usize, queue: usize) {
    if !on() {
        return;
    }
    LAYERS.with(|layers| {
        for layer in layers.borrow_mut().iter_mut().filter(|x| !x.ahead && x.at.is_none()) {
            (layer.at, layer.queue) = (Some(run), queue);
        }
    });
}

/// Places `list` (recorded with `ahead = false`) onto the front of the
/// submission's batch, ahead of title list 0 and its sync/prelude lists.
pub(crate) fn layer_prepend(list: &ID3D12GraphicsCommandList, queue: usize) {
    if !on() {
        return;
    }
    let at = list.as_raw() as usize;
    LAYERS.with(|layers| {
        if let Some(layer) = layers.borrow_mut().iter_mut().rev().find(|x| x.list == at && !x.ahead) {
            (layer.at, layer.queue, layer.prepended) = (Some(0), queue, true);
        }
    });
}

/// Upgrades any currently prepended layers to an immediate ahead-of-submission
/// batch (used when coalesced sends must flush ahead of `card_before`).
pub(crate) fn layers_flush_prepended(host: &crate::host::Host, queue: usize) {
    if !on() {
        return;
    }
    let sent = if times() { Sending::now(host, queue) } else { Sending::default() };
    LAYERS.with(|layers| {
        for layer in layers.borrow_mut().iter_mut().filter(|x| x.prepended) {
            (layer.ahead, layer.prepended, layer.at, layer.queue, layer.sent) = (true, false, None, queue, sent);
        }
    });
}

/// At the end of a submission's preparing on host queue `queue`, with
/// `runs` title lists: the lists of the layer's own it recorded, those not
/// placed yet behind every title list, in the order the queues run them
/// (the sends ahead first). For its flight, which lands them
/// ([`layers_landed`]).
pub(crate) fn layers_sent(runs: usize, queue: usize) -> Vec<Layer> {
    if !on() {
        return Vec::new();
    }
    layers_before(runs, queue);
    let mut layers = LAYERS.with(|l| std::mem::take(&mut *l.borrow_mut()));
    layers.sort_by_key(|l| (l.at.unwrap_or(0), if l.ahead { 0u8 } else if l.prepended { 1 } else { 2 }));
    layers
}

/// At the end of a submission waited for at once, once it has run: the
/// lists of the layer's own it recorded are not read, as its title lists
/// are not.
pub(crate) fn layers_unread() {
    if !on() {
        return;
    }
    SENT.take();
    let layers = LAYERS.with(|l| std::mem::take(&mut *l.borrow_mut()));
    SPARE.lock().unwrap_or_else(|e| e.into_inner()).extend(layers);
}

/// As a flight lands, before its title list of place `run` in the order
/// they ran (`usize::MAX`: behind the last): its lists of the layer's own
/// that ran before it ([`layers_sent`]), each as [`landed`] lands a list.
/// `sent`: the flight's [`sent_at`].
pub(crate) fn layers_landed(layers: &mut Vec<Layer>, run: usize, sent: Sending) {
    if layers.is_empty() {
        return;
    }
    let n = layers.iter().take_while(|l| l.at.unwrap_or(0) <= run).count();
    let done: Vec<Layer> = layers.drain(..n).collect();
    for layer in &done {
        landed_on(layer.queue, &layer.zones, if layer.ahead { layer.sent } else { sent });
    }
    SPARE.lock().unwrap_or_else(|e| e.into_inner()).extend(done);
}

/// A host queue's row in the profiler, and when the profiler was last told
/// what the queue's clock reads.
struct Row {
    row: larp_tracy::CardRow,
    synced: Mutex<std::time::Instant>,
}

/// Host queue `queue`'s row, made at its first use; the profiler is told
/// the clock's reading again every second.
fn row(queue: usize) -> Option<&'static larp_tracy::CardRow> {
    static ROWS: [OnceLock<Option<Row>>; 2] = [const { OnceLock::new() }; 2];
    let host = crate::host::host()?;
    let row = ROWS[queue]
        .get_or_init(|| {
            let made = host.queue_clock(queue).and_then(|(now, hz)| {
                let name = ["card: graphics queue", "card: compute queue"][queue];
                larp_tracy::CardRow::new(name, now as i64, (1e9 / hz.max(1) as f64) as f32)
            });
            if made.is_none() {
                tracing::warn!(queue, "card time zones: none for this queue; its clock could not be read against ours");
            }
            made.map(|row| Row { row, synced: Mutex::new(std::time::Instant::now()) })
        })
        .as_ref()?;
    let mut synced = row.synced.lock().unwrap_or_else(|e| e.into_inner());
    if synced.elapsed().as_secs() >= 1
        && let Some((now, _)) = host.queue_clock(queue)
    {
        row.row.sync(now as i64);
        *synced = std::time::Instant::now();
    }
    Some(&row.row)
}

/// After the card ran `list` on host queue `queue`, lists in the order it
/// ran them: the list's zones, to the profiler. `sent`: how the list's
/// submission was sent ([`sent_at`]).
pub(crate) fn landed(queue: usize, list: &HostList, sent: Sending) {
    if !on() {
        return;
    }
    landed_on(queue, &list.zones, sent);
}

/// TENSOR: the first `all` values of a list's heaps, one behind the other: `room` of each and what is left of the
/// one numbered `last`, which holds the values behind the marks too. `read(heap, n)`: the first `n` of one.
fn joined<'a, T: Clone>(all: usize, room: usize, last: usize, read: impl Fn(usize, usize) -> &'a [T]) -> Cow<'a, [T]> {
    if last == 0 {
        return Cow::Borrowed(read(0, all));
    }
    let mut out = Vec::with_capacity(all);
    for heap in 0..last {
        out.extend_from_slice(read(heap, room));
    }
    out.extend_from_slice(read(last, all - last * room));
    Cow::Owned(out)
}

/// TENSOR: the timestamps of a list's marks `m`, the close's and a measured read-back's behind them.
///
/// # Safety
/// The list was closed with marks, and the card is through with it.
unsafe fn taken(m: &Marks) -> Cow<'_, [u64]> {
    let room = m.stamps[0].room();
    let (last, _) = last_of(m.marks.len(), room);
    // SAFETY: the mapped buffers the list's run copied `closed` timestamps into; the run is over.
    joined(m.closed + usize::from(m.probed), room, last, |heap, n| unsafe { std::slice::from_raw_parts(m.stamps[heap].at, n) })
}

/// [`landed`] for a list whose marks are `zones`.
fn landed_on(queue: usize, zones: &OnList, sent: Sending) {
    let m = zones.marks();
    if m.stamps.is_empty() || m.marks.is_empty() || m.closed != m.marks.len() + 1 {
        return;
    }
    // SAFETY: a closed list's, and the run is over.
    let t = unsafe { taken(&m) };
    let t = &t[..];
    if times() && !settles() {
        let (room, last) = (m.stamps[0].room(), last_of(m.marks.len(), m.stamps[0].room()).0);
        let counted = m.stamps[..=last].iter().map(|s| s.counts.as_ref().map(|c| c.at)).collect::<Option<Vec<_>>>();
        // SAFETY: as in `taken`, for the counts the close copied out, one for each mark.
        let counted = counted.map(|at| joined(m.marks.len(), room, last, |heap, n| unsafe { std::slice::from_raw_parts(at[heap], n) }));
        sum(queue, &m.marks, t, counted.as_deref().unwrap_or_default());
        timeline(queue, &m.marks, t, sent);
        track(queue, &m.marks, t);
        // The list's end: its close, or behind the read-back a close that
        // measured it took first, so that the time to the next list holds
        // one read-back as any list's does.
        let mut end = t[m.closed - 1];
        if m.probed {
            READ_BACKS[queue].lock().unwrap_or_else(|e| e.into_inner()).add(t[m.closed].saturating_sub(end));
            end = end.max(t[m.closed]);
        }
        SPANS[queue].lock().unwrap_or_else(|e| e.into_inner()).spans.push(Span {
            start: t[0],
            end,
            sent,
            last: m.marks[m.marks.len() - 1].name.clone(),
        });
    }
    if !larp_tracy::ON || !larp_tracy::connected() {
        return;
    }
    let Some(row) = row(queue) else {
        return;
    };
    let same = |a: Option<&str>, b: Option<&str>| a.map(str::as_ptr) == b.map(str::as_ptr);
    let mut i = 0;
    while i < m.marks.len() {
        let scope = m.marks[i].scope;
        let end = (i + 1..m.marks.len()).find(|&j| !same(m.marks[j].scope, scope)).unwrap_or(m.marks.len());
        if let Some(scope) = scope {
            row.begin(scope, t[i] as i64);
        }
        for k in i..end {
            row.begin(&m.marks[k].name, t[k] as i64);
            row.end(t[k + 1] as i64);
        }
        if scope.is_some() {
            row.end(t[end] as i64);
        }
        i = end;
    }
}

/// What the card's time by what ran holds of one kind of work on one queue
/// since the last report: its stretches, their ticks, the longest one's.
#[derive(Default, Clone, Copy)]
struct Sum {
    stretches: u64,
    ticks: u64,
    longest: u64,
    /// Draws and dispatches in the stretches ([`Mark::draws`]).
    draws: u64,
    /// TENSOR: what the card counted in them ([`COUNTED`]).
    counts: [u64; 6],
}

/// TENSOR: where every report goes whole (`LARP_CARD_TIMES_DIR`, a folder), since the log has the
/// heaviest forty kinds only: `kinds-N.tsv`, all kinds of work, and `timeline-N.tsv`, the
/// first [`TIMELINE_MOST`] stretches landed since the report before, in the order the card ran
/// them. The last few reports stay.
fn dump_dir() -> Option<&'static std::path::Path> {
    static DIR: OnceLock<Option<std::path::PathBuf>> = OnceLock::new();
    DIR.get_or_init(|| std::env::var_os("LARP_CARD_TIMES_DIR").map(std::path::PathBuf::from)).as_deref()
}

/// TENSOR: [`dump_dir`], for what else the bench has written there (`crate::waits`).
pub(crate) fn folder() -> Option<&'static std::path::Path> {
    dump_dir()
}

/// Reports kept in [`dump_dir`].
const DUMPS_KEPT: u64 = 4;

/// Stretches a report's timeline holds: a few frames of a heavy scene.
const TIMELINE_MOST: usize = 16_000;

/// One stretch of the timeline ([`dump_dir`]).
struct Stretch {
    queue: usize,
    start: u64,
    end: u64,
    submission: u64,
    draws: u32,
    scope: Option<&'static str>,
    name: Cow<'static, str>,
}

static TIMELINE: Mutex<Vec<Stretch>> = Mutex::new(Vec::new());

/// Notes a landed list's stretches for the timeline.
fn timeline(queue: usize, marks: &[Mark], t: &[u64], sent: Sending) {
    if dump_dir().is_none() || by_levers() {
        return;
    }
    let mut line = TIMELINE.lock().unwrap_or_else(|e| e.into_inner());
    if line.len() >= TIMELINE_MOST {
        return;
    }
    line.extend(marks.iter().enumerate().map(|(k, mark)| Stretch {
        queue,
        start: t[k],
        end: t[k + 1],
        submission: sent.submission,
        draws: mark.draws,
        scope: mark.scope,
        name: mark.name.clone(),
    }));
}

/// TENSOR: every stretch the card ran, all frames, to `track.tsv` of [`dump_dir`]
/// (`LARP_CARD_TRACK=1`), while `track.on` stands beside it (looked for once a second). A line `n <id> <scope> <name>` names a kind of work at its
/// first use, `<queue> <id> <start> <end>` is a stretch in ticks of the queue's clock, and
/// `c <queue> <card> <ours> <hz>`, once a second, is one moment on that clock and on the
/// CPU's (`QueryPerformanceCounter`). What the bus carried in a sample of 20 ms can then
/// be laid against what ran in it.
#[derive(Default)]
struct Track {
    ids: std::collections::HashMap<(usize, String), u32>,
    text: String,
    file: Option<std::fs::File>,
    synced: [Option<std::time::Instant>; 2],
    on: bool,
}

fn track(queue: usize, marks: &[Mark], t: &[u64]) {
    use std::fmt::Write as _;
    use std::io::Write as _;
    static TRACK: OnceLock<Option<Mutex<Track>>> = OnceLock::new();
    let Some(track) = TRACK.get_or_init(|| {
        let dir = dump_dir().filter(|_| std::env::var("LARP_CARD_TRACK").is_ok_and(|v| v.trim() == "1"))?;
        let _ = std::fs::create_dir_all(dir);
        let file = std::fs::File::create(dir.join("track.tsv")).ok();
        Some(Mutex::new(Track { file, ..Track::default() }))
    }) else {
        return;
    };
    let mut track = track.lock().unwrap_or_else(|e| e.into_inner());
    let Track { ids, text, file, synced, on } = &mut *track;
    if synced[queue].is_none_or(|at| at.elapsed().as_secs() >= 1) {
        synced[queue] = Some(std::time::Instant::now());
        *on = dump_dir().is_some_and(|dir| dir.join("track.on").exists());
        if let Some((card, ours, hz)) = crate::host::host().filter(|_| *on).and_then(|h| h.queue_clocks(queue)) {
            let _ = writeln!(text, "c\t{queue}\t{card}\t{ours}\t{hz}");
        }
    }
    if !*on {
        // (What is left of the last stretch asked for.)
        if let Some(file) = file.as_mut().filter(|_| !text.is_empty()) {
            let _ = file.write_all(text.as_bytes());
        }
        text.clear();
        return;
    }
    let mut last: Option<(u32, u64, u64)> = None;
    for (k, mark) in marks.iter().enumerate() {
        let scope = mark.scope.unwrap_or("");
        let key = (scope.as_ptr() as usize, mark.name.as_ref().to_owned());
        let next = ids.len() as u32;
        let id = *ids.entry(key).or_insert_with(|| {
            let _ = writeln!(text, "n\t{next}\t{scope}\t{}", mark.name);
            next
        });
        match &mut last {
            Some((was, _, end)) if *was == id => *end = t[k + 1],
            _ => {
                if let Some((id, start, end)) = last {
                    let _ = writeln!(text, "{queue}\t{id}\t{start}\t{end}");
                }
                last = Some((id, t[k], t[k + 1]));
            }
        }
    }
    if let Some((id, start, end)) = last {
        let _ = writeln!(text, "{queue}\t{id}\t{start}\t{end}");
    }
    if text.len() > 1 << 19 {
        if let Some(file) = file {
            let _ = file.write_all(text.as_bytes());
        }
        text.clear();
    }
}

/// Writes a report's `kinds` (ms a frame, stretches a frame, draws a frame, longest stretch, name)
/// and the timeline to [`dump_dir`], on a thread of its own: the caller is presenting a frame.
fn dump(
    dir: &'static std::path::Path,
    frames: f64,
    hz: [Option<u64>; 2],
    kinds: Vec<(f64, f64, f64, f64, String)>,
    counts: Vec<(f64, [u64; 6], String)>,
    under: String,
) {
    static REPORTS: AtomicU64 = AtomicU64::new(0);
    let n = REPORTS.fetch_add(1, Ordering::Relaxed);
    let mut line = std::mem::take(&mut *TIMELINE.lock().unwrap_or_else(|e| e.into_inner()));
    std::thread::spawn(move || {
        use std::fmt::Write;
        let _ = std::fs::create_dir_all(dir);
        let mut text = format!("# frames {frames:.0} levers {under}\nms\tstretches\tdraws\tlongest\tname\n");
        for (ms, stretches, draws, longest, name) in &kinds {
            let _ = writeln!(text, "{ms:.4}\t{stretches:.2}\t{draws:.2}\t{longest:.4}\t{name}");
        }
        let _ = std::fs::write(dir.join(format!("kinds-{n:04}.tsv")), text);
        if !counts.is_empty() {
            let mut text = format!("# a frame, over {frames:.0}\nms\t{}\tname\n", COUNTED.join("\t"));
            for (ms, counts, name) in &counts {
                let _ = write!(text, "{ms:.4}");
                for n in counts {
                    let _ = write!(text, "\t{:.0}", *n as f64 / frames);
                }
                let _ = writeln!(text, "\t{name}");
            }
            let _ = std::fs::write(dir.join(format!("counts-{n:04}.tsv")), text);
        }
        line.sort_by_key(|s| (s.queue, s.start));
        let mut text = String::from("queue\tstart_ms\tms\tdraws\tsubmission\tscope\tname\n");
        for queue in 0..2 {
            let Some(hz) = hz[queue] else { continue };
            let ms = |ticks: u64| ticks as f64 * 1e3 / hz as f64;
            let first = line.iter().find(|s| s.queue == queue).map_or(0, |s| s.start);
            for s in line.iter().filter(|s| s.queue == queue) {
                let _ = writeln!(
                    text,
                    "{queue}\t{:.4}\t{:.4}\t{}\t{}\t{}\t{}",
                    ms(s.start - first),
                    ms(s.end.saturating_sub(s.start)),
                    s.draws,
                    s.submission,
                    s.scope.unwrap_or(""),
                    s.name
                );
            }
        }
        let _ = std::fs::write(dir.join(format!("timeline-{n:04}.tsv")), text);
        let kept = if by_levers() { 100 * DUMPS_KEPT } else { DUMPS_KEPT };
        if n >= kept {
            for kind in ["kinds", "timeline", "counts"] {
                let _ = std::fs::remove_file(dir.join(format!("{kind}-{:04}.tsv", n - kept)));
            }
        }
    });
}

/// [`Sum`]s by mark name, per host queue.
static SUMS: [Mutex<Option<std::collections::HashMap<String, Sum>>>; 2] = [const { Mutex::new(None) }; 2];

/// Adds a landed list's stretches to the sums of `queue`; `counts`: what the card counted in each, or nothing.
fn sum(queue: usize, marks: &[Mark], t: &[u64], counts: &[D3D12_QUERY_DATA_PIPELINE_STATISTICS1]) {
    let mut sums = SUMS[queue].lock().unwrap_or_else(|e| e.into_inner());
    let sums = sums.get_or_insert_with(Default::default);
    for (k, mark) in marks.iter().enumerate() {
        let ticks = t[k + 1].saturating_sub(t[k]);
        let s = match sums.get_mut(mark.name.as_ref()) {
            Some(s) => s,
            None => sums.entry(mark.name.as_ref().to_owned()).or_default(),
        };
        s.stretches += 1;
        s.ticks += ticks;
        s.longest = s.longest.max(ticks);
        s.draws += u64::from(mark.draws);
        if let Some(c) = counts.get(k) {
            for (sum, n) in s.counts.iter_mut().zip(counted(c)) {
                *sum = sum.wrapping_add(n);
            }
        }
    }
}

/// The name of the time on a queue between its lists ([`between`]).
const BETWEEN: &str = "between lists";

/// A list landed on a host queue: its first and last timestamp, how it was
/// sent, and the name of its last mark.
struct Span {
    start: u64,
    end: u64,
    sent: Sending,
    last: Cow<'static, str>,
}

/// A host queue's lists landed since the last report, and of those before
/// the one that reached furthest: its last timestamp, its last mark and
/// its submission.
struct Spans {
    spans: Vec<Span>,
    reach: u64,
    last: Cow<'static, str>,
    submission: u64,
}

/// [`Spans`] per host queue.
static SPANS: [Mutex<Spans>; 2] =
    [const { Mutex::new(Spans { spans: Vec::new(), reach: 0, last: Cow::Borrowed(""), submission: 0 }) }; 2];

/// The time on a host queue that no landed list's timestamps cover
/// ([`between`]).
#[derive(Default)]
struct Gaps {
    all: Sum,
    /// Between two lists of one submission.
    inside: Sum,
    /// Before a submission's first list, until the submission was sent:
    /// the queue had nothing to run.
    unsent: Sum,
    /// Before a submission's first list, from when it was sent; and by the
    /// waits put on the queue ahead of the submission (`WAIT_` bits).
    sent: Sum,
    sent_behind: [Sum; 8],
    /// Of `sent_behind`, the stretches before a submission sent less than
    /// [`SENT_LATE_MS`] before the list ahead of it ended, or after: what
    /// the queue was told to wait for may still have been running.
    sent_late: [Sum; 8],
    /// By the same waits: how long a submission had been sent when the
    /// list ahead of it ended, of those sent before that.
    sent_lead: [Sum; 8],
    /// Before a submission's first list, when it was sent not read.
    unknown: Sum,
    /// `inside` and `sent`, by the last kind of work before the stretch.
    after: std::collections::HashMap<String, Sum>,
}

impl Sum {
    const NONE: Self = Self { stretches: 0, ticks: 0, longest: 0, draws: 0, counts: [0; 6] };

    fn add(&mut self, ticks: u64) {
        if ticks > 0 {
            self.stretches += 1;
            self.ticks += ticks;
            self.longest = self.longest.max(ticks);
        }
    }
}

/// A submission sent less than this before the list ahead of it ended is
/// counted apart ([`Gaps`]): the copies and the other queue's work it was
/// put behind are sent just ahead of it, and take about this long or less.
const SENT_LATE_MS: u64 = 1;

/// The time on host queue `queue` since the last report that no landed
/// list's timestamps cover: each stretch from the end of one list to the
/// start of the next, in the order of their timestamps, by how the next
/// came to the queue ([`Gaps`]). The clock at a send is read on the
/// sending thread before the call that sends, so what the host's own
/// queueing of the call takes counts as time the queue had the list.
/// `late`: [`SENT_LATE_MS`] in the queue's ticks.
fn between(queue: usize, late: u64) -> Gaps {
    let mut spans = SPANS[queue].lock().unwrap_or_else(|e| e.into_inner());
    let mut landed = std::mem::take(&mut spans.spans);
    landed.sort_unstable_by_key(|s| s.start);
    let mut gaps = Gaps::default();
    for s in landed {
        if spans.reach != 0 && s.start > spans.reach {
            let gap = s.start - spans.reach;
            gaps.all.add(gap);
            let had = if s.sent.submission != 0 && s.sent.submission == spans.submission {
                gaps.inside.add(gap);
                gap
            } else if s.sent.clock == 0 {
                gaps.unknown.add(gap);
                0
            } else {
                let cut = s.sent.clock.clamp(spans.reach, s.start);
                gaps.unsent.add(cut - spans.reach);
                gaps.sent.add(s.start - cut);
                let behind = usize::from(s.sent.behind & 7);
                gaps.sent_behind[behind].add(s.start - cut);
                let lead = spans.reach.saturating_sub(s.sent.clock);
                gaps.sent_lead[behind].add(lead);
                if lead < late {
                    gaps.sent_late[behind].add(s.start - cut);
                }
                s.start - cut
            };
            if had > 0 {
                match gaps.after.get_mut(spans.last.as_ref()) {
                    Some(sum) => sum.add(had),
                    None => gaps.after.entry(spans.last.as_ref().to_owned()).or_default().add(had),
                }
            }
        }
        if s.end >= spans.reach {
            (spans.reach, spans.last, spans.submission) = (s.end, s.last, s.sent.submission);
        }
    }
    gaps
}

/// With `LARP_CARD_TIMES`, behind the frame line: the card's time since
/// the last report by what ran, over the frames presented since. Per queue the sum of all
/// stretches a frame and the marks full lists did not take; then the
/// heaviest forty kinds of both queues with their milliseconds a frame,
/// stretches a frame and longest stretch, the time between lists
/// ([`between`]) among them but not in the queue's sum (all of it, its
/// parts, what the lists' read-backs took by those measured, and on the
/// graphics queue the three heaviest kinds of work that the time a list
/// was the queue's and not begun followed); then the draws
/// summed over all pipelines by the program of their last stage, the
/// heaviest thirty.
pub(crate) fn report() {
    if times() && !by_levers() {
        report_of("");
    }
}

/// [`report`], of what ran under the levers' text `under`.
fn report_of(under: &str) {
    let frames = FRAMES.swap(0, Ordering::Relaxed).max(1) as f64;
    let mut all: Vec<(f64, f64, f64, String)> = Vec::new();
    // TENSOR: all kinds with their draws, for the folder ([`dump_dir`]).
    let mut kinds: Vec<(f64, f64, f64, f64, String)> = Vec::new();
    let mut counts: Vec<(f64, [u64; 6], String)> = Vec::new();
    let mut clocks: [Option<u64>; 2] = [None; 2];
    let mut queues = [(0.0, 0); 2];
    // The draws again by the program of their last stage: one pixel
    // program is in many pipelines, each too light for the forty.
    let mut last_stage: std::collections::HashMap<String, f64> = Default::default();
    // Per queue, by the waits put on it: how its submissions stood.
    let mut stood: Vec<String> = Vec::new();
    for queue in 0..2 {
        let hz = crate::host::host().and_then(|h| h.queue_clock(queue)).map(|(_, hz)| hz).filter(|&hz| hz != 0);
        clocks[queue] = hz;
        let gaps = between(queue, hz.map_or(0, |hz| hz * SENT_LATE_MS / 1000));
        let Some(sums) = SUMS[queue].lock().unwrap_or_else(|e| e.into_inner()).take() else {
            continue;
        };
        let Some(hz) = hz else {
            continue;
        };
        let ms = |ticks: u64| ticks as f64 * 1e3 / hz as f64;
        queues[queue] = (sums.values().map(|s| ms(s.ticks)).sum::<f64>() / frames, sums.len());
        let tag = ["", " (compute queue)"][queue];
        for (name, s) in &sums {
            if let Some(programs) = name.strip_prefix(DRAWS) {
                let last = programs.rsplit(" + ").next().unwrap_or(programs);
                *last_stage.entry(last.to_owned()).or_default() += ms(s.ticks) / frames;
            }
        }
        if dump_dir().is_some() {
            let counting = sums.iter().filter(|(_, s)| s.counts != [0; 6]);
            counts.extend(counting.map(|(name, s)| (ms(s.ticks) / frames, s.counts, format!("{name}{tag}"))));
            kinds.extend(sums.iter().map(|(name, s)| {
                (ms(s.ticks) / frames, s.stretches as f64 / frames, s.draws as f64 / frames, ms(s.longest), format!("{name}{tag}"))
            }));
        }
        all.extend(
            sums.into_iter()
                .map(|(name, s)| (ms(s.ticks) / frames, s.stretches as f64 / frames, ms(s.longest), format!("{name}{tag}"))),
        );
        let mut gap = |s: Sum, name: String| {
            if s.stretches > 0 {
                all.push((ms(s.ticks) / frames, s.stretches as f64 / frames, ms(s.longest), name));
            }
        };
        gap(gaps.all, format!("{BETWEEN}{tag}"));
        gap(gaps.inside, format!("{BETWEEN}: lists of one submission{tag}"));
        gap(gaps.unsent, format!("{BETWEEN}: a submission not yet sent{tag}"));
        gap(gaps.sent, format!("{BETWEEN}: a submission sent and not begun{tag}"));
        for (behind, s) in gaps.sent_behind.into_iter().enumerate() {
            if s.stretches > 0 {
                let (late, lead) = (gaps.sent_late[behind], gaps.sent_lead[behind]);
                stood.push(format!(
                    "{}{tag} {:.3} ms in {:.1} stretches, of them {:.3} ms in {:.1} before a submission sent under \
                     {SENT_LATE_MS} ms before the list ahead of it ended or after; {:.1} were sent before that, by {:.2} \
                     ms on average and {:.2} at most",
                    behind_name(behind as u8),
                    ms(s.ticks) / frames,
                    s.stretches as f64 / frames,
                    ms(late.ticks) / frames,
                    late.stretches as f64 / frames,
                    lead.stretches as f64 / frames,
                    ms(lead.ticks) / lead.stretches.max(1) as f64,
                    ms(lead.longest),
                ));
            }
            gap(s, format!("{BETWEEN}: a submission sent and not begun, {}{tag}", behind_name(behind as u8)));
        }
        gap(gaps.unknown, format!("{BETWEEN}: when a submission was sent not read{tag}"));
        // What the read-backs of all the lists took, by those measured.
        let mut read = std::mem::take(&mut *READ_BACKS[queue].lock().unwrap_or_else(|e| e.into_inner()));
        (read.ticks, read.stretches) = (read.ticks * PROBE_EVERY, read.stretches * PROBE_EVERY);
        gap(read, format!("{BETWEEN}: the lists' read-backs of their timestamps, by one in {PROBE_EVERY} measured{tag}"));
        if queue == crate::queues::GRAPHICS {
            let mut after: Vec<(String, Sum)> = gaps.after.into_iter().collect();
            after.sort_by_key(|(_, s)| std::cmp::Reverse(s.ticks));
            for (name, s) in after.into_iter().take(3) {
                gap(s, format!("{BETWEEN}: a list the queue had and not begun, after {name}"));
            }
        }
    }
    all.sort_by(|a, b| b.0.total_cmp(&a.0));
    if let Some(dir) = dump_dir() {
        kinds.extend(
            all.iter()
                .filter(|(_, _, _, name)| name.starts_with(BETWEEN))
                .map(|(ms, n, longest, name)| (*ms, *n, 0.0, *longest, name.clone())),
        );
        kinds.sort_by(|a, b| b.0.total_cmp(&a.0));
        counts.sort_by(|a, b| b.0.total_cmp(&a.0));
        dump(dir, frames, clocks, kinds, counts, under.to_owned());
    }
    if by_levers() {
        return;
    }
    let heaviest: Vec<String> =
        all.iter().take(40).map(|(ms, n, longest, name)| format!("{name} {ms:.3} ({n:.1}, {longest:.3})")).collect();
    let mut last_stage: Vec<(String, f64)> = last_stage.into_iter().collect();
    last_stage.sort_by(|a, b| b.1.total_cmp(&a.1));
    let draws: Vec<String> = last_stage.iter().take(30).map(|(name, ms)| format!("{name} {ms:.3}")).collect();
    tracing::info!(
        "the card's time by what ran (LARP_CARD_TIMES), per frame over {frames:.0} frames: graphics queue {:.2} ms in {} kinds, compute \
         queue {:.2} ms in {} kinds, {:.1} marks not taken (list full); the heaviest as ms a frame (stretches a \
         frame, the longest stretch in ms): {}; the draws of all pipelines by their last stage's program (the pixel \
         program where there is one), the heaviest thirty of {} as ms a frame: {}",
        queues[0].0,
        queues[0].1,
        queues[1].0,
        queues[1].1,
        FULL.swap(0, Ordering::Relaxed) as f64 / frames,
        heaviest.join("; "),
        last_stage.len(),
        draws.join("; ")
    );
    crate::framewaits::report(frames);
    crate::tablefill::report(frames);
    crate::descriptor::stage::ways::report(frames);
    if !stood.is_empty() {
        tracing::info!(
            "the time submissions stood sent and not begun (LARP_CARD_TIMES), per frame over {frames:.0} frames, by the \
             waits put on their queue ahead of them: {}",
            stood.join("; ")
        );
    }
}

/// What the name of a graphics pipeline's work starts with ([`pipeline`];
/// [`report`] finds the draws by it).
const DRAWS: &str = "draws: ";

/// What a pipeline's work goes under: its programs, each by [`program`]
/// and joined by " + ". Made once per pipeline and kept.
pub(crate) fn pipeline(p: &crate::pipeline::host::HostPipeline) -> Cow<'static, str> {
    Cow::Borrowed(p.card_name.get_or_init(|| {
        let programs: Vec<Cow<'static, str>> = p.stages.iter().map(|s| program(s.shader.stage, &s.shader.hash)).collect();
        let text = match (p.compute, programs.is_empty()) {
            (true, true) => "dispatches".to_owned(),
            (true, false) => programs.join(" + "),
            (false, true) => "draws".to_owned(),
            (false, false) => format!("{DRAWS}{}", programs.join(" + ")),
        };
        Box::leak(text.into_boxed_str())
    }))
}

/// A program's name in a mark: the name the names file gives its hash
/// (`LARP_SHADER_NAMES`: a file of lines `hash<TAB>name`, read once),
/// else its stage and hash. With the sums on, the stage and hash follow a
/// name: the sums are read to find a program by.
/// AURA: the title's own name of each program seen (`CS_<name>_<hash>_Wrapped`, as its container
/// holds it), by hash, kept only with the sums on ([`times`]): the report then names every program
/// without a `LARP_SHADER_NAMES` file.
static SEEN_NAMES: std::sync::LazyLock<Mutex<std::collections::HashMap<String, String>>> =
    std::sync::LazyLock::new(Default::default);

/// Notes the title's name of the program `hash` from its `container` ([`SEEN_NAMES`]).
pub(crate) fn note_name(hash: &str, container: &[u8]) {
    if !times() {
        return;
    }
    const END: &[u8] = b"_Wrapped";
    let Some(end) = container.windows(END.len()).position(|w| w == END).map(|at| at + END.len()) else {
        return;
    };
    let start = container[..end]
        .iter()
        .rposition(|b| !(b.is_ascii_alphanumeric() || *b == b'_'))
        .map_or(0, |i| i + 1);
    if let Ok(name) = std::str::from_utf8(&container[start..end]) {
        SEEN_NAMES.lock().unwrap_or_else(|e| e.into_inner()).insert(hash.to_owned(), name.to_owned());
    }
}

pub(crate) fn program(stage: &str, hash: &str) -> Cow<'static, str> {
    static NAMES: OnceLock<std::collections::HashMap<String, String>> = OnceLock::new();
    let names = NAMES.get_or_init(|| {
        let text = std::env::var_os("LARP_SHADER_NAMES").and_then(|path| std::fs::read_to_string(path).ok());
        text.iter()
            .flat_map(|t| t.lines())
            .filter_map(|line| {
                let mut columns = line.split('\t');
                let (hash, name) = (columns.next()?, columns.next()?);
                (!name.is_empty()).then(|| (hash.to_owned(), name.to_owned()))
            })
            .collect()
    });
    let seen = (times() && !names.contains_key(hash))
        .then(|| SEEN_NAMES.lock().unwrap_or_else(|e| e.into_inner()).get(hash).cloned())
        .flatten();
    if let Some(name) = seen {
        return Cow::Owned(format!("{name} [{stage} {hash}]"));
    }
    match names.get(hash) {
        Some(name) if times() => Cow::Owned(format!("{name} [{stage} {hash}]")),
        Some(name) => Cow::Owned(name.clone()),
        None => Cow::Owned(format!("{stage} {hash}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn marks_go_on_in_the_next_heap_and_the_close_stays_behind_the_last() {
        for room in [1, 3, 254, 4095] {
            for marks in [1, 2, 3, 4, 253, 254, 255, 508, 509, 4095] {
                let (last, held) = last_of(marks, room);
                assert_eq!(place(marks - 1, room), (last, held - 1), "{marks} marks, {room} a heap");
                assert!((1..=room).contains(&held), "the close and a measured read-back have room behind them");
                // Read back they are one row again: the marks, the close's and the measured read-back's.
                let heaps: Vec<Vec<usize>> = (0..=last)
                    .map(|heap| (0..room + 2).map(|slot| if slot < room || heap == last { heap * room + slot } else { usize::MAX }).collect())
                    .collect();
                for more in [1, 2] {
                    let t = joined(marks + more, room, last, |heap, n| &heaps[heap][..n]);
                    assert!(t.iter().copied().eq(0..marks + more), "{marks} marks, {room} a heap, {more} behind them");
                }
            }
        }
    }

    /// Timestamps of 1, 254, 255 and 700 marks come back whole and in their order, from as many heaps as they need.
    #[test]
    #[ignore = "requires a D3D12 device and LARP_CARD_TIMES=1"]
    fn the_card_writes_the_marks_of_several_heaps_in_a_row() {
        use windows::Win32::Graphics::Direct3D12::*;
        assert!(times(), "LARP_CARD_TIMES=1");
        let host = crate::host::host().unwrap();
        let zones = OnList::default();
        let mut probed = 0;
        for round in 0..40 {
            let marks = [1, 254, 255, 700][round % 4];
            zones.reset();
            // SAFETY: objects of this test's, which waits for the card before it reads.
            unsafe {
                let fence: ID3D12Fence = host.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                let allocator: ID3D12CommandAllocator = host.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
                let list: ID3D12GraphicsCommandList =
                    host.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None).unwrap();
                for mark in 0..marks {
                    marked(&list, &zones, mark + 1, None, Cow::Borrowed("a mark"));
                }
                close_on(&list, &zones);
                list.Close().unwrap();
                let queue = host.graphics_queue();
                queue.ExecuteCommandLists(&[Some(list.cast().unwrap())]);
                queue.Signal(&fence, 1).unwrap();
                while fence.GetCompletedValue() < 1 {
                    host.device.GetDeviceRemovedReason().unwrap();
                    std::thread::yield_now();
                }
                let m = zones.marks();
                let t = taken(&m);
                probed += usize::from(m.probed);
                assert_eq!(t.len(), marks as usize + 1 + usize::from(m.probed));
                assert!(t[0] != 0 && t.windows(2).all(|w| w[0] <= w[1]), "round {round}: {marks} marks out of their order");
            }
        }
        assert_eq!((zones.marks().stamps.len(), probed), (3, 5));
    }

    #[test]
    fn a_heap_is_small_unless_asked_otherwise() {
        assert_eq!([None, Some(""), Some("x"), Some("0"), Some(" 4095 "), Some("9999")].map(room_of), [254, 254, 254, 1, 4095, 4095]);
    }
}
