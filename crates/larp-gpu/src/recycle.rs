//! TENSOR: at a change of the upscaler's mode in the middle of play, what the title makes again just as it was is given
//! back and not made anew.
//!
//! The title answers a change with its frame reset: it lets all its render targets and two large buffers go and makes them
//! again, most of them with the description they had, since only some follow the size drawn. On a GTX 1650 with its memory
//! full that was 350 to 400 MB made anew at each change, 1.4 ms an object, while the old ones were still there; and 512 MB
//! of room for them (`crate::room`), another 0.3 to 0.8 s of the picture standing still.
//!
//! - **Targets with memory of their own** ([`offer`], [`take`]; `LARP_RECYCLE_TARGETS`). The host texture of one let go of in
//!   a reset the layer asked for is held for the next object of the same description, clear value and formats. The title has
//!   its card at rest before it frees anything, so no list to come uses the old object. The new one begins in the layout the
//!   title makes it in, where the old one's last barriers left it elsewhere: barriers ahead of the next submission take it
//!   there ([`barriers`]), with what it holds kept. That is the picture of the last frame, in a target the title takes for
//!   new; on the console it is whatever lay in that memory. One the title takes out of no layout and reads unwritten is
//!   cleared, as a member of the alias pool is (`crate::barriers` `POOL_ZEROS`).
//! - One that follows the size drawn until now ([`follows`]) is not held: nobody asks for it again, and its memory is what the
//!   new ones need.
//! - **Large buffers of the GPU's** ([`buffer_over`], [`buffer`]; `LARP_RECYCLE_BUFFERS`): the 45 and 24 MB the title makes
//!   anew some seconds later (`crate::poolheap` `owned_in_pieces`), with zeros written into them as a new one has.
//!
//! What nobody asked for goes after [`HELD_FOR`].
//!
//! The buffers are off: they have not been seen in the game yet, and what they save is made after the change itself.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use windows::Win32::Graphics::Direct3D12::ID3D12Resource;

use crate::live::Live;
use crate::resource::HostTexture;

static TARGETS: Live = Live::new("LARP_RECYCLE_TARGETS", true);
static BUFFERS: Live = Live::new("LARP_RECYCLE_BUFFERS", false);

/// Whether targets are given back: they need no room then (`crate::room`).
pub(crate) fn on() -> bool {
    TARGETS.on()
}

/// How long after the layer asked for a reset what is let go of is held: the targets are made again in the first frame,
/// the buffers 1.4 to 5 s later; in milliseconds.
const HELD_FOR: [u64; 2] = [2_000, 12_000];

/// When the layer last asked the title for a reset ([`asked`]), in milliseconds of [`crate::host::now_ms`]; 0: never.
static ASKED: AtomicU64 = AtomicU64::new(0);

/// The layer asks the title for its frame reset now. (At every frame until the title has taken it.)
pub(crate) fn asked() {
    ASKED.store(crate::host::now_ms().max(1), Relaxed);
    TAKES.store(true, Relaxed);
}

/// Whether targets let go of are held: until the first lists of the new mode. By then the title has made what it makes,
/// and one let go of later would only lie there.
static TAKES: AtomicBool = AtomicBool::new(false);

/// The first submission since the title took its new sizes.
pub(crate) fn sent() {
    TAKES.store(false, Relaxed);
}

/// Whether what is let go of now is let go of by a reset the layer asked for: `kind` 0 targets, 1 buffers.
fn open(kind: usize) -> bool {
    let asked = ASKED.load(Relaxed);
    asked != 0 && crate::host::now_ms().saturating_sub(asked) < HELD_FOR[kind]
}

fn lock<T>(what: &Mutex<T>) -> MutexGuard<'_, T> {
    what.lock().unwrap_or_else(PoisonError::into_inner)
}

/// What the title says of a texture it makes: objects of one key have host textures made alike.
#[derive(Clone, PartialEq, Eq, Debug)]
pub(crate) struct Key {
    /// Dimension, alignment, width, height, depth or slices, levels, format, samples and their quality, layout, flags.
    pub(crate) desc: [u64; 11],
    pub(crate) clear: Option<[u32; 5]>,
    pub(crate) casts: Box<[u32]>,
}

/// What is held, `T` by its key.
struct Held<T>(Vec<(Key, T)>);

