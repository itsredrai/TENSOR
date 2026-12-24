//! TENSOR's own frame generation: one to five pictures between two of the title's, made of both, of the title's motion
//! vectors, of its depth and of the way its camera went. For cards on which the others cost too much or do not run at all: no
//! optical flow, no library of a vendor's.
//!
//! The programs are `lightfg.hlsl`, one for each pass. What a pass reads and writes, how often it runs and at what size, and
//! what the textures between the passes are stands in one table ([`PASSES`], [`OWN`]): the barriers, the views, the clears and
//! the textures all follow from it. The file of the programs says the same in its lines `//@`, by which the bench runs them; a
//! test holds the two together. The pictures are shown by [`crate::lightshow`], which also says on which queue this is
//! recorded.
//!
//! Of what stands still the camera alone tells where it was, by a matrix ([`View::picture_to_picture_of`]); the title's vector
//! counts for what moves by itself. Where the title gives no camera the matrices are of one that stood still: whatever went
//! anywhere in the picture then moved by itself.
//!
//! The passes work on a grid of pixels: as many as the title draws, or fewer where it draws more than they have numbers for or
//! than a small card should pay for ([`grid`]). The first pass brings the title's depth and vectors to it.
//!
//! `LARP_LIGHTFG_HLSL=<file>` takes the programs from a file and again whenever it changes, for the bench; its table has to be
//! the one here. `LARP_LIGHTFG_GRID=<pixels>` is the most the grid may have. `LARP_LIGHTFG_CAMERA=0` does without the camera
//! ([`crate::live`]).

use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::SystemTime;

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use crate::dlssfg::View;
use crate::host::transition;
use crate::light::{near_plane, read_as, read_view, written_view};

const SOURCE: &str = include_str!("lightfg.hlsl");

static CAMERA: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_CAMERA", true);

/// What a pass runs over and a texture has the size of: all of it, or a part of each side, rounded up.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Size {
    /// The grid's.
    Drawn,
    /// The picture's.
    Shown,
}

/// How often a pass runs.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum When {
    /// Once for each of the title's frames, with an older one or without: the next frame reads some of what it writes.
    Frame,
    /// Once between two of them.
    Pair,
    /// For every picture made.
    Picture,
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
    /// One of [`OWN`] by its place there: this frame's, and, where a texture is kept in turns, the frame's before.
    Own(usize),
    OwnBefore(usize),
}

/// A texture between the passes.
struct Own {
    name: &'static str,
    format: DXGI_FORMAT,
    size: Size,
    part: u32,
    /// Two that take turns: the one written for this frame is read again for the next.
    turns: bool,
    /// Set to 0 ahead of the pass that writes it.
    cleared: bool,
}

struct Pass {
    when: When,
    size: Size,
    part: u32,
    /// t0, t1, ... and u0, u1, ...
    reads: &'static [Of],
    writes: &'static [Of],
}

