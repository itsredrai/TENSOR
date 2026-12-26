//! The submit path's zones in the profiler (builds that are its client,
//! `larp_tracy::ON`; nothing otherwise): the title's queue calls and
//! present, the frame event wait, the layer's places around a submission
//! ([`enter`]), the stages of a submission one after another inside it
//! ([`submission`], [`to`]), and the waits and host calls inside those
//! ([`within`], [`host`]).
//!
//! A place entered is a zone until its guard goes; a stage is a zone from
//! its [`to`] until the next one or the end of the place it is in. A place
//! entered inside a stage is a zone inside the stage's, its own stages end
//! with it, and the stage goes on after it: zones end in the order they
//! began.
//! A reader of the trace finds the frames by "the title's present".
//!
//! TENSOR: every build times the stages of a submission, and its host calls together, for the line of a
//! long frame ([`spent`]): some 150 readings of the clock a frame. And the pauses between the submissions, in
//! which the title is waited for ([`Pauses`]).

use std::cell::{Cell, RefCell};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use larp_tracy::Zone;

/// A place or stage that has a zone.
#[derive(Clone, Copy)]
pub(crate) enum Place {
    // `Host::submit`, stage by stage.
    /// Waiting for the submission lock.
    Lock,
    /// `plan_card_order`.
    Plan,
    /// `late_blocked` and the settle or wait it asks for.
    Blocked,
    /// The sweep, with the settle made for it.
    Sweep,
    /// `make_waiting`, `shadow::preparing`.
    Begin,
    /// The one write-watch asking, its rechecks and the settles they ask for.
    AskOnce,
    /// `run_deferred` of each list (with its planned fills' wait).
    Steps,
    /// `prelude` of each list.
    Preludes,
    /// `Batch::flush`.
    Flush,
    /// `ask_once_end`, `take_snapshots`, the settle for card results.
    Snapshots,
    PiecesSend,
    /// The streamed textures' levels and exchanges, up to the slots.
    TextureSend,
    /// TENSOR: the slots that show those made again.
    Remake,
    /// TENSOR: the rest of `texture_send`: the events' textures, and the slots that are due.
    Events,
    /// TENSOR: the fed heap's writes.
    HeapSend,
    /// TENSOR: `shadow::settle_uploads`: uploads whose bytes another thread reads.
    HandedOver,
    SmallSend,
    /// TENSOR: the tile mappings behind the uploads.
    Tiles,
    CardBefore,
    /// The host's `ExecuteCommandLists` of the lists, its `Signal`, the
    /// card clock's signal.
    Execute,
    /// After the send: the ranges the flight declares, until the return.
    After,
    /// A submission that is waited for: from its execute to the return.
    Sync,
    // Outside `Host::submit`.
    /// The title's `ExecuteCommandLists`, outside what is below.
    Queue,
    /// `execute_late` around its submission: joining the line of flights.
    Join,
    /// `execute_late` after the join: the settle or wait it asks for
    /// (fewer than 256 lists in the air; bottom-of-pipe writes).
    Most,
    /// `land`: landed flights' lists reset and kept.
    Land,
    /// `queue::release_held`, outside the submissions it makes.
    Release,
    /// The title's present, outside the above.
    Present,
    /// The title's queue `Signal`.
    Signal,
    /// The title's queue `Wait`.
    Wait,
    /// The frame event wait (`frame::wait`, sleeping to the tick).
    FrameWait,
}

/// A wait or host call inside a place ([`within`]).
#[derive(Clone, Copy)]
pub(crate) enum Kind {
    /// Waiting for flights to land, or for the card.
    Landings,
    /// Waiting for the submission lock outside a submission.
    Lock,
    /// A host call of the layer's own: list resets and closes,
    /// `ExecuteCommandLists`, `UpdateTileMappings`, signals.
    Host,
}

thread_local! {
    /// The zone of the stage this thread is in.
    static STAGE: RefCell<Option<Zone>> = const { RefCell::new(None) };
    /// TENSOR: the stage of the submission this thread is in, and since when.
    static SINCE: Cell<Option<(Place, Instant)>> = const { Cell::new(None) };
}

