// b22a16a178976e1b, compute: CS_TransposeVecMatMulAlignedOperation_81003b08. A group makes 16 numbers of the product
// of a matrix with a vector in half floats, from 256 numbers of the vector: result[row] = sum of matrix[row][k] *
// vector[k] (half_matrix.hlsli says where they lie; the matrix's rows are as long as the vector).
//
// The console runs four waves of 64 a group. A wave makes four rows, one after the other: each lane four products of
// a row, then a sum over the wave's lanes. The translation carries the console's wave through group memory with 20
// barriers and 43 wave operations. Here a group is one wave of 32 threads: two threads a row with 32 of the
// console's lanes each. The vector's numbers are read once a group into group memory.
//
// The sums are the translation's in its order, and so are the results, bit by bit: neighbours, then pairs of pairs
// and so on up to 32 lanes, then the two halves of 32. At every step the other side's part is rounded to a half and
// the own part is not; the own side is the lower one, because lane 0 is whose sum the translation keeps. In the
// rows 4 to 11 of a group it also rounds the products with the numbers y and w before it adds them.
//
// Interface: the translation's. User data b0 space0, 8 dwords (4: table 0, 5: Other(260)).

#include "half_matrix.hlsli"

groupshared float4 numbers[64];

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID) {
    uint lane = WaveGetLaneIndex();
    Sizes s = sizes();                          // .other: the matrix's rows
    uint first = s.block << 8u;
    if (first >= s.length) return;
    RWBuffer<uint4> vec = halves(1u);
    numbers[lane] = of_vector(vec, s, first + lane * 4u);
    numbers[lane + 32u] = of_vector(vec, s, first + lane * 4u + 128u);
    GroupMemoryBarrierWithGroupSync();

    uint turn = lane >> 1u, side = lane & 1u;
    uint row = ((group.x + ud[1].y) << 4u) + turn;
    if (row >= s.other) return;
    RWBuffer<uint4> mat = halves(0u);
    uint begin = first + side * 128u, from = s.mat + row * s.length + begin;
    bool between = turn >= 4u && turn < 12u;
    float4 part;                                // sums of eight lanes
    [unroll] for (uint q = 0u; q < 4u; q++) {
        float t[8];
        [unroll] for (uint i = 0u; i < 8u; i++) {
            uint l = q * 8u + i;
            float4 v = numbers[side * 32u + l];
            float4 m = widened(mat[min((from + l * 4u) >> 2u, MAX_INDEX)]);
            float2 yw = v.yw * m.yw;
            if (between) yw = rounded(yw);
            // Past the vector's end nothing at all, not zero times what lies there: that may be a NaN or an infinity.
            t[i] = begin + l * 4u < s.length ? rounded(mad(v.x, m.x, yw.x) + mad(v.z, m.z, yw.y)) : 0.0;
        }
        part[q] = ((t[0] + t[1]) + rounded(t[2] + t[3])) + rounded((t[4] + t[5]) + rounded(t[6] + t[7]));
    }
    float sum = rounded((part.x + rounded(part.y)) + rounded(part.z + rounded(part.w)));
    sum += WaveReadLaneAt(sum, lane ^ 1u);
    if (side == 0u) {
        RWBuffer<uint4> result = halves(2u);
        uint at = min(s.result + row, MAX_INDEX);
        float before = s.block != 0u ? f16tof32(result[at].x & 65535u) : 0.0;
        result[at] = f32tof16(sum + before).xxxx;
    }
}
