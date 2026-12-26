// TENSOR: a picture part of the way between two of the title's, made of both, of its motion vectors, of its depth and of the way
// its camera went (lightfg.rs). The bench tries the same programs outside of the game on recorded frames, so nothing here knows
// of the layer.
//
// A picture part of the way between two of the title's: every surface is thrown to its place then, the nearest wins, and
// each place is painted from both pictures.
//
// The newer picture is "now", the older one "was". A thing at uv p in now was at p + way in was; in the picture made it is at
// p + way * g_share (1/2 half way; 2/3 and 1/3 where two are made). The pictures are not shifted by the title's jitter, its
// depth and vectors are: the scene at uv p is texel (p + jitter) * size of those. The title's textures may be larger than the part
// it draws: they are read by pixel, never by uv, and by the first pass alone. Colours are mixed as they are shown (sRGB
// numbers), not as light.
//
// One compute program for each pass: entry "main", PASS defined as its number, groups of 8 x 8. The textures between them, and
// the passes in their order with what each reads (t0, t1, ...) and writes (u0, u1, ...); lightfg.rs has the same table, and a
// test holds the two together.
//   sizes: drawn, that of the grid the passes work on; shown, the picture's; /N, a part of each side, rounded up
//   tex   name, format, size; keep: two that take turns, "name.was" is the frame before's; clear: 0 before it is written
//   pass  number, when, size : reads : writes. first: once for each frame of the title's, with or without an older one; pair: once
//         between two of them; each: for every picture made
//   depth and vectors are the title's of now; now and was the two pictures; made the one to write (alpha 1)
//@ tex thing  r16f    drawn    keep
//@ tex way    rg16f   drawn
//@ tex mover  rgba16f drawn/16 keep
//@ tex spot   rgba16f drawn/16
//@ tex near   rgba16f drawn/16
//@ tex votes  rg16f   drawn/16 keep
//@ tex cast   rgba16f drawn/16
//@ tex back   r32u    drawn    clear
//@ tex went   rgba16f drawn/16
//@ tex since  rgba16f drawn/16
//@ tex going  rgba16f drawn
//@ tex gone   rgba16f drawn
//@ tex rim    rgba8   drawn
//@ tex dull   rgba16f drawn/2  keep
//@ tex thrown r32u    drawn    clear
//@ tex stirs  r8      drawn/8 clear
//@ tex found  rgba16f drawn
//@ tex off    rg16f   drawn
//@ tex from   rgba16f drawn
//@ tex side   rg16f   drawn
//@ tex rough  r8      drawn clear
//@ pass 0  first drawn    : depth vectors                                            : thing way
//@ pass 1  first drawn/2  : thing thing.was way now                                  : mover spot dull
//@ pass 2  pair  drawn/2  : mover spot                                               : near
//@ pass 3  pair  drawn    : thing thing.was way mover                                : back
//@ pass 4  pair  drawn/2  : thing thing.was way back                                 : went
//@ pass 5  pair  drawn/2  : went mover.was                                           : since
//@ pass 6  pair  drawn    : thing thing.was way mover mover.was back since           : going gone rim
//@ pass 7  pair  drawn/2  : now was thing thing.was going near votes.was             : votes
//@ pass 8  pair  drawn/16 : near votes                                               : cast
//@ pass 9  each  drawn    : thing thing.was going gone rim                           : thrown stirs
//@ pass 10 each  drawn    : thrown thing thing.was going gone stirs                  : found off
//@ pass 11 each  drawn    : dull dull.was found off thing thing.was cast rim               : from side rough
//@ pass 12 each  shown    : now was from side rough                                  : made

cbuffer Given : register(b0)
{
    uint2 g_drawn;                    //   0  the size of the grid the passes work on: what the title draws at, or less
    uint2 g_shown;                    //   8  the picture's size
    float2 g_vectors;                 //  16  the title's vector times this is the way in uv from now to was
    float2 g_jitter;                  //  24  now's jitter in uv
    float2 g_jitter_was;              //  32  was's
    float g_near;                     //  40  near plane in metres: 1 / metres = depth / g_near
    float g_share;                    //  44  how far the made picture is on the way from now to was, 0 to 1
    uint g_flags;                     //  48  1: no camera is known, the matrices are of one that stood still; 4: no older frame is;
                                      //      8: no light is mended (pass 11); 32: all goes evenly on the screen
    uint g_spare0;                    //  52
    float2 g_spare;                   //  56  x: the tangent of half the height of the field of view, 0 where it is not known
    row_major float4x4 g_to_was;      //  64  the camera's: (u, v, 1, 1 / metres) of now times this is w * (u', v', 1, 1 / metres') of was
    row_major float4x4 g_to_now;      // 128  and back
    uint2 g_told;                     // 192  the size the title draws at, its depth's and vectors'
};
SamplerState s_point : register(s0);
SamplerState s_linear : register(s1);

#ifndef TOL
#define TOL 0.015       // nearer by this share: something else, that hides what lies behind it
#endif
#ifndef PASSED
#define PASSED 0.08     // farther by this share: the thing is not there
#endif
#ifndef LESS
#define LESS 0.96       // what the older frame throws wins over the newer one's only when nearer by this
#endif
#ifndef OWN
#define OWN 0.35        // drawn pixels: what the title's vector and the camera differ by for a thing to move by itself
#endif
#ifndef BESIDE
#define BESIDE 1
#endif
#ifndef PLANE
#define PLANE 0.08      // so near to where the ground lies is a thing on the ground
#endif
#ifndef SHADE
#define SHADE 0.3       // how much darker (e to this) a shadow is at the least: paint on a road differs by less
#endif
#ifndef BY_WAY
#define BY_WAY 1
#endif
#ifndef LEAST
#define LEAST 40.0
#endif
#ifndef SOFT
#define SOFT 3.5        // shown pixels
#endif
#define ON_THE_SCREEN 32   // g_flags: all goes evenly on the screen, as it did before
// added to how much of the older picture a place is: it is a guess
#define GUESS 2
#ifndef NEIGHBOURS
#define NEIGHBOURS 2.0  // drawn pixels
#endif
#ifndef HAIR
#define HAIR 10.0       // drawn pixels: how wrong a vector can be that leads to what lies behind
#endif
#ifndef SPREAD
#define SPREAD 4.0      // drawn pixels: how far apart the pixels of one surface come to lie at the most
#endif
#ifndef BEHIND
#define BEHIND 0.08     // farther by this share: another thing behind it
#endif
#ifndef OTHER
#define OTHER 0.25      // nearer by this share: no part of the same thing
#endif
#ifndef YIELD
#define YIELD 0.12      // so much farther than it is a thing's outermost pixel counts
#endif
#ifndef VECTORS
#define VECTORS 1
#endif
#ifndef NEWER
#define NEWER 0
#endif
#ifndef RING
#define RING 2          // drawn pixels
#endif
#ifndef DIRTY
#define DIRTY 0.95      // how much less such a place says when the other picture shows it too
#endif
#ifndef REACH
#define REACH 6.0       // metres: how far from a mover its shadow is looked for
#endif
#ifndef APART
#define APART 0.06      // two surfaces
#endif
// What is thin and near, a fence's wires (0: each as it was before)
#ifndef THIN
#define THIN 1          // a wire is drawn no wider than it is
#endif
#ifndef WIDTH
#define WIDTH 4         // the title's pixels: how wide a wire is at the most
#endif
#ifndef STILL
#define STILL 1         // nothing that moves by itself is a wire
#endif
#ifndef OPEN_AIR
#define OPEN_AIR 0      // a depth: what lies no nearer is the sky, and before it a wire is drawn wide. -1: there too it is not
#endif
#ifndef MESH
#define MESH 1          // what lies between two wires is no crack in them
#endif
#ifndef AGREED
#define AGREED 1        // a wire is only where both pictures have it
#endif
#ifndef MATTE
#define MATTE 1         // where the two pictures differ on a wire they show what lies behind its soft edge: that is painted there
#endif
#ifndef GAP
#define GAP 5           // drawn pixels: so near to where its ground is known what a wire hides is filled sharply. 0: softly
#endif
// What moves by itself and bends: a swinging arm, a leg, a head on a border of light and shade. Each for itself, 0: as before
#ifndef HALO
#define HALO 1          // the pixels round a mover that show what lies behind it go along with it only where nothing else is
#endif
#ifndef SHOWN
#define SHOWN 1         // a mover is open in the older picture only where that shows a thing as near as it
#endif
#ifndef CLAIMED
#define CLAIMED 1       // and not where a nearer pixel of now came from the same place: it was hidden behind that one
#endif
#ifndef EXTEND
#define EXTEND 1        // a limb that went behind something nearer goes on behind it, and is not kept at that one's edge
#endif
#ifndef TILES
#define TILES 1         // farther from what now still shows than an edge can be wrong: as its tile went
#endif
#ifndef SIDED
#define SIDED 1         // a thing that bends is filled up between its pixels, and does not grow past its own edge
#endif
#ifndef ALONE
#define ALONE 1         // the two pictures show a mover in two hues: skin and a shirt. One alone is read, they are not mixed
#endif

// A point of a frame is the row (u, v, 1, 1 / metres); times the camera's matrix, and with 1 / metres times what it moved
// by itself, it is that of the other frame times how many times farther it is there. Its place there, and how far (metres;
// not over 0: behind the camera)
float3 through(float4x4 m, float2 uv, float i, float3 by)
{
    float4 q = mul(float4(uv, 1, i), m);
    q.xyz += i * by;
    return float3(q.xy / q.z, q.z / max(i, 1e-5));
}

float2 middle(int2 p, float2 jitter)
{
    return (p + 0.5) / g_drawn - jitter;
}

// A thing goes evenly in metres and not on the screen: the nearer it is, the faster it goes there. How much of its way it has gone
// so far on the way from now to was (share), by its 1 / metres in both; and its 1 / metres then
float gone(float now, float was, float share)
{
    return g_flags & ON_THE_SCREEN ? share : share * now / max((1 - share) * was + share * now, 1e-12);
}

float then(float now, float was, float share)
{
    return g_flags & ON_THE_SCREEN ? lerp(now, was, share) : now * was / max((1 - share) * was + share * now, 1e-12);
}

bool within(float3 q)
{
    return q.z > 0 && all(q.xy == saturate(q.xy));
}

// a movement told in one frame's terms, in the other's
float3 turned(float3 by, float4x4 m)
{
    return mul(float4(by, 0), m).xyz;
}

// whether these are numbers at all, and under `most` (asked of their bits: a comparison with what is none may come out either
// way)
bool sound(float4 v, float most)
{
    return all((asuint(v) & 0x7FFFFFFF) < asuint(most));
}

// A scene's bars above and below: the title draws them on the near plane itself, where no thing can be, and tells no way
// for them. They are where the picture ends and stay there, whatever its camera does: in `thing` they stand as this
#define LID 1e4
bool lid(float i)
{
    return i > 0.5 * LID;
}

// The last bit of a number in `thing` (a thousandth of its distance) is a mark. Of what stands still: it is a wire, or right
// beside one. Of what moves by itself (under 0): the pixel's own middle shows what lies behind the thing, in that one's colours
float marked(float i, bool so)
{
    return (i < 0 ? HALO : THIN) ? f16tof32((f32tof16(i) & ~1u) | (so ? 1 : 0)) : i;
}

bool by_wire(float i)
{
    return THIN && i > 0 && (f32tof16(i) & 1);
}

