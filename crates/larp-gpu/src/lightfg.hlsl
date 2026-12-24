// TENSOR: a picture part of the way between two of the title's, made of both, of the title's own motion vectors and of its depth
// (lightfg.rs). Three compute programs (cs_5_0, entry "main", /D PASS=0|1|2). The bench tries them outside of the game on
// recorded frames, so nothing here knows of the layer.
//
// The newer picture is "now", the older one "was". A thing at uv p in now was at p + m in was (m: the title's vector times
// g_vectors); in the made picture it is at p + m * g_share (1/2 half way; 2/3 and 1/3 where two are made). A pixel x of
// that picture takes now at x - m * g_share and was at x + m * (1 - g_share), each only where nothing nearer stood before it. The pictures are not shifted by the title's jitter, its depth
// and vectors are: the scene at uv p is texel (p + jitter) * size of those.
//
//   PASS 0, groups (g_drawn + 7) / 8: every drawn pixel is thrown to its place half way, the nearest thing wins.
//     t0 depth of now (g_drawn, one float channel)      u0 field   R32_UINT   g_field   cleared to 0 before each PASS 0
//     t1 vectors of now (g_vectors_size, two floats)    u1 solid   R16_FLOAT  g_drawn   kept: "solid was" of the next pair
//     t2 solid of was, t3 moved of was                  u2 moved   R16G16_FLOAT g_drawn kept as solid is: the way of each pixel
//                                                       u3 left    R32_UINT   g_field   cleared as field is
//   PASS 1, groups (g_field + 7) / 8: the nearest and the farthest thing around each place of the field, its holes filled.
//     t0 field, t1 solid of now, t2 vectors,            u0 front   R16G16B16A16_FLOAT  g_field
//     t3 solid of was, t4 left, t5 moved of was         u1 back    R16G16B16A16_FLOAT  g_field
//   PASS 2, groups (g_shown + 7) / 8: the picture.
//     t0 now, t1 was (g_shown)                          u0 made (g_shown, any UNORM or FLOAT colour format, alpha 1)
//     t2 front, t3 back, t4 solid of now, t5 solid of was, t6 vectors, t7 moved of was
//   s0 point, s1 linear, both clamped; b0 the 80 bytes below, the same for the three.
// Two solids take turns. PASS 0 has to have run on the older frame too; where it has not (the first frame, a cut, another
// size), flag 2: the made picture is now as it is, and the rest is only filled for the next pair.
// The textures of the title may be larger than the part it draws: they are read by pixel, never by uv.
// Colours are mixed as they are given: pictures as they are shown (sRGB numbers), not linear light.

#ifndef NEARER
#define NEARER 0.1          // nearer by this share of the distance: something else stands before the thing
#endif
#ifndef FARTHER
#define FARTHER 0.3         // farther by this: the thing is not there
#endif
#ifndef SAME_THING
#define SAME_THING 0.08     // near and far around a pixel differ by less: one surface
#endif
#ifndef BEHIND_BY
#define BEHIND_BY 0.03      // a hole is filled with what is at least so much farther than the thing that made it
#endif
#ifndef FARTHER_THAN
#define FARTHER_THAN 60     // unless something that is not so is closer by this many half places of the field
#endif
#ifndef EXACT
#define EXACT 60.0          // how fast a place loses its word with what its distance is off by (half of it at 1 / this)
#endif
#ifndef APART
#define APART 200.0         // the older picture loses its word with that times how far the two colours are apart (0 to 1)
#endif
#ifndef ASTRAY
#define ASTRAY 3.0          // a pixel whose own way leads so many drawn pixels past the place is half another thing's
#endif
#ifndef BESIDE
#define BESIDE 0.1          // a pixel with something nearer by this beside it has some of its colour
#endif
#ifndef BESIDE_LESS
#define BESIDE_LESS 0.7     // and loses so much of its word
#endif
#ifndef HIDDEN
#define HIDDEN 0.2          // neither picture is open by more than this: what lies next to the hole stands in. (Less than
                            // 1 - BESIDE_LESS: a place with something nearer beside it in both is still seen in both.)
#endif
#ifndef WIDE
#define WIDE 2              // the places of the field that are asked for that lie so far apart
#endif
#ifndef MET
#define MET 0.05            // the older picture shows a thing where the distance is its own but for this share
#endif
#ifndef THIN
#define THIN 0.75           // how far the picture that shows more of a thing at its edge is believed over the mean of both
#endif
#ifndef HIDES_BY
#define HIDES_BY 0.1        // of two things the older picture shows there, one nearer by this hides the other
#endif
#ifndef PAST_EDGE
#define PAST_EDGE 1.5       // taken from so many places of the field behind the hole's edge
#endif
#ifndef STRANGE_FROM
#define STRANGE_FROM 12.0   // two ways that differ by less (drawn pixels) are one thing's
#endif
#ifndef FAST
#define FAST 6.0            // drawn pixels a hole goes from the newer picture to the made one
#endif
#ifndef BEHIND_IT
#define BEHIND_IT 1.2       // what another thing hid lies so many times farther than that thing
#endif
#ifndef HID
#define HID 2.0             // it did not hide what is so many times nearer by now
#endif
#ifndef HERE
#define HERE 0.5            // the word of what is at the place itself, for a hole
#endif
#ifndef DETAIL
#define DETAIL 1.5          // the detail given back that two pictures lose by being read between their pixels and mixed
#endif

