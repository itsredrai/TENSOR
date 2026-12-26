// 1b14318ca02eeada, pixel: the light on the tiles of things that glow by themselves; thin ones among them let light
// through (drawn with 25ebc92075b62822, one square a tile of 16 pixels). The family: tiled_lighting.hlsli.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData (16 dwords): ud[2].x = table A, ud[2].y = table B; row 2 is read through the zero in ud[3].w
// - t252, t253 space1: the lists of views and the views' shifts
// - s0-s4: static samplers
// - ISG1: SV_Position (reg 0, noperspective, xy used); OSG1: SV_Target0 (light, its gray), SV_Target1 (uint: the light
//   on the surface before its colour, 11:11:10)
#define TILED_GLOWS
#include "tiled_thin.hlsli"

struct PSOut { float4 light : SV_Target0; uint bare : SV_Target1; };

PSOut main(noperspective float4 pos : SV_Position)
{
    PSOut o;
    light_thin(uint2(pos.xy), o.light, o.bare);
    return o;
}
