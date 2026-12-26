#ifndef LARP_TILED_SURFACE_INCLUDED
#define LARP_TILED_SURFACE_INCLUDED

// TENSOR: the parts of the programs of tiled_lighting.hlsli besides the lights: the surface out of the G-buffer, the
// sun and its shadow, the second soft shadow, and what is added at the end.

// ---------------------------------------------------------------------------------------------------
// The words of the lists, in fours. a84 holds the views at 84 * 8 = 0x2a0, 0x2c0, 0x2e0 and 0x300 of table A.

struct Frame
{
    uint ta, tb;                                                          // where the two lists begin, in bytes
    uint4 a84, a168, a216, a372, a484, a496, a708, b36;
    Consts view, shadow, world;                                           // the views at B 0x180, A 0x1640, A 0x1620
    Small camera, frame, sky;                                             // B 0x80, A 0x300, A 0x2c0
    float4 screen;                                                        // size, one over it
    float near_far_product, range, near;
    float3 origin;
};

uint4 words(uint list, uint at) { return t_tables.Load4(list + at); }
uint one_word(uint list, uint at) { return t_tables.Load(list + at); }

Frame open_frame()
{
    Frame fr;
    uint4 u = ud[2u + ud[3].w];
    fr.ta = (u.x >> 5u) << 2u;
    fr.tb = (u.y >> 5u) << 2u;
    fr.a84 = words(fr.ta, 84u);
    fr.a168 = words(fr.ta, 168u);
    fr.a216 = words(fr.ta, 216u);
    fr.a372 = words(fr.ta, 372u);
    fr.a484 = words(fr.ta, 484u);
    fr.a496 = words(fr.ta, 496u);
    fr.a708 = words(fr.ta, 708u);
    fr.b36 = words(fr.tb, 36u);
    fr.camera = open_small(one_word(fr.tb, 16u));
    fr.frame = open_small(fr.a84.w);
    fr.sky = open_small(fr.a84.y);
    fr.view = open_consts(fr.b36.w);
    fr.world = open_consts(fr.a708.x);
    fr.shadow = open_consts(fr.a708.y);
    fr.origin = row_of(fr.view, 12u).xyz;
    return fr;
}

struct Pixel
{
    Surface s;
    float2 uv;
    float3 colour;                // the surface's own
    float3 ray;                   // from the camera, one deep
    uint material;                // its number
    float finish;                 // what it says of itself: a profile's number, how thin it is
    float worn;
    float3 absorb;
    float depth, z;               // as stored; along the view
    float occlusion;
    uint2 kind;                   // the pixel's stencil texel
    uint tile_marks, thing;       // the thing's number, 65535 for none
    uint wet_marks;
    float wetness, water;         // how wet; how deep it lies under water, 0 above it
    float3 local;                 // from the camera's own place in the world
};

uint thing_word(Frame fr, uint thing) { return byte1(open_bytes(fr.a168.x), thing * 48u + 12u) >> 16u; }
Bytes kinds(Frame fr) { return open_bytes(one_word(fr.ta, 28u)); }