// The textures, and the passes in their order: the number of one is what `PASS` is defined as for its program. What each is
// for stands at its pass in `lightfg.hlsl`.
// <table>
const THING: usize = 0;
const WAY: usize = 1;
const MOVER: usize = 2;
const SPOT: usize = 3;
const NEAR: usize = 4;
const VOTES: usize = 5;
const CAST: usize = 6;
const BACK: usize = 7;
const GOING: usize = 8;
const GONE: usize = 9;
const RIM: usize = 10;
const OUTER: usize = 11;
const THROWN: usize = 12;
const FOUND: usize = 13;
const OFF: usize = 14;
const FROM: usize = 15;
const SIDE: usize = 16;
const DIM: usize = 17;
const OWN: [Own; 18] = [
    Own { name: "thing", format: DXGI_FORMAT_R16_FLOAT, size: Size::Drawn, part: 1, turns: true, cleared: false },
    Own { name: "way", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "mover", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "spot", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "near", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "votes", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "cast", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "back", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "going", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "gone", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "rim", format: DXGI_FORMAT_R8G8B8A8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "outer", format: DXGI_FORMAT_R8G8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "thrown", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "found", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "off", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "from", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "side", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "dim", format: DXGI_FORMAT_R8G8B8A8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
];
const PASSES: [Pass; 11] = [
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 1,
        reads: &[Of::Depth, Of::Vectors],
        writes: &[Of::Own(THING), Of::Own(WAY)],
    },
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY)],
        writes: &[Of::Own(MOVER), Of::Own(SPOT)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(MOVER), Of::Own(SPOT)],
        writes: &[Of::Own(NEAR)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY)],
        writes: &[Of::Own(BACK)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY), Of::Own(MOVER), Of::OwnBefore(MOVER), Of::Own(BACK)],
        writes: &[Of::Own(GOING), Of::Own(GONE), Of::Own(RIM), Of::Own(OUTER)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[
            Of::Now,
            Of::Was,
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(GOING),
            Of::Own(NEAR),
            Of::OwnBefore(VOTES),
        ],
        writes: &[Of::Own(VOTES)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(NEAR), Of::Own(VOTES)],
        writes: &[Of::Own(CAST)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE), Of::Own(OUTER)],
        writes: &[Of::Own(THROWN)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THROWN), Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE)],
        writes: &[Of::Own(FOUND), Of::Own(OFF)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[
            Of::Now,
            Of::Was,
            Of::Own(FOUND),
            Of::Own(OFF),
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(CAST),
            Of::Own(RIM),
        ],
        writes: &[Of::Own(FROM), Of::Own(SIDE), Of::Own(DIM)],
    },
    Pass {
        when: When::Picture,
        size: Size::Shown, part: 1,
        reads: &[Of::Now, Of::Was, Of::Own(FROM), Of::Own(SIDE), Of::Own(DIM)],
        writes: &[Of::Made],
    },
];
// </table>

/// Every program runs in groups of 8 x 8.
const GROUP: u32 = 8;

/// The views of a pass: as many as the pass with the most reads and writes.
const READ: u32 = most(false);
const WRITTEN: u32 = most(true);
const TABLE: u32 = READ + WRITTEN;

const fn most(written: bool) -> u32 {
    let (mut most, mut at) = (0, 0);
    while at < PASSES.len() {
        let named = if written { PASSES[at].writes.len() } else { PASSES[at].reads.len() };
        if named > most {
            most = named;
        }
        at += 1;
    }
    most as u32
}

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
    vectors: [f32; 2],
    jitter: [f32; 2],
    jitter_was: [f32; 2],
    near: f32,
    share: f32,
    flags: u32,
    spare0: u32,
    /// The tangent of half the height of the field of view (0: not known), and nothing.
    spare: [f32; 2],
    to_was: [[f32; 4]; 4],
    to_now: [[f32; 4]; 4],
    /// The size the title draws at; `drawn` is the grid's.
    told: [u32; 2],
}

const CONSTANTS: u32 = (size_of::<Given>() / 4) as u32;
const _: () = assert!(CONSTANTS == 50);

/// [`Given::flags`]: the matrices are not of the title's camera; there is no older frame. (The programs need neither, so far.)
const NO_CAMERA: u32 = 1;
const NOTHING_BEFORE: u32 = 4;

/// The way of a camera that stood still.
const STILL: [[f32; 4]; 4] = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0]];

/// The most pixels of the grid: the number of one takes 21 bits in the programs.
const MOST: u64 = (1 << 21) - 1;
/// And on a card of less than 5 GB: a title that draws 1478x831 pays 45 MB instead of 77 for the passes and two thirds of their
/// time, and the pictures look the same.
const MOST_ON_A_SMALL_CARD: u64 = 720_000;

