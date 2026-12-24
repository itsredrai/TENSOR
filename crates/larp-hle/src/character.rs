//! TENSOR: the story's figures for the launcher: strength, the relationship, progress, money.
//!
//! A save is encrypted past its header, which says only when it was made and how far the story is.
//! The title has the rest at hand while it runs, each number masked by its own address, and
//! functions that read it (`larp_game::hooks::Character`). [`ticked`] calls those on the title's
//! update thread, once the tasks of a frame are done, every [`EVERY_MS`] and after each save, and a
//! thread of ours writes what they said into the folder `character` beside the saves:
//!
//! - `<time>-<hash>.json`: the figures of one save. Both are in the save itself, so every copy of
//!   it finds its figures.
//! - `now.json`: the figures of the running game, when they changed.
//!
//! None of the title's figures is changed, and nothing else of the title is called: the functions
//! beside these change the figures or save the game. A save gets figures only if the story's and
//! the whole game's percentage, read as the rest are, agree with its own header ([`agrees`]).
//!
//! The readers of the money are not as harmless as those of the statistics: they take a lock
//! of the title's and wait for it (title+0x4FA9AD0, the lock at +0x4B40). In ten minutes of play
//! (22.12.2026, a reading every five seconds) one with the cash and all the money took 255 microseconds
//! at most, so they are asked every time. `LARP_CHARACTER_MONEY=0` leaves them out: the money in the files is null.
//!
//! `LARP_CHARACTER=0` leaves all of it out (`apps/larp` `hooks.rs` `character`).
//! `LARP_CHARACTER_PROBE=1` logs every figure with its type, each save read and written and how the figures compare with it, and writes the title's whole table of
//! statistics to `probe.txt` once.

