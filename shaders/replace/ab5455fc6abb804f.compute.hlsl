// ab5455fc6abb804f, compute: CS_ShadowRenderTiledCascadesAlpha, the sun's shadows in the tiles where its light may also
// come through things that colour it. As 191ecaed66eea3b1, whose steps it shares (sun_shadows.hlsli; what was compared
// is said there), with a second map: the colour of those things (table 0 +0x3e0) and their depth (+0x420).
//
// Where a pixel depends on others: the console's wave, 64 lanes, four rows of 16, at two places. If the colour map is
// white at every lane's own point the wave takes the plain way of 191ecaed66eea3b1; if it is not at one of them, every
// lane searches both maps at twelve points and takes the colour from six more. And the last eight steps of the march, as
// in 191ecaed66eea3b1. Both go through group memory, with three barriers outside every branch.
//
// Against the listing's port that stood here, on a GTX 1650 in the running game (Downtown, balanced): 0.025 ms a frame
// for 0.032 where few tiles are of this kind, and no less, 0.58 for 0.59, in a street where many are. Offline, 2405
// tiles of a made-up world, all of this kind: 0.7 to 1.3 ms for 0.9 to 1.7, and about half where every wave is white.

#include "sun_shadows.hlsli"

// (Two words a wave, as in 191ecaed66eea3b1.)
groupshared uint near_edge[8], coloured[8];

[numthreads(256, 1, 1)]
void main(uint3 group_id : SV_GroupID, uint gi : SV_GroupIndex)
{
    Pixel x;
    Cascade c = (Cascade)0;
    Marching r = (Marching)0;
    if (gi < 8u) { near_edge[gi] = 0u; coloured[gi] = 0u; }
    bool inside = open_pixel(group_id.x, gi, x), lit = false, placed = false, white = true, searched = false, marching = false;
    float light = 0.0f, lift = 0.0f;
    float3 colour = 0.0f;
    if (inside)
    {
        [branch] if (read_surface(x))
        {
            lit = true;
            placed = find_place(x, c);
            if (placed) white = all(tex(0x3e0u).SampleLevel(clamp_linear, c.uv, 0.0f).xyz == 1.0f);
        }
    }
    uint wave = (place_in_tile(gi).y >> 2u) + ((x.kind & 0x490u) != 0u ? 4u : 0u);
    GroupMemoryBarrierWithGroupSync();
    if (!white) coloured[wave] = 1u;
    GroupMemoryBarrierWithGroupSync();
    [branch] if (lit)
    {
        float shade = 0.0f, outside = 0.0f;
        colour = 1.0f;
        if (placed)
        {
            [branch] if (coloured[wave] == 0u) shade = shadow(x, c, searched);
            else
            {
                searched = true;
                float three = compare3(x, c);
                [branch] if (!c.behind || 0.0001f <= 0.333333343f * three)
                    shade = penumbra_coloured(float3(c.uv, c.z), x.turn, c.texel, c.radius, c.wide, c.bias, c.sharp, c.behind, three, colour);
            }
            fade(x, c, shade, colour, outside);
        }
        light = veiled(x, shade);
        [branch] if (0.0001f < light)
        {
            if ((x.tile_flags & 0x2004u) != 0u) light *= half_size(x, x.view.load(280u), 1.0f - outside);
            [branch] if (0.0001f < light)
            {
                marching = true;
                start_march(x, 1.0f - outside, r);
            }
        }
        lift = x.view.f(88u);
    }
    if (r.near_edge) near_edge[wave] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (marching) light *= finish_march(r, near_edge[wave] != 0u);
    if (inside) write_pixel(x, lift, light, colour);
    mark_tile(x, searched);
}
