// 5c6224a6bc3a4066, compute: CS_AlphaTransmissionDepthTileGenerationMip1_5ad8129c. A group writes the largest of the
// 16 x 16 texels of its tile into all four channels of one texel.
//
// The console takes the largest value of each of its four waves, and then of the four. The translation needs group
// memory and nine barriers for these two steps. Here a group is one full wave of 32 threads of 4 x 2 texels each.
//
// Interface: the translation's (a part of it). User data b0 space0, 8 dwords (5: table 1).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
ByteAddressBuffer table_lists : register(t252, space1);

uint slot(uint i) { return min(table_lists.Load(((ud[1].y >> 5u) << 2u) + (i << 2u)), NULL_SLOT); }

[WaveSize(32)]
[numthreads(4, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID) {
    Texture2D<float4> depth = ResourceDescriptorHeap[slot(0u)];
    uint2 at = group.xy * 16u + thread.xy * uint2(4u, 2u);
    float2 a = max(float2(depth.Load(int3(at, 0)).x, depth.Load(int3(at + uint2(1u, 0u), 0)).x),
                   float2(depth.Load(int3(at + uint2(2u, 0u), 0)).x, depth.Load(int3(at + uint2(3u, 0u), 0)).x));
    float2 b = max(float2(depth.Load(int3(at + uint2(0u, 1u), 0)).x, depth.Load(int3(at + uint2(1u, 1u), 0)).x),
                   float2(depth.Load(int3(at + uint2(2u, 1u), 0)).x, depth.Load(int3(at + uint2(3u, 1u), 0)).x));
    float2 c = max(a, b);
    float farthest = WaveActiveMax(max(c.x, c.y));
    if (WaveIsFirstLane()) {
        RWTexture2D<float4> tiles = ResourceDescriptorHeap[slot(1u)];
        tiles[group.xy] = farthest.xxxx;
    }
}
