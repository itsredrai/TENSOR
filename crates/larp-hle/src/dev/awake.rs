//! Keeps the title's idle camera away, for a test bench (`awake 1`): after some 55 seconds without
//! a touch of the pad the title films the player from elsewhere, in a stopped world too, and what
//! is measured then is another picture. No native we know puts that camera off, so the pad does:
//! the right stick is pushed a little to one side and as long to the other, and the view comes back
//! to about where it was.

use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

/// Well under the title's own 55 seconds.
const EVERY: Duration = Duration::from_secs(20);
/// What the bench's hand has pushed it by from outside.
const SIDE: f32 = 0.4;

static NUDGE: Mutex<Nudge> = Mutex::new(Nudge { on: false, last: None, first: None });

struct Nudge {
    on: bool,
    /// When the last one began.
    last: Option<Instant>,
    /// The frame in which the one that runs was begun.
    first: Option<u64>,
}

impl Nudge {
    /// On, or on once more: one begins at once, and the next [`EVERY`] later. Off: the one that runs
    /// is still carried through, or the view would stay turned.
    fn set(&mut self, on: bool) {
        self.on = on;
        self.last = None;
    }

    /// How far to the side the stick is now. In whole frames, as many to each side, from the one
    /// after the first: that one is partly over.
    fn push(&mut self, now: Instant, frame: u64) -> f32 {
        let due = self.last.is_none_or(|last| now.saturating_duration_since(last) >= EVERY);
        if self.on && due && self.first.is_none() {
            (self.last, self.first) = (Some(now), Some(frame));
        }
        let Some(first) = self.first else {
            return 0.0;
        };
        match frame.saturating_sub(first) {
            1 | 2 => SIDE,
            7 | 8 => -SIDE,
            0..=8 => 0.0,
            _ => {
                self.first = None;
                0.0
            }
        }
    }
}

pub fn set(on: bool) {
    NUDGE.lock().unwrap_or_else(PoisonError::into_inner).set(on);
}

/// The right stick's place for this poll of the pad; 0: as the pad has it.
pub fn push() -> f32 {
    NUDGE.lock().unwrap_or_else(PoisonError::into_inner).push(Instant::now(), larp_gpu::frame::current())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn over(nudge: &mut Nudge, now: Instant, frames: std::ops::Range<u64>) -> Vec<f32> {
        frames.map(|frame| nudge.push(now, frame)).collect()
    }

    #[test]
    fn a_nudge_goes_as_far_back_as_it_went() {
        let now = Instant::now();
        let mut nudge = Nudge { on: false, last: None, first: None };
        assert_eq!(over(&mut nudge, now, 0..20), [0.0; 20]);
        nudge.set(true);
        let went = over(&mut nudge, now, 100..120);
        assert_eq!(went[..10], [0.0, SIDE, SIDE, 0.0, 0.0, 0.0, 0.0, -SIDE, -SIDE, 0.0]);
        assert_eq!(went[10..], [0.0; 10]);
        // The next one in its time, or at once when it is asked for again.
        assert_eq!(over(&mut nudge, now + EVERY / 2, 200..210), [0.0; 10]);
        assert_eq!(over(&mut nudge, now + EVERY, 300..303), [0.0, SIDE, SIDE]);
        assert_eq!(over(&mut nudge, now + EVERY, 303..310), [0.0, 0.0, 0.0, 0.0, -SIDE, -SIDE, 0.0]);
        nudge.set(true);
        assert_eq!(over(&mut nudge, now + EVERY, 400..403), [0.0, SIDE, SIDE]);
    }

    #[test]
    fn turned_off_halfway_it_still_goes_back() {
        let now = Instant::now();
        let mut nudge = Nudge { on: false, last: None, first: None };
        nudge.set(true);
        assert_eq!(over(&mut nudge, now, 0..3), [0.0, SIDE, SIDE]);
        nudge.set(false);
        assert_eq!(over(&mut nudge, now, 3..10), [0.0, 0.0, 0.0, 0.0, -SIDE, -SIDE, 0.0]);
        assert_eq!(over(&mut nudge, now + EVERY, 10..20), [0.0; 10]);
    }
}
