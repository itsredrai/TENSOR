//! Host textures for the textures the title places, cut from heaps that
//! stay.
//!
//! A committed texture is an allocation of the graphics kernel's on
//! Microsoft's runtime, and the title places textures by the thousand a
//! second while it streams: a capture of a drive had 171,774 of them in
//! 150 s at 0.31 ms each on the title's render thread, 72% of the time of
//! its long frames. A texture placed in a heap that
//! is there already asks the kernel for nothing.
//!
//! The heaps and their pieces are D3D12 Memory Allocator's (`d3d12ma/`,
//! built by `build.rs`). The shim keeps separate pools by size and use,
//! and takes a piece back when the host destroys the texture placed in it
//! (the piece is the texture's private data).
//!
//! Whether a heap may be made for a texture is the budget's word
//! (`crate::cardmem::may_grow`): while the card's use with one more heap is
//! at or under the target, it may; from there a texture takes free space of
//! the heaps there are, which `crate::mips` holds free by dropping kept
//! textures. A texture that finds no room there has a heap made all the
//! same, counted: it is one the title shows. A texture larger than a heap
//! has a heap of its own, counted.
//!
//! A texture that takes 128 KiB or less at the default 64 KiB is placed
//! on 4 KiB instead where the host allows it and it then takes less
//! (`d3d12ma/shim.cpp` `on_4k`): the title streams tens of thousands of
//! textures smaller than 64 KiB, and at the default each takes that. They
//! have heaps of their own, so that their coming and going leaves the
//! larger textures' heaps whole spaces.
//! Counted with the budget's line (`crate::cardmem`).
//!
//! TENSOR: on a small card a texture past the card's room
//! (`crate::cardmem::streamed_room`) is placed in a heap of the PC's memory
//! instead, which the card reads over the bus; it moves between the two as
//! the room changes ([`MoveTo`], `crate::mips` `compact`).
//!
//! The layer lets a texture go only once the submissions that name
//! it have finished, so a piece is not taken again while the card may use
//! it. A piece holds what the texture before it held: the levels a
//! placement shows are uploaded before they are read
//! (`crate::texevents`).

use std::ffi::c_void;
use std::sync::OnceLock;

use windows::Win32::Graphics::Direct3D12::{D3D12_RESIDENCY_PRIORITY, D3D12_RESOURCE_DESC, D3D12_RESOURCE_STATES, ID3D12Resource};
use windows::Win32::Graphics::Dxgi::{CreateDXGIFactory2, DXGI_CREATE_FACTORY_FLAGS, IDXGIAdapter, IDXGIFactory4};
use windows::core::{HRESULT, Interface};

unsafe extern "C" {
    fn larp_d3d12ma_create(
        device: *mut c_void,
        adapter: *mut c_void,
        block: u64,
        flags: u32,
        small_share: u64,
        heaps: *mut *mut c_void,
    ) -> HRESULT;
    fn larp_d3d12ma_texture(
        heaps: *mut c_void,
        device: *mut c_void,
        desc: *const D3D12_RESOURCE_DESC,
        state: i32,
        grow: i32,
        room: u64,
        texture: *mut *mut c_void,
        bytes: *mut u64,
        how: *mut u32,
        saved: *mut u64,
    ) -> HRESULT;
    fn larp_d3d12ma_bytes(heaps: *mut c_void, all: *mut u64, taken: *mut u64);
    // TENSOR: the heaps in the PC's memory, and those of any pools.
    fn larp_d3d12ma_pc_bytes(heaps: *mut c_void, all: *mut u64, taken: *mut u64);
    fn larp_d3d12ma_heaps(heaps: *mut c_void, pools: u32, list: *mut u64, cap: u64, count: *mut u64);
    fn larp_d3d12ma_blocks(heaps: *mut c_void, count: *mut u64, bytes: *mut u64);
    // TENSOR: the textures with a heap of their own to stay on the card.
    fn larp_d3d12ma_own(heaps: *mut c_void, count: *mut u64, bytes: *mut u64);
    fn larp_d3d12ma_own_heaps(heaps: *mut c_void, list: *mut u64, cap: u64, count: *mut u64);
    fn larp_d3d12ma_own_heap(texture: *mut c_void) -> *mut c_void;
    // LarpCity PR #5691: heap compaction.
    fn larp_d3d12ma_where(heaps: *mut c_void, texture: *mut c_void, heap: *mut u64, taken: *mut u64, size: *mut u64);
    fn larp_d3d12ma_sparse(heaps: *mut c_void, most: u64, sparse: *mut u64, cap: u64, count: *mut u64, free: *mut u64);
    // TENSOR: which heaps stay on the card (`crate::heapuse`).
    fn larp_d3d12ma_held(heaps: *mut c_void, list: *mut Held, cap: u64, count: *mut u64);
    fn larp_d3d12ma_holding(heaps: *mut c_void, under: u32, list: *mut Held, cap: u64, count: *mut u64);
    fn larp_d3d12ma_priority(heaps: *mut c_void, device: *mut c_void, heap: u64, priority: i32) -> HRESULT;
    // TENSOR: the heaps nothing more is placed in (`crate::pictures`).
    fn larp_d3d12ma_close(heaps: *mut c_void, list: *const u64, count: u64);
    // TENSOR: the heaps to empty on a card short of room.
    fn larp_d3d12ma_emptied(heaps: *mut c_void, list: *mut u64, cap: u64, count: *mut u64);
    fn larp_d3d12ma_relocate(
        heaps: *mut c_void,
        device: *mut c_void,
        old: *mut c_void,
        state: i32,
        to: i32,
        room: u64,
        texture: *mut *mut c_void,
        bytes: *mut u64,
    ) -> HRESULT;
    #[cfg(test)]
    fn larp_d3d12ma_info_key_equal(a: *const D3D12_RESOURCE_DESC, b: *const D3D12_RESOURCE_DESC) -> i32;
}

/// `larp_d3d12ma_create`'s flags (`d3d12ma/shim.cpp`).
const INFO_CACHE: u32 = 1;
const NARROW_SEARCH: u32 = 2;
const RESIDENCY: u32 = 4;
const LARGE_LAST: u32 = 8;
const GROW_UNLOCKED: u32 = 16;

/// Whether the device's answers for a description are kept, and a
/// texture's bytes taken from its placing.
fn info_cache() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    crate::perf_flags::env_bool(&ON, "LARP_TEXTURE_ALLOC_INFO_CACHE", "placed textures' allocation info asked once")
}

/// Whether the allocator's search of a heap looks only where a texture could fit.
fn narrow_search() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    crate::perf_flags::env_bool(&ON, "LARP_TEXHEAP_FAST_SEARCH", "placed textures' heap search narrowed")
}

/// TENSOR: whether a pool's heap is made with the pool's lock let go: on a card over its budget one takes the
/// system 5 to 48 ms, and only the threads that need it wait, not those the heaps there are have room for.
fn grow_unlocked() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    crate::perf_flags::env_bool(&ON, "LARP_TEXHEAP_GROW_UNLOCKED", "placed textures' heaps made outside the pool's lock")
}

/// Whether the heaps of streamed textures are at LOW residency priority, and those of placed targets
/// at HIGH: over its budget the system moves streamed textures to the PC's memory first, which a
/// frame samples a few megabytes of, and not the buffers and targets every draw goes through
/// (`crate::hostmem` `hot`).
pub(crate) fn residency() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    crate::perf_flags::env_bool(&ON, "LARP_RESIDENCY_STREAMED", "streamed textures' heaps moved out of the card's memory first")
}

