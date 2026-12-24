// CS_Texture2DMipmap4_RG and CS_Texture2DMipmap4_RGBA: four levels of a texture from one dispatch, a group of 8x8
// texels of the finest.
//
// The console program is one 64-lane wave: a lane samples its texel and averages with its neighbours by lane
// swizzles (xor 1, 8, 9, then 2, 16, 18, then lanes 4, 0, 32, 36). The translation passes that wave through group
// memory at every swizzle (17 to 33 barriers) and all 64 lanes store all levels, so a texel of the second level is
// written four times, one of the third 16 times and one of the last 64 times.
// Here the 64 lanes are two host waves of 32. The swizzles by 1 to 18 stay inside a half, so they are wave reads;
// only the last level needs the other half: two averages through group memory, one barrier. A coarse texel is
// stored once, by its last lane (odd column, odd row). The console's lanes add the four values in different
// orders and race for the texel; the last lane's is what the translation leaves, so the levels are the same bits
// (compared on the card at 135x77 to 560x312, four formats a program: equal in 16-bit and 11-bit float and in
// 8-bit; in 32-bit float and 16-bit unorm some texels of the middle levels keep another lane's order, last bits,
// where two runs of the translation differ as well).
// us a dispatch, translation / this: RG 280x156 18.4 / 14.3, 560x312 51 / 33; RGBA 280x156 25 / 16, 560x312 84 / 53
// (half float) and 80 / 41 (11-bit float). CS_Texture2DMipmap3_RGBA (88994c3496045f51) written the same way gained
// 1 to 8 %, its translation has no barrier to lose, so it stays translated.
//
// A program defines VAL (float2 or float4), PICK and OUT (its channels in a sample and in a store), CB (the word of
// the constants in the table: xy the texel's size, z the level to read), M0 to M3 (the words of the levels).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // user data 4: the table
ByteAddressBuffer table_lists : register(t252, space1);
SamplerState linear_clamp : register(s0, space0);

groupshared VAL right_half[2]; // lanes 32 and 36

uint word(uint k) { return table_lists.Load(((ud[1].x >> 5u) << 2u) + (k << 2u)); }

RWTexture2D<float4> level(uint k)
{
    RWTexture2D<float4> r = ResourceDescriptorHeap[min(word(k), NULL_SLOT)];
    return r;
}

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint index : SV_GroupIndex)
{
    uint lane = WaveGetLaneIndex();
    uint half_base = WaveReadLaneFirst(index) & 32u;
    uint at = half_base + lane; // the console's lane
    uint2 texel = group.xy * 8u + uint2(at & 7u, at >> 3u);

    uint e = word(CB);
    bool in_heap = int(e) < 0;
    ByteAddressBuffer constants = ResourceDescriptorHeap[min(in_heap ? HEAP_VIEW_SLOT : e, NULL_SLOT)];
    float3 cb = asfloat(constants.Load3(in_heap ? e << 4u : 0u));
    Texture2D<float4> source = ResourceDescriptorHeap[min(word(0u), NULL_SLOT)];
    float2 uv = float2(cb.x * (0.5f + float(texel.x)), cb.y * (0.5f + float(texel.y)));
    VAL v0 = source.SampleLevel(linear_clamp, uv, cb.z).PICK;

    VAL s1 = ((WaveReadLaneAt(v0, lane ^ 1u) + v0) + WaveReadLaneAt(v0, lane ^ 8u)) + WaveReadLaneAt(v0, lane ^ 9u);
    VAL v1 = 0.25f * s1;
    VAL s2 = ((0.25f * s1 + WaveReadLaneAt(v1, lane ^ 2u)) + WaveReadLaneAt(v1, lane ^ 16u)) + WaveReadLaneAt(v1, lane ^ 18u);
    VAL v2 = 0.25f * s2;

    if (half_base != 0u && (lane & ~4u) == 0u) right_half[lane >> 2u] = v2;
    GroupMemoryBarrierWithGroupSync();

    level(M0)[texel] = v0.OUT;
    if ((texel.x & texel.y & 1u) != 0u) level(M1)[texel >> 1u] = v1.OUT;
    if ((texel.x & texel.y & 3u) == 3u) level(M2)[texel >> 2u] = v2.OUT;
    // Read by the whole wave: inside the branch lane 4 would not be there to be read.
    VAL s3 = ((WaveReadLaneAt(v2, 4u) + WaveReadLaneAt(v2, 0u)) + right_half[0]) + right_half[1];
    if (at == 0u) level(M3)[texel >> 3u] = (0.25f * s3).OUT;
}
