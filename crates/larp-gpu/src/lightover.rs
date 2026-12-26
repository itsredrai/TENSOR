//! The title's interface on the pictures between two of its frames: what moves in it stands where it would be at their
//! time, what stands still stays as it is, to the bit, and what changes where it is goes over from the one to the other.
//!
//! The interface is a plane of its own ([`crate::planes`]), the first of those laid over the picture; the others, of which
//! no title has been seen to make use, are drawn as ever. No motion vector tells of it: the plane of each frame is brought
//! down to the window's size and kept until the next one, and the two are compared, once for a pair of frames. The programs
//! are `lightover.hlsl`; what each reads, writes and clears stands in one table ([`PASSES`], [`OWN`]), as in
//! [`crate::lightfg`], and [`crate::lightshow`] says when.
//!
//! Without an older plane (the first frame, a cut, another size), with an HDR window (the plane is not blended as it is
//! there) and until the programs and the textures are made, both on threads of their own, nothing is recorded here, and the
//! plane is drawn by [`crate::planes`].
//!
//! `LARP_LIGHTOVER=0` leaves it out; `LARP_LIGHTOVER_HLSL=<file>` takes the programs from a file and again whenever it
//! changes, for the bench. `LARP_LIGHTOVER_WIDE=0` and `LARP_LIGHTOVER_CELLS=0`, at any time, take the first forms of the search
//! and of the choice behind it again ([`WIDE`], [`CELLS`]), `LARP_LIGHTOVER_SQUARES=0` draws over the whole window
//! ([`SQUARES`]).

use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
use std::sync::{Arc, Mutex, OnceLock, PoisonError};
use std::time::SystemTime;

use windows::Win32::Foundation::RECT;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use crate::dlssfg::Over;
use crate::host::{Host, transition};
use crate::light::{read_view, written_view};
use crate::lightshow::ahead::{self, Order};

const SOURCE: &str = include_str!("lightover.hlsl");

/// `LARP_LIGHTOVER_WIDE=0` searches as it was first written, with one thread for a tile. A map that turns is some 200 tiles:
/// 4 groups for the whole card, whose threads wait for one read after the other. The program with 64 threads for a tile finds
/// the same to the bit.
static WIDE: crate::live::Live = crate::live::Live::new("LARP_LIGHTOVER_WIDE", true);

/// `LARP_LIGHTOVER_CELLS=0` has each cell choose its way as it was first written, with one thread for every cell there is. Some
/// 700 of them have changed under that map; the programs with 64 threads for each of those alone find the same to the bit.
static CELLS: crate::live::Live = crate::live::Live::new("LARP_LIGHTOVER_CELLS", true);

/// `LARP_LIGHTOVER_SQUARES=0` draws the interface with one triangle over the whole window, and the title's own as
/// [`crate::planes`] does. Most of it is empty: the vertex program leaves out the squares of 64 x 64 px nothing stands in.
static SQUARES: crate::live::Live = crate::live::Live::new("LARP_LIGHTOVER_SQUARES", true);

/// The sizes of the textures: the window's, its cells of 8 x 8 px, its tiles of 2 x 2 cells, whole tiles in 4 x 4 and in
/// 2 x 2 parts, and the votes for the ways things go.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Size {
    Window,
    Cells,
    Tiles,
    Fours,
    Twos,
    Votes,
}

/// How many groups a pass runs in: one for each tile, for each 64 of the tiles listed, for each of those, for each cell of
/// those, for 8 x 8 cells, for each cell.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Groups {
    Tiles,
    Listed,
    EachListed,
    ListedCells,
    ManyCells,
    Cells,
}

/// A texture a pass names.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Of {
    /// The title's plane of the newer frame.
    Plane,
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
    /// What `PASS` is defined as for its program.
    program: usize,
    groups: Groups,
    /// t0, t1, ... and u0, u1, ...
    reads: &'static [Of],
    writes: &'static [Of],
    /// Set to 0 ahead of the pass, the list of the tiles to [`NO_TILE`]; a texture of whole numbers.
    clears: &'static [Of],
}

/// The plane at the window's size and its means; what each cell holds, the tiles to search and the votes; the means of what
/// has changed alone, of both planes; the ways found for a tile; the way of each cell as it is agreed on; the cells of the
/// older plane that are taken; the way as it is used, and it from the older plane's side; whether a pixel goes with it; and
/// the ways as they land in the picture to make.
const NOW: usize = 0;
const NOW4: usize = 1;
const NOW8: usize = 2;
const CELL: usize = 3;
const LIST: usize = 4;
const SUMS: usize = 5;
const CAME: usize = 6;
const WENT: usize = 7;
const FOUND: usize = 8;
const FIRST: usize = 9;
const CLAIMS: usize = 10;
const SECOND: usize = 11;
const WAY: usize = 12;
const LEFT_HIGH: usize = 13;
const LEFT_LOW: usize = 14;
const MASK: usize = 15;
const HIGH: usize = 16;
const LOW: usize = 17;
const fn own(size: Size, format: DXGI_FORMAT, turns: bool) -> Own {
    Own { size, format, turns }
}
const OWN: [Own; 18] = [
    own(Size::Window, DXGI_FORMAT_R8G8B8A8_UNORM, true),
    own(Size::Fours, DXGI_FORMAT_R8G8B8A8_UNORM, true),
    own(Size::Twos, DXGI_FORMAT_R8G8B8A8_UNORM, true),
    own(Size::Cells, DXGI_FORMAT_R8_UINT, false),
    own(Size::Tiles, DXGI_FORMAT_R32_UINT, false),
    own(Size::Votes, DXGI_FORMAT_R32_UINT, false),
    own(Size::Twos, DXGI_FORMAT_R8G8B8A8_UNORM, false),
    own(Size::Twos, DXGI_FORMAT_R8G8B8A8_UNORM, false),
    own(Size::Tiles, DXGI_FORMAT_R32G32B32A32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Window, DXGI_FORMAT_R8_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
    own(Size::Cells, DXGI_FORMAT_R32_UINT, false),
];

/// The passes of a pair in their order. The first is recorded for every frame, the others where there is an older plane.
const PASSES: [Pass; 7] = [
    Pass {
        program: 0,
        groups: Groups::Tiles,
        reads: &[Of::Plane, Of::OwnBefore(NOW)],
        writes: &[
            Of::Own(NOW),
            Of::Own(NOW4),
            Of::Own(NOW8),
            Of::Own(CELL),
            Of::Own(LIST),
            Of::Own(SUMS),
            Of::Own(CAME),
            Of::Own(WENT),
        ],
        clears: &[Of::Own(SUMS), Of::Own(LIST)],
    },
    Pass {
        program: 1,
        groups: Groups::Listed,
        reads: &[
            Of::Own(NOW),
            Of::OwnBefore(NOW),
            Of::Own(NOW4),
            Of::OwnBefore(NOW4),
            Of::Own(NOW8),
            Of::OwnBefore(NOW8),
            Of::Own(CAME),
            Of::Own(WENT),
            Of::Own(LIST),
        ],
        writes: &[Of::Own(FOUND), Of::Own(SUMS)],
        clears: &[Of::Own(FOUND)],
    },
    Pass {
        program: 2,
        groups: Groups::ManyCells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(SUMS), Of::Own(FOUND)],
        writes: &[Of::Own(FIRST), Of::Own(CLAIMS)],
        clears: &[Of::Own(CLAIMS)],
    },
    // (Twice, to and fro: what the cells agree on goes two cells farther each time.)
    Pass {
        program: 3,
        groups: Groups::ManyCells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(SUMS), Of::Own(FIRST), Of::Own(CLAIMS)],
        writes: &[Of::Own(SECOND)],
        clears: &[],
    },
    Pass {
        program: 3,
        groups: Groups::ManyCells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(SUMS), Of::Own(SECOND), Of::Own(CLAIMS)],
        writes: &[Of::Own(FIRST)],
        clears: &[],
    },
    Pass {
        program: 4,
        groups: Groups::ManyCells,
        reads: &[Of::Own(FIRST), Of::Own(CELL)],
        writes: &[Of::Own(WAY), Of::Own(LEFT_HIGH), Of::Own(LEFT_LOW)],
        clears: &[Of::Own(LEFT_HIGH), Of::Own(LEFT_LOW)],
    },
    Pass {
        program: 5,
        groups: Groups::Cells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(WAY), Of::Own(LEFT_HIGH), Of::Own(LEFT_LOW)],
        writes: &[Of::Own(MASK)],
        clears: &[],
    },
];

