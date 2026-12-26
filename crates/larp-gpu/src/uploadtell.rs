//! TENSOR: `LARP_UPLOADS_TELL=1`, for the bench: what goes up in the layer's own lists on the graphics queue, every ten
//! seconds. One line for the uploads into texture objects (`Host::object_send`): the textures with the most bytes, and
//! how many of their uploads brought the bytes of the one before and were left out for it. One for the mip handles'
//! lists (`Host::mips_send`).

use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::{Duration, Instant};

const EVERY: Duration = Duration::from_secs(10);
const NAMED: usize = 8;
/// Textures remembered at most; past it all are forgotten.
const KNOWN: usize = 4096;

#[inline]
pub(crate) fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("LARP_UPLOADS_TELL").as_deref() == Ok("1"))
}

/// What is counted besides the textures.
#[derive(Clone, Copy)]
pub(crate) enum N {
    /// Lists with uploads into texture objects, their uploads, and those that a later one of the same list overtakes.
    ObjectLists,
    ObjectUploads,
    Overtaken,
    OvertakenSent,
    /// Time in the title's events, reading, untiling and hashing; of the hashing for this line alone; and of the
    /// hashing that finds what is left out: in microseconds.
    EventUs,
    HashUs,
    SameUs,
    /// Uploads into textures that something else writes too, or that share their memory: never left out.
    Apart,
    /// Video planes that no list drew lately, whose picture was not sent, their bytes; and those sent since for a
    /// list that draws them.
    Undrawn,
    UndrawnBytes,
    Due,
    /// The mip handles' lists; their waves; barrier calls and the barriers in them; detiling dispatches.
    MipLists,
    Waves,
    BarrierCalls,
    Barriers,
    Dispatches,
    /// Levels and bytes, by the way they go (`crate::mips` `COPY_QUEUE` and those after it).
    Levels = 16,
    Bytes = 16 + WAYS as isize,
}
/// The copy queue, the graphics queue, untiled by the card, copied inside it.
const WAYS: usize = 4;
const COUNTS: usize = N::Bytes as usize + WAYS;

static COUNTED: [AtomicU64; COUNTS] = [const { AtomicU64::new(0) }; COUNTS];
/// The most bytes that one of the mip handles' lists brought from the PC's memory, and the most levels.
static LARGEST: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];

#[inline]
pub(crate) fn add(what: N, n: u64) {
    if on() {
        COUNTED[what as usize].fetch_add(n, Relaxed);
    }
}

/// `levels` levels of the mip handles', `bytes` in all, go the way `way`.
#[inline]
pub(crate) fn levels(way: usize, levels: usize, bytes: u64) {
    if on() {
        COUNTED[N::Levels as usize + way].fetch_add(levels as u64, Relaxed);
        COUNTED[N::Bytes as usize + way].fetch_add(bytes, Relaxed);
    }
}

/// One of the mip handles' lists brings `bytes` from the PC's memory, `levels` levels in all.
pub(crate) fn mip_list(bytes: u64, levels: u64) {
    if !on() {
        return;
    }
    add(N::MipLists, 1);
    LARGEST[0].fetch_max(bytes, Relaxed);
    LARGEST[1].fetch_max(levels, Relaxed);
}

/// Pieces a texture's memory is looked at in, for how much of it an upload changes.
const PIECES: usize = 64;

/// One upload into a texture the title writes.
pub(crate) struct Brings {
    pub(crate) bytes: u64,
    /// The hash of its bytes, and of each of [`PIECES`] equal pieces of them ([`pieces`]).
    pub(crate) hash: u64,
    pub(crate) pieces: Vec<u64>,
    /// Left out, for the host copy holds them.
    pub(crate) left: bool,
    /// Something else writes the host copy too, or it shares its memory.
    pub(crate) apart: bool,
    /// Frames since a list last named the host copy: about how long ago it was last drawn, if ever.
    pub(crate) quiet: u64,
}

/// The hash of each of [`PIECES`] equal pieces of `bytes`, by the places the bytes have in the title's memory.
pub(crate) fn pieces(bytes: &[u8]) -> Vec<u64> {
    bytes.chunks(bytes.len().div_ceil(PIECES).max(1)).map(|piece| crate::samebytes::hash(piece, 0)).collect()
}

/// A texture the title writes: its uploads since the last line.
#[derive(Default)]
struct Texture {
    named: String,
    uploads: u64,
    bytes: u64,
    /// Those with the bytes of the one before.
    same: u64,
    /// Those left out.
    left: u64,
    /// Those that found the host copy written by others too.
    apart: u64,
    /// Pieces that changed from one upload to the next, and pieces looked at so.
    changed: [u64; 2],
    /// The least frames since a list named it.
    quiet: u64,
    hash: Option<u64>,
    pieces: Vec<u64>,
}