// a pixel under its distance: the nearest is the largest
uint key(float i, uint of_now, uint2 p)
{
    return (uint(clamp(log2(max(i, 1e-5)) * 48 + 830, 1, 1023)) << 22) | (of_now << 21) | (p.y * g_drawn.x + p.x);
}

#if PASS == 0

// what stands at each drawn pixel: the nearest in 3 x 3 (its edge's mixed colours go with it), its 1 / metres (under 0: it
// moves by itself) and its way to the older frame
Texture2D<float> t_depth : register(t0);
Texture2D<float2> t_vectors : register(t1);
RWTexture2D<float> o_thing : register(u0);
RWTexture2D<float2> o_way : register(u1);

// does what stands at the title's pixel `at` move by itself? Its 1 / metres and its way to the older frame
bool goes(int2 at, float depth, out float i, out float2 way)
{
    i = max(depth / g_near, 1e-5);
    float2 uv = (at + 0.5) / g_told - g_jitter, told = t_vectors.Load(int3(at, 0));
    way = told * g_vectors;
    float2 own = way - (through(g_to_was, uv, i, 0).xy - uv);
    // (-10000: the title tells no way.)
    return length(own * g_drawn) > OWN && all(isfinite(own)) && all(abs(told) < 9000);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, end = int2(g_told) - 1;
    if (any(id.xy >= g_drawn)) return;
    uint2 mid = (2 * id.xy + 1) * g_told / (2 * g_drawn);
    int2 at = mid, own_at = mid;
    float best = t_depth.Load(int3(at, 0)), own_best = best, first = best;
    [branch] if (all(g_told == g_drawn) && all(p > 0) && all(p < end)) {
        // (the nine at once, where the grid is the title's own)
        float2 of;
        t_depth.GetDimensions(of.x, of.y);
        float4 a = t_depth.Gather(s_point, p / of), b = t_depth.Gather(s_point, (p + int2(1, 0)) / of),
            c = t_depth.Gather(s_point, (p + int2(0, 1)) / of), d = t_depth.Gather(s_point, (p + 1) / of);
        float3 most = float3(best + 1e-9, 0, 0);
        if (a.w > most.x) most = float3(a.w, -1, -1);
        if (a.z > most.x) most = float3(a.z, 0, -1);
        if (b.z > most.x) most = float3(b.z, 1, -1);
        if (a.x > most.x) most = float3(a.x, -1, 0);
        if (b.y > most.x) most = float3(b.y, 1, 0);
        if (c.x > most.x) most = float3(c.x, -1, 1);
        if (c.y > most.x) most = float3(c.y, 0, 1);
        if (d.y > most.x) most = float3(d.y, 1, 1);
        best = max(best, most.x - 1e-9);
        at += int2(most.yz);
    } else {
        int2 lo = int2(id.xy * g_told / g_drawn) - 1, hi = ((id.xy + 1) * g_told + g_drawn - 1) / g_drawn;
        // (the title's pixels whose middle is in this one)
        uint2 whole = 2 * g_drawn;
        int2 from = (2 * id.xy * g_told + g_drawn - 1) / whole, to = int2((2 * (id.xy + 1) * g_told + g_drawn - 1) / whole) - 1;
        for (int y = lo.y; y <= hi.y; y++) for (int x = lo.x; x <= hi.x; x++) {
            int2 q = clamp(int2(x, y), 0, end);
            float d = t_depth.Load(int3(q, 0));
            if (d > best + 1e-9) {
                best = d;
                at = q;
            }
            if (THIN && d > own_best && all(q >= from) && all(q <= to)) {
                own_best = d;
                own_at = q;
            }
        }
    }
    // (a pixel more than the nearest reaches: the picture has their edge soft)
    float ends = best;
    static const int2 beside[4] = { int2(2, 0), int2(-2, 0), int2(0, 2), int2(0, -2) };
    float4 about;
    [unroll] for (int k = 0; k < 4; k++) about[k] = t_depth.Load(int3(clamp(int2(mid) + beside[k], 0, end), 0));
    ends = max(ends, max(max(about.x, about.y), max(about.z, about.w)));
    if (ends > 0.99999) {
        o_thing[p] = LID;
        o_way[p] = 0;
        return;
    }
    float i;
    bool wire = false;
    float2 way;
    bool moves = goes(at, best, i, way);
#if THIN
    [branch] if (!(STILL && moves)) {
        // What is nearest here may be a wire: past it what lies behind shows again. Its soft edge is left to what lies behind,
        // or a fence would hide most of that: each of the title's pixels counts for the one pixel its middle is in
        float behind = best * (1 - BEHIND);
        [branch] if (own_best < behind) {
            int2 on = at - int2(mid), step = abs(on.x) >= abs(on.y) ? int2(sign(on.x), 0) : int2(0, sign(on.y));
            wire = min(min(t_depth.Load(int3(clamp(at + 2 * step, 0, end), 0)),
                t_depth.Load(int3(clamp(at + min(3, WIDTH) * step, 0, end), 0))),
                t_depth.Load(int3(clamp(at + WIDTH * step, 0, end), 0))) < behind && own_best > OPEN_AIR;
            [branch] if (wire) {
                best = own_best;
                moves = goes(own_at, best, i, way);
            }
        } else if (min(min(about.x, about.y), min(about.z, about.w)) < behind) {
            float4 past;
            [unroll] for (int k = 0; k < 4; k++)
                past[k] = t_depth.Load(int3(clamp(int2(mid) + beside[k] * min(3, WIDTH) / 2, 0, end), 0));
            past = min(past, about);
            wire = max(past.x, past.y) < behind && min(past.x, past.y) > OPEN_AIR
                || max(past.z, past.w) < behind && min(past.z, past.w) > OPEN_AIR;
        }
    }
#endif
    float2 here = middle(p, g_jitter);
    // (the last bit says of what moves by itself that this pixel shows what lies behind it, of the rest that it is by a wire)
    o_thing[p] = marked(moves ? -i : i, moves ? first < best * (1 - BEHIND) : wire);
    o_way[p] = moves ? way : through(g_to_was, here, i, 0).xy - here;
}

#endif

#if PASS == 1

// of each 16 x 16: how what moves by itself there moved since the older frame (what most of its pixels agree on), in now's
// terms, and how much of the tile it is
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float2> t_way : register(t2);
Texture2D<float4> t_now : register(t3);
RWTexture2D<float4> o_mover : register(u0);
RWTexture2D<float4> o_spot : register(u1);
RWTexture2D<float4> o_dull : register(u2);  // the picture without its fine marks, for pass 11
groupshared float4 s[64];
groupshared float2 z[64];
groupshared float2 stand[64];
groupshared uint most;

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 tile : SV_GroupID, uint l : SV_GroupIndex)
{
    float2 half_size = (g_drawn + 1) / 2, at_dull = (id.xy + 0.5) / half_size, e = 0.25 / half_size;
    o_dull[id.xy] = (t_now.SampleLevel(s_linear, at_dull + e, 0) + t_now.SampleLevel(s_linear, at_dull - e, 0) +
        t_now.SampleLevel(s_linear, at_dull + float2(e.x, -e.y), 0) +
        t_now.SampleLevel(s_linear, at_dull + float2(-e.x, e.y), 0)) / 4;
    int2 p = min(id.xy * 2 + ((id.x + id.y) & 1), g_drawn - 1);
    float i = t_thing.Load(int3(p, 0));
    float2 uv = middle(p, g_jitter), to = uv + t_way.Load(int3(p, 0));
    bool moves = i < 0 && all(to == saturate(to));
    stand[l] = lid(i) ? 0 : float2(max(i, 0), i > 0);
    i = abs(i);
    float4 q = mul(float4(uv, 1, i), g_to_was) / i;
    float then = moves ? 1 /
        max(abs(t_was.Load(int3(clamp(int2((to + g_jitter_was) * g_drawn), 0, int2(g_drawn) - 1), 0))), 1e-5) : 0;
    s[l] = float4(q.xyz, moves);
    z[l] = float2(then - q.z, 0.015 * then + 0.01);
    if (l == 0) most = 0;
    GroupMemoryBarrierWithGroupSync();
    uint n = 0, k;
    if (moves) for (k = 0; k < 64; k++) n += s[k].w > 0 && abs(z[k].x - z[l].x) < z[l].y;
    InterlockedMax(most, n << 6 | l);
    GroupMemoryBarrierWithGroupSync();
    uint b = most & 63;
    bool with = moves && abs(z[l].x - z[b].x) < z[b].y;
    GroupMemoryBarrierWithGroupSync();  // (all have looked at z before it becomes something else)
    s[l] = with ? float4(to * then - q.xy, then - q.z, 1) : 0;
    z[l].x = with ? i : 0;
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    float4 sum = 0;
    float2 all_still = 0;
    float at = 0;
    for (k = 0; k < 64; k++) {
        sum += s[k];
        at += z[k].x;
        all_still += stand[k];
    }
    float4 goes = sum.w >= 5 ? float4(turned(sum.xyz / sum.w, g_to_now), sum.w / 64) : 0;
    // (Come out of the sky, as a wrong vector says: farther than the texture's numbers go.)
    if (!sound(goes, 60000)) goes = 0;
    o_spot[tile.xy] = float4(goes.w > 0 ? at / sum.w : 0, all_still.x / max(all_still.y, 1), 0, 0);
    o_mover[tile.xy] = goes;
}

#endif

#if PASS == 2

// for what stands still in each 16 x 16: how the closest of what moves by itself near it moved (its shadow falls there),
// and that one's 1/z
Texture2D<float4> t_mover : register(t0);
Texture2D<float4> t_spot : register(t1);
RWTexture2D<float4> o_near : register(u0);
#define TAN_Y 0.45

float3 stands(float2 uv, float i)
{
    return float3((uv - 0.5) * 2 * float2(TAN_Y * g_shown.x / g_shown.y, TAN_Y), 1) / max(i, 1e-4);
}

// (each of a group looks at some of the tiles around its own: the number of the closest under how far it is)
#define ASIDE 14
#define WIDE (2 * ASIDE + 1)
groupshared uint closest;
groupshared float4 part[64], rest[64];
groupshared float3 way;

// what a tile says of the way of the mover at `from`: [0] if it goes as `one` does, [1] if it is right beside it
void asks_of(int2 q, int2 tiles, float3 from, float3 one, inout float4 asks[2])
{
    if (any(q < 0) || any(q >= tiles)) return;
    float a = t_spot.Load(int3(q, 0)).x;
    if (a <= 0) return;
    float d = length(stands((q + 0.5) / tiles, a) - from);
    if (d > 3) return;
    float4 m = t_mover.Load(int3(q, 0));
    m = float4(m.xyz, 1) * m.w / (0.3 + d * d);
    if (length(m.xyz / m.w - one) < 0.15 + 0.05 * length(one)) asks[0] += m;
    if (d < 1.2) asks[1] += m;
}

