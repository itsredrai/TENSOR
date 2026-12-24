// TENSOR: the constants of a table's constant view as rows of a constant buffer.
//
// A list's dword says where a constant view's bytes lie (`larp_shader::emit::SLOT_TABLES`), and a raw view reads
// them. In a pixel program that is the dearest way there is on a GeForce: each dword goes through the texture
// units, for every pixel, though all of them read the same. A constant buffer's row costs a fifth. So the layer
// shows the heap view once more as constant buffers, 64 KB each, one every 32 KB (`larp_shader::emit::WINDOWS`), and
// puts one beside each raw view it makes for constants elsewhere.
//
// Before it: ByteAddressBuffer t_tables (t252, space1), t_shifts (t253, space1).
#ifndef LARP_CONSTANT_ROWS_INCLUDED
#define LARP_CONSTANT_ROWS_INCLUDED

#ifndef LARP_VIEW_HEAP_SIZE
#define LARP_VIEW_HEAP_SIZE 1000000u
#endif
// The windows' slots end at the heap's last one, which is null; the last of them is a null constant buffer.
static const uint WINDOWS_AT = LARP_VIEW_HEAP_SIZE - 1u - (1u << 13u);
static const uint WINDOW_NULL = LARP_VIEW_HEAP_SIZE - 2u;
// What the table of view shifts holds for a slot with a constant view's twin (`larp_shader::emit::TWIN_MARK`).
static const uint TWIN_MARK = 0xc0b75107u;

struct Rows
{
    float4 r[4096];
};

// One to four dwords at byte `off` of the constants of `b` that begin at row `base` (`open_rows`), as floats. `off`
// is a number in the code, below 32 KB: what a window is sure to hold past any place in it.
#define ROW1(b, base, off) (b.r[(base) + ((off) >> 4u)][((off) >> 2u) & 3u])
#define ROW2(b, base, off) float2(ROW1(b, base, off), ROW1(b, base, (off) + 4u))
#define ROW3(b, base, off) float3(ROW1(b, base, off), ROW1(b, base, (off) + 4u), ROW1(b, base, (off) + 8u))
#define ROW4(b, base, off) float4(ROW1(b, base, off), ROW1(b, base, (off) + 4u), ROW1(b, base, (off) + 8u), ROW1(b, base, (off) + 12u))

// The constants the entry at byte `byte_off` of the table at `table_base` names, and the row they begin at.
ConstantBuffer<Rows> open_rows(uint table_base, uint byte_off, out uint row)
{
    uint w = t_tables.Load(((table_base + byte_off) >> 5u) << 2u);
    bool in_heap = (w >> 31u) != 0u;
    uint apart = t_shifts.Load(min(w + 1u, 2097151u) << 2u) == TWIN_MARK ? w + 1u : WINDOW_NULL;
    row = in_heap ? (w & 2047u) : 0u;
    ConstantBuffer<Rows> b = ResourceDescriptorHeap[in_heap ? WINDOWS_AT + ((w & 0x0fffffffu) >> 11u) : apart];
    return b;
}

#endif