use std::ffi::c_void;
use std::fmt::{self, Write as _};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{SyncSender, sync_channel};
use std::sync::{LazyLock, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// How often the figures are read while the game runs, in milliseconds.
const EVERY_MS: u64 = 5_000;
/// Frames further apart than this had a stop between them: a loading screen, the pause menu.
const STOP_MS: u64 = 2_000;
/// How long the title is left alone after a stop.
const SETTLE_MS: u64 = 3_000;
/// Figures older than this, counted to the last frame before a save, are not taken for it.
const RECENT_MS: u64 = 10_000;
/// How many readings a save waits for figures that agree with it.
const TRIES: u8 = 10;
/// The largest whole number every reader of JSON keeps exact.
const MOST: i64 = 1 << 53;
/// The file of the running game.
const NOW: &str = "now.json";

/// A statistic's name in the title: what, which of its kind and whose, each the hash of a word.
type Stat = [u32; 3];

const JASON: u32 = 0x2535_0E5C;
const LUCIA: u32 = 0xB363_4B85;
/// `story000`, the single player story: an owner of statistics, and the mode the title is in.
const STORY: u32 = 0x5B5E_EFFE;

/// The statistics read: the group and the key of each in the launcher's files (the first two are
/// in no group there), and its name in the title.
const STATS: [(&str, &str, Stat); 31] = [
    ("game", "story", [0xD352_6971, 0xAE6E_9C22, STORY]),
    ("game", "total", [0xD352_6971, 0, STORY]),
    ("jason", "muscle", [0x29BF_0DEE, 0xBA36_579A, JASON]),
    ("jason", "cardio", [0x29BF_0DEE, 0x151F_A137, JASON]),
    ("jason", "focus", [0x29BF_0DEE, 0xE391_E9E5, JASON]),
    ("jason", "weight", [0x29BF_0DEE, 0x9C0E_774C, JASON]),
    ("jason", "health", [0xE118_B47E, 0x9DCA_FF51, JASON]),
    ("jason", "stamina", [0xE118_B47E, 0xBCE5_4899, JASON]),
    ("jason", "melee", [0xE118_B47E, 0x5370_CE85, JASON]),
    ("jason", "special", [0xE118_B47E, 0x3FCF_821A, JASON]),
    ("jason", "workouts", [0x166B_BB86, 0, JASON]),
    ("lucia", "muscle", [0x29BF_0DEE, 0xBA36_579A, LUCIA]),
    ("lucia", "cardio", [0x29BF_0DEE, 0x151F_A137, LUCIA]),
    ("lucia", "focus", [0x29BF_0DEE, 0xE391_E9E5, LUCIA]),
    ("lucia", "weight", [0x29BF_0DEE, 0x9C0E_774C, LUCIA]),
    ("lucia", "health", [0xE118_B47E, 0x9DCA_FF51, LUCIA]),
    ("lucia", "stamina", [0xE118_B47E, 0xBCE5_4899, LUCIA]),
    ("lucia", "melee", [0xE118_B47E, 0x5370_CE85, LUCIA]),
    ("lucia", "special", [0xE118_B47E, 0x3FCF_821A, LUCIA]),
    ("lucia", "workouts", [0x166B_BB86, 0, LUCIA]),
    ("progress", "challenges", [0xA1A4_B648, 0, STORY]),
    ("progress", "collected", [0x845A_CAE3, 0xEBAB_E709, STORY]),
    ("progress", "animals", [0x7AFE_7032, 0x75FA_4D0C, STORY]),
    ("progress", "vehicles", [0x7AFE_7032, 0x74B3_1BE3, STORY]),
    ("progress", "weapons", [0x7AFE_7032, 0x803E_392C, STORY]),
    ("counters", "arrests", [0x91F9_A755, 0, STORY]),
    ("counters", "kills", [0x9752_184E, 0, STORY]),
    ("counters", "topSpeed", [0xEA5D_9FF6, 0, STORY]),
    // Milliseconds played: as each of the two, and in all. Compared with the title's own page of
    // statistics on 22.12.2026: 3:47:42, 0:01:56 and 3:49:39.
    ("jason", "played", [0xFCF3_7417, 0, JASON]),
    ("lucia", "played", [0xFCF3_7417, 0, LUCIA]),
    ("counters", "played", [0xFCF3_7417, 0, STORY]),
];

/// In the title's manager of statistics: their table, which `kind` takes; how many groups it has,
/// how many statistics it holds and where the groups start; the mode the title is in and the
/// character played; and a byte that shuts the table. While that is not 0, or none are held, the
/// title's own lookup finds nothing.
const TABLE: usize = 0x08;
const GROUPS: usize = 0x18;
const HELD: usize = 0x1C;
const FIRST: usize = 0x20;
const MODE: usize = 0x6C;
const PLAYED: usize = 0x70;
const SHUT: usize = 0x85;
/// The bytes of the manager read at once.
const MANAGER: usize = 0x88;
/// A group of the table: sixteen bytes, 0x80 where the place is empty, then sixteen places of 0x18
/// bytes, a statistic's name and at +0x10 the object that holds it.
const GROUP: usize = 0x190;
/// The probe reads no table of more groups than this.
const MOST_GROUPS: usize = 1 << 16;

/// In the object of the two characters' relationship: its value, 0 to 100, and a byte that is not 0
/// while the title has it switched off.
const PAIR: usize = 0x17C;
const PAIR_OFF: usize = 0x190;
/// The bytes read from the value on.
const PAIR_BYTES: usize = 0x198 - PAIR;

/// Where the title's readers and globals are in memory (`larp_game::hooks::Character`).
#[derive(Debug, Clone, Copy)]
pub struct Addresses {
    pub ready: usize,
    pub kind: usize,
    pub whole: usize,
    pub real: usize,
    /// The readers of [`MONEY`]. None where the function is not the expected one: that sum is then not
    /// known.
    pub money: [Option<usize>; MONEY.len()],
    pub stats: usize,
    pub player: usize,
    pub relationship: usize,
    pub percents: [usize; 4],
}

static TITLE: OnceLock<Title> = OnceLock::new();
static START: LazyLock<Instant> = LazyLock::new(Instant::now);

/// Milliseconds since the first call, never 0.
fn now_ms() -> u64 {
    START.elapsed().as_millis() as u64 + 1
}

/// Starts keeping the figures in the folder `dir`, marked with `build`, the first 16 digits of the
/// executable's hash.
///
/// # Safety
/// `at` is from the table of the very image that is mapped, which stays mapped, and the entry of
/// each function in it was compared.
pub unsafe fn install(at: Addresses, build: &str, dir: PathBuf) {
    const SWITCH: &str = "LARP_CHARACTER_MONEY";
    let money = std::env::var_os(SWITCH).is_none() || larp_core::switch::on(SWITCH);
    let probe = larp_core::switch::on("LARP_CHARACTER_PROBE");
    let (to, messages) = sync_channel(8);
    let mut keeper = Keeper::new(dir, build, probe);
    let thread = std::thread::Builder::new()
        .name("larp-character".to_owned())
        .spawn(move || {
            for message in messages {
                keeper.hear(message);
            }
        });
    if let Err(e) = thread {
        tracing::warn!("character: no thread to keep the figures: {e}");
        return;
    }
    // SAFETY: by the contract.
    let title = unsafe { Title::new(at, money, probe, to) };
    if TITLE.set(title).is_err() {
        return;
    }
    tracing::info!("character: the story's figures are kept for the launcher");
    if probe {
        let expected = at.money.map(|f| f.is_some());
        tracing::info!(
            "character probe: the four functions of the statistics are as expected, those of the money \
             ({}): {expected:?}",
            MONEY.join(", ")
        );
    }
}

/// After each frame of the game in play, on the title's update thread: reads the figures when they
/// are due. The title's code is the caller, so nothing from here on may panic, and only the readers
/// of the money may wait: for the title's lock.
pub fn ticked() {
    if let Some(title) = TITLE.get() {
        title.ticked(now_ms());
    }
}

/// The title wrote `changes` to its container `name`. Called with the saves' lock held, on any
/// thread of the title's: the save's header is taken apart and passed on, nothing more.
pub(crate) fn saved(name: &str, changes: &[(String, Option<Vec<u8>>)]) {
    if let Some(title) = TITLE.get() {
        title.saved(name, changes);
    }
}

/// The title read `blobs` of its container `name`. Called as [`saved`] is.
pub(crate) fn loaded(name: &str, blobs: &[(String, Vec<u8>)]) {
    if let Some(title) = TITLE.get() {
        title.loaded(name, blobs);
    }
}

type Ready = extern "system" fn() -> u8;
type Kind = extern "system" fn(usize, *const Stat) -> u8;
type Whole = extern "system" fn(usize, *const Stat) -> i64;
type Real = extern "system" fn(usize, *const Stat) -> f32;
type Money = extern "system" fn() -> u64;

/// The title's readers, and the way to the thread that keeps what they say.
struct Title {
    at: Addresses,
    ready: Ready,
    kind: Kind,
    whole: Whole,
    real: Real,
    /// None where they are left out: these take a lock of the title's.
    money: [Option<Money>; MONEY.len()],
    pace: Pace,
    to: SyncSender<Message>,
    probe: bool,
    /// The probe has yet to read the whole table.
    table_due: AtomicBool,
}

/// What the writing thread is told.
enum Message {
    /// The game runs again after a stop, or for the first time.
    Gap,
    /// The title wrote this save, and its last frame before that was at this time.
    Saved(Key, u64),
    Loaded(Key),
    Snapshot(Box<Snapshot>),
    /// The probe's table.
    Table(Vec<Entry>),
}

impl Title {
    /// # Safety
    /// As for [`install`].
    unsafe fn new(at: Addresses, money: bool, probe: bool, to: SyncSender<Message>) -> Title {
        use std::mem::transmute;
        // SAFETY: by the contract, each address is that of a function of this type.
        unsafe {
            let readers = at
                .money
                .map(|f| f.filter(|_| money).map(|f| transmute::<usize, Money>(f)));
            Title {
                at,
                ready: transmute::<usize, Ready>(at.ready),
                kind: transmute::<usize, Kind>(at.kind),
                whole: transmute::<usize, Whole>(at.whole),
                real: transmute::<usize, Real>(at.real),
                money: readers,
                pace: Pace::new(),
                to,
                probe,
                table_due: AtomicBool::new(probe),
            }
        }
    }

    /// Passes `message` on, or drops it if the writing thread is far behind: the title never waits.
    fn tell(&self, message: Message) {
        let _ = self.to.try_send(message);
    }

    fn ticked(&self, now: u64) {
        let (stood, due) = self.pace.frame(now);
        if stood {
            self.tell(Message::Gap);
        }
        if !due {
            return;
        }
        let Some(snapshot) = self.read(now) else {
            return;
        };
        self.tell(Message::Snapshot(Box::new(snapshot)));
        if self.table_due.load(Ordering::Relaxed)
            && let Some(table) = self.table()
        {
            self.table_due.store(false, Ordering::Relaxed);
            self.tell(Message::Table(table));
        }
    }

    fn saved(&self, name: &str, changes: &[(String, Option<Vec<u8>>)]) {
        let blob = |wanted: &str| {
            let (_, data) = changes.iter().find(|(name, _)| name == wanted)?;
            data.as_deref()
        };
        let (Some(slot), Some(header), Some(data)) = (slot(name), blob(HEADER), blob(DATA)) else {
            return;
        };
        let Some(key) = saved_key(slot, header, data) else {
            return;
        };
        self.tell(Message::Saved(key, self.pace.last.load(Ordering::Relaxed)));
        // Only now, so that the figures read for this save come behind the message about it.
        self.pace.wanted.store(true, Ordering::Release);
    }

    /// The title's list of saves reads their headers alone (title+0x28D1480), a load the data.
    /// Whether anything else of the title's reads a save's data is for the probe to show.
    fn loaded(&self, name: &str, blobs: &[(String, Vec<u8>)]) {
        let data = blobs.iter().find(|(name, _)| name == DATA);
        let (Some(slot), Some((_, data))) = (slot(name), data) else {
            return;
        };
        if let Some(key) = loaded_key(slot, data) {
            self.tell(Message::Loaded(key));
        }
    }

    /// The figures at the time `at`, if the title runs the story and has its statistics ready.
    fn read(&self, at: u64) -> Option<Snapshot> {
        let begun = Instant::now();
        let manager = pointer(self.at.stats)?;
        let head = peek::<MANAGER>(manager)?;
        let (mode, played) = (u32_at(&head, MODE)?, u32_at(&head, PLAYED)?);
        if head.get(SHUT) != Some(&0) || u32_at(&head, HELD)? == 0 || mode != STORY {
            return None;
        }
        pointer(self.at.player)?;
        if (self.ready)() == 0 {
            return None;
        }
        let stats = STATS.map(|(_, _, stat)| self.figure(manager, stat));
        let [story, total, ..] = stats;
        let (story, total) = (percentage(story)?, percentage(total)?);
        let pair = pointer(self.at.relationship).and_then(|pair| peek::<PAIR_BYTES>(pair + PAIR));
        let money = self.money.map(|read| read.map(|read| read()));
        let sums = money.map(|sum| {
            i64::try_from(sum?)
                .ok()
                .filter(|sum| (0..=MOST).contains(sum))
        });
        let raw = self.probe.then(|| Raw {
            mode,
            played,
            pair,
            money,
            percents: self.at.percents.map(|at| peek(at).map(f32::from_le_bytes)),
            took: begun.elapsed().as_micros(),
        });
        Some(Snapshot {
            at,
            taken: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map_or(0, |d| d.as_secs()),
            story,
            total,
            stats,
            hero: match played {
                JASON => Some("jason"),
                LUCIA => Some("lucia"),
                _ => None,
            },
            relationship: pair.and_then(|pair| relationship(&pair)),
            money: sums,
            raw,
        })
    }

    /// What the statistics' `manager` says of `stat`. The type comes first: the readers say 0 of
    /// one that is not there.
    fn figure(&self, manager: usize, stat: Stat) -> Reading {
        let kind = (self.kind)(manager + TABLE, &stat);
        let whole = |least: i64| {
            let value = (self.whole)(manager, &stat);
            (least..=MOST)
                .contains(&value)
                .then_some(Figure::Whole(value))
        };
        let figure = match kind {
            // s32, s64; u8, u16, u32, u64; and the one real type. The rest are no numbers.
            1 | 9 => whole(-MOST),
            5..=8 => whole(0),
            2 => Some((self.real)(manager, &stat))
                .filter(|v| v.is_finite())
                .map(Figure::Real),
            _ => None,
        };
        (kind, figure)
    }

    /// Every statistic the title has, for the probe: the table walked as the title walks it itself
    /// (title+0x11D9B40).
    fn table(&self) -> Option<Vec<Entry>> {
        let manager = pointer(self.at.stats)?;
        let head = peek::<MANAGER>(manager)?;
        let groups = u32_at(&head, GROUPS)? as usize;
        if groups > MOST_GROUPS {
            return None;
        }
        let mut table = vec![0_u8; groups * GROUP];
        if !copy(u64_at(&head, FIRST)? as usize, &mut table) {
            return None;
        }
        let mut entries = Vec::new();
        for group in table.chunks_exact(GROUP) {
            for i in (0..16_usize).filter(|i| group.get(*i) != Some(&0x80)) {
                let at = 16 + i * 0x18;
                let (Some(name), Some(which), Some(whose), Some(object)) = (
                    u32_at(group, at),
                    u32_at(group, at + 4),
                    u32_at(group, at + 8),
                    u64_at(group, at + 0x10),
                ) else {
                    continue;
                };
                let object = Some(object as usize).filter(|object| plausible(*object));
                let Some([flags]) = object.and_then(|object| peek::<1>(object + 0x17)) else {
                    continue;
                };
                // A place without a name is none of the title's statistics either.
                if name | which == 0 {
                    continue;
                }
                let stat = [name, which, whose];
                let reading = self.figure(manager, stat);
                entries.push(Entry {
                    stat,
                    reading,
                    shown: flags & 4 != 0,
                });
            }
        }
        Some(entries)
    }
}

/// When the figures are read, by the title's frames; times are [`now_ms`]'s.
struct Pace {
    /// The last frame, 0 before the first.
    last: AtomicU64,
    /// The end of the rest after a stop.
    settled: AtomicU64,
    next: AtomicU64,
    /// A save waits for figures: the next frame's are read.
    wanted: AtomicBool,
}

impl Pace {
    const fn new() -> Pace {
        Pace {
            last: AtomicU64::new(0),
            settled: AtomicU64::new(0),
            next: AtomicU64::new(0),
            wanted: AtomicBool::new(false),
        }
    }

    /// A frame at `now`: whether the game stood still before it, and whether the figures are due.
    fn frame(&self, now: u64) -> (bool, bool) {
        let before = self.last.swap(now, Ordering::Relaxed);
        let stood = before == 0 || now.saturating_sub(before) > STOP_MS;
        if stood {
            self.settled.store(now + SETTLE_MS, Ordering::Relaxed);
        }
        let due = self.wanted.load(Ordering::Acquire) || now >= self.next.load(Ordering::Relaxed);
        let due = due && now >= self.settled.load(Ordering::Relaxed);
        if due {
            self.wanted.store(false, Ordering::Relaxed);
            self.next.store(now + EVERY_MS, Ordering::Relaxed);
        }
        (stood, due)
    }
}

/// Whether `at` can be an address of the title's: in the process's half, past the 64 KiB at the
/// bottom of it that are never memory.
fn plausible(at: usize) -> bool {
    (0x1_0000..1 << 47).contains(&at)
}

/// Copies the memory at `at` into `to`, all of it or false. The kernel copies: where there is no
/// memory it says so, and a plain read would fault.
fn copy(at: usize, to: &mut [u8]) -> bool {
    use windows_sys::Win32::System::Diagnostics::Debug::ReadProcessMemory;
    use windows_sys::Win32::System::Threading::GetCurrentProcess;
    if !plausible(at) {
        return false;
    }
    let mut done = 0;
    // SAFETY: writes at most `to.len()` bytes into `to`; the kernel checks what it reads.
    let ok = unsafe {
        ReadProcessMemory(
            GetCurrentProcess(),
            at as *const c_void,
            to.as_mut_ptr().cast(),
            to.len(),
            &mut done,
        )
    };
    ok != 0 && done == to.len()
}

/// The `N` bytes at `at`, if there is memory.
fn peek<const N: usize>(at: usize) -> Option<[u8; N]> {
    let mut bytes = [0; N];
    copy(at, &mut bytes).then_some(bytes)
}

/// The pointer the title keeps at `at`, if it can be one to an object.
fn pointer(at: usize) -> Option<usize> {
    let to = usize::from_le_bytes(peek(at)?);
    (plausible(to) && to.is_multiple_of(8)).then_some(to)
}

fn u32_at(bytes: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_le_bytes(*bytes.get(at..)?.first_chunk()?))
}

