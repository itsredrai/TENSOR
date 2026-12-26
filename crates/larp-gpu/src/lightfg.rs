//! TENSOR's own frame generation: one to five pictures between two of the title's, made of both, of the title's motion
//! vectors, of its depth and of the way its camera went. For cards on which the others cost too much or do not run at all: no
//! optical flow, no library of a vendor's.
//!
//! The programs are `lightfg.hlsl`, one for each pass. What a pass reads and writes, how often it runs and at what size, and
//! what the textures between the passes are stands in one table ([`PASSES`], [`OWN`]): the barriers, the views, the clears and
//! the textures all follow from it. The file of the programs says the same in its lines `//@`, by which the bench runs them; a
//! test holds the two together ([`Plan`]). The pictures are shown by [`crate::lightshow`], which also says on which queue this is
//! recorded.
//!
//! The programs in use are [`together`]'s, which make the pictures of a pair together: what a place looks like in both of the
//! title's is read once for them. `lightfg.hlsl` is where they come from, and makes one after the other. It is compiled in less than
//! half the time, and so comes first: the others are made behind it in time nobody else wants, and take over when they are there.
//!
//! Of what stands still the camera alone tells where it was, by a matrix ([`View::picture_to_picture_of`]); the title's vector
//! counts for what moves by itself. Where the title gives no camera the matrices are of one that stood still: whatever went
//! anywhere in the picture then moved by itself.
//!
//! The passes work on a grid of pixels: as many as the title draws, or fewer where it draws more than they have numbers for or
//! than a small card should pay for ([`grid`]). The first pass brings the title's depth and vectors to it, and no other reads
//! them: it may run in the title's own list, where its upscaler is ([`crate::lightshow::first`]).
//!
//! `LARP_LIGHTFG_HLSL=<file>` takes the programs from a file and again whenever it changes, for the bench; its table has to be
//! the one here. `LARP_LIGHTFG_TOGETHER=0` takes the programs of one picture at a time, `LARP_LIGHTFG_LEAN=0` the programs and
//! the grid as they were before those ([`before`]). `LARP_LIGHTFG_GRID=<pixels>`
//! is the most the grid may have. `LARP_LIGHTFG_CAMERA=0` does without the camera ([`crate::live`]).

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::{Instant, SystemTime};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_IDLE, THREAD_PRIORITY_NORMAL};

use crate::dlssfg::View;
use crate::host::transition;
use crate::light::{near_plane, read_as, read_view, written_view};

mod before;
mod together;

static CAMERA: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_CAMERA", true);
/// `LARP_LIGHTFG_RELIGHT=0`: a place that one picture shows in another light than the made one has is not mended.
static RELIGHT: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_RELIGHT", true);
/// `LARP_LIGHTFG_UNTOLD=1`: beside what moves, what one picture alone shows is darkened, to an eighth at the most, also
/// where nothing told that a shadow goes with the mover, as it was.
static UNTOLD: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_UNTOLD", false);
/// `LARP_LIGHTFG_METRES=0`: a thing goes evenly on the screen from one of the title's pictures to the next, as it did before. Else it
/// goes evenly in metres: the nearer it is, the faster on the screen, as the road beside a fast car does
static METRES: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_METRES", true);
/// `LARP_LIGHTFG_LEAN=0`: the programs as they were, which take the card a half longer.
static LEAN: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_LEAN", true);
/// `LARP_LIGHTFG_TOGETHER=0`: the lean programs, which make one picture at a time, instead of those that make a pair's together.
static TOGETHER: crate::live::Live = crate::live::Live::new("LARP_LIGHTFG_TOGETHER", true);

/// What a pass runs over and a texture has the size of: all of it, or a part of each side, rounded up.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Size {
    /// The grid's.
    Drawn,
    /// The picture's.
    Shown,
    /// The grid for every picture made at once: the groups of one piece of it stand beside each other.
    Every,
    /// So many numbers: a buffer's.
    Numbers(u32),
    /// As many groups as this one of [`OWN`], a buffer, says in its numbers from the second on.
    Listed(usize, u32),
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
    /// Once for all that are made at once.
    All,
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
    /// The picture to make, or all that are made at once: u0, u1, ...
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

/// The programs, one to a pass, with the passes in their order and the textures between them.
struct Plan {
    source: &'static str,
    own: &'static [Own],
    passes: &'static [Pass],
    /// The most pictures they make at once.
    at_once: usize,
    /// Those of `own` with a layer for each of these.
    layered: &'static [usize],
    /// Those that are no textures but buffers of whole numbers.
    lists: &'static [usize],
}

/// Which programs a set of textures is for.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Which {
    Together,
    Lean,
    Before,
}

impl Which {
    fn plan(self) -> &'static Plan {
        match self {
            Which::Together => &together::PLAN,
            Which::Lean => &PLAN,
            Which::Before => &before::PLAN,
        }
    }

    /// How many pictures these programs make at once where `asked` are wanted to a pair. Where that is more than they can, the
    /// rest goes behind them, and all are parted evenly: four are two and two, for what lies between the passes is there for
    /// each of those made at once.
    pub(crate) fn at_once(self, asked: u32) -> usize {
        let (asked, most) = (asked.max(1), self.plan().at_once as u32);
        asked.div_ceil(asked.div_ceil(most)) as usize
    }
}

static PLAN: Plan = Plan { source: include_str!("lightfg.hlsl"), own: &OWN, passes: &PASSES, at_once: 1, layered: &[], lists: &[] };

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
const WENT: usize = 8;
const SINCE: usize = 9;
const GOING: usize = 10;
const GONE: usize = 11;
const RIM: usize = 12;
const DULL: usize = 13;
const THROWN: usize = 14;
const STIRS: usize = 15;
const FOUND: usize = 16;
const OFF: usize = 17;
const FROM: usize = 18;
const SIDE: usize = 19;
const ROUGH: usize = 20;
const OWN: [Own; 21] = [
    Own { name: "thing", format: DXGI_FORMAT_R16_FLOAT, size: Size::Drawn, part: 1, turns: true, cleared: false },
    Own { name: "way", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "mover", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "spot", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "near", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "votes", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "cast", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "back", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "went", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "since", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "going", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "gone", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "rim", format: DXGI_FORMAT_R8G8B8A8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "dull", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 2, turns: true, cleared: false },
    Own { name: "thrown", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "stirs", format: DXGI_FORMAT_R8_UNORM, size: Size::Drawn, part: 8, turns: false, cleared: true },
    Own { name: "found", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "off", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "from", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "side", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "rough", format: DXGI_FORMAT_R8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: true },
];
const PASSES: [Pass; 13] = [
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 1,
        reads: &[Of::Depth, Of::Vectors],
        writes: &[Of::Own(THING), Of::Own(WAY)],
    },
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY), Of::Now],
        writes: &[Of::Own(MOVER), Of::Own(SPOT), Of::Own(DULL)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(MOVER), Of::Own(SPOT)],
        writes: &[Of::Own(NEAR)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY), Of::Own(MOVER)],
        writes: &[Of::Own(BACK)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY), Of::Own(BACK)],
        writes: &[Of::Own(WENT)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(WENT), Of::OwnBefore(MOVER)],
        writes: &[Of::Own(SINCE)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(WAY),
            Of::Own(MOVER),
            Of::OwnBefore(MOVER),
            Of::Own(BACK),
            Of::Own(SINCE),
        ],
        writes: &[Of::Own(GOING), Of::Own(GONE), Of::Own(RIM)],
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
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE), Of::Own(RIM)],
        writes: &[Of::Own(THROWN), Of::Own(STIRS)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THROWN), Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE), Of::Own(STIRS)],
        writes: &[Of::Own(FOUND), Of::Own(OFF)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[
            Of::Own(DULL),
            Of::OwnBefore(DULL),
            Of::Own(FOUND),
            Of::Own(OFF),
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(CAST),
            Of::Own(RIM),
        ],
        writes: &[Of::Own(FROM), Of::Own(SIDE), Of::Own(ROUGH)],
    },
    Pass {
        when: When::Picture,
        size: Size::Shown, part: 1,
        reads: &[Of::Now, Of::Was, Of::Own(FROM), Of::Own(SIDE), Of::Own(ROUGH)],
        writes: &[Of::Made],
    },
];
// </table>

/// Every program runs in groups of 8 x 8.
const GROUP: u32 = 8;

/// The views of a pass: as many as the pass with the most reads and writes.
const READ: u32 = 14;
const WRITTEN: u32 = 4;
const TABLE: u32 = READ + WRITTEN;

/// Pictures whose views last until their lists have run.
const RING: u32 = 64;
/// The most passes a plan has, and the views of a recording of them.
const MOST_PASSES: u32 = 18;
const PAIR: u32 = MOST_PASSES * TABLE;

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

