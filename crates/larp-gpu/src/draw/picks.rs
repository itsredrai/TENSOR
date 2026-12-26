//! TENSOR: `LARP_HEAP_PASS_SHARED` (on by default): the pass over the buffer
//! views shaders pick by index (`State::heap_buffers`) is shared with the
//! threads that would only wait for it, and what it keeps of the slots from
//! pass to pass is kept in three parts, each by a thread of its own.
//!
//! One thread looked at every slot named since the last pass while the other
//! recorders stood still: 470 to 895 ms for some 70,000 slots in the first
//! frame of the world, 50 to 120 ms at times in play (GTX 1650, i5-10400F).
//! A recorder that comes to the running pass now takes chunks of its slots
//! ([`Gate::turn`]). No thread is made for it: with the title's all twelve of
//! such a processor are busy as it is.
//!
//! **What comes of it is what one thread makes.** Every slot is made and looked
//! at by itself (`HostHeap::mirror_by`, under the slot's lock), as recorders
//! did beside each other all along; what was found lies in the order of the
//! slots and is kept after the last look. The counts of changes are read before
//! the first look, so a change made during the pass names its slots for the next.
//!
//! The three parts ([`Parts`]) are apart: each keeps its own of every slot, in
//! pages by slot, and none reads another's: the slots by the view table's entry
//! their record names, by the title memory their view watches, and per host copy
//! the span its views read. They are Tequila's (recompdev, `draw/picks.rs`,
//! GPL-3.0-or-later; 58,000 views of 6,400 copies there: 22.2 ms for a mix of
//! changes in one map with ordered maps and sets under it, 1.6, 1.3 and 0.6 ms
//! for the three), with the copies a list holds by parts ([`HeldParts`]) kept
//! beside the spans.
//!
//! With the switch at 0 one thread makes the pass, the others wait, and the
//! slots are kept in the one map (`Picks`), against which the tests hold the
//! parts.
//!
//! `LARP_HEAP_PASS_AHEAD` (on by default): while the title shows a picture of
//! few draws, a loading screen or a menu, each frame looks at some of the slots
//! ([`AHEAD_FOR`]), so that the first frame of the world finds most of them made
//! (`State::heap_buffers_ahead`). Slots named and not looked at yet lie in
//! [`Kept::pending`]; the next pass takes what is left there with those named
//! since.

use std::any::Any;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock};

use super::heldparts::{Copied, HeldParts, Way};
use super::{Picked, Picks, joined, meets};
use crate::host::{FastMap, FastSet};

fn asked(name: &str) -> bool {
    std::env::var(name).map_or(true, |v| !matches!(v.trim(), "0" | "off" | "false" | "no"))
}

/// `LARP_HEAP_PASS_SHARED`. Asked once: a heap's slots are kept one way for as
/// long as it lives.
pub(super) fn shared() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| asked("LARP_HEAP_PASS_SHARED"))
}

/// `LARP_HEAP_PASS_AHEAD`.
pub(super) fn ahead() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| asked("LARP_HEAP_PASS_AHEAD"))
}

/// How long one frame of few draws looks ahead. The loading screen drew some 200
/// frames of 8 ms: 0.4 s of looks, about what the first pass took.
pub(super) const AHEAD_FOR: std::time::Duration = std::time::Duration::from_millis(2);

/// Slots a thread takes at a time, and from how many on a pass is shared: a look
/// takes 1 us where nothing changed and some 10 where the slot is made.
pub(super) const CHUNK: usize = 64;
pub(super) const SHARED_FROM: usize = 256;
/// From how many slots on the three parts are kept by a thread each: fewer take
/// one thread less time than waking others does.
pub(super) const APART_FROM: usize = 4096;

// ---------------------------------------------------------------------------------------------------------------
// Whose turn the pass is, and the work it shares

/// Work of the pass, for as many threads as come.
type Work = &'static (dyn Fn() + Sync);

/// One pass at a time, once a stamp; who comes while one runs takes part in it.
pub(super) struct Gate {
    /// The stamp of the last pass that is through.
    completed: AtomicU64,
    state: Mutex<State>,
    /// Told when the pass has work to share, and when it is over.
    news: Condvar,
    /// Told when the last thread has left the work.
    left: Condvar,
}

struct State {
    running: bool,
    work: Option<Work>,
    /// The work's number: a thread takes part in each once.
    number: u64,
    /// Threads in the work now, and all that were.
    inside: usize,
    helped: usize,
    panic: Option<Box<dyn Any + Send>>,
}

/// The caller's turn: it makes the pass.
pub(super) struct Run<'a> {
    gate: &'a Gate,
    stamp: u64,
}

impl Gate {
    pub(super) const fn new() -> Self {
        Gate {
            completed: AtomicU64::new(0),
            state: Mutex::new(State { running: false, work: None, number: 0, inside: 0, helped: 0, panic: None }),
            news: Condvar::new(),
            left: Condvar::new(),
        }
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// The caller's turn at the pass of `stamp`, or none once it is through. While
    /// another thread's runs the caller waits, and with `help` takes its share of
    /// what that one has to give. A pass that was given up is the next caller's.
    pub(super) fn turn(&self, stamp: u64, help: bool) -> Option<Run<'_>> {
        if self.completed.load(Ordering::Acquire) >= stamp {
            return None;
        }
        let mut seen = 0;
        let mut state = self.state();
        loop {
            if self.completed.load(Ordering::Acquire) >= stamp {
                return None;
            }
            if !state.running {
                state.running = true;
                return Some(Run { gate: self, stamp });
            }
            let fresh = help && state.number != seen;
            match state.work.filter(|_| fresh) {
                Some(work) => {
                    seen = state.number;
                    // Under the lock that also takes the work away ([`Closing`]):
                    // it stands until this thread has left it.
                    state.inside += 1;
                    state.helped += 1;
                    drop(state);
                    let panic = std::panic::catch_unwind(std::panic::AssertUnwindSafe(work)).err();
                    state = self.state();
                    state.inside -= 1;
                    if panic.is_some() {
                        state.panic = panic;
                    }
                    if state.inside == 0 && state.work.is_none() {
                        self.left.notify_one();
                    }
                }
                None => state = self.news.wait(state).unwrap_or_else(|e| e.into_inner()),
            }
        }
    }