// The colours the water's light leaves: four pictures of the coast blended, or plain numbers.
void water_colours(Frame fr, float2 at, out float3 a, out float3 b)
{
    float4 c0 = row_of(fr.world, 115u), c1 = row_of(fr.world, 116u);
    uint marks = asuint(c0.w);
    a = c0.xyz;
    b = c1.xyz;
    [branch] if ((marks & 8u) != 0u)
    {
        Consts area = open_consts(one_word(fr.ta, 720u));
        float4 wide = row_of(area, 0u), close = row_of(area, 1u);
        float2 uv_w = (at - wide.xy) / wide.zw, uv_c = (at - close.xy) / close.zw;
        uv_w.y = 1.0f - uv_w.y;
        uv_c.y = 1.0f - uv_c.y;
        float4 a_c = tex(one_word(fr.ta, 464u)).SampleLevel(s0, uv_c, 0.0f), a_w = tex(one_word(fr.ta, 268u)).SampleLevel(s0, uv_w, 0.0f);
        float4 b_c = tex(one_word(fr.ta, 624u)).SampleLevel(s0, uv_c, 0.0f), b_w = tex(fr.a216.y).SampleLevel(s0, uv_w, 0.0f);
        float2 mid = close.zw * 0.5f;
        float2 far = saturate(abs(at - mid - close.xy) / mid);
        float k = smooth(saturate((max(far.x, far.y) - 0.8f) * 5.0000005f));
        a_c = lerp(a_c, a_w, k);
        b_c = lerp(b_c, b_w, k);
        a = a_c.xyz * a_c.w;
        b = b_c.xyz * b_c.w;
    }
    if ((marks & 40u) == 40u) { a *= c0.xyz; b *= c1.xyz; }
    if ((marks & 16u) != 0u)
    {
        float4 m0 = row_of(fr.world, 112u), m1 = row_of(fr.world, 113u);
        a = lerp(a, m0.xyz, m0.w);
        b = lerp(b, m1.xyz, m0.w);
    }
}

