//! TENSOR: `LARP_HEAP_HOLD_ONCE` (on by default, [`crate::live::Live`]): the list
//! that runs the pass over the view heap's buffer views (once a frame,
//! `State::heap_buffers`) keeps the host copies those views read alive by a few
//! references to lists of them, which the pass keeps from frame to frame.
//!
//! The pass has little to ask for most of the copies its views read, some 6,000
//! in the town: their card buffer is the layer's (`Shadow::only_held`), and all a
//! list needs of it is that it lives until the list is reset ([`Way`]). Each frame
//! the pass still went over all of them: a load from each copy to see what it is,
//! a reference to it counted and an entry in the list's own table, each a cache
//! miss, and all of it undone by the thread that takes landed lists back. In a
//! trace of the town (GTX 1650, i5-10400F, 56.6 ms a frame; samples with a stack
//! only, some 60 % of all) that was 1.4 of the pass's 3.2 ms a frame, and letting
//! go of the held copies 1.36 ms of the thread that takes lists back. The first
//! holds up every recorder that needs the pass's work in the meantime.
//! (`heap_hold_speed` below, 6,000 copies, unoptimised build: 2.63 ms to hold
//! them one by one and 0.69 to let go of them, 0.15 and 0.05 by parts.)
//!
//! What a copy asks for is the same for its whole life, so it is asked once, when
//! the first of its views comes. The copies that are only held lie in [`PARTS`]
//! parts by their address, each given to a list by one reference ([`HeldParts::give`]):
//! a copy that comes or goes has its own part listed anew, not all of them.
//!
//! **What a list holds is the same, and for as long.** A part given to a list
//! names every copy that was in it then, and the list lets go of it at its reset,
//! as it lets go of `Deferred::copies_held`. The submission's check against the
//! other queue's flights (`Touch` in `crate::host`) counts a part's copies as it
//! counts those. A copy whose last view has gone leaves its part at once, and
//! lives on only in the parts given to lists before.
//!
//! In a diagnostics build the pass asks each copy by itself, as before: there it
//! counts the holds and notes what the list reads of the fed heap.

use std::sync::Arc;

use crate::host::FastMap;
use crate::shadow::Shadow;

static HOLD_ONCE: crate::live::Live = crate::live::Live::new("LARP_HEAP_HOLD_ONCE", true);

/// Whether the list holds the copies by [`HeldParts`]. Asked once a pass: what
/// either way leaves in a list, its reset lets go of.
pub(super) fn on() -> bool {
    !cfg!(feature = "diagnostics") && HOLD_ONCE.on()
}

/// What the pass asks a list for a copy its views read: the same for the copy's
/// whole life.
pub(super) enum Way {
    /// To bring it up to date over the span its views cover.
    Refreshed,
    /// Only to hold it: its card buffer is the layer's.
    Held,
    /// To hold it, and to note the buffer object it is the copy of if a write
    /// lock on the object is open (`Shadow::owned_use`).
    Object(Arc<crate::bufobj::Object>),
}

/// A copy that says its [`Way`]. (A trait for the tests' sake.)
pub(super) trait Copied {
    fn way(&self) -> Way;
}

impl Copied for Shadow {
    fn way(&self) -> Way {
        match self.object() {
            _ if !self.only_held() => Way::Refreshed,
            Some(object) => Way::Object(object.clone()),
            None => Way::Held,
        }
    }
}

/// Into how many parts the copies fall. At 6,000 copies a part has some 100.
const PARTS: usize = 64;

struct Part<T> {
    copies: FastMap<usize, Arc<T>>,
    /// Them as given to lists; none when one came or went since.
    given: Option<Arc<[Arc<T>]>>,
}

/// The copies that are only held, by address.
pub(super) struct HeldParts<T> {
    parts: Vec<Part<T>>,
}

impl<T> Default for HeldParts<T> {
    fn default() -> Self {
        HeldParts { parts: (0..PARTS).map(|_| Part { copies: FastMap::default(), given: None }).collect() }
    }
}

impl<T> HeldParts<T> {
    fn part(&mut self, copy: usize) -> &mut Part<T> {
        // The top bits of a product: addresses differ in their middle ones.
        let at = (copy as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15) >> (u64::BITS - PARTS.trailing_zeros());
        &mut self.parts[at as usize]
    }

    pub(super) fn insert(&mut self, copy: &Arc<T>) {
        let key = Arc::as_ptr(copy) as usize;
        let part = self.part(key);
        if part.copies.insert(key, copy.clone()).is_none() {
            part.given = None;
        }
    }

    /// Lets go of the copy at address `copy`, if it is here.
    pub(super) fn remove(&mut self, copy: usize) {
        let part = self.part(copy);
        if part.copies.remove(&copy).is_some() {
            part.given = None;
        }
    }

