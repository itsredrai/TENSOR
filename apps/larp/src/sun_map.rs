//! TENSOR: the title draws the sun's shadow map at half size where it likes, and how to keep it whole.
//!
//! The sun's four cascades lie one below the other in one depth texture, 1280x5120 on the owner's settings. In some
//! places the title draws them into one of 640x2560 instead: a texel then covers four times the ground, thin things
//! (poles, railings, branches) lose their shadow, and the soft edge, whose compares are spaced by texels, is twice as
//! wide and noisy. One function decides it, asked once a frame (its answer is stored at title+0x84DDA01, by the caller
//! at +0x146E483). As read in the build of [`BUILD`], for the object it is given:
//!
//! - no, if the byte at +0x1a5 or +0x1a8 is set, or that at +0x1a7 while a test of the title's (+0x51B40E0) says yes;
//! - else yes, if the byte at +0x1a4 or +0x1a6 is set;
//! - else what the shadow profile says that the title chooses for the moment (+0x980830, by the number at +0x184 of the
//!   object; the byte at +0x20 of the profile).
//!
//! `LARP_CSM_NO_HALFRES` (a live switch): the answer is always no, and the map stays whole. Off until its cost on a small
//! card and the picture have been looked at: the whole map has four times the texels to fill. With it on or off the
//! title's own answers are counted: a line where they change, with what said yes, and one a minute while there are any.
//!
//! The function, its place, its first instructions and the switch's name are from Tequila (`apps/larp/src/csm_tuning.rs`
//! there, GPL-3.0-or-later), which has them from `lmb-sun-shadow-fix` by Peacerabbit (GPL-3.0-or-later); the counting is
//! our own. Nothing else of that preset is taken: no larger map, no other split of the cascades, no lamps.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use larp_gpu::live::Live;

static WHOLE: Live = Live::new("LARP_CSM_NO_HALFRES", false);

/// The only build the function's place is known for.
const BUILD: &str = "b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93";
/// `half_size(object) -> byte`, and its first three instructions: push rsi, push rdi, sub rsp 58h.
const HALF_SIZE: usize = 0x0328_2450;
const HALF_SIZE_ENTRY: [u8; 6] = [0x56, 0x57, 0x48, 0x83, 0xEC, 0x58];
/// The object's five bytes that the function reads, +0x1a4 to +0x1a8.
const FLAGS: usize = 0x1A4;
/// Where the object has the number of its shadow profile (a dword, read by the function at +0x980830).
const PROFILE: usize = 0x184;

type HalfSize = unsafe extern "system" fn(*const u8) -> u8;
/// The function as it was.
static ORIGINAL: AtomicUsize = AtomicUsize::new(0);

/// What said yes, in the order the title asks.
fn who(flags: [u8; 5]) -> &'static str {
    match flags {
        [a, ..] if a != 0 => "its flag +0x1a4",
        [_, _, c, ..] if c != 0 => "its flag +0x1a6",
        _ => "its shadow profile",
    }
}

/// Lines a minute about changes of the answer.
const MOST_LINES: u32 = 20;

/// The title's answers since the last line of a minute.
struct Answers {
    /// The last one, and how many like it there were in a row.
    last: Option<bool>,
    row: u64,
    minute: Option<Instant>,
    /// Frames at whole and at half size as the title wants them, those of the latter that were kept whole, and changes.
    whole: u64,
    half: u64,
    kept: u64,
    changes: u32,
}

impl Answers {
    const fn new() -> Self {
        Answers { last: None, row: 0, minute: None, whole: 0, half: 0, kept: 0, changes: 0 }
    }

    /// An answer of the title's; `keep`: it is not followed. The lines there are to say: of a change, of the minute.
    fn note(&mut self, now: Instant, half: bool, keep: bool, flags: [u8; 5], profile: u32) -> [Option<String>; 2] {
        let from = *self.minute.get_or_insert(now);
        // (The first answer is told as a change if it is yes: whole is what is taken for granted.)
        let changed = self.last.map_or(half, |last| last != half);
        let row = self.row;
        self.row = if changed { 1 } else { row + 1 };
        self.last = Some(half);
        *(if half { &mut self.half } else { &mut self.whole }) += 1;
        self.kept += u64::from(half && keep);
        self.changes += u32::from(changed);
        let change = (changed && self.changes <= MOST_LINES).then(|| {
            let wants = if half { format!("at half size ({} says so)", who(flags)) } else { "whole".to_owned() };
            let kept = if half && keep { "; it is kept whole" } else { "" };
            format!(
                "sun's shadow map: the title wants it {wants} after {row} frames otherwise, flags +0x1a4.. \
                 {flags:?}, profile {profile}{kept}"
            )
        });
        if now.duration_since(from) < Duration::from_secs(60) {
            return [change, None];
        }
        let minute = (self.half != 0 || self.changes != 0).then(|| {
            format!(
                "sun's shadow map, the last {} s: the title wanted it whole in {} frames and at half size in {} ({} of them \
                 kept whole), {} changes",
                now.duration_since(from).as_secs(),
                self.whole,
                self.half,
                self.kept,
                self.changes,
            )
        });
        *self = Answers { last: self.last, row: self.row, minute: Some(now), ..Answers::new() };
        [change, minute]
    }
}