#ifndef SEAM
#define SEAM 0.08           // a picture is believed less from so near to its edge on (a share of its size)
#endif
#ifndef SHADOW
#define SHADOW 0.5          // a shadow leaves so much of the light, or less
#endif
#ifndef OF_ONE
#define OF_ONE 1.6          // the road at a place, now and a picture before or after, is not so many times farther
#endif
#ifndef TORN
#define TORN 0.32           // and by this it is a shadow's edge, no fold of a shirt
#endif
#ifndef STILL_IN
#define STILL_IN 0.01       // (a share of the picture) nearer to its edge than this a thing may have left it, whatever its old way tells
#endif

#ifndef LIT_APART
#define LIT_APART 0.18      // a surface whose light differs by this share between the two pictures has a shadow slide over it
#endif
#ifndef LIT_FAST
#define LIT_FAST 16.0       // pixels of the picture a surface goes from one real picture to the next for its shadows to matter
#endif
#ifndef LIT_WIDE
#define LIT_WIDE 3.0        // the light is the mean of so many pixels to each side
#endif
#ifndef LIT_TAPS
#define LIT_TAPS 4          // and is taken in so many places around it
#endif
#ifndef LIT_WAYS
#define LIT_WAYS 5         // ways that are tried: standing still, and what goes at so many places around, less one
#endif
#ifndef LIT_NEAR
#define LIT_NEAR 3.0        // ways nearer to each other than so many pixels are one
#endif
#ifndef LIT_SAME
#define LIT_SAME 0.30       // the light goes a way if it differs by less than this along it
#endif

cbuffer Given : register(b0)
{
    uint2 g_drawn;          //  0  the size the title draws at
    uint2 g_shown;          //  8  the picture's size
    uint2 g_field;          // 16  the field's: half the drawn one, rounded up
    uint2 g_vectors_size;   // 24  the vectors' size (the drawn one, or the picture's)
    float2 g_vectors;       // 32  the title's vector times this is the way in uv from now to was
    float2 g_jitter;        // 40  now's jitter in uv (drawn pixels / g_drawn)
    float2 g_jitter_was;    // 48  was's
    float g_near;           // 56  near plane in metres: distance = g_near / depth (inverted, no far plane)
    float g_far;            // 60  far plane; read only where the depth is not inverted
    uint g_flags;           // 64  1: the depth is not inverted; 2: nothing is known of the older picture
    uint g_step;            // 68  PASS 0 throws every pixel (1) or one of each 2 x 2 (2): 2 where g_drawn has more than 2^21
    float g_share;          // 72  how far the made picture is on the way from now to was, 0 to 1
    float g_spare;          // 76
};

SamplerState g_point : register(s0);
SamplerState g_linear : register(s1);

#ifdef SPLIT
// (The bench: half way is where the real frame between the two was, off by this from the middle of the way.)
Texture2D<float2> g_bent : register(t7);
#if PASS == 1
RWTexture2D<float4> g_bends : register(u2);     // of the front thing and of the back one
#else
Texture2D<float4> g_bends : register(t8);
#endif
#if PASS == 2
Texture2D<float2> g_moved_was : register(t9);   // (t7 without the bench)
#endif
#endif

static const float FARTHEST = 20000.0;
static const float SPAN = log2(20000.0 / 0.05);

float metres(float d)
{
    return min((g_flags & 1) ? g_near * g_far / max(g_far - d * (g_far - g_near), 1e-6) : g_near / max(d, 1e-9), FARTHEST);
}

// How surely two ways (uv) of one place, a frame apart, are two things': 0 to 1. The way of a road close by grows to the
// double from one frame to the next, and a car driven over it stands still in the picture.
float strange(float2 a, float2 b)
{
    a *= g_drawn;
    b *= g_drawn;
    float d = length(a - b);
    return smoothstep(STRANGE_FROM, 3.0 * STRANGE_FROM, d) * smoothstep(0.6, 0.85, d / max(max(length(a), length(b)), 1.0));
}

uint nearness(float z) { return (1 + (uint)(2046.0 * saturate(log2(FARTHEST / max(z, 0.05)) / SPAN))) << 21; }

#if PASS == 0

