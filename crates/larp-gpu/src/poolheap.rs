//! The title's alias pool on the host: its resources' host copies share
//! memory where the title has them share physical pages.
//!
//! The title's render targets, the other textures its passes write and its
//! pass-lifetime buffers lie in one reservation, the alias pool, whose
//! address pages show few physical pages: resources whose passes do not
//! overlap are given the same pages.
//! A drive as a Series S had 1,739 MiB of addresses over 360 MiB of pages.
//! A host copy of memory of its own for each resource holds what the
//! addresses come to, not what the pages do: 1,072 MiB for the 530
//! resources used in one run, 1,645 for all 644.
//!
//! Here the pool's resources are placed in one heap, and two of them
//! overlap in it only if the title has them share a physical page. That
//! restriction is what makes the title's own records enough: the title
//! takes a resource into use by a barrier from the undefined layout, with
//! the discard flag or a clear behind it for a texture, and at that barrier
//! puts every resource that shares a page with it back to undefined
//! (`crate::barriers` passes them unchanged), which is what D3D12 asks of
//! resources that share memory. Two resources the title does not have
//! share get no such barriers between them, however far apart their passes
//! are, so they never overlap here. The title's pages cannot be followed
//! page by page: it gives a resource pages that are not next to each
//! other, and a placed resource is one range of its heap. So the layer
//! packs them itself under the restriction, which came to 387 MiB for
//! those 530 resources and 476 for the 644.
//!
//! **Tiled.** A placed resource is one range of its heap, so the packing
//! above held 476-499 MB for 272 MB of the title's pages. Where the host
//! has one heap for any resource and tiled resources of the second tier,
//! the copies are reserved instead and their 64 KiB tiles mapped to the
//! heap's tiles as the title maps its pages ([`tile_layout`], [`map`]):
//! a heap tile for each of the title's pages, each copy's tiles over its
//! pages in address order. The restriction holds tile by tile: a heap tile
//! holds only members that share a page with each other. A copy larger
//! than the title's (a depth and stencil format of 8 bytes for the
//! console's 5) takes tiles past its pages wherever every member there
//! shares with it; what the host refuses to reserve (depth and stencil) is
//! placed whole in the same heap, over the pages of its own. The mappings
//! go to the graphics queue ahead of the next submission's lists
//! ([`send`]). A drive as a Series S: 389 MB for the 644 resources.
//! (larpcity/larp#5693).
//!
//! **The members** are the title's objects at addresses in the pool
//! ([`member`], at `crate::resource` `create_at_address`; [`gone`] at their
//! end). The title places the pool and creates every object of it before
//! any is used, at start-up and again at a frame reset, where it frees the
//! reservation and takes a new one.
//!
//! **The layout** of a reservation is made at the first host copy asked
//! for in it ([`texture`], [`buffer`]): each member's size and alignment
//! from the device, the physical pages under it from `larp_hle`
//! (`crate::regions::pool_pages`), the members packed largest first at the
//! lowest offset where everything they would overlap shares a page with
//! them, and a heap of what that comes to. A host whose heaps hold one kind
//! of resource gets a heap for targets, one for other textures and one for
//! buffers. A member made after the layout, or whose description is not
//! the one laid out, gets memory of its own as before (counted).
//!
//! A placed resource holds its heap (private data), so a layout whose
//! reservation the title freed is dropped here and its heap goes with the
//! last resource in it.
//!
//! TENSOR: **a row of heaps.** The tiles of a pool lie in heaps of 16 MiB one after another
//! ([`Tiled`], [`piece_tiles`]), a member placed whole in one of them. One heap for all of them is
//! 370 MB, and Windows puts a heap that large on a card of 4 GB or in the PC's memory as luck has it,
//! also while the card is empty; one it has moved out does not come back, as no hole that large opens
//! again. A GTX 1650 ran at 4.5 fps with the pool in the PC's memory and at 16 to 19 with it on the
//! card. A heap of 64 MiB or less went onto the card every time, up to a card full to 200 MB. On a full
//! card whose streamed textures lie scattered between other heaps one of two heaps of 32 MiB stayed
//! outside for good, while those of 16 MiB and less all found room, and read at full speed.
//!
//! TENSOR: **a member larger than such a heap** that has to be placed whole gets a heap of its size
//! ([`Row`]), ahead of the others: the depth buffer of the title's 3840x2160 UI plane, 64 MB, made every
//! heap of the row 64 MB. Windows fetches a heap it moved out, or never had room for, back onto a full
//! card only up to some 40 MB, so one new heap of a larger mode stayed in the PC's memory until the game
//! was closed: 27 to 33 ms a frame. Members that share a page with the large one lie over it there as
//! they do in the row: with that heap to itself the pool took 481 MB of the card where 384 do. A layout
//! after a change of mode lies in the heaps of the last one, each in the smallest that holds it
//! ([`Kept`]). `LARP_ALIAS_APART=0`: such a member lies in the row, as before.
//!
//! TENSOR: **a frame reset** (the upscaler's mode changed): the title lays its pool out anew while the
//! host copies of the old one are still let go, over the next frames. New heaps for each held twice
//! the pool (740 MB) on a card that had no room for one: Windows moved what it pleased to the PC's
//! memory, and nothing of it came back (17 fps before, 2 to 4 after, also at the old mode). So the
//! next layout lies in the heaps of the one before ([`Kept`]), with more of them where it is larger.
//! The title has the new pool in the old one's physical pages the same way: it lets a pool go only
//! when the card is done with it.
//!
//! TENSOR: **depth targets no list asks for.** A depth target cannot lie in tiles, so each takes a whole place, used or
//! not. Three of them are larger than 16 MB, with a heap each, and two of the three were asked for in none of eleven
//! layouts in the town and by the sea: the one at the lower address of the two for the title's 3840x2160 interface, 64 MB,
//! and the largest of the shadow maps, 2048x2048, 32 MB. They have no place ([`left_out`]): 358 MB for the same members
//! where 409 were. One that is asked for after all gets memory of its own, as a member made after the layout does.
//! `LARP_ALIAS_LEAVE_OUT=0`: every member has a place, as before.
//!
//! TENSOR: **it stays left out** ([`STAYS_OUT`]). The interface's is what the title's map draws into. With a place from the
//! next layout on, once the map had been open, a change of the upscaler's mode made a second heap of 64 MB on a full card.
//! It lay in the PC's memory from its first frame to the end of the session, with the targets of every frame that lie over
//! it: 70 ms a frame before and 98 after, in the same mode and at as many draws. With memory of its own only the map waits
//! for it. Nor is that worth any room on the card ([`stays_out`]): in the last class, as what no list names, it pushes
//! nothing out. In the class of the targets one room or two were made for it in the seconds after each look at the map, a
//! stop of 0.5 to 1 s each, and three times of four it still lay outside then. And a heap that does not come back is taken
//! for no smaller one ([`fitting`]), so a pool that got a second one is rid of it at the next layout.
//! `LARP_ALIAS_LEFT_STAYS=0` (a live switch, for the next layout and the next such target made): a place from the next
//! layout on, and the class of the targets, as before.
//!
//! Sharing is for a card that has no room for a host copy each
//! (`crate::cardmem::share_pool`); with room, nothing here is used.
//!
//! Lock order: [`STATE`] is taken under a texture's own lock
//! (`crate::resource` `hosted`); a buffer's copy asks for its place with no
//! lock of `crate::shadow`'s held. Under it only the reservations' lock
//! (`crate::regions`) is taken, and `larp_hle`'s table of pages is
//! asked without waiting for it. A place is fixed per member and nothing
//! is reserved by asking: a copy made and let go unused (another thread's
//! was stored first) leaves nothing behind.

use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::sync::atomic::{
    AtomicBool, AtomicU64,
    Ordering::{Acquire, Relaxed, Release},
};
use std::sync::{Arc, Mutex};

use windows::Win32::Graphics::Direct3D12::{
    D3D12_FEATURE_D3D12_OPTIONS, D3D12_FEATURE_DATA_D3D12_OPTIONS, D3D12_HEAP_DESC, D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS,
    D3D12_HEAP_FLAG_ALLOW_ONLY_NON_RT_DS_TEXTURES, D3D12_HEAP_FLAG_ALLOW_ONLY_RT_DS_TEXTURES, D3D12_HEAP_FLAG_NONE,
    D3D12_HEAP_FLAGS, D3D12_HEAP_PROPERTIES, D3D12_HEAP_TYPE_DEFAULT, D3D12_RESOURCE_DESC,
    D3D12_RESOURCE_DIMENSION_BUFFER, D3D12_RESOURCE_DIMENSION_TEXTURE3D, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL,
    D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, D3D12_RESOURCE_HEAP_TIER_2,
    D3D12_TEXTURE_LAYOUT_64KB_UNDEFINED_SWIZZLE,
    D3D12_TILE_MAPPING_FLAG_NONE, D3D12_TILE_RANGE_FLAG_NONE, D3D12_TILE_RANGE_FLAG_SKIP, D3D12_TILE_RANGE_FLAGS,
    D3D12_TILE_REGION_SIZE, D3D12_TILED_RESOURCE_COORDINATE,
    D3D12_TILED_RESOURCES_TIER_2, D3D12_TILED_RESOURCES_TIER_3, ID3D12Heap, ID3D12Resource,
};
use windows::Win32::Graphics::Dxgi::Common::{
    DXGI_FORMAT, DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R10G10B10A2_UNORM, DXGI_FORMAT_R32_UINT, DXGI_FORMAT_R32G8X24_TYPELESS,
};

pub(crate) mod fed;

const PAGE: usize = 64 << 10;

/// A title object at an address of the pool.
struct Member {
    /// The object (several may be made at one address; the last is the
    /// member).
    object: usize,
    placement: u64,
    /// The end of its title memory.
    end: usize,
    /// Its host copy's description (a buffer's: its bytes on 64 KiB), and
    /// the formats a texture's host copy is made castable to
    /// (`crate::formatviews::casts_for`).
    desc: D3D12_RESOURCE_DESC,
    casts: Box<[u32]>,
}

/// Where a member's host copy lies.
struct Place {
    heap: usize,
    offset: u64,
    desc: D3D12_RESOURCE_DESC,
    /// In a layout of tiles: the heap tile of each of its tiles.
    tiles: Option<Arc<[u32]>>,
    /// TENSOR: the bytes it takes, and whether its host copy was asked for ([`census`]).
    size: u64,
    asked: AtomicBool,
}

/// Where a host copy goes ([`texture`], [`buffer_where`]): placed in a heap at an
/// offset, or reserved with its tiles mapped to the heap's tiles named
/// ([`map`]) (larpcity/larp#5693).
pub(crate) enum Where {
    Placed(ID3D12Heap, u64),
    Tiled(Tiled, Arc<[u32]>),
}

/// TENSOR: the heaps the tiles of a layout lie in, as one row of tiles.
#[derive(Clone)]
pub(crate) struct Tiled {
    heaps: Arc<[ID3D12Heap]>,
    row: Row,
}

/// TENSOR: which tiles of a row lie in which heap (module comment): first the heaps made for a member
/// larger than `piece` tiles each, then heaps of `piece` tiles, fewer in the last.
#[derive(Clone, Debug, PartialEq)]
struct Row {
    /// The first tile past each of the large heaps, ascending.
    ends: Arc<[u32]>,
    piece: u32,
}

impl Row {
    /// The heap tile `tile` lies in, the first tile of that heap and the first past it.
    fn heap(&self, tile: u32) -> (usize, u32, u32) {
        let n = self.ends.partition_point(|&end| end <= tile);
        let first = if n == 0 { 0 } else { self.ends[n - 1] };
        if let Some(&end) = self.ends.get(n) {
            return (n, first, end);
        }
        let k = (tile - first) / self.piece;
        let first = first + k * self.piece;
        (n + k as usize, first, first.saturating_add(self.piece))
    }

    /// The tiles of the heaps of a row of `tiles`, in order.
    fn heaps(&self, tiles: u32) -> Vec<u32> {
        let mut out = Vec::new();
        let mut at = 0;
        while at < tiles {
            let (n, first, end) = self.heap(at);
            // (A large heap keeps its size: its member may end short of it.)
            let end = if n < self.ends.len() { end } else { end.min(tiles) };
            out.push(end - first);
            at = end;
        }
        out
    }
}

/// TENSOR: the heaps the newest layout in tiles lies in, with their bytes, for the next one to lie in
/// (module comment); `alignment` as they were made with. `LARP_ALIAS_KEEP=0`: every layout makes its
/// own.
struct Kept {
    heaps: Vec<(ID3D12Heap, u64)>,
    alignment: u64,
}
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Kept {}

static KEPT: Mutex<Option<Kept>> = Mutex::new(None);

fn kept() -> std::sync::MutexGuard<'static, Option<Kept>> {
    KEPT.lock().unwrap_or_else(|e| e.into_inner())
}

/// TENSOR: the priority of the kept heaps that are too large to come back, told again once `LARP_LARGE_STAYS` is turned
/// (`crate::hostmem` `class_of`; asked at each of `crate::room`'s looks).
pub(crate) fn tell_large() {
    static TOLD: AtomicBool = AtomicBool::new(true);
    let last = crate::hostmem::LARGE_STAYS.on();
    if TOLD.swap(last, Relaxed) == last || !alias_pool_high() {
        return;
    }
    let large: Vec<(ID3D12Heap, u64)> =
        kept().iter().flat_map(|k| &k.heaps).filter(|h| h.1 >= crate::hostmem::LARGE).cloned().collect();
    for (heap, bytes) in &large {
        crate::hostmem::keep_on_card(heap, *bytes);
    }
    tracing::info!(heaps = large.len(), last, "alias pool: whether its large heaps are the last to leave the card (LARP_LARGE_STAYS)");
}

/// TENSOR: the heap of the newest layout that is too large to come back onto a full card ([`COMES_BACK`]), with its bytes, and
/// the others, which lie side by side (`crate::room` `whole`). None: it has none, or more than one.
pub(crate) fn large_and_row() -> Option<(ID3D12Heap, u64, Vec<ID3D12Heap>)> {
    let kept = kept();
    let (large, row): (Vec<_>, Vec<_>) = kept.as_ref()?.heaps.iter().cloned().partition(|heap| heap.1 > COMES_BACK);
    let [(large, bytes)] = <[_; 1]>::try_from(large).ok()?;
    Some((large, bytes, row.into_iter().map(|heap| heap.0).collect()))
}

fn keeps() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    crate::heaps::split_pool() && *ON.get_or_init(|| crate::enabled_by_default("LARP_ALIAS_KEEP"))
}

/// TENSOR: the tiles in each heap of a row ([`Row`]) for a layout whose largest member placed whole
/// takes `whole` tiles: `asked` where such a one gets a heap of its size (`apart`), else as many times
/// that as it takes, for it lies in one heap. 0 asked: one heap for all.
fn piece_tiles(whole: u32, asked: u32, apart: bool) -> u32 {
    match asked {
        0 => u32::MAX,
        _ if apart => asked,
        _ => whole.max(1).next_multiple_of(asked),
    }
}

/// TENSOR: the system fetches a heap it moved out, or never had room for, back onto a full card up to some such size.
const COMES_BACK: u64 = 40 << 20;

/// TENSOR: which of the heaps `kept` (their bytes) each of `wanted` lies in: the smallest that holds it
/// and is not taken yet. With `apart` one larger than [`COMES_BACK`], which may lie outside the card for good, is for
/// another such alone.
fn fitting(wanted: &[u64], kept: &[u64], apart: bool) -> Vec<Option<usize>> {
    let mut taken = vec![false; kept.len()];
    let holds = |heap: u64, bytes: u64| heap >= bytes && (!apart || heap <= COMES_BACK || bytes > COMES_BACK);
    wanted
        .iter()
        .map(|&bytes| {
            let n = (0..kept.len()).filter(|&n| !taken[n] && holds(kept[n], bytes)).min_by_key(|&n| (kept[n], n))?;
            taken[n] = true;
            Some(n)
        })
        .collect()
}

/// `LARP_ALIAS_PIECE_MB` in tiles, on 4 MiB (the largest alignment there is); 0: one heap for all.
/// Unless set 16 MiB on a card that shares the pool (`crate::heaps` `split_pool`), 0 on others.
fn asked_piece() -> u32 {
    static TILES: std::sync::OnceLock<u32> = std::sync::OnceLock::new();
    *TILES.get_or_init(|| {
        let asked = std::env::var("LARP_ALIAS_PIECE_MB").ok().and_then(|v| v.trim().parse::<u32>().ok());
        let mb = asked.unwrap_or(if crate::heaps::split_pool() { 16 } else { 0 });
        mb.min(1024).next_multiple_of(4) * ((1 << 20) / PAGE as u32)
    })
}

/// TENSOR: whether the depth targets no list asks for have no place (module comment).
fn leaves_out() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| crate::enabled_by_default("LARP_ALIAS_LEAVE_OUT"))
}

/// The width and height of a depth target ([`large_depth`]).
type Shape = (u64, u32);

