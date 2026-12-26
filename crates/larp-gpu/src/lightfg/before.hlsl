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
//@ tex outer  rg8     drawn
//@ tex thrown r32u    drawn    clear
//@ tex found  rgba16f drawn
//@ tex off    rg16f   drawn
//@ tex from   rgba16f drawn
//@ tex side   rg16f   drawn
//@ tex dim    rgba8   drawn
//@ pass 0  first drawn    : depth vectors                                            : thing way
//@ pass 1  first drawn/2  : thing thing.was way                                      : mover spot
//@ pass 2  pair  drawn/16 : mover spot                                               : near
//@ pass 3  pair  drawn    : thing thing.was way mover                                : back
//@ pass 4  pair  drawn/16 : thing thing.was way back                                 : went
//@ pass 5  pair  drawn/16 : went mover.was                                           : since
//@ pass 6  pair  drawn    : thing thing.was way mover mover.was back since           : going gone rim outer
//@ pass 7  pair  drawn/2  : now was thing thing.was going near votes.was             : votes
//@ pass 8  pair  drawn/16 : near votes                                               : cast
//@ pass 9  each  drawn    : thing thing.was going gone outer                         : thrown
//@ pass 10 each  drawn    : thrown thing thing.was going gone                        : found off
//@ pass 11 each  drawn    : now was found off thing thing.was cast rim               : from side dim
//@ pass 12 each  shown    : now was from side dim                                    : made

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
                                      //      8: no light is mended (pass 11); 16: shade is laid without a vote for it too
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
#ifndef MOVER_LIGHT
#define MOVER_LIGHT 0
#endif
#ifndef BOTH
#define BOTH 1
#endif
#ifndef RELIGHT
#define RELIGHT 1
#endif
#ifndef BESIDE
#define BESIDE 1
#endif
#ifndef SHADE
#define SHADE 0.3       // how much darker (e to this) a shadow is at the least: paint on a road differs by less
#endif
#ifndef RIM
#define RIM 0.0         // drawn pixels: how far from a nearer thing's edge a place is read that only the picture with that edge shows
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
#ifndef AGREE
#define AGREE 0.12
#endif
#ifndef VOTES
#define VOTES 0.3
#endif
#ifndef REACH
#define REACH 6.0       // metres: how far from a mover its shadow is looked for
#endif
#ifndef APART
#define APART 0.06      // two surfaces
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

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, end = int2(g_told) - 1;
    if (any(id.xy >= g_drawn)) return;
    uint2 mid = (2 * id.xy + 1) * g_told / (2 * g_drawn);
    int2 lo = int2(id.xy * g_told / g_drawn) - 1, hi = ((id.xy + 1) * g_told + g_drawn - 1) / g_drawn;
    int2 at = mid;
    float best = t_depth.Load(int3(at, 0));
    for (int y = lo.y; y <= hi.y; y++) for (int x = lo.x; x <= hi.x; x++) {
        int2 q = clamp(int2(x, y), 0, end);
        float d = t_depth.Load(int3(q, 0));
        if (d > best + 1e-9) {
            best = d;
            at = q;
        }
    }
    // (a pixel more than the nearest reaches: the picture has their edge soft)
    float ends = best;
    static const int2 beside[4] = { int2(2, 0), int2(-2, 0), int2(0, 2), int2(0, -2) };
    [unroll] for (int k = 0; k < 4; k++) ends = max(ends, t_depth.Load(int3(clamp(int2(mid) + beside[k], 0, end), 0)));
    if (ends > 0.99999) {
        o_thing[p] = LID;
        o_way[p] = 0;
        return;
    }
    float i = max(best / g_near, 1e-5);
    float2 uv = (at + 0.5) / g_told - g_jitter, told = t_vectors.Load(int3(at, 0)), way = told * g_vectors,
        own = way - (through(g_to_was, uv, i, 0).xy - uv);
    // (-10000: the title tells no way.)
    bool moves = length(own * g_drawn) > OWN && all(isfinite(own)) && all(abs(told) < 9000);
    float2 here = middle(p, g_jitter);
    o_thing[p] = moves ? -i : i;
    o_way[p] = moves ? way : through(g_to_was, here, i, 0).xy - here;
}

#endif

#if PASS == 1

