//! The memory the layer takes on the host device, by pool: what each pool
//! holds now, in every build, for a log line ([`second`]) and the
//! performance panel (`crate::overlay::perf`).
//!
//! A pool is a purpose, as one tuning memory names it ([`Pool`]); the
//! maker of a resource names the pool, as a parameter of the function that
//! makes it (`Host::uav_buffer` and its kin, `crate::heaps::buffer`). Each
//! count says where the memory lies ([`Place`], from the heap's
//! properties): the card's own memory (heap types DEFAULT and GPU_UPLOAD,
//! a custom heap in pool L1) or the PC's (UPLOAD, READBACK, the custom
//! write-back heap of `Host::shared_buffer`).
//!
//! What is counted, and its bytes:
//! - A committed resource ([`committed`]): a buffer's width on 64 KiB (the
//!   step D3D12 places a buffer on), a texture's `GetResourceAllocationInfo`
//!   size.
//! - A heap used whole by one maker ([`heap`]): its size. A resource placed
//!   in it takes nothing more (`Host::uav_buffer_from`).
//! - A piece of a heap of `crate::heaps`' ([`piece`]): the piece's length,
//!   in the maker's pool; the heaps themselves ([`heap_of_pieces`]) are
//!   counted apart, and what pieces do not take of them is their free
//!   space.
//! - The textures the title places (`crate::texheap`): D3D12 Memory
//!   Allocator's own counts of its heaps and of the pieces taken, read when
//!   the account is read; the pieces are [`Pool::Streamed`], the rest of
//!   those heaps is free space.
//!
//! What is done with the account, the card's budget and what each pool
//! gives up for it, is `crate::cardmem`; its figures end the line.
//!
//! So the pools on the card and the free space of the layer's heaps there
//! are the card's memory the layer took. The system's count of the card's
//! memory in use (`Host::video_memory_groups`) less that is memory nothing
//! here names: the runtime's and the driver's own, DLSS's, the swap chain,
//! pipelines, descriptor and query heaps (not counted: small, and their
//! memory is the host's to lay out).
//!
//! A count ends when the host destroys the object: a private-data object of
//! the resource's or the heap's ([`Tag`]), which the host releases then, as
//! `crate::host`'s `Gone` and `crate::heaps`' pieces are; no release path
//! has to know of the account. A piece of `crate::heaps` is taken out by
//! that module's own private data, so a piece costs two atomic adds and
//! nothing else. The counts are atomics, read without a lock of the
//! layer's by the panel four times a second ([`now`]).

use std::ffi::c_void;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::{GUID, HRESULT, IUnknown, Interface};

/// What memory is for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(usize)]
pub(crate) enum Pool {
    /// The textures the title places in its memory and streams: pieces of
    /// D3D12 Memory Allocator's heaps (`crate::texheap`), the kept mip
    /// textures among them (`crate::mips`).
    Streamed = 0,
    /// The title's texture objects (its render targets and the other
    /// textures it makes as objects, `crate::resource` `host_texture`),
    /// their depth twins and the buffers copies between twins and aliased
    /// textures go through.
    Textures,
    /// Host copies of title memory (`crate::shadow`): buffers on the card,
    /// windows mapped on the card or in the PC's memory, buffer objects'
    /// copies, the hashes of copies' pieces on the card.
    Copies,
    /// The title's graphics heap fed on the card (`crate::heapfeed`,
    /// `Host::uav_buffer_in_heap`).
    FedHeap,
    /// The buffers streamed geometry is cut from (`crate::pieces`).
    Geometry,
    /// Ray tracing (`crate::rt`): structures, scratch, the positions' pool,
    /// decoded inputs, instance arrays, counts.
    RayTracing,
    /// What binding takes: the lists' scratch chunks and constants on the
    /// card, indirect work's budget and arguments, the shift table
    /// (`crate::descriptor::host`), the walks' directory and tables
    /// (`crate::memory`), buffers a list's copy goes through.
    Bind,
    /// Frame generation's own textures (`crate::dlssfg`).
    FrameGen,
    /// The sharpening pass's copy of the upscaled picture (`crate::sharpen`) and the light upscaler's textures
    /// (`crate::light`).
    Sharpen,
    /// Ray Reconstruction's guide textures (`crate::rr`).
    RayReconstruction,
    /// Upload and staging memory the CPU fills for the card to read.
    Upload,
    /// Memory the card writes for the CPU to read: read-back buffers,
    /// textures' read-back buffers (`crate::copyback`), what shaders wrote
    /// to copies fetched back, occlusion query results.
    ReadBack,
    /// Diagnostics and timing: time stamps, the pass recorder, captures.
    Diagnostics,
    /// The heaps the title's alias pool's host copies share
    /// (`crate::poolheap`); without sharing those copies are with the
    /// texture objects and the title memory copies.
    AliasPool,
}

