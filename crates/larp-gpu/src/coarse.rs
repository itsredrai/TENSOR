//! TENSOR: the dearest materials shaded for two pixels of the picture at once.
//!
//! In the tall part of the city two materials took a fifth of the card's time on a GTX 1650: the road, whose program reads up
//! to a hundred textures a pixel, and the paint of cars. Variable rate shading runs such a program once for two pixels that
//! lie side by side; edges and depth stay as fine as they were, and only what the program itself makes, colours and normals,
//! is as coarse as the texture of a surface seen from a little farther. A road runs away from the camera: its texture is
//! pressed together from top to bottom and drawn out from side to side, which is why the two lie side by side.
//!
//! The walls of houses are drawn so on a card of less than 5 GB, since 1.8.8: they look the same in the shots compared, and
//! what it gains is not measured. `LARP_COARSE_WALLS=0` turns that off; `=1` asks for it on any card.
//!
//! The rest is off until it is measured. (It was once, in Downtown on a GTX 1650, three rounds of twenty seconds: 3 ms less, 6 ms more and
//! nothing. That compared nothing with nothing: the programs were looked for by the title's own names of them, which no
//! pipeline's name holds.) `LARP_COARSE=1` turns it on for the road, `LARP_COARSE_CARS=1` for cars too; `LARP_COARSE_ROAD=0`
//! leaves the road out, `LARP_COARSE_SQUARE=1` takes four pixels, two by
//! two. Each can be turned with the bench's levers. The log says what the card can and how many pipelines were bound at such a
//! rate ([`told`]): a measurement counts only if they were.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU8, AtomicU64, Ordering::Relaxed};
use std::time::Instant;

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use crate::live::Live;
use crate::pipeline::host::HostPipeline;

static ON: Live = Live::new("LARP_COARSE", false);
static ROAD: Live = Live::new("LARP_COARSE_ROAD", true);
static CARS: Live = Live::new("LARP_COARSE_CARS", false);
static WALLS: Live = Live::new("LARP_COARSE_WALLS", true);
static SQUARE: Live = Live::new("LARP_COARSE_SQUARE", false);

/// What a pipeline draws, as far as this is about it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
enum Kind {
    Other = 1,
    Road,
    Car,
    Wall,
}

/// The title's `PS_TexturedDeferred_62941270`, the road's surface: each of its forms seen, the first by far the most used.
pub(crate) const ROAD_PROGRAMS: [&str; 7] = [
    "d4f7cbbbf181e452",
    "f87e29908986f4d8",
    "939cfeb940ab3530",
    "64d9a8c65c927eaf",
    "6a95a0ddf9ce7d21",
    "43fba4644854c38e",
    "0f875cb82084eaae",
];

/// The dearest of its `PS_TexturedDeferred…_34f92402` and `PS_VehicleLivery…Deferred…_34f92402`, the paint of cars.
const CAR_PROGRAMS: [&str; 14] = [
    "19acd330dacc8f32",
    "fb93cb23cbe58dc0",
    "11f05e25425baf60",
    "2af15279e972b948",
    "3b8e20bfbc47af72",
    "4b3d2c8f7a15e7a1",
    "8866d7d19733564c",
    "c100f3c699648196",
    "a6e15c9b7799fbf5",
    "166fb96b4a4584e0",
    "4479187af47f2660",
    "b3d05023ed08e15e",
    "5588031a7d0dce3d",
    "99bdcd7c5640452d",
];

/// Its `PS_DeferredTextured_c5fd36bb` and `_4dbafe93`, houses and what stands about them: the forms the bench's tables of the
/// card's time name, 2.9 ms of a frame together in some of them (v86-5-s3, GTX 1650).
const WALL_PROGRAMS: [&str; 6] = [
    "43e24028d4a1faef",
    "573d1857e903fab5",
    "7bdefdfde461f6e3",
    "3711fdad456538a1",
    "e5e9af2bbd2c006a",
    "3ec62ecabb36f1d2",
];

/// By the hash of its pixel program.
fn kind_of(pixel: &str) -> Kind {
    if ROAD_PROGRAMS.contains(&pixel) {
        Kind::Road
    } else if CAR_PROGRAMS.contains(&pixel) {
        Kind::Car
    } else if WALL_PROGRAMS.contains(&pixel) {
        Kind::Wall
    } else {
        Kind::Other
    }
}

/// The hash of the pixel program of `p`; nothing where it has none.
fn pixel(p: &HostPipeline) -> &str {
    p.stages.iter().find(|s| s.shader.stage == "pixel").map_or("", |s| &s.shader.hash)
}

/// What a pipeline draws, looked up at its first bind.
#[derive(Debug, Default)]
pub(crate) struct Known(AtomicU8);

impl Known {
    fn kind<'a>(&self, pixel: impl FnOnce() -> &'a str) -> Kind {
        match self.0.load(Relaxed) {
            1 => Kind::Other,
            2 => Kind::Road,
            3 => Kind::Car,
            4 => Kind::Wall,
            _ => {
                let kind = kind_of(pixel());
                self.0.store(kind as u8, Relaxed);
                kind
            }
        }
    }
}