/// The most pictures any programs make at once.
const AT_ONCE: usize = 3;

/// What is each picture's own of those made at once: how many there are, how far each is on the way, and its [`pace`].
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
struct Every {
    count: u32,
    spare: [u32; 3],
    shares: [[f32; 4]; AT_ONCE],
    paces: [[f32; 4]; AT_ONCE],
}

/// A buffer of constants begins at so many bytes, and is as long.
const EVERY: u32 = 256;
const _: () = assert!(size_of::<Every>() <= EVERY as usize);

/// [`Given::flags`]: the matrices are not of the title's camera; there is no older frame (the programs need neither, so far);
/// [`RELIGHT`] is off; [`UNTOLD`] is on; [`METRES`] is off.
const NO_CAMERA: u32 = 1;
const NOTHING_BEFORE: u32 = 4;
const NO_RELIGHT: u32 = 8;
const SHADE_UNTOLD: u32 = 16;
const ON_THE_SCREEN: u32 = 32;

/// The way of a camera that stood still.
const STILL: [[f32; 4]; 4] = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0]];
/// The [`pace`] of what goes evenly on the screen.
const EVENLY: [f32; 4] = [0.0, 0.0, 1.0, 0.0];

/// The most pixels of the grid: the number of one takes 21 bits in the programs.
const MOST: u64 = (1 << 21) - 1;
/// And on a card of less than 5 GB: a title that draws 1478x831 pays 45 MB instead of 77 for the passes and two thirds of their
/// time, and the pictures look the same.
const MOST_ON_A_SMALL_CARD: u64 = 720_000;
/// The lean programs there: 862x480 of a title that draws 1120x624. Next to the pictures between that the title itself drew
/// they lose a tenth of a decibel by it, and a fourth of their time.
const LEAN_ON_A_SMALL_CARD: u64 = 414_000;

/// The grid of a title that draws at `drawn`, on this card.
pub(crate) fn grid(which: Which, drawn: [u32; 2]) -> [u32; 2] {
    static ASKED: OnceLock<Option<u64>> = OnceLock::new();
    let asked = ASKED.get_or_init(|| std::env::var("LARP_LIGHTFG_GRID").ok().and_then(|v| v.trim().parse().ok()).filter(|&most| most > 0));
    let most = asked.unwrap_or_else(|| match which {
        _ if !crate::room::for_this_card() => MOST,
        Which::Together | Which::Lean => LEAN_ON_A_SMALL_CARD,
        Which::Before => MOST_ON_A_SMALL_CARD,
    });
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

/// Of what stands still: `(u, v, 1, 1 / metres)` in the picture made `share` of the way from now to was, times this and times
/// `share`, is how much of its way on the screen it has gone by then. The camera is taken to go evenly, so its matrix on the way
/// is that share of `to_was` ([`Given::to_was`]); and a thing has gone the more of its way, the farther off it is in was than then.
fn pace(to_was: &[[f32; 4]; 4], share: f32) -> [f32; 4] {
    let (share, m) = (f64::from(share), to_was.map(|row| row.map(f64::from)));
    let [a, b, c] = [0, 1, 2].map(|i| [0, 1, 2].map(|j| share * m[i][j] + if i == j { 1.0 - share } else { 0.0 }));
    let cross = |a: [f64; 3], b: [f64; 3]| [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    let dot = |a: [f64; 3], b: [f64; 3]| a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    // (What the rows a, b and c take to how many times farther off each of them is in was.)
    let (bc, ca, ab) = (cross(b, c), cross(c, a), cross(a, b));
    let by = [0, 1, 2].map(|j| (m[0][2] * bc[j] + m[1][2] * ca[j] + m[2][2] * ab[j]) / dot(a, bc));
    let pace = [by[0], by[1], by[2], m[3][2] - share * dot([m[3][0], m[3][1], m[3][2]], by)].map(|v| v as f32);
    if pace.iter().all(|v| v.is_finite()) { pace } else { EVENLY }
}

/// `given`: that of the pair. `shares`: as there, one for each picture, no more than [`AT_ONCE`].
fn every(given: &Given, shares: &[f32]) -> Every {
    let mut every = Every { count: shares.len() as u32, spare: [0; 3], shares: [[0.0; 4]; AT_ONCE], paces: [EVENLY; AT_ONCE] };
    for (at, &share) in shares.iter().enumerate() {
        every.shares[at][0] = share;
        if given.flags & ON_THE_SCREEN == 0 {
            every.paces[at] = pace(&given.to_was, share);
        }
    }
    every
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
        flags: [
            (views.is_none(), NO_CAMERA),
            (was.is_none(), NOTHING_BEFORE),
            (!RELIGHT.on(), NO_RELIGHT),
            (UNTOLD.on(), SHADE_UNTOLD),
            (!METRES.on(), ON_THE_SCREEN),
        ]
        .into_iter()
        .fold(0, |flags, (is, flag)| if is { flags | flag } else { flags }),
        spare0: 0,
        spare: [now.view.map_or(0.0, |view| (view.fov / 2.0).tan()), 0.0],
        to_was,
        to_now,
        told: now.drawn,
    }
}

fn side_of(size: Size, part: u32, grid: [u32; 2], shown: [u32; 2]) -> [u32; 2] {
    match size {
        Size::Drawn | Size::Every => grid,
        Size::Shown => shown,
        Size::Numbers(count) => [count, 1],
        Size::Listed(..) => [0; 2],
    }
    .map(|side| side.div_ceil(part))
}

/// The table as the lines `//@` of the programs' file have it.
fn table(plan: &Plan) -> Vec<String> {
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
        DXGI_FORMAT_R8G8_SNORM => "rg8s",
        DXGI_FORMAT_R8_UINT => "r8u",
        DXGI_FORMAT_R16_UINT => "r16u",
        DXGI_FORMAT_R10G10B10A2_UNORM => "rgb10",
        DXGI_FORMAT_R8_UNORM => "r8",
        _ => "?",
    };
    let sized = |size, part| {
        let of = match size {
            Size::Drawn => "drawn".to_owned(),
            Size::Shown => "shown".to_owned(),
            Size::Every => "drawn*".to_owned(),
            Size::Numbers(count) => count.to_string(),
            Size::Listed(at, 0) => format!("@{}", plan.own[at].name),
            Size::Listed(at, from) => format!("@{}+{from}", plan.own[at].name),
        };
        if part == 1 { of } else { format!("{of}/{part}") }
    };
    let name = |of: &Of| match *of {
        Of::Depth => "depth".to_owned(),
        Of::Vectors => "vectors".to_owned(),
        Of::Now => "now".to_owned(),
        Of::Was => "was".to_owned(),
        Of::Made => if plan.at_once > 1 { "made*" } else { "made" }.to_owned(),
        Of::Own(at) => plan.own[at].name.to_owned(),
        Of::OwnBefore(at) => format!("{}.was", plan.own[at].name),
    };
    let names = |of: &[Of]| of.iter().map(name).collect::<Vec<_>>().join(" ");
    let own = plan.own.iter().enumerate().map(|(at, own)| {
        let (keep, clear) = (if own.turns { " keep" } else { "" }, if own.cleared { " clear" } else { "" });
        let each = if plan.layered.contains(&at) { " each" } else { "" };
        if plan.lists.contains(&at) {
            return format!("buf {} {}{keep}{clear}{each}", own.name, sized(own.size, own.part));
        }
        format!("tex {} {} {}{keep}{clear}{each}", own.name, format(own.format), sized(own.size, own.part))
    });
    let passes = plan.passes.iter().enumerate().map(|(number, pass)| {
        let when = match pass.when {
            When::Frame => "first",
            When::Pair => "pair",
            When::Picture => "each",
            When::All => "all",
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
        DXGI_FORMAT_R16_FLOAT | DXGI_FORMAT_R8G8_UNORM | DXGI_FORMAT_R8G8_SNORM | DXGI_FORMAT_R16_UINT => 2,
        DXGI_FORMAT_R8_UNORM | DXGI_FORMAT_R8_UINT => 1,
        _ => 4,
    }
}

/// What the textures of a size take of the card: those between the passes, for so many pictures `at_once`, and the two pictures.
pub(crate) fn bytes(which: Which, grid: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT, at_once: usize) -> [u64; 2] {
    let of = |size: [u32; 2], format| u64::from(size[0]) * u64::from(size[1]) * texel(format);
    let plan = which.plan();
    let many = |at: usize| if plan.own[at].turns { 2 } else { 1 } * if plan.layered.contains(&at) { at_once as u64 } else { 1 };
    let small = plan.own.iter().enumerate().map(|(at, own)| of(side_of(own.size, own.part, grid, shown), own.format) * many(at)).sum();
    [small, 2 * of(shown, format)]
}

/// What the programs are recorded with.
pub(crate) struct Programs {
    plan: &'static Plan,
    views: ID3D12DescriptorHeap,
    /// The same views where the processor reads them: a clear asks for both.
    clear: ID3D12DescriptorHeap,
    step: u32,
    next: AtomicU32,
    root: ID3D12RootSignature,
    /// Groups by a buffer's numbers ([`Size::Listed`]).
    listed: ID3D12CommandSignature,
    /// [`Every`] of the recordings whose lists may still run, [`EVERY`] bytes for each, and where the processor writes it.
    every: (ID3D12Resource, *mut u8),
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

/// The kinds of programs ([`Which`]): those somebody has asked for, and what came of it.
struct Kinds<T: 'static> {
    asked: [AtomicBool; 3],
    made: [OnceLock<Result<T, String>>; 3],
}

static PROGRAMS: Kinds<Programs> = Kinds::new();

impl<T: Send + Sync + 'static> Kinds<T> {
    const fn new() -> Kinds<T> {
        Kinds { asked: [const { AtomicBool::new(false) }; 3], made: [const { OnceLock::new() }; 3] }
    }

    fn of(&self, which: Which) -> Option<&Result<T, String>> {
        self.made[which as usize].get()
    }

    /// Has `make` make those of `kinds` nobody has asked for yet, one kind behind the other on a thread of their own: the compiler
    /// takes some frames' time, and this is asked from the title's present.
    fn ask(&'static self, kinds: &[Which], make: fn(Which) -> Option<Result<T, String>>) {
        let kinds: Vec<_> = kinds.iter().copied().filter(|&which| !self.asked[which as usize].swap(true, Relaxed)).collect();
        if kinds.is_empty() {
            return;
        }
        let these = kinds.clone();
        let work = move || {
            for which in these {
                if let Some(made) = make(which) {
                    let _ = self.made[which as usize].set(made);
                }
            }
        };
        if std::thread::Builder::new().name("larp-lightfg-programs".into()).spawn(work).is_err() {
            for which in kinds {
                let _ = self.made[which as usize].set(Err("no thread to make its programs on".to_owned()));
            }
        }
    }

    /// The programs to go by where the `wanted` ones are asked for ([`chosen`]), which has them made. Ahead of those that make a
    /// pair's pictures together come the lean ones: they are there in less than half the time, and stand for the others until then,
    /// or for good.
    fn go_by(&'static self, wanted: Which, make: fn(Which) -> Option<Result<T, String>>) -> Which {
        let kinds: &[Which] = match wanted {
            Which::Together => &[Which::Lean, Which::Together],
            Which::Lean => &[Which::Lean],
            Which::Before => &[Which::Before],
        };
        self.ask(kinds, make);
        chosen(wanted, |which| self.of(which).map(Result::is_ok))
    }
}

/// The programs of a kind, for this card. `None`: there is no card.
fn made(which: Which) -> Option<Result<Programs, String>> {
    let host = crate::host::host()?;
    let began = Instant::now();
    let made = Programs::new(&host.device, which).map_err(|e| format!("its programs were not made ({e})"));
    match (&made, which) {
        (Ok(_), _) => tracing::info!(?which, ms = began.elapsed().as_millis() as u64, "TENSOR frame generation: its programs are made"),
        (Err(why), Which::Together) => tracing::warn!("TENSOR frame generation: a pair's pictures are made one by one, for together {why}"),
        // (Said where it goes off for that.)
        (Err(_), _) => {}
    }
    Some(made)
}

/// The programs of `which`, if they are there. The first question has them made.
pub(crate) fn programs(which: Which) -> Option<&'static Result<Programs, String>> {
    PROGRAMS.ask(&[which], made);
    PROGRAMS.of(which)
}

