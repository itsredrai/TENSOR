//! TENSOR: depth textures the title has only taken out of the layout it made
//! them in so far: they have no host texture yet (`LARP_DEPTHS_AT_USE`).
//!
//! The title makes the shadow maps of all its lights as its world loads, 312
//! of them, in an unordered access layout, and one of its first lists takes
//! every one out of it. A title texture gets its host texture from the first
//! thing that names it (`crate::resource`), and that barrier was it: 168 MB
//! of the card's memory from the first second on. A standing view uses two
//! to ten of the maps, ten minutes of play some 55. The rest lay on the card
//! all the same: the lowest residency priority (`LARP_IDLE_DEPTHS`) did not
//! move them out. In a kernel snapshot of the town, whose 3,565 MB stood
//! against a budget of 3,147, 305 of them were there with 154 MB, while
//! eleven heaps of streamed textures (88 MB), which every frame reads, lay
//! in the PC's memory.
//!
//! Such a barrier is *owed* now: it is written down, and the texture is made
//! by its first use. What has to stay right is the order. The title's lists
//! are read side by side and submitted in an order of their own, so the
//! texture may be made, for a use in one list, before or after the list that
//! owes it a barrier is submitted. [`Unmade`] tells the two apart under one
//! lock:
//! - The list is submitted and there is no texture: the barrier is kept
//!   ([`Unmade::submitted`]). Once the texture is made, everything kept has
//!   run as far as the title knows. The texture counts as in the layouts
//!   that left, and the barriers are recorded ahead of the next submission
//!   ([`Unmade::made`], `crate::resource::take_ran`): a use of the texture
//!   makes it as its list is recorded, so no submission before that one
//!   holds a use.
//! - The texture was made meanwhile: the barrier is recorded in the prelude
//!   of its own list, with what the texture's colour twin holds copied into
//!   it ahead of that, as for a texture that had no twin when the list was
//!   read (`crate::host::HostList::leaves_twin`).
//!
//! Nothing of the barrier's own list is passed over by that: a use of the
//! texture ahead of it would have made the texture, and only a barrier ahead
//! of all commands of its list is owed. So the card is given the barriers of
//! each texture in the order the title submitted them, and every use behind
//! the same ones as if the texture had been there from the start. The entry's
//! sync and access stand in the list as a global barrier either way.
//!
//! Little is owed, on purpose: entries that take a depth texture of one
//! plane, with memory of its own, out of the unordered access layout it was
//! made in, and drop nothing. Any other entry makes the texture as before
//! (`crate::resource::owed_barriers`, `crate::barriers::Read::texture`). A
//! view of the texture in a heap waits for it as for any texture that is not
//! made (`crate::descriptor::make_waiting`), a null view until then, not the
//! gray texel of others: it reads zeros, which are what a map nobody drew
//! holds.
//!
//! A map is made in the middle of play now, 25 in a minute of driving, where
//! its colour twin always was. It is made outside of the card's memory, given
//! its priority and handed to the paging queue (`crate::residency`), so the
//! thread that records the list does not wait for the card to make room. (The
//! submission that makes its views waits for what is left of that:
//! `crate::residency::settle`.)

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

/// For the log ([`line`]): textures without a host texture that owe it a
/// barrier now, and about what they would take; textures made since the
/// start that had owed one; barriers that had run before their texture was
/// made, and barriers recorded ahead of their list.
static COUNTS: [AtomicU64; 5] = [const { AtomicU64::new(0) }; 5];
const WAITING: usize = 0;
const BYTES: usize = 1;
const MADE: usize = 2;
const RAN: usize = 3;
const AHEAD: usize = 4;

enum State<T, B> {
    /// There is no texture. The barriers of it in the lists submitted so
    /// far, in that order.
    Waits(Vec<B>),
    Made(Arc<T>),
}

