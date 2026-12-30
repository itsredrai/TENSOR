#ifndef LARP_SUN_SHADOWS_INCLUDED
#define LARP_SUN_SHADOWS_INCLUDED

// The sun's shadows in tiles of 16 x 16 pixels, shared by 191ecaed66eea3b1 (CS_ShadowRenderTiledCascades) and
// ab5455fc6abb804f (CS_ShadowRenderTiledCascadesAlpha, the tiles where the light also comes through things that colour
// it). What each program does with the pieces, and what was measured, is said in its own file.
//
// In the order a pixel goes through them:
//   read_surface     the G-buffer: the normal, what the material is, how thick a leaf is. False where nothing is to do:
//                    region 7 of the stencil, and a surface that looks away from the sun and lets no light through.
//   find_place       the point in the world, the clouds, the random number and the angle of the pixel, the cascade that
//                    holds the point, its place in the shadow map and how far the depth it is compared with is moved.
//   penumbra         twelve points of the shadow map on a spiral: how far the things in the way are, and from that how
//                    wide the soft edge is and how much of it is lit.
//   fade_and_veil    what the end of the last cascade, a leaf and the clouds make of it.
//   half_size        the light of a half-size picture, from four places around the pixel.
//   start_march      twelve steps on the screen from the point towards the sun, for what the shadow map is too coarse
//   seen             for: the first of them, and one step.
//
// The arithmetic is the console program's but for the last bits (no value here is `precise`). Where the console's rule
// that 0 times anything is 0 counts, the code says so (unit_or_nan).
//
// STEADY_EDGE 1 (191ecaed66eea3b2 and ab5455fc6abb8050, LARP_STEADY_SHADOW_EDGES=1): the edge is looked for at the
// pixel's angle and at the opposite one, and the two are averaged. The console takes one angle a pixel, another in each
// frame, and leaves the averaging to the frames that follow. Ground that a moving car has just left has no such frames,
// and at 15 frames a second they are long in coming: the edge crawls there. The angle and the dither of the depth it is
// compared at come of one number (Pixel.noise), so half a turn on moves both; over all numbers the mean stays the
// console's, and so do the edge's place and width. The idea is Tequila's (GPL-3.0-or-later: `edge_pair` in its
// 191ecaed66eea3b1.compute.hlsl, which goes on to four angles where two find an edge); the code is our own, with two.
// With 0 the arithmetic is what it was. The checkerboard forms (be6ce5d849d51127, 922e1d0ee1e19a85) keep the one angle.
#ifndef STEADY_EDGE
#define STEADY_EDGE 0
#endif

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // ud[1].x table 0, .y table 1, .w the first group of this part
ByteAddressBuffer table_lists : register(t252, space1);   // the heap slots the tables are read through
ByteAddressBuffer view_shifts : register(t253, space1);   // the bytes a raw view begins before the console's
SamplerState wrap_linear : register(s0, space0);
SamplerState clamp_linear : register(s1, space0);
SamplerState clamp_point : register(s2, space0);
SamplerComparisonState shadow_less : register(s3, space0);
SamplerState border_point : register(s4, space0);

static const uint MAX_BYTE = 2147483584u, MAX_INDEX = 134217727u; // the last byte and element the translation reads at

// ---- views: `b` is the byte of the view in the table ----
uint view0(uint b) { return table_lists.Load(((ud[1].x + b) >> 5u) << 2u); }
uint view1(uint b) { return table_lists.Load(((ud[1].y + b) >> 5u) << 2u); }
Texture2D<float4> tex(uint b) { Texture2D<float4> t = ResourceDescriptorHeap[min(view0(b), NULL_SLOT)]; return t; }
Texture2D<uint4> utex(uint b) { Texture2D<uint4> t = ResourceDescriptorHeap[min(view0(b), NULL_SLOT)]; return t; }
Texture2DArray<float4> tex_array(uint b) { Texture2DArray<float4> t = ResourceDescriptorHeap[min(view0(b), NULL_SLOT)]; return t; }
RWTexture2D<float4> target(uint b) { RWTexture2D<float4> t = ResourceDescriptorHeap[min(view0(b), NULL_SLOT)]; return t; }

// A view read as bytes: its slot and the byte it begins at. A word of the lists with the top bit set is no slot: the
// bytes lie in the heap view, at sixteen times the rest of the word.
struct Bytes
{
    uint slot, at;
    uint4 load4(uint b) { ByteAddressBuffer r = ResourceDescriptorHeap[slot]; return r.Load4(at + b); }
    uint load(uint b) { ByteAddressBuffer r = ResourceDescriptorHeap[slot]; return r.Load(at + b); }
    float4 f4(uint b) { return asfloat(load4(b)); }
    float f(uint b) { return asfloat(load(b)); }
};
Bytes constants(uint e)
{
    bool placed = (e >> 31u) != 0u;
    Bytes r;
    r.slot = min(placed ? HEAP_VIEW_SLOT : e, NULL_SLOT);
    r.at = placed ? e << 4u : 0u;
    return r;
}
Bytes raw(uint e)
{
    Bytes r = constants(e);
    if ((e >> 31u) == 0u) r.at = view_shifts.Load(min(e, 2097151u) << 2u);
    return r;
}
// A raw view at an offset made from a lane's value.
uint raw_at(Bytes v, uint b) { uint x = b + v.at; ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load(min(x < v.at ? b : x, MAX_BYTE)); }
uint3 raw3_at(Bytes v, uint b) { uint x = b + v.at; ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load3(min(x < v.at ? b : x, MAX_BYTE)); }

// ---- arithmetic ----
float sum3(float3 a, float3 b) { return mad(a.z, b.z, mad(a.x, b.x, a.y * b.y)); }
float3 unit(float3 v) { float d = sum3(v, v); return d > 0.0f ? v * rsqrt(d) : 0.0f; }
// The same as the console does it where a neighbour lies in the sky, infinitely far: 0 for an infinite length (1 / sqrt of
// it is 0, and 0 times anything is 0 there), and a NaN stays one. The march then meets nothing, so an edge against the
// sky gets no shadow from it, on the console as here. The test is on the bits, which no compiler can leave out.
float3 unit_or_nan(float3 v) { float d = sum3(v, v); return d == 0.0f || asuint(d) == 0x7f800000u ? 0.0f : v * rsqrt(d); }
// A normal of two 12-bit numbers in three bytes, folded onto an octahedron.
float3 octa(float3 c)
{
    uint3 b = uint3(255.0f * c);
    uint w = b.x | (b.y << 8u) | (b.z << 16u);
    float2 p = mad(0.000488400517f, float2(w & 0xfffu, (w >> 12u) & 0xfffu), -1.0f);
    float z = (1.0f - abs(p.x)) - abs(p.y);
    float fold = saturate(-z);
    return unit(float3(p.x + (p.x >= 0.0f ? -fold : fold), p.y + (p.y >= 0.0f ? -fold : fold), z));
}

