//! The programs as they were before they were made cheaper, for `LARP_LIGHTFG_LEAN=0`. On a GTX 1650 a pair and three pictures
//! between, 1920x1080 of 1120x624, took 5.5 ms by them and take 4.4 by the others, 3.3 on the grid those have there.

use super::*;

pub(super) static PLAN: Plan =
    Plan { source: include_str!("before.hlsl"), own: &OWN, passes: &PASSES, at_once: 1, layered: &[], lists: &[] };

const THING: usize = 0;
const WAY: usize = 1;
const MOVER: usize = 2;
const SPOT: usize = 3;
const NEAR: usize = 4;
const VOTES: usize = 5;
const CAST: usize = 6;
const BACK: usize = 7;
const WENT: usize = 8;
const SINCE: usize = 9;
const GOING: usize = 10;
const GONE: usize = 11;
const RIM: usize = 12;
const OUTER: usize = 13;
const THROWN: usize = 14;
const FOUND: usize = 15;
const OFF: usize = 16;
const FROM: usize = 17;
const SIDE: usize = 18;
const DIM: usize = 19;
const OWN: [Own; 20] = [
    Own { name: "thing", format: DXGI_FORMAT_R16_FLOAT, size: Size::Drawn, part: 1, turns: true, cleared: false },
    Own { name: "way", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "mover", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "spot", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "near", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "votes", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "cast", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "back", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "went", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "since", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "going", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "gone", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "rim", format: DXGI_FORMAT_R8G8B8A8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "outer", format: DXGI_FORMAT_R8G8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "thrown", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "found", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "off", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "from", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "side", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "dim", format: DXGI_FORMAT_R8G8B8A8_UNORM, size: Size::Drawn, part: 1, turns: false, cleared: false },
];
const PASSES: [Pass; 13] = [
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 1,
        reads: &[Of::Depth, Of::Vectors],
        writes: &[Of::Own(THING), Of::Own(WAY)],
    },
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY)],
        writes: &[Of::Own(MOVER), Of::Own(SPOT)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(MOVER), Of::Own(SPOT)],
        writes: &[Of::Own(NEAR)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY), Of::Own(MOVER)],
        writes: &[Of::Own(BACK)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(WAY), Of::Own(BACK)],
        writes: &[Of::Own(WENT)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(WENT), Of::OwnBefore(MOVER)],
        writes: &[Of::Own(SINCE)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(WAY),
            Of::Own(MOVER),
            Of::OwnBefore(MOVER),
            Of::Own(BACK),
            Of::Own(SINCE),
        ],
        writes: &[Of::Own(GOING), Of::Own(GONE), Of::Own(RIM), Of::Own(OUTER)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[
            Of::Now,
            Of::Was,
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(GOING),
            Of::Own(NEAR),
            Of::OwnBefore(VOTES),
        ],
        writes: &[Of::Own(VOTES)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(NEAR), Of::Own(VOTES)],
        writes: &[Of::Own(CAST)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE), Of::Own(OUTER)],
        writes: &[Of::Own(THROWN)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THROWN), Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE)],
        writes: &[Of::Own(FOUND), Of::Own(OFF)],
    },
    Pass {
        when: When::Picture,
        size: Size::Drawn, part: 1,
        reads: &[
            Of::Now,
            Of::Was,
            Of::Own(FOUND),
            Of::Own(OFF),
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(CAST),
            Of::Own(RIM),
        ],
        writes: &[Of::Own(FROM), Of::Own(SIDE), Of::Own(DIM)],
    },
    Pass {
        when: When::Picture,
        size: Size::Shown, part: 1,
        reads: &[Of::Now, Of::Was, Of::Own(FROM), Of::Own(SIDE), Of::Own(DIM)],
        writes: &[Of::Made],
    },
];
