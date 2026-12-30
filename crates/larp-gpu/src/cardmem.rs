//! The card's memory as one budget for the whole layer: what the system
//! allows, what the layer aims to stay under, and what each pool may be
//! asked to give up for it.
//!
//! The system accounts a budget of the card's own memory to the process and
//! does not refuse what goes past it: it moves the excess to the PC's
//! memory, the card then reads it from there, and frames take seconds until
//! the device is removed (two release runs on a card with a budget of
//! 7.1 GB, as a Series S: 11.8 and 13.6 GB in use at the removal). Nothing
//! of the title's sizes itself by the host's card (its budgets are constants
//! by console), so the bound is the layer's to keep. `crate::hostmem` is
//! the account of what each pool holds; this module is what is done with it.
//!
//! **The figures.** The system's budget and use ([`figures`]) are asked once
//! a frame and held: every reader in a frame goes by the same figures, and
//! a copy made on a title thread costs no call into the system. The launch
//! may name a lower budget (`larp run --card-budget`, [`ask`]): for a
//! card other programs share, and for a run on a large card that is to
//! behave as a small one.
//!
//! **The target** is the budget less a margin ([`Figures::target`]): the
//! system's budget moves by hundreds of MB while a title runs, and what no
//! pool names (the runtime's and the driver's own) grows with it. The layer
//! aims to keep the use at or under the target.
//!
//! **The classes.** A pool is of one class ([`Class`]), which says what is
//! done with it when the use nears the target, in this order:
//! - a cache is dropped (the kept mip textures, `crate::mips` `Store::trim`;
//!   free space of the layer's heaps);
//! - what can be placed in the PC's memory instead is placed there
//!   ([`may_place`], asked when a copy is made);
//! - the title's own demand is left to the title, which bounds it by its
//!   stream budget: that budget stepped down while the world ran had the
//!   title retry refused loads tens of thousands of times a frame and shed
//!   slowly, so nothing here moves it; the player can ask for coarser
//!   streamed textures (the texture detail, [`ask_texture_drop`]), and the
//!   streaming pressure ([`Pressure`]) thins far textures first while the
//!   pool refuses or the card is past its target, which the title then
//!   streams by its own level choice;
//! - the rest is required and is never refused.
//!
//! What was given up is counted in every build and said with the account's
//! line ([`line`]).
//!
//! TENSOR: **past the card's room.** On a GTX 1650 (4 GB, a budget of about
//! 3.2) the world takes 300 to 500 MB more than the budget at the coarsest
//! textures. Windows then moves as much of the process's heaps to the PC's
//! memory, and the priorities asked for do not hold it to the textures: the
//! render targets, the fed heap or geometry went as often (4.5 fps with the
//! targets there, 16 to 22 with others). So on such a card the use is kept
//! under the budget at every heap made: the streamed textures have on the
//! card what everything else leaves of it ([`stream_share`]), and past that
//! they are placed in the PC's memory by the layer (`crate::texheap`), the
//! large ones first. When everything else grows, or lets go, textures there
//! are moved off the card or back ([`streamed_move`]). How much may lie in
//! the PC's memory bounds the streaming instead of the card's target
//! ([`in_pc_most`], [`Pressure`]). `LARP_STREAM_OVERFLOW=0` turns it off.

use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::{Duration, Instant};

use crate::hostmem::Pool;

pub(crate) mod placeline;

/// What may be done with a pool's memory when the use nears the target
/// (module comment), in the order it is done.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(usize)]
pub(crate) enum Class {
    /// Held to save work, made again from what the title or the layer still
    /// has: dropped first.
    Cache = 0,
    /// On the card for speed, with a variant in the PC's memory.
    Placeable,
    /// What the title streams, bounded by its own stream budget.
    TitleDemand,
    /// What the title's frame cannot do without.
    Required,
}

/// Every class, in [`Class`]'s order, with its name in the line.
pub(crate) const CLASSES: [(Class, &str); 4] = [
    (Class::Cache, "cache"),
    (Class::Placeable, "placeable"),
    (Class::TitleDemand, "the title's streaming"),
    (Class::Required, "required"),
];

/// The class of `pool`'s memory on the card. The streamed textures are two
/// classes in one pool: the kept ones are a cache, counted apart by the
/// caller (`crate::mips::kept_bytes`).
pub(crate) fn class(pool: Pool) -> Class {
    match pool {
        Pool::Streamed | Pool::Geometry => Class::TitleDemand,
        Pool::Copies | Pool::Bind => Class::Placeable,
        Pool::Textures
        | Pool::FedHeap
        | Pool::RayTracing
        | Pool::FrameGen
        | Pool::Sharpen
        | Pool::RayReconstruction
        | Pool::Upload
        | Pool::ReadBack
        | Pool::Diagnostics
        | Pool::AliasPool => Class::Required,
    }
}

/// The budget the launch asked for, in bytes; 0: the system's.
static ASKED: AtomicU64 = AtomicU64::new(0);

/// The launch names a budget of the card's memory (`larp run
/// --card-budget`), in bytes: it takes the place of the system's where it
/// is lower. Call before the title runs.
pub fn ask(budget: Option<u64>) {
    ASKED.store(budget.unwrap_or(0), Relaxed);
    if let Some(b) = budget {
        tracing::info!("card memory: budget {} MB (--card-budget); the lower of it and the system's holds", b >> 20);
    }
}

/// The card's memory as the layer goes by it, in bytes.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Figures {
    /// The budget: the system's, or the launch's where that is lower.
    pub(crate) budget: u64,
    /// The system's own budget.
    pub(crate) system: u64,
    /// The card's own memory in use, by the system's count.
    pub(crate) used: u64,
}

impl Figures {
    /// What the layer aims to stay under: the budget less a thirty-second
    /// of it, at least [`MARGIN_LEAST`].
    /// (LarpCity PR #5691.)
    pub(crate) fn target(&self) -> u64 {
        self.budget.saturating_sub((self.budget / 32).max(MARGIN_LEAST))
    }

    /// The free space the streamed textures' heaps are held at while the
    /// use is near the target (`crate::mips` `Store::trim`): what the
    /// textures of the next frames take with no heap made. A sixteenth of
    /// the budget, between [`RESERVE_LEAST`] and [`RESERVE_MOST`].
    pub(crate) fn reserve(&self) -> u64 {
        (self.budget / 16).clamp(RESERVE_LEAST, RESERVE_MOST)
    }
}

/// The least margin between the budget and the target. (A sixteenth of the
/// budget, at least 256 MB, held a 6 GB card at 4.7-4.8 GB of a budget of
/// 5226 MB that never moved, with streamed textures thinned for want of
/// room.)
/// (LarpCity PR #5691.)
const MARGIN_LEAST: u64 = 160 << 20;
/// The bounds of [`Figures::reserve`].
const RESERVE_LEAST: u64 = 256 << 20;
const RESERVE_MOST: u64 = 1 << 30;

/// How long figures are held when no frame begins (a load).
const HELD: Duration = Duration::from_millis(50);

/// The last look at the system: the frame and the time of it, what it
/// gave, and the bytes of the streamed textures' heaps then.
struct Look {
    frame: u64,
    at: Option<Instant>,
    figures: Option<Figures>,
    heaps: u64,
    placed: u64,
    play: Play,
}

static LOOK: Mutex<Look> = Mutex::new(Look { frame: 0, at: None, figures: None, heaps: 0, placed: 0, play: Play::new() });

/// TENSOR: what the copies' cap goes by besides the figures ([`Placing`]), looked at once a second.
struct Play {
    at: Option<Instant>,
    /// The draws run and the frames presented so far.
    draws: u64,
    frames: u64,
    /// The seconds in a row the world was drawn for, and those the upscaler's textures were held for.
    world: u32,
    held: u32,
}

/// The world has been drawn for so long that what its load brings is on the card.
const WORLD_SETTLED: u32 = 60;
/// Ray Reconstruction or a generator has had its textures for so long that what its runtime makes for itself with
/// them is in the use.
const UPSCALER_SETTLED: u32 = 10;

impl Play {
    const fn new() -> Self {
        Play { at: None, draws: 0, frames: 0, world: 0, held: 0 }
    }

    fn look(&mut self) {
        if self.at.is_some_and(|at| at.elapsed() < Duration::from_secs(1)) {
            return;
        }
        self.at = Some(Instant::now());
        let (draws, frames) = (crate::draw::drawn(), crate::queue::presented());
        self.step(draws, frames, upscaler_holds());
    }

    /// A second later: the draws and the frames so far, and whether the upscaler's textures are held.
    fn step(&mut self, draws: u64, frames: u64, holds: bool) {
        let a_frame = draws.saturating_sub(self.draws) / frames.saturating_sub(self.frames).max(1);
        (self.draws, self.frames) = (draws, frames);
        self.world = if a_frame >= crate::room::WORLD_DRAWS { self.world.saturating_add(1) } else { 0 };
        self.held = if holds { self.held.saturating_add(1) } else { 0 };
    }