/// Every pool, in [`Pool`]'s order.
pub(crate) const POOLS: [Pool; 14] = [
    Pool::Streamed,
    Pool::Textures,
    Pool::Copies,
    Pool::FedHeap,
    Pool::Geometry,
    Pool::RayTracing,
    Pool::Bind,
    Pool::FrameGen,
    Pool::Sharpen,
    Pool::RayReconstruction,
    Pool::Upload,
    Pool::ReadBack,
    Pool::Diagnostics,
    Pool::AliasPool,
];
const N: usize = POOLS.len();

impl Pool {
    /// Its name in the log line and on the panel (20 characters at most).
    pub(crate) fn name(self) -> &'static str {
        match self {
            Pool::Streamed => "streamed textures",
            Pool::Textures => "texture objects",
            Pool::Copies => "title memory copies",
            Pool::FedHeap => "fed graphics heap",
            Pool::Geometry => "geometry pieces",
            Pool::RayTracing => "ray tracing",
            Pool::Bind => "bind scratch, tables",
            Pool::FrameGen => "frame generation",
            Pool::Sharpen => "sharpening",
            Pool::RayReconstruction => "ray reconstruction",
            Pool::Upload => "upload, staging",
            Pool::ReadBack => "read-backs",
            Pool::Diagnostics => "diagnostics",
            Pool::AliasPool => "alias pool, shared",
        }
    }
}

/// Where memory lies.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(usize)]
pub(crate) enum Place {
    /// The card's own memory.
    Card = 0,
    /// The PC's memory.
    Pc = 1,
}

/// Where a heap of `heap`'s properties lies.
pub(crate) fn place_of(heap: &D3D12_HEAP_PROPERTIES) -> Place {
    match heap.Type {
        D3D12_HEAP_TYPE_DEFAULT | D3D12_HEAP_TYPE_GPU_UPLOAD => Place::Card,
        D3D12_HEAP_TYPE_CUSTOM if heap.MemoryPoolPreference == D3D12_MEMORY_POOL_L1 => Place::Card,
        _ => Place::Pc,
    }
}

/// Bytes alive by pool and place: committed resources, heaps used whole,
/// pieces of `crate::heaps`' heaps (not `crate::texheap`'s, read at
/// [`now`]).
static BYTES: [[AtomicU64; 2]; N] = [const { [const { AtomicU64::new(0) }; 2] }; N];
/// `crate::heaps`' heaps by place, and the bytes of their pieces taken.
static HEAPS: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];
static IN_HEAPS: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];
/// Objects that took no private data, so are not counted (said once).
static UNTAGGED: AtomicU64 = AtomicU64::new(0);

fn add(pool: Pool, place: Place, bytes: u64) {
    BYTES[pool as usize][place as usize].fetch_add(bytes, Ordering::Relaxed);
}

fn sub(pool: usize, place: usize, bytes: u64) {
    BYTES[pool][place].fetch_sub(bytes, Ordering::Relaxed);
}

/// TENSOR: the bytes of `pool` at `place` now (the streamed textures' are the allocator's to say:
/// `crate::texheap::bytes`).
pub(crate) fn held(pool: Pool, place: Place) -> u64 {
    BYTES[pool as usize][place as usize].load(Ordering::Relaxed)
}

/// `resource`, made committed in a heap of `heap`'s properties, is counted
/// into `pool` until the host destroys it.
pub(crate) fn committed(pool: Pool, heap: &D3D12_HEAP_PROPERTIES, resource: &ID3D12Resource) {
    // SAFETY: a plain query of a live resource.
    let desc = unsafe { resource.GetDesc() };
    let bytes = if desc.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER {
        desc.Width.next_multiple_of(64 << 10)
    } else {
        let Some(host) = crate::host::host() else { return };
        // SAFETY: a plain query on a live device.
        unsafe { host.device.GetResourceAllocationInfo(0, &[desc]).SizeInBytes }
    };
    let kind = kind_of(pool, place_of(heap), &desc);
    tag_kind(resource, pool, place_of(heap), bytes, kind);
    // (The ground's caches as well: three of 9 MB that programs only read, but for most pixels. Of normal priority they
    // stayed outside for good once a change of the upscaler's mode had moved them there.)
    let read_by_most = pool == Pool::Textures && place_of(heap) == Place::Card && bytes >= READ_BY_MOST;
    if read_by_most || hot(pool, place_of(heap), desc.Flags, hot_level(), geometry_high()) {
        keep_on_card(resource, bytes);
    }
}

/// TENSOR: a texture of the title's with memory of its own and this large has the priority of the render targets, though
/// no program writes it.
const READ_BY_MOST: u64 = 8 << 20;

