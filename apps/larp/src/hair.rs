//! TENSOR: how far from the camera hair is simulated, and its smallest pieces are drawn.
//!
//! The title draws hair as strands, and decides for each piece in view (a head's hair, its brows, lashes, beard,
//! stray hairs) what it gets of them in one function ([`larp_game::hooks::Hair::level`]): whether there are strands at
//! all, how many, whether they are simulated, and how far they have faded. All of it follows from the distance to the
//! camera (seen through a lens of 53 degrees) and from numbers the piece's file brings. A head's hair has strands up to
//! 100 metres and is simulated up to 20 to 40; the small pieces end at 5 to 10.
//!
//! What a piece costs hardly depends on how many strands it has left: a call for each step of it, 7 us even with next
//! to none. And there is no cheaper hair behind the strands: without them a head has only what is painted on it. So
//! strands stay where the title has them, and two things end nearer:
//!
//! `LARP_HAIR_STILL` (a live switch): the simulation of hair farther than [`NEAR`] metres. It ends as the title ends
//! it: the strands go over to how they lie at rest, on a head that moves as before.
//! `LARP_HAIR_SMALL` (a live switch): the small pieces, with the title's own fading.
//! Both are off until the picture has been looked at. `LARP_HAIR_TELL` says what each piece was asked for and got.

use std::collections::BTreeMap;
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::time::{Duration, Instant};

use larp_gpu::live::Live;

static STILL: Live = Live::new("LARP_HAIR_STILL", false);
static SMALL: Live = Live::new("LARP_HAIR_SMALL", false);
static TELL: Live = Live::new("LARP_HAIR_TELL", false);

/// Metres from the camera up to which hair is the title's own: the player's, on foot and in a car, and that of people
/// close by.
const NEAR: f32 = 5.0;
/// How much farther than it is each metre beyond [`NEAR`] counts: for the simulation, and for the small pieces.
const STILL_STEEPER: f32 = 6.0;
const SMALL_STEEPER: f32 = 3.0;
/// A piece whose strands end this near is a small one.
const SMALL_END: f32 = 10.0;

/// The distance that counts for hair `real` metres away (both as through the title's lens of 53 degrees).
fn farther(real: f32, steeper: f32) -> f32 {
    if real > NEAR { NEAR + (real - NEAR) * steeper } else { real }
}

/// The start of the numbers a piece's file brings.
#[repr(C)]
struct File {
    _0: f32,
    /// Beyond this there are no strands, and from `fade` on they fade.
    end: f32,
    fade: f32,
    /// Where they stop casting shadows, and the third view's end.
    shadow_end: f32,
    third_end: f32,
    /// The simulation goes over to rest from `calm` to `still`.
    still: f32,
    calm: f32,
}

/// What the title says of the simulation at `metres`: how much of it there is (255: all; it has no steps from a third
/// down), and how far the strands follow it (0: they lie at rest).
fn simulated(metres: f32, still: f32, calm: f32) -> (u8, f32) {
    if metres.is_nan() || metres >= still {
        return (0, 0.0);
    }
    let follow = if still > calm { 1.0 - ((metres - calm) / (still - calm)).clamp(0.0, 1.0) } else { 1.0 };
    (((1.0 - metres / still).max(0.0) * 255.0) as u8, follow)
}

type Level = unsafe extern "system" fn(
    f32, f32, *const File, u32, f32, f32, u8, u8, u8, u8,
    *mut f32, *mut f32, *mut f32, *mut f32, *mut u8, *mut f32, *mut f32, *mut u8, *mut u8,
) -> u8;

/// The function as it was, and the title's lens factor (`2 tan(fov / 2)`, a f32 it writes every frame).
static LEVEL: AtomicUsize = AtomicUsize::new(0);
static LENS: AtomicUsize = AtomicUsize::new(0);

/// In place of `hair_level(..)`: one piece of hair, on whichever of the title's threads draws its owner.
#[allow(clippy::too_many_arguments)]
unsafe extern "system" fn level(
    scale: f32, size: f32, file: *const File, points: u32, distance: f32, coverage: f32, seen: u8, shadow: u8, third: u8, fixed: u8,
    share: *mut f32, share_shadow: *mut f32, share_third: *mut f32, detail: *mut f32, moving: *mut u8, fade: *mut f32, follow: *mut f32,
    near_a: *mut u8, near_b: *mut u8,
) -> u8 {
    // SAFETY: the function as it was, of this signature.
    let was: Level = unsafe { std::mem::transmute(LEVEL.load(Relaxed)) };
    // SAFETY: the title's global, aligned, and the piece's numbers, which the function reads too.
    let (lens, (end, still, calm)) = unsafe { ((LENS.load(Relaxed) as *const f32).read_volatile(), ((*file).end, (*file).still, (*file).calm)) };
    let real = distance * lens;
    // (`fixed`: a head the title draws apart from the world, at a distance of its own.)
    let ours = fixed == 0 && real > NEAR && lens > 0.0 && real.is_finite();
    let asked = if ours && end <= SMALL_END && SMALL.on() { farther(real, SMALL_STEEPER) } else { real };
    // SAFETY: the title's own arguments, of which only the distance may be another.
    let got = unsafe {
        was(
            scale, size, file, points, if asked == real { distance } else { asked / lens }, coverage, seen, shadow, third, fixed, share,
            share_shadow, share_third, detail, moving, fade, follow, near_a, near_b,
        )
    };
    if got != 0 && ours && STILL.on() {
        let (some, followed) = simulated(farther(real, STILL_STEEPER), still, calm);
        // SAFETY: two results the title has just written; never more than it said.
        unsafe {
            *moving = (*moving).min(some);
            *follow = (*follow).min(followed);
        }
    }
    if TELL.on() {
        // SAFETY: the results of a call that said yes, and the piece's numbers.
        unsafe {
            let (share, detail, moving) = if got != 0 { (*share, *detail, *moving) } else { (0.0, 0.0, 0) };
            tell(file, points, real, asked, seen, shadow, fixed, share, detail, moving, got);
        }
    }
    got
}