    fn placing(&self, bytes: u64, upscaler: bool) -> Placing {
        static TO_TARGET: crate::live::Live = crate::live::Live::new("LARP_PLACE_TO_TARGET", true);
        if !TO_TARGET.on() {
            return Placing { awaits: upscaler, to_target: false };
        }
        Placing {
            awaits: upscaler && self.held < UPSCALER_SETTLED,
            to_target: self.world >= WORLD_SETTLED && bytes >= LARGE_COPY,
        }
    }
}

/// TENSOR: a copy of so much is worth the card's last room; the small ones are many and read little.
const LARGE_COPY: u64 = 1 << 20;

/// The figures of this frame and the streamed textures' heaps' bytes at the
/// look that gave them; the system is asked at the first call of a frame
/// (and after [`HELD`] where none begins). `None`: the system reports none.
fn look() -> (Option<Figures>, u64) {
    let mut l = LOOK.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
    refresh_look(&mut l);
    (l.figures, l.heaps)
}

fn refresh_look(l: &mut Look) {
    let frame = crate::frame::current();
    if l.at.is_some_and(|at| l.frame == frame && at.elapsed() < HELD) {
        return;
    }
    let asked = ASKED.load(Relaxed);
    l.figures = crate::host::host().and_then(|h| h.video_memory()).map(|[system, used, ..]| Figures {
        budget: if asked == 0 { system } else { system.min(asked) },
        system,
        used,
    });
    l.heaps = crate::texheap::bytes().map_or(0, |[heaps, _]| heaps);
    l.placed = 0;
    l.play.look();
    (l.frame, l.at) = (frame, Some(Instant::now()));
    add(LOOKS, 1);
    if l.figures.is_some_and(|f| f.used > f.target()) {
        add(LOOKS_OVER, 1);
    }
}

/// TENSOR: the process's use of the card's own memory and its budget, by the system's count.
pub(crate) fn usage() -> Option<[u64; 2]> {
    crate::host::host()?.video_memory_groups().map(|[own, _]| [own[1], own[0]])
}

/// The card's memory as the layer goes by it this frame; `None`: the
/// system reports no figures.
pub(crate) fn figures() -> Option<Figures> {
    look().0
}

/// A zero budget gives no pressure signal. Keep the raw sample for accounting.
pub(crate) fn pressure_figures(card: Option<Figures>) -> Option<Figures> {
    card.filter(|f| f.budget != 0)
}

/// The texture detail the player asked for (`larp_game` `settings.rs`
/// `Target::TextureDetail`): how many levels below the title's choice every
/// streamed texture is asked for, 0 to 2. The title's own band choice is
/// replaced whole by one that takes this many bands off its answer
/// (`apps/larp` `hooks.rs` `stream_band`); the title then drops the
/// levels through its own jobs and sets its own views. Textures loaded
/// whole with their resource have no bands and keep every level.
static TEXTURE_DROP: AtomicU64 = AtomicU64::new(0);

/// Whether the title's band choice is the layer's (`stream_band` placed).
static TEXTURE_DROP_PLACED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The player's texture detail: `levels` below the title's choice.
pub fn ask_texture_drop(levels: u32) {
    let levels = levels.min(MOST_TEXTURE_DROP);
    if TEXTURE_DROP.swap(u64::from(levels), Relaxed) != u64::from(levels) {
        tracing::info!("card memory: streamed textures {levels} levels below the title's choice");
    }
}

/// TENSOR: whether streamed textures past the card's room go to the PC's memory (module comment): only
/// where `LARP_STREAM_OVERFLOW=1` asks. Off: on a GTX 1650 it cost 14.6 FPS against 19.2.
fn overflows() -> bool {
    static ASKED: std::sync::LazyLock<Option<bool>> = std::sync::LazyLock::new(|| {
        let v = std::env::var("LARP_STREAM_OVERFLOW").ok()?;
        match v.trim() {
            "0" => Some(false),
            "1" => Some(true),
            _ => None,
        }
    });
    ASKED.unwrap_or(false)
}

/// `name` in MiB as bytes, or `or` of them.
fn asked_mb(name: &str, or: u64) -> u64 {
    std::env::var(name).ok().and_then(|v| v.trim().parse::<u64>().ok()).unwrap_or(or).min(1 << 20) << 20
}

/// What is left free under the budget, which moves by tens of MB as other programs take the card's
/// memory (`LARP_STREAM_MARGIN_MB`).
fn stream_margin() -> u64 {
    static BYTES: std::sync::LazyLock<u64> = std::sync::LazyLock::new(|| asked_mb("LARP_STREAM_MARGIN_MB", 96));
    *BYTES
}

/// The most streamed textures in the PC's memory before they are thinned (`LARP_STREAM_PC_MB`).
fn in_pc_most() -> u64 {
    static BYTES: std::sync::LazyLock<u64> = std::sync::LazyLock::new(|| asked_mb("LARP_STREAM_PC_MB", 400).max(64 << 20));
    *BYTES
}

/// What the textures over 1 MiB leave on the card to the smaller ones (`d3d12ma/shim.cpp` `fits`;
/// `LARP_STREAM_SMALL_MB`).
pub(crate) fn small_share() -> u64 {
    asked_mb("LARP_STREAM_SMALL_MB", 400)
}

/// All that is on the card besides the streamed textures once a world is there, however it divides:
/// 2,586 to 2,862 MB in nine runs.
const WORLD_OTHERS: u64 = 2700 << 20;

/// The bytes the streamed textures' heaps may take on the card: what is left of `budget` by the
/// margin and by `others` (all else on the card), which until the world is `there` counts as
/// [`WORLD_OTHERS`] at least. So textures placed while a world loads leave its place free.
fn stream_share(budget: u64, others: u64, there: bool) -> u64 {
    let others = if there { others } else { others.max(WORLD_OTHERS) };
    budget.saturating_sub(stream_margin()).saturating_sub(others)
}

/// Whether a world's geometry is on the card: past [`WORLD_LEAST`], and none more in
/// [`WORLD_FRAMES`] frames. Stepped once a frame.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct World {
    most: u64,
    /// The frame it last grew in, or a new world began.
    grew: u64,
    there: bool,
}

const WORLD_LEAST: u64 = 100 << 20;
const WORLD_FRAMES: u64 = 600;
const WORLD_STEP: u64 = 8 << 20;

impl World {
    const NONE: World = World { most: 0, grew: 0, there: false };

    fn step(&mut self, geometry: u64, frame: u64) {
        // (Growth while it is there is no new one's; nor is a part of it let go, however large: a change
        // of the picture's size gave back 280 MB of 690. Only with nearly all of it gone is it another.)
        let gone = geometry <= WORLD_LEAST && self.most > WORLD_LEAST;
        if geometry > self.most + WORLD_STEP || gone || frame < self.grew {
            self.there = self.there && !gone;
            (self.most, self.grew) = (geometry, frame);
        }
        self.there |= geometry > WORLD_LEAST && frame - self.grew > WORLD_FRAMES;
    }
}

static WORLD: Mutex<World> = Mutex::new(World::NONE);
static WORLD_THERE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// What the streamed textures' heaps may grow by on the card now; `None`: they are not bounded so
/// ([`may_grow`] says).
pub(crate) fn streamed_room() -> Option<u64> {
    if !overflows() {
        return None;
    }
    let (f, at_look) = look();
    let f = f?;
    let heaps = crate::texheap::bytes().map_or(0, |[heaps, _]| heaps);
    let share = stream_share(f.budget, f.used.saturating_sub(at_look), WORLD_THERE.load(Relaxed));
    Some(share.saturating_sub(heaps))
}

/// Which of the streamed textures there are should move, and how many bytes of them at most: off the
/// card while the use is past the budget less half the margin, back onto it with room there (once the
/// world is there: what is free before is its).
pub(crate) fn streamed_move() -> Option<(crate::texheap::MoveTo, u64)> {
    if !overflows() {
        return None;
    }
    let f = figures()?;
    moved_by(f.budget, f.used, crate::texheap::pc_bytes()[1], WORLD_THERE.load(Relaxed), stream_margin())
}

/// The least room on the card textures are moved back for, and what is left of it.
const BACK_LEAST: u64 = 96 << 20;
const BACK_LEAVES: u64 = 32 << 20;

fn moved_by(budget: u64, used: u64, in_pc: u64, there: bool, margin: u64) -> Option<(crate::texheap::MoveTo, u64)> {
    if used > budget.saturating_sub(margin / 2) {
        return Some((crate::texheap::MoveTo::Pc, used - budget.saturating_sub(margin)));
    }
    let room = budget.saturating_sub(margin).saturating_sub(used);
    (there && in_pc != 0 && room >= BACK_LEAST).then(|| (crate::texheap::MoveTo::Card, room - BACK_LEAVES))
}

/// The most levels [`ask_texture_drop`] takes: the bands are four, and the
/// coarsest stays.
const MOST_TEXTURE_DROP: u32 = 2;