/// TENSOR: whether of the heaps of streamed textures over 128 KiB those of the largest leave the card last
/// (`d3d12ma/shim.cpp` `priority_of`), where `LARP_LARGE_TEXTURES_LAST` says so.
fn large_last() -> bool {
    std::env::var("LARP_LARGE_TEXTURES_LAST").is_ok_and(|v| v.trim() == "1")
}

fn allocator_flags() -> u32 {
    u32::from(info_cache()) * INFO_CACHE
        | u32::from(narrow_search()) * NARROW_SEARCH
        | u32::from(residency()) * RESIDENCY
        | u32::from(large_last()) * LARGE_LAST
        | u32::from(grow_unlocked()) * GROW_UNLOCKED
}

// Larger blocks amortize driver heap creation across bursts of streaming.
// The two busiest non-target pools each use half of this size. Keep small
// blocks for constrained cards and respect the launcher's VRAM limit.
const BLOCK: u64 = 64 << 20;
const BLOCK_COMPACT: u64 = 32 << 20;
const BLOCK_STREAMING: u64 = 128 << 20;

fn select_block_size(override_mb: Option<&str>, figures: Option<crate::cardmem::Figures>) -> u64 {
    if let Some(raw) = override_mb
        && let Ok(mb) = raw.trim().parse::<u64>()
        && (8..=256).contains(&mb)
    {
        return mb << 20;
    }
    match figures {
        Some(f) if f.budget >= 6 << 30 && f.target().saturating_sub(f.used) >= 4 << 30 => {
            BLOCK_STREAMING
        }
        Some(_) => BLOCK_COMPACT,
        None => BLOCK,
    }
}

/// The heap size of the pools now: the allocator's base block
/// (`Allocator::block`), or the default before the first texture.
/// (`crate::mips` `compact` sizes the stranded space by it.)
pub(crate) fn block() -> u64 {
    ALLOCATOR.get().and_then(|a| a.as_ref()).map_or(BLOCK, |a| a.block)
}

/// The allocator and its pools (the shim's `Heaps`), kept for the run.
struct Allocator {
    raw: *mut c_void,
    block: u64,
}
// SAFETY: D3D12 Memory Allocator's allocator is made for use from any
// thread (its own locks).
unsafe impl Send for Allocator {}
// SAFETY: as above.
unsafe impl Sync for Allocator {}

static ALLOCATOR: OnceLock<Option<Allocator>> = OnceLock::new();

fn allocator(host: &crate::host::Host) -> Option<&'static Allocator> {
    if let Some(a) = ALLOCATOR.get() {
        return a.as_ref();
    }
    // Query budget before entering `OnceLock::get_or_init` to avoid any re-entrancy
    // through `cardmem::look() -> texheap::bytes()`.
    let override_mb = std::env::var("LARP_TEX_BLOCK_MB").ok();
    let block = select_block_size(override_mb.as_deref(), crate::cardmem::figures());
    ALLOCATOR
        .get_or_init(|| {
            // SAFETY: plain queries and object creation; the allocator
            // holds the device and the adapter it is given.
            let made = unsafe {
                (|| -> windows::core::Result<Allocator> {
                    let adapter: IDXGIAdapter = CreateDXGIFactory2::<IDXGIFactory4>(DXGI_CREATE_FACTORY_FLAGS(0))?
                        .EnumAdapterByLuid(host.device.GetAdapterLuid())?;
                    let mut allocator = std::ptr::null_mut();
                    let small = crate::cardmem::small_share();
                    larp_d3d12ma_create(host.device.as_raw(), adapter.as_raw(), block, allocator_flags(), small, &mut allocator).ok()?;
                    Ok(Allocator { raw: allocator, block })
                })()
            };
            match made {
                Ok(allocator) => {
                    tracing::info!(
                        "placed textures: host textures cut from D3D12 Memory Allocator's size-segregated pools \
                         (top block {} MiB)",
                        block >> 20
                    );
                    Some(allocator)
                }
                Err(e) => {
                    tracing::error!(error = %e, "placed textures: no allocator for their host textures: none is made");
                    None
                }
            }
        })
        .as_ref()
}

/// A host texture of `desc` (the host's layout) in `state`, placed in a
/// piece of a heap of the allocator's (module comment: whether one may be
/// made for it). `None`, said once, if the allocator or the host refuses
/// it.
#[track_caller]
pub(crate) fn texture(
    host: &crate::host::Host,
    desc: *const D3D12_RESOURCE_DESC,
    state: D3D12_RESOURCE_STATES,
) -> Option<(ID3D12Resource, u64)> {
    let allocator = allocator(host)?;
    let mut texture = std::ptr::null_mut();
    let (mut bytes, mut how, mut saved) = (0u64, 0u32, 0u64);
    let room = crate::cardmem::streamed_room();
    let grow = room.is_some() || crate::cardmem::may_grow(allocator.block) || crate::pictures::room_for_heaps();
    // SAFETY: the allocator and the device are live; `desc` is a whole
    // description the caller holds; the out pointers are ours.
    let made = unsafe {
        larp_d3d12ma_texture(
            allocator.raw,
            host.device.as_raw(),
            desc,
            state.0,
            grow.into(),
            room.unwrap_or(u64::MAX),
            &mut texture,
            &mut bytes,
            &mut how,
            &mut saved,
        )
    };
    if made.is_err() || texture.is_null() {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| {
            tracing::error!(
                error = %windows::core::Error::from(made),
                bytes,
                "placed textures: a host texture could not be placed in a heap: none is made (said once)"
            );
        });
        return None;
    }
    match how & 3 {
        1 => crate::cardmem::add(crate::cardmem::PAST_TARGET, 1),
        2 => crate::cardmem::add(crate::cardmem::OWN_HEAP, 1),
        _ => {}
    }
    if how & 8 != 0 {
        crate::cardmem::add(crate::cardmem::PLACED_IN_PC, 1);
    }
    crate::cardmem::add(crate::cardmem::PLACED, 1);
    if how & 4 != 0 {
        crate::cardmem::add(crate::cardmem::PLACED_SMALL, 1);
        crate::cardmem::add(crate::cardmem::PLACED_SMALL_SAVED, saved);
    }
    crate::made::at("texture placed in a heap", bytes);
    // SAFETY: a reference the call gave us.
    Some((unsafe { ID3D12Resource::from_raw(texture) }, bytes))
}

/// The bytes of the heaps on the card and, of them, those in pieces taken
/// (the allocator's own counts); `None` before the first texture. A piece
/// given back is free space of its heap, for the next texture: the heap
/// itself goes back to the system only when it is empty, so letting
/// textures go lowers the second figure and, as a rule, not the card's
/// memory in use.
pub(crate) fn bytes() -> Option<[u64; 2]> {
    let allocator = ALLOCATOR.get()?.as_ref()?;
    let (mut heaps, mut taken) = (0u64, 0u64);
    // SAFETY: the allocator is live for the run; the out pointers are ours.
    unsafe { larp_d3d12ma_bytes(allocator.raw, &mut heaps, &mut taken) };
    Some([heaps, taken])
}