[numthreads(8, 8, 1)]
void main(uint3 tile : SV_GroupID, uint l : SV_GroupIndex)
{
    int2 p = tile.xy, tiles = (g_drawn + 15) / 16u;
    if (l == 0) closest = 0xFFFFFFFF;
    GroupMemoryBarrierWithGroupSync();
    float i = t_spot.Load(int3(p, 0)).y;
    float3 here = stands((p + 0.5) / tiles, i);
    uint best = 0xFFFFFFFF;
    [loop] for (uint n = l; n < WIDE * WIDE; n += 64) {
        int2 q = p + int2(n % WIDE, n / WIDE) - ASIDE;
        if (any(q < 0) || any(q >= tiles)) continue;
        float a = t_spot.Load(int3(q, 0)).x;
        if (a <= 0) continue;
        float d = length(stands((q + 0.5) / tiles, a) - (i > 0 ? here : stands((p + 0.5) / tiles, a)));
        if (d < REACH) best = min(best, uint(d / REACH * 4194303) << 10 | n);
    }
    if (best != 0xFFFFFFFF) InterlockedMin(closest, best);
    GroupMemoryBarrierWithGroupSync();
    // a wheel, an arm and the smoke behind a car go other ways than it does, and its shadow is one piece: the way of the most
    // of what is around the closest, first as that one goes and, where it is alone in that, as all of them do
    float4 asks[2] = { float4(0, 0, 0, 0), float4(0, 0, 0, 0) };
    float3 from = 0, one = 0;
    int2 first = 0;
    [branch] if (closest != 0xFFFFFFFF) {
        first = p + int2((closest & 1023) % WIDE, (closest & 1023) / WIDE) - ASIDE;
        from = stands((first + 0.5) / tiles, t_spot.Load(int3(first, 0)).x);
        one = t_mover.Load(int3(first, 0)).xyz;
        // (every second tile, the closest among them)
        [loop] for (uint n = l; n < (ASIDE + 1) * (ASIDE + 1); n += 64)
            asks_of(first + 2 * int2(n % (ASIDE + 1), n / (ASIDE + 1)) - ASIDE, tiles, from, one, asks);
    }
    part[l] = asks[0];
    rest[l] = asks[1];
    GroupMemoryBarrierWithGroupSync();
    if (l == 0) {
        for (uint k = 1; k < 64; k++) {
            part[0] += part[k];
            rest[0] += rest[k];
        }
        bool alone = part[0].w < 0.35 * rest[0].w;
        way = alone ? rest[0].xyz / max(rest[0].w, 1e-6) : part[0].xyz / max(part[0].w, 1e-6);
    }
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    float4 o = 0;
    if (closest != 0xFFFFFFFF) {
        uint n = closest & 1023;
        int3 q = int3(p + int2(n % WIDE, n / WIDE) - ASIDE, 0);
        o = float4(t_mover.Load(q).xyz, t_spot.Load(q).x);
        o.xyz = way;
    }
    o_near[p] = o;
}

#endif

#if PASS == 3

// of each pixel of the older frame that moves by itself: the pixel of now that came from there, the nearest of them
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float2> t_way : register(t2);
Texture2D<float4> t_mover : register(t3);
RWTexture2D<uint> o_back : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    if (any(p >= int2(g_drawn))) return;
    float i = -t_thing.Load(int3(p, 0));
    if (i <= 0) return;
    float2 uv = middle(p, g_jitter), to = uv + t_way.Load(int3(p, 0));
    if (any(to != saturate(to))) return;
    int2 b = clamp(int2((to + g_jitter_was) * g_drawn), 0, int2(g_drawn) - 1);
    float was = -t_was.Load(int3(b, 0));
    if (was <= 0) return;
    // (What the older frame shows there may be nearer: then this was hidden behind it. A car that comes at the camera was
    // farther than now by as much as it drove.)
    bool same = abs(was * mul(float4(uv, 1, i), g_to_was).z / i - 1) < 0.15;
    int2 tiles = (int2(g_drawn) + 15) / 16u - 1, c = floor((p + 0.5) / 16 - 0.5);
    [loop] for (int k = 0; k < 4 && !same; k++) {
        float4 m = t_mover.Load(int3(clamp(c + int2(k & 1, k >> 1), 0, tiles), 0));
        same = m.w > 0 && abs(was * through(g_to_was, uv, i, turned(m.xyz, g_to_was)).z - 1) < 0.08;
    }
    if (same) InterlockedMax(o_back[b], key(i, 1, p));
}

#endif

#if PASS == 4

// of each 16 x 16 of the older frame: how what moves by itself there went since (what most of its pixels agree on), by the
// pixels of now that came from it, in now's terms, and its 1 / metres: under 0 where now shows none of it any more
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float2> t_way : register(t2);
Texture2D<uint> t_back : register(t3);
RWTexture2D<float4> o_went : register(u0);
#define ACROSS 6
groupshared float4 by[ACROSS * ACROSS];
groupshared float2 of[ACROSS * ACROSS];     // how near another is to be like it; its 1 / metres in the older frame
groupshared uint most;

[numthreads(8, 8, 1)]
void main(uint3 tile : SV_GroupID, uint l : SV_GroupIndex)
{
    uint k;
    if (l == 0) most = 0;
    if (l < ACROSS * ACROSS) {
        by[l] = 0;
        of[l] = 0;
        int2 p = tile.xy * 16 + int2(l % ACROSS, l / ACROSS) * 3;
        float was = all(p < int2(g_drawn)) ? -t_was.Load(int3(p, 0)) : 0;
        [branch] if (was > 0) {
            of[l].y = was;
            uint n = t_back.Load(int3(p, 0)) & 0x1FFFFF;
            [branch] if (n) {
                int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
                float i = abs(t_thing.Load(from)), then = 1 / was;
                float2 uv = middle(from.xy, g_jitter), to = uv + t_way.Load(from);
                float3 q = mul(float4(uv, 1, i), g_to_was).xyz / i;
                by[l] = float4(float3(to * then, then) - q, 1);
                of[l].x = 0.015 * then + 0.01;
            }
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (l < ACROSS * ACROSS && by[l].w > 0) {
        uint same = 0;
        [loop] for (k = 0; k < ACROSS * ACROSS; k++) same += by[k].w > 0 && abs(by[k].z - by[l].z) < of[l].x;
        InterlockedMax(most, same << 6 | (63 - l));
    }
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    float4 sum = 0;
    float far = 0, all_of = 0;
    uint best = 63 - (most & 63);
    [loop] for (k = 0; k < ACROSS * ACROSS; k++) {
        if (most && by[k].w > 0 && abs(by[k].z - by[best].z) < of[best].x) sum += by[k];
        far += of[k].y;
        all_of += of[k].y > 0;
    }
    float4 o = float4(0, 0, 0, -far / max(all_of, 1));
    if (sum.w > 0) o = float4(turned(sum.xyz / sum.w, g_to_now), -o.w);
    o_went[tile.xy] = sound(o, 60000) ? o : 0;
}

#endif

#if PASS == 5

// and where now shows none of it (it has left the picture, or something nearer hides it): as the closest of the same thing
// went that now still shows. w 0: nothing tells
Texture2D<float4> t_went : register(t0);
Texture2D<float4> t_mover_was : register(t1);
RWTexture2D<float4> o_since : register(u0);
#define ROUND 6         // tiles: so far around each is asked, and every second one more than twice as far

#define WIDE (2 * ROUND + 1)
#define WIDER (2 * ROUND + 5)
groupshared float4 part[64];

[numthreads(8, 8, 1)]
void main(uint3 tile : SV_GroupID, uint l : SV_GroupIndex)
{
    int2 p = tile.xy, tiles = (g_drawn + 15) / 16u;
    float4 own = t_went.Load(int3(p, 0)), sum = 0;
    [branch] if (own.w < 0) {
        float4 m = t_mover_was.Load(int3(p, 0));
        // (each of a group asks some of them)
        [loop] for (uint k = l; k < WIDE * WIDE + WIDER * WIDER; k += 64) {
            uint j = k - WIDE * WIDE;
            int2 o = k < WIDE * WIDE ? int2(k % WIDE, k / WIDE) - ROUND : (int2(j % WIDER, j / WIDER) - ROUND - 2) * 2, q = p + o;
            if (any(q < 0) || any(q >= tiles) || k >= WIDE * WIDE && all(abs(o) <= ROUND)) continue;
            float4 a = t_went.Load(int3(q, 0));
            if (a.w <= 0) continue;
            float4 n = t_mover_was.Load(int3(q, 0));
            float apart = abs(a.w + own.w) / max(a.w, -own.w);
            if (m.w > 0 && n.w > 0) apart += length(n.xyz - m.xyz) / (0.05 + max(length(n.xyz), length(m.xyz)));
            if (apart > 0.5) continue;
            float d = dot(o, o);
            sum += float4(a.xyz, 1) / (d * d * (1 + 20 * apart * apart));
        }
    }
    part[l] = sum;
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    [branch] if (own.w < 0) {
        [loop] for (uint k = 1; k < 64; k++) sum += part[k];
        own = sum.w > 0 ? float4(sum.xyz / sum.w, -own.w) : 0;
    }
    o_since[p] = own;
}

#endif

#if PASS == 6

// going: from each pixel of now to its place in the older frame, its 1/z there, how open that place is. gone: from each
// pixel of was to its place in now, its 1/z there, and half and a half of how open now is there (0: now shows what lies
// behind it, it went another way)
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float2> t_way : register(t2);
Texture2D<float4> t_mover : register(t3);
Texture2D<float4> t_mover_was : register(t4);
Texture2D<uint> t_back : register(t5);
Texture2D<float4> t_since : register(t6);
RWTexture2D<float4> o_going : register(u0);
RWTexture2D<float4> o_gone : register(u1);
RWTexture2D<unorm float4> o_rim : register(u2);
static int2 end;
// Of a pixel by those around it: x, right beside something nearer: a picture's colours there are half that thing's; y, a
// thing's outermost: what lies behind it is beside it, and in its colours
float2 edges(Texture2D<float> t, int2 p)
{
    float2 one = 1 / float2(g_drawn), corner = p * one;
    float4 a = t.Gather(s_point, corner), b = abs(t.Gather(s_point, corner + float2(one.x, 0))),
        c = abs(t.Gather(s_point, corner + float2(0, one.y))), d = abs(t.Gather(s_point, corner + one));
    bool wire = by_wire(a.y);
    a = abs(a);
    float i = a.y, nearer = i * (1 + TOL) + 0.001;
    // (right and left, down and up, and the corners)
    float4 cross = float4(t.Load(int3(min(p.x + RING, end.x), p.y, 0)), t.Load(int3(max(p.x - RING, 0), p.y, 0)),
        t.Load(int3(p.x, min(p.y + RING, end.y), 0)), t.Load(int3(p.x, max(p.y - RING, 0), 0)));
    if (THIN) cross = (f32tof16(cross) & 1) && cross > 0 ? 0 : cross;
    float4 side = abs(cross) > nearer, slant = float4(d.y, a.w, b.z, c.x) > nearer;
    float2 away = RING * (side.xz - side.yw) + slant.x * float2(1, 1) - slant.y * float2(1, 1) + slant.z * float2(1, -1)
        - slant.w * float2(1, -1);
    float4 far = min(min(float4(a.xzw, b.x), float4(b.yzw, c.x)), float4(c.yzw, d.y));
#if THIN
    // (a wire's soft edge is what lies right beside it, no more)
    float4 near = max(max(float4(a.xzw, b.x), float4(b.yzw, c.x)), float4(c.yzw, d.y));
    if (wire) return float2(max(max(near.x, near.y), max(near.z, near.w)) > nearer,
        min(min(far.x, far.y), min(far.z, far.w)) < i * (1 - BEHIND));
#endif
    return float2(any(away != 0), min(min(far.x, far.y), min(far.z, far.w)) < i * (1 - BEHIND));
}

float covered(Texture2D<float> t, float2 uv, float2 jitter, float i, out float nearest)
{
    float2 g = (uv + jitter) * g_drawn - 0.5;
    int2 b = floor(g);
    float2 f = g - b;
    float4 j = abs(t.Gather(s_point, (b + 1.0) / g_drawn));
    nearest = max(max(j.x, j.y), max(j.z, j.w));
    return dot(j > i * (1 + TOL) + 0.001, float4((1 - f.x) * f.y, f.x * f.y, f.x * (1 - f.y), (1 - f.x) * (1 - f.y)));
}

float metres(Texture2D<float> t, float2 uv, float2 jitter)
{
    return 1 / max(abs(t.Load(int3(clamp(int2((uv + jitter) * g_drawn), 0, end), 0))), 1e-5);
}

// Where in now the thing at uv of the older frame is (pixel p, 1 / metres i), by the pixels of now that came from it or
// from beside it. What now shows no longer has gone round the thing's edge (gone_round: so many pixels from what it still
// shows): there it is, at the edge. `on`: where it is had it gone on as those pixels went
bool came(int2 p, float2 uv, float i, out float3 q, out float gone_round, out float3 on)
{
    static const int2 to[8] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1), int2(1, 1), int2(-1, -1), int2(1, -1),
        int2(-1, 1) };
    static const int far[11] = { 1, 2, 3, 4, 6, 8, 11, 15, 20, 27, 36 };
    float3 sum = 0;
    float2 ahead = 0;
    float all_of = 0;
    q = on = 0;
    gone_round = 1e9;
    [loop] for (uint k = 0; k < 1 + 8 * 11; k++) {
        uint c = max(k, 1) - 1, d = c / 11, last = k ? d * 11 + 11 : 0;
        int2 o = p + (k ? to[d] * far[c % 11] : 0);
        if (any(o < 0) || any(o > end)) {
            k = last;
            continue;
        }
        float was = -t_was.Load(int3(o, 0));
        if (was <= 0) {
            k = last;
            continue;
        }
        uint n = t_back.Load(int3(o, 0));
        if (!n || abs(was - i) > 0.08 * i) continue;
        n &= 0x1FFFFF;
        int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
        float2 there = middle(from.xy, g_jitter), e = uv - there - t_way.Load(from);
        float px = length(e * g_drawn), w = 1 / (1 + px * px * px);
        sum += w * float3(there + e * min(1, 2 / max(px, 1e-3)), 1 / abs(t_thing.Load(from)));
        ahead += w * (there + e);
        all_of += w;
        gone_round = min(gone_round, px);
        if (k == 0) break;
        k = last;
    }
    if (all_of == 0) return false;
    q = sum / all_of;
    on = float3(ahead / all_of, q.z);
    return true;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    end = int2(g_drawn) - 1;
    if (any(p > end)) return;
    int2 tiles = (end + 16) / 16u - 1;
    float n;
    int k;
    float i = t_thing.Load(int3(p, 0)), p_thing = i;
    float2 uv = middle(p, g_jitter);
    float3 q;
    bool ends = lid(i);
    if (i > 0) q = through(g_to_was, uv, i, 0);
    else {
        // of what moves in the tiles around, that whose way in depth fits best what the older frame shows there
        i = -i;
        q.xy = uv + t_way.Load(int3(p, 0));
        float far = mul(float4(uv, 1, i), g_to_was).z / i, shown = metres(t_was, q.xy, g_jitter_was), off = 1e9;
        q.z = far;
        int2 b = floor((p + 0.5) / 16 - 0.5);
        for (k = 0; k < 4; k++) {
            float4 m = t_mover.Load(int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0));
            if (m.w > 0) {
                float3 r = through(g_to_was, uv, i, turned(m.xyz, g_to_was));
                float d = BY_WAY ? max(length((r.xy - q.xy) * g_drawn) - 1.5, 0) + LEAST * abs(r.z / far - 1) :
                    abs(r.z - shown);
                if (d < off) {
                    off = d;
                    q.z = r.z;
                }
            }
        }
        q.z = max(q.z, 0.02);
        // the title's vector leads where the older frame shows what lies behind: hair and the like tell a wrong one. It
        // went as the thing it is on, where that shows it there
        [branch] if (VECTORS && within(q) && shown > q.z * (1 + PASSED)) {
            float3 v = q;
            off = 0.06;
            for (k = 0; k < 4; k++) {
                float4 m = t_mover.Load(int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0));
                if (m.w <= 0) continue;
                float3 r = through(g_to_was, uv, i, turned(m.xyz, g_to_was));
                if (!within(r) || length((r.xy - v.xy) * g_drawn) > HAIR) continue;
                float d = abs(metres(t_was, r.xy, g_jitter_was) / r.z - 1);
                if (d < off) {
                    off = d;
                    q = r;
                }
            }
        }
    }
    float open = 0;
    if (within(q)) {
        open = 1 - covered(t_was, q.xy, g_jitter_was, 1 / q.z, n);
#if CLAIMED
        [branch] if (p_thing < 0) {
            uint c = t_back.Load(int3(clamp(int2((uv + t_way.Load(int3(p, 0)) + g_jitter_was) * g_drawn), 0, end), 0)) & 0x1FFFFF;
            int2 other = int2(c % g_drawn.x, c / g_drawn.x);
            if (c && any(abs(other - p) > 3) && abs(t_thing.Load(int3(other, 0))) > 1.003 * i) {
                open = 0;
                q.z = max(q.z, 1.03 / max(n, 1e-5));
            }
        }
#endif
        if ((NEWER || SHOWN && p_thing < 0) && n < (1 - PASSED) / q.z - 0.001) open = 0;
        // (a wire's pixel where the older frame has none is that wire's edge)
        if (AGREED && !ends && by_wire(p_thing) && n < (1 - PASSED) / q.z - 0.001) open = -0.01;
    }
    float was = t_was.Load(int3(p, 0));
    o_going[p] = ends ? float4(0, 0, LID, lid(was)) : q.z > 0.02 ? float4(q.xy - uv, 1 / q.z, open) : float4(0, 0, 0, -1);
    i = was;
    uv = middle(p, g_jitter_was);
    float edge = 0;
    float3 on = 0;
    bool by_pixel = false, behind = false;
    if (i > 0) q = through(g_to_now, uv, i, 0);
    else by_pixel = came(p, uv, -i, q, edge, on);