/// TENSOR: whether streamed geometry has the priority of the render targets. `LARP_RESIDENCY_GEOMETRY=0`: it lies between
/// them and the streamed textures. That would keep the targets on the card where a world asks for more of high priority
/// than the card has; none did so far (2.9 GB of 3.2 in the heaviest session on a GTX 1650). What of it comes to lie
/// outside would stay there for as long as the card is over its budget, where of high priority it is back in seconds.
pub(crate) fn geometry_high() -> bool {
    static HIGH: OnceLock<bool> = OnceLock::new();
    *HIGH.get_or_init(|| !std::env::var("LARP_RESIDENCY_GEOMETRY").is_ok_and(|v| v.trim() == "0"))
}

/// Whether memory of `pool` is read or written by nearly every frame, so that the system should
/// move everything else to the PC's memory before it: render targets, depth buffers and textures
/// shaders write, the fed graphics heap, what binding takes, the frame generator's pictures; with `geometry` ([`geometry_high`]) streamed geometry; and at `level` 2
/// ([`hot_level`]) the title's own buffers on the card: skinned vertices, cull results, instance
/// data, which most draws read (650 MB, made last as a world loads, so the first to be moved out).
///
/// On a 4 GB GTX 1650 the layer used 4.7-5.0 GB of a budget of 3.2, the card was 99 % busy at
/// 9-12 fps with 3-6 GB/s coming over the bus: the system had picked what to move by itself.
/// The alias pool's heaps already have this (`crate::poolheap`).
fn hot(pool: Pool, place: Place, flags: D3D12_RESOURCE_FLAGS, level: u8, geometry: bool) -> bool {
    let written = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET.0
        | D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL.0
        | D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS.0;
    place == Place::Card
        && match pool {
            // (TENSOR: the upscaler's own as well: read and written for every pixel of every frame.)
            Pool::Textures | Pool::Sharpen => flags.0 & written != 0,
            Pool::FedHeap | Pool::Bind => true,
            // (Every picture shown is made of them. Of normal priority they left a full card and never came back: a pair
            // took 13 to 28 ms of the card, where it is 3 to 6 with them on it.)
            Pool::FrameGen => true,
            Pool::Geometry => geometry,
            Pool::Copies => level >= 2,
            _ => false,
        }
}

/// `resource`, a buffer of `bytes` in the card's memory whatever its heap's properties say
/// (`crate::nvvisible`), is counted into `pool` there and kept on the card.
pub(crate) fn on_card(pool: Pool, resource: &ID3D12Resource, bytes: u64) {
    tag(resource, pool, Place::Card, bytes);
    keep_on_card(resource, bytes);
}

/// How much is kept on the card (`LARP_RESIDENCY_HOT`): 0 nothing, 1 what [`hot`] always names, 2
/// (the default) the title's buffers on the card too.
pub(crate) fn hot_level() -> u8 {
    static LEVEL: OnceLock<u8> = OnceLock::new();
    *LEVEL.get_or_init(|| {
        let level = std::env::var("LARP_RESIDENCY_HOT").ok().and_then(|v| v.trim().parse().ok()).unwrap_or(2);
        tracing::info!(level, "card memory: what every frame needs at HIGH residency priority (LARP_RESIDENCY_HOT: 0 none, 1, 2)");
        level
    })
}

/// TENSOR: whether what is too large to come back onto a full card is the last to leave it ([`class_of`];
/// `LARP_LARGE_STAYS`, a live switch: `crate::poolheap` `tell_large`).
pub(crate) static LARGE_STAYS: crate::live::Live = crate::live::Live::new("LARP_LARGE_STAYS", true);

/// TENSOR: from this size on ([`class_of`]).
pub(crate) const LARGE: u64 = 24 << 20;

/// TENSOR: the residency priority of an object of `bytes` that is kept on the card. Of HIGH priority all are alike to
/// Windows: where a world asks for more at once than the card has (a jump across the town, a fast drive) the pool's heap of
/// 64 MB went as well as one of 4. The small ones are back within seconds. For the large one no range of its size opens
/// again among all that stays, and it holds targets of every frame: a GTX 1650 took 49 ms a frame before such a jump and
/// 75 to 88 from it on, until the game was closed, with some 400 MB of textures moved out and back in vain every second.
pub(crate) fn class_of(bytes: u64) -> D3D12_RESIDENCY_PRIORITY {
    let last = bytes >= LARGE && LARGE_STAYS.on() && crate::heaps::tight_card();
    if last { D3D12_RESIDENCY_PRIORITY_MAXIMUM } else { D3D12_RESIDENCY_PRIORITY_HIGH }
}

