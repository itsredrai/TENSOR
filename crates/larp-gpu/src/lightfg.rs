//! TENSOR's own frame generation: one to five pictures between two of the title's, made of both, of the title's motion
//! vectors and of its depth. For cards on which the others cost too much or do not run at all: no optical flow, no
//! library of a vendor's, one picture's worth of small textures.
//!
//! The programs are `lightfg.hlsl`, one for each pass. What a pass reads, writes and clears, where it runs and what the
//! textures between the passes are stands in one table ([`PASSES`], [`OWN`]): the barriers, the views and the textures all
//! follow from it, so a program that wants another texture is a line there. The pictures are shown by [`crate::lightshow`],
//! which also says on which queue this is recorded.
//!
//! `LARP_LIGHTFG_HLSL=<file>` takes the programs from a file and again whenever it changes, for the bench.

use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::SystemTime;

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use crate::host::transition;
use crate::light::{near_plane, read_as, read_view, written_view};

const SOURCE: &str = include_str!("lightfg.hlsl");

/// The sizes a pass runs at and a texture has.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Size {
    /// What the title draws at.
    Drawn,
    /// The field's: half of that, rounded up.
    Field,
    /// The picture's.
    Shown,
}

/// A texture a pass names.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Of {
    /// The title's depth and motion vectors of the newer frame.
    Depth,
    Vectors,
    /// The title's newer picture, without its interface, and the one before it.
    Now,
    Was,
    /// The picture to make.
    Made,
    /// One of [`OWN`] by its place there: this pair's, and, where a texture is kept in turns, the pair's before.
    Own(usize),
    OwnBefore(usize),
}

/// A texture between the passes.
struct Own {
    size: Size,
    format: DXGI_FORMAT,
    /// Two that take turns: the one written for this pair is read again for the next.
    turns: bool,
}

struct Pass {
    at: Size,
    /// t0, t1, ... and u0, u1, ...
    reads: &'static [Of],
    writes: &'static [Of],
    /// Set to 0 ahead of the pass; a texture of whole numbers.
    clears: &'static [Of],
}

/// The field as the pixels of the newer frame land in it half way; the nearest and the farthest thing at each of its places,
/// with their way and distance; the distances of both frames; the ways of both, by which a road is told from the car over
/// it; and the field of what has left the picture since the older frame.
const THROWN: usize = 0;
const FRONT: usize = 1;
const BACK: usize = 2;
const SOLID: usize = 3;
const MOVED: usize = 4;
const LEFT: usize = 5;
const OWN: [Own; 6] = [
    Own { size: Size::Field, format: DXGI_FORMAT_R32_UINT, turns: false },
    Own { size: Size::Field, format: DXGI_FORMAT_R16G16B16A16_FLOAT, turns: false },
    Own { size: Size::Field, format: DXGI_FORMAT_R16G16B16A16_FLOAT, turns: false },
    Own { size: Size::Drawn, format: DXGI_FORMAT_R16_FLOAT, turns: true },
    Own { size: Size::Drawn, format: DXGI_FORMAT_R16G16_FLOAT, turns: true },
    Own { size: Size::Field, format: DXGI_FORMAT_R32_UINT, turns: false },
];

/// The passes in their order; the number of one is what `PASS` is defined as for its program.
const PASSES: [Pass; 3] = [
    Pass {
        at: Size::Drawn,
        reads: &[Of::Depth, Of::Vectors, Of::OwnBefore(SOLID), Of::OwnBefore(MOVED)],
        writes: &[Of::Own(THROWN), Of::Own(SOLID), Of::Own(MOVED), Of::Own(LEFT)],
        clears: &[Of::Own(THROWN), Of::Own(LEFT)],
    },
    Pass {
        at: Size::Field,
        reads: &[
            Of::Own(THROWN),
            Of::Own(SOLID),
            Of::Vectors,
            Of::OwnBefore(SOLID),
            Of::Own(LEFT),
            Of::OwnBefore(MOVED),
        ],
        writes: &[Of::Own(FRONT), Of::Own(BACK)],
        clears: &[],
    },
    Pass {
        at: Size::Shown,
        reads: &[
            Of::Now,
            Of::Was,
            Of::Own(FRONT),
            Of::Own(BACK),
            Of::Own(SOLID),
            Of::OwnBefore(SOLID),
            Of::Vectors,
            Of::OwnBefore(MOVED),
        ],
        writes: &[Of::Made],
        clears: &[],
    },
];

