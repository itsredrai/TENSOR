// TENSOR: a picture part of the way between two of the title's, made of both, of its motion vectors, of its depth and of the way
// its camera went (lightfg.rs). The bench tries the same programs outside of the game on recorded frames, so nothing here knows
// of the layer.
//
// A picture part of the way between two of the title's: every surface is thrown to its place then, the nearest wins, and
// each place is painted from both pictures.
//
// The newer picture is "now", the older one "was". A thing at uv p in now was at p + way in was; in the picture made it is at
// p + way * g_share (1/2 half way; 2/3 and 1/3 where two are made; that of the picture a pass is at). The pictures are not
// shifted by the title's jitter, its depth and vectors are: the scene at uv p is texel (p + jitter) * size of those. The title's
// textures may be larger than the part it draws: they are read by pixel, never by uv, and by the first pass alone. Colours are
// mixed as they are shown (sRGB numbers), not as light.
//
// One compute program for each pass: entry "main", PASS defined as its number, groups of 8 x 8. The textures between them, and
// the passes in their order with what each reads (t0, t1, ...) and writes (u0, u1, ...); lightfg.rs has the same table, and a
// test holds the two together.
//   sizes: drawn, that of the grid the passes work on; shown, the picture's; /N, a part of each side, rounded up; drawn*, the grid for
//         each of the pictures, the groups of one piece of it beside each other; @NAME+N, as many groups as that buffer says from its
//         number N on
//   tex   name, format, size; keep: two that take turns, "name.was" is the frame before's; clear: 0 before it is written; each: a
//         layer for every picture made at once
//   buf   whole numbers, likewise
//         (Three hold one thing after the other: side has the title's movement in its first layer, and thrown what came back from the
//         older frame, until the pictures are made; cells has the pixels that move by themselves, then those a program leaves to one
//         that takes longer, then the squares of 8 x 8 with pieces that are not even.)
//   pass  number, when, size : reads : writes. first: once for each frame of the title's, with or without an older one; pair: once
//         between two of them; all: once for all pictures made
//   depth and vectors are the title's of now; now and was the two pictures; made* the ones to write (alpha 1)
//@ tex thing  r16f    drawn    keep
//@ tex mover  rgba16f drawn/16 keep
//@ tex spot   rgba16f drawn/16
//@ tex near   rgba16f drawn/16
//@ tex votes  rg16f   drawn/16 keep
//@ tex cast   rgba16f drawn/16
//@ tex went   rgba16f drawn/16
//@ tex since  rgba16f drawn/16
//@ tex going  rgba16f drawn
//@ tex gone   rgba16f drawn
//@ tex rim    rg8     drawn    keep
//@ tex dull   rgba16f drawn/2  keep
//@ tex thrown r32u    drawn    clear each
//@ tex stirs  r8      drawn/8 clear each
//@ tex bars   rg16f   drawn/4096
//@ buf movers 4        clear
//@ buf todo   12       clear
//@ buf cells  drawn    each
//@ tex from   rgba16f drawn each
//@ tex side   rg16f   drawn each
//@ tex look   r16u    drawn
//@ tex odd    r32u    drawn/8  clear
//@ pass 0  first drawn    : depth vectors                                            : thing side
//@ pass 1  first drawn/2  : thing thing.was side now                                 : mover spot dull
//@ pass 2  first drawn    : thing                                                    : rim
//@ pass 3  pair  drawn/2  : mover spot                                               : near
//@ pass 4  pair  drawn    : thing thing.was side mover                               : thrown
//@ pass 5  pair  drawn/2  : thing thing.was side thrown                              : went
//@ pass 6  pair  drawn/2  : went mover.was                                           : since
//@ pass 7  pair  drawn    : thing thing.was                                          : going gone cells movers
//@ pass 8  pair  @movers  : thing thing.was side mover mover.was thrown since cells movers : going gone
//@ pass 9  pair  drawn/2  : now was thing thing.was going near votes.was             : votes
//@ pass 10 pair  drawn/16 : near votes thing thing.was                                : cast bars
//@ pass 11 all   drawn    : thing thing.was going gone rim rim.was                   : thrown stirs
//@ pass 12 all   drawn*   : thrown thing thing.was going gone stirs dull dull.was cast rim rim.was bars              : from side todo cells
//@ pass 13 all   @todo    : thrown thing thing.was going gone stirs dull dull.was cast rim rim.was bars cells todo    : from side
//@ pass 14 all   @todo+4  : thrown thing thing.was going gone stirs dull dull.was cast rim rim.was bars cells todo    : from side
//@ pass 15 all   drawn    : from side                                                 : look odd cells todo
//@ pass 16 all   shown    : now was from side look                                  : made*
//@ pass 17 all   @todo+8  : now was from side look cells                            : made*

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
                                      //      8: no light is mended (pass 14); 32: all goes evenly on the screen
    uint g_spare0;                    //  52
    float2 g_spare;                   //  56  x: the tangent of half the height of the field of view, 0 where it is not known
    row_major float4x4 g_to_was;      //  64  the camera's: (u, v, 1, 1 / metres) of now times this is w * (u', v', 1, 1 / metres') of was
    row_major float4x4 g_to_now;      // 128  and back
    uint2 g_told;                     // 192  the size the title draws at, its depth's and vectors'
};
// Of the pictures made to this pair: how many, how far each is on the way (x), and what tells how far a thing that stands still has come
cbuffer Every : register(b1)
{
    uint g_count;
    uint3 g_none;
    float4 g_shares[3];
    float4 g_paces[3];
};
SamplerState s_point : register(s0);
SamplerState s_linear : register(s1);
#if PASS >= 11
static uint s_n;            // the picture a pass is at
static float s_share;
#define g_share s_share
// (n is never the group's own number as it comes: the compiler then loses the index of g_shares on the way, and the share is 0)
void take(uint n)
{
    s_n = n;
    s_share = g_shares[n].x;
}

// how much of the older picture a place is, as a texture of halves keeps it
float kept(float share)
{
    return f16tof32(f32tof16(share));
}
#endif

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

// the pixel a key is of
int3 pixel(uint k)
{
    int n = k & 0x1FFFFF, wide = g_drawn.x, y = (n + 0.5) / wide, x = n - y * wide;
    y += x >= wide ? 1 : x < 0 ? -1 : 0;    // (the last digit of the quotient)
    return int3(n - y * wide, y, 0);
}

// (what `back` says of a pixel of the older frame that does not move by itself)
#define NOT_OWN 0xFFFFFFFF

// (in `look`: a place is read close to the edge in one of the two pictures)
#define NEAR_THE_EDGE 1024

#if PASS == 0

// what stands at each drawn pixel: the nearest in 3 x 3 (its edge's mixed colours go with it), its 1 / metres (under 0: it
// moves by itself) and its way to the older frame
Texture2D<float> t_depth : register(t0);
Texture2D<float2> t_vectors : register(t1);
RWTexture2D<float> o_thing : register(u0);
RWTexture2DArray<float2> o_side : register(u1);     // (in its first layer; what the pictures keep there comes later)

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

// a / b of whole numbers under 2^24 (the card has no such division: it takes some twenty steps for what these six do)
uint2 parts(uint2 a, uint2 b, float2 one_by_b)
{
    int2 q = int2(a * one_by_b), rest = int2(a) - q * int2(b);
    return q + (rest >= int2(b) ? 1 : 0) - (rest < 0 ? 1 : 0);
}

