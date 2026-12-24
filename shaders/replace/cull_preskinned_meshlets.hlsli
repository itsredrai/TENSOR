// CS_BatchCullPreSkinnedMeshlets, its _Prev and its _ParaboloidShadows: one group a meshlet of a skinned mesh. Every
// vertex is taken to clip space; the meshlet goes on when a vertex is inside, when the depth pyramid does not hide
// its box and when a triangle faces the camera, as far as the instance's flags ask for these tests. A meshlet that
// goes on is counted and its number appended to the list of its draw.
//
// The console program runs 128 lanes that meet in group memory at every step: a flag, a seven-level tree of minima
// and maxima of the positions, a second flag. The translation keeps those 11 to 15 barriers and all its loads in
// every lane. Here a host wave of 32 reduces its own vertices and the four waves meet once:
// - before the barrier a lane places its vertex (lanes past the last vertex, which the console gives the last one
//   again, do nothing) and the wave leaves "one is inside" and its box;
// - after it the waves that hold triangles look for one that faces the camera; the first wave to find one looks at
//   the depth pyramid and appends, for the group. The tests only read, so their order does not show.
// The order of the numbers in the list is the order in which the groups reach the counter, on the console as well:
// it is not defined, no reader can depend on it (a list feeds one indirect mesh draw).
//
// Compared on the card with the translation (12 to 700 groups, 96 instances of six bodies, the three vertex formats,
// meshlets of 16 to 128 vertices, every combination of the tests, records in a raw and in a constant view): the
// same counters and the same members in every list. us a dispatch of 512 groups, translation / this, 8 us of them
// the bench's own: every test, 64 vertices 59 / 35, 127 vertices 61 / 45; no test 36 / 29; instances of mixed flags
// 50 / 37.
// Compared again on other data (1 to 2048 groups, meshlets of 1 to 128 vertices, set bits above the counter's index in
// the record, views with a shift, constants in the heap view, pyramids of five resolutions): the same. With NaN and
// infinite matrices one meshlet of 119,000 differs: its depth is NaN at every vertex, the console's comparison hides it,
// as here, and the translation as the driver compiles it does not. An empty dispatch takes the same 2 us; one of 1 to 8
// groups of which no meshlet goes on takes about 1 us longer than the translation's.
//
// Defines: PLANES (the shadow program: a sphere and planes in world space, cb +0xf4, +0x104, +0x1c4), PREV_BOX (the
// box of the depth test is that of last frame's matrix, cb +0x8c).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[3]; }; // 4 table, 5 counter stride and flags, 6 records, 7 and 8 vertices, 10 group base
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);
ByteAddressBuffer view_strides : register(t255, space1);

static const uint MAX_BYTE = 2147483584u;  // the last address the layer loads
static const uint MAX_INDEX = 134217727u;

uint list_word(uint byte) { return table_lists.Load(((ud[1].x >> 5u) << 2u) + (byte >> 3u)); }
uint view_shift(uint slot) { return view_shifts.Load(min(slot, 2097151u) << 2u); }
uint raw_base(uint e) { return int(e) < 0 ? e << 4u : view_shift(e); }
uint view_slot(uint e) { return min(int(e) < 0 ? HEAP_VIEW_SLOT : e, NULL_SLOT); }

struct Rows { uint4 row[4096]; };

