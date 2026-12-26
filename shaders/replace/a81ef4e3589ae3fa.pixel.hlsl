// a81ef4e3589ae3fa, pixel: the outlines around marked things, over the whole drawn picture.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData (12 dwords): ud[2].x = table B
// - t252, space1: descriptor table slot lists
// - s0, s1, space0: immediate static samplers
// - table B: +32 marks (xy a normal, z the mark's number / 51, w), +64 the picture, +96 what fades the outline, +128 depth,
//   +160 the view's constants, +192 the pass's own
// - in: TEXCOORD0.xy; out: SV_Target0
//
// Most pixels carry no mark: they need their colour, the fade and one mix. The translation read its constants through raw
// views for each of them; here they are rows of constant buffers (own_rows.hlsli), and what only a marked pixel needs is
// read behind the test. Half the time.

cbuffer UserData : register(b0, space0)
{
    uint4 ud[3];
};

ByteAddressBuffer t_tables : register(t252, space1);

SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);

#include "own_rows.hlsli"

// The console's multiplication: 0 times anything is 0.
float mul0(float a, float b)
{
    return ((a == 0.0f) | (b == 0.0f)) ? 0.0f : a * b;
}

struct PSInput
{
    noperspective float4 svPos : SV_Position;
    linear        float4 col   : COLOR0;
    linear        float2 uv    : TEXCOORD0;
};

