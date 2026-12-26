// TENSOR: the title's interface part of the way between two of its frames (lightover.rs). Ten compute programs and five that
// draw (cs_5_0, ps_5_0, vs_5_0, entry "main", /D PASS=0..14). The bench tries them outside of the game on planes it draws
// itself, so nothing here knows of the layer.
//
// The interface is a picture of its own, premultiplied by its alpha, mostly empty. The newer one is "now", the older "was",
// both brought to the window's size. A thing at pixel p in now was at p + m in was; in the picture to make it is at
// p + m * g_share (0 the newer frame, 1 the older). Three kinds of pixels: what is equal in both stays as it is, to the
// bit; what moved is taken along its way; what changed where it is goes over from the older to the newer by the share.
//
//   Once for a pair of frames:
//   PASS 0, groups g_tiles: the plane at the window's size, its means, what each cell holds, a list of the tiles to search.
//   PASS 1, MOST_TILES / 64 groups: where the things of a tile were: a full search in means of 8 px, then down to the pixel.
//   PASS 9, MOST_TILES groups: the same in less than a tenth of the time, by 64 threads for a tile.
//   PASS 2, groups (g_cells + 7) / 8: for each cell the best of the ways found around it.
//   PASS 3, the same, twice: the cells of a thing agree on one, and no thing of the older plane is taken by two.
//   PASS 4, the same: a way that the cells around do not share is given up, and one that all of them share is taken over.
//   PASS 5, groups g_cells: for each pixel of both planes, whether it goes with the way of its cell or belongs to what stays.
//   For each picture:
//   PASS 6, groups (g_cells + 7) / 8: the cells that move are thrown to their places.
//   PASS 7 and 8, the pixel and the vertex program that draw the plane, blended by one and one minus alpha.
//   PASS 12 in place of 8: only the squares of the window something stands in. With PASS 13 the newer plane as it is,
//   with PASS 14 those squares of a picture.
//
// A cell is 8 x 8 px of the window, a tile 2 x 2 cells. Ways are packed into 25 bits, eighths of a pixel, with 7 bits of
// something else over them; 0 is "none".

#ifndef MOST_TILES
#define MOST_TILES 768      // tiles searched for a pair; where more change (a whole screen that comes or scrolls) the newer
                            // plane is drawn as it is: that would cost too much, and half of two screens is worse than one
#endif
#ifndef EQUAL
#define EQUAL 0.006         // a pixel that differs by less has not changed (1.5 of 255)
#endif
#ifndef SEEN
#define SEEN 0.012          // less than this of everything is nothing
#endif
#ifndef MATCHES
#define MATCHES 0.14        // a pixel and the one it was differ by less, else it changed on its way
#endif
#ifndef TWICE
#define WITNESS 0.3         // what looks still counts so much against a way that leads to something else
#define MOST_DOUBT 0.25     // all of it no more than so much of what there is to explain
#define EMPTY 0.12          // of the gain that much where nothing is at either end of the way,
#define EMPTY_FAR 0.03      // and so much more of it by 64 px: in a row of things alike every place looks right, the next one is meant
#define STRAIGHT 0.08       // of what a step across leaves unexplained one along a straight edge leaves less than this
#define TWICE 0.5           // what is still at its older place has hardly come from there: so much of the gain is taken back
#endif
#ifndef MOST_LEFT
#define MOST_LEFT 0.6       // a way that leaves more than this unexplained of a tile is none
#endif
#ifndef GAIN
#define GAIN 0.6            // a way has to leave less than this of what standing still leaves unexplained
#endif
#ifndef LEAST
#define LEAST 0.25          // and be better by so many pixels of full contrast
#endif
#ifndef TOGETHER
#define TOGETHER 0.35       // how much of what is unexplained a cell takes on itself to go with its neighbours
#endif
#ifndef TAKEN
#define TAKEN 2.0           // and for a place in the older plane that another thing has the better claim to
#endif
#ifndef SHARED
#define SHARED 0.6          // a way is given up where less than this of what changes around goes the same way
#endif
#ifndef COMMON
#define COMMON 0.7          // and is taken over where more than this does
#endif
#ifndef SPREAD
#define SPREAD 0.45         // a cell is of a surface where so many of the 7 x 7 around it change without coming or going
#endif
#ifndef STILL_CELLS
#define STILL_CELLS 8       // of the 9 x 9 cells around one that moves: with no more that stand still it moves on nothing
#endif
#ifndef SURFACE_STEP
#define SURFACE_STEP 24     // and the surface moves by no more than this, in pixels
#endif
#ifndef ONE_WAY
#define WIDEST 24           // cells from the middle of a plain thing to its edge at most
#define ONE_WAY 2.5         // ways that differ by less, in pixels, are of one thing
#endif

cbuffer Given : register(b0) {
    uint2 g_shown;          // the window, in pixels
    uint2 g_cells;          // the same in cells, rounded up
    uint2 g_tiles;          // and in tiles
    float g_share;          // how far the picture is on the way from the newer frame to the older
    uint g_flags;
};
#define NOTHING_BEFORE 1u   // there is no older plane: only what the next pair reads is filled
#define AS_IT_IS 2u         // the newer plane itself is drawn, for the title's own picture

SamplerState s_point : register(s0);
SamplerState s_smooth : register(s1);

// What a cell holds.
#define ANYTHING 1u         // the newer plane is not wholly empty, to the last bit
#define NEWER 2u            // the newer has something one can see, the older has
#define OLDER 4u
#define CHANGED 8u          // a pixel differs
#define FULL 16u            // both have, and no pixel is empty in one and not in the other
#define ALIKE_X 32u         // the newer is the same from left to right, from top to bottom: going that way it looks still
#define ALIKE_Y 64u

// `sums`: the votes for a way in bins of 8 px, the way that stands for each bin beside them, and two numbers.
#define BINS int2(41, 24)
#define WAYS_AT int2(0, 64)
#define COUNT int2(127, 0)
#define MOST_VOTED int2(127, 1)

#define KEY 0x1ffffffu

// `list`: the tiles to search, y over x, all ones behind the last. The one of that number for the programs that take one or a
// part of one to a group; none too where more change than are searched. (Without a look at the count in `sums`, which such a
// program writes to: a group that has nothing to do has to know it before its threads wait for each other.)
#define NO_TILE 0xffffffffu
uint listed_tile(Texture2D<uint> list, uint number) {
    uint all_of = g_tiles.x * g_tiles.y, tile = list.Load(int3(number % g_tiles.x, number / g_tiles.x, 0));
    bool too_many = all_of > MOST_TILES && list.Load(int3(MOST_TILES % g_tiles.x, MOST_TILES / g_tiles.x, 0)) != NO_TILE;
    return number < all_of && !too_many ? tile : NO_TILE;
}

uint pack(float2 way, uint more) {
    int2 e = clamp(int2(round(way * 8)) + int2(4096, 2048), 1, int2(8191, 4095));
    return min(more, 127u) << 25 | (uint)e.x << 12 | (uint)e.y;
}
float2 way_of(uint packed) { return float2(int2(packed >> 12 & 8191, packed & 4095) - int2(4096, 2048)) / 8; }
float most(float4 v) { return max(max(v.r, v.g), max(v.b, v.a)); }
float differ(float4 a, float4 b) { return most(abs(a - b)); }
bool in_window(float2 p) { return all(p >= 0) && all(p <= float2(g_shown)); }

#if PASS == 0
Texture2D<float4> t_plane : register(t0);
Texture2D<float4> t_was : register(t1);
RWTexture2D<unorm float4> o_now : register(u0);
RWTexture2D<unorm float4> o_now4 : register(u1);
RWTexture2D<unorm float4> o_now8 : register(u2);
RWTexture2D<uint> o_cell : register(u3);
RWTexture2D<uint> o_list : register(u4);
RWTexture2D<uint> o_sums : register(u5);
RWTexture2D<unorm float4> o_came8 : register(u6);
RWTexture2D<unorm float4> o_went8 : register(u7);

groupshared uint gs_rg[16];
groupshared uint gs_ba[16];
groupshared uint gs_came[8];
groupshared uint gs_went[8];
groupshared uint gs_holds[4];

// Whether two sums over 4 x 4 px are of one colour, to four of 255.
bool alike(uint2 a, uint2 b) {
    int4 by = int4(a.x & 0xffff, a.x >> 16, a.y & 0xffff, a.y >> 16) - int4(b.x & 0xffff, b.x >> 16, b.y & 0xffff, b.y >> 16);
    return all(abs(by) <= 64);
}

