//! TENSOR: compute programs run only in every n-th of the title's frames (`LARP_PROGRAM_EVERY`).
//!
//! `LARP_PROGRAM_EVERY=Primary_+IrradianceCache_:8,CS_Wind:2` names programs by how their names begin
//! (without the group, `CS_` and the hash) and how seldom they run (0: never). In the frames between,
//! what reads their results finds those of the last time: only for programs whose results stay good for
//! some frames, as a cache of the world's light does, and only for all the programs of a chain together
//! (joined by `+`: they run in the same frames).
//!
//! The frame is the title's own ([`title_frame`], said by the hook of its render phases for as long as a
//! phase records). A list is translated later and on another thread, when the title may be a frame on: so
//! the number goes into the list's recording with its calls (`crate::list`), and a chain is never cut in
//! two. Calls made outside a phase have no frame: their programs always run.
//!
//! After a camera cut or a load ([`cut`]) everything runs for some frames, these programs and the phases
//! recorded only every few frames alike: what the frames before left is of another place.
//!
//! Where the launch names no programs and the title's rays all miss (a GTX), [`BY_ITSELF`] is taken: work on what
//! changes slowly, 3 ms of a frame's 58 on a GTX 1650, of which every third frame does a third
//! (`LARP_SELDOM=0`, a live switch: all in every frame).
//!
//! `LARP_LEVERS_FILE=<file>` is for the bench: how seldom phases and programs run is read from that file
//! while the title runs, a few times a second, so that one scene shows what each of them costs
//! ([`levers`]). Its lines: `phase 21:0,33:2`, `program Primary_+IrradianceCache_:0`,
//! `switch LARP_X:0` (`crate::live`) and `set lod_scale=0.5` (a setting of the menu's); what is not
//! named goes back to what the launch asked for. A program can only be named as it is in `LARP_PROGRAM_EVERY` (at `:1` if it is to run every
//! frame until then).

use std::cell::Cell;
use std::collections::{BTreeMap, BTreeSet};
use std::sync::atomic::{
    AtomicU8, AtomicU64,
    Ordering::{Acquire, Relaxed, Release},
};
use std::sync::{Mutex, OnceLock};

#[derive(Debug, PartialEq)]
struct Rule {
    begin: Vec<String>,
    every: u64,
}

fn bare(name: &str) -> &str {
    let name = crate::cullfirst::bare(name);
    name.strip_prefix("CS_").unwrap_or(name)
}

fn parse(text: &str) -> Option<Vec<Rule>> {
    let mut rules = Vec::new();
    for part in text.split(',').map(str::trim).filter(|part| !part.is_empty()) {
        let (names, every) = part.rsplit_once(':')?;
        let begin: Vec<String> =
            names.split('+').map(|name| name.trim().trim_start_matches("CS_").to_owned()).filter(|name| !name.is_empty()).collect();
        let every = every.trim().parse().ok()?;
        if begin.is_empty() {
            return None;
        }
        rules.push(Rule { begin, every });
    }
    // (A program's rule is kept in one byte, 0: none, with [`WITHIN`].)
    (rules.len() < usize::from(WITHIN)).then_some(rules)
}

/// The wind's field; and the sky, its clouds and their light on the reflection map, one chain. The two take turns, so that
/// no frame does both. The numbers have to be odd: the title does a half of the wind and a quarter of the clouds by turns
/// of its frames.
///
/// Left as they are: the colour tables, whose memory the title gives to other work in every frame (two frames of three were
/// black in all shadows); the volume of the fine places, without which the culling lets more through than it saves; the
/// lamps' final list (`LightMixOutputCS`, 0.09 ms), which has other lamps in other places in every frame: resting, it
/// makes the streets flicker from dusk to dawn; and the caches of light in the world, though no ray finds a surface for
/// them here (named, at 1, for the levers): their tables lie about the camera and are moved on in every frame by what it
/// went, so a table of the frame before last misses a row of cells wherever it drove; and what finds no cell is not lit
/// as if it had one (without any, the picture was lighter and bluer by 4.5 of 255 in the median, 47 at most).
const BY_ITSELF: &str = "SkyRadianceCache_Camera:1,\
    ProjectionIteration+AdvectStep+AdvectFrom+PreProjection+PostProjection+CopyLatestWindField+CopyWindFieldBefore+ApplyAeroWakes\
    +MarkBoundariesLate+MarkPotentialBoundaries+GenerateBoundaryIndirection+FeedbackToParent:3,\
    Primary_+IrradianceCache_:1,\
    SkyView+MultipleScattering+SkyRadianceCache+Transmittance+SkyAtmosphereLUT+CloudDensityField+CloudMultiScattering\
    +CloudMap+AmbientCubeIBR+AmbientMap+LightMap:3";

