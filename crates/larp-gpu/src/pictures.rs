//! TENSOR: what the picture is drawn with lies on the card, the road's textures first.
//!
//! Nearly all of the title's materials pick their textures by number: the row of an instance buffer a draw is of holds the
//! slots of the view heap where they stand ([`note`]). No table of views names them, so the looks at what the last frames
//! read ([`crate::heapuse`]) never see them. On a card short of memory 70 to 450 MB of the streamed textures' heaps lie in
//! the PC's memory, and what is drawn with a texture there waits for the bus at every pixel. The road reads colour and relief
//! of four layers: at six places of a long drive on a GTX 1650 its ten to sixteen draws took 9.5, 2.7, 12.1, 1.4, 3.5 and
//! 1.9 ms of a frame, and take 1 to 1.6 where they have them on the card. Whole heaps brought back, whichever found room,
//! changed none of the six: they were not the road's.
//!
//! So the draws tell which textures they name, the road's each and of the others one in [`SEEN`]. The system says how much
//! lies outside; when that has changed, it is asked which heaps do ([`crate::heapuse::pools_outside`]). Nothing more is
//! placed in those ([`crate::texheap::close`]), and of what lies in them the textures the draws name are moved, each into a
//! heap of its own size on the card ([`look`]; `crate::mips` moves them as it moves those of the heaps it empties). One of
//! 1 to 6 MB finds a place where a heap of 8 or 16 does not: with 270 MB free, all of it in small pieces, there was room for
//! 48 MB of heaps of 8 and for 100 MB of heaps of 2. Such a heap has the ordinary priority; the streamed textures' have the
//! lowest, and it is those the system takes off the card. One that lands in the PC's memory all the same is given up at
//! once, and one that came to lie there is replaced ([`CHECKED`]). After twenty minutes of driving on a GTX 1650 a
//! frame took 2.1, 0.9, -0.3 and 5.1 ms less at four stops with it, 1.2, 0.3, 0 and 3.2 of them the road's; the same
//! four streets, driven twice with it and twice without, took 2.7 ms less, give or take 1.5.
//!
//! They stay while the picture is drawn with them; those not named for [`LEFT`] go back among the rest.
//! On a card of less than 5 GB, the kind it was measured on, that is so for every texture a draw names ([`all`]), on others
//! for the road's alone: `LARP_DRAWN_KEPT=0` and `=1` say it for any card. `LARP_ROAD_KEPT=0` with it moves none, and those
//! moved go back. `LARP_OUTSIDE_CLOSED=0`: the heaps that lie outside take what comes like any.
//!
//! **Room for them.** The card is full but for 80 to 250 MB, and three quarters of the streamed textures on it are drawn with
//! by nothing: they stand behind the camera or in the next street. With `LARP_UNDRAWN_OFF=1` the heaps that hold least of
//! what is drawn with are emptied where room is wanted: what no draw names goes into the PC's memory, of which the system
//! would have put as much there whatever it is for, and what one does into a heap of its own. Named again it comes back
//! like any that lies outside.

use std::cell::Cell;
use std::collections::{HashMap, HashSet};
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::ID3D12Resource;

use crate::live::Live;
use crate::texheap::{MoveTo, OWN_HEAP};

static ROAD: Live = Live::new("LARP_ROAD_KEPT", true);
static ALL: Live = Live::new("LARP_DRAWN_KEPT", true);
static OFF: Live = Live::new("LARP_UNDRAWN_OFF", false);
/// Whether nothing more is placed in the heaps that lie outside.
static CLOSED: Live = Live::new("LARP_OUTSIDE_CLOSED", true);

/// The three switches, in this order.
type On = [bool; 3];

/// Whether every texture a draw names is kept on the card, not the road's alone.
fn all() -> bool {
    static ASKED: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    ALL.on() && (crate::room::for_this_card() || *ASKED.get_or_init(|| std::env::var_os("LARP_DRAWN_KEPT").is_some()))
}

fn on() -> On {
    // (On a card with more memory the rules it goes by were not measured, and one that has none of its own gains nothing.)
    let off = OFF.on() && crate::room::for_this_card();
    // (What goes off the card has to come back once it is drawn with, whoever draws with it: nobody else brings it.)
    [ROAD.on(), all() || off, off]
}

/// Of a program's user data the word with the title's table of instance buffers and the one with the first byte of the
/// draw's row; the buffer's entry in that table; and how much of a row is looked through (the road's pictures are in its
/// first 64 bytes, among numbers of other kinds).
pub(crate) const TABLE: u32 = 8;
pub(crate) const ROW: u32 = 14;
pub(crate) const ROWS: u32 = 86;
const LOOKED_THROUGH: usize = 72;

/// Of the draws that are not the road's one in so many tells what it names: every one of a scene that stays in a few seconds.
const SEEN: u32 = 64;

/// The most bytes with heaps of their own, the road's and all; what stays free on the card for the rest; the least worth a
/// walk.
const MOST: u64 = 160 << 20;
const MOST_OF_ALL: u64 = 512 << 20;
const FREE: u64 = 48 << 20;
const WORTH: u64 = 1 << 20;
/// Smaller ones share their heaps with others: they are many, and mostly on 4 KiB, whose heaps leave the card last.
const LEAST: u64 = 128 << 10;
/// Moved into heaps of their own at one look, and the time between two.
const A_LOOK: u64 = 24 << 20;
const EVERY: Duration = Duration::from_secs(1);
/// The system is asked which heaps lie outside when that has become more or less, not more often than so; and once in a
/// while all the same: one may have come while another went.
const ASKED: Duration = Duration::from_secs(3);
const ASKED_ANYWAY: Duration = Duration::from_secs(60);
/// A texture not named for so long is not brought in any more; so long it keeps the heap of its own; and one that could not
/// be moved is asked for again after so long.
const FORGOTTEN: Duration = Duration::from_secs(20);
const LEFT: Duration = Duration::from_secs(60);
const AGAIN: Duration = Duration::from_secs(5);
/// So often those that have a heap of their own are looked after: whether it still lies on the card.
const CHECKED: Duration = Duration::from_secs(10);
/// The most addresses noted. (A look leaves out the old ones; where nobody looks they would only grow.)
const NOTED: usize = 16384;

/// With `LARP_UNDRAWN_OFF`: what is to be free on the card besides what the drawn ones outside want; the most bytes of heaps
/// in the PC's memory for it, and what it leaves of that memory; the heaps emptied at a look; and how long a texture has to
/// have been shown to count as drawn with by nothing: one that comes in is drawn with once its levels are there, and of one a
/// single draw a frame names that draw tells once in [`SEEN`].
const AIM: u64 = 128 << 20;
const IN_PC: u64 = 384 << 20;
const PC_KEEPS: u64 = 640 << 20;
const EMPTIED: usize = 4;
const YOUNG: Duration = LEFT;

/// What is known of a texture a draw named.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum State {
    /// Not looked for yet, or found and not come to.
    New,
    /// It has a heap of its own.
    Own,
    /// It needs none, or could not be moved then: its heap lies on the card, no handle shows it, one waits for a change, or
    /// there was no place.
    Stays(Instant),
}

#[derive(Debug, Clone, Copy)]
struct Named {
    last: Instant,
    draws: u32,
    /// The last time a draw of the road's named it.
    road: Option<Instant>,
    state: State,
}