// A buffer the program takes from the descriptor heap by number and reads as constants: a view with an element
// stride is read raw, one without is a constant view.
struct Records
{
    uint slot;
    uint shift;
    bool raw;
    uint one(uint at)
    {
        if (raw)
        {
            ByteAddressBuffer b = ResourceDescriptorHeap[slot];
            return b.Load(min(max(at, at + shift), MAX_BYTE));
        }
        ConstantBuffer<Rows> c = ResourceDescriptorHeap[slot];
        return c.row[at >> 4u][(at >> 2u) & 3u];
    }
    uint2 two(uint at) { return uint2(one(at), one(at + 4u)); }
    float4 four(uint at)
    {
        if (raw)
        {
            ByteAddressBuffer b = ResourceDescriptorHeap[slot];
            return asfloat(b.Load4(min(max(at, at + shift), MAX_BYTE)));
        }
        ConstantBuffer<Rows> c = ResourceDescriptorHeap[slot];
        uint4 a = c.row[at >> 4u];
        uint skip = (at >> 2u) & 3u;
        if (skip == 0u) return asfloat(a);
        uint4 b = c.row[(at >> 4u) + 1u];
        return asfloat(skip == 1u ? uint4(a.yzw, b.x) : skip == 2u ? uint4(a.zw, b.xy) : uint4(a.w, b.xyz));
    }
    // the loads of a lane's own address, which only a raw view answers
    uint own(uint at)
    {
        ByteAddressBuffer b = ResourceDescriptorHeap[slot];
        return b.Load(min(max(at, at + shift), MAX_BYTE));
    }
};

Records records_at(uint index)
{
    Records r;
    r.slot = min(index, TITLE_LIMIT);
    r.shift = view_shifts.Load(r.slot << 2u);
    // A root view's value counts as each lane's own; it is the group's.
    r.raw = (WaveReadLaneFirst(view_strides.Load(r.slot << 2u)) & 0x3fffffffu) != 0u;
    return r;
}

float mul_leg(float a, float b) { precise float r = a * b; return (a == 0.0f || b == 0.0f) ? 0.0f : r; }

// The vertex in the mesh's space; one with all bits set is not there and sits in the origin.
float3 vertex_at(uint format, uint slot, uint at)
{
    ByteAddressBuffer b = ResourceDescriptorHeap[slot];
    float3 p;
    bool none;
    if ((format & 0x20000000u) != 0u)
    {
        uint3 v = b.Load3(at);
        p = asfloat(v);
        none = (v.x & v.y & v.z) == 0xffffffffu;
    }
    else if ((format & 0x10000000u) != 0u)
    {
        uint v = b.Load(at);
        p = mad(asfloat(0x3bc0300cu), float3(uint3(v, v >> 10u, v >> 20u) & 0x3ffu), -3.0f);
        none = v == 0xffffffffu;
    }
    else
    {
        uint2 v = b.Load2(at);
        p.x = mad(asfloat(0x34c00001u), float(v.x >> 8u), -3.0f);
        p.y = mad(asfloat(0x34c00001u), float((v.x & 0xffu) | ((v.y & 0xffffu) << 8u)), -3.0f);
        p.z = mad(asfloat(0x38c000c0u), float(v.y >> 16u), -3.0f);
        none = (v.x & v.y) == 0xffffffffu;
    }
    if (none) p = 0.0f;
    return p;
}

// column major: the sum starts with x's column and w's comes last
float4 transform(float4 m[4], float4 p) { return mad(m[3], p.w, mad(m[2], p.z, mad(m[1], p.y, m[0] * p.x))); }
float4 transform(float4 m[4], float3 p) { return m[3] + mad(m[2], p.z, mad(m[1], p.y, m[0] * p.x)); }

groupshared float3 place[128];     // clip x, y, w
groupshared bool wave_inside[4];
groupshared float3 wave_high[4];
groupshared float2 wave_low[4];
groupshared uint sent;

// The least depth of up to 2x2 texels of the pyramid; `count` texels of the box are left from here on.
float farthest(Texture2D<float4> pyramid, uint level, float2 size, float2 first, int2 count, float past)
{
    float2 last = size - 1.0f;
    int2 a = int2(min(max(first, 0.0f), last));
    int2 b = int2(min(max(first + 1.0f, 0.0f), last));
    float d00 = pyramid.Load(int3(a.x, a.y, level)).x;
    float d10 = pyramid.Load(int3(b.x, a.y, level)).x;
    float d11 = pyramid.Load(int3(b.x, b.y, level)).x;
    float d01 = pyramid.Load(int3(a.x, b.y, level)).x;
    float v10 = count.x > 1 ? d10 : past;
    float v11 = count.x > 1 && count.y > 1 ? d11 : past;
    float v01 = count.y > 1 ? d01 : past;
    return min(min(past, min(v01, v11)), min(v10, d00));
}

