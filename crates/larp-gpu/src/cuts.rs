//! TENSOR: camera cuts the title does not tell its upscaler of.
//!
//! The title's dispatch says when the frames before no longer count, and says so after a load and at some of the cuts of
//! its scenes only. At any other one the upscaler blends the old shot into the new, the generated pictures between the two
//! are moved out of both, and what is recorded every few frames is of the shot before. The camera tells such a cut: it
//! stands where no movement took it.
//!
//! Judged by the camera's step from one dispatch to the next against the step before, and not by its speed: the times of
//! the dispatches say little of the frames' (2 ms, then 140, for two frames of 71). A step the camera already had may come
//! again, or up to [`LONGER`] times over, where a frame took longer; what is left of it is the jump. The player's own
//! camera also swings about the player, by a whole turn between two frames if the mouse says so, and that is taken off
//! too ([`ARM`]). Where the title films with another camera ([`crate::dlssfg::set_scripted_source`]) nobody turns it, and
//! a shot from two metres to the side is told by the turn that comes with it.
//!
//! A cut seen where there is none costs one of the title's frames without pictures before it, and the upscaler its
//! history. `LARP_CUTS=0`: only the title's word counts.

use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use crate::dlssfg::Camera;

static ON: crate::live::Live = crate::live::Live::new("LARP_CUTS", true);

/// How many times the step before a frame's own may be: 40 ms, then a stop of 320.
const LONGER: f64 = 8.0;
/// Metres from the player's camera to what it swings about, at most: behind a truck.
const ARM: f64 = 12.0;
/// Metres the player's camera may jump beyond that: pulled in by a wall, from the shoulder into the head. (A car at
/// 55 m/s makes 5.5 at 10 frames a second, so a crash or a start is well within.)
const JUMP: f64 = 8.0;
/// The same with no step before it known: 100 m/s, 5 frames a second.
const JUMP_UNKNOWN: f64 = 20.0;
/// Metres another camera may jump, with and without a step before; twice what it moved comes on top.
const FILMED: f64 = 0.5;
const FILMED_UNKNOWN: f64 = 3.0;
/// Of a shot from nearly the same place: metres, degrees (twice the turn before on top) and how much longer or shorter
/// the lens is.
const ASIDE: f64 = 0.15;
const TURNED: f64 = 8.0;
/// Degrees, where no turn before is known.
const TURNED_UNKNOWN: f64 = 25.0;
const LENS: f64 = 1.2;
/// Frames another camera's limits hold on after the title is back with the player's: its cameras are a frame or two
/// ahead of the frame that is drawn, and the way back is a cut too.
const LINGER: u32 = 3;

/// A camera's place, what it looks along, the rows of its turn, and its lens.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Shot {
    at: [f64; 3],
    rows: [[f64; 3]; 3],
    /// Half the height of the picture, one metre ahead.
    lens: f64,
}

/// How a camera got from one frame to the next.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Step {
    moved: [f64; 3],
    degrees: f64,
}

#[derive(Default)]
struct Past {
    shot: Option<Shot>,
    step: Option<Step>,
    /// Frames another camera's limits still hold for.
    filmed: u32,
    /// The last frame began with a cut found here. What the camera does behind it is not known yet: a shot from a car at
    /// 25 m/s would be cut in each of its frames, for each cut leaves no step to judge the next one by.
    found: bool,
}

static PAST: Mutex<Past> = Mutex::new(Past { shot: None, step: None, filmed: 0, found: false });
/// When the last shot of a scene began, by the title's word or ours.
static CUT_AT: Mutex<Option<Instant>> = Mutex::new(None);
/// When the frames before last stopped counting, whoever filmed.
static ANEW_AT: Mutex<Option<Instant>> = Mutex::new(None);
/// Cuts since they were last asked for: the title's, ours.
static CUTS: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];
/// The title's frames since then, and those another camera than the player's was on in.
static FRAMES: [AtomicU64; 2] = [const { AtomicU64::new(0) }; 2];