// What the title's 32 materials are, as bits.
static const uint KIND[32] = {
    0u, 0x1u, 0x4u, 0x2u, 0x40u, 0x10u, 0x80u, 0x8u, 0x1000u, 0x200u, 0x4000u, 0x8000u, 0x18000u, 0x5u, 0x8001u, 0x18001u,
    0x3u, 0x1001u, 0xcu, 0x2cu, 0xau, 0x422u, 0x622u, 0x240u, 0x8040u, 0x8200u, 0x21000u, 0x21010u, 0x40000u, 0x2020u, 0u, 0u };

float nibble(float v) { return 0.0666666701f * float((uint(255.0f * v) >> 4u) & 15u); }

// The kinds with a second normal (cloth, skin). Changes the normal, the kind and its thickness; gives the fourth value of the surface.
float second_normal(uint2 p, float width, float4 g440, float g560x, inout float3 N, inout uint kind, inout float thick, inout float g680x)
{
    uint i = uint(mad(width, float(p.y), float(p.x)));
    Buffer<uint> bits = ResourceDescriptorHeap[min(view0(0xa0u), NULL_SLOT)];
    uint wet = (1u << (i & 31u)) & bits.Load(min(i >> 5u, MAX_INDEX));
    float4 a = tex(0x480u).Load(int3(p, 0)), b = tex(0x740u).Load(int3(p, 0));
    float3 N2 = octa(a.xyz);
    float w = 1.0f - a.w, blend, back;
    uint on = 0u;
    if ((kind & 0x2000u) == 0u)
    {
        on = (uint(255.0f * g560x) >> 6u) & 1u;
        uint by = uint(255.0f * b.y), fibre = ((by << 8u) & 0x700u) | uint(255.0f * b.x);
        float gloss = (by & 8u) == 0u ? b.z : 0.0f;
        float3 X = float3(1.0f, 0.0f, 0.0f), B = float3(0.0f, 0.0f, 0.0f), S = float3(0.0f, 0.0f, 1.0f), T = N;
        if (fibre != 0x7ffu)
        {
            Bytes v = raw(view0(0x1e0u));
            float3 t = asfloat(raw3_at(v, fibre * 32u));
            S = asfloat(raw3_at(v, fibre * 32u + 12u));
            X = unit(mad(S, -sum3(t, S), t));
            B = unit(cross(t, S));
            if (b.z < 1.0f)
            {
                float2 m = constants(view0(0x840u)).f4(56u).xy;
                float2 d = mad(tex(0x2c0u).SampleLevel(wrap_linear, m.y * g440.yz, 0.0f).xy, 2.0f, -1.0f) * m.x;
                T = unit(mad(mad(d.x, X, d.y * B), 1.0f - b.z, N));
            }
        }
        N2 = unit(mad(N2 - T, w, T));
        kind |= 1u;
        if (gloss > 0.0196078438f && fibre != 0x7ffu)
        {
            kind |= 0x805u;
            Bytes c = constants(view0(0x840u));
            float3 k = c.f4(80u).xyz;
            float2 d = mad(g440.yz, 2.0f, -1.0f);
            float3 dir = mad(B, d.y, X * d.x);
            float f = exp2(k.z * log2(saturate(k.x * sqrt(mad(d.x, d.x, d.y * d.y)))));
            float l = sum3(dir, dir), r = l > 0.0f ? rsqrt(l) : 0.0f;
            float3 e = k.y * mad(-dir, r, -S);
            float3 Q = unit(mad(-f, e, e + S));
            N = unit(mad(Q - N, gloss, N));
            g680x = c.f(64u);
        }
        thick = 0.0f;
        blend = w;
        back = 0.0f;
    }
    else
    {
        kind |= 0x10u;
        blend = 0.0f;
        if (((uint(255.0f * b.x) & 0x80u) | wet) != 0u) on = (uint(255.0f * g560x) >> 6u) & 1u;
        if (wet != 0u) { N2 = unit(mad(N2 - N, w, N)); blend = w; }
        thick = 0.0f;
        back = b.w;
    }
    if (on != 0u && ((kind & 0x400u) | wet) != 0u) N = unit(mad(N2 - N, blend, N));
    return back;
}
// The fourth value of the surface for every other kind, and the kind's bit that says it has one.
float fourth_value(float w, uint id, inout uint kind)
{
    if ((kind & 0x5u) == 0x5u || (kind & 0x8001u) == 0x8001u || (kind & 0x3u) == 0x3u || (kind & 0x1001u) == 0x1001u) return 0.0f;
    if ((kind & 0xcu) == 0xcu || (kind & 0xau) == 0xau) { if (w > 0.0f) kind |= 0x10u; return w; }
    if ((kind & 0x8040u) == 0x8040u) return 0.0f;
    if ((kind & 0x1000u) != 0u) return (kind & 0x20010u) == 0x20010u ? nibble(w) : 0.0f;
    if ((kind & 0x10u) != 0u) return id == 27u ? nibble(w) : w;
    if ((kind & 0x4201u) == 0u && kind != 0u && w > 0.0f) { kind |= 0x10u; return w; }
    return 0.0f;
}

