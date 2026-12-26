//! TENSOR: on a card that cannot hold every heap of streamed textures, those every pixel reads stay on it.
//!
//! A GTX 1650 (4 GB) is 230 to 330 MB short of what the world takes. The system leaves the rest in the PC's
//! memory, and it takes heaps of streamed textures for that, whose priority is the lowest
//! (`d3d12ma/shim.cpp` `priority_of`). Which of them it takes is chance. Most cost next to nothing there:
//! of a texture in view a frame reads a few texels a pixel, near each other. But the noises of the sky and
//! the tables of the lighting lie in such heaps too, and a program that runs for every pixel reads them all
//! over: of three starts in the same place, with as much memory off the card in each, two had frames of
//! 52 and 56 ms and one of 73.
//!
//! So a thread looks every few seconds which textures the compute programs and the draws over the whole
//! target read lately (`crate::descriptor::stage` `each_texture`), and gives the heaps they lie in the
//! priority of the render targets. A heap none of them read for some minutes goes back to its pool's.
//! Nothing of the picture depends on it: a heap holds the same bytes wherever it lies.
//!
//! **The card filled again** ([`Fill`], `LARP_CARD_FILL`). The world goes on the card far over the process's budget
//! while it loads: the system takes whatever finds a free range. Later it brings memory of low priority back only while
//! the process is under its budget, which it never is again. So after a change of the upscaler's mode 240 to 460 MB of
//! textures lay outside, where 272 had, with 340 MB of the card free: 5 ms a frame. Memory of high priority it brings
//! back over the budget too, within some seconds. So where the card has much room and textures lie outside for a while,
//! their heaps are of that class for some seconds, and what came in stays when they are of low priority again.
//!
//! Only those that lie outside ([`lying_outside`]), and no more than find room ([`Fill::KEEPS`]). With all of them, 440 to
//! 620 MB for 440 to 560 free, they came in where targets and buffers had lain, 75 to 99 MB of these: a frame took 100 to
//! 150 ms until it was over and those were back, 10 to 14 seconds after every change. At the very bottom of the class
//! ([`FILLED`]) no less than at the priority of the targets.
//!
//! The system takes its time: after a change the most of it came back 8 to 14 seconds after the room for the new mode
//! was made, whatever the priority was until then, and often some 32 MB of it 3 seconds after they rose. One that ended
//! 3 seconds after those left 360 to 470 MB outside for good (a frame of 53 ms for one of 46). So it lasts long enough
//! for the most, and tries again soon where nothing came.
//!
//! **What is in view** (`LARP_HEAPS_IN_VIEW`, off). Three quarters of the heaps hold nothing the frame reads: streets
//! behind the camera, and those left some seconds ago. The system takes any heap of the class, but those are what it takes:
//! in 25 minutes of driving 40 to 290 MB of them lay outside, and the frames read 0 to 16 MB of it. With the switch the
//! heaps the draws of the last frames read are of the higher class too, after those above, for half a minute after the
//! last look that found them read. Nothing gets faster by it, also not the road's program, which reads up to twelve
//! pictures of the ground at every pixel and takes three times as long at times: its pictures lie on the card then too.
//!
//! `LARP_HEAPS_BY_USE=0` (a live switch) leaves every heap at its pool's priority. The bench's
//! `LARP_HEAPS_TURNED` does the opposite of what is good: those heaps go first and all others stay, so a
//! slow start can be had whenever one is wanted.

use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering::{Acquire, Release}};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::{
    D3D12_RESIDENCY_PRIORITY, D3D12_RESIDENCY_PRIORITY_HIGH, D3D12_RESIDENCY_PRIORITY_MINIMUM, D3D12_RESIDENCY_PRIORITY_NORMAL, ID3D12Heap,
};
use windows::core::Interface;

use crate::live::Live;
use crate::texheap::Held;

static ON: Live = Live::new("LARP_HEAPS_BY_USE", true);
/// Off: it brings nothing (module comment), and heaps only in view would share the class, and the bound, of those every
/// pixel reads.
static IN_VIEW: Live = Live::new("LARP_HEAPS_IN_VIEW", false);
static TURNED: Live = Live::new("LARP_HEAPS_TURNED", false);
static FILL: Live = Live::new("LARP_CARD_FILL", true);
static LARGE: Live = Live::new("LARP_CARD_FILL_LARGE", true);

/// Between two looks.
const EVERY: Duration = Duration::from_secs(3);
/// The looks a heap stays after the last that found it read (three minutes).
const STAYS: u64 = 60;
/// The same for a heap that only draws of a part of the target read (half a minute): the street is another by then.
const VIEW_STAYS: u64 = 10;
/// The most heaps raised at a look: one that lay in the PC's memory comes back in one piece, and a frame
/// waits for it.
const RAISED: usize = 4;
/// The most bytes of heaps kept: what stays pushes something else out, and the targets and the geometry
/// have the same priority.
const MOST: u64 = 384 << 20;
/// Looks between two lines of the log.
const SAID_EVERY: u64 = 10;

/// While the card is filled, between two looks, and the least priority of the heaps then: what else is of the class goes
/// last.
const FILLS: Duration = Duration::from_millis(500);
const FILLED: u32 = 0xa000_0000;

