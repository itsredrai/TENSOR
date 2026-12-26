//! GPU detiling of addressable, non-XOR streamed block-compressed mips.

use larp_formats::texture::{Dimension, Layout, Swizzle};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::OnceLock;
use std::sync::{Arc, Mutex};
use windows::core::{s, Interface};
use windows::Win32::Graphics::Direct3D12::*;

use crate::hostmem::Pool;

const SHADER: &str = r#"
cbuffer Params : register(b0) {
    uint width, height, row_pitch, bpe;
    uint block_w_log2, block_h_log2, blocks_per_row, block_bytes;
    uint x0, x1, x2, x3, x4, x5, x6, x7;
    uint y0, y1, y2, y3, y4, y5, y6, y7;
};
ByteAddressBuffer tiled : register(t0);
RWByteAddressBuffer out_bytes : register(u0);
[numthreads(GROUP_X, GROUP_Y, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    uint x = id.x, y = id.y;
    if (x >= width || y >= height) return;
    uint src = (((y >> block_h_log2) * blocks_per_row) + (x >> block_w_log2)) * block_bytes;
    src |= ((x & 1) != 0 ? x0 : 0) | ((x & 2) != 0 ? x1 : 0);
    src |= ((x & 4) != 0 ? x2 : 0) | ((x & 8) != 0 ? x3 : 0);
    src |= ((x & 16) != 0 ? x4 : 0) | ((x & 32) != 0 ? x5 : 0);
    src |= ((x & 64) != 0 ? x6 : 0) | ((x & 128) != 0 ? x7 : 0);
    src |= ((y & 1) != 0 ? y0 : 0) | ((y & 2) != 0 ? y1 : 0);
    src |= ((y & 4) != 0 ? y2 : 0) | ((y & 8) != 0 ? y3 : 0);
    src |= ((y & 16) != 0 ? y4 : 0) | ((y & 32) != 0 ? y5 : 0);
    src |= ((y & 64) != 0 ? y6 : 0) | ((y & 128) != 0 ? y7 : 0);
    uint dst = y * row_pitch + x * bpe;
    if (bpe == 8) out_bytes.Store2(dst, tiled.Load2(src));
    else out_bytes.Store4(dst, tiled.Load4(src));
}
"#;

/// The elements a group of the shader takes: a row of them, or four rows of sixteen ([`SQUARE`]).
const GROUPS: [[u32; 2]; 2] = [[64, 1], [16, 4]];

/// TENSOR: `LARP_DETILE_SQUARE=0`: a group untiles a row of 64 elements. On, 16 by 4: the tiled bytes of such a group lie
/// together, those of a row are strewn over the block, and the bus brings short pieces slower. (Measured on a GTX 1650
/// with 64 KB blocks in the PC's memory: elements of 16 bytes 8.2 GB/s by rows and 12.4 so, those of 8 bytes 7.8 to 12.5
/// and 12.6; a plain copy 12.6.)
static SQUARE: crate::live::Live = crate::live::Live::new("LARP_DETILE_SQUARE", true);

struct Pass {
    root: ID3D12RootSignature,
    /// By [`GROUPS`].
    pipelines: [ID3D12PipelineState; 2],
}

static PASS: OnceLock<Option<Pass>> = OnceLock::new();

/// A scratch buffer is reused only after every command holding it finishes.
const SCRATCH_BYTES: u64 = 8 * 1024 * 1024;
struct Scratch<T> {
    buffer: T,
    used: AtomicU64,
}
// A burst of high-detail textures used to allocate an unlimited number of
// default-heap buffers on storage workers, then release them on the next
// burst. Driver work there can block command recording for hundreds of ms.
// Keep a small reusable pool. Overflow is detiled on the requesting CPU
// worker, which already has the complete source data.
const SCRATCH_ARENAS: usize = 2;

struct ScratchPool<T> {
    arenas: Vec<Arc<Scratch<T>>>,
    creating: bool,
}

impl<T> ScratchPool<T> {
    const fn new() -> Self {
        Self {
            arenas: Vec::new(),
            creating: false,
        }
    }
}

static SCRATCH: Mutex<ScratchPool<ID3D12Resource>> = Mutex::new(ScratchPool::new());

fn output_buffer(
    bytes: u64,
    make: impl FnOnce(u64) -> Option<ID3D12Resource>,
) -> Option<(ID3D12Resource, u64, Arc<Scratch<ID3D12Resource>>)> {
    output_buffer_in(&SCRATCH, bytes, make)
}

fn output_buffer_in<T: Clone>(
    scratch: &Mutex<ScratchPool<T>>,
    bytes: u64,
    make: impl FnOnce(u64) -> Option<T>,
) -> Option<(T, u64, Arc<Scratch<T>>)> {
    let len = bytes.checked_next_multiple_of(512)?;
    if len == 0 || len > SCRATCH_BYTES {
        return None;
    }
    let mut pool = scratch.lock().unwrap_or_else(|e| e.into_inner());
    for arena in &pool.arenas {
        // The pool is the only owner once all submitted work has retired.
        // Only this lock can hand out a new reservation on an idle arena.
        let at = if Arc::strong_count(arena) == 1 {
            0
        } else {
            arena.used.load(Ordering::Relaxed)
        };
        if at + len <= SCRATCH_BYTES {
            arena.used.store(at + len, Ordering::Relaxed);
            return Some((arena.buffer.clone(), at, arena.clone()));
        }
    }
    if pool.creating || pool.arenas.len() >= SCRATCH_ARENAS {
        return None;
    }
    pool.creating = true;
    drop(pool);
    let buffer = make(SCRATCH_BYTES);
    let mut pool = scratch.lock().unwrap_or_else(|e| e.into_inner());
    pool.creating = false;
    let arena = Arc::new(Scratch {
        buffer: buffer?,
        used: AtomicU64::new(len),
    });
    pool.arenas.push(arena.clone());
    Some((arena.buffer.clone(), 0, arena))
}

fn pass() -> Option<&'static Pass> {
    PASS.get_or_init(|| {
        let made = make_pass();
        if let Err(e) = &made {
            tracing::warn!(error = %e, "GPU mip detile unavailable; using CPU detile");
        }
        made.ok()
    })
    .as_ref()
}