/// The levels below the title's choice; read at every band the title
/// chooses.
pub fn texture_drop() -> u32 {
    TEXTURE_DROP.load(Relaxed) as u32
}

/// The levels below the title's choice for a texture the title put in
/// `band` (0 the coarsest, 3 the finest and nearest): the player's texture
/// detail, or the streaming pressure's where that asks for more
/// ([`Pressure`]). Called at every band the title chooses; the pressure is
/// stepped by the frame ([`pressure_tick`]), not here: the title chooses
/// bands only when it looks at a texture again, which may be seldom.
/// (LarpCity PR #5691.)
pub fn band_drop(band: u32) -> u32 {
    BAND_CALLS.fetch_add(1, Relaxed);
    texture_drop().max(adaptive_drop(PRESSURE_LEVEL.load(Relaxed) as u32, band))
}

/// Bands chosen since the start, for the pressure's periodic line.
static BAND_CALLS: AtomicU64 = AtomicU64::new(0);

/// The levels the streaming pressure `level` takes off a texture in `band`:
/// the farthest bands first, the nearest last, so what is in front of the
/// camera keeps its detail longest.
///
/// | level | bands 0-1 (far) | band 2 | band 3 (near) |
/// |-------|-----------------|--------|---------------|
/// | 0     | 0               | 0      | 0             |
/// | 1     | 1               | 0      | 0             |
/// | 2     | 1               | 1      | 0             |
/// | 3     | 2               | 1      | 1             |
/// | 4     | 2               | 2      | 1             |
/// | 5     | 2               | 2      | 2             |
/// (LarpCity PR #5691. TENSOR: level 4 as it is here is new, 5 was 4: with every band two
/// levels down what stands beside the camera is a quarter of its width, which shows from
/// 960 x 540 up.)
pub(crate) fn adaptive_drop(level: u32, band: u32) -> u32 {
    let far = band <= 1;
    match level {
        0 => 0,
        1 => u32::from(far),
        2 => u32::from(band <= 2),
        3 => 1 + u32::from(far),
        4 => 1 + u32::from(band <= 2),
        _ => MOST_TEXTURE_DROP,
    }
}

/// The streaming pressure: how far the streamed textures are thinned below
/// the title's choice, by distance ([`adaptive_drop`]), so the title's
/// streamed pool and the card hold what is near and needed now.
///
/// The title's streaming is sized for a console's memory. On a small card
/// its pool fills, and the title then retries the loads refused at the
/// pool's budget without end: tens of millions of refusals a minute, each
/// under its pager's lock, the CPU spent on them and the refused models
/// (roads, faces) and their lighting left out (#3080). Thinning far textures
/// gives that room back to what is near, which the title then streams by its
/// own jobs; its own priorities and prefetch by motion stay its own.
///
/// TENSOR: whether the card is over goes by what really lies outside it where that is measured
/// ([`outside_now`]), and the calm is then one of the clock ([`calm_asked`]). The rest of this is the rule for
/// every other card.
///
/// Stepped once a frame: up one level after [`RAISE_FRAMES`] frames in a row
/// with refusals at the pool's budget or the card's use past its target;
/// down one after a calm of [`LOWER_FRAMES`] frames (no refusals, the pool
/// under nine tenths of its budget, the card under its target), the calm
/// asked for doubling each time a lowering is undone soon after
/// ([`BOUNCE_FRAMES`]), up to [`MOST_BOUNCES`] doublings. A card with room
/// stays at level 0: nothing changes there.
/// (LarpCity PR #5691.)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Pressure {
    pub(crate) level: u32,
    /// Frames in a row under pressure, and calm.
    hot: u32,
    calm: u32,
    /// Lowerings undone soon after, which lengthen the calm asked for.
    bounces: u32,
    /// Frames since the last lowering (saturating).
    since_lower: u32,
    /// The most the card past its target raises the pressure to: [`CARD_OVER_MOST`], or
    /// [`SMALL_CARD_OVER_MOST`] on a card under [`SMALL_CARD`].
    card_most: u32,
    /// TENSOR: how soon after a lowering a raise counts as its undoing.
    bounce_frames: u32,
    /// TENSOR: [`Self::calm`] and [`Self::since_lower`] by the clock, the second to the first raise after it.
    calm_for: Duration,
    lowered_for: Duration,
}

/// TENSOR: how the card stands by the streamed textures that lie outside it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Card {
    /// The textures there are have their room.
    Calm,
    /// Neither that nor short of it, or nothing can be told now: the level stays.
    Holds,
    Over,
}

/// TENSOR: so much outside is one level up, and less than this a calm. On a GTX 1650 the use was past the target
/// in 4672 of 4672 samples of a session, so that the level went to 4 while the world loaded and stayed; outside lay
/// 400 to 1300 MB in the crowded places and 0 to 60 in the calm ones.
const OUTSIDE_OVER: u64 = 256 << 20;
const OUTSIDE_CALM: u64 = 96 << 20;

impl Card {
    fn by_outside(bytes: u64) -> Card {
        match bytes {
            _ if bytes > OUTSIDE_OVER => Card::Over,
            _ if bytes >= OUTSIDE_CALM => Card::Holds,
            _ => Card::Calm,
        }
    }
}

/// One frame's figures for [`Pressure::step`].
/// (LarpCity PR #5691.)
#[derive(Debug, Clone, Copy)]
pub(crate) struct Sample {
    /// Hand-outs refused at the pool's budget or for room since the last step.
    pub(crate) refused: u64,
    /// The pool's use in thousandths of its budget.
    pub(crate) pool_milli: u64,
    /// The card's use is past the layer's target.
    pub(crate) card_over: bool,
    /// TENSOR: what takes the place of that where it is measured ([`outside_now`]).
    pub(crate) outside: Option<Card>,
    /// TENSOR: the time since the last step.
    pub(crate) since: Duration,
}

pub(crate) const MOST_PRESSURE: u32 = 5;
/// [`Pressure::card_most`] from which a card counts as guarded: it is raised quickly.
const GUARDED: u32 = 4;
/// The most the card past its target raises the pressure to (far and middle
/// bands thinned, the nearest whole).
const CARD_OVER_MOST: u32 = 2;
/// AURA: on a card under [`SMALL_CARD`] the card past its target raises the pressure one
/// level further (the near band thinned by one level too). At level 2 a 6 GB GTX 1660 stayed
/// past its budget for a whole session (5.2-5.4 GB used against 5.18, 1.3 GB of the
/// process's memory in shared system memory), and what Windows moves out to system memory
/// is read over PCIe: the game stopped for 150 ms to over a second about every twenty
/// seconds while walking or driving. At the render sizes such a card runs (960x544 and the
/// like) the near textures' finest level is seldom sampled.
const SMALL_CARD_OVER_MOST: u32 = 3;
const SMALL_CARD: u64 = 7 << 30;

/// [`Pressure::card_most`] for this card (`LARP_CARD_OVER_MOST` sets it, 2 to 5).
fn card_over_most() -> u32 {
    static MOST: std::sync::OnceLock<u32> = std::sync::OnceLock::new();
    *MOST.get_or_init(|| {
        if let Some(n) = std::env::var("LARP_CARD_OVER_MOST").ok().and_then(|v| v.trim().parse::<u32>().ok()) {
            return n.clamp(CARD_OVER_MOST, MOST_PRESSURE);
        }
        let physical = crate::host::host().map_or(0, |h| h.adapter_memory());
        if physical != 0 && physical < SMALL_CARD { SMALL_CARD_OVER_MOST } else { CARD_OVER_MOST }
    })
}
const RAISE_FRAMES: u32 = 8;
const LOWER_FRAMES: u32 = 450;
const BOUNCE_FRAMES: u32 = 300;
const MOST_BOUNCES: u32 = 3;
/// TENSOR: with what lies outside measured, the calm asked for before a lowering ([`LOWER_FRAMES`] were 7 seconds
/// at 60 FPS and 35 at 13), and the time in which a raise counts as the undoing of one. After such a bounce the
/// calm asked for is that time, and twice as much from the second on: so a place that swings between two levels
/// changes them no more than once a minute.
const CALM_LEAST: Duration = Duration::from_secs(10);
const SETTLED: Duration = Duration::from_secs(120);
/// The most of the clock one step counts for: a load's frame of many seconds is one figure still.
const STEP_MOST: Duration = Duration::from_secs(1);

fn calm_asked(bounces: u32) -> Duration {
    match bounces {
        0 => CALM_LEAST,
        1 => SETTLED,
        _ => SETTLED * 2,
    }
}

impl Default for Pressure {
    fn default() -> Self {
        Self::NEW
    }
}

impl Pressure {
    /// At level 0, with no lowering behind it.
    const NEW: Pressure = Pressure {
        level: 0,
        hot: 0,
        calm: 0,
        bounces: 0,
        since_lower: u32::MAX,
        card_most: CARD_OVER_MOST,
        bounce_frames: BOUNCE_FRAMES,
        calm_for: Duration::ZERO,
        lowered_for: Duration::MAX,
    };

