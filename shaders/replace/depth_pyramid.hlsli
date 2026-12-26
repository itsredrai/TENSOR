// The first four levels of the depth pyramid: level 0 is the least of 3 x 3 depths, each next one the least of 2 x 2.
// With CPU_OCCLUSION a depth is first held up by the small picture of what the title's own occlusion pass drew: the greater
// of the depth and the least of the small picture under it.
//
// The translation counts a group's two waves with an atomic and two barriers and, for each of the nine depths, walks the
// texels of the small picture under it in two loops of its own, reading the same one to four texels up to nine times.
// Here a lane is its thread's index (as in 2561af9577c47289), and the texels under all nine are read once. In the title
// they are at most 2 x 2; the loop for more is only there so that any sizes give the same picture.
#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[3]; }; // ud[1].x table 0, .y table 1, .zw source texels a pixel; ud[2].xy a source texel
SamplerState s0 : register(s0, space0);
groupshared float other_half;

#ifdef CPU_OCCLUSION
struct Small { Texture2D<float4> t; float3 k; };
float occluder(Small s, uint2 at)
{
    const float d = mad(s.t.Load(int3(at, 0)).x, -s.k.z, s.k.x), i = 1.0f / (d - s.k.y);
    return min(mul_leg(d, i), 1.0f);
}
#endif

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint2 gid : SV_GroupID, uint t : SV_GroupIndex)
{
    const uint2 p = gid * 8u + uint2(t & 7u, t >> 3u);
    const uint t1 = ud[1].y;
    const Texture2D<float4> depth = tex(list_word(t1, 0x20u));
    const float2 corner = asfloat(ud[1].zw) * float2(p), texel = asfloat(ud[2].xy);
    float4 held[3]; // the least of the small picture under depth [y][x]
    uint x, y;
    for (y = 0u; y < 3u; y++) held[y] = 0.0f;

#ifdef CPU_OCCLUSION
    {
        const uint t0 = ud[1].x, e = list_word(t0, 0x0u), b = raw_base(e), f = list_word(t1, 0x0u);
        const uint4 sizes = raw_view(f).Load4(raw_base(f));
        const float2 small = float2(raw_view(e).Load2(b));
        Small s;
        s.t = tex(list_word(t0, 0x20u));
        s.k = asfloat(raw_view(e).Load3(b + 8u));
        const float2 a_pixel = small * (1.0f / float2(sizes.xy)), a_depth = small * (1.0f / float2(sizes.zw));
        const float2 c0 = a_pixel * float2(p), c1 = mad(a_pixel, float2(p), a_depth), c2 = mad(a_depth, 2.0f, c0);
        // the first and the last texel under each column and row of depths
        const uint2 from[3] = { uint2(c0), uint2(c1), uint2(c2) }, to[3] = { uint2(c1), uint2(a_depth + c1), uint2(a_depth + c2) };
        const uint2 lo = from[0], hi = to[2];
        for (y = 0u; y < 3u; y++) held[y] = 1.0f;
        if (all(hi - lo <= 1u))
        {
            float v[2][2];
            const bool2 two = hi != lo;
            v[0][0] = occluder(s, lo);
            v[0][1] = two.x ? occluder(s, uint2(hi.x, lo.y)) : v[0][0];
            v[1][0] = two.y ? occluder(s, uint2(lo.x, hi.y)) : v[0][0];
            v[1][1] = all(two) ? occluder(s, hi) : two.x ? v[0][1] : v[1][0];
            [unroll] for (y = 0u; y < 3u; y++)
            {
                const bool top = from[y].y == lo.y, bottom = to[y].y == hi.y;
                const float l = min(top ? v[0][0] : 1.0f, bottom ? v[1][0] : 1.0f), r = min(top ? v[0][1] : 1.0f, bottom ? v[1][1] : 1.0f);
                [unroll] for (x = 0u; x < 3u; x++) held[y][x] = min(from[x].x == lo.x ? l : 1.0f, to[x].x == hi.x ? r : 1.0f);
            }
        }
        else
        {
            const uint2 n = min(hi - lo, 63u);
            [loop] for (uint j = 0u; j <= n.y; j++)
                [loop] for (uint i = 0u; i <= n.x; i++)
                {
                    const uint2 at = lo + uint2(i, j);
                    const float v = occluder(s, at);
                    [unroll] for (y = 0u; y < 3u; y++)
                        [unroll] for (x = 0u; x < 3u; x++)
                            if (at.x >= from[x].x && at.x <= to[x].x && at.y >= from[y].y && at.y <= to[y].y) held[y][x] = min(held[y][x], v);
                }
        }
    }
#endif

    float d = 3.40282347e+38f;
    [unroll] for (y = 0u; y < 3u; y++)
        [unroll] for (x = 0u; x < 3u; x++)
        {
            const float s = depth.SampleLevel(s0, mad(float2(x, y) + 0.5f, texel, corner), 0.0f).x;
#ifdef CPU_OCCLUSION
            d = min(d, max(s, held[y][x]));
#else
            d = min(d, s);
#endif
        }

    const uint lane = WaveGetLaneIndex();
    { RWTexture2D<float4> u = ResourceDescriptorHeap[min(list_word(t1, 0x60u), NULL_SLOT)]; u[p] = d; }
    d = min(d, WaveReadLaneAt(d, lane ^ 8u));
    d = min(d, WaveReadLaneAt(d, lane ^ 1u));
    if ((t & 9u) == 0u) { RWTexture2D<float4> u = ResourceDescriptorHeap[min(list_word(t1, 0xa0u), NULL_SLOT)]; u[p >> 1u] = d; }
    d = min(d, WaveReadLaneAt(d, lane ^ 16u));
    d = min(d, WaveReadLaneAt(d, lane ^ 2u));
    if ((t & 27u) == 0u) { RWTexture2D<float4> u = ResourceDescriptorHeap[min(list_word(t1, 0x40u), NULL_SLOT)]; u[p >> 2u] = d; }
    d = min(d, WaveReadLaneAt(d, lane ^ 4u));
    if (t == 32u) other_half = d;
    GroupMemoryBarrierWithGroupSync();
    if (t == 0u) { RWTexture2D<float4> u = ResourceDescriptorHeap[min(list_word(t1, 0x80u), NULL_SLOT)]; u[p >> 3u] = min(other_half, d); }
}
