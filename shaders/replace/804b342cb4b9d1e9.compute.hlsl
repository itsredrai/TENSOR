// 804b342cb4b9d1e9, compute: CS_ShadowRenderTiledMiscCB, a sibling of the cascade programs that samples no cascade's
// shadow map, in the checkerboard form. One group of 8 x 16 threads a tile of 16 x 16 pixels in the title's list; a
// thread has two neighbours in a row, the frame and the row say which of them is the first (0x13c). It reads the
// G-buffer and the depth of the first, takes one of two paths by the material's flags (0xfc0: from 0xfd8 or from
// 0x3234), marches a few depth samples on either (from 0x1c60, from 0x3e78) and writes what it finds to both pixels:
// the square root to table 0 +0x7e0, and a 1 to +0x7c0, or 0 for material 7 and a surface turned from the light. The
// count at 0x547c is of nothing (s[0:1] is 0 since 0x5460), so no tile of this program is marked in the list.
//
// Why by hand. The translation runs the console wave's 64 lanes on 32 host threads, two to a thread, with a bit of
// each lane mask for each: a thread computes both lanes in every branch some lane of the wave takes, and picks what
// holds afterwards. The result of a lane depends on the other lanes at two places only. Here a thread runs its own
// lane's branches and nothing else, and meets the others at those two: three barriers. On a GTX 1650, 2730 tiles
// (1120 x 624 pixels) of a made-up world took 0.41 ms for 0.89, seen against the sky 0.35 for 0.70, 2040 tiles
// (960 x 540) 0.33 for 0.73, 60 tiles 0.026 for 0.042; in the game the translation took 0.065 ms a frame in balanced.
//
// The code. A script made it from the console's listing, as the ports of the cascade programs: each console
// instruction is one statement with its address, in the listing's order. v<n> and s<n> hold the 32 bits of a
// register, m<n> this lane's bit of the lane mask in s[n:n+1], vcc its bit of VCC. EXEC is not a variable: a lane
// outside EXEC does nothing, so the script followed a lane in and out of EXEC through every branch and wrote the
// paths as nested ifs. g<n>t and g<n>f are such conditions kept for later: the code about the two places stands at
// the top level of main, where every thread of the group passes, and only the lanes that are there on the console
// take part in what it does.
//
// Where a lane needs its wave (`own`, threads 64 w to 64 w + 63), through wave_words, cleared at the start:
// - 0x2adc, 0x4cf8: has some lane its bit of VCC (a depth sample below 0)? A lane that has writes 1.
// - The tile's word (0x00-0xf8), which the first lane reads for all: the address is the same in every lane, so each
//   thread reads for itself.
// Nothing here depends on how wide a host wave is.
//
// Arithmetic. The registers are `precise`: with that nearly every pixel has the translation's bits, without it one in
// 130 has other last bits, and where such a bit moves a point sample a whole wave can differ. The reciprocal at
// 0x1aec is rounded to nearest, as in the translation. Every v_mul_legacy_f32 keeps the console's rule that 0 times
// anything is 0 (mul_leg), but for squares and products with a finite constant other than 0, where a plain product is
// the same. The translation keeps the rule only for factors it sees come from a reciprocal, a root or the like, and
// its `fast` product gave the 0 elsewhere too, where a plain `precise` one gives a NaN: with plain products 9 of 64
// scenes with an infinite depth for the sky had pixels unlike the translation's, by up to 1.
//
// Compared with the translation on the card, bit by bit, by programs that run both on the same views. In 224 scenes
// of a made-up world with constants as a real view has them, 640 x 368 to 1920 x 1080 pixels, 97 million in all, no
// bit differs. In 1600 scenes of 250 x 155 pixels with constants thrown, none of them negative, 514 of 62 million
// pixels have other last bits (at most 0.0003) and nothing else differs. In 1152 scenes with negative ones too, half
// of them worlds thrown altogether, 5 have pixels that are visibly apart. At every such pixel the listing, worked out
// in exact arithmetic, gives what this code gives, and the translation (`fast`: the driver may order its arithmetic
// as if there were no infinity and no NaN) does not.
//
// The scenes reached 403 of the 408 outcomes of the code's branches. Those they did not are at 0x900, 0xaf8, 0x1244,
// 0x1294 and 0x1928, one way each: for them there is only the listing.

#include "tiled_shadow_lanes.hlsli"

SamplerState samp_0 : register(s0, space0); // 00000000 00c00000 18500000: linear, repeated
SamplerState samp_1 : register(s1, space0); // 00000092 00c00000 14500000: linear, clamped
SamplerState samp_4 : register(s2, space0); // 000001b6 00c00000 14000000: points, the border's colour

// Words of group memory for one console wave (64 threads), one for each exchange below, for each wave of the group.
#define WORDS 2u
groupshared uint wave_words[2u * WORDS];