/// Programs of [`BY_ITSELF`] that write memory the title gives to other work too, and may rest all the same: what they
/// leave there is read by their own chain alone, in the frame it runs in. By their names with the hash, so another
/// version of the title's is looked at again ([`looks`]).
const READ_WITHIN: &[&str] = &[
    "PreProjection_23cbd2e1",
    "PreProjectionChild_23cbd2e1",
    "ProjectionIteration_51f8fc6e",
    "PostProjection_838d2fc4",
    "CopyWindFieldBeforeUpdateWithSmooth_857f2253",
    "CloudMap_1b9040f7",
];

/// In a program's rule ([`rule`]): it is one of [`READ_WITHIN`].
const WITHIN: u8 = 0x80;

/// The place in [`rules`] of a program's `rule` (none: it has none).
fn place(rule: u8) -> Option<usize> {
    usize::from(rule & !WITHIN).checked_sub(1)
}

/// `LARP_SELDOM=0` (a live switch): every program runs in every frame, whatever the rules say.
static SELDOM: crate::live::Live = crate::live::Live::new("LARP_SELDOM", true);

/// Whether [`BY_ITSELF`] holds: the title's rays are walked in software and all miss.
fn by_itself() -> bool {
    larp_shader::soft_rt() && larp_shader::soft_rt_miss() && !larp_shader::soft_rt_voxels()
}

fn rules() -> &'static [Rule] {
    static RULES: OnceLock<Vec<Rule>> = OnceLock::new();
    RULES.get_or_init(|| {
        let text = std::env::var("LARP_PROGRAM_EVERY").unwrap_or_else(|_| if by_itself() { BY_ITSELF } else { "" }.to_owned());
        let rules = parse(&text);
        match &rules {
            None => tracing::warn!("LARP_PROGRAM_EVERY={text:?} is not a list of names:frames (Primary_+IrradianceCache_:8): every program runs every frame"),
            Some(rules) if !rules.is_empty() => tracing::info!("compute programs run only every few frames (names:frames): {text}"),
            Some(_) => {}
        }
        let rules = rules.unwrap_or_default();
        for (k, rule) in rules.iter().enumerate() {
            EVERY[k].store(rule.every, Relaxed);
        }
        rules
    })
}

/// How seldom the programs of each rule run now ([`levers`]).
static EVERY: [AtomicU64; 256] = [const { AtomicU64::new(1) }; 256];

/// How seldom each render phase is recorded now (0: never), by its number.
static PHASES: [AtomicU8; 256] = [const { AtomicU8::new(1) }; 256];

/// How seldom phase `id` is recorded: in every frame (1), in every n-th, or never (0).
pub fn phase_every(id: u32) -> u8 {
    PHASES.get(id as usize).map_or(1, |every| every.load(Relaxed))
}

/// The launch asks for each phase to be recorded as seldom as `every` says; and with
/// `LARP_LEVERS_FILE` that file is followed from here on.
pub fn phases_are(every: [u8; 256]) {
    for (now, asked) in PHASES.iter().zip(every) {
        now.store(asked, Relaxed);
    }
    levers(every);
}

/// The file with the levers (`LARP_LEVERS_FILE`), if the launch names one.
fn levers_file() -> Option<&'static std::path::Path> {
    static FILE: OnceLock<Option<std::path::PathBuf>> = OnceLock::new();
    FILE.get_or_init(|| std::env::var_os("LARP_LEVERS_FILE").filter(|file| !file.is_empty()).map(Into::into)).as_deref()
}

/// Whether levers are moved while the title runs.
pub fn levers_wanted() -> bool {
    levers_file().is_some()
}