/// Whether `p` draws the road's surface.
pub(crate) fn road(p: &HostPipeline) -> bool {
    p.coarse.kind(|| pixel(p)) == Kind::Road
}

/// Whether walls are taken: on a small card, and on any where one of the switches was asked for.
fn walls() -> bool {
    static ASKED: OnceLock<bool> = OnceLock::new();
    WALLS.on()
        && (ON.on()
            || crate::heaps::tight_card()
            || *ASKED.get_or_init(|| std::env::var_os("LARP_COARSE_WALLS").is_some()))
}

/// The rate `p` is drawn at now.
pub(crate) fn rate(p: &HostPipeline) -> D3D12_SHADING_RATE {
    let on = ON.on();
    if !on && !walls() {
        return D3D12_SHADING_RATE_1X1;
    }
    let kind = p.coarse.kind(|| pixel(p));
    let taken = match kind {
        Kind::Other => false,
        Kind::Road => on && ROAD.on(),
        Kind::Car => on && CARS.on(),
        Kind::Wall => walls(),
    };
    if !taken || !there() {
        return D3D12_SHADING_RATE_1X1;
    }
    told(kind);
    if SQUARE.on() { D3D12_SHADING_RATE_2X2 } else { D3D12_SHADING_RATE_2X1 }
}

/// How often a pipeline was bound at a coarse rate since the last line: the road's, cars', walls'.
static BOUND: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];
/// Between two lines, in seconds.
const TOLD_EVERY_S: u64 = 10;

/// A pipeline of `kind` is bound at a coarse rate: counted, and told every [`TOLD_EVERY_S`]. (Binds, not draws: one is good for
/// all the draws up to the next.)
fn told(kind: Kind) {
    static START: OnceLock<Instant> = OnceLock::new();
    /// When the next line is due, in seconds from the first bind.
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let Some(count) = (kind as usize).checked_sub(Kind::Road as usize).and_then(|k| BOUND.get(k)) else { return };
    // (The clock is asked at the first and at every 64th.)
    if !count.fetch_add(1, Relaxed).is_multiple_of(64) {
        return;
    }
    let now = START.get_or_init(Instant::now).elapsed().as_secs();
    let next = NEXT.load(Relaxed);
    if now >= next && NEXT.compare_exchange(next, now + TOLD_EVERY_S, Relaxed, Relaxed).is_ok() {
        let [road, cars, walls] = [0, 1, 2].map(|k| BOUND[k].swap(0, Relaxed));
        tracing::info!(road, cars, walls, square = SQUARE.on(), "coarser shading: pipelines bound at a coarse rate since the last line");
    }
}

/// A pass of the layer's own that draws into a list of the title's is for every pixel, whatever was drawn before it. (The
/// list's own word of its rate, [`crate::draw::State`]'s, is then too coarse at most: the next such draw is a finer one.)
///
/// # Safety
/// An open list for the graphics queue.
pub(crate) unsafe fn every_pixel(list: &ID3D12GraphicsCommandList) {
    if (ON.on() || walls()) && there()
        && let Ok(list) = list.cast::<ID3D12GraphicsCommandList5>()
    {
        // SAFETY: as the caller promises.
        unsafe { list.RSSetShadingRate(D3D12_SHADING_RATE_1X1, None) };
    }
}

/// Whether the card can.
fn there() -> bool {
    static THERE: OnceLock<bool> = OnceLock::new();
    *THERE.get_or_init(|| {
        let Some(host) = crate::host::host() else { return false };
        let mut options = D3D12_FEATURE_DATA_D3D12_OPTIONS6::default();
        // SAFETY: the query writes its own structure of the given size.
        let asked = unsafe {
            host.device.CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS6, (&raw mut options).cast(), size_of_val(&options) as u32)
        };
        let there = asked.is_ok() && options.VariableShadingRateTier != D3D12_VARIABLE_SHADING_RATE_TIER_NOT_SUPPORTED;
        tracing::info!(
            tier = options.VariableShadingRateTier.0,
            "coarser shading of the dearest materials (LARP_COARSE): {}",
            if there { "on" } else { "the card has none" }
        );
        there
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_road_and_cars_are_known_by_their_pixel_programs() {
        for (hash, kind) in [
            ("d4f7cbbbf181e452", Kind::Road),
            ("939cfeb940ab3530", Kind::Road),
            ("fb93cb23cbe58dc0", Kind::Car),
            ("43e24028d4a1faef", Kind::Wall),
            ("84fa3f0e36ec63f4", Kind::Other),
            ("", Kind::Other),
        ] {
            assert_eq!(kind_of(hash), kind, "{hash}");
            // Looked up once.
            let known = Known::default();
            assert_eq!([known.kind(|| hash), known.kind(|| "")], [kind; 2]);
        }
    }

    #[test]
    fn every_hash_is_one_and_there_once() {
        let all: Vec<&str> = ROAD_PROGRAMS.into_iter().chain(CAR_PROGRAMS).chain(WALL_PROGRAMS).collect();
        assert!(all.iter().all(|hash| hash.len() == 16 && hash.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))));
        let once: std::collections::HashSet<&&str> = all.iter().collect();
        assert_eq!(once.len(), all.len());
    }
}