/// The priority of a heap of priority `own` while the card is filled: among themselves they keep their order.
fn filled(own: i32) -> i32 {
    (FILLED | ((own as u32).min(D3D12_RESIDENCY_PRIORITY_HIGH.0 as u32 - (1 << 16)) >> 16)) as i32
}

/// Whether `priority` is one of [`filled`]: under all others of the class.
fn is_filled(priority: i32) -> bool {
    (FILLED..D3D12_RESIDENCY_PRIORITY_HIGH.0 as u32).contains(&(priority as u32))
}

/// Whether the card is being filled now: heaps may be of high priority for it.
static FILLING: AtomicBool = AtomicBool::new(false);
/// Asked to end that, and the thread that does.
static STOP: AtomicBool = AtomicBool::new(false);
static THREAD: OnceLock<std::thread::Thread> = OnceLock::new();

pub(crate) fn filling() -> bool {
    FILLING.load(Acquire)
}

/// Room was made on the card while the picture stands still (`crate::room` `Still`): the next look may begin a [`Fill`].
static SOON: AtomicBool = AtomicBool::new(false);

pub(crate) fn fill_soon() {
    SOON.store(true, Release);
    if let Some(thread) = THREAD.get() {
        thread.unpark();
    }
}

/// Ends a [`Fill`] that is on, and waits, not for long, until the heaps have their own priorities again.
pub(crate) fn stop_filling() {
    if !filling() {
        return;
    }
    STOP.store(true, Release);
    if let Some(thread) = THREAD.get() {
        thread.unpark();
    }
    let asked = Instant::now();
    while filling() && asked.elapsed() < Duration::from_millis(500) {
        std::thread::sleep(Duration::from_millis(1));
    }
    // (One that ended by itself just then did not take the question: it would count against the next.)
    if !filling() {
        STOP.store(false, Release);
    }
}

/// Which of `held` lie in the PC's memory. The kernel tells how much of each priority class does, not what: so one after
/// another is of the lowest for a moment, and what that class has outside more than just before is this heap or nothing.
/// (Of 78 heaps it was right about every one, by the speed the card read them at; the figure follows the priority in
/// 0.04 ms at most.) Of that class are besides only the geometry no frame reads, which `crate::pieceuse` leaves as it is
/// meanwhile, and depths out of use: the system may move those at any time, so the figure before is asked for each heap.
/// Those of high priority are left alone; it ends where [`stop_filling`] asks for it.
fn lying_outside(host: &crate::host::Host, held: &[Held]) -> Vec<Held> {
    let mut outside = Vec::new();
    for h in held.iter().filter(|h| (h.priority as u32) < FILLED) {
        if STOP.load(Acquire) {
            break;
        }
        if lies_outside(host, h) {
            outside.push(*h);
        }
    }
    outside
}

fn lies_outside(host: &crate::host::Host, h: &Held) -> bool {
    let of = |priority| crate::texheap::prioritize(host, h.heap, D3D12_RESIDENCY_PRIORITY(priority));
    let own = || {
        of(h.priority);
    };
    lies(host, || of(D3D12_RESIDENCY_PRIORITY_MINIMUM.0), own)
}

/// As [`lying_outside`], of all heaps, by number, where `out` is what of each class lies there: those of `before` are asked
/// about first, and none any more once those found are all there is. (One that lies there takes 0.04 ms to tell, one on the card
/// half a millisecond, and there are 150 of them.) None while the card is filled: they are of other classes then; nor while
/// room is made: they are let go of then, all of them.
pub(crate) fn pools_outside(host: &crate::host::Host, out: crate::room::Outside, before: &HashSet<u64>) -> Option<HashSet<u64>> {
    let mut held = crate::texheap::held();
    held.sort_by_key(|h| !before.contains(&h.heap));
    let mut outside = HashSet::new();
    let ended = first_of(&held, [out.low, out.normal], |h| {
        let none_made = crate::room::none_made();
        let found = none_made.is_some() && !filling() && lies_outside(host, h);
        if found {
            outside.insert(h.heap);
        }
        (found, none_made.is_none() || filling())
    });
    (!ended).then_some(outside)
}

/// Asks `lies` about each of `held` until those that do are `left` bytes, of the low class and of the ordinary one. True: it
/// ended before, by the second answer.
fn first_of(held: &[Held], mut left: [u64; 2], mut lies: impl FnMut(&Held) -> (bool, bool)) -> bool {
    for h in held.iter().filter(|h| (h.priority as u32) < FILLED) {
        let left = &mut left[usize::from(h.priority as u32 >= D3D12_RESIDENCY_PRIORITY_NORMAL.0 as u32)];
        if *left == 0 {
            continue;
        }
        let (lies, ended) = lies(h);
        if ended {
            return true;
        }
        *left = left.saturating_sub(if lies { h.size } else { 0 });
    }
    false
}

/// As [`lying_outside`], of `heaps`, each of one texture and of the ordinary priority (`crate::texheap::own_holding`): the
/// addresses of those that do. All are asked about at once first: mostly none does.
pub(crate) fn own_outside(host: &crate::host::Host, heaps: &[ID3D12Heap]) -> HashSet<usize> {
    let of = |heaps: &[ID3D12Heap], class| heaps.iter().fold(true, |all, heap| crate::hostmem::set_class(host, heap, class) && all);
    let lie = |heaps: &[ID3D12Heap]| {
        let own = || {
            of(heaps, D3D12_RESIDENCY_PRIORITY_NORMAL);
        };
        lies(host, || of(heaps, D3D12_RESIDENCY_PRIORITY_MINIMUM), own)
    };
    if heaps.is_empty() || !lie(heaps) {
        return HashSet::new();
    }
    heaps.iter().filter(|heap| lie(std::slice::from_ref(heap))).map(|heap| heap.as_raw() as usize).collect()
}