    /// Every copy that is here, for a list to hold.
    pub(super) fn give(&mut self) -> Vec<Arc<[Arc<T>]>> {
        self.parts
            .iter_mut()
            .filter(|part| !part.copies.is_empty())
            .map(|part| part.given.get_or_insert_with(|| part.copies.values().cloned().collect()).clone())
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sorted(parts: &[Arc<[Arc<u32>]>]) -> Vec<u32> {
        let mut all: Vec<u32> = parts.iter().flat_map(|part| part.iter().map(|copy| **copy)).collect();
        all.sort_unstable();
        all
    }

    #[test]
    fn a_list_gets_every_copy_once_and_only_a_changed_part_is_listed_anew() {
        let copies: Vec<Arc<u32>> = (0..1000).map(Arc::new).collect();
        let mut held = HeldParts::default();
        assert!(held.give().is_empty());
        for copy in &copies {
            held.insert(copy);
            held.insert(copy);
        }
        let first = held.give();
        assert_eq!(sorted(&first), (0..1000).collect::<Vec<_>>());
        assert_eq!(first.len(), PARTS, "the copies spread over the parts");
        let same = held.give();
        assert!(first.iter().zip(&same).all(|(a, b)| Arc::ptr_eq(a, b)));

        held.remove(Arc::as_ptr(&copies[7]) as usize);
        held.remove(Arc::as_ptr(&copies[7]) as usize);
        let next = held.give();
        assert_eq!(first.iter().zip(&next).filter(|(a, b)| !Arc::ptr_eq(a, b)).count(), 1);
        assert_eq!(sorted(&next), (0..1000).filter(|n| *n != 7).collect::<Vec<_>>());
    }

    #[test]
    fn a_copy_lives_as_long_as_a_list_it_was_given_to_and_no_longer() {
        let copy = Arc::new(5u32);
        let mut held = HeldParts::default();
        held.insert(&copy);
        let list = held.give();
        held.remove(Arc::as_ptr(&copy) as usize);
        assert!(held.give().is_empty());
        assert_eq!(Arc::strong_count(&copy), 2, "the list's part still names it");
        drop(list);
        assert_eq!(Arc::strong_count(&copy), 1);
    }

    /// `cargo test -p larp-gpu --release heap_hold_speed -- --ignored --nocapture`:
    /// a frame's holds of 6,000 copies, four of them new, and the list's reset.
    #[test]
    #[ignore = "a measurement"]
    fn heap_hold_speed() {
        const COPIES: usize = 6000;
        const FRAMES: usize = 400;
        const LISTS: usize = 6;
        // The size of a copy, so that each lies on cache lines of its own.
        struct Mirror([u64; 128]);
        let mut copies: Vec<Arc<Mirror>> = (0..COPIES).map(|n| Arc::new(Mirror([n as u64; 128]))).collect();
        // What else a frame reads: more than the cache holds.
        let other = vec![1u64; 4 << 20];
        let mut took = [[std::time::Duration::ZERO; 2]; 2];
        for new in [0, 1] {
            let mut held = HeldParts::default();
            copies.iter().for_each(|copy| held.insert(copy));
            let mut tables: Vec<FastMap<usize, Arc<Mirror>>> = (0..LISTS).map(|_| FastMap::default()).collect();
            let mut lists: Vec<Vec<Arc<[Arc<Mirror>]>>> = (0..LISTS).map(|_| Vec::new()).collect();
            for frame in 0..FRAMES {
                for k in 0..4 {
                    let at = (frame * 4 + k) % COPIES;
                    held.remove(Arc::as_ptr(&copies[at]) as usize);
                    copies[at] = Arc::new(Mirror([frame as u64; 128]));
                    held.insert(&copies[at]);
                }
                std::hint::black_box(other.iter().step_by(8).sum::<u64>());
                let list = frame % LISTS;
                let at = std::time::Instant::now();
                if new == 0 {
                    for copy in &copies {
                        if std::hint::black_box(copy.0[64]) != u64::MAX {
                            tables[list].entry(Arc::as_ptr(copy) as usize).or_insert_with(|| copy.clone());
                        }
                    }
                } else {
                    lists[list].extend(held.give());
                }
                took[new][0] += at.elapsed();
                std::hint::black_box(other.iter().step_by(8).sum::<u64>());
                let at = std::time::Instant::now();
                tables[(list + 1) % LISTS].clear();
                lists[(list + 1) % LISTS].clear();
                took[new][1] += at.elapsed();
            }
        }
        let us = |new: usize, k: usize| took[new][k].as_secs_f64() * 1e6 / FRAMES as f64;
        println!(
            "holding {COPIES} copies a frame: each by itself {:.0} us and {:.0} us to let go of them; by parts {:.0} us and \
             {:.0} us",
            us(0, 0),
            us(0, 1),
            us(1, 0),
            us(1, 1)
        );
    }
}