/// TENSOR: the shape of a target of depth and stencil (the console's D32S8, 8 bytes a pixel on the host) that is larger than
/// 16 MB: it has a heap of its own.
fn large_depth(desc: &D3D12_RESOURCE_DESC) -> Option<Shape> {
    let one = desc.Dimension != D3D12_RESOURCE_DIMENSION_BUFFER
        && (desc.Flags & D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL).0 != 0
        && desc.Format == DXGI_FORMAT_R32G8X24_TYPELESS
        && (desc.DepthOrArraySize, desc.MipLevels, desc.SampleDesc.Count) == (1, 1, 1);
    (one && depth_bytes(desc) > 16 << 20).then_some((desc.Width, desc.Height))
}

fn depth_bytes(desc: &D3D12_RESOURCE_DESC) -> u64 {
    shape_bytes((desc.Width, desc.Height))
}

fn shape_bytes((width, height): Shape) -> u64 {
    width * u64::from(height) * 8
}

/// TENSOR: which of the large depth targets `depths` (address, shape) have no place: of two of one shape the one at the lower
/// address, and a 2048x2048 one there is once. Not of a shape that was `asked` for all the same (where that counts:
/// [`STAYS_OUT`]), nor where there are more of one: those are the picture's own at a size of 4K.
fn left_out(depths: &[(usize, Shape)], asked: &[Shape]) -> Vec<usize> {
    let spare = |&(address, shape): &(usize, Shape)| {
        let mut alike = depths.iter().filter(|other| other.1 == shape && other.0 != address).map(|other| other.0);
        !asked.contains(&shape)
            && match (alike.next(), alike.next()) {
                (None, _) => shape == (2048, 2048),
                (Some(other), None) => address < other,
                _ => false,
            }
    };
    depths.iter().copied().filter(|depth| spare(depth)).map(|depth| depth.0).collect()
}

/// TENSOR: the shapes of those that were asked for all the same, in this run.
static ASKED_AFTER_ALL: Mutex<Vec<Shape>> = Mutex::new(Vec::new());

/// TENSOR: whether they have no place in later layouts either (module comment).
static STAYS_OUT: crate::live::Live = crate::live::Live::new("LARP_ALIAS_LEFT_STAYS", true);

/// TENSOR: whether the host copy of the member at `address`, which has memory of its own, is among the first to leave the
/// card in use or not: a depth target without a place (module comment) that is too large to come back, whatever room is
/// made for it. (Not the largest of the shadow maps, which a frame of the world may read.)
pub(crate) fn stays_out(address: usize) -> bool {
    if !STAYS_OUT.on() || crate::regions::pool_range_of(address).is_none() {
        return false;
    }
    let placement = crate::regions::pool_placements();
    let g = state();
    let Some(s) = g.as_ref() else { return false };
    s.layouts.iter().any(|l| l.placement == placement && l.left.contains(&address))
        && s.members.get(&address).and_then(|m| large_depth(&m.desc)).is_some_and(|shape| shape_bytes(shape) > COMES_BACK)
}

/// TENSOR: a list uses the depth target of `desc` at `address`, which has no place ([`left_out`]).
fn asked_after_all(address: usize, desc: &D3D12_RESOURCE_DESC) {
    let bytes = depth_bytes(desc);
    note_asked(address, desc, bytes);
    let shape = (desc.Width, desc.Height);
    let mut asked = ASKED_AFTER_ALL.lock().unwrap_or_else(|e| e.into_inner());
    if asked.contains(&shape) {
        return;
    }
    asked.push(shape);
    tracing::info!(
        address = format_args!("{address:#x}"),
        width = shape.0,
        height = shape.1,
        mb = bytes >> 20,
        stays_out = STAYS_OUT.on(),
        "alias pool: a depth target left out of it is used after all: it has memory of its own now (LARP_ALIAS_LEFT_STAYS=0: \
         and a place from the next layout on; LARP_ALIAS_LEAVE_OUT=0: from the first)"
    );
}

fn sets_apart() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| crate::enabled_by_default("LARP_ALIAS_APART"))
}

/// TENSOR: the textures that programs which run only every few frames (`crate::cadence`) leave for the programs of every
/// frame, by width, height, depth and format: the clouds' light from within and their shape, the sky by direction (two), its
/// light from all around, and what of it the air lets through. The title gives their pages to other passes of the same
/// frame, so in a frame between there would be nothing left of them. All are of sizes of its own, whatever the picture's.
const LEFT_FOR_LATER: [(u64, u32, u16, DXGI_FORMAT); 5] = [
    (128, 128, 8, DXGI_FORMAT_R32_UINT),
    (256, 256, 16, DXGI_FORMAT_R8G8B8A8_UNORM),
    (192, 108, 1, DXGI_FORMAT_R32_UINT),
    (32, 32, 1, DXGI_FORMAT_R32_UINT),
    (256, 64, 1, DXGI_FORMAT_R10G10B10A2_UNORM),
];

/// TENSOR: whether the member of `desc` is one of [`LEFT_FOR_LATER`] and gets tiles of its own, 5 MB for all of them.
/// (Another texture of the same shape gets them too: that costs its memory and nothing else.) `LARP_ALIAS_LATER=0`: they
/// share as before, and the programs that write them run in every frame.
fn left_for_later(desc: &D3D12_RESOURCE_DESC) -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    desc.Dimension != D3D12_RESOURCE_DIMENSION_BUFFER
        && (desc.Flags, desc.MipLevels) == (D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, 1)
        && LEFT_FOR_LATER.contains(&(desc.Width, desc.Height, desc.DepthOrArraySize, desc.Format))
        && *ON.get_or_init(|| crate::cadence::on() && crate::enabled_by_default("LARP_ALIAS_LATER"))
}

/// A reservation's layout.
struct Layout {
    range: (usize, usize),
    /// Which placement of the pool it is of
    /// (`crate::regions::pool_placements`).
    placement: u64,
    heaps: Arc<[ID3D12Heap]>,
    /// TENSOR: in a layout of tiles, which of them lie in which heap.
    row: Row,
    places: HashMap<usize, Place>,
    /// TENSOR: the members that have no place ([`left_out`]), by address.
    left: Vec<usize>,
    /// TENSOR: those the title gives a page of to another member too ([`shared`]), by address, with the others'.
    shared: HashMap<usize, Vec<usize>>,
    /// Object-view keys (index AND generation), never host pointers or COM
    /// references. The layout and its heaps can still drop immediately.
    released: Vec<u64>,
}

#[derive(Default)]
struct State {
    /// By address.
    members: BTreeMap<usize, Member>,
    layouts: Vec<Layout>,
    /// Reservations (with their placement) no heap could be made for: not
    /// tried again.
    refused: Vec<(usize, usize, u64)>,
    reset: ResetViews,
}
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for State {}

static STATE: Mutex<Option<State>> = Mutex::new(None);

fn state() -> std::sync::MutexGuard<'static, Option<State>> {
    STATE.lock().unwrap_or_else(|e| e.into_inner())
}

/// Keys from superseded placements only. As in slotfree, allow three submit
/// frames for lists recorded before a reset to reach the queues. The host
/// must still drain those queues before changing any shader-visible slot.
#[derive(Default)]
struct ResetViews {
    after: u64,
    keys: HashSet<u64>,
}

impl ResetViews {
    fn add(&mut self, layout: &mut Layout, placement: u64, frame: u64) {
        if layout.placement < placement && !layout.released.is_empty() {
            self.keys.extend(layout.released.drain(..));
            // Rapid successive resets share a pass after the last one's grace period.
            self.after = self.after.max(frame.saturating_add(3));
        }
    }

    fn take(&mut self, frame: u64, (started, finished): (u64, u64)) -> Option<HashSet<u64>> {
        if self.keys.is_empty() || frame < self.after || started != finished {
            return None;
        }
        Some(std::mem::take(self).keys)
    }
}

/// Fast negative check at each submission. Only written under STATE.
static RESET_AFTER: AtomicU64 = AtomicU64::new(0);

pub(crate) fn reset_due() -> bool {
    let after = RESET_AFTER.load(Acquire);
    after != 0 && crate::frame::current() >= after
}

/// Under the submission lock after settling. Another reset may have
/// extended the wait since reset_due, so recheck while taking the keys.
pub(crate) fn reset_views() -> Option<HashSet<u64>> {
    let mut g = state();
    let keys = g.as_mut()?.reset.take(crate::frame::current(), crate::host::submissions())?;
    RESET_AFTER.store(0, Release);
    Some(keys)
}

/// TENSOR: the views of released title textures that had memory of their own. A slot of a table the title wrote
/// once keeps the texture it showed until it is written again: 63 to 73 MB of the targets of a mode the title
/// had left stayed on the card that way, for half an hour and more. Members of the pool have
/// [`ResetViews`] for the same.
#[derive(Default)]
struct OwnViews {
    /// The frame of the release, the view's key, and with the first of a texture's views its bytes; oldest first.
    keys: VecDeque<(u64, u64, u64)>,
    bytes: u64,
    /// The frame of the last pass.
    last: u64,
    /// The frame the next one fell due at and the last submission sent by then; (0, 0): none did.
    due: (u64, u64),
}

impl OwnViews {
    /// The keys released three frames before `now` or earlier, as [`ResetViews`] waits.
    fn ready(&mut self, now: u64) -> HashSet<u64> {
        let ready = self.keys.partition_point(|&(frame, ..)| frame.saturating_add(3) <= now);
        let taken: Vec<_> = self.keys.drain(..ready).collect();
        self.bytes = self.bytes.saturating_sub(taken.iter().map(|&(.., bytes)| bytes).sum());
        taken.into_iter().map(|(_, key, _)| key).collect()
    }
}

static OWN: Mutex<OwnViews> = Mutex::new(OwnViews { keys: VecDeque::new(), bytes: 0, last: 0, due: (0, 0) });

/// The first frame a pass for them may run at (0: none is owed). Only written under [`OWN`].
static OWN_AFTER: AtomicU64 = AtomicU64::new(0);

/// A pass looks through every slot, so: only for this much memory, so many frames after the title began to let it
/// go (it lets the targets of a mode go over several), and so many after the pass before.
const OWN_WORTH: u64 = 16 << 20;
const OWN_WAIT: u64 = 60;
const OWN_APART: u64 = 600;
const OWN_MOST: usize = 1 << 16;

/// TENSOR: the title released texture `object`, which the host writes and which took `bytes` of its own. To be
/// called ahead of `crate::descriptor::forget`, which ends its views. `LARP_OWN_LET_GO=0`: its slots keep it.
pub(crate) fn own_gone(object: usize, bytes: u64) {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    if !*ON.get_or_init(|| crate::enabled_by_default("LARP_OWN_LET_GO")) {
        return;
    }
    // (Not under OWN: the views have a lock of their own.)
    let keys = crate::descriptor::pool_view_keys(object);
    if keys.is_empty() {
        return;
    }
    let mut own = OWN.lock().unwrap_or_else(|e| e.into_inner());
    let frame = crate::frame::current();
    own.keys.extend(keys.into_iter().enumerate().map(|(i, key)| (frame, key, if i == 0 { bytes } else { 0 })));
    own.bytes += bytes;
    while own.keys.len() > OWN_MOST
        && let Some((.., bytes)) = own.keys.pop_front()
    {
        own.bytes = own.bytes.saturating_sub(bytes);
    }
    if own.bytes >= OWN_WORTH && OWN_AFTER.load(Relaxed) == 0 {
        OWN_AFTER.store((frame + OWN_WAIT).max(own.last + OWN_APART), Release);
    }
}

/// The keys of [`OWN`] whose slots may be cleared now, if a pass is due. Nothing is drained for it, as for the
/// streamed textures let go (`crate::texevents` `lingered`): the lists recorded before a release were all sent
/// three frames later, and the last submission sent as the pass fell due has finished. What a slot lets go of
/// is retired, for the lists sent since. Under the submission lock.
pub(crate) fn own_over() -> Option<HashSet<u64>> {
    let (now, after) = (crate::frame::current(), OWN_AFTER.load(Acquire));
    if after == 0 || now < after {
        return None;
    }
    let (started, finished) = crate::host::submissions();
    let mut own = OWN.lock().unwrap_or_else(|e| e.into_inner());
    if own.due == (0, 0) {
        own.due = (now, started);
    }
    let (frame, sent) = own.due;
    if finished < sent {
        return None;
    }
    own.due = (0, 0);
    own.last = now;
    let keys = own.ready(frame);
    // (What was let go of since waits for a pass of its own.)
    OWN_AFTER.store(if own.bytes >= OWN_WORTH { now + OWN_APART } else { 0 }, Release);
    (!keys.is_empty()).then_some(keys)
}

// Since the start.
const LAID_OUT: usize = 0;
const PLACED_TEXTURES: usize = 1;
const PLACED_BUFFERS: usize = 2;
/// A host copy asked for at a pool address that the layout does not have
/// (made after it), and one whose description is not the one laid out.
const LATE: usize = 3;
const UNLIKE: usize = 4;
/// The pages could not be asked without waiting; a heap was refused; a
/// placement was refused (the caller then makes the copy on its own).
const BUSY: usize = 5;
const NO_HEAP: usize = 6;
const REFUSED: usize = 7;
/// A reserved copy with more tiles than laid out (or that could not hold
/// its heap): made on its own.
const MORE_TILES: usize = 8;
const COUNTS: usize = 9;
static COUNT: [AtomicU64; COUNTS] = [const { AtomicU64::new(0) }; COUNTS];
/// Of the layout made last: members, the bytes of a host copy each, the
/// heaps' bytes.
static LAST: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];

/// The title made `object`, of host description `desc`, at `[address,
/// end)` (a buffer's: its bytes on 64 KiB): a member, if the address is in
/// the pool.
/// `casts`: the formats a texture's host copy is made castable to.
pub(crate) fn member(object: usize, address: usize, end: usize, desc: D3D12_RESOURCE_DESC, casts: Box<[u32]>) {
    if crate::regions::pool_range_of(address).is_none() {
        return;
    }
    let placement = crate::regions::pool_placements();
    state().get_or_insert_with(State::default).members.insert(address, Member { object, placement, end, desc, casts });
}

/// `object` at `address` ended.
pub(crate) fn gone(object: usize, address: usize) {
    let mut g = state();
    let Some(s) = g.as_mut() else { return };
    let Some(member) = s.members.get(&address).filter(|m| m.object == object) else { return };
    let placement = member.placement;
    s.members.remove(&address);
    let matches = |l: &Layout| l.placement == placement && l.places.contains_key(&address);
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    if !s.layouts.iter().any(matches) || !*ON.get_or_init(|| crate::enabled_by_default("LARP_ALIAS_LET_GO")) {
        return;
    }
    // Resource::drop calls us just before descriptor::forget invalidates
    // the object's views. Never take the view table lock under STATE.
    drop(g);
    let keys = crate::descriptor::pool_view_keys(object);
    if !keys.is_empty()
        && let Some(s) = state().as_mut()
        && let Some(layout) = s.layouts.iter_mut().find(|l| matches(l))
    {
        layout.released.extend(keys);
    }
}

/// TENSOR: whether the title gives memory of the member at `address` to another one too: what a pass leaves there is gone
/// once the other's has run, in the same frame. `None`: no member of a pool that is laid out.
pub(crate) fn shared(address: usize) -> Option<bool> {
    crate::regions::pool_range_of(address)?;
    let placement = crate::regions::pool_placements();
    let g = state();
    let layout = g.as_ref()?.layouts.iter().find(|l| l.placement == placement && l.places.contains_key(&address))?;
    Some(layout.shared.contains_key(&address))
}

/// TENSOR: the member `address` lies in: where it begins, what it is, and those the title gives a page of it to as well.
pub(crate) fn told_of(address: usize) -> Option<(usize, String, Vec<(usize, String)>)> {
    crate::regions::pool_range_of(address)?;
    let g = state();
    let members = &g.as_ref()?.members;
    let name = |at: usize, m: &Member| {
        let d = &m.desc;
        let what = if d.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER {
            format!("buffer {} KB", d.Width >> 10)
        } else {
            format!("{}x{}x{}:{} format {} flags {:#x}", d.Width, d.Height, d.DepthOrArraySize, d.MipLevels, d.Format.0, d.Flags.0)
        };
        format!("{at:#x} {what}")
    };
    let (&at, member) = members.range(..=address).next_back().filter(|(_, m)| address < m.end)?;
    let layout = g.as_ref()?.layouts.iter().rfind(|l| l.places.contains_key(&at));
    let others = layout.and_then(|l| l.shared.get(&at)).into_iter().flatten();
    let others = others.filter_map(|other| Some((*other, name(*other, members.get(other)?)))).collect();
    Some((at, name(at, member), others))
}

/// Where the host copy of the texture at `address`, of host description
/// `desc`, goes: placed in a heap or reserved with its tiles mapped
/// (larpcity/larp#5693). `None`: it is made with memory of its own.
pub(crate) fn texture(address: usize, desc: &D3D12_RESOURCE_DESC) -> Option<Where> {
    let found = place(address, desc);
    if found.is_some() {
        COUNT[PLACED_TEXTURES].fetch_add(1, Relaxed);
    }
    found
}