struct Said {
    from: Option<Instant>,
    heads: BTreeMap<(usize, u32), String>,
    calls: u32,
}

/// The last head of each file and metre, said every five seconds.
#[cold]
#[allow(clippy::too_many_arguments)]
unsafe fn tell(
    file: *const File, points: u32, real: f32, asked: f32, seen: u8, shadow: u8, fixed: u8, share: f32, detail: f32, moving: u8, got: u8,
) {
    static SAID: Mutex<Said> = Mutex::new(Said { from: None, heads: BTreeMap::new(), calls: 0 });
    let Ok(mut said) = SAID.lock() else { return };
    said.calls += 1;
    if said.heads.len() < 96 {
        // SAFETY: the hair's numbers, 0x60 bytes of them read by the title itself.
        let numbers = unsafe { std::slice::from_raw_parts(file.cast::<f32>(), 24) };
        let line = format!(
            "{real:.1} m asked {asked:.1} seen {seen} shadow {shadow} fixed {fixed}: strands {got} share {share:.3} detail {detail:.2} \
             moving {moving} points {points} file {numbers:.2?}"
        );
        said.heads.insert((file as usize, real as u32), line);
    }
    let from = *said.from.get_or_insert_with(Instant::now);
    if from.elapsed() > Duration::from_secs(5) {
        tracing::info!("hair: {} calls, {} heads by file and metre", said.calls, said.heads.len());
        for line in said.heads.values() {
            tracing::info!("hair: {line}");
        }
        said.heads.clear();
        said.calls = 0;
        said.from = Some(Instant::now());
    }
}

/// Detours the function in the image at `base`, if it is a build we have it for. Call before the title runs.
pub fn install(blake3_hex: &str, base: usize) {
    const WITHOUT: &str = "hair is simulated as far as the title has it";
    let Some(h) = larp_game::hooks::hooks(blake3_hex).and_then(|h| h.hair.as_ref()) else {
        tracing::warn!("hook: none for this build (hair): {WITHOUT}");
        return;
    };
    LENS.store(base + h.lens, Relaxed);
    let f = &h.level;
    // SAFETY: the table is for this exact image (its hash), mapped at `base`, its entry compared by the call; the
    // replacement has the function's signature and no title code runs yet.
    match unsafe { larp_loader::detour(base + f.rva, f.entry, f.rip_relative, level as *const () as usize, &LEVEL) } {
        Ok(()) => tracing::debug!("hook: hair_level at title+{:#x}", f.rva),
        Err(e) => tracing::warn!("hook: hair_level at title+{:#x} not placed: {e}; {WITHOUT}", f.rva),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn near_hair_stays_and_nothing_jumps() {
        assert_eq!(farther(3.0, 6.0), 3.0);
        assert_eq!(farther(5.0, 6.0), 5.0);
        assert_eq!(farther(8.0, 6.0), 23.0);
        assert!(farther(5.001, 6.0) < 5.01);
    }

    #[test]
    fn the_simulation_is_what_the_title_said() {
        // As read in the street: metres, the file's numbers, what the title answered.
        for (metres, still, calm, said) in [(8.0, 32.0, 28.0, 191), (4.9, 20.0, 16.0, 192), (15.9, 40.0, 36.0, 153), (4.7, 5.0, 4.0, 16)] {
            let (some, _) = simulated(metres, still, calm);
            assert!((i32::from(some) - said).abs() <= 2, "{metres}: {some}, not {said}");
        }
        assert_eq!(simulated(10.0, 20.0, 16.0).1, 1.0);
        assert_eq!(simulated(18.0, 20.0, 16.0).1, 0.5);
        assert_eq!(simulated(20.0, 20.0, 16.0), (0, 0.0));
        assert_eq!(simulated(f32::NAN, 20.0, 16.0), (0, 0.0));
        assert_eq!(simulated(1.0, 0.0, 0.0), (0, 0.0));
    }

    #[test]
    fn the_numbers_lie_where_the_title_reads_them() {
        assert_eq!(std::mem::offset_of!(File, end), 0x4);
        assert_eq!(std::mem::offset_of!(File, still), 0x14);
        assert_eq!(std::mem::offset_of!(File, calm), 0x18);
    }
}