impl Named {
    /// Whether it was named in the last `time`.
    fn within(&self, now: Instant, time: Duration) -> bool {
        now.saturating_duration_since(self.last) < time
    }

    fn of_road(&self, now: Instant) -> bool {
        self.road.is_some_and(|at| now.saturating_duration_since(at) < LEFT)
    }

    /// Whether what it is named by is given a heap of its own.
    fn kept(&self, now: Instant, [road, all, _]: On) -> bool {
        all || road && self.of_road(now)
    }
}

#[derive(Default)]
struct Notes {
    /// By texture: its address, which may be another's by now. It is only ever compared with those the handles show.
    named: HashMap<usize, Named>,
    /// The pools' heaps that lay in the PC's memory when the system was last asked, by number; when that was, and how much
    /// lay outside then.
    lying: HashSet<u64>,
    asked: Option<(Instant, u64)>,
    /// When those not named any more may go back next.
    back: Option<Instant>,
    /// When those with a heap of their own were last looked after ([`CHECKED`]).
    checked: Option<Instant>,
    /// `LARP_UNDRAWN_OFF`: since when every draw that tells is noted, since when each texture is shown, as far as the walks
    /// saw it, and the heaps to empty at the next look.
    whole: Option<Instant>,
    shown: HashMap<usize, Instant>,
    empty: Vec<u64>,
    /// Of what lies outside and is drawn with the bytes the last look found no room for.
    short: u64,
    /// Since the last line of the log: the draws that told, of the road's and of others; those whose row could not be read;
    /// and the slots named that show nothing.
    road: u64,
    others: u64,
    unread: u64,
    nothing: u64,
}

static NOTES: Mutex<Option<Notes>> = Mutex::new(None);

fn with<R>(f: impl FnOnce(&mut Notes) -> R) -> R {
    f(NOTES.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default())
}

/// For the bench: how much of what the heaps hold is drawn with, in the log (`LARP_HEAPS_OUTSIDE=1`).
fn told() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_HEAPS_OUTSIDE").is_ok_and(|v| v.trim() == "1"))
}

/// Whether a draw, the road's or another, is to tell what it names.
pub(crate) fn wanted(road: bool) -> bool {
    thread_local!(static DRAWS: Cell<u32> = const { Cell::new(0) });
    // (Of what goes off the card it has to be known that nothing is drawn with it.)
    if !(road && ROAD.on() || all() || OFF.on() || told()) {
        return false;
    }
    let turn = road || {
        let n = DRAWS.get().wrapping_add(1);
        DRAWS.set(n);
        // (Spread by a hash: a frame's draws may be as many as the last one's, and it would be the same ones each time. By one
        // multiplication alone they are nearly so for one count of draws in 25: with 2,255 a frame five draws of six told
        // nothing for a minute.)
        let mixed = (n ^ n >> 16).wrapping_mul(0x045d_9f3b);
        let mixed = (mixed ^ mixed >> 16).wrapping_mul(0x045d_9f3b);
        (mixed ^ mixed >> 16) < u32::MAX / SEEN
    };
    turn && crate::texheap::residency() && crate::cardmem::tight_budget()
}

/// The slot of the view heap a word of a row names, where it may be one: the programs take its low 27 bits. (Slot 0 is what
/// every empty word says; of the numbers that are no slots nearly all are far past the heap's end.)
fn slot(word: u32) -> Option<u32> {
    let slot = word & 0x07ff_ffff;
    (slot != 0).then_some(slot)
}

/// How much of the row at byte `row` of a buffer of `len` bytes is looked through.
fn looked_through(row: u32, len: u64) -> usize {
    (len.saturating_sub(row.into()).min(LOOKED_THROUGH as u64) & !3) as usize
}

/// A draw: `table` is the title's table of instance buffers in its view heap `title`, `row` the first byte of the draw's row,
/// `heap` that heap as the program picks from it; `who`: its pixel program.
pub(crate) fn note(
    title: &crate::descriptor::Heap,
    heap: &crate::descriptor::host::HostHeap,
    table: u64,
    row: u32,
    road: bool,
    who: &str,
) {
    let mut bytes = [0u8; LOOKED_THROUGH];
    let entry = table + u64::from(ROWS) * 32;
    let read = (title.index(table).is_some() && entry < title.end())
        .then(|| crate::descriptor::view(entry))
        .flatten()
        .and_then(|view| crate::descriptor::host::buffer_range(&view))
        .map(|(address, len)| (address, looked_through(row, len)))
        .filter(|&(address, n)| n != 0 && crate::host::read_title((address + u64::from(row)) as *const u8, &mut bytes[..n]));
    let mut textures = [0usize; LOOKED_THROUGH / 4];
    let (mut n, mut nothing) = (0, 0);
    for word in bytes[..read.map_or(0, |(_, n)| n)].chunks_exact(4) {
        let Some(slot) = slot(u32::from_le_bytes([word[0], word[1], word[2], word[3]])) else { continue };
        match heap.shown(slot) {
            Some(Some(texture)) => {
                textures[n] = texture;
                n += 1;
            }
            Some(None) => nothing += 1,
            None => {}
        }
    }
    if read.is_none() && told() {
        *UNREAD.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_default().entry(who.to_owned()).or_default() += 1;
    }
    // (Who looks holds the notes for a millisecond, and may be stopped with them: a draw does not wait to tell. It tells again.)
    let mut notes = match NOTES.try_lock() {
        Ok(notes) => notes,
        Err(std::sync::TryLockError::Poisoned(notes)) => notes.into_inner(),
        Err(std::sync::TryLockError::WouldBlock) => return,
    };
    let notes = notes.get_or_insert_default();
    *(if road { &mut notes.road } else { &mut notes.others }) += 1;
    notes.unread += u64::from(read.is_none());
    notes.nothing += nothing;
    notes.name(&textures[..n], road, Instant::now());
}

/// For the bench: the draws whose row could not be read since the last line of the log, by pixel program.
static UNREAD: Mutex<Option<HashMap<String, u32>>> = Mutex::new(None);

/// A texture shown, as the walk meets it.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Met {
    /// Its address.
    pub(crate) texture: usize,
    /// Its heap, by number ([`OWN_HEAP`]: one of its own), and the address of that.
    pub(crate) heap: u64,
    pub(crate) own: Option<usize>,
    pub(crate) bytes: u64,
}

/// What the worker that moves textures is to do now.
#[derive(Debug)]
pub(crate) struct Wish {
    /// [`MoveTo::Back`]: those that have a heap of their own and are not among `textures` go back; nothing else moves.
    back: bool,
    /// The most bytes that may go into heaps of their own.
    pub(crate) most: u64,
    /// Those drawn with: whether the road names it, and how many draws did.
    textures: HashMap<usize, (bool, u32)>,
    /// The pools' heaps in the PC's memory: those of the card's that lie there, and those made there.
    lying: HashSet<u64>,
    made_there: HashSet<u64>,
    /// The heaps of one texture that lie outside the card, by address: theirs get another.
    outside: HashSet<usize>,
    off: Option<Off>,
}

/// With `LARP_UNDRAWN_OFF`: what goes off the card.
#[derive(Debug, Default)]
struct Off {
    /// The heaps to empty, in this order.
    heaps: Vec<u64>,
    /// The most bytes that may go into the PC's memory.
    most: u64,
    /// Named in the last [`LEFT`], of which nothing was missed.
    drawn: HashSet<usize>,
    whole: bool,
    /// Since when each texture is shown.
    shown: HashMap<usize, Instant>,
    now: Option<Instant>,
}

