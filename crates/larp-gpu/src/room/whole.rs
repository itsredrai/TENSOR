//! TENSOR: the one large heap of the title's targets, when it lies outside the card.
//!
//! The title's targets (`crate::poolheap`) lie in a row of heaps of 16 MB and one of 64: the depth target of its interface,
//! 3840x2160, cannot be laid in tiles, and other targets of every frame lie over it. Once another program had the card
//! for a while, or more was made for every frame than there was room for, that heap may lie in the PC's memory, and there it
//! stays. An object comes back only into one free range of its size; a full card has none of 64 MB, and a room
//! ([`super::make`]) gets pieces of 16 at most out of the ranges of the textures. One session of 90 minutes had sixteen such
//! rooms for nothing, and its frames went from 53 to 74 ms to 75 to 154.
//!
//! The row is such a range: its heaps were made one behind the other. So at rest the textures and the row are let go of, one
//! piece of the large heap's size is made, the row is taken back (some of it finds no place now), pieces are made for that
//! where the textures lay, the textures are taken back, and all pieces go. That stops the game as any room does.
//!
//! What comes in then the system decides. On a model of the game's memory (GTX 1650, Windows 11) it looked every four to
//! five seconds, took what is of high priority first, of that what had lain outside the longest, and brought in one large
//! object or 32 MB of small ones at a time. Where nothing of high priority had lain there longer the large heap was back
//! within 4.4 seconds in six tries of six; where 40 to 160 MB of small heaps had, those came first and broke the range, in
//! seven of seven. So they get a room of their own first ([`super::worth`]), and no textures are brought in until it is there
//! ([`super::high_first`]). `Evict` and `MakeResident` of the large heap itself left it where it was, its range free or not.
//!
//! `LARP_ROOM_FOR_LARGE=0` (a live switch): it stays outside until the pool is laid out anew.

use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use super::{LETS_GO, Made, Outside, Piece, SPARE, back, moved_off, piece, pieces, told_by_size, worth};
use crate::host::Host;
use crate::live::Live;

static ON: Live = Live::new("LARP_ROOM_FOR_LARGE", true);
/// For the bench: while this is on, what every frame needs has the large heap's range, and that lies outside.
static HELD_OUT: Live = Live::new("LARP_LARGE_HELD_OUT", false);

/// What a look asks for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Step {
    Nothing,
    /// Room is to be made for it, if it is the heap that lies outside.
    Room,
    /// Its room was made some seconds ago: whether it is there.
    There,
}

/// Decides from look to look, a second apart, when room is made for the large heap.
#[derive(Debug, Default)]
pub(super) struct Whole {
    /// Looks in a row that found as much of high priority outside as the heap has, and little more.
    out: u32,
    /// Looks to go before the next room, and how many they were the last time.
    rest: u32,
    pause: u32,
    /// Looks since the last room, until what it was for is there or has had its time.
    since: Option<u32>,
    /// For the bench ([`HELD_OUT`]).
    held: Vec<Piece>,
}

impl Whole {
    /// Looks in a row before anything is done: what leaves the card for a moment is back in fewer.
    const OUT: u32 = 8;
    /// Looks between two rooms that did not help, at least and at most: each stops the game for 0.2 to 0.5 s.
    const LEAST: u32 = 30;
    const MOST: u32 = 600;
    /// Looks after a room in which the heap comes, if it does: three of the system's.
    const COMES: u32 = 14;

    /// One look, which found `high` bytes of high priority outside, where the large heap has `bytes`; `falling`: the card's
    /// use is getting less by itself ([`super::Uses`]).
    fn step(&mut self, high: u64, bytes: u64, falling: bool) -> Step {
        if let Some(since) = &mut self.since {
            *since += 1;
            return Step::There;
        }
        self.rest = self.rest.saturating_sub(1);
        // (To a megabyte: the figure is one of whole pages.)
        let lies = high + (1 << 20) >= bytes && high < bytes + worth();
        self.out = if lies { self.out + 1 } else { 0 };
        if self.out < Self::OUT || self.rest != 0 || falling { Step::Nothing } else { Step::Room }
    }