// a nearness with a place in its last five bits: the most of them is the nearest, of alike ones the one with the most there
uint at_place(float d, uint place)
{
    return asuint(d) & ~31u | place;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, end = int2(g_told) - 1;
    if (any(id.xy >= g_drawn)) return;
    float2 one_by = 1 / float2(g_drawn), half_by = 0.5 * one_by;
    uint2 mid = parts((2 * id.xy + 1) * g_told, 2 * g_drawn, half_by);
    int2 at = mid, own_at = mid;
    float best, own_best, first;
    float4 about;           // the four two pixels away: right, left, below, above
    static const int2 beside[4] = { int2(2, 0), int2(-2, 0), int2(0, 2), int2(0, -2) };
    // (what the pixel covers and one around, and the title's pixels whose middle is in it)
    int2 lo = int2(parts(id.xy * g_told, g_drawn, one_by)) - 1, hi = parts((id.xy + 1) * g_told + g_drawn - 1, g_drawn, one_by);
    uint2 whole = 2 * g_drawn;
    int2 from = parts(2 * id.xy * g_told + g_drawn - 1, whole, half_by),
        to = int2(parts(2 * (id.xy + 1) * g_told + g_drawn - 1, whole, half_by)) - 1;
    [branch] if (all(g_told <= 2 * g_drawn) && any(g_told != g_drawn) && all(at > 1) && all(at < end - 2)) {
        // (the grid is of a few less: all of that lies in the 5 x 5 about its middle, the first of the nearest counts)
        float2 of;
        t_depth.GetDimensions(of.x, of.y);
        float d[25];
        {
            float2 one = 1 / of, corner = (at - 1) * one;
            float4 a = t_depth.Gather(s_point, corner), b = t_depth.Gather(s_point, corner + float2(2 * one.x, 0)),
                c = t_depth.Gather(s_point, corner + float2(3 * one.x, 0)), e = t_depth.Gather(s_point, corner + float2(0, 2 * one.y)),
                m = t_depth.Gather(s_point, corner + 2 * one), h = t_depth.Gather(s_point, corner + float2(3, 2) * one),
                j = t_depth.Gather(s_point, corner + float2(0, 3 * one.y)), k = t_depth.Gather(s_point, corner + float2(2, 3) * one),
                l = t_depth.Gather(s_point, corner + 3 * one);
            d[0] = a.w; d[1] = a.z; d[2] = b.w; d[3] = b.z; d[4] = c.z;
            d[5] = a.x; d[6] = a.y; d[7] = b.x; d[8] = b.y; d[9] = c.y;
            d[10] = e.w; d[11] = e.z; d[12] = m.w; d[13] = m.z; d[14] = h.z;
            d[15] = e.x; d[16] = e.y; d[17] = m.x; d[18] = m.y; d[19] = h.y;
            d[20] = j.x; d[21] = j.y; d[22] = k.x; d[23] = k.y; d[24] = l.y;
        }
        first = d[12];
        about = float4(d[14], d[10], d[22], d[2]);
        // (which columns and rows count: all bits or none)
        uint column[5], row[5], column_own[5], row_own[5];
        [unroll] for (int k = 0; k < 5; k++) {
            int2 q = int2(mid) + k - 2;
            bool2 in_it = q >= lo && q <= hi, its_own = q >= from && q <= to;
            column[k] = in_it.x ? 0xFFFFFFFF : 0;
            row[k] = in_it.y ? 0xFFFFFFFF : 0;
            column_own[k] = its_own.x ? 0xFFFFFFFF : 0;
            row_own[k] = its_own.y ? 0xFFFFFFFF : 0;
        }
        // (of alike ones the middle counts, then the first)
        uint nearest = at_place(first, 31), nearest_own = nearest;
        [unroll] for (int y = 0; y < 5; y++) [unroll] for (int x = 0; x < 5; x++) if (x != 2 || y != 2) {
            uint k = at_place(d[5 * y + x], 24 - (5 * y + x));
            nearest = max(nearest, k & column[x] & row[y]);
            if (THIN) nearest_own = max(nearest_own, k & column_own[x] & row_own[y]);
        }
        // (its place: five times the row and the column)
        uint n = nearest & 31, m = nearest_own & 31;
        n = n == 31 ? 12 : 24 - n;
        m = m == 31 ? 12 : 24 - m;
        uint2 by = uint2(n, m) * 13 >> 6;
        int2 far = int2(n - 5 * by.x, by.x) - 2, own = int2(m - 5 * by.y, by.y) - 2;
        best = asfloat(nearest & ~31u);
        own_best = asfloat(nearest_own & ~31u);
        at += far;
        own_at += own;
    } else {
    best = own_best = first = t_depth.Load(int3(at, 0));
    [unroll] for (int k = 0; k < 4; k++) about[k] = t_depth.Load(int3(clamp(int2(mid) + beside[k], 0, end), 0));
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
    }
    // (a pixel more than the nearest reaches: the picture has their edge soft)
    float ends = best;
    ends = max(ends, max(max(about.x, about.y), max(about.z, about.w)));
    if (ends > 0.99999) {
        o_thing[p] = LID;
        o_side[uint3(p, 0)] = 0;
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
    o_side[uint3(p, 0)] = moves ? way : through(g_to_was, here, i, 0).xy - here;
}

#endif

#if PASS == 1

// of each 16 x 16: how what moves by itself there moved since the older frame (what most of its pixels agree on), in now's
// terms, and how much of the tile it is
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2DArray<float2> t_side : register(t2);
Texture2D<float4> t_now : register(t3);
RWTexture2D<float4> o_mover : register(u0);
RWTexture2D<float4> o_spot : register(u1);
RWTexture2D<float4> o_dull : register(u2);  // the picture without its fine marks, for what says where a place is read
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
    float2 uv = middle(p, g_jitter), to = uv + t_side.Load(int4(p, 0, 0));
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

// of each pixel of a frame: whether it is a thing's edge (kept: the next pair asks the same of its older frame)
Texture2D<float> t_thing : register(t0);
RWTexture2D<unorm float2> o_rim : register(u0);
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

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    end = int2(g_drawn) - 1;
    if (any(p > end)) return;
    o_rim[p] = edges(t_thing, p);
}

#endif

#if PASS == 3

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

// what a tile says of the way of the mover at `from`: [0] if it goes as `one` does, [1] if it is right beside it
void asks_of(int2 q, int2 tiles, float3 from, float3 one, inout float4 asks[2])
{
    if (any(q < 0) || any(q >= tiles)) return;
    float a = t_spot.Load(int3(q, 0)).x;
    float4 m = t_mover.Load(int3(q, 0));
    if (a <= 0) return;
    float d = length(stands((q + 0.5) / tiles, a) - from);
    if (d > 3) return;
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
    // (four at once: each fetched behind the other the card would wait four times as long)
    [loop] for (uint n = l; n < WIDE * WIDE; n += 256) {
        uint4 m = n + uint4(0, 64, 128, 192), row = m / WIDE;
        int4 x = p.x + int4(m - row * WIDE) - ASIDE, y = p.y + int4(row) - ASIDE;
        float4 a = float4(t_spot.Load(int3(x.x, y.x, 0)).x, t_spot.Load(int3(x.y, y.y, 0)).x, t_spot.Load(int3(x.z, y.z, 0)).x,
            t_spot.Load(int3(x.w, y.w, 0)).x);
        a = m < WIDE * WIDE && x >= 0 && y >= 0 && x < tiles.x && y < tiles.y ? a : 0;
        [branch] if (any(a > 0)) [unroll] for (uint k = 0; k < 4; k++) {
            float d = length(stands((int2(x[k], y[k]) + 0.5) / tiles, a[k]) - (i > 0 ? here : stands((p + 0.5) / tiles, a[k])));
            if (a[k] > 0 && d < REACH) best = min(best, uint(d / REACH * 4194303) << 10 | m[k]);
        }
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
        one = t_mover.Load(int3(first, 0)).xyz;
        from = stands((first + 0.5) / tiles, t_spot.Load(int3(first, 0)).x);
        // (every second tile, the closest among them)
        [loop] for (uint n = l; n < (ASIDE + 1) * (ASIDE + 1); n += 64)
            asks_of(first + 2 * int2(n % (ASIDE + 1), n / (ASIDE + 1)) - ASIDE, tiles, from, one, asks);
    }
    part[l] = asks[0];
    rest[l] = asks[1];
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    // (eight asked for at once: one after another the card would wait for each)
    float4 all_of[2] = { float4(0, 0, 0, 0), float4(0, 0, 0, 0) };
    [branch] if (closest != 0xFFFFFFFF) [loop] for (uint k = 0; k < 64; k += 8) {
        float4 a[8], b[8];
        uint j;
        [unroll] for (j = 0; j < 8; j++) {
            a[j] = part[k + j];
            b[j] = rest[k + j];
        }
        [unroll] for (j = 0; j < 8; j++) {
            all_of[0] += a[j];
            all_of[1] += b[j];
        }
    }
    bool alone = all_of[0].w < 0.35 * all_of[1].w;
    float3 way = alone ? all_of[1].xyz / max(all_of[1].w, 1e-6) : all_of[0].xyz / max(all_of[0].w, 1e-6);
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

#if PASS == 4

// of each pixel of the older frame that moves by itself: the pixel of now that came from there, the nearest of them
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2DArray<float2> t_side : register(t2);
Texture2D<float4> t_mover : register(t3);
RWTexture2DArray<uint> o_thrown : register(u0);     // (in its first layer; what the pictures keep there comes later)

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    if (any(p >= int2(g_drawn))) return;
    if (t_was.Load(int3(p, 0)) >= 0) o_thrown[uint3(p, 0)] = NOT_OWN;
    float i = -t_thing.Load(int3(p, 0));
    if (i <= 0) return;
    float2 uv = middle(p, g_jitter), to = uv + t_side.Load(int4(p, 0, 0));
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
    if (same) InterlockedMax(o_thrown[uint3(b, 0)], key(i, 1, p));
}

#endif

#if PASS == 5

// of each 16 x 16 of the older frame: how what moves by itself there went since (what most of its pixels agree on), by the
// pixels of now that came from it, in now's terms, and its 1 / metres: under 0 where now shows none of it any more
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2DArray<float2> t_side : register(t2);
Texture2DArray<uint> t_thrown : register(t3);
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
            uint n = t_thrown.Load(int4(p, 0, 0)) & 0x1FFFFF;
            [branch] if (n) {
                int3 from = pixel(n);
                float i = abs(t_thing.Load(from)), then = 1 / was;
                float2 uv = middle(from.xy, g_jitter), to = uv + t_side.Load(int4(from.xy, 0, 0));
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

#if PASS == 6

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

#if PASS == 7 || PASS == 8

// going: from each pixel of now to its place in the older frame, its 1/z there, how open that place is. gone: from each
// pixel of was to its place in now, its 1/z there, and half and a half of how open now is there (0: now shows what lies
// behind it, it went another way)
//   6   what stands still in either frame; the pixels of what moves by itself go into a list
//   17  those
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
RWTexture2D<float4> o_going : register(u0);
RWTexture2D<float4> o_gone : register(u1);
static int2 end;
#define OF_NOW (1u << 21)       // in the list, above a pixel's number: it moves by itself in now
#define OF_WAS (1u << 22)       // in was

// the four pixels around a place, and where between them it lies
float4 around(Texture2D<float> t, float2 uv, float2 jitter, out float2 f)
{
    float2 g = (uv + jitter) * g_drawn - 0.5;
    int2 b = floor(g);
    f = g - b;
    return abs(t.Gather(s_point, (b + 1.0) / g_drawn));
}

float hidden(float4 j, float2 f, float i, out float nearest)
{
    nearest = max(max(j.x, j.y), max(j.z, j.w));
    return dot(j > i * (1 + TOL) + 0.001, float4((1 - f.x) * f.y, f.x * f.y, f.x * (1 - f.y), (1 - f.x) * (1 - f.y)));
}

#if PASS == 7
RWBuffer<uint> o_list : register(u2);
RWBuffer<uint> o_movers : register(u3);         // the groups for the list (3), and how many are in it

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    end = int2(g_drawn) - 1;
    if (any(p > end)) return;
    // (the card waits for each read whose place another one tells: those of both frames go side by side)
    float i = t_thing.Load(int3(p, 0)), was = t_was.Load(int3(p, 0)), n;
    float2 uv = middle(p, g_jitter), uv_was = middle(p, g_jitter_was), f, f_was;
    float3 q = through(g_to_was, uv, i, 0), r = through(g_to_now, uv_was, was, 0);
    float4 j = around(t_was, q.xy, g_jitter_was, f), k = around(t_thing, r.xy, g_jitter, f_was);
    bool ends = lid(i);
    float open = 0;
    if (within(q)) {
        open = 1 - hidden(j, f, 1 / q.z, n);
        if (NEWER && n < (1 - PASSED) / q.z - 0.001) open = 0;
        // (a wire's pixel where the older frame has none is that wire's edge)
        if (AGREED && !ends && by_wire(i) && n < (1 - PASSED) / q.z - 0.001) open = -0.01;
    }
    if (i > 0) o_going[p] = ends ? float4(0, 0, LID, lid(was)) : q.z > 0.02 ? float4(q.xy - uv, 1 / q.z, open) : float4(0, 0, 0, -1);
    float there = 0;
    bool passed = false;
    if (within(r)) {
        there = 1 - hidden(k, f_was, 1 / r.z, n);
        passed = n < (1 - PASSED) / r.z - 0.001;
    }
    if (was > 0) o_gone[p] = lid(was) ? float4(0, 0, LID, ends) : r.z > 0.02 ?
        float4(r.xy - uv_was, 1 / r.z, passed ? 0 : 0.5 + 0.5 * there) : 0;
    [branch] if (i <= 0 || was <= 0) {
        uint e;
        InterlockedAdd(o_movers[3], 1, e);
        if (e == 0) o_movers[1] = o_movers[2] = 1;
        if ((e & 63) == 0) InterlockedAdd(o_movers[0], 1);
        o_list[e] = p.y * g_drawn.x + p.x | (i <= 0 ? OF_NOW : 0) | (was <= 0 ? OF_WAS : 0);
    }
}