/// Asks the system to move `object` (a committed resource or a heap, never a placed or reserved
/// resource, which D3D12 refuses, nor a descriptor heap, for which it removes the device) out of the
/// card's memory last. `LARP_RESIDENCY_HOT=0` turns it off.
pub(crate) fn keep_on_card(object: &impl Interface, bytes: u64) {
    if hot_level() == 0 {
        return;
    }
    // The object's own device, not `host()`: this also runs while the host is being made.
    let Ok(pageable) = object.cast::<ID3D12Pageable>() else { return };
    let mut device: Option<ID3D12Device1> = None;
    // SAFETY: a plain query; the out pointer is ours.
    let _ = unsafe { pageable.GetDevice(&mut device) };
    let Some(device) = device else { return };
    let objects = [Some(pageable)];
    let priorities = [class_of(bytes)];
    // SAFETY: one live pageable and one priority.
    match unsafe { device.SetResidencyPriority(1, objects.as_ptr(), priorities.as_ptr()) } {
        Ok(()) => {
            // Asked for since the start (not less what was freed): said at each doubling from 256 MB.
            let before = HOT_ASKED.fetch_add(bytes, Ordering::Relaxed) >> 28;
            let now = HOT_ASKED.load(Ordering::Relaxed) >> 28;
            if now > before && now.is_power_of_two() {
                tracing::info!(asked_mb = now << 8, "card memory: HIGH residency priority asked for so far");
            }
        }
        Err(error) => {
            static SAID: AtomicBool = AtomicBool::new(false);
            if !SAID.swap(true, Ordering::Relaxed) {
                tracing::warn!(%error, bytes, "card memory: the system refused a residency priority (said once)");
            }
        }
    }
}

static HOT_ASKED: AtomicU64 = AtomicU64::new(0);

/// TENSOR: `heap` is of class `class` from now on; false where the system refuses it. (`crate::room`'s one large heap, which
/// is of another for a moment.)
pub(crate) fn set_class(host: &crate::host::Host, heap: &ID3D12Heap, class: D3D12_RESIDENCY_PRIORITY) -> bool {
    let (Ok(device), Ok(pageable)) = (host.device.cast::<ID3D12Device1>(), heap.cast::<ID3D12Pageable>()) else { return false };
    // SAFETY: one live heap and one priority.
    unsafe { device.SetResidencyPriority(1, [Some(pageable)].as_ptr(), [class].as_ptr()) }.is_ok()
}

/// TENSOR: whether a heap kept on the card is made outside of it first ([`create_heap`]).
static BORN_ON_CARD: crate::live::Live = crate::live::Live::new("LARP_BORN_ON_CARD", true);

/// TENSOR: `device`'s heap of `desc`. One the maker keeps on the card (`stays`: [`keep_on_card`] follows) is
/// made not resident, gets its priority and only then goes onto the card, so Windows makes room for it
/// among what matters less. `CreateHeap` alone puts a heap where there is room, at the priority all have: on
/// a full card that is the PC's memory, and the priority set afterwards moves nothing. Measured on a GTX
/// 1650, 128 MB of heaps of 4 to 32 MB: 116 to 128 MB of them in the PC's memory that way, none this way.
/// `LARP_BORN_ON_CARD=0`: as before.
pub(crate) fn create_heap(device: &ID3D12Device, desc: &D3D12_HEAP_DESC, stays: bool) -> windows::core::Result<ID3D12Heap> {
    let what = match place_of(&desc.Properties) {
        Place::Card => crate::host::MakingOf::CardHeap,
        Place::Pc => crate::host::MakingOf::PcHeap,
    };
    create_heap_of(what, device, desc, stays)
}

/// [`create_heap`], told as `what` in the line of a long frame.
pub(crate) fn create_heap_of(
    what: crate::host::MakingOf,
    device: &ID3D12Device,
    desc: &D3D12_HEAP_DESC,
    stays: bool,
) -> windows::core::Result<ID3D12Heap> {
    let _making = crate::host::Making::of(what);
    let plain = |desc: &D3D12_HEAP_DESC| -> windows::core::Result<ID3D12Heap> {
        let mut heap: Option<ID3D12Heap> = None;
        // SAFETY: plain creation.
        unsafe { device.CreateHeap(desc, &mut heap) }?;
        heap.ok_or_else(|| windows::core::Error::from_hresult(windows::Win32::Foundation::E_POINTER))
    };
    if stays && place_of(&desc.Properties) == Place::Card {
        crate::room::for_new(desc.SizeInBytes);
    }
    if stays && place_of(&desc.Properties) == Place::Card && BORN_ON_CARD.on() {
        let made = (|| {
            let heap = plain(&D3D12_HEAP_DESC { Flags: desc.Flags | D3D12_HEAP_FLAG_CREATE_NOT_RESIDENT, ..*desc })?;
            let objects = [Some(heap.cast::<ID3D12Pageable>()?)];
            let priorities = [class_of(desc.SizeInBytes)];
            // SAFETY: one live heap and one priority; the heap is made resident once, before anybody has it, and
            // never evicted by the layer.
            unsafe {
                device.cast::<ID3D12Device1>()?.SetResidencyPriority(1, objects.as_ptr(), priorities.as_ptr())?;
                device.MakeResident(&objects)?;
            }
            windows::core::Result::Ok(heap)
        })();
        match made {
            Ok(heap) => return Ok(heap),
            Err(error) => {
                static SAID: AtomicBool = AtomicBool::new(false);
                if !SAID.swap(true, Ordering::Relaxed) {
                    tracing::warn!(%error, bytes = desc.SizeInBytes, "card memory: a heap could not be made onto the card: made where there is room (said once)");
                }
            }
        }
    }
    plain(desc)
}

