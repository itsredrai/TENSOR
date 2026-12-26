//! TENSOR: pipelines whose programs a new version of the engine translates in another form
//! (`larp_shader::emit::formed_anew`) or joins in another way (`larp_shader::emit::packs_anew`), compiled while the
//! title is played in place of before.
//!
//! A start holds the title until every listed pipeline has its blob ([`super::wait_until_all_made`]). Those of
//! such programs have none in the form they have now, and to compile thousands of them kept a player who had
//! ended that wait long ago at the loading screen for minutes once more. But his disk has the blobs of the form they
//! had. So a pipeline of theirs that has only that one is made of it in this run ([`older`]), at once and as it was.
//! If the title draws with it, or did in an earlier run, it is put aside too, and once the title's world is there
//! those put aside are compiled in the form they have now, for their blobs alone, a few at a time by the few workers
//! there are in play. The next start finds these. What a run does not come to stays as it was for the next one, and
//! what is never drawn with for good.
//!
//! A pipeline with neither blob (a first run), or with one the host refuses (another driver), is compiled in the form
//! it has now, and nothing is put aside with `LARP_PIPELINES_LATER=0`.

use std::collections::{HashMap, VecDeque};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use super::super::host::HostPipeline;
use super::super::{Shader, blobs};
use super::{Pending, TIER_DRAWN, WAITING, bulk_building, for_blobs, start};

/// How long after the title's render phases are built the first few are begun: its world is read from the disk then.
const AFTER: Duration = Duration::from_secs(30);

/// So many are queued at a time, fewer than [`super::SHOWN_FROM`]: no gauge in play for them, and what a draw asks for
/// is soon next.
const BATCH: usize = 4;

/// The pipelines put aside.
static LEFT: Mutex<VecDeque<Arc<Pending>>> = Mutex::new(VecDeque::new());

/// How many ever were.
static PUT: AtomicU64 = AtomicU64::new(0);

/// Of each such program that was asked for in the form it had: the program with translations of its own.
static BEFORE: Mutex<Option<HashMap<usize, Arc<Shader>>>> = Mutex::new(None);

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_PIPELINES_LATER").map_or(true, |v| !matches!(v.trim(), "0" | "off")))
}

/// Whether pipelines of the program `s` may be others than an earlier version made of it.
fn makes_others(s: &Shader) -> bool {
    larp_shader::emit::formed_anew(&s.hash) || s.stage == "mesh" && larp_shader::emit::packs_anew(&s.hash)
}

/// Whether `programs` have a mesh program that hands on by a plan ([`larp_shader::emit::meaning`]). Only the oldest form
/// is looked for here, and the last version's was faster: such a pipeline is compiled at the start.
fn by_a_plan(programs: &[Arc<Shader>]) -> bool {
    let of = |stage: &str| programs.iter().find(|s| s.stage == stage).map(|s| &s.container[..]);
    of("mesh").zip(of("pixel")).is_some_and(|(mesh, pixel)| larp_shader::emit::meaning(mesh, pixel).is_some())
}

/// The program `s` in the form it had, with translations of its own ([`as_it_was`]); `s` itself if it has that still.
fn before(s: &Arc<Shader>) -> Arc<Shader> {
    if !larp_shader::emit::formed_anew(&s.hash) {
        return s.clone();
    }
    let mut known = BEFORE.lock().unwrap_or_else(|e| e.into_inner());
    // (By its place: no program is ever let go.)
    known.get_or_insert_with(HashMap::new).entry(Arc::as_ptr(s) as usize).or_insert_with(|| Arc::new(s.again())).clone()
}

/// Runs `f`, on this thread, with the programs translated as before ([`larp_shader::emit::as_before`]).
pub(super) fn as_it_was<R>(f: impl FnOnce() -> R) -> R {
    larp_shader::emit::as_before(f)
}

/// Lets the host code of the programs of [`BEFORE`] go, as [`super::super::shed_dxil`] does that of all others.
fn shed() {
    let known: Vec<_> = BEFORE.lock().unwrap_or_else(|e| e.into_inner()).iter().flat_map(HashMap::values).cloned().collect();
    as_it_was(|| {
        for s in known {
            let _ = (s.shed_dxil_if_safe(false), s.shed_dxil_if_safe(true), s.shed_unreplaced_if_safe());
        }
    });
}

/// Whether a pipeline is made of the older form: it has a blob in that one, and none in the form of now. That one may
/// not even be describable (`None`): its translation is new, and cannot be kept on a full disk.
fn takes_older(now: Option<bool>, was: impl FnOnce() -> Option<bool>) -> bool {
    now != Some(true) && was() == Some(true)
}