    /// Steps by one frame's figures; the new level if it changed.
    pub(crate) fn step(&mut self, s: Sample) -> Option<u32> {
        self.since_lower = self.since_lower.saturating_add(1);
        let measured = s.outside.is_some();
        let card = s.outside.unwrap_or(if s.card_over { Card::Over } else { Card::Calm });
        let before = self.lowered_for;
        self.lowered_for = before.saturating_add(s.since);
        if measured && before < SETTLED && self.lowered_for >= SETTLED {
            // The last lowering stood.
            self.bounces = self.bounces.saturating_sub(1);
        }
        // The card past its target raises only to CARD_OVER_MOST and holds
        // there: much of its use is no streamed texture's (the runtime's,
        // the title's targets and geometry), and thinning the near ones for
        // it would leave them blurred for good. Refusals raise to the top.
        let card_pressed = card == Card::Over && self.level < self.card_most;
        let pressed = s.refused > 0 || card_pressed;
        if pressed {
            (self.calm, self.calm_for) = (0, Duration::ZERO);
            self.hot += 1;
            if self.hot >= RAISE_FRAMES && self.level < MOST_PRESSURE {
                self.hot = 0;
                let undone = if measured { self.lowered_for < SETTLED } else { self.since_lower <= self.bounce_frames };
                if undone {
                    self.bounces = (self.bounces + 1).min(MOST_BOUNCES);
                }
                // (The levels that follow this one up undo the same lowering.)
                self.lowered_for = Duration::MAX;
                self.level += 1;
                return Some(self.level);
            }
            return None;
        }
        self.hot = 0;
        if s.pool_milli >= 900 || (card != Card::Calm && self.level <= self.card_most) {
            // Full but taking what it asks: hold.
            (self.calm, self.calm_for) = (0, Duration::ZERO);
            return None;
        }
        self.calm += 1;
        self.calm_for = self.calm_for.saturating_add(s.since);
        let enough =
            if measured { self.calm_for >= calm_asked(self.bounces) } else { self.calm >= LOWER_FRAMES << self.bounces };
        if self.level > 0 && enough {
            (self.calm, self.calm_for) = (0, Duration::ZERO);
            self.level -= 1;
            (self.since_lower, self.lowered_for) = (0, Duration::ZERO);
            if self.level == 0 && !measured {
                self.bounces = self.bounces.saturating_sub(1);
            }
            return Some(self.level);
        }
        None
    }
}

/// [`Pressure::level`], read at every band.
static PRESSURE_LEVEL: AtomicU64 = AtomicU64::new(0);
/// The frame the pressure was last stepped in.
static PRESSURE_FRAME: AtomicU64 = AtomicU64::new(u64::MAX);
/// The pressure, the refusal count at its last step, and when that was.
static PRESSURE: Mutex<(Pressure, u64, Option<Instant>)> = Mutex::new((Pressure::NEW, 0, None));

/// TENSOR: whether the pressure goes by what lies outside the card. `LARP_PRESSURE_OUTSIDE=0`: by the card's
/// whole use, as on a card where that is not measured.
static BY_OUTSIDE: crate::live::Live = crate::live::Live::new("LARP_PRESSURE_OUTSIDE", true);

/// TENSOR: how the card with the figures `f` stands by the streamed textures outside it, and how many bytes of
/// them are there: those of low priority, so without what no frame reads (`crate::room::Outside`). `None`: this
/// card is not looked at (one of 10 GB and more), the textures have no priority of their own, or the system does
/// not say.
/// The system is asked at each frame, which takes under a microsecond, and not `crate::room::seen`: that is a
/// second old, and [`RAISE_FRAMES`] frames in a row would be one figure.
fn outside_now(f: Option<Figures>) -> Option<(Card, u64)> {
    if !BY_OUTSIDE.on() || !tight_budget() || !crate::texheap::residency() {
        return None;
    }
    let host = crate::host::host()?;
    let low = crate::room::outside(host)?.low;
    // While the card is filled its textures count as of high priority; a change of the mode puts them outside for
    // some seconds; and behind another program's window the system gives the card to that one.
    let untold = crate::heapuse::filling()
        || crate::room::changes().1
        || f.is_some_and(|f| f.system < host.adapter_memory() / 2);
    Some((if untold { Card::Holds } else { Card::by_outside(low) }, low))
}

/// Steps the pressure once for the title's frame `frame`; called as the
/// frame begins (`crate::frame`). A second call for the same frame does
/// nothing.
/// (LarpCity PR #5691: compaction cadence hook.)
pub(crate) fn pressure_tick(frame: u64) {
    let last = PRESSURE_FRAME.load(Relaxed);
    if last == frame || PRESSURE_FRAME.compare_exchange(last, frame, Relaxed, Relaxed).is_err() {
        return;
    }
    if overflows() {
        let mut world = WORLD.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        world.step(crate::hostmem::held(Pool::Geometry, crate::hostmem::Place::Card), frame);
        WORLD_THERE.store(world.there, Relaxed);
    }
    let Some((refused_total, used, budget)) = crate::pager::pressure_sample() else { return };
    let Ok(mut g) = PRESSURE.try_lock() else { return };
    let (p, seen, stepped) = &mut *g;
    let now = Instant::now();
    let since = stepped.replace(now).map_or(Duration::ZERO, |at| now.duration_since(at).min(STEP_MOST));
    p.card_most = card_over_most();
    // (TENSOR: the textures take some 400 frames to fill the PC's share again.)
    p.bounce_frames = if overflows() { 1500 } else { BOUNCE_FRAMES };
    let refused = refused_total.saturating_sub(*seen);
    *seen = refused_total;
    let actual = figures();
    let card_over = actual.as_ref().is_some_and(|f| f.used > f.target());
    // Guarded cards: react after two consecutive severe samples instead of
    // waiting eight frames per level. Keep the normal slow recovery path.
    if p.card_most >= GUARDED && p.level < p.card_most &&
        actual.is_some_and(|f| f.budget > 0 && f.used > f.budget.saturating_add(f.budget / 8)) {
        p.hot = p.hot.max(RAISE_FRAMES - 2);
    }
    let pool_milli = if budget == 0 { 0 } else { (u128::from(used) * 1000 / u128::from(budget)) as u64 };
    // TENSOR: with the use kept under the budget, what lies in the PC's memory presses instead, and
    // holds the level from six tenths of the most.
    let (card_over, pool_milli) = if overflows() {
        let [in_pc, _] = crate::texheap::pc_bytes();
        let over = in_pc > in_pc_most() || actual.is_some_and(|f| f.used > f.budget);
        (over, pool_milli.max(in_pc * 1500 / in_pc_most()))
    } else {
        (card_over, pool_milli)
    };
    // (Those placed in the PC's memory by the layer have the rule above.)
    let outside = if overflows() { None } else { outside_now(actual) };
    if frame % SUMMARY_FRAMES == 0 {
        summary(p.level, used, budget, refused);
    }
    crate::heapuse::start();
    crate::pieceuse::start();
    crate::room::start();
    let sample = Sample { refused, pool_milli, card_over, outside: outside.map(|(card, _)| card), since };
    if let Some(level) = p.step(sample) {
        PRESSURE_LEVEL.store(u64::from(level), Relaxed);
        tracing::info!(
            level,
            pool_mb = used >> 20,
            budget_mb = budget >> 20,
            refused,
            card_over,
            // (-1: not measured, the use against the target decides.)
            outside_mb = outside.map_or(-1, |(_, bytes)| (bytes >> 20) as i64),
            "streaming pressure: far streamed textures thinned to level {level} of {MOST_PRESSURE} (0: as the title \
             chooses); the nearest keep their detail longest"
        );
    }
    drop(g);
    // The pool's budget follows a new scene's demand while the card has room
    // (`crate::pager` "The elastic budget"), outside the pressure's lock.
    if let Some(f) = figures() {
        crate::pager::elastic_tick(f.used, texture_heap_room(), f.target());
    }
}

/// Free space in the texture heaps the pool's next textures are placed in,
/// less one heap (the allocator keeps one empty): room under the card's
/// target for the elastic budget (`crate::pager`).
/// (LarpCity PR #5691.)
fn texture_heap_room() -> u64 {
    crate::texheap::bytes().map_or(0, |[heaps, taken]| {
        heaps.saturating_sub(taken).saturating_sub(crate::texheap::block())
    })
}

/// TENSOR: the bytes of the streamed textures' heaps `held` that no texture takes: of the open ones by pool (medium, small,
/// large, very large), and of the closed ones (`crate::texheap::close`).
fn empty_of(held: &[crate::texheap::Held]) -> ([u64; 4], u64) {
    let (mut open, mut closed) = ([0u64; 4], 0u64);
    for h in held {
        let room = h.size.saturating_sub(h.taken);
        match h.pool {
            _ if h.closed != 0 => closed += room,
            0 => open[0] += room,
            pool => open[usize::try_from(pool - 1).unwrap_or(0).min(3)] += room,
        }
    }
    (open, closed)
}