// of each 16 x 16: how what moves by itself there moved since the older frame (what most of its pixels agree on), in now's
// terms, and how much of the tile it is
Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float2> t_way : register(t2);
RWTexture2D<float4> o_mover : register(u0);
RWTexture2D<float4> o_spot : register(u1);
groupshared float4 s[64];
groupshared float2 z[64];
groupshared float2 stand[64];
groupshared uint most;

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 tile : SV_GroupID, uint l : SV_GroupIndex)
{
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

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, tiles = (g_drawn + 15) / 16u;
    if (any(p >= tiles)) return;
    float i = t_spot.Load(int3(p, 0)).y;
    float3 here = stands((p + 0.5) / tiles, i);
    float best = REACH;
    float4 o = 0;
    [loop] for (int y = -14; y <= 14; y++) [loop] for (int x = -14; x <= 14; x++) {
        int2 q = p + int2(x, y);
        if (any(q < 0) || any(q >= tiles)) continue;
        float4 a = t_spot.Load(int3(q, 0));
        if (a.x <= 0) continue;
        float d = length(stands((q + 0.5) / tiles, a.x) - (i > 0 ? here : stands((p + 0.5) / tiles, a.x)));
        if (d < best) {
            best = d;
            o = float4(t_mover.Load(int3(q, 0)).xyz, a.x);
        }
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

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (any(id.xy >= (g_drawn + 15) / 16u)) return;
    float4 by[ACROSS * ACROSS];
    float like[ACROSS * ACROSS];
    float far = 0, all_of = 0;
    int k, j, most = 0, best = 0;
    [loop] for (k = 0; k < ACROSS * ACROSS; k++) {
        by[k] = 0;
        like[k] = 0;
        int2 p = id.xy * 16 + int2((uint)k % ACROSS, (uint)k / ACROSS) * 3;
        if (any(p >= int2(g_drawn))) continue;
        float was = -t_was.Load(int3(p, 0));
        if (was <= 0) continue;
        far += was;
        all_of++;
        uint n = t_back.Load(int3(p, 0)) & 0x1FFFFF;
        if (!n) continue;
        int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
        float i = abs(t_thing.Load(from)), then = 1 / was;
        float2 uv = middle(from.xy, g_jitter), to = uv + t_way.Load(from);
        by[k] = float4(to * then - mul(float4(uv, 1, i), g_to_was).xy / i, then - mul(float4(uv, 1, i), g_to_was).z / i, 1);
        like[k] = 0.015 * then + 0.01;
    }
    [loop] for (k = 0; k < ACROSS * ACROSS; k++) {
        int same = 0;
        if (by[k].w > 0) [loop] for (j = 0; j < ACROSS * ACROSS; j++)
            same += by[j].w > 0 && abs(by[j].z - by[k].z) < like[k];
        if (same > most) {
            most = same;
            best = k;
        }
    }
    float4 sum = 0;
    if (most > 0) [loop] for (j = 0; j < ACROSS * ACROSS; j++)
        if (by[j].w > 0 && abs(by[j].z - by[best].z) < like[best]) sum += by[j];
    float4 o = float4(0, 0, 0, -far / max(all_of, 1));
    if (sum.w > 0) o = float4(turned(sum.xyz / sum.w, g_to_now), -o.w);
    o_went[id.xy] = sound(o, 60000) ? o : 0;
}

#endif

#if PASS == 5

// and where now shows none of it (it has left the picture, or something nearer hides it): as the closest of the same thing
// went that now still shows. w 0: nothing tells
Texture2D<float4> t_went : register(t0);
Texture2D<float4> t_mover_was : register(t1);
RWTexture2D<float4> o_since : register(u0);
#define ROUND 6         // tiles: so far around each is asked, and every second one more than twice as far

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, tiles = (g_drawn + 15) / 16u;
    if (any(p >= tiles)) return;
    float4 own = t_went.Load(int3(p, 0)), sum = 0;
    [branch] if (own.w < 0) {
        float4 m = t_mover_was.Load(int3(p, 0));
        [unroll] for (int every = 1; every <= 2; every++) {
            int most = every == 1 ? ROUND : ROUND + 2;
            [loop] for (int y = -most; y <= most; y++) [loop] for (int x = -most; x <= most; x++) {
                int2 o = int2(x, y) * every, q = p + o;
                if (any(q < 0) || any(q >= tiles) || every == 2 && all(abs(o) <= ROUND)) continue;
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
RWTexture2D<unorm float2> o_outer : register(u3);
static int2 end;
// right beside something nearer a picture's colours are half that thing's: which way leads away from it (0: nothing nearer
// there)
float2 away(Texture2D<float> t, int2 p)
{
    float i = abs(t.Load(int3(p, 0))) * (1 + TOL) + 0.001;
    float2 o = 0;
    static const int2 to[8] = { int2(RING, 0), int2(-RING, 0), int2(0, RING), int2(0, -RING), int2(1, 1), int2(-1, -1),
        int2(1, -1), int2(-1, 1) };
    [unroll] for (int k = 0; k < 8; k++) if (abs(t.Load(int3(clamp(p + to[k], 0, end), 0))) > i) o -= to[k];
    return any(o != 0) ? normalize(o) : 0;
}

// a thing's outermost pixels: what lies behind it is beside them, and in their colours
float outermost(Texture2D<float> t, int2 p)
{
    float i = abs(t.Load(int3(p, 0))) * (1 - BEHIND);
    static const int2 to[8] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1), int2(1, 1), int2(-1, -1), int2(1, -1),
        int2(-1, 1) };
    [unroll] for (int k = 0; k < 8; k++) if (abs(t.Load(int3(clamp(p + to[k], 0, end), 0))) < i) return 1;
    return 0;
}

float covered(Texture2D<float> t, float2 uv, float2 jitter, float i, out float nearest)
{
    float2 g = (uv + jitter) * g_drawn - 0.5;
    int2 b = floor(g);
    float2 f = g - b;
    float hid = 0;
    nearest = 0;
    for (int k = 0; k < 4; k++) {
        int2 o = int2(k & 1, k >> 1);
        float j = abs(t.Load(int3(clamp(b + o, 0, end), 0)));
        float2 w = lerp(1 - f, f, o);
        hid += w.x * w.y * (j > i * (1 + TOL) + 0.001);
        nearest = max(nearest, j);
    }
    return hid;
}

float metres(Texture2D<float> t, float2 uv, float2 jitter)
{
    return 1 / max(abs(t.Load(int3(clamp(int2((uv + jitter) * g_drawn), 0, end), 0))), 1e-5);
}

// Where in now the thing at uv of the older frame is (pixel p, 1 / metres i), by the pixels of now that came from it or
// from beside it. What now shows no longer has gone round the thing's edge (gone_round: so many pixels from what it still
// shows): there it is, at the edge
bool came(int2 p, float2 uv, float i, out float3 q, out float gone_round)
{
    static const int2 to[8] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1), int2(1, 1), int2(-1, -1), int2(1, -1),
        int2(-1, 1) };
    static const int far[11] = { 1, 2, 3, 4, 6, 8, 11, 15, 20, 27, 36 };
    float3 sum = 0;
    float all_of = 0;
    q = 0;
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
        all_of += w;
        gone_round = min(gone_round, px);
        if (k == 0) break;
        k = last;
    }
    if (all_of == 0) return false;
    q = sum / all_of;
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
    float i = t_thing.Load(int3(p, 0));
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
        if (NEWER && n < (1 - PASSED) / q.z - 0.001) open = 0;
    }
    float was = t_was.Load(int3(p, 0));
    o_going[p] = ends ? float4(0, 0, LID, lid(was)) : q.z > 0.02 ? float4(q.xy - uv, 1 / q.z, open) : float4(0, 0, 0, -1);
    i = was;
    uv = middle(p, g_jitter_was);
    float edge = 0;
    bool by_pixel = false;
    if (i > 0) q = through(g_to_now, uv, i, 0);
    else by_pixel = came(p, uv, -i, q, edge);
    [branch] if (i <= 0 && !(by_pixel && edge < 1)) {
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
            !(covered(t_thing, q.xy, g_jitter, 1 / q.z, n) > 0.5 && n > (1 + OTHER) / q.z);
        if (by_pixel) q = beside;
    }
    float there = 0;
    bool passed = false;
    if (within(q)) {
        there = 1 - covered(t_thing, q.xy, g_jitter, 1 / q.z, n);
        passed = n < (1 - PASSED) / q.z - 0.001;
    }
    o_gone[p] = q.z > 0.02 ?
        float4(q.xy - uv, 1 / q.z, passed ? 0 : 0.5 + 0.5 * there * (by_pixel ? saturate(3 - edge) : 1)) : 0;
    if (lid(was)) o_gone[p] = float4(0, 0, LID, ends);
    o_rim[p] = float4(away(t_thing, p), away(t_was, p)) * 0.5 + 0.5;
    o_outer[p] = float2(outermost(t_thing, p), outermost(t_was, p));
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
            float d = dot(abs(c - stays) - abs(c - goes), 1.0 / 3);
            v[l] = float2(max(d - 0.04, 0), max(-d - 0.04, 0));
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (l) return;
    float2 sum = 0;
    for (uint k = 0; k < 64; k++) sum += v[k];
    o_votes[tile.xy] = sum + 0.6 * t_votes.Load(int3(tile.xy, 0));  // frames before have a say too, less and less
}