impl<T> Held<T> {
    /// The one let go of first of that key: the title makes its objects in the order it always does, so the one that was
    /// what the new one is comes back to it.
    fn take(&mut self, key: &Key) -> Option<T> {
        let at = self.0.iter().position(|(held, _)| held == key)?;
        Some(self.0.remove(at).1)
    }
}

static HELD: Mutex<Held<Arc<HostTexture>>> = Mutex::new(Held(Vec::new()));

/// Whether a target of `width` by `height` has a size that follows `drawn`: it, or a half of it, or a half of that and so
/// on, each side rounded up or down.
fn follows([width, height]: [u64; 2], drawn: [u32; 2]) -> bool {
    drawn[0] != 0
        && drawn[1] != 0
        && (0..7).any(|half| {
            let side = |all: u32, asked: u64| {
                let all = u64::from(all);
                asked == (all >> half).max(1) || asked == all.div_ceil(1 << half)
            };
            side(drawn[0], width) && side(drawn[1], height)
        })
}

/// The title lets a target go whose host texture is `host`, with memory of its own. Given back where it is not held.
pub(crate) fn offer(key: impl FnOnce() -> Key, host: Arc<HostTexture>) -> Option<Arc<HostTexture>> {
    if !TAKES.load(Relaxed) || !open(0) || !TARGETS.on() {
        return Some(host);
    }
    let key = key();
    if follows([key.desc[2], key.desc[3]], crate::changeline::drawn()) {
        return Some(host);
    }
    lock(&HELD).0.push((key, host));
    None
}

/// The host texture held for an object of `key`, if there is one.
pub(crate) fn take(key: impl FnOnce() -> Key) -> Option<Arc<HostTexture>> {
    let mut held = lock(&HELD);
    if held.0.is_empty() {
        return None;
    }
    held.take(&key())
}

/// The barriers owed to textures given back ([`barriers`]): the old host copy, which knows the layouts, and the layout the
/// new one begins in.
static OWED: Mutex<Vec<(Arc<HostTexture>, u32)>> = Mutex::new(Vec::new());

/// The texture of `old` goes on as another object's, made in host layout `layout`.
pub(crate) fn given(old: Arc<HostTexture>, layout: u32) {
    crate::changeline::given_back(old.host_bytes());
    lock(&OWED).push((old, layout));
}

/// For the submission that comes next: the barriers of the textures given back since the last, and those textures, to be
/// held until it has run. (The lists of the old objects were all submitted: the title waited for them.)
pub(crate) fn barriers() -> (Vec<crate::barriers::Texture>, Vec<Arc<HostTexture>>) {
    let owed = std::mem::take(&mut *lock(&OWED));
    let mut all = Vec::new();
    for (old, layout) in &owed {
        for (sub, was) in old.layouts() {
            all.extend(crate::barriers::carried(&old.texture, sub, was, *layout));
        }
    }
    (all, owed.into_iter().map(|(old, _)| old).collect())
}

/// Large buffers held, with their size.
struct Buffers(Vec<(u64, ID3D12Resource)>);
// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Buffers {}
static SPARE: Mutex<Buffers> = Mutex::new(Buffers(Vec::new()));
/// Those given back that zeros go into with the next submission.
static TO_ZERO: Mutex<Buffers> = Mutex::new(Buffers(Vec::new()));

/// Buffer `buffer` of `size` bytes, made in pieces, is not used any more.
pub(crate) fn buffer_over(buffer: &ID3D12Resource, size: u64) {
    if open(1) && BUFFERS.on() {
        lock(&SPARE).0.push((size, buffer.clone()));
    }
}

/// A buffer of `size` bytes held, zeroed ahead of the next submission's lists.
pub(crate) fn buffer(size: u64) -> Option<ID3D12Resource> {
    if lock(&SPARE).0.is_empty() {
        return None;
    }
    crate::ownedslab::zeros_to_copy()?;
    let buffer = {
        let mut spare = lock(&SPARE);
        let at = spare.0.iter().position(|(held, _)| *held == size)?;
        spare.0.swap_remove(at).1
    };
    crate::changeline::given_back(size);
    lock(&TO_ZERO).0.push((size, buffer.clone()));
    Some(buffer)
}

/// The buffers given back since the last call, and their bytes.
pub(crate) fn to_zero() -> Vec<(u64, ID3D12Resource)> {
    let mut all = lock(&TO_ZERO);
    if all.0.is_empty() {
        return Vec::new();
    }
    std::mem::take(&mut all.0)
}