fn u64_at(bytes: &[u8], at: usize) -> Option<u64> {
    Some(u64::from_le_bytes(*bytes.get(at..)?.first_chunk()?))
}

/// A number of the title's.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Figure {
    Whole(i64),
    Real(f32),
}

impl fmt::Display for Figure {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Figure::Whole(v) => write!(f, "{v}"),
            Figure::Real(v) => write!(f, "{v}"),
        }
    }
}

/// A statistic's type in the title, 0 where it has none of that name, and its number, if it is one
/// the launcher's files can have.
type Reading = (u8, Option<Figure>);

/// One statistic of the title's table: `shown` is the bit by which the title picks those it tells
/// the player.
struct Entry {
    stat: Stat,
    reading: Reading,
    shown: bool,
}

/// A percentage among the statistics: a real number from 0 to 100, give or take a rounding.
fn percentage(reading: Reading) -> Option<f32> {
    match reading {
        (_, Some(Figure::Real(v))) if (-0.01..=100.01).contains(&v) => Some(v.clamp(0.0, 100.0)),
        _ => None,
    }
}

/// How Jason and Lucia get on, 0 to 100, from the bytes at [`PAIR`] of their object.
fn relationship(pair: &[u8]) -> Option<u32> {
    let off = *pair.get(PAIR_OFF - PAIR)? != 0;
    u32_at(pair, 0).filter(|value| !off && *value <= 100)
}

/// The sums of the character played, by their keys in the launcher's file.
pub const MONEY: [&str; 4] = ["cash", "bank", "stash", "all"];

/// What the title said at one moment.
#[derive(Clone, Debug)]
struct Snapshot {
    /// When, by [`now_ms`] and in Unix seconds.
    at: u64,
    taken: u64,
    /// Percentages.
    story: f32,
    total: f32,
    /// Each of [`STATS`].
    stats: [Reading; STATS.len()],
    /// The character played, whose the money is.
    hero: Option<&'static str>,
    relationship: Option<u32>,
    money: [Option<i64>; MONEY.len()],
    /// With the probe on.
    raw: Option<Raw>,
}

/// What only the probe logs of a reading.
#[derive(Clone, Debug)]
struct Raw {
    mode: u32,
    played: u32,
    pair: Option<[u8; PAIR_BYTES]>,
    money: [Option<u64>; MONEY.len()],
    percents: [Option<f32>; 4],
    /// How long the reading took, in microseconds.
    took: u128,
}

/// `value` as JSON has it, null for none.
fn json<T: fmt::Display>(value: Option<T>) -> String {
    value.map_or_else(|| "null".to_owned(), |value| value.to_string())
}

impl Snapshot {
    /// The part of the launcher's file that is about the game, from `"hero"` on.
    fn figures(&self) -> String {
        let money = MONEY.iter().zip(self.money);
        let money: Vec<_> = money.map(|(key, sum)| format!("\"{key}\":{}", json(sum))).collect();
        format!(
            "\"hero\":{},\"story\":{},\"total\":{},\"relationship\":{},{},{},\
             \"money\":{{{}}},{},{}",
            json(self.hero.map(|hero| format!("\"{hero}\""))),
            self.story,
            self.total,
            json(self.relationship),
            self.group("jason"),
            self.group("lucia"),
            money.join(","),
            self.group("progress"),
            self.group("counters"),
        )
    }

    /// `"name":{"key":13,...}`: the statistics of one group.
    fn group(&self, name: &str) -> String {
        let mut pairs = Vec::new();
        for ((group, key, _), (_, figure)) in STATS.iter().zip(&self.stats) {
            if *group == name {
                pairs.push(format!("\"{key}\":{}", json(*figure)));
            }
        }
        format!("\"{name}\":{{{}}}", pairs.join(","))
    }

    /// The probe's lines, one for each thing read, in an order that never changes.
    fn lines(&self, raw: &Raw) -> Vec<String> {
        let mut lines = Vec::new();
        for ((group, key, _), (kind, figure)) in STATS.iter().zip(&self.stats) {
            lines.push(format!("{group}.{key} type={kind} value={}", json(*figure)));
        }
        let names = ["story", "studied", "collected", "challenges"];
        for (name, percent) in names.into_iter().zip(raw.percents) {
            lines.push(format!(
                "the title's own percentage of {name}: {}",
                json(percent)
            ));
        }
        let money = MONEY.iter().zip(raw.money);
        let money: Vec<_> = money.map(|(key, sum)| format!("{key} {}", json(sum))).collect();
        lines.push(format!("money: {}", money.join(", ")));
        lines.push(format!(
            "mode {:08X}, character played {:08X}",
            raw.mode, raw.played
        ));
        let mut line = "relationship".to_owned();
        match &raw.pair {
            Some(pair) => {
                for at in [0x17C, 0x180, 0x184, 0x188, 0x18C, 0x194] {
                    let word = u32_at(pair, at - PAIR).map(|word| word as i32);
                    let _ = write!(line, " +{at:X}={}", json(word));
                }
                for at in [0x190, 0x191] {
                    let _ = write!(line, " +{at:X}={}", json(pair.get(at - PAIR)));
                }
            }
            None => line.push_str(": no object"),
        }
        lines.push(line);
        lines
    }
}

/// One of the launcher's files, version 1 of their form: a JSON object on one line.
fn text(build: &str, from: &str, key: Option<&Key>, taken: u64, figures: &str) -> String {
    let save = key.map(|key| {
        let Key {
            slot, time, hash, ..
        } = key;
        format!("{{\"slot\":\"{slot}\",\"time\":{time},\"hash\":\"{hash:08x}\"}}")
    });
    format!(
        "{{\"version\":1,\"build\":\"{build}\",\"taken\":{taken},\"from\":\"{from}\",\
         \"save\":{},{figures}}}",
        json(save)
    )
}