/// What may stand in place of the second of them to the fifth, with 64 threads for a tile ([`WIDE`]) and for a cell
/// ([`CELLS`]). The latter go by the list, and leave alone what the former wrote for every other cell: 0.
static WIDE_PASSES: [Pass; 4] = [
    Pass { program: FIRST_WIDE, groups: Groups::EachListed, ..PASSES[1] },
    Pass {
        program: FIRST_WIDE + 1,
        groups: Groups::ListedCells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(SUMS), Of::Own(FOUND), Of::Own(LIST)],
        clears: PASSES[2].writes,
        ..PASSES[2]
    },
    Pass {
        program: FIRST_WIDE + 2,
        groups: Groups::ListedCells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(SUMS), Of::Own(FIRST), Of::Own(CLAIMS), Of::Own(LIST)],
        clears: PASSES[3].writes,
        ..PASSES[3]
    },
    Pass {
        program: FIRST_WIDE + 2,
        groups: Groups::ListedCells,
        reads: &[Of::Own(NOW), Of::OwnBefore(NOW), Of::Own(CELL), Of::Own(SUMS), Of::Own(SECOND), Of::Own(CLAIMS), Of::Own(LIST)],
        clears: PASSES[4].writes,
        ..PASSES[4]
    },
];

/// The passes of a pair, with the search and the choice behind it in one form or the other.
fn passes(wide: bool, cells: bool) -> impl Iterator<Item = &'static Pass> {
    PASSES.iter().enumerate().map(move |(number, pass)| match number {
        1 if wide => &WIDE_PASSES[0],
        2..=4 if cells => &WIDE_PASSES[number - 1],
        _ => pass,
    })
}

/// Whether anything can ask for the compute program of that number: a pass as the launch has them, or, where levers move the
/// switches, any pass. (Of the 7 s the compiler has with all of them the first forms are more than two.)
fn needed(program: usize, wide: bool, cells: bool, levers: bool) -> bool {
    let forms = [(wide, cells), (!wide, !cells)];
    let asked = forms.iter().take(if levers { 2 } else { 1 });
    asked.flat_map(|&(wide, cells)| passes(wide, cells)).chain([&THROW]).any(|pass| pass.program == program)
}

/// Ahead of each picture's draw.
const THROW: Pass = Pass {
    program: 6,
    groups: Groups::ManyCells,
    reads: &[Of::Own(WAY)],
    writes: &[Of::Own(HIGH), Of::Own(LOW)],
    clears: &[Of::Own(HIGH), Of::Own(LOW)],
};

/// What the draw's pixel program reads, and the numbers of its two programs.
const DRAWN: [Of; 8] = [
    Of::Plane,
    Of::Own(NOW),
    Of::OwnBefore(NOW),
    Of::Own(CELL),
    Of::Own(WAY),
    Of::Own(MASK),
    Of::Own(HIGH),
    Of::Own(LOW),
];
const TEXEL: usize = 7;
const CORNER: usize = 8;
/// The compute programs stand ahead of them, and behind them those for [`WIDE_PASSES`].
const FIRST_WIDE: usize = 9;
const WIDE_ONES: usize = 3;
/// The corners of the squares of the window that hold anything, and the pixel program that shows the newer plane as it is.
const SQUARE: usize = 12;
const PLAIN: usize = 13;
/// The one that shows a picture as it is, not blended.
const PICTURE: usize = 14;
/// The side of a square, in pixels.
const SQUARE_SIDE: u32 = 64;

/// How the plane is drawn: over the whole window or by squares, on its way between two frames or, by squares, as it is. The
/// last draws those squares of a picture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Draw {
    Whole,
    Squares,
    AsItIs,
    Picture,
}

impl Draw {
    const ALL: [Draw; 4] = [Draw::Whole, Draw::Squares, Draw::AsItIs, Draw::Picture];
}

/// Tiles searched for a pair, as `lightover.hlsl` has it.
const MOST_TILES: u32 = 768;
/// What stands in the list behind the last of them.
const NO_TILE: u32 = u32::MAX;

/// The views of a pass: as many as the pass with the most reads and writes.
const READ: u32 = 9;
const WRITTEN: u32 = 8;
const TABLE: u32 = READ + WRITTEN;
/// Passes and draws whose views last until their lists have run: a pair has up to 20 of them.
const RING: u32 = 512;

/// The constants of the programs, as `lightover.hlsl` names them.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
struct Given {
    shown: [u32; 2],
    cells: [u32; 2],
    tiles: [u32; 2],
    share: f32,
    flags: u32,
}