    /// The turn, if nobody has it, for looks ahead of a pass: it ends with the
    /// value and is no pass.
    pub(super) fn free(&self) -> Option<Run<'_>> {
        let mut state = self.state();
        (!std::mem::replace(&mut state.running, true)).then(|| Run { gate: self, stamp: 0 })
    }
}

impl Run<'_> {
    /// Runs `work` once for each of `0..jobs`, on this thread and on those that wait
    /// for the pass, and returns once all are through: how many others took part.
    /// A panic of theirs goes on here.
    pub(super) fn share(&self, jobs: usize, work: impl Fn(usize) + Sync) -> usize {
        /// Takes the work away and waits until every thread has left it, also where
        /// this one's share unwinds.
        struct Closing<'a>(&'a Gate);
        impl Drop for Closing<'_> {
            fn drop(&mut self) {
                let mut state = self.0.state();
                state.work = None;
                while state.inside > 0 {
                    state = self.0.left.wait(state).unwrap_or_else(|e| e.into_inner());
                }
            }
        }
        let next = AtomicUsize::new(0);
        let all = || {
            loop {
                let job = next.fetch_add(1, Ordering::Relaxed);
                if job >= jobs {
                    return;
                }
                work(job);
            }
        };
        let all: &(dyn Fn() + Sync) = &all;
        {
            // SAFETY: other threads reach it only through the state, and `Closing`
            // takes it from there and waits for them before this function ends.
            let all = unsafe { std::mem::transmute::<&(dyn Fn() + Sync), Work>(all) };
            let mut state = self.gate.state();
            state.work = Some(all);
            state.number += 1;
            state.helped = 0;
            state.panic = None;
        }
        let closing = Closing(self.gate);
        self.gate.news.notify_all();
        all();
        drop(closing);
        let mut state = self.gate.state();
        let (helped, panic) = (state.helped, state.panic.take());
        drop(state);
        if let Some(panic) = panic {
            std::panic::resume_unwind(panic);
        }
        helped
    }

    /// The pass is through, with all it asks of its list: who waits goes on.
    pub(super) fn finish(self) {
        self.gate.completed.store(self.stamp, Ordering::Release);
    }
}

impl Drop for Run<'_> {
    fn drop(&mut self) {
        self.gate.state().running = false;
        self.gate.news.notify_all();
    }
}

// ---------------------------------------------------------------------------------------------------------------
// What is kept of the slots

/// No entry, no slot, no place.
const NONE: u32 = u32::MAX;

/// Values by a small number, in pages made as they are first written: slots
/// and entries lie apart in a wide range.
struct Paged<V> {
    pages: Vec<Option<Box<[V]>>>,
    /// What a number never written holds.
    fresh: V,
}

const PAGE: usize = 1024;

impl<V: Copy> Paged<V> {
    fn new(fresh: V) -> Self {
        Self { pages: Vec::new(), fresh }
    }

    #[inline]
    fn get(&self, i: u32) -> V {
        match self.pages.get(i as usize / PAGE) {
            Some(Some(page)) => page[i as usize % PAGE],
            _ => self.fresh,
        }
    }

    #[inline]
    fn at(&mut self, i: u32) -> &mut V {
        let page = i as usize / PAGE;
        if self.pages.len() <= page {
            self.pages.resize_with(page + 1, || None);
        }
        let fresh = self.fresh;
        let page = self.pages[page].get_or_insert_with(|| vec![fresh; PAGE].into_boxed_slice());
        &mut page[i as usize % PAGE]
    }

    /// Those of every page made.
    fn all(&self) -> impl Iterator<Item = &V> {
        self.pages.iter().flatten().flat_map(|page| page.iter())
    }
}

/// Which slots' records name each entry of the view table: asked only by the
/// whole entry. A slot is under one entry at a time, so each entry's slots
/// are a list threaded through the slots, and putting or taking a slot
/// touches its neighbours alone however many slots share the entry.
pub(super) struct EntrySlots {
    /// By entry: the first slot of its list.
    first: Paged<u32>,
    /// By slot: the entry it is under, the slots before and after it.
    links: Paged<EntryLink>,
}

#[derive(Clone, Copy)]
struct EntryLink {
    entry: u32,
    before: u32,
    after: u32,
}

impl Default for EntrySlots {
    fn default() -> Self {
        Self { first: Paged::new(NONE), links: Paged::new(EntryLink { entry: NONE, before: NONE, after: NONE }) }
    }
}

impl EntrySlots {
    /// Puts `slot` under `entry`, or under none.
    fn set(&mut self, slot: u32, entry: Option<u32>) {
        let entry = entry.unwrap_or(NONE);
        let EntryLink { entry: under, before, after } = self.links.get(slot);
        if under == entry {
            return;
        }
        if under != NONE {
            if after != NONE {
                self.links.at(after).before = before;
            }
            if before != NONE {
                self.links.at(before).after = after;
            } else {
                *self.first.at(under) = after;
            }
        }
        let after = if entry == NONE { NONE } else { std::mem::replace(self.first.at(entry), slot) };
        if after != NONE {
            self.links.at(after).before = slot;
        }
        *self.links.at(slot) = EntryLink { entry, before: NONE, after };
    }

    /// Appends the slots whose record names `entry`, in no order.
    fn of(&self, entry: u32, out: &mut Vec<u32>) {
        let mut slot = self.first.get(entry);
        while slot != NONE {
            out.push(slot);
            slot = self.links.get(slot).after;
        }
    }
}

/// Which slots' views watch title memory that changed. A slot is in one list
/// alone, by the size of its watch and where it begins, so a look at a range
/// goes through the lists of the places it meets and of the one before.
pub(super) struct WatchSlots {
    /// By slot: its watch and its place in `lists`.
    places: Paged<WatchPlace>,
    lists: Vec<Vec<Watch>>,
    /// Per size of [`WATCH_SHIFTS`]: the list of the watches that begin in
    /// each place of that size.
    begins: [FastMap<u64, u32>; WATCH_SHIFTS.len()],
}

#[derive(Clone, Copy)]
struct WatchPlace {
    watch: (u64, u64),
    list: u32,
    at: u32,
}

#[derive(Clone, Copy)]
struct Watch {
    from: u64,
    to: u64,
    slot: u32,
}

