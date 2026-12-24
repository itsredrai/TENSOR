// bad01f53f53248e5, compute: CS_MaterialTilesInitial. One group of 8 x 8 threads a tile of 16 x 16 pixels, one dispatch
// for the whole view; a thread has a square of four pixels and reads them with four gathers (depth table 0 +0xf80, the
// material's number +0x920, its gloss +0xda0 and kind +0xbc0, all in alpha). For each pixel that holds something it says
// whether its reflection needs rays: a pixel the mask texture (+0x7a0) marks counts as MASKED, one dull enough or of a
// material with flag 400 as ROUGH, and a pixel that is settled without them is written to table 1 +0xa0 as 0, 30, 60 or
// 90 (5 more for a material with flag 10) in 65535ths.
//
// What a tile leaves, all through group memory: the OR of its materials' bits (table 1 +0xe0), what it holds (+0x140: 1 or
// 8, 2 for ROUGH, 4 for MASKED), an entry in one of two lists (+0x80) at the place an atomic counter gives (+0x60), and for
// each quarter of 8 x 8 pixels the slices of the view's depth it lies in (+0xc0) and the bounds of the lights there
// (+0x100, +0x120), which a typed buffer (+0x180) gives by the depth.
//
// Why by hand. The console program does all this in one wave of 64 with lane masks in scalar registers and four copies of
// the code for a pixel, each with 29 nested comparisons for the material's flags. The translation runs that wave as host
// threads with 61 barriers and 53 wave operations. Nothing before the group memory's additions crosses lanes (each
// v_readfirstlane there reads a value that is the same for the whole tile: constants, 0xfc, 0x1d4, 0x254, 0x258, 0x74c,
// 0x750, 0xca8, 0xcc4, 0xddc, 0xde0), so a thread here is one lane and there are two barriers: after the words are
// cleared, and before the first lane of the tile and of each quarter read them (0x1db8, 0x22d8). The sums over the wave at
// 0x1eb4-0x1fc4 run with only lane 0 in EXEC: the counter goes up by that lane's 4 or 8 and the place before it is 0.
//
// The arithmetic is the listing's, in its order, `precise` where the translation has no fast-math: the division by the
// coarse textures' step at 0xd8-0x188, the reciprocal at 0x624-0x644 with its test for infinity, the distances at
// 0x758-0x770 and 0x206c-0x20bc. The four copies differ in the pixel only.
//
// Compared with the translation on the card, every value of every output, the lists in the order of their entries: 1540
// scenes of 256 x 160 pixels (a made-up world and thrown textures and constants) that take every branch, 117 million
// values, not one bit differs. A GTX 1650 needs 86 us for 205 at 1120 x 624 (70 x 39 groups); in the game the translation
// took 153 us a frame in balanced. Wave operations in place of the atomics changed nothing (87 us).

#include "tiled_views.hlsli"

SamplerState points : register(s0, space0); // 00000092 00c00000 14000000: points, clamped

// What the lanes of a tile add up, and what the four quarters of a tile do.
#define SPECIAL 0u  // some pixel's material has a bit of 40018 and none of 2400
#define MASKED 1u   // how many pixels the mask texture marks
#define ROUGH 2u    // how many others are of the kind that needs rays
#define MATERIALS 3u
#define FARTHEST 4u // four words each
#define NEAREST 8u
#define SLICES 12u
groupshared uint shared_words[16];

// The flags of the materials 0 to 31, a chain of 29 comparisons in the console's program.
static const uint MATERIAL_FLAGS[32] = {
    0x0u, 0x1u, 0x4u, 0x2u, 0x40u, 0x10u, 0x80u, 0x8u, 0x1000u, 0x200u, 0x4000u, 0x8000u, 0x18000u, 0x5u, 0x8001u, 0x18001u,
    0x3u, 0x1001u, 0xcu, 0x2cu, 0xau, 0x422u, 0x622u, 0x240u, 0x8040u, 0x8200u, 0x21000u, 0x21010u, 0x40000u, 0x2020u, 0x0u, 0x0u
};