/// The two blobs of a save.
const HEADER: &str = "Save Game Header";
const DATA: &str = "Save Game Data";

/// The container's name if it is a slot of the story's saves: `SARC0015`, 15 the autosave's.
fn slot(name: &str) -> Option<&str> {
    let digits = name.strip_prefix("SARC")?;
    (digits.len() == 4 && digits.bytes().all(|b| b.is_ascii_digit())).then_some(name)
}

/// One save, by the open part of it.
#[derive(Clone, Debug, PartialEq)]
struct Key {
    slot: String,
    /// When it was made, in Unix seconds, and the hash of its data: the name of its figures.
    time: u64,
    hash: u32,
    /// The story's percentage, or the whole game's once the story is done.
    story: f32,
    /// The story's percentage and the whole game's in seven bits each ([`pack`]).
    story_bits: u32,
    total_bits: u32,
}

impl Key {
    /// Of a save's data, whose first 0x170 bytes are open. The hash is not among them.
    fn of(slot: &str, data: &[u8]) -> Option<Key> {
        if !data.starts_with(b"ASAV") || u32_at(data, 4)? != 2 {
            return None;
        }
        let word = u32_at(data, 0x154)?;
        let key = Key {
            slot: slot.to_owned(),
            time: u64_at(data, 0x20)?,
            hash: 0,
            story: f32::from_bits(u32_at(data, 0x158)?),
            story_bits: (word >> 18) & 0x7F,
            total_bits: word >> 25,
        };
        (key.story.is_finite() && key.time <= MOST as u64).then_some(key)
    }

    fn file(&self) -> String {
        format!("{}-{:08x}.json", self.time, self.hash)
    }
}

impl fmt::Display for Key {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} {}-{:08x}", self.slot, self.time, self.hash)
    }
}

/// The save the title writes, if its header is of this data.
fn saved_key(slot: &str, header: &[u8], data: &[u8]) -> Option<Key> {
    let key = Key {
        hash: u32_at(header, 8)?,
        ..Key::of(slot, data)?
    };
    let of_it = header.len() == 0x128
        && u32_at(header, 0)? == 6
        && u32_at(header, 4)? as usize == data.len()
        && u64_at(header, 0x10)? == key.time
        && u32_at(header, 0x18)? == u32_at(data, 0x154)?;
    of_it.then_some(key)
}

/// The save the title loads, of which it reads the data alone.
fn loaded_key(slot: &str, data: &[u8]) -> Option<Key> {
    let key = Key::of(slot, data)?;
    Some(Key {
        hash: hash(data),
        ..key
    })
}

/// The hash of a save's data as the title takes it: Jenkins's one-at-a-time, the bytes signed.
fn hash(data: &[u8]) -> u32 {
    let mut h = 0u32;
    for &b in data {
        h = h.wrapping_add(b as i8 as u32);
        h = h.wrapping_add(h << 10);
        h ^= h >> 6;
    }
    h = h.wrapping_add(h << 3);
    h ^= h >> 11;
    h.wrapping_add(h << 15)
}

/// A percentage in seven bits, as the title packs it for a save's header: 127 is all of it, and
/// nothing less is rounded up to that.
fn pack(percent: f32) -> u32 {
    let percent = percent.clamp(0.0, 100.0);
    if percent > 99.9995 {
        127
    } else {
        ((percent * 1.27 + 0.5) as u32).min(126)
    }
}

/// The percentage of `s` that the title writes as the exact one of the save `key`.
fn exact(s: &Snapshot, key: &Key) -> f32 {
    if key.story_bits == 127 {
        s.total
    } else {
        s.story
    }
}

/// Whether the figures `s` can be those of the save `key`: its header has both percentages.
fn agrees(s: &Snapshot, key: &Key) -> bool {
    (exact(s, key) - key.story).abs() < 0.01
        && pack(s.story).abs_diff(key.story_bits) <= 1
        && pack(s.total).abs_diff(key.total_bits) <= 1
}

/// A save that has no figures yet.
struct Waiting {
    key: Key,
    tries: u8,
    /// The game has stood still since: what it says now is of the save it loaded.
    gap: bool,
}

/// The writing thread's side: which save the figures belong to, and the files.
struct Keeper {
    dir: PathBuf,
    build: String,
    /// The last figures read since the game last stood still.
    last: Option<Box<Snapshot>>,
    saving: Option<Waiting>,
    loading: Option<Waiting>,
    /// Since the game last stood still a save was read, and then another read or written: not
    /// every save the title reads is the one it loads, so none of these gets figures.
    unsure: bool,
    /// The figures in `now.json`, and when they were read.
    live: Option<(String, u64)>,
    /// The last write failed, which is said once.
    failed: bool,
    probe: Option<Probe>,
    /// The lines logged, for the tests.
    #[cfg(test)]
    said: Vec<String>,
}

/// The probe's last lines, and its longest reading in microseconds.
#[derive(Default)]
struct Probe {
    lines: Vec<String>,
    longest: u128,
}

impl Keeper {
    fn new(dir: PathBuf, build: &str, probe: bool) -> Keeper {
        Keeper {
            dir,
            build: build.to_owned(),
            last: None,
            saving: None,
            loading: None,
            unsure: false,
            live: None,
            failed: false,
            probe: probe.then(Probe::default),
            #[cfg(test)]
            said: Vec::new(),
        }
    }

    fn hear(&mut self, message: Message) {
        match message {
            // The stop may be the pause menu a save was just made from: that one goes on waiting.
            Message::Gap => {
                if self.probe.is_some() {
                    tracing::info!("character probe: the game goes on after a stop");
                }
                self.last = None;
                if std::mem::take(&mut self.unsure) {
                    self.loading = None;
                    self.say("which save was loaded is not certain: nothing kept".to_owned());
                } else if let Some(loading) = &mut self.loading {
                    loading.gap = true;
                }
            }
            Message::Saved(key, ticked) => self.saved(key, ticked),
            // The title reads a save ahead of its loading screen: until the game has stood still,
            // what is read is of the state before it.
            Message::Loaded(key) => {
                self.compare("read", &key, self.last.as_deref());
                self.saving = None;
                let other = |read: &Waiting| !read.gap && read.key != key;
                self.unsure |= self.loading.as_ref().is_some_and(other);
                self.loading = Some(Waiting {
                    key,
                    tries: 0,
                    gap: false,
                });
            }
            Message::Snapshot(s) => self.snapshot(s),
            Message::Table(entries) => self.table(entries),
        }
    }

    /// The title wrote the save `key`, its last frame before that at `ticked`. The last figures are
    /// kept for it at once, as the game may end or stand still from here on, and fresh ones over
    /// them as soon as there are any: an autosave comes right upon what it is for.
    fn saved(&mut self, key: Key, ticked: u64) {
        self.compare("written", &key, self.last.as_deref());
        self.unsure |= self.loading.take().is_some_and(|read| !read.gap);
        if let Some(last) = self.last.take() {
            if ticked.saturating_sub(last.at) <= RECENT_MS && agrees(&last, &key) {
                self.keep(&key, &last, "save");
            }
            self.last = Some(last);
        }
        self.saving = Some(Waiting {
            key,
            tries: 0,
            gap: false,
        });
    }

    fn snapshot(&mut self, s: Box<Snapshot>) {
        self.probe(&s);
        if let Some(waiting) = self.saving.take() {
            self.saving = self.bind(waiting, &s, "save");
        } else if let Some(waiting) = self.loading.take_if(|loading| loading.gap) {
            self.loading = self.bind(waiting, &s, "load");
        }
        let figures = s.figures();
        let told = |(live, at): &(String, u64)| *live == figures || s.at < at + EVERY_MS;
        if !self.live.as_ref().is_some_and(told) {
            let text = text(&self.build, "now", None, s.taken, &figures);
            if self.write(NOW, &text, 1) {
                self.live = Some((figures, s.at));
            }
        }
        self.last = Some(s);
    }

    /// Keeps the figures `s` for the save that waits, if they are its own; else it waits on, for
    /// [`TRIES`] readings in all.
    fn bind(&mut self, mut waiting: Waiting, s: &Snapshot, from: &str) -> Option<Waiting> {
        let key = &waiting.key;
        self.compare("waiting", key, Some(s));
        if agrees(s, key) {
            let kept = self.dir.join(key.file());
            if from == "save" || !kept.exists() {
                self.keep(key, s, from);
            } else if self.probe.is_some() {
                // What was kept at the save itself is nearer to it than what is read after a load.
                let kept = std::fs::read_to_string(kept).unwrap_or_default();
                let changed = differences(&kept, &s.figures());
                tracing::info!("character probe: {key} had figures, changed since: {changed:?}");
            }
            return None;
        }
        if waiting.tries == 0 {
            self.say(format!(
                "the save says {} and {}, the title's counters {} and {}: nothing kept",
                key.story,
                key.total_bits,
                exact(s, key),
                pack(s.total)
            ));
        }
        waiting.tries += 1;
        (waiting.tries < TRIES).then_some(waiting)
    }

