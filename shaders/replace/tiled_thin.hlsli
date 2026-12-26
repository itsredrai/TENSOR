#ifndef LARP_TILED_THIN_INCLUDED
#define LARP_TILED_THIN_INCLUDED

// TENSOR: the light on thin things that let it through, for the two programs of tiled_lighting.hlsli that have it.
// TILED_GLOWS: the pixel also gives light by itself.

#define TILED_THROUGH
#include "tiled_lighting.hlsli"
#include "tiled_lights.hlsli"
#include "tiled_surface.hlsli"

// How a thin thing shares its light: what stays on its side, what comes through and how much of that keeps its way.
struct Thin { float keep, through, along; };
Thin open_thin(Pixel p)
{
    Thin o = (Thin)0;
    o.keep = 1.0f;
    float k = p.finish;
#ifndef TILED_GLOWS                                       // what glows never shares the number with anything
    if ((p.material & 31u) == 27u) k = 0.06666667f * float((uint(255.0f * p.finish) >> 4u) & 15u);
#endif
    k = saturate(k * (1.0f - p.worn));
    if (k > 0.0f)
    {
        float twice = saturate(k + k), s = exp2((twice * twice * 0.09137069f - 0.09617967f) / max(0.0001f, 0.2f * k));
        o.through = 0.25f * s * (s * s + 3.0f);
        if (o.through > 0.0f) o.keep = 1.0f - 0.6f * twice;
        o.along = saturate((k - 0.5f) * 2.0f);
    }
    return o;
}
// The diffuse light: x of what falls on the side one sees, y of what goes through. `cosine`: how straight on.
float2 thin_diffuse(Surface s, Thin thin, float a, float nol, float loh, float cosine)
{
    float n5 = pow5(1.0f - nol), f = 2.0f * loh * loh * a, h = thin.through == 0.0f ? 0.5f * a - 1.0f : -0.5f;
    float edge = (n5 * h + 1.0f) * (s.nov5 * h + 1.0f), g = 0.9f * thin.along;
    float2 o = float2(thin.keep * PI_INV * (1.0f - 0.33774835f * a) * (((f - 1.0f) * s.nov5 * n5 + n5 + s.nov5) * f + edge), 0.0f);
    if (thin.through > 0.0f)
        o.y = PI_INV * thin.through * (1.0f - 0.8283803f * thin.along) * edge * ((1.0f - g * g) * exp2(-1.5f * log2(1.8f * thin.along * cosine + g * g + 1.0f)) + 2.0f);
    return o;
}

#ifdef TILED_GLOWS
// The light the pixel gives by itself: four bytes, 8 bits a colour and 5 of a shared power of two.
float3 own_glow(Frame fr, uint2 px)
{
    uint4 b = uint4(round(255.0f * saturate(tex(one_word(fr.ta, 632u)).Load(int3(px, 0)))));
    uint v = b.x | (b.y << 8u) | (b.z << 16u) | (b.w << 24u);
    return row_of(open_small(fr.a84.x), 0u).x * exp2(float(int(v >> 27u) - 24)) * float3(v & 510u, (v >> 9u) & 510u, (v >> 18u) & 510u);
}
#endif

void light_thin(uint2 px, out float4 light, out uint bare)
{
    Frame fr = open_frame();
    Pixel p = read_pixel(fr, px);
    Surface s = p.s;
    Thin thin = open_thin(p);

    float shadow = sun_shadow(fr, p, px), cloud = cloud_shadow(fr, p);
    float2 soft = soft_shadow(fr, p, px);                 // for the reflection, for the light from below
    Sums sums = (Sums)0;
    [branch] if (shadow > 0.0f || soft.y > 0.0f)
    {
        Sun sun = open_sun(fr, p);
        if (shadow > 0.0f)
        {
            SunHit sh = reach_sun(fr, p, s, sun, shadow, cloud);
            Shine shine = sun_light(s, sh, sums.spec, sums.diff);
            float2 d = thin_diffuse(s, thin, shine.a, saturate(sh.nol), saturate(dot(sh.l, normalize(sh.l - s.v))), dot(s.v, sun.dir));
            sums.diff = sh.plain * ((1.0f - shine.fres) * (d.x * sh.soft.x) + d.y * sh.soft.y);
        }
        if (soft.y > 0.0f) light_from_below(s, sun, soft.y, sums.diff);
    }

    // The lights of the cell.
    Texture3D<uint4> grid = ResourceDescriptorHeap[min(fr.b36.y, NULL_SLOT)];
    const uint2 cell = px >> 3u;
    uint range = grid.Load(int4(cell, 0, 0)).x;
    [branch] if (range != 0xffffffffu && (range & 0xffffu) <= (range >> 16u))
    {
        LightViews lv = open_lights(fr, p);
        uint last = min(range >> 16u, (range & 0xffffu) + 127u);
        [loop] for (uint w = range & 0xffffu; w <= last; w++)
        {
            uint bits = grid.Load(int4(cell, w + 1u, 0)).x;
            [loop] for (uint left = 32u; left != 0u && bits != 0u; left--)
            {
                uint bit = firstbitlow(bits);
                bits &= bits - 1u;
                uint rec = (w * 32u + bit) << 9u;
                uint4 r0, r1, r4;
                light_heads(lv, rec, r0, r1, r4);
                float a = s.alpha, vis_v = s.vis_v, rough = s.rough, gloss = s.gloss, least = byte_of(r4.w, 24u);
                if (least > 0.0f)
                {
                    rough = lerp(s.rough, 1.0f, least);
                    a = alpha_of(rough);
                    vis_v = view_vis(s.nov, a * a);
                    gloss = gloss_of(rough);
                }
                LightHit h;
                float back, lobe;
                float3 color;
                [branch] if (light_at(lv, s, px, rec, a, rough, gloss, r0, r1, r4, h, back, color))
                {
                    float3 cd = color * h.pic_diff, cs = color * h.pic_spec;
                    cs = lerp(cs, gray(cs), s.gray_mix);
                    float nol = saturate(dot(s.n, h.ld)), loh = saturate(dot(h.ld, normalize(h.ld - s.v)));
                    float3 fres, m = mirror(s, a, vis_v, h.ls, normalize(h.ls - s.v), half_hi(r4.z) * h.near, fres, lobe);
                    sums.spec += cs * h.spec * m;
                    float2 d = thin_diffuse(s, thin, a, nol, loh, -dot(s.v, h.lt));
                    sums.diff += cd * ((1.0f - fres) * (d.x * h.diff) + d.y * h.round);
                    sums.own += s.albedo * (1.0f - fres) * (thin.keep * back);
                }
            }
        }
    }

#ifdef TILED_GLOWS
    sums.own += own_glow(fr, px);
#endif
    finish(fr, p, s, open_around(fr, p, s), soft.x, sums, light, bare);
}

#endif
