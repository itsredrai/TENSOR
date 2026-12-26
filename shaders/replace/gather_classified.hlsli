#ifndef LARP_GATHER_CLASSIFIED_INCLUDED
#define LARP_GATHER_CLASSIFIED_INCLUDED

// CS_Gather_Classified_<n>: the march through air, fog and clouds, one ray for a pixel of the small target, for the tiles
// (8 x 4 pixels, one group each) that the classification put on list n. Six programs of one source:
//   8bbcbda6008eaa37  n = 2    CLOUDS      776d835da5ffa646  n = 18   CLOUDS: the same code, another list
//   c7feccae4e01e454  n = 0                84eafa50504bc9ef  n = 16           the same code, another list
//   bc6ca78d5425c179  n = 1    LIGHTS: also the volumes of fog that stand in the world
//   915ed81ea580a276  n = 3    CLOUDS and LIGHTS
//
// What it gains over the translation: that one tests the factors of every product for 0 (the console's 0 * anything = 0),
// 340 to 500 products a program, because the programs hold compares of a number's class. Here only the products where a
// factor can be infinite while the other is 0 do so (mul_leg). Every float is `precise` and every mad stands where the console has one,
// in the console's order, so the results are the console's; the translation lets the driver fuse more than that.
// The march ends after 9,999 steps as on the console (the translation leaves the program after 4,096 turns of a loop).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // ud[1].x table 0, .y table 1, .w the dispatch's first group
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

#if CLOUDS
SamplerState samp_clamp : register(s0, space0);          // 00000092 00c00000 14500000
SamplerState samp_clamp_mips : register(s1, space0);     // 00000092 00c00000 18500000
SamplerState samp_layers : register(s2, space0);         // 00000180 00c00000 14500000
SamplerState samp_wrap : register(s3, space0);           // 00000000 00c00000 14500000
SamplerState samp_wrap_mips : register(s4, space0);      // 00000000 00c00000 18500000
SamplerState samp_border : register(s5, space0);         // 000001b6 00c00000 18500000
SamplerState samp_points : register(s6, space0);         // 00000092 00c00000 14000000
SamplerComparisonState samp_depth : register(s7, space0); // 00003092 00c00000 18500000
#else
SamplerState samp_clamp : register(s0, space0);
SamplerState samp_clamp_mips : register(s1, space0);
SamplerState samp_wrap : register(s2, space0);
SamplerState samp_border : register(s3, space0);
SamplerState samp_wrap_mips : register(s4, space0);
SamplerState samp_points : register(s5, space0);
SamplerComparisonState samp_depth : register(s6, space0);
#endif

static const uint MAX_INDEX = 134217727u;

uint list_word(uint t, uint b) { return table_lists.Load((((t == 0u ? ud[1].x : ud[1].y) >> 5u) << 2u) + (b >> 3u)); }
bool in_heap(uint e) { return int(e) < 0; }
uint view_slot(uint e) { return min(in_heap(e) ? HEAP_VIEW_SLOT : e, NULL_SLOT); }
uint cbv_base(uint e) { return in_heap(e) ? e << 4u : 0u; }
uint raw_base(uint e) { return in_heap(e) ? e << 4u : view_shifts.Load(min(e, 2097151u) << 2u); }
uint tex_slot(uint t, uint b) { return min(list_word(t, b), NULL_SLOT); }

float mul_leg(float a, float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }
float max3(float a, float b, float c) { return max(max(a, b), c); }

// The dither of the frame, then the corners of a cell, as they stand behind the console's code.
static const uint TABLE[31] = { 0u, 2u, 1u, 3u, 0u, 0u, 0u, 0x3f000000u, 0u, 0u, 0u, 0x3f000000u, 0u, 0u, 0u, 0x3f000000u, 0x3f000000u, 0x3f000000u, 0u, 0x3f000000u, 0u, 0x3f000000u, 0u, 0x3f000000u, 0x3f000000u, 0x3f000000u, 0x3f000000u, 0x3f000000u, 0u, 0u, 0u };
uint table_at(uint i) { return TABLE[min(i, 30u)]; }

#define VIEW(name, t, b, base) const uint e_##name = list_word(t, b), b_##name = base(e_##name); const ByteAddressBuffer v_##name = ResourceDescriptorHeap[view_slot(e_##name)]
#define TEX(type, name, t, b) const type name = ResourceDescriptorHeap[tex_slot(t, b)]
#define F1(name, o) asfloat(v_##name.Load(b_##name + (o)))
#define F2(name, o) asfloat(v_##name.Load2(b_##name + (o)))
#define F3(name, o) asfloat(v_##name.Load3(b_##name + (o)))
#define F4(name, o) asfloat(v_##name.Load4(b_##name + (o)))
#define U1(name, o) v_##name.Load(b_##name + (o))
#define P precise

#define PARAM(name) ByteAddressBuffer v_##name, uint b_##name
#define ARG(name) v_##name, b_##name

// ---------------------------------------------------------------------------------------------------
// The sun's four shadow cascades: they lie one above the other in the atlas.

struct Cascade { uint k; float3 at; float edge; };

float cascade_edge(float3 at, bool by_depth)
{
    P float e = max(abs(at.x), abs(at.y));
    if (by_depth) { P float d = max(0.0f, abs(at.z + -0.5f) + -0.4f); e = max(5.0000005f * d, e); }
    return e;
}

Cascade cascade_of(PARAM(shadow), float3 p, float limit, bool by_depth, bool first)
{
    P float3 a0 = mad(F3(shadow, 0x90u), p, F3(shadow, 0xd0u)), a1 = mad(F3(shadow, 0xa0u), p, F3(shadow, 0xe0u));
    P float3 a2 = mad(F3(shadow, 0xb0u), p, F3(shadow, 0xf0u)), a3 = mad(F3(shadow, 0xc0u), p, F3(shadow, 0x100u));
    P float e0 = cascade_edge(a0, by_depth), e1 = cascade_edge(a1, by_depth), e2 = cascade_edge(a2, by_depth), e3 = cascade_edge(a3, by_depth);
    Cascade c;
    c.k = (limit > e0 && first) ? 0u : limit > e1 ? 1u : limit > e2 ? 2u : 3u;
    P float3 a = c.k == 0u ? a0 : c.k == 1u ? a1 : c.k == 2u ? a2 : a3;
    P float y = (float(c.k) + 0.5f) + a.y;
    P float3 at = float3(0.5f + a.x, 0.25f * y, a.z);
    c.at = at; c.edge = c.k == 0u ? e0 : c.k == 1u ? e1 : c.k == 2u ? e2 : e3;
    return c;
}
bool in_cascade(Cascade c) { return !(0.0f > c.at.z || 1.0f < c.at.z) && abs(c.edge) <= 0.5f; }

#if CLOUDS
// One of the four kinds of cloud where it covers `cover`, at the height `h` of the layer. The noises: broad (0x960's
// first frequency), middle (its second), fine (its third, which the march towards the light goes without).
float cloud_kind(PARAM(vol), uint kind, float h, float cover, float2 broad, float2 middle, float2 fine)
{
    P float4 f = F4(vol, 0x950u), a = F4(vol, kind), b = F4(vol, kind + 0x10u), c = F4(vol, kind + 0x20u), d = F4(vol, kind + 0x30u), e = F4(vol, kind + 0x40u);
    P float t = saturate(mad(h, c.w, c.z));
    P float4 g = mad(b - a, t, a);
    P float s = mad(e.y, middle.y, d.y * middle.x) * g.y;
    s = mad(mad(e.x, broad.y, d.x * broad.x), g.x, s);
    s = mad(mad(e.z, fine.y, d.z * fine.x), g.z, s);
    s = mad(e.w - d.w, cover, d.w) + s;
    s = max(0.0f, (g.w * saturate(c.x * cover)) * s);
    P float u = saturate(mad(abs(cover - s), f.y, f.x));
    P float r = mad(f.w - f.z, u, f.z) * s;
    return r;
}
float cloud_kind_light(PARAM(vol), uint kind, float h, float cover, float2 broad, float2 middle, float scale)
{
    P float4 f = F4(vol, 0x950u), a = F4(vol, kind), b = F4(vol, kind + 0x10u), c = F4(vol, kind + 0x20u), d = F4(vol, kind + 0x30u), e = F4(vol, kind + 0x40u);
    P float t = saturate(mad(h, c.w, c.z));
    P float4 g = mad(b - a, t, a);
    P float s = mad(e.w - d.w, cover, d.w);
    s = mad(mad(e.y, middle.y, d.y * middle.x), g.y, s);
    s = mad(mad(e.x, broad.y, d.x * broad.x), g.x, s);
    s = max(0.0f, (g.w * saturate(c.x * cover)) * s);
    P float u = saturate(mad(abs(mad(-s, scale, cover)), f.y, f.x));
    P float r = mad(f.w - f.z, u, f.z) * (scale * s);
    return r;
}
#endif