    fn keep(&mut self, key: &Key, s: &Snapshot, from: &str) {
        let text = text(&self.build, from, Some(key), s.taken, &s.figures());
        if self.write(&key.file(), &text, 5) {
            self.say(format!("figures of {key} kept ({from})"));
        }
    }

    /// Puts `text` into the folder as the file `name`, whole or not at all: under another name
    /// first. The launcher may be reading the old one, hence up to `tries` times.
    fn write(&mut self, name: &str, text: &str, tries: u32) -> bool {
        let new = self.dir.join(format!("{name}.new"));
        let mut result = Ok(());
        for i in 0..tries {
            if i > 0 {
                std::thread::sleep(Duration::from_millis(100));
            }
            result = std::fs::create_dir_all(&self.dir)
                .and_then(|()| std::fs::write(&new, text))
                .and_then(|()| std::fs::rename(&new, self.dir.join(name)));
            if result.is_ok() {
                break;
            }
        }
        if let Err(e) = &result
            && !self.failed
        {
            tracing::warn!("character: {name} not written: {e}");
        }
        self.failed = result.is_err();
        !self.failed
    }

    fn say(&mut self, line: String) {
        tracing::info!("character: {line}");
        #[cfg(test)]
        self.said.push(line);
    }

    /// With the probe on: how the figures `s` compare with the save `key`, just written, just read
    /// or waiting.
    fn compare(&self, what: &str, key: &Key, s: Option<&Snapshot>) {
        if self.probe.is_none() {
            return;
        }
        let figures = s.map_or_else(
            || "no figures yet".to_owned(),
            |s| {
                let agree = if agrees(s, key) {
                    "agree"
                } else {
                    "do not agree"
                };
                let (story, total) = (pack(s.story), pack(s.total));
                format!(
                    "figures say {} ({story}) and {} ({total}): they {agree}",
                    s.story, s.total
                )
            },
        );
        tracing::info!(
            "character probe: {key} {what}, its header says {} ({}) and ({}); {figures}",
            key.story,
            key.story_bits,
            key.total_bits
        );
    }

    /// With the probe on: what changed since the last reading, and how long this one took.
    fn probe(&mut self, s: &Snapshot) {
        let (Some(probe), Some(raw)) = (&mut self.probe, &s.raw) else {
            return;
        };
        let lines = s.lines(raw);
        for (i, line) in lines.iter().enumerate() {
            if probe.lines.get(i) != Some(line) {
                tracing::info!("character probe: {line}");
            }
        }
        probe.lines = lines;
        probe.longest = probe.longest.max(raw.took);
        tracing::info!(
            "character probe: read in {} us, at most {} us",
            raw.took,
            probe.longest
        );
    }

    /// The probe's `probe.txt`: `D3526971.00000000.5B5EEFFE type=2 shown=1 value=7.35`.
    fn table(&mut self, mut entries: Vec<Entry>) {
        entries.sort_by_key(|entry| entry.stat);
        let mut text = String::new();
        for Entry {
            stat: [name, which, whose],
            reading: (kind, figure),
            shown,
        } in &entries
        {
            let (shown, value) = (u8::from(*shown), json(*figure));
            let _ = writeln!(
                text,
                "{name:08X}.{which:08X}.{whose:08X} type={kind} shown={shown} value={value}"
            );
        }
        if self.write("probe.txt", &text, 5) {
            tracing::info!(
                "character probe: {} statistics written to probe.txt",
                entries.len()
            );
        }
    }
}

/// The figures that differ between two of the launcher's files or their [`Snapshot::figures`], as
/// `jason.muscle 13 -> 14`.
fn differences(old: &str, new: &str) -> Vec<String> {
    // Both have the same keys in the same order.
    let pairs = flat(old).into_iter().zip(flat(new));
    pairs
        .filter(|(a, b)| a != b)
        .map(|((name, a), (_, b))| format!("{name} {a} -> {b}"))
        .collect()
}