/// TENSOR: the stages of a submission by their names in the line of a long frame, in `Place`'s order.
const STAGES: [&str; Place::Queue as usize] = [
    "lock", "plan", "blocked", "sweep", "begin", "ask_once", "steps", "preludes", "flush", "snapshots", "pieces", "levels",
    "slots", "events", "heap", "handed", "small", "tiles", "card_before", "execute", "after", "sync",
];
/// TENSOR: microseconds in each of them since the last present, and in host calls inside any ([`host`]).
static SPENT: [AtomicU64; STAGES.len()] = [const { AtomicU64::new(0) }; STAGES.len()];
static HOST_CALLS: AtomicU64 = AtomicU64::new(0);

/// TENSOR: the stage this thread is in ends, and `next` begins. Returns the one that ended.
fn stage(next: Option<Place>) -> Option<Place> {
    let now = Instant::now();
    let (place, since) = SINCE.replace(next.map(|place| (place, now)))?;
    SPENT[place as usize].fetch_add((now - since).as_micros() as u64, Relaxed);
    Some(place)
}

/// TENSOR: whether the calling thread is in a submission.
pub(crate) fn submitting() -> bool {
    SINCE.get().is_some()
}

/// TENSOR: what a frame's submissions spent in each stage and in host calls, in microseconds.
pub(crate) struct Spent {
    stages: [u64; STAGES.len()],
    calls: u64,
}

/// TENSOR: since the last present.
pub(crate) fn spent() -> Spent {
    Spent { stages: SPENT.each_ref().map(|us| us.swap(0, Relaxed)), calls: HOST_CALLS.swap(0, Relaxed) }
}

impl Spent {
    /// The five longest of a millisecond and more, the longest first, and the host calls in all of them.
    pub(crate) fn line(&self) -> String {
        let mut by: Vec<(u64, &str)> = self.stages.iter().copied().zip(STAGES).filter(|&(us, _)| us >= 1000).collect();
        by.sort_by_key(|&(us, _)| std::cmp::Reverse(us));
        by.truncate(5);
        by.push((self.calls, "host_calls"));
        by.iter().map(|(us, name)| format!("{name}={:.1}", *us as f64 / 1e3)).collect::<Vec<_>>().join(" ")
    }
}

/// TENSOR: the time in which no submission is at work: no lists of one are waited for, none is sent, nothing is
/// presented. What is waited for then is the title's next lists. One long pause is something the title stood at;
/// many that are all longer than usual are threads without a core.
struct Pauses {
    at_work: u32,
    since: Option<Instant>,
    all: Duration,
    longest: Duration,
    /// Ahead of which piece of work the longest lay, and how many there were.
    ahead_of: u32,
    pieces: u32,
}

static PAUSES: Mutex<Pauses> = Mutex::new(Pauses::NEW);

impl Pauses {
    const NEW: Pauses =
        Pauses { at_work: 0, since: None, all: Duration::ZERO, longest: Duration::ZERO, ahead_of: 0, pieces: 0 };

    fn begin(&mut self, now: Instant) {
        self.at_work += 1;
        self.pieces += 1;
        let Some(since) = self.since.take() else { return };
        let pause = now.saturating_duration_since(since);
        self.all += pause;
        if pause > self.longest {
            (self.longest, self.ahead_of) = (pause, self.pieces);
        }
    }

    fn end(&mut self, now: Instant) {
        self.at_work = self.at_work.saturating_sub(1);
        if self.at_work == 0 {
            self.since = Some(now);
        }
    }

    /// Those that ended since the last present, for the line of a long frame.
    fn take(&mut self) -> String {
        let ms = |d: Duration| d.as_secs_f64() * 1e3;
        let told = format!("all={:.1} longest={:.1} ahead_of={}/{}", ms(self.all), ms(self.longest), self.ahead_of, self.pieces);
        *self = Pauses { at_work: self.at_work, since: self.since, ..Pauses::NEW };
        told
    }
}

fn pauses() -> std::sync::MutexGuard<'static, Pauses> {
    PAUSES.lock().unwrap_or_else(|e| e.into_inner())
}

/// TENSOR: a piece of work of a submission or a present, until it goes ([`Pauses`]).
pub(crate) struct AtWork(());

pub(crate) fn at_work() -> AtWork {
    pauses().begin(Instant::now());
    AtWork(())
}

impl Drop for AtWork {
    fn drop(&mut self) {
        pauses().end(Instant::now());
    }
}

