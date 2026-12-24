#ifndef LARP_SCREEN_VIEWS_INCLUDED
#define LARP_SCREEN_VIEWS_INCLUDED

// How the ports of the screen passes (fd46520032208bed and the others that include this) reach the views of the title's
// tables, as their translations do (README "Descriptors"): the word of a table's list is read once, `list_word`, and
// says the heap slot of a view. A word with the top bit set is no slot: the bytes lie in the heap view, a raw view of the
// title's memory in place, at sixteen times the rest of the word. A raw view at a slot begins view_shifts bytes before
// the console's view.

#include "view_heap_layout.hlsli"

ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

// `table`: the user-data dword of the table; `b`: the byte offset of the descriptor in it (32 bytes a descriptor).
uint list_word(uint table, uint b) { return table_lists.Load(((table >> 5u) << 2u) + ((b >> 5u) << 2u)); }

bool in_heap(uint e) { return int(e) < 0; }
uint cbv_base(uint e) { return in_heap(e) ? e << 4u : 0u; } // the first byte of a constant view of the title's
uint raw_base(uint e) { return in_heap(e) ? e << 4u : view_shifts.Load(min(e, 2097151u) << 2u); } // ... of a raw one

ByteAddressBuffer raw_view(uint e)
{
    ByteAddressBuffer r = ResourceDescriptorHeap[min(in_heap(e) ? HEAP_VIEW_SLOT : e, NULL_SLOT)];
    return r;
}
Texture2D<float4> tex(uint e) { Texture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }

// The console's operations where HLSL's own differ, as the translation has them.
// v_mul_legacy_f32 where a factor can be infinite or a NaN: 0 times anything is 0.
float mul_leg(float a, float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }
float fract(float a) { float r = frac(a); return r >= 1.0f ? asfloat(0x3f7fffffu) : r; } // never 1

#endif