// `shift`: how far this frame's picture is moved inside the pixel, for the kinds that take it back.
Pixel read_pixel(inout Frame fr, uint2 px, float2 shift = 0.0f)
{
    Pixel p;
    const int3 at = int3(px, 0);
    float4 cam1 = row_of(fr.camera, 1u), cam2 = row_of(fr.camera, 2u), cam3 = row_of(fr.camera, 3u), cam4 = row_of(fr.camera, 4u), cam5 = row_of(fr.camera, 5u);
    float4 f56 = row_of(fr.frame, 56u);                   // y, z: the tiles' marks' size
    uint marks = asuint(row_of(fr.frame, 112u).w);
    fr.screen = float4(cam4.yzw, cam5.x);
    float near = cam3.y, far = cam3.z;
    fr.near = near;
    fr.range = far - near;
    fr.near_far_product = far * near;

    float4 g_normal = tex(one_word(fr.ta, 584u)).Load(at);
    float4 g_id = tex(fr.a496.y).Load(at);
    float4 g_f0 = tex(fr.a372.y).Load(at);
    float4 g_colour = tex(one_word(fr.ta, 292u)).Load(at);
    float g_depth = tex(fr.a496.x).Load(at).x;
    p.kind = utex(fr.a216.x).Load(at).xy;
    uint tile = utex(one_word(fr.ta, 244u)).Load(int3(min(asuint(f56.yz) - 1u, uint2(px.x, px.y >> 4u)), 0)).x;

    // The normal: 12 bits a side of the octahedron, in three bytes.
    uint3 nb = uint3(255.0f * g_normal.yzw);
    uint n24 = nb.x | (nb.y << 8u) | (nb.z << 16u);
    float2 e = float2(float(n24 & 4095u), float(n24 >> 12u)) * 0.0004884005f - 1.0f;
    float3 n = float3(e, 1.0f - abs(e.x) - abs(e.y));
    float under = saturate(-n.z);
    n.xy += float2(n.x >= 0.0f ? -under : under, n.y >= 0.0f ? -under : under);
    n = normalize(n);

    p.depth = asfloat(asuint(g_depth) & 0x7fffffffu);
    p.z = fr.near_far_product / (fr.range * p.depth + near);
    p.uv = (float2(px) + 0.5f) * fr.screen.zw;
    float2 q = float2(2.0f * p.uv.x - 1.0f, 1.0f - 2.0f * p.uv.y) - shift;
    float3 ray = float3(cam1.x * q.x + cam1.y * q.y + cam1.z, cam1.w * q.x + cam2.x * q.y + cam2.y, cam2.z * q.x + cam2.w * q.y + cam3.x);

    p.ray = ray;
    p.s.pos = ray * p.z;
    p.s.v = normalize(ray);
    p.s.n = n;
    float vn = dot(p.s.v, n);
    p.s.r = p.s.v - 2.0f * vn * n;
    p.s.nov = max(0.0001f, abs(vn));
    p.s.nov5 = pow5(1.0f - p.s.nov);
    p.local = p.s.pos - fr.origin;
    p.colour = g_colour.xyz;
    p.material = uint(255.0f * g_colour.w);
    p.finish = g_f0.w;
    p.worn = g_id.y;
    p.thing = uint(255.0f * g_id.z) | (uint(255.0f * g_id.w) << 8u);
    p.occlusion = max((p.kind.y & 8u) != 0u ? 1.0f : 0.0f, tex(one_word(fr.ta, 640u)).Load(at).x);

    // How wet it is, for the lights that ask.
    p.wet_marks = marks;
    p.wetness = 0.0f;
    [branch] if ((marks & 0x200000u) != 0u)
    {
        uint k = p.kind.y & 7u;
        if (k == 2u) p.wetness = float((uint(255.0f * g_colour.w) >> 7u) & 1u);
        else if ((p.kind.y & 3u) == 1u || k == 0u) p.wetness = float(byte1(kinds(fr), (thing_word(fr, p.thing) << 5u) + 24u) & 255u) * (1.0f / 255.0f);
    }

    // How deep it lies in water.
    p.water = 0.0f;
    [branch] if ((tile & (1u << (px.y & 15u))) != 0u)
    {
        float level = row_of(fr.world, 147u).x;
        if (!(level < -1.0f || level > -1.0f)) level = row_of(fr.world, 116u).w;
        float top = tex(one_word(fr.ta, 656u)).Load(at).x, front = tex(one_word(fr.ta, 332u)).Load(at).x, found = -1000.0f;
        if (front > 0.0f || top > 0.0f)
        {
            if (front > top) found = row_of(fr.frame, 55u).x;
            else found = ray.z * (fr.near_far_product / (fr.range * top + near)) - fr.origin.z;
        }
        p.water = max(fr.origin.z - p.s.pos.z + ((found < -1000.0f || found > -1000.0f) ? found : level), 0.0001f);
    }

    // What water takes of the light on its way down, and what the wet film does to the colour.
    float3 wa, wb;
    water_colours(fr, p.local.xy, wa, wb);
    p.absorb = -1.442695f * float3(max(wb.x, wa.x), max(wb.y, wa.y), max(wb.z, wa.z));

    // The colour through the picture of tints: 16 slices side by side.
    float slice = max(0.0f, 15.0f * g_colour.z), whole = floor(slice);
    float2 uv = g_colour.xy * float2(0.05859375f, 0.9375f) + float2(0.001953125f, 0.03125f);
    Texture2D<float4> tints = tex(fr.a372.x);
    float3 c0 = tints.SampleLevel(s1, float2(0.0625f * whole + uv.x, uv.y), 0.0f).xyz, c1 = tints.SampleLevel(s1, float2(0.0625f * (whole + 1.0f) + uv.x, uv.y), 0.0f).xyz;
    p.s.albedo = PI_INV * lerp(c0, c1, slice - whole);

    float4 more = row_of(fr.frame, 99u);                  // y, z, w: added to the roughness, and what it is drawn to
    float rough = saturate(1.0f - g_normal.x + more.y);
    p.s.rough = lerp(rough, more.z, more.w);
    p.s.alpha = alpha_of(p.s.rough);
    p.s.vis_v = view_vis(p.s.nov, p.s.alpha * p.s.alpha);
    p.s.gloss = gloss_of(p.s.rough);

    float3 f0 = g_f0.xyz * g_f0.xyz * (2.0f - g_f0.xyz * g_f0.xyz);
    p.s.f90 = saturate(16.5f * (f0.x + f0.y + f0.z));
    if (p.water > 0.0f)
    {
        float3 r = sqrt(f0);
        r = saturate((2.33f * r - 0.33000004f) / (2.33f - 0.33000004f * r));
        f0 = r * r;
    }
    p.s.f0 = f0;

    p.s.gray_mix = 0.0f;
    if (p.thing != 65535u && (byte1(kinds(fr), (thing_word(fr, p.thing) << 5u) + 4u) & 4u) != 0u) p.s.gray_mix = row_of(fr.shadow, 30u).w;
    return p;
}