// Light lost in the height fog between the sun and the point.
float fog(float3 P, float seen, float s70)
{
    Bytes c = constants(view0(0x860u));
    uint how = c.load(1852u);
    if ((how & 3u) == 0u) return seen;
    float4 low = c.f4(1856u);
    float3 centre = constants(view1(0x100u)).f4(192u).xyz;
    float h = P.z - centre.z;
    if (!(low.w > h)) return seen;
    float3 A = c.f4(1840u).xyz, B = low.xyz, KA = A, KB = B;
    if ((how & 8u) != 0u)
    {
        Bytes g = constants(view0(0x8a0u));
        float4 r0 = g.f4(0u), r1 = g.f4(16u);
        float2 q = P.xy - centre.xy, half_ = r1.zw * 0.5f;
        float2 e = saturate(abs(mad(-0.5f, r1.zw, q) - r1.xy) * (1.0f / half_));
        float m = saturate(5.00000048f * (max(e.x, e.y) - 0.8f));
        m = (m * m) * (-2.0f * m + 3.0f);
        float2 u0 = (q - r1.xy) * (1.0f / r1.zw), u1 = (q - r0.xy) * (1.0f / r0.zw);
        u0.y = 1.0f - u0.y; u1.y = 1.0f - u1.y;
        float4 a0 = tex(0x4c0u).SampleLevel(clamp_linear, u0, 0.0f), a1 = tex(0x380u).SampleLevel(clamp_linear, u1, 0.0f);
        float4 b0 = tex(0x720u).SampleLevel(clamp_linear, u0, 0.0f), b1 = tex(0x340u).SampleLevel(clamp_linear, u1, 0.0f);
        a0 = mad(m, a1 - a0, a0); b0 = mad(m, b1 - b0, b0);
        A = a0.xyz * a0.w; B = b0.xyz * b0.w;
    }
    if ((how & 0x28u) == 0x28u) { A *= KA; B *= KB; }
    if ((how & 0x10u) != 0u)
    {
        float4 a = c.f4(1792u); float3 b = c.f4(1808u).xyz;
        A = mad(a.w, a.xyz - A, A); B = mad(a.w, b - B, B);
    }
    float3 k = max(B, A);
    float d = max((low.w - h) * (1.0f / max(0.0001f, -s70)), 0.0f);
    d *= -1.442695f * (k.z + (k.y + k.x));
    return max(seen, 1.0f - exp2(constants(view1(0xe0u)).f(76u) * d));
}

// ---- the search for blockers: twelve points on a spiral, turned by the pixel's angle ----
static const float3 SPIRAL[12] = {   // cos, sin, radius
    float3(0.258819073f, 0.965925813f, 0.0441941731f), float3(-0.70710665f, -0.707106888f, 0.0950907245f),
    float3(0.965925813f, 0.258819163f, 0.157518f), float3(-0.965925694f, 0.258819431f, 0.229639664f),
    float3(0.707106829f, -0.707106769f, 0.310293138f), float3(-0.258819491f, 0.965925694f, 0.398655891f),
    float3(-0.258817255f, -0.96592629f, 0.494105875f), float3(0.707106531f, 0.707107067f, 0.596151292f),
    float3(-0.965925634f, -0.258819818f, 0.704390585f), float3(0.965926647f, -0.258816f, 0.818487585f),
    float3(-0.707107961f, 0.707105637f, 0.938155591f), float3(0.258819222f, -0.965925753f, 1.06314647f) };
static const uint WEIGHT[12] = { 0x3f74afb1u, 0x3f67a822u, 0x3f57ace6u, 0x3f453656u, 0x3f3090a1u, 0x3f19f1b0u, 0x3f018247u, 0x3ecec542u, 0x3e975a1eu, 0x3e39de64u, 0x3d7d5090u, 0xbd8152f0u };
static const float RING[13] = { 0.0009765625f, 0.00195312488f, 0.00904224627f, 0.0248119198f, 0.052734375f, 0.0962818339f, 0.158926517f, 0.24414061f, 0.35539636f, 0.49616611f, 0.669921935f, 0.880135894f, 1.13028038f };

// How far the things in the way are, as a part of the radius: `deep` is the sum of their depths, `much` of their weights.
float far_away(float deep, float much, float z, float sharp, float radius)
{
    float q = (much > 0.0f || much < 0.0f) ? mad(1.0f / max(0.000010f, much), -deep, z) * sharp : 0.0f;
    return max(0.031250f, saturate(q * (1.0f / radius)));
}
float penumbra(Texture2D<float4> map, float3 at, float2 turn, float2 texel, float radius, float wide, float bias, float sharp, bool behind, float three)
{
    float reach = radius * ((wide * 0.5f + 0.5f) * 2.0f);
    // the point (cos', sin') turned by the angle: (cos cos' - sin sin', cos sin' + sin cos')
    float2 across = texel.x * (radius * turn.yx) * float2(1.0f, -1.0f), down = (0.25f * texel.y) * (radius * turn);
    float slope = reach * bias, deep = 0.0f, much = 0.0f;
    bool hit[12];
    float depth[12];
    [unroll] for (uint i = 0u; i < 12u; i++)
    {
        float3 s = SPIRAL[i];
        float2 uv = float2(mad(s.z, mad(s.x, across.x, s.y * across.y), at.x), mad(s.z, mad(s.x, down.x, s.y * down.y), at.y));
        depth[i] = map.SampleLevel(clamp_point, uv, 0.0f).x;
    }
    [unroll] for (uint j = 0u; j < 12u; j++)
    {
        hit[j] = mad(-SPIRAL[j].z, slope, at.z) > depth[j];
        float w = hit[j] ? asfloat(WEIGHT[j]) : 0.0f;
        deep = mad(w, depth[j], deep);
        much += w;
    }
    float q = far_away(deep, much, at.z, sharp, radius), q2 = q * q;
    float lit = behind ? 0.0009765625f : 0.000325520843f * three;
    [unroll] for (uint k = 0u; k < 12u; k++) lit += hit[k] ? 0.0f : saturate(min(RING[k + 1u], q2) - RING[k]);
    float x = lit * (1.0f / q2);
    if (behind) x *= 0.333333343f * three;
    float x2 = x * x;
    return mad(saturate(3.0f * q) * wide, mad(x2, mad(x, -2.0f, 3.0f), -x2), x2);
}

// The light of the coloured things in the map beside it (table 0 +0x3e0 its colour, +0x420 its depth): the search at the
// same twelve points in both maps, then the colour at six points of a second spiral.
static const float3 SPIRAL6[6] = {
    float3(-0.866025388f, 0.50000006f, 0.125f), float3(-3.37766238e-7f, 1.0f, 0.268957138f), float3(0.866025269f, 0.500000238f, 0.445528179f),
    float3(0.866025031f, -0.500000715f, 0.649519026f), float3(5.96244054e-8f, -1.0f, 0.877641559f), float3(-0.866024971f, -0.500000775f, 1.12756920f) };
static const float RING6[7] = { 0.0009765625f, 0.015625f, 0.0723379403f, 0.198495358f, 0.421874970f, 0.770254731f, 1.27141225f };