impl Off {
    /// Whether the texture is drawn with by nothing, as far as is known.
    fn idle(&self, texture: usize) -> bool {
        self.whole
            && !self.drawn.contains(&texture)
            && self.shown.get(&texture).zip(self.now).is_some_and(|(&at, now)| now.saturating_duration_since(at) >= YOUNG)
    }
}

/// The ranks of what gives room, behind all others ([`Wish::rank`]).
const ROOM_RANK: usize = 1 << 48;

impl Wish {
    pub(crate) fn goes_back(&self) -> bool {
        self.back
    }

    /// The most bytes that may go into the PC's memory.
    pub(crate) fn most_off(&self) -> u64 {
        self.off.as_ref().map_or(0, |off| off.most)
    }

    /// The heaps to empty: what is kept there and shown by nothing goes, too.
    pub(crate) fn empties(&self, heap: u64) -> bool {
        self.off.as_ref().is_some_and(|off| off.heaps.contains(&heap)) || self.back && self.made_there.contains(&heap)
    }

    /// Whether it lies outside the card and is drawn with.
    pub(crate) fn wants_in(&self, met: &Met) -> bool {
        let lies = met.own.map_or_else(|| self.lying.contains(&met.heap) || self.made_there.contains(&met.heap), |h| self.outside.contains(&h));
        !self.back && lies && (met.own.is_some() || self.textures.contains_key(&met.texture))
    }

    /// Where the texture goes, if it is to move.
    pub(crate) fn goes(&self, met: &Met) -> Option<MoveTo> {
        if self.back && self.made_there.contains(&met.heap) {
            return Some(MoveTo::Card);
        }
        if self.back {
            return (met.own.is_some() && !self.textures.contains_key(&met.texture)).then_some(MoveTo::Back);
        }
        // (One with a heap of its own that is drawn with no more gives all of that at once.)
        if met.own.is_some() && self.off.as_ref().is_some_and(|off| off.most != 0 && off.idle(met.texture)) {
            return Some(MoveTo::Pc);
        }
        let large = met.own.is_some() || met.bytes > LEAST;
        if self.wants_in(met) {
            // (A small one goes into another heap of its size on the card.)
            return Some(match large {
                true => MoveTo::Own,
                false if self.made_there.contains(&met.heap) => MoveTo::Card,
                false => MoveTo::Fuller,
            });
        }
        let off = self.off.as_ref().filter(|off| met.own.is_none() && off.heaps.contains(&met.heap))?;
        Some(match off.idle(met.texture) {
            true => MoveTo::Pc,
            false if large => MoveTo::Own,
            false => MoveTo::Fuller,
        })
    }

    /// The place of the texture in the order they go in: the road's first, then what most draws name and is large (what is
    /// large is near, and all over the screen), and then the heaps to empty, one after another. None: it stays.
    pub(crate) fn rank(&self, met: &Met) -> Option<usize> {
        let to = self.goes(met)?;
        if self.back || to == MoveTo::Pc || !self.wants_in(met) {
            let heaps = self.off.as_ref().map(|off| &off.heaps);
            return Some(ROOM_RANK + heaps.and_then(|heaps| heaps.iter().position(|&heap| heap == met.heap)).unwrap_or(0));
        }
        let (road, draws) = self.textures.get(&met.texture).copied().unwrap_or_default();
        let worth = draws.clamp(1, 1 << 12) as usize * (met.bytes >> 16).clamp(1, 1 << 12) as usize;
        Some((if road || met.own.is_some() { ROOM_RANK / 2 } else { ROOM_RANK }) - 1 - worth)
    }
}

/// What the walk saw.
#[derive(Debug, Default)]
pub(crate) struct Walked {
    /// Those with a heap of their own.
    own: HashSet<usize>,
    /// With `LARP_UNDRAWN_OFF` every texture shown, and by heap the bytes of those in it and of those that are not idle.
    all: HashSet<usize>,
    heaps: HashMap<u64, [u64; 2]>,
}

impl Walked {
    pub(crate) fn meets(&mut self, wish: &Wish, met: &Met) {
        if met.own.is_some() {
            self.own.insert(met.texture);
        }
        // (Several handles may show one.)
        if let Some(off) = &wish.off
            && self.all.insert(met.texture)
            && met.own.is_none()
        {
            let [all, stays] = self.heaps.entry(met.heap).or_default();
            *all += met.bytes;
            *stays += if off.idle(met.texture) { 0 } else { met.bytes };
        }
    }
}

/// How the heaps stand at a look, in bytes.
#[derive(Debug, Clone, Copy, Default)]
struct Stand {
    /// The textures with a heap of their own, and their bytes.
    count: u64,
    own: u64,
    /// Free on the card.
    free: u64,
    /// Of the streamed textures' heaps what the system took off the card, and what was made in the PC's memory.
    outside: u64,
    in_pc: u64,
    /// What of the PC's memory may be taken for them.
    pc_free: u64,
}

/// What the system said now: of the heaps of one texture those that lie outside, by address, and of the pools' those, by
/// number (none: it was not asked); and the pools' heaps in the PC's memory.
#[derive(Debug, Default)]
struct Said {
    own: Option<HashSet<usize>>,
    pools: Option<HashSet<u64>>,
    made_there: HashSet<u64>,
    /// `LARP_UNDRAWN_OFF` was turned off: what it sent there comes back.
    left_there: bool,
}

/// What came of a wish: the textures moved, from which address to which; those found and not come to; and the bytes of what is
/// drawn with outside the card and found no room.
#[derive(Debug, Default)]
pub(crate) struct Came {
    pub(crate) moved: Vec<(usize, usize, MoveTo, u64)>,
    pub(crate) left: HashSet<usize>,
    pub(crate) short: u64,
}

impl Notes {
    fn name(&mut self, textures: &[usize], road: bool, now: Instant) {
        if self.named.len() >= NOTED {
            self.named.clear();
            self.whole = None;
        }
        for &texture in textures {
            let named = self.named.entry(texture).or_insert(Named { last: now, draws: 0, road: None, state: State::New });
            named.last = now;
            named.draws = named.draws.saturating_add(1);
            if road {
                named.road = Some(now);
            }
        }
    }

    /// What the system is to be asked now: whether of the heaps of one texture any lies outside, and which of the pools' do.
    fn asks(&self, now: Instant, on: On, stand: Stand) -> [bool; 2] {
        let since = |at: Instant| now.saturating_duration_since(at);
        let own = stand.count != 0 && self.checked.is_none_or(|at| since(at) >= CHECKED);
        let changed = |(at, outside): (Instant, u64)| {
            since(at) >= ASKED && outside != stand.outside || since(at) >= ASKED_ANYWAY
        };
        [own, on != [false; 3] && self.asked.is_none_or(changed)]
    }