// ---------------------------------------------------------------------------------------------------
// The sun.

// The sun's shadow: its square root is stored. Tiles where it may be rough are smoothed over 13 pixels of like depth.
float sun_shadow(Frame fr, Pixel p, uint2 px)
{
    if (asuint(row_of(fr.shadow, 3u).x) == 0u) return 0.0f;
    Texture2D<float4> shadow = tex(fr.a372.z);
    float mid = sq(shadow.Load(int3(px, 0)).x);
    uint2 tiles = (uint2(fr.screen.xy) + 15u) >> 4u, tile = px >> 4u;
    Buffer<float4> marks = ResourceDescriptorHeap[min(one_word(fr.ta, 16u), NULL_SLOT)];
    uint m = asuint(marks.Load(min(tiles.x * tile.y + tile.x + ((tiles.y * tiles.x) << 1u), 0x7ffffffu)).x);
    [branch] if ((m & 0x4000u) != 0u)
    {
        static const int2 AT[12] = { int2(-1, -1), int2(1, -1), int2(-1, 1), int2(1, 1), int2(-2, 0), int2(2, 0), int2(0, -2), int2(0, 2), int2(-4, 0), int2(4, 0), int2(0, -4), int2(0, 4) };
        Texture2D<float4> depth = tex(one_word(fr.ta, 440u));
        float near = 0.00275f * p.depth, n = 1.0f;
        [unroll] for (uint i = 0u; i < 12u; i++)
        {
            int3 at = int3(int2(px) + AT[i], 0);
            float d = depth.Load(at).x, v = shadow.Load(at).x;
            if (abs(d - p.depth) < near) { mid += v * v; n += 1.0f; }
        }
        mid /= n;
    }
    return mid;
}

// How much light the clouds leave the sun.
float cloud_shadow(Frame fr, Pixel p)
{
    Consts c = open_consts(fr.b36.z);
    float4 r0 = row_of(c, 33u), r1 = row_of(c, 34u), r2 = row_of(c, 35u);
    float2 k = row_of(fr.sky, 36u).yz;
    float2 uv = float2(dot(r0.xyz, p.s.pos) + r0.w, dot(r1.xyz, p.s.pos) + r1.w);
    float2 far = abs(uv * 2.0f - 1.0f);
    float3 m = 0.0f;
    float out_of = 1.0f;
    if (!(far.x > 1.0f || far.y > 1.0f))
    {
        m = tex(one_word(fr.ta, 468u)).SampleLevel(s0, uv, 1.0f).xyz;
        out_of = saturate(10.0f * (max(far.x, far.y) - 0.9f));
    }
    float v = saturate(exp2(-1.442695f * min(m.z, max(0.0f, m.y * (dot(r2.xyz, p.s.pos) + r2.w) - m.x))) + k.y);
    return lerp(v, k.x, out_of);
}

// ---------------------------------------------------------------------------------------------------
// A second, half-size shadow for places with little light of their own: x is for the reflection, y for the sky.

