// TENSOR: a pixel program's constants, for one whose root signature has no table of view shifts (t253): its translation
// takes a raw view as it is, and `constant_rows.hlsli` needs that table for what is not in the heap.
//
// Constants in the heap are read as rows of the windows over it (`constant_rows.hlsli` says why: a raw view of them costs
// a pixel program several times as much), all others through their raw view, as the translation does.
#ifndef LARP_OWN_ROWS_INCLUDED
#define LARP_OWN_ROWS_INCLUDED

#include "view_heap_layout.hlsli"

// The windows' first slot, as in `constant_rows.hlsli`.
static const uint WINDOWS_AT = NULL_SLOT - (1u << 13u);

struct Rows
{
    float4 r[4096];
};

struct Own
{
    bool in_heap;
    uint row;
    uint slot;
};

// The constants that `word` of a list names.
Own own_of(uint word)
{
    Own o;
    o.in_heap = (word >> 31u) != 0u;
    o.row = word & 2047u;
    o.slot = o.in_heap ? WINDOWS_AT + ((word & 0x0fffffffu) >> 11u) : min(word, NULL_SLOT);
    return o;
}

// Their row `n`, below 2048.
float4 row_of(Own o, uint n)
{
    float4 v;
    [branch]
    if (o.in_heap)
    {
        ConstantBuffer<Rows> b = ResourceDescriptorHeap[o.slot];
        v = b.r[o.row + n];
    }
    else
    {
        ByteAddressBuffer b = ResourceDescriptorHeap[o.slot];
        v = asfloat(b.Load4(n << 4u));
    }
    return v;
}

#endif