/// The programs to go by: those [`LEAN`] and [`TOGETHER`] ask for, or others in their place.
pub(crate) fn which() -> Which {
    let wanted = match (LEAN.on(), TOGETHER.on()) {
        (false, _) => Which::Before,
        (true, false) => Which::Lean,
        (true, true) => Which::Together,
    };
    PROGRAMS.go_by(wanted, made)
}

/// The programs to go by where the `wanted` ones are asked for: those, and until they are there others that are. `made` says of a
/// kind whether it was made, and `None` as long as that is not known. Where the ones that make a pair's pictures together were not
/// made, as on a card that cannot run them, the lean ones they come from stand for them, also while those are being made.
fn chosen(wanted: Which, made: impl Fn(Which) -> Option<bool>) -> Which {
    let wanted = if wanted == Which::Together && made(wanted) == Some(false) { Which::Lean } else { wanted };
    let there = |which: &Which| made(*which) == Some(true);
    [wanted, Which::Together, Which::Lean, Which::Before].into_iter().find(there).unwrap_or(wanted)
}

/// Whether the programs are there, or why they will not be ([`programs`]).
pub(crate) fn ready() -> Option<Result<(), String>> {
    programs(which()).map(|made| made.as_ref().map(|_| ()).map_err(Clone::clone))
}

fn compile(source: &str, pass: usize) -> windows::core::Result<Vec<u8>> {
    use windows::core::s;
    crate::host::compile(&format!("#define PASS {pass}\n{source}"), s!("main"), s!("cs_5_1"))
}

/// Whether a program may read a texture that it writes, of the kinds the passes of a picture go on with.
fn reads_what_it_writes(device: &ID3D12Device) -> bool {
    [DXGI_FORMAT_R16G16B16A16_FLOAT, DXGI_FORMAT_R16G16_FLOAT].into_iter().all(|format| {
        let mut can = D3D12_FEATURE_DATA_FORMAT_SUPPORT { Format: format, ..Default::default() };
        let bytes = size_of::<D3D12_FEATURE_DATA_FORMAT_SUPPORT>() as u32;
        // SAFETY: a plain query into a structure of the size given.
        let asked = unsafe { device.CheckFeatureSupport(D3D12_FEATURE_FORMAT_SUPPORT, (&raw mut can).cast(), bytes) };
        asked.is_ok() && can.Support2.0 & D3D12_FORMAT_SUPPORT2_UAV_TYPED_LOAD.0 != 0
    })
}

/// As long as this is there its thread runs only where nobody else wants the processor.
struct Idle;

impl Idle {
    fn begin() -> Idle {
        // SAFETY: the calling thread's own priority.
        let _ = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_IDLE) };
        Idle
    }
}

impl Drop for Idle {
    fn drop(&mut self) {
        // SAFETY: as above.
        let _ = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_NORMAL) };
    }
}

/// The programs of `source` for this card. `waits`: there is time for it, and the compiler's work gives way to everybody else's.
fn make(device: &ID3D12Device, root: &ID3D12RootSignature, plan: &Plan, source: &str, waits: bool) -> windows::core::Result<All> {
    if table_of(source) != table(plan) {
        return Err(windows::core::Error::new(windows::Win32::Foundation::E_INVALIDARG, "its table is not the layer's"));
    }
    if plan.at_once > 1 && !reads_what_it_writes(device) {
        return Err(windows::core::Error::new(windows::Win32::Foundation::E_NOTIMPL, "the card does not read what a program wrote"));
    }
    let codes = {
        let _idle = waits.then(Idle::begin);
        (0..plan.passes.len()).map(|pass| compile(source, pass)).collect::<windows::core::Result<Vec<_>>>()?
    };
    // (Not the driver's: a thread of the title's may stand in line for something of its that this one holds.)
    let one = |code: Vec<u8>| {
        // SAFETY: the description points at the live code and root signature.
        unsafe {
            device.CreateComputePipelineState::<ID3D12PipelineState>(&D3D12_COMPUTE_PIPELINE_STATE_DESC {
                pRootSignature: std::mem::transmute_copy(root),
                CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
                ..Default::default()
            })
        }
    };
    codes.into_iter().map(one).collect()
}