fn make_pass() -> windows::core::Result<Pass> {
    let host = crate::host::host().ok_or_else(windows::core::Error::empty)?;
    make_pass_for(&host.device)
}

fn make_pass_for(device: &ID3D12Device) -> windows::core::Result<Pass> {
    let params = [
        crate::host::root_param_constants(0, 24),
        crate::host::root_param_descriptor(D3D12_ROOT_PARAMETER_TYPE_SRV, 0),
        crate::host::root_param_descriptor(D3D12_ROOT_PARAMETER_TYPE_UAV, 0),
    ];
    let root = crate::host::root_signature_from_params(device, &params)?;
    let pipeline = |[x, y]: [u32; 2]| -> windows::core::Result<ID3D12PipelineState> {
        let shader = format!("#define GROUP_X {x}\n#define GROUP_Y {y}\n{SHADER}");
        // SAFETY: the descriptions and compiled bytes live through their calls.
        unsafe {
            let code = crate::host::compile(&shader, s!("main"), s!("cs_5_1"))?;
            device.CreateComputePipelineState(&D3D12_COMPUTE_PIPELINE_STATE_DESC {
                pRootSignature: std::mem::transmute_copy(&root),
                CS: D3D12_SHADER_BYTECODE {
                    pShaderBytecode: code.as_ptr().cast(),
                    BytecodeLength: code.len(),
                },
                ..Default::default()
            })
        }
    };
    let pipelines = [pipeline(GROUPS[0])?, pipeline(GROUPS[1])?];
    Ok(Pass { root, pipelines })
}

/// Whether GPU detiling is on: `LARP_GPU_DETILE=0` (or `off`) is the
/// kill-switch and keeps every mip on the CPU detile path, whose levels go
/// up on the copy queue (`Host::mips_send`). TENSOR: a live switch, asked
/// for each level; runtime-only, it never enters a shader-cache key (the
/// shader here is an internal FXC `cs_5_1` helper, not a title pipeline).
pub(crate) fn enabled() -> bool {
    static ON: crate::live::Live = crate::live::Live::new("LARP_GPU_DETILE", true);
    ON.on()
}

/// The source upload and scratch output must live until the mip send finishes.
#[derive(Clone)]
pub(crate) struct Prepared {
    pub raw: ID3D12Resource,
    pub raw_at: u64,
    pub output: ID3D12Resource,
    /// Where its bytes in `output` end; they begin at the footprint's offset.
    output_end: u64,
    _scratch: Arc<Scratch<ID3D12Resource>>,
    pub footprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
    params: [u32; 24],
}

impl Prepared {
    pub(crate) fn scratch_hold(&self) -> impl Send + 'static {
        self._scratch.clone()
    }
}

// SAFETY: D3D12 resources are free-threaded; the source mapping is copied before publication.
unsafe impl Send for Prepared {}

pub(crate) fn prepare(
    layout: &Layout,
    mip: u32,
    source: &[u8],
    mut footprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
    output_bytes: u64,
) -> Option<Prepared> {
    if !enabled() || !supports(layout, mip) || pass().is_none() || source.len() > u32::MAX as usize {
        return None;
    }
    let host = crate::host::host()?;
    let params = parameters(layout, mip, footprint.Footprint.RowPitch)?;
    // What the shader stores ends inside what is reserved and copied from, so that the outputs of one list
    // never touch each other ([`record_wave`]).
    let (row, rows, pitch) = (u64::from(params[0]) * u64::from(params[3]), u64::from(params[1]), u64::from(params[2]));
    if row > pitch || rows.checked_sub(1)? * pitch + row > output_bytes {
        return None;
    }
    let (output, output_at, scratch) =
        output_buffer(output_bytes, |size| host.uav_buffer(Pool::Streamed, size))?;
    let (raw, raw_at, data) = crate::texevents::upload_memory(source.len() as u64)?;
    // SAFETY: upload_memory maps at least source.len() writable bytes at data.
    unsafe { std::ptr::copy_nonoverlapping(source.as_ptr(), data, source.len()) };
    footprint.Offset = output_at;
    Some(Prepared {
        raw,
        raw_at,
        output,
        output_end: output_at + output_bytes,
        _scratch: scratch,
        footprint,
        params,
    })
}