/// `text` of a list of phases and frames, over what the launch asked for: `21:3,33:2`.
pub fn phases_in(text: &str, asked: &[u8; 256]) -> Option<[u8; 256]> {
    let mut every = *asked;
    for part in text.split(',').map(str::trim).filter(|part| !part.is_empty()) {
        let (id, n) = part.split_once(':')?;
        *every.get_mut(id.trim().parse::<usize>().ok()?)? = n.trim().parse().ok()?;
    }
    Some(every)
}

/// Changes a setting as the menu does and says what it was: `None` for a name or a value it does not know.
type Set = fn(&str, &str) -> Option<String>;
static SET: OnceLock<Set> = OnceLock::new();

/// The levers' settings are changed by `set`.
pub fn settings_by(set: Set) {
    let _ = SET.set(set);
}

/// The settings the file's `text` names, and their values.
fn settings_in(text: &str) -> impl Iterator<Item = (&str, &str)> {
    text.lines().filter_map(|line| line.trim().strip_prefix("set ")?.split_once('=')).map(|(key, value)| (key.trim(), value.trim()))
}

/// Gives the settings `text` names their values, and those it names no more what they were (`before`,
/// by name).
fn settings_now(text: &str, before: &mut std::collections::BTreeMap<String, String>, set: impl Fn(&str, &str) -> Option<String>) {
    before.retain(|key, was| {
        let named = settings_in(text).any(|(name, _)| name == key);
        if !named {
            set(key, was);
        }
        named
    });
    for (key, value) in settings_in(text) {
        match set(key, value) {
            Some(was) => _ = before.entry(key.to_owned()).or_insert(was),
            None => tracing::warn!("levers: no setting {key} or no such value of it: {value}"),
        }
    }
}

/// What the file's `text` asks for: the phases, and the programs' rules by their place in `rules`.
fn levers_in(text: &str, asked: &[u8; 256], rules: &[Rule]) -> Option<([u8; 256], Vec<u64>)> {
    let mut phases = *asked;
    let mut every: Vec<u64> = rules.iter().map(|rule| rule.every).collect();
    for line in text.lines().map(str::trim).filter(|line| !line.is_empty()) {
        let (what, list) = line.split_once(' ')?;
        match what {
            "phase" => phases = phases_in(list, &phases)?,
            "program" => {
                for rule in parse(list)? {
                    let k = rules.iter().position(|known| known.begin == rule.begin)?;
                    every[k] = rule.every;
                }
            }
            "set" if list.contains('=') => {}
            "switch" => _ = crate::live::listed(list)?,
            _ => return None,
        }
    }
    Some((phases, every))
}

/// The switches the file's `text` names.
fn switches_in(text: &str) -> std::collections::BTreeMap<String, bool> {
    text.lines().filter_map(|line| line.trim().strip_prefix("switch ")).filter_map(crate::live::listed).flatten().collect()
}

/// Follows the levers' file on a thread of its own.
fn levers(asked: [u8; 256]) {
    let Some(file) = levers_file() else { return };
    let follow = move || {
        let (mut last, mut settings) = (String::new(), Default::default());
        loop {
            std::thread::sleep(std::time::Duration::from_millis(100));
            let Ok(text) = std::fs::read_to_string(file) else { continue };
            if text == last {
                continue;
            }
            match levers_in(&text, &asked, rules()) {
                Some((phases, programs)) => {
                    for (now, every) in PHASES.iter().zip(phases) {
                        now.store(every, Relaxed);
                    }
                    for (now, every) in EVERY.iter().zip(programs) {
                        now.store(every, Relaxed);
                    }
                    if let Some(set) = SET.get() {
                        settings_now(&text, &mut settings, set);
                    }
                    crate::cardzones::levers(&text);
                    crate::live::turn(switches_in(&text));
                    crate::mip_bias::turned();
                    tracing::info!("levers: {}", text.trim().replace(['\r', '\n'], "; "));
                }
                None => tracing::warn!("levers: not understood: {text:?}"),
            }
            last = text;
        }
    };
    let _ = std::thread::Builder::new().name("larp-levers".into()).spawn(follow);
}

/// Whether any program runs seldomer than every frame.
pub fn on() -> bool {
    !rules().is_empty()
}

fn rule_in(rules: &[Rule], name: &str) -> u8 {
    let name = bare(name);
    rules.iter().position(|rule| rule.begin.iter().any(|begin| name.starts_with(begin.as_str()))).map_or(0, |k| k as u8 + 1)
}

