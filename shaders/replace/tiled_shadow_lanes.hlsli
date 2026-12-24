#ifndef LARP_TILED_SHADOW_LANES_INCLUDED
#define LARP_TILED_SHADOW_LANES_INCLUDED

// What two tiled shadow programs written from the console's listing share: 804b342cb4b9d1e9
// (CS_ShadowRenderTiledMiscCB) and ab5455fc6abb804f (CS_ShadowRenderTiledCascadesAlpha). The samplers, how a view is
// reached from a word of the tables' lists read once, and the console's operations as the translation does them. What
// the programs do and how their code was made is said in their own files.

#include "tiled_views.hlsli"

// Each program reads each word of the tables' lists it needs once, at its start: `e_<table>_<offset>`. For a view it
// reads as bytes it finds the first byte once as well, `b_<table>_<offset>` (cbv_base for the title's constant views,
// raw_base for the others), and `e_` is then the heap slot (view_slot).
uint view_slot(uint e) { return min(in_heap(e) ? HEAP_VIEW_SLOT : e, NULL_SLOT); }
uint cbv_base(uint e) { return in_heap(e) ? e << 4u : 0u; }
uint raw_base(uint e) { return in_heap(e) ? e << 4u : view_shift(e); }

ByteAddressBuffer buf(uint slot) { ByteAddressBuffer r = ResourceDescriptorHeap[slot]; return r; }
uint typed(uint e, uint i) { Buffer<uint> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r.Load(min(i, MAX_INDEX)); }
RWBuffer<uint> tile_list(uint e) { RWBuffer<uint> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2D<float4> tex(uint e) { Texture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2D<uint4> utex(uint e) { Texture2D<uint4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2DArray<float4> tex_array(uint e) { Texture2DArray<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
RWTexture2D<float4> rwtex(uint e) { RWTexture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
// The texture at the byte offset `x` of the title's own resource heap (32 bytes a descriptor).
Texture2D<float4> heap_tex(uint x) { Texture2D<float4> r = ResourceDescriptorHeap[min(x >> 5u, TITLE_LIMIT)]; return r; }

// The console's operations where HLSL's own differ.
bool is_nan(float x) { return (asuint(x) & 0x7fffffffu) > 0x7f800000u; }
bool lg(float a, float b) { return a < b || a > b; }                                     // v_cmp_lg: false for a NaN
float mul_leg1(float a, float k) { return a == 0.0f ? 0.0f : a * k; }                    // mul_leg by a constant other than 0
float med3(float a, float b, float c) { return max(min(a, b), min(max(a, b), c)); }
uint med3_i(uint a, uint b, uint c) { int x = int(a), y = int(b), z = int(c); return uint(max(min(x, y), min(max(x, y), z))); }
float fract(float a) { float r = frac(a); return r >= 1.0f ? asfloat(0x3f7fffffu) : r; } // never 1
float sin_turns(float x) { return sin((x - round(x)) * 6.28318548f); }                   // v_sin and v_cos count turns
float cos_turns(float x) { return cos((x - round(x)) * 6.28318548f); }
// 1 / a, the host's quotient moved to the nearest float, as the translation does where a rounding to a whole number reads
// the reciprocal soon after (Lower::rcp_rounded; its largest exponent 251). A 0 stays an infinity.
float rcp_rounded(float a)
{
    const uint bits = asuint(a);
    const float quotient = 1.0f / a;
    uint r = asuint(quotient);
    if (((bits >> 23u) & 255u) - 1u > 250u) return quotient;
    const uint m = (bits & 0x7fffffu) | 0x800000u;
    const uint product = m * ((r & 0x7fffffu) | 0x800000u);
    precise float unit = (asfloat(r & 0x7fffffffu) * asfloat(bits & 0x7f800000u)) * asfloat(0x34000000u);
    precise float off = float(int(product)) * unit;
    r -= uint(int(round(off)));
    const int twice = int((m * ((r & 0x7fffffu) | 0x800000u)) << 1u);
    r -= twice > int(m) ? 1u : 0u;
    r += twice < -int(m) ? 1u : 0u;
    return asfloat(r);
}
uint mul_hi(uint a, uint b) { return uint((uint64_t(a) * uint64_t(b)) >> 32u); }

#endif