/// What a depth texture without a host texture owes that: `T`, the host
/// texture; `B`, a barrier. Held by the title's texture and by the lists with
/// a barrier of it, which may outlive the other.
pub(crate) struct Unmade<T, B> {
    state: Mutex<State<T, B>>,
    /// About what the host texture will take.
    bytes: u64,
    /// A list read a barrier while there was no texture, and there is none
    /// yet: it is in [`COUNTS`].
    owes: AtomicBool,
}

impl<T, B: Clone + PartialEq> Unmade<T, B> {
    pub(crate) fn new(bytes: u64) -> Self {
        Unmade { state: Mutex::new(State::Waits(Vec::new())), bytes, owes: AtomicBool::new(false) }
    }

    fn state(&self) -> MutexGuard<'_, State<T, B>> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Whether a list may keep a barrier it reads now: there is no texture.
    /// (There may be one by the time the list is submitted.)
    pub(crate) fn may_owe(&self) -> bool {
        // (Under the lock, as [`Unmade::made`]: counted once and not after
        // the texture is there.)
        let state = self.state();
        let waits = matches!(*state, State::Waits(_));
        if waits && !self.owes.swap(true, Relaxed) {
            COUNTS[WAITING].fetch_add(1, Relaxed);
            COUNTS[BYTES].fetch_add(self.bytes, Relaxed);
        }
        waits
    }

    /// Whether a list read a barrier that is still owed.
    pub(crate) fn owes(&self) -> bool {
        self.owes.load(Relaxed)
    }

    /// A list that kept `barrier` is submitted now, in the title's order: the
    /// texture to record it on ahead of the list, or none while there is no
    /// texture (the barrier is kept for it).
    pub(crate) fn submitted(&self, barrier: &B) -> Option<Arc<T>> {
        match &mut *self.state() {
            State::Made(texture) => {
                COUNTS[AHEAD].fetch_add(1, Relaxed);
                Some(texture.clone())
            }
            State::Waits(ran) => {
                // (A list submitted a second time says it again.)
                if !ran.contains(barrier) {
                    ran.push(barrier.clone());
                }
                None
            }
        }
    }

    /// The texture is made and nobody has it yet. `run` is given the barriers
    /// of the lists submitted so far, in their order, if there are any. It is
    /// called under the lock: a list submitted next finds the texture, and
    /// these barriers ahead of its own.
    pub(crate) fn made(&self, texture: &Arc<T>, run: impl FnOnce(Vec<B>)) {
        let mut state = self.state();
        if self.forgets() {
            COUNTS[MADE].fetch_add(1, Relaxed);
        }
        if let State::Waits(ran) = std::mem::replace(&mut *state, State::Made(texture.clone()))
            && !ran.is_empty()
        {
            COUNTS[RAN].fetch_add(ran.len() as u64, Relaxed);
            run(ran);
        }
    }

    /// Whether `texture` is the one made for it.
    pub(crate) fn is(&self, texture: &Arc<T>) -> bool {
        matches!(&*self.state(), State::Made(made) if Arc::ptr_eq(made, texture))
    }
}

impl<T, B> Unmade<T, B> {
    /// Out of [`COUNTS`], if it was in it.
    fn forgets(&self) -> bool {
        let owed = self.owes.swap(false, Relaxed);
        if owed {
            COUNTS[WAITING].fetch_sub(1, Relaxed);
            COUNTS[BYTES].fetch_sub(self.bytes, Relaxed);
        }
        owed
    }
}

impl<T, B> Drop for Unmade<T, B> {
    fn drop(&mut self) {
        self.forgets();
    }
}