/// TENSOR: what the pauses of the frame were, which begins the next one's.
pub(crate) fn paused() -> String {
    pauses().take()
}

/// TENSOR: when a piece of a list of the title's was last handed over, and the longest time without one since the
/// last present, in microseconds.
static LAST_PIECE: AtomicU64 = AtomicU64::new(0);
static QUIET: AtomicU64 = AtomicU64::new(0);

/// TENSOR: the title recorded a piece of a list.
pub(crate) fn recorded() {
    static START: OnceLock<Instant> = OnceLock::new();
    let now = START.get_or_init(Instant::now).elapsed().as_micros() as u64;
    let last = LAST_PIECE.swap(now, Relaxed);
    QUIET.fetch_max(now.saturating_sub(last), Relaxed);
}

/// TENSOR: the longest time in which it recorded none, since the last call.
pub(crate) fn quiet() -> u64 {
    QUIET.swap(0, Relaxed)
}

fn of(place: Place) -> Zone {
    use larp_tracy::location as at;
    if !larp_tracy::connected() {
        return Zone::off();
    }
    Zone::at(match place {
        Place::Lock => at!("submit: the submission lock"),
        Place::Plan => at!("submit: plan_card_order"),
        Place::Blocked => at!("submit: late_blocked"),
        Place::Sweep => at!("submit: sweep"),
        Place::Begin => at!("submit: make_waiting"),
        Place::AskOnce => at!("submit: the write-watch asking"),
        Place::Steps => at!("submit: steps (copies, refreshes, fills)"),
        Place::Preludes => at!("submit: preludes"),
        Place::Flush => at!("submit: flushes"),
        Place::Snapshots => at!("submit: snapshots"),
        Place::PiecesSend => at!("submit: pieces_send"),
        Place::TextureSend => at!("submit: texture_send"),
        Place::Remake => at!("submit: texture_send, the slots"),
        Place::Events => at!("submit: texture_send, the events"),
        Place::HeapSend => at!("submit: heap_send"),
        Place::HandedOver => at!("submit: settle_uploads"),
        Place::SmallSend => at!("submit: small_send"),
        Place::Tiles => at!("submit: tile mappings"),
        Place::CardBefore => at!("submit: card_before"),
        Place::Execute => at!("submit: execute and signal"),
        Place::After => at!("submit: after the send"),
        Place::Sync => at!("submit: waited-for submission"),
        Place::Queue => at!("the title's ExecuteCommandLists"),
        Place::Join => at!("execute_late: join the line"),
        Place::Most => at!("execute_late: the wait under 256 lists"),
        Place::Land => at!("land: lists reset"),
        Place::Release => at!("release_held"),
        Place::Present => at!("the title's present"),
        Place::Signal => at!("the title's queue Signal"),
        Place::Wait => at!("the title's queue Wait"),
        Place::FrameWait => at!("frame event wait"),
    })
}

/// A place's zone and the stage it interrupts, until the guard goes.
#[must_use]
pub(crate) struct Opened {
    zone: Option<Zone>,
    outer: Option<Zone>,
    /// TENSOR: a submission, and the stage it was begun in, of another one.
    submission: Option<(Option<Place>, AtWork)>,
}

/// In `place` until the guard goes.
pub(crate) fn enter(place: Place) -> Opened {
    if !larp_tracy::ON {
        return Opened { zone: None, outer: None, submission: None };
    }
    let zone = of(place);
    let outer = STAGE.with(|s| s.take());
    Opened { zone: Some(zone), outer, submission: None }
}

/// `Host::submit` until the guard goes: its first stage is the lock.
pub(crate) fn submission() -> Opened {
    let submission = Some((stage(Some(Place::Lock)), at_work()));
    if !larp_tracy::ON {
        return Opened { zone: None, outer: None, submission };
    }
    let zone = larp_tracy::zone!("submission");
    let outer = STAGE.with(|s| s.replace(Some(of(Place::Lock))));
    Opened { zone: Some(zone), outer, submission }
}

impl Drop for Opened {
    fn drop(&mut self) {
        if let Some((before, _)) = self.submission {
            stage(before);
        }
        if !larp_tracy::ON {
            return;
        }
        // Its last stage, then itself, then the stage it interrupted
        // goes on: zones end in the order they began.
        drop(STAGE.with(|s| s.take()));
        drop(self.zone.take());
        let outer = self.outer.take();
        STAGE.with(|s| *s.borrow_mut() = outer);
    }
}

