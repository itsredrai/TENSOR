// 7de0f9db96ddd295, compute: CS_VecMatMulAlignedOperation_5ccdaacf. A group makes 16 numbers of the product of a
// vector with a matrix in half floats, from 256 numbers of the vector: result[column] = sum of vector[k] *
// matrix[k][column] (half_matrix.hlsli says where they lie).
//
// The console's group is 4 x 64 threads: thread (x, y) takes four columns and four rows, then six steps with a
// barrier each add up the 64 threads of a column: y with y + 32, then with y + 16, 8, 4, 2 and 1. Here a group is one
// wave of 4 x 8 threads. Thread (x, y) takes the console's threads y, y + 8, ... y + 56, whose three first steps it can
// add up alone; the three last ones need one exchange. The numbers added, their order and the rounding to halves at
// each step are the translation's, and so are the results, bit by bit.
//
// All of a thread's reads come before its sums and without a branch around them: the card then waits for memory once.
// A place outside the matrix or the vector is read all the same (nothing or a stranger's number) and thrown away.
//
// Interface: the translation's. User data b0 space0, 8 dwords (4: table 0, 5: Other(260)).

#include "half_matrix.hlsli"

groupshared float4 parts[32];

[numthreads(4, 8, 1)]
void main(uint3 thread : SV_GroupThreadID, uint lane : SV_GroupIndex, uint3 group : SV_GroupID) {
    Sizes s = sizes();                          // .other: the matrix's columns
    uint first = s.block << 8u;
    if (first >= s.length) return;
    uint column = ((group.x + ud[1].y) << 4u) + thread.x * 4u;
    bool on = column < s.other;
    RWBuffer<uint4> mat = halves(0u), vec = halves(2u);

    uint4 number[8], row0[8], row1[8], row2[8], row3[8];
    uint i;
    [unroll] for (i = 0u; i < 8u; i++) {
        uint at = first + (thread.y + i * 8u) * 4u;
        uint from = s.mat + at * s.other + column;
        number[i] = vec[min((s.vec + at) >> 2u, MAX_INDEX)];
        row0[i] = mat[min(from >> 2u, MAX_INDEX)];
        row1[i] = mat[min((from + s.other) >> 2u, MAX_INDEX)];
        row2[i] = mat[min((from + s.other * 2u) >> 2u, MAX_INDEX)];
        row3[i] = mat[min((from + s.other * 3u) >> 2u, MAX_INDEX)];
    }
    float4 sum[8];                              // of the console's thread y + 8 i
    [unroll] for (i = 0u; i < 8u; i++) {
        uint at = first + (thread.y + i * 8u) * 4u;
        bool4 there = uint4(0u, 1u, 2u, 3u) < (s.length > at ? s.length - at : 0u);
        float4 v = select(there & (s.has_vector != 0u), widened(number[i]), 0.0);
        float4 a = there.x ? widened(row0[i]) : 0.0, b = there.y ? widened(row1[i]) : 0.0;
        float4 c = there.z ? widened(row2[i]) : 0.0, d = there.w ? widened(row3[i]) : 0.0;
        sum[i] = rounded(mad(v.x, a, v.y * b) + mad(v.z, c, v.w * d));
    }
    [unroll] for (i = 0u; i < 4u; i++) sum[i] = rounded(sum[i] + sum[i + 4u]);
    [unroll] for (i = 0u; i < 2u; i++) sum[i] = rounded(sum[i] + sum[i + 2u]);
    parts[lane] = rounded(sum[0] + sum[1]);

    GroupMemoryBarrierWithGroupSync();
    if (!on || thread.y != 0u) return;
    [unroll] for (i = 0u; i < 4u; i++) sum[i] = rounded(parts[thread.x + i * 4u] + parts[thread.x + i * 4u + 16u]);
    [unroll] for (i = 0u; i < 2u; i++) sum[i] = rounded(sum[i] + sum[i + 2u]);
    float4 all = rounded(sum[0] + sum[1]);
    RWBuffer<uint4> result = halves(1u);
    uint at = min((s.result + column) >> 2u, MAX_INDEX);
    float4 before = s.block != 0u ? widened(result[at]) : 0.0;
    result[at] = f32tof16(before + all);
}
