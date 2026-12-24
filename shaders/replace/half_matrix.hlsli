#ifndef LARP_HALF_MATRIX_INCLUDED
#define LARP_HALF_MATRIX_INCLUDED

// What the title's products of a vector and a matrix in half floats share: 7de0f9db96ddd295
// (CS_VecMatMulAlignedOperation) and b22a16a178976e1b (CS_TransposeVecMatMulAlignedOperation). The bindings, the
// constants, the buffers and the rounding.
//
// Matrix, vector and result are typed buffers of four halves an element. They are read and written here as the
// translation does it, as unsigned integers of 16 bits: the layer must show these programs the views in the unsigned
// format of the same layout (HALVES in crates/larp-gpu/src/shader_replace.rs names them; without it the numbers read
// are not the halves). A place in a buffer is counted in halves and must be a multiple of four. The constants, 32 bytes:
//   0 result, 1 vector, 2 matrix: where they begin in their buffers, in units of eight halves
//   4 whether there is a vector (zeros where not), 5 the vector's length, 6 the other side of the matrix,
//   7 which block of 256 of the vector's numbers this dispatch adds (from the second on to what the result holds)

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };  // ud[1].x table 0, .y Other(260)
ByteAddressBuffer table_lists : register(t252, space1);

static const uint MAX_INDEX = 134217727u;

uint list_word(uint i) { return table_lists.Load(((ud[1].x >> 5u) << 2u) + (i << 2u)); }

static uint nothing = 0u;     // zero (set by `sizes`), see `rounded`

struct Sizes { uint result, vec, mat, has_vector, length, other, block; };
Sizes sizes() {
    uint e = list_word(3u);
    uint base = int(e) < 0 ? e << 4u : 0u;
    ByteAddressBuffer cb = ResourceDescriptorHeap[min(int(e) < 0 ? HEAP_VIEW_SLOT : e, NULL_SLOT)];
    uint4 a = cb.Load4(base), b = cb.Load4(base + 16u);
    Sizes s;
    s.result = a.x << 3u; s.vec = a.y << 3u; s.mat = a.z << 3u;
    nothing = b.w >> 24u;
    s.has_vector = b.x; s.length = b.y; s.other = b.z; s.block = b.w;
    return s;
}
RWBuffer<uint4> halves(uint i) { RWBuffer<uint4> r = ResourceDescriptorHeap[min(list_word(i), NULL_SLOT)]; return r; }

float4 widened(uint4 h) { return f16tof32(h & 65535u); }

// To a half and back. The `nothing` between the two is a zero that the driver's compiler cannot know: without it the
// compiler takes the pair out as one that changes nothing, and the sums differ from the title's in their last bits.
float4 rounded(float4 x) { return f16tof32(f32tof16(x) | nothing); }
float2 rounded(float2 x) { return f16tof32(f32tof16(x) | nothing); }
float rounded(float x) { return f16tof32(f32tof16(x) | nothing); }

// Four numbers of the vector from `at` on: zeros past its end.
float4 of_vector(RWBuffer<uint4> v, Sizes s, uint at) {
    if (s.has_vector == 0u || at >= s.length) return 0.0;
    float4 x = widened(v[min((s.vec + at) >> 2u, MAX_INDEX)]);
    uint n = s.length - at;
    return float4(x.x, n > 1u ? x.y : 0.0, n > 2u ? x.z : 0.0, n > 3u ? x.w : 0.0);
}

#endif
