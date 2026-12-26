// 60aa3af524b8e3d4, pixel: the light on the ground's tiles, with its glints (drawn with 25ebc92075b62822, one square a
// tile of 16 pixels). The family: tiled_lighting.hlsli; the glints, and where they are left to chance: tiled_glints.hlsli.
// The title's program also has a film of water with a mirror and glints of its own, but the film's thickness is read out
// of a constant 0 there: that half never runs, and is left out.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData (16 dwords): ud[2].x = table A, ud[2].y = table B; row 2 is read through the zero in ud[3].w
// - t252, t253 space1: the lists of views and the views' shifts
// - s0-s4: static samplers
// - ISG1: SV_Position (reg 0, noperspective, xy used); OSG1: SV_Target0 (light, its gray), SV_Target1 (uint: the light
//   on the surface before its colour, 11:11:10)
#include "tiled_lighting.hlsli"
#include "tiled_lights.hlsli"
#include "tiled_surface.hlsli"
#include "tiled_glints.hlsli"

struct PSOut { float4 light : SV_Target0; uint bare : SV_Target1; };

PSOut main(noperspective float4 pos : SV_Position)
{
    const uint2 px = uint2(pos.xy);
    Frame fr = open_frame();
    float4 shift = row_of(fr.view, 6u);
    Pixel p = read_pixel(fr, px, shift.xy);
    Surface s = p.s;

    // The glints: pixels of other materials in a quad of this one borrow a neighbour's number of them.
    float4 f101 = row_of(fr.frame, 101u), f102 = row_of(fr.frame, 102u), f103 = row_of(fr.frame, 103u);
    bool mine = (p.material & 31u) == 26u;
    uint own = mine ? uint(255.0f * p.finish) + 1u : 0u, kind_x = QuadReadAcrossX(own), kind_y = QuadReadAcrossY(own), kind_d = QuadReadAcrossDiagonal(own);
    uint kind = own != 0u ? own : kind_x != 0u ? kind_x : kind_y != 0u ? kind_y : kind_d;
    float smooth_depth = tex(one_word(fr.ta, 440u)).SampleLevel(s1, p.uv - 0.5f * float2(shift.x, -shift.y), 0.0f).x;
    float3 place = p.ray * (fr.near_far_product / (fr.range * smooth_depth + fr.near)) - fr.origin;
    Glints g = open_glints(open_small(one_word(fr.ta, 724u)), f101.xy, row_of(fr.sky, 18u).x, place, px, mine, max(kind, 1u) - 1u, 1.0f - p.worn, p.colour, s.rough);
    float ended = glint_fade(f102.zw, f103.xy, p.z / (row_of(fr.view, 5u).y * fr.screen.y));   // (.xy: the end by a lamp's reach, below)

    float shadow = sun_shadow(fr, p, px), cloud = cloud_shadow(fr, p);
    float2 soft = soft_shadow(fr, p, px);                 // for the reflection, for the light from below
    Sums sums = (Sums)0;
    Around around = open_around(fr, p, s);
    const float dim = gray(p.colour);
    float so_far = gray(around.mirrored) + gray(around.fallen) * dim;   // the pixel's light, to weigh the glints against
    [branch] if (quad_any(shadow > 0.0f || soft.y > 0.0f))
    {
        Sun sun = open_sun(fr, p);
        [branch] if (quad_any(shadow > 0.0f))
        {
            float3 spec;
            Shine shine = sun_light(s, reach_sun(fr, p, s, sun, shadow, cloud), spec, sums.diff);
            so_far += gray(sums.diff) * dim;
            [branch] if (g.on) spec *= glint_lobe(g, shine.h, shine.a, shine.lobe, max(f101.z, ended), gray(spec) / (gray(spec) + so_far)) / shine.lobe;
            so_far += gray(spec);
            sums.spec = spec;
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
        Bytes shadows = open_bytes(one_word(fr.ta, 0u));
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
                bool hit = light_at(lv, s, px, rec, a, rough, gloss, r0, r1, r4, h, back, color);
                [branch] if (quad_any(hit))
                {
                    float3 cd = color * h.pic_diff, cs = color * h.pic_spec;
                    cs = lerp(cs, gray(cs), s.gray_mix);
                    float nol = saturate(dot(s.n, h.ld)), loh = saturate(dot(h.ld, normalize(h.ld - s.v)));
                    float3 fres, half_way = normalize(h.ls - s.v), m = mirror(s, a, vis_v, h.ls, half_way, half_hi(r4.z) * h.near, fres, lobe);
                    float3 spec = cs * h.spec * m, diff = cd * h.diff * rough_diffuse(a, s.nov5, pow5(1.0f - nol), loh) * (1.0f - fres);
                    so_far += gray(diff) * dim;
                    [branch] if (g.on)
                    {
                        // They end with the light's distance too, by whether it throws a shadow of its own.
                        bool still = true;
                        if (h.number != 511u) still = ((byte1(shadows, h.number * 136u) >> 1u) & 31u) != 0u;
                        float end = still ? f102.x : f101.w, from = saturate(end - max(0.0001f, f102.y));
                        float fade = max(ended, end >= 1.0f ? 0.0f : saturate((h.far - from) / (end - from)));
                        if (!hit) { half_way = 0.0f; lobe = facets(a, 0.0f); }
                        spec *= glint_lobe(g, half_way, a, lobe, fade, gray(spec) / max(1e-20f, gray(spec) + so_far)) / lobe;
                    }
                    so_far += gray(spec);
                    sums.spec += spec;
                    sums.diff += diff;
                    sums.own += s.albedo * (1.0f - fres) * back;
                }
            }
        }
    }

    PSOut o;
    finish(fr, p, s, around, soft.x, sums, o.light, o.bare);
    return o;
}