/// Whether what `lowest` gives the lowest priority lies in the PC's memory; `own` gives it its own again.
fn lies(host: &crate::host::Host, lowest: impl FnOnce() -> bool, own: impl FnOnce()) -> bool {
    /// One asks at a time: what another gives that class for a moment would be the answer.
    static ASKS: Mutex<()> = Mutex::new(());
    /// So long is waited for the figure, and for it to be as before.
    const SHOWS: Duration = Duration::from_micros(500);
    const GONE: Duration = Duration::from_millis(5);
    let _one = ASKS.lock().unwrap_or_else(|e| e.into_inner());
    let figure = || crate::room::lowest_outside(host).unwrap_or(0);
    let until = |most: Duration, is: &dyn Fn(u64) -> bool| {
        let asked = Instant::now();
        loop {
            if is(figure()) {
                return true;
            }
            if asked.elapsed() >= most {
                return false;
            }
            std::hint::spin_loop();
        }
    };
    let before = figure();
    let lies = lowest() && until(SHOWS, &|now| now > before);
    own();
    if lies {
        until(GONE, &|now| now <= before);
    }
    lies
}

/// Of the heaps that lie outside those that come in, `room` bytes at most: the largest first, of like ones those that hold
/// most. The largest are those of the largest textures, which are only there while they are near and all over the screen.
/// (With the smallest first the 240 MB left outside, the large ones, cost 6 ms a frame more than the 136 the system had left
/// there by itself; of the small textures' heaps 48 MB more had cost 0.7.) Not `large`: the other way round, those of the
/// small textures ahead of all.
fn coming_in(mut outside: Vec<Held>, room: u64, large: bool) -> (HashSet<u64>, u64) {
    match large {
        true => outside.sort_by_key(|h| std::cmp::Reverse((h.size, h.taken))),
        false => outside.sort_by_key(|h| (std::cmp::Reverse(h.own as u32), h.size, std::cmp::Reverse(h.taken))),
    }
    let mut bytes = 0;
    let heaps = outside.iter().filter(|h| {
        let fits = bytes + h.size <= room;
        bytes += if fits { h.size } else { 0 };
        fits
    });
    (heaps.map(|h| h.heap).collect(), bytes)
}

/// When heaps that lie outside are of high priority for some seconds, to come back (module comment).
#[derive(Debug, Default)]
struct Fill {
    /// Looks in a row that found reason to.
    seen: u32,
    /// Looks since it began; none: it is not on.
    on: Option<u32>,
    /// What was to come in when it began, in bytes, the least that was still outside since, and the looks since then.
    from: u64,
    least: u64,
    still: u32,
    /// Looks to go before the next one, and those the next time after it waits.
    rest: u32,
    pause: u32,
    /// How many more may follow soon after one another: those after a change of the mode.
    again: u32,
}

impl Fill {
    /// This much outside is worth it, where this much of the card is free (`LARP_CARD_FILL_FREE_MB`, which says what is
    /// kept free too).
    const WORTH: u64 = 64 << 20;
    const FREE: u64 = Self::KEEPS + Self::WORTH;
    /// So much of the card is left free: the heaps want ranges of 4 to 16 MB, and the system clears others out of the way
    /// where it finds none. (170 to 280 MB were free after what had come in at once.) It ends with this much left.
    const KEEPS: u64 = 176 << 20;
    const LEFT: u64 = 64 << 20;
    /// A look at which this much less lies outside counts as one of progress; so many in a row without end it, but not
    /// before it has lasted so many (module comment). Where half has come in the most of it has been: so many then.
    const COMES: u64 = 8 << 20;
    const STILL: u32 = 6;
    const FIRST: u32 = 30;
    const BEEN: u32 = 2;
    /// Looks ([`EVERY`]) in a row that find reason to before it begins.
    const SEEN: u32 = 3;
    /// Looks ([`FILLS`]) it lasts at most.
    const LONGEST: u32 = 48;
    /// Looks between two, at least and at most: one and ten minutes. And between those after a change, two more at most.
    const LEAST: u32 = 20;
    const MOST: u32 = 200;
    const SOON: u32 = 3;
    const AGAIN: u32 = 2;

    /// One look: `outside` bytes lie in the PC's memory (while it is on, of what was to come in), `free` of the card's are
    /// free, and it begins where `least` are. Whether it is on until the next.
    fn step(&mut self, outside: u64, free: u64, least: u64) -> bool {
        if let Some(looks) = &mut self.on {
            *looks += 1;
            self.still += 1;
            if outside + Self::COMES <= self.least {
                (self.least, self.still) = (outside, 0);
            }
            let waits = match self.least <= self.from / 2 {
                true => self.still < Self::BEEN,
                false => *looks < Self::FIRST || (self.still < Self::STILL && *looks < Self::LONGEST),
            };
            if outside >= Self::COMES && free >= Self::LEFT.min(least / 2) && waits {
                return true;
            }
            let came = self.from.saturating_sub(outside);
            if self.again != 0 {
                (self.again, self.rest) = (self.again - 1, Self::SOON);
            } else {
                self.pause = if came >= Self::WORTH.max(self.from / 4) { Self::LEAST } else { (self.pause.max(Self::LEAST) * 2).min(Self::MOST) };
                self.rest = self.pause;
            }
            (self.on, self.seen) = (None, 0);
            return false;
        }
        self.seen = if outside >= Self::WORTH && free >= least { self.seen + 1 } else { 0 };
        self.rest = self.rest.saturating_sub(1);
        if self.rest != 0 || self.seen < Self::SEEN {
            return false;
        }
        (self.on, self.from, self.least, self.still) = (Some(0), outside, outside, 0);
        true
    }