#endif

#if PASS == 8

// near again, its w under 0 where no light goes with the mover
Texture2D<float4> t_near : register(t0);
Texture2D<float2> t_votes : register(t1);
#ifndef FAR
#define FAR 22          // tiles
#endif
RWTexture2D<float4> o_cast : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy, tiles = (g_drawn + 15) / 16u;
    if (any(p >= tiles)) return;
    float4 n = t_near.Load(int3(p, 0));
    float2 sum = 0;
    [branch] if (n.w > 0) [loop] for (int y = -FAR; y <= FAR; y += 2) [loop] for (int x = -FAR; x <= FAR; x += 2) {
        int2 q = p + int2(x, y);
        if (all(q >= 0) && all(q < tiles)) sum += 4 * t_votes.Load(int3(q, 0));
    }
    o_cast[p] = float4(n.xyz, sum.x > VOTES * sum.y && sum.x > 0.5 ? n.w : -n.w);
}

#endif

#if PASS == 9

Texture2D<float> t_thing : register(t0);
Texture2D<float> t_was : register(t1);
Texture2D<float4> t_going : register(t2);
Texture2D<float4> t_gone : register(t3);
Texture2D<float2> t_outer : register(t4);
RWTexture2D<uint> o_thrown : register(u0);
// larger: how many times nearer it is there than where it is seen. What lies flat grows by the square of it from top to
// bottom
void put(float2 to, uint k, float larger, float2 apart)
{
    float2 size = max(clamp(float2(larger, larger * larger), 1, 3), apart), q = to * g_drawn - 0.5;
    int2 lo = ceil(q - size * 0.5), hi = min(int2(ceil(q + size * 0.5)) - 1, int2(g_drawn) - 1);
    for (int y = max(lo.y, 0); y <= hi.y; y++) for (int x = max(lo.x, 0); x <= hi.x; x++)
        InterlockedMax(o_thrown[int2(x, y)], k);
}