/// TENSOR: whether a heap for `pool` in the card's memory is kept there ([`heap`]), for [`create_heap`].
pub(crate) fn heap_stays(pool: Pool) -> bool {
    hot(pool, Place::Card, D3D12_RESOURCE_FLAG_NONE, hot_level(), geometry_high())
}

#[cfg(test)]
mod hot_tests {
    use super::*;

    #[test]
    fn only_what_every_frame_needs_is_kept() {
        let none = D3D12_RESOURCE_FLAG_NONE;
        assert!(hot(Pool::Textures, Place::Card, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, 1, false));
        assert!(hot(Pool::Textures, Place::Card, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL, 1, false));
        assert!(!hot(Pool::Textures, Place::Card, none, 2, false));
        assert!(hot(Pool::FedHeap, Place::Card, none, 1, false));
        assert!(!hot(Pool::FedHeap, Place::Pc, none, 2, false));
        assert!(hot(Pool::FrameGen, Place::Card, none, 1, false) && !hot(Pool::FrameGen, Place::Pc, none, 2, false));
        assert!(!hot(Pool::Copies, Place::Card, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, 1, false));
        assert!(hot(Pool::Copies, Place::Card, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, 2, false));
        assert!(!hot(Pool::Copies, Place::Pc, none, 2, false));
        assert!(!hot(Pool::Streamed, Place::Card, none, 2, true));
        assert!(!hot(Pool::Geometry, Place::Card, none, 2, false) && hot(Pool::Geometry, Place::Card, none, 1, true));
    }
}

/// `heap`, made for `pool` and used whole by it, is counted into it until
/// the host destroys it.
pub(crate) fn heap(pool: Pool, heap: &ID3D12Heap) {
    // SAFETY: a plain query of a live heap.
    let desc = unsafe { heap.GetDesc() };
    let place = place_of(&desc.Properties);
    tag(heap, pool, place, desc.SizeInBytes);
    if hot(pool, place, D3D12_RESOURCE_FLAG_NONE, hot_level(), geometry_high()) {
        keep_on_card(heap, desc.SizeInBytes);
    }
}

/// A heap of `crate::heaps`' of `bytes` was made at `place`;
/// [`heap_of_pieces_gone`] when it is released.
pub(crate) fn heap_of_pieces(place: Place, bytes: u64) {
    HEAPS[place as usize].fetch_add(bytes, Ordering::Relaxed);
}

/// A heap [`heap_of_pieces`] counted was released.
pub(crate) fn heap_of_pieces_gone(place: Place, bytes: u64) {
    HEAPS[place as usize].fetch_sub(bytes, Ordering::Relaxed);
}

/// A piece of `bytes` of a heap of `crate::heaps`' at `place` was taken for
/// `pool`; [`piece_back`] when it is given back.
pub(crate) fn piece(pool: Pool, place: Place, bytes: u64) {
    add(pool, place, bytes);
    IN_HEAPS[place as usize].fetch_add(bytes, Ordering::Relaxed);
}

/// A piece [`piece`] counted was given back.
pub(crate) fn piece_back(pool: Pool, place: Place, bytes: u64) {
    sub(pool as usize, place as usize, bytes);
    IN_HEAPS[place as usize].fetch_sub(bytes, Ordering::Relaxed);
}

/// Counts `bytes` at `place` into `pool` until the host destroys `object`.
fn tag(object: &ID3D12Object, pool: Pool, place: Place, bytes: u64) {
    tag_kind(object, pool, place, bytes, None);
}

/// TENSOR: a texture object or a copy of the title's memory on the card, by its description: pool,
/// width, height, depth or slices, levels, format, flags.
type KindKey = (usize, u64, u32, u16, u16, i32, i32);

/// The deep log's count and bytes of the objects alive by [`KindKey`].
static KINDS: std::sync::Mutex<std::collections::BTreeMap<KindKey, [u64; 2]>> = std::sync::Mutex::new(std::collections::BTreeMap::new());