const CONSTANTS: u32 = (size_of::<Given>() / 4) as u32;
const _: () = assert!(CONSTANTS == 8);

/// [`Given::flags`].
const NOTHING_BEFORE: u32 = 1;
const AS_IT_IS: u32 = 2;

/// `share`: how far the picture to make is on the way from the newer frame to the older.
fn given(window: [u32; 2], share: f32, flags: u32) -> Given {
    Given { shown: window, cells: side_of(Size::Cells, window), tiles: side_of(Size::Tiles, window), share, flags }
}

fn side_of(size: Size, window: [u32; 2]) -> [u32; 2] {
    let parts = |of: u32| window.map(|side| side.div_ceil(16) * of);
    match size {
        Size::Window => window,
        Size::Cells => window.map(|side| side.div_ceil(8)),
        Size::Tiles => parts(1),
        Size::Fours => parts(4),
        Size::Twos => parts(2),
        Size::Votes => [128, 128],
    }
}

fn squares_of(window: [u32; 2]) -> u32 {
    window.map(|side| side.div_ceil(SQUARE_SIDE)).iter().product()
}

fn groups_of(groups: Groups, window: [u32; 2]) -> [u32; 2] {
    let cells = side_of(Size::Cells, window);
    match groups {
        Groups::Tiles => side_of(Size::Tiles, window),
        Groups::Listed => [MOST_TILES / 64, 1],
        Groups::EachListed => [MOST_TILES, 1],
        Groups::ListedCells => [MOST_TILES * 4, 1],
        Groups::ManyCells => cells.map(|side| side.div_ceil(8)),
        Groups::Cells => cells,
    }
}

/// Bytes of a texel of the formats in use here.
fn texel(format: DXGI_FORMAT) -> u64 {
    match format {
        DXGI_FORMAT_R32G32B32A32_UINT => 16,
        DXGI_FORMAT_R8_UINT => 1,
        _ => 4,
    }
}

