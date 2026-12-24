// The bloom's first steps down, 93cbd0fbe56c13e3 (CS_BloomDownsampleKaris) and 84cab312955c0693 (the same with the optical
// mask, OPTICAL_MASK): thirteen taps of the picture above, each weighted by 1 / (1 + its light), as five boxes of four.
//
// The console's group of 16 x 16 threads makes 14 x 14 texels: every thread takes the picture at its texel's middle and at
// its corner and leaves both, weighted, in group memory; the inner 14 x 14 threads then add up their neighbours', five boxes
// a texel, though the four inner boxes of a texel are also those of the texels around it. Here a group is one wave of 32
// threads: each has a column of the 16 and half of its rows, adds up the pairs of its own column, takes the pairs of the
// column beside it from that lane and makes each box once. No group memory (60 dwords a thread went through it, and that is
// what the translation waits for), no barrier, and a quarter of the additions.
//
// Of the console's 0 times anything is 0 (v_mul_legacy_f32) all that a sample can reach is kept: a sample whose weight is 0
// counts as nothing (the picture is infinite there); the first inner box and the outer one are nothing when all four weights
// are 0. The boxes' four samples are added in another order than the console's, which can change the last bit of a sum.
// With the mask, its colour is a product of one that depends on the column and one on the row: a thread works out its
// column's for itself and one row's for the group, where the translation does both for every texel.
//
// Interface: the translation's (a part of it). User data b0 space0, 8 dwords (4: table 0, 5: table 1).

#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
SamplerState linear_sampler : register(s0, space0);

#define ROWS 9u // of samples a thread takes: seven rows of texels and the ones above and below

// the light's weight beside the light times it
float4 weighted(float3 c, float exposure, float share)
{
    const float3 e = exposure * c;
    const float light = mad(0.072099999f, e.z, mad(0.21250001f, e.x, 0.71539998f * e.y));
    const float w = 1.0f / mad(share, light, 1.0f);
    const float3 cw = c * w;
    return float4(w == 0.0f ? 0.0f : cw.x, w == 0.0f ? 0.0f : cw.y, w == 0.0f ? 0.0f : cw.z, w);
}