fn kinds_locked() -> std::sync::MutexGuard<'static, std::collections::BTreeMap<KindKey, [u64; 2]>> {
    KINDS.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// TENSOR: `LARP_MEM_KINDS=1`: [`kinds`] counts the committed objects of every pool on the card, and is in the log once a
/// minute without the deep one.
fn all_kinds() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_MEM_KINDS").as_deref() == Ok("1"))
}

/// The kind [`kinds`] counts an object under; none without the deep log, and for the other pools.
fn kind_of(pool: Pool, place: Place, d: &D3D12_RESOURCE_DESC) -> Option<KindKey> {
    let counted = matches!(pool, Pool::Textures | Pool::Copies) && tracing::enabled!(tracing::Level::DEBUG);
    (place == Place::Card && (counted || all_kinds()))
        .then_some((pool as usize, d.Width, d.Height, d.DepthOrArraySize, d.MipLevels, d.Format.0, d.Flags.0))
}

/// TENSOR: the texture objects and the copies of the title's memory on the card by description, the
/// 60 that take most, for the deep log.
fn kinds() -> Option<String> {
    let mut all: Vec<(KindKey, [u64; 2])> = kinds_locked().iter().map(|(k, n)| (*k, *n)).collect();
    if all.is_empty() {
        return None;
    }
    all.sort_by_key(|&(_, [_, bytes])| std::cmp::Reverse(bytes));
    let list = all
        .iter()
        .take(60)
        .map(|((pool, w, h, d, mips, format, flags), [n, bytes])| {
            let name = POOLS.iter().find(|&&p| p as usize == *pool).map_or("", |p| p.name());
            format!("{name} {w}x{h}x{d} mips {mips} format {format} flags {flags:#x}: {n}, {:.1}", *bytes as f64 / (1 << 20) as f64)
        })
        .collect::<Vec<_>>()
        .join("; ");
    Some(format!("objects on the card by description, {} kinds, the largest (count, MB): {list}", all.len()))
}

fn tag_kind(object: &ID3D12Object, pool: Pool, place: Place, bytes: u64, kind: Option<KindKey>) {
    if let Some(kind) = kind {
        let mut kinds = kinds_locked();
        let n = kinds.entry(kind).or_default();
        *n = [n[0] + 1, n[1] + bytes];
    }
    let tag = Box::into_raw(Box::new(Tag { methods: &METHODS, refs: AtomicU32::new(1), pool, place, bytes, kind }));
    // SAFETY: a COM object of ours, its first field its method table; the
    // `IUnknown` made here owns the reference it was made with.
    let unknown = unsafe { IUnknown::from_raw(tag.cast()) };
    // Counted first: the host may release the tag at once on a refusal.
    add(pool, place, bytes);
    // SAFETY: a plain call on a live object; the host takes a reference of
    // its own and releases it when it destroys the object.
    if let Err(e) = unsafe { object.SetPrivateDataInterface(&KEY, &unknown) } {
        // `unknown` goes here and takes the bytes out again.
        if UNTAGGED.fetch_add(1, Ordering::Relaxed) == 0 {
            tracing::warn!(error = %e, pool = pool.name(), bytes, "memory account: a host object takes no private data and is not counted (said once; counted)");
        }
    }
}

/// A counted object's pool, place and bytes: private data of the object, a
/// minimal COM object (its first field the table of `IUnknown`'s three
/// methods) whose last release takes the bytes out.
#[repr(C)]
struct Tag {
    methods: &'static Methods,
    refs: AtomicU32,
    pool: Pool,
    place: Place,
    bytes: u64,
    /// TENSOR: what [`kinds`] counts it under.
    kind: Option<KindKey>,
}

#[repr(C)]
struct Methods {
    query: unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT,
    add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
    release: unsafe extern "system" fn(*mut c_void) -> u32,
}

static METHODS: Methods = Methods { query: Tag::query, add_ref: Tag::add_ref, release: Tag::release };

/// The key of a [`Tag`] in an object's private data.
const KEY: GUID = GUID::from_u128(0x2b7e_41c9_d305_4a86_b1f2_6c0e_93a5_d71b);

impl Tag {
    unsafe extern "system" fn query(this: *mut c_void, iid: *const GUID, out: *mut *mut c_void) -> HRESULT {
        if out.is_null() {
            return windows::Win32::Foundation::E_POINTER;
        }
        // SAFETY: the caller's pointers; `this` is a live `Tag`.
        unsafe {
            if !iid.is_null() && *iid == IUnknown::IID {
                Tag::add_ref(this);
                *out = this;
                return windows::Win32::Foundation::S_OK;
            }
            *out = std::ptr::null_mut();
        }
        windows::Win32::Foundation::E_NOINTERFACE
    }

    unsafe extern "system" fn add_ref(this: *mut c_void) -> u32 {
        // SAFETY: a live `Tag`.
        unsafe { &*this.cast::<Tag>() }.refs.fetch_add(1, Ordering::Relaxed) + 1
    }