float2 soft_shadow_with(Frame fr, Pixel p, uint2 px, float2 scale, float4 w5, float4 w11, float4 w0)
{
    // The four half-size texels, by nearness and likeness of depth.
    uint2 most = uint2(fr.screen.xy - 1.0f), lo = min(most, px & ~1u), hi = min(most, (px & ~1u) + 2u);
    Texture2D<float4> depth = tex(one_word(fr.ta, 440u));
    float4 d = float4(depth.Load(int3(lo.x, hi.y, 0)).x, depth.Load(int3(hi, 0)).x, depth.Load(int3(hi.x, lo.y, 0)).x, depth.Load(int3(lo, 0)).x);
    float4 z = fr.near_far_product / (fr.range * d + fr.near);
    float2 fr2 = float2(px & 1u) * 0.5f;
    float4 k = float4((1.0f - fr2.x) * fr2.y, fr2.x * fr2.y, fr2.x * (1.0f - fr2.y), (1.0f - fr2.x) * (1.0f - fr2.y));
    k = select(abs(z - p.z) < 0.125f * max(0.00001f, p.z), k, 0.0f);
    float n = 1.0f / (k.x + k.y + k.z + k.w);
    float far = saturate(times_or_zero(dot(w0, k), n));
    float more = saturate(1.0f - times_or_zero(dot(w0, k), n));
    float4 c = row_of(fr.shadow, 30u);
    float2 v = float2(scale.x * saturate(times_or_zero(dot(w5, k), n)) * lerp(more, 0.04f / sq(0.2f + far) - 0.0286f, c.z), scale.y * more * saturate(times_or_zero(dot(w11, k), n)));
    [branch] if (v.y > 0.0f || v.x > 0.0f)
    {
        // Broken up by a moving picture laid along one of the three axes, by a dither.
        float t = 5.588238f * float(asuint(row_of(fr.frame, 95u).x) & 63u), slow = 0.023873242f * row_of(fr.frame, 96u).z;
        float3 side = saturate((abs(p.s.n) - 0.5f) * 2.0f);
        float dither = frac(52.982918f * frac(0.06711056f * (t + float(px.x)) + 0.00583715f * (t + float(px.y))));
        float pick = (side.x + side.y + side.z) * dither;
        float down = exp2(-c.y * far - 0.5f) * p.local.z;
        float2 at = pick < side.x ? float2(p.local.y, down) : float2(p.local.x, pick < side.x + side.y ? down : p.local.y);
        float4 m = row_of(fr.world, 118u);
        float gain = row_of(fr.world, 117u).w, level = max(0.0f, log2(row_of(fr.world, 172u).w * far * m.w + 1.0f));
        at *= m.y;
        float2 bend = tex(one_word(fr.ta, 336u)).SampleLevel(s2, 0.075f * float2(at.x, at.y + slow), 0.0f).yz;
        Texture2D<float4> waves = tex(one_word(fr.ta, 620u));
        float w = waves.SampleLevel(s2, float2(at.x + 0.5f - slow - bend.x, at.y + 0.5f - bend.y), level).z + waves.SampleLevel(s2, float2(at.x + slow + bend.x, at.y + bend.y), level).z;
        v *= gain * 0.5f * w;
    }
    return v.yx;
}

float2 soft_shadow(Frame fr, Pixel p, uint2 px)
{
    float2 scale = row_of(fr.shadow, 29u).zw;
    if (scale.x <= 0.0f && scale.y <= 0.0f) return 0.0f;
    uint4 g = asuint(tex(fr.b36.x).GatherRed(s0, fr.screen.zw * (float2(px) + 1.0f)));
    float4 w5 = float4((g >> 6u) & 31u) * 0.032258064f, w11 = float4((g >> 11u) & 31u) * 0.032258064f;
    [branch] if (!any((g & 0xffc0u) != 0u)) return 0.0f;
    return soft_shadow_with(fr, p, px, scale, saturate(w5), saturate(w11), saturate(float4(g & 63u) * 0.015873017f));
}

// ---------------------------------------------------------------------------------------------------
// The sun's light, and the sky's where the second shadow leaves it.

struct Sun
{
    float3 dir;                   // the way its light goes
    float3 colour;                // at this height
};
Sun open_sun(Frame fr, Pixel p)
{
    Small lamp = open_small(one_word(fr.tb, 0u)), k = open_small(one_word(fr.ta, 116u));
    Sun sun;
    sun.dir = row_of(lamp, 17u).xyz;
    float height = log2(0.000125f * p.local.z);
    Texture1D<float4> by_height = ResourceDescriptorHeap[min(one_word(fr.ta, 612u), NULL_SLOT)];
    sun.colour = float3(row_of(lamp, 18u).w, row_of(lamp, 19u).xy) * row_of(k, 5u).y * by_height.SampleLevel(s0, exp2(0.25f * height), 0.0f).xyz;
    return sun;
}

