// 1cd9bc634417a981, pixel: the light on the plain materials' tiles (drawn with 25ebc92075b62822, one square a tile
// of 16 pixels). What the family has in common, and what is cheaper than in the translation: tiled_lighting.hlsli.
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

struct PSOut { float4 light : SV_Target0; uint bare : SV_Target1; };

PSOut main(noperspective float4 pos : SV_Position)
{
    const uint2 px = uint2(pos.xy);
    Frame fr = open_frame();
    Pixel p = read_pixel(fr, px);
    Surface s = p.s;

    float shadow = sun_shadow(fr, p, px), cloud = cloud_shadow(fr, p);
    float2 soft = soft_shadow(fr, p, px);                 // for the reflection, for the light from below
    Sums sums = (Sums)0;
    [branch] if (shadow > 0.0f || soft.y > 0.0f)
    {
        Sun sun = open_sun(fr, p);
        if (shadow > 0.0f) sun_light(s, reach_sun(fr, p, s, sun, shadow, cloud), sums.spec, sums.diff);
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
                    sums.diff += cd * h.diff * rough_diffuse(a, s.nov5, pow5(1.0f - nol), loh) * (1.0f - fres);
                    sums.own += s.albedo * (1.0f - fres) * back;
                }
            }
        }
    }

    PSOut o;
    finish(fr, p, s, open_around(fr, p, s), soft.x, sums, o.light, o.bare);
    return o;
}
