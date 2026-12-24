// 7ddd1b511732d145, compute: CS_WorldSpaceFogVolumeClusters_044ebe89. For each cell of a cube of cells around the
// camera (groups of 4 x 4 x 4 cells) the program finds the fog volumes that touch the cell and writes them as two
// 32-bit masks (volumes 0..31 and 32..63) into two neighbouring slices of a 3D texture (table 1 +0x20).
//
// The console's code goes through every volume in every cell, and for a box it builds the eight corners, three
// axes and the box's reach along each of them anew in every cell, though none of that depends on the cell. Here a
// group is one wave of 32 threads with two cells each (z and z + 2). First each lane takes the volume of its own
// number (then number + 32) and prepares it once for the group: a box's three axes with the half widths, and for
// both kinds of volume whether none of the group's 64 cells can touch it or all of them do; ballots make those
// answers masks. Then each cell runs the console's test on the volumes that are left between the two.
//
// Why the result is the title's: a box's axes and half widths come out of the translation's arithmetic, operation
// by operation, on the same numbers, and so does the test in the cell. The group's tests only decide where every cell
// of the group has the same answer.
//   The middles of a group's cells lie within 1.5 cells of the group's middle on each axis, so along a direction n
// within 1.5 cells times |n.x| + |n.y| + |n.z|. A box is left out only where that range stays outside the half
// width by more than 1/500 of the numbers involved (float rounding is under 1/1000000 of them); with a NaN in it no
// compare holds and the box stays. Before the corners the same is tried with a width no box of these sides passes:
// a corner is at most the sides' lengths, each times its largest factor, from the box's middle.
//   Another volume's cell is a hit where its three unbent coordinates x, y, z have a length under one. The console
// unbends its local place l by l.y = y (1 + b.y z), l.z = z (1 + b.z y), l.x = x (1 + b.w y + b.x z), so in a hit
// |l.x| <= 1 + |b.x| + |b.w|, |l.y| <= 1 + |b.y| and |l.z| <= 1 + |b.z|. The volume is left out where one of them is
// further out by 2 % (l.y by 4 % or more: the root it is unbent by divides rounding errors by b.z, or by 0.0001 where
// b.z is zero; a smaller b.z than that is not judged) for all the cells of the group, the half cell included by
// which the console moves the cell's middle towards the volume. With all three fades negative the console hits
// outside, such a volume stays too.
//   All cells are hits in a box when the same range stays inside the half width by the same margin, on all three axes.
// Of the other volumes only those without a bend are taken whole (there x, y, z are l itself, but for 0.0015 from the
// root): when |l| stays under 0.98 for all cells, the fades are neither so small that their product could vanish nor so
// large that it could be broken, and the volume's middle lies outside the group's cells (the console has no direction
// to it in a cell where the two are closer than the square root of the smallest number).
//   Volumes from 64 on change no mask in the console's code either.
//
// Interface: the translation's. User data b0 space0, 8 dwords (4: table 0, 5: table 1).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

static const uint MAX_BYTE = 2147483584u;

groupshared float4 box_axis[192];          // three a volume: the axis and the box's half width along it
groupshared float3 box_middle[64];

float mul_legacy(float a, float b) { return a == 0.0 || b == 0.0 ? 0.0 : a * b; }
float3 mul_legacy(float3 a, float b) { return float3(mul_legacy(a.x, b), mul_legacy(a.y, b), mul_legacy(a.z, b)); }
float3 unit(float3 v) { return mul_legacy(v, rsqrt(mad(v.z, v.z, mad(v.x, v.x, v.y * v.y)))); }
float along(float3 v, float3 n) { return mad(n.z, v.z, mad(n.x, v.x, n.y * v.y)); }
float most(float3 v) { return max(abs(v.x), max(abs(v.y), abs(v.z))); }
float parts(float3 v) { return abs(v.x) + abs(v.y) + abs(v.z); }