Texture2D<float> g_solid_was : register(t2);
Texture2D<float2> g_moved_was : register(t3);
RWTexture2D<float2> g_moved : register(u2);     // kept as u1 is: the way in uv
RWTexture2D<uint> g_left : register(u3);        // as u0, of the older picture's pixels that have left the picture since
Texture2D<float> g_depth : register(t0);
Texture2D<float2> g_moves : register(t1);
RWTexture2D<uint> g_thrown : register(u0);      // nearness in 11 bits, never 0 | the pixel's number in 21
RWTexture2D<float> g_solid : register(u1);      // metres; below 0: something nearer is beside it

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (any(id.xy >= g_drawn)) { return; }
    float2 at = (id.xy + 0.5) / g_drawn, size;
    g_depth.GetDimensions(size.x, size.y);
    float z = metres(g_depth[id.xy]);

    // (One and two pixels away to the four corners: an edge crosses them.)
    float2 lo = max(id.xy - 1.0, 1.0) / size, hi = min(id.xy + 2.0, g_drawn - 1.0) / size;
    float4 a = g_depth.GatherRed(g_point, lo), b = g_depth.GatherRed(g_point, float2(hi.x, lo.y));
    float4 c = g_depth.GatherRed(g_point, float2(lo.x, hi.y)), d = g_depth.GatherRed(g_point, hi);
    float4 e = (g_flags & 1) ? min(min(a, b), min(c, d)) : max(max(a, b), max(c, d));
    float nearest = metres((g_flags & 1) ? min(min(e.x, e.y), min(e.z, e.w)) : max(max(e.x, e.y), max(e.z, e.w)));
    g_solid[id.xy] = nearest < z * (1.0 - BESIDE) ? -z : z;

    float2 m = g_moves[g_vectors_size.x == g_drawn.x ? id.xy : uint2(at * g_vectors_size)] * g_vectors;
    g_moved[id.xy] = all(abs(m) < 100.0) ? m : 0.0;
    if (any(id.xy % g_step)) { return; }
    uint2 cell = id.xy / g_step;
    uint number = cell.y * ((g_drawn.x + g_step - 1) / g_step) + cell.x;
    [branch] if (!(g_flags & 2)) {
        // The newer picture knows nothing of what has left it since: the older one's pixels go on as they went.
        float2 went = g_moved_was[id.xy], old = at - g_jitter_was;
        float2 place = (old - (1.0 - g_share) * went) * g_field;
        // (What is still in the picture goes its new way, not the one it went before: an arm that swings would be seen twice.)
        float2 by_now = old - went;
        bool gone = any(by_now < STILL_IN) || any(by_now > 1.0 - STILL_IN);
        // (Or something nearer hides it by now.)
        [branch] if (!gone) { gone = metres(g_depth[uint2(clamp((by_now + g_jitter) * g_drawn, 0.0, g_drawn - 1.0))]) < abs(g_solid_was[id.xy]) * (1.0 - NEARER); }
        if (gone && all(place >= 0.0) && all(place < float2(g_field))) {
            InterlockedMax(g_left[uint2(place)], nearness(abs(g_solid_was[id.xy])) | number);
        }
        // What another thing hid in the older picture came from behind it, however near it is by now.
        float2 to = (at - g_jitter + m + g_jitter_was) * g_drawn;
        [branch] if (all(to >= 0.0) && all(to < float2(g_drawn))) {
            float other = abs(g_solid_was[uint2(to)]);
            if (strange(g_moved_was[uint2(to)], m) > 0.5) {
                if (other < z * HID) { z = max(z, other * BEHIND_IT); }
            } else if (other < z * HID && other > z / HID) {
                // (On its way to the camera it was farther half way too: a road that is nearer than the car by now was not.)
                z = lerp(z, other, g_share);
            }
        }
    }
    float2 half_way = at - g_jitter + g_share * m;
#ifdef SPLIT
    half_way += g_bent[id.xy];
#endif
    half_way *= g_field;
    if (!all(half_way >= 0.0) || !all(half_way < float2(g_field))) { return; }      // (not a number: neither)
    InterlockedMax(g_thrown[uint2(half_way)], nearness(z) | number);
}

#endif

static const int2 WAY[8] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1), int2(1, 1), int2(-1, -1), int2(1, -1), int2(-1, 1) };

#if PASS == 1

Texture2D<uint> g_thrown : register(t0);
Texture2D<float> g_solid : register(t1);
Texture2D<float2> g_moves : register(t2);
Texture2D<float> g_solid_was : register(t3);
Texture2D<uint> g_left : register(t4);
Texture2D<float2> g_moved_was : register(t5);
RWTexture2D<float4> g_front : register(u0);     // the way in uv, metres
RWTexture2D<float4> g_back : register(u1);      // and in w, where the place itself was a hole: the direction (WAY) + 8 * the steps to where it is from; -1: of the older picture

uint2 pixel(uint v)
{
    uint wide = (g_drawn.x + g_step - 1) / g_step, number = v & 0x1FFFFF;
    return uint2(number % wide, number / wide) * g_step;
}