float penumbra_coloured(float3 at, float2 turn, float2 texel, float radius, float wide, float bias, float sharp, bool behind, float three, out float3 colour)
{
    Texture2D<float4> map = tex(0x360u), map_depth = tex(0x420u), map_colour = tex(0x3e0u);
    float slope = radius * ((wide * 0.5f + 0.5f) * 2.0f) * bias;
    float2 across = texel.x * (radius * turn.yx) * float2(1.0f, -1.0f), down = (0.25f * texel.y) * (radius * turn);
    bool hit[12], hit_coloured[12];
    float2 deep = 0.0f, much = 0.0f;
    [unroll] for (uint i = 0u; i < 12u; i++)
    {
        float3 s = SPIRAL[i];
        float2 uv = float2(mad(s.z, mad(s.x, across.x, s.y * across.y), at.x), mad(s.z, mad(s.x, down.x, s.y * down.y), at.y));
        float2 depth = float2(map.SampleLevel(clamp_point, uv, 0.0f).x, map_depth.SampleLevel(clamp_point, uv, 0.0f).x);
        float z = mad(-s.z, slope, at.z);
        hit[i] = z > depth.x;
        hit_coloured[i] = z > depth.y;
        float2 w = float2(hit[i] ? asfloat(WEIGHT[i]) : 0.0f, hit_coloured[i] ? asfloat(WEIGHT[i]) : 0.0f);
        deep = mad(w, depth, deep);
        much += w;
    }
    float q = far_away(deep.x, much.x, at.z, sharp, radius), q2 = q * q;
    float lit = behind ? 0.0009765625f : 0.000325520843f * three;
    [unroll] for (uint k = 0u; k < 12u; k++) lit += hit[k] ? 0.0f : saturate(min(RING[k + 1u], q2) - RING[k]);
    float x = lit * (1.0f / q2);
    if (behind) x *= 0.333333343f * three;

    float3 c = 1.0f;
    if (at.z > map_depth.SampleLevel(clamp_point, at.xy, 0.0f).x)
    {
        // The level of detail is the depth itself, as on the console.
        float3 s = map_colour.SampleLevel(clamp_linear, float2(mad(texel.x, 2.0f * turn.x, at.x), mad(texel.y, 0.5f * turn.y, at.y)), at.z).xyz
                 + map_colour.SampleLevel(clamp_linear, float2(mad(texel.x, -turn.y, at.x), mad(texel.y, 0.25f * turn.x, at.y)), at.z).xyz
                 + map_colour.SampleLevel(clamp_linear, float2(mad(texel.x, 0.5f * turn.x, at.x), mad(texel.y, -0.125f * turn.y, at.y)), at.z).xyz;
        c = mad(mad(0.333333343f, s, -1.0f), 0.333333343f * three, 1.0f);
    }
    float k = far_away(deep.y, much.y, at.z, sharp, radius);
    k *= k;
    float3 sum = 0.0009765625f * c;
    [unroll] for (uint j = 0u; j < 6u; j++)
    {
        float3 s = SPIRAL6[j];
        float w = saturate(min(RING6[j + 1u], k) - RING6[j]);
        float3 there = map_colour.SampleLevel(clamp_point, float2(mad(s.z, mad(s.x, across.x, s.y * across.y), at.x), mad(s.z, mad(s.x, down.x, s.y * down.y), at.y)), 0.0f).xyz;
        sum += hit_coloured[j] ? w * there : w;
    }
    colour = sum * (1.0f / k);

    float x2 = x * x;
    return mad(saturate(3.0f * q) * wide, mad(x2, mad(x, -2.0f, 3.0f), -x2), x2);
}

// ---- a pixel, as the steps fill it in ----
struct Pixel
{
    uint2 p;
    float2 pf;
    uint tile_flags;
    Bytes screen, frame, view, casc;     // the target's size and the lens; the frame; the view; the cascades
    float4 size;                         // width, height, 1 / width, 1 / height
    // read_surface
    uint stencil, region, id, kind;
    float4 g560;
    float3 N, sun;
    float fourth, thick, thick_most, g680x;
    // find_place
    float near_, reach1, z, dist, noise, veil, NS;
    float3 ray;
    float2 turn;
    uint number;
    bool through;
};
// Where the point lies in the shadow map, and what the search takes.
struct Cascade
{
    uint which;
    bool behind;                         // the surface looks away from the light
    float2 uv, texel;
    float z, scale_z, bias, sharp, radius, wide;
    float4 edge;                         // how near the point is to the border of each cascade, 1 at it
#if STEADY_EDGE
    float z_opposite;                    // `z` for the opposite angle: the same but for its dither
#endif
};

bool read_surface(inout Pixel x)
{
    x.stencil = utex(0x320u).Load(int3(x.p, 0)).y; x.region = x.stencil & 7u;
    float4 g680 = tex(0x680u).Load(int3(x.p, 0));
    x.id = uint(255.0f * tex(0x3c0u).Load(int3(x.p, 0)).w) & 31u; x.kind = KIND[x.id];
    x.g560 = tex(0x560u).Load(int3(x.p, 0));
    x.sun = raw(view1(0x0u)).f4(272u).xyz;
    x.N = octa(g680.yzw);
    [branch] if (x.region == 7u) return false;
    x.frame = raw(view0(0x140u));
    x.thick_most = x.frame.f(308u);
    x.thick = x.thick_most * (mad(x.g560.x, 5.759041786f, -2.879521f) * abs(mad(x.g560.x, 2.0f, -1.0f)));
    x.g680x = 1.0f - g680.x;
    float4 g440 = tex(0x440u).Load(int3(x.p, 0));
    x.fourth = g440.w;
    if ((x.kind & 0x80u) == 0u)
    {
        if ((x.kind & 0x2400u) != 0u) x.fourth = second_normal(x.p, x.size.x, g440, x.g560.x, x.N, x.kind, x.thick, x.g680x);
        else x.fourth = fourth_value(g440.w, x.id, x.kind);
    }
    return (x.kind & 0x490u) != 0u || 0.0f <= 0.01f - sum3(x.N, x.sun);
}