/// The rule for the program in `container` (0: none).
pub(crate) fn rule(stage: &str, container: &[u8]) -> u8 {
    if stage != "compute" || !on() {
        return 0;
    }
    crate::cullfirst::program_name(container).map_or(0, |name| marked(rule_in(rules(), name), name, READ_WITHIN))
}

/// `rule` of the program `name`, with [`WITHIN`] if it is one of `within`.
fn marked(rule: u8, name: &str, within: &[&str]) -> u8 {
    let name = name.rsplit(':').next().unwrap_or(name);
    let name = name.strip_prefix("CS_").unwrap_or(name);
    if rule != 0 && within.contains(&name) { rule | WITHIN } else { rule }
}

thread_local! {
    /// The title's frame the phase recorded on this thread belongs to (0: none).
    static TITLE: Cell<u64> = const { Cell::new(0) };
    /// The frame of the calls translated on this thread.
    static LIST: Cell<u64> = const { Cell::new(0) };
}

/// How many of the title's frames everything runs in after a cut.
const AFTER_CUT: u64 = 30;
/// The title's frame as its phases last read it.
static NOW: AtomicU64 = AtomicU64::new(0);
/// The first frame past the last cut's, and the first in which everything runs for it.
static UNTIL: AtomicU64 = AtomicU64::new(0);
static FROM: AtomicU64 = AtomicU64::new(0);

/// The title is at `frame`, one of its phases says as it begins. Whether everything runs in it, soon after
/// a cut.
pub fn began(frame: u64) -> bool {
    NOW.store(frame, Relaxed);
    if reports() {
        report(frame);
    }
    frame < UNTIL.load(Acquire) && frame >= FROM.load(Relaxed)
}

/// The picture starts anew: the title has asked its upscaler to forget the frames before, as it does at a
/// camera cut and after a load. (From the next frame on: a chain that is recorded in two phases of this one either rests
/// in both or in neither.)
pub(crate) fn cut() {
    let now = NOW.load(Relaxed);
    if now >= UNTIL.load(Relaxed) {
        FROM.store(now.saturating_add(1), Relaxed);
    }
    UNTIL.store(now.saturating_add(AFTER_CUT), Release);
}

/// The title's frame this thread records for from here on (0: none is known, or everything runs in it);
/// the one before.
pub fn title_frame(frame: u64) -> u64 {
    TITLE.replace(frame)
}

/// The frame of the calls the title makes on this thread.
pub(crate) fn recorded() -> u64 {
    TITLE.get()
}

/// The frame of the calls translated on this thread from here on; the one before.
pub(crate) fn translate_for(frame: u64) -> u64 {
    LIST.replace(frame)
}

/// Whether programs of the rule at place `k`, run in every `every`-th frame, rest in `frame` (0: not known).
fn rests_in(k: usize, every: u64, frame: u64) -> bool {
    // (Rules of one cadence are spread over its frames.)
    frame != 0 && every != 1 && (every == 0 || !(frame + k as u64).is_multiple_of(every))
}

/// Whether a program of `rule` rests in the frame translated here.
#[inline]
pub(crate) fn rests(rule: u8) -> bool {
    let Some(k) = place(rule) else { return false };
    rests_in(k, EVERY[k].load(Relaxed), LIST.get()) && SELDOM.on()
}

/// How many dispatches of each rule's programs were looked at ([`looks`]), under the placement of the title's pool it was in.
static LOOKED: [AtomicU64; 256] = [const { AtomicU64::new(0) }; 256];
/// So many are after each placement: a few seconds of the longest chain.
const LOOKS: u32 = 8192;

/// Whether what a dispatch of a program of `rule` writes is to be looked at: it is while the rule holds, for some seconds
/// after the title has placed the memory its passes work in (`placed`: how often it did). (Two threads may count one
/// dispatch for two: it is no more than a bound.)
#[inline]
pub(crate) fn looks(rule: u8, placed: u64) -> bool {
    let Some(k) = place(rule).filter(|_| rule & WITHIN == 0) else { return false };
    if EVERY[k].load(Relaxed) == 1 {
        return false;
    }
    let was = LOOKED[k].load(Relaxed);
    let now = if (was >> 32) as u32 == placed as u32 { was as u32 } else { 0 };
    if now >= LOOKS {
        return false;
    }
    LOOKED[k].store(placed << 32 | u64::from(now + 1), Relaxed);
    true
}