/// Every program runs in groups of 8 x 8.
const GROUP: u32 = 8;

/// The views of a pass: as many as the pass with the most reads and writes.
const READ: u32 = 8;
const WRITTEN: u32 = 4;
const TABLE: u32 = READ + WRITTEN;
/// Pictures whose views last until their lists have run.
const RING: u32 = 64;
/// The views of a picture.
const PAIR: u32 = PASSES.len() as u32 * TABLE;

/// The constants of the programs, as `lightfg.hlsl` names them.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
struct Given {
    drawn: [u32; 2],
    shown: [u32; 2],
    field: [u32; 2],
    vectors_size: [u32; 2],
    vectors: [f32; 2],
    jitter: [f32; 2],
    jitter_was: [f32; 2],
    near: f32,
    far: f32,
    flags: u32,
    step: u32,
    share: f32,
    spare: f32,
}

const CONSTANTS: u32 = (size_of::<Given>() / 4) as u32;
const _: () = assert!(CONSTANTS == 20);

/// [`Given::flags`]. (The second is for a picture made without an older one, which this layer has not to make.)
const NOT_INVERTED: u32 = 1;
const NOTHING_BEFORE: u32 = 2;

/// A pixel's number in the field takes 21 bits: of a larger picture every second pixel of each side goes in.
const MOST_NUMBERS: u64 = 1 << 21;

/// The far plane, where the title names none of use.
const FARTHEST: f32 = 20_000.0;

/// What a frame's upscaler dispatch told of it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Told {
    pub drawn: [u32; 2],
    pub shown: [u32; 2],
    /// The part of the vectors' texture in use, and what takes a vector to its pixels: from the newer frame to the older.
    pub vectors_size: [u32; 2],
    pub vectors_scale: [f32; 2],
    /// In drawn pixels: a place x of the scene lies at x + jitter in the picture the title drew.
    pub jitter: [f32; 2],
    pub planes: [f32; 2],
    pub inverted: bool,
}

/// `was`: the jitter of the frame before, if the older picture and its distances belong to it.
/// `share`: how far the picture to make is on the way from the newer frame to the older.
fn given(now: &Told, was: Option<[f32; 2]>, share: f32) -> Given {
    let scale = |v: f32| if v == 0.0 { 1.0 } else { v };
    let over = |v: f32, side: u32| v / side.max(1) as f32;
    let jitter = |of: [f32; 2]| [over(of[0], now.drawn[0]), over(of[1], now.drawn[1])];
    let far = now.planes.into_iter().filter(|p| p.is_finite() && *p > 0.0).fold(0.0, f32::max);
    Given {
        drawn: now.drawn,
        shown: now.shown,
        field: side_of(Size::Field, now.drawn, now.shown),
        vectors_size: now.vectors_size,
        vectors: [
            over(scale(now.vectors_scale[0]), now.vectors_size[0]),
            over(scale(now.vectors_scale[1]), now.vectors_size[1]),
        ],
        jitter: jitter(now.jitter),
        jitter_was: jitter(was.unwrap_or(now.jitter)),
        near: near_plane(now.planes),
        far: if far > 10.0 { far.min(FARTHEST) } else { FARTHEST },
        flags: if now.inverted { 0 } else { NOT_INVERTED } | if was.is_none() { NOTHING_BEFORE } else { 0 },
        step: if u64::from(now.drawn[0]) * u64::from(now.drawn[1]) > MOST_NUMBERS { 2 } else { 1 },
        share,
        spare: 0.0,
    }
}