/// What the textures take of the card.
fn bytes(window: [u32; 2]) -> u64 {
    let of = |own: &Own| {
        let [x, y] = side_of(own.size, window).map(u64::from);
        x * y * texel(own.format) * if own.turns { 2 } else { 1 }
    };
    OWN.iter().map(of).sum()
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

/// The programs of one source.
struct All {
    /// By their numbers, those that are [`needed`].
    computed: Vec<Option<ID3D12PipelineState>>,
    texel: Vec<u8>,
    corner: Vec<u8>,
    square: Vec<u8>,
    plain: Vec<u8>,
    picture: Vec<u8>,
    /// The draws for each format of the window's buffers (`None`: the host refused).
    drawn: Mutex<Vec<(i32, Draw, Option<ID3D12PipelineState>)>>,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for All {}
// SAFETY: as above.
unsafe impl Sync for All {}

struct Made {
    all: Arc<All>,
    /// The state of the file they are from, if one was named.
    from: Option<SystemTime>,
    /// Replaced ones: lists on their way may still name them.
    old: Vec<Arc<All>>,
    looked: u32,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Programs {}
// SAFETY: as above.
unsafe impl Sync for Programs {}

/// The file the programs are taken from instead, for the bench.
fn file() -> Option<&'static PathBuf> {
    static FILE: OnceLock<Option<PathBuf>> = OnceLock::new();
    FILE.get_or_init(|| std::env::var_os("LARP_LIGHTOVER_HLSL").filter(|v| !v.is_empty()).map(PathBuf::from)).as_ref()
}

fn stamp(file: &std::path::Path) -> Option<SystemTime> {
    std::fs::metadata(file).ok()?.modified().ok()
}

/// Whether it is wanted at all.
fn wanted() -> bool {
    static WANTED: OnceLock<bool> = OnceLock::new();
    *WANTED.get_or_init(|| std::env::var_os("LARP_LIGHTOVER").is_none_or(|v| v != "0"))
}

static PROGRAMS: OnceLock<Option<Programs>> = OnceLock::new();

/// The programs, once they are there. The first question has them made on a thread of their own, with the draw for a window
/// of `format`: the compiler takes some seconds, and it is asked from the title's present.
fn programs(format: DXGI_FORMAT) -> Option<&'static Programs> {
    static ASKED: std::sync::Once = std::sync::Once::new();
    ASKED.call_once(|| {
        let make = move || {
            let Some(host) = crate::host::host() else { return };
            let made = match Programs::new(&host.device) {
                Ok(programs) => {
                    let all = programs.all(&host.device);
                    for draw in Draw::ALL {
                        let _ = all.drawn(&host.device, &programs.root, format, draw);
                    }
                    tracing::info!("TENSOR frame generation: the interface moves with its pictures");
                    Some(programs)
                }
                Err(e) => {
                    tracing::warn!("TENSOR frame generation: the interface stands still between two frames, no programs for it ({e})");
                    None
                }
            };
            let _ = PROGRAMS.set(made);
        };
        if std::thread::Builder::new().name("larp-lightover-programs".into()).spawn(make).is_err() {
            let _ = PROGRAMS.set(None);
        }
    });
    PROGRAMS.get()?.as_ref()
}

fn compile(source: &str, program: usize) -> windows::core::Result<Vec<u8>> {
    use windows::core::s;
    let target = match program {
        TEXEL | PLAIN | PICTURE => s!("ps_5_1"),
        CORNER | SQUARE => s!("vs_5_1"),
        _ => s!("cs_5_1"),
    };
    crate::host::compile(&format!("#define PASS {program}\n{source}"), s!("main"), target)
}

fn code(bytes: &[u8]) -> D3D12_SHADER_BYTECODE {
    D3D12_SHADER_BYTECODE { pShaderBytecode: bytes.as_ptr().cast(), BytecodeLength: bytes.len() }
}

impl All {
    fn new(device: &ID3D12Device, root: &ID3D12RootSignature, source: &str) -> windows::core::Result<Arc<All>> {
        let one = |program: usize| {
            let bytes = compile(source, program)?;
            // SAFETY: the description points at the live code and root signature.
            unsafe {
                device.CreateComputePipelineState::<ID3D12PipelineState>(&D3D12_COMPUTE_PIPELINE_STATE_DESC {
                    pRootSignature: std::mem::transmute_copy(root),
                    CS: code(&bytes),
                    ..Default::default()
                })
            }
        };
        let levers = crate::cadence::levers_wanted();
        Ok(Arc::new(All {
            computed: (0..FIRST_WIDE + WIDE_ONES)
                .map(|program| needed(program, WIDE.on(), CELLS.on(), levers).then(|| one(program)).transpose())
                .collect::<windows::core::Result<_>>()?,
            texel: compile(source, TEXEL)?,
            corner: compile(source, CORNER)?,
            square: compile(source, SQUARE)?,
            plain: compile(source, PLAIN)?,
            picture: compile(source, PICTURE)?,
            drawn: Mutex::default(),
        }))
    }

    /// The pipeline that draws into a target of `format`, a plane blended as [`crate::planes`] blends it.
    fn drawn(&self, device: &ID3D12Device, root: &ID3D12RootSignature, format: DXGI_FORMAT, draw: Draw) -> Option<ID3D12PipelineState> {
        let mut drawn = self.drawn.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some((_, _, pipeline)) = drawn.iter().find(|d| (d.0, d.1) == (format.0, draw)) {
            return pipeline.clone();
        }
        let (corner, texel) = match draw {
            Draw::Whole => (&self.corner, &self.texel),
            Draw::Squares => (&self.square, &self.texel),
            Draw::AsItIs => (&self.square, &self.plain),
            Draw::Picture => (&self.square, &self.picture),
        };
        let mut blending = D3D12_BLEND_DESC::default();
        blending.RenderTarget[0] = D3D12_RENDER_TARGET_BLEND_DESC {
            BlendEnable: (draw != Draw::Picture).into(),
            SrcBlend: D3D12_BLEND_ONE,
            DestBlend: D3D12_BLEND_INV_SRC_ALPHA,
            BlendOp: D3D12_BLEND_OP_ADD,
            SrcBlendAlpha: D3D12_BLEND_ONE,
            DestBlendAlpha: D3D12_BLEND_INV_SRC_ALPHA,
            BlendOpAlpha: D3D12_BLEND_OP_ADD,
            LogicOp: D3D12_LOGIC_OP_NOOP,
            RenderTargetWriteMask: D3D12_COLOR_WRITE_ENABLE_ALL.0 as u8,
            ..Default::default()
        };
        let mut targets = [DXGI_FORMAT_UNKNOWN; 8];
        targets[0] = format;
        // SAFETY: the description points at live data through the call.
        let made = unsafe {
            device.CreateGraphicsPipelineState::<ID3D12PipelineState>(&D3D12_GRAPHICS_PIPELINE_STATE_DESC {
                pRootSignature: std::mem::transmute_copy(root),
                VS: code(corner),
                PS: code(texel),
                BlendState: blending,
                SampleMask: u32::MAX,
                RasterizerState: D3D12_RASTERIZER_DESC {
                    FillMode: D3D12_FILL_MODE_SOLID,
                    CullMode: D3D12_CULL_MODE_NONE,
                    DepthClipEnable: true.into(),
                    ..Default::default()
                },
                PrimitiveTopologyType: D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
                NumRenderTargets: 1,
                RTVFormats: targets,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                ..Default::default()
            })
        };
        let pipeline = match made {
            Ok(pipeline) => Some(pipeline),
            Err(e) => {
                tracing::warn!(error = %e, format = format.0, "TENSOR frame generation: no pipeline for the interface");
                None
            }
        };
        drawn.push((format.0, draw, pipeline.clone()));
        pipeline
    }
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
                    NumDescriptors: RING * TABLE,
                    Flags: flags,
                    NodeMask: 0,
                })
            };
            let from = file().and_then(|file| stamp(file));
            let named = file().and_then(|file| std::fs::read_to_string(file).ok());
            let all = match named.as_deref().map(|named| All::new(device, &root, named)) {
                Some(Ok(all)) => all,
                Some(Err(e)) => {
                    tracing::warn!("TENSOR frame generation: the file's interface programs were not made, its own are used ({e})");
                    All::new(device, &root, SOURCE)?
                }
                None => All::new(device, &root, SOURCE)?,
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
    fn all(&self, device: &ID3D12Device) -> Arc<All> {
        let mut made = self.made.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(file) = file() {
            made.looked += 1;
            let now = if made.looked.is_multiple_of(16) { stamp(file) } else { made.from };
            if now.is_some() && now != made.from {
                made.from = now;
                let read = std::fs::read_to_string(file).map_err(windows::core::Error::from);
                match read.and_then(|source| All::new(device, &self.root, &source)) {
                    Ok(all) => {
                        let was = std::mem::replace(&mut made.all, all);
                        made.old.push(was);
                        tracing::info!("TENSOR frame generation: the interface's programs were taken from the file again");
                    }
                    Err(e) => tracing::warn!("TENSOR frame generation: the file's interface programs were not made ({e})"),
                }
            }
        }
        made.all.clone()
    }

    /// The views of a pass or a draw in the next table: what it reads as `reads` and writes as `writes`. The table's place.
    ///
    /// # Safety
    /// The textures live until the list the table is for has run.
    unsafe fn table(
        &self,
        device: &ID3D12Device,
        reads: &[(&ID3D12Resource, DXGI_FORMAT)],
        writes: &[(&ID3D12Resource, DXGI_FORMAT)],
    ) -> u32 {
        let table = self.next.fetch_add(1, Relaxed) % RING * TABLE;
        for place in 0..READ {
            let named = reads.get(place as usize);
            let view = read_view(named.map_or(DXGI_FORMAT_R8_UNORM, |n| n.1));
            let at = self.on_processor(&self.views, table + place);
            // SAFETY: a slot of our heap; a live texture, or none.
            unsafe { device.CreateShaderResourceView(named.map(|n| n.0), Some(&view), at) };
            crate::shows::wrote(at, named.map(|n| n.0), "as the interface's frame generation reads it");
        }
        for place in 0..WRITTEN {
            let named = writes.get(place as usize);
            let view = written_view(named.map_or(DXGI_FORMAT_R8_UNORM, |n| n.1));
            for heap in [&self.views, &self.clear] {
                let at = self.on_processor(heap, table + READ + place);
                // SAFETY: as above.
                unsafe { device.CreateUnorderedAccessView(named.map(|n| n.0), None::<&ID3D12Resource>, Some(&view), at) };
                crate::shows::wrote(at, named.map(|n| n.0), "as the interface's frame generation writes it");
            }
        }
        table
    }

    fn on_processor(&self, heap: &ID3D12DescriptorHeap, slot: u32) -> D3D12_CPU_DESCRIPTOR_HANDLE {
        // SAFETY: a plain query of a live heap.
        D3D12_CPU_DESCRIPTOR_HANDLE { ptr: unsafe { heap.GetCPUDescriptorHandleForHeapStart() }.ptr + (slot * self.step) as usize }
    }

    fn on_card(&self, slot: u32) -> D3D12_GPU_DESCRIPTOR_HANDLE {
        // SAFETY: as above.
        D3D12_GPU_DESCRIPTOR_HANDLE { ptr: unsafe { self.views.GetGPUDescriptorHandleForHeapStart() }.ptr + u64::from(slot * self.step) }
    }

    /// Records `pass` for the pair of number `turn`, between the barriers it needs; its program reads `given`.
    ///
    /// # Safety
    /// An open list; the plane readable by compute programs; it and `textures` live until the list has run.
    #[allow(clippy::too_many_arguments)]
    unsafe fn record<'a>(
        &self,
        device: &ID3D12Device,
        list: &ID3D12GraphicsCommandList,
        all: &All,
        pass: &Pass,
        textures: &'a Textures,
        plane: (&ID3D12Resource, DXGI_FORMAT),
        turn: usize,
        given: &Given,
        states: &mut States<'a>,
    ) {
        // (There is one for each pass that can be asked for.)
        let Some(Some(pipeline)) = all.computed.get(pass.program) else { return };
        let of = |of: &Of| match *of {
            Of::Plane => Some(plane),
            Of::Own(at) | Of::OwnBefore(at) => textures.own(*of, turn).map(|t| (t, OWN[at].format)),
        };
        let reads: Vec<_> = pass.reads.iter().filter_map(of).collect();
        let writes: Vec<_> = pass.writes.iter().filter_map(of).collect();
        let own = |named: &'static [Of]| named.iter().filter_map(move |&of| textures.own(of, turn));
        let mut barriers: Vec<_> = own(pass.reads).filter_map(|t| states.to(t, READABLE)).collect();
        // (What the pass before wrote too is written behind that.)
        let written = D3D12_RESOURCE_STATE_UNORDERED_ACCESS;
        barriers.extend(own(pass.writes).map(|t| states.to(t, written).unwrap_or_else(|| behind_write(t))));
        // SAFETY: the caller's open list and live textures; our heaps, root signature and programs live for the process.
        unsafe {
            let table = self.table(device, &reads, &writes);
            list.ResourceBarrier(&barriers);
            list.SetDescriptorHeaps(&[Some(self.views.clone())]);
            list.SetComputeRootSignature(&self.root);
            for &of in pass.clears {
                let (Some(texture), Some(place)) = (textures.own(of, turn), pass.writes.iter().position(|w| *w == of)) else { continue };
                let slot = table + READ + place as u32;
                let to = if of == Of::Own(LIST) { [NO_TILE; 4] } else { [0; 4] };
                list.ClearUnorderedAccessViewUint(self.on_card(slot), self.on_processor(&self.clear, slot), texture, &to, &[]);
                list.ResourceBarrier(&[behind_write(texture)]);
            }
            list.SetPipelineState(pipeline);
            list.SetComputeRoot32BitConstants(0, CONSTANTS, std::ptr::from_ref(given).cast(), 0);
            list.SetComputeRootDescriptorTable(1, self.on_card(table));
            let [x, y] = groups_of(pass.groups, textures.window);
            list.Dispatch(x, y, 1);
        }
    }

    /// Records the draw `pipeline` makes of `first`, which stands where the programs have the plane, into all of `back`, or into
    /// the squares of it that hold anything by `kept`; its programs read `given`.
    ///
    /// # Safety
    /// An open list, with `back` a render target in it; `first`, readable by pixel programs, and `kept` live until it has run.
    #[allow(clippy::too_many_arguments)]
    unsafe fn draw(
        &self,
        host: &Host,
        list: &ID3D12GraphicsCommandList,
        back: &ID3D12Resource,
        pipeline: &ID3D12PipelineState,
        first: (&ID3D12Resource, DXGI_FORMAT),
        kept: &Kept,
        given: &Given,
        by_squares: bool,
    ) {
        let reads: Vec<_> = DRAWN
            .iter()
            .filter_map(|&of| match of {
                Of::Plane => Some(first),
                Of::Own(at) | Of::OwnBefore(at) => kept.textures.own(of, kept.turn).map(|t| (t, OWN[at].format)),
            })
            .collect();
        let target = host.rtv(0, Some(back), None);
        let size = given.shown;
        // SAFETY: the caller's open list and live textures; our heaps, root signature and pipelines live for the process.
        unsafe {
            let table = self.table(&host.device, &reads, &[]);
            list.SetDescriptorHeaps(&[Some(self.views.clone())]);
            list.SetGraphicsRootSignature(&self.root);
            list.SetPipelineState(pipeline);
            list.SetGraphicsRoot32BitConstants(0, CONSTANTS, std::ptr::from_ref(given).cast(), 0);
            list.SetGraphicsRootDescriptorTable(1, self.on_card(table));
            list.OMSetRenderTargets(1, Some(&target), false, None);
            list.RSSetViewports(&[D3D12_VIEWPORT {
                TopLeftX: 0.0,
                TopLeftY: 0.0,
                Width: size[0] as f32,
                Height: size[1] as f32,
                MinDepth: 0.0,
                MaxDepth: 1.0,
            }]);
            list.RSSetScissorRects(&[RECT { left: 0, top: 0, right: size[0] as i32, bottom: size[1] as i32 }]);
            // (A triangle, or a strip of two for each square.)
            let (topology, corners, squares) = if by_squares { (5, 4, squares_of(size)) } else { (4, 3, 1) };
            list.IASetPrimitiveTopology(windows::Win32::Graphics::Direct3D::D3D_PRIMITIVE_TOPOLOGY(topology));
            list.DrawInstanced(corners, squares, 0, 0);
        }
    }
}

