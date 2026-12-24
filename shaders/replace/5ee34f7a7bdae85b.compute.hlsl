// 5ee34f7a7bdae85b, compute: CS_GenerateBoundaryIndirectionPerCell_e22cb830. For each cell of a grid (groups of
// 4 x 4 x 4 cells) the program finds the boxes that hold the cell's middle: of `count` records (user data 6) of
// 100 bytes (table 1 +0x20) the first four, in order; it packs their numbers plus one into the four bytes of the
// cell's word (table 1 +0x40).
//
// The console's code tests every record for every cell, with each record read once a wave by scalar loads. The
// translation reads its 25 dwords in every lane for every record. Here a group first finds which records can hold
// any of its 64 cells, each thread testing its own (record = thread, thread + 64, ...), and then each cell runs
// the console's test on those records only, in the same order.
//
// Why the result is the title's: the first test only leaves out records that no cell of the group can be in. A
// cell is in a record when its middle, taken into the record's axes, lies between the record's two corners (the
// console's floor((l - low) * dims / size) is in 0 .. dims - 1 only there). The middles of a group's cells lie
// within 1.5 cells of the group's middle on each axis, so along a record's axis within 1.5 cells times the sum of
// that axis's three absolute parts. A record is left out only where that range ends before the box begins or
// begins after it ends, by more than 1/1000 of the numbers involved (float rounding is under 1/1000000 of them);
// with a NaN or an infinity in it no compare holds and it stays. For a record left out the console's test fails,
// and a failed test changes nothing but the record counter. The test of the records that stay is the
// translation's arithmetic, operation by operation (mad where it has mad, the exact reciprocal it builds).
//
// Interface: the translation's. User data b0 space0, 8 dwords (4: table 0, 5: table 1, 6: the count).

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

static const uint NULL_SLOT = 999999u;
static const uint HEAP_VIEW_SLOT = 606783u;
static const uint MAX_BYTE = 2147483584u;
static const uint HELD = 2048u;            // records the group's list has bits for; past them each cell tests all

groupshared uint may_hold[HELD / 32u];

uint list_word(uint b) { return table_lists.Load((((ud[1].y >> 5u) + (b >> 5u)) << 2u)); }
uint slot_of(uint word) { return min(int(word) < 0 ? HEAP_VIEW_SLOT : word, NULL_SLOT); }
uint start_of(uint word) { return int(word) < 0 ? word << 4u : view_shifts.Load(min(word, 2097151u) << 2u); }
uint bounded(uint at, uint start) { return min(max(at, at + start), MAX_BYTE); }

// The console's v_rcp_f32 as the translation builds it: 1 / x, then the last bit put right in integers.
float rcp_exact(float x) {
    uint xb = asuint(x);
    float r = 1.0 / x;
    uint rb = asuint(r);
    uint xm = (xb & 8388607u) | 8388608u;
    uint rm = (rb & 8388607u) | 8388608u;
    float scale = asfloat(rb & 2147483647u) * asfloat(xb & 2139095040u) * asfloat(0x34000000u);
    int off = int(round(float(int(xm * rm)) * scale));
    uint r1 = rb - uint(off);
    int twice = int((xm * ((r1 & 8388607u) | 8388608u)) << 1u);
    r1 = r1 - (twice > int(xm) ? 1u : 0u) + (twice < -int(xm) ? 1u : 0u);
    return ((xb >> 23u) & 255u) - 1u <= 250u ? asfloat(r1) : r;
}
float mul_legacy(float a, float b) { return a == 0.0 || b == 0.0 ? 0.0 : a * b; }