#if EXTEND
    [branch] if (i <= 0 && by_pixel && edge >= 1 && within(on)) {
        behind = covered(t_thing, on.xy, g_jitter, 1 / on.z, n) > 0.5;
        if (behind) q = float3(on.xy, max(on.z, 1.03 / max(n, 1e-5)));
    }
#endif
    [branch] if (i <= 0 && !behind && !(by_pixel && edge < 1)) {
        float3 beside = q;
        // it went as the rest of its thing did since, by what now still shows of that; where nothing tells, as before
        i = -i;
        float4 by = 0;
        float off = 1e9;
        float2 g = (p + 0.5) / 16 - 0.5;
        int2 b = floor(g);
        for (k = 0; k < 4; k++) {
            int2 o = int2(k & 1, k >> 1);
            float4 m = t_since.Load(int3(clamp(b + o, 0, tiles), 0));
            float2 w = lerp(1 - (g - b), g - b, o);
            if (m.w > 0 && abs(m.w - i) < 0.5 * i) by += w.x * w.y * float4(m.xyz, 1);
        }
        [branch] if (by.w > 0.01) q = through(g_to_now, uv, i, -by.xyz / by.w);
        else {
            float4 m = t_mover_was.Load(int3(p / 16u, 0));
            if (m.w <= 0) for (k = 0; k < 4; k++) {
                float4 o = t_mover_was.Load(int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0));
                if (o.w > m.w) m = o;
            }
            q = through(g_to_now, uv, i, turned(-m.xyz, g_to_now));
            b = floor((q.xy + g_jitter) * g_drawn / 16 - 0.5);
            float3 first = q;
            if (within(first)) for (k = 0; k < 4; k++) {
                float4 o = t_mover.Load(int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0));
                if (o.w > 0) {
                    float3 r = through(g_to_now, uv, i, -o.xyz);
                    float d = abs(r.z - metres(t_thing, r.xy, g_jitter)) + 0.1 * length((r.xy - first.xy) * r.z);
                    if (r.z > 0 && d < off) {
                        off = d;
                        q = r;
                    }
                }
            }
        }
        // (only what went round the thing's own edge is at that edge: behind something nearer and out of the picture it goes on)
        by_pixel = by_pixel && within(q) &&
            !(covered(t_thing, q.xy, g_jitter, 1 / q.z, n) > 0.5 && n > (1 + OTHER) / q.z) && !(TILES && edge > 3);
        if (by_pixel) q = beside;
    }
    float there = 0;
    bool passed = false;
    if (within(q)) {
        there = 1 - covered(t_thing, q.xy, g_jitter, 1 / q.z, n);
        passed = n < (1 - PASSED) / q.z - 0.001;
    }
    o_gone[p] = q.z > 0.02 ?
        float4(q.xy - uv, 1 / q.z, passed ? 0 : 0.5 + 0.5 * there * (by_pixel && !behind ? saturate(3 - edge) : 1)) : 0;
    if (lid(was)) o_gone[p] = float4(0, 0, LID, ends);
    float2 of_now = edges(t_thing, p), of_was = edges(t_was, p);
    o_rim[p] = float4(of_now.x, of_was.x, of_now.y, of_was.y);
}

#endif

#if PASS == 7