/// As [`texture`], for the host copy of the buffer at `address` of `size`
/// bytes (on 64 KiB) (larpcity/larp#5693).
pub(crate) fn buffer_where(address: usize, size: u64) -> Option<Where> {
    let found = place(address, &buffer_desc(size));
    if found.is_some() {
        COUNT[PLACED_BUFFERS].fetch_add(1, Relaxed);
    }
    found
}

/// A placement the host refused: the caller made the copy on its own.
pub(crate) fn refused() {
    COUNT[REFUSED].fetch_add(1, Relaxed);
}

/// `resource`, placed in `heap`, holds it until the host destroys it.
/// `false` where it cannot be made to (said once): the caller lets the
/// resource go and makes the copy on its own.
/// `LARP_ALIAS_INIT` (on; `0` turns it off): each texture placed in the pool's heap is
/// initialised (a barrier from the undefined layout to the one it was made in, with the
/// discard flag) on the graphics queue ahead of the first submission after it was made
/// ([`to_init`], `crate::host` `pool_init_send`). D3D12 asks it of a placed target or depth
/// texture before its first use; a committed one comes ready. The title, whose pool memory
/// on the console needs nothing of the sort, takes a target into use at its first frame with
/// no discard. On cards under 10 GB (the pool shared) the card was lost at the world's first
/// frames in 12 of 62 runs without it and 0 of 25 with it, the frame times alike.
/// From clancy-larp 6944a2d / 848fdc1 (ka1qux), GPL-3.0.
pub(crate) fn init_on() -> bool {
    static ON: std::sync::LazyLock<bool> = std::sync::LazyLock::new(|| {
        let on = std::env::var("LARP_ALIAS_INIT").as_deref().map(str::trim) != Ok("0");
        if !on {
            tracing::info!("alias pool: members placed in its heap are not initialised ahead of their first use (LARP_ALIAS_INIT=0)");
        }
        on
    });
    *ON
}

/// Textures placed in the pool's heap and not initialised yet, with the host layout each
/// was made in ([`init_on`]).
static TO_INIT: std::sync::Mutex<Vec<(ID3D12Resource, u32)>> = std::sync::Mutex::new(Vec::new());

/// Texture `texture`, just placed in the pool's heap in host layout `layout`, is
/// initialised ahead of the next submission ([`init_on`]).
pub(crate) fn to_init(texture: &ID3D12Resource, layout: u32) {
    TO_INIT.lock().unwrap_or_else(|e| e.into_inner()).push((texture.clone(), layout));
}

/// The textures [`to_init`] gave since the last call.
pub(crate) fn take_to_init() -> Vec<(ID3D12Resource, u32)> {
    let mut all = TO_INIT.lock().unwrap_or_else(|e| e.into_inner());
    if all.is_empty() {
        return Vec::new();
    }
    std::mem::take(&mut *all)
}

pub(crate) fn hold(resource: &ID3D12Resource, heap: &ID3D12Heap) -> bool {
    hold_as(resource, heap, 0)
}

/// The heaps' place in a texture's private data:
/// {8E0B2F64-6C1D-4E57-9A33-51D0C7A4E2B9}, and those after it.
const KEY: u128 = 0x8e0b2f64_6c1d_4e57_9a33_51d0c7a4e2b9;

/// TENSOR: whether `resource` lies in heaps of the pool's ([`hold`]): it has no memory of its own.
pub(crate) fn lies_in(resource: &ID3D12Resource) -> bool {
    let mut size = 0u32;
    // SAFETY: a plain query of a live object: only the size of what it holds is asked for.
    unsafe { resource.GetPrivateData(&windows::core::GUID::from_u128(KEY), &mut size, None) }.is_ok() && size != 0
}

/// TENSOR: as [`hold`], for the `n`th of the heaps it holds ([`parts`]).
fn hold_as(resource: &ID3D12Resource, heap: &ID3D12Heap, n: usize) -> bool {
    let key = windows::core::GUID::from_u128(KEY + n as u128);
    // SAFETY: a plain call on a live object; the host takes a reference of
    // its own to the heap and releases it when it destroys the resource.
    match unsafe { resource.SetPrivateDataInterface(&key, heap) } {
        Ok(()) => true,
        Err(e) => {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| tracing::warn!(error = %e, "alias pool: a resource placed in its heap could not be made to hold the heap: made on its own (said once)"));
            false
        }
    }
}

/// The description of a host buffer of `size` bytes, as
/// `Host::uav_buffer_from` makes it.
pub(crate) fn buffer_desc(size: u64) -> D3D12_RESOURCE_DESC {
    use windows::Win32::Graphics::Direct3D12::{D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, D3D12_TEXTURE_LAYOUT_ROW_MAJOR};
    use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
    D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: size.max(1),
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        ..Default::default()
    }
}

fn same(a: &D3D12_RESOURCE_DESC, b: &D3D12_RESOURCE_DESC) -> bool {
    (a.Dimension, a.Width, a.Height, a.DepthOrArraySize, a.MipLevels, a.Format, a.SampleDesc.Count, a.SampleDesc.Quality, a.Flags)
        == (b.Dimension, b.Width, b.Height, b.DepthOrArraySize, b.MipLevels, b.Format, b.SampleDesc.Count, b.SampleDesc.Quality, b.Flags)
}

fn place(address: usize, desc: &D3D12_RESOURCE_DESC) -> Option<Where> {
    let range = crate::regions::pool_range_of(address)?;
    if !crate::cardmem::share_pool() {
        return None;
    }
    let placement = crate::regions::pool_placements();
    let mut g = state();
    let s = g.as_mut()?;
    if !s.layouts.iter().any(|l| l.range == range && l.placement == placement) {
        // The layouts of placements before this one go, and of reservations
        // the title freed: their heaps stay with what is still placed in
        // them.
        let live = crate::regions::pool_ranges();
        let frame = crate::frame::current();
        s.layouts.retain_mut(|l| {
            s.reset.add(l, placement, frame);
            l.placement == placement && live.contains(&l.range)
        });
        RESET_AFTER.store(s.reset.after, Release);
        s.refused.retain(|r| r.2 == placement && live.contains(&(r.0, r.1)));
        if s.refused.contains(&(range.0, range.1, placement)) {
            return None;
        }
        // TENSOR: the kept heaps are for this layout only where no other lies in them.
        let alone = s.layouts.is_empty();
        let began = std::time::Instant::now();
        let layout = lay_out(&s.members, range, placement, alone);
        crate::changeline::laid_out(began.elapsed());
        match layout {
            Ok(layout) => s.layouts.push(layout),
            Err(Why::Busy) => {
                COUNT[BUSY].fetch_add(1, Relaxed);
                return None;
            }
            Err(Why::NoHeap) => {
                COUNT[NO_HEAP].fetch_add(1, Relaxed);
                s.refused.push((range.0, range.1, placement));
                return None;
            }
        }
    }
    let layout = s.layouts.iter().find(|l| l.range == range && l.placement == placement)?;
    let Some(place) = layout.places.get(&address) else {
        COUNT[LATE].fetch_add(1, Relaxed);
        // (Not another object the title made there since.)
        if layout.left.contains(&address) && large_depth(desc).is_some() {
            asked_after_all(address, desc);
        }
        return None;
    };
    if !same(&place.desc, desc) {
        COUNT[UNLIKE].fetch_add(1, Relaxed);
        return None;
    }
    if !place.asked.swap(true, Relaxed) {
        note_asked(address, &place.desc, place.size);
    }
    Some(match &place.tiles {
        Some(tiles) => Where::Tiled(Tiled { heaps: layout.heaps.clone(), row: layout.row.clone() }, tiles.clone()),
        None => Where::Placed(layout.heaps[place.heap].clone(), place.offset),
    })
}

/// TENSOR: for the bench. `LARP_ALIAS_ASKED_TO=<file>` holds the members whose host copies were asked for, in that
/// order, each with the frame it was asked for in.
fn note_asked(address: usize, d: &D3D12_RESOURCE_DESC, size: u64) {
    static TO: std::sync::OnceLock<Option<std::ffi::OsString>> = std::sync::OnceLock::new();
    if let Some(to) = TO.get_or_init(|| std::env::var_os("LARP_ALIAS_ASKED_TO")) {
        use std::io::Write;
        let _ = std::fs::OpenOptions::new().create(true).append(true).open(to).and_then(|mut file| {
            writeln!(
                file,
                "{address:#x}\t{}\t{}x{}x{}\t{}\t{:#x}\t{}",
                crate::frame::current(),
                d.Width,
                d.Height,
                d.MipLevels,
                d.Format.0,
                d.Flags.0,
                size
            )
        });
    }
}

/// The bytes a reserved texture of `desc` takes in tiles (as the host lays
/// it out in 64 KiB tiles of undefined swizzle).
fn tiled_size(host: &crate::host::Host, desc: &D3D12_RESOURCE_DESC) -> Option<u64> {
    let desc = reserved_desc(desc);
    // SAFETY: a plain query on a live device.
    let info = unsafe { host.device.GetResourceAllocationInfo(0, &[desc]) };
    (info.SizeInBytes != u64::MAX && info.Alignment != 0).then_some(info.SizeInBytes)
}

/// `desc` as a reserved resource is made: a texture in 64 KiB tiles.
pub(crate) fn reserved_desc(desc: &D3D12_RESOURCE_DESC) -> D3D12_RESOURCE_DESC {
    let mut desc = *desc;
    if desc.Dimension != D3D12_RESOURCE_DIMENSION_BUFFER {
        desc.Layout = D3D12_TEXTURE_LAYOUT_64KB_UNDEFINED_SWIZZLE;
    }
    desc.Alignment = 0;
    desc
}

/// Mappings to send ahead of the next submission's lists ([`send`]): each
/// resource, its heap, the heap's tile ranges (first, count) its tiles go
/// to in order, and its tiles.
struct Mapping {
    resource: ID3D12Resource,
    heap: ID3D12Heap,
    ranges: Vec<(u32, u32)>,
    /// TENSOR: for each range whether its tiles lie in another heap, so this mapping leaves them
    /// alone ([`parts`]); empty: none do.
    skips: Vec<bool>,
    /// TENSOR: the first of the resource's tiles, and the heap they lie in until this has run ([`fed`]).
    at: u32,
    tiles: u32,
    old: Option<ID3D12Heap>,
}
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Mapping {}

static MAPPINGS: Mutex<Vec<Mapping>> = Mutex::new(Vec::new());
static MAPPINGS_DUE: AtomicBool = AtomicBool::new(false);

/// The heap tiles `tiles` names, as ranges of tiles next to each other.
fn ranges(tiles: &[u32]) -> Vec<(u32, u32)> {
    let mut out: Vec<(u32, u32)> = Vec::new();
    for &t in tiles {
        match out.last_mut() {
            Some((first, count)) if *first + *count == t => *count += 1,
            _ => out.push((t, 1)),
        }
    }
    out
}

/// TENSOR: what of a resource's tiles lies in one heap of a row ([`Tiled`]): the heap, the ranges of all
/// of the resource's tiles in their order (first in that heap, count), and for each range whether its
/// tiles lie in another heap (its first is then 0); empty where none do.
#[derive(Debug, PartialEq)]
struct Part {
    heap: usize,
    ranges: Vec<(u32, u32)>,
    skips: Vec<bool>,
}

/// TENSOR: the tiles `tiles` names of `row`, by heap.
fn parts(tiles: &[u32], row: &Row) -> Vec<Part> {
    // (heap, first tile in it, count); a run that goes on into the next heap is cut there.
    let mut runs: Vec<(usize, u32, u32)> = Vec::new();
    for (mut first, mut count) in ranges(tiles) {
        while count > 0 {
            let (heap, from, end) = row.heap(first);
            let here = count.min(end - first);
            runs.push((heap, first - from, here));
            first += here;
            count -= here;
        }
    }
    let mut heaps: Vec<usize> = runs.iter().map(|r| r.0).collect();
    heaps.sort_unstable();
    heaps.dedup();
    if let [heap] = heaps[..] {
        let ranges = runs.iter().map(|&(_, first, count)| (first, count)).collect();
        return vec![Part { heap, ranges, skips: Vec::new() }];
    }
    heaps
        .iter()
        .map(|&heap| {
            let (ranges, skips) = runs
                .iter()
                .map(|&(there, first, count)| {
                    let here = there == heap;
                    ((if here { first } else { 0 }, count), !here)
                })
                .unzip();
            Part { heap, ranges, skips }
        })
        .collect()
}

/// Reserved `resource` ([`Where::Tiled`]) gets its tiles mapped to the
/// tiles of `row` that `tiles` names, on the graphics queue ahead of the next
/// submission's lists ([`send`]), and holds their heaps ([`hold`]). `false`
/// where it has more tiles than laid out, or cannot hold a heap: the
/// caller lets it go and makes the copy on its own.
pub(crate) fn map(resource: &ID3D12Resource, row: &Tiled, tiles: &[u32]) -> bool {
    let Some(host) = crate::host::host() else { return false };
    let mut count = 0u32;
    // SAFETY: a plain query on a live reserved resource; only the count is
    // asked for.
    unsafe { host.device.GetResourceTiling(resource, Some(&mut count), None, None, None, 0, std::ptr::null_mut()) };
    let parts = if count as usize > tiles.len() { Vec::new() } else { parts(&tiles[..count as usize], &row.row) };
    if parts.is_empty() || !parts.iter().enumerate().all(|(n, part)| hold_as(resource, &row.heaps[part.heap], n)) {
        COUNT[MORE_TILES].fetch_add(1, Relaxed);
        return false;
    }
    MAPPINGS.lock().unwrap_or_else(|e| e.into_inner()).extend(parts.into_iter().map(|part| Mapping {
        resource: resource.clone(),
        heap: row.heaps[part.heap].clone(),
        ranges: part.ranges,
        skips: part.skips,
        at: 0,
        tiles: count,
        old: None,
    }));
    MAPPINGS_DUE.store(true, Release);
    true
}

/// The mappings made since the last submission ([`map`]), on the graphics
/// queue ahead of this one's lists (`Host::submit`, as `crate::sparse`'s):
/// new mappings, which nothing sent before reaches.
pub(crate) fn send(host: &crate::host::Host) {
    if !MAPPINGS_DUE.swap(false, Acquire) {
        return;
    }
    let mut mappings = std::mem::take(&mut *MAPPINGS.lock().unwrap_or_else(|e| e.into_inner()));
    if mappings.is_empty() {
        return;
    }
    host.tiles_send(false, |queue| {
        for m in &mappings {
            let first = [D3D12_TILED_RESOURCE_COORDINATE { X: m.at, ..Default::default() }];
            let size = [D3D12_TILE_REGION_SIZE { NumTiles: m.tiles, UseBox: false.into(), ..Default::default() }];
            let starts: Vec<u32> = m.ranges.iter().map(|r| r.0).collect();
            let counts: Vec<u32> = m.ranges.iter().map(|r| r.1).collect();
            let flags: Vec<D3D12_TILE_RANGE_FLAGS> = m
                .skips
                .iter()
                .map(|&skip| if skip { D3D12_TILE_RANGE_FLAG_SKIP } else { D3D12_TILE_RANGE_FLAG_NONE })
                .collect();
            // SAFETY: our queue, a live reserved resource and heap; one
            // region of every tile of the resource, from its first, in the
            // resource's tile order; ranges as many as their arrays, inside
            // the heap (laid out so).
            unsafe {
                queue.UpdateTileMappings(
                    &m.resource,
                    1,
                    Some(first.as_ptr()),
                    Some(size.as_ptr()),
                    &m.heap,
                    starts.len() as u32,
                    (!flags.is_empty()).then_some(flags.as_ptr()),
                    Some(starts.as_ptr()),
                    Some(counts.as_ptr()),
                    D3D12_TILE_MAPPING_FLAG_NONE,
                );
            }
        }
    });
    // Signal `tiles_fence` on the graphics queue after all alias-pool tile
    // mappings so the copy queue (`Host::copies_behind_tiles` in `small_send`)
    // waits for both the tile mappings and any earlier graphics flights using
    // those physical tiles before copying into a newly mapped tiled buffer.
    host.geometry_tiles_sent();
    // TENSOR: until this submission (counted started) has finished: a copy another thread's was stored ahead of
    // (`crate::shadow` `lost`) and a heap that was not filled (`fed_for`) are let go with no wait of their own, and with
    // them the heaps they alone hold. (A resource's mappings lie side by side; it holds its heaps, [`hold_as`].)
    for old in mappings.iter_mut().filter_map(|mapping| mapping.old.take()) {
        crate::host::retire(old);
    }
    mappings.dedup_by(|a, b| a.resource == b.resource);
    for mapping in mappings {
        crate::host::retire(mapping.resource);
    }
}

/// TENSOR: whether a [`fed_row`] was made whose tiles the copy queue has not waited for yet: true once.
pub(crate) fn fed_row_due() -> bool {
    FED_ROW_DUE.load(Acquire) && FED_ROW_DUE.swap(false, Acquire)
}

