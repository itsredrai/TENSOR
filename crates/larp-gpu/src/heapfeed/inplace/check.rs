//! `LARP_HEAP_IN_PLACE_CHECK=1` (read once): the life of a page
//! ([`super`]) proved in the running game. For one run, not for play: it
//! copies on the title's thread what the reads in place spare it.
//!
//! Each range read in place is kept as it was announced ([`note`], under its
//! shard's lock) and given the number of the host submission whose cut takes
//! its copy ([`sent`], under every shard's). It is compared with title memory
//! at that cut, and again when that submission has ended on the card and the
//! title has not been told ([`landing`]). The copy ran between the two, so a
//! range that is the same at the end was read as it was announced. One that
//! was right at the cut and is other bytes at the end was written while its
//! copy could still read it: that count must stay 0.
//!
//! How many of those had waited for their submission while the title signalled
//! a fence ([`signalled`]) is said beside it. If that was the fence of the
//! range's own batch, with nothing for the card in it, no list is left to read
//! the range and the write does no harm ([`super`], the path with no submission
//! behind it). Far more often it is an earlier batch's, since the title's render
//! thread announces while its submit thread is still behind: then the write is as
//! bad as any other. The two look the same from here, so none is let off.
//!
//! Ranges that are other bytes at the cut already are counted and followed no
//! further: the card reads the newer bytes, as it does on the console.

use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};

use crate::heapfeed::Event;

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var("LARP_HEAP_IN_PLACE_CHECK")
            .is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "on" | "true" | "yes"));
        if on {
            tracing::info!("the title's graphics heap: ranges read in place are kept and compared (LARP_HEAP_IN_PLACE_CHECK=1)");
        }
        on
    })
}

/// A range as it was announced.
struct Kept {
    event: Event,
    from: usize,
    bytes: Vec<u8>,
    /// The submission that took its copy, 0 while it waits for one.
    number: u64,
    /// The title signalled a fence while it waited.
    fenced: bool,
}

/// The ranges in the air, and room for title memory to compare with.
struct Check {
    kept: Vec<Kept>,
    now: Vec<u8>,
}

/// What a compare found: ranges as announced and their bytes, ranges that
/// are not, and how many of these had waited while a fence was signalled.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
struct Found {
    same: u64,
    bytes: u64,
    other: u64,
    fenced: u64,
}

impl Check {
    const fn new() -> Check {
        Check { kept: Vec::new(), now: Vec::new() }
    }

    fn note(&mut self, event: Event, from: usize, to: usize) {
        let mut bytes = vec![0; to - from];
        crate::heapfeed::take(from, bytes.as_mut_ptr(), bytes.len());
        self.kept.push(Kept { event, from, bytes, number: 0, fenced: false });
    }

    fn waiting(&mut self) -> impl Iterator<Item = &mut Kept> {
        self.kept.iter_mut().filter(|k| k.number == 0)
    }

    /// Compares the ranges `of` picks with title memory. `each` is given
    /// those that differ, with the place of the first other byte, and they are
    /// followed no further; one that is the same is kept on if `keep`.
    fn compare(&mut self, of: impl Fn(&Kept) -> bool, keep: bool, mut each: impl FnMut(&Kept, usize)) -> Found {
        let Check { kept, now } = self;
        let mut found = Found::default();
        kept.retain(|k| {
            if !of(k) {
                return true;
            }
            now.resize(k.bytes.len(), 0);
            crate::heapfeed::take(k.from, now.as_mut_ptr(), now.len());
            match k.bytes.iter().zip(now.iter()).position(|(a, b)| a != b) {
                None => {
                    found.same += 1;
                    found.bytes += k.bytes.len() as u64;
                    keep
                }
                Some(at) => {
                    found.other += 1;
                    found.fenced += u64::from(k.fenced);
                    each(k, at);
                    false
                }
            }
        });
        found
    }

    /// Submission `number` takes the copies of all that wait.
    fn sent(&mut self, number: u64, each: impl FnMut(&Kept, usize)) -> Found {
        let found = self.compare(|k| k.number == 0, true, each);
        self.waiting().for_each(|k| k.number = number);
        found
    }

    /// Submissions up to `number` have ended on the card.
    fn landed(&mut self, number: u64, each: impl FnMut(&Kept, usize)) -> Found {
        self.compare(|k| k.number != 0 && k.number <= number, false, each)
    }
}

static CHECK: Mutex<Check> = Mutex::new(Check::new());

fn check() -> std::sync::MutexGuard<'static, Check> {
    CHECK.lock().unwrap_or_else(|e| e.into_inner())
}