// False where the title has no cascades (the light is then 0 and its colour white).
bool find_place(inout Pixel x, out Cascade c)
{
    c = (Cascade)0;
    x.view = constants(view1(0x120u)); x.casc = constants(view1(0xe0u));
    float4 v0 = x.view.f4(0u), v16 = x.view.f4(16u), v32 = x.view.f4(32u), v48 = x.view.f4(48u);
    float2 jitter = x.view.f4(64u).xy, lens = x.screen.f4(8u).xy;
    x.near_ = lens.x; x.reach1 = lens.y + 1.0f;
    x.z = x.near_ * (1.0f / (x.reach1 - abs(tex(0x540u).Load(int3(x.p, 0)).x)));
    float2 ndc = float2(mad(x.size.z * (x.pf.x + 0.5f), 2.0f, -1.0f), mad(x.size.w * (x.pf.y + 0.5f), -2.0f, 1.0f));
    float2 e = float2(v0.w * (jitter.x + ndc.x), v16.w * (jitter.y + ndc.y));
    float3 ray = mad(v16.xyz, e.y, v0.xyz * e.x) - v32.xyz;
    x.ray = ray;
    x.dist = x.z;
    if (x.g680x == 0.0f && (x.kind & 0x40u) != 0u) x.dist = x.near_ * (1.0f / (x.reach1 - tex(0x4a0u).Load(int3(x.p, 0)).x));
    float3 P = mad(x.dist, ray, v48.xyz);
    Bytes casc = x.casc;
    float3 r0 = casc.f4(0u).xyz, r1 = casc.f4(16u).xyz;
    float4 r2 = casc.f4(32u);

    x.veil = 1.0f;
    if ((x.tile_flags & 8u) != 0u)
    {
        // the clouds
        float4 a = casc.f4(528u), b = casc.f4(544u), d = casc.f4(560u);
        float2 lim = asfloat(raw(view0(0x120u)).load4(580u).xy);
        float3 q = float3(a.w + mad(a.z, P.z, mad(a.y, P.y, a.x * P.x)), b.w + mad(b.z, P.z, mad(b.y, P.y, b.x * P.x)), d.w + mad(d.z, P.z, mad(d.y, P.y, d.x * P.x)));
        float2 o = abs(mad(q.xy, 2.0f, -1.0f));
        float3 t = 0.0f;
        float edge = 1.0f;
        if (o.x <= 1.0f && o.y <= 1.0f)
        {
            t = tex(0x4e0u).SampleLevel(clamp_linear, q.xy, 1.0f).xyz;
            edge = saturate(10.0f * (max(o.x, o.y) - 0.9f));
        }
        float v = saturate(exp2(-1.442695f * min(t.z, max(mad(t.y, q.z, -t.x), 0.0f))) + lim.y);
        x.veil = mad(lim.x - v, edge, v);
    }

    x.number = x.frame.load(1520u);
    x.noise = min(frac(mad(0.618034f, float(x.number & 63u), tex_array(0x5e0u).Load(int4(x.p & 63u, 0, 0)).x)), 0.99999994f);
    sincos(x.noise * 6.28318548f, x.turn.x, x.turn.y);
    bool leaf = false;
    x.through = false;
    if (x.region == 0u && 0.0f < x.fourth)
    {
        uint k = uint(255.0f * x.g560.z) | (uint(255.0f * x.g560.w) << 8u);
        uint w = raw_at(raw(view0(0x60u)), (raw_at(raw(view0(0x260u)), k * 48u + 12u) >> 16u) * 32u + 24u);
        x.through = (w & 0x100000u) != 0u;
        leaf = (w & 0x300000u) == 0x200000u;
    }
    x.NS = sum3(x.sun, x.N);
    if (casc.load(60u) == 0u) return false;

    // the first cascade that holds the point, from the nearest
    float3 L = x.dist * float3(mad(r2.x, ray.z, mad(r1.x, ray.y, r0.x * ray.x)), mad(r2.y, ray.z, mad(r1.y, ray.y, r0.y * ray.x)), mad(r2.z, ray.z, mad(r1.z, ray.y, r0.z * ray.x)));
    float4 texel = casc.f4(336u), spread = casc.f4(96u);
    float side = mad(-r2.w, x.noise, 0.5f);
    float3 c0 = mad(casc.f4(144u).xyz, L, casc.f4(208u).xyz), c1 = mad(casc.f4(160u).xyz, L, casc.f4(224u).xyz);
    float3 c2 = mad(casc.f4(176u).xyz, L, casc.f4(240u).xyz), at = mad(casc.f4(192u).xyz, L, casc.f4(256u).xyz);
    c.edge = max(abs(float4(c0.x, c1.x, c2.x, at.x)), abs(float4(c0.y, c1.y, c2.y, at.y)));
    if (casc.load(452u) != 0u) c.edge = max(c.edge, 5.00000048f * max(abs(float4(c0.z, c1.z, c2.z, at.z) - 0.5f) - 0.4f, 0.0f));
    c.which = 3u;
    if (c.edge.z < mad(spread.z, -texel.z, side)) { c.which = 2u; at = c2; }
    if (c.edge.y < mad(spread.y, -texel.z, side)) { c.which = 1u; at = c1; }
    if (c.edge.x < mad(spread.x, -texel.z, side))
    {
        bool allowed = true;
        if (x.frame.load(1324u) != 0x3f800000u)
        {
            uint i = uint(x.size.x) * x.p.y + x.p.x;
            allowed = ((1u << (i & 31u)) & raw_at(raw(view0(0x220u)), (i >> 5u) * 4u)) != 0u;
        }
        if (allowed) { c.which = 0u; at = c0; }
    }

    // how far the point is moved towards the light: a thin leaf less, a slanting surface more
    float slim = clamp(-sum3(x.N, ray) * x.thick, -abs(0.5f * x.thick_most), abs(0.5f * x.thick_most));
    slim = mad(1.5f, abs(slim), x.id != 6u ? min(abs(x.thick), x.thick_most * 0.5f) * 0.5f : 0.0f);
    c.scale_z = casc.f(152u + 16u * c.which); c.bias = casc.f(272u + 4u * c.which);
    float slope = casc.f(288u + 4u * c.which), most = casc.f(304u + 4u * c.which);
    c.uv = float2(0.5f + at.x, 0.25f * ((float(c.which) + 0.5f) + at.y));
    c.texel = texel.zw;
    c.behind = 0.0f < x.NS;
    float ease = 1.0f / mad(2.0f * float(c.which), saturate(-0.05f * (x.dist - 35.0f)), 1.0f);
    float grade = min(mad(saturate(x.NS + 1.0f) * (1.0f / texel.x), slope, c.bias), most);
    float fixed_ = c.bias, times = x.noise;
    if (leaf && c.behind && c.which == 0u)
    {
        float k = mad(7.0f, 1.0f - abs(x.NS), 2.0f);
        times = k + x.noise;
        fixed_ = k * c.bias;
    }
    c.z = mad(-grade, times, mad(-(ease * slim), c.scale_z, at.z) - fixed_);
#if STEADY_EDGE
    // (`times` is the noise and, for a leaf turned away, a number besides: the noise alone goes round.)
    c.z_opposite = mad(-grade, (times - x.noise) + frac(x.noise + 0.5f), mad(-(ease * slim), c.scale_z, at.z) - fixed_);
#endif

    float misty = saturate(fog(P, saturate(1.33333337f * (1.0f - x.veil)), r2.z));
    float4 pen = casc.f4(80u);
    c.sharp = mad(pen.y, misty, pen.x) * casc.f(112u + 4u * c.which);
    c.radius = spread[c.which];
    float open_ = (x.stencil & 8u) == 0u ? tex(0x760u).Load(int3(x.p, 0)).x : 1.0f;
    if (0.0f < open_) { c.radius *= mad(pen.z - 1.0f, open_, 1.0f); c.wide = open_; }
    return true;
}