/// `LARP_SELDOM_REPORT=<frames>`, for the bench: what the programs that rest write, who reads it, and when the title gives
/// its memory away, told every so many frames ([`report`]; 1: every 600). The programs run in the frames the rules say,
/// whatever memory they write.
fn reports_every() -> u64 {
    static EVERY: OnceLock<u64> = OnceLock::new();
    *EVERY.get_or_init(|| {
        let asked = std::env::var("LARP_SELDOM_REPORT").ok().and_then(|v| v.trim().parse().ok());
        match asked {
            Some(1) if on() => 600,
            Some(frames) if on() => frames,
            _ => 0,
        }
    })
}

#[inline]
pub(crate) fn reports() -> bool {
    reports_every() != 0
}

/// What is known of one thing the programs that rest write ([`reports`]).
#[derive(Default)]
struct Left {
    rule: u8,
    what: String,
    others: Vec<(usize, String)>,
    /// The programs of its rule that write and that read it, and the others that read or write it.
    makers: BTreeSet<String>,
    within: BTreeSet<String>,
    outside: BTreeSet<String>,
    /// What the title's barriers say of it, and how often.
    told: BTreeMap<String, u32>,
    /// How often one of `others` was taken into use.
    taken: BTreeMap<usize, u32>,
}

static LEFT: Mutex<BTreeMap<usize, Left>> = Mutex::new(BTreeMap::new());

/// `program` of `rule` (0: of none) reads what lies at `address`, or writes it.
#[cold]
pub(crate) fn uses(rule: u8, address: usize, writes: bool, program: impl FnOnce() -> String) {
    let rule = rule & !WITHIN;
    let mut left = LEFT.lock().unwrap_or_else(|e| e.into_inner());
    let at = left.range(..=address).next_back().map(|(at, _)| *at);
    let known = at.filter(|at| *at == address || crate::poolheap::told_of(address).is_some_and(|told| told.0 == *at));
    let resting = place(rule).is_some_and(|k| EVERY[k].load(Relaxed) != 1);
    let entry = match known {
        Some(at) => left.get_mut(&at),
        None if resting && writes => {
            let (at, what, others) = crate::poolheap::told_of(address)
                .unwrap_or_else(|| (address, format!("{address:#x} outside the pool"), Vec::new()));
            let entry = left.entry(at).or_default();
            (entry.rule, entry.what, entry.others) = (rule, what, others);
            Some(entry)
        }
        None => None,
    };
    let Some(entry) = entry else { return };
    let to = match (entry.rule == rule, writes) {
        (true, true) => &mut entry.makers,
        (true, false) => &mut entry.within,
        (false, _) => &mut entry.outside,
    };
    if to.len() < 24 {
        to.insert(if writes && entry.rule != rule { format!("{} (writes)", program()) } else { program() });
    }
}

/// The title's barrier on what lies at `address`: `text` of its two sides, and whether it takes that into use anew.
#[cold]
pub(crate) fn told(address: usize, text: impl FnOnce() -> String, anew: bool) {
    let mut left = LEFT.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(entry) = left.get_mut(&address) {
        *entry.told.entry(text()).or_default() += 1;
    }
    if anew {
        for entry in left.values_mut().filter(|entry| entry.others.iter().any(|other| other.0 == address)) {
            *entry.taken.entry(address).or_default() += 1;
        }
    }
}

/// Tells what is known, a few times a run: at some frames after the first of the world.
fn report(frame: u64) {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let next = NEXT.load(Relaxed);
    if frame < next || NEXT.compare_exchange(next, frame + reports_every(), Relaxed, Relaxed).is_err() || next == 0 {
        return;
    }
    let mut left = LEFT.lock().unwrap_or_else(|e| e.into_inner());
    for entry in left.values_mut() {
        let taken: Vec<String> = (entry.others.iter())
            .map(|(at, name)| format!("{name}: {}", entry.taken.get(at).copied().unwrap_or(0)))
            .collect();
        tracing::info!(
            "resting programs, frame {frame}: rule {} {} | made by {:?} | read within {:?} | outside {:?} | told {:?} | shares with {taken:?}",
            entry.rule, entry.what, entry.makers, entry.within, entry.outside, entry.told
        );
        entry.told.clear();
        entry.taken.clear();
    }
}