/// The grid of a title that draws at `drawn`, on this card.
pub(crate) fn grid(drawn: [u32; 2]) -> [u32; 2] {
    static ASKED: OnceLock<Option<u64>> = OnceLock::new();
    let asked = ASKED.get_or_init(|| std::env::var("LARP_LIGHTFG_GRID").ok().and_then(|v| v.trim().parse().ok()).filter(|&most| most > 0));
    let most = asked.unwrap_or_else(|| if crate::room::for_this_card() { MOST_ON_A_SMALL_CARD } else { MOST });
    grid_of(drawn, most.min(MOST))
}

/// `told` itself, or a size of the same shape with no more than `most` pixels.
fn grid_of(told: [u32; 2], most: u64) -> [u32; 2] {
    let [width, height] = told.map(|side| u64::from(side.max(1)));
    if width * height <= most {
        return [width as u32, height as u32];
    }
    let less = (most as f64 / (width * height) as f64).sqrt();
    let [width, height] = [width, height].map(|side| ((side as f64 * less) as u64).max(1));
    // (Only of a strip a pixel wide, or by the last digit of the root, are there still too many.)
    if width > height { [(most / height).min(width) as u32, height as u32] } else { [width as u32, (most / width).min(height) as u32] }
}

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
    /// The title's camera, if it is known.
    pub view: Option<View>,
}

/// Whether the programs can go by such a frame, or why not: then its picture is shown as it is.
pub(crate) fn takes(told: &Told) -> Result<(), String> {
    if !told.inverted {
        return Err("their depth does not run from 1 at the near plane to 0".to_owned());
    }
    if told.vectors_size != told.drawn {
        return Err(format!("their motion vectors are of {:?} pixels, their depth is of {:?}", told.vectors_size, told.drawn));
    }
    Ok(())
}

/// `was`: the frame before, if the older picture and what is kept from frame to frame are its.
/// `share`: how far the picture to make is on the way from the newer frame to the older. `grid`: that of the textures.
fn given(now: &Told, was: Option<&Told>, share: f32, grid: [u32; 2]) -> Given {
    let scale = |v: f32| if v == 0.0 { 1.0 } else { v };
    let over = |v: f32, side: u32| v / side.max(1) as f32;
    let jitter = |of: &Told| [over(of.jitter[0], of.drawn[0]), over(of.jitter[1], of.drawn[1])];
    let views = was.and_then(|was| now.view.zip(was.view)).filter(|_| CAMERA.on());
    let [to_was, to_now] = views.map_or([STILL; 2], |(now, was)| [now.picture_to_picture_of(&was), was.picture_to_picture_of(&now)]);
    Given {
        drawn: grid,
        shown: now.shown,
        // Without an older frame nothing went anywhere: the vectors tell the way to a picture that does not count.
        vectors: if was.is_some() {
            [over(scale(now.vectors_scale[0]), now.vectors_size[0]), over(scale(now.vectors_scale[1]), now.vectors_size[1])]
        } else {
            [0.0; 2]
        },
        jitter: jitter(now),
        jitter_was: jitter(was.unwrap_or(now)),
        near: near_plane(now.planes),
        share,
        flags: if views.is_none() { NO_CAMERA } else { 0 } | if was.is_none() { NOTHING_BEFORE } else { 0 },
        spare0: 0,
        spare: [now.view.map_or(0.0, |view| (view.fov / 2.0).tan()), 0.0],
        to_was,
        to_now,
        told: now.drawn,
    }
}

fn side_of(size: Size, part: u32, grid: [u32; 2], shown: [u32; 2]) -> [u32; 2] {
    match size {
        Size::Drawn => grid,
        Size::Shown => shown,
    }
    .map(|side| side.div_ceil(part))
}

