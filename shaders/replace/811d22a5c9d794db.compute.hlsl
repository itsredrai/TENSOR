// 811d22a5c9d794db, compute: CS_InverseFFT_Y. One group is one column (group x) of the field that CS_InverseFFT_X left:
// its three signals transformed along y, the real parts with the sign (-1)^(x + y) written to two targets. As the
// translation, by 32 threads of 8 points and three passes instead of 256 threads and eight.
#include "fft256.hlsli"
[numthreads(1, 32, 1)]
void main(uint3 gid : SV_GroupID, uint t : SV_GroupIndex)
{
    const uint table = (ud[1].x >> 5u) << 2u; const uint4 e = t_tables.Load4(table);   // height, shifts, their targets
    Texture2D<float4> height = ResourceDescriptorHeap[min(e.x, NULL_VIEW_SLOT)], shifts = ResourceDescriptorHeap[min(e.y, NULL_VIEW_SLOT)];
    const uint x = gid.x, y0 = (gid.y << 8u) + t;
    Z v[8];
    [unroll] for (uint q = 0; q < 8; q++)
    {
        const int3 at = int3(x, y0 + 32 * q, 0); const float4 a = shifts.Load(at); const float2 h = height.Load(at).xy;
        v[q].re = float3(a.xy, h.x); v[q].im = float3(a.zw, h.y);
    }
    transform(t, v);
    RWTexture2D<float4> to_height = ResourceDescriptorHeap[min(e.z, NULL_VIEW_SLOT)], to_shifts = ResourceDescriptorHeap[min(e.w, NULL_VIEW_SLOT)];
    const float sign = ((x + y0) & 1u) == 0u ? 1.0f : -1.0f;                            // (32 o is even)
    [unroll] for (uint o = 0; o < 8; o++)
    {
        const uint2 at = uint2(x, y0 + 32 * o); const float3 r = v[o].re * sign;
        to_shifts[at] = r.xyxx; to_height[at] = r.zzzz;
    }
}