fn side_of(size: Size, drawn: [u32; 2], shown: [u32; 2]) -> [u32; 2] {
    match size {
        Size::Drawn => drawn,
        Size::Field => drawn.map(|side| side.div_ceil(2)),
        Size::Shown => shown,
    }
}

/// Bytes of a texel of the formats in use here.
fn texel(format: DXGI_FORMAT) -> u64 {
    match format {
        DXGI_FORMAT_R16G16B16A16_FLOAT | DXGI_FORMAT_R32G32_FLOAT | DXGI_FORMAT_R32G32_UINT => 8,
        DXGI_FORMAT_R32G32B32A32_FLOAT => 16,
        DXGI_FORMAT_R16_FLOAT | DXGI_FORMAT_R8G8_UNORM | DXGI_FORMAT_R16_UINT => 2,
        DXGI_FORMAT_R8_UNORM => 1,
        _ => 4,
    }
}

/// What the textures of a size take of the card: those between the passes, and the two pictures.
pub(crate) fn bytes(drawn: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT) -> [u64; 2] {
    let of = |size: [u32; 2], format| u64::from(size[0]) * u64::from(size[1]) * texel(format);
    let small = OWN.iter().map(|own| of(side_of(own.size, drawn, shown), own.format) * if own.turns { 2 } else { 1 }).sum();
    [small, 2 * of(shown, format)]
}

/// What the programs are recorded with.
struct Programs {
    views: ID3D12DescriptorHeap,
    /// The same views where the processor reads them: a clear asks for both.
    clear: ID3D12DescriptorHeap,
    step: u32,
    next: AtomicU32,
    root: ID3D12RootSignature,
    made: Mutex<Made>,
}

type All = Vec<ID3D12PipelineState>;

struct Made {
    all: All,
    /// The state of the file they are from, if one was named.
    from: Option<SystemTime>,
    /// Replaced ones: lists on their way may still name them.
    old: Vec<All>,
    looked: u32,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Programs {}
// SAFETY: as above.
unsafe impl Sync for Programs {}

/// The file the programs are taken from instead, for the bench.
fn file() -> Option<&'static PathBuf> {
    static FILE: OnceLock<Option<PathBuf>> = OnceLock::new();
    FILE.get_or_init(|| std::env::var_os("LARP_LIGHTFG_HLSL").filter(|v| !v.is_empty()).map(PathBuf::from)).as_ref()
}

fn stamp(file: &std::path::Path) -> Option<SystemTime> {
    std::fs::metadata(file).ok()?.modified().ok()
}

static PROGRAMS: OnceLock<Result<Programs, String>> = OnceLock::new();

/// Whether the programs are there, or why they will not be. The first question has them made on a thread of their own
/// (`None` until then): the compiler takes some frames' time, and it is asked from the title's present.
pub(crate) fn ready() -> Option<Result<(), String>> {
    static ASKED: std::sync::Once = std::sync::Once::new();
    ASKED.call_once(|| {
        let make = || {
            let Some(host) = crate::host::host() else { return };
            let _ = PROGRAMS.set(Programs::new(&host.device).map_err(|e| format!("its programs were not made ({e})")));
        };
        if std::thread::Builder::new().name("larp-lightfg-programs".into()).spawn(make).is_err() {
            let _ = PROGRAMS.set(Err("no thread to make its programs on".to_owned()));
        }
    });
    PROGRAMS.get().map(|made| made.as_ref().map(|_| ()).map_err(Clone::clone))
}

fn compile(source: &str, pass: usize) -> windows::core::Result<Vec<u8>> {
    use windows::core::s;
    crate::host::compile(&format!("#define PASS {pass}\n{source}"), s!("main"), s!("cs_5_1"))
}