#ifdef OPTICAL_MASK
// one side of the mask at u: three colours, blended pairwise twice and then by u
float3 mask_side(float3 texel, float least, float3 scale, float3 a0, float3 b0, float3 c0, float bend, float2 rise, float3 fall, float u)
{
    precise const float3 a = max(least, mad(scale.x, texel.x, a0));
    precise const float3 b = max(least, mad(scale.y, texel.y, b0));
    precise const float3 c = max(least, mad(scale.z, texel.z, c0));
    precise const float3 between = mad(c + a, 0.5f, -b);
    precise const float3 middle = mad(bend, between, b);
    const float up = saturate(rise.y + saturate(mul_leg(rise.x, u)));
    const float down = saturate(saturate(mul_leg(fall.y, saturate(u - fall.x))) - fall.z);
    precise const float3 low = mad(middle - a, up, a);
    precise const float3 high = mad(c - middle, down, middle);
    precise const float3 side = mad(high - low, u, low);
    return side;
}
#endif

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint2 gid : SV_GroupID)
{
    const uint i = WaveGetLaneIndex();
    const uint t1 = ud[1].y;
    const uint e = list_word(t1, 0x80u), b = cbv_base(e);
    const ByteAddressBuffer constants = raw_view(e);
    const float4 sizes = asfloat(constants.Load4(b + 16u));
    const uint x = i & 15u, before = (i - 1u) & 31u, behind = (i + 1u) & 31u;
    const int2 p = int2(gid * 14u + uint2(x, (i >> 4u) * 7u)) - 1; // the texel of the thread's first row
    uint r;

    float4 pairs[ROWS]; // of the samples at the middles, r - 1 and r
    float4 outer_pairs[ROWS]; // of those at the corners, r and r + 1
    {
        const uint e_exposure = list_word(ud[1].x, 0x80u);
        const float exposure = asfloat(raw_view(e_exposure).Load(raw_base(e_exposure)));
        const Texture2D<float4> picture = tex(list_word(t1, 0x20u));
        float3 middles[ROWS], corners[ROWS];
        [unroll] for (r = 0u; r < ROWS; r++)
        {
            const float2 at = float2(p + int2(0, r));
            middles[r] = picture.SampleLevel(linear_sampler, sizes.xy * (at + 0.5f), 0.0f).xyz;
            corners[r] = r == 0u ? 0.0f : picture.SampleLevel(linear_sampler, sizes.xy * at, 0.0f).xyz;
        }
        float4 m = weighted(middles[0], exposure, sizes.w), c = weighted(corners[1], exposure, sizes.w);
        pairs[0] = 0.0f;
        outer_pairs[0] = 0.0f;
        outer_pairs[ROWS - 1u] = 0.0f;
        [unroll] for (r = 1u; r < ROWS; r++)
        {
            const float4 m1 = weighted(middles[r], exposure, sizes.w);
            pairs[r] = m + m1;
            m = m1;
            if (r + 1u < ROWS)
            {
                const float4 c1 = weighted(corners[r + 1u], exposure, sizes.w);
                outer_pairs[r] = c + c1;
                c = c1;
            }
        }
    }
#ifdef OPTICAL_MASK
    float3 column_mask, row_mask;
    {
        const float4 r2 = asfloat(constants.Load4(b + 0x20u)), r3 = asfloat(constants.Load4(b + 0x30u)), r4 = asfloat(constants.Load4(b + 0x40u));
        const float4 r5 = asfloat(constants.Load4(b + 0x50u)), r6 = asfloat(constants.Load4(b + 0x60u)), r7 = asfloat(constants.Load4(b + 0x70u));
        const float4 r8 = asfloat(constants.Load4(b + 0x80u)), r9 = asfloat(constants.Load4(b + 0x90u)), r10 = asfloat(constants.Load4(b + 0xa0u));
        const float least = asfloat(constants.Load(b + 0xb0u));
        const Texture2D<float4> strengths = tex(list_word(t1, 0x0u));
        column_mask = mask_side(strengths.Load(int3(3, 0, 0)).xyz, least, float3(r9.w, r10.x, r10.y), r6.yzw, r7.yzw, r8.yzw, r10.w,
                                float2(r9.z, r7.x), float3(r8.x, r9.y, r9.x), sizes.x * (float(p.x) + 0.5f));
        row_mask = mask_side(strengths.Load(int3(2, 0, 0)).xyz, least, float3(r5.z, r5.w, r6.x), r2.xyz, r3.xyz, r4.xyz, r10.z,
                             float2(r5.y, r2.w), float3(r3.w, r5.x, r4.w), sizes.y * (float(int(gid.y * 14u + i) - 1) + 0.5f));
    }
#endif
    // the box between this column and the one before it, by its weights: rows r - 1 and r of the samples
    float3 boxes[ROWS];
    bool dark[ROWS];
    [unroll] for (r = 1u; r < ROWS; r++)
    {
        const float4 box = WaveReadLaneAt(pairs[r], before) + pairs[r];
        boxes[r] = box.xyz * (1.0f / box.w);
        dark[r] = box.w == 0.0f;
    }
    const float4 scale = asfloat(constants.Load4(b));
    const RWTexture2D<float4> target = ResourceDescriptorHeap[min(list_word(t1, 0x40u), NULL_SLOT)];
    [unroll] for (r = 1u; r < ROWS - 1u; r++)
    {
        // the first box of a texel is nothing where all its weights are 0, the others then make it no number
        const float3 below = boxes[r + 1u], mine = (dark[r] ? 0.0f : boxes[r]) + below, others = WaveReadLaneAt(boxes[r] + below, behind);
        const float4 outer = outer_pairs[r] + WaveReadLaneAt(outer_pairs[r], behind);
        const float half_part = outer.w == 0.0f ? 0.0f : 0.5f / outer.w;
        const float3 light = mad(0.125f, mine + others, outer.xyz * half_part);
        const bool finite = all(isfinite(light));
        const float3 kept = float3(finite ? min(max(light.x, 0.0f), 65535.0f) : 0.0f, finite ? min(max(light.y, 0.0f), 65535.0f) : 0.0f, finite ? min(max(light.z, 0.0f), 65535.0f) : 0.0f);
        float3 o = float3(mul_leg(scale.x, kept.x), mul_leg(scale.y, kept.y), mul_leg(scale.z, kept.z));
#ifdef OPTICAL_MASK
        const float3 mine_mask = WaveReadLaneAt(row_mask, (i >> 4u) * 7u + r);
        o = float3(mul_leg(o.x, mine_mask.x), mul_leg(o.y, mine_mask.y), mul_leg(o.z, mine_mask.z));
        o = float3(mul_leg(o.x, column_mask.x), mul_leg(o.y, column_mask.y), mul_leg(o.z, column_mask.z));
#endif
        if (x != 0u && x != 15u) target[uint2(p + int2(0, r))] = float4(o, scale.w);
    }
}
