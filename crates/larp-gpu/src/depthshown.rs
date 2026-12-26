//! TENSOR: the depth at the size shown, made only for the frames that look at it (`LARP_DEPTH_SHOWN`).
//!
//! Behind its last picture the title takes the depth up to the size shown (`CS_DepthUpscale`), and the layer copies the
//! program's result into the depth texture (`crate::twins`). At 1920x1080 on a GTX 1650 that is 0.12 and 0.12 ms of every
//! frame. All that reads it are the interface's programs that hide a marker behind the scene (`...DepthStencilOccluded`), and
//! those are drawn in about one frame of eight.
//!
//! Whether a frame has one is not known where the depth is made: the interface mostly lies in a later submission. So the
//! program and the copy are recorded under a predicate, a word of ours that says "run". Every list says what it recorded
//! ([`Seen`]), the submissions are followed in the title's order ([`submitted`]), and if at the title's present nothing
//! behind the program was more than what is known to look at no depth ([`crate::twins::Program::Plain`]), the word is made
//! "leave it out" ([`presents`]). The card is a good part of a frame behind there. If it was quicker, both have run and
//! nothing is lost; if only one has, the texture is as stale as it would be with neither, and nobody reads it.
//!
//! What nobody was seen to need could still be read in the frame after. If a list reads the texture before it is made
//! again, this is given up for the run, and said.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock, PoisonError};

use windows::Win32::Graphics::Direct3D12::*;

use crate::live::Live;
use crate::resource::HostTexture;

static ON: Live = Live::new("LARP_DEPTH_SHOWN", true);

/// More frames than are ever on their way to the card.
const WORDS: u32 = 64;

struct Words {
    buffer: ID3D12Resource,
    at: *const AtomicU64,
}

// SAFETY: a D3D12 object, and memory that stays mapped and is written through atomics alone.
unsafe impl Send for Words {}
// SAFETY: as above.
unsafe impl Sync for Words {}

impl Words {
    fn get() -> Option<&'static Words> {
        static THIS: OnceLock<Option<Words>> = OnceLock::new();
        THIS.get_or_init(|| {
            let (buffer, at) = crate::host::host()?.upload_buffer(crate::hostmem::Pool::Bind, u64::from(WORDS) * 8)?;
            Some(Words { buffer, at: at.cast() })
        })
        .as_ref()
    }

    fn say(&self, word: u32, run: bool) {
        // SAFETY: within the buffer, whose mapping is aligned to far more than eight bytes.
        unsafe { &*self.at.add((word % WORDS) as usize) }.store(u64::from(run), Relaxed);
    }
}

/// The depth texture made last, by its host copy's address.
static MADE: AtomicUsize = AtomicUsize::new(0);
static NEXT: AtomicU32 = AtomicU32::new(0);
/// It was read in a frame that had it left out ([`Order::submitted`]).
static GIVEN_UP: AtomicBool = AtomicBool::new(false);

/// What a list recorded, as far as it matters here.
#[derive(Default)]
pub(crate) struct Seen {
    /// The word its `CS_DepthUpscale` runs under, and one; 0: it has none.
    word: AtomicU32,
    /// Since then, or since the list began: a program that may look at any depth texture, by the first half of its hash, ...
    other: AtomicU32,
    /// ... the texture itself used by a command, and read by one.
    used: AtomicBool,
    read: AtomicBool,
}

impl Seen {
    pub(crate) fn clear(&self) {
        self.word.store(0, Relaxed);
        self.clear_uses();
    }

    fn clear_uses(&self) {
        self.other.store(0, Relaxed);
        self.used.store(false, Relaxed);
        self.read.store(false, Relaxed);
    }

    /// A pipeline is bound whose pixel or compute program is not known here.
    #[inline(always)]
    pub(crate) fn program(&self, hash: &str) {
        if self.other.load(Relaxed) == 0 {
            self.other.store(short(hash), Relaxed);
        }
    }