static FED_ROW_DUE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// TENSOR: `LARP_FED_HEAP_PIECE_MB` in tiles, on 4 MiB: the heaps of [`fed_row`]; 0: one heap for the whole.
/// Unless set 4 MiB on a card under 10 GB, 0 on others. (On a card a long drive had filled, 44 of 44 heaps of 4 MB
/// found a range, 2 of 22 of 8 and none of 11 of 16.)
fn fed_piece() -> u32 {
    static TILES: std::sync::OnceLock<u32> = std::sync::OnceLock::new();
    *TILES.get_or_init(|| {
        let asked = std::env::var("LARP_FED_HEAP_PIECE_MB").ok().and_then(|v| v.trim().parse::<u32>().ok());
        let mb = asked.unwrap_or(if crate::heaps::split_card() { 4 } else { 0 });
        mb.min(64).next_multiple_of(4) * ((1 << 20) / PAGE as u32)
    })
}

/// TENSOR: the title's graphics heap in the card's memory (`crate::heapfeed`), `size` bytes on 64 KiB, over a row
/// of heaps as the alias pool's (module comment, "a row of heaps") in place of one of 174 MB, and the row
/// ([`buffer_over`]). Every draw reads it. In one heap it lay in the PC's memory while a GTX 1650 was over its
/// budget, and stayed there: every 0.8 s Windows cleared some 400 MB of the card for it and put them back, 12 to 21 ms
/// each time, and no range of its size opened: 214 to 230 ms a frame where 112 to 119 had been before it left. New
/// heaps, so its bytes are zeros. The row is [`fed`]'s, and so is every further buffer over it. `None`: the caller makes
/// one heap.
pub(crate) fn fed_row(host: &crate::host::Host, size: u64) -> Option<ID3D12Resource> {
    let piece = fed_piece();
    if piece == 0 || size == 0 || !size.is_multiple_of(PAGE as u64) || !lies_in_tiles(host) {
        return None;
    }
    let row = heaps_in_row(host, crate::hostmem::Pool::FedHeap, size, piece, "the title's graphics heap")?;
    let buffer = buffer_over(host, &row, 0, size)?;
    fed::begun(&buffer, &row, u32::try_from(size / PAGE as u64).ok()?);
    FED_ROW_DUE.store(true, Release);
    tracing::info!(
        heaps = row.heaps.len(),
        piece_mb = piece >> 4,
        "fed graphics heap: a reserved buffer of {} MB over a row of heaps (LARP_FED_HEAP_PIECE_MB; 0: one heap)",
        size >> 20
    );
    Some(buffer)
}

/// TENSOR: whether a buffer may lie in tiles over heaps of ours. (Measured on Windows NVIDIA only, as [`lay_out`]'s.)
fn lies_in_tiles(host: &crate::host::Host) -> bool {
    static MAY: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *MAY.get_or_init(|| {
        let mut options = D3D12_FEATURE_DATA_D3D12_OPTIONS::default();
        // SAFETY: a plain query into a structure of the size given.
        let asked = unsafe {
            host.device.CheckFeatureSupport(
                D3D12_FEATURE_D3D12_OPTIONS,
                (&raw mut options).cast(),
                size_of::<D3D12_FEATURE_DATA_D3D12_OPTIONS>() as u32,
            )
        };
        asked.is_ok()
            && options.TiledResourcesTier.0 >= D3D12_TILED_RESOURCES_TIER_2.0
            && !host.is_amd()
            && !crate::host::on_wine()
    })
}

/// TENSOR: new heaps of `piece` tiles for a buffer of `size` bytes, side by side in tiles, each made onto the card
/// (`crate::hostmem::create_heap`) and zeroed, as a committed buffer is.
fn heaps_in_row(host: &crate::host::Host, pool: crate::hostmem::Pool, size: u64, piece: u32, what: &str) -> Option<Tiled> {
    let row = Row { ends: Arc::from(Vec::new()), piece };
    let mut heaps: Vec<ID3D12Heap> = Vec::new();
    for tiles in row.heaps(u32::try_from(size.div_ceil(PAGE as u64)).ok()?) {
        let desc = D3D12_HEAP_DESC {
            SizeInBytes: u64::from(tiles) * PAGE as u64,
            Properties: D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() },
            Alignment: 0,
            Flags: D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS,
        };
        let heap = crate::hostmem::create_heap(&host.device, &desc, crate::hostmem::heap_stays(pool))
            .inspect_err(|error| tracing::warn!(%error, what, "no row of heaps for it: one heap"))
            .ok()?;
        crate::hostmem::heap(pool, &heap);
        crate::host::name(&heap, || format!("{what}, heap {}", heaps.len()));
        heaps.push(heap);
    }
    Some(Tiled { heaps: heaps.into(), row })
}

/// TENSOR: a buffer of `size` bytes for title memory the GPU owns, of 16 MB and more, reserved over a row of 4 MB heaps
/// where the card is small. The title makes two such (45 and 24 MB) anew at every frame reset. Committed, the 45 MB came
/// to lie in the PC's memory at six resets of six on a GTX 1650, for want of a range of that size on the card, and a
/// frame took 7 ms longer until Windows found one: 4 to 5 seconds, once not at all. `LARP_COPIES_IN_PIECES=0` (a live
/// switch), or none made: committed, as before.
pub(crate) fn owned_in_pieces(size: u64) -> Option<ID3D12Resource> {
    static ON: crate::live::Live = crate::live::Live::new("LARP_COPIES_IN_PIECES", true);
    const LEAST: u64 = 16 << 20;
    const PIECE: u32 = 64;
    if size < LEAST || !crate::heaps::split_card() || !ON.on() {
        return None;
    }
    let host = crate::host::host()?;
    let size = size.next_multiple_of(PAGE as u64);
    if !lies_in_tiles(host) {
        return None;
    }
    // TENSOR: (The title makes them anew at a reset with the size they had.)
    if let Some(buffer) = crate::recycle::buffer(size) {
        tracing::info!(mb = size >> 20, "host copy: a large buffer of the GPU's from before the change of the mode");
        return Some(buffer);
    }
    let row = heaps_in_row(host, crate::hostmem::Pool::Copies, size, PIECE, "title memory, the GPU's")?;
    let buffer = host.owned_title_buffer_reserved(size)?;
    let tiles: Vec<u32> = (0..u32::try_from(size / PAGE as u64).ok()?).collect();
    if !map(&buffer, &row, &tiles) {
        return None;
    }
    tracing::info!(mb = size >> 20, heaps = row.heaps.len(), "host copy: a large buffer of the GPU's over a row of heaps");
    Some(buffer)
}

/// TENSOR: whether `buffer`, of `size` bytes, may be one of [`owned_in_pieces`]: over heaps of its own.
pub(crate) fn in_pieces(buffer: &ID3D12Resource, size: u64) -> bool {
    size >= 16 << 20 && lies_in(buffer)
}

/// TENSOR: a buffer that shows `bytes` (on 64 KiB) of what lies in `row`, from its tile `first` on. It takes no
/// memory. Its tiles are mapped ahead of the next submission's lists ([`send`]).
pub(crate) fn buffer_over(host: &crate::host::Host, row: &Tiled, first: u32, bytes: u64) -> Option<ID3D12Resource> {
    let buffer = host.uav_buffer_reserved(bytes)?;
    let tiles: Vec<u32> = (first..first + u32::try_from(bytes.div_ceil(PAGE as u64)).ok()?).collect();
    map(&buffer, row, &tiles).then_some(buffer)
}

enum Why {
    Busy,
    NoHeap,
}

/// Which heap a resource of `desc` goes in on a host whose heaps hold one
/// kind: targets, other textures, buffers.
fn kind(desc: &D3D12_RESOURCE_DESC) -> usize {
    if desc.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER {
        2
    } else if (desc.Flags & (D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL)).0 != 0 {
        0
    } else {
        1
    }
}