float2 way(uint v)
{
    uint2 q = pixel(v);
    return g_moves[g_vectors_size.x == g_drawn.x ? q : uint2((q + 0.5) / g_drawn * g_vectors_size)] * g_vectors;
}

float3 entry_was(uint v) { return float3(g_moved_was[pixel(v)], abs(g_solid_was[pixel(v)])); }

float3 entry(uint v) { return v ? float3(way(v), abs(g_solid[pixel(v)])) : float3(0.0, 0.0, FARTHEST); }

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (any(id.xy >= g_field)) { return; }
    int2 at = int2(id.xy);
    uint own = g_thrown[at], nearest = own, farthest = own ? own : 0xFFFFFFFF;
    [unroll] for (int y = -1; y <= 1; y++) {
        [unroll] for (int x = -1; x <= 1; x++) {
            int2 q = at + int2(x, y);
            uint v = all(q >= 0) && all(q < int2(g_field)) ? g_thrown[q] : 0;
            nearest = max(nearest, v);
            if (v) { farthest = min(farthest, v); }
        }
    }
    // (Left the picture: only where nothing of the newer one is, or before what is.)
    uint left = 0;
    [branch] if (!(g_flags & 2)) {
        [unroll] for (int i = -1; i <= 1; i++) {
            [unroll] for (int k = -1; k <= 1; k++) {
                int2 q = at + int2(k, i);
                left = max(left, all(q >= 0) && all(q < int2(g_field)) ? g_left[q] : 0);
            }
        }
    }
    float from = 0.0;
    if (!own && !left) {
        // What the thing that left had hidden: of the first known places in eight directions one whose thing the older
        // picture still shows here, else the closest one that lies behind the nearest of them.
        uint found[8], steps[8], k;
        for (k = 0; k < 8; k++) {
            found[k] = 0;
            steps[k] = 0;
            [loop] for (uint r = 1; r <= 128; r = r < 4 ? r + 1 : r + r / 2) {
                int2 q = at + WAY[k] * int(r);
                if (any(q < 0) || any(q >= int2(g_field))) { break; }
                found[k] = g_thrown[q];
                steps[k] = r;
                if (found[k]) { break; }
            }
            nearest = max(nearest, found[k]);
        }
        static const uint BEHIND = (uint)(2046.0 * log2(1.0 + BEHIND_BY) / SPAN) << 21;
        static const uint HIDES = (uint)(2046.0 * log2(1.0 + HIDES_BY) / SPAN) << 21;
        uint least = 0xFFFFFFFF, met = 0;
        float2 here = ((at + 0.5) / g_field + g_jitter_was) * g_drawn;
        farthest = 0xFFFFFFFF;
        // (How the older picture's thing went that was here: likely the same that is seen now.)
        float2 went = all(here >= 0.0 && here < float2(g_drawn)) && !(g_flags & 2) ? g_moved_was[uint2(here)] : 0.0;
        for (k = 0; k < 8; k++) {
            if (!found[k]) { continue; }
            // (Where all are one surface nothing lies behind: the closest.)
            uint far = (found[k] + BEHIND < nearest ? 0 : FARTHER_THAN) + steps[k] * (k < 4 ? 2 : 3);
            // It is shown there if its own way leads to it. (Its distance from the 11 bits: to 0.6 %.)
            float2 its = way(found[k]), to = here + (1.0 - g_share) * g_drawn * its;
            if (!(g_flags & 2) && strange(went, its) > 0.5) { far += FARTHER_THAN; }
            float z = FARTHEST * exp2(-(float)((found[k] >> 21) - 1) / 2046.0 * SPAN);
            if (all(to >= 0.0 && to < float2(g_drawn)) && abs(abs(g_solid_was[uint2(to)]) - z) < MET * z
                && ((g_flags & 2) || strange(g_moved_was[uint2(to)], its) < 0.5)) {
                if (met && found[k] + HIDES < met) { continue; }
                if (!met || found[k] > met + HIDES) { least = 0xFFFFFFFF; }
                met = max(met, found[k]);
            } else if (met) {
                continue;
            }
            if (far < least) { least = far; farthest = found[k]; from = k + 8 * steps[k]; }
        }
    }
    if (farthest == 0xFFFFFFFF) { farthest = 0; }
    static const uint BEFORE = (uint)(2046.0 * log2(1.0 + HIDES_BY) / SPAN) << 21;
    // (Only what is past the edge by now: the newer picture knows the rest better.)
    bool leads = left && !nearest;
    if (left > nearest + BEFORE) {
        float2 by_now = (at + 0.5) / g_field - g_share * entry_was(left).xy;
        leads = leads || any(by_now < 0.0) || any(by_now > 1.0);
    }
    g_front[at] = float4(leads ? entry_was(left) : entry(nearest), 0.0);
    g_back[at] = left && !own ? float4(entry_was(left), -1.0) : float4(entry(farthest), from);