// The mirrored light of a lamp of a given size, without its strength and its colour.
float3 mirror(Surface s, float a, float vis_v, float3 l, float3 h, float size, out float3 fres, out float lobe)
{
    float nol = saturate(dot(s.n, l)), noh = saturate(dot(s.n, h)), loh = saturate(dot(l, h)), a2 = a * a, g = (0.001f + loh) * a2;
    fres = s.f0 + (s.f90 - s.f0) * pow5(1.0f - loh);
    lobe = facets(a, noh);
    float shape = lobe * nol * 0.5f / (view_vis(nol, a2) * s.nov + nol * vis_v) * (g / (0.25f * size * (3.0f * a + size) + g));
    return shape * fres * (multi_bounce(a, nol) * s.f0 + 1.0f);
}

// What the sky gives through thin cloud: a map of the light from everywhere in seven slices, along the lamp's way.
float3 sky_through_cloud(Frame fr, float2 at, float3 m)
{
    float2 uv = row_of(fr.sky, 125u).y * at + float2(row_of(fr.sky, 124u).w, row_of(fr.sky, 125u).x);
    Texture2DArray<float4> map = ResourceDescriptorHeap[min(one_word(fr.ta, 288u), NULL_SLOT)];
    float4 t0 = map.SampleLevel(s0, float3(uv, 0.0f), 0.0f), t1 = map.SampleLevel(s0, float3(uv, 1.0f), 0.0f), t2 = map.SampleLevel(s0, float3(uv, 2.0f), 0.0f), t3 = map.SampleLevel(s0, float3(uv, 3.0f), 0.0f);
    float4 t4 = map.SampleLevel(s0, float3(uv, 4.0f), 0.0f), t5 = map.SampleLevel(s0, float3(uv, 5.0f), 0.0f), t6 = map.SampleLevel(s0, float3(uv, 6.0f), 0.0f);
    return 0.88622755f * t0.xyz + 1.0233277f * (m.x * float3(t0.w, t1.w, t2.w) + m.y * t1.xyz + m.z * t2.xyz)
         + 0.8580852f * (m.x * m.z * t3.xyz + m.y * m.z * t4.xyz + m.x * m.y * t5.xyz)
         + (0.7431249f * m.z * m.z - 0.24770829f) * t6.xyz + 0.4290426f * (m.x * m.x - m.y * m.y) * float3(t3.w, t4.w, t5.w);
}

struct SunHit
{
    float3 l, ls;                 // to the sun, and to the point of it nearest to the mirrored ray
    float nol, size, blur;        // blur: how much rougher thin cloud makes the mirror
    float3 plain, mirrored;       // its light, and what of it is mirrored (grayer)
    float2 soft;                  // the diffuse light of a lamp of its size; what of it goes through thin things
};
SunHit reach_sun(Frame fr, Pixel p, Surface s, Sun sun, float shadow, float cloud)
{
    SunHit h;
    float4 r16 = row_of(fr.sky, 16u), r17 = row_of(fr.sky, 17u);
    Small lamp = open_small(one_word(fr.tb, 0u));
    float3 colour = sun.colour;
    float through = r17.y * (1.0f - cloud);
    [branch] if (through != 0.0f)
    {
        float3 m = float3(row_of(fr.sky, 14u).w, row_of(fr.sky, 15u).xy);
        float3 sky = r17.x * max(0.0f, row_of(open_small(fr.a84.x), 0u).z * sky_through_cloud(fr, p.s.pos.xy, m));
        colour = lerp(colour, sky / max(0.001f, cloud), through);
    }
    uint2 luts = t_tables.Load2(fr.ta + 400u);
    colour *= shadow * tex(luts.y).SampleLevel(s1, p.uv, 0.0f).xyz;
    colour *= lerp(1.0f, float3(row_of(lamp, 20u).zw, row_of(lamp, 21u).x), p.occlusion);
    h.plain = colour;
    h.mirrored = lerp(colour, gray(colour), s.gray_mix);
    h.l = -sun.dir;
    h.nol = dot(h.l, s.n);
    float q = sqrt(abs(h.nol));
    h.soft = tex(luts.x).SampleLevel(s0, float2((h.nol < 0.0f ? -q : q) * 0.5f + 0.5f, 1.0f), 0.0f).xy;
    h.size = r17.z;
    h.blur = lerp(r16.w, r16.z, cloud);
    float along = saturate(dot(h.l, s.r));
    h.ls = s.r;
    if (r17.w > along) h.ls = normalize(r17.z * normalize(sun.dir * along + s.r) - sun.dir);
    return h;
}