// Three compares around the place, the sum of them.
float compare3(Pixel x, Cascade c)
{
    Texture2D<float4> map = tex(0x360u);
    return map.SampleCmpLevelZero(shadow_less, float2(mad(c.texel.x, 2.0f * x.turn.x, c.uv.x), mad(c.texel.y, 0.5f * x.turn.y, c.uv.y)), c.z)
         + map.SampleCmpLevelZero(shadow_less, float2(mad(c.texel.x, -x.turn.y, c.uv.x), mad(c.texel.y, 0.25f * x.turn.x, c.uv.y)), c.z)
         + map.SampleCmpLevelZero(shadow_less, float2(mad(c.texel.x, 0.5f * x.turn.x, c.uv.x), mad(c.texel.y, -0.125f * x.turn.y, c.uv.y)), c.z);
}
#if STEADY_EDGE
// The pixel and its place, turned to the opposite angle.
Pixel opposite(Pixel x) { x.turn = -x.turn; return x; }
Cascade opposite(Cascade c) { c.z = c.z_opposite; return c; }
#endif
// The shadow at the pixel's angle: the three compares, and the search where it is not `plain`.
float shadow_at(Pixel x, Cascade c, bool plain)
{
    float three = compare3(x, c), shade = 0.333333343f * three;
    [branch] if (!plain)
        shade = (!c.behind || 0.0001f <= shade) ? penumbra(tex(0x360u), float3(c.uv, c.z), x.turn, c.texel, c.radius, c.wide, c.bias, c.sharp, c.behind, three) : 0.0f;
    return shade;
}
// The same with the coloured things of the second map, always with the search.
float shadow_coloured_at(Pixel x, Cascade c, out float3 colour)
{
    float three = compare3(x, c), shade = 0.0f;
    colour = 1.0f;
    [branch] if (!c.behind || 0.0001f <= 0.333333343f * three)
        shade = penumbra_coloured(float3(c.uv, c.z), x.turn, c.texel, c.radius, c.wide, c.bias, c.sharp, c.behind, three, colour);
    return shade;
}
float shadow_coloured(Pixel x, Cascade c, out float3 colour)
{
    float shade = shadow_coloured_at(x, c, colour);
#if STEADY_EDGE
    float3 other;
    shade = 0.5f * (shade + shadow_coloured_at(opposite(x), opposite(c), other));
    colour = 0.5f * (colour + other);
#endif
    return shade;
}
// The shadow of what lets no light through. The search is not made in the last cascade, for a radius below two texels
// and where the least and the most depth around (+0x520) say that it finds nothing.
float shadow(Pixel x, Cascade c, out bool searched)
{
    bool plain = c.which == 3u || 2.0f > c.radius;
    if (x.view.load(292u) != 0u && !plain)
    {
        float2 lo_hi = tex(0x520u).SampleLevel(clamp_point, c.uv, 0.0f).xy;
        plain = !(2.0f < (c.z - lo_hi.x) * c.sharp) || c.z > mad(0.5f, c.scale_z, lo_hi.y);
    }
    searched = !plain;
    float shade = shadow_at(x, c, plain);
#if STEADY_EDGE
    shade = 0.5f * (shade + shadow_at(opposite(x), opposite(c), plain));
#endif
    return shade;
}

// Fades both out towards the end of the last cascade, then the leaf's own shadow and the clouds. The light; `outside`
// is 1 where no cascade reaches.
void fade(Pixel x, Cascade c, inout float shade, inout float3 colour, out float outside)
{
    float add = 0.0f;
    outside = 1.0f;
    uint2 how = x.casc.load4(136u).xy;
    if (how.x != 0u)
    {
        float f = min(1.0f, min(min(c.edge.x, c.edge.y), c.edge.z));
        f = int(asfloat(how.y)) == 3 ? f : min(f, c.edge.w);
        add = saturate(mad(f, 16.6666679f, -7.0f)); add *= add;
        outside = saturate(mad(f, 16.6666679f, -6.0f));
    }
    shade = saturate(add + shade);
    colour = saturate(add + colour);
}
float veiled(Pixel x, float shade)
{
    if (x.through)
    {
        float t = saturate(5.0f * x.NS);
        shade *= saturate(mad(-(t * t), -2.0f * t + 3.0f, 1.0f));
    }
    return 0.0001f < shade ? shade * x.veil : shade;
}