    /// A command uses the depth texture whose host copy is at `copy`.
    #[inline(always)]
    pub(crate) fn uses(&self, copy: usize, write: bool) {
        if copy == MADE.load(Relaxed) {
            self.used.store(true, Relaxed);
            if !write {
                self.read.store(true, Relaxed);
            }
        }
    }

    /// Whether the copy of a twin into `depth` belongs to the list's `CS_DepthUpscale`.
    pub(crate) fn word_for(&self, depth: &Arc<HostTexture>) -> Option<u32> {
        let word = self.word.load(Relaxed).checked_sub(1)?;
        (Arc::as_ptr(depth) as usize == MADE.load(Relaxed)).then_some(word)
    }
}

fn short(hash: &str) -> u32 {
    hash.get(..8).and_then(|half| u32::from_str_radix(half, 16).ok()).unwrap_or(1).max(1)
}

/// A dispatch of `CS_DepthUpscale` into `depth` is recorded next: the word it runs under, if it does.
pub(crate) fn begins(depth: &Arc<HostTexture>) -> Option<u32> {
    if !ON.on() || GIVEN_UP.load(Relaxed) {
        return None;
    }
    let word = NEXT.fetch_add(1, Relaxed) % WORDS;
    Words::get()?.say(word, true);
    MADE.store(Arc::as_ptr(depth) as usize, Relaxed);
    Some(word)
}

/// That dispatch stands in the list that sees `seen`.
pub(crate) fn stands(seen: &Seen, word: u32) {
    seen.clear_uses();
    seen.word.store(word + 1, Relaxed);
}

/// Records what `record` does so that it runs only if the word says so when the card comes to it.
pub(crate) fn under(list: &ID3D12GraphicsCommandList, word: Option<u32>, record: impl FnOnce()) {
    let Some((words, word)) = Words::get().zip(word) else { return record() };
    // SAFETY: an open list; the buffer lives for the process, in the state every read of the card's is allowed in.
    unsafe { list.SetPredication(&words.buffer, u64::from(word) * 8, D3D12_PREDICATION_OP_EQUAL_ZERO) };
    record();
    // SAFETY: as above.
    unsafe { list.SetPredication(None, 0, D3D12_PREDICATION_OP_EQUAL_ZERO) };
}

/// The frame's lists in the order they are submitted.
#[derive(Default)]
struct Order {
    /// The word of the last `CS_DepthUpscale`, while nothing behind it may need what it makes.
    waits: Option<u32>,
    /// It was left out, and has not run since.
    stale: bool,
}

/// What a submitted list says, taken out of its [`Seen`].
#[derive(Clone, Copy, Default)]
struct Says {
    word: Option<u32>,
    other: u32,
    used: bool,
    read: bool,
}

impl Order {
    /// Whether what was left out is read.
    fn submitted(&mut self, says: Says, graphics: bool) -> bool {
        let mut missed = false;
        match says.word {
            Some(word) => *self = Order { waits: Some(word), stale: false },
            None => missed = self.stale && says.read,
        }
        // (Programs of the compute queue are not behind it in any order of the title's; but one that names it is.)
        if says.used || graphics && says.other != 0 {
            self.waits = None;
        }
        missed
    }

    /// The title presents: the word to leave its commands out by.
    fn presents(&mut self) -> Option<u32> {
        let word = self.waits.take();
        self.stale |= word.is_some();
        word
    }
}

static ORDER: Mutex<Order> = Mutex::new(Order { waits: None, stale: false });
/// Frames whose depth was made under a word; those of them it was left out of.
static FRAMES: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];