fn make(device: &ID3D12Device, root: &ID3D12RootSignature, source: &str) -> windows::core::Result<All> {
    let one = |pass: usize| {
        let code = compile(source, pass)?;
        // SAFETY: the description points at the live code and root signature.
        unsafe {
            device.CreateComputePipelineState::<ID3D12PipelineState>(&D3D12_COMPUTE_PIPELINE_STATE_DESC {
                pRootSignature: std::mem::transmute_copy(root),
                CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
                ..Default::default()
            })
        }
    };
    (0..PASSES.len()).map(one).collect()
}

impl Programs {
    fn new(device: &ID3D12Device) -> windows::core::Result<Programs> {
        let kind = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
        let range = |kind, count, at| D3D12_DESCRIPTOR_RANGE {
            RangeType: kind,
            NumDescriptors: count,
            BaseShaderRegister: 0,
            RegisterSpace: 0,
            OffsetInDescriptorsFromTableStart: at,
        };
        let ranges = [
            range(D3D12_DESCRIPTOR_RANGE_TYPE_SRV, READ, 0),
            range(D3D12_DESCRIPTOR_RANGE_TYPE_UAV, WRITTEN, READ),
        ];
        let params = [
            crate::host::root_param_constants(0, CONSTANTS),
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE {
                        NumDescriptorRanges: ranges.len() as u32,
                        pDescriptorRanges: ranges.as_ptr(),
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
        ];
        let sampler = |filter, at| D3D12_STATIC_SAMPLER_DESC {
            Filter: filter,
            AddressU: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressV: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressW: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            ShaderRegister: at,
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            ..Default::default()
        };
        let samplers = [sampler(D3D12_FILTER_MIN_MAG_MIP_POINT, 0), sampler(D3D12_FILTER_MIN_MAG_LINEAR_MIP_POINT, 1)];
        let desc = D3D12_ROOT_SIGNATURE_DESC {
            NumParameters: params.len() as u32,
            pParameters: params.as_ptr(),
            NumStaticSamplers: samplers.len() as u32,
            pStaticSamplers: samplers.as_ptr(),
            Flags: D3D12_ROOT_SIGNATURE_FLAG_NONE,
        };
        // SAFETY: the description points at live parameters, ranges and samplers; the blob's bytes are used before it is
        // dropped; plain heap creation.
        unsafe {
            let mut blob: Option<windows::Win32::Graphics::Direct3D::ID3DBlob> = None;
            D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None)?;
            let blob = blob.ok_or_else(windows::core::Error::empty)?;
            let bytes = std::slice::from_raw_parts(blob.GetBufferPointer().cast::<u8>(), blob.GetBufferSize());
            let root: ID3D12RootSignature = device.CreateRootSignature(0, bytes)?;
            let heap = |flags| {
                device.CreateDescriptorHeap::<ID3D12DescriptorHeap>(&D3D12_DESCRIPTOR_HEAP_DESC {
                    Type: kind,
                    NumDescriptors: RING * PAIR,
                    Flags: flags,
                    NodeMask: 0,
                })
            };
            let from = file().and_then(|file| stamp(file));
            let named = file().and_then(|file| std::fs::read_to_string(file).ok());
            let all = match named.as_deref().map(|named| make(device, &root, named)) {
                Some(Ok(all)) => all,
                Some(Err(e)) => {
                    tracing::warn!("TENSOR frame generation: the file's programs were not made, its own are used ({e})");
                    make(device, &root, SOURCE)?
                }
                None => make(device, &root, SOURCE)?,
            };
            Ok(Programs {
                views: heap(D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE)?,
                clear: heap(D3D12_DESCRIPTOR_HEAP_FLAG_NONE)?,
                step: device.GetDescriptorHandleIncrementSize(kind),
                next: AtomicU32::new(0),
                root,
                made: Mutex::new(Made { all, from, old: Vec::new(), looked: 0 }),
            })
        }
    }