/// The next stage of a submission (or the next part of a place).
pub(crate) fn to(place: Place) {
    // (A part of a place that is no submission has no name in the line.)
    if SINCE.get().is_some() && (place as usize) < STAGES.len() {
        stage(Some(place));
    }
    if !larp_tracy::ON {
        return;
    }
    drop(STAGE.with(|s| s.take()));
    let next = of(place);
    STAGE.with(|s| *s.borrow_mut() = Some(next));
}

/// A wait or host call, a zone until it goes.
pub(crate) fn within(kind: Kind) -> Zone {
    use larp_tracy::location as at;
    if !larp_tracy::connected() {
        return Zone::off();
    }
    Zone::at(match kind {
        Kind::Landings => at!("wait: landings or the card"),
        Kind::Lock => at!("wait: the submission lock"),
        Kind::Host => at!("host call"),
    })
}

/// `f`, a host call of the layer's own ([`Kind::Host`]).
pub(crate) fn host<R>(f: impl FnOnce() -> R) -> R {
    let _host = within(Kind::Host);
    let began = SINCE.get().map(|_| Instant::now());
    let result = f();
    if let Some(began) = began {
        HOST_CALLS.fetch_add(began.elapsed().as_micros() as u64, Relaxed);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_longest_pause_is_told_with_the_work_behind_it() {
        let (at, ms) = (Instant::now(), Duration::from_millis);
        let mut p = Pauses::NEW;
        // Before the first work nothing is a pause.
        p.begin(at);
        p.end(at + ms(2));
        p.begin(at + ms(12));
        // Another thread's beside it: no pause until both are done.
        p.begin(at + ms(13));
        p.end(at + ms(14));
        p.end(at + ms(20));
        p.begin(at + ms(23));
        assert_eq!(p.take(), "all=13.0 longest=10.0 ahead_of=2/4");
        // The next frame's: the work that goes on is still at work.
        p.end(at + ms(25));
        p.begin(at + ms(65));
        assert_eq!(p.take(), "all=40.0 longest=40.0 ahead_of=1/1");
        assert_eq!(p.take(), "all=0.0 longest=0.0 ahead_of=0/0");
    }

    /// (One test: the figures are everybody's, and no other test submits.)
    #[test]
    fn the_stages_of_a_submission_are_timed_and_the_longest_told() {
        assert_eq!((STAGES[Place::Lock as usize], STAGES[Place::Remake as usize], STAGES[Place::Sync as usize]), ("lock", "slots", "sync"));
        assert_eq!((STAGES[Place::HeapSend as usize], STAGES[Place::HandedOver as usize], STAGES[Place::SmallSend as usize]), ("heap", "handed", "small"));
        let wait = |ms| std::thread::sleep(std::time::Duration::from_millis(ms));
        // Outside a submission nothing is.
        to(Place::Steps);
        host(|| wait(2));
        let none = spent();
        assert_eq!((none.stages.iter().sum::<u64>(), none.calls), (0, 0));
        {
            let _outer = submission();
            to(Place::Steps);
            wait(4);
            {
                let _inner = submission();
                to(Place::Execute);
                host(|| wait(6));
            }
            // The outer one's stage goes on.
            wait(4);
            to(Place::Most);
        }
        assert!(SINCE.get().is_none());
        let some = spent();
        assert!(some.stages[Place::Steps as usize] >= 7_000 && some.stages[Place::Execute as usize] >= 5_000);
        assert!(some.calls >= 5_000 && some.calls <= some.stages[Place::Execute as usize]);
        assert_eq!(spent().stages, [0; STAGES.len()]);
        let mut told = Spent { stages: [0; STAGES.len()], calls: 12_340 };
        assert_eq!(told.line(), "host_calls=12.3");
        for (at, us) in [(Place::Steps, 8_100), (Place::Remake, 24_300), (Place::Lock, 999), (Place::Tiles, 1_000)] {
            told.stages[at as usize] = us;
        }
        assert_eq!(told.line(), "slots=24.3 steps=8.1 tiles=1.0 host_calls=12.3");
    }
}