/// The table as the lines `//@` of the programs' file have it.
fn table() -> Vec<String> {
    let format = |format| match format {
        DXGI_FORMAT_R32G32B32A32_FLOAT => "rgba32f",
        DXGI_FORMAT_R16G16B16A16_FLOAT => "rgba16f",
        DXGI_FORMAT_R16G16_FLOAT => "rg16f",
        DXGI_FORMAT_R16_FLOAT => "r16f",
        DXGI_FORMAT_R32_FLOAT => "r32f",
        DXGI_FORMAT_R32_UINT => "r32u",
        DXGI_FORMAT_R11G11B10_FLOAT => "r11",
        DXGI_FORMAT_R8G8B8A8_UNORM => "rgba8",
        DXGI_FORMAT_R8G8_UNORM => "rg8",
        DXGI_FORMAT_R8_UNORM => "r8",
        _ => "?",
    };
    let sized = |size, part| {
        let of = if size == Size::Drawn { "drawn" } else { "shown" };
        if part == 1 { of.to_owned() } else { format!("{of}/{part}") }
    };
    let name = |of: &Of| match *of {
        Of::Depth => "depth".to_owned(),
        Of::Vectors => "vectors".to_owned(),
        Of::Now => "now".to_owned(),
        Of::Was => "was".to_owned(),
        Of::Made => "made".to_owned(),
        Of::Own(at) => OWN[at].name.to_owned(),
        Of::OwnBefore(at) => format!("{}.was", OWN[at].name),
    };
    let names = |of: &[Of]| of.iter().map(name).collect::<Vec<_>>().join(" ");
    let own = OWN.iter().map(|own| {
        let (keep, clear) = (if own.turns { " keep" } else { "" }, if own.cleared { " clear" } else { "" });
        format!("tex {} {} {}{keep}{clear}", own.name, format(own.format), sized(own.size, own.part))
    });
    let passes = PASSES.iter().enumerate().map(|(number, pass)| {
        let when = match pass.when {
            When::Frame => "first",
            When::Pair => "pair",
            When::Picture => "each",
        };
        format!("pass {number} {when} {} : {} : {}", sized(pass.size, pass.part), names(pass.reads), names(pass.writes))
    });
    own.chain(passes).collect()
}