    /// What is to be done at `now` with the switches `on`.
    fn wish(&mut self, now: Instant, on: On, stand: Stand, said: Said) -> Option<Wish> {
        self.named.retain(|_, n| n.within(now, LEFT));
        if on == [false; 3] {
            (self.lying, self.asked) = (HashSet::new(), None);
        }
        if !on[2] {
            self.whole = None;
            self.shown.clear();
            self.empty.clear();
        }
        let whole = on[2] && now.saturating_duration_since(*self.whole.get_or_insert(now)) >= LEFT;
        let most_off = if on[2] { IN_PC.saturating_sub(stand.in_pc).min(stand.pc_free).min(A_LOOK) } else { 0 };
        if let Some(lying) = said.pools {
            // (What was found on the card may lie outside now.)
            if !lying.is_subset(&self.lying) {
                self.named.values_mut().filter(|n| matches!(n.state, State::Stays(_))).for_each(|n| n.state = State::New);
            }
            (self.lying, self.asked) = (lying, Some((now, stand.outside)));
        }
        let looked_after = said.own.is_some();
        if looked_after {
            self.checked = Some(now);
        }
        let most = if on[1] { MOST_OF_ALL } else { MOST };
        let most = most.saturating_sub(stand.own).min(stand.free.saturating_sub(FREE)).min(A_LOOK);
        let some_lie = !(self.lying.is_empty() && said.made_there.is_empty());
        let wanted = |n: &Named| {
            n.kept(now, on)
                && n.within(now, FORGOTTEN)
                && match n.state {
                    State::New => true,
                    State::Own => false,
                    State::Stays(at) => now.saturating_duration_since(at) >= AGAIN,
                }
        };
        if said.left_there
            && !looked_after
            && let Some(wish) = self.back(now, on, stand, said.made_there.clone())
        {
            return Some(wish);
        }
        let textures: HashMap<usize, (bool, u32)> = match some_lie && (most >= WORTH || most_off >= WORTH) {
            true => self.named.iter().filter(|(_, n)| wanted(n)).map(|(&t, n)| (t, (n.of_road(now), n.draws))).collect(),
            false => HashMap::new(),
        };
        // (With room in the PC's memory those that are drawn with no more go there; with none left they go back among the others.)
        if textures.is_empty() && most_off < WORTH && !looked_after {
            return self.back(now, on, stand, HashSet::new());
        }
        let off = on[2].then(|| Off {
            // (Kept here, too: they stay closed while they are emptied, [`close`].)
            heaps: self.empty.clone(),
            most: most_off,
            drawn: self.named.keys().copied().collect(),
            whole,
            shown: std::mem::take(&mut self.shown),
            now: Some(now),
        });
        let (lying, made_there) = (self.lying.clone(), said.made_there);
        Some(Wish { back: false, most, textures, lying, made_there, outside: said.own.unwrap_or_default(), off })
    }

    /// Those that are drawn with no more go back, once in a while, and all that lies in the heaps `made_there`.
    fn back(&mut self, now: Instant, on: On, stand: Stand, made_there: HashSet<u64>) -> Option<Wish> {
        let stay = self.named.values().filter(|n| n.kept(now, on) && n.state == State::Own).count() as u64;
        if stand.count <= stay && made_there.is_empty() || self.back.is_some_and(|back| now < back) {
            return None;
        }
        self.back = Some(now + if on == [false; 3] { EVERY } else { AGAIN });
        let textures = self.named.iter().filter(|(_, n)| n.kept(now, on)).map(|(&texture, _)| (texture, (false, 0))).collect();
        let (lying, outside) = (HashSet::new(), HashSet::new());
        Some(Wish { back: true, most: A_LOOK, textures, lying, made_there, outside, off: None })
    }

    /// What came of `wish`. `held`: the pools' heaps on the card that may be emptied, with their sizes; `stand`: as things are
    /// by now.
    fn done(&mut self, wish: Wish, walked: &Walked, came: &Came, stand: Stand, held: &[(u64, u64)], now: Instant) {
        if !wish.back {
            for texture in wish.textures.keys().filter(|&texture| !came.left.contains(texture)) {
                if let Some(named) = self.named.get_mut(texture) {
                    named.state = State::Stays(now);
                }
            }
            self.short = came.short;
        }
        // (An address may be another texture's than it was.)
        for (texture, named) in &mut self.named {
            if walked.own.contains(texture) {
                named.state = State::Own;
            } else if named.state == State::Own {
                named.state = State::New;
            }
        }
        // (One moved is named by another address from then on. What is known of it goes along: of a texture few draws name it
        // takes some seconds until one tells again, and so long nothing would seem to be drawn with it.)
        for &(texture, there, to, _) in &came.moved {
            if let Some(named) = self.named.remove(&texture) {
                let state = if to == MoveTo::Own { State::Own } else { State::New };
                self.named.insert(there, Named { state, ..named });
            }
        }
        if let Some(off) = wish.off {
            let mut shown = off.shown;
            shown.retain(|texture, _| walked.all.contains(texture));
            for &texture in &walked.all {
                shown.entry(texture).or_insert(now);
            }
            self.shown = shown;
            let may = IN_PC.saturating_sub(stand.in_pc).min(stand.pc_free);
            self.empty = emptied(walked, held, (came.short + AIM).saturating_sub(stand.free), may);
        }
    }
}

/// Of `held` the heaps to empty for `want` bytes of the card, those that hold least of what stays first; at most `may` bytes
/// of the rest go into the PC's memory for it.
fn emptied(walked: &Walked, held: &[(u64, u64)], want: u64, may: u64) -> Vec<u64> {
    let of = held.iter().filter_map(|&(heap, size)| walked.heaps.get(&heap).map(|&[all, stays]| (stays, all, heap, size)));
    // (Where most stays there is little to gain for the copies.)
    let mut of: Vec<_> = of.filter(|&(stays, all, ..)| stays * 2 <= all).collect();
    of.sort_unstable();
    let (mut room, mut gone, mut heaps) = (0, 0, Vec::new());
    for (stays, all, heap, size) in of {
        if room >= want || heaps.len() == EMPTIED || gone + all - stays > may {
            break;
        }
        room += size.saturating_sub(stays);
        gone += all - stays;
        heaps.push(heap);
    }
    heaps
}

/// Counts for the log's line.
struct Told {
    at: Option<Instant>,
    moved: [u64; 2],
    off: [u64; 2],
    others: [u64; 2],
    back: u64,
    came_outside: u64,
    looks: u64,
    /// The longest look, with what the system was asked, and the longest time it was asked for.
    ms: [u64; 2],
}

static TOLD: Mutex<Told> =
    Mutex::new(Told { at: None, moved: [0; 2], off: [0; 2], others: [0; 2], back: 0, came_outside: 0, looks: 0, ms: [0; 2] });
/// Heaps that landed outside the card as they were made, and were given up.
static GIVEN_UP: AtomicU64 = AtomicU64::new(0);

/// Whether the pools may have a heap more on the card though its use is past the target: there is room, for what is drawn
/// with by nothing goes off it. (Else a texture that comes in would be placed in a heap that lies outside.)
static ROOM: AtomicBool = AtomicBool::new(false);

pub(crate) fn room_for_heaps() -> bool {
    ROOM.load(Relaxed)
}

/// Whether `texture`, just made in a heap of its own that nothing names yet, lies in the PC's memory: the card had no place.
pub(crate) fn landed_outside(host: &crate::host::Host, texture: &ID3D12Resource) -> bool {
    let outside = crate::texheap::own_heap_of(texture).is_some_and(|heap| !crate::heapuse::own_outside(host, &[heap]).is_empty());
    GIVEN_UP.fetch_add(outside.into(), Relaxed);
    outside
}