/// `program` of `rule` leaves what it makes in memory the title gives to other work in every frame, so nothing of it would be
/// there in the frames between: from here on the whole chain runs in every frame.
#[cold]
pub(crate) fn runs_always(rule: u8, program: &str) {
    let Some(k) = place(rule) else { return };
    if EVERY[k].swap(1, Relaxed) != 1 {
        let chain = rules().get(k).map(|rule| rule.begin.join("+")).unwrap_or_default();
        tracing::warn!("{program} writes memory the title gives to other work in the same frame: {chain} runs in every frame from here on");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_list_names_programs_and_how_seldom_they_run() {
        let rules = parse("CS_Primary_+IrradianceCache_:8, Wind:2,Hair:0").unwrap();
        assert_eq!(rules.len(), 3);
        assert_eq!(rules[0], Rule { begin: vec!["Primary_".into(), "IrradianceCache_".into()], every: 8 });
        assert_eq!(parse("").unwrap(), []);
        for wrong in ["Primary_", ":8", "Primary_:x", "Primary_:-1", "+:3"] {
            assert_eq!(parse(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn a_program_is_known_by_how_its_name_begins() {
        let rules = parse("Primary_+IrradianceCache_:8,Wind:2").unwrap();
        assert_eq!(rule_in(&rules, "GI:CS_Primary_Shade_e186f854"), 1);
        assert_eq!(rule_in(&rules, "CS_IrradianceCache_Shade_823aad37"), 1);
        assert_eq!(rule_in(&rules, "CS_WindSim_00112233"), 2);
        assert_eq!(rule_in(&rules, "CS_LightMixer_SampleIrradianceCache_72e643bc"), 0);
        assert_eq!(rule_in(&rules, "CS_ScreenProbe_Primary_00112233"), 0);
    }

    #[test]
    fn what_runs_seldom_by_itself_takes_turns() {
        let rules = parse(BY_ITSELF).unwrap();
        assert_eq!(rules.iter().map(|rule| rule.every).collect::<Vec<_>>(), [1, 3, 1, 3]);
        assert!(rules.iter().flat_map(|rule| &rule.begin).all(|name| !name.contains(' ')));
        let named =
            ["SkyRadianceCache_Camera", "AdvectStep", "AdvectFromParentStep", "IrradianceCache_Shade", "SkyRadianceCache", "CloudMap", "LightMap"];
        assert_eq!(named.map(|name| rule_in(&rules, &format!("CS_{name}_6349d88b"))), [1, 2, 2, 3, 4, 4, 4]);
        assert_eq!(rule_in(&rules, "Atmosphere:LightMixOutputCS_Scene_Emitters_352ecd94"), 0);
        // (`ShallowWaterSim:CS_AdvectionStep` is the water's, whose other steps run in every frame.)
        for left in ["GeneratePrecisionVolume", "LUT3D", "BakeACES", "CopyWindFieldToCpuReadableResource", "ScreenProbe_Trace", "AdvectionStep"] {
            assert_eq!(rule_in(&rules, &format!("CS_{left}_00112233")), 0, "{left}");
        }
        for frame in 1..=6 {
            assert_eq!((1..4).filter(|&k| !rests_in(k, 3, frame)).count(), 1);
        }
    }

    #[test]
    fn a_chain_runs_whole_once_in_its_cadence() {
        let rules = parse("Primary_:8,Wind:2,Hair:0,Fluid:1").unwrap();
        let runs = |k: usize| (1..=24).filter(|&frame| !rests_in(k, rules[k].every, frame)).count();
        assert_eq!((runs(0), runs(1), runs(2), runs(3)), (3, 12, 0, 24));
        // Calls of no known frame always run, and a program of no rule never rests.
        assert!((0..4).all(|k| !rests_in(k, rules[k].every, 0)));
        assert!(!rests(0));
    }

    #[test]
    fn the_levers_change_what_they_name_and_leave_the_rest_as_asked() {
        let rules = parse("Primary_+IrradianceCache_:8,Wind:1").unwrap();
        let mut asked = [1u8; 256];
        asked[21] = 3;
        let (phases, programs) = levers_in("phase 10:0, 21:1\r\nprogram Wind:0\r\n", &asked, &rules).unwrap();
        assert_eq!((phases[10], phases[21], phases[22]), (0, 1, 1));
        assert_eq!(programs, [8, 0]);
        // An empty file: all as the launch asked for.
        assert_eq!(levers_in("\n", &asked, &rules).unwrap(), (asked, vec![8, 1]));
        for wrong in ["phase 300:0", "program Hair:0", "lod 1", "phase", "set lod", "switch LARP_X"] {
            assert_eq!(levers_in(wrong, &asked, &rules), None, "{wrong}");
        }
        let text = "switch LARP_X:0\r\nphase 10:0\r\nswitch LARP_Y:1, LARP_Z:0";
        assert!(levers_in(text, &asked, &rules).is_some());
        let named = [("LARP_X", false), ("LARP_Y", true), ("LARP_Z", false)].map(|(name, on)| (name.to_owned(), on));
        assert_eq!(switches_in(text), named.into());
    }

    #[test]
    fn a_setting_no_longer_named_goes_back_to_what_it_was() {
        let now = std::cell::RefCell::new(std::collections::BTreeMap::from([("lod", "1"), ("fog", "on")].map(|(k, v)| (k.to_owned(), v.to_owned()))));
        let set = |key: &str, value: &str| now.borrow_mut().get_mut(key).map(|v| std::mem::replace(v, value.to_owned()));
        let is = |key: &str| now.borrow()[key].clone();
        let mut before = Default::default();
        settings_now("phase 1:0\r\nset lod=0.5\r\nset fog = off", &mut before, set);
        assert_eq!((is("lod"), is("fog")), ("0.5".to_owned(), "off".to_owned()));
        // Another value of one; the other goes back, and an unknown one is passed over.
        settings_now("set lod=0.25\nset none=1", &mut before, set);
        assert_eq!((is("lod"), is("fog")), ("0.25".to_owned(), "on".to_owned()));
        settings_now("", &mut before, set);
        assert_eq!((is("lod"), before.len()), ("1".to_owned(), 0));
    }

    #[test]
    fn everything_runs_for_some_frames_after_a_cut() {
        assert!(!began(1000));
        cut();
        assert!(began(1001) && began(1029));
        assert!(!began(1030));
    }

    #[test]
    fn what_a_rule_writes_is_looked_at_for_a_while_after_each_placement() {
        // (Places of the table no other test uses.)
        let (rule, k) = (101, 100);
        EVERY[k].store(3, Relaxed);
        assert_eq!((0..LOOKS + 5).filter(|_| looks(rule, 1)).count() as u32, LOOKS);
        assert!(!looks(rule | WITHIN, 2), "nothing of it has to last");
        assert!(!looks(rule, 1) && looks(rule, 2) && !looks(0, 2));
        runs_always(rule, "a program");
        assert!(!looks(rule, 3));
        assert_eq!(EVERY[k].load(Relaxed), 1);
    }

    #[test]
    fn what_a_chain_alone_reads_is_known_by_the_whole_name() {
        let within = ["CloudMap_1b9040f7"];
        assert_eq!(marked(4, "Atmosphere:CS_CloudMap_1b9040f7", &within), 4 | WITHIN);
        assert_eq!(place(4 | WITHIN), place(4));
        // Another version's, one that is not named, and one of no rule.
        assert_eq!(marked(4, "Atmosphere:CS_CloudMap_00112233", &within), 4);
        assert_eq!(marked(4, "CS_SkyView_1b9040f7", &within), 4);
        assert_eq!(marked(0, "CS_CloudMap_1b9040f7", &within), 0);
        let rules = parse(BY_ITSELF).unwrap();
        for name in READ_WITHIN {
            assert!(rule_in(&rules, &format!("CS_{name}")) != 0 && name.len() > 9, "{name}");
        }
    }

    #[test]
    fn a_threads_frame_goes_back_to_the_one_before() {
        assert_eq!(title_frame(7), 0);
        assert_eq!(recorded(), 7);
        assert_eq!(title_frame(0), 7);
        assert_eq!(translate_for(9), 0);
        assert_eq!(translate_for(0), 9);
    }
}