fn parameters(layout: &Layout, mip: u32, row_pitch: u32) -> Option<[u32; 24]> {
    if !supports(layout, mip) {
        return None;
    }
    let m = &layout.mips[mip as usize];
    let base = layout.offset(mip, 0, 0, 0).ok()?;
    let mut params = [0u32; 24];
    params[..8].copy_from_slice(&[
        m.width,
        m.height,
        row_pitch,
        layout.desc.element_bytes,
        layout.block[0].trailing_zeros(),
        layout.block[1].trailing_zeros(),
        m.pitch / layout.block[0],
        layout.alignment.try_into().ok()?,
    ]);
    for bit in 0..8 {
        let x = 1 << bit;
        if x < m.width.min(layout.block[0]) {
            params[8 + bit] = (layout.offset(mip, x, 0, 0).ok()? - base).try_into().ok()?;
        }
        if x < m.height.min(layout.block[1]) {
            params[16 + bit] = (layout.offset(mip, 0, x, 0).ok()? - base).try_into().ok()?;
        }
    }
    Some(params)
}

/// TENSOR: whether the detiles of a wave run together ([`record_wave`]).
static BATCH: crate::live::Live = crate::live::Live::new("LARP_BATCH_DETILE", true);

/// What a wave records, in its order.
enum Command<'a, O, D> {
    Transition(&'a [&'a D], D3D12_RESOURCE_STATES, D3D12_RESOURCE_STATES),
    BindPass,
    Dispatch(&'a D),
    Copy(&'a O),
}

/// The commands of the wave `ops`: with `batch` every detile first, then every copy. Only the detiles move:
/// they read upload bytes nobody writes and write scratch memory of their own; the operations on textures
/// stay in their order. `region` says which scratch buffer a detile writes, from where to where.
fn schedule_wave<'a, O, D: 'a>(
    ops: &'a [O],
    batch: bool,
    detile: impl Fn(&'a O) -> Option<&'a D>,
    region: impl Fn(&D) -> (usize, u64, u64),
    mut emit: impl FnMut(Command<'_, O, D>),
) {
    use Command::*;
    let common = D3D12_RESOURCE_STATE_COMMON;
    let uav = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;
    let source = D3D12_RESOURCE_STATE_COPY_SOURCE;
    if batch {
        let mut arenas = smallvec::SmallVec::<[&D; SCRATCH_ARENAS]>::new();
        let mut spans = smallvec::SmallVec::<[(usize, u64, u64); 16]>::new();
        for d in ops.iter().filter_map(&detile) {
            let span = region(d);
            if !arenas.iter().any(|a| region(a).0 == span.0) {
                arenas.push(d);
            }
            spans.push(span);
        }
        // Reserved by several threads: in no order of their places. (Only what is looked at here is sorted.)
        spans.sort_unstable();
        if spans.windows(2).all(|w| w[0].0 != w[1].0 || w[0].2 <= w[1].1) {
            if arenas.is_empty() {
                ops.iter().for_each(|op| emit(Copy(op)));
                return;
            }
            emit(Transition(&arenas, common, uav));
            emit(BindPass);
            ops.iter().filter_map(&detile).for_each(|d| emit(Dispatch(d)));
            emit(Transition(&arenas, uav, source));
            ops.iter().for_each(|op| emit(Copy(op)));
            emit(Transition(&arenas, source, common));
            return;
        }
    }
    // Memory written twice is copied from before it is written again. (The copies leave the pass bound.)
    let mut bound = false;
    for op in ops {
        let Some(d) = detile(op) else {
            emit(Copy(op));
            continue;
        };
        emit(Transition(&[d], common, uav));
        if !std::mem::replace(&mut bound, true) {
            emit(BindPass);
        }
        emit(Dispatch(d));
        emit(Transition(&[d], uav, source));
        emit(Copy(op));
        emit(Transition(&[d], source, common));
    }
}

/// Records the operations `ops`, whose textures are in the states they need already: `detile` gives those
/// that detile, `copy` records the copy into the texture of any. Every scratch buffer is in the common state
/// again after it.
///
/// TENSOR: after VODKA 0.7.6 ("batched GPU detiling"). Before, every detile had three transitions of its own
/// and bound the pass again, and the card waited for each at its end: in the burst frames of a drive 3.3 ms
/// of the submitting thread went into these lists, most of it in the driver. Now a wave has three for all of
/// them. `LARP_BATCH_DETILE=0`: one detile after the other.
///
/// # Safety
///
/// The list is open and of the graphics or the compute kind, the detiles' resources live until the card has
/// run it, and `copy` records nothing but the copies.
pub(crate) unsafe fn record_wave<'a, O>(
    list: &ID3D12GraphicsCommandList,
    ops: &'a [O],
    detile: impl Fn(&'a O) -> Option<&'a Prepared>,
    copy: impl FnMut(&O),
) {
    // (What was prepared has the pass: `prepare`. A wave without a detile needs none, and compiles none.)
    let pass = PASS.get().and_then(Option::as_ref);
    // SAFETY: as this function's.
    unsafe { record_wave_with(pass, list, ops, BATCH.on(), SQUARE.on(), detile, copy) };
}

// SAFETY: as [`record_wave`]; the pass is of the list's device.
unsafe fn record_wave_with<'a, O>(
    pass: Option<&Pass>,
    list: &ID3D12GraphicsCommandList,
    ops: &'a [O],
    batch: bool,
    square: bool,
    detile: impl Fn(&'a O) -> Option<&'a Prepared>,
    mut copy: impl FnMut(&O),
) {
    let shape = usize::from(square);
    let region = |d: &Prepared| (d.output.as_raw() as usize, d.footprint.Offset, d.output_end);
    schedule_wave(ops, batch, detile, region, |command| match command {
        Command::Transition(arenas, before, after) => {
            let barriers: smallvec::SmallVec<[_; SCRATCH_ARENAS]> =
                arenas.iter().map(|d| crate::host::transition(&d.output, before, after)).collect();
            crate::uploadtell::add(crate::uploadtell::N::BarrierCalls, 1);
            crate::uploadtell::add(crate::uploadtell::N::Barriers, barriers.len() as u64);
            // SAFETY: the list is open and the buffers live until it has run.
            unsafe { list.ResourceBarrier(&barriers) };
        }
        Command::BindPass => {
            let Some(pass) = pass else { return };
            // SAFETY: the list is open and of the pass's device.
            unsafe {
                list.SetComputeRootSignature(&pass.root);
                list.SetPipelineState(&pass.pipelines[shape]);
            }
        }
        // SAFETY: the pass is bound, and what `d` names lives until the list has run.
        Command::Dispatch(d) if pass.is_some() => unsafe { dispatch(list, d, GROUPS[shape]) },
        Command::Dispatch(_) => {}
        Command::Copy(op) => copy(op),
    });
}

// SAFETY: the list is open with the pass bound, its pipeline of groups of `group` elements, and `prepared`'s resources
// live until it has run.
unsafe fn dispatch(list: &ID3D12GraphicsCommandList, prepared: &Prepared, group: [u32; 2]) {
    // SAFETY: as this function's; prepare established row, source, and output bounds.
    unsafe {
        list.SetComputeRoot32BitConstants(0, 24, prepared.params.as_ptr().cast(), 0);
        list.SetComputeRootShaderResourceView(
            1,
            prepared.raw.GetGPUVirtualAddress() + prepared.raw_at,
        );
        list.SetComputeRootUnorderedAccessView(
            2,
            prepared.output.GetGPUVirtualAddress() + prepared.footprint.Offset,
        );
        list.Dispatch(prepared.params[0].div_ceil(group[0]), prepared.params[1].div_ceil(group[1]), 1);
    }
}

/// Only layouts whose addresses the format library can calculate are eligible.
/// The caller retains the CPU detile path for every other layout.
pub(crate) fn supports(layout: &Layout, mip: u32) -> bool {
    let d = &layout.desc;
    let Some(m) = layout.mips.get(mip as usize) else {
        return false;
    };
    d.dimension == Dimension::Tex2d
        && d.depth == 1
        && !layout.thick
        && d.samples == 1
        && d.block == 4
        && matches!(d.element_bytes, 8 | 16)
        && d.swizzle != Swizzle::LINEAR
        && !d.swizzle.xor()
        && layout.addressable()
        && m.tail.is_none()
        && u64::from(m.width) * u64::from(m.height) * u64::from(d.element_bytes) >= 64 * 1024
        && u64::from(m.pitch) * u64::from(m.rows) * u64::from(d.element_bytes) >= 64 * 1024
}

#[cfg(test)]
mod tests {
    use super::*;
    use larp_formats::texture::Desc;

    #[derive(Clone, Copy, Debug, PartialEq)]
    enum Op {
        Gpu(usize, u64, u64),
        Upload,
        CardCopy,
    }

    #[derive(Debug, PartialEq)]
    enum Event {
        Barrier(Vec<usize>, D3D12_RESOURCE_STATES, D3D12_RESOURCE_STATES),
        BindPass,
        Dispatch(Op),
        Copy(Op),
    }

    fn trace(ops: &[Op], batch: bool) -> Vec<Event> {
        let mut events = Vec::new();
        let region = |op: &Op| match *op {
            Op::Gpu(arena, start, end) => (arena, start, end),
            _ => panic!("only a detile has scratch memory"),
        };
        schedule_wave(ops, batch, |op| matches!(op, Op::Gpu(..)).then_some(op), region, |command| {
            events.push(match command {
                Command::Transition(arenas, before, after) => {
                    Event::Barrier(arenas.iter().map(|d| region(d).0).collect(), before, after)
                }
                Command::BindPass => Event::BindPass,
                Command::Dispatch(d) => Event::Dispatch(*d),
                Command::Copy(op) => Event::Copy(*op),
            })
        });
        events
    }

    #[test]
    fn a_wave_detiles_together_and_copies_in_order() {
        use Event::*;
        use Op::*;
        // All of them may write the same texture; buffer 7's places come out of order and beside each other.
        let (a, b, c) = (Gpu(7, 512, 1024), Gpu(3, 0, 512), Gpu(7, 0, 512));
        let ops = [Upload, a, CardCopy, b, Upload, c];
        let common = D3D12_RESOURCE_STATE_COMMON;
        let uav = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;
        let source = D3D12_RESOURCE_STATE_COPY_SOURCE;
        assert_eq!(
            trace(&ops, true),
            [
                Barrier(vec![7, 3], common, uav),
                BindPass,
                Dispatch(a),
                Dispatch(b),
                Dispatch(c),
                Barrier(vec![7, 3], uav, source),
                Copy(Upload),
                Copy(a),
                Copy(CardCopy),
                Copy(b),
                Copy(Upload),
                Copy(c),
                Barrier(vec![7, 3], source, common),
            ]
        );
    }

    #[test]
    fn many_detiles_need_three_transitions() {
        let ops: Vec<_> = (0..32).map(|i| Op::Gpu(1, i * 512, (i + 1) * 512)).collect();
        for (batch, expected) in [(false, 3 * ops.len()), (true, 3)] {
            let events = trace(&ops, batch);
            assert_eq!(events.iter().filter(|e| matches!(e, Event::Barrier(..))).count(), expected);
            assert_eq!(events.iter().filter(|e| matches!(e, Event::BindPass)).count(), 1);
            assert_eq!(events[1], Event::BindPass);
            assert_eq!(events.len(), expected + 2 * ops.len() + 1);
        }
    }

    #[test]
    fn scratch_memory_written_twice_is_copied_from_in_between() {
        use Op::*;
        let a = Gpu(1, 512, 2048);
        for alias in [a, Gpu(1, 0, 1024), Gpu(1, 1024, 1536)] {
            let ops = [a, Upload, Gpu(2, 0, 512), alias];
            assert_eq!(trace(&ops, true), trace(&ops, false));
        }
        assert_eq!(trace(&[Upload, CardCopy], true), [Event::Copy(Upload), Event::Copy(CardCopy)]);
        assert!(trace(&[], true).is_empty());
    }

    #[test]
    fn scratch_pool_bounds_bursts_and_reuses_only_retired_space() {
        let pool = Mutex::new(ScratchPool::new());
        let make = |size| pool.try_lock().ok().map(|_| size);
        let reserve = |size| output_buffer_in(&pool, size, make);
        let first = reserve(1).unwrap();
        let rest = reserve(SCRATCH_BYTES - 512).unwrap();
        assert_eq!(rest.1, 512);
        assert!(Arc::ptr_eq(&first.2, &rest.2));
        let second = reserve(SCRATCH_BYTES).unwrap();
        assert!(!Arc::ptr_eq(&first.2, &second.2));
        drop(first);
        assert!(reserve(512).is_none());
        drop(rest);
        let reused = output_buffer_in(&pool, 512, |_| panic!("should reuse")).unwrap();
        assert_eq!(reused.1, 0);
        assert!(!Arc::ptr_eq(&second.2, &reused.2));
        assert!(reserve(SCRATCH_BYTES + 1).is_none());
        assert!(reserve(u64::MAX).is_none());
    }

    #[test]
    fn scratch_allocation_is_unlocked_and_failure_allows_retry() {
        let pool = Mutex::new(ScratchPool::<u64>::new());
        assert!(output_buffer_in(&pool, 512, |_| {
            assert!(output_buffer_in(&pool, 512, |_| panic!("concurrent allocation")).is_none());
            None
        }).is_none());
        assert!(output_buffer_in(&pool, 512, Some).is_some());
    }

    fn layout(
        swizzle: Swizzle,
        dimension: Dimension,
        width: u32,
        height: u32,
        depth: u32,
    ) -> Layout {
        layout_with(swizzle, dimension, width, height, depth, 16, 1)
    }

    fn layout_with(
        swizzle: Swizzle,
        dimension: Dimension,
        width: u32,
        height: u32,
        depth: u32,
        element_bytes: u32,
        mips: u32,
    ) -> Layout {
        Layout::new(&Desc {
            dimension,
            width,
            height,
            depth,
            mips,
            element_bytes,
            block: 4,
            samples: 1,
            swizzle,
        })
        .expect("valid test layout")
    }

    #[test]
    fn supports_only_addressable_large_2d_bc_mips() {
        use Dimension::{Tex2d, Tex3d};
        assert!(supports(&layout(Swizzle::SW_64KB_S, Tex2d, 512, 512, 1), 0));
        for (swizzle, dimension, width, depth, mip) in [
            (Swizzle::SW_64KB_S_X, Tex2d, 512, 1, 0),
            (Swizzle::LINEAR, Tex2d, 512, 1, 0),
            (Swizzle::SW_64KB_S, Tex3d, 512, 8, 0),
            (Swizzle::SW_64KB_S, Tex2d, 64, 1, 0),
            (Swizzle::SW_64KB_S, Tex2d, 512, 1, 1),
        ] {
            assert!(!supports(
                &layout(swizzle, dimension, width, width, depth),
                mip
            ));
        }
    }

    #[test]
    fn prepare_falls_back_without_touching_a_device_for_ineligible_mips() {
        // LINEAR and XOR-swizzled layouts are CPU-detiled: prepare must
        // decline before it needs a pass, a scratch buffer or an upload.
        for swizzle in [Swizzle::LINEAR, Swizzle::SW_64KB_S_X] {
            let layout = layout(swizzle, Dimension::Tex2d, 512, 512, 1);
            let source = vec![0u8; 1024];
            let footprint = D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default();
            assert!(prepare(&layout, 0, &source, footprint, 1024).is_none());
        }
        // A mip the layout does not have declines the same way.
        let layout = layout(Swizzle::SW_64KB_S, Dimension::Tex2d, 512, 512, 1);
        let source = vec![0u8; 1024];
        let footprint = D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default();
        assert!(prepare(&layout, 9, &source, footprint, 1024).is_none());
    }

    #[test]
    fn shader_addresses_match_layout_across_swizzles_and_mips() {
        for swizzle in [
            Swizzle::SW_256B_S,
            Swizzle::SW_256B_D,
            Swizzle::SW_4KB_S,
            Swizzle::SW_4KB_D,
            Swizzle::SW_64KB_S,
            Swizzle::SW_64KB_D,
        ] {
            for bpe in [8, 16] {
                let layout = layout_with(swizzle, Dimension::Tex2d, 2048, 1536, 1, bpe, 4);
                for mip in 0..layout.desc.mips {
                    if !supports(&layout, mip) {
                        continue;
                    }
                    let m = &layout.mips[mip as usize];
                    let p = parameters(&layout, mip, 0).expect("shader parameters");
                    let base = layout.offset(mip, 0, 0, 0).expect("base");
                    for y in 0..m.height {
                        for x in 0..m.width {
                            let mut offset = ((y >> p[5]) * p[6] + (x >> p[4])) * p[7];
                            for bit in 0..8 {
                                if x & (1 << bit) != 0 {
                                    offset |= p[8 + bit]
                                }
                                if y & (1 << bit) != 0 {
                                    offset |= p[16 + bit]
                                }
                            }
                            assert_eq!(
                                u64::from(offset),
                                layout.offset(mip, x, y, 0).unwrap() - base,
                                "swizzle {:?} {bpe}B mip {mip} ({x},{y})",
                                swizzle
                            );
                        }
                    }
                }
            }
        }
    }

    #[test]
    #[ignore = "requires a D3D12 device"]
    fn gpu_matches_cpu_detile_byte_for_byte() {
        use windows::core::Interface;
        use windows::Win32::Foundation::CloseHandle;
        use windows::Win32::Graphics::Direct3D::D3D_FEATURE_LEVEL_12_0;
        use windows::Win32::Graphics::Dxgi::Common::{
            DXGI_FORMAT_BC1_UNORM, DXGI_FORMAT_BC3_UNORM, DXGI_FORMAT_BC4_UNORM,
            DXGI_FORMAT_BC5_UNORM, DXGI_FORMAT_BC6H_UF16, DXGI_FORMAT_BC7_UNORM, DXGI_SAMPLE_DESC,
        };
        use windows::Win32::System::Threading::{CreateEventW, WaitForSingleObject, INFINITE};

        // SAFETY: the device, queue, buffers and list live until the fence completes.
        unsafe {
            // (Where Windows lacks its debug layer, an optional part, the bytes alone are compared.)
            let mut debug: Option<ID3D12Debug> = None;
            match (D3D12GetDebugInterface(&mut debug), &debug) {
                (Ok(()), Some(debug)) => debug.EnableDebugLayer(),
                _ => eprintln!("no D3D12 debug layer: its errors are not looked for"),
            }
            let mut device = None;
            D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_0, &mut device).expect("D3D12 device");
            let device: ID3D12Device = device.expect("D3D12 device");
            let messages: Option<ID3D12InfoQueue> = device.cast().ok();
            assert_eq!(messages.is_some(), debug.is_some(), "debug messages");
            messages.iter().for_each(|messages| messages.ClearStoredMessages());
            let pass = make_pass_for(&device).expect("detile shader");
            let queue: ID3D12CommandQueue = device
                .CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC {
                    Type: D3D12_COMMAND_LIST_TYPE_DIRECT,
                    ..Default::default()
                })
                .expect("queue");

            fn resource(
                device: &ID3D12Device,
                heap_type: D3D12_HEAP_TYPE,
                desc: &D3D12_RESOURCE_DESC,
                state: D3D12_RESOURCE_STATES,
            ) -> ID3D12Resource {
                let heap = D3D12_HEAP_PROPERTIES {
                    Type: heap_type,
                    ..Default::default()
                };
                let mut out = None;
                // SAFETY: heap and resource descriptions are valid and out holds the returned COM pointer.
                unsafe {
                    device.CreateCommittedResource(
                        &heap,
                        D3D12_HEAP_FLAG_NONE,
                        desc,
                        state,
                        None,
                        &mut out,
                    )
                }
                .expect("resource");
                out.expect("created resource")
            }

            fn buffer(
                device: &ID3D12Device,
                heap_type: D3D12_HEAP_TYPE,
                size: u64,
                flags: D3D12_RESOURCE_FLAGS,
                state: D3D12_RESOURCE_STATES,
            ) -> ID3D12Resource {
                let desc = D3D12_RESOURCE_DESC {
                    Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
                    Width: size,
                    Height: 1,
                    DepthOrArraySize: 1,
                    MipLevels: 1,
                    SampleDesc: DXGI_SAMPLE_DESC {
                        Count: 1,
                        Quality: 0,
                    },
                    Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                    Flags: flags,
                    ..Default::default()
                };
                resource(device, heap_type, &desc, state)
            }

            fn copy_location(
                resource: &ID3D12Resource,
                footprint: Option<D3D12_PLACED_SUBRESOURCE_FOOTPRINT>,
            ) -> D3D12_TEXTURE_COPY_LOCATION {
                let (kind, location) = match footprint {
                    Some(footprint) => (
                        D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
                        D3D12_TEXTURE_COPY_LOCATION_0 {
                            PlacedFootprint: footprint,
                        },
                    ),
                    None => (
                        D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
                        D3D12_TEXTURE_COPY_LOCATION_0 {
                            SubresourceIndex: 0,
                        },
                    ),
                };
                D3D12_TEXTURE_COPY_LOCATION {
                    // SAFETY: the union borrows this live COM resource through command recording.
                    pResource: unsafe { std::mem::transmute_copy(resource) },
                    Type: kind,
                    Anonymous: location,
                }
            }

            let cases = [
                (512, 512, 8, Swizzle::SW_256B_S, DXGI_FORMAT_BC1_UNORM),
                (512, 512, 16, Swizzle::SW_256B_D, DXGI_FORMAT_BC3_UNORM),
                (512, 512, 8, Swizzle::SW_64KB_S, DXGI_FORMAT_BC4_UNORM),
                (512, 512, 16, Swizzle::SW_64KB_S, DXGI_FORMAT_BC5_UNORM),
                (1024, 1024, 8, Swizzle::SW_64KB_D, DXGI_FORMAT_BC1_UNORM),
                (1024, 1024, 16, Swizzle::SW_64KB_S, DXGI_FORMAT_BC7_UNORM),
                (384, 256, 16, Swizzle::SW_4KB_S, DXGI_FORMAT_BC6H_UF16),
                (512, 512, 8, Swizzle::SW_4KB_D, DXGI_FORMAT_BC4_UNORM),
                // (Its rows of blocks are no multiple of a group's.)
                (1048, 520, 8, Swizzle::SW_64KB_S, DXGI_FORMAT_BC1_UNORM),
            ];
            let shapes = [false, true].into_iter().flat_map(|square| cases.map(|case| (square, case)));
            for (square, (width, height, bpe, swizzle, format)) in shapes {
                let layout = layout_with(swizzle, Dimension::Tex2d, width, height, 1, bpe, 1);
                assert!(supports(&layout, 0));
                let m = &layout.mips[0];
                let row_bytes = m.width as usize * bpe as usize;
                let row_pitch = row_bytes.next_multiple_of(256);
                let output_bytes = row_pitch * m.height as usize;
                let texture_desc = D3D12_RESOURCE_DESC {
                    Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                    Width: width as u64,
                    Height: height,
                    DepthOrArraySize: 1,
                    MipLevels: 1,
                    Format: format,
                    SampleDesc: DXGI_SAMPLE_DESC {
                        Count: 1,
                        Quality: 0,
                    },
                    Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
                    ..Default::default()
                };
                let mut footprint = D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default();
                device.GetCopyableFootprints(
                    &texture_desc,
                    0,
                    1,
                    0,
                    Some(&mut footprint),
                    None,
                    None,
                    None,
                );
                assert_eq!(footprint.Footprint.RowPitch as usize, row_pitch);
                let texture = resource(
                    &device,
                    D3D12_HEAP_TYPE_DEFAULT,
                    &texture_desc,
                    D3D12_RESOURCE_STATE_COPY_DEST,
                );
                let raw = buffer(
                    &device,
                    D3D12_HEAP_TYPE_UPLOAD,
                    layout.size,
                    D3D12_RESOURCE_FLAG_NONE,
                    D3D12_RESOURCE_STATE_GENERIC_READ,
                );
                let make_output = |size| {
                    Some(buffer(
                        &device,
                        D3D12_HEAP_TYPE_DEFAULT,
                        size,
                        D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
                        D3D12_RESOURCE_STATE_COMMON,
                    ))
                };
                let (first, first_at, first_scratch) =
                    output_buffer(output_bytes as u64, make_output).expect("first scratch output");
                let (output, output_at, scratch) =
                    output_buffer(output_bytes as u64, make_output).expect("scratch output");
                assert_ne!(output_at, 0, "test a nonzero scratch offset");
                assert!(Arc::ptr_eq(&first_scratch, &scratch));
                let readback = buffer(
                    &device,
                    D3D12_HEAP_TYPE_READBACK,
                    output_bytes as u64,
                    D3D12_RESOURCE_FLAG_NONE,
                    D3D12_RESOURCE_STATE_COPY_DEST,
                );
                let mut tiled = vec![0u8; layout.size as usize];
                let mut seed = 0x9e37_79b9u32;
                for byte in &mut tiled {
                    seed ^= seed << 13;
                    seed ^= seed >> 17;
                    seed ^= seed << 5;
                    *byte = seed as u8;
                }
                let mut ptr = std::ptr::null_mut();
                raw.Map(0, None, Some(&mut ptr)).expect("map upload");
                std::ptr::copy_nonoverlapping(tiled.as_ptr(), ptr.cast::<u8>(), tiled.len());
                raw.Unmap(0, None);
                let prepared = Prepared {
                    raw,
                    raw_at: 0,
                    output,
                    output_end: output_at + output_bytes as u64,
                    _scratch: scratch,
                    footprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                        Offset: output_at,
                        ..footprint
                    },
                    params: parameters(&layout, 0, row_pitch as u32).expect("parameters"),
                };
                let alloc: ID3D12CommandAllocator = device
                    .CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT)
                    .expect("allocator");
                let list: ID3D12GraphicsCommandList = device
                    .CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &alloc, None)
                    .expect("list");
                let texture_location = copy_location(&texture, None);
                let readback_location = copy_location(&readback, Some(footprint));
                // Two detiles into the same subresource: with their copies the wrong way round it would
                // hold zeros.
                let zeros = buffer(
                    &device,
                    D3D12_HEAP_TYPE_UPLOAD,
                    layout.size,
                    D3D12_RESOURCE_FLAG_NONE,
                    D3D12_RESOURCE_STATE_GENERIC_READ,
                );
                zeros.Map(0, None, Some(&mut ptr)).expect("map zeros");
                std::ptr::write_bytes(ptr.cast::<u8>(), 0, tiled.len());
                zeros.Unmap(0, None);
                let previous = Prepared {
                    raw: zeros,
                    raw_at: 0,
                    output: first,
                    output_end: first_at + output_bytes as u64,
                    _scratch: first_scratch,
                    footprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                        Offset: first_at,
                        ..footprint
                    },
                    params: prepared.params,
                };
                let wave = [previous, prepared];
                record_wave_with(Some(&pass), &list, &wave, true, square, Some, |d| {
                    let from = copy_location(&d.output, Some(d.footprint));
                    list.CopyTextureRegion(&texture_location, 0, 0, 0, &from, None);
                });
                list.ResourceBarrier(&[crate::host::transition(
                    &texture,
                    D3D12_RESOURCE_STATE_COPY_DEST,
                    D3D12_RESOURCE_STATE_COPY_SOURCE,
                )]);
                list.CopyTextureRegion(&readback_location, 0, 0, 0, &texture_location, None);
                list.Close().expect("close");
                queue.ExecuteCommandLists(&[Some(list.cast().expect("command list"))]);
                let fence: ID3D12Fence =
                    device.CreateFence(0, D3D12_FENCE_FLAG_NONE).expect("fence");
                let event = CreateEventW(None, false, false, None).expect("event");
                queue.Signal(&fence, 1).expect("signal");
                fence.SetEventOnCompletion(1, event).expect("fence event");
                WaitForSingleObject(event, INFINITE);
                let _ = CloseHandle(event);

                let mut expected = vec![0u8; row_bytes * m.height as usize];
                layout
                    .detile(&tiled, 0, 0, &mut expected, row_bytes, 0)
                    .expect("CPU detile");
                let mut ptr = std::ptr::null_mut();
                readback.Map(0, None, Some(&mut ptr)).expect("map readback");
                let bytes = std::slice::from_raw_parts(ptr.cast::<u8>(), output_bytes);
                for y in 0..m.height as usize {
                    assert_eq!(
                        &bytes[y * row_pitch..y * row_pitch + row_bytes],
                        &expected[y * row_bytes..(y + 1) * row_bytes],
                        "{width}x{height} {bpe}B swizzle {:?}, square groups {square}, row {y}",
                        swizzle
                    );
                }
                readback.Unmap(0, None);
                let Some(messages) = &messages else { continue };
                let mut errors = Vec::new();
                for i in 0..messages.GetNumStoredMessages() {
                    let mut size = 0;
                    if messages.GetMessage(i, None, &mut size).is_err() || size == 0 {
                        continue;
                    }
                    let mut storage = vec![0u64; size.div_ceil(8)];
                    let message = storage.as_mut_ptr().cast::<D3D12_MESSAGE>();
                    if messages.GetMessage(i, Some(message), &mut size).is_ok()
                        && (*message).Severity.0 <= D3D12_MESSAGE_SEVERITY_ERROR.0
                    {
                        let text = std::slice::from_raw_parts(
                            (*message).pDescription,
                            (*message).DescriptionByteLength,
                        );
                        errors.push(String::from_utf8_lossy(text).into_owned());
                    }
                }
                assert!(
                    errors.is_empty(),
                    "D3D12 debug errors for {width}x{height} {bpe}B {:?}: {errors:?}",
                    swizzle
                );
                messages.ClearStoredMessages();
            }
        }
    }
}