/// TENSOR: as [`bytes`], for the heaps in the PC's memory; zeros where there are none.
pub(crate) fn pc_bytes() -> [u64; 2] {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return [0; 2] };
    let (mut heaps, mut taken) = (0u64, 0u64);
    // SAFETY: the allocator is live for the run; the out pointers are ours.
    unsafe { larp_d3d12ma_pc_bytes(allocator.raw, &mut heaps, &mut taken) };
    [heaps, taken]
}

/// TENSOR: where [`relocate`] places a texture (`d3d12ma/shim.cpp` `relocate`'s `to`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub(crate) enum MoveTo {
    /// In a fuller heap of those it lies in one of.
    Fuller = 0,
    /// In the PC's memory.
    Pc = 1,
    /// On the card, as far as its room goes.
    Card = 2,
    /// In a heap of its own on the card, where it stays (`crate::pictures`).
    Own = 3,
    /// From such a heap back among those of its size.
    Back = 4,
}

/// TENSOR: what [`heap_of`] says of a texture with a heap of its own by [`MoveTo::Own`].
pub(crate) const OWN_HEAP: u64 = 1;

/// TENSOR: the textures that have one now, and their bytes.
pub(crate) fn own_heaps() -> [u64; 2] {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return [0; 2] };
    let (mut count, mut bytes) = (0u64, 0u64);
    // SAFETY: the allocator is live for the run; the out pointers are ours.
    unsafe { larp_d3d12ma_own(allocator.raw, &mut count, &mut bytes) };
    [count, bytes]
}

/// TENSOR: the heaps of those textures. They are in no list of the pools' ([`held`], [`holding`]).
pub(crate) fn own_holding() -> Vec<windows::Win32::Graphics::Direct3D12::ID3D12Heap> {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return Vec::new() };
    let mut list = vec![0u64; MOST];
    let mut count = 0u64;
    // SAFETY: the allocator is live for the run; `list` has room for `MOST`; the out pointer is ours.
    unsafe { larp_d3d12ma_own_heaps(allocator.raw, list.as_mut_ptr(), MOST as u64, &mut count) };
    list.truncate(count as usize);
    // SAFETY: live heaps, each with a reference the shim took for us.
    list.into_iter().map(|heap| unsafe { windows::core::Interface::from_raw(heap as *mut c_void) }).collect()
}

/// TENSOR: the heap of `texture` if it has one of its own by [`MoveTo::Own`].
pub(crate) fn own_heap_of(texture: &ID3D12Resource) -> Option<windows::Win32::Graphics::Direct3D12::ID3D12Heap> {
    // SAFETY: the texture is the caller's live reference.
    let heap = unsafe { larp_d3d12ma_own_heap(texture.as_raw()) };
    // SAFETY: a live heap with a reference the shim took for us.
    (!heap.is_null()).then(|| unsafe { windows::core::Interface::from_raw(heap) })
}

/// TENSOR: the pools whose textures go `to` first (bits of the shim's pools), then the next. Off the
/// card the textures over 1 MiB, then those up to that, never those on 4 KiB; back the other way round.
fn pools_going(to: MoveTo) -> &'static [u32] {
    match to {
        MoveTo::Fuller | MoveTo::Own | MoveTo::Back => &[],
        MoveTo::Pc => &[1 << 3 | 1 << 4, 1 << 0],
        MoveTo::Card => &[1 << 7, 1 << 5, 1 << 8 | 1 << 9],
    }
}

/// TENSOR: the heaps whose textures go `to` now, group by group of [`pools_going`] (at most `cap` of
/// each), those that hold least first.
pub(crate) fn going(to: MoveTo, cap: usize) -> Vec<u64> {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return Vec::new() };
    let mut all = Vec::new();
    for &pools in pools_going(to) {
        let mut heaps = vec![0u64; cap];
        let mut count = 0u64;
        // SAFETY: the allocator is live for the run; `heaps` has room for `cap` numbers; the out pointer
        // is ours.
        unsafe { larp_d3d12ma_heaps(allocator.raw, pools, heaps.as_mut_ptr(), cap as u64, &mut count) };
        heaps.truncate(count as usize);
        all.append(&mut heaps);
    }
    all
}

/// The heap `texture` was placed in, as a number (never 0); `None` for a
/// texture with a heap of its own, or one not placed here. (TENSOR: [`OWN_HEAP`] for one given its own to stay on the card.)
/// (LarpCity PR #5691: heap compaction.)
pub(crate) fn heap_of(texture: &ID3D12Resource) -> Option<u64> {
    let allocator = ALLOCATOR.get()?.as_ref()?;
    let (mut heap, mut taken, mut size) = (0u64, 0u64, 0u64);
    // SAFETY: the allocator is live for the run, the texture is the caller's
    // live reference; the out pointers are ours.
    unsafe { larp_d3d12ma_where(allocator.raw, texture.as_raw(), &mut heap, &mut taken, &mut size) };
    (heap != 0).then_some(heap)
}

/// The heaps of the pools for textures that are no targets that hold at
/// most `most_milli` thousandths of their size, those that hold least first
/// (at most `cap`), and the free bytes of the other heaps of those pools.
/// (LarpCity PR #5691: heap compaction.)
pub(crate) fn sparse(most_milli: u64, cap: usize) -> Option<(Vec<u64>, u64)> {
    let allocator = ALLOCATOR.get()?.as_ref()?;
    let mut heaps = vec![0u64; cap];
    let (mut count, mut free) = (0u64, 0u64);
    // SAFETY: the allocator is live for the run; `heaps` has room for `cap`
    // numbers; the out pointers are ours.
    unsafe { larp_d3d12ma_sparse(allocator.raw, most_milli, heaps.as_mut_ptr(), cap as u64, &mut count, &mut free) };
    heaps.truncate(count as usize);
    Some((heaps, free))
}

/// TENSOR: a heap on the card that holds textures that are no targets: which it is (as [`heap_of`] gives
/// it), the bytes taken in it, its size, its pool in the shim, its residency priority and its pool's.
#[repr(C)]
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct Held {
    pub(crate) heap: u64,
    pub(crate) taken: u64,
    pub(crate) size: u64,
    pub(crate) pool: i32,
    pub(crate) priority: i32,
    pub(crate) own: i32,
    /// Whether it is closed ([`close`]).
    pub(crate) closed: i32,
}

/// Past what a card of any size has of them (4 MB heaps in 16 GB).
const MOST: usize = 4096;

/// TENSOR: the heaps of [`held`] whose residency priority is under `under` now: the highest first, of like ones those
/// that hold most.
pub(crate) fn holding(under: D3D12_RESIDENCY_PRIORITY) -> Vec<windows::Win32::Graphics::Direct3D12::ID3D12Heap> {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return Vec::new() };
    let mut list = vec![Held::default(); MOST];
    let mut count = 0u64;
    // SAFETY: the allocator is live for the run; `list` has room for `MOST`; the out pointer is ours.
    unsafe { larp_d3d12ma_holding(allocator.raw, under.0 as u32, list.as_mut_ptr(), MOST as u64, &mut count) };
    list.truncate(count as usize);
    list.sort_by_key(|h| std::cmp::Reverse((h.priority as u32, h.taken)));
    // SAFETY: live heaps, each with a reference the shim took for us.
    list.iter().map(|h| unsafe { windows::core::Interface::from_raw(h.heap as *mut c_void) }).collect()
}