impl Programs {
    fn new(device: &ID3D12Device, which: Which) -> windows::core::Result<Programs> {
        let plan = which.plan();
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
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_CBV,
                Anonymous: D3D12_ROOT_PARAMETER_0 { Descriptor: D3D12_ROOT_DESCRIPTOR { ShaderRegister: 1, RegisterSpace: 0 } },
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
            let argument = D3D12_INDIRECT_ARGUMENT_DESC { Type: D3D12_INDIRECT_ARGUMENT_TYPE_DISPATCH, ..Default::default() };
            let mut listed: Option<ID3D12CommandSignature> = None;
            let groups = D3D12_COMMAND_SIGNATURE_DESC { ByteStride: 12, NumArgumentDescs: 1, pArgumentDescs: &argument, NodeMask: 0 };
            device.CreateCommandSignature(&groups, None::<&ID3D12RootSignature>, &mut listed)?;
            let upload = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_UPLOAD, ..Default::default() };
            let every = buffer(device, &upload, u64::from(RING * EVERY), D3D12_RESOURCE_FLAG_NONE, D3D12_RESOURCE_STATE_GENERIC_READ)?;
            let mut there = std::ptr::null_mut();
            every.Map(0, Some(&D3D12_RANGE { Begin: 0, End: 0 }), Some(&mut there))?;
            let from = file().and_then(|file| stamp(file));
            let named = file().and_then(|file| std::fs::read_to_string(file).ok());
            // (Others make the pictures meanwhile.)
            let waits = which == Which::Together;
            let all = match named.as_deref().map(|named| make(device, &root, plan, named, waits)) {
                Some(Ok(all)) => all,
                Some(Err(e)) => {
                    tracing::warn!("TENSOR frame generation: the file's programs were not made, its own are used ({e})");
                    make(device, &root, plan, plan.source, waits)?
                }
                None => make(device, &root, plan, plan.source, waits)?,
            };
            Ok(Programs {
                views: heap(D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE)?,
                clear: heap(D3D12_DESCRIPTOR_HEAP_FLAG_NONE)?,
                plan,
                step: device.GetDescriptorHandleIncrementSize(kind),
                next: AtomicU32::new(0),
                root,
                listed: listed.ok_or_else(windows::core::Error::empty)?,
                every: (every, there.cast()),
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
                match std::fs::read_to_string(file).map_err(windows::core::Error::from).and_then(|s| make(device, &self.root, self.plan, &s, false)) {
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
    which: Which,
    pub(crate) grid: [u32; 2],
    pub(crate) shown: [u32; 2],
    pub(crate) format: DXGI_FORMAT,
    /// The title's picture before this one, without its interface ([`PAST_REST`]).
    pub(crate) past: ID3D12Resource,
    /// The generated one ([`MADE_REST`]).
    pub(crate) made: ID3D12Resource,
    /// How many pictures can be made at once.
    pub(crate) at_once: usize,
    /// By [`Plan::own`]; the second only of those that take turns.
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
    layers: usize,
) -> windows::core::Result<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(size[0]),
        Height: size[1],
        DepthOrArraySize: layers as u16,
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

/// A buffer of so many bytes.
fn buffer(
    device: &ID3D12Device,
    heap: &D3D12_HEAP_PROPERTIES,
    bytes: u64,
    flags: D3D12_RESOURCE_FLAGS,
    state: D3D12_RESOURCE_STATES,
) -> windows::core::Result<ID3D12Resource> {
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: bytes,
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: flags,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain creation of a buffer.
    unsafe { device.CreateCommittedResource(heap, D3D12_HEAP_FLAG_NONE, &desc, state, None, &mut made)? };
    let made = made.ok_or_else(windows::core::Error::empty)?;
    crate::hostmem::committed(crate::hostmem::Pool::FrameGen, heap, &made);
    Ok(made)
}

/// How a program reads and writes one of its own that has `layers`: `None`, it is a buffer of so many whole numbers.
fn views_of(format: DXGI_FORMAT, layers: Option<u32>, numbers: u32) -> (D3D12_SHADER_RESOURCE_VIEW_DESC, D3D12_UNORDERED_ACCESS_VIEW_DESC) {
    let (mut read, mut written) = (read_view(format), written_view(format));
    if let Some(layers) = layers {
        read.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2DARRAY;
        read.Anonymous.Texture2DArray = D3D12_TEX2D_ARRAY_SRV { MipLevels: 1, ArraySize: layers, ..Default::default() };
        written.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2DARRAY;
        written.Anonymous.Texture2DArray = D3D12_TEX2D_ARRAY_UAV { ArraySize: layers, ..Default::default() };
    } else {
        read.ViewDimension = D3D12_SRV_DIMENSION_BUFFER;
        read.Anonymous.Buffer = D3D12_BUFFER_SRV { NumElements: numbers, ..Default::default() };
        written.ViewDimension = D3D12_UAV_DIMENSION_BUFFER;
        written.Anonymous.Buffer = D3D12_BUFFER_UAV { NumElements: numbers, ..Default::default() };
    }
    (read, written)
}

/// Where a finished picture waits for its time, in the common state. The passes can write it, and it is a target of draws:
/// whoever puts one in use or lets go of one has the views of targets made anew ([`crate::host::invalidate_target_views`]),
/// which go by the address.
pub(crate) fn waiting(device: &ID3D12Device, shown: [u32; 2], format: DXGI_FORMAT) -> windows::core::Result<ID3D12Resource> {
    crate::room::for_many(bytes(Which::Lean, [1, 1], shown, format, 1)[1] / 2);
    let written = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
    texture(device, shown, format, written, D3D12_RESOURCE_STATE_COMMON, 1)
}

impl Textures {
    pub(crate) fn new(
        device: &ID3D12Device,
        which: Which,
        grid: [u32; 2],
        shown: [u32; 2],
        format: DXGI_FORMAT,
        at_once: usize,
    ) -> windows::core::Result<Textures> {
        crate::room::for_many(bytes(which, grid, shown, format, at_once).iter().sum());
        let written = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        let plan = which.plan();
        let own = plan
            .own
            .iter()
            .enumerate()
            .map(|(at, own)| {
                let (size, layers) = (side_of(own.size, own.part, grid, shown), if plan.layered.contains(&at) { at_once } else { 1 });
                let one = || {
                    if plan.lists.contains(&at) {
                        // (A buffer begins every list of commands in the common state, whatever it was left in, and becomes what the
                        // first command makes of it.)
                        let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
                        let bytes = u64::from(size[0]) * u64::from(size[1]) * layers as u64 * 4;
                        return buffer(device, &heap, bytes, written, D3D12_RESOURCE_STATE_COMMON);
                    }
                    texture(device, size, own.format, written, MADE_REST, layers)
                };
                Ok([Some(one()?), if own.turns { Some(one()?) } else { None }])
            })
            .collect::<windows::core::Result<Vec<_>>>()?;
        Ok(Textures {
            which,
            grid,
            shown,
            format,
            past: texture(device, shown, format, D3D12_RESOURCE_FLAG_NONE, PAST_REST, 1)?,
            made: texture(device, shown, format, written, MADE_REST, 1)?,
            at_once,
            own,
        })
    }

    pub(crate) fn fit(&self, which: Which, grid: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT, at_once: usize) -> bool {
        (self.which, self.grid, self.shown, self.format, self.at_once) == (which, grid, shown, format, at_once)
    }

    /// Whether pictures of these sizes can be made with them, if by other programs or fewer at once than somebody asks for.
    pub(crate) fn serve(&self, grid: [u32; 2], shown: [u32; 2], format: DXGI_FORMAT) -> bool {
        (self.grid, self.shown, self.format) == (grid, shown, format) && matches!(PROGRAMS.of(self.which), Some(Ok(_)))
    }

    /// The texture `of` names for the frame of number `turn`, among ours.
    fn own(&self, of: Of, turn: usize) -> Option<&ID3D12Resource> {
        let (at, turn) = match of {
            Of::Own(at) => (at, turn),
            Of::OwnBefore(at) => (at, turn + 1),
            _ => return None,
        };
        let pair = self.own.get(at)?;
        pair[if self.which.plan().own[at].turns { turn % 2 } else { 0 }].as_ref()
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

/// Records the passes into `list`, an open direct list: `title`, the title's depth and vectors, readable by compute programs,
/// `now` too (viewed as `textures.format`), `textures` in their states of rest, in which they are left. `was` is the frame
/// before, if `textures.past` is its picture and it was recorded here with the `turn` before this one (they are counted);
/// without it only what the next frame reads is written, and no picture is made. `shares` as [`given`] has one: of one picture, or
/// of as many as `textures` are for at once. For other pictures of the same two frames this is recorded `again`, behind the first,
/// with the same `turn`: then only the passes of a picture are. The pictures go into `made`, textures as [`Textures::made`] or
/// [`waiting`] makes them, in [`MADE_REST`].
///
/// Without `now` the first pass alone is recorded, without `title` all but it: the two make the same as one with both, if
/// `told`, `was` and `turn` are the same.
///
/// False: the programs are not there and nothing was recorded.
#[allow(clippy::too_many_arguments)]
pub(crate) fn record(
    device: &ID3D12Device,
    list: &ID3D12GraphicsCommandList,
    textures: &Textures,
    title: Option<(&ID3D12Resource, &ID3D12Resource)>,
    now: Option<&ID3D12Resource>,
    told: &Told,
    was: Option<&Told>,
    shares: &[f32],
    turn: usize,
    again: bool,
    made: &[&ID3D12Resource],
) -> bool {
    let Some(Ok(programs)) = PROGRAMS.of(textures.which) else { return false };
    let Plan { own, passes, layered, lists, .. } = *programs.plan;
    if shares.is_empty() || shares.len() > textures.at_once || made.len() != shares.len() {
        return false;
    }
    let given = given(told, was, shares[0], textures.grid);
    let place = programs.next.fetch_add(1, Relaxed) % RING;
    let base = place * PAIR;
    // SAFETY: the buffer stays mapped, and this part of it is of a recording whose list has long run.
    unsafe { programs.every.1.add((place * EVERY) as usize).cast::<Every>().write(every(&given, shares)) };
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
        Of::Depth => title.map(|title| title.0),
        Of::Vectors => title.map(|title| title.1),
        Of::Now => now,
        Of::Was => Some(&textures.past),
        Of::Made => made.first().copied(),
        Of::Own(_) | Of::OwnBefore(_) => textures.own(of, turn),
    };
    // (The title's picture has a format without a type or one of its own family's: read as it is shown.)
    let format = |of: Of, texture: &ID3D12Resource| match of {
        Of::Now | Of::Was | Of::Made => textures.format,
        Of::Own(at) | Of::OwnBefore(at) => own[at].format,
        // SAFETY: a plain query of a live texture.
        _ => read_as(unsafe { texture.GetDesc() }.Format),
    };
    // One of ours that is no plain texture.
    let special = |of: Of| match of {
        Of::Own(at) | Of::OwnBefore(at) if layered.contains(&at) || lists.contains(&at) => {
            let [across, down] = side_of(own[at].size, own[at].part, textures.grid, textures.shown);
            let layers = if layered.contains(&at) { textures.at_once as u32 } else { 1 };
            Some(views_of(own[at].format, (!lists.contains(&at)).then_some(layers), across * down * layers))
        }
        _ => None,
    };
    let all = programs.all(device);
    let mut states = States(Vec::new());
    // SAFETY: an open list; our heaps, root signature and programs live for the process; the textures are live and the
    // caller keeps them until the list has run.
    unsafe {
        list.SetDescriptorHeaps(&[Some(programs.views.clone())]);
        list.SetComputeRootSignature(&programs.root);
        list.SetComputeRoot32BitConstants(0, CONSTANTS, (&raw const given).cast(), 0);
        list.SetComputeRootConstantBufferView(2, programs.every.0.GetGPUVirtualAddress() + u64::from(place * EVERY));
        // What a pass that is left out here keeps for the next frame is of another scene by then: nothing.
        let clears = |o: Of, runs: bool| matches!(o, Of::Own(at) if if runs { own[at].cleared } else { own[at].turns });
        let here: Vec<_> = passes
            .iter()
            .enumerate()
            .filter(|&(number, _)| if number == 0 { title.is_some() } else { now.is_some() })
            .map(|(number, pass)| {
                let runs = match pass.when {
                    When::Frame => !again,
                    When::Pair => !again && was.is_some(),
                    When::Picture | When::All => was.is_some(),
                };
                (base + number as u32 * TABLE, number, pass, runs)
            })
            .filter(|&(_, _, pass, runs)| runs || !again && was.is_none() && pass.writes.iter().any(|&o| clears(o, runs)))
            .collect();
        let slot = |heap: usize, at: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: heap + (at * programs.step) as usize };
        for &(table, _, pass, _) in &here {
            for place in 0..READ {
                let named = pass.reads.get(place as usize).and_then(|&o| of(o).map(|t| (o, t)));
                let plain = || read_view(named.map_or(DXGI_FORMAT_R8_UNORM, |(o, t)| format(o, t)));
                let view = named.and_then(|(o, _)| special(o)).map_or_else(plain, |views| views.0);
                device.CreateShaderResourceView(named.map(|n| n.1), Some(&view), slot(cpu, table + place));
                crate::shows::wrote(slot(cpu, table + place), named.map(|n| n.1), "as frame generation reads it");
            }
            for place in 0..WRITTEN {
                let named = match pass.writes {
                    [Of::Made] => made.get(place as usize).map(|&t| (Of::Made, t)),
                    writes => writes.get(place as usize).and_then(|&o| of(o).map(|t| (o, t))),
                };
                let plain = || written_view(named.map_or(DXGI_FORMAT_R8_UNORM, |(o, t)| format(o, t)));
                let view = named.and_then(|(o, _)| special(o)).map_or_else(plain, |views| views.1);
                for heap in [cpu, clear] {
                    let at = slot(heap, table + READ + place);
                    device.CreateUnorderedAccessView(named.map(|n| n.1), None::<&ID3D12Resource>, Some(&view), at);
                    crate::shows::wrote(at, named.map(|n| n.1), "as frame generation writes it");
                }
            }
        }
        let mut cleared = None;
        for (at, &(table, number, pass, runs)) in here.iter().enumerate() {
            // Ahead of the first pass of its kind all that is cleared for those of that kind, at once: the card runs empty
            // behind each barrier. (Bits of 0, which are the number 0 in every format of the table.)
            if cleared != Some(pass.when) {
                cleared = Some(pass.when);
                let of_its_kind = here[at..].iter().filter(|other| other.2.when == pass.when);
                let named: Vec<_> = of_its_kind
                    .flat_map(|&(table, _, pass, runs)| (table + READ..).zip(pass.writes).filter(move |(_, o)| clears(**o, runs)))
                    .filter_map(|(place, &o)| Some((place, textures.own(o, turn)?)))
                    .collect();
                // (One with layers may have held something of the pair's until then, which was read. And what the pictures made ahead of
                // these wrote in this list may never have been in another state since: the clear goes behind that.)
                let ahead: Vec<_> = named
                    .iter()
                    .filter_map(|&(_, texture)| states.to(texture, MADE_REST).or_else(|| again.then(|| behind_write(texture))))
                    .collect();
                if !ahead.is_empty() {
                    list.ResourceBarrier(&ahead);
                }
                for &(place, texture) in &named {
                    list.ClearUnorderedAccessViewUint(on_card(place), slot(clear, place), texture, &[0; 4], &[]);
                }
                let behind: Vec<_> = named.iter().map(|(_, texture)| behind_write(texture)).collect();
                if !behind.is_empty() {
                    list.ResourceBarrier(&behind);
                }
            }
            if !runs {
                continue;
            }
            // (That it goes by a list is a read of it too, whether or not the program looks into it.)
            let list_of = |size| if let Size::Listed(at, _) = size { Some(Of::Own(at)) } else { None };
            let reads = pass.reads.iter().copied().chain(list_of(pass.size));
            let mut barriers: Vec<_> = reads
                .filter(|o| matches!(o, Of::Own(_) | Of::OwnBefore(_)))
                .filter_map(|o| {
                    let read = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;
                    let listed = matches!(o, Of::Own(at) if lists.contains(&at));
                    states.to(textures.own(o, turn)?, if listed { read | D3D12_RESOURCE_STATE_INDIRECT_ARGUMENT } else { read })
                })
                .collect();
            // (One that goes by a list goes on in what the pass wrote that filled it, and may read that. Two of them one behind the
            // other have places of their own.)
            let by_list = |size| matches!(size, Size::Listed(..));
            let goes_on = by_list(pass.size) && at > 0 && !by_list(here[at - 1].2.size);
            barriers.extend(pass.writes.iter().filter_map(|&o| {
                let texture = textures.own(o, turn)?;
                states.to(texture, MADE_REST).or_else(|| goes_on.then(|| behind_write(texture)))
            }));
            if !barriers.is_empty() {
                list.ResourceBarrier(&barriers);
            }
            list.SetPipelineState(&all[number]);
            list.SetComputeRootDescriptorTable(1, on_card(table));
            let [x, y] = side_of(pass.size, pass.part, textures.grid, told.shown).map(|side| side.div_ceil(GROUP));
            match pass.size {
                Size::Every => list.Dispatch(shares.len() as u32, x, y),
                Size::Listed(at, from) => {
                    let Some(groups) = textures.own(Of::Own(at), turn) else { continue };
                    list.ExecuteIndirect(&programs.listed, 1, groups, u64::from(from) * 4, None::<&ID3D12Resource>, 0);
                }
                _ => list.Dispatch(x, y, 1),
            }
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

/// Whether a compiled program has one `return` ahead of a barrier that its threads wait for each other at and another behind it:
/// Windows' own software card (WARP 10.0.26100) writes where nothing is then, and takes the process with it.
#[cfg(test)]
pub(crate) fn two_ways_out(code: &[u8]) -> bool {
    use windows::Win32::Graphics::Direct3D::Fxc::D3DDisassemble;
    // SAFETY: the code lives through the call, the text through its reading.
    let text = unsafe {
        let blob = D3DDisassemble(code.as_ptr().cast(), code.len(), 0, windows::core::PCSTR::null()).unwrap();
        String::from_utf8_lossy(std::slice::from_raw_parts(blob.GetBufferPointer().cast::<u8>(), blob.GetBufferSize())).into_owned()
    };
    let lines: Vec<_> = text.lines().map(str::trim).filter(|line| line.starts_with("ret") || line.starts_with("sync") && line.contains("_t")).collect();
    let last = lines.iter().rposition(|line| line.starts_with("sync"));
    // (Every program ends with one.)
    last.is_some_and(|last| lines[..last].iter().any(|line| line.starts_with("ret")) && lines.len() - last > 2)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::dlssfg::Camera;

    const ALL: [Which; 3] = [Which::Together, Which::Lean, Which::Before];

    /// The lean programs are made first and make the pictures until the others are there, or for good where those cannot be made.
    #[test]
    fn the_lean_programs_are_there_first() {
        static MADE: Mutex<Vec<Which>> = Mutex::new(Vec::new());
        static LET: [AtomicBool; 3] = [const { AtomicBool::new(false) }; 3];
        /// Makes one kind after somebody let it.
        fn make(which: Which) -> Option<Result<bool, String>> {
            MADE.lock().unwrap().push(which);
            while !LET[which as usize].swap(false, Relaxed) {
                std::thread::yield_now();
            }
            Some(if which == Which::Before { Err("not here".to_owned()) } else { Ok(true) })
        }
        fn fails(which: Which) -> Option<Result<bool, String>> {
            Some(if which == Which::Together { Err("not on this card".to_owned()) } else { make(which)? })
        }
        let until = |what: &dyn Fn() -> bool| {
            let began = Instant::now();
            while !what() {
                assert!(began.elapsed().as_secs() < 20, "{:?}", MADE.lock().unwrap());
                std::thread::yield_now();
            }
        };
        let let_go = |which: Which| LET[which as usize].store(true, Relaxed);
        {
            static KINDS: Kinds<bool> = Kinds::new();
            assert_eq!(KINDS.go_by(Which::Together, make), Which::Together);
            assert!(KINDS.of(Which::Together).is_none(), "nothing is there: no pictures yet");
            until(&|| *MADE.lock().unwrap() == [Which::Lean]);
            assert!(KINDS.of(KINDS.go_by(Which::Together, make)).is_none());
            let_go(Which::Lean);
            until(&|| KINDS.go_by(Which::Together, make) == Which::Lean);
            assert!(KINDS.of(Which::Lean).is_some());
            until(&|| *MADE.lock().unwrap() == [Which::Lean, Which::Together]);
            assert_eq!(KINDS.go_by(Which::Together, make), Which::Lean);
            let_go(Which::Together);
            until(&|| KINDS.go_by(Which::Together, make) == Which::Together);
            // Switched while it runs: what was made is not made again.
            assert_eq!(KINDS.go_by(Which::Lean, make), Which::Lean);
            assert_eq!(KINDS.go_by(Which::Before, make), Which::Together);
            let_go(Which::Before);
            until(&|| KINDS.of(Which::Before).is_some());
            assert_eq!(KINDS.go_by(Which::Before, make), Which::Together);
            assert_eq!(MADE.lock().unwrap().split_off(0), [Which::Lean, Which::Together, Which::Before]);
        }
        static KINDS: Kinds<bool> = Kinds::new();
        // The lean ones were asked for alone, and the others, which cannot be made, while those are being made.
        assert_eq!(KINDS.go_by(Which::Lean, fails), Which::Lean);
        KINDS.go_by(Which::Together, fails);
        until(&|| KINDS.of(Which::Together).is_some());
        let taken = KINDS.go_by(Which::Together, fails);
        assert_eq!(taken, Which::Lean);
        assert!(KINDS.of(taken).is_none(), "it is not over: they are waited for");
        let_go(Which::Lean);
        until(&|| matches!(KINDS.of(KINDS.go_by(Which::Together, fails)), Some(Ok(_))));
        assert_eq!(*MADE.lock().unwrap(), [Which::Lean]);
    }

    #[test]
    fn where_programs_were_not_made_those_they_come_from_stand_for_them() {
        use Which::{Before, Lean, Together};
        let (made, not) = (Some(true), Some(false));
        for (wanted, [together, lean, before], expected) in [
            // Nothing is known yet: they are waited for.
            (Together, [None, None, None], Together),
            (Together, [None, not, None], Together),
            (Lean, [None, None, None], Lean),
            (Before, [None, None, None], Before),
            // There, whatever else is.
            (Together, [made, made, made], Together),
            (Lean, [made, made, made], Lean),
            (Before, [made, made, made], Before),
            // Changed while it runs: what is there goes on until they are.
            (Together, [None, made, None], Lean),
            (Together, [None, None, made], Before),
            (Lean, [made, None, None], Together),
            (Before, [made, None, None], Together),
            // Not made: the lean ones, which may not even be asked for yet, and then nothing is given up.
            (Together, [not, None, None], Lean),
            (Together, [not, made, None], Lean),
            (Together, [not, None, made], Before),
            (Together, [not, made, made], Lean),
            // Neither: that is said of the lean ones, and it is off.
            (Together, [not, not, None], Lean),
            (Lean, [None, not, None], Lean),
            (Before, [None, None, not], Before),
            (Before, [None, made, not], Lean),
        ] {
            let made = |which| match which {
                Together => together,
                Lean => lean,
                Before => before,
            };
            assert_eq!(chosen(wanted, made), expected, "{wanted:?} wanted: {together:?}, {lean:?}, {before:?}");
        }
    }

    #[test]
    fn the_programs_compile() {
        for which in ALL {
            for pass in 0..which.plan().passes.len() {
                let code = compile(which.plan().source, pass).unwrap_or_else(|e| panic!("{which:?}, program {pass}: {e}"));
                assert!(code.len() > 1000, "{which:?}, program {pass}: {} bytes", code.len());
                assert!(!two_ways_out(&code), "{which:?}, program {pass}");
            }
        }
    }

    /// The views and the root signature are the same for all.
    #[test]
    fn the_views_are_enough_for_any_plan() {
        let most = |of: fn(&Plan, &Pass) -> usize| {
            ALL.iter().flat_map(|which| which.plan().passes.iter().map(move |pass| of(which.plan(), pass))).max().unwrap() as u32
        };
        let writes = |plan: &Plan, pass: &Pass| if pass.writes == [Of::Made] { plan.at_once } else { pass.writes.len() };
        assert_eq!((most(|_, pass| pass.reads.len()), most(writes)), (READ, WRITTEN));
        assert_eq!(ALL.map(|which| which.plan().at_once).into_iter().max(), Some(AT_ONCE));
        // As many pictures as are asked for, in as few goes as it takes, none much smaller than the others.
        assert_eq!([0, 1, 2, 3, 4, 5].map(|asked| Which::Together.at_once(asked)), [1, 1, 2, 3, 2, 3]);
        assert_eq!([1, 5].map(|asked| Which::Lean.at_once(asked)), [1, 1]);
        assert_eq!(ALL.map(|which| which.plan().passes.len() as u32).into_iter().max(), Some(MOST_PASSES));
    }

    /// The file of the programs has the table that is here: what the bench tried is what runs.
    #[test]
    fn the_programs_table_is_the_one_here() {
        for plan in ALL.map(Which::plan) {
            let (theirs, ours) = (table_of(plan.source), table(plan));
            for (theirs, ours) in theirs.iter().zip(&ours) {
                assert_eq!(theirs, ours);
            }
            assert_eq!(theirs.len(), ours.len());
        }
    }

    /// The table against itself: every texture is written by one pass, and by one that has run by then where another reads
    /// it; none is read and written by one pass; a pass of the title's frame does without the older one's picture.
    #[test]
    fn the_table_holds_together() {
        for which in ALL {
            holds_together(which.plan());
        }
    }

    fn holds_together(&Plan { own: textures, passes, at_once, layered, lists, .. }: &Plan) {
        let order = |when| [When::Frame, When::Pair, When::Picture, When::All].iter().position(|&w| w == when);
        let mut written: Vec<(usize, When)> = Vec::new();
        let mut read = Vec::new();
        let mut before = When::Frame;
        for (number, pass) in passes.iter().enumerate() {
            assert!(order(pass.when) >= order(before), "pass {number} stands behind passes that run more often");
            before = pass.when;
            assert!(pass.when != if at_once > 1 { When::Picture } else { When::All }, "pass {number} runs too often, or not often enough");
            for of in pass.reads {
                assert!(!pass.writes.contains(of), "pass {number} reads what it writes: {of:?}");
                match of {
                    Of::Own(at) => {
                        assert!(written.iter().any(|(own, _)| own == at), "pass {number} reads {} before it is written", textures[*at].name);
                        read.push(*at);
                    }
                    Of::OwnBefore(at) => {
                        assert!(textures[*at].turns, "pass {number}: nothing is kept of {}", textures[*at].name);
                        read.push(*at);
                    }
                    Of::Was => assert_ne!(pass.when, When::Frame, "pass {number} reads a picture that may not be there"),
                    Of::Made => panic!("pass {number} reads the picture to make"),
                    Of::Depth | Of::Vectors | Of::Now => {}
                }
            }
            for of in pass.writes {
                match of {
                    // (What the pass that fills a list leaves out is written by those that go by the list.)
                    Of::Own(at) if matches!(pass.size, Size::Listed(..)) => {
                        assert!(written.iter().any(|(own, _)| own == at), "{} is written in parts alone", textures[*at].name);
                    }
                    // (Until the pictures write it, one with room for each holds something of the frame's or of the pair's; and a
                    // list may be gone on with.)
                    Of::Own(at) => {
                        written.retain(|(own, when)| own != at || !layered.contains(at) || pass.when != When::All || *when == When::All);
                        let goes_on = lists.contains(at) && written.iter().any(|(own, _)| own == at);
                        assert!(goes_on || written.iter().all(|(own, _)| own != at), "{} is written twice", textures[*at].name);
                        if !goes_on {
                            written.push((*at, pass.when));
                        }
                    }
                    Of::Made => assert!(passes[number..].iter().all(|pass| pass.writes == [Of::Made]), "pass {number} is none of the last"),
                    other => panic!("pass {number} writes {other:?}"),
                }
            }
            if let Size::Listed(at, _) = pass.size {
                assert!(lists.contains(&at) && written.iter().any(|(own, _)| *own == at), "pass {number} goes by what is no list");
            }
        }
        assert!(passes[passes.len() - 1].writes.contains(&Of::Made));
        for (at, own) in textures.iter().enumerate() {
            // (One that is cleared may be where the groups of a program tell each other what they did.)
            assert!(read.contains(&at) || own.cleared, "nothing reads {}", own.name);
            let (_, when) = written.iter().find(|(own, _)| *own == at).unwrap_or_else(|| panic!("nothing writes {}", own.name));
            let of_a_picture = matches!(when, When::Picture | When::All);
            assert!(!own.turns || !of_a_picture, "{} would be another picture's, not another frame's", own.name);
            assert!(!layered.contains(&at) || of_a_picture, "{} has nothing of a picture's own", own.name);
            assert!(!lists.contains(&at) || own.format == DXGI_FORMAT_R32_UINT, "{} holds whole numbers", own.name);
        }
    }

    /// Only the first pass reads the title's depth and vectors, and it reads nothing else: it can run in the title's own list,
    /// and what it writes is all that is kept of them.
    #[test]
    fn only_the_first_pass_reads_what_is_the_title_s_own() {
        let title = [Of::Depth, Of::Vectors];
        for &Plan { own, passes, .. } in ALL.map(Which::plan) {
            assert_eq!((passes[0].when, passes[0].reads), (When::Frame, &title[..]));
            assert!(passes[0].writes.iter().all(|of| matches!(of, Of::Own(at) if !own[*at].cleared)));
            assert!(passes[1..].iter().all(|pass| pass.reads.iter().all(|of| !title.contains(of))));
        }
    }

    /// What a compiled program binds, as (register, name) of its textures to read and to write, and its constants, as (first
    /// byte, bytes, name).
    fn bound(source: &str, pass: usize, cbuffer: windows::core::PCSTR) -> ([Vec<(u32, String)>; 2], Vec<(u32, u32, String)>) {
        use windows::Win32::Graphics::Direct3D::Fxc::D3DReflect;
        use windows::Win32::Graphics::Direct3D::{D3D_SIT_TEXTURE, D3D_SIT_UAV_RWTYPED};
        use windows::core::Interface;
        let code = compile(source, pass).unwrap();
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
            let given = of.GetConstantBufferByName(cbuffer).unwrap();
            let mut desc = D3D12_SHADER_BUFFER_DESC::default();
            // (One that uses nothing of it does not have it.)
            let _ = given.GetDesc(&mut desc);
            for number in 0..desc.Variables {
                let mut one = D3D12_SHADER_VARIABLE_DESC::default();
                given.GetVariableByIndex(number).unwrap().GetDesc(&mut one).unwrap();
                constants.push((one.StartOffset, one.Size, one.Name.to_string().unwrap()));
            }
        }
        (textures, constants)
    }

    /// The text of a program that counts for this pass, without spaces.
    fn text_of(source: &str, pass: usize) -> String {
        use windows::Win32::Graphics::Direct3D::{Fxc::D3DPreprocess, ID3DBlob};
        let source = format!("#define PASS {pass}\n{source}");
        let mut text: Option<ID3DBlob> = None;
        // SAFETY: the source lives through it; the blob's bytes are copied while it lives.
        unsafe {
            D3DPreprocess(source.as_ptr().cast(), source.len(), windows::core::PCSTR::null(), None, None, &mut text, None).unwrap();
            let text = text.unwrap();
            let bytes = std::slice::from_raw_parts(text.GetBufferPointer().cast::<u8>(), text.GetBufferSize());
            bytes.iter().map(|&byte| byte as char).filter(|c| !c.is_whitespace()).collect()
        }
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
        let every = [
            (offset_of!(Every, count), 4, "g_count"),
            (offset_of!(Every, spare), 12, "g_none"),
            (offset_of!(Every, shares), 16 * AT_ONCE as u32, "g_shares"),
            (offset_of!(Every, paces), 16 * AT_ONCE as u32, "g_paces"),
        ]
        .map(|(at, bytes, name)| (at as u32, bytes, name.to_owned()));
        let all = ALL.iter().flat_map(|which| which.plan().passes.iter().enumerate().map(|one| (which.plan().source, one)));
        for (source, (number, pass)) in all {
            let part = text_of(source, number);
            let ([read, written], constants) = bound(source, number, windows::core::s!("Given"));
            for (class, named, used) in [('t', pass.reads, read), ('u', pass.writes, written)] {
                for at in 0..=named.len() {
                    let there = part.matches(&format!(":register({class}{at})")).count();
                    assert_eq!(there, usize::from(at < named.len()), "pass {number}, {class}{at}");
                }
                assert!(used.iter().all(|(at, _)| (*at as usize) < named.len()), "pass {number}: {used:?}");
                assert!(class == 't' || used.len() == named.len(), "pass {number} does not write all it is said to: {used:?}");
            }
            assert_eq!(constants, given, "pass {number}");
            if pass.when == When::All {
                let (_, constants) = bound(source, number, windows::core::s!("Every"));
                assert!(constants.is_empty() || constants == every, "pass {number}: {constants:?}");
            }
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

    /// Where a camera on the way between two sees a thing that stands still is where its [`pace`] says; evenly on the screen is
    /// not.
    #[test]
    fn what_stands_still_goes_evenly_in_metres() {
        let (from, to) = ([0.0, 0.0, 0.0f32], [0.25, 0.125, 1.75]);
        for forward in [1.0, -1.0] {
            let at = |share: f32| view([0, 1, 2].map(|k| forward * (from[k] + share * (to[k] - from[k]))), 0.9);
            let through = |m: &[[f32; 4]; 4], p: [f32; 4]| {
                let q = [0, 1, 2, 3].map(|j| (0..4).map(|i| p[i] * m[i][j]).sum::<f32>());
                [q[0] / q[2], q[1] / q[2], 1.0, q[3] / q[2]]
            };
            let (now, was) = (at(0.0), at(1.0));
            for share in [1.0 / 6.0, 0.5, 5.0 / 6.0] {
                let (made, pace) = (at(share), pace(&now.picture_to_picture_of(&was), share));
                for p in [[0.2, 0.9, 1.0, 0.25], [0.8, 0.95, 1.0, 0.2], [0.5, 0.6, 1.0, 0.05], [0.9, 0.1, 1.0, 0.0]] {
                    let (there, before) = (through(&made.picture_to_picture_of(&now), p), through(&made.picture_to_picture_of(&was), p));
                    let gone = share * (0..4).map(|k| p[k] * pace[k]).sum::<f32>();
                    let miss = |gone: f32| (0..2).map(|k| (there[k] + (before[k] - there[k]) * gone - p[k]).abs()).fold(0.0, f32::max);
                    assert!(miss(gone) < 2e-5, "{p:?} at {share}: {}", miss(gone));
                }
            }
        }
        assert_eq!(pace(&STILL, 0.5), EVENLY);
        // Each picture has its own, and where all goes evenly on the screen none has one.
        let pair = given(&told(), Some(&Told { view: Some(view([0.5, 0.0, 2.0], 0.9)), ..told() }), 0.75, [862, 480]);
        let all = every(&pair, &[0.75, 0.5, 0.25]);
        assert_eq!((all.count, all.shares.map(|share| share[0])), (3, [0.75, 0.5, 0.25]));
        assert_eq!(all.paces[1], if METRES.on() { pace(&pair.to_was, 0.5) } else { EVENLY });
        assert_eq!(every(&Given { flags: ON_THE_SCREEN, ..pair }, &[0.75]).paces, [EVENLY; AT_ONCE]);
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
    /// One side of the picture as the last passes of `together.hlsl` divide it among the cells of the grid, in the program's own words.
    struct Side {
        drawn: i32,
        shown: i32,
        /// `g_drawn / float2(g_shown)` and the other way round: a card may give the number next to it.
        part: f32,
        whole: f32,
        /// A multiply and add rounds once, not twice.
        once: bool,
    }

    impl Side {
        const SAYS: [&str; 10] = [
            "precise float2 g = (p + 0.5) * (g_drawn / float2(g_shown));",
            "precise float2 of = g - 0.5;",
            "int2 q = ceil((c + 0.5) * (g_shown / float2(g_drawn)) - 0.5);",
            "q += on_grid(q) < c ? 1 : 0;",
            "q -= on_grid(q - 1) >= c ? 1 : 0;",
            "return c > 0 ? min(q, int2(g_shown)) : 0;",
            "float2 each = g_shown / float2(g_drawn);",
            "uint2 rounds = ((cell == 0 ? uint2(1.5 * each + 0.501) : uint2(ceil(each - 1e-5))) + 2) / 3;",
            "int2 from = lo + 3 * round, size = min(hi - from, 3);",
            "round = round.x + 1 < rounds.x ? uint2(round.x + 1, round.y) : uint2(0, round.y + 1);",
        ];

        fn new(drawn: u32, shown: u32, off: [i32; 2], once: bool) -> Side {
            let next = |number: f32, off: i32| f32::from_bits(number.to_bits().wrapping_add_signed(off));
            let (part, whole) = (next(drawn as f32 / shown as f32, off[0]), next(shown as f32 / drawn as f32, off[1]));
            Side { drawn: drawn as i32, shown: shown as i32, part, whole, once }
        }

        fn times_and_half_off(&self, a: f32, b: f32) -> f32 {
            if self.once { a.mul_add(b, -0.5) } else { a * b - 0.5 }
        }

        fn on_grid(&self, p: i32) -> f32 {
            self.times_and_half_off(p as f32 + 0.5, self.part)
        }

        fn first_of(&self, c: i32) -> i32 {
            let mut q = self.times_and_half_off(c as f32 + 0.5, self.whole).ceil() as i32;
            q += i32::from(self.on_grid(q) < c as f32);
            q -= i32::from(self.on_grid(q - 1) >= c as f32);
            if c > 0 { q.min(self.shown) } else { 0 }
        }

        fn rounds(&self, cell: i32) -> i32 {
            (if cell == 0 { (1.5 * self.whole + 0.501) as i32 } else { (self.whole - 1e-5).ceil() as i32 } + 2) / 3
        }
    }

    /// Every pixel of a side is one cell's, the one the pass for the even pieces finds it in, and is painted in one round.
    #[test]
    fn every_pixel_of_an_uneven_piece_is_painted_once() {
        for says in Side::SAYS {
            assert!(together::PLAN.source.contains(says), "the program says it otherwise now, and so has this: {says}");
        }
        let painted = |side: Side, name: &str| {
            let mut times = vec![0; side.shown as usize];
            for c in 0..side.drawn {
                let (lo, hi) = (side.first_of(c), side.first_of(c + 1));
                for round in 0..side.rounds(c / 8 * 8) {
                    let from = lo + 3 * round;
                    for p in from..from + (hi - from).clamp(0, 3) {
                        assert_eq!((side.on_grid(p).floor() as i32).max(0), c, "{name}: pixel {p}");
                        times[p as usize] += 1;
                    }
                }
            }
            let not: Vec<_> = times.iter().enumerate().filter(|(_, times)| **times != 1).map(|(p, _)| p).collect();
            assert!(not.is_empty(), "{name}: not painted once: {not:?}");
        };
        let sizes = [
            // 2.23 and 2.24: what a card of 4 GB has at 1920x1080. 2.5, 2.99, 3 and 4.48: a title that draws little, or a large window.
            (862, 1920), (480, 1080), (857, 1920), (482, 1080), (768, 1920), (432, 1080), (858, 2560), (642, 1920), (361, 1080),
            (640, 1920), (360, 1080), (1280, 3840), (720, 2160), (857, 3840), (482, 2160), (1280, 1920), (1920, 1920), (1366, 768 * 2),
        ];
        for (drawn, shown) in sizes {
            for number in 0..18 {
                let (off, once) = ([number % 3 - 1, number / 3 % 3 - 1], number >= 9);
                painted(Side::new(drawn, shown, off, once), &format!("{drawn} for {shown}, {off:?} digits off, rounded once: {once}"));
            }
        }
        for shown in [720, 1080, 1440, 1920, 2560] {
            for drawn in (shown / 9 + 1..=shown).step_by(3) {
                painted(Side::new(drawn, shown, [0, 0], drawn % 2 == 0), &format!("{drawn} for {shown}"));
            }
        }
    }

    /// What a tile of the pass for the uneven pieces has to paint is said in 16 bits: they have room for the widest tile of the
    /// largest screens, whatever part of it a title draws, and for the pictures that go at once.
    #[test]
    fn a_tile_s_places_have_room() {
        let says = ["(q.x | q.y << 7 | n << 14) << (e & 1) * 16", "take(e >> 14 & 3);", "int2 q = base + int2(e & 127, e >> 7 & 127);"];
        for says in says {
            assert!(together::PLAN.source.contains(says), "the program says it otherwise now, and so has this: {says}");
        }
        assert!(together::PLAN.at_once <= 1 << 2);
        let mut widest = 0;
        for shown in [[1280, 720], [1920, 1080], [2560, 1440], [3440, 1440], [3840, 2160], [5120, 1440], [7680, 4320], [15360, 4320]] {
            for (part, most) in [1.0, 1.5, 1.7, 2.0, 3.0].into_iter().flat_map(|part| [(part, LEAN_ON_A_SMALL_CARD), (part, MOST)]) {
                let grid = grid_of(shown.map(|side| (f64::from(side) / part) as u32), most);
                for at in 0..2 {
                    let side = Side::new(grid[at], shown[at], [0, 0], false);
                    let tiles = (0..side.drawn).step_by(8).map(|c| side.first_of((c + 8).min(side.drawn)) - side.first_of(c));
                    widest = widest.max(tiles.max().unwrap_or(0));
                }
            }
        }
        eprintln!("the widest tile has {widest} pixels");
        assert!((65..=1 << 7).contains(&widest));
    }

    #[test]
    fn the_grid_has_the_title_s_shape_and_not_too_many_pixels() {
        for drawn in [[1120, 624], [1478, 831], [1920, 1080], [1, 1]] {
            assert_eq!(grid_of(drawn, MOST), drawn);
        }
        assert_eq!(grid_of([1120, 624], MOST_ON_A_SMALL_CARD), [1120, 624]);
        assert_eq!(grid_of([1120, 624], LEAN_ON_A_SMALL_CARD), [862, 480]);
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
        let some = |which, grid, shown, at_once| {
            let [small, pictures] =
                bytes(which, grid, shown, DXGI_FORMAT_R8G8B8A8_UNORM, at_once).map(|bytes| bytes as f64 / f64::from(1 << 20));
            eprintln!("{which:?}: a grid of {grid:?}, shown {shown:?}, {at_once} at once: {small:.1} MB between the passes, {pictures:.1} MB for two pictures");
            small
        };
        let of = |which, grid, shown| some(which, grid, shown, 1);
        for which in [Which::Lean, Which::Before] {
            assert!(of(which, [1120, 624], [1920, 1080]) < 48.0);
            assert!(of(which, [1478, 831], [2560, 1440]) < 84.0);
            assert!(of(which, grid_of([1478, 831], MOST_ON_A_SMALL_CARD), [2560, 1440]) < 49.0);
            assert!(of(which, grid_of([3840, 2160], MOST), [3840, 2160]) < 143.0);
        }
        assert!(of(Which::Lean, grid_of([1120, 624], LEAN_ON_A_SMALL_CARD), [1920, 1080]) < 29.0);
        let ours = grid_of([1120, 624], LEAN_ON_A_SMALL_CARD);
        assert!(some(Which::Together, ours, [1920, 1080], 1) < 20.5);
        assert!(some(Which::Together, ours, [1920, 1080], AT_ONCE) < 37.0);
    }
}