/// Frames between two [`summary`] lines (about half a minute at 30).
const SUMMARY_FRAMES: u64 = 900;

/// The card's memory in one line, in every build: the use against the
/// budget and target, the streamed textures' heaps and what they hold, the
/// compaction (`crate::mips` `compact`), the pool and the pressure. The
/// figures a run on a small card is judged by.
/// (LarpCity PR #5691.)
fn summary(level: u32, pool: u64, pool_budget: u64, refused: u64) {
    let mb = |b: u64| b >> 20;
    let Some(f) = figures() else { return };
    let (heaps, taken) = crate::texheap::blocks()
        .zip(crate::texheap::bytes())
        .map_or((0, 0), |([_, pooled, all], [_, taken])| (pooled, taken.saturating_sub(all.saturating_sub(pooled))));
    let [moved, moved_bytes, dropped, no_room] = crate::mips::compacted();
    let a = crate::hostmem::now();
    let pools = a
        .largest(crate::hostmem::Place::Card)
        .iter()
        .map(|(pool, bytes)| format!("{pool:?} {}", mb(*bytes)))
        .collect::<Vec<_>>()
        .join(", ");
    let free = mb(a.free[crate::hostmem::Place::Card as usize]);
    let [allocators, allocator_commands] = crate::allocators::held();
    let [small_heaps, small_free] = crate::heaps::fixed_heaps_free();
    tracing::info!(
        pools = %pools,
        free_in_layer_heaps_mb = free,
        // TENSOR: of it, in the heaps of streamed geometry's chunks: free, and all of them.
        geometry_heaps_free_mb = format_args!("{}/{}", mb(small_free), mb(small_heaps)),
        card_mb = mb(f.used),
        budget_mb = mb(f.budget),
        target_mb = mb(f.target()),
        heaps_mb = mb(heaps),
        taken_mb = mb(taken),
        // TENSOR: the room in them that nothing takes: in the open ones (medium, small, large and very large), and in the
        // closed ones, which lie in the PC's memory.
        empty_mb = %{
            let ([medium, small, large, largest], closed) = empty_of(&crate::texheap::held());
            format!("{}+{}+{}+{}/{}", mb(medium), mb(small), mb(large), mb(largest), mb(closed))
        },
        // TENSOR: streamed textures in the PC's memory, and what they may still take on the card.
        in_pc_mb = mb(crate::texheap::pc_bytes()[0]),
        room_mb = streamed_room().map_or(-1, |room| mb(room) as i64),
        world = WORLD_THERE.load(Relaxed),
        kept_mb = mb(crate::mips::kept_bytes()),
        moved,
        moved_mb = mb(moved_bytes),
        dropped,
        no_room,
        streamed_mb = %crate::mips::streamed(),
        pool_mb = mb(pool),
        pool_budget_mb = mb(pool_budget),
        refused,
        level,
        // (Each host pipeline's code lies in the card's memory in no pool:
        // what the driver holds grows with them.)
        pipelines = { let [made, loaded, ..] = crate::pipeline::host_counts(); made + loaded },
        // TENSOR: the card's memory in none of the pools and no heap of the layer's: the driver's
        // and the runtime's own, the upscaler's, the swap chain's, the pipelines' code, and what
        // the command allocators hold (a dispatch takes about 1 KiB; draws were not measured).
        unnamed_mb = mb(f.used.saturating_sub(a.total(crate::hostmem::Place::Card))),
        // TENSOR: what asked for the card and lies in the PC's memory, by priority, and how often room was made.
        outside_mb = %{ let [low, normal, high] = crate::room::seen().0; format!("{low}/{normal}/{high}") },
        rooms = crate::room::seen().1,
        // TENSOR: of the low class above what no frame reads; and the PC's free memory and what it can still hand out.
        idle_outside_mb = crate::room::idle_seen(),
        pc_free_mb = %format!(
            "{}/{}",
            mb(crate::host::available_physical_ram().unwrap_or(0)),
            mb(crate::host::available_commit_headroom().unwrap_or(0))
        ),
        // TENSOR: the textures the title's objects hold (the alias pool's members each at full size). The pool
        // `Textures` up and this not: slots hold textures the title released (`crate::poolheap` `own_gone`).
        texture_objects_mb = mb(crate::resource::HOST_TEXTURES[1].load(Relaxed)),
        allocators,
        allocator_commands,
        "card memory summary"
    );
    crate::drivermem::line();
}

/// The streaming pressure's level now, for the menu and the panel.
/// (LarpCity PR #5691.)
pub fn pressure_level() -> u32 {
    PRESSURE_LEVEL.load(Relaxed) as u32
}

/// The title's band choice is the layer's: [`ask_texture_drop`] reaches it.
pub fn texture_drop_placed() {
    TEXTURE_DROP_PLACED.store(true, Relaxed);
}

/// The texture detail's line for the menu: empty when it takes effect.
pub fn texture_drop_status() -> String {
    if TEXTURE_DROP_PLACED.load(Relaxed) {
        String::new()
    } else {
        "not in effect: the title's band choice is not the layer's on this build".to_owned()
    }
}

/// Whether the streamed textures' heaps may grow by `bytes`: the use, with
/// what those heaps grew by since the frame's look, stays at or under the
/// target. With no figures, they may.
pub(crate) fn may_grow(bytes: u64) -> bool {
    let (Some(f), at_look) = look() else { return true };
    let grown = crate::texheap::bytes().map_or(0, |[heaps, _]| heaps.saturating_sub(at_look));
    f.used + grown + bytes <= f.target()
}

/// Whether a copy of title memory of `bytes` may be made in the card's
/// memory instead of the PC's (`crate::shadow`): with it the use stays
/// under four fifths of the budget ([`placement_cap`]). Copies are made as
/// the world loads, before its textures and targets are on the card: the
/// fifth is theirs.
/// TENSOR: once the world has been drawn for a minute they are there, and a
/// copy of 1 MB and more may bring the use to the target ([`Placing`]).
/// With no figures, it may. What was allowed since the frame's look is
/// counted with the use: a load makes many copies between two looks.
pub(crate) fn may_place(bytes: u64) -> bool {
    let mut look = LOOK.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
    refresh_look(&mut look);
    let Some(f) = look.figures else { return true };
    if bytes > placement_room_since(f, look.placed, look.play.placing(bytes, upscaler_on())) {
        return false;
    }
    look.placed += bytes;
    true
}

fn placement_room_since(f: Figures, placed: u64, placing: Placing) -> u64 {
    let least = placement_cap(f.budget, placing.awaits);
    let cap = if placing.to_target { least.max(f.target().saturating_sub(kept_for(f.budget, placing.awaits))) } else { least };
    cap.saturating_sub(f.used.saturating_add(placed))
}

/// TENSOR: how far the copies may fill the card. The fifth kept for a world's load lay empty for the rest of the session,
/// 1.4 GB on a card of 8, while a copy made after the load was read over the bus in every frame, and the way back
/// (`placeline`) stopped at the same mark. `LARP_PLACE_TO_TARGET=0` (a live switch): four fifths at all times.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Placing {
    /// Ray Reconstruction or frame generation is on and has not made its textures yet: [`UPSCALER_ROOM`] is kept. Once
    /// they are in the use it would be counted twice.
    awaits: bool,
    /// Up to the target, not four fifths of the budget.
    to_target: bool,
}

/// What the copies leave on a card under [`SHARE_UNDER`] for Ray
/// Reconstruction or frame generation, past the fifth: their own targets
/// and input copies, and what NGX and Streamline make for themselves, which
/// no pool names. An estimate, not a measurement: at a 1440p render the
/// guides are about 100 MB and frame generation's input copies 30 to 45 MB
/// a frame held, and the runtimes' own share is not reported.
const UPSCALER_ROOM: u64 = 512 << 20;

/// The use the copies placed on the card may bring the card's to: four
/// fifths of the budget, less [`UPSCALER_ROOM`] on a card under
/// [`SHARE_UNDER`] with Ray Reconstruction or frame generation on. A copy
/// past it is placed in the PC's memory, which costs reads over the bus;
/// past the budget the system pages and the device is removed.
fn placement_cap(budget: u64, upscaler: bool) -> u64 {
    (budget / 10 * 8).saturating_sub(kept_for(budget, upscaler))
}

fn kept_for(budget: u64, upscaler: bool) -> u64 {
    if upscaler && budget < SHARE_UNDER { UPSCALER_ROOM } else { 0 }
}

/// Whether Ray Reconstruction or frame generation is on, so takes card
/// memory of its own ([`placement_cap`]). For TENSOR's own generator no room
/// is kept free: in a window of 1920x1080 with 1120x624 drawn it takes 44 MB
/// between its passes, 8 for each picture it keeps (two at 2x, up to six at
/// 6x) and 20 for the interface, together 80 to 112. Copies of the title's
/// depth and motion vectors (`LARP_LIGHT_FIRST=0`) are another 8 MB for each
/// frame on its way, up to 48; with them it was 160 on a GTX 1650.
fn upscaler_on() -> bool {
    crate::rr::ready() || generator_on()
}