[numthreads(4, 4, 4)]
void main(uint3 cell : SV_DispatchThreadID, uint3 group : SV_GroupID, uint lane : SV_GroupIndex) {
    uint grid_word = list_word(0u), box_word = list_word(32u), out_word = list_word(64u);
    ByteAddressBuffer grid = ResourceDescriptorHeap[slot_of(grid_word)];
    uint grid_start = start_of(grid_word);
    uint2 across = grid.Load2(144u + grid_start);
    uint index = (cell.z * across.y + cell.y) * across.x + cell.x;
    RWByteAddressBuffer cells = ResourceDescriptorHeap[min(out_word, NULL_SLOT)];
    uint out_at = bounded(index << 2u, start_of(out_word));

    uint count = ud[1].z;
    if (count == 0u) { cells.Store(out_at, 0u); return; }

    float3 origin = asfloat(grid.Load3(120u + grid_start));
    float side = asfloat(grid.Load(168u + grid_start));
    ByteAddressBuffer boxes = ResourceDescriptorHeap[slot_of(box_word)];
    uint box_start = start_of(box_word);

    // Which records can hold a cell of this group.
    may_hold[lane] = 0u;
    GroupMemoryBarrierWithGroupSync();
    uint listed = min(count, HELD);
    float3 mid = mad(side, float3(group * 4u) + 2.0, origin);
    float half_side = abs(side) * 1.5;
    for (uint t = lane; t < listed; t += 64u) {
        uint at = bounded(t * 100u, box_start);
        float4 r0 = asfloat(boxes.Load4(at)), r1 = asfloat(boxes.Load4(at + 16u)), r2 = asfloat(boxes.Load4(at + 32u));
        float3 low = asfloat(boxes.Load3(at + 48u)), high = asfloat(boxes.Load3(at + 60u));
        float3 v = mid - float3(r0.w, r1.w, r2.w);
        float3 l = r0.xyz * v.x + r1.xyz * v.y + r2.xyz * v.z;
        float3 size = abs(r0.xyz * v.x) + abs(r1.xyz * v.y) + abs(r2.xyz * v.z);
        float3 room = half_side * (abs(r0.xyz) + abs(r1.xyz) + abs(r2.xyz));
        float3 err = 0.001 * (size + room + abs(low) + abs(high) + (abs(r0.xyz) + abs(r1.xyz) + abs(r2.xyz)) * (max(abs(mid.x), max(abs(mid.y), abs(mid.z))) + max(abs(r0.w), max(abs(r1.w), abs(r2.w)))));
        bool out_of = any(l + room + err < min(low, high)) || any(l - room - err > max(low, high));
        if (!out_of) InterlockedOr(may_hold[t >> 5u], 1u << (t & 31u));
    }
    GroupMemoryBarrierWithGroupSync();

    float3 where = float3(mad(side, float(cell.x) + 0.5, origin.x), mad(side, float(cell.y) + 0.5, origin.y), mad(side, float(cell.z) + 0.5, origin.z));
    uint found = 0u, packed = 0u;
    // The translation's guard: a loop of 4096 turns that has not ended leaves the cell as it was.
    uint last = min(count, 4096u);
    for (uint w = 0u; w * 32u < last && found < 4u; w++) {
        uint bits = w < HELD / 32u ? may_hold[w] : 0xffffffffu;
        while (bits != 0u && found < 4u) {
            uint i = w * 32u + firstbitlow(bits);
            bits &= bits - 1u;
            if (i >= last) break;
            uint at = bounded(i * 100u, box_start);
            float4 r0 = asfloat(boxes.Load4(at)), r1 = asfloat(boxes.Load4(at + 16u)), r2 = asfloat(boxes.Load4(at + 32u));
            float3 low = asfloat(boxes.Load3(at + 48u)), high = asfloat(boxes.Load3(at + 60u));
            uint3 dims = boxes.Load3(at + 72u);
            float vx = where.x - r0.w, vy = where.y - r1.w, vz = where.z - r2.w;
            float3 l = r0.xyz * vx;
            l = mad(r1.xyz, vy, l);
            l = mad(r2.xyz, vz, l);
            l = l - low;
            float3 size = high - low;
            float3 r = float3(rcp_exact(size.x), rcp_exact(size.y), rcp_exact(size.z));
            float3 s = l * float3(dims);
            int3 c = int3(floor(float3(mul_legacy(s.x, r.x), mul_legacy(s.y, r.y), mul_legacy(s.z, r.z))));
            if ((c.x | c.y | c.z) >= 0 && uint(c.x) < dims.x && uint(c.y) < dims.y && uint(c.z) < dims.z) {
                packed |= (i + 1u) << ((found << 3u) & 24u);
                found++;
            }
        }
    }
    if (count > 4096u && found < 4u) return;
    cells.Store(out_at, packed);
}