// What the half-size picture (+0x6e0, its depth +0x6a0) leaves of the light, from four places turned from pixel to
// pixel, or the picture's own pixel where it is as large as the target.
float half_size(Pixel x, uint set, float f)
{
    float keep = ((set >> 1u) & 1u) != 0u ? 0.0f : f;
    if ((set & 2u) != 0u)
    {
        float mine = 0.00392156886f * float(utex(0x6e0u).Load(int3(x.p, 0)).x & 0xffu);
        return saturate(mad(mine, mine, keep));
    }
    float2 c = min(frac(0.333333343f * float2(x.p + x.frame.load4(1532u).xy)), 0.99999994f);
    uint n = (x.number + uint(int(mad(9.0f, c.y, 3.0f * c.x)))) % 9u;
    float turns = n != 0u ? 0.1f * float((0x18476352u >> (((n << 2u) + 0x1cu) & 0x1cu)) & 15u) : 0.9f;
    float2 sc; sincos(turns * 0.5f * 6.28318548f, sc.x, sc.y); sc *= 1.05f;
    uint xl = uint(x.pf.x - sc.y) >> 1u, xs = uint(x.pf.x + sc.x) >> 1u, xr = uint(x.pf.x + sc.y) >> 1u;
    uint yd = uint(x.pf.y + sc.x) >> 1u, yc = uint(x.pf.y + sc.y) >> 1u, yu = uint(x.pf.y - sc.x) >> 1u;
    Texture2D<float4> hd = tex(0x6a0u);
    Texture2D<uint4> hv = utex(0x6e0u);
    float4 d = float4(hd.Load(int3(xl, yd, 0)).x, hd.Load(int3(xs, yc, 0)).x, hd.Load(int3(xr, yu, 0)).x, hd.Load(int3(xl, yu, 0)).x);
    uint4 v = uint4(hv.Load(int3(xl, yd, 0)).x, hv.Load(int3(xs, yc, 0)).x, hv.Load(int3(xr, yu, 0)).x, hv.Load(int3(xl, yu, 0)).x);
    uint own = hv.Load(int3(x.p >> 1u, 0)).x;
    float4 w = select(abs(mad(-abs(x.dist), 1.0f / abs(d), 1.0f)) < 0.075f, 1.0f, 0.0f);
    float4 b = 0.00392156886f * float4(v & 0xffu); b *= b;
    float ws = ((w.x + w.y) + w.z) + w.w, mine = 0.00392156886f * float(own & 0xffu);
    bool marked = ((own | v.x | v.y | v.z | v.w) & 0x2000u) != 0u;
    float r = ws == 0.0f ? (marked ? 0.0f : mine * mine) : dot(b, w) * (1.0f / ws);
    return marked ? r : saturate(r + keep);
}

// ---- the march on the screen ----

struct March { float3 p, d; float h, noise, grow; bool by_thickness; float far, thick, shade, thick_near, shade_near, gap; };
// One sample of the march on the screen: what is left of the light. rest: shade of a depth without the sign.
float seen(inout March m, Texture2D<float4> depth, float rest)
{
    float3 q = mad(m.d, m.noise, m.p);
    float z = depth.SampleLevel(border_point, q.xy, 0.0f).x, a = abs(z), s = z < 0.0f ? m.shade_near : rest;
    bool hit;
    if (m.by_thickness) hit = (m.far - q.z) < (z < 0.0f ? m.thick_near : m.thick) * (m.far - a) && !(a < q.z);
    else { float half_ = m.gap * m.h; hit = abs((half_ + q.z) - a) < half_; }
    m.p += m.d; m.d *= m.grow; m.h *= m.grow;
    return hit ? 1.0f - s : 1.0f;
}

// What the march leaves for the second part of a program: its state, the light left so far, and how much of it counts.
struct Marching
{
    March m;
    uint slot, type;
    float left, back_side, near_fade;
    bool near_edge;                      // this pixel has met a depth below 0 at its fifth step
};