/// The layout of reservation `range`, the pool's `placement`th, for
/// `members` (module comment). `alone`: no other layout there is, so it may lie in the kept heaps.
fn lay_out(members: &BTreeMap<usize, Member>, range: (usize, usize), placement: u64, alone: bool) -> Result<Layout, Why> {
    let host = crate::host::host().ok_or(Why::NoHeap)?;
    let pages = crate::regions::pool_pages(range.0, range.1).ok_or(Why::Busy)?;
    // (The pages come in address order.)
    let under = |from: usize, to: usize| {
        let first = pages.partition_point(|p| p.0 < from & !(PAGE - 1));
        pages[first..].iter().take_while(move |p| p.0 < to).map(|p| p.1)
    };
    struct One {
        address: usize,
        desc: D3D12_RESOURCE_DESC,
        size: u64,
        alignment: u64,
        heap: usize,
        /// Console byte span and per-page sub-ranges (`larpcity/larp#1816`).
        bytes: u64,
        spans: Vec<([usize; 2], usize, usize)>,
    }
    let mut options = D3D12_FEATURE_DATA_D3D12_OPTIONS::default();
    // SAFETY: a plain query into a structure of the size given.
    let one_heap = unsafe {
        host.device.CheckFeatureSupport(
            D3D12_FEATURE_D3D12_OPTIONS,
            (&raw mut options).cast(),
            size_of::<D3D12_FEATURE_DATA_D3D12_OPTIONS>() as u32,
        )
    }
    .is_ok()
        && options.ResourceHeapTier.0 >= D3D12_RESOURCE_HEAP_TIER_2.0;
    // Tiles (module comment, "Tiled"): one heap of any resource, every tile
    // of a reserved texture mapped (3D textures need the third tier).
    let tier = options.TiledResourcesTier.0;
    // (Measured on Windows NVIDIA only: AMD and Wine keep the placed layout
    // until they are tried, CONTRIBUTING.md Rule 2.)
    let tiled = alias_tiled() && one_heap && tier >= D3D12_TILED_RESOURCES_TIER_2.0 && !host.is_amd() && !crate::host::on_wine();
    // TENSOR: (Of those with pages. In the placed layout, which was not measured, every member has its place.)
    let left: Vec<usize> = if tiled && leaves_out() {
        let depths: Vec<(usize, Shape)> = members
            .range(range.0..range.1)
            .filter_map(|(&address, m)| Some((address, large_depth(&m.desc)?)).filter(|_| under(address, m.end).next().is_some()))
            .collect();
        let asked = ASKED_AFTER_ALL.lock().unwrap_or_else(|e| e.into_inner());
        left_out(&depths, if STAYS_OUT.on() { &[] } else { &asked })
    } else {
        Vec::new()
    };
    let mut ones: Vec<One> = Vec::new();
    let mut by_page: HashMap<[usize; 2], Vec<usize>> = HashMap::new();
    // Each member's pages, in address order, each once.
    let mut pages_of: Vec<Vec<[usize; 2]>> = Vec::new();
    // TENSOR: how many pages those of [`LEFT_FOR_LATER`] have (named from the last number down: the HDR textures that are
    // parted below count theirs from 0 up).
    let mut later = 0;
    for (&address, m) in members.range(range.0..range.1) {
        // One the title gave no pages has no memory of the pool's.
        let mut its: Vec<[usize; 2]> = Vec::new();
        for page in under(address, m.end) {
            if !its.contains(&page) {
                its.push(page);
            }
        }
        if its.is_empty() || left.contains(&address) {
            continue;
        }
        if tiled && left_for_later(&m.desc) {
            for page in &mut its {
                *page = [OWN_PAGE, usize::MAX - later];
                later += 1;
            }
        }
        let (size, alignment) = if m.desc.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER {
            (m.desc.Width.next_multiple_of(PAGE as u64), PAGE as u64)
        } else {
            // SAFETY: a plain query on a live device.
            let info = unsafe { host.device.GetResourceAllocationInfo(0, &[m.desc]) };
            if info.SizeInBytes == u64::MAX || info.Alignment == 0 {
                continue;
            }
            // What it takes made castable, where the host says: no less
            // than that; and laid out in tiles, where tiles are used.
            let castable = castable_info(host, &m.desc, &m.casts);
            let in_tiles = tiled.then(|| tiled_size(host, &m.desc)).flatten();
            (
                info.SizeInBytes.max(castable.map_or(0, |c| c.0)).max(in_tiles.unwrap_or(0)),
                info.Alignment.max(castable.map_or(0, |c| c.1)).max(PAGE as u64),
            )
        };
        for &page in &its {
            by_page.entry(page).or_default().push(ones.len());
        }
        pages_of.push(its);
        let first = pages.partition_point(|p| p.0 < address & !(PAGE - 1));
        let spans = pages[first..]
            .iter()
            .take_while(|p| p.0 < m.end)
            .map(|p| (p.1, address.max(p.0) - p.0, m.end.min(p.0 + PAGE) - p.0))
            .collect();
        ones.push(One {
            address,
            desc: m.desc,
            size,
            alignment,
            heap: if one_heap { 0 } else { kind(&m.desc) },
            bytes: (m.end - address) as u64,
            spans,
        });
    }
    // TENSOR: for the bench. `LARP_ALIAS_LAYOUT_TO=<file>` holds the members with the numbers of their pages, to try
    // layouts on (all of them with `LARP_ALIAS_LEAVE_OUT=0`).
    if let Some(to) = std::env::var_os("LARP_ALIAS_LAYOUT_TO") {
        let mut numbers: HashMap<[usize; 2], usize> = HashMap::new();
        let mut text = String::from("address\tformat\twidth\theight\tdepth\tlevels\tflags\tdimension\tsize\talignment\tbytes\tpages\n");
        for (one, pages) in ones.iter().zip(&pages_of) {
            let d = &one.desc;
            let mut list = String::new();
            for page in pages {
                let next = numbers.len();
                list += &format!("{} ", numbers.entry(*page).or_insert(next));
            }
            text += &format!(
                "{:#x}\t{}\t{}\t{}\t{}\t{}\t{:#x}\t{}\t{}\t{}\t{}\t{}\n",
                one.address, d.Format.0, d.Width, d.Height, d.DepthOrArraySize, d.MipLevels, d.Flags.0, d.Dimension.0,
                one.size, one.alignment, one.bytes, list.trim_end()
            );
        }
        let _ = std::fs::write(to, text);
    }
    let mut shares: Vec<Vec<bool>> = vec![vec![false; ones.len()]; ones.len()];
    for there in by_page.values() {
        for &i in there {
            for &j in there {
                shares[i][j] = i != j;
            }
        }
    }
    // (Ahead of the pairs that are parted here: the title gives both the page all the same.)
    let shared: HashMap<usize, Vec<usize>> = (ones.iter().zip(&shares))
        .filter(|(_, with)| with.contains(&true))
        .map(|(one, with)| (one.address, ones.iter().zip(with).filter(|(_, with)| **with).map(|(other, _)| other.address).collect()))
        .collect();
    // Issue #215 / larpcity #1816 (hasmangreg, ivorycrayon): two alias-pool members
    // that share a console physical page usually overlap on only part of their bytes,
    // and the title reads retained bytes from the non-overlapping part even across an
    // UNDEFINED barrier. Allowing arbitrary host overlap overwrote those bytes and
    // produced bright red/blue/purple outlines along water edges and silhouettes over
    // water. Limit host overlap to each pair's common console bytes scaled to host size.
    //
    // PR #443 (rison1337, issues #295 / #322): even with exact guest page overlap,
    // the shoreline RGBA32F UAV and R11G11B10_FLOAT RT+UAV have incompatible opaque
    // native layouts when only partially overlapping — keep them disjoint on both
    // the tiled (#5693) and placed packers.
    let limit_overlap = !tiled && alias_overlap_limit();
    let common_bytes = |a: &One, b: &One| -> u64 {
        let mut total = 0u64;
        for &(pa, a0, a1) in &a.spans {
            for &(pb, b0, b1) in &b.spans {
                if pa == pb && a1.min(b1) > a0.max(b0) {
                    total += (a1.min(b1) - a0.max(b0)) as u64;
                }
            }
        }
        total
    };
    let hdr = if tiled { hdr_apart() } else { HdrApart::Shoreline };
    let mut own_pages: std::collections::BTreeMap<usize, std::collections::BTreeSet<usize>> = Default::default();
    let mut parted: Vec<(usize, usize)> = Vec::new();
    for i in 0..ones.len() {
        for j in (i + 1)..ones.len() {
            if !shares[i][j] {
                continue;
            }
            let (a, b) = (&ones[i], &ones[j]);
            if !hdr.parts((&a.desc, a.bytes), (&b.desc, b.bytes), || common_bytes(a, b)) {
                continue;
            }
            shares[i][j] = false;
            shares[j][i] = false;
            parted.push((i, j));
            if tiled {
                // The smaller of the two leaves the pages they have in common for tiles of its own,
                // and keeps the rest of its pages (TENSOR). Taken off its pages whole it went on the
                // first tiles whose members share some page with it, whatever part of them lay there:
                // the arbitrary overlap of #215 again. A target that is to be alone leaves them all,
                // and its partner stays where it was.
                let lone = [i, j].map(|one| hdr.alone(&ones[one].desc));
                let smaller = if a.size <= b.size { i } else { j };
                for (one, other, lone, others) in [(i, j, lone[0], lone[1]), (j, i, lone[1], lone[0])] {
                    if !lone && (others || one != smaller) {
                        continue;
                    }
                    let whole = lone || hdr == HdrApart::Whole;
                    let (from, own) = (&pages_of[other], own_pages.entry(one).or_default());
                    own.extend(pages_of[one].iter().enumerate().filter(|(_, p)| whole || from.contains(p)).map(|(k, _)| k));
                }
            }
        }
    }
    // (Two of one format that give up the same page keep it in common, as the title has them: none of those that are to
    // be alone.)
    let mut own = 0;
    let mut names: HashMap<(i32, [usize; 2]), usize> = HashMap::new();
    for (&i, pages) in &own_pages {
        let lone = hdr == HdrApart::Whole || hdr.alone(&ones[i].desc);
        for &k in pages {
            let page = &mut pages_of[i][k];
            let new = own;
            let name = if lone { new } else { *names.entry((ones[i].desc.Format.0, *page)).or_insert(new) };
            own += usize::from(name == new);
            *page = [OWN_PAGE, name];
        }
        if hdr == HdrApart::Whole {
            for j in 0..ones.len() {
                shares[i][j] = false;
                shares[j][i] = false;
            }
        }
    }
    if tiled && !parted.is_empty() {
        let name = |i: usize| {
            let d = &ones[i].desc;
            format!("{}x{}x{} format {} flags {:#x}", d.Width, d.Height, d.MipLevels, d.Format.0, d.Flags.0)
        };
        let mut pairs: Vec<String> = parted.iter().map(|&(i, j)| format!("{} with {}", name(i), name(j))).collect();
        pairs.sort_unstable();
        pairs.dedup();
        tracing::info!(
            pairs = parted.len(),
            members = own_pages.len(),
            members_mb = own_pages.keys().map(|&i| ones[i].size).sum::<u64>() >> 20,
            own_mb = (own * PAGE) >> 20,
            how = ?hdr,
            "alias pool: HDR textures of different formats that the title lays over each other in part get tiles of their \
             own there (LARP_ALIAS_HDR): {}",
            pairs[..pairs.len().min(24)].join("; ")
        );
    }
    let common: Vec<Vec<u64>> = if limit_overlap {
        let mut on_page: HashMap<[usize; 2], Vec<(usize, usize, usize)>> = HashMap::new();
        for (i, one) in ones.iter().enumerate() {
            for &(page, lo, hi) in &one.spans {
                on_page.entry(page).or_default().push((i, lo, hi));
            }
        }
        let mut c = vec![vec![0u64; ones.len()]; ones.len()];
        for there in on_page.values() {
            for &(i, a0, a1) in there {
                for &(j, b0, b1) in there {
                    if i != j && a1.min(b1) > a0.max(b0) {
                        c[i][j] += (a1.min(b1) - a0.max(b0)) as u64;
                    }
                }
            }
        }
        c
    } else {
        Vec::new()
    };
    let heaps_n = if one_heap { 1 } else { 3 };
    let mut tile_maps: Vec<Option<Arc<[u32]>>> = vec![None; ones.len()];
    let mut row = Row { ends: Arc::new([]), piece: u32::MAX };
    let (offsets, placed) = if tiled {
        // Tiles (module comment, "Tiled"): what cannot be reserved (depth
        // and stencil, which the host refuses in tiles; a 3D texture under
        // the third tier) is placed whole in the same heap
        // (larpcity/larp#5693).
        let whole: Vec<bool> = ones
            .iter()
            .map(|o| {
                (o.desc.Flags & D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL).0 != 0
                    || (o.desc.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE3D && tier < D3D12_TILED_RESOURCES_TIER_3.0)
            })
            .collect();
        let sizes: Vec<(u64, u64)> = ones.iter().map(|o| (o.size, o.alignment)).collect();
        let largest = (0..ones.len()).filter(|&i| whole[i]).map(|i| sizes[i].0.div_ceil(PAGE as u64) as u32).max();
        let piece = piece_tiles(largest.unwrap_or(0), asked_piece(), sets_apart());
        let lay = if exact_pages() { page_layout } else { tile_layout };
        let (offsets, maps, top, ends) = lay(&sizes, &whole, &pages_of, &shares, piece as usize);
        row = Row { ends: ends.into(), piece };
        let mut placed: Vec<(u64, u64, usize)> =
            (0..ones.len()).filter(|&i| whole[i]).map(|i| (offsets[i], offsets[i] + sizes[i].0, i)).collect();
        for (i, map) in maps.into_iter().enumerate() {
            tile_maps[i] = map.map(Into::into);
        }
        placed.push((0, top * PAGE as u64, usize::MAX));
        (offsets, vec![placed])
    } else if limit_overlap {
        // Largest first, each at the lowest offset (0, or the end of one
        // placed) where everything placed that it would overlap shares a page
        // with it, by no more than the common-byte limit above.
        let allow = |i: usize, j: usize| -> u64 {
            let (a, b) = (&ones[i], &ones[j]);
            let common = common[i][j];
            if incompatible_float_alias((&a.desc, a.bytes), (&b.desc, b.bytes), common) {
                return 0;
            }
            allowed_overlap(common, a.bytes, a.size, b.bytes, b.size)
        };
        let mut order: Vec<usize> = (0..ones.len()).collect();
        order.sort_by_key(|&i| (std::cmp::Reverse(ones[i].size), ones[i].address));
        let mut placed: Vec<Vec<(u64, u64, usize)>> = vec![Vec::new(); heaps_n];
        let mut ends: Vec<Vec<u64>> = vec![vec![0]; heaps_n];
        let mut offsets = vec![0u64; ones.len()];
        for &i in &order {
            let one = &ones[i];
            let there = &mut placed[one.heap];
            let at = ends[one.heap]
                .iter()
                .map(|&end| end.next_multiple_of(one.alignment))
                .find(|&at| {
                    there.iter().all(|&(from, to, j)| {
                        to <= at
                            || from >= at + one.size
                            || (shares[i][j] && to.min(at + one.size) - from.max(at) <= allow(i, j))
                    })
                })
                .unwrap_or(0);
            offsets[i] = at;
            there.push((at, at + one.size, i));
            let end = at + one.size;
            let ends = &mut ends[one.heap];
            if let Err(spot) = ends.binary_search(&end) {
                ends.insert(spot, end);
            }
        }
        (offsets, placed)
    } else {
        let packed: Vec<Packed> = ones
            .iter()
            .map(|o| Packed { size: o.size, alignment: o.alignment, heap: o.heap, address: o.address })
            .collect();
        pack(&packed, &shares, heaps_n)
    };
    let flags: [D3D12_HEAP_FLAGS; 3] = if one_heap {
        [D3D12_HEAP_FLAG_NONE; 3]
    } else {
        [D3D12_HEAP_FLAG_ALLOW_ONLY_RT_DS_TEXTURES, D3D12_HEAP_FLAG_ALLOW_ONLY_NON_RT_DS_TEXTURES, D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS]
    };
    // TENSOR: the heaps this layout takes (bytes, alignment, flags): one for each kind of resource, or
    // a row of them for the tiles (module comment).
    let mut wanted: Vec<(u64, u64, D3D12_HEAP_FLAGS)> = Vec::new();
    for (there, flags) in placed.iter().zip(flags) {
        let top = there.iter().map(|p| p.1).max().unwrap_or(0).max(PAGE as u64).next_multiple_of(PAGE as u64);
        let alignment =
            there.iter().map(|p| ones.get(p.2).map_or(PAGE as u64, |o| o.alignment)).max().unwrap_or(PAGE as u64);
        let tiles = (top.next_multiple_of(alignment) / PAGE as u64) as u32;
        wanted.extend(row.heaps(tiles).into_iter().map(|tiles| (u64::from(tiles) * PAGE as u64, alignment, flags)));
    }
    let alignment = wanted.iter().map(|w| w.1).max().unwrap_or(PAGE as u64);
    let keep = tiled && alone && keeps();
    let before = if keep { kept().take().filter(|k| k.alignment >= alignment) } else { None };
    let fits = fitting(
        &wanted.iter().map(|w| w.0).collect::<Vec<_>>(),
        &before.iter().flat_map(|k| k.heaps.iter().map(|h| h.1)).collect::<Vec<_>>(),
        leaves_out() && STAYS_OUT.on(),
    );
    let mut heaps: Vec<ID3D12Heap> = Vec::new();
    let mut sizes: Vec<u64> = Vec::new();
    let mut again = 0usize;
    for (n, &(bytes, alignment, flags)) in wanted.iter().enumerate() {
        if let Some((heap, size)) = before.as_ref().and_then(|k| k.heaps.get(fits[n]?)) {
            heaps.push(heap.clone());
            sizes.push(*size);
            again += 1;
            continue;
        }
        let desc = D3D12_HEAP_DESC {
            SizeInBytes: bytes,
            Properties: D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() },
            Alignment: alignment,
            Flags: flags,
        };
        let heap = match crate::hostmem::create_heap(&host.device, &desc, alias_pool_high()) {
            Ok(heap) => heap,
            Err(error) => {
                tracing::warn!(
                    ?error,
                    bytes = desc.SizeInBytes,
                    "alias pool: no heap for its host copies: each gets memory of its own"
                );
                return Err(Why::NoHeap);
            }
        };
        crate::hostmem::heap(crate::hostmem::Pool::AliasPool, &heap);
        crate::host::name(&heap, || format!("the alias pool {:#x}+{:#x}, heap {n}", range.0, range.1 - range.0));
        // larpcity #3789 / #4650: the pool's members are the title's render targets and
        // depth buffers. Left at WDDM's default priority on cards under 10 GiB, this heap
        // (about 0.5 GiB) is the first thing the system moves to PC memory when a new heap
        // needs room, and the wait for the card then stays at ~100 ms a frame (#4650:
        // 25.9 -> 7.7 fps without it, 26.5 -> 18-20 fps with it). Keep it at HIGH, as
        // LarpCity does since v1.3.1-rc.2 (`LARP_RESIDENCY_ALIAS_POOL`, default on, `0`
        // turns it off).
        if alias_pool_high() {
            crate::hostmem::keep_on_card(&heap, desc.SizeInBytes);
        }
        sizes.push(desc.SizeInBytes);
        heaps.push(heap);
    }
    let held: u64 = sizes.iter().sum();
    if again != 0 {
        // What is still to be initialised is of the layouts before: nothing of this one is made yet.
        TO_INIT.lock().unwrap_or_else(|e| e.into_inner()).clear();
    }
    if keep {
        *kept() = Some(Kept { heaps: heaps.iter().cloned().zip(sizes).collect(), alignment });
    }
    let own: u64 = ones.iter().map(|o| o.size).sum();
    COUNT[LAID_OUT].fetch_add(1, Relaxed);
    LAST[0].store(ones.len() as u64, Relaxed);
    LAST[1].store(own, Relaxed);
    LAST[2].store(held, Relaxed);
    // Once a layout (a few a run): at info, as the card memory summary.
    tracing::info!(
        "alias pool: {:#x}+{:#x} laid out on the host: {} members of {} with pages under them, {} MB with memory of its \
         own each, {} MB in {} heap(s) of {}, {again} of them the last layout's (the title's pages: {} MB), members \
         overlapping only where the title has them share a page; {} of the heaps made for a member larger than the others",
        range.0,
        range.1 - range.0,
        ones.len(),
        members.range(range.0..range.1).count(),
        own >> 20,
        held >> 20,
        heaps.len(),
        if tiled { "tiles" } else { "placed resources" },
        (by_page.len() * PAGE) >> 20,
        row.ends.len(),
    );
    if later != 0 {
        tracing::info!(
            kb = (later * PAGE) >> 10,
            "alias pool: what programs that run only every few frames leave for the frames between has tiles of its own \
             (LARP_ALIAS_LATER)"
        );
    }
    if !left.is_empty() {
        let names: Vec<String> = left
            .iter()
            .filter_map(|address| Some((address, members.get(address)?)))
            .map(|(address, m)| format!("{address:#x} {}x{} {} MB", m.desc.Width, m.desc.Height, depth_bytes(&m.desc) >> 20))
            .collect();
        tracing::info!(
            members = left.len(),
            "alias pool: depth targets that no frame of the world asked for have no place in it (LARP_ALIAS_LEAVE_OUT): {}",
            names.join(", ")
        );
    }
    let places = ones
        .iter()
        .zip(tile_maps)
        .enumerate()
        .map(|(i, (o, tiles))| {
            let asked = AtomicBool::new(false);
            // TENSOR: one placed whole in a row of heaps: which of them, and where in it.
            let (heap, offset) = if tiled {
                let (heap, first, _) = row.heap((offsets[i] / PAGE as u64) as u32);
                (heap, offsets[i] - u64::from(first) * PAGE as u64)
            } else {
                (o.heap, offsets[i])
            };
            (o.address, Place { heap, offset, desc: o.desc, tiles, size: o.size, asked })
        })
        .collect();
    Ok(Layout { range, placement, heaps: heaps.into(), row, places, left, shared, released: Vec::new() })
}

/// The layout of a heap of tiles for members of `sizes` (bytes, alignment),
/// the title's pages under each (`pages_of`, in address order, each once)
/// and which share a page (`shares`): each member's offset (of one placed
/// `whole`, else 0), each other one's heap tile for each of its tiles, and
/// the heap's tiles.
///
/// Every heap tile has the members on it, and a member goes on a tile only
/// if it shares a page with every member there: so two members overlap
/// only where the title has them share a page, as placed members do
/// ([`pack`]), tile by tile. A heap tile stands for each of the title's
/// pages, ordered first by the pages of the whole members, in address
/// order, so that one finds its own pages next to each other; a member in
/// tiles maps its tiles to its pages in address order. Then the whole
/// members, largest first, each at the lowest offset on its alignment
/// where every tile takes it; then the tiles a member has past its pages
/// (the host's copy larger than the title's), each at the first tile that
/// takes it, new tiles past the end where none does.
///
/// TENSOR: the heap may be a row of heaps ([`Row`]) of `piece` tiles each, with those of the whole
/// members larger than that ahead of them (the first tile past each is what this gives last): a whole
/// member lies in one of them, a large one over an earlier one's where it may.
///
/// A page named [`OWN_PAGE`] is its member's alone and gets a new tile.
fn tile_layout(
    sizes: &[(u64, u64)],
    whole: &[bool],
    pages_of: &[Vec<[usize; 2]>],
    shares: &[Vec<bool>],
    piece: usize,
) -> (Vec<u64>, Vec<Option<Vec<u32>>>, u64, Vec<u32>) {
    let tile = PAGE as u64;
    let n = sizes.len();
    let tiles_of = |i: usize| sizes[i].0.div_ceil(tile) as usize;
    // The members in tiles over each page (a member's pages past its tiles
    // are not its).
    let mut over: HashMap<[usize; 2], Vec<usize>> = HashMap::new();
    for i in (0..n).filter(|&i| !whole[i]) {
        for &page in pages_of[i].iter().take(tiles_of(i)) {
            over.entry(page).or_default().push(i);
        }
    }
    let mut index: HashMap<[usize; 2], u32> = HashMap::new();
    let mut on: Vec<Vec<usize>> = Vec::new();
    let fits = |there: &[usize], i: usize| there.iter().all(|&j| j == i || shares[i][j]);
    // The whole members first, largest first, each at the lowest offset on
    // its alignment where every tile takes it; a page of its not given a
    // tile yet goes on the tile it lies on there (with the members over
    // it), so the members over its pages share its tiles.
    let mut offsets = vec![0u64; n];
    let mut wholes: Vec<usize> = (0..n).filter(|&i| whole[i]).collect();
    wholes.sort_by_key(|&i| (std::cmp::Reverse(sizes[i].0), i));
    let empty = Vec::new();
    let mut ends: Vec<usize> = Vec::new();
    for i in wholes {
        let (count, step) = (tiles_of(i), (sizes[i].1 / tile).max(1) as usize);
        let pages = &pages_of[i];
        let takes = |at: usize| {
            (0..count).all(|k| {
                let there = on.get(at + k).unwrap_or(&empty);
                let fresh = pages.get(k).filter(|p| !index.contains_key(*p));
                fits(there, i)
                    && fresh.is_none_or(|p| {
                        over.get(p).unwrap_or(&empty).iter().all(|&m| !there.contains(&m) && fits(there, m))
                    })
            })
        };
        let at = place_in_row(count, step, piece, &mut ends, takes);
        if on.len() < at + count {
            on.resize(at + count, Vec::new());
        }
        for k in 0..count {
            on[at + k].push(i);
            if let Some(&page) = pages.get(k)
                && !index.contains_key(&page)
            {
                index.insert(page, (at + k) as u32);
                on[at + k].extend(over.get(&page).unwrap_or(&empty));
            }
        }
        offsets[i] = at as u64 * tile;
    }
    // Every other page, in the order of their names, on the first tile
    // whose members all share a page with every member over it (a whole
    // one's past its own pages, mostly), else on a new tile.
    let mut rest: Vec<[usize; 2]> = over.keys().filter(|p| !index.contains_key(*p)).copied().collect();
    rest.sort_unstable();
    let whole_tiles = on.len();
    for page in rest {
        let members = &over[&page];
        // (Never a tile a member over it is on already: two of its own
        // tiles would be one.)
        let at = (0..if page[0] == OWN_PAGE { 0 } else { whole_tiles })
            .find(|&t| members.iter().all(|&m| !on[t].contains(&m) && fits(&on[t], m)));
        let at = at.unwrap_or_else(|| {
            on.push(Vec::new());
            on.len() - 1
        });
        index.insert(page, at as u32);
        on[at].extend(members);
    }
    // The tiles of members in tiles over their pages.
    let mut maps: Vec<Option<Vec<u32>>> = vec![None; n];
    for i in (0..n).filter(|&i| !whole[i]) {
        maps[i] = Some(pages_of[i].iter().take(tiles_of(i)).map(|p| index[p]).collect());
    }
    let takes = |on: &[Vec<usize>], t: usize, i: usize| on.get(t).is_none_or(|there| fits(there, i));
    for i in 0..n {
        let Some(map) = maps[i].as_mut() else { continue };
        let mut t = 0;
        while map.len() < tiles_of(i) {
            if t == on.len() {
                on.push(Vec::new());
            }
            if !on[t].contains(&i) && takes(&on, t, i) {
                on[t].push(i);
                map.push(t as u32);
            }
            t += 1;
        }
    }
    (offsets, maps, on.len() as u64, ends.into_iter().map(|end| end as u32).collect())
}