#if LIGHTS
[WaveSize(32)] // the group is one wave, as on the console: its pixels walk the volumes together
#endif
[numthreads(8, 4, 1)]
void main(uint3 group_id : SV_GroupID, uint3 thread : SV_GroupThreadID)
{
    VIEW(vol, 0u, 0xca0u, cbv_base);   // the volume's constants
    VIEW(air, 0u, 0xc60u, cbv_base);   // the atmosphere's
    VIEW(size, 0u, 0xc80u, cbv_base);
    VIEW(expo, 0u, 0xc0u, raw_base);
    VIEW(grid, 0u, 0x100u, raw_base);
    VIEW(far, 0u, 0x120u, raw_base);
    VIEW(light, 0u, 0x160u, raw_base);
    VIEW(sun, 1u, 0x0u, raw_base);
    VIEW(ray, 1u, 0x40u, raw_base);
    VIEW(shadow, 1u, 0x260u, cbv_base);
    VIEW(cam, 1u, 0x280u, cbv_base);

    // ---- the pixel: the tile's in the class's list, and of the 2 x 2 below it the one the depth pass took
    uint2 px;
    {
#if LIGHTS
        // a pixel's lane is its number in the tile, as on the console and in the translation: when several pixels write one
        // cell of the volumes at once, the card chooses by the lane
        thread.xy = uint2(WaveGetLaneIndex() & 7u, WaveGetLaneIndex() >> 3u);
#endif
        const Buffer<float4> tiles = ResourceDescriptorHeap[tex_slot(1u, 0x20u)];
        const uint tile = asuint(tiles.Load(min((U1(vol, 0x970u) * U1(vol, 0x974u)) * TILE_CLASS + (group_id.x + ud[1].w), MAX_INDEX)).x);
        px = uint2(((tile << 3u) & 0x7f8u) + thread.x, (((tile >> 8u) & 0xffu) << 2u) + thread.y);
    }
    const uint2 cell = px / 3u;
    P float depth;
    bool deepest;
    uint2 full;
    {
        TEX(Texture2D<float4>, half_depth, 1u, 0xa0u);
        const float2 d = half_depth.Load(int3(px, 0)).xy;
        const uint2 c = cell * 3u;
        P float m = max(0.0f, half_depth.Load(int3(c, 0)).y);
        [unroll] for (uint i = 1u; i < 9u; ++i) m = max(m, half_depth.Load(int3(c + uint2(i % 3u, i / 3u), 0)).y);
        depth = d.y;
        deepest = depth == m;
        const uint which = uint(d.x);
        full = uint2((px.x << 1u) | ((which == 1u || which == 2u) ? 1u : 0u), (px.y << 1u) | ((which == 2u || which == 3u) ? 1u : 0u));
    }
    P float2 uv = F2(vol, 0x1b0u) * (float2(full) + 0.5f);
    P float3 dir; // of the ray, 1 unit of depth long
    {
        P float x = mad(uv.x, 2.0f, -1.0f), y = mad(uv.y, -2.0f, 1.0f);
        P float3 rx = F3(ray, 0x10u), ry = F3(ray, 0x1cu), rz = F3(ray, 0x28u);
        dir = mad(float3(rx.x, ry.x, rz.x), x, mad(y, float3(rx.y, ry.y, rz.y), float3(rx.z, ry.z, rz.z)));
    }

    // ---- where the march begins: behind the nearest occluder of the pixel's block, where the mask has one
    P float start = 0.0f;
    {
        const uint2 q = uint2(F2(ray, 0x44u) * uv);
        const uint2 last = v_far.Load2(b_far + 0x384u) - 1u;
        TEX(Texture2D<uint4>, mask, 0u, 0x8e0u);
        if ((mask.Load(int3(min(last.x, q.x), min(last.y, q.y >> 4u), 0)).x & (1u << (q.y & 15u))) != 0u)
        {
            TEX(Texture2D<float4>, depths, 1u, 0x80u);
            const float4 g = depths.GatherRed(samp_clamp, uv);
            P float m = min(min(min(g.x, g.y), g.z), g.w);
            if (0.0f < m) { const float2 k = F2(ray, 0x8u); P float r = 1.0f / ((k.y + 1.0f) - m); P float s = max(0.0f, mul_leg(k.x, r)); start = s; }
        }
    }

    // ---- where it ends: at the depth, or in the sky where the ray leaves the layers
    P float3 to_cam = F3(cam, 0xc0u);          // minus the camera's place
    P float2 centre = F2(grid, 0x258u);        // of the planet
    P float3 cloud = F3(vol, 0x3e0u);          // the layer's lower edge, its height, 1 / its height
    P float planet = F1(vol, 0x918u);
    P float4 globe = F4(air, 0x20u);
    P float dir2 = mad(dir.z, dir.z, mad(dir.x, dir.x, dir.y * dir.y));
    P float march_end;
    {
        P float four = 4.0f * dir2;
        P float2 near_far = -1.0f, atmo = -1000.0f;
        {
            P float y = -to_cam.y - centre.y, x = -to_cam.x - centre.x, z = planet - to_cam.z, top = cloud.y + planet;
            P float b = mad(z, dir.z, mad(x, dir.x, y * dir.y)) * 2.0f;
            P float c = (z * z + (y * y + x * x)) - top * top;
            P float d = mad(b, b, -(c * four));
            if (!(0.0f > d || dir2 == 0.0f)) { P float s = sqrt(d); P float r = 1.0f / (dir2 + dir2); near_far = float2((-b - s) * r, (s - b) * r); }
        }
        {
            P float z = globe.x + (0.001f * -to_cam.z - globe.w), x = 0.001f * -to_cam.x - globe.y, y = 0.001f * -to_cam.y - globe.z;
            P float b = mad(z, dir.z, mad(x, dir.x, y * dir.y)) * 2.0f;
            P float c = (z * z + (y * y + x * x)) - globe.x * globe.x;
            P float d = mad(b, b, -(c * four));
            if (!(0.0f > d || dir2 == 0.0f)) { P float s = sqrt(d); P float r = 1.0f / (dir2 + dir2); atmo = float2(1000.0f * ((-b - s) * r), 1000.0f * ((s - b) * r)); }
        }
        P float e;
        if (0.0f < atmo.x && 0.0f < atmo.y && F1(ray, 0x38u) < depth) e = min(min(depth, atmo.x), atmo.y);
        else e = (0.0f < near_far.x || 0.0f < near_far.y) ? min(depth, max(near_far.x, near_far.y)) : 0.0f;
        march_end = e;
    }

    // ---- the frame's dither, and the depths at which the colours are kept
    P float dither;
    {
        TEX(Texture2DArray<float4>, noise, 0u, 0x960u);
        P float x = 0.25f * float(int(table_at(uint(int(F1(vol, 0x4b0u)))))) + noise.Load(int4(full & 63u, 0, 0)).x;
        P float r = frac(x);
        dither = r >= 1.0f ? asfloat(0x3f7fffffu) : r;
    }
    P float4 reach = F4(vol, 0x804u); // the detail's, the march's, the froxels'
    march_end = min(reach.y, march_end);
    P float solid;
    const uint2 coarse = uint2(F2(size, 0x8u) * uv);
    { TEX(Texture2D<float4>, solids, 1u, 0xc0u); solid = solids.Load(int3(coarse, 0)).x; }
    float kept_at = asfloat(0xffffffffu); // where the colour of the second target is taken
    bool kept_asked = ((U1(vol, 0x96cu) >> 9u) & 1u) != 0u;
    if (kept_asked) { TEX(Texture2D<float4>, keeps, 1u, 0x100u); kept_at = keeps.Load(int3(px, 0)).x; kept_asked = asuint(kept_at) != 0xffffffffu; }

    // ---- what the march gathers
    P float3 colour = 0.0f, through = 1.0f;
    P float3 kept_colour = 0.0f, kept_through = 1.0f;
    bool kept = false;
    P float2 way = 0.0f;           // the sum of weight * distance, of weight
    P float3 moved = 0.0f; P float moved_sum = 0.0f;
    P float mean_way = start, steps = 0.0f, here = start, at_end = 0.0f, below = 0.0f, brightest = 0.0f;
    const float2 clear = F2(vol, 0x418u);
    TEX(RWTexture3D<float4>, volume_colour, 1u, 0x180u);
    TEX(RWTexture3D<float4>, volume_through, 1u, 0x160u);
    const float2 slices = F2(grid, 0x250u);
    P float slice_k = 68.0f * slices.x;

    [branch] if (start <= march_end && clear.x < 1.0f)
    {
        // ---- what does not change along the ray: its angle to the sun, and the phase functions there
        P float3 sunward = F3(vol, 0x490u);
        P float4 fog = F4(vol, 0xa00u); // g, its strength; the cascades' reach and strength
        P float mie_g = F1(air, 0x6cu), drop = F1(vol, 0x7ecu);
        P float3 way_dir = rsqrt(dir2) * dir;
        P float two_cos, rayleigh, mie, fog_phase, cloud_phase, angle_v;
        P float3 angle_lit;
        {
            P float c = clamp(mad(sunward.z, way_dir.z, mad(sunward.x, way_dir.x, sunward.y * way_dir.y)), -1.0f, 1.0f);
            P float a = abs(c), root = sqrt(1.0f - a);
            P float poly = mad(a, mad(a, mad(a, -0.018729299f, 0.074261002f), -0.21211439f), 1.5707288f);
            P float acos_a = root * poly, acos_b = mad(-root, poly, 3.1415927f);
            const bool front = 0.0f < c;
            two_cos = c + c;
            // the droplets' phase, fitted by their size (two lobes)
            P float g1 = exp2(-0.1429086f * (1.0f / (-1.67154f + drop)));
            P float g2 = exp2(-0.61882097f - 3.1837249f * (1.0f / (3.91029f + drop)));
            P float alpha = exp2(5.2296109f - 11.964097f * (1.0f / (5.5282502f + drop)));
            P float mix = exp2(-0.96067333f - 0.86429691f * (1.0f / (-0.64158303f + drop)));
            P float g1s = g1 * g1, g2s = g2 * g2;
            P float lobe1 = (0.079577468f * (1.0f - g1s)) * (1.0f / exp2(1.5f * log2(mad(-two_cos, g1, 1.0f + g1s))));
            P float lobe2 = (0.079577468f * (1.0f - g2s)) * (1.0f / exp2(1.5f * log2(mad(-two_cos, g2, 1.0f + g2s))));
            P float draine = (lobe2 * mad(c * c, alpha, 1.0f));
            P float norm = 1.0f / (1.0f + (1.0f + (g2s + g2s)) * (0.33333334f * alpha));
            cloud_phase = mad(mix, mad(draine, norm, -lobe1), lobe1);
            // the haze's (Cornette and Shanks), the fog's (Henyey and Greenstein), the air's
            P float ms = mie_g * mie_g, fs = fog.x * fog.x;
            mie = (((0.119366206f * (1.0f - ms)) * (1.0f / (2.0f + ms))) * mad(c, c, 1.0f)) * (1.0f / exp2(1.5f * log2(mad(mie_g, -two_cos, 1.0f + ms))));
            fog_phase = fog.y * (0.079577468f * ((1.0f - fs) * (1.0f / exp2(1.5f * log2(mad(fog.x, -two_cos, 1.0f + fs))))));
            rayleigh = 0.059683103f * mad(c, c, 1.0f);
            const float2 k = F2(vol, 0x470u);
            TEX(Texture2D<float4>, lit_by_angle, 0u, 0x440u);
            angle_lit = (front ? k.x : k.y) * lit_by_angle.SampleLevel(samp_clamp, float2(front ? 0.4375f : 0.5625f, saturate(2.864789f * acos_a)), 0.0f).xyz;
            angle_v = saturate(1.9098593f * (-0.52359879f + (front ? acos_b : acos_a)));
        }

        TEX(Texture3D<float4>, air_rayleigh, 0u, 0xae0u); TEX(Texture3D<float4>, air_mie, 0u, 0x500u); TEX(Texture3D<float4>, air_many, 0u, 0xa60u);
        TEX(Texture3D<float4>, air_colour, 0u, 0xa00u); TEX(Texture3D<float4>, air_loss, 0u, 0xb80u);
        TEX(Texture3D<float4>, shapes, 0u, 0x300u); TEX(Texture2D<float4>, ground, 0u, 0x320u); TEX(Texture3D<float4>, grain, 0u, 0x560u);
        TEX(Texture2D<float4>, cloud_shadow, 0u, 0x800u); TEX(Texture2D<float4>, atlas, 0u, 0x280u); TEX(Texture2D<float4>, glass_depth, 0u, 0x640u);
        TEX(Texture2D<float4>, glass, 0u, 0x540u); TEX(Texture2D<float4>, bounds, 0u, 0x860u);
        TEX(Texture2DArray<float4>, sky_up, 0u, 0x3e0u); TEX(Texture2DArray<float4>, sky_down, 0u, 0x480u); TEX(Texture1D<float4>, sun_colour, 0u, 0xb20u);
        TEX(Texture3D<float4>, probes, 0u, 0x9e0u); TEX(Texture2D<float4>, lit_by_angle2, 0u, 0x440u); TEX(Texture2D<float4>, bounce, 0u, 0x840u);
        TEX(Texture3D<float4>, step_grid, 0u, 0x460u); TEX(Texture3D<float4>, step_limit, 0u, 0x6a0u);
#if CLOUDS
        TEX(Texture3D<float4>, weather, 0u, 0x340u); TEX(Texture3D<float4>, cloud_sky, 0u, 0xc20u);
#endif

#if LIGHTS
        // The volumes of fog placed in the world: a grid of 32 slices says which of them touch its cells.
        TEX(Texture3D<uint4>, touched, 0u, 0x740u); TEX(Buffer<float4>, volume_colours, 0u, 0xa0u);
        P float grid_near = F1(size, 0x10u), grid_scale;
        {
            TEX(Texture2D<float4>, grid_ends, 0u, 0x6c0u);
            P float a = grid_ends.Load(int3(coarse, 0)).y, b = F1(ray, 0x34u);
            P float m = max(min(a, b), min(max(a, b), F1(size, 0x14u)));
            grid_scale = 1.0f / (m - grid_near);
        }
        P float3 sun_other = F3(sun, 0x148u) + -1.0f;
#endif

        P float stride = 0.1f, calm = F1(vol, 0x914u), drawn = 0.0f;
        const bool shadows = U1(shadow, 0x3cu) != 0u;
        [loop] for (int turn = 1; ; ++turn)
        {
            // ---- the sample's place
            stride = min(stride, max(0.0099999998f, march_end - here));
            P float raw_way = mad(stride, dither, here);
            P float d = min(raw_way, march_end);
            P float3 p = mad(d, dir, -to_cam);
            P float from_centre, height; // m; the share of the clouds' layer
            P float3 q;                  // km
            {
                P float x = p.x - centre.x, y = p.y - centre.y, z = planet + p.z;
                from_centre = sqrt(mad(z, z, mad(x, x, y * y)));
                height = saturate(((from_centre - planet) - cloud.x) * cloud.z);
                q = float3(0.001f * p.x, 0.001f * p.y, mad(0.001f, p.z, globe.x));
                P float r = sqrt(mad(q.z, q.z, mad(q.x, q.x, q.y * q.y)));
                if (0.050000001f + globe.x >= r)
                {
                    P float i = 1.0f / r;
                    P float s = globe.x + max(min(r - globe.x, 0.050000001f), min(max(r - globe.x, 0.050000001f), F1(air, 0x50u) - globe.x));
                    q = s * (q * i);
                }
            }

            // ---- the air: its light and its loss, from the froxels
            P float3 loss, given, scat; // extinction, the light given, the scattering
            P float weight_all, haze;
            {
                const float3 f = float3(uv, sqrt(reach.z * d));
                P float up = mad(sunward.z, q.z, mad(sunward.x, q.x, sunward.y * q.y));
                P float3 e = mad(-up, sunward, q);
                P float day = max(0.0f < up ? 1.0f : 0.0f, saturate((1.0f - globe.x) + sqrt(mad(e.z, e.z, mad(e.x, e.x, e.y * e.y)))));
                P float4 k = F4(air, 0xb4u), l = F4(air, 0xe0u);
                P float s = saturate(l.x * d), gain;
                P float t = k.z * (k.y - s);
                if (k.y > s) gain = mul_leg(k.y * s, 1.0f / (t + s));
                else gain = mad((1.0f - k.y) * (-1.0f + s), 1.0f / ((1.000001f - s) - t), 1.0f);
                P float2 m = F2(air, 0xc0u);
                P float amount = (0.000099999997f * mad(k.x + -1.0f, saturate(gain), 1.0f)) * mad(m.y - m.x, saturate(mad(from_centre, l.y, l.z)), m.x);
                P float3 light_in = mad(air_mie.SampleLevel(samp_clamp_mips, f, 0.0f).xyz * mie + air_rayleigh.SampleLevel(samp_clamp_mips, f, 0.0f).xyz * rayleigh, day, air_many.SampleLevel(samp_clamp_mips, f, 0.0f).xyz);
                given = (F3(vol, 0xa20u) * light_in) * amount;
                scat = amount * air_colour.SampleLevel(samp_clamp_mips, f, 0.0f).xyz;
                loss = amount * air_loss.SampleLevel(samp_clamp_mips, f, 0.0f).xyz;
                weight_all = max3(scat.x, scat.y, scat.z);
            }
            const float2 share = F2(vol, 0x480u);
            haze = share.x * weight_all;
            P float back = 0.0f, tint = 0.0f, thin = 0.0f; // v88, v89, v87: what the phases below weigh by
            P float3 cloud_scat = 0.0f;

#if CLOUDS
            // ---- the clouds
            P float cover_all = 0.0f, drift_w = 0.0f;
            P float3 cloud_drift = 0.0f;
            const float layer_top = F1(vol, 0xb20u);
            [branch] if (0.0f < height && layer_top > height)
            {
                P float k = F1(vol, 0x3f0u);
                P float4 w = weather.SampleLevel(samp_layers, float3(mad(k, p.xy, 0.5f), height), 0.0f);
                P float thick = 0.0f;
                [branch] if (any(0.0f < w))
                {
                    P float3 rel = to_cam + p;
                    P float away = sqrt(mad(rel.z, rel.z, mad(rel.x, rel.x, rel.y * rel.y)));
                    w = saturate(32.0f * height) * w;
                    P float4 a = F4(vol, 0xa40u);
                    P float fade = saturate(mad(away, a.x, a.y));
                    P float2 bend = 0.0f;
                    if (0.0f < fade)
                    {
                        P float2 n = shapes.SampleLevel(samp_wrap, mad(a.z, p, F3(vol, 0x7e0u)), 0.0f).xy;
                        P float4 b = F4(vol, 0xa30u);
                        P float s = mul_leg(mad(b.z, w.z, mad(b.w, w.w, mad(b.x, w.x, b.y * w.y))), 1.0f / ((w.x + w.y) + (w.z + w.w))) * fade;
                        bend = (-0.5f + n) * s;
                    }
                    P float3 at3 = float3(bend.x + p.x, bend.y + p.y, bend.x + p.z), f = F3(vol, 0x960u);
                    P float2 middle = mad(shapes.SampleLevel(samp_wrap_mips, mad(f.y, at3, F3(vol, 0x7c0u)), 0.0f).xy, 2.0f, -1.0f);
                    P float2 broad = mad(shapes.SampleLevel(samp_wrap_mips, mad(f.x, at3, F3(vol, 0x7b0u)), 0.0f).xy, 2.0f, -1.0f);
                    P float2 fine = 0.5f;
                    if (away < abs(reach.x)) fine = shapes.SampleLevel(samp_wrap_mips, mad(f.z, at3, F3(vol, 0x7d0u)), 0.0f).xy;
                    fine = mad(fine, 2.0f, -1.0f);
                    if (0.0f < w.x) thick = max(0.0f, cloud_kind(ARG(vol), 0xba0u, height, w.x, broad, middle, fine));
                    if (0.0f < w.y) thick = max(thick, cloud_kind(ARG(vol), 0xc10u, height, w.y, broad, middle, fine));
                    if (0.0f < w.z) thick = max(thick, cloud_kind(ARG(vol), 0xc80u, height, w.z, broad, middle, fine));
                    if (0.0f < w.w) thick = max(thick, cloud_kind(ARG(vol), 0xcf0u, height, w.w, broad, middle, fine));
                }
                cover_all = saturate(thick);
                P float3 c = F3(vol, 0x3b0u), g = F3(vol, 0x290u);
                cloud_scat = F3(vol, 0x350u) * cover_all;
                loss = mad(c, cover_all, loss);
                P float m = max3(cloud_scat.x, cloud_scat.y, cloud_scat.z);
                back = g.x * m; tint = g.y * m; thin = g.z * m;
                weight_all = m + weight_all;
                P float3 v = c * m;
                drift_w = sqrt(mad(v.z, v.z, mad(v.x, v.x, v.y * v.y)));
                cloud_drift = drift_w * -F3(vol, 0x7a0u);
            }
#endif

            // ---- the fog over the ground
            P float open = 1.0f;   // 0 under the ground
            P float3 fog_scat = 0.0f;
            P float fog_m = 0.0f, grain_hi = 0.0f, grain_lo = 0.0f; // v84, v82, v83
            [branch] if (F1(far, 0x6dcu) > p.z)
            {
                P float2 k = F2(vol, 0xa40u);
                P float sway = F1(vol, 0x7bcu) * saturate(mad(d, k.x, k.y));
                P float2 n = 0.0f;
                if (0.0f < sway) n = (-0.5f + shapes.SampleLevel(samp_wrap, mad(F1(vol, 0xa58u), p, F3(vol, 0x7f0u)), 0.0f).xy) * sway;
                P float2 at2 = n + p.xy;
                P float z = n.x + p.z;
                P float2 s = F2(vol, 0x210u), b = F2(vol, 0x220u);
                P float3 g = ground.SampleLevel(samp_border, float2(mad(s.x, at2.x, b.x), mad(at2.y, -s.y, 1.0f - b.y)), 0.0f).xyz;
                const bool sunk = 0.0f < g.y && z < g.y;
                open = p.z < g.y - F1(vol, 0xb30u) ? 0.0f : 1.0f;
                P float f = saturate((g.x - z) * (1.0f / (0.0000001f + F1(vol, 0xa7cu)))) * g.z;
                if (F1(ray, 0x38u) < here) below = sunk ? 1.0f : 0.0f;
                if (0.0f < f)
                {
                    fog_scat = F3(vol, 0x330u) * f;
                    loss = mad(F3(vol, 0x390u), f, loss);
                    fog_m = max3(fog_scat.x, fog_scat.y, fog_scat.z);
                    P float3 e = F3(vol, 0x270u); P float2 h = F2(vol, 0x2d0u);
                    back = mad(e.x, fog_m, back); tint = mad(e.y, fog_m, tint); thin = mad(e.z, fog_m, thin);
                    grain_lo = h.x * fog_m; grain_hi = h.y * fog_m;
                }
            }

            // ---- the shares of what scatters here
            P float some = 1.0f, wave_t = F1(vol, 0x20cu) * fog_m, sum = fog_m + weight_all, sum_lit = sum;
            haze = mad(share.y, fog_m, haze);
            P float3 rel = to_cam + p;
#if LIGHTS
            P float other = 0.0f; // how far the sun's colour goes over to its other one
            {
                P float w32 = saturate(mul_leg(d - grid_near, grid_scale));
                [branch] if (1.0000001f > w32)
                {
                    // the group walks what any of its pixels' cells touches
                    const uint row = uint(32.0f * w32) * 6u;
                    const uint words = WaveActiveBitOr(touched.Load(int4(coarse, row + 5u, 0)).x);
                    if (words != 0u)
                    {
                        const uint last = firstbithigh(words);
                        [loop] for (uint word = firstbitlow(words); word <= last; ++word)
                        {
                            uint bits = WaveActiveBitOr(touched.Load(int4(coarse, row + word, 0)).x);
                            [loop] while (bits != 0u)
                            {
                                const uint n = word * 32u + firstbitlow(bits);
                                bits &= bits - 1u;
                                const uint r = b_size + (n * 9u + 2u) * 16u;
                                const uint4 r0 = v_size.Load4(r), r1 = v_size.Load4(r + 16u), r2 = v_size.Load4(r + 32u);
                                const uint r3 = v_size.Load(r + 60u), r4 = v_size.Load(r + 76u);
                                P float4 m0 = asfloat(v_size.Load4(r + 80u)), m1 = asfloat(v_size.Load4(r + 96u)), m2 = asfloat(v_size.Load4(r + 112u)), bend = asfloat(v_size.Load4(r + 128u));
                                P float3 o = rel - asfloat(r0.xyz);
                                P float3 q3 = mad(m2.xyz, o.z, mad(m1.xyz, o.y, m0.xyz * o.x));
                                // out of the bent box
                                P float k = bend.z != 0.0f ? bend.z : 0.000099999997f;
                                P float b = mad(-bend.z, q3.y, mad(bend.y, q3.z, 1.0f));
                                P float y = (sqrt(mad(k, 4.0f * q3.y, b * b)) - b) * (1.0f / (k + k));
                                P float z = q3.z * (1.0f / mad(y, bend.z, 1.0f));
                                P float x = q3.x * (1.0f / mad(bend.x, z, mad(y, bend.w, 1.0f)));
                                P float3 e = abs(float3(x, y, z));
                                if (((r1.w >> 2u) & 1u) != 1u) e = sqrt(mad(x, x, mad(z, z, y * y)));
                                P float3 g = log2(saturate(mad(float3(m0.w, m1.w, m2.w), -e, float3(m0.w, m1.w, m2.w))));
                                g = saturate(exp2(float3(mul_leg(f16tof32(r0.w >> 16u), g.x), mul_leg(f16tof32(r0.w & 0xffffu), g.y), mul_leg(f16tof32(r1.w >> 16u), g.z))));
                                P float w = float(r4 & 0xffu) * (((0.0039215689f * g.x) * g.y) * g.z), v = w;
                                const float2 rough = f16tof32(uint2(r1.y & 0xffffu, r1.y >> 16u));
                                if (!(10000.0f <= rough.y || rough.x == 0.0f))
                                {
                                    const float3 s = f16tof32(uint3(r2.x >> 16u, r2.w >> 16u, r2.w & 0xffffu)), a = f16tof32(uint3(r2.x & 0xffffu, r2.y >> 16u, r2.y & 0xffffu));
                                    P float c = saturate(mad(grain.SampleLevel(samp_wrap_mips, mad(s, float3(x, y, z), a), 0.0f).x, rough.y, rough.x));
                                    v = saturate(mul_leg(abs(1.0f / c), (-1.0f + w) + c));
                                }
                                P float3 fog_add = volume_colours.Load(n * 2u).xyz * v, loss_add = volume_colours.Load(n * 2u + 1u).xyz * v;
                                P float m = max3(fog_add.x, fog_add.y, fog_add.z);
                                P float3 a = float3(f16tof32(r1.x & 0xffffu), f16tof32(r1.z >> 16u), 0.0039215689f * float((r1.z >> 8u) & 0xffu)) * m; // lit, haze, tint
                                P float4 c4 = float4(0.0039215689f * float(r1.z & 0xffu), f16tof32(r3 >> 16u), f16tof32(r3 & 0xffffu), f16tof32(r2.z & 0xffffu)) * m; // back, grain, wave
                                if ((r1.w & 3u) != 0u)
                                {
                                    // instead of what is there, not with it
                                    P float keep = 1.0f - w;
                                    fog_add = (fog_add - fog_scat) * w; loss_add = (loss_add - loss) * w;
                                    a = (a - float3(sum_lit, haze, tint)) * w; c4 = (c4 - float4(back, grain_lo, grain_hi, wave_t)) * w; m = (m - sum) * w;
                                    scat = keep * scat; thin = keep * thin;
#if CLOUDS
                                    cloud_scat = keep * cloud_scat;
#endif
                                }
                                fog_scat = fog_scat + fog_add; loss = loss + loss_add;
                                sum_lit = sum_lit + a.x; haze = haze + a.y; tint = tint + a.z;
                                back = back + c4.x; grain_lo = grain_lo + c4.y; grain_hi = grain_hi + c4.z; wave_t = wave_t + c4.w; sum = m + sum;
                                P float h0 = 0.032258064f * float((r1.w >> 3u) & 31u), h1 = 0.032258064f * float((r1.w >> 8u) & 31u);
                                other = mad(mad(h1, other - h0, h0 - other), w, other);
                            }
                        }
                    }
                }
            }
#endif
            {
                if (0.0f < sum)
                {
                    P float i = 1.0f / sum;
                    haze = i * haze; some = i * sum_lit; wave_t = i * wave_t; grain_lo = i * grain_lo; grain_hi = i * grain_hi;
                    back = i * back; tint = i * tint; thin = i * thin;
                }
            }

            // ---- the fog's grain near the eye
            {
                P float2 k = F2(vol, 0x1f0u);
                P float near_t = saturate(mad(k.x, here, k.y));
                [branch] if (1.0f > near_t && grain_lo != 0.0f && grain_hi != 0.0f)
                {
                    const uint turn3 = v_vol.Load(b_vol + 0x1f8u) * 3u;
                    P float mix = F1(vol, 0x1fcu);
                    P float2 s = F2(vol, 0x1e8u);
                    P float3 wind = F3(vol, 0x200u) * wave_t, at3 = float3(s.x * p.x, s.x * p.y, s.y * p.z);
                    P float3 c0 = asfloat(uint3(table_at(turn3 + 4u), table_at(turn3 + 5u), table_at(turn3 + 6u)));
                    P float3 c1 = asfloat(uint3(table_at(turn3 + 7u), table_at(turn3 + 8u), table_at(turn3 + 9u)));
                    P float a = grain.SampleLevel(samp_wrap_mips, mad(c0, wave_t, mad(at3, 4.0f, -(mix * wind))), 0.0f).x;
                    P float b = grain.SampleLevel(samp_wrap_mips, mad(c1, wave_t, mad(at3, 4.0f, -((mix + -1.0f) * wind))), 0.0f).x;
                    P float x = saturate(mad(mix, b - a, a - grain_lo) * (1.0f / grain_hi));
                    P float xx = x * x, y = -2.0f * x + 3.0f;
                    P float f = mad(mad(-xx, y, 1.0f), near_t, xx * y);
                    fog_scat = f * fog_scat; loss = f * loss;
                }
            }

            // ---- the clouds' shadow, and how far it blurs
            P float shade, shade_far, shade_all; // v85, v86, v84
            P float lit0;                        // v91
            {
                P float4 m0 = F4(shadow, 0x210u), m1 = F4(shadow, 0x220u), m2 = F4(shadow, 0x230u);
                P float3 c = float3(m0.w, m1.w, m2.w) + mad(float3(m0.z, m1.z, m2.z), rel.z, mad(float3(m0.y, m1.y, m2.y), rel.y, float3(m0.x, m1.x, m2.x) * rel.x));
                P float2 e = abs(mad(c.xy, 2.0f, -1.0f));
                P float edge = 1.0f;
                P float3 s = 0.0f;
                if (!(e.x > 1.0f || e.y > 1.0f)) { s = cloud_shadow.SampleLevel(samp_clamp, c.xy, 1.0f).xyz; edge = saturate(10.0f * (-0.89999998f + max(e.x, e.y))); }
                P float2 k = F2(vol, 0x444u), l = F2(vol, 0xb98u);
                P float t = k.x + exp2(-1.442695f * min(s.z, max(0.0f, mad(s.y, c.z, -s.x))));
                shade = saturate(t);
                shade_far = saturate(1.0f - t) * edge;
                shade_all = mad(k.y - shade, edge, shade);
                lit0 = saturate(mad(here, l.x, l.y)) * some;
            }

            // ---- the sun's shadow: v92-v94 before, v95-v97 with the share of what scatters
            P float3 sun_open = 1.0f, sun_lit = lit0;
            [branch] if (shadows)
            {
                sun_lit = some;
                [branch] if (fog.z > raw_way)
                {
                    sun_open = some;
                    P float count;
                    {
                        P float3 l = F3(sun, 0x110u);
                        P float c = mad(way_dir.z, -l.z, mad(way_dir.x, -l.x, way_dir.y * -l.y));
                        P float a = mad(mad(c * c, -0.69813102f, -0.87266397f), c, 1.5707964f);
                        P float s = saturate(0.31830987f * -a + 1.0f), n = -2.0f + F1(vol, 0xb24u);
                        P float t = saturate(0.071428575f * (-16.0f + here));
                        count = max(1.0f, round(mad(mad(-s, n, -1.0f), t, mad(s, n, 2.0f))));
                    }
                    P float3 s0 = F3(shadow, 0x0u), s1 = F3(shadow, 0x10u), s2 = F3(shadow, 0x20u);
                    P float border = F1(shadow, 0x178u);
                    P float limit = 0.5f - (border + border);
                    const bool by_depth = U1(shadow, 0x1c4u) != 0u, first = F1(far, 0x52cu) == 1.0f;
                    P float3 in_light = mad(s2, rel.z, mad(s1, rel.y, s0 * rel.x));
                    const Cascade c = cascade_of(ARG(shadow), in_light, limit, by_depth, first);
                    [branch] if (1.0f < count)
                    {
                        // several samples between the step's ends
                        P float3 a = to_cam + mad(here, dir, -to_cam), b = to_cam + mad(stride + here, dir, -to_cam);
                        P float per = 1.0f / count;
                        P float3 la = mad(s2, a.z, mad(s1, a.y, s0 * a.x)), lb = mad(s2, b.z, mad(s1, b.y, s0 * b.x));
                        P float3 run = lb - la;
                        P float last = (-1.0f + dither) + count;
                        P float3 l0 = mad(dither * per, run, la), l1 = mad(last * per, run, la);
                        const Cascade c0 = cascade_of(ARG(shadow), l0, limit, by_depth, first), c1 = cascade_of(ARG(shadow), l1, limit, by_depth, first);
                        if (in_cascade(c0))
                        {
                            P float3 through_glass = 1.0f;
                            if (glass_depth.SampleLevel(samp_points, c.at.xy, 0.0f).x < c.at.z) through_glass = glass.SampleLevel(samp_clamp, c.at.xy, 0.0f).xyz;
                            P float rest = -1.0f + count;
                            P float sum = atlas.SampleCmpLevelZero(samp_depth, c0.at.xy, c0.at.z).x;
                            const bool same = c0.k == c1.k;
                            if (1.0f < rest)
                            {
                                P float j = 1.0f;
                                [loop] do
                                {
                                    P float r = 1.0f / rest, t = j * r;
                                    P float3 at3;
                                    if (same) at3 = float3(mad(t, c1.at.x - c0.at.x, c0.at.x), mad(c1.at.y - c0.at.y, t, c0.at.y), mad(t, c1.at.z - c0.at.z, c0.at.z));
                                    else at3 = cascade_of(ARG(shadow), mad(t, run * ((last - dither) * per), l0), limit, by_depth, first).at;
                                    sum = atlas.SampleCmpLevelZero(samp_depth, at3.xy, at3.z).x + sum;
                                    j = 1.0f + j;
                                } while (j < rest && j < 4096.0f);
                            }
                            sum = atlas.SampleCmpLevelZero(samp_depth, c1.at.xy, c1.at.z).x + sum;
                            sun_open = (sum * per) * through_glass;
                        }
                    }
                    else if (in_cascade(c))
                    {
                        sun_open = 0.0f;
                        P float2 b = bounds.SampleLevel(samp_points, c.at.xy, 0.0f).xy;
                        if (c.at.z <= b.y)
                        {
                            sun_open = 1.0f;
                            if (glass_depth.SampleLevel(samp_points, c.at.xy, 0.0f).x < c.at.z) sun_open = glass.SampleLevel(samp_clamp, c.at.xy, 0.0f).xyz;
                            if (c.at.z >= b.x) sun_open = atlas.SampleCmpLevelZero(samp_depth, c.at.xy, c.at.z).x * sun_open;
                        }
                    }
                    sun_lit = sun_open;
                }
            }

            // ---- the sky's light here, and the probes'
            P float3 sky, sun_here, from_sky, around;
            P float sky_all;
            {
                P float2 g = F2(grid, 0x400u); P float3 s = F3(grid, 0x7ccu);
                const float bright = F1(expo, 0x8u);
                const float3 at3 = float3(mad(s.z, rel.xy, s.xy), 0.0f);
                P float3 low = sky_down.SampleLevel(samp_clamp, at3, 0.0f).xyz, high = sky_up.SampleLevel(samp_clamp, at3, 0.0f).xyz;
                P float3 e = mad(bright * (0.88622755f * (high - low)), saturate(F1(vol, 0x86cu) * p.z), bright * (0.88622755f * low));
                P float t = g.x * log2(mad(g.y, raw_way, 1.0f));
                sky = e * some;
                sky_all = sqrt(mad(sky.z, sky.z, mad(sky.x, sky.x, sky.y * sky.y)));
                sun_here = sun_colour.SampleLevel(samp_clamp, exp2(0.25f * log2(0.00012500001f * p.z)), 0.0f).xyz;
                sun_lit = mad(fog.w, sun_lit - lit0, lit0);
                [branch] if (1.0f > t)
                {
                    const float k = F1(expo, 0x0u);
                    P float3 o = max(0.0f, 0.88622755f * probes.SampleLevel(samp_clamp, float3(uv, max(0.0f, t - 1.0f / float(U1(grid, 0x3f4u)))), 0.0f).xyz);
                    sky = mad(mad(-k, o, e), saturate(19.999996f * (-0.94999999f + t)), k * o) * some;
                }
                from_sky = (F1(vol, 0xa18u) * open) * sky;
                around = F1(vol, 0xa2cu) * from_sky;
            }

            // ---- the phases
            P float3 sun_part;   // the sun's and, without clouds, the sky's, before the sun's share
            P float3 angle_glow;
#if CLOUDS
            P float3 sky_part, sky_raw, sun_all;
#endif
            P float4 warm = F4(light, 0x90u);
            {
                P float2 k = F2(vol, 0x948u);
                P float x = saturate(mad(k.x, max3(fog_scat.x, fog_scat.y, fog_scat.z), -1.0f) * -2.0f) * haze;
                P float base = 0.079577468f * mul_leg(mad(-x, x, 1.0f), 1.0f / exp2(1.5f * log2(mad(-two_cos, x, mad(x, x, 1.0f)))));
                P float3 a = 0.0f;
                if (0.0f < back) a = lit_by_angle2.SampleLevel(samp_clamp, float2(0.3125f * tint, angle_v), 0.0f).xyz * back;
                if (0.0f < thin) a = mad(angle_lit * thin, saturate(1.25f * height), a);
                P float s = saturate((shade_all + -0.5f) * 2.0f);
                const float strong = F1(light, 0xf0u);
                angle_glow = s * a;
                P float3 colour_here = F3(vol, 0x450u);
                P float half_shade = mad(0.5f, 1.0f - shade_all, shade_all);
#if CLOUDS
                P float3 turned = 1.0f;
#if LIGHTS
                turned = mad(sun_other, other, 1.0f);
                colour_here = colour_here * turned;
#endif
                sun_here = colour_here * sun_here;
                sun_part = (strong * ((sun_lit * shade_all) * sun_here)) * mad(s, a, base);
                sun_all = warm.w * sun_here;
                sky_raw = warm.xyz * ((((open * fog_phase) * sun_lit) * turned) * sky_all);
                sky_part = sky_raw * half_shade;
#else
                sun_part = (strong * ((colour_here * shade_all) * sun_here)) * mad(s, a, base) + warm.xyz * ((half_shade * fog_phase) * sky_all);
#endif
            }

            // ---- the light within the clouds
            P float3 cloud_part = 0.0f; // v117 v116 v115
#if CLOUDS
            [branch] if (0.0f < cover_all)
            {
                P float k = F1(vol, 0x3f0u);
                P float3 cloud_ambient = F1(expo, 0x8u) * cloud_sky.SampleLevel(samp_layers, float3(mad(k, p.xy, 0.5f), height), 0.0f).xyz;
                const int n = int(max(4.0f, (8.0f * saturate(0.00019999999f * -raw_way + 1.0f)) * sqrt(max3(through.x, through.y, through.z))));
                P float3 reaches = 1.0f;
                {
                    const float3 to_light = F3(vol, 0x4a0u), c = F3(vol, 0x3b0u), f0 = F3(vol, 0x7b0u), f1 = F3(vol, 0x7c0u);
                    const float2 f = F2(vol, 0x960u);
                    const float4 scale = float4(F1(vol, 0xc00u), F1(vol, 0xc70u), F1(vol, 0xce0u), F1(vol, 0xd50u));
                    P float before = 0.0f, per = 1.0f / float(n);
                    [loop] for (int i = 0; i < n; ++i)
                    {
                        P float t = (0.5f + float(i)) * per;
                        t = 500.0f * (t * t);
                        P float3 at3 = mad(to_light, t, p);
                        P float x = at3.x - centre.x, y = at3.y - centre.y, z = planet + at3.z;
                        P float h = saturate(((sqrt(mad(z, z, mad(x, x, y * y))) - planet) - cloud.x) * cloud.z);
                        P float3 l = 0.0f;
                        [branch] if (0.0f < h && 1.0f > h)
                        {
                            P float4 w = weather.SampleLevel(samp_layers, float3(mad(k, at3.xy, 0.5f), h), 0.0f);
                            P float thick = 0.0f;
                            [branch] if (any(0.0f < w))
                            {
                                P float2 broad = mad(shapes.SampleLevel(samp_wrap_mips, mad(f.x, at3, f0), 2.0f).xy, 2.0f, -1.0f);
                                P float2 middle = mad(shapes.SampleLevel(samp_wrap_mips, mad(f.y, at3, f1), 2.0f).xy, 2.0f, -1.0f);
                                w = saturate(32.0f * h) * w;
                                if (0.0f < w.x) thick = max(0.0f, cloud_kind_light(ARG(vol), 0xba0u, h, w.x, broad, middle, scale.x));
                                if (0.0f < w.y) thick = max(thick, cloud_kind_light(ARG(vol), 0xc10u, h, w.y, broad, middle, scale.y));
                                if (0.0f < w.z) thick = max(thick, cloud_kind_light(ARG(vol), 0xc80u, h, w.z, broad, middle, scale.z));
                                if (0.0f < w.w) thick = max(thick, cloud_kind_light(ARG(vol), 0xcf0u, h, w.w, broad, middle, scale.w));
                            }
                            l = c * saturate(thick);
                        }
                        P float run = -1.442695f * (t - before);
                        before = t;
                        reaches = exp2(run * l) * reaches;
                        if (reaches.x == 0.0f || reaches.y == 0.0f || reaches.z == 0.0f) break;
                    }
                }
                P float3 r = -0.0099999998f + reaches;
                P float3 a = saturate(1.010101f * r), b = mad(0.5f, saturate(-r * 1.010101f + 1.0f), a);
                P float s = saturate(1.1111112f * ((-0.1f + shade) + shade_far));
                P float3 u = mad(abs(F1(vol, 0x45cu)), mad(s, sun_open, -1.0f), 1.0f);
                P float3 v = mad(0.75f, mad(-u, a, 1.0f), u * a);
                P float4 k0 = F4(vol, 0x820u), k1 = F4(vol, 0x830u);
                P float m = max3(cloud_scat.x, cloud_scat.y, cloud_scat.z);
                P float3 g = saturate(mad(m, k0.xyz, k1.xyz));
                P float c = mad(0.31830987f, g.y, g.x * cloud_phase);
                cloud_part = mad(g.z * cloud_ambient, v, mad((sun_all * a) * (c + angle_glow), s * sun_open, b * sky_raw));
            }
#endif

            // ---- the light the ground gives back
            P float3 bounced; // v54 v55 v56
            {
                P float4 c = F4(vol, 0x8b0u), e = F4(vol, 0x8c0u), h = F4(vol, 0x8d0u);
                P float z = p.z;
                P float lod = max(0.0f, F1(vol, 0x94cu) + (1.0f + log2(z * (1.0f / F1(vol, 0x8a8u)))));
                P float3 t = bounce.SampleLevel(samp_border, mad(c.zw, p.xy, c.xy), lod).xyz;
                P float3 g = F3(vol, 0x894u);
                P float away = sqrt(mad(rel.z, rel.z, mad(rel.x, rel.x, rel.y * rel.y)));
                P float s = mad(e.w - e.z, saturate(mad(away, e.x, e.y)), e.z);
                P float f = exp2(mul_leg(g.z, log2(saturate(1.0f - mad(g.y, z, g.x)))));
                bounced = (f * mad(F3(vol, 0x880u), t, F3(vol, 0xb44u))) * s;
                P float inside = 1.0f;
                if (h.z != -1.0f)
                {
                    P float x = p.x - h.x, y = p.y - h.y;
                    P float r = saturate(mad(h.z, sqrt(mad(x, x, y * y)), -h.w) * (1.0f / (1.0f - h.w)));
                    inside = mad(r * r, -2.0f * r + 3.0f, 0.000099999997f);
                }
                bounced = bounced * inside;
            }

            // ---- what the step gives: its light over its loss, and what still comes through
            P float3 source, all_scat;
            {
                P float s = shadows ? 1.0f : some;
                P float day = saturate(1.3333334f * (-0.25f + shade_all));
                P float3 many = mad(bounced * open, s, around);
#if CLOUDS
                P float3 fog_in = mad(mad(s, bounced, sun_part), open, sky_part + from_sky);
#else
#if LIGHTS
                P float3 fog_in = mad(mad(sun_lit * sun_part, mad(sun_other, other, 1.0f), s * bounced), open, from_sky);
#else
                P float3 fog_in = mad(mad(sun_part, sun_lit, s * bounced), open, from_sky);
#endif
#endif
                P float3 direct = clamp((given * sun_lit) * day, 0.0f, F1(far, 0x4c8u)) * open;
                source = cloud_part * cloud_scat;
                source = mad(many, scat, source);
                source = mad(fog_in, fog_scat, source);
                source = mad(direct, s, source);
                all_scat = (cloud_scat + scat) + fog_scat;
            }
            P float to = stride + here;
            P float3 per_loss = 1.0f / max(0.000001f, loss);
            if (here < kept_at && kept_at < to)
            {
                P float3 t = exp2((-1.442695f * (kept_at - here)) * loss);
                kept_colour = mad(((1.0f - t) * source) * per_loss, through, colour);
                kept_through = t * through;
                kept = true;
            }
            {
                P float3 t = exp2((-1.442695f * stride) * loss);
                P float3 add = ((1.0f - t) * source) * per_loss;
                colour = mad(add, through, colour);
                through = t * through;
                P float w = max(1.0e-12f, max3(add.x, add.y, add.z));
                way = float2(mad(w, here, way.x), w + way.y);
#if CLOUDS
                P float i = 1.0f / drift_w;
                moved = mad(0.0f < drift_w ? cloud_drift * i : 0.0f, w, moved);
#endif
                moved_sum = w + moved_sum;
                P float g = through.x * through.x;
                mean_way = mad(g * g, here - mean_way, mean_way);
                steps = 1.0f + steps;
            }

            // ---- the next step's length
            {
                P float t = saturate(to * (1.0f / clear.y));
                [branch] if (1.0f > t)
                {
                    P float4 a = F4(vol, 0x9a0u);
                    P float3 b = F3(vol, 0x990u);
                    P float slab = a.w * log2(mad(a.z, to, 1.0f));
                    P float3 n = float3(v_vol.Load3(b_vol + 0x9b0u));
                    const int3 at3 = int3(min(-1.0f + n, floor(n * float3(uv, slab))));
                    P float empty = saturate(mad(-saturate(1.0f - calm), t, step_grid.SampleLevel(samp_clamp, float3(uv, slab), 0.0f).x));
                    P float free = step_limit.Load(int4(at3, 0)).x;
                    P float grow = mad(saturate(a.y * (-1.0f + exp2(a.x * to))), mad(mad(t, b.y + -1.0f, 1.0f), b.x, -0.1f), 0.1f);
                    P float gone = max(0.0f, mad(-1.0f + exp2(F1(vol, 0x9bcu) * (F1(vol, 0x9c8u) * float(at3.z))), -F1(vol, 0x9d0u), to));
                    P float dim = mad(0.1f, 1.0f - max3(through.x, through.y, through.z), 1.0f);
                    stride = min(mad(b.z + -1.0f, empty, 1.0f) * grow, dim * (free - gone));
                    calm = max(0.0f, calm - empty);
                }
                stride = max(0.1f, stride);
            }

            // ---- the slices of the volume this step crossed. Pixels of a block with equal depths (all of the sky) write the same
            // cells: [loop] keeps the order of the console's loop, unrolled by the driver another pixel won in a quarter of them
            if (deepest)
            {
                P float k = 1.0f / F1(grid, 0x240u);
                int slice = int(clamp(slice_k * log2(mad(saturate(drawn * k), slices.y, 1.0f)), 0.0f, 68.0f));
                const int last = int(clamp(slice_k * log2(mad(saturate(to * k), slices.y, 1.0f)), 0.0f, 68.0f));
                [loop] for (; slice < last; ++slice)
                {
                    volume_colour[uint3(cell, uint(slice))] = float4(colour, 0.0f);
                    volume_through[uint3(cell, uint(slice))] = float4(through, 1.0f);
                }
            }
            drawn = to;
            at_end = to;
            if (!(to > solid)) brightest = max(brightest, max3(all_scat.x, all_scat.y, all_scat.z));
            if (all(clear.x >= through) || to > march_end || below < 0.0f || below > 0.0f || turn > 9999) break;
            here = to;
        }
    }

    // ---- the slices of the volume behind the march's end
    if (deepest)
    {
        P float k = 1.0f / F1(grid, 0x240u);
        int slice = int(clamp(slice_k * log2(mad(saturate(at_end * k), slices.y, 1.0f)), 0.0f, 68.0f));
        const int last = int(slice_k * log2(mad(saturate(march_end * k), slices.y, 1.0f)));
        [loop] for (; slice < 68; ++slice)
        {
            volume_colour[uint3(cell, uint(slice))] = float4(colour, 0.0f);
            volume_through[uint3(cell, uint(slice))] = float4(through, slice > last ? 0.0f : 1.0f);
        }
    }

    // ---- the targets
    P float at = (start <= march_end && clear.x < 1.0f) ? at_end : start;
    P float3 seen, kept_seen;
    {
        P float r = 1.0f / (1.0f - clear.x);
        r = (asuint(r) & 0x7fffffffu) == 0x7f800000u ? abs(r) : r;
        seen = saturate(r * (through - clear.x));
        kept_seen = saturate(r * (kept_through - clear.x));
    }
    if (0.0f < below && F1(ray, 0x38u) < at)
    {
        TEX(Texture2D<float4>, distance_layer, 0u, 0x260u);
        P float2 q = mad(F2(far, 0x6e0u), mad(at, dir.xy, -to_cam.xy), F2(far, 0x6ecu));
        P float3 c = F1(expo, 0x8u) * distance_layer.SampleLevel(samp_clamp, q, 0.0f).xyz;
        const float2 k = F2(vol, 0xa10u);
        P float s = max(0.05f, saturate(mad(at, k.x, k.y)));
        P float m = max3(c.x, c.y, c.z);
        colour = mad(c * seen, s, colour);
        way = float2(mad(m, at, way.x), m + way.y);
        mean_way = at;
        seen = 0.0f;
    }
    {
        const bool front = !kept_asked || kept;
        P float3 near_seen = front ? kept_seen : seen;
        P float3 near_colour = front ? kept_colour : colour;
        P float to = mean_way > start ? min(mean_way, depth) : depth;
        const float2 k = F2(vol, 0xa10u);
        const float around = F1(vol, 0x91cu);
        if (around + around > depth) { P float s = max(0.05f, saturate(mad(depth, k.x, k.y))); seen = s * seen; }
        // the console's products, where 0 times infinity is 0: an infinite light here, a pixel without march and depth at m0
        P float mean = 0.0f < way.y ? mul_leg(way.x, 1.0f / way.y) : way.x, i = 1.0f / moved_sum;
        to = (0.0f < way.y || 0.0f > way.y) ? mean : to;
        P float3 drift = 0.0f < moved_sum ? float3(mul_leg(moved.x, i), mul_leg(moved.y, i), mul_leg(moved.z, i)) : 0.0f;
        P float3 p = (mad(to, dir, -to_cam) + drift) + to_cam;
        P float4 m0 = F4(cam, 0x1a0u), m1 = F4(cam, 0x1b0u), m2 = F4(cam, 0x1c0u), m3 = F4(cam, 0x1d0u);
        P float3 x = float3(mul_leg(m0.x, p.x), mul_leg(m0.y, p.x), mul_leg(m0.w, p.x));
        P float3 h = m3.xyw + mad(m2.xyw, p.z, mad(m1.xyw, p.y, x));
        P float w = 1.0f / h.z;
        P float2 screen = float2(mad(0.5f, mul_leg(h.x, w), 0.5f - uv.x), mad(-0.5f, mul_leg(h.y, w), 0.5f - uv.y));
        P float s = max(0.05f, saturate(mad(kept_at, k.x, k.y)));
        const float e = F1(expo, 0x4u);
        P float3 lit = e * colour;
        TEX(RWTexture2D<float4>, t200, 1u, 0x200u); TEX(RWTexture2D<float4>, t1c0, 1u, 0x1c0u); TEX(RWTexture2D<float4>, t140, 1u, 0x140u); TEX(RWTexture2D<float4>, t120, 1u, 0x120u);
        TEX(RWTexture2D<float4>, t1e0, 1u, 0x1e0u); TEX(RWTexture2D<float4>, t240, 1u, 0x240u); TEX(RWTexture2D<float4>, t1a0, 1u, 0x1a0u); TEX(RWTexture2D<float4>, t220, 1u, 0x220u);
        t200[px] = float4(lit, 0.0f);
        t1c0[px] = float4(e * near_colour, 0.0f);
        t140[px] = float4(seen, 0.0f);
        t120[px] = float4(s * near_seen, 0.0f);
        t1e0[px] = float4(screen, mean, way.y * (1.0f / max(1.0f, steps)));
        t240[px] = float4(max(0.000001f, brightest), t240[px].yzw);
        P float luma = mad(0.072099999f, lit.z, mad(0.21250001f, lit.x, 0.71539998f * lit.y));
        const float4 old = t1a0[px];
        P float l = mad(old.x, max3(seen.x, seen.y, seen.z), luma);
        t1a0[px] = float4(l, old.yzw);
        t220[px] = 0.0f;
    }
}

#endif