/// Since the start: ranges that were the same at the end and their bytes;
/// those that were other bytes at the cut; those that were so only at the end,
/// and how many of these had waited while a fence was signalled.
static FOUND: [AtomicU64; 5] = [const { AtomicU64::new(0) }; 5];

/// `[from, to)` of title memory, announced as `event`, is about to be queued
/// to be read in place.
pub(crate) fn note(event: Event, from: usize, to: usize) {
    if on() {
        check().note(event, from, to);
    }
}

/// The title signals a fence on one of its queues, in the queue's order.
pub(crate) fn signalled() {
    if on() {
        check().waiting().for_each(|k| k.fenced = true);
    }
}

/// The cut of submission `number`, with every shard's queue taken.
pub(crate) fn sent(number: u64) {
    if on() {
        FOUND[2].fetch_add(check().sent(number, |_, _| {}).other, Relaxed);
    }
}

/// Submissions up to `number` have ended on the card, and the title is about
/// to be told.
pub(crate) fn landing(number: u64) {
    if !on() {
        return;
    }
    let found = check().landed(number, |k, at| {
        if FOUND[3].fetch_add(1, Relaxed) < 20 {
            tracing::warn!(
                "the title's graphics heap: title memory {:#x}+{:#x} ({:?}), read in place for submission {}, was written before \
                 that submission had ended (first other byte at +{at:#x}){}",
                k.from,
                k.bytes.len(),
                k.event,
                k.number,
                if k.fenced { "; a fence had been signalled while it waited: harmless only if its batch had nothing for the card" } else { "" },
            );
        }
    });
    FOUND[0].fetch_add(found.same, Relaxed);
    FOUND[1].fetch_add(found.bytes, Relaxed);
    FOUND[4].fetch_add(found.fenced, Relaxed);
}

pub(super) fn line() {
    if !on() {
        return;
    }
    let [same, bytes, cut, end, fenced] = FOUND.each_ref().map(|n| n.load(Relaxed));
    tracing::info!(
        "the title's graphics heap read in place, checked since the start (LARP_HEAP_IN_PLACE_CHECK=1): {same} ranges ({:.0} \
         MB) as announced when the card had read them; {end} written while the card could still read them (must be 0; {fenced} of \
         them had waited while a fence was signalled, harmless only if their batch had nothing for the card); {cut} written \
         before a submission took them (the card reads the newer bytes, as on the console)",
        bytes as f64 / 1e6,
    );
}

#[cfg(test)]
mod tests {
    use super::{Check, Event, Found};

    #[test]
    fn a_range_is_compared_at_its_cut_and_at_its_submissions_end() {
        // Four pages of "title memory".
        const PAGE: usize = 4096;
        let mut memory = vec![7_u8; 4 * PAGE];
        let base = memory.as_ptr() as usize;
        let mut check = Check::new();
        let note = |check: &mut Check, i: usize| check.note(Event::TransientRelease, base + i * PAGE, base + (i + 1) * PAGE);
        note(&mut check, 0);
        note(&mut check, 1);
        // The first is written before any submission takes it: found at the cut, and followed no further.
        memory[5] = 1;
        let mut said = Vec::new();
        assert_eq!(check.sent(10, |k, at| said.push((k.from - base, at))), Found { same: 1, bytes: 4096, other: 1, fenced: 0 });
        assert_eq!(said, [(0, 5)]);
        // The third goes with the next submission, as does the fourth, which waits while the title signals a fence (that of
        // the batch before, its submit thread being behind).
        note(&mut check, 3);
        check.waiting().for_each(|k| k.fenced = true);
        note(&mut check, 2);
        assert_eq!(check.landed(9, |_, _| panic!("nothing has ended")), Found::default());
        assert_eq!(check.sent(11, |_, _| {}), Found { same: 2, bytes: 8192, other: 0, fenced: 0 });
        // Submission 10 ends: the second is as it was. Written afterwards, it is nobody's business.
        assert_eq!(check.landed(10, |_, _| panic!("unchanged")), Found { same: 1, bytes: 4096, other: 0, fenced: 0 });
        memory[PAGE] = 1;
        // The other two are written while their submission is on the card: both count.
        memory[2 * PAGE + 9] = 1;
        memory[3 * PAGE + 4095] = 1;
        said.clear();
        let found = check.landed(12, |k, at| said.push((k.number as usize, at)));
        assert_eq!(found, Found { same: 0, bytes: 0, other: 2, fenced: 1 });
        assert_eq!(said, [(11, 4095), (11, 9)]);
        assert!(check.kept.is_empty());
    }
}