/// The lowest tile, in steps of `step`, from which `count` tiles lie in one heap of the row and `takes` agrees: heap by
/// heap, the large ones (which end at `ends`), then the row's. A member of more than `piece` tiles that fits none gets a
/// heap of its own. (The large members come first, so the row begins past the last of their heaps.)
fn place_in_row(count: usize, step: usize, piece: usize, ends: &mut Vec<usize>, takes: impl Fn(usize) -> bool) -> usize {
    let mut heap = 0;
    loop {
        let large = ends.last().copied().unwrap_or(0);
        let (from, to) = if heap < ends.len() {
            (if heap == 0 { 0 } else { ends[heap - 1] }, ends[heap])
        } else if count > piece {
            // On 1 MiB, and on its alignment.
            ends.push(large + count.next_multiple_of(step.max(16)));
            return large;
        } else {
            let from = large + (heap - ends.len()) * piece;
            (from, from.saturating_add(piece))
        };
        let last = to - count.max(1);
        if let Some(at) = (from..=last.max(from)).step_by(step).find(|&at| at <= last && takes(at)) {
            return at;
        }
        heap += 1;
    }
}

/// As [`tile_layout`], by the page: a heap tile stands for one page of the title's, and what lies on it has that very
/// page there. (recompdev/tequila 49973e7 and 56824e2, by way of LEVVodka, for the row of heaps.)
///
/// [`tile_layout`] lays the pages no whole member has on tiles whose members share *some* page with theirs: a part of a
/// texture that is nobody else's in the title comes to lie under a depth buffer that meets the texture elsewhere. The
/// title reads such parts again in the frame after (issue #215), and finds the depth there: violet and blue dots in the
/// water between leaves and along everything that stands before it.
fn page_layout(
    sizes: &[(u64, u64)],
    whole: &[bool],
    pages_of: &[Vec<[usize; 2]>],
    shares: &[Vec<bool>],
    piece: usize,
) -> (Vec<u64>, Vec<Option<Vec<u32>>>, u64, Vec<u32>) {
    let tile = PAGE as u64;
    let n = sizes.len();
    let tiles_of = |i: usize| sizes[i].0.div_ceil(tile) as usize;
    // The tile of each page: the first given to it. (A whole member's pages lie in a row, so a page two of them have may
    // lie on a tile of each.)
    let mut index: HashMap<[usize; 2], u32> = HashMap::new();
    // On each tile the page it stands for (none: a whole member's own, past its pages) and the whole members there.
    let mut on: Vec<(Option<[usize; 2]>, Vec<usize>)> = Vec::new();
    let mut offsets = vec![0u64; n];
    let mut ends: Vec<usize> = Vec::new();
    let mut wholes: Vec<usize> = (0..n).filter(|&i| whole[i]).collect();
    wholes.sort_by_key(|&i| (std::cmp::Reverse(sizes[i].0), i));
    for i in wholes {
        let (count, step) = (tiles_of(i), (sizes[i].1 / tile).max(1) as usize);
        let pages = &pages_of[i];
        let at = place_in_row(count, step, piece, &mut ends, |at| {
            (0..count).all(|k| {
                on.get(at + k).is_none_or(|(page, there)| {
                    there.is_empty()
                        || page.is_some() && page.as_ref() == pages.get(k) && there.iter().all(|&j| shares[i][j])
                })
            })
        });
        if on.len() < at + count {
            on.resize(at + count, (None, Vec::new()));
        }
        for (k, (page, there)) in on[at..at + count].iter_mut().enumerate() {
            *page = pages.get(k).copied();
            there.push(i);
            if let Some(page) = *page {
                index.entry(page).or_insert((at + k) as u32);
            }
        }
        offsets[i] = at as u64 * tile;
    }
    // Every other page gets a tile of its own, in the order of their names, and so does what a member has past its pages
    // (the host's copy larger than the title's).
    let mut rest: Vec<[usize; 2]> = (0..n)
        .filter(|&i| !whole[i])
        .flat_map(|i| pages_of[i].iter().take(tiles_of(i)))
        .filter(|page| !index.contains_key(*page))
        .copied()
        .collect();
    rest.sort_unstable();
    rest.dedup();
    // (First what the whole members leave free in their heaps.)
    let mut free = (0..on.len() as u32).filter(|&t| on[t as usize].1.is_empty());
    let mut top = on.len() as u32;
    let mut give = || {
        free.next().unwrap_or_else(|| {
            top += 1;
            top - 1
        })
    };
    for page in rest {
        index.insert(page, give());
    }
    let maps = (0..n)
        .map(|i| {
            (!whole[i]).then(|| {
                let mut map: Vec<u32> = pages_of[i].iter().take(tiles_of(i)).map(|page| index[page]).collect();
                map.extend((map.len()..tiles_of(i)).map(|_| give()));
                map
            })
        })
        .collect();
    (offsets, maps, u64::from(top), ends.into_iter().map(|end| end as u32).collect())
}

/// A member (or its tiles of its own) as [`pack`] lays it out.
struct Packed {
    size: u64,
    alignment: u64,
    heap: usize,
    address: usize,
}

/// The offsets of `ones` in `heaps_n` heaps, and each heap's members (from,
/// to, member): largest first, each at the lowest offset (0, or the end of
/// one placed) where everything placed that it would overlap shares a page
/// with it (`shares`). Those of no bytes are left at 0, in no heap.
fn pack(ones: &[Packed], shares: &[Vec<bool>], heaps_n: usize) -> (Vec<u64>, Vec<Vec<(u64, u64, usize)>>) {
    let mut order: Vec<usize> = (0..ones.len()).filter(|&i| ones[i].size > 0).collect();
    order.sort_by_key(|&i| (std::cmp::Reverse(ones[i].size), ones[i].address));
    let mut placed: Vec<Vec<(u64, u64, usize)>> = vec![Vec::new(); heaps_n];
    let mut ends: Vec<Vec<u64>> = vec![vec![0]; heaps_n];
    let mut offsets = vec![0u64; ones.len()];
    for &i in &order {
        let one = &ones[i];
        let there = &mut placed[one.heap];
        let at = ends[one.heap]
            .iter()
            .map(|&end| end.next_multiple_of(one.alignment))
            .find(|&at| there.iter().all(|&(from, to, j)| to <= at || from >= at + one.size || shares[i][j]))
            .unwrap_or(0);
        offsets[i] = at;
        there.push((at, at + one.size, i));
        let end = at + one.size;
        let ends = &mut ends[one.heap];
        if let Err(spot) = ends.binary_search(&end) {
            ends.insert(spot, end);
        }
    }
    (offsets, placed)
}

/// The size and alignment of a texture of `desc` made castable to `casts`,
/// where there are any and the host has the call that says.
fn castable_info(host: &crate::host::Host, desc: &D3D12_RESOURCE_DESC, casts: &[u32]) -> Option<(u64, u64)> {
    use windows::Win32::Graphics::Direct3D12::{D3D12_MIP_REGION, D3D12_RESOURCE_DESC1, ID3D12Device12};
    use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT;
    use windows::core::Interface;
    if casts.is_empty() {
        return None;
    }
    let device: ID3D12Device12 = host.device.cast().ok()?;
    let desc1 = D3D12_RESOURCE_DESC1 {
        Dimension: desc.Dimension,
        Alignment: desc.Alignment,
        Width: desc.Width,
        Height: desc.Height,
        DepthOrArraySize: desc.DepthOrArraySize,
        MipLevels: desc.MipLevels,
        Format: desc.Format,
        SampleDesc: desc.SampleDesc,
        Layout: desc.Layout,
        Flags: desc.Flags,
        SamplerFeedbackMipRegion: D3D12_MIP_REGION::default(),
    };
    let formats: Vec<DXGI_FORMAT> = casts.iter().map(|&f| DXGI_FORMAT(f as i32)).collect();
    let (count, list) = (formats.len() as u32, formats.as_ptr());
    // SAFETY: one description, its one list of `count` formats.
    let info = unsafe { device.GetResourceAllocationInfo3(0, 1, &desc1, Some(&count), Some(&list), None) };
    (info.SizeInBytes != u64::MAX && info.Alignment != 0).then_some((info.SizeInBytes, info.Alignment))
}

/// TENSOR: of the newest layout, for the deep log: the bytes of its heap under members whose host
/// copy was asked for, on tiles and on larger blocks, and those members, largest first.
pub(crate) fn census() -> Option<String> {
    const BLOCKS: [u64; 4] = [1, 2, 4, 16];
    let g = state();
    let layout = g.as_ref()?.layouts.last()?;
    let mut used: HashSet<u64> = HashSet::new();
    let mut asked: Vec<&Place> = Vec::new();
    for place in layout.places.values().filter(|p| p.asked.load(Relaxed)) {
        asked.push(place);
        match &place.tiles {
            Some(tiles) => used.extend(tiles.iter().map(|&t| {
                let (heap, first, _) = layout.row.heap(t);
                ((heap as u64) << 32) | u64::from(t - first)
            })),
            None => {
                let first = ((place.heap as u64) << 32) | (place.offset / PAGE as u64);
                used.extend(first..first + place.size.div_ceil(PAGE as u64));
            }
        }
    }
    let blocks = BLOCKS.map(|mib| {
        let tiles = (mib << 20) / PAGE as u64;
        used.iter().map(|t| t / tiles).collect::<HashSet<_>>().len() as u64 * mib
    });
    asked.sort_by_key(|p| std::cmp::Reverse(p.size));
    let names = asked
        .iter()
        .take(48)
        .map(|p| {
            let d = &p.desc;
            format!(
                "{}x{}x{} mips {} format {} flags {:#x}{} {:.1}",
                d.Width,
                d.Height,
                d.DepthOrArraySize,
                d.MipLevels,
                d.Format.0,
                d.Flags.0,
                if p.tiles.is_some() { "" } else { " whole" },
                p.size as f64 / (1 << 20) as f64
            )
        })
        .collect::<Vec<_>>()
        .join("; ");
    Some(format!(
        "alias pool, asked for: {} of {} members, {} MB of the heap's tiles; blocks of 1 MiB with any of them {} MB, of 2 MiB \
         {}, of 4 MiB {}, of 16 MiB {}; the largest (MB): {names}",
        asked.len(),
        layout.places.len(),
        (used.len() * PAGE) >> 20,
        blocks[0],
        blocks[1],
        blocks[2],
        blocks[3],
    ))
}

/// The diagnostics report's line.
#[cfg(feature = "diagnostics")]
pub(crate) fn report() {
    let c: [u64; COUNTS] = std::array::from_fn(|i| COUNT[i].load(Relaxed));
    let members = state().as_ref().map_or(0, |s| s.members.len());
    tracing::debug!(
        "memory of the alias pool, shared on the host (on: {}): {members} title objects in it now; layouts made {}, the last \
         of {} members, {} MB with memory of its own each, {} MB in its heaps; host copies placed in a heap since the start: \
         {} textures, {} buffers; made with memory of their own: {} not in the layout (made after it), {} of another \
         description than laid out, {} whose placement the host refused, {} with more tiles than laid out (each \
         expected 0); layouts put off because the pages' table was busy {}, heaps refused {}",
        u8::from(crate::cardmem::share_pool()),
        c[LAID_OUT],
        LAST[0].load(Relaxed),
        LAST[1].load(Relaxed) >> 20,
        LAST[2].load(Relaxed) >> 20,
        c[PLACED_TEXTURES],
        c[PLACED_BUFFERS],
        c[LATE],
        c[UNLIKE],
        c[REFUSED],
        c[MORE_TILES],
        c[BUSY],
        c[NO_HEAP],
    );
}

/// Whether the alias pool uses 64 KiB reserved/tiled resources (`#5693`) on
/// supported GPUs (`LARP_ALIAS_TILED`: default on; `0` falls back to placed).
fn alias_tiled() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var_os("LARP_ALIAS_TILED")
            .is_none_or(|v| v.to_str().map(str::trim) != Some("0"));
        if !on {
            tracing::info!("alias pool: tiled layout disabled (LARP_ALIAS_TILED=0); using placed heaps");
        }
        on
    })
}

/// Whether the alias pool's heaps are kept at `D3D12_RESIDENCY_PRIORITY_HIGH`
/// (`LARP_RESIDENCY_ALIAS_POOL`: unset or anything but `0` is on), on every card.
fn alias_pool_high() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var_os("LARP_RESIDENCY_ALIAS_POOL")
            .is_none_or(|v| v.to_str().map(str::trim) != Some("0"));
        tracing::info!(on, "alias pool: heaps at HIGH residency priority (LARP_RESIDENCY_ALIAS_POOL)");
        on
    })
}

/// Whether alias-pool host overlaps are bounded to each pair's common console bytes
/// (`LARP_ALIAS_OVERLAP_LIMIT`: unset or anything but `0` is on; issue #215 / larpcity #1816).
fn alias_overlap_limit() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var_os("LARP_ALIAS_OVERLAP_LIMIT")
            .is_none_or(|v| v.to_str().map(str::trim) != Some("0"));
        tracing::info!(on, "alias pool: common-byte overlap limit (LARP_ALIAS_OVERLAP_LIMIT)");
        on
    })
}

/// TENSOR: whether a tile of the pool holds one page of the title's only, as on the console (`LARP_ALIAS_EXACT`: on
/// unless `0`, which is the smaller layout of [`tile_layout`]).
fn exact_pages() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_ALIAS_EXACT").map_or(true, |v| v.trim() != "0"))
}

/// The first word of a page's name that is no page of the title's: one a member has to itself ([`tile_layout`]).
const OWN_PAGE: usize = usize::MAX;

/// TENSOR: which HDR textures of a pool in tiles never share a tile, though the title lays them over each other
/// (`LARP_ALIAS_HDR`, by its number).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum HdrApart {
    /// 0, the default where a tile holds one page of the title's ([`exact_pages`]: there they lie over each other just as
    /// on the console): the shoreline's two alone (PR #443, rison1337).
    Shoreline,
    /// 1, the default of the smaller layout: any two of different formats that overlap in part
    /// ([`incompatible_tiled_2d_pair`]).
    Partial,
    /// 2: besides, every R11G11B10_FLOAT target from all others: the last frame's colour, which the water reads, is one.
    /// (tequila 49973e7, after ka1qux's Clancy adae0edb.)
    Colour,
    /// 3: as 1, and what is taken from under another shares no tile at all.
    Whole,
}

impl HdrApart {
    /// Whether two members, each with its bytes in the title's memory, that have `common` bytes in common share nothing.
    fn parts(self, a: (&D3D12_RESOURCE_DESC, u64), b: (&D3D12_RESOURCE_DESC, u64), common: impl FnOnce() -> u64) -> bool {
        match self {
            Self::Shoreline => is_shoreline_float_pair(a.0, b.0) && incompatible_float_alias(a, b, common()),
            _ if self.alone(a.0) || self.alone(b.0) => true,
            _ => incompatible_tiled_2d_pair(a, b, common),
        }
    }

    /// Whether a member of `desc` shares with none.
    fn alone(self, desc: &D3D12_RESOURCE_DESC) -> bool {
        use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT_R11G11B10_FLOAT;
        self == Self::Colour && desc.Format == DXGI_FORMAT_R11G11B10_FLOAT && is_hdr_float_rw(desc)
    }
}

fn hdr_apart() -> HdrApart {
    static HOW: std::sync::OnceLock<HdrApart> = std::sync::OnceLock::new();
    *HOW.get_or_init(|| match std::env::var("LARP_ALIAS_HDR").as_deref().map(str::trim) {
        Ok("0") => HdrApart::Shoreline,
        Ok("1") => HdrApart::Partial,
        Ok("2") => HdrApart::Colour,
        Ok("3") => HdrApart::Whole,
        _ if exact_pages() => HdrApart::Shoreline,
        _ => HdrApart::Partial,
    })
}