    /// It began, and `bytes` are to come in.
    fn for_these(&mut self, bytes: u64) {
        (self.from, self.least) = (bytes, bytes);
    }

    /// The upscaler's mode was changed, or room was made ([`fill_soon`]): at the next look that finds reason to.
    fn soon(&mut self) {
        *self = Fill { seen: Self::SEEN - 1, again: Self::AGAIN, ..Fill::default() };
    }
}

/// The heaps read by every pixel, from one look to the next.
#[derive(Default)]
struct Read {
    look: u64,
    /// By heap, the last look that found it read.
    last: HashMap<u64, u64>,
}

impl Read {
    /// One look: `held` are the heaps there are, `wide` those that a program for every pixel read since the
    /// last look, `view` those the draws of the last frames read; those kept get the priority `stays` (none: none
    /// is kept), the others `rest` or their pool's, those of `fill` that of [`filled`]. The heaps whose priority
    /// changes, those that fall first.
    fn step(
        &mut self,
        held: &[Held],
        wide: &[u64],
        view: &[u64],
        stays: Option<D3D12_RESIDENCY_PRIORITY>,
        rest: Option<D3D12_RESIDENCY_PRIORITY>,
        fill: &HashSet<u64>,
    ) -> Vec<(u64, i32)> {
        self.look += 1;
        let look = self.look;
        for &heap in wide {
            self.last.insert(heap, look);
        }
        // (As if a program for every pixel had read them a while ago: they go sooner, and rise after those.)
        for &heap in view {
            let last = self.last.entry(heap).or_default();
            *last = (*last).max((look + VIEW_STAYS).saturating_sub(STAYS));
        }
        self.last.retain(|_, last| *last + STAYS >= look);
        let (mut falls, mut rises, mut kept) = (Vec::new(), Vec::new(), 0u64);
        for h in held {
            let stays = match self.last.contains_key(&h.heap) {
                true => stays.map_or(h.own, |p| p.0),
                false if fill.contains(&h.heap) => filled(h.own),
                false => rest.map_or(h.own, |p| p.0),
            };
            // (The high ones have the top bit set: they are compared as the system does.)
            match (stays as u32).cmp(&(h.priority as u32)) {
                std::cmp::Ordering::Equal if h.priority != h.own && !is_filled(h.priority) => kept += h.size,
                std::cmp::Ordering::Equal => {}
                std::cmp::Ordering::Greater => rises.push((h.heap, stays, h.size, h.priority, h.own)),
                std::cmp::Ordering::Less => falls.push((h.heap, stays)),
            }
        }
        // (Those read at this look before those only read lately.)
        rises.sort_by_key(|&(heap, ..)| std::cmp::Reverse(self.last.get(&heap).copied()));
        let mut raised = 0;
        for (heap, stays, size, now, own) in rises {
            if !is_filled(stays) {
                if raised == RAISED || kept + size > MOST {
                    // (One that waits for its turn is as high as the others meanwhile: it would be the first to go.)
                    let waits = if fill.contains(&heap) { filled(own) } else { own };
                    if waits != now {
                        falls.push((heap, waits));
                    }
                    continue;
                }
                raised += 1;
                kept += size;
            }
            falls.push((heap, stays));
        }
        falls
    }
}

/// Starts the looks, once, where the card is small (`crate::cardmem::tight_budget`) and the heaps have
/// priorities at all.
pub(crate) fn start() {
    static STARTED: std::sync::Once = std::sync::Once::new();
    STARTED.call_once(|| {
        if !crate::texheap::residency() || !crate::cardmem::tight_budget() {
            return;
        }
        if let Err(error) = std::thread::Builder::new().name("larp-heap-use".into()).spawn(looks) {
            tracing::warn!(%error, "heaps by use: no thread for the looks, every heap keeps its pool's priority");
        }
    });
}

/// What a [`Fill`] goes by now: the bytes outside, those of them that are of high priority, and the bytes of the card that
/// are free. `None`: the process may not fill it, while a change of the mode has room kept for it and behind another
/// program's window, to which the system gives the card then.
fn room_for_more(host: &crate::host::Host) -> Option<[u64; 3]> {
    if crate::room::changes().1 {
        return None;
    }
    let [_, budget] = crate::cardmem::usage()?;
    let [all, lies] = crate::room::card(host)?;
    let out = crate::room::outside(host)?;
    (budget >= all / 2).then_some([out.low + out.normal + out.high, out.high, all.saturating_sub(lies)])
}