/// The sizes of places (as shifts) watches are listed by: a watch is listed
/// by the first that holds its length, so it ends in the place it begins in
/// or in the next. Most are a few KiB; one longer than the last size is in
/// [`WatchSlots::LONG`].
const WATCH_SHIFTS: [u32; 3] = [20, 24, 28];

impl Default for WatchSlots {
    fn default() -> Self {
        Self {
            places: Paged::new(WatchPlace { watch: (0, 0), list: NONE, at: 0 }),
            lists: vec![Vec::new(), Vec::new()],
            begins: Default::default(),
        }
    }
}

impl WatchSlots {
    /// The list of watches of no memory, which nothing meets.
    const EMPTY: u32 = 0;
    /// The list of watches longer than every place.
    const LONG: u32 = 1;

    /// The list a watch belongs to.
    fn list_of(&mut self, (from, to): (u64, u64)) -> u32 {
        if to <= from {
            return Self::EMPTY;
        }
        let Some(size) = WATCH_SHIFTS.iter().position(|&shift| to - from <= 1 << shift) else {
            return Self::LONG;
        };
        let lists = &mut self.lists;
        *self.begins[size].entry(from >> WATCH_SHIFTS[size]).or_insert_with(|| {
            lists.push(Vec::new());
            lists.len() as u32 - 1
        })
    }

    /// Lists `slot` by `watch`, or not at all.
    fn set(&mut self, slot: u32, watch: Option<(u64, u64)>) {
        let was = self.places.get(slot);
        if was.list != NONE {
            if Some(was.watch) == watch {
                return;
            }
            let list = &mut self.lists[was.list as usize];
            list.swap_remove(was.at as usize);
            if let Some(moved) = list.get(was.at as usize) {
                self.places.at(moved.slot).at = was.at;
            }
        } else if watch.is_none() {
            return;
        }
        let now = match watch {
            Some(watch) => {
                let list = self.list_of(watch);
                let into = &mut self.lists[list as usize];
                into.push(Watch { from: watch.0, to: watch.1, slot });
                WatchPlace { watch, list, at: into.len() as u32 - 1 }
            }
            None => WatchPlace { watch: (0, 0), list: NONE, at: 0 },
        };
        *self.places.at(slot) = now;
    }

    /// The watch of `slot`, if it has a pick.
    fn get(&self, slot: u32) -> Option<(u64, u64)> {
        let place = self.places.get(slot);
        (place.list != NONE).then_some(place.watch)
    }

    /// Every slot with a pick, in no order.
    fn slots(&self) -> impl Iterator<Item = u32> {
        self.lists.iter().flatten().map(|watch| watch.slot)
    }

    /// Appends the slots whose watches meet the sorted, disjoint `changes`,
    /// each once.
    fn meeting(&self, changes: &[(u64, u64)], out: &mut Vec<u32>) {
        fn look(list: &[Watch], changes: &[(u64, u64)], out: &mut Vec<u32>) {
            match changes {
                [] => {}
                &[(from, to)] => {
                    out.extend(list.iter().filter(|w| w.from < to && w.to > from).map(|w| w.slot));
                }
                _ => out.extend(list.iter().filter(|w| meets(changes, (w.from, w.to))).map(|w| w.slot)),
            }
        }
        look(&self.lists[Self::LONG as usize], changes, out);
        for (begins, shift) in self.begins.iter().zip(WATCH_SHIFTS) {
            // The first place no change before this one looked at.
            let mut next = 0;
            for (i, &(from, to)) in changes.iter().enumerate() {
                if to <= from {
                    continue;
                }
                let first = (from >> shift).saturating_sub(1).max(next);
                let last = (to - 1) >> shift;
                if first > last {
                    continue;
                }
                next = last + 1;
                // A change before this one that meets a watch looked at its
                // place already; one past the place after it meets none.
                let mut place = |place: u64, list: u32| {
                    let end = u128::from(place + 2) << shift;
                    let rest = &changes[i..];
                    let most = rest.partition_point(|c| u128::from(c.0) < end);
                    look(&self.lists[list as usize], &rest[..most], out);
                };
                if last - first < begins.len() as u64 {
                    for at in first..=last {
                        if let Some(&list) = begins.get(&at) {
                            place(at, list);
                        }
                    }
                } else {
                    for (&at, &list) in begins.iter().filter(|(at, _)| (first..=last).contains(*at)) {
                        place(at, list);
                    }
                }
            }
        }
    }
}

/// A host copy and the span of title memory its picked views read.
pub(super) type Spanned<T> = (Arc<T>, u64, u64);

/// Per host copy that slots' views read, the span they cover: from the
/// lowest beginning to the highest end. A pass refreshes each copy over it.
///
/// Of a copy that is only held nobody asks the span: its views are not listed
/// ([`Span::counted`]; tens of thousands read the fed heap's), and the span is the
/// widest they covered so far, as `super::Span` has it.
pub(super) struct CopySpans<T> {
    /// By slot: what its view reads and its place in the copy's `views`.
    places: Paged<SpanPlace>,
    spans: Vec<Span<T>>,
    /// The span of each copy, by the copy's address (the span holds it).
    by_copy: FastMap<usize, u32>,
    /// Spans of no copy, to use again.
    free: Vec<u32>,
    /// Spans to look at again ([`Span::changed`]).
    changed: Vec<u32>,
    /// The slots whose view reads a copy.
    views: u32,
    /// The spans by what is asked for their copies ([`Way`]): those brought up
    /// to date, the copies that are only held, and of these the buffer objects
    /// some are the copies of.
    refreshed: FastSet<u32>,
    held: HeldParts<T>,
    objects: FastMap<u32, Arc<crate::bufobj::Object>>,
    /// Every span, as last asked for; `stale` where one came, went or moved an
    /// end since. Not made while lists hold the copies by parts.
    published: Option<Arc<[Spanned<T>]>>,
    stale: bool,
}

#[derive(Clone, Copy)]
struct SpanPlace {
    copy: usize,
    from: u64,
    to: u64,
    span: u32,
    at: u32,
}

struct Span<T> {
    copy: Option<Arc<T>>,
    /// Of a counted span as last worked out ([`CopySpans::settle`]).
    from: u64,
    to: u64,
    /// One of its ends may have moved since, or its last view went.
    changed: bool,
    counted: bool,
    count: u32,
    /// The views of a counted span.
    views: Vec<SpanView>,
}