/// The programs to make `p` of in this run in place of its own, for [`as_it_was`], if it has a blob of these alone. It is
/// put aside then, if it is drawn with. `host` makes its pipeline of programs.
pub(super) fn older(p: &Pending, host: &impl Fn(&[Arc<Shader>]) -> Option<HostPipeline>) -> Option<Vec<Arc<Shader>>> {
    if p.anew || p.computes() || !p.shaders.iter().any(|s| makes_others(s)) {
        return None;
    }
    if !on() || for_blobs() || by_a_plan(&p.shaders) {
        return None;
    }
    let mut programs = Vec::new();
    let was = || {
        // A blob of that form was made of translations that the store has. Where one is missing there is none, and
        // nothing is translated only to ask (a first run would translate all these programs twice).
        let kept = |s: &Arc<Shader>| {
            !larp_shader::emit::formed_anew(&s.hash) || crate::shader_cache::has_translation(&s.container)
        };
        if !as_it_was(|| p.shaders.iter().all(kept)) {
            return None;
        }
        programs = p.shaders.iter().map(before).collect();
        as_it_was(|| blobs::has_entry(|| host(&programs)))
    };
    let now = blobs::has_entry(|| host(&p.shaders));
    if !takes_older(now, was) {
        return None;
    }
    // (What cannot be described now cannot be compiled later in this run either.)
    if now.is_some() && (p.preload_tier() == TIER_DRAWN || p.asked.load(Ordering::Relaxed) != u64::MAX) {
        LEFT.lock().unwrap_or_else(|e| e.into_inner()).push_back(Arc::new(p.anew()));
        PUT.fetch_add(1, Ordering::Relaxed);
    }
    Some(programs)
}

/// The title's world begins: what is put aside is compiled from now on, while no other pipeline waits.
pub(super) fn begin() {
    static BEGUN: AtomicBool = AtomicBool::new(false);
    if !on() || BEGUN.swap(true, Ordering::Relaxed) {
        return;
    }
    let put = PUT.load(Ordering::Relaxed);
    tracing::info!(put, "pipelines: made as an earlier version made them; those of now are compiled in play, for the next start");
    let make = move || {
        shed();
        std::thread::sleep(AFTER);
        let (mut began, mut last, mut done) = (Instant::now(), Instant::now(), 0);
        loop {
            while bulk_building() || WAITING.load(Ordering::Relaxed) > 0 || !super::room_for_later(last.elapsed()) {
                std::thread::sleep(Duration::from_millis(50));
            }
            let next = few(&mut LEFT.lock().unwrap_or_else(|e| e.into_inner()));
            if !next.is_empty() {
                (last, done) = (Instant::now(), done + next.len());
                next.iter().for_each(|p| start(p, super::QUEUED));
                continue;
            }
            if done > 0 {
                let s = began.elapsed().as_secs();
                tracing::info!(done, s, "pipelines: compiled for the next start in place of an earlier version's");
            }
            // (The title may draw with more of them yet.)
            while LEFT.lock().unwrap_or_else(|e| e.into_inner()).is_empty() {
                std::thread::sleep(Duration::from_secs(2));
            }
            (began, done) = (Instant::now(), 0);
        }
    };
    let _ = std::thread::Builder::new().name("larp-pipelines-later".into()).spawn(make);
}