// Does light go with the mover here? Of what both frames show of the ground near it: how much better the older picture fits
// where the ground would be had it gone with the mover (a shadow's edge), and how much worse (the ground's own marks)
Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_before : register(t1);
Texture2D<float> t_thing : register(t2);
Texture2D<float> t_was : register(t3);
Texture2D<float4> t_going : register(t4);
Texture2D<float4> t_near : register(t5);
Texture2D<float2> t_votes : register(t6);
RWTexture2D<float2> o_votes : register(u0);
groupshared float2 v[64];

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 tile : SV_GroupID, uint l : SV_GroupIndex)
{
    int2 p = min(id.xy * 2 + ((id.x + id.y) & 1), g_drawn - 1);
    float4 n = t_near.Load(int3(tile.xy, 0));
    float i = t_thing.Load(int3(p, 0));
    v[l] = 0;
    [branch] if (n.w > 0 && i > 0 && !lid(i) && abs(1 / n.w - 1 / i) < REACH) {
        float4 g = t_going.Load(int3(p, 0));
        float2 uv = middle(p, g_jitter);
        float3 q = through(g_to_was, uv, i, turned(n.xyz, g_to_was));
        float there = t_was.Load(int3(clamp(int2((q.xy + g_jitter_was) * g_drawn), 0, int2(g_drawn) - 1), 0));
        if (g.w > 0.9 && within(q) && there > 0 && !lid(there)) {
            float3 c = t_now.SampleLevel(s_linear, uv, 0).rgb, stays = t_before.SampleLevel(s_linear, uv + g.xy, 0).rgb,
                goes = t_before.SampleLevel(s_linear, q.xy, 0).rgb;
            // light has changed on ground that stands still: as it does where the mover's comes along, or in another way (edges
            // that do not lie quite where they did; of those one in three looks like the mover's)
            float bright = dot(log(c + 0.02), 1.0 / 3), came = abs(bright - dot(log(stays + 0.02), 1.0 / 3));
            v[l].x = came <= SHADE ? 0 : abs(bright - dot(log(goes + 0.02), 1.0 / 3)) < 0.5 * came ? 1 : -1;
            v[l].y = exp(bright);
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    float2 sum = 0;
    for (uint k = 0; k < 64; k++) sum += v[k];
    // (y: how bright the brighter of the ground is)
    float2 bright = 0;
    for (uint u = 0; u < 64; u++) if (v[u].y > 0 && v[u].y * 64 >= sum.y) bright += float2(v[u].y, 1);
    o_votes[tile.xy] = float2(sum.x + 0.6 * t_votes.Load(int3(tile.xy, 0)).x, bright.x / max(bright.y, 1));
}

#endif

#if PASS == 8

// near again, its w under 0 where no light goes with the mover. (WHOLE: w is how bright the lit ground round about is)
Texture2D<float4> t_near : register(t0);
Texture2D<float2> t_votes : register(t1);
#ifndef FAR
#define FAR 22          // tiles
#endif
#ifndef FAST
#define FAST 0.4        // metres from one real picture to the next
#endif
RWTexture2D<float4> o_cast : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, tiles = (g_drawn + 15) / 16u;
    if (any(p >= tiles)) return;
    float4 n = t_near.Load(int3(p, 0));
    float2 sum = 0;
    float2 bright = 0;
    [branch] if (n.w > 0) [loop] for (int y = -FAR; y <= FAR; y += 2) [loop] for (int x = -FAR; x <= FAR; x += 2) {
        int2 q = p + int2(x, y);
        // (the same tiles for all: or two beside each other say this and that by turns)
        q &= ~1;
        if (any(q < 0) || any(q >= tiles)) continue;
        // (a man beside a car has a shadow of his own)
        float4 o = t_near.Load(int3(q, 0));
        if (o.w <= 0 || length(o.xyz - n.xyz) > 0.1 + 0.1 * length(n.xyz)) continue;
        float2 v = t_votes.Load(int3(q, 0));
        sum.x += 4 * v.x;
        bright += v.y * v.y * v.y * v.y * float2(v.y, 1);
    }
    float lit = max(bright.x / max(bright.y, 1e-9), 0.01);
    // (at speed hardly any ground is seen twice: where little is said, light does. Round one who walks nearly all of it is)
    float least = length(n.xyz) > FAST ? -20 : 8;
    o_cast[p] = float4(n.xyz, n.w <= 0 ? 0 : sum.x > least ? lit : -lit);
}

#endif

#if PASS == 9

Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float4> t_going : register(t2);
Texture2D<float4> t_gone : register(t3);
Texture2D<float4> t_rim : register(t4);
RWTexture2D<uint> o_thrown : register(u0);
RWTexture2D<unorm float> o_stirs : register(u1);    // of each 8 x 8: 1 where something that moves by itself came to lie
// larger: how many times nearer it is there than where it is seen. What lies flat grows by the square of it from top to
// bottom
void put(float2 to, uint k, float larger, float4 apart, bool moves)
{
    // (A place that is no number, or is without end, is out of the picture: a whole number made of it would be any)
    float2 size = clamp(float2(larger, larger * larger), 1, 3), q = max(to * g_drawn - 0.5, -99);
    int2 lo = max(int2(ceil(q - max(size, apart.xy) * 0.5)), 0),
        hi = min(int2(ceil(q + max(size, apart.zw) * 0.5)) - 1, int2(g_drawn) - 1);
    [branch] if (moves && all(lo <= hi)) o_stirs[lo >> 3] = o_stirs[hi >> 3] = 1;   // (never larger than 4 x 4)
    for (int y = lo.y; y <= hi.y; y++) for (int x = lo.x; x <= hi.x; x++)
        InterlockedMax(o_thrown[int2(x, y)], k);
}

// (behind all else, the sky too: it fills a hole and hides nothing)
uint last(uint k)
{
    return k & 0x3FFFFF | 1 << 22;
}

// how far from this pixel those beside it come to lie, when they are of the same surface: to the left and up, to the right
// and down
float4 spread(Texture2D<float4> t, int2 p, float4 g, float share)
{
    float4 o = 1;
    static const int2 to[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
    [unroll] for (int k = 0; k < 4; k++) {
        int2 n = p + to[k];
        if (any(n < 0) || any(n >= int2(g_drawn))) continue;
        float4 h = t.Load(int3(n, 0));
        float2 by = to[k] + (h.xy - g.xy) * g_drawn * share;
        if (h.w >= 0 && h.z > 0 && abs(h.z - g.z) < 0.03 * g.z && all(abs(by) <= SPREAD))
            o = max(o, SIDED ? float4(-by, by) : abs(by).xyxy);
    }
    return o;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    if (any(p >= int2(g_drawn))) return;
    float i = t_thing.Load(int3(p, 0));
    float4 g = t_going.Load(int3(p, 0));
    float2 uv = middle(p, g_jitter), off = 0;
    float4 apart = 1;
    bool moves = i < 0;
    if (moves && SPREAD > 1) apart = spread(t_going, p, g, g_share);
    if (lid(i)) off = g_jitter;
    i = abs(i);
    float2 yields = 1 - YIELD * t_rim.Load(int3(p, 0)).zw;
    if (HALO && moves) yields.x = 1;
    float there = then(i, g.z, g_share);
    uint k = key(there * yields.x, 1, p);
    if (HALO && moves && f32tof16(i) & 1) k = last(k);
    if (g.w >= 0) put(uv + g.xy * gone(i, g.z, g_share) + off, k, there / i, apart, moves);
    g = t_gone.Load(int3(p, 0));
    if (g.w <= 0) return;
    i = t_was.Load(int3(p, 0));
    if (HALO && i < 0) yields.y = 1;
    uv = middle(p, g_jitter_was);
    apart = 1;
    moves = i < 0;
    if (moves && SPREAD > 1) apart = spread(t_gone, p, g, 1 - g_share);
    if (lid(i)) uv += g_jitter_was;
    there = then(g.z, abs(i), g_share);
    k = key(there * LESS * yields.y, 0, p);
    if (HALO && moves && f32tof16(i) & 1) k = last(k);
    put(uv + g.xy * (1 - gone(g.z, abs(i), g_share)), k, there / abs(i), apart, moves);
}

#endif

#if PASS == 10

// each place's surface: the way (now to was), 1/z (under 0: it moves by itself), and who shows it: 0..1 now does, and the
// older so much; -1..-2 the older does, and now so much; less by HOLE: neither does, and this is a guess
Texture2D<uint> t_thrown : register(t0);
Texture2D<float> t_thing : register(t1);
Texture2D<float> t_was : register(t2);
Texture2D<float4> t_going : register(t3);
Texture2D<float4> t_gone : register(t4);
Texture2D<float> t_stirs : register(t5);
RWTexture2D<float4> o_found : register(u0);
RWTexture2D<float2> o_off : register(u1);   // of a hole: what is read for it lies so far from it; of what moves by itself: x, gone()
static int2 end;
#define HOLE 8

struct Seen
{
    float2 way;
    float i;
    float open;
    float gone;     // how much of the way from now to was
    bool moves;
};

uint at(int2 p)
{
    return t_thrown.Load(int3(clamp(p, 0, end), 0));
}

int near(uint k)
{
    return k >> 22;
}

bool ends(uint k)
{
    uint n = k & 0x1FFFFF;
    int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
    return near(k) == 1023 && lid((k >> 21) & 1 ? t_thing.Load(from) : t_was.Load(from));
}

bool moving(uint k)
{
    uint n = k & 0x1FFFFF;
    int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
    return ((k >> 21) & 1 ? t_thing.Load(from) : t_was.Load(from)) < 0;
}

// (and is it a wire, or right beside one?)
bool wired(uint k)
{
    uint n = k & 0x1FFFFF;
    int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
    return k && by_wire((k >> 21) & 1 ? t_thing.Load(from) : t_was.Load(from));
}

// how much of a place something nearer than that hides
float covered(Texture2D<float> t, float2 at, float i)
{
    float2 g = at * g_drawn - 0.5;
    int2 b = floor(g);
    float2 f = g - b;
    return dot(abs(t.Gather(s_point, (b + 1.0) / g_drawn)) > i,
        float4((1 - f.x) * f.y, f.x * f.y, f.x * (1 - f.y), (1 - f.x) * (1 - f.y)));
}

static const int2 across[4] = { int2(1, 0), int2(0, 1), int2(1, 1), int2(1, -1) };
Seen seen(uint k, int2 p)
{
    uint n = k & 0x1FFFFF;
    int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
    bool of_now = (k >> 21) & 1;
    Seen v;
    float i = of_now ? t_thing.Load(from) : t_was.Load(from);
    float4 g = of_now ? t_going.Load(from) : t_gone.Load(from);
    // the way where this pixel really lies in that picture, between its pixels
    v.gone = of_now ? gone(abs(i), g.z, g_share) : gone(g.z, abs(i), g_share);
    float2 there = (p + 0.5) / g_drawn - g.xy * (of_now ? v.gone : 1 - v.gone) + (of_now ? g_jitter : g_jitter_was);
    float4 h = of_now ? t_going.SampleLevel(s_linear, there, 0) : t_gone.SampleLevel(s_linear, there, 0);
    if (abs(h.z - g.z) < 0.03 * g.z && all(abs(h.xy - g.xy) * g_drawn < 2)) g = float4(h.xyz, min(h.w, g.w + 0.5));
    v.way = of_now ? g.xy : -g.xy;
    v.moves = i < 0;
    v.i = marked(then(abs(i), g.z, of_now ? g_share : 1 - g_share), by_wire(i));
    v.open = of_now ? g.w : -1 - saturate(g.w * 2 - 1);
    return v;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    end = int2(g_drawn) - 1;
    if (any(p > end)) return;
    int d;
    // a crack: things of one distance on two opposite sides and something farther, or nothing, between them
    // (the sides are left, above, above left, below left of it, and across from them)
    float2 corner = p / float2(g_drawn), one = 1 / float2(g_drawn);
    uint4 q0 = t_thrown.Gather(s_point, corner), q1 = t_thrown.Gather(s_point, corner + float2(one.x, 0)),
        q2 = t_thrown.Gather(s_point, corner + float2(0, one.y)), q3 = t_thrown.Gather(s_point, corner + one);
    uint c = q0.y, front = 0;
    uint4 a = uint4(q0.x, q0.z, q0.w, q2.x), b = uint4(q1.y, q2.y, q3.y, q1.z), na = a >> 22, nb = b >> 22, over = near(c) + 4;
    uint4 both = a != 0 && b != 0 && abs(int4(na) - int4(nb)) < 6 && min(na, nb) > over ? max(a, b) : 0;
    front = max(max(both.x, both.y), max(both.z, both.w));
    // (what moves by itself is drawn larger where it comes nearer or turns to us)
    [branch] if (!front && t_stirs.SampleLevel(s_linear, (p + 0.5) / (8 * float2((g_drawn + 7) / 8u)), 0) > 0) {
        uint4 e = uint4(at(p - 2 * across[0]), at(p - 2 * across[1]), at(p - 2 * across[2]), at(p - 2 * across[3])),
            g = uint4(at(p + 2 * across[0]), at(p + 2 * across[1]), at(p + 2 * across[2]), at(p + 2 * across[3]));
        e = na <= over ? e : a;
        g = nb <= over ? g : b;
        na = e >> 22;
        nb = g >> 22;
        both = e != 0 && g != 0 && abs(int4(na) - int4(nb)) < 6 && min(na, nb) > over ? max(e, g) : 0;
        [branch] if (any(both)) [loop] for (d = 0; d < 4; d++)
            if (both[d] > front && moving(e[d]) && moving(g[d])) front = both[d];
    }
    // (between a fence's wires it is a gap where the picture that shows them shows a gap)
    [branch] if (front && MESH) {
        uint n = front & 0x1FFFFF;
        int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
        bool of_now = (front >> 21) & 1;
        float own = of_now ? t_thing.Load(from) : t_was.Load(from);
        float4 g = of_now ? t_going.Load(from) : t_gone.Load(from);
        float2 way = -g.xy * (of_now ? gone(abs(own), g.z, g_share) : 1 - gone(g.z, abs(own), g_share));
        int3 q = int3(clamp(int2(p + 0.5 + (way + (of_now ? g_jitter : g_jitter_was)) * g_drawn), 0, end), 0);
        float there = of_now ? t_thing.Load(q) : t_was.Load(q);
        // (then it may be one in what lies behind them)
        [branch] if (own > 0 && abs(there) < own * (1 - BEHIND)) {
            both = int4(both >> 22) < near(front) - 6 ? both : 0;
            front = max(max(both.x, both.y), max(both.z, both.w));
        }
    }
    if (front) c = front;
    [branch] if (c) {
        Seen v = seen(c, p);
        o_found[p] = float4(v.way, v.moves ? -v.i : v.i, v.open);
        if (v.moves) o_off[p] = v.gone;
        return;
    }
    // a hole: neither picture threw anything here. What lies on the eight sides of it
    uint k[8];
    int steps[8];
    for (d = 0; d < 8; d++) {
        k[d] = 0;
        steps[d] = 0;
    }
    [loop] for (d = 0; d < 8; d++) {
        int2 to = across[(uint)d >> 1] * (d & 1 ? -1 : 1);
        int far = 0;
        [loop] for (uint j = 0; j < 14; j++) {
            int before = far;
            far += 1 + (j >> 1) * (j >> 2);
            int2 q = p + to * far;
            if (any(q < 0) || any(q > end)) break;
            uint n = at(q);
            if (!n) continue;
            if (ends(n)) break;
            [loop] while (far - before > 1) {
                int half_way = (far + before) >> 1;
                uint o = at(p + to * half_way);
                if (o) {
                    n = o;
                    far = half_way;
                } else before = half_way;
            }
            k[d] = n;
            steps[d] = far;
            break;
        }
    }
    // one surface drawn larger than it was has gaps: what is between its pixels is between their ways
    int best = 7, pair = -1;
    for (d = 0; d < 4; d++) {
        uint a = k[2 * d], b = k[2 * d + 1];
        if (a && b && abs(near(a) - near(b)) < 10 && steps[2 * d] + steps[2 * d + 1] < best) {
            best = steps[2 * d] + steps[2 * d + 1];
            pair = d;
        }
    }
    [branch] if (pair >= 0) {
        Seen a = seen(k[2 * pair], p + across[pair] * steps[2 * pair]),
            b = seen(k[2 * pair + 1], p - across[pair] * steps[2 * pair + 1]);
        float t = steps[2 * pair] / (float)best;
        // (what a wire hides in both pictures is no such gap)
        bool known = true;
        [branch] if (GAP && !a.moves && !b.moves && (by_wire(a.i) || by_wire(b.i))) {
            float2 uv = (p + 0.5) / g_drawn, way = lerp(a.way, b.way, t);
            float i = lerp(a.i, b.i, t) * (1 + BEHIND), went = lerp(a.gone, b.gone, t);
            bool now_has = covered(t_thing, uv - way * went + g_jitter, i) < 0.5,
                was_has = covered(t_was, uv + way * (1 - went) + g_jitter_was, i) < 0.5;
            known = now_has || was_has;
            if (now_has != was_has) {
                o_found[p] = float4(way, marked(lerp(a.i, b.i, t), false), now_has ? 0 : -1);
                return;
            }
        }
        if (a.moves == b.moves && known) {
            o_found[p] = float4(lerp(a.way, b.way, t), marked(lerp(a.i, b.i, t) * (a.moves ? -1 : 1), false), (a.open < 0) == (b.open < 0)
                ? lerp(a.open, b.open, t) : t < 0.5 ? a.open : b.open);
            if (a.moves) o_off[p] = lerp(a.gone, b.gone, t);
            return;
        }
    }
    // (which of them move by themselves)
    uint moves = 0;
    int nearest = 0;
    [loop] for (d = 0; d < 8; d++) if (k[d]) {
        if (moving(k[d])) moves |= 1u << d;
        else nearest = max(nearest, near(k[d]));
    }
    // what ends at it goes on in it, mirrored: the closest, but not what moves by itself and not the nearest: one of them
    // made it
    float cost = 1e9;
    int take = -1;
    [loop] for (d = 0; d < 8; d++) if (k[d]) {
        float s = steps[d] * (d < 4 ? 1 : 1.414) + (moves >> d & 1 ? 2000 : near(k[d]) > nearest - 12 ? 1000 : 0);
        if (s < cost) {
            cost = s;
            take = d;
        }
    }
    if (take < 0) {
        o_found[p] = 0;
        o_off[p] = 0;
        return;
    }
    int2 to = across[(uint)take >> 1] * (take & 1 ? -1 : 1), edge = p + to * steps[take], m = edge + to * steps[take];
    uint n = all(m >= 0) && all(m <= end) ? at(m) : 0;
    if (!n || ends(n) || abs(near(n) - near(k[take])) >= 24) {
        m = edge;
        n = k[take];
    }
    if (moving(n) != (moves >> take & 1)) {
        n = k[take];
        m = edge;
    }
    Seen w = seen(n, m);
    bool narrow = GAP && cost < GAP + 0.5 && (wired(k[take]) || wired(k[take ^ 1]));
    o_found[p] = float4(w.way, w.i, w.open - (narrow ? 3 * HOLE : cost < 1000 && steps[take] < 9 ? HOLE : 2 * HOLE));
    o_off[p] = -float2(m - p) / g_drawn;
}

#endif

#if PASS == 11

#ifndef AROUND
#define AROUND 14.0     // drawn pixels
#endif
#define HOLE 8
// Where each place is read in both pictures (from this place), its 1/z and how much of the older picture it is. Light does
// not lie on its surface the way the surface goes: the shadow of what moves goes with it over the ground, the shadow of
// what stands stays while a thing goes under it. Of two pictures of one place one can be lit and one not; which of them is
// right now is seen where that light lay in both. A place that one picture alone shows in another light, or that neither
// shows, is taken from beside the mover, where it is now
Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_before : register(t1);
Texture2D<float4> t_found : register(t2);
Texture2D<float2> t_off : register(t3);
Texture2D<float> t_thing : register(t4);
Texture2D<float> t_was : register(t5);
Texture2D<float4> t_cast : register(t6);
Texture2D<float4> t_rim : register(t7);
RWTexture2D<float4> o_from : register(u0);
RWTexture2D<float2> o_side : register(u1);
// of each 4 x 4: 1 where what lies between two of its pixels, or behind its last ones, is no even piece: two places beside
// each other are not read beside each other, one is a guess, or is read elsewhere than its surface says
RWTexture2D<unorm float> o_rough : register(u2);
groupshared float2 rows;    // of a scene's bars in now and in was

// gone() of what stands still and is at uv in the made picture, 1 / metres i there. (The camera's matrix on the way: the same
// share of it. What it is of now is what is asked, by what the matrix says of was)
float gone_there(float2 uv, float i)
{
    float4x4 m = g_to_was;
    float3 a = g_share * m[0].xyz + float3(1 - g_share, 0, 0), b = g_share * m[1].xyz + float3(0, 1 - g_share, 0),
        c = g_share * m[2].xyz + float3(0, 0, 1 - g_share), k = float3(m[0].z, m[1].z, m[2].z), bc = cross(b, c),
        y = (k.x * bc + k.y * cross(c, a) + k.z * cross(a, b)) / dot(a, bc);
    return saturate(g_share * (dot(y, float3(uv, 1)) + i * (m[3].z - g_share * dot(m[3].xyz, y))));
}

float3 dull(Texture2D<float4> t, float2 uv)
{
    return t.SampleLevel(s_linear, uv, 0).rgb;
}

// the darkest and the brightest a little round about
void range(Texture2D<float4> t, float2 uv, out float3 least, out float3 most)
{
    float2 e = AROUND / g_drawn;
    least = most = dull(t, uv);
    static const float2 to[6] = { float2(1, 0), float2(0.5, 0.87), float2(-0.5, 0.87), float2(-1, 0), float2(-0.5, -0.87),
        float2(0.5, -0.87) };
    [unroll] for (int k = 0; k < 6; k++) {
        float3 c = t.SampleLevel(s_linear, uv + e * to[k], 0).rgb;
        least = min(least, c);
        most = max(most, c);
    }
}

float thing_at(Texture2D<float> t, float2 uv, float2 jitter)
{
    float i = all(uv == saturate(uv)) ? t.Load(int3(clamp(int2((uv + jitter) * g_drawn), 0, int2(g_drawn) - 1), 0)) : 0;
    return lid(i) ? 0 : i;
}

float lighter(float3 c, float3 than)
{
    return dot(log((c + 0.02) / (than + 0.02)), 1.0 / 3);
}

bool like(float i, float j, float by)
{
    return i * j > 0 && abs(i - j) < by * abs(j);
}

// how many rows a scene's bar takes, above and below alike
float bar(Texture2D<float> t)
{
    int x = g_drawn.x / 2, least = 1, most = g_drawn.y / 3;
    if (!lid(t.Load(int3(x, 0, 0)))) return 0;
    [loop] while (least < most) {
        int rows = (least + most + 1) / 2;
        if (lid(t.Load(int3(x, rows - 1, 0)))) least = rows;
        else most = rows - 1;
    }
    return least;
}

// What would be read in a scene's bar, or out of the picture behind it, is read right beside the bar; and close to it a
// picture says less, as at its edge
void ashore(float rows, float2 uv, inout float2 to, inout float open)
{
    float y = (uv.y + to.y) * g_drawn.y, least = rows + 1, most = g_drawn.y - rows - 1;
    open *= saturate((min(y, g_drawn.y - y) - least) / 6);
    to.y = clamp(y, least, most) / g_drawn.y - uv.y;
}

#define DEEP 0.4        // so much darker (e to this) than the lit ground round about is what lies in the shade
#ifndef ALIKE
#define ALIKE 0.2        // two pictures of the same light differ by no more
#endif
#define EDGED 1.17      // so much stronger than a shadow has to be is the edge of one, across a few pixels
bool inside(float2 at)
{
    return all(abs(at - 0.5) < 0.5 - 1.5 / g_drawn);
}

float bright(float3 c)
{
    return dot(log(c + 0.02), 1.0 / 3);
}

// how much darker (e to this) the second is, as a shadow makes it: all its colours alike. Paint does not
float darker(float3 lit, float3 c)
{
    float3 l = log((lit + 0.02) / (c + 0.02));
    float m = dot(l, 1.0 / 3);
    l = abs(l - m);
    return m - 0.7 * max(l.x, max(l.y, l.z));
}

// The mean of a picture round a place (some 5 drawn pixels across: the road's grain is not in it), and the least and the most
// of it
float3 round_about(Texture2D<float4> t, float2 uv, inout float3 least, inout float3 most)
{
    float2 e = 1.7 / g_drawn;
    float3 a = dull(t, uv + e), b = dull(t, uv - e), c = dull(t, uv + float2(e.x, -e.y)), d = dull(t, uv + float2(-e.x, e.y));
    least = min(least, min(min(a, b), min(c, d)));
    most = max(most, max(max(a, b), max(c, d)));
    return (a + b + c + d) / 4;
}

// The ground beside what moves. Two things lie there: the ground, which goes as the camera does, and the light on it, which
// goes with the mover. At speed the ground there was under the mover a frame ago and is out of the picture now, so what
// neither picture shows, and what they show in another light than it has here, is taken as a piece that travels with the mover:
// out of one picture alone, as sharp as it is there. Everything else is the ground itself.
// a, b, t: in, the ground by itself; out, what is painted. hole: in, neither shows it; out, it is a guess
void beside_it(float2 uv, float i_here, float3 by, float3 back, float2 opened, inout bool hole, bool told, float sun,
    inout float2 a, inout float2 b, inout float t)
{
    // where the light that lies here now lay in both pictures
    float3 q = through(g_to_was, uv, i_here, by);
    // (as far as the ground is here, and nearer or farther by what the mover came or went)
    float i = 1 / max(1 / i_here - g_share * (q.z - 1 / i_here), 0.3), j_now = 0;
    float2 x = uv;
    bool on_now = false;
    [unroll] for (int k = 0; k < 3; k++) {
        q = through(g_to_was, x, i, by);
        // (so much of a step in now is one here)
        float j = 1 / max(q.z, 1e-3), went = gone(i, j, g_share);
        x -= (lerp(x, q.xy, went) - uv) / (1 - went + went / max(q.z * i, 0.1));
        j_now = thing_at(t_thing, x, g_jitter);
        on_now = j_now > 0;
        if (k < 2) i = on_now ? j_now : clamp(i + i_here - then(i, j, g_share), 0.01, 3);
    }
    // (what lies between two rows of the ground, one seen in each picture, may lie under the mover in both)
    float i_now = thing_at(t_thing, uv + a, g_jitter), i_was = thing_at(t_was, uv + b, g_jitter_was);
    if (!hole && told) {
        opened *= float2(i_now > 0, i_was > 0);
        hole = max(opened.x, opened.y) < 0.05;
    }
    // (it is the ground, not a coat or a wall behind it: there it is as far as the ground is here)
    if (on_now) i = j_now;
    q = through(g_to_was, x, i, by);
    float j = 1 / max(q.z, 1e-3), level = then(i, j, g_share), j_was = thing_at(t_was, q.xy, g_jitter_was);
    bool other = !hole && abs(level / i_here - 1) > PLANE;
    // (and it lies here: what comes at 60 metres a second may have been looked for past the picture's edge)
    other = other || any(abs(lerp(x, q.xy, gone(i, j, g_share)) - uv) * g_drawn > 4);
    // (and inside of the picture)
    on_now = on_now && !other && inside(x);
    bool off_was = j_was > 0 && abs(j_was * q.z - 1) > PLANE, on_was = j_was > 0 && !off_was && !other && inside(q.xy);
    float2 a2 = x - uv, b2 = q.xy - uv;
    // right beside the mover it lay under it in both: the nearest ground that does not
    [branch] if (!on_now && !on_was && !other) {
        static const float2 to[8] = { float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1), float2(0.7, 0.7),
            float2(-0.7, 0.7), float2(-0.7, -0.7), float2(0.7, -0.7) };
        [loop] for (int k = 0; k < 24; k++) {
            float2 e = to[k & 7] * (3 << (k >> 3)) / g_drawn;
            on_now = inside(x + e) && like(thing_at(t_thing, x + e, g_jitter), i, 0.5);
            on_was = inside(q.xy + e) && like(thing_at(t_was, q.xy + e, g_jitter_was), 1 / max(q.z, 1e-3), 0.5);
            if (on_now || on_was) {
                a2 += e;
                b2 += e;
                break;
            }
        }
    }
    if (!on_now && !on_was) return;
    float t2 = on_now && (g_share <= 0.5 || !on_was) ? 0 : 1;
    [branch] if (hole) {
        // (a wall behind it that does not lie along its way would be read elsewhere: that stays a guess)
        hole = off_was;
        a = a2;
        b = b2;
        t = t2;
        return;
    }
    // (what one picture alone shows goes with the mover only where the ground round about says that light does)
    bool both = min(opened.x, opened.y) > 0.5;
    if ((g_flags & 8) || !told && !(on_now && on_was)) return;
    // (both have it and have it alike, nearly everywhere: it is as it is)
    float2 e = 1.7 / g_drawn;
    [branch] if (both) if (abs(lighter(dull(t_now, uv + a + e) + dull(t_now, uv + a - e), dull(t_before, uv + b + e)
        + dull(t_before, uv + b - e))) < 0.1) return;
    float3 n_least = 9, n_most = 0, w_least = 9, w_most = 0, n2_least = 9, n2_most = 0, w2_least = 9, w2_most = 0;
    float3 n1 = round_about(t_now, uv + a, n_least, n_most), w1 = round_about(t_before, uv + b, w_least, w_most),
        n2 = 0, w2 = 0;
    // (a mark, or the edge of a thing)
    if (both && max(darker(n1, w1), darker(w1, n1)) < 0.15) return;
    [branch] if (on_now) n2 = round_about(t_now, uv + a2, n2_least, n2_most);
    [branch] if (on_was) w2 = round_about(t_before, uv + b2, w2_least, w2_most);
    // (or where both have the same light beside the mover)
    if (!told && !both && abs(lighter(n2, w2)) > ALIKE) return;
    // (its edge comes with it, both sides of it)
    n2_least = min(n2, n2_least * EDGED);
    w2_least = min(w2, w2_least * EDGED);
    n2_most = max(n2, n2_most / EDGED);
    w2_most = max(w2, w2_most / EDGED);
    if (!on_now) {
        n2 = w2;
        n2_least = w2_least;
        n2_most = w2_most;
    }
    if (!on_was) {
        w2 = n2;
        w2_least = n2_least;
        w2_most = n2_most;
    }
    // light that came or went between the two: the one that has it as it is here
    if (both) {
        float as_now = abs(lighter(n1, n2)) + abs(lighter(n1, w2)), as_was = abs(lighter(w1, n2)) + abs(lighter(w1, w2)),
            change = abs(lighter(n1, w1));
        // (it is as neither has it: another light did that, one that does not go with this mover)
        if (min(as_now, as_was) > 1.2 * change) return;
        t = lerp(t, saturate(0.5 + 2 * (as_now - as_was)), smoothstep(0.15, 0.3, change));
    }
    bool of_now = both ? t < 0.5 : opened.x > opened.y;
    float3 least = of_now ? n_least : w_least, most = of_now ? n_most : w_most;
    float3 own = of_now ? n1 : w1, guide = abs(lighter(n2, own)) < abs(lighter(w2, own)) ? n2 : w2;
    // (in the shade it is under the mover here and in the open there: no two places are as dark)
    bool dim = sun - bright(guide) > DEEP && max(darker(guide, own), darker(own, guide)) > 0.08;
    // (light that was on this ground in one of them, where the other is not as dark as it has to be)
    bool gone = both && min(abs(lighter(own, n2)), abs(lighter(own, w2))) > 0.15;
    if (!gone && !dim && max(min(darker(most, n2_least), darker(most, w2_least)), min(darker(n2_most, least),
        darker(w2_most, least))) < SHADE) return;
    // its marks are its own: only as light or as dark as the other picture has it in the same place beside the mover
    float3 r = of_now ? through(g_to_was, uv + a, i_now, by) : through(g_to_now, uv + b, i_was, -back), lo, hi;
    float o;
    if (of_now) {
        o = thing_at(t_was, r.xy, g_jitter_was);
        range(t_before, r.xy, lo, hi);
    } else {
        o = thing_at(t_thing, r.xy, g_jitter);
        range(t_now, r.xy, lo, hi);
    }
    if (o > 0 && r.z > 0 && inside(r.xy)) {
        least = clamp(least, lo, hi);
        most = clamp(most, lo, hi);
    }
    if (gone) most = max(most, max(n1, w1));
    // (and a mark that lay here in one of them is none of the light: of the two what changes less)
    bool shade = min(darker(most, n2_least), darker(most, w2_least)) > SHADE,
        lit = min(darker(n2_most, least), darker(w2_most, least)) > SHADE && sun - bright(least) > DEEP;
    shade = shade || dim;
    if (shade || lit) {
        a = a2;
        b = b2;
        t = t2;
    }
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint l : SV_GroupIndex)
{
    if (l == 0) rows = float2(bar(t_thing), bar(t_was));
    GroupMemoryBarrierWithGroupSync();
    int2 p = id.xy;
    if (any(p >= int2(g_drawn))) return;
    float4 f = t_found.Load(int3(p, 0));
    float2 uv = (p + 0.5) / g_drawn, off = 0;
    bool hole = f.w < -3, narrow = f.w < -2 * HOLE - 3, large = !narrow && f.w < -HOLE - 3, moves = f.z < 0;
    [branch] if (hole) {
        f.w += narrow ? 3 * HOLE : large ? 2 * HOLE : HOLE;
        off = t_off.Load(int3(p, 0));
    }
    float went = g_share;
    [branch] if (!(g_flags & ON_THE_SCREEN) && !lid(abs(f.z))) went = !moves ? gone_there(uv - off, f.z) : hole ? g_share : t_off.Load(int3(p, 0)).x;
    float2 a = -f.xy * went - off, b = f.xy * (1 - went) - off;
    float now_open = f.w >= 0 ? 1 : -1 - f.w, was_open = f.w >= 0 ? f.w : 1;
    float2 rim = 1.5 / g_drawn;
    now_open *= all(uv + a > rim) && all(uv + a < 1 - rim);
    was_open *= all(uv + b > rim) && all(uv + b < 1 - rim);
    bool bars = !lid(f.z) && any(rows > 0);
    [branch] if (bars) {
        ashore(rows.x, uv, a, now_open);
        ashore(rows.y, uv, b, was_open);
    }
    float4 straight = float4(a, b);
    if (now_open + was_open < 0.05 && !hole) hole = large = true;
    float2 beside = float2(t_rim.SampleLevel(s_linear, uv + a + g_jitter, 0).x,
        t_rim.SampleLevel(s_linear, uv + b + g_jitter_was, 0).y);
#if THIN
    [branch] if (any(beside > 0.01)) {
        int3 now_at = int3(clamp(int2((uv + a + g_jitter) * g_drawn), 0, int2(g_drawn) - 1), 0),
            was_at = int3(clamp(int2((uv + b + g_jitter_was) * g_drawn), 0, int2(g_drawn) - 1), 0);
        if (by_wire(t_thing.Load(now_at))) beside.x = max(beside.x, t_rim.Load(now_at).x);
        if (by_wire(t_was.Load(was_at))) beside.y = max(beside.y, t_rim.Load(was_at).y);
    }
#endif
    float2 says = float2(1 - g_share, g_share) * float2(now_open, was_open)
        * (1 - DIRTY * saturate(2 * beside - 0.3));
    float t = says.x + says.y > 1e-4 ? says.y / (says.x + says.y) : g_share;
#if ALONE
    // (light and shade change how bright it is, not its hue)
    [branch] if (moves && !hole && min(now_open, was_open) > 0) {
        float3 d = log((dull(t_now, uv + a) + 0.05) / (dull(t_before, uv + b) + 0.05));
        t = lerp(t, f.w >= 0 ? 0 : 1, smoothstep(0.25, 0.4, max(d.x, max(d.y, d.z)) - min(d.x, min(d.y, d.z))));
    }
#endif
    float3 by = 0, back = 0;
    float lit = 0;
    bool more = f.z != 0 && !lid(f.z) && (!hole || large), told = true;
    if (!moves) {
        float4 n = t_cast.Load(int3(p / 16u, 0));
        told = n.w > 0;
        more = f.z != 0 && !lid(f.z) && n.w != 0;   // (a small hole too)
        lit = log(max(abs(n.w), 0.01));
        if (more) {
            back = n.xyz;
            by = turned(back, g_to_was);
        }
    }
    [branch] if (more && !moves && (told || !hole || large))
        beside_it(uv, f.z, by, back, float2(now_open, was_open), hole, told, lit, a, b, t);
    more = more && moves && hole;
    [branch] if (more) {
        // where the light that lies here now lay in both pictures
        float i = abs(f.z), seen_now = 0;
        float2 at = uv, x, way;
        x = at;
        float3 q;
        bool on_now = false;
        [unroll] for (int k = 0; k < 3; k++) {
            q = through(g_to_was, x, i, by);
            way = q.xy - x;
            x = at - way * gone(i, 1 / max(q.z, 1e-3), g_share);
            float j = thing_at(t_thing, x, g_jitter);
            on_now = moves ? j < 0 : j > 0;
            if (on_now) i = abs(j);
        }
        q = through(g_to_was, x, i, by);
        on_now = on_now && abs(i - abs(f.z)) < 0.5 * abs(f.z);
        bool on_was = like(thing_at(t_was, q.xy, g_jitter_was), (moves ? -1 : 1) / max(q.z, 1e-3), 0.15);
        float2 a2 = x - uv, b2 = q.xy - uv;
        float t2 = on_now && on_was ? g_share : on_now ? 0 : 1;
        // right beside the mover it lay under it in both: the nearest ground that does not
        [branch] if (!moves && !on_now && !on_was) {
            static const float2 to[8] = { float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1), float2(0.7, 0.7),
                float2(-0.7, 0.7), float2(-0.7, -0.7), float2(0.7, -0.7) };
            [loop] for (int k = 0; k < 24; k++) {
                float2 e = to[k & 7] * (3 << (k >> 3)) / g_drawn;
                on_now = like(thing_at(t_thing, x + e, g_jitter), abs(f.z), 0.5);
                on_was = like(thing_at(t_was, q.xy + e, g_jitter_was), 1 / max(q.z, 1e-3), 0.5);
                if (on_now || on_was) {
                    a2 += e;
                    b2 += e;
                    t2 = on_now && on_was ? g_share : on_now ? 0 : 1;
                    break;
                }
            }
        }
        [branch] if (hole) {
            if ((on_now || on_was) && BESIDE) {
                a = a2;
                b = b2;
                t = t2;
            }
        }
    }
    [branch] if (bars) {
        float of_no_use = 0;
        ashore(rows.x, uv, a, of_no_use);
        ashore(rows.y, uv, b, of_no_use);
    }
    // (Where nothing was found, or no number: the newer picture as it is.)
    if (!sound(float4(a, b), 64) || !sound(float4(t, 0, 0, 0), 1.5)) {
        a = b = 0;
        t = 0;
        hole = false;
    }
    o_from[p] = float4(a, b);
    o_side[p] = float2(abs(f.z), t + (hole && !narrow ? GUESS : 0));
    // (the four of which this is the first, and those of which it is another)
    float2 corner = (p + 1.0) / g_drawn;
    float4 x = t_found.GatherRed(s_point, corner), y = t_found.GatherGreen(s_point, corner);
    float2 far = max(went, 1 - went) * g_drawn * float2(max(max(abs(x.x - f.x), abs(x.y - f.x)), abs(x.z - f.x)),
        max(max(abs(y.x - f.y), abs(y.y - f.y)), abs(y.z - f.y)));
    if (!all(far < 1)) o_rough[p >> 0] = 1;
    [branch] if (hole || !all(abs(float4(a, b) - straight) * g_drawn.xyxy < 0.02)) {
        int2 before = max(p - 1, 0);
        o_rough[p >> 0] = 1;
        o_rough[before >> 0] = 1;
        o_rough[int2(before.x, p.y) >> 0] = 1;
        o_rough[int2(p.x, before.y) >> 0] = 1;
    }
}

