#ifndef LARP_TILED_VIEWS_INCLUDED
#define LARP_TILED_VIEWS_INCLUDED

// How a compute program reaches the views of the title's two tables, and the console's operations where HLSL's own
// differ, as the translation has them (larp-shader emit/lower.rs). For bad01f53f53248e5 and, through
// tiled_shadow_lanes.hlsli, 804b342cb4b9d1e9 and ab5455fc6abb804f.

#include "view_heap_layout.hlsli"

// ---------------------------------------------------------------------------------------------------
// Bindings: a part of the translations' interface (README "Bindings"). Samplers are each program's own.

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // ud[1].x table 0, .y table 1

// The lists of host view slots the tables are read through, and the bytes (0, 4, 8, 12) the raw view at each slot
// begins before the console's view.
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

// ---------------------------------------------------------------------------------------------------
// Views. list_word gives the word the tables' lists hold for the view at byte `b` of table `t`. A word with the top bit
// set is no slot: the view lies in the heap view (a raw view of the title's memory in place) at sixteen times the rest
// of the word. Any other word is a slot, and a raw view there begins view_shift bytes before the console's. Slots end at
// the heap's null slot, as in the translation.

static const uint MAX_BYTE = 2147483584u;  // the last byte offset the translation reads at
static const uint MAX_INDEX = 134217727u;  // the last element of a typed buffer

uint list_word(uint t, uint b) { return table_lists.Load((((t == 0u ? ud[1].x : ud[1].y) >> 5u) << 2u) + ((b >> 5u) << 2u)); }
uint view_shift(uint e) { return view_shifts.Load(min(e, 2097151u) << 2u); }

// A view read as bytes: its slot and the byte its console view begins at.
struct Bytes
{
    uint slot;
    uint base;
};
bool in_heap(uint e) { return int(e) < 0; }
Bytes constants(uint t, uint b) // one of the title's constant views, which have no shift
{
    uint e = list_word(t, b);
    Bytes r;
    r.slot = min(in_heap(e) ? HEAP_VIEW_SLOT : e, NULL_SLOT);
    r.base = in_heap(e) ? e << 4u : 0u;
    return r;
}
Bytes records(uint t, uint b) // any other raw view
{
    uint e = list_word(t, b);
    Bytes r;
    r.slot = min(in_heap(e) ? HEAP_VIEW_SLOT : e, NULL_SLOT);
    r.base = in_heap(e) ? e << 4u : view_shift(e);
    return r;
}
uint at(uint base, uint off) { return min(max(off, off + base), MAX_BYTE); } // no shift where it would pass 2^32
uint word(Bytes v, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load(v.base + off); }
uint2 word2(Bytes v, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load2(v.base + off); }
uint3 word3(Bytes v, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load3(v.base + off); }
uint4 word4(Bytes v, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load4(v.base + off); }
uint word_at(Bytes v, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[v.slot]; return r.Load(at(v.base, off)); }

Texture2D<float4> tex(uint t, uint b) { Texture2D<float4> r = ResourceDescriptorHeap[min(list_word(t, b), NULL_SLOT)]; return r; }
Texture2D<uint4> utex(uint t, uint b) { Texture2D<uint4> r = ResourceDescriptorHeap[min(list_word(t, b), NULL_SLOT)]; return r; }
RWTexture2D<float4> rwtex(uint t, uint b) { RWTexture2D<float4> r = ResourceDescriptorHeap[min(list_word(t, b), NULL_SLOT)]; return r; }

// ---------------------------------------------------------------------------------------------------
// The console's operations.

// v_mul_legacy_f32 where an operand can be infinite or a NaN: 0 times anything is 0. Elsewhere it is a plain product.
precise float mul_leg(precise float a, precise float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }

#endif