float4 main(PSInput inp) : SV_Target0
{
    const float2 uv = inp.uv;
    const uint table = (ud[2].x >> 5u) << 2u;
    const uint4 list = t_tables.Load4(table + 4u);
    const uint2 more = t_tables.Load2(table + 20u);

    Texture2D<float4> marks = ResourceDescriptorHeap[min(list.x, NULL_SLOT)];
    Texture2D<float4> picture = ResourceDescriptorHeap[min(list.y, NULL_SLOT)];
    Texture2D<float4> fades = ResourceDescriptorHeap[min(list.z, NULL_SLOT)];
    Texture2D<float4> depths = ResourceDescriptorHeap[min(list.w, NULL_SLOT)];
    const Own own = own_of(more.y);

    uint2 dims;
    picture.GetDimensions(dims.x, dims.y);
    const float2 size = float2(dims);

    // Where the pixel lies, and how far the outline has faded there.
    precise float2 at = size * uv;
    const float depth = depths.SampleLevel(s0, uv, 0.0f).x;
    const float4 r7 = row_of(own, 7u), r8 = row_of(own, 8u), r9 = row_of(own, 9u), r10 = row_of(own, 10u), r5 = row_of(own, 5u);
    precise float3 place = r10.xyw + mad(r9.xyw, depth, mad(r8.xyw, at.y, r7.xyw * at.x));
    precise float per_w = 1.0f / place.z;
    precise float2 fade_at = float2(mul0(mad(place.x, per_w, -r5.x), 1.0f / r5.z), mul0(mad(-place.y, per_w, -r5.y), 1.0f / r5.w));
    const float fade = max(0.0199999996f, saturate(fades.Sample(s1, fade_at).x));

    const float3 tint = row_of(own, 3u).xyz;
    float3 color = picture.Sample(s1, uv).xyz;
    const uint mark = uint(51.0f * marks.Sample(s0, uv).z);
    [branch]
    if (mark != 0u)
    {
        const Own view = own_of(more.x);
        const float4 v8 = row_of(view, 8u), v9 = row_of(view, 9u), v10 = row_of(view, 10u);
        const float2 ndc = (uv - 0.5f) * 2.0f;
        const float3 r0 = row_of(own, 0u).xyz;
        const float r2w = row_of(own, 2u).w;
        const float4 r6 = row_of(own, 6u);
        const float3 toward = float3(
            mad(v8.y, ndc.y, mad(v8.x, ndc.x, v8.w)),
            mad(v9.y, ndc.y, mad(v9.x, ndc.x, v9.w)),
            mad(v10.y, ndc.y, mad(v10.x, ndc.x, v10.w)));

        // The four corners around the pixel: marks and depths.
        const float2 px = 1.0f / size;
        const float2 lo = mad(px, -r0.x, uv), hi = mad(r0.x, px, uv);
        const float4 m00 = marks.SampleLevel(s0, lo, 0.0f), m11 = marks.SampleLevel(s0, hi, 0.0f);
        const float4 m10 = marks.SampleLevel(s0, float2(hi.x, lo.y), 0.0f), m01 = marks.SampleLevel(s0, float2(lo.x, hi.y), 0.0f);
        const float d01 = depths.SampleLevel(s0, float2(lo.x, hi.y), 0.0f).x, d00 = depths.SampleLevel(s0, lo, 0.0f).x;
        const float d11 = depths.SampleLevel(s0, hi, 0.0f).x, d10 = depths.SampleLevel(s0, float2(hi.x, lo.y), 0.0f).x;

        // How much the surface faces the eye.
        const float2 e = mad(m00.xy, 2.0f, -1.0f);
        const float nz = 1.0f - abs(e.x) - abs(e.y);
        const float fold = max(-nz, 0.0f);
        const float2 n = e + select(e > 0.0f, -fold, fold);
        const float len = rsqrt(mad(nz, nz, mad(n.x, n.x, n.y * n.y)));
        const float3 normal = float3(mad(len + len, n, -1.0f), mad(nz + nz, len, -1.0f));
        const float faces = mad(normal.z, toward.z, mad(normal.x, toward.x, normal.y * toward.y));
        const float per_step = 1.0f / (r0.z * (r6.x * (0.5f + saturate(1.0f - faces))));

        // Steps in depth, in normals and in the marks' fourth value across both diagonals.
        const float z01 = mul0(r6.z, 1.0f / (r6.w + d01)), z11 = mul0(r6.z, 1.0f / (r6.w + d11));
        const float z00 = r6.y * mul0(r6.z, 1.0f / (r6.w + d00)), z10 = mul0(r6.z, 1.0f / (r6.w + d10));
        const float sum = mad(r6.y, z01, mad(r6.y, z10, mad(r6.y, z11, z00)));
        const float scale = (16.5f * r6.x) * mul0(sum, 1.0f / z00);
        const float da = saturate(mul0(scale * mad(r6.y, z11, -z00), per_step));
        const float db = saturate(mul0(scale * mad(r6.y, z01, -(r6.y * z10)), per_step));
        const float wa = mad(51.0f, m11.w, -51.0f * m00.w), wb = mad(51.0f, m01.w, -51.0f * m10.w);
        const float2 a = mad(4.0f, wa, mad(3.0f, m11.xy - m00.xy, da));
        const float2 b = mad(4.0f, wb, mad(3.0f, m01.xy - m10.xy, db));
        const float edge = sqrt(mad(b.x, b.x, mad(b.y, b.y, mad(a.x, a.x, a.y * a.y))));

        const float here = QuadReadLaneAt(edge, 0), right = QuadReadLaneAt(edge, 1), below = QuadReadLaneAt(edge, 2);
        const float wide = abs(below - here) + abs(right - here);
        const float ramp = saturate(mul0(edge - (0.5f - wide), 1.0f / ((0.5f + wide) - (0.5f - wide))));
        float strength = r2w * ((ramp * ramp) * mad(ramp, -2.0f, 3.0f));

        // The nearest corner gives its mark where the pixel itself lies behind it.
        const float n0 = max(0.0f, d00), n1 = max(d11, n0), n2 = max(d10, n1);
        uint which = mark;
        [branch]
        if ((0.100000001f < strength) && (depth <= max(d01, n2)))
        {
            strength = r0.y * strength;
            const float2 near_at = (d01 > n2) ? float2(lo.x, hi.y) : ((d10 <= n1) ? ((d11 > n0) ? hi : lo) : float2(hi.x, lo.y));
            which = uint(51.0f * marks.SampleLevel(s0, near_at, 0.0f).z);
        }
        if (which != 0u)
        {
            const float3 c = (which == 1u) ? 0.600000024f * color : row_of(own, 9u + which).xyz;
            color = mad(mad(tint, 1.0f - fade, mad(c, fade, -color)), strength, color);
        }
    }
    return float4(mad(tint - color, 1.0f - fade, color), 1.0f);
}