    /// It was no large heap that lies outside, or none could be made room for.
    fn not_now(&mut self) {
        self.pause = (self.pause * 2).clamp(Self::LEAST, Self::MOST);
        (self.out, self.rest, self.since) = (0, self.pause, None);
    }

    /// What became of a room: whether the heap is `there` ([`Step::There`]). Some: the looks it took, or that it had its time.
    fn became(&mut self, there: bool) -> Option<Result<u32, ()>> {
        let since = self.since?;
        if there {
            *self = Whole { rest: Self::LEAST, held: std::mem::take(&mut self.held), ..Whole::default() };
            return Some(Ok(since));
        }
        (since >= Self::COMES).then(|| {
            self.not_now();
            Err(())
        })
    }

    /// The mode changes, or the card is another program's: what was asked for is over.
    pub(super) fn over(&mut self) {
        *self = Whole { held: std::mem::take(&mut self.held), ..Whole::default() };
    }

    /// One look of [`super::looks`], which found `out` outside. Whether the large heap has the card now: nobody else makes
    /// room, and nothing else is brought in.
    pub(super) fn look(&mut self, host: &Host, out: Outside, falling: bool) -> bool {
        if !ON.on() {
            self.over();
            return false;
        }
        let Some((large, bytes, row)) = crate::poolheap::large_and_row() else {
            self.over();
            return false;
        };
        match self.step(out.high, bytes, falling) {
            Step::Nothing => false,
            Step::There => match self.became(!lies_outside(host, &large, bytes)) {
                None => true,
                Some(came) => {
                    let after = moved_off(host).unwrap_or_default();
                    tracing::info!(
                        after_s = came.unwrap_or(Self::COMES),
                        next_s = self.rest,
                        outside_mb = %told(after),
                        "room on the card: the pool's large heap {}",
                        if came.is_ok() { "is back" } else { "did not come back" }
                    );
                    if came.is_ok() {
                        crate::heapuse::fill_soon();
                    }
                    false
                }
            },
            Step::Room => {
                if !lies_outside(host, &large, bytes) {
                    self.not_now();
                    return false;
                }
                let Some((made, moved)) = make(host, bytes, &row) else {
                    self.not_now();
                    return false;
                };
                let after = moved_off(host).unwrap_or_default();
                tracing::info!(
                    outside_mb = %out,
                    now_mb = %told(after),
                    large_mb = bytes >> 20,
                    room = made.room != 0,
                    moved_mb = moved >> 20,
                    pieces = made.sizes,
                    heaps = made.heaps,
                    wait_ms = made.ms[0],
                    made_ms = made.ms[1],
                    back_ms = made.ms[2],
                    "room on the card: made for the pool's large heap (low/normal/high priority)"
                );
                if made.room == 0 {
                    self.not_now();
                    return false;
                }
                self.since = Some(0);
                true
            }
        }
    }

    /// For the bench ([`HELD_OUT`]): every range of its size that the card has, its own at last, is taken by a heap, until it
    /// finds none; small heaps take the places of those then.
    pub(super) fn hold_out(&mut self, host: &Host) {
        if HELD_OUT.on() != self.held.is_empty() {
            return;
        }
        if !self.held.is_empty() {
            self.held.clear();
            tracing::info!("room on the card: the range of the pool's large heap is free again (LARP_LARGE_HELD_OUT)");
            return;
        }
        let Some((large, bytes, _)) = crate::poolheap::large_and_row() else { return };
        const SMALL: u64 = 8 << 20;
        const RANGES: usize = 16;
        let _making = super::making();
        let held = host.at_rest(|| {
            let one = pageables(vec![large.clone()]);
            let mut ranges = Vec::new();
            while ranges.len() < RANGES && !lies_outside(host, &large, bytes) {
                if !let_go(host, &one) {
                    break;
                }
                std::thread::sleep(LETS_GO);
                let range = piece(&host.device, bytes).ok();
                back(&host.device, &one, &mut Vec::new());
                let Some(range) = range else { break };
                ranges.push(range);
            }
            let mut held = Vec::new();
            for range in ranges {
                drop(range);
                held.extend((0..bytes / SMALL).filter_map(|_| piece(&host.device, SMALL).ok()));
            }
            held
        });
        self.held = held.unwrap_or_default();
        tracing::info!(
            held = self.held.len(),
            lies_outside = lies_outside(host, &large, bytes),
            "room on the card: the range of the pool's large heap is taken (LARP_LARGE_HELD_OUT)"
        );
    }
}

