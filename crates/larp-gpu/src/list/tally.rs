//! TENSOR: what became of the title's indirect executions, and of the work its shadows are made by, counted on the
//! threads that record.
//!
//! A frame of the world leaves some 700 indirect executions out on purpose (the programs that shade ray hits, where no
//! ray hits: `crate::pipeline::shades_no_hits`). Counted together with those that are lost, a lost one could not be seen.
//!
//! The title draws the sun's cascades and the maps of lamps with programs of one family, some 1,500 and 230 draws a
//! frame, and lays the cascades over the picture with one dispatch for each way of reading them. All of these are
//! counted, for a line a minute ([`shadows_second`]): where the shadows went from the picture, it says whether they were
//! drawn, and into what.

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
    /// Draws what throws them, into a cascade of the sun or the map of a lamp.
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
            (!bare.starts_with("CS_") && bare.contains("CascadeShadows")).then_some(Shadows::Caster)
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

fn take(what: usize) -> u64 {
    COUNTED.iter().map(|shard| shard.0[what].swap(0, Relaxed)).sum()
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
        Indirect::LeftOut => return count(LEFT_OUT),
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

/// Which counter a draw into a shadow map of `slices` slices is of: the title's lamps have maps of several slices (one
/// for each of their sides), the sun's cascades lie in textures of one.
fn map_of(slices: u16) -> usize {
    if slices > 1 { LAMPS } else { CASCADES }
}

/// A draw of what throws a shadow, with the title's depth texture `map` set. `ran`: the host runs it; `there`: with the
/// map's host texture (one that could not be made leaves the draw without a target, and nothing else says so).
pub(crate) fn caster(ran: bool, there: bool, map: This) {
    if !ran {
        return count(NOT_RUN);
    }
    // (Not kept with the last map below: the set begins anew with each line.)
    if !there {
        MISSING.lock().unwrap_or_else(PoisonError::into_inner).get_or_insert_with(HashSet::new).insert(map as usize);
        return count(NO_MAP);
    }
    thread_local! {
        /// The map drawn into last on this thread, and its counter: a map gets its draws one after another.
        static LAST: Cell<(usize, usize)> = const { Cell::new((0, COUNTS)) };
    }
    let last = LAST.with(Cell::get);
    let of = if last.0 == map as usize {
        last.1
    } else {
        let Some(texture) = crate::resource::host_resource(map) else { return };
        // SAFETY: a live host texture.
        let desc = unsafe { texture.GetDesc() };
        let of = map_of(desc.DepthOrArraySize);
        SHAPES[of - CASCADES].store(packed(desc.Width, desc.Height, desc.DepthOrArraySize), Relaxed);
        of
    };
    LAST.with(|last| last.set((map as usize, of)));
    count(of);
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
    fn a_map_of_several_slices_is_a_lamps() {
        assert_eq!(map_of(1), CASCADES);
        assert_eq!(map_of(3), LAMPS);
        assert_eq!(shape(packed(2048, 1024, 1)), "2048x1024");
        assert_eq!(shape(packed(256, 256, 3)), "256x256x3");
        assert_eq!(shape(0), "none yet");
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