/// The state the textures are in between two recordings: read by the passes and by the draws.
const READABLE: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_ALL_SHADER_RESOURCE;

/// The textures of ours for one size of window.
struct Textures {
    window: [u32; 2],
    /// By [`OWN`]; the second only of those that take turns.
    own: Vec<[Option<ID3D12Resource>; 2]>,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Textures {}
// SAFETY: as above.
unsafe impl Sync for Textures {}

impl Textures {
    fn new(device: &ID3D12Device, window: [u32; 2]) -> windows::core::Result<Textures> {
        crate::room::for_many(bytes(window));
        let one = |own: &Own| -> windows::core::Result<ID3D12Resource> {
            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
            let [width, height] = side_of(own.size, window);
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                Width: u64::from(width),
                Height: height,
                DepthOrArraySize: 1,
                MipLevels: 1,
                Format: own.format,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
                Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
                ..Default::default()
            };
            let mut made: Option<ID3D12Resource> = None;
            // SAFETY: plain creation of a texture.
            unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, READABLE, None, &mut made)? };
            let made = made.ok_or_else(windows::core::Error::empty)?;
            crate::hostmem::committed(crate::hostmem::Pool::FrameGen, &heap, &made);
            Ok(made)
        };
        let own = OWN
            .iter()
            .map(|own| Ok([Some(one(own)?), if own.turns { Some(one(own)?) } else { None }]))
            .collect::<windows::core::Result<Vec<_>>>()?;
        Ok(Textures { window, own })
    }

    /// The texture `of` names for the pair of number `turn`, if it is one of ours.
    fn own(&self, of: Of, turn: usize) -> Option<&ID3D12Resource> {
        let (at, turn) = match of {
            Of::Own(at) => (at, turn),
            Of::OwnBefore(at) => (at, turn + 1),
            Of::Plane => return None,
        };
        self.own.get(at)?[if OWN[at].turns { turn % 2 } else { 0 }].as_ref()
    }
}