fn told([least, low, normal, high, maximum]: [u64; 5]) -> Outside {
    Outside { least, low, normal, high: high + maximum }
}

fn pageables(heaps: Vec<ID3D12Heap>) -> Vec<Option<ID3D12Pageable>> {
    heaps.into_iter().filter_map(|heap| heap.cast::<ID3D12Pageable>().ok()).map(Some).collect()
}

/// (What is taken back first gets the room there is: those of one texture that is drawn with.)
fn textures() -> Vec<Option<ID3D12Pageable>> {
    let mut heaps = crate::texheap::own_holding();
    heaps.append(&mut crate::texheap::holding(D3D12_RESIDENCY_PRIORITY_HIGH));
    pageables(heaps)
}

/// Lets go of `heaps`, at rest. Refused, it is so for all of them.
fn let_go(host: &Host, heaps: &[Option<ID3D12Pageable>]) -> bool {
    if heaps.is_empty() {
        return true;
    }
    // SAFETY: live heaps, resident since they were made, that nothing on the card uses: it is at rest. (The queue that shows
    // the pictures reads the title's targets only between two steps of the graphics queue, whose second waits for it:
    // `crate::lightshow`, `Host::hand_over`.)
    match unsafe { host.device.Evict(heaps) } {
        Ok(()) => true,
        Err(error) => {
            tracing::warn!(%error, "room on the card: the system lets go of nothing");
            false
        }
    }
}

/// Whether `large` lies outside. The system tells how much of each class does, not what: so it is of the class of nothing
/// else for half a millisecond, as `crate::heapuse` asks it of the textures.
fn lies_outside(host: &Host, large: &ID3D12Heap, bytes: u64) -> bool {
    const SHOWS: Duration = Duration::from_micros(500);
    let normal = || moved_off(host).map_or(0, |[_, _, normal, ..]| normal);
    let before = normal();
    if !crate::hostmem::set_class(host, large, D3D12_RESIDENCY_PRIORITY_NORMAL) {
        return false;
    }
    let asked = Instant::now();
    let lies = loop {
        if normal() >= before + bytes / 2 {
            break true;
        }
        if asked.elapsed() >= SHOWS {
            break false;
        }
        std::hint::spin_loop();
    };
    crate::hostmem::set_class(host, large, crate::hostmem::class_of(bytes));
    lies
}