    /// The programs, made again where the file they were named from has changed.
    fn all(&self, device: &ID3D12Device) -> All {
        let mut made = self.made.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(file) = file() {
            made.looked += 1;
            let now = if made.looked.is_multiple_of(16) { stamp(file) } else { made.from };
            if now.is_some() && now != made.from {
                made.from = now;
                match std::fs::read_to_string(file).map_err(windows::core::Error::from).and_then(|s| make(device, &self.root, &s)) {
                    Ok(all) => {
                        let was = std::mem::replace(&mut made.all, all);
                        made.old.push(was);
                        tracing::info!("TENSOR frame generation: its programs were taken from the file again");
                    }
                    Err(e) => tracing::warn!("TENSOR frame generation: the file's programs were not made, the old ones stay ({e})"),
                }
            }
        }
        made.all.clone()
    }
}

/// The state the older picture is in between the lists that use it.
pub(crate) const PAST_REST: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;
/// The state the made picture and the textures between the passes are in between two recordings.
pub(crate) const MADE_REST: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;

/// The textures of ours for one size of picture and of what is drawn.
pub(crate) struct Textures {
    pub(crate) drawn: [u32; 2],
    pub(crate) shown: [u32; 2],
    pub(crate) format: DXGI_FORMAT,
    /// The title's picture before this one, without its interface ([`PAST_REST`]).
    pub(crate) past: ID3D12Resource,
    /// The generated one ([`MADE_REST`]).
    pub(crate) made: ID3D12Resource,
    /// Where more than one is generated, the pictures from the third on as they will be shown, the title's own last: they go
    /// into the window when the title has long drawn over its own. In the common state.
    pub(crate) waiting: Vec<ID3D12Resource>,
    /// By [`OWN`]; the second only of those that take turns.
    own: Vec<[Option<ID3D12Resource>; 2]>,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Textures {}
// SAFETY: as above.
unsafe impl Sync for Textures {}

fn texture(
    device: &ID3D12Device,
    size: [u32; 2],
    format: DXGI_FORMAT,
    flags: D3D12_RESOURCE_FLAGS,
    state: D3D12_RESOURCE_STATES,
) -> windows::core::Result<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(size[0]),
        Height: size[1],
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: flags,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain creation of a texture.
    unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, state, None, &mut made)? };
    let made = made.ok_or_else(windows::core::Error::empty)?;
    crate::hostmem::committed(crate::hostmem::Pool::FrameGen, &heap, &made);
    Ok(made)
}

impl Textures {
    pub(crate) fn new(
        device: &ID3D12Device,
        drawn: [u32; 2],
        shown: [u32; 2],
        format: DXGI_FORMAT,
        waits: u32,
    ) -> windows::core::Result<Textures> {
        let [small, pictures] = bytes(drawn, shown, format);
        crate::room::for_many(small + pictures + pictures / 2 * u64::from(waits));
        let written = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        let own = OWN
            .iter()
            .map(|own| {
                let one = || texture(device, side_of(own.size, drawn, shown), own.format, written, MADE_REST);
                Ok([Some(one()?), if own.turns { Some(one()?) } else { None }])
            })
            .collect::<windows::core::Result<Vec<_>>>()?;
        Ok(Textures {
            drawn,
            shown,
            format,
            past: texture(device, shown, format, D3D12_RESOURCE_FLAG_NONE, PAST_REST)?,
            made: texture(device, shown, format, written, MADE_REST)?,
            waiting: (0..waits)
                .map(|_| texture(device, shown, format, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, D3D12_RESOURCE_STATE_COMMON))
                .collect::<windows::core::Result<_>>()?,
            own,
        })
    }

    pub(crate) fn fit(&self, drawn: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT, waits: u32) -> bool {
        (self.drawn, self.shown, self.format, self.waiting.len() as u32) == (drawn, shown, format, waits)
    }

    /// The texture `of` names for the pair of number `turn`, among ours.
    fn own(&self, of: Of, turn: usize) -> Option<&ID3D12Resource> {
        let (at, turn) = match of {
            Of::Own(at) => (at, turn),
            Of::OwnBefore(at) => (at, turn + 1),
            _ => return None,
        };
        let pair = self.own.get(at)?;
        pair[if OWN[at].turns { turn % 2 } else { 0 }].as_ref()
    }
}