#else
Texture2DArray<float2> t_side : register(t2);
Texture2D<float4> t_mover : register(t3);
Texture2D<float4> t_mover_was : register(t4);
Texture2DArray<uint> t_thrown : register(t5);
Texture2D<float4> t_since : register(t6);
Buffer<uint> t_list : register(t7);
Buffer<uint> t_movers : register(t8);

float covered(Texture2D<float> t, float2 uv, float2 jitter, float i, out float nearest)
{
    float2 f;
    float4 j = around(t, uv, jitter, f);
    return hidden(j, f, i, nearest);
}

float metres(Texture2D<float> t, float2 uv, float2 jitter)
{
    return 1 / max(abs(t.Load(int3(clamp(int2((uv + jitter) * g_drawn), 0, end), 0))), 1e-5);
}

// Where in now the thing at uv of the older frame is (pixel p, 1 / metres i), by the pixels of now that came from it or
// from beside it (which are of that thing: as far as it is there): the nearer one of them, the more it counts. What now shows no longer
// has gone round the thing's edge (gone_round: so many pixels from what it still shows): there it is, at the edge. `on`: where it is
// had it gone on as those pixels went
struct Came {
    float3 sum;
    float2 ahead;
    float all_of, gone_round;
};

// from: the pixel of now, way: its way, thing: its own 1 / metres
void counts(inout Came c, int2 from, float2 way, float thing, float2 uv)
{
    float2 there = middle(from, g_jitter), e = uv - there - way;
    float px = length(e * g_drawn), w = 1 / (1 + px * px * px);
    c.sum += w * float3(there + e * min(1, 2 / max(px, 1e-3)), 1 / abs(thing));
    c.ahead += w * (there + e);
    c.all_of += w;
    c.gone_round = min(c.gone_round, px);
}

bool came(int2 p, float2 uv, float i, out float3 q, out float gone_round, out float3 on)
{
    static const int2 to[8] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1), int2(1, 1), int2(-1, -1), int2(1, -1),
        int2(-1, 1) };
    static const int far[11] = { 1, 2, 3, 4, 6, 8, 11, 15, 20, 27, 36 };
    Came c = (Came)0;
    c.gone_round = 1e9;
    uint n = t_thrown.Load(int4(p, 0, 0));
    int3 from = pixel(n);
    float2 way = t_side.Load(int4(from.xy, 0, 0));
    float thing = t_thing.Load(from);
    if (n && n != NOT_OWN) counts(c, from.xy, way, thing, uv);
    else {
        // (in all eight directions at once, in each up to the first)
        uint left = 0xFF, d;
        [loop] for (uint j = 0; j < 11 && left; j++) {
            uint k[8];
            float was[8];
            [unroll] for (d = 0; d < 8; d++) {
                int2 o = p + to[d] * far[j];
                k[d] = t_thrown.Load(int4(o, 0, 0));
                was[d] = t_was.Load(int3(o, 0));
            }
            uint found = 0;
            [unroll] for (d = 0; d < 8; d++) {
                int2 o = p + to[d] * far[j];
                bool ends = any(o < 0) || any(o > end) || k[d] == NOT_OWN;
                if (ends) left &= ~(1u << d);
                found |= (uint)(!ends && k[d] && !(abs(-was[d] - i) > 0.08 * i)) << d;
            }
            found &= left;
            [branch] if (found) {
                int2 of[8];
                float2 ways[8];
                float things[8];
                [unroll] for (d = 0; d < 8; d++) {
                    of[d] = pixel(k[d]).xy;
                    ways[d] = t_side.Load(int4(of[d], 0, 0));
                    things[d] = t_thing.Load(int3(of[d], 0));
                }
                [unroll] for (d = 0; d < 8; d++) if (found >> d & 1) counts(c, of[d], ways[d], things[d], uv);
                left &= ~found;
            }
        }
    }
    q = on = 0;
    gone_round = c.gone_round;
    if (c.all_of == 0) return false;
    q = c.sum / c.all_of;
    on = float3(c.ahead / c.all_of, q.z);
    return true;
}

void going(int2 p, int2 tiles)
{
    int k;
    float n, i = -t_thing.Load(int3(p, 0)), off = 1e9;
    float2 uv = middle(p, g_jitter), way = t_side.Load(int4(p, 0, 0));
    // of what moves in the tiles around, that whose way in depth fits best what the older frame shows there
    int2 b = floor((p + 0.5) / 16 - 0.5);
    float4 m[4];
    [unroll] for (k = 0; k < 4; k++) m[k] = t_mover.Load(int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0));
    float3 q, r[4];
    q.xy = uv + way;
    float far = mul(float4(uv, 1, i), g_to_was).z / i, shown = metres(t_was, q.xy, g_jitter_was);
    uint c = t_thrown.Load(int4(clamp(int2((uv + way + g_jitter_was) * g_drawn), 0, end), 0, 0));
    q.z = far;
    [unroll] for (k = 0; k < 4; k++) {
        r[k] = through(g_to_was, uv, i, turned(m[k].xyz, g_to_was));
        float d = BY_WAY ? max(length((r[k].xy - q.xy) * g_drawn) - 1.5, 0) + LEAST * abs(r[k].z / far - 1) : abs(r[k].z - shown);
        if (m[k].w > 0 && d < off) {
            off = d;
            q.z = r[k].z;
        }
    }
    q.z = max(q.z, 0.02);
    // the title's vector leads where the older frame shows what lies behind: hair and the like tell a wrong one. It
    // went as the thing it is on, where that shows it there
    [branch] if (VECTORS && within(q) && shown > q.z * (1 + PASSED)) {
        float3 v = q;
        float there[4];
        off = 0.06;
        [unroll] for (k = 0; k < 4; k++) there[k] = metres(t_was, r[k].xy, g_jitter_was);
        [unroll] for (k = 0; k < 4; k++) {
            float d = abs(there[k] / r[k].z - 1);
            if (m[k].w > 0 && within(r[k]) && !(length((r[k].xy - v.xy) * g_drawn) > HAIR) && d < off) {
                off = d;
                q = r[k];
            }
        }
    }
    float open = 0;
    [branch] if (within(q)) {
        c = c == NOT_OWN ? 0 : c & 0x1FFFFF;
        int2 other = pixel(c).xy;
        float its = t_thing.Load(int3(other, 0));
        open = 1 - covered(t_was, q.xy, g_jitter_was, 1 / q.z, n);
        if (CLAIMED && c && any(abs(other - p) > 3) && abs(its) > 1.003 * i) {
            open = 0;
            q.z = max(q.z, 1.03 / max(n, 1e-5));
        }
        if ((NEWER || SHOWN) && n < (1 - PASSED) / q.z - 0.001) open = 0;
    }
    o_going[p] = q.z > 0.02 ? float4(q.xy - uv, 1 / q.z, open) : float4(0, 0, 0, -1);
}