// The box (x and y of its corners, its nearest depth) against the pyramid, reversed depth.
bool in_sight(float2 low, float3 high)
{
    uint e = list_word(0u);
    ByteAddressBuffer view = ResourceDescriptorHeap[view_slot(e)];
    float2 half_size = asfloat(view.Load2(raw_base(e) + 68u)) * 0.5f;
    float2 cells = exp2(floor(log2(half_size)));
    float x0 = floor(mul_leg(cells.x, mad(low.x, 0.5f, 0.5f)));
    float x1 = ceil(mul_leg(cells.x, mad(high.x, 0.5f, 0.5f)));
    float y0 = floor(mul_leg(cells.y, mad(high.y, -0.5f, 0.5f)));
    float y1 = ceil(mul_leg(cells.y, mad(low.y, -0.5f, 0.5f)));
    float coarse = max(0.0f, -1.0f + ceil(log2(max(x1 - x0, y1 - y0))));
    float lod = max(0.0f, -1.0f + coarse);
    float scale = exp2(-lod);
    int2 at = int2(int(floor(mul_leg(scale, x0))), int(floor(mul_leg(scale, y0))));
    int2 count = int2(int(ceil(mul_leg(scale, x1))), int(ceil(mul_leg(scale, y1)))) - at;
    if (!(count.x < 5 && count.y < 5))
    {
        lod = coarse;
        scale = exp2(-lod);
        at = int2(int(floor(mul_leg(scale, x0))), int(floor(mul_leg(scale, y0))));
        count = int2(int(ceil(mul_leg(scale, x1))), int(ceil(mul_leg(scale, y1)))) - at;
    }
    float depth = 1.0f;
    if (count.x > 0 && count.y > 0)
    {
        Texture2D<float4> pyramid = ResourceDescriptorHeap[min(list_word(64u), NULL_SLOT)];
        uint level = uint(round(max(lod, 0.0f)));
        uint width, height, levels;
        pyramid.GetDimensions(level, width, height, levels);
        float2 size = float2(width, height);
        float2 uv;
        uv.x = mul_leg(0.5f + float(at.x), 1.0f / floor(mul_leg(scale, cells.x)));
        uv.y = mul_leg(0.5f + float(at.y), 1.0f / floor(mul_leg(scale, cells.y)));
        float2 first = floor(mad(uv, size, -0.5f));
        depth = farthest(pyramid, level, size, first, count, depth);
        if (count.x > 2) depth = farthest(pyramid, level, size, first + float2(2.0f, 0.0f), count - int2(2, 0), depth);
        if (count.y > 2) depth = farthest(pyramid, level, size, first + float2(0.0f, 2.0f), count - int2(0, 2), depth);
        if (count.x > 2 && count.y > 2) depth = farthest(pyramid, level, size, first + 2.0f, count - 2, depth);
    }
    return high.z >= depth;
}