    unsafe extern "system" fn release(this: *mut c_void) -> u32 {
        // SAFETY: a live `Tag`.
        let left = unsafe { &*this.cast::<Tag>() }.refs.fetch_sub(1, Ordering::AcqRel) - 1;
        if left == 0 {
            // SAFETY: the last reference: made by `Box::into_raw` in `tag`.
            let tag = unsafe { Box::from_raw(this.cast::<Tag>()) };
            sub(tag.pool as usize, tag.place as usize, tag.bytes);
            if let Some(kind) = tag.kind {
                let mut kinds = kinds_locked();
                if let Some(n) = kinds.get_mut(&kind) {
                    *n = [n[0].saturating_sub(1), n[1].saturating_sub(tag.bytes)];
                    if n[0] == 0 {
                        kinds.remove(&kind);
                    }
                }
            }
        }
        left
    }
}

/// The account as it stands.
pub(crate) struct Account {
    /// Bytes by pool and place.
    pub(crate) pools: [[u64; 2]; N],
    /// The free space of the layer's heaps by place, and of it what is in
    /// the streamed textures' heaps (on the card).
    pub(crate) free: [u64; 2],
    pub(crate) streamed_free: u64,
}

impl Account {
    /// What the layer took at `place`: its pools and its heaps' free space.
    pub(crate) fn total(&self, place: Place) -> u64 {
        self.pools.iter().map(|p| p[place as usize]).sum::<u64>() + self.free[place as usize]
    }

    /// The pools at `place` with bytes, largest first.
    pub(crate) fn largest(&self, place: Place) -> Vec<(Pool, u64)> {
        let mut pools: Vec<(Pool, u64)> =
            POOLS.iter().map(|&p| (p, self.pools[p as usize][place as usize])).filter(|&(_, b)| b > 0).collect();
        pools.sort_by_key(|&(_, b)| std::cmp::Reverse(b));
        pools
    }
}

/// Reads the account: atomics, and D3D12 Memory Allocator's own counts
/// (`crate::texheap::bytes`, under the allocator's budget lock, which it
/// writes only when it asks the system for the budget; no lock of the
/// layer's).
pub(crate) fn now() -> Account {
    let mut pools = [[0u64; 2]; N];
    for (p, bytes) in pools.iter_mut().zip(&BYTES) {
        *p = [0, 1].map(|i| bytes[i].load(Ordering::Relaxed));
    }
    let free_of = |i: usize| HEAPS[i].load(Ordering::Relaxed).saturating_sub(IN_HEAPS[i].load(Ordering::Relaxed));
    let mut free = [free_of(0), free_of(1)];
    let [heaps, taken] = crate::texheap::bytes().unwrap_or_default();
    let streamed_free = heaps.saturating_sub(taken);
    pools[Pool::Streamed as usize][Place::Card as usize] += taken;
    free[Place::Card as usize] += streamed_free;
    let [heaps, taken] = crate::texheap::pc_bytes();
    pools[Pool::Streamed as usize][Place::Pc as usize] += taken;
    free[Place::Pc as usize] += heaps.saturating_sub(taken);
    Account { pools, free, streamed_free }
}

/// The title's write-combined heap's allocator object, 0 until named
/// ([`title_wc_heap`]).
static TITLE_WC_HEAP: AtomicU64 = AtomicU64::new(0);

/// Names the title's write-combined heap's allocator (the object's address;
/// `larp_game::hooks::Capacities::wc_heap_allocator`), for the line's
/// reading of how full that heap is: the title stops at a break when an
/// allocation finds no room in it.
pub fn title_wc_heap(allocator: usize) {
    TITLE_WC_HEAP.store(allocator as u64, Ordering::Relaxed);
}

/// The title's write-combined heap as its allocator counts it: bytes
/// handed out, the heap's size, and the largest allocation made so far.
/// Zeros before the title made the heap.
fn title_wc_heap_use() -> Option<[u64; 3]> {
    let allocator = TITLE_WC_HEAP.load(Ordering::Relaxed) as usize;
    if allocator == 0 {
        return None;
    }
    // SAFETY: a static object of the title's image, named by the build's
    // table; three aligned u64 fields the title writes under its own lock,
    // read here as figures for a log line.
    Some([88, 48, 128].map(|at| unsafe { ((allocator + at) as *const u64).read_volatile() }))
}

/// How often the line is written.
const EVERY: Duration = Duration::from_secs(30);
/// How often the line is written when `LARP_MEM_LOG=1` is set in release builds.
const EVERY_MEM_LOG: Duration = Duration::from_secs(10);

fn mem_log_enabled() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_MEM_LOG").as_deref() == Ok("1"))
}