struct Told {
    /// By address and host copy.
    textures: HashMap<(u64, usize), Texture>,
    since: Option<(Instant, u64)>,
}

static TOLD: Mutex<Option<Told>> = Mutex::new(None);

fn told<R>(f: impl FnOnce(&mut Told) -> R) -> R {
    let mut told = TOLD.lock().unwrap_or_else(PoisonError::into_inner);
    f(told.get_or_insert_with(|| Told { textures: HashMap::new(), since: None }))
}

/// An upload into the host copy at `host` of the texture at `address`.
pub(crate) fn object(address: u64, host: usize, brings: Brings, name: impl FnOnce() -> String) {
    told(|told| {
        if told.textures.len() >= KNOWN {
            told.textures.clear();
        }
        told.textures.entry((address, host)).or_default().brings(brings, name);
    });
}

impl Texture {
    fn brings(&mut self, new: Brings, name: impl FnOnce() -> String) {
        if self.uploads == 0 {
            self.named = name();
            self.quiet = u64::MAX;
        }
        self.uploads += 1;
        self.bytes += new.bytes;
        self.same += u64::from(self.hash.replace(new.hash) == Some(new.hash));
        self.left += u64::from(new.left);
        self.apart += u64::from(new.apart);
        self.quiet = self.quiet.min(new.quiet);
        let old = std::mem::replace(&mut self.pieces, new.pieces);
        if old.len() == self.pieces.len() {
            self.changed[0] += old.iter().zip(&self.pieces).filter(|(old, new)| old != new).count() as u64;
            self.changed[1] += old.len() as u64;
        }
    }

    /// What the line says of it, and its counts begin anew; what the last upload brought stays.
    fn told(&mut self, address: u64) -> String {
        let changed = match self.changed {
            [_, 0] => String::new(),
            [changed, of] => format!(", {:.0} % of its memory changed each time", 100.0 * changed as f64 / of as f64),
        };
        let line = format!(
            "{} at {address:#x}: {} uploads, {:.1} MB, {} the same, {} left out, {} of it written by others too{changed}, \
             in a list {} frames ago at the least",
            std::mem::take(&mut self.named),
            self.uploads,
            self.bytes as f64 / 1e6,
            self.same,
            self.left,
            self.apart,
            self.quiet,
        );
        (self.uploads, self.same, self.left, self.bytes, self.apart, self.changed) = (0, 0, 0, 0, 0, [0; 2]);
        line
    }
}

/// One list takes uploads into the host copies `hosts`, in this order.
pub(crate) fn object_list(hosts: impl Iterator<Item = usize>) {
    if !on() {
        return;
    }
    let (mut uploads, mut seen) = (0, HashSet::new());
    hosts.for_each(|host| {
        uploads += 1;
        seen.insert(host);
    });
    add(N::ObjectLists, 1);
    add(N::ObjectUploads, uploads);
    add(N::OvertakenSent, uploads - seen.len() as u64);
}

/// The two lines, once their time has come. Asked at every submission.
#[inline]
pub(crate) fn tick() {
    if on() {
        tell();
    }
}