/// The textures of ours and what state a recording has them in.
struct States<'a>(Vec<(&'a ID3D12Resource, D3D12_RESOURCE_STATES)>);

impl<'a> States<'a> {
    /// The barrier that takes `texture` to `state`, if one is needed. One left unmentioned is in [`MADE_REST`].
    fn to(&mut self, texture: &'a ID3D12Resource, state: D3D12_RESOURCE_STATES) -> Option<D3D12_RESOURCE_BARRIER> {
        let at = self.0.iter().position(|(t, _)| *t == texture).unwrap_or_else(|| {
            self.0.push((texture, MADE_REST));
            self.0.len() - 1
        });
        let was = std::mem::replace(&mut self.0[at].1, state);
        (was != state).then(|| transition(texture, was, state))
    }
}

/// Records the passes into `list`, an open direct list of ours: `depth` and `vectors` readable by compute programs, `now`
/// too (viewed as `textures.format`), `textures` in their states of rest, in which they are left. `was` is the jitter of
/// the frame before, if `textures.past` is its picture and the pair before this one was recorded (`turn` counts them);
/// without it only what the next pair reads is written, and no picture is made. `share` as [`given`] has it; for a second
/// picture of the same pair this is recorded again, behind the first, with the same `turn`.
/// False: the programs are not there and nothing was recorded.
#[allow(clippy::too_many_arguments)]
pub(crate) fn record(
    device: &ID3D12Device,
    list: &ID3D12GraphicsCommandList,
    textures: &Textures,
    depth: &ID3D12Resource,
    vectors: &ID3D12Resource,
    now: &ID3D12Resource,
    told: &Told,
    was: Option<[f32; 2]>,
    share: f32,
    turn: usize,
) -> bool {
    let Some(Ok(programs)) = PROGRAMS.get() else { return false };
    let given = given(told, was, share);
    let base = programs.next.fetch_add(1, Relaxed) % RING * PAIR;
    // SAFETY: plain queries of live heaps.
    let (cpu, gpu, clear) = unsafe {
        (
            programs.views.GetCPUDescriptorHandleForHeapStart().ptr,
            programs.views.GetGPUDescriptorHandleForHeapStart().ptr,
            programs.clear.GetCPUDescriptorHandleForHeapStart().ptr,
        )
    };
    let on_card = |slot: u32| D3D12_GPU_DESCRIPTOR_HANDLE { ptr: gpu + u64::from(slot * programs.step) };
    let of = |of: Of| match of {
        Of::Depth => Some(depth),
        Of::Vectors => Some(vectors),
        Of::Now => Some(now),
        Of::Was => Some(&textures.past),
        Of::Made => Some(&textures.made),
        Of::Own(_) | Of::OwnBefore(_) => textures.own(of, turn),
    };
    // (The title's picture has a format without a type or one of its own family's: read as it is shown.)
    let format = |of: Of, texture: &ID3D12Resource| match of {
        Of::Now | Of::Was | Of::Made => textures.format,
        // SAFETY: a plain query of a live texture.
        _ => read_as(unsafe { texture.GetDesc() }.Format),
    };
    let all = programs.all(device);
    let mut states = States(Vec::new());
    // SAFETY: an open list; our heaps, root signature and programs live for the process; the textures are live and the
    // caller keeps them until the list has run.
    unsafe {
        list.SetDescriptorHeaps(&[Some(programs.views.clone())]);
        list.SetComputeRootSignature(&programs.root);
        list.SetComputeRoot32BitConstants(0, CONSTANTS, (&raw const given).cast(), 0);
        for (number, pass) in PASSES.iter().enumerate() {
            if was.is_none() && pass.writes.contains(&Of::Made) {
                continue;
            }
            let table = base + number as u32 * TABLE;
            let slot = |heap: usize, place: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: heap + ((table + place) * programs.step) as usize };
            for place in 0..READ {
                let named = pass.reads.get(place as usize).and_then(|&o| of(o).map(|t| (o, t)));
                let view = read_view(named.map_or(DXGI_FORMAT_R8_UNORM, |(o, t)| format(o, t)));
                device.CreateShaderResourceView(named.map(|n| n.1), Some(&view), slot(cpu, place));
                crate::shows::wrote(slot(cpu, place), named.map(|n| n.1), "as frame generation reads it");
            }
            for place in 0..WRITTEN {
                let named = pass.writes.get(place as usize).and_then(|&o| of(o).map(|t| (o, t)));
                let view = written_view(named.map_or(DXGI_FORMAT_R8_UNORM, |(o, t)| format(o, t)));
                for heap in [cpu, clear] {
                    let at = slot(heap, READ + place);
                    device.CreateUnorderedAccessView(named.map(|n| n.1), None::<&ID3D12Resource>, Some(&view), at);
                    crate::shows::wrote(at, named.map(|n| n.1), "as frame generation writes it");
                }
            }
            let reads = pass.reads.iter().filter(|o| matches!(o, Of::Own(_) | Of::OwnBefore(_)));
            let mut barriers: Vec<_> = reads
                .filter_map(|&o| states.to(textures.own(o, turn)?, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE))
                .collect();
            barriers.extend(pass.writes.iter().filter_map(|&o| states.to(textures.own(o, turn)?, MADE_REST)));
            if !barriers.is_empty() {
                list.ResourceBarrier(&barriers);
            }
            for &o in pass.clears {
                let (Some(texture), Some(place)) = (textures.own(o, turn), pass.writes.iter().position(|w| *w == o)) else { continue };
                let place = READ + place as u32;
                list.ClearUnorderedAccessViewUint(on_card(table + place), slot(clear, place), texture, &[0; 4], &[]);
                list.ResourceBarrier(&[behind_write(texture)]);
            }
            list.SetPipelineState(&all[number]);
            list.SetComputeRootDescriptorTable(1, on_card(table));
            let [x, y] = side_of(pass.at, told.drawn, told.shown).map(|side| side.div_ceil(GROUP));
            list.Dispatch(x, y, 1);
        }
        let named: Vec<_> = states.0.iter().map(|s| s.0).collect();
        let back: Vec<_> = named.into_iter().filter_map(|texture| states.to(texture, MADE_REST)).collect();
        if !back.is_empty() {
            list.ResourceBarrier(&back);
        }
    }
    true
}