#[derive(Clone, Copy)]
struct SpanView {
    from: u64,
    to: u64,
    slot: u32,
}

impl<T> Default for CopySpans<T> {
    fn default() -> Self {
        Self {
            places: Paged::new(SpanPlace { copy: 0, from: 0, to: 0, span: NONE, at: 0 }),
            spans: Vec::new(),
            by_copy: Default::default(),
            free: Vec::new(),
            changed: Vec::new(),
            views: 0,
            refreshed: Default::default(),
            held: Default::default(),
            objects: Default::default(),
            published: None,
            stale: false,
        }
    }
}

impl<T: Copied> CopySpans<T> {
    /// Notes that `slot`'s view reads `[from, to)` of a copy, or none.
    fn set(&mut self, slot: u32, copy: Option<(&Arc<T>, u64, u64)>) {
        let was = self.places.get(slot);
        if was.span != NONE {
            if let Some((copy, from, to)) = copy
                && Arc::as_ptr(copy) as usize == was.copy
            {
                if (from, to) != (was.from, was.to) {
                    let span = &mut self.spans[was.span as usize];
                    if span.count == 1 && !span.counted {
                        // The only view takes the span along.
                        (span.from, span.to) = (from, to);
                        self.stale = true;
                    }
                    let at_end = span.counted && (was.from == span.from || was.to == span.to);
                    if span.counted {
                        span.views[was.at as usize] = SpanView { from, to, slot };
                    }
                    *self.places.at(slot) = SpanPlace { from, to, ..was };
                    if at_end {
                        self.again(was.span);
                    }
                    self.reach(was.span, from, to);
                }
                return;
            }
            let span = &mut self.spans[was.span as usize];
            span.count -= 1;
            // It may be shorter now.
            let at_end = span.count == 0 || (span.counted && (was.from == span.from || was.to == span.to));
            if span.counted {
                span.views.swap_remove(was.at as usize);
                if let Some(last) = span.views.get(was.at as usize) {
                    self.places.at(last.slot).at = was.at;
                }
            }
            self.views -= 1;
            if at_end {
                self.again(was.span);
            }
        }
        let Some((copy, from, to)) = copy else {
            if was.span != NONE {
                self.places.at(slot).span = NONE;
            }
            return;
        };
        let key = Arc::as_ptr(copy) as usize;
        let at = match self.by_copy.get(&key) {
            Some(&at) => at,
            None => self.open(key, copy),
        };
        let span = &mut self.spans[at as usize];
        if span.count == 0 {
            // No view is within it: the first is outside.
            (span.from, span.to) = (u64::MAX, 0);
        }
        span.count += 1;
        let mut place = 0;
        if span.counted {
            place = span.views.len() as u32;
            span.views.push(SpanView { from, to, slot });
        }
        *self.places.at(slot) = SpanPlace { copy: key, from, to, span: at, at: place };
        self.views += 1;
        self.reach(at, from, to);
    }

    /// A span for `copy`, at address `key`, which has none.
    fn open(&mut self, key: usize, copy: &Arc<T>) -> u32 {
        let way = copy.way();
        let span = Span {
            copy: Some(copy.clone()),
            from: u64::MAX,
            to: 0,
            changed: false,
            counted: cfg!(feature = "diagnostics") || matches!(way, Way::Refreshed),
            count: 0,
            views: Vec::new(),
        };
        let at = match self.free.pop() {
            Some(at) => {
                self.spans[at as usize] = span;
                at
            }
            None => {
                self.spans.push(span);
                self.spans.len() as u32 - 1
            }
        };
        match way {
            Way::Refreshed => {
                self.refreshed.insert(at);
            }
            Way::Held => self.held.insert(copy),
            Way::Object(object) => {
                self.held.insert(copy);
                self.objects.insert(at, object);
            }
        }
        self.by_copy.insert(key, at);
        at
    }

    /// A view of span `at` reads `[from, to)`: the span reaches that far.
    fn reach(&mut self, at: u32, from: u64, to: u64) {
        let span = &mut self.spans[at as usize];
        if from >= span.from && to <= span.to {
            return;
        }
        if span.counted {
            self.again(at);
        } else {
            (span.from, span.to) = (span.from.min(from), span.to.max(to));
            self.stale = true;
        }
    }

    fn again(&mut self, at: u32) {
        if !std::mem::replace(&mut self.spans[at as usize].changed, true) {
            self.changed.push(at);
        }
    }

    /// Works out the spans whose ends may have moved and lets go of the
    /// copies no view reads any more: before anything is asked of the spans.
    fn settle(&mut self) {
        for at in self.changed.drain(..) {
            let span = &mut self.spans[at as usize];
            span.changed = false;
            if span.count == 0 {
                if let Some(copy) = span.copy.take() {
                    let key = Arc::as_ptr(&copy) as usize;
                    self.by_copy.remove(&key);
                    self.refreshed.remove(&at);
                    self.held.remove(key);
                    self.objects.remove(&at);
                }
                span.views = Vec::new();
                self.free.push(at);
                self.stale = true;
            } else if span.counted {
                let ends = span.views.iter().fold((u64::MAX, 0), |(from, to), v| (v.from.min(from), v.to.max(to)));
                if ends != (span.from, span.to) {
                    (span.from, span.to) = ends;
                    self.stale = true;
                }
            }
        }
        if std::mem::take(&mut self.stale) {
            self.published = None;
        }
    }

    /// Every copy with its span, made anew only when one was added, removed or
    /// moved an end.
    fn published(&mut self) -> Arc<[Spanned<T>]> {
        self.settle();
        let spans = &self.spans;
        self.published
            .get_or_insert_with(|| {
                spans.iter().filter_map(|span| Some((span.copy.clone()?, span.from, span.to))).collect::<Vec<_>>().into()
            })
            .clone()
    }

    fn by_parts(&mut self) -> Asked<T> {
        self.settle();
        // (One that nobody asks for would keep copies whose views have gone.)
        self.published = None;
        let refreshed = self.refreshed.iter().map(|&at| &self.spans[at as usize]);
        Asked {
            spans: refreshed.filter_map(|span| Some((span.copy.clone()?, span.from, span.to))).collect(),
            open: self.objects.values().filter(|object| object.lock_open()).cloned().collect(),
            held: self.held.give(),
        }
    }
}

