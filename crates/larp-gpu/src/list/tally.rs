//! TENSOR: what became of the title's indirect executions, and of the work its shadows are made by, counted on the
//! threads that record.
//!
//! A frame of the world leaves some 700 indirect executions out on purpose (the programs that shade ray hits, where no
//! ray hits: `crate::pipeline::shades_no_hits`). Counted together with those that are lost, a lost one could not be seen.
//!
//! The title draws the sun's cascades with programs of one family (`CascadeShadows`), some 1,500 draws a frame, and the
//! maps of its lamps in a phase of their own ("paraboloid shadows") with others: `LinearDepth` and `DepthSkin`, the hair
//! with `LocalShadow`. A lamp's map is kept and drawn again only when something moves in its light: 20 to 230 draws a
//! frame while there is movement, none where the world stands. The cascades are laid over the picture with one dispatch for
//! each way of reading them. All of these are counted, for a line a minute ([`shadows_second`]): where the shadows went
//! from the picture, it says whether they were drawn, and into what. (The first form of this looked for the lamps' draws
//! among the cascades' programs and said "0.0, none yet" for two days.)
//!
//! A minute's mean hides a frame without shadows. So each frame is also looked at by itself, from one present of the
//! title to the next ([`Watch`]), and a line tells where the sun's shadows were not laid over the picture though they
//! were in the frame before, where the draws into the cascades fell to under a third, and where the atlas of the cascades
//! has another size; at most [`MOST_EVENTS`] lines a minute. `LARP_SHADOW_EVENTS=0` (a live switch): no such lines.
//! What is counted is what was recorded: how much of an indirect draw the card then found to do is not known here.

use std::cell::Cell;
use std::collections::HashSet;
use std::sync::atomic::{AtomicU32, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use crate::object::This;

/// What became of an indirect execution.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Indirect {
    /// The host runs it, or nothing of it exists.
    Ran,
    /// Not recorded on purpose: the picture is the same without it, or it was asked for.
    LeftOut,
    /// It could not be recorded, and why.
    Lost(&'static str),
}

/// What a program of the title does for its shadows.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Shadows {
    /// Draws what throws them, into a cascade of the sun or the map of a lamp: into which, the map says ([`map_of`]).
    Caster,
    /// Lays the sun's cascades over the picture, tile by tile.
    Sun,
}

impl Shadows {
    /// By the program's name.
    pub(crate) fn of(name: &str) -> Option<Self> {
        let bare = crate::cullfirst::bare(name);
        if bare.starts_with("CS_ShadowRenderTiledCascades") {
            Some(Shadows::Sun)
        } else {
            let casts = ["CascadeShadows", "LinearDepth", "DepthSkin", "LocalShadow"].iter().any(|of| bare.contains(of));
            (casts && !bare.starts_with("CS_")).then_some(Shadows::Caster)
        }
    }
}

/// The counters: of indirect executions, then of the shadows' work.
const LEFT_OUT: usize = 0;
const LOST: usize = 1;
const SHADOWS: usize = 2;
const CASCADES: usize = SHADOWS;
const LAMPS: usize = SHADOWS + 1;
const SUN: usize = SHADOWS + 2;
/// The shadows' draws and dispatches that the host does not run.
const NOT_RUN: usize = SHADOWS + 3;
/// The draws that ran without the depth texture they are for.
const NO_MAP: usize = SHADOWS + 4;
const COUNTS: usize = SHADOWS + 5;
/// Those of the shadows.
const OF_SHADOWS: usize = COUNTS - SHADOWS;

/// As the draws' own counters (`crate::draw`): a line for each thread, for one of all threads goes from core to core.
const SHARDS: usize = 16;
#[repr(align(128))]
struct Shard([AtomicU64; COUNTS]);
static COUNTED: [Shard; SHARDS] = [const { Shard([const { AtomicU64::new(0) }; COUNTS]) }; SHARDS];

fn count(what: usize) {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    thread_local! {
        static MINE: Cell<usize> = const { Cell::new(usize::MAX) };
    }
    let mine = MINE.with(|mine| {
        if mine.get() == usize::MAX {
            mine.set(NEXT.fetch_add(1, Relaxed) % SHARDS);
        }
        mine.get()
    });
    COUNTED[mine].0[what].fetch_add(1, Relaxed);
}