/// With the frame-rate line, as `crate::resource::twins_line`: how many depth
/// textures were never made and what that leaves on the card, if it changed
/// since the last line.
pub(crate) fn line() {
    let counts = COUNTS.each_ref().map(|c| c.load(Relaxed));
    static SAID: Mutex<[u64; 5]> = Mutex::new([0; 5]);
    if std::mem::replace(&mut *SAID.lock().unwrap_or_else(PoisonError::into_inner), counts) == counts {
        return;
    }
    let [waiting, bytes, made, ran, ahead] = counts;
    tracing::info!(
        "depth textures not made: {waiting}, {} MB, only taken out of unordered access so far; made at a use after that \
         since the start: {made}; barriers owed that had run by then: {ran}, recorded ahead of their list: {ahead}",
        bytes >> 20,
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A barrier: its number, the subresource, the layouts before and after.
    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    struct Barrier {
        number: u32,
        sub: usize,
        layout: [u8; 2],
    }

    #[test]
    fn a_barrier_waits_for_its_texture_or_goes_ahead_of_its_list() {
        let barrier = |number, sub| Barrier { number, sub, layout: [0, 1] };
        let unmade = Unmade::<u8, Barrier>::new(1 << 20);
        assert!(!unmade.owes());
        assert!(unmade.may_owe());
        assert!(unmade.owes());
        assert_eq!(unmade.submitted(&barrier(0, 0)), None);
        assert_eq!(unmade.submitted(&barrier(1, 1)), None);
        // The same list once more.
        assert_eq!(unmade.submitted(&barrier(0, 0)), None);
        let texture = Arc::new(7u8);
        assert!(!unmade.is(&texture));
        let mut run = Vec::new();
        unmade.made(&texture, |ran| run = ran);
        assert_eq!(run, [barrier(0, 0), barrier(1, 1)]);
        assert!(unmade.is(&texture) && !unmade.is(&Arc::new(7)));
        assert!(!unmade.owes() && !unmade.may_owe());
        assert_eq!(unmade.submitted(&barrier(2, 2)), Some(texture));
    }

    #[test]
    fn a_texture_with_nothing_kept_runs_nothing() {
        let unmade = Unmade::<u8, Barrier>::new(0);
        assert!(unmade.may_owe());
        unmade.made(&Arc::new(0), |_| panic!("nothing was kept"));
        // One the lists never named.
        Unmade::<u8, Barrier>::new(0).made(&Arc::new(0), |_| panic!("nothing was kept"));
    }

    /// Two threads, a submission and a use that makes the texture, meet at
    /// one barrier again and again: it is recorded once, whoever is first.
    #[test]
    fn a_barrier_is_never_lost_between_two_threads() {
        for round in 0..2000 {
            let unmade = Unmade::<u8, Barrier>::new(0);
            let barrier = Barrier { number: round, sub: 0, layout: [0, 1] };
            assert!(unmade.may_owe());
            let recorded = AtomicU64::new(0);
            std::thread::scope(|scope| {
                scope.spawn(|| {
                    if unmade.submitted(&barrier).is_some() {
                        recorded.fetch_add(1, Relaxed);
                    }
                });
                unmade.made(&Arc::new(0), |ran| {
                    recorded.fetch_add(ran.len() as u64, Relaxed);
                });
            });
            assert_eq!(recorded.load(Relaxed), 1);
        }
    }

    /// What a list of the model does with the one texture.
    #[derive(Clone, Copy, Debug)]
    enum Command {
        /// A barrier of one subresource.
        Barrier(Barrier),
        /// Looks at every subresource.
        Use,
    }

    /// What the card is given: a barrier or a use.
    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    enum Done {
        Barrier(Barrier),
        Use,
    }

    fn next(seed: &mut u64) -> u64 {
        *seed ^= *seed << 13;
        *seed ^= *seed >> 7;
        *seed ^= *seed << 17;
        *seed
    }

    /// Lists of barriers and uses, valid in the order they are submitted in,
    /// read at random moments, each before it is submitted: with the texture
    /// made at its first use, the card gets the barriers of every subresource
    /// in the submitted order and each use in the layouts it was meant for,
    /// as with the texture made at once.
    #[test]
    fn the_card_sees_the_order_the_title_submitted() {
        const SUBS: usize = 3;
        const LAYOUTS: u64 = 4;
        let mut late = [0u32; 3];
        for round in 0..4000u64 {
            let mut seed = 0x9e37_79b9_7f4a_7c15 ^ (round + 1).wrapping_mul(0x2545_f491_4f6c_dd1d);
            // The title: layout 0 is the one the texture is made in.
            let mut now = [0u8; SUBS];
            let mut number = 0;
            let lists: Vec<Vec<Command>> = (0..1 + next(&mut seed) % 6)
                .map(|_| {
                    (0..next(&mut seed) % 5)
                        .map(|_| {
                            if next(&mut seed) % 4 == 0 {
                                return Command::Use;
                            }
                            let sub = next(&mut seed) as usize % SUBS;
                            let to = (now[sub] + 1 + (next(&mut seed) % (LAYOUTS - 1)) as u8) % LAYOUTS as u8;
                            let barrier = Barrier { number, sub, layout: [now[sub], to] };
                            (now[sub], number) = (to, number + 1);
                            Command::Barrier(barrier)
                        })
                        .collect()
                })
                .collect();
            // What the card gets if the texture is there from the start.
            let meant: Vec<Done> = lists
                .iter()
                .flatten()
                .map(|command| match command {
                    Command::Barrier(barrier) => Done::Barrier(*barrier),
                    Command::Use => Done::Use,
                })
                .collect();
            // Read in a random order, each somewhere ahead of its submission.
            let unmade = Unmade::<u8, Barrier>::new(0);
            let mut made: Option<Arc<u8>> = None;
            let mut ran = Vec::new();
            let mut read: Vec<Option<(Vec<Barrier>, Vec<Done>)>> = vec![None; lists.len()];
            let mut card = Vec::new();
            let mut submitted = 0;
            while submitted < lists.len() {
                let at = submitted + next(&mut seed) as usize % (lists.len() - submitted);
                if read[at].is_none() {
                    let (mut owed, mut recorded) = (Vec::new(), Vec::new());
                    let mut opening = true;
                    for command in &lists[at] {
                        if let Command::Barrier(barrier) = command
                            && opening
                            && barrier.layout[0] == 0
                            && unmade.may_owe()
                        {
                            owed.push(*barrier);
                            continue;
                        }
                        // (Any other barrier makes it too.)
                        if made.is_none() {
                            let texture = Arc::new(0);
                            unmade.made(&texture, |barriers| ran = barriers);
                            made = Some(texture);
                        }
                        recorded.push(match command {
                            Command::Barrier(barrier) => Done::Barrier(*barrier),
                            Command::Use => {
                                opening = false;
                                Done::Use
                            }
                        });
                    }
                    read[at] = Some((owed, recorded));
                }
                // Some of the lists read so far go, the ones in front.
                while submitted < lists.len() && next(&mut seed) % 2 == 0 {
                    let Some((owed, recorded)) = read[submitted].take() else { break };
                    late[0] += ran.len() as u32;
                    card.extend(ran.drain(..).map(Done::Barrier));
                    for barrier in owed {
                        if unmade.submitted(&barrier).is_some() {
                            late[1] += 1;
                            card.push(Done::Barrier(barrier));
                        }
                    }
                    card.extend(recorded);
                    submitted += 1;
                }
            }
            // Those of a texture nothing ever used are not recorded at all.
            if made.is_none() {
                assert!(card.is_empty() && meant.iter().all(|done| *done != Done::Use), "round {round}");
                late[2] += 1;
                continue;
            }
            card.extend(ran.drain(..).map(Done::Barrier));
            // Each subresource by itself: barriers in order, uses in the same
            // layouts. (Barriers of two subresources have no order.)
            for sub in 0..SUBS {
                let of = |done: &[Done]| -> Vec<Done> {
                    done.iter().filter(|d| !matches!(d, Done::Barrier(b) if b.sub != sub)).copied().collect()
                };
                assert_eq!(of(&card), of(&meant), "round {round}, subresource {sub}: {lists:?}");
            }
        }
        // (The model comes by every way.)
        assert!(late.iter().all(|&n| n > 100), "{late:?}");
    }
}
