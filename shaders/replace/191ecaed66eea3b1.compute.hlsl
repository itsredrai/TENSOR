// 191ecaed66eea3b1, compute: CS_ShadowRenderTiledCascades, the sun's shadows. One group a tile of 16 x 16 pixels of the
// title's list (table 0 +0x780), a thread a pixel. It writes the square root of the sun's light to table 0 +0x7e0 and
// the light's colour to +0x7c0, and sets bit 14 of the tile's own word past the list where a pixel has a soft edge.
// The steps are in sun_shadows.hlsli, shared with ab5455fc6abb804f.
//
// Why by hand. What stood here before was the console's listing, a statement an instruction, every run of them under its
// own `if (live)`, with all of the console's registers carried from one to the next. On a GTX 1650 in the running game
// (Downtown, balanced) that took 2.45 to 2.81 ms a frame. By parts, measured with cut versions of it: the march on the
// screen 1.5, the cascades with their three compares 0.75, the exchange below 0.2, the search for the soft edge 0.1, the
// G-buffer 0.13. The listing holds its long second half twice, for materials that let light through and for the rest;
// the halves differ in one test only. Written once, with branches, it is a sixth of the code and took 0.30 to 0.33 ms in
// the same places.
//
// Where a pixel depends on others. The console runs 64 lanes a wave, four rows of 16. With bit 5 of the title's word
// (table 1 +0x120, dword 63) the last eight steps of the march are made only where some lane of the wave has met a depth
// below 0. EXACT_WAVE 1 keeps that through group memory, with two barriers outside every branch. With 0 each pixel asks
// for itself, and those beside such a depth lose the far part of the march's shadow; in the game it was no faster.
//
// Compared with the listing's port on the card, both on the same views of a made-up world: nearly every pixel has the
// same bits, and in a scene with constants as a real view has them a few of 38750 pixels are visibly apart, where a last
// bit moves a point sample over the border of two texels. With constants thrown at random there are more: the console
// keeps a NaN from the root of a negative shade, which no title sets, and this code does not.
#ifndef EXACT_WAVE
#define EXACT_WAVE 1
#endif

#include "sun_shadows.hlsli"

#if EXACT_WAVE
// (Two words a wave: the console's program has its second half twice, for the kinds that let light through and for the
// others, and each counts its own lanes alone.)
groupshared uint near_edge[8];
#endif

[numthreads(256, 1, 1)]
void main(uint3 group_id : SV_GroupID, uint gi : SV_GroupIndex)
{
    Pixel x;
    Marching r = (Marching)0;
    bool inside = open_pixel(group_id.x, gi, x), searched = false, marching = false;
    float light = 0.0f, lift = 0.0f;
    float3 colour = 0.0f;
    if (inside)
    {
        [branch] if (read_surface(x))
        {
            Cascade c;
            float shade = 0.0f, outside = 0.0f;
            colour = 1.0f;
            if (find_place(x, c))
            {
                shade = shadow(x, c, searched);
                if (tex(0x420u).SampleLevel(clamp_point, c.uv, 0.0f).x < c.z) colour = tex(0x3e0u).SampleLevel(clamp_linear, c.uv, 0.0f).xyz;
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
    }
    bool any_near = r.near_edge;
#if EXACT_WAVE
    uint wave = (place_in_tile(gi).y >> 2u) + ((x.kind & 0x490u) != 0u ? 4u : 0u);
    if (gi < 8u) near_edge[gi] = 0u;
    GroupMemoryBarrierWithGroupSync();
    if (any_near) near_edge[wave] = 1u;
    GroupMemoryBarrierWithGroupSync();
    any_near = near_edge[wave] != 0u;
#endif
    if (marching) light *= finish_march(r, any_near);
    if (inside) write_pixel(x, lift, light, colour);
    mark_tile(x, searched);
}