fn generator_on() -> bool {
    let generates = crate::dlssfg::generated_each() > 0 && crate::dlssfg::running() != Some(crate::dlssfg::Generator::Light);
    generates || crate::xefg::presents()
}

/// TENSOR: whether each of those that is on has textures of its own on the card.
fn upscaler_holds() -> bool {
    let held = |pool| crate::hostmem::held(pool, crate::hostmem::Place::Card) != 0;
    upscaler_on()
        && (!crate::rr::ready() || held(Pool::RayReconstruction))
        && (!generator_on() || held(Pool::FrameGen))
}

/// The room there is for copies on their way back (`placeline`), all of 1 MB and more.
fn placement_room() -> u64 {
    let mut look = LOOK.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
    refresh_look(&mut look);
    look.figures.map_or(0, |f| placement_room_since(f, look.placed, look.play.placing(LARGE_COPY, upscaler_on())))
}

/// Whether the host copies of the title's alias pool share memory as the
/// title's resources share pages (`crate::poolheap`): on a card whose
/// budget is under [`SHARE_POOL_UNDER`]. Sharing saves memory and nothing else,
/// so a card with room keeps a host copy of its own for each resource.
/// `LARP_ALIAS_SHARE=1` or `0` says it for the run, whatever the card.
pub(crate) fn share_pool() -> bool {
    static ASKED: std::sync::LazyLock<Option<bool>> =
        std::sync::LazyLock::new(|| match std::env::var("LARP_ALIAS_SHARE").as_deref() {
            Ok("1") => Some(true),
            Ok("0") => Some(false),
            _ => None,
        });
    // By the first figures there are, and then for the run: the budget
    // moves while the title runs, and a pool laid out is not taken apart.
    static BY_BUDGET: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    ASKED.unwrap_or_else(|| match BY_BUDGET.get() {
        Some(&share) => share,
        None => figures().is_some_and(|f| *BY_BUDGET.get_or_init(|| shares(f.budget, in_tiles()))),
    })
}

fn shares(budget: u64, in_tiles: bool) -> bool {
    budget < if in_tiles { SHARE_POOL_UNDER } else { SHARE_UNDER }
}

/// TENSOR: whether the shared pool lies in tiles (`crate::poolheap`). On AMD and Wine it is the older layout, which
/// shares less and was not tried on their larger cards: those stay as they are.
fn in_tiles() -> bool {
    crate::host::host().is_some_and(|h| !h.is_amd()) && !crate::host::on_wine()
}

/// Whether the card's budget is under [`SHARE_UNDER`] (e.g. 8 GB GPUs),
/// independent of `LARP_ALIAS_SHARE`: used to pick smaller streamed-texture
/// pool blocks to curb heap slack and WDDM paging near the VRAM budget.
pub(crate) fn tight_budget() -> bool {
    static TIGHT: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    match TIGHT.get() {
        Some(&tight) => tight,
        None => figures().is_some_and(|f| *TIGHT.get_or_init(|| f.budget < SHARE_UNDER)),
    }
}

/// The budget under which the alias pool's host copies share memory
/// ([`share_pool`]): as a Series S, with a host copy each, the layer held
/// 9.4 to 9.7 GB on the card. (The system's budget is under the card's
/// size: a card of 10 GB has about 9.)
const SHARE_UNDER: u64 = 10 << 30;
/// TENSOR: the same for the pool alone. A copy each takes 2 to 2.5 GB more, and a card of 12 GB, with a budget of 11, was
/// full with 9.4 to 9.7 of the layer's and what the title streams; one of 16 has room for them.
const SHARE_POOL_UNDER: u64 = 14 << 30;

// What was given up and what went past the target, since the last line.
const LOOKS: usize = 0;
const LOOKS_OVER: usize = 1;
/// Kept textures dropped for the target, and their bytes.
pub(crate) const KEPT_DROPPED: usize = 2;
pub(crate) const KEPT_DROPPED_BYTES: usize = 3;
/// Textures placed in a heap made past the target (no room in the heaps
/// there were), and textures larger than a heap, given one of their own.
pub(crate) const PAST_TARGET: usize = 4;
pub(crate) const OWN_HEAP: usize = 5;
/// Streamed textures placed; those of them placed on 4 KiB, and the bytes
/// that took less than the default alignment would have
/// (`crate::texheap`).
pub(crate) const PLACED: usize = 6;
pub(crate) const PLACED_SMALL: usize = 7;
pub(crate) const PLACED_SMALL_SAVED: usize = 8;
/// TENSOR: those placed in the PC's memory, for want of room on the card.
pub(crate) const PLACED_IN_PC: usize = 9;
const COUNTS: usize = 10;

static COUNT: [AtomicU64; COUNTS] = [const { AtomicU64::new(0) }; COUNTS];

/// Counts `n` of `what` (one of the constants above).
pub(crate) fn add(what: usize, n: u64) {
    COUNT[what].fetch_add(n, Relaxed);
}