// The half vector and the lobe's value, for who changes it.
struct Shine { float3 h, fres; float a, lobe; };
Shine sun_light(Surface s, SunHit h, out float3 spec, out float3 diff)
{
    Shine o;
    float a = s.alpha, vis_v = s.vis_v;
    if (h.blur > 0.0f)
    {
        a = alpha_of(lerp(s.rough, 1.0f, h.blur));
        vis_v = view_vis(s.nov, a * a);
    }
    o.h = normalize(h.ls - s.v);
    o.a = a;
    float3 fres;
    spec = h.mirrored * mirror(s, a, vis_v, h.ls, o.h, h.size, fres, o.lobe);
    o.fres = fres;
    diff = h.soft.x * h.plain * rough_diffuse(a, s.nov5, pow5(1.0f - saturate(h.nol)), saturate(dot(h.l, normalize(h.l - s.v)))) * (1.0f - fres);
    return o;
}

// The sun thrown back up by the ground or the water below.
void light_from_below(Surface s, Sun sun, float open, inout float3 diff)
{
    float low = 1.0f - abs(sun.dir.z);
    diff += sun.colour * ((0.02f + 0.98f * low * sq(sq(low))) * PI_INV * open * saturate(sun.dir.z * s.n.z - sun.dir.x * s.n.x - sun.dir.y * s.n.y));
}

// ---------------------------------------------------------------------------------------------------

LightViews open_lights(Frame fr, Pixel p)
{
    LightViews lv;
    uint4 a108 = words(fr.ta, 108u);
    lv.records = open_bytes(a108.x);
    lv.colors = open_bytes(a108.w);
    lv.caps = one_word(fr.ta, 40u);
    lv.soft = one_word(fr.ta, 400u);
    lv.tile_shadows = one_word(fr.tb, 12u);
    lv.tile_index = fr.a484.x;
    lv.tile_pixels = one_word(fr.ta, 580u);
    lv.packing = float2(row_of(fr.shadow, 5u).x, row_of(fr.shadow, 8u).z);
    lv.gloss_range = row_of(fr.frame, 127u).w;
    lv.masks = float2(p.occlusion, 1.0f - p.occlusion);
    lv.plain = (p.wet_marks & 0x200000u) == 0u;
    lv.body = (p.kind.y & 3u) == 1u;
    lv.wetness = p.wetness;
    lv.absorb = p.absorb;
    return lv;
}

// ---------------------------------------------------------------------------------------------------
// The end: the light from everywhere, what mirrors, what glows by itself, and both targets.

struct Sums { float3 spec, diff, own; };

// How much of the mirrored surroundings the way the pixel is open to lets through.
float mirror_opening(Frame fr, Pixel p, Surface s)
{
    float k = row_of(fr.sky, 34u).z;
    if (k <= 0.0f || (p.kind.y & 7u) == 6u) return 1.0f;
    uint2 size = asuint(row_of(fr.shadow, 33u).xy);
    float3 b = tex(one_word(fr.ta, 536u)).Load(int3(uint2(float2(size) * p.uv), 0)).xyz * 2.0f - 1.0f;
    float w = saturate(length(b));
    if (!(w < 1.0f)) return 1.0f;
    float4 r4 = row_of(fr.shadow, 4u);
    float3 n = normalize(lerp(normalize(b), s.n, w));
    float r = max(0.1f, s.rough), c = dot(n, s.r) / max(0.0001f, w), d = abs(r - w);
    float t = saturate(1.0f - ((-0.698131f * c * c - 0.872664f) * c + 1.5707964f - 3.1415927f * d) / (3.1415927f * (r + w - d)));
    return max(0.0f, k - r4.y * s.rough) * (saturate((t - r4.z) / (r4.w - r4.z)) - 1.0f) + 1.0f;
}