fn dot(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

/// `a` less `by` times `b`.
fn less(a: [f64; 3], by: f64, b: [f64; 3]) -> [f64; 3] {
    [a[0] - by * b[0], a[1] - by * b[1], a[2] - by * b[2]]
}

/// What `moved` leaves of itself with the best of 0 to `u_most` times `u` and 0 to `v_most` times `v` taken off.
fn left(moved: [f64; 3], (u, u_most): ([f64; 3], f64), (v, v_most): ([f64; 3], f64)) -> f64 {
    let one = |from: [f64; 3], along: [f64; 3], most: f64| {
        let square = dot(along, along);
        if square > 1e-12 { less(from, (dot(from, along) / square).clamp(0.0, most), along) } else { from }
    };
    // The best on each of the four edges of what is allowed, and within it.
    let mut best = f64::INFINITY;
    let mut take = |rest: [f64; 3]| best = best.min(dot(rest, rest));
    for edge in [0.0, u_most] {
        take(one(less(moved, edge, u), v, v_most));
    }
    for edge in [0.0, v_most] {
        take(one(less(moved, edge, v), u, u_most));
    }
    let (uu, vv, uv) = (dot(u, u), dot(v, v), dot(u, v));
    let area = uu * vv - uv * uv;
    if area > 1e-9 * uu * vv && area > 1e-18 {
        let (mu, mv) = (dot(moved, u), dot(moved, v));
        let (a, b) = ((mu * vv - mv * uv) / area, (mv * uu - mu * uv) / area);
        if (0.0..=u_most).contains(&a) && (0.0..=v_most).contains(&b) {
            take(less(less(moved, a, u), b, v));
        }
    }
    best.sqrt()
}

impl Shot {
    fn of(camera: &Camera) -> Option<Shot> {
        let row = |k: usize| [0, 1, 2].map(|n| f64::from(camera.matrix[k][n]));
        let shot = Shot { at: row(3), rows: [row(0), row(1), row(2)], lens: (f64::from(camera.fov_degrees).to_radians() / 2.0).tan() };
        let known = shot.at.iter().all(|x| x.is_finite())
            && shot.rows.iter().all(|r| (dot(*r, *r) - 1.0).abs() < 0.05)
            && shot.lens.is_finite()
            && shot.lens > 0.0;
        known.then_some(shot)
    }

    fn step_from(&self, was: &Shot) -> Step {
        let trace: f64 = (0..3).map(|k| dot(self.rows[k], was.rows[k])).sum();
        Step { moved: less(self.at, 1.0, was.at), degrees: ((trace - 1.0) / 2.0).clamp(-1.0, 1.0).acos().to_degrees() }
    }
}

/// Whether the camera was put where it is, and not moved there.
fn jumped(was: &Shot, now: &Shot, before: Option<Step>, filmed: bool) -> bool {
    let step = now.step_from(was);
    let (moved, turned) = before.map_or(([0.0; 3], 0.0), |b| (b.moved, b.degrees));
    let speed = dot(moved, moved).sqrt();
    if filmed {
        let jump = left(step.moved, (moved, LONGER), ([0.0; 3], 0.0));
        let lens = (now.lens / was.lens).max(was.lens / now.lens);
        let (most, most_turned) =
            if before.is_some() { (FILMED + 2.0 * speed, TURNED + 2.0 * turned) } else { (FILMED_UNKNOWN, TURNED_UNKNOWN) };
        return jump > most || jump > ASIDE && (step.degrees > most_turned || lens > LENS);
    }
    // A camera's third row looks back: one that swings about a point ahead moves by the arm times the row's change.
    let swing = less(now.rows[2], 1.0, was.rows[2]);
    let most = if before.is_some() { JUMP + 2.0 * speed } else { JUMP_UNKNOWN };
    left(step.moved, (moved, LONGER), (swing, ARM)) > most
}

impl Past {
    /// The next frame's shot. Whether it begins with a cut the title said nothing of.
    fn next(&mut self, reset: bool, shot: Option<Shot>, filmed: bool) -> bool {
        let tight = filmed || self.filmed > 0;
        self.filmed = if filmed { LINGER } else { self.filmed.saturating_sub(1) };
        let found = std::mem::take(&mut self.found);
        let (Some(now), Some(was)) = (shot, self.shot) else {
            // Nothing to compare with, here or in the next frame.
            (self.shot, self.step) = (shot, None);
            return false;
        };
        let cut = !reset && !found && jumped(&was, &now, self.step, tight);
        self.found = cut;
        self.shot = Some(now);
        self.step = (!reset && !cut).then(|| now.step_from(&was));
        cut
    }
}

/// The title dispatches its upscaler for a frame seen by `camera`; `reset` is its word that the frames before do not
/// count. Whether they do not. Once for each dispatch, in the order they are recorded in.
pub(crate) fn anew(reset: bool, camera: Option<&Camera>) -> bool {
    let filmed = crate::dlssfg::scripted_now();
    let mut past = PAST.lock().unwrap_or_else(PoisonError::into_inner);
    let (was, step) = (past.shot, past.step);
    let cut = past.next(reset, camera.and_then(Shot::of), filmed) && ON.on();
    if let (true, Some(was), Some(now)) = (cut, was, past.shot) {
        let jump = now.step_from(&was);
        tracing::debug!(
            metres = format_args!("{:.2}", dot(jump.moved, jump.moved).sqrt()),
            degrees = format_args!("{:.1}", jump.degrees),
            metres_before = format_args!("{:.2}", step.map_or(f64::NAN, |s| dot(s.moved, s.moved).sqrt())),
            lens = format_args!("{:.2}", now.lens / was.lens),
            filmed,
            "camera cut: the title said nothing of it"
        );
    }
    CUTS[0].fetch_add(u64::from(reset), Relaxed);
    CUTS[1].fetch_add(u64::from(cut), Relaxed);
    FRAMES[0].fetch_add(1, Relaxed);
    FRAMES[1].fetch_add(u64::from(filmed), Relaxed);
    if reset || cut {
        *ANEW_AT.lock().unwrap_or_else(PoisonError::into_inner) = Some(Instant::now());
    }
    if filmed && (reset || cut) {
        *CUT_AT.lock().unwrap_or_else(PoisonError::into_inner) = Some(Instant::now());
    }
    reset || cut
}

/// Whether the frames before stopped counting less than `within` ago, by the title's word or the camera's: a shot of a
/// scene, a load, a jump to another place.
pub(crate) fn lately(within: Duration) -> bool {
    ANEW_AT.lock().unwrap_or_else(PoisonError::into_inner).is_some_and(|at| at.elapsed() < within)
}

/// Whether a shot of a scene began less than `within` ago.
pub(crate) fn just_cut(within: Duration) -> bool {
    CUT_AT.lock().unwrap_or_else(PoisonError::into_inner).is_some_and(|at| at.elapsed() < within)
}

/// What there was since the last time, in words.
pub(crate) fn taken() -> String {
    let [told, found, frames, filmed] = [&CUTS[0], &CUTS[1], &FRAMES[0], &FRAMES[1]].map(|count| count.swap(0, Relaxed));
    format!("{told} cuts the title told of and {found} its camera alone, {filmed} of {frames} frames not from the player's camera")
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A camera at `at` that looks along `turn` and `tilt` degrees, with a lens of `fov` degrees.
    fn shot(at: [f64; 3], turn: f64, tilt: f64, fov: f64) -> Shot {
        let ((s, c), (ts, tc)) = (turn.to_radians().sin_cos(), tilt.to_radians().sin_cos());
        let ahead = [-s * tc, c * tc, ts];
        Shot { at, rows: [[c, s, 0.0], [s * ts, -c * ts, tc], ahead.map(|x| -x)], lens: (fov.to_radians() / 2.0).tan() }
    }

    /// The player's camera `arm` metres behind `player`.
    fn behind(player: [f64; 3], arm: f64, turn: f64) -> Shot {
        let there = shot([0.0; 3], turn, -10.0, 50.0);
        Shot { at: less(player, -arm, there.rows[2]), ..there }
    }

    /// Which of the frames begin with a cut.
    fn cuts(shots: &[Shot], filmed: bool) -> Vec<usize> {
        let mut past = Past::default();
        (0..shots.len()).filter(|&i| past.next(false, Some(shots[i]), filmed)).collect()
    }

    #[test]
    fn a_camera_is_read_from_the_titles_matrix() {
        let camera = Camera {
            matrix: [[1.0, 0.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, -1.0, 0.0, 0.0], [10.0, 20.0, 30.0, 1.0]],
            near: 0.1,
            far: 5000.0,
            fov_degrees: 90.0,
            aspect: 16.0 / 9.0,
        };
        let read = Shot::of(&camera).unwrap();
        assert!((read.lens - 1.0).abs() < 1e-6 && read.at == [10.0, 20.0, 30.0]);
        assert_eq!(read.rows, shot([0.0; 3], 0.0, 0.0, 90.0).rows);
        let mut wrong = camera;
        wrong.matrix = [[0.0; 4]; 4];
        assert!(Shot::of(&wrong).is_none());
        wrong = camera;
        wrong.matrix[3][0] = f32::NAN;
        assert!(Shot::of(&wrong).is_none());
    }

    #[test]
    fn the_mouse_never_makes_a_cut() {
        // Half a turn between two frames about a player five metres ahead, about one who runs, and in the player's head.
        for arm in [0.0, 5.0, 11.0] {
            for flick in [40.0, 90.0, 180.0, -170.0] {
                let at = |i: f64| [0.0, 0.7 * i, 0.0];
                let shots = [
                    behind(at(0.0), arm, 0.0),
                    behind(at(1.0), arm, 0.0),
                    behind(at(2.0), arm, flick),
                    behind(at(3.0), arm, flick),
                    behind(at(4.0), arm, 0.0),
                ];
                assert!(cuts(&shots, false).is_empty(), "{arm} m, {flick} degrees");
            }
        }
        // Another camera turned on the spot is no cut either: a free one the mouse turns.
        let spot = [0.0, 0.0, 60.0, 60.0, -100.0].map(|turn| shot([3.0, 4.0, 5.0], turn, 0.0, 50.0));
        assert!(cuts(&spot, true).is_empty());
    }

    #[test]
    fn a_fast_car_never_makes_a_cut() {
        // 55 m/s at 10 frames a second, a stop of 250 ms, a crash, and the start.
        let mut road = 0.0;
        let along = [5.5, 5.5, 13.75, 5.5, 0.2, 0.0, 0.0, 3.0, 5.5].map(|step: f64| {
            road += step;
            behind([0.0, road, 0.0], 7.0, 0.0)
        });
        assert!(cuts(&along, false).is_empty());
        // Round a corner, while the player looks to the other side.
        let round = [0.0f64, 20.0, 40.0, 60.0].map(|angle| {
            let (s, c) = angle.to_radians().sin_cos();
            behind([30.0 * c, 30.0 * s, 0.0], 7.0, -2.0 * angle)
        });
        assert!(cuts(&round, false).is_empty());
        // Pulled in by a wall, and into the car.
        let wall = [6.0, 6.0, 1.0, 1.0, 0.0].map(|arm| behind([0.0; 3], arm, 30.0));
        assert!(cuts(&wall, false).is_empty());
    }

    #[test]
    fn the_player_put_elsewhere_is_a_cut() {
        let there = [0.0, 0.5, 1.0].map(|y| behind([0.0, y, 0.0], 5.0, 0.0));
        let shots = [there[0], there[1], there[2], behind([400.0, 20.0, 0.0], 5.0, 0.0), behind([400.0, 20.5, 0.0], 5.0, 0.0)];
        assert_eq!(cuts(&shots, false), [3]);
    }

    #[test]
    fn a_scenes_shots_are_cuts_and_its_movements_are_not() {
        // Two who talk, two metres apart: over one's shoulder, over the other's, then nearer with a longer lens.
        let (one, other) = (shot([0.0, -1.0, 1.7], 10.0, 0.0, 40.0), shot([0.4, 3.0, 1.7], 170.0, 0.0, 40.0));
        let near = shot([0.2, -0.6, 1.7], 8.0, 0.0, 25.0);
        assert_eq!(cuts(&[one, one, other, other, near, near, one], true), [2, 4, 6]);
        // One that goes along, starts, stops, and is held in a hand.
        let mut x = 0.0f64;
        let dolly = [0.0, 0.02, 0.08, 0.15, 0.15, 0.6, 0.15, 0.05, 0.0, 0.01].map(|step: f64| {
            x += step;
            shot([x, 0.0, 1.5], 40.0 * x, 3.0 * x.sin(), 35.0)
        });
        assert!(cuts(&dolly, true).is_empty());
        // Beside a car at 25 m/s, with a frame of 300 ms among those of 80.
        let mut road = 0.0;
        let beside = [2.0, 2.0, 7.5, 2.0, 2.0].map(|step: f64| {
            road += step;
            shot([road, 0.0, 1.0], 5.0, 0.0, 45.0)
        });
        assert!(cuts(&beside, true).is_empty());
    }

    #[test]
    fn a_shot_that_moves_fast_is_cut_once() {
        let still = shot([0.0, -1.0, 1.7], 10.0, 0.0, 40.0);
        // Then beside a car at 5 m a frame, or about somebody by 15 degrees a frame.
        let along = [0.0, 5.0, 10.0, 15.0, 20.0].map(|x| shot([100.0 + x, 0.0, 1.0], 0.0, 0.0, 45.0));
        let about = [0.0, 15.0, 30.0, 45.0, 60.0].map(|turn| behind([50.0, 0.0, 1.0], 3.0, turn));
        for fast in [along, about] {
            let shots: Vec<Shot> = [still, still].into_iter().chain(fast).collect();
            assert_eq!(cuts(&shots, true), [2]);
        }
        // The player put into a jet, 25 m a frame.
        let jet = [0.0, 25.0, 50.0, 75.0].map(|y| behind([900.0, y, 0.0], 20.0, 0.0));
        let shots: Vec<Shot> = [still, still].into_iter().chain(jet).collect();
        assert_eq!(cuts(&shots, false), [2]);
        // Two shots of two frames each are told apart still.
        let other = shot([0.4, 3.0, 1.7], 170.0, 0.0, 40.0);
        assert_eq!(cuts(&[still, still, other, other, still, still], true), [2, 4]);
    }

    #[test]
    fn the_way_out_of_a_scene_is_judged_as_the_scene() {
        let (scene, player) = (shot([0.0, -1.0, 1.7], 10.0, 0.0, 40.0), behind([0.5, 1.0, 1.2], 3.0, 150.0));
        // The title is back with the player's camera a frame before the picture is.
        let mut past = Past::default();
        assert!(!past.next(false, Some(scene), true) && !past.next(false, Some(scene), true));
        assert!(!past.next(false, Some(scene), false) && past.next(false, Some(player), false));
        // Later the same is the player's turn.
        for _ in 0..LINGER {
            assert!(!past.next(false, Some(player), false));
        }
        assert!(!past.next(false, Some(behind([0.5, 1.0, 1.2], 3.0, 10.0)), false));
    }

    #[test]
    fn what_the_title_says_is_not_counted_twice() {
        let (one, other) = (shot([0.0; 3], 0.0, 0.0, 40.0), shot([90.0, 0.0, 0.0], 90.0, 0.0, 40.0));
        let mut past = Past::default();
        assert!(!past.next(false, Some(one), true) && !past.next(true, Some(other), true));
        assert_eq!(past.step, None);
        // The first step of a shot is not known to be a movement, so more of it is let pass.
        assert!(!past.next(false, Some(shot([92.0, 0.0, 0.0], 90.0, 0.0, 40.0)), true));
        // Without a camera nothing is judged, nor in the frame behind.
        assert!(!past.next(false, None, true) && !past.next(false, Some(one), true));
    }

    #[test]
    fn what_is_left_of_a_step() {
        let (x, y) = ([1.0, 0.0, 0.0], [0.0, 1.0, 0.0]);
        let near = |a: f64, b: f64| (a - b).abs() < 1e-9;
        assert!(near(left([3.0, 4.0, 0.0], (x, 8.0), (y, 12.0)), 0.0));
        assert!(near(left([3.0, 4.0, 2.0], (x, 8.0), (y, 12.0)), 2.0));
        assert!(near(left([-3.0, 4.0, 0.0], (x, 8.0), (y, 12.0)), 3.0));
        assert!(near(left([11.0, 16.0, 0.0], (x, 8.0), (y, 12.0)), 5.0));
        assert!(near(left([3.0, 4.0, 0.0], ([0.0; 3], 8.0), ([0.0; 3], 12.0)), 5.0));
        // Two that are the same way.
        assert!(near(left([15.0, 0.0, 1.0], (x, 8.0), (x, 12.0)), 1.0));
    }
}