/// The textures of ours and what state a recording has them in.
struct States<'a>(Vec<(&'a ID3D12Resource, D3D12_RESOURCE_STATES)>);

impl<'a> States<'a> {
    /// The barrier that takes `texture` to `state`, if one is needed. One left unmentioned is [`READABLE`].
    fn to(&mut self, texture: &'a ID3D12Resource, state: D3D12_RESOURCE_STATES) -> Option<D3D12_RESOURCE_BARRIER> {
        let at = self.0.iter().position(|(t, _)| *t == texture).unwrap_or_else(|| {
            self.0.push((texture, READABLE));
            self.0.len() - 1
        });
        let was = std::mem::replace(&mut self.0[at].1, state);
        (was != state).then(|| transition(texture, was, state))
    }

    /// The barriers that make all of them readable again.
    fn rest(&mut self) -> Vec<D3D12_RESOURCE_BARRIER> {
        let named: Vec<_> = self.0.iter().map(|s| s.0).collect();
        named.into_iter().filter_map(|texture| self.to(texture, READABLE)).collect()
    }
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

/// Those for the window's size, made on the generator's own thread.
static MADE: Mutex<Order<[u32; 2], Textures>> = Mutex::new(Order::new());

/// Has the textures for `window` made, if they are not there and there will be programs for them.
pub(crate) fn ahead(window: [u32; 2]) {
    if !wanted() || crate::hdr::hdr_active() || matches!(PROGRAMS.get(), Some(None)) {
        return;
    }
    ahead::ask(&MADE, window, "the interface's textures", move || {
        let host = crate::host::host().ok_or("there is no card")?;
        let began = std::time::Instant::now();
        let made = Textures::new(&host.device, window).map_err(|e| e.to_string())?;
        tracing::info!(
            kb = bytes(window) >> 10,
            ms = began.elapsed().as_millis() as u64,
            "TENSOR frame generation: the interface's textures are made"
        );
        Ok(made)
    });
}

/// The generator went off: textures that nobody took are let go of.
pub(crate) fn forget() {
    let ready = MADE.lock().unwrap_or_else(PoisonError::into_inner).forget();
    if let Some(ready) = ready {
        ahead::let_go(vec![Box::new(ready)]);
    }
}

/// The plane of the last frame it was kept of, for the next one. A list that was recorded from one names its textures: a
/// clone stays until the card is through with it.
#[derive(Clone)]
pub(crate) struct Kept {
    textures: Arc<Textures>,
    /// Frames whose plane was kept.
    turn: usize,
    /// The size and format of the title's plane that was kept last; none if the last frame had none.
    of: Option<([u32; 2], DXGI_FORMAT)>,
    /// Whether the pair it ends was compared: its interface can be drawn between the two.
    compared: bool,
}

/// Records into `list`, an open direct list of ours, what the draws between the frame before and this one need of the first
/// of `over`, which is readable by all programs; `kept` is the frame before's and becomes this one's. `follows`: the frame
/// before is the one before this on the screen, and there will be pictures between them. The title's plane is read again by
/// the draws: they go into this list or behind it, ahead of the title's next frame.
pub(crate) fn keep(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    kept: &mut Option<Kept>,
    over: &[Over],
    window: [u32; 2],
    format: DXGI_FORMAT,
    follows: bool,
) {
    if !wanted() {
        return;
    }
    let Some((plane, viewed)) = over.first().filter(|_| !crate::hdr::hdr_active()) else {
        if let Some(kept) = kept {
            (kept.of, kept.compared) = (None, false);
        }
        return;
    };
    let was = kept.take();
    let Some(programs) = programs(format) else { return };
    // SAFETY: a plain query of a live texture.
    let desc = unsafe { plane.texture.GetDesc() };
    let of = Some(([desc.Width as u32, desc.Height], *viewed));
    let was = was.filter(|was| was.textures.window == window);
    let compared = follows && was.as_ref().is_some_and(|was| was.of == of);
    let (textures, turn) = match was {
        Some(was) => (was.textures, was.turn + 1),
        None => {
            let made = MADE.lock().unwrap_or_else(PoisonError::into_inner).take(window);
            let Some(made) = made else {
                ahead(window);
                return;
            };
            (Arc::new(made), 0)
        }
    };
    let (given, most) = if compared { (given(window, 0.0, 0), PASSES.len()) } else { (given(window, 0.0, NOTHING_BEFORE), 1) };
    let all = programs.all(&host.device);
    let plane = (&plane.texture, *viewed);
    let mut states = States(Vec::new());
    // SAFETY: the caller's open list; the caller keeps the plane and a clone of `kept` until it has run.
    unsafe {
        for pass in passes(WIDE.on(), CELLS.on()).take(most) {
            programs.record(&host.device, list, &all, pass, &textures, plane, turn, &given, &mut states);
        }
        list.ResourceBarrier(&states.rest());
    }
    drop(states);
    *kept = Some(Kept { textures, turn, of, compared });
}

/// Records into `list` the draw of `plane`, the one [`keep`] was given last with `kept`, over all of `back` as it is that share
/// of the way back to the frame before, or as it is where there is none; the rest as [`crate::planes::record`] has it, which
/// draws it where this returns false: nothing was recorded then.
#[allow(clippy::too_many_arguments)]
pub(crate) fn record(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    back: &ID3D12Resource,
    size: [u32; 2],
    format: DXGI_FORMAT,
    plane: &ID3D12Resource,
    viewed: DXGI_FORMAT,
    kept: Option<(&Kept, Option<f32>)>,
) -> bool {
    let Some((kept, share)) = kept.filter(|(kept, _)| kept.textures.window == size) else { return false };
    let share = share.filter(|_| kept.compared);
    let draw = match (share, SQUARES.on()) {
        (Some(_), true) => Draw::Squares,
        (Some(_), false) => Draw::Whole,
        (None, true) if kept.is_of(plane, viewed) => Draw::AsItIs,
        _ => return false,
    };
    let Some(Some(programs)) = PROGRAMS.get() else { return false };
    let device = &host.device;
    let all = programs.all(device);
    let Some(pipeline) = all.drawn(device, &programs.root, format, draw) else { return false };
    let given = given(size, share.unwrap_or(0.0), if share.is_none() { AS_IT_IS } else { 0 });
    let plane = (plane, viewed);
    // SAFETY: an open list; the caller keeps the plane and a clone of `kept` until it has run; our own objects live as long
    // as the process.
    unsafe {
        if share.is_some() {
            let mut states = States(Vec::new());
            programs.record(device, list, &all, &THROW, &kept.textures, plane, kept.turn, &given, &mut states);
            list.ResourceBarrier(&states.rest());
        }
        programs.draw(host, list, back, &pipeline, plane, kept, &given, draw != Draw::Whole);
    }
    true
}

impl Kept {
    /// Whether what its cells hold is known of `plane`: of the one that was kept last, and of no other.
    fn is_of(&self, plane: &ID3D12Resource, viewed: DXGI_FORMAT) -> bool {
        // SAFETY: a plain query of a live texture.
        let desc = unsafe { plane.GetDesc() };
        self.of == Some(([desc.Width as u32, desc.Height], viewed))
    }
}

/// The squares of the window in which the interface of a pair's newer frame holds anything: a picture of the window's size can
/// be drawn in them alone. Whoever has this can draw.
pub(crate) struct Squares<'a> {
    kept: &'a Kept,
    window: [u32; 2],
    pipeline: ID3D12PipelineState,
}