#ifdef SPLIT
    g_bends[at] = float4(nearest ? g_bent[pixel(nearest)] : 0.0, farthest ? g_bent[pixel(farthest)] : 0.0);
#endif
}

#endif

#if PASS == 2

Texture2D<float4> g_now : register(t0);
Texture2D<float4> g_was : register(t1);
Texture2D<float4> g_front : register(t2);
Texture2D<float4> g_back : register(t3);
Texture2D<float> g_solid_now : register(t4);
Texture2D<float> g_solid_was : register(t5);
Texture2D<float2> g_moves : register(t6);
#ifndef SPLIT
Texture2D<float2> g_moved_was : register(t7);
#endif
RWTexture2D<float4> g_made : register(u0);

// Where a thing is in the two pictures. Pairs are was, now.
struct Taken
{
    float2 was, now;
    float2 seen;            // the share of the pixel where it is seen
    float2 gone;            // the share where something farther is: its edge
    float2 open;            // the share where nothing stands before or beside it
    float2 word;            // how much each picture's colour counts
    float doubt;            // how far off the older picture's distance is there, as a share
};

// How much a pixel of now that goes `its` way is of the thing that goes `m`: where two touch, no distance tells them apart.
float along(float2 its, float2 m)
{
    float2 past = (its - m) * g_share / ASTRAY * g_drawn;
    float d = dot(past, past);
    return 1.0 / (1.0 + d * d);
}

struct Stands { float it, before, behind, beside, left, off; };

// What stands at uv `at` of the scene where something `z` metres away is looked for: shares of the four pixels around.
// Nearer than `before` it hides that thing.
Stands stands(Texture2D<float> solid, float2 at, float z, float before)
{
    float2 p = at * g_drawn - 0.5, f = frac(p);
    float4 d = solid.GatherRed(g_point, (floor(p) + 1.0) / g_drawn);
    float4 w = float4((1.0 - f.x) * f.y, f.x * f.y, f.x * (1.0 - f.y), (1.0 - f.x) * (1.0 - f.y));
    Stands s;
    s.beside = dot(w, d < 0.0);
    d = abs(d);
    s.before = dot(w, d < before);
    s.behind = dot(w, d > z * (1.0 + FARTHER));
    s.it = 1.0 - s.before - s.behind;
    s.left = saturate(dot(w, min(d, z)) / z);               // 1, and less the nearer the thing before it is
    s.off = dot(w, abs(min(d, 2.0 * z) - z)) / z;
    return s;
}

Taken taken(float4 v, float2 x, float before)
{
    float2 m = v.xy;
#ifdef SPLIT
    float4 bends = g_bends[uint2(x * g_field)];
    x -= before == FARTHEST ? bends.xy : bends.zw;
#endif
    float z = v.z;
    Taken t;
    t.now = x - g_share * m;
    t.was = x + (1.0 - g_share) * m;
    bool shown = all(t.now > 0.0 && t.now < 1.0);
    // The field is coarse: the pixel it leads to knows its own way better.
    float there = abs(g_solid_now.SampleLevel(g_point, t.now + g_jitter, 0.0));
    float2 its = g_moves[uint2(clamp((t.now + g_jitter) * g_vectors_size, 0.0, g_vectors_size - 1.0))] * g_vectors;
    if (!all(abs(its) < 100.0)) { its = m; }       // (not a number)
    float fit = shown && there > z * (1.0 - NEARER) && there <= z * (1.0 + FARTHER) ? along(its, m) : 1.0;
    if (shown && abs(there - z) < SAME_THING * z && fit > 0.5) {
        m = its;
        z = there;
        t.now = x - g_share * m;
        t.was = x + (1.0 - g_share) * m;
    }
    bool left = false;
    [branch] if (before == FARTHEST && !shown) {
        // Past the picture's edge by now: what stood nearer there has left the picture too and is not known here. Not so
        // where it is met on the way to where it was: that thing moves less and is still here.
        left = min(g_front.SampleLevel(g_point, x + 0.5 * (1.0 - g_share) * m, 0.0).z,
                   g_front.SampleLevel(g_point, x + (1.0 - g_share) * m, 0.0).z) > z * (1.0 - NEARER);
    }
    before = left ? 0.0 : min(before, z * (1.0 - NEARER));
    Stands a = stands(g_solid_was, t.was + g_jitter_was, z, before), b = stands(g_solid_now, t.now + g_jitter, z, before);
    float2 inside = float2(all(t.was > 0.0 && t.was < 1.0), all(t.now > 0.0 && t.now < 1.0));
    float2 off = float2(a.off, b.off) * EXACT;
    t.doubt = a.off;
    // (Its distance may be the road's behind it: a thing that went another way is another thing.)
    float other = strange(g_moved_was[uint2(clamp((t.was + g_jitter_was) * g_drawn, 0.0, g_drawn - 1.0))], m);
    float2 same = float2(1.0 - 0.999 * other, fit);
    t.seen = inside * float2(a.it * (1.0 - other), b.it) * fit;
    t.gone = inside * float2(a.behind, b.behind + b.it * (1.0 - fit));
    float2 clear = 1.0 - BESIDE_LESS * float2(a.beside, b.beside);
    t.open = same * inside * (1.0 - float2(a.before, b.before)) * clear;
    // Seen, exactly there and with nothing beside it; else not hidden at least; else hidden by what is least near.
    t.word = same * inside * (float2(a.it, b.it) * clear / (1.0 + off * off) + 0.1 * (1.0 - float2(a.before, b.before)))
        + same * 0.01 * (0.5 + 0.5 * inside) * float2(a.left, b.left) + 0.0001;
    // (Hidden by now or out of the picture: what the newer one shows there is something else, however near it is.)
    [flatten] if (v.w < 0.0) { t.seen.y = t.open.y = 0.0; t.word.y = 0.0001; }
    return t;
}