/// The figures in the text of a file, each with its group: `jason.muscle` and `13`.
fn flat(text: &str) -> Vec<(String, String)> {
    let figures = text.find("\"hero\"").map_or("", |at| &text[at..]);
    let mut pairs = Vec::new();
    let mut group = String::new();
    for part in figures.split(',') {
        // `"jason":{"muscle":13` opens a group, `"workouts":4}` closes it.
        let (opened, pair) = part.split_once('{').unwrap_or(("", part));
        if !opened.is_empty() {
            group = format!("{}.", opened.trim_end_matches(':').trim_matches('"'));
        }
        if let Some((key, value)) = pair.split_once(':') {
            let value = value.trim_end_matches('}').trim_matches('"');
            pairs.push((
                format!("{group}{}", key.trim_matches('"')),
                value.to_owned(),
            ));
        }
        if pair.ends_with('}') {
            group.clear();
        }
    }
    pairs
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::{Cell, RefCell};
    use std::collections::HashMap;
    use std::sync::mpsc::Receiver;

    const BUILD: &str = "b99f876b74d4a77f";

    /// A save's header and data as the title lays them out.
    fn blobs(time: u64, story: f32, total: f32) -> (Vec<u8>, Vec<u8>) {
        let word = ((pack(story) << 18) | (pack(total) << 25)).to_le_bytes();
        let mut data = vec![0xC5; 0x400];
        data[..12].copy_from_slice(b"ASAV\x02\0\0\0\x01\0\0\0");
        data[0x20..0x28].copy_from_slice(&time.to_le_bytes());
        data[0x154..0x158].copy_from_slice(&word);
        data[0x158..0x15C].copy_from_slice(&story.to_le_bytes());
        let mut header = vec![0; 0x128];
        header[..4].copy_from_slice(&6u32.to_le_bytes());
        header[4..8].copy_from_slice(&(data.len() as u32).to_le_bytes());
        header[8..12].copy_from_slice(&hash(&data).to_le_bytes());
        header[0x10..0x18].copy_from_slice(&time.to_le_bytes());
        header[0x18..0x1C].copy_from_slice(&word);
        (header, data)
    }

    #[test]
    fn a_save_is_named_by_its_header_and_by_its_data_alone() {
        let (header, data) = blobs(1_797_935_616, 10.89, 7.35);
        let key = saved_key("SARC0015", &header, &data).expect("a save");
        assert_eq!((key.story, key.story_bits, key.total_bits), (10.89, 14, 9));
        assert_eq!(key.file(), format!("1797935616-{:08x}.json", hash(&data)));
        assert_eq!(loaded_key("SARC0015", &data), Some(key));

        // Another version, another length, another time, another save's word, a header cut short.
        for (at, byte) in [(0, 7), (4, 1), (0x10, 1), (0x1B, 0xFF)] {
            let mut other = header.clone();
            other[at] = byte;
            assert_eq!(
                saved_key("SARC0015", &other, &data),
                None,
                "header byte {at:#x}"
            );
        }
        assert_eq!(saved_key("SARC0015", &header[..0x127], &data), None);
        for (at, byte) in [(0, b'B'), (4, 3)] {
            let mut other = data.clone();
            other[at] = byte;
            assert_eq!(loaded_key("SARC0015", &other), None, "data byte {at:#x}");
        }
        assert!((0..0x15C).all(|n| loaded_key("SARC0015", &data[..n]).is_none()));
    }

    #[test]
    fn the_hash_takes_bytes_as_signed() {
        assert_eq!(hash(b"muscle"), 0xBA36_579A);
        assert_eq!(hash(b"story000"), STORY);
        assert_eq!(hash(&[0x80, 0xFF, 1]), 0x495C_DB7E);
    }

    #[test]
    fn percentages_are_packed_as_the_title_packs_them() {
        let packed = [0.0, 0.99, 2.97, 6.93, 10.89, 99.999, 100.0].map(pack);
        assert_eq!(packed, [0, 1, 4, 9, 14, 126, 127]);
        assert_eq!([f32::NAN, -1.0, 101.0].map(pack), [0, 0, 127]);
    }

    /// Figures with one number that tells them apart, taken in the second `at`.
    fn snap(at: u64, story: f32, total: f32, muscle: i64) -> Snapshot {
        assert_eq!((STATS[2].0, STATS[2].1), ("jason", "muscle"));
        let mut stats = [(0, None); STATS.len()];
        stats[2] = (1, Some(Figure::Whole(muscle)));
        Snapshot {
            at,
            taken: at,
            story,
            total,
            stats,
            hero: None,
            relationship: None,
            money: [None; MONEY.len()],
            raw: None,
        }
    }

    fn figures(at: u64, story: f32, total: f32, muscle: i64) -> Message {
        Message::Snapshot(Box::new(snap(at, story, total, muscle)))
    }

    fn key(time: u64, story: f32, total: f32) -> Key {
        Key {
            slot: "SARC0015".to_owned(),
            time,
            hash: 0x0A1C_0F3E,
            story,
            story_bits: pack(story),
            total_bits: pack(total),
        }
    }

    /// A keeper with a folder of its own, by the test's `name`.
    fn keeper(name: &str) -> Keeper {
        let folder = format!("larp-character-{}-{name}", std::process::id());
        let dir = std::env::temp_dir().join(folder);
        let _ = std::fs::remove_dir_all(&dir);
        Keeper::new(dir, BUILD, false)
    }

    /// What the file `name` says, nothing if there is none.
    fn kept(k: &Keeper, name: &str) -> String {
        std::fs::read_to_string(k.dir.join(name)).unwrap_or_default()
    }

    fn done(k: Keeper) {
        std::fs::remove_dir_all(k.dir).unwrap();
    }

    #[test]
    fn a_finished_story_is_compared_by_the_whole_games_percentage() {
        let save = |exact: f32| Key {
            story: exact,
            ..key(exact as u64, 100.0, exact)
        };
        let (mut k, other, own) = (keeper("finished"), save(90.0), save(80.0));
        assert_eq!(
            (own.story, own.story_bits, own.total_bits),
            (80.0, 127, 102)
        );
        k.hear(figures(1_000, 100.0, 80.0, 30));
        k.hear(Message::Saved(other.clone(), 1_500));
        assert_eq!(kept(&k, &other.file()), "");
        k.hear(Message::Saved(own.clone(), 1_500));
        assert!(kept(&k, &own.file()).contains("\"story\":100,\"total\":80,"));
        done(k);
    }

    #[test]
    fn an_autosave_gets_the_last_figures_and_then_fresh_ones() {
        let (mut k, a) = (keeper("autosave"), key(1, 10.89, 7.1));
        k.hear(figures(1_000, 10.89, 7.1, 13));
        k.hear(Message::Saved(a.clone(), 4_000));
        assert!(kept(&k, &a.file()).contains("\"muscle\":13"));
        k.hear(figures(4_100, 10.89, 7.1, 14));
        assert!(kept(&k, &a.file()).contains("\"muscle\":14"));
        // It has them now: the next are not its own.
        k.hear(figures(9_100, 10.89, 7.1, 15));
        assert!(kept(&k, &a.file()).contains("\"muscle\":14"));
        assert_eq!(k.said[0], "figures of SARC0015 1-0a1c0f3e kept (save)");
        // Nothing is left of the writing.
        let files = std::fs::read_dir(&k.dir)
            .unwrap()
            .map(|file| file.unwrap().file_name());
        let mut files: Vec<_> = files.collect();
        files.sort();
        assert_eq!(files, ["1-0a1c0f3e.json", NOW]);
        done(k);
    }

    #[test]
    fn a_mission_done_between_two_readings_waits_for_the_next() {
        let (mut k, a) = (keeper("mission"), key(1, 10.89, 7.1));
        k.hear(figures(1_000, 9.9, 6.3, 13));
        k.hear(Message::Saved(a.clone(), 4_000));
        assert_eq!(kept(&k, &a.file()), "");
        k.hear(figures(4_100, 10.89, 7.1, 13));
        assert!(kept(&k, &a.file()).contains("\"from\":\"save\""));
        done(k);
    }

    #[test]
    fn a_save_from_the_pause_menu_waits_through_the_pause() {
        let (mut k, a) = (keeper("pause"), key(1, 10.89, 7.1));
        k.hear(figures(1_000, 10.89, 7.1, 13));
        k.hear(Message::Saved(a.clone(), 3_000));
        assert!(kept(&k, &a.file()).contains("\"taken\":1000,"));
        k.hear(Message::Gap);
        k.hear(figures(70_000, 10.89, 7.1, 13));
        assert!(kept(&k, &a.file()).contains("\"taken\":70000,"));
        done(k);
    }

    #[test]
    fn figures_too_old_for_a_save_are_not_its_own() {
        let (mut k, a, b) = (keeper("old"), key(1, 10.89, 7.1), key(2, 10.89, 7.1));
        k.hear(figures(1_000, 10.89, 7.1, 13));
        k.hear(Message::Saved(a.clone(), 11_001));
        assert_eq!(kept(&k, &a.file()), "");
        k.hear(Message::Saved(b.clone(), 11_000));
        assert_ne!(kept(&k, &b.file()), "");
        done(k);
    }

    #[test]
    fn figures_of_another_state_are_never_kept() {
        let mut k = keeper("another");
        k.hear(Message::Saved(key(1, 50.0, 40.0), 0));
        for i in 0..20 {
            assert_eq!(
                k.saving.is_some(),
                i < u64::from(TRIES),
                "after {i} readings"
            );
            k.hear(figures(i * EVERY_MS, 10.89, 7.1, i as i64));
        }
        assert_eq!(kept(&k, &key(1, 50.0, 40.0).file()), "");
        let line = "the save says 50 and 51, the title's counters 10.89 and 9: nothing kept";
        assert_eq!(k.said, [line]);
        done(k);
    }

    #[test]
    fn a_loaded_save_waits_for_the_end_of_its_loading_screen() {
        let (mut k, b) = (keeper("loaded"), key(2, 10.89, 7.1));
        k.hear(Message::Loaded(b.clone()));
        k.hear(figures(1_000, 10.89, 7.1, 99));
        assert_eq!(kept(&k, &b.file()), "");
        k.hear(Message::Gap);
        k.hear(figures(60_000, 10.89, 7.1, 12));
        let text = kept(&k, &b.file());
        assert!(text.contains("\"muscle\":12") && text.contains("\"from\":\"load\""));
        done(k);
    }

    #[test]
    fn a_load_leaves_the_figures_of_the_save_as_they_were() {
        let (mut k, b) = (keeper("kept"), key(2, 2.97, 1.6));
        std::fs::create_dir_all(&k.dir).unwrap();
        std::fs::write(k.dir.join(b.file()), "kept at the save").unwrap();
        k.hear(Message::Loaded(b.clone()));
        k.hear(Message::Gap);
        k.hear(figures(1, 2.97, 1.6, 8));
        assert_eq!(kept(&k, &b.file()), "kept at the save");
        assert!(k.loading.is_none());
        done(k);
    }

    #[test]
    fn a_save_followed_by_a_load_does_not_get_the_loaded_figures() {
        let (mut k, a, b) = (keeper("both"), key(1, 10.89, 7.1), key(2, 10.89, 7.1));
        k.hear(Message::Saved(a.clone(), 0));
        k.hear(Message::Loaded(b.clone()));
        k.hear(Message::Gap);
        k.hear(figures(60_000, 10.89, 7.1, 5));
        assert_eq!(kept(&k, &a.file()), "");
        assert_ne!(kept(&k, &b.file()), "");
        done(k);
    }

    #[test]
    fn of_two_saves_read_before_the_game_goes_on_neither_gets_figures() {
        let (mut k, a, b) = (keeper("two"), key(1, 10.89, 7.1), key(2, 10.89, 7.1));
        for read in [&a, &b, &a] {
            k.hear(Message::Loaded(read.clone()));
        }
        k.hear(Message::Gap);
        k.hear(figures(60_000, 10.89, 7.1, 5));
        assert_eq!(kept(&k, &a.file()) + &kept(&k, &b.file()), "");
        let line = "which save was loaded is not certain: nothing kept";
        assert_eq!(k.said, [line]);
        // The next stop is another matter, and one save read twice is still one.
        for read in [&b, &b] {
            k.hear(Message::Loaded(read.clone()));
        }
        k.hear(Message::Gap);
        k.hear(figures(120_000, 10.89, 7.1, 6));
        assert!(kept(&k, &b.file()).contains("\"muscle\":6"));
        done(k);
    }

    #[test]
    fn a_save_read_while_the_game_went_on_is_no_sign_of_a_load() {
        let mut k = keeper("browsed");
        let [a, b, c] = [1, 2, 3].map(|time| key(time, 10.89, 7.1));
        k.hear(Message::Loaded(b.clone()));
        k.hear(Message::Saved(a, 0));
        k.hear(Message::Loaded(c.clone()));
        k.hear(Message::Gap);
        k.hear(figures(60_000, 10.89, 7.1, 5));
        assert_eq!(kept(&k, &b.file()) + &kept(&k, &c.file()), "");
        // One that waited through a stop and is given up for the next is none of these.
        k.hear(Message::Loaded(b.clone()));
        k.hear(Message::Gap);
        k.hear(Message::Loaded(c.clone()));
        k.hear(Message::Gap);
        k.hear(figures(120_000, 10.89, 7.1, 6));
        assert_eq!(kept(&k, &b.file()), "");
        assert!(kept(&k, &c.file()).contains("\"muscle\":6"));
        done(k);
    }

    #[test]
    fn the_running_game_is_written_when_it_changed() {
        let mut k = keeper("now");
        k.hear(figures(1, 1.0, 1.0, 1));
        let first = kept(&k, NOW);
        assert!(first.contains("\"from\":\"now\",\"save\":null,"));
        k.hear(figures(5_001, 1.0, 1.0, 1));
        assert_eq!(kept(&k, NOW), first);
        k.hear(figures(10_001, 1.0, 1.0, 2));
        assert!(kept(&k, NOW).contains("\"muscle\":2"));
        // A save's figures may come sooner than the file may change.
        k.hear(figures(10_100, 1.0, 1.0, 3));
        assert!(kept(&k, NOW).contains("\"muscle\":2"));
        k.hear(figures(15_100, 1.0, 1.0, 3));
        assert!(kept(&k, NOW).contains("\"muscle\":3"));
        done(k);
    }

    /// The figures of the launcher's example files.
    fn example() -> Snapshot {
        // Jason's nine, Lucia's nine, the progress and the counters.
        let numbers = [
            13, 20, 8, 50, 1, 1, 0, 0, 4, 9, 17, 11, 50, 1, 2, 0, 0, 2, 3, 0, 20, 15, 6, 1, 57,
        ];
        let mut s = snap(5, 10.89, 7.35, 0);
        for (reading, number) in s.stats.iter_mut().skip(2).zip(numbers) {
            *reading = (1, Some(Figure::Whole(number)));
        }
        s.stats[27] = (2, Some(Figure::Real(61.25)));
        for (reading, number) in s.stats[28..].iter_mut().zip([13_619_691, 116_787, 13_736_478]) {
            *reading = (8, Some(Figure::Whole(number)));
        }
        s.hero = Some("jason");
        s.relationship = Some(41);
        s.money = [Some(12_345), Some(7_000), Some(0), Some(19_345)];
        s
    }

    #[test]
    fn the_files_are_as_the_launcher_reads_them() {
        let mut s = example();
        let key = key(1_797_935_616, 10.89, 7.35);
        assert_eq!(
            text(BUILD, "save", Some(&key), 1_797_935_617, &s.figures()),
            r#"{"version":1,"build":"b99f876b74d4a77f","taken":1797935617,"from":"save","save":{"slot":"SARC0015","time":1797935616,"hash":"0a1c0f3e"},"hero":"jason","story":10.89,"total":7.35,"relationship":41,"jason":{"muscle":13,"cardio":20,"focus":8,"weight":50,"health":1,"stamina":1,"melee":0,"special":0,"workouts":4,"played":13619691},"lucia":{"muscle":9,"cardio":17,"focus":11,"weight":50,"health":1,"stamina":2,"melee":0,"special":0,"workouts":2,"played":116787},"money":{"cash":12345,"bank":7000,"stash":0,"all":19345},"progress":{"challenges":3,"collected":0,"animals":20,"vehicles":15,"weapons":6},"counters":{"arrests":1,"kills":57,"topSpeed":61.25,"played":13736478}}"#
        );
        (s.hero, s.relationship) = (Some("lucia"), None);
        s.money = [Some(800), None, None, None];
        (s.stats[19].1, s.stats[27].1) = (None, None);
        assert_eq!(
            text(BUILD, "now", None, 1_797_935_700, &s.figures()),
            r#"{"version":1,"build":"b99f876b74d4a77f","taken":1797935700,"from":"now","save":null,"hero":"lucia","story":10.89,"total":7.35,"relationship":null,"jason":{"muscle":13,"cardio":20,"focus":8,"weight":50,"health":1,"stamina":1,"melee":0,"special":0,"workouts":4,"played":13619691},"lucia":{"muscle":9,"cardio":17,"focus":11,"weight":50,"health":1,"stamina":2,"melee":0,"special":0,"workouts":null,"played":116787},"money":{"cash":800,"bank":null,"stash":null,"all":null},"progress":{"challenges":3,"collected":0,"animals":20,"vehicles":15,"weapons":6},"counters":{"arrests":1,"kills":57,"topSpeed":null,"played":13736478}}"#
        );
    }

    #[test]
    fn the_probe_names_what_a_load_changed() {
        let mut s = example();
        let old = text(BUILD, "save", Some(&key(1, 10.89, 7.35)), 1, &s.figures());
        assert!(differences(&old, &s.figures()).is_empty());
        s.hero = Some("lucia");
        s.stats[2].1 = Some(Figure::Whole(14));
        (s.money[3], s.stats[27].1) = (Some(9), None);
        let changed = [
            "hero jason -> lucia",
            "jason.muscle 13 -> 14",
            "money.all 19345 -> 9",
            "counters.topSpeed 61.25 -> null",
        ];
        assert_eq!(differences(&old, &s.figures()), changed);
    }

    #[test]
    fn the_probe_writes_the_titles_table() {
        let mut k = keeper("table");
        k.hear(Message::Table(vec![
            Entry {
                stat: STATS[1].2,
                reading: (2, Some(Figure::Real(7.35))),
                shown: true,
            },
            Entry {
                stat: STATS[25].2,
                reading: (3, None),
                shown: false,
            },
        ]));
        let table = "91F9A755.00000000.5B5EEFFE type=3 shown=0 value=null\n\
                     D3526971.00000000.5B5EEFFE type=2 shown=1 value=7.35\n";
        assert_eq!(kept(&k, "probe.txt"), table);
        done(k);
    }

    #[test]
    fn figures_are_due_every_five_seconds_and_for_a_save_but_not_right_after_a_stop() {
        let pace = Pace::new();
        let due = |frames: std::ops::Range<u64>| -> Vec<u64> {
            frames
                .step_by(16)
                .filter(|now| pace.frame(*now) == (false, true))
                .collect()
        };
        assert_eq!(pace.frame(1), (true, false));
        assert_eq!(due(17..20_000), [3_009, 8_017, 13_025, 18_033]);
        pace.wanted.store(true, Ordering::Release);
        assert_eq!(pace.frame(20_001), (false, true));
        assert_eq!(pace.frame(20_017), (false, false));
        // A loading screen.
        pace.wanted.store(true, Ordering::Release);
        assert_eq!(pace.frame(80_000), (true, false));
        assert_eq!(due(80_016..83_100), [83_008]);
    }

    #[test]
    fn the_relationship_is_a_number_to_100_unless_it_is_off() {
        let mut pair = [0; PAIR_BYTES];
        pair[0] = 41;
        assert_eq!(relationship(&pair), Some(41));
        assert_eq!(relationship(&pair[..4]), None);
        pair[PAIR_OFF - PAIR] = 1;
        assert_eq!(relationship(&pair), None);
        pair[PAIR_OFF - PAIR] = 0;
        pair[0] = 101;
        assert_eq!(relationship(&pair), None);
        pair[..4].fill(0xFF);
        assert_eq!(relationship(&pair), None);
    }

    #[test]
    fn memory_that_is_not_there_is_not_read() {
        assert_eq!(peek::<8>(0), None);
        // The last 64 KiB of a process's half are never memory either.
        assert_eq!(peek::<8>(0x7FFF_FFFF_0000), None);
        assert_eq!(peek::<8>(usize::MAX), None);
        let kept = [0x12_3458_usize, 0x12_3456, 8, 0];
        let read = [0, 1, 2, 3].map(|i| pointer(&raw const kept[i] as usize));
        assert_eq!(read, [Some(0x12_3458), None, None, None]);
    }

    thread_local! {
        /// The statistics of the mock title: type, whole number, real number.
        static SAYS: RefCell<HashMap<Stat, (u8, i64, f32)>> = RefCell::default();
        static IS_READY: Cell<bool> = const { Cell::new(true) };
        /// How often it was asked for money.
        static ASKED: Cell<u32> = const { Cell::new(0) };
    }

    fn says(stat: *const Stat) -> (u8, i64, f32) {
        // SAFETY: `Title::figure` passes a statistic of its own.
        let stat = unsafe { *stat };
        SAYS.with_borrow(|all| all.get(&stat).copied().unwrap_or_default())
    }

    extern "system" fn ready() -> u8 {
        u8::from(IS_READY.get())
    }
    extern "system" fn kind(_table: usize, stat: *const Stat) -> u8 {
        says(stat).0
    }
    extern "system" fn whole(_manager: usize, stat: *const Stat) -> i64 {
        says(stat).1
    }
    extern "system" fn real(_manager: usize, stat: *const Stat) -> f32 {
        says(stat).2
    }
    extern "system" fn cash() -> u64 {
        ASKED.set(ASKED.get() + 1);
        12_345
    }
    extern "system" fn bank() -> u64 {
        ASKED.set(ASKED.get() + 1);
        7_000
    }
    extern "system" fn stash() -> u64 {
        ASKED.set(ASKED.get() + 1);
        0
    }
    extern "system" fn all_money() -> u64 {
        ASKED.set(ASKED.get() + 1);
        1 << 60
    }

    /// As much of a title as [`Title`] looks at: the manager of its statistics, a group of their
    /// table and an object of one, the relationship's object, and its globals.
    #[repr(C, align(8))]
    struct Mock {
        manager: [u8; MANAGER],
        group: [u8; GROUP],
        object: [u8; 0x18],
        pair: [u8; 0x198],
        stats: usize,
        player: usize,
        relationship: usize,
        percent: f32,
    }

    fn put(bytes: &mut [u8], at: usize, value: u32) {
        bytes[at..at + 4].copy_from_slice(&value.to_le_bytes());
    }

    impl Mock {
        fn new() -> Box<Mock> {
            let mut mock = Box::new(Mock {
                manager: [0; MANAGER],
                group: [0; GROUP],
                object: [0; 0x18],
                pair: [0; 0x198],
                stats: 0,
                player: 0,
                relationship: 0,
                percent: 1.5,
            });
            mock.stats = mock.manager.as_ptr() as usize;
            mock.player = mock.stats;
            mock.relationship = mock.pair.as_ptr() as usize;
            put(&mut mock.manager, HELD, 1);
            put(&mut mock.manager, MODE, STORY);
            put(&mut mock.manager, PLAYED, LUCIA);
            put(&mut mock.pair, PAIR, 41);
            mock
        }

        fn title(&self, money: bool, probe: bool) -> (Title, Receiver<Message>) {
            let (to, messages) = sync_channel(8);
            let at = Addresses {
                ready: ready as *const () as usize,
                kind: kind as *const () as usize,
                whole: whole as *const () as usize,
                real: real as *const () as usize,
                money: [cash, bank, stash, all_money].map(|f| Some(f as *const () as usize)),
                stats: &raw const self.stats as usize,
                player: &raw const self.player as usize,
                relationship: &raw const self.relationship as usize,
                percents: [&raw const self.percent as usize; 4],
            };
            // SAFETY: the functions above, each of the type it is taken for.
            (unsafe { Title::new(at, money, probe, to) }, messages)
        }
    }

    #[test]
    fn the_title_is_read_only_while_its_story_runs() {
        SAYS.with_borrow_mut(|says| {
            says.insert(STATS[0].2, (2, 0, 10.89));
            says.insert(STATS[1].2, (2, 0, 7.35));
            // A whole number, a text, no number, more than a file can have, a signed one.
            says.insert(STATS[2].2, (1, 13, 0.0));
            says.insert(STATS[3].2, (3, 5, 5.0));
            says.insert(STATS[4].2, (2, 0, f32::NAN));
            says.insert(STATS[5].2, (8, -1, 0.0));
            says.insert(STATS[6].2, (9, -1, 0.0));
        });
        let s = Mock::new().title(true, true).0.read(5).expect("the story runs");
        assert_eq!(
            (s.at, s.story, s.total, s.hero),
            (5, 10.89, 7.35, Some("lucia"))
        );
        assert_eq!(s.relationship, Some(41));
        assert_eq!(s.money, [Some(12_345), Some(7_000), Some(0), None]);
        let whole = |v| Some(Figure::Whole(v));
        let expected = [
            (1, whole(13)),
            (3, None),
            (2, None),
            (8, None),
            (9, whole(-1)),
            (0, None),
        ];
        assert_eq!(s.stats[2..8], expected);
        let raw = s.raw.as_ref().expect("the probe is on");
        assert_eq!(
            (raw.mode, raw.money),
            (STORY, [Some(12_345), Some(7_000), Some(0), Some(1 << 60)])
        );
        assert_eq!(raw.percents, [Some(1.5); 4]);
        let lines = s.lines(raw);
        assert_eq!(lines[2], "jason.muscle type=1 value=13");
        let pair = "relationship +17C=41 +180=0 +184=0 +188=0 +18C=0 +194=0 +190=0 +191=0";
        assert_eq!(lines.last().map(String::as_str), Some(pair));

        let refused = |change: fn(&mut Mock)| {
            let mut mock = Mock::new();
            change(&mut mock);
            mock.title(true, true).0.read(5).is_none()
        };
        assert!(!refused(|_| {}));
        assert!(refused(|mock| mock.manager[SHUT] = 1));
        assert!(refused(|mock| mock.manager[HELD] = 0));
        assert!(refused(|mock| mock.manager[MODE] ^= 1));
        assert!(refused(|mock| mock.player = 0));
        assert!(refused(|mock| mock.stats = 0));
        // An address like any other, with no memory at it.
        assert!(refused(|mock| mock.stats = 0x7FFF_FFFF_0000));
        IS_READY.set(false);
        assert!(refused(|_| {}));
        IS_READY.set(true);
        // The whole game's percentage is a real number, or this is not the statistic it was.
        SAYS.with_borrow_mut(|says| says.insert(STATS[1].2, (1, 7, 7.0)));
        assert!(refused(|_| {}));
    }

    #[test]
    fn the_money_can_be_left_out() {
        SAYS.with_borrow_mut(|says| {
            says.insert(STATS[0].2, (2, 0, 10.89));
            says.insert(STATS[1].2, (2, 0, 7.35));
        });
        ASKED.set(0);
        let mock = Mock::new();
        let s = mock.title(false, true).0.read(5).expect("the story runs");
        assert_eq!((s.money, ASKED.get()), ([None; MONEY.len()], 0));
        let none = r#""money":{"cash":null,"bank":null,"stash":null,"all":null}"#;
        assert!(s.figures().contains(none));
        let s = mock.title(true, false).0.read(5).expect("the story runs");
        assert_eq!((s.money[0], ASKED.get()), (Some(12_345), 4));
        assert!(s.raw.is_none());
    }

    #[test]
    fn the_whole_table_is_walked_for_the_probe() {
        let mut mock = Mock::new();
        mock.object[0x17] = 4;
        let (first, object) = (mock.group.as_ptr() as u64, mock.object.as_ptr() as u64);
        mock.group[..16].fill(0x80);
        // Two of the sixteen places are taken, one of them with no object.
        for (place, stat, object) in [(3, STATS[1].2, object), (9, STATS[2].2, 0)] {
            mock.group[place] = 0x2A;
            let at = 16 + place * 0x18;
            for (i, word) in stat.into_iter().enumerate() {
                put(&mut mock.group, at + i * 4, word);
            }
            mock.group[at + 16..at + 24].copy_from_slice(&object.to_le_bytes());
        }
        put(&mut mock.manager, GROUPS, 1);
        mock.manager[FIRST..FIRST + 8].copy_from_slice(&first.to_le_bytes());
        SAYS.with_borrow_mut(|says| says.insert(STATS[1].2, (2, 0, 7.35)));
        let table = mock.title(true, true).0.table().expect("a table");
        assert_eq!(table.len(), 1);
        assert_eq!((table[0].stat, table[0].shown), (STATS[1].2, true));
        assert_eq!(table[0].reading, (2, Some(Figure::Real(7.35))));
    }

    #[test]
    fn only_the_storys_saves_are_spoken_of() {
        let (title, messages) = Mock::new().title(true, true);
        let (header, data) = blobs(1_797_935_616, 10.89, 7.35);
        let read = [
            (HEADER.to_owned(), header.clone()),
            (DATA.to_owned(), data.clone()),
        ];
        let written = read.clone().map(|(name, blob)| (name, Some(blob)));
        for name in [
            "Player",
            "SettingsProfileSettings",
            "SARC",
            "SARC001",
            "SARC00150",
            "SARC0x15",
        ] {
            title.saved(name, &written);
            title.loaded(name, &read);
        }
        // A save without its data, and the title's list of saves, which reads headers alone.
        title.saved("SARC0015", &written[..1]);
        title.loaded("SARC0015", &read[..1]);
        assert!(messages.try_recv().is_err());
        assert!(!title.pace.wanted.load(Ordering::Acquire));

        title.pace.frame(7);
        title.saved("SARC0015", &written);
        title.loaded("SARC0003", &read);
        assert!(title.pace.wanted.load(Ordering::Acquire));
        let Ok(Message::Saved(saved, 7)) = messages.try_recv() else {
            panic!("no save")
        };
        let Ok(Message::Loaded(loaded)) = messages.try_recv() else {
            panic!("no load")
        };
        assert_eq!(saved, saved_key("SARC0015", &header, &data).unwrap());
        assert_eq!(
            loaded,
            Key {
                slot: "SARC0003".to_owned(),
                ..saved
            }
        );
    }
}