/// Those of `over`, the planes [`keep`] was given last with `kept`, in a window of `window` and `format`. None where that is
/// not all there is over the picture, or its programs are not there.
pub(crate) fn squares<'a>(host: &Host, kept: &'a Kept, over: &[Over], window: [u32; 2], format: DXGI_FORMAT) -> Option<Squares<'a>> {
    let [(plane, viewed)] = over else { return None };
    if kept.textures.window != window || !kept.is_of(&plane.texture, *viewed) {
        return None;
    }
    let programs = PROGRAMS.get()?.as_ref()?;
    let pipeline = programs.all(&host.device).drawn(&host.device, &programs.root, format, Draw::Picture)?;
    Some(Squares { kept, window, pipeline })
}

impl Squares<'_> {
    /// Records into `list` those of `picture`, which is read in `format`, over those of `back`.
    ///
    /// # Safety
    /// An open list, with `back` a render target in it; `picture`, of the window's size and readable by pixel programs, and a
    /// clone of what was kept live until it has run.
    pub(crate) unsafe fn record(
        &self,
        host: &Host,
        list: &ID3D12GraphicsCommandList,
        back: &ID3D12Resource,
        (picture, format): (&ID3D12Resource, DXGI_FORMAT),
    ) {
        let Some(Some(programs)) = PROGRAMS.get() else { return };
        let given = given(self.window, 0.0, AS_IT_IS);
        // SAFETY: as the caller promises; our own objects live as long as the process.
        unsafe { programs.draw(host, list, back, &self.pipeline, (picture, format), self.kept, &given, true) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_programs_compile() {
        for program in 0..=PICTURE {
            let code = compile(SOURCE, program).unwrap_or_else(|e| panic!("program {program}: {e}"));
            assert!(code.len() > 500, "program {program}: {} bytes", code.len());
            assert!(!crate::lightfg::two_ways_out(&code), "program {program}");
        }
    }

    /// The table against itself: every texture is written before it is read, none is read and written by one pass, each
    /// pass fits the views there are, and only what a pass writes is cleared for it.
    #[test]
    fn the_table_holds_together() {
        for (wide, cells) in [(false, false), (true, false), (false, true), (true, true)] {
            let mut written = Vec::new();
            let read = |of: &Of, written: &[usize], number: usize| match of {
                Of::Own(at) => assert!(written.contains(at), "pass {number} reads {at} before it is written"),
                Of::OwnBefore(at) => assert!(OWN[*at].turns, "pass {number}: nothing is kept of {at}"),
                Of::Plane => {}
            };
            for (number, pass) in passes(wide, cells).chain([&THROW]).enumerate() {
                assert!(pass.reads.len() <= READ as usize && pass.writes.len() <= WRITTEN as usize, "pass {number}");
                assert!(pass.program < TEXEL || (FIRST_WIDE..FIRST_WIDE + WIDE_ONES).contains(&pass.program));
                for of in pass.reads {
                    assert!(!pass.writes.contains(of), "pass {number} reads what it writes: {of:?}");
                    read(of, &written, number);
                }
                for of in pass.writes {
                    let Of::Own(at) = of else { panic!("pass {number} writes {of:?}") };
                    written.push(*at);
                }
                for of in pass.clears {
                    assert!(pass.writes.contains(of), "pass {number} clears what it does not write");
                    assert!(matches!(of, Of::Own(at) if matches!(OWN[*at].format, DXGI_FORMAT_R32_UINT | DXGI_FORMAT_R32G32B32A32_UINT)));
                }
            }
            assert!(DRAWN.len() <= READ as usize);
            DRAWN.iter().for_each(|of| read(of, &written, TEXEL));
            assert!((0..OWN.len()).all(|at| written.contains(&at)));
            // What is kept for the next pair is written by the pass every frame has.
            assert!((0..OWN.len()).all(|at| !OWN[at].turns || PASSES[0].writes.contains(&Of::Own(at))));
        }
    }

    /// No pass goes without its program, whatever the switches say, and none is made for nothing.
    #[test]
    fn every_pass_finds_its_program() {
        let made = |wide, cells, levers| -> Vec<usize> {
            (0..FIRST_WIDE + WIDE_ONES).filter(|&program| needed(program, wide, cells, levers)).collect()
        };
        assert_eq!(made(true, true, false), [0, 4, 5, 6, 9, 10, 11]);
        assert_eq!(made(false, false, false), [0, 1, 2, 3, 4, 5, 6]);
        for (wide, cells) in [(false, false), (true, false), (false, true), (true, true)] {
            let [alone, levers] = [made(wide, cells, false), made(wide, cells, true)];
            assert!(passes(wide, cells).chain([&THROW]).all(|pass| alone.contains(&pass.program)));
            assert_eq!(levers, [0, 1, 2, 3, 4, 5, 6, 9, 10, 11]);
        }
    }

    /// Each program names as many textures as its line of the table.
    #[test]
    fn the_programs_bind_what_the_table_names() {
        let source = SOURCE.replace("\r\n", "\n");
        let count = |part: &str, class: char| part.matches(&format!(": register({class}")).count();
        // (The part of its own begins at the last line that names it alone; two programs share one with a few lines of each.)
        let part = |program: usize| {
            let (_, part) = source.rsplit_once(&format!("\n#if PASS == {program}\n")).unwrap_or_else(|| panic!("no part for program {program}"));
            part.split("[numthreads").next().unwrap_or(part).to_owned()
        };
        for pass in PASSES.iter().chain([&THROW]).filter(|pass| !matches!(pass.program, 1..=3)) {
            let part = part(pass.program);
            assert_eq!(count(&part, 't'), pass.reads.len(), "program {} reads", pass.program);
            assert_eq!(count(&part, 'u'), pass.writes.len(), "program {} writes", pass.program);
        }
        // (The two that search name theirs in one place, and none of their own.)
        let (_, shared) = source.split_once("\n#if PASS == 1 || PASS == 9\n").expect("the part of programs 1 and 9");
        let (both, _) = shared.split_once("\n#if PASS == 1\n").expect("what the first has alone");
        for pass in [&PASSES[1], &WIDE_PASSES[0]] {
            let own = part(pass.program);
            assert_eq!(count(both, 't') + count(&own, 't'), pass.reads.len(), "program {} reads", pass.program);
            assert_eq!(count(both, 'u') + count(&own, 'u'), pass.writes.len(), "program {} writes", pass.program);
        }
        // (Of the four that choose two and two bind the same, and one of each the list as its last.)
        let either = |of: &str, first: &str| {
            let (_, of) = of.split_once(first).unwrap_or_else(|| panic!("no part {first}"));
            let (one, rest) = of.split_once("\n#else\n").expect("the other half");
            (one.to_owned(), rest.split_once("\n#endif\n").expect("its end").0.to_owned())
        };
        let (_, shared) = source.split_once("\n#if PASS == 2 || PASS == 3 || PASS == 10 || PASS == 11\n").expect("the part of the four");
        let (both, _) = shared.split_once("\n#if PASS == 2 || PASS == 10\n").expect("what the four bind");
        let (second, third) = either(shared, "\n#if PASS == 2 || PASS == 10\n");
        let (_, listed) = source.split_once("\n#if PASS == 10 || PASS == 11\n").expect("the part of programs 10 and 11");
        let (tenth, eleventh) = either(listed, "\n#if PASS == 10\n");
        for (pass, own, list) in [
            (&PASSES[2], &second, None),
            (&PASSES[3], &third, None),
            (&PASSES[4], &third, None),
            (&WIDE_PASSES[1], &second, Some(&tenth)),
            (&WIDE_PASSES[2], &third, Some(&eleventh)),
            (&WIDE_PASSES[3], &third, Some(&eleventh)),
        ] {
            let more = usize::from(list.is_some());
            assert_eq!(count(both, 't') + count(own, 't') + more, pass.reads.len(), "program {} reads", pass.program);
            assert_eq!(count(both, 'u') + count(own, 'u'), pass.writes.len(), "program {} writes", pass.program);
            if let Some(list) = list {
                assert!(list.contains(&format!("t_list : register(t{})", pass.reads.len() - 1)), "program {}: its list", pass.program);
                assert_eq!(pass.reads.last(), Some(&Of::Own(LIST)));
            }
        }
        assert_eq!(count(part(TEXEL).split("float4 main(").next().unwrap_or_default(), 't'), DRAWN.len());
        // (The others that draw take theirs from the same table.)
        for (program, name, of) in [
            (SQUARE, "t_cell", Of::Own(CELL)),
            (SQUARE, "t_high", Of::Own(HIGH)),
            (PLAIN, "t_plane", Of::Plane),
            (PICTURE, "t_picture", Of::Plane),
        ] {
            let at = DRAWN.iter().position(|drawn| *drawn == of).expect("it is drawn from");
            assert!(part(program).contains(&format!("{name} : register(t{at})")), "program {program}: {name}");
        }
    }

    /// The numbers the programs name themselves.
    #[test]
    fn the_programs_and_the_layer_have_the_same_numbers() {
        let number = |name: &str| {
            let (_, rest) = SOURCE.split_once(&format!("#define {name} ")).unwrap_or_else(|| panic!("no {name}"));
            rest.split_whitespace().next().unwrap_or_default().to_owned()
        };
        assert_eq!(number("MOST_TILES"), MOST_TILES.to_string());
        assert_eq!(number("NOTHING_BEFORE"), format!("{NOTHING_BEFORE}u"));
        assert_eq!(number("AS_IT_IS"), format!("{AS_IT_IS}u"));
        assert_eq!(number("NO_TILE"), format!("{NO_TILE:#x}u"));
        assert!(SOURCE.contains(&format!("(g_shown.x + {}) / {SQUARE_SIDE}", SQUARE_SIDE - 1)));
        assert_eq!(MOST_TILES % 64, 0);
    }

    #[test]
    fn the_constants_follow_the_window() {
        let now = given([1920, 1080], 0.25, 0);
        assert_eq!((now.shown, now.cells, now.tiles), ([1920, 1080], [240, 135], [120, 68]));
        assert_eq!((now.share, now.flags), (0.25, 0));
        // Whole tiles, whatever is left of the last ones.
        assert_eq!((side_of(Size::Fours, [1920, 1080]), side_of(Size::Twos, [1366, 768])), ([480, 272], [172, 96]));
        assert_eq!(groups_of(Groups::Tiles, [1920, 1080]), [120, 68]);
        assert_eq!(groups_of(Groups::ManyCells, [1920, 1080]), [30, 17]);
        assert_eq!(groups_of(Groups::Listed, [1920, 1080]), [12, 1]);
        assert_eq!(groups_of(Groups::EachListed, [1920, 1080]), [768, 1]);
        assert_eq!(groups_of(Groups::ListedCells, [1920, 1080]), [3072, 1]);
        assert_eq!([squares_of([1920, 1080]), squares_of([64, 65])], [30 * 17, 2]);
    }

    /// The goal: at most 24 MB in a window of 1920x1080.
    #[test]
    fn it_takes_little_of_the_card() {
        assert!(bytes([1920, 1080]) < 24 << 20, "{} KB", bytes([1920, 1080]) >> 10);
    }
}