#[cold]
fn tell() {
    let (now, frame) = (Instant::now(), crate::queue::presented());
    let Some((seconds, frames, textures)) = told(|told| {
        let (at, first) = *told.since.get_or_insert((now, frame));
        let passed = now.duration_since(at);
        if passed < EVERY {
            return None;
        }
        told.since = Some((now, frame));
        Some((passed.as_secs_f64(), frame.saturating_sub(first), most(&mut told.textures)))
    }) else {
        return;
    };
    let c: [u64; COUNTS] = std::array::from_fn(|i| COUNTED[i].swap(0, Relaxed));
    let n = |what: N| c[what as usize];
    let mb = |bytes: u64| bytes as f64 / 1e6;
    let (all, same, left, bytes, named) = textures;
    tracing::info!(
        "uploads into texture objects in {seconds:.1} s, {frames} frames: {} in {} lists, {} more overtaken by a later one of the \
         same list if LARP_UPLOADS_SAME is on, and {} of them if not; video planes that no list drew lately: {} not sent, \
         {:.1} MB, {} sent since for a list that draws them; at the events {all} of {:.1} MB, {same} with the bytes of the one \
         before, {left} left out, {} of textures that something else writes too or that share their memory, {:.1} ms to read, \
         untile and hash them ({:.1} ms the hash for this line, {:.1} ms those that find what is left out); most bytes: {}",
        n(N::ObjectUploads),
        n(N::ObjectLists),
        n(N::Overtaken),
        n(N::OvertakenSent),
        n(N::Undrawn),
        mb(n(N::UndrawnBytes)),
        n(N::Due),
        mb(bytes),
        n(N::Apart),
        n(N::EventUs) as f64 / 1e3,
        n(N::HashUs) as f64 / 1e3,
        n(N::SameUs) as f64 / 1e3,
        if named.is_empty() { "none" } else { &named },
    );
    let a_second = |what: N| n(what) as f64 / seconds;
    let way = |way: usize| {
        let of = |at: N| c[at as usize + way] as f64 / seconds;
        format!("{:.2} MB, {:.1} levels", of(N::Bytes) / 1e6, of(N::Levels))
    };
    tracing::info!(
        "mip handles' lists a second, over {seconds:.1} s and {frames} frames: {:.1} lists, {:.1} waves, {:.1} barrier calls with \
         {:.1} barriers, {:.1} dispatches; untiled by the card {}; copied inside it {}; from the PC's memory on the graphics queue \
         {}; on the copy queue {}; the most of one list {:.1} MB from the PC's memory, {} levels",
        a_second(N::MipLists),
        a_second(N::Waves),
        a_second(N::BarrierCalls),
        a_second(N::Barriers),
        a_second(N::Dispatches),
        way(crate::mips::UNTILED),
        way(crate::mips::INSIDE),
        way(crate::mips::GRAPHICS_QUEUE),
        way(crate::mips::COPY_QUEUE),
        mb(LARGEST[0].swap(0, Relaxed)),
        LARGEST[1].swap(0, Relaxed),
    );
}

/// Uploads, those with the bytes of the one before, those left out, bytes, and the [`NAMED`] textures with the most of
/// them. The counts begin anew; the hashes stay.
fn most(textures: &mut HashMap<(u64, usize), Texture>) -> (u64, u64, u64, u64, String) {
    let (mut uploads, mut same, mut left, mut bytes) = (0, 0, 0, 0);
    let mut by_bytes: Vec<(u64, u64, String)> = Vec::new();
    for (&(address, _), t) in textures.iter_mut().filter(|(_, t)| t.uploads > 0) {
        uploads += t.uploads;
        same += t.same;
        left += t.left;
        bytes += t.bytes;
        by_bytes.push((t.bytes, t.uploads, t.told(address)));
    }
    by_bytes.sort_unstable_by(|a, b| b.cmp(a));
    let named: Vec<String> = by_bytes.into_iter().take(NAMED).map(|(.., line)| line).collect();
    (uploads, same, left, bytes, named.join("; "))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_textures_with_the_most_bytes_are_named_and_the_hash_outlives_the_line() {
        let mut textures: HashMap<(u64, usize), Texture> = HashMap::new();
        let brings = |textures: &mut HashMap<_, Texture>, at: u64, bytes, hash| {
            let new = Brings { bytes, hash, pieces: vec![1, hash, 2, 3], left: at == 10 && hash == 8, apart: at == 9, quiet: 20 - at };
            textures.entry((at, 0)).or_default().brings(new, || format!("t{at}"));
        };
        for at in 1..=10 {
            brings(&mut textures, at, at * 1_000_000, 7);
        }
        brings(&mut textures, 10, 1_000_000, 7);
        brings(&mut textures, 10, 1_000_000, 8);
        let (uploads, same, left, bytes, named) = most(&mut textures);
        assert_eq!((uploads, same, left, bytes), (12, 1, 1, 57_000_000));
        let t10 = "t10 at 0xa: 3 uploads, 12.0 MB, 1 the same, 1 left out, 0 of it written by others too, 12 % of its memory \
                   changed each time, in a list 10 frames ago at the least; t9 at 0x9: 1 uploads, 9.0 MB, 0 the same, 0 left \
                   out, 1 of it written by others too, in a list 11 frames";
        assert!(named.starts_with(t10), "{named}");
        assert!(named.contains("t3 at") && !named.contains("t2 at"), "{named}");
        assert_eq!(most(&mut textures).0, 0);
        brings(&mut textures, 10, 1, 8);
        assert_eq!(most(&mut textures).1, 1);
    }

    #[test]
    fn a_change_is_seen_in_the_piece_it_lies_in() {
        let mut bytes = vec![0u8; 100_000];
        let before = pieces(&bytes);
        bytes[99_999] = 1;
        let after = pieces(&bytes);
        assert_eq!(before.len(), PIECES);
        assert_eq!(before.iter().zip(&after).filter(|(a, b)| a != b).count(), 1);
        assert!(pieces(&[]).is_empty());
    }
}
