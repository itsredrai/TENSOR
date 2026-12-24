#ifndef LARP_TILED_CASCADES_CHECKERBOARD_INCLUDED
#define LARP_TILED_CASCADES_CHECKERBOARD_INCLUDED

// What the two checkerboard forms of the cascades' shadow program share: be6ce5d849d51127
// (CS_ShadowRenderTiledCascadesCB) and 922e1d0ee1e19a85 (CS_ShadowRenderTiledCascadesAlphaCB). The bindings, how a view
// of the title's tables is reached, and the console's operations as the translation does them. What the programs do and
// how their code was made is said in their own files.

#include "view_heap_layout.hlsli"

// ---------------------------------------------------------------------------------------------------
// Bindings: the translations' interface, which both programs have (README "Bindings").

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // ud[1].x table 0, .y table 1, .w Other(260)

// The lists of host view slots the tables are read through, and the bytes (0, 4, 8, 12) the raw view at each slot
// begins before the console's view.
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

// The immediate samplers, numbered as the translation numbers them. From the console's words:
SamplerState samp_0 : register(s0, space0);           // 00000000 00c00000 18500000: linear, repeated
SamplerState samp_1 : register(s1, space0);           // 00000092 00c00000 14500000: linear, clamped
SamplerState samp_2 : register(s2, space0);           // 00000092 00c00000 14000000: points, clamped
SamplerComparisonState samp_3 : register(s3, space0); // 00003092 00c00000 18500000: compared with a depth, linear
SamplerState samp_4 : register(s4, space0);           // 000001b6 00c00000 14000000: points, the border's colour

// ---------------------------------------------------------------------------------------------------
// Views. A program reads each word of the tables' lists it needs once, at its start: `e_<table>_<offset>`. For a view it
// reads as bytes it finds the first byte once as well, `b_<table>_<offset>` (cbv_base for the title's constant views,
// raw_base for the others), and `e_` is then the heap slot (view_slot).
//
// A word with the top bit set is no slot: the view lies in the heap view (a raw view of the title's memory in place) at
// sixteen times the rest of the word. Any other word is a slot, and a raw view there begins view_shift bytes before the
// console's.
//
// Slots end at the heap's null slot, as in the translation. Its bounds on the byte offsets themselves are left out where
// the listing gives the offset as a number (at most 2044 added to a base: a read past a view's end gives 0 without
// them); where a lane or a constant makes the offset, `at` keeps them.

static const uint MAX_BYTE = 2147483584u;  // the last byte offset the translation reads at
static const uint MAX_INDEX = 134217727u;  // the last element of a typed buffer

uint table_base(uint t) { return t == 0u ? ud[1].x : ud[1].y; }
uint list_word(uint t, uint b) { return table_lists.Load(((table_base(t) >> 5u) << 2u) + ((b >> 5u) << 2u)); }
uint view_shift(uint e) { return view_shifts.Load(min(e, 2097151u) << 2u); }

bool in_heap(uint e) { return int(e) < 0; }
uint view_slot(uint e) { return min(in_heap(e) ? HEAP_VIEW_SLOT : e, NULL_SLOT); }
uint cbv_base(uint e) { return in_heap(e) ? e << 4u : 0u; }
uint raw_base(uint e) { return in_heap(e) ? e << 4u : view_shift(e); }
uint at(uint base, uint off) { return min(max(off, off + base), MAX_BYTE); } // no shift where it would pass 2^32

ByteAddressBuffer buf(uint slot) { ByteAddressBuffer r = ResourceDescriptorHeap[slot]; return r; }
uint typed(uint e, uint i) { Buffer<uint> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r.Load(min(i, MAX_INDEX)); }
RWBuffer<uint> tile_list(uint e) { RWBuffer<uint> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2D<float4> tex(uint e) { Texture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2D<uint4> utex(uint e) { Texture2D<uint4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2DArray<float4> tex_array(uint e) { Texture2DArray<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
RWTexture2D<float4> rwtex(uint e) { RWTexture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
// The texture at the byte offset `x` of the title's own resource heap (32 bytes a descriptor).
Texture2D<float4> heap_tex(uint x) { Texture2D<float4> r = ResourceDescriptorHeap[min(x >> 5u, TITLE_LIMIT)]; return r; }

// ---------------------------------------------------------------------------------------------------
// The console's operations where HLSL's own differ, as the translation has them (larp-shader emit/lower.rs).

bool is_nan(float x) { return (asuint(x) & 0x7fffffffu) > 0x7f800000u; }
bool lg(float a, float b) { return a < b || a > b; }                                     // v_cmp_lg: false for a NaN
// v_mul_legacy_f32 where an operand can be infinite or a NaN: 0 times anything is 0. Elsewhere it is a plain product.
float mul_leg(float a, float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }
float mul_leg1(float a, float k) { return a == 0.0f ? 0.0f : a * k; }                    // by a constant other than 0
float med3(float a, float b, float c) { return max(min(a, b), min(max(a, b), c)); }
uint med3_i(uint a, uint b, uint c) { int x = int(a), y = int(b), z = int(c); return uint(max(min(x, y), min(max(x, y), z))); }
float fract(float a) { float r = frac(a); return r >= 1.0f ? asfloat(0x3f7fffffu) : r; } // never 1
float sin_turns(float x) { return sin((x - round(x)) * 6.28318548f); }                   // v_sin and v_cos count turns
float cos_turns(float x) { return cos((x - round(x)) * 6.28318548f); }
uint mul_hi(uint a, uint b) { return uint((uint64_t(a) * uint64_t(b)) >> 32u); }

// A float as a number that orders as floats do (-0 below +0), for InterlockedMin and InterlockedMax, and back.
uint order_of(float x) { uint u = asuint(x); return (u & 0x80000000u) != 0u ? ~u : u | 0x80000000u; }
float of_order(uint k) { return asfloat((k & 0x80000000u) != 0u ? k & 0x7fffffffu : ~k); }

#endif