struct Span { float low, high; };
Span reach(float3 k[8], float3 n) {
    float d[8];
    [unroll] for (uint i = 0u; i < 8u; i++) d[i] = along(k[i], n);
    Span s;
    s.high = max(max(max(d[0], d[1]), max(d[3], d[2])), max(max(d[6], d[4]), max(d[5], d[7])));
    s.low = min(min(min(d[0], d[1]), min(d[3], d[2])), min(min(d[6], d[4]), min(d[5], d[7])));
    return s;
}

[WaveSize(32)]
[numthreads(4, 4, 2)]
void main(uint3 thread : SV_GroupThreadID, uint3 group : SV_GroupID) {
    uint cb_word = table_lists.Load(((ud[1].x >> 5u) << 2u) + 400u);
    uint cb_start = int(cb_word) < 0 ? cb_word << 4u : 0u;
    ByteAddressBuffer cb = ResourceDescriptorHeap[min(int(cb_word) < 0 ? HEAP_VIEW_SLOT : cb_word, NULL_SLOT)];
    uint table1 = (ud[1].y >> 5u) << 2u;
    RWTexture3D<float4> masks = ResourceDescriptorHeap[min(table_lists.Load(table1 + 4u), NULL_SLOT)];

    float3 grid = asfloat(cb.Load3(cb_start + 23072u));     // cells a side, the cube's side, how many volumes
    uint count = min(uint(grid.z), 64u);
    uint2 hits[2] = { uint2(0u, 0u), uint2(0u, 0u) };       // by cell: the two masks
    if (count != 0u) {
        float r = 1.0 / grid.x;
        float cell_side = mul_legacy(grid.y, r);
        float half_cell = cell_side * 0.5;

        // The volumes this group has to look at.
        float3 mid = grid.y * mad(float3(group * 4u) + 2.0, r, -0.5);
        float spread = abs(cell_side) * 1.5;
        uint2 boxes_near = 0u, others_near = 0u, over_all = 0u;
        [unroll] for (uint half_ = 0u; half_ < 2u; half_++) {
            if (half_ * 32u >= count) break;
            uint lane = half_ * 32u + WaveGetLaneIndex();
            bool box_stays = false, other_stays = false, all_hit = false;
            if (lane < count) {
                uint row = cb_start + ((lane * 9u + 1443u) << 4u);
                float3 middle = asfloat(cb.Load3(min(row, MAX_BYTE)));
                bool box = (cb.Load(min(row + 28u, MAX_BYTE)) & 4u) != 0u;
                float3 off = mid - middle;
                float size = max(most(mid), most(middle)) + abs(cell_side);
                if (box) {
                    uint word = table_lists.Load(table1);
                    ByteAddressBuffer boxes = ResourceDescriptorHeap[min(int(word) < 0 ? HEAP_VIEW_SLOT : word, NULL_SLOT)];
                    uint start = int(word) < 0 ? word << 4u : view_shifts.Load(min(word, 2097151u) << 2u);
                    uint at = min(max(lane * 136u, lane * 136u + start), MAX_BYTE);
                    float3 n[3];
                    n[0] = unit(asfloat(boxes.Load3(at + 16u)));
                    n[1] = unit(asfloat(boxes.Load3(at + 32u)));
                    n[2] = unit(float3(mad(n[1].z, n[0].y, -(n[0].z * n[1].y)), mad(n[1].x, n[0].z, -(n[0].x * n[1].z)), mad(n[1].y, n[0].x, -(n[0].y * n[1].x))));
                    float4 a = asfloat(boxes.Load4(at + 48u)), b = asfloat(boxes.Load4(at + 64u)), c = asfloat(boxes.Load4(at + 80u)), shape = asfloat(boxes.Load4(at + 96u));
                    float radius = length(a.xyz) * (1.0 + abs(shape.x) + abs(shape.w)) + length(b.xyz) * (1.0 + abs(shape.y)) + length(c.xyz) * (1.0 + abs(shape.z));
                    float3 from = 0.0, to = 0.0, room = 0.0;
                    [unroll] for (uint i = 0u; i < 3u; i++) {
                        float p = parts(n[i]);
                        from[i] = abs(along(off, n[i])) - spread * p;
                        to[i] = abs(along(off, n[i])) + spread * p;
                        room[i] = 0.002 * size * p;
                    }
                    if (!any(from > abs(half_cell) + 1.01 * radius + room)) {
                        float3 origin = asfloat(boxes.Load3(at));
                        float3 move = float3(a.w, b.w, c.w);
                        float b1 = shape.y + 1.0, c0 = 1.0 - shape.z, c1 = shape.z + 1.0, a1 = shape.x + 1.0;
                        float a11 = shape.w + a1, a10 = a1 - shape.w;
                        float b0 = 1.0 - shape.y, a0 = 1.0 - shape.x;
                        float a01 = shape.w + a0, a00 = a0 - shape.w;
                        float3 k[8];
                        k[0] = move + mad(c.xyz, c0, mad(a10, a.xyz, -(b.xyz * b1))) - origin;
                        k[1] = move + mad(c.xyz, c1, mad(b.xyz, b1, a.xyz * a11)) - origin;
                        k[2] = move + mad(c.xyz, c0, mad(-b1, b.xyz, -(a.xyz * a10))) - origin;
                        k[3] = move + mad(c.xyz, c1, mad(b1, b.xyz, -(a.xyz * a11))) - origin;
                        k[4] = move + mad(-c1, c.xyz, mad(b.xyz, b0, a.xyz * a01)) - origin;
                        k[5] = move + mad(-c1, c.xyz, mad(b0, b.xyz, -(a.xyz * a01))) - origin;
                        k[6] = move + mad(-c0, c.xyz, mad(a00, a.xyz, -(b.xyz * b0))) - origin;
                        k[7] = move + mad(-c0, c.xyz, mad(-b0, b.xyz, -(a.xyz * a00))) - origin;
                        // `precise` for all that leads to it, the axes too: with the compiler free to regroup the steps, cells
                        // that only just touch a box fell to the other side than in the translation.
                        precise float3 wide;
                        [unroll] for (uint j = 0u; j < 3u; j++) {
                            Span s = reach(k, n[j]);
                            wide[j] = (j == 0u ? (cell_side + s.high) - s.low : (cell_side - s.low) + s.high) * 0.5;
                            box_axis[lane * 3u + j] = float4(n[j], wide[j]);
                        }
                        box_middle[lane] = middle;
                        all_hit = all(to + room < wide - 0.002 * abs(wide));
                        box_stays = !all_hit && !any(from > wide + 0.002 * abs(wide) + room);
                    }
                } else {
                    float4 a = asfloat(cb.Load4(min(row + 80u, MAX_BYTE))), b = asfloat(cb.Load4(min(row + 96u, MAX_BYTE))), c = asfloat(cb.Load4(min(row + 112u, MAX_BYTE)));
                    float4 bend = asfloat(cb.Load4(min(row + 128u, MAX_BYTE)));
                    other_stays = true;
                    float3 l = a.xyz * off.x + b.xyz * off.y + c.xyz * off.z;
                    float3 scale = abs(a.xyz) + abs(b.xyz) + abs(c.xyz);
                    if (all(bend == 0.0) && all(float3(a.w, b.w, c.w) > 0.001) && all(float3(a.w, b.w, c.w) < 1e30) && most(off) > 1.1 * spread)
                        all_hit = length(abs(l) + scale * (spread + abs(half_cell) + 0.002 * size)) < 0.98;
                    if (all_hit) other_stays = false;
                    else if ((bend.z == 0.0 || abs(bend.z) >= 0.0001) && max(a.w, max(b.w, c.w)) >= 0.0) {
                        float3 out_at = 1.02 + 1.02 * float3(abs(bend.x) + abs(bend.w), abs(bend.y), abs(bend.z));
                        out_at.y += 0.02 * (1.0 + abs(bend.y) + abs(bend.z)) * (1.0 + abs(bend.y) + abs(bend.z));
                        other_stays = !(most(l) < 100000.0 && any(abs(l) - scale * (spread + abs(half_cell)) > out_at + 0.002 * scale * size));
                    }
                }
            }
            boxes_near[half_] = WaveActiveBallot(box_stays).x;
            others_near[half_] = WaveActiveBallot(other_stays).x;
            over_all[half_] = WaveActiveBallot(all_hit).x;
        }
        if ((boxes_near.x | boxes_near.y) != 0u) GroupMemoryBarrierWithGroupSync();

        // The console's tests, each volume in both cells.
        float3 at[2];
        uint n;
        [unroll] for (n = 0u; n < 2u; n++) {
            at[n] = grid.y * mad(0.5 + float3(group * 4u + thread + uint3(0u, 0u, n * 2u)), r, -0.5);
            hits[n] = over_all;
        }
        [unroll] for (uint w = 0u; w < 2u; w++) {
            uint left = boxes_near[w];
            while (left != 0u) {
                uint bit = firstbitlow(left);
                left &= left - 1u;
                uint i = w * 32u + bit;
                float3 middle = box_middle[i];
                float4 axis = box_axis[i * 3u];
                bool2 in_ = bool2(abs(along(at[0] - middle, axis.xyz)) <= axis.w, abs(along(at[1] - middle, axis.xyz)) <= axis.w);
                if (any(in_)) {
                    axis = box_axis[i * 3u + 1u];
                    in_ = in_ & bool2(abs(along(at[0] - middle, axis.xyz)) <= axis.w, abs(along(at[1] - middle, axis.xyz)) <= axis.w);
                    axis = box_axis[i * 3u + 2u];
                    in_ = in_ & bool2(abs(along(at[0] - middle, axis.xyz)) <= axis.w, abs(along(at[1] - middle, axis.xyz)) <= axis.w);
                    [unroll] for (n = 0u; n < 2u; n++) if (in_[n]) hits[n][w] |= 1u << bit;
                }
            }
            left = others_near[w];
            while (left != 0u) {
                uint bit = firstbitlow(left);
                left &= left - 1u;
                uint row = cb_start + (((w * 32u + bit) * 9u + 1443u) << 4u);
                float3 middle = asfloat(cb.Load3(min(row, MAX_BYTE)));
                float4 a = asfloat(cb.Load4(min(row + 80u, MAX_BYTE))), b = asfloat(cb.Load4(min(row + 96u, MAX_BYTE))), c = asfloat(cb.Load4(min(row + 112u, MAX_BYTE)));
                float4 bend = asfloat(cb.Load4(min(row + 128u, MAX_BYTE)));
                float k = bend.z < 0.0 || bend.z > 0.0 ? bend.z : asfloat(0x38d1b717u);
                float halved = 1.0 / (k + k);
                [unroll] for (n = 0u; n < 2u; n++) {
                    float3 to = middle - at[n];
                    float square = mad(to.z, to.z, mad(to.x, to.x, to.y * to.y));
                    float3 q = mad(mul_legacy(to, rsqrt(square)), min(half_cell, sqrt(square)), at[n]) - middle;
                    float3 l = mad(c.xyz, q.z, mad(b.xyz, q.y, a.xyz * q.x));
                    float p = mad(-bend.z, l.y, mad(bend.y, l.z, 1.0));
                    float y = mul_legacy(sqrt(mad(4.0 * l.y, k, p * p)) - p, halved);
                    float z = mul_legacy(l.z, 1.0 / mad(y, bend.z, 1.0));
                    float x = mul_legacy(l.x, 1.0 / mad(bend.x, z, mad(y, bend.w, 1.0)));
                    float far = sqrt(mad(x, x, mad(z, z, y * y)));
                    float inside = saturate(mad(b.w, -far, b.w)) * saturate(mad(a.w, -far, a.w)) * saturate(mad(c.w, -far, c.w));
                    if (0.0 < inside) hits[n][w] |= 1u << bit;
                }
            }
        }
    }
    [unroll] for (uint c = 0u; c < 2u; c++) {
        uint3 cell = group * 4u + thread + uint3(0u, 0u, c * 2u);
        masks[uint3(cell.xy, cell.z << 1u)] = asfloat(hits[c].x).xxxx;
        masks[uint3(cell.xy, (cell.z << 1u) | 1u)] = asfloat(hits[c].y).xxxx;
    }
}