/// The budget's part of the account's line (`crate::hostmem` `line`), with
/// `kept` bytes of kept textures and the account `a`; the counts are since
/// the last call.
pub(crate) fn line(a: &crate::hostmem::Account, kept: u64) -> String {
    let c: [u64; COUNTS] = std::array::from_fn(|i| COUNT[i].swap(0, Relaxed));
    let mb = |b: u64| b >> 20;
    let Some(f) = figures() else {
        return "; the card's budget: the system reports no figures, so nothing is bounded".to_owned();
    };
    let mut by = [0u64; CLASSES.len()];
    for (pool, bytes) in a.largest(crate::hostmem::Place::Card) {
        by[class(pool) as usize] += bytes;
    }
    // The kept textures are the streamed pool's cache; the heaps' free
    // space is nobody's.
    let kept = kept.min(by[Class::TitleDemand as usize]);
    by[Class::TitleDemand as usize] -= kept;
    by[Class::Cache as usize] += kept + a.free[crate::hostmem::Place::Card as usize];
    let named: u64 = by.iter().sum();
    by[Class::Required as usize] += f.used.saturating_sub(named);
    let classes = CLASSES.iter().map(|&(class, name)| format!("{name} {}", mb(by[class as usize]))).collect::<Vec<_>>().join(", ");
    let heaps = crate::texheap::blocks().map_or(String::new(), |[blocks, pooled, all]| {
        let taken = crate::texheap::bytes().map_or(0, |[_, taken]| taken.saturating_sub(all.saturating_sub(pooled)));
        let [moved, moved_bytes, dropped, no_room] = crate::mips::compacted();
        format!(
            "; the streamed textures' heaps: {blocks} blocks ({} MB pooled, {} MB of them taken), {} MB in heaps of one \
             texture; compacted since the start: {moved} textures moved ({} MB), {dropped} kept ones dropped from \
             sparse heaps, {no_room} moves with no room",
            mb(pooled),
            mb(taken),
            mb(all.saturating_sub(pooled)),
            mb(moved_bytes)
        )
    });
    format!(
        "; the card's budget: target {} of a budget of {}{}, the use {} it by {}; by class: {classes} (what no pool names \
         is with the required){heaps}; since the last line: {} of {} looks over the target, {} kept textures dropped for \
         it ({} MB), {} textures placed in a heap made past it, {} given a heap of their own; of {} streamed textures \
         placed {} on 4 KiB, {} MB less than at 64 KiB, {} in the PC's memory",
        mb(f.target()),
        mb(f.budget),
        if f.budget < f.system { " (--card-budget)" } else { "" },
        if f.used > f.target() { "over" } else { "under" },
        mb(f.used.abs_diff(f.target())),
        c[LOOKS_OVER],
        c[LOOKS],
        c[KEPT_DROPPED],
        mb(c[KEPT_DROPPED_BYTES]),
        c[PAST_TARGET],
        c[OWN_HEAP],
        c[PLACED],
        c[PLACED_SMALL],
        mb(c[PLACED_SMALL_SAVED]),
        c[PLACED_IN_PC],
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_empty_room_of_closed_heaps_is_told_apart() {
        let held = |pool, taken, size, closed| crate::texheap::Held { pool, taken, size, closed, ..Default::default() };
        let all = [held(0, 3, 8, 0), held(2, 4, 4, 0), held(2, 1, 4, 0), held(3, 6, 8, 0), held(4, 10, 16, 0), held(4, 5, 16, 1)];
        assert_eq!(empty_of(&all), ([5, 3, 2, 6], 11));
    }

    const GIB: u64 = 1 << 30;
    /// A Series S-like budget: what the system gives an 8 GB card.
    const EIGHT_GB_BUDGET: u64 = 71 * GIB / 10;

    #[test]
    fn the_streamed_textures_have_what_the_rest_leaves_of_the_card() {
        const MB: u64 = 1 << 20;
        let margin = stream_margin();
        // A world on a 4 GB card: 3185 MB of budget, 2721 on the card but for the textures.
        assert_eq!(stream_share(3185 * MB, 2721 * MB, true), 464 * MB - margin);
        // As it begins to load: what is to come is left free, so little changes till it is there.
        let first = stream_share(3344 * MB, 868 * MB, false);
        assert!(first >= 400 * MB && first <= 700 * MB, "{} MB", first >> 20);
        let half = stream_share(3264 * MB, 1800 * MB, false);
        assert!(half >= 350 * MB && half <= 600 * MB, "{} MB", half >> 20);
        // Nothing is left: no share, and nothing wraps.
        assert_eq!(stream_share(3000 * MB, 3100 * MB, false), 0);
    }

    #[test]
    fn a_world_is_there_once_its_geometry_stops_growing() {
        const MB: u64 = 1 << 20;
        let mut w = World::NONE;
        // A load, however long, is none.
        for frame in 0..5_000 {
            w.step(8 * MB, frame);
        }
        assert!(!w.there);
        // It grows, and then stands.
        for frame in 5_000..5_400 {
            w.step((frame - 5_000) * 2 * MB, frame);
            assert!(!w.there);
        }
        for frame in 5_400..6_100 {
            w.step(800 * MB, frame);
        }
        assert!(w.there);
        // More of it, and less, is the same one's, to a third of it.
        w.step(860 * MB, 6_101);
        w.step(700 * MB, 6_102);
        w.step(280 * MB, 6_102);
        w.step(500 * MB, 6_102);
        assert!(w.there);
        // Let go: the next is to come.
        w.step(20 * MB, 6_103);
        assert!(!w.there);
    }

    #[test]
    fn textures_leave_the_card_over_its_budget_and_come_back_with_room() {
        use crate::texheap::MoveTo;
        const MB: u64 = 1 << 20;
        let moves = |used: u64, in_pc: u64, there: bool| moved_by(3200 * MB, used * MB, in_pc * MB, there, 96 * MB);
        // Past half the margin: down to all of it.
        assert_eq!(moves(3160, 0, true), Some((MoveTo::Pc, 56 * MB)));
        assert_eq!(moves(3300, 500, false), Some((MoveTo::Pc, 196 * MB)));
        // Between the two nothing moves, so that nothing goes to and fro.
        for used in 3009..=3152 {
            assert_eq!(moves(used, 500, true), None, "{used}");
        }
        assert_eq!(moves(3000, 500, true), Some((MoveTo::Card, 72 * MB)));
        // Nothing to bring back, or the room is a world's to come.
        assert_eq!(moves(2000, 0, true), None);
        assert_eq!(moves(2000, 500, false), None);
    }

    #[test]
    fn an_eight_gb_card_keeps_room_for_the_upscaler_and_frame_generation() {
        let plain = placement_cap(EIGHT_GB_BUDGET, false);
        let upscaled = placement_cap(EIGHT_GB_BUDGET, true);
        assert_eq!(plain, EIGHT_GB_BUDGET / 10 * 8, "with neither on, as before");
        assert_eq!(plain - upscaled, UPSCALER_ROOM);
        let f = Figures { budget: EIGHT_GB_BUDGET, system: EIGHT_GB_BUDGET, used: 4 * GIB };
        assert_eq!(placement_room_since(f, 0, LOADS_UPSCALED), upscaled - 4 * GIB);
        assert_eq!(placement_room_since(f, 0, LOADS), plain - 4 * GIB);
        // A placement that fits under four fifths but eats the upscaler's room is refused.
        let f = Figures { used: upscaled, ..f };
        assert_eq!(placement_room_since(f, 0, LOADS_UPSCALED), 0);
        assert!(placement_room_since(f, 0, LOADS) >= UPSCALER_ROOM);
    }

    const LOADS: Placing = Placing { awaits: false, to_target: false };
    const LOADS_UPSCALED: Placing = Placing { awaits: true, to_target: false };

    #[test]
    fn copies_fill_the_card_to_the_target_once_the_world_is_there() {
        // Of a budget in tenths of a GB, in MB: four fifths, less the upscaler's room, the target, less that room.
        for (tenths, fifths, awaited, target, target_awaited) in [
            (32, 2621, 2109, 3116, 2604),
            (52, 4259, 3747, 5158, 4646),
            (71, 5816, 5304, 7043, 6531),
            (110, 9011, 9011, 10912, 10912),
            (150, 12288, 12288, 14880, 14880),
        ] {
            let f = Figures { budget: tenths * GIB / 10, system: tenths * GIB / 10, used: 0 };
            let room = |awaits, to_target| placement_room_since(f, 0, Placing { awaits, to_target }) >> 20;
            let near = |is: u64, want: u64| assert!(is.abs_diff(want) <= 1, "{tenths}: {is} for {want}");
            near(room(false, false), fifths);
            near(room(true, false), awaited);
            near(room(false, true), target);
            near(room(true, true), target_awaited);
            // Never past the target, and none is left once the card is past it.
            let full = Figures { used: f.target(), ..f };
            assert_eq!(placement_room_since(full, 0, Placing { awaits: false, to_target: true }), 0);
            // What was allowed since the look counts.
            assert_eq!(placement_room_since(f, f.target(), Placing { awaits: false, to_target: true }), 0);
        }
    }

    #[test]
    fn the_target_is_filled_after_a_minute_of_the_world_and_by_large_copies() {
        let mut play = Play::new();
        let (mut draws, mut frames) = (0, 0);
        let mut second = |play: &mut Play, a_frame: u64, holds: bool| {
            (draws, frames) = (draws + 30 * a_frame, frames + 30);
            play.step(draws, frames, holds);
        };
        for _ in 0..WORLD_SETTLED - 1 {
            second(&mut play, 1500, false);
        }
        assert_eq!(play.placing(LARGE_COPY, false), LOADS);
        second(&mut play, 1500, false);
        assert_eq!(play.placing(LARGE_COPY, false), Placing { awaits: false, to_target: true });
        assert_eq!(play.placing(LARGE_COPY - 1, false), LOADS);
        // The upscaler's room is kept until its textures have been there for a while.
        assert!(play.placing(LARGE_COPY, true).awaits);
        for _ in 0..UPSCALER_SETTLED {
            assert!(play.placing(LARGE_COPY, true).awaits);
            second(&mut play, 1500, true);
        }
        assert!(!play.placing(LARGE_COPY, true).awaits);
        // A menu or a load: the fifth is kept again; the upscaler goes, and its room is kept for the next.
        second(&mut play, 20, false);
        assert_eq!(play.placing(LARGE_COPY, true), LOADS_UPSCALED);
    }

    #[test]
    fn a_card_of_twelve_gb_shares_the_pool_and_one_of_sixteen_does_not() {
        let of = |tenths: u64, in_tiles| shares(tenths * GIB / 10, in_tiles);
        for tenths in [32, 52, 71] {
            assert!(of(tenths, true) && of(tenths, false), "{tenths}");
        }
        assert!(of(110, true) && !of(110, false));
        assert!(!of(150, true) && !of(150, false));
    }

    #[test]
    fn cards_with_room_place_as_before_with_the_upscaler_on() {
        for budget in [SHARE_UNDER, 15 * GIB, 16 * GIB, 22 * GIB, 24 * GIB] {
            assert_eq!(placement_cap(budget, true), budget / 10 * 8, "budget {} MB", budget >> 20);
            assert_eq!(placement_cap(budget, false), budget / 10 * 8);
        }
    }

    #[test]
    fn the_target_is_unchanged_by_the_upscaler_room() {
        // (LarpCity PR #5691: the margin is a thirty-second now.)
        let f = Figures { budget: EIGHT_GB_BUDGET, system: EIGHT_GB_BUDGET, used: 0 };
        assert_eq!(f.target(), EIGHT_GB_BUDGET - EIGHT_GB_BUDGET / 32);
    }

    // LarpCity PR #5691: the streaming pressure.
    const PRESSED: Sample =
        Sample { refused: 1000, pool_milli: 1000, card_over: false, outside: None, since: Duration::from_millis(77) };
    const CALM: Sample = Sample { refused: 0, pool_milli: 700, ..PRESSED };

    fn run(p: &mut Pressure, s: Sample, frames: u32) -> Vec<u32> {
        (0..frames).filter_map(|_| p.step(s)).collect()
    }

    #[test]
    fn far_bands_are_thinned_first_and_the_nearest_last() {
        for level in 0..=MOST_PRESSURE {
            for band in 0..3 {
                assert!(adaptive_drop(level, band) >= adaptive_drop(level, band + 1), "level {level} band {band}");
            }
            if level < MOST_PRESSURE {
                for band in 0..=3 {
                    assert!(adaptive_drop(level, band) <= adaptive_drop(level + 1, band));
                }
            }
        }
        assert_eq!((0..=3).map(|b| adaptive_drop(0, b)).collect::<Vec<_>>(), [0, 0, 0, 0]);
        assert_eq!((0..=3).map(|b| adaptive_drop(1, b)).collect::<Vec<_>>(), [1, 1, 0, 0]);
        assert_eq!((0..=3).map(|b| adaptive_drop(3, b)).collect::<Vec<_>>(), [2, 2, 1, 1]);
        assert_eq!((0..=3).map(|b| adaptive_drop(4, b)).collect::<Vec<_>>(), [2, 2, 2, 1]);
        assert_eq!((0..=3).map(|b| adaptive_drop(MOST_PRESSURE, b)).collect::<Vec<_>>(), [2, 2, 2, 2]);
    }

    #[test]
    fn a_card_with_room_is_never_thinned() {
        let mut p = Pressure::default();
        assert!(run(&mut p, CALM, 10_000).is_empty());
        assert!(run(&mut p, Sample { pool_milli: 950, ..CALM }, 10_000).is_empty());
        assert_eq!(p.level, 0);
    }

    #[test]
    fn refusals_raise_fast_and_calm_lowers_slowly() {
        let mut p = Pressure::default();
        assert_eq!(run(&mut p, PRESSED, RAISE_FRAMES * MOST_PRESSURE), [1, 2, 3, 4, 5]);
        // Held at the most.
        assert!(run(&mut p, PRESSED, 1000).is_empty());
        // A full pool that takes what it asks for holds the level.
        assert!(run(&mut p, Sample { pool_milli: 990, ..CALM }, 10_000).is_empty());
        assert_eq!(run(&mut p, CALM, LOWER_FRAMES - 1), Vec::<u32>::new());
        assert_eq!(run(&mut p, CALM, 1), [4]);
        // The card past its target presses as refusals do.
        let mut q = Pressure::default();
        assert_eq!(run(&mut q, Sample { pool_milli: 500, card_over: true, ..CALM }, RAISE_FRAMES), [1]);
    }

    #[test]
    fn a_small_cards_target_leaves_a_thirty_second_of_its_budget() {
        let f = |budget: u64| Figures { budget, system: budget, used: 0 };
        // A 6 GB laptop's budget: 5226 MB, the target 163 MB under it.
        assert_eq!(f(5226 << 20).target() >> 20, 5226 - 5226 / 32 - 1);
        // A small budget keeps the least margin.
        assert_eq!(f(4096 << 20).target(), (4096 - 160) << 20);
        // A large one a thirty-second.
        assert_eq!(f(16 << 30).target(), (16 << 30) - (512 << 20));
    }

    #[test]
    fn the_card_past_its_target_thins_far_bands_only_and_holds() {
        const OVER: Sample = Sample { pool_milli: 500, card_over: true, ..CALM };
        let mut p = Pressure::default();
        // Raised to the card's most and held there, however long.
        assert_eq!(run(&mut p, OVER, 100_000), (1..=CARD_OVER_MOST).collect::<Vec<_>>());
        // Refusals raise past it; the card past its target alone then
        // lowers back to its most, not below.
        let hot = Sample { refused: 5, pool_milli: 1000, ..OVER };
        assert_eq!(run(&mut p, hot, RAISE_FRAMES * 3), [3, 4, 5]);
        let levels = run(&mut p, OVER, 1_000_000);
        assert_eq!(levels.last(), Some(&CARD_OVER_MOST));
        assert!(levels.iter().all(|&l| l >= CARD_OVER_MOST));
    }

    #[test]
    fn a_lowering_undone_soon_after_asks_for_a_longer_calm() {
        let mut p = Pressure::default();
        run(&mut p, PRESSED, RAISE_FRAMES * 2);
        assert_eq!(p.level, 2);
        assert_eq!(run(&mut p, CALM, LOWER_FRAMES), [1]);
        // Pressed again at once: a bounce.
        assert_eq!(run(&mut p, PRESSED, RAISE_FRAMES), [2]);
        assert_eq!(p.bounces, 1);
        assert!(run(&mut p, CALM, LOWER_FRAMES * 2 - 1).is_empty());
        assert_eq!(run(&mut p, CALM, 1), [1]);
        // Bounces are bounded.
        for _ in 0..10 {
            run(&mut p, PRESSED, RAISE_FRAMES);
            run(&mut p, CALM, LOWER_FRAMES << MOST_BOUNCES);
        }
        assert!(p.bounces <= MOST_BOUNCES);
    }

    /// A 4 GB card at 13 FPS, past its target as it always is, with `mb` of streamed textures outside.
    fn outside(mb: u64) -> Sample {
        Sample { card_over: true, outside: Some(Card::by_outside(mb << 20)), ..CALM }
    }

    fn small_card() -> Pressure {
        Pressure { card_most: 4, ..Pressure::NEW }
    }

    /// The changes of the level, by the second they come in, over `seconds` with `mb` outside at each: given the
    /// second and the level.
    fn over_time(p: &mut Pressure, seconds: u64, mut mb: impl FnMut(f64, u32) -> u64) -> Vec<(f64, u32)> {
        let mut changes = Vec::new();
        let mut at = 0.0;
        while at < seconds as f64 {
            let s = outside(mb(at, p.level));
            at += s.since.as_secs_f64();
            changes.extend(p.step(s).map(|level| (at, level)));
        }
        changes
    }

    #[test]
    fn what_lies_outside_has_a_wide_gap_between_too_much_and_calm() {
        let cards = [0, 95, 96, 256, 257, 1300].map(|mb| Card::by_outside(mb << 20));
        assert_eq!(cards, [Card::Calm, Card::Calm, Card::Holds, Card::Holds, Card::Over, Card::Over]);
    }

    #[test]
    fn the_level_falls_back_in_a_calm_place_after_loading() {
        let mut p = small_card();
        assert_eq!(run(&mut p, outside(408), 100), [1, 2, 3, 4], "the world loads");
        // By the whole use it would stay for good.
        assert!(run(&mut { p }, Sample { outside: None, ..outside(40) }, 100_000).is_empty());
        // Between the two it stays, too.
        assert!(run(&mut p, outside(200), 10_000).is_empty());
        let changes = over_time(&mut p, 60, |_, _| 40);
        assert_eq!(changes.iter().map(|c| c.1).collect::<Vec<_>>(), [3, 2, 1, 0]);
        for (i, (at, _)) in changes.iter().enumerate() {
            let calm = 10.0 * (i + 1) as f64;
            assert!((calm..calm + 1.0).contains(at), "{at} s");
        }
        assert_eq!(p.bounces, 0);
        // By the clock, not by the frames: at 60 FPS it takes as long.
        let mut fast = Pressure { level: 4, ..small_card() };
        let quick = Sample { since: Duration::from_millis(16), ..outside(40) };
        assert!(run(&mut fast, quick, 600).is_empty());
        assert_eq!(run(&mut fast, quick, 30), [3]);
    }

    #[test]
    fn a_place_that_swings_between_two_levels_changes_them_no_more_than_once_a_minute() {
        // At level 4 the textures fit; at 3 they do not, once they are there after some seconds.
        for seconds in [1.0, 5.0, 40.0, 100.0] {
            let mut p = Pressure { level: 4, ..small_card() };
            let mut last = (4, 0.0);
            let changes = over_time(&mut p, 3600, |at, level| {
                if last.0 != level {
                    last = (level, at);
                }
                let settled = at - last.1 >= seconds;
                if (level >= 4) == settled { 60 } else { 300 }
            });
            let first = changes.iter().find(|c| c.1 == 4).expect("it is undone").0;
            let after: Vec<f64> = changes.iter().map(|c| c.0 - first).filter(|&at| at > 0.0).collect();
            assert!(!after.is_empty());
            for (i, at) in after.iter().enumerate() {
                assert!((i + 1) as f64 <= at / 60.0, "{seconds}: change {} after {at} s", i + 1);
            }
        }
        // A street and a square in turns, 20 seconds each: after the first round it stays as the street needs it.
        let mut p = Pressure { level: 4, ..small_card() };
        let changes = over_time(&mut p, 1800, |at, _| if (at as u64 / 20).is_multiple_of(2) { 40 } else { 500 });
        assert!(changes.iter().all(|c| c.0 < 60.0), "{changes:?}");
        assert_eq!((p.level, p.bounces), (4, 1));
    }

    #[test]
    fn a_lowering_that_stands_takes_a_bounce_off() {
        let mut p = Pressure { level: 4, bounces: 1, ..small_card() };
        let changes = over_time(&mut p, 300, |_, _| 0);
        let at: Vec<u64> = changes.iter().map(|c| c.0 as u64).collect();
        assert_eq!(at, [120, 240, 250, 260]);
        assert_eq!((p.level, p.bounces), (0, 0));
    }

    #[test]
    fn the_titles_full_pool_raises_and_holds_whatever_lies_outside() {
        let mut p = small_card();
        assert_eq!(run(&mut p, Sample { refused: 5, ..outside(0) }, RAISE_FRAMES * MOST_PRESSURE), [1, 2, 3, 4, 5]);
        assert!(run(&mut p, Sample { pool_milli: 950, ..outside(0) }, 10_000).is_empty());
        // Past what the card alone raises it to, it comes down with the card over, and not below.
        assert_eq!(run(&mut p, outside(500), 10_000), [4]);
    }
}
