// ddff4833d895caf0, compute: CS_InverseFFT_X. One group is one row (group y) of a 256 x 256 field of waves: the
// spectrum turned to the time, its three signals transformed along x, two targets written. As the translation, but by
// 32 threads of 8 points and three passes in the group's memory instead of 256 threads and eight.
#include "fft256.hlsli"
[numthreads(32, 1, 1)]
void main(uint3 gid : SV_GroupID, uint t : SV_GroupIndex)
{
    const uint table = (ud[1].x >> 5u) << 2u; const uint4 e = t_tables.Load4(table);   // spectrum, two targets, constants
    const bool hi = (e.w >> 31u) != 0u; const uint base = hi ? e.w << 4u : 0u;
    ByteAddressBuffer cb = ResourceDescriptorHeap[min(hi ? HEAP_VIEW_SLOT : e.w, NULL_VIEW_SLOT)];
    const uint2 c0 = cb.Load2(base); const float3 c1 = asfloat(cb.Load3(base + 16u)), c2 = asfloat(cb.Load3(base + 32u)), c3 = asfloat(cb.Load3(base + 48u));
    const uint part = c0.y; const float step = part == 2u ? c1.z : part == 1u ? c1.y : c1.x, high = part == 2u ? c2.z : part == 1u ? c2.y : c2.x, chop = part == 2u ? c3.z : part == 1u ? c3.y : c3.x;
    const float time = 0.001f * asfloat(c0.x);
    Texture2D<float4> spectrum = ResourceDescriptorHeap[min(e.x, NULL_VIEW_SLOT)];
    const uint x0 = (gid.x << 8u) + t, y = gid.y; const float ky = step * ((float)y - 128.0f);
    Z v[8];
    [unroll] for (uint q = 0; q < 8; q++)
    {
        const uint x = x0 + 32 * q; const float2 a = spectrum.Load(int3(x, y, 0)).xy, b = spectrum.Load(int3(256u - x, 256u - y, 0)).xy;
        const float kx = step * ((float)x - 128.0f), k = max(1e-6f, sqrt(mad(kx, kx, ky * ky)));
        const float turns = time * sqrt(9.81f * k) * 0.159154937f; float s, c; sincos((turns - round(turns)) * TAU, s, c);
        const float re = mad(b.x + a.x, c, mad(-b.y, s, -(a.y * s))) * high, im = mad(-b.x, s, mad(-b.y, c, mad(a.y, c, a.x * s))) * high;
        const float i = 1.0f / k, p = -chop * im * i, r = chop * re * i;
        v[q].re = float3(p * kx, p * ky, re); v[q].im = float3(r * kx, r * ky, im);
    }
    transform(t, v);
    RWTexture2D<float4> shifts = ResourceDescriptorHeap[min(e.y, NULL_VIEW_SLOT)], height = ResourceDescriptorHeap[min(e.z, NULL_VIEW_SLOT)];
    [unroll] for (uint o = 0; o < 8; o++)
    {
        const uint2 at = uint2(x0 + 32 * o, y);
        shifts[at] = float4(v[o].re.xy, v[o].im.xy); height[at] = float4(v[o].re.z, v[o].im.z, v[o].re.zz);
    }
}
