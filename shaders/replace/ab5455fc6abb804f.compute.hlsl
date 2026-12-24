// ab5455fc6abb804f, compute: CS_ShadowRenderTiledCascadesAlpha, a sibling of 191ecaed66eea3b1 (the note there says
// what the program reads and writes). One group of 16 x 16 threads a tile of 16 x 16 pixels in the title's list, a
// thread a pixel. It takes one of two paths by the material's flags (0x1008: from 0x1024 or from 0x5650), on either
// picks a cascade, compares with and samples its shadow map (table 0 +0x360) and two maps beside it (+0x3e0, +0x420),
// marches a few depth samples, and writes the square root of the shadow to table 0 +0x7e0 and four values to +0x7c0.
// A tile with a pixel whose result is the mark -1 (0x9c00) gets bit 14 of its word in the list.
//
// Why by hand. The translation runs the console wave's 64 lanes on 32 host threads, two to a thread, with a bit of
// each lane mask for each: a thread computes both lanes in every branch some lane of the wave takes, and picks what
// holds afterwards. The result of a lane depends on the other lanes at four places only, two on each of the two
// paths. Here a thread runs its own lane's branches and nothing else, and meets the others at those four: five
// barriers. On a GTX 1650, 2730 tiles (1120 x 624 pixels) of a made-up world took 1.19 ms for 3.37, and 0.45 for
// 0.72 where most pixels are turned from the light; 2040 tiles (960 x 540) 1.07 for 2.60 and 0.34 for 0.55, 60 tiles
// 0.059 for 0.118; in the game the translation took 0.057 ms a frame in balanced.
//
// The code. A script made it from the console's listing, as the ports of the cascade programs: each console
// instruction is one statement with its address, in the listing's order. v<n> and s<n> hold the 32 bits of a
// register, m<n> this lane's bit of the lane mask in s[n:n+1], vcc its bit of VCC. EXEC is not a variable: a lane
// outside EXEC does nothing, so the script followed a lane in and out of EXEC through every branch and wrote the
// paths as nested ifs. g<n>t and g<n>f are such conditions kept for later: the code about the four places stands at
// the top level of main, where every thread of the group passes, and only the lanes that are there on the console
// take part in what it does.
//
// Where a lane needs its wave (`own`, threads 64 w to 64 w + 63: four rows of 16), through wave_words, cleared at the
// start:
// - 0x17d0, 0x5d8c: does some lane fail the tests before (0x1794-0x17b4: v47 is 1.0, and two more)? 0x4ec4, 0x9480:
//   has some lane its bit of VCC (a depth sample below 0)? A lane that has writes 1.
// - The tile's word (0x00-0xf8), which the first lane reads for all: the address is the same in every lane, so each
//   thread reads for itself. 0x3528 and 0x7ae0, v_readfirstlane of a constant made an integer: the same in every
//   lane.
// - 0x9c08: the mark, where some lane has it. An atomic OR from each host wave that holds such a lane.
// Nothing here depends on how wide a host wave is.
//
// Arithmetic. The registers are `precise`: with that nearly every pixel has the translation's bits, without it one in
// 360 has other last bits, and where such a bit moves a point sample a whole wave can differ. Every
// v_mul_legacy_f32 keeps the console's rule that 0 times anything is 0 (mul_leg), but for squares and products with a
// finite constant other than 0, where a plain product is the same. The translation keeps the rule only for factors it
// sees come from a reciprocal, a root, an exponent or a logarithm. One place where it counts: a pixel beside the sky,
// with an infinite far plane. The neighbour's position (0x754) is infinite, the normal a NaN, and 0x5998 multiplies
// what comes of it by a number that can be 0.
//
// Compared with the translation on the card, bit by bit, by programs that run both on the same views. In 224 scenes
// of a made-up world with constants as a real view has them, 640 x 368 to 1920 x 1080 pixels, 97 million in all, 223
// have no more than other last bits (295 values, at most 0.0006) and one has 16 pixels that are visibly apart. In 2752
// scenes of 250 x 155 pixels with constants thrown, 22 have such pixels. At these the listing, worked out in exact
// arithmetic, gives what this code gives, and the translation (`fast`: the driver may order its arithmetic as if
// there were no infinity and no NaN) does not, but for two single pixels: there a point sample lies at the border of
// two texels, and the last bits choose. No tile's word differs in any scene.
//
// The scenes reached 487 of the 506 outcomes of the code's branches. Those they did not are at 0x944, 0xb3c, 0x1308,
// 0x1800, 0x1da8, 0x359c, 0x3cec, 0x4070, 0x414c, 0x4238, 0x4320, 0x4428, 0x4524, 0x4620, 0x471c, 0x4818, 0x4914,
// 0x4a10 and 0x4af4, one way each: for them there is only the listing.

#include "tiled_shadow_lanes.hlsli"

SamplerState samp_0 : register(s0, space0); // 00000000 00c00000 18500000: linear, repeated
SamplerState samp_1 : register(s1, space0); // 00000092 00c00000 14500000: linear, clamped
SamplerState samp_2 : register(s2, space0); // 00000092 00c00000 14000000: points, clamped
SamplerComparisonState samp_3 : register(s3, space0); // 00003092 00c00000 18500000: compared with a depth, linear
SamplerState samp_4 : register(s4, space0); // 000001b6 00c00000 14000000: points, the border's colour

// Words of group memory for one console wave (64 threads), one for each exchange below, for each wave of the group.
#define WORDS 4u
groupshared uint wave_words[4u * WORDS];

[numthreads(256, 1, 1)]
void main(uint3 group_id : SV_GroupID, uint gi : SV_GroupIndex)
{
    // The console's registers.
    precise uint v0 = 0u, v1 = 0u, v2 = 0u, v3 = 0u, v4 = 0u, v5 = 0u, v6 = 0u, v7 = 0u, v8 = 0u, v9 = 0u, v10 = 0u, v11 = 0u,
        v12 = 0u, v13 = 0u, v14 = 0u, v15 = 0u, v16 = 0u, v17 = 0u, v18 = 0u, v19 = 0u, v20 = 0u, v21 = 0u, v22 = 0u, v23 = 0u,
        v24 = 0u, v25 = 0u, v26 = 0u, v27 = 0u, v28 = 0u, v29 = 0u, v30 = 0u, v31 = 0u, v32 = 0u, v33 = 0u, v34 = 0u, v35 = 0u,
        v36 = 0u, v37 = 0u, v38 = 0u, v39 = 0u, v40 = 0u, v41 = 0u, v42 = 0u, v43 = 0u, v44 = 0u, v45 = 0u, v46 = 0u, v47 = 0u,
        v48 = 0u, v49 = 0u, v50 = 0u, v51 = 0u, v52 = 0u, v53 = 0u, v54 = 0u, v55 = 0u, v56 = 0u, v57 = 0u, v58 = 0u, v59 = 0u,
        v60 = 0u, v61 = 0u, v62 = 0u, v63 = 0u, v64 = 0u, v65 = 0u, v66 = 0u, v67 = 0u, v68 = 0u, v69 = 0u, v70 = 0u, v71 = 0u,
        v72 = 0u, v73 = 0u, v74 = 0u, v75 = 0u, v76 = 0u, v77 = 0u, v78 = 0u, v79 = 0u, v80 = 0u;
    precise uint s0 = 0u, s1 = 0u, s2 = 0u, s3 = 0u, s7 = 0u, s8 = 0u, s9 = 0u, s10 = 0u, s11 = 0u, s12 = 0u, s13 = 0u, s14 = 0u,
        s15 = 0u, s16 = 0u, s17 = 0u, s18 = 0u, s19 = 0u, s20 = 0u, s21 = 0u, s22 = 0u, s23 = 0u, s24 = 0u, s25 = 0u, s26 = 0u,
        s27 = 0u, s28 = 0u, s29 = 0u, s30 = 0u, s31 = 0u, s32 = 0u, s33 = 0u, s34 = 0u, s35 = 0u, s36 = 0u, s37 = 0u, s38 = 0u,
        s39 = 0u, s40 = 0u, s41 = 0u, s42 = 0u, s43 = 0u, s44 = 0u, s45 = 0u, s46 = 0u, s47 = 0u, s48 = 0u, s49 = 0u, s50 = 0u,
        s51 = 0u, s56 = 0u, s57 = 0u, s58 = 0u, s59 = 0u, s60 = 0u, s61 = 0u, s62 = 0u, s63 = 0u, s64 = 0u, s65 = 0u, s66 = 0u,
        s67 = 0u, s68 = 0u, s69 = 0u, s70 = 0u, s71 = 0u, s82 = 0u, s83 = 0u, s84 = 0u, s85 = 0u, s86 = 0u, s87 = 0u, s88 = 0u,
        s92 = 0u, s93 = 0u, s94 = 0u, s95 = 0u;
    uint h8 = 0u;
    bool vcc = false, scc = false, mark = false, cnd = false, m0 = false, m2 = false, m6 = false, m8 = false, m10 = false, m12 = false, m14 = false, m16 = false,
        m18 = false, m20 = false, m22 = false, m24 = false, m26 = false, m28 = false, m30 = false, m32 = false, m34 = false, m36 = false, m38 = false, m40 = false,
        m42 = false, m44 = false, m46 = false, m48 = false, m50 = false, m52 = false, m54 = false, m56 = false, m58 = false, m64 = false, m70 = false, m72 = false,
        m74 = false, m76 = false, m78 = false, m82 = false, m84 = false;
    bool g1t = false, g1f = false, g2t = false, g3t = false, g3f = false, g4t = false, g5t = false, g5f = false, g6t = false, g7t = false, g8t = false, g8f = false,
        g9t = false, g9f = false, g10t = false, g11t = false, g12t = false, g12f = false;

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
    uint e_0_220 = list_word(0u, 0x220u);
    uint b_0_220 = raw_base(e_0_220); e_0_220 = view_slot(e_0_220);
    uint e_0_260 = list_word(0u, 0x260u);
    uint b_0_260 = raw_base(e_0_260); e_0_260 = view_slot(e_0_260);
    uint e_0_2c0 = list_word(0u, 0x2c0u);
    uint e_0_320 = list_word(0u, 0x320u);
    uint e_0_340 = list_word(0u, 0x340u);
    uint e_0_360 = list_word(0u, 0x360u);
    uint e_0_380 = list_word(0u, 0x380u);
    uint e_0_3c0 = list_word(0u, 0x3c0u);
    uint e_0_3e0 = list_word(0u, 0x3e0u);
    uint e_0_420 = list_word(0u, 0x420u);
    uint e_0_440 = list_word(0u, 0x440u);
    uint e_0_480 = list_word(0u, 0x480u);
    uint e_0_4a0 = list_word(0u, 0x4a0u);
    uint e_0_4c0 = list_word(0u, 0x4c0u);
    uint e_0_4e0 = list_word(0u, 0x4e0u);
    uint e_0_520 = list_word(0u, 0x520u);
    uint e_0_540 = list_word(0u, 0x540u);
    uint e_0_560 = list_word(0u, 0x560u);
    uint e_0_5e0 = list_word(0u, 0x5e0u);
    uint e_0_680 = list_word(0u, 0x680u);
    uint e_0_6a0 = list_word(0u, 0x6a0u);
    uint e_0_6e0 = list_word(0u, 0x6e0u);
    uint e_0_720 = list_word(0u, 0x720u);
    uint e_0_740 = list_word(0u, 0x740u);
    uint e_0_760 = list_word(0u, 0x760u);
    uint e_0_7c0 = list_word(0u, 0x7c0u);
    uint e_0_7e0 = list_word(0u, 0x7e0u);
    uint e_0_840 = list_word(0u, 0x840u);
    uint b_0_840 = cbv_base(e_0_840); e_0_840 = view_slot(e_0_840);
    uint e_0_860 = list_word(0u, 0x860u);
    uint b_0_860 = cbv_base(e_0_860); e_0_860 = view_slot(e_0_860);
    uint e_0_880 = list_word(0u, 0x880u);
    uint b_0_880 = cbv_base(e_0_880); e_0_880 = view_slot(e_0_880);
    uint e_0_8a0 = list_word(0u, 0x8a0u);
    uint b_0_8a0 = cbv_base(e_0_8a0); e_0_8a0 = view_slot(e_0_8a0);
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

    // 0x00-0xf8: the tile and this thread's place in it (the console's group is 16 x 16).
    const uint own = gi >> 6u; // the console wave
    v0 = gi & 15u;
    v1 = gi >> 4u;
    {
        uint k = (buf(e_1_c0).Load(b_1_c0) & 31u) << 3u;
        uint tile = tile_list(e_0_780)[min(buf(e_1_20).Load(b_1_20 + k) + group_id.x + ud[1].w, MAX_INDEX)];
        v2 = tile >> 16u;
        v3 = ((tile >> 8u) & 0xffu) << 4u;
        v4 = (tile & 0xffu) << 4u;
    }

    // The words of the exchanges, before any of them is written.
    if (gi < 4u * WORDS) wave_words[gi] = 0u;
    GroupMemoryBarrierWithGroupSync();

    { uint4 t = buf(e_1_80).Load4(b_1_80 + 68u); s68 = t.x; s69 = t.y; s70 = t.z; s71 = t.w; } // fc
    s87 = v4; // 104
    s86 = v3; // 108
    s85 = v2; // 10c
    s7 = 0x0u; // 110
    v0 = s87 + v0; // 114
    v1 = s86 + v1; // 118
    v3 = asuint(float(v0)); // 11c
    v4 = asuint(float(v1)); // 120
    vcc = (asfloat(s68) > asfloat(v3)); // 128
    m0 = (asfloat(s69) > asfloat(v4)); // 12c
    m0 = (vcc && m0); // 134
    cnd = m0; // 138
    m0 = true; // 138
    g1t = cnd;
    g1f = !cnd;
    if (g1t)
    {
        v24 = asuint(float(int(v0))); // 158
        v30 = asuint(float(int(v1))); // 15c
        v2 = asuint((0.5f + asfloat(v24))); // 178
        v22 = uint(asfloat(v24)); // 17c
        v21 = uint(asfloat(v30)); // 180
        v3 = asuint(mul_leg(asfloat(s70), asfloat(v2))); // 194
        v4 = asuint((0.5f + asfloat(v30))); // 1a0
        s88 = s85 & 0x2004u; // 1a4
        scc = s88 != 0u; // 1a4
        s84 = 0x40b84a12u; // 1ac
        v6 = asuint(mad(asfloat(v3), 2.0f, -1.0f)); // 1b4
        scc = s88 == 0x0u; // 1bc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 32u); s64 = t.x; s65 = t.y; s66 = t.z; s67 = t.w; } // 1c4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 1cc
        { float4 t = tex(e_0_680).Load(int3(int2(v22, v21), 0)); v36 = asuint(t.x); v37 = asuint(t.y); v38 = asuint(t.z); v39 = asuint(t.w); } // 1d4
        { uint2 t = buf(e_1_120).Load2(b_1_120 + 64u); s82 = t.x; s83 = t.y; } // 1e0
        v4 = asuint(mul_leg(asfloat(s71), asfloat(v4))); // 1e8
        v2 = asuint(tex(e_0_3c0).Load(int3(int2(v22, v21), 0)).w); // 1ec
        { float4 t = tex(e_0_560).Load(int3(int2(v22, v21), 0)); v18 = asuint(t.x); v19 = asuint(t.z); v20 = asuint(t.w); } // 1f8
        v5 = asuint(tex(e_0_540).Load(int3(int2(v22, v21), 0)).x); // 204
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 210
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 210
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 218
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 218
        v7 = asuint(mad(asfloat(v4), -2.0f, 1.0f)); // 220
        s88 = buf(e_0_140).Load(b_0_140 + 308u); // 228
        v8 = utex(e_0_320).Load(int3(int2(v22, v21), 0)).y; // 230
        m76 = scc; // 23c
        { float4 t = tex(e_0_440).Load(int3(int2(v22, v21), 0)); v13 = asuint(t.y); v14 = asuint(t.z); v15 = asuint(t.w); } // 240
        s3 = s85 & 0x8u; // 250
        scc = s3 != 0u; // 250
        scc = s3 == 0x0u; // 254
        m72 = scc; // 258
        v6 = asuint((asfloat(s82) + asfloat(v6))); // 25c
        v7 = asuint((asfloat(s83) + asfloat(v7))); // 260
        v6 = asuint(mul_leg(asfloat(s19), asfloat(v6))); // 264
        v7 = asuint(mul_leg(asfloat(s23), asfloat(v7))); // 268
        v12 = asuint(mul_leg(asfloat(s16), asfloat(v6))); // 26c
        v16 = asuint(mul_leg(asfloat(s17), asfloat(v6))); // 270
        v6 = asuint(mul_leg(asfloat(s18), asfloat(v6))); // 274
        v12 = asuint(mad(asfloat(s20), asfloat(v7), asfloat(v12))); // 278
        v16 = asuint(mad(asfloat(s21), asfloat(v7), asfloat(v16))); // 27c
        v6 = asuint(mad(asfloat(s22), asfloat(v7), asfloat(v6))); // 280
        v28 = asuint((asfloat(v12) - asfloat(s0))); // 284
        v26 = asuint((asfloat(v16) - asfloat(s1))); // 288
        v27 = asuint((asfloat(v6) - asfloat(s2))); // 28c
        m0 = true; // 290
        v32 = asuint(mul_leg(asfloat(s8), asfloat(v28))); // 294
        v33 = asuint(mul_leg(asfloat(s9), asfloat(v28))); // 298
        v34 = asuint(mul_leg(asfloat(s10), asfloat(v28))); // 29c
        v32 = asuint(mad(asfloat(s12), asfloat(v26), asfloat(v32))); // 2a0
        v33 = asuint(mad(asfloat(s13), asfloat(v26), asfloat(v33))); // 2a4
        v34 = asuint(mad(asfloat(s14), asfloat(v26), asfloat(v34))); // 2a8
        v32 = asuint(mad(asfloat(s64), asfloat(v27), asfloat(v32))); // 2ac
        v33 = asuint(mad(asfloat(s65), asfloat(v27), asfloat(v33))); // 2b0
        v34 = asuint(mad(asfloat(s66), asfloat(v27), asfloat(v34))); // 2b4
        v9 = asuint((255.0f * asfloat(v37))); // 2bc
        v10 = asuint((255.0f * asfloat(v38))); // 2c4
        v11 = asuint((255.0f * asfloat(v39))); // 2cc
        v2 = asuint((255.0f * asfloat(v2))); // 2d8
        v16 = asuint((255.0f * asfloat(v19))); // 2e4
        v9 = uint(asfloat(v9)); // 2ec
        v10 = uint(asfloat(v10)); // 2f0
        v11 = uint(asfloat(v11)); // 2f4
        v19 = uint(asfloat(v2)); // 2f8
        v2 = 0x7fffffffu & v5; // 300
        v9 = (v10 << (0x8u & 31u)) | v9; // 308
        v29 = 0x1fu & v19; // 310
        v10 = (v11 << (0x10u & 31u)) | v9; // 314
        v9 = 0xfffu & v9; // 31c
        v10 = (v10 >> 12u) & 0xfffu; // 324
        v9 = asuint(float(v9)); // 32c
        v10 = asuint(float(v10)); // 330
        v9 = asuint(mad(0.0004884005f, asfloat(v9), -1.0f)); // 334
        v10 = asuint(mad(0.0004884005f, asfloat(v10), -1.0f)); // 340
        v11 = asuint((1.0f - abs(asfloat(v9)))); // 34c
        vcc = (0.0f <= asfloat(v10)); // 354
        v11 = asuint((asfloat(v11) - abs(asfloat(v10)))); // 358
        v17 = asuint(saturate((-asfloat(v11)))); // 360
        v7 = vcc ? asuint((-asfloat(v17))) : v17; // 368
        vcc = (0.0f <= asfloat(v9)); // 370
        v7 = asuint((asfloat(v7) + asfloat(v10))); // 374
        v12 = vcc ? asuint((-asfloat(v17))) : v17; // 378
        v17 = asuint((255.0f * asfloat(v20))); // 380
        v10 = asuint(mad(asfloat(v18), 2.0f, -1.0f)); // 388
        v6 = asuint((asfloat(v12) + asfloat(v9))); // 390
        v9 = asuint((asfloat(v7) * asfloat(v7))); // 394
        v12 = asuint(mad(asfloat(v18), asfloat(s84), -2.879521f)); // 398
        v23 = uint(asfloat(v17)); // 3a4
        v9 = asuint(mad(asfloat(v6), asfloat(v6), asfloat(v9))); // 3a8
        v10 = asuint(mul_leg(asfloat(v12), abs(asfloat(v10)))); // 3ac
        v12 = uint(asfloat(v16)); // 3b4
        v9 = asuint(mad(asfloat(v11), asfloat(v11), asfloat(v9))); // 3b8
        v35 = asuint(mul_leg(asfloat(s88), asfloat(v10))); // 3bc
        v31 = (v23 << (0x8u & 31u)) | v12; // 3c0
        v12 = 0x0u; // 3c8
        v9 = asuint(rsqrt(asfloat(v9))); // 3cc
        v6 = asuint(mul_leg(asfloat(v6), asfloat(v9))); // 3d0
        v7 = asuint(mul_leg(asfloat(v7), asfloat(v9))); // 3d4
        v5 = asuint(mul_leg(asfloat(v9), asfloat(v11))); // 3d8
        if (0x0u != v29)
        {
            v12 = 0x1u; // 3e4
            m2 = true; // 3e8
            if (0x1u != v29)
            {
                v12 = 0x4u; // 3f4
                m8 = true; // 3f8
                if (0x2u != v29)
                {
                    v12 = 0x2u; // 404
                    m10 = true; // 408
                    if (0x3u != v29)
                    {
                        v12 = 0x40u; // 414
                        m12 = true; // 418
                        if (0x4u != v29)
                        {
                            v12 = 0x10u; // 424
                            m14 = true; // 428
                            if (0x5u != v29)
                            {
                                v12 = 0x80u; // 434
                                m16 = true; // 43c
                                if (0x6u != v29)
                                {
                                    v12 = 0x8u; // 448
                                    m18 = true; // 44c
                                    if (0x7u != v29)
                                    {
                                        v12 = 0x1000u; // 458
                                        m20 = true; // 460
                                        if (0x8u != v29)
                                        {
                                            v12 = 0x200u; // 46c
                                            m22 = true; // 474
                                            if (0x9u != v29)
                                            {
                                                v12 = 0x4000u; // 480
                                                m24 = true; // 488
                                                if (0xau != v29)
                                                {
                                                    v12 = 0x8000u; // 494
                                                    m26 = true; // 49c
                                                    if (0xbu != v29)
                                                    {
                                                        v12 = 0x18000u; // 4a8
                                                        m28 = true; // 4b0
                                                        if (0xcu != v29)
                                                        {
                                                            v12 = 0x40000u; // 4bc
                                                            m30 = true; // 4c4
                                                            if (0x1cu != v29)
                                                            {
                                                                v12 = 0x2020u; // 4d0
                                                                m32 = true; // 4d8
                                                                if (0x1du != v29)
                                                                {
                                                                    v12 = 0x5u; // 4e4
                                                                    m34 = true; // 4e8
                                                                    if (0xdu != v29)
                                                                    {
                                                                        v12 = 0x8001u; // 4f4
                                                                        m36 = true; // 4fc
                                                                        if (0xeu != v29)
                                                                        {
                                                                            v12 = 0x18001u; // 508
                                                                            m38 = true; // 510
                                                                            if (0xfu != v29)
                                                                            {
                                                                                v12 = 0x3u; // 51c
                                                                                m40 = true; // 520
                                                                                if (0x10u != v29)
                                                                                {
                                                                                    v12 = 0x1001u; // 52c
                                                                                    m42 = true; // 534
                                                                                    if (0x11u != v29)
                                                                                    {
                                                                                        v12 = 0xcu; // 540
                                                                                        m44 = true; // 544
                                                                                        if (0x12u != v29)
                                                                                        {
                                                                                            v12 = 0x2cu; // 550
                                                                                            m46 = true; // 554
                                                                                            if (0x13u != v29)
                                                                                            {
                                                                                                v12 = 0xau; // 560
                                                                                                m48 = true; // 564
                                                                                                if (0x14u != v29)
                                                                                                {
                                                                                                    v12 = 0x422u; // 570
                                                                                                    m50 = true; // 578
                                                                                                    if (0x15u != v29)
                                                                                                    {
                                                                                                        v12 = 0x622u; // 584
                                                                                                        m52 = true; // 58c
                                                                                                        if (0x16u != v29)
                                                                                                        {
                                                                                                            v12 = 0x240u; // 598
                                                                                                            m54 = true; // 5a0
                                                                                                            if (0x17u != v29)
                                                                                                            {
                                                                                                                v12 = 0x8040u; // 5ac
                                                                                                                m56 = true; // 5b4
                                                                                                                if (0x18u != v29)
                                                                                                                {
                                                                                                                    v12 = 0x8200u; // 5bc
                                                                                                                    m58 = true; // 5c4
                                                                                                                    if (0x19u != v29)
                                                                                                                    {
                                                                                                                        vcc = (0x1bu == v29); // 5cc
                                                                                                                        v9 = vcc ? 0x21010u : 0x0u; // 5d0
                                                                                                                        vcc = (0x1au != v29); // 5dc
                                                                                                                        v12 = vcc ? v9 : 0x21000u; // 5e0
                                                                                                                    }
                                                                                                                    else
                                                                                                                    {
                                                                                                                        vcc = false; // 5cc
                                                                                                                        vcc = false; // 5dc
                                                                                                                    }
                                                                                                                }
                                                                                                                else
                                                                                                                {
                                                                                                                    m58 = false; // 5c4
                                                                                                                    vcc = false; // 5cc
                                                                                                                    vcc = false; // 5dc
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
        v9 = asuint(float(int(v22))); // 5ec
        v10 = asuint((asfloat(s68) + -1.0f)); // 5f0
        v11 = asuint((asfloat(s69) + -1.0f)); // 600
        v39 = v15; // 60c
        v36 = asuint((1.0f - asfloat(v36))); // 610
        vcc = (asfloat(v9) == asfloat(v10)); // 614
        v10 = uint(int(asfloat(v10))); // 618
        v17 = uint(int(asfloat(v11))); // 61c
        v9 = asuint(((asfloat(v9) + 0.5f) * 2.0f)); // 620
        m24 = true; // 628
        v16 = vcc ? 0xffffffffu : 0x1u; // 62c
        v20 = med3_i(v21, 0x0u, v17); // 634
        v9 = asuint(mad(asfloat(v9), asfloat(s70), -1.0f)); // 63c
        v19 = v16 + v22; // 644
        v19 = med3_i(v19, 0x0u, v10); // 648
        v10 = med3_i(v22, 0x0u, v10); // 650
        v19 = asuint(tex(e_0_540).Load(int3(int2(v19, v20), 0)).x); // 65c
        v20 = asuint(float(int(v21))); // 664
        vcc = (asfloat(v20) == asfloat(v11)); // 668
        v23 = vcc ? 0xffffffffu : 0x1u; // 66c
        v11 = v23 + v21; // 674
        vcc = (v16 != v23); // 678
        v11 = med3_i(v11, 0x0u, v17); // 67c
        v17 = asuint(tex(e_0_540).Load(int3(int2(v10, v11), 0)).x); // 684
        v10 = asuint(((asfloat(v20) + 0.5f) * 2.0f)); // 694
        v11 = asuint((float(int(v23)) * 2.0f)); // 69c
        v23 = vcc ? 0xbf800000u : 0x3f800000u; // 6a4
        v10 = asuint(mad((-asfloat(v10)), asfloat(s71), 1.0f)); // 6ac
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 8u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 6b8
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 24u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 6b8
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 40u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 6c0
        v25 = asuint((asfloat(s9) + 1.0f)); // 6cc
        v20 = asuint(mad(asfloat(s11), asfloat(v10), asfloat(s12))); // 6d4
        v37 = asuint(mad(asfloat(s14), asfloat(v10), asfloat(s15))); // 6dc
        v38 = asuint(mad(asfloat(v10), asfloat(s1), asfloat(s2))); // 6e4
        v10 = asuint(mad((-asfloat(v11)), asfloat(s71), asfloat(v10))); // 6ec
        v11 = asuint((float(int(v16)) * 2.0f)); // 6f4
        v2 = asuint((asfloat(v25) - asfloat(v2))); // 6fc
        v40 = asuint(mad(asfloat(s11), asfloat(v10), asfloat(s12))); // 700
        v41 = asuint(mad(asfloat(s14), asfloat(v10), asfloat(s15))); // 708
        v42 = asuint(mad(asfloat(v10), asfloat(s1), asfloat(s2))); // 710
        v11 = asuint(mad(asfloat(v11), asfloat(s70), asfloat(v9))); // 718
        v2 = asuint((1.0f / asfloat(v2))); // 720
        v40 = asuint(mad(asfloat(s10), asfloat(v9), asfloat(v40))); // 724
        v41 = asuint(mad(asfloat(s13), asfloat(v9), asfloat(v41))); // 728
        v42 = asuint(mad(asfloat(s0), asfloat(v9), asfloat(v42))); // 72c
        v20 = asuint(mad(asfloat(s10), asfloat(v11), asfloat(v20))); // 730
        v37 = asuint(mad(asfloat(s13), asfloat(v11), asfloat(v37))); // 734
        v38 = asuint(mad(asfloat(s0), asfloat(v11), asfloat(v38))); // 738
        v2 = asuint(mul_leg(asfloat(s8), asfloat(v2))); // 73c
        v11 = asuint(mul_leg(asfloat(v2), asfloat(v28))); // 740
        v10 = asuint(mul_leg(asfloat(v2), asfloat(v27))); // 744
        v9 = asuint((asfloat(v25) - abs(asfloat(v19)))); // 74c
        v9 = asuint((1.0f / asfloat(v9))); // 754
        v19 = asuint(mul_leg(asfloat(s8), asfloat(v9))); // 758
        v9 = asuint(mul_leg(asfloat(v2), asfloat(v26))); // 75c
        v20 = asuint(mad(asfloat(v20), asfloat(v19), (-asfloat(v11)))); // 760
        v37 = asuint(mad(asfloat(v37), asfloat(v19), (-asfloat(v9)))); // 768
        v19 = asuint(mad(asfloat(v38), asfloat(v19), (-asfloat(v10)))); // 770
        v17 = asuint((asfloat(v25) - abs(asfloat(v17)))); // 77c
        v17 = asuint((1.0f / asfloat(v17))); // 784
        v17 = asuint(mul_leg(asfloat(s8), asfloat(v17))); // 788
        v38 = asuint(mad(asfloat(v42), asfloat(v17), (-asfloat(v10)))); // 78c
        v40 = asuint(mad(asfloat(v40), asfloat(v17), (-asfloat(v11)))); // 794
        v17 = asuint(mad(asfloat(v41), asfloat(v17), (-asfloat(v9)))); // 79c
        v41 = asuint(mul_leg(asfloat(v38), asfloat(v37))); // 7a4
        v41 = asuint(mad(asfloat(v17), asfloat(v19), (-asfloat(v41)))); // 7a8
        v19 = asuint(mul_leg(asfloat(v40), asfloat(v19))); // 7b0
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v20))); // 7b4
        v19 = asuint(mad(asfloat(v38), asfloat(v20), (-asfloat(v19)))); // 7b8
        v17 = asuint(mad(asfloat(v40), asfloat(v37), (-asfloat(v17)))); // 7c0
        v37 = 0x80u & v12; // 7c8
        v16 = asuint((asfloat(v19) * asfloat(v19))); // 7d0
        v16 = asuint(mad(asfloat(v41), asfloat(v41), asfloat(v16))); // 7d4
        v16 = asuint(mad(asfloat(v17), asfloat(v17), asfloat(v16))); // 7d8
        v16 = asuint(rsqrt(asfloat(v16))); // 7dc
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v23))); // 7e0
        v20 = asuint(mul_leg(asfloat(v16), asfloat(v19))); // 7e4
        v19 = asuint(mul_leg(asfloat(v16), asfloat(v41))); // 7e8
        v17 = asuint(mul_leg(asfloat(v16), asfloat(v17))); // 7ec
        v23 = asuint((asfloat(v20) * asfloat(v20))); // 7f0
        v23 = asuint(mad(asfloat(v19), asfloat(v19), asfloat(v23))); // 7f4
        v23 = asuint(mad(asfloat(v17), asfloat(v17), asfloat(v23))); // 7f8
        v23 = asuint(rsqrt(asfloat(v23))); // 7fc
        v19 = asuint(mul_leg(asfloat(v19), asfloat(v23))); // 800
        v16 = asuint(mul_leg(asfloat(v20), asfloat(v23))); // 804
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v23))); // 808
        if (0x0u == v37)
        {
            v20 = 0x2400u & v12; // 814
            m26 = true; // 81c
            if (0x0u == v20)
            {
                v14 = 0x5u & v12; // 828
                v13 = 0x0u; // 82c
                m8 = true; // 830
                if (0x5u != v14)
                {
                    v13 = 0x8001u & v12; // 83c
                    v14 = 0x3u & v12; // 844
                    v18 = 0x1001u & v12; // 848
                    m2 = (0x8001u == v13); // 850
                    vcc = (0x3u == v14); // 85c
                    m0 = (0x1001u == v18); // 860
                    v13 = 0x0u; // 86c
                    m2 = (m2 || vcc); // 870
                    m0 = (m0 || m2); // 874
                    m0 = !m0; // 878
                    m2 = true; // 87c
                    if (m0)
                    {
                        v13 = 0xcu & v12; // 884
                        m10 = true; // 888
                        if (0xcu == v13)
                        {
                            v13 = 0x10u | v12; // 890
                            vcc = (0.0f < asfloat(v15)); // 894
                            v14 = vcc ? v13 : v12; // 898
                        }
                        else
                        {
                            vcc = false; // 894
                            v13 = 0xau & v12; // 8a4
                            m12 = true; // 8a8
                            if (0xau == v13)
                            {
                                v13 = 0x10u | v12; // 8b0
                                vcc = (0.0f < asfloat(v15)); // 8b4
                                v14 = vcc ? v13 : v12; // 8b8
                            }
                            else
                            {
                                vcc = false; // 8b4
                                v14 = 0x8040u & v12; // 8c4
                                v13 = 0x0u; // 8cc
                                m14 = true; // 8d0
                                if (0x8040u != v14)
                                {
                                    v13 = 0x1000u & v12; // 8e0
                                    m16 = true; // 8e8
                                    if (0x0u == v13)
                                    {
                                        v13 = 0x10u & v12; // 8f4
                                        m18 = true; // 8f8
                                        if (0x0u == v13)
                                        {
                                            v18 = 0x4201u & v12; // 904
                                            v13 = 0x0u; // 90c
                                            v14 = v12; // 910
                                            m20 = true; // 914
                                            if (0x0u == v18)
                                            {
                                                vcc = (0x0u != v12); // 91c
                                                m0 = (0.0f < asfloat(v15)); // 920
                                                v14 = 0x10u | v12; // 928
                                                vcc = (m0 && vcc); // 92c
                                                v13 = vcc ? v15 : 0x0u; // 930
                                                v14 = vcc ? v14 : v12; // 934
                                            }
                                            else
                                            {
                                                vcc = false; // 91c
                                                m0 = false; // 920
                                                vcc = false; // 92c
                                            }
                                        }
                                        else
                                        {
                                            m0 = true; // 944
                                            if (0x1bu == v29)
                                            {
                                                v13 = asuint((255.0f * asfloat(v15))); // 94c
                                                v13 = uint(asfloat(v13)); // 954
                                                v13 = (v13 >> 4u) & 0xfu; // 958
                                                v13 = asuint(float(v13 & 0xffu)); // 960
                                                v39 = asuint((0.06666667f * asfloat(v13))); // 964
                                            }
                                            v14 = v12; // 970
                                            v13 = v39; // 974
                                        }
                                    }
                                    else
                                    {
                                        v14 = 0x20010u & v12; // 984
                                        v13 = 0x0u; // 98c
                                        m0 = true; // 990
                                        if (0x20010u == v14)
                                        {
                                            v13 = asuint((255.0f * asfloat(v15))); // 99c
                                            v13 = uint(asfloat(v13)); // 9a4
                                            v13 = (v13 >> 4u) & 0xfu; // 9a8
                                            v13 = asuint(float(v13 & 0xffu)); // 9b0
                                            v13 = asuint((0.06666667f * asfloat(v13))); // 9b4
                                        }
                                        v14 = v12; // 9c0
                                    }
                                    v12 = v14; // 9c8
                                }
                                v14 = v12; // 9d0
                                v39 = v13; // 9d4
                            }
                        }
                        v12 = v14; // 9dc
                        v13 = v39; // 9e0
                    }
                }
            }
            else
            {
                v15 = asuint(float(v21)); // a08
                v20 = asuint(float(v22)); // a0c
                v39 = 0x2000u & v12; // a10
                v20 = asuint(mad(asfloat(s68), asfloat(v15), asfloat(v20))); // a18
                v15 = uint(asfloat(v20)); // a1c
                v20 = v15 >> (0x5u & 31u); // a20
                v15 = 0x1u << (v15 & 31u); // a24
                { float4 t = tex(e_0_480).Load(int3(int2(v22, v21), 0)); v44 = asuint(t.x); v45 = asuint(t.y); v46 = asuint(t.z); v47 = asuint(t.w); } // a30
                m20 = true; // a40
                v48 = typed(e_0_a0, v20); // a44
                { float4 t = tex(e_0_740).Load(int3(int2(v22, v21), 0)); v40 = asuint(t.x); v41 = asuint(t.y); v42 = asuint(t.z); v43 = asuint(t.w); } // a4c
                v20 = asuint((255.0f * asfloat(v44))); // a5c
                v23 = asuint((255.0f * asfloat(v45))); // a64
                v37 = asuint((255.0f * asfloat(v46))); // a6c
                v15 = v15 & v48; // a78
                v20 = uint(asfloat(v20)); // a7c
                v23 = uint(asfloat(v23)); // a80
                v37 = uint(asfloat(v37)); // a84
                v20 = (v23 << (0x8u & 31u)) | v20; // a88
                v23 = (v37 << (0x10u & 31u)) | v20; // a90
                v20 = 0xfffu & v20; // a98
                v23 = (v23 >> 12u) & 0xfffu; // aa0
                v20 = asuint(float(v20)); // aa8
                v23 = asuint(float(v23)); // aac
                v20 = asuint(mad(0.0004884005f, asfloat(v20), -1.0f)); // ab0
                v23 = asuint(mad(0.0004884005f, asfloat(v23), -1.0f)); // abc
                v37 = asuint((1.0f - abs(asfloat(v20)))); // ac8
                vcc = (0.0f <= asfloat(v23)); // ad0
                v44 = asuint((asfloat(v37) - abs(asfloat(v23)))); // ad4
                v37 = asuint(saturate((-asfloat(v44)))); // adc
                v38 = vcc ? asuint((-asfloat(v37))) : v37; // ae4
                vcc = (0.0f <= asfloat(v20)); // aec
                v38 = asuint((asfloat(v38) + asfloat(v23))); // af0
                v37 = vcc ? asuint((-asfloat(v37))) : v37; // af4
                v23 = asuint((asfloat(v38) * asfloat(v38))); // afc
                v20 = asuint((asfloat(v37) + asfloat(v20))); // b00
                v37 = asuint((1.0f - asfloat(v47))); // b04
                v23 = asuint(mad(asfloat(v20), asfloat(v20), asfloat(v23))); // b08
                v23 = asuint(mad(asfloat(v44), asfloat(v44), asfloat(v23))); // b0c
                v45 = asuint(rsqrt(asfloat(v23))); // b10
                v23 = asuint(mul_leg(asfloat(v20), asfloat(v45))); // b14
                v38 = asuint(mul_leg(asfloat(v38), asfloat(v45))); // b18
                v20 = asuint(mul_leg(asfloat(v45), asfloat(v44))); // b1c
                if (0x0u == v39)
                {
                    v39 = v12 >> (0xau & 31u); // b28
                    v44 = 0x0u; // b2c
                    m22 = true; // b30
                    v43 = 0x1u & v39; // b38
                    v39 = 0x0u; // b3c
                    if (0x1u == v43)
                    {
                        v18 = asuint((255.0f * asfloat(v18))); // b48
                        v35 = asuint((255.0f * asfloat(v41))); // b50
                        v41 = 0x0u; // b60
                        v47 = 0x3f800000u; // b64
                        v39 = uint(asfloat(v18)); // b68
                        v18 = asuint((255.0f * asfloat(v40))); // b6c
                        v40 = uint(asfloat(v35)); // b74
                        v44 = v41; // b78
                        v45 = v47; // b7c
                        v39 = (v39 >> 6u) & 0x1u; // b80
                        v18 = uint(asfloat(v18)); // b88
                        v35 = v40 << (0x8u & 31u); // b8c
                        v43 = v41; // b90
                        v48 = v41; // b94
                        v46 = v41; // b98
                        v49 = v47; // b9c
                        v35 = (v35 & 0x700u) | v18; // ba0
                        v18 = 0x8u & v40; // bac
                        v40 = v41; // bb0
                        v50 = v5; // bb4
                        v51 = v7; // bb8
                        v52 = v6; // bbc
                        vcc = (0x0u == v18); // bc0
                        m28 = true; // bc4
                        v18 = vcc ? v42 : 0x0u; // bc8
                        if (0x7ffu != v35)
                        {
                            v50 = v5; // be0
                            v51 = v7; // be4
                            v52 = v6; // be8
                            m30 = true; // bec
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v35 * 32u + 0u)); v53 = t.x; v54 = t.y; v55 = t.z; } // bf4
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v35 * 32u + 12u)); v43 = t.x; v44 = t.y; v45 = t.z; } // bfc
                            v40 = asuint(mul_leg(asfloat(v54), asfloat(v44))); // c08
                            v40 = asuint(mad(asfloat(v53), asfloat(v43), asfloat(v40))); // c0c
                            v40 = asuint(mad(asfloat(v55), asfloat(v45), asfloat(v40))); // c10
                            v41 = asuint(mad(asfloat(v44), (-asfloat(v40)), asfloat(v54))); // c14
                            v47 = asuint(mad(asfloat(v43), (-asfloat(v40)), asfloat(v53))); // c1c
                            v40 = asuint(mad(asfloat(v45), (-asfloat(v40)), asfloat(v55))); // c24
                            v46 = asuint((asfloat(v41) * asfloat(v41))); // c2c
                            v46 = asuint(mad(asfloat(v47), asfloat(v47), asfloat(v46))); // c30
                            v46 = asuint(mad(asfloat(v40), asfloat(v40), asfloat(v46))); // c34
                            v48 = asuint(rsqrt(asfloat(v46))); // c38
                            v49 = asuint(mul_leg(asfloat(v47), asfloat(v48))); // c3c
                            v47 = asuint(mul_leg(asfloat(v45), asfloat(v53))); // c40
                            v46 = asuint(mul_leg(asfloat(v41), asfloat(v48))); // c44
                            v41 = asuint(mul_leg(asfloat(v44), asfloat(v55))); // c48
                            v40 = asuint(mul_leg(asfloat(v40), asfloat(v48))); // c4c
                            v47 = asuint(mad(asfloat(v43), asfloat(v55), (-asfloat(v47)))); // c50
                            v41 = asuint(mad(asfloat(v45), asfloat(v54), (-asfloat(v41)))); // c58
                            v54 = asuint(mul_leg(asfloat(v43), asfloat(v54))); // c60
                            v48 = asuint((asfloat(v47) * asfloat(v47))); // c64
                            v53 = asuint(mad(asfloat(v44), asfloat(v53), (-asfloat(v54)))); // c68
                            v48 = asuint(mad(asfloat(v41), asfloat(v41), asfloat(v48))); // c70
                            v48 = asuint(mad(asfloat(v53), asfloat(v53), asfloat(v48))); // c74
                            v54 = asuint(rsqrt(asfloat(v48))); // c78
                            v48 = asuint(mul_leg(asfloat(v41), asfloat(v54))); // c7c
                            v47 = asuint(mul_leg(asfloat(v47), asfloat(v54))); // c80
                            v41 = asuint(mul_leg(asfloat(v53), asfloat(v54))); // c84
                            if (1.0f > asfloat(v42))
                            {
                                { uint2 t = buf(e_0_840).Load2(b_0_840 + 56u); s32 = t.x; s33 = t.y; } // c90
                                s0 = 0x0u; // ca0
                                s1 = 0xc00000u; // ca4
                                s2 = 0x18500000u; // cac
                                s3 = 0x0u; // cb4
                                v42 = asuint((1.0f - asfloat(v42))); // cb8
                                v50 = asuint(mul_leg(asfloat(s33), asfloat(v13))); // cc0
                                v51 = asuint(mul_leg(asfloat(s33), asfloat(v14))); // cc4
                                { float4 t = tex(e_0_2c0).SampleLevel(samp_0, float2(asfloat(v50), asfloat(v51)), 0.0f); v50 = asuint(t.x); v51 = asuint(t.y); } // cc8
                                v51 = asuint(mad(asfloat(v51), 2.0f, -1.0f)); // cd8
                                v50 = asuint(mad(asfloat(v50), 2.0f, -1.0f)); // ce0
                                v51 = asuint(mul_leg(asfloat(s32), asfloat(v51))); // ce8
                                v50 = asuint(mul_leg(asfloat(s32), asfloat(v50))); // cec
                                v52 = asuint(mul_leg(asfloat(v51), asfloat(v47))); // cf0
                                v53 = asuint(mul_leg(asfloat(v51), asfloat(v48))); // cf4
                                v51 = asuint(mul_leg(asfloat(v51), asfloat(v41))); // cf8
                                v52 = asuint(mad(asfloat(v50), asfloat(v46), asfloat(v52))); // cfc
                                v53 = asuint(mad(asfloat(v50), asfloat(v49), asfloat(v53))); // d00
                                v51 = asuint(mad(asfloat(v50), asfloat(v40), asfloat(v51))); // d04
                                v54 = asuint(mad(asfloat(v52), asfloat(v42), asfloat(v7))); // d08
                                v50 = asuint(mad(asfloat(v53), asfloat(v42), asfloat(v6))); // d10
                                v42 = asuint(mad(asfloat(v51), asfloat(v42), asfloat(v5))); // d18
                                v52 = asuint((asfloat(v54) * asfloat(v54))); // d20
                                v52 = asuint(mad(asfloat(v50), asfloat(v50), asfloat(v52))); // d24
                                v52 = asuint(mad(asfloat(v42), asfloat(v42), asfloat(v52))); // d28
                                v53 = asuint(rsqrt(asfloat(v52))); // d2c
                                v52 = asuint(mul_leg(asfloat(v50), asfloat(v53))); // d30
                                v51 = asuint(mul_leg(asfloat(v54), asfloat(v53))); // d34
                                v50 = asuint(mul_leg(asfloat(v42), asfloat(v53))); // d38
                            }
                        }
                        v38 = asuint((asfloat(v38) - asfloat(v51))); // d40
                        v23 = asuint((asfloat(v23) - asfloat(v52))); // d44
                        v20 = asuint((asfloat(v20) - asfloat(v50))); // d48
                        vcc = (0x7ffu != v35); // d4c
                        m0 = (0.019607844f < asfloat(v18)); // d54
                        v51 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v51))); // d60
                        v52 = asuint(mad(asfloat(v23), asfloat(v37), asfloat(v52))); // d64
                        v50 = asuint(mad(asfloat(v20), asfloat(v37), asfloat(v50))); // d68
                        v35 = 0x1u | v12; // d6c
                        m0 = (m0 && vcc); // d70
                        v23 = asuint((asfloat(v51) * asfloat(v51))); // d74
                        v23 = asuint(mad(asfloat(v52), asfloat(v52), asfloat(v23))); // d78
                        v23 = asuint(mad(asfloat(v50), asfloat(v50), asfloat(v23))); // d7c
                        v20 = asuint(rsqrt(asfloat(v23))); // d80
                        v23 = asuint(mul_leg(asfloat(v20), asfloat(v52))); // d84
                        v38 = asuint(mul_leg(asfloat(v20), asfloat(v51))); // d88
                        v20 = asuint(mul_leg(asfloat(v20), asfloat(v50))); // d8c
                        m8 = true; // d90
                        if (m0)
                        {
                            v14 = asuint(mad(asfloat(v14), 2.0f, -1.0f)); // d98
                            v13 = asuint(mad(asfloat(v13), 2.0f, -1.0f)); // da0
                            { uint4 t = buf(e_0_840).Load4(b_0_840 + 80u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // dac
                            v35 = 0x805u | v12; // db4
                            s10 = buf(e_0_840).Load(b_0_840 + 64u); // dbc
                            v36 = asuint((asfloat(v14) * asfloat(v14))); // dc4
                            v42 = asuint(mul_leg(asfloat(v46), asfloat(v13))); // dc8
                            v12 = asuint(mul_leg(asfloat(v49), asfloat(v13))); // dcc
                            v36 = asuint(mad(asfloat(v13), asfloat(v13), asfloat(v36))); // dd0
                            v42 = asuint(mad(asfloat(v47), asfloat(v14), asfloat(v42))); // dd4
                            v13 = asuint(mul_leg(asfloat(v40), asfloat(v13))); // dd8
                            v12 = asuint(mad(asfloat(v48), asfloat(v14), asfloat(v12))); // ddc
                            v36 = asuint(sqrt(asfloat(v36))); // de0
                            v46 = asuint((asfloat(v42) * asfloat(v42))); // de4
                            v13 = asuint(mad(asfloat(v41), asfloat(v14), asfloat(v13))); // de8
                            v46 = asuint(mad(asfloat(v12), asfloat(v12), asfloat(v46))); // dec
                            v36 = asuint(saturate(mul_leg(asfloat(s0), asfloat(v36)))); // df4
                            v46 = asuint(mad(asfloat(v13), asfloat(v13), asfloat(v46))); // dfc
                            v36 = asuint(log2(asfloat(v36))); // e00
                            v14 = asuint(rsqrt(asfloat(v46))); // e04
                            v36 = asuint(mul_leg(asfloat(s2), asfloat(v36))); // e08
                            v12 = asuint(mad((-asfloat(v12)), asfloat(v14), (-asfloat(v43)))); // e0c
                            v36 = asuint(exp2(asfloat(v36))); // e14
                            v13 = asuint(mad((-asfloat(v13)), asfloat(v14), (-asfloat(v45)))); // e18
                            v40 = asuint(mul_leg(asfloat(s1), asfloat(v12))); // e20
                            v43 = asuint(mad(asfloat(s1), asfloat(v12), asfloat(v43))); // e24
                            v12 = asuint(mad((-asfloat(v42)), asfloat(v14), (-asfloat(v44)))); // e28
                            v14 = asuint(mul_leg(asfloat(s1), asfloat(v13))); // e30
                            v45 = asuint(mad(asfloat(s1), asfloat(v13), asfloat(v45))); // e34
                            v43 = asuint(mad((-asfloat(v36)), asfloat(v40), asfloat(v43))); // e38
                            v40 = asuint(mul_leg(asfloat(s1), asfloat(v12))); // e40
                            v44 = asuint(mad(asfloat(s1), asfloat(v12), asfloat(v44))); // e44
                            v45 = asuint(mad((-asfloat(v36)), asfloat(v14), asfloat(v45))); // e48
                            v44 = asuint(mad((-asfloat(v36)), asfloat(v40), asfloat(v44))); // e50
                            v36 = s10; // e58
                            v12 = asuint((asfloat(v44) * asfloat(v44))); // e5c
                            v12 = asuint(mad(asfloat(v43), asfloat(v43), asfloat(v12))); // e60
                            v12 = asuint(mad(asfloat(v45), asfloat(v45), asfloat(v12))); // e64
                            v12 = asuint(rsqrt(asfloat(v12))); // e68
                            v13 = asuint(mad(asfloat(v43), asfloat(v12), (-asfloat(v6)))); // e6c
                            v6 = asuint(mad(asfloat(v13), asfloat(v18), asfloat(v6))); // e74
                            v13 = asuint(mad(asfloat(v44), asfloat(v12), (-asfloat(v7)))); // e78
                            v12 = asuint(mad(asfloat(v45), asfloat(v12), (-asfloat(v5)))); // e80
                            v7 = asuint(mad(asfloat(v13), asfloat(v18), asfloat(v7))); // e88
                            v5 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v5))); // e8c
                            v13 = asuint((asfloat(v7) * asfloat(v7))); // e90
                            v13 = asuint(mad(asfloat(v6), asfloat(v6), asfloat(v13))); // e94
                            v13 = asuint(mad(asfloat(v5), asfloat(v5), asfloat(v13))); // e98
                            v12 = asuint(rsqrt(asfloat(v13))); // e9c
                            v6 = asuint(mul_leg(asfloat(v6), asfloat(v12))); // ea0
                            v7 = asuint(mul_leg(asfloat(v7), asfloat(v12))); // ea4
                            v5 = asuint(mul_leg(asfloat(v5), asfloat(v12))); // ea8
                        }
                        v12 = v35; // eb0
                        v44 = v37; // eb4
                        v35 = 0x0u; // eb8
                    }
                    v13 = 0x0u; // ec0
                }
                else
                {
                    v13 = asuint((255.0f * asfloat(v40))); // ed0
                    vcc = (0x0u != v15); // ed8
                    v12 = 0x10u | v12; // edc
                    v39 = 0x0u; // ee0
                    m0 = true; // ee4
                    v14 = uint(asfloat(v13)); // ee8
                    v13 = vcc ? v37 : 0x0u; // eec
                    v14 = (v14 & 0x80u) | v15; // ef0
                    if (0x0u != v14)
                    {
                        v14 = asuint((255.0f * asfloat(v18))); // f00
                        v14 = uint(asfloat(v14)); // f08
                        v39 = (v14 >> 6u) & 0x1u; // f0c
                    }
                    v44 = 0x0u; // f18
                    m0 = true; // f1c
                    if (vcc)
                    {
                        v14 = asuint((asfloat(v38) - asfloat(v7))); // f24
                        v23 = asuint((asfloat(v23) - asfloat(v6))); // f28
                        v20 = asuint((asfloat(v20) - asfloat(v5))); // f2c
                        v44 = v37; // f30
                        v14 = asuint(mad(asfloat(v13), asfloat(v14), asfloat(v7))); // f34
                        v18 = asuint(mad(asfloat(v13), asfloat(v23), asfloat(v6))); // f3c
                        v13 = asuint(mad(asfloat(v13), asfloat(v20), asfloat(v5))); // f44
                        v23 = asuint((asfloat(v14) * asfloat(v14))); // f4c
                        v23 = asuint(mad(asfloat(v18), asfloat(v18), asfloat(v23))); // f50
                        v23 = asuint(mad(asfloat(v13), asfloat(v13), asfloat(v23))); // f54
                        v20 = asuint(rsqrt(asfloat(v23))); // f58
                        v23 = asuint(mul_leg(asfloat(v20), asfloat(v18))); // f5c
                        v38 = asuint(mul_leg(asfloat(v20), asfloat(v14))); // f60
                        v20 = asuint(mul_leg(asfloat(v20), asfloat(v13))); // f64
                    }
                    v35 = 0x0u; // f6c
                    v13 = v43; // f70
                }
                v14 = (v12 & 0x400u) | v15; // f78
                m0 = (0x0u != v39); // f84
                vcc = (0x0u != v14); // f8c
                m0 = (vcc && m0); // f90
                cnd = m0; // f94
                m0 = true; // f94
                if (cnd)
                {
                    v14 = asuint((asfloat(v38) - asfloat(v7))); // f9c
                    v15 = asuint((asfloat(v23) - asfloat(v6))); // fa0
                    v7 = asuint(mad(asfloat(v44), asfloat(v14), asfloat(v7))); // fa4
                    v14 = asuint((asfloat(v20) - asfloat(v5))); // fa8
                    v6 = asuint(mad(asfloat(v44), asfloat(v15), asfloat(v6))); // fac
                    v15 = asuint((asfloat(v7) * asfloat(v7))); // fb0
                    v5 = asuint(mad(asfloat(v44), asfloat(v14), asfloat(v5))); // fb4
                    v15 = asuint(mad(asfloat(v6), asfloat(v6), asfloat(v15))); // fb8
                    v15 = asuint(mad(asfloat(v5), asfloat(v5), asfloat(v15))); // fbc
                    v20 = asuint(rsqrt(asfloat(v15))); // fc0
                    v6 = asuint(mul_leg(asfloat(v20), asfloat(v6))); // fc4
                    v7 = asuint(mul_leg(asfloat(v20), asfloat(v7))); // fc8
                    v5 = asuint(mul_leg(asfloat(v20), asfloat(v5))); // fcc
                }
            }
            v39 = v13; // fd4
        }
        v13 = 0x0u; // fdc
        v23 = 0x7u & v8; // fe0
        v18 = 0x0u; // fe4
        m64 = true; // fe8
        v14 = v13; // fec
        v15 = v13; // ff0
        v20 = v13; // ff4
        g2t = (0x7u != v23);
    }
    if (g2t)
    {
        v13 = 0x490u & v12; // 1008
        m70 = true; // 1010
        g3t = (0x0u == v13);
        g3f = !((0x0u == v13));
    }
    if (g3t)
    {
        v18 = 0x0u; // 1024
        m74 = true; // 1028
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 1030
        v13 = asuint(mul_leg(asfloat(s1), asfloat(v7))); // 103c
        v15 = asuint(mad(asfloat(v6), (-asfloat(s0)), (-asfloat(v13)))); // 1040
        v13 = 0x0u; // 1048
        v15 = asuint(mad((-asfloat(v5)), asfloat(s2), asfloat(v15))); // 104c
        v14 = v13; // 1054
        v20 = v13; // 1058
        v37 = asuint((0.01f + asfloat(v15))); // 105c
        v15 = v13; // 1064
        g4t = (0.0f <= asfloat(v37));
    }
    if (g4t)
    {
        v15 = asuint(tex(e_0_4a0).Load(int3(int2(v22, v21), 0)).x); // 107c
        v14 = v12 >> (0x6u & 31u); // 109c
        vcc = (0.0f == asfloat(v36)); // 10a0
        v20 = 0x3f800000u; // 10a4
        v14 = 0x1u & v14; // 10a8
        m0 = (0x1u == v14); // 10b0
        vcc = (vcc && m0); // 10b8
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 10c0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s56 = t.x; s57 = t.y; s58 = t.z; s59 = t.w; } // 10c8
        s20 = buf(e_1_120).Load(b_1_120 + 280u); // 10d0
        s3 = s20 >> 0x1u; // 10dc
        s3 = 0x1u & s3; // 10e0
        scc = s3 != 0u; // 10e0
        scc = s3 == 0x1u; // 10e4
        m78 = scc; // 10e8
        v13 = asuint((asfloat(v25) - asfloat(v15))); // 10f0
        v13 = asuint((1.0f / asfloat(v13))); // 10f4
        v13 = asuint(mul_leg(asfloat(s2), asfloat(v13))); // 10f8
        v25 = vcc ? v13 : v2; // 10fc
        vcc = !m72; // 1100
        v40 = asuint(mad(asfloat(v25), asfloat(v28), asfloat(s56))); // 1104
        v41 = asuint(mad(asfloat(v25), asfloat(v26), asfloat(s57))); // 110c
        v42 = asuint(mad(asfloat(v25), asfloat(v27), asfloat(s58))); // 1114
        if (vcc)
        {
            v13 = 0x0u; // 1130
            v37 = 0x3f800000u; // 1134
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 113c
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1144
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1144
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 114c
            v20 = asuint(mul_leg(asfloat(s8), asfloat(v40))); // 1158
            v15 = asuint(mul_leg(asfloat(s12), asfloat(v40))); // 115c
            v18 = asuint(mul_leg(asfloat(s0), asfloat(v40))); // 1160
            v20 = asuint(mad(asfloat(s9), asfloat(v41), asfloat(v20))); // 1164
            v15 = asuint(mad(asfloat(s13), asfloat(v41), asfloat(v15))); // 1168
            v18 = asuint(mad(asfloat(s1), asfloat(v41), asfloat(v18))); // 116c
            v20 = asuint(mad(asfloat(s10), asfloat(v42), asfloat(v20))); // 1170
            v15 = asuint(mad(asfloat(s14), asfloat(v42), asfloat(v15))); // 1174
            v18 = asuint(mad(asfloat(s2), asfloat(v42), asfloat(v18))); // 1178
            v20 = asuint((asfloat(s11) + asfloat(v20))); // 117c
            v36 = asuint((asfloat(s15) + asfloat(v15))); // 1180
            v18 = asuint((asfloat(s3) + asfloat(v18))); // 1184
            v14 = asuint(mad(asfloat(v20), 2.0f, -1.0f)); // 1188
            v15 = asuint(mad(asfloat(v36), 2.0f, -1.0f)); // 1190
            m0 = (abs(asfloat(v14)) <= 1.0f); // 119c
            m2 = (abs(asfloat(v15)) <= 1.0f); // 11a4
            v38 = 0x7fffffffu & v14; // 11ac
            v43 = 0x7fffffffu & v15; // 11b4
            v14 = v13; // 11bc
            v15 = v13; // 11c0
            m0 = (m0 && m2); // 11c4
            m18 = true; // 11c8
            if (m0)
            {
                v13 = 0x3f800000u; // 11d8
                s0 = 0x92u; // 11dc
                s1 = 0xc00000u; // 11e0
                s2 = 0x14500000u; // 11e8
                s3 = 0x0u; // 11f0
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v20), asfloat(v36)), asfloat(v13)); v13 = asuint(t.x); v14 = asuint(t.y); v15 = asuint(t.z); } // 11f8
                v20 = asuint(max(asfloat(v38), asfloat(v43))); // 1204
                v20 = asuint((-0.9f + asfloat(v20))); // 1208
                v37 = asuint(saturate((10.0f * asfloat(v20)))); // 1210
            }
            v13 = asuint(mad(asfloat(v14), asfloat(v18), (-asfloat(v13)))); // 1224
            v13 = asuint(max(0.0f, asfloat(v13))); // 122c
            v13 = asuint(min(asfloat(v15), asfloat(v13))); // 1230
            v13 = asuint((-1.442695f * asfloat(v13))); // 1234
            v13 = asuint(exp2(asfloat(v13))); // 123c
            v20 = asuint(saturate((asfloat(v13) + asfloat(s17)))); // 1240
            v15 = asuint((asfloat(s16) - asfloat(v20))); // 1248
            v20 = asuint(mad(asfloat(v15), asfloat(v37), asfloat(v20))); // 124c
        }
        s69 = s20 & 0x2u; // 1250
        scc = s69 != 0u; // 1250
        v37 = uint(int(asfloat(v24))); // 1264
        v38 = uint(int(asfloat(v30))); // 1268
        v14 = 0x0u; // 126c
        v18 = asuint(mul_leg(asfloat(v25), asfloat(v32))); // 1278
        v13 = 0x3fu & v37; // 127c
        v15 = 0x3fu & v38; // 1280
        m0 = (0.0f < asfloat(v39)); // 1284
        vcc = (0x0u == v23); // 128c
        v39 = asuint(mul_leg(asfloat(v25), asfloat(v33))); // 1290
        v34 = asuint(mul_leg(asfloat(v25), asfloat(v34))); // 1294
        s58 = buf(e_0_140).Load(b_0_140 + 1520u); // 129c
        v13 = asuint(tex_array(e_0_5e0).Load(int4(int3(v13, v15, v14), 0)).x); // 12a4
        s2 = s58 & 0x3fu; // 12b4
        scc = s2 != 0u; // 12b4
        v15 = asuint(float(s2 & 0xffu)); // 12b8
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s56 = t.x; s57 = t.y; } // 12bc
        s2 = buf(e_1_e0).Load(b_1_e0 + 452u); // 12c4
        scc = s2 != 0x0u; // 12d0
        m84 = scc; // 12d4
        scc = s56 != 0x0u; // 12d8
        m82 = scc; // 12dc
        m2 = (vcc && m0); // 12e0
        v13 = asuint(mad(0.618034f, asfloat(v15), asfloat(v13))); // 12e8
        v24 = asuint(fract(asfloat(v13))); // 12f0
        v13 = asuint(trunc(asfloat(v24))); // 12f4
        v13 = asuint((asfloat(v24) - asfloat(v13))); // 12f8
        v36 = asuint(sin_turns(asfloat(v13))); // 12fc
        v32 = asuint(cos_turns(asfloat(v13))); // 1300
        v13 = v14; // 1304
        cnd = m2; // 1308
        m2 = true; // 1308
        if (cnd)
        {
            v13 = buf(e_0_260).Load(at(b_0_260, v31 * 48u + 12u)); // 1324
            v13 = v13 >> (0x10u & 31u); // 1330
            v13 = buf(e_0_60).Load(at(b_0_60, v13 * 32u + 24u)); // 1334
            v14 = 0x300000u & v13; // 1340
            v13 = (v13 >> 20u) & 0x1u; // 1348
            vcc = (0x200000u == v14); // 1350
            v14 = vcc ? 0x1u : 0x0u; // 1358
        }
        m2 = (0x0u != v13); // 136c
        v30 = 0x0u; // 1374
        v13 = 0x3f800000u; // 1378
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 1380
        scc = s8 != 0x0u; // 138c
        g5t = !scc;
        g5f = scc;
    }
    if (g5t)
    {
        v26 = v30; // 25a4
        v15 = v13; // 25a8
        v14 = v13; // 25ac
        v38 = 0x0u; // 25b0
    }
    if (g5f)
    {
        v13 = asuint(mul_leg(asfloat(v7), asfloat(v26))); // 139c
        v15 = asuint((asfloat(s88) * 0.5f)); // 13a0
        v26 = asuint((asfloat(s88) * -0.5f)); // 13a8
        vcc = (0x6u != v29); // 13b0
        v30 = asuint(mad((-asfloat(s67)), asfloat(v24), 0.5f)); // 13b4
        v13 = asuint(mad(asfloat(v6), (-asfloat(v28)), (-asfloat(v13)))); // 13bc
        m14 = (0x0u != v14); // 13c4
        v13 = asuint(mad((-asfloat(v5)), asfloat(v27), asfloat(v13))); // 13cc
        v27 = asuint((min(abs(asfloat(v35)), asfloat(v15)) * 0.5f)); // 13d4
        v13 = asuint(mul_leg(asfloat(v13), asfloat(v35))); // 13dc
        v29 = vcc ? v27 : 0x0u; // 13e0
        vcc = m84; // 13e4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 13ec
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 13ec
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s60 = t.x; s61 = t.y; s62 = t.z; s63 = t.w; } // 13f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 13fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 13fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 1408
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 1408
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 1408
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 1408
        v15 = asuint(med3(asfloat(v13), asfloat(v26), asfloat(v15))); // 1410
        v29 = asuint(mad(1.5f, abs(asfloat(v15)), asfloat(v29))); // 1418
        v28 = s48; // 1424
        v33 = asuint((0.25f * asfloat(s63))); // 1428
        v14 = asuint(mad(asfloat(s48), (-asfloat(s62)), asfloat(v30))); // 1434
        v26 = asuint(mad(asfloat(s16), asfloat(v18), asfloat(s32))); // 1440
        v27 = asuint(mad(asfloat(s17), asfloat(v39), asfloat(s33))); // 1448
        v15 = asuint(mad(asfloat(s49), (-asfloat(s62)), asfloat(v30))); // 1450
        v35 = asuint(mad(asfloat(s50), (-asfloat(s62)), asfloat(v30))); // 1458
        v30 = asuint(mad(asfloat(s18), asfloat(v34), asfloat(s34))); // 1460
        v13 = asuint(max(abs(asfloat(v26)), abs(asfloat(v27)))); // 1468
        if (vcc)
        {
            v31 = asuint((-0.5f + asfloat(v30))); // 1474
            v31 = asuint((-0.4f + abs(asfloat(v31)))); // 1478
            v31 = asuint(max(0.0f, asfloat(v31))); // 1484
            v31 = asuint((5.0000005f * asfloat(v31))); // 1488
            v13 = asuint(max(asfloat(v31), asfloat(v13))); // 1490
        }
        v43 = 0x8u; // 1494
        m12 = true; // 1498
        if (asfloat(v13) < asfloat(v14))
        {
            v14 = 0xffffffffu; // 14ac
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 14b4
            scc = s8 != 0x3f800000u; // 14c0
            if (scc)
            {
                v14 = uint(asfloat(s68)); // 14c8
                v14 = v14 * v38; // 14d4
                v14 = v14 + v37; // 14dc
                v31 = v14 >> (0x5u & 31u); // 14e0
                v14 = 0x1u << (v14 & 31u); // 14e4
                v31 = buf(e_0_220).Load(at(b_0_220, v31 * 4u + 0u)); // 14f0
                v14 = v14 & v31; // 14fc
                vcc = (0x0u != v14); // 1500
                v14 = vcc ? 0xffffffffu : 0x0u; // 1504
            }
            vcc = (0xffffffffu == v14); // 150c
            v43 = vcc ? 0x9u : 0x8u; // 1510
        }
        v45 = asuint(mad(asfloat(s20), asfloat(v18), asfloat(s36))); // 151c
        v46 = asuint(mad(asfloat(s21), asfloat(v39), asfloat(s37))); // 1524
        v31 = asuint(mad(asfloat(s22), asfloat(v34), asfloat(s38))); // 152c
        vcc = m84; // 1534
        v14 = asuint(max(abs(asfloat(v45)), abs(asfloat(v46)))); // 1538
        if (vcc)
        {
            v44 = asuint((-0.5f + asfloat(v31))); // 1544
            v44 = asuint((-0.4f + abs(asfloat(v44)))); // 1548
            v44 = asuint(max(0.0f, asfloat(v44))); // 1554
            v44 = asuint((5.0000005f * asfloat(v44))); // 1558
            v14 = asuint(max(asfloat(v44), asfloat(v14))); // 1560
        }
        v48 = asuint(mad(asfloat(s25), asfloat(v39), asfloat(s41))); // 1564
        v47 = asuint(mad(asfloat(s24), asfloat(v18), asfloat(s40))); // 156c
        vcc = (asfloat(v14) < asfloat(v15)); // 1574
        v44 = 0x2u | v43; // 1578
        v15 = asuint(max(abs(asfloat(v47)), abs(asfloat(v48)))); // 157c
        v50 = vcc ? v44 : v43; // 1584
        v43 = asuint(mad(asfloat(s26), asfloat(v34), asfloat(s42))); // 1588
        vcc = m84; // 1590
        if (vcc)
        {
            v44 = asuint((-0.5f + asfloat(v43))); // 1598
            v44 = asuint((-0.4f + abs(asfloat(v44)))); // 159c
            v44 = asuint(max(0.0f, asfloat(v44))); // 15a8
            v44 = asuint((5.0000005f * asfloat(v44))); // 15ac
            v15 = asuint(max(asfloat(v44), asfloat(v15))); // 15b4
        }
        v44 = s46; // 15b8
        v49 = asuint(mad(asfloat(s29), asfloat(v39), asfloat(s45))); // 15bc
        v39 = asuint(mad(asfloat(s28), asfloat(v18), asfloat(s44))); // 15c4
        v51 = 0x4u | v50; // 15cc
        vcc = (asfloat(v15) < asfloat(v35)); // 15d0
        v44 = asuint(mad(asfloat(s30), asfloat(v34), asfloat(v44))); // 15d4
        v18 = asuint(max(abs(asfloat(v39)), abs(asfloat(v49)))); // 15d8
        v35 = vcc ? v51 : v50; // 15e0
        vcc = m84; // 15e4
        if (vcc)
        {
            v34 = asuint((-0.5f + asfloat(v44))); // 15ec
            v34 = asuint((-0.4f + abs(asfloat(v34)))); // 15f0
            v34 = asuint(max(0.0f, asfloat(v34))); // 15fc
            v34 = asuint((5.0000005f * asfloat(v34))); // 1600
            v18 = asuint(max(asfloat(v34), asfloat(v18))); // 1608
        }
        v50 = firstbitlow(v35); // 160c
        s43 = 0x0u; // 1628
        vcc = (0x1u == v50); // 162c
        m12 = (0x2u == v50); // 1630
        v34 = asuint(float(int(v50))); // 1638
        m10 = (0x3u == v50); // 163c
        s42 = 0x14500000u; // 1644
        v27 = vcc ? v46 : v27; // 164c
        v26 = vcc ? v45 : v26; // 1650
        v35 = asuint((0.5f + asfloat(v34))); // 1654
        s41 = 0xc00000u; // 1658
        s40 = 0x92u; // 1660
        v27 = m12 ? v48 : v27; // 1664
        v26 = m12 ? v47 : v26; // 166c
        v48 = asuint((-35.0f + asfloat(v25))); // 1674
        v34 = asuint((asfloat(v34) + asfloat(v34))); // 167c
        v52 = asuint((1.0f / asfloat(s60))); // 1680
        v27 = m10 ? v49 : v27; // 1684
        v26 = m10 ? v39 : v26; // 168c
        v48 = asuint(saturate((-0.05f * asfloat(v48)))); // 1694
        v30 = vcc ? v31 : v30; // 16a0
        v27 = asuint((asfloat(v35) + asfloat(v27))); // 16a4
        v26 = asuint((0.5f + asfloat(v26))); // 16a8
        v35 = 0x9u + v50; // 16ac
        v34 = asuint(mad(asfloat(v34), asfloat(v48), 1.0f)); // 16b0
        v30 = m12 ? v43 : v30; // 16b8
        v27 = asuint((0.25f * asfloat(v27))); // 16c0
        v35 = buf(e_1_e0).Load(at(b_1_e0, v35 * 16u + 8u)); // 16cc
        v31 = asuint((1.0f / asfloat(v34))); // 16d4
        v30 = m10 ? v44 : v30; // 16d8
        { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v26), asfloat(v27)), 0.0f); v45 = asuint(t.x); v46 = asuint(t.y); v47 = asuint(t.z); } // 16e0
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 16f8
        v44 = asuint(mul_leg(asfloat(v31), asfloat(v29))); // 1700
        s32 = buf(e_1_120).Load(b_1_120 + 292u); // 1708
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1710
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1710
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1718
        v39 = asuint(mul_leg(asfloat(s17), asfloat(v7))); // 1720
        v39 = asuint(mad(asfloat(s16), asfloat(v6), asfloat(v39))); // 1724
        v39 = asuint(mad(asfloat(s18), asfloat(v5), asfloat(v39))); // 1728
        v49 = s25; // 1730
        v51 = s21; // 1734
        v49 = vcc ? v49 : s24; // 1738
        v48 = vcc ? v51 : s20; // 173c
        v51 = s29; // 1740
        v34 = vcc ? v51 : s28; // 1744
        v43 = m12 ? s30 : v34; // 1748
        v31 = m10 ? s31 : v43; // 1750
        v43 = v24; // 1758
        v30 = asuint(mad((-asfloat(v44)), asfloat(v35), asfloat(v30))); // 1760
        m8 = (1.0f == asfloat(v46)); // 176c
        m16 = (1.0f == asfloat(v45)); // 1774
        v45 = m12 ? s26 : v49; // 177c
        v46 = m12 ? s22 : v48; // 1784
        v48 = asuint(saturate((asfloat(v39) + 1.0f))); // 178c
        m18 = (1.0f == asfloat(v47)); // 1794
        m8 = (m16 && m8); // 179c
        v45 = m10 ? s27 : v45; // 17a0
        v34 = m10 ? s23 : v46; // 17a8
        v46 = asuint(mul_leg(asfloat(v48), asfloat(v52))); // 17b0
        m8 = (m18 && m8); // 17b4
        m16 = m8; // 17b8
        m8 = (0.0f < asfloat(v39)); // 17bc
        m16 = !m16; // 17c4
        v45 = asuint(mad(asfloat(v46), asfloat(v45), asfloat(v34))); // 17c8
    }
    // 17d0: whether some lane of the console wave has the bit
    if (g5f && m16) wave_words[0u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g5f) scc = wave_words[0u + own * WORDS] != 0u;
    if (g5f)
    {
        s18 = scc ? 0x0u : 0x1u; // 17d4
        m16 = (0x0u == v50); // 17d8
        scc = s32 != 0x0u; // 17e0
        v29 = v34; // 17e4
        v31 = asuint(min(asfloat(v45), asfloat(v31))); // 17e8
        m42 = (s18 != 0x0u); // 17ec
        m40 = scc; // 17f4
        m14 = (m14 && m8); // 17f8
        m14 = (m16 && m14); // 17fc
        cnd = m14; // 1800
        m14 = true; // 1800
        if (cnd)
        {
            v29 = asuint((1.0f - abs(asfloat(v39)))); // 1804
            v29 = asuint(mad(7.0f, asfloat(v29), 2.0f)); // 180c
            v43 = asuint((asfloat(v29) + asfloat(v24))); // 1818
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v34))); // 181c
        }
        v29 = asuint((asfloat(v30) - asfloat(v29))); // 1834
        v30 = asuint((1.0f - asfloat(v20))); // 1838
        v29 = asuint(mad((-asfloat(v31)), asfloat(v43), asfloat(v29))); // 183c
        v30 = asuint(saturate((1.3333334f * asfloat(v30)))); // 1844
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1854
        s44 = buf(e_0_860).Load(b_0_860 + 1852u); // 185c
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1864
        v31 = asuint((asfloat(v42) - asfloat(s18))); // 1870
        s18 = s44 & 0x3u; // 1874
        scc = s18 != 0u; // 1874
        scc = s18 != 0x0u; // 1878
        m14 = (asfloat(s31) > asfloat(v31)); // 187c
        m18 = scc; // 1884
        m14 = (m14 && m18); // 1888
        cnd = m14; // 188c
        m14 = true; // 188c
        if (cnd)
        {
            v42 = s30; // 189c
            v44 = s29; // 18a0
            v46 = s28; // 18a4
            s18 = s44 & 0x8u; // 18a8
            scc = s18 != 0u; // 18a8
            scc = s18 != 0x0u; // 18ac
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 18b4
            v39 = s34; // 18c0
            v43 = s33; // 18c4
            v45 = s32; // 18c8
            if (scc)
            {
                v43 = asuint((asfloat(v40) - asfloat(s16))); // 18d0
                v44 = asuint((asfloat(v41) - asfloat(s17))); // 18d4
                s92 = 0x92u; // 18e0
                s93 = 0xc00000u; // 18e4
                s94 = 0x14500000u; // 18ec
                s95 = 0x0u; // 18f4
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 18fc
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 18fc
                v41 = asuint((asfloat(s22) * 0.5f)); // 1908
                v42 = asuint((asfloat(s23) * 0.5f)); // 1910
                v45 = asuint(mad(-0.5f, asfloat(s22), asfloat(v43))); // 1918
                v46 = asuint(mad(-0.5f, asfloat(s23), asfloat(v44))); // 1920
                v39 = asuint((1.0f / asfloat(s22))); // 1928
                v45 = asuint((asfloat(v45) - asfloat(s20))); // 192c
                v46 = asuint((asfloat(v46) - asfloat(s21))); // 1930
                v41 = asuint((1.0f / asfloat(v41))); // 1934
                v42 = asuint((1.0f / asfloat(v42))); // 1938
                v41 = asuint(saturate(mul_leg(abs(asfloat(v45)), asfloat(v41)))); // 193c
                v40 = asuint((1.0f / asfloat(s23))); // 1944
                v42 = asuint(saturate(mul_leg(abs(asfloat(v46)), asfloat(v42)))); // 1948
                v45 = asuint((1.0f / asfloat(s18))); // 1950
                v47 = asuint(max(asfloat(v41), asfloat(v42))); // 1954
                v41 = asuint((asfloat(v43) - asfloat(s20))); // 1958
                v42 = asuint((asfloat(v44) - asfloat(s21))); // 195c
                v43 = asuint((asfloat(v43) - asfloat(s16))); // 1968
                v46 = asuint((1.0f / asfloat(s19))); // 196c
                v48 = asuint(mul_leg(asfloat(v41), asfloat(v39))); // 1970
                v49 = asuint(mad((-asfloat(v42)), asfloat(v40), 1.0f)); // 1974
                v44 = asuint((asfloat(v44) - asfloat(s17))); // 197c
                v50 = asuint(mul_leg(asfloat(v43), asfloat(v45))); // 1980
                v47 = asuint((-0.8f + asfloat(v47))); // 1984
                v51 = asuint(mad((-asfloat(v44)), asfloat(v46), 1.0f)); // 198c
                v47 = asuint(saturate((5.0000005f * asfloat(v47)))); // 1994
                v52 = asuint(mad(-2.0f, asfloat(v47), 3.0f)); // 19a0
                v47 = asuint((asfloat(v47) * asfloat(v47))); // 19a8
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v48), asfloat(v49)), 0.0f); v39 = asuint(t.x); v40 = asuint(t.y); v41 = asuint(t.z); v42 = asuint(t.w); } // 19b0
                v47 = asuint(mul_leg(asfloat(v47), asfloat(v52))); // 19c8
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v51)), 0.0f); v43 = asuint(t.x); v44 = asuint(t.y); v45 = asuint(t.z); v46 = asuint(t.w); } // 19d0
                v43 = asuint((asfloat(v43) - asfloat(v39))); // 19ec
                v44 = asuint((asfloat(v44) - asfloat(v40))); // 19f0
                v45 = asuint((asfloat(v45) - asfloat(v41))); // 19f4
                v46 = asuint((asfloat(v46) - asfloat(v42))); // 19f8
                v52 = asuint(mad(asfloat(v47), asfloat(v43), asfloat(v39))); // 19fc
                v53 = asuint(mad(asfloat(v47), asfloat(v44), asfloat(v40))); // 1a04
                v54 = asuint(mad(asfloat(v47), asfloat(v45), asfloat(v41))); // 1a0c
                v55 = asuint(mad(asfloat(v47), asfloat(v46), asfloat(v42))); // 1a14
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v48), asfloat(v49)), 0.0f); v39 = asuint(t.x); v40 = asuint(t.y); v41 = asuint(t.z); v42 = asuint(t.w); } // 1a20
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v51)), 0.0f); v43 = asuint(t.x); v44 = asuint(t.y); v45 = asuint(t.z); v46 = asuint(t.w); } // 1a3c
                v44 = asuint((asfloat(v44) - asfloat(v40))); // 1a4c
                v45 = asuint((asfloat(v45) - asfloat(v41))); // 1a50
                v46 = asuint((asfloat(v46) - asfloat(v42))); // 1a54
                v43 = asuint((asfloat(v43) - asfloat(v39))); // 1a58
                v40 = asuint(mad(asfloat(v47), asfloat(v44), asfloat(v40))); // 1a5c
                v41 = asuint(mad(asfloat(v47), asfloat(v45), asfloat(v41))); // 1a60
                v42 = asuint(mad(asfloat(v47), asfloat(v46), asfloat(v42))); // 1a64
                v48 = asuint(mad(asfloat(v47), asfloat(v43), asfloat(v39))); // 1a68
                v45 = asuint(mul_leg(asfloat(v52), asfloat(v55))); // 1a70
                v43 = asuint(mul_leg(asfloat(v53), asfloat(v55))); // 1a74
                v39 = asuint(mul_leg(asfloat(v54), asfloat(v55))); // 1a78
                v44 = asuint(mul_leg(asfloat(v40), asfloat(v42))); // 1a7c
                v46 = asuint(mul_leg(asfloat(v48), asfloat(v42))); // 1a80
                v42 = asuint(mul_leg(asfloat(v41), asfloat(v42))); // 1a84
            }
            s16 = s44 & 0x28u; // 1a88
            scc = s16 != 0u; // 1a88
            scc = s16 == 0x28u; // 1a8c
            if (scc)
            {
                v45 = asuint(mul_leg(asfloat(s32), asfloat(v45))); // 1a94
                v43 = asuint(mul_leg(asfloat(s33), asfloat(v43))); // 1a98
                v39 = asuint(mul_leg(asfloat(s34), asfloat(v39))); // 1a9c
                v46 = asuint(mul_leg(asfloat(s28), asfloat(v46))); // 1aa0
                v44 = asuint(mul_leg(asfloat(s29), asfloat(v44))); // 1aa4
                v42 = asuint(mul_leg(asfloat(s30), asfloat(v42))); // 1aa8
            }
            s16 = s44 & 0x10u; // 1aac
            scc = s16 != 0u; // 1aac
            scc = s16 != 0x0u; // 1ab0
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1ac4
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1ac4
                v40 = asuint((asfloat(s16) - asfloat(v45))); // 1ad0
                v41 = asuint((asfloat(s17) - asfloat(v43))); // 1ad4
                v47 = asuint((asfloat(s18) - asfloat(v39))); // 1ad8
                v48 = asuint((asfloat(s20) - asfloat(v46))); // 1adc
                v49 = asuint((asfloat(s21) - asfloat(v44))); // 1ae0
                v50 = asuint((asfloat(s22) - asfloat(v42))); // 1ae4
                v45 = asuint(mad(asfloat(s19), asfloat(v40), asfloat(v45))); // 1ae8
                v43 = asuint(mad(asfloat(s19), asfloat(v41), asfloat(v43))); // 1aec
                v39 = asuint(mad(asfloat(s19), asfloat(v47), asfloat(v39))); // 1af0
                v46 = asuint(mad(asfloat(s19), asfloat(v48), asfloat(v46))); // 1af4
                v44 = asuint(mad(asfloat(s19), asfloat(v49), asfloat(v44))); // 1af8
                v42 = asuint(mad(asfloat(s19), asfloat(v50), asfloat(v42))); // 1afc
            }
            v40 = asuint(max(0.0001f, (-asfloat(s66)))); // 1b08
            v41 = asuint(max(asfloat(v46), asfloat(v45))); // 1b14
            v43 = asuint(max(asfloat(v44), asfloat(v43))); // 1b18
            v39 = asuint(max(asfloat(v42), asfloat(v39))); // 1b1c
            v31 = asuint((asfloat(s31) - asfloat(v31))); // 1b20
            v40 = asuint((1.0f / asfloat(v40))); // 1b24
            v41 = asuint((asfloat(v43) + asfloat(v41))); // 1b28
            v39 = asuint((asfloat(v41) + asfloat(v39))); // 1b2c
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v40))); // 1b30
            v39 = asuint((-1.442695f * asfloat(v39))); // 1b34
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 1b40
            v31 = asuint(max(0.0f, asfloat(v31))); // 1b48
            v31 = asuint(mul_leg(asfloat(v39), asfloat(v31))); // 1b4c
            v31 = asuint(mul_leg(asfloat(s16), asfloat(v31))); // 1b54
            v31 = asuint(exp2(asfloat(v31))); // 1b58
            v31 = asuint((1.0f - asfloat(v31))); // 1b5c
            v30 = asuint(max(asfloat(v30), asfloat(v31))); // 1b60
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1b70
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1b70
        v30 = asuint(saturate(asfloat(v30))); // 1b78
        v40 = 0x8u & v8; // 1b80
        v39 = 0x3f800000u; // 1b84
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1b8c
        v28 = vcc ? s21 : v28; // 1b94
        v31 = asuint(mad(asfloat(s17), asfloat(v30), asfloat(s16))); // 1b9c
        m20 = true; // 1ba4
        v28 = m12 ? s22 : v28; // 1ba8
        v30 = m10 ? s23 : v28; // 1bb0
        v28 = s24; // 1bbc
        v28 = vcc ? s25 : v28; // 1bc0
        v28 = m12 ? s26 : v28; // 1bc8
        v28 = m10 ? s27 : v28; // 1bd0
        v31 = asuint(mul_leg(asfloat(v31), asfloat(v28))); // 1bd8
        if (0x0u == v40)
        {
            v39 = asuint(tex(e_0_760).Load(int3(int2(v37, v38), 0)).x); // 1bf4
        }
        v28 = 0x0u; // 1c04
        m20 = true; // 1c08
        if (0.0f < asfloat(v39))
        {
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1c18
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1c18
            v28 = asuint((asfloat(s14) + -1.0f)); // 1c24
            v28 = asuint(mad(asfloat(v28), asfloat(v39), 1.0f)); // 1c2c
            v30 = asuint(mul_leg(asfloat(v28), asfloat(v30))); // 1c34
            v28 = v39; // 1c38
        }
        vcc = m42; // 1c40
        if (!vcc)
        {
            v38 = asuint((asfloat(v36) + asfloat(v36))); // 25c0
            v35 = asuint((0.25f * asfloat(v36))); // 25c4
            v37 = asuint((0.5f * asfloat(v32))); // 25cc
            v41 = asuint(mad(asfloat(s62), (-asfloat(v32)), asfloat(v26))); // 25d0
            s23 = 0x0u; // 25d8
            v38 = asuint(mad(asfloat(s62), asfloat(v38), asfloat(v26))); // 25dc
            v40 = asuint(mad(asfloat(s63), asfloat(v35), asfloat(v27))); // 25e4
            v39 = asuint(mad(asfloat(s63), asfloat(v37), asfloat(v27))); // 25ec
            v35 = asuint((-0.125f * asfloat(v32))); // 25f4
            v37 = asuint((0.5f * asfloat(v36))); // 25fc
            s22 = 0x18500000u; // 2600
            s21 = 0xc00000u; // 2608
            s20 = 0x3092u; // 2610
            v43 = asuint(mad(asfloat(s63), asfloat(v35), asfloat(v27))); // 2614
            v42 = asuint(mad(asfloat(s62), asfloat(v37), asfloat(v26))); // 261c
            v46 = 0x3f800000u; // 2624
            m10 = !m8; // 2628
            v35 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v41), asfloat(v40)), asfloat(v29))); // 2630
            v37 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v38), asfloat(v39)), asfloat(v29))); // 263c
            v44 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v42), asfloat(v43)), asfloat(v29))); // 2648
            v45 = v46; // 2654
            v47 = v46; // 2658
            v35 = asuint((asfloat(v37) + asfloat(v35))); // 2660
            v37 = 0x0u; // 2664
            v44 = asuint((asfloat(v35) + asfloat(v44))); // 266c
            v35 = asuint((0.33333334f * asfloat(v44))); // 2670
            vcc = (0.0001f <= asfloat(v35)); // 2678
            m10 = (m10 || vcc); // 2680
            m46 = true; // 2684
            if (m10)
            {
                v45 = asuint(mul_leg(asfloat(v30), asfloat(v36))); // 268c
                v37 = asuint(mul_leg(asfloat(v30), asfloat(v32))); // 2690
                v46 = asuint((mad(asfloat(v28), 0.5f, 0.5f) * 2.0f)); // 2694
                v32 = asuint(mul_leg(asfloat(s62), asfloat(v45))); // 26ac
                v36 = asuint(mul_leg(asfloat(v37), asfloat(v33))); // 26b0
                v37 = asuint(mul_leg(asfloat(s62), asfloat(v37))); // 26b4
                v33 = asuint(mul_leg(asfloat(v45), asfloat(v33))); // 26b8
                v46 = asuint(mul_leg(asfloat(v30), asfloat(v46))); // 26bc
                v45 = asuint((0.9659258f * asfloat(v32))); // 26c0
                v47 = asuint((0.9659258f * asfloat(v36))); // 26c8
                v48 = v26; // 26d0
                v49 = v27; // 26d4
                v34 = asuint(mul_leg(asfloat(v46), asfloat(v34))); // 26d8
                v45 = asuint(mad(0.25881907f, asfloat(v37), (-asfloat(v45)))); // 26dc
                v47 = asuint(mad(0.25881907f, asfloat(v33), asfloat(v47))); // 26e8
                v46 = asuint((0.70710665f * asfloat(v37))); // 26f0
                v51 = asuint((0.25881916f * asfloat(v32))); // 26f8
                s60 = 0x92u; // 2700
                v48 = asuint(mad(0.044194173f, asfloat(v45), asfloat(v48))); // 2704
                v49 = asuint(mad(0.044194173f, asfloat(v47), asfloat(v49))); // 270c
                v45 = asuint(mad(0.7071069f, asfloat(v32), (-asfloat(v46)))); // 2714
                v46 = asuint((0.70710665f * asfloat(v33))); // 2720
                v47 = v26; // 2728
                s61 = 0xc00000u; // 272c
                s62 = 0x14000000u; // 2734
                s63 = 0x0u; // 2738
                v46 = asuint(mad(-0.7071069f, asfloat(v36), (-asfloat(v46)))); // 273c
                v50 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v49)), 0.0f).x); // 274c
                v48 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v49)), 0.0f).x); // 2758
                v47 = asuint(mad(0.095090725f, asfloat(v45), asfloat(v47))); // 2764
                v45 = v27; // 276c
                v49 = asuint(mad(0.9659258f, asfloat(v37), (-asfloat(v51)))); // 2770
                v51 = asuint((0.25881916f * asfloat(v36))); // 277c
                v52 = v26; // 2784
                v53 = v27; // 2788
                v45 = asuint(mad(0.095090725f, asfloat(v46), asfloat(v45))); // 278c
                v46 = v27; // 2794
                v51 = asuint(mad(0.9659258f, asfloat(v33), asfloat(v51))); // 2798
                v52 = asuint(mad(0.157518f, asfloat(v49), asfloat(v52))); // 27a0
                v49 = asuint((0.9659257f * asfloat(v37))); // 27a8
                v54 = v26; // 27b0
                v55 = v27; // 27b4
                v46 = asuint(mad(0.157518f, asfloat(v51), asfloat(v46))); // 27b8
                v51 = v26; // 27c0
                v49 = asuint(mad(-0.25881943f, asfloat(v32), (-asfloat(v49)))); // 27c4
                v56 = v26; // 27d0
                v57 = v27; // 27d4
                v58 = v26; // 27d8
                v59 = v27; // 27dc
                v51 = asuint(mad(0.22963966f, asfloat(v49), asfloat(v51))); // 27e0
                v49 = asuint((0.9659257f * asfloat(v33))); // 27e8
                v60 = v26; // 27f0
                v61 = v27; // 27f4
                v62 = v26; // 27f8
                v63 = v27; // 27fc
                v49 = asuint(mad(0.25881943f, asfloat(v36), (-asfloat(v49)))); // 2800
                v64 = v26; // 280c
                v65 = v27; // 2810
                v66 = v26; // 2814
                v67 = v27; // 2818
                v53 = asuint(mad(0.22963966f, asfloat(v49), asfloat(v53))); // 281c
                v49 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v45)), 0.0f).x); // 2824
                v45 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v45)), 0.0f).x); // 2830
                v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v46)), 0.0f).x); // 283c
                v46 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v46)), 0.0f).x); // 2848
                v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v53)), 0.0f).x); // 2854
                v51 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v53)), 0.0f).x); // 2860
                v53 = asuint((0.70710677f * asfloat(v32))); // 286c
                v68 = v26; // 2874
                v69 = v29; // 2878
                v70 = v29; // 287c
                v71 = v29; // 2880
                v53 = asuint(mad(0.7071068f, asfloat(v37), asfloat(v53))); // 2884
                v72 = v29; // 288c
                v73 = v29; // 2890
                v74 = v29; // 2894
                v75 = v29; // 2898
                v54 = asuint(mad(0.31029314f, asfloat(v53), asfloat(v54))); // 289c
                v53 = asuint((0.70710677f * asfloat(v36))); // 28a4
                v76 = v29; // 28ac
                v77 = v29; // 28b0
                v78 = v29; // 28b4
                v79 = v29; // 28b8
                v53 = asuint(mad(0.7071068f, asfloat(v33), (-asfloat(v53)))); // 28bc
                v69 = asuint(mad(-0.095090725f, asfloat(v34), asfloat(v69))); // 28c8
                v70 = asuint(mad(-0.157518f, asfloat(v34), asfloat(v70))); // 28d0
                v71 = asuint(mad(-0.22963966f, asfloat(v34), asfloat(v71))); // 28d8
                v72 = asuint(mad(-0.31029314f, asfloat(v34), asfloat(v72))); // 28e0
                v55 = asuint(mad(0.31029314f, asfloat(v53), asfloat(v55))); // 28e8
                v53 = asuint((0.2588195f * asfloat(v37))); // 28f0
                v73 = asuint(mad(-0.3986559f, asfloat(v34), asfloat(v73))); // 28f8
                v74 = asuint(mad(-0.49410588f, asfloat(v34), asfloat(v74))); // 2900
                v75 = asuint(mad(-0.5961513f, asfloat(v34), asfloat(v75))); // 2908
                v76 = asuint(mad(-0.7043906f, asfloat(v34), asfloat(v76))); // 2910
                v53 = asuint(mad(-0.9659257f, asfloat(v32), (-asfloat(v53)))); // 2918
                v77 = asuint(mad(-0.8184876f, asfloat(v34), asfloat(v77))); // 2924
                v78 = asuint(mad(-0.9381556f, asfloat(v34), asfloat(v78))); // 292c
                v79 = asuint(mad(-1.0631465f, asfloat(v34), asfloat(v79))); // 2934
                v80 = v27; // 293c
                v56 = asuint(mad(0.3986559f, asfloat(v53), asfloat(v56))); // 2940
                v53 = asuint((0.2588195f * asfloat(v33))); // 2948
                v44 = asuint((0.00032552084f * asfloat(v44))); // 2950
                v53 = asuint(mad(0.9659257f, asfloat(v36), (-asfloat(v53)))); // 2958
                v44 = m8 ? 0x3a800000u : v44; // 2964
                v57 = asuint(mad(0.3986559f, asfloat(v53), asfloat(v57))); // 2970
                v53 = asuint((0.25881726f * asfloat(v37))); // 2978
                v53 = asuint(mad(0.9659263f, asfloat(v32), (-asfloat(v53)))); // 2980
                v58 = asuint(mad(0.49410588f, asfloat(v53), asfloat(v58))); // 298c
                v53 = asuint((0.25881726f * asfloat(v33))); // 2994
                v53 = asuint(mad(-0.9659263f, asfloat(v36), (-asfloat(v53)))); // 299c
                v59 = asuint(mad(0.49410588f, asfloat(v53), asfloat(v59))); // 29a8
                v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // 29b0
                v54 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // 29bc
                v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 29c8
                v56 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 29d4
                v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 29e0
                v58 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 29ec
                v59 = asuint((0.70710707f * asfloat(v32))); // 29f8
                v59 = asuint(mad(0.70710653f, asfloat(v37), (-asfloat(v59)))); // 2a00
                v60 = asuint(mad(0.5961513f, asfloat(v59), asfloat(v60))); // 2a0c
                v59 = asuint((0.70710707f * asfloat(v36))); // 2a14
                v59 = asuint(mad(0.70710653f, asfloat(v33), asfloat(v59))); // 2a1c
                v61 = asuint(mad(0.5961513f, asfloat(v59), asfloat(v61))); // 2a24
                v59 = asuint((0.96592563f * asfloat(v37))); // 2a2c
                v59 = asuint(mad(0.25881982f, asfloat(v32), (-asfloat(v59)))); // 2a34
                v62 = asuint(mad(0.7043906f, asfloat(v59), asfloat(v62))); // 2a40
                v59 = asuint((0.96592563f * asfloat(v33))); // 2a48
                v59 = asuint(mad(-0.25881982f, asfloat(v36), (-asfloat(v59)))); // 2a50
                v63 = asuint(mad(0.7043906f, asfloat(v59), asfloat(v63))); // 2a5c
                v59 = asuint((0.258816f * asfloat(v32))); // 2a64
                v59 = asuint(mad(0.96592665f, asfloat(v37), asfloat(v59))); // 2a6c
                v64 = asuint(mad(0.8184876f, asfloat(v59), asfloat(v64))); // 2a74
                v59 = asuint((0.258816f * asfloat(v36))); // 2a7c
                v59 = asuint(mad(0.96592665f, asfloat(v33), (-asfloat(v59)))); // 2a84
                v65 = asuint(mad(0.8184876f, asfloat(v59), asfloat(v65))); // 2a90
                v59 = asuint((0.70710796f * asfloat(v37))); // 2a98
                v59 = asuint(mad(-0.70710564f, asfloat(v32), (-asfloat(v59)))); // 2aa0
                v66 = asuint(mad(0.9381556f, asfloat(v59), asfloat(v66))); // 2aac
                v59 = asuint((0.70710796f * asfloat(v33))); // 2ab4
                v59 = asuint(mad(0.70710564f, asfloat(v36), (-asfloat(v59)))); // 2abc
                v67 = asuint(mad(0.9381556f, asfloat(v59), asfloat(v67))); // 2ac8
                v59 = asuint((0.96592575f * asfloat(v32))); // 2ad0
                v59 = asuint(mad(0.25881922f, asfloat(v37), asfloat(v59))); // 2ad8
                v68 = asuint(mad(1.0631465f, asfloat(v59), asfloat(v68))); // 2ae0
                v59 = v29; // 2ae8
                v59 = asuint(mad(-0.044194173f, asfloat(v34), asfloat(v59))); // 2aec
                v34 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 2af4
                v60 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 2b00
                v61 = asuint((0.96592575f * asfloat(v36))); // 2b0c
                v61 = asuint(mad(0.25881922f, asfloat(v33), (-asfloat(v61)))); // 2b14
                v80 = asuint(mad(1.0631465f, asfloat(v61), asfloat(v80))); // 2b20
                v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 2b28
                v62 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 2b34
                v63 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // 2b40
                v64 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // 2b4c
                v65 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // 2b58
                v66 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // 2b64
                v67 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v80)), 0.0f).x); // 2b70
                v68 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v80)), 0.0f).x); // 2b7c
                m30 = (asfloat(v59) > asfloat(v50)); // 2b8c
                m18 = (asfloat(v59) > asfloat(v48)); // 2b98
                v59 = m30 ? 0x3f74afb1u : 0x0u; // 2ba0
                v50 = asuint(mul_leg(asfloat(v59), asfloat(v50))); // 2bac
                m28 = (asfloat(v69) > asfloat(v49)); // 2bb4
                m16 = (asfloat(v69) > asfloat(v45)); // 2bc0
                m26 = (asfloat(v70) > asfloat(v47)); // 2bcc
                m14 = (asfloat(v70) > asfloat(v46)); // 2bd8
                m24 = (asfloat(v71) > asfloat(v52)); // 2be4
                v69 = m28 ? 0x3f67a822u : 0x0u; // 2bec
                m12 = (asfloat(v71) > asfloat(v51)); // 2bfc
                v50 = asuint(mad(asfloat(v69), asfloat(v49), asfloat(v50))); // 2c04
                v49 = asuint((asfloat(v69) + asfloat(v59))); // 2c08
                v59 = m18 ? 0x3f74afb1u : 0x0u; // 2c0c
                v69 = m16 ? 0x3f67a822u : 0x0u; // 2c18
                v48 = asuint(mul_leg(asfloat(v59), asfloat(v48))); // 2c24
                v48 = asuint(mad(asfloat(v69), asfloat(v45), asfloat(v48))); // 2c28
                v45 = asuint((asfloat(v69) + asfloat(v59))); // 2c2c
                v59 = m26 ? 0x3f57ace6u : 0x0u; // 2c30
                v50 = asuint(mad(asfloat(v59), asfloat(v47), asfloat(v50))); // 2c3c
                v47 = asuint((asfloat(v49) + asfloat(v59))); // 2c40
                v49 = m14 ? 0x3f57ace6u : 0x0u; // 2c44
                v48 = asuint(mad(asfloat(v49), asfloat(v46), asfloat(v48))); // 2c50
                v45 = asuint((asfloat(v45) + asfloat(v49))); // 2c54
                v49 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f).x); // 2c58
                v46 = m24 ? 0x3f453656u : 0x0u; // 2c64
                v50 = asuint(mad(asfloat(v46), asfloat(v52), asfloat(v50))); // 2c70
                v46 = asuint((asfloat(v47) + asfloat(v46))); // 2c74
                v47 = m12 ? 0x3f453656u : 0x0u; // 2c78
                v48 = asuint(mad(asfloat(v47), asfloat(v51), asfloat(v48))); // 2c84
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 2c88
                m22 = (asfloat(v72) > asfloat(v53)); // 2c90
                m10 = (asfloat(v72) > asfloat(v54)); // 2c9c
                m20 = (asfloat(v73) > asfloat(v55)); // 2ca8
                vcc = (asfloat(v73) > asfloat(v56)); // 2cb4
                m36 = (asfloat(v74) > asfloat(v57)); // 2cbc
                v47 = m22 ? 0x3f3090a1u : 0x0u; // 2cc4
                m32 = (asfloat(v74) > asfloat(v58)); // 2cd4
                v50 = asuint(mad(asfloat(v47), asfloat(v53), asfloat(v50))); // 2cdc
                v46 = asuint((asfloat(v46) + asfloat(v47))); // 2ce0
                v47 = m10 ? 0x3f3090a1u : 0x0u; // 2ce4
                v48 = asuint(mad(asfloat(v47), asfloat(v54), asfloat(v48))); // 2cf0
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 2cf4
                v47 = m20 ? 0x3f19f1b0u : 0x0u; // 2cf8
                v50 = asuint(mad(asfloat(v47), asfloat(v55), asfloat(v50))); // 2d04
                v46 = asuint((asfloat(v46) + asfloat(v47))); // 2d08
                v47 = vcc ? 0x3f19f1b0u : 0x0u; // 2d0c
                v48 = asuint(mad(asfloat(v47), asfloat(v56), asfloat(v48))); // 2d18
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 2d1c
                v47 = m36 ? 0x3f018247u : 0x0u; // 2d20
                v50 = asuint(mad(asfloat(v47), asfloat(v57), asfloat(v50))); // 2d2c
                v46 = asuint((asfloat(v46) + asfloat(v47))); // 2d30
                v47 = m32 ? 0x3f018247u : 0x0u; // 2d34
                v48 = asuint(mad(asfloat(v47), asfloat(v58), asfloat(v48))); // 2d40
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 2d44
                m32 = (asfloat(v75) > asfloat(v34)); // 2d4c
                m34 = (asfloat(v75) > asfloat(v60)); // 2d58
                v47 = m32 ? 0x3ecec542u : 0x0u; // 2d60
                v50 = asuint(mad(asfloat(v47), asfloat(v34), asfloat(v50))); // 2d6c
                v34 = asuint((asfloat(v46) + asfloat(v47))); // 2d70
                v46 = m34 ? 0x3ecec542u : 0x0u; // 2d74
                m42 = (asfloat(v76) > asfloat(v61)); // 2d84
                m44 = (asfloat(v76) > asfloat(v62)); // 2d90
                m34 = (asfloat(v77) > asfloat(v63)); // 2d9c
                v48 = asuint(mad(asfloat(v46), asfloat(v60), asfloat(v48))); // 2da4
                v45 = asuint((asfloat(v45) + asfloat(v46))); // 2da8
                v46 = m42 ? 0x3e975a1eu : 0x0u; // 2dac
                m38 = (asfloat(v78) > asfloat(v65)); // 2dbc
                m40 = (asfloat(v79) > asfloat(v67)); // 2dc8
                v50 = asuint(mad(asfloat(v46), asfloat(v61), asfloat(v50))); // 2dd0
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 2dd4
                v46 = m34 ? 0x3e39de64u : 0x0u; // 2dd8
                v50 = asuint(mad(asfloat(v46), asfloat(v63), asfloat(v50))); // 2de4
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 2de8
                v46 = m38 ? 0x3d7d5090u : 0x0u; // 2dec
                v50 = asuint(mad(asfloat(v46), asfloat(v65), asfloat(v50))); // 2df8
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 2dfc
                v46 = m40 ? 0xbd8152f0u : 0x0u; // 2e00
                v50 = asuint(mad(asfloat(v46), asfloat(v67), asfloat(v50))); // 2e0c
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 2e10
                v46 = m44 ? 0x3e975a1eu : 0x0u; // 2e14
                m44 = (asfloat(v77) > asfloat(v64)); // 2e20
                v48 = asuint(mad(asfloat(v46), asfloat(v62), asfloat(v48))); // 2e28
                v45 = asuint((asfloat(v45) + asfloat(v46))); // 2e2c
                v46 = asuint(max(0.00001f, asfloat(v34))); // 2e30
                v47 = m44 ? 0x3e39de64u : 0x0u; // 2e38
                m44 = lg(0.0f, asfloat(v34)); // 2e44
                v34 = asuint((1.0f / asfloat(v30))); // 2e4c
                v48 = asuint(mad(asfloat(v47), asfloat(v64), asfloat(v48))); // 2e50
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 2e54
                v46 = asuint((1.0f / asfloat(v46))); // 2e58
                v46 = asuint(mad(asfloat(v50), (-asfloat(v46)), asfloat(v29))); // 2e5c
                v46 = asuint(mul_leg(asfloat(v46), asfloat(v31))); // 2e64
                v46 = m44 ? v46 : 0x0u; // 2e68
                m44 = (asfloat(v78) > asfloat(v66)); // 2e70
                v34 = asuint(saturate(mul_leg(asfloat(v46), asfloat(v34)))); // 2e78
                v46 = m44 ? 0x3d7d5090u : 0x0u; // 2e80
                v34 = asuint(max(0.03125f, asfloat(v34))); // 2e8c
                v48 = asuint(mad(asfloat(v46), asfloat(v66), asfloat(v48))); // 2e94
                v45 = asuint((asfloat(v45) + asfloat(v46))); // 2e98
                v47 = asuint((asfloat(v34) * asfloat(v34))); // 2e9c
                v50 = asuint(min(0.0019531249f, asfloat(v47))); // 2ea0
                v46 = asuint(min(0.35539636f, asfloat(v47))); // 2ea8
                v50 = asuint(saturate((-0.0009765625f + asfloat(v50)))); // 2eb0
                v46 = asuint(saturate((-0.24414061f + asfloat(v46)))); // 2ebc
                v50 = m30 ? 0x0u : v50; // 2ec8
                v46 = m32 ? 0x0u : v46; // 2ed0
                m32 = true; // 2ed8
                v44 = asuint((asfloat(v50) + asfloat(v44))); // 2edc
                v50 = asuint(min(0.009042246f, asfloat(v47))); // 2ee0
                v50 = asuint(saturate((-0.0019531249f + asfloat(v50)))); // 2ee8
                v50 = m28 ? 0x0u : v50; // 2ef4
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 2efc
                v50 = asuint(min(0.02481192f, asfloat(v47))); // 2f00
                v50 = asuint(saturate((-0.009042246f + asfloat(v50)))); // 2f08
                v50 = m26 ? 0x0u : v50; // 2f14
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 2f1c
                v50 = asuint(min(0.052734375f, asfloat(v47))); // 2f20
                v50 = asuint(saturate((-0.02481192f + asfloat(v50)))); // 2f28
                v50 = m24 ? 0x0u : v50; // 2f34
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 2f3c
                v50 = asuint(min(0.096281834f, asfloat(v47))); // 2f40
                v50 = asuint(saturate((-0.052734375f + asfloat(v50)))); // 2f48
                v50 = m22 ? 0x0u : v50; // 2f54
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 2f5c
                v50 = asuint(min(0.15892652f, asfloat(v47))); // 2f60
                v50 = asuint(saturate((-0.096281834f + asfloat(v50)))); // 2f68
                v50 = m20 ? 0x0u : v50; // 2f74
                m20 = (asfloat(v79) > asfloat(v68)); // 2f80
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 2f88
                v50 = asuint(min(0.24414061f, asfloat(v47))); // 2f8c
                v51 = m20 ? 0xbd8152f0u : 0x0u; // 2f94
                v50 = asuint(saturate((-0.15892652f + asfloat(v50)))); // 2fa0
                v52 = asuint((asfloat(v45) + asfloat(v51))); // 2fac
                v48 = asuint(mad(asfloat(v51), asfloat(v68), asfloat(v48))); // 2fb0
                v51 = asuint(min(0.66992193f, asfloat(v47))); // 2fb4
                v50 = m36 ? 0x0u : v50; // 2fbc
                m20 = lg(0.0f, asfloat(v52)); // 2fc4
                v51 = asuint(saturate((-0.4961661f + asfloat(v51)))); // 2fcc
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 2fd8
                v50 = asuint(min(0.4961661f, asfloat(v47))); // 2fdc
                v51 = m34 ? 0x0u : v51; // 2fe4
                v44 = asuint((asfloat(v44) + asfloat(v46))); // 2fec
                v45 = asuint(saturate((-0.35539636f + asfloat(v50)))); // 2ff0
                v50 = asuint(max(0.00001f, asfloat(v52))); // 2ffc
                v46 = asuint(min(0.8801359f, asfloat(v47))); // 3004
                v45 = m42 ? 0x0u : v45; // 300c
                v50 = asuint((1.0f / asfloat(v50))); // 3014
                v46 = asuint(saturate((-0.66992193f + asfloat(v46)))); // 3018
                v44 = asuint((asfloat(v44) + asfloat(v45))); // 3024
                v45 = asuint(min(1.1302804f, asfloat(v47))); // 3028
                v46 = m38 ? 0x0u : v46; // 3030
                v44 = asuint((asfloat(v44) + asfloat(v51))); // 3038
                v45 = asuint(saturate((-0.8801359f + asfloat(v45)))); // 303c
                v48 = asuint(mad(asfloat(v48), (-asfloat(v50)), asfloat(v29))); // 3048
                v50 = asuint((1.0f / asfloat(v47))); // 3050
                v46 = asuint((asfloat(v44) + asfloat(v46))); // 3054
                v45 = m40 ? 0x0u : v45; // 3058
                v31 = asuint(mul_leg(asfloat(v48), asfloat(v31))); // 3060
                v44 = 0x3f800000u; // 3064
                v46 = asuint((asfloat(v46) + asfloat(v45))); // 3068
                v47 = m20 ? v31 : 0x0u; // 306c
                v45 = v44; // 3074
                v31 = asuint(mul_leg(asfloat(v46), asfloat(v50))); // 3078
                v46 = v44; // 307c
                if (asfloat(v29) > asfloat(v49))
                {
                    s28 = 0x92u; // 3094
                    s29 = 0xc00000u; // 3098
                    s30 = 0x14500000u; // 30a0
                    s31 = 0x0u; // 30a8
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v38), asfloat(v39)), asfloat(v29)); v44 = asuint(t.x); v45 = asuint(t.y); v46 = asuint(t.z); } // 30b0
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v41), asfloat(v40)), asfloat(v29)); v38 = asuint(t.x); v39 = asuint(t.y); v40 = asuint(t.z); } // 30bc
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v42), asfloat(v43)), asfloat(v29)); v41 = asuint(t.x); v42 = asuint(t.y); v43 = asuint(t.z); } // 30c8
                    v29 = asuint((asfloat(v38) + asfloat(v44))); // 30d8
                    v38 = asuint((asfloat(v39) + asfloat(v45))); // 30dc
                    v39 = asuint((asfloat(v40) + asfloat(v46))); // 30e0
                    v29 = asuint((asfloat(v29) + asfloat(v41))); // 30e8
                    v38 = asuint((asfloat(v38) + asfloat(v42))); // 30ec
                    v39 = asuint((asfloat(v39) + asfloat(v43))); // 30f0
                    v29 = asuint(mad(0.33333334f, asfloat(v29), -1.0f)); // 30f4
                    v38 = asuint(mad(0.33333334f, asfloat(v38), -1.0f)); // 3100
                    v39 = asuint(mad(0.33333334f, asfloat(v39), -1.0f)); // 310c
                    v44 = asuint(mad(asfloat(v29), asfloat(v35), 1.0f)); // 3118
                    v45 = asuint(mad(asfloat(v38), asfloat(v35), 1.0f)); // 3120
                    v46 = asuint(mad(asfloat(v39), asfloat(v35), 1.0f)); // 3128
                }
                v29 = asuint((0.8660254f * asfloat(v37))); // 313c
                v38 = asuint((0.8660254f * asfloat(v33))); // 3144
                v41 = v36; // 314c
                v39 = v27; // 3150
                v40 = v26; // 3154
                v29 = asuint(mad(-0.50000006f, asfloat(v32), (-asfloat(v29)))); // 3158
                v38 = asuint(mad(0.50000006f, asfloat(v36), (-asfloat(v38)))); // 3164
                v43 = asuint((0.50000024f * asfloat(v36))); // 3170
                v41 = asuint(mad(-3.3776624e-7f, asfloat(v33), asfloat(v41))); // 3178
                v42 = v27; // 3180
                v48 = asuint((0.50000024f * asfloat(v32))); // 3184
                v40 = asuint(mad(0.125f, asfloat(v29), asfloat(v40))); // 318c
                v49 = v26; // 3194
                v50 = asuint(mad(-3.3776624e-7f, asfloat(v37), (-asfloat(v32)))); // 3198
                v39 = asuint(mad(0.125f, asfloat(v38), asfloat(v39))); // 31a4
                s31 = 0x0u; // 31ac
                s30 = 0x14000000u; // 31b0
                s29 = 0xc00000u; // 31b4
                s28 = 0x92u; // 31bc
                v51 = asuint((0.5000007f * asfloat(v36))); // 31c0
                v52 = asuint((0.5000007f * asfloat(v32))); // 31c8
                v49 = asuint(mad(0.26895714f, asfloat(v50), asfloat(v49))); // 31d0
                v29 = asuint(mad(0.86602527f, asfloat(v37), (-asfloat(v48)))); // 31d8
                v48 = v26; // 31e4
                v43 = asuint(mad(0.86602527f, asfloat(v33), asfloat(v43))); // 31e8
                v50 = v27; // 31f0
                v42 = asuint(mad(0.26895714f, asfloat(v41), asfloat(v42))); // 31f4
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v40), asfloat(v39)), 0.0f); v38 = asuint(t.x); v39 = asuint(t.y); v40 = asuint(t.z); } // 3200
                v55 = v32; // 320c
                v48 = asuint(mad(0.44552818f, asfloat(v29), asfloat(v48))); // 3210
                v50 = asuint(mad(0.44552818f, asfloat(v43), asfloat(v50))); // 3218
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v49), asfloat(v42)), 0.0f); v41 = asuint(t.x); v42 = asuint(t.y); v43 = asuint(t.z); } // 3220
                v52 = asuint(mad(0.86602503f, asfloat(v37), asfloat(v52))); // 322c
                v53 = v26; // 3234
                v51 = asuint(mad(0.86602503f, asfloat(v33), (-asfloat(v51)))); // 3238
                v54 = v27; // 3244
                v29 = asuint((0.866025f * asfloat(v33))); // 3248
                v55 = asuint(mad(5.9624405e-8f, asfloat(v37), asfloat(v55))); // 3250
                v56 = v26; // 3258
                v37 = asuint((0.866025f * asfloat(v37))); // 325c
                v57 = v27; // 3264
                v33 = asuint(mad(5.9624405e-8f, asfloat(v33), (-asfloat(v36)))); // 3268
                v54 = asuint(mad(0.649519f, asfloat(v51), asfloat(v54))); // 3274
                v53 = asuint(mad(0.649519f, asfloat(v52), asfloat(v53))); // 327c
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v50)), 0.0f); v48 = asuint(t.x); v49 = asuint(t.y); v50 = asuint(t.z); } // 3284
                v32 = asuint(mad(0.5000008f, asfloat(v32), (-asfloat(v37)))); // 3290
                v29 = asuint(mad(-0.5000008f, asfloat(v36), (-asfloat(v29)))); // 329c
                v57 = asuint(mad(0.87764156f, asfloat(v33), asfloat(v57))); // 32a8
                v56 = asuint(mad(0.87764156f, asfloat(v55), asfloat(v56))); // 32b0
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v54)), 0.0f); v51 = asuint(t.x); v52 = asuint(t.y); v53 = asuint(t.z); } // 32b8
                v26 = asuint(mad(1.1275692f, asfloat(v32), asfloat(v26))); // 32c4
                v27 = asuint(mad(1.1275692f, asfloat(v29), asfloat(v27))); // 32cc
                v35 = asuint(mul_leg(asfloat(v31), asfloat(v35))); // 32d4
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f); v54 = asuint(t.x); v55 = asuint(t.y); v56 = asuint(t.z); } // 32d8
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); v59 = asuint(t.z); } // 32e4
                v26 = asuint((1.0f / asfloat(v30))); // 32f0
                v31 = m8 ? v35 : v31; // 32f4
                v35 = 0x40400000u; // 32fc
                v35 = asuint(mad(-2.0f, asfloat(v31), asfloat(v35))); // 3304
                v26 = asuint(saturate(mul_leg(asfloat(v47), asfloat(v26)))); // 3308
                v26 = asuint(max(0.03125f, asfloat(v26))); // 3310
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 3318
                v27 = asuint(min(0.015625f, asfloat(v26))); // 331c
                v29 = asuint(min(0.07233794f, asfloat(v26))); // 3324
                v30 = asuint(min(0.19849536f, asfloat(v26))); // 332c
                v37 = asuint(min(0.42187497f, asfloat(v26))); // 3334
                v27 = asuint(saturate((-0.0009765625f + asfloat(v27)))); // 333c
                v29 = asuint(saturate((-0.015625f + asfloat(v29)))); // 3348
                v30 = asuint(saturate((-0.07233794f + asfloat(v30)))); // 3354
                v37 = asuint(saturate((-0.19849536f + asfloat(v37)))); // 3360
                v33 = asuint(mul_leg(asfloat(v27), asfloat(v39))); // 3370
                v36 = asuint(mul_leg(asfloat(v27), asfloat(v38))); // 3374
                v32 = asuint(mul_leg(asfloat(v27), asfloat(v40))); // 3378
                v39 = asuint(mul_leg(asfloat(v29), asfloat(v42))); // 3380
                v40 = asuint(mul_leg(asfloat(v29), asfloat(v43))); // 3384
                v36 = m18 ? v36 : v27; // 3388
                v33 = m18 ? v33 : v27; // 3390
                v27 = m18 ? v32 : v27; // 3398
                v38 = asuint(mul_leg(asfloat(v29), asfloat(v41))); // 33a0
                v32 = asuint(min(0.77025473f, asfloat(v26))); // 33a4
                v36 = asuint(mad(0.0009765625f, asfloat(v44), asfloat(v36))); // 33ac
                v33 = asuint(mad(0.0009765625f, asfloat(v45), asfloat(v33))); // 33b4
                v39 = m16 ? v39 : v29; // 33bc
                v40 = m16 ? v40 : v29; // 33c4
                v29 = m16 ? v38 : v29; // 33cc
                v27 = asuint(mad(0.0009765625f, asfloat(v46), asfloat(v27))); // 33d4
                v42 = asuint(mul_leg(asfloat(v30), asfloat(v49))); // 33e0
                v43 = asuint(mul_leg(asfloat(v30), asfloat(v48))); // 33e4
                v41 = asuint(mul_leg(asfloat(v30), asfloat(v50))); // 33e8
                v38 = asuint(min(1.2714123f, asfloat(v26))); // 33ec
                v29 = asuint((asfloat(v36) + asfloat(v29))); // 33f4
                v44 = asuint(mul_leg(asfloat(v37), asfloat(v51))); // 33fc
                v45 = asuint(mul_leg(asfloat(v37), asfloat(v52))); // 3400
                v43 = m14 ? v43 : v30; // 3404
                v42 = m14 ? v42 : v30; // 340c
                v32 = asuint(saturate((-0.42187497f + asfloat(v32)))); // 3414
                v33 = asuint((asfloat(v33) + asfloat(v39))); // 3420
                v27 = asuint((asfloat(v27) + asfloat(v40))); // 3424
                v30 = m14 ? v41 : v30; // 3428
                v46 = asuint(mul_leg(asfloat(v37), asfloat(v53))); // 3430
                v39 = asuint(mul_leg(asfloat(v32), asfloat(v55))); // 3438
                v40 = asuint(mul_leg(asfloat(v32), asfloat(v54))); // 343c
                v36 = asuint(saturate((-0.77025473f + asfloat(v38)))); // 3440
                v27 = asuint((asfloat(v27) + asfloat(v30))); // 344c
                v30 = asuint((asfloat(v33) + asfloat(v42))); // 3450
                v41 = m12 ? v46 : v37; // 3454
                v45 = m12 ? v45 : v37; // 345c
                v44 = m12 ? v44 : v37; // 3464
                v29 = asuint((asfloat(v29) + asfloat(v43))); // 346c
                v38 = asuint(mul_leg(asfloat(v32), asfloat(v56))); // 3470
                v37 = asuint((asfloat(v31) * asfloat(v31))); // 3474
                v31 = asuint(mul_leg(asfloat(v36), asfloat(v57))); // 347c
                v33 = asuint(mul_leg(asfloat(v36), asfloat(v58))); // 3480
                v42 = asuint(mul_leg(asfloat(v36), asfloat(v59))); // 3484
                v40 = m10 ? v40 : v32; // 3488
                v29 = asuint((asfloat(v29) + asfloat(v44))); // 3490
                v39 = m10 ? v39 : v32; // 3494
                v30 = asuint((asfloat(v30) + asfloat(v45))); // 349c
                v32 = m10 ? v38 : v32; // 34a0
                v27 = asuint((asfloat(v27) + asfloat(v41))); // 34a8
                v35 = asuint(mad(asfloat(v37), asfloat(v35), (-asfloat(v37)))); // 34ac
                v26 = asuint((1.0f / asfloat(v26))); // 34b4
                v38 = vcc ? v42 : v36; // 34b8
                v33 = vcc ? v33 : v36; // 34bc
                v27 = asuint((asfloat(v27) + asfloat(v32))); // 34c0
                v30 = asuint((asfloat(v30) + asfloat(v39))); // 34c4
                v31 = vcc ? v31 : v36; // 34c8
                v29 = asuint((asfloat(v29) + asfloat(v40))); // 34cc
                v32 = asuint(saturate((3.0f * asfloat(v34)))); // 34d0
                v28 = asuint(mul_leg(asfloat(v35), asfloat(v28))); // 34dc
                v30 = asuint((asfloat(v30) + asfloat(v33))); // 34e0
                v27 = asuint((asfloat(v27) + asfloat(v38))); // 34e4
                v29 = asuint((asfloat(v29) + asfloat(v31))); // 34e8
                v37 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v37))); // 34ec
                v47 = asuint(mul_leg(asfloat(v30), asfloat(v26))); // 34f0
                v45 = asuint(mul_leg(asfloat(v27), asfloat(v26))); // 34f4
                v46 = asuint(mul_leg(asfloat(v29), asfloat(v26))); // 34f8
            }
            v38 = 0x1u; // 3500
        }
        else
        {
            vcc = (2.0f > asfloat(v30)); // 1c48
            m10 = (m10 || vcc); // 1c4c
            vcc = m40; // 1c50
            v39 = m10 ? 0x1u : 0x0u; // 1c54
            if (vcc)
            {
                v37 = 0xffffffffu; // 1c60
                m10 = !m10; // 1c64
                m24 = true; // 1c68
                if (m10)
                {
                    s20 = 0x92u; // 1c78
                    s21 = 0xc00000u; // 1c7c
                    s22 = 0x14000000u; // 1c84
                    s23 = 0x0u; // 1c88
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f); v37 = asuint(t.x); v38 = asuint(t.y); } // 1c90
                    v37 = asuint((asfloat(v29) - asfloat(v37))); // 1ca0
                    v35 = asuint(mad(0.5f, asfloat(v35), asfloat(v38))); // 1ca4
                    v37 = asuint(mul_leg(asfloat(v37), asfloat(v31))); // 1cac
                    vcc = (asfloat(v29) > asfloat(v35)); // 1cb0
                    m10 = !(2.0f < asfloat(v37)); // 1cb4
                    m10 = (m10 || vcc); // 1cbc
                    v37 = m10 ? 0xffffffffu : 0x0u; // 1cc0
                }
                vcc = (0xffffffffu == v37); // 1ccc
                v39 = vcc ? 0x1u : 0x0u; // 1cd0
            }
            v35 = asuint((0.25f * asfloat(v36))); // 1ce0
            v37 = asuint((0.5f * asfloat(v32))); // 1ce8
            v38 = asuint((asfloat(v36) + asfloat(v36))); // 1cec
            v41 = asuint((-0.125f * asfloat(v32))); // 1cf0
            v42 = asuint((0.5f * asfloat(v36))); // 1cf8
            v35 = asuint(mad(asfloat(s63), asfloat(v35), asfloat(v27))); // 1cfc
            v37 = asuint(mad(asfloat(s63), asfloat(v37), asfloat(v27))); // 1d04
            v38 = asuint(mad(asfloat(s62), asfloat(v38), asfloat(v26))); // 1d0c
            v40 = asuint(mad(asfloat(s62), (-asfloat(v32)), asfloat(v26))); // 1d14
            s23 = 0x0u; // 1d1c
            s22 = 0x18500000u; // 1d20
            s21 = 0xc00000u; // 1d28
            s20 = 0x3092u; // 1d30
            v42 = asuint(mad(asfloat(s62), asfloat(v42), asfloat(v26))); // 1d34
            v41 = asuint(mad(asfloat(s63), asfloat(v41), asfloat(v27))); // 1d3c
            m34 = true; // 1d44
            v35 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v40), asfloat(v35)), asfloat(v29))); // 1d4c
            v37 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v38), asfloat(v37)), asfloat(v29))); // 1d58
            v38 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v42), asfloat(v41)), asfloat(v29))); // 1d64
            v35 = asuint((asfloat(v37) + asfloat(v35))); // 1d74
            v35 = asuint((asfloat(v35) + asfloat(v38))); // 1d7c
            v38 = 0x0u; // 1d80
            v37 = asuint((0.33333334f * asfloat(v35))); // 1d84
            if (0x0u == v39)
            {
                vcc = (0.0001f <= asfloat(v37)); // 1d94
                v39 = 0x0u; // 1d9c
                m10 = !m8; // 1da0
                m10 = (m10 || vcc); // 1da4
                m36 = true; // 1da8
                if (m10)
                {
                    v36 = asuint(mul_leg(asfloat(v30), asfloat(v36))); // 1db0
                    v32 = asuint(mul_leg(asfloat(v30), asfloat(v32))); // 1db4
                    v38 = v26; // 1dc0
                    v39 = v27; // 1dc4
                    v40 = asuint(mul_leg(asfloat(s62), asfloat(v36))); // 1dc8
                    v41 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 1dcc
                    v33 = asuint(mul_leg(asfloat(v36), asfloat(v33))); // 1dd0
                    v32 = asuint(mul_leg(asfloat(s62), asfloat(v32))); // 1dd4
                    s20 = 0x92u; // 1dd8
                    v36 = asuint((0.9659258f * asfloat(v40))); // 1ddc
                    v42 = asuint((0.9659258f * asfloat(v41))); // 1de4
                    v44 = asuint((0.70710665f * asfloat(v33))); // 1dec
                    v43 = asuint((0.70710665f * asfloat(v32))); // 1df4
                    v46 = asuint((0.25881916f * asfloat(v41))); // 1dfc
                    v36 = asuint(mad(0.25881907f, asfloat(v32), (-asfloat(v36)))); // 1e04
                    v42 = asuint(mad(0.25881907f, asfloat(v33), asfloat(v42))); // 1e10
                    v45 = asuint((0.25881916f * asfloat(v40))); // 1e18
                    s21 = 0xc00000u; // 1e20
                    s22 = 0x14000000u; // 1e28
                    v38 = asuint(mad(0.044194173f, asfloat(v36), asfloat(v38))); // 1e2c
                    v39 = asuint(mad(0.044194173f, asfloat(v42), asfloat(v39))); // 1e34
                    v36 = asuint(mad(0.7071069f, asfloat(v40), (-asfloat(v43)))); // 1e3c
                    v43 = v26; // 1e48
                    v42 = asuint(mad(-0.7071069f, asfloat(v41), (-asfloat(v44)))); // 1e4c
                    v44 = v27; // 1e58
                    s23 = 0x0u; // 1e5c
                    v46 = asuint(mad(0.9659258f, asfloat(v33), asfloat(v46))); // 1e60
                    v38 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v38), asfloat(v39)), 0.0f).x); // 1e6c
                    v43 = asuint(mad(0.095090725f, asfloat(v36), asfloat(v43))); // 1e78
                    v44 = asuint(mad(0.095090725f, asfloat(v42), asfloat(v44))); // 1e80
                    v42 = v27; // 1e88
                    v36 = asuint(mad(0.9659258f, asfloat(v32), (-asfloat(v45)))); // 1e8c
                    v39 = v26; // 1e98
                    v45 = asuint((0.9659257f * asfloat(v32))); // 1e9c
                    v47 = asuint((0.9659257f * asfloat(v33))); // 1ea4
                    v43 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v44)), 0.0f).x); // 1eac
                    v42 = asuint(mad(0.157518f, asfloat(v46), asfloat(v42))); // 1eb8
                    v39 = asuint(mad(0.157518f, asfloat(v36), asfloat(v39))); // 1ec0
                    v36 = asuint(mad(-0.25881943f, asfloat(v40), (-asfloat(v45)))); // 1ec8
                    v45 = v26; // 1ed4
                    v44 = asuint(mad(0.25881943f, asfloat(v41), (-asfloat(v47)))); // 1ed8
                    v46 = v27; // 1ee4
                    v47 = asuint((0.70710677f * asfloat(v40))); // 1ee8
                    v48 = asuint((0.70710677f * asfloat(v41))); // 1ef0
                    v39 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v39), asfloat(v42)), 0.0f).x); // 1ef8
                    v45 = asuint(mad(0.22963966f, asfloat(v36), asfloat(v45))); // 1f04
                    v46 = asuint(mad(0.22963966f, asfloat(v44), asfloat(v46))); // 1f0c
                    v47 = asuint(mad(0.7071068f, asfloat(v32), asfloat(v47))); // 1f14
                    v42 = v26; // 1f1c
                    v36 = asuint(mad(0.7071068f, asfloat(v33), (-asfloat(v48)))); // 1f20
                    v44 = v27; // 1f2c
                    v48 = asuint((0.2588195f * asfloat(v32))); // 1f30
                    v49 = asuint((0.2588195f * asfloat(v33))); // 1f38
                    v45 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v45), asfloat(v46)), 0.0f).x); // 1f40
                    v42 = asuint(mad(0.31029314f, asfloat(v47), asfloat(v42))); // 1f4c
                    v44 = asuint(mad(0.31029314f, asfloat(v36), asfloat(v44))); // 1f54
                    v36 = asuint(mad(-0.9659257f, asfloat(v40), (-asfloat(v48)))); // 1f5c
                    v47 = v26; // 1f68
                    v46 = asuint(mad(0.9659257f, asfloat(v41), (-asfloat(v49)))); // 1f6c
                    v48 = v27; // 1f78
                    v49 = asuint((0.25881726f * asfloat(v32))); // 1f7c
                    v50 = asuint((0.25881726f * asfloat(v33))); // 1f84
                    v51 = asuint((0.70710707f * asfloat(v41))); // 1f8c
                    v42 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v42), asfloat(v44)), 0.0f).x); // 1f94
                    v47 = asuint(mad(0.3986559f, asfloat(v36), asfloat(v47))); // 1fa0
                    v48 = asuint(mad(0.3986559f, asfloat(v46), asfloat(v48))); // 1fa8
                    v36 = asuint(mad(0.9659263f, asfloat(v40), (-asfloat(v49)))); // 1fb0
                    v46 = v26; // 1fbc
                    v44 = asuint(mad(-0.9659263f, asfloat(v41), (-asfloat(v50)))); // 1fc0
                    v49 = v27; // 1fcc
                    v50 = asuint((0.70710707f * asfloat(v40))); // 1fd0
                    v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v48)), 0.0f).x); // 1fd8
                    v46 = asuint(mad(0.49410588f, asfloat(v36), asfloat(v46))); // 1fe4
                    v51 = asuint(mad(0.70710653f, asfloat(v33), asfloat(v51))); // 1fec
                    v49 = asuint(mad(0.49410588f, asfloat(v44), asfloat(v49))); // 1ff4
                    v48 = v27; // 1ffc
                    v36 = asuint(mad(0.70710653f, asfloat(v32), (-asfloat(v50)))); // 2000
                    v44 = v26; // 200c
                    v50 = asuint((0.96592563f * asfloat(v32))); // 2010
                    v52 = asuint((0.96592563f * asfloat(v33))); // 2018
                    v46 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v46), asfloat(v49)), 0.0f).x); // 2020
                    v48 = asuint(mad(0.5961513f, asfloat(v51), asfloat(v48))); // 202c
                    v44 = asuint(mad(0.5961513f, asfloat(v36), asfloat(v44))); // 2034
                    v36 = asuint(mad(0.25881982f, asfloat(v40), (-asfloat(v50)))); // 203c
                    v50 = v26; // 2048
                    v49 = asuint(mad(-0.25881982f, asfloat(v41), (-asfloat(v52)))); // 204c
                    v51 = v27; // 2058
                    v52 = asuint((0.258816f * asfloat(v40))); // 205c
                    v53 = asuint((0.258816f * asfloat(v41))); // 2064
                    v44 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v44), asfloat(v48)), 0.0f).x); // 206c
                    v50 = asuint(mad(0.7043906f, asfloat(v36), asfloat(v50))); // 2078
                    v51 = asuint(mad(0.7043906f, asfloat(v49), asfloat(v51))); // 2080
                    v52 = asuint(mad(0.96592665f, asfloat(v32), asfloat(v52))); // 2088
                    v48 = v26; // 2090
                    v36 = asuint(mad(0.96592665f, asfloat(v33), (-asfloat(v53)))); // 2094
                    v49 = v27; // 20a0
                    v53 = asuint((0.70710796f * asfloat(v32))); // 20a4
                    v54 = asuint((0.70710796f * asfloat(v33))); // 20ac
                    v50 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v50), asfloat(v51)), 0.0f).x); // 20b4
                    v48 = asuint(mad(0.8184876f, asfloat(v52), asfloat(v48))); // 20c0
                    v49 = asuint(mad(0.8184876f, asfloat(v36), asfloat(v49))); // 20c8
                    v36 = asuint(mad(-0.70710564f, asfloat(v40), (-asfloat(v53)))); // 20d0
                    v51 = asuint(mad(0.70710564f, asfloat(v41), (-asfloat(v54)))); // 20dc
                    v52 = v26; // 20e8
                    v53 = v27; // 20ec
                    v40 = asuint((0.96592575f * asfloat(v40))); // 20f0
                    v41 = asuint((0.96592575f * asfloat(v41))); // 20f8
                    v48 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v49)), 0.0f).x); // 2100
                    v52 = asuint(mad(0.9381556f, asfloat(v36), asfloat(v52))); // 210c
                    v53 = asuint(mad(0.9381556f, asfloat(v51), asfloat(v53))); // 2114
                    v40 = asuint(mad(0.25881922f, asfloat(v32), asfloat(v40))); // 211c
                    v32 = asuint(mad(0.25881922f, asfloat(v33), (-asfloat(v41)))); // 2124
                    v36 = v29; // 2130
                    v41 = v29; // 2134
                    v33 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v53)), 0.0f).x); // 2138
                    v26 = asuint(mad(1.0631465f, asfloat(v40), asfloat(v26))); // 2144
                    v27 = asuint(mad(1.0631465f, asfloat(v32), asfloat(v27))); // 214c
                    v32 = v29; // 2154
                    v40 = v29; // 2158
                    v49 = v29; // 215c
                    v51 = v29; // 2160
                    v26 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f).x); // 2164
                    v27 = asuint((mad(asfloat(v28), 0.5f, 0.5f) * 2.0f)); // 2170
                    v52 = v29; // 2178
                    v53 = v29; // 217c
                    v54 = v29; // 2180
                    v56 = v29; // 2184
                    v27 = asuint(mul_leg(asfloat(v30), asfloat(v27))); // 2188
                    v27 = asuint(mul_leg(asfloat(v27), asfloat(v34))); // 218c
                    v34 = v29; // 2190
                    v32 = asuint(mad(-0.044194173f, asfloat(v27), asfloat(v32))); // 2194
                    v36 = asuint(mad(-0.095090725f, asfloat(v27), asfloat(v36))); // 219c
                    v40 = asuint(mad(-0.157518f, asfloat(v27), asfloat(v40))); // 21a4
                    v34 = asuint(mad(-0.22963966f, asfloat(v27), asfloat(v34))); // 21ac
                    v41 = asuint(mad(-0.31029314f, asfloat(v27), asfloat(v41))); // 21b4
                    v49 = asuint(mad(-0.3986559f, asfloat(v27), asfloat(v49))); // 21bc
                    v51 = asuint(mad(-0.49410588f, asfloat(v27), asfloat(v51))); // 21c4
                    v52 = asuint(mad(-0.5961513f, asfloat(v27), asfloat(v52))); // 21cc
                    v53 = asuint(mad(-0.7043906f, asfloat(v27), asfloat(v53))); // 21d4
                    v54 = asuint(mad(-0.9381556f, asfloat(v27), asfloat(v54))); // 21dc
                    v56 = asuint(mad(-1.0631465f, asfloat(v27), asfloat(v56))); // 21e4
                    m18 = (asfloat(v32) > asfloat(v38)); // 21f0
                    v32 = v29; // 21f8
                    v32 = asuint(mad(-0.8184876f, asfloat(v27), asfloat(v32))); // 21fc
                    m10 = (asfloat(v36) > asfloat(v43)); // 2208
                    v36 = m18 ? 0x3f74afb1u : 0x0u; // 2210
                    vcc = (asfloat(v40) > asfloat(v39)); // 2220
                    v40 = m10 ? 0x3f67a822u : 0x0u; // 2224
                    v55 = asuint((asfloat(v40) + asfloat(v36))); // 2230
                    v36 = asuint(mul_leg(asfloat(v36), asfloat(v38))); // 2234
                    m12 = (asfloat(v34) > asfloat(v45)); // 223c
                    v34 = vcc ? 0x3f57ace6u : 0x0u; // 2244
                    v36 = asuint(mad(asfloat(v40), asfloat(v43), asfloat(v36))); // 2250
                    v55 = asuint((asfloat(v55) + asfloat(v34))); // 2254
                    v36 = asuint(mad(asfloat(v34), asfloat(v39), asfloat(v36))); // 2258
                    m14 = (asfloat(v41) > asfloat(v42)); // 2260
                    v41 = m12 ? 0x3f453656u : 0x0u; // 2268
                    v38 = asuint((asfloat(v55) + asfloat(v41))); // 2274
                    v36 = asuint(mad(asfloat(v41), asfloat(v45), asfloat(v36))); // 2278
                    m16 = (asfloat(v49) > asfloat(v47)); // 2280
                    v49 = m14 ? 0x3f3090a1u : 0x0u; // 2288
                    v38 = asuint((asfloat(v38) + asfloat(v49))); // 2294
                    v36 = asuint(mad(asfloat(v49), asfloat(v42), asfloat(v36))); // 2298
                    m20 = (asfloat(v51) > asfloat(v46)); // 22a0
                    v51 = m16 ? 0x3f19f1b0u : 0x0u; // 22a8
                    v40 = m20 ? 0x3f018247u : 0x0u; // 22b4
                    v34 = asuint((asfloat(v38) + asfloat(v51))); // 22c0
                    v36 = asuint(mad(asfloat(v51), asfloat(v47), asfloat(v36))); // 22c4
                    m22 = (asfloat(v52) > asfloat(v44)); // 22cc
                    v34 = asuint((asfloat(v34) + asfloat(v40))); // 22d4
                    v36 = asuint(mad(asfloat(v40), asfloat(v46), asfloat(v36))); // 22d8
                    v38 = m22 ? 0x3ecec542u : 0x0u; // 22dc
                    m24 = (asfloat(v53) > asfloat(v50)); // 22ec
                    v34 = asuint((asfloat(v34) + asfloat(v38))); // 22f4
                    v36 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v36))); // 22f8
                    m26 = (asfloat(v32) > asfloat(v48)); // 2300
                    v32 = m24 ? 0x3e975a1eu : 0x0u; // 2308
                    v27 = m26 ? 0x3e39de64u : 0x0u; // 2314
                    v34 = asuint((asfloat(v34) + asfloat(v32))); // 2320
                    m28 = (asfloat(v54) > asfloat(v33)); // 2328
                    v36 = asuint(mad(asfloat(v32), asfloat(v50), asfloat(v36))); // 2330
                    v34 = asuint((asfloat(v34) + asfloat(v27))); // 2334
                    v39 = m28 ? 0x3d7d5090u : 0x0u; // 2338
                    v36 = asuint(mad(asfloat(v27), asfloat(v48), asfloat(v36))); // 2344
                    m30 = (asfloat(v56) > asfloat(v26)); // 234c
                    v34 = asuint((asfloat(v34) + asfloat(v39))); // 2354
                    v36 = asuint(mad(asfloat(v39), asfloat(v33), asfloat(v36))); // 2358
                    v40 = m30 ? 0xbd8152f0u : 0x0u; // 235c
                    v32 = asuint((asfloat(v34) + asfloat(v40))); // 2368
                    v36 = asuint(mad(asfloat(v40), asfloat(v26), asfloat(v36))); // 236c
                    v26 = asuint((1.0f / asfloat(v30))); // 2370
                    v30 = asuint((0.00032552084f * asfloat(v35))); // 2374
                    v27 = asuint(max(0.00001f, asfloat(v32))); // 237c
                    m32 = lg(0.0f, asfloat(v32)); // 2384
                    v30 = m8 ? 0x3a800000u : v30; // 238c
                    v27 = asuint((1.0f / asfloat(v27))); // 2398
                    v29 = asuint(mad((-asfloat(v36)), asfloat(v27), asfloat(v29))); // 239c
                    v27 = asuint(mul_leg(asfloat(v29), asfloat(v31))); // 23a4
                    v27 = m32 ? v27 : 0x0u; // 23a8
                    v26 = asuint(saturate(mul_leg(asfloat(v27), asfloat(v26)))); // 23b0
                    v26 = asuint(max(0.03125f, asfloat(v26))); // 23b8
                    v27 = asuint((asfloat(v26) * asfloat(v26))); // 23c0
                    v26 = asuint(saturate((3.0f * asfloat(v26)))); // 23c4
                    v29 = asuint(min(0.0019531249f, asfloat(v27))); // 23d0
                    v31 = asuint(min(0.009042246f, asfloat(v27))); // 23d8
                    v32 = asuint(min(0.02481192f, asfloat(v27))); // 23e0
                    v33 = asuint(min(0.052734375f, asfloat(v27))); // 23e8
                    v26 = asuint(mul_leg(asfloat(v26), asfloat(v28))); // 23f0
                    v29 = asuint(saturate((-0.0009765625f + asfloat(v29)))); // 23f4
                    v31 = asuint(saturate((-0.0019531249f + asfloat(v31)))); // 2400
                    v32 = asuint(saturate((-0.009042246f + asfloat(v32)))); // 240c
                    v33 = asuint(saturate((-0.02481192f + asfloat(v33)))); // 2418
                    v29 = m18 ? 0x0u : v29; // 2424
                    v31 = m10 ? 0x0u : v31; // 242c
                    v32 = vcc ? 0x0u : v32; // 2434
                    v33 = m12 ? 0x0u : v33; // 243c
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 2444
                    v30 = asuint(min(0.096281834f, asfloat(v27))); // 2448
                    v29 = asuint((asfloat(v29) + asfloat(v31))); // 2450
                    v31 = asuint(min(0.15892652f, asfloat(v27))); // 2454
                    v30 = asuint(saturate((-0.052734375f + asfloat(v30)))); // 245c
                    v29 = asuint((asfloat(v29) + asfloat(v32))); // 2468
                    v32 = asuint(min(0.24414061f, asfloat(v27))); // 246c
                    v31 = asuint(saturate((-0.096281834f + asfloat(v31)))); // 2474
                    v30 = m14 ? 0x0u : v30; // 2480
                    v29 = asuint((asfloat(v29) + asfloat(v33))); // 2488
                    v33 = asuint(min(0.35539636f, asfloat(v27))); // 248c
                    v32 = asuint(saturate((-0.15892652f + asfloat(v32)))); // 2494
                    v31 = m16 ? 0x0u : v31; // 24a0
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 24a8
                    v30 = asuint(min(0.4961661f, asfloat(v27))); // 24ac
                    v33 = asuint(saturate((-0.24414061f + asfloat(v33)))); // 24b4
                    v32 = m20 ? 0x0u : v32; // 24c0
                    v29 = asuint((asfloat(v29) + asfloat(v31))); // 24c8
                    v31 = asuint(min(0.66992193f, asfloat(v27))); // 24cc
                    v30 = asuint(saturate((-0.35539636f + asfloat(v30)))); // 24d4
                    v33 = m22 ? 0x0u : v33; // 24e0
                    v29 = asuint((asfloat(v29) + asfloat(v32))); // 24e8
                    v32 = asuint(min(0.8801359f, asfloat(v27))); // 24ec
                    v31 = asuint(saturate((-0.4961661f + asfloat(v31)))); // 24f4
                    v30 = m24 ? 0x0u : v30; // 2500
                    v29 = asuint((asfloat(v29) + asfloat(v33))); // 2508
                    v32 = asuint(saturate((-0.66992193f + asfloat(v32)))); // 250c
                    v33 = asuint(min(1.1302804f, asfloat(v27))); // 2518
                    v31 = m26 ? 0x0u : v31; // 2520
                    v27 = asuint((1.0f / asfloat(v27))); // 2528
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 252c
                    v32 = m28 ? 0x0u : v32; // 2530
                    v30 = asuint(saturate((-0.8801359f + asfloat(v33)))); // 2538
                    v29 = asuint((asfloat(v29) + asfloat(v31))); // 2544
                    v30 = m30 ? 0x0u : v30; // 2548
                    v29 = asuint((asfloat(v29) + asfloat(v32))); // 2550
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 2554
                    v27 = asuint(mul_leg(asfloat(v29), asfloat(v27))); // 2558
                    v29 = asuint(mul_leg(asfloat(v27), asfloat(v37))); // 255c
                    v27 = m8 ? v29 : v27; // 2560
                    v39 = asuint((asfloat(v27) * asfloat(v27))); // 2568
                    v27 = asuint(mad(asfloat(v27), -2.0f, 3.0f)); // 256c
                    v27 = asuint(mad(asfloat(v39), asfloat(v27), (-asfloat(v39)))); // 2578
                    v39 = asuint(mad(asfloat(v26), asfloat(v27), asfloat(v39))); // 2580
                }
                v38 = 0x1u; // 2588
                v37 = v39; // 258c
            }
            v45 = 0x3f800000u; // 2594
            v47 = v45; // 2598
            v46 = v45; // 259c
        }
        v26 = 0x3f800000u; // 3508
        v27 = 0x0u; // 350c
        vcc = m82; // 3510
        if (vcc)
        {
            v13 = asuint(min(min(asfloat(v13), asfloat(v14)), asfloat(v15))); // 3518
            v14 = uint(int(asfloat(s57))); // 3520
            v13 = asuint(min(1.0f, asfloat(v13))); // 3524
            s8 = v14; // 3528
            v14 = asuint(min(asfloat(v13), asfloat(v18))); // 352c
            scc = s8 == 0x3u; // 3530
            m8 = scc; // 3534
            v13 = m8 ? v13 : v14; // 3538
            s8 = 0x41855556u; // 3540
            v14 = asuint(saturate(mad(asfloat(v13), asfloat(s8), -7.0f))); // 3548
            v26 = asuint(saturate(mad(asfloat(v13), asfloat(s8), -6.0f))); // 3554
            v27 = asuint((asfloat(v14) * asfloat(v14))); // 3560
        }
        v18 = asuint(saturate((asfloat(v27) + asfloat(v37)))); // 3564
        v28 = asuint(saturate((asfloat(v27) + 1.0f))); // 356c
        v13 = asuint(saturate((asfloat(v27) + asfloat(v46)))); // 3574
        v14 = asuint(saturate((asfloat(v27) + asfloat(v47)))); // 357c
        v15 = asuint(saturate((asfloat(v27) + asfloat(v45)))); // 3584
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v18))); // 358c
    }
    if (g4t)
    {
        vcc = (0x0u != v38); // 3590
        v18 = vcc ? 0xffffffffu : 0x0u; // 3594
        cnd = m2; // 359c
        m2 = true; // 359c
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 35b0
            v27 = asuint(mul_leg(asfloat(s9), asfloat(v7))); // 35bc
            v27 = asuint(mad(asfloat(s8), asfloat(v6), asfloat(v27))); // 35c0
            v27 = asuint(mad(asfloat(s10), asfloat(v5), asfloat(v27))); // 35c4
            v27 = asuint(saturate((5.0f * asfloat(v27)))); // 35c8
            v28 = asuint(mad(-2.0f, asfloat(v27), 3.0f)); // 35d4
            v27 = asuint((asfloat(v27) * asfloat(v27))); // 35dc
            v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v28), 1.0f))); // 35e0
            v30 = asuint(mul_leg(asfloat(v27), asfloat(v30))); // 35e8
        }
        v20 = asuint(mul_leg(asfloat(v30), asfloat(v20))); // 35f0
        vcc = (0.0001f < asfloat(v30)); // 35f4
        m28 = true; // 35fc
        v20 = vcc ? v20 : v30; // 3600
        g6t = (0.0001f < asfloat(v20));
    }
    if (g6t)
    {
        v26 = asuint((1.0f - asfloat(v26))); // 3610
        vcc = !m76; // 3614
        if (!vcc)
        {
            v21 = v20; // 39a4
        }
        else
        {
            v27 = m78 ? 0x0u : v26; // 3624
            scc = s69 == 0x0u; // 362c
            if (!scc)
            {
                v21 = utex(e_0_6e0).Load(int3(int2(v22, v21), 0)).x; // 39b0
                v21 = asuint(float(v21 & 0xffu)); // 39c0
                v21 = asuint((0.003921569f * asfloat(v21))); // 39c4
                v27 = asuint(saturate(mad(asfloat(v21), asfloat(v21), asfloat(v27)))); // 39cc
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 3640
                v28 = s2 + v22; // 364c
                v29 = s3 + v21; // 3650
                m2 = true; // 3654
                v28 = asuint(float(v28)); // 3658
                v29 = asuint(float(v29)); // 365c
                v28 = asuint((0.33333334f * asfloat(v28))); // 3660
                v29 = asuint((0.33333334f * asfloat(v29))); // 3668
                v30 = asuint(fract(asfloat(v28))); // 3670
                vcc = (asfloat(v28) >= (-asfloat(v28))); // 3674
                v28 = vcc ? v30 : asuint((-asfloat(v30))); // 367c
                v30 = asuint(fract(asfloat(v29))); // 3684
                vcc = (asfloat(v29) >= (-asfloat(v29))); // 3688
                v28 = asuint((3.0f * asfloat(v28))); // 3690
                v29 = vcc ? v30 : asuint((-asfloat(v30))); // 3698
                v28 = asuint(mad(9.0f, asfloat(v29), asfloat(v28))); // 36a0
                v28 = uint(int(asfloat(v28))); // 36a8
                v28 = s58 + v28; // 36ac
                v29 = mul_hi(0x38e38e39u, v28); // 36b0
                v29 = v29 >> (0x1u & 31u); // 36bc
                v29 = (v29 << (0x3u & 31u)) + v29; // 36c0
                v29 = v28 - v29; // 36c8
                v28 = 0x3f666666u; // 36cc
                if (0x0u != v29)
                {
                    v28 = (v29 << (0x2u & 31u)) + 0x1cu; // 36d8
                    v28 = 0x1cu & v28; // 36e0
                    v28 = (0x18476352u >> (v28 & 31u)) & 0xfu; // 36e4
                    v28 = asuint(float(v28 & 0xffu)); // 36f0
                    v28 = asuint((0.1f * asfloat(v28))); // 36f4
                }
                v29 = asuint((0.5f * asfloat(v28))); // 3700
                v30 = asuint(float(v22)); // 3704
                v22 = v22 >> (0x1u & 31u); // 3710
                v29 = asuint(trunc(asfloat(v29))); // 3714
                v32 = v30; // 3718
                v34 = v30; // 371c
                v28 = asuint(mad(asfloat(v28), 0.5f, (-asfloat(v29)))); // 3720
                v29 = asuint(float(v21)); // 3728
                v21 = v21 >> (0x1u & 31u); // 372c
                v31 = asuint(sin_turns(asfloat(v28))); // 3730
                v33 = v29; // 3734
                v35 = v29; // 3738
                v28 = asuint(cos_turns(asfloat(v28))); // 373c
                v34 = asuint(mad(1.05f, asfloat(v31), asfloat(v34))); // 3740
                v33 = asuint(mad(1.05f, asfloat(v31), asfloat(v33))); // 3748
                v29 = asuint(mad(-1.05f, asfloat(v31), asfloat(v29))); // 3750
                v35 = asuint(mad(1.05f, asfloat(v28), asfloat(v35))); // 3758
                v32 = asuint(mad(-1.05f, asfloat(v28), asfloat(v32))); // 3760
                v30 = asuint(mad(1.05f, asfloat(v28), asfloat(v30))); // 3768
                v31 = uint(asfloat(v33)); // 3770
                v29 = uint(asfloat(v29)); // 3774
                v33 = uint(asfloat(v35)); // 3778
                v28 = uint(asfloat(v32)); // 377c
                v32 = uint(asfloat(v34)); // 3780
                v30 = uint(asfloat(v30)); // 3784
                v31 = v31 >> (0x1u & 31u); // 3788
                v33 = v33 >> (0x1u & 31u); // 378c
                v28 = v28 >> (0x1u & 31u); // 3790
                v32 = v32 >> (0x1u & 31u); // 3794
                v29 = v29 >> (0x1u & 31u); // 3798
                v30 = v30 >> (0x1u & 31u); // 379c
                v34 = asuint(tex(e_0_6a0).Load(int3(int2(v28, v31), 0)).x); // 37a4
                v35 = asuint(tex(e_0_6a0).Load(int3(int2(v32, v33), 0)).x); // 37b0
                v36 = asuint(tex(e_0_6a0).Load(int3(int2(v30, v29), 0)).x); // 37bc
                v37 = asuint(tex(e_0_6a0).Load(int3(int2(v28, v29), 0)).x); // 37c8
                v32 = utex(e_0_6e0).Load(int3(int2(v32, v33), 0)).x; // 37d4
                v31 = utex(e_0_6e0).Load(int3(int2(v28, v31), 0)).x; // 37e0
                v30 = utex(e_0_6e0).Load(int3(int2(v30, v29), 0)).x; // 37ec
                v28 = utex(e_0_6e0).Load(int3(int2(v28, v29), 0)).x; // 37f8
                v21 = utex(e_0_6e0).Load(int3(int2(v22, v21), 0)).x; // 3804
                v29 = asuint((1.0f / abs(asfloat(v34)))); // 3814
                v22 = asuint((1.0f / abs(asfloat(v35)))); // 3820
                v35 = asuint(float(v32 & 0xffu)); // 382c
                v32 = (v32 >> 13u) & 0x1u; // 3830
                v38 = (v28 >> 13u) & 0x1u; // 383c
                v33 = asuint((1.0f / abs(asfloat(v36)))); // 3844
                v29 = asuint(mad((-abs(asfloat(v25))), asfloat(v29), 1.0f)); // 384c
                v36 = (v31 >> 13u) & 0x1u; // 3854
                v32 = asuint(float(v32 & 0xffu)); // 385c
                v34 = asuint((1.0f / abs(asfloat(v37)))); // 3860
                v22 = asuint(mad((-abs(asfloat(v25))), asfloat(v22), 1.0f)); // 3868
                m8 = (0.075f > abs(asfloat(v29))); // 3870
                v29 = asuint((0.003921569f * asfloat(v35))); // 387c
                v37 = (v30 >> 13u) & 0x1u; // 3884
                v36 = asuint(float(v36 & 0xffu)); // 388c
                m2 = (0.075f > abs(asfloat(v22))); // 3890
                v22 = asuint(float(v31 & 0xffu)); // 389c
                v31 = asuint(mad((-abs(asfloat(v25))), asfloat(v33), 1.0f)); // 38a0
                v33 = m8 ? 0x3f800000u : 0x0u; // 38a8
                v25 = asuint(mad((-abs(asfloat(v25))), asfloat(v34), 1.0f)); // 38b0
                v35 = m2 ? 0x3f800000u : 0x0u; // 38b8
                v22 = asuint((0.003921569f * asfloat(v22))); // 38c0
                m2 = (0.075f > abs(asfloat(v31))); // 38c8
                v29 = asuint((asfloat(v29) * asfloat(v29))); // 38d4
                v30 = asuint(float(v30 & 0xffu)); // 38d8
                v31 = asuint((asfloat(v33) + asfloat(v35))); // 38dc
                v32 = asuint((asfloat(v36) + asfloat(v32))); // 38e0
                v34 = m2 ? 0x3f800000u : 0x0u; // 38e4
                m2 = (0.075f > abs(asfloat(v25))); // 38ec
                v36 = asuint(float(v37 & 0xffu)); // 38f8
                v25 = asuint(float(v28 & 0xffu)); // 38fc
                v28 = asuint((0.003921569f * asfloat(v30))); // 3900
                v29 = asuint(mul_leg(asfloat(v29), asfloat(v35))); // 3908
                v22 = asuint((asfloat(v22) * asfloat(v22))); // 390c
                v30 = m2 ? 0x3f800000u : 0x0u; // 3910
                v31 = asuint((asfloat(v31) + asfloat(v34))); // 3918
                v35 = v21 >> (0xdu & 31u); // 3920
                v37 = asuint(float(v38 & 0xffu)); // 3924
                v32 = asuint((asfloat(v32) + asfloat(v36))); // 3928
                v21 = asuint(float(v21 & 0xffu)); // 392c
                v25 = asuint((0.003921569f * asfloat(v25))); // 3930
                v29 = asuint(mad(asfloat(v22), asfloat(v33), asfloat(v29))); // 3938
                v22 = asuint((asfloat(v31) + asfloat(v30))); // 393c
                v28 = asuint((asfloat(v28) * asfloat(v28))); // 3940
                v31 = 0x1u & v35; // 3944
                v32 = asuint((asfloat(v32) + asfloat(v37))); // 3948
                v21 = asuint((0.003921569f * asfloat(v21))); // 394c
                v25 = asuint((asfloat(v25) * asfloat(v25))); // 3954
                v29 = asuint(mad(asfloat(v28), asfloat(v34), asfloat(v29))); // 3958
                v33 = asuint((1.0f / asfloat(v22))); // 395c
                vcc = (0x1u == v31); // 3960
                m2 = (0.0f < asfloat(v32)); // 3964
                v21 = asuint((asfloat(v21) * asfloat(v21))); // 396c
                v29 = asuint(mad(asfloat(v25), asfloat(v30), asfloat(v29))); // 3970
                vcc = (vcc || m2); // 3974
                m2 = (0.0f == asfloat(v22)); // 3978
                v21 = vcc ? 0x0u : v21; // 3980
                v25 = asuint(mul_leg(asfloat(v29), asfloat(v33))); // 3988
                v21 = m2 ? v21 : v25; // 398c
                v22 = asuint(saturate((asfloat(v21) + asfloat(v27)))); // 3994
                v27 = vcc ? v21 : v22; // 399c
            }
            v22 = asuint(mul_leg(asfloat(v27), asfloat(v20))); // 39d8
            v21 = asuint(mul_leg(asfloat(v27), asfloat(v20))); // 39dc
            v20 = v22; // 39e0
        }
        vcc = (0.0001f < asfloat(v20)); // 39e8
        m2 = (0.0001f < asfloat(v21)); // 39f0
        m2 = (vcc || m2); // 39fc
        m30 = true; // 3a00
        g7t = m2;
    }
    if (g7t)
    {
        v21 = v8 >> (0x3u & 31u); // 3a18
        v22 = 0x3u & v8; // 3a1c
        v25 = asuint(saturate(mad(asfloat(v26), -2.0f, 1.0f))); // 3a20
        v26 = asuint(mul_leg(asfloat(v6), asfloat(v2))); // 3a28
        v21 = 0x1u & v21; // 3a2c
        vcc = (0x1u == v22); // 3a30
        m2 = (0.0f == asfloat(v25)); // 3a34
        v22 = asuint(mul_leg(asfloat(v5), asfloat(v2))); // 3a3c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3a44
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 3a4c
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3a54
        m8 = (0x1u == v21); // 3a60
        v21 = asuint(mul_leg(asfloat(v7), asfloat(v2))); // 3a68
        m10 = (vcc || m8); // 3a6c
        vcc = (m10 && m2); // 3a70
        v11 = asuint(mad(asfloat(s19), asfloat(v26), asfloat(v11))); // 3a78
        v9 = asuint(mad(asfloat(s19), asfloat(v21), asfloat(v9))); // 3a7c
        v10 = asuint(mad(asfloat(s19), asfloat(v22), asfloat(v10))); // 3a80
        scc = s20 != 0x0u; // 3a84
        m32 = scc; // 3a88
        m10 = true; // 3a8c
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 3aa0
            v21 = s15; // 3aac
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 3ac4
            v21 = asuint(mad(asfloat(s15), asfloat(v25), asfloat(s17))); // 3ad0
        }
        v26 = s16; // 3adc
        v27 = s18; // 3ae0
        m10 = true; // 3ae4
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 3af8
            v27 = s15; // 3b04
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 3b1c
            v27 = asuint(mad(asfloat(s15), asfloat(v25), asfloat(v27))); // 3b28
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3b3c
        m10 = true; // 3b44
        if (vcc)
        {
            v22 = s18; // 3b50
        }
        else
        {
            v22 = asuint(mad(asfloat(s17), asfloat(v25), asfloat(s16))); // 3b60
        }
        m10 = true; // 3b6c
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 3b84
            v28 = s15; // 3b90
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 3bac
            v28 = asuint(mad(asfloat(s15), asfloat(v25), asfloat(v26))); // 3bb8
        }
        m10 = !m2; // 3bc4
        cnd = m10; // 3bc8
        m10 = true; // 3bc8
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3bdc
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 3be4
            v26 = asuint((asfloat(s17) - asfloat(s16))); // 3bf0
            v29 = asuint((asfloat(v2) - asfloat(s16))); // 3bf8
            v26 = asuint((1.0f / asfloat(v26))); // 3bfc
            v26 = asuint(saturate(mul_leg(asfloat(v29), asfloat(v26)))); // 3c00
            v29 = asuint(mad(-2.0f, asfloat(v26), 3.0f)); // 3c08
            v26 = asuint((asfloat(v26) * asfloat(v26))); // 3c10
            v26 = asuint(mul_leg(asfloat(v26), asfloat(v29))); // 3c14
            v29 = asuint((asfloat(s18) - asfloat(v22))); // 3c18
            v22 = asuint(mad(asfloat(v26), asfloat(v29), asfloat(v22))); // 3c1c
            v29 = asuint((asfloat(s19) - asfloat(v28))); // 3c20
            v28 = asuint(mad(asfloat(v29), asfloat(v26), asfloat(v28))); // 3c24
            v29 = asuint((asfloat(s15) - asfloat(v27))); // 3c28
            v27 = asuint(mad(asfloat(v29), asfloat(v26), asfloat(v27))); // 3c2c
        }
        v26 = 0x3f666666u; // 3c34
        m8 = !m8; // 3c3c
        m16 = true; // 3c44
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 3c58
            v26 = s8; // 3c64
        }
        v8 = v8 >> (0x6u & 31u); // 3c6c
        v8 = 0x1u & v8; // 3c70
        m8 = (0x1u == v8); // 3c74
        m8 = (m8 || vcc); // 3c7c
        m16 = true; // 3c80
        if (m8)
        {
            v8 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 3c88
            s8 = 0x3ba3d70au; // 3c8c
            v29 = asuint(mad(0.005f, asfloat(v24), asfloat(s8))); // 3c94
            v8 = asuint(mad(asfloat(v19), asfloat(v6), asfloat(v8))); // 3ca0
            v8 = asuint(mad(asfloat(v17), asfloat(v5), asfloat(v8))); // 3ca4
            v8 = asuint((asfloat(v8) * asfloat(v8))); // 3ca8
            v8 = asuint(saturate(mad((-asfloat(v8)), asfloat(v8), 1.0f))); // 3cac
            v8 = asuint(mul_leg(asfloat(v8), asfloat(v29))); // 3cb4
            v11 = asuint(mad(asfloat(v8), asfloat(v19), asfloat(v11))); // 3cb8
            v9 = asuint(mad(asfloat(v8), asfloat(v16), asfloat(v9))); // 3cbc
            v10 = asuint(mad(asfloat(v8), asfloat(v17), asfloat(v10))); // 3cc0
        }
        else
        {
            v8 = 0xc20u & v12; // 3ccc
            m10 = (0x5u != v23); // 3cd4
            m8 = (0x0u == v8); // 3cdc
            m0 = (m0 && m8); // 3ce4
            m0 = (m0 && m10); // 3ce8
            cnd = m0; // 3cec
            m0 = true; // 3cec
            if (cnd)
            {
                v8 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 3cf0
                s8 = 0x3ba3d70au; // 3cf4
                v12 = asuint(mad(0.005f, asfloat(v24), asfloat(s8))); // 3cfc
                v8 = asuint(mad(asfloat(v19), asfloat(v6), asfloat(v8))); // 3d08
                v8 = asuint(mad(asfloat(v17), asfloat(v5), asfloat(v8))); // 3d0c
                v8 = asuint((asfloat(v8) * asfloat(v8))); // 3d10
                v8 = asuint(saturate(mad((-asfloat(v8)), asfloat(v8), 1.0f))); // 3d14
                v8 = asuint(mul_leg(asfloat(v8), asfloat(v12))); // 3d1c
                v11 = asuint(mad(asfloat(v8), asfloat(v19), asfloat(v11))); // 3d20
                v9 = asuint(mad(asfloat(v8), asfloat(v16), asfloat(v9))); // 3d24
                v10 = asuint(mad(asfloat(v8), asfloat(v17), asfloat(v10))); // 3d28
            }
            else
            {
                s8 = 0x3ba3d70au; // 3cf4
            }
        }
        v8 = 0x3ecccccdu; // 3d38
        v8 = vcc ? v8 : 0x40200000u; // 3d40
        v19 = asuint(max(asfloat(v2), asfloat(v8))); // 3d48
        v8 = asuint(sqrt(asfloat(v27))); // 3d4c
        v19 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // 3d50
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 3d58
        cnd = m2; // 3d60
        m2 = true; // 3d60
        if (cnd)
        {
            v16 = 0x3e4ccccdu; // 3d68
            v16 = vcc ? v16 : 0x41000000u; // 3d70
            v17 = asuint(min(asfloat(v16), asfloat(v19))); // 3d78
            v16 = s8; // 3d80
        }
        else
        {
            v16 = asuint(mad(0.65f, asfloat(v25), 1.0f)); // 3d8c
            s0 = s8 & 0xffffffefu; // 3d9c
            scc = s0 != 0u; // 3d9c
            v17 = s0; // 3da4
            m0 = (asfloat(v25) > asfloat(v24)); // 3da8
            v12 = asuint(mad(asfloat(v19), asfloat(v16), -8.0f)); // 3db0
            v16 = m0 ? v17 : s8; // 3db8
            v17 = asuint(mad(asfloat(v12), asfloat(v25), 8.0f)); // 3dc0
        }
        v19 = asuint(mul_leg(asfloat(s13), asfloat(v7))); // 3dcc
        v7 = asuint(mul_leg(asfloat(s12), asfloat(v17))); // 3dd0
        v12 = asuint(mul_leg(asfloat(s13), asfloat(v17))); // 3dd4
        v17 = asuint(mul_leg(asfloat(s14), asfloat(v17))); // 3dd8
        m8 = !vcc; // 3de0
        v19 = asuint(mad(asfloat(s12), asfloat(v6), asfloat(v19))); // 3de4
        v6 = 0xfffffffdu + v23; // 3de8
        v19 = asuint(mad(asfloat(s14), asfloat(v5), asfloat(v19))); // 3dec
        m0 = (0x1u < v6); // 3df0
        v6 = 0x3c4ccccdu; // 3df8
        m2 = (asfloat(0x80000000u) > asfloat(v19)); // 3e00
        m0 = (m0 && m8); // 3e0c
        v5 = m2 ? 0x3f800000u : 0x0u; // 3e10
        m8 = true; // 3e18
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 3e2c
            v6 = s0; // 3e38
        }
        v19 = 0x3f933333u; // 3e58
        v25 = asuint((asfloat(v11) - asfloat(v7))); // 3e60
        v12 = asuint((asfloat(v9) - asfloat(v12))); // 3e64
        v30 = m32 ? 0x40000000u : 0x3f800000u; // 3e68
        v17 = asuint((asfloat(v10) - asfloat(v17))); // 3e70
        v7 = vcc ? v19 : 0x3fa00000u; // 3e74
        v23 = 0x40c00000u; // 3e7c
        v29 = v16 >> (0x2u & 31u); // 3e84
        v31 = v16 >> (0x9u & 31u); // 3e88
        v23 = vcc ? v23 : 0x42000000u; // 3e8c
        v31 = 0x1u & v31; // 3e94
        v23 = asuint((1.0f / asfloat(v23))); // 3e98
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3ea0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3ea0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3ea0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3ea0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s36 = t.x; s37 = t.y; } // 3ea8
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // 3eb0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s34 = t.x; s35 = t.y; } // 3eb8
        v19 = asuint(mul_leg(asfloat(s11), asfloat(v25))); // 3ec4
        v27 = asuint(mul_leg(asfloat(s9), asfloat(v25))); // 3ec8
        v28 = asuint(mul_leg(asfloat(s8), asfloat(v25))); // 3ecc
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s8 = t.x; s9 = t.y; } // 3ed0
        v33 = asuint(mul_leg(asfloat(s37), asfloat(v11))); // 3ed8
        v19 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(v19))); // 3edc
        v27 = asuint(mad(asfloat(s13), asfloat(v12), asfloat(v27))); // 3ee0
        v28 = asuint(mad(asfloat(s12), asfloat(v12), asfloat(v28))); // 3ee4
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s0 = t.x; s1 = t.y; } // 3ee8
        v25 = asuint(mul_leg(asfloat(s10), asfloat(v25))); // 3ef0
        v19 = asuint(mad(asfloat(s19), asfloat(v17), asfloat(v19))); // 3ef4
        v27 = asuint(mad(asfloat(s17), asfloat(v17), asfloat(v27))); // 3ef8
        v28 = asuint(mad(asfloat(s16), asfloat(v17), asfloat(v28))); // 3efc
        v33 = asuint(mad(asfloat(s33), asfloat(v9), asfloat(v33))); // 3f00
        v11 = asuint(mul_leg(asfloat(s36), asfloat(v11))); // 3f04
        v19 = asuint((asfloat(s23) + asfloat(v19))); // 3f08
        v27 = asuint(((-asfloat(s21)) - asfloat(v27))); // 3f0c
        v28 = asuint((asfloat(s20) + asfloat(v28))); // 3f14
        v25 = asuint(mad(asfloat(s14), asfloat(v12), asfloat(v25))); // 3f18
        v33 = asuint(mad(asfloat(s35), asfloat(v10), asfloat(v33))); // 3f1c
        v32 = asuint((1.0f / asfloat(v19))); // 3f20
        v34 = asuint(((asfloat(v27) + asfloat(v19)) * 0.5f)); // 3f24
        v19 = asuint(((asfloat(v28) + asfloat(v19)) * 0.5f)); // 3f2c
        v11 = asuint(mad(asfloat(s32), asfloat(v9), asfloat(v11))); // 3f34
        v25 = asuint(mad(asfloat(s18), asfloat(v17), asfloat(v25))); // 3f38
        v12 = asuint((asfloat(s9) + asfloat(v33))); // 3f40
        v11 = asuint(mad(asfloat(s34), asfloat(v10), asfloat(v11))); // 3f44
        v10 = asuint((asfloat(s22) + asfloat(v25))); // 3f48
        v27 = asuint(mad(asfloat(v34), asfloat(v32), (-asfloat(v4)))); // 3f4c
        v9 = asuint(mad(asfloat(v19), asfloat(v32), (-asfloat(v3)))); // 3f54
        v17 = asuint((1.0f / asfloat(v12))); // 3f5c
        v12 = 0x1u & v29; // 3f60
        v33 = asuint((asfloat(s8) + asfloat(v11))); // 3f64
        v28 = asuint(mul_leg(asfloat(v27), asfloat(v23))); // 3f68
        v27 = asuint(mul_leg(asfloat(v9), asfloat(v23))); // 3f6c
        v29 = asuint(mul_leg(asfloat(v10), asfloat(v32))); // 3f70
        vcc = (0x1u == v12); // 3f74
        v11 = 0xffffffffu; // 3f78
        v9 = asuint(mul_leg(asfloat(s1), asfloat(v28))); // 3f7c
        v25 = asuint(mul_leg(asfloat(s0), asfloat(v27))); // 3f80
        v12 = asuint(mad(asfloat(v17), (-asfloat(v33)), asfloat(v29))); // 3f84
        v10 = vcc ? v22 : v21; // 3f8c
        m0 = true; // 3f90
        v9 = asuint((asfloat(v9) * asfloat(v9))); // 3f94
        v22 = asuint(mul_leg(asfloat(v12), asfloat(v23))); // 3f98
        v12 = vcc ? v26 : v8; // 3f9c
        v26 = asuint(mul_leg(asfloat(v27), asfloat(v30))); // 3fa0
        v9 = asuint(mad(asfloat(v25), asfloat(v25), asfloat(v9))); // 3fa4
        v25 = asuint(mul_leg(asfloat(v33), asfloat(v17))); // 3fa8
        v33 = asuint(mul_leg(asfloat(v28), asfloat(v30))); // 3fac
        v30 = asuint(mul_leg(asfloat(v22), asfloat(v30))); // 3fb0
        v17 = asuint(mul_leg(asfloat(v19), asfloat(v32))); // 3fb4
        v9 = asuint(rsqrt(asfloat(v9))); // 3fb8
        v19 = asuint(mul_leg(asfloat(v34), asfloat(v32))); // 3fbc
        v3 = asuint(mad(asfloat(v26), asfloat(v9), asfloat(v3))); // 3fc0
        v4 = asuint(mad(asfloat(v33), asfloat(v9), asfloat(v4))); // 3fc4
        v25 = asuint(mad(asfloat(v30), asfloat(v9), asfloat(v25))); // 3fc8
        v9 = 0x3f800000u; // 3fcc
        if (0x1u == v31)
        {
            v9 = asuint((asfloat(v29) - asfloat(v25))); // 3fd4
            v11 = asuint((asfloat(v25) - asfloat(v9))); // 3fd8
            v9 = asuint(max(abs(asfloat(v9)), asfloat(v11))); // 3fdc
            v11 = 0x0u; // 3fe4
        }
        v29 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v3))); // 3ff4
        v30 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v4))); // 3ffc
        v31 = 0x20u & v16; // 4004
        v26 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v25))); // 4008
        m24 = true; // 4010
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 4018
        s1 = 0xc00000u; // 4020
        s2 = 0x14000000u; // 4028
        s3 = 0x0u; // 402c
        s0 = s0 << 0x5u; // 4034
        h8 = s0; // 4038
        s0 = 0x1b6u; // 4040
        v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v29), asfloat(v30)), 0.0f).x); // 4048
        vcc = (0.0f > asfloat(v29)); // 4058
        v30 = 0x7fffffffu & v29; // 405c
        v29 = vcc ? v8 : v12; // 4064
        g8t = (0x0u == v31);
        g8f = !((0x0u == v31));
    }
    if (g8t)
    {
        m2 = true; // 4070
        if (0xffffffffu == v11)
        {
            v17 = asuint((asfloat(s59) + 1.0f)); // 407c
            v19 = vcc ? v10 : v21; // 4084
            m16 = true; // 4088
            v31 = asuint((asfloat(v17) - asfloat(v30))); // 408c
            v32 = asuint((asfloat(v17) - asfloat(v26))); // 4090
            v17 = 0x3f800000u; // 4094
            v19 = asuint(mul_leg(asfloat(v19), asfloat(v31))); // 4098
            if (asfloat(v32) < asfloat(v19))
            {
                m0 = (asfloat(v30) < asfloat(v26)); // 40a0
                v19 = m0 ? 0x0u : 0xbf800000u; // 40a8
                v17 = asuint(mad(asfloat(v19), asfloat(v29), 1.0f)); // 40b0
            }
            else
            {
                m0 = false; // 40a0
            }
            m0 = false; // 40d0
        }
        else
        {
            v26 = asuint(mad(asfloat(v9), asfloat(v23), asfloat(v26))); // 40c0
            v17 = asuint(mul_leg(asfloat(v9), asfloat(v23))); // 40c4
            v19 = asuint((asfloat(v26) - asfloat(v30))); // 40c8
            v26 = asuint((1.0f - asfloat(v29))); // 40cc
            m0 = (abs(asfloat(v19)) < asfloat(v17)); // 40d0
            v17 = m0 ? v26 : 0x3f800000u; // 40d8
        }
        v26 = asuint((asfloat(v4) + asfloat(v28))); // 40e4
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 40e8
        v19 = asuint((asfloat(v3) + asfloat(v27))); // 40ec
        v29 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 40f0
        s0 = 0x1b6u; // 40f4
        s1 = 0xc00000u; // 40f8
        v4 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v26))); // 4100
        s2 = 0x14000000u; // 4108
        v3 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v19))); // 410c
        s3 = 0x0u; // 4114
        v27 = asuint((asfloat(v25) + asfloat(v22))); // 4118
        v30 = asuint(mul_leg(asfloat(v22), asfloat(v7))); // 411c
        v4 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v4)), 0.0f).x); // 4120
        v3 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 4128
        m2 = true; // 412c
        v22 = asuint(mad(asfloat(v30), asfloat(v24), asfloat(v27))); // 4130
        m0 = (0.0f > asfloat(v4)); // 413c
        v23 = 0x7fffffffu & v4; // 4144
        v4 = m0 ? v8 : v12; // 414c
        if (0xffffffffu == v11)
        {
            v25 = asuint((asfloat(s59) + 1.0f)); // 415c
            v31 = m0 ? v10 : v21; // 4164
            m16 = true; // 416c
            v32 = asuint((asfloat(v25) - asfloat(v23))); // 4170
            v25 = asuint((asfloat(v25) - asfloat(v22))); // 4174
            v32 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 4178
            v31 = 0x3f800000u; // 417c
            if (asfloat(v25) < asfloat(v32))
            {
                m0 = (asfloat(v23) < asfloat(v22)); // 4184
                v22 = m0 ? 0x0u : 0xbf800000u; // 418c
                v31 = asuint(mad(asfloat(v22), asfloat(v4), 1.0f)); // 4194
            }
            else
            {
                m0 = false; // 4184
            }
            m0 = false; // 41b4
        }
        else
        {
            v22 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v22))); // 41a4
            v25 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 41a8
            v4 = asuint((1.0f - asfloat(v4))); // 41ac
            v22 = asuint((asfloat(v22) - asfloat(v23))); // 41b0
            m0 = (abs(asfloat(v22)) < asfloat(v25)); // 41b4
            v31 = m0 ? v4 : 0x3f800000u; // 41bc
        }
        v22 = asuint((asfloat(v26) + asfloat(v28))); // 41c8
        v26 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 41cc
        v4 = asuint((asfloat(v19) + asfloat(v29))); // 41d0
        v25 = asuint(mul_leg(asfloat(v29), asfloat(v7))); // 41d4
        s0 = 0x1b6u; // 41d8
        s1 = 0xc00000u; // 41dc
        v23 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v22))); // 41e4
        s2 = 0x14000000u; // 41ec
        v19 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v4))); // 41f0
        s3 = 0x0u; // 41f8
        v28 = asuint(mul_leg(asfloat(v3), asfloat(v7))); // 41fc
        v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v19), asfloat(v23)), 0.0f).x); // 4200
        v23 = asuint((asfloat(v27) + asfloat(v30))); // 420c
        v27 = asuint(mul_leg(asfloat(v30), asfloat(v7))); // 4210
        v19 = asuint(mul_leg(asfloat(v31), asfloat(v17))); // 4214
        m2 = true; // 4218
        v17 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v23))); // 421c
        m0 = (0.0f > asfloat(v29)); // 4228
        v29 = 0x7fffffffu & v29; // 4230
        v3 = m0 ? v8 : v12; // 4238
        if (0xffffffffu == v11)
        {
            v30 = asuint((asfloat(s59) + 1.0f)); // 4248
            v31 = m0 ? v10 : v21; // 4250
            m16 = true; // 4258
            v32 = asuint((asfloat(v30) - asfloat(v29))); // 425c
            v30 = asuint((asfloat(v30) - asfloat(v17))); // 4260
            v32 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 4264
            v31 = 0x3f800000u; // 4268
            if (asfloat(v30) < asfloat(v32))
            {
                m0 = (asfloat(v29) < asfloat(v17)); // 4270
                v17 = m0 ? 0x0u : 0xbf800000u; // 4278
                v31 = asuint(mad(asfloat(v17), asfloat(v3), 1.0f)); // 4280
            }
            else
            {
                m0 = false; // 4270
            }
            m0 = false; // 42a0
        }
        else
        {
            v17 = asuint(mad(asfloat(v9), asfloat(v28), asfloat(v17))); // 4290
            v30 = asuint(mul_leg(asfloat(v9), asfloat(v28))); // 4294
            v3 = asuint((1.0f - asfloat(v3))); // 4298
            v17 = asuint((asfloat(v17) - asfloat(v29))); // 429c
            m0 = (abs(asfloat(v17)) < asfloat(v30)); // 42a0
            v31 = m0 ? v3 : 0x3f800000u; // 42a8
        }
        v29 = asuint((asfloat(v4) + asfloat(v25))); // 42b4
        v30 = asuint((asfloat(v22) + asfloat(v26))); // 42b8
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 42bc
        v26 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 42c0
        s0 = 0x1b6u; // 42c4
        s1 = 0xc00000u; // 42c8
        s2 = 0x14000000u; // 42d0
        v3 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v29))); // 42d4
        v4 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v30))); // 42dc
        s3 = 0x0u; // 42e4
        v17 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 42e8
        v22 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v4)), 0.0f).x); // 42ec
        v4 = asuint((asfloat(v23) + asfloat(v27))); // 42f4
        v3 = asuint(mul_leg(asfloat(v19), asfloat(v31))); // 42f8
        v19 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 42fc
        m2 = true; // 4300
        v23 = asuint(mad(asfloat(v17), asfloat(v24), asfloat(v4))); // 4304
        m0 = (0.0f > asfloat(v22)); // 4310
        v28 = 0x7fffffffu & v22; // 4318
        v22 = m0 ? v8 : v12; // 4320
        if (0xffffffffu == v11)
        {
            v27 = asuint((asfloat(s59) + 1.0f)); // 4330
            v31 = m0 ? v10 : v21; // 4338
            m16 = true; // 4340
            v32 = asuint((asfloat(v27) - asfloat(v28))); // 4344
            v33 = asuint((asfloat(v27) - asfloat(v23))); // 4348
            v27 = 0x3f800000u; // 434c
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 4350
            if (asfloat(v33) < asfloat(v31))
            {
                m0 = (asfloat(v28) < asfloat(v23)); // 4358
                v23 = m0 ? 0x0u : 0xbf800000u; // 4360
                v27 = asuint(mad(asfloat(v23), asfloat(v22), 1.0f)); // 4368
            }
            else
            {
                m0 = false; // 4358
            }
            m0 = false; // 4388
        }
        else
        {
            v23 = asuint(mad(asfloat(v9), asfloat(v19), asfloat(v23))); // 4378
            v27 = asuint(mul_leg(asfloat(v9), asfloat(v19))); // 437c
            v22 = asuint((1.0f - asfloat(v22))); // 4380
            v23 = asuint((asfloat(v23) - asfloat(v28))); // 4384
            m0 = (abs(asfloat(v23)) < asfloat(v27)); // 4388
            v27 = m0 ? v22 : 0x3f800000u; // 4390
        }
        v22 = asuint((asfloat(v29) + asfloat(v25))); // 439c
        v23 = asuint((asfloat(v30) + asfloat(v26))); // 43a0
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 43a4
        v26 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 43a8
        s0 = 0x1b6u; // 43ac
        s1 = 0xc00000u; // 43b0
        s2 = 0x14000000u; // 43b8
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 43bc
        v29 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v23))); // 43c4
        s3 = 0x0u; // 43cc
        v16 = 0x10u & v16; // 43d0
        v4 = asuint((asfloat(v4) + asfloat(v17))); // 43d4
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v27))); // 43d8
        v28 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v28), asfloat(v29)), 0.0f).x); // 43dc
        m0 = (0x0u == v16); // 43e8
        v16 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 43f0
        v17 = asuint(mul_leg(asfloat(v19), asfloat(v7))); // 43f4
        v19 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 43f8
        m2 = (0.0f > asfloat(v28)); // 4404
        m16 = (m0 || m2); // 440c
        v29 = m16 ? 0x3f800000u : 0x0u; // 4410
        m16 = true; // 4418
        v30 = asuint(mul_leg(asfloat(v29), asfloat(v12))); // 441c
        v29 = 0x7fffffffu & v28; // 4420
        v28 = m2 ? v8 : v30; // 4428
        if (0xffffffffu == v11)
        {
            v27 = asuint((asfloat(s59) + 1.0f)); // 4438
            v30 = m2 ? v10 : v21; // 4440
            m18 = true; // 4448
            v31 = asuint((asfloat(v27) - asfloat(v29))); // 444c
            v32 = asuint((asfloat(v27) - asfloat(v19))); // 4450
            v27 = 0x3f800000u; // 4454
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4458
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v19)); // 4460
                v19 = m2 ? 0x0u : 0xbf800000u; // 4468
                v27 = asuint(mad(asfloat(v28), asfloat(v19), 1.0f)); // 4470
            }
            else
            {
                m2 = false; // 4460
            }
            m2 = false; // 4490
        }
        else
        {
            v19 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v19))); // 4480
            v27 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 4484
            v28 = asuint((1.0f - asfloat(v28))); // 4488
            v19 = asuint((asfloat(v19) - asfloat(v29))); // 448c
            m2 = (abs(asfloat(v19)) < asfloat(v27)); // 4490
            v27 = m2 ? v28 : 0x3f800000u; // 4498
        }
        v19 = asuint((asfloat(v22) + asfloat(v25))); // 44a4
        v22 = asuint((asfloat(v23) + asfloat(v26))); // 44a8
        v23 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 44ac
        v25 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 44b0
        s16 = 0x1b6u; // 44b4
        s17 = 0xc00000u; // 44b8
        s18 = 0x14000000u; // 44c0
        v26 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 44c4
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 44cc
        s19 = 0x0u; // 44d4
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 44d8
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 44dc
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v27))); // 44e0
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v28)), 0.0f).x); // 44e4
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 44f0
        v27 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 44f4
        m2 = (0.0f > asfloat(v26)); // 4500
        v29 = 0x7fffffffu & v26; // 4508
        m16 = (m0 || m2); // 4510
        v28 = m16 ? 0x3f800000u : 0x0u; // 4514
        m16 = true; // 451c
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v12))); // 4520
        v28 = m2 ? v8 : v28; // 4524
        if (0xffffffffu == v11)
        {
            v26 = asuint((asfloat(s59) + 1.0f)); // 4534
            v30 = m2 ? v10 : v21; // 453c
            m18 = true; // 4544
            v31 = asuint((asfloat(v26) - asfloat(v29))); // 4548
            v32 = asuint((asfloat(v26) - asfloat(v27))); // 454c
            v26 = 0x3f800000u; // 4550
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4554
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v27)); // 455c
                v26 = m2 ? 0x0u : 0xbf800000u; // 4564
                v26 = asuint(mad(asfloat(v28), asfloat(v26), 1.0f)); // 456c
            }
            else
            {
                m2 = false; // 455c
            }
            m2 = false; // 458c
        }
        else
        {
            v27 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v27))); // 457c
            v26 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 4580
            v28 = asuint((1.0f - asfloat(v28))); // 4584
            v27 = asuint((asfloat(v27) - asfloat(v29))); // 4588
            m2 = (abs(asfloat(v27)) < asfloat(v26)); // 458c
            v26 = m2 ? v28 : 0x3f800000u; // 4594
        }
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 45a0
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 45a4
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 45a8
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 45ac
        s16 = 0x1b6u; // 45b0
        s17 = 0xc00000u; // 45b4
        s18 = 0x14000000u; // 45bc
        v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 45c0
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 45c8
        s19 = 0x0u; // 45d0
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 45d4
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 45d8
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 45dc
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 45e0
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 45ec
        m2 = (0.0f > asfloat(v27)); // 45f4
        v29 = 0x7fffffffu & v27; // 45fc
        m16 = (m0 || m2); // 4604
        v28 = m16 ? 0x3f800000u : 0x0u; // 4608
        m16 = true; // 4610
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v12))); // 4614
        v28 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 4618
        v27 = m2 ? v8 : v30; // 4620
        if (0xffffffffu == v11)
        {
            v26 = asuint((asfloat(s59) + 1.0f)); // 4630
            v30 = m2 ? v10 : v21; // 4638
            m18 = true; // 4640
            v31 = asuint((asfloat(v26) - asfloat(v29))); // 4644
            v32 = asuint((asfloat(v26) - asfloat(v28))); // 4648
            v26 = 0x3f800000u; // 464c
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4650
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v28)); // 4658
                v26 = m2 ? 0x0u : 0xbf800000u; // 4660
                v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 4668
            }
            else
            {
                m2 = false; // 4658
            }
            m2 = false; // 4688
        }
        else
        {
            v28 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v28))); // 4678
            v26 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 467c
            v27 = asuint((1.0f - asfloat(v27))); // 4680
            v28 = asuint((asfloat(v28) - asfloat(v29))); // 4684
            m2 = (abs(asfloat(v28)) < asfloat(v26)); // 4688
            v26 = m2 ? v27 : 0x3f800000u; // 4690
        }
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 469c
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 46a0
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 46a4
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 46a8
        s16 = 0x1b6u; // 46ac
        s17 = 0xc00000u; // 46b0
        s18 = 0x14000000u; // 46b8
        v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 46bc
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 46c4
        s19 = 0x0u; // 46cc
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 46d0
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 46d4
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 46d8
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 46dc
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 46e8
        m2 = (0.0f > asfloat(v27)); // 46f0
        v29 = 0x7fffffffu & v27; // 46f8
        m16 = (m0 || m2); // 4700
        v28 = m16 ? 0x3f800000u : 0x0u; // 4704
        m16 = true; // 470c
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v12))); // 4710
        v28 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 4714
        v27 = m2 ? v8 : v30; // 471c
        if (0xffffffffu == v11)
        {
            v26 = asuint((asfloat(s59) + 1.0f)); // 472c
            v30 = m2 ? v10 : v21; // 4734
            m18 = true; // 473c
            v31 = asuint((asfloat(v26) - asfloat(v29))); // 4740
            v32 = asuint((asfloat(v26) - asfloat(v28))); // 4744
            v26 = 0x3f800000u; // 4748
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 474c
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v28)); // 4754
                v26 = m2 ? 0x0u : 0xbf800000u; // 475c
                v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 4764
            }
            else
            {
                m2 = false; // 4754
            }
            m2 = false; // 4784
        }
        else
        {
            v28 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v28))); // 4774
            v26 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 4778
            v27 = asuint((1.0f - asfloat(v27))); // 477c
            v28 = asuint((asfloat(v28) - asfloat(v29))); // 4780
            m2 = (abs(asfloat(v28)) < asfloat(v26)); // 4784
            v26 = m2 ? v27 : 0x3f800000u; // 478c
        }
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 4798
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 479c
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 47a0
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 47a4
        s16 = 0x1b6u; // 47a8
        s17 = 0xc00000u; // 47ac
        s18 = 0x14000000u; // 47b4
        v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 47b8
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 47c0
        s19 = 0x0u; // 47c8
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 47cc
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 47d0
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 47d4
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 47d8
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 47e4
        v26 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 47e8
        m2 = (0.0f > asfloat(v27)); // 47f4
        v29 = 0x7fffffffu & v27; // 47fc
        m16 = (m0 || m2); // 4804
        v28 = m16 ? 0x3f800000u : 0x0u; // 4808
        m16 = true; // 4810
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v12))); // 4814
        v27 = m2 ? v8 : v28; // 4818
        if (0xffffffffu == v11)
        {
            v28 = asuint((asfloat(s59) + 1.0f)); // 4828
            v30 = m2 ? v10 : v21; // 4830
            m18 = true; // 4838
            v31 = asuint((asfloat(v28) - asfloat(v29))); // 483c
            v32 = asuint((asfloat(v28) - asfloat(v26))); // 4840
            v28 = 0x3f800000u; // 4844
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4848
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v26)); // 4850
                v26 = m2 ? 0x0u : 0xbf800000u; // 4858
                v28 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 4860
            }
            else
            {
                m2 = false; // 4850
            }
            m2 = false; // 4880
        }
        else
        {
            v26 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v26))); // 4870
            v28 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 4874
            v27 = asuint((1.0f - asfloat(v27))); // 4878
            v26 = asuint((asfloat(v26) - asfloat(v29))); // 487c
            m2 = (abs(asfloat(v26)) < asfloat(v28)); // 4880
            v28 = m2 ? v27 : 0x3f800000u; // 4888
        }
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 4894
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 4898
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 489c
        v26 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 48a0
        s16 = 0x1b6u; // 48a4
        s17 = 0xc00000u; // 48a8
        v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 48b0
        s18 = 0x14000000u; // 48b8
        v23 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v19))); // 48bc
        s19 = 0x0u; // 48c4
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v28))); // 48c8
        v28 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 48cc
        v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v27)), 0.0f).x); // 48d0
        v23 = asuint((asfloat(v4) + asfloat(v16))); // 48dc
        v27 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 48e0
        v4 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v23))); // 48e4
        m2 = (0.0f > asfloat(v29)); // 48f0
        v17 = 0x7fffffffu & v29; // 48f8
        m16 = (m0 || m2); // 4900
        v30 = m16 ? 0x3f800000u : 0x0u; // 4904
        m16 = true; // 490c
        v16 = asuint(mul_leg(asfloat(v30), asfloat(v12))); // 4910
        v16 = m2 ? v8 : v16; // 4914
        if (0xffffffffu == v11)
        {
            v29 = asuint((asfloat(s59) + 1.0f)); // 4924
            v30 = m2 ? v10 : v21; // 492c
            m18 = true; // 4934
            v31 = asuint((asfloat(v29) - asfloat(v17))); // 4938
            v32 = asuint((asfloat(v29) - asfloat(v4))); // 493c
            v29 = 0x3f800000u; // 4940
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4944
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v17) < asfloat(v4)); // 494c
                v17 = m2 ? 0x0u : 0xbf800000u; // 4954
                v29 = asuint(mad(asfloat(v16), asfloat(v17), 1.0f)); // 495c
            }
            else
            {
                m2 = false; // 494c
            }
            m2 = false; // 497c
        }
        else
        {
            v4 = asuint(mad(asfloat(v9), asfloat(v28), asfloat(v4))); // 496c
            v29 = asuint(mul_leg(asfloat(v9), asfloat(v28))); // 4970
            v16 = asuint((1.0f - asfloat(v16))); // 4974
            v4 = asuint((asfloat(v4) - asfloat(v17))); // 4978
            m2 = (abs(asfloat(v4)) < asfloat(v29)); // 497c
            v29 = m2 ? v16 : 0x3f800000u; // 4984
        }
        v16 = asuint((asfloat(v19) + asfloat(v26))); // 4990
        v4 = asuint((asfloat(v22) + asfloat(v25))); // 4994
        v17 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 4998
        v19 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 499c
        s16 = 0x1b6u; // 49a0
        s17 = 0xc00000u; // 49a4
        s18 = 0x14000000u; // 49ac
        v25 = asuint(mad(asfloat(v17), asfloat(v24), asfloat(v4))); // 49b0
        v22 = asuint(mad(asfloat(v19), asfloat(v24), asfloat(v16))); // 49b8
        s19 = 0x0u; // 49c0
        v23 = asuint((asfloat(v23) + asfloat(v27))); // 49c4
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v22), asfloat(v25)), 0.0f).x); // 49c8
        v25 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 49d4
        v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v23))); // 49d8
        m2 = (0.0f > asfloat(v26)); // 49e4
        m16 = (m0 || m2); // 49ec
        v22 = m16 ? 0x3f800000u : 0x0u; // 49f0
        m16 = true; // 49f8
        v30 = asuint(mul_leg(asfloat(v22), asfloat(v12))); // 49fc
        v22 = asuint(mul_leg(asfloat(v3), asfloat(v29))); // 4a00
        v3 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 4a04
        v28 = 0x7fffffffu & v26; // 4a08
        v26 = m2 ? v8 : v30; // 4a10
        if (0xffffffffu == v11)
        {
            v29 = asuint((asfloat(s59) + 1.0f)); // 4a20
            v30 = m2 ? v10 : v21; // 4a28
            m18 = true; // 4a30
            v31 = asuint((asfloat(v29) - asfloat(v28))); // 4a34
            v32 = asuint((asfloat(v29) - asfloat(v27))); // 4a38
            v29 = 0x3f800000u; // 4a3c
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4a40
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v28) < asfloat(v27)); // 4a48
                v27 = m2 ? 0x0u : 0xbf800000u; // 4a50
                v29 = asuint(mad(asfloat(v26), asfloat(v27), 1.0f)); // 4a58
            }
            else
            {
                m2 = false; // 4a48
            }
            m2 = false; // 4a78
        }
        else
        {
            v27 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v27))); // 4a68
            v29 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 4a6c
            v26 = asuint((1.0f - asfloat(v26))); // 4a70
            v27 = asuint((asfloat(v27) - asfloat(v28))); // 4a74
            m2 = (abs(asfloat(v27)) < asfloat(v29)); // 4a78
            v29 = m2 ? v26 : 0x3f800000u; // 4a80
        }
        v24 = asuint(mul_leg(asfloat(v7), asfloat(v24))); // 4a8c
        s16 = 0x1b6u; // 4a90
        s17 = 0xc00000u; // 4a94
        s18 = 0x14000000u; // 4a9c
        s19 = 0x0u; // 4aa0
        v17 = asuint(mad(asfloat(v24), asfloat(v17), asfloat(v17))); // 4aa4
        v19 = asuint(mad(asfloat(v24), asfloat(v19), asfloat(v19))); // 4aa8
        v25 = asuint(mad(asfloat(v24), asfloat(v25), asfloat(v25))); // 4aac
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v29))); // 4ab0
        v17 = asuint((asfloat(v17) + asfloat(v4))); // 4ab4
        v16 = asuint((asfloat(v19) + asfloat(v16))); // 4ab8
        v4 = asuint((asfloat(v25) + asfloat(v23))); // 4abc
        v16 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v16), asfloat(v17)), 0.0f).x); // 4ac0
        m16 = true; // 4acc
        m2 = (0.0f > asfloat(v16)); // 4ad4
        v23 = 0x7fffffffu & v16; // 4adc
        m0 = (m0 || m2); // 4ae4
        v17 = m0 ? 0x3f800000u : 0x0u; // 4ae8
        v19 = asuint((m0 ? asfloat(v12) : 0.0f)); // 4af0
        v8 = m2 ? v8 : v19; // 4af4
        if (0xffffffffu == v11)
        {
            v17 = asuint((asfloat(s59) + 1.0f)); // 4b04
            v10 = m2 ? v10 : v21; // 4b0c
            v3 = 0x3f800000u; // 4b14
            m2 = true; // 4b18
            v11 = asuint((asfloat(v17) - asfloat(v23))); // 4b1c
            v12 = asuint((asfloat(v17) - asfloat(v4))); // 4b20
            v10 = asuint(mul_leg(asfloat(v10), asfloat(v11))); // 4b24
            if (asfloat(v12) < asfloat(v10))
            {
                m0 = (asfloat(v23) < asfloat(v4)); // 4b2c
                v3 = m0 ? 0x0u : 0xbf800000u; // 4b34
                v3 = asuint(mad(asfloat(v8), asfloat(v3), 1.0f)); // 4b3c
            }
            else
            {
                m0 = false; // 4b2c
            }
            m0 = false; // 4b60
        }
        else
        {
            v3 = asuint(mul_leg(asfloat(v3), asfloat(v7))); // 4b4c
            v7 = asuint((1.0f - asfloat(v8))); // 4b50
            v4 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v4))); // 4b54
            v3 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 4b58
            v4 = asuint((asfloat(v4) - asfloat(v23))); // 4b5c
            m0 = (abs(asfloat(v4)) < asfloat(v3)); // 4b60
            v3 = m0 ? v7 : 0x3f800000u; // 4b68
        }
        v3 = asuint(mul_leg(asfloat(v22), asfloat(v3))); // 4b74
    }
    if (g8f)
    {
        m0 = true; // 4b80
        if (0xffffffffu == v11)
        {
            v16 = asuint((asfloat(s59) + 1.0f)); // 4b8c
            v31 = vcc ? v10 : v21; // 4b94
            m2 = true; // 4b98
            v32 = asuint((asfloat(v16) - asfloat(v30))); // 4b9c
            v33 = asuint((asfloat(v16) - asfloat(v26))); // 4ba0
            v16 = 0x3f800000u; // 4ba4
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 4ba8
            if (asfloat(v33) < asfloat(v31))
            {
                vcc = (asfloat(v30) < asfloat(v26)); // 4bb0
                v16 = vcc ? 0x0u : 0xbf800000u; // 4bb4
                v16 = asuint(mad(asfloat(v16), asfloat(v29), 1.0f)); // 4bbc
            }
            else
            {
                vcc = false; // 4bb0
            }
            vcc = false; // 4bdc
        }
        else
        {
            v26 = asuint(mad(asfloat(v9), asfloat(v23), asfloat(v26))); // 4bcc
            v16 = asuint(mul_leg(asfloat(v9), asfloat(v23))); // 4bd0
            v29 = asuint((1.0f - asfloat(v29))); // 4bd4
            v26 = asuint((asfloat(v26) - asfloat(v30))); // 4bd8
            vcc = (abs(asfloat(v26)) < asfloat(v16)); // 4bdc
            v16 = vcc ? v29 : 0x3f800000u; // 4be4
        }
        v26 = asuint((asfloat(v3) + asfloat(v27))); // 4bec
        v29 = asuint((asfloat(v4) + asfloat(v28))); // 4bf0
        v27 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 4bf4
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 4bf8
        s0 = 0x1b6u; // 4bfc
        s1 = 0xc00000u; // 4c00
        s2 = 0x14000000u; // 4c08
        v3 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v26))); // 4c0c
        v4 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v29))); // 4c14
        s3 = 0x0u; // 4c1c
        v25 = asuint((asfloat(v25) + asfloat(v22))); // 4c20
        v30 = asuint(mul_leg(asfloat(v22), asfloat(v7))); // 4c24
        v4 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v4)), 0.0f).x); // 4c28
        v3 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 4c30
        m0 = true; // 4c34
        v22 = asuint(mad(asfloat(v30), asfloat(v24), asfloat(v25))); // 4c38
        vcc = (0.0f > asfloat(v4)); // 4c44
        v23 = 0x7fffffffu & v4; // 4c48
        v4 = vcc ? v8 : v12; // 4c50
        if (0xffffffffu == v11)
        {
            v31 = asuint((asfloat(s59) + 1.0f)); // 4c5c
            v32 = vcc ? v10 : v21; // 4c64
            m2 = true; // 4c68
            v33 = asuint((asfloat(v31) - asfloat(v23))); // 4c6c
            v34 = asuint((asfloat(v31) - asfloat(v22))); // 4c70
            v31 = 0x3f800000u; // 4c74
            v32 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 4c78
            if (asfloat(v34) < asfloat(v32))
            {
                vcc = (asfloat(v23) < asfloat(v22)); // 4c80
                v22 = vcc ? 0x0u : 0xbf800000u; // 4c84
                v31 = asuint(mad(asfloat(v22), asfloat(v4), 1.0f)); // 4c8c
            }
            else
            {
                vcc = false; // 4c80
            }
            vcc = false; // 4cac
        }
        else
        {
            v22 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v22))); // 4c9c
            v31 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 4ca0
            v4 = asuint((1.0f - asfloat(v4))); // 4ca4
            v22 = asuint((asfloat(v22) - asfloat(v23))); // 4ca8
            vcc = (abs(asfloat(v22)) < asfloat(v31)); // 4cac
            v31 = vcc ? v4 : 0x3f800000u; // 4cb4
        }
        v22 = asuint((asfloat(v29) + asfloat(v28))); // 4cbc
        v4 = asuint((asfloat(v26) + asfloat(v27))); // 4cc0
        v26 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 4cc4
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 4cc8
        s0 = 0x1b6u; // 4ccc
        s1 = 0xc00000u; // 4cd0
        s2 = 0x14000000u; // 4cd8
        v23 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v4))); // 4cdc
        v27 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v22))); // 4ce4
        s3 = 0x0u; // 4cec
        v29 = asuint(mul_leg(asfloat(v30), asfloat(v7))); // 4cf0
        v32 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v27)), 0.0f).x); // 4cf4
        v23 = asuint((asfloat(v25) + asfloat(v30))); // 4d00
        v25 = asuint(mul_leg(asfloat(v31), asfloat(v16))); // 4d04
        v30 = asuint(mul_leg(asfloat(v3), asfloat(v7))); // 4d08
        m0 = true; // 4d0c
        v27 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v23))); // 4d10
        vcc = (0.0f > asfloat(v32)); // 4d1c
        v16 = 0x7fffffffu & v32; // 4d20
        v3 = vcc ? v8 : v12; // 4d28
        if (0xffffffffu == v11)
        {
            v31 = asuint((asfloat(s59) + 1.0f)); // 4d34
            v32 = vcc ? v10 : v21; // 4d3c
            m2 = true; // 4d40
            v33 = asuint((asfloat(v31) - asfloat(v16))); // 4d44
            v34 = asuint((asfloat(v31) - asfloat(v27))); // 4d48
            v31 = 0x3f800000u; // 4d4c
            v32 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 4d50
            if (asfloat(v34) < asfloat(v32))
            {
                vcc = (asfloat(v16) < asfloat(v27)); // 4d58
                v16 = vcc ? 0x0u : 0xbf800000u; // 4d5c
                v31 = asuint(mad(asfloat(v16), asfloat(v3), 1.0f)); // 4d64
            }
            else
            {
                vcc = false; // 4d58
            }
            vcc = false; // 4d84
        }
        else
        {
            v27 = asuint(mad(asfloat(v9), asfloat(v30), asfloat(v27))); // 4d74
            v31 = asuint(mul_leg(asfloat(v9), asfloat(v30))); // 4d78
            v3 = asuint((1.0f - asfloat(v3))); // 4d7c
            v16 = asuint((asfloat(v27) - asfloat(v16))); // 4d80
            vcc = (abs(asfloat(v16)) < asfloat(v31)); // 4d84
            v31 = vcc ? v3 : 0x3f800000u; // 4d8c
        }
        v3 = asuint((asfloat(v4) + asfloat(v26))); // 4d94
        v27 = asuint((asfloat(v22) + asfloat(v28))); // 4d98
        v4 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 4d9c
        v16 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 4da0
        s0 = 0x1b6u; // 4da4
        s1 = 0xc00000u; // 4da8
        s2 = 0x14000000u; // 4db0
        v22 = asuint(mad(asfloat(v4), asfloat(v24), asfloat(v3))); // 4db4
        v26 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v27))); // 4dbc
        s3 = 0x0u; // 4dc4
        v28 = asuint(mul_leg(asfloat(v25), asfloat(v31))); // 4dc8
        v25 = asuint(mul_leg(asfloat(v30), asfloat(v7))); // 4dcc
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v22), asfloat(v26)), 0.0f).x); // 4dd0
        v22 = asuint((asfloat(v23) + asfloat(v29))); // 4ddc
        v23 = asuint(mul_leg(asfloat(v29), asfloat(v7))); // 4de0
        m0 = true; // 4de4
        v31 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v22))); // 4de8
        vcc = (0.0f > asfloat(v26)); // 4df4
        v30 = 0x7fffffffu & v26; // 4df8
        v26 = vcc ? v8 : v12; // 4e00
        if (0xffffffffu == v11)
        {
            v29 = asuint((asfloat(s59) + 1.0f)); // 4e0c
            v32 = vcc ? v10 : v21; // 4e14
            m2 = true; // 4e18
            v33 = asuint((asfloat(v29) - asfloat(v30))); // 4e1c
            v34 = asuint((asfloat(v29) - asfloat(v31))); // 4e20
            v29 = 0x3f800000u; // 4e24
            v32 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 4e28
            if (asfloat(v34) < asfloat(v32))
            {
                vcc = (asfloat(v30) < asfloat(v31)); // 4e30
                v29 = vcc ? 0x0u : 0xbf800000u; // 4e34
                v29 = asuint(mad(asfloat(v29), asfloat(v26), 1.0f)); // 4e3c
            }
            else
            {
                vcc = false; // 4e30
            }
            vcc = false; // 4e5c
        }
        else
        {
            v31 = asuint(mad(asfloat(v9), asfloat(v25), asfloat(v31))); // 4e4c
            v29 = asuint(mul_leg(asfloat(v9), asfloat(v25))); // 4e50
            v26 = asuint((1.0f - asfloat(v26))); // 4e54
            v30 = asuint((asfloat(v31) - asfloat(v30))); // 4e58
            vcc = (abs(asfloat(v30)) < asfloat(v29)); // 4e5c
            v29 = vcc ? v26 : 0x3f800000u; // 4e64
        }
        v26 = asuint((asfloat(v3) + asfloat(v4))); // 4e74
        v27 = asuint((asfloat(v27) + asfloat(v16))); // 4e78
        s0 = 0x1b6u; // 4e7c
        s1 = 0xc00000u; // 4e80
        s2 = 0x14000000u; // 4e88
        v3 = asuint((asfloat(v17) - asfloat(v26))); // 4e8c
        v17 = asuint((asfloat(v19) - asfloat(v27))); // 4e90
        s3 = 0x0u; // 4e94
        v3 = asuint(mad(asfloat(v3), asfloat(v24), asfloat(v26))); // 4e98
        v17 = asuint(mad(asfloat(v17), asfloat(v24), asfloat(v27))); // 4ea0
        v3 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v17)), 0.0f).x); // 4eac
        vcc = (0.0f > asfloat(v3)); // 4ebc
        v3 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 4ec0
    }
    // 4ec4: whether some lane of the console wave has the bit
    if (g8f && vcc) wave_words[1u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g8f) scc = wave_words[1u + own * WORDS] != 0u;
    if (g8f)
    {
        if (scc)
        {
            v28 = asuint((asfloat(v7) * asfloat(v16))); // 4ecc
            v29 = asuint((asfloat(v7) * asfloat(v4))); // 4ed0
            v19 = asuint((asfloat(v22) + asfloat(v23))); // 4ed4
            v22 = asuint((asfloat(v7) * asfloat(v23))); // 4ed8
            v17 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v27))); // 4edc
            v16 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v26))); // 4ee4
            v17 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v16), asfloat(v17)), 0.0f).x); // 4eec
            v16 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 4ef4
            m0 = true; // 4efc
            vcc = (0.0f > asfloat(v17)); // 4f04
            v23 = 0x7fffffffu & v17; // 4f08
            v4 = vcc ? 0x3f800000u : 0x0u; // 4f10
            v30 = asuint((vcc ? asfloat(v12) : 0.0f)); // 4f18
            v4 = asuint((asfloat(v7) * asfloat(v25))); // 4f1c
            v17 = vcc ? v8 : v30; // 4f20
            if (0xffffffffu == v11)
            {
                v25 = asuint((asfloat(s59) + 1.0f)); // 4f2c
                v30 = vcc ? v10 : v21; // 4f34
                m2 = true; // 4f38
                v31 = asuint((asfloat(v25) - asfloat(v23))); // 4f3c
                v25 = asuint((asfloat(v25) - asfloat(v16))); // 4f40
                v31 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 4f44
                v30 = 0x3f800000u; // 4f48
                if (asfloat(v25) < asfloat(v31))
                {
                    vcc = (asfloat(v23) < asfloat(v16)); // 4f50
                    v16 = vcc ? 0x0u : 0xbf800000u; // 4f54
                    v30 = asuint(mad(asfloat(v17), asfloat(v16), 1.0f)); // 4f5c
                }
                else
                {
                    vcc = false; // 4f50
                }
                vcc = false; // 4f7c
            }
            else
            {
                v16 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v16))); // 4f6c
                v25 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 4f70
                v17 = asuint((1.0f - asfloat(v17))); // 4f74
                v16 = asuint((asfloat(v16) - asfloat(v23))); // 4f78
                vcc = (abs(asfloat(v16)) < asfloat(v25)); // 4f7c
                v30 = vcc ? v17 : 0x3f800000u; // 4f84
            }
            v16 = asuint((asfloat(v26) + asfloat(v29))); // 4f8c
            v25 = asuint((asfloat(v7) * asfloat(v29))); // 4f90
            v17 = asuint((asfloat(v27) + asfloat(v28))); // 4f94
            v23 = asuint((asfloat(v7) * asfloat(v28))); // 4f98
            s0 = 0x1b6u; // 4f9c
            s1 = 0xc00000u; // 4fa0
            v26 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 4fa8
            s2 = 0x14000000u; // 4fb0
            v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 4fb4
            s3 = 0x0u; // 4fbc
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 4fc0
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 4fc4
            v3 = asuint(mul_leg(asfloat(v30), asfloat(v3))); // 4fc8
            v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v27)), 0.0f).x); // 4fcc
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 4fd8
            m0 = true; // 4fdc
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 4fe0
            vcc = (0.0f > asfloat(v26)); // 4fec
            v29 = 0x7fffffffu & v26; // 4ff0
            v27 = vcc ? 0x3f800000u : 0x0u; // 4ff8
            v27 = asuint((vcc ? asfloat(v12) : 0.0f)); // 5000
            v27 = vcc ? v8 : v27; // 5004
            if (0xffffffffu == v11)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 5010
                v30 = vcc ? v10 : v21; // 5018
                m2 = true; // 501c
                v31 = asuint((asfloat(v26) - asfloat(v29))); // 5020
                v32 = asuint((asfloat(v26) - asfloat(v28))); // 5024
                v26 = 0x3f800000u; // 5028
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 502c
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 5034
                    v26 = vcc ? 0x0u : 0xbf800000u; // 5038
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 5040
                }
                else
                {
                    vcc = false; // 5034
                }
                vcc = false; // 5060
            }
            else
            {
                v28 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v28))); // 5050
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 5054
                v27 = asuint((1.0f - asfloat(v27))); // 5058
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 505c
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 5060
                v26 = vcc ? v27 : 0x3f800000u; // 5068
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 5070
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 5074
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 5078
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 507c
            s0 = 0x1b6u; // 5080
            s1 = 0xc00000u; // 5084
            s2 = 0x14000000u; // 508c
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 5090
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 5098
            s3 = 0x0u; // 50a0
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 50a4
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 50a8
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 50ac
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 50b0
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 50bc
            m0 = true; // 50c0
            vcc = (0.0f > asfloat(v27)); // 50c8
            v29 = 0x7fffffffu & v27; // 50cc
            v28 = vcc ? 0x3f800000u : 0x0u; // 50d4
            v30 = asuint((vcc ? asfloat(v12) : 0.0f)); // 50dc
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 50e0
            v27 = vcc ? v8 : v30; // 50e8
            if (0xffffffffu == v11)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 50f4
                v30 = vcc ? v10 : v21; // 50fc
                m2 = true; // 5100
                v31 = asuint((asfloat(v26) - asfloat(v29))); // 5104
                v32 = asuint((asfloat(v26) - asfloat(v28))); // 5108
                v26 = 0x3f800000u; // 510c
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 5110
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 5118
                    v26 = vcc ? 0x0u : 0xbf800000u; // 511c
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 5124
                }
                else
                {
                    vcc = false; // 5118
                }
                vcc = false; // 5144
            }
            else
            {
                v28 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v28))); // 5134
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 5138
                v27 = asuint((1.0f - asfloat(v27))); // 513c
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 5140
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 5144
                v26 = vcc ? v27 : 0x3f800000u; // 514c
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 5154
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 5158
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 515c
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 5160
            s0 = 0x1b6u; // 5164
            s1 = 0xc00000u; // 5168
            s2 = 0x14000000u; // 5170
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 5174
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 517c
            s3 = 0x0u; // 5184
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 5188
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 518c
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 5190
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 5194
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 51a0
            m0 = true; // 51a4
            vcc = (0.0f > asfloat(v27)); // 51ac
            v29 = 0x7fffffffu & v27; // 51b0
            v28 = vcc ? 0x3f800000u : 0x0u; // 51b8
            v30 = asuint((vcc ? asfloat(v12) : 0.0f)); // 51c0
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 51c4
            v27 = vcc ? v8 : v30; // 51cc
            if (0xffffffffu == v11)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 51d8
                v30 = vcc ? v10 : v21; // 51e0
                m2 = true; // 51e4
                v31 = asuint((asfloat(v26) - asfloat(v29))); // 51e8
                v32 = asuint((asfloat(v26) - asfloat(v28))); // 51ec
                v26 = 0x3f800000u; // 51f0
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 51f4
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 51fc
                    v26 = vcc ? 0x0u : 0xbf800000u; // 5200
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 5208
                }
                else
                {
                    vcc = false; // 51fc
                }
                vcc = false; // 5228
            }
            else
            {
                v28 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v28))); // 5218
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 521c
                v27 = asuint((1.0f - asfloat(v27))); // 5220
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 5224
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 5228
                v26 = vcc ? v27 : 0x3f800000u; // 5230
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 5238
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 523c
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 5240
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 5244
            s0 = 0x1b6u; // 5248
            s1 = 0xc00000u; // 524c
            s2 = 0x14000000u; // 5254
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 5258
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 5260
            s3 = 0x0u; // 5268
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 526c
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 5270
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 5274
            v28 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 5278
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 5284
            m0 = true; // 5288
            vcc = (0.0f > asfloat(v28)); // 5290
            v29 = 0x7fffffffu & v28; // 5294
            v27 = vcc ? 0x3f800000u : 0x0u; // 529c
            v30 = asuint((vcc ? asfloat(v12) : 0.0f)); // 52a4
            v27 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 52a8
            v28 = vcc ? v8 : v30; // 52b0
            if (0xffffffffu == v11)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 52bc
                v30 = vcc ? v10 : v21; // 52c4
                m2 = true; // 52c8
                v31 = asuint((asfloat(v26) - asfloat(v29))); // 52cc
                v32 = asuint((asfloat(v26) - asfloat(v27))); // 52d0
                v26 = 0x3f800000u; // 52d4
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 52d8
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v27)); // 52e0
                    v26 = vcc ? 0x0u : 0xbf800000u; // 52e4
                    v26 = asuint(mad(asfloat(v28), asfloat(v26), 1.0f)); // 52ec
                }
                else
                {
                    vcc = false; // 52e0
                }
                vcc = false; // 530c
            }
            else
            {
                v27 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v27))); // 52fc
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 5300
                v28 = asuint((1.0f - asfloat(v28))); // 5304
                v27 = asuint((asfloat(v27) - asfloat(v29))); // 5308
                vcc = (abs(asfloat(v27)) < asfloat(v26)); // 530c
                v26 = vcc ? v28 : 0x3f800000u; // 5314
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 531c
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 5320
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 5324
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 5328
            s0 = 0x1b6u; // 532c
            s1 = 0xc00000u; // 5330
            s2 = 0x14000000u; // 5338
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 533c
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 5344
            s3 = 0x0u; // 534c
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 5350
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 5354
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 5358
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 535c
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 5368
            m0 = true; // 536c
            v29 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 5370
            vcc = (0.0f > asfloat(v27)); // 537c
            v28 = vcc ? 0x3f800000u : 0x0u; // 5380
            v30 = asuint((vcc ? asfloat(v12) : 0.0f)); // 5388
            v28 = 0x7fffffffu & v27; // 538c
            v26 = vcc ? v8 : v30; // 5394
            if (0xffffffffu == v11)
            {
                v27 = asuint((asfloat(s59) + 1.0f)); // 53a0
                v30 = vcc ? v10 : v21; // 53a8
                m2 = true; // 53ac
                v31 = asuint((asfloat(v27) - asfloat(v28))); // 53b0
                v32 = asuint((asfloat(v27) - asfloat(v29))); // 53b4
                v27 = 0x3f800000u; // 53b8
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 53bc
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v28) < asfloat(v29)); // 53c4
                    v27 = vcc ? 0x0u : 0xbf800000u; // 53c8
                    v27 = asuint(mad(asfloat(v26), asfloat(v27), 1.0f)); // 53d0
                }
                else
                {
                    vcc = false; // 53c4
                }
                vcc = false; // 53f0
            }
            else
            {
                v29 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v29))); // 53e0
                v27 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 53e4
                v26 = asuint((1.0f - asfloat(v26))); // 53e8
                v28 = asuint((asfloat(v29) - asfloat(v28))); // 53ec
                vcc = (abs(asfloat(v28)) < asfloat(v27)); // 53f0
                v27 = vcc ? v26 : 0x3f800000u; // 53f8
            }
            v26 = asuint((asfloat(v16) + asfloat(v25))); // 5400
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 5404
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 5408
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 540c
            s0 = 0x1b6u; // 5410
            s1 = 0xc00000u; // 5414
            s2 = 0x14000000u; // 541c
            v16 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v26))); // 5420
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 5428
            s3 = 0x0u; // 5430
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 5434
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 5438
            v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v16), asfloat(v28)), 0.0f).x); // 543c
            m0 = true; // 544c
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 5450
            vcc = (0.0f > asfloat(v29)); // 545c
            v29 = 0x7fffffffu & v29; // 5460
            v16 = vcc ? 0x3f800000u : 0x0u; // 5468
            v30 = asuint((vcc ? asfloat(v12) : 0.0f)); // 5470
            v16 = asuint(mul_leg(asfloat(v27), asfloat(v3))); // 5474
            v3 = asuint((asfloat(v7) * asfloat(v4))); // 5478
            v27 = vcc ? v8 : v30; // 547c
            if (0xffffffffu == v11)
            {
                v4 = asuint((asfloat(s59) + 1.0f)); // 5488
                v30 = vcc ? v10 : v21; // 5490
                m2 = true; // 5494
                v31 = asuint((asfloat(v4) - asfloat(v29))); // 5498
                v32 = asuint((asfloat(v4) - asfloat(v28))); // 549c
                v4 = 0x3f800000u; // 54a0
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 54a4
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 54ac
                    v4 = vcc ? 0x0u : 0xbf800000u; // 54b0
                    v4 = asuint(mad(asfloat(v27), asfloat(v4), 1.0f)); // 54b8
                }
                else
                {
                    vcc = false; // 54ac
                }
                vcc = false; // 54d8
            }
            else
            {
                v28 = asuint(mad(asfloat(v3), asfloat(v9), asfloat(v28))); // 54c8
                v4 = asuint(mul_leg(asfloat(v3), asfloat(v9))); // 54cc
                v27 = asuint((1.0f - asfloat(v27))); // 54d0
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 54d4
                vcc = (abs(asfloat(v28)) < asfloat(v4)); // 54d8
                v4 = vcc ? v27 : 0x3f800000u; // 54e0
            }
            v26 = asuint((asfloat(v26) + asfloat(v25))); // 54e8
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 54ec
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 54f0
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 54f4
            s0 = 0x1b6u; // 54f8
            s1 = 0xc00000u; // 54fc
            s2 = 0x14000000u; // 5504
            v26 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v26))); // 5508
            v17 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 550c
            s3 = 0x0u; // 5510
            v4 = asuint(mul_leg(asfloat(v4), asfloat(v16))); // 5514
            v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v17)), 0.0f).x); // 5518
            v17 = asuint((asfloat(v19) + asfloat(v22))); // 5524
            v19 = asuint((asfloat(v7) * asfloat(v22))); // 5528
            m0 = true; // 552c
            v17 = asuint(mad(asfloat(v19), asfloat(v24), asfloat(v17))); // 5530
            vcc = (0.0f > asfloat(v23)); // 5538
            v25 = vcc ? 0x3f800000u : 0x0u; // 553c
            v22 = asuint((vcc ? asfloat(v12) : 0.0f)); // 5544
            v12 = 0x7fffffffu & v23; // 5548
            v8 = vcc ? v8 : v22; // 5550
            if (0xffffffffu == v11)
            {
                v3 = asuint((asfloat(s59) + 1.0f)); // 555c
                v7 = vcc ? v10 : v21; // 5564
                m2 = true; // 5568
                v9 = asuint((asfloat(v3) - asfloat(v12))); // 556c
                v10 = asuint((asfloat(v3) - asfloat(v17))); // 5570
                v3 = 0x3f800000u; // 5574
                v7 = asuint(mul_leg(asfloat(v7), asfloat(v9))); // 5578
                if (asfloat(v10) < asfloat(v7))
                {
                    vcc = (asfloat(v12) < asfloat(v17)); // 5580
                    v3 = vcc ? 0x0u : 0xbf800000u; // 5584
                    v3 = asuint(mad(asfloat(v8), asfloat(v3), 1.0f)); // 558c
                }
                else
                {
                    vcc = false; // 5580
                }
                vcc = false; // 55b0
            }
            else
            {
                v3 = asuint((asfloat(v7) * asfloat(v3))); // 559c
                v8 = asuint((1.0f - asfloat(v8))); // 55a0
                v17 = asuint(mad(asfloat(v3), asfloat(v9), asfloat(v17))); // 55a4
                v10 = asuint(mul_leg(asfloat(v3), asfloat(v9))); // 55a8
                v7 = asuint((asfloat(v17) - asfloat(v12))); // 55ac
                vcc = (abs(asfloat(v7)) < asfloat(v10)); // 55b0
                v3 = vcc ? v8 : 0x3f800000u; // 55b8
            }
            v3 = asuint(mul_leg(asfloat(v3), asfloat(v4))); // 55c0
        }
    }
    if (g7t)
    {
        v4 = asuint((-1.0f + asfloat(v3))); // 55c8
        v2 = asuint(saturate(mul_leg(asfloat(v6), asfloat(v2)))); // 55cc
        v5 = asuint(mad(asfloat(v4), asfloat(v5), 1.0f)); // 55d4
        v3 = asuint((asfloat(v3) - asfloat(v5))); // 55dc
        v5 = asuint(saturate(mad(asfloat(v3), asfloat(v2), asfloat(v5)))); // 55e0
        v20 = asuint(mul_leg(asfloat(v5), asfloat(v20))); // 55e8
    }
    if (g4t)
    {
        v2 = asuint((1.0f - asfloat(v20))); // 55f8
        v3 = asuint((1.0f - asfloat(v13))); // 55fc
        v4 = asuint((1.0f - asfloat(v14))); // 5600
        v5 = asuint((1.0f - asfloat(v15))); // 5604
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 560c
        v20 = asuint(mad(asfloat(s0), asfloat(v2), asfloat(v20))); // 5618
        v13 = asuint(mad(asfloat(s0), asfloat(v3), asfloat(v13))); // 561c
        v14 = asuint(mad(asfloat(s0), asfloat(v4), asfloat(v14))); // 5620
        v15 = asuint(mad(asfloat(s0), asfloat(v5), asfloat(v15))); // 5624
    }
    if (g3f)
    {
        v13 = v12 >> (0x6u & 31u); // 5650
        vcc = (0.0f == asfloat(v36)); // 5654
        v20 = 0x3f800000u; // 5658
        v13 = 0x1u & v13; // 565c
        m0 = (0x1u == v13); // 5660
        vcc = (vcc && m0); // 5668
        v15 = asuint(tex(e_0_4a0).Load(int3(int2(v22, v21), 0)).x); // 5670
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 567c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s56 = t.x; s57 = t.y; s58 = t.z; s59 = t.w; } // 5684
        s20 = buf(e_1_120).Load(b_1_120 + 280u); // 568c
        s3 = s20 >> 0x1u; // 5698
        s3 = 0x1u & s3; // 569c
        scc = s3 != 0u; // 569c
        scc = s3 == 0x1u; // 56a0
        m74 = scc; // 56a4
        v13 = asuint((asfloat(v25) - asfloat(v15))); // 56ac
        v13 = asuint((1.0f / asfloat(v13))); // 56b0
        v13 = asuint(mul_leg(asfloat(s2), asfloat(v13))); // 56b4
        v25 = vcc ? v13 : v2; // 56b8
        vcc = !m72; // 56bc
        v40 = asuint(mad(asfloat(v25), asfloat(v28), asfloat(s56))); // 56c0
        v41 = asuint(mad(asfloat(v25), asfloat(v26), asfloat(s57))); // 56c8
        v42 = asuint(mad(asfloat(v25), asfloat(v27), asfloat(s58))); // 56d0
        if (vcc)
        {
            v13 = 0x0u; // 56ec
            v37 = 0x3f800000u; // 56f0
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 56f8
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5700
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5700
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 5708
            v20 = asuint(mul_leg(asfloat(s8), asfloat(v40))); // 5714
            v15 = asuint(mul_leg(asfloat(s12), asfloat(v40))); // 5718
            v18 = asuint(mul_leg(asfloat(s0), asfloat(v40))); // 571c
            v20 = asuint(mad(asfloat(s9), asfloat(v41), asfloat(v20))); // 5720
            v15 = asuint(mad(asfloat(s13), asfloat(v41), asfloat(v15))); // 5724
            v18 = asuint(mad(asfloat(s1), asfloat(v41), asfloat(v18))); // 5728
            v20 = asuint(mad(asfloat(s10), asfloat(v42), asfloat(v20))); // 572c
            v15 = asuint(mad(asfloat(s14), asfloat(v42), asfloat(v15))); // 5730
            v18 = asuint(mad(asfloat(s2), asfloat(v42), asfloat(v18))); // 5734
            v20 = asuint((asfloat(s11) + asfloat(v20))); // 5738
            v36 = asuint((asfloat(s15) + asfloat(v15))); // 573c
            v18 = asuint((asfloat(s3) + asfloat(v18))); // 5740
            v14 = asuint(mad(asfloat(v20), 2.0f, -1.0f)); // 5744
            v15 = asuint(mad(asfloat(v36), 2.0f, -1.0f)); // 574c
            m0 = (abs(asfloat(v14)) <= 1.0f); // 5758
            m2 = (abs(asfloat(v15)) <= 1.0f); // 5760
            v38 = 0x7fffffffu & v14; // 5768
            v43 = 0x7fffffffu & v15; // 5770
            v14 = v13; // 5778
            v15 = v13; // 577c
            m0 = (m0 && m2); // 5780
            m18 = true; // 5784
            if (m0)
            {
                v13 = 0x3f800000u; // 5794
                s0 = 0x92u; // 5798
                s1 = 0xc00000u; // 579c
                s2 = 0x14500000u; // 57a4
                s3 = 0x0u; // 57ac
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v20), asfloat(v36)), asfloat(v13)); v13 = asuint(t.x); v14 = asuint(t.y); v15 = asuint(t.z); } // 57b4
                v20 = asuint(max(asfloat(v38), asfloat(v43))); // 57c0
                v20 = asuint((-0.9f + asfloat(v20))); // 57c4
                v37 = asuint(saturate((10.0f * asfloat(v20)))); // 57cc
            }
            v13 = asuint(mad(asfloat(v14), asfloat(v18), (-asfloat(v13)))); // 57e0
            v13 = asuint(max(0.0f, asfloat(v13))); // 57e8
            v13 = asuint(min(asfloat(v15), asfloat(v13))); // 57ec
            v13 = asuint((-1.442695f * asfloat(v13))); // 57f0
            v13 = asuint(exp2(asfloat(v13))); // 57f8
            v20 = asuint(saturate((asfloat(v13) + asfloat(s17)))); // 57fc
            v15 = asuint((asfloat(s16) - asfloat(v20))); // 5804
            v20 = asuint(mad(asfloat(v15), asfloat(v37), asfloat(v20))); // 5808
        }
        s69 = s20 & 0x2u; // 580c
        scc = s69 != 0u; // 580c
        v37 = uint(int(asfloat(v24))); // 5820
        v38 = uint(int(asfloat(v30))); // 5824
        v14 = 0x0u; // 5828
        v18 = asuint(mul_leg(asfloat(v25), asfloat(v32))); // 5834
        v13 = 0x3fu & v37; // 5838
        v15 = 0x3fu & v38; // 583c
        m0 = (0.0f < asfloat(v39)); // 5840
        vcc = (0x0u == v23); // 5848
        v39 = asuint(mul_leg(asfloat(v25), asfloat(v33))); // 584c
        v34 = asuint(mul_leg(asfloat(v25), asfloat(v34))); // 5850
        s58 = buf(e_0_140).Load(b_0_140 + 1520u); // 5858
        v13 = asuint(tex_array(e_0_5e0).Load(int4(int3(v13, v15, v14), 0)).x); // 5860
        s2 = s58 & 0x3fu; // 5870
        scc = s2 != 0u; // 5870
        v15 = asuint(float(s2 & 0xffu)); // 5874
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s56 = t.x; s57 = t.y; } // 5878
        s2 = buf(e_1_e0).Load(b_1_e0 + 452u); // 5880
        scc = s2 != 0x0u; // 588c
        m78 = scc; // 5890
        scc = s56 != 0x0u; // 5894
        m72 = scc; // 5898
        m2 = (vcc && m0); // 589c
        v13 = asuint(mad(0.618034f, asfloat(v15), asfloat(v13))); // 58a4
        v24 = asuint(fract(asfloat(v13))); // 58ac
        v13 = asuint(trunc(asfloat(v24))); // 58b0
        v13 = asuint((asfloat(v24) - asfloat(v13))); // 58b4
        v36 = asuint(sin_turns(asfloat(v13))); // 58b8
        v32 = asuint(cos_turns(asfloat(v13))); // 58bc
        v13 = v14; // 58c0
        cnd = m2; // 58c4
        m2 = true; // 58c4
        if (cnd)
        {
            v13 = buf(e_0_260).Load(at(b_0_260, v31 * 48u + 12u)); // 58e0
            v13 = v13 >> (0x10u & 31u); // 58ec
            v13 = buf(e_0_60).Load(at(b_0_60, v13 * 32u + 24u)); // 58f0
            v14 = 0x300000u & v13; // 58fc
            v13 = (v13 >> 20u) & 0x1u; // 5904
            vcc = (0x200000u == v14); // 590c
            v14 = vcc ? 0x1u : 0x0u; // 5914
        }
        m2 = (0x0u != v13); // 5928
        v30 = 0x0u; // 5930
        v13 = 0x3f800000u; // 5934
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 593c
        scc = s8 != 0x0u; // 5948
        g9t = !scc;
        g9f = scc;
    }
    if (g9t)
    {
        v26 = v30; // 6b60
        v15 = v13; // 6b64
        v14 = v13; // 6b68
        v38 = 0x0u; // 6b6c
    }
    if (g9f)
    {
        v13 = asuint(mul_leg(asfloat(v7), asfloat(v26))); // 5958
        v15 = asuint((asfloat(s88) * 0.5f)); // 595c
        v26 = asuint((asfloat(s88) * -0.5f)); // 5964
        vcc = (0x6u != v29); // 596c
        v30 = asuint(mad((-asfloat(s67)), asfloat(v24), 0.5f)); // 5970
        v13 = asuint(mad(asfloat(v6), (-asfloat(v28)), (-asfloat(v13)))); // 5978
        m14 = (0x0u != v14); // 5980
        v13 = asuint(mad((-asfloat(v5)), asfloat(v27), asfloat(v13))); // 5988
        v27 = asuint((min(abs(asfloat(v35)), asfloat(v15)) * 0.5f)); // 5990
        v13 = asuint(mul_leg(asfloat(v13), asfloat(v35))); // 5998
        v29 = vcc ? v27 : 0x0u; // 599c
        vcc = m78; // 59a0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 59a8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 59a8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s60 = t.x; s61 = t.y; s62 = t.z; s63 = t.w; } // 59b0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 59b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 59b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 59b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 59b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 59c4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 59c4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 59c4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 59c4
        v15 = asuint(med3(asfloat(v13), asfloat(v26), asfloat(v15))); // 59cc
        v29 = asuint(mad(1.5f, abs(asfloat(v15)), asfloat(v29))); // 59d4
        v28 = s48; // 59e0
        v33 = asuint((0.25f * asfloat(s63))); // 59e4
        v14 = asuint(mad(asfloat(s48), (-asfloat(s62)), asfloat(v30))); // 59f0
        v26 = asuint(mad(asfloat(s16), asfloat(v18), asfloat(s32))); // 59fc
        v27 = asuint(mad(asfloat(s17), asfloat(v39), asfloat(s33))); // 5a04
        v15 = asuint(mad(asfloat(s49), (-asfloat(s62)), asfloat(v30))); // 5a0c
        v35 = asuint(mad(asfloat(s50), (-asfloat(s62)), asfloat(v30))); // 5a14
        v30 = asuint(mad(asfloat(s18), asfloat(v34), asfloat(s34))); // 5a1c
        v13 = asuint(max(abs(asfloat(v26)), abs(asfloat(v27)))); // 5a24
        if (vcc)
        {
            v31 = asuint((-0.5f + asfloat(v30))); // 5a30
            v31 = asuint((-0.4f + abs(asfloat(v31)))); // 5a34
            v31 = asuint(max(0.0f, asfloat(v31))); // 5a40
            v31 = asuint((5.0000005f * asfloat(v31))); // 5a44
            v13 = asuint(max(asfloat(v31), asfloat(v13))); // 5a4c
        }
        v43 = 0x8u; // 5a50
        m12 = true; // 5a54
        if (asfloat(v13) < asfloat(v14))
        {
            v14 = 0xffffffffu; // 5a68
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 5a70
            scc = s8 != 0x3f800000u; // 5a7c
            if (scc)
            {
                v14 = uint(asfloat(s68)); // 5a84
                v14 = v14 * v38; // 5a90
                v14 = v14 + v37; // 5a98
                v31 = v14 >> (0x5u & 31u); // 5a9c
                v14 = 0x1u << (v14 & 31u); // 5aa0
                v31 = buf(e_0_220).Load(at(b_0_220, v31 * 4u + 0u)); // 5aac
                v14 = v14 & v31; // 5ab8
                vcc = (0x0u != v14); // 5abc
                v14 = vcc ? 0xffffffffu : 0x0u; // 5ac0
            }
            vcc = (0xffffffffu == v14); // 5ac8
            v43 = vcc ? 0x9u : 0x8u; // 5acc
        }
        v45 = asuint(mad(asfloat(s20), asfloat(v18), asfloat(s36))); // 5ad8
        v46 = asuint(mad(asfloat(s21), asfloat(v39), asfloat(s37))); // 5ae0
        v31 = asuint(mad(asfloat(s22), asfloat(v34), asfloat(s38))); // 5ae8
        vcc = m78; // 5af0
        v14 = asuint(max(abs(asfloat(v45)), abs(asfloat(v46)))); // 5af4
        if (vcc)
        {
            v44 = asuint((-0.5f + asfloat(v31))); // 5b00
            v44 = asuint((-0.4f + abs(asfloat(v44)))); // 5b04
            v44 = asuint(max(0.0f, asfloat(v44))); // 5b10
            v44 = asuint((5.0000005f * asfloat(v44))); // 5b14
            v14 = asuint(max(asfloat(v44), asfloat(v14))); // 5b1c
        }
        v48 = asuint(mad(asfloat(s25), asfloat(v39), asfloat(s41))); // 5b20
        v47 = asuint(mad(asfloat(s24), asfloat(v18), asfloat(s40))); // 5b28
        vcc = (asfloat(v14) < asfloat(v15)); // 5b30
        v44 = 0x2u | v43; // 5b34
        v15 = asuint(max(abs(asfloat(v47)), abs(asfloat(v48)))); // 5b38
        v50 = vcc ? v44 : v43; // 5b40
        v43 = asuint(mad(asfloat(s26), asfloat(v34), asfloat(s42))); // 5b44
        vcc = m78; // 5b4c
        if (vcc)
        {
            v44 = asuint((-0.5f + asfloat(v43))); // 5b54
            v44 = asuint((-0.4f + abs(asfloat(v44)))); // 5b58
            v44 = asuint(max(0.0f, asfloat(v44))); // 5b64
            v44 = asuint((5.0000005f * asfloat(v44))); // 5b68
            v15 = asuint(max(asfloat(v44), asfloat(v15))); // 5b70
        }
        v44 = s46; // 5b74
        v49 = asuint(mad(asfloat(s29), asfloat(v39), asfloat(s45))); // 5b78
        v39 = asuint(mad(asfloat(s28), asfloat(v18), asfloat(s44))); // 5b80
        v51 = 0x4u | v50; // 5b88
        vcc = (asfloat(v15) < asfloat(v35)); // 5b8c
        v44 = asuint(mad(asfloat(s30), asfloat(v34), asfloat(v44))); // 5b90
        v18 = asuint(max(abs(asfloat(v39)), abs(asfloat(v49)))); // 5b94
        v35 = vcc ? v51 : v50; // 5b9c
        vcc = m78; // 5ba0
        if (vcc)
        {
            v34 = asuint((-0.5f + asfloat(v44))); // 5ba8
            v34 = asuint((-0.4f + abs(asfloat(v34)))); // 5bac
            v34 = asuint(max(0.0f, asfloat(v34))); // 5bb8
            v34 = asuint((5.0000005f * asfloat(v34))); // 5bbc
            v18 = asuint(max(asfloat(v34), asfloat(v18))); // 5bc4
        }
        v50 = firstbitlow(v35); // 5bc8
        s43 = 0x0u; // 5be4
        vcc = (0x1u == v50); // 5be8
        m12 = (0x2u == v50); // 5bec
        v34 = asuint(float(int(v50))); // 5bf4
        m10 = (0x3u == v50); // 5bf8
        s42 = 0x14500000u; // 5c00
        v27 = vcc ? v46 : v27; // 5c08
        v26 = vcc ? v45 : v26; // 5c0c
        v35 = asuint((0.5f + asfloat(v34))); // 5c10
        s41 = 0xc00000u; // 5c14
        s40 = 0x92u; // 5c1c
        v27 = m12 ? v48 : v27; // 5c20
        v26 = m12 ? v47 : v26; // 5c28
        v48 = asuint((-35.0f + asfloat(v25))); // 5c30
        v34 = asuint((asfloat(v34) + asfloat(v34))); // 5c38
        v52 = asuint((1.0f / asfloat(s60))); // 5c3c
        v27 = m10 ? v49 : v27; // 5c40
        v26 = m10 ? v39 : v26; // 5c48
        v48 = asuint(saturate((-0.05f * asfloat(v48)))); // 5c50
        v30 = vcc ? v31 : v30; // 5c5c
        v27 = asuint((asfloat(v35) + asfloat(v27))); // 5c60
        v26 = asuint((0.5f + asfloat(v26))); // 5c64
        v35 = 0x9u + v50; // 5c68
        v34 = asuint(mad(asfloat(v34), asfloat(v48), 1.0f)); // 5c6c
        v30 = m12 ? v43 : v30; // 5c74
        v27 = asuint((0.25f * asfloat(v27))); // 5c7c
        v35 = buf(e_1_e0).Load(at(b_1_e0, v35 * 16u + 8u)); // 5c88
        v31 = asuint((1.0f / asfloat(v34))); // 5c90
        v30 = m10 ? v44 : v30; // 5c94
        { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v26), asfloat(v27)), 0.0f); v45 = asuint(t.x); v46 = asuint(t.y); v47 = asuint(t.z); } // 5c9c
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5cb4
        v44 = asuint(mul_leg(asfloat(v31), asfloat(v29))); // 5cbc
        s32 = buf(e_1_120).Load(b_1_120 + 292u); // 5cc4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5ccc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 5ccc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 5cd4
        v39 = asuint(mul_leg(asfloat(s17), asfloat(v7))); // 5cdc
        v39 = asuint(mad(asfloat(s16), asfloat(v6), asfloat(v39))); // 5ce0
        v39 = asuint(mad(asfloat(s18), asfloat(v5), asfloat(v39))); // 5ce4
        v49 = s25; // 5cec
        v51 = s21; // 5cf0
        v49 = vcc ? v49 : s24; // 5cf4
        v48 = vcc ? v51 : s20; // 5cf8
        v51 = s29; // 5cfc
        v34 = vcc ? v51 : s28; // 5d00
        v43 = m12 ? s30 : v34; // 5d04
        v31 = m10 ? s31 : v43; // 5d0c
        v43 = v24; // 5d14
        v30 = asuint(mad((-asfloat(v44)), asfloat(v35), asfloat(v30))); // 5d1c
        m8 = (1.0f == asfloat(v46)); // 5d28
        m16 = (1.0f == asfloat(v45)); // 5d30
        v45 = m12 ? s26 : v49; // 5d38
        v46 = m12 ? s22 : v48; // 5d40
        v48 = asuint(saturate((asfloat(v39) + 1.0f))); // 5d48
        m18 = (1.0f == asfloat(v47)); // 5d50
        m8 = (m16 && m8); // 5d58
        v45 = m10 ? s27 : v45; // 5d5c
        v34 = m10 ? s23 : v46; // 5d64
        v46 = asuint(mul_leg(asfloat(v48), asfloat(v52))); // 5d6c
        m8 = (m18 && m8); // 5d70
        m16 = m8; // 5d74
        m8 = (0.0f < asfloat(v39)); // 5d78
        m16 = !m16; // 5d80
        v45 = asuint(mad(asfloat(v46), asfloat(v45), asfloat(v34))); // 5d84
    }
    // 5d8c: whether some lane of the console wave has the bit
    if (g9f && m16) wave_words[2u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g9f) scc = wave_words[2u + own * WORDS] != 0u;
    if (g9f)
    {
        s18 = scc ? 0x0u : 0x1u; // 5d90
        m16 = (0x0u == v50); // 5d94
        scc = s32 != 0x0u; // 5d9c
        v29 = v34; // 5da0
        v31 = asuint(min(asfloat(v45), asfloat(v31))); // 5da4
        m42 = (s18 != 0x0u); // 5da8
        m40 = scc; // 5db0
        m14 = (m14 && m8); // 5db4
        m14 = (m16 && m14); // 5db8
        cnd = m14; // 5dbc
        m14 = true; // 5dbc
        if (cnd)
        {
            v29 = asuint((1.0f - abs(asfloat(v39)))); // 5dc0
            v29 = asuint(mad(7.0f, asfloat(v29), 2.0f)); // 5dc8
            v43 = asuint((asfloat(v29) + asfloat(v24))); // 5dd4
            v29 = asuint(mul_leg(asfloat(v29), asfloat(v34))); // 5dd8
        }
        v29 = asuint((asfloat(v30) - asfloat(v29))); // 5df0
        v30 = asuint((1.0f - asfloat(v20))); // 5df4
        v29 = asuint(mad((-asfloat(v31)), asfloat(v43), asfloat(v29))); // 5df8
        v30 = asuint(saturate((1.3333334f * asfloat(v30)))); // 5e00
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5e10
        s44 = buf(e_0_860).Load(b_0_860 + 1852u); // 5e18
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 5e20
        v31 = asuint((asfloat(v42) - asfloat(s18))); // 5e2c
        s18 = s44 & 0x3u; // 5e30
        scc = s18 != 0u; // 5e30
        scc = s18 != 0x0u; // 5e34
        m14 = (asfloat(s31) > asfloat(v31)); // 5e38
        m18 = scc; // 5e40
        m14 = (m14 && m18); // 5e44
        cnd = m14; // 5e48
        m14 = true; // 5e48
        if (cnd)
        {
            v42 = s30; // 5e58
            v44 = s29; // 5e5c
            v46 = s28; // 5e60
            s18 = s44 & 0x8u; // 5e64
            scc = s18 != 0u; // 5e64
            scc = s18 != 0x0u; // 5e68
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 5e70
            v39 = s34; // 5e7c
            v43 = s33; // 5e80
            v45 = s32; // 5e84
            if (scc)
            {
                v43 = asuint((asfloat(v40) - asfloat(s16))); // 5e8c
                v44 = asuint((asfloat(v41) - asfloat(s17))); // 5e90
                s92 = 0x92u; // 5e9c
                s93 = 0xc00000u; // 5ea0
                s94 = 0x14500000u; // 5ea8
                s95 = 0x0u; // 5eb0
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5eb8
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5eb8
                v41 = asuint((asfloat(s22) * 0.5f)); // 5ec4
                v42 = asuint((asfloat(s23) * 0.5f)); // 5ecc
                v45 = asuint(mad(-0.5f, asfloat(s22), asfloat(v43))); // 5ed4
                v46 = asuint(mad(-0.5f, asfloat(s23), asfloat(v44))); // 5edc
                v39 = asuint((1.0f / asfloat(s22))); // 5ee4
                v45 = asuint((asfloat(v45) - asfloat(s20))); // 5ee8
                v46 = asuint((asfloat(v46) - asfloat(s21))); // 5eec
                v41 = asuint((1.0f / asfloat(v41))); // 5ef0
                v42 = asuint((1.0f / asfloat(v42))); // 5ef4
                v41 = asuint(saturate(mul_leg(abs(asfloat(v45)), asfloat(v41)))); // 5ef8
                v40 = asuint((1.0f / asfloat(s23))); // 5f00
                v42 = asuint(saturate(mul_leg(abs(asfloat(v46)), asfloat(v42)))); // 5f04
                v45 = asuint((1.0f / asfloat(s18))); // 5f0c
                v47 = asuint(max(asfloat(v41), asfloat(v42))); // 5f10
                v41 = asuint((asfloat(v43) - asfloat(s20))); // 5f14
                v42 = asuint((asfloat(v44) - asfloat(s21))); // 5f18
                v43 = asuint((asfloat(v43) - asfloat(s16))); // 5f24
                v46 = asuint((1.0f / asfloat(s19))); // 5f28
                v48 = asuint(mul_leg(asfloat(v41), asfloat(v39))); // 5f2c
                v49 = asuint(mad((-asfloat(v42)), asfloat(v40), 1.0f)); // 5f30
                v44 = asuint((asfloat(v44) - asfloat(s17))); // 5f38
                v50 = asuint(mul_leg(asfloat(v43), asfloat(v45))); // 5f3c
                v47 = asuint((-0.8f + asfloat(v47))); // 5f40
                v51 = asuint(mad((-asfloat(v44)), asfloat(v46), 1.0f)); // 5f48
                v47 = asuint(saturate((5.0000005f * asfloat(v47)))); // 5f50
                v52 = asuint(mad(-2.0f, asfloat(v47), 3.0f)); // 5f5c
                v47 = asuint((asfloat(v47) * asfloat(v47))); // 5f64
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v48), asfloat(v49)), 0.0f); v39 = asuint(t.x); v40 = asuint(t.y); v41 = asuint(t.z); v42 = asuint(t.w); } // 5f6c
                v47 = asuint(mul_leg(asfloat(v47), asfloat(v52))); // 5f84
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v51)), 0.0f); v43 = asuint(t.x); v44 = asuint(t.y); v45 = asuint(t.z); v46 = asuint(t.w); } // 5f8c
                v43 = asuint((asfloat(v43) - asfloat(v39))); // 5fa8
                v44 = asuint((asfloat(v44) - asfloat(v40))); // 5fac
                v45 = asuint((asfloat(v45) - asfloat(v41))); // 5fb0
                v46 = asuint((asfloat(v46) - asfloat(v42))); // 5fb4
                v52 = asuint(mad(asfloat(v47), asfloat(v43), asfloat(v39))); // 5fb8
                v53 = asuint(mad(asfloat(v47), asfloat(v44), asfloat(v40))); // 5fc0
                v54 = asuint(mad(asfloat(v47), asfloat(v45), asfloat(v41))); // 5fc8
                v55 = asuint(mad(asfloat(v47), asfloat(v46), asfloat(v42))); // 5fd0
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v48), asfloat(v49)), 0.0f); v39 = asuint(t.x); v40 = asuint(t.y); v41 = asuint(t.z); v42 = asuint(t.w); } // 5fdc
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v51)), 0.0f); v43 = asuint(t.x); v44 = asuint(t.y); v45 = asuint(t.z); v46 = asuint(t.w); } // 5ff8
                v44 = asuint((asfloat(v44) - asfloat(v40))); // 6008
                v45 = asuint((asfloat(v45) - asfloat(v41))); // 600c
                v46 = asuint((asfloat(v46) - asfloat(v42))); // 6010
                v43 = asuint((asfloat(v43) - asfloat(v39))); // 6014
                v40 = asuint(mad(asfloat(v47), asfloat(v44), asfloat(v40))); // 6018
                v41 = asuint(mad(asfloat(v47), asfloat(v45), asfloat(v41))); // 601c
                v42 = asuint(mad(asfloat(v47), asfloat(v46), asfloat(v42))); // 6020
                v48 = asuint(mad(asfloat(v47), asfloat(v43), asfloat(v39))); // 6024
                v45 = asuint(mul_leg(asfloat(v52), asfloat(v55))); // 602c
                v43 = asuint(mul_leg(asfloat(v53), asfloat(v55))); // 6030
                v39 = asuint(mul_leg(asfloat(v54), asfloat(v55))); // 6034
                v44 = asuint(mul_leg(asfloat(v40), asfloat(v42))); // 6038
                v46 = asuint(mul_leg(asfloat(v48), asfloat(v42))); // 603c
                v42 = asuint(mul_leg(asfloat(v41), asfloat(v42))); // 6040
            }
            s16 = s44 & 0x28u; // 6044
            scc = s16 != 0u; // 6044
            scc = s16 == 0x28u; // 6048
            if (scc)
            {
                v45 = asuint(mul_leg(asfloat(s32), asfloat(v45))); // 6050
                v43 = asuint(mul_leg(asfloat(s33), asfloat(v43))); // 6054
                v39 = asuint(mul_leg(asfloat(s34), asfloat(v39))); // 6058
                v46 = asuint(mul_leg(asfloat(s28), asfloat(v46))); // 605c
                v44 = asuint(mul_leg(asfloat(s29), asfloat(v44))); // 6060
                v42 = asuint(mul_leg(asfloat(s30), asfloat(v42))); // 6064
            }
            s16 = s44 & 0x10u; // 6068
            scc = s16 != 0u; // 6068
            scc = s16 != 0x0u; // 606c
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6080
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 6080
                v40 = asuint((asfloat(s16) - asfloat(v45))); // 608c
                v41 = asuint((asfloat(s17) - asfloat(v43))); // 6090
                v47 = asuint((asfloat(s18) - asfloat(v39))); // 6094
                v48 = asuint((asfloat(s20) - asfloat(v46))); // 6098
                v49 = asuint((asfloat(s21) - asfloat(v44))); // 609c
                v50 = asuint((asfloat(s22) - asfloat(v42))); // 60a0
                v45 = asuint(mad(asfloat(s19), asfloat(v40), asfloat(v45))); // 60a4
                v43 = asuint(mad(asfloat(s19), asfloat(v41), asfloat(v43))); // 60a8
                v39 = asuint(mad(asfloat(s19), asfloat(v47), asfloat(v39))); // 60ac
                v46 = asuint(mad(asfloat(s19), asfloat(v48), asfloat(v46))); // 60b0
                v44 = asuint(mad(asfloat(s19), asfloat(v49), asfloat(v44))); // 60b4
                v42 = asuint(mad(asfloat(s19), asfloat(v50), asfloat(v42))); // 60b8
            }
            v40 = asuint(max(0.0001f, (-asfloat(s66)))); // 60c4
            v41 = asuint(max(asfloat(v46), asfloat(v45))); // 60d0
            v43 = asuint(max(asfloat(v44), asfloat(v43))); // 60d4
            v39 = asuint(max(asfloat(v42), asfloat(v39))); // 60d8
            v31 = asuint((asfloat(s31) - asfloat(v31))); // 60dc
            v40 = asuint((1.0f / asfloat(v40))); // 60e0
            v41 = asuint((asfloat(v43) + asfloat(v41))); // 60e4
            v39 = asuint((asfloat(v41) + asfloat(v39))); // 60e8
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v40))); // 60ec
            v39 = asuint((-1.442695f * asfloat(v39))); // 60f0
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 60fc
            v31 = asuint(max(0.0f, asfloat(v31))); // 6104
            v31 = asuint(mul_leg(asfloat(v39), asfloat(v31))); // 6108
            v31 = asuint(mul_leg(asfloat(s16), asfloat(v31))); // 6110
            v31 = asuint(exp2(asfloat(v31))); // 6114
            v31 = asuint((1.0f - asfloat(v31))); // 6118
            v30 = asuint(max(asfloat(v30), asfloat(v31))); // 611c
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 612c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 612c
        v30 = asuint(saturate(asfloat(v30))); // 6134
        v40 = 0x8u & v8; // 613c
        v39 = 0x3f800000u; // 6140
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 6148
        v28 = vcc ? s21 : v28; // 6150
        v31 = asuint(mad(asfloat(s17), asfloat(v30), asfloat(s16))); // 6158
        m20 = true; // 6160
        v28 = m12 ? s22 : v28; // 6164
        v30 = m10 ? s23 : v28; // 616c
        v28 = s24; // 6178
        v28 = vcc ? s25 : v28; // 617c
        v28 = m12 ? s26 : v28; // 6184
        v28 = m10 ? s27 : v28; // 618c
        v31 = asuint(mul_leg(asfloat(v31), asfloat(v28))); // 6194
        if (0x0u == v40)
        {
            v39 = asuint(tex(e_0_760).Load(int3(int2(v37, v38), 0)).x); // 61b0
        }
        v28 = 0x0u; // 61c0
        m20 = true; // 61c4
        if (0.0f < asfloat(v39))
        {
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 61d4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 61d4
            v28 = asuint((asfloat(s14) + -1.0f)); // 61e0
            v28 = asuint(mad(asfloat(v28), asfloat(v39), 1.0f)); // 61e8
            v30 = asuint(mul_leg(asfloat(v28), asfloat(v30))); // 61f0
            v28 = v39; // 61f4
        }
        vcc = m42; // 61fc
        if (!vcc)
        {
            v38 = asuint((asfloat(v36) + asfloat(v36))); // 6b7c
            v35 = asuint((0.25f * asfloat(v36))); // 6b80
            v37 = asuint((0.5f * asfloat(v32))); // 6b88
            v41 = asuint(mad(asfloat(s62), (-asfloat(v32)), asfloat(v26))); // 6b8c
            s23 = 0x0u; // 6b94
            v38 = asuint(mad(asfloat(s62), asfloat(v38), asfloat(v26))); // 6b98
            v40 = asuint(mad(asfloat(s63), asfloat(v35), asfloat(v27))); // 6ba0
            v39 = asuint(mad(asfloat(s63), asfloat(v37), asfloat(v27))); // 6ba8
            v35 = asuint((-0.125f * asfloat(v32))); // 6bb0
            v37 = asuint((0.5f * asfloat(v36))); // 6bb8
            s22 = 0x18500000u; // 6bbc
            s21 = 0xc00000u; // 6bc4
            s20 = 0x3092u; // 6bcc
            v43 = asuint(mad(asfloat(s63), asfloat(v35), asfloat(v27))); // 6bd0
            v42 = asuint(mad(asfloat(s62), asfloat(v37), asfloat(v26))); // 6bd8
            v46 = 0x3f800000u; // 6be0
            m10 = !m8; // 6be4
            v35 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v41), asfloat(v40)), asfloat(v29))); // 6bec
            v37 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v38), asfloat(v39)), asfloat(v29))); // 6bf8
            v44 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v42), asfloat(v43)), asfloat(v29))); // 6c04
            v45 = v46; // 6c10
            v47 = v46; // 6c14
            v35 = asuint((asfloat(v37) + asfloat(v35))); // 6c1c
            v37 = 0x0u; // 6c20
            v44 = asuint((asfloat(v35) + asfloat(v44))); // 6c28
            v35 = asuint((0.33333334f * asfloat(v44))); // 6c2c
            vcc = (0.0001f <= asfloat(v35)); // 6c34
            m10 = (m10 || vcc); // 6c3c
            m46 = true; // 6c40
            if (m10)
            {
                v45 = asuint(mul_leg(asfloat(v30), asfloat(v36))); // 6c48
                v37 = asuint(mul_leg(asfloat(v30), asfloat(v32))); // 6c4c
                v46 = asuint((mad(asfloat(v28), 0.5f, 0.5f) * 2.0f)); // 6c50
                v32 = asuint(mul_leg(asfloat(s62), asfloat(v45))); // 6c68
                v36 = asuint(mul_leg(asfloat(v37), asfloat(v33))); // 6c6c
                v37 = asuint(mul_leg(asfloat(s62), asfloat(v37))); // 6c70
                v33 = asuint(mul_leg(asfloat(v45), asfloat(v33))); // 6c74
                v46 = asuint(mul_leg(asfloat(v30), asfloat(v46))); // 6c78
                v45 = asuint((0.9659258f * asfloat(v32))); // 6c7c
                v47 = asuint((0.9659258f * asfloat(v36))); // 6c84
                v48 = v26; // 6c8c
                v49 = v27; // 6c90
                v34 = asuint(mul_leg(asfloat(v46), asfloat(v34))); // 6c94
                v45 = asuint(mad(0.25881907f, asfloat(v37), (-asfloat(v45)))); // 6c98
                v47 = asuint(mad(0.25881907f, asfloat(v33), asfloat(v47))); // 6ca4
                v46 = asuint((0.70710665f * asfloat(v37))); // 6cac
                v51 = asuint((0.25881916f * asfloat(v32))); // 6cb4
                s60 = 0x92u; // 6cbc
                v48 = asuint(mad(0.044194173f, asfloat(v45), asfloat(v48))); // 6cc0
                v49 = asuint(mad(0.044194173f, asfloat(v47), asfloat(v49))); // 6cc8
                v45 = asuint(mad(0.7071069f, asfloat(v32), (-asfloat(v46)))); // 6cd0
                v46 = asuint((0.70710665f * asfloat(v33))); // 6cdc
                v47 = v26; // 6ce4
                s61 = 0xc00000u; // 6ce8
                s62 = 0x14000000u; // 6cf0
                s63 = 0x0u; // 6cf4
                v46 = asuint(mad(-0.7071069f, asfloat(v36), (-asfloat(v46)))); // 6cf8
                v50 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v49)), 0.0f).x); // 6d08
                v48 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v49)), 0.0f).x); // 6d14
                v47 = asuint(mad(0.095090725f, asfloat(v45), asfloat(v47))); // 6d20
                v45 = v27; // 6d28
                v49 = asuint(mad(0.9659258f, asfloat(v37), (-asfloat(v51)))); // 6d2c
                v51 = asuint((0.25881916f * asfloat(v36))); // 6d38
                v52 = v26; // 6d40
                v53 = v27; // 6d44
                v45 = asuint(mad(0.095090725f, asfloat(v46), asfloat(v45))); // 6d48
                v46 = v27; // 6d50
                v51 = asuint(mad(0.9659258f, asfloat(v33), asfloat(v51))); // 6d54
                v52 = asuint(mad(0.157518f, asfloat(v49), asfloat(v52))); // 6d5c
                v49 = asuint((0.9659257f * asfloat(v37))); // 6d64
                v54 = v26; // 6d6c
                v55 = v27; // 6d70
                v46 = asuint(mad(0.157518f, asfloat(v51), asfloat(v46))); // 6d74
                v51 = v26; // 6d7c
                v49 = asuint(mad(-0.25881943f, asfloat(v32), (-asfloat(v49)))); // 6d80
                v56 = v26; // 6d8c
                v57 = v27; // 6d90
                v58 = v26; // 6d94
                v59 = v27; // 6d98
                v51 = asuint(mad(0.22963966f, asfloat(v49), asfloat(v51))); // 6d9c
                v49 = asuint((0.9659257f * asfloat(v33))); // 6da4
                v60 = v26; // 6dac
                v61 = v27; // 6db0
                v62 = v26; // 6db4
                v63 = v27; // 6db8
                v49 = asuint(mad(0.25881943f, asfloat(v36), (-asfloat(v49)))); // 6dbc
                v64 = v26; // 6dc8
                v65 = v27; // 6dcc
                v66 = v26; // 6dd0
                v67 = v27; // 6dd4
                v53 = asuint(mad(0.22963966f, asfloat(v49), asfloat(v53))); // 6dd8
                v49 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v45)), 0.0f).x); // 6de0
                v45 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v45)), 0.0f).x); // 6dec
                v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v46)), 0.0f).x); // 6df8
                v46 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v46)), 0.0f).x); // 6e04
                v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v53)), 0.0f).x); // 6e10
                v51 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v53)), 0.0f).x); // 6e1c
                v53 = asuint((0.70710677f * asfloat(v32))); // 6e28
                v68 = v26; // 6e30
                v69 = v29; // 6e34
                v70 = v29; // 6e38
                v71 = v29; // 6e3c
                v53 = asuint(mad(0.7071068f, asfloat(v37), asfloat(v53))); // 6e40
                v72 = v29; // 6e48
                v73 = v29; // 6e4c
                v74 = v29; // 6e50
                v75 = v29; // 6e54
                v54 = asuint(mad(0.31029314f, asfloat(v53), asfloat(v54))); // 6e58
                v53 = asuint((0.70710677f * asfloat(v36))); // 6e60
                v76 = v29; // 6e68
                v77 = v29; // 6e6c
                v78 = v29; // 6e70
                v79 = v29; // 6e74
                v53 = asuint(mad(0.7071068f, asfloat(v33), (-asfloat(v53)))); // 6e78
                v69 = asuint(mad(-0.095090725f, asfloat(v34), asfloat(v69))); // 6e84
                v70 = asuint(mad(-0.157518f, asfloat(v34), asfloat(v70))); // 6e8c
                v71 = asuint(mad(-0.22963966f, asfloat(v34), asfloat(v71))); // 6e94
                v72 = asuint(mad(-0.31029314f, asfloat(v34), asfloat(v72))); // 6e9c
                v55 = asuint(mad(0.31029314f, asfloat(v53), asfloat(v55))); // 6ea4
                v53 = asuint((0.2588195f * asfloat(v37))); // 6eac
                v73 = asuint(mad(-0.3986559f, asfloat(v34), asfloat(v73))); // 6eb4
                v74 = asuint(mad(-0.49410588f, asfloat(v34), asfloat(v74))); // 6ebc
                v75 = asuint(mad(-0.5961513f, asfloat(v34), asfloat(v75))); // 6ec4
                v76 = asuint(mad(-0.7043906f, asfloat(v34), asfloat(v76))); // 6ecc
                v53 = asuint(mad(-0.9659257f, asfloat(v32), (-asfloat(v53)))); // 6ed4
                v77 = asuint(mad(-0.8184876f, asfloat(v34), asfloat(v77))); // 6ee0
                v78 = asuint(mad(-0.9381556f, asfloat(v34), asfloat(v78))); // 6ee8
                v79 = asuint(mad(-1.0631465f, asfloat(v34), asfloat(v79))); // 6ef0
                v80 = v27; // 6ef8
                v56 = asuint(mad(0.3986559f, asfloat(v53), asfloat(v56))); // 6efc
                v53 = asuint((0.2588195f * asfloat(v33))); // 6f04
                v44 = asuint((0.00032552084f * asfloat(v44))); // 6f0c
                v53 = asuint(mad(0.9659257f, asfloat(v36), (-asfloat(v53)))); // 6f14
                v44 = m8 ? 0x3a800000u : v44; // 6f20
                v57 = asuint(mad(0.3986559f, asfloat(v53), asfloat(v57))); // 6f2c
                v53 = asuint((0.25881726f * asfloat(v37))); // 6f34
                v53 = asuint(mad(0.9659263f, asfloat(v32), (-asfloat(v53)))); // 6f3c
                v58 = asuint(mad(0.49410588f, asfloat(v53), asfloat(v58))); // 6f48
                v53 = asuint((0.25881726f * asfloat(v33))); // 6f50
                v53 = asuint(mad(-0.9659263f, asfloat(v36), (-asfloat(v53)))); // 6f58
                v59 = asuint(mad(0.49410588f, asfloat(v53), asfloat(v59))); // 6f64
                v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // 6f6c
                v54 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // 6f78
                v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 6f84
                v56 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 6f90
                v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 6f9c
                v58 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 6fa8
                v59 = asuint((0.70710707f * asfloat(v32))); // 6fb4
                v59 = asuint(mad(0.70710653f, asfloat(v37), (-asfloat(v59)))); // 6fbc
                v60 = asuint(mad(0.5961513f, asfloat(v59), asfloat(v60))); // 6fc8
                v59 = asuint((0.70710707f * asfloat(v36))); // 6fd0
                v59 = asuint(mad(0.70710653f, asfloat(v33), asfloat(v59))); // 6fd8
                v61 = asuint(mad(0.5961513f, asfloat(v59), asfloat(v61))); // 6fe0
                v59 = asuint((0.96592563f * asfloat(v37))); // 6fe8
                v59 = asuint(mad(0.25881982f, asfloat(v32), (-asfloat(v59)))); // 6ff0
                v62 = asuint(mad(0.7043906f, asfloat(v59), asfloat(v62))); // 6ffc
                v59 = asuint((0.96592563f * asfloat(v33))); // 7004
                v59 = asuint(mad(-0.25881982f, asfloat(v36), (-asfloat(v59)))); // 700c
                v63 = asuint(mad(0.7043906f, asfloat(v59), asfloat(v63))); // 7018
                v59 = asuint((0.258816f * asfloat(v32))); // 7020
                v59 = asuint(mad(0.96592665f, asfloat(v37), asfloat(v59))); // 7028
                v64 = asuint(mad(0.8184876f, asfloat(v59), asfloat(v64))); // 7030
                v59 = asuint((0.258816f * asfloat(v36))); // 7038
                v59 = asuint(mad(0.96592665f, asfloat(v33), (-asfloat(v59)))); // 7040
                v65 = asuint(mad(0.8184876f, asfloat(v59), asfloat(v65))); // 704c
                v59 = asuint((0.70710796f * asfloat(v37))); // 7054
                v59 = asuint(mad(-0.70710564f, asfloat(v32), (-asfloat(v59)))); // 705c
                v66 = asuint(mad(0.9381556f, asfloat(v59), asfloat(v66))); // 7068
                v59 = asuint((0.70710796f * asfloat(v33))); // 7070
                v59 = asuint(mad(0.70710564f, asfloat(v36), (-asfloat(v59)))); // 7078
                v67 = asuint(mad(0.9381556f, asfloat(v59), asfloat(v67))); // 7084
                v59 = asuint((0.96592575f * asfloat(v32))); // 708c
                v59 = asuint(mad(0.25881922f, asfloat(v37), asfloat(v59))); // 7094
                v68 = asuint(mad(1.0631465f, asfloat(v59), asfloat(v68))); // 709c
                v59 = v29; // 70a4
                v59 = asuint(mad(-0.044194173f, asfloat(v34), asfloat(v59))); // 70a8
                v34 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 70b0
                v60 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 70bc
                v61 = asuint((0.96592575f * asfloat(v36))); // 70c8
                v61 = asuint(mad(0.25881922f, asfloat(v33), (-asfloat(v61)))); // 70d0
                v80 = asuint(mad(1.0631465f, asfloat(v61), asfloat(v80))); // 70dc
                v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 70e4
                v62 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 70f0
                v63 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // 70fc
                v64 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // 7108
                v65 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // 7114
                v66 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // 7120
                v67 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v80)), 0.0f).x); // 712c
                v68 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v80)), 0.0f).x); // 7138
                m30 = (asfloat(v59) > asfloat(v50)); // 7148
                m18 = (asfloat(v59) > asfloat(v48)); // 7154
                v59 = m30 ? 0x3f74afb1u : 0x0u; // 715c
                v50 = asuint(mul_leg(asfloat(v59), asfloat(v50))); // 7168
                m28 = (asfloat(v69) > asfloat(v49)); // 7170
                m16 = (asfloat(v69) > asfloat(v45)); // 717c
                m26 = (asfloat(v70) > asfloat(v47)); // 7188
                m14 = (asfloat(v70) > asfloat(v46)); // 7194
                m24 = (asfloat(v71) > asfloat(v52)); // 71a0
                v69 = m28 ? 0x3f67a822u : 0x0u; // 71a8
                m12 = (asfloat(v71) > asfloat(v51)); // 71b8
                v50 = asuint(mad(asfloat(v69), asfloat(v49), asfloat(v50))); // 71c0
                v49 = asuint((asfloat(v69) + asfloat(v59))); // 71c4
                v59 = m18 ? 0x3f74afb1u : 0x0u; // 71c8
                v69 = m16 ? 0x3f67a822u : 0x0u; // 71d4
                v48 = asuint(mul_leg(asfloat(v59), asfloat(v48))); // 71e0
                v48 = asuint(mad(asfloat(v69), asfloat(v45), asfloat(v48))); // 71e4
                v45 = asuint((asfloat(v69) + asfloat(v59))); // 71e8
                v59 = m26 ? 0x3f57ace6u : 0x0u; // 71ec
                v50 = asuint(mad(asfloat(v59), asfloat(v47), asfloat(v50))); // 71f8
                v47 = asuint((asfloat(v49) + asfloat(v59))); // 71fc
                v49 = m14 ? 0x3f57ace6u : 0x0u; // 7200
                v48 = asuint(mad(asfloat(v49), asfloat(v46), asfloat(v48))); // 720c
                v45 = asuint((asfloat(v45) + asfloat(v49))); // 7210
                v49 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f).x); // 7214
                v46 = m24 ? 0x3f453656u : 0x0u; // 7220
                v50 = asuint(mad(asfloat(v46), asfloat(v52), asfloat(v50))); // 722c
                v46 = asuint((asfloat(v47) + asfloat(v46))); // 7230
                v47 = m12 ? 0x3f453656u : 0x0u; // 7234
                v48 = asuint(mad(asfloat(v47), asfloat(v51), asfloat(v48))); // 7240
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 7244
                m22 = (asfloat(v72) > asfloat(v53)); // 724c
                m10 = (asfloat(v72) > asfloat(v54)); // 7258
                m20 = (asfloat(v73) > asfloat(v55)); // 7264
                vcc = (asfloat(v73) > asfloat(v56)); // 7270
                m36 = (asfloat(v74) > asfloat(v57)); // 7278
                v47 = m22 ? 0x3f3090a1u : 0x0u; // 7280
                m32 = (asfloat(v74) > asfloat(v58)); // 7290
                v50 = asuint(mad(asfloat(v47), asfloat(v53), asfloat(v50))); // 7298
                v46 = asuint((asfloat(v46) + asfloat(v47))); // 729c
                v47 = m10 ? 0x3f3090a1u : 0x0u; // 72a0
                v48 = asuint(mad(asfloat(v47), asfloat(v54), asfloat(v48))); // 72ac
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 72b0
                v47 = m20 ? 0x3f19f1b0u : 0x0u; // 72b4
                v50 = asuint(mad(asfloat(v47), asfloat(v55), asfloat(v50))); // 72c0
                v46 = asuint((asfloat(v46) + asfloat(v47))); // 72c4
                v47 = vcc ? 0x3f19f1b0u : 0x0u; // 72c8
                v48 = asuint(mad(asfloat(v47), asfloat(v56), asfloat(v48))); // 72d4
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 72d8
                v47 = m36 ? 0x3f018247u : 0x0u; // 72dc
                v50 = asuint(mad(asfloat(v47), asfloat(v57), asfloat(v50))); // 72e8
                v46 = asuint((asfloat(v46) + asfloat(v47))); // 72ec
                v47 = m32 ? 0x3f018247u : 0x0u; // 72f0
                v48 = asuint(mad(asfloat(v47), asfloat(v58), asfloat(v48))); // 72fc
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 7300
                m32 = (asfloat(v75) > asfloat(v34)); // 7308
                m34 = (asfloat(v75) > asfloat(v60)); // 7314
                v47 = m32 ? 0x3ecec542u : 0x0u; // 731c
                v50 = asuint(mad(asfloat(v47), asfloat(v34), asfloat(v50))); // 7328
                v34 = asuint((asfloat(v46) + asfloat(v47))); // 732c
                v46 = m34 ? 0x3ecec542u : 0x0u; // 7330
                m42 = (asfloat(v76) > asfloat(v61)); // 7340
                m44 = (asfloat(v76) > asfloat(v62)); // 734c
                m34 = (asfloat(v77) > asfloat(v63)); // 7358
                v48 = asuint(mad(asfloat(v46), asfloat(v60), asfloat(v48))); // 7360
                v45 = asuint((asfloat(v45) + asfloat(v46))); // 7364
                v46 = m42 ? 0x3e975a1eu : 0x0u; // 7368
                m38 = (asfloat(v78) > asfloat(v65)); // 7378
                m40 = (asfloat(v79) > asfloat(v67)); // 7384
                v50 = asuint(mad(asfloat(v46), asfloat(v61), asfloat(v50))); // 738c
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 7390
                v46 = m34 ? 0x3e39de64u : 0x0u; // 7394
                v50 = asuint(mad(asfloat(v46), asfloat(v63), asfloat(v50))); // 73a0
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 73a4
                v46 = m38 ? 0x3d7d5090u : 0x0u; // 73a8
                v50 = asuint(mad(asfloat(v46), asfloat(v65), asfloat(v50))); // 73b4
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 73b8
                v46 = m40 ? 0xbd8152f0u : 0x0u; // 73bc
                v50 = asuint(mad(asfloat(v46), asfloat(v67), asfloat(v50))); // 73c8
                v34 = asuint((asfloat(v34) + asfloat(v46))); // 73cc
                v46 = m44 ? 0x3e975a1eu : 0x0u; // 73d0
                m44 = (asfloat(v77) > asfloat(v64)); // 73dc
                v48 = asuint(mad(asfloat(v46), asfloat(v62), asfloat(v48))); // 73e4
                v45 = asuint((asfloat(v45) + asfloat(v46))); // 73e8
                v46 = asuint(max(0.00001f, asfloat(v34))); // 73ec
                v47 = m44 ? 0x3e39de64u : 0x0u; // 73f4
                m44 = lg(0.0f, asfloat(v34)); // 7400
                v34 = asuint((1.0f / asfloat(v30))); // 7408
                v48 = asuint(mad(asfloat(v47), asfloat(v64), asfloat(v48))); // 740c
                v45 = asuint((asfloat(v45) + asfloat(v47))); // 7410
                v46 = asuint((1.0f / asfloat(v46))); // 7414
                v46 = asuint(mad(asfloat(v50), (-asfloat(v46)), asfloat(v29))); // 7418
                v46 = asuint(mul_leg(asfloat(v46), asfloat(v31))); // 7420
                v46 = m44 ? v46 : 0x0u; // 7424
                m44 = (asfloat(v78) > asfloat(v66)); // 742c
                v34 = asuint(saturate(mul_leg(asfloat(v46), asfloat(v34)))); // 7434
                v46 = m44 ? 0x3d7d5090u : 0x0u; // 743c
                v34 = asuint(max(0.03125f, asfloat(v34))); // 7448
                v48 = asuint(mad(asfloat(v46), asfloat(v66), asfloat(v48))); // 7450
                v45 = asuint((asfloat(v45) + asfloat(v46))); // 7454
                v47 = asuint((asfloat(v34) * asfloat(v34))); // 7458
                v50 = asuint(min(0.0019531249f, asfloat(v47))); // 745c
                v46 = asuint(min(0.35539636f, asfloat(v47))); // 7464
                v50 = asuint(saturate((-0.0009765625f + asfloat(v50)))); // 746c
                v46 = asuint(saturate((-0.24414061f + asfloat(v46)))); // 7478
                v50 = m30 ? 0x0u : v50; // 7484
                v46 = m32 ? 0x0u : v46; // 748c
                m32 = true; // 7494
                v44 = asuint((asfloat(v50) + asfloat(v44))); // 7498
                v50 = asuint(min(0.009042246f, asfloat(v47))); // 749c
                v50 = asuint(saturate((-0.0019531249f + asfloat(v50)))); // 74a4
                v50 = m28 ? 0x0u : v50; // 74b0
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 74b8
                v50 = asuint(min(0.02481192f, asfloat(v47))); // 74bc
                v50 = asuint(saturate((-0.009042246f + asfloat(v50)))); // 74c4
                v50 = m26 ? 0x0u : v50; // 74d0
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 74d8
                v50 = asuint(min(0.052734375f, asfloat(v47))); // 74dc
                v50 = asuint(saturate((-0.02481192f + asfloat(v50)))); // 74e4
                v50 = m24 ? 0x0u : v50; // 74f0
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 74f8
                v50 = asuint(min(0.096281834f, asfloat(v47))); // 74fc
                v50 = asuint(saturate((-0.052734375f + asfloat(v50)))); // 7504
                v50 = m22 ? 0x0u : v50; // 7510
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 7518
                v50 = asuint(min(0.15892652f, asfloat(v47))); // 751c
                v50 = asuint(saturate((-0.096281834f + asfloat(v50)))); // 7524
                v50 = m20 ? 0x0u : v50; // 7530
                m20 = (asfloat(v79) > asfloat(v68)); // 753c
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 7544
                v50 = asuint(min(0.24414061f, asfloat(v47))); // 7548
                v51 = m20 ? 0xbd8152f0u : 0x0u; // 7550
                v50 = asuint(saturate((-0.15892652f + asfloat(v50)))); // 755c
                v52 = asuint((asfloat(v45) + asfloat(v51))); // 7568
                v48 = asuint(mad(asfloat(v51), asfloat(v68), asfloat(v48))); // 756c
                v51 = asuint(min(0.66992193f, asfloat(v47))); // 7570
                v50 = m36 ? 0x0u : v50; // 7578
                m20 = lg(0.0f, asfloat(v52)); // 7580
                v51 = asuint(saturate((-0.4961661f + asfloat(v51)))); // 7588
                v44 = asuint((asfloat(v44) + asfloat(v50))); // 7594
                v50 = asuint(min(0.4961661f, asfloat(v47))); // 7598
                v51 = m34 ? 0x0u : v51; // 75a0
                v44 = asuint((asfloat(v44) + asfloat(v46))); // 75a8
                v45 = asuint(saturate((-0.35539636f + asfloat(v50)))); // 75ac
                v50 = asuint(max(0.00001f, asfloat(v52))); // 75b8
                v46 = asuint(min(0.8801359f, asfloat(v47))); // 75c0
                v45 = m42 ? 0x0u : v45; // 75c8
                v50 = asuint((1.0f / asfloat(v50))); // 75d0
                v46 = asuint(saturate((-0.66992193f + asfloat(v46)))); // 75d4
                v44 = asuint((asfloat(v44) + asfloat(v45))); // 75e0
                v45 = asuint(min(1.1302804f, asfloat(v47))); // 75e4
                v46 = m38 ? 0x0u : v46; // 75ec
                v44 = asuint((asfloat(v44) + asfloat(v51))); // 75f4
                v45 = asuint(saturate((-0.8801359f + asfloat(v45)))); // 75f8
                v48 = asuint(mad(asfloat(v48), (-asfloat(v50)), asfloat(v29))); // 7604
                v50 = asuint((1.0f / asfloat(v47))); // 760c
                v46 = asuint((asfloat(v44) + asfloat(v46))); // 7610
                v45 = m40 ? 0x0u : v45; // 7614
                v31 = asuint(mul_leg(asfloat(v48), asfloat(v31))); // 761c
                v44 = 0x3f800000u; // 7620
                v46 = asuint((asfloat(v46) + asfloat(v45))); // 7624
                v47 = m20 ? v31 : 0x0u; // 7628
                v45 = v44; // 7630
                v31 = asuint(mul_leg(asfloat(v46), asfloat(v50))); // 7634
                v46 = v44; // 7638
                if (asfloat(v29) > asfloat(v49))
                {
                    s28 = 0x92u; // 7650
                    s29 = 0xc00000u; // 7654
                    s30 = 0x14500000u; // 765c
                    s31 = 0x0u; // 7664
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v38), asfloat(v39)), asfloat(v29)); v44 = asuint(t.x); v45 = asuint(t.y); v46 = asuint(t.z); } // 766c
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v41), asfloat(v40)), asfloat(v29)); v38 = asuint(t.x); v39 = asuint(t.y); v40 = asuint(t.z); } // 7678
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v42), asfloat(v43)), asfloat(v29)); v41 = asuint(t.x); v42 = asuint(t.y); v43 = asuint(t.z); } // 7684
                    v29 = asuint((asfloat(v38) + asfloat(v44))); // 7694
                    v38 = asuint((asfloat(v39) + asfloat(v45))); // 7698
                    v39 = asuint((asfloat(v40) + asfloat(v46))); // 769c
                    v29 = asuint((asfloat(v29) + asfloat(v41))); // 76a4
                    v38 = asuint((asfloat(v38) + asfloat(v42))); // 76a8
                    v39 = asuint((asfloat(v39) + asfloat(v43))); // 76ac
                    v29 = asuint(mad(0.33333334f, asfloat(v29), -1.0f)); // 76b0
                    v38 = asuint(mad(0.33333334f, asfloat(v38), -1.0f)); // 76bc
                    v39 = asuint(mad(0.33333334f, asfloat(v39), -1.0f)); // 76c8
                    v44 = asuint(mad(asfloat(v29), asfloat(v35), 1.0f)); // 76d4
                    v45 = asuint(mad(asfloat(v38), asfloat(v35), 1.0f)); // 76dc
                    v46 = asuint(mad(asfloat(v39), asfloat(v35), 1.0f)); // 76e4
                }
                v29 = asuint((0.8660254f * asfloat(v37))); // 76f8
                v38 = asuint((0.8660254f * asfloat(v33))); // 7700
                v41 = v36; // 7708
                v39 = v27; // 770c
                v40 = v26; // 7710
                v29 = asuint(mad(-0.50000006f, asfloat(v32), (-asfloat(v29)))); // 7714
                v38 = asuint(mad(0.50000006f, asfloat(v36), (-asfloat(v38)))); // 7720
                v43 = asuint((0.50000024f * asfloat(v36))); // 772c
                v41 = asuint(mad(-3.3776624e-7f, asfloat(v33), asfloat(v41))); // 7734
                v42 = v27; // 773c
                v48 = asuint((0.50000024f * asfloat(v32))); // 7740
                v40 = asuint(mad(0.125f, asfloat(v29), asfloat(v40))); // 7748
                v49 = v26; // 7750
                v50 = asuint(mad(-3.3776624e-7f, asfloat(v37), (-asfloat(v32)))); // 7754
                v39 = asuint(mad(0.125f, asfloat(v38), asfloat(v39))); // 7760
                s31 = 0x0u; // 7768
                s30 = 0x14000000u; // 776c
                s29 = 0xc00000u; // 7770
                s28 = 0x92u; // 7778
                v51 = asuint((0.5000007f * asfloat(v36))); // 777c
                v52 = asuint((0.5000007f * asfloat(v32))); // 7784
                v49 = asuint(mad(0.26895714f, asfloat(v50), asfloat(v49))); // 778c
                v29 = asuint(mad(0.86602527f, asfloat(v37), (-asfloat(v48)))); // 7794
                v48 = v26; // 77a0
                v43 = asuint(mad(0.86602527f, asfloat(v33), asfloat(v43))); // 77a4
                v50 = v27; // 77ac
                v42 = asuint(mad(0.26895714f, asfloat(v41), asfloat(v42))); // 77b0
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v40), asfloat(v39)), 0.0f); v38 = asuint(t.x); v39 = asuint(t.y); v40 = asuint(t.z); } // 77bc
                v55 = v32; // 77c8
                v48 = asuint(mad(0.44552818f, asfloat(v29), asfloat(v48))); // 77cc
                v50 = asuint(mad(0.44552818f, asfloat(v43), asfloat(v50))); // 77d4
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v49), asfloat(v42)), 0.0f); v41 = asuint(t.x); v42 = asuint(t.y); v43 = asuint(t.z); } // 77dc
                v52 = asuint(mad(0.86602503f, asfloat(v37), asfloat(v52))); // 77e8
                v53 = v26; // 77f0
                v51 = asuint(mad(0.86602503f, asfloat(v33), (-asfloat(v51)))); // 77f4
                v54 = v27; // 7800
                v29 = asuint((0.866025f * asfloat(v33))); // 7804
                v55 = asuint(mad(5.9624405e-8f, asfloat(v37), asfloat(v55))); // 780c
                v56 = v26; // 7814
                v37 = asuint((0.866025f * asfloat(v37))); // 7818
                v57 = v27; // 7820
                v33 = asuint(mad(5.9624405e-8f, asfloat(v33), (-asfloat(v36)))); // 7824
                v54 = asuint(mad(0.649519f, asfloat(v51), asfloat(v54))); // 7830
                v53 = asuint(mad(0.649519f, asfloat(v52), asfloat(v53))); // 7838
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v50)), 0.0f); v48 = asuint(t.x); v49 = asuint(t.y); v50 = asuint(t.z); } // 7840
                v32 = asuint(mad(0.5000008f, asfloat(v32), (-asfloat(v37)))); // 784c
                v29 = asuint(mad(-0.5000008f, asfloat(v36), (-asfloat(v29)))); // 7858
                v57 = asuint(mad(0.87764156f, asfloat(v33), asfloat(v57))); // 7864
                v56 = asuint(mad(0.87764156f, asfloat(v55), asfloat(v56))); // 786c
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v54)), 0.0f); v51 = asuint(t.x); v52 = asuint(t.y); v53 = asuint(t.z); } // 7874
                v26 = asuint(mad(1.1275692f, asfloat(v32), asfloat(v26))); // 7880
                v27 = asuint(mad(1.1275692f, asfloat(v29), asfloat(v27))); // 7888
                v35 = asuint(mul_leg(asfloat(v31), asfloat(v35))); // 7890
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f); v54 = asuint(t.x); v55 = asuint(t.y); v56 = asuint(t.z); } // 7894
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); v59 = asuint(t.z); } // 78a0
                v26 = asuint((1.0f / asfloat(v30))); // 78ac
                v31 = m8 ? v35 : v31; // 78b0
                v35 = 0x40400000u; // 78b8
                v35 = asuint(mad(-2.0f, asfloat(v31), asfloat(v35))); // 78c0
                v26 = asuint(saturate(mul_leg(asfloat(v47), asfloat(v26)))); // 78c4
                v26 = asuint(max(0.03125f, asfloat(v26))); // 78cc
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 78d4
                v27 = asuint(min(0.015625f, asfloat(v26))); // 78d8
                v29 = asuint(min(0.07233794f, asfloat(v26))); // 78e0
                v30 = asuint(min(0.19849536f, asfloat(v26))); // 78e8
                v37 = asuint(min(0.42187497f, asfloat(v26))); // 78f0
                v27 = asuint(saturate((-0.0009765625f + asfloat(v27)))); // 78f8
                v29 = asuint(saturate((-0.015625f + asfloat(v29)))); // 7904
                v30 = asuint(saturate((-0.07233794f + asfloat(v30)))); // 7910
                v37 = asuint(saturate((-0.19849536f + asfloat(v37)))); // 791c
                v33 = asuint(mul_leg(asfloat(v27), asfloat(v39))); // 792c
                v36 = asuint(mul_leg(asfloat(v27), asfloat(v38))); // 7930
                v32 = asuint(mul_leg(asfloat(v27), asfloat(v40))); // 7934
                v39 = asuint(mul_leg(asfloat(v29), asfloat(v42))); // 793c
                v40 = asuint(mul_leg(asfloat(v29), asfloat(v43))); // 7940
                v36 = m18 ? v36 : v27; // 7944
                v33 = m18 ? v33 : v27; // 794c
                v27 = m18 ? v32 : v27; // 7954
                v38 = asuint(mul_leg(asfloat(v29), asfloat(v41))); // 795c
                v32 = asuint(min(0.77025473f, asfloat(v26))); // 7960
                v36 = asuint(mad(0.0009765625f, asfloat(v44), asfloat(v36))); // 7968
                v33 = asuint(mad(0.0009765625f, asfloat(v45), asfloat(v33))); // 7970
                v39 = m16 ? v39 : v29; // 7978
                v40 = m16 ? v40 : v29; // 7980
                v29 = m16 ? v38 : v29; // 7988
                v27 = asuint(mad(0.0009765625f, asfloat(v46), asfloat(v27))); // 7990
                v42 = asuint(mul_leg(asfloat(v30), asfloat(v49))); // 799c
                v43 = asuint(mul_leg(asfloat(v30), asfloat(v48))); // 79a0
                v41 = asuint(mul_leg(asfloat(v30), asfloat(v50))); // 79a4
                v38 = asuint(min(1.2714123f, asfloat(v26))); // 79a8
                v29 = asuint((asfloat(v36) + asfloat(v29))); // 79b0
                v44 = asuint(mul_leg(asfloat(v37), asfloat(v51))); // 79b8
                v45 = asuint(mul_leg(asfloat(v37), asfloat(v52))); // 79bc
                v43 = m14 ? v43 : v30; // 79c0
                v42 = m14 ? v42 : v30; // 79c8
                v32 = asuint(saturate((-0.42187497f + asfloat(v32)))); // 79d0
                v33 = asuint((asfloat(v33) + asfloat(v39))); // 79dc
                v27 = asuint((asfloat(v27) + asfloat(v40))); // 79e0
                v30 = m14 ? v41 : v30; // 79e4
                v46 = asuint(mul_leg(asfloat(v37), asfloat(v53))); // 79ec
                v39 = asuint(mul_leg(asfloat(v32), asfloat(v55))); // 79f4
                v40 = asuint(mul_leg(asfloat(v32), asfloat(v54))); // 79f8
                v36 = asuint(saturate((-0.77025473f + asfloat(v38)))); // 79fc
                v27 = asuint((asfloat(v27) + asfloat(v30))); // 7a08
                v30 = asuint((asfloat(v33) + asfloat(v42))); // 7a0c
                v41 = m12 ? v46 : v37; // 7a10
                v45 = m12 ? v45 : v37; // 7a18
                v44 = m12 ? v44 : v37; // 7a20
                v29 = asuint((asfloat(v29) + asfloat(v43))); // 7a28
                v38 = asuint(mul_leg(asfloat(v32), asfloat(v56))); // 7a2c
                v37 = asuint((asfloat(v31) * asfloat(v31))); // 7a30
                v31 = asuint(mul_leg(asfloat(v36), asfloat(v57))); // 7a38
                v33 = asuint(mul_leg(asfloat(v36), asfloat(v58))); // 7a3c
                v42 = asuint(mul_leg(asfloat(v36), asfloat(v59))); // 7a40
                v40 = m10 ? v40 : v32; // 7a44
                v29 = asuint((asfloat(v29) + asfloat(v44))); // 7a4c
                v39 = m10 ? v39 : v32; // 7a50
                v30 = asuint((asfloat(v30) + asfloat(v45))); // 7a58
                v32 = m10 ? v38 : v32; // 7a5c
                v27 = asuint((asfloat(v27) + asfloat(v41))); // 7a64
                v35 = asuint(mad(asfloat(v37), asfloat(v35), (-asfloat(v37)))); // 7a68
                v26 = asuint((1.0f / asfloat(v26))); // 7a70
                v38 = vcc ? v42 : v36; // 7a74
                v33 = vcc ? v33 : v36; // 7a78
                v27 = asuint((asfloat(v27) + asfloat(v32))); // 7a7c
                v30 = asuint((asfloat(v30) + asfloat(v39))); // 7a80
                v31 = vcc ? v31 : v36; // 7a84
                v29 = asuint((asfloat(v29) + asfloat(v40))); // 7a88
                v32 = asuint(saturate((3.0f * asfloat(v34)))); // 7a8c
                v28 = asuint(mul_leg(asfloat(v35), asfloat(v28))); // 7a98
                v30 = asuint((asfloat(v30) + asfloat(v33))); // 7a9c
                v27 = asuint((asfloat(v27) + asfloat(v38))); // 7aa0
                v29 = asuint((asfloat(v29) + asfloat(v31))); // 7aa4
                v37 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v37))); // 7aa8
                v47 = asuint(mul_leg(asfloat(v30), asfloat(v26))); // 7aac
                v45 = asuint(mul_leg(asfloat(v27), asfloat(v26))); // 7ab0
                v46 = asuint(mul_leg(asfloat(v29), asfloat(v26))); // 7ab4
            }
            v38 = 0x1u; // 7abc
        }
        else
        {
            vcc = (2.0f > asfloat(v30)); // 6204
            m10 = (m10 || vcc); // 6208
            vcc = m40; // 620c
            v39 = m10 ? 0x1u : 0x0u; // 6210
            if (vcc)
            {
                v37 = 0xffffffffu; // 621c
                m10 = !m10; // 6220
                m24 = true; // 6224
                if (m10)
                {
                    s20 = 0x92u; // 6234
                    s21 = 0xc00000u; // 6238
                    s22 = 0x14000000u; // 6240
                    s23 = 0x0u; // 6244
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f); v37 = asuint(t.x); v38 = asuint(t.y); } // 624c
                    v37 = asuint((asfloat(v29) - asfloat(v37))); // 625c
                    v35 = asuint(mad(0.5f, asfloat(v35), asfloat(v38))); // 6260
                    v37 = asuint(mul_leg(asfloat(v37), asfloat(v31))); // 6268
                    vcc = (asfloat(v29) > asfloat(v35)); // 626c
                    m10 = !(2.0f < asfloat(v37)); // 6270
                    m10 = (m10 || vcc); // 6278
                    v37 = m10 ? 0xffffffffu : 0x0u; // 627c
                }
                vcc = (0xffffffffu == v37); // 6288
                v39 = vcc ? 0x1u : 0x0u; // 628c
            }
            v35 = asuint((0.25f * asfloat(v36))); // 629c
            v37 = asuint((0.5f * asfloat(v32))); // 62a4
            v38 = asuint((asfloat(v36) + asfloat(v36))); // 62a8
            v41 = asuint((-0.125f * asfloat(v32))); // 62ac
            v42 = asuint((0.5f * asfloat(v36))); // 62b4
            v35 = asuint(mad(asfloat(s63), asfloat(v35), asfloat(v27))); // 62b8
            v37 = asuint(mad(asfloat(s63), asfloat(v37), asfloat(v27))); // 62c0
            v38 = asuint(mad(asfloat(s62), asfloat(v38), asfloat(v26))); // 62c8
            v40 = asuint(mad(asfloat(s62), (-asfloat(v32)), asfloat(v26))); // 62d0
            s23 = 0x0u; // 62d8
            s22 = 0x18500000u; // 62dc
            s21 = 0xc00000u; // 62e4
            s20 = 0x3092u; // 62ec
            v42 = asuint(mad(asfloat(s62), asfloat(v42), asfloat(v26))); // 62f0
            v41 = asuint(mad(asfloat(s63), asfloat(v41), asfloat(v27))); // 62f8
            m34 = true; // 6300
            v35 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v40), asfloat(v35)), asfloat(v29))); // 6308
            v37 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v38), asfloat(v37)), asfloat(v29))); // 6314
            v38 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v42), asfloat(v41)), asfloat(v29))); // 6320
            v35 = asuint((asfloat(v37) + asfloat(v35))); // 6330
            v35 = asuint((asfloat(v35) + asfloat(v38))); // 6338
            v38 = 0x0u; // 633c
            v37 = asuint((0.33333334f * asfloat(v35))); // 6340
            if (0x0u == v39)
            {
                vcc = (0.0001f <= asfloat(v37)); // 6350
                v39 = 0x0u; // 6358
                m10 = !m8; // 635c
                m10 = (m10 || vcc); // 6360
                m36 = true; // 6364
                if (m10)
                {
                    v36 = asuint(mul_leg(asfloat(v30), asfloat(v36))); // 636c
                    v32 = asuint(mul_leg(asfloat(v30), asfloat(v32))); // 6370
                    v38 = v26; // 637c
                    v39 = v27; // 6380
                    v40 = asuint(mul_leg(asfloat(s62), asfloat(v36))); // 6384
                    v41 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 6388
                    v33 = asuint(mul_leg(asfloat(v36), asfloat(v33))); // 638c
                    v32 = asuint(mul_leg(asfloat(s62), asfloat(v32))); // 6390
                    s20 = 0x92u; // 6394
                    v36 = asuint((0.9659258f * asfloat(v40))); // 6398
                    v42 = asuint((0.9659258f * asfloat(v41))); // 63a0
                    v44 = asuint((0.70710665f * asfloat(v33))); // 63a8
                    v43 = asuint((0.70710665f * asfloat(v32))); // 63b0
                    v46 = asuint((0.25881916f * asfloat(v41))); // 63b8
                    v36 = asuint(mad(0.25881907f, asfloat(v32), (-asfloat(v36)))); // 63c0
                    v42 = asuint(mad(0.25881907f, asfloat(v33), asfloat(v42))); // 63cc
                    v45 = asuint((0.25881916f * asfloat(v40))); // 63d4
                    s21 = 0xc00000u; // 63dc
                    s22 = 0x14000000u; // 63e4
                    v38 = asuint(mad(0.044194173f, asfloat(v36), asfloat(v38))); // 63e8
                    v39 = asuint(mad(0.044194173f, asfloat(v42), asfloat(v39))); // 63f0
                    v36 = asuint(mad(0.7071069f, asfloat(v40), (-asfloat(v43)))); // 63f8
                    v43 = v26; // 6404
                    v42 = asuint(mad(-0.7071069f, asfloat(v41), (-asfloat(v44)))); // 6408
                    v44 = v27; // 6414
                    s23 = 0x0u; // 6418
                    v46 = asuint(mad(0.9659258f, asfloat(v33), asfloat(v46))); // 641c
                    v38 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v38), asfloat(v39)), 0.0f).x); // 6428
                    v43 = asuint(mad(0.095090725f, asfloat(v36), asfloat(v43))); // 6434
                    v44 = asuint(mad(0.095090725f, asfloat(v42), asfloat(v44))); // 643c
                    v42 = v27; // 6444
                    v36 = asuint(mad(0.9659258f, asfloat(v32), (-asfloat(v45)))); // 6448
                    v39 = v26; // 6454
                    v45 = asuint((0.9659257f * asfloat(v32))); // 6458
                    v47 = asuint((0.9659257f * asfloat(v33))); // 6460
                    v43 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v44)), 0.0f).x); // 6468
                    v42 = asuint(mad(0.157518f, asfloat(v46), asfloat(v42))); // 6474
                    v39 = asuint(mad(0.157518f, asfloat(v36), asfloat(v39))); // 647c
                    v36 = asuint(mad(-0.25881943f, asfloat(v40), (-asfloat(v45)))); // 6484
                    v45 = v26; // 6490
                    v44 = asuint(mad(0.25881943f, asfloat(v41), (-asfloat(v47)))); // 6494
                    v46 = v27; // 64a0
                    v47 = asuint((0.70710677f * asfloat(v40))); // 64a4
                    v48 = asuint((0.70710677f * asfloat(v41))); // 64ac
                    v39 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v39), asfloat(v42)), 0.0f).x); // 64b4
                    v45 = asuint(mad(0.22963966f, asfloat(v36), asfloat(v45))); // 64c0
                    v46 = asuint(mad(0.22963966f, asfloat(v44), asfloat(v46))); // 64c8
                    v47 = asuint(mad(0.7071068f, asfloat(v32), asfloat(v47))); // 64d0
                    v42 = v26; // 64d8
                    v36 = asuint(mad(0.7071068f, asfloat(v33), (-asfloat(v48)))); // 64dc
                    v44 = v27; // 64e8
                    v48 = asuint((0.2588195f * asfloat(v32))); // 64ec
                    v49 = asuint((0.2588195f * asfloat(v33))); // 64f4
                    v45 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v45), asfloat(v46)), 0.0f).x); // 64fc
                    v42 = asuint(mad(0.31029314f, asfloat(v47), asfloat(v42))); // 6508
                    v44 = asuint(mad(0.31029314f, asfloat(v36), asfloat(v44))); // 6510
                    v36 = asuint(mad(-0.9659257f, asfloat(v40), (-asfloat(v48)))); // 6518
                    v47 = v26; // 6524
                    v46 = asuint(mad(0.9659257f, asfloat(v41), (-asfloat(v49)))); // 6528
                    v48 = v27; // 6534
                    v49 = asuint((0.25881726f * asfloat(v32))); // 6538
                    v50 = asuint((0.25881726f * asfloat(v33))); // 6540
                    v51 = asuint((0.70710707f * asfloat(v41))); // 6548
                    v42 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v42), asfloat(v44)), 0.0f).x); // 6550
                    v47 = asuint(mad(0.3986559f, asfloat(v36), asfloat(v47))); // 655c
                    v48 = asuint(mad(0.3986559f, asfloat(v46), asfloat(v48))); // 6564
                    v36 = asuint(mad(0.9659263f, asfloat(v40), (-asfloat(v49)))); // 656c
                    v46 = v26; // 6578
                    v44 = asuint(mad(-0.9659263f, asfloat(v41), (-asfloat(v50)))); // 657c
                    v49 = v27; // 6588
                    v50 = asuint((0.70710707f * asfloat(v40))); // 658c
                    v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v48)), 0.0f).x); // 6594
                    v46 = asuint(mad(0.49410588f, asfloat(v36), asfloat(v46))); // 65a0
                    v51 = asuint(mad(0.70710653f, asfloat(v33), asfloat(v51))); // 65a8
                    v49 = asuint(mad(0.49410588f, asfloat(v44), asfloat(v49))); // 65b0
                    v48 = v27; // 65b8
                    v36 = asuint(mad(0.70710653f, asfloat(v32), (-asfloat(v50)))); // 65bc
                    v44 = v26; // 65c8
                    v50 = asuint((0.96592563f * asfloat(v32))); // 65cc
                    v52 = asuint((0.96592563f * asfloat(v33))); // 65d4
                    v46 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v46), asfloat(v49)), 0.0f).x); // 65dc
                    v48 = asuint(mad(0.5961513f, asfloat(v51), asfloat(v48))); // 65e8
                    v44 = asuint(mad(0.5961513f, asfloat(v36), asfloat(v44))); // 65f0
                    v36 = asuint(mad(0.25881982f, asfloat(v40), (-asfloat(v50)))); // 65f8
                    v50 = v26; // 6604
                    v49 = asuint(mad(-0.25881982f, asfloat(v41), (-asfloat(v52)))); // 6608
                    v51 = v27; // 6614
                    v52 = asuint((0.258816f * asfloat(v40))); // 6618
                    v53 = asuint((0.258816f * asfloat(v41))); // 6620
                    v44 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v44), asfloat(v48)), 0.0f).x); // 6628
                    v50 = asuint(mad(0.7043906f, asfloat(v36), asfloat(v50))); // 6634
                    v51 = asuint(mad(0.7043906f, asfloat(v49), asfloat(v51))); // 663c
                    v52 = asuint(mad(0.96592665f, asfloat(v32), asfloat(v52))); // 6644
                    v48 = v26; // 664c
                    v36 = asuint(mad(0.96592665f, asfloat(v33), (-asfloat(v53)))); // 6650
                    v49 = v27; // 665c
                    v53 = asuint((0.70710796f * asfloat(v32))); // 6660
                    v54 = asuint((0.70710796f * asfloat(v33))); // 6668
                    v50 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v50), asfloat(v51)), 0.0f).x); // 6670
                    v48 = asuint(mad(0.8184876f, asfloat(v52), asfloat(v48))); // 667c
                    v49 = asuint(mad(0.8184876f, asfloat(v36), asfloat(v49))); // 6684
                    v36 = asuint(mad(-0.70710564f, asfloat(v40), (-asfloat(v53)))); // 668c
                    v51 = asuint(mad(0.70710564f, asfloat(v41), (-asfloat(v54)))); // 6698
                    v52 = v26; // 66a4
                    v53 = v27; // 66a8
                    v40 = asuint((0.96592575f * asfloat(v40))); // 66ac
                    v41 = asuint((0.96592575f * asfloat(v41))); // 66b4
                    v48 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v49)), 0.0f).x); // 66bc
                    v52 = asuint(mad(0.9381556f, asfloat(v36), asfloat(v52))); // 66c8
                    v53 = asuint(mad(0.9381556f, asfloat(v51), asfloat(v53))); // 66d0
                    v40 = asuint(mad(0.25881922f, asfloat(v32), asfloat(v40))); // 66d8
                    v32 = asuint(mad(0.25881922f, asfloat(v33), (-asfloat(v41)))); // 66e0
                    v36 = v29; // 66ec
                    v41 = v29; // 66f0
                    v33 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v53)), 0.0f).x); // 66f4
                    v26 = asuint(mad(1.0631465f, asfloat(v40), asfloat(v26))); // 6700
                    v27 = asuint(mad(1.0631465f, asfloat(v32), asfloat(v27))); // 6708
                    v32 = v29; // 6710
                    v40 = v29; // 6714
                    v49 = v29; // 6718
                    v51 = v29; // 671c
                    v26 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v26), asfloat(v27)), 0.0f).x); // 6720
                    v27 = asuint((mad(asfloat(v28), 0.5f, 0.5f) * 2.0f)); // 672c
                    v52 = v29; // 6734
                    v53 = v29; // 6738
                    v54 = v29; // 673c
                    v56 = v29; // 6740
                    v27 = asuint(mul_leg(asfloat(v30), asfloat(v27))); // 6744
                    v27 = asuint(mul_leg(asfloat(v27), asfloat(v34))); // 6748
                    v34 = v29; // 674c
                    v32 = asuint(mad(-0.044194173f, asfloat(v27), asfloat(v32))); // 6750
                    v36 = asuint(mad(-0.095090725f, asfloat(v27), asfloat(v36))); // 6758
                    v40 = asuint(mad(-0.157518f, asfloat(v27), asfloat(v40))); // 6760
                    v34 = asuint(mad(-0.22963966f, asfloat(v27), asfloat(v34))); // 6768
                    v41 = asuint(mad(-0.31029314f, asfloat(v27), asfloat(v41))); // 6770
                    v49 = asuint(mad(-0.3986559f, asfloat(v27), asfloat(v49))); // 6778
                    v51 = asuint(mad(-0.49410588f, asfloat(v27), asfloat(v51))); // 6780
                    v52 = asuint(mad(-0.5961513f, asfloat(v27), asfloat(v52))); // 6788
                    v53 = asuint(mad(-0.7043906f, asfloat(v27), asfloat(v53))); // 6790
                    v54 = asuint(mad(-0.9381556f, asfloat(v27), asfloat(v54))); // 6798
                    v56 = asuint(mad(-1.0631465f, asfloat(v27), asfloat(v56))); // 67a0
                    m18 = (asfloat(v32) > asfloat(v38)); // 67ac
                    v32 = v29; // 67b4
                    v32 = asuint(mad(-0.8184876f, asfloat(v27), asfloat(v32))); // 67b8
                    m10 = (asfloat(v36) > asfloat(v43)); // 67c4
                    v36 = m18 ? 0x3f74afb1u : 0x0u; // 67cc
                    vcc = (asfloat(v40) > asfloat(v39)); // 67dc
                    v40 = m10 ? 0x3f67a822u : 0x0u; // 67e0
                    v55 = asuint((asfloat(v40) + asfloat(v36))); // 67ec
                    v36 = asuint(mul_leg(asfloat(v36), asfloat(v38))); // 67f0
                    m12 = (asfloat(v34) > asfloat(v45)); // 67f8
                    v34 = vcc ? 0x3f57ace6u : 0x0u; // 6800
                    v36 = asuint(mad(asfloat(v40), asfloat(v43), asfloat(v36))); // 680c
                    v55 = asuint((asfloat(v55) + asfloat(v34))); // 6810
                    v36 = asuint(mad(asfloat(v34), asfloat(v39), asfloat(v36))); // 6814
                    m14 = (asfloat(v41) > asfloat(v42)); // 681c
                    v41 = m12 ? 0x3f453656u : 0x0u; // 6824
                    v38 = asuint((asfloat(v55) + asfloat(v41))); // 6830
                    v36 = asuint(mad(asfloat(v41), asfloat(v45), asfloat(v36))); // 6834
                    m16 = (asfloat(v49) > asfloat(v47)); // 683c
                    v49 = m14 ? 0x3f3090a1u : 0x0u; // 6844
                    v38 = asuint((asfloat(v38) + asfloat(v49))); // 6850
                    v36 = asuint(mad(asfloat(v49), asfloat(v42), asfloat(v36))); // 6854
                    m20 = (asfloat(v51) > asfloat(v46)); // 685c
                    v51 = m16 ? 0x3f19f1b0u : 0x0u; // 6864
                    v40 = m20 ? 0x3f018247u : 0x0u; // 6870
                    v34 = asuint((asfloat(v38) + asfloat(v51))); // 687c
                    v36 = asuint(mad(asfloat(v51), asfloat(v47), asfloat(v36))); // 6880
                    m22 = (asfloat(v52) > asfloat(v44)); // 6888
                    v34 = asuint((asfloat(v34) + asfloat(v40))); // 6890
                    v36 = asuint(mad(asfloat(v40), asfloat(v46), asfloat(v36))); // 6894
                    v38 = m22 ? 0x3ecec542u : 0x0u; // 6898
                    m24 = (asfloat(v53) > asfloat(v50)); // 68a8
                    v34 = asuint((asfloat(v34) + asfloat(v38))); // 68b0
                    v36 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v36))); // 68b4
                    m26 = (asfloat(v32) > asfloat(v48)); // 68bc
                    v32 = m24 ? 0x3e975a1eu : 0x0u; // 68c4
                    v27 = m26 ? 0x3e39de64u : 0x0u; // 68d0
                    v34 = asuint((asfloat(v34) + asfloat(v32))); // 68dc
                    m28 = (asfloat(v54) > asfloat(v33)); // 68e4
                    v36 = asuint(mad(asfloat(v32), asfloat(v50), asfloat(v36))); // 68ec
                    v34 = asuint((asfloat(v34) + asfloat(v27))); // 68f0
                    v39 = m28 ? 0x3d7d5090u : 0x0u; // 68f4
                    v36 = asuint(mad(asfloat(v27), asfloat(v48), asfloat(v36))); // 6900
                    m30 = (asfloat(v56) > asfloat(v26)); // 6908
                    v34 = asuint((asfloat(v34) + asfloat(v39))); // 6910
                    v36 = asuint(mad(asfloat(v39), asfloat(v33), asfloat(v36))); // 6914
                    v40 = m30 ? 0xbd8152f0u : 0x0u; // 6918
                    v32 = asuint((asfloat(v34) + asfloat(v40))); // 6924
                    v36 = asuint(mad(asfloat(v40), asfloat(v26), asfloat(v36))); // 6928
                    v26 = asuint((1.0f / asfloat(v30))); // 692c
                    v30 = asuint((0.00032552084f * asfloat(v35))); // 6930
                    v27 = asuint(max(0.00001f, asfloat(v32))); // 6938
                    m32 = lg(0.0f, asfloat(v32)); // 6940
                    v30 = m8 ? 0x3a800000u : v30; // 6948
                    v27 = asuint((1.0f / asfloat(v27))); // 6954
                    v29 = asuint(mad((-asfloat(v36)), asfloat(v27), asfloat(v29))); // 6958
                    v27 = asuint(mul_leg(asfloat(v29), asfloat(v31))); // 6960
                    v27 = m32 ? v27 : 0x0u; // 6964
                    v26 = asuint(saturate(mul_leg(asfloat(v27), asfloat(v26)))); // 696c
                    v26 = asuint(max(0.03125f, asfloat(v26))); // 6974
                    v27 = asuint((asfloat(v26) * asfloat(v26))); // 697c
                    v26 = asuint(saturate((3.0f * asfloat(v26)))); // 6980
                    v29 = asuint(min(0.0019531249f, asfloat(v27))); // 698c
                    v31 = asuint(min(0.009042246f, asfloat(v27))); // 6994
                    v32 = asuint(min(0.02481192f, asfloat(v27))); // 699c
                    v33 = asuint(min(0.052734375f, asfloat(v27))); // 69a4
                    v26 = asuint(mul_leg(asfloat(v26), asfloat(v28))); // 69ac
                    v29 = asuint(saturate((-0.0009765625f + asfloat(v29)))); // 69b0
                    v31 = asuint(saturate((-0.0019531249f + asfloat(v31)))); // 69bc
                    v32 = asuint(saturate((-0.009042246f + asfloat(v32)))); // 69c8
                    v33 = asuint(saturate((-0.02481192f + asfloat(v33)))); // 69d4
                    v29 = m18 ? 0x0u : v29; // 69e0
                    v31 = m10 ? 0x0u : v31; // 69e8
                    v32 = vcc ? 0x0u : v32; // 69f0
                    v33 = m12 ? 0x0u : v33; // 69f8
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 6a00
                    v30 = asuint(min(0.096281834f, asfloat(v27))); // 6a04
                    v29 = asuint((asfloat(v29) + asfloat(v31))); // 6a0c
                    v31 = asuint(min(0.15892652f, asfloat(v27))); // 6a10
                    v30 = asuint(saturate((-0.052734375f + asfloat(v30)))); // 6a18
                    v29 = asuint((asfloat(v29) + asfloat(v32))); // 6a24
                    v32 = asuint(min(0.24414061f, asfloat(v27))); // 6a28
                    v31 = asuint(saturate((-0.096281834f + asfloat(v31)))); // 6a30
                    v30 = m14 ? 0x0u : v30; // 6a3c
                    v29 = asuint((asfloat(v29) + asfloat(v33))); // 6a44
                    v33 = asuint(min(0.35539636f, asfloat(v27))); // 6a48
                    v32 = asuint(saturate((-0.15892652f + asfloat(v32)))); // 6a50
                    v31 = m16 ? 0x0u : v31; // 6a5c
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 6a64
                    v30 = asuint(min(0.4961661f, asfloat(v27))); // 6a68
                    v33 = asuint(saturate((-0.24414061f + asfloat(v33)))); // 6a70
                    v32 = m20 ? 0x0u : v32; // 6a7c
                    v29 = asuint((asfloat(v29) + asfloat(v31))); // 6a84
                    v31 = asuint(min(0.66992193f, asfloat(v27))); // 6a88
                    v30 = asuint(saturate((-0.35539636f + asfloat(v30)))); // 6a90
                    v33 = m22 ? 0x0u : v33; // 6a9c
                    v29 = asuint((asfloat(v29) + asfloat(v32))); // 6aa4
                    v32 = asuint(min(0.8801359f, asfloat(v27))); // 6aa8
                    v31 = asuint(saturate((-0.4961661f + asfloat(v31)))); // 6ab0
                    v30 = m24 ? 0x0u : v30; // 6abc
                    v29 = asuint((asfloat(v29) + asfloat(v33))); // 6ac4
                    v32 = asuint(saturate((-0.66992193f + asfloat(v32)))); // 6ac8
                    v33 = asuint(min(1.1302804f, asfloat(v27))); // 6ad4
                    v31 = m26 ? 0x0u : v31; // 6adc
                    v27 = asuint((1.0f / asfloat(v27))); // 6ae4
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 6ae8
                    v32 = m28 ? 0x0u : v32; // 6aec
                    v30 = asuint(saturate((-0.8801359f + asfloat(v33)))); // 6af4
                    v29 = asuint((asfloat(v29) + asfloat(v31))); // 6b00
                    v30 = m30 ? 0x0u : v30; // 6b04
                    v29 = asuint((asfloat(v29) + asfloat(v32))); // 6b0c
                    v29 = asuint((asfloat(v29) + asfloat(v30))); // 6b10
                    v27 = asuint(mul_leg(asfloat(v29), asfloat(v27))); // 6b14
                    v29 = asuint(mul_leg(asfloat(v27), asfloat(v37))); // 6b18
                    v27 = m8 ? v29 : v27; // 6b1c
                    v39 = asuint((asfloat(v27) * asfloat(v27))); // 6b24
                    v27 = asuint(mad(asfloat(v27), -2.0f, 3.0f)); // 6b28
                    v27 = asuint(mad(asfloat(v39), asfloat(v27), (-asfloat(v39)))); // 6b34
                    v39 = asuint(mad(asfloat(v26), asfloat(v27), asfloat(v39))); // 6b3c
                }
                v38 = 0x1u; // 6b44
                v37 = v39; // 6b48
            }
            v45 = 0x3f800000u; // 6b50
            v47 = v45; // 6b54
            v46 = v45; // 6b58
        }
        v26 = 0x3f800000u; // 7ac0
        v27 = 0x0u; // 7ac4
        vcc = m72; // 7ac8
        if (vcc)
        {
            v13 = asuint(min(min(asfloat(v13), asfloat(v14)), asfloat(v15))); // 7ad0
            v14 = uint(int(asfloat(s57))); // 7ad8
            v13 = asuint(min(1.0f, asfloat(v13))); // 7adc
            s8 = v14; // 7ae0
            v14 = asuint(min(asfloat(v13), asfloat(v18))); // 7ae4
            scc = s8 == 0x3u; // 7ae8
            m8 = scc; // 7aec
            v13 = m8 ? v13 : v14; // 7af0
            s8 = 0x41855556u; // 7af8
            v14 = asuint(saturate(mad(asfloat(v13), asfloat(s8), -7.0f))); // 7b00
            v26 = asuint(saturate(mad(asfloat(v13), asfloat(s8), -6.0f))); // 7b0c
            v27 = asuint((asfloat(v14) * asfloat(v14))); // 7b18
        }
        v18 = asuint(saturate((asfloat(v27) + asfloat(v37)))); // 7b1c
        v28 = asuint(saturate((asfloat(v27) + 1.0f))); // 7b24
        v13 = asuint(saturate((asfloat(v27) + asfloat(v46)))); // 7b2c
        v14 = asuint(saturate((asfloat(v27) + asfloat(v47)))); // 7b34
        v15 = asuint(saturate((asfloat(v27) + asfloat(v45)))); // 7b3c
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v18))); // 7b44
    }
    if (g3f)
    {
        vcc = (0x0u != v38); // 7b48
        v18 = vcc ? 0xffffffffu : 0x0u; // 7b4c
        cnd = m2; // 7b54
        m2 = true; // 7b54
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7b68
            v27 = asuint(mul_leg(asfloat(s9), asfloat(v7))); // 7b74
            v27 = asuint(mad(asfloat(s8), asfloat(v6), asfloat(v27))); // 7b78
            v27 = asuint(mad(asfloat(s10), asfloat(v5), asfloat(v27))); // 7b7c
            v27 = asuint(saturate((5.0f * asfloat(v27)))); // 7b80
            v28 = asuint(mad(-2.0f, asfloat(v27), 3.0f)); // 7b8c
            v27 = asuint((asfloat(v27) * asfloat(v27))); // 7b94
            v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v28), 1.0f))); // 7b98
            v30 = asuint(mul_leg(asfloat(v27), asfloat(v30))); // 7ba0
        }
        v20 = asuint(mul_leg(asfloat(v30), asfloat(v20))); // 7ba8
        vcc = (0.0001f < asfloat(v30)); // 7bac
        m28 = true; // 7bb4
        v20 = vcc ? v20 : v30; // 7bb8
        g10t = (0.0001f < asfloat(v20));
    }
    if (g10t)
    {
        v26 = asuint((1.0f - asfloat(v26))); // 7bc8
        vcc = !m76; // 7bcc
        if (!vcc)
        {
            v21 = v20; // 7f5c
        }
        else
        {
            v27 = m74 ? 0x0u : v26; // 7bdc
            scc = s69 == 0x0u; // 7be4
            if (!scc)
            {
                v21 = utex(e_0_6e0).Load(int3(int2(v22, v21), 0)).x; // 7f68
                v21 = asuint(float(v21 & 0xffu)); // 7f78
                v21 = asuint((0.003921569f * asfloat(v21))); // 7f7c
                v27 = asuint(saturate(mad(asfloat(v21), asfloat(v21), asfloat(v27)))); // 7f84
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 7bf8
                v28 = s2 + v22; // 7c04
                v29 = s3 + v21; // 7c08
                m2 = true; // 7c0c
                v28 = asuint(float(v28)); // 7c10
                v29 = asuint(float(v29)); // 7c14
                v28 = asuint((0.33333334f * asfloat(v28))); // 7c18
                v29 = asuint((0.33333334f * asfloat(v29))); // 7c20
                v30 = asuint(fract(asfloat(v28))); // 7c28
                vcc = (asfloat(v28) >= (-asfloat(v28))); // 7c2c
                v28 = vcc ? v30 : asuint((-asfloat(v30))); // 7c34
                v30 = asuint(fract(asfloat(v29))); // 7c3c
                vcc = (asfloat(v29) >= (-asfloat(v29))); // 7c40
                v28 = asuint((3.0f * asfloat(v28))); // 7c48
                v29 = vcc ? v30 : asuint((-asfloat(v30))); // 7c50
                v28 = asuint(mad(9.0f, asfloat(v29), asfloat(v28))); // 7c58
                v28 = uint(int(asfloat(v28))); // 7c60
                v28 = s58 + v28; // 7c64
                v29 = mul_hi(0x38e38e39u, v28); // 7c68
                v29 = v29 >> (0x1u & 31u); // 7c74
                v29 = (v29 << (0x3u & 31u)) + v29; // 7c78
                v29 = v28 - v29; // 7c80
                v28 = 0x3f666666u; // 7c84
                if (0x0u != v29)
                {
                    v28 = (v29 << (0x2u & 31u)) + 0x1cu; // 7c90
                    v28 = 0x1cu & v28; // 7c98
                    v28 = (0x18476352u >> (v28 & 31u)) & 0xfu; // 7c9c
                    v28 = asuint(float(v28 & 0xffu)); // 7ca8
                    v28 = asuint((0.1f * asfloat(v28))); // 7cac
                }
                v29 = asuint((0.5f * asfloat(v28))); // 7cb8
                v30 = asuint(float(v22)); // 7cbc
                v22 = v22 >> (0x1u & 31u); // 7cc8
                v29 = asuint(trunc(asfloat(v29))); // 7ccc
                v32 = v30; // 7cd0
                v34 = v30; // 7cd4
                v28 = asuint(mad(asfloat(v28), 0.5f, (-asfloat(v29)))); // 7cd8
                v29 = asuint(float(v21)); // 7ce0
                v21 = v21 >> (0x1u & 31u); // 7ce4
                v31 = asuint(sin_turns(asfloat(v28))); // 7ce8
                v33 = v29; // 7cec
                v35 = v29; // 7cf0
                v28 = asuint(cos_turns(asfloat(v28))); // 7cf4
                v34 = asuint(mad(1.05f, asfloat(v31), asfloat(v34))); // 7cf8
                v33 = asuint(mad(1.05f, asfloat(v31), asfloat(v33))); // 7d00
                v29 = asuint(mad(-1.05f, asfloat(v31), asfloat(v29))); // 7d08
                v35 = asuint(mad(1.05f, asfloat(v28), asfloat(v35))); // 7d10
                v32 = asuint(mad(-1.05f, asfloat(v28), asfloat(v32))); // 7d18
                v30 = asuint(mad(1.05f, asfloat(v28), asfloat(v30))); // 7d20
                v31 = uint(asfloat(v33)); // 7d28
                v29 = uint(asfloat(v29)); // 7d2c
                v33 = uint(asfloat(v35)); // 7d30
                v28 = uint(asfloat(v32)); // 7d34
                v32 = uint(asfloat(v34)); // 7d38
                v30 = uint(asfloat(v30)); // 7d3c
                v31 = v31 >> (0x1u & 31u); // 7d40
                v33 = v33 >> (0x1u & 31u); // 7d44
                v28 = v28 >> (0x1u & 31u); // 7d48
                v32 = v32 >> (0x1u & 31u); // 7d4c
                v29 = v29 >> (0x1u & 31u); // 7d50
                v30 = v30 >> (0x1u & 31u); // 7d54
                v34 = asuint(tex(e_0_6a0).Load(int3(int2(v28, v31), 0)).x); // 7d5c
                v35 = asuint(tex(e_0_6a0).Load(int3(int2(v32, v33), 0)).x); // 7d68
                v36 = asuint(tex(e_0_6a0).Load(int3(int2(v30, v29), 0)).x); // 7d74
                v37 = asuint(tex(e_0_6a0).Load(int3(int2(v28, v29), 0)).x); // 7d80
                v32 = utex(e_0_6e0).Load(int3(int2(v32, v33), 0)).x; // 7d8c
                v31 = utex(e_0_6e0).Load(int3(int2(v28, v31), 0)).x; // 7d98
                v30 = utex(e_0_6e0).Load(int3(int2(v30, v29), 0)).x; // 7da4
                v28 = utex(e_0_6e0).Load(int3(int2(v28, v29), 0)).x; // 7db0
                v21 = utex(e_0_6e0).Load(int3(int2(v22, v21), 0)).x; // 7dbc
                v29 = asuint((1.0f / abs(asfloat(v34)))); // 7dcc
                v22 = asuint((1.0f / abs(asfloat(v35)))); // 7dd8
                v35 = asuint(float(v32 & 0xffu)); // 7de4
                v32 = (v32 >> 13u) & 0x1u; // 7de8
                v38 = (v28 >> 13u) & 0x1u; // 7df4
                v33 = asuint((1.0f / abs(asfloat(v36)))); // 7dfc
                v29 = asuint(mad((-abs(asfloat(v25))), asfloat(v29), 1.0f)); // 7e04
                v36 = (v31 >> 13u) & 0x1u; // 7e0c
                v32 = asuint(float(v32 & 0xffu)); // 7e14
                v34 = asuint((1.0f / abs(asfloat(v37)))); // 7e18
                v22 = asuint(mad((-abs(asfloat(v25))), asfloat(v22), 1.0f)); // 7e20
                m8 = (0.075f > abs(asfloat(v29))); // 7e28
                v29 = asuint((0.003921569f * asfloat(v35))); // 7e34
                v37 = (v30 >> 13u) & 0x1u; // 7e3c
                v36 = asuint(float(v36 & 0xffu)); // 7e44
                m2 = (0.075f > abs(asfloat(v22))); // 7e48
                v22 = asuint(float(v31 & 0xffu)); // 7e54
                v31 = asuint(mad((-abs(asfloat(v25))), asfloat(v33), 1.0f)); // 7e58
                v33 = m8 ? 0x3f800000u : 0x0u; // 7e60
                v25 = asuint(mad((-abs(asfloat(v25))), asfloat(v34), 1.0f)); // 7e68
                v35 = m2 ? 0x3f800000u : 0x0u; // 7e70
                v22 = asuint((0.003921569f * asfloat(v22))); // 7e78
                m2 = (0.075f > abs(asfloat(v31))); // 7e80
                v29 = asuint((asfloat(v29) * asfloat(v29))); // 7e8c
                v30 = asuint(float(v30 & 0xffu)); // 7e90
                v31 = asuint((asfloat(v33) + asfloat(v35))); // 7e94
                v32 = asuint((asfloat(v36) + asfloat(v32))); // 7e98
                v34 = m2 ? 0x3f800000u : 0x0u; // 7e9c
                m2 = (0.075f > abs(asfloat(v25))); // 7ea4
                v36 = asuint(float(v37 & 0xffu)); // 7eb0
                v25 = asuint(float(v28 & 0xffu)); // 7eb4
                v28 = asuint((0.003921569f * asfloat(v30))); // 7eb8
                v29 = asuint(mul_leg(asfloat(v29), asfloat(v35))); // 7ec0
                v22 = asuint((asfloat(v22) * asfloat(v22))); // 7ec4
                v30 = m2 ? 0x3f800000u : 0x0u; // 7ec8
                v31 = asuint((asfloat(v31) + asfloat(v34))); // 7ed0
                v35 = v21 >> (0xdu & 31u); // 7ed8
                v37 = asuint(float(v38 & 0xffu)); // 7edc
                v32 = asuint((asfloat(v32) + asfloat(v36))); // 7ee0
                v21 = asuint(float(v21 & 0xffu)); // 7ee4
                v25 = asuint((0.003921569f * asfloat(v25))); // 7ee8
                v29 = asuint(mad(asfloat(v22), asfloat(v33), asfloat(v29))); // 7ef0
                v22 = asuint((asfloat(v31) + asfloat(v30))); // 7ef4
                v28 = asuint((asfloat(v28) * asfloat(v28))); // 7ef8
                v31 = 0x1u & v35; // 7efc
                v32 = asuint((asfloat(v32) + asfloat(v37))); // 7f00
                v21 = asuint((0.003921569f * asfloat(v21))); // 7f04
                v25 = asuint((asfloat(v25) * asfloat(v25))); // 7f0c
                v29 = asuint(mad(asfloat(v28), asfloat(v34), asfloat(v29))); // 7f10
                v33 = asuint((1.0f / asfloat(v22))); // 7f14
                vcc = (0x1u == v31); // 7f18
                m2 = (0.0f < asfloat(v32)); // 7f1c
                v21 = asuint((asfloat(v21) * asfloat(v21))); // 7f24
                v29 = asuint(mad(asfloat(v25), asfloat(v30), asfloat(v29))); // 7f28
                vcc = (vcc || m2); // 7f2c
                m2 = (0.0f == asfloat(v22)); // 7f30
                v21 = vcc ? 0x0u : v21; // 7f38
                v25 = asuint(mul_leg(asfloat(v29), asfloat(v33))); // 7f40
                v21 = m2 ? v21 : v25; // 7f44
                v22 = asuint(saturate((asfloat(v21) + asfloat(v27)))); // 7f4c
                v27 = vcc ? v21 : v22; // 7f54
            }
            v22 = asuint(mul_leg(asfloat(v27), asfloat(v20))); // 7f90
            v21 = asuint(mul_leg(asfloat(v27), asfloat(v20))); // 7f94
            v20 = v22; // 7f98
        }
        vcc = (0.0001f < asfloat(v20)); // 7fa0
        m2 = (0.0001f < asfloat(v21)); // 7fa8
        m2 = (vcc || m2); // 7fb4
        m30 = true; // 7fb8
        g11t = m2;
    }
    if (g11t)
    {
        v21 = v8 >> (0x3u & 31u); // 7fd0
        v22 = 0x3u & v8; // 7fd4
        v25 = asuint(saturate(mad(asfloat(v26), -2.0f, 1.0f))); // 7fd8
        v26 = asuint(mul_leg(asfloat(v6), asfloat(v2))); // 7fe0
        v21 = 0x1u & v21; // 7fe4
        vcc = (0x1u == v22); // 7fe8
        m2 = (0.0f == asfloat(v25)); // 7fec
        v22 = asuint(mul_leg(asfloat(v5), asfloat(v2))); // 7ff4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7ffc
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 8004
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 800c
        m8 = (0x1u == v21); // 8018
        v21 = asuint(mul_leg(asfloat(v7), asfloat(v2))); // 8020
        m10 = (vcc || m8); // 8024
        vcc = (m10 && m2); // 8028
        v11 = asuint(mad(asfloat(s19), asfloat(v26), asfloat(v11))); // 8030
        v9 = asuint(mad(asfloat(s19), asfloat(v21), asfloat(v9))); // 8034
        v10 = asuint(mad(asfloat(s19), asfloat(v22), asfloat(v10))); // 8038
        scc = s20 != 0x0u; // 803c
        m32 = scc; // 8040
        m10 = true; // 8044
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 8058
            v21 = s15; // 8064
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 807c
            v21 = asuint(mad(asfloat(s15), asfloat(v25), asfloat(s17))); // 8088
        }
        v26 = s16; // 8094
        v27 = s18; // 8098
        m10 = true; // 809c
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 80b0
            v27 = s15; // 80bc
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 80d4
            v27 = asuint(mad(asfloat(s15), asfloat(v25), asfloat(v27))); // 80e0
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 80f4
        m10 = true; // 80fc
        if (vcc)
        {
            v22 = s18; // 8108
        }
        else
        {
            v22 = asuint(mad(asfloat(s17), asfloat(v25), asfloat(s16))); // 8118
        }
        m10 = true; // 8124
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 813c
            v28 = s15; // 8148
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 8164
            v28 = asuint(mad(asfloat(s15), asfloat(v25), asfloat(v26))); // 8170
        }
        m10 = !m2; // 817c
        cnd = m10; // 8180
        m10 = true; // 8180
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8194
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 819c
            v26 = asuint((asfloat(s17) - asfloat(s16))); // 81a8
            v29 = asuint((asfloat(v2) - asfloat(s16))); // 81b0
            v26 = asuint((1.0f / asfloat(v26))); // 81b4
            v26 = asuint(saturate(mul_leg(asfloat(v29), asfloat(v26)))); // 81b8
            v29 = asuint(mad(-2.0f, asfloat(v26), 3.0f)); // 81c0
            v26 = asuint((asfloat(v26) * asfloat(v26))); // 81c8
            v26 = asuint(mul_leg(asfloat(v26), asfloat(v29))); // 81cc
            v29 = asuint((asfloat(s18) - asfloat(v22))); // 81d0
            v22 = asuint(mad(asfloat(v26), asfloat(v29), asfloat(v22))); // 81d4
            v29 = asuint((asfloat(s19) - asfloat(v28))); // 81d8
            v28 = asuint(mad(asfloat(v29), asfloat(v26), asfloat(v28))); // 81dc
            v29 = asuint((asfloat(s15) - asfloat(v27))); // 81e0
            v27 = asuint(mad(asfloat(v29), asfloat(v26), asfloat(v27))); // 81e4
        }
        v26 = 0x3f666666u; // 81ec
        m8 = !m8; // 81f4
        m16 = true; // 81fc
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 8210
            v26 = s8; // 821c
        }
        v8 = v8 >> (0x6u & 31u); // 8224
        v8 = 0x1u & v8; // 8228
        m8 = (0x1u == v8); // 822c
        m8 = (m8 || vcc); // 8234
        m16 = true; // 8238
        if (m8)
        {
            v8 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 8240
            s8 = 0x3ba3d70au; // 8244
            v12 = asuint(mad(0.005f, asfloat(v24), asfloat(s8))); // 824c
            v8 = asuint(mad(asfloat(v19), asfloat(v6), asfloat(v8))); // 8258
            v8 = asuint(mad(asfloat(v17), asfloat(v5), asfloat(v8))); // 825c
            v8 = asuint((asfloat(v8) * asfloat(v8))); // 8260
            v8 = asuint(saturate(mad((-asfloat(v8)), asfloat(v8), 1.0f))); // 8264
            v8 = asuint(mul_leg(asfloat(v8), asfloat(v12))); // 826c
            v11 = asuint(mad(asfloat(v8), asfloat(v19), asfloat(v11))); // 8270
            v9 = asuint(mad(asfloat(v8), asfloat(v16), asfloat(v9))); // 8274
            v10 = asuint(mad(asfloat(v8), asfloat(v17), asfloat(v10))); // 8278
        }
        else
        {
            v8 = 0xc20u & v12; // 8284
            m10 = (0x5u != v23); // 828c
            m8 = (0x0u == v8); // 8294
            m0 = (m0 && m8); // 829c
            m0 = (m0 && m10); // 82a0
            cnd = m0; // 82a4
            m0 = true; // 82a4
            if (cnd)
            {
                v8 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 82a8
                s8 = 0x3ba3d70au; // 82ac
                v12 = asuint(mad(0.005f, asfloat(v24), asfloat(s8))); // 82b4
                v8 = asuint(mad(asfloat(v19), asfloat(v6), asfloat(v8))); // 82c0
                v8 = asuint(mad(asfloat(v17), asfloat(v5), asfloat(v8))); // 82c4
                v8 = asuint((asfloat(v8) * asfloat(v8))); // 82c8
                v8 = asuint(saturate(mad((-asfloat(v8)), asfloat(v8), 1.0f))); // 82cc
                v8 = asuint(mul_leg(asfloat(v8), asfloat(v12))); // 82d4
                v11 = asuint(mad(asfloat(v8), asfloat(v19), asfloat(v11))); // 82d8
                v9 = asuint(mad(asfloat(v8), asfloat(v16), asfloat(v9))); // 82dc
                v10 = asuint(mad(asfloat(v8), asfloat(v17), asfloat(v10))); // 82e0
            }
            else
            {
                s8 = 0x3ba3d70au; // 82ac
            }
        }
        v8 = 0x3ecccccdu; // 82f0
        v8 = vcc ? v8 : 0x40200000u; // 82f8
        v19 = asuint(max(asfloat(v2), asfloat(v8))); // 8300
        v8 = asuint(sqrt(asfloat(v27))); // 8304
        v19 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // 8308
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 8310
        cnd = m2; // 8318
        m2 = true; // 8318
        if (cnd)
        {
            v16 = 0x3e4ccccdu; // 8320
            v16 = vcc ? v16 : 0x41000000u; // 8328
            v17 = asuint(min(asfloat(v16), asfloat(v19))); // 8330
            v16 = s8; // 8338
        }
        else
        {
            v16 = asuint(mad(0.65f, asfloat(v25), 1.0f)); // 8344
            s0 = s8 & 0xffffffefu; // 8354
            scc = s0 != 0u; // 8354
            v17 = s0; // 835c
            m0 = (asfloat(v25) > asfloat(v24)); // 8360
            v12 = asuint(mad(asfloat(v19), asfloat(v16), -8.0f)); // 8368
            v16 = m0 ? v17 : s8; // 8370
            v17 = asuint(mad(asfloat(v12), asfloat(v25), 8.0f)); // 8378
        }
        v19 = asuint(mul_leg(asfloat(s13), asfloat(v7))); // 8384
        v7 = asuint(mul_leg(asfloat(s12), asfloat(v17))); // 8388
        v12 = asuint(mul_leg(asfloat(s13), asfloat(v17))); // 838c
        v17 = asuint(mul_leg(asfloat(s14), asfloat(v17))); // 8390
        m8 = !vcc; // 8398
        v19 = asuint(mad(asfloat(s12), asfloat(v6), asfloat(v19))); // 839c
        v6 = 0xfffffffdu + v23; // 83a0
        v19 = asuint(mad(asfloat(s14), asfloat(v5), asfloat(v19))); // 83a4
        m0 = (0x1u < v6); // 83a8
        v6 = 0x3c4ccccdu; // 83b0
        m2 = (asfloat(0x80000000u) > asfloat(v19)); // 83b8
        m0 = (m0 && m8); // 83c4
        v5 = m2 ? 0x3f800000u : 0x0u; // 83c8
        m8 = true; // 83d0
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 83e4
            v6 = s0; // 83f0
        }
        v19 = 0x3f933333u; // 8410
        v25 = asuint((asfloat(v11) - asfloat(v7))); // 8418
        v12 = asuint((asfloat(v9) - asfloat(v12))); // 841c
        v30 = m32 ? 0x40000000u : 0x3f800000u; // 8420
        v17 = asuint((asfloat(v10) - asfloat(v17))); // 8428
        v7 = vcc ? v19 : 0x3fa00000u; // 842c
        v23 = 0x40c00000u; // 8434
        v29 = v16 >> (0x2u & 31u); // 843c
        v31 = v16 >> (0x9u & 31u); // 8440
        v23 = vcc ? v23 : 0x42000000u; // 8444
        v31 = 0x1u & v31; // 844c
        v23 = asuint((1.0f / asfloat(v23))); // 8450
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8458
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 8458
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8458
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 8458
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s36 = t.x; s37 = t.y; } // 8460
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // 8468
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s34 = t.x; s35 = t.y; } // 8470
        v19 = asuint(mul_leg(asfloat(s11), asfloat(v25))); // 847c
        v27 = asuint(mul_leg(asfloat(s9), asfloat(v25))); // 8480
        v28 = asuint(mul_leg(asfloat(s8), asfloat(v25))); // 8484
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s8 = t.x; s9 = t.y; } // 8488
        v33 = asuint(mul_leg(asfloat(s37), asfloat(v11))); // 8490
        v19 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(v19))); // 8494
        v27 = asuint(mad(asfloat(s13), asfloat(v12), asfloat(v27))); // 8498
        v28 = asuint(mad(asfloat(s12), asfloat(v12), asfloat(v28))); // 849c
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s0 = t.x; s1 = t.y; } // 84a0
        v25 = asuint(mul_leg(asfloat(s10), asfloat(v25))); // 84a8
        v19 = asuint(mad(asfloat(s19), asfloat(v17), asfloat(v19))); // 84ac
        v27 = asuint(mad(asfloat(s17), asfloat(v17), asfloat(v27))); // 84b0
        v28 = asuint(mad(asfloat(s16), asfloat(v17), asfloat(v28))); // 84b4
        v33 = asuint(mad(asfloat(s33), asfloat(v9), asfloat(v33))); // 84b8
        v11 = asuint(mul_leg(asfloat(s36), asfloat(v11))); // 84bc
        v19 = asuint((asfloat(s23) + asfloat(v19))); // 84c0
        v27 = asuint(((-asfloat(s21)) - asfloat(v27))); // 84c4
        v28 = asuint((asfloat(s20) + asfloat(v28))); // 84cc
        v25 = asuint(mad(asfloat(s14), asfloat(v12), asfloat(v25))); // 84d0
        v33 = asuint(mad(asfloat(s35), asfloat(v10), asfloat(v33))); // 84d4
        v32 = asuint((1.0f / asfloat(v19))); // 84d8
        v34 = asuint(((asfloat(v27) + asfloat(v19)) * 0.5f)); // 84dc
        v19 = asuint(((asfloat(v28) + asfloat(v19)) * 0.5f)); // 84e4
        v11 = asuint(mad(asfloat(s32), asfloat(v9), asfloat(v11))); // 84ec
        v25 = asuint(mad(asfloat(s18), asfloat(v17), asfloat(v25))); // 84f0
        v12 = asuint((asfloat(s9) + asfloat(v33))); // 84f8
        v11 = asuint(mad(asfloat(s34), asfloat(v10), asfloat(v11))); // 84fc
        v10 = asuint((asfloat(s22) + asfloat(v25))); // 8500
        v27 = asuint(mad(asfloat(v34), asfloat(v32), (-asfloat(v4)))); // 8504
        v9 = asuint(mad(asfloat(v19), asfloat(v32), (-asfloat(v3)))); // 850c
        v17 = asuint((1.0f / asfloat(v12))); // 8514
        v12 = 0x1u & v29; // 8518
        v33 = asuint((asfloat(s8) + asfloat(v11))); // 851c
        v28 = asuint(mul_leg(asfloat(v27), asfloat(v23))); // 8520
        v27 = asuint(mul_leg(asfloat(v9), asfloat(v23))); // 8524
        v29 = asuint(mul_leg(asfloat(v10), asfloat(v32))); // 8528
        vcc = (0x1u == v12); // 852c
        v12 = 0xffffffffu; // 8530
        v9 = asuint(mul_leg(asfloat(s1), asfloat(v28))); // 8534
        v25 = asuint(mul_leg(asfloat(s0), asfloat(v27))); // 8538
        v11 = asuint(mad(asfloat(v17), (-asfloat(v33)), asfloat(v29))); // 853c
        v10 = vcc ? v22 : v21; // 8544
        v22 = asuint(mul_leg(asfloat(v33), asfloat(v17))); // 8548
        v9 = asuint((asfloat(v9) * asfloat(v9))); // 854c
        v33 = asuint(mul_leg(asfloat(v28), asfloat(v30))); // 8550
        v19 = asuint(mul_leg(asfloat(v19), asfloat(v32))); // 8554
        v17 = asuint(mul_leg(asfloat(v34), asfloat(v32))); // 8558
        m0 = true; // 855c
        v9 = asuint(mad(asfloat(v25), asfloat(v25), asfloat(v9))); // 8560
        v25 = asuint(mul_leg(asfloat(v11), asfloat(v23))); // 8564
        v11 = vcc ? v26 : v8; // 8568
        v26 = asuint(mul_leg(asfloat(v27), asfloat(v30))); // 856c
        v9 = asuint(rsqrt(asfloat(v9))); // 8570
        v30 = asuint(mul_leg(asfloat(v25), asfloat(v30))); // 8574
        v3 = asuint(mad(asfloat(v26), asfloat(v9), asfloat(v3))); // 8578
        v4 = asuint(mad(asfloat(v33), asfloat(v9), asfloat(v4))); // 857c
        v22 = asuint(mad(asfloat(v30), asfloat(v9), asfloat(v22))); // 8580
        v9 = 0x3f800000u; // 8584
        if (0x1u == v31)
        {
            v9 = asuint((asfloat(v29) - asfloat(v22))); // 858c
            v12 = asuint((asfloat(v22) - asfloat(v9))); // 8590
            v9 = asuint(max(abs(asfloat(v9)), asfloat(v12))); // 8594
            v12 = 0x0u; // 859c
        }
        v26 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v3))); // 85ac
        v29 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v4))); // 85b4
        v31 = 0x20u & v16; // 85bc
        v30 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 85c0
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 85cc
        s1 = 0xc00000u; // 85d4
        s2 = 0x14000000u; // 85dc
        s3 = 0x0u; // 85e0
        s0 = s0 << 0x5u; // 85e8
        h8 = s0; // 85ec
        s0 = 0x1b6u; // 85f4
        m6 = true; // 85f8
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v29)), 0.0f).x); // 8600
        vcc = (0.0f > asfloat(v26)); // 8610
        v29 = 0x7fffffffu & v26; // 8614
        v26 = vcc ? v8 : v11; // 861c
        g12t = (0x0u == v31);
        g12f = !((0x0u == v31));
    }
    if (g12t)
    {
        m2 = true; // 8628
        if (0xffffffffu == v12)
        {
            v17 = asuint((asfloat(s59) + 1.0f)); // 8634
            v19 = vcc ? v10 : v21; // 863c
            m16 = true; // 8640
            v31 = asuint((asfloat(v17) - asfloat(v29))); // 8644
            v32 = asuint((asfloat(v17) - asfloat(v30))); // 8648
            v17 = 0x3f800000u; // 864c
            v19 = asuint(mul_leg(asfloat(v19), asfloat(v31))); // 8650
            if (asfloat(v32) < asfloat(v19))
            {
                m0 = (asfloat(v29) < asfloat(v30)); // 8658
                v17 = m0 ? 0x0u : 0xbf800000u; // 8660
                v17 = asuint(mad(asfloat(v17), asfloat(v26), 1.0f)); // 8668
            }
            else
            {
                m0 = false; // 8658
            }
            m0 = false; // 8688
        }
        else
        {
            v30 = asuint(mad(asfloat(v9), asfloat(v23), asfloat(v30))); // 8678
            v17 = asuint(mul_leg(asfloat(v9), asfloat(v23))); // 867c
            v26 = asuint((1.0f - asfloat(v26))); // 8680
            v19 = asuint((asfloat(v30) - asfloat(v29))); // 8684
            m0 = (abs(asfloat(v19)) < asfloat(v17)); // 8688
            v17 = m0 ? v26 : 0x3f800000u; // 8690
        }
        v26 = asuint((asfloat(v4) + asfloat(v28))); // 869c
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 86a0
        v19 = asuint((asfloat(v3) + asfloat(v27))); // 86a4
        v29 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 86a8
        s0 = 0x1b6u; // 86ac
        s1 = 0xc00000u; // 86b0
        v4 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v26))); // 86b8
        s2 = 0x14000000u; // 86c0
        v3 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v19))); // 86c4
        s3 = 0x0u; // 86cc
        v27 = asuint((asfloat(v22) + asfloat(v25))); // 86d0
        v30 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 86d4
        v4 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v4)), 0.0f).x); // 86d8
        v3 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 86e0
        m2 = true; // 86e4
        v22 = asuint(mad(asfloat(v30), asfloat(v24), asfloat(v27))); // 86e8
        m0 = (0.0f > asfloat(v4)); // 86f4
        v23 = 0x7fffffffu & v4; // 86fc
        v4 = m0 ? v8 : v11; // 8704
        if (0xffffffffu == v12)
        {
            v25 = asuint((asfloat(s59) + 1.0f)); // 8714
            v31 = m0 ? v10 : v21; // 871c
            m16 = true; // 8724
            v32 = asuint((asfloat(v25) - asfloat(v23))); // 8728
            v25 = asuint((asfloat(v25) - asfloat(v22))); // 872c
            v32 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 8730
            v31 = 0x3f800000u; // 8734
            if (asfloat(v25) < asfloat(v32))
            {
                m0 = (asfloat(v23) < asfloat(v22)); // 873c
                v22 = m0 ? 0x0u : 0xbf800000u; // 8744
                v31 = asuint(mad(asfloat(v22), asfloat(v4), 1.0f)); // 874c
            }
            else
            {
                m0 = false; // 873c
            }
            m0 = false; // 876c
        }
        else
        {
            v22 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v22))); // 875c
            v25 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 8760
            v4 = asuint((1.0f - asfloat(v4))); // 8764
            v22 = asuint((asfloat(v22) - asfloat(v23))); // 8768
            m0 = (abs(asfloat(v22)) < asfloat(v25)); // 876c
            v31 = m0 ? v4 : 0x3f800000u; // 8774
        }
        v22 = asuint((asfloat(v26) + asfloat(v28))); // 8780
        v26 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 8784
        v4 = asuint((asfloat(v19) + asfloat(v29))); // 8788
        v25 = asuint(mul_leg(asfloat(v29), asfloat(v7))); // 878c
        s0 = 0x1b6u; // 8790
        s1 = 0xc00000u; // 8794
        v23 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v22))); // 879c
        s2 = 0x14000000u; // 87a4
        v19 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v4))); // 87a8
        s3 = 0x0u; // 87b0
        v28 = asuint(mul_leg(asfloat(v3), asfloat(v7))); // 87b4
        v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v19), asfloat(v23)), 0.0f).x); // 87b8
        v23 = asuint((asfloat(v27) + asfloat(v30))); // 87c4
        v27 = asuint(mul_leg(asfloat(v30), asfloat(v7))); // 87c8
        v19 = asuint(mul_leg(asfloat(v31), asfloat(v17))); // 87cc
        m2 = true; // 87d0
        v17 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v23))); // 87d4
        m0 = (0.0f > asfloat(v29)); // 87e0
        v30 = 0x7fffffffu & v29; // 87e8
        v29 = m0 ? v8 : v11; // 87f0
        if (0xffffffffu == v12)
        {
            v3 = asuint((asfloat(s59) + 1.0f)); // 8800
            v31 = m0 ? v10 : v21; // 8808
            m16 = true; // 8810
            v32 = asuint((asfloat(v3) - asfloat(v30))); // 8814
            v33 = asuint((asfloat(v3) - asfloat(v17))); // 8818
            v3 = 0x3f800000u; // 881c
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 8820
            if (asfloat(v33) < asfloat(v31))
            {
                m0 = (asfloat(v30) < asfloat(v17)); // 8828
                v3 = m0 ? 0x0u : 0xbf800000u; // 8830
                v3 = asuint(mad(asfloat(v3), asfloat(v29), 1.0f)); // 8838
            }
            else
            {
                m0 = false; // 8828
            }
            m0 = false; // 8858
        }
        else
        {
            v17 = asuint(mad(asfloat(v9), asfloat(v28), asfloat(v17))); // 8848
            v3 = asuint(mul_leg(asfloat(v9), asfloat(v28))); // 884c
            v29 = asuint((1.0f - asfloat(v29))); // 8850
            v17 = asuint((asfloat(v17) - asfloat(v30))); // 8854
            m0 = (abs(asfloat(v17)) < asfloat(v3)); // 8858
            v3 = m0 ? v29 : 0x3f800000u; // 8860
        }
        v29 = asuint((asfloat(v4) + asfloat(v25))); // 886c
        v30 = asuint((asfloat(v22) + asfloat(v26))); // 8870
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8874
        v26 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 8878
        s0 = 0x1b6u; // 887c
        s1 = 0xc00000u; // 8880
        s2 = 0x14000000u; // 8888
        v4 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v29))); // 888c
        v17 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v30))); // 8894
        s3 = 0x0u; // 889c
        v3 = asuint(mul_leg(asfloat(v19), asfloat(v3))); // 88a0
        v19 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 88a4
        v22 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v17)), 0.0f).x); // 88a8
        v4 = asuint((asfloat(v23) + asfloat(v27))); // 88b4
        v17 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 88b8
        m2 = true; // 88bc
        v23 = asuint(mad(asfloat(v17), asfloat(v24), asfloat(v4))); // 88c0
        m0 = (0.0f > asfloat(v22)); // 88cc
        v28 = 0x7fffffffu & v22; // 88d4
        v22 = m0 ? v8 : v11; // 88dc
        if (0xffffffffu == v12)
        {
            v27 = asuint((asfloat(s59) + 1.0f)); // 88ec
            v31 = m0 ? v10 : v21; // 88f4
            m16 = true; // 88fc
            v32 = asuint((asfloat(v27) - asfloat(v28))); // 8900
            v33 = asuint((asfloat(v27) - asfloat(v23))); // 8904
            v27 = 0x3f800000u; // 8908
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 890c
            if (asfloat(v33) < asfloat(v31))
            {
                m0 = (asfloat(v28) < asfloat(v23)); // 8914
                v23 = m0 ? 0x0u : 0xbf800000u; // 891c
                v27 = asuint(mad(asfloat(v23), asfloat(v22), 1.0f)); // 8924
            }
            else
            {
                m0 = false; // 8914
            }
            m0 = false; // 8944
        }
        else
        {
            v23 = asuint(mad(asfloat(v9), asfloat(v19), asfloat(v23))); // 8934
            v27 = asuint(mul_leg(asfloat(v9), asfloat(v19))); // 8938
            v22 = asuint((1.0f - asfloat(v22))); // 893c
            v23 = asuint((asfloat(v23) - asfloat(v28))); // 8940
            m0 = (abs(asfloat(v23)) < asfloat(v27)); // 8944
            v27 = m0 ? v22 : 0x3f800000u; // 894c
        }
        v22 = asuint((asfloat(v29) + asfloat(v25))); // 8958
        v23 = asuint((asfloat(v30) + asfloat(v26))); // 895c
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8960
        v26 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 8964
        s0 = 0x1b6u; // 8968
        s1 = 0xc00000u; // 896c
        s2 = 0x14000000u; // 8974
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 8978
        v29 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v23))); // 8980
        s3 = 0x0u; // 8988
        v16 = 0x10u & v16; // 898c
        v4 = asuint((asfloat(v4) + asfloat(v17))); // 8990
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v27))); // 8994
        v28 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v28), asfloat(v29)), 0.0f).x); // 8998
        m0 = (0x0u == v16); // 89a4
        v16 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 89ac
        v17 = asuint(mul_leg(asfloat(v19), asfloat(v7))); // 89b0
        m2 = (0.0f > asfloat(v28)); // 89b8
        v28 = 0x7fffffffu & v28; // 89c0
        m16 = (m0 || m2); // 89c8
        v29 = m16 ? 0x3f800000u : 0x0u; // 89cc
        m16 = true; // 89d4
        v30 = asuint(mul_leg(asfloat(v29), asfloat(v11))); // 89d8
        v29 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 89dc
        v19 = m2 ? v8 : v30; // 89e4
        if (0xffffffffu == v12)
        {
            v27 = asuint((asfloat(s59) + 1.0f)); // 89f4
            v30 = m2 ? v10 : v21; // 89fc
            m18 = true; // 8a04
            v31 = asuint((asfloat(v27) - asfloat(v28))); // 8a08
            v32 = asuint((asfloat(v27) - asfloat(v29))); // 8a0c
            v27 = 0x3f800000u; // 8a10
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8a14
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v28) < asfloat(v29)); // 8a1c
                v27 = m2 ? 0x0u : 0xbf800000u; // 8a24
                v27 = asuint(mad(asfloat(v19), asfloat(v27), 1.0f)); // 8a2c
            }
            else
            {
                m2 = false; // 8a1c
            }
            m2 = false; // 8a4c
        }
        else
        {
            v29 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v29))); // 8a3c
            v27 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 8a40
            v19 = asuint((1.0f - asfloat(v19))); // 8a44
            v28 = asuint((asfloat(v29) - asfloat(v28))); // 8a48
            m2 = (abs(asfloat(v28)) < asfloat(v27)); // 8a4c
            v27 = m2 ? v19 : 0x3f800000u; // 8a54
        }
        v19 = asuint((asfloat(v22) + asfloat(v25))); // 8a60
        v22 = asuint((asfloat(v23) + asfloat(v26))); // 8a64
        v23 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8a68
        v25 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 8a6c
        s16 = 0x1b6u; // 8a70
        s17 = 0xc00000u; // 8a74
        s18 = 0x14000000u; // 8a7c
        v26 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 8a80
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 8a88
        s19 = 0x0u; // 8a90
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 8a94
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 8a98
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v27))); // 8a9c
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v28)), 0.0f).x); // 8aa0
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 8aac
        m2 = (0.0f > asfloat(v26)); // 8ab4
        v29 = 0x7fffffffu & v26; // 8abc
        m16 = (m0 || m2); // 8ac4
        v28 = m16 ? 0x3f800000u : 0x0u; // 8ac8
        m16 = true; // 8ad0
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v11))); // 8ad4
        v28 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 8ad8
        v27 = m2 ? v8 : v30; // 8ae0
        if (0xffffffffu == v12)
        {
            v26 = asuint((asfloat(s59) + 1.0f)); // 8af0
            v30 = m2 ? v10 : v21; // 8af8
            m18 = true; // 8b00
            v31 = asuint((asfloat(v26) - asfloat(v29))); // 8b04
            v32 = asuint((asfloat(v26) - asfloat(v28))); // 8b08
            v26 = 0x3f800000u; // 8b0c
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8b10
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v28)); // 8b18
                v26 = m2 ? 0x0u : 0xbf800000u; // 8b20
                v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 8b28
            }
            else
            {
                m2 = false; // 8b18
            }
            m2 = false; // 8b48
        }
        else
        {
            v28 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v28))); // 8b38
            v26 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 8b3c
            v27 = asuint((1.0f - asfloat(v27))); // 8b40
            v28 = asuint((asfloat(v28) - asfloat(v29))); // 8b44
            m2 = (abs(asfloat(v28)) < asfloat(v26)); // 8b48
            v26 = m2 ? v27 : 0x3f800000u; // 8b50
        }
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 8b5c
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 8b60
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 8b64
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8b68
        s16 = 0x1b6u; // 8b6c
        s17 = 0xc00000u; // 8b70
        s18 = 0x14000000u; // 8b78
        v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 8b7c
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 8b84
        s19 = 0x0u; // 8b8c
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 8b90
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 8b94
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 8b98
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 8b9c
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 8ba8
        m2 = (0.0f > asfloat(v27)); // 8bb0
        v29 = 0x7fffffffu & v27; // 8bb8
        m16 = (m0 || m2); // 8bc0
        v28 = m16 ? 0x3f800000u : 0x0u; // 8bc4
        m16 = true; // 8bcc
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v11))); // 8bd0
        v28 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 8bd4
        v27 = m2 ? v8 : v30; // 8bdc
        if (0xffffffffu == v12)
        {
            v26 = asuint((asfloat(s59) + 1.0f)); // 8bec
            v30 = m2 ? v10 : v21; // 8bf4
            m18 = true; // 8bfc
            v31 = asuint((asfloat(v26) - asfloat(v29))); // 8c00
            v32 = asuint((asfloat(v26) - asfloat(v28))); // 8c04
            v26 = 0x3f800000u; // 8c08
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8c0c
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v28)); // 8c14
                v26 = m2 ? 0x0u : 0xbf800000u; // 8c1c
                v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 8c24
            }
            else
            {
                m2 = false; // 8c14
            }
            m2 = false; // 8c44
        }
        else
        {
            v28 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v28))); // 8c34
            v26 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 8c38
            v27 = asuint((1.0f - asfloat(v27))); // 8c3c
            v28 = asuint((asfloat(v28) - asfloat(v29))); // 8c40
            m2 = (abs(asfloat(v28)) < asfloat(v26)); // 8c44
            v26 = m2 ? v27 : 0x3f800000u; // 8c4c
        }
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 8c58
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 8c5c
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 8c60
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8c64
        s16 = 0x1b6u; // 8c68
        s17 = 0xc00000u; // 8c6c
        s18 = 0x14000000u; // 8c74
        v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 8c78
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 8c80
        s19 = 0x0u; // 8c88
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 8c8c
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 8c90
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 8c94
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 8c98
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 8ca4
        v29 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 8ca8
        m2 = (0.0f > asfloat(v27)); // 8cb4
        m16 = (m0 || m2); // 8cbc
        v28 = m16 ? 0x3f800000u : 0x0u; // 8cc0
        m16 = true; // 8cc8
        v30 = asuint(mul_leg(asfloat(v28), asfloat(v11))); // 8ccc
        v28 = 0x7fffffffu & v27; // 8cd0
        v27 = m2 ? v8 : v30; // 8cd8
        if (0xffffffffu == v12)
        {
            v26 = asuint((asfloat(s59) + 1.0f)); // 8ce8
            v30 = m2 ? v10 : v21; // 8cf0
            m18 = true; // 8cf8
            v31 = asuint((asfloat(v26) - asfloat(v28))); // 8cfc
            v32 = asuint((asfloat(v26) - asfloat(v29))); // 8d00
            v26 = 0x3f800000u; // 8d04
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8d08
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v28) < asfloat(v29)); // 8d10
                v26 = m2 ? 0x0u : 0xbf800000u; // 8d18
                v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 8d20
            }
            else
            {
                m2 = false; // 8d10
            }
            m2 = false; // 8d40
        }
        else
        {
            v29 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v29))); // 8d30
            v26 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 8d34
            v27 = asuint((1.0f - asfloat(v27))); // 8d38
            v28 = asuint((asfloat(v29) - asfloat(v28))); // 8d3c
            m2 = (abs(asfloat(v28)) < asfloat(v26)); // 8d40
            v26 = m2 ? v27 : 0x3f800000u; // 8d48
        }
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 8d54
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 8d58
        v23 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 8d5c
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8d60
        s16 = 0x1b6u; // 8d64
        s17 = 0xc00000u; // 8d68
        s18 = 0x14000000u; // 8d70
        v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v19))); // 8d74
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 8d7c
        s19 = 0x0u; // 8d84
        v4 = asuint((asfloat(v4) + asfloat(v16))); // 8d88
        v16 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 8d8c
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v26))); // 8d90
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 8d94
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 8da0
        v26 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v4))); // 8da4
        m2 = (0.0f > asfloat(v27)); // 8db0
        v29 = 0x7fffffffu & v27; // 8db8
        m16 = (m0 || m2); // 8dc0
        v28 = m16 ? 0x3f800000u : 0x0u; // 8dc4
        m16 = true; // 8dcc
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v11))); // 8dd0
        v27 = m2 ? v8 : v28; // 8dd4
        if (0xffffffffu == v12)
        {
            v28 = asuint((asfloat(s59) + 1.0f)); // 8de4
            v30 = m2 ? v10 : v21; // 8dec
            m18 = true; // 8df4
            v31 = asuint((asfloat(v28) - asfloat(v29))); // 8df8
            v32 = asuint((asfloat(v28) - asfloat(v26))); // 8dfc
            v28 = 0x3f800000u; // 8e00
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8e04
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v29) < asfloat(v26)); // 8e0c
                v26 = m2 ? 0x0u : 0xbf800000u; // 8e14
                v28 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 8e1c
            }
            else
            {
                m2 = false; // 8e0c
            }
            m2 = false; // 8e3c
        }
        else
        {
            v26 = asuint(mad(asfloat(v9), asfloat(v17), asfloat(v26))); // 8e2c
            v28 = asuint(mul_leg(asfloat(v9), asfloat(v17))); // 8e30
            v27 = asuint((1.0f - asfloat(v27))); // 8e34
            v26 = asuint((asfloat(v26) - asfloat(v29))); // 8e38
            m2 = (abs(asfloat(v26)) < asfloat(v28)); // 8e3c
            v28 = m2 ? v27 : 0x3f800000u; // 8e44
        }
        v22 = asuint((asfloat(v22) + asfloat(v25))); // 8e50
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8e54
        v19 = asuint((asfloat(v19) + asfloat(v23))); // 8e58
        v26 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 8e5c
        s16 = 0x1b6u; // 8e60
        s17 = 0xc00000u; // 8e64
        v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v22))); // 8e6c
        s18 = 0x14000000u; // 8e74
        v23 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v19))); // 8e78
        s19 = 0x0u; // 8e80
        v3 = asuint(mul_leg(asfloat(v3), asfloat(v28))); // 8e84
        v28 = asuint(mul_leg(asfloat(v17), asfloat(v7))); // 8e88
        v29 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v27)), 0.0f).x); // 8e8c
        v23 = asuint((asfloat(v4) + asfloat(v16))); // 8e98
        v27 = asuint(mul_leg(asfloat(v16), asfloat(v7))); // 8e9c
        v17 = asuint(mad(asfloat(v27), asfloat(v24), asfloat(v23))); // 8ea0
        m2 = (0.0f > asfloat(v29)); // 8eac
        v16 = 0x7fffffffu & v29; // 8eb4
        m16 = (m0 || m2); // 8ebc
        v30 = m16 ? 0x3f800000u : 0x0u; // 8ec0
        m16 = true; // 8ec8
        v4 = asuint(mul_leg(asfloat(v30), asfloat(v11))); // 8ecc
        v4 = m2 ? v8 : v4; // 8ed0
        if (0xffffffffu == v12)
        {
            v29 = asuint((asfloat(s59) + 1.0f)); // 8ee0
            v30 = m2 ? v10 : v21; // 8ee8
            m18 = true; // 8ef0
            v31 = asuint((asfloat(v29) - asfloat(v16))); // 8ef4
            v32 = asuint((asfloat(v29) - asfloat(v17))); // 8ef8
            v29 = 0x3f800000u; // 8efc
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8f00
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v16) < asfloat(v17)); // 8f08
                v17 = m2 ? 0x0u : 0xbf800000u; // 8f10
                v29 = asuint(mad(asfloat(v4), asfloat(v17), 1.0f)); // 8f18
            }
            else
            {
                m2 = false; // 8f08
            }
            m2 = false; // 8f38
        }
        else
        {
            v17 = asuint(mad(asfloat(v9), asfloat(v28), asfloat(v17))); // 8f28
            v29 = asuint(mul_leg(asfloat(v9), asfloat(v28))); // 8f2c
            v4 = asuint((1.0f - asfloat(v4))); // 8f30
            v16 = asuint((asfloat(v17) - asfloat(v16))); // 8f34
            m2 = (abs(asfloat(v16)) < asfloat(v29)); // 8f38
            v29 = m2 ? v4 : 0x3f800000u; // 8f40
        }
        v16 = asuint((asfloat(v19) + asfloat(v26))); // 8f4c
        v4 = asuint((asfloat(v22) + asfloat(v25))); // 8f50
        v17 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 8f54
        v19 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 8f58
        s16 = 0x1b6u; // 8f5c
        s17 = 0xc00000u; // 8f60
        s18 = 0x14000000u; // 8f68
        v25 = asuint(mad(asfloat(v17), asfloat(v24), asfloat(v4))); // 8f6c
        v22 = asuint(mad(asfloat(v19), asfloat(v24), asfloat(v16))); // 8f74
        s19 = 0x0u; // 8f7c
        v23 = asuint((asfloat(v23) + asfloat(v27))); // 8f80
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v22), asfloat(v25)), 0.0f).x); // 8f84
        v25 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 8f90
        m2 = (0.0f > asfloat(v26)); // 8f98
        v27 = 0x7fffffffu & v26; // 8fa0
        m16 = (m0 || m2); // 8fa8
        v22 = m16 ? 0x3f800000u : 0x0u; // 8fac
        m16 = true; // 8fb4
        v30 = asuint(mul_leg(asfloat(v22), asfloat(v11))); // 8fb8
        v22 = asuint(mul_leg(asfloat(v3), asfloat(v29))); // 8fbc
        v3 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 8fc0
        v28 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v23))); // 8fc4
        v26 = m2 ? v8 : v30; // 8fcc
        if (0xffffffffu == v12)
        {
            v29 = asuint((asfloat(s59) + 1.0f)); // 8fdc
            v30 = m2 ? v10 : v21; // 8fe4
            m18 = true; // 8fec
            v31 = asuint((asfloat(v29) - asfloat(v27))); // 8ff0
            v32 = asuint((asfloat(v29) - asfloat(v28))); // 8ff4
            v29 = 0x3f800000u; // 8ff8
            v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 8ffc
            if (asfloat(v32) < asfloat(v30))
            {
                m2 = (asfloat(v27) < asfloat(v28)); // 9004
                v27 = m2 ? 0x0u : 0xbf800000u; // 900c
                v29 = asuint(mad(asfloat(v26), asfloat(v27), 1.0f)); // 9014
            }
            else
            {
                m2 = false; // 9004
            }
            m2 = false; // 9034
        }
        else
        {
            v28 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v28))); // 9024
            v29 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 9028
            v26 = asuint((1.0f - asfloat(v26))); // 902c
            v27 = asuint((asfloat(v28) - asfloat(v27))); // 9030
            m2 = (abs(asfloat(v27)) < asfloat(v29)); // 9034
            v29 = m2 ? v26 : 0x3f800000u; // 903c
        }
        v24 = asuint(mul_leg(asfloat(v7), asfloat(v24))); // 9048
        s16 = 0x1b6u; // 904c
        s17 = 0xc00000u; // 9050
        s18 = 0x14000000u; // 9058
        s19 = 0x0u; // 905c
        v17 = asuint(mad(asfloat(v24), asfloat(v17), asfloat(v17))); // 9060
        v19 = asuint(mad(asfloat(v24), asfloat(v19), asfloat(v19))); // 9064
        v25 = asuint(mad(asfloat(v24), asfloat(v25), asfloat(v25))); // 9068
        v22 = asuint(mul_leg(asfloat(v22), asfloat(v29))); // 906c
        v17 = asuint((asfloat(v17) + asfloat(v4))); // 9070
        v16 = asuint((asfloat(v19) + asfloat(v16))); // 9074
        v4 = asuint((asfloat(v25) + asfloat(v23))); // 9078
        v16 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v16), asfloat(v17)), 0.0f).x); // 907c
        m16 = true; // 9088
        m2 = (0.0f > asfloat(v16)); // 9090
        v19 = 0x7fffffffu & v16; // 9098
        m0 = (m0 || m2); // 90a0
        v17 = m0 ? 0x3f800000u : 0x0u; // 90a4
        v11 = asuint((m0 ? asfloat(v11) : 0.0f)); // 90ac
        v8 = m2 ? v8 : v11; // 90b0
        if (0xffffffffu == v12)
        {
            v17 = asuint((asfloat(s59) + 1.0f)); // 90c0
            v10 = m2 ? v10 : v21; // 90c8
            v3 = 0x3f800000u; // 90d0
            m2 = true; // 90d4
            v11 = asuint((asfloat(v17) - asfloat(v19))); // 90d8
            v12 = asuint((asfloat(v17) - asfloat(v4))); // 90dc
            v10 = asuint(mul_leg(asfloat(v10), asfloat(v11))); // 90e0
            if (asfloat(v12) < asfloat(v10))
            {
                m0 = (asfloat(v19) < asfloat(v4)); // 90e8
                v3 = m0 ? 0x0u : 0xbf800000u; // 90f0
                v3 = asuint(mad(asfloat(v8), asfloat(v3), 1.0f)); // 90f8
            }
            else
            {
                m0 = false; // 90e8
            }
            m0 = false; // 911c
        }
        else
        {
            v3 = asuint(mul_leg(asfloat(v3), asfloat(v7))); // 9108
            v7 = asuint((1.0f - asfloat(v8))); // 910c
            v4 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v4))); // 9110
            v3 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 9114
            v4 = asuint((asfloat(v4) - asfloat(v19))); // 9118
            m0 = (abs(asfloat(v4)) < asfloat(v3)); // 911c
            v3 = m0 ? v7 : 0x3f800000u; // 9124
        }
        v3 = asuint(mul_leg(asfloat(v22), asfloat(v3))); // 9130
    }
    if (g12f)
    {
        m0 = true; // 913c
        if (0xffffffffu == v12)
        {
            v16 = asuint((asfloat(s59) + 1.0f)); // 9148
            v31 = vcc ? v10 : v21; // 9150
            m2 = true; // 9154
            v32 = asuint((asfloat(v16) - asfloat(v29))); // 9158
            v33 = asuint((asfloat(v16) - asfloat(v30))); // 915c
            v16 = 0x3f800000u; // 9160
            v31 = asuint(mul_leg(asfloat(v31), asfloat(v32))); // 9164
            if (asfloat(v33) < asfloat(v31))
            {
                vcc = (asfloat(v29) < asfloat(v30)); // 916c
                v16 = vcc ? 0x0u : 0xbf800000u; // 9170
                v16 = asuint(mad(asfloat(v16), asfloat(v26), 1.0f)); // 9178
            }
            else
            {
                vcc = false; // 916c
            }
            vcc = false; // 9198
        }
        else
        {
            v30 = asuint(mad(asfloat(v9), asfloat(v23), asfloat(v30))); // 9188
            v16 = asuint(mul_leg(asfloat(v9), asfloat(v23))); // 918c
            v26 = asuint((1.0f - asfloat(v26))); // 9190
            v29 = asuint((asfloat(v30) - asfloat(v29))); // 9194
            vcc = (abs(asfloat(v29)) < asfloat(v16)); // 9198
            v16 = vcc ? v26 : 0x3f800000u; // 91a0
        }
        v29 = asuint((asfloat(v4) + asfloat(v28))); // 91a8
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 91ac
        v26 = asuint((asfloat(v3) + asfloat(v27))); // 91b0
        v30 = asuint(mul_leg(asfloat(v27), asfloat(v7))); // 91b4
        s0 = 0x1b6u; // 91b8
        s1 = 0xc00000u; // 91bc
        v4 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v29))); // 91c4
        s2 = 0x14000000u; // 91cc
        v3 = asuint(mad(asfloat(v30), asfloat(v24), asfloat(v26))); // 91d0
        s3 = 0x0u; // 91d8
        v27 = asuint((asfloat(v22) + asfloat(v25))); // 91dc
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 91e0
        v4 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v4)), 0.0f).x); // 91e4
        v3 = asuint(mul_leg(asfloat(v23), asfloat(v7))); // 91ec
        m0 = true; // 91f0
        v22 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v27))); // 91f4
        vcc = (0.0f > asfloat(v4)); // 9200
        v23 = 0x7fffffffu & v4; // 9204
        v4 = vcc ? v8 : v11; // 920c
        if (0xffffffffu == v12)
        {
            v31 = asuint((asfloat(s59) + 1.0f)); // 9218
            v32 = vcc ? v10 : v21; // 9220
            m2 = true; // 9224
            v33 = asuint((asfloat(v31) - asfloat(v23))); // 9228
            v34 = asuint((asfloat(v31) - asfloat(v22))); // 922c
            v31 = 0x3f800000u; // 9230
            v32 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 9234
            if (asfloat(v34) < asfloat(v32))
            {
                vcc = (asfloat(v23) < asfloat(v22)); // 923c
                v22 = vcc ? 0x0u : 0xbf800000u; // 9240
                v31 = asuint(mad(asfloat(v22), asfloat(v4), 1.0f)); // 9248
            }
            else
            {
                vcc = false; // 923c
            }
            vcc = false; // 9268
        }
        else
        {
            v22 = asuint(mad(asfloat(v9), asfloat(v3), asfloat(v22))); // 9258
            v31 = asuint(mul_leg(asfloat(v9), asfloat(v3))); // 925c
            v4 = asuint((1.0f - asfloat(v4))); // 9260
            v22 = asuint((asfloat(v22) - asfloat(v23))); // 9264
            vcc = (abs(asfloat(v22)) < asfloat(v31)); // 9268
            v31 = vcc ? v4 : 0x3f800000u; // 9270
        }
        v4 = asuint((asfloat(v26) + asfloat(v30))); // 9278
        v26 = asuint(mul_leg(asfloat(v30), asfloat(v7))); // 927c
        v22 = asuint((asfloat(v29) + asfloat(v28))); // 9280
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 9284
        s0 = 0x1b6u; // 9288
        s1 = 0xc00000u; // 928c
        v23 = asuint(mad(asfloat(v26), asfloat(v24), asfloat(v4))); // 9294
        s2 = 0x14000000u; // 929c
        v29 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v22))); // 92a0
        s3 = 0x0u; // 92a8
        v30 = asuint(mul_leg(asfloat(v3), asfloat(v7))); // 92ac
        v32 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v29)), 0.0f).x); // 92b0
        v23 = asuint((asfloat(v27) + asfloat(v25))); // 92bc
        v29 = asuint(mul_leg(asfloat(v25), asfloat(v7))); // 92c0
        v25 = asuint(mul_leg(asfloat(v31), asfloat(v16))); // 92c4
        m0 = true; // 92c8
        v3 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v23))); // 92cc
        vcc = (0.0f > asfloat(v32)); // 92d8
        v27 = 0x7fffffffu & v32; // 92dc
        v16 = vcc ? v8 : v11; // 92e4
        if (0xffffffffu == v12)
        {
            v31 = asuint((asfloat(s59) + 1.0f)); // 92f0
            v32 = vcc ? v10 : v21; // 92f8
            m2 = true; // 92fc
            v33 = asuint((asfloat(v31) - asfloat(v27))); // 9300
            v34 = asuint((asfloat(v31) - asfloat(v3))); // 9304
            v31 = 0x3f800000u; // 9308
            v32 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 930c
            if (asfloat(v34) < asfloat(v32))
            {
                vcc = (asfloat(v27) < asfloat(v3)); // 9314
                v3 = vcc ? 0x0u : 0xbf800000u; // 9318
                v31 = asuint(mad(asfloat(v3), asfloat(v16), 1.0f)); // 9320
            }
            else
            {
                vcc = false; // 9314
            }
            vcc = false; // 9340
        }
        else
        {
            v3 = asuint(mad(asfloat(v9), asfloat(v30), asfloat(v3))); // 9330
            v31 = asuint(mul_leg(asfloat(v9), asfloat(v30))); // 9334
            v16 = asuint((1.0f - asfloat(v16))); // 9338
            v3 = asuint((asfloat(v3) - asfloat(v27))); // 933c
            vcc = (abs(asfloat(v3)) < asfloat(v31)); // 9340
            v31 = vcc ? v16 : 0x3f800000u; // 9348
        }
        v3 = asuint((asfloat(v4) + asfloat(v26))); // 9350
        v27 = asuint((asfloat(v22) + asfloat(v28))); // 9354
        v4 = asuint(mul_leg(asfloat(v26), asfloat(v7))); // 9358
        v16 = asuint(mul_leg(asfloat(v28), asfloat(v7))); // 935c
        s0 = 0x1b6u; // 9360
        s1 = 0xc00000u; // 9364
        s2 = 0x14000000u; // 936c
        v22 = asuint(mad(asfloat(v4), asfloat(v24), asfloat(v3))); // 9370
        v26 = asuint(mad(asfloat(v16), asfloat(v24), asfloat(v27))); // 9378
        s3 = 0x0u; // 9380
        v28 = asuint(mul_leg(asfloat(v25), asfloat(v31))); // 9384
        v25 = asuint(mul_leg(asfloat(v30), asfloat(v7))); // 9388
        v32 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v22), asfloat(v26)), 0.0f).x); // 938c
        v22 = asuint((asfloat(v23) + asfloat(v29))); // 9398
        v23 = asuint(mul_leg(asfloat(v29), asfloat(v7))); // 939c
        m0 = true; // 93a0
        v26 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v22))); // 93a4
        vcc = (0.0f > asfloat(v32)); // 93b0
        v31 = 0x7fffffffu & v32; // 93b4
        v30 = vcc ? v8 : v11; // 93bc
        if (0xffffffffu == v12)
        {
            v29 = asuint((asfloat(s59) + 1.0f)); // 93c8
            v32 = vcc ? v10 : v21; // 93d0
            m2 = true; // 93d4
            v33 = asuint((asfloat(v29) - asfloat(v31))); // 93d8
            v34 = asuint((asfloat(v29) - asfloat(v26))); // 93dc
            v29 = 0x3f800000u; // 93e0
            v32 = asuint(mul_leg(asfloat(v32), asfloat(v33))); // 93e4
            if (asfloat(v34) < asfloat(v32))
            {
                vcc = (asfloat(v31) < asfloat(v26)); // 93ec
                v26 = vcc ? 0x0u : 0xbf800000u; // 93f0
                v29 = asuint(mad(asfloat(v26), asfloat(v30), 1.0f)); // 93f8
            }
            else
            {
                vcc = false; // 93ec
            }
            vcc = false; // 9418
        }
        else
        {
            v26 = asuint(mad(asfloat(v9), asfloat(v25), asfloat(v26))); // 9408
            v29 = asuint(mul_leg(asfloat(v9), asfloat(v25))); // 940c
            v30 = asuint((1.0f - asfloat(v30))); // 9410
            v26 = asuint((asfloat(v26) - asfloat(v31))); // 9414
            vcc = (abs(asfloat(v26)) < asfloat(v29)); // 9418
            v29 = vcc ? v30 : 0x3f800000u; // 9420
        }
        v26 = asuint((asfloat(v3) + asfloat(v4))); // 9430
        v27 = asuint((asfloat(v27) + asfloat(v16))); // 9434
        s0 = 0x1b6u; // 9438
        s1 = 0xc00000u; // 943c
        s2 = 0x14000000u; // 9444
        v3 = asuint((asfloat(v19) - asfloat(v26))); // 9448
        v17 = asuint((asfloat(v17) - asfloat(v27))); // 944c
        s3 = 0x0u; // 9450
        v3 = asuint(mad(asfloat(v3), asfloat(v24), asfloat(v26))); // 9454
        v17 = asuint(mad(asfloat(v17), asfloat(v24), asfloat(v27))); // 945c
        v3 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v3), asfloat(v17)), 0.0f).x); // 9468
        vcc = (0.0f > asfloat(v3)); // 9478
        v3 = asuint(mul_leg(asfloat(v28), asfloat(v29))); // 947c
    }
    // 9480: whether some lane of the console wave has the bit
    if (g12f && vcc) wave_words[3u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g12f) scc = wave_words[3u + own * WORDS] != 0u;
    if (g12f)
    {
        if (scc)
        {
            v28 = asuint((asfloat(v7) * asfloat(v16))); // 9488
            v29 = asuint((asfloat(v7) * asfloat(v4))); // 948c
            v19 = asuint((asfloat(v22) + asfloat(v23))); // 9490
            v22 = asuint((asfloat(v7) * asfloat(v23))); // 9494
            v17 = asuint(mad(asfloat(v28), asfloat(v24), asfloat(v27))); // 9498
            v16 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v26))); // 94a0
            v16 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v16), asfloat(v17)), 0.0f).x); // 94a8
            v17 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 94b0
            m0 = true; // 94b8
            vcc = (0.0f > asfloat(v16)); // 94c0
            v23 = 0x7fffffffu & v16; // 94c4
            v4 = vcc ? 0x3f800000u : 0x0u; // 94cc
            v30 = asuint((vcc ? asfloat(v11) : 0.0f)); // 94d4
            v4 = asuint((asfloat(v7) * asfloat(v25))); // 94d8
            v16 = vcc ? v8 : v30; // 94dc
            if (0xffffffffu == v12)
            {
                v25 = asuint((asfloat(s59) + 1.0f)); // 94e8
                v30 = vcc ? v10 : v21; // 94f0
                m2 = true; // 94f4
                v31 = asuint((asfloat(v25) - asfloat(v23))); // 94f8
                v25 = asuint((asfloat(v25) - asfloat(v17))); // 94fc
                v31 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 9500
                v30 = 0x3f800000u; // 9504
                if (asfloat(v25) < asfloat(v31))
                {
                    vcc = (asfloat(v23) < asfloat(v17)); // 950c
                    v17 = vcc ? 0x0u : 0xbf800000u; // 9510
                    v30 = asuint(mad(asfloat(v16), asfloat(v17), 1.0f)); // 9518
                }
                else
                {
                    vcc = false; // 950c
                }
                vcc = false; // 9538
            }
            else
            {
                v17 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v17))); // 9528
                v25 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 952c
                v16 = asuint((1.0f - asfloat(v16))); // 9530
                v23 = asuint((asfloat(v17) - asfloat(v23))); // 9534
                vcc = (abs(asfloat(v23)) < asfloat(v25)); // 9538
                v30 = vcc ? v16 : 0x3f800000u; // 9540
            }
            v16 = asuint((asfloat(v26) + asfloat(v29))); // 9548
            v25 = asuint((asfloat(v7) * asfloat(v29))); // 954c
            v17 = asuint((asfloat(v27) + asfloat(v28))); // 9550
            v23 = asuint((asfloat(v7) * asfloat(v28))); // 9554
            s0 = 0x1b6u; // 9558
            s1 = 0xc00000u; // 955c
            v26 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 9564
            s2 = 0x14000000u; // 956c
            v27 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 9570
            s3 = 0x0u; // 9578
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 957c
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 9580
            v3 = asuint(mul_leg(asfloat(v30), asfloat(v3))); // 9584
            v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v27)), 0.0f).x); // 9588
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 9594
            m0 = true; // 9598
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 959c
            vcc = (0.0f > asfloat(v26)); // 95a8
            v29 = 0x7fffffffu & v26; // 95ac
            v27 = vcc ? 0x3f800000u : 0x0u; // 95b4
            v27 = asuint((vcc ? asfloat(v11) : 0.0f)); // 95bc
            v27 = vcc ? v8 : v27; // 95c0
            if (0xffffffffu == v12)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 95cc
                v30 = vcc ? v10 : v21; // 95d4
                m2 = true; // 95d8
                v31 = asuint((asfloat(v26) - asfloat(v29))); // 95dc
                v32 = asuint((asfloat(v26) - asfloat(v28))); // 95e0
                v26 = 0x3f800000u; // 95e4
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 95e8
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 95f0
                    v26 = vcc ? 0x0u : 0xbf800000u; // 95f4
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 95fc
                }
                else
                {
                    vcc = false; // 95f0
                }
                vcc = false; // 961c
            }
            else
            {
                v28 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v28))); // 960c
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 9610
                v27 = asuint((1.0f - asfloat(v27))); // 9614
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 9618
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 961c
                v26 = vcc ? v27 : 0x3f800000u; // 9624
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 962c
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 9630
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 9634
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 9638
            s0 = 0x1b6u; // 963c
            s1 = 0xc00000u; // 9640
            s2 = 0x14000000u; // 9648
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 964c
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 9654
            s3 = 0x0u; // 965c
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 9660
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 9664
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 9668
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 966c
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 9678
            m0 = true; // 967c
            v29 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 9680
            vcc = (0.0f > asfloat(v27)); // 968c
            v28 = vcc ? 0x3f800000u : 0x0u; // 9690
            v30 = asuint((vcc ? asfloat(v11) : 0.0f)); // 9698
            v28 = 0x7fffffffu & v27; // 969c
            v27 = vcc ? v8 : v30; // 96a4
            if (0xffffffffu == v12)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 96b0
                v30 = vcc ? v10 : v21; // 96b8
                m2 = true; // 96bc
                v31 = asuint((asfloat(v26) - asfloat(v28))); // 96c0
                v32 = asuint((asfloat(v26) - asfloat(v29))); // 96c4
                v26 = 0x3f800000u; // 96c8
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 96cc
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v28) < asfloat(v29)); // 96d4
                    v26 = vcc ? 0x0u : 0xbf800000u; // 96d8
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 96e0
                }
                else
                {
                    vcc = false; // 96d4
                }
                vcc = false; // 9700
            }
            else
            {
                v29 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v29))); // 96f0
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 96f4
                v27 = asuint((1.0f - asfloat(v27))); // 96f8
                v28 = asuint((asfloat(v29) - asfloat(v28))); // 96fc
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 9700
                v26 = vcc ? v27 : 0x3f800000u; // 9708
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 9710
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 9714
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 9718
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 971c
            s0 = 0x1b6u; // 9720
            s1 = 0xc00000u; // 9724
            s2 = 0x14000000u; // 972c
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 9730
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 9738
            s3 = 0x0u; // 9740
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 9744
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 9748
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 974c
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 9750
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 975c
            m0 = true; // 9760
            v29 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 9764
            vcc = (0.0f > asfloat(v27)); // 9770
            v28 = vcc ? 0x3f800000u : 0x0u; // 9774
            v30 = asuint((vcc ? asfloat(v11) : 0.0f)); // 977c
            v28 = 0x7fffffffu & v27; // 9780
            v27 = vcc ? v8 : v30; // 9788
            if (0xffffffffu == v12)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 9794
                v30 = vcc ? v10 : v21; // 979c
                m2 = true; // 97a0
                v31 = asuint((asfloat(v26) - asfloat(v28))); // 97a4
                v32 = asuint((asfloat(v26) - asfloat(v29))); // 97a8
                v26 = 0x3f800000u; // 97ac
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 97b0
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v28) < asfloat(v29)); // 97b8
                    v26 = vcc ? 0x0u : 0xbf800000u; // 97bc
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 97c4
                }
                else
                {
                    vcc = false; // 97b8
                }
                vcc = false; // 97e4
            }
            else
            {
                v29 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v29))); // 97d4
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 97d8
                v27 = asuint((1.0f - asfloat(v27))); // 97dc
                v28 = asuint((asfloat(v29) - asfloat(v28))); // 97e0
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 97e4
                v26 = vcc ? v27 : 0x3f800000u; // 97ec
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 97f4
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 97f8
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 97fc
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 9800
            s0 = 0x1b6u; // 9804
            s1 = 0xc00000u; // 9808
            s2 = 0x14000000u; // 9810
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 9814
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 981c
            s3 = 0x0u; // 9824
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 9828
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 982c
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 9830
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 9834
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 9840
            m0 = true; // 9844
            vcc = (0.0f > asfloat(v27)); // 984c
            v29 = 0x7fffffffu & v27; // 9850
            v28 = vcc ? 0x3f800000u : 0x0u; // 9858
            v30 = asuint((vcc ? asfloat(v11) : 0.0f)); // 9860
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 9864
            v27 = vcc ? v8 : v30; // 986c
            if (0xffffffffu == v12)
            {
                v26 = asuint((asfloat(s59) + 1.0f)); // 9878
                v30 = vcc ? v10 : v21; // 9880
                m2 = true; // 9884
                v31 = asuint((asfloat(v26) - asfloat(v29))); // 9888
                v32 = asuint((asfloat(v26) - asfloat(v28))); // 988c
                v26 = 0x3f800000u; // 9890
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 9894
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 989c
                    v26 = vcc ? 0x0u : 0xbf800000u; // 98a0
                    v26 = asuint(mad(asfloat(v27), asfloat(v26), 1.0f)); // 98a8
                }
                else
                {
                    vcc = false; // 989c
                }
                vcc = false; // 98c8
            }
            else
            {
                v28 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v28))); // 98b8
                v26 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 98bc
                v27 = asuint((1.0f - asfloat(v27))); // 98c0
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 98c4
                vcc = (abs(asfloat(v28)) < asfloat(v26)); // 98c8
                v26 = vcc ? v27 : 0x3f800000u; // 98d0
            }
            v16 = asuint((asfloat(v16) + asfloat(v25))); // 98d8
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 98dc
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 98e0
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 98e4
            s0 = 0x1b6u; // 98e8
            s1 = 0xc00000u; // 98ec
            s2 = 0x14000000u; // 98f4
            v27 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v16))); // 98f8
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 9900
            s3 = 0x0u; // 9908
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 990c
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 9910
            v3 = asuint(mul_leg(asfloat(v26), asfloat(v3))); // 9914
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v28)), 0.0f).x); // 9918
            v4 = asuint((asfloat(v7) * asfloat(v4))); // 9924
            m0 = true; // 9928
            vcc = (0.0f > asfloat(v27)); // 9930
            v29 = 0x7fffffffu & v27; // 9934
            v28 = vcc ? 0x3f800000u : 0x0u; // 993c
            v30 = asuint((vcc ? asfloat(v11) : 0.0f)); // 9944
            v28 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 9948
            v26 = vcc ? v8 : v30; // 9950
            if (0xffffffffu == v12)
            {
                v27 = asuint((asfloat(s59) + 1.0f)); // 995c
                v30 = vcc ? v10 : v21; // 9964
                m2 = true; // 9968
                v31 = asuint((asfloat(v27) - asfloat(v29))); // 996c
                v32 = asuint((asfloat(v27) - asfloat(v28))); // 9970
                v27 = 0x3f800000u; // 9974
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 9978
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v28)); // 9980
                    v27 = vcc ? 0x0u : 0xbf800000u; // 9984
                    v27 = asuint(mad(asfloat(v26), asfloat(v27), 1.0f)); // 998c
                }
                else
                {
                    vcc = false; // 9980
                }
                vcc = false; // 99ac
            }
            else
            {
                v28 = asuint(mad(asfloat(v4), asfloat(v9), asfloat(v28))); // 999c
                v27 = asuint(mul_leg(asfloat(v4), asfloat(v9))); // 99a0
                v26 = asuint((1.0f - asfloat(v26))); // 99a4
                v28 = asuint((asfloat(v28) - asfloat(v29))); // 99a8
                vcc = (abs(asfloat(v28)) < asfloat(v27)); // 99ac
                v27 = vcc ? v26 : 0x3f800000u; // 99b4
            }
            v26 = asuint((asfloat(v16) + asfloat(v25))); // 99bc
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 99c0
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 99c4
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 99c8
            s0 = 0x1b6u; // 99cc
            s1 = 0xc00000u; // 99d0
            s2 = 0x14000000u; // 99d8
            v16 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v26))); // 99dc
            v28 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 99e4
            s3 = 0x0u; // 99ec
            v19 = asuint((asfloat(v19) + asfloat(v22))); // 99f0
            v22 = asuint((asfloat(v7) * asfloat(v22))); // 99f4
            v28 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v16), asfloat(v28)), 0.0f).x); // 99f8
            m0 = true; // 9a08
            vcc = (0.0f > asfloat(v28)); // 9a10
            v29 = 0x7fffffffu & v28; // 9a14
            v16 = vcc ? 0x3f800000u : 0x0u; // 9a1c
            v30 = asuint((vcc ? asfloat(v11) : 0.0f)); // 9a24
            v16 = asuint(mul_leg(asfloat(v27), asfloat(v3))); // 9a28
            v3 = asuint((asfloat(v7) * asfloat(v4))); // 9a2c
            v27 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v19))); // 9a30
            v28 = vcc ? v8 : v30; // 9a38
            if (0xffffffffu == v12)
            {
                v4 = asuint((asfloat(s59) + 1.0f)); // 9a44
                v30 = vcc ? v10 : v21; // 9a4c
                m2 = true; // 9a50
                v31 = asuint((asfloat(v4) - asfloat(v29))); // 9a54
                v32 = asuint((asfloat(v4) - asfloat(v27))); // 9a58
                v4 = 0x3f800000u; // 9a5c
                v30 = asuint(mul_leg(asfloat(v30), asfloat(v31))); // 9a60
                if (asfloat(v32) < asfloat(v30))
                {
                    vcc = (asfloat(v29) < asfloat(v27)); // 9a68
                    v4 = vcc ? 0x0u : 0xbf800000u; // 9a6c
                    v4 = asuint(mad(asfloat(v28), asfloat(v4), 1.0f)); // 9a74
                }
                else
                {
                    vcc = false; // 9a68
                }
                vcc = false; // 9a94
            }
            else
            {
                v27 = asuint(mad(asfloat(v3), asfloat(v9), asfloat(v27))); // 9a84
                v4 = asuint(mul_leg(asfloat(v3), asfloat(v9))); // 9a88
                v28 = asuint((1.0f - asfloat(v28))); // 9a8c
                v27 = asuint((asfloat(v27) - asfloat(v29))); // 9a90
                vcc = (abs(asfloat(v27)) < asfloat(v4)); // 9a94
                v4 = vcc ? v28 : 0x3f800000u; // 9a9c
            }
            v26 = asuint((asfloat(v26) + asfloat(v25))); // 9aa4
            v17 = asuint((asfloat(v17) + asfloat(v23))); // 9aa8
            v25 = asuint((asfloat(v7) * asfloat(v25))); // 9aac
            v23 = asuint((asfloat(v7) * asfloat(v23))); // 9ab0
            s0 = 0x1b6u; // 9ab4
            s1 = 0xc00000u; // 9ab8
            s2 = 0x14000000u; // 9ac0
            v26 = asuint(mad(asfloat(v25), asfloat(v24), asfloat(v26))); // 9ac4
            v17 = asuint(mad(asfloat(v23), asfloat(v24), asfloat(v17))); // 9ac8
            s3 = 0x0u; // 9acc
            v4 = asuint(mul_leg(asfloat(v4), asfloat(v16))); // 9ad0
            v23 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v17)), 0.0f).x); // 9ad4
            v17 = asuint((asfloat(v19) + asfloat(v22))); // 9ae0
            v19 = asuint((asfloat(v7) * asfloat(v22))); // 9ae4
            m0 = true; // 9ae8
            v17 = asuint(mad(asfloat(v19), asfloat(v24), asfloat(v17))); // 9aec
            vcc = (0.0f > asfloat(v23)); // 9af4
            v25 = vcc ? 0x3f800000u : 0x0u; // 9af8
            v22 = asuint((vcc ? asfloat(v11) : 0.0f)); // 9b00
            v11 = 0x7fffffffu & v23; // 9b04
            v8 = vcc ? v8 : v22; // 9b0c
            if (0xffffffffu == v12)
            {
                v22 = asuint((asfloat(s59) + 1.0f)); // 9b18
                v7 = vcc ? v10 : v21; // 9b20
                v3 = 0x3f800000u; // 9b24
                m2 = true; // 9b28
                v9 = asuint((asfloat(v22) - asfloat(v11))); // 9b2c
                v10 = asuint((asfloat(v22) - asfloat(v17))); // 9b30
                v7 = asuint(mul_leg(asfloat(v7), asfloat(v9))); // 9b34
                if (asfloat(v10) < asfloat(v7))
                {
                    vcc = (asfloat(v11) < asfloat(v17)); // 9b3c
                    v3 = vcc ? 0x0u : 0xbf800000u; // 9b40
                    v3 = asuint(mad(asfloat(v8), asfloat(v3), 1.0f)); // 9b48
                }
                else
                {
                    vcc = false; // 9b3c
                }
                vcc = false; // 9b6c
            }
            else
            {
                v3 = asuint((asfloat(v7) * asfloat(v3))); // 9b58
                v8 = asuint((1.0f - asfloat(v8))); // 9b5c
                v17 = asuint(mad(asfloat(v3), asfloat(v9), asfloat(v17))); // 9b60
                v10 = asuint(mul_leg(asfloat(v3), asfloat(v9))); // 9b64
                v7 = asuint((asfloat(v17) - asfloat(v11))); // 9b68
                vcc = (abs(asfloat(v7)) < asfloat(v10)); // 9b6c
                v3 = vcc ? v8 : 0x3f800000u; // 9b74
            }
            v3 = asuint(mul_leg(asfloat(v3), asfloat(v4))); // 9b7c
        }
    }
    if (g11t)
    {
        v4 = asuint((-1.0f + asfloat(v3))); // 9b84
        v2 = asuint(saturate(mul_leg(asfloat(v6), asfloat(v2)))); // 9b88
        v5 = asuint(mad(asfloat(v4), asfloat(v5), 1.0f)); // 9b90
        v3 = asuint((asfloat(v3) - asfloat(v5))); // 9b98
        v5 = asuint(saturate(mad(asfloat(v3), asfloat(v2), asfloat(v5)))); // 9b9c
        v20 = asuint(mul_leg(asfloat(v5), asfloat(v20))); // 9ba4
    }
    if (g3f)
    {
        v2 = asuint((1.0f - asfloat(v20))); // 9bb4
        v3 = asuint((1.0f - asfloat(v13))); // 9bb8
        v4 = asuint((1.0f - asfloat(v14))); // 9bbc
        v5 = asuint((1.0f - asfloat(v15))); // 9bc0
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 9bc8
        v20 = asuint(mad(asfloat(s0), asfloat(v2), asfloat(v20))); // 9bd4
        v13 = asuint(mad(asfloat(s0), asfloat(v3), asfloat(v13))); // 9bd8
        v14 = asuint(mad(asfloat(s0), asfloat(v4), asfloat(v14))); // 9bdc
        v15 = asuint(mad(asfloat(s0), asfloat(v5), asfloat(v15))); // 9be0
    }
    if (g1t)
    {
        v2 = asuint(sqrt(asfloat(v20))); // 9bfc
        vcc = (0xffffffffu == v18); // 9c00
        v16 = v13; // 9c04
        scc = vcc; // 9c08
        v3 = v2; // 9c0c
        v4 = v2; // 9c10
        v5 = v2; // 9c14
        rwtex(e_0_7e0)[uint2(v0, v1)] = float4(asfloat(v2), asfloat(v3), asfloat(v4), asfloat(v5)); // 9c1c
        rwtex(e_0_7c0)[uint2(v0, v1)] = float4(asfloat(v13), asfloat(v14), asfloat(v15), asfloat(v16)); // 9c24
        if (scc)
        {
            mark = true; // 9c30
        }
    }

    // The tile's mark: where some thread of the console wave has it, bit 14 of the tile's word in the list.
    if (WaveActiveAnyTrue(mark) && WaveIsFirstLane())
    {
        uint2 wh = uint2(asfloat(buf(e_1_80).Load2(b_1_80 + 0x44u)));
        uint nx = (wh.x + 15u) >> 4u, ny = (wh.y + 15u) >> 4u;
        InterlockedOr(tile_list(e_0_780)[min((nx * (s86 >> 4u) + (s87 >> 4u)) + ((ny * nx) << 1u), MAX_INDEX)], 0x4000u);
    }
}