[numthreads(128, 1, 1)]
void main(uint3 group_id : SV_GroupID, uint gi : SV_GroupIndex)
{
    // The console's registers.
    precise uint v0 = 0u, v1 = 0u, v2 = 0u, v3 = 0u, v4 = 0u, v5 = 0u, v6 = 0u, v7 = 0u, v8 = 0u, v9 = 0u, v10 = 0u, v11 = 0u,
        v12 = 0u, v13 = 0u, v14 = 0u, v15 = 0u, v16 = 0u, v17 = 0u, v18 = 0u, v19 = 0u, v20 = 0u, v21 = 0u, v22 = 0u, v23 = 0u,
        v24 = 0u, v25 = 0u, v26 = 0u, v27 = 0u, v28 = 0u, v29 = 0u, v30 = 0u, v31 = 0u, v32 = 0u, v33 = 0u, v34 = 0u, v35 = 0u,
        v36 = 0u, v37 = 0u, v38 = 0u, v39 = 0u, v40 = 0u, v41 = 0u, v42 = 0u, v43 = 0u, v44 = 0u, v45 = 0u, v46 = 0u, v47 = 0u,
        v48 = 0u, v49 = 0u, v50 = 0u, v51 = 0u, v52 = 0u;
    precise uint s0 = 0u, s1 = 0u, s2 = 0u, s3 = 0u, s7 = 0u, s8 = 0u, s9 = 0u, s10 = 0u, s11 = 0u, s12 = 0u, s13 = 0u, s14 = 0u,
        s15 = 0u, s16 = 0u, s17 = 0u, s18 = 0u, s19 = 0u, s20 = 0u, s21 = 0u, s22 = 0u, s23 = 0u, s24 = 0u, s25 = 0u, s26 = 0u,
        s27 = 0u, s28 = 0u, s29 = 0u, s30 = 0u, s31 = 0u, s34 = 0u, s35 = 0u, s40 = 0u, s41 = 0u, s44 = 0u, s45 = 0u, s46 = 0u,
        s47 = 0u, s48 = 0u, s49 = 0u, s50 = 0u, s51 = 0u, s56 = 0u, s64 = 0u, s65 = 0u, s66 = 0u, s67 = 0u, s74 = 0u, s75 = 0u,
        s76 = 0u;
    uint h8 = 0u;
    bool vcc = false, scc = false, cnd = false, m0 = false, m2 = false, m6 = false, m8 = false, m10 = false, m12 = false, m14 = false, m16 = false, m18 = false,
        m20 = false, m22 = false, m24 = false, m26 = false, m28 = false, m30 = false, m32 = false, m34 = false, m40 = false, m42 = false, m44 = false, m46 = false,
        m50 = false, m54 = false, m56 = false, m58 = false, m60 = false, m62 = false, m64 = false, m66 = false, m68 = false, m70 = false, m72 = false;
    bool g1t = false, g1f = false, g2t = false, g2f = false, g3t = false, g3f = false, g4t = false, g5t = false, g6t = false, g7t = false, g7f = false, g8t = false,
        g9t = false, g10t = false, g10f = false;

    // The views, each word of the tables' lists read once.
    uint e_0_60 = list_word(0u, 0x60u);
    uint b_0_60 = raw_base(e_0_60); e_0_60 = view_slot(e_0_60);
    uint e_0_a0 = list_word(0u, 0xa0u);
    uint e_0_120 = list_word(0u, 0x120u);
    uint b_0_120 = raw_base(e_0_120); e_0_120 = view_slot(e_0_120);
    uint e_0_140 = list_word(0u, 0x140u);
    uint b_0_140 = raw_base(e_0_140); e_0_140 = view_slot(e_0_140);
    uint e_0_1e0 = list_word(0u, 0x1e0u);
    uint b_0_1e0 = raw_base(e_0_1e0); e_0_1e0 = view_slot(e_0_1e0);
    uint e_0_260 = list_word(0u, 0x260u);
    uint b_0_260 = raw_base(e_0_260); e_0_260 = view_slot(e_0_260);
    uint e_0_2c0 = list_word(0u, 0x2c0u);
    uint e_0_320 = list_word(0u, 0x320u);
    uint e_0_3c0 = list_word(0u, 0x3c0u);
    uint e_0_440 = list_word(0u, 0x440u);
    uint e_0_480 = list_word(0u, 0x480u);
    uint e_0_4a0 = list_word(0u, 0x4a0u);
    uint e_0_4e0 = list_word(0u, 0x4e0u);
    uint e_0_540 = list_word(0u, 0x540u);
    uint e_0_560 = list_word(0u, 0x560u);
    uint e_0_5e0 = list_word(0u, 0x5e0u);
    uint e_0_680 = list_word(0u, 0x680u);
    uint e_0_6a0 = list_word(0u, 0x6a0u);
    uint e_0_6e0 = list_word(0u, 0x6e0u);
    uint e_0_740 = list_word(0u, 0x740u);
    uint e_0_7c0 = list_word(0u, 0x7c0u);
    uint e_0_7e0 = list_word(0u, 0x7e0u);
    uint e_0_840 = list_word(0u, 0x840u);
    uint b_0_840 = cbv_base(e_0_840); e_0_840 = view_slot(e_0_840);
    uint e_0_880 = list_word(0u, 0x880u);
    uint b_0_880 = cbv_base(e_0_880); e_0_880 = view_slot(e_0_880);
    uint e_1_0 = list_word(1u, 0x0u);
    uint b_1_0 = raw_base(e_1_0); e_1_0 = view_slot(e_1_0);
    uint e_1_20 = list_word(1u, 0x20u);
    uint b_1_20 = raw_base(e_1_20); e_1_20 = view_slot(e_1_20);
    uint e_1_80 = list_word(1u, 0x80u);
    uint b_1_80 = raw_base(e_1_80); e_1_80 = view_slot(e_1_80);
    uint e_1_c0 = list_word(1u, 0xc0u);
    uint b_1_c0 = cbv_base(e_1_c0); e_1_c0 = view_slot(e_1_c0);
    uint e_1_e0 = list_word(1u, 0xe0u);
    uint b_1_e0 = cbv_base(e_1_e0); e_1_e0 = view_slot(e_1_e0);
    uint e_1_100 = list_word(1u, 0x100u);
    uint b_1_100 = cbv_base(e_1_100); e_1_100 = view_slot(e_1_100);
    uint e_1_120 = list_word(1u, 0x120u);
    uint b_1_120 = cbv_base(e_1_120); e_1_120 = view_slot(e_1_120);
    uint e_0_780 = list_word(0u, 0x780u);

    // 0x00-0xf8: the tile and this thread's place in it (the console's group is 8 x 16).
    const uint own = gi >> 6u; // the console wave
    v0 = gi & 7u;
    v1 = gi >> 3u;
    {
        uint k = (buf(e_1_c0).Load(b_1_c0) & 31u) << 3u;
        uint tile = tile_list(e_0_780)[min(buf(e_1_20).Load(b_1_20 + k) + group_id.x + ud[1].w, MAX_INDEX)];
        v3 = tile >> 16u;
        v2 = ((tile >> 8u) & 0xffu) << 4u;
        v4 = (tile & 0xffu) << 4u;
    }

    // The words of the exchanges, before any of them is written.
    if (gi < 2u * WORDS) wave_words[gi] = 0u;
    GroupMemoryBarrierWithGroupSync();

    { uint4 t = buf(e_1_80).Load4(b_1_80 + 68u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 104
    s76 = buf(e_0_140).Load(b_0_140 + 1520u); // 10c
    s75 = v2; // 114
    s74 = v4; // 118
    v4 = v0 << (0x1u & 31u); // 11c
    s56 = v3; // 120
    s7 = 0x0u; // 124
    v0 = s75 + v1; // 128
    v2 = asuint(float(v0)); // 12c
    vcc = (asfloat(s49) > asfloat(v2)); // 134
    v1 = s76 + v1; // 138
    v2 = (v1 & 0x1u) | v4; // 13c
    v1 = s74 + v2; // 144
    v4 = asuint(float(v1)); // 148
    m0 = (asfloat(s48) > asfloat(v4)); // 14c
    m0 = (vcc && m0); // 154
    cnd = m0; // 158
    m0 = true; // 158
    g1t = cnd;
    g1f = !cnd;
    if (g1t)
    {
        v10 = asuint(float(int(v0))); // 168
        v21 = asuint(float(int(v1))); // 16c
        v20 = uint(asfloat(v10)); // 180
        v16 = uint(asfloat(v21)); // 184
        v9 = asuint((0.5f + asfloat(v10))); // 188
        { float4 t = tex(e_0_680).Load(int3(int2(v16, v20), 0)); v31 = asuint(t.x); v32 = asuint(t.y); v33 = asuint(t.z); v34 = asuint(t.w); } // 190
        v3 = asuint(tex(e_0_3c0).Load(int3(int2(v16, v20), 0)).w); // 1b8
        { float4 t = tex(e_0_560).Load(int3(int2(v16, v20), 0)); v22 = asuint(t.x); v23 = asuint(t.z); v24 = asuint(t.w); } // 1c4
        v4 = asuint(tex(e_0_540).Load(int3(int2(v16, v20), 0)).x); // 1d4
        v11 = utex(e_0_320).Load(int3(int2(v16, v20), 0)).y; // 1e0
        { float4 t = tex(e_0_440).Load(int3(int2(v16, v20), 0)); v27 = asuint(t.y); v28 = asuint(t.z); v29 = asuint(t.w); } // 1ec
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 208
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 208
        { uint2 t = buf(e_1_120).Load2(b_1_120 + 64u); s16 = t.x; s17 = t.y; } // 210
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 218
        s3 = s56 & 0x2004u; // 224
        scc = s3 != 0u; // 224
        scc = s3 == 0x0u; // 22c
        m54 = scc; // 230
        s3 = s56 & 0x8u; // 234
        scc = s3 != 0u; // 234
        scc = s3 == 0x0u; // 238
        m56 = scc; // 23c
        v5 = asuint((255.0f * asfloat(v32))); // 244
        v6 = asuint((255.0f * asfloat(v33))); // 24c
        v7 = asuint((255.0f * asfloat(v34))); // 254
        v3 = asuint((255.0f * asfloat(v3))); // 260
        v5 = uint(asfloat(v5)); // 268
        v6 = uint(asfloat(v6)); // 26c
        v7 = uint(asfloat(v7)); // 270
        v18 = asuint((255.0f * asfloat(v24))); // 278
        v5 = (v6 << (0x8u & 31u)) | v5; // 280
        v19 = uint(asfloat(v18)); // 288
        v6 = (v7 << (0x10u & 31u)) | v5; // 28c
        v5 = 0xfffu & v5; // 294
        v6 = (v6 >> 12u) & 0xfffu; // 29c
        v5 = asuint(float(v5)); // 2a4
        v6 = asuint(float(v6)); // 2a8
        v7 = asuint(mad(0.0004884005f, asfloat(v5), -1.0f)); // 2ac
        v8 = asuint(mad(0.0004884005f, asfloat(v6), -1.0f)); // 2b8
        v5 = asuint((1.0f - abs(asfloat(v7)))); // 2c4
        v6 = asuint((0.5f + asfloat(v21))); // 2cc
        vcc = (0.0f <= asfloat(v8)); // 2d0
        v12 = asuint((asfloat(v5) - abs(asfloat(v8)))); // 2d4
        v5 = asuint(mul_leg(asfloat(s50), asfloat(v6))); // 2dc
        v6 = asuint(mul_leg(asfloat(s51), asfloat(v9))); // 2e0
        v13 = asuint(saturate((-asfloat(v12)))); // 2e4
        v9 = asuint(mad(asfloat(v5), 2.0f, -1.0f)); // 2ec
        v15 = asuint(mad(asfloat(v6), -2.0f, 1.0f)); // 2f4
        v14 = vcc ? asuint((-asfloat(v13))) : v13; // 2fc
        vcc = (0.0f <= asfloat(v7)); // 304
        v9 = asuint((asfloat(s16) + asfloat(v9))); // 308
        v8 = asuint((asfloat(v14) + asfloat(v8))); // 30c
        v13 = vcc ? asuint((-asfloat(v13))) : v13; // 310
        v14 = asuint((asfloat(s17) + asfloat(v15))); // 318
        v9 = asuint(mul_leg(asfloat(s11), asfloat(v9))); // 31c
        v7 = asuint((asfloat(v13) + asfloat(v7))); // 320
        v13 = asuint((asfloat(v8) * asfloat(v8))); // 324
        v14 = asuint(mul_leg(asfloat(s15), asfloat(v14))); // 328
        v15 = asuint(mul_leg(asfloat(s8), asfloat(v9))); // 32c
        v17 = asuint(mul_leg(asfloat(s9), asfloat(v9))); // 330
        v9 = asuint(mul_leg(asfloat(s10), asfloat(v9))); // 334
        v13 = asuint(mad(asfloat(v7), asfloat(v7), asfloat(v13))); // 338
        v15 = asuint(mad(asfloat(s12), asfloat(v14), asfloat(v15))); // 33c
        v17 = asuint(mad(asfloat(s13), asfloat(v14), asfloat(v17))); // 340
        v9 = asuint(mad(asfloat(s14), asfloat(v14), asfloat(v9))); // 344
        v13 = asuint(mad(asfloat(v12), asfloat(v12), asfloat(v13))); // 348
        v14 = asuint((255.0f * asfloat(v23))); // 34c
        v24 = asuint((asfloat(v15) - asfloat(s0))); // 354
        v15 = uint(asfloat(v3)); // 358
        v26 = asuint((asfloat(v17) - asfloat(s1))); // 35c
        v13 = asuint(rsqrt(asfloat(v13))); // 360
        v14 = uint(asfloat(v14)); // 364
        v25 = asuint((asfloat(v9) - asfloat(s2))); // 368
        v3 = 0x7fffffffu & v4; // 370
        v4 = 0x1fu & v15; // 378
        v15 = 0x0u; // 37c
        v23 = (v19 << (0x8u & 31u)) | v14; // 380
        m0 = true; // 388
        v9 = asuint(mul_leg(asfloat(v7), asfloat(v13))); // 38c
        v8 = asuint(mul_leg(asfloat(v8), asfloat(v13))); // 390
        v7 = asuint(mul_leg(asfloat(v13), asfloat(v12))); // 394
        if (0x0u != v4)
        {
            v15 = 0x1u; // 3a0
            m2 = true; // 3a4
            if (0x1u != v4)
            {
                v15 = 0x4u; // 3b0
                m8 = true; // 3b4
                if (0x2u != v4)
                {
                    v15 = 0x2u; // 3c0
                    m10 = true; // 3c4
                    if (0x3u != v4)
                    {
                        v15 = 0x40u; // 3d0
                        m12 = true; // 3d4
                        if (0x4u != v4)
                        {
                            v15 = 0x10u; // 3e0
                            m14 = true; // 3e4
                            if (0x5u != v4)
                            {
                                v15 = 0x80u; // 3f0
                                m16 = true; // 3f8
                                if (0x6u != v4)
                                {
                                    v15 = 0x8u; // 404
                                    m18 = true; // 408
                                    if (0x7u != v4)
                                    {
                                        v15 = 0x1000u; // 414
                                        m20 = true; // 41c
                                        if (0x8u != v4)
                                        {
                                            v15 = 0x200u; // 428
                                            m22 = true; // 430
                                            if (0x9u != v4)
                                            {
                                                v15 = 0x4000u; // 43c
                                                m24 = true; // 444
                                                if (0xau != v4)
                                                {
                                                    v15 = 0x8000u; // 450
                                                    m26 = true; // 458
                                                    if (0xbu != v4)
                                                    {
                                                        v15 = 0x18000u; // 464
                                                        m28 = true; // 46c
                                                        if (0xcu != v4)
                                                        {
                                                            v15 = 0x40000u; // 478
                                                            m30 = true; // 480
                                                            if (0x1cu != v4)
                                                            {
                                                                v15 = 0x2020u; // 48c
                                                                m32 = true; // 494
                                                                if (0x1du != v4)
                                                                {
                                                                    v15 = 0x5u; // 4a0
                                                                    m34 = true; // 4a4
                                                                    if (0xdu != v4)
                                                                    {
                                                                        v15 = 0x8001u; // 4b0
                                                                        m40 = true; // 4b8
                                                                        if (0xeu != v4)
                                                                        {
                                                                            v15 = 0x18001u; // 4c4
                                                                            m42 = true; // 4cc
                                                                            if (0xfu != v4)
                                                                            {
                                                                                v15 = 0x3u; // 4d8
                                                                                m44 = true; // 4dc
                                                                                if (0x10u != v4)
                                                                                {
                                                                                    v15 = 0x1001u; // 4e8
                                                                                    m46 = true; // 4f0
                                                                                    if (0x11u != v4)
                                                                                    {
                                                                                        v15 = 0xcu; // 4fc
                                                                                        m58 = true; // 500
                                                                                        if (0x12u != v4)
                                                                                        {
                                                                                            v15 = 0x2cu; // 50c
                                                                                            m60 = true; // 510
                                                                                            if (0x13u != v4)
                                                                                            {
                                                                                                v15 = 0xau; // 51c
                                                                                                m62 = true; // 520
                                                                                                if (0x14u != v4)
                                                                                                {
                                                                                                    v15 = 0x422u; // 52c
                                                                                                    m64 = true; // 534
                                                                                                    if (0x15u != v4)
                                                                                                    {
                                                                                                        v15 = 0x622u; // 540
                                                                                                        m66 = true; // 548
                                                                                                        if (0x16u != v4)
                                                                                                        {
                                                                                                            v15 = 0x240u; // 554
                                                                                                            m68 = true; // 55c
                                                                                                            if (0x17u != v4)
                                                                                                            {
                                                                                                                v15 = 0x8040u; // 568
                                                                                                                m70 = true; // 570
                                                                                                                if (0x18u != v4)
                                                                                                                {
                                                                                                                    v15 = 0x8200u; // 578
                                                                                                                    m72 = true; // 580
                                                                                                                    if (0x19u != v4)
                                                                                                                    {
                                                                                                                        vcc = (0x1bu == v4); // 588
                                                                                                                        v12 = vcc ? 0x21010u : 0x0u; // 58c
                                                                                                                        vcc = (0x1au != v4); // 598
                                                                                                                        v15 = vcc ? v12 : 0x21000u; // 59c
                                                                                                                    }
                                                                                                                    else
                                                                                                                    {
                                                                                                                        vcc = false; // 588
                                                                                                                        vcc = false; // 598
                                                                                                                    }
                                                                                                                }
                                                                                                                else
                                                                                                                {
                                                                                                                    m72 = false; // 580
                                                                                                                    vcc = false; // 588
                                                                                                                    vcc = false; // 598
                                                                                                                }
                                                                                                            }
                                                                                                        }
                                                                                                    }
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        v12 = asuint(float(int(v16))); // 5a8
        v13 = asuint((asfloat(s48) + -1.0f)); // 5ac
        v14 = asuint((asfloat(s49) + -1.0f)); // 5bc
        v32 = v29; // 5d0
        vcc = (asfloat(v12) == asfloat(v13)); // 5d4
        v13 = uint(int(asfloat(v13))); // 5d8
        v18 = uint(int(asfloat(v14))); // 5dc
        v12 = asuint(((asfloat(v12) + 0.5f) * 2.0f)); // 5e0
        v31 = asuint((1.0f - asfloat(v31))); // 5e8
        v17 = vcc ? 0xffffffffu : 0x1u; // 5ec
        v30 = med3_i(v20, 0x0u, v18); // 5f4
        v12 = asuint(mad(asfloat(v12), asfloat(s50), -1.0f)); // 5fc
        v19 = v17 + v16; // 604
        v19 = med3_i(v19, 0x0u, v13); // 608
        v13 = med3_i(v16, 0x0u, v13); // 610
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 8u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 61c
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 24u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 61c
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 40u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 624
        v19 = asuint(tex(e_0_540).Load(int3(int2(v19, v30), 0)).x); // 62c
        v30 = asuint(float(int(v20))); // 638
        vcc = (asfloat(v30) == asfloat(v14)); // 63c
        v33 = vcc ? 0xffffffffu : 0x1u; // 640
        v14 = v33 + v20; // 648
        vcc = (v17 != v33); // 64c
        v14 = med3_i(v14, 0x0u, v18); // 650
        v18 = asuint(tex(e_0_540).Load(int3(int2(v13, v14), 0)).x); // 658
        v13 = asuint(((asfloat(v30) + 0.5f) * 2.0f)); // 660
        v14 = asuint((float(int(v33)) * 2.0f)); // 668
        v30 = asuint((asfloat(s25) + 1.0f)); // 674
        v33 = vcc ? 0xbf800000u : 0x3f800000u; // 67c
        v13 = asuint(mad((-asfloat(v13)), asfloat(s51), 1.0f)); // 684
        v3 = asuint((asfloat(v30) - asfloat(v3))); // 68c
        v34 = asuint(mad(asfloat(s27), asfloat(v13), asfloat(s28))); // 690
        v35 = asuint(mad(asfloat(s30), asfloat(v13), asfloat(s31))); // 698
        v36 = asuint(mad(asfloat(v13), asfloat(s1), asfloat(s2))); // 6a0
        v13 = asuint(mad((-asfloat(v14)), asfloat(s51), asfloat(v13))); // 6a8
        v14 = asuint((float(int(v17)) * 2.0f)); // 6b0
        v3 = asuint((1.0f / asfloat(v3))); // 6b8
        v37 = asuint(mad(asfloat(s27), asfloat(v13), asfloat(s28))); // 6bc
        v38 = asuint(mad(asfloat(s30), asfloat(v13), asfloat(s31))); // 6c4
        v39 = asuint(mad(asfloat(v13), asfloat(s1), asfloat(s2))); // 6cc
        v14 = asuint(mad(asfloat(v14), asfloat(s50), asfloat(v12))); // 6d4
        v37 = asuint(mad(asfloat(s26), asfloat(v12), asfloat(v37))); // 6dc
        v38 = asuint(mad(asfloat(s29), asfloat(v12), asfloat(v38))); // 6e0
        v39 = asuint(mad(asfloat(s0), asfloat(v12), asfloat(v39))); // 6e4
        v3 = asuint(mul_leg(asfloat(s24), asfloat(v3))); // 6e8
        v34 = asuint(mad(asfloat(s26), asfloat(v14), asfloat(v34))); // 6ec
        v35 = asuint(mad(asfloat(s29), asfloat(v14), asfloat(v35))); // 6f0
        v36 = asuint(mad(asfloat(s0), asfloat(v14), asfloat(v36))); // 6f4
        m26 = true; // 6f8
        v13 = asuint(mul_leg(asfloat(v3), asfloat(v24))); // 6fc
        v14 = asuint(mul_leg(asfloat(v3), asfloat(v25))); // 700
        v12 = asuint((asfloat(v30) - abs(asfloat(v19)))); // 708
        v12 = asuint((1.0f / asfloat(v12))); // 710
        v19 = asuint(mul_leg(asfloat(s24), asfloat(v12))); // 714
        v12 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 718
        v34 = asuint(mad(asfloat(v34), asfloat(v19), (-asfloat(v13)))); // 71c
        v35 = asuint(mad(asfloat(v35), asfloat(v19), (-asfloat(v12)))); // 724
        v19 = asuint(mad(asfloat(v36), asfloat(v19), (-asfloat(v14)))); // 72c
        v18 = asuint((asfloat(v30) - abs(asfloat(v18)))); // 738
        v18 = asuint((1.0f / asfloat(v18))); // 740
        v18 = asuint(mul_leg(asfloat(s24), asfloat(v18))); // 744
        v36 = asuint(mad(asfloat(v39), asfloat(v18), (-asfloat(v14)))); // 748
        v37 = asuint(mad(asfloat(v37), asfloat(v18), (-asfloat(v13)))); // 750
        v18 = asuint(mad(asfloat(v38), asfloat(v18), (-asfloat(v12)))); // 758
        v38 = asuint(mul_leg(asfloat(v36), asfloat(v35))); // 760
        v38 = asuint(mad(asfloat(v18), asfloat(v19), (-asfloat(v38)))); // 764
        v19 = asuint(mul_leg(asfloat(v37), asfloat(v19))); // 76c
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v34))); // 770
        v19 = asuint(mad(asfloat(v36), asfloat(v34), (-asfloat(v19)))); // 774
        v18 = asuint(mad(asfloat(v37), asfloat(v35), (-asfloat(v18)))); // 77c
        v35 = 0x80u & v15; // 784
        v17 = asuint((asfloat(v19) * asfloat(v19))); // 78c
        v17 = asuint(mad(asfloat(v38), asfloat(v38), asfloat(v17))); // 790
        v17 = asuint(mad(asfloat(v18), asfloat(v18), asfloat(v17))); // 794
        v17 = asuint(rsqrt(asfloat(v17))); // 798
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v33))); // 79c
        v19 = asuint(mul_leg(asfloat(v17), asfloat(v19))); // 7a0
        v33 = asuint(mul_leg(asfloat(v17), asfloat(v38))); // 7a4
        v18 = asuint(mul_leg(asfloat(v17), asfloat(v18))); // 7a8
        v34 = asuint((asfloat(v19) * asfloat(v19))); // 7ac
        v34 = asuint(mad(asfloat(v33), asfloat(v33), asfloat(v34))); // 7b0
        v34 = asuint(mad(asfloat(v18), asfloat(v18), asfloat(v34))); // 7b4
        v34 = asuint(rsqrt(asfloat(v34))); // 7b8
        v17 = asuint(mul_leg(asfloat(v33), asfloat(v34))); // 7bc
        v19 = asuint(mul_leg(asfloat(v19), asfloat(v34))); // 7c0
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v34))); // 7c4
        if (0x0u == v35)
        {
            v33 = 0x2400u & v15; // 7d0
            m28 = true; // 7d8
            if (0x0u == v33)
            {
                v27 = 0x5u & v15; // 7e4
                v22 = 0x0u; // 7e8
                m8 = true; // 7ec
                if (0x5u != v27)
                {
                    v22 = 0x8001u & v15; // 7f8
                    v27 = 0x3u & v15; // 800
                    v28 = 0x1001u & v15; // 804
                    m2 = (0x8001u == v22); // 80c
                    vcc = (0x3u == v27); // 818
                    m0 = (0x1001u == v28); // 81c
                    v22 = 0x0u; // 828
                    m2 = (m2 || vcc); // 82c
                    m0 = (m0 || m2); // 830
                    m0 = !m0; // 834
                    m2 = true; // 838
                    if (m0)
                    {
                        v22 = 0xcu & v15; // 840
                        m10 = true; // 844
                        if (0xcu == v22)
                        {
                            v4 = 0x10u | v15; // 84c
                            vcc = (0.0f < asfloat(v29)); // 850
                            v4 = vcc ? v4 : v15; // 854
                        }
                        else
                        {
                            vcc = false; // 850
                            v22 = 0xau & v15; // 860
                            m12 = true; // 864
                            if (0xau == v22)
                            {
                                v4 = 0x10u | v15; // 86c
                                vcc = (0.0f < asfloat(v29)); // 870
                                v4 = vcc ? v4 : v15; // 874
                            }
                            else
                            {
                                vcc = false; // 870
                                v27 = 0x8040u & v15; // 880
                                v22 = 0x0u; // 888
                                m14 = true; // 88c
                                if (0x8040u != v27)
                                {
                                    v22 = 0x1000u & v15; // 89c
                                    m16 = true; // 8a4
                                    if (0x0u == v22)
                                    {
                                        v22 = 0x10u & v15; // 8b0
                                        m18 = true; // 8b4
                                        if (0x0u == v22)
                                        {
                                            v27 = 0x4201u & v15; // 8c0
                                            v22 = 0x0u; // 8c8
                                            v4 = v15; // 8cc
                                            m20 = true; // 8d0
                                            if (0x0u == v27)
                                            {
                                                vcc = (0x0u != v15); // 8d8
                                                m0 = (0.0f < asfloat(v29)); // 8dc
                                                v4 = 0x10u | v15; // 8e4
                                                vcc = (m0 && vcc); // 8e8
                                                v22 = vcc ? v29 : 0x0u; // 8ec
                                                v4 = vcc ? v4 : v15; // 8f0
                                            }
                                            else
                                            {
                                                vcc = false; // 8d8
                                                m0 = false; // 8dc
                                                vcc = false; // 8e8
                                            }
                                        }
                                        else
                                        {
                                            m0 = true; // 900
                                            if (0x1bu == v4)
                                            {
                                                v4 = asuint((255.0f * asfloat(v29))); // 908
                                                v4 = uint(asfloat(v4)); // 910
                                                v4 = (v4 >> 4u) & 0xfu; // 914
                                                v4 = asuint(float(v4 & 0xffu)); // 91c
                                                v32 = asuint((0.06666667f * asfloat(v4))); // 920
                                            }
                                            v4 = v15; // 92c
                                            v22 = v32; // 930
                                        }
                                    }
                                    else
                                    {
                                        v4 = 0x20010u & v15; // 940
                                        v22 = 0x0u; // 948
                                        m0 = true; // 94c
                                        if (0x20010u == v4)
                                        {
                                            v4 = asuint((255.0f * asfloat(v29))); // 958
                                            v4 = uint(asfloat(v4)); // 960
                                            v4 = (v4 >> 4u) & 0xfu; // 964
                                            v4 = asuint(float(v4 & 0xffu)); // 96c
                                            v22 = asuint((0.06666667f * asfloat(v4))); // 970
                                        }
                                        v4 = v15; // 97c
                                    }
                                    v15 = v4; // 984
                                }
                                v4 = v15; // 98c
                                v32 = v22; // 990
                            }
                        }
                        v15 = v4; // 998
                        v22 = v32; // 99c
                    }
                }
            }
            else
            {
                v4 = asuint(float(v20)); // 9c4
                v29 = asuint(float(v16)); // 9c8
                v40 = 0x2000u & v15; // 9cc
                v29 = asuint(mad(asfloat(s48), asfloat(v4), asfloat(v29))); // 9d4
                v4 = uint(asfloat(v29)); // 9d8
                v29 = v4 >> (0x5u & 31u); // 9dc
                v4 = 0x1u << (v4 & 31u); // 9e0
                { float4 t = tex(e_0_480).Load(int3(int2(v16, v20), 0)); v32 = asuint(t.x); v33 = asuint(t.y); v34 = asuint(t.z); v35 = asuint(t.w); } // 9ec
                m20 = true; // 9fc
                v41 = typed(e_0_a0, v29); // a00
                { float4 t = tex(e_0_740).Load(int3(int2(v16, v20), 0)); v36 = asuint(t.x); v37 = asuint(t.y); v38 = asuint(t.z); v39 = asuint(t.w); } // a08
                v29 = asuint((255.0f * asfloat(v32))); // a18
                v32 = asuint((255.0f * asfloat(v33))); // a20
                v33 = asuint((255.0f * asfloat(v34))); // a28
                v4 = v4 & v41; // a34
                v29 = uint(asfloat(v29)); // a38
                v32 = uint(asfloat(v32)); // a3c
                v33 = uint(asfloat(v33)); // a40
                v29 = (v32 << (0x8u & 31u)) | v29; // a44
                v32 = (v33 << (0x10u & 31u)) | v29; // a4c
                v29 = 0xfffu & v29; // a54
                v32 = (v32 >> 12u) & 0xfffu; // a5c
                v29 = asuint(float(v29)); // a64
                v32 = asuint(float(v32)); // a68
                v29 = asuint(mad(0.0004884005f, asfloat(v29), -1.0f)); // a6c
                v32 = asuint(mad(0.0004884005f, asfloat(v32), -1.0f)); // a78
                v33 = asuint((1.0f - abs(asfloat(v29)))); // a84
                vcc = (0.0f <= asfloat(v32)); // a8c
                v42 = asuint((asfloat(v33) - abs(asfloat(v32)))); // a90
                v33 = asuint(saturate((-asfloat(v42)))); // a98
                v34 = vcc ? asuint((-asfloat(v33))) : v33; // aa0
                vcc = (0.0f <= asfloat(v29)); // aa8
                v32 = asuint((asfloat(v34) + asfloat(v32))); // aac
                v33 = vcc ? asuint((-asfloat(v33))) : v33; // ab0
                v34 = asuint((1.0f - asfloat(v35))); // ab8
                v29 = asuint((asfloat(v33) + asfloat(v29))); // abc
                v33 = asuint((asfloat(v32) * asfloat(v32))); // ac0
                v33 = asuint(mad(asfloat(v29), asfloat(v29), asfloat(v33))); // ac4
                v33 = asuint(mad(asfloat(v42), asfloat(v42), asfloat(v33))); // ac8
                v43 = asuint(rsqrt(asfloat(v33))); // acc
                v33 = asuint(mul_leg(asfloat(v29), asfloat(v43))); // ad0
                v32 = asuint(mul_leg(asfloat(v32), asfloat(v43))); // ad4
                v29 = asuint(mul_leg(asfloat(v43), asfloat(v42))); // ad8
                if (0x0u == v40)
                {
                    v35 = v15 >> (0xau & 31u); // ae4
                    v40 = 0x0u; // ae8
                    m22 = true; // aec
                    v39 = 0x1u & v35; // af4
                    v35 = 0x0u; // af8
                    if (0x1u == v39)
                    {
                        v22 = asuint((255.0f * asfloat(v22))); // b04
                        v42 = 0x0u; // b14
                        v44 = 0x3f800000u; // b18
                        v47 = v7; // b1c
                        v35 = uint(asfloat(v22)); // b20
                        v22 = asuint((255.0f * asfloat(v36))); // b24
                        v36 = asuint((255.0f * asfloat(v37))); // b2c
                        v41 = v44; // b34
                        v40 = v42; // b38
                        v35 = (v35 >> 6u) & 0x1u; // b3c
                        v22 = uint(asfloat(v22)); // b44
                        v37 = uint(asfloat(v36)); // b48
                        v39 = v42; // b4c
                        v45 = v42; // b50
                        v43 = v42; // b54
                        v46 = v44; // b58
                        v36 = v37 << (0x8u & 31u); // b5c
                        v48 = v8; // b60
                        v49 = v9; // b64
                        m30 = true; // b68
                        v36 = (v36 & 0x700u) | v22; // b6c
                        v22 = 0x8u & v37; // b78
                        v37 = v42; // b7c
                        vcc = (0x0u == v22); // b80
                        v22 = vcc ? v38 : 0x0u; // b84
                        if (0x7ffu != v36)
                        {
                            v47 = v7; // b9c
                            v48 = v8; // ba0
                            v49 = v9; // ba4
                            m32 = true; // ba8
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v36 * 32u + 0u)); v50 = t.x; v51 = t.y; v52 = t.z; } // bb0
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v36 * 32u + 12u)); v39 = t.x; v40 = t.y; v41 = t.z; } // bb8
                            v37 = asuint(mul_leg(asfloat(v51), asfloat(v40))); // bc4
                            v37 = asuint(mad(asfloat(v50), asfloat(v39), asfloat(v37))); // bc8
                            v37 = asuint(mad(asfloat(v52), asfloat(v41), asfloat(v37))); // bcc
                            v42 = asuint(mad(asfloat(v40), (-asfloat(v37)), asfloat(v51))); // bd0
                            v44 = asuint(mad(asfloat(v39), (-asfloat(v37)), asfloat(v50))); // bd8
                            v37 = asuint(mad(asfloat(v41), (-asfloat(v37)), asfloat(v52))); // be0
                            v43 = asuint((asfloat(v42) * asfloat(v42))); // be8
                            v43 = asuint(mad(asfloat(v44), asfloat(v44), asfloat(v43))); // bec
                            v43 = asuint(mad(asfloat(v37), asfloat(v37), asfloat(v43))); // bf0
                            v45 = asuint(rsqrt(asfloat(v43))); // bf4
                            v46 = asuint(mul_leg(asfloat(v44), asfloat(v45))); // bf8
                            v44 = asuint(mul_leg(asfloat(v41), asfloat(v50))); // bfc
                            v43 = asuint(mul_leg(asfloat(v42), asfloat(v45))); // c00
                            v42 = asuint(mul_leg(asfloat(v40), asfloat(v52))); // c04
                            v37 = asuint(mul_leg(asfloat(v37), asfloat(v45))); // c08
                            v44 = asuint(mad(asfloat(v39), asfloat(v52), (-asfloat(v44)))); // c0c
                            v42 = asuint(mad(asfloat(v41), asfloat(v51), (-asfloat(v42)))); // c14
                            v51 = asuint(mul_leg(asfloat(v39), asfloat(v51))); // c1c
                            v45 = asuint((asfloat(v44) * asfloat(v44))); // c20
                            v50 = asuint(mad(asfloat(v40), asfloat(v50), (-asfloat(v51)))); // c24
                            v45 = asuint(mad(asfloat(v42), asfloat(v42), asfloat(v45))); // c2c
                            v45 = asuint(mad(asfloat(v50), asfloat(v50), asfloat(v45))); // c30
                            v51 = asuint(rsqrt(asfloat(v45))); // c34
                            v45 = asuint(mul_leg(asfloat(v42), asfloat(v51))); // c38
                            v44 = asuint(mul_leg(asfloat(v44), asfloat(v51))); // c3c
                            v42 = asuint(mul_leg(asfloat(v50), asfloat(v51))); // c40
                            if (1.0f > asfloat(v38))
                            {
                                { uint2 t = buf(e_0_840).Load2(b_0_840 + 56u); s34 = t.x; s35 = t.y; } // c4c
                                s0 = 0x0u; // c5c
                                s1 = 0xc00000u; // c60
                                s2 = 0x18500000u; // c68
                                s3 = 0x0u; // c70
                                v38 = asuint((1.0f - asfloat(v38))); // c74
                                v47 = asuint(mul_leg(asfloat(s35), asfloat(v27))); // c7c
                                v48 = asuint(mul_leg(asfloat(s35), asfloat(v28))); // c80
                                { float4 t = tex(e_0_2c0).SampleLevel(samp_0, float2(asfloat(v47), asfloat(v48)), 0.0f); v47 = asuint(t.x); v48 = asuint(t.y); } // c84
                                v48 = asuint(mad(asfloat(v48), 2.0f, -1.0f)); // c94
                                v47 = asuint(mad(asfloat(v47), 2.0f, -1.0f)); // c9c
                                v48 = asuint(mul_leg(asfloat(s34), asfloat(v48))); // ca4
                                v47 = asuint(mul_leg(asfloat(s34), asfloat(v47))); // ca8
                                v49 = asuint(mul_leg(asfloat(v48), asfloat(v44))); // cac
                                v50 = asuint(mul_leg(asfloat(v48), asfloat(v45))); // cb0
                                v48 = asuint(mul_leg(asfloat(v48), asfloat(v42))); // cb4
                                v49 = asuint(mad(asfloat(v47), asfloat(v43), asfloat(v49))); // cb8
                                v50 = asuint(mad(asfloat(v47), asfloat(v46), asfloat(v50))); // cbc
                                v48 = asuint(mad(asfloat(v47), asfloat(v37), asfloat(v48))); // cc0
                                v51 = asuint(mad(asfloat(v49), asfloat(v38), asfloat(v8))); // cc4
                                v47 = asuint(mad(asfloat(v50), asfloat(v38), asfloat(v9))); // ccc
                                v38 = asuint(mad(asfloat(v48), asfloat(v38), asfloat(v7))); // cd4
                                v49 = asuint((asfloat(v51) * asfloat(v51))); // cdc
                                v49 = asuint(mad(asfloat(v47), asfloat(v47), asfloat(v49))); // ce0
                                v49 = asuint(mad(asfloat(v38), asfloat(v38), asfloat(v49))); // ce4
                                v50 = asuint(rsqrt(asfloat(v49))); // ce8
                                v49 = asuint(mul_leg(asfloat(v47), asfloat(v50))); // cec
                                v48 = asuint(mul_leg(asfloat(v51), asfloat(v50))); // cf0
                                v47 = asuint(mul_leg(asfloat(v38), asfloat(v50))); // cf4
                            }
                        }
                        v32 = asuint((asfloat(v32) - asfloat(v48))); // cfc
                        v33 = asuint((asfloat(v33) - asfloat(v49))); // d00
                        v29 = asuint((asfloat(v29) - asfloat(v47))); // d04
                        vcc = (0x7ffu != v36); // d08
                        m0 = (0.019607844f < asfloat(v22)); // d10
                        v48 = asuint(mad(asfloat(v32), asfloat(v34), asfloat(v48))); // d1c
                        v49 = asuint(mad(asfloat(v33), asfloat(v34), asfloat(v49))); // d20
                        v47 = asuint(mad(asfloat(v29), asfloat(v34), asfloat(v47))); // d24
                        v36 = 0x1u | v15; // d28
                        m0 = (m0 && vcc); // d2c
                        v32 = asuint((asfloat(v48) * asfloat(v48))); // d30
                        v32 = asuint(mad(asfloat(v49), asfloat(v49), asfloat(v32))); // d34
                        v32 = asuint(mad(asfloat(v47), asfloat(v47), asfloat(v32))); // d38
                        v29 = asuint(rsqrt(asfloat(v32))); // d3c
                        v33 = asuint(mul_leg(asfloat(v29), asfloat(v49))); // d40
                        v32 = asuint(mul_leg(asfloat(v29), asfloat(v48))); // d44
                        v29 = asuint(mul_leg(asfloat(v29), asfloat(v47))); // d48
                        m8 = true; // d4c
                        if (m0)
                        {
                            v28 = asuint(mad(asfloat(v28), 2.0f, -1.0f)); // d54
                            v27 = asuint(mad(asfloat(v27), 2.0f, -1.0f)); // d5c
                            { uint4 t = buf(e_0_840).Load4(b_0_840 + 80u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // d68
                            v36 = 0x805u | v15; // d70
                            s10 = buf(e_0_840).Load(b_0_840 + 64u); // d78
                            v31 = asuint((asfloat(v28) * asfloat(v28))); // d80
                            v38 = asuint(mul_leg(asfloat(v43), asfloat(v27))); // d84
                            v15 = asuint(mul_leg(asfloat(v46), asfloat(v27))); // d88
                            v31 = asuint(mad(asfloat(v27), asfloat(v27), asfloat(v31))); // d8c
                            v38 = asuint(mad(asfloat(v44), asfloat(v28), asfloat(v38))); // d90
                            v27 = asuint(mul_leg(asfloat(v37), asfloat(v27))); // d94
                            v15 = asuint(mad(asfloat(v45), asfloat(v28), asfloat(v15))); // d98
                            v31 = asuint(sqrt(asfloat(v31))); // d9c
                            v43 = asuint((asfloat(v38) * asfloat(v38))); // da0
                            v27 = asuint(mad(asfloat(v42), asfloat(v28), asfloat(v27))); // da4
                            v43 = asuint(mad(asfloat(v15), asfloat(v15), asfloat(v43))); // da8
                            v31 = asuint(saturate(mul_leg(asfloat(s0), asfloat(v31)))); // db0
                            v43 = asuint(mad(asfloat(v27), asfloat(v27), asfloat(v43))); // db8
                            v31 = asuint(log2(asfloat(v31))); // dbc
                            v28 = asuint(rsqrt(asfloat(v43))); // dc0
                            v31 = asuint(mul_leg(asfloat(s2), asfloat(v31))); // dc4
                            v15 = asuint(mad((-asfloat(v15)), asfloat(v28), (-asfloat(v39)))); // dc8
                            v31 = asuint(exp2(asfloat(v31))); // dd0
                            v27 = asuint(mad((-asfloat(v27)), asfloat(v28), (-asfloat(v41)))); // dd4
                            v37 = asuint(mul_leg(asfloat(s1), asfloat(v15))); // ddc
                            v39 = asuint(mad(asfloat(s1), asfloat(v15), asfloat(v39))); // de0
                            v15 = asuint(mad((-asfloat(v38)), asfloat(v28), (-asfloat(v40)))); // de4
                            v28 = asuint(mul_leg(asfloat(s1), asfloat(v27))); // dec
                            v41 = asuint(mad(asfloat(s1), asfloat(v27), asfloat(v41))); // df0
                            v39 = asuint(mad((-asfloat(v31)), asfloat(v37), asfloat(v39))); // df4
                            v37 = asuint(mul_leg(asfloat(s1), asfloat(v15))); // dfc
                            v40 = asuint(mad(asfloat(s1), asfloat(v15), asfloat(v40))); // e00
                            v41 = asuint(mad((-asfloat(v31)), asfloat(v28), asfloat(v41))); // e04
                            v40 = asuint(mad((-asfloat(v31)), asfloat(v37), asfloat(v40))); // e0c
                            v31 = s10; // e14
                            v15 = asuint((asfloat(v40) * asfloat(v40))); // e18
                            v15 = asuint(mad(asfloat(v39), asfloat(v39), asfloat(v15))); // e1c
                            v15 = asuint(mad(asfloat(v41), asfloat(v41), asfloat(v15))); // e20
                            v15 = asuint(rsqrt(asfloat(v15))); // e24
                            v27 = asuint(mad(asfloat(v39), asfloat(v15), (-asfloat(v9)))); // e28
                            v9 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v9))); // e30
                            v27 = asuint(mad(asfloat(v40), asfloat(v15), (-asfloat(v8)))); // e34
                            v15 = asuint(mad(asfloat(v41), asfloat(v15), (-asfloat(v7)))); // e3c
                            v8 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v8))); // e44
                            v7 = asuint(mad(asfloat(v15), asfloat(v22), asfloat(v7))); // e48
                            v27 = asuint((asfloat(v8) * asfloat(v8))); // e4c
                            v27 = asuint(mad(asfloat(v9), asfloat(v9), asfloat(v27))); // e50
                            v27 = asuint(mad(asfloat(v7), asfloat(v7), asfloat(v27))); // e54
                            v22 = asuint(rsqrt(asfloat(v27))); // e58
                            v9 = asuint(mul_leg(asfloat(v9), asfloat(v22))); // e5c
                            v8 = asuint(mul_leg(asfloat(v8), asfloat(v22))); // e60
                            v7 = asuint(mul_leg(asfloat(v7), asfloat(v22))); // e64
                        }
                        v40 = v34; // e6c
                        v15 = v36; // e70
                    }
                    v22 = 0x0u; // e78
                }
                else
                {
                    v27 = asuint((255.0f * asfloat(v36))); // e88
                    vcc = (0x0u != v4); // e90
                    v15 = 0x10u | v15; // e94
                    v35 = 0x0u; // e98
                    m0 = true; // e9c
                    v28 = uint(asfloat(v27)); // ea0
                    v27 = vcc ? v34 : 0x0u; // ea4
                    v28 = (v28 & 0x80u) | v4; // ea8
                    if (0x0u != v28)
                    {
                        v22 = asuint((255.0f * asfloat(v22))); // eb8
                        v22 = uint(asfloat(v22)); // ec0
                        v35 = (v22 >> 6u) & 0x1u; // ec4
                    }
                    v40 = 0x0u; // ed0
                    m0 = true; // ed4
                    if (vcc)
                    {
                        v22 = asuint((asfloat(v32) - asfloat(v8))); // edc
                        v28 = asuint((asfloat(v33) - asfloat(v9))); // ee0
                        v29 = asuint((asfloat(v29) - asfloat(v7))); // ee4
                        v40 = v34; // ee8
                        v22 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v8))); // eec
                        v28 = asuint(mad(asfloat(v27), asfloat(v28), asfloat(v9))); // ef4
                        v27 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v7))); // efc
                        v32 = asuint((asfloat(v22) * asfloat(v22))); // f04
                        v32 = asuint(mad(asfloat(v28), asfloat(v28), asfloat(v32))); // f08
                        v32 = asuint(mad(asfloat(v27), asfloat(v27), asfloat(v32))); // f0c
                        v29 = asuint(rsqrt(asfloat(v32))); // f10
                        v33 = asuint(mul_leg(asfloat(v29), asfloat(v28))); // f14
                        v32 = asuint(mul_leg(asfloat(v29), asfloat(v22))); // f18
                        v29 = asuint(mul_leg(asfloat(v29), asfloat(v27))); // f1c
                    }
                    v22 = v39; // f24
                }
                v4 = (v15 & 0x400u) | v4; // f2c
                m0 = (0x0u != v35); // f38
                vcc = (0x0u != v4); // f40
                m0 = (vcc && m0); // f44
                cnd = m0; // f48
                m0 = true; // f48
                if (cnd)
                {
                    v4 = asuint((asfloat(v32) - asfloat(v8))); // f50
                    v27 = asuint((asfloat(v33) - asfloat(v9))); // f54
                    v8 = asuint(mad(asfloat(v40), asfloat(v4), asfloat(v8))); // f58
                    v4 = asuint((asfloat(v29) - asfloat(v7))); // f5c
                    v9 = asuint(mad(asfloat(v40), asfloat(v27), asfloat(v9))); // f60
                    v27 = asuint((asfloat(v8) * asfloat(v8))); // f64
                    v7 = asuint(mad(asfloat(v40), asfloat(v4), asfloat(v7))); // f68
                    v27 = asuint(mad(asfloat(v9), asfloat(v9), asfloat(v27))); // f6c
                    v27 = asuint(mad(asfloat(v7), asfloat(v7), asfloat(v27))); // f70
                    v4 = asuint(rsqrt(asfloat(v27))); // f74
                    v9 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // f78
                    v8 = asuint(mul_leg(asfloat(v4), asfloat(v8))); // f7c
                    v7 = asuint(mul_leg(asfloat(v4), asfloat(v7))); // f80
                }
            }
            v32 = v22; // f88
        }
        v22 = 0x7u & v11; // f90
        m26 = true; // f94
        g2t = (0x7u == v22);
        g2f = !((0x7u == v22));
    }
    if (g2t)
    {
        v27 = 0x0u; // f9c
        v4 = v27; // fa0
        v3 = v27; // fa4
    }
    if (g2f)
    {
        v4 = 0x490u & v15; // fc0
        m50 = true; // fc8
        g3t = (0x0u == v4);
        g3f = !((0x0u == v4));
    }
    if (g3t)
    {
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // fd8
        v27 = 0x0u; // fe0
        m58 = true; // fe4
        v4 = asuint(mul_leg(asfloat(s1), asfloat(v8))); // fec
        v4 = asuint(mad(asfloat(v9), (-asfloat(s0)), (-asfloat(v4)))); // ff0
        v4 = asuint(mad((-asfloat(v7)), asfloat(s2), asfloat(v4))); // ff8
        v28 = asuint((0.01f + asfloat(v4))); // 1000
        v4 = v27; // 1008
        g4t = (0.0f <= asfloat(v28));
    }
    if (g4t)
    {
        v27 = asuint(tex(e_0_4a0).Load(int3(int2(v16, v20), 0)).x); // 1020
        v28 = v15 >> (0x6u & 31u); // 102c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 1030
        s25 = buf(e_1_120).Load(b_1_120 + 280u); // 1038
        vcc = (0.0f == asfloat(v31)); // 1040
        v4 = 0x3f800000u; // 1044
        v28 = 0x1u & v28; // 1048
        m0 = (0x1u == v28); // 104c
        vcc = (vcc && m0); // 1054
        s2 = s25 >> 0x1u; // 105c
        s2 = 0x1u & s2; // 1060
        scc = s2 != 0u; // 1060
        scc = s2 == 0x1u; // 1064
        m20 = scc; // 1068
        v27 = asuint((asfloat(v30) - asfloat(v27))); // 1070
        v27 = asuint((1.0f / asfloat(v27))); // 1074
        v27 = asuint(mul_leg(asfloat(s24), asfloat(v27))); // 1078
        v27 = vcc ? v27 : v3; // 107c
        vcc = !m56; // 1080
        v28 = asuint((-75.0f + asfloat(v27))); // 1084
        v28 = asuint(saturate((0.1f * asfloat(v28)))); // 108c
        v28 = m20 ? v28 : 0x3f800000u; // 1098
        if (vcc)
        {
            v4 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(s44))); // 10b4
            v26 = asuint(mad(asfloat(v27), asfloat(v26), asfloat(s45))); // 10bc
            v25 = asuint(mad(asfloat(v27), asfloat(v25), asfloat(s46))); // 10c4
            v24 = 0x0u; // 10cc
            v31 = 0x3f800000u; // 10d0
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s22 = t.x; s23 = t.y; } // 10d8
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10e0
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10e0
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10e8
            v29 = asuint(mul_leg(asfloat(s8), asfloat(v4))); // 10f4
            v30 = asuint(mul_leg(asfloat(s12), asfloat(v4))); // 10f8
            v4 = asuint(mul_leg(asfloat(s16), asfloat(v4))); // 10fc
            v29 = asuint(mad(asfloat(s9), asfloat(v26), asfloat(v29))); // 1100
            v30 = asuint(mad(asfloat(s13), asfloat(v26), asfloat(v30))); // 1104
            v4 = asuint(mad(asfloat(s17), asfloat(v26), asfloat(v4))); // 1108
            v29 = asuint(mad(asfloat(s10), asfloat(v25), asfloat(v29))); // 110c
            v30 = asuint(mad(asfloat(s14), asfloat(v25), asfloat(v30))); // 1110
            v4 = asuint(mad(asfloat(s18), asfloat(v25), asfloat(v4))); // 1114
            v29 = asuint((asfloat(s11) + asfloat(v29))); // 1118
            v30 = asuint((asfloat(s15) + asfloat(v30))); // 111c
            v4 = asuint((asfloat(s19) + asfloat(v4))); // 1120
            v25 = asuint(mad(asfloat(v29), 2.0f, -1.0f)); // 1124
            v26 = asuint(mad(asfloat(v30), 2.0f, -1.0f)); // 112c
            m0 = (abs(asfloat(v25)) <= 1.0f); // 1138
            m2 = (abs(asfloat(v26)) <= 1.0f); // 1140
            v33 = 0x7fffffffu & v25; // 1148
            v34 = 0x7fffffffu & v26; // 1150
            v25 = v24; // 1158
            v26 = v24; // 115c
            m0 = (m0 && m2); // 1160
            m16 = true; // 1164
            if (m0)
            {
                v24 = 0x3f800000u; // 1174
                s0 = 0x92u; // 1178
                s1 = 0xc00000u; // 117c
                s2 = 0x14500000u; // 1184
                s3 = 0x0u; // 118c
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v29), asfloat(v30)), asfloat(v24)); v24 = asuint(t.x); v25 = asuint(t.y); v26 = asuint(t.z); } // 1194
                v29 = asuint(max(asfloat(v33), asfloat(v34))); // 11a0
                v29 = asuint((-0.9f + asfloat(v29))); // 11a4
                v31 = asuint(saturate((10.0f * asfloat(v29)))); // 11ac
            }
            v4 = asuint(mad(asfloat(v25), asfloat(v4), (-asfloat(v24)))); // 11c0
            v4 = asuint(max(0.0f, asfloat(v4))); // 11c8
            v4 = asuint(min(asfloat(v26), asfloat(v4))); // 11cc
            v4 = asuint((-1.442695f * asfloat(v4))); // 11d0
            v4 = asuint(exp2(asfloat(v4))); // 11d8
            v4 = asuint(saturate((asfloat(v4) + asfloat(s23)))); // 11dc
            v24 = asuint((asfloat(s22) - asfloat(v4))); // 11e4
            v4 = asuint(mad(asfloat(v24), asfloat(v31), asfloat(v4))); // 11e8
        }
        v10 = uint(int(asfloat(v10))); // 11f4
        v21 = uint(int(asfloat(v21))); // 11f8
        s0 = s76 & 0x3fu; // 11fc
        scc = s0 != 0u; // 11fc
        vcc = (0x0u == v22); // 1200
        s16 = s25 & 0x2u; // 1204
        scc = s16 != 0u; // 1204
        v10 = 0x3fu & v10; // 1208
        v24 = 0x3fu & v21; // 120c
        v21 = 0x0u; // 1210
        v10 = asuint(tex_array(e_0_5e0).Load(int4(int3(v24, v10, v21), 0)).x); // 1218
        v24 = asuint(float(s0 & 0xffu)); // 1224
        m0 = (0.0f < asfloat(v32)); // 1228
        m2 = (vcc && m0); // 1230
        v10 = asuint(mad(0.618034f, asfloat(v24), asfloat(v10))); // 1238
        v10 = asuint(fract(asfloat(v10))); // 1240
        cnd = m2; // 1244
        m2 = true; // 1244
        if (cnd)
        {
            v21 = buf(e_0_260).Load(at(b_0_260, v23 * 48u + 12u)); // 1258
            v21 = v21 >> (0x10u & 31u); // 1270
            v21 = buf(e_0_60).Load(at(b_0_60, v21 * 32u + 24u)); // 1278
            v21 = (v21 >> 20u) & 0x1u; // 1284
        }
        v23 = 0x3f800000u; // 1290
        m2 = true; // 1294
        if (0x0u != v21)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 12a0
            v21 = asuint(mul_leg(asfloat(s9), asfloat(v8))); // 12ac
            v21 = asuint(mad(asfloat(s8), asfloat(v9), asfloat(v21))); // 12b0
            v21 = asuint(mad(asfloat(s10), asfloat(v7), asfloat(v21))); // 12b4
            v21 = asuint(saturate((5.0f * asfloat(v21)))); // 12b8
            v23 = asuint(mad(-2.0f, asfloat(v21), 3.0f)); // 12c4
            v21 = asuint((asfloat(v21) * asfloat(v21))); // 12cc
            v23 = asuint(saturate(mad((-asfloat(v21)), asfloat(v23), 1.0f))); // 12d0
        }
        v4 = asuint(mul_leg(asfloat(v23), asfloat(v4))); // 12dc
        vcc = (0.0001f < asfloat(v23)); // 12e0
        m44 = true; // 12e8
        v4 = vcc ? v4 : v23; // 12ec
        g5t = (0.0001f < asfloat(v4));
    }
    if (g5t)
    {
        v21 = asuint((1.0f - asfloat(v28))); // 12fc
        vcc = !m54; // 1300
        if (vcc)
        {
            v23 = m20 ? 0x0u : v21; // 1310
            scc = s16 == 0x0u; // 1318
            if (!scc)
            {
                v16 = utex(e_0_6e0).Load(int3(int2(v16, v20), 0)).x; // 1694
                v16 = asuint(float(v16 & 0xffu)); // 16a4
                v16 = asuint((0.003921569f * asfloat(v16))); // 16a8
                v23 = asuint(saturate(mad(asfloat(v16), asfloat(v16), asfloat(v23)))); // 16b0
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 132c
                v24 = s2 + v16; // 1338
                v25 = s3 + v20; // 133c
                m2 = true; // 1340
                v24 = asuint(float(v24)); // 1344
                v25 = asuint(float(v25)); // 1348
                v24 = asuint((0.33333334f * asfloat(v24))); // 134c
                v25 = asuint((0.33333334f * asfloat(v25))); // 1354
                v26 = asuint(fract(asfloat(v24))); // 135c
                vcc = (asfloat(v24) >= (-asfloat(v24))); // 1360
                v24 = vcc ? v26 : asuint((-asfloat(v26))); // 1368
                v26 = asuint(fract(asfloat(v25))); // 1370
                vcc = (asfloat(v25) >= (-asfloat(v25))); // 1374
                v24 = asuint((3.0f * asfloat(v24))); // 137c
                v25 = vcc ? v26 : asuint((-asfloat(v26))); // 1384
                v24 = asuint(mad(9.0f, asfloat(v25), asfloat(v24))); // 138c
                v24 = uint(int(asfloat(v24))); // 1394
                v24 = s76 + v24; // 1398
                v25 = mul_hi(0x38e38e39u, v24); // 139c
                v25 = v25 >> (0x1u & 31u); // 13a8
                v25 = (v25 << (0x3u & 31u)) + v25; // 13ac
                v25 = v24 - v25; // 13b4
                v24 = 0x3f666666u; // 13b8
                if (0x0u != v25)
                {
                    v24 = (v25 << (0x2u & 31u)) + 0x1cu; // 13c4
                    v24 = 0x1cu & v24; // 13cc
                    v24 = (0x18476352u >> (v24 & 31u)) & 0xfu; // 13d0
                    v24 = asuint(float(v24 & 0xffu)); // 13dc
                    v24 = asuint((0.1f * asfloat(v24))); // 13e0
                }
                v25 = asuint((0.5f * asfloat(v24))); // 13ec
                v26 = asuint(float(v16)); // 13f0
                v16 = v16 >> (0x1u & 31u); // 13fc
                v25 = asuint(trunc(asfloat(v25))); // 1400
                v29 = v26; // 1404
                v31 = v26; // 1408
                v24 = asuint(mad(asfloat(v24), 0.5f, (-asfloat(v25)))); // 140c
                v25 = asuint(float(v20)); // 1414
                v20 = v20 >> (0x1u & 31u); // 1418
                v28 = asuint(sin_turns(asfloat(v24))); // 141c
                v30 = v25; // 1420
                v32 = v25; // 1424
                v24 = asuint(cos_turns(asfloat(v24))); // 1428
                v31 = asuint(mad(1.05f, asfloat(v28), asfloat(v31))); // 142c
                v30 = asuint(mad(1.05f, asfloat(v28), asfloat(v30))); // 1434
                v25 = asuint(mad(-1.05f, asfloat(v28), asfloat(v25))); // 143c
                v32 = asuint(mad(1.05f, asfloat(v24), asfloat(v32))); // 1444
                v29 = asuint(mad(-1.05f, asfloat(v24), asfloat(v29))); // 144c
                v26 = asuint(mad(1.05f, asfloat(v24), asfloat(v26))); // 1454
                v28 = uint(asfloat(v30)); // 145c
                v25 = uint(asfloat(v25)); // 1460
                v30 = uint(asfloat(v32)); // 1464
                v24 = uint(asfloat(v29)); // 1468
                v29 = uint(asfloat(v31)); // 146c
                v26 = uint(asfloat(v26)); // 1470
                v28 = v28 >> (0x1u & 31u); // 1474
                v30 = v30 >> (0x1u & 31u); // 1478
                v24 = v24 >> (0x1u & 31u); // 147c
                v29 = v29 >> (0x1u & 31u); // 1480
                v25 = v25 >> (0x1u & 31u); // 1484
                v26 = v26 >> (0x1u & 31u); // 1488
                v31 = asuint(tex(e_0_6a0).Load(int3(int2(v24, v28), 0)).x); // 1490
                v32 = asuint(tex(e_0_6a0).Load(int3(int2(v29, v30), 0)).x); // 149c
                v33 = asuint(tex(e_0_6a0).Load(int3(int2(v26, v25), 0)).x); // 14a8
                v34 = asuint(tex(e_0_6a0).Load(int3(int2(v24, v25), 0)).x); // 14b4
                v29 = utex(e_0_6e0).Load(int3(int2(v29, v30), 0)).x; // 14c0
                v28 = utex(e_0_6e0).Load(int3(int2(v24, v28), 0)).x; // 14cc
                v26 = utex(e_0_6e0).Load(int3(int2(v26, v25), 0)).x; // 14d8
                v24 = utex(e_0_6e0).Load(int3(int2(v24, v25), 0)).x; // 14e4
                v16 = utex(e_0_6e0).Load(int3(int2(v16, v20), 0)).x; // 14f0
                v25 = asuint((1.0f / abs(asfloat(v31)))); // 1500
                v20 = asuint((1.0f / abs(asfloat(v32)))); // 150c
                v32 = asuint(float(v29 & 0xffu)); // 1518
                v29 = (v29 >> 13u) & 0x1u; // 151c
                v35 = (v24 >> 13u) & 0x1u; // 1528
                v24 = asuint(float(v24 & 0xffu)); // 1530
                v30 = asuint((1.0f / abs(asfloat(v33)))); // 1534
                v25 = asuint(mad((-abs(asfloat(v27))), asfloat(v25), 1.0f)); // 153c
                v33 = (v28 >> 13u) & 0x1u; // 1544
                v29 = asuint(float(v29 & 0xffu)); // 154c
                v24 = asuint((0.003921569f * asfloat(v24))); // 1550
                v31 = asuint((1.0f / abs(asfloat(v34)))); // 1558
                v20 = asuint(mad((-abs(asfloat(v27))), asfloat(v20), 1.0f)); // 1560
                m8 = (0.075f > abs(asfloat(v25))); // 1568
                v25 = asuint((0.003921569f * asfloat(v32))); // 1574
                v34 = (v26 >> 13u) & 0x1u; // 157c
                v33 = asuint(float(v33 & 0xffu)); // 1584
                m2 = (0.075f > abs(asfloat(v20))); // 1588
                v20 = asuint(float(v28 & 0xffu)); // 1594
                v28 = asuint(mad((-abs(asfloat(v27))), asfloat(v30), 1.0f)); // 1598
                v30 = m8 ? 0x3f800000u : 0x0u; // 15a0
                v27 = asuint(mad((-abs(asfloat(v27))), asfloat(v31), 1.0f)); // 15a8
                v32 = m2 ? 0x3f800000u : 0x0u; // 15b0
                v26 = asuint(float(v26 & 0xffu)); // 15b8
                m2 = (0.075f > abs(asfloat(v28))); // 15bc
                v20 = asuint((0.003921569f * asfloat(v20))); // 15c8
                v25 = asuint((asfloat(v25) * asfloat(v25))); // 15d0
                v28 = asuint((asfloat(v30) + asfloat(v32))); // 15d4
                v29 = asuint((asfloat(v33) + asfloat(v29))); // 15d8
                v31 = m2 ? 0x3f800000u : 0x0u; // 15dc
                m2 = (0.075f > abs(asfloat(v27))); // 15e4
                v33 = asuint(float(v34 & 0xffu)); // 15f0
                v26 = asuint((0.003921569f * asfloat(v26))); // 15f4
                v25 = asuint(mul_leg(asfloat(v25), asfloat(v32))); // 15fc
                v20 = asuint((asfloat(v20) * asfloat(v20))); // 1600
                v27 = m2 ? 0x3f800000u : 0x0u; // 1604
                v28 = asuint((asfloat(v28) + asfloat(v31))); // 160c
                v32 = v16 >> (0xdu & 31u); // 1614
                v34 = asuint(float(v35 & 0xffu)); // 1618
                v29 = asuint((asfloat(v29) + asfloat(v33))); // 161c
                v16 = asuint(float(v16 & 0xffu)); // 1620
                v25 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v25))); // 1624
                v20 = asuint((asfloat(v28) + asfloat(v27))); // 1628
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 162c
                v28 = 0x1u & v32; // 1630
                v29 = asuint((asfloat(v29) + asfloat(v34))); // 1634
                v16 = asuint((0.003921569f * asfloat(v16))); // 1638
                v24 = asuint((asfloat(v24) * asfloat(v24))); // 1640
                v25 = asuint(mad(asfloat(v26), asfloat(v31), asfloat(v25))); // 1644
                v30 = asuint((1.0f / asfloat(v20))); // 1648
                vcc = (0x1u == v28); // 164c
                m2 = (0.0f < asfloat(v29)); // 1650
                v16 = asuint((asfloat(v16) * asfloat(v16))); // 1658
                v25 = asuint(mad(asfloat(v24), asfloat(v27), asfloat(v25))); // 165c
                vcc = (vcc || m2); // 1660
                m2 = (0.0f == asfloat(v20)); // 1664
                v16 = vcc ? 0x0u : v16; // 166c
                v24 = asuint(mul_leg(asfloat(v25), asfloat(v30))); // 1674
                v16 = m2 ? v16 : v24; // 1678
                v23 = asuint(saturate((asfloat(v16) + asfloat(v23)))); // 1680
                v23 = vcc ? v16 : v23; // 1688
            }
            v4 = asuint(mul_leg(asfloat(v23), asfloat(v4))); // 16b8
        }
        m60 = true; // 16bc
        g6t = (0.0001f < asfloat(v4));
    }
    if (g6t)
    {
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 16cc
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 16d4
        v16 = v11 >> (0x3u & 31u); // 16dc
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 16e0
        v20 = 0x3u & v11; // 16e8
        v21 = asuint(saturate(mad(asfloat(v21), -2.0f, 1.0f))); // 16ec
        v23 = asuint(mul_leg(asfloat(v7), asfloat(v3))); // 16f4
        v16 = 0x1u & v16; // 16f8
        vcc = (0x1u == v20); // 16fc
        v20 = asuint(mul_leg(asfloat(v8), asfloat(v3))); // 1700
        m2 = (0.0f == asfloat(v21)); // 1704
        m8 = (0x1u == v16); // 170c
        v16 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 1714
        m10 = (vcc || m8); // 1718
        vcc = (m10 && m2); // 171c
        v14 = asuint(mad(asfloat(s19), asfloat(v23), asfloat(v14))); // 1724
        v12 = asuint(mad(asfloat(s19), asfloat(v20), asfloat(v12))); // 1728
        v13 = asuint(mad(asfloat(s19), asfloat(v16), asfloat(v13))); // 172c
        scc = s20 != 0x0u; // 1730
        m62 = scc; // 1734
        m10 = true; // 1738
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 1740
            v16 = s15; // 174c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 1758
            v16 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(s17))); // 1764
        }
        v23 = s16; // 1770
        v24 = s18; // 1774
        m10 = true; // 1778
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 1780
            v24 = s15; // 178c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 1798
            v24 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(v24))); // 17a4
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 17ac
        m10 = true; // 17b4
        if (vcc)
        {
            v20 = s18; // 17c0
        }
        else
        {
            v20 = asuint(mad(asfloat(s17), asfloat(v21), asfloat(s16))); // 17d0
        }
        m10 = true; // 17dc
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 17e4
            v25 = s15; // 17f0
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 17fc
            v25 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(v23))); // 1808
        }
        m10 = !m2; // 1814
        cnd = m10; // 1818
        m10 = true; // 1818
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1824
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 182c
            v23 = asuint((asfloat(s17) - asfloat(s16))); // 1838
            v26 = asuint((asfloat(v3) - asfloat(s16))); // 1840
            v27 = asuint((asfloat(s18) - asfloat(v20))); // 1844
            v28 = asuint((asfloat(s15) - asfloat(v24))); // 1848
            v23 = asuint((1.0f / asfloat(v23))); // 184c
            v23 = asuint(saturate(mul_leg(asfloat(v26), asfloat(v23)))); // 1850
            v26 = asuint(mad(-2.0f, asfloat(v23), 3.0f)); // 1858
            v23 = asuint((asfloat(v23) * asfloat(v23))); // 1860
            v23 = asuint(mul_leg(asfloat(v23), asfloat(v26))); // 1864
            v26 = asuint((asfloat(s19) - asfloat(v25))); // 1868
            v20 = asuint(mad(asfloat(v23), asfloat(v27), asfloat(v20))); // 186c
            v25 = asuint(mad(asfloat(v26), asfloat(v23), asfloat(v25))); // 1870
            v24 = asuint(mad(asfloat(v28), asfloat(v23), asfloat(v24))); // 1874
        }
        v23 = 0x3f666666u; // 187c
        m8 = !m8; // 1884
        cnd = m8; // 1888
        m8 = true; // 1888
        if (cnd)
        {
            s10 = buf(e_1_120).Load(b_1_120 + 276u); // 1890
            v23 = s10; // 189c
        }
        v11 = v11 >> (0x6u & 31u); // 18a4
        v11 = 0x1u & v11; // 18a8
        m8 = (0x1u == v11); // 18ac
        m8 = (m8 || vcc); // 18b4
        m16 = true; // 18bc
        if (m8)
        {
            v11 = asuint(mul_leg(asfloat(v19), asfloat(v8))); // 18c4
            s8 = 0x3ba3d70au; // 18c8
            v26 = asuint(mad(0.005f, asfloat(v10), asfloat(s8))); // 18d0
            v11 = asuint(mad(asfloat(v17), asfloat(v9), asfloat(v11))); // 18dc
            v11 = asuint(mad(asfloat(v18), asfloat(v7), asfloat(v11))); // 18e0
            v11 = asuint((asfloat(v11) * asfloat(v11))); // 18e4
            v11 = asuint(saturate(mad((-asfloat(v11)), asfloat(v11), 1.0f))); // 18e8
            v11 = asuint(mul_leg(asfloat(v11), asfloat(v26))); // 18f0
            v13 = asuint(mad(asfloat(v11), asfloat(v17), asfloat(v13))); // 18f4
            v12 = asuint(mad(asfloat(v11), asfloat(v19), asfloat(v12))); // 18f8
            v14 = asuint(mad(asfloat(v11), asfloat(v18), asfloat(v14))); // 18fc
        }
        else
        {
            v11 = 0xc20u & v15; // 1908
            m10 = (0x5u != v22); // 1910
            m8 = (0x0u == v11); // 1918
            m0 = (m0 && m8); // 1920
            m0 = (m0 && m10); // 1924
            cnd = m0; // 1928
            m0 = true; // 1928
            if (cnd)
            {
                v11 = asuint(mul_leg(asfloat(v19), asfloat(v8))); // 192c
                s8 = 0x3ba3d70au; // 1930
                v15 = asuint(mad(0.005f, asfloat(v10), asfloat(s8))); // 1938
                v11 = asuint(mad(asfloat(v17), asfloat(v9), asfloat(v11))); // 1944
                v11 = asuint(mad(asfloat(v18), asfloat(v7), asfloat(v11))); // 1948
                v11 = asuint((asfloat(v11) * asfloat(v11))); // 194c
                v11 = asuint(saturate(mad((-asfloat(v11)), asfloat(v11), 1.0f))); // 1950
                v11 = asuint(mul_leg(asfloat(v11), asfloat(v15))); // 1958
                v13 = asuint(mad(asfloat(v11), asfloat(v17), asfloat(v13))); // 195c
                v12 = asuint(mad(asfloat(v11), asfloat(v19), asfloat(v12))); // 1960
                v14 = asuint(mad(asfloat(v11), asfloat(v18), asfloat(v14))); // 1964
            }
            else
            {
                s8 = 0x3ba3d70au; // 1930
            }
        }
        v11 = 0x3ecccccdu; // 196c
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 1974
        v18 = vcc ? v11 : 0x40200000u; // 197c
        v11 = asuint(sqrt(asfloat(v24))); // 1984
        v15 = asuint(max(asfloat(v3), asfloat(v18))); // 1988
        v15 = asuint(mul_leg(asfloat(v15), asfloat(v25))); // 198c
        cnd = m2; // 1990
        m2 = true; // 1990
        if (cnd)
        {
            v17 = 0x3e4ccccdu; // 1998
            v17 = vcc ? v17 : 0x41000000u; // 19a0
            v15 = asuint(min(asfloat(v17), asfloat(v15))); // 19a8
            v17 = s8; // 19b0
        }
        else
        {
            v17 = asuint(mad(0.65f, asfloat(v21), 1.0f)); // 19bc
            s0 = s8 & 0xffffffefu; // 19cc
            scc = s0 != 0u; // 19cc
            v18 = s0; // 19d4
            m0 = (asfloat(v21) > asfloat(v10)); // 19d8
            v15 = asuint(mad(asfloat(v15), asfloat(v17), -8.0f)); // 19e0
            v17 = m0 ? v18 : s8; // 19e8
            v15 = asuint(mad(asfloat(v15), asfloat(v21), 8.0f)); // 19f0
        }
        v8 = asuint(mul_leg(asfloat(s13), asfloat(v8))); // 19fc
        v19 = 0xfffffffdu + v22; // 1a00
        v18 = asuint(mul_leg(asfloat(s13), asfloat(v15))); // 1a04
        m8 = !vcc; // 1a0c
        v8 = asuint(mad(asfloat(s12), asfloat(v9), asfloat(v8))); // 1a10
        m0 = (0x1u < v19); // 1a14
        v9 = asuint(mul_leg(asfloat(s12), asfloat(v15))); // 1a1c
        v15 = asuint(mul_leg(asfloat(s14), asfloat(v15))); // 1a20
        v8 = asuint(mad(asfloat(s14), asfloat(v7), asfloat(v8))); // 1a24
        m0 = (m0 && m8); // 1a28
        m2 = (asfloat(0x80000000u) > asfloat(v8)); // 1a2c
        v8 = 0x3c4ccccdu; // 1a38
        v7 = m2 ? 0x3f800000u : 0x0u; // 1a40
        cnd = m0; // 1a48
        m0 = true; // 1a48
        if (cnd)
        {
            s2 = buf(e_1_120).Load(b_1_120 + 156u); // 1a50
            v8 = s2; // 1a5c
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1a6c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1a6c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1a6c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1a6c
        v9 = asuint((asfloat(v13) - asfloat(v9))); // 1a74
        v18 = asuint((asfloat(v12) - asfloat(v18))); // 1a78
        v15 = asuint((asfloat(v14) - asfloat(v15))); // 1a7c
        v24 = 0x40c00000u; // 1a80
        v24 = vcc ? v24 : 0x42000000u; // 1a88
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s66 = t.x; s67 = t.y; } // 1a94
        v19 = asuint(mul_leg(asfloat(s11), asfloat(v9))); // 1a9c
        v21 = asuint(mul_leg(asfloat(s9), asfloat(v9))); // 1aa0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s64 = t.x; s65 = t.y; } // 1aa4
        v22 = asuint(mul_leg(asfloat(s8), asfloat(v9))); // 1aac
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s8 = t.x; s9 = t.y; } // 1ab0
        v19 = asuint(mad(asfloat(s15), asfloat(v18), asfloat(v19))); // 1ab8
        v21 = asuint(mad(asfloat(s13), asfloat(v18), asfloat(v21))); // 1abc
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s0 = t.x; s1 = t.y; } // 1ac0
        v22 = asuint(mad(asfloat(s12), asfloat(v18), asfloat(v22))); // 1ac8
        v9 = asuint(mul_leg(asfloat(s10), asfloat(v9))); // 1acc
        v19 = asuint(mad(asfloat(s19), asfloat(v15), asfloat(v19))); // 1ad0
        v21 = asuint(mad(asfloat(s17), asfloat(v15), asfloat(v21))); // 1ad4
        v22 = asuint(mad(asfloat(s16), asfloat(v15), asfloat(v22))); // 1ad8
        v9 = asuint(mad(asfloat(s14), asfloat(v18), asfloat(v9))); // 1adc
        v19 = asuint((asfloat(s23) + asfloat(v19))); // 1ae0
        v25 = asuint(((-asfloat(s21)) - asfloat(v21))); // 1ae4
        v21 = asuint(rcp_rounded(asfloat(v24))); // 1aec
        v22 = asuint((asfloat(s20) + asfloat(v22))); // 1af0
        v26 = asuint(mul_leg(asfloat(s67), asfloat(v13))); // 1af8
        v13 = asuint(mul_leg(asfloat(s66), asfloat(v13))); // 1afc
        v29 = asuint(((asfloat(v25) + asfloat(v19)) * 0.5f)); // 1b00
        v28 = asuint((1.0f / asfloat(v19))); // 1b08
        v18 = asuint(((asfloat(v22) + asfloat(v19)) * 0.5f)); // 1b0c
        v26 = asuint(mad(asfloat(s65), asfloat(v12), asfloat(v26))); // 1b14
        v9 = asuint(mad(asfloat(s18), asfloat(v15), asfloat(v9))); // 1b18
        v13 = asuint(mad(asfloat(s64), asfloat(v12), asfloat(v13))); // 1b1c
        v26 = asuint(mad(asfloat(s9), asfloat(v14), asfloat(v26))); // 1b20
        v9 = asuint((asfloat(s22) + asfloat(v9))); // 1b24
        v13 = asuint(mad(asfloat(s8), asfloat(v14), asfloat(v13))); // 1b28
        v19 = asuint(mad(asfloat(v29), asfloat(v28), (-asfloat(v6)))); // 1b2c
        v15 = asuint(mad(asfloat(v18), asfloat(v28), (-asfloat(v5)))); // 1b34
        v12 = asuint((asfloat(s1) + asfloat(v26))); // 1b3c
        v27 = asuint(mul_leg(asfloat(v9), asfloat(v28))); // 1b40
        v13 = asuint((asfloat(s0) + asfloat(v13))); // 1b44
        v24 = asuint(mul_leg(asfloat(v19), asfloat(v21))); // 1b48
        v22 = asuint(mul_leg(asfloat(v15), asfloat(v21))); // 1b4c
        v12 = asuint((1.0f / asfloat(v12))); // 1b50
        v15 = v17 >> (0x2u & 31u); // 1b54
        v19 = m62 ? 0x40000000u : 0x3f800000u; // 1b58
        v14 = asuint(mul_leg(asfloat(s49), asfloat(v24))); // 1b60
        v9 = asuint(mul_leg(asfloat(s48), asfloat(v22))); // 1b64
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v28))); // 1b68
        v15 = 0x1u & v15; // 1b6c
        v31 = asuint(mul_leg(asfloat(v22), asfloat(v19))); // 1b70
        v14 = asuint((asfloat(v14) * asfloat(v14))); // 1b74
        v32 = asuint(mul_leg(asfloat(v24), asfloat(v19))); // 1b78
        v26 = asuint(mul_leg(asfloat(v13), asfloat(v12))); // 1b7c
        m0 = (0x1u == v15); // 1b84
        v14 = asuint(mad(asfloat(v9), asfloat(v9), asfloat(v14))); // 1b8c
        v9 = asuint(mad(asfloat(v12), (-asfloat(v13)), asfloat(v27))); // 1b90
        v12 = 0x3f800000u; // 1b98
        v15 = m0 ? v23 : v11; // 1b9c
        v13 = m0 ? v20 : v16; // 1ba4
        v30 = asuint(rsqrt(asfloat(v14))); // 1bac
        v25 = asuint(mul_leg(asfloat(v9), asfloat(v21))); // 1bb0
        v9 = v17 >> (0x9u & 31u); // 1bb4
        v14 = 0x3f933333u; // 1bb8
        m0 = true; // 1bc0
        v33 = asuint(mul_leg(asfloat(v25), asfloat(v19))); // 1bc4
        v34 = 0x1u & v9; // 1bc8
        v9 = vcc ? v14 : 0x3fa00000u; // 1bcc
        v14 = 0xffffffffu; // 1bd4
        v19 = asuint(mul_leg(asfloat(v29), asfloat(v28))); // 1bd8
        v26 = asuint(mad(asfloat(v33), asfloat(v30), asfloat(v26))); // 1bdc
        v6 = asuint(mad(asfloat(v32), asfloat(v30), asfloat(v6))); // 1be0
        v5 = asuint(mad(asfloat(v31), asfloat(v30), asfloat(v5))); // 1be4
        if (0x1u == v34)
        {
            v12 = asuint((asfloat(v27) - asfloat(v26))); // 1bec
            v14 = asuint((asfloat(v26) - asfloat(v12))); // 1bf0
            v12 = asuint(max(abs(asfloat(v12)), asfloat(v14))); // 1bf4
            v14 = 0x0u; // 1bfc
        }
        v20 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v5))); // 1c0c
        v27 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v6))); // 1c14
        v28 = 0x20u & v17; // 1c1c
        v23 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v26))); // 1c20
        m62 = true; // 1c28
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 1c30
        s1 = 0xc00000u; // 1c38
        s2 = 0x14000000u; // 1c40
        s3 = 0x0u; // 1c44
        s0 = s0 << 0x5u; // 1c4c
        h8 = s0; // 1c50
        s0 = 0x1b6u; // 1c58
        v20 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v20), asfloat(v27)), 0.0f).x); // 1c60
        vcc = (0.0f > asfloat(v20)); // 1c70
        v27 = 0x7fffffffu & v20; // 1c74
        v20 = vcc ? v11 : v15; // 1c7c
        g7t = (0x0u == v28);
        g7f = !((0x0u == v28));
    }
    if (g7t)
    {
        m2 = true; // 1c88
        if (0xffffffffu == v14)
        {
            v18 = asuint((asfloat(s47) + 1.0f)); // 1c94
            v19 = vcc ? v13 : v16; // 1c9c
            m16 = true; // 1ca0
            v28 = asuint((asfloat(v18) - asfloat(v27))); // 1ca4
            v29 = asuint((asfloat(v18) - asfloat(v23))); // 1ca8
            v18 = 0x3f800000u; // 1cac
            v19 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // 1cb0
            if (asfloat(v29) < asfloat(v19))
            {
                m0 = (asfloat(v27) < asfloat(v23)); // 1cb8
                v18 = m0 ? 0x0u : 0xbf800000u; // 1cc0
                v18 = asuint(mad(asfloat(v18), asfloat(v20), 1.0f)); // 1cc8
            }
            else
            {
                m0 = false; // 1cb8
            }
            m0 = false; // 1ce8
        }
        else
        {
            v23 = asuint(mad(asfloat(v12), asfloat(v21), asfloat(v23))); // 1cd8
            v18 = asuint(mul_leg(asfloat(v12), asfloat(v21))); // 1cdc
            v20 = asuint((1.0f - asfloat(v20))); // 1ce0
            v19 = asuint((asfloat(v23) - asfloat(v27))); // 1ce4
            m0 = (abs(asfloat(v19)) < asfloat(v18)); // 1ce8
            v18 = m0 ? v20 : 0x3f800000u; // 1cf0
        }
        v19 = asuint((asfloat(v5) + asfloat(v22))); // 1cfc
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 1d00
        v20 = asuint((asfloat(v6) + asfloat(v24))); // 1d04
        v23 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 1d08
        s0 = 0x1b6u; // 1d0c
        s1 = 0xc00000u; // 1d10
        v5 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v19))); // 1d18
        s2 = 0x14000000u; // 1d20
        v6 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v20))); // 1d24
        s3 = 0x0u; // 1d2c
        v24 = asuint((asfloat(v26) + asfloat(v25))); // 1d30
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 1d34
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v6)), 0.0f).x); // 1d38
        v5 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 1d40
        m2 = true; // 1d44
        v6 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v24))); // 1d48
        m0 = (0.0f > asfloat(v27)); // 1d54
        v27 = 0x7fffffffu & v27; // 1d5c
        v21 = m0 ? v11 : v15; // 1d64
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s47) + 1.0f)); // 1d74
            v28 = m0 ? v13 : v16; // 1d7c
            m16 = true; // 1d84
            v29 = asuint((asfloat(v26) - asfloat(v27))); // 1d88
            v30 = asuint((asfloat(v26) - asfloat(v6))); // 1d8c
            v26 = 0x3f800000u; // 1d90
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 1d94
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v27) < asfloat(v6)); // 1d9c
                v6 = m0 ? 0x0u : 0xbf800000u; // 1da4
                v26 = asuint(mad(asfloat(v6), asfloat(v21), 1.0f)); // 1dac
            }
            else
            {
                m0 = false; // 1d9c
            }
            m0 = false; // 1dcc
        }
        else
        {
            v6 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v6))); // 1dbc
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 1dc0
            v21 = asuint((1.0f - asfloat(v21))); // 1dc4
            v6 = asuint((asfloat(v6) - asfloat(v27))); // 1dc8
            m0 = (abs(asfloat(v6)) < asfloat(v26)); // 1dcc
            v26 = m0 ? v21 : 0x3f800000u; // 1dd4
        }
        v6 = asuint((asfloat(v19) + asfloat(v22))); // 1de0
        v20 = asuint((asfloat(v20) + asfloat(v23))); // 1de4
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 1de8
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 1dec
        s0 = 0x1b6u; // 1df0
        s1 = 0xc00000u; // 1df4
        s2 = 0x14000000u; // 1dfc
        v19 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v6))); // 1e00
        v21 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v20))); // 1e08
        s3 = 0x0u; // 1e10
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v19), asfloat(v21)), 0.0f).x); // 1e14
        v21 = asuint((asfloat(v24) + asfloat(v25))); // 1e20
        v24 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 1e24
        v19 = asuint(mul_leg(asfloat(v26), asfloat(v18))); // 1e28
        v25 = asuint(mul_leg(asfloat(v5), asfloat(v9))); // 1e2c
        m2 = true; // 1e30
        v18 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v21))); // 1e34
        m0 = (0.0f > asfloat(v27)); // 1e40
        v26 = 0x7fffffffu & v27; // 1e48
        v5 = m0 ? v11 : v15; // 1e50
        if (0xffffffffu == v14)
        {
            v27 = asuint((asfloat(s47) + 1.0f)); // 1e60
            v28 = m0 ? v13 : v16; // 1e68
            m16 = true; // 1e70
            v29 = asuint((asfloat(v27) - asfloat(v26))); // 1e74
            v27 = asuint((asfloat(v27) - asfloat(v18))); // 1e78
            v29 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 1e7c
            v28 = 0x3f800000u; // 1e80
            if (asfloat(v27) < asfloat(v29))
            {
                m0 = (asfloat(v26) < asfloat(v18)); // 1e88
                v18 = m0 ? 0x0u : 0xbf800000u; // 1e90
                v28 = asuint(mad(asfloat(v18), asfloat(v5), 1.0f)); // 1e98
            }
            else
            {
                m0 = false; // 1e88
            }
            m0 = false; // 1eb8
        }
        else
        {
            v18 = asuint(mad(asfloat(v12), asfloat(v25), asfloat(v18))); // 1ea8
            v27 = asuint(mul_leg(asfloat(v12), asfloat(v25))); // 1eac
            v5 = asuint((1.0f - asfloat(v5))); // 1eb0
            v18 = asuint((asfloat(v18) - asfloat(v26))); // 1eb4
            m0 = (abs(asfloat(v18)) < asfloat(v27)); // 1eb8
            v28 = m0 ? v5 : 0x3f800000u; // 1ec0
        }
        v26 = asuint((asfloat(v6) + asfloat(v22))); // 1ecc
        v27 = asuint((asfloat(v20) + asfloat(v23))); // 1ed0
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 1ed4
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 1ed8
        s0 = 0x1b6u; // 1edc
        s1 = 0xc00000u; // 1ee0
        s2 = 0x14000000u; // 1ee8
        v5 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v26))); // 1eec
        v6 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v27))); // 1ef4
        s3 = 0x0u; // 1efc
        v18 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 1f00
        v20 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v6)), 0.0f).x); // 1f04
        v6 = asuint((asfloat(v21) + asfloat(v24))); // 1f0c
        v5 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // 1f10
        v19 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 1f14
        m2 = true; // 1f18
        v21 = asuint(mad(asfloat(v18), asfloat(v10), asfloat(v6))); // 1f1c
        m0 = (0.0f > asfloat(v20)); // 1f28
        v25 = 0x7fffffffu & v20; // 1f30
        v20 = m0 ? v11 : v15; // 1f38
        if (0xffffffffu == v14)
        {
            v24 = asuint((asfloat(s47) + 1.0f)); // 1f48
            v28 = m0 ? v13 : v16; // 1f50
            m16 = true; // 1f58
            v29 = asuint((asfloat(v24) - asfloat(v25))); // 1f5c
            v30 = asuint((asfloat(v24) - asfloat(v21))); // 1f60
            v24 = 0x3f800000u; // 1f64
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 1f68
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v25) < asfloat(v21)); // 1f70
                v21 = m0 ? 0x0u : 0xbf800000u; // 1f78
                v24 = asuint(mad(asfloat(v21), asfloat(v20), 1.0f)); // 1f80
            }
            else
            {
                m0 = false; // 1f70
            }
            m0 = false; // 1fa0
        }
        else
        {
            v21 = asuint(mad(asfloat(v12), asfloat(v19), asfloat(v21))); // 1f90
            v24 = asuint(mul_leg(asfloat(v12), asfloat(v19))); // 1f94
            v20 = asuint((1.0f - asfloat(v20))); // 1f98
            v21 = asuint((asfloat(v21) - asfloat(v25))); // 1f9c
            m0 = (abs(asfloat(v21)) < asfloat(v24)); // 1fa0
            v24 = m0 ? v20 : 0x3f800000u; // 1fa8
        }
        v20 = asuint((asfloat(v26) + asfloat(v22))); // 1fb4
        v21 = asuint((asfloat(v27) + asfloat(v23))); // 1fb8
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 1fbc
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 1fc0
        s0 = 0x1b6u; // 1fc4
        s1 = 0xc00000u; // 1fc8
        s2 = 0x14000000u; // 1fd0
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 1fd4
        v26 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v21))); // 1fdc
        s3 = 0x0u; // 1fe4
        v17 = 0x10u & v17; // 1fe8
        v6 = asuint((asfloat(v6) + asfloat(v18))); // 1fec
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v24))); // 1ff0
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v26)), 0.0f).x); // 1ff4
        m0 = (0x0u == v17); // 2000
        v17 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 2008
        v18 = asuint(mul_leg(asfloat(v19), asfloat(v9))); // 200c
        m2 = (0.0f > asfloat(v26)); // 2014
        v26 = 0x7fffffffu & v26; // 201c
        m16 = (m0 || m2); // 2024
        v25 = m16 ? 0x3f800000u : 0x0u; // 2028
        m16 = true; // 2030
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 2034
        v25 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 2038
        v19 = m2 ? v11 : v27; // 2040
        if (0xffffffffu == v14)
        {
            v24 = asuint((asfloat(s47) + 1.0f)); // 2050
            v27 = m2 ? v13 : v16; // 2058
            m18 = true; // 2060
            v28 = asuint((asfloat(v24) - asfloat(v26))); // 2064
            v29 = asuint((asfloat(v24) - asfloat(v25))); // 2068
            v24 = 0x3f800000u; // 206c
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2070
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v25)); // 2078
                v24 = m2 ? 0x0u : 0xbf800000u; // 2080
                v24 = asuint(mad(asfloat(v19), asfloat(v24), 1.0f)); // 2088
            }
            else
            {
                m2 = false; // 2078
            }
            m2 = false; // 20a8
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v25))); // 2098
            v24 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 209c
            v19 = asuint((1.0f - asfloat(v19))); // 20a0
            v25 = asuint((asfloat(v25) - asfloat(v26))); // 20a4
            m2 = (abs(asfloat(v25)) < asfloat(v24)); // 20a8
            v24 = m2 ? v19 : 0x3f800000u; // 20b0
        }
        v19 = asuint((asfloat(v20) + asfloat(v22))); // 20bc
        v20 = asuint((asfloat(v21) + asfloat(v23))); // 20c0
        v21 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 20c4
        v22 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 20c8
        s16 = 0x1b6u; // 20cc
        s17 = 0xc00000u; // 20d0
        s18 = 0x14000000u; // 20d8
        v23 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 20dc
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 20e4
        s19 = 0x0u; // 20ec
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 20f0
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 20f4
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v24))); // 20f8
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // 20fc
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 2108
        v26 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 210c
        m2 = (0.0f > asfloat(v23)); // 2118
        m16 = (m0 || m2); // 2120
        v25 = m16 ? 0x3f800000u : 0x0u; // 2124
        m16 = true; // 212c
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 2130
        v25 = 0x7fffffffu & v23; // 2134
        v24 = m2 ? v11 : v27; // 213c
        if (0xffffffffu == v14)
        {
            v23 = asuint((asfloat(s47) + 1.0f)); // 214c
            v27 = m2 ? v13 : v16; // 2154
            m18 = true; // 215c
            v28 = asuint((asfloat(v23) - asfloat(v25))); // 2160
            v29 = asuint((asfloat(v23) - asfloat(v26))); // 2164
            v23 = 0x3f800000u; // 2168
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 216c
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v25) < asfloat(v26)); // 2174
                v23 = m2 ? 0x0u : 0xbf800000u; // 217c
                v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 2184
            }
            else
            {
                m2 = false; // 2174
            }
            m2 = false; // 21a4
        }
        else
        {
            v26 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v26))); // 2194
            v23 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 2198
            v24 = asuint((1.0f - asfloat(v24))); // 219c
            v25 = asuint((asfloat(v26) - asfloat(v25))); // 21a0
            m2 = (abs(asfloat(v25)) < asfloat(v23)); // 21a4
            v23 = m2 ? v24 : 0x3f800000u; // 21ac
        }
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 21b8
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 21bc
        v21 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 21c0
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 21c4
        s16 = 0x1b6u; // 21c8
        s17 = 0xc00000u; // 21cc
        s18 = 0x14000000u; // 21d4
        v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 21d8
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 21e0
        s19 = 0x0u; // 21e8
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 21ec
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 21f0
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v23))); // 21f4
        v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 21f8
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 2204
        m2 = (0.0f > asfloat(v24)); // 220c
        v26 = 0x7fffffffu & v24; // 2214
        m16 = (m0 || m2); // 221c
        v25 = m16 ? 0x3f800000u : 0x0u; // 2220
        m16 = true; // 2228
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 222c
        v25 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 2230
        v24 = m2 ? v11 : v27; // 2238
        if (0xffffffffu == v14)
        {
            v23 = asuint((asfloat(s47) + 1.0f)); // 2248
            v27 = m2 ? v13 : v16; // 2250
            m18 = true; // 2258
            v28 = asuint((asfloat(v23) - asfloat(v26))); // 225c
            v29 = asuint((asfloat(v23) - asfloat(v25))); // 2260
            v23 = 0x3f800000u; // 2264
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2268
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v25)); // 2270
                v23 = m2 ? 0x0u : 0xbf800000u; // 2278
                v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 2280
            }
            else
            {
                m2 = false; // 2270
            }
            m2 = false; // 22a0
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v25))); // 2290
            v23 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 2294
            v24 = asuint((1.0f - asfloat(v24))); // 2298
            v25 = asuint((asfloat(v25) - asfloat(v26))); // 229c
            m2 = (abs(asfloat(v25)) < asfloat(v23)); // 22a0
            v23 = m2 ? v24 : 0x3f800000u; // 22a8
        }
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 22b4
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 22b8
        v21 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 22bc
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 22c0
        s16 = 0x1b6u; // 22c4
        s17 = 0xc00000u; // 22c8
        s18 = 0x14000000u; // 22d0
        v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 22d4
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 22dc
        s19 = 0x0u; // 22e4
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 22e8
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 22ec
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v23))); // 22f0
        v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 22f4
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 2300
        m2 = (0.0f > asfloat(v24)); // 2308
        v26 = 0x7fffffffu & v24; // 2310
        m16 = (m0 || m2); // 2318
        v25 = m16 ? 0x3f800000u : 0x0u; // 231c
        m16 = true; // 2324
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 2328
        v25 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 232c
        v24 = m2 ? v11 : v27; // 2334
        if (0xffffffffu == v14)
        {
            v23 = asuint((asfloat(s47) + 1.0f)); // 2344
            v27 = m2 ? v13 : v16; // 234c
            m18 = true; // 2354
            v28 = asuint((asfloat(v23) - asfloat(v26))); // 2358
            v29 = asuint((asfloat(v23) - asfloat(v25))); // 235c
            v23 = 0x3f800000u; // 2360
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2364
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v25)); // 236c
                v23 = m2 ? 0x0u : 0xbf800000u; // 2374
                v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 237c
            }
            else
            {
                m2 = false; // 236c
            }
            m2 = false; // 239c
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v25))); // 238c
            v23 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 2390
            v24 = asuint((1.0f - asfloat(v24))); // 2394
            v25 = asuint((asfloat(v25) - asfloat(v26))); // 2398
            m2 = (abs(asfloat(v25)) < asfloat(v23)); // 239c
            v23 = m2 ? v24 : 0x3f800000u; // 23a4
        }
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 23b0
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 23b4
        v21 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 23b8
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 23bc
        s16 = 0x1b6u; // 23c0
        s17 = 0xc00000u; // 23c4
        s18 = 0x14000000u; // 23cc
        v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 23d0
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 23d8
        s19 = 0x0u; // 23e0
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 23e4
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 23e8
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v23))); // 23ec
        v25 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 23f0
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 23fc
        m2 = (0.0f > asfloat(v25)); // 2404
        v26 = 0x7fffffffu & v25; // 240c
        m16 = (m0 || m2); // 2414
        v24 = m16 ? 0x3f800000u : 0x0u; // 2418
        m16 = true; // 2420
        v27 = asuint(mul_leg(asfloat(v24), asfloat(v15))); // 2424
        v24 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 2428
        v23 = m2 ? v11 : v27; // 2430
        if (0xffffffffu == v14)
        {
            v25 = asuint((asfloat(s47) + 1.0f)); // 2440
            v27 = m2 ? v13 : v16; // 2448
            m18 = true; // 2450
            v28 = asuint((asfloat(v25) - asfloat(v26))); // 2454
            v29 = asuint((asfloat(v25) - asfloat(v24))); // 2458
            v25 = 0x3f800000u; // 245c
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2460
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v24)); // 2468
                v24 = m2 ? 0x0u : 0xbf800000u; // 2470
                v25 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 2478
            }
            else
            {
                m2 = false; // 2468
            }
            m2 = false; // 2498
        }
        else
        {
            v24 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v24))); // 2488
            v25 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 248c
            v23 = asuint((1.0f - asfloat(v23))); // 2490
            v24 = asuint((asfloat(v24) - asfloat(v26))); // 2494
            m2 = (abs(asfloat(v24)) < asfloat(v25)); // 2498
            v25 = m2 ? v23 : 0x3f800000u; // 24a0
        }
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 24ac
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 24b0
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 24b4
        v23 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 24b8
        s16 = 0x1b6u; // 24bc
        s17 = 0xc00000u; // 24c0
        v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 24c8
        s18 = 0x14000000u; // 24d0
        v21 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v19))); // 24d4
        s19 = 0x0u; // 24dc
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v25))); // 24e0
        v25 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 24e4
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v21), asfloat(v24)), 0.0f).x); // 24e8
        v21 = asuint((asfloat(v6) + asfloat(v17))); // 24f4
        v24 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 24f8
        v17 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v21))); // 24fc
        m2 = (0.0f > asfloat(v26)); // 2508
        v18 = 0x7fffffffu & v26; // 2510
        m16 = (m0 || m2); // 2518
        v27 = m16 ? 0x3f800000u : 0x0u; // 251c
        m16 = true; // 2524
        v6 = asuint(mul_leg(asfloat(v27), asfloat(v15))); // 2528
        v6 = m2 ? v11 : v6; // 252c
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s47) + 1.0f)); // 253c
            v27 = m2 ? v13 : v16; // 2544
            m18 = true; // 254c
            v28 = asuint((asfloat(v26) - asfloat(v18))); // 2550
            v29 = asuint((asfloat(v26) - asfloat(v17))); // 2554
            v26 = 0x3f800000u; // 2558
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 255c
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v18) < asfloat(v17)); // 2564
                v17 = m2 ? 0x0u : 0xbf800000u; // 256c
                v26 = asuint(mad(asfloat(v6), asfloat(v17), 1.0f)); // 2574
            }
            else
            {
                m2 = false; // 2564
            }
            m2 = false; // 2594
        }
        else
        {
            v17 = asuint(mad(asfloat(v12), asfloat(v25), asfloat(v17))); // 2584
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v25))); // 2588
            v6 = asuint((1.0f - asfloat(v6))); // 258c
            v17 = asuint((asfloat(v17) - asfloat(v18))); // 2590
            m2 = (abs(asfloat(v17)) < asfloat(v26)); // 2594
            v26 = m2 ? v6 : 0x3f800000u; // 259c
        }
        v17 = asuint((asfloat(v19) + asfloat(v23))); // 25a8
        v6 = asuint((asfloat(v20) + asfloat(v22))); // 25ac
        v19 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 25b0
        v18 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 25b4
        s16 = 0x1b6u; // 25b8
        s17 = 0xc00000u; // 25bc
        s18 = 0x14000000u; // 25c4
        v22 = asuint(mad(asfloat(v19), asfloat(v10), asfloat(v17))); // 25c8
        v23 = asuint(mad(asfloat(v18), asfloat(v10), asfloat(v6))); // 25d0
        s19 = 0x0u; // 25d8
        v21 = asuint((asfloat(v21) + asfloat(v24))); // 25dc
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v22), asfloat(v23)), 0.0f).x); // 25e0
        v22 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 25ec
        m2 = (0.0f > asfloat(v23)); // 25f4
        v24 = 0x7fffffffu & v23; // 25fc
        m16 = (m0 || m2); // 2604
        v20 = m16 ? 0x3f800000u : 0x0u; // 2608
        m16 = true; // 2610
        v27 = asuint(mul_leg(asfloat(v20), asfloat(v15))); // 2614
        v20 = asuint(mul_leg(asfloat(v5), asfloat(v26))); // 2618
        v5 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 261c
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v21))); // 2620
        v23 = m2 ? v11 : v27; // 2628
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s47) + 1.0f)); // 2638
            v27 = m2 ? v13 : v16; // 2640
            m18 = true; // 2648
            v28 = asuint((asfloat(v26) - asfloat(v24))); // 264c
            v29 = asuint((asfloat(v26) - asfloat(v25))); // 2650
            v26 = 0x3f800000u; // 2654
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2658
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v24) < asfloat(v25)); // 2660
                v24 = m2 ? 0x0u : 0xbf800000u; // 2668
                v26 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 2670
            }
            else
            {
                m2 = false; // 2660
            }
            m2 = false; // 2690
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v25))); // 2680
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 2684
            v23 = asuint((1.0f - asfloat(v23))); // 2688
            v24 = asuint((asfloat(v25) - asfloat(v24))); // 268c
            m2 = (abs(asfloat(v24)) < asfloat(v26)); // 2690
            v26 = m2 ? v23 : 0x3f800000u; // 2698
        }
        v23 = asuint(mul_leg(asfloat(v9), asfloat(v10))); // 26a4
        s16 = 0x1b6u; // 26a8
        s17 = 0xc00000u; // 26ac
        s18 = 0x14000000u; // 26b4
        s19 = 0x0u; // 26b8
        v18 = asuint(mad(asfloat(v23), asfloat(v18), asfloat(v18))); // 26bc
        v19 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v19))); // 26c0
        v22 = asuint(mad(asfloat(v23), asfloat(v22), asfloat(v22))); // 26c4
        v20 = asuint(mul_leg(asfloat(v20), asfloat(v26))); // 26c8
        v18 = asuint((asfloat(v18) + asfloat(v6))); // 26cc
        v17 = asuint((asfloat(v19) + asfloat(v17))); // 26d0
        v6 = asuint((asfloat(v22) + asfloat(v21))); // 26d4
        v10 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v17), asfloat(v18)), 0.0f).x); // 26d8
        m16 = true; // 26e4
        m2 = (0.0f > asfloat(v10)); // 26ec
        v17 = 0x7fffffffu & v10; // 26f4
        m0 = (m0 || m2); // 26fc
        v18 = m0 ? 0x3f800000u : 0x0u; // 2700
        v10 = asuint((m0 ? asfloat(v15) : 0.0f)); // 2708
        v10 = m2 ? v11 : v10; // 270c
        if (0xffffffffu == v14)
        {
            v15 = asuint((asfloat(s47) + 1.0f)); // 271c
            v11 = m2 ? v13 : v16; // 2724
            v5 = 0x3f800000u; // 272c
            m2 = true; // 2730
            v13 = asuint((asfloat(v15) - asfloat(v17))); // 2734
            v14 = asuint((asfloat(v15) - asfloat(v6))); // 2738
            v11 = asuint(mul_leg(asfloat(v11), asfloat(v13))); // 273c
            if (asfloat(v14) < asfloat(v11))
            {
                m0 = (asfloat(v17) < asfloat(v6)); // 2744
                v5 = m0 ? 0x0u : 0xbf800000u; // 274c
                v5 = asuint(mad(asfloat(v10), asfloat(v5), 1.0f)); // 2754
            }
            else
            {
                m0 = false; // 2744
            }
            m0 = false; // 2778
        }
        else
        {
            v5 = asuint(mul_leg(asfloat(v5), asfloat(v9))); // 2764
            v9 = asuint((1.0f - asfloat(v10))); // 2768
            v6 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v6))); // 276c
            v5 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 2770
            v6 = asuint((asfloat(v6) - asfloat(v17))); // 2774
            m0 = (abs(asfloat(v6)) < asfloat(v5)); // 2778
            v5 = m0 ? v9 : 0x3f800000u; // 2780
        }
        v5 = asuint(mul_leg(asfloat(v20), asfloat(v5))); // 278c
    }
    if (g7f)
    {
        m0 = true; // 2798
        if (0xffffffffu == v14)
        {
            v17 = asuint((asfloat(s47) + 1.0f)); // 27a4
            v28 = vcc ? v13 : v16; // 27ac
            m2 = true; // 27b0
            v29 = asuint((asfloat(v17) - asfloat(v27))); // 27b4
            v30 = asuint((asfloat(v17) - asfloat(v23))); // 27b8
            v17 = 0x3f800000u; // 27bc
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 27c0
            if (asfloat(v30) < asfloat(v28))
            {
                vcc = (asfloat(v27) < asfloat(v23)); // 27c8
                v17 = vcc ? 0x0u : 0xbf800000u; // 27cc
                v17 = asuint(mad(asfloat(v17), asfloat(v20), 1.0f)); // 27d4
            }
            else
            {
                vcc = false; // 27c8
            }
            vcc = false; // 27f4
        }
        else
        {
            v23 = asuint(mad(asfloat(v12), asfloat(v21), asfloat(v23))); // 27e4
            v17 = asuint(mul_leg(asfloat(v12), asfloat(v21))); // 27e8
            v20 = asuint((1.0f - asfloat(v20))); // 27ec
            v23 = asuint((asfloat(v23) - asfloat(v27))); // 27f0
            vcc = (abs(asfloat(v23)) < asfloat(v17)); // 27f4
            v17 = vcc ? v20 : 0x3f800000u; // 27fc
        }
        v23 = asuint((asfloat(v6) + asfloat(v24))); // 2804
        v24 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 2808
        v20 = asuint((asfloat(v5) + asfloat(v22))); // 280c
        v27 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 2810
        s0 = 0x1b6u; // 2814
        s1 = 0xc00000u; // 2818
        v6 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v23))); // 2820
        s2 = 0x14000000u; // 2828
        v5 = asuint(mad(asfloat(v27), asfloat(v10), asfloat(v20))); // 282c
        s3 = 0x0u; // 2834
        v22 = asuint((asfloat(v26) + asfloat(v25))); // 2838
        v26 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 283c
        v6 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v6)), 0.0f).x); // 2840
        v5 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 2848
        m0 = true; // 284c
        v25 = asuint(mad(asfloat(v26), asfloat(v10), asfloat(v22))); // 2850
        vcc = (0.0f > asfloat(v6)); // 285c
        v21 = 0x7fffffffu & v6; // 2860
        v6 = vcc ? v11 : v15; // 2868
        if (0xffffffffu == v14)
        {
            v28 = asuint((asfloat(s47) + 1.0f)); // 2874
            v29 = vcc ? v13 : v16; // 287c
            m2 = true; // 2880
            v30 = asuint((asfloat(v28) - asfloat(v21))); // 2884
            v31 = asuint((asfloat(v28) - asfloat(v25))); // 2888
            v28 = 0x3f800000u; // 288c
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v30))); // 2890
            if (asfloat(v31) < asfloat(v29))
            {
                vcc = (asfloat(v21) < asfloat(v25)); // 2898
                v21 = vcc ? 0x0u : 0xbf800000u; // 289c
                v28 = asuint(mad(asfloat(v21), asfloat(v6), 1.0f)); // 28a4
            }
            else
            {
                vcc = false; // 2898
            }
            vcc = false; // 28c4
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v25))); // 28b4
            v28 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 28b8
            v6 = asuint((1.0f - asfloat(v6))); // 28bc
            v21 = asuint((asfloat(v25) - asfloat(v21))); // 28c0
            vcc = (abs(asfloat(v21)) < asfloat(v28)); // 28c4
            v28 = vcc ? v6 : 0x3f800000u; // 28cc
        }
        v6 = asuint((asfloat(v20) + asfloat(v27))); // 28d4
        v20 = asuint((asfloat(v23) + asfloat(v24))); // 28d8
        v23 = asuint(mul_leg(asfloat(v27), asfloat(v9))); // 28dc
        v25 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 28e0
        s0 = 0x1b6u; // 28e4
        s1 = 0xc00000u; // 28e8
        s2 = 0x14000000u; // 28f0
        v21 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v6))); // 28f4
        v24 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v20))); // 28fc
        s3 = 0x0u; // 2904
        v27 = asuint(mul_leg(asfloat(v5), asfloat(v9))); // 2908
        v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v21), asfloat(v24)), 0.0f).x); // 290c
        v21 = asuint((asfloat(v22) + asfloat(v26))); // 2918
        v26 = asuint(mul_leg(asfloat(v26), asfloat(v9))); // 291c
        v22 = asuint(mul_leg(asfloat(v28), asfloat(v17))); // 2920
        m0 = true; // 2924
        v5 = asuint(mad(asfloat(v26), asfloat(v10), asfloat(v21))); // 2928
        vcc = (0.0f > asfloat(v24)); // 2934
        v24 = 0x7fffffffu & v24; // 2938
        v17 = vcc ? v11 : v15; // 2940
        if (0xffffffffu == v14)
        {
            v28 = asuint((asfloat(s47) + 1.0f)); // 294c
            v29 = vcc ? v13 : v16; // 2954
            m2 = true; // 2958
            v30 = asuint((asfloat(v28) - asfloat(v24))); // 295c
            v31 = asuint((asfloat(v28) - asfloat(v5))); // 2960
            v28 = 0x3f800000u; // 2964
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v30))); // 2968
            if (asfloat(v31) < asfloat(v29))
            {
                vcc = (asfloat(v24) < asfloat(v5)); // 2970
                v5 = vcc ? 0x0u : 0xbf800000u; // 2974
                v28 = asuint(mad(asfloat(v5), asfloat(v17), 1.0f)); // 297c
            }
            else
            {
                vcc = false; // 2970
            }
            vcc = false; // 299c
        }
        else
        {
            v5 = asuint(mad(asfloat(v12), asfloat(v27), asfloat(v5))); // 298c
            v28 = asuint(mul_leg(asfloat(v12), asfloat(v27))); // 2990
            v17 = asuint((1.0f - asfloat(v17))); // 2994
            v5 = asuint((asfloat(v5) - asfloat(v24))); // 2998
            vcc = (abs(asfloat(v5)) < asfloat(v28)); // 299c
            v28 = vcc ? v17 : 0x3f800000u; // 29a4
        }
        v5 = asuint((asfloat(v6) + asfloat(v23))); // 29ac
        v24 = asuint((asfloat(v20) + asfloat(v25))); // 29b0
        v6 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 29b4
        v17 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 29b8
        s0 = 0x1b6u; // 29bc
        s1 = 0xc00000u; // 29c0
        s2 = 0x14000000u; // 29c8
        v20 = asuint(mad(asfloat(v6), asfloat(v10), asfloat(v5))); // 29cc
        v23 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v24))); // 29d4
        s3 = 0x0u; // 29dc
        v25 = asuint(mul_leg(asfloat(v22), asfloat(v28))); // 29e0
        v22 = asuint(mul_leg(asfloat(v27), asfloat(v9))); // 29e4
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v20), asfloat(v23)), 0.0f).x); // 29e8
        v20 = asuint((asfloat(v21) + asfloat(v26))); // 29f4
        v21 = asuint(mul_leg(asfloat(v26), asfloat(v9))); // 29f8
        m0 = true; // 29fc
        v27 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v20))); // 2a00
        vcc = (0.0f > asfloat(v23)); // 2a0c
        v28 = 0x7fffffffu & v23; // 2a10
        v23 = vcc ? v11 : v15; // 2a18
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s47) + 1.0f)); // 2a24
            v29 = vcc ? v13 : v16; // 2a2c
            m2 = true; // 2a30
            v30 = asuint((asfloat(v26) - asfloat(v28))); // 2a34
            v31 = asuint((asfloat(v26) - asfloat(v27))); // 2a38
            v26 = 0x3f800000u; // 2a3c
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v30))); // 2a40
            if (asfloat(v31) < asfloat(v29))
            {
                vcc = (asfloat(v28) < asfloat(v27)); // 2a48
                v26 = vcc ? 0x0u : 0xbf800000u; // 2a4c
                v26 = asuint(mad(asfloat(v26), asfloat(v23), 1.0f)); // 2a54
            }
            else
            {
                vcc = false; // 2a48
            }
            vcc = false; // 2a74
        }
        else
        {
            v27 = asuint(mad(asfloat(v12), asfloat(v22), asfloat(v27))); // 2a64
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v22))); // 2a68
            v23 = asuint((1.0f - asfloat(v23))); // 2a6c
            v27 = asuint((asfloat(v27) - asfloat(v28))); // 2a70
            vcc = (abs(asfloat(v27)) < asfloat(v26)); // 2a74
            v26 = vcc ? v23 : 0x3f800000u; // 2a7c
        }
        v23 = asuint((asfloat(v5) + asfloat(v6))); // 2a8c
        v24 = asuint((asfloat(v24) + asfloat(v17))); // 2a90
        s0 = 0x1b6u; // 2a94
        s1 = 0xc00000u; // 2a98
        s2 = 0x14000000u; // 2aa0
        v5 = asuint((asfloat(v18) - asfloat(v23))); // 2aa4
        v19 = asuint((asfloat(v19) - asfloat(v24))); // 2aa8
        s3 = 0x0u; // 2aac
        v5 = asuint(mad(asfloat(v5), asfloat(v10), asfloat(v23))); // 2ab0
        v18 = asuint(mad(asfloat(v19), asfloat(v10), asfloat(v24))); // 2ab8
        v5 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v18)), 0.0f).x); // 2ac4
        vcc = (0.0f > asfloat(v5)); // 2ad4
        v5 = asuint(mul_leg(asfloat(v25), asfloat(v26))); // 2ad8
    }
    // 2adc: whether some lane of the console wave has the bit
    if (g7f && vcc) wave_words[0u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g7f) scc = wave_words[0u + own * WORDS] != 0u;
    if (g7f)
    {
        if (scc)
        {
            v25 = asuint((asfloat(v9) * asfloat(v17))); // 2ae4
            v26 = asuint((asfloat(v9) * asfloat(v6))); // 2ae8
            v19 = asuint((asfloat(v20) + asfloat(v21))); // 2aec
            v20 = asuint((asfloat(v9) * asfloat(v21))); // 2af0
            v18 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v24))); // 2af4
            v17 = asuint(mad(asfloat(v26), asfloat(v10), asfloat(v23))); // 2afc
            v21 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 2b04
            v17 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v17), asfloat(v18)), 0.0f).x); // 2b0c
            m0 = true; // 2b18
            vcc = (0.0f > asfloat(v17)); // 2b20
            v18 = 0x7fffffffu & v17; // 2b24
            v6 = vcc ? 0x3f800000u : 0x0u; // 2b2c
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 2b34
            v6 = asuint((asfloat(v9) * asfloat(v22))); // 2b38
            v17 = vcc ? v11 : v27; // 2b3c
            if (0xffffffffu == v14)
            {
                v22 = asuint((asfloat(s47) + 1.0f)); // 2b48
                v27 = vcc ? v13 : v16; // 2b50
                m2 = true; // 2b54
                v28 = asuint((asfloat(v22) - asfloat(v18))); // 2b58
                v22 = asuint((asfloat(v22) - asfloat(v21))); // 2b5c
                v28 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2b60
                v27 = 0x3f800000u; // 2b64
                if (asfloat(v22) < asfloat(v28))
                {
                    vcc = (asfloat(v18) < asfloat(v21)); // 2b6c
                    v18 = vcc ? 0x0u : 0xbf800000u; // 2b70
                    v27 = asuint(mad(asfloat(v17), asfloat(v18), 1.0f)); // 2b78
                }
                else
                {
                    vcc = false; // 2b6c
                }
                vcc = false; // 2b98
            }
            else
            {
                v21 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v21))); // 2b88
                v22 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 2b8c
                v17 = asuint((1.0f - asfloat(v17))); // 2b90
                v21 = asuint((asfloat(v21) - asfloat(v18))); // 2b94
                vcc = (abs(asfloat(v21)) < asfloat(v22)); // 2b98
                v27 = vcc ? v17 : 0x3f800000u; // 2ba0
            }
            v17 = asuint((asfloat(v23) + asfloat(v26))); // 2ba8
            v22 = asuint((asfloat(v9) * asfloat(v26))); // 2bac
            v18 = asuint((asfloat(v24) + asfloat(v25))); // 2bb0
            v21 = asuint((asfloat(v9) * asfloat(v25))); // 2bb4
            s0 = 0x1b6u; // 2bb8
            s1 = 0xc00000u; // 2bbc
            v23 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 2bc4
            s2 = 0x14000000u; // 2bcc
            v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 2bd0
            s3 = 0x0u; // 2bd8
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 2bdc
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 2be0
            v5 = asuint(mul_leg(asfloat(v27), asfloat(v5))); // 2be4
            v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v24)), 0.0f).x); // 2be8
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 2bf4
            m0 = true; // 2bf8
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 2bfc
            vcc = (0.0f > asfloat(v23)); // 2c08
            v26 = 0x7fffffffu & v23; // 2c0c
            v24 = vcc ? 0x3f800000u : 0x0u; // 2c14
            v24 = asuint((vcc ? asfloat(v15) : 0.0f)); // 2c1c
            v24 = vcc ? v11 : v24; // 2c20
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s47) + 1.0f)); // 2c2c
                v27 = vcc ? v13 : v16; // 2c34
                m2 = true; // 2c38
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 2c3c
                v29 = asuint((asfloat(v23) - asfloat(v25))); // 2c40
                v23 = 0x3f800000u; // 2c44
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2c48
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 2c50
                    v23 = vcc ? 0x0u : 0xbf800000u; // 2c54
                    v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 2c5c
                }
                else
                {
                    vcc = false; // 2c50
                }
                vcc = false; // 2c7c
            }
            else
            {
                v25 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v25))); // 2c6c
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 2c70
                v24 = asuint((1.0f - asfloat(v24))); // 2c74
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 2c78
                vcc = (abs(asfloat(v25)) < asfloat(v23)); // 2c7c
                v23 = vcc ? v24 : 0x3f800000u; // 2c84
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 2c8c
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 2c90
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 2c94
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 2c98
            s0 = 0x1b6u; // 2c9c
            s1 = 0xc00000u; // 2ca0
            s2 = 0x14000000u; // 2ca8
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 2cac
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 2cb4
            s3 = 0x0u; // 2cbc
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 2cc0
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 2cc4
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 2cc8
            v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 2ccc
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 2cd8
            m0 = true; // 2cdc
            vcc = (0.0f > asfloat(v24)); // 2ce4
            v26 = 0x7fffffffu & v24; // 2ce8
            v25 = vcc ? 0x3f800000u : 0x0u; // 2cf0
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 2cf8
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 2cfc
            v24 = vcc ? v11 : v27; // 2d04
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s47) + 1.0f)); // 2d10
                v27 = vcc ? v13 : v16; // 2d18
                m2 = true; // 2d1c
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 2d20
                v29 = asuint((asfloat(v23) - asfloat(v25))); // 2d24
                v23 = 0x3f800000u; // 2d28
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2d2c
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 2d34
                    v23 = vcc ? 0x0u : 0xbf800000u; // 2d38
                    v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 2d40
                }
                else
                {
                    vcc = false; // 2d34
                }
                vcc = false; // 2d60
            }
            else
            {
                v25 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v25))); // 2d50
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 2d54
                v24 = asuint((1.0f - asfloat(v24))); // 2d58
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 2d5c
                vcc = (abs(asfloat(v25)) < asfloat(v23)); // 2d60
                v23 = vcc ? v24 : 0x3f800000u; // 2d68
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 2d70
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 2d74
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 2d78
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 2d7c
            s0 = 0x1b6u; // 2d80
            s1 = 0xc00000u; // 2d84
            s2 = 0x14000000u; // 2d8c
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 2d90
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 2d98
            s3 = 0x0u; // 2da0
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 2da4
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 2da8
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 2dac
            v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 2db0
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 2dbc
            m0 = true; // 2dc0
            v26 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 2dc4
            vcc = (0.0f > asfloat(v24)); // 2dd0
            v25 = vcc ? 0x3f800000u : 0x0u; // 2dd4
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 2ddc
            v25 = 0x7fffffffu & v24; // 2de0
            v24 = vcc ? v11 : v27; // 2de8
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s47) + 1.0f)); // 2df4
                v27 = vcc ? v13 : v16; // 2dfc
                m2 = true; // 2e00
                v28 = asuint((asfloat(v23) - asfloat(v25))); // 2e04
                v29 = asuint((asfloat(v23) - asfloat(v26))); // 2e08
                v23 = 0x3f800000u; // 2e0c
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2e10
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v25) < asfloat(v26)); // 2e18
                    v23 = vcc ? 0x0u : 0xbf800000u; // 2e1c
                    v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 2e24
                }
                else
                {
                    vcc = false; // 2e18
                }
                vcc = false; // 2e44
            }
            else
            {
                v26 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v26))); // 2e34
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 2e38
                v24 = asuint((1.0f - asfloat(v24))); // 2e3c
                v25 = asuint((asfloat(v26) - asfloat(v25))); // 2e40
                vcc = (abs(asfloat(v25)) < asfloat(v23)); // 2e44
                v23 = vcc ? v24 : 0x3f800000u; // 2e4c
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 2e54
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 2e58
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 2e5c
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 2e60
            s0 = 0x1b6u; // 2e64
            s1 = 0xc00000u; // 2e68
            s2 = 0x14000000u; // 2e70
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 2e74
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 2e7c
            s3 = 0x0u; // 2e84
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 2e88
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 2e8c
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 2e90
            v25 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 2e94
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 2ea0
            m0 = true; // 2ea4
            vcc = (0.0f > asfloat(v25)); // 2eac
            v26 = 0x7fffffffu & v25; // 2eb0
            v24 = vcc ? 0x3f800000u : 0x0u; // 2eb8
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 2ec0
            v24 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 2ec4
            v25 = vcc ? v11 : v27; // 2ecc
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s47) + 1.0f)); // 2ed8
                v27 = vcc ? v13 : v16; // 2ee0
                m2 = true; // 2ee4
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 2ee8
                v29 = asuint((asfloat(v23) - asfloat(v24))); // 2eec
                v23 = 0x3f800000u; // 2ef0
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2ef4
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v24)); // 2efc
                    v23 = vcc ? 0x0u : 0xbf800000u; // 2f00
                    v23 = asuint(mad(asfloat(v25), asfloat(v23), 1.0f)); // 2f08
                }
                else
                {
                    vcc = false; // 2efc
                }
                vcc = false; // 2f28
            }
            else
            {
                v24 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v24))); // 2f18
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 2f1c
                v25 = asuint((1.0f - asfloat(v25))); // 2f20
                v24 = asuint((asfloat(v24) - asfloat(v26))); // 2f24
                vcc = (abs(asfloat(v24)) < asfloat(v23)); // 2f28
                v23 = vcc ? v25 : 0x3f800000u; // 2f30
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 2f38
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 2f3c
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 2f40
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 2f44
            s0 = 0x1b6u; // 2f48
            s1 = 0xc00000u; // 2f4c
            s2 = 0x14000000u; // 2f54
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 2f58
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 2f60
            s3 = 0x0u; // 2f68
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 2f6c
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 2f70
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 2f74
            v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 2f78
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 2f84
            m0 = true; // 2f88
            vcc = (0.0f > asfloat(v24)); // 2f90
            v26 = 0x7fffffffu & v24; // 2f94
            v25 = vcc ? 0x3f800000u : 0x0u; // 2f9c
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 2fa4
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 2fa8
            v23 = vcc ? v11 : v27; // 2fb0
            if (0xffffffffu == v14)
            {
                v24 = asuint((asfloat(s47) + 1.0f)); // 2fbc
                v27 = vcc ? v13 : v16; // 2fc4
                m2 = true; // 2fc8
                v28 = asuint((asfloat(v24) - asfloat(v26))); // 2fcc
                v29 = asuint((asfloat(v24) - asfloat(v25))); // 2fd0
                v24 = 0x3f800000u; // 2fd4
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 2fd8
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 2fe0
                    v24 = vcc ? 0x0u : 0xbf800000u; // 2fe4
                    v24 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 2fec
                }
                else
                {
                    vcc = false; // 2fe0
                }
                vcc = false; // 300c
            }
            else
            {
                v25 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v25))); // 2ffc
                v24 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 3000
                v23 = asuint((1.0f - asfloat(v23))); // 3004
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 3008
                vcc = (abs(asfloat(v25)) < asfloat(v24)); // 300c
                v24 = vcc ? v23 : 0x3f800000u; // 3014
            }
            v23 = asuint((asfloat(v17) + asfloat(v22))); // 301c
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 3020
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 3024
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 3028
            s0 = 0x1b6u; // 302c
            s1 = 0xc00000u; // 3030
            s2 = 0x14000000u; // 3038
            v17 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v23))); // 303c
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 3044
            s3 = 0x0u; // 304c
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 3050
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 3054
            v25 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v17), asfloat(v25)), 0.0f).x); // 3058
            m0 = true; // 3068
            v26 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 306c
            vcc = (0.0f > asfloat(v25)); // 3078
            v25 = 0x7fffffffu & v25; // 307c
            v17 = vcc ? 0x3f800000u : 0x0u; // 3084
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 308c
            v17 = asuint(mul_leg(asfloat(v24), asfloat(v5))); // 3090
            v5 = asuint((asfloat(v9) * asfloat(v6))); // 3094
            v24 = vcc ? v11 : v27; // 3098
            if (0xffffffffu == v14)
            {
                v6 = asuint((asfloat(s47) + 1.0f)); // 30a4
                v27 = vcc ? v13 : v16; // 30ac
                m2 = true; // 30b0
                v28 = asuint((asfloat(v6) - asfloat(v25))); // 30b4
                v29 = asuint((asfloat(v6) - asfloat(v26))); // 30b8
                v6 = 0x3f800000u; // 30bc
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 30c0
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v25) < asfloat(v26)); // 30c8
                    v6 = vcc ? 0x0u : 0xbf800000u; // 30cc
                    v6 = asuint(mad(asfloat(v24), asfloat(v6), 1.0f)); // 30d4
                }
                else
                {
                    vcc = false; // 30c8
                }
                vcc = false; // 30f4
            }
            else
            {
                v26 = asuint(mad(asfloat(v5), asfloat(v12), asfloat(v26))); // 30e4
                v6 = asuint(mul_leg(asfloat(v5), asfloat(v12))); // 30e8
                v24 = asuint((1.0f - asfloat(v24))); // 30ec
                v25 = asuint((asfloat(v26) - asfloat(v25))); // 30f0
                vcc = (abs(asfloat(v25)) < asfloat(v6)); // 30f4
                v6 = vcc ? v24 : 0x3f800000u; // 30fc
            }
            v23 = asuint((asfloat(v23) + asfloat(v22))); // 3104
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 3108
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 310c
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 3110
            s0 = 0x1b6u; // 3114
            s1 = 0xc00000u; // 3118
            s2 = 0x14000000u; // 3120
            v23 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v23))); // 3124
            v18 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 3128
            s3 = 0x0u; // 312c
            v6 = asuint(mul_leg(asfloat(v6), asfloat(v17))); // 3130
            v21 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v18)), 0.0f).x); // 3134
            v18 = asuint((asfloat(v19) + asfloat(v20))); // 3140
            v19 = asuint((asfloat(v9) * asfloat(v20))); // 3144
            m0 = true; // 3148
            v18 = asuint(mad(asfloat(v19), asfloat(v10), asfloat(v18))); // 314c
            vcc = (0.0f > asfloat(v21)); // 3154
            v22 = vcc ? 0x3f800000u : 0x0u; // 3158
            v20 = asuint((vcc ? asfloat(v15) : 0.0f)); // 3160
            v15 = 0x7fffffffu & v21; // 3164
            v10 = vcc ? v11 : v20; // 316c
            if (0xffffffffu == v14)
            {
                v5 = asuint((asfloat(s47) + 1.0f)); // 3178
                v9 = vcc ? v13 : v16; // 3180
                m2 = true; // 3184
                v11 = asuint((asfloat(v5) - asfloat(v15))); // 3188
                v12 = asuint((asfloat(v5) - asfloat(v18))); // 318c
                v5 = 0x3f800000u; // 3190
                v9 = asuint(mul_leg(asfloat(v9), asfloat(v11))); // 3194
                if (asfloat(v12) < asfloat(v9))
                {
                    vcc = (asfloat(v15) < asfloat(v18)); // 319c
                    v5 = vcc ? 0x0u : 0xbf800000u; // 31a0
                    v5 = asuint(mad(asfloat(v10), asfloat(v5), 1.0f)); // 31a8
                }
                else
                {
                    vcc = false; // 319c
                }
                vcc = false; // 31cc
            }
            else
            {
                v5 = asuint((asfloat(v9) * asfloat(v5))); // 31b8
                v10 = asuint((1.0f - asfloat(v10))); // 31bc
                v18 = asuint(mad(asfloat(v5), asfloat(v12), asfloat(v18))); // 31c0
                v11 = asuint(mul_leg(asfloat(v5), asfloat(v12))); // 31c4
                v9 = asuint((asfloat(v18) - asfloat(v15))); // 31c8
                vcc = (abs(asfloat(v9)) < asfloat(v11)); // 31cc
                v5 = vcc ? v10 : 0x3f800000u; // 31d4
            }
            v5 = asuint(mul_leg(asfloat(v5), asfloat(v6))); // 31dc
        }
    }
    if (g6t)
    {
        v6 = asuint((-1.0f + asfloat(v5))); // 31e4
        v3 = asuint(saturate(mul_leg(asfloat(v8), asfloat(v3)))); // 31e8
        v6 = asuint(mad(asfloat(v6), asfloat(v7), 1.0f)); // 31f0
        v5 = asuint((asfloat(v5) - asfloat(v6))); // 31f8
        v6 = asuint(saturate(mad(asfloat(v5), asfloat(v3), asfloat(v6)))); // 31fc
        v4 = asuint(mul_leg(asfloat(v6), asfloat(v4))); // 3204
    }
    if (g4t)
    {
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 320c
        v3 = asuint((1.0f - asfloat(v4))); // 3214
        v27 = 0x3f800000u; // 3218
        v4 = asuint(mad(asfloat(s0), asfloat(v3), asfloat(v4))); // 3220
    }
    if (g3f)
    {
        v27 = asuint(tex(e_0_4a0).Load(int3(int2(v16, v20), 0)).x); // 3234
        v28 = v15 >> (0x6u & 31u); // 3240
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 3244
        s25 = buf(e_1_120).Load(b_1_120 + 280u); // 324c
        vcc = (0.0f == asfloat(v31)); // 3254
        v4 = 0x3f800000u; // 3258
        v28 = 0x1u & v28; // 325c
        m0 = (0x1u == v28); // 3260
        vcc = (vcc && m0); // 3268
        s2 = s25 >> 0x1u; // 3270
        s2 = 0x1u & s2; // 3274
        scc = s2 != 0u; // 3274
        scc = s2 == 0x1u; // 3278
        m20 = scc; // 327c
        v27 = asuint((asfloat(v30) - asfloat(v27))); // 3284
        v27 = asuint((1.0f / asfloat(v27))); // 3288
        v27 = asuint(mul_leg(asfloat(s24), asfloat(v27))); // 328c
        v27 = vcc ? v27 : v3; // 3290
        vcc = !m56; // 3294
        v28 = asuint((-75.0f + asfloat(v27))); // 3298
        v28 = asuint(saturate((0.1f * asfloat(v28)))); // 32a0
        v28 = m20 ? v28 : 0x3f800000u; // 32ac
        if (vcc)
        {
            v4 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(s28))); // 32c8
            v26 = asuint(mad(asfloat(v27), asfloat(v26), asfloat(s29))); // 32d0
            v25 = asuint(mad(asfloat(v27), asfloat(v25), asfloat(s30))); // 32d8
            v24 = 0x0u; // 32e0
            v31 = 0x3f800000u; // 32e4
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s22 = t.x; s23 = t.y; } // 32ec
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 32f4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 32f4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 32fc
            v29 = asuint(mul_leg(asfloat(s8), asfloat(v4))); // 3308
            v30 = asuint(mul_leg(asfloat(s12), asfloat(v4))); // 330c
            v4 = asuint(mul_leg(asfloat(s16), asfloat(v4))); // 3310
            v29 = asuint(mad(asfloat(s9), asfloat(v26), asfloat(v29))); // 3314
            v30 = asuint(mad(asfloat(s13), asfloat(v26), asfloat(v30))); // 3318
            v4 = asuint(mad(asfloat(s17), asfloat(v26), asfloat(v4))); // 331c
            v29 = asuint(mad(asfloat(s10), asfloat(v25), asfloat(v29))); // 3320
            v30 = asuint(mad(asfloat(s14), asfloat(v25), asfloat(v30))); // 3324
            v4 = asuint(mad(asfloat(s18), asfloat(v25), asfloat(v4))); // 3328
            v29 = asuint((asfloat(s11) + asfloat(v29))); // 332c
            v30 = asuint((asfloat(s15) + asfloat(v30))); // 3330
            v4 = asuint((asfloat(s19) + asfloat(v4))); // 3334
            v25 = asuint(mad(asfloat(v29), 2.0f, -1.0f)); // 3338
            v26 = asuint(mad(asfloat(v30), 2.0f, -1.0f)); // 3340
            m0 = (abs(asfloat(v25)) <= 1.0f); // 334c
            m2 = (abs(asfloat(v26)) <= 1.0f); // 3354
            v33 = 0x7fffffffu & v25; // 335c
            v34 = 0x7fffffffu & v26; // 3364
            v25 = v24; // 336c
            v26 = v24; // 3370
            m0 = (m0 && m2); // 3374
            m16 = true; // 3378
            if (m0)
            {
                v24 = 0x3f800000u; // 3388
                s0 = 0x92u; // 338c
                s1 = 0xc00000u; // 3390
                s2 = 0x14500000u; // 3398
                s3 = 0x0u; // 33a0
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v29), asfloat(v30)), asfloat(v24)); v24 = asuint(t.x); v25 = asuint(t.y); v26 = asuint(t.z); } // 33a8
                v29 = asuint(max(asfloat(v33), asfloat(v34))); // 33b4
                v29 = asuint((-0.9f + asfloat(v29))); // 33b8
                v31 = asuint(saturate((10.0f * asfloat(v29)))); // 33c0
            }
            v4 = asuint(mad(asfloat(v25), asfloat(v4), (-asfloat(v24)))); // 33d4
            v4 = asuint(max(0.0f, asfloat(v4))); // 33dc
            v4 = asuint(min(asfloat(v26), asfloat(v4))); // 33e0
            v4 = asuint((-1.442695f * asfloat(v4))); // 33e4
            v4 = asuint(exp2(asfloat(v4))); // 33ec
            v4 = asuint(saturate((asfloat(v4) + asfloat(s23)))); // 33f0
            v24 = asuint((asfloat(s22) - asfloat(v4))); // 33f8
            v4 = asuint(mad(asfloat(v24), asfloat(v31), asfloat(v4))); // 33fc
        }
        v10 = uint(int(asfloat(v10))); // 3408
        v21 = uint(int(asfloat(v21))); // 340c
        s0 = s76 & 0x3fu; // 3410
        scc = s0 != 0u; // 3410
        vcc = (0x0u == v22); // 3414
        s16 = s25 & 0x2u; // 3418
        scc = s16 != 0u; // 3418
        v10 = 0x3fu & v10; // 341c
        v24 = 0x3fu & v21; // 3420
        v21 = 0x0u; // 3424
        v10 = asuint(tex_array(e_0_5e0).Load(int4(int3(v24, v10, v21), 0)).x); // 342c
        v24 = asuint(float(s0 & 0xffu)); // 3438
        m0 = (0.0f < asfloat(v32)); // 343c
        m2 = (vcc && m0); // 3444
        v10 = asuint(mad(0.618034f, asfloat(v24), asfloat(v10))); // 344c
        v10 = asuint(fract(asfloat(v10))); // 3454
        cnd = m2; // 3458
        m2 = true; // 3458
        if (cnd)
        {
            v21 = buf(e_0_260).Load(at(b_0_260, v23 * 48u + 12u)); // 346c
            v21 = v21 >> (0x10u & 31u); // 3484
            v21 = buf(e_0_60).Load(at(b_0_60, v21 * 32u + 24u)); // 348c
            v21 = (v21 >> 20u) & 0x1u; // 3498
        }
        v23 = 0x3f800000u; // 34a4
        m2 = true; // 34a8
        if (0x0u != v21)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 34b4
            v21 = asuint(mul_leg(asfloat(s9), asfloat(v8))); // 34c0
            v21 = asuint(mad(asfloat(s8), asfloat(v9), asfloat(v21))); // 34c4
            v21 = asuint(mad(asfloat(s10), asfloat(v7), asfloat(v21))); // 34c8
            v21 = asuint(saturate((5.0f * asfloat(v21)))); // 34cc
            v23 = asuint(mad(-2.0f, asfloat(v21), 3.0f)); // 34d8
            v21 = asuint((asfloat(v21) * asfloat(v21))); // 34e0
            v23 = asuint(saturate(mad((-asfloat(v21)), asfloat(v23), 1.0f))); // 34e4
        }
        v4 = asuint(mul_leg(asfloat(v23), asfloat(v4))); // 34f0
        vcc = (0.0001f < asfloat(v23)); // 34f4
        m24 = true; // 34fc
        v4 = vcc ? v4 : v23; // 3500
        g8t = (0.0001f < asfloat(v4));
    }
    if (g8t)
    {
        v21 = asuint((1.0f - asfloat(v28))); // 3510
        vcc = !m54; // 3514
        if (vcc)
        {
            v23 = m20 ? 0x0u : v21; // 3524
            scc = s16 == 0x0u; // 352c
            if (!scc)
            {
                v16 = utex(e_0_6e0).Load(int3(int2(v16, v20), 0)).x; // 38a8
                v16 = asuint(float(v16 & 0xffu)); // 38b8
                v16 = asuint((0.003921569f * asfloat(v16))); // 38bc
                v23 = asuint(saturate(mad(asfloat(v16), asfloat(v16), asfloat(v23)))); // 38c4
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 3540
                v24 = s2 + v16; // 354c
                v25 = s3 + v20; // 3550
                m2 = true; // 3554
                v24 = asuint(float(v24)); // 3558
                v25 = asuint(float(v25)); // 355c
                v24 = asuint((0.33333334f * asfloat(v24))); // 3560
                v25 = asuint((0.33333334f * asfloat(v25))); // 3568
                v26 = asuint(fract(asfloat(v24))); // 3570
                vcc = (asfloat(v24) >= (-asfloat(v24))); // 3574
                v24 = vcc ? v26 : asuint((-asfloat(v26))); // 357c
                v26 = asuint(fract(asfloat(v25))); // 3584
                vcc = (asfloat(v25) >= (-asfloat(v25))); // 3588
                v24 = asuint((3.0f * asfloat(v24))); // 3590
                v25 = vcc ? v26 : asuint((-asfloat(v26))); // 3598
                v24 = asuint(mad(9.0f, asfloat(v25), asfloat(v24))); // 35a0
                v24 = uint(int(asfloat(v24))); // 35a8
                v24 = s76 + v24; // 35ac
                v25 = mul_hi(0x38e38e39u, v24); // 35b0
                v25 = v25 >> (0x1u & 31u); // 35bc
                v25 = (v25 << (0x3u & 31u)) + v25; // 35c0
                v25 = v24 - v25; // 35c8
                v24 = 0x3f666666u; // 35cc
                if (0x0u != v25)
                {
                    v24 = (v25 << (0x2u & 31u)) + 0x1cu; // 35d8
                    v24 = 0x1cu & v24; // 35e0
                    v24 = (0x18476352u >> (v24 & 31u)) & 0xfu; // 35e4
                    v24 = asuint(float(v24 & 0xffu)); // 35f0
                    v24 = asuint((0.1f * asfloat(v24))); // 35f4
                }
                v25 = asuint((0.5f * asfloat(v24))); // 3600
                v26 = asuint(float(v16)); // 3604
                v16 = v16 >> (0x1u & 31u); // 3610
                v25 = asuint(trunc(asfloat(v25))); // 3614
                v29 = v26; // 3618
                v31 = v26; // 361c
                v24 = asuint(mad(asfloat(v24), 0.5f, (-asfloat(v25)))); // 3620
                v25 = asuint(float(v20)); // 3628
                v20 = v20 >> (0x1u & 31u); // 362c
                v28 = asuint(sin_turns(asfloat(v24))); // 3630
                v30 = v25; // 3634
                v32 = v25; // 3638
                v24 = asuint(cos_turns(asfloat(v24))); // 363c
                v31 = asuint(mad(1.05f, asfloat(v28), asfloat(v31))); // 3640
                v30 = asuint(mad(1.05f, asfloat(v28), asfloat(v30))); // 3648
                v25 = asuint(mad(-1.05f, asfloat(v28), asfloat(v25))); // 3650
                v32 = asuint(mad(1.05f, asfloat(v24), asfloat(v32))); // 3658
                v29 = asuint(mad(-1.05f, asfloat(v24), asfloat(v29))); // 3660
                v26 = asuint(mad(1.05f, asfloat(v24), asfloat(v26))); // 3668
                v28 = uint(asfloat(v30)); // 3670
                v25 = uint(asfloat(v25)); // 3674
                v30 = uint(asfloat(v32)); // 3678
                v24 = uint(asfloat(v29)); // 367c
                v29 = uint(asfloat(v31)); // 3680
                v26 = uint(asfloat(v26)); // 3684
                v28 = v28 >> (0x1u & 31u); // 3688
                v30 = v30 >> (0x1u & 31u); // 368c
                v24 = v24 >> (0x1u & 31u); // 3690
                v29 = v29 >> (0x1u & 31u); // 3694
                v25 = v25 >> (0x1u & 31u); // 3698
                v26 = v26 >> (0x1u & 31u); // 369c
                v31 = asuint(tex(e_0_6a0).Load(int3(int2(v24, v28), 0)).x); // 36a4
                v32 = asuint(tex(e_0_6a0).Load(int3(int2(v29, v30), 0)).x); // 36b0
                v33 = asuint(tex(e_0_6a0).Load(int3(int2(v26, v25), 0)).x); // 36bc
                v34 = asuint(tex(e_0_6a0).Load(int3(int2(v24, v25), 0)).x); // 36c8
                v29 = utex(e_0_6e0).Load(int3(int2(v29, v30), 0)).x; // 36d4
                v28 = utex(e_0_6e0).Load(int3(int2(v24, v28), 0)).x; // 36e0
                v26 = utex(e_0_6e0).Load(int3(int2(v26, v25), 0)).x; // 36ec
                v24 = utex(e_0_6e0).Load(int3(int2(v24, v25), 0)).x; // 36f8
                v16 = utex(e_0_6e0).Load(int3(int2(v16, v20), 0)).x; // 3704
                v25 = asuint((1.0f / abs(asfloat(v31)))); // 3714
                v20 = asuint((1.0f / abs(asfloat(v32)))); // 3720
                v32 = asuint(float(v29 & 0xffu)); // 372c
                v29 = (v29 >> 13u) & 0x1u; // 3730
                v35 = (v24 >> 13u) & 0x1u; // 373c
                v24 = asuint(float(v24 & 0xffu)); // 3744
                v30 = asuint((1.0f / abs(asfloat(v33)))); // 3748
                v25 = asuint(mad((-abs(asfloat(v27))), asfloat(v25), 1.0f)); // 3750
                v33 = (v28 >> 13u) & 0x1u; // 3758
                v29 = asuint(float(v29 & 0xffu)); // 3760
                v24 = asuint((0.003921569f * asfloat(v24))); // 3764
                v31 = asuint((1.0f / abs(asfloat(v34)))); // 376c
                v20 = asuint(mad((-abs(asfloat(v27))), asfloat(v20), 1.0f)); // 3774
                m8 = (0.075f > abs(asfloat(v25))); // 377c
                v25 = asuint((0.003921569f * asfloat(v32))); // 3788
                v34 = (v26 >> 13u) & 0x1u; // 3790
                v33 = asuint(float(v33 & 0xffu)); // 3798
                m2 = (0.075f > abs(asfloat(v20))); // 379c
                v20 = asuint(float(v28 & 0xffu)); // 37a8
                v28 = asuint(mad((-abs(asfloat(v27))), asfloat(v30), 1.0f)); // 37ac
                v30 = m8 ? 0x3f800000u : 0x0u; // 37b4
                v27 = asuint(mad((-abs(asfloat(v27))), asfloat(v31), 1.0f)); // 37bc
                v32 = m2 ? 0x3f800000u : 0x0u; // 37c4
                v26 = asuint(float(v26 & 0xffu)); // 37cc
                m2 = (0.075f > abs(asfloat(v28))); // 37d0
                v20 = asuint((0.003921569f * asfloat(v20))); // 37dc
                v25 = asuint((asfloat(v25) * asfloat(v25))); // 37e4
                v28 = asuint((asfloat(v30) + asfloat(v32))); // 37e8
                v29 = asuint((asfloat(v33) + asfloat(v29))); // 37ec
                v31 = m2 ? 0x3f800000u : 0x0u; // 37f0
                m2 = (0.075f > abs(asfloat(v27))); // 37f8
                v33 = asuint(float(v34 & 0xffu)); // 3804
                v26 = asuint((0.003921569f * asfloat(v26))); // 3808
                v25 = asuint(mul_leg(asfloat(v25), asfloat(v32))); // 3810
                v20 = asuint((asfloat(v20) * asfloat(v20))); // 3814
                v27 = m2 ? 0x3f800000u : 0x0u; // 3818
                v28 = asuint((asfloat(v28) + asfloat(v31))); // 3820
                v32 = v16 >> (0xdu & 31u); // 3828
                v34 = asuint(float(v35 & 0xffu)); // 382c
                v29 = asuint((asfloat(v29) + asfloat(v33))); // 3830
                v16 = asuint(float(v16 & 0xffu)); // 3834
                v25 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v25))); // 3838
                v20 = asuint((asfloat(v28) + asfloat(v27))); // 383c
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 3840
                v28 = 0x1u & v32; // 3844
                v29 = asuint((asfloat(v29) + asfloat(v34))); // 3848
                v16 = asuint((0.003921569f * asfloat(v16))); // 384c
                v24 = asuint((asfloat(v24) * asfloat(v24))); // 3854
                v25 = asuint(mad(asfloat(v26), asfloat(v31), asfloat(v25))); // 3858
                v30 = asuint((1.0f / asfloat(v20))); // 385c
                vcc = (0x1u == v28); // 3860
                m2 = (0.0f < asfloat(v29)); // 3864
                v16 = asuint((asfloat(v16) * asfloat(v16))); // 386c
                v25 = asuint(mad(asfloat(v24), asfloat(v27), asfloat(v25))); // 3870
                vcc = (vcc || m2); // 3874
                m2 = (0.0f == asfloat(v20)); // 3878
                v16 = vcc ? 0x0u : v16; // 3880
                v24 = asuint(mul_leg(asfloat(v25), asfloat(v30))); // 3888
                v16 = m2 ? v16 : v24; // 388c
                v23 = asuint(saturate((asfloat(v16) + asfloat(v23)))); // 3894
                v23 = vcc ? v16 : v23; // 389c
            }
            v4 = asuint(mul_leg(asfloat(v23), asfloat(v4))); // 38d0
        }
        m28 = true; // 38d4
        g9t = (0.0001f < asfloat(v4));
    }
    if (g9t)
    {
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 38e4
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 38ec
        v16 = v11 >> (0x3u & 31u); // 38f4
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 38f8
        v20 = 0x3u & v11; // 3900
        v21 = asuint(saturate(mad(asfloat(v21), -2.0f, 1.0f))); // 3904
        v23 = asuint(mul_leg(asfloat(v7), asfloat(v3))); // 390c
        v16 = 0x1u & v16; // 3910
        vcc = (0x1u == v20); // 3914
        v20 = asuint(mul_leg(asfloat(v8), asfloat(v3))); // 3918
        m2 = (0.0f == asfloat(v21)); // 391c
        m8 = (0x1u == v16); // 3924
        v16 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 392c
        m10 = (vcc || m8); // 3930
        vcc = (m10 && m2); // 3934
        v14 = asuint(mad(asfloat(s19), asfloat(v23), asfloat(v14))); // 393c
        v12 = asuint(mad(asfloat(s19), asfloat(v20), asfloat(v12))); // 3940
        v13 = asuint(mad(asfloat(s19), asfloat(v16), asfloat(v13))); // 3944
        scc = s20 != 0x0u; // 3948
        m32 = scc; // 394c
        m10 = true; // 3950
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 3958
            v16 = s15; // 3964
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 3970
            v16 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(s17))); // 397c
        }
        v23 = s16; // 3988
        v24 = s18; // 398c
        m10 = true; // 3990
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 3998
            v24 = s15; // 39a4
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 39b0
            v24 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(v24))); // 39bc
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 39c4
        m10 = true; // 39cc
        if (vcc)
        {
            v20 = s18; // 39d8
        }
        else
        {
            v20 = asuint(mad(asfloat(s17), asfloat(v21), asfloat(s16))); // 39e8
        }
        m10 = true; // 39f4
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 39fc
            v25 = s15; // 3a08
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 3a14
            v25 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(v23))); // 3a20
        }
        m10 = !m2; // 3a2c
        cnd = m10; // 3a30
        m10 = true; // 3a30
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3a3c
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 3a44
            v23 = asuint((asfloat(s17) - asfloat(s16))); // 3a50
            v26 = asuint((asfloat(v3) - asfloat(s16))); // 3a58
            v27 = asuint((asfloat(s18) - asfloat(v20))); // 3a5c
            v28 = asuint((asfloat(s15) - asfloat(v24))); // 3a60
            v23 = asuint((1.0f / asfloat(v23))); // 3a64
            v23 = asuint(saturate(mul_leg(asfloat(v26), asfloat(v23)))); // 3a68
            v26 = asuint(mad(-2.0f, asfloat(v23), 3.0f)); // 3a70
            v23 = asuint((asfloat(v23) * asfloat(v23))); // 3a78
            v23 = asuint(mul_leg(asfloat(v23), asfloat(v26))); // 3a7c
            v26 = asuint((asfloat(s19) - asfloat(v25))); // 3a80
            v20 = asuint(mad(asfloat(v23), asfloat(v27), asfloat(v20))); // 3a84
            v25 = asuint(mad(asfloat(v26), asfloat(v23), asfloat(v25))); // 3a88
            v24 = asuint(mad(asfloat(v28), asfloat(v23), asfloat(v24))); // 3a8c
        }
        v23 = 0x3f666666u; // 3a94
        m8 = !m8; // 3a9c
        cnd = m8; // 3aa0
        m8 = true; // 3aa0
        if (cnd)
        {
            s10 = buf(e_1_120).Load(b_1_120 + 276u); // 3aa8
            v23 = s10; // 3ab4
        }
        v11 = v11 >> (0x6u & 31u); // 3abc
        v11 = 0x1u & v11; // 3ac0
        m8 = (0x1u == v11); // 3ac4
        m8 = (m8 || vcc); // 3acc
        m16 = true; // 3ad4
        if (m8)
        {
            v11 = asuint(mul_leg(asfloat(v19), asfloat(v8))); // 3adc
            s8 = 0x3ba3d70au; // 3ae0
            v15 = asuint(mad(0.005f, asfloat(v10), asfloat(s8))); // 3ae8
            v11 = asuint(mad(asfloat(v17), asfloat(v9), asfloat(v11))); // 3af4
            v11 = asuint(mad(asfloat(v18), asfloat(v7), asfloat(v11))); // 3af8
            v11 = asuint((asfloat(v11) * asfloat(v11))); // 3afc
            v11 = asuint(saturate(mad((-asfloat(v11)), asfloat(v11), 1.0f))); // 3b00
            v11 = asuint(mul_leg(asfloat(v11), asfloat(v15))); // 3b08
            v13 = asuint(mad(asfloat(v11), asfloat(v17), asfloat(v13))); // 3b0c
            v12 = asuint(mad(asfloat(v11), asfloat(v19), asfloat(v12))); // 3b10
            v14 = asuint(mad(asfloat(v11), asfloat(v18), asfloat(v14))); // 3b14
        }
        else
        {
            v11 = 0xc20u & v15; // 3b20
            m10 = (0x5u != v22); // 3b28
            m8 = (0x0u == v11); // 3b30
            m0 = (m0 && m8); // 3b38
            m0 = (m0 && m10); // 3b3c
            cnd = m0; // 3b40
            m0 = true; // 3b40
            if (cnd)
            {
                v11 = asuint(mul_leg(asfloat(v19), asfloat(v8))); // 3b44
                s8 = 0x3ba3d70au; // 3b48
                v15 = asuint(mad(0.005f, asfloat(v10), asfloat(s8))); // 3b50
                v11 = asuint(mad(asfloat(v17), asfloat(v9), asfloat(v11))); // 3b5c
                v11 = asuint(mad(asfloat(v18), asfloat(v7), asfloat(v11))); // 3b60
                v11 = asuint((asfloat(v11) * asfloat(v11))); // 3b64
                v11 = asuint(saturate(mad((-asfloat(v11)), asfloat(v11), 1.0f))); // 3b68
                v11 = asuint(mul_leg(asfloat(v11), asfloat(v15))); // 3b70
                v13 = asuint(mad(asfloat(v11), asfloat(v17), asfloat(v13))); // 3b74
                v12 = asuint(mad(asfloat(v11), asfloat(v19), asfloat(v12))); // 3b78
                v14 = asuint(mad(asfloat(v11), asfloat(v18), asfloat(v14))); // 3b7c
            }
            else
            {
                s8 = 0x3ba3d70au; // 3b48
            }
        }
        v11 = 0x3ecccccdu; // 3b84
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 3b8c
        v18 = vcc ? v11 : 0x40200000u; // 3b94
        v11 = asuint(sqrt(asfloat(v24))); // 3b9c
        v15 = asuint(max(asfloat(v3), asfloat(v18))); // 3ba0
        v15 = asuint(mul_leg(asfloat(v15), asfloat(v25))); // 3ba4
        cnd = m2; // 3ba8
        m2 = true; // 3ba8
        if (cnd)
        {
            v17 = 0x3e4ccccdu; // 3bb0
            v17 = vcc ? v17 : 0x41000000u; // 3bb8
            v15 = asuint(min(asfloat(v17), asfloat(v15))); // 3bc0
            v17 = s8; // 3bc8
        }
        else
        {
            v17 = asuint(mad(0.65f, asfloat(v21), 1.0f)); // 3bd4
            s0 = s8 & 0xffffffefu; // 3be4
            scc = s0 != 0u; // 3be4
            v18 = s0; // 3bec
            m0 = (asfloat(v21) > asfloat(v10)); // 3bf0
            v15 = asuint(mad(asfloat(v15), asfloat(v17), -8.0f)); // 3bf8
            v17 = m0 ? v18 : s8; // 3c00
            v15 = asuint(mad(asfloat(v15), asfloat(v21), 8.0f)); // 3c08
        }
        v8 = asuint(mul_leg(asfloat(s13), asfloat(v8))); // 3c14
        v19 = 0xfffffffdu + v22; // 3c18
        v18 = asuint(mul_leg(asfloat(s13), asfloat(v15))); // 3c1c
        m8 = !vcc; // 3c24
        v8 = asuint(mad(asfloat(s12), asfloat(v9), asfloat(v8))); // 3c28
        m0 = (0x1u < v19); // 3c2c
        v9 = asuint(mul_leg(asfloat(s12), asfloat(v15))); // 3c34
        v15 = asuint(mul_leg(asfloat(s14), asfloat(v15))); // 3c38
        v8 = asuint(mad(asfloat(s14), asfloat(v7), asfloat(v8))); // 3c3c
        m0 = (m0 && m8); // 3c40
        m2 = (asfloat(0x80000000u) > asfloat(v8)); // 3c44
        v8 = 0x3c4ccccdu; // 3c50
        v7 = m2 ? 0x3f800000u : 0x0u; // 3c58
        cnd = m0; // 3c60
        m0 = true; // 3c60
        if (cnd)
        {
            s2 = buf(e_1_120).Load(b_1_120 + 156u); // 3c68
            v8 = s2; // 3c74
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3c84
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3c84
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3c84
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3c84
        v9 = asuint((asfloat(v13) - asfloat(v9))); // 3c8c
        v18 = asuint((asfloat(v12) - asfloat(v18))); // 3c90
        v15 = asuint((asfloat(v14) - asfloat(v15))); // 3c94
        v24 = 0x40c00000u; // 3c98
        v24 = vcc ? v24 : 0x42000000u; // 3ca0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s40 = t.x; s41 = t.y; } // 3cac
        v19 = asuint(mul_leg(asfloat(s11), asfloat(v9))); // 3cb4
        v21 = asuint(mul_leg(asfloat(s9), asfloat(v9))); // 3cb8
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s34 = t.x; s35 = t.y; } // 3cbc
        v22 = asuint(mul_leg(asfloat(s8), asfloat(v9))); // 3cc4
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s8 = t.x; s9 = t.y; } // 3cc8
        v19 = asuint(mad(asfloat(s15), asfloat(v18), asfloat(v19))); // 3cd0
        v21 = asuint(mad(asfloat(s13), asfloat(v18), asfloat(v21))); // 3cd4
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s0 = t.x; s1 = t.y; } // 3cd8
        v22 = asuint(mad(asfloat(s12), asfloat(v18), asfloat(v22))); // 3ce0
        v9 = asuint(mul_leg(asfloat(s10), asfloat(v9))); // 3ce4
        v19 = asuint(mad(asfloat(s19), asfloat(v15), asfloat(v19))); // 3ce8
        v21 = asuint(mad(asfloat(s17), asfloat(v15), asfloat(v21))); // 3cec
        v22 = asuint(mad(asfloat(s16), asfloat(v15), asfloat(v22))); // 3cf0
        v9 = asuint(mad(asfloat(s14), asfloat(v18), asfloat(v9))); // 3cf4
        v19 = asuint((asfloat(s23) + asfloat(v19))); // 3cf8
        v25 = asuint(((-asfloat(s21)) - asfloat(v21))); // 3cfc
        v21 = asuint((1.0f / asfloat(v24))); // 3d04
        v22 = asuint((asfloat(s20) + asfloat(v22))); // 3d08
        v26 = asuint(mul_leg(asfloat(s41), asfloat(v13))); // 3d10
        v13 = asuint(mul_leg(asfloat(s40), asfloat(v13))); // 3d14
        v29 = asuint(((asfloat(v25) + asfloat(v19)) * 0.5f)); // 3d18
        v28 = asuint((1.0f / asfloat(v19))); // 3d20
        v19 = asuint(((asfloat(v22) + asfloat(v19)) * 0.5f)); // 3d24
        v26 = asuint(mad(asfloat(s35), asfloat(v12), asfloat(v26))); // 3d2c
        v9 = asuint(mad(asfloat(s18), asfloat(v15), asfloat(v9))); // 3d30
        v13 = asuint(mad(asfloat(s34), asfloat(v12), asfloat(v13))); // 3d34
        v26 = asuint(mad(asfloat(s9), asfloat(v14), asfloat(v26))); // 3d38
        v9 = asuint((asfloat(s22) + asfloat(v9))); // 3d3c
        v13 = asuint(mad(asfloat(s8), asfloat(v14), asfloat(v13))); // 3d40
        v18 = asuint(mad(asfloat(v29), asfloat(v28), (-asfloat(v6)))); // 3d44
        v15 = asuint(mad(asfloat(v19), asfloat(v28), (-asfloat(v5)))); // 3d4c
        v12 = asuint((asfloat(s1) + asfloat(v26))); // 3d54
        v27 = asuint(mul_leg(asfloat(v9), asfloat(v28))); // 3d58
        v13 = asuint((asfloat(s0) + asfloat(v13))); // 3d5c
        v22 = asuint(mul_leg(asfloat(v18), asfloat(v21))); // 3d60
        v25 = asuint(mul_leg(asfloat(v15), asfloat(v21))); // 3d64
        v12 = asuint((1.0f / asfloat(v12))); // 3d68
        v15 = v17 >> (0x2u & 31u); // 3d6c
        v18 = m32 ? 0x40000000u : 0x3f800000u; // 3d70
        v14 = asuint(mul_leg(asfloat(s49), asfloat(v22))); // 3d78
        v9 = asuint(mul_leg(asfloat(s48), asfloat(v25))); // 3d7c
        v19 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // 3d80
        v15 = 0x1u & v15; // 3d84
        v31 = asuint(mul_leg(asfloat(v25), asfloat(v18))); // 3d88
        v14 = asuint((asfloat(v14) * asfloat(v14))); // 3d8c
        v32 = asuint(mul_leg(asfloat(v22), asfloat(v18))); // 3d90
        v26 = asuint(mul_leg(asfloat(v13), asfloat(v12))); // 3d94
        m0 = (0x1u == v15); // 3d9c
        v14 = asuint(mad(asfloat(v9), asfloat(v9), asfloat(v14))); // 3da4
        v9 = asuint(mad(asfloat(v12), (-asfloat(v13)), asfloat(v27))); // 3da8
        v12 = 0x3f800000u; // 3db0
        v15 = m0 ? v23 : v11; // 3db4
        v13 = m0 ? v20 : v16; // 3dbc
        v30 = asuint(rsqrt(asfloat(v14))); // 3dc4
        v24 = asuint(mul_leg(asfloat(v9), asfloat(v21))); // 3dc8
        v9 = v17 >> (0x9u & 31u); // 3dcc
        v14 = 0x3f933333u; // 3dd0
        m0 = true; // 3dd8
        v33 = asuint(mul_leg(asfloat(v24), asfloat(v18))); // 3ddc
        v34 = 0x1u & v9; // 3de0
        v9 = vcc ? v14 : 0x3fa00000u; // 3de4
        v14 = 0xffffffffu; // 3dec
        v18 = asuint(mul_leg(asfloat(v29), asfloat(v28))); // 3df0
        v26 = asuint(mad(asfloat(v33), asfloat(v30), asfloat(v26))); // 3df4
        v6 = asuint(mad(asfloat(v32), asfloat(v30), asfloat(v6))); // 3df8
        v5 = asuint(mad(asfloat(v31), asfloat(v30), asfloat(v5))); // 3dfc
        if (0x1u == v34)
        {
            v12 = asuint((asfloat(v27) - asfloat(v26))); // 3e04
            v14 = asuint((asfloat(v26) - asfloat(v12))); // 3e08
            v12 = asuint(max(abs(asfloat(v12)), asfloat(v14))); // 3e0c
            v14 = 0x0u; // 3e14
        }
        v23 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v5))); // 3e24
        v27 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v6))); // 3e2c
        v28 = 0x20u & v17; // 3e34
        v20 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v26))); // 3e38
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 3e44
        s1 = 0xc00000u; // 3e4c
        s2 = 0x14000000u; // 3e54
        s3 = 0x0u; // 3e58
        s0 = s0 << 0x5u; // 3e60
        h8 = s0; // 3e64
        s0 = 0x1b6u; // 3e6c
        m6 = true; // 3e70
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v27)), 0.0f).x); // 3e78
        vcc = (0.0f > asfloat(v23)); // 3e88
        v23 = 0x7fffffffu & v23; // 3e8c
        v27 = vcc ? v11 : v15; // 3e94
        g10t = (0x0u == v28);
        g10f = !((0x0u == v28));
    }
    if (g10t)
    {
        m2 = true; // 3ea0
        if (0xffffffffu == v14)
        {
            v18 = asuint((asfloat(s31) + 1.0f)); // 3eac
            v19 = vcc ? v13 : v16; // 3eb4
            m16 = true; // 3eb8
            v28 = asuint((asfloat(v18) - asfloat(v23))); // 3ebc
            v29 = asuint((asfloat(v18) - asfloat(v20))); // 3ec0
            v18 = 0x3f800000u; // 3ec4
            v19 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // 3ec8
            if (asfloat(v29) < asfloat(v19))
            {
                m0 = (asfloat(v23) < asfloat(v20)); // 3ed0
                v18 = m0 ? 0x0u : 0xbf800000u; // 3ed8
                v18 = asuint(mad(asfloat(v18), asfloat(v27), 1.0f)); // 3ee0
            }
            else
            {
                m0 = false; // 3ed0
            }
            m0 = false; // 3f00
        }
        else
        {
            v20 = asuint(mad(asfloat(v12), asfloat(v21), asfloat(v20))); // 3ef0
            v18 = asuint(mul_leg(asfloat(v12), asfloat(v21))); // 3ef4
            v19 = asuint((asfloat(v20) - asfloat(v23))); // 3ef8
            v20 = asuint((1.0f - asfloat(v27))); // 3efc
            m0 = (abs(asfloat(v19)) < asfloat(v18)); // 3f00
            v18 = m0 ? v20 : 0x3f800000u; // 3f08
        }
        v19 = asuint((asfloat(v5) + asfloat(v25))); // 3f14
        v23 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 3f18
        v20 = asuint((asfloat(v6) + asfloat(v22))); // 3f1c
        v27 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 3f20
        s0 = 0x1b6u; // 3f24
        s1 = 0xc00000u; // 3f28
        v5 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v19))); // 3f30
        s2 = 0x14000000u; // 3f38
        v6 = asuint(mad(asfloat(v27), asfloat(v10), asfloat(v20))); // 3f3c
        s3 = 0x0u; // 3f44
        v25 = asuint((asfloat(v26) + asfloat(v24))); // 3f48
        v24 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 3f4c
        v6 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v6)), 0.0f).x); // 3f50
        v5 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 3f58
        m2 = true; // 3f5c
        v21 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v25))); // 3f60
        m0 = (0.0f > asfloat(v6)); // 3f6c
        v22 = 0x7fffffffu & v6; // 3f74
        v6 = m0 ? v11 : v15; // 3f7c
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s31) + 1.0f)); // 3f8c
            v28 = m0 ? v13 : v16; // 3f94
            m16 = true; // 3f9c
            v29 = asuint((asfloat(v26) - asfloat(v22))); // 3fa0
            v30 = asuint((asfloat(v26) - asfloat(v21))); // 3fa4
            v26 = 0x3f800000u; // 3fa8
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 3fac
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v22) < asfloat(v21)); // 3fb4
                v21 = m0 ? 0x0u : 0xbf800000u; // 3fbc
                v26 = asuint(mad(asfloat(v21), asfloat(v6), 1.0f)); // 3fc4
            }
            else
            {
                m0 = false; // 3fb4
            }
            m0 = false; // 3fe4
        }
        else
        {
            v21 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v21))); // 3fd4
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 3fd8
            v6 = asuint((1.0f - asfloat(v6))); // 3fdc
            v21 = asuint((asfloat(v21) - asfloat(v22))); // 3fe0
            m0 = (abs(asfloat(v21)) < asfloat(v26)); // 3fe4
            v26 = m0 ? v6 : 0x3f800000u; // 3fec
        }
        v6 = asuint((asfloat(v19) + asfloat(v23))); // 3ff8
        v22 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 3ffc
        v20 = asuint((asfloat(v20) + asfloat(v27))); // 4000
        v23 = asuint(mul_leg(asfloat(v27), asfloat(v9))); // 4004
        s0 = 0x1b6u; // 4008
        s1 = 0xc00000u; // 400c
        v19 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v6))); // 4014
        s2 = 0x14000000u; // 401c
        v21 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v20))); // 4020
        s3 = 0x0u; // 4028
        v28 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v19), asfloat(v21)), 0.0f).x); // 402c
        v21 = asuint((asfloat(v25) + asfloat(v24))); // 4038
        v24 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 403c
        v19 = asuint(mul_leg(asfloat(v26), asfloat(v18))); // 4040
        v25 = asuint(mul_leg(asfloat(v5), asfloat(v9))); // 4044
        m2 = true; // 4048
        v27 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v21))); // 404c
        m0 = (0.0f > asfloat(v28)); // 4058
        v26 = 0x7fffffffu & v28; // 4060
        v18 = m0 ? v11 : v15; // 4068
        if (0xffffffffu == v14)
        {
            v5 = asuint((asfloat(s31) + 1.0f)); // 4078
            v28 = m0 ? v13 : v16; // 4080
            m16 = true; // 4088
            v29 = asuint((asfloat(v5) - asfloat(v26))); // 408c
            v30 = asuint((asfloat(v5) - asfloat(v27))); // 4090
            v5 = 0x3f800000u; // 4094
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 4098
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v26) < asfloat(v27)); // 40a0
                v5 = m0 ? 0x0u : 0xbf800000u; // 40a8
                v5 = asuint(mad(asfloat(v5), asfloat(v18), 1.0f)); // 40b0
            }
            else
            {
                m0 = false; // 40a0
            }
            m0 = false; // 40d0
        }
        else
        {
            v27 = asuint(mad(asfloat(v12), asfloat(v25), asfloat(v27))); // 40c0
            v5 = asuint(mul_leg(asfloat(v12), asfloat(v25))); // 40c4
            v18 = asuint((1.0f - asfloat(v18))); // 40c8
            v26 = asuint((asfloat(v27) - asfloat(v26))); // 40cc
            m0 = (abs(asfloat(v26)) < asfloat(v5)); // 40d0
            v5 = m0 ? v18 : 0x3f800000u; // 40d8
        }
        v26 = asuint((asfloat(v6) + asfloat(v22))); // 40e4
        v27 = asuint((asfloat(v20) + asfloat(v23))); // 40e8
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 40ec
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 40f0
        s0 = 0x1b6u; // 40f4
        s1 = 0xc00000u; // 40f8
        s2 = 0x14000000u; // 4100
        v20 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v26))); // 4104
        v18 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v27))); // 410c
        s3 = 0x0u; // 4114
        v6 = asuint((asfloat(v21) + asfloat(v24))); // 4118
        v5 = asuint(mul_leg(asfloat(v19), asfloat(v5))); // 411c
        v19 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 4120
        v20 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v20), asfloat(v18)), 0.0f).x); // 4124
        v18 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 4130
        m2 = true; // 4134
        v21 = asuint(mad(asfloat(v18), asfloat(v10), asfloat(v6))); // 4138
        m0 = (0.0f > asfloat(v20)); // 4144
        v25 = 0x7fffffffu & v20; // 414c
        v20 = m0 ? v11 : v15; // 4154
        if (0xffffffffu == v14)
        {
            v24 = asuint((asfloat(s31) + 1.0f)); // 4164
            v28 = m0 ? v13 : v16; // 416c
            m16 = true; // 4174
            v29 = asuint((asfloat(v24) - asfloat(v25))); // 4178
            v30 = asuint((asfloat(v24) - asfloat(v21))); // 417c
            v24 = 0x3f800000u; // 4180
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 4184
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v25) < asfloat(v21)); // 418c
                v21 = m0 ? 0x0u : 0xbf800000u; // 4194
                v24 = asuint(mad(asfloat(v21), asfloat(v20), 1.0f)); // 419c
            }
            else
            {
                m0 = false; // 418c
            }
            m0 = false; // 41bc
        }
        else
        {
            v21 = asuint(mad(asfloat(v12), asfloat(v19), asfloat(v21))); // 41ac
            v24 = asuint(mul_leg(asfloat(v12), asfloat(v19))); // 41b0
            v20 = asuint((1.0f - asfloat(v20))); // 41b4
            v21 = asuint((asfloat(v21) - asfloat(v25))); // 41b8
            m0 = (abs(asfloat(v21)) < asfloat(v24)); // 41bc
            v24 = m0 ? v20 : 0x3f800000u; // 41c4
        }
        v20 = asuint((asfloat(v26) + asfloat(v22))); // 41d0
        v21 = asuint((asfloat(v27) + asfloat(v23))); // 41d4
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 41d8
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 41dc
        s0 = 0x1b6u; // 41e0
        s1 = 0xc00000u; // 41e4
        s2 = 0x14000000u; // 41ec
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 41f0
        v26 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v21))); // 41f8
        s3 = 0x0u; // 4200
        v17 = 0x10u & v17; // 4204
        v6 = asuint((asfloat(v6) + asfloat(v18))); // 4208
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v24))); // 420c
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v26)), 0.0f).x); // 4210
        m0 = (0x0u == v17); // 421c
        v17 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 4224
        v18 = asuint(mul_leg(asfloat(v19), asfloat(v9))); // 4228
        m2 = (0.0f > asfloat(v26)); // 4230
        v26 = 0x7fffffffu & v26; // 4238
        m16 = (m0 || m2); // 4240
        v25 = m16 ? 0x3f800000u : 0x0u; // 4244
        m16 = true; // 424c
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 4250
        v25 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 4254
        v19 = m2 ? v11 : v27; // 425c
        if (0xffffffffu == v14)
        {
            v24 = asuint((asfloat(s31) + 1.0f)); // 426c
            v27 = m2 ? v13 : v16; // 4274
            m18 = true; // 427c
            v28 = asuint((asfloat(v24) - asfloat(v26))); // 4280
            v29 = asuint((asfloat(v24) - asfloat(v25))); // 4284
            v24 = 0x3f800000u; // 4288
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 428c
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v25)); // 4294
                v24 = m2 ? 0x0u : 0xbf800000u; // 429c
                v24 = asuint(mad(asfloat(v19), asfloat(v24), 1.0f)); // 42a4
            }
            else
            {
                m2 = false; // 4294
            }
            m2 = false; // 42c4
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v25))); // 42b4
            v24 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 42b8
            v19 = asuint((1.0f - asfloat(v19))); // 42bc
            v25 = asuint((asfloat(v25) - asfloat(v26))); // 42c0
            m2 = (abs(asfloat(v25)) < asfloat(v24)); // 42c4
            v24 = m2 ? v19 : 0x3f800000u; // 42cc
        }
        v19 = asuint((asfloat(v20) + asfloat(v22))); // 42d8
        v20 = asuint((asfloat(v21) + asfloat(v23))); // 42dc
        v21 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 42e0
        v22 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 42e4
        s16 = 0x1b6u; // 42e8
        s17 = 0xc00000u; // 42ec
        s18 = 0x14000000u; // 42f4
        v23 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 42f8
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 4300
        s19 = 0x0u; // 4308
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 430c
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 4310
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v24))); // 4314
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // 4318
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 4324
        m2 = (0.0f > asfloat(v23)); // 432c
        v26 = 0x7fffffffu & v23; // 4334
        m16 = (m0 || m2); // 433c
        v25 = m16 ? 0x3f800000u : 0x0u; // 4340
        m16 = true; // 4348
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 434c
        v25 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 4350
        v24 = m2 ? v11 : v27; // 4358
        if (0xffffffffu == v14)
        {
            v23 = asuint((asfloat(s31) + 1.0f)); // 4368
            v27 = m2 ? v13 : v16; // 4370
            m18 = true; // 4378
            v28 = asuint((asfloat(v23) - asfloat(v26))); // 437c
            v29 = asuint((asfloat(v23) - asfloat(v25))); // 4380
            v23 = 0x3f800000u; // 4384
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4388
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v25)); // 4390
                v23 = m2 ? 0x0u : 0xbf800000u; // 4398
                v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 43a0
            }
            else
            {
                m2 = false; // 4390
            }
            m2 = false; // 43c0
        }
        else
        {
            v25 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v25))); // 43b0
            v23 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 43b4
            v24 = asuint((1.0f - asfloat(v24))); // 43b8
            v25 = asuint((asfloat(v25) - asfloat(v26))); // 43bc
            m2 = (abs(asfloat(v25)) < asfloat(v23)); // 43c0
            v23 = m2 ? v24 : 0x3f800000u; // 43c8
        }
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 43d4
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 43d8
        v21 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 43dc
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 43e0
        s16 = 0x1b6u; // 43e4
        s17 = 0xc00000u; // 43e8
        s18 = 0x14000000u; // 43f0
        v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 43f4
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 43fc
        s19 = 0x0u; // 4404
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 4408
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 440c
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v23))); // 4410
        v25 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 4414
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 4420
        m2 = (0.0f > asfloat(v25)); // 4428
        v26 = 0x7fffffffu & v25; // 4430
        m16 = (m0 || m2); // 4438
        v24 = m16 ? 0x3f800000u : 0x0u; // 443c
        m16 = true; // 4444
        v27 = asuint(mul_leg(asfloat(v24), asfloat(v15))); // 4448
        v24 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 444c
        v25 = m2 ? v11 : v27; // 4454
        if (0xffffffffu == v14)
        {
            v23 = asuint((asfloat(s31) + 1.0f)); // 4464
            v27 = m2 ? v13 : v16; // 446c
            m18 = true; // 4474
            v28 = asuint((asfloat(v23) - asfloat(v26))); // 4478
            v29 = asuint((asfloat(v23) - asfloat(v24))); // 447c
            v23 = 0x3f800000u; // 4480
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4484
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v26) < asfloat(v24)); // 448c
                v23 = m2 ? 0x0u : 0xbf800000u; // 4494
                v23 = asuint(mad(asfloat(v25), asfloat(v23), 1.0f)); // 449c
            }
            else
            {
                m2 = false; // 448c
            }
            m2 = false; // 44bc
        }
        else
        {
            v24 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v24))); // 44ac
            v23 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 44b0
            v25 = asuint((1.0f - asfloat(v25))); // 44b4
            v24 = asuint((asfloat(v24) - asfloat(v26))); // 44b8
            m2 = (abs(asfloat(v24)) < asfloat(v23)); // 44bc
            v23 = m2 ? v25 : 0x3f800000u; // 44c4
        }
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 44d0
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 44d4
        v21 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 44d8
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 44dc
        s16 = 0x1b6u; // 44e0
        s17 = 0xc00000u; // 44e4
        s18 = 0x14000000u; // 44ec
        v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 44f0
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 44f8
        s19 = 0x0u; // 4500
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 4504
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 4508
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v23))); // 450c
        v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 4510
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 451c
        v26 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 4520
        m2 = (0.0f > asfloat(v24)); // 452c
        m16 = (m0 || m2); // 4534
        v25 = m16 ? 0x3f800000u : 0x0u; // 4538
        m16 = true; // 4540
        v27 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 4544
        v25 = 0x7fffffffu & v24; // 4548
        v24 = m2 ? v11 : v27; // 4550
        if (0xffffffffu == v14)
        {
            v23 = asuint((asfloat(s31) + 1.0f)); // 4560
            v27 = m2 ? v13 : v16; // 4568
            m18 = true; // 4570
            v28 = asuint((asfloat(v23) - asfloat(v25))); // 4574
            v29 = asuint((asfloat(v23) - asfloat(v26))); // 4578
            v23 = 0x3f800000u; // 457c
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4580
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v25) < asfloat(v26)); // 4588
                v23 = m2 ? 0x0u : 0xbf800000u; // 4590
                v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 4598
            }
            else
            {
                m2 = false; // 4588
            }
            m2 = false; // 45b8
        }
        else
        {
            v26 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v26))); // 45a8
            v23 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 45ac
            v24 = asuint((1.0f - asfloat(v24))); // 45b0
            v25 = asuint((asfloat(v26) - asfloat(v25))); // 45b4
            m2 = (abs(asfloat(v25)) < asfloat(v23)); // 45b8
            v23 = m2 ? v24 : 0x3f800000u; // 45c0
        }
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 45cc
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 45d0
        v21 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 45d4
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 45d8
        s16 = 0x1b6u; // 45dc
        s17 = 0xc00000u; // 45e0
        s18 = 0x14000000u; // 45e8
        v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v19))); // 45ec
        v25 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 45f4
        s19 = 0x0u; // 45fc
        v6 = asuint((asfloat(v6) + asfloat(v17))); // 4600
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 4604
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v23))); // 4608
        v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 460c
        v18 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 4618
        v26 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v6))); // 461c
        m2 = (0.0f > asfloat(v24)); // 4628
        v24 = 0x7fffffffu & v24; // 4630
        m16 = (m0 || m2); // 4638
        v25 = m16 ? 0x3f800000u : 0x0u; // 463c
        m16 = true; // 4644
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v15))); // 4648
        v23 = m2 ? v11 : v25; // 464c
        if (0xffffffffu == v14)
        {
            v25 = asuint((asfloat(s31) + 1.0f)); // 465c
            v27 = m2 ? v13 : v16; // 4664
            m18 = true; // 466c
            v28 = asuint((asfloat(v25) - asfloat(v24))); // 4670
            v29 = asuint((asfloat(v25) - asfloat(v26))); // 4674
            v25 = 0x3f800000u; // 4678
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 467c
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v24) < asfloat(v26)); // 4684
                v24 = m2 ? 0x0u : 0xbf800000u; // 468c
                v25 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 4694
            }
            else
            {
                m2 = false; // 4684
            }
            m2 = false; // 46b4
        }
        else
        {
            v26 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v26))); // 46a4
            v25 = asuint(mul_leg(asfloat(v12), asfloat(v18))); // 46a8
            v23 = asuint((1.0f - asfloat(v23))); // 46ac
            v24 = asuint((asfloat(v26) - asfloat(v24))); // 46b0
            m2 = (abs(asfloat(v24)) < asfloat(v25)); // 46b4
            v25 = m2 ? v23 : 0x3f800000u; // 46bc
        }
        v20 = asuint((asfloat(v20) + asfloat(v22))); // 46c8
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 46cc
        v19 = asuint((asfloat(v19) + asfloat(v21))); // 46d0
        v23 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 46d4
        s16 = 0x1b6u; // 46d8
        s17 = 0xc00000u; // 46dc
        v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v20))); // 46e4
        s18 = 0x14000000u; // 46ec
        v21 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v19))); // 46f0
        s19 = 0x0u; // 46f8
        v5 = asuint(mul_leg(asfloat(v5), asfloat(v25))); // 46fc
        v25 = asuint(mul_leg(asfloat(v18), asfloat(v9))); // 4700
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v21), asfloat(v24)), 0.0f).x); // 4704
        v21 = asuint((asfloat(v6) + asfloat(v17))); // 4710
        v24 = asuint(mul_leg(asfloat(v17), asfloat(v9))); // 4714
        v17 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v21))); // 4718
        m2 = (0.0f > asfloat(v26)); // 4724
        v18 = 0x7fffffffu & v26; // 472c
        m16 = (m0 || m2); // 4734
        v27 = m16 ? 0x3f800000u : 0x0u; // 4738
        m16 = true; // 4740
        v6 = asuint(mul_leg(asfloat(v27), asfloat(v15))); // 4744
        v6 = m2 ? v11 : v6; // 4748
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s31) + 1.0f)); // 4758
            v27 = m2 ? v13 : v16; // 4760
            m18 = true; // 4768
            v28 = asuint((asfloat(v26) - asfloat(v18))); // 476c
            v29 = asuint((asfloat(v26) - asfloat(v17))); // 4770
            v26 = 0x3f800000u; // 4774
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4778
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v18) < asfloat(v17)); // 4780
                v17 = m2 ? 0x0u : 0xbf800000u; // 4788
                v26 = asuint(mad(asfloat(v6), asfloat(v17), 1.0f)); // 4790
            }
            else
            {
                m2 = false; // 4780
            }
            m2 = false; // 47b0
        }
        else
        {
            v17 = asuint(mad(asfloat(v12), asfloat(v25), asfloat(v17))); // 47a0
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v25))); // 47a4
            v6 = asuint((1.0f - asfloat(v6))); // 47a8
            v17 = asuint((asfloat(v17) - asfloat(v18))); // 47ac
            m2 = (abs(asfloat(v17)) < asfloat(v26)); // 47b0
            v26 = m2 ? v6 : 0x3f800000u; // 47b8
        }
        v17 = asuint((asfloat(v19) + asfloat(v23))); // 47c4
        v6 = asuint((asfloat(v20) + asfloat(v22))); // 47c8
        v19 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 47cc
        v18 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 47d0
        s16 = 0x1b6u; // 47d4
        s17 = 0xc00000u; // 47d8
        s18 = 0x14000000u; // 47e0
        v22 = asuint(mad(asfloat(v19), asfloat(v10), asfloat(v17))); // 47e4
        v23 = asuint(mad(asfloat(v18), asfloat(v10), asfloat(v6))); // 47ec
        s19 = 0x0u; // 47f4
        v21 = asuint((asfloat(v21) + asfloat(v24))); // 47f8
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v22), asfloat(v23)), 0.0f).x); // 47fc
        v22 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 4808
        v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v21))); // 480c
        m2 = (0.0f > asfloat(v23)); // 4818
        m16 = (m0 || m2); // 4820
        v20 = m16 ? 0x3f800000u : 0x0u; // 4824
        m16 = true; // 482c
        v27 = asuint(mul_leg(asfloat(v20), asfloat(v15))); // 4830
        v20 = asuint(mul_leg(asfloat(v5), asfloat(v26))); // 4834
        v5 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 4838
        v25 = 0x7fffffffu & v23; // 483c
        v23 = m2 ? v11 : v27; // 4844
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s31) + 1.0f)); // 4854
            v27 = m2 ? v13 : v16; // 485c
            m18 = true; // 4864
            v28 = asuint((asfloat(v26) - asfloat(v25))); // 4868
            v29 = asuint((asfloat(v26) - asfloat(v24))); // 486c
            v26 = 0x3f800000u; // 4870
            v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4874
            if (asfloat(v29) < asfloat(v27))
            {
                m2 = (asfloat(v25) < asfloat(v24)); // 487c
                v24 = m2 ? 0x0u : 0xbf800000u; // 4884
                v26 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 488c
            }
            else
            {
                m2 = false; // 487c
            }
            m2 = false; // 48ac
        }
        else
        {
            v24 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v24))); // 489c
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 48a0
            v23 = asuint((1.0f - asfloat(v23))); // 48a4
            v24 = asuint((asfloat(v24) - asfloat(v25))); // 48a8
            m2 = (abs(asfloat(v24)) < asfloat(v26)); // 48ac
            v26 = m2 ? v23 : 0x3f800000u; // 48b4
        }
        v23 = asuint(mul_leg(asfloat(v9), asfloat(v10))); // 48c0
        s16 = 0x1b6u; // 48c4
        s17 = 0xc00000u; // 48c8
        s18 = 0x14000000u; // 48d0
        s19 = 0x0u; // 48d4
        v18 = asuint(mad(asfloat(v23), asfloat(v18), asfloat(v18))); // 48d8
        v19 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v19))); // 48dc
        v22 = asuint(mad(asfloat(v23), asfloat(v22), asfloat(v22))); // 48e0
        v20 = asuint(mul_leg(asfloat(v20), asfloat(v26))); // 48e4
        v18 = asuint((asfloat(v18) + asfloat(v6))); // 48e8
        v17 = asuint((asfloat(v19) + asfloat(v17))); // 48ec
        v6 = asuint((asfloat(v22) + asfloat(v21))); // 48f0
        v10 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v17), asfloat(v18)), 0.0f).x); // 48f4
        m16 = true; // 4900
        m2 = (0.0f > asfloat(v10)); // 4908
        v17 = 0x7fffffffu & v10; // 4910
        m0 = (m0 || m2); // 4918
        v18 = m0 ? 0x3f800000u : 0x0u; // 491c
        v10 = asuint((m0 ? asfloat(v15) : 0.0f)); // 4924
        v10 = m2 ? v11 : v10; // 4928
        if (0xffffffffu == v14)
        {
            v15 = asuint((asfloat(s31) + 1.0f)); // 4938
            v11 = m2 ? v13 : v16; // 4940
            v5 = 0x3f800000u; // 4948
            m2 = true; // 494c
            v13 = asuint((asfloat(v15) - asfloat(v17))); // 4950
            v14 = asuint((asfloat(v15) - asfloat(v6))); // 4954
            v11 = asuint(mul_leg(asfloat(v11), asfloat(v13))); // 4958
            if (asfloat(v14) < asfloat(v11))
            {
                m0 = (asfloat(v17) < asfloat(v6)); // 4960
                v5 = m0 ? 0x0u : 0xbf800000u; // 4968
                v5 = asuint(mad(asfloat(v10), asfloat(v5), 1.0f)); // 4970
            }
            else
            {
                m0 = false; // 4960
            }
            m0 = false; // 4994
        }
        else
        {
            v5 = asuint(mul_leg(asfloat(v5), asfloat(v9))); // 4980
            v9 = asuint((1.0f - asfloat(v10))); // 4984
            v6 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v6))); // 4988
            v5 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 498c
            v6 = asuint((asfloat(v6) - asfloat(v17))); // 4990
            m0 = (abs(asfloat(v6)) < asfloat(v5)); // 4994
            v5 = m0 ? v9 : 0x3f800000u; // 499c
        }
        v5 = asuint(mul_leg(asfloat(v20), asfloat(v5))); // 49a8
    }
    if (g10f)
    {
        m0 = true; // 49b4
        if (0xffffffffu == v14)
        {
            v17 = asuint((asfloat(s31) + 1.0f)); // 49c0
            v28 = vcc ? v13 : v16; // 49c8
            m2 = true; // 49cc
            v29 = asuint((asfloat(v17) - asfloat(v23))); // 49d0
            v30 = asuint((asfloat(v17) - asfloat(v20))); // 49d4
            v17 = 0x3f800000u; // 49d8
            v28 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 49dc
            if (asfloat(v30) < asfloat(v28))
            {
                vcc = (asfloat(v23) < asfloat(v20)); // 49e4
                v17 = vcc ? 0x0u : 0xbf800000u; // 49e8
                v17 = asuint(mad(asfloat(v17), asfloat(v27), 1.0f)); // 49f0
            }
            else
            {
                vcc = false; // 49e4
            }
            vcc = false; // 4a10
        }
        else
        {
            v20 = asuint(mad(asfloat(v12), asfloat(v21), asfloat(v20))); // 4a00
            v17 = asuint(mul_leg(asfloat(v12), asfloat(v21))); // 4a04
            v20 = asuint((asfloat(v20) - asfloat(v23))); // 4a08
            v23 = asuint((1.0f - asfloat(v27))); // 4a0c
            vcc = (abs(asfloat(v20)) < asfloat(v17)); // 4a10
            v17 = vcc ? v23 : 0x3f800000u; // 4a18
        }
        v20 = asuint((asfloat(v5) + asfloat(v25))); // 4a20
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 4a24
        v23 = asuint((asfloat(v6) + asfloat(v22))); // 4a28
        v27 = asuint(mul_leg(asfloat(v22), asfloat(v9))); // 4a2c
        s0 = 0x1b6u; // 4a30
        s1 = 0xc00000u; // 4a34
        v5 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v20))); // 4a3c
        s2 = 0x14000000u; // 4a44
        v6 = asuint(mad(asfloat(v27), asfloat(v10), asfloat(v23))); // 4a48
        s3 = 0x0u; // 4a50
        v22 = asuint((asfloat(v26) + asfloat(v24))); // 4a54
        v24 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 4a58
        v6 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v6)), 0.0f).x); // 4a5c
        v5 = asuint(mul_leg(asfloat(v21), asfloat(v9))); // 4a64
        m0 = true; // 4a68
        v26 = asuint(mad(asfloat(v24), asfloat(v10), asfloat(v22))); // 4a6c
        vcc = (0.0f > asfloat(v6)); // 4a78
        v21 = 0x7fffffffu & v6; // 4a7c
        v6 = vcc ? v11 : v15; // 4a84
        if (0xffffffffu == v14)
        {
            v28 = asuint((asfloat(s31) + 1.0f)); // 4a90
            v29 = vcc ? v13 : v16; // 4a98
            m2 = true; // 4a9c
            v30 = asuint((asfloat(v28) - asfloat(v21))); // 4aa0
            v31 = asuint((asfloat(v28) - asfloat(v26))); // 4aa4
            v28 = 0x3f800000u; // 4aa8
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v30))); // 4aac
            if (asfloat(v31) < asfloat(v29))
            {
                vcc = (asfloat(v21) < asfloat(v26)); // 4ab4
                v21 = vcc ? 0x0u : 0xbf800000u; // 4ab8
                v28 = asuint(mad(asfloat(v21), asfloat(v6), 1.0f)); // 4ac0
            }
            else
            {
                vcc = false; // 4ab4
            }
            vcc = false; // 4ae0
        }
        else
        {
            v26 = asuint(mad(asfloat(v12), asfloat(v5), asfloat(v26))); // 4ad0
            v28 = asuint(mul_leg(asfloat(v12), asfloat(v5))); // 4ad4
            v6 = asuint((1.0f - asfloat(v6))); // 4ad8
            v21 = asuint((asfloat(v26) - asfloat(v21))); // 4adc
            vcc = (abs(asfloat(v21)) < asfloat(v28)); // 4ae0
            v28 = vcc ? v6 : 0x3f800000u; // 4ae8
        }
        v6 = asuint((asfloat(v20) + asfloat(v25))); // 4af0
        v20 = asuint((asfloat(v23) + asfloat(v27))); // 4af4
        v23 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 4af8
        v25 = asuint(mul_leg(asfloat(v27), asfloat(v9))); // 4afc
        s0 = 0x1b6u; // 4b00
        s1 = 0xc00000u; // 4b04
        s2 = 0x14000000u; // 4b0c
        v21 = asuint(mad(asfloat(v23), asfloat(v10), asfloat(v6))); // 4b10
        v26 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v20))); // 4b18
        s3 = 0x0u; // 4b20
        v27 = asuint(mul_leg(asfloat(v5), asfloat(v9))); // 4b24
        v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v21), asfloat(v26)), 0.0f).x); // 4b28
        v21 = asuint((asfloat(v22) + asfloat(v24))); // 4b34
        v26 = asuint(mul_leg(asfloat(v24), asfloat(v9))); // 4b38
        v22 = asuint(mul_leg(asfloat(v28), asfloat(v17))); // 4b3c
        m0 = true; // 4b40
        v17 = asuint(mad(asfloat(v26), asfloat(v10), asfloat(v21))); // 4b44
        vcc = (0.0f > asfloat(v29)); // 4b50
        v24 = 0x7fffffffu & v29; // 4b54
        v5 = vcc ? v11 : v15; // 4b5c
        if (0xffffffffu == v14)
        {
            v28 = asuint((asfloat(s31) + 1.0f)); // 4b68
            v29 = vcc ? v13 : v16; // 4b70
            m2 = true; // 4b74
            v30 = asuint((asfloat(v28) - asfloat(v24))); // 4b78
            v31 = asuint((asfloat(v28) - asfloat(v17))); // 4b7c
            v28 = 0x3f800000u; // 4b80
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v30))); // 4b84
            if (asfloat(v31) < asfloat(v29))
            {
                vcc = (asfloat(v24) < asfloat(v17)); // 4b8c
                v17 = vcc ? 0x0u : 0xbf800000u; // 4b90
                v28 = asuint(mad(asfloat(v17), asfloat(v5), 1.0f)); // 4b98
            }
            else
            {
                vcc = false; // 4b8c
            }
            vcc = false; // 4bb8
        }
        else
        {
            v17 = asuint(mad(asfloat(v12), asfloat(v27), asfloat(v17))); // 4ba8
            v28 = asuint(mul_leg(asfloat(v12), asfloat(v27))); // 4bac
            v5 = asuint((1.0f - asfloat(v5))); // 4bb0
            v17 = asuint((asfloat(v17) - asfloat(v24))); // 4bb4
            vcc = (abs(asfloat(v17)) < asfloat(v28)); // 4bb8
            v28 = vcc ? v5 : 0x3f800000u; // 4bc0
        }
        v5 = asuint((asfloat(v6) + asfloat(v23))); // 4bc8
        v24 = asuint((asfloat(v20) + asfloat(v25))); // 4bcc
        v6 = asuint(mul_leg(asfloat(v23), asfloat(v9))); // 4bd0
        v17 = asuint(mul_leg(asfloat(v25), asfloat(v9))); // 4bd4
        s0 = 0x1b6u; // 4bd8
        s1 = 0xc00000u; // 4bdc
        s2 = 0x14000000u; // 4be4
        v20 = asuint(mad(asfloat(v6), asfloat(v10), asfloat(v5))); // 4be8
        v23 = asuint(mad(asfloat(v17), asfloat(v10), asfloat(v24))); // 4bf0
        s3 = 0x0u; // 4bf8
        v25 = asuint(mul_leg(asfloat(v22), asfloat(v28))); // 4bfc
        v22 = asuint(mul_leg(asfloat(v27), asfloat(v9))); // 4c00
        v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v20), asfloat(v23)), 0.0f).x); // 4c04
        v20 = asuint((asfloat(v21) + asfloat(v26))); // 4c10
        v21 = asuint(mul_leg(asfloat(v26), asfloat(v9))); // 4c14
        m0 = true; // 4c18
        v27 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v20))); // 4c1c
        vcc = (0.0f > asfloat(v23)); // 4c28
        v28 = 0x7fffffffu & v23; // 4c2c
        v23 = vcc ? v11 : v15; // 4c34
        if (0xffffffffu == v14)
        {
            v26 = asuint((asfloat(s31) + 1.0f)); // 4c40
            v29 = vcc ? v13 : v16; // 4c48
            m2 = true; // 4c4c
            v30 = asuint((asfloat(v26) - asfloat(v28))); // 4c50
            v31 = asuint((asfloat(v26) - asfloat(v27))); // 4c54
            v26 = 0x3f800000u; // 4c58
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v30))); // 4c5c
            if (asfloat(v31) < asfloat(v29))
            {
                vcc = (asfloat(v28) < asfloat(v27)); // 4c64
                v26 = vcc ? 0x0u : 0xbf800000u; // 4c68
                v26 = asuint(mad(asfloat(v26), asfloat(v23), 1.0f)); // 4c70
            }
            else
            {
                vcc = false; // 4c64
            }
            vcc = false; // 4c90
        }
        else
        {
            v27 = asuint(mad(asfloat(v12), asfloat(v22), asfloat(v27))); // 4c80
            v26 = asuint(mul_leg(asfloat(v12), asfloat(v22))); // 4c84
            v23 = asuint((1.0f - asfloat(v23))); // 4c88
            v27 = asuint((asfloat(v27) - asfloat(v28))); // 4c8c
            vcc = (abs(asfloat(v27)) < asfloat(v26)); // 4c90
            v26 = vcc ? v23 : 0x3f800000u; // 4c98
        }
        v23 = asuint((asfloat(v5) + asfloat(v6))); // 4ca8
        v24 = asuint((asfloat(v24) + asfloat(v17))); // 4cac
        s0 = 0x1b6u; // 4cb0
        s1 = 0xc00000u; // 4cb4
        s2 = 0x14000000u; // 4cbc
        v5 = asuint((asfloat(v19) - asfloat(v23))); // 4cc0
        v19 = asuint((asfloat(v18) - asfloat(v24))); // 4cc4
        s3 = 0x0u; // 4cc8
        v5 = asuint(mad(asfloat(v5), asfloat(v10), asfloat(v23))); // 4ccc
        v18 = asuint(mad(asfloat(v19), asfloat(v10), asfloat(v24))); // 4cd4
        v5 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v5), asfloat(v18)), 0.0f).x); // 4ce0
        vcc = (0.0f > asfloat(v5)); // 4cf0
        v5 = asuint(mul_leg(asfloat(v25), asfloat(v26))); // 4cf4
    }
    // 4cf8: whether some lane of the console wave has the bit
    if (g10f && vcc) wave_words[1u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g10f) scc = wave_words[1u + own * WORDS] != 0u;
    if (g10f)
    {
        if (scc)
        {
            v25 = asuint((asfloat(v9) * asfloat(v17))); // 4d00
            v26 = asuint((asfloat(v9) * asfloat(v6))); // 4d04
            v19 = asuint((asfloat(v20) + asfloat(v21))); // 4d08
            v20 = asuint((asfloat(v9) * asfloat(v21))); // 4d0c
            v18 = asuint(mad(asfloat(v25), asfloat(v10), asfloat(v24))); // 4d10
            v17 = asuint(mad(asfloat(v26), asfloat(v10), asfloat(v23))); // 4d18
            v17 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v17), asfloat(v18)), 0.0f).x); // 4d20
            v18 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 4d28
            m0 = true; // 4d30
            vcc = (0.0f > asfloat(v17)); // 4d38
            v21 = 0x7fffffffu & v17; // 4d3c
            v6 = vcc ? 0x3f800000u : 0x0u; // 4d44
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 4d4c
            v6 = asuint((asfloat(v9) * asfloat(v22))); // 4d50
            v17 = vcc ? v11 : v27; // 4d54
            if (0xffffffffu == v14)
            {
                v22 = asuint((asfloat(s31) + 1.0f)); // 4d60
                v27 = vcc ? v13 : v16; // 4d68
                m2 = true; // 4d6c
                v28 = asuint((asfloat(v22) - asfloat(v21))); // 4d70
                v22 = asuint((asfloat(v22) - asfloat(v18))); // 4d74
                v28 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4d78
                v27 = 0x3f800000u; // 4d7c
                if (asfloat(v22) < asfloat(v28))
                {
                    vcc = (asfloat(v21) < asfloat(v18)); // 4d84
                    v18 = vcc ? 0x0u : 0xbf800000u; // 4d88
                    v27 = asuint(mad(asfloat(v17), asfloat(v18), 1.0f)); // 4d90
                }
                else
                {
                    vcc = false; // 4d84
                }
                vcc = false; // 4db0
            }
            else
            {
                v18 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v18))); // 4da0
                v22 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 4da4
                v17 = asuint((1.0f - asfloat(v17))); // 4da8
                v21 = asuint((asfloat(v18) - asfloat(v21))); // 4dac
                vcc = (abs(asfloat(v21)) < asfloat(v22)); // 4db0
                v27 = vcc ? v17 : 0x3f800000u; // 4db8
            }
            v17 = asuint((asfloat(v23) + asfloat(v26))); // 4dc0
            v22 = asuint((asfloat(v9) * asfloat(v26))); // 4dc4
            v18 = asuint((asfloat(v24) + asfloat(v25))); // 4dc8
            v21 = asuint((asfloat(v9) * asfloat(v25))); // 4dcc
            s0 = 0x1b6u; // 4dd0
            s1 = 0xc00000u; // 4dd4
            v23 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 4ddc
            s2 = 0x14000000u; // 4de4
            v24 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 4de8
            s3 = 0x0u; // 4df0
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 4df4
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 4df8
            v5 = asuint(mul_leg(asfloat(v27), asfloat(v5))); // 4dfc
            v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v24)), 0.0f).x); // 4e00
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 4e0c
            m0 = true; // 4e10
            vcc = (0.0f > asfloat(v23)); // 4e18
            v26 = 0x7fffffffu & v23; // 4e1c
            v24 = vcc ? 0x3f800000u : 0x0u; // 4e24
            v25 = asuint((vcc ? asfloat(v15) : 0.0f)); // 4e2c
            v24 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 4e30
            v25 = vcc ? v11 : v25; // 4e38
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s31) + 1.0f)); // 4e44
                v27 = vcc ? v13 : v16; // 4e4c
                m2 = true; // 4e50
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 4e54
                v29 = asuint((asfloat(v23) - asfloat(v24))); // 4e58
                v23 = 0x3f800000u; // 4e5c
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4e60
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v24)); // 4e68
                    v23 = vcc ? 0x0u : 0xbf800000u; // 4e6c
                    v23 = asuint(mad(asfloat(v25), asfloat(v23), 1.0f)); // 4e74
                }
                else
                {
                    vcc = false; // 4e68
                }
                vcc = false; // 4e94
            }
            else
            {
                v24 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v24))); // 4e84
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 4e88
                v25 = asuint((1.0f - asfloat(v25))); // 4e8c
                v24 = asuint((asfloat(v24) - asfloat(v26))); // 4e90
                vcc = (abs(asfloat(v24)) < asfloat(v23)); // 4e94
                v23 = vcc ? v25 : 0x3f800000u; // 4e9c
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 4ea4
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 4ea8
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 4eac
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 4eb0
            s0 = 0x1b6u; // 4eb4
            s1 = 0xc00000u; // 4eb8
            s2 = 0x14000000u; // 4ec0
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 4ec4
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 4ecc
            s3 = 0x0u; // 4ed4
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 4ed8
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 4edc
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 4ee0
            v25 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 4ee4
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 4ef0
            m0 = true; // 4ef4
            vcc = (0.0f > asfloat(v25)); // 4efc
            v26 = 0x7fffffffu & v25; // 4f00
            v24 = vcc ? 0x3f800000u : 0x0u; // 4f08
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 4f10
            v24 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 4f14
            v25 = vcc ? v11 : v27; // 4f1c
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s31) + 1.0f)); // 4f28
                v27 = vcc ? v13 : v16; // 4f30
                m2 = true; // 4f34
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 4f38
                v29 = asuint((asfloat(v23) - asfloat(v24))); // 4f3c
                v23 = 0x3f800000u; // 4f40
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 4f44
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v24)); // 4f4c
                    v23 = vcc ? 0x0u : 0xbf800000u; // 4f50
                    v23 = asuint(mad(asfloat(v25), asfloat(v23), 1.0f)); // 4f58
                }
                else
                {
                    vcc = false; // 4f4c
                }
                vcc = false; // 4f78
            }
            else
            {
                v24 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v24))); // 4f68
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 4f6c
                v25 = asuint((1.0f - asfloat(v25))); // 4f70
                v24 = asuint((asfloat(v24) - asfloat(v26))); // 4f74
                vcc = (abs(asfloat(v24)) < asfloat(v23)); // 4f78
                v23 = vcc ? v25 : 0x3f800000u; // 4f80
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 4f88
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 4f8c
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 4f90
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 4f94
            s0 = 0x1b6u; // 4f98
            s1 = 0xc00000u; // 4f9c
            s2 = 0x14000000u; // 4fa4
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 4fa8
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 4fb0
            s3 = 0x0u; // 4fb8
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 4fbc
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 4fc0
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 4fc4
            v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 4fc8
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 4fd4
            m0 = true; // 4fd8
            vcc = (0.0f > asfloat(v24)); // 4fe0
            v26 = 0x7fffffffu & v24; // 4fe4
            v25 = vcc ? 0x3f800000u : 0x0u; // 4fec
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 4ff4
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 4ff8
            v24 = vcc ? v11 : v27; // 5000
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s31) + 1.0f)); // 500c
                v27 = vcc ? v13 : v16; // 5014
                m2 = true; // 5018
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 501c
                v29 = asuint((asfloat(v23) - asfloat(v25))); // 5020
                v23 = 0x3f800000u; // 5024
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 5028
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 5030
                    v23 = vcc ? 0x0u : 0xbf800000u; // 5034
                    v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 503c
                }
                else
                {
                    vcc = false; // 5030
                }
                vcc = false; // 505c
            }
            else
            {
                v25 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v25))); // 504c
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 5050
                v24 = asuint((1.0f - asfloat(v24))); // 5054
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 5058
                vcc = (abs(asfloat(v25)) < asfloat(v23)); // 505c
                v23 = vcc ? v24 : 0x3f800000u; // 5064
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 506c
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 5070
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 5074
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 5078
            s0 = 0x1b6u; // 507c
            s1 = 0xc00000u; // 5080
            s2 = 0x14000000u; // 5088
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 508c
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 5094
            s3 = 0x0u; // 509c
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 50a0
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 50a4
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 50a8
            v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 50ac
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 50b8
            m0 = true; // 50bc
            vcc = (0.0f > asfloat(v24)); // 50c4
            v26 = 0x7fffffffu & v24; // 50c8
            v25 = vcc ? 0x3f800000u : 0x0u; // 50d0
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 50d8
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 50dc
            v24 = vcc ? v11 : v27; // 50e4
            if (0xffffffffu == v14)
            {
                v23 = asuint((asfloat(s31) + 1.0f)); // 50f0
                v27 = vcc ? v13 : v16; // 50f8
                m2 = true; // 50fc
                v28 = asuint((asfloat(v23) - asfloat(v26))); // 5100
                v29 = asuint((asfloat(v23) - asfloat(v25))); // 5104
                v23 = 0x3f800000u; // 5108
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 510c
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 5114
                    v23 = vcc ? 0x0u : 0xbf800000u; // 5118
                    v23 = asuint(mad(asfloat(v24), asfloat(v23), 1.0f)); // 5120
                }
                else
                {
                    vcc = false; // 5114
                }
                vcc = false; // 5140
            }
            else
            {
                v25 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v25))); // 5130
                v23 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 5134
                v24 = asuint((1.0f - asfloat(v24))); // 5138
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 513c
                vcc = (abs(asfloat(v25)) < asfloat(v23)); // 5140
                v23 = vcc ? v24 : 0x3f800000u; // 5148
            }
            v17 = asuint((asfloat(v17) + asfloat(v22))); // 5150
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 5154
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 5158
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 515c
            s0 = 0x1b6u; // 5160
            s1 = 0xc00000u; // 5164
            s2 = 0x14000000u; // 516c
            v24 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v17))); // 5170
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 5178
            s3 = 0x0u; // 5180
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 5184
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 5188
            v5 = asuint(mul_leg(asfloat(v23), asfloat(v5))); // 518c
            v24 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v25)), 0.0f).x); // 5190
            v6 = asuint((asfloat(v9) * asfloat(v6))); // 519c
            m0 = true; // 51a0
            vcc = (0.0f > asfloat(v24)); // 51a8
            v26 = 0x7fffffffu & v24; // 51ac
            v25 = vcc ? 0x3f800000u : 0x0u; // 51b4
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 51bc
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 51c0
            v23 = vcc ? v11 : v27; // 51c8
            if (0xffffffffu == v14)
            {
                v24 = asuint((asfloat(s31) + 1.0f)); // 51d4
                v27 = vcc ? v13 : v16; // 51dc
                m2 = true; // 51e0
                v28 = asuint((asfloat(v24) - asfloat(v26))); // 51e4
                v29 = asuint((asfloat(v24) - asfloat(v25))); // 51e8
                v24 = 0x3f800000u; // 51ec
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 51f0
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 51f8
                    v24 = vcc ? 0x0u : 0xbf800000u; // 51fc
                    v24 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 5204
                }
                else
                {
                    vcc = false; // 51f8
                }
                vcc = false; // 5224
            }
            else
            {
                v25 = asuint(mad(asfloat(v6), asfloat(v12), asfloat(v25))); // 5214
                v24 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // 5218
                v23 = asuint((1.0f - asfloat(v23))); // 521c
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 5220
                vcc = (abs(asfloat(v25)) < asfloat(v24)); // 5224
                v24 = vcc ? v23 : 0x3f800000u; // 522c
            }
            v23 = asuint((asfloat(v17) + asfloat(v22))); // 5234
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 5238
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 523c
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 5240
            s0 = 0x1b6u; // 5244
            s1 = 0xc00000u; // 5248
            s2 = 0x14000000u; // 5250
            v17 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v23))); // 5254
            v25 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 525c
            s3 = 0x0u; // 5264
            v19 = asuint((asfloat(v19) + asfloat(v20))); // 5268
            v20 = asuint((asfloat(v9) * asfloat(v20))); // 526c
            v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v17), asfloat(v25)), 0.0f).x); // 5270
            m0 = true; // 5280
            v25 = asuint(mad(asfloat(v20), asfloat(v10), asfloat(v19))); // 5284
            vcc = (0.0f > asfloat(v26)); // 5290
            v26 = 0x7fffffffu & v26; // 5294
            v17 = vcc ? 0x3f800000u : 0x0u; // 529c
            v27 = asuint((vcc ? asfloat(v15) : 0.0f)); // 52a4
            v17 = asuint(mul_leg(asfloat(v24), asfloat(v5))); // 52a8
            v5 = asuint((asfloat(v9) * asfloat(v6))); // 52ac
            v24 = vcc ? v11 : v27; // 52b0
            if (0xffffffffu == v14)
            {
                v6 = asuint((asfloat(s31) + 1.0f)); // 52bc
                v27 = vcc ? v13 : v16; // 52c4
                m2 = true; // 52c8
                v28 = asuint((asfloat(v6) - asfloat(v26))); // 52cc
                v29 = asuint((asfloat(v6) - asfloat(v25))); // 52d0
                v6 = 0x3f800000u; // 52d4
                v27 = asuint(mul_leg(asfloat(v27), asfloat(v28))); // 52d8
                if (asfloat(v29) < asfloat(v27))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 52e0
                    v6 = vcc ? 0x0u : 0xbf800000u; // 52e4
                    v6 = asuint(mad(asfloat(v24), asfloat(v6), 1.0f)); // 52ec
                }
                else
                {
                    vcc = false; // 52e0
                }
                vcc = false; // 530c
            }
            else
            {
                v25 = asuint(mad(asfloat(v5), asfloat(v12), asfloat(v25))); // 52fc
                v6 = asuint(mul_leg(asfloat(v5), asfloat(v12))); // 5300
                v24 = asuint((1.0f - asfloat(v24))); // 5304
                v25 = asuint((asfloat(v25) - asfloat(v26))); // 5308
                vcc = (abs(asfloat(v25)) < asfloat(v6)); // 530c
                v6 = vcc ? v24 : 0x3f800000u; // 5314
            }
            v23 = asuint((asfloat(v23) + asfloat(v22))); // 531c
            v18 = asuint((asfloat(v18) + asfloat(v21))); // 5320
            v22 = asuint((asfloat(v9) * asfloat(v22))); // 5324
            v21 = asuint((asfloat(v9) * asfloat(v21))); // 5328
            s0 = 0x1b6u; // 532c
            s1 = 0xc00000u; // 5330
            s2 = 0x14000000u; // 5338
            v23 = asuint(mad(asfloat(v22), asfloat(v10), asfloat(v23))); // 533c
            v18 = asuint(mad(asfloat(v21), asfloat(v10), asfloat(v18))); // 5340
            s3 = 0x0u; // 5344
            v6 = asuint(mul_leg(asfloat(v6), asfloat(v17))); // 5348
            v21 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v18)), 0.0f).x); // 534c
            v18 = asuint((asfloat(v19) + asfloat(v20))); // 5358
            v19 = asuint((asfloat(v9) * asfloat(v20))); // 535c
            m0 = true; // 5360
            v18 = asuint(mad(asfloat(v19), asfloat(v10), asfloat(v18))); // 5364
            vcc = (0.0f > asfloat(v21)); // 536c
            v22 = vcc ? 0x3f800000u : 0x0u; // 5370
            v20 = asuint((vcc ? asfloat(v15) : 0.0f)); // 5378
            v15 = 0x7fffffffu & v21; // 537c
            v10 = vcc ? v11 : v20; // 5384
            if (0xffffffffu == v14)
            {
                v5 = asuint((asfloat(s31) + 1.0f)); // 5390
                v9 = vcc ? v13 : v16; // 5398
                m2 = true; // 539c
                v11 = asuint((asfloat(v5) - asfloat(v15))); // 53a0
                v12 = asuint((asfloat(v5) - asfloat(v18))); // 53a4
                v5 = 0x3f800000u; // 53a8
                v9 = asuint(mul_leg(asfloat(v9), asfloat(v11))); // 53ac
                if (asfloat(v12) < asfloat(v9))
                {
                    vcc = (asfloat(v15) < asfloat(v18)); // 53b4
                    v5 = vcc ? 0x0u : 0xbf800000u; // 53b8
                    v5 = asuint(mad(asfloat(v10), asfloat(v5), 1.0f)); // 53c0
                }
                else
                {
                    vcc = false; // 53b4
                }
                vcc = false; // 53e4
            }
            else
            {
                v5 = asuint((asfloat(v9) * asfloat(v5))); // 53d0
                v10 = asuint((1.0f - asfloat(v10))); // 53d4
                v18 = asuint(mad(asfloat(v5), asfloat(v12), asfloat(v18))); // 53d8
                v11 = asuint(mul_leg(asfloat(v5), asfloat(v12))); // 53dc
                v9 = asuint((asfloat(v18) - asfloat(v15))); // 53e0
                vcc = (abs(asfloat(v9)) < asfloat(v11)); // 53e4
                v5 = vcc ? v10 : 0x3f800000u; // 53ec
            }
            v5 = asuint(mul_leg(asfloat(v5), asfloat(v6))); // 53f4
        }
    }
    if (g9t)
    {
        v6 = asuint((-1.0f + asfloat(v5))); // 53fc
        v3 = asuint(saturate(mul_leg(asfloat(v8), asfloat(v3)))); // 5400
        v6 = asuint(mad(asfloat(v6), asfloat(v7), 1.0f)); // 5408
        v5 = asuint((asfloat(v5) - asfloat(v6))); // 5410
        v6 = asuint(saturate(mad(asfloat(v5), asfloat(v3), asfloat(v6)))); // 5414
        v4 = asuint(mul_leg(asfloat(v6), asfloat(v4))); // 541c
    }
    if (g3f)
    {
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 5424
        v3 = asuint((1.0f - asfloat(v4))); // 542c
        v27 = 0x3f800000u; // 5430
        v4 = asuint(mad(asfloat(s0), asfloat(v3), asfloat(v4))); // 5438
    }
    if (g2f)
    {
        v3 = v4; // 5440
    }
    if (g1t)
    {
        v5 = asuint(sqrt(asfloat(v3))); // 545c
        m0 = false; // 5460
        v2 = (v2 ^ 0x1u) + s74; // 5464
        v28 = v27; // 546c
        v29 = v27; // 5470
        v30 = v27; // 5474
        m0 = false; // 5478
        scc = false; // 547c
        v6 = v5; // 5480
        v7 = v5; // 5484
        v8 = v5; // 5488
        rwtex(e_0_7e0)[uint2(v1, v0)] = float4(asfloat(v5), asfloat(v6), asfloat(v7), asfloat(v8)); // 548c
        rwtex(e_0_7c0)[uint2(v1, v0)] = float4(asfloat(v27), asfloat(v28), asfloat(v29), asfloat(v30)); // 549c
        v3 = asuint(sqrt(asfloat(v4))); // 5560
        v4 = v3; // 5564
        v5 = v3; // 5568
        v6 = v3; // 556c
        rwtex(e_0_7e0)[uint2(v2, v0)] = float4(asfloat(v3), asfloat(v4), asfloat(v5), asfloat(v6)); // 5570
        rwtex(e_0_7c0)[uint2(v2, v0)] = float4(asfloat(v27), asfloat(v28), asfloat(v29), asfloat(v30)); // 557c
    }
}