/// TENSOR: every heap on the card that holds textures that are no targets.
pub(crate) fn held() -> Vec<Held> {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return Vec::new() };
    let mut list = vec![Held::default(); MOST];
    let mut count = 0u64;
    // SAFETY: the allocator is live for the run; `list` has room for `MOST`; the out pointer is ours.
    unsafe { larp_d3d12ma_held(allocator.raw, list.as_mut_ptr(), MOST as u64, &mut count) };
    list.truncate(count as usize);
    list
}

/// TENSOR: gives heap `heap` of [`held`] the residency priority `priority`. False where the system refused
/// it.
pub(crate) fn prioritize(host: &crate::host::Host, heap: u64, priority: D3D12_RESIDENCY_PRIORITY) -> bool {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return true };
    // SAFETY: the allocator and the device are live; the shim looks the heap up among those that hold
    // textures now.
    unsafe { larp_d3d12ma_priority(allocator.raw, host.device.as_raw(), heap, priority.0) }.is_ok()
}

/// TENSOR: of the heaps of [`held`] those in `heaps` are closed, all others open: nothing more is placed in a closed one while
/// another has room or may be made, and one left empty goes. They lie in the PC's memory.
pub(crate) fn close(heaps: &[u64]) {
    let Some(Some(allocator)) = ALLOCATOR.get() else { return };
    // SAFETY: the allocator is live for the run; the shim compares the numbers with those of its heaps and reads nothing there.
    unsafe { larp_d3d12ma_close(allocator.raw, heaps.as_ptr(), heaps.len() as u64) };
}

/// TENSOR: the heaps to empty where the card is short: of each pool those that hold least, as many as the
/// free space of its other heaps can take (at most `cap` in all), those that hold least first.
pub(crate) fn emptied(cap: usize) -> Option<Vec<u64>> {
    let allocator = ALLOCATOR.get()?.as_ref()?;
    let mut heaps = vec![0u64; cap];
    let mut count = 0u64;
    // SAFETY: the allocator is live for the run; `heaps` has room for `cap` numbers; the out pointer is
    // ours.
    unsafe { larp_d3d12ma_emptied(allocator.raw, heaps.as_mut_ptr(), cap as u64, &mut count) };
    heaps.truncate(count as usize);
    Some(heaps)
}

/// A texture like `old` (its description, in the copy-destination state),
/// placed in the free space of a heap that holds more than `old`'s heap: no
/// heap is made for it. `None` where there is no such room, or `old` was not
/// placed in a pool's heap. `old` is left as it is: the caller copies it into
/// the new texture and lets it go, and its heap empties with the last.
/// (LarpCity PR #5691: heap compaction.)
/// TENSOR: so with [`MoveTo::Fuller`]; else in the PC's memory or on the card, in a heap made for it
/// where none has room, or in one of its own.
pub(crate) fn relocate(host: &crate::host::Host, old: &ID3D12Resource, to: MoveTo) -> Option<(ID3D12Resource, u64)> {
    use windows::Win32::Graphics::Direct3D12::D3D12_RESOURCE_STATE_COPY_DEST;
    let allocator = ALLOCATOR.get()?.as_ref()?;
    let mut texture = std::ptr::null_mut();
    let mut bytes = 0u64;
    // SAFETY: the allocator, the device and `old` are live; the out pointers
    // are ours.
    let made = unsafe {
        larp_d3d12ma_relocate(
            allocator.raw,
            host.device.as_raw(),
            old.as_raw(),
            D3D12_RESOURCE_STATE_COPY_DEST.0,
            to as i32,
            if to == MoveTo::Card { crate::cardmem::streamed_room().unwrap_or(u64::MAX) } else { 0 },
            &mut texture,
            &mut bytes,
        )
    };
    if made.is_err() || texture.is_null() {
        return None;
    }
    crate::made::at("texture moved to a fuller heap", bytes);
    // SAFETY: a reference the call gave us.
    Some((unsafe { ID3D12Resource::from_raw(texture) }, bytes))
}

/// Whether the pools' heaps hold enough free space for their textures to be
/// moved together ([`sparse`], `crate::mips` `compact`): `heaps` bytes of
/// heaps, `taken` of them in pieces. Past [`COMPACT_SLACK_BLOCKS`] heaps'
/// worth and a quarter of the heaps, the free space is stranded in heaps
/// that hold a few textures each. With the card past its target
/// (`card_over`), the quarter is not waited for: the streaming pressure
/// thins textures then.
/// (LarpCity PR #5691: heap compaction.)
pub(crate) fn compaction_wanted(heaps: u64, taken: u64, block: u64, card_over: bool) -> bool {
    let free = heaps.saturating_sub(taken);
    block != 0 && free >= block * COMPACT_SLACK_BLOCKS && (card_over || free * 4 >= heaps)
}

/// [`compaction_wanted`]'s free space, in heaps. (LarpCity PR #5691.)
const COMPACT_SLACK_BLOCKS: u64 = 3;

/// The pools' heaps, their count and bytes, and the bytes of all the
/// allocator's heaps (the rest are heaps of one texture); `None` before
/// the first texture. A pass over the heaps: for a line, not a frame.
pub(crate) fn blocks() -> Option<[u64; 3]> {
    block_usage().map(|[count, pooled, all, _]| [count, pooled, all])
}