/// How things stand, and what lies outside by class. None: nothing is moved now.
fn stands(host: &crate::host::Host) -> Option<(Stand, crate::room::Outside)> {
    // (While the mode changes its memory comes and goes, and where what every frame needs lies outside, the room on the card
    // is for that.)
    if crate::room::changes().1 || crate::room::high_first() {
        return None;
    }
    let [all, lies] = crate::room::card(host)?;
    // (Behind another program's window the budget is a few hundred megabytes: the card is that one's.)
    if crate::cardmem::usage().is_some_and(|[_, budget]| budget < all / 2) {
        return None;
    }
    let out = crate::room::outside(host)?;
    let [count, own] = crate::texheap::own_heaps();
    let [in_pc, _] = crate::texheap::pc_bytes();
    let pc_free = crate::host::available_physical_ram().unwrap_or(0).saturating_sub(PC_KEEPS);
    Some((Stand { count, own, free: all.saturating_sub(lies), outside: out.low + out.normal, in_pc, pc_free }, out))
}

/// The worker's look, once a frame: what it is to do, once in [`EVERY`].
pub(crate) fn look() -> Option<Wish> {
    static NEXT: Mutex<Option<Instant>> = Mutex::new(None);
    let now = Instant::now();
    {
        let mut next = NEXT.lock().unwrap_or_else(|e| e.into_inner());
        if next.is_some_and(|next| now < next) {
            return None;
        }
        *next = Some(now + EVERY);
    }
    if !crate::texheap::residency() || !crate::cardmem::tight_budget() {
        return None;
    }
    let host = crate::host::host()?;
    let (on, stands) = (on(), stands(host));
    let wish = stands.and_then(|(stand, out)| {
        // (The system is asked with the notes let go of: every draw that tells wants them.)
        let ([own, pools], before) = with(|notes| (notes.asks(now, on, stand), notes.lying.clone()));
        let made_there: HashSet<u64> =
            if stand.in_pc != 0 { crate::texheap::going(MoveTo::Card, 1024).into_iter().collect() } else { HashSet::new() };
        let said = Said {
            // (They are of the ordinary priority: with nothing of that outside none of them is. Not while room is made: they
            // are let go of then.)
            own: own.then(crate::room::none_made).flatten().map(|_none_made| match out.normal {
                0 => HashSet::new(),
                _ => crate::heapuse::own_outside(host, &crate::texheap::own_holding()),
            }),
            pools: pools.then(|| crate::heapuse::pools_outside(host, out, &before)).flatten(),
            // (With `LARP_STREAM_OVERFLOW` it is `crate::cardmem` that puts some there.)
            left_there: !on[2] && !made_there.is_empty() && crate::cardmem::streamed_room().is_none(),
            made_there,
        };
        let ms = now.elapsed().as_millis() as u64;
        if own || pools {
            let mut told = TOLD.lock().unwrap_or_else(|e| e.into_inner());
            told.ms[1] = told.ms[1].max(ms);
        }
        let staged = if on[1] || on[2] { staged() } else { Vec::new() };
        with(|notes| {
            notes.name(&staged, false, now);
            notes.wish(now, on, stand, said)
        })
    });
    close();
    ROOM.store(on[2] && stands.is_some_and(|(stand, _)| stand.free >= AIM), Relaxed);
    say(now, on, stands.map(|(stand, _)| stand).unwrap_or_default());
    wish
}

/// The textures the lists of the last frames read by views that name them: those are drawn with, too.
fn staged() -> Vec<usize> {
    use windows::core::Interface;
    let mut all = Vec::new();
    crate::descriptor::stage::each_read(|texture| all.push(texture.as_raw() as usize));
    all
}

/// Nothing more is placed in the heaps that lie outside, nor in those being emptied.
fn close() {
    static TOLD: Mutex<Vec<u64>> = Mutex::new(Vec::new());
    let mut heaps: Vec<u64> = match CLOSED.on() {
        true => with(|notes| notes.lying.iter().chain(&notes.empty).copied().collect()),
        false => Vec::new(),
    };
    heaps.sort_unstable();
    heaps.dedup();
    let mut told = TOLD.lock().unwrap_or_else(|e| e.into_inner());
    if *told != heaps {
        crate::texheap::close(&heaps);
        *told = heaps;
    }
}

/// What the worker did, and what its walk saw.
pub(crate) fn done(wish: Wish, walked: &Walked, came: &Came, ms: u64) {
    use windows::Win32::Graphics::Direct3D12::D3D12_RESIDENCY_PRIORITY_NORMAL as NORMAL;
    // (Not those of the smallest textures, nor what is raised.)
    let may = |h: &&crate::texheap::Held| h.pool != 2 && (h.priority as u32) < NORMAL.0 as u32 && !wish.lying.contains(&h.heap);
    let held: Vec<(u64, u64)> = match &wish.off {
        Some(_) => crate::texheap::held().iter().filter(may).map(|h| (h.heap, h.size)).collect(),
        None => Vec::new(),
    };
    let stand = crate::host::host().and_then(stands).map(|(stand, _)| stand).unwrap_or_default();
    let (back, came_outside) = (wish.back, wish.outside.len() as u64);
    with(|notes| notes.done(wish, walked, came, stand, &held, Instant::now()));
    close();
    let mut told = TOLD.lock().unwrap_or_else(|e| e.into_inner());
    told.looks += 1;
    told.ms[0] = told.ms[0].max(ms);
    told.came_outside += came_outside;
    for &(_, _, to, bytes) in &came.moved {
        let of = match to {
            _ if back => {
                told.back += 1;
                continue;
            }
            MoveTo::Own => &mut told.moved,
            MoveTo::Pc => &mut told.off,
            _ => &mut told.others,
        };
        *of = [of[0] + 1, of[1] + bytes];
    }
}

fn say(now: Instant, on: On, stand: Stand) {
    const SAID: Duration = Duration::from_secs(10);
    let mut told = TOLD.lock().unwrap_or_else(|e| e.into_inner());
    if told.at.is_some_and(|at| now.saturating_duration_since(at) < SAID) {
        return;
    }
    let told = std::mem::replace(&mut *told, Told { at: Some(now), moved: [0; 2], off: [0; 2], others: [0; 2], back: 0, came_outside: 0, looks: 0, ms: [0; 2] });
    let take = std::mem::take::<u64>;
    let ([road, others, unread, nothing, short], [named, lying, empty]) = with(|n| {
        let counts = [take(&mut n.road), take(&mut n.others), take(&mut n.unread), take(&mut n.nothing), n.short >> 20];
        (counts, [n.named.len(), n.lying.len(), n.empty.len()])
    });
    if told.at.is_none() || (road + others == 0 && stand.count == 0) {
        return;
    }
    let mut who: Vec<_> = UNREAD.lock().unwrap_or_else(|e| e.into_inner()).take().unwrap_or_default().into_iter().collect();
    who.sort_unstable_by_key(|(_, n)| std::cmp::Reverse(*n));
    let who: Vec<String> = who.iter().take(4).map(|(who, n)| format!("{who} {n}")).collect();
    let mb = |[n, bytes]: [u64; 2]| [n, bytes >> 20];
    tracing::info!(
        on = ?on.map(u8::from),
        road,
        others,
        unread,
        nothing,
        named,
        own = ?mb([stand.count, stand.own]),
        moved = ?mb(told.moved),
        off = ?mb(told.off),
        beside = ?mb(told.others),
        back = told.back,
        given_up = GIVEN_UP.swap(0, Relaxed),
        came_outside = told.came_outside,
        free_mb = stand.free >> 20,
        outside_mb = stand.outside >> 20,
        in_pc_mb = stand.in_pc >> 20,
        short_mb = short,
        lying,
        empty,
        looks = told.looks,
        ms = ?told.ms,
        unread_by = %who.join(", "),
        "pictures by number: the road's draws since the last line and the others that told, those whose row could not be read, \
         slots named that show nothing; the textures named; of heaps of one texture how many there are and their MB, what was \
         moved into such, off the card, into other heaps and back; those that found no place on the card, and those that came \
         to lie outside; what is free there, what lies outside, and what found no room"
    );
}