/// A 2D texture of a wide float format that the card writes.
fn is_hdr_float_rw(d: &D3D12_RESOURCE_DESC) -> bool {
    use windows::Win32::Graphics::Direct3D12::{
        D3D12_RESOURCE_DIMENSION_TEXTURE2D, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
    };
    use windows::Win32::Graphics::Dxgi::Common::{
        DXGI_FORMAT_R11G11B10_FLOAT, DXGI_FORMAT_R16G16B16A16_FLOAT, DXGI_FORMAT_R32G32B32A32_FLOAT,
    };
    let rw = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
    d.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE2D
        && (d.Flags & rw).0 != 0
        && matches!(d.Format, DXGI_FORMAT_R11G11B10_FLOAT | DXGI_FORMAT_R16G16B16A16_FLOAT | DXGI_FORMAT_R32G32B32A32_FLOAT)
}

/// Cross-format HDR writes through partially shared tiles can leave bright fringes on foliage and water (PR #729,
/// adwen-007). The descriptions first, then the page spans (`common`): only two of the same size can overlap in full.
fn incompatible_tiled_2d_pair(
    (a, bytes_a): (&D3D12_RESOURCE_DESC, u64),
    (b, bytes_b): (&D3D12_RESOURCE_DESC, u64),
    common: impl FnOnce() -> u64,
) -> bool {
    a.Format != b.Format
        && is_hdr_float_rw(a)
        && is_hdr_float_rw(b)
        && (bytes_a != bytes_b || common() < bytes_a)
}

/// Quick format/dimension/flag check for the shoreline RGBA32F UAV and
/// R11G11B10_FLOAT RT+UAV pair (PR #443, rison1337; issues #295 / #322).
fn is_shoreline_float_pair(a: &D3D12_RESOURCE_DESC, b: &D3D12_RESOURCE_DESC) -> bool {
    use windows::Win32::Graphics::Direct3D12::{
        D3D12_RESOURCE_DIMENSION_TEXTURE2D, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
    };
    use windows::Win32::Graphics::Dxgi::Common::{
        DXGI_FORMAT_R11G11B10_FLOAT, DXGI_FORMAT_R32G32B32A32_FLOAT,
    };
    let (storage, target) = match (a.Format, b.Format) {
        (DXGI_FORMAT_R32G32B32A32_FLOAT, DXGI_FORMAT_R11G11B10_FLOAT) => (a, b),
        (DXGI_FORMAT_R11G11B10_FLOAT, DXGI_FORMAT_R32G32B32A32_FLOAT) => (b, a),
        _ => return false,
    };
    storage.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE2D
        && target.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE2D
        && storage.Flags == D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS
        && target.Flags == (D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS)
}

/// The shoreline pass writes an RGBA32F UAV (691c456b95e4519f) and later
/// samples it (ee153b918d4ef2c9). A packed-float render target aliases
/// part of it on the console. On D3D12 those textures have opaque native
/// layouts: even matching the guest page offsets left a blue fringe (#322).
fn incompatible_float_alias(
    (a, bytes_a): (&D3D12_RESOURCE_DESC, u64),
    (b, bytes_b): (&D3D12_RESOURCE_DESC, u64),
    common: u64,
) -> bool {
    if common >= bytes_a && common >= bytes_b {
        return false;
    }
    is_shoreline_float_pair(a, b)
}

/// Maximum host byte overlap allowed between two alias-pool members that share `common`
/// console bytes, scaled to the smaller of each member's host size fraction.
fn allowed_overlap(common: u64, bytes_a: u64, size_a: u64, bytes_b: u64, size_b: u64) -> u64 {
    let scaled = |bytes: u64, size: u64| {
        (common.min(bytes) as u128 * size as u128 / bytes.max(1) as u128) as u64
    };
    scaled(bytes_a, size_a).min(scaled(bytes_b, size_b))
}

#[cfg(test)]
mod reset_tests {
    use super::*;

    fn layout(placement: u64, key: u64) -> Layout {
        Layout {
            range: (0, PAGE),
            placement,
            heaps: Arc::new([]),
            row: Row { ends: Arc::new([]), piece: u32::MAX },
            places: HashMap::new(),
            left: Vec::new(),
            shared: HashMap::new(),
            released: vec![key],
        }
    }

    #[test]
    fn reset_views_require_both_recording_grace_and_completed_submissions() {
        let mut reset = ResetViews::default();
        reset.add(&mut layout(1, 42), 2, 10);
        assert!(reset.take(12, (50, 50)).is_none());
        assert!(reset.take(13, (60, 59)).is_none());
        assert_eq!(reset.take(14, (60, 60)), Some(HashSet::from([42])));
        assert!(reset.take(15, (61, 61)).is_none());
    }

    #[test]
    fn reset_views_ignore_current_ranges_and_wait_for_the_latest_reset() {
        let mut reset = ResetViews::default();
        let mut active = layout(2, 22);
        reset.add(&mut active, 2, 10);
        assert!(reset.keys.is_empty());
        assert_eq!(active.released, [22]);
        reset.add(&mut layout(1, 11), 2, 10);
        reset.add(&mut active, 3, 12);
        assert!(reset.take(14, (60, 60)).is_none());
        assert_eq!(reset.take(15, (60, 60)), Some(HashSet::from([11, 22])));
    }

    #[test]
    fn own_views_wait_for_the_lists_recorded_before_their_release() {
        let mut own = OwnViews::default();
        own.keys.extend([(10, 1, 100), (10, 2, 0), (12, 3, 50)]);
        own.bytes = 150;
        assert!(own.ready(12).is_empty());
        assert_eq!(own.ready(13), HashSet::from([1, 2]));
        assert_eq!(own.bytes, 50);
        assert_eq!(own.ready(15), HashSet::from([3]));
        assert!(own.bytes == 0 && own.keys.is_empty());
    }
}

#[cfg(test)]
mod overlap_tests {
    use super::{HdrApart, allowed_overlap, incompatible_float_alias, incompatible_tiled_2d_pair, page_layout, tile_layout, PAGE};

    /// (PR #729, adwen-007.)
    #[test]
    fn hdr_textures_of_two_formats_share_no_tile_unless_one_lies_wholly_over_the_other() {
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::*;
        let hdr16 = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Format: DXGI_FORMAT_R16G16B16A16_FLOAT,
            Flags: D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
            ..Default::default()
        };
        let storage = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        let hdr11 = D3D12_RESOURCE_DESC { Format: DXGI_FORMAT_R11G11B10_FLOAT, Flags: storage, ..hdr16 };
        let hdr32 = D3D12_RESOURCE_DESC { Format: DXGI_FORMAT_R32G32B32A32_FLOAT, Flags: storage, ..hdr16 };
        let (full, part) = (4 << 20, 1 << 20);
        assert!(incompatible_tiled_2d_pair((&hdr16, full), (&hdr11, part), || panic!("unequal sizes")));
        assert!(incompatible_tiled_2d_pair((&hdr11, part), (&hdr16, full), || part));
        assert!(incompatible_tiled_2d_pair((&hdr32, full), (&hdr16, part), || part));
        assert!(incompatible_tiled_2d_pair((&hdr32, full), (&hdr11, full), || part));
        assert!(!incompatible_tiled_2d_pair((&hdr16, full), (&hdr11, full), || full));
        assert!(!incompatible_tiled_2d_pair((&hdr16, full), (&hdr16, part), || part));
        let r8 = D3D12_RESOURCE_DESC { Format: DXGI_FORMAT_R8G8B8A8_UNORM, ..hdr11 };
        let sampled = D3D12_RESOURCE_DESC { Flags: D3D12_RESOURCE_FLAG_NONE, ..hdr11 };
        let volume = D3D12_RESOURCE_DESC { Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE3D, ..hdr11 };
        for other in [r8, sampled, volume] {
            assert!(!incompatible_tiled_2d_pair((&hdr16, full), (&other, full), || panic!("unneeded page scan")));
        }
        // By the switch: the shoreline's rule takes none of these, and the last a colour target from every other.
        let parts = |how: HdrApart, a, b| how.parts((a, full), (b, part), || part);
        assert!(!parts(HdrApart::Shoreline, &hdr16, &hdr11) && parts(HdrApart::Partial, &hdr16, &hdr11));
        assert!(!parts(HdrApart::Partial, &hdr11, &r8) && parts(HdrApart::Colour, &hdr11, &r8));
        assert!(!parts(HdrApart::Colour, &hdr16, &r8) && !HdrApart::Partial.alone(&hdr11));
    }

    #[test]
    fn shoreline_float_views_cannot_share_a_partial_allocation() {
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::*;
        let storage = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Format: DXGI_FORMAT_R32G32B32A32_FLOAT,
            Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
            ..Default::default()
        };
        let target = D3D12_RESOURCE_DESC {
            Format: DXGI_FORMAT_R11G11B10_FLOAT,
            Flags: storage.Flags | D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
            ..storage
        };
        let full = 4 << 20;
        let part = 960 << 10;
        assert!(incompatible_float_alias((&storage, full), (&target, part), part));
        assert!(incompatible_float_alias((&target, part), (&storage, full), part));
        assert!(!incompatible_float_alias((&storage, full), (&target, full), full));
        let mask = D3D12_RESOURCE_DESC { Format: DXGI_FORMAT_R8_UNORM, ..target };
        assert!(!incompatible_float_alias((&storage, full), (&mask, part), part));
        let sampled = D3D12_RESOURCE_DESC { Flags: D3D12_RESOURCE_FLAG_NONE, ..target };
        assert!(!incompatible_float_alias((&storage, full), (&sampled, part), part));
    }

    /// A page of a member's own gets a new tile, though a depth buffer placed whole would share its tiles with the member.
    #[test]
    fn a_page_of_its_own_lies_on_nobody_elses_tile() {
        let p = PAGE as u64;
        // a depth buffer (whole) over pages 0..8, a target over 7..10 that keeps off the texture over 9..20
        let sizes = [(8 * p, p), (4 * p, p), (12 * p, p)];
        let mut pages: Vec<Vec<[usize; 2]>> = [0..8, 7..11, 9..21].map(|r| r.map(|k| [0, k]).collect()).into();
        let mut shares = vec![vec![false; 3]; 3];
        (shares[0][1], shares[1][0]) = (true, true);
        (pages[1][2], pages[1][3]) = ([super::OWN_PAGE, 0], [super::OWN_PAGE, 1]);
        // By the page the target's second page, which the depth buffer has not, lies off it as well; the smaller layout
        // lays that one on any of the depth buffer's tiles.
        for by_page in [true, false] {
            let (lay, off) = (if by_page { page_layout } else { tile_layout }, if by_page { 1 } else { 2 });
            let (offsets, maps, _, _) = lay(&sizes, &[true, false, false], &pages, &shares, 1 << 20);
            let depth: Vec<u32> = (0..8).map(|k| (offsets[0] / p) as u32 + k).collect();
            let (target, texture) = (maps[1].clone().unwrap(), maps[2].clone().unwrap());
            assert!(depth.contains(&target[0]), "the page they have in common stays common");
            assert!(target[off..].iter().all(|t| !depth.contains(t)), "{target:?} over {depth:?}");
            assert!(target.iter().all(|t| !texture.contains(t)));
            assert_eq!(target.iter().collect::<std::collections::BTreeSet<_>>().len(), 4);
        }
    }

    #[test]
    fn detached_tiled_partner_gets_disjoint_tiles_when_shares_cleared() {
        let p = PAGE as u64;
        let sizes = [(4 * p, p), (2 * p, p)];
        let whole = [false, false];
        // Member 1 detached from shared guest page indices and `shares` cleared.
        let pages_of = vec![vec![[0, 0], [0, 1], [0, 2], [0, 3]], Vec::new()];
        let shares = vec![vec![false; 2]; 2];
        let (_offsets, maps, top, _) = tile_layout(&sizes, &whole, &pages_of, &shares, usize::MAX);
        let a = maps[0].as_ref().unwrap();
        let b = maps[1].as_ref().unwrap();
        assert_eq!(a.len(), 4);
        assert_eq!(b.len(), 2);
        assert!(b.iter().all(|t| !a.contains(t)), "incompatible pair must not share tiles: {a:?} vs {b:?}");
        assert_eq!(top, 6);
    }

    #[test]
    fn allowed_overlap_scales_common_console_bytes_to_host_size() {
        // 1 MiB shared out of a 4 MiB (host 4 MiB) and 2 MiB (host 3 MiB) member -> min(1 MiB, 1.5 MiB) = 1 MiB.
        assert_eq!(allowed_overlap(1 << 20, 4 << 20, 4 << 20, 2 << 20, 3 << 20), 1 << 20);
        // Zero common bytes allows zero host overlap even if pages touch.
        assert_eq!(allowed_overlap(0, 4 << 20, 4 << 20, 2 << 20, 2 << 20), 0);
        // Full overlap caps at the smaller member's host size.
        assert_eq!(allowed_overlap(2 << 20, 4 << 20, 4 << 20, 2 << 20, 2 << 20), 2 << 20);
    }
}

#[cfg(test)]
mod tiled_layout_tests {
    // Ported from larpcity/larp#5693.
    use super::*;

    #[test]
    fn a_heap_of_a_row_holds_the_largest_member_placed_whole() {
        assert_eq!(piece_tiles(0, 512, false), 512);
        assert_eq!(piece_tiles(512, 512, false), 512);
        // 3840x2160 with depth and stencil: 63.8 MB.
        assert_eq!(piece_tiles(1021, 512, false), 1024);
        // One larger gets a heap of its size: the others stay as asked.
        assert_eq!(piece_tiles(1021, 512, true), 512);
        assert_eq!(piece_tiles(1021, 0, false), u32::MAX);
        assert_eq!(piece_tiles(1021, 0, true), u32::MAX);
    }

    #[test]
    fn large_depth_targets_nobody_asks_for_have_no_place() {
        const UI: Shape = (3840, 2160);
        const MAP: Shape = (2048, 2048);
        // Those of a pool at 1120x624 that are over 16 MB.
        let pool = [(0x2a278, MAP), (0x2ba67, UI), (0x2c62c, UI)];
        assert_eq!(left_out(&pool, &[]), [0x2a278, 0x2ba67]);
        // One of either shape was asked for: both of that shape have their places again.
        assert_eq!(left_out(&pool, &[UI]), [0x2a278]);
        assert!(left_out(&pool, &[MAP, UI]).is_empty());
        // One alone, and one of many, as the picture's own at a render size of 3840x2160, may be any list's.
        assert!(left_out(&[(1, UI)], &[]).is_empty());
        assert!(left_out(&[(1, UI), (2, UI), (3, UI)], &[]).is_empty());
        assert_eq!(left_out(&[(1, MAP), (2, MAP)], &[]), [1]);
    }

    /// The bytes of the heaps of a pool with the interface's two depth targets, but for those `left` out of it (0: the
    /// map's), and forty targets in tiles over their pages and others.
    fn heaps_without(left: &[usize], by_page: bool) -> Vec<u64> {
        const T: u64 = PAGE as u64;
        const PIECE: u32 = 256;
        // (3840x2160 at 8 bytes a pixel on the host and 5 on the console.)
        let depth = |first: usize| (1013 * T, true, (first..first + 633).map(|page| [0, page]).collect::<Vec<[usize; 2]>>());
        let target = |n: usize| (96 * T, false, (n * 48..n * 48 + 96).map(|page| [0, page]).collect::<Vec<[usize; 2]>>());
        let mut members: Vec<_> = (0..2).filter(|i| !left.contains(i)).map(|i| depth(i * 700)).collect();
        members.extend((0..40).map(target));
        let sizes: Vec<(u64, u64)> = members.iter().map(|m| (m.0, T)).collect();
        let whole: Vec<bool> = members.iter().map(|m| m.1).collect();
        let pages: Vec<Vec<[usize; 2]>> = members.into_iter().map(|m| m.2).collect();
        let shared = |i: usize, j: usize| i != j && pages[i].iter().any(|page| pages[j].contains(page));
        let shares: Vec<Vec<bool>> = (0..sizes.len()).map(|i| (0..sizes.len()).map(|j| shared(i, j)).collect()).collect();
        let lay = if by_page { page_layout } else { tile_layout };
        let (_, _, top, ends) = lay(&sizes, &whole, &pages, &shares, PIECE as usize);
        let row = Row { ends: ends.into(), piece: PIECE };
        row.heaps(top as u32).into_iter().map(|tiles| u64::from(tiles) * T).collect()
    }

    fn do_not_come_back(heaps: &[u64]) -> usize {
        heaps.iter().filter(|&&bytes| bytes > COMES_BACK).count()
    }

    #[test]
    fn what_stays_left_out_makes_no_second_heap_that_does_not_come_back() {
        for by_page in [true, false] {
            let (both, one) = (heaps_without(&[], by_page), heaps_without(&[0], by_page));
            assert_eq!((do_not_come_back(&both), do_not_come_back(&one)), (2, 1), "by_page {by_page}");
            // Left out, the map's target makes no difference: every heap of the next layout is one of the last.
            assert_eq!(fitting(&one, &one, true), (0..one.len()).map(Some).collect::<Vec<_>>());
            // With a place it takes a new heap of 64 MB, on a full card.
            assert_eq!(fitting(&both, &one, false)[..2], [Some(0), None]);
            // The layout after that is rid of it, and as it was before some of the row would have lain in it.
            assert!(!fitting(&one, &both, true).contains(&Some(1)));
            assert!(fitting(&one, &both, false).contains(&Some(1)));
        }
    }