#endif

#if PASS == 12

Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_before : register(t1);
Texture2D<float4> t_from : register(t2);
Texture2D<float2> t_side : register(t3);
Texture2D<float> t_rough : register(t4);
RWTexture2D<float4> o_made : register(u0);
// where neither picture shows the place, what is shown is a guess: a soft one, its lines would lead nowhere
float3 soft(Texture2D<float4> t, float2 uv)
{
    float2 e = SOFT / g_shown;
    float3 c = t.SampleLevel(s_linear, uv, 0).rgb;
    static const float2 to[6] = { float2(1, 0.2), float2(0.33, 0.97), float2(-0.67, 0.77), float2(-1, -0.2),
        float2(-0.33, -0.97), float2(0.67, -0.77) };
    [loop] for (int k = 0; k < 6; k++) c += t.SampleLevel(s_linear, uv + e * to[k], 0).rgb;
    return c / 7;
}

// a fine read: the finer, the more the other picture counts, which is read plainly beside this one
#ifndef CUBIC
#define CUBIC 0.9
#endif
#ifndef GAIN
#define GAIN 0.5
#endif

float3 sharp(Texture2D<float4> t, float2 uv, float other)
{
    float k = -CUBIC * (1 + GAIN * other / (1 - other));
    float2 s = g_shown, p = uv * s, c = floor(p - 0.5) + 0.5, f = p - c, g = 1 - f;
    float2 w0 = k * f * g * g, w3 = k * g * f * f, w2 = f * (f * (3 + 2 * k - (2 + k) * f) - k), w = 1 - w0 - w3;
    float2 a = (c - 1) / s, b = (c + w2 / w) / s, d = (c + 2) / s;
    float3 v = t.SampleLevel(s_linear, b, 0).rgb * (w.x * w.y) + t.SampleLevel(s_linear, float2(a.x, b.y), 0).rgb
        * (w0.x * w.y) + t.SampleLevel(s_linear, float2(d.x, b.y), 0).rgb * (w3.x * w.y) +
        t.SampleLevel(s_linear, float2(b.x, a.y), 0).rgb * (w.x * w0.y) + t.SampleLevel(s_linear, float2(b.x, d.y), 0).rgb
        * (w.x * w3.y);
    return max(v / (w.x * w.y + (w0.x + w3.x) * w.y + w.x * (w0.y + w3.y)), 0);
}