// ---------------------------------------------------------------------------------------------------------------
// For the bench: how much of what the heaps hold is drawn with

/// By heap (0: none of the pools', 1: one of its own) the bytes of the textures shown, of those drawn with lately, and of
/// those drawn with by the road.
static HEAPS: Mutex<Option<HashMap<u64, [u64; 3]>>> = Mutex::new(None);

/// Whether the worker is to look at that now.
pub(crate) fn tells() -> bool {
    static NEXT: Mutex<Option<Instant>> = Mutex::new(None);
    if !told() {
        return false;
    }
    let now = Instant::now();
    let mut next = NEXT.lock().unwrap_or_else(|e| e.into_inner());
    if next.is_some_and(|next| now < next) {
        return false;
    }
    next.replace(now + Duration::from_secs(10)).is_some()
}

/// The textures named lately, and whether by the road.
pub(crate) fn lately() -> HashMap<usize, bool> {
    let now = Instant::now();
    with(|notes| {
        let lately = notes.named.iter().filter(|(_, n)| n.within(now, FORGOTTEN));
        lately.map(|(&texture, n)| (texture, n.road.is_some())).collect()
    })
}

pub(crate) fn tell(heaps: HashMap<u64, [u64; 3]>) {
    let sum = |i: usize| heaps.values().map(|b| b[i]).sum::<u64>() >> 20;
    // Of the pools' heaps how many hold nothing that is drawn with, less than a tenth, a quarter, a half, and more.
    let mut parts = [0u32; 5];
    for [all, drawn, _] in heaps.iter().filter(|(heap, _)| **heap > OWN_HEAP).map(|(_, b)| b) {
        parts[[*drawn == 0, drawn * 10 < *all, drawn * 4 < *all, drawn * 2 < *all].iter().position(|is| *is).unwrap_or(4)] += 1;
    }
    tracing::info!(
        shown_mb = sum(0),
        drawn_mb = sum(1),
        road_mb = sum(2),
        own_mb = heaps.get(&OWN_HEAP).map_or(0, |b| b[0]) >> 20,
        parts = ?parts,
        "pictures by number: the streamed textures the title's handles show, those of them drawn with lately, those by the road, \
         and those with a heap of their own; the pools' heaps by how much of each is drawn with"
    );
    *HEAPS.lock().unwrap_or_else(|e| e.into_inner()) = Some(heaps);
}

/// Of `heaps`, by the last [`tell`].
pub(crate) fn drawn_in(heaps: impl Iterator<Item = u64>) -> [u64; 3] {
    let known = HEAPS.lock().unwrap_or_else(|e| e.into_inner());
    let Some(known) = known.as_ref() else { return [0; 3] };
    heaps.filter_map(|heap| known.get(&heap)).fold([0; 3], |sum, b| [sum[0] + b[0], sum[1] + b[1], sum[2] + b[2]])
}

#[cfg(test)]
mod tests {
    use super::*;

    const MB: u64 = 1 << 20;
    const ROAD_ONLY: On = [true, false, false];
    const DRAWN: On = [true, true, false];
    const ROOM_TOO: On = [true, true, true];
    /// A heap of the pools' on the card, one that lies outside, and one in the PC's memory.
    const HERE: u64 = 100;
    const OUT: u64 = 200;
    const PC: u64 = 300;

    fn at(from: Instant, seconds: u64) -> Instant {
        from + Duration::from_secs(seconds)
    }

    fn stand(count: u64, own: u64, free: u64) -> Stand {
        Stand { count, own: own * MB, free: free * MB, outside: 64 * MB, in_pc: 0, pc_free: 1024 * MB }
    }

    /// The system's answer: these heaps of the pools' lie outside.
    fn lie(heaps: &[u64]) -> Said {
        Said { pools: Some(heaps.iter().copied().collect()), ..Said::default() }
    }

    fn met(texture: usize, heap: u64, mb: u64) -> Met {
        Met { texture, heap, own: None, bytes: mb * MB }
    }

    /// One with a heap of its own at `heap`.
    fn own(texture: usize, heap: usize) -> Met {
        Met { texture, heap: OWN_HEAP, own: Some(heap), bytes: 4 * MB }
    }

    /// What the wish moves of `all`, and where to, in its order.
    fn order(wish: &Wish, all: &[Met]) -> Vec<(usize, MoveTo)> {
        let mut of: Vec<_> = all.iter().filter_map(|m| Some((wish.rank(m)?, m.texture, wish.goes(m)?))).collect();
        of.sort_unstable_by_key(|&(rank, texture, _)| (rank, texture));
        of.into_iter().map(|(_, texture, to)| (texture, to)).collect()
    }

    /// The wish is done: `all` are walked, and of those it moves `placed` find a place, each ten addresses on.
    fn looked(notes: &mut Notes, wish: Wish, all: &[Met], placed: &[usize], stand: Stand, now: Instant) {
        let mut walked = Walked::default();
        all.iter().for_each(|m| walked.meets(&wish, m));
        let (moved, left): (Vec<_>, Vec<_>) = order(&wish, all).into_iter().partition(|(texture, _)| placed.contains(texture));
        let came = Came {
            moved: moved.into_iter().map(|(texture, to)| (texture, texture + 10, to, 4 * MB)).collect(),
            left: left.into_iter().map(|(texture, _)| texture).collect(),
            short: 0,
        };
        notes.done(wish, &walked, &came, stand, &[(HERE, 8 * MB)], now);
    }

    #[test]
    fn only_numbers_of_slots_name_a_picture() {
        assert_eq!(slot(0), None);
        assert_eq!(slot(0x0001_2345), Some(0x0001_2345));
        // The programs leave out the five highest bits.
        assert_eq!(slot(0x8001_2345), Some(0x0001_2345));
        // 1.0, 0.5 and -3.7 are past the end of a heap of 607,808 slots, 2.0 is slot 0.
        for number in [1.0f32, 0.5, -3.7] {
            assert!(slot(number.to_bits()).is_some_and(|slot| slot > 0x9423e), "{number}");
        }
        assert_eq!(slot(2.0f32.to_bits()), None);
    }

    #[test]
    fn a_row_is_looked_through_as_far_as_its_buffer_goes() {
        assert_eq!(looked_through(0, 4096), LOOKED_THROUGH);
        assert_eq!(looked_through(4096 - 21, 4096), 20);
        assert_eq!(looked_through(4096, 4096), 0);
        assert_eq!(looked_through(5000, 4096), 0);
    }

