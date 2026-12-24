// CS_Disocclusion: how much of a pixel stood behind something else in the last frame, and what kinds of surface stand around
// it. The greatest depth of the 3 x 3 pixels gives the velocity to follow back; of the four pixels of the last frame around
// that place, by their bilinear weights, those count that share no kind of surface with the nine, and those that lay nearer
// by more than a threshold.
//
// The translation (0.19 ms of a frame at 1120 x 624 on a GTX 1650) fills two 10 x 10 windows of group memory in loops of
// two rounds, one after the other, and tests the picture's bounds anew for each of the nine depths. Here both windows are
// filled at once, a row of a window lies 40 dwords after the last so that a wave's 32 lanes read without conflicts, and
// the bounds are tested once for each column and row.
#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // ud[1].y table 1

Texture2D<uint4> utex(uint e) { Texture2D<uint4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }

#ifndef ROW
#define ROW 40u
#endif
groupshared float depths[10u * ROW];
groupshared uint kinds[10u * ROW];

void fill(uint i, int2 corner, Texture2D<float4> depth, Texture2D<uint4> stencil)
{
    const uint2 cell = uint2(i % 10u, i / 10u);
    const int3 at = int3(corner + int2(cell), 0);
    const uint s = stencil.Load(at).y, kind = ((s & 3u) == 1u ? 1u : 0u) | ((s & 7u) == 2u ? 4u : 0u);
    depths[cell.y * ROW + cell.x] = depth.Load(at).x;
    kinds[cell.y * ROW + cell.x] = kind == 0u ? 8u : kind;
}

[numthreads(8, 8, 1)]
void main(uint2 gid : SV_GroupID, uint2 l : SV_GroupThreadID, uint lane : SV_GroupIndex)
{
    const uint t1 = ud[1].y;
    const uint e = list_word(t1, 0x100u), b = cbv_base(e), e_view = list_word(t1, 0x0u), b_view = raw_base(e_view);
    const float4 sizes = asfloat(raw_view(e).Load4(b));
    const float limit = asfloat(raw_view(e).Load(b + 0x14u));
    const float2 to_linear = asfloat(raw_view(e_view).Load2(b_view + 0x8u));

    const int2 corner = int2(gid * 8u) - 1;
    {
        const Texture2D<float4> depth = tex(list_word(t1, 0x20u));
        const Texture2D<uint4> stencil = utex(list_word(t1, 0x40u));
        fill(lane, corner, depth, stencil);
        if (lane < 36u) fill(lane + 64u, corner, depth, stencil);
    }
    GroupMemoryBarrierWithGroupSync();

    // the greatest depth of the nine (the first of equal ones, by columns) and all their kinds
    const int2 p = corner + 1 + int2(l);
    bool2 inside[3];
    uint i, j;
    [unroll] for (i = 0u; i < 3u; i++)
    {
        const int2 q = p + int(i) - 1;
        inside[i] = and(q > -1, !(sizes.xy <= float2(q)));
    }
    float greatest = -3.40282347e+38f;
    int2 from = 0;
    uint around = 0u;
    [unroll] for (i = 0u; i < 3u; i++)
        [unroll] for (j = 0u; j < 3u; j++)
        {
            const uint at = (l.y + j) * ROW + l.x + i;
            around |= kinds[at];
            if (inside[i].x && inside[j].y)
            {
                const float d = depths[at];
                if (d > greatest) from = p + int2(i, j) - 1;
                greatest = max(d, greatest);
            }
        }

    const float2 moved = tex(list_word(t1, 0x80u)).Load(int3(from, 0)).xy;
    const float moves = any(0.0099999998f < abs(moved)) ? 1.0f : 0.0f;
    const float2 uv = mad(sizes.zw, moved * moves, sizes.zw * (float2(uint2(p)) + 0.5f));
    const float2 place = mad(uv, sizes.xy, -0.5f);
    const float2 f = float2(fract(place.x), fract(place.y));
    const int2 base = int2(floor(place));

    const Texture2D<uint4> last_kinds = utex(list_word(t1, 0x60u));
    const Texture2D<float4> last_depth = tex(list_word(t1, 0xa0u));
    const float4 weights = float4((1.0f - f.y) * (1.0f - f.x), (1.0f - f.y) * f.x, (1.0f - f.x) * f.y, f.y * f.x);
    const float further = to_linear.y + 1.0f;
    const float here = to_linear.x * (1.0f / (further - greatest));
    float hidden = 0.0f;
    [unroll] for (i = 0u; i < 4u; i++)
    {
        const int3 q = int3(base + int2(i & 1u, i >> 1u), 0);
        float counts = 1.0f;
        if ((last_kinds.Load(q).x & around) != 0u)
        {
            const float then = 1.0f / (further - last_depth.Load(q).x);
            counts = limit < saturate(mad(-to_linear.x, then, here)) ? 1.0f : 0.0f;
        }
        hidden = mad(counts, weights[i], hidden);
    }
    precise const float whole = weights.w + (weights.z + (weights.y + weights.x)); // not simplified: the console divides by the rounded sum
    const float share = hidden * (1.0f / whole);

    RWTexture2D<float4> out_kinds = ResourceDescriptorHeap[min(list_word(t1, 0xc0u), NULL_SLOT)];
    RWTexture2D<float4> out_share = ResourceDescriptorHeap[min(list_word(t1, 0xe0u), NULL_SLOT)];
    out_kinds[uint2(p)] = asfloat(around).xxxx; // the console stores the register as it is
    out_share[uint2(p)] = share.xxxx;
}