/// What is kept of the slots, in three parts that do not read each other.
struct Parts<T> {
    entries: EntrySlots,
    watches: WatchSlots,
    spans: CopySpans<T>,
}

impl<T> Default for Parts<T> {
    fn default() -> Self {
        Self { entries: Default::default(), watches: Default::default(), spans: Default::default() }
    }
}

/// One of the three, for a thread of its own.
pub(super) enum Part<'a, T> {
    Spans(&'a mut CopySpans<T>),
    Watches(&'a mut WatchSlots),
    Entries(&'a mut EntrySlots),
}

impl<T: Copied> Part<'_, T> {
    /// Keeps this part of what a look at each of `slots` found. Together the
    /// three keep what [`Kept::update`] does.
    pub(super) fn keep(&mut self, slots: &[u32], found: &[Look<T>]) {
        let found = slots.iter().zip(found).filter_map(|(&slot, look)| match look {
            Look::Same => None,
            Look::Now(now) => Some((slot, now.as_ref())),
        });
        match self {
            Self::Spans(spans) => found.for_each(|(slot, now)| spans.set(slot, now.and_then(Picked::reads))),
            Self::Watches(watches) => found.for_each(|(slot, now)| watches.set(slot, now.map(|p| p.watch))),
            Self::Entries(entries) => found.for_each(|(slot, now)| entries.set(slot, now.and_then(|p| p.entry))),
        }
    }
}

impl<T> Picked<T> {
    fn reads(&self) -> Option<(&Arc<T>, u64, u64)> {
        self.copy.as_ref().map(|(copy, from, to)| (copy, *from, *to))
    }
}

/// What a look at one slot gave.
pub(super) enum Look<T = crate::shadow::Shadow> {
    /// What is kept of it stands. (Said without the copy: a count on one that
    /// tens of thousands of slots read is a line of memory all threads write.)
    Same,
    /// This is kept of it now; none: it holds no buffer view.
    Now(Option<Picked<T>>),
}

/// What a pass asks of its list for the copies the slots' views read, those that
/// are only held by parts (`super::heldparts`).
pub(super) struct Asked<T = crate::shadow::Shadow> {
    /// To bring up to date over the span.
    pub(super) spans: Vec<Spanned<T>>,
    /// Buffer objects among them with an open write lock.
    pub(super) open: Vec<Arc<crate::bufobj::Object>>,
    pub(super) held: Vec<Arc<[Arc<T>]>>,
}

enum Keep<T> {
    One(Picks<T>),
    Parts(Parts<T>),
}

/// The pass's slots of one host heap, with what names the ones to look at
/// again: a release by the entry of the view it ends, a change of host
/// copies by the memory it is told for.
pub(super) struct Kept<T = crate::shadow::Shadow> {
    /// How often slots were named.
    passes: u64,
    /// The counts of copy changes (`descriptor::stage::seq`) and of ended
    /// views (`descriptor::ended_count`) as slots were last named.
    pub(super) seq: u64,
    pub(super) ended: u64,
    /// Where the sweep's next share begins.
    #[cfg(feature = "diagnostics")]
    pub(super) cursor: u32,
    /// Slots named and not looked at yet, by looks ahead of a pass.
    pub(super) pending: Vec<u32>,
    /// What a shared pass found, for its room (85,000 slots: 4 MB).
    pub(super) found: Vec<Look<T>>,
    keep: Keep<T>,
}

impl<T: Copied> Kept<T> {
    /// Nothing kept yet; with `parts` in three parts, else in one map.
    pub(super) fn new(parts: bool) -> Self {
        Kept {
            passes: 0,
            seq: 0,
            ended: 0,
            #[cfg(feature = "diagnostics")]
            cursor: 0,
            pending: Vec::new(),
            found: Vec::new(),
            keep: if parts { Keep::Parts(Parts::default()) } else { Keep::One(Picks::default()) },
        }
    }

    pub(super) fn in_parts(&self) -> bool {
        matches!(self.keep, Keep::Parts(_))
    }

    /// The slots to look at now, in order and each once: those `written`, those
    /// whose views read copies that `changes` met, those whose record names one
    /// of `entries`, and those still pending. `every` slot with a buffer view, and
    /// all that are kept, the first time and where a log has lost some (none).
    /// With how many each named, as the first four of `HEAP_PASS_WHY` (the pending
    /// among the written), and whether it was every slot.
    pub(super) fn name(
        &mut self,
        written: Vec<u32>,
        changes: Option<Vec<(u64, u64)>>,
        entries: Option<Vec<u32>>,
        every: impl FnOnce() -> Vec<u32>,
    ) -> (Vec<u32>, [u64; 5], bool) {
        let mut slots = written;
        slots.append(&mut self.pending);
        let mut why = [0u64; 5];
        let all = match (self.passes, changes, entries) {
            (1.., Some(changes), Some(entries)) => {
                let written = slots.len();
                match &self.keep {
                    Keep::One(picks) => {
                        for entry in entries {
                            slots.extend(picks.by_entry.range((entry, 0)..=(entry, u32::MAX)).map(|&(_, slot)| slot));
                        }
                    }
                    Keep::Parts(parts) => entries.into_iter().for_each(|entry| parts.entries.of(entry, &mut slots)),
                }
                let released = slots.len();
                if !changes.is_empty() {
                    let changes = joined(changes);
                    match &mut self.keep {
                        Keep::One(picks) => picks.slots_meeting(&changes, &mut slots),
                        Keep::Parts(parts) => parts.watches.meeting(&changes, &mut slots),
                    }
                }
                why[0] = written as u64;
                why[1] = (released - written) as u64;
                why[2] = (slots.len() - released) as u64;
                false
            }
            _ => {
                slots.extend(every());
                match &self.keep {
                    Keep::One(picks) => slots.extend(picks.slots.keys().copied()),
                    Keep::Parts(parts) => slots.extend(parts.watches.slots()),
                }
                true
            }
        };
        slots.sort_unstable();
        slots.dedup();
        if all {
            why[3] = slots.len() as u64;
        }
        self.passes += 1;
        (slots, why, all)
    }

    /// Whether this is what is kept of `slot`: the copy's address and the range
    /// read there, the memory watched, the entry. Asked of the parts alone; the
    /// one map compares as it is updated.
    pub(super) fn holds(
        &self,
        slot: u32,
        copy: Option<(usize, u64, u64)>,
        watch: (u64, u64),
        entry: Option<u32>,
    ) -> bool {
        let Keep::Parts(parts) = &self.keep else { return false };
        let place = parts.spans.places.get(slot);
        let read = (place.span != NONE).then_some((place.copy, place.from, place.to));
        read == copy
            && parts.watches.get(slot) == Some(watch)
            && parts.entries.links.get(slot).entry == entry.unwrap_or(NONE)
    }

    /// Keeps what a look at `slot` gave.
    pub(super) fn update(&mut self, slot: u32, look: Look<T>) {
        let Look::Now(now) = look else { return };
        match &mut self.keep {
            Keep::One(picks) => picks.update(slot, now),
            Keep::Parts(parts) => {
                let now = now.as_ref();
                parts.entries.set(slot, now.and_then(|p| p.entry));
                parts.watches.set(slot, now.map(|p| p.watch));
                parts.spans.set(slot, now.and_then(Picked::reads));
            }
        }
    }

    /// The three parts, where it is kept in them: [`Part::keep`] of each does
    /// what [`Kept::update`] of every slot does.
    pub(super) fn parts(&mut self) -> Option<[Part<'_, T>; 3]> {
        match &mut self.keep {
            Keep::One(_) => None,
            Keep::Parts(parts) => Some([
                Part::Spans(&mut parts.spans),
                Part::Watches(&mut parts.watches),
                Part::Entries(&mut parts.entries),
            ]),
        }
    }

    /// Lets go of copies whose last view has gone.
    pub(super) fn settle(&mut self) {
        if let Keep::Parts(parts) = &mut self.keep {
            parts.spans.settle();
        }
    }

    /// The slots whose view reads a copy, and the copies they read.
    pub(super) fn counts(&mut self) -> (u32, usize) {
        self.settle();
        match &self.keep {
            Keep::One(picks) => (picks.views, picks.spans.len()),
            Keep::Parts(parts) => (parts.spans.views, parts.spans.by_copy.len()),
        }
    }

    /// The bytes of all spans.
    pub(super) fn bytes(&mut self) -> u64 {
        self.settle();
        match &self.keep {
            Keep::One(picks) => picks.spans.values().map(|span| span.max_to - span.min_from).sum(),
            Keep::Parts(parts) => {
                parts.spans.spans.iter().filter(|span| span.copy.is_some()).map(|span| span.to - span.from).sum()
            }
        }
    }

    /// What a list is asked for, the copies that are only held by parts.
    pub(super) fn by_parts(&mut self) -> Asked<T> {
        match &mut self.keep {
            Keep::One(picks) => {
                picks.unpublish();
                Asked {
                    spans: picks.refreshed_spans().map(|(copy, from, to)| (copy.clone(), from, to)).collect(),
                    open: picks.objects.values().filter(|object| object.lock_open()).cloned().collect(),
                    held: picks.held.give(),
                }
            }
            Keep::Parts(parts) => parts.spans.by_parts(),
        }
    }

    /// Every copy with its span, for a list that is asked for each by itself.
    pub(super) fn published(&mut self) -> Arc<[Spanned<T>]> {
        match &mut self.keep {
            Keep::One(picks) => picks.published_spans(),
            Keep::Parts(parts) => parts.spans.published(),
        }
    }

    /// `f` for the range `[from, to)` each slot's view reads of a copy.
    pub(super) fn each(&self, f: &mut impl FnMut(u64, u64)) {
        match &self.keep {
            Keep::One(picks) => {
                picks.slots.values().filter_map(Picked::reads).for_each(|(_, from, to)| f(from, to));
            }
            Keep::Parts(parts) => {
                parts.spans.places.all().filter(|place| place.span != NONE).for_each(|place| f(place.from, place.to));
            }
        }
    }

    /// What is kept of `slot`.
    #[cfg(any(test, feature = "diagnostics"))]
    pub(super) fn get(&self, slot: u32) -> Option<Picked<T>> {
        match &self.keep {
            Keep::One(picks) => {
                let was = picks.slots.get(&slot)?;
                Some(Picked { copy: was.copy.clone(), watch: was.watch, entry: was.entry })
            }
            Keep::Parts(parts) => {
                let watch = parts.watches.get(slot)?;
                let entry = parts.entries.links.get(slot).entry;
                let place = parts.spans.places.get(slot);
                let copy = parts.spans.spans.get(place.span as usize).and_then(|span| span.copy.clone());
                Some(Picked {
                    copy: copy.map(|copy| (copy, place.from, place.to)),
                    watch,
                    entry: (entry != NONE).then_some(entry),
                })
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;
    use std::sync::Barrier;

    use super::*;

    /// Of the copies of these tests, those from here on are only held
    /// (`draw::picks_tests`).
    const HELD: u32 = 1000;

    struct Dice(u64);
    impl Dice {
        fn next(&mut self, below: u64) -> u64 {
            self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            (self.0 >> 32) % below
        }
    }

    fn picked(dice: &mut Dice, copies: &[Arc<u32>], slot: u32) -> Option<Picked<u32>> {
        // Watches of all sizes, about the lines between places too.
        let at = [1 << 20, 1 << 24, 5 << 20][dice.next(3) as usize] + dice.next(64) * 0x1_0000;
        let from = at - dice.next(3) * 0x800;
        let len = [0x400, 0x1_0000, 3 << 20, 40 << 20, 1 << 29][dice.next(5) as usize];
        let entry = (dice.next(2) == 0).then_some(slot % 13);
        match dice.next(6) {
            0 => None,
            1 => Some(Picked { copy: None, watch: (from, from + len), entry }),
            _ => {
                let copy = copies[dice.next(copies.len() as u64) as usize].clone();
                Some(Picked { copy: Some((copy, from, from + 0x100 * (1 + dice.next(8)))), watch: (from, from + len), entry })
            }
        }
    }

    fn again(p: &Option<Picked<u32>>) -> Look<u32> {
        Look::Now(p.as_ref().map(|p| Picked { copy: p.copy.clone(), watch: p.watch, entry: p.entry }))
    }

    fn sorted(spans: &[Spanned<u32>]) -> Vec<(u32, u64, u64)> {
        let mut out: Vec<_> = spans.iter().map(|(copy, from, to)| (**copy, *from, *to)).collect();
        out.sort_unstable();
        out
    }

    fn ids(asked: &Asked<u32>) -> Vec<u32> {
        let mut out: Vec<u32> = asked.held.iter().flat_map(|part| part.iter().map(|copy| **copy)).collect();
        out.sort_unstable();
        out
    }

    fn ranges(kept: &Kept<u32>) -> Vec<(u64, u64)> {
        let mut out = Vec::new();
        kept.each(&mut |from, to| out.push((from, to)));
        out.sort_unstable();
        out
    }

    /// The one map and the parts, told the same, name the same slots and ask a list
    /// for the same copies over the same spans, whoever keeps the parts.
    #[test]
    fn the_parts_keep_what_the_one_map_keeps() {
        const SLOTS: u32 = 5000;
        let mut dice = Dice(0x1234_5678_9abc_def0);
        let copies: Vec<Arc<u32>> = (0..12u32).chain(HELD..HELD + 12).map(Arc::new).collect();
        let (mut one, mut parts, mut apart) = (Kept::<u32>::new(false), Kept::new(true), Kept::new(true));
        assert!(!one.in_parts() && parts.in_parts() && one.parts().is_none());
        let gate = Gate::new();
        for round in 0..60 {
            let written: Vec<u32> = (0..if round % 8 == 0 { SLOTS } else { 1 + dice.next(200) as u32 })
                .map(|_| dice.next(u64::from(SLOTS)) as u32)
                .collect();
            let changes: Vec<(u64, u64)> = (0..dice.next(5))
                .map(|_| {
                    let from = dice.next(48 << 20);
                    (from, from + [1, 0x1000, 9 << 20][dice.next(3) as usize])
                })
                .collect();
            let entries: Vec<u32> = (0..dice.next(3)).map(|_| dice.next(16) as u32).collect();
            let names = [&mut one, &mut parts, &mut apart]
                .map(|kept| kept.name(written.clone(), Some(changes.clone()), Some(entries.clone()), || written.clone()));
            assert_eq!(names[0], names[1]);
            assert_eq!(names[0], names[2]);
            assert_eq!(names[0].2, round == 0);
            let slots = &names[0].0;
            assert!(slots.windows(2).all(|w| w[0] < w[1]));

            let now: Vec<_> = slots.iter().map(|&slot| picked(&mut dice, &copies, slot)).collect();
            for (&slot, now) in slots.iter().zip(&now) {
                one.update(slot, again(now));
                parts.update(slot, again(now));
            }
            let found: Vec<_> = now.iter().map(again).collect();
            {
                let of = apart.parts().unwrap().map(Mutex::new);
                let pass = gate.turn(round + 1, true).unwrap();
                pass.share(of.len(), |k| of[k].lock().unwrap().keep(slots, &found));
                pass.finish();
            }
            for (&slot, now) in slots.iter().zip(&now) {
                let copy = now.as_ref().and_then(Picked::reads).map(|(copy, from, to)| (Arc::as_ptr(copy) as usize, from, to));
                let (watch, entry) = now.as_ref().map_or(((0, 0), None), |p| (p.watch, p.entry));
                assert_eq!(parts.holds(slot, copy, watch, entry), now.is_some());
                assert!(!one.holds(slot, copy, watch, entry), "the one map compares by itself");
                for kept in [&one, &parts, &apart] {
                    let was = kept.get(slot);
                    assert_eq!(was.as_ref().map(|p| (p.watch, p.entry)), now.as_ref().map(|p| (p.watch, p.entry)));
                    assert_eq!(
                        was.as_ref().and_then(Picked::reads).map(|r| (**r.0, r.1, r.2)),
                        now.as_ref().and_then(Picked::reads).map(|r| (**r.0, r.1, r.2))
                    );
                }
            }
            for other in [&mut parts, &mut apart] {
                assert_eq!(one.counts(), other.counts());
                assert_eq!(ranges(&one), ranges(other));
                let (a, b) = (one.by_parts(), other.by_parts());
                assert_eq!(ids(&a), ids(&b));
                assert_eq!(sorted(&a.spans), sorted(&b.spans));
            }
            // (Of a copy that is only held the span is no smaller than its views'; how
            // much wider follows from the order they came in, which is the same here.)
            assert_eq!(one.bytes(), parts.bytes());
            assert_eq!(sorted(&one.published()), sorted(&parts.published()));
        }
        for slot in 0..SLOTS {
            parts.update(slot, Look::Now(None));
            apart.update(slot, Look::Now(None));
        }
        drop((parts.by_parts(), apart.by_parts(), one));
        assert_eq!((parts.counts(), apart.counts()), ((0, 0), (0, 0)));
        assert!(copies.iter().all(|copy| Arc::strong_count(copy) == 1), "nothing keeps a copy no slot reads");
    }

    #[test]
    fn a_slot_not_looked_at_yet_is_named_with_the_next_ones() {
        for parts in [false, true] {
            let mut kept = Kept::<u32>::new(parts);
            let seen = |entry| Look::Now(Some(Picked { copy: None, watch: (0x1000, 0x2000), entry: Some(entry) }));
            let (slots, _, all) = kept.name(vec![7], None, None, || (0..10).collect());
            assert!(all && slots == (0..10).collect::<Vec<_>>());
            // Looked at ahead of a pass: the last five.
            kept.pending = slots;
            for slot in (5..10).rev() {
                assert_eq!(kept.pending.pop(), Some(slot));
                kept.update(slot, seen(slot));
            }
            // Slot 8 is written again and the view of slot 9 ends: both are looked at
            // once more, with those that were left.
            let (slots, why, all) = kept.name(vec![8], Some(Vec::new()), Some(vec![9]), || panic!("the logs have all"));
            assert_eq!((slots, all), (vec![0, 1, 2, 3, 4, 8, 9], false));
            assert_eq!(why, [6, 1, 0, 0, 0]);
            assert!(kept.pending.is_empty());
            // The memory they watch has another copy: those looked at so far.
            let (slots, ..) = kept.name(Vec::new(), Some(vec![(0x1fff, 0x3000)]), Some(Vec::new()), Vec::new);
            assert_eq!(slots, [5, 6, 7, 8, 9]);
            // A log that lost some: every slot, and those kept that hold no view now.
            kept.pending = vec![3];
            let (slots, _, all) = kept.name(Vec::new(), None, Some(Vec::new()), || vec![1, 5]);
            assert_eq!((slots, all), (vec![1, 3, 5, 6, 7, 8, 9], true));
        }
    }

    #[test]
    fn a_copy_that_lost_its_views_and_got_others_is_spanned_by_those() {
        let (copy, held) = (Arc::new(1u32), Arc::new(HELD));
        let mut kept = Kept::<u32>::new(true);
        let at = |copy: &Arc<u32>, from, to| Look::Now(Some(Picked { copy: Some((copy.clone(), from, to)), watch: (from, to), entry: None }));
        for copy in [&copy, &held] {
            kept.update(0, at(copy, 0x100, 0x900));
            kept.update(0, Look::Now(None));
            kept.update(1, at(copy, 0x300, 0x400));
            assert_eq!(sorted(&kept.published()), [(**copy, 0x300, 0x400)]);
            kept.update(1, Look::Now(None));
            assert_eq!(kept.counts(), (0, 0));
        }
        // Its place is used again.
        kept.update(2, at(&copy, 0x10, 0x20));
        kept.update(2, Look::Same);
        assert_eq!(sorted(&kept.published()), [(1, 0x10, 0x20)]);
    }

    #[test]
    fn those_who_wait_do_each_job_once_with_the_one_whose_turn_it_is() {
        const THREADS: usize = 6;
        let gate = Gate::new();
        let passes = AtomicUsize::new(0);
        std::thread::scope(|scope| {
            for thread in 0..THREADS {
                let (gate, passes) = (&gate, &passes);
                scope.spawn(move || {
                    for stamp in 1..=300u64 {
                        // (One of them only waits.)
                        if let Some(pass) = gate.turn(stamp, thread != 0) {
                            for jobs in [0, 1, 40] {
                                let done: Vec<AtomicUsize> = (0..jobs).map(|_| AtomicUsize::new(0)).collect();
                                assert!(pass.share(jobs, |k| {
                                    done[k].fetch_add(1, Ordering::Relaxed);
                                }) < THREADS);
                                assert!(done.iter().all(|n| n.load(Ordering::Relaxed) == 1));
                            }
                            passes.fetch_add(1, Ordering::Relaxed);
                            pass.finish();
                        }
                        assert!(gate.completed.load(Ordering::Acquire) >= stamp);
                    }
                });
            }
        });
        assert_eq!(passes.load(Ordering::Relaxed), 300);
        assert!(gate.turn(300, true).is_none());
    }

    #[test]
    fn a_thread_that_waits_takes_a_job() {
        let gate = Gate::new();
        let pass = gate.turn(1, true).unwrap();
        // Two jobs that end only together: the second needs another thread.
        let both = Barrier::new(2);
        std::thread::scope(|scope| {
            scope.spawn(|| assert!(gate.turn(1, true).is_none()));
            let threads = Mutex::new(BTreeSet::new());
            let helped = pass.share(2, |_| {
                both.wait();
                threads.lock().unwrap().insert(format!("{:?}", std::thread::current().id()));
            });
            assert_eq!((helped, threads.lock().unwrap().len()), (1, 2));
            pass.finish();
        });
    }

    #[test]
    fn a_pass_given_up_is_the_next_ones() {
        let gate = Gate::new();
        let given_up = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            let pass = gate.turn(5, true).unwrap();
            assert!(gate.free().is_none());
            assert!(gate.free().is_none(), "asking for the turn does not end the one that runs");
            pass.share(3, |k| assert!(k < 2, "the third job fails"));
        }));
        assert!(given_up.is_err());
        // A look ahead takes the turn and gives it back with no pass made.
        drop(gate.free().unwrap());
        gate.turn(5, false).unwrap().finish();
        assert!(gate.turn(5, true).is_none() && gate.turn(4, true).is_none());
        assert!(gate.turn(6, true).is_some());
    }

    #[test]
    fn a_job_that_fails_on_a_helper_fails_the_pass() {
        let gate = Gate::new();
        let pass = gate.turn(1, true).unwrap();
        let both = Barrier::new(2);
        let own = std::thread::current().id();
        std::thread::scope(|scope| {
            let waits = scope.spawn(|| gate.turn(1, true).map(Run::finish));
            let shared = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                pass.share(2, |_| {
                    both.wait();
                    assert!(std::thread::current().id() == own, "on the helper");
                })
            }));
            assert!(shared.is_err());
            drop(pass);
            // The helper lives on and makes the pass itself.
            assert!(waits.join().unwrap().is_some());
        });
    }

    /// `cargo test -p larp-gpu --release heap_keep_speed -- --ignored --nocapture`:
    /// what 58,000 views of 6,400 copies cost to keep, on one thread.
    #[test]
    #[ignore = "a measurement"]
    fn heap_keep_speed() {
        let copies: Vec<Arc<u32>> = (0..6400).map(|n| Arc::new(HELD + n - 40)).collect();
        for in_parts in [false, true] {
            let mut dice = Dice(42);
            let mut kept = Kept::<u32>::new(in_parts);
            for name in ["the first fill", "a mix of changes"] {
                let found: Vec<Look<u32>> = (0..58_000u64)
                    .map(|slot| {
                        let copy = if name == "the first fill" { slot % 6400 } else { dice.next(6400) };
                        let from = copy * 0x1_0000 + dice.next(16) * 0x100;
                        let copy = Some((copies[copy as usize].clone(), from, from + 0x100));
                        Look::Now(Some(Picked { copy, watch: (from, from + 0x1_0000), entry: Some(slot as u32) }))
                    })
                    .collect();
                let began = std::time::Instant::now();
                for (slot, look) in found.into_iter().enumerate() {
                    kept.update(slot as u32, look);
                }
                kept.settle();
                println!("in parts {in_parts}, {name}: {:.1} ms", began.elapsed().as_secs_f64() * 1e3);
            }
        }
    }
}