/// The table a file of programs says it is for.
fn table_of(source: &str) -> Vec<String> {
    source.lines().filter_map(|line| line.strip_prefix("//@")).map(|line| line.split_whitespace().collect::<Vec<_>>().join(" ")).collect()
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
pub(crate) fn bytes(grid: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT) -> [u64; 2] {
    let of = |size: [u32; 2], format| u64::from(size[0]) * u64::from(size[1]) * texel(format);
    let small = OWN.iter().map(|own| of(side_of(own.size, own.part, grid, shown), own.format) * if own.turns { 2 } else { 1 }).sum();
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
    if table_of(source) != table() {
        return Err(windows::core::Error::new(windows::Win32::Foundation::E_INVALIDARG, "its table is not the layer's"));
    }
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

/// The textures of ours for one size of picture and one of the grid.
pub(crate) struct Textures {
    pub(crate) grid: [u32; 2],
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
        grid: [u32; 2],
        shown: [u32; 2],
        format: DXGI_FORMAT,
        waits: u32,
    ) -> windows::core::Result<Textures> {
        let [small, pictures] = bytes(grid, shown, format);
        crate::room::for_many(small + pictures + pictures / 2 * u64::from(waits));
        let written = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        let own = OWN
            .iter()
            .map(|own| {
                let one = || texture(device, side_of(own.size, own.part, grid, shown), own.format, written, MADE_REST);
                Ok([Some(one()?), if own.turns { Some(one()?) } else { None }])
            })
            .collect::<windows::core::Result<Vec<_>>>()?;
        Ok(Textures {
            grid,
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

    pub(crate) fn fit(&self, grid: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT, waits: u32) -> bool {
        (self.grid, self.shown, self.format, self.waiting.len() as u32) == (grid, shown, format, waits)
    }

    /// The texture `of` names for the frame of number `turn`, among ours.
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
/// too (viewed as `textures.format`), `textures` in their states of rest, in which they are left. `was` is the frame before,
/// if `textures.past` is its picture and it was recorded here with the `turn` before this one (they are counted); without it
/// only what the next frame reads is written, and no picture is made. `share` as [`given`] has it. For another picture of the
/// same two frames this is recorded `again`, behind the first, with the same `turn`: then only the passes of a picture are.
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
    was: Option<&Told>,
    share: f32,
    turn: usize,
    again: bool,
) -> bool {
    let Some(Ok(programs)) = PROGRAMS.get() else { return false };
    let given = given(told, was, share, textures.grid);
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
            let runs = match pass.when {
                When::Frame => !again,
                When::Pair => !again && was.is_some(),
                When::Picture => was.is_some(),
            };
            // What a pass that is left out here keeps for the next frame is of another scene by then: nothing.
            let clears = |o: Of| matches!(o, Of::Own(at) if if runs { OWN[at].cleared } else { OWN[at].turns });
            if !runs && (again || was.is_some() || !pass.writes.iter().any(|&o| clears(o))) {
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
            let reads = pass.reads.iter().filter(|o| runs && matches!(o, Of::Own(_) | Of::OwnBefore(_)));
            let mut barriers: Vec<_> = reads
                .filter_map(|&o| states.to(textures.own(o, turn)?, D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE))
                .collect();
            barriers.extend(pass.writes.iter().filter_map(|&o| states.to(textures.own(o, turn)?, MADE_REST)));
            if !barriers.is_empty() {
                list.ResourceBarrier(&barriers);
            }
            // (Bits of 0, which are the number 0 in every format of the table.)
            for (place, &o) in (READ..).zip(pass.writes).filter(|(_, o)| clears(**o)) {
                let Some(texture) = textures.own(o, turn) else { continue };
                list.ClearUnorderedAccessViewUint(on_card(table + place), slot(clear, place), texture, &[0; 4], &[]);
                list.ResourceBarrier(&[behind_write(texture)]);
            }
            if !runs {
                continue;
            }
            list.SetPipelineState(&all[number]);
            list.SetComputeRootDescriptorTable(1, on_card(table));
            let [x, y] = side_of(pass.size, pass.part, textures.grid, told.shown).map(|side| side.div_ceil(GROUP));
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
    use crate::dlssfg::Camera;

    #[test]
    fn the_programs_compile() {
        for pass in 0..PASSES.len() {
            let code = compile(SOURCE, pass).unwrap_or_else(|e| panic!("program {pass}: {e}"));
            assert!(code.len() > 1000, "program {pass}: {} bytes", code.len());
        }
    }

    /// The file of the programs has the table that is here: what the bench tried is what runs.
    #[test]
    fn the_programs_table_is_the_one_here() {
        let (theirs, ours) = (table_of(SOURCE), table());
        for (theirs, ours) in theirs.iter().zip(&ours) {
            assert_eq!(theirs, ours);
        }
        assert_eq!(theirs.len(), ours.len());
    }

    /// The table against itself: every texture is written by one pass, and by one that has run by then where another reads
    /// it; none is read and written by one pass; a pass of the title's frame does without the older one's picture.
    #[test]
    fn the_table_holds_together() {
        let order = |when| [When::Frame, When::Pair, When::Picture].iter().position(|&w| w == when);
        let mut written: Vec<(usize, When)> = Vec::new();
        let mut read = Vec::new();
        let mut before = When::Frame;
        for (number, pass) in PASSES.iter().enumerate() {
            assert!(order(pass.when) >= order(before), "pass {number} stands behind passes that run more often");
            before = pass.when;
            for of in pass.reads {
                assert!(!pass.writes.contains(of), "pass {number} reads what it writes: {of:?}");
                match of {
                    Of::Own(at) => {
                        assert!(written.iter().any(|(own, _)| own == at), "pass {number} reads {} before it is written", OWN[*at].name);
                        read.push(*at);
                    }
                    Of::OwnBefore(at) => {
                        assert!(OWN[*at].turns, "pass {number}: nothing is kept of {}", OWN[*at].name);
                        read.push(*at);
                    }
                    Of::Was => assert_ne!(pass.when, When::Frame, "pass {number} reads a picture that may not be there"),
                    Of::Made => panic!("pass {number} reads the picture to make"),
                    Of::Depth | Of::Vectors | Of::Now => {}
                }
            }
            for of in pass.writes {
                match of {
                    Of::Own(at) => {
                        assert!(written.iter().all(|(own, _)| own != at), "{} is written twice", OWN[*at].name);
                        written.push((*at, pass.when));
                    }
                    Of::Made => assert_eq!(number, PASSES.len() - 1),
                    other => panic!("pass {number} writes {other:?}"),
                }
            }
        }
        assert!(PASSES[PASSES.len() - 1].writes.contains(&Of::Made));
        for (at, own) in OWN.iter().enumerate() {
            assert!(read.contains(&at), "nothing reads {}", own.name);
            let (_, when) = written.iter().find(|(own, _)| *own == at).unwrap_or_else(|| panic!("nothing writes {}", own.name));
            assert!(!own.turns || *when != When::Picture, "{} would be another picture's, not another frame's", own.name);
        }
    }

    /// What a compiled program binds, as (register, name) of its textures to read and to write, and its constants, as (first
    /// byte, bytes, name).
    fn bound(pass: usize) -> ([Vec<(u32, String)>; 2], Vec<(u32, u32, String)>) {
        use windows::Win32::Graphics::Direct3D::Fxc::D3DReflect;
        use windows::Win32::Graphics::Direct3D::{D3D_SIT_TEXTURE, D3D_SIT_UAV_RWTYPED};
        use windows::core::Interface;
        let code = compile(SOURCE, pass).unwrap();
        let (mut textures, mut constants) = ([Vec::new(), Vec::new()], Vec::new());
        // SAFETY: the code lives through it; the descriptions' names are the reflection's, copied while it lives.
        unsafe {
            let mut of = std::ptr::null_mut();
            D3DReflect(code.as_ptr().cast(), code.len(), &ID3D12ShaderReflection::IID, &mut of).unwrap();
            let of = ID3D12ShaderReflection::from_raw(of);
            let mut desc = D3D12_SHADER_DESC::default();
            of.GetDesc(&mut desc).unwrap();
            for number in 0..desc.BoundResources {
                let mut bound = D3D12_SHADER_INPUT_BIND_DESC::default();
                of.GetResourceBindingDesc(number, &mut bound).unwrap();
                let named = (bound.BindPoint, bound.Name.to_string().unwrap());
                match bound.Type {
                    D3D_SIT_TEXTURE => textures[0].push(named),
                    D3D_SIT_UAV_RWTYPED => textures[1].push(named),
                    _ => {}
                }
            }
            let given = of.GetConstantBufferByIndex(0).unwrap();
            let mut desc = D3D12_SHADER_BUFFER_DESC::default();
            given.GetDesc(&mut desc).unwrap();
            for number in 0..desc.Variables {
                let mut one = D3D12_SHADER_VARIABLE_DESC::default();
                given.GetVariableByIndex(number).unwrap().GetDesc(&mut one).unwrap();
                constants.push((one.StartOffset, one.Size, one.Name.to_string().unwrap()));
            }
        }
        (textures, constants)
    }

    /// Each program names as many textures as its line of the table, uses no others, and its constants lie as they are
    /// handed over.
    #[test]
    fn the_programs_bind_what_the_table_names() {
        use std::mem::offset_of;
        let given = [
            (offset_of!(Given, drawn), 8, "g_drawn"),
            (offset_of!(Given, shown), 8, "g_shown"),
            (offset_of!(Given, vectors), 8, "g_vectors"),
            (offset_of!(Given, jitter), 8, "g_jitter"),
            (offset_of!(Given, jitter_was), 8, "g_jitter_was"),
            (offset_of!(Given, near), 4, "g_near"),
            (offset_of!(Given, share), 4, "g_share"),
            (offset_of!(Given, flags), 4, "g_flags"),
            (offset_of!(Given, spare0), 4, "g_spare0"),
            (offset_of!(Given, spare), 8, "g_spare"),
            (offset_of!(Given, to_was), 64, "g_to_was"),
            (offset_of!(Given, to_now), 64, "g_to_now"),
            (offset_of!(Given, told), 8, "g_told"),
        ]
        .map(|(at, bytes, name)| (at as u32, bytes, name.to_owned()));
        for (number, pass) in PASSES.iter().enumerate() {
            let source = SOURCE.replace("\r\n", "\n");
            let (_, part) = source.split_once(&format!("#if PASS == {number}\n")).unwrap_or_else(|| panic!("no part for pass {number}"));
            let part = part.split("[numthreads").next().unwrap_or(part);
            let ([read, written], constants) = bound(number);
            for (class, named, used) in [('t', pass.reads, read), ('u', pass.writes, written)] {
                for at in 0..=named.len() {
                    let there = part.matches(&format!(": register({class}{at})")).count();
                    assert_eq!(there, usize::from(at < named.len()), "pass {number}, {class}{at}");
                }
                assert!(used.iter().all(|(at, _)| (*at as usize) < named.len()), "pass {number}: {used:?}");
                assert!(class == 't' || used.len() == named.len(), "pass {number} does not write all it is said to: {used:?}");
            }
            assert_eq!(constants, given, "pass {number}");
        }
    }

    fn view(at: [f32; 3], fov: f32) -> View {
        let matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [at[0], at[1], at[2], 1.0]];
        let camera = Camera { matrix, near: 0.05, far: 10000.0, fov_degrees: fov.to_degrees(), aspect: 16.0 / 9.0 };
        View::new(&camera, [10000.0, 0.05], fov, true).unwrap()
    }

    fn told() -> Told {
        Told {
            drawn: [1120, 624],
            shown: [1920, 1080],
            vectors_size: [1120, 624],
            vectors_scale: [1120.0, -624.0],
            jitter: [0.25, -0.5],
            planes: [10000.0, 0.05],
            inverted: true,
            view: Some(view([0.0; 3], 0.9)),
        }
    }

    #[test]
    fn the_constants_follow_the_dispatch() {
        let before = Told { jitter: [0.125, 0.0], view: Some(view([0.5, 0.0, 0.0], 0.9)), ..told() };
        let now = given(&told(), Some(&before), 0.5, [862, 480]);
        assert_eq!((now.drawn, now.told, now.shown), ([862, 480], [1120, 624], [1920, 1080]));
        assert_eq!((now.flags, now.share), (0, 0.5));
        // Vectors in parts of the picture already come through as they are.
        assert_eq!(now.vectors, [1.0, -1.0]);
        assert_eq!(now.jitter, [0.25 / 1120.0, -0.5 / 624.0]);
        assert_eq!(now.jitter_was, [0.125 / 1120.0, 0.0]);
        assert_eq!((now.near, now.spare), (0.05, [0.45f32.tan(), 0.0]));
        // The older camera stood half a metre to the right: what is ten metres away was seen farther left.
        let goes = 0.5 / 10.0 / (2.0 * 0.45f32.tan() * 16.0 / 9.0);
        assert!((now.to_was[3][0] / 10.0 + goes).abs() < 1e-6 && (now.to_now[3][0] / 10.0 - goes).abs() < 1e-6, "{:?}", now.to_was);
        // In pixels of their own they are taken to parts of the picture; a scale of 0 stands for none.
        let plain = Told { vectors_scale: [0.0, 2.0], planes: [0.1, 5000.0], ..told() };
        let now = given(&plain, Some(&before), 0.5, plain.drawn);
        assert_eq!((now.vectors, now.near), ([1.0 / 1120.0, 2.0 / 624.0], 0.1));
    }

    /// Without an older frame nothing went anywhere, so what is kept of this one for the next moves nowhere by itself;
    /// without a camera in both the vectors alone count.
    #[test]
    fn a_first_frame_or_an_unknown_camera_stands_still() {
        let first = given(&told(), None, 0.0, told().drawn);
        assert_eq!((first.flags, first.vectors, first.jitter_was), (NO_CAMERA | NOTHING_BEFORE, [0.0; 2], first.jitter));
        assert_eq!((first.to_was, first.to_now), (STILL, STILL));
        let blind = Told { view: None, ..told() };
        for (now, was) in [(told(), blind), (blind, told()), (blind, blind)] {
            let now = given(&now, Some(&was), 0.5, now.drawn);
            assert_eq!((now.flags, now.vectors, now.to_was, now.to_now), (NO_CAMERA, [1.0, -1.0], STILL, STILL));
        }
        assert_eq!(given(&blind, Some(&told()), 0.5, blind.drawn).spare[0], 0.0);
    }

    #[test]
    fn frames_the_programs_cannot_go_by_are_not_taken() {
        assert_eq!(takes(&told()), Ok(()));
        assert_eq!(takes(&Told { drawn: [3840, 2160], vectors_size: [3840, 2160], ..told() }), Ok(()));
        assert!(takes(&Told { inverted: false, ..told() }).is_err());
        assert!(takes(&Told { vectors_size: [1920, 1080], ..told() }).is_err());
    }

    /// What the title draws, as long as there are not too many; then fewer pixels of the same shape.
    #[test]
    fn the_grid_has_the_title_s_shape_and_not_too_many_pixels() {
        for drawn in [[1120, 624], [1478, 831], [1920, 1080], [1, 1]] {
            assert_eq!(grid_of(drawn, MOST), drawn);
        }
        assert_eq!(grid_of([1120, 624], MOST_ON_A_SMALL_CARD), [1120, 624]);
        let large = [([2560, 1440], MOST), ([3840, 2160], MOST), ([1920, 1200], MOST), ([1478, 831], MOST_ON_A_SMALL_CARD), ([1920, 1080], 100)];
        for (drawn, most) in large {
            let [width, height] = grid_of(drawn, most);
            let area = u64::from(width) * u64::from(height);
            eprintln!("{drawn:?}, at most {most}: {width}x{height}");
            // (Rounded down, each side by less than a pixel.)
            assert!(area <= most && (u64::from(width) + 1) * (u64::from(height) + 1) > most, "{drawn:?}: {width}x{height}");
            let shape = f64::from(drawn[0]) / f64::from(drawn[1]);
            assert!((f64::from(width) - f64::from(height) * shape).abs() <= shape.max(1.0), "{drawn:?}: {width}x{height}");
        }
        // A strip has a pixel's width left, and no more pixels for it.
        assert_eq!((grid_of([5000, 1], 100), grid_of([1, 5000], 100), grid_of([0, 0], 100)), ([100, 1], [1, 100], [1, 1]));
    }

    /// What it takes beside the two pictures: most of it is by the pixel of the grid.
    #[test]
    fn it_takes_little_of_the_card() {
        let of = |grid, shown| {
            let [small, pictures] = bytes(grid, shown, DXGI_FORMAT_R8G8B8A8_UNORM).map(|bytes| bytes as f64 / f64::from(1 << 20));
            eprintln!("a grid of {grid:?}, shown {shown:?}: {small:.1} MB between the passes, {pictures:.1} MB for two pictures");
            small
        };
        assert!(of([1120, 624], [1920, 1080]) < 45.0);
        assert!(of([1478, 831], [2560, 1440]) < 80.0);
        assert!(of(grid_of([1478, 831], MOST_ON_A_SMALL_CARD), [2560, 1440]) < 46.0);
        assert!(of(grid_of([3840, 2160], MOST), [3840, 2160]) < 136.0);
    }
}
