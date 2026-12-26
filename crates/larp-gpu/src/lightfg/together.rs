//! The programs that make the pictures of a pair together (`together.hlsl`), unless `LARP_LIGHTFG_TOGETHER=0` asks for those they come
//! from. The passes of a picture are one dispatch for all of them: a thing is read once where all look at it, both of the title's
//! pictures lie in the card's cache while a tile is painted for each, and groups are started once. What takes long at a few places
//! (where neither picture shows a place, and the ground beside what moves) is left to lists. What lies between the passes is there
//! for each of the pictures, so of many no more than [`AT_ONCE`] go together, and the rest behind them ([`Which::at_once`]).

use super::*;

pub(super) static PLAN: Plan = Plan {
    source: include_str!("together.hlsl"),
    own: &OWN,
    passes: &PASSES,
    at_once: AT_ONCE,
    layered: &[THROWN, STIRS, CELLS, FROM, SIDE],
    lists: &[MOVERS, TODO, CELLS],
};

const THING: usize = 0;
const MOVER: usize = 1;
const SPOT: usize = 2;
const NEAR: usize = 3;
const VOTES: usize = 4;
const CAST: usize = 5;
const WENT: usize = 6;
const SINCE: usize = 7;
const GOING: usize = 8;
const GONE: usize = 9;
const RIM: usize = 10;
const DULL: usize = 11;
const THROWN: usize = 12;
const STIRS: usize = 13;
const BARS: usize = 14;
const MOVERS: usize = 15;
const TODO: usize = 16;
const CELLS: usize = 17;
const FROM: usize = 18;
const SIDE: usize = 19;
const LOOK: usize = 20;
const ODD: usize = 21;
const OWN: [Own; 22] = [
    Own { name: "thing", format: DXGI_FORMAT_R16_FLOAT, size: Size::Drawn, part: 1, turns: true, cleared: false },
    Own { name: "mover", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "spot", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "near", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "votes", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 16, turns: true, cleared: false },
    Own { name: "cast", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "went", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "since", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 16, turns: false, cleared: false },
    Own { name: "going", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "gone", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "rim", format: DXGI_FORMAT_R8G8_UNORM, size: Size::Drawn, part: 1, turns: true, cleared: false },
    Own { name: "dull", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 2, turns: true, cleared: false },
    Own { name: "thrown", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: true },
    Own { name: "stirs", format: DXGI_FORMAT_R8_UNORM, size: Size::Drawn, part: 8, turns: false, cleared: true },
    Own { name: "bars", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 4096, turns: false, cleared: false },
    Own { name: "movers", format: DXGI_FORMAT_R32_UINT, size: Size::Numbers(4), part: 1, turns: false, cleared: true },
    Own { name: "todo", format: DXGI_FORMAT_R32_UINT, size: Size::Numbers(12), part: 1, turns: false, cleared: true },
    Own { name: "cells", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "from", format: DXGI_FORMAT_R16G16B16A16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "side", format: DXGI_FORMAT_R16G16_FLOAT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "look", format: DXGI_FORMAT_R16_UINT, size: Size::Drawn, part: 1, turns: false, cleared: false },
    Own { name: "odd", format: DXGI_FORMAT_R32_UINT, size: Size::Drawn, part: 8, turns: false, cleared: true },
];
const PASSES: [Pass; 18] = [
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 1,
        reads: &[Of::Depth, Of::Vectors],
        writes: &[Of::Own(THING), Of::Own(SIDE)],
    },
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(SIDE), Of::Now],
        writes: &[Of::Own(MOVER), Of::Own(SPOT), Of::Own(DULL)],
    },
    Pass {
        when: When::Frame,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING)],
        writes: &[Of::Own(RIM)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(MOVER), Of::Own(SPOT)],
        writes: &[Of::Own(NEAR)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(SIDE), Of::Own(MOVER)],
        writes: &[Of::Own(THROWN)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(SIDE), Of::Own(THROWN)],
        writes: &[Of::Own(WENT)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Own(WENT), Of::OwnBefore(MOVER)],
        writes: &[Of::Own(SINCE)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING)],
        writes: &[Of::Own(GOING), Of::Own(GONE), Of::Own(CELLS), Of::Own(MOVERS)],
    },
    Pass {
        when: When::Pair,
        size: Size::Listed(MOVERS, 0), part: 1,
        reads: &[
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(SIDE),
            Of::Own(MOVER),
            Of::OwnBefore(MOVER),
            Of::Own(THROWN),
            Of::Own(SINCE),
            Of::Own(CELLS),
            Of::Own(MOVERS),
        ],
        writes: &[Of::Own(GOING), Of::Own(GONE)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 2,
        reads: &[Of::Now, Of::Was, Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(NEAR), Of::OwnBefore(VOTES)],
        writes: &[Of::Own(VOTES)],
    },
    Pass {
        when: When::Pair,
        size: Size::Drawn, part: 16,
        reads: &[Of::Own(NEAR), Of::Own(VOTES), Of::Own(THING), Of::OwnBefore(THING)],
        writes: &[Of::Own(CAST), Of::Own(BARS)],
    },
    Pass {
        when: When::All,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(THING), Of::OwnBefore(THING), Of::Own(GOING), Of::Own(GONE), Of::Own(RIM), Of::OwnBefore(RIM)],
        writes: &[Of::Own(THROWN), Of::Own(STIRS)],
    },
    Pass {
        when: When::All,
        size: Size::Every, part: 1,
        reads: &[
            Of::Own(THROWN),
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(GOING),
            Of::Own(GONE),
            Of::Own(STIRS),
            Of::Own(DULL),
            Of::OwnBefore(DULL),
            Of::Own(CAST),
            Of::Own(RIM),
            Of::OwnBefore(RIM),
            Of::Own(BARS),
        ],
        writes: &[Of::Own(FROM), Of::Own(SIDE), Of::Own(TODO), Of::Own(CELLS)],
    },
    Pass {
        when: When::All,
        size: Size::Listed(TODO, 0), part: 1,
        reads: &[
            Of::Own(THROWN),
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(GOING),
            Of::Own(GONE),
            Of::Own(STIRS),
            Of::Own(DULL),
            Of::OwnBefore(DULL),
            Of::Own(CAST),
            Of::Own(RIM),
            Of::OwnBefore(RIM),
            Of::Own(BARS),
            Of::Own(CELLS),
            Of::Own(TODO),
        ],
        writes: &[Of::Own(FROM), Of::Own(SIDE)],
    },
    Pass {
        when: When::All,
        size: Size::Listed(TODO, 4), part: 1,
        reads: &[
            Of::Own(THROWN),
            Of::Own(THING),
            Of::OwnBefore(THING),
            Of::Own(GOING),
            Of::Own(GONE),
            Of::Own(STIRS),
            Of::Own(DULL),
            Of::OwnBefore(DULL),
            Of::Own(CAST),
            Of::Own(RIM),
            Of::OwnBefore(RIM),
            Of::Own(BARS),
            Of::Own(CELLS),
            Of::Own(TODO),
        ],
        writes: &[Of::Own(FROM), Of::Own(SIDE)],
    },
    Pass {
        when: When::All,
        size: Size::Drawn, part: 1,
        reads: &[Of::Own(FROM), Of::Own(SIDE)],
        writes: &[Of::Own(LOOK), Of::Own(ODD), Of::Own(CELLS), Of::Own(TODO)],
    },
    Pass {
        when: When::All,
        size: Size::Shown, part: 1,
        reads: &[Of::Now, Of::Was, Of::Own(FROM), Of::Own(SIDE), Of::Own(LOOK)],
        writes: &[Of::Made],
    },
    Pass {
        when: When::All,
        size: Size::Listed(TODO, 8), part: 1,
        reads: &[Of::Now, Of::Was, Of::Own(FROM), Of::Own(SIDE), Of::Own(LOOK), Of::Own(CELLS)],
        writes: &[Of::Made],
    },
];