fn few(left: &mut VecDeque<Arc<Pending>>) -> Vec<Arc<Pending>> {
    let n = left.len().min(BATCH);
    left.drain(..n).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_pipeline_with_a_blob_of_the_older_form_alone_is_made_of_it() {
        assert!(takes_older(Some(false), || Some(true)));
        assert!(!takes_older(Some(false), || Some(false)), "it is compiled either way: as it is now");
        assert!(!takes_older(Some(true), || panic!("it has its blob: nothing else is looked for")));
        assert!(takes_older(None, || Some(true)), "no room for its new translation: drawn as before");
        assert!(!takes_older(None, || None), "it cannot be described: the usual way says why");
        const { assert!((BATCH as u64) < super::super::SHOWN_FROM) };
    }

    #[test]
    fn little_memory_slows_them_down_and_no_commit_stops_them() {
        let (gib, short, long) = (1 << 30, Duration::from_secs(1), Duration::from_secs(60));
        assert!(super::super::room_beside_title(4 * gib, gib, short));
        assert!(!super::super::room_beside_title(4 * gib, gib / 2, short));
        assert!(super::super::room_beside_title(4 * gib, gib / 2, long), "a few every five seconds");
        assert!(!super::super::room_beside_title(gib, 4 * gib, long));
    }

    #[test]
    fn what_is_put_aside_is_a_pipeline_of_the_same_key() {
        let p = Pending::new(Vec::new(), Some(Box::new(super::super::super::host::GraphicsState::default())));
        let anew = p.anew();
        assert_eq!(anew.key(), p.key());
        assert!(anew.anew && !p.anew);
        // Nothing of the title's asks for it, so it is let go once its blob is there.
        assert_eq!(anew.asked.load(Ordering::Relaxed), u64::MAX);
        assert!(!anew.should_preload_keep());
        assert!(older(&anew, &|_| panic!("made as it is now")).is_none());
        let mut left: VecDeque<_> = (0..BATCH + 1).map(|_| Arc::new(p.anew())).collect();
        assert_eq!([(); 3].map(|()| few(&mut left).len()), [BATCH, 1, 0]);
    }

    /// Three runs in one, on the card: an earlier version makes pipelines of the lists in `LARP_LATER_LISTS` (a folder
    /// of one's own, it gets the blobs; every `LARP_LATER_STEP`-th that has a program formed anew), the new one starts
    /// with those blobs, and starts again after what it put aside was compiled.
    #[test]
    #[ignore = "makes pipelines on the card (LARP_LATER_LISTS)"]
    fn a_new_version_starts_with_the_blobs_of_the_one_before() {
        let step = std::env::var("LARP_LATER_STEP").map_or(200, |n| n.parse().unwrap());
        blobs::use_pipeline_cache(std::env::var_os("LARP_LATER_LISTS").expect("LARP_LATER_LISTS names a folder").into());
        let _ = crate::host::host().expect("a card");
        crate::shader_replace::open().unwrap();
        let containers = super::super::super::created::containers();
        let listed: Vec<_> = super::super::super::created::list()
            .into_iter()
            .filter(|l| l.shaders.iter().any(|(_, hash)| larp_shader::emit::formed_anew(hash)))
            .step_by(step)
            .collect();
        // (Programs of its own for each run: they keep their translations.)
        let run = |drawn: bool| -> Vec<Pending> {
            let of = |l: &super::super::super::created::Listed| {
                let shaders = l.shaders.iter().map(|(stage, hash)| {
                    Some(Arc::new(super::super::super::shader_of(stage, containers.get(hash)?).again()))
                });
                let p = Pending::new(shaders.collect::<Option<Vec<_>>>()?, l.graphics());
                drawn.then(|| p.mark_preload_drawn());
                Some(p)
            };
            listed.iter().filter_map(of).collect()
        };
        let all = |what: &str, pipelines: &[Pending]| {
            let began = Instant::now();
            pipelines.iter().for_each(Pending::make);
            let ms = began.elapsed().as_millis();
            println!("{what}: {} pipelines in {ms} ms, {} put aside", pipelines.len(), PUT.load(Ordering::Relaxed));
        };
        // Whether the pipeline kept is of the older form: its programs are not the ones it was asked for with.
        let olds = |pipelines: &[Pending]| {
            let old = |p: &&Pending| {
                let made = p.made.get().and_then(Option::as_ref).expect("made and kept");
                made.stages.iter().any(|s| !p.shaders.iter().any(|own| Arc::ptr_eq(own, &s.shader)))
            };
            pipelines.iter().filter(old).count()
        };
        let earlier = run(true);
        as_it_was(|| all("the earlier version", &earlier));
        assert_eq!((olds(&earlier), PUT.load(Ordering::Relaxed)), (0, 0));
        let unseen = run(false);
        all("the new one, never drawn with", &unseen);
        assert_eq!(PUT.load(Ordering::Relaxed), 0, "their blobs are there: nothing is compiled, now or later");
        let first = run(true);
        all("the new one, drawn before", &first);
        assert_eq!(olds(&first), first.len());
        assert_eq!(PUT.load(Ordering::Relaxed), first.len() as u64);
        let left: Vec<Pending> = LEFT.lock().unwrap().drain(..).map(|p| Arc::into_inner(p).unwrap()).collect();
        all("what it put aside", &left);
        let second = run(true);
        all("its second start", &second);
        assert_eq!((olds(&second), PUT.load(Ordering::Relaxed)), (0, first.len() as u64));
    }
}