[WaveSize(32)]
[numthreads(128, 1, 1)]
void main(uint3 group : SV_GroupID, uint lane : SV_GroupIndex)
{
    uint wave = WaveReadLaneFirst(lane) >> 5u;

    // the constants: where the records are, two matrices
    uint cb_word = list_word(32u), cb_base = raw_base(cb_word);
    ByteAddressBuffer cb = ResourceDescriptorHeap[view_slot(cb_word)];
    uint4 c0 = cb.Load4(cb_base);
    float4 c1 = asfloat(cb.Load4(cb_base + 16u)), c2 = asfloat(cb.Load4(cb_base + 32u)), c3 = asfloat(cb.Load4(cb_base + 48u));
    float3 c4 = asfloat(cb.Load3(cb_base + 64u));
    float4 to_view[4] = { float4(asfloat(c0.w), c1.xyz), float4(c1.w, c2.xyz), float4(c2.w, c3.xyz), float4(c3.w, c4) };
    float4 to_clip[4] = { asfloat(cb.Load4(cb_base + 76u)), asfloat(cb.Load4(cb_base + 92u)), asfloat(cb.Load4(cb_base + 108u)), asfloat(cb.Load4(cb_base + 124u)) };

    // the group's pair of instance and meshlet
    Records records = records_at(ud[1].z & 0x7ffffffu);
    uint pair = records.one(c0.z + ((group.x + ud[2].z) << 2u));
    uint meshlet = pair >> 16u;
    uint instance = c0.x + (pair & 0xffffu) * 24u;
    uint2 mesh = records.two(instance);
    uint2 draw = records.two(instance + 12u);
    uint flags = mesh.x >> 24u;
    bool test_inside = (flags & 2u) != 0u, test_depth = (flags & 4u) != 0u, test_faces = (flags & 1u) != 0u;

    Records geometry = records_at(mesh.x & 0xffffffu);
    uint2 head = geometry.two(0u);
    uint2 sizes = geometry.two((meshlet << 4u) | 12u);
    uint lists = ((head.x << 4u) & 0x1ffff0u) | 12u;
    uint last_vertex = sizes.x & 0x7fu;

    if (lane == 0u) sent = 0u;

    bool inside = false;
    float2 low = asfloat(0x7f800000u);
    float3 high = asfloat(0xff800000u);
    if (lane <= last_vertex)
    {
        uint numbers = lists + (head.y << 2u) + ((((sizes.x << 2u) & 0x10000u) | (sizes.y & 0xffffu)) << 1u);
        uint at = numbers + (lane << 1u);
        uint both = geometry.own(at & 0x7ffffffcu);
        uint number = (at & 2u) != 0u ? both >> 16u : both & 0xffffu;
        uint stride = (draw.x & 0x20000000u) != 0u ? 12u : (((draw.x & 0x10000000u) >> 26u) ^ 4u) + 4u;
        uint slot = min(((draw.x & 0x3000000u) == 0u ? ud[1].w : ud[2].x) & 0x7ffffffu, TITLE_LIMIT);
        uint address = number * stride + ((draw.x << 4u) & 0xffffff0u) + 32u;
        float3 p = vertex_at(draw.x, slot, min(address + view_shifts.Load(slot << 2u), MAX_BYTE));

        uint matrix_at = c0.y + (mesh.y & 0xffffffu) * 48u;
        float4 mx = records.four(matrix_at), my = records.four(matrix_at + 16u), mz = records.four(matrix_at + 32u);
        float3 world = float3(mx.w, my.w, mz.w) + mad(mz.xyz, p.z, mad(my.xyz, p.y, mx.xyz * p.x));
        float4 clip = transform(to_clip, transform(to_view, world));
        float over_w = 1.0f / clip.w;
        float3 seen = float3(mul_leg(clip.x, over_w), mul_leg(clip.y, over_w), mul_leg(clip.z, over_w));
        if (test_faces) place[lane] = clip.xyw;

        inside = true;
#ifdef PLANES
        if ((ud[1].y & 0x10000000u) != 0u)
        {
            float4 sphere = asfloat(cb.Load4(cb_base + 244u));
            if (!(sphere.w <= 0.0f))
            {
                float3 d = world - sphere.xyz;
                inside = sqrt(mad(d.z, d.z, mad(d.x, d.x, d.y * d.y))) < abs(sphere.w);
            }
        }
        if ((ud[1].y & 0x8000000u) != 0u)
        {
            uint planes = min(cb.Load(cb_base + 452u), 4096u); // the translation's limit: a count not there yet must not hang the card
            for (uint i = 0u; i < planes; i++)
            {
                float4 plane = asfloat(cb.Load4(cb_base + 260u + (i << 4u)));
                inside = inside && 0.0f <= mad(plane.x, world.x, mad(plane.y, world.y, mad(plane.z, world.z, plane.w)));
            }
        }
#endif
        if (test_inside) inside = inside && abs(seen.x) < 1.0f && abs(seen.y) < 1.0f && 0.0f < seen.z;

        if (test_depth)
        {
#ifdef PREV_BOX
            float4 was[4] = { asfloat(cb.Load4(cb_base + 140u)), asfloat(cb.Load4(cb_base + 156u)), asfloat(cb.Load4(cb_base + 172u)), asfloat(cb.Load4(cb_base + 188u)) };
            float4 before = transform(was, world);
            float over_before = 1.0f / before.w;
            seen = float3(mul_leg(before.x, over_before), mul_leg(before.y, over_before), mul_leg(before.z, over_before));
#endif
            low = seen.xy;
            high = seen;
        }
    }
    bool any_inside = WaveActiveAnyTrue(inside);
    if (test_depth && (wave << 5u) <= last_vertex)
    {
        low = WaveActiveMin(low);
        high = WaveActiveMax(high);
    }
    if (WaveIsFirstLane())
    {
        wave_inside[wave] = any_inside;
        wave_low[wave] = low;
        wave_high[wave] = high;
    }
    GroupMemoryBarrierWithGroupSync();

    if (!(wave_inside[0] || wave_inside[1] || wave_inside[2] || wave_inside[3])) return;

    bool faces = !test_faces;
    if (test_faces && lane <= ((sizes.x >> 7u) & 0x7fu))
    {
        uint triangles = ((sizes.x << 1u) & 0x10000u) | (sizes.y >> 16u);
        uint corners = geometry.own(((triangles + lane) << 2u) + lists);
        float3 a = place[min(corners & 0x7fu, last_vertex)];
        float3 b = place[min((corners >> 7u) & 0x7fu, last_vertex)];
        float3 c = place[min((corners >> 14u) & 0x7fu, last_vertex)];
        float nx = mad(c.z, b.x, -(c.x * b.z));
        float nz = mad(c.y, b.x, -(c.x * b.y));
        float ny = mad(c.z, b.y, -(c.y * b.z));
        faces = 0.0f < mad(ny, a.x, mad(nz, a.z, -(nx * a.y)));
    }
    if (!WaveActiveAnyTrue(faces) || !WaveIsFirstLane()) return;

    uint was_sent;
    InterlockedExchange(sent, 1u, was_sent);
    if (was_sent != 0u) return;
    if (test_depth)
    {
        float2 box_low = min(min(wave_low[0], wave_low[1]), min(wave_low[2], wave_low[3]));
        float3 box_high = max(max(wave_high[0], wave_high[1]), max(wave_high[2], wave_high[3]));
        // A coordinate that is NaN at every vertex leaves the box empty here; the console's tree of minima keeps the NaN.
        bool2 none = box_low > box_high.xy;
        box_low = select(none, asfloat(0x7fc00000u).xx, box_low);
        box_high.xy = select(none, asfloat(0x7fc00000u).xx, box_high.xy);
        if (!in_sight(box_low, box_high)) return;
    }

    uint counter_word = list_word(128u);
    RWByteAddressBuffer counters = ResourceDescriptorHeap[min(counter_word, NULL_SLOT)];
    uint counter = ((draw.y >> 20u) & 0x3ffu) * (ud[1].y & 0x3ffffffu); // the two bits above are flags of the record
    uint before_this;
    counters.InterlockedAdd(min(max(counter, counter + raw_base(counter_word)), MAX_BYTE), 1u, before_this);
    // The view's own format takes the number; the layer writes it as the bits of a float, as the translation does.
    RWBuffer<float4> list = ResourceDescriptorHeap[min(list_word(96u), NULL_SLOT)];
    list[min((draw.y & 0xfffffu) + before_this, MAX_INDEX)] = asfloat(meshlet).xxxx;
}