// The same for the whole tile.
struct Tile
{
    float near_z;
    float range_z;
    float product_z;
    float height;
    float scale;
    float per_gloss;
    float least;
    float most;
    bool always;  // the settings leave nothing to rays
    bool quiet;
    Bytes kinds;
};

struct Sums
{
    uint masked;
    uint rough;
    uint materials;
    uint special;
};

void pixel(Tile t, uint2 p, float depth, float material_a, float gloss_a, float kind_a, uint mask, inout Sums sums)
{
    if (!(0.0f < depth)) return;

    uint material = uint(255.0f * material_a) & 31u;
    uint flags = MATERIAL_FLAGS[material];
    precise float dull = 1.0f - gloss_a;
    precise float amount = saturate(mul_leg(t.per_gloss, dull));
    uint value = t.always ? 90u : 0u;
    bool masked = (mask & (1u << (p.y & 15u))) != 0u;
    if (masked)
    {

        value = 60u;
        sums.masked += 1u;
    }
    else if ((flags & 0x400u) != 0u || 0.0f < amount)
    {

        value = 30u;
        sums.rough += 1u;
    }

    bool settled = t.always;
    [branch] if (!settled && (flags & 0x1000u) != 0u)
    {

        precise float d = mad(t.range_z, depth, t.near_z);
        d = mul_leg(t.height, d);
        d = mul_leg(t.scale, d);
        d = 1.0f / d;
        d = mul_leg(t.product_z, d);
        settled = !(t.least <= d && t.most >= d);
        if (!settled && (flags & 0x21000u) == 0x21000u)
        {

            uint kind = uint(255.0f * kind_a);
            if ((flags & 16u) != 0u) kind &= 15u;
            bool plain = word_at(t.kinds, (kind * 3u + 2u) * 16u + 4u) == 1u;
            settled = masked || (0.3f < amount && plain) || t.quiet;
        }
    }
    if (settled)
    {

        material = (flags & 16u) != 0u ? 5u : 0u;
        rwtex(1u, 0xa0u)[p] = (float(value + material) * asfloat(0x37800080u)).xxxx;
    }
    sums.materials |= 1u << material;
    if (material != 0u && (flags & 0x40018u) != 0u && (flags & 0x2400u) == 0u) sums.special = 1u;
}