// how far from this pixel those beside it come to lie, when they are of the same surface
float2 spread(Texture2D<float4> t, int2 p, float4 g, float share)
{
    float2 o = 1;
    static const int2 to[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
    [unroll] for (int k = 0; k < 4; k++) {
        int2 n = p + to[k];
        if (any(n < 0) || any(n >= int2(g_drawn))) continue;
        float4 h = t.Load(int3(n, 0));
        float2 by = abs(to[k] + (h.xy - g.xy) * g_drawn * share);
        if (h.w >= 0 && h.z > 0 && abs(h.z - g.z) < 0.03 * g.z && all(by <= SPREAD)) o = max(o, by);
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
    float2 uv = middle(p, g_jitter), off = 0, apart = 1;
    if (i < 0 && SPREAD > 1) apart = spread(t_going, p, g, g_share);
    if (lid(i)) off = g_jitter;
    i = abs(i);
    float2 yields = 1 - YIELD * t_outer.Load(int3(p, 0));
    float there = lerp(i, g.z, g_share);
    if (g.w >= 0) put(uv + g.xy * g_share + off, key(there * yields.x, 1, p), there / i, apart);
    g = t_gone.Load(int3(p, 0));
    if (g.w <= 0) return;
    i = t_was.Load(int3(p, 0));
    uv = middle(p, g_jitter_was);
    apart = 1;
    if (i < 0 && SPREAD > 1) apart = spread(t_gone, p, g, 1 - g_share);
    if (lid(i)) uv += g_jitter_was;
    there = lerp(g.z, abs(i), g_share);
    put(uv + g.xy * (1 - g_share), key(there * LESS * yields.y, 0, p), there / abs(i), apart);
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
RWTexture2D<float4> o_found : register(u0);
RWTexture2D<float2> o_off : register(u1);
static int2 end;
#define HOLE 8

struct Seen
{
    float2 way;
    float i;
    float open;
    float2 off;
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

Seen seen(uint k, int2 p)
{
    uint n = k & 0x1FFFFF;
    int3 from = int3(n % g_drawn.x, n / g_drawn.x, 0);
    bool of_now = (k >> 21) & 1;
    Seen v;
    float i = of_now ? t_thing.Load(from) : t_was.Load(from);
    float4 g = of_now ? t_going.Load(from) : t_gone.Load(from);
    // the way where this pixel really lies in that picture, between its pixels
    float2 there = (p + 0.5) / g_drawn - g.xy * (of_now ? g_share : 1 - g_share) + (of_now ? g_jitter : g_jitter_was);
    float4 h = of_now ? t_going.SampleLevel(s_linear, there, 0) : t_gone.SampleLevel(s_linear, there, 0);
    if (abs(h.z - g.z) < 0.03 * g.z && all(abs(h.xy - g.xy) * g_drawn < 2)) g = float4(h.xyz, min(h.w, g.w + 0.5));
    v.way = of_now ? g.xy : -g.xy;
    v.moves = i < 0;
    v.i = lerp(abs(i), g.z, of_now ? g_share : 1 - g_share);
    v.open = of_now ? g.w : -1 - saturate(g.w * 2 - 1);
    v.off = 0;
    return v;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    end = int2(g_drawn) - 1;
    if (any(p > end)) return;
    uint c = at(p);
    int d;
    // a crack: things of one distance on two opposite sides and something farther, or nothing, between them
    uint front = 0;
    static const int2 across[4] = { int2(1, 0), int2(0, 1), int2(1, 1), int2(1, -1) };
    for (d = 0; d < 4; d++) {
        uint a = at(p - across[d]), b = at(p + across[d]);
        if (a && b && abs(near(a) - near(b)) < 6 && min(near(a), near(b)) > near(c) + 4) front = max(front, max(a, b));
    }
    if (!front) for (d = 0; d < 4; d++) {
        // (what moves by itself is drawn larger where it comes nearer or turns to us)
        uint a = at(p - across[d]), b = at(p + across[d]);
        if (near(a) <= near(c) + 4) a = at(p - 2 * across[d]);
        if (near(b) <= near(c) + 4) b = at(p + 2 * across[d]);
        if (a && b && abs(near(a) - near(b)) < 6 && min(near(a), near(b)) > near(c) + 4 && moving(a) && moving(b))
            front = max(front, max(a, b));
    }
    if (front) c = front;
    [branch] if (c) {
        Seen v = seen(c, p);
        o_found[p] = float4(v.way, v.moves ? -v.i : v.i, v.open);
        o_off[p] = v.off;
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
        if (a.moves == b.moves) {
            o_found[p] = float4(lerp(a.way, b.way, t), lerp(a.i, b.i, t) * (a.moves ? -1 : 1), (a.open < 0) == (b.open < 0)
                ? lerp(a.open, b.open, t) : t < 0.5 ? a.open : b.open);
            o_off[p] = lerp(a.off, b.off, t);
            return;
        }
    }
    Seen v[8];
    int nearest = 0;
    for (d = 0; d < 8; d++) if (k[d]) {
        v[d] = seen(k[d], p + across[(uint)d >> 1] * (d & 1 ? -steps[d] : steps[d]));
        if (!v[d].moves) nearest = max(nearest, near(k[d]));
    } else v[d] = (Seen)0;
    // what ends at it goes on in it, mirrored: the closest, but not what moves by itself and not the nearest: one of them
    // made it
    float cost = 1e9;
    int take = -1;
    for (d = 0; d < 8; d++) if (k[d]) {
        float s = steps[d] * (d < 4 ? 1 : 1.414) + (v[d].moves ? 2000 : near(k[d]) > nearest - 12 ? 1000 : 0);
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
    Seen w = seen(n, m);
    if (w.moves != v[take].moves) {
        w = v[take];
        m = edge;
    }
    o_found[p] = float4(w.way, w.i, w.open - (cost < 1000 && steps[take] < 9 ? HOLE : 2 * HOLE));
    o_off[p] = w.off - float2(m - p) / g_drawn;
}

#endif

#if PASS == 11

#ifndef LOW
#define LOW 1.2         // drawn pixels
#endif
#ifndef AROUND
#define AROUND 14.0     // drawn pixels
#endif
#ifndef MARK
#define MARK 0.2        // so much lighter, or darker, all around (e to this)
#endif
#ifndef EDGE
#define EDGE 4.0        // drawn pixels: how wide a shadow's soft edge is at the most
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
RWTexture2D<unorm float4> o_dim : register(u2);

float3 low(Texture2D<float4> t, float2 uv)
{
    float2 e = LOW / g_drawn;
    return (t.SampleLevel(s_linear, uv + e * float2(0.4, 1), 0).rgb + t.SampleLevel(s_linear, uv + e * float2(-1, 0.4),
        0).rgb + t.SampleLevel(s_linear, uv + e * float2(-0.4, -1), 0).rgb +
        t.SampleLevel(s_linear, uv + e * float2(1, -0.4), 0).rgb) / 4;
}

// the darkest and the brightest a little round about
void range(Texture2D<float4> t, float2 uv, out float3 least, out float3 most)
{
    float2 e = AROUND / g_drawn;
    least = most = low(t, uv);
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

// what lies around a place: its middle, and the least and the most it is lighter than the given
float3 about(Texture2D<float4> t, float2 uv, float3 than, inout float2 between)
{
    float2 e = AROUND / g_drawn;
    float3 sum = 0;
    static const float2 to[4] = { float2(0.7, 0.7), float2(-0.7, 0.7), float2(-0.7, -0.7), float2(0.7, -0.7) };
    [unroll] for (int k = 0; k < 4; k++) {
        float3 c = t.SampleLevel(s_linear, uv + e * to[k], 0).rgb;
        float l = lighter(c, than);
        between = float2(min(between.x, l), max(between.y, l));
        sum += c / 4;
    }
    return sum;
}

float3 darkest(Texture2D<float4> t, float2 uv)
{
    float2 e = EDGE / g_drawn;
    return min(min(low(t, uv + e * float2(1, 0)), low(t, uv - e * float2(1, 0))),
        min(low(t, uv + e * float2(0, 1)), low(t, uv - e * float2(0, 1))));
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

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    if (any(p >= int2(g_drawn))) return;
    float4 f = t_found.Load(int3(p, 0));
    float2 uv = (p + 0.5) / g_drawn, off = t_off.Load(int3(p, 0));
    bool hole = f.w < -3, large = f.w < -HOLE - 3, moves = f.z < 0;
    if (hole) f.w += large ? 2 * HOLE : HOLE;
    float2 a = -f.xy * g_share - off, b = f.xy * (1 - g_share) - off;
    float now_open = f.w >= 0 ? 1 : -1 - f.w, was_open = f.w >= 0 ? f.w : 1;
    float2 rim = 1.5 / g_drawn;
    now_open *= all(uv + a > rim) && all(uv + a < 1 - rim);
    was_open *= all(uv + b > rim) && all(uv + b < 1 - rim);
    int3 top = int3(g_drawn.x / 2, 0, 0);
    bool bars = !lid(f.z) && (lid(t_thing.Load(top)) || lid(t_was.Load(top)));
    float bar_now = 0, bar_was = 0;
    [branch] if (bars) {
        bar_now = bar(t_thing);
        bar_was = bar(t_was);
        ashore(bar_now, uv, a, now_open);
        ashore(bar_was, uv, b, was_open);
    }
    float3 dim = 1;
    if (now_open + was_open < 0.05 && !hole) hole = large = true;
    float2 off_now = t_rim.SampleLevel(s_linear, uv + a + g_jitter, 0).xy * 2 - 1,
        off_was = t_rim.SampleLevel(s_linear, uv + b + g_jitter_was, 0).zw * 2 - 1;
    float2 says = float2(1 - g_share, g_share) * float2(now_open, was_open)
        * (1 - DIRTY * saturate(2 * float2(length(off_now), length(off_was)) - 0.3));
    float t = says.x + says.y > 1e-4 ? says.y / (says.x + says.y) : g_share;
    if (t < 0.1) a += off_now * RIM / g_drawn;
    else if (t > 0.9) b += off_was * RIM / g_drawn;
    float3 by = 0, back = 0;
    bool more = f.z != 0 && !lid(f.z) && (!hole || large), told = true;
    if (!moves) {
        float4 n = t_cast.Load(int3(p / 16u, 0));
        told = n.w > 0;
        more = more && n.w != 0 && abs(1 / abs(n.w) - 1 / f.z) < REACH;
        if (more) {
            back = n.xyz;
            by = turned(back, g_to_was);
        }
    }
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
            x = at - way * g_share;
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
        } else if (told ? on_now || on_was : on_now && on_was) {
            float3 n1 = low(t_now, uv + a), w1 = low(t_before, uv + b), n2 = low(t_now, uv + a2),
                w2 = low(t_before, uv + b2), guide = lerp(n2, w2, t2);
            float apart = on_now && on_was ? length(n2 - w2) : 0.05;
            // where the edges round about do not tell that light goes with the mover, what one picture alone shows still
            // can, and light that has changed on its place
            bool both = min(now_open, was_open) > 0.5, goes = told || !both || abs(lighter(n1, w1)) > SHADE;
            if (goes && both && (moves ? MOVER_LIGHT : BOTH)) {
                float3 d = w1 - n1;
                float l = length(d);
                t = lerp(t, saturate(dot(guide - n1, d) / max(l * l, 1e-5)), smoothstep(0.03, 0.08, l)
                    * (1 - smoothstep(0.35, 0.8, apart / max(l, 1e-3))));
            }
            // a shadow's corner can pass over a place between two pictures that both have it lit
            float3 own = both ? lerp(n1, w1, t) : now_open > was_open ? n1 : w1;
            if (goes && !moves && RELIGHT && !(g_flags & 8) && (!both || dot(abs(guide - own), 1.0 / 3) > 0.08)) {
                bool of_now = both ? t < 0.5 : now_open > was_open;
                float3 r, least, most;
                float o;
                if (of_now) {
                    r = through(g_to_was, uv + a, abs(thing_at(t_thing, uv + a, g_jitter)), by);
                    o = thing_at(t_was, r.xy, g_jitter_was);
                    range(t_before, r.xy, least, most);
                } else {
                    r = through(g_to_now, uv + b, abs(thing_at(t_was, uv + b, g_jitter_was)), -back);
                    o = thing_at(t_thing, r.xy, g_jitter);
                    range(t_now, r.xy, least, most);
                }
                float3 lay = o > 0 ? clamp(own, least, most) : own;
                bool ok = o != 0 && r.z > 0;
                [branch] if (on_now && on_was && apart > AGREE) {
                    // the two differ by a mark on the ground, not by a shadow, where all around both is lighter than here,
                    // or all darker: the one without it counts
                    float2 between = float2(9, -9);
                    float3 mid_now = about(t_now, uv + a2, lay, between), mid_was = about(t_before, uv + b2, lay, between);
                    if (between.x > MARK || between.y < -MARK) {
                        bool plain = length(n2 - mid_now) < length(w2 - mid_was);
                        guide = plain ? n2 : w2;
                        t2 = plain ? 0 : 1;
                        apart = 0;
                    }
                }
                // into the shade: as much darker as the shade is there. Out of it: the lit ground from beside the mover,
                // where this is that ground at all
                float3 to2 = log((guide + 0.02) / (lay + 0.02)), apart2 = log((lay + 0.02) / (own + 0.02));
                float m = dot(to2, 1.0 / 3), sure = (ok || m > 0 && told) && all(abs(to2 - m) < 0.35) ?
                    1 - smoothstep(AGREE, 2 * AGREE, apart) : 0;
                // (What one picture alone shows is no darker for the other to tell: where nothing round about says that
                // light goes with the mover, a dark coat beside it was taken for its shade, in blocks of 16.)
                if (m < 0) {
                    if (told || both || (g_flags & 16))
                        dim = lerp(1, exp(max(to2, -2)), sure * smoothstep(SHADE, SHADE + 0.2, -m));
                } else if (sure > 0.5 && (m > SHADE || m > 0.05 &&
                    lighter(guide, of_now ? darkest(t_now, uv + a) : darkest(t_before, uv + b)) > SHADE) &&
                    all(apart2 > -0.6 * m - 0.08) && all(apart2 < m + 0.3)) {
                    a = a2;
                    b = b2;
                    t = t2;
                }
            }
        }
    }
    [branch] if (bars) {
        float of_no_use = 0;
        ashore(bar_now, uv, a, of_no_use);
        ashore(bar_was, uv, b, of_no_use);
    }
    // (Where nothing was found, or no number: the newer picture as it is.)
    if (!sound(float4(a, b), 64) || !sound(float4(dim, t), 1.5)) {
        a = b = 0;
        t = 0;
        dim = 1;
        hole = false;
    }
    o_from[p] = float4(a, b);
    o_side[p] = float2(abs(f.z), hole ? t + GUESS : t);
    o_dim[p] = float4(dim, 1);
}

#endif

#if PASS == 12

Texture2D<float4> t_now : register(t0);
Texture2D<float4> t_before : register(t1);
Texture2D<float4> t_from : register(t2);
Texture2D<float2> t_side : register(t3);
Texture2D<float4> t_dim : register(t4);
RWTexture2D<float4> o_made : register(u0);
// where neither picture shows the place, what is shown is a guess: a soft one, its lines would lead nowhere
float3 soft(Texture2D<float4> t, float2 uv)
{
    float2 e = SOFT / g_shown;
    float3 c = t.SampleLevel(s_linear, uv, 0).rgb;
    static const float2 to[6] = { float2(1, 0.2), float2(0.33, 0.97), float2(-0.67, 0.77), float2(-1, -0.2),
        float2(-0.33, -0.97), float2(0.67, -0.77) };
    [unroll] for (int k = 0; k < 6; k++) c += t.SampleLevel(s_linear, uv + e * to[k], 0).rgb;
    return c / 7;
}

#ifndef CUBIC
#define CUBIC -0.9
#endif

float3 sharp(Texture2D<float4> t, float2 uv)
{
    float2 s = g_shown, p = uv * s, c = floor(p - 0.5) + 0.5, f = p - c, g = 1 - f;
    float2 w0 = CUBIC * f * g * g, w3 = CUBIC * g * f * f, w1 = 1 + f * f * (-(CUBIC + 3) + (CUBIC + 2) * f),
        w2 = 1 - w0 - w1 - w3, w = w1 + w2;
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

float3 paint(float2 uv, float4 from, float t, bool guess)
{
    float2 a = uv + from.xy, b = uv + from.zw;
    float wa = (1 - t) * inside(a), wb = t * inside(b);
    if (wa + wb < 1e-4) {
        wa = 1 - t + 1e-3;
        wb = t + 1e-3;
    }
    t = wb / (wa + wb);
    float3 c = 0;
    [branch] if (guess) {
        if (t < 0.995) c += (1 - t) * soft(t_now, a);
        if (t > 0.005) c += t * soft(t_before, b);
        return c;
    }
    [branch] if (t < 0.995) c += (1 - t) * sharp(t_now, a);
    [branch] if (t > 0.005) c += t * sharp(t_before, b);
    return c;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    int2 p = id.xy;
    if (any(p >= int2(g_shown))) return;
    float2 uv = (p + 0.5) / g_shown, g = uv * g_drawn - 0.5;
    int2 c = floor(g);
    float2 f = g - c;
    // the four around it, of one surface or two: each surface is painted whole, the nearer over the farther by as much as
    // it covers. Places are mixed only where they are neighbours too: between two that are not lies something else
    float4 from[4];
    float2 side[4];
    float3 dim[4];
    float w[4], front = 0;
    int k;
    [unroll] for (k = 0; k < 4; k++) {
        int2 o = int2(k & 1, k >> 1), at = clamp(c + o, 0, int2(g_drawn) - 1);
        from[k] = t_from.Load(int3(at, 0));
        side[k] = t_side.Load(int3(at, 0));
        dim[k] = t_dim.Load(int3(at, 0)).rgb;
        float2 s = lerp(1 - f, f, o);
        w[k] = s.x * s.y;
        if (w[k] > 0.001) front = max(front, side[k].x);
    }
    float3 made = 0;
    float whole = 0;
    front *= 1 - APART;
    [unroll] for (int layer = 0; layer < 2; layer++) {
        float4 at = 0;
        float most = 0.002, part = 0, guess = 0;
        [unroll] for (k = 0; k < 4; k++) if ((side[k].x >= front) == (layer == 0)) {
            part += w[k];
            if (w[k] > most) {
                most = w[k];
                at = from[k];
                guess = side[k].y;
            }
        }
        [branch] if (part > 0.002 && most > 0.002) {
            float4 n = 0;
            float3 d = 0;
            float t = 0, sum = 0;
            bool guessed = guess > GUESS - 0.5;
            [unroll] for (k = 0; k < 4; k++)
                if ((side[k].x >= front) == (layer == 0) && all(abs(from[k] - at) * g_drawn.xyxy < NEIGHBOURS)) {
                n += w[k] * from[k];
                d += w[k] * dim[k];
                t += w[k] * (side[k].y > GUESS - 0.5 ? side[k].y - GUESS : side[k].y);
                sum += w[k];
            }
            [branch] if (sum > 0) {
                made += part * paint(uv, n / sum, t / sum, guessed) * d / sum;
                whole += part;
            }
        }
    }
    made /= max(whole, 1e-4);
    // (Nothing was painted, or no number: the newer picture as it is.)
    [branch] if (whole < 0.01 || !sound(float4(made, whole), 1e4)) made = t_now.SampleLevel(s_linear, uv, 0).rgb;
    o_made[p] = float4(saturate(made), 1);
}

#endif