    #[test]
    fn what_lies_outside_and_is_drawn_with_moves_the_road_s_first() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1, 2], true, t);
        for _ in 0..3 {
            notes.name(&[3, 4, 6], false, t);
        }
        // 2 lies on the card, 5 is named by no draw, and 6 is a small one.
        let all = [met(1, OUT, 1), met(2, HERE, 4), met(3, OUT, 1), met(4, OUT, 4), met(5, OUT, 4), Met { bytes: 4096, ..met(6, OUT, 0) }];
        assert!(notes.wish(t, DRAWN, stand(0, 0, 1024), Said::default()).is_none(), "nothing is known to lie outside");
        let wish = notes.wish(t, DRAWN, stand(0, 0, 1024), lie(&[OUT])).expect("some to move");
        assert_eq!((wish.most, wish.most_off()), (A_LOOK, 0));
        assert_eq!(order(&wish, &all), [(1, MoveTo::Own), (4, MoveTo::Own), (3, MoveTo::Own), (6, MoveTo::Fuller)]);
        let wish = notes.wish(t, ROAD_ONLY, stand(0, 0, 1024), Said::default()).expect("the road's");
        assert_eq!(order(&wish, &all), [(1, MoveTo::Own)]);
    }

    #[test]
    fn no_more_goes_than_there_is_room_for() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1], true, t);
        let mut most = |on, own, free| notes.wish(t, on, stand(0, own, free), lie(&[OUT])).map(|wish| wish.most / MB);
        assert_eq!(most(ROAD_ONLY, 0, 48), None, "what stays free for the rest");
        assert_eq!(most(ROAD_ONLY, 0, 50), Some(2));
        assert_eq!(most(ROAD_ONLY, 155, 1024), Some(5));
        assert_eq!(most(DRAWN, 155, 1024), Some(24));
        assert_eq!(most(DRAWN, 512, 1024), None);
    }

    #[test]
    fn one_moved_is_let_go_of_and_one_not_come_to_is_asked_for_again() {
        let (mut notes, t, some) = (Notes::default(), Instant::now(), stand(1, 4, 1024));
        notes.name(&[1, 2, 3], true, t);
        let all = [met(1, OUT, 4), met(2, OUT, 4), met(3, HERE, 4)];
        let wish = notes.wish(t, ROAD_ONLY, stand(0, 0, 1024), lie(&[OUT])).expect("two");
        looked(&mut notes, wish, &all, &[1], some, t);
        // The first is named by its new address from then on; the third lies on the card and is not looked for again.
        notes.name(&[11, 2, 3], true, at(t, 1));
        let all = [own(11, 71), met(2, OUT, 4), met(3, HERE, 4)];
        let wish = notes.wish(at(t, 1), ROAD_ONLY, some, Said::default()).expect("the second");
        assert_eq!(wish.textures.len(), 1);
        assert_eq!(order(&wish, &all), [(2, MoveTo::Own)]);
        // It finds no place: it is asked for again some seconds later, not at once.
        looked(&mut notes, wish, &[own(11, 71), met(3, HERE, 4)], &[], some, at(t, 1));
        notes.name(&[11, 2, 3], true, at(t, 2));
        assert!(notes.wish(at(t, 2), ROAD_ONLY, some, Said::default()).is_none());
        let wish = notes.wish(at(t, 6), ROAD_ONLY, some, Said::default()).expect("again");
        assert_eq!(order(&wish, &all), [(2, MoveTo::Own)]);
    }

    #[test]
    fn the_system_is_asked_when_more_or_less_lies_outside() {
        let (mut notes, t, one) = (Notes::default(), Instant::now(), stand(1, 4, 1024));
        let more = Stand { outside: 72 * MB, ..one };
        assert_eq!(notes.asks(t, ROAD_ONLY, one), [true, true], "nobody asked yet");
        assert_eq!(notes.asks(t, [false; 3], stand(0, 0, 1024)), [false; 2]);
        let wish = notes.wish(t, ROAD_ONLY, one, Said { own: Some(HashSet::new()), ..lie(&[OUT]) }).expect("a look");
        looked(&mut notes, wish, &[own(1, 71)], &[], one, t);
        assert_eq!(notes.asks(at(t, 9), ROAD_ONLY, one), [false, false]);
        assert_eq!(notes.asks(at(t, 2), ROAD_ONLY, more), [false, false], "not at once");
        assert_eq!(notes.asks(at(t, 3), ROAD_ONLY, more), [false, true]);
        assert_eq!(notes.asks(at(t, 10), ROAD_ONLY, one), [true, false]);
        assert_eq!(notes.asks(at(t, 60), ROAD_ONLY, one), [true, true], "once in a while all the same");
    }

    #[test]
    fn what_lay_on_the_card_is_looked_for_anew_when_another_heap_left_it() {
        let (mut notes, t, none) = (Notes::default(), Instant::now(), stand(0, 0, 1024));
        notes.name(&[1], true, t);
        let all = [met(1, HERE, 4)];
        let wish = notes.wish(t, ROAD_ONLY, none, lie(&[OUT])).expect("a look");
        assert_eq!(order(&wish, &all), []);
        looked(&mut notes, wish, &all, &[], none, t);
        assert!(notes.wish(at(t, 1), ROAD_ONLY, none, lie(&[])).is_none(), "one came back");
        assert!(notes.wish(at(t, 2), ROAD_ONLY, none, Said::default()).is_none());
        let wish = notes.wish(at(t, 3), ROAD_ONLY, none, lie(&[HERE])).expect("its own");
        assert_eq!(order(&wish, &all), [(1, MoveTo::Own)]);
    }

    #[test]
    fn a_heap_of_one_texture_that_lies_outside_is_replaced() {
        let (mut notes, t, two) = (Notes::default(), Instant::now(), stand(2, 8, 1024));
        notes.name(&[1, 2], true, t);
        let all = [own(1, 71), own(2, 72), met(3, HERE, 4)];
        let wish = notes.wish(t, ROAD_ONLY, two, lie(&[OUT])).expect("a look");
        looked(&mut notes, wish, &all, &[], two, t);
        let said = Said { own: Some(HashSet::from([71])), ..Said::default() };
        let wish = notes.wish(at(t, 10), ROAD_ONLY, two, said).expect("one to replace");
        assert_eq!(order(&wish, &all), [(1, MoveTo::Own)]);
        // The second was let go of, and its address is another texture's by now, in a heap with others: it is moved like any.
        looked(&mut notes, wish, &[own(1, 71), met(2, OUT, 4)], &[1], two, at(t, 10));
        let wish = notes.wish(at(t, 11), ROAD_ONLY, stand(1, 4, 1024), Said::default()).expect("the second");
        assert_eq!(order(&wish, &[met(2, OUT, 4)]), [(2, MoveTo::Own)]);
    }

    #[test]
    fn those_drawn_with_no_more_go_back() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1, 2], true, t);
        let all = [own(1, 71), own(2, 72), own(9, 79), met(3, HERE, 4)];
        let wish = notes.wish(t, ROAD_ONLY, stand(3, 12, 1024), lie(&[OUT])).expect("a look");
        looked(&mut notes, wish, &all, &[], stand(3, 12, 1024), t);
        let wish = notes.wish(at(t, 1), ROAD_ONLY, stand(3, 12, 1024), Said::default()).expect("one no draw names");
        assert!(wish.goes_back());
        assert_eq!(order(&wish, &all), [(9, MoveTo::Back)]);
        looked(&mut notes, wish, &all, &[9], stand(2, 8, 1024), at(t, 1));
        assert!(notes.wish(at(t, 9), ROAD_ONLY, stand(2, 8, 1024), Said::default()).is_none(), "the two that are named stay");
        // A minute without a draw of the road's, though another names one of them.
        notes.name(&[1], false, at(t, 59));
        let wish = notes.wish(at(t, 60), ROAD_ONLY, stand(2, 8, 1024), Said::default()).expect("both");
        assert_eq!(order(&wish, &all[..2]), [(1, MoveTo::Back), (2, MoveTo::Back)]);
    }

    #[test]
    fn one_moved_does_not_go_back_before_a_draw_tells_of_it_again() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1], false, t);
        let wish = notes.wish(t, DRAWN, stand(0, 0, 1024), lie(&[OUT])).expect("one");
        looked(&mut notes, wish, &[met(1, OUT, 4)], &[1], stand(1, 4, 1024), t);
        // No more fits: those nothing is drawn with go back.
        let full = stand(1, 4, 16);
        assert!(notes.wish(at(t, 5), DRAWN, full, Said::default()).is_none());
        let wish = notes.wish(at(t, 60), DRAWN, full, Said::default()).expect("no draw told for a minute");
        assert_eq!(order(&wish, &[own(11, 71)]), [(11, MoveTo::Back)]);
    }

    #[test]
    fn with_the_switches_off_all_go_back() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1], true, t);
        let _ = notes.wish(t, ROAD_ONLY, stand(1, 4, 1024), lie(&[OUT]));
        let wish = notes.wish(t, [false; 3], stand(1, 4, 1024), Said::default()).expect("back");
        assert_eq!(order(&wish, &[own(1, 71), met(2, OUT, 4)]), [(1, MoveTo::Back)]);
        assert!(notes.lying.is_empty(), "no heap stays closed");
        assert!(notes.wish(at(t, 9), [false; 3], stand(0, 0, 1024), Said::default()).is_none());
    }

    #[test]
    fn what_was_sent_off_comes_back_with_the_switch_off() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1], true, t);
        let there = || Said { made_there: HashSet::from([PC]), left_there: true, ..Said::default() };
        for on in [[false; 3], ROAD_ONLY, DRAWN] {
            notes.back = None;
            let wish = notes.wish(t, on, stand(0, 0, 16), there()).expect("back");
            assert_eq!(order(&wish, &[met(1, HERE, 4), met(3, PC, 4)]), [(3, MoveTo::Card)], "{on:?}");
            assert!(wish.empties(PC) && !wish.empties(HERE));
        }
        assert!(notes.wish(at(t, 1), [false; 3], stand(0, 0, 16), there()).is_none(), "not all at once");
    }

    #[test]
    fn where_nobody_looks_the_notes_do_not_grow() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        for texture in 0..3 * NOTED {
            notes.name(&[texture], true, t);
        }
        assert!(notes.named.len() <= NOTED);
    }

    #[test]
    fn what_no_draw_names_gives_room() {
        let (mut notes, t, few) = (Notes::default(), Instant::now(), stand(1, 4, 16));
        let all = [met(1, HERE, 1), met(2, HERE, 4), met(3, 101, 4), own(4, 74)];
        notes.name(&[1], false, t);
        let wish = notes.wish(t, ROOM_TOO, few, lie(&[OUT])).expect("a walk");
        assert_eq!(order(&wish, &all), [], "who draws with what is not known yet");
        looked(&mut notes, wish, &all, &[], few, t);
        notes.name(&[1], false, at(t, 50));
        // A minute later it is: one that has a heap of its own gives that first.
        let wish = notes.wish(at(t, 60), ROOM_TOO, few, Said::default()).expect("one goes");
        assert_eq!((wish.most, wish.most_off()), (0, A_LOOK));
        assert_eq!(order(&wish, &all), [(4, MoveTo::Pc)]);
        looked(&mut notes, wish, &all, &[4], few, at(t, 60));
        // Then a heap where most is drawn with by nothing: what one does goes into a heap of its own.
        let wish = notes.wish(at(t, 61), ROOM_TOO, few, Said::default()).expect("a heap to empty");
        assert!(wish.empties(HERE) && !wish.empties(101));
        assert_eq!(order(&wish, &all[..3]), [(1, MoveTo::Own), (2, MoveTo::Pc)]);
        // One that is shown since a moment ago stays: its levels are on their way.
        looked(&mut notes, wish, &[met(1, HERE, 1), met(2, HERE, 4), met(5, HERE, 1)], &[], few, at(t, 61));
        let wish = notes.wish(at(t, 62), ROOM_TOO, few, Said::default()).expect("still to empty");
        assert_eq!(wish.goes(&met(5, HERE, 1)), Some(MoveTo::Own));
        looked(&mut notes, wish, &[met(1, 101, 1)], &[], few, at(t, 62));
        // No room there: those with a heap of their own go back among the others.
        let full = Stand { in_pc: IN_PC, ..stand(1, 4, 16) };
        assert!(notes.wish(at(t, 63), ROOM_TOO, full, Said::default()).expect("back").goes_back());
    }

    #[test]
    fn where_draws_were_missed_nothing_counts_as_idle() {
        let (mut notes, t, few) = (Notes::default(), Instant::now(), stand(0, 0, 16));
        let all = [met(1, HERE, 4)];
        let wish = notes.wish(t, ROOM_TOO, few, lie(&[])).expect("a walk");
        looked(&mut notes, wish, &all, &[], few, t);
        for texture in 10..11 + NOTED {
            notes.name(&[texture], false, at(t, 60));
        }
        let wish = notes.wish(at(t, 60), ROOM_TOO, few, Said::default()).expect("a walk");
        assert!(wish.off.as_ref().is_some_and(|off| !off.idle(1)));
    }

    #[test]
    fn one_named_again_comes_back_onto_the_card() {
        let (mut notes, t) = (Notes::default(), Instant::now());
        notes.name(&[1, 2], false, t);
        let said = Said { made_there: HashSet::from([PC]), ..lie(&[]) };
        let wish = notes.wish(t, DRAWN, stand(0, 0, 1024), said).expect("two");
        let all = [met(1, PC, 4), Met { bytes: 8192, ..met(2, PC, 0) }, met(3, PC, 4)];
        assert_eq!(order(&wish, &all), [(1, MoveTo::Own), (2, MoveTo::Card)]);
    }

    #[test]
    fn those_heaps_are_emptied_that_hold_least_of_what_stays() {
        let walked = Walked {
            heaps: HashMap::from([(1, [16 * MB, 2 * MB]), (2, [8 * MB, 0]), (3, [16 * MB, 12 * MB]), (4, [6 * MB, MB])]),
            ..Walked::default()
        };
        let held = [(1, 16 * MB), (2, 8 * MB), (3, 16 * MB), (4, 8 * MB), (5, 8 * MB)];
        let heaps = |want, may| emptied(&walked, &held, want * MB, may * MB);
        assert_eq!(heaps(0, 100), []);
        assert_eq!(heaps(8, 100), [2]);
        assert_eq!(heaps(9, 100), [2, 4]);
        assert_eq!(heaps(100, 100), [2, 4, 1], "the third holds mostly what stays, of the fifth nothing is known");
        assert_eq!(heaps(100, 13), [2, 4]);
        assert_eq!(heaps(100, 7), []);
    }

    #[test]
    fn what_heaps_hold_adds_up() {
        tell(HashMap::from([(1, [5, 5, 5]), (100, [8, 4, 1]), (200, [2, 1, 0])]));
        assert_eq!(drawn_in([100, 200, 300].into_iter()), [10, 5, 1]);
    }
}