/// The MB of `heaps` by pool, for the log: "medium 40, small 24".
fn pools_of<'a>(heaps: impl Iterator<Item = &'a Held>) -> String {
    let mut bytes = [0u64; 6];
    for h in heaps {
        bytes[usize::try_from(h.pool).unwrap_or(5).min(5)] += h.size;
    }
    let names = ["medium", "targets", "small", "large", "very large", "other"];
    let of = names.iter().zip(bytes).filter(|(_, bytes)| *bytes != 0).map(|(name, bytes)| format!("{name} {}", bytes >> 20));
    of.collect::<Vec<_>>().join(", ")
}

/// For the bench: whether each line of the log is followed by one about what lies outside (`LARP_HEAPS_OUTSIDE=1`).
fn outside_said() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_HEAPS_OUTSIDE").is_ok_and(|v| v.trim() == "1"))
}

/// Waits for `wait`, or until `told`. A parked thread wakes now and then by itself, on some starts several times a second:
/// what is counted in looks here is time (ten of them took 9 seconds where 30 were meant).
fn rest(wait: Duration, told: impl Fn() -> bool) {
    let until = Instant::now() + wait;
    loop {
        let left = until.saturating_duration_since(Instant::now());
        if left.is_zero() || told() {
            return;
        }
        std::thread::park_timeout(left);
    }
}