// What mirrors of the surroundings, and what falls in from everywhere.
struct Around { float3 mirrored, fallen; uint marks; };
Around open_around(Frame fr, Pixel p, Surface s)
{
    Around o;
    float2 k = row_of(open_small(fr.a84.x), 0u).xy;       // of the light from everywhere; of everything
    float3 lut = tex(one_word(fr.ta, 528u)).SampleLevel(s1, float2(s.nov, s.rough), 0.0f).xyz;
    float3 around = k.x * tex(fr.a216.w).SampleLevel(s4, p.uv, 0.0f).xyz, sky = k.x * tex(fr.a496.z).SampleLevel(s0, p.uv, 0.0f).xyz;
    float3 e = lut.x * (s.f90 - s.f0) + lut.y * s.f0;
    float3 mirrored = ((1.0f / lut.y - 1.0f) * s.f0 + 1.0f) * e * lerp(around, gray(around), s.gray_mix);
    float3 fallen = (1.0f - e) * lut.z * sky;

    uint marks = p.thing != 65535u ? byte1(kinds(fr), (thing_word(fr, p.thing) << 5u) + 4u) : 0u;
    if ((p.kind.y & 3u) == 1u || (marks & 2u) != 0u)
    {
        // People and what is told to be like them stand out from the background a little.
        Small g = open_small(fr.a168.z);
        float4 r9 = row_of(g, 9u), r10 = row_of(g, 10u);
        float i = saturate(r10.w + s.n.z) * lerp(r9.y, r9.z, saturate(p.z / r9.x)) * lerp(r10.y, r10.z, exp2(times_or_zero(r9.w, log2(saturate(1.0f - s.nov))))) * row_of(g, 1u).z;
        float3 more = row_of(g, 0u).xyz * i + 1.0f;
        mirrored *= more;
        fallen *= more;
    }
    o.mirrored = mirrored;
    o.fallen = fallen;
    o.marks = marks;
    return o;
}

void finish(Frame fr, Pixel p, Surface s, Around around, float more_sky, Sums sums, out float4 light, out uint bare)
{
    float all = row_of(open_small(fr.a84.x), 0u).y;
    uint marks = around.marks;
    float3 diff = sums.diff + around.fallen * (1.0f + more_sky);
    float3 spec = (sums.spec + around.mirrored) * mirror_opening(fr, p, s) + sums.own;

    float4 r30 = row_of(fr.shadow, 30u);
    float glow = (1.0f - r30.w) * byte_of(marks, 24u);
    [branch] if (glow != 0.0f)
    {
        // A pulse of light over things that are marked.
        float at = asfloat(byte1(kinds(fr), (thing_word(fr, p.thing) << 5u) + 20u));
        float3 colour = row_of(fr.shadow, 14u + (14u & (marks >> 2u))).xyz;
        float4 r11 = row_of(fr.shadow, 11u), r13 = row_of(fr.shadow, 13u);
        float t = (r11.x * row_of(fr.frame, 96u).z + at + p.local.x) * 0.15915494f;
        t -= trunc(t);
        float w = abs(sin((t - round(t)) * 6.2831855f)), near = r13.x * p.z + r13.y;
        spec += r11.w * colour * (glow * w / max(0.01f, lerp(r13.z, 1.0f, w)) * saturate(near * near * (3.0f - 2.0f * near)) * max(0.2f, gray(diff)));
    }

    spec *= all;
    float3 d = all * lerp(diff, gray(diff), s.gray_mix);
    light = float4(d * p.colour + spec, gray(row_of(fr.shadow, 4u).x * d + spec));
    uint3 h = f32tof16(min(65504.0f, d));
    bare = ((h.x << 17u) & 0xffc00000u) | ((h.y << 7u) & 0x3ff000u) | ((h.z >> 3u) & 0xffcu);
}

#endif