/// At each present: what nobody asked for in time goes.
pub(crate) fn frame() {
    if ASKED.load(Relaxed) == 0 {
        return;
    }
    if !open(0) {
        let left = std::mem::take(&mut lock(&HELD).0);
        if !left.is_empty() {
            let mb = left.iter().map(|(_, texture)| texture.host_bytes()).sum::<u64>() >> 20;
            tracing::info!(targets = left.len(), mb, "upscaler: targets of the old mode that the new one did not ask for go");
        }
        for (_, texture) in left {
            crate::host::retire(texture);
        }
    }
    if !open(1) {
        for (_, buffer) in std::mem::take(&mut lock(&SPARE).0) {
            crate::host::retire(buffer);
        }
        ASKED.store(0, Relaxed);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key(width: u64, format: u64, clear: Option<[u32; 5]>, casts: &[u32]) -> Key {
        Key { desc: [3, 0, width, 1080, 1, 1, format, 1, 0, 0, 5], clear, casts: casts.into() }
    }

    /// An object gets the texture of one said to be the same in all, the first let go of first; none is given twice.
    #[test]
    fn a_target_is_given_back_only_to_one_made_alike_and_once() {
        let mut held = Held(vec![
            (key(1920, 10, None, &[]), 'a'),
            (key(1920, 10, Some([10, 0, 0, 0, 0]), &[]), 'b'),
            (key(1920, 10, None, &[]), 'c'),
            (key(1920, 10, None, &[61]), 'd'),
        ]);
        assert_eq!(held.take(&key(1920, 11, None, &[])), None);
        assert_eq!(held.take(&key(960, 10, None, &[])), None);
        assert_eq!(held.take(&key(1920, 10, None, &[])), Some('a'));
        assert_eq!(held.take(&key(1920, 10, None, &[])), Some('c'));
        assert_eq!(held.take(&key(1920, 10, None, &[])), None);
        assert_eq!(held.take(&key(1920, 10, Some([10, 0, 0, 0, 1]), &[])), None);
        assert_eq!(held.take(&key(1920, 10, Some([10, 0, 0, 0, 0]), &[])), Some('b'));
        assert_eq!(held.take(&key(1920, 10, None, &[61])), Some('d'));
    }

    /// On the card, by its debug layer where Windows has it: a target left as a render target begins as the next object's in
    /// another layout with what it held, one that only the compute queue takes out of its layout without; and the light
    /// upscaler's textures of the size shown go from one context to the next.
    #[test]
    #[ignore = "requires a D3D12 device"]
    fn what_is_given_back_is_taken_over_on_the_card() {
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_12_0;
        use windows::Win32::Graphics::Direct3D12::*;
        use windows::Win32::Graphics::Dxgi::Common::*;
        use windows::core::Interface;

        use crate::barriers::{LAYOUT_COMMON, LAYOUT_COPY_SOURCE, WHOLE, carried, record_textures};
        const RENDER_TARGET: u32 = 2;
        const SIDE: u32 = 64;
        // SAFETY: plain calls on objects that live until the queue has run its list.
        unsafe {
            let mut debug: Option<ID3D12Debug> = None;
            match (D3D12GetDebugInterface(&mut debug), &debug) {
                (Ok(()), Some(debug)) => debug.EnableDebugLayer(),
                _ => eprintln!("no D3D12 debug layer: its errors are not looked for"),
            }
            let mut device: Option<ID3D12Device> = None;
            D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_0, &mut device).expect("a device");
            let device = device.unwrap();
            let make = |kind, desc: &D3D12_RESOURCE_DESC, state| {
                let heap = D3D12_HEAP_PROPERTIES { Type: kind, ..Default::default() };
                let mut made: Option<ID3D12Resource> = None;
                device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, desc, state, None, &mut made).expect("a resource");
                made.unwrap()
            };
            let one = DXGI_SAMPLE_DESC { Count: 1, Quality: 0 };
            let target = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                Width: SIDE.into(),
                Height: SIDE,
                DepthOrArraySize: 1,
                MipLevels: 1,
                Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                SampleDesc: one,
                Flags: D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
                ..Default::default()
            };
            let read = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
                Width: u64::from(SIDE * 256),
                Height: 1,
                DepthOrArraySize: 1,
                MipLevels: 1,
                SampleDesc: one,
                Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                ..Default::default()
            };
            let texture = make(D3D12_HEAP_TYPE_DEFAULT, &target, D3D12_RESOURCE_STATE_COMMON);
            let other = make(D3D12_HEAP_TYPE_DEFAULT, &target, D3D12_RESOURCE_STATE_COMMON);
            let back = make(D3D12_HEAP_TYPE_READBACK, &read, D3D12_RESOURCE_STATE_COPY_DEST);
            let queue: ID3D12CommandQueue = device.CreateCommandQueue(&Default::default()).unwrap();
            let memory: ID3D12CommandAllocator = device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
            let list: ID3D12GraphicsCommandList =
                device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &memory, None).unwrap();
            let views: ID3D12DescriptorHeap = device
                .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC {
                    Type: D3D12_DESCRIPTOR_HEAP_TYPE_RTV,
                    NumDescriptors: 1,
                    ..Default::default()
                })
                .unwrap();
            let view = views.GetCPUDescriptorHandleForHeapStart();
            device.CreateRenderTargetView(&texture, None, view);
            // What the old object's lists did.
            record_textures(&list, carried(&texture, WHOLE, LAYOUT_COMMON, RENDER_TARGET).as_slice());
            list.ClearRenderTargetView(view, &[1.0, 0.0, 1.0, 0.0], None);
            // The new one's beginning, and its first use.
            record_textures(&list, carried(&texture, WHOLE, RENDER_TARGET, LAYOUT_COMMON).as_slice());
            record_textures(&list, carried(&other, WHOLE, crate::barriers::LAYOUT_UNDEFINED, LAYOUT_COMMON).as_slice());
            assert!(carried(&texture, WHOLE, LAYOUT_COMMON, LAYOUT_COMMON).is_none());
            record_textures(&list, carried(&texture, WHOLE, LAYOUT_COMMON, LAYOUT_COPY_SOURCE).as_slice());
            let place = D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                Offset: 0,
                Footprint: D3D12_SUBRESOURCE_FOOTPRINT {
                    Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                    Width: SIDE,
                    Height: SIDE,
                    Depth: 1,
                    RowPitch: 256,
                },
            };
            let to = D3D12_TEXTURE_COPY_LOCATION {
                pResource: std::mem::transmute_copy(&back),
                Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
                Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: place },
            };
            let from = D3D12_TEXTURE_COPY_LOCATION {
                pResource: std::mem::transmute_copy(&texture),
                Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
                Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
            };
            list.CopyTextureRegion(&to, 0, 0, 0, &from, None);
            list.Close().unwrap();
            queue.ExecuteCommandLists(&[Some(list.cast().unwrap())]);
            let fence: ID3D12Fence = device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
            queue.Signal(&fence, 1).unwrap();
            while fence.GetCompletedValue() == 0 {
                std::thread::sleep(std::time::Duration::from_millis(1));
            }
            device.GetDeviceRemovedReason().expect("the device is there");
            let mut bytes = std::ptr::null_mut();
            back.Map(0, None, Some(&mut bytes)).unwrap();
            for y in 0..SIDE as usize {
                let row = std::slice::from_raw_parts(bytes.cast::<u8>().add(y * 256), 4 * SIDE as usize);
                assert!(row.chunks(4).all(|pixel| pixel == [255, 0, 255, 0]), "row {y}");
            }
            if let Ok(messages) = device.cast::<ID3D12InfoQueue>() {
                assert_eq!(messages.GetNumStoredMessages(), 0, "messages of the debug layer");
            }
            crate::light::tests::contexts_share(&device);
        }
    }

    /// The sizes that follow the size drawn are told from those that stay.
    #[test]
    fn what_follows_the_size_drawn_is_told_from_what_stays() {
        let drawn = [1120, 624];
        for size in [[1120, 624], [560, 312], [280, 156], [140, 78], [70, 39], [35, 20], [35, 19], [18, 10]] {
            assert!(follows(size, drawn), "{size:?}");
        }
        for size in [[1920, 1080], [960, 540], [960, 544], [1120, 1120], [1024, 1024], [256, 256], [560, 624]] {
            assert!(!follows(size, drawn), "{size:?}");
        }
        assert!(!follows([1, 1], [0, 0]));
    }
}