fn looks() {
    let _ = THREAD.set(std::thread::current());
    let mut read = Read::default();
    let mut fill = Fill::default();
    let (mut changes, mut changing) = crate::room::changes();
    let mut began: Option<(Instant, [u64; 3])> = None;
    // The heaps that are to come in while the card is filled; what lay outside then and what stays there, for the log.
    let mut coming = HashSet::new();
    let mut by_pool = [String::new(), String::new()];
    // Looks in a row that did not count, for what every frame needs lay outside; so many at most.
    const FIRST: u32 = 4;
    let mut waited = 0;
    let least = std::env::var("LARP_CARD_FILL_FREE_MB").ok().and_then(|v| v.trim().parse::<u64>().ok()).map_or(Fill::FREE, |mb| mb << 20);
    loop {
        // (Woken by [`stop_filling`] and [`fill_soon`].)
        let on = fill.on.is_some();
        rest(if on || changing { FILLS } else { EVERY }, || if on { STOP.load(Acquire) } else { !changing && SOON.load(Acquire) });
        let Some(host) = crate::host::host() else { continue };
        let was = fill.on.is_some();
        let now;
        (now, changing) = crate::room::changes();
        if changing && !was {
            continue;
        }
        // (One that comes while a fill is on is seen at the first look after it.)
        if !was && std::mem::replace(&mut changes, now) != now {
            fill.soon();
        }
        if !was && SOON.swap(false, Acquire) {
            fill.soon();
        }
        let may = FILL.on() && ON.on() && !TURNED.on() && crate::room::for_this_card() && !STOP.swap(false, Acquire);
        let figures = if may { room_for_more(host) } else { None };
        let [outside, needed, free] = figures.unwrap_or_default();
        // (What every frame needs comes back first: the system took 412 MB of textures of the same class ahead of two
        // targets of 17 MB, and a frame took 90 to 105 ms until it had. By itself such memory is back in 3 seconds.)
        // (Where it does not, room is made for it, and until it had its time the textures wait: they took that room, too, and
        // 64 MB of targets stayed outside for minutes.)
        let first = !was && needed >= Fill::COMES && (waited < FIRST || crate::room::high_first());
        waited = match needed >= Fill::COMES && !was {
            true => (waited + u32::from(first)).min(FIRST),
            false => 0,
        };
        let on = !first && fill.step(if was { needed } else { outside }, free, least);
        if on && was {
            continue;
        }
        if on {
            FILLING.store(true, Release);
            // (A change that began since the look above found nothing to end.)
            if crate::room::changes().1 {
                FILLING.store(false, Release);
                (fill, changing) = (Fill::default(), true);
                continue;
            }
            let bytes;
            let lies = lying_outside(host, &crate::texheap::held());
            let keeps = least.saturating_sub(Fill::WORTH);
            (coming, bytes) = coming_in(lies.clone(), free.saturating_sub(keeps), LARGE.on());
            by_pool = [pools_of(lies.iter()), pools_of(lies.iter().filter(|h| !coming.contains(&h.heap)))];
            fill.for_these(bytes);
            began = Some((Instant::now(), [outside, free, bytes]));
        } else if let Some((at, [outside_before, free_before, coming_in])) = began.take() {
            coming.clear();
            tracing::info!(
                outside_mb = outside >> 20,
                outside_before_mb = outside_before >> 20,
                of_high_priority_mb = needed >> 20,
                coming_in_mb = coming_in >> 20,
                lay_outside = %by_pool[0],
                stay_outside = %by_pool[1],
                free_mb = free >> 20,
                free_before_mb = free_before >> 20,
                ms = at.elapsed().as_millis() as u64,
                stopped = figures.is_none(),
                "heaps by use: the card filled again: textures' heaps that lay outside were of the high class for a moment"
            );
        }
        let said = read.look % SAID_EVERY == 1;
        let in_view = IN_VIEW.on();
        // By heap, the textures read and whether by a program for every pixel.
        let mut found: HashMap<u64, bool> = HashMap::new();
        let (mut textures, mut wide_textures) = (0u32, 0u32);
        crate::descriptor::stage::each_texture(|texture, wide| {
            textures += 1;
            wide_textures += u32::from(wide);
            if (wide || in_view || said)
                && let Some(heap) = crate::texheap::heap_of(texture)
            {
                *found.entry(heap).or_default() |= wide;
            }
        });
        let held = crate::texheap::held();
        let wide: Vec<u64> = found.iter().filter(|(_, wide)| **wide).map(|(heap, _)| *heap).collect();
        let view: Vec<u64> = found.iter().filter(|(_, wide)| in_view && !**wide).map(|(heap, _)| *heap).collect();
        let turned = TURNED.on();
        let stays = ON.on().then_some(if turned { D3D12_RESIDENCY_PRIORITY_MINIMUM } else { D3D12_RESIDENCY_PRIORITY_HIGH });
        let rest = (ON.on() && turned).then_some(D3D12_RESIDENCY_PRIORITY_HIGH);
        let mut refused = 0;
        for (heap, priority) in read.step(&held, &wide, &view, stays, rest, &coming) {
            refused += u32::from(!crate::texheap::prioritize(host, heap, D3D12_RESIDENCY_PRIORITY(priority)));
        }
        if !on {
            FILLING.store(false, Release);
        }
        if said {
            let mb = |of: &dyn Fn(&&Held) -> bool| held.iter().filter(of).map(|h| h.size).sum::<u64>() >> 20;
            tracing::info!(
                heaps = held.len(),
                heaps_mb = mb(&|_| true),
                small_mb = mb(&|h| h.pool == 2),
                read_mb = mb(&|h| found.contains_key(&h.heap)),
                wide_mb = mb(&|h| read.last.contains_key(&h.heap)),
                kept_mb = mb(&|h| h.priority != h.own),
                textures,
                wide_textures,
                refused,
                "heaps by use: of the streamed textures' heaps on the card, those the last frames read, those a program for \
                 every pixel read lately, and those kept on the card for it"
            );
        }
        if said && !on && outside_said() {
            let lies = lying_outside(host, &held);
            let seen: Vec<&Held> = lies.iter().filter(|h| found.contains_key(&h.heap)).collect();
            let [holds, drawn, road] = crate::pictures::drawn_in(lies.iter().map(|h| h.heap));
            tracing::info!(
                outside_mb = lies.iter().map(|h| h.size).sum::<u64>() >> 20,
                holds_mb = holds >> 20,
                drawn_mb = drawn >> 20,
                road_mb = road >> 20,
                read_mb = seen.iter().map(|h| h.size).sum::<u64>() >> 20,
                pools = %pools_of(lies.iter()),
                read_pools = %pools_of(seen.into_iter()),
                "heaps by use: the streamed textures' heaps of low priority in the PC's memory; the textures in them, those of \
                 these that were drawn with lately, and by the road (picked by number); the heaps the last frames read by views"
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LOW: i32 = 0x5000_0000;
    const HIGH: Option<D3D12_RESIDENCY_PRIORITY> = Some(D3D12_RESIDENCY_PRIORITY_HIGH);

    fn heaps(n: u64) -> Vec<Held> {
        (1..=n).map(|heap| Held { heap, taken: 4 << 20, size: 8 << 20, pool: 0, priority: LOW, own: LOW, closed: 0 }).collect()
    }

    /// The step's changes, done to `held`.
    fn step(read: &mut Read, held: &mut [Held], wide: &[u64], stays: Option<D3D12_RESIDENCY_PRIORITY>) -> usize {
        step_with(read, held, wide, &[], stays)
    }

    fn step_with(read: &mut Read, held: &mut [Held], wide: &[u64], view: &[u64], stays: Option<D3D12_RESIDENCY_PRIORITY>) -> usize {
        let changes = read.step(held, wide, view, stays, None, &HashSet::new());
        for (heap, priority) in &changes {
            held.iter_mut().find(|h| h.heap == *heap).expect("a heap there is").priority = *priority;
        }
        changes.len()
    }

    fn kept(held: &[Held]) -> Vec<u64> {
        held.iter().filter(|h| h.priority == D3D12_RESIDENCY_PRIORITY_HIGH.0).map(|h| h.heap).collect()
    }

    #[test]
    fn a_rest_lasts_its_time_unless_it_is_told_to_end() {
        // (Every park ends at once.)
        let me = std::thread::current();
        let done = std::sync::Arc::new(AtomicBool::new(false));
        let waker = std::thread::spawn({
            let done = done.clone();
            move || {
                while !done.load(Acquire) {
                    me.unpark();
                    std::thread::yield_now();
                }
            }
        });
        let begun = Instant::now();
        rest(Duration::from_millis(30), || false);
        assert!(begun.elapsed() >= Duration::from_millis(30));
        done.store(true, Release);
        waker.join().expect("the waker ends");
        rest(Duration::from_secs(3600), || true);
    }

    #[test]
    fn heaps_every_pixel_reads_rise_a_few_at_a_time_and_stay() {
        let (mut read, mut held) = (Read::default(), heaps(20));
        assert_eq!(step(&mut read, &mut held, &[1, 2, 3, 4, 5, 6], HIGH), RAISED);
        assert_eq!(step(&mut read, &mut held, &[], HIGH), 2, "found at the look before, still to rise");
        assert_eq!(kept(&held), [1, 2, 3, 4, 5, 6]);
        for _ in 0..STAYS - 1 {
            assert_eq!(step(&mut read, &mut held, &[3], HIGH), 0);
        }
        assert_eq!(step(&mut read, &mut held, &[], HIGH), 5, "all but the one read since");
        assert_eq!(kept(&held), [3]);
        // The switch off: none is kept.
        assert_eq!(step(&mut read, &mut held, &[3], None), 1);
        assert_eq!(kept(&held), []);
    }

    #[test]
    fn heaps_in_view_rise_after_those_and_go_sooner() {
        let (mut read, mut held) = (Read::default(), heaps(20));
        assert_eq!(step_with(&mut read, &mut held, &[1, 2, 3], &[4, 5, 6], HIGH), RAISED);
        assert!([1, 2, 3].iter().all(|heap| kept(&held).contains(heap)));
        assert_eq!(step_with(&mut read, &mut held, &[1, 2, 3], &[4, 5, 6], HIGH), 2);
        assert_eq!(kept(&held), [1, 2, 3, 4, 5, 6]);
        for _ in 0..=STAYS {
            step(&mut read, &mut held, &[1], HIGH);
        }
        assert_eq!(kept(&held), [1], "nothing read the others since");
        // (No sooner than after so many looks do they go sooner.) Half a minute for one, three for the other.
        step_with(&mut read, &mut held, &[1, 2], &[2, 7], HIGH);
        for _ in 0..VIEW_STAYS {
            step(&mut read, &mut held, &[1], HIGH);
            assert_eq!(kept(&held), [1, 2, 7]);
        }
        step(&mut read, &mut held, &[1], HIGH);
        assert_eq!(kept(&held), [1, 2]);
    }

    #[test]
    fn no_more_is_kept_than_the_most() {
        let (mut read, mut held) = (Read::default(), heaps(100));
        let all: Vec<u64> = (1..=100).collect();
        for _ in 0..40 {
            step(&mut read, &mut held, &all, HIGH);
        }
        assert_eq!(kept(&held).len() as u64, MOST / (8 << 20));
    }

    #[test]
    fn the_card_is_filled_for_a_moment_where_it_has_room() {
        const MB: u64 = 1 << 20;
        let mut fill = Fill::default();
        let step = |fill: &mut Fill, outside: u64, free: u64| fill.step(outside * MB, free * MB, Fill::FREE);
        // A moment's shortage, a card with little room: nothing.
        assert!(!step(&mut fill, 300, 300) && !step(&mut fill, 300, 300) && !step(&mut fill, 0, 300));
        assert!((0..50).all(|_| !step(&mut fill, 300, 230)));
        // Three looks in a row: on until it is in, or the card has no more room.
        assert!(!step(&mut fill, 300, 300) && !step(&mut fill, 300, 300) && step(&mut fill, 300, 300));
        assert!(step(&mut fill, 180, 180));
        assert!(!step(&mut fill, 160, 20), "no more room");
        // It helped: again after a minute. It waits fifteen seconds for what is outside to come in.
        let next = (1..).find(|_| step(&mut fill, 90, 300)).expect("again");
        assert_eq!(next, Fill::LEAST);
        assert!((1..Fill::FIRST).all(|_| step(&mut fill, 90, 300)) && !step(&mut fill, 90, 300));
        // It did not: twice as long.
        let next = (1..).find(|_| step(&mut fill, 90, 300)).expect("again");
        assert_eq!(next, 2 * Fill::LEAST);
        // A little comes at once: the most of it is waited for all the same, and three seconds for the rest.
        assert!((1..Fill::FIRST).all(|_| step(&mut fill, 80, 290)) && step(&mut fill, 70, 280));
        assert!((1..Fill::STILL).all(|_| step(&mut fill, 70, 280)) && !step(&mut fill, 70, 280));
        // The most of it came in at once: the rest is not waited for.
        fill.soon();
        assert!((1..=Fill::SOON).any(|_| step(&mut fill, 300, 400)));
        fill.for_these(200 * MB);
        assert!((0..20).all(|_| step(&mut fill, 200, 400)) && step(&mut fill, 40, 240) && step(&mut fill, 40, 240));
        assert!(!step(&mut fill, 40, 240));
        // After a change of the mode at once, and twice more soon after where not all came in.
        fill.soon();
        for _ in 0..=Fill::AGAIN {
            assert!((1..=Fill::SOON).any(|_| step(&mut fill, 90, 300)));
            assert!((1..Fill::FIRST).all(|_| step(&mut fill, 90, 300)) && !step(&mut fill, 90, 300));
        }
        assert!((1..2 * Fill::LEAST).all(|_| !step(&mut fill, 90, 300)) && step(&mut fill, 90, 300));
    }

    #[test]
    fn all_heaps_rise_for_a_moment_and_fall_back() {
        let (mut read, held) = (Read::default(), heaps(100));
        let mut held = held;
        step(&mut read, &mut held, &[1, 2], HIGH);
        let all: HashSet<u64> = held.iter().map(|h| h.heap).collect();
        let rises = read.step(&held, &[], &[], HIGH, None, &all);
        assert_eq!(rises.len(), 98, "all the others at once, past the most that is kept");
        // Only those that are to come in.
        assert_eq!(read.step(&held, &[], &[], HIGH, None, &HashSet::from([1, 50, 60])).len(), 2);
        assert!(rises.iter().all(|r| is_filled(r.1)), "and below what else is of high priority");
        // Of two pools the one that goes last by itself does so then too.
        assert!(is_filled(filled(LOW)) && is_filled(filled(0x6000_0000)) && filled(LOW) < filled(0x6000_0000));
        assert!(!is_filled(LOW) && !is_filled(D3D12_RESIDENCY_PRIORITY_HIGH.0));
        for (heap, priority) in rises {
            held.iter_mut().find(|h| h.heap == heap).expect("a heap there is").priority = priority;
        }
        // Of ten read by every pixel four rise at a look: the others are as high as the rest meanwhile, and wait at their
        // pool's when it is over.
        let (mut read, mut held) = (Read::default(), heaps(20));
        let wide: Vec<u64> = (1..=10).collect();
        let at = |held: &[Held], of: &dyn Fn(i32) -> bool| held.iter().filter(|h| of(h.priority)).count();
        for (heap, priority) in read.step(&held, &wide, &[], HIGH, None, &all) {
            held.iter_mut().find(|h| h.heap == heap).expect("a heap there is").priority = priority;
        }
        assert_eq!((kept(&held).len(), at(&held, &is_filled), at(&held, &|p| p == LOW)), (4, 16, 0));
        step(&mut read, &mut held, &wide, HIGH);
        assert_eq!((kept(&held).len(), at(&held, &is_filled), at(&held, &|p| p == LOW)), (8, 0, 12));
        let (mut read, mut held) = (Read::default(), heaps(100));
        step(&mut read, &mut held, &[1, 2], HIGH);
        for (heap, priority) in read.step(&held, &[], &[], HIGH, None, &all) {
            held.iter_mut().find(|h| h.heap == heap).expect("a heap there is").priority = priority;
        }
        assert_eq!(step(&mut read, &mut held, &[], HIGH), 98);
        assert_eq!(kept(&held), [1, 2]);
    }

    #[test]
    fn no_more_heaps_are_asked_about_than_it_takes() {
        const NORMAL: i32 = 0x7800_0000;
        let mut held = heaps(6);
        held[2].priority = NORMAL;
        held[5].priority = D3D12_RESIDENCY_PRIORITY_HIGH.0;
        let asked = |left: [u64; 2], lie: &[u64]| {
            let mut asked = Vec::new();
            let ended = first_of(&held, left.map(|mb| mb << 20), |h| {
                asked.push(h.heap);
                (lie.contains(&h.heap), false)
            });
            assert!(!ended);
            asked
        };
        assert_eq!(asked([0, 0], &[]), []);
        assert_eq!(asked([16, 0], &[1, 2, 4]), [1, 2], "the two are all of that class");
        assert_eq!(asked([16, 8], &[1, 3, 4]), [1, 2, 3, 4]);
        assert_eq!(asked([24, 0], &[4]), [1, 2, 4, 5], "others of that class are no textures' heaps");
        assert!(first_of(&held, [1, 1], |_| (false, true)));
    }

    #[test]
    fn what_comes_in_finds_room() {
        let held = |heap, size: u64, taken: u64, own| Held { heap, taken: taken << 20, size: size << 20, pool: 0, priority: own, own, closed: 0 };
        const NORMAL: i32 = 0x7800_0000;
        let outside = vec![held(1, 16, 16, LOW), held(2, 8, 3, LOW), held(3, 8, 7, LOW), held(4, 4, 1, NORMAL), held(5, 4, 4, NORMAL)];
        let comes = |room: u64| {
            let (heaps, bytes) = coming_in(outside.clone(), room << 20, false);
            let mut heaps: Vec<u64> = heaps.into_iter().collect();
            heaps.sort_unstable();
            (heaps, bytes >> 20)
        };
        assert_eq!(comes(0), (vec![], 0));
        assert_eq!(comes(4), (vec![5], 4));
        assert_eq!(comes(17), (vec![3, 4, 5], 16));
        assert_eq!(comes(39), (vec![2, 3, 4, 5], 24), "no part of one");
        assert_eq!(comes(400), (vec![1, 2, 3, 4, 5], 40));
        let largest = |room: u64| {
            let (heaps, bytes) = coming_in(outside.clone(), room << 20, true);
            let mut heaps: Vec<u64> = heaps.into_iter().collect();
            heaps.sort_unstable();
            (heaps, bytes >> 20)
        };
        assert_eq!(largest(4), (vec![5], 4));
        assert_eq!(largest(17), (vec![1], 16));
        assert_eq!(largest(39), (vec![1, 2, 3, 5], 36));
        assert_eq!(largest(400), (vec![1, 2, 3, 4, 5], 40));
        assert_eq!(pools_of(outside.iter()), "medium 40");
    }

    #[test]
    fn a_heap_made_again_at_the_address_of_one_gone_has_its_own_priority_told() {
        let (mut read, mut held) = (Read::default(), heaps(3));
        step(&mut read, &mut held, &[2], HIGH);
        // Gone and made again: at its pool's priority, and raised as if it were the one before for a while.
        held[1].priority = LOW;
        assert_eq!(step(&mut read, &mut held, &[], HIGH), 1);
        // One that kept the priority of its last use while it was empty falls when nothing reads it.
        held[2].priority = D3D12_RESIDENCY_PRIORITY_HIGH.0;
        assert_eq!(step(&mut read, &mut held, &[2], HIGH), 1);
        assert_eq!(kept(&held), [2]);
    }
}