float inside(float2 uv)
{
    float2 e = min(uv, 1 - uv) * g_shown;
    return saturate(min(e.x, e.y) / 12 + 0.02) * all(e > 0);
}

// a place read in both pictures: finely in the one that counts more, plainly in the other. apart: how much they differ
float3 paint(float2 uv, float4 from, float t, bool guess, out float apart)
{
    apart = 0;
    float2 a = uv + from.xy, b = uv + from.zw;
    float wa = (1 - t) * inside(a), wb = t * inside(b);
    if (wa + wb > 1e-4) t = wb / (wa + wb);
    [branch] if (guess) return lerp(soft(t_now, a), soft(t_before, b), t);
    // (what stands still in the picture is read as it is)
    [branch] if (all(abs(from) * g_shown.xyxy < 0.02)) {
        int3 p = int3(uv * g_shown, 0);
        return lerp(t_now.Load(p).rgb, t_before.Load(p).rgb, t);
    }
    float3 c;
    [branch] if (t < 0.5) {
        c = sharp(t_now, a, t);
        [branch] if (t > 0.005) {
            float3 other = t_before.SampleLevel(s_linear, b, 0).rgb;
            apart = dot(abs(other - c), 1.0 / 3);
            c = lerp(c, other, t);
        }
    } else {
        c = sharp(t_before, b, 1 - t);
        [branch] if (t < 0.995) {
            float3 other = t_now.SampleLevel(s_linear, a, 0).rgb;
            apart = dot(abs(other - c), 1.0 / 3);
            c = lerp(other, c, t);
        }
    }
    return c;
}