/// All that was counted of `what` since the start. (The counters only grow: a frame and a second look at them each for
/// itself.)
fn total(what: usize) -> u64 {
    COUNTED.iter().map(|shard| shard.0[what].load(Relaxed)).sum()
}

/// What came to `what` since the last call.
fn take(what: usize) -> u64 {
    static TAKEN: [AtomicU64; COUNTS] = [const { AtomicU64::new(0) }; COUNTS];
    let all = total(what);
    all.saturating_sub(TAKEN[what].swap(all, Relaxed))
}

/// Indirect executions left out on purpose since the last call.
pub(crate) fn take_left_out() -> u64 {
    take(LEFT_OUT)
}

/// Those lost since the last call.
pub(crate) fn take_lost() -> u64 {
    take(LOST)
}

/// So many warnings of lost executions for each reason, then none: a build of the title that the layer reads wrong would
/// lose them all. For each reason apart: a first start loses many to pipelines still being made, and any other loss
/// must be told after that all the same.
const MOST_WARNINGS: usize = 50;

/// What was lost and why, as far as it was told.
#[derive(Default)]
struct Told {
    /// By the pipeline's address: the names are looked for in the whole of its programs' containers, too dear for
    /// every loss while hundreds a frame wait for their pipelines.
    pipelines: HashSet<(usize, &'static str)>,
    programs: HashSet<(String, &'static str)>,
}

impl Told {
    /// The program's name (`name`, asked once for a pipeline and reason), if `reason` is new for it and there is room
    /// for its warning.
    fn first(&mut self, pipeline: usize, reason: &'static str, name: impl FnOnce() -> String) -> Option<String> {
        if !self.pipelines.insert((pipeline, reason))
            || self.programs.iter().filter(|told| told.1 == reason).count() >= MOST_WARNINGS
        {
            return None;
        }
        let program = name();
        self.programs.insert((program.clone(), reason)).then_some(program)
    }
}

/// Counts an execution with the pipeline `pipeline` bound that became `end`. A lost one is told once for each program
/// and reason; `asked`: its kind, the bytes between its records and the most of them.
pub(super) fn indirect(end: Indirect, pipeline: This, asked: (Option<u32>, u32, u32)) {
    let reason = match end {
        Indirect::Ran => return,
        Indirect::LeftOut => {
            // (Hundreds in a frame of the world: so one in which nothing is done for the shadows is seen as such.)
            tick();
            return count(LEFT_OUT);
        }
        Indirect::Lost(reason) => reason,
    };
    count(LOST);
    thread_local! {
        /// The last one lost here: a pipeline loses the same way hundreds of times in a row.
        static LAST: Cell<(usize, &'static str)> = const { Cell::new((usize::MAX, "")) };
    }
    if LAST.with(|last| last.replace((pipeline as usize, reason))) == (pipeline as usize, reason) {
        return;
    }
    static TOLD: Mutex<Option<Told>> = Mutex::new(None);
    let first = (TOLD.lock().unwrap_or_else(PoisonError::into_inner))
        .get_or_insert_with(Told::default)
        .first(pipeline as usize, reason, || crate::pipeline::program_names(pipeline));
    if let Some(program) = first {
        let (kind, stride, max) = asked;
        tracing::warn!(%program, reason, ?kind, stride, max, "indirect execution: lost (said once for each program and reason)");
    }
}

/// A dispatch of a program that lays the sun's cascades over the picture; `ran`: the host runs it.
pub(crate) fn sun(ran: bool) {
    tick();
    count(if ran { SUN } else { NOT_RUN });
}

/// What the sun's cascades and the maps of lamps drawn into last are like: width, height and slices ([`packed`]).
static SHAPES: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];
/// The depth textures that draws of the shadows went without since the last line, by address.
static MISSING: Mutex<Option<HashSet<usize>>> = Mutex::new(None);

fn packed(width: u64, height: u32, slices: u16) -> u64 {
    width.min(0xFF_FFFF) << 40 | u64::from(height.min(0xFF_FFFF)) << 16 | u64::from(slices)
}

fn shape(packed: u64) -> String {
    match (packed >> 40, packed >> 16 & 0xFF_FFFF, packed & 0xFFFF) {
        (0, ..) => "none yet".to_owned(),
        (width, height, 0 | 1) => format!("{width}x{height}"),
        (width, height, slices) => format!("{width}x{height}x{slices}"),
    }
}

/// Which counter a draw of what throws shadows into a depth texture of this size is of. The sun's four cascades lie one
/// below the other in one texture, each as high as it is wide (`find_place` in `shaders/replace/sun_shadows.hlsli`:
/// 1280x5120, or 640x2560 at half size). The cascades' programs also draw into the sides of a box of 16x32x8 cells in
/// which the title notes roughly where things stand (`EntityCoarseVoxelization`), at night and in rooms too, where the sun
/// throws nothing: those are no shadows. The rest are lamps' maps: a round lamp's has six slices or three, a spot's one.
fn map_of(width: u64, height: u32, slices: u16) -> Option<usize> {
    const OF_THE_BOX: u64 = 32;
    if width <= OF_THE_BOX {
        None
    } else if slices <= 1 && u64::from(height) == 4 * width {
        Some(CASCADES)
    } else {
        Some(LAMPS)
    }
}

/// A draw of what throws a shadow, with the title's depth texture `map` set. `ran`: the host runs it; `there`: with the
/// map's host texture (one that could not be made leaves the draw without a target, and nothing else says so).
pub(crate) fn caster(ran: bool, there: bool, map: This) {
    let frame = tick();
    if !ran {
        return count(NOT_RUN);
    }
    // (Not kept with the last map below: the set begins anew with each line.)
    if !there {
        MISSING.lock().unwrap_or_else(PoisonError::into_inner).get_or_insert_with(HashSet::new).insert(map as usize);
        return count(NO_MAP);
    }
    thread_local! {
        /// The map drawn into last on this thread, in which frame, its counter and its shape: a map gets its draws one
        /// after another. (Asked anew in each frame: another texture may have come to the address.)
        static LAST: Cell<(usize, u64, Option<usize>, u64)> = const { Cell::new((0, 0, None, 0)) };
    }
    let last = LAST.with(Cell::get);
    let (of, shape) = if (last.0, last.1) == (map as usize, frame) {
        (last.2, last.3)
    } else {
        let Some(texture) = crate::resource::host_resource(map) else { return };
        // SAFETY: a live host texture.
        let desc = unsafe { texture.GetDesc() };
        let of = map_of(desc.Width, desc.Height, desc.DepthOrArraySize);
        (of, packed(desc.Width, desc.Height, desc.DepthOrArraySize))
    };
    LAST.with(|last| last.set((map as usize, frame, of, shape)));
    if let Some(of) = of {
        let last = &SHAPES[of - CASCADES];
        if last.load(Relaxed) != shape {
            last.store(shape, Relaxed);
        }
        count(of);
    }
}

/// The lines about single frames ([`Watch`]).
static EVENTS: crate::live::Live = crate::live::Live::new("LARP_SHADOW_EVENTS", true);
/// So many of them a minute.
const MOST_EVENTS: u32 = 20;
/// Fewer draws into the cascades than this are no frame to compare with: the sun is setting, or a menu is open.
const FEWEST_DRAWS: u64 = 60;

/// What was recorded for the sun's shadows between two presents of the title.
#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
struct Frame {
    /// The presents before it.
    number: u64,
    /// The draws into the cascades, and the dispatches that lay them over the picture.
    draws: u64,
    passes: u64,
    /// The shadows' draws and dispatches, lamps' too, that were not run or had no map.
    lost: u64,
    /// The atlas drawn into last ([`packed`]); 0 without a draw.
    atlas: u64,
}

/// Whether what `this` frame lacks lies in the frames beside it. The title records on several threads, and a present may
/// fall into the middle of that: then one frame has the more for what the other has the less. `counts`: of two frames
/// before, this one and the next.
fn moved([earlier, before, this, after]: [u64; 4]) -> bool {
    let usual = if earlier == 0 { before } else { earlier };
    let more = before.saturating_sub(usual) + after.saturating_sub(usual);
    2 * more >= usual.saturating_sub(this).max(1)
}

/// The frames as they pass. Each is looked at once the next is known.
struct Watch {
    /// The counters at the end of the last frame: draws, dispatches, lost.
    counted: [u64; 3],
    /// The last three frames, the newest last.
    frames: [Frame; 3],
    /// The last atlas drawn into.
    atlas: u64,
    /// The first frame without the sun's shadows over the picture, once that was found.
    gone: Option<u64>,
    /// The minute, the lines told in it, and those that were not since the last one told.
    minute: Option<Instant>,
    told: u32,
    held: u32,
}

impl Watch {
    const fn new() -> Self {
        const NONE: Frame = Frame { number: 0, draws: 0, passes: 0, lost: 0, atlas: 0 };
        Watch { counted: [0; 3], frames: [NONE; 3], atlas: 0, gone: None, minute: None, told: 0, held: 0 }
    }

    /// `after` is over: what there is to say of the frame before it.
    fn over(&mut self, after: Frame) -> Option<String> {
        let [earlier, before, this] = self.frames;
        self.frames = [before, this, after];
        let mut said = Vec::new();
        let passes = [earlier, before, this, after].map(|frame| frame.passes);
        if this.passes == 0 && before.passes > 0 && !moved(passes) {
            self.gone = Some(this.number);
            said.push(format!("the sun's shadows not laid over the picture ({} dispatches before, {} after)", before.passes, after.passes));
        } else if this.passes > 0 && let Some(gone) = self.gone.take() {
            said.push(format!("the sun's shadows over the picture again after {} frames", this.number.saturating_sub(gone)));
        }
        let draws = [earlier, before, this, after].map(|frame| frame.draws);
        if before.draws >= FEWEST_DRAWS && 3 * this.draws < before.draws && !moved(draws) {
            said.push(format!("{} draws into the cascades ({} before, {} after)", this.draws, before.draws, after.draws));
        }
        if this.atlas != 0 {
            let was = std::mem::replace(&mut self.atlas, this.atlas);
            if was != 0 && was != this.atlas {
                said.push(format!("the cascades' atlas {} after {}", shape(this.atlas), shape(was)));
            }
        }
        if said.is_empty() {
            return None;
        }
        if this.lost != 0 {
            said.push(format!("{} of the shadows' draws and dispatches not run or without their map", this.lost));
        }
        Some(format!("shadows, frame {}: {}", this.number, said.join("; ")))
    }

    /// Whether a line may be told at `now`, and how many were not since the last.
    fn may_tell(&mut self, now: Instant) -> Option<u32> {
        if self.minute.is_none_or(|from| now.duration_since(from) >= Duration::from_secs(60)) {
            (self.minute, self.told) = (Some(now), 0);
        }
        if self.told >= MOST_EVENTS {
            self.held += 1;
            return None;
        }
        self.told += 1;
        Some(std::mem::take(&mut self.held))
    }
}

/// Asked before anything is counted: with the first call after a present the frame before it is over. The number of the
/// frame now recorded.
fn tick() -> u64 {
    static SEEN: AtomicU64 = AtomicU64::new(0);
    let now = crate::queue::presented();
    let seen = SEEN.load(Relaxed);
    if now > seen && SEEN.compare_exchange(seen, now, Relaxed, Relaxed).is_ok() {
        frame_over(seen, now);
    }
    now
}

/// Frame `number` is over, and `now` is recorded: those between had nothing that is counted here.
#[cold]
fn frame_over(number: u64, now: u64) {
    static WATCH: Mutex<Watch> = Mutex::new(Watch::new());
    let mut watch = WATCH.lock().unwrap_or_else(PoisonError::into_inner);
    let counted = [total(CASCADES), total(SUN), total(NOT_RUN) + total(NO_MAP)];
    let before = std::mem::replace(&mut watch.counted, counted);
    let [draws, passes, lost] = std::array::from_fn(|k| counted[k].saturating_sub(before[k]));
    let atlas = if draws == 0 { 0 } else { SHAPES[0].load(Relaxed) };
    let empty = (number + 1..now).take(watch.frames.len()).map(|number| Frame { number, ..Frame::default() });
    for frame in std::iter::once(Frame { number, draws, passes, lost, atlas }).chain(empty) {
        let Some(line) = watch.over(frame).filter(|_| EVENTS.on()) else { continue };
        match watch.may_tell(Instant::now()) {
            Some(0) => tracing::info!("{line}"),
            Some(held) => tracing::info!("{line} ({held} such lines before it left out)"),
            None => {}
        }
    }
}

/// What the title's settings block holds of `rt_directional_shadows`, `rt_local_shadows`, `rt_lod_light_shadows` and
/// `rt_dynamic_shadows` ([`shadow_settings`]).
static SETTINGS: [AtomicU32; 4] = [const { AtomicU32::new(UNKNOWN) }; 4];
const UNKNOWN: u32 = u32::MAX;

/// The runtime gives the title a settings block with these values of the four settings for traced shadows.
pub fn shadow_settings(values: [u32; 4]) {
    for (to, value) in SETTINGS.iter().zip(values) {
        to.store(value, Relaxed);
    }
}

/// What was counted since the last line.
#[derive(Clone, Copy, Debug)]
struct Since {
    at: Instant,
    seconds: u32,
    /// Seconds in which nothing was drawn into the cascades.
    empty: u32,
    frames: f64,
    counted: [u64; OF_SHADOWS],
}

impl Since {
    fn new(at: Instant) -> Self {
        Since { at, seconds: 0, empty: 0, frames: 0.0, counted: [0; OF_SHADOWS] }
    }

    fn second(&mut self, frames: f64, counted: [u64; OF_SHADOWS]) {
        self.seconds += 1;
        self.empty += u32::from(counted[CASCADES - SHADOWS] == 0);
        self.frames += frames;
        for (all, new) in self.counted.iter_mut().zip(counted) {
            *all += new;
        }
    }

    /// The line; `missing`: the depth textures that draws went without, `untwinned`: those left without a twin
    /// meanwhile.
    fn line(&self, shapes: [u64; 2], missing: usize, untwinned: u64, settings: [u32; 4]) -> String {
        let each = |what: usize| self.counted[what - SHADOWS] as f64 / self.frames.max(1.0);
        let [directional, local, lod, dynamic] =
            settings.map(|value| if value == UNKNOWN { "?".to_owned() } else { value.to_string() });
        format!(
            "shadows, per frame of the last {} s: {:.1} draws into the sun's cascades ({}; none in {} of the seconds), \
             {:.1} into lamp maps ({}), {:.1} dispatches of CS_ShadowRenderTiledCascades*; {} draws and dispatches \
             not run, {} draws without their depth texture ({missing} textures not made), {untwinned} depth textures \
             left without a twin; in use: rt_directional_shadows {directional}, rt_local_shadows {local}, \
             rt_lod_light_shadows {lod}, rt_dynamic_shadows {dynamic}",
            self.seconds,
            each(CASCADES),
            shape(shapes[0]),
            self.empty,
            each(LAMPS),
            shape(shapes[1]),
            each(SUN),
            self.counted[NOT_RUN - SHADOWS],
            self.counted[NO_MAP - SHADOWS],
        )
    }
}

/// Once a second, of `frames` frames: adds up what the shadows were made by, and says it once a minute from the first
/// one drawn on.
pub(crate) fn shadows_second(frames: f64) {
    const EVERY: Duration = Duration::from_secs(60);
    static SINCE: Mutex<Option<Since>> = Mutex::new(None);
    /// `crate::resource::TWINS[1]` at the last line.
    static UNTWINNED: AtomicU64 = AtomicU64::new(0);
    let counted: [u64; OF_SHADOWS] = std::array::from_fn(|what| take(SHADOWS + what));
    let mut since = SINCE.lock().unwrap_or_else(PoisonError::into_inner);
    if since.is_none() && counted == [0; OF_SHADOWS] {
        return;
    }
    let now = Instant::now();
    let since = since.get_or_insert_with(|| Since::new(now));
    since.second(frames, counted);
    if now.duration_since(since.at) < EVERY {
        return;
    }
    let missing = MISSING.lock().unwrap_or_else(PoisonError::into_inner).take().map_or(0, |missing| missing.len());
    let untwinned = crate::resource::TWINS[1].load(Relaxed);
    let new = untwinned.saturating_sub(UNTWINNED.swap(untwinned, Relaxed));
    let line = since.line(
        SHAPES.each_ref().map(|shape| shape.load(Relaxed)),
        missing,
        new,
        SETTINGS.each_ref().map(|value| value.load(Relaxed)),
    );
    tracing::info!("{line}");
    *since = Since::new(now);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn programs_are_known_by_their_names() {
        assert_eq!(Shadows::of("group:MS_VS_CascadeShadows_draw_f6ce4799"), Some(Shadows::Caster));
        assert_eq!(Shadows::of("MSNC_VS_CascadeShadows_drawskinnedTexture_a14f0f80"), Some(Shadows::Caster));
        assert_eq!(Shadows::of("CS_ShadowRenderTiledCascades_9945271c"), Some(Shadows::Sun));
        assert_eq!(Shadows::of("CS_ShadowRenderTiledCascadesAlphaCB_9945271c"), Some(Shadows::Sun));
        assert_eq!(Shadows::of("CS_ShadowRenderTiledMiscCB_9945271c"), None);
        // What draws the lamps' maps, and a program of the same words that computes.
        for name in [
            "group:MS_VS_LinearDepth_1",
            "MSNC_VS_LinearDepthSkin_1",
            "MS_VS_LinearDepthPreSkin_1",
            "MS_VS_DepthSkin_1",
            "PS_LinearDepthOpaque_1",
            "PS_SmhLocalShadow_1",
        ] {
            assert_eq!(Shadows::of(name), Some(Shadows::Caster), "{name}");
        }
        assert_eq!(Shadows::of("CS_LinearDepthDownsample_1"), None);
        assert_eq!(Shadows::of("PS_TexturedDeferred_62941270"), None);
        assert_eq!(Shadows::of("CS_RaytracingResolve_12345678"), None);
    }

    #[test]
    fn a_loss_is_told_once_for_each_program_and_reason() {
        let mut told = Told::default();
        let mut first = |pipeline: usize, name: &str, reason: &'static str| {
            told.first(pipeline, reason, || name.to_owned()).is_some()
        };
        assert!(first(1, "a", "no pipeline"));
        assert!(!first(1, "a", "no pipeline"));
        // Another pipeline of the same program.
        assert!(!first(2, "a", "no pipeline"));
        assert!(first(1, "a", "no arguments"));
        assert!(first(3, "b", "no pipeline"));
        let more = (0..2 * MOST_WARNINGS).filter(|&k| first(10 + k, &k.to_string(), "no pipeline")).count();
        assert_eq!(more, MOST_WARNINGS - 2);
        // One reason told that often leaves room for the others.
        assert!(first(4, "c", "no arguments"));
    }

    #[test]
    fn the_name_of_a_lost_pipeline_is_asked_once() {
        let mut told = Told::default();
        assert_eq!(told.first(1, "no pipeline", || "a".to_owned()).as_deref(), Some("a"));
        assert!(told.first(1, "no pipeline", || panic!("asked again")).is_none());
    }

    #[test]
    fn a_map_is_known_by_its_shape() {
        // The sun's atlas: four squares one below the other, whole and at half size.
        assert_eq!([(1280, 5120), (640, 2560)].map(|(width, height)| map_of(width, height, 1)), [Some(CASCADES); 2]);
        // The box in which things are noted roughly.
        assert_eq!([(16, 8), (32, 16), (8, 32)].map(|(width, height)| map_of(width, height, 1)), [None; 3]);
        // A spot's map has one slice, a round lamp's several.
        assert_eq!([1, 3, 6].map(|slices| map_of(256, 256, slices)), [Some(LAMPS); 3]);
        assert_eq!(shape(packed(2048, 1024, 1)), "2048x1024");
        assert_eq!(shape(packed(256, 256, 3)), "256x256x3");
        assert_eq!(shape(0), "none yet");
    }

    /// The lines about frames of so many draws and dispatches into an atlas so wide.
    fn watched(frames: &[(u64, u64, u64)]) -> Vec<String> {
        let mut watch = Watch::new();
        let frame = |(number, &(draws, passes, width)): (usize, &(u64, u64, u64))| Frame {
            number: number as u64,
            draws,
            passes,
            lost: 0,
            atlas: packed(width, 4 * width as u32, u16::from(width != 0)),
        };
        frames.iter().enumerate().map(frame).filter_map(|frame| watch.over(frame)).collect()
    }

    #[test]
    fn a_frame_without_shadows_is_told_and_their_return() {
        const FULL: (u64, u64, u64) = (1200, 8, 1280);
        assert_eq!(watched(&[FULL; 6]), [""; 0]);
        let lines = watched(&[FULL, FULL, (0, 0, 0), FULL, FULL]);
        assert_eq!(lines.len(), 2, "{lines:?}");
        assert!(lines[0].starts_with("shadows, frame 2: the sun's shadows not laid over the picture (8 dispatches before, 8 after)"));
        assert!(lines[0].contains("0 draws into the cascades (1200 before, 1200 after)"), "{lines:?}");
        assert!(lines[1].contains("again after 1 frames"), "{lines:?}");
        // The draws alone, and only where they fall.
        let lines = watched(&[FULL, FULL, (300, 8, 1280), (310, 8, 1280), FULL, FULL]);
        assert_eq!(lines, ["shadows, frame 2: 300 draws into the cascades (1200 before, 310 after)"]);
        // A few draws at dusk are no measure.
        assert_eq!(watched(&[(30, 8, 1280), (30, 8, 1280), (2, 8, 1280), (30, 8, 1280)]), [""; 0]);
    }

    #[test]
    fn work_counted_with_the_frame_beside_is_not_lost() {
        let (full, none, twice) = ((1200, 8, 1280), (0, 0, 0), (2400, 16, 1280));
        assert_eq!(watched(&[full, full, none, twice, full, full]), [""; 0]);
        assert_eq!(watched(&[full, full, twice, none, full, full]), [""; 0]);
    }

    #[test]
    fn another_size_of_the_atlas_is_told_once() {
        let (whole, half) = ((1200, 8, 1280), (1100, 8, 640));
        let lines = watched(&[whole, whole, half, half, half, whole, whole]);
        assert_eq!(lines, [
            "shadows, frame 2: the cascades' atlas 640x2560 after 1280x5120",
            "shadows, frame 5: the cascades' atlas 1280x5120 after 640x2560",
        ]);
    }

    #[test]
    fn a_minute_has_so_many_lines_and_the_next_says_what_was_left_out() {
        let mut watch = Watch::new();
        let now = Instant::now();
        let told = (0..MOST_EVENTS + 5).filter(|_| watch.may_tell(now).is_some()).count();
        assert_eq!(told, MOST_EVENTS as usize);
        assert_eq!(watch.may_tell(now + Duration::from_secs(61)), Some(5));
        assert_eq!(watch.may_tell(now + Duration::from_secs(62)), Some(0));
    }

    #[test]
    fn the_line_says_each_frames_draws_and_the_seconds_without_any() {
        let mut since = Since::new(Instant::now());
        since.second(20.0, [30_000, 4_000, 80, 0, 0]);
        since.second(20.0, [0, 4_000, 80, 7, 3]);
        let line = since.line([packed(2048, 2048, 1), packed(256, 256, 3)], 2, 1, [0, 0, UNKNOWN, 0]);
        for part in [
            "last 2 s: 750.0 draws into the sun's cascades (2048x2048; none in 1 of the seconds)",
            "200.0 into lamp maps (256x256x3), 4.0 dispatches of",
            "7 draws and dispatches not run, 3 draws without their depth texture (2 textures not made), 1 depth textures",
            "rt_directional_shadows 0, rt_local_shadows 0, rt_lod_light_shadows ?, rt_dynamic_shadows 0",
        ] {
            assert!(line.contains(part), "{part} in {line}");
        }
    }
}