[numthreads(16, 16, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 tile : SV_GroupID, uint3 at : SV_GroupThreadID, uint i : SV_GroupIndex) {
    if (i < 16) { gs_rg[i] = 0; gs_ba[i] = 0; }
    if (i < 8) { gs_came[i] = 0; gs_went[i] = 0; }
    if (i < 4) gs_holds[i] = 0;
    GroupMemoryBarrierWithGroupSync();
    bool inside = all(id.xy < g_shown);
    uint cell = (at.y >> 3) * 2 + (at.x >> 3), part = (at.y >> 2) * 4 + (at.x >> 2);
    if (inside) {
        float4 plane = t_plane.SampleLevel(s_smooth, (id.xy + 0.5) / g_shown, 0);
        uint4 bytes = uint4(saturate(plane) * 255 + 0.5);
        float4 now = bytes / 255.0;
        float4 was = g_flags & NOTHING_BEFORE ? now : t_was[id.xy];
        o_now[id.xy] = now;
        uint of;
        // (Most of an interface is empty.)
        if (any(bytes)) {
            InterlockedAdd(gs_rg[part], bytes.r | bytes.g << 16, of);
            InterlockedAdd(gs_ba[part], bytes.b | bytes.a << 16, of);
        }
        uint holds = (any(plane != 0) ? ANYTHING : 0) | (most(now) > SEEN ? NEWER : 0) | (most(was) > SEEN ? OLDER : 0)
            | (differ(now, was) > EQUAL ? CHANGED : 0) | ((now.a < 0.1) != (was.a < 0.1) ? 0x100 : 0);
        if (holds) InterlockedOr(gs_holds[cell], holds, of);
        if (holds & CHANGED) {
            // (The means of these alone: a thing over something that stands still is seen without it.)
            uint4 old = uint4(was * 255 + 0.5);
            InterlockedAdd(gs_came[cell * 2], bytes.r | bytes.g << 16, of);
            InterlockedAdd(gs_came[cell * 2 + 1], bytes.b | bytes.a << 16, of);
            InterlockedAdd(gs_went[cell * 2], old.r | old.g << 16, of);
            InterlockedAdd(gs_went[cell * 2 + 1], old.b | old.a << 16, of);
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (i < 16) {
        uint2 sum = uint2(gs_rg[i], gs_ba[i]);
        o_now4[tile.xy * 4 + uint2(i & 3, i >> 2)] = float4(sum.x & 0xffff, sum.x >> 16, sum.y & 0xffff, sum.y >> 16) / (16 * 255.0);
    }
    if (i < 4) {
        uint first = (i >> 1) * 8 + (i & 1) * 2;
        uint2 sum = uint2(gs_rg[first] + gs_rg[first + 1] + gs_rg[first + 4] + gs_rg[first + 5],
                          gs_ba[first] + gs_ba[first + 1] + gs_ba[first + 4] + gs_ba[first + 5]);
        uint2 to = tile.xy * 2 + uint2(i & 1, i >> 1);
        o_now8[to] = float4(sum.x & 0xffff, sum.x >> 16, sum.y & 0xffff, sum.y >> 16) / (64 * 255.0);
        sum = uint2(gs_came[i * 2], gs_came[i * 2 + 1]);
        o_came8[to] = float4(sum.x & 0xffff, sum.x >> 16, sum.y & 0xffff, sum.y >> 16) / (64 * 255.0);
        sum = uint2(gs_went[i * 2], gs_went[i * 2 + 1]);
        o_went8[to] = float4(sum.x & 0xffff, sum.x >> 16, sum.y & 0xffff, sum.y >> 16) / (64 * 255.0);
        uint holds = gs_holds[i];
        holds = (holds & (0x100 | NEWER | OLDER)) == (NEWER | OLDER) ? holds | FULL : holds & 0xff;
        uint2 a = uint2(gs_rg[first], gs_ba[first]), b = uint2(gs_rg[first + 1], gs_ba[first + 1]);
        uint2 c = uint2(gs_rg[first + 4], gs_ba[first + 4]), d = uint2(gs_rg[first + 5], gs_ba[first + 5]);
        if (alike(a, b) && alike(c, d)) holds |= ALIKE_X;
        if (alike(a, c) && alike(b, d)) holds |= ALIKE_Y;
        o_cell[to] = holds;
    }
    if (i == 0) {
        bool wanted = false;
        [unroll] for (uint k = 0; k < 4; k++) wanted = wanted || (gs_holds[k] & (NEWER | CHANGED)) == (NEWER | CHANGED);
        if (wanted) {
            uint place;
            InterlockedAdd(o_sums[COUNT], 1, place);
            o_list[uint2(place % g_tiles.x, place / g_tiles.x)] = tile.y << 16 | tile.x;
        }
    }
}
#endif

// What lies over `under` where `seen` is seen: a thing takes no part of a glass plate along that it lies on. (Of two that
// let nothing through nobody knows.)
float4 lifted(float4 seen, float4 under) {
    float over = saturate((seen.a - under.a) / max(1 - under.a, 0.05));
    return min(seen.a, under.a) > 0.9 ? seen : float4(max(seen.rgb - (1 - over) * under.rgb, 0), over);
}

// How far the newer plane at a place is from the older one at another, each alone or as what lies over the other there.
float unlike(float4 now, float4 was, float4 was_there, float4 now_there) {
    return min(differ(now, was_there), differ(lifted(now, was), lifted(was_there, now_there)));
}

// What a way leaves unexplained of a pixel: both planes at p and at p + the way, and `rest` how far they are apart at p. A
// pixel that has not changed is no witness against a way, nor is one it leads to: then something still lies before or behind
// the thing that moves. `was_before` is the older plane once more as far on: what is still there at the end of the way has
// come from there, if it is the inside of the thing.
//   Beside it what such pixels do say: the inside of a plain thing looks still too, and tells how far it went. It is for
// choosing between ways (`doubt`), as it may as well be of something that stands. And what is seen has hardly come from where
// nothing was, even if it looks like what it lies on.
float2 unexplained(float4 now, float4 was, float rest, float4 was_there, float4 now_there, float4 was_before, float2 twice) {
    float apart = unlike(now, was, was_there, now_there), stays = differ(now_there, was_there);
    float left = min(apart, max(rest, stays)), still_there = saturate(1 - 8 * stays);
    // (Nothing came from nothing, however far: the edge a plain thing leaves behind shows no more.)
    still_there *= most(now_there) > SEEN ? twice.x * saturate(8 * differ(now_there, was_before)) : twice.y;
    return float2(left + still_there * max(rest - apart, 0),
                  max(WITNESS * max(apart, most(was_there) < SEEN ? most(now) : 0) - left, 0));
}
float doubt(float2 left, float rest_sum) { return min(left.y, MOST_DOUBT * rest_sum); }
// (A short way leads within the thing itself, and plain parts of it look still.)
float2 twice_of(float2 way) { return float2(TWICE * saturate(length(way) / SURFACE_STEP), EMPTY + EMPTY_FAR * saturate(length(way) / 64)); }

#if PASS == 1 || PASS == 9
Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_was : register(t1);
Texture2D<float4> t_now4 : register(t2);
Texture2D<float4> t_was4 : register(t3);
Texture2D<float4> t_now8 : register(t4);
Texture2D<float4> t_was8 : register(t5);
Texture2D<float4> t_came8 : register(t6);
Texture2D<float4> t_went8 : register(t7);
Texture2D<uint> t_list : register(t8);
RWTexture2D<uint4> o_found : register(u0);
RWTexture2D<uint> o_sums : register(u1);

// The best places so far, no two of them next to each other.
struct Best {
    float3 cost;
    int3 x, y;
};
void put(inout Best best, float cost, int2 at) {
    bool3 near = abs(best.x - at.x) <= 1 && abs(best.y - at.y) <= 1;
    if (any(near && best.cost <= cost)) return;
    best.cost = near ? 1e9 : best.cost;
    float worst = max(best.cost.x, max(best.cost.y, best.cost.z));
    if (cost >= worst) return;
    bool3 is = best.cost == worst;
    is = bool3(is.x, is.y && !is.x, is.z && !is.x && !is.y);
    best.cost = is ? cost : best.cost;
    best.x = is ? at.x : best.x;
    best.y = is ? at.y : best.y;
}

#if PASS == 1
// The best of nine ways around `way`, `far` pixels apart, for the 32 x 32 px around `middle`; what it leaves unexplained,
// what standing still does, and the first with the doubts; with `between` the way is set between the nine by how the sums rise beside it.
float3 around(float2 middle, inout float2 way, float far, bool coarse, bool between, out bool edge) {
    float2 sums[9] = { (float2)0, (float2)0, (float2)0, (float2)0, (float2)0, (float2)0, (float2)0, (float2)0, (float2)0 };
    float2 twice = twice_of(way);
    float rest_sum = 0;
    [loop] for (uint i = 0; i < 64; i++) {
        float2 p = middle + (float2(i & 7, i >> 3) - 3.5) * 4;
        // (In the planes themselves every row and column half a pixel on: a hard edge would lie between them all.)
        if (!coarse) p += (float2((i >> 3) * 3 & 7, i * 3 & 7) - 3.5) * 0.5;
        float2 size = coarse ? g_tiles * 16.0 : g_shown, uv = p / size;
        float4 now = coarse ? t_now4.SampleLevel(s_smooth, uv, 0) : t_now.SampleLevel(s_smooth, uv, 0);
        float4 was = coarse ? t_was4.SampleLevel(s_smooth, uv, 0) : t_was.SampleLevel(s_smooth, uv, 0);
        float rest = differ(now, was);
        if (!in_window(p)) continue;
        rest_sum += rest;
        [loop] for (uint k = 0; k < 9; k++) {
            float2 q = p + way + (float2(k % 3, k / 3) - 1) * far, there = q / size;
            float4 was_there = coarse ? t_was4.SampleLevel(s_smooth, there, 0) : t_was.SampleLevel(s_smooth, there, 0);
            float4 now_there = coarse ? t_now4.SampleLevel(s_smooth, there, 0) : t_now.SampleLevel(s_smooth, there, 0);
            float2 before = (2 * q - p) / size;
            float4 was_before = coarse ? t_was4.SampleLevel(s_smooth, before, 0) : t_was.SampleLevel(s_smooth, before, 0);
            sums[k] += in_window(q) ? unexplained(now, was, rest, was_there, now_there, was_before, twice) : float2(0.5 * rest, 0);
        }
    }
    float sum[9];
    uint j;
    [unroll] for (j = 0; j < 9; j++) sum[j] = sums[j].x + doubt(sums[j], rest_sum);
    // (The middle one first: of equal ones it stays.)
    float least = sum[4];
    uint at = 4;
    [loop] for (j = 0; j < 9; j++) if (sum[j] < least - 1e-4) { least = sum[j]; at = j; }
    float2 off = float2(at % 3, at / 3) - 1;
    edge = false;
    if (between) {
        uint2 to = uint2(at % 3, at / 3);
        float2 less = float2(sum[to.y * 3], sum[to.x]), more = float2(sum[to.y * 3 + 2], sum[to.x + 6]);
        float2 slope = 0.5 * (less - more) / max(max(less, more) - least, 1e-4);
        off += off == 0 ? clamp(slope, -0.5, 0.5) : 0;
        // Whether they rise as good as not at all along one line: a straight edge does not tell how far it went along itself.
        float4 rise = float4(sum[3] + sum[5], sum[1] + sum[7], sum[0] + sum[8], sum[2] + sum[6]) - 2 * least;
        edge = min(min(rise.x, rise.y), min(rise.z, rise.w)) <= STRAIGHT * max(max(rise.x, rise.y), max(rise.z, rise.w));
    }
    way += off * far;
    return float3(sums[at].x, rest_sum, least);
}
#endif

float4 newer_mean(bool changed, float2 at) {
    at /= g_tiles * 2.0;
    return changed ? t_came8.SampleLevel(s_smooth, at, 0) : t_now8.SampleLevel(s_smooth, at, 0);
}
float4 older_mean(bool changed, float2 at) {
    at /= g_tiles * 2.0;
    return changed ? t_went8.SampleLevel(s_smooth, at, 0) : t_was8.SampleLevel(s_smooth, at, 0);
}

#if PASS == 1
// The three places of the older means most like the newer's around a tile: as they are, or of what has changed alone. They
// are taken over 16 x 16 px, 8 px apart: such smooth ones change little with where in a cell a thing lies.
Best seek(bool changed, int2 tile) {
    float4 first = 0;
    float mass = 0, top = 0;
    uint k;
    int2 anchor = 1;
    [loop] for (k = 0; k < 9; k++) {
        float4 now = newer_mean(changed, tile * 2 + int2(k % 3, k / 3));
        float v = most(now);
        mass += v;
        if (v > top) { top = v; anchor = int2(k % 3, k / 3); first = now; }
    }
    anchor += tile * 2;
    Best best = { (0.7 * mass).xxx, (9999).xxx, (9999).xxx };
    if (top < SEEN) return best;
    [loop] for (uint i = 0; i < 81 * 47; i++) {
        int2 by = int2(i % 81, i / 81) - int2(40, 23), to = anchor + by;
        if (any(to < 0) || any(to > int2(g_cells))) continue;
        // (Most places are empty: one read tells.)
        if (differ(first, older_mean(changed, to)) > 0.55 * top) continue;
        float cost = 0;
        [loop] for (k = 0; k < 9; k++) {
            int2 at = tile * 2 + int2(k % 3, k / 3);
            cost += differ(newer_mean(changed, at), older_mean(changed, at + by));
        }
        if (cost < max(best.cost.x, max(best.cost.y, best.cost.z))) put(best, cost, by);
    }
    return best;
}

[numthreads(64, 1, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    uint count = o_sums[COUNT], i = id.x, k;
    if (i >= count || count > MOST_TILES) return;
    uint listed = t_list[uint2(i % g_tiles.x, i / g_tiles.x)];
    int2 tile = int2(listed & 0xffff, listed >> 16);
    float2 middle = tile * 16 + 8;

    // As it is, and only what has changed of it: a thing on nothing is found by the one, one over a text by the other. The
    // six places, standing still and a little way from it are looked at closer in the middle means, the three best of them
    // in the planes: to two pixels, to one and between them.
    Best best = { (1e9).xxx, (9999).xxx, (9999).xxx }, rough = best;
    uint3 found = 0;
    float2 way = 0, little = 0;
    float3 left = 0;
    bool given_up = false;
    [loop] for (k = 0; k < 9 + 9; k++) {
        bool coarse = k < 9;
        if (k == 0 || k == 3) rough = seek(k == 3, tile);
        uint of_three = coarse ? k % 3 : (k - 9) / 3, step = coarse ? 0 : (k - 9) % 3;
        float3 is = of_three == uint3(0, 1, 2);
        if (step == 0) {
            way = coarse ? float2(dot(rough.x, is), dot(rough.y, is)) * 8 : float2(dot(best.x, is), dot(best.y, is)) * 4;
            if (k == 8) way = little;
            else if (coarse && k > 5) way = 0;
            given_up = way.x > 3000;
        }
        if (given_up) continue;
        bool edge;
        left = around(middle, way, k == 7 ? 8 : coarse ? 4 : 2.0 / (1u << step), coarse, step == 2, edge);
        if (k == 7) { little = way; continue; }
        given_up = left.x > 0.8 * left.y;
        if (given_up) continue;
        if (coarse) { put(best, left.z, int2(way) / 4); continue; }
        float part = left.x / max(left.y, 1e-3);
        if (step < 2 || all(abs(way) < 0.4) || part > MOST_LEFT) continue;
        found = is ? pack(way, uint(1 + 62 * saturate(left.z / max(left.y, 1e-3))) + (edge ? 64 : 0)) : found;
        if (!edge && part < 0.45 && left.y > 2) {
            // Its votes, more the more of it there is, shared by the four bins it lies between.
            float2 bin = way / 8 + BINS - 0.5;
            float2 low = floor(bin), f = bin - low;
            float weight = min(left.y, 24) * (1 - part) * 4;
            [unroll] for (uint n = 0; n < 4; n++) {
                int2 c = int2(low) + int2(n & 1, n >> 1);
                float2 g = float2(n & 1 ? f.x : 1 - f.x, n >> 1 ? f.y : 1 - f.y);
                uint votes = (uint)(weight * g.x * g.y), before, of;
                if (votes == 0 || any(c < 0) || any(c > 2 * BINS)) continue;
                InterlockedAdd(o_sums[c], votes, before);
                InterlockedMax(o_sums[MOST_VOTED], min(before + votes, 0xfffffu) << 12 | (uint)(c.y * 83 + c.x), of);
                InterlockedMax(o_sums[c + WAYS_AT], pack(way, uint(127 * (1 - part))), of);
            }
        }
    }
    // The best first.
    #define ORDER(a, b) if (a == 0 || (b != 0 && b >> 25 < a >> 25)) { uint t = a; a = b; b = t; }
    ORDER(found.x, found.y) ORDER(found.y, found.z) ORDER(found.x, found.y)
    o_found[tile] = uint4(found, 0);
}
#endif
#endif

#if PASS == 9
// PASS 1 once more, the same to the bit, with 64 threads for a tile where that has one. A map that turns is some 200 tiles:
// with a thread for each the card has 4 groups to run, every thread of them waits for one read after the other, and most of
// the card for all of them. What the threads find goes through memory they share, and is added up and compared in the order
// PASS 1 has.
#ifndef AT_ONCE
#define AT_ONCE (64 * 9)    // places looked at before the best of them are taken
#endif
#define PLACES (81 * 47)
#define KINDS 2             // the means as they are, and those of what has changed alone
#define POINTS 64
groupshared float gs_numbers[KINDS * AT_ONCE];      // what a place costs; what the ways leave unexplained of a point
groupshared uint gs_counts[KINDS * AT_ONCE / 32];   // the places that are better than the worst of the best so far
groupshared float4 gs_means[KINDS * 9];
groupshared float2 gs_sums[9];
groupshared float gs_rest[POINTS];
groupshared float gs_rest_sum;
groupshared Best gs_best[KINDS];

float worst_of(Best best) { return max(best.cost.x, max(best.cost.y, best.cost.z)); }
int2 place(uint i) { return int2(i % 81, i / 81) - int2(40, 23); }

// The three places of the older means most like the newer's around a tile, of both kinds: as they are, or of what has changed
// alone. They are taken over 16 x 16 px, 8 px apart: such smooth ones change little with where in a cell a thing lies.
void seek(uint thread, int2 tile, out Best found[KINDS]) {
    uint j, k, of, kind;
    if (thread < KINDS * 9) gs_means[thread] = newer_mean(thread >= 9, tile * 2 + int2(thread % 9 % 3, thread % 9 / 3));
    GroupMemoryBarrierWithGroupSync();
    float4 first[KINDS];
    float top[KINDS];
    int2 anchor[KINDS];
    [unroll] for (kind = 0; kind < KINDS; kind++) {
        first[kind] = 0;
        top[kind] = 0;
        anchor[kind] = 1;
        float mass = 0;
        [unroll] for (k = 0; k < 9; k++) {
            float4 now = gs_means[kind * 9 + k];
            float v = most(now);
            mass += v;
            if (v > top[kind]) { top[kind] = v; anchor[kind] = int2(k % 3, k / 3); first[kind] = now; }
        }
        anchor[kind] += tile * 2;
        found[kind].cost = 0.7 * mass;
        found[kind].x = 9999;
        found[kind].y = 9999;
        if (thread == kind) gs_best[kind] = found[kind];
        if (top[kind] < SEEN) top[kind] = -1;
    }
    GroupMemoryBarrierWithGroupSync();
    [loop] for (uint from = 0; from < PLACES; from += AT_ONCE) {
        float worst[KINDS];
        [unroll] for (kind = 0; kind < KINDS; kind++) worst[kind] = worst_of(gs_best[kind]);
        if (thread < KINDS * AT_ONCE / 32) gs_counts[thread] = 0;
        GroupMemoryBarrierWithGroupSync();
        [loop] for (j = thread; j < AT_ONCE; j += 64) {
            int2 by = place(from + j);
            [unroll] for (kind = 0; kind < KINDS; kind++) {
                int2 to = anchor[kind] + by;
                float cost = 1e9;
                // (Most places are empty: one read tells.)
                [branch] if (from + j < PLACES && all(to >= 0) && all(to <= int2(g_cells)) &&
                             !(differ(first[kind], older_mean(kind, to)) > 0.55 * top[kind])) {
                    cost = 0;
                    [loop] for (k = 0; k < 9; k++) {
                        int2 at = tile * 2 + int2(k % 3, k / 3);
                        cost += differ(gs_means[kind * 9 + k], older_mean(kind, at + by));
                    }
                    if (cost < worst[kind]) InterlockedOr(gs_counts[(kind * AT_ONCE + j) / 32], 1u << j % 32, of);
                }
                gs_numbers[kind * AT_ONCE + j] = cost;
            }
        }
        GroupMemoryBarrierWithGroupSync();
        if (thread < KINDS) {
            Best best = gs_best[thread];
            float before = worst_of(best);
            uint all_count = 0;
            [loop] for (uint w = 0; w < AT_ONCE / 32; w++) {
                uint left = gs_counts[thread * (AT_ONCE / 32) + w] | all_count;
                [loop] while (left) {
                    uint bit = firstbitlow(left);
                    left &= left - 1;
                    float cost = gs_numbers[thread * AT_ONCE + w * 32 + bit];
                    if (cost < worst_of(best)) {
                        put(best, cost, place(from + w * 32 + bit));
                        // (One between two of the best takes the place of both: then all places count that come behind it.)
                        if (worst_of(best) > before) {
                            all_count = ~0u;
                            left |= ~((2u << bit) - 1);
                        }
                    }
                }
            }
            gs_best[thread] = best;
        }
        GroupMemoryBarrierWithGroupSync();
    }
    [unroll] for (kind = 0; kind < KINDS; kind++) found[kind] = gs_best[kind];
}

// The best of nine ways around `way`, `far` pixels apart: `sums` is what each leaves unexplained, `rest_sum` what standing
// still does. That of the best, what standing still does, and the first with the doubts; with `between` the way is set between
// the nine by how the sums rise beside it.
float3 chosen(float2 sums[9], float rest_sum, inout float2 way, float far, bool between, out bool edge) {
    float sum[9];
    uint j;
    [unroll] for (j = 0; j < 9; j++) sum[j] = sums[j].x + doubt(sums[j], rest_sum);
    // (The middle one first: of equal ones it stays.)
    float least = sum[4];
    uint at = 4;
    [loop] for (j = 0; j < 9; j++) if (sum[j] < least - 1e-4) { least = sum[j]; at = j; }
    float2 off = float2(at % 3, at / 3) - 1;
    edge = false;
    if (between) {
        uint2 to = uint2(at % 3, at / 3);
        float2 less = float2(sum[to.y * 3], sum[to.x]), more = float2(sum[to.y * 3 + 2], sum[to.x + 6]);
        float2 slope = 0.5 * (less - more) / max(max(less, more) - least, 1e-4);
        off += off == 0 ? clamp(slope, -0.5, 0.5) : 0;
        // Whether they rise as good as not at all along one line: a straight edge does not tell how far it went along itself.
        float4 rise = float4(sum[3] + sum[5], sum[1] + sum[7], sum[0] + sum[8], sum[2] + sum[6]) - 2 * least;
        edge = min(min(rise.x, rise.y), min(rise.z, rise.w)) <= STRAIGHT * max(max(rise.x, rise.y), max(rise.z, rise.w));
    }
    way += off * far;
    return float3(sums[at].x, rest_sum, least);
}

// The votes for a way that leaves `part` of `rest_sum` unexplained: more the more of it there is, shared by the four bins it
// lies between.
void vote(float2 way, float rest_sum, float part) {
    float2 bin = way / 8 + BINS - 0.5;
    float2 low = floor(bin), f = bin - low;
    float weight = min(rest_sum, 24) * (1 - part) * 4;
    [unroll] for (uint n = 0; n < 4; n++) {
        int2 c = int2(low) + int2(n & 1, n >> 1);
        float2 g = float2(n & 1 ? f.x : 1 - f.x, n >> 1 ? f.y : 1 - f.y);
        uint votes = (uint)(weight * g.x * g.y), before, of;
        if (votes == 0 || any(c < 0) || any(c > 2 * BINS)) continue;
        InterlockedAdd(o_sums[c], votes, before);
        InterlockedMax(o_sums[MOST_VOTED], min(before + votes, 0xfffffu) << 12 | (uint)(c.y * 83 + c.x), of);
        InterlockedMax(o_sums[c + WAYS_AT], pack(way, uint(127 * (1 - part))), of);
    }
}

// `chosen` for the 32 x 32 px around `middle`.
float3 around(uint thread, bool wanted, float2 middle, inout float2 way, float far, bool coarse, bool between, out bool edge) {
    float2 twice = twice_of(way);
    uint k;
    {
        float2 p = middle + (float2(thread & 7, thread >> 3) - 3.5) * 4;
        // (In the planes themselves every row and column half a pixel on: a hard edge would lie between them all.)
        if (!coarse) p += (float2((thread >> 3) * 3 & 7, thread * 3 & 7) - 3.5) * 0.5;
        float2 size = coarse ? g_tiles * 16.0 : g_shown, uv = p / size;
        float4 now = 0, was = 0;
        float rest = 0;
        bool seen = wanted && in_window(p);
        [branch] if (seen) {
            now = coarse ? t_now4.SampleLevel(s_smooth, uv, 0) : t_now.SampleLevel(s_smooth, uv, 0);
            was = coarse ? t_was4.SampleLevel(s_smooth, uv, 0) : t_was.SampleLevel(s_smooth, uv, 0);
            rest = differ(now, was);
        }
        gs_rest[thread] = rest;
        [loop] for (k = 0; k < 9; k++) {
            float2 left = 0;
            [branch] if (seen) {
                float2 q = p + way + (float2(k % 3, k / 3) - 1) * far, there = q / size;
                left = float2(0.5 * rest, 0);
                [branch] if (in_window(q)) {
                    float4 was_there = coarse ? t_was4.SampleLevel(s_smooth, there, 0) : t_was.SampleLevel(s_smooth, there, 0);
                    float4 now_there = coarse ? t_now4.SampleLevel(s_smooth, there, 0) : t_now.SampleLevel(s_smooth, there, 0);
                    float2 before = (2 * q - p) / size;
                    float4 was_before = coarse ? t_was4.SampleLevel(s_smooth, before, 0) : t_was.SampleLevel(s_smooth, before, 0);
                    left = unexplained(now, was, rest, was_there, now_there, was_before, twice);
                }
            }
            gs_numbers[(k * 2) * POINTS + thread] = left.x;
            gs_numbers[(k * 2 + 1) * POINTS + thread] = left.y;
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (thread < 9) {
        float2 sum = 0;
        [loop] for (k = 0; k < POINTS; k++) sum += float2(gs_numbers[(thread * 2) * POINTS + k], gs_numbers[(thread * 2 + 1) * POINTS + k]);
        gs_sums[thread] = sum;
    }
    if (thread == 9) {
        float sum = 0;
        [loop] for (k = 0; k < POINTS; k++) sum += gs_rest[k];
        gs_rest_sum = sum;
    }
    GroupMemoryBarrierWithGroupSync();
    float2 sums[9];
    [unroll] for (k = 0; k < 9; k++) sums[k] = gs_sums[k];
    return chosen(sums, gs_rest_sum, way, far, between, edge);
}

[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint thread : SV_GroupIndex) {
    uint listed = listed_tile(t_list, group.x), k;
    if (listed == NO_TILE) return;
    int2 tile = int2(listed & 0xffff, listed >> 16);
    float2 middle = tile * 16 + 8;

    Best best, rough[KINDS];
    best.cost = 1e9;
    best.x = 9999;
    best.y = 9999;
    seek(thread, tile, rough);
    float2 way = 0, little = 0;
    float3 left = 0;
    bool edge;
    [loop] for (k = 0; k < 9; k++) {
        float3 is = k % 3 == uint3(0, 1, 2);
        Best from = rough[0];
        if (k >= 3) from = rough[1];
        way = k < 6 ? float2(dot(from.x, is), dot(from.y, is)) * 8 : k == 8 ? little : 0;
        bool some = !(way.x > 3000);
        left = around(thread, some, middle, way, k == 7 ? 8 : 4, true, false, edge);
        if (k == 7) little = way;
        else if (some && !(left.x > 0.8 * left.y)) put(best, left.z, int2(way) / 4);
    }
    uint3 found = 0;
    bool some = false;
    [loop] for (k = 0; k < 9; k++) {
        uint step = k % 3;
        float3 is = k / 3 == uint3(0, 1, 2);
        if (step == 0) {
            way = float2(dot(best.x, is), dot(best.y, is)) * 4;
            some = !(way.x > 3000);
        }
        left = around(thread, some, middle, way, 2.0 / (1u << step), false, step == 2, edge);
        some = some && !(left.x > 0.8 * left.y);
        float part = left.x / max(left.y, 1e-3);
        if (step == 2 && some && !(all(abs(way) < 0.4) || part > MOST_LEFT)) {
            found = is ? pack(way, uint(1 + 62 * saturate(left.z / max(left.y, 1e-3))) + (edge ? 64 : 0)) : found;
            if (thread == 0 && !edge && part < 0.45 && left.y > 2) vote(way, left.y, part);
        }
    }
    // The best first.
    #define ORDER(a, b) if (a == 0 || (b != 0 && b >> 25 < a >> 25)) { uint t = a; a = b; b = t; }
    ORDER(found.x, found.y) ORDER(found.y, found.z) ORDER(found.x, found.y)
    if (thread == 0) o_found[tile] = uint4(found, 0);
}
#endif

// Of a cell of a pair in which too much changes: with nothing over it as no other has it, and then as its way.
#define TOO_MUCH 0x1000800u
#define ALONE (1u << 26)

#if PASS == 2 || PASS == 3 || PASS == 10 || PASS == 11
Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_was : register(t1);
Texture2D<uint> t_cell : register(t2);
Texture2D<uint> t_sums : register(t3);
#if PASS == 2 || PASS == 10
Texture2D<uint4> t_found : register(t4);
RWTexture2D<uint> o_first : register(u0);
RWTexture2D<uint> o_claims : register(u1);
#else
Texture2D<uint> t_first : register(t4);
Texture2D<uint> t_claims : register(t5);
RWTexture2D<uint> o_second : register(u0);
#endif

#if PASS == 2 || PASS == 10
// The ways to try: three each of the cell's own tile and of the three next to it on its side, and the one most things go.
uint asked(int2 cell, uint k) {
    uint top = t_sums[MOST_VOTED], most_go = top ? t_sums[int2((top & 4095) % 83, (top & 4095) / 83) + WAYS_AT] : 0;
    uint3 of = t_found[(cell >> 1) + ((cell & 1) * 2 - 1) * int2(k / 3 & 1, k / 6)].xyz;
    return k == 12 ? most_go : k % 3 == 0 ? of.x : k % 3 == 1 ? of.y : of.z;
}
#define TRIED 13
#else
static const int2 AROUND[13] = { int2(0, 0), int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1), int2(-1, -1), int2(1, -1), int2(-1, 1),
                                 int2(1, 1), int2(-2, 0), int2(2, 0), int2(0, -2), int2(0, 2) };
// Those of the cells around, and then eight small steps from the best of them.
uint asked(int2 cell, uint k) { return t_first[cell + AROUND[k]]; }
#define TRIED 21
#endif

// Of a cell that stands still because nothing was found: not a word for standing still.
#define LOST(key) (((key) & KEY) == 0x1000800 && ((key) >> 25 & 7) == 1)

// How good a claim a way has to its place in the older plane: by how much it explains, how many things go that way, and how
// short it is.
float claim(float left, float rest, float2 way) {
    uint votes = t_sums[int2(clamp(round(way / 8 + BINS - 0.5), 0, 2 * BINS))];
    uint top = max(t_sums[MOST_VOTED] >> 12, 1);
    return saturate(0.6 * (1 - left / max(rest, 1e-3)) + 0.25 * votes / top + 0.15 * (1 - length(way) / 370));
}

#if PASS == 2 || PASS == 3
[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    int2 cell = id.xy;
    if (any(id.xy >= g_cells)) return;
    #if PASS == 2
    #define OUT o_first
    #else
    #define OUT o_second
    #endif
    if (t_sums[COUNT] > MOST_TILES) { OUT[cell] = TOO_MUCH; return; }
    if ((t_cell[cell] & (NEWER | CHANGED)) != (NEWER | CHANGED)) { OUT[cell] = 0; return; }

    float2 middle = cell * 8 + 4, best = 0;
    float rest_sum = 0, there_sum = 0, least = 0, best_left = 0;
    float4 done_x = 999, done_y = 999;
    [loop] for (uint k = 0; k <= TRIED; k++) {
        // Standing still first, what is left then is what there is to explain.
        float2 way = 0;
        bool small_step = k > 13, guess = false;
        if (k > 0 && !small_step) {
            uint key = asked(cell, k - 1);
            way = way_of(key);
            guess = PASS == 2 && k < 13 && key >> 31;
            // (Most of them are one and the same.)
            if (key == 0 || all(abs(way) < 0.2) || any(abs(way.x - done_x) + abs(way.y - done_y) < 0.6)) continue;
            done_x = float4(way.x, done_x.xyz);
            done_y = float4(way.y, done_y.xyz);
        }
        #if PASS == 3
        // What turns or grows goes its own way in every cell.
        static const float STEP = 1.5;
        if (small_step) {
            if (all(best == 0) || best_left < 0.12 * rest_sum) break;
            way = best + AROUND[k - 13] * STEP;
        }
        #endif

        // The cell and half a cell around it, in means of 2 x 2 px.
        float left = 0, came = 0, went = 0, doubts = 0;
        float2 twice = twice_of(way);
        [loop] for (uint i = 0; i < 64; i++) {
            uint2 tap = uint2(i & 7, i >> 3);
            float2 p = middle + (float2(tap) - 3.5) * 2, q = p + way;
            if (!in_window(p)) continue;
            float4 now = t_now.SampleLevel(s_smooth, p / g_shown, 0), was = t_was.SampleLevel(s_smooth, p / g_shown, 0);
            float rest = differ(now, was);
            float4 was_there = t_was.SampleLevel(s_smooth, q / g_shown, 0), now_there = t_now.SampleLevel(s_smooth, q / g_shown, 0);
            float4 was_before = t_was.SampleLevel(s_smooth, (q + way) / g_shown, 0);
            float2 both = in_window(q) ? unexplained(now, was, rest, was_there, now_there, was_before, twice) : float2(0.5 * rest, 0);
            float lacks = both.x;
            float weight = all(tap >= 2 && tap <= 5) ? 1 : 0.4, arrives = most(lifted(now, was));
            left += weight * lacks;
            doubts += weight * both.y;
            came += weight * arrives;
            if (k == 0) there_sum += weight * max(most(now), most(was));
            float leads = differ(was, t_now.SampleLevel(s_smooth, (p - way) / g_shown, 0));
            went += weight * saturate(1 - 5 * arrives) * max(min(rest, leads) - lacks, 0);
        }
        // Where nothing came over what was there, something went: this same way, or it is what lay behind that is seen, which
        // comes from nowhere.
        if (k > 0) left += went * saturate(1 - 3 * came / max(rest_sum, 1e-3));

        float cost = left;
        if (k == 0) rest_sum = left;
        else cost = left / GAIN + LEAST + doubt(float2(left, doubts), rest_sum);
        // Nothing of the one is in the other: it came or went, or was not found again (a number under a mark that counts).
        bool lost = rest_sum > 0.75 * there_sum;
        #if PASS == 2
        // (Of two that explain the same the one with the better claim.)
        // (And what a straight edge says of itself after what others say of it.)
        if (k > 0) cost += (guess ? 0.05 : 0) * rest_sum - 0.2 * rest_sum * claim(left, rest_sum, way);
        #else
        // Standing still is a way as others are, for the neighbours.
        // (Of what was not found again they decide, not the others of its kind.)
        float apart = 0, all_of = 0.01;
        if (lost && k > 0) cost = min(cost, 0.9 * rest_sum);
        [loop] for (uint n = 1; n < 13; n++) {
            uint other = asked(cell, n);
            if (other && !LOST(other)) { all_of += 1; apart += saturate(length(way - way_of(other)) / 4); }
        }
        cost += TOGETHER * (rest_sum + 2) * apart / all_of;
        if (small_step) cost += 0.05 * rest_sum;
        if (k > 0) {
            uint taken = t_claims[int2(floor((middle + way) / 8))];
            bool others = taken && length(way_of(taken) - way) > 6;
            if (others && (taken >> 25) / 127.0 > claim(left, rest_sum, way) + 0.03) cost += TAKEN * rest_sum;
        }
        #endif
        if (k == 0 || cost < least) { least = cost; best = way; best_left = left; }
    }
    #if PASS == 2
    if (any(best != 0)) {
        uint of;
        InterlockedMax(o_claims[int2(floor((middle + best) / 8))], pack(best, uint(127 * claim(best_left, rest_sum, best))), of);
    }
    #endif
    // (With it how much of it there is, and how much of that is explained: 0 is a cell where nothing changes.)
    uint good = any(best != 0) ? uint(7 * saturate(1 - best_left / max(rest_sum, 1e-3))) : rest_sum > 0.75 * there_sum ? 1 : 0;
    OUT[cell] = pack(best, 8 * min(15, uint(1 + rest_sum / 2.4)) + good);
}
#endif
#endif

#if PASS == 10 || PASS == 11
// PASS 2 and 3 once more, the same to the bit, with 64 threads for each cell of the listed tiles where those have one for every
// cell there is: a map that turns is some 700 cells, a dozen groups of theirs, whose threads look at one point after the
// other. What they write is set to 0 ahead of them.
#if PASS == 10
Texture2D<uint> t_list : register(t5);
#define OUT o_first
#else
Texture2D<uint> t_list : register(t6);
#define OUT o_second
#endif
#define POINTS 64
#define WAYS 14             // standing still and those that are asked for
#ifndef AT_ONCE
#define AT_ONCE 4           // so many of them are looked at before their sums are waited for
#endif
#define SLOTS ((WAYS + AT_ONCE - 1) / AT_ONCE * AT_ONCE)
groupshared uint gs_asked[WAYS - 1];
groupshared float3 gs_ways[SLOTS];              // beside each whether its word counts less
groupshared float3 gs_points[AT_ONCE * POINTS]; // what a way leaves unexplained of a point, the doubts, and what went
groupshared float2 gs_there[POINTS];            // what came over a point, and how much there is in either plane
groupshared float3 gs_sums[AT_ONCE];
groupshared float2 gs_there_sums;
groupshared bool gs_goes;                       // whether there are more small steps to take

float weight_of(uint i) { uint2 tap = uint2(i & 7, i >> 3); return all(tap >= 2 && tap <= 5) ? 1 : 0.4; }

// A thread's point of the cell and half a cell around it, in means of 2 x 2 px.
struct Point {
    bool seen;
    float2 at;
    float4 now, was;
    float rest;
};
Point point_of(int2 cell, uint i) {
    Point p;
    p.at = cell * 8 + 4 + (float2(uint2(i & 7, i >> 3)) - 3.5) * 2;
    p.seen = in_window(p.at);
    p.now = 0;
    p.was = 0;
    [branch] if (p.seen) {
        p.now = t_now.SampleLevel(s_smooth, p.at / g_shown, 0);
        p.was = t_was.SampleLevel(s_smooth, p.at / g_shown, 0);
    }
    p.rest = differ(p.now, p.was);
    gs_there[i] = float2(most(lifted(p.now, p.was)), max(most(p.now), most(p.was)));
    return p;
}

void look(uint slot, uint i, Point p, bool wanted, float2 way) {
    float3 left = 0;
    [branch] if (wanted && p.seen) {
        float2 q = p.at + way;
        float4 was_there = t_was.SampleLevel(s_smooth, q / g_shown, 0), now_there = t_now.SampleLevel(s_smooth, q / g_shown, 0);
        float4 was_before = t_was.SampleLevel(s_smooth, (q + way) / g_shown, 0);
        left.xy = in_window(q) ? unexplained(p.now, p.was, p.rest, was_there, now_there, was_before, twice_of(way)) : float2(0.5 * p.rest, 0);
        float leads = differ(p.was, t_now.SampleLevel(s_smooth, (p.at - way) / g_shown, 0));
        left.z = max(min(p.rest, leads) - left.x, 0);
    }
    gs_points[slot * POINTS + i] = left;
}

// Added up by one thread in the order PASS 2 and 3 have: in another the sums would be rounded otherwise.
void add_up(uint slot) {
    float left = 0, doubts = 0, went = 0;
    [loop] for (uint i = 0; i < POINTS; i++) {
        float3 of = gs_points[slot * POINTS + i];
        float weight = weight_of(i);
        left += weight * of.x;
        doubts += weight * of.y;
        went += weight * saturate(1 - 5 * gs_there[i].x) * of.z;
    }
    gs_sums[slot] = float3(left, doubts, went);
}

// What the first thread knows of the cell so far.
struct Known {
    float2 best;
    float rest_sum, there_sum, least, best_left;
};

// Takes `way` up if it costs less than the best so far; the reasons stand in PASS 2 and 3.
void weigh(inout Known known, int2 cell, float2 way, bool first, bool guess, bool small_step, float3 sums) {
    float left = sums.x;
    if (first) {
        known.rest_sum = left;
        known.there_sum = gs_there_sums.y;
    } else left += sums.z * saturate(1 - 3 * gs_there_sums.x / max(known.rest_sum, 1e-3));
    float rest_sum = known.rest_sum, cost = left;
    if (!first) cost = left / GAIN + LEAST + doubt(float2(left, sums.y), rest_sum);
    #if PASS == 10
    if (!first) cost += (guess ? 0.05 : 0) * rest_sum - 0.2 * rest_sum * claim(left, rest_sum, way);
    #else
    float apart = 0, all_of = 0.01;
    bool lost = rest_sum > 0.75 * known.there_sum;
    if (lost && !first) cost = min(cost, 0.9 * rest_sum);
    [loop] for (uint n = 1; n < 13; n++) {
        uint other = gs_asked[n];
        if (other && !LOST(other)) { all_of += 1; apart += saturate(length(way - way_of(other)) / 4); }
    }
    cost += TOGETHER * (rest_sum + 2) * apart / all_of;
    if (small_step) cost += 0.05 * rest_sum;
    if (!first) {
        uint taken = t_claims[int2(floor((cell * 8 + 4 + way) / 8))];
        bool others = taken && length(way_of(taken) - way) > 6;
        if (others && (taken >> 25) / 127.0 > claim(left, rest_sum, way) + 0.03) cost += TAKEN * rest_sum;
    }
    #endif
    if (first || cost < known.least) { known.least = cost; known.best = way; known.best_left = left; }
}

[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint thread : SV_GroupIndex) {
    uint k, w;
    if (t_sums.Load(int3(COUNT, 0)) > MOST_TILES) {
        [loop] for (k = group.x * 64 + thread; k < g_cells.x * g_cells.y; k += MOST_TILES * 4 * 64) OUT[uint2(k % g_cells.x, k / g_cells.x)] = TOO_MUCH;
        return;
    }
    uint listed = listed_tile(t_list, group.x / 4);
    int2 cell = int2(listed & 0xffff, listed >> 16) * 2 + int2(group.x & 1, group.x >> 1 & 1);
    if (listed == NO_TILE || (t_cell.Load(int3(cell, 0)) & (NEWER | CHANGED)) != (NEWER | CHANGED)) return;

    Point here = point_of(cell, thread);
    if (thread < WAYS - 1) gs_asked[thread] = asked(cell, thread);
    GroupMemoryBarrierWithGroupSync();
    // Standing still first, what is left then is what there is to explain. (Every thread counts them, one writes them down.)
    uint many = 1;
    float4 done_x = 999, done_y = 999;
    if (thread == 0) gs_ways[0] = 0;
    [loop] for (k = 0; k < WAYS - 1; k++) {
        uint key = gs_asked[k];
        float2 way = way_of(key);
        // (Most of them are one and the same.)
        if (key == 0 || all(abs(way) < 0.2) || any(abs(way.x - done_x) + abs(way.y - done_y) < 0.6)) continue;
        done_x = float4(way.x, done_x.xyz);
        done_y = float4(way.y, done_y.xyz);
        if (thread == 0) gs_ways[many] = float3(way, PASS == 10 && k < 12 && key >> 31);
        many++;
    }
    if (thread == 1) {
        float2 sum = 0;
        [loop] for (k = 0; k < POINTS; k++) sum += weight_of(k) * gs_there[k];
        gs_there_sums = sum;
    }
    GroupMemoryBarrierWithGroupSync();
    Known known;
    known.best = 0;
    known.rest_sum = known.there_sum = known.least = known.best_left = 0;
    [loop] for (uint from = 0; from < WAYS; from += AT_ONCE) {
        [unroll] for (w = 0; w < AT_ONCE; w++) look(w, thread, here, from + w < many, gs_ways[from + w].xy);
        GroupMemoryBarrierWithGroupSync();
        if (thread < AT_ONCE && from + thread < many) add_up(thread);
        GroupMemoryBarrierWithGroupSync();
        if (thread == 0) [loop] for (w = 0; w < AT_ONCE && from + w < many; w++) {
            float3 way = gs_ways[from + w];
            weigh(known, cell, way.xy, from + w == 0, way.z != 0, false, gs_sums[w]);
        }
    }
    #if PASS == 11
    // What turns or grows goes its own way in every cell: eight small steps from the best of them.
    static const float STEP = 1.5;
    [loop] for (k = 1; k < 9; k++) {
        if (thread == 0) {
            gs_goes = (k == 1 || gs_goes) && !(all(known.best == 0) || known.best_left < 0.12 * known.rest_sum);
            gs_ways[0] = float3(known.best + AROUND[k] * STEP, 0);
        }
        GroupMemoryBarrierWithGroupSync();
        look(0, thread, here, gs_goes, gs_ways[0].xy);
        GroupMemoryBarrierWithGroupSync();
        if (thread == 0 && gs_goes) {
            add_up(0);
            weigh(known, cell, gs_ways[0].xy, false, false, true, gs_sums[0]);
        }
    }
    #endif
    // (Not by a second `return`: of a program with one ahead of its barriers and one behind them Windows' own software card
    // writes where nothing is, and takes the process with it.)
    if (thread == 0) {
        float2 best = known.best;
        #if PASS == 10
        if (any(best != 0)) {
            uint of;
            InterlockedMax(o_claims[int2(floor((cell * 8 + 4 + best) / 8))], pack(best, uint(127 * claim(known.best_left, known.rest_sum, best))), of);
        }
        #endif
        uint good = any(best != 0) ? uint(7 * saturate(1 - known.best_left / max(known.rest_sum, 1e-3))) : known.rest_sum > 0.75 * known.there_sum ? 1 : 0;
        OUT[cell] = pack(best, 8 * min(15, uint(1 + known.rest_sum / 2.4)) + good);
    }
}
#endif

#define BEYOND 64           // things reach so many pixels past the window's edge
#define SURFACE (1u << 25)  // with a way: the cell is of a surface, 0 is a way too there
#define ALL_GOES (1u << 27) // with a way: next to nothing stands still around, so what looks still is the inside of what moves
#define MOVES(key) (((key) & KEY) != 0 && ((key) & KEY) != 0x1000800)

#if PASS == 4
Texture2D<uint> t_second : register(t0);
Texture2D<uint> t_cell : register(t1);
RWTexture2D<uint> o_way : register(u0);
RWTexture2D<uint> o_left_high : register(u1);
RWTexture2D<uint> o_left_low : register(u2);

// Of a cell that looks still: the way of the plain thing it is the inside of; 0 if it is of something that stands. From it
// to all four sides, over cells that are alike along that side, up to one that changes: those that say a way have to say the
// same. Where the thing ends and nothing changes it has not gone to that side, nor has what is not alike along it. And it was
// here in both frames, so it has not gone farther than it is wide: its edges fit another one like it as well.
uint inside_of(int2 cell) {
    uint own = t_cell[cell], heaviest = 0, way = 0;
    bool2 stands = bool2(!(own & ALIKE_X), !(own & ALIKE_Y));
    if (all(stands)) return 0;
    float2 low = 9999, high = -9999, wide = 1;
    bool told = false;
    [loop] for (uint i = 0; i < 4 * WIDEST; i++) {
        uint side = i / WIDEST, last = side * WIDEST + WIDEST - 1;
        bool down = side > 1;
        told = told && i % WIDEST != 0;
        if (!(own & (down ? ALIKE_Y : ALIKE_X))) { i = last; continue; }
        int2 at = cell + (side & 1 ? 1 : -1) * int2(!down, down) * int(1 + i % WIDEST);
        uint holds = t_cell[at];
        wide += float2(!down, down) * (i == last ? 99 : 1);
        if (told) {
            if (!(holds & NEWER)) i = last;
            continue;
        }
        if (!(holds & CHANGED)) {
            if (holds & NEWER && holds & (down ? ALIKE_Y : ALIKE_X)) {
                if (i == last) return 0;
                continue;
            }
            stands = stands || bool2(!down, down);
            i = last;
            continue;
        }
        told = true;
        // (Where it has left, or where something else comes or goes, nothing is said.)
        uint there = t_second[at], weight = 1 + (there >> 28) * (there >> 25 & 7);
        float2 its = way_of(there);
        if (there == 0 || all(abs(its) < 0.2)) continue;
        low = min(low, its);
        high = max(high, its);
        if (weight > heaviest) { heaviest = weight; way = there; }
    }
    return way && all(high - low <= ONE_WAY) && !any(stands && abs(way_of(way)) > 0.5) &&
        all(abs(way_of(way)) <= 8 * wide) ? way : 0;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    int2 cell = id.xy;
    if (any(id.xy >= g_cells)) return;
    uint own = t_second[cell];
    // (Of what looks still the inside of something that moves may take that one's way.)
    bool still = own == 0;
    if (own == TOO_MUCH || (still && (t_cell[cell] & (NEWER | CHANGED)) != NEWER)) { o_way[cell] = own ? ALONE : 0; return; }

    uint inside = still ? inside_of(cell) : 0;
    // The way of the heaviest cell beside it, if this one has none.
    uint asked = own, heaviest = 0, i;
    if (still || all(abs(way_of(own)) < 0.2)) {
        [loop] for (i = 0; i < 9; i++) {
            uint other = t_second[cell + int2(i % 3, i / 3) - 1], weight = (other >> 28) * (other >> 25 & 7);
            if (weight > heaviest && any(abs(way_of(other)) >= 0.2)) { heaviest = weight; asked = other; }
        }
    }
    if (asked == 0 && !inside) { o_way[cell] = 0; return; }
    float2 way = way_of(asked), mean = 0;
    float with = 0, all_of = 0.01, along = 0;
    [loop] for (i = 0; i < 9 * 5; i++) {
        int2 by = int2(i % 9, i / 9) - int2(4, 2);
        uint other = t_second[cell + by];
        if (other == 0) continue;
        float2 its = way_of(other);
        float weight = (other >> 28) * (abs(by.x) > 2 ? 0.5 : 1);
        all_of += weight;
        // (What turns or grows goes a little otherwise from cell to cell.)
        if (any(abs(its) >= 0.2) && length(its - way) <= 1.5 + max(abs(by.x), abs(by.y))) {
            along += weight;
            weight *= lerp(0.2, 1, (other >> 25 & 7) / 7.0);
            with += weight;
            mean += weight * its;
        }
    }
    // (What was not found again goes with what is around it, if all of that goes one way and some of it is sure.)
    bool sure = asked == own && with >= SHARED * all_of, drawn = along >= COMMON * all_of && with >= 0.5 * SHARED * all_of;
    bool kept = any(abs(way) >= 0.2) && (sure || drawn);

    // Whether it is of a surface that slides or turns under its own edge, as a map does: such a one has no holes.
    bool surface = false;
    if ((t_cell[cell] & FULL) && (!kept || length(way) <= SURFACE_STEP)) {
        float full = 0;
        [loop] for (i = 0; i < 49; i++) full += (t_cell[cell + int2(i % 7, i / 7) - 3] & (FULL | CHANGED)) == (FULL | CHANGED);
        surface = full >= 49 * SPREAD;
        if (surface && kept) way = mean / with;
    }
    if (!kept) way = 0;
    uint key = kept || surface ? pack(way, 0) : 0;
    if (kept && !surface) {
        uint count = 0;
        [loop] for (i = 0; i < 81; i++) count += (t_cell[cell + int2(i % 9, i / 9) - 4] & (NEWER | CHANGED)) == NEWER;
        if (count <= STILL_CELLS) key |= ALL_GOES;
    }
    if (inside) {
        // (Where it goes little further than its own way the cells beside it know better.)
        if (!(key & ALL_GOES)) key = pack(way_of(inside), 0) | ALL_GOES;
        way = way_of(key);
        kept = true;
        surface = false;
    }
    if (still && !(key & ALL_GOES)) { o_way[cell] = 0; return; }
    o_way[cell] = key | (surface ? SURFACE : 0);
    key &= KEY;
    if (kept) {
        // Where its pixels were, for the older plane's side of PASS 5: of several ways that lead there two are kept.
        int2 from = cell * 8 - (cell == 0) * BEYOND, to = cell * 8 + 7 + (cell == int2(g_cells) - 1) * BEYOND;
        int2 low = max(int2(floor((from + way) / 8)), 0), high = min(int2(floor((to + 0.99 + way) / 8)), int2(g_cells) - 1);
        for (int y = low.y; y <= high.y; y++) for (int x = low.x; x <= high.x; x++) {
            uint of;
            InterlockedMax(o_left_high[int2(x, y)], key, of);
            InterlockedMax(o_left_low[int2(x, y)], KEY + 1 - key, of);
        }
    }
}
#endif

#define GOES 1u             // the newer pixel goes with the way of its cell; the older one goes with a way that leads to it
#define WENT 2u
#define STAYS 4u            // the same in both, and all around it too: a part of something that stands still, or the inside of
                            // something that moves less than it is wide

#if PASS == 5
Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_was : register(t1);
Texture2D<uint> t_cell : register(t2);
Texture2D<uint> t_way : register(t3);
Texture2D<uint> t_left_high : register(t4);
Texture2D<uint> t_left_low : register(t5);
RWTexture2D<uint> o_mask : register(u0);

// Whether the newer plane at p shows what the older does at p + way (0 no, 2 yes, 1 yes, but nothing has changed at `far`,
// the end of the way that is not asked for: it may as well have been there all the time); of a pixel that has not changed
// the ones beside it have to say so too, by chance many a white one is as another.
uint same_there(float2 p, float2 way, float2 far, bool careful) {
    if (!in_window(p) || !in_window(p + way)) return 0;
    float apart = 0, least = careful ? min(MATCHES, 0.4 * most(t_now.SampleLevel(s_smooth, p / g_shown, 0))) : MATCHES;
    [loop] for (uint i = 0; i < (careful ? 5u : 1u); i++) {
        float2 a = (p + (i ? (float2(i & 1, i >> 1 & 1) * 2 - 1) * 2 : 0)) / g_shown, b = a + way / g_shown;
        float4 now = t_now.SampleLevel(s_smooth, a, 0), was_there = t_was.SampleLevel(s_smooth, b, 0);
        // (Nothing lies over what has not changed, there or here: that is no likeness.)
        apart = max(apart, careful ? differ(now, was_there)
                                   : unlike(now, t_was.SampleLevel(s_smooth, a, 0), was_there, t_now.SampleLevel(s_smooth, b, 0)));
    }
    if (apart > least) return 0;
    return differ(t_now.SampleLevel(s_smooth, far / g_shown, 0), t_was.SampleLevel(s_smooth, far / g_shown, 0)) <= EQUAL ? 1 : 2;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 cell : SV_GroupID) {
    if (!(t_cell[cell.xy] & CHANGED || t_way[cell.xy] & ALL_GOES) || any(id.xy >= g_shown)) return;
    if (t_way[cell.xy] == ALONE) { o_mask[id.xy] = STAYS; return; }
    float4 now = t_now[id.xy], was = t_was[id.xy];
    uint key = t_way[cell.xy], high = t_left_high[cell.xy], low = t_left_low[cell.xy];
    low = low ? KEY + 1 - low : 0;
    uint mask = 0;
    if (!MOVES(key)) key = 0;
    if (key || high || t_way[cell.xy]) {
        bool equal = differ(now, was) <= EQUAL, solid = equal && most(now) > SEEN, careful = solid;
        if (solid) {
            [unroll] for (int y = -1; y <= 1; y++) [unroll] for (int x = -1; x <= 1; x++)
                solid = solid && differ(t_now[int2(id.xy) + int2(x, y)], t_was[int2(id.xy) + int2(x, y)]) <= EQUAL;
        }
        float2 at = id.xy + 0.5;
        uint met = key ? same_there(at, way_of(key), at + way_of(key), careful) : 0, was_met = 0;
        bool went = false;
        [unroll] for (uint i = 0; i < 2; i++) {
            uint left = i ? low : high;
            if (left == 0 || (i && low == high)) continue;
            float2 way = way_of(left), p = at - way;
            // (Past the edge the cell there speaks for what is out.)
            uint there = t_way[uint2(clamp(p, 0, g_shown - 0.5)) >> 3];
            if (!MOVES(there) || length(way_of(there) - way) > ONE_WAY) continue;
            went = true;
            was_met = max(was_met, same_there(p, way, p, careful));
        }
        // Two things at one place, one of them a plate that shows the same where the way leads: that one stands still.
        if (!equal && met && was_met && most(now) > SEEN && most(was) > SEEN) {
            if (met < was_met) met = 0;
            else if (was_met < met) was_met = 0;
        }
        // What does not match has changed on its way, unless it came out from behind the thing that went, or goes behind the
        // one that came.
        // (Of what looks still a small thing beside the way is not taken along, as the mark one aims with.)
        bool all_goes = key & ALL_GOES && (met || was_met || !solid);
        if (key && (met || all_goes || !(equal || (was_met && most(was) > SEEN)))) mask |= GOES;
        if (went && (was_met || all_goes || !(equal || (met && most(now) > SEEN)))) mask |= WENT;
        if (solid && !all_goes) mask |= STAYS;
    }
    o_mask[id.xy] = mask;
}
#endif

#if PASS == 6
Texture2D<uint> t_way : register(t0);
RWTexture2D<uint> o_high : register(u0);
RWTexture2D<uint> o_low : register(u1);

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    int2 cell = id.xy;
    if (any(id.xy >= g_cells)) return;
    uint key = t_way[cell];
    if (!MOVES(key)) return;
    key &= KEY;
    float2 way = way_of(key) * g_share;
    int2 from = cell * 8 - (cell == 0) * BEYOND, to = cell * 8 + 7 + (cell == int2(g_cells) - 1) * BEYOND;
    int2 low = max(int2(floor((from + way) / 8)), 0), high = min(int2(floor((to + 0.99 + way) / 8)), int2(g_cells) - 1);
    for (int y = low.y; y <= high.y; y++) for (int x = low.x; x <= high.x; x++) {
        uint of;
        InterlockedMax(o_high[int2(x, y)], key, of);
        InterlockedMax(o_low[int2(x, y)], KEY + 1 - key, of);
    }
}
#endif

#if PASS == 7 || PASS == 8 || PASS >= 12
struct Corner {
    float4 at : SV_Position;
    float2 uv : TEXCOORD0;
};
#endif

#if PASS == 7
Texture2D<float4> t_plane : register(t0);
Texture2D<float4> t_now : register(t1);
Texture2D<float4> t_was : register(t2);
Texture2D<uint> t_cell : register(t3);
Texture2D<uint> t_way : register(t4);
Texture2D<uint> t_mask : register(t5);
Texture2D<uint> t_high : register(t6);
Texture2D<uint> t_low : register(t7);

// (It is written only where something has changed or goes.)
uint mask_at(uint2 at) { return t_cell[at >> 3] & CHANGED || t_way[at >> 3] & ALL_GOES ? t_mask[at] : STAYS; }

float4 main(Corner c) : SV_Target {
    int2 at = int2(c.at.xy), cell = at >> 3;
    uint holds = t_cell[cell], high = t_high[cell];
    // (Read as `Sample` reads it, which may not stand in a branch: the same bits as in a draw without any of this.)
    float2 right = ddx(c.uv), down = ddy(c.uv);
    if (high == 0) {
        if (!(holds & (ANYTHING | CHANGED))) return 0;
        if (!(holds & CHANGED || t_way[cell] & ALL_GOES)) return t_plane.SampleGrad(s_smooth, c.uv, right, down);
    }

    // What does not move: as it is, or on its way from the older to the newer where it stands.
    float4 plain = t_plane.SampleGrad(s_smooth, c.uv, right, down), base = plain, now = 0, was = 0;
    uint mask = 0;
    bool open = false;
    uint own = t_way[cell];
    if (holds & CHANGED || own & ALL_GOES) {
        now = t_now[at];
        was = t_was[at];
        mask = t_mask[at];
        if (own & SURFACE) {
            // A surface: both planes along the way between those of the cells around.
            float2 spot = c.at.xy / 8 - 0.5, part = frac(spot), way = 0;
            float all_of = 0;
            [unroll] for (uint k = 0; k < 4; k++) {
                uint its = t_way[int2(floor(spot)) + int2(k & 1, k >> 1)];
                float weight = its & SURFACE ? (k & 1 ? part.x : 1 - part.x) * (k >> 1 ? part.y : 1 - part.y) : 0;
                way += weight * way_of(its);
                all_of += weight;
            }
            way /= max(all_of, 1e-3);
            float2 p = c.at.xy - way * g_share, q = p + way;
            float4 newer = t_plane.SampleLevel(s_smooth, p / g_shown, 0), older = t_was.SampleLevel(s_smooth, q / g_shown, 0);
            // (What stands still over it is not dragged along.)
            // (What was not found again there is the newer alone: two maps over each other are none.)
            float apart = differ(newer, older);
            float2 weight = float2(1 - g_share, g_share);
            if (apart > MATCHES) {
                weight *= float2(!(mask_at(clamp(p, 0, g_shown - 0.5)) & STAYS), !(mask_at(clamp(q, 0, g_shown - 0.5)) & STAYS));
                if (weight.x > 0) weight.y *= 1 - smoothstep(MATCHES, 2 * MATCHES, apart);
                if (mask & STAYS) weight = 0;
            }
            all_of = weight.x + weight.y;
            base = all_of > 0.01 ? (newer * weight.x + older * weight.y) / all_of : mask & STAYS ? plain : plain + g_share * (was - now);
        } else if (!(mask & STAYS)) {
            if ((mask & (GOES | WENT)) == (GOES | WENT)) { base = 0; open = min(most(now), most(was)) > SEEN; }
            else if (differ(now, was) > EQUAL) {
                // Behind a thing that is there in one of the two only stands what the other shows.
                if (mask == 0) base = plain + g_share * (was - now);
                else if (mask == GOES) base = was * (now.a >= was.a - 0.02 ? 1 : lerp(g_share, 1, now.a / was.a));
                else base = plain * (was.a >= now.a - 0.02 ? 1 : lerp(1 - g_share, 1, was.a / now.a));
            }
        }
    }

    // What moves, laid over it: up to two things, and where neither says anything the way of this very cell.
    uint low = t_low[cell];
    low = low ? KEY + 1 - low : 0;
    bool told = false;
    float4 over = 0;
    [unroll] for (uint i = 0; i < 3; i++) {
        uint key = i == 0 ? high : i == 1 ? low : own;
        if (key == 0 || (i == 1 && length(way_of(low) - way_of(high)) <= ONE_WAY)) continue;
        if (i == 2 && (told || !open || !MOVES(key))) continue;
        float2 way = way_of(key), p = c.at.xy - way * g_share, q = p + way, uv = p / g_shown, there = q / g_shown;
        bool now_in = in_window(p), was_in = in_window(q);
        if (!now_in && !was_in) continue;
        uint2 now_at = clamp(p, 0, g_shown - 0.5), was_at = clamp(q, 0, g_shown - 0.5);
        uint its = t_way[now_at >> 3], now_mask = mask_at(now_at), was_mask = mask_at(was_at);
        if (i < 2) {
            if (!MOVES(its) || length(way_of(its) - way) > ONE_WAY || !(now_in ? now_mask & GOES : was_mask & WENT)) continue;
            // (To the part of a pixel the way of that cell.)
            way = way_of(its);
            p = c.at.xy - way * g_share;
            q = p + way;
            uv = p / g_shown;
            there = q / g_shown;
        }
        // (A surface is whole without it.)
        if ((own & SURFACE) && ((its & SURFACE) || length(way_of(own) - way) <= 2 * ONE_WAY)) continue;
        float4 was_thing = lifted(t_was.SampleLevel(s_smooth, there, 0), was_mask & GOES ? 0 : t_now.SampleLevel(s_smooth, there, 0));
        float4 thing = was_thing;
        if (now_in) {
            float4 under = now_mask & WENT ? 0 : t_was.SampleLevel(s_smooth, uv, 0);
            float4 now_thing = lifted(t_now.SampleLevel(s_smooth, uv, 0), under);
            if (!was_in) was_thing = now_thing;
            float apart = differ(now_thing, was_thing);
            if (i == 2 && apart > MATCHES) continue;
            // (The newer plane itself, and of the older only what has changed on the way: both are read between their pixels.)
            float changed = smoothstep(0.5 * MATCHES, 1.5 * MATCHES, apart);
            thing = lifted(t_plane.SampleLevel(s_smooth, uv, 0), under) + g_share * changed * (was_thing - now_thing);
            // What seems to stay may be the inside of a thing that goes less far than it is wide. It is not laid over itself.
            told = true;
            if ((mask & STAYS) && (now_mask & STAYS)) continue;
            // (Nor over what it hides itself at both ends of its way, that is in it already.)
            if (now_mask & WENT) base *= 1 - saturate(3 * thing.a);
        }
        told = true;
        over += (1 - over.a) * thing;
    }
    if (open && !told) base = differ(now, was) <= EQUAL ? plain : holds & FULL ? plain + g_share * (was - now) : 0;
    return over + (1 - saturate(over.a)) * base;
}
#endif

#if PASS == 8
Corner main(uint i : SV_VertexID) {
    Corner c;
    c.uv = float2(float(i & 1), float(i >> 1)) * 2.0;
    c.at = float4(c.uv.x * 2.0 - 1.0, 1.0 - c.uv.y * 2.0, 0.0, 1.0);
    return c;
}
#endif

#if PASS == 12
// The window in squares of 64 x 64 px, each a strip of two triangles, without those the pixel program has nothing for: it
// returns 0 there, which leaves the picture below as it is. Most of an interface is empty.
Texture2D<uint> t_cell : register(t3);
Texture2D<uint> t_high : register(t6);

Corner main(uint i : SV_VertexID, uint n : SV_InstanceID) {
    uint across = (g_shown.x + 63) / 64, holds = 0, high = 0;
    uint2 square = uint2(n % across, n / across);
    [loop] for (uint k = 0; k < 64; k++) {
        uint3 cell = uint3(square * 8 + uint2(k & 7, k >> 3), 0);
        holds |= t_cell.Load(cell);
        [branch] if (!(g_flags & AS_IT_IS)) high |= t_high.Load(cell);
    }
    bool wanted = holds & (g_flags & AS_IT_IS ? ANYTHING : ANYTHING | CHANGED) || high;
    Corner c;
    c.uv = min((square + uint2(i & 1, i >> 1)) * 64, g_shown) / float2(g_shown);
    c.at = wanted ? float4(c.uv.x * 2.0 - 1.0, 1.0 - c.uv.y * 2.0, 0.0, 1.0) : float4(2.0, 2.0, 0.0, 1.0);
    return c;
}
#endif

#if PASS == 13
Texture2D<float4> t_plane : register(t0);
float4 main(Corner c) : SV_Target { return t_plane.Sample(s_smooth, c.uv); }
#endif

#if PASS == 14
// (A picture of the window's size stands in the place of the plane.)
Texture2D<float4> t_picture : register(t0);
float4 main(Corner c) : SV_Target { return t_picture.Load(int3(c.at.xy, 0)); }
#endif