float3 at_was(float2 uv) { return g_was.SampleLevel(g_linear, uv, 0.0).rgb; }
float3 at_now(float2 uv) { return g_now.SampleLevel(g_linear, uv, 0.0).rgb; }
float3 at_one(bool now, float2 uv) { return now ? at_now(uv) : at_was(uv); }

// Both mixed by their words, and how much of it is the newer one.
float4 colour(Taken t)
{
    float2 w = t.word * t.word;
    w *= w;
    // (The nearer in time counts more; half way both the same.)
    w *= 2.0 * float2(g_share, 1.0 - g_share);
    // (A picture's own edge fades: the other one alone begins there, and a line would go over the ground.)
    float2 in_was = saturate(min(t.was, 1.0 - t.was) / SEAM), in_now = saturate(min(t.now, 1.0 - t.now) / SEAM);
    float2 in_both = float2(min(in_was.x, in_was.y), min(in_now.x, in_now.y));
    w *= in_both * in_both + 1e-4;
    float3 was = at_was(t.was), now = at_now(t.now), apart = abs(was - now);
    // Where the two do not agree and the older one's distance is a little off, something else stood there.
    // (A thing that has left a surface close behind it would shine through where it was.)
    float d = t.doubt * max(apart.x, max(apart.y, apart.z)) * APART;
    w.x *= lerp(1.0, 1.0 / (1.0 + d * d * d * d), saturate(t.word.y));
    w /= w.x + w.y;
    return float4(was * w.x + now * w.y, w.y);
}

// The detail a picture has at a place beyond its plain reading: Catmull-Rom's filter (a cross of five taps, never beyond
// what they read) less that. The mean of two softened pictures would be soft beside the real ones, and with every second
// picture soft the whole shimmers.
float3 detail(bool newer, float2 uv)
{
    float2 at = uv * g_shown, c = floor(at - 0.5) + 0.5, f = at - c, texel = 1.0 / g_shown;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w3 = f * f * (-0.5 + 0.5 * f), w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w12 = 1.0 - w0 - w3;
    float2 lo = (c - 1.0) * texel, mid = (c + w2 / w12) * texel, hi = (c + 2.0) * texel;
    float3 s0 = at_one(newer, mid), s1 = at_one(newer, float2(mid.x, lo.y)), s2 = at_one(newer, float2(lo.x, mid.y));
    float3 s3 = at_one(newer, float2(hi.x, mid.y)), s4 = at_one(newer, float2(mid.x, hi.y));
    float k0 = w12.x * w12.y, k1 = w12.x * w0.y, k2 = w0.x * w12.y, k3 = w3.x * w12.y, k4 = w12.x * w3.y;
    float3 keen = (s0 * k0 + s1 * k1 + s2 * k2 + s3 * k3 + s4 * k4) / (k0 + k1 + k2 + k3 + k4);
    keen = clamp(keen, min(min(min(s1, s2), min(s3, s4)), s0), max(max(max(s1, s2), max(s3, s4)), s0));
    return keen - at_one(newer, uv);
}