[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID, uint index : SV_GroupIndex)
{
    if (index < 16u) shared_words[index] = (index & 12u) == NEAREST ? 0xffffu : 0u;
    GroupMemoryBarrierWithGroupSync();

    Bytes view = records(1u, 0x20u);
    Bytes settings = records(0u, 0x300u);
    uint2 lane = group.xy * 8u + thread.xy;
    uint2 corner = lane * 2u;
    float4 size = asfloat(word4(view, 0x44u));
    uint2 slices = word2(settings, 0x514u);

    // The texel of the coarse textures (one every slices.y pixels): the console's own division.
    precise float per = 1.0f / float(slices.y);
    precise float scaled = 4294966784.0f * per;
    uint inv = uint(per == 0.0f ? 0.0f : scaled);
    inv += uint((uint64_t(inv) * uint64_t((0u - slices.y) * inv)) >> 32u);
    uint2 coarse = uint2((uint64_t(corner.x) * uint64_t(inv)) >> 32u, (uint64_t(corner.y) * uint64_t(inv)) >> 32u);
    uint2 rest = corner - coarse * slices.y;
    coarse += uint2(slices.y <= rest.x, slices.y <= rest.y);
    rest = uint2(slices.y <= rest.x ? rest.x - slices.y : rest.x, slices.y <= rest.y ? rest.y - slices.y : rest.y);
    coarse += uint2(slices.y <= rest.x, slices.y <= rest.y);

    // Is the light of the sky so weak that nothing needs it?
    float mode = asfloat(word(settings, 0x658u));
    bool dark = true;
    if (mode != 1.0f && int(asfloat(word(constants(1u, 0x160u), 0x8cu))) != 0)
    {
        float4 c = asfloat(word4(records(1u, 0u), 0x12cu));
        dark = 0.0001f > max(max(max(c.x, c.y), c.z), c.w);
    }
    bool off = dark;
    if ((word(constants(1u, 0x1a0u), 0x118u) & 1u) != 0u)
    {
        uint2 tiles = (uint2(size.xy) + 15u) >> 4u;
        Buffer<float4> marks = ResourceDescriptorHeap[min(list_word(0u, 0x80u), NULL_SLOT)];
        uint mark = asuint(marks.Load(min(tiles.x * (group.y & 0xfffffffu) + (group.x & 0xfffffffu) + tiles.y * tiles.x * 2u, MAX_INDEX)).x);
        if ((mark & 1u) == 0u) off = true;
    }

    precise float2 uv = (0.5f + float2(lane)) * (size.zw + size.zw);
    float4 depth = asfloat(asuint(tex(0u, 0xf80u).GatherRed(points, uv)) & 0x7fffffffu);
    float4 material = tex(0u, 0x920u).GatherAlpha(points, uv);
    float4 gloss = tex(0u, 0xda0u).GatherAlpha(points, uv);
    float4 kind = tex(0u, 0xbc0u).GatherAlpha(points, uv);

    float2 z = asfloat(word2(view, 0x34u)); // near, far
    precise float range_z = z.y - z.x;
    precise float product_z = mul_leg(z.y, z.x);

    Sums sums = { 0u, 0u, 0u, 0u };
    bool skipped = false;
    if (word(constants(0u, 0x1620u), 0x9d8u) != 0u) skipped = utex(0u, 0x680u).Load(int3(group.xy & 0xfffffffu, 0)).x != 0u;
    float2 weights = asfloat(word2(settings, 0x648u));
    bool always = asfloat(0x3f7fbe77u) > weights.x || asfloat(0x3a83126fu) < weights.y;
    if (!skipped)
    {

        Tile t;
        t.near_z = z.x;
        t.range_z = range_z;
        t.product_z = product_z;
        t.height = size.y;
        t.scale = asfloat(word(constants(1u, 0x180u), 0x54u));
        precise float per_gloss = 1.0f / (asfloat(0x3f010101u) - f16tof32(word(records(0u, 0x2c0u), 0x1f8u) >> 16u));
        t.per_gloss = isinf(per_gloss) ? asfloat(0x7f800000u) : per_gloss;
        float3 bounds = asfloat(word3(settings, 0x668u));
        t.least = bounds.x;
        t.most = bounds.z;
        t.always = always;
        t.quiet = utex(1u, 0x40u).Load(int3(coarse, 0)).x == 0u && off;
        t.kinds = constants(0u, 0x16a0u);
        uint2 last = word2(settings, 0x384u) - 1u;
        Texture2D<uint4> masks = utex(0u, 0x7a0u);
        uint row = min(last.y, group.y & 0xfffffffu);
        uint mask0 = masks.Load(int3(min(last.x, corner.x), row, 0)).x;
        uint mask1 = masks.Load(int3(min(last.x, corner.x | 1u), row, 0)).x;
        pixel(t, corner + uint2(0u, 1u), depth.x, material.x, gloss.x, kind.x, mask0, sums);
        pixel(t, corner + uint2(1u, 1u), depth.y, material.y, gloss.y, kind.y, mask1, sums);
        pixel(t, corner + uint2(1u, 0u), depth.z, material.z, gloss.z, kind.z, mask1, sums);
        pixel(t, corner, depth.w, material.w, gloss.w, kind.w, mask0, sums);
    }

    // The slices of the view's depth this quarter of the tile lies in, and the bounds of the lights there.
    precise float4 dist = 1.0f / mad(range_z.xxxx, depth, z.xxxx);
    dist = float4(mul_leg(product_z, dist.x), mul_leg(product_z, dist.y), mul_leg(product_z, dist.z), mul_leg(product_z, dist.w));
    Buffer<float4> bounds_of = ResourceDescriptorHeap[min(list_word(0u, 0x180u), NULL_SLOT)];
    float reach = f16tof32(asuint(bounds_of.Load(1024u).x) & 0xffffu);
    float ground = tex(0u, 0xc00u).Load(int3(coarse, 0)).y;
    precise float per_reach = 1.0f / reach;
    precise float per_ground = 1.0f / max(min(ground, z.x), min(max(ground, z.x), reach));
    float count = float(slices.x);
    uint slice_bits = 0u;
    uint nearest = 0xffffffffu;
    uint farthest = 0u;
    for (uint i = 0u; i < 4u; i++)
    {
        precise float s = saturate(mul_leg(dist[i], per_reach));
        precise float g = saturate(mul_leg(dist[i], per_ground));
        uint2 b = asuint(bounds_of.Load(min(1023u, uint(1024.0f * s))).xy);
        nearest = min(nearest, b.x);
        farthest = max(farthest, b.y);
        slice_bits |= (dist[i] <= reach ? 1u : 0u) << (min(slices.x - 1u, uint(count * g)) & 31u);
    }

    uint quarter = (thread.y >> 2u) + (thread.x >> 2u) * 2u;
    uint ignored;
    InterlockedOr(shared_words[MATERIALS], sums.materials, ignored);
    InterlockedAdd(shared_words[ROUGH], sums.rough, ignored);
    InterlockedAdd(shared_words[MASKED], sums.masked, ignored);
    if (sums.special != 0u) InterlockedOr(shared_words[SPECIAL], 1u, ignored);
    InterlockedOr(shared_words[SLICES + quarter], slice_bits, ignored);
    InterlockedMax(shared_words[FARTHEST + quarter], farthest, ignored);
    InterlockedMin(shared_words[NEAREST + quarter], nearest, ignored);
    GroupMemoryBarrierWithGroupSync();

    [branch] if (index == 0u)
    {
        uint masked = shared_words[MASKED];
        uint rough = shared_words[ROUGH];
        uint special = shared_words[SPECIAL];
        rwtex(1u, 0xe0u)[group.xy] = asfloat(shared_words[MATERIALS]).xxxx;
        uint what = 0x100u - masked == rough ? 0u : always ? 8u : 1u;
        if (rough != 0u) what |= 2u;
        if (masked != 0u) what |= 4u;
        rwtex(1u, 0x140u)[group.xy] = asfloat(what).xxxx;

        // The tile's place in the list of its kind.
        bool half_rate = word(constants(0u, 0x1640u), 0xdcu) != 0u;
        uint counters_word = list_word(1u, 0x60u);
        RWByteAddressBuffer counters = ResourceDescriptorHeap[min(counters_word, NULL_SLOT)];
        uint before;
        counters.InterlockedAdd(at(in_heap(counters_word) ? counters_word << 4u : view_shift(counters_word), special * 32u), half_rate ? 4u : 8u, before);
        uint2 tiles = (uint2(size.xy) + 15u) >> 4u;
        RWBuffer<float4> list = ResourceDescriptorHeap[min(list_word(1u, 0x80u), NULL_SLOT)];
        list[min(tiles.x * special * tiles.y + (before >> (half_rate ? 2u : 3u)), MAX_INDEX)] = asfloat(lane.y << 17u | corner.x).xxxx;
    }
    [branch] if (((thread.x | thread.y) & 3u) == 0u)
    {
        uint2 at_quarter = (lane >> 2u) & 0x1fffffffu;
        rwtex(1u, 0xc0u)[at_quarter] = asfloat(shared_words[SLICES + quarter]).xxxx;
        rwtex(1u, 0x100u)[at_quarter] = asfloat(shared_words[NEAREST + quarter]).xxxx;
        rwtex(1u, 0x120u)[at_quarter] = asfloat(shared_words[FARTHEST + quarter]).xxxx;
    }
}