/// What is written into `texture` from here on goes behind what was.
fn behind_write(texture: &ID3D12Resource) -> D3D12_RESOURCE_BARRIER {
    D3D12_RESOURCE_BARRIER {
        Type: D3D12_RESOURCE_BARRIER_TYPE_UAV,
        Flags: D3D12_RESOURCE_BARRIER_FLAG_NONE,
        Anonymous: D3D12_RESOURCE_BARRIER_0 {
            UAV: std::mem::ManuallyDrop::new(D3D12_RESOURCE_UAV_BARRIER {
                // SAFETY: a borrowed pointer of the same layout, not released by the barrier.
                pResource: unsafe { std::mem::transmute_copy(texture) },
            }),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_programs_compile() {
        for pass in 0..PASSES.len() {
            let code = compile(SOURCE, pass).unwrap_or_else(|e| panic!("program {pass}: {e}"));
            assert!(code.len() > 1000, "program {pass}: {} bytes", code.len());
        }
    }

    /// The table against itself: every texture is written before it is read, none is read and written by one pass, each
    /// pass fits the views there are, and only what a pass writes is cleared for it.
    #[test]
    fn the_table_holds_together() {
        let mut written = Vec::new();
        for (number, pass) in PASSES.iter().enumerate() {
            assert!(pass.reads.len() <= READ as usize && pass.writes.len() <= WRITTEN as usize, "pass {number}");
            for of in pass.reads {
                assert!(!pass.writes.contains(of), "pass {number} reads what it writes: {of:?}");
                match of {
                    Of::Own(at) => assert!(written.contains(at), "pass {number} reads {at} before it is written"),
                    Of::OwnBefore(at) => assert!(OWN[*at].turns, "pass {number}: nothing is kept of {at}"),
                    Of::Made => panic!("pass {number} reads the picture to make"),
                    _ => {}
                }
            }
            for of in pass.writes {
                match of {
                    Of::Own(at) => written.push(*at),
                    Of::Made => {}
                    other => panic!("pass {number} writes {other:?}"),
                }
            }
            for of in pass.clears {
                assert!(pass.writes.contains(of), "pass {number} clears what it does not write");
                assert!(matches!(of, Of::Own(at) if OWN[*at].format == DXGI_FORMAT_R32_UINT));
            }
        }
        assert!(PASSES[PASSES.len() - 1].writes.contains(&Of::Made));
        assert!((0..OWN.len()).all(|at| written.contains(&at)));
    }

    /// Each program names as many textures as its line of the table.
    #[test]
    fn the_programs_bind_what_the_table_names() {
        // (Only the lines of the pass's own part are looked at.)
        for (number, pass) in PASSES.iter().enumerate() {
            // (The last one: the bench's own textures stand in such a block of their own before the programs.)
            let source = SOURCE.replace("\r\n", "\n");
            let (_, part) = source.rsplit_once(&format!("#if PASS == {number}\n")).unwrap_or_else(|| panic!("no part for pass {number}"));
            let part = part.split("[numthreads").next().unwrap_or(part);
            let of = |class: char| part.matches(&format!(": register({class}")).count();
            assert_eq!(of('t'), pass.reads.len(), "pass {number} reads");
            assert_eq!(of('u'), pass.writes.len(), "pass {number} writes");
        }
    }

    fn told() -> Told {
        Told {
            drawn: [1120, 624],
            shown: [1920, 1080],
            vectors_size: [1120, 624],
            vectors_scale: [1120.0, -624.0],
            jitter: [0.25, -0.5],
            planes: [f32::MAX, 0.05],
            inverted: true,
        }
    }

    #[test]
    fn the_constants_follow_the_dispatch() {
        let now = given(&told(), Some([0.125, 0.0]), 0.5);
        assert_eq!((now.drawn, now.shown, now.field), ([1120, 624], [1920, 1080], [560, 312]));
        // Vectors in parts of the picture already come through as they are.
        assert_eq!(now.vectors, [1.0, -1.0]);
        assert_eq!(now.jitter, [0.25 / 1120.0, -0.5 / 624.0]);
        assert_eq!(now.jitter_was, [0.125 / 1120.0, 0.0]);
        assert_eq!((now.near, now.far, now.flags, now.step), (0.05, FARTHEST, 0, 1));
        // Nothing before it; a depth the other way round; a picture whose pixels have no numbers left.
        let plain = Told { inverted: false, planes: [0.1, 5000.0], vectors_scale: [0.0; 2], drawn: [2560, 1440], ..told() };
        let now = given(&plain, None, 0.5);
        assert_eq!((now.flags, now.far, now.step), (NOT_INVERTED | NOTHING_BEFORE, 5000.0, 2));
        assert_eq!(now.jitter_was, now.jitter);
        assert_eq!(now.vectors, [1.0 / 1120.0, 1.0 / 624.0]);
        assert!(given(&Told { drawn: [1920, 1080], ..told() }, None, 0.5).step == 1);
        assert_eq!(given(&Told { drawn: [641, 359], ..told() }, None, 0.5).field, [321, 180]);
    }

    /// The goal: at 1120x624 drawn and 1920x1080 shown at most 30 MB beside the pictures.
    #[test]
    fn it_takes_little_of_the_card() {
        let [small, pictures] = bytes([1120, 624], [1920, 1080], DXGI_FORMAT_R8G8B8A8_UNORM);
        assert!(small < 30 << 20, "{} MB", small >> 20);
        assert_eq!(pictures >> 20, 15);
    }
}