// What neither picture has: the newer one's colours from beyond the hole's edge. The places of the field around have each
// their own idea of where that is; the mean of them is a soft patch, and any one of them alone would be rubble.
float3 filled(float2 x, int2 at)
{
    float4 sum = 0.0;
    [unroll] for (int k = 3; k < 8; k++) {      // (the place itself, and the four of WAY that lie across)
        float4 v = g_back[clamp(at + (k > 3 ? WAY[k] * WIDE : 0), 0, int2(g_field) - 1)];
        uint from = (uint)max(v.w, 0.0);
        float2 to = x - g_share * v.xy + (from ? WAY[from % 8] * (from / 8 + PAST_EDGE) / g_field : 0.0);
#ifdef SPLIT
        to -= g_bends[at].zw;
#endif
        float there = g_solid_now.SampleLevel(g_point, to + g_jitter, 0.0);     // below 0: some of what hides is in it
        float word = (from ? 1.0 : 0.3) * (there > v.z * (1.0 - BESIDE) && all(to > 0.0 && to < 1.0) ? 1.0 : 0.01);
        sum += float4(at_now(to), 1.0) * word;
    }
    // What is at the place itself in the newer picture, where that is of the kind: asphalt for asphalt.
    float4 v = g_back[at];
    float2 its = g_moves[uint2(clamp((x + g_jitter) * g_vectors_size, 0.0, g_vectors_size - 1.0))] * g_vectors;
    float z = abs(g_solid_now.SampleLevel(g_point, x + g_jitter, 0.0));
    float word = HERE * (1.0 - strange(its, v.xy)) * (z > v.z * (1.0 - 2.0 * NEARER) ? 1.0 : 0.0);
    sum += float4(at_now(x), 1.0) * word;
    // Where the hole goes by fast a guess is rubble that jumps with every picture: the newer one as it stands.
    // (Not where the thing itself stands there by now: it would be seen twice. Then the older one, if that shows what is behind.)
    float fast = smoothstep(FAST, 2.5 * FAST, g_share * max(length(v.xy * g_drawn), length(its * g_drawn)));
    float was = abs(g_solid_was.SampleLevel(g_point, x + g_jitter_was, 0.0)), far = v.z * (1.0 - NEARER);
    return lerp(sum.rgb / sum.w, z > far ? at_now(x) : at_was(x), z > far || was > far ? fast : 0.0);
}

// The light of a place: the colour without its finest grain.
float3 light(bool now, float2 uv)
{
    float2 d = LIT_WIDE / g_shown;
    float3 sum = at_one(now, uv);
    [unroll] for (uint k = 0; k < LIT_TAPS; k++) { sum += at_one(now, uv + float2(WAY[k]) * (k < 4 ? 1.0 : 0.45) * d); }
    return sum / (LIT_TAPS + 1.0) + 0.004;
}

float off_by(float3 a, float3 b)
{
    float3 d = abs(a - b) / max(a, b);
    return max(d.x, max(d.y, d.z));
}