// what is painted of one surface: where it is read, how much of the older picture, and as a guess
struct Layer {
    float4 from;
    float t, part;
    bool guess, wire;
};

// of the four around a place those of one surface: each by its share, places are mixed only where they are neighbours too:
// between two that are not lies something else
Layer layer(int2 c, float4 of)
{
    static const int2 to[4] = { int2(0, 1), int2(1, 1), int2(1, 0), int2(0, 0) };
    float most = max(max(of.x, of.y), max(of.z, of.w)), sum = 0;
    int first = of.w == most ? 3 : of.z == most ? 2 : of.x == most ? 0 : 1;
    int2 end = int2(g_drawn) - 1;
    float4 at = t_from.Load(int3(clamp(c + to[first], 0, end), 0));
    float2 side = t_side.Load(int3(clamp(c + to[first], 0, end), 0));
    float kind = side.y;
    Layer a;
    a.guess = kind > GUESS - 0.5;
    a.wire = by_wire(side.x);
    a.part = dot(of, 1);
    a.from = 0;
    a.t = 0;
    [loop] for (int k = 0; k < 4; k++) {
        int3 q = int3(clamp(c + to[k], 0, end), 0);
        float4 v = t_from.Load(q);
        [branch] if (of[k] > 0 && all(abs(v - at) * g_drawn.xyxy < NEIGHBOURS)) {
            float u = t_side.Load(q).y;
            a.from += of[k] * v;
            a.t += of[k] * (u > GUESS - 0.5 ? u - GUESS : u);
            sum += of[k];
        }
    }
    a.from /= sum;
    a.t /= sum;
    return a;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    if (any(p >= int2(g_shown))) return;
    float2 uv = (p + 0.5) / g_shown, g = uv * g_drawn - 0.5;
    int2 c = floor(g);
    Layer front;
    float4 behind = 0;
    [branch] if (all(c >= 0) && t_rough.Load(int3(c >> 0, 0)) < 0.5) {
        front.from = t_from.SampleLevel(s_linear, uv, 0);
        front.t = t_side.SampleLevel(s_linear, uv, 0).y;
        front.part = 1;
        front.guess = front.wire = false;
    } else {
        // the four around it, of one surface or two: each surface is painted whole, the nearer over the farther by as much
        // as it covers
        float2 f = g - c;
        float4 far = t_side.GatherRed(s_point, (c + 1.0) / g_drawn),
            w = float4((1 - f.x) * f.y, f.x * f.y, f.x * (1 - f.y), (1 - f.x) * (1 - f.y)), there = w > 0.001 ? far : 0;
        float edge = max(max(there.x, there.y), max(there.z, there.w)) * (1 - APART);
        behind = far >= edge ? 0 : w;
        front = layer(c, w - behind);
    }
    float apart, none;
    float3 made = paint(uv, front.from, front.t, front.guess, apart);
    float whole = 0;
    [branch] if (any(behind > 0.002)) {
        Layer back = layer(c, behind);
        if (MATTE && front.wire) front.part *= 1 - 0.95 * smoothstep(0.03, 0.12, apart);
        made *= front.part;
        made += back.part * paint(uv, back.from, back.t, back.guess, none);
        whole = front.part + back.part;
    } else {
        made *= front.part;
        whole = front.part;
    }
    made /= max(whole, 1e-4);
    // (Nothing was painted, or no number: the newer picture as it is.)
    [branch] if (whole < 0.01 || !sound(float4(made, whole), 1e4)) made = t_now.SampleLevel(s_linear, uv, 0).rgb;
    o_made[p] = float4(saturate(made), 1);
}

#endif