// Sets the march up and takes its first four steps, and the other eight too where the title's word (its bit 5) does not
// make them depend on the pixels around. `f` is 0 inside the cascades and 1 beyond them.
void start_march(Pixel x, float f, inout Marching r)
{
    Bytes view = x.view;
    March m;
    f = saturate(mad(f, -2.0f, 1.0f));
    bool bit3 = (x.stencil & 8u) != 0u, person = (x.stencil & 3u) == 1u || bit3;
    bool still = f == 0.0f, far = person && still;
    float4 c96 = view.f4(96u), c112 = view.f4(112u), c240 = view.f4(240u), c256 = view.f4(256u), c272 = view.f4(272u);
    float3 Q = mad(c96.w, x.N * x.z, x.z * x.ray);
    float thick_a, sq, shade_b, len;
    if (far) { float4 c = view.f4(180u); thick_a = c.y; sq = view.f(152u); shade_b = c240.z; len = c.x; }
    else { thick_a = mad(c112.y, f, c96.y); sq = mad(c112.z, f, c96.z); shade_b = mad(c240.y, f, c240.x); len = mad(c112.x, f, c96.x); }
    if (!still)
    {
        float t = saturate((x.z - c256.x) * (1.0f / (c256.y - c256.x)));
        t = (t * t) * (-2.0f * t + 3.0f);
        sq = mad(c272.x - sq, t, sq); len = mad(c256.w - len, t, len); shade_b = mad(t, c256.z - shade_b, shade_b);
    }
    float other = bit3 ? 0.9f : c272.y;
    if ((x.stencil & 0x40u) != 0u || far || ((x.kind & 0xc20u) == 0u && x.region != 5u && 0.0f < x.fourth))
    {
        // Moved off the surface along the normal of the depth picture, from the next pixel on each axis.
        float4 q0 = x.screen.f4(16u), q1 = x.screen.f4(32u); float q2 = x.screen.f(48u);
        float4 size = x.size;
        float2 pf = x.pf, step_ = select(pf == size.xy - 1.0f, -1.0f, 1.0f);
        int2 edge = int2(size.xy - 1.0f), beside = clamp(int2(x.p) + int2(step_), 0, edge), here = clamp(int2(x.p), 0, edge);
        float dx = tex(0x540u).Load(int3(beside.x, here.y, 0)).x, dy = tex(0x540u).Load(int3(here.x, beside.y, 0)).x;
        float2 s = float2(mad(((pf.x + 0.5f) * 2.0f), size.z, -1.0f), mad(-((pf.y + 0.5f) * 2.0f), size.w, 1.0f));
        float2 sn = float2(mad(step_.x * 2.0f, size.z, s.x), mad(-(step_.y * 2.0f), size.w, s.y));
        float3 cx = float3(q0.x, q0.w, q1.z), cy = float3(q0.y, q1.x, q1.w), cw = float3(q0.z, q1.y, q2);
        float3 own = x.z * x.ray;
        float3 a = mad(mad(cx, sn.x, mad(cy, s.y, cw)), x.near_ * (1.0f / (x.reach1 - abs(dx))), -own);
        float3 b = mad(mad(cx, s.x, mad(cy, sn.y, cw)), x.near_ * (1.0f / (x.reach1 - abs(dy))), -own);
        float3 G = unit_or_nan(unit_or_nan(cross(b, a)) * (step_.x != step_.y ? -1.0f : 1.0f));
        float g = sum3(G, x.N); g *= g;
        Q = mad(saturate(mad(-g, g, 1.0f)) * mad(0.005f, x.noise, 0.005f), G, Q);
    }
    len *= max(x.z, far ? 0.4f : 2.5f);
    float dark = sqrt(sq);
    r.type = view.load(252u);
    uint now = r.type;
    if (still) len = min(far ? 0.2f : 8.0f, len);
    else { len = mad(mad(len, mad(0.65f, f, 1.0f), -8.0f), f, 8.0f); if (f > x.noise) now &= 0xffffffefu; }
    r.back_side = x.NS < 0.0f ? 1.0f : 0.0f;
    r.near_fade = saturate(((x.region - 3u) > 1u && !far ? view.f(156u) : 0.0125f) * x.z);

    // from the point towards the sun, on the screen
    float3 E = Q - x.sun * len;
    float4 ce = view.f4(544u) + mad(view.f4(528u), E.z, mad(view.f4(512u), E.y, view.f4(496u) * E.x));
    Bytes c100 = constants(view1(0x100u));
    float2 cs = c100.f4(408u).xy + mad(c100.f4(392u).xy, Q.z, mad(c100.f4(376u).xy, Q.y, c100.f4(360u).xy * Q.x));
    float iw = 1.0f / ce.w, steps = 1.0f / (far ? 6.0f : 32.0f);
    float3 end = float3(((ce.x + ce.w) * 0.5f) * iw, ((ce.w - ce.y) * 0.5f) * iw, ce.z * iw);
    float2 uv0 = x.size.zw * (x.pf + 0.5f);
    float z0 = cs.x * (1.0f / cs.y);
    m.d = float3(end.xy - uv0, end.z - z0) * steps;
    float2 px = x.size.xy * m.d.xy;
    m.p = mad(m.d * (view.load(296u) != 0u ? 2.0f : 1.0f), rsqrt(mad(px.x, px.x, px.y * px.y)), float3(uv0, z0));
    m.h = steps; m.noise = x.noise; m.grow = far ? 1.15f : 1.25f;
    m.by_thickness = ((r.type >> 9u) & 1u) == 0u;
    m.far = view.f(60u) + 1.0f;
    m.gap = max(abs(end.z - m.p.z), m.p.z - (end.z - m.p.z));
    m.thick = thick_a; m.shade_near = dark;
    m.thick_near = (r.type & 4u) != 0u ? shade_b : thick_a;
    m.shade = (r.type & 4u) != 0u ? other : dark;
    r.slot = min((constants(view0(0x880u)).load(536u) << 5u) >> 5u, TITLE_LIMIT);
    Texture2D<float4> depth = ResourceDescriptorHeap[r.slot];
    r.left = 1.0f;
    [unroll] for (uint i = 0u; i < 4u; i++) r.left *= seen(m, depth, m.shade);
    if ((r.type & 0x20u) == 0u)
    {
        float rest = (now & 0x10u) == 0u ? m.shade : 0.0f;
        [unroll] for (uint j = 0u; j < 8u; j++) r.left *= seen(m, depth, rest);
    }
    else r.near_edge = 0.0f > tex(0x540u).SampleLevel(border_point, mad(end.xy - m.p.xy, x.noise, m.p.xy), 0.0f).x;
    r.m = m;
}
// The other eight steps, and what the march leaves of the light. `any_near`: some pixel of the console's wave has met a
// depth below 0.
float finish_march(Marching r, bool any_near)
{
    if ((r.type & 0x20u) != 0u && any_near)
    {
        Texture2D<float4> depth = ResourceDescriptorHeap[r.slot];
        [unroll] for (uint j = 0u; j < 8u; j++) r.left *= seen(r.m, depth, 0.0f);
    }
    float base = mad(r.left - 1.0f, r.back_side, 1.0f);
    return saturate(mad(r.left - base, r.near_fade, base));
}

// ---- the group ----
// The console runs 64 threads a wave, four rows of 16; `row4` is a pixel's wave. A thread's place in the group is chosen
// so that a host wave of 32 is 8 x 4 pixels of one console wave.
uint2 place_in_tile(uint gi) { return uint2((gi & 7u) | ((gi >> 2u) & 8u), ((gi >> 3u) & 3u) | ((gi >> 6u) << 2u)); }

// The tile's word and the pixel. False outside the target.
bool open_pixel(uint group, uint gi, out Pixel x)
{
    x = (Pixel)0;
    x.screen = raw(view1(0x80u));
    x.size = x.screen.f4(68u);
    uint first = raw(view1(0x20u)).load((constants(view1(0xc0u)).load(0u) & 31u) << 3u);
    RWBuffer<uint> tiles = ResourceDescriptorHeap[min(view0(0x780u), NULL_SLOT)];
    uint tile = tiles[min(first + group + ud[1].w, MAX_INDEX)];
    x.tile_flags = tile >> 16u;
    x.p = (uint2(tile & 0xffu, (tile >> 8u) & 0xffu) << 4u) + place_in_tile(gi);
    x.pf = float2(x.p);
    return x.size.x > x.pf.x && x.size.y > x.pf.y;
}
void write_pixel(Pixel x, float lift, float light, float3 colour)
{
    light = mad(lift, 1.0f - light, light);
    colour = mad(lift, 1.0f - colour, colour);
    target(0x7e0u)[x.p] = sqrt(light);
    target(0x7c0u)[x.p] = float4(colour, colour.x);
}
// Bit 14 of the tile's own word, past the list: some pixel of it has a soft edge. The passes after this one read it.
void mark_tile(Pixel x, bool searched)
{
    if (WaveActiveAnyTrue(searched) && WaveIsFirstLane())
    {
        RWBuffer<uint> tiles = ResourceDescriptorHeap[min(view0(0x780u), NULL_SLOT)];
        uint nx = (uint(x.size.x) + 15u) >> 4u, ny = (uint(x.size.y) + 15u) >> 4u;
        InterlockedOr(tiles[min((nx * (x.p.y >> 4u) + (x.p.x >> 4u)) + ((ny * nx) << 1u), MAX_INDEX)], 0x4000u);
    }
}

#endif