/// In place of the title's function.
unsafe extern "system" fn half_size(object: *const u8) -> u8 {
    static ANSWERS: Mutex<Answers> = Mutex::new(Answers::new());
    // SAFETY: the trampoline that `install` stored before the title could call this, of the function's own signature.
    let original: HalfSize = unsafe { std::mem::transmute(ORIGINAL.load(Ordering::Acquire)) };
    // SAFETY: the title's own argument.
    let answer = unsafe { original(object) };
    // SAFETY: bytes of the object that the function itself has just read some of.
    let flags = unsafe { object.add(FLAGS).cast::<[u8; 5]>().read() };
    // SAFETY: as above, the number that the function goes by where no flag decides.
    let profile = unsafe { object.add(PROFILE).cast::<u32>().read_unaligned() };
    let keep = WHOLE.on();
    let lines = ANSWERS.lock().unwrap_or_else(PoisonError::into_inner).note(Instant::now(), answer != 0, keep, flags, profile);
    for line in lines.into_iter().flatten() {
        tracing::info!("{line}");
    }
    if keep { 0 } else { answer }
}

/// Detours the function in the image at `base`, if it is the build we have it for. Call before the title runs.
pub fn install(blake3_hex: &str, base: usize) {
    const WITHOUT: &str = "the sun's shadow map has the size the title gives it";
    if blake3_hex != BUILD {
        tracing::warn!("hook: none for this build (sun's shadow map): {WITHOUT}");
        return;
    }
    // SAFETY: the place is for this exact image (its hash), mapped at `base`, its entry compared by the call: three whole
    // instructions without a relative operand, and no branch into them; the replacement has the function's signature and
    // no title code runs yet.
    match unsafe { larp_loader::detour(base + HALF_SIZE, &HALF_SIZE_ENTRY, &[], half_size as *const () as usize, &ORIGINAL) } {
        Ok(()) => tracing::info!(kept_whole = WHOLE.on(), "hook: the sun's shadow map at half size, title+{HALF_SIZE:#x}"),
        Err(e) => tracing::warn!("hook: the sun's shadow map at title+{HALF_SIZE:#x} not placed: {e}; {WITHOUT}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_said_yes_is_the_first_the_title_asks() {
        assert_eq!(who([1, 0, 1, 0, 0]), "its flag +0x1a4");
        assert_eq!(who([0, 0, 1, 0, 0]), "its flag +0x1a6");
        // +0x1a7 counts for a no only, and only with the title's other test.
        assert_eq!(who([0, 0, 0, 1, 0]), "its shadow profile");
    }

    #[test]
    fn answers_and_their_changes_are_counted() {
        let mut answers = Answers::new();
        let now = Instant::now();
        let none = [None, None];
        assert_eq!(answers.note(now, false, false, [0; 5], 2), none);
        assert_eq!(answers.note(now, false, false, [0; 5], 2), none);
        let [change, minute] = answers.note(now, true, true, [0, 0, 1, 0, 0], 2);
        assert_eq!(minute, None);
        assert_eq!(
            change.as_deref(),
            Some(
                "sun's shadow map: the title wants it at half size (its flag +0x1a6 says so) after 2 frames otherwise, \
                 flags +0x1a4.. [0, 0, 1, 0, 0], profile 2; it is kept whole"
            )
        );
        assert_eq!(answers.note(now, true, true, [0, 0, 1, 0, 0], 2), none);
        let [change, minute] = answers.note(now + Duration::from_secs(60), false, true, [0; 5], 2);
        assert!(change.is_some_and(|line| line.contains("wants it whole after 2 frames otherwise")));
        let minute = minute.expect("a minute is over");
        assert!(minute.contains("whole in 3 frames and at half size in 2 (2 of them kept whole), 2 changes"), "{minute}");
        // A minute without half a map has no line.
        assert_eq!(answers.note(now + Duration::from_secs(121), false, true, [0; 5], 2), none);
    }

    #[test]
    fn a_minute_tells_so_many_changes_and_counts_the_rest() {
        let mut answers = Answers::new();
        let now = Instant::now();
        let told = (0..100).filter(|k| answers.note(now, k % 2 == 0, false, [0; 5], 2)[0].is_some()).count();
        assert_eq!((told, answers.changes), (MOST_LINES as usize, 100));
    }
}