/// Makes one free range of `bytes` where the heaps `row` lie, and others for those of them that have no place then (module
/// comment); and how much that is. A `room` of nothing: the card had no such range even so.
fn make(host: &Host, bytes: u64, row: &[ID3D12Heap]) -> Option<(Made, u64)> {
    let started = Instant::now();
    let _making = super::making();
    let row = pageables(row.to_vec());
    host.at_rest(|| {
        let mut made = Made::default();
        made.ms[0] = started.elapsed().as_millis() as u64;
        let at = Instant::now();
        let textures = textures();
        if !let_go(host, &textures) {
            return None;
        }
        if !let_go(host, &row) {
            back(&host.device, &textures, &mut Vec::new());
            return None;
        }
        made.heaps = textures.len() + row.len();
        std::thread::sleep(LETS_GO);
        let high = || moved_off(host).map_or(0, |[.., high, maximum]| high + maximum);
        let before = high();
        made.pieces.extend(piece(&host.device, bytes));
        if high() >= before + bytes / 2 {
            // It lies in the PC's memory: there was no such range.
            made.pieces.clear();
        }
        made.room = made.pieces.iter().map(|piece| piece.size).sum();
        // (With the range taken still.)
        let before = high();
        back(&host.device, &row, &mut made.pieces);
        let moved = high().saturating_sub(before);
        if made.room != 0 && moved != 0 {
            let more = pieces(host, moved + SPARE);
            made.pieces.extend(more);
        }
        made.ms[1] = at.elapsed().as_millis() as u64;
        let at = Instant::now();
        back(&host.device, &textures, &mut made.pieces);
        made.sizes = told_by_size(&made.pieces);
        // (Given up again where the PC was short of memory.)
        made.room = made.room.min(made.pieces.iter().map(|piece| piece.size).sum());
        made.pieces.clear();
        made.ms[2] = at.elapsed().as_millis() as u64;
        Some((made, moved))
    })
    .flatten()
}

#[cfg(test)]
mod tests {
    use super::*;

    const LARGE: u64 = 64 << 20;

    /// The step at which something was asked for first, of `looks` that found `high` megabytes outside.
    fn first(whole: &mut Whole, looks: u32, high: u64) -> Option<u32> {
        (1..=looks).find(|_| whole.step(high << 20, LARGE, false) != Step::Nothing)
    }

    #[test]
    fn room_is_made_once_the_large_heap_alone_has_lain_outside_for_some_seconds() {
        let mut whole = Whole::default();
        assert_eq!(first(&mut whole, 600, 48), None, "smaller heaps come back by themselves");
        assert_eq!(first(&mut whole, Whole::OUT - 1, 64), None);
        // It came back for a moment.
        assert_eq!(whole.step(0, LARGE, false), Step::Nothing);
        assert_eq!(first(&mut whole, 600, 64), Some(Whole::OUT));
        // Small heaps that have lain outside longer would break the range: they have a room of their own first.
        assert_eq!(first(&mut Whole::default(), 600, 64 + (worth() >> 20)), None);
        assert_eq!(first(&mut Whole::default(), 600, 64 + 16), Some(Whole::OUT));
        // Not while the use falls by itself.
        let mut whole = Whole::default();
        assert!((0..600).all(|_| whole.step(LARGE, LARGE, true) == Step::Nothing));
        assert_eq!(whole.step(LARGE, LARGE, false), Step::Room);
    }

    #[test]
    fn after_a_room_the_heap_has_its_time_and_a_vain_one_is_not_soon_repeated() {
        let mut whole = Whole::default();
        let mut pauses = Vec::new();
        for _ in 0..6 {
            let mut looks = 1;
            while whole.step(LARGE, LARGE, false) != Step::Room {
                looks += 1;
            }
            pauses.push(looks);
            whole.since = Some(0);
            let mut waited = 0;
            while whole.became(false).is_none() {
                assert_eq!(whole.step(LARGE, LARGE, false), Step::There);
                waited += 1;
            }
            assert_eq!(waited, Whole::COMES);
        }
        assert_eq!(pauses, [Whole::OUT, 30, 60, 120, 240, 480]);
        // One that helped: the next is not kept waiting for the vain ones before.
        while whole.step(LARGE, LARGE, false) != Step::Room {}
        whole.since = Some(0);
        assert_eq!(whole.step(LARGE, LARGE, false), Step::There);
        assert_eq!(whole.became(true), Some(Ok(1)));
        assert_eq!(first(&mut whole, 600, 64), Some(Whole::LEAST));
        // The mode changes meanwhile: nothing is waited for.
        whole.since = Some(3);
        whole.over();
        assert_eq!(whole.step(0, LARGE, false), Step::Nothing);
    }
}