/// A list is submitted, in the title's order.
pub(crate) fn submitted(seen: &Seen, graphics: bool) {
    let says = Says {
        word: seen.word.load(Relaxed).checked_sub(1),
        other: seen.other.load(Relaxed),
        used: seen.used.load(Relaxed),
        read: seen.read.load(Relaxed),
    };
    if says.word.is_none() && says.other == 0 && !says.used {
        return;
    }
    let mut order = ORDER.lock().unwrap_or_else(PoisonError::into_inner);
    let waited = order.waits.is_some() || says.word.is_some();
    let missed = order.submitted(says, graphics);
    let kept = waited && order.waits.is_none();
    drop(order);
    if says.word.is_some() {
        FRAMES[0].fetch_add(1, Relaxed);
    }
    if missed && !GIVEN_UP.swap(true, Relaxed) {
        tracing::warn!("the depth at the size shown: read in a frame after one that left it out: made in every frame from here on");
    }
    if kept {
        tell(says);
    }
}

/// What kept it, the first few of each.
#[cold]
fn tell(says: Says) {
    static SAID: Mutex<Vec<(u32, bool)>> = Mutex::new(Vec::new());
    let mut said = SAID.lock().unwrap_or_else(PoisonError::into_inner);
    if said.len() < 24 && !said.contains(&(says.other, says.used)) {
        said.push((says.other, says.used));
        tracing::info!(
            "the depth at the size shown is made for a frame with program {:08x} behind it{}",
            says.other,
            if says.used { ", which names it" } else { "" }
        );
    }
}

/// The title presents: all it recorded for this frame is submitted.
pub(crate) fn presents() {
    let word = ORDER.lock().unwrap_or_else(PoisonError::into_inner).presents();
    if let Some((words, word)) = Words::get().zip(word) {
        words.say(word, false);
        FRAMES[1].fetch_add(1, Relaxed);
    }
    let made = FRAMES[0].load(Relaxed);
    static LAST: AtomicU64 = AtomicU64::new(0);
    if made >= LAST.load(Relaxed) + 2000 {
        LAST.store(made, Relaxed);
        tracing::info!("the depth at the size shown: not needed in {} of {made} frames", FRAMES[1].load(Relaxed));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NONE: Says = Says { word: None, other: 0, used: false, read: false };

    #[test]
    fn a_frame_nobody_looks_in_leaves_it_out() {
        let mut order = Order::default();
        assert!(!order.submitted(Says { other: 7, ..NONE }, true));
        assert_eq!(order.presents(), None);
        assert!(!order.submitted(Says { word: Some(3), ..NONE }, true));
        assert!(!order.submitted(NONE, true));
        // Work beside it on the compute queue is not behind it.
        assert!(!order.submitted(Says { other: 7, ..NONE }, false));
        assert_eq!(order.presents(), Some(3));
        assert_eq!(order.presents(), None);
    }

    #[test]
    fn a_program_that_may_look_keeps_it() {
        let mut order = Order::default();
        order.submitted(Says { word: Some(3), ..NONE }, true);
        order.submitted(Says { other: 7, ..NONE }, true);
        assert_eq!(order.presents(), None);
        // In the very list that makes it, and from the compute queue where it is named.
        order.submitted(Says { word: Some(4), other: 7, ..NONE }, true);
        assert_eq!(order.presents(), None);
        order.submitted(Says { word: Some(5), ..NONE }, true);
        order.submitted(Says { used: true, read: true, ..NONE }, false);
        assert_eq!(order.presents(), None);
        assert!(!order.stale);
    }

    #[test]
    fn a_read_of_what_was_left_out_is_noticed() {
        let mut order = Order::default();
        order.submitted(Says { word: Some(1), ..NONE }, true);
        assert_eq!(order.presents(), Some(1));
        // Other work and a clear are none.
        assert!(!order.submitted(Says { other: 7, used: true, ..NONE }, true));
        assert!(order.submitted(Says { other: 7, used: true, read: true, ..NONE }, true));
        // Made again, it may be read again.
        order.submitted(Says { word: Some(2), ..NONE }, true);
        assert!(!order.submitted(Says { used: true, read: true, ..NONE }, true));
    }

    #[test]
    fn a_program_is_told_by_half_its_hash() {
        assert_eq!(short("91cbe89832eb575b"), 0x91cb_e898);
        assert_eq!(short("00000000ffffffff"), 1);
        assert_eq!(short(""), 1);
    }
}