/// Same pass, including allocated bytes for compaction.
pub(crate) fn block_usage() -> Option<[u64; 4]> {
    let allocator = ALLOCATOR.get()?.as_ref()?;
    let (mut count, mut pooled, mut all, mut taken) = (0u64, 0u64, 0u64, 0u64);
    // SAFETY: the allocator is live for the run; the out pointers are ours.
    unsafe {
        larp_d3d12ma_blocks(allocator.raw, &mut count, &mut pooled);
        larp_d3d12ma_bytes(allocator.raw, &mut all, &mut taken);
    }
    Some([count, pooled, all, taken])
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The growths made to fail (`larp_d3d12ma_fail_growths`) are the whole process's: one test at a
    /// time uses the shim.
    fn alone() -> std::sync::MutexGuard<'static, ()> {
        static SHIM: std::sync::Mutex<()> = std::sync::Mutex::new(());
        SHIM.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// The cache's key holds every field of a description: two that differ
    /// in any one are two keys.
    #[cfg(windows)]
    #[test]
    fn every_field_of_a_description_is_in_its_key() {
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_BC7_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        let base = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Alignment: 0,
            Width: 512,
            Height: 256,
            DepthOrArraySize: 1,
            MipLevels: 10,
            Format: DXGI_FORMAT_BC7_UNORM,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
            Flags: D3D12_RESOURCE_FLAG_NONE,
        };
        let equal = |a: &D3D12_RESOURCE_DESC, b: &D3D12_RESOURCE_DESC| {
            // SAFETY: two whole descriptions.
            unsafe { larp_d3d12ma_info_key_equal(a, b) == 1 }
        };
        assert!(equal(&base, &base.clone()));
        let changes: [fn(&mut D3D12_RESOURCE_DESC); 11] = [
            |d| d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE3D,
            |d| d.Alignment = 4096,
            |d| d.Width = 1024,
            |d| d.Height = 512,
            |d| d.DepthOrArraySize = 6,
            |d| d.MipLevels = 9,
            |d| d.Format = DXGI_FORMAT_R8G8B8A8_UNORM,
            |d| d.SampleDesc.Count = 4,
            |d| d.SampleDesc.Quality = 1,
            |d| d.Layout = D3D12_TEXTURE_LAYOUT_64KB_UNDEFINED_SWIZZLE,
            |d| d.Flags = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
        ];
        for (i, change) in changes.iter().enumerate() {
            let mut other = base;
            change(&mut other);
            assert!(!equal(&base, &other), "field {i}");
        }
    }

    // LarpCity PR #5691: heap compaction.
    #[test]
    fn compaction_waits_for_stranded_space() {
        const B: u64 = 32 << 20;
        // Full heaps, or one heap's worth free: nothing to gain.
        assert!(!super::compaction_wanted(20 * B, 20 * B, B, false));
        assert!(!super::compaction_wanted(20 * B, 19 * B, B, false));
        // A drive on a 6 GB card: 37 heaps holding 16 heaps' worth.
        assert!(super::compaction_wanted(37 * B, 16 * B, B, false));
        // Three heaps free of forty: under a quarter.
        assert!(!super::compaction_wanted(40 * B, 37 * B, B, false));
        // No heaps, or an allocator not made.
        assert!(!super::compaction_wanted(0, 0, B, false));
        assert!(!super::compaction_wanted(10 * B, 0, 0, false));
    }

    // LarpCity PR #5691: heap compaction.
    #[test]
    fn past_the_cards_target_the_slack_alone_decides() {
        const B: u64 = 32 << 20;
        // 31 heaps with 182 MB free: under a quarter, taken only when the card is over.
        let (heaps, taken) = (31 * B, 31 * B - (182 << 20));
        assert!(!super::compaction_wanted(heaps, taken, B, false));
        assert!(super::compaction_wanted(heaps, taken, B, true));
        // The allocator's own slack is never moved for.
        assert!(!super::compaction_wanted(40 * B, 38 * B, B, true));
        assert!(!super::compaction_wanted(10 * B, 0, 0, true));
    }

    unsafe extern "C" {
        fn larp_d3d12ma_fail_growths(count: i32);
    }

    /// The shim's counts of its heaps grow a map and a list, which throw where
    /// memory is short: the shim answers a failure and gives the allocator's
    /// piece back, and nothing is thrown across to Rust (which would end the
    /// process). On WARP, which every Windows has.
    /// (LarpCity PR #5691.)
    #[test]
    fn a_failed_growth_of_the_shims_counts_is_an_answer_and_gives_the_piece_back() {
        use windows::Win32::Foundation::E_OUTOFMEMORY;
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_11_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        use windows::Win32::Graphics::Dxgi::CreateDXGIFactory1;
        let _alone = alone();
        // SAFETY: plain DXGI and D3D12 calls; the shim's on a device and
        // allocator made here, with pointers to live locals.
        unsafe {
            let Ok(adapter) = CreateDXGIFactory1::<IDXGIFactory4>().and_then(|f| f.EnumWarpAdapter::<IDXGIAdapter>()) else {
                eprintln!("no WARP adapter: skipped");
                return;
            };
            let mut device: Option<ID3D12Device> = None;
            if D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device).is_err() {
                eprintln!("no WARP device: skipped");
                return;
            }
            let device = device.expect("device");
            let mut heaps = std::ptr::null_mut();
            larp_d3d12ma_create(device.as_raw(), adapter.as_raw(), BLOCK_COMPACT, allocator_flags(), 0, &mut heaps).ok().expect("allocator");
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                Width: 64,
                Height: 64,
                DepthOrArraySize: 1,
                MipLevels: 1,
                Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                ..Default::default()
            };
            let place = |texture: &mut *mut c_void| {
                let (mut bytes, mut how, mut saved) = (0, 0, 0);
                larp_d3d12ma_texture(heaps, device.as_raw(), &desc, D3D12_RESOURCE_STATE_COMMON.0, 1, u64::MAX, texture, &mut bytes, &mut how, &mut saved)
            };
            let taken = || {
                let (mut all, mut taken) = (0, 0);
                larp_d3d12ma_bytes(heaps, &mut all, &mut taken);
                taken
            };

            // Both tries (on 4 KiB, then at the default alignment) fail to count their piece.
            larp_d3d12ma_fail_growths(2);
            let mut texture = std::ptr::null_mut();
            assert_eq!(place(&mut texture), E_OUTOFMEMORY);
            assert!(texture.is_null());
            assert_eq!(taken(), 0, "the allocator's piece is given back");

            // And the shim works on: no lock is left taken, nothing is counted twice.
            larp_d3d12ma_fail_growths(0);
            place(&mut texture).ok().expect("placed once memory is there");
            let texture = ID3D12Resource::from_raw(texture);
            assert!(taken() > 0);

            // The sparse heaps' list cannot grow: none is found, nothing is free.
            let (mut sparse, mut count, mut free) = ([0u64; 4], 7, 7);
            larp_d3d12ma_fail_growths(1);
            larp_d3d12ma_sparse(heaps, 1000, sparse.as_mut_ptr(), 4, &mut count, &mut free);
            assert_eq!((count, free), (0, 0));
            larp_d3d12ma_sparse(heaps, 1000, sparse.as_mut_ptr(), 4, &mut count, &mut free);
            assert_eq!(count, 1, "the heap the texture is in, once the list can grow");

            drop(texture);
            assert_eq!(taken(), 0);
        }
    }

    /// TENSOR: a texture past the card's room lies in a heap of the PC's memory, one that is no target
    /// alone; it moves back onto the card and off it, and leaves nothing behind. Over the room of the
    /// smaller ones' share a large one is off the card before them.
    #[test]
    fn a_texture_past_the_cards_room_is_placed_in_the_pcs_memory_and_moves_back() {
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_11_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        use windows::Win32::Graphics::Dxgi::CreateDXGIFactory1;
        const CARD: u32 = 0b1_1111;
        const PC: u32 = CARD << 5;
        const MB: u64 = 1 << 20;
        let _alone = alone();
        // SAFETY: as in the test above.
        unsafe {
            let Ok(adapter) = CreateDXGIFactory1::<IDXGIFactory4>().and_then(|f| f.EnumWarpAdapter::<IDXGIAdapter>()) else {
                eprintln!("no WARP adapter: skipped");
                return;
            };
            let mut device: Option<ID3D12Device> = None;
            if D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device).is_err() {
                eprintln!("no WARP device: skipped");
                return;
            }
            let device = device.expect("device");
            let mut heaps = std::ptr::null_mut();
            larp_d3d12ma_create(device.as_raw(), adapter.as_raw(), 16 * MB, allocator_flags(), 24 * MB, &mut heaps).ok().expect("allocator");
            let place = |side: u32, flags: D3D12_RESOURCE_FLAGS, room: u64| {
                let desc = D3D12_RESOURCE_DESC {
                    Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                    Width: side.into(),
                    Height: side,
                    DepthOrArraySize: 1,
                    MipLevels: 1,
                    Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                    SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                    Flags: flags,
                    ..Default::default()
                };
                let (mut texture, mut bytes, mut how, mut saved) = (std::ptr::null_mut(), 0, 0, 0);
                larp_d3d12ma_texture(heaps, device.as_raw(), &desc, D3D12_RESOURCE_STATE_COMMON.0, 1, room, &mut texture, &mut bytes, &mut how, &mut saved)
                    .ok()
                    .expect("placed");
                (ID3D12Resource::from_raw(texture), how & 8 != 0)
            };
            let count = |pools: u32| {
                let (mut list, mut count) = ([0u64; 16], 0);
                larp_d3d12ma_heaps(heaps, pools, list.as_mut_ptr(), 16, &mut count);
                count
            };
            let relocate = |old: &ID3D12Resource, to: MoveTo, room: u64| {
                let (mut texture, mut bytes) = (std::ptr::null_mut(), 0);
                let made = larp_d3d12ma_relocate(heaps, device.as_raw(), old.as_raw(), D3D12_RESOURCE_STATE_COPY_DEST.0, to as i32, room, &mut texture, &mut bytes);
                made.is_ok().then(|| ID3D12Resource::from_raw(texture))
            };
            let none = D3D12_RESOURCE_FLAG_NONE;

            // No room: a small, a middling, a large one and one larger than a heap in the PC's memory;
            // a target on the card.
            let off: Vec<_> = [64, 256, 1024, 2560].map(|side| place(side, none, 0)).into();
            assert!(off.iter().all(|t| t.1));
            assert!(!place(256, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, 0).1);
            assert_eq!((count(CARD), count(PC)), (0, 3), "one heap each of three pools; the largest has its own");

            // Room for all but the share of the smaller ones: a small one goes on, a large one does not.
            let small = place(64, none, 20 * MB);
            assert!(!small.1 && place(1024, none, 20 * MB).1);
            // With room for both, and into a heap that is there already with no room at all.
            let large = place(1024, none, 64 * MB);
            assert!(!large.1 && !place(1024, none, 0).1);

            // Off the card and back; not where it is already, nor back without room.
            let away = relocate(&large.0, MoveTo::Pc, 0).expect("the PC's memory takes it");
            drop(large);
            assert!(relocate(&away, MoveTo::Pc, 0).is_none());
            let back = relocate(&away, MoveTo::Card, 64 * MB).expect("the card has room");
            drop((away, back, small));
            assert!(relocate(&off[1].0, MoveTo::Card, 0).is_none(), "no heap of its pool on the card, and none may be made");
            drop(off);
            assert_eq!((count(CARD), count(PC)), (0, 0));
        }
    }

    /// TENSOR: a texture gets a heap of its own size, of which the pools know nothing, or another such, and goes back into
    /// theirs, on the card or in the PC's memory; nowhere else from there. One on 4 KiB stays where it is.
    #[test]
    fn a_texture_gets_a_heap_of_its_own_and_goes_back() {
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_11_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        use windows::Win32::Graphics::Dxgi::CreateDXGIFactory1;
        const MB: u64 = 1 << 20;
        let _alone = alone();
        // SAFETY: as in the tests above.
        unsafe {
            let Ok(adapter) = CreateDXGIFactory1::<IDXGIFactory4>().and_then(|f| f.EnumWarpAdapter::<IDXGIAdapter>()) else {
                eprintln!("no WARP adapter: skipped");
                return;
            };
            let mut device: Option<ID3D12Device> = None;
            if D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device).is_err() {
                eprintln!("no WARP device: skipped");
                return;
            }
            let device = device.expect("device");
            let mut heaps = std::ptr::null_mut();
            larp_d3d12ma_create(device.as_raw(), adapter.as_raw(), 16 * MB, allocator_flags(), 0, &mut heaps).ok().expect("allocator");
            let place = |side: u32| {
                let desc = D3D12_RESOURCE_DESC {
                    Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                    Width: side.into(),
                    Height: side,
                    DepthOrArraySize: 1,
                    MipLevels: 1,
                    Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                    SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                    ..Default::default()
                };
                let (mut texture, mut bytes, mut how, mut saved) = (std::ptr::null_mut(), 0, 0, 0);
                larp_d3d12ma_texture(heaps, device.as_raw(), &desc, D3D12_RESOURCE_STATE_COMMON.0, 1, u64::MAX, &mut texture, &mut bytes, &mut how, &mut saved)
                    .ok()
                    .expect("placed");
                ID3D12Resource::from_raw(texture)
            };
            let relocate = |old: &ID3D12Resource, to: MoveTo| {
                let (mut texture, mut bytes) = (std::ptr::null_mut(), 0);
                let made = larp_d3d12ma_relocate(heaps, device.as_raw(), old.as_raw(), D3D12_RESOURCE_STATE_COPY_DEST.0, to as i32, 0, &mut texture, &mut bytes);
                made.is_ok().then(|| (ID3D12Resource::from_raw(texture), bytes))
            };
            let heap = |t: &ID3D12Resource| {
                let (mut heap, mut taken, mut size) = (0u64, 0u64, 0u64);
                larp_d3d12ma_where(heaps, t.as_raw(), &mut heap, &mut taken, &mut size);
                heap
            };
            let own = || {
                let (mut count, mut bytes) = (0, 0);
                larp_d3d12ma_own(heaps, &mut count, &mut bytes);
                [count, bytes]
            };
            let listed = || {
                let (mut list, mut count) = ([0u64; 16], 0);
                larp_d3d12ma_own_heaps(heaps, list.as_mut_ptr(), 16, &mut count);
                let mut list = list[..count as usize].to_vec();
                list.sort_unstable();
                for &heap in &list {
                    drop(ID3D12Heap::from_raw(heap as *mut c_void));
                }
                list
            };
            let held = || {
                let (mut list, mut count) = ([Held::default(); 16], 0);
                larp_d3d12ma_held(heaps, list.as_mut_ptr(), 16, &mut count);
                count
            };

            let (small, medium, large) = (place(64), place(512), place(1024));
            assert_eq!(held(), 3);
            assert!(relocate(&small, MoveTo::Own).is_none(), "one on 4 KiB");
            assert!(relocate(&medium, MoveTo::Back).is_none(), "it has no heap of its own");
            let (a, a_bytes) = relocate(&medium, MoveTo::Own).expect("a heap for the medium one");
            let (b, b_bytes) = relocate(&large, MoveTo::Own).expect("and for the large one");
            assert_eq!([a_bytes, b_bytes], [MB, 4 * MB]);
            assert_eq!([heap(&a), heap(&b)], [OWN_HEAP; 2]);
            assert_eq!(own(), [2, 5 * MB]);
            let number = |t: &ID3D12Resource| own_heap_of(t).map(|heap| heap.as_raw() as u64);
            let mut both = [&a, &b].map(|t| number(t).expect("its heap"));
            both.sort_unstable();
            assert_eq!(listed(), both);
            assert_eq!(number(&small), None);
            drop((medium, large));
            assert_eq!(held(), 1, "the pools' heaps are left");
            for to in [MoveTo::Fuller, MoveTo::Card] {
                assert!(relocate(&a, to).is_none(), "{to:?}");
            }
            // Drawn with by nothing it goes off the card, into a heap with others.
            let (away, _) = relocate(&a, MoveTo::Pc).expect("the PC's memory takes it");
            assert!(heap(&away) > OWN_HEAP);
            assert_eq!((own(), held()), ([2, 5 * MB], 1), "of the heaps on the card none has it");
            assert!(relocate(&away, MoveTo::Own).is_some(), "named again it comes back");
            drop(away);
            let (again, _) = relocate(&a, MoveTo::Own).expect("another heap of its own");
            assert_eq!((own(), number(&again) == number(&a)), ([3, 6 * MB], false));
            drop(again);
            assert_eq!(listed(), both);
            let (back, _) = relocate(&b, MoveTo::Back).expect("back");
            assert!(heap(&back) > OWN_HEAP);
            drop(b);
            assert_eq!((own(), held()), ([1, MB], 2));
            drop((a, back, small));
            assert_eq!((own(), held()), ([0, 0], 0));
            assert!(listed().is_empty());
        }
    }

    /// TENSOR: a closed heap is the last to be filled, nothing is moved into it, what lies in it goes to any other, and it is
    /// let go of once it is empty, though another empty one is kept.
    #[test]
    fn a_closed_heap_is_the_last_to_be_filled_and_goes_when_it_is_empty() {
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_11_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        use windows::Win32::Graphics::Dxgi::CreateDXGIFactory1;
        const MB: u64 = 1 << 20;
        let _alone = alone();
        // SAFETY: as in the tests above.
        unsafe {
            let Ok(adapter) = CreateDXGIFactory1::<IDXGIFactory4>().and_then(|f| f.EnumWarpAdapter::<IDXGIAdapter>()) else {
                eprintln!("no WARP adapter: skipped");
                return;
            };
            let mut device: Option<ID3D12Device> = None;
            if D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device).is_err() {
                eprintln!("no WARP device: skipped");
                return;
            }
            let device = device.expect("device");
            for flags in [allocator_flags() | GROW_UNLOCKED, allocator_flags() & !GROW_UNLOCKED] {
                let mut heaps = std::ptr::null_mut();
                larp_d3d12ma_create(device.as_raw(), adapter.as_raw(), 16 * MB, flags, 0, &mut heaps).ok().expect("allocator");
                // Of 1 MiB: eight fill a heap of the pool they go to.
                let place = |grow: bool| {
                    let desc = D3D12_RESOURCE_DESC {
                        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                        Width: 512,
                        Height: 512,
                        DepthOrArraySize: 1,
                        MipLevels: 1,
                        Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                        ..Default::default()
                    };
                    let (mut texture, mut bytes, mut how, mut saved) = (std::ptr::null_mut(), 0, 0, 0);
                    larp_d3d12ma_texture(heaps, device.as_raw(), &desc, D3D12_RESOURCE_STATE_COMMON.0, grow.into(), u64::MAX, &mut texture, &mut bytes, &mut how, &mut saved)
                        .ok()
                        .expect("placed");
                    ID3D12Resource::from_raw(texture)
                };
                let relocate_in = |old: &ID3D12Resource, to: MoveTo, room: u64| {
                    let (mut texture, mut bytes) = (std::ptr::null_mut(), 0);
                    let made = larp_d3d12ma_relocate(heaps, device.as_raw(), old.as_raw(), D3D12_RESOURCE_STATE_COPY_DEST.0, to as i32, room, &mut texture, &mut bytes);
                    made.is_ok().then(|| ID3D12Resource::from_raw(texture))
                };
                let relocate = |old: &ID3D12Resource, to: MoveTo| relocate_in(old, to, 0);
                let heap = |t: &ID3D12Resource| {
                    let (mut heap, mut taken, mut size) = (0u64, 0u64, 0u64);
                    larp_d3d12ma_where(heaps, t.as_raw(), &mut heap, &mut taken, &mut size);
                    heap
                };
                let close = |list: &[u64]| larp_d3d12ma_close(heaps, list.as_ptr(), list.len() as u64);
                let held = || {
                    let (mut list, mut count) = ([Held::default(); 16], 0);
                    larp_d3d12ma_held(heaps, list.as_mut_ptr(), 16, &mut count);
                    let mut list: Vec<_> = list[..count as usize].iter().map(|h| (h.heap, h.taken / MB, h.closed)).collect();
                    list.sort_unstable();
                    list
                };
                let sorted = |mut list: Vec<(u64, u64, i32)>| {
                    list.sort_unstable();
                    list
                };

                // The first heap is closed with two of eight places taken.
                let (a, a2) = (place(true), place(true));
                let out = heap(&a);
                close(&[out, 12345]);
                assert_eq!(held(), [(out, 2, 1)]);
                // One more is made where that may be, and it is filled before the closed one.
                let mut rest = vec![place(true)];
                let open = heap(&rest[0]);
                assert_ne!(open, out);
                rest.extend((1..8).map(|_| place(false)));
                assert!(rest.iter().all(|t| heap(t) == open));
                let last = place(false);
                assert_eq!(heap(&last), out, "there is room nowhere else");
                assert_eq!(held(), sorted(vec![(open, 8, 0), (out, 3, 1)]));
                // Out of it into any other that has room, though that holds less; into it none goes.
                assert!(relocate(&last, MoveTo::Fuller).is_none());
                rest.truncate(1);
                let moved = relocate(&last, MoveTo::Fuller).expect("there is room now");
                assert_eq!(heap(&moved), open);
                assert!(relocate(&moved, MoveTo::Fuller).is_none(), "the closed one holds more");
                // It counts for nothing where heaps are looked for to be emptied.
                let sparse = || {
                    let (mut list, mut count, mut free) = ([0u64; 16], 0, 0);
                    larp_d3d12ma_sparse(heaps, 1000, list.as_mut_ptr(), 16, &mut count, &mut free);
                    list[..count as usize].to_vec()
                };
                assert_eq!(sparse(), [open]);
                close(&[]);
                assert_eq!(sparse().len(), 2);
                assert!(relocate(&moved, MoveTo::Fuller).is_some_and(|t| heap(&t) == out), "open again");
                // Empty it goes, where an open one is kept for the next.
                close(&[out]);
                drop(moved);
                let blocks = || {
                    let (mut count, mut bytes) = (0, 0);
                    larp_d3d12ma_blocks(heaps, &mut count, &mut bytes);
                    count
                };
                let both = blocks();
                drop((a, a2, last));
                assert_eq!(held(), [(open, 1, 0)]);
                assert_eq!(blocks(), both - 1);
                drop(rest);
                assert_eq!(held(), []);
                assert_eq!(blocks(), both - 1);

                // One comes back from the PC's memory into none that is closed: where that may be, a heap is made for it.
                let first = place(true);
                let away = relocate(&first, MoveTo::Pc).expect("the PC's memory takes it");
                close(&[heap(&first)]);
                assert!(relocate_in(&away, MoveTo::Card, 0).is_none());
                let back = relocate_in(&away, MoveTo::Card, 64 * MB).expect("one more may be made");
                assert!(heap(&back) != heap(&first) && held().contains(&(heap(&back), 1, 0)));
            }
        }
    }

    #[test]
    fn streaming_blocks_require_budget_and_headroom() {
        let card = |budget, used| Some(crate::cardmem::Figures { budget, used, system: 8 << 30 });
        let small = card(5 << 30, 0);
        let roomy = card(7 << 30, 1 << 30);
        assert_eq!(select_block_size(None, None), BLOCK);
        assert_eq!(select_block_size(None, small), BLOCK_COMPACT);
        assert_eq!(select_block_size(None, roomy), BLOCK_STREAMING);
        assert_eq!(select_block_size(None, card(7 << 30, 3 << 30)), BLOCK_COMPACT);
        assert_eq!(select_block_size(None, card(6 << 30, 8 << 30)), BLOCK_COMPACT);
        assert_eq!(select_block_size(Some(" 8 "), roomy), 8 << 20);
        assert_eq!(select_block_size(Some("256"), small), 256 << 20);
        assert_eq!(select_block_size(Some("7"), small), BLOCK_COMPACT);
        assert_eq!(select_block_size(Some("257"), roomy), BLOCK_STREAMING);
    }
    /// TENSOR: heaps over half full are emptied one after another for as long as the others hold what
    /// they held, and none beyond that.
    #[test]
    fn a_card_short_of_room_has_its_heaps_emptied_while_the_others_have_space() {
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_11_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        use windows::Win32::Graphics::Dxgi::CreateDXGIFactory1;
        let _alone = alone();
        // SAFETY: as in the tests above.
        unsafe {
            let Ok(adapter) = CreateDXGIFactory1::<IDXGIFactory4>().and_then(|f| f.EnumWarpAdapter::<IDXGIAdapter>()) else {
                eprintln!("no WARP adapter: skipped");
                return;
            };
            let mut device: Option<ID3D12Device> = None;
            if D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device).is_err() {
                eprintln!("no WARP device: skipped");
                return;
            }
            let device = device.expect("device");
            let mut heaps = std::ptr::null_mut();
            larp_d3d12ma_create(device.as_raw(), adapter.as_raw(), 16 << 20, allocator_flags(), 0, &mut heaps).ok().expect("allocator");
            // 1 MiB each: eight to a heap of the pool of the textures up to that.
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                Width: 512,
                Height: 512,
                DepthOrArraySize: 1,
                MipLevels: 1,
                Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                ..Default::default()
            };
            let place = || {
                let (mut texture, mut bytes, mut how, mut saved) = (std::ptr::null_mut(), 0, 0, 0);
                larp_d3d12ma_texture(heaps, device.as_raw(), &desc, D3D12_RESOURCE_STATE_COMMON.0, 1, u64::MAX, &mut texture, &mut bytes, &mut how, &mut saved)
                    .ok()
                    .expect("placed");
                assert_eq!(bytes, 1 << 20);
                ID3D12Resource::from_raw(texture)
            };
            let heap = |t: &ID3D12Resource| {
                let (mut heap, mut taken, mut size) = (0u64, 0u64, 0u64);
                larp_d3d12ma_where(heaps, t.as_raw(), &mut heap, &mut taken, &mut size);
                heap
            };
            let emptied = || {
                let (mut list, mut count) = ([0u64; 16], 0);
                larp_d3d12ma_emptied(heaps, list.as_mut_ptr(), 16, &mut count);
                list[..count as usize].to_vec()
            };
            let mut all: Vec<ID3D12Resource> = (0..48).map(|_| place()).collect();
            let mut seen: std::collections::BTreeMap<u64, u32> = Default::default();
            // Three of each heap's eight go: every heap is over half full.
            all.retain(|t| {
                let n = seen.entry(heap(t)).or_default();
                *n += 1;
                *n > 3
            });
            assert_eq!((seen.len(), all.len()), (6, 30));
            let (mut sparse, mut count, mut free) = ([0u64; 16], 0, 0);
            larp_d3d12ma_sparse(heaps, 500, sparse.as_mut_ptr(), 16, &mut count, &mut free);
            assert_eq!(count, 0, "none under half full");
            let mut left = seen.len();
            loop {
                let sources = emptied();
                if sources.is_empty() {
                    break;
                }
                assert_eq!(sources.len(), 1);
                for t in &mut all {
                    if heap(t) != sources[0] {
                        continue;
                    }
                    let (mut texture, mut bytes) = (std::ptr::null_mut(), 0);
                    larp_d3d12ma_relocate(heaps, device.as_raw(), t.as_raw(), D3D12_RESOURCE_STATE_COPY_DEST.0, 0, 0, &mut texture, &mut bytes)
                        .ok()
                        .expect("room in a fuller heap");
                    *t = ID3D12Resource::from_raw(texture);
                }
                assert!(all.iter().all(|t| heap(t) != sources[0]));
                left -= 1;
            }
            assert_eq!(left, 4, "30 of 32 places taken");
            assert_eq!(all.iter().map(heap).collect::<std::collections::BTreeSet<_>>().len(), 4);
            drop(all);
        }
    }

    /// TENSOR: threads that find no room at the same time share the heap that one of them makes, with the
    /// pool's lock let go for it or not; and of what empties while others make heaps one at most is kept.
    #[test]
    fn threads_that_need_a_heap_at_once_share_one() {
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_11_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_SAMPLE_DESC};
        use windows::Win32::Graphics::Dxgi::CreateDXGIFactory1;
        const THREADS: usize = 8;
        let _alone = alone();
        // SAFETY: as in the tests above; the device and the allocator are free-threaded, and the textures are
        // given back once, by the thread that has them.
        unsafe {
            let Ok(adapter) = CreateDXGIFactory1::<IDXGIFactory4>().and_then(|f| f.EnumWarpAdapter::<IDXGIAdapter>()) else {
                eprintln!("no WARP adapter: skipped");
                return;
            };
            let mut device: Option<ID3D12Device> = None;
            if D3D12CreateDevice(&adapter, D3D_FEATURE_LEVEL_11_0, &mut device).is_err() {
                eprintln!("no WARP device: skipped");
                return;
            }
            let device = device.expect("device");
            // 1 MiB each: eight to a heap of the pool of the textures up to that.
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                Width: 512,
                Height: 512,
                DepthOrArraySize: 1,
                MipLevels: 1,
                Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                ..Default::default()
            };
            for flags in [allocator_flags() | GROW_UNLOCKED, allocator_flags() & !GROW_UNLOCKED] {
                let mut heaps = std::ptr::null_mut();
                larp_d3d12ma_create(device.as_raw(), adapter.as_raw(), 16 << 20, flags, 0, &mut heaps).ok().expect("allocator");
                // (Pointers as numbers, which a thread may be given.)
                let (allocator, on) = (heaps as usize, device.as_raw() as usize);
                let place = || {
                    let (mut texture, mut bytes, mut how, mut saved) = (std::ptr::null_mut(), 0, 0, 0);
                    larp_d3d12ma_texture(
                        allocator as *mut c_void,
                        on as *mut c_void,
                        &desc,
                        D3D12_RESOURCE_STATE_COMMON.0,
                        1,
                        u64::MAX,
                        &mut texture,
                        &mut bytes,
                        &mut how,
                        &mut saved,
                    )
                    .ok()
                    .expect("placed");
                    texture as usize
                };
                let release = |texture: usize| drop(ID3D12Resource::from_raw(texture as *mut c_void));
                let count = || {
                    let (mut count, mut bytes) = (0, 0);
                    larp_d3d12ma_blocks(heaps, &mut count, &mut bytes);
                    count
                };
                let start = std::sync::Barrier::new(THREADS);
                let all: Vec<usize> = std::thread::scope(|s| {
                    let threads: Vec<_> = (0..THREADS)
                        .map(|_| {
                            s.spawn(|| {
                                start.wait();
                                (0..6).map(|_| place()).collect::<Vec<usize>>()
                            })
                        })
                        .collect();
                    threads.into_iter().flat_map(|t| t.join().expect("a thread")).collect()
                });
                assert_eq!((all.len(), count()), (48, 6), "a heap only where the others are full");
                all.into_iter().for_each(release);
                assert!(count() <= 1, "one empty heap is kept at most");

                // Heaps emptied by some while others make one.
                std::thread::scope(|s| {
                    for _ in 0..THREADS {
                        s.spawn(|| {
                            for _ in 0..12 {
                                let held: Vec<usize> = (0..3).map(|_| place()).collect();
                                held.into_iter().for_each(release);
                            }
                        });
                    }
                });
                assert!(count() <= 1, "one empty heap is kept at most");
                let (mut own, mut taken) = (0, 0);
                larp_d3d12ma_bytes(heaps, &mut own, &mut taken);
                assert_eq!(taken, 0);
            }
        }
    }
}