void gone_on(int2 p, int2 tiles)
{
    int k;
    float n, edge, i = -t_was.Load(int3(p, 0));
    float2 uv = middle(p, g_jitter_was);
    float3 q, on;
    bool by_pixel = came(p, uv, i, q, edge, on), behind = false;
#if EXTEND
    [branch] if (by_pixel && edge >= 1 && within(on)) {
        behind = covered(t_thing, on.xy, g_jitter, 1 / on.z, n) > 0.5;
        if (behind) q = float3(on.xy, max(on.z, 1.03 / max(n, 1e-5)));
    }
#endif
    [branch] if (!behind && !(by_pixel && edge < 1)) {
        float3 beside = q;
        // it went as the rest of its thing did since, by what now still shows of that; where nothing tells, as before
        float4 by = 0, m = t_mover_was.Load(int3(p / 16u, 0)), since[4], around_it[4];
        float2 g = (p + 0.5) / 16 - 0.5;
        int2 b = floor(g);
        [unroll] for (k = 0; k < 4; k++) {
            int3 tile = int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0);
            since[k] = t_since.Load(tile);
            around_it[k] = t_mover_was.Load(tile);
        }
        [unroll] for (k = 0; k < 4; k++) {
            float2 w = lerp(1 - (g - b), g - b, int2(k & 1, k >> 1));
            if (since[k].w > 0 && abs(since[k].w - i) < 0.5 * i) by += w.x * w.y * float4(since[k].xyz, 1);
        }
        [branch] if (by.w > 0.01) q = through(g_to_now, uv, i, -by.xyz / by.w);
        else {
            if (m.w <= 0) [unroll] for (k = 0; k < 4; k++) if (around_it[k].w > m.w) m = around_it[k];
            q = through(g_to_now, uv, i, turned(-m.xyz, g_to_now));
            float3 first = q;
            [branch] if (within(first)) {
                float off = 1e9, shown[4];
                float3 r[4];
                b = floor((q.xy + g_jitter) * g_drawn / 16 - 0.5);
                [unroll] for (k = 0; k < 4; k++) around_it[k] = t_mover.Load(int3(clamp(b + int2(k & 1, k >> 1), 0, tiles), 0));
                [unroll] for (k = 0; k < 4; k++) {
                    r[k] = through(g_to_now, uv, i, -around_it[k].xyz);
                    shown[k] = metres(t_thing, r[k].xy, g_jitter);
                }
                [unroll] for (k = 0; k < 4; k++) {
                    float d = abs(r[k].z - shown[k]) + 0.1 * length((r[k].xy - first.xy) * r[k].z);
                    if (around_it[k].w > 0 && r[k].z > 0 && d < off) {
                        off = d;
                        q = r[k];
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
}

[numthreads(64, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (id.x >= t_movers[3]) return;
    uint e = t_list[id.x];
    int2 p = pixel(e).xy;
    end = int2(g_drawn) - 1;
    int2 tiles = (end + 16) / 16u - 1;
    [branch] if (e & OF_NOW) going(p, tiles);
    [branch] if (e & OF_WAS) gone_on(p, tiles);
}

#endif

#endif

#if PASS == 9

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

#if PASS == 10

// near again, its w under 0 where no light goes with the mover. (WHOLE: w is how bright the lit ground round about is)
Texture2D<float4> t_near : register(t0);
Texture2D<float2> t_votes : register(t1);
#ifndef FAR
#define FAR 22          // tiles
#endif
#ifndef FAST
#define FAST 0.4        // metres from one real picture to the next
#endif
Texture2D<float> t_thing : register(t2);
Texture2D<float> t_was : register(t3);
RWTexture2D<float4> o_cast : register(u0);
RWTexture2D<float2> o_bars : register(u1);      // one pixel: the rows a scene's bar takes in now and in was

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


// (Every second tile of all that the tiles of a group look at, fetched by the whole group: each tile by itself would wait for
// one after another)
#define ACROSS (FAR + 4)
groupshared float4 goes[ACROSS * ACROSS];
groupshared float2 said[ACROSS * ACROSS];
groupshared uint asked;

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 group : SV_GroupID, uint l : SV_GroupIndex)
{
    int2 p = id.xy, tiles = (g_drawn + 15) / 16u, first = int2(group.xy * 8) - FAR;
    bool in_it = all(p < tiles);
    [branch] if (all(p == 0)) o_bars[p] = float2(bar(t_thing), bar(t_was));
    float4 n = in_it ? t_near.Load(int3(p, 0)) : 0;
    if (l == 0) asked = 0;
    GroupMemoryBarrierWithGroupSync();
    if (n.w > 0) InterlockedOr(asked, 1);
    GroupMemoryBarrierWithGroupSync();
    [branch] if (asked) [loop] for (uint k = l; k < ACROSS * ACROSS; k += 64) {
        int3 q = int3(first + 2 * int2(k % ACROSS, k / ACROSS), 0);
        goes[k] = t_near.Load(q);
        said[k] = t_votes.Load(q);
    }
    GroupMemoryBarrierWithGroupSync();
    if (!in_it) return;
    float2 sum = 0;
    float2 bright = 0;
    [branch] if (n.w > 0) [loop] for (int y = -FAR; y <= FAR; y += 2) [loop] for (int x = -FAR; x <= FAR; x += 2) {
        int2 q = p + int2(x, y);
        // (the same tiles for all: or two beside each other say this and that by turns)
        q &= ~1;
        if (any(q < 0) || any(q >= tiles)) continue;
        // (a man beside a car has a shadow of his own)
        uint at = uint(q.y - first.y >> 1) * ACROSS + uint(q.x - first.x >> 1);
        float4 o = goes[at];
        if (o.w <= 0 || length(o.xyz - n.xyz) > 0.1 + 0.1 * length(n.xyz)) continue;
        float2 v = said[at];
        sum.x += 4 * v.x;
        bright += v.y * v.y * v.y * v.y * float2(v.y, 1);
    }
    float lit = max(bright.x / max(bright.y, 1e-9), 0.01);
    // (at speed hardly any ground is seen twice: where little is said, light does. Round one who walks nearly all of it is)
    float least = length(n.xyz) > FAST ? -20 : 8;
    o_cast[p] = float4(n.xyz, n.w <= 0 ? 0 : sum.x > least ? lit : -lit);
}

#endif

#if PASS == 11

Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float4> t_going : register(t2);
Texture2D<float4> t_gone : register(t3);
Texture2D<float2> t_rim : register(t4);           // x: beside something nearer, y: a thing's outermost (pass 2)
Texture2D<float2> t_rim_was : register(t5);
RWTexture2DArray<uint> o_thrown : register(u0);
RWTexture2DArray<unorm float> o_stirs : register(u1);    // of each 8 x 8: 1 where something that moves by itself came to lie
// larger: how many times nearer it is there than where it is seen. What lies flat grows by the square of it from top to
// bottom
// (ask: most likely something nearer is there. A look costs the card less than a throw)
void put(float2 to, uint k, float larger, float4 apart, bool moves, bool ask)
{
    // (A place that is no number, or is without end, is out of the picture: a whole number made of it would be any)
    float2 size = clamp(float2(larger, larger * larger), 1, 3), q = max(to * g_drawn - 0.5, -99);
    int2 lo = max(int2(ceil(q - max(size, apart.xy) * 0.5)), 0),
        hi = min(int2(ceil(q + max(size, apart.zw) * 0.5)) - 1, int2(g_drawn) - 1);
    [branch] if (moves && all(lo <= hi)) o_stirs[uint3(lo >> 3, s_n)] = o_stirs[uint3(hi >> 3, s_n)] = 1;   // (never larger than 4 x 4)
    for (int y = lo.y; y <= hi.y; y++) for (int x = lo.x; x <= hi.x; x++) {
        uint there = 0;
        if (ask) there = o_thrown[uint3(x, y, s_n)];
        [branch] if (there < k) InterlockedMax(o_thrown[uint3(x, y, s_n)], k);
    }
}

// (behind all else, the sky too: it fills a hole and hides nothing)
uint last(uint k)
{
    return k & 0x3FFFFF | 1 << 22;
}

// how far from this pixel those beside it come to lie, when they are of the same surface: to the left and up, to the right
// and down
struct Beside
{
    float2 by[4];       // so much farther (drawn pixels, all of the way) than this pixel each of them goes
    bool4 same;
};

static const int2 to[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };

Beside beside(Texture2D<float4> t, int2 p, float4 g)
{
    Beside b;
    b.same = false;
    [unroll] for (int k = 0; k < 4; k++) {
        int2 n = p + to[k];
        float4 h = t.Load(int3(n, 0));
        b.by[k] = (h.xy - g.xy) * g_drawn;
        b.same[k] = all(n >= 0) && all(n < int2(g_drawn)) && h.w >= 0 && h.z > 0 && abs(h.z - g.z) < 0.03 * g.z;
    }
    return b;
}

float4 spread(Beside b, float share)
{
    float4 o = 1;
    [unroll] for (int k = 0; k < 4; k++) {
        float2 by = to[k] + b.by[k] * share;
        if (b.same[k] && all(abs(by) <= SPREAD)) o = max(o, SIDED ? float4(-by, by) : abs(by).xyxy);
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
    bool moves = i < 0;
    Beside b = (Beside)0;
    if (moves && SPREAD > 1) b = beside(t_going, p, g);
    if (lid(i)) off = g_jitter;
    i = abs(i);
    float2 yields = 1 - YIELD * float2(t_rim.Load(int3(p, 0)).y, t_rim_was.Load(int3(p, 0)).y);
    if (HALO && moves) yields.x = 1;
    uint n;
    [branch] if (g.w >= 0) [loop] for (n = 0; n < g_count; n++) {
        take(n);
        float4 apart = 1;
        if (moves && SPREAD > 1) apart = spread(b, g_share);
        float there = then(i, g.z, g_share);
        uint k = key(there * yields.x, 1, p);
        if (HALO && moves && f32tof16(i) & 1) k = last(k);
        put(uv + g.xy * gone(i, g.z, g_share) + off, k, there / i, apart, moves, false);
    }
    g = t_gone.Load(int3(p, 0));
    if (g.w <= 0) return;
    i = t_was.Load(int3(p, 0));
    if (HALO && i < 0) yields.y = 1;
    uv = middle(p, g_jitter_was);
    moves = i < 0;
    if (moves && SPREAD > 1) b = beside(t_gone, p, g);
    if (lid(i)) uv += g_jitter_was;
    [loop] for (n = 0; n < g_count; n++) {
        take(n);
        float4 apart = 1;
        if (moves && SPREAD > 1) apart = spread(b, 1 - g_share);
        float there = then(g.z, abs(i), g_share);
        uint k = key(there * LESS * yields.y, 0, p);
        if (HALO && moves && f32tof16(i) & 1) k = last(k);
        put(uv + g.xy * (1 - gone(g.z, abs(i), g_share)), k, there / abs(i), apart, moves, true);
    }
}

#endif

#if PASS == 12 || PASS == 13 || PASS == 14

// What each place shows and where it is read in both pictures (from this place), its 1/z and how much of the older picture it is
//   12  every pixel but what takes long: the holes go into a list, and into another the ground beside what moves that the two
//       pictures do not show alike
//   13  the holes     14  that ground
Texture2DArray<uint> t_thrown : register(t0);
Texture2D<float> t_thing : register(t1);
Texture2D<float> t_was : register(t2);
Texture2D<float4> t_going : register(t3);
Texture2D<float4> t_gone : register(t4);
Texture2DArray<float> t_stirs : register(t5);
Texture2D<float4> t_now : register(t6);         // both pictures without their fine marks
Texture2D<float4> t_before : register(t7);
Texture2D<float4> t_cast : register(t8);
Texture2D<float2> t_rim : register(t9);
Texture2D<float2> t_rim_was : register(t10);
Texture2D<float2> t_bars : register(t11);
RWTexture2DArray<float4> o_from : register(u0);
RWTexture2DArray<float2> o_side : register(u1);
// `todo`: the groups for the holes (3) and how many holes there are, the same of that ground, and of the uneven pieces of the
// picture (pass 15). What stands in the first two lists is a pixel's number in 21 bits and the picture in three above. Of that
// ground, whose place in both pictures pass 10 has written as it would be by itself, also this: is there anything of it in now, in
// was (0.05), more than half in both, more in now than in was; and does it move by itself
#define SOME_NOW (1u << 24)
#define SOME_WAS (1u << 25)
#define MOST_BOTH (1u << 26)
#define MORE_NOW (1u << 27)
#define MOVES (1u << 28)
#if PASS == 12
RWBuffer<uint> o_todo : register(u2);
RWBuffer<uint> o_cells : register(u3);
// Two lists in one buffer: the holes from its beginning on, and from its end the pixels to be looked at further. A pixel is in one
// of them at most, so there is room for all. (false: more than the card starts at once)
bool later(int2 p, bool hole, uint more)
{
    uint e, room, first = hole ? 0 : 4;
    o_cells.GetDimensions(room);
    InterlockedAdd(o_todo[first + 3], 1, e);
    [branch] if (e >= min(room, 65535 * 64)) return false;
    if (e == 0) o_todo[first + 1] = o_todo[first + 2] = 1;
    if ((e & 63) == 0) InterlockedAdd(o_todo[first], 1);
    o_cells[hole ? e : room - 1 - e] = p.y * g_drawn.x + p.x | s_n << 21 | more;
    return true;
}
#else
Buffer<uint> t_cells : register(t12);
Buffer<uint> t_todo : register(t13);
#endif
static float2 rows;     // of a scene's bars in now and in was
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
    return t_thrown.Load(int4(clamp(p, 0, end), s_n, 0));
}

int near(uint k)
{
    return k >> 22;
}

// its own number in `thing`
float own(uint k)
{
    float i;
    [branch] if (k >> 21 & 1) i = t_thing.Load(pixel(k));
    else i = t_was.Load(pixel(k));
    return i;
}

bool ends(uint k)
{
    [branch] if (near(k) != 1023) return false;
    return lid(own(k));
}

bool moving(uint k)
{
    return own(k) < 0;
}

// (and is it a wire, or right beside one?)
bool wired(uint k)
{
    return k && by_wire(own(k));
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
    int3 from = pixel(k);
    float2 there = (p + 0.5) / g_drawn;
    Seen v;
    float i;
    float4 g, h;
    // the way where this pixel really lies in that picture, between its pixels
    [branch] if (k >> 21 & 1) {
        i = t_thing.Load(from);
        g = t_going.Load(from);
        v.gone = gone(abs(i), g.z, g_share);
        h = t_going.SampleLevel(s_linear, there - g.xy * v.gone + g_jitter, 0);
        if (abs(h.z - g.z) < 0.03 * g.z && all(abs(h.xy - g.xy) * g_drawn < 2)) g = float4(h.xyz, min(h.w, g.w + 0.5));
        v.way = g.xy;
        v.i = then(abs(i), g.z, g_share);
        v.open = g.w;
    } else {
        i = t_was.Load(from);
        g = t_gone.Load(from);
        v.gone = gone(g.z, abs(i), g_share);
        h = t_gone.SampleLevel(s_linear, there - g.xy * (1 - v.gone) + g_jitter_was, 0);
        if (abs(h.z - g.z) < 0.03 * g.z && all(abs(h.xy - g.xy) * g_drawn < 2)) g = float4(h.xyz, min(h.w, g.w + 0.5));
        v.way = -g.xy;
        v.i = then(abs(i), g.z, 1 - g_share);
        v.open = -1 - saturate(g.w * 2 - 1);
    }
    v.moves = i < 0;
    v.i = marked(v.i, by_wire(i));
    return v;
}


// the pixel that is seen at p, 0: none
uint front_of(int2 p)
{
    int d;
    // a crack: things of one distance on two opposite sides and something farther, or nothing, between them
    // (the sides are left, above, above left, below left of it, and across from them)
    float2 corner = p / float2(g_drawn), one = 1 / float2(g_drawn);
    uint4 q0 = t_thrown.Gather(s_point, float3(corner, s_n)), q1 = t_thrown.Gather(s_point, float3(corner + float2(one.x, 0), s_n)),
        q2 = t_thrown.Gather(s_point, float3(corner + float2(0, one.y), s_n)), q3 = t_thrown.Gather(s_point, float3(corner + one, s_n));
    // (asked for here and used further down: each wait for the card's memory takes as long as a hundred steps)
    float stirs = t_stirs.SampleLevel(s_linear, float3((p + 0.5) / (8 * float2((g_drawn + 7) / 8u)), s_n), 0);
    uint c = q0.y, front = 0;
    uint4 a = uint4(q0.x, q0.z, q0.w, q2.x), b = uint4(q1.y, q2.y, q3.y, q1.z), na = a >> 22, nb = b >> 22, over = near(c) + 4;
    uint4 both = a != 0 && b != 0 && abs(int4(na) - int4(nb)) < 6 && min(na, nb) > over ? max(a, b) : 0;
    front = max(max(both.x, both.y), max(both.z, both.w));
    // (what moves by itself is drawn larger where it comes nearer or turns to us)
    // (seldom: a branch by itself costs as much as some ten steps)
    [branch] if (front || stirs > 0) {
        [branch] if (!front && stirs > 0) {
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
            float own, there;
            float4 g;
            int3 from = pixel(front);
            [branch] if (front >> 21 & 1) {
                own = t_thing.Load(from);
                g = t_going.Load(from);
                float2 way = -g.xy * gone(abs(own), g.z, g_share);
                there = t_thing.Load(int3(clamp(int2(p + 0.5 + (way + g_jitter) * g_drawn), 0, end), 0));
            } else {
                own = t_was.Load(from);
                g = t_gone.Load(from);
                float2 way = -g.xy * (1 - gone(g.z, abs(own), g_share));
                there = t_was.Load(int3(clamp(int2(p + 0.5 + (way + g_jitter_was) * g_drawn), 0, end), 0));
            }
            // (then it may be one in what lies behind them)
            [branch] if (own > 0 && abs(there) < own * (1 - BEHIND)) {
                both = int4(both >> 22) < near(front) - 6 ? both : 0;
                front = max(max(both.x, both.y), max(both.z, both.w));
            }
        }
    }
    return front ? front : c;
}

#ifndef AROUND
#define AROUND 14.0     // drawn pixels
#endif
// Where each place is read in both pictures (from this place), its 1/z and how much of the older picture it is. Light does
// not lie on its surface the way the surface goes: the shadow of what moves goes with it over the ground, the shadow of
// what stands stays while a thing goes under it. Of two pictures of one place one can be lit and one not; which of them is
// right now is seen where that light lay in both. A place that one picture alone shows in another light, or that neither
// shows, is taken from beside the mover, where it is now
// gone() of what stands still and is at uv in the made picture, 1 / metres i there. (The camera's matrix on the way: the same
// share of it. What it is of now is what is asked, by what the matrix says of was)
float gone_there(float2 uv, float i)
{
    float4 k = g_paces[s_n];
    return saturate(g_share * (dot(k.xyz, float3(uv, 1)) + i * k.w));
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
// (What lies between two rows of the ground, one seen in each picture, may lie under the mover in both.)
void under_it(float2 uv, float2 a, float2 b, bool told, inout float2 opened, inout bool hole, out float2 i_there)
{
    i_there = float2(thing_at(t_thing, uv + a, g_jitter), thing_at(t_was, uv + b, g_jitter_was));
    if (!hole && told) {
        opened *= i_there > 0;
        hole = max(opened.x, opened.y) < 0.05;
    }
}

// Both have it and have it alike, nearly everywhere: it is as it is
bool alike(float2 uv, float2 a, float2 b, bool told, float2 opened, bool hole)
{
    float2 none, e = 1.7 / g_drawn;
    under_it(uv, a, b, told, opened, hole, none);
    [branch] if (hole || min(opened.x, opened.y) <= 0.5) return false;
    return abs(lighter(dull(t_now, uv + a + e) + dull(t_now, uv + a - e), dull(t_before, uv + b + e) + dull(t_before, uv + b - e))) < 0.1;
}

// (Not asked for what is alike.)
void beside_it(float2 uv, float i_here, float3 by, float3 back, float2 opened, inout bool hole, bool told, float sun,
    inout float2 a, inout float2 b, inout float t)
{
    float2 i_there;
    under_it(uv, a, b, told, opened, hole, i_there);
    bool both = !hole && min(opened.x, opened.y) > 0.5;
    float3 n_least = 9, n_most = 0, w_least = 9, w_most = 0, n2_least = 9, n2_most = 0, w2_least = 9, w2_most = 0, n1 = 0, w1 = 0,
        n2 = 0, w2 = 0;
    [branch] if (both) {
        n1 = round_about(t_now, uv + a, n_least, n_most);
        w1 = round_about(t_before, uv + b, w_least, w_most);
        // (a mark, or the edge of a thing)
        if (max(darker(n1, w1), darker(w1, n1)) < 0.15) return;
    }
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
        // (a ring of eight at once, and of it the first)
        [loop] for (int ring = 3; ring <= 12; ring *= 2) {
            uint now_has = 0, was_has = 0;
            [unroll] for (uint k = 0; k < 8; k++) {
                float2 e = to[k] * ring / g_drawn;
                now_has |= (uint)(inside(x + e) && like(thing_at(t_thing, x + e, g_jitter), i, 0.5)) << k;
                was_has |= (uint)(inside(q.xy + e) && like(thing_at(t_was, q.xy + e, g_jitter_was), 1 / max(q.z, 1e-3), 0.5)) << k;
            }
            [branch] if (now_has | was_has) {
                uint k = firstbitlow(now_has | was_has);
                float2 e = to[k] * ring / g_drawn;
                on_now = now_has >> k & 1;
                on_was = was_has >> k & 1;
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
    if ((g_flags & 8) || !told && !(on_now && on_was)) return;
    [branch] if (!both) {
        n1 = round_about(t_now, uv + a, n_least, n_most);
        w1 = round_about(t_before, uv + b, w_least, w_most);
    }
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
    float3 r = of_now ? through(g_to_was, uv + a, i_there.x, by) : through(g_to_now, uv + b, i_there.y, -back), lo, hi;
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


#if PASS == 12

void one(int2 p)
{
    float cast = t_cast.Load(int3(p / 16u, 0)).w;
    rows = t_bars.Load(int3(0, 0, 0));
    uint c = front_of(p);
    [branch] if (!c) {
        if (all(p <= end)) if (!later(p, true, 0)) {
            o_from[uint3(p, s_n)] = 0;
            o_side[uint3(p, s_n)] = float2(0, GUESS);
        }
        return;
    }
    Seen v = seen(c, p);
    float4 f = float4(v.way, v.moves ? -v.i : v.i, v.open);
    // (Rounded as a texture would keep it, here and below: so it is the same to the bit as where one lies between.)
    f = f16tof32(f32tof16(f));
    float2 uv = (p + 0.5) / g_drawn;
    bool no_lid = !lid(f.z);
    float went = (g_flags & ON_THE_SCREEN) || lid(abs(f.z)) ? g_share : !v.moves ? gone_there(uv, f.z) : f16tof32(f32tof16(v.gone));
    float2 a = -f.xy * went, b = f.xy * (1 - went), within_it = 0.5 - 1.5 / g_drawn;
    float now_open = f.w >= 0 ? 1 : -1 - f.w, was_open = f.w >= 0 ? f.w : 1;
    now_open = all(abs(uv + a - 0.5) < within_it) ? now_open : 0;
    was_open = all(abs(uv + b - 0.5) < within_it) ? was_open : 0;
    [branch] if (no_lid && any(rows > 0)) {
        ashore(rows.x, uv, a, now_open);
        ashore(rows.y, uv, b, was_open);
    }
    bool hole = now_open + was_open < 0.05;
    // (what moves and neither picture shows, and the ground beside it that both do not show alike)
    bool further = v.moves && hole;
    [branch] if (cast != 0 && !v.moves && f.z != 0 && no_lid)
        further = !alike(uv, a, b, cast > 0, float2(now_open, was_open), hole);
    float2 beside = float2(t_rim.SampleLevel(s_linear, uv + a + g_jitter, 0).x,
        t_rim_was.SampleLevel(s_linear, uv + b + g_jitter_was, 0).x), dirt = saturate(2 * beside - 0.3);
    float t = g_share;
    [branch] if (v.moves || any(beside > 0.01)) {
#if THIN
        int3 now_at = int3(clamp(int2((uv + a + g_jitter) * g_drawn), 0, end), 0), was_at = int3(clamp(int2((uv + b + g_jitter_was) * g_drawn), 0, end), 0);
        if (beside.x > 0.01 || beside.y > 0.01) {
            if (by_wire(t_thing.Load(now_at))) beside.x = max(beside.x, t_rim.Load(now_at).x);
            if (by_wire(t_was.Load(was_at))) beside.y = max(beside.y, t_rim_was.Load(was_at).x);
        }
        dirt = saturate(2 * beside - 0.3);
#endif
        float2 says = float2(1 - g_share, g_share) * float2(now_open, was_open) * (1 - DIRTY * dirt);
        t = says.x + says.y > 1e-4 ? says.y / (says.x + says.y) : g_share;
#if ALONE
        // (light and shade change how bright it is, not its hue)
        [branch] if (v.moves && !hole && min(now_open, was_open) > 0) {
            float3 d = log((dull(t_now, uv + a) + 0.05) / (dull(t_before, uv + b) + 0.05));
            t = lerp(t, f.w >= 0 ? 0 : 1, smoothstep(0.25, 0.4, max(d.x, max(d.y, d.z)) - min(d.x, min(d.y, d.z))));
        }
#endif
    } else {
        float2 says = float2(1 - g_share, g_share) * float2(now_open, was_open);
        t = says.x + says.y > 1e-4 ? says.y / (says.x + says.y) : g_share;
    }
    // (Where nothing was found, or no number: the newer picture as it is.)
    bool lost = !sound(float4(a, b), 64) || !sound(float4(t, 0, 0, 0), 1.5);
    o_from[uint3(p, s_n)] = lost ? 0 : float4(a, b);
    o_side[uint3(p, s_n)] = float2(abs(f.z), lost ? 0 : kept(t) + (hole ? GUESS : 0));
    [branch] if (further && all(p <= end)) later(p, false, (now_open >= 0.05 ? SOME_NOW : 0) | (was_open >= 0.05 ? SOME_WAS : 0)
        | (min(now_open, was_open) > 0.5 ? MOST_BOTH : 0) | (now_open > was_open ? MORE_NOW : 0) | (v.moves ? MOVES : 0));
}

[numthreads(8, 8, 1)]
void main(uint3 number : SV_GroupID, uint3 in_group : SV_GroupThreadID)
{
    take(min(number.x, 4u));
    end = int2(g_drawn) - 1;
    one(number.yz * 8 + in_group.xy);
}

#else

#if PASS == 13
// (what it is stays 0 where nothing lies around it)
void hole_at(int2 p, inout float4 f, inout float2 off)
{
    int d;
    // a hole: neither picture threw anything here. What lies on the eight sides of it (all eight looked along at once: the card
    // would wait for one step after another)
    static const int2 along[8] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1), int2(1, 1), int2(-1, -1), int2(1, -1), int2(-1, 1) };
    uint k[8], n[8], open = 255;
    int steps[8], least[8], far = 0;
    [unroll] for (d = 0; d < 8; d++) {
        k[d] = 0;
        steps[d] = least[d] = 0;
    }
    [loop] for (uint j = 0; j < 14 && open; j++) {
        int before = far;
        far += 1 + (j >> 1) * (j >> 2);
        [unroll] for (d = 0; d < 8; d++) n[d] = t_thrown.Load(int4(p + along[d] * far, s_n, 0));
        [unroll] for (d = 0; d < 8; d++) {
            int2 q = p + along[d] * far;
            bool out_of_it = any(q < 0) || any(q > end);
            if (open >> d & 1 && !out_of_it && n[d]) {
                k[d] = n[d];
                steps[d] = far;
                least[d] = before;
            }
            if (out_of_it || n[d]) open &= ~(1u << d);
        }
    }
    [unroll] for (d = 0; d < 8; d++) if (ends(k[d])) k[d] = steps[d] = least[d] = 0;
    [loop] for (;;) {
        uint more = 0;
        [unroll] for (d = 0; d < 8; d++) more |= steps[d] - least[d] > 1;
        if (!more) break;
        [unroll] for (d = 0; d < 8; d++) n[d] = t_thrown.Load(int4(p + along[d] * (steps[d] + least[d] >> 1), s_n, 0));
        [unroll] for (d = 0; d < 8; d++) if (steps[d] - least[d] > 1) {
            int half_way = steps[d] + least[d] >> 1;
            if (n[d]) {
                k[d] = n[d];
                steps[d] = half_way;
            } else least[d] = half_way;
        }
    }
    // one surface drawn larger than it was has gaps: what is between its pixels is between their ways
    int best = 7, pair = -1, step_a = 0, step_b = 0;
    uint key_a = 0, key_b = 0;
    [unroll] for (d = 0; d < 4; d++) {
        uint a = k[2 * d], b = k[2 * d + 1];
        if (a && b && abs(near(a) - near(b)) < 10 && steps[2 * d] + steps[2 * d + 1] < best) {
            best = steps[2 * d] + steps[2 * d + 1];
            pair = d;
            key_a = a;
            key_b = b;
            step_a = steps[2 * d];
            step_b = steps[2 * d + 1];
        }
    }
    [branch] if (pair >= 0) {
        Seen a = seen(key_a, p + across[pair] * step_a), b = seen(key_b, p - across[pair] * step_b);
        float t = step_a / (float)best;
        // (what a wire hides in both pictures is no such gap)
        bool known = true;
        [branch] if (GAP && !a.moves && !b.moves && (by_wire(a.i) || by_wire(b.i))) {
            float2 uv = (p + 0.5) / g_drawn, way = lerp(a.way, b.way, t);
            float i = lerp(a.i, b.i, t) * (1 + BEHIND), went = lerp(a.gone, b.gone, t);
            bool now_has = covered(t_thing, uv - way * went + g_jitter, i) < 0.5,
                was_has = covered(t_was, uv + way * (1 - went) + g_jitter_was, i) < 0.5;
            known = now_has || was_has;
            if (now_has != was_has) {
                f = float4(way, marked(lerp(a.i, b.i, t), false), now_has ? 0 : -1);
                return;
            }
        }
        if (a.moves == b.moves && known) {
            f = float4(lerp(a.way, b.way, t), marked(lerp(a.i, b.i, t) * (a.moves ? -1 : 1), false), (a.open < 0) == (b.open < 0)
                ? lerp(a.open, b.open, t) : t < 0.5 ? a.open : b.open);
            if (a.moves) off = lerp(a.gone, b.gone, t);
            return;
        }
    }
    // (which of them move by themselves)
    uint moves = 0;
    int nearest = 0;
    [unroll] for (d = 0; d < 8; d++) if (k[d]) {
        if (moving(k[d])) moves |= 1u << d;
        else nearest = max(nearest, near(k[d]));
    }
    // what ends at it goes on in it, mirrored: the closest, but not what moves by itself and not the nearest: one of them
    // made it
    float cost = 1e9;
    int taken = -1, its = 0;
    uint key = 0, across_it = 0;
    [unroll] for (d = 0; d < 8; d++) if (k[d]) {
        float s = steps[d] * (d < 4 ? 1 : 1.414) + (moves >> d & 1 ? 2000 : near(k[d]) > nearest - 12 ? 1000 : 0);
        if (s < cost) {
            cost = s;
            taken = d;
            key = k[d];
            its = steps[d];
            across_it = k[d ^ 1];
        }
    }
    if (taken < 0) {
        return;
    }
    int2 to = across[(uint)taken >> 1] * (taken & 1 ? -1 : 1), edge = p + to * its, m = edge + to * its;
    uint o = all(m >= 0) && all(m <= end) ? at(m) : 0;
    if (!o || ends(o) || abs(near(o) - near(key)) >= 24) {
        m = edge;
        o = key;
    }
    if (moving(o) != (moves >> taken & 1)) {
        o = key;
        m = edge;
    }
    Seen w = seen(o, m);
    bool narrow = GAP && cost < GAP + 0.5 && (wired(key) || wired(across_it));
    f = float4(w.way, w.i, w.open - (narrow ? 3 * HOLE : cost < 1000 && its < 9 ? HOLE : 2 * HOLE));
    off = -float2(m - p) / g_drawn;
}
#endif

#if PASS == 13
[numthreads(64, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint room;
    t_cells.GetDimensions(room);
    if (id.x >= min(t_todo[3], room)) return;
    uint e = t_cells[id.x];
    take(e >> 21);
    int2 p = pixel(e).xy;
    end = int2(g_drawn) - 1;
    rows = t_bars.Load(int3(0, 0, 0));
    float4 f = 0;
    float2 told_off = 0;
    hole_at(p, f, told_off);
    f = f16tof32(f32tof16(f));
    told_off = f16tof32(f32tof16(told_off));
    float2 uv = (p + 0.5) / g_drawn, off = 0;
    bool hole = f.w < -3, narrow = f.w < -2 * HOLE - 3, large = !narrow && f.w < -HOLE - 3, moves = f.z < 0;
    [branch] if (hole) {
        f.w += narrow ? 3 * HOLE : large ? 2 * HOLE : HOLE;
        off = told_off;
    }
    float went = g_share;
    [branch] if (!(g_flags & ON_THE_SCREEN) && !lid(abs(f.z))) went = !moves ? gone_there(uv - off, f.z) : hole ? g_share : told_off.x;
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
    if (now_open + was_open < 0.05 && !hole) hole = large = true;
    float2 beside = float2(t_rim.SampleLevel(s_linear, uv + a + g_jitter, 0).x,
        t_rim_was.SampleLevel(s_linear, uv + b + g_jitter_was, 0).x);
#if THIN
    [branch] if (any(beside > 0.01)) {
        int3 now_at = int3(clamp(int2((uv + a + g_jitter) * g_drawn), 0, int2(g_drawn) - 1), 0),
            was_at = int3(clamp(int2((uv + b + g_jitter_was) * g_drawn), 0, int2(g_drawn) - 1), 0);
        if (by_wire(t_thing.Load(now_at))) beside.x = max(beside.x, t_rim.Load(now_at).x);
        if (by_wire(t_was.Load(was_at))) beside.y = max(beside.y, t_rim_was.Load(was_at).x);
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
    o_from[uint3(p, s_n)] = float4(a, b);
    o_side[uint3(p, s_n)] = float2(abs(f.z), kept(t) + (hole && !narrow ? GUESS : 0));
}


#else
[numthreads(64, 1, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    uint room;
    t_cells.GetDimensions(room);
    if (id.x >= min(t_todo[7], room)) return;
    uint e = t_cells[room - 1 - id.x];
    take(e >> 21 & 7);
    int2 p = pixel(e).xy;
    end = int2(g_drawn) - 1;
    rows = t_bars.Load(int3(0, 0, 0));
    // (as pass 10 left it)
    float2 side = o_side[uint3(p, s_n)], uv = (p + 0.5) / g_drawn, a = o_from[uint3(p, s_n)].xy, b = o_from[uint3(p, s_n)].zw;
    bool moves = e & MOVES, hole = side.y > 1.5, large = hole, narrow = false;
    float t = side.y - (hole ? GUESS : 0), now_open = 0, was_open = 0;
    // (how much of it each shows is asked only so far)
    float2 more_in = e & MORE_NOW ? float2(0.8, 0.6) : float2(0.6, 0.8);
    if (!(e & MOST_BOTH)) more_in -= 0.4;
    if (e & SOME_NOW) now_open = more_in.x;
    if (e & SOME_WAS) was_open = more_in.y;
    float4 f = float4(0, 0, moves ? -side.x : side.x, 0);
    bool bars = !lid(f.z) && any(rows > 0);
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
    o_from[uint3(p, s_n)] = float4(a, b);
    o_side[uint3(p, s_n)] = float2(abs(f.z), kept(t) + (hole && !narrow ? GUESS : 0));
}


#endif
#endif

#endif

#if PASS == 15

// Of each four of the grid (a place, the one right of it and the two below) what a pixel of the picture has to look at. Bit n: in
// picture n they are no even piece: two places beside each other are not read beside each other, or one is a guess.
// Bit 5 + n: not all of the four count the older picture by the share alone. NEAR_THE_EDGE: one is read close to a picture's edge
Texture2DArray<float4> t_from : register(t0);
Texture2DArray<float2> t_side : register(t1);
RWTexture2D<uint> o_look : register(u0);
RWTexture2D<uint> o_odd : register(u1);         // of 8 x 8 of them: one of these is in the list
RWBuffer<uint> o_cells : register(u2);
RWBuffer<uint> o_todo : register(u3);

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (any(id.xy >= g_drawn)) return;
    float2 corner = (id.xy + 1.0) / g_drawn, first = (id.xy + 0.5) / g_drawn;
    uint bits = 0;
    int2 c = id.xy, o = min(c + 1, int2(g_drawn) - 1);
    float2 edge = 0.5 - (12 / float2(g_shown) + 2 / float2(g_drawn));
    [loop] for (uint n = 0; n < g_count; n++) {
        // (each read by itself: that costs the card less than a gather of each number of the four)
        float4 kind = t_side.GatherGreen(s_point, float3(corner, n)), own = t_from.Load(int4(c, n, 0)),
            far = max(max(abs(t_from.Load(int4(o.x, c.y, n, 0)) - own), abs(t_from.Load(int4(c.x, o.y, n, 0)) - own)),
                abs(t_from.Load(int4(o, n, 0)) - own));
        if (any(kind > 1.5) || !all(max(far.xy, far.zw) * g_drawn < 1)) bits |= 1u << n;
        else {
            if (any(kind != kept(g_shares[n].x))) bits |= 32u << n;
            // (the other three and what lies between them are no more than two of the grid from it)
            if (any(abs(first.xyxy + own - 0.5) > edge.xyxy)) bits |= NEAR_THE_EDGE;
        }
    }
    // (a pixel at the picture's edge lies outside of the outermost four)
    if (any(id.xy == 0) || any(id.xy + 1 == g_drawn)) bits |= NEAR_THE_EDGE;
    o_look[id.xy] = bits;
    // (a tile with any that is uneven is put into the list by the first of them)
    [branch] if (bits & 31) {
        uint before, e;
        InterlockedOr(o_odd[id.xy >> 3], 1, before);
        if (!before) {
            InterlockedAdd(o_todo[8], 1, e);
            if (e == 0) o_todo[9] = o_todo[10] = 1;
            o_cells[e] = id.y >> 3 << 16 | id.x >> 3;
        }
    }
}

#endif

#if PASS == 16 || PASS == 17

Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_before : register(t1);
Texture2DArray<float4> t_from : register(t2);
Texture2DArray<float2> t_side : register(t3);
RWTexture2D<float4> o_made[3] : register(u0);

// Where a pixel of the picture lies on the grid (0: in the middle of its first). Its four are the ones around that, at the picture's
// edges the outermost: passes 12 and 13 have to say the same of it
float2 on_grid(int2 p)
{
    precise float2 g = (p + 0.5) * (g_drawn / float2(g_shown));
    precise float2 of = g - 0.5;
    return of;
}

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

// The finer the read of one picture, the more the other counts, which is read plainly beside it
#ifndef CUBIC
#define CUBIC 0.9
#endif
#ifndef GAIN
#define GAIN 0.5
#endif

float inside(float2 uv)
{
    float2 e = min(uv, 1 - uv) * g_shown;
    return saturate(min(e.x, e.y) / 12 + 0.02) * all(e > 0);
}

// A fine read of what is well inside a picture and read by the plain share. Where its five reads lie (a, b, d: left and above, in the
// middle, right and below), and the weights of its four arms, those of the middle divided out of them. (at: in pixels. ONE: the size
// of one)
struct Fine {
    float2 a, b, d;
    float4 arms;
};

Fine fine(float2 at, float k, float2 ONE)
{
    float2 c = floor(at - 0.5) + 0.5, f = at - c, g = 1 - f, m = k * f * g, w0 = m * g, w3 = m * f, w = 1 / (1 - w0 - w3);
    Fine r;
    r.a = (c - 1) * ONE;
    r.b = (c + f * (f * (3 + 2 * k - (2 + k) * f) - k) * w) * ONE;
    r.d = (c + 2) * ONE;
    r.arms = float4(w0 * w, w3 * w);
    return r;
}

struct Five {
    float3 b, l, r, u, o;       // the middle, left, right, above and below
};

Five five(Texture2D<float4> t, Fine r)
{
    Five c;
    c.b = t.SampleLevel(s_linear, r.b, 0).rgb;
    c.l = t.SampleLevel(s_linear, float2(r.a.x, r.b.y), 0).rgb;
    c.r = t.SampleLevel(s_linear, float2(r.d.x, r.b.y), 0).rgb;
    c.u = t.SampleLevel(s_linear, float2(r.b.x, r.a.y), 0).rgb;
    c.o = t.SampleLevel(s_linear, float2(r.b.x, r.d.y), 0).rgb;
    return c;
}

float3 of_five(Five c, float4 arms)
{
    return max((c.b + c.l * arms.x + c.r * arms.z + c.u * arms.y + c.o * arms.w) / (1 + arms.x + arms.y + arms.z + arms.w), 0);
}

// The four around a place (in the order of a gather): from where each is read in both pictures, how much of the older one, its 1/z, and
// whether it is a guess
struct Four {
    float4 ax, ay, bx, by, t, far;
    bool4 guess;
};

Four four(int2 c)
{
    // (each read by itself: that costs the card less than a gather of each number of the four)
    int2 o = min(c + 1, int2(g_drawn) - 1);
    float4 x = t_from.Load(int4(c.x, o.y, s_n, 0)), y = t_from.Load(int4(o, s_n, 0)), z = t_from.Load(int4(o.x, c.y, s_n, 0)),
        w = t_from.Load(int4(c, s_n, 0));
    float2 sx = t_side.Load(int4(c.x, o.y, s_n, 0)), sy = t_side.Load(int4(o, s_n, 0)), sz = t_side.Load(int4(o.x, c.y, s_n, 0)),
        sw = t_side.Load(int4(c, s_n, 0));
    float4 kind = float4(sx.y, sy.y, sz.y, sw.y);
    Four v;
    v.far = float4(sx.x, sy.x, sz.x, sw.x);
    v.ax = float4(x.x, y.x, z.x, w.x);
    v.ay = float4(x.y, y.y, z.y, w.y);
    v.bx = float4(x.z, y.z, z.z, w.z);
    v.by = float4(x.w, y.w, z.w, w.w);
    v.guess = kind > 1.5;
    v.t = kind > 1.5 ? kind - 2 : kind;
    return v;
}

// what is painted of one surface: where it is read, how much of the older picture, and as a guess
struct Layer {
    float4 from;
    float t, part;
    bool guess, wire;
};

// of the four those of one surface: each by its share, places are mixed only where they are neighbours too: between two that
// are not lies something else
Layer layer(Four v, float4 of)
{
    float most = max(max(of.x, of.y), max(of.z, of.w));
    float4 first = of.w == most ? float4(0, 0, 0, 1) : of.z == most ? float4(0, 0, 1, 0) : of.x == most ? float4(1, 0, 0, 0) : float4(0, 1, 0, 0);
    float4 at = float4(dot(first, v.ax), dot(first, v.ay), dot(first, v.bx), dot(first, v.by));
    float2 near = NEIGHBOURS / g_drawn;
    Layer a;
    a.part = dot(of, 1);
    a.guess = dot(first, v.guess) > 0.5;
    a.wire = by_wire(dot(first, v.far));
    of = abs(v.ax - at.x) < near.x && abs(v.ay - at.y) < near.y && abs(v.bx - at.z) < near.x && abs(v.by - at.w) < near.y ? of : 0;
    of /= max(dot(of, 1), 1e-6);
    a.from = float4(dot(of, v.ax), dot(of, v.ay), dot(of, v.bx), dot(of, v.by));
    a.t = dot(of, v.t);
    return a;
}

#if PASS == 17
// One surface at a pixel: what is read of it, asked for before anything of it is needed
struct Asked {
    Five near;
    float3 other;
    float4 arms;
    float t;
    bool still;
};

Asked ask(Layer l, float2 uv, float2 ONE)
{
    Asked o;
    float4 way = l.from * g_shown.xyxy;
    float t = l.t;
    float wa = (1 - t) * inside(uv + l.from.xy), wb = t * inside(uv + l.from.zw);
    if (wa + wb > 1e-4) t = wb / (wa + wb);
    // (what stands still in the picture is read as it is)
    o.still = all(abs(way) < 0.02);
    way = o.still ? 0 : way;
    bool of_now = t < 0.5;
    way = of_now ? way : way.zwxy;
    Fine r = fine(uv * g_shown + way.xy, -CUBIC * (1 + GAIN * min(t, 1 - t) / max(t, 1 - t)), ONE);
    float2 beside = uv + way.zw * ONE;
    o.arms = r.arms;
    o.t = t;
    [branch] if (of_now) {
        o.near = five(t_now, r);
        o.other = t_before.SampleLevel(s_linear, beside, 0).rgb;
    } else {
        o.near = five(t_before, r);
        o.other = t_now.SampleLevel(s_linear, beside, 0).rgb;
    }
    return o;
}

// apart: how much the two pictures differ in it
float3 made_of(Asked o, out float apart)
{
    float3 c = of_five(o.near, o.arms);
    apart = !o.still && min(o.t, 1 - o.t) > 0.005 ? dot(abs(o.other - c), 1.0 / 3) : 0;
    return o.t < 0.5 ? lerp(c, o.other, o.t) : lerp(o.other, c, o.t);
}

float3 guessed(Layer l, float2 uv)
{
    float t = l.t, wa = (1 - t) * inside(uv + l.from.xy), wb = t * inside(uv + l.from.zw);
    if (wa + wb > 1e-4) t = wb / (wa + wb);
    return lerp(soft(t_now, uv + l.from.xy), soft(t_before, uv + l.from.zw), t);
}

// The four around it, of one surface or two: each surface is painted whole, the nearer over the farther by as much as it covers
void uneven(int2 p, float2 f, Four v)
{
    float2 ONE = 1 / float2(g_shown), uv = (p + 0.5) * ONE;
    float4 far = v.far,
        w = float4((1 - f.x) * f.y, f.x * f.y, f.x * (1 - f.y), (1 - f.x) * (1 - f.y)), there = w > 0.001 ? far : 0;
    float edge = max(max(there.x, there.y), max(there.z, there.w)) * (1 - APART);
    float4 behind = far >= edge ? 0 : w;
    bool two = any(behind > 0.002);
    Layer front = layer(v, w - behind), back = (Layer)0;
    Asked a = ask(front, uv, ONE), b = (Asked)0;
    [branch] if (two) {
        back = layer(v, behind);
        b = ask(back, uv, ONE);
    }
    float apart, none;
    float3 made = made_of(a, apart);
    [branch] if (front.guess) {
        made = guessed(front, uv);
        apart = 0;
    }
    if (MATTE && front.wire && two) front.part *= 1 - 0.95 * smoothstep(0.03, 0.12, apart);
    made *= front.part;
    float whole = front.part;
    [branch] if (two) {
        float3 c = made_of(b, none);
        [branch] if (back.guess) c = guessed(back, uv);
        made += back.part * c;
        whole += back.part;
    }
    made /= max(whole, 1e-4);
    // (Nothing was painted, or no number: the newer picture as it is.)
    [branch] if (whole < 0.01 || !sound(float4(made, whole), 1e4)) made = t_now.SampleLevel(s_linear, uv, 0).rgb;
    o_made[NonUniformResourceIndex(s_n)][p] = float4(saturate(made), 1);
}
#endif

#if PASS == 16

Texture2D<uint> t_look : register(t4);             // what the four of the grid around a pixel ask of it (pass 15)

float3 of_two(bool of_now, float2 a, float2 b, float k, float t, float2 ONE)
{
    float3 c;
    Fine r = fine(of_now ? a : b, k, ONE);
    [branch] if (of_now) c = lerp(of_five(five(t_now, r), r.arms), t_before.SampleLevel(s_linear, b * ONE, 0).rgb, t);
    else c = lerp(t_now.SampleLevel(s_linear, a * ONE, 0).rgb, of_five(five(t_before, r), r.arms), t);
    return c;
}

// The even pieces, all pictures of a pixel in one go. (What is uneven is pass 13's.) Most pixels have nothing to ask but where they
// are read, and what is asked for nothing costs most here: each branch as much as ten steps
[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    float2 ONE = 1 / float2(g_shown), middle = p + 0.5, uv = middle * ONE;
    uint look = t_look.Load(int3(max(int2(floor(on_grid(p))), 0), 0)), n;
    [branch] if (look < 32) {
        [loop] for (n = 0; n < g_count; n++) [branch] if ((look >> n & 1) == 0) {
            float t = kept(g_shares[n].x);
            float4 from = t_from.SampleLevel(s_linear, float3(uv, n), 0) * g_shown.xyxy;
            // (what stands still in the picture is read as it is)
            from = all(abs(from) < 0.02) ? 0 : from;
            float3 c = of_two(t < 0.5, middle + from.xy, middle + from.zw, -CUBIC * (1 + GAIN * min(t, 1 - t) / max(t, 1 - t)), t, ONE);
            o_made[n][p] = float4(saturate(c), 1);
        }
    } else {
        [loop] for (n = 0; n < g_count; n++) [branch] if ((look >> n & 1) == 0) {
            float t = kept(g_shares[n].x);
            float4 from = t_from.SampleLevel(s_linear, float3(uv, n), 0);
            if (look >> n & 32) t = t_side.SampleLevel(s_linear, float3(uv, n), 0).y;
            float wa = (1 - t) * inside(uv + from.xy), wb = t * inside(uv + from.zw);
            if ((look & NEAR_THE_EDGE) && wa + wb > 1e-4) t = wb / (wa + wb);
            from *= g_shown.xyxy;
            from = all(abs(from) < 0.02) ? 0 : from;
            float3 c = of_two(t < 0.5, middle + from.xy, middle + from.zw, -CUBIC * (1 + GAIN * min(t, 1 - t) / max(t, 1 - t)), t, ONE);
            o_made[n][p] = float4(saturate(c), 1);
        }
    }
}

#else

Texture2D<uint> t_look : register(t4);
Buffer<uint> t_cells : register(t5);        // the 8 x 8 cells of the grid with uneven pieces among them (pass 15)

// The first pixel whose four of the grid are the cell c's or a later one's
int2 first_of(int2 c)
{
    int2 q = ceil((c + 0.5) * (g_shown / float2(g_drawn)) - 0.5);
    // (the last digit as pass 12 has it)
    q += on_grid(q) < c ? 1 : 0;
    q -= on_grid(q - 1) >= c ? 1 : 0;
    return c > 0 ? min(q, int2(g_shown)) : 0;
}

// What a tile's cells have to paint, two in a number: the pixel from the tile's first on, seven bits across and seven down, and the picture.
// (Small, or few groups go at once: three by three pixels of each cell, and the group goes through all of them in as many rounds)
#define ROOM (64 * 9 * 3 / 2)
groupshared uint many;
groupshared uint rest[ROOM];

// The uneven pieces of a tile: its threads find them, and then share them out evenly
[numthreads(8, 8, 1)]
void main(uint3 number : SV_GroupID, uint3 in_group : SV_GroupThreadID, uint l : SV_GroupIndex)
{
    uint tile = t_cells[number.x], odd = 0, k, n;
    int2 cell = int2(tile & 0xFFFF, tile >> 16) * 8, base = first_of(cell), c = cell + in_group.xy, lo = first_of(c), hi = first_of(c + 1);
    if (all(c < int2(g_drawn))) odd = t_look.Load(int3(c, 0)) & 31;
    // (The first cell of a side has the pixels ahead of its middle too, half as many again)
    float2 each = g_shown / float2(g_drawn);
    uint2 rounds = ((cell == 0 ? uint2(1.5 * each + 0.501) : uint2(ceil(each - 1e-5))) + 2) / 3;
    uint2 round = 0;
    [loop] do {
        if (l == 0) many = 0;
        [loop] for (k = l; k < ROOM; k += 64) rest[k] = 0;
        GroupMemoryBarrierWithGroupSync();
        int2 from = lo + 3 * round, size = min(hi - from, 3);
        [branch] if (odd && all(size > 0)) {
            uint e, bits = odd;
            InterlockedAdd(many, size.x * size.y * countbits(odd), e);
            [loop] for (; bits; bits &= bits - 1) {
                n = firstbitlow(bits);
                for (k = 0; k < uint(size.x * size.y); k++) {
                    int2 q = from - base + int2(k % size.x, k / size.x);
                    InterlockedOr(rest[e >> 1], (q.x | q.y << 7 | n << 14) << (e & 1) * 16);
                    e++;
                }
            }
        }
        GroupMemoryBarrierWithGroupSync();
        uint all_of_them = many;
        [loop] for (k = l; k < all_of_them; k += 64) {
            uint e = rest[k >> 1] >> (k & 1) * 16;
            take(e >> 14 & 3);
            int2 q = base + int2(e & 127, e >> 7 & 127);
            float2 g = on_grid(q);
            int2 of = max(int2(floor(g)), 0);
            uneven(q, max(g - of, 0), four(of));
        }
        GroupMemoryBarrierWithGroupSync();
        round = round.x + 1 < rounds.x ? uint2(round.x + 1, round.y) : uint2(0, round.y + 1);
    } while (round.y < rounds.y);
}

#endif

#endif