/// When the line was last written, in milliseconds from [`START`]; whether
/// the card's use was above its budget at the last look.
static START: OnceLock<Instant> = OnceLock::new();
static WRITTEN: AtomicU64 = AtomicU64::new(0);
static OVER: AtomicBool = AtomicBool::new(false);

/// Once a second (the frame line's): writes the account's line every
/// [`EVERY`], and at once when the card's use first passes its budget.
pub(crate) fn second() {
    if all_kinds() {
        static SAID: std::sync::Mutex<Option<Instant>> = std::sync::Mutex::new(None);
        let mut said = SAID.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        if said.is_none_or(|at| at.elapsed() >= Duration::from_secs(60)) {
            *said = Some(Instant::now());
            if let Some(census) = kinds() {
                tracing::info!("{census}");
            }
        }
    }
    let force_info = mem_log_enabled();
    if !force_info && !tracing::enabled!(tracing::Level::DEBUG) {
        return;
    }
    let start = *START.get_or_init(Instant::now);
    let now = start.elapsed().as_millis() as u64;
    let groups = crate::host::host().and_then(|h| h.video_memory_groups());
    let over = groups.is_some_and(|[own, _]| own[1] > own[0]);
    let was_over = OVER.swap(over, Ordering::Relaxed);
    let passed = over && !was_over;
    let every = if force_info { EVERY_MEM_LOG } else { EVERY };
    if !passed && now < WRITTEN.load(Ordering::Relaxed) + every.as_millis() as u64 {
        return;
    }
    WRITTEN.store(now, Ordering::Relaxed);
    line(groups, passed, force_info);
    if tracing::enabled!(tracing::Level::DEBUG) {
        let all = [crate::pieces::census(), crate::poolheap::census(), crate::mips::census(), kinds()];
        for census in all.into_iter().flatten() {
            tracing::debug!("{census}");
        }
    }
}

/// The account's line. The kept mip textures' bytes in it are read under
/// the mip handles' lock (`crate::mips::kept_bytes`): once a line, not by
/// the panel.
fn line(groups: Option<[[u64; 4]; 2]>, passed: bool, as_info: bool) {
    let mb = |b: u64| b >> 20;
    let a = now();
    let kept = crate::mips::kept_bytes();
    let list = |place: Place| {
        a.largest(place)
            .iter()
            .map(|&(p, b)| {
                if p == Pool::Streamed {
                    format!("{} {} (kept mip textures {})", p.name(), mb(b), mb(kept))
                } else {
                    format!("{} {}", p.name(), mb(b))
                }
            })
            .collect::<Vec<_>>()
            .join(", ")
    };
    let card = a.total(Place::Card);
    let system = groups.map_or_else(
        || "the system reports no figures".to_owned(),
        |[own, shared]| {
            format!(
                "the system's count: the card's own memory in use {} of a budget of {}, the PC's shared with the card in \
                 use {} of {}; on the card and in no pool (the runtime's and the driver's, DLSS's, the swap chain, \
                 pipelines, descriptor heaps): {}",
                mb(own[1]),
                mb(own[0]),
                mb(shared[1]),
                mb(shared[0]),
                (own[1] as i64 - card as i64) / (1 << 20)
            )
        },
    );
    let msg = format!(
        "the layer's memory on the host device, MB{}: on the card {}: {}; free in the layer's heaps there {} (of it in the \
         streamed textures' heaps {}); in the PC's memory {}: {}; free in the layer's heaps there {}; {}{}{}{}",
        if passed { ", as the card's use passes its budget" } else { "" },
        mb(card),
        list(Place::Card),
        mb(a.free[0]),
        mb(a.streamed_free),
        mb(a.total(Place::Pc)),
        list(Place::Pc),
        mb(a.free[1]),
        system,
        match title_wc_heap_use() {
            Some([used, size, largest]) if size > 0 => format!(
                "; the title's write-combined heap: {} of {} handed out, its largest allocation {}{}",
                mb(used),
                mb(size),
                mb(largest),
                match crate::wcdemand::figures() {
                    Some(([now, most, outside, refused], [commits, commit_ms, decommits, decommit_ms])) => format!(
                        ", committed for it {} (at most {}), {outside} pages committed for an access outside an \
                         allocation, {refused} commits refused, {commits:.1} commits ({commit_ms:.3} ms) and \
                         {decommits:.1} decommits ({decommit_ms:.3} ms) a frame",
                        mb(now),
                        mb(most)
                    ),
                    None => ", committed whole".to_owned(),
                }
            ),
            _ => String::new(),
        },
        match UNTAGGED.load(Ordering::Relaxed) {
            0 => String::new(),
            n => format!("; {n} objects not counted (they took no private data)"),
        },
        crate::cardmem::line(&a, kept)
    );
    if as_info {
        tracing::info!("{msg}");
    } else {
        tracing::debug!("{msg}");
    }
}