// A shadow lies on the road and goes with the car. The vectors tell the road's way only, and by them a car's shadow is
// torn: a part goes on with the asphalt from each picture and comes back with the next real one. So the place is looked at
// as well where it stands still in the picture, or goes as a thing around does: where both pictures show the same light of the
// same surface there, and by the road's way they do not agree or are both lighter, the shadow is taken as it stands. (With
// the grain of the road that lies there: at such a speed nobody sees it stop for a picture, and a shadow's edge keeps whole.)
float4 lit(float4 made, Taken t, float2 x, float2 m, float z)
{
    // (Hidden behind something in a picture: that thing's colours are there.)
    bool2 inside = bool2(all(t.was > 0.0 && t.was < 1.0) && t.open.x > 0.5, all(t.now > 0.0 && t.now < 1.0) && t.open.y > 0.5);
    [branch] if (length(m * g_shown) >= LIT_FAST) {
        float3 a = light(false, t.was), b = light(true, t.now);
        // (In neither: only the rim of what hides it is there, and what stands here is the better guess.)
        bool both = all(inside), none = !any(inside);
        float apart = both ? off_by(a, b) : 1.0;
        float3 lighter = both ? min(a, b) : inside.x ? a : b;
        // (Where they agree only a shadow that stands still is looked for: one place more to read, not five.)
        uint ways = apart >= LIT_APART ? LIT_WAYS : 1;
        float least = both && ways > 1 ? min(LIT_SAME, 0.6 * apart) : 0.7 * LIT_SAME;
        float3 told = a;
        float2 taken_at = 0.0;
        bool found = false, newer = g_share < 0.5;
        // (Most of what is around goes one way: it is asked about once.)
        float2 done = m, before = m;
        [loop] for (uint n = 0; n < ways; n++) {
            float2 way = n ? g_front.SampleLevel(g_point, x + WAY[(n - 1) % 8] * 80.0 / g_shown, 0.0).xy : 0.0;
            if (length((way - m) * g_shown) < LIT_FAST || length((way - done) * g_shown) < LIT_NEAR || length((way - before) * g_shown) < LIT_NEAR) { continue; }
            before = done;
            done = way;
            float2 p = x + (1.0 - g_share) * way, q = x - g_share * way;
            if (!all(p > 0.0 && p < 1.0 && q > 0.0 && q < 1.0)) { continue; }
            // (The same surface at both, not the thing itself.)
            float2 pw = (p + g_jitter_was) * g_drawn, qn = (q + g_jitter) * g_drawn;
            float zw = abs(g_solid_was[uint2(clamp(pw, 0.0, g_drawn - 1.0))]), zn = abs(g_solid_now[uint2(clamp(qn, 0.0, g_drawn - 1.0))]);
            if (abs(zw - zn) > 0.15 * zn || max(zn, z) > OF_ONE * min(zn, z)) { continue; }
            float2 its = g_moves[uint2(clamp((q + g_jitter) * g_vectors_size, 0.0, g_vectors_size - 1.0))] * g_vectors;
            float2 old = g_moved_was[uint2(clamp(pw, 0.0, g_drawn - 1.0))];
            float least_off = 0.35 * length(way - m);
            if (length(its - way) < least_off || length(old - way) < least_off) { continue; }
            float3 u = light(false, p), v = light(true, q);
            float is = off_by(u, v);
            if (is < least) { least = is; told = lerp(v, u, g_share); taken_at = newer ? q : p; found = true; }
        }
        [branch] if (found) {
            float2 far = float2(inside.x ? off_by(a, told) : 9.0, inside.y ? off_by(b, told) : 9.0);
            float off = min(far.x, far.y);
            // Torn: one of the two has the light that stands there, the other has not. Else a shadow neither brought along.
            // (Deep enough for a shadow: a white line on the road is not taken for the light around one.)
            float torn = both ? smoothstep(TORN, 1.4 * TORN, apart) * (off < 0.5 * apart ? 1.0 : 0.0) : 0.0;
            float less = dot(told, 1.0) / dot(lighter, 1.0);
            float dark = 1.0 - smoothstep(SHADOW, SHADOW + 0.12, less);
            // (Seen in one only, and darker there than what stands here: a shadow that has gone on.)
            // (Of the road's own colour: not a post that goes by.)
            float3 hue = abs(told / dot(told, 1.0) - lighter / dot(lighter, 1.0));
            float grey = 1.0 - smoothstep(0.1, 0.15, max(hue.x, max(hue.y, hue.z)));
            float went = both ? 0.0 : grey * smoothstep(1.12, 1.25, less);
            // (Its last pixels, too narrow to darken the mean around them, would stay as a line.)
            float rim = both ? 0.0 : grey * smoothstep(1.2, 1.4, dot(told, 1.0) / dot(made.rgb + 0.004, 1.0));
            float sure = none ? 1.0 : max(max(torn, rim), max(dark, went));
            made = lerp(made, float4(at_one(newer, taken_at), newer ? 1.0 : 0.0), sure);
        }
    }
    return made;
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID)
{
    if (any(id.xy >= g_shown)) { return; }
    if (g_flags & 2) { g_made[id.xy] = float4(g_now[id.xy].rgb, 1.0); return; }
    float2 x = (id.xy + 0.5) / g_shown;
    uint2 at = uint2(x * g_field);
    float4 front = g_front[at], back = g_back[at];

    // The nearest thing around, and at its edge what is behind it: by how much of the pixel is the one's and the other's.
    Taken t = taken(front, x, FARTHEST), b = t;
    float share = 1.0;
    bool edge = back.z > front.z * (1.0 + SAME_THING) || along(back.xy, front.xy) < 0.5;
    [branch] if (edge) {
        // (What the filled hole tells of the distance is a guess: only what is nearer to the front thing hides.)
        b = taken(back, x, sqrt(front.z * back.z));
        float there = t.seen.x + t.seen.y, cover = there / max(there + t.gone.x + t.gone.y, 1e-3);
        float2 each = t.seen / max(t.seen + t.gone, 1e-3);
        // (One sample for a pixel misses a wire in the one picture or the other, never the other way round.)
        if (back.z > front.z * (1.0 + FARTHER)) { cover = lerp(cover, max(each.x, each.y), THIN); }
        float clean = max(saturate(2.0 * max(b.open.x, b.open.y) - 1.0), 0.02);
        share = cover / (cover + (1.0 - cover) * clean);
    }
    if (!edge || share < 0.02) { share = 0.0; }
    float4 made = 0.0, behind = 0.0;
    bool guess = share < 0.98 && max(b.open.x, b.open.y) < HIDDEN;
    [branch] if (guess) {
        behind = float4(filled(x, at), 1.0);
    } else if (share < 0.98) {
        behind = lit(colour(b), b, x, back.xy, back.z);
    }
    [branch] if (share > 0.0) { made = lit(colour(t), t, x, front.xy, front.z); }
    // The detail of the one that has more of the pixel: it is five readings.
    bool of_front = share > 0.5, newer = (of_front ? made.w : behind.w) > 0.6 * g_share;
    made = lerp(behind, made, share > 0.98 ? 1.0 : share);
    [branch] if (of_front || !guess) {
        Taken most = t;
        if (!of_front) { most = b; }
        made.rgb += detail(newer, newer ? most.now : most.was) * DETAIL;
    }
    g_made[id.xy] = float4(made.rgb, 1.0);
}

#endif