    #[test]
    fn only_targets_of_depth_and_stencil_over_16_mb_may_be_left_out() {
        let depth = |width: u64, height: u32| D3D12_RESOURCE_DESC {
            Dimension: windows::Win32::Graphics::Direct3D12::D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Width: width,
            Height: height,
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: DXGI_FORMAT_R32G8X24_TYPELESS,
            SampleDesc: windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Flags: D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL,
            ..Default::default()
        };
        assert_eq!(large_depth(&depth(3840, 2160)), Some((3840, 2160)));
        assert_eq!(large_depth(&depth(2048, 2048)), Some((2048, 2048)));
        assert_eq!(large_depth(&depth(1024, 1024)), None);
        assert_eq!(large_depth(&D3D12_RESOURCE_DESC { MipLevels: 2, ..depth(2048, 2048) }), None);
        assert_eq!(large_depth(&D3D12_RESOURCE_DESC { Flags: D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, ..depth(3840, 2160) }), None);
        assert_eq!(large_depth(&buffer_desc(64 << 20)), None);
    }

    #[test]
    fn a_row_begins_with_the_large_heaps() {
        let row = Row { ends: vec![100, 130].into(), piece: 16 };
        assert_eq!(row.heap(0), (0, 0, 100));
        assert_eq!(row.heap(99), (0, 0, 100));
        assert_eq!(row.heap(100), (1, 100, 130));
        assert_eq!(row.heap(130), (2, 130, 146));
        assert_eq!(row.heap(145), (2, 130, 146));
        assert_eq!(row.heap(146), (3, 146, 162));
        assert_eq!(row.heaps(150), [100, 30, 16, 4]);
        // A large heap keeps its size where its member ends short of it.
        assert_eq!(row.heaps(120), [100, 30]);
        let one = Row { ends: Arc::new([]), piece: u32::MAX };
        assert_eq!(one.heap(4_000_000), (0, 0, u32::MAX));
        assert_eq!(one.heaps(7), [7]);
        let even = Row { ends: Arc::new([]), piece: 16 };
        assert_eq!(even.heap(40), (2, 32, 48));
        assert_eq!(even.heaps(40), [16, 16, 8]);
    }

    #[test]
    fn a_layout_lies_in_the_smallest_kept_heaps_that_hold_it() {
        assert_eq!(fitting(&[64, 16, 16, 5], &[16, 64, 16, 5, 16], false), [Some(1), Some(0), Some(2), Some(3)]);
        // One more than there were, and one larger than any left.
        assert_eq!(fitting(&[64, 24, 16], &[64, 16], false), [Some(0), None, Some(1)]);
        assert_eq!(fitting(&[16], &[], false), [None]);
        // One that would not come back holds a small part of the row, or only what needs one so large.
        let mb = |mb: u64| mb << 20;
        let kept = [mb(64), mb(16)];
        assert_eq!(fitting(&[mb(16), mb(16)], &kept, false), [Some(1), Some(0)]);
        assert_eq!(fitting(&[mb(16), mb(16)], &kept, true), [Some(1), None]);
        assert_eq!(fitting(&[mb(63), mb(16)], &kept, true), [Some(0), Some(1)]);
    }

    #[test]
    fn a_member_larger_than_a_heap_of_the_row_gets_one_of_its_size() {
        let t = PAGE as u64;
        let pages: Vec<Vec<[usize; 2]>> = (0..4).map(|i| vec![[0, i]]).collect();
        let sizes = [(2 * t, t), (20 * t, t), (18 * t, t), (3 * t, t)];
        let whole = [true, true, true, false];
        let apart = vec![vec![false; 4]; 4];
        // Two large ones that share nothing: a heap each (on 1 MiB), the largest first, then the row.
        let (offsets, maps, top, ends) = tile_layout(&sizes, &whole, &pages, &apart, 4);
        assert_eq!(ends, [32, 64]);
        // The small one goes past what the large one takes of its heap.
        assert_eq!(offsets, [20 * t, 0, 32 * t, 0]);
        assert_eq!(maps[3].as_deref(), Some(&[22, 23, 24][..]));
        assert_eq!(top, 50);
        // The second and the small one share a page with the first: over it, and one large heap is enough.
        let mut shares = apart.clone();
        for (a, b) in [(1, 2), (1, 0), (2, 0)] {
            shares[a][b] = true;
            shares[b][a] = true;
        }
        let (offsets, _, _, ends) = tile_layout(&sizes, &whole, &pages, &shares, 4);
        assert_eq!(ends, [32]);
        assert_eq!(offsets, [0, 0, 0, 0]);
        // One heap for all: nobody has one of its own.
        assert!(tile_layout(&sizes, &whole, &pages, &apart, u32::MAX as usize).3.is_empty());
        // One of no tiles takes none and moves nobody.
        let (offsets, _, top, _) = tile_layout(&[(2 * t, t), (0, t), (t, t)], &[true, true, false], &pages, &apart, 4);
        assert_eq!((offsets[0], offsets[1], top), (0, 0, 3));
    }

    #[test]
    fn a_resources_tiles_are_mapped_heap_by_heap_each_once() {
        let part = |heap, ranges: &[(u32, u32)], skips: &[bool]| Part { heap, ranges: ranges.to_vec(), skips: skips.to_vec() };
        let row = |ends: &[u32], piece: u32| Row { ends: ends.into(), piece };
        let hundreds = row(&[], 100);
        // All in one heap: as they are, nothing left alone.
        assert_eq!(parts(&[3, 4, 7], &hundreds), [part(0, &[(3, 2), (7, 1)], &[])]);
        assert_eq!(parts(&[205, 206], &hundreds), [part(2, &[(5, 2)], &[])]);
        assert_eq!(parts(&[3, 4_000_000], &row(&[], u32::MAX)), [part(0, &[(3, 1), (4_000_000, 1)], &[])]);
        assert!(parts(&[], &hundreds).is_empty());
        // Out of a large heap into the row.
        assert_eq!(
            parts(&[38, 39, 40, 41], &row(&[40], 32)),
            [part(0, &[(38, 2), (0, 2)], &[false, true]), part(1, &[(0, 2), (0, 2)], &[true, false])]
        );
        // Over the end of a heap, and back.
        assert_eq!(
            parts(&[98, 99, 100, 101, 5, 230], &hundreds),
            [
                part(0, &[(98, 2), (0, 2), (5, 1), (0, 1)], &[false, true, false, true]),
                part(1, &[(0, 2), (0, 2), (0, 1), (0, 1)], &[true, false, true, true]),
                part(2, &[(0, 2), (0, 2), (0, 1), (30, 1)], &[true, true, true, false]),
            ]
        );
        // Every tile of any resource is mapped by one part, to the tile named, and the parts have
        // the ranges of all of them.
        let mut seed = 77u32;
        for _ in 0..300 {
            let mut next = |n: u32| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (seed >> 8) % n
            };
            let mut tiles: Vec<u32> = Vec::new();
            while tiles.len() < 40 {
                let first = next(200);
                tiles.extend(first..first + 1 + next(30));
            }
            let mut mapped: Vec<Option<u32>> = vec![None; tiles.len()];
            // Every other time behind two large heaps.
            let row = if next(2) == 0 { row(&[], 32) } else { row(&[48, 112], 32) };
            let starts: Vec<u32> = (0..12).scan(0, |at, _| {
                let (_, first, end) = row.heap(*at);
                *at = end;
                Some(first)
            }).collect();
            for part in parts(&tiles, &row) {
                let (_, from, end) = row.heap(starts[part.heap]);
                let mut at = 0;
                for (r, &(first, count)) in part.ranges.iter().enumerate() {
                    for k in 0..count {
                        if !part.skips.get(r).is_some_and(|&skip| skip) {
                            assert!(from + first + k < end, "inside its heap");
                            assert!(mapped[at].replace(from + first + k).is_none(), "once");
                        }
                        at += 1;
                    }
                }
                assert_eq!(at, tiles.len());
            }
            assert_eq!(mapped.into_iter().map(|t| t.expect("mapped")).collect::<Vec<_>>(), tiles);
        }
    }

    #[test]
    fn a_resources_tiles_go_to_the_heap_in_runs() {
        assert_eq!(ranges(&[4, 5, 6, 0, 1, 9]), vec![(4, 3), (0, 2), (9, 1)]);
        assert_eq!(ranges(&[]), vec![]);
        assert_eq!(ranges(&[7, 7]), vec![(7, 1), (7, 1)]);
    }

    #[test]
    fn members_overlap_only_where_they_share_a_page() {
        let one = |size: u64, address: usize| Packed { size, alignment: 1, heap: 0, address };
        // A (8) shares with C (4); B (6) with none; D has no bytes.
        let ones = [one(8, 0), one(6, 1), one(4, 2), one(0, 3)];
        let mut shares = vec![vec![false; 4]; 4];
        shares[0][2] = true;
        shares[2][0] = true;
        let (offsets, placed) = pack(&ones, &shares, 1);
        assert_eq!(offsets[..3], [0, 8, 0]);
        assert_eq!(placed[0].iter().map(|p| p.1).max(), Some(14));
        assert_eq!(placed[0].len(), 3);
    }

    #[test]
    fn a_heap_tile_holds_only_members_that_share_a_page() {
        const T: u64 = PAGE as u64;
        let page = |n: usize| [1, n];
        // 0: placed whole (depth), two tiles over pages 1 and 2. 1: three
        // tiles over page 1 alone; shares with 0. 2: one tile over page 3.
        let sizes = [(2 * T, T), (3 * T, T), (T, T)];
        let whole = [true, false, false];
        let pages_of = vec![vec![page(1), page(2)], vec![page(1)], vec![page(3)]];
        let mut shares = vec![vec![false; 3]; 3];
        shares[0][1] = true;
        shares[1][0] = true;
        let (offsets, maps, top, _) = tile_layout(&sizes, &whole, &pages_of, &shares, usize::MAX);
        // The whole one on its own pages; 1 over its page, then on 0's
        // second tile (they share), then a new tile (not 2's).
        assert_eq!(offsets[0], 0);
        assert!(maps[0].is_none());
        assert_eq!(maps[1].as_deref(), Some(&[0, 1, 3][..]));
        assert_eq!(maps[2].as_deref(), Some(&[2][..]));
        assert_eq!(top, 4);
        // Sound: no tile holds two members that do not share.
        let mut on = vec![Vec::new(); top as usize];
        for t in 0..2 {
            on[t].push(0);
        }
        for (i, map) in maps.iter().enumerate() {
            for &t in map.iter().flatten() {
                on[t as usize].push(i);
            }
        }
        assert!(on.iter().all(|there| there.iter().all(|&i| there.iter().all(|&j| i == j || shares[i][j]))));
    }

    #[test]
    fn random_pools_never_put_members_that_share_nothing_on_one_tile() {
        const T: u64 = PAGE as u64;
        let mut seed = 0x2545_f491_4f6c_dd1du64;
        let mut rnd = |n: u64| {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            seed % n
        };
        for round in 0..400 {
            // In one heap; in a row of heaps of 16 tiles, more than any member here takes; in a row of 4,
            // where some are larger.
            let piece = [usize::MAX, 16, 4][round % 3];
            let n = 2 + rnd(30) as usize;
            let pool = 4 + rnd(60) as usize;
            let mut sizes = Vec::new();
            let mut whole = Vec::new();
            let mut pages_of: Vec<Vec<[usize; 2]>> = Vec::new();
            for _ in 0..n {
                let count = 1 + rnd(8) as usize;
                let mut its: Vec<[usize; 2]> = Vec::new();
                for _ in 0..count {
                    let page = [0, rnd(pool as u64) as usize];
                    if !its.contains(&page) {
                        its.push(page);
                    }
                }
                // Host copies larger or smaller than the title's pages.
                let tiles = (its.len() as u64 + rnd(4)).saturating_sub(1).max(1);
                sizes.push((tiles * T, T << rnd(2)));
                whole.push(rnd(4) == 0);
                pages_of.push(its);
            }
            let mut shares = vec![vec![false; n]; n];
            for i in 0..n {
                for j in 0..n {
                    shares[i][j] = i != j && pages_of[i].iter().any(|p| pages_of[j].contains(p));
                }
            }
            // By turns with any members on a tile that share a page, and with that very page alone.
            let by_page = round / 3 % 2 == 1;
            let lay = if by_page { page_layout } else { tile_layout };
            let (offsets, maps, top, ends) = lay(&sizes, &whole, &pages_of, &shares, piece);
            let larger = (0..n).filter(|&i| whole[i] && sizes[i].0 / T > piece as u64).count();
            assert!(ends.len() <= larger && ends.is_empty() == (larger == 0), "large heaps for large members only");
            let row = Row { ends: ends.into(), piece: piece.min(u32::MAX as usize) as u32 };
            let mut on: Vec<Vec<usize>> = vec![Vec::new(); top as usize];
            for i in 0..n {
                if whole[i] {
                    assert!(maps[i].is_none());
                    let (first, last) = (offsets[i] / T, (offsets[i] + sizes[i].0).div_ceil(T) - 1);
                    let (heap, from, _) = row.heap(first as u32);
                    assert_eq!((first - u64::from(from)) * T % sizes[i].1, 0, "a whole one keeps its alignment");
                    assert_eq!(heap, row.heap(last as u32).0, "a whole one lies in one heap");
                    for t in offsets[i] / T..(offsets[i] + sizes[i].0).div_ceil(T) {
                        on[t as usize].push(i);
                    }
                } else {
                    let map = maps[i].as_ref().unwrap();
                    assert_eq!(map.len() as u64, sizes[i].0 / T, "every tile mapped");
                    let mut seen = map.clone();
                    seen.sort_unstable();
                    seen.dedup();
                    assert_eq!(seen.len(), map.len(), "no two of a member's tiles on one heap tile");
                    for &t in map {
                        on[t as usize].push(i);
                    }
                }
            }
            for there in &on {
                for &i in there {
                    for &j in there {
                        assert!(i == j || shares[i][j], "members {i} and {j} share no page but a tile");
                    }
                }
            }
            if !by_page {
                continue;
            }
            for (t, there) in on.iter().enumerate().filter(|(_, there)| there.len() > 1) {
                let page = |i: usize| {
                    let k = match &maps[i] {
                        Some(map) => map.iter().position(|&at| at as usize == t).unwrap(),
                        None => t - (offsets[i] / T) as usize,
                    };
                    pages_of[i].get(k).expect("what a member has past its pages is its own")
                };
                assert!(there.iter().all(|&i| page(i) == page(there[0])), "one page on tile {t}");
            }
        }
    }

    #[test]
    fn a_tile_of_the_exact_layout_holds_one_page() {
        let p = PAGE as u64;
        // A depth buffer (whole, a tile more than its pages) over pages 0..8, a target over 7..11, a second depth
        // buffer of the same place and size, a texture over 9..12.
        let sizes = [(9 * p, p), (4 * p, p), (9 * p, p), (3 * p, p)];
        let pages: Vec<Vec<[usize; 2]>> = [0..8, 7..11, 0..8, 9..12].map(|r| r.map(|k| [0, k]).collect()).into();
        let shared = |i: usize, j: usize| i != j && pages[i].iter().any(|page| pages[j].contains(page));
        let shares: Vec<Vec<bool>> = (0..4).map(|i| (0..4).map(|j| shared(i, j)).collect()).collect();
        let whole = [true, false, true, false];
        let (offsets, maps, top, _) = page_layout(&sizes, &whole, &pages, &shares, usize::MAX);
        // The second depth buffer has a tile past its pages, which no other may have: it lies behind the first.
        assert_eq!((offsets[0], offsets[2]), (0, 9 * p));
        // The page the target has with the depth buffer is on the depth buffer's tile, the rest on tiles of their own.
        assert_eq!(maps[1].as_deref(), Some(&[7, 18, 19, 20][..]));
        assert_eq!(maps[3].as_deref(), Some(&[19, 20, 21][..]));
        assert_eq!(top, 22);
        // (The other layout puts the target's page 8 on the depth buffer's first tile.)
        assert!(tile_layout(&sizes, &whole, &pages, &shares, usize::MAX).1[1].as_ref().unwrap()[1..].iter().any(|&t| t < 9));
    }

    #[test]
    fn a_reserved_texture_is_made_in_tiles_and_a_buffer_as_it_is() {
        let texture = D3D12_RESOURCE_DESC {
            Dimension: windows::Win32::Graphics::Direct3D12::D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Alignment: 65536,
            ..Default::default()
        };
        assert_eq!(reserved_desc(&texture).Layout, D3D12_TEXTURE_LAYOUT_64KB_UNDEFINED_SWIZZLE);
        assert_eq!(reserved_desc(&texture).Alignment, 0);
        let buffer = buffer_desc(1 << 16);
        assert_eq!(reserved_desc(&buffer).Layout, buffer.Layout);
    }
}
