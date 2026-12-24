// 922e1d0ee1e19a85, compute: CS_ShadowRenderTiledCascadesAlphaCB, the checkerboard form of the cascades' shadow
// program for tiles with alpha-tested casters. As be6ce5d849d51127, whose note says how the code was made and why,
// and what the names are; the tiles, the targets, the two pixels of a thread and the mark (here 0x14ae8) are the
// same. What it adds: it reads two more maps at the place in the cascade (table 0 +0x3e0, three weights, and +0x420),
// filters with what they say, and samples the shadow map more often.
//
// The translation's wave runs every branch some lane takes, with 143 barriers and 316 wave operations between; here a
// thread runs its own lane's and meets its wave at thirteen places, fourteen barriers. On a GTX 1650, 2800 tiles
// (1114 x 632 pixels) of a made-up world took 0.64 ms for 3.02, worlds with thrown constants 0.55 to 1.13 for 2.57 to
// 4.27; in the game the translation took 1.45 ms a frame in balanced.
//
// Where a lane needs its wave (threads 64 w to 64 w + 63), through wave_words:
// - 0x3630, 0x83f0, 0xd8d8, 0x12040: does every lane there hold the first lane's value?
// - 0x59a8, 0xa768, 0xfc14, 0x142bc: has some lane its bit of VCC (a depth sample below 0)?
// - 0x18c4, 0x6684, 0xc4a0, 0x10c08: are the three weights not all 1 in some lane there?
// - 0xace8: the least and the greatest of the pixels' depths over the wave.
// The flags of the texture at table 1 +0xa0 (0xae60) are read by each thread, as there.
//
// Compared with the translation on the card in the same way, 4096 scenes. Of 159 million pixels 0.14 % have other
// bits in the first target and 0.12 % in the second, the last ones of a float: eight pixels are more than 1/1024
// apart, one of them just over 1/255. Two scenes stand out with 88 pixels, up to 0.98 apart. Their thrown constants
// put a number below 0 under the square root at 0xe858 (bytes 104 and 272 of table 1 +0x120). What comes of it is no
// number, and 0 times that is 0 for the console's v_mul_legacy_f32 but anything for the plain product that the
// translation makes of it (0xfc78 and the seven after it), and this file as the translation. With numbers that have a
// root both scenes are alike; and with such a constant the console too would get no number where a ray hits. Of
// 655,360 tile words three differ, in the mark alone: 0x3630 and 0x83f0 ask whether the floats of 64 lanes are equal,
// and in those tiles the last bit of a lane decides.
//
// The scenes reached 1032 of the 1046 outcomes of the code's branches. Those they did not are at 0x9b4 and 0xb600
// (material 27, as there) and at 0xbb4, 0x13c4, 0x18fc, 0x3e00, 0x4594, 0xb7f8, 0xbfa8, 0xc4e0, 0xca8c, 0xda80,
// 0xe080 and 0xe7f4, one way each. For them the file was run against the listing on the processor, as there: 6300 waves,
// no register and no store unlike, every compare and branch both ways but four settled by earlier ones (0x9b8, 0xbb8,
// 0xb604, 0xb7fc).

#include "tiled_cascades_checkerboard.hlsli"

// Words of group memory for one console wave (64 threads), twice: what the exchanges below pass.
#define WORDS 18u
groupshared uint wave_words[2u * WORDS];
uint word_start(uint slot)
{
    if (slot == 0u) return 0u;
    if (slot == 1u) return 0xffffffffu;
    if (slot == 2u) return 0u;
    if (slot == 3u) return 0u;
    if (slot == 4u) return 0u;
    if (slot == 5u) return 0xffffffffu;
    if (slot == 6u) return 0u;
    if (slot == 7u) return 0u;
    if (slot == 8u) return order_of(asfloat(0x7f800000u));
    if (slot == 9u) return order_of(asfloat(0xff800000u));
    if (slot == 10u) return 0u;
    if (slot == 11u) return 0xffffffffu;
    if (slot == 12u) return 0u;
    if (slot == 13u) return 0u;
    if (slot == 14u) return 0u;
    if (slot == 15u) return 0xffffffffu;
    if (slot == 16u) return 0u;
    if (slot == 17u) return 0u;
    return 0u;
}

[numthreads(128, 1, 1)]
void main(uint3 group_id : SV_GroupID, uint gi : SV_GroupIndex)
{
    // The console's registers.
    uint v0 = 0u, v1 = 0u, v4 = 0u, v5 = 0u, v6 = 0u, v7 = 0u, v8 = 0u, v9 = 0u, v10 = 0u, v11 = 0u, v12 = 0u, v13 = 0u,
        v14 = 0u, v15 = 0u, v16 = 0u, v17 = 0u, v18 = 0u, v19 = 0u, v20 = 0u, v21 = 0u, v22 = 0u, v23 = 0u, v24 = 0u, v25 = 0u,
        v26 = 0u, v27 = 0u, v28 = 0u, v29 = 0u, v30 = 0u, v31 = 0u, v32 = 0u, v33 = 0u, v34 = 0u, v35 = 0u, v36 = 0u, v37 = 0u,
        v38 = 0u, v39 = 0u, v40 = 0u, v41 = 0u, v42 = 0u, v43 = 0u, v44 = 0u, v45 = 0u, v46 = 0u, v47 = 0u, v48 = 0u, v49 = 0u,
        v50 = 0u, v51 = 0u, v52 = 0u, v53 = 0u, v54 = 0u, v55 = 0u, v56 = 0u, v57 = 0u, v58 = 0u, v59 = 0u, v60 = 0u, v61 = 0u,
        v62 = 0u, v63 = 0u, v64 = 0u, v65 = 0u, v66 = 0u, v67 = 0u, v68 = 0u, v69 = 0u, v70 = 0u, v71 = 0u, v72 = 0u, v73 = 0u,
        v74 = 0u, v75 = 0u, v76 = 0u, v77 = 0u, v78 = 0u, v79 = 0u, v80 = 0u, v81 = 0u, v82 = 0u, v83 = 0u, v84 = 0u, v85 = 0u,
        v86 = 0u, v87 = 0u, v88 = 0u, v89 = 0u, v90 = 0u, v91 = 0u, v92 = 0u, v93 = 0u, v94 = 0u, v95 = 0u, v96 = 0u, v97 = 0u,
        v98 = 0u, v99 = 0u;
    uint s0 = 0u, s1 = 0u, s2 = 0u, s3 = 0u, s7 = 0u, s8 = 0u, s9 = 0u, s10 = 0u, s11 = 0u, s12 = 0u, s13 = 0u, s14 = 0u,
        s15 = 0u, s16 = 0u, s17 = 0u, s18 = 0u, s19 = 0u, s20 = 0u, s21 = 0u, s22 = 0u, s23 = 0u, s24 = 0u, s25 = 0u, s26 = 0u,
        s27 = 0u, s28 = 0u, s29 = 0u, s30 = 0u, s31 = 0u, s32 = 0u, s33 = 0u, s34 = 0u, s35 = 0u, s36 = 0u, s37 = 0u, s38 = 0u,
        s39 = 0u, s40 = 0u, s41 = 0u, s42 = 0u, s43 = 0u, s44 = 0u, s45 = 0u, s46 = 0u, s47 = 0u, s48 = 0u, s49 = 0u, s50 = 0u,
        s51 = 0u, s52 = 0u, s53 = 0u, s54 = 0u, s55 = 0u, s58 = 0u, s59 = 0u, s66 = 0u, s67 = 0u, s68 = 0u, s69 = 0u, s70 = 0u,
        s71 = 0u, s72 = 0u, s73 = 0u, s74 = 0u, s75 = 0u, s76 = 0u, s77 = 0u, s78 = 0u, s79 = 0u, s82 = 0u, s83 = 0u, s84 = 0u,
        s86 = 0u, s87 = 0u, s88 = 0u, s89 = 0u, s90 = 0u, s92 = 0u, s93 = 0u, s94 = 0u, s95 = 0u;
    uint h8 = 0u, h24 = 0u;
    bool vcc = false, scc = false, mark = false, cnd = false, m0 = false, m2 = false, m6 = false, m8 = false, m10 = false, m12 = false, m14 = false, m16 = false,
        m18 = false, m20 = false, m22 = false, m24 = false, m26 = false, m28 = false, m30 = false, m32 = false, m34 = false, m36 = false, m38 = false, m40 = false,
        m42 = false, m44 = false, m46 = false, m48 = false, m50 = false, m52 = false, m54 = false, m56 = false, m58 = false, m60 = false, m62 = false, m64 = false,
        m66 = false, m68 = false, m70 = false, m72 = false, m78 = false, m84 = false;
    bool g1t = false, g1f = false, g2t = false, g2f = false, g3t = false, g3f = false, g4t = false, g5t = false, g5f = false, g6t = false, g7t = false, g8t = false,
        g8f = false, g9t = false, g9f = false, g10t = false, g11t = false, g12t = false, g12f = false, g13t = false, g14t = false, g15t = false, g15f = false, g16t = false,
        g17f = false, g18t = false, g19t = false, g20t = false, g20f = false, g21f = false, g22t = false, g23t = false, g24t = false, g24f = false;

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
    uint e_1_a0 = list_word(1u, 0xa0u);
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
        v4 = tile >> 16u;
        v5 = ((tile >> 8u) & 0xffu) << 4u;
        v6 = (tile & 0xffu) << 4u;
    }

    // The words of the exchanges, before any of them is written.
    if (gi < 2u * WORDS) wave_words[gi] = word_start(gi < WORDS ? gi : gi - WORDS);
    GroupMemoryBarrierWithGroupSync();

    { uint4 t = buf(e_1_80).Load4(b_1_80 + 68u); s76 = t.x; s77 = t.y; s78 = t.z; s79 = t.w; } // 104
    s88 = buf(e_0_140).Load(b_0_140 + 1520u); // 10c
    s87 = v5; // 114
    s86 = v6; // 118
    v6 = v0 << (0x1u & 31u); // 11c
    s84 = v4; // 120
    s7 = 0x0u; // 124
    v0 = s87 + v1; // 128
    v5 = asuint(float(v0)); // 12c
    vcc = (asfloat(s77) > asfloat(v5)); // 134
    v1 = s88 + v1; // 138
    v20 = (v1 & 0x1u) | v6; // 13c
    v1 = s86 + v20; // 144
    v5 = asuint(float(v1)); // 148
    m0 = (asfloat(s76) > asfloat(v5)); // 14c
    m0 = (vcc && m0); // 154
    cnd = m0; // 158
    m0 = true; // 158
    g1t = cnd;
    g1f = !cnd;
    if (g1t)
    {
        v38 = asuint(float(int(v1))); // 178
        v6 = asuint(float(int(v0))); // 17c
        v34 = uint(asfloat(v38)); // 198
        v5 = uint(asfloat(v6)); // 19c
        s89 = buf(e_0_140).Load(b_0_140 + 308u); // 1b0
        s16 = s84 & 0x2004u; // 1b8
        scc = s16 != 0u; // 1b8
        v4 = asuint((0.5f + asfloat(v38))); // 1c0
        scc = s16 == 0x0u; // 1c4
        v15 = asuint((0.5f + asfloat(v6))); // 1c8
        v26 = 0x0u; // 1cc
        v10 = asuint((asfloat(s78) * asfloat(v4))); // 1d0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 32u); s72 = t.x; s73 = t.y; s74 = t.z; s75 = t.w; } // 1d8
        { uint2 t = buf(e_1_120).Load2(b_1_120 + 64u); s82 = t.x; s83 = t.y; } // 1e0
        { float4 t = tex(e_0_680).Load(int3(int2(v34, v5), 0)); v11 = asuint(t.x); v12 = asuint(t.y); v13 = asuint(t.z); v14 = asuint(t.w); } // 1e8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 0u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 1f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 16u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 1f4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 200
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 200
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 200
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 200
        v17 = asuint(tex(e_0_3c0).Load(int3(int2(v34, v5), 0)).w); // 208
        { float4 t = tex(e_0_560).Load(int3(int2(v34, v5), 0)); v7 = asuint(t.x); v8 = asuint(t.z); v9 = asuint(t.w); } // 214
        v18 = asuint(tex(e_0_540).Load(int3(int2(v34, v5), 0)).x); // 220
        v4 = asuint((asfloat(s79) * asfloat(v15))); // 22c
        v19 = asuint(mad(asfloat(v10), 2.0f, -1.0f)); // 230
        { float4 t = tex(e_0_440).Load(int3(int2(v34, v5), 0)); v35 = asuint(t.y); v36 = asuint(t.z); v37 = asuint(t.w); } // 238
        v30 = utex(e_0_320).Load(int3(int2(v34, v5), 0)).y; // 244
        v21 = asuint((asfloat(s89) * 0.5f)); // 250
        v16 = asuint((asfloat(v15) * asfloat(s79) + asfloat(v4))); // 258
        m56 = scc; // 260
        s0 = s84 & 0x8u; // 264
        scc = s0 != 0u; // 264
        s90 = v21; // 268
        scc = s0 == 0x0u; // 26c
        m0 = true; // 270
        m58 = scc; // 274
        v15 = asuint((asfloat(s82) + asfloat(v19))); // 27c
        v19 = asuint(mad(asfloat(v4), 2.0f, -1.0f)); // 280
        v23 = asuint((5.759042f * asfloat(s90))); // 288
        v15 = asuint((asfloat(s11) * asfloat(v15))); // 294
        v19 = asuint((asfloat(s83) - asfloat(v19))); // 298
        v21 = asuint((asfloat(s8) * asfloat(v15))); // 29c
        v19 = asuint((asfloat(s15) * asfloat(v19))); // 2a0
        v22 = asuint((asfloat(s9) * asfloat(v15))); // 2a4
        v15 = asuint((asfloat(s10) * asfloat(v15))); // 2a8
        v21 = asuint(mad(asfloat(s12), asfloat(v19), asfloat(v21))); // 2ac
        v22 = asuint(mad(asfloat(s13), asfloat(v19), asfloat(v22))); // 2b0
        v15 = asuint(mad(asfloat(s14), asfloat(v19), asfloat(v15))); // 2b4
        v43 = asuint((asfloat(v21) - asfloat(s16))); // 2b8
        v46 = asuint((asfloat(v22) - asfloat(s17))); // 2bc
        v42 = asuint((asfloat(v15) - asfloat(s18))); // 2c0
        v48 = asuint((asfloat(s40) * asfloat(v43))); // 2c4
        v49 = asuint((asfloat(s41) * asfloat(v43))); // 2c8
        v47 = asuint((asfloat(s42) * asfloat(v43))); // 2cc
        v48 = asuint(mad(asfloat(s44), asfloat(v46), asfloat(v48))); // 2d0
        v49 = asuint(mad(asfloat(s45), asfloat(v46), asfloat(v49))); // 2d4
        v47 = asuint(mad(asfloat(s46), asfloat(v46), asfloat(v47))); // 2d8
        v48 = asuint(mad(asfloat(s72), asfloat(v42), asfloat(v48))); // 2dc
        v49 = asuint(mad(asfloat(s73), asfloat(v42), asfloat(v49))); // 2e0
        v47 = asuint(mad(asfloat(s74), asfloat(v42), asfloat(v47))); // 2e4
        v12 = asuint((255.0f * asfloat(v12))); // 2ec
        v13 = asuint((255.0f * asfloat(v13))); // 2f4
        v17 = asuint((255.0f * asfloat(v17))); // 300
        v8 = asuint((255.0f * asfloat(v8))); // 30c
        v12 = uint(asfloat(v12)); // 314
        v13 = uint(asfloat(v13)); // 318
        v9 = asuint((255.0f * asfloat(v9))); // 31c
        v19 = asuint(mad(asfloat(v7), 2.0f, -1.0f)); // 324
        v8 = uint(asfloat(v8)); // 32c
        v17 = uint(asfloat(v17)); // 330
        v12 = (v13 << (0x8u & 31u)) | v12; // 334
        v13 = asuint((255.0f * asfloat(v14))); // 33c
        v9 = uint(asfloat(v9)); // 344
        v19 = asuint((asfloat(v19) * abs(asfloat(v19)))); // 348
        v44 = 0x1fu & v17; // 350
        v13 = uint(asfloat(v13)); // 354
        v45 = (v9 << (0x8u & 31u)) | v8; // 358
        v50 = asuint((asfloat(v19) * asfloat(v23))); // 360
        v13 = (v13 << (0x10u & 31u)) | v12; // 364
        v12 = 0xfffu & v12; // 36c
        v13 = (v13 >> 12u) & 0xfffu; // 374
        v12 = asuint(float(v12)); // 37c
        v13 = asuint(float(v13)); // 380
        v12 = asuint((0.00024420026f * asfloat(v12))); // 384
        v13 = asuint((0.00024420026f * asfloat(v13))); // 38c
        v12 = asuint(mad(asfloat(v12), 2.0f, -1.0f)); // 394
        v13 = asuint(mad(asfloat(v13), 2.0f, -1.0f)); // 39c
        v14 = asuint((1.0f - abs(asfloat(v12)))); // 3a4
        vcc = (0.0f <= asfloat(v13)); // 3ac
        v14 = asuint((asfloat(v14) - abs(asfloat(v13)))); // 3b0
        v8 = asuint(saturate((-asfloat(v14)))); // 3b8
        v19 = vcc ? asuint((-asfloat(v8))) : v8; // 3c0
        vcc = (0.0f <= asfloat(v12)); // 3c8
        v9 = asuint((asfloat(v13) + asfloat(v19))); // 3cc
        v19 = vcc ? asuint((-asfloat(v8))) : v8; // 3d0
        v13 = asuint((0.0f - asfloat(s18))); // 3d8
        v8 = asuint((asfloat(v12) + asfloat(v19))); // 3e0
        v19 = asuint((asfloat(v9) * asfloat(v9))); // 3e4
        v12 = asuint((0.0f - asfloat(s16))); // 3e8
        v19 = asuint(mad(asfloat(v8), asfloat(v8), asfloat(v19))); // 3f0
        v19 = asuint(mad(asfloat(v14), asfloat(v14), asfloat(v19))); // 3f4
        v19 = asuint(rsqrt(asfloat(v19))); // 3f8
        v23 = asuint((asfloat(v8) * asfloat(v19))); // 3fc
        v24 = asuint((asfloat(v14) * asfloat(v19))); // 400
        v25 = asuint((asfloat(v9) * asfloat(v19))); // 404
        v8 = 0x7fffffffu & v18; // 40c
        v14 = asuint((0.0f - asfloat(s17))); // 414
        if (0x0u != v44)
        {
            v26 = 0x1u; // 424
            m2 = true; // 428
            if (0x1u != v44)
            {
                v26 = 0x4u; // 434
                m8 = true; // 438
                if (0x2u != v44)
                {
                    v26 = 0x2u; // 444
                    m10 = true; // 448
                    if (0x3u != v44)
                    {
                        v26 = 0x40u; // 454
                        m12 = true; // 458
                        if (0x4u != v44)
                        {
                            v26 = 0x10u; // 464
                            m14 = true; // 468
                            if (0x5u != v44)
                            {
                                v26 = 0x80u; // 474
                                m16 = true; // 47c
                                if (0x6u != v44)
                                {
                                    v26 = 0x8u; // 488
                                    m18 = true; // 48c
                                    if (0x7u != v44)
                                    {
                                        v26 = 0x1000u; // 498
                                        m20 = true; // 4a0
                                        if (0x8u != v44)
                                        {
                                            v26 = 0x200u; // 4ac
                                            m22 = true; // 4b4
                                            if (0x9u != v44)
                                            {
                                                v26 = 0x4000u; // 4c0
                                                m24 = true; // 4c8
                                                if (0xau != v44)
                                                {
                                                    v26 = 0x8000u; // 4d4
                                                    m26 = true; // 4dc
                                                    if (0xbu != v44)
                                                    {
                                                        v26 = 0x18000u; // 4e8
                                                        m28 = true; // 4f0
                                                        if (0xcu != v44)
                                                        {
                                                            v26 = 0x40000u; // 4fc
                                                            m30 = true; // 504
                                                            if (0x1cu != v44)
                                                            {
                                                                v26 = 0x2020u; // 510
                                                                m32 = true; // 518
                                                                if (0x1du != v44)
                                                                {
                                                                    v26 = 0x5u; // 524
                                                                    m34 = true; // 528
                                                                    if (0xdu != v44)
                                                                    {
                                                                        v26 = 0x8001u; // 534
                                                                        m36 = true; // 53c
                                                                        if (0xeu != v44)
                                                                        {
                                                                            v26 = 0x18001u; // 548
                                                                            m38 = true; // 550
                                                                            if (0xfu != v44)
                                                                            {
                                                                                v26 = 0x3u; // 55c
                                                                                m40 = true; // 560
                                                                                if (0x10u != v44)
                                                                                {
                                                                                    v26 = 0x1001u; // 56c
                                                                                    m42 = true; // 574
                                                                                    if (0x11u != v44)
                                                                                    {
                                                                                        v26 = 0xcu; // 580
                                                                                        m44 = true; // 584
                                                                                        if (0x12u != v44)
                                                                                        {
                                                                                            v26 = 0x2cu; // 590
                                                                                            m46 = true; // 594
                                                                                            if (0x13u != v44)
                                                                                            {
                                                                                                v26 = 0xau; // 5a0
                                                                                                m48 = true; // 5a4
                                                                                                if (0x14u != v44)
                                                                                                {
                                                                                                    v26 = 0x422u; // 5b0
                                                                                                    m50 = true; // 5b8
                                                                                                    if (0x15u != v44)
                                                                                                    {
                                                                                                        v26 = 0x622u; // 5c4
                                                                                                        m52 = true; // 5cc
                                                                                                        if (0x16u != v44)
                                                                                                        {
                                                                                                            v26 = 0x240u; // 5d8
                                                                                                            m54 = true; // 5e0
                                                                                                            if (0x17u != v44)
                                                                                                            {
                                                                                                                v26 = 0x8040u; // 5ec
                                                                                                                m60 = true; // 5f4
                                                                                                                if (0x18u != v44)
                                                                                                                {
                                                                                                                    v26 = 0x8200u; // 5fc
                                                                                                                    m62 = true; // 604
                                                                                                                    if (0x19u != v44)
                                                                                                                    {
                                                                                                                        vcc = (0x1bu == v44); // 60c
                                                                                                                        v9 = vcc ? 0x21010u : 0x0u; // 610
                                                                                                                        vcc = (0x1au != v44); // 61c
                                                                                                                        v26 = vcc ? v9 : 0x21000u; // 620
                                                                                                                    }
                                                                                                                    else
                                                                                                                    {
                                                                                                                        vcc = false; // 60c
                                                                                                                        vcc = false; // 61c
                                                                                                                    }
                                                                                                                }
                                                                                                                else
                                                                                                                {
                                                                                                                    m62 = false; // 604
                                                                                                                    vcc = false; // 60c
                                                                                                                    vcc = false; // 61c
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
        v17 = asuint((asfloat(s77) + -1.0f)); // 62c
        v19 = asuint(float(int(v5))); // 634
        v21 = asuint(float(int(v34))); // 638
        v98 = asuint((asfloat(s76) + -1.0f)); // 63c
        vcc = (asfloat(v19) == asfloat(v17)); // 64c
        v9 = uint(int(asfloat(v17))); // 650
        v17 = uint(int(asfloat(v98))); // 654
        v19 = asuint((0.5f + asfloat(v19))); // 658
        v53 = v37; // 660
        v15 = vcc ? 0xffffffffu : 0x1u; // 664
        vcc = (asfloat(v21) == asfloat(v98)); // 66c
        s77 = v17; // 670
        v18 = med3_i(v5, 0x0u, v9); // 674
        v21 = asuint((0.5f + asfloat(v21))); // 67c
        v27 = v15 + v5; // 680
        v22 = vcc ? 0xffffffffu : 0x1u; // 684
        v29 = asuint(float(int(v15))); // 68c
        m24 = true; // 690
        v21 = asuint((asfloat(s78) * asfloat(v21))); // 694
        v17 = med3_i(v27, 0x0u, v9); // 698
        v28 = v22 + v34; // 6a0
        v27 = med3_i(v34, 0x0u, s77); // 6a4
        v31 = asuint(float(int(v22))); // 6ac
        v21 = asuint(mad(asfloat(v21), 2.0f, -1.0f)); // 6b0
        v33 = asuint((asfloat(v29) + asfloat(v29))); // 6b8
        v9 = med3_i(v28, 0x0u, s77); // 6bc
        v28 = asuint((asfloat(s79) * asfloat(v19))); // 6c4
        v29 = asuint((asfloat(v31) + asfloat(v31))); // 6c8
        v39 = asuint(mad((-asfloat(s78)), 0.0f, asfloat(v21))); // 6cc
        vcc = (v22 != v15); // 6d4
        v9 = asuint(tex(e_0_540).Load(int3(int2(v9, v18), 0)).x); // 6dc
        v27 = asuint(tex(e_0_540).Load(int3(int2(v27, v17), 0)).x); // 6e8
        v28 = asuint(mad(asfloat(v28), -2.0f, 1.0f)); // 6fc
        v21 = asuint(mad(asfloat(s78), asfloat(v29), asfloat(v21))); // 704
        v22 = vcc ? 0xbf800000u : 0x3f800000u; // 708
        v31 = asuint(mad(0.0f, asfloat(s79), asfloat(v28))); // 710
        v28 = asuint(mad(asfloat(s79), (-asfloat(v33)), asfloat(v28))); // 718
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 8u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 724
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 24u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 724
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 40u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 72c
        v99 = asuint((asfloat(s9) + 1.0f)); // 738
        v8 = asuint((asfloat(v99) - asfloat(v8))); // 740
        v29 = asuint((asfloat(s11) * asfloat(v31))); // 744
        v32 = asuint((asfloat(s14) * asfloat(v31))); // 748
        v31 = asuint((asfloat(s49) * asfloat(v31))); // 74c
        v40 = asuint((asfloat(s11) * asfloat(v28))); // 750
        v8 = asuint((1.0f / asfloat(v8))); // 754
        v29 = asuint(mad(asfloat(s10), asfloat(v21), asfloat(v29))); // 758
        v32 = asuint(mad(asfloat(s13), asfloat(v21), asfloat(v32))); // 75c
        v31 = asuint(mad(asfloat(s48), asfloat(v21), asfloat(v31))); // 760
        v41 = asuint((asfloat(s14) * asfloat(v28))); // 764
        v51 = asuint((asfloat(s49) * asfloat(v28))); // 768
        v40 = asuint(mad(asfloat(s10), asfloat(v39), asfloat(v40))); // 76c
        v32 = asuint((asfloat(s15) + asfloat(v32))); // 770
        v31 = asuint((asfloat(s50) + asfloat(v31))); // 774
        v41 = asuint(mad(asfloat(s13), asfloat(v39), asfloat(v41))); // 778
        v51 = asuint(mad(asfloat(s48), asfloat(v39), asfloat(v51))); // 77c
        v39 = asuint((asfloat(s12) + asfloat(v40))); // 780
        v41 = asuint((asfloat(s15) + asfloat(v41))); // 784
        v51 = asuint((asfloat(s50) + asfloat(v51))); // 788
        v9 = asuint((asfloat(v99) - abs(asfloat(v9)))); // 790
        v27 = asuint((asfloat(v99) - abs(asfloat(v27)))); // 79c
        v21 = asuint((1.0f / asfloat(v9))); // 7a4
        v9 = asuint((asfloat(s8) * asfloat(v8))); // 7a8
        v8 = asuint((asfloat(s12) + asfloat(v29))); // 7ac
        v52 = asuint((1.0f / asfloat(v27))); // 7b0
        v28 = asuint(mad(asfloat(v43), asfloat(v9), 0.0f)); // 7b4
        v27 = asuint(mad(asfloat(v42), asfloat(v9), 0.0f)); // 7bc
        v29 = asuint(mad(asfloat(v46), asfloat(v9), 0.0f)); // 7c4
        v21 = asuint((asfloat(s8) * asfloat(v21))); // 7cc
        v40 = asuint((asfloat(s8) * asfloat(v52))); // 7d0
        v31 = asuint(mad(asfloat(v21), asfloat(v31), (-asfloat(v27)))); // 7d4
        v8 = asuint(mad(asfloat(v21), asfloat(v8), (-asfloat(v28)))); // 7dc
        v21 = asuint(mad(asfloat(v21), asfloat(v32), (-asfloat(v29)))); // 7e4
        v39 = asuint(mad(asfloat(v40), asfloat(v39), (-asfloat(v28)))); // 7ec
        v32 = asuint(mad(asfloat(v40), asfloat(v51), (-asfloat(v27)))); // 7f4
        v40 = asuint(mad(asfloat(v40), asfloat(v41), (-asfloat(v29)))); // 7fc
        v51 = asuint((asfloat(v31) * asfloat(v39))); // 804
        v41 = asuint((asfloat(v21) * asfloat(v32))); // 808
        v32 = asuint(mad(asfloat(v8), asfloat(v32), (-asfloat(v51)))); // 80c
        v8 = asuint((asfloat(v8) * asfloat(v40))); // 814
        v31 = asuint(mad(asfloat(v31), asfloat(v40), (-asfloat(v41)))); // 818
        v40 = asuint((asfloat(v32) * asfloat(v32))); // 820
        v8 = asuint(mad(asfloat(v21), asfloat(v39), (-asfloat(v8)))); // 824
        v39 = asuint((1.0f - asfloat(v11))); // 82c
        v11 = 0x80u & v26; // 830
        v40 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v40))); // 838
        v40 = asuint(mad(asfloat(v8), asfloat(v8), asfloat(v40))); // 83c
        v21 = asuint(rsqrt(asfloat(v40))); // 840
        v32 = asuint((asfloat(v21) * asfloat(v32))); // 844
        v31 = asuint((asfloat(v21) * asfloat(v31))); // 848
        v8 = asuint((asfloat(v21) * asfloat(v8))); // 84c
        v32 = asuint((asfloat(v22) * asfloat(v32))); // 850
        v31 = asuint((asfloat(v22) * asfloat(v31))); // 854
        v8 = asuint((asfloat(v22) * asfloat(v8))); // 858
        v21 = asuint((asfloat(v32) * asfloat(v32))); // 85c
        v21 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v21))); // 860
        v21 = asuint(mad(asfloat(v8), asfloat(v8), asfloat(v21))); // 864
        v22 = asuint(rsqrt(asfloat(v21))); // 868
        v21 = asuint((asfloat(s79) * asfloat(v33))); // 86c
        v33 = asuint((asfloat(v22) * asfloat(v31))); // 870
        v31 = asuint((asfloat(v22) * asfloat(v32))); // 874
        v32 = asuint((asfloat(v22) * asfloat(v8))); // 878
        if (0x0u == v11)
        {
            v8 = 0x2400u & v26; // 884
            m26 = true; // 88c
            if (0x0u == v8)
            {
                v8 = 0x5u & v26; // 898
                v7 = 0x0u; // 89c
                m8 = true; // 8a0
                if (0x5u != v8)
                {
                    v7 = 0x8001u & v26; // 8ac
                    v8 = 0x3u & v26; // 8b4
                    v11 = 0x1001u & v26; // 8b8
                    m2 = (0x8001u == v7); // 8c0
                    vcc = (0x3u == v8); // 8cc
                    m0 = (0x1001u == v11); // 8d0
                    v7 = 0x0u; // 8dc
                    m2 = (m2 || vcc); // 8e0
                    m0 = (m0 || m2); // 8e4
                    m0 = !m0; // 8e8
                    m2 = true; // 8ec
                    if (m0)
                    {
                        v7 = 0xcu & v26; // 8f4
                        m10 = true; // 8f8
                        if (0xcu == v7)
                        {
                            v7 = 0x10u | v26; // 900
                            vcc = (0.0f < asfloat(v37)); // 904
                            v8 = vcc ? v7 : v26; // 908
                        }
                        else
                        {
                            vcc = false; // 904
                            v7 = 0xau & v26; // 914
                            m12 = true; // 918
                            if (0xau == v7)
                            {
                                v7 = 0x10u | v26; // 920
                                vcc = (0.0f < asfloat(v37)); // 924
                                v8 = vcc ? v7 : v26; // 928
                            }
                            else
                            {
                                vcc = false; // 924
                                v8 = 0x8040u & v26; // 934
                                v7 = 0x0u; // 93c
                                m14 = true; // 940
                                if (0x8040u != v8)
                                {
                                    v7 = 0x1000u & v26; // 950
                                    m16 = true; // 958
                                    if (0x0u == v7)
                                    {
                                        v7 = 0x10u & v26; // 964
                                        m18 = true; // 968
                                        if (0x0u == v7)
                                        {
                                            v11 = 0x4201u & v26; // 974
                                            v7 = 0x0u; // 97c
                                            v8 = v26; // 980
                                            m20 = true; // 984
                                            if (0x0u == v11)
                                            {
                                                vcc = (0x0u != v26); // 98c
                                                m0 = (0.0f < asfloat(v37)); // 990
                                                v8 = 0x10u | v26; // 998
                                                vcc = (m0 && vcc); // 99c
                                                v7 = vcc ? v37 : 0x0u; // 9a0
                                                v8 = vcc ? v8 : v26; // 9a4
                                            }
                                            else
                                            {
                                                vcc = false; // 98c
                                                m0 = false; // 990
                                                vcc = false; // 99c
                                            }
                                        }
                                        else
                                        {
                                            m0 = true; // 9b4
                                            if (0x1bu == v44)
                                            {
                                                v7 = asuint((255.0f * asfloat(v37))); // 9bc
                                                v7 = uint(asfloat(v7)); // 9c4
                                                v7 = (v7 >> 4u) & 0xfu; // 9c8
                                                v7 = asuint(float(v7 & 0xffu)); // 9d0
                                                v53 = asuint((0.06666667f * asfloat(v7))); // 9d4
                                            }
                                            v8 = v26; // 9e0
                                            v7 = v53; // 9e4
                                        }
                                    }
                                    else
                                    {
                                        v8 = 0x20010u & v26; // 9f4
                                        v7 = 0x0u; // 9fc
                                        m0 = true; // a00
                                        if (0x20010u == v8)
                                        {
                                            v7 = asuint((255.0f * asfloat(v37))); // a0c
                                            v7 = uint(asfloat(v7)); // a14
                                            v7 = (v7 >> 4u) & 0xfu; // a18
                                            v7 = asuint(float(v7 & 0xffu)); // a20
                                            v7 = asuint((0.06666667f * asfloat(v7))); // a24
                                        }
                                        v8 = v26; // a30
                                    }
                                    v26 = v8; // a38
                                }
                                v8 = v26; // a40
                                v53 = v7; // a44
                            }
                        }
                        v26 = v8; // a4c
                        v7 = v53; // a50
                    }
                }
            }
            else
            {
                v8 = asuint(float(v5)); // a78
                v11 = asuint(float(v34)); // a7c
                v11 = asuint(mad(asfloat(s76), asfloat(v8), asfloat(v11))); // a80
                v8 = uint(asfloat(v11)); // a84
                v11 = v8 >> (0x5u & 31u); // a88
                v8 = 0x1u << (v8 & 31u); // a8c
                { float4 t = tex(e_0_480).Load(int3(int2(v34, v5), 0)); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // a98
                m16 = true; // aa8
                v41 = typed(e_0_a0, v11); // aac
                { float4 t = tex(e_0_740).Load(int3(int2(v34, v5), 0)); v51 = asuint(t.x); v52 = asuint(t.y); v53 = asuint(t.z); v54 = asuint(t.w); } // ab4
                v11 = asuint((255.0f * asfloat(v55))); // ac4
                v22 = asuint((255.0f * asfloat(v56))); // acc
                v37 = asuint((255.0f * asfloat(v57))); // ad4
                v57 = 0x2000u & v26; // adc
                v8 = v8 & v41; // ae8
                v11 = uint(asfloat(v11)); // aec
                v22 = uint(asfloat(v22)); // af0
                v37 = uint(asfloat(v37)); // af4
                v11 = (v22 << (0x8u & 31u)) | v11; // af8
                v22 = (v37 << (0x10u & 31u)) | v11; // b00
                v11 = 0xfffu & v11; // b08
                v22 = (v22 >> 12u) & 0xfffu; // b10
                v11 = asuint(float(v11)); // b18
                v22 = asuint(float(v22)); // b1c
                v11 = asuint((0.00024420026f * asfloat(v11))); // b20
                v22 = asuint((0.00024420026f * asfloat(v22))); // b28
                v11 = asuint(mad(asfloat(v11), 2.0f, -1.0f)); // b30
                v22 = asuint(mad(asfloat(v22), 2.0f, -1.0f)); // b38
                v37 = asuint((1.0f - abs(asfloat(v11)))); // b40
                vcc = (0.0f <= asfloat(v22)); // b48
                v37 = asuint((asfloat(v37) - abs(asfloat(v22)))); // b4c
                v40 = asuint(saturate((-asfloat(v37)))); // b54
                v55 = vcc ? asuint((-asfloat(v40))) : v40; // b5c
                vcc = (0.0f <= asfloat(v11)); // b64
                v55 = asuint((asfloat(v22) + asfloat(v55))); // b68
                v40 = vcc ? asuint((-asfloat(v40))) : v40; // b6c
                v22 = asuint((asfloat(v55) * asfloat(v55))); // b74
                v11 = asuint((asfloat(v11) + asfloat(v40))); // b78
                v22 = asuint(mad(asfloat(v11), asfloat(v11), asfloat(v22))); // b7c
                v22 = asuint(mad(asfloat(v37), asfloat(v37), asfloat(v22))); // b80
                v56 = asuint(rsqrt(asfloat(v22))); // b84
                v22 = asuint((1.0f - asfloat(v58))); // b88
                v11 = asuint((asfloat(v11) * asfloat(v56))); // b8c
                v40 = asuint((asfloat(v55) * asfloat(v56))); // b90
                v37 = asuint((asfloat(v37) * asfloat(v56))); // b94
                if (0x0u == v57)
                {
                    v41 = v26 >> (0xau & 31u); // ba0
                    v55 = 0x0u; // ba4
                    m18 = true; // ba8
                    v54 = 0x1u & v41; // bb0
                    v41 = 0x0u; // bb4
                    if (0x1u == v54)
                    {
                        v50 = asuint((255.0f * asfloat(v52))); // bc0
                        v7 = asuint((255.0f * asfloat(v7))); // bc8
                        v58 = 0x0u; // bd0
                        v60 = 0x3f800000u; // bd4
                        v61 = v24; // bd8
                        v50 = uint(asfloat(v50)); // bdc
                        v41 = uint(asfloat(v7)); // be0
                        v7 = asuint((255.0f * asfloat(v51))); // be4
                        v52 = v60; // bec
                        v59 = v58; // bf0
                        v51 = v50 << (0x8u & 31u); // bf4
                        v41 = (v41 >> 6u) & 0x1u; // bf8
                        v7 = uint(asfloat(v7)); // c00
                        v55 = v58; // c04
                        v57 = v58; // c08
                        v56 = v60; // c0c
                        v62 = v25; // c10
                        v54 = (v51 & 0x700u) | v7; // c14
                        v7 = 0x8u & v50; // c20
                        v51 = v58; // c24
                        v50 = v58; // c28
                        v63 = v23; // c2c
                        m20 = true; // c30
                        vcc = (0x0u == v7); // c34
                        v7 = vcc ? v53 : 0x0u; // c38
                        if (0x7ffu != v54)
                        {
                            v61 = v24; // c50
                            v62 = v25; // c54
                            v63 = v23; // c58
                            m22 = true; // c5c
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v54 * 32u + 0u)); v58 = t.x; v59 = t.y; v60 = t.z; } // c64
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v54 * 32u + 12u)); v50 = t.x; v51 = t.y; v52 = t.z; } // c6c
                            v55 = asuint((asfloat(v59) * asfloat(v51))); // c78
                            v55 = asuint(mad(asfloat(v58), asfloat(v50), asfloat(v55))); // c7c
                            v55 = asuint(mad(asfloat(v60), asfloat(v52), asfloat(v55))); // c80
                            v57 = asuint(mad((-asfloat(v51)), asfloat(v55), asfloat(v59))); // c84
                            v64 = asuint(mad((-asfloat(v50)), asfloat(v55), asfloat(v58))); // c8c
                            v55 = asuint(mad((-asfloat(v52)), asfloat(v55), asfloat(v60))); // c94
                            v56 = asuint((asfloat(v57) * asfloat(v57))); // c9c
                            v56 = asuint(mad(asfloat(v64), asfloat(v64), asfloat(v56))); // ca0
                            v56 = asuint(mad(asfloat(v55), asfloat(v55), asfloat(v56))); // ca4
                            v65 = asuint(rsqrt(asfloat(v56))); // ca8
                            v56 = asuint((asfloat(v64) * asfloat(v65))); // cac
                            v57 = asuint((asfloat(v57) * asfloat(v65))); // cb0
                            v55 = asuint((asfloat(v55) * asfloat(v65))); // cb4
                            v65 = asuint((asfloat(v58) * asfloat(v52))); // cb8
                            v64 = asuint((asfloat(v60) * asfloat(v51))); // cbc
                            v60 = asuint(mad(asfloat(v60), asfloat(v50), (-asfloat(v65)))); // cc0
                            v64 = asuint(mad(asfloat(v59), asfloat(v52), (-asfloat(v64)))); // cc8
                            v59 = asuint((asfloat(v59) * asfloat(v50))); // cd0
                            v65 = asuint((asfloat(v60) * asfloat(v60))); // cd4
                            v58 = asuint(mad(asfloat(v58), asfloat(v51), (-asfloat(v59)))); // cd8
                            v65 = asuint(mad(asfloat(v64), asfloat(v64), asfloat(v65))); // ce0
                            v65 = asuint(mad(asfloat(v58), asfloat(v58), asfloat(v65))); // ce4
                            v65 = asuint(rsqrt(asfloat(v65))); // ce8
                            v59 = asuint((asfloat(v65) * asfloat(v64))); // cec
                            v60 = asuint((asfloat(v65) * asfloat(v60))); // cf0
                            v58 = asuint((asfloat(v65) * asfloat(v58))); // cf4
                            if (1.0f > asfloat(v53))
                            {
                                v53 = asuint((1.0f - asfloat(v53))); // d08
                                { uint2 t = buf(e_0_840).Load2(b_0_840 + 56u); s28 = t.x; s29 = t.y; } // d10
                                s0 = 0x0u; // d20
                                s1 = 0xc00000u; // d24
                                s2 = 0x18500000u; // d2c
                                s3 = 0x0u; // d34
                                v61 = asuint((asfloat(s29) * asfloat(v35))); // d3c
                                v62 = asuint((asfloat(s29) * asfloat(v36))); // d40
                                { float4 t = tex(e_0_2c0).SampleLevel(samp_0, float2(asfloat(v61), asfloat(v62)), 0.0f); v61 = asuint(t.x); v62 = asuint(t.y); } // d44
                                v62 = asuint(mad(asfloat(v62), 2.0f, -1.0f)); // d54
                                v61 = asuint(mad(asfloat(v61), 2.0f, -1.0f)); // d5c
                                v62 = asuint((asfloat(s28) * asfloat(v62))); // d64
                                v61 = asuint((asfloat(s28) * asfloat(v61))); // d68
                                v63 = asuint((asfloat(v60) * asfloat(v62))); // d6c
                                v64 = asuint((asfloat(v59) * asfloat(v62))); // d70
                                v62 = asuint((asfloat(v58) * asfloat(v62))); // d74
                                v63 = asuint(mad(asfloat(v57), asfloat(v61), asfloat(v63))); // d78
                                v64 = asuint(mad(asfloat(v56), asfloat(v61), asfloat(v64))); // d7c
                                v62 = asuint(mad(asfloat(v55), asfloat(v61), asfloat(v62))); // d80
                                v65 = asuint(mad(asfloat(v53), asfloat(v63), asfloat(v25))); // d84
                                v61 = asuint(mad(asfloat(v53), asfloat(v64), asfloat(v23))); // d8c
                                v53 = asuint(mad(asfloat(v53), asfloat(v62), asfloat(v24))); // d94
                                v63 = asuint((asfloat(v65) * asfloat(v65))); // d9c
                                v63 = asuint(mad(asfloat(v61), asfloat(v61), asfloat(v63))); // da0
                                v63 = asuint(mad(asfloat(v53), asfloat(v53), asfloat(v63))); // da4
                                v64 = asuint(rsqrt(asfloat(v63))); // da8
                                v63 = asuint((asfloat(v64) * asfloat(v61))); // dac
                                v62 = asuint((asfloat(v64) * asfloat(v65))); // db0
                                v61 = asuint((asfloat(v64) * asfloat(v53))); // db4
                            }
                        }
                        v40 = asuint((asfloat(v40) - asfloat(v62))); // dbc
                        v11 = asuint((asfloat(v11) - asfloat(v63))); // dc0
                        v37 = asuint((asfloat(v37) - asfloat(v61))); // dc4
                        vcc = (0x7ffu != v54); // dc8
                        m0 = (0.019607844f < asfloat(v7)); // dd0
                        v62 = asuint(mad(asfloat(v22), asfloat(v40), asfloat(v62))); // ddc
                        v63 = asuint(mad(asfloat(v22), asfloat(v11), asfloat(v63))); // de0
                        v61 = asuint(mad(asfloat(v22), asfloat(v37), asfloat(v61))); // de4
                        v53 = 0x1u | v26; // de8
                        m0 = (m0 && vcc); // dec
                        v11 = asuint((asfloat(v62) * asfloat(v62))); // df0
                        v11 = asuint(mad(asfloat(v63), asfloat(v63), asfloat(v11))); // df4
                        v11 = asuint(mad(asfloat(v61), asfloat(v61), asfloat(v11))); // df8
                        v37 = asuint(rsqrt(asfloat(v11))); // dfc
                        v11 = asuint((asfloat(v63) * asfloat(v37))); // e00
                        v40 = asuint((asfloat(v62) * asfloat(v37))); // e04
                        v37 = asuint((asfloat(v61) * asfloat(v37))); // e08
                        m8 = true; // e0c
                        if (m0)
                        {
                            v36 = asuint(mad(asfloat(v36), 2.0f, -1.0f)); // e1c
                            v35 = asuint(mad(asfloat(v35), 2.0f, -1.0f)); // e24
                            v39 = asuint((asfloat(v36) * asfloat(v60))); // e2c
                            v53 = asuint((asfloat(v36) * asfloat(v36))); // e30
                            v54 = asuint((asfloat(v36) * asfloat(v59))); // e34
                            v36 = asuint((asfloat(v36) * asfloat(v58))); // e38
                            v39 = asuint(mad(asfloat(v35), asfloat(v57), asfloat(v39))); // e3c
                            v53 = asuint(mad(asfloat(v35), asfloat(v35), asfloat(v53))); // e40
                            v54 = asuint(mad(asfloat(v35), asfloat(v56), asfloat(v54))); // e44
                            v36 = asuint(mad(asfloat(v35), asfloat(v55), asfloat(v36))); // e48
                            v56 = asuint((asfloat(v39) * asfloat(v39))); // e4c
                            v53 = asuint(sqrt(asfloat(v53))); // e50
                            s10 = buf(e_0_840).Load(b_0_840 + 64u); // e58
                            { uint4 t = buf(e_0_840).Load4(b_0_840 + 80u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // e60
                            v56 = asuint(mad(asfloat(v54), asfloat(v54), asfloat(v56))); // e68
                            v56 = asuint(mad(asfloat(v36), asfloat(v36), asfloat(v56))); // e6c
                            v35 = asuint(saturate((asfloat(v53) * asfloat(s0)))); // e74
                            v53 = asuint(rsqrt(asfloat(v56))); // e7c
                            v35 = asuint(log2(asfloat(v35))); // e80
                            v39 = asuint(mad(asfloat(v39), (-asfloat(v53)), (-asfloat(v51)))); // e84
                            v54 = asuint(mad(asfloat(v54), (-asfloat(v53)), (-asfloat(v50)))); // e8c
                            v36 = asuint(mad(asfloat(v36), (-asfloat(v53)), (-asfloat(v52)))); // e94
                            v35 = asuint((asfloat(s2) * asfloat(v35))); // e9c
                            v39 = asuint(mad(asfloat(s1), asfloat(v39), asfloat(v51))); // ea0
                            v53 = asuint(mad(asfloat(s1), asfloat(v54), asfloat(v50))); // ea8
                            v36 = asuint(mad(asfloat(s1), asfloat(v36), asfloat(v52))); // eb0
                            v35 = asuint(exp2(asfloat(v35))); // eb8
                            v51 = asuint((asfloat(v51) - asfloat(v39))); // ebc
                            v50 = asuint((asfloat(v50) - asfloat(v53))); // ec0
                            v39 = asuint(mad(asfloat(v51), asfloat(v35), asfloat(v39))); // ec4
                            v51 = asuint((asfloat(v52) - asfloat(v36))); // ec8
                            v53 = asuint(mad(asfloat(v50), asfloat(v35), asfloat(v53))); // ecc
                            v50 = asuint((asfloat(v39) * asfloat(v39))); // ed0
                            v36 = asuint(mad(asfloat(v51), asfloat(v35), asfloat(v36))); // ed4
                            v50 = asuint(mad(asfloat(v53), asfloat(v53), asfloat(v50))); // ed8
                            v50 = asuint(mad(asfloat(v36), asfloat(v36), asfloat(v50))); // edc
                            v35 = asuint(rsqrt(asfloat(v50))); // ee0
                            v39 = asuint(mad(asfloat(v39), asfloat(v35), (-asfloat(v25)))); // ee4
                            v50 = asuint(mad(asfloat(v53), asfloat(v35), (-asfloat(v23)))); // eec
                            v35 = asuint(mad(asfloat(v36), asfloat(v35), (-asfloat(v24)))); // ef4
                            v53 = 0x805u | v26; // efc
                            v25 = asuint(mad(asfloat(v7), asfloat(v39), asfloat(v25))); // f04
                            v23 = asuint(mad(asfloat(v7), asfloat(v50), asfloat(v23))); // f08
                            v24 = asuint(mad(asfloat(v7), asfloat(v35), asfloat(v24))); // f0c
                            v39 = s10; // f10
                            v36 = asuint((asfloat(v25) * asfloat(v25))); // f14
                            v36 = asuint(mad(asfloat(v23), asfloat(v23), asfloat(v36))); // f18
                            v36 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v36))); // f1c
                            v7 = asuint(rsqrt(asfloat(v36))); // f20
                            v23 = asuint((asfloat(v7) * asfloat(v23))); // f24
                            v25 = asuint((asfloat(v7) * asfloat(v25))); // f28
                            v24 = asuint((asfloat(v7) * asfloat(v24))); // f2c
                        }
                        v26 = v53; // f34
                        v55 = v22; // f38
                        v50 = 0x0u; // f3c
                    }
                    v7 = 0x0u; // f44
                }
                else
                {
                    v35 = asuint((255.0f * asfloat(v51))); // f54
                    vcc = (0x0u != v8); // f5c
                    v26 = 0x10u | v26; // f60
                    v41 = 0x0u; // f64
                    m0 = true; // f68
                    v36 = uint(asfloat(v35)); // f6c
                    v35 = vcc ? v22 : 0x0u; // f70
                    v36 = (v36 & 0x80u) | v8; // f74
                    if (0x0u != v36)
                    {
                        v7 = asuint((255.0f * asfloat(v7))); // f84
                        v7 = uint(asfloat(v7)); // f8c
                        v41 = (v7 >> 6u) & 0x1u; // f90
                    }
                    v55 = 0x0u; // f9c
                    m0 = true; // fa0
                    if (vcc)
                    {
                        v7 = asuint((asfloat(v40) - asfloat(v25))); // fa8
                        v11 = asuint((asfloat(v11) - asfloat(v23))); // fac
                        v36 = asuint((asfloat(v37) - asfloat(v24))); // fb0
                        v55 = v22; // fb4
                        v7 = asuint(mad(asfloat(v7), asfloat(v35), asfloat(v25))); // fb8
                        v11 = asuint(mad(asfloat(v11), asfloat(v35), asfloat(v23))); // fc0
                        v35 = asuint(mad(asfloat(v36), asfloat(v35), asfloat(v24))); // fc8
                        v37 = asuint((asfloat(v7) * asfloat(v7))); // fd0
                        v37 = asuint(mad(asfloat(v11), asfloat(v11), asfloat(v37))); // fd4
                        v37 = asuint(mad(asfloat(v35), asfloat(v35), asfloat(v37))); // fd8
                        v36 = asuint(rsqrt(asfloat(v37))); // fdc
                        v11 = asuint((asfloat(v11) * asfloat(v36))); // fe0
                        v40 = asuint((asfloat(v7) * asfloat(v36))); // fe4
                        v37 = asuint((asfloat(v35) * asfloat(v36))); // fe8
                    }
                    v50 = 0x0u; // ff0
                    v7 = v54; // ff4
                }
                v8 = (v26 & 0x400u) | v8; // ffc
                m0 = (0x0u != v41); // 1008
                vcc = (0x0u != v8); // 1010
                m0 = (vcc && m0); // 1014
                cnd = m0; // 1018
                m0 = true; // 1018
                if (cnd)
                {
                    v8 = asuint((asfloat(v40) - asfloat(v25))); // 1020
                    v22 = asuint((asfloat(v11) - asfloat(v23))); // 1024
                    v25 = asuint(mad(asfloat(v8), asfloat(v55), asfloat(v25))); // 1028
                    v8 = asuint((asfloat(v37) - asfloat(v24))); // 102c
                    v23 = asuint(mad(asfloat(v22), asfloat(v55), asfloat(v23))); // 1030
                    v22 = asuint((asfloat(v25) * asfloat(v25))); // 1034
                    v24 = asuint(mad(asfloat(v8), asfloat(v55), asfloat(v24))); // 1038
                    v22 = asuint(mad(asfloat(v23), asfloat(v23), asfloat(v22))); // 103c
                    v22 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v22))); // 1040
                    v22 = asuint(rsqrt(asfloat(v22))); // 1044
                    v23 = asuint((asfloat(v23) * asfloat(v22))); // 1048
                    v25 = asuint((asfloat(v25) * asfloat(v22))); // 104c
                    v24 = asuint((asfloat(v24) * asfloat(v22))); // 1050
                }
            }
            v53 = v7; // 105c
        }
        v35 = 0x7u & v30; // 1064
        m60 = true; // 1068
        g2t = (0x7u == v35);
        g2f = !((0x7u == v35));
    }
    if (g2t)
    {
        v8 = 0x0u; // 1070
        v7 = 0x0u; // 1074
        v9 = v8; // 1078
        v10 = v8; // 107c
        v22 = v8; // 1080
        v11 = v8; // 1084
    }
    if (g2f)
    {
        v7 = 0x490u & v26; // 1090
        m62 = true; // 1098
        g3t = (0x0u == v7);
        g3f = !((0x0u == v7));
    }
    if (g3t)
    {
        v8 = 0x0u; // 10ac
        m64 = true; // 10b0
        v37 = v8; // 10b4
        v36 = v8; // 10b8
        v11 = v8; // 10bc
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 10c4
        v22 = asuint((asfloat(s1) * asfloat(v25))); // 10d0
        v7 = asuint(mad(asfloat(v23), (-asfloat(s0)), (-asfloat(v22)))); // 10d4
        v22 = v8; // 10dc
        v7 = asuint(mad(asfloat(s2), (-asfloat(v24)), asfloat(v7))); // 10e0
        v40 = asuint((0.01f + asfloat(v7))); // 10e8
        v7 = 0x0u; // 10f0
        g4t = !(0.0f > asfloat(v40));
    }
    if (g4t)
    {
        v7 = v26 >> (0x6u & 31u); // 111c
        vcc = (0.0f == asfloat(v39)); // 1120
        v11 = 0x3f800000u; // 1124
        v7 = 0x1u & v7; // 1128
        m0 = (0x1u == v7); // 1130
        vcc = (vcc && m0); // 1138
        v22 = asuint(tex(e_0_4a0).Load(int3(int2(v34, v5), 0)).x); // 1140
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 114c
        s28 = buf(e_1_120).Load(b_1_120 + 280u); // 1154
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1160
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1160
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1160
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1160
        s3 = s28 >> 0x1u; // 116c
        s3 = 0x1u & s3; // 1170
        scc = s3 != 0u; // 1170
        scc = s3 == 0x1u; // 1174
        m66 = scc; // 1178
        v7 = asuint((asfloat(v99) - asfloat(v22))); // 1180
        v7 = asuint((1.0f / asfloat(v7))); // 1184
        v7 = asuint((asfloat(s2) * asfloat(v7))); // 1188
        v39 = vcc ? v7 : v9; // 118c
        vcc = !m58; // 1190
        v7 = asuint(mad(asfloat(v43), asfloat(v39), asfloat(s20))); // 1194
        v8 = asuint(mad(asfloat(v46), asfloat(v39), asfloat(s21))); // 119c
        v22 = asuint(mad(asfloat(v42), asfloat(v39), asfloat(s22))); // 11a4
        v55 = asuint((0.0f + asfloat(v7))); // 11ac
        v56 = asuint((0.0f + asfloat(v8))); // 11b0
        v57 = asuint((0.0f + asfloat(v22))); // 11b4
        if (vcc)
        {
            v58 = 0x0u; // 11cc
            v59 = v58; // 11d0
            v60 = v58; // 11d4
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 11dc
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 11e4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11e4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 11ec
            v7 = asuint((asfloat(s8) * asfloat(v55))); // 11f8
            v11 = asuint((asfloat(s12) * asfloat(v55))); // 11fc
            v22 = asuint((asfloat(s0) * asfloat(v55))); // 1200
            v7 = asuint(mad(asfloat(s9), asfloat(v56), asfloat(v7))); // 1204
            v11 = asuint(mad(asfloat(s13), asfloat(v56), asfloat(v11))); // 1208
            v22 = asuint(mad(asfloat(s1), asfloat(v56), asfloat(v22))); // 120c
            v7 = asuint(mad(asfloat(s10), asfloat(v57), asfloat(v7))); // 1210
            v11 = asuint(mad(asfloat(s14), asfloat(v57), asfloat(v11))); // 1214
            v22 = asuint(mad(asfloat(s2), asfloat(v57), asfloat(v22))); // 1218
            v8 = asuint((asfloat(s11) + asfloat(v7))); // 121c
            v11 = asuint((asfloat(s15) + asfloat(v11))); // 1220
            v7 = asuint((asfloat(s3) + asfloat(v22))); // 1224
            v22 = 0x3f800000u; // 1228
            v40 = asuint(mad(asfloat(v8), 2.0f, -1.0f)); // 122c
            v41 = asuint(mad(asfloat(v11), 2.0f, -1.0f)); // 1234
            m0 = !(abs(asfloat(v40)) > 1.0f); // 1240
            m2 = !(abs(asfloat(v41)) > 1.0f); // 1248
            v36 = 0x7fffffffu & v40; // 1250
            v37 = 0x7fffffffu & v41; // 1258
            m0 = (m0 && m2); // 1260
            m18 = true; // 1264
            if (m0)
            {
                v22 = 0x3f800000u; // 1274
                s0 = 0x92u; // 1278
                s1 = 0xc00000u; // 127c
                s2 = 0x14500000u; // 1284
                s3 = 0x0u; // 128c
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v8), asfloat(v11)), asfloat(v22)); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); } // 1294
                v8 = asuint(max(asfloat(v36), asfloat(v37))); // 12a0
                v8 = asuint((-0.9f + asfloat(v8))); // 12a4
                v22 = asuint(saturate((10.0f * asfloat(v8)))); // 12ac
            }
            v7 = asuint(mad(asfloat(v7), asfloat(v59), (-asfloat(v58)))); // 12c0
            v7 = asuint(max(0.0f, asfloat(v7))); // 12c8
            v7 = asuint(min(asfloat(v60), asfloat(v7))); // 12cc
            v7 = asuint((-1.442695f * asfloat(v7))); // 12d0
            v7 = asuint(exp2(asfloat(v7))); // 12d8
            v11 = asuint(saturate((asfloat(s17) + asfloat(v7)))); // 12dc
            v8 = asuint((asfloat(s16) - asfloat(v11))); // 12e4
            v11 = asuint(mad(asfloat(v22), asfloat(v8), asfloat(v11))); // 12e8
        }
        v7 = uint(int(asfloat(v38))); // 12f4
        v54 = uint(int(asfloat(v6))); // 12f8
        v8 = 0x0u; // 12fc
        s51 = s28 & 0x2u; // 1308
        scc = s51 != 0u; // 1308
        v41 = 0x3fu & v7; // 130c
        v40 = 0x3fu & v54; // 1310
        vcc = (0x0u == v35); // 1314
        v48 = asuint((asfloat(v48) * asfloat(v39))); // 1318
        v49 = asuint((asfloat(v49) * asfloat(v39))); // 131c
        v22 = asuint(tex_array(e_0_5e0).Load(int4(int3(v41, v40, v8), 0)).x); // 1324
        s8 = s88 & 0x3fu; // 1334
        scc = s8 != 0u; // 1334
        v36 = asuint(float(s8 & 0xffu)); // 1338
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s68 = t.x; s69 = t.y; } // 133c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s52 = t.x; s53 = t.y; s54 = t.z; s55 = t.w; } // 1344
        s0 = buf(e_1_e0).Load(b_1_e0 + 452u); // 134c
        v96 = asuint((0.618034f * asfloat(v36))); // 1354
        v97 = asuint((0.25f * asfloat(s55))); // 1360
        scc = s0 != 0x0u; // 136c
        m0 = (0.0f < asfloat(v53)); // 1370
        m84 = scc; // 1378
        scc = s68 != 0x0u; // 137c
        m70 = scc; // 1380
        m2 = (vcc && m0); // 1384
        v22 = asuint((0.618034f * asfloat(v36) + asfloat(v22))); // 138c
        v38 = asuint(fract(asfloat(v22))); // 1394
        v22 = asuint((asfloat(v38) + asfloat(v38))); // 1398
        v22 = asuint((3.1415927f * asfloat(v22))); // 139c
        v37 = asuint((0.15915494f * asfloat(v22))); // 13a4
        v37 = asuint(trunc(asfloat(v37))); // 13a8
        v22 = asuint((asfloat(v22) * 0.15915494f + (-asfloat(v37)))); // 13ac
        v37 = asuint((asfloat(v47) * asfloat(v39))); // 13b4
        v51 = asuint(sin_turns(asfloat(v22))); // 13b8
        v52 = asuint(cos_turns(asfloat(v22))); // 13bc
        v22 = v8; // 13c0
        cnd = m2; // 13c4
        m2 = true; // 13c4
        if (cnd)
        {
            v8 = buf(e_0_260).Load(at(b_0_260, v45 * 48u + 12u)); // 13e0
            v8 = v8 >> (0x10u & 31u); // 13ec
            v8 = buf(e_0_60).Load(at(b_0_60, v8 * 32u + 24u)); // 13f0
            v36 = 0x300000u & v8; // 13fc
            v22 = (v8 >> 20u) & 0x1u; // 1404
            vcc = (0x200000u == v36); // 140c
            v8 = vcc ? 0x1u : 0x0u; // 1414
        }
        m2 = (0x0u != v22); // 1428
        v36 = 0x3f800000u; // 1430
        v45 = 0x0u; // 1434
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 143c
        scc = s8 != 0x0u; // 1448
        g5t = !scc;
        g5f = scc;
    }
    if (g5t)
    {
        v8 = v36; // 2690
        v37 = v36; // 2694
        v22 = v45; // 2698
        v40 = v45; // 269c
        v7 = 0x0u; // 26a0
    }
    if (g5f)
    {
        v22 = asuint((asfloat(v25) * asfloat(v46))); // 1458
        v36 = asuint(min(abs(asfloat(v50)), asfloat(s90))); // 145c
        vcc = (0x6u != v44); // 1464
        v22 = asuint(mad(asfloat(v23), (-asfloat(v43)), (-asfloat(v22)))); // 1468
        v36 = asuint((0.5f * asfloat(v36))); // 1470
        v22 = asuint(mad(asfloat(v42), (-asfloat(v24)), asfloat(v22))); // 1474
        v42 = asuint((asfloat(s89) * -0.5f)); // 147c
        v36 = vcc ? v36 : 0x0u; // 1484
        vcc = m84; // 1488
        v22 = asuint((asfloat(v50) * asfloat(v22))); // 148c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1494
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 1494
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 149c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 149c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 149c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 149c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14a8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14a8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 14a8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 14a8
        v22 = asuint(med3(asfloat(v22), asfloat(v42), asfloat(s90))); // 14b0
        v42 = asuint((asfloat(s75) * asfloat(v38))); // 14b8
        m14 = (0x0u != v8); // 14bc
        v44 = asuint(mad(1.5f, abs(asfloat(v22)), asfloat(v36))); // 14c4
        v36 = asuint(mad(asfloat(s54), asfloat(s33), asfloat(v42))); // 14d0
        v46 = asuint(mad(asfloat(s54), asfloat(s34), asfloat(v42))); // 14d8
        v8 = asuint(mad(asfloat(s54), asfloat(s32), asfloat(v42))); // 14e0
        v42 = asuint(mad(asfloat(s8), asfloat(v48), asfloat(s16))); // 14ec
        v43 = asuint(mad(asfloat(s9), asfloat(v49), asfloat(s17))); // 14f4
        v47 = s32; // 14fc
        v45 = asuint(mad(asfloat(s10), asfloat(v37), asfloat(s18))); // 1500
        v22 = asuint((0.5f - asfloat(v8))); // 1508
        v36 = asuint((0.5f - asfloat(v36))); // 150c
        v46 = asuint((0.5f - asfloat(v46))); // 1510
        v8 = asuint(max(abs(asfloat(v42)), abs(asfloat(v43)))); // 1514
        if (vcc)
        {
            v50 = asuint((-0.5f + asfloat(v45))); // 1520
            v50 = asuint((-0.4f + abs(asfloat(v50)))); // 1524
            v50 = asuint(max(0.0f, asfloat(v50))); // 1530
            v50 = asuint((5.0000005f * asfloat(v50))); // 1534
            v8 = asuint(max(asfloat(v50), asfloat(v8))); // 153c
        }
        v53 = 0x8u; // 1540
        m12 = true; // 1544
        if (asfloat(v8) < asfloat(v22))
        {
            v22 = 0xffffffffu; // 1558
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 1560
            scc = s8 != 0x3f800000u; // 156c
            if (scc)
            {
                v22 = uint(asfloat(s76)); // 1574
                v22 = v22 * v54; // 1580
                v22 = v22 + v7; // 1588
                v50 = v22 >> (0x5u & 31u); // 158c
                v22 = 0x1u << (v22 & 31u); // 1590
                v50 = buf(e_0_220).Load(at(b_0_220, v50 * 4u + 0u)); // 159c
                v22 = v22 & v50; // 15a8
                vcc = (0x0u != v22); // 15ac
                v22 = vcc ? 0xffffffffu : 0x0u; // 15b0
            }
            vcc = (0xffffffffu == v22); // 15b8
            v53 = vcc ? 0x9u : 0x8u; // 15bc
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 15c8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 15c8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 15c8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 15c8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 15d4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 15d4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 15d4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 15d4
        vcc = m84; // 15dc
        v58 = asuint(mad(asfloat(v48), asfloat(s20), asfloat(s28))); // 15e4
        v59 = asuint(mad(asfloat(v49), asfloat(s21), asfloat(s29))); // 15ec
        v50 = asuint(mad(asfloat(v37), asfloat(s22), asfloat(s30))); // 15f4
        v22 = asuint(max(abs(asfloat(v58)), abs(asfloat(v59)))); // 15fc
        if (vcc)
        {
            v60 = asuint((-0.5f + asfloat(v50))); // 1608
            v60 = asuint((-0.4f + abs(asfloat(v60)))); // 160c
            v60 = asuint(max(0.0f, asfloat(v60))); // 1618
            v60 = asuint((5.0000005f * asfloat(v60))); // 161c
            v22 = asuint(max(asfloat(v60), asfloat(v22))); // 1624
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1628
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1628
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1628
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1628
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1634
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 1634
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 1634
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 1634
        v62 = 0x2u | v53; // 163c
        vcc = (asfloat(v22) < asfloat(v36)); // 1640
        v63 = vcc ? v62 : v53; // 1644
        vcc = m84; // 1648
        v60 = asuint(mad(asfloat(v48), asfloat(s24), asfloat(s36))); // 1650
        v61 = asuint(mad(asfloat(v49), asfloat(s25), asfloat(s37))); // 1658
        v53 = asuint(mad(asfloat(v37), asfloat(s26), asfloat(s38))); // 1660
        v36 = asuint(max(abs(asfloat(v60)), abs(asfloat(v61)))); // 1668
        if (vcc)
        {
            v62 = asuint((-0.5f + asfloat(v53))); // 1674
            v62 = asuint((-0.4f + abs(asfloat(v62)))); // 1678
            v62 = asuint(max(0.0f, asfloat(v62))); // 1684
            v62 = asuint((5.0000005f * asfloat(v62))); // 1688
            v36 = asuint(max(asfloat(v62), asfloat(v36))); // 1690
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1694
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1694
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1694
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1694
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 169c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 169c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 169c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 169c
        v64 = 0x4u | v63; // 16a4
        m8 = (asfloat(v36) < asfloat(v46)); // 16a8
        vcc = m84; // 16b0
        v46 = m8 ? v64 : v63; // 16b4
        v62 = asuint(mad(asfloat(v48), asfloat(s28), asfloat(s44))); // 16c0
        v48 = s46; // 16c8
        v49 = asuint(mad(asfloat(v49), asfloat(s29), asfloat(s45))); // 16cc
        v48 = asuint(mad(asfloat(s30), asfloat(v37), asfloat(v48))); // 16d4
        v37 = asuint(max(abs(asfloat(v62)), abs(asfloat(v49)))); // 16d8
        if (vcc)
        {
            v63 = asuint((-0.5f + asfloat(v48))); // 16e4
            v63 = asuint((-0.4f + abs(asfloat(v63)))); // 16e8
            v63 = asuint(max(0.0f, asfloat(v63))); // 16f4
            v63 = asuint((5.0000005f * asfloat(v63))); // 16f8
            v37 = asuint(max(asfloat(v63), asfloat(v37))); // 1700
        }
        v63 = firstbitlow(v46); // 1704
        s43 = 0x0u; // 1720
        vcc = (0x1u == v63); // 1724
        v64 = asuint(float(int(v63))); // 1728
        m12 = (0x2u == v63); // 172c
        m10 = (0x3u == v63); // 1734
        s42 = 0x14500000u; // 173c
        v42 = vcc ? v58 : v42; // 1744
        v43 = vcc ? v59 : v43; // 1748
        v46 = asuint((0.5f + asfloat(v64))); // 174c
        s41 = 0xc00000u; // 1750
        s40 = 0x92u; // 1758
        v42 = m12 ? v60 : v42; // 175c
        v43 = m12 ? v61 : v43; // 1764
        v61 = asuint((-35.0f + asfloat(v39))); // 176c
        v66 = asuint((1.0f / asfloat(s52))); // 1774
        v50 = vcc ? v50 : v45; // 1778
        v58 = m10 ? v62 : v42; // 177c
        v42 = asuint((0.25f * asfloat(v46))); // 1784
        v43 = m10 ? v49 : v43; // 178c
        v46 = 0x9u + v63; // 1794
        v61 = asuint(saturate((-0.05f * asfloat(v61)))); // 1798
        v50 = m12 ? v53 : v50; // 17a4
        v42 = asuint(mad(0.25f, asfloat(v43), asfloat(v42))); // 17ac
        v43 = asuint((0.5f + asfloat(v58))); // 17b4
        v46 = buf(e_1_e0).Load(at(b_1_e0, v46 * 16u + 8u)); // 17bc
        v61 = asuint((asfloat(v61) + asfloat(v61))); // 17c4
        { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v43), asfloat(v42)), 0.0f); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); } // 17c8
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 17e0
        v61 = asuint(mad(asfloat(v64), asfloat(v61), 1.0f)); // 17e8
        s31 = buf(e_1_120).Load(b_1_120 + 292u); // 17f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 17fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 17fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1804
        v49 = asuint((asfloat(s29) * asfloat(v25))); // 180c
        v49 = asuint(mad(asfloat(s28), asfloat(v23), asfloat(v49))); // 1810
        v49 = asuint(mad(asfloat(s30), asfloat(v24), asfloat(v49))); // 1814
        v62 = s21; // 181c
        v65 = s17; // 1820
        v67 = s25; // 1824
        v62 = vcc ? v62 : s20; // 1828
        v65 = vcc ? v65 : s16; // 182c
        v64 = vcc ? v67 : s24; // 1830
        v67 = asuint(saturate((asfloat(v49) + 1.0f))); // 1834
        v62 = m12 ? s22 : v62; // 183c
        v65 = m12 ? s18 : v65; // 1844
        v45 = m10 ? s19 : v65; // 184c
        m8 = (1.0f == asfloat(v59)); // 1858
        m16 = (1.0f == asfloat(v58)); // 1864
        v58 = asuint((1.0f / asfloat(v61))); // 186c
        v59 = m12 ? s26 : v64; // 1870
        v61 = m10 ? s23 : v62; // 1878
        v62 = asuint((asfloat(v67) * asfloat(v66))); // 1880
        m18 = (1.0f == asfloat(v60)); // 1884
        m8 = (m16 && m8); // 188c
        v53 = m10 ? s27 : v59; // 1890
        v60 = m10 ? v48 : v50; // 1898
        v59 = asuint(mad(asfloat(v61), asfloat(v62), asfloat(v45))); // 18a0
        m8 = (m18 && m8); // 18a8
        v44 = asuint((asfloat(v44) * asfloat(v58))); // 18ac
        m16 = m8; // 18b0
        m8 = (0.0f < asfloat(v49)); // 18b4
        m16 = !m16; // 18bc
        v48 = asuint(min(asfloat(v59), asfloat(v53))); // 18c0
    }
    // 18c4: whether some lane of the console wave has the bit
    if (g5f && m16) wave_words[0u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g5f) scc = wave_words[0u + own * WORDS] != 0u;
    if (g5f)
    {
        s18 = scc ? 0x0u : 0x1u; // 18c8
        m16 = (0x0u == v63); // 18cc
        scc = s31 != 0x0u; // 18d4
        v53 = v45; // 18d8
        v50 = asuint((asfloat(v38) * asfloat(v48))); // 18dc
        v44 = asuint(mad((-asfloat(v44)), asfloat(v46), asfloat(v60))); // 18e0
        m40 = (s18 != 0x0u); // 18e8
        m52 = scc; // 18f0
        m14 = (m14 && m8); // 18f4
        m14 = (m16 && m14); // 18f8
        cnd = m14; // 18fc
        m14 = true; // 18fc
        if (cnd)
        {
            v49 = asuint((1.0f - abs(asfloat(v49)))); // 1900
            v49 = asuint(mad(7.0f, asfloat(v49), 2.0f)); // 1908
            v50 = asuint(mad(asfloat(v48), asfloat(v49), asfloat(v50))); // 1914
            v53 = asuint((asfloat(v45) * asfloat(v49))); // 1918
        }
        v48 = asuint((asfloat(v53) + asfloat(v50))); // 1930
        v49 = asuint((1.0f - asfloat(v11))); // 1934
        v44 = asuint((asfloat(v44) - asfloat(v48))); // 1938
        v48 = asuint(saturate((1.3333334f * asfloat(v49)))); // 193c
        s42 = buf(e_0_860).Load(b_0_860 + 1852u); // 194c
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1954
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 195c
        s14 = s42 & 0x3u; // 1968
        scc = s14 != 0u; // 1968
        v49 = asuint((asfloat(v57) - asfloat(s18))); // 196c
        scc = s14 != 0x0u; // 1970
        m18 = scc; // 1974
        m14 = (asfloat(s31) > asfloat(v49)); // 1978
        m14 = (m14 && m18); // 1980
        cnd = m14; // 1984
        m14 = true; // 1984
        if (cnd)
        {
            v53 = s30; // 1994
            v58 = s29; // 1998
            v60 = s28; // 199c
            s18 = s42 & 0x8u; // 19a0
            scc = s18 != 0u; // 19a0
            scc = s18 != 0x0u; // 19a4
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 19ac
            v50 = s34; // 19b8
            v57 = s33; // 19bc
            v59 = s32; // 19c0
            if (scc)
            {
                v50 = asuint((asfloat(v55) - asfloat(s16))); // 19c8
                v53 = asuint((asfloat(v56) - asfloat(s17))); // 19cc
                s44 = 0x92u; // 19d8
                s45 = 0xc00000u; // 19dc
                s46 = 0x14500000u; // 19e4
                s47 = 0x0u; // 19ec
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 19f4
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 19f4
                v55 = asuint((asfloat(s22) * 0.5f)); // 1a00
                v56 = asuint((asfloat(s23) * 0.5f)); // 1a08
                v57 = asuint((0.5f * asfloat(s22) + asfloat(s20))); // 1a10
                v58 = asuint((0.5f * asfloat(s23) + asfloat(s21))); // 1a18
                v59 = asuint((1.0f / asfloat(s18))); // 1a20
                v57 = asuint((asfloat(v50) - asfloat(v57))); // 1a24
                v58 = asuint((asfloat(v53) - asfloat(v58))); // 1a28
                v55 = asuint((1.0f / asfloat(v55))); // 1a2c
                v56 = asuint((1.0f / asfloat(v56))); // 1a30
                v55 = asuint(saturate((abs(asfloat(v57)) * asfloat(v55)))); // 1a34
                v57 = asuint((1.0f / asfloat(s22))); // 1a3c
                v56 = asuint(saturate((abs(asfloat(v58)) * asfloat(v56)))); // 1a40
                v63 = asuint(max(asfloat(v55), asfloat(v56))); // 1a48
                v55 = asuint((asfloat(v50) - asfloat(s20))); // 1a4c
                v56 = asuint((asfloat(v53) - asfloat(s21))); // 1a50
                v50 = asuint((asfloat(v50) - asfloat(s16))); // 1a54
                v53 = asuint((asfloat(v53) - asfloat(s17))); // 1a58
                v63 = asuint((-0.8f + asfloat(v63))); // 1a5c
                v64 = asuint((asfloat(v55) * asfloat(v57))); // 1a64
                v55 = asuint((1.0f / asfloat(s23))); // 1a68
                v50 = asuint((asfloat(v50) * asfloat(v59))); // 1a74
                v63 = asuint(saturate((5.0000005f * asfloat(v63)))); // 1a78
                v59 = asuint((1.0f / asfloat(s19))); // 1a84
                v66 = asuint(mad(-2.0f, asfloat(v63), 3.0f)); // 1a88
                v65 = asuint(mad((-asfloat(v56)), asfloat(v55), 1.0f)); // 1a90
                v66 = asuint((asfloat(v63) * asfloat(v66))); // 1a98
                v53 = asuint(mad((-asfloat(v53)), asfloat(v59), 1.0f)); // 1a9c
                v63 = asuint((asfloat(v63) * asfloat(v66))); // 1aa4
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v64), asfloat(v65)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // 1aac
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v53)), 0.0f); v59 = asuint(t.x); v60 = asuint(t.y); v61 = asuint(t.z); v62 = asuint(t.w); } // 1ac8
                v59 = asuint((asfloat(v59) - asfloat(v55))); // 1ae4
                v60 = asuint((asfloat(v60) - asfloat(v56))); // 1ae8
                v61 = asuint((asfloat(v61) - asfloat(v57))); // 1aec
                v62 = asuint((asfloat(v62) - asfloat(v58))); // 1af0
                v66 = asuint(mad(asfloat(v59), asfloat(v63), asfloat(v55))); // 1af4
                v67 = asuint(mad(asfloat(v60), asfloat(v63), asfloat(v56))); // 1afc
                v68 = asuint(mad(asfloat(v61), asfloat(v63), asfloat(v57))); // 1b04
                v69 = asuint(mad(asfloat(v62), asfloat(v63), asfloat(v58))); // 1b0c
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v64), asfloat(v65)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // 1b18
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v53)), 0.0f); v59 = asuint(t.x); v60 = asuint(t.y); v61 = asuint(t.z); v62 = asuint(t.w); } // 1b34
                v50 = asuint((asfloat(v59) - asfloat(v55))); // 1b44
                v53 = asuint((asfloat(v60) - asfloat(v56))); // 1b48
                v59 = asuint((asfloat(v61) - asfloat(v57))); // 1b4c
                v60 = asuint((asfloat(v62) - asfloat(v58))); // 1b50
                v55 = asuint(mad(asfloat(v50), asfloat(v63), asfloat(v55))); // 1b54
                v53 = asuint(mad(asfloat(v53), asfloat(v63), asfloat(v56))); // 1b58
                v56 = asuint(mad(asfloat(v59), asfloat(v63), asfloat(v57))); // 1b60
                v61 = asuint(mad(asfloat(v60), asfloat(v63), asfloat(v58))); // 1b68
                v59 = asuint((asfloat(v66) * asfloat(v69))); // 1b70
                v57 = asuint((asfloat(v67) * asfloat(v69))); // 1b74
                v50 = asuint((asfloat(v68) * asfloat(v69))); // 1b78
                v58 = asuint((asfloat(v53) * asfloat(v61))); // 1b7c
                v60 = asuint((asfloat(v55) * asfloat(v61))); // 1b80
                v53 = asuint((asfloat(v56) * asfloat(v61))); // 1b84
            }
            s16 = s42 & 0x28u; // 1b88
            scc = s16 != 0u; // 1b88
            scc = s16 == 0x28u; // 1b8c
            if (scc)
            {
                v59 = asuint((asfloat(s32) * asfloat(v59))); // 1b94
                v57 = asuint((asfloat(s33) * asfloat(v57))); // 1b98
                v50 = asuint((asfloat(s34) * asfloat(v50))); // 1b9c
                v60 = asuint((asfloat(s28) * asfloat(v60))); // 1ba0
                v58 = asuint((asfloat(s29) * asfloat(v58))); // 1ba4
                v53 = asuint((asfloat(s30) * asfloat(v53))); // 1ba8
            }
            s16 = s42 & 0x10u; // 1bac
            scc = s16 != 0u; // 1bac
            scc = s16 != 0x0u; // 1bb0
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1bc4
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1bc4
                v55 = asuint((asfloat(s16) - asfloat(v59))); // 1bd0
                v56 = asuint((asfloat(s17) - asfloat(v57))); // 1bd4
                v61 = asuint((asfloat(s18) - asfloat(v50))); // 1bd8
                v62 = asuint((asfloat(s20) - asfloat(v60))); // 1bdc
                v63 = asuint((asfloat(s21) - asfloat(v58))); // 1be0
                v64 = asuint((asfloat(s22) - asfloat(v53))); // 1be4
                v59 = asuint(mad(asfloat(s19), asfloat(v55), asfloat(v59))); // 1be8
                v57 = asuint(mad(asfloat(s19), asfloat(v56), asfloat(v57))); // 1bec
                v50 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v50))); // 1bf0
                v60 = asuint(mad(asfloat(s19), asfloat(v62), asfloat(v60))); // 1bf4
                v58 = asuint(mad(asfloat(s19), asfloat(v63), asfloat(v58))); // 1bf8
                v53 = asuint(mad(asfloat(s19), asfloat(v64), asfloat(v53))); // 1bfc
            }
            v55 = asuint(max(0.0001f, (-asfloat(s74)))); // 1c08
            v56 = asuint(max(asfloat(v60), asfloat(v59))); // 1c14
            v57 = asuint(max(asfloat(v58), asfloat(v57))); // 1c18
            v49 = asuint((asfloat(s31) - asfloat(v49))); // 1c1c
            v50 = asuint(max(asfloat(v53), asfloat(v50))); // 1c20
            v55 = asuint((1.0f / asfloat(v55))); // 1c24
            v53 = asuint((asfloat(v56) + asfloat(v57))); // 1c28
            v50 = asuint((asfloat(v53) + asfloat(v50))); // 1c2c
            v49 = asuint((asfloat(v49) * asfloat(v55))); // 1c30
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 1c38
            v49 = asuint(max(0.0f, asfloat(v49))); // 1c40
            v49 = asuint((asfloat(v50) * asfloat(v49))); // 1c44
            v49 = asuint((asfloat(s16) * asfloat(v49))); // 1c4c
            v49 = asuint((-1.442695f * asfloat(v49))); // 1c50
            v49 = asuint(exp2(asfloat(v49))); // 1c58
            v49 = asuint((1.0f - asfloat(v49))); // 1c5c
            v48 = asuint(max(asfloat(v48), asfloat(v49))); // 1c60
        }
        v48 = asuint(saturate(asfloat(v48))); // 1c78
        v53 = 0x8u & v30; // 1c80
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1c88
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1c90
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1c90
        v49 = s24; // 1c9c
        v47 = vcc ? s21 : v47; // 1ca0
        v50 = asuint(mad(asfloat(s17), asfloat(v48), asfloat(s16))); // 1ca8
        m20 = true; // 1cb0
        v48 = vcc ? s25 : v49; // 1cb4
        v47 = m12 ? s22 : v47; // 1cbc
        v49 = m12 ? s26 : v48; // 1cc4
        v48 = m10 ? s23 : v47; // 1ccc
        v47 = m10 ? s27 : v49; // 1cd4
        v49 = asuint((asfloat(v47) * asfloat(v50))); // 1cdc
        v50 = 0x3f800000u; // 1ce0
        if (0x0u == v53)
        {
            v50 = asuint(tex(e_0_760).Load(int3(int2(v7, v54), 0)).x); // 1cfc
        }
        v47 = 0x0u; // 1d0c
        m20 = true; // 1d10
        if (0.0f < asfloat(v50))
        {
            v47 = v50; // 1d28
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1d30
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1d30
            v7 = asuint((asfloat(s14) + -1.0f)); // 1d3c
            v7 = asuint(mad(asfloat(v50), asfloat(v7), 1.0f)); // 1d44
            v48 = asuint((asfloat(v48) * asfloat(v7))); // 1d4c
        }
        vcc = m40; // 1d54
        if (!vcc)
        {
            v7 = asuint((asfloat(s54) + asfloat(s54))); // 26b0
            v50 = asuint((asfloat(v97) + asfloat(v97))); // 26b8
            v53 = asuint((0.0f + asfloat(v44))); // 26bc
            v54 = v43; // 26c0
            s20 = 0x3092u; // 26c4
            v56 = asuint((asfloat(v52) * asfloat(v7))); // 26c8
            v57 = asuint((asfloat(v51) * asfloat(v50))); // 26cc
            v55 = asuint((asfloat(v51) * asfloat(v7))); // 26d0
            v58 = asuint((asfloat(v52) * asfloat(v50))); // 26d4
            v7 = asuint((asfloat(v51) * asfloat(v7) + asfloat(v43))); // 26d8
            v50 = asuint((asfloat(v52) * asfloat(v50) + asfloat(v42))); // 26e0
            v56 = asuint(mad((-asfloat(v56)), 0.5f, asfloat(v43))); // 26e8
            v57 = asuint(mad(0.5f, asfloat(v57), asfloat(v42))); // 26f0
            s21 = 0xc00000u; // 26f8
            s22 = 0x18500000u; // 2700
            s23 = 0x0u; // 2708
            v54 = asuint(mad(0.25f, asfloat(v55), asfloat(v54))); // 270c
            v55 = asuint(mad(0.25f, (-asfloat(v58)), asfloat(v42))); // 2714
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v7), asfloat(v50)), asfloat(v53))); // 2724
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v56), asfloat(v57)), asfloat(v53))); // 2730
            v53 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v54), asfloat(v55)), asfloat(v53))); // 273c
            m12 = !m8; // 274c
            v7 = asuint((asfloat(v7) + asfloat(v50))); // 2754
            v50 = 0x0u; // 2758
            v7 = asuint((asfloat(v7) + asfloat(v53))); // 2760
            v53 = 0x3f800000u; // 2764
            v7 = asuint((0.33333334f * asfloat(v7))); // 2768
            v54 = v53; // 2770
            v55 = v53; // 2774
            vcc = !(0.0001f > asfloat(v7)); // 2778
            m12 = (m12 || vcc); // 2780
            m84 = true; // 2784
            if (m12)
            {
                v54 = asuint((asfloat(v51) * asfloat(v48))); // 278c
                v55 = asuint((asfloat(v52) * asfloat(v48))); // 2790
                v56 = v43; // 279c
                v57 = v42; // 27a0
                v50 = asuint((asfloat(s54) * asfloat(v54))); // 27a4
                v53 = asuint((asfloat(v97) * asfloat(v55))); // 27a8
                v55 = asuint((asfloat(s54) * asfloat(v55))); // 27ac
                v54 = asuint((asfloat(v97) * asfloat(v54))); // 27b0
                s28 = 0x92u; // 27b4
                v58 = asuint((-0.9659258f * asfloat(v50))); // 27b8
                v59 = asuint((0.9659258f * asfloat(v53))); // 27c0
                v60 = asuint((-0.70710665f * asfloat(v55))); // 27c8
                v61 = asuint((-0.70710665f * asfloat(v54))); // 27d0
                v62 = asuint((-0.25881916f * asfloat(v50))); // 27d8
                v58 = asuint(mad(0.25881907f, asfloat(v55), asfloat(v58))); // 27e0
                v59 = asuint(mad(0.25881907f, asfloat(v54), asfloat(v59))); // 27e8
                v63 = asuint((0.25881916f * asfloat(v53))); // 27f0
                v60 = asuint(mad(0.7071069f, asfloat(v50), asfloat(v60))); // 27f8
                v61 = asuint(mad(-0.7071069f, asfloat(v53), asfloat(v61))); // 2800
                v56 = asuint(mad(0.044194173f, asfloat(v58), asfloat(v56))); // 2808
                v58 = v43; // 2810
                v57 = asuint(mad(0.044194173f, asfloat(v59), asfloat(v57))); // 2814
                v59 = v42; // 281c
                s29 = 0xc00000u; // 2820
                s30 = 0x14000000u; // 2828
                s31 = 0x0u; // 282c
                v65 = asuint((-0.9659257f * asfloat(v55))); // 2830
                v66 = asuint((-0.9659257f * asfloat(v54))); // 2838
                v58 = asuint(mad(0.095090725f, asfloat(v60), asfloat(v58))); // 2840
                v59 = asuint(mad(0.095090725f, asfloat(v61), asfloat(v59))); // 2848
                v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 2854
                v62 = asuint(mad(0.9659258f, asfloat(v55), asfloat(v62))); // 2860
                v60 = v43; // 2868
                v63 = asuint(mad(0.9659258f, asfloat(v54), asfloat(v63))); // 286c
                v61 = v42; // 2874
                v68 = asuint((0.70710677f * asfloat(v50))); // 2878
                v69 = asuint((-0.70710677f * asfloat(v53))); // 2880
                v60 = asuint(mad(0.157518f, asfloat(v62), asfloat(v60))); // 2888
                v67 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 2890
                v61 = asuint(mad(0.157518f, asfloat(v63), asfloat(v61))); // 289c
                v65 = asuint(mad(-0.25881943f, asfloat(v50), asfloat(v65))); // 28a4
                v62 = v43; // 28ac
                v66 = asuint(mad(0.25881943f, asfloat(v53), asfloat(v66))); // 28b0
                v63 = v42; // 28b8
                v71 = asuint((-0.2588195f * asfloat(v55))); // 28bc
                v72 = asuint((-0.2588195f * asfloat(v54))); // 28c4
                v62 = asuint(mad(0.22963966f, asfloat(v65), asfloat(v62))); // 28cc
                v70 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 28d4
                v63 = asuint(mad(0.22963966f, asfloat(v66), asfloat(v63))); // 28e0
                v68 = asuint(mad(0.7071068f, asfloat(v55), asfloat(v68))); // 28e8
                v65 = v43; // 28f0
                v69 = asuint(mad(0.7071068f, asfloat(v54), asfloat(v69))); // 28f4
                v66 = v42; // 28fc
                v74 = asuint((-0.25881726f * asfloat(v55))); // 2900
                v75 = asuint((-0.25881726f * asfloat(v54))); // 2908
                v65 = asuint(mad(0.31029314f, asfloat(v68), asfloat(v65))); // 2910
                v73 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 2918
                v66 = asuint(mad(0.31029314f, asfloat(v69), asfloat(v66))); // 2924
                v71 = asuint(mad(-0.9659257f, asfloat(v50), asfloat(v71))); // 292c
                v68 = v43; // 2934
                v72 = asuint(mad(0.9659257f, asfloat(v53), asfloat(v72))); // 2938
                v69 = v42; // 2940
                v77 = asuint((-0.70710707f * asfloat(v50))); // 2944
                v78 = asuint((0.70710707f * asfloat(v53))); // 294c
                v68 = asuint(mad(0.3986559f, asfloat(v71), asfloat(v68))); // 2954
                v76 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 295c
                v69 = asuint(mad(0.3986559f, asfloat(v72), asfloat(v69))); // 2968
                v74 = asuint(mad(0.9659263f, asfloat(v50), asfloat(v74))); // 2970
                v71 = v43; // 2978
                v75 = asuint(mad(-0.9659263f, asfloat(v53), asfloat(v75))); // 297c
                v72 = v42; // 2984
                v80 = asuint((-0.96592563f * asfloat(v55))); // 2988
                v81 = asuint((-0.96592563f * asfloat(v54))); // 2990
                v71 = asuint(mad(0.49410588f, asfloat(v74), asfloat(v71))); // 2998
                v79 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v69)), 0.0f).x); // 29a0
                v72 = asuint(mad(0.49410588f, asfloat(v75), asfloat(v72))); // 29ac
                v77 = asuint(mad(0.70710653f, asfloat(v55), asfloat(v77))); // 29b4
                v74 = v43; // 29bc
                v78 = asuint(mad(0.70710653f, asfloat(v54), asfloat(v78))); // 29c0
                v75 = v42; // 29c8
                v83 = asuint((0.258816f * asfloat(v50))); // 29cc
                v84 = asuint((-0.258816f * asfloat(v53))); // 29d4
                v74 = asuint(mad(0.5961513f, asfloat(v77), asfloat(v74))); // 29dc
                v82 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v71), asfloat(v72)), 0.0f).x); // 29e4
                v75 = asuint(mad(0.5961513f, asfloat(v78), asfloat(v75))); // 29f0
                v80 = asuint(mad(0.25881982f, asfloat(v50), asfloat(v80))); // 29f8
                v77 = v43; // 2a00
                v81 = asuint(mad(-0.25881982f, asfloat(v53), asfloat(v81))); // 2a04
                v78 = v42; // 2a0c
                v86 = asuint((-0.70710796f * asfloat(v55))); // 2a10
                v87 = asuint((-0.70710796f * asfloat(v54))); // 2a18
                v77 = asuint(mad(0.7043906f, asfloat(v80), asfloat(v77))); // 2a20
                v85 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v74), asfloat(v75)), 0.0f).x); // 2a28
                v78 = asuint(mad(0.7043906f, asfloat(v81), asfloat(v78))); // 2a34
                v83 = asuint(mad(0.96592665f, asfloat(v55), asfloat(v83))); // 2a3c
                v80 = v43; // 2a44
                v84 = asuint(mad(0.96592665f, asfloat(v54), asfloat(v84))); // 2a48
                v81 = v42; // 2a50
                v89 = asuint((0.96592575f * asfloat(v50))); // 2a54
                v90 = asuint((-0.96592575f * asfloat(v53))); // 2a5c
                v80 = asuint(mad(0.8184876f, asfloat(v83), asfloat(v80))); // 2a64
                v88 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v77), asfloat(v78)), 0.0f).x); // 2a6c
                v81 = asuint(mad(0.8184876f, asfloat(v84), asfloat(v81))); // 2a78
                v86 = asuint(mad(-0.70710564f, asfloat(v50), asfloat(v86))); // 2a80
                v83 = v43; // 2a88
                v87 = asuint(mad(0.70710564f, asfloat(v53), asfloat(v87))); // 2a8c
                v84 = v42; // 2a94
                v91 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v80), asfloat(v81)), 0.0f).x); // 2a98
                v89 = asuint(mad(0.25881922f, asfloat(v55), asfloat(v89))); // 2aa4
                v83 = asuint(mad(0.9381556f, asfloat(v86), asfloat(v83))); // 2aac
                v86 = v43; // 2ab4
                v84 = asuint(mad(0.9381556f, asfloat(v87), asfloat(v84))); // 2ab8
                v90 = asuint(mad(0.25881922f, asfloat(v54), asfloat(v90))); // 2ac0
                v87 = v42; // 2ac8
                v86 = asuint(mad(1.0631465f, asfloat(v89), asfloat(v86))); // 2ad4
                v92 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v83), asfloat(v84)), 0.0f).x); // 2adc
                v87 = asuint(mad(1.0631465f, asfloat(v90), asfloat(v87))); // 2ae8
                v89 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v86), asfloat(v87)), 0.0f).x); // 2af0
                v56 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 2b00
                v57 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 2b0c
                v58 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 2b18
                v59 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 2b24
                v60 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 2b30
                v61 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v69)), 0.0f).x); // 2b3c
                v62 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v71), asfloat(v72)), 0.0f).x); // 2b48
                v63 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v74), asfloat(v75)), 0.0f).x); // 2b54
                v65 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v77), asfloat(v78)), 0.0f).x); // 2b60
                v66 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v80), asfloat(v81)), 0.0f).x); // 2b6c
                v68 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v83), asfloat(v84)), 0.0f).x); // 2b78
                v69 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v86), asfloat(v87)), 0.0f).x); // 2b84
                v71 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f).x); // 2b90
                v72 = asuint((asfloat(v45) + asfloat(v45))); // 2b9c
                v74 = asuint((asfloat(v47) * 0.5f + 0.5f)); // 2ba0
                v72 = asuint((asfloat(v74) * asfloat(v72))); // 2ba8
                v72 = asuint((asfloat(v48) * asfloat(v72))); // 2bac
                v74 = asuint(mad(0.044194173f, (-asfloat(v72)), asfloat(v44))); // 2bb0
                v75 = asuint(mad(0.095090725f, (-asfloat(v72)), asfloat(v44))); // 2bbc
                v77 = asuint(mad(0.157518f, (-asfloat(v72)), asfloat(v44))); // 2bc8
                v80 = asuint(mad(0.22963966f, (-asfloat(v72)), asfloat(v44))); // 2bd4
                v84 = asuint(mad(0.31029314f, (-asfloat(v72)), asfloat(v44))); // 2be0
                v87 = asuint(mad(0.3986559f, (-asfloat(v72)), asfloat(v44))); // 2bec
                v93 = asuint(mad(0.49410588f, (-asfloat(v72)), asfloat(v44))); // 2bf8
                m44 = (asfloat(v74) > asfloat(v64)); // 2c08
                v78 = m44 ? 0x3f74afb1u : 0x0u; // 2c10
                m42 = (asfloat(v75) > asfloat(v67)); // 2c20
                v83 = asuint((0.0f + asfloat(v78))); // 2c28
                v64 = asuint(mad(asfloat(v64), asfloat(v78), 0.0f)); // 2c2c
                v81 = m42 ? 0x3f67a822u : 0x0u; // 2c34
                m40 = (asfloat(v77) > asfloat(v70)); // 2c44
                v83 = asuint((asfloat(v83) + asfloat(v81))); // 2c4c
                v64 = asuint(mad(asfloat(v67), asfloat(v81), asfloat(v64))); // 2c50
                v86 = m40 ? 0x3f57ace6u : 0x0u; // 2c54
                m38 = (asfloat(v80) > asfloat(v73)); // 2c64
                v83 = asuint((asfloat(v83) + asfloat(v86))); // 2c6c
                v64 = asuint(mad(asfloat(v70), asfloat(v86), asfloat(v64))); // 2c70
                v70 = asuint(mad(0.8184876f, (-asfloat(v72)), asfloat(v44))); // 2c74
                v90 = m38 ? 0x3f453656u : 0x0u; // 2c80
                m32 = (asfloat(v84) > asfloat(v76)); // 2c90
                v78 = asuint((asfloat(v83) + asfloat(v90))); // 2c98
                v83 = asuint(mad(0.5961513f, (-asfloat(v72)), asfloat(v44))); // 2c9c
                v64 = asuint(mad(asfloat(v73), asfloat(v90), asfloat(v64))); // 2ca8
                v73 = asuint(mad(0.9381556f, (-asfloat(v72)), asfloat(v44))); // 2cac
                v94 = m32 ? 0x3f3090a1u : 0x0u; // 2cb8
                m22 = (asfloat(v87) > asfloat(v79)); // 2cc8
                v67 = asuint((asfloat(v78) + asfloat(v94))); // 2cd0
                v78 = asuint(mad(0.7043906f, (-asfloat(v72)), asfloat(v44))); // 2cd4
                v64 = asuint(mad(asfloat(v76), asfloat(v94), asfloat(v64))); // 2ce0
                v72 = asuint(mad(1.0631465f, (-asfloat(v72)), asfloat(v44))); // 2ce4
                v95 = m22 ? 0x3f19f1b0u : 0x0u; // 2cf0
                m24 = (asfloat(v93) > asfloat(v82)); // 2d00
                v67 = asuint((asfloat(v67) + asfloat(v95))); // 2d08
                v64 = asuint(mad(asfloat(v79), asfloat(v95), asfloat(v64))); // 2d0c
                v81 = m24 ? 0x3f018247u : 0x0u; // 2d10
                m26 = (asfloat(v83) > asfloat(v85)); // 2d20
                v67 = asuint((asfloat(v67) + asfloat(v81))); // 2d28
                v64 = asuint(mad(asfloat(v82), asfloat(v81), asfloat(v64))); // 2d2c
                v82 = asuint((0.0009765625f * asfloat(v7))); // 2d30
                v86 = m26 ? 0x3ecec542u : 0x0u; // 2d38
                v82 = m8 ? 0x3a800000u : v82; // 2d44
                m28 = (asfloat(v78) > asfloat(v88)); // 2d54
                v67 = asuint((asfloat(v67) + asfloat(v86))); // 2d5c
                v64 = asuint(mad(asfloat(v85), asfloat(v86), asfloat(v64))); // 2d60
                v85 = asuint((1.0f / asfloat(v48))); // 2d64
                v90 = m28 ? 0x3e975a1eu : 0x0u; // 2d68
                m30 = (asfloat(v70) > asfloat(v91)); // 2d78
                v67 = asuint((asfloat(v67) + asfloat(v90))); // 2d80
                v76 = m30 ? 0x3e39de64u : 0x0u; // 2d84
                v64 = asuint(mad(asfloat(v88), asfloat(v90), asfloat(v64))); // 2d90
                m34 = (asfloat(v73) > asfloat(v92)); // 2d98
                v67 = asuint((asfloat(v67) + asfloat(v76))); // 2da0
                v64 = asuint(mad(asfloat(v91), asfloat(v76), asfloat(v64))); // 2da4
                v79 = m34 ? 0x3d7d5090u : 0x0u; // 2da8
                m36 = (asfloat(v72) > asfloat(v89)); // 2db8
                v67 = asuint((asfloat(v67) + asfloat(v79))); // 2dc0
                v64 = asuint(mad(asfloat(v92), asfloat(v79), asfloat(v64))); // 2dc4
                v81 = m36 ? 0xbd8152f0u : 0x0u; // 2dc8
                v67 = asuint((asfloat(v67) + asfloat(v81))); // 2dd4
                m20 = (asfloat(v74) > asfloat(v56)); // 2ddc
                m18 = (asfloat(v75) > asfloat(v57)); // 2de8
                v64 = asuint(mad(asfloat(v89), asfloat(v81), asfloat(v64))); // 2df0
                m16 = (asfloat(v77) > asfloat(v58)); // 2df8
                v76 = asuint(max(0.00001f, asfloat(v67))); // 2e00
                v75 = m20 ? 0x3f74afb1u : 0x0u; // 2e08
                m46 = (asfloat(v93) > asfloat(v62)); // 2e18
                m14 = (asfloat(v80) > asfloat(v59)); // 2e20
                m12 = (asfloat(v84) > asfloat(v60)); // 2e28
                v74 = asuint((1.0f / asfloat(v76))); // 2e30
                v77 = asuint((asfloat(v75) * asfloat(v56))); // 2e34
                v76 = m18 ? 0x3f67a822u : 0x0u; // 2e38
                v56 = m16 ? 0x3f57ace6u : 0x0u; // 2e44
                vcc = (asfloat(v87) > asfloat(v61)); // 2e50
                v77 = asuint(mad(asfloat(v76), asfloat(v57), asfloat(v77))); // 2e54
                v57 = m46 ? 0x3f018247u : 0x0u; // 2e58
                m46 = (0.0f != asfloat(v67)); // 2e64
                v64 = asuint(mad((-asfloat(v64)), asfloat(v74), asfloat(v44))); // 2e6c
                v74 = asuint((asfloat(v76) + asfloat(v75))); // 2e74
                v75 = m14 ? 0x3f453656u : 0x0u; // 2e78
                v77 = asuint(mad(asfloat(v56), asfloat(v58), asfloat(v77))); // 2e84
                v64 = asuint((asfloat(v49) * asfloat(v64))); // 2e88
                v74 = asuint((asfloat(v74) + asfloat(v56))); // 2e8c
                v77 = asuint(mad(asfloat(v75), asfloat(v59), asfloat(v77))); // 2e90
                v56 = m46 ? v64 : 0x0u; // 2e94
                v64 = m12 ? 0x3f3090a1u : 0x0u; // 2e9c
                v67 = asuint((asfloat(v74) + asfloat(v75))); // 2ea8
                m46 = (asfloat(v83) > asfloat(v63)); // 2eb0
                v74 = vcc ? 0x3f19f1b0u : 0x0u; // 2eb8
                v56 = asuint(saturate((asfloat(v56) * asfloat(v85)))); // 2ec4
                v77 = asuint(mad(asfloat(v64), asfloat(v60), asfloat(v77))); // 2ecc
                v67 = asuint((asfloat(v67) + asfloat(v64))); // 2ed0
                v58 = m46 ? 0x3ecec542u : 0x0u; // 2ed4
                m46 = (asfloat(v78) > asfloat(v65)); // 2ee4
                v56 = asuint(max(0.03125f, asfloat(v56))); // 2eec
                v77 = asuint(mad(asfloat(v74), asfloat(v61), asfloat(v77))); // 2ef4
                v64 = asuint((asfloat(v67) + asfloat(v74))); // 2ef8
                v59 = m46 ? 0x3e975a1eu : 0x0u; // 2efc
                v67 = asuint((asfloat(v56) * asfloat(v56))); // 2f08
                m46 = (asfloat(v70) > asfloat(v66)); // 2f10
                v77 = asuint(mad(asfloat(v57), asfloat(v62), asfloat(v77))); // 2f18
                v64 = asuint((asfloat(v64) + asfloat(v57))); // 2f1c
                v70 = asuint(min(0.0019531249f, asfloat(v67))); // 2f20
                v62 = asuint(min(0.009042246f, asfloat(v67))); // 2f28
                v77 = asuint(mad(asfloat(v58), asfloat(v63), asfloat(v77))); // 2f30
                v64 = asuint((asfloat(v64) + asfloat(v58))); // 2f34
                v58 = asuint(min(0.02481192f, asfloat(v67))); // 2f38
                v70 = asuint(saturate((-0.0009765625f + asfloat(v70)))); // 2f40
                v62 = asuint(saturate((-0.0019531249f + asfloat(v62)))); // 2f4c
                v60 = m46 ? 0x3e39de64u : 0x0u; // 2f58
                v77 = asuint(mad(asfloat(v59), asfloat(v65), asfloat(v77))); // 2f64
                v58 = asuint(saturate((-0.009042246f + asfloat(v58)))); // 2f68
                v63 = m44 ? 0x0u : v70; // 2f74
                v70 = asuint(min(0.052734375f, asfloat(v67))); // 2f7c
                v62 = m42 ? 0x0u : v62; // 2f84
                v64 = asuint((asfloat(v64) + asfloat(v59))); // 2f8c
                v59 = asuint(min(0.096281834f, asfloat(v67))); // 2f90
                v63 = asuint((asfloat(v82) + asfloat(v63))); // 2f98
                v65 = asuint(saturate((-0.02481192f + asfloat(v70)))); // 2f9c
                v58 = m40 ? 0x0u : v58; // 2fa8
                m46 = (asfloat(v73) > asfloat(v68)); // 2fb4
                v59 = asuint(saturate((-0.052734375f + asfloat(v59)))); // 2fbc
                v62 = asuint((asfloat(v63) + asfloat(v62))); // 2fc8
                v63 = asuint((asfloat(v64) + asfloat(v60))); // 2fcc
                v64 = asuint(min(0.15892652f, asfloat(v67))); // 2fd0
                v65 = m38 ? 0x0u : v65; // 2fd8
                v77 = asuint(mad(asfloat(v60), asfloat(v66), asfloat(v77))); // 2fe0
                v58 = asuint((asfloat(v62) + asfloat(v58))); // 2fe4
                v60 = asuint(min(0.24414061f, asfloat(v67))); // 2fe8
                v62 = asuint(saturate((-0.096281834f + asfloat(v64)))); // 2ff0
                v59 = m32 ? 0x0u : v59; // 2ffc
                v61 = m46 ? 0x3d7d5090u : 0x0u; // 3004
                v58 = asuint((asfloat(v58) + asfloat(v65))); // 3010
                v60 = asuint(saturate((-0.15892652f + asfloat(v60)))); // 3014
                m46 = (asfloat(v72) > asfloat(v69)); // 3024
                v64 = asuint(min(0.35539636f, asfloat(v67))); // 302c
                v62 = m22 ? 0x0u : v62; // 3034
                v58 = asuint((asfloat(v58) + asfloat(v59))); // 303c
                v59 = asuint(min(0.4961661f, asfloat(v67))); // 3040
                v57 = m46 ? 0xbd8152f0u : 0x0u; // 3048
                v77 = asuint(mad(asfloat(v61), asfloat(v68), asfloat(v77))); // 3054
                v63 = asuint((asfloat(v63) + asfloat(v61))); // 3058
                v61 = asuint(saturate((-0.24414061f + asfloat(v64)))); // 305c
                v58 = asuint((asfloat(v58) + asfloat(v62))); // 3068
                v60 = m24 ? 0x0u : v60; // 306c
                v59 = asuint(saturate((-0.35539636f + asfloat(v59)))); // 3074
                v62 = asuint((asfloat(v63) + asfloat(v57))); // 3080
                v63 = asuint(min(0.66992193f, asfloat(v67))); // 3084
                v61 = m26 ? 0x0u : v61; // 308c
                v58 = asuint((asfloat(v58) + asfloat(v60))); // 3094
                v64 = asuint(min(0.8801359f, asfloat(v67))); // 3098
                v60 = asuint(max(0.00001f, asfloat(v62))); // 30a0
                v63 = asuint(saturate((-0.4961661f + asfloat(v63)))); // 30a8
                v59 = m28 ? 0x0u : v59; // 30b4
                v58 = asuint((asfloat(v58) + asfloat(v61))); // 30bc
                v61 = asuint(min(1.1302804f, asfloat(v67))); // 30c0
                v60 = asuint((1.0f / asfloat(v60))); // 30c8
                v64 = asuint(saturate((-0.66992193f + asfloat(v64)))); // 30cc
                v63 = m30 ? 0x0u : v63; // 30d8
                v58 = asuint((asfloat(v58) + asfloat(v59))); // 30e0
                v77 = asuint(mad(asfloat(v57), asfloat(v69), asfloat(v77))); // 30e4
                v57 = asuint(saturate((-0.8801359f + asfloat(v61)))); // 30e8
                v59 = m34 ? 0x0u : v64; // 30f4
                v61 = asuint((1.0f / asfloat(v67))); // 30fc
                v58 = asuint((asfloat(v58) + asfloat(v63))); // 3100
                m22 = lg(0.0f, asfloat(v62)); // 3104
                v60 = asuint(mad(asfloat(v77), (-asfloat(v60)), asfloat(v44))); // 310c
                v57 = m36 ? 0x0u : v57; // 3114
                v59 = asuint((asfloat(v58) + asfloat(v59))); // 311c
                v58 = 0x3f800000u; // 3120
                v63 = asuint((asfloat(v60) * asfloat(v49))); // 3124
                v57 = asuint((asfloat(v59) + asfloat(v57))); // 3128
                v60 = v58; // 312c
                v59 = m22 ? v63 : 0x0u; // 3130
                m22 = true; // 3138
                v57 = asuint((asfloat(v57) * asfloat(v61))); // 313c
                v61 = v58; // 3140
                if (asfloat(v44) > asfloat(v71))
                {
                    v58 = asuint((0.25f * asfloat(v51))); // 3158
                    v61 = asuint((asfloat(v51) + asfloat(v51))); // 3160
                    v60 = asuint((0.5f * asfloat(v52))); // 3164
                    v51 = asuint((0.5f * asfloat(v51))); // 3168
                    s35 = 0x0u; // 316c
                    v58 = asuint(mad(asfloat(s55), asfloat(v58), asfloat(v42))); // 3170
                    v63 = asuint(mad(asfloat(s54), asfloat(v61), asfloat(v43))); // 3178
                    v64 = asuint(mad(asfloat(s55), asfloat(v60), asfloat(v42))); // 3180
                    v60 = asuint(mad(asfloat(s54), (-asfloat(v52)), asfloat(v43))); // 3188
                    v52 = asuint((-0.125f * asfloat(v52))); // 3190
                    s34 = 0x14500000u; // 3198
                    s33 = 0xc00000u; // 31a0
                    s32 = 0x92u; // 31a8
                    v51 = asuint(mad(asfloat(s54), asfloat(v51), asfloat(v43))); // 31ac
                    v52 = asuint(mad(asfloat(s55), asfloat(v52), asfloat(v42))); // 31b4
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v60), asfloat(v58)), asfloat(v44)); v60 = asuint(t.x); v61 = asuint(t.y); v62 = asuint(t.z); } // 31c0
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v63), asfloat(v64)), asfloat(v44)); v63 = asuint(t.x); v64 = asuint(t.y); v65 = asuint(t.z); } // 31cc
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v51), asfloat(v52)), asfloat(v44)); v66 = asuint(t.x); v67 = asuint(t.y); v68 = asuint(t.z); } // 31d8
                    v51 = asuint((asfloat(v60) + asfloat(v63))); // 31e8
                    v52 = asuint((asfloat(v61) + asfloat(v64))); // 31ec
                    v58 = asuint((asfloat(v62) + asfloat(v65))); // 31f0
                    v51 = asuint((asfloat(v51) + asfloat(v66))); // 31f8
                    v52 = asuint((asfloat(v52) + asfloat(v67))); // 31fc
                    v58 = asuint((asfloat(v58) + asfloat(v68))); // 3200
                    v51 = asuint(mad(0.33333334f, asfloat(v51), -1.0f)); // 3204
                    v52 = asuint(mad(0.33333334f, asfloat(v52), -1.0f)); // 3210
                    v58 = asuint(mad(0.33333334f, asfloat(v58), -1.0f)); // 321c
                    v61 = asuint(mad(asfloat(v51), asfloat(v7), 1.0f)); // 3228
                    v60 = asuint(mad(asfloat(v52), asfloat(v7), 1.0f)); // 3230
                    v58 = asuint(mad(asfloat(v58), asfloat(v7), 1.0f)); // 3238
                }
                v51 = asuint((0.8660254f * asfloat(v55))); // 324c
                v52 = asuint((0.8660254f * asfloat(v54))); // 3254
                v64 = v53; // 325c
                v62 = v42; // 3260
                v63 = v43; // 3264
                v51 = asuint(mad(-0.50000006f, asfloat(v50), (-asfloat(v51)))); // 3268
                v52 = asuint(mad(0.50000006f, asfloat(v53), (-asfloat(v52)))); // 3274
                v66 = asuint((0.50000024f * asfloat(v53))); // 3280
                v64 = asuint(mad(-3.3776624e-7f, asfloat(v54), asfloat(v64))); // 3288
                v65 = v42; // 3290
                v67 = asuint((0.50000024f * asfloat(v50))); // 3294
                v63 = asuint(mad(0.125f, asfloat(v51), asfloat(v63))); // 329c
                v62 = asuint(mad(0.125f, asfloat(v52), asfloat(v62))); // 32a4
                v68 = v43; // 32ac
                v69 = asuint(mad(-3.3776624e-7f, asfloat(v55), (-asfloat(v50)))); // 32b0
                s35 = 0x0u; // 32bc
                s34 = 0x14000000u; // 32c0
                s33 = 0xc00000u; // 32c4
                s32 = 0x92u; // 32cc
                v70 = asuint((0.5000007f * asfloat(v50))); // 32d0
                v68 = asuint(mad(0.26895714f, asfloat(v69), asfloat(v68))); // 32d8
                v51 = asuint(mad(0.86602527f, asfloat(v55), (-asfloat(v67)))); // 32e0
                v52 = v43; // 32ec
                v67 = asuint((0.5000007f * asfloat(v53))); // 32f0
                v65 = asuint(mad(0.26895714f, asfloat(v64), asfloat(v65))); // 32f8
                v66 = asuint(mad(0.86602527f, asfloat(v54), asfloat(v66))); // 3300
                v69 = v42; // 3308
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v62)), 0.0f); v62 = asuint(t.x); v63 = asuint(t.y); v64 = asuint(t.z); } // 3310
                v74 = v50; // 331c
                v52 = asuint(mad(0.44552818f, asfloat(v51), asfloat(v52))); // 3320
                v70 = asuint(mad(0.86602503f, asfloat(v55), asfloat(v70))); // 3328
                v72 = v43; // 3330
                v71 = asuint(mad(0.86602503f, asfloat(v54), (-asfloat(v67)))); // 3334
                v73 = v42; // 3340
                v69 = asuint(mad(0.44552818f, asfloat(v66), asfloat(v69))); // 3344
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v65)), 0.0f); v65 = asuint(t.x); v66 = asuint(t.y); v67 = asuint(t.z); } // 334c
                v74 = asuint(mad(5.9624405e-8f, asfloat(v55), asfloat(v74))); // 3358
                v75 = v43; // 3360
                v51 = asuint((0.866025f * asfloat(v54))); // 3364
                v54 = asuint(mad(5.9624405e-8f, asfloat(v54), (-asfloat(v53)))); // 336c
                v76 = v42; // 3378
                v73 = asuint(mad(0.649519f, asfloat(v71), asfloat(v73))); // 337c
                v72 = asuint(mad(0.649519f, asfloat(v70), asfloat(v72))); // 3384
                v55 = asuint((0.866025f * asfloat(v55))); // 338c
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v69)), 0.0f); v68 = asuint(t.x); v69 = asuint(t.y); v70 = asuint(t.z); } // 3394
                v76 = asuint(mad(0.87764156f, asfloat(v54), asfloat(v76))); // 33a0
                v75 = asuint(mad(0.87764156f, asfloat(v74), asfloat(v75))); // 33a8
                v53 = asuint(mad(-0.5000008f, asfloat(v53), (-asfloat(v51)))); // 33b0
                v77 = v42; // 33bc
                v54 = asuint(mad(0.5000008f, asfloat(v50), (-asfloat(v55)))); // 33c0
                v71 = v43; // 33cc
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v72), asfloat(v73)), 0.0f); v50 = asuint(t.x); v51 = asuint(t.y); v52 = asuint(t.z); } // 33d0
                v74 = asuint((1.0f / asfloat(v48))); // 33dc
                v77 = asuint(mad(1.1275692f, asfloat(v53), asfloat(v77))); // 33e0
                v7 = asuint((asfloat(v7) * asfloat(v57))); // 33e8
                v71 = asuint(mad(1.1275692f, asfloat(v54), asfloat(v71))); // 33ec
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v75), asfloat(v76)), 0.0f); v53 = asuint(t.x); v54 = asuint(t.y); v55 = asuint(t.z); } // 33f4
                v56 = asuint(saturate((3.0f * asfloat(v56)))); // 3400
                v7 = m8 ? v7 : v57; // 340c
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v71), asfloat(v77)), 0.0f); v71 = asuint(t.x); v72 = asuint(t.y); v73 = asuint(t.z); } // 3414
                v57 = 0x40400000u; // 3420
                v59 = asuint(saturate(mul_leg(asfloat(v59), asfloat(v74)))); // 3428
                v57 = asuint(mad(-2.0f, asfloat(v7), asfloat(v57))); // 3430
                v59 = asuint(max(0.03125f, asfloat(v59))); // 3434
                v59 = asuint((asfloat(v59) * asfloat(v59))); // 343c
                v74 = asuint(min(0.015625f, asfloat(v59))); // 3440
                v75 = asuint(min(0.07233794f, asfloat(v59))); // 3448
                v76 = asuint(min(0.19849536f, asfloat(v59))); // 3450
                v77 = asuint(min(0.42187497f, asfloat(v59))); // 3458
                v74 = asuint(saturate((-0.0009765625f + asfloat(v74)))); // 3460
                v75 = asuint(saturate((-0.015625f + asfloat(v75)))); // 346c
                v76 = asuint(saturate((-0.07233794f + asfloat(v76)))); // 3478
                v77 = asuint(saturate((-0.19849536f + asfloat(v77)))); // 3484
                v64 = asuint((asfloat(v74) * asfloat(v64))); // 3494
                v63 = asuint((asfloat(v74) * asfloat(v63))); // 3498
                v62 = asuint((asfloat(v74) * asfloat(v62))); // 349c
                v64 = m20 ? v64 : v74; // 34a0
                v63 = m20 ? v63 : v74; // 34a8
                v62 = m20 ? v62 : v74; // 34b0
                v65 = asuint((asfloat(v75) * asfloat(v65))); // 34bc
                v66 = asuint((asfloat(v75) * asfloat(v66))); // 34c0
                v67 = asuint((asfloat(v75) * asfloat(v67))); // 34c4
                v64 = asuint(mad(0.0009765625f, asfloat(v58), asfloat(v64))); // 34c8
                v74 = asuint(min(0.77025473f, asfloat(v59))); // 34d0
                v63 = asuint(mad(0.0009765625f, asfloat(v60), asfloat(v63))); // 34d8
                v66 = m18 ? v66 : v75; // 34e0
                v67 = m18 ? v67 : v75; // 34e8
                v65 = m18 ? v65 : v75; // 34f0
                v62 = asuint(mad(0.0009765625f, asfloat(v61), asfloat(v62))); // 34f8
                v68 = asuint((asfloat(v76) * asfloat(v68))); // 3504
                v70 = asuint((asfloat(v76) * asfloat(v70))); // 3508
                v69 = asuint((asfloat(v76) * asfloat(v69))); // 350c
                v60 = asuint(saturate((-0.42187497f + asfloat(v74)))); // 3510
                v58 = asuint(min(1.2714123f, asfloat(v59))); // 351c
                v61 = m16 ? v68 : v76; // 3524
                v50 = asuint((asfloat(v77) * asfloat(v50))); // 3530
                v51 = asuint((asfloat(v77) * asfloat(v51))); // 3534
                v52 = asuint((asfloat(v77) * asfloat(v52))); // 3538
                v68 = m16 ? v69 : v76; // 353c
                v63 = asuint((asfloat(v63) + asfloat(v66))); // 3544
                v62 = asuint((asfloat(v62) + asfloat(v65))); // 3548
                v69 = m16 ? v70 : v76; // 354c
                v64 = asuint((asfloat(v64) + asfloat(v67))); // 3554
                v58 = asuint(saturate((-0.77025473f + asfloat(v58)))); // 3558
                v55 = asuint((asfloat(v60) * asfloat(v55))); // 3568
                v54 = asuint((asfloat(v60) * asfloat(v54))); // 356c
                v53 = asuint((asfloat(v60) * asfloat(v53))); // 3570
                v61 = asuint((asfloat(v62) + asfloat(v61))); // 3574
                v52 = m14 ? v52 : v77; // 3578
                v64 = asuint((asfloat(v64) + asfloat(v69))); // 3580
                v51 = m14 ? v51 : v77; // 3584
                v63 = asuint((asfloat(v63) + asfloat(v68))); // 358c
                v50 = m14 ? v50 : v77; // 3590
                v62 = asuint((asfloat(v58) * asfloat(v71))); // 359c
                v65 = asuint((asfloat(v58) * asfloat(v72))); // 35a0
                v66 = asuint((asfloat(v58) * asfloat(v73))); // 35a4
                v53 = m12 ? v53 : v60; // 35a8
                v54 = m12 ? v54 : v60; // 35b0
                v51 = asuint((asfloat(v63) + asfloat(v51))); // 35b8
                v55 = m12 ? v55 : v60; // 35bc
                v60 = asuint((asfloat(v61) + asfloat(v50))); // 35c4
                v52 = asuint((asfloat(v64) + asfloat(v52))); // 35c8
                v50 = asuint((asfloat(v7) * asfloat(v7))); // 35cc
                v7 = asuint((1.0f / asfloat(v59))); // 35d0
                v51 = asuint((asfloat(v51) + asfloat(v54))); // 35d4
                v61 = vcc ? v65 : v58; // 35d8
                v59 = vcc ? v66 : v58; // 35dc
                v52 = asuint((asfloat(v52) + asfloat(v55))); // 35e0
                v58 = vcc ? v62 : v58; // 35e4
                v53 = asuint((asfloat(v60) + asfloat(v53))); // 35e8
                v54 = asuint((asfloat(v47) * asfloat(v56))); // 35ec
                v55 = asuint(mad(asfloat(v50), asfloat(v57), (-asfloat(v50)))); // 35f0
                v51 = asuint((asfloat(v51) + asfloat(v61))); // 35f8
                v52 = asuint((asfloat(v52) + asfloat(v59))); // 35fc
                v56 = asuint((asfloat(v53) + asfloat(v58))); // 3600
                v50 = asuint(mad(asfloat(v55), asfloat(v54), asfloat(v50))); // 3604
                v54 = asuint(mul_leg(asfloat(v51), asfloat(v7))); // 3608
                v53 = asuint(mul_leg(asfloat(v52), asfloat(v7))); // 360c
                v55 = asuint(mul_leg(asfloat(v56), asfloat(v7))); // 3610
            }
            v7 = 0x1u; // 3618
        }
        else
        {
            vcc = (2.0f > asfloat(v48)); // 1d5c
            m12 = (m10 || vcc); // 1d60
            vcc = m52; // 1d64
            v53 = m12 ? 0x1u : 0x0u; // 1d68
            if (vcc)
            {
                v7 = 0xffffffffu; // 1d74
                m12 = !m12; // 1d78
                m24 = true; // 1d7c
                if (m12)
                {
                    s20 = 0x92u; // 1d8c
                    s21 = 0xc00000u; // 1d90
                    s22 = 0x14000000u; // 1d98
                    s23 = 0x0u; // 1d9c
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f); v53 = asuint(t.x); v54 = asuint(t.y); } // 1da4
                    v7 = asuint((asfloat(v44) - asfloat(v53))); // 1db4
                    v50 = asuint((0.5f * asfloat(v46) + asfloat(v54))); // 1db8
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 1dc0
                    vcc = (asfloat(v44) > asfloat(v50)); // 1dc4
                    m12 = !(2.0f < asfloat(v7)); // 1dc8
                    m12 = (m12 || vcc); // 1dd0
                    v7 = m12 ? 0xffffffffu : 0x0u; // 1dd4
                }
                vcc = (0xffffffffu == v7); // 1de0
                v53 = vcc ? 0x1u : 0x0u; // 1de4
            }
            v7 = asuint((asfloat(s54) + asfloat(s54))); // 1df4
            v50 = asuint((asfloat(v97) + asfloat(v97))); // 1dfc
            v54 = asuint((0.0f + asfloat(v44))); // 1e00
            v55 = v43; // 1e04
            s20 = 0x3092u; // 1e08
            v57 = asuint((asfloat(v52) * asfloat(v7))); // 1e0c
            v58 = asuint((asfloat(v51) * asfloat(v50))); // 1e10
            v56 = asuint((asfloat(v51) * asfloat(v7))); // 1e14
            v59 = asuint((asfloat(v52) * asfloat(v50))); // 1e18
            v7 = asuint((asfloat(v51) * asfloat(v7) + asfloat(v43))); // 1e1c
            v50 = asuint((asfloat(v52) * asfloat(v50) + asfloat(v42))); // 1e24
            v57 = asuint(mad((-asfloat(v57)), 0.5f, asfloat(v43))); // 1e2c
            v58 = asuint(mad(0.5f, asfloat(v58), asfloat(v42))); // 1e34
            s21 = 0xc00000u; // 1e3c
            s22 = 0x18500000u; // 1e44
            s23 = 0x0u; // 1e4c
            v55 = asuint(mad(0.25f, asfloat(v56), asfloat(v55))); // 1e50
            v56 = asuint(mad(0.25f, (-asfloat(v59)), asfloat(v42))); // 1e58
            m36 = true; // 1e64
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v7), asfloat(v50)), asfloat(v54))); // 1e6c
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v57), asfloat(v58)), asfloat(v54))); // 1e78
            v54 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v55), asfloat(v56)), asfloat(v54))); // 1e84
            v7 = asuint((asfloat(v7) + asfloat(v50))); // 1e94
            v7 = asuint((asfloat(v7) + asfloat(v54))); // 1e9c
            v50 = asuint((0.33333334f * asfloat(v7))); // 1ea0
            v7 = 0x0u; // 1ea8
            if (0x0u == v53)
            {
                vcc = !(0.0001f > asfloat(v50)); // 1eb4
                v53 = 0x0u; // 1ebc
                m12 = !m8; // 1ec0
                m12 = (m12 || vcc); // 1ec4
                m38 = true; // 1ec8
                if (m12)
                {
                    v7 = asuint((asfloat(v51) * asfloat(v48))); // 1ed0
                    v51 = asuint((asfloat(v52) * asfloat(v48))); // 1ed4
                    v52 = v43; // 1ee0
                    v53 = v42; // 1ee4
                    v54 = asuint((asfloat(s54) * asfloat(v7))); // 1ee8
                    v55 = asuint((asfloat(v97) * asfloat(v51))); // 1eec
                    v7 = asuint((asfloat(v97) * asfloat(v7))); // 1ef0
                    v51 = asuint((asfloat(s54) * asfloat(v51))); // 1ef4
                    s20 = 0x92u; // 1ef8
                    v56 = asuint((-0.9659258f * asfloat(v54))); // 1efc
                    v57 = asuint((0.9659258f * asfloat(v55))); // 1f04
                    v59 = asuint((-0.70710665f * asfloat(v7))); // 1f0c
                    v58 = asuint((-0.70710665f * asfloat(v51))); // 1f14
                    v60 = asuint((-0.25881916f * asfloat(v54))); // 1f1c
                    v56 = asuint(mad(0.25881907f, asfloat(v51), asfloat(v56))); // 1f24
                    v57 = asuint(mad(0.25881907f, asfloat(v7), asfloat(v57))); // 1f2c
                    v61 = asuint((0.25881916f * asfloat(v55))); // 1f34
                    v58 = asuint(mad(0.7071069f, asfloat(v54), asfloat(v58))); // 1f3c
                    v59 = asuint(mad(-0.7071069f, asfloat(v55), asfloat(v59))); // 1f44
                    v52 = asuint(mad(0.044194173f, asfloat(v56), asfloat(v52))); // 1f4c
                    v56 = v43; // 1f54
                    v53 = asuint(mad(0.044194173f, asfloat(v57), asfloat(v53))); // 1f58
                    v57 = v42; // 1f60
                    s21 = 0xc00000u; // 1f64
                    s22 = 0x14000000u; // 1f6c
                    s23 = 0x0u; // 1f70
                    v62 = asuint((-0.9659257f * asfloat(v7))); // 1f74
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v53)), 0.0f).x); // 1f80
                    v56 = asuint(mad(0.095090725f, asfloat(v58), asfloat(v56))); // 1f8c
                    v57 = asuint(mad(0.095090725f, asfloat(v59), asfloat(v57))); // 1f94
                    v59 = asuint((-0.9659257f * asfloat(v51))); // 1f9c
                    v60 = asuint(mad(0.9659258f, asfloat(v51), asfloat(v60))); // 1fa4
                    v53 = v43; // 1fac
                    v61 = asuint(mad(0.9659258f, asfloat(v7), asfloat(v61))); // 1fb0
                    v58 = v42; // 1fb8
                    v63 = asuint((-0.70710677f * asfloat(v55))); // 1fbc
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 1fc4
                    v53 = asuint(mad(0.157518f, asfloat(v60), asfloat(v53))); // 1fd0
                    v59 = asuint(mad(-0.25881943f, asfloat(v54), asfloat(v59))); // 1fd8
                    v58 = asuint(mad(0.157518f, asfloat(v61), asfloat(v58))); // 1fe0
                    v57 = v43; // 1fe8
                    v61 = asuint((0.70710677f * asfloat(v54))); // 1fec
                    v62 = asuint(mad(0.25881943f, asfloat(v55), asfloat(v62))); // 1ff4
                    v60 = v42; // 1ffc
                    v64 = asuint((-0.2588195f * asfloat(v7))); // 2000
                    v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v58)), 0.0f).x); // 2008
                    v57 = asuint(mad(0.22963966f, asfloat(v59), asfloat(v57))); // 2014
                    v61 = asuint(mad(0.7071068f, asfloat(v51), asfloat(v61))); // 201c
                    v60 = asuint(mad(0.22963966f, asfloat(v62), asfloat(v60))); // 2024
                    v58 = v43; // 202c
                    v62 = asuint((-0.2588195f * asfloat(v51))); // 2030
                    v63 = asuint(mad(0.7071068f, asfloat(v7), asfloat(v63))); // 2038
                    v59 = v42; // 2040
                    v65 = asuint((-0.25881726f * asfloat(v7))); // 2044
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v60)), 0.0f).x); // 204c
                    v58 = asuint(mad(0.31029314f, asfloat(v61), asfloat(v58))); // 2058
                    v62 = asuint(mad(-0.9659257f, asfloat(v54), asfloat(v62))); // 2060
                    v59 = asuint(mad(0.31029314f, asfloat(v63), asfloat(v59))); // 2068
                    v60 = v43; // 2070
                    v63 = asuint((-0.25881726f * asfloat(v51))); // 2074
                    v64 = asuint(mad(0.9659257f, asfloat(v55), asfloat(v64))); // 207c
                    v61 = v42; // 2084
                    v66 = asuint((0.70710707f * asfloat(v55))); // 2088
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 2090
                    v60 = asuint(mad(0.3986559f, asfloat(v62), asfloat(v60))); // 209c
                    v63 = asuint(mad(0.9659263f, asfloat(v54), asfloat(v63))); // 20a4
                    v61 = asuint(mad(0.3986559f, asfloat(v64), asfloat(v61))); // 20ac
                    v59 = v43; // 20b4
                    v64 = asuint((-0.70710707f * asfloat(v54))); // 20b8
                    v65 = asuint(mad(-0.9659263f, asfloat(v55), asfloat(v65))); // 20c0
                    v62 = v42; // 20c8
                    v67 = asuint((-0.96592563f * asfloat(v7))); // 20cc
                    v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 20d4
                    v59 = asuint(mad(0.49410588f, asfloat(v63), asfloat(v59))); // 20e0
                    v64 = asuint(mad(0.70710653f, asfloat(v51), asfloat(v64))); // 20e8
                    v62 = asuint(mad(0.49410588f, asfloat(v65), asfloat(v62))); // 20f0
                    v61 = v43; // 20f8
                    v65 = asuint((-0.96592563f * asfloat(v51))); // 20fc
                    v66 = asuint(mad(0.70710653f, asfloat(v7), asfloat(v66))); // 2104
                    v63 = v42; // 210c
                    v68 = asuint((-0.258816f * asfloat(v55))); // 2110
                    v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v62)), 0.0f).x); // 2118
                    v61 = asuint(mad(0.5961513f, asfloat(v64), asfloat(v61))); // 2124
                    v65 = asuint(mad(0.25881982f, asfloat(v54), asfloat(v65))); // 212c
                    v63 = asuint(mad(0.5961513f, asfloat(v66), asfloat(v63))); // 2134
                    v62 = v43; // 213c
                    v66 = asuint((0.258816f * asfloat(v54))); // 2140
                    v67 = asuint(mad(-0.25881982f, asfloat(v55), asfloat(v67))); // 2148
                    v64 = v42; // 2150
                    v69 = asuint((-0.70710796f * asfloat(v7))); // 2154
                    v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v63)), 0.0f).x); // 215c
                    v62 = asuint(mad(0.7043906f, asfloat(v65), asfloat(v62))); // 2168
                    v66 = asuint(mad(0.96592665f, asfloat(v51), asfloat(v66))); // 2170
                    v64 = asuint(mad(0.7043906f, asfloat(v67), asfloat(v64))); // 2178
                    v63 = v43; // 2180
                    v67 = asuint((-0.70710796f * asfloat(v51))); // 2184
                    v68 = asuint(mad(0.96592665f, asfloat(v7), asfloat(v68))); // 218c
                    v65 = v42; // 2194
                    v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v64)), 0.0f).x); // 2198
                    v63 = asuint(mad(0.8184876f, asfloat(v66), asfloat(v63))); // 21a4
                    v67 = asuint(mad(-0.70710564f, asfloat(v54), asfloat(v67))); // 21ac
                    v64 = v43; // 21b4
                    v54 = asuint((0.96592575f * asfloat(v54))); // 21b8
                    v65 = asuint(mad(0.8184876f, asfloat(v68), asfloat(v65))); // 21c0
                    v69 = asuint(mad(0.70710564f, asfloat(v55), asfloat(v69))); // 21c8
                    v66 = v42; // 21d0
                    v55 = asuint((-0.96592575f * asfloat(v55))); // 21d4
                    v54 = asuint(mad(0.25881922f, asfloat(v51), asfloat(v54))); // 21dc
                    v63 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v65)), 0.0f).x); // 21e4
                    v64 = asuint(mad(0.9381556f, asfloat(v67), asfloat(v64))); // 21f0
                    v66 = asuint(mad(0.9381556f, asfloat(v69), asfloat(v66))); // 21f8
                    v55 = asuint(mad(0.25881922f, asfloat(v7), asfloat(v55))); // 2200
                    v7 = v43; // 2208
                    v51 = v42; // 220c
                    v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v66)), 0.0f).x); // 2210
                    v7 = asuint(mad(1.0631465f, asfloat(v54), asfloat(v7))); // 221c
                    v51 = asuint(mad(1.0631465f, asfloat(v55), asfloat(v51))); // 2224
                    v54 = asuint((asfloat(v47) * 0.5f + 0.5f)); // 222c
                    v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v7), asfloat(v51)), 0.0f).x); // 2234
                    v51 = asuint((asfloat(v45) + asfloat(v45))); // 2240
                    v51 = asuint((asfloat(v54) * asfloat(v51))); // 2244
                    v51 = asuint((asfloat(v48) * asfloat(v51))); // 2248
                    v54 = asuint(mad(0.044194173f, (-asfloat(v51)), asfloat(v44))); // 224c
                    v55 = asuint(mad(0.095090725f, (-asfloat(v51)), asfloat(v44))); // 2258
                    v65 = asuint(mad(0.22963966f, (-asfloat(v51)), asfloat(v44))); // 2264
                    v67 = asuint(mad(0.31029314f, (-asfloat(v51)), asfloat(v44))); // 2270
                    v68 = asuint(mad(0.3986559f, (-asfloat(v51)), asfloat(v44))); // 227c
                    v69 = asuint(mad(0.49410588f, (-asfloat(v51)), asfloat(v44))); // 2288
                    m22 = (asfloat(v54) > asfloat(v52)); // 2298
                    v54 = asuint(mad(0.157518f, (-asfloat(v51)), asfloat(v44))); // 22a0
                    m18 = (asfloat(v55) > asfloat(v56)); // 22b0
                    v55 = m22 ? 0x3f74afb1u : 0x0u; // 22b8
                    v66 = asuint((0.0f + asfloat(v55))); // 22c4
                    v52 = asuint(mad(asfloat(v52), asfloat(v55), 0.0f)); // 22c8
                    vcc = (asfloat(v54) > asfloat(v53)); // 22d4
                    v54 = m18 ? 0x3f67a822u : 0x0u; // 22d8
                    v66 = asuint((asfloat(v66) + asfloat(v54))); // 22e4
                    v52 = asuint(mad(asfloat(v56), asfloat(v54), asfloat(v52))); // 22e8
                    m12 = (asfloat(v65) > asfloat(v57)); // 22f0
                    v65 = vcc ? 0x3f57ace6u : 0x0u; // 22f8
                    v66 = asuint((asfloat(v66) + asfloat(v65))); // 2304
                    v52 = asuint(mad(asfloat(v53), asfloat(v65), asfloat(v52))); // 2308
                    m14 = (asfloat(v67) > asfloat(v58)); // 2310
                    v67 = m12 ? 0x3f453656u : 0x0u; // 2318
                    v55 = asuint((asfloat(v66) + asfloat(v67))); // 2324
                    v66 = asuint(mad(0.5961513f, (-asfloat(v51)), asfloat(v44))); // 2328
                    v52 = asuint(mad(asfloat(v57), asfloat(v67), asfloat(v52))); // 2334
                    m16 = (asfloat(v68) > asfloat(v60)); // 233c
                    v68 = m14 ? 0x3f3090a1u : 0x0u; // 2344
                    v57 = asuint(mad(0.9381556f, (-asfloat(v51)), asfloat(v44))); // 2350
                    v54 = asuint((asfloat(v55) + asfloat(v68))); // 235c
                    v55 = asuint(mad(0.7043906f, (-asfloat(v51)), asfloat(v44))); // 2360
                    v52 = asuint(mad(asfloat(v58), asfloat(v68), asfloat(v52))); // 236c
                    m20 = (asfloat(v69) > asfloat(v59)); // 2374
                    v69 = m16 ? 0x3f19f1b0u : 0x0u; // 237c
                    v56 = m20 ? 0x3f018247u : 0x0u; // 2388
                    v53 = asuint((asfloat(v54) + asfloat(v69))); // 2394
                    v54 = asuint(mad(0.8184876f, (-asfloat(v51)), asfloat(v44))); // 2398
                    v52 = asuint(mad(asfloat(v60), asfloat(v69), asfloat(v52))); // 23a4
                    m24 = (asfloat(v66) > asfloat(v61)); // 23ac
                    v51 = asuint(mad(1.0631465f, (-asfloat(v51)), asfloat(v44))); // 23b4
                    v53 = asuint((asfloat(v53) + asfloat(v56))); // 23c0
                    v52 = asuint(mad(asfloat(v59), asfloat(v56), asfloat(v52))); // 23c4
                    m26 = (asfloat(v55) > asfloat(v62)); // 23cc
                    v55 = m24 ? 0x3ecec542u : 0x0u; // 23d4
                    v53 = asuint((asfloat(v53) + asfloat(v55))); // 23e0
                    v52 = asuint(mad(asfloat(v61), asfloat(v55), asfloat(v52))); // 23e4
                    m28 = (asfloat(v54) > asfloat(v63)); // 23ec
                    v54 = m26 ? 0x3e975a1eu : 0x0u; // 23f4
                    v53 = asuint((asfloat(v53) + asfloat(v54))); // 2400
                    m30 = (asfloat(v57) > asfloat(v64)); // 2408
                    v57 = m28 ? 0x3e39de64u : 0x0u; // 2410
                    v52 = asuint(mad(asfloat(v62), asfloat(v54), asfloat(v52))); // 241c
                    v53 = asuint((asfloat(v53) + asfloat(v57))); // 2420
                    v52 = asuint(mad(asfloat(v63), asfloat(v57), asfloat(v52))); // 2424
                    m32 = (asfloat(v51) > asfloat(v7)); // 242c
                    v51 = m30 ? 0x3d7d5090u : 0x0u; // 2434
                    v56 = m32 ? 0xbd8152f0u : 0x0u; // 2440
                    v53 = asuint((asfloat(v53) + asfloat(v51))); // 244c
                    v52 = asuint(mad(asfloat(v64), asfloat(v51), asfloat(v52))); // 2450
                    v53 = asuint((asfloat(v53) + asfloat(v56))); // 2454
                    v52 = asuint(mad(asfloat(v7), asfloat(v56), asfloat(v52))); // 2458
                    v54 = asuint(max(0.00001f, asfloat(v53))); // 245c
                    m34 = (0.0f != asfloat(v53)); // 2464
                    v53 = asuint((0.0009765625f * asfloat(v50))); // 246c
                    v51 = asuint((1.0f / asfloat(v54))); // 2474
                    v53 = m8 ? 0x3a800000u : v53; // 2478
                    v7 = asuint(mad((-asfloat(v51)), asfloat(v52), asfloat(v44))); // 2484
                    v51 = asuint((1.0f / asfloat(v48))); // 248c
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 2490
                    v7 = m34 ? v7 : 0x0u; // 2494
                    v7 = asuint(saturate((asfloat(v7) * asfloat(v51)))); // 249c
                    v7 = asuint(max(0.03125f, asfloat(v7))); // 24a4
                    v51 = asuint((asfloat(v7) * asfloat(v7))); // 24ac
                    v7 = asuint(saturate((3.0f * asfloat(v7)))); // 24b0
                    v52 = asuint(min(0.0019531249f, asfloat(v51))); // 24bc
                    v54 = asuint(min(0.009042246f, asfloat(v51))); // 24c4
                    v55 = asuint(min(0.02481192f, asfloat(v51))); // 24cc
                    v56 = asuint(min(0.052734375f, asfloat(v51))); // 24d4
                    v7 = asuint((asfloat(v47) * asfloat(v7))); // 24dc
                    v52 = asuint(saturate((-0.0009765625f + asfloat(v52)))); // 24e0
                    v54 = asuint(saturate((-0.0019531249f + asfloat(v54)))); // 24ec
                    v55 = asuint(saturate((-0.009042246f + asfloat(v55)))); // 24f8
                    v56 = asuint(saturate((-0.02481192f + asfloat(v56)))); // 2504
                    v52 = m22 ? 0x0u : v52; // 2510
                    v54 = m18 ? 0x0u : v54; // 2518
                    v55 = vcc ? 0x0u : v55; // 2520
                    v56 = m12 ? 0x0u : v56; // 2528
                    v52 = asuint((asfloat(v53) + asfloat(v52))); // 2530
                    v53 = asuint(min(0.096281834f, asfloat(v51))); // 2534
                    v52 = asuint((asfloat(v52) + asfloat(v54))); // 253c
                    v54 = asuint(min(0.15892652f, asfloat(v51))); // 2540
                    v53 = asuint(saturate((-0.052734375f + asfloat(v53)))); // 2548
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // 2554
                    v55 = asuint(min(0.24414061f, asfloat(v51))); // 2558
                    v54 = asuint(saturate((-0.096281834f + asfloat(v54)))); // 2560
                    v53 = m14 ? 0x0u : v53; // 256c
                    v52 = asuint((asfloat(v52) + asfloat(v56))); // 2574
                    v56 = asuint(min(0.35539636f, asfloat(v51))); // 2578
                    v55 = asuint(saturate((-0.15892652f + asfloat(v55)))); // 2580
                    v54 = m16 ? 0x0u : v54; // 258c
                    v52 = asuint((asfloat(v52) + asfloat(v53))); // 2594
                    v53 = asuint(min(0.4961661f, asfloat(v51))); // 2598
                    v56 = asuint(saturate((-0.24414061f + asfloat(v56)))); // 25a0
                    v55 = m20 ? 0x0u : v55; // 25ac
                    v52 = asuint((asfloat(v52) + asfloat(v54))); // 25b4
                    v54 = asuint(min(0.66992193f, asfloat(v51))); // 25b8
                    v53 = asuint(saturate((-0.35539636f + asfloat(v53)))); // 25c0
                    v56 = m24 ? 0x0u : v56; // 25cc
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // 25d4
                    v55 = asuint(min(0.8801359f, asfloat(v51))); // 25d8
                    v54 = asuint(saturate((-0.4961661f + asfloat(v54)))); // 25e0
                    v53 = m26 ? 0x0u : v53; // 25ec
                    v52 = asuint((asfloat(v52) + asfloat(v56))); // 25f4
                    v55 = asuint(saturate((-0.66992193f + asfloat(v55)))); // 25f8
                    v56 = asuint(min(1.1302804f, asfloat(v51))); // 2604
                    v54 = m28 ? 0x0u : v54; // 260c
                    v51 = asuint((1.0f / asfloat(v51))); // 2614
                    v52 = asuint((asfloat(v52) + asfloat(v53))); // 2618
                    v55 = m30 ? 0x0u : v55; // 261c
                    v53 = asuint(saturate((-0.8801359f + asfloat(v56)))); // 2624
                    v52 = asuint((asfloat(v52) + asfloat(v54))); // 2630
                    v53 = m32 ? 0x0u : v53; // 2634
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // 263c
                    v52 = asuint((asfloat(v52) + asfloat(v53))); // 2640
                    v51 = asuint((asfloat(v52) * asfloat(v51))); // 2644
                    v50 = asuint((asfloat(v50) * asfloat(v51))); // 2648
                    v50 = m8 ? v50 : v51; // 264c
                    v51 = 0x40400000u; // 2654
                    v53 = asuint((asfloat(v50) * asfloat(v50))); // 265c
                    v51 = asuint(mad(-2.0f, asfloat(v50), asfloat(v51))); // 2660
                    v50 = asuint(mad(asfloat(v53), asfloat(v51), (-asfloat(v53)))); // 2664
                    v53 = asuint(mad(asfloat(v7), asfloat(v50), asfloat(v53))); // 266c
                }
                v7 = 0x1u; // 2674
                v50 = v53; // 2678
            }
            v55 = 0x3f800000u; // 2680
            v54 = v55; // 2684
            v53 = v55; // 2688
        }
        v51 = v50; // 3624
    }
    // 3630: whether every lane of the console wave holds the same v50 (a NaN is unlike everything)
    if (g5f)
    {
        float x = asfloat(v50);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[1u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[2u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g5f) scc = wave_words[1u + own * WORDS] != wave_words[2u + own * WORDS];
    if (g5f)
    {
        if (scc)
        {
            v7 = 0x1u ^ v41; // 3640
            v41 = 0x0u; // 3644
            vcc = (2.0f > asfloat(v48)); // 3648
            m10 = (m10 || vcc); // 364c
            vcc = m52; // 3650
            v52 = m10 ? 0x1u : 0x0u; // 3654
            v7 = asuint(tex_array(e_0_5e0).Load(int4(int3(v7, v40, v41), 0)).x); // 3660
            v7 = asuint((asfloat(v7) + asfloat(v96))); // 3670
            v7 = asuint(fract(asfloat(v7))); // 3674
            v7 = asuint((asfloat(v7) + asfloat(v7))); // 3678
            v7 = asuint((3.1415927f * asfloat(v7))); // 367c
            v40 = asuint((0.15915494f * asfloat(v7))); // 3684
            v40 = asuint(trunc(asfloat(v40))); // 3688
            v7 = asuint((asfloat(v7) * 0.15915494f + (-asfloat(v40)))); // 368c
            v40 = asuint(sin_turns(asfloat(v7))); // 3694
            v41 = asuint(cos_turns(asfloat(v7))); // 3698
            if (vcc)
            {
                v7 = 0xffffffffu; // 36a0
                m10 = !m10; // 36a4
                m24 = true; // 36a8
                if (m10)
                {
                    s20 = 0x92u; // 36b8
                    s21 = 0xc00000u; // 36bc
                    s22 = 0x14000000u; // 36c4
                    s23 = 0x0u; // 36c8
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f); v51 = asuint(t.x); v52 = asuint(t.y); } // 36d0
                    v7 = asuint((asfloat(v44) - asfloat(v51))); // 36e0
                    v46 = asuint((0.5f * asfloat(v46) + asfloat(v52))); // 36e4
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 36ec
                    vcc = (asfloat(v44) > asfloat(v46)); // 36f0
                    m10 = !(2.0f < asfloat(v7)); // 36f4
                    m10 = (m10 || vcc); // 36fc
                    v7 = m10 ? 0xffffffffu : 0x0u; // 3700
                }
                vcc = (0xffffffffu == v7); // 370c
                v52 = vcc ? 0x1u : 0x0u; // 3710
            }
            v7 = asuint((asfloat(s54) + asfloat(s54))); // 3720
            v46 = asuint((asfloat(v97) + asfloat(v97))); // 3728
            v51 = asuint((0.0f + asfloat(v44))); // 372c
            v56 = v43; // 3730
            s20 = 0x3092u; // 3734
            v58 = asuint((asfloat(v7) * asfloat(v41))); // 3738
            v59 = asuint((asfloat(v46) * asfloat(v40))); // 373c
            v57 = asuint((asfloat(v7) * asfloat(v40))); // 3740
            v60 = asuint((asfloat(v46) * asfloat(v41))); // 3744
            v7 = asuint((asfloat(v7) * asfloat(v40) + asfloat(v43))); // 3748
            v46 = asuint((asfloat(v46) * asfloat(v41) + asfloat(v42))); // 3750
            v58 = asuint(mad((-asfloat(v58)), 0.5f, asfloat(v43))); // 3758
            v59 = asuint(mad(0.5f, asfloat(v59), asfloat(v42))); // 3760
            s21 = 0xc00000u; // 3768
            s22 = 0x18500000u; // 3770
            s23 = 0x0u; // 3778
            v56 = asuint(mad(0.25f, asfloat(v57), asfloat(v56))); // 377c
            v57 = asuint(mad(0.25f, (-asfloat(v60)), asfloat(v42))); // 3784
            m26 = true; // 3790
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v7), asfloat(v46)), asfloat(v51))); // 3798
            v46 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v58), asfloat(v59)), asfloat(v51))); // 37a4
            v51 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v56), asfloat(v57)), asfloat(v51))); // 37b0
            v7 = asuint((asfloat(v7) + asfloat(v46))); // 37c0
            v7 = asuint((asfloat(v7) + asfloat(v51))); // 37c8
            v51 = asuint((0.33333334f * asfloat(v7))); // 37cc
            v7 = 0x0u; // 37d4
            if (0x0u == v52)
            {
                vcc = !(0.0001f > asfloat(v51)); // 37e0
                v46 = 0x0u; // 37e8
                m10 = !m8; // 37ec
                m10 = (m10 || vcc); // 37f0
                m28 = true; // 37f4
                if (m10)
                {
                    v7 = asuint((asfloat(v48) * asfloat(v40))); // 37fc
                    v40 = asuint((asfloat(v48) * asfloat(v41))); // 3800
                    v41 = v43; // 380c
                    v56 = v42; // 3810
                    v46 = asuint((asfloat(s54) * asfloat(v7))); // 3814
                    v52 = asuint((asfloat(v97) * asfloat(v40))); // 3818
                    v40 = asuint((asfloat(s54) * asfloat(v40))); // 381c
                    v7 = asuint((asfloat(v97) * asfloat(v7))); // 3820
                    s20 = 0x92u; // 3824
                    v57 = asuint((-0.9238795f * asfloat(v46))); // 3828
                    v58 = asuint((0.9238795f * asfloat(v52))); // 3830
                    v60 = asuint((-0.9238795f * asfloat(v40))); // 3838
                    v61 = asuint((0.92387974f * asfloat(v40))); // 3840
                    s21 = 0xc00000u; // 3848
                    v57 = asuint(mad(0.38268343f, asfloat(v40), asfloat(v57))); // 3850
                    v58 = asuint(mad(0.38268343f, asfloat(v7), asfloat(v58))); // 3858
                    s22 = 0x14000000u; // 3860
                    s23 = 0x0u; // 3864
                    v59 = v43; // 3868
                    v41 = asuint(mad(0.081189886f, asfloat(v57), asfloat(v41))); // 386c
                    v56 = asuint(mad(0.081189886f, asfloat(v58), asfloat(v56))); // 3874
                    v57 = asuint((-0.9238795f * asfloat(v7))); // 387c
                    v58 = v61; // 3884
                    v60 = asuint(mad(0.38268343f, asfloat(v46), asfloat(v60))); // 3888
                    v64 = v43; // 3890
                    v41 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v56)), 0.0f).x); // 3898
                    v56 = asuint((-0.38268298f * asfloat(v52))); // 38a4
                    v58 = asuint(mad(0.38268298f, asfloat(v46), asfloat(v58))); // 38ac
                    v59 = asuint(mad(0.17469282f, asfloat(v60), asfloat(v59))); // 38b4
                    v57 = asuint(mad(-0.38268343f, asfloat(v52), asfloat(v57))); // 38bc
                    v60 = v42; // 38c4
                    v56 = asuint(mad(0.92387974f, asfloat(v7), asfloat(v56))); // 38c8
                    v65 = v42; // 38d0
                    v63 = asuint((0.3826839f * asfloat(v7))); // 38d4
                    v62 = asuint((0.3826839f * asfloat(v40))); // 38dc
                    v60 = asuint(mad(0.17469282f, asfloat(v57), asfloat(v60))); // 38e4
                    v64 = asuint(mad(0.28937906f, asfloat(v58), asfloat(v64))); // 38ec
                    v65 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v65))); // 38f4
                    v56 = asuint((-0.38268384f * asfloat(v40))); // 38fc
                    v66 = asuint(mad(-0.9238793f, asfloat(v46), (-asfloat(v62)))); // 3904
                    v67 = v43; // 3910
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v60)), 0.0f).x); // 3914
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // 3920
                    v59 = asuint((-0.38268384f * asfloat(v7))); // 392c
                    v63 = asuint(mad(0.9238793f, asfloat(v52), (-asfloat(v63)))); // 3934
                    v68 = v42; // 3940
                    v64 = asuint((0.3826839f * asfloat(v52))); // 3944
                    v67 = asuint(mad(0.421875f, asfloat(v66), asfloat(v67))); // 394c
                    v56 = asuint(mad(0.9238794f, asfloat(v46), asfloat(v56))); // 3954
                    v65 = v43; // 395c
                    v68 = asuint(mad(0.421875f, asfloat(v63), asfloat(v68))); // 3960
                    v63 = asuint((-0.3826839f * asfloat(v46))); // 3968
                    v59 = asuint(mad(-0.9238794f, asfloat(v52), asfloat(v59))); // 3970
                    v66 = v42; // 3978
                    v65 = asuint(mad(0.5700449f, asfloat(v56), asfloat(v65))); // 397c
                    v56 = asuint((-0.92387974f * asfloat(v7))); // 3984
                    v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v67), asfloat(v68)), 0.0f).x); // 398c
                    v63 = asuint(mad(0.9238793f, asfloat(v40), asfloat(v63))); // 3998
                    v40 = v43; // 39a0
                    v66 = asuint(mad(0.5700449f, asfloat(v59), asfloat(v66))); // 39a4
                    v64 = asuint(mad(0.9238793f, asfloat(v7), asfloat(v64))); // 39ac
                    v67 = v42; // 39b4
                    v59 = asuint(mad(-0.38268295f, asfloat(v46), (-asfloat(v61)))); // 39b8
                    v61 = v43; // 39c4
                    v40 = asuint(mad(0.7323776f, asfloat(v63), asfloat(v40))); // 39c8
                    v56 = asuint(mad(0.38268295f, asfloat(v52), asfloat(v56))); // 39d0
                    v67 = asuint(mad(0.7323776f, asfloat(v64), asfloat(v67))); // 39d8
                    v63 = v42; // 39e0
                    v52 = asuint((-0.9238793f * asfloat(v52))); // 39e4
                    v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 39ec
                    v62 = asuint(mad(0.9238793f, asfloat(v46), asfloat(v62))); // 39f8
                    v40 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v40), asfloat(v67)), 0.0f).x); // 3a00
                    v61 = asuint(mad(0.90773046f, asfloat(v59), asfloat(v61))); // 3a0c
                    v52 = asuint((0.3826839f * asfloat(v7) + asfloat(v52))); // 3a14
                    v63 = asuint(mad(0.90773046f, asfloat(v56), asfloat(v63))); // 3a1c
                    v43 = asuint(mad(1.0952f, asfloat(v62), asfloat(v43))); // 3a24
                    v42 = asuint(mad(1.0952f, asfloat(v52), asfloat(v42))); // 3a2c
                    v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v63)), 0.0f).x); // 3a34
                    v42 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f).x); // 3a40
                    v43 = asuint((asfloat(v45) + asfloat(v45))); // 3a4c
                    v45 = asuint((asfloat(v47) * 0.5f + 0.5f)); // 3a50
                    v43 = asuint((asfloat(v45) * asfloat(v43))); // 3a58
                    v43 = asuint((asfloat(v48) * asfloat(v43))); // 3a5c
                    v45 = asuint(mad(0.081189886f, (-asfloat(v43)), asfloat(v44))); // 3a60
                    v46 = asuint(mad(0.17469282f, (-asfloat(v43)), asfloat(v44))); // 3a6c
                    v52 = asuint(mad(0.421875f, (-asfloat(v43)), asfloat(v44))); // 3a78
                    v59 = asuint(mad(0.5700449f, (-asfloat(v43)), asfloat(v44))); // 3a84
                    v61 = asuint(mad(0.7323776f, (-asfloat(v43)), asfloat(v44))); // 3a90
                    v62 = asuint(mad(0.90773046f, (-asfloat(v43)), asfloat(v44))); // 3a9c
                    m18 = (asfloat(v45) > asfloat(v41)); // 3aac
                    v45 = asuint(mad(0.28937906f, (-asfloat(v43)), asfloat(v44))); // 3ab4
                    v43 = asuint(mad(1.0952f, (-asfloat(v43)), asfloat(v44))); // 3ac0
                    vcc = (asfloat(v46) > asfloat(v57)); // 3ad0
                    v46 = m18 ? 0x3f6b3724u : 0x0u; // 3ad4
                    m16 = (asfloat(v45) > asfloat(v58)); // 3ae4
                    v56 = vcc ? 0x3f534755u : 0x0u; // 3aec
                    v45 = asuint((0.0f + asfloat(v46))); // 3af8
                    v41 = asuint(mad(asfloat(v41), asfloat(v46), 0.0f)); // 3afc
                    v45 = asuint((asfloat(v45) + asfloat(v56))); // 3b04
                    v41 = asuint(mad(asfloat(v57), asfloat(v56), asfloat(v41))); // 3b08
                    m10 = (asfloat(v52) > asfloat(v60)); // 3b10
                    v52 = m16 ? 0x3f35eb41u : 0x0u; // 3b18
                    v45 = asuint((asfloat(v45) + asfloat(v52))); // 3b24
                    v41 = asuint(mad(asfloat(v58), asfloat(v52), asfloat(v41))); // 3b28
                    m12 = (asfloat(v59) > asfloat(v64)); // 3b30
                    v59 = m10 ? 0x3f140000u : 0x0u; // 3b38
                    m14 = (asfloat(v61) > asfloat(v40)); // 3b48
                    v61 = m12 ? 0x3edc2314u : 0x0u; // 3b50
                    v45 = asuint((asfloat(v45) + asfloat(v59))); // 3b5c
                    v46 = m14 ? 0x3e8905ceu : 0x0u; // 3b60
                    v41 = asuint(mad(asfloat(v60), asfloat(v59), asfloat(v41))); // 3b6c
                    m20 = (asfloat(v62) > asfloat(v7)); // 3b74
                    v45 = asuint((asfloat(v45) + asfloat(v61))); // 3b7c
                    v41 = asuint(mad(asfloat(v64), asfloat(v61), asfloat(v41))); // 3b80
                    m22 = (asfloat(v43) > asfloat(v42)); // 3b88
                    v43 = m20 ? 0x3dbcf7d0u : 0x0u; // 3b90
                    v45 = asuint((asfloat(v45) + asfloat(v46))); // 3b9c
                    v41 = asuint(mad(asfloat(v40), asfloat(v46), asfloat(v41))); // 3ba0
                    v52 = m22 ? 0xbdc2f830u : 0x0u; // 3ba4
                    v45 = asuint((asfloat(v45) + asfloat(v43))); // 3bb0
                    v41 = asuint(mad(asfloat(v7), asfloat(v43), asfloat(v41))); // 3bb4
                    v45 = asuint((asfloat(v45) + asfloat(v52))); // 3bb8
                    v41 = asuint(mad(asfloat(v42), asfloat(v52), asfloat(v41))); // 3bbc
                    v42 = asuint((0.0009765625f * asfloat(v51))); // 3bc0
                    v40 = asuint(max(0.00001f, asfloat(v45))); // 3bc8
                    m24 = (0.0f != asfloat(v45)); // 3bd0
                    v42 = m8 ? 0x3a800000u : v42; // 3bd8
                    v7 = asuint((1.0f / asfloat(v40))); // 3be4
                    v40 = asuint((1.0f / asfloat(v48))); // 3be8
                    v7 = asuint(mad((-asfloat(v7)), asfloat(v41), asfloat(v44))); // 3bec
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 3bf4
                    v7 = m24 ? v7 : 0x0u; // 3bf8
                    v7 = asuint(saturate((asfloat(v7) * asfloat(v40)))); // 3c00
                    v7 = asuint(max(0.03125f, asfloat(v7))); // 3c08
                    v40 = asuint((asfloat(v7) * asfloat(v7))); // 3c10
                    v7 = asuint(saturate((3.0f * asfloat(v7)))); // 3c14
                    v41 = asuint(min(0.0065917973f, asfloat(v40))); // 3c20
                    v43 = asuint(min(0.030517584f, asfloat(v40))); // 3c28
                    v44 = asuint(min(0.08374024f, asfloat(v40))); // 3c30
                    v45 = asuint(min(0.17797852f, asfloat(v40))); // 3c38
                    v7 = asuint((asfloat(v47) * asfloat(v7))); // 3c40
                    v41 = asuint(saturate((-0.0009765625f + asfloat(v41)))); // 3c44
                    v43 = asuint(saturate((-0.0065917973f + asfloat(v43)))); // 3c50
                    v44 = asuint(saturate((-0.030517584f + asfloat(v44)))); // 3c5c
                    v45 = asuint(saturate((-0.08374024f + asfloat(v45)))); // 3c68
                    v41 = m18 ? 0x0u : v41; // 3c74
                    v43 = vcc ? 0x0u : v43; // 3c7c
                    v44 = m16 ? 0x0u : v44; // 3c84
                    v45 = m10 ? 0x0u : v45; // 3c8c
                    v41 = asuint((asfloat(v42) + asfloat(v41))); // 3c94
                    v42 = asuint(min(0.32495117f, asfloat(v40))); // 3c98
                    v41 = asuint((asfloat(v41) + asfloat(v43))); // 3ca0
                    v43 = asuint(min(0.53637695f, asfloat(v40))); // 3ca4
                    v42 = asuint(saturate((-0.17797852f + asfloat(v42)))); // 3cac
                    v41 = asuint((asfloat(v41) + asfloat(v44))); // 3cb8
                    v44 = asuint(min(0.8239746f, asfloat(v40))); // 3cbc
                    v43 = asuint(saturate((-0.32495117f + asfloat(v43)))); // 3cc4
                    v42 = m12 ? 0x0u : v42; // 3cd0
                    v41 = asuint((asfloat(v41) + asfloat(v45))); // 3cd8
                    v44 = asuint(saturate((-0.53637695f + asfloat(v44)))); // 3cdc
                    v45 = asuint(min(1.1994629f, asfloat(v40))); // 3ce8
                    v43 = m14 ? 0x0u : v43; // 3cf0
                    v40 = asuint((1.0f / asfloat(v40))); // 3cf8
                    v41 = asuint((asfloat(v41) + asfloat(v42))); // 3cfc
                    v44 = m20 ? 0x0u : v44; // 3d00
                    v42 = asuint(saturate((-0.8239746f + asfloat(v45)))); // 3d08
                    v41 = asuint((asfloat(v41) + asfloat(v43))); // 3d14
                    v42 = m22 ? 0x0u : v42; // 3d18
                    v41 = asuint((asfloat(v41) + asfloat(v44))); // 3d20
                    v41 = asuint((asfloat(v41) + asfloat(v42))); // 3d24
                    v40 = asuint((asfloat(v41) * asfloat(v40))); // 3d28
                    v41 = asuint((asfloat(v51) * asfloat(v40))); // 3d2c
                    v40 = m8 ? v41 : v40; // 3d30
                    v41 = 0x40400000u; // 3d38
                    v46 = asuint((asfloat(v40) * asfloat(v40))); // 3d40
                    v41 = asuint(mad(-2.0f, asfloat(v40), asfloat(v41))); // 3d44
                    v40 = asuint(mad(asfloat(v46), asfloat(v41), (-asfloat(v46)))); // 3d48
                    v46 = asuint(mad(asfloat(v7), asfloat(v40), asfloat(v46))); // 3d50
                }
                v7 = 0x1u; // 3d58
                v51 = v46; // 3d5c
            }
        }
        v40 = 0x0u; // 3d64
        v45 = 0x3f800000u; // 3d68
        vcc = m70; // 3d6c
        if (vcc)
        {
            v8 = asuint(min(min(asfloat(v8), asfloat(v22)), asfloat(v36))); // 3d74
            v22 = uint(int(asfloat(s69))); // 3d7c
            v8 = asuint(min(1.0f, asfloat(v8))); // 3d80
            s8 = v22; // 3d84
            v22 = asuint(min(asfloat(v8), asfloat(v37))); // 3d88
            scc = s8 == 0x3u; // 3d8c
            m8 = scc; // 3d90
            v8 = m8 ? v8 : v22; // 3d94
            s8 = 0x41855556u; // 3d9c
            v8 = asuint(mad(asfloat(v8), asfloat(s8), -7.0f)); // 3da4
            v22 = asuint(saturate(asfloat(v8))); // 3db0
            v45 = asuint(saturate((asfloat(v8) + 1.0f))); // 3db8
            v40 = asuint((asfloat(v22) * asfloat(v22))); // 3dc0
        }
        v22 = asuint(saturate((asfloat(v50) + asfloat(v40)))); // 3dc4
        v41 = asuint(saturate((asfloat(v40) + 1.0f))); // 3dcc
        v42 = asuint(saturate((asfloat(v51) + asfloat(v40)))); // 3dd4
        v8 = asuint(saturate((asfloat(v40) + asfloat(v55)))); // 3ddc
        v37 = asuint(saturate((asfloat(v40) + asfloat(v54)))); // 3de4
        v36 = asuint(saturate((asfloat(v40) + asfloat(v53)))); // 3dec
        v22 = asuint((asfloat(v22) * asfloat(v41))); // 3df4
        v40 = asuint((asfloat(v41) * asfloat(v42))); // 3df8
    }
    if (g4t)
    {
        cnd = m2; // 3e00
        m2 = true; // 3e00
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3e14
            v41 = asuint((asfloat(s9) * asfloat(v25))); // 3e20
            v41 = asuint(mad(asfloat(s8), asfloat(v23), asfloat(v41))); // 3e24
            v41 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v41))); // 3e28
            v41 = asuint(saturate((5.0f * asfloat(v41)))); // 3e2c
            v42 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 3e38
            v42 = asuint((asfloat(v41) * asfloat(v42))); // 3e40
            v41 = asuint(saturate(mad((-asfloat(v41)), asfloat(v42), 1.0f))); // 3e44
            v22 = asuint((asfloat(v22) * asfloat(v41))); // 3e4c
            v40 = asuint((asfloat(v40) * asfloat(v41))); // 3e50
        }
        vcc = (0.0001f < asfloat(v22)); // 3e58
        m2 = (0.0001f < asfloat(v40)); // 3e60
        v41 = asuint((asfloat(v11) * asfloat(v22))); // 3e6c
        v42 = asuint((asfloat(v11) * asfloat(v40))); // 3e70
        vcc = (vcc || m2); // 3e74
        v11 = vcc ? v41 : v22; // 3e78
        v22 = vcc ? v42 : v40; // 3e7c
        vcc = (0.0001f < asfloat(v11)); // 3e80
        m2 = (0.0001f < asfloat(v22)); // 3e88
        m2 = (vcc || m2); // 3e94
        m28 = true; // 3e98
        g6t = m2;
    }
    if (g6t)
    {
        v40 = asuint((1.0f - asfloat(v45))); // 3ea0
        vcc = !m56; // 3ea4
        if (vcc)
        {
            v41 = m66 ? 0x0u : v40; // 3eac
            scc = s51 == 0x0u; // 3eb4
            if (!scc)
            {
                v34 = utex(e_0_6e0).Load(int3(int2(v34, v5), 0)).x; // 4260
                v34 = asuint(float(v34 & 0xffu)); // 4270
                v34 = asuint((0.003921569f * asfloat(v34))); // 4274
                v41 = asuint(saturate(mad(asfloat(v34), asfloat(v34), asfloat(v41)))); // 427c
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 3ec8
                v42 = s3 + v5; // 3ed4
                v43 = s2 + v34; // 3ed8
                m2 = true; // 3edc
                v42 = asuint(float(v42)); // 3ee0
                v43 = asuint(float(v43)); // 3ee4
                v42 = asuint((0.33333334f * asfloat(v42))); // 3ee8
                v43 = asuint((0.33333334f * asfloat(v43))); // 3ef0
                v44 = asuint(fract(asfloat(v42))); // 3ef8
                vcc = (asfloat(v42) >= (-asfloat(v42))); // 3efc
                v42 = vcc ? v44 : asuint((-asfloat(v44))); // 3f04
                v44 = asuint(fract(asfloat(v43))); // 3f0c
                vcc = (asfloat(v43) >= (-asfloat(v43))); // 3f10
                v42 = asuint((3.0f * asfloat(v42))); // 3f18
                v43 = vcc ? v44 : asuint((-asfloat(v44))); // 3f20
                v42 = asuint((3.0f * asfloat(v42))); // 3f28
                v42 = asuint(mad(3.0f, asfloat(v43), asfloat(v42))); // 3f30
                v42 = uint(int(asfloat(v42))); // 3f38
                v42 = s88 + v42; // 3f3c
                v43 = mul_hi(0x38e38e39u, v42); // 3f40
                v43 = v43 >> (0x1u & 31u); // 3f4c
                v43 = (v43 << (0x3u & 31u)) + v43; // 3f50
                v43 = v42 - v43; // 3f58
                v42 = 0x3f666666u; // 3f5c
                if (0x0u != v43)
                {
                    v42 = (v43 << (0x2u & 31u)) + 0x1cu; // 3f68
                    v42 = 0x1cu & v42; // 3f70
                    v42 = (0x18476352u >> (v42 & 31u)) & 0xfu; // 3f74
                    v42 = asuint(float(v42 & 0xffu)); // 3f80
                    v42 = asuint((0.1f * asfloat(v42))); // 3f84
                }
                v42 = asuint((3.1415927f * asfloat(v42))); // 3f90
                v44 = asuint(float(v5)); // 3f98
                v51 = v5 >> (0x1u & 31u); // 3fac
                v43 = asuint((0.15915494f * asfloat(v42))); // 3fb0
                v46 = v44; // 3fb4
                v48 = v44; // 3fb8
                v43 = asuint(trunc(asfloat(v43))); // 3fbc
                v42 = asuint((asfloat(v42) * 0.15915494f + (-asfloat(v43)))); // 3fc0
                v43 = asuint(float(v34)); // 3fc8
                v34 = v34 >> (0x1u & 31u); // 3fcc
                v45 = asuint(cos_turns(asfloat(v42))); // 3fd0
                v47 = v43; // 3fd4
                v42 = asuint(sin_turns(asfloat(v42))); // 3fd8
                v46 = asuint((1.05f * asfloat(v45) + asfloat(v46))); // 3fdc
                v49 = asuint(mad(1.05f, (-asfloat(v45)), asfloat(v43))); // 3fe4
                v43 = asuint((1.05f * asfloat(v45) + asfloat(v43))); // 3ff0
                v47 = asuint((1.05f * asfloat(v42) + asfloat(v47))); // 3ff8
                v48 = asuint((1.05f * asfloat(v42) + asfloat(v48))); // 4000
                v46 = uint(asfloat(v46)); // 4008
                v42 = asuint(mad(1.05f, (-asfloat(v42)), asfloat(v44))); // 400c
                v44 = uint(asfloat(v49)); // 4018
                v47 = uint(asfloat(v47)); // 401c
                v45 = uint(asfloat(v48)); // 4020
                v46 = v46 >> (0x1u & 31u); // 4024
                v43 = uint(asfloat(v43)); // 4028
                v42 = uint(asfloat(v42)); // 402c
                v47 = v47 >> (0x1u & 31u); // 4030
                v45 = v45 >> (0x1u & 31u); // 4034
                v44 = v44 >> (0x1u & 31u); // 4038
                v43 = v43 >> (0x1u & 31u); // 403c
                v42 = v42 >> (0x1u & 31u); // 4040
                v48 = asuint(tex(e_0_6a0).Load(int3(int2(v47, v46), 0)).x); // 4048
                v49 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v45), 0)).x); // 4054
                v50 = asuint(tex(e_0_6a0).Load(int3(int2(v43, v42), 0)).x); // 4060
                v46 = utex(e_0_6e0).Load(int3(int2(v47, v46), 0)).x; // 406c
                v47 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v42), 0)).x); // 4078
                v45 = utex(e_0_6e0).Load(int3(int2(v44, v45), 0)).x; // 4084
                v43 = utex(e_0_6e0).Load(int3(int2(v43, v42), 0)).x; // 4090
                v42 = utex(e_0_6e0).Load(int3(int2(v44, v42), 0)).x; // 409c
                v34 = utex(e_0_6e0).Load(int3(int2(v34, v51), 0)).x; // 40a8
                v44 = asuint((1.0f / abs(asfloat(v48)))); // 40b8
                v48 = asuint((1.0f / abs(asfloat(v49)))); // 40c4
                v51 = (v45 >> 13u) & 0x1u; // 40d0
                v45 = asuint(float(v45 & 0xffu)); // 40d8
                v53 = (v43 >> 13u) & 0x1u; // 40e0
                v44 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 40e8
                v49 = asuint((1.0f / abs(asfloat(v50)))); // 40f0
                v51 = asuint(float(v51 & 0xffu)); // 40f8
                v43 = asuint(float(v43 & 0xffu)); // 40fc
                v45 = asuint((0.003921569f * asfloat(v45))); // 4100
                m2 = (0.075f > abs(asfloat(v44))); // 4108
                v44 = asuint((1.0f / abs(asfloat(v47)))); // 4114
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v48), 1.0f)); // 411c
                v47 = asuint(float(v46 & 0xffu)); // 4124
                v46 = (v46 >> 13u) & 0x1u; // 4128
                v50 = m2 ? 0x3f800000u : 0x0u; // 4130
                m2 = (0.075f > abs(asfloat(v48))); // 4138
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v49), 1.0f)); // 4144
                v47 = asuint((0.003921569f * asfloat(v47))); // 414c
                v52 = asuint((0.0f + asfloat(v50))); // 4154
                v39 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 4158
                v49 = m2 ? 0x3f800000u : 0x0u; // 4160
                m2 = (0.075f > abs(asfloat(v48))); // 4168
                v46 = asuint(float(v46 & 0xffu)); // 4174
                v47 = asuint((asfloat(v47) * asfloat(v47))); // 4178
                v48 = asuint((asfloat(v52) + asfloat(v49))); // 417c
                v44 = m2 ? 0x3f800000u : 0x0u; // 4180
                m2 = (0.075f > abs(asfloat(v39))); // 4188
                v52 = (v42 >> 13u) & 0x1u; // 4198
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 41a0
                v51 = asuint(float(v53 & 0xffu)); // 41a4
                v39 = asuint(float(v42 & 0xffu)); // 41a8
                v42 = asuint((0.003921569f * asfloat(v43))); // 41ac
                v43 = asuint((asfloat(v45) * asfloat(v45))); // 41b4
                v45 = asuint(mad(asfloat(v50), asfloat(v47), 0.0f)); // 41b8
                v47 = m2 ? 0x3f800000u : 0x0u; // 41c0
                v48 = asuint((asfloat(v48) + asfloat(v44))); // 41c8
                v50 = v34 >> (0xdu & 31u); // 41d0
                v52 = asuint(float(v52 & 0xffu)); // 41d4
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 41d8
                v34 = asuint(float(v34 & 0xffu)); // 41dc
                v39 = asuint((0.003921569f * asfloat(v39))); // 41e0
                v45 = asuint(mad(asfloat(v49), asfloat(v43), asfloat(v45))); // 41e8
                v42 = asuint((asfloat(v42) * asfloat(v42))); // 41ec
                v43 = asuint((asfloat(v48) + asfloat(v47))); // 41f0
                v48 = 0x1u & v50; // 41f4
                v46 = asuint((asfloat(v46) + asfloat(v52))); // 41f8
                v34 = asuint((0.003921569f * asfloat(v34))); // 41fc
                v45 = asuint(mad(asfloat(v44), asfloat(v42), asfloat(v45))); // 4204
                v39 = asuint((asfloat(v39) * asfloat(v39))); // 4208
                v42 = asuint((1.0f / asfloat(v43))); // 420c
                vcc = (0x1u == v48); // 4210
                m2 = (0.0f < asfloat(v46)); // 4214
                v34 = asuint((asfloat(v34) * asfloat(v34))); // 421c
                v45 = asuint(mad(asfloat(v47), asfloat(v39), asfloat(v45))); // 4220
                vcc = (vcc || m2); // 4224
                m2 = (0.0f == asfloat(v43)); // 4228
                v34 = vcc ? 0x0u : v34; // 4230
                v39 = asuint((asfloat(v42) * asfloat(v45))); // 4238
                v34 = m2 ? v34 : v39; // 423c
                v39 = asuint(saturate((asfloat(v41) + asfloat(v34)))); // 4244
                v41 = vcc ? v34 : v39; // 424c
            }
            v11 = asuint((asfloat(v11) * asfloat(v41))); // 4288
            v22 = asuint((asfloat(v22) * asfloat(v41))); // 428c
        }
        vcc = (0.0001f < asfloat(v11)); // 4290
        m2 = (0.0001f < asfloat(v22)); // 4298
        m2 = (vcc || m2); // 42a4
        m30 = true; // 42a8
        g7t = m2;
    }
    if (g7t)
    {
        v34 = v30 >> (0x3u & 31u); // 42c0
        v39 = asuint(saturate((asfloat(v40) + asfloat(v40)))); // 42c4
        v41 = 0x3u & v30; // 42cc
        v42 = asuint((asfloat(v9) * asfloat(v23))); // 42d0
        v34 = 0x1u & v34; // 42d4
        v40 = asuint((1.0f - asfloat(v39))); // 42d8
        vcc = (0x1u == v41); // 42dc
        v39 = asuint((asfloat(v9) * asfloat(v24))); // 42e0
        m2 = (0.0f == asfloat(v40)); // 42e4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 42f0
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 42f8
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4300
        m8 = (0x1u == v34); // 430c
        v34 = asuint((asfloat(v9) * asfloat(v25))); // 4314
        m10 = (vcc || m8); // 4318
        vcc = (m10 && m2); // 431c
        v28 = asuint(mad(asfloat(s19), asfloat(v42), asfloat(v28))); // 4324
        v29 = asuint(mad(asfloat(s19), asfloat(v34), asfloat(v29))); // 4328
        v27 = asuint(mad(asfloat(s19), asfloat(v39), asfloat(v27))); // 432c
        scc = s20 != 0x0u; // 4330
        m32 = scc; // 4334
        m10 = true; // 4338
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 434c
            v34 = s15; // 4358
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 4370
            v34 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(s17))); // 437c
        }
        v41 = s16; // 4388
        v42 = s18; // 438c
        m10 = true; // 4390
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 43a4
            v42 = s15; // 43b0
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 43c8
            v42 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v42))); // 43d4
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 43e8
        m10 = true; // 43f0
        if (vcc)
        {
            v39 = s18; // 43fc
        }
        else
        {
            v39 = asuint(mad(asfloat(v40), asfloat(s17), asfloat(s16))); // 440c
        }
        m10 = true; // 4418
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 4430
            v43 = s15; // 443c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 4458
            v43 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v41))); // 4464
        }
        m10 = !m2; // 4470
        cnd = m10; // 4474
        m10 = true; // 4474
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4488
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 4490
            v41 = asuint((asfloat(s17) - asfloat(s16))); // 449c
            v44 = asuint((asfloat(v9) - asfloat(s16))); // 44a4
            v45 = asuint((asfloat(s18) - asfloat(v39))); // 44a8
            v46 = asuint((asfloat(s19) - asfloat(v43))); // 44ac
            v47 = asuint((asfloat(s15) - asfloat(v42))); // 44b0
            v41 = asuint((1.0f / asfloat(v41))); // 44b4
            v41 = asuint(saturate((asfloat(v44) * asfloat(v41)))); // 44b8
            v44 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 44c0
            v44 = asuint((asfloat(v41) * asfloat(v44))); // 44c8
            v41 = asuint((asfloat(v41) * asfloat(v44))); // 44cc
            v39 = asuint(mad(asfloat(v45), asfloat(v41), asfloat(v39))); // 44d0
            v43 = asuint(mad(asfloat(v41), asfloat(v46), asfloat(v43))); // 44d4
            v42 = asuint(mad(asfloat(v41), asfloat(v47), asfloat(v42))); // 44d8
        }
        v41 = 0x3f666666u; // 44e0
        m8 = !m8; // 44e8
        m16 = true; // 44f0
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 4504
            v41 = s8; // 4510
        }
        v30 = v30 >> (0x6u & 31u); // 4518
        v30 = 0x1u & v30; // 451c
        m8 = (0x1u == v30); // 4520
        m8 = (m8 || vcc); // 4528
        m16 = true; // 452c
        if (m8)
        {
            v30 = asuint((asfloat(v31) * asfloat(v25))); // 4534
            v44 = 0x3ba3d70au; // 4538
            v30 = asuint((asfloat(v33) * asfloat(v23) + asfloat(v30))); // 4540
            v44 = asuint((0.005f * asfloat(v38) + asfloat(v44))); // 4544
            v30 = asuint((asfloat(v32) * asfloat(v24) + asfloat(v30))); // 454c
            v30 = asuint((asfloat(v30) * asfloat(v30))); // 4550
            v30 = asuint(saturate(mad((-asfloat(v30)), asfloat(v30), 1.0f))); // 4554
            v30 = asuint((asfloat(v44) * asfloat(v30))); // 455c
            v28 = asuint(mad(asfloat(v33), asfloat(v30), asfloat(v28))); // 4560
            v29 = asuint(mad(asfloat(v31), asfloat(v30), asfloat(v29))); // 4564
            v27 = asuint(mad(asfloat(v32), asfloat(v30), asfloat(v27))); // 4568
        }
        else
        {
            v26 = 0xc20u & v26; // 4574
            m10 = (0x5u != v35); // 457c
            m8 = (0x0u == v26); // 4584
            m0 = (m0 && m8); // 458c
            m0 = (m0 && m10); // 4590
            cnd = m0; // 4594
            m0 = true; // 4594
            if (cnd)
            {
                v26 = asuint((asfloat(v31) * asfloat(v25))); // 4598
                v30 = 0x3ba3d70au; // 459c
                v26 = asuint((asfloat(v33) * asfloat(v23) + asfloat(v26))); // 45a4
                v30 = asuint((0.005f * asfloat(v38) + asfloat(v30))); // 45a8
                v26 = asuint((asfloat(v32) * asfloat(v24) + asfloat(v26))); // 45b0
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 45b4
                v26 = asuint(saturate(mad((-asfloat(v26)), asfloat(v26), 1.0f))); // 45b8
                v26 = asuint((asfloat(v30) * asfloat(v26))); // 45c0
                v28 = asuint(mad(asfloat(v33), asfloat(v26), asfloat(v28))); // 45c4
                v29 = asuint(mad(asfloat(v31), asfloat(v26), asfloat(v29))); // 45c8
                v27 = asuint(mad(asfloat(v32), asfloat(v26), asfloat(v27))); // 45cc
            }
        }
        v26 = 0x3ecccccdu; // 45dc
        v26 = vcc ? v26 : 0x40200000u; // 45e4
        v26 = asuint(max(asfloat(v9), asfloat(v26))); // 45ec
        v30 = asuint((asfloat(v43) * asfloat(v26))); // 45f0
        v26 = asuint(sqrt(asfloat(v42))); // 45f4
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 45fc
        cnd = m2; // 4604
        m2 = true; // 4604
        if (cnd)
        {
            v31 = 0x3e4ccccdu; // 460c
            v31 = vcc ? v31 : 0x41000000u; // 4614
            v32 = asuint(min(asfloat(v31), asfloat(v30))); // 461c
            v31 = s8; // 4624
        }
        else
        {
            v31 = asuint(mad(0.65f, asfloat(v40), 1.0f)); // 4630
            s0 = s8 & 0xffffffefu; // 4640
            scc = s0 != 0u; // 4640
            v32 = s0; // 4648
            m0 = (asfloat(v40) > asfloat(v38)); // 464c
            v30 = asuint(mad(asfloat(v31), asfloat(v30), -8.0f)); // 4654
            v31 = m0 ? v32 : s8; // 465c
            v32 = asuint(mad(asfloat(v40), asfloat(v30), 8.0f)); // 4664
        }
        v33 = asuint((asfloat(s13) * asfloat(v25))); // 4670
        v25 = asuint((asfloat(s12) * asfloat(v32))); // 4674
        v30 = asuint((asfloat(s13) * asfloat(v32))); // 4678
        v32 = asuint((asfloat(s14) * asfloat(v32))); // 467c
        m8 = !vcc; // 4684
        v33 = asuint(mad(asfloat(s12), asfloat(v23), asfloat(v33))); // 4688
        v23 = 0xfffffffdu + v35; // 468c
        v33 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v33))); // 4690
        m0 = (0x1u < v23); // 4694
        v24 = 0x3c4ccccdu; // 469c
        m2 = (asfloat(0x80000000u) > asfloat(v33)); // 46a4
        m0 = (m0 && m8); // 46b0
        v23 = m2 ? 0x3f800000u : 0x0u; // 46b4
        m8 = true; // 46bc
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 46d0
            v24 = s0; // 46dc
        }
        v33 = 0x3f933333u; // 46fc
        v40 = asuint((asfloat(v28) - asfloat(v25))); // 4704
        v35 = 0x40c00000u; // 4708
        v30 = asuint((asfloat(v29) - asfloat(v30))); // 4710
        v32 = asuint((asfloat(v27) - asfloat(v32))); // 4714
        v25 = vcc ? v33 : 0x3fa00000u; // 4718
        v45 = m32 ? 0x40000000u : 0x3f800000u; // 4720
        v33 = vcc ? v35 : 0x42000000u; // 4728
        v44 = v31 >> (0x2u & 31u); // 4730
        v46 = v31 >> (0x9u & 31u); // 4734
        v46 = 0x1u & v46; // 4738
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4740
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4740
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4740
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4740
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s34 = t.x; s35 = t.y; } // 4748
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // 4750
        v35 = asuint((asfloat(s9) * asfloat(v40))); // 475c
        v42 = asuint((asfloat(s11) * asfloat(v40))); // 4760
        v43 = asuint((asfloat(s8) * asfloat(v40))); // 4764
        v50 = asuint((asfloat(s35) * asfloat(v28))); // 4768
        v28 = asuint((asfloat(s34) * asfloat(v28))); // 476c
        v35 = asuint(mad(asfloat(s13), asfloat(v30), asfloat(v35))); // 4770
        v42 = asuint(mad(asfloat(s15), asfloat(v30), asfloat(v42))); // 4774
        v43 = asuint(mad(asfloat(s12), asfloat(v30), asfloat(v43))); // 4778
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s8 = t.x; s9 = t.y; } // 477c
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s12 = t.x; s13 = t.y; } // 4784
        v35 = asuint(mad(asfloat(s17), asfloat(v32), asfloat(v35))); // 478c
        v42 = asuint(mad(asfloat(s19), asfloat(v32), asfloat(v42))); // 4790
        v43 = asuint(mad(asfloat(s16), asfloat(v32), asfloat(v43))); // 4794
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s0 = t.x; s1 = t.y; } // 4798
        v50 = asuint(mad(asfloat(s33), asfloat(v29), asfloat(v50))); // 47a0
        v35 = asuint((asfloat(s21) + asfloat(v35))); // 47a4
        v42 = asuint((asfloat(s23) + asfloat(v42))); // 47a8
        v28 = asuint(mad(asfloat(s32), asfloat(v29), asfloat(v28))); // 47ac
        v47 = asuint((-0.5f * asfloat(v35))); // 47b0
        v48 = asuint((1.0f / asfloat(v42))); // 47b4
        v49 = asuint((0.5f * asfloat(v42))); // 47b8
        v47 = asuint((0.5f * asfloat(v42) + asfloat(v47))); // 47bc
        v35 = asuint((1.0f / asfloat(v33))); // 47c0
        v33 = asuint((asfloat(s20) + asfloat(v43))); // 47c4
        v50 = asuint(mad(asfloat(s9), asfloat(v27), asfloat(v50))); // 47cc
        v28 = asuint(mad(asfloat(s8), asfloat(v27), asfloat(v28))); // 47d0
        v49 = asuint(mad(0.5f, asfloat(v33), asfloat(v49))); // 47d4
        v33 = asuint(mad(asfloat(v47), asfloat(v48), (-asfloat(v4)))); // 47d8
        v29 = asuint((asfloat(s1) + asfloat(v50))); // 47e0
        v28 = asuint((asfloat(s0) + asfloat(v28))); // 47e4
        m0 = true; // 47e8
        v43 = asuint(mad(asfloat(v49), asfloat(v48), (-asfloat(v10)))); // 47ec
        v42 = asuint((asfloat(v33) * asfloat(v35))); // 47f4
        v33 = asuint((asfloat(s10) * asfloat(v40))); // 47f8
        v27 = asuint((1.0f / asfloat(v29))); // 47fc
        v29 = 0x1u & v44; // 4800
        v43 = asuint((asfloat(v43) * asfloat(v35))); // 4804
        v40 = asuint((asfloat(s13) * asfloat(v42))); // 4808
        v33 = asuint(mad(asfloat(s14), asfloat(v30), asfloat(v33))); // 480c
        vcc = (0x1u == v29); // 4810
        v30 = asuint((asfloat(s12) * asfloat(v43))); // 4814
        v40 = asuint((asfloat(v40) * asfloat(v40))); // 4818
        v33 = asuint(mad(asfloat(s18), asfloat(v32), asfloat(v33))); // 481c
        v32 = asuint((asfloat(v49) * asfloat(v48))); // 4820
        v49 = asuint((asfloat(v45) * asfloat(v42))); // 4824
        v40 = asuint(mad(asfloat(v30), asfloat(v30), asfloat(v40))); // 4828
        v44 = asuint((asfloat(s22) + asfloat(v33))); // 482c
        v33 = asuint((asfloat(v47) * asfloat(v48))); // 4830
        v30 = asuint(sqrt(asfloat(v40))); // 4834
        v40 = asuint((asfloat(v28) * asfloat(v27))); // 4838
        v28 = vcc ? v39 : v34; // 483c
        v27 = 0x3f800000u; // 4840
        v29 = asuint(mad(asfloat(v44), asfloat(v48), (-asfloat(v40)))); // 4844
        v44 = asuint((asfloat(v44) * asfloat(v48))); // 484c
        v30 = asuint((1.0f / asfloat(v30))); // 4850
        v39 = asuint((asfloat(v29) * asfloat(v35))); // 4854
        v29 = vcc ? v41 : v26; // 4858
        v41 = asuint((asfloat(v45) * asfloat(v43))); // 485c
        v45 = asuint((asfloat(v45) * asfloat(v39))); // 4860
        v10 = asuint(mad(asfloat(v41), asfloat(v30), asfloat(v10))); // 4864
        v41 = asuint(mad(asfloat(v49), asfloat(v30), asfloat(v4))); // 4868
        v40 = asuint(mad(asfloat(v45), asfloat(v30), asfloat(v40))); // 4870
        v30 = 0xffffffffu; // 4874
        if (0x1u == v46)
        {
            v27 = asuint((asfloat(v44) - asfloat(v40))); // 487c
            v30 = asuint((asfloat(v40) - asfloat(v27))); // 4880
            v27 = asuint(max(abs(asfloat(v27)), asfloat(v30))); // 4884
            v30 = 0x0u; // 488c
        }
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v10))); // 489c
        v46 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v41))); // 48a4
        v47 = 0x20u & v31; // 48ac
        v45 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v40))); // 48b0
        m24 = true; // 48b8
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 48c0
        s1 = 0xc00000u; // 48c8
        s2 = 0x14000000u; // 48d0
        s3 = 0x0u; // 48d4
        s32 = s0 << 0x5u; // 48dc
        s0 = 0x1b6u; // 48e0
        h8 = s32; // 48e4
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v44), asfloat(v46)), 0.0f).x); // 48f0
        vcc = (0.0f > asfloat(v44)); // 4900
        v46 = 0x7fffffffu & v44; // 4904
        v44 = vcc ? v26 : v29; // 490c
        g8t = (0x0u == v47);
        g8f = !((0x0u == v47));
    }
    if (g8t)
    {
        m26 = true; // 4918
        if (0xffffffffu == v30)
        {
            v32 = asuint((1.0f - asfloat(v46))); // 492c
            v33 = vcc ? v28 : v34; // 4930
            v47 = asuint((1.0f - asfloat(v45))); // 4934
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 493c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 493c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 493c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 493c
            m2 = true; // 4944
            v32 = asuint((asfloat(s23) + asfloat(v32))); // 494c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4950
            v33 = asuint((asfloat(v33) * asfloat(v32))); // 4954
            v32 = 0x3f800000u; // 4958
            if (asfloat(v47) < asfloat(v33))
            {
                m0 = (asfloat(v46) < asfloat(v45)); // 4960
                v32 = m0 ? 0x0u : 0xbf800000u; // 4968
                v32 = asuint(mad(asfloat(v44), asfloat(v32), 1.0f)); // 4970
            }
            else
            {
                m0 = false; // 4960
            }
            m0 = false; // 4990
        }
        else
        {
            v32 = asuint((asfloat(v45) - asfloat(v46))); // 4980
            v33 = asuint((asfloat(v35) * asfloat(v27))); // 4984
            v44 = asuint((1.0f - asfloat(v44))); // 4988
            v32 = asuint(mad(asfloat(v35), asfloat(v27), asfloat(v32))); // 498c
            m0 = (abs(asfloat(v32)) < asfloat(v33)); // 4990
            v32 = m0 ? v44 : 0x3f800000u; // 4998
        }
        h8 = s32; // 49a4
        v33 = asuint((asfloat(v43) + asfloat(v10))); // 49ac
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 49b0
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 49b4
        v44 = asuint((asfloat(v25) * asfloat(v42))); // 49b8
        s0 = 0x1b6u; // 49bc
        s1 = 0xc00000u; // 49c0
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v33))); // 49c8
        s2 = 0x14000000u; // 49d0
        v42 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 49d4
        s3 = 0x0u; // 49dc
        v40 = asuint((asfloat(v39) + asfloat(v40))); // 49e0
        v45 = asuint((asfloat(v25) * asfloat(v39))); // 49e4
        v39 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 49e8
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 49f4
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 4a00
        m2 = true; // 4a04
        m0 = (0.0f > asfloat(v42)); // 4a0c
        v42 = 0x7fffffffu & v42; // 4a14
        v35 = m0 ? v26 : v29; // 4a1c
        if (0xffffffffu == v30)
        {
            v46 = asuint((1.0f - asfloat(v42))); // 4a34
            v47 = m0 ? v28 : v34; // 4a38
            v48 = asuint((1.0f - asfloat(v39))); // 4a40
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4a48
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4a48
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4a48
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4a48
            m8 = true; // 4a54
            v46 = asuint((asfloat(s23) + asfloat(v46))); // 4a58
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 4a5c
            v47 = asuint((asfloat(v47) * asfloat(v46))); // 4a60
            v46 = 0x3f800000u; // 4a64
            if (asfloat(v48) < asfloat(v47))
            {
                m0 = (asfloat(v42) < asfloat(v39)); // 4a6c
                v39 = m0 ? 0x0u : 0xbf800000u; // 4a74
                v46 = asuint(mad(asfloat(v35), asfloat(v39), 1.0f)); // 4a7c
            }
            else
            {
                m0 = false; // 4a6c
            }
            m0 = false; // 4a9c
        }
        else
        {
            v39 = asuint((asfloat(v39) - asfloat(v42))); // 4a8c
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 4a90
            v35 = asuint((1.0f - asfloat(v35))); // 4a94
            v39 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v39))); // 4a98
            m0 = (abs(asfloat(v39)) < asfloat(v42)); // 4a9c
            v46 = m0 ? v35 : 0x3f800000u; // 4aa4
        }
        h8 = s32; // 4ab0
        v39 = asuint((asfloat(v44) + asfloat(v41))); // 4ab8
        v44 = asuint((asfloat(v25) * asfloat(v44))); // 4abc
        v35 = asuint((asfloat(v43) + asfloat(v33))); // 4ac0
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 4ac4
        s0 = 0x1b6u; // 4ac8
        s1 = 0xc00000u; // 4acc
        v41 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v39))); // 4ad4
        s2 = 0x14000000u; // 4adc
        v33 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // 4ae0
        s3 = 0x0u; // 4ae8
        v40 = asuint((asfloat(v45) + asfloat(v40))); // 4aec
        v45 = asuint((asfloat(v25) * asfloat(v45))); // 4af0
        v41 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v41)), 0.0f).x); // 4af8
        v33 = asuint((asfloat(v32) * asfloat(v46))); // 4b04
        v46 = asuint((asfloat(v25) * asfloat(v10))); // 4b08
        v32 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 4b0c
        m2 = true; // 4b14
        m0 = (0.0f > asfloat(v41)); // 4b1c
        v41 = 0x7fffffffu & v41; // 4b24
        v10 = m0 ? v26 : v29; // 4b2c
        if (0xffffffffu == v30)
        {
            v43 = asuint((1.0f - asfloat(v41))); // 4b44
            v47 = m0 ? v28 : v34; // 4b48
            v48 = asuint((1.0f - asfloat(v32))); // 4b50
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4b58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4b58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4b58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4b58
            m8 = true; // 4b64
            v43 = asuint((asfloat(s23) + asfloat(v43))); // 4b68
            v49 = asuint((asfloat(s23) + asfloat(v48))); // 4b6c
            v48 = 0x3f800000u; // 4b70
            v43 = asuint((asfloat(v47) * asfloat(v43))); // 4b74
            if (asfloat(v49) < asfloat(v43))
            {
                m0 = (asfloat(v41) < asfloat(v32)); // 4b7c
                v32 = m0 ? 0x0u : 0xbf800000u; // 4b84
                v48 = asuint(mad(asfloat(v10), asfloat(v32), 1.0f)); // 4b8c
            }
            else
            {
                m0 = false; // 4b7c
            }
            m0 = false; // 4bac
        }
        else
        {
            v32 = asuint((asfloat(v32) - asfloat(v41))); // 4b9c
            v41 = asuint((asfloat(v46) * asfloat(v27))); // 4ba0
            v10 = asuint((1.0f - asfloat(v10))); // 4ba4
            v32 = asuint((asfloat(v46) * asfloat(v27) + asfloat(v32))); // 4ba8
            m0 = (abs(asfloat(v32)) < asfloat(v41)); // 4bac
            v48 = m0 ? v10 : 0x3f800000u; // 4bb4
        }
        h8 = s32; // 4bc0
        v47 = asuint((asfloat(v44) + asfloat(v39))); // 4bc8
        v41 = asuint((asfloat(v42) + asfloat(v35))); // 4bcc
        v43 = asuint((asfloat(v25) * asfloat(v42))); // 4bd0
        v42 = asuint((asfloat(v25) * asfloat(v44))); // 4bd4
        s0 = 0x1b6u; // 4bd8
        s1 = 0xc00000u; // 4bdc
        s2 = 0x14000000u; // 4be4
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v41))); // 4be8
        v32 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v47))); // 4bf0
        s3 = 0x0u; // 4bf8
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 4bfc
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v32)), 0.0f).x); // 4c04
        v32 = asuint((asfloat(v45) + asfloat(v40))); // 4c10
        v10 = asuint((asfloat(v33) * asfloat(v48))); // 4c14
        v40 = asuint((asfloat(v25) * asfloat(v46))); // 4c18
        m2 = true; // 4c1c
        v45 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v32))); // 4c20
        m0 = (0.0f > asfloat(v35)); // 4c2c
        v35 = 0x7fffffffu & v35; // 4c34
        v33 = m0 ? v26 : v29; // 4c3c
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v35))); // 4c54
            v46 = m0 ? v28 : v34; // 4c58
            v48 = asuint((1.0f - asfloat(v45))); // 4c60
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4c68
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4c68
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4c68
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4c68
            m8 = true; // 4c74
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 4c78
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 4c7c
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 4c80
            v44 = 0x3f800000u; // 4c84
            if (asfloat(v48) < asfloat(v46))
            {
                m0 = (asfloat(v35) < asfloat(v45)); // 4c8c
                v35 = m0 ? 0x0u : 0xbf800000u; // 4c94
                v44 = asuint(mad(asfloat(v33), asfloat(v35), 1.0f)); // 4c9c
            }
            else
            {
                m0 = false; // 4c8c
            }
            m0 = false; // 4cbc
        }
        else
        {
            v35 = asuint((asfloat(v45) - asfloat(v35))); // 4cac
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 4cb0
            v33 = asuint((1.0f - asfloat(v33))); // 4cb4
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 4cb8
            m0 = (abs(asfloat(v35)) < asfloat(v44)); // 4cbc
            v44 = m0 ? v33 : 0x3f800000u; // 4cc4
        }
        h8 = s32; // 4cd0
        v35 = asuint((asfloat(v25) * asfloat(v42))); // 4cd8
        v42 = asuint((asfloat(v42) + asfloat(v47))); // 4cdc
        v33 = asuint((asfloat(v25) * asfloat(v43))); // 4ce0
        v41 = asuint((asfloat(v43) + asfloat(v41))); // 4ce4
        s3 = 0x0u; // 4ce8
        s2 = 0x14000000u; // 4cec
        v45 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v42))); // 4cf0
        s1 = 0xc00000u; // 4cf8
        v43 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 4d00
        s0 = 0x1b6u; // 4d08
        v31 = 0x10u & v31; // 4d0c
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 4d10
        m26 = true; // 4d14
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v43), asfloat(v45)), 0.0f).x); // 4d1c
        m0 = (0x0u == v31); // 4d28
        v31 = asuint((asfloat(v25) * asfloat(v39))); // 4d30
        v43 = asuint((asfloat(v39) + asfloat(v32))); // 4d34
        v39 = asuint((asfloat(v10) * asfloat(v44))); // 4d38
        v32 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v43))); // 4d3c
        m2 = (0.0f > asfloat(v45)); // 4d48
        v45 = 0x7fffffffu & v45; // 4d50
        m8 = (m0 || m2); // 4d58
        v46 = m8 ? 0x3f800000u : 0x0u; // 4d5c
        v46 = asuint((asfloat(v29) * asfloat(v46))); // 4d64
        v10 = m2 ? v26 : v46; // 4d68
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 4d80
            v46 = m2 ? v28 : v34; // 4d84
            v47 = asuint((1.0f - asfloat(v32))); // 4d8c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4d94
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4d94
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4d94
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4d94
            m8 = true; // 4da0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 4da4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4da8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 4dac
            v44 = 0x3f800000u; // 4db0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v32)); // 4db8
                v32 = m2 ? 0x0u : 0xbf800000u; // 4dc0
                v44 = asuint(mad(asfloat(v32), asfloat(v10), 1.0f)); // 4dc8
            }
            else
            {
                m2 = false; // 4db8
            }
            m2 = false; // 4de8
        }
        else
        {
            v32 = asuint((asfloat(v32) - asfloat(v45))); // 4dd8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 4ddc
            v10 = asuint((1.0f - asfloat(v10))); // 4de0
            v32 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v32))); // 4de4
            m2 = (abs(asfloat(v32)) < asfloat(v44)); // 4de8
            v44 = m2 ? v10 : 0x3f800000u; // 4df0
        }
        h8 = s32; // 4dfc
        v32 = asuint((asfloat(v25) * asfloat(v35))); // 4e04
        v42 = asuint((asfloat(v35) + asfloat(v42))); // 4e08
        v10 = asuint((asfloat(v25) * asfloat(v33))); // 4e0c
        v41 = asuint((asfloat(v33) + asfloat(v41))); // 4e10
        s19 = 0x0u; // 4e14
        s18 = 0x14000000u; // 4e18
        v35 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v42))); // 4e1c
        s17 = 0xc00000u; // 4e24
        v33 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 4e2c
        s16 = 0x1b6u; // 4e34
        v43 = asuint((asfloat(v31) + asfloat(v43))); // 4e38
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 4e3c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 4e40
        m26 = true; // 4e44
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v35)), 0.0f).x); // 4e4c
        v33 = asuint((asfloat(v25) * asfloat(v31))); // 4e58
        m2 = (0.0f > asfloat(v45)); // 4e60
        v45 = 0x7fffffffu & v45; // 4e68
        m8 = (m0 || m2); // 4e70
        v35 = m8 ? 0x3f800000u : 0x0u; // 4e74
        v31 = asuint((asfloat(v29) * asfloat(v35))); // 4e7c
        v35 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 4e80
        v31 = m2 ? v26 : v31; // 4e88
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 4ea0
            v46 = m2 ? v28 : v34; // 4ea4
            v47 = asuint((1.0f - asfloat(v35))); // 4eac
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4eb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4eb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4eb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4eb4
            m8 = true; // 4ec0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 4ec4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4ec8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 4ecc
            v44 = 0x3f800000u; // 4ed0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v35)); // 4ed8
                v35 = m2 ? 0x0u : 0xbf800000u; // 4ee0
                v44 = asuint(mad(asfloat(v35), asfloat(v31), 1.0f)); // 4ee8
            }
            else
            {
                m2 = false; // 4ed8
            }
            m2 = false; // 4f08
        }
        else
        {
            v35 = asuint((asfloat(v35) - asfloat(v45))); // 4ef8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 4efc
            v31 = asuint((1.0f - asfloat(v31))); // 4f00
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 4f04
            m2 = (abs(asfloat(v35)) < asfloat(v44)); // 4f08
            v44 = m2 ? v31 : 0x3f800000u; // 4f10
        }
        h8 = s32; // 4f1c
        v35 = asuint((asfloat(v25) * asfloat(v32))); // 4f24
        v32 = asuint((asfloat(v32) + asfloat(v42))); // 4f28
        v31 = asuint((asfloat(v25) * asfloat(v10))); // 4f2c
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 4f30
        s19 = 0x0u; // 4f34
        s18 = 0x14000000u; // 4f38
        v42 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v32))); // 4f3c
        s17 = 0xc00000u; // 4f44
        v10 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v41))); // 4f4c
        s16 = 0x1b6u; // 4f54
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 4f58
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 4f5c
        m26 = true; // 4f60
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 4f68
        v10 = asuint((asfloat(v25) * asfloat(v33))); // 4f74
        v42 = asuint((asfloat(v33) + asfloat(v43))); // 4f78
        v43 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 4f7c
        m2 = (0.0f > asfloat(v45)); // 4f88
        v45 = 0x7fffffffu & v45; // 4f90
        m8 = (m0 || m2); // 4f98
        v46 = m8 ? 0x3f800000u : 0x0u; // 4f9c
        v33 = asuint((asfloat(v29) * asfloat(v46))); // 4fa4
        v33 = m2 ? v26 : v33; // 4fa8
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 4fc0
            v46 = m2 ? v28 : v34; // 4fc4
            v47 = asuint((1.0f - asfloat(v43))); // 4fcc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4fd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4fd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4fd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4fd4
            m8 = true; // 4fe0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 4fe4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4fe8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 4fec
            v44 = 0x3f800000u; // 4ff0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v43)); // 4ff8
                v43 = m2 ? 0x0u : 0xbf800000u; // 5000
                v44 = asuint(mad(asfloat(v43), asfloat(v33), 1.0f)); // 5008
            }
            else
            {
                m2 = false; // 4ff8
            }
            m2 = false; // 5028
        }
        else
        {
            v43 = asuint((asfloat(v43) - asfloat(v45))); // 5018
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 501c
            v33 = asuint((1.0f - asfloat(v33))); // 5020
            v43 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v43))); // 5024
            m2 = (abs(asfloat(v43)) < asfloat(v44)); // 5028
            v44 = m2 ? v33 : 0x3f800000u; // 5030
        }
        h8 = s32; // 503c
        v43 = asuint((asfloat(v35) + asfloat(v32))); // 5044
        v33 = asuint((asfloat(v25) * asfloat(v35))); // 5048
        v32 = asuint((asfloat(v25) * asfloat(v31))); // 504c
        v41 = asuint((asfloat(v31) + asfloat(v41))); // 5050
        s19 = 0x0u; // 5054
        s18 = 0x14000000u; // 5058
        v35 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 505c
        s17 = 0xc00000u; // 5064
        v31 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v41))); // 506c
        s16 = 0x1b6u; // 5074
        v42 = asuint((asfloat(v10) + asfloat(v42))); // 5078
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 507c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 5080
        m26 = true; // 5084
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v35)), 0.0f).x); // 508c
        v31 = asuint((asfloat(v25) * asfloat(v10))); // 5098
        v10 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v42))); // 509c
        m2 = (0.0f > asfloat(v35)); // 50a8
        m8 = (m0 || m2); // 50b0
        v45 = m8 ? 0x3f800000u : 0x0u; // 50b4
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 50bc
        v45 = 0x7fffffffu & v35; // 50c0
        v35 = m2 ? v26 : v46; // 50c8
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 50e0
            v46 = m2 ? v28 : v34; // 50e4
            v47 = asuint((1.0f - asfloat(v10))); // 50ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 50f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 50f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 50f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 50f4
            m8 = true; // 5100
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 5104
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 5108
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 510c
            v44 = 0x3f800000u; // 5110
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v10)); // 5118
                v10 = m2 ? 0x0u : 0xbf800000u; // 5120
                v44 = asuint(mad(asfloat(v10), asfloat(v35), 1.0f)); // 5128
            }
            else
            {
                m2 = false; // 5118
            }
            m2 = false; // 5148
        }
        else
        {
            v10 = asuint((asfloat(v10) - asfloat(v45))); // 5138
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 513c
            v35 = asuint((1.0f - asfloat(v35))); // 5140
            v10 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v10))); // 5144
            m2 = (abs(asfloat(v10)) < asfloat(v44)); // 5148
            v44 = m2 ? v35 : 0x3f800000u; // 5150
        }
        h8 = s32; // 515c
        v35 = asuint((asfloat(v25) * asfloat(v33))); // 5164
        v43 = asuint((asfloat(v33) + asfloat(v43))); // 5168
        v10 = asuint((asfloat(v25) * asfloat(v32))); // 516c
        v41 = asuint((asfloat(v32) + asfloat(v41))); // 5170
        s19 = 0x0u; // 5174
        s18 = 0x14000000u; // 5178
        v33 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 517c
        s17 = 0xc00000u; // 5184
        v32 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 518c
        s16 = 0x1b6u; // 5194
        v42 = asuint((asfloat(v31) + asfloat(v42))); // 5198
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 519c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 51a0
        m26 = true; // 51a4
        v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v33)), 0.0f).x); // 51ac
        v32 = asuint((asfloat(v25) * asfloat(v31))); // 51b8
        v31 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v42))); // 51bc
        m2 = (0.0f > asfloat(v33)); // 51c8
        m8 = (m0 || m2); // 51d0
        v45 = m8 ? 0x3f800000u : 0x0u; // 51d4
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 51dc
        v45 = 0x7fffffffu & v33; // 51e0
        v33 = m2 ? v26 : v46; // 51e8
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 5200
            v46 = m2 ? v28 : v34; // 5204
            v47 = asuint((1.0f - asfloat(v31))); // 520c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5214
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5214
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5214
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5214
            m8 = true; // 5220
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 5224
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 5228
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 522c
            v44 = 0x3f800000u; // 5230
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v31)); // 5238
                v31 = m2 ? 0x0u : 0xbf800000u; // 5240
                v44 = asuint(mad(asfloat(v31), asfloat(v33), 1.0f)); // 5248
            }
            else
            {
                m2 = false; // 5238
            }
            m2 = false; // 5268
        }
        else
        {
            v31 = asuint((asfloat(v31) - asfloat(v45))); // 5258
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 525c
            v33 = asuint((1.0f - asfloat(v33))); // 5260
            v31 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v31))); // 5264
            m2 = (abs(asfloat(v31)) < asfloat(v44)); // 5268
            v44 = m2 ? v33 : 0x3f800000u; // 5270
        }
        h8 = s32; // 527c
        v33 = asuint((asfloat(v25) * asfloat(v35))); // 5284
        v43 = asuint((asfloat(v35) + asfloat(v43))); // 5288
        v31 = asuint((asfloat(v25) * asfloat(v10))); // 528c
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 5290
        s19 = 0x0u; // 5294
        s18 = 0x14000000u; // 5298
        v35 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 529c
        s17 = 0xc00000u; // 52a4
        v10 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v41))); // 52ac
        s16 = 0x1b6u; // 52b4
        v42 = asuint((asfloat(v32) + asfloat(v42))); // 52b8
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 52bc
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 52c0
        m26 = true; // 52c4
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v35)), 0.0f).x); // 52cc
        v10 = asuint((asfloat(v25) * asfloat(v32))); // 52d8
        v32 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 52dc
        m2 = (0.0f > asfloat(v35)); // 52e8
        m8 = (m0 || m2); // 52f0
        v45 = m8 ? 0x3f800000u : 0x0u; // 52f4
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 52fc
        v45 = 0x7fffffffu & v35; // 5300
        v35 = m2 ? v26 : v46; // 5308
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 5320
            v46 = m2 ? v28 : v34; // 5324
            v47 = asuint((1.0f - asfloat(v32))); // 532c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5334
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5334
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5334
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5334
            m8 = true; // 5340
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 5344
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 5348
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 534c
            v44 = 0x3f800000u; // 5350
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v32)); // 5358
                v32 = m2 ? 0x0u : 0xbf800000u; // 5360
                v44 = asuint(mad(asfloat(v32), asfloat(v35), 1.0f)); // 5368
            }
            else
            {
                m2 = false; // 5358
            }
            m2 = false; // 5388
        }
        else
        {
            v32 = asuint((asfloat(v32) - asfloat(v45))); // 5378
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 537c
            v35 = asuint((1.0f - asfloat(v35))); // 5380
            v32 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v32))); // 5384
            m2 = (abs(asfloat(v32)) < asfloat(v44)); // 5388
            v44 = m2 ? v35 : 0x3f800000u; // 5390
        }
        h8 = s32; // 539c
        v35 = asuint((asfloat(v25) * asfloat(v33))); // 53a4
        v43 = asuint((asfloat(v33) + asfloat(v43))); // 53a8
        v33 = asuint((asfloat(v31) + asfloat(v41))); // 53ac
        v32 = asuint((asfloat(v25) * asfloat(v31))); // 53b0
        s19 = 0x0u; // 53b4
        s18 = 0x14000000u; // 53b8
        v41 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 53bc
        s17 = 0xc00000u; // 53c4
        v31 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v33))); // 53cc
        s16 = 0x1b6u; // 53d4
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 53d8
        m26 = true; // 53dc
        v46 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v41)), 0.0f).x); // 53e4
        v31 = asuint((asfloat(v25) * asfloat(v10))); // 53f0
        v41 = asuint((asfloat(v10) + asfloat(v42))); // 53f4
        v10 = asuint((asfloat(v25) * asfloat(v40))); // 53f8
        m2 = (0.0f > asfloat(v46)); // 5400
        v44 = 0x7fffffffu & v46; // 5408
        m8 = (m0 || m2); // 5410
        v45 = m8 ? 0x3f800000u : 0x0u; // 5414
        v42 = asuint((asfloat(v29) * asfloat(v45))); // 541c
        v45 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v41))); // 5420
        v42 = m2 ? v26 : v42; // 5428
        if (0xffffffffu == v30)
        {
            v40 = asuint((1.0f - asfloat(v44))); // 5440
            v46 = m2 ? v28 : v34; // 5444
            v47 = asuint((1.0f - asfloat(v45))); // 544c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5454
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5454
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5454
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5454
            m8 = true; // 5460
            v40 = asuint((asfloat(s23) + asfloat(v40))); // 5464
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 5468
            v46 = asuint((asfloat(v46) * asfloat(v40))); // 546c
            v40 = 0x3f800000u; // 5470
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v44) < asfloat(v45)); // 5478
                v40 = m2 ? 0x0u : 0xbf800000u; // 5480
                v40 = asuint(mad(asfloat(v40), asfloat(v42), 1.0f)); // 5488
            }
            else
            {
                m2 = false; // 5478
            }
            m2 = false; // 54a8
        }
        else
        {
            v40 = asuint((asfloat(v45) - asfloat(v44))); // 5498
            v44 = asuint((asfloat(v10) * asfloat(v27))); // 549c
            v42 = asuint((1.0f - asfloat(v42))); // 54a0
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // 54a4
            m2 = (abs(asfloat(v40)) < asfloat(v44)); // 54a8
            v40 = m2 ? v42 : 0x3f800000u; // 54b0
        }
        h8 = s32; // 54bc
        v42 = asuint((asfloat(v25) * asfloat(v35))); // 54c4
        v35 = asuint((asfloat(v35) + asfloat(v43))); // 54c8
        v43 = asuint((asfloat(v25) * asfloat(v32))); // 54cc
        v32 = asuint((asfloat(v32) + asfloat(v33))); // 54d0
        s19 = 0x0u; // 54d4
        s18 = 0x14000000u; // 54d8
        v35 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // 54dc
        s17 = 0xc00000u; // 54e0
        v32 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v32))); // 54e8
        s16 = 0x1b6u; // 54ec
        m26 = true; // 54f0
        v32 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v35)), 0.0f).x); // 54f8
        v35 = asuint((asfloat(v25) * asfloat(v31))); // 5504
        v31 = asuint((asfloat(v31) + asfloat(v41))); // 5508
        v31 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v31))); // 550c
        m2 = (0.0f > asfloat(v32)); // 5514
        v32 = 0x7fffffffu & v32; // 551c
        m0 = (m0 || m2); // 5524
        v33 = m0 ? 0x3f800000u : 0x0u; // 5528
        v33 = asuint((asfloat(v29) * asfloat(v33))); // 5530
        v29 = asuint((asfloat(v39) * asfloat(v40))); // 5534
        v26 = m2 ? v26 : v33; // 5538
        if (0xffffffffu == v30)
        {
            v10 = asuint((1.0f - asfloat(v32))); // 5550
            v28 = m2 ? v28 : v34; // 5554
            v30 = asuint((1.0f - asfloat(v31))); // 555c
            m2 = true; // 5560
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5568
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5568
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5568
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5568
            v10 = asuint((asfloat(s23) + asfloat(v10))); // 5574
            v30 = asuint((asfloat(s23) + asfloat(v30))); // 5578
            v28 = asuint((asfloat(v28) * asfloat(v10))); // 557c
            v10 = 0x3f800000u; // 5580
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v32) < asfloat(v31)); // 5588
                v10 = m0 ? 0x0u : 0xbf800000u; // 5590
                v10 = asuint(mad(asfloat(v10), asfloat(v26), 1.0f)); // 5598
            }
            else
            {
                m0 = false; // 5588
            }
            m0 = false; // 55bc
        }
        else
        {
            v10 = asuint((asfloat(v25) * asfloat(v10))); // 55a8
            v25 = asuint((asfloat(v31) - asfloat(v32))); // 55ac
            v28 = asuint((asfloat(v10) * asfloat(v27))); // 55b0
            v25 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v25))); // 55b4
            v10 = asuint((1.0f - asfloat(v26))); // 55b8
            m0 = (abs(asfloat(v25)) < asfloat(v28)); // 55bc
            v10 = m0 ? v10 : 0x3f800000u; // 55c4
        }
        v32 = asuint((asfloat(v29) * asfloat(v10))); // 55d0
    }
    if (g8f)
    {
        m26 = true; // 55dc
        if (0xffffffffu == v30)
        {
            v31 = asuint((1.0f - asfloat(v46))); // 55f0
            v47 = vcc ? v28 : v34; // 55f4
            v48 = asuint((1.0f - asfloat(v45))); // 55f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5600
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5600
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5600
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5600
            m0 = true; // 5608
            v31 = asuint((asfloat(s23) + asfloat(v31))); // 5610
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 5614
            v47 = asuint((asfloat(v47) * asfloat(v31))); // 5618
            v31 = 0x3f800000u; // 561c
            if (asfloat(v48) < asfloat(v47))
            {
                vcc = (asfloat(v46) < asfloat(v45)); // 5624
                v31 = vcc ? 0x0u : 0xbf800000u; // 5628
                v31 = asuint(mad(asfloat(v44), asfloat(v31), 1.0f)); // 5630
            }
            else
            {
                vcc = false; // 5624
            }
            vcc = false; // 5650
        }
        else
        {
            v31 = asuint((asfloat(v45) - asfloat(v46))); // 5640
            v45 = asuint((asfloat(v35) * asfloat(v27))); // 5644
            v44 = asuint((1.0f - asfloat(v44))); // 5648
            v31 = asuint((asfloat(v35) * asfloat(v27) + asfloat(v31))); // 564c
            vcc = (abs(asfloat(v31)) < asfloat(v45)); // 5650
            v31 = vcc ? v44 : 0x3f800000u; // 5658
        }
        h8 = s32; // 5660
        v44 = asuint((asfloat(v43) + asfloat(v10))); // 5668
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 566c
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 5670
        v46 = asuint((asfloat(v25) * asfloat(v42))); // 5674
        s0 = 0x1b6u; // 5678
        s1 = 0xc00000u; // 567c
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v44))); // 5684
        s2 = 0x14000000u; // 568c
        v42 = asuint(mad(asfloat(v38), asfloat(v46), asfloat(v41))); // 5690
        s3 = 0x0u; // 5698
        v45 = asuint((asfloat(v39) + asfloat(v40))); // 569c
        v39 = asuint((asfloat(v25) * asfloat(v39))); // 56a0
        m26 = true; // 56a4
        v40 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v45))); // 56a8
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 56b4
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 56c0
        vcc = (0.0f > asfloat(v42)); // 56c8
        v42 = 0x7fffffffu & v42; // 56cc
        v35 = vcc ? v26 : v29; // 56d4
        if (0xffffffffu == v30)
        {
            v47 = asuint((1.0f - asfloat(v42))); // 56e8
            v48 = vcc ? v28 : v34; // 56ec
            v49 = asuint((1.0f - asfloat(v40))); // 56f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 56f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 56f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 56f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 56f8
            m0 = true; // 5700
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 5708
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 570c
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 5710
            v47 = 0x3f800000u; // 5714
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v42) < asfloat(v40)); // 571c
                v40 = vcc ? 0x0u : 0xbf800000u; // 5720
                v47 = asuint(mad(asfloat(v35), asfloat(v40), 1.0f)); // 5728
            }
            else
            {
                vcc = false; // 571c
            }
            vcc = false; // 5748
        }
        else
        {
            v40 = asuint((asfloat(v40) - asfloat(v42))); // 5738
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 573c
            v35 = asuint((1.0f - asfloat(v35))); // 5740
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // 5744
            vcc = (abs(asfloat(v40)) < asfloat(v42)); // 5748
            v47 = vcc ? v35 : 0x3f800000u; // 5750
        }
        h8 = s32; // 5758
        v35 = asuint((asfloat(v43) + asfloat(v44))); // 5760
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 5764
        v40 = asuint((asfloat(v46) + asfloat(v41))); // 5768
        v43 = asuint((asfloat(v25) * asfloat(v46))); // 576c
        s0 = 0x1b6u; // 5770
        s1 = 0xc00000u; // 5774
        v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // 577c
        s2 = 0x14000000u; // 5784
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // 5788
        s3 = 0x0u; // 5790
        m26 = true; // 5794
        v46 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v41), asfloat(v44)), 0.0f).x); // 579c
        v41 = asuint((asfloat(v39) + asfloat(v45))); // 57a8
        v44 = asuint((asfloat(v25) * asfloat(v39))); // 57ac
        v39 = asuint((asfloat(v31) * asfloat(v47))); // 57b0
        v45 = asuint((asfloat(v25) * asfloat(v10))); // 57b4
        v31 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 57b8
        vcc = (0.0f > asfloat(v46)); // 57c4
        v46 = 0x7fffffffu & v46; // 57c8
        v10 = vcc ? v26 : v29; // 57d0
        if (0xffffffffu == v30)
        {
            v47 = asuint((1.0f - asfloat(v46))); // 57e4
            v48 = vcc ? v28 : v34; // 57e8
            v49 = asuint((1.0f - asfloat(v31))); // 57ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 57f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 57f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 57f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 57f4
            m0 = true; // 57fc
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 5804
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 5808
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 580c
            v47 = 0x3f800000u; // 5810
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v46) < asfloat(v31)); // 5818
                v31 = vcc ? 0x0u : 0xbf800000u; // 581c
                v47 = asuint(mad(asfloat(v10), asfloat(v31), 1.0f)); // 5824
            }
            else
            {
                vcc = false; // 5818
            }
            vcc = false; // 5844
        }
        else
        {
            v31 = asuint((asfloat(v31) - asfloat(v46))); // 5834
            v46 = asuint((asfloat(v45) * asfloat(v27))); // 5838
            v10 = asuint((1.0f - asfloat(v10))); // 583c
            v31 = asuint((asfloat(v45) * asfloat(v27) + asfloat(v31))); // 5840
            vcc = (abs(asfloat(v31)) < asfloat(v46)); // 5844
            v47 = vcc ? v10 : 0x3f800000u; // 584c
        }
        h8 = s32; // 5854
        v46 = asuint((asfloat(v42) + asfloat(v35))); // 585c
        v10 = asuint((asfloat(v25) * asfloat(v42))); // 5860
        v40 = asuint((asfloat(v43) + asfloat(v40))); // 5864
        v31 = asuint((asfloat(v25) * asfloat(v43))); // 5868
        s0 = 0x1b6u; // 586c
        s1 = 0xc00000u; // 5870
        v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v46))); // 5878
        s2 = 0x14000000u; // 5880
        v42 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v40))); // 5884
        s3 = 0x0u; // 588c
        v43 = asuint((asfloat(v39) * asfloat(v47))); // 5890
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 5894
        m26 = true; // 5898
        v48 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v42)), 0.0f).x); // 58a0
        v42 = asuint((asfloat(v44) + asfloat(v41))); // 58ac
        v35 = asuint((asfloat(v25) * asfloat(v44))); // 58b0
        v44 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v42))); // 58b4
        vcc = (0.0f > asfloat(v48)); // 58c0
        v47 = 0x7fffffffu & v48; // 58c4
        v41 = vcc ? v26 : v29; // 58cc
        if (0xffffffffu == v30)
        {
            v45 = asuint((1.0f - asfloat(v47))); // 58e0
            v48 = vcc ? v28 : v34; // 58e4
            v49 = asuint((1.0f - asfloat(v44))); // 58e8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 58f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 58f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 58f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 58f0
            m0 = true; // 58f8
            v45 = asuint((asfloat(s23) + asfloat(v45))); // 5900
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 5904
            v48 = asuint((asfloat(v48) * asfloat(v45))); // 5908
            v45 = 0x3f800000u; // 590c
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v47) < asfloat(v44)); // 5914
                v44 = vcc ? 0x0u : 0xbf800000u; // 5918
                v45 = asuint(mad(asfloat(v41), asfloat(v44), 1.0f)); // 5920
            }
            else
            {
                vcc = false; // 5914
            }
            vcc = false; // 5940
        }
        else
        {
            v44 = asuint((asfloat(v44) - asfloat(v47))); // 5930
            v45 = asuint((asfloat(v39) * asfloat(v27))); // 5934
            v41 = asuint((1.0f - asfloat(v41))); // 5938
            v44 = asuint((asfloat(v39) * asfloat(v27) + asfloat(v44))); // 593c
            vcc = (abs(asfloat(v44)) < asfloat(v45)); // 5940
            v45 = vcc ? v41 : 0x3f800000u; // 5948
        }
        v41 = asuint((asfloat(v10) + asfloat(v46))); // 5958
        v40 = asuint((asfloat(v31) + asfloat(v40))); // 595c
        s0 = 0x1b6u; // 5960
        s1 = 0xc00000u; // 5964
        s2 = 0x14000000u; // 596c
        v32 = asuint((asfloat(v32) - asfloat(v41))); // 5970
        v33 = asuint((asfloat(v33) - asfloat(v40))); // 5974
        s3 = 0x0u; // 5978
        v32 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v41))); // 597c
        v33 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v40))); // 5984
        v32 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v33)), 0.0f).x); // 5990
        vcc = (0.0f > asfloat(v32)); // 59a0
        v32 = asuint((asfloat(v43) * asfloat(v45))); // 59a4
    }
    // 59a8: whether some lane of the console wave has the bit
    if (g8f && vcc) wave_words[3u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g8f) scc = wave_words[3u + own * WORDS] != 0u;
    if (g8f)
    {
        if (scc)
        {
            v33 = asuint((asfloat(v35) + asfloat(v42))); // 59b0
            s33 = 0x4u; // 59b4
            [loop] for (;;)
            {
                h8 = s32; // 59b8
                v44 = asuint((asfloat(v25) * asfloat(v10))); // 59c0
                v43 = asuint((asfloat(v25) * asfloat(v31))); // 59c4
                s0 = 0x1b6u; // 59c8
                s1 = 0xc00000u; // 59cc
                s2 = 0x14000000u; // 59d4
                v10 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 59d8
                v31 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // 59e0
                s3 = 0x0u; // 59e8
                m26 = true; // 59ec
                v31 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v31)), 0.0f).x); // 59f4
                v10 = asuint((asfloat(v25) * asfloat(v35))); // 5a00
                v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v33))); // 5a04
                vcc = (0.0f > asfloat(v31)); // 5a10
                v42 = vcc ? 0x3f800000u : 0x0u; // 5a14
                v45 = asuint((asfloat(v29) * asfloat(v42))); // 5a1c
                v42 = asuint((asfloat(v25) * asfloat(v39))); // 5a20
                v39 = 0x7fffffffu & v31; // 5a24
                v31 = vcc ? v26 : v45; // 5a2c
                if (0xffffffffu == v30)
                {
                    v45 = asuint((1.0f - asfloat(v39))); // 5a40
                    v46 = vcc ? v28 : v34; // 5a44
                    v47 = asuint((1.0f - asfloat(v35))); // 5a48
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5a50
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5a50
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5a50
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5a50
                    m0 = true; // 5a58
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 5a60
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 5a64
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 5a68
                    v45 = 0x3f800000u; // 5a6c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v39) < asfloat(v35)); // 5a78
                        v35 = vcc ? 0x0u : 0xbf800000u; // 5a7c
                        v45 = asuint(mad(asfloat(v35), asfloat(v31), 1.0f)); // 5a84
                    }
                    else
                    {
                        vcc = false; // 5a78
                    }
                    vcc = false; // 5ab0
                }
                else
                {
                    v35 = asuint((asfloat(v35) - asfloat(v39))); // 5aa0
                    v39 = asuint((asfloat(v27) * asfloat(v42))); // 5aa4
                    v31 = asuint((1.0f - asfloat(v31))); // 5aa8
                    v35 = asuint((asfloat(v27) * asfloat(v42) + asfloat(v35))); // 5aac
                    vcc = (abs(asfloat(v35)) < asfloat(v39)); // 5ab0
                    v45 = vcc ? v31 : 0x3f800000u; // 5ab8
                }
                h8 = s32; // 5ac4
                v31 = asuint((asfloat(v44) + asfloat(v41))); // 5acc
                v35 = asuint((asfloat(v43) + asfloat(v40))); // 5ad0
                v40 = asuint((asfloat(v25) * asfloat(v43))); // 5ad4
                v41 = asuint((asfloat(v25) * asfloat(v44))); // 5ad8
                s0 = 0x1b6u; // 5adc
                s1 = 0xc00000u; // 5ae0
                s2 = 0x14000000u; // 5ae8
                v43 = asuint(mad(asfloat(v38), asfloat(v40), asfloat(v35))); // 5aec
                v39 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v31))); // 5af4
                s3 = 0x0u; // 5afc
                v33 = asuint((asfloat(v10) + asfloat(v33))); // 5b00
                m26 = true; // 5b04
                v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v39), asfloat(v43)), 0.0f).x); // 5b0c
                v39 = asuint((asfloat(v25) * asfloat(v10))); // 5b18
                v10 = asuint((asfloat(v32) * asfloat(v45))); // 5b1c
                v32 = asuint((asfloat(v25) * asfloat(v42))); // 5b20
                vcc = (0.0f > asfloat(v44)); // 5b28
                v45 = 0x7fffffffu & v44; // 5b2c
                v43 = vcc ? 0x3f800000u : 0x0u; // 5b34
                v46 = asuint((asfloat(v29) * asfloat(v43))); // 5b3c
                v43 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v33))); // 5b40
                v42 = vcc ? v26 : v46; // 5b48
                if (0xffffffffu == v30)
                {
                    v44 = asuint((1.0f - asfloat(v45))); // 5b60
                    v46 = vcc ? v28 : v34; // 5b64
                    v47 = asuint((1.0f - asfloat(v43))); // 5b68
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5b70
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5b70
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5b70
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5b70
                    m0 = true; // 5b78
                    v44 = asuint((asfloat(s23) + asfloat(v44))); // 5b80
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 5b84
                    v46 = asuint((asfloat(v46) * asfloat(v44))); // 5b88
                    v44 = 0x3f800000u; // 5b8c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v45) < asfloat(v43)); // 5b98
                        v43 = vcc ? 0x0u : 0xbf800000u; // 5b9c
                        v44 = asuint(mad(asfloat(v43), asfloat(v42), 1.0f)); // 5ba4
                    }
                    else
                    {
                        vcc = false; // 5b98
                    }
                    vcc = false; // 5bd0
                }
                else
                {
                    v43 = asuint((asfloat(v43) - asfloat(v45))); // 5bc0
                    v44 = asuint((asfloat(v27) * asfloat(v32))); // 5bc4
                    v42 = asuint((1.0f - asfloat(v42))); // 5bc8
                    v43 = asuint((asfloat(v27) * asfloat(v32) + asfloat(v43))); // 5bcc
                    vcc = (abs(asfloat(v43)) < asfloat(v44)); // 5bd0
                    v44 = vcc ? v42 : 0x3f800000u; // 5bd8
                }
                h8 = s32; // 5be4
                v31 = asuint((asfloat(v41) + asfloat(v31))); // 5bec
                v35 = asuint((asfloat(v40) + asfloat(v35))); // 5bf0
                v43 = asuint((asfloat(v25) * asfloat(v41))); // 5bf4
                v42 = asuint((asfloat(v25) * asfloat(v40))); // 5bf8
                s0 = 0x1b6u; // 5bfc
                s1 = 0xc00000u; // 5c00
                s2 = 0x14000000u; // 5c08
                v40 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v31))); // 5c0c
                v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // 5c14
                s3 = 0x0u; // 5c1c
                s33 = s33 + 0x1u; // 5c20
                m26 = true; // 5c24
                v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v40), asfloat(v41)), 0.0f).x); // 5c2c
                v40 = asuint((asfloat(v39) + asfloat(v33))); // 5c38
                v41 = asuint((asfloat(v25) * asfloat(v39))); // 5c3c
                v33 = asuint((asfloat(v10) * asfloat(v44))); // 5c40
                v39 = asuint((asfloat(v25) * asfloat(v32))); // 5c44
                v32 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v40))); // 5c48
                vcc = (0.0f > asfloat(v45)); // 5c54
                v44 = 0x7fffffffu & v45; // 5c58
                v46 = vcc ? 0x3f800000u : 0x0u; // 5c60
                v46 = asuint((asfloat(v29) * asfloat(v46))); // 5c68
                v10 = vcc ? v26 : v46; // 5c6c
                if (0xffffffffu == v30)
                {
                    v45 = asuint((1.0f - asfloat(v44))); // 5c80
                    v46 = vcc ? v28 : v34; // 5c84
                    v47 = asuint((1.0f - asfloat(v32))); // 5c88
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5c90
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5c90
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5c90
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5c90
                    m0 = true; // 5c98
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 5ca0
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 5ca4
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 5ca8
                    v45 = 0x3f800000u; // 5cac
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v44) < asfloat(v32)); // 5cb8
                        v32 = vcc ? 0x0u : 0xbf800000u; // 5cbc
                        v45 = asuint(mad(asfloat(v32), asfloat(v10), 1.0f)); // 5cc4
                    }
                    else
                    {
                        vcc = false; // 5cb8
                    }
                    vcc = false; // 5cf0
                }
                else
                {
                    v32 = asuint((asfloat(v32) - asfloat(v44))); // 5ce0
                    v44 = asuint((asfloat(v27) * asfloat(v39))); // 5ce4
                    v10 = asuint((1.0f - asfloat(v10))); // 5ce8
                    v32 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v32))); // 5cec
                    vcc = (abs(asfloat(v32)) < asfloat(v44)); // 5cf0
                    v45 = vcc ? v10 : 0x3f800000u; // 5cf8
                }
                h8 = s32; // 5d04
                v32 = asuint((asfloat(v43) + asfloat(v31))); // 5d0c
                v44 = asuint((asfloat(v42) + asfloat(v35))); // 5d10
                v31 = asuint((asfloat(v25) * asfloat(v42))); // 5d14
                v10 = asuint((asfloat(v25) * asfloat(v43))); // 5d18
                s0 = 0x1b6u; // 5d1c
                s1 = 0xc00000u; // 5d20
                s2 = 0x14000000u; // 5d28
                v42 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v44))); // 5d2c
                v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v32))); // 5d34
                s3 = 0x0u; // 5d3c
                v40 = asuint((asfloat(v41) + asfloat(v40))); // 5d40
                v39 = asuint((asfloat(v25) * asfloat(v39))); // 5d44
                s33 = s33 + 0x1u; // 5d48
                m26 = true; // 5d4c
                v43 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v42)), 0.0f).x); // 5d54
                v35 = asuint((asfloat(v25) * asfloat(v41))); // 5d60
                v41 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v40))); // 5d64
                vcc = (0.0f > asfloat(v43)); // 5d70
                v43 = 0x7fffffffu & v43; // 5d74
                v42 = vcc ? 0x3f800000u : 0x0u; // 5d7c
                v46 = asuint((asfloat(v29) * asfloat(v42))); // 5d84
                v42 = asuint((asfloat(v33) * asfloat(v45))); // 5d88
                v33 = vcc ? v26 : v46; // 5d8c
                if (0xffffffffu == v30)
                {
                    v45 = asuint((1.0f - asfloat(v43))); // 5da0
                    v46 = vcc ? v28 : v34; // 5da4
                    v47 = asuint((1.0f - asfloat(v41))); // 5da8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5db0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5db0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5db0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5db0
                    m0 = true; // 5db8
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 5dc0
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 5dc4
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 5dc8
                    v45 = 0x3f800000u; // 5dcc
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v43) < asfloat(v41)); // 5dd8
                        v41 = vcc ? 0x0u : 0xbf800000u; // 5ddc
                        v45 = asuint(mad(asfloat(v41), asfloat(v33), 1.0f)); // 5de4
                    }
                    else
                    {
                        vcc = false; // 5dd8
                    }
                    vcc = false; // 5e10
                }
                else
                {
                    v41 = asuint((asfloat(v41) - asfloat(v43))); // 5e00
                    v43 = asuint((asfloat(v27) * asfloat(v39))); // 5e04
                    v33 = asuint((1.0f - asfloat(v33))); // 5e08
                    v41 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v41))); // 5e0c
                    vcc = (abs(asfloat(v41)) < asfloat(v43)); // 5e10
                    v45 = vcc ? v33 : 0x3f800000u; // 5e18
                }
                s0 = s33 + 0x1u; // 5e24
                v33 = asuint((asfloat(v35) + asfloat(v40))); // 5e28
                v41 = asuint((asfloat(v10) + asfloat(v32))); // 5e2c
                v40 = asuint((asfloat(v31) + asfloat(v44))); // 5e30
                v32 = asuint((asfloat(v42) * asfloat(v45))); // 5e34
                s33 = s0 + 0x1u; // 5e38
                scc = s33 == 0xcu; // 5e3c
                if (scc) break;
            }
        }
    }
    if (g7t)
    {
        v10 = asuint((-1.0f + asfloat(v32))); // 5e48
        v9 = asuint(saturate((asfloat(v9) * asfloat(v24)))); // 5e4c
        v10 = asuint(mad(asfloat(v23), asfloat(v10), 1.0f)); // 5e54
        v23 = asuint((asfloat(v32) - asfloat(v10))); // 5e5c
        v10 = asuint(saturate(mad(asfloat(v9), asfloat(v23), asfloat(v10)))); // 5e60
        v11 = asuint((asfloat(v11) * asfloat(v10))); // 5e68
        v22 = asuint((asfloat(v22) * asfloat(v10))); // 5e6c
    }
    if (g4t)
    {
        v9 = asuint((1.0f - asfloat(v11))); // 5e7c
        v10 = asuint((1.0f - asfloat(v22))); // 5e80
        v23 = asuint((1.0f - asfloat(v8))); // 5e84
        v24 = asuint((1.0f - asfloat(v37))); // 5e88
        v25 = asuint((1.0f - asfloat(v36))); // 5e8c
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 5e94
        v11 = asuint(mad(asfloat(s0), asfloat(v9), asfloat(v11))); // 5ea0
        v22 = asuint(mad(asfloat(s0), asfloat(v10), asfloat(v22))); // 5ea4
        v8 = asuint(mad(asfloat(s0), asfloat(v23), asfloat(v8))); // 5ea8
        v37 = asuint(mad(asfloat(s0), asfloat(v24), asfloat(v37))); // 5eac
        v36 = asuint(mad(asfloat(s0), asfloat(v25), asfloat(v36))); // 5eb0
    }
    if (g3f)
    {
        v7 = v26 >> (0x6u & 31u); // 5ee0
        vcc = (0.0f == asfloat(v39)); // 5ee4
        v11 = 0x3f800000u; // 5ee8
        v7 = 0x1u & v7; // 5eec
        m0 = (0x1u == v7); // 5ef0
        vcc = (vcc && m0); // 5ef8
        v22 = asuint(tex(e_0_4a0).Load(int3(int2(v34, v5), 0)).x); // 5f00
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 5f0c
        s28 = buf(e_1_120).Load(b_1_120 + 280u); // 5f14
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5f20
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5f20
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5f20
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5f20
        s3 = s28 >> 0x1u; // 5f2c
        s3 = 0x1u & s3; // 5f30
        scc = s3 != 0u; // 5f30
        scc = s3 == 0x1u; // 5f34
        m64 = scc; // 5f38
        v7 = asuint((asfloat(v99) - asfloat(v22))); // 5f40
        v7 = asuint((1.0f / asfloat(v7))); // 5f44
        v7 = asuint((asfloat(s2) * asfloat(v7))); // 5f48
        v39 = vcc ? v7 : v9; // 5f4c
        vcc = !m58; // 5f50
        v7 = asuint(mad(asfloat(v43), asfloat(v39), asfloat(s20))); // 5f54
        v8 = asuint(mad(asfloat(v46), asfloat(v39), asfloat(s21))); // 5f5c
        v22 = asuint(mad(asfloat(v42), asfloat(v39), asfloat(s22))); // 5f64
        v55 = asuint((0.0f + asfloat(v7))); // 5f6c
        v56 = asuint((0.0f + asfloat(v8))); // 5f70
        v57 = asuint((0.0f + asfloat(v22))); // 5f74
        if (vcc)
        {
            v58 = 0x0u; // 5f8c
            v59 = v58; // 5f90
            v60 = v58; // 5f94
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 5f9c
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 5fa4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 5fa4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 5fac
            v7 = asuint((asfloat(s8) * asfloat(v55))); // 5fb8
            v11 = asuint((asfloat(s12) * asfloat(v55))); // 5fbc
            v22 = asuint((asfloat(s0) * asfloat(v55))); // 5fc0
            v7 = asuint(mad(asfloat(s9), asfloat(v56), asfloat(v7))); // 5fc4
            v11 = asuint(mad(asfloat(s13), asfloat(v56), asfloat(v11))); // 5fc8
            v22 = asuint(mad(asfloat(s1), asfloat(v56), asfloat(v22))); // 5fcc
            v7 = asuint(mad(asfloat(s10), asfloat(v57), asfloat(v7))); // 5fd0
            v11 = asuint(mad(asfloat(s14), asfloat(v57), asfloat(v11))); // 5fd4
            v22 = asuint(mad(asfloat(s2), asfloat(v57), asfloat(v22))); // 5fd8
            v8 = asuint((asfloat(s11) + asfloat(v7))); // 5fdc
            v11 = asuint((asfloat(s15) + asfloat(v11))); // 5fe0
            v7 = asuint((asfloat(s3) + asfloat(v22))); // 5fe4
            v22 = 0x3f800000u; // 5fe8
            v40 = asuint(mad(asfloat(v8), 2.0f, -1.0f)); // 5fec
            v41 = asuint(mad(asfloat(v11), 2.0f, -1.0f)); // 5ff4
            m0 = !(abs(asfloat(v40)) > 1.0f); // 6000
            m2 = !(abs(asfloat(v41)) > 1.0f); // 6008
            v36 = 0x7fffffffu & v40; // 6010
            v37 = 0x7fffffffu & v41; // 6018
            m0 = (m0 && m2); // 6020
            m18 = true; // 6024
            if (m0)
            {
                v22 = 0x3f800000u; // 6034
                s0 = 0x92u; // 6038
                s1 = 0xc00000u; // 603c
                s2 = 0x14500000u; // 6044
                s3 = 0x0u; // 604c
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v8), asfloat(v11)), asfloat(v22)); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); } // 6054
                v8 = asuint(max(asfloat(v36), asfloat(v37))); // 6060
                v8 = asuint((-0.9f + asfloat(v8))); // 6064
                v22 = asuint(saturate((10.0f * asfloat(v8)))); // 606c
            }
            v7 = asuint(mad(asfloat(v7), asfloat(v59), (-asfloat(v58)))); // 6080
            v7 = asuint(max(0.0f, asfloat(v7))); // 6088
            v7 = asuint(min(asfloat(v60), asfloat(v7))); // 608c
            v7 = asuint((-1.442695f * asfloat(v7))); // 6090
            v7 = asuint(exp2(asfloat(v7))); // 6098
            v11 = asuint(saturate((asfloat(s17) + asfloat(v7)))); // 609c
            v8 = asuint((asfloat(s16) - asfloat(v11))); // 60a4
            v11 = asuint(mad(asfloat(v22), asfloat(v8), asfloat(v11))); // 60a8
        }
        v7 = uint(int(asfloat(v38))); // 60b4
        v54 = uint(int(asfloat(v6))); // 60b8
        v8 = 0x0u; // 60bc
        s51 = s28 & 0x2u; // 60c8
        scc = s51 != 0u; // 60c8
        v41 = 0x3fu & v7; // 60cc
        v40 = 0x3fu & v54; // 60d0
        vcc = (0x0u == v35); // 60d4
        v48 = asuint((asfloat(v48) * asfloat(v39))); // 60d8
        v49 = asuint((asfloat(v49) * asfloat(v39))); // 60dc
        v22 = asuint(tex_array(e_0_5e0).Load(int4(int3(v41, v40, v8), 0)).x); // 60e4
        s8 = s88 & 0x3fu; // 60f4
        scc = s8 != 0u; // 60f4
        v36 = asuint(float(s8 & 0xffu)); // 60f8
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s66 = t.x; s67 = t.y; } // 60fc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s52 = t.x; s53 = t.y; s54 = t.z; s55 = t.w; } // 6104
        s0 = buf(e_1_e0).Load(b_1_e0 + 452u); // 610c
        v96 = asuint((0.618034f * asfloat(v36))); // 6114
        v97 = asuint((0.25f * asfloat(s55))); // 6120
        scc = s0 != 0x0u; // 612c
        m0 = (0.0f < asfloat(v53)); // 6130
        m70 = scc; // 6138
        scc = s66 != 0x0u; // 613c
        m68 = scc; // 6140
        m2 = (vcc && m0); // 6144
        v22 = asuint((0.618034f * asfloat(v36) + asfloat(v22))); // 614c
        v38 = asuint(fract(asfloat(v22))); // 6154
        v22 = asuint((asfloat(v38) + asfloat(v38))); // 6158
        v22 = asuint((3.1415927f * asfloat(v22))); // 615c
        v37 = asuint((0.15915494f * asfloat(v22))); // 6164
        v37 = asuint(trunc(asfloat(v37))); // 6168
        v22 = asuint((asfloat(v22) * 0.15915494f + (-asfloat(v37)))); // 616c
        v37 = asuint((asfloat(v47) * asfloat(v39))); // 6174
        v51 = asuint(sin_turns(asfloat(v22))); // 6178
        v52 = asuint(cos_turns(asfloat(v22))); // 617c
        v22 = v8; // 6180
        cnd = m2; // 6184
        m2 = true; // 6184
        if (cnd)
        {
            v8 = buf(e_0_260).Load(at(b_0_260, v45 * 48u + 12u)); // 61a0
            v8 = v8 >> (0x10u & 31u); // 61ac
            v8 = buf(e_0_60).Load(at(b_0_60, v8 * 32u + 24u)); // 61b0
            v36 = 0x300000u & v8; // 61bc
            v22 = (v8 >> 20u) & 0x1u; // 61c4
            vcc = (0x200000u == v36); // 61cc
            v8 = vcc ? 0x1u : 0x0u; // 61d4
        }
        m2 = (0x0u != v22); // 61e8
        v36 = 0x3f800000u; // 61f0
        v45 = 0x0u; // 61f4
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 61fc
        scc = s8 != 0x0u; // 6208
        g9t = !scc;
        g9f = scc;
    }
    if (g9t)
    {
        v8 = v36; // 7450
        v37 = v36; // 7454
        v22 = v45; // 7458
        v40 = v45; // 745c
        v7 = 0x0u; // 7460
    }
    if (g9f)
    {
        v22 = asuint((asfloat(v25) * asfloat(v46))); // 6218
        v36 = asuint(min(abs(asfloat(v50)), asfloat(s90))); // 621c
        vcc = (0x6u != v44); // 6224
        v22 = asuint(mad(asfloat(v23), (-asfloat(v43)), (-asfloat(v22)))); // 6228
        v36 = asuint((0.5f * asfloat(v36))); // 6230
        v22 = asuint(mad(asfloat(v42), (-asfloat(v24)), asfloat(v22))); // 6234
        v42 = asuint((asfloat(s89) * -0.5f)); // 623c
        v36 = vcc ? v36 : 0x0u; // 6244
        vcc = m70; // 6248
        v22 = asuint((asfloat(v50) * asfloat(v22))); // 624c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 6254
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 6254
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 625c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 625c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 625c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 625c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6268
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 6268
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 6268
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 6268
        v22 = asuint(med3(asfloat(v22), asfloat(v42), asfloat(s90))); // 6270
        v42 = asuint((asfloat(s75) * asfloat(v38))); // 6278
        m14 = (0x0u != v8); // 627c
        v44 = asuint(mad(1.5f, abs(asfloat(v22)), asfloat(v36))); // 6284
        v36 = asuint(mad(asfloat(s54), asfloat(s33), asfloat(v42))); // 6290
        v46 = asuint(mad(asfloat(s54), asfloat(s34), asfloat(v42))); // 6298
        v8 = asuint(mad(asfloat(s54), asfloat(s32), asfloat(v42))); // 62a0
        v42 = asuint(mad(asfloat(s8), asfloat(v48), asfloat(s16))); // 62ac
        v43 = asuint(mad(asfloat(s9), asfloat(v49), asfloat(s17))); // 62b4
        v47 = s32; // 62bc
        v45 = asuint(mad(asfloat(s10), asfloat(v37), asfloat(s18))); // 62c0
        v22 = asuint((0.5f - asfloat(v8))); // 62c8
        v36 = asuint((0.5f - asfloat(v36))); // 62cc
        v46 = asuint((0.5f - asfloat(v46))); // 62d0
        v8 = asuint(max(abs(asfloat(v42)), abs(asfloat(v43)))); // 62d4
        if (vcc)
        {
            v50 = asuint((-0.5f + asfloat(v45))); // 62e0
            v50 = asuint((-0.4f + abs(asfloat(v50)))); // 62e4
            v50 = asuint(max(0.0f, asfloat(v50))); // 62f0
            v50 = asuint((5.0000005f * asfloat(v50))); // 62f4
            v8 = asuint(max(asfloat(v50), asfloat(v8))); // 62fc
        }
        v53 = 0x8u; // 6300
        m12 = true; // 6304
        if (asfloat(v8) < asfloat(v22))
        {
            v22 = 0xffffffffu; // 6318
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 6320
            scc = s8 != 0x3f800000u; // 632c
            if (scc)
            {
                v22 = uint(asfloat(s76)); // 6334
                v22 = v22 * v54; // 6340
                v22 = v22 + v7; // 6348
                v50 = v22 >> (0x5u & 31u); // 634c
                v22 = 0x1u << (v22 & 31u); // 6350
                v50 = buf(e_0_220).Load(at(b_0_220, v50 * 4u + 0u)); // 635c
                v22 = v22 & v50; // 6368
                vcc = (0x0u != v22); // 636c
                v22 = vcc ? 0xffffffffu : 0x0u; // 6370
            }
            vcc = (0xffffffffu == v22); // 6378
            v53 = vcc ? 0x9u : 0x8u; // 637c
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6388
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 6388
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 6388
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 6388
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 6394
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 6394
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 6394
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 6394
        vcc = m70; // 639c
        v58 = asuint(mad(asfloat(v48), asfloat(s20), asfloat(s28))); // 63a4
        v59 = asuint(mad(asfloat(v49), asfloat(s21), asfloat(s29))); // 63ac
        v50 = asuint(mad(asfloat(v37), asfloat(s22), asfloat(s30))); // 63b4
        v22 = asuint(max(abs(asfloat(v58)), abs(asfloat(v59)))); // 63bc
        if (vcc)
        {
            v60 = asuint((-0.5f + asfloat(v50))); // 63c8
            v60 = asuint((-0.4f + abs(asfloat(v60)))); // 63cc
            v60 = asuint(max(0.0f, asfloat(v60))); // 63d8
            v60 = asuint((5.0000005f * asfloat(v60))); // 63dc
            v22 = asuint(max(asfloat(v60), asfloat(v22))); // 63e4
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 63e8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 63e8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 63e8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 63e8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 63f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 63f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 63f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 63f4
        v62 = 0x2u | v53; // 63fc
        vcc = (asfloat(v22) < asfloat(v36)); // 6400
        v63 = vcc ? v62 : v53; // 6404
        vcc = m70; // 6408
        v60 = asuint(mad(asfloat(v48), asfloat(s24), asfloat(s36))); // 6410
        v61 = asuint(mad(asfloat(v49), asfloat(s25), asfloat(s37))); // 6418
        v53 = asuint(mad(asfloat(v37), asfloat(s26), asfloat(s38))); // 6420
        v36 = asuint(max(abs(asfloat(v60)), abs(asfloat(v61)))); // 6428
        if (vcc)
        {
            v62 = asuint((-0.5f + asfloat(v53))); // 6434
            v62 = asuint((-0.4f + abs(asfloat(v62)))); // 6438
            v62 = asuint(max(0.0f, asfloat(v62))); // 6444
            v62 = asuint((5.0000005f * asfloat(v62))); // 6448
            v36 = asuint(max(asfloat(v62), asfloat(v36))); // 6450
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6454
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 6454
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 6454
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 6454
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 645c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 645c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 645c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 645c
        v64 = 0x4u | v63; // 6464
        m8 = (asfloat(v36) < asfloat(v46)); // 6468
        vcc = m70; // 6470
        v46 = m8 ? v64 : v63; // 6474
        v62 = asuint(mad(asfloat(v48), asfloat(s28), asfloat(s44))); // 6480
        v48 = s46; // 6488
        v49 = asuint(mad(asfloat(v49), asfloat(s29), asfloat(s45))); // 648c
        v48 = asuint(mad(asfloat(s30), asfloat(v37), asfloat(v48))); // 6494
        v37 = asuint(max(abs(asfloat(v62)), abs(asfloat(v49)))); // 6498
        if (vcc)
        {
            v63 = asuint((-0.5f + asfloat(v48))); // 64a4
            v63 = asuint((-0.4f + abs(asfloat(v63)))); // 64a8
            v63 = asuint(max(0.0f, asfloat(v63))); // 64b4
            v63 = asuint((5.0000005f * asfloat(v63))); // 64b8
            v37 = asuint(max(asfloat(v63), asfloat(v37))); // 64c0
        }
        v63 = firstbitlow(v46); // 64c4
        s43 = 0x0u; // 64e0
        vcc = (0x1u == v63); // 64e4
        v64 = asuint(float(int(v63))); // 64e8
        m12 = (0x2u == v63); // 64ec
        m10 = (0x3u == v63); // 64f4
        s42 = 0x14500000u; // 64fc
        v42 = vcc ? v58 : v42; // 6504
        v43 = vcc ? v59 : v43; // 6508
        v46 = asuint((0.5f + asfloat(v64))); // 650c
        s41 = 0xc00000u; // 6510
        s40 = 0x92u; // 6518
        v42 = m12 ? v60 : v42; // 651c
        v43 = m12 ? v61 : v43; // 6524
        v61 = asuint((-35.0f + asfloat(v39))); // 652c
        v66 = asuint((1.0f / asfloat(s52))); // 6534
        v50 = vcc ? v50 : v45; // 6538
        v58 = m10 ? v62 : v42; // 653c
        v42 = asuint((0.25f * asfloat(v46))); // 6544
        v43 = m10 ? v49 : v43; // 654c
        v46 = 0x9u + v63; // 6554
        v61 = asuint(saturate((-0.05f * asfloat(v61)))); // 6558
        v50 = m12 ? v53 : v50; // 6564
        v42 = asuint(mad(0.25f, asfloat(v43), asfloat(v42))); // 656c
        v43 = asuint((0.5f + asfloat(v58))); // 6574
        v46 = buf(e_1_e0).Load(at(b_1_e0, v46 * 16u + 8u)); // 657c
        v61 = asuint((asfloat(v61) + asfloat(v61))); // 6584
        { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v43), asfloat(v42)), 0.0f); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); } // 6588
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 65a0
        v61 = asuint(mad(asfloat(v64), asfloat(v61), 1.0f)); // 65a8
        s31 = buf(e_1_120).Load(b_1_120 + 292u); // 65b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 65bc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 65bc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 65c4
        v49 = asuint((asfloat(s29) * asfloat(v25))); // 65cc
        v49 = asuint(mad(asfloat(s28), asfloat(v23), asfloat(v49))); // 65d0
        v49 = asuint(mad(asfloat(s30), asfloat(v24), asfloat(v49))); // 65d4
        v62 = s21; // 65dc
        v65 = s17; // 65e0
        v67 = s25; // 65e4
        v62 = vcc ? v62 : s20; // 65e8
        v65 = vcc ? v65 : s16; // 65ec
        v64 = vcc ? v67 : s24; // 65f0
        v67 = asuint(saturate((asfloat(v49) + 1.0f))); // 65f4
        v62 = m12 ? s22 : v62; // 65fc
        v65 = m12 ? s18 : v65; // 6604
        v45 = m10 ? s19 : v65; // 660c
        m8 = (1.0f == asfloat(v59)); // 6618
        m16 = (1.0f == asfloat(v58)); // 6624
        v58 = asuint((1.0f / asfloat(v61))); // 662c
        v59 = m12 ? s26 : v64; // 6630
        v61 = m10 ? s23 : v62; // 6638
        v62 = asuint((asfloat(v67) * asfloat(v66))); // 6640
        m18 = (1.0f == asfloat(v60)); // 6644
        m8 = (m16 && m8); // 664c
        v53 = m10 ? s27 : v59; // 6650
        v60 = m10 ? v48 : v50; // 6658
        v59 = asuint(mad(asfloat(v61), asfloat(v62), asfloat(v45))); // 6660
        m8 = (m18 && m8); // 6668
        v44 = asuint((asfloat(v44) * asfloat(v58))); // 666c
        m16 = m8; // 6670
        m8 = (0.0f < asfloat(v49)); // 6674
        m16 = !m16; // 667c
        v48 = asuint(min(asfloat(v59), asfloat(v53))); // 6680
    }
    // 6684: whether some lane of the console wave has the bit
    if (g9f && m16) wave_words[4u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g9f) scc = wave_words[4u + own * WORDS] != 0u;
    if (g9f)
    {
        s18 = scc ? 0x0u : 0x1u; // 6688
        m16 = (0x0u == v63); // 668c
        scc = s31 != 0x0u; // 6694
        v53 = v45; // 6698
        v50 = asuint((asfloat(v38) * asfloat(v48))); // 669c
        v44 = asuint(mad((-asfloat(v44)), asfloat(v46), asfloat(v60))); // 66a0
        m40 = (s18 != 0x0u); // 66a8
        m52 = scc; // 66b0
        m14 = (m14 && m8); // 66b4
        m14 = (m16 && m14); // 66b8
        cnd = m14; // 66bc
        m14 = true; // 66bc
        if (cnd)
        {
            v49 = asuint((1.0f - abs(asfloat(v49)))); // 66c0
            v49 = asuint(mad(7.0f, asfloat(v49), 2.0f)); // 66c8
            v50 = asuint(mad(asfloat(v48), asfloat(v49), asfloat(v50))); // 66d4
            v53 = asuint((asfloat(v45) * asfloat(v49))); // 66d8
        }
        v48 = asuint((asfloat(v53) + asfloat(v50))); // 66f0
        v49 = asuint((1.0f - asfloat(v11))); // 66f4
        v44 = asuint((asfloat(v44) - asfloat(v48))); // 66f8
        v48 = asuint(saturate((1.3333334f * asfloat(v49)))); // 66fc
        s42 = buf(e_0_860).Load(b_0_860 + 1852u); // 670c
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 6714
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 671c
        s14 = s42 & 0x3u; // 6728
        scc = s14 != 0u; // 6728
        v49 = asuint((asfloat(v57) - asfloat(s18))); // 672c
        scc = s14 != 0x0u; // 6730
        m18 = scc; // 6734
        m14 = (asfloat(s31) > asfloat(v49)); // 6738
        m14 = (m14 && m18); // 6740
        cnd = m14; // 6744
        m14 = true; // 6744
        if (cnd)
        {
            v53 = s30; // 6754
            v58 = s29; // 6758
            v60 = s28; // 675c
            s18 = s42 & 0x8u; // 6760
            scc = s18 != 0u; // 6760
            scc = s18 != 0x0u; // 6764
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 676c
            v50 = s34; // 6778
            v57 = s33; // 677c
            v59 = s32; // 6780
            if (scc)
            {
                v50 = asuint((asfloat(v55) - asfloat(s16))); // 6788
                v53 = asuint((asfloat(v56) - asfloat(s17))); // 678c
                s44 = 0x92u; // 6798
                s45 = 0xc00000u; // 679c
                s46 = 0x14500000u; // 67a4
                s47 = 0x0u; // 67ac
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 67b4
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 67b4
                v55 = asuint((asfloat(s22) * 0.5f)); // 67c0
                v56 = asuint((asfloat(s23) * 0.5f)); // 67c8
                v57 = asuint((0.5f * asfloat(s22) + asfloat(s20))); // 67d0
                v58 = asuint((0.5f * asfloat(s23) + asfloat(s21))); // 67d8
                v59 = asuint((1.0f / asfloat(s18))); // 67e0
                v57 = asuint((asfloat(v50) - asfloat(v57))); // 67e4
                v58 = asuint((asfloat(v53) - asfloat(v58))); // 67e8
                v55 = asuint((1.0f / asfloat(v55))); // 67ec
                v56 = asuint((1.0f / asfloat(v56))); // 67f0
                v55 = asuint(saturate((abs(asfloat(v57)) * asfloat(v55)))); // 67f4
                v57 = asuint((1.0f / asfloat(s22))); // 67fc
                v56 = asuint(saturate((abs(asfloat(v58)) * asfloat(v56)))); // 6800
                v63 = asuint(max(asfloat(v55), asfloat(v56))); // 6808
                v55 = asuint((asfloat(v50) - asfloat(s20))); // 680c
                v56 = asuint((asfloat(v53) - asfloat(s21))); // 6810
                v50 = asuint((asfloat(v50) - asfloat(s16))); // 6814
                v53 = asuint((asfloat(v53) - asfloat(s17))); // 6818
                v63 = asuint((-0.8f + asfloat(v63))); // 681c
                v64 = asuint((asfloat(v55) * asfloat(v57))); // 6824
                v55 = asuint((1.0f / asfloat(s23))); // 6828
                v50 = asuint((asfloat(v50) * asfloat(v59))); // 6834
                v63 = asuint(saturate((5.0000005f * asfloat(v63)))); // 6838
                v59 = asuint((1.0f / asfloat(s19))); // 6844
                v66 = asuint(mad(-2.0f, asfloat(v63), 3.0f)); // 6848
                v65 = asuint(mad((-asfloat(v56)), asfloat(v55), 1.0f)); // 6850
                v66 = asuint((asfloat(v63) * asfloat(v66))); // 6858
                v53 = asuint(mad((-asfloat(v53)), asfloat(v59), 1.0f)); // 685c
                v63 = asuint((asfloat(v63) * asfloat(v66))); // 6864
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v64), asfloat(v65)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // 686c
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v53)), 0.0f); v59 = asuint(t.x); v60 = asuint(t.y); v61 = asuint(t.z); v62 = asuint(t.w); } // 6888
                v59 = asuint((asfloat(v59) - asfloat(v55))); // 68a4
                v60 = asuint((asfloat(v60) - asfloat(v56))); // 68a8
                v61 = asuint((asfloat(v61) - asfloat(v57))); // 68ac
                v62 = asuint((asfloat(v62) - asfloat(v58))); // 68b0
                v66 = asuint(mad(asfloat(v59), asfloat(v63), asfloat(v55))); // 68b4
                v67 = asuint(mad(asfloat(v60), asfloat(v63), asfloat(v56))); // 68bc
                v68 = asuint(mad(asfloat(v61), asfloat(v63), asfloat(v57))); // 68c4
                v69 = asuint(mad(asfloat(v62), asfloat(v63), asfloat(v58))); // 68cc
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v64), asfloat(v65)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // 68d8
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v53)), 0.0f); v59 = asuint(t.x); v60 = asuint(t.y); v61 = asuint(t.z); v62 = asuint(t.w); } // 68f4
                v50 = asuint((asfloat(v59) - asfloat(v55))); // 6904
                v53 = asuint((asfloat(v60) - asfloat(v56))); // 6908
                v59 = asuint((asfloat(v61) - asfloat(v57))); // 690c
                v60 = asuint((asfloat(v62) - asfloat(v58))); // 6910
                v55 = asuint(mad(asfloat(v50), asfloat(v63), asfloat(v55))); // 6914
                v53 = asuint(mad(asfloat(v53), asfloat(v63), asfloat(v56))); // 6918
                v56 = asuint(mad(asfloat(v59), asfloat(v63), asfloat(v57))); // 6920
                v61 = asuint(mad(asfloat(v60), asfloat(v63), asfloat(v58))); // 6928
                v59 = asuint((asfloat(v66) * asfloat(v69))); // 6930
                v57 = asuint((asfloat(v67) * asfloat(v69))); // 6934
                v50 = asuint((asfloat(v68) * asfloat(v69))); // 6938
                v58 = asuint((asfloat(v53) * asfloat(v61))); // 693c
                v60 = asuint((asfloat(v55) * asfloat(v61))); // 6940
                v53 = asuint((asfloat(v56) * asfloat(v61))); // 6944
            }
            s16 = s42 & 0x28u; // 6948
            scc = s16 != 0u; // 6948
            scc = s16 == 0x28u; // 694c
            if (scc)
            {
                v59 = asuint((asfloat(s32) * asfloat(v59))); // 6954
                v57 = asuint((asfloat(s33) * asfloat(v57))); // 6958
                v50 = asuint((asfloat(s34) * asfloat(v50))); // 695c
                v60 = asuint((asfloat(s28) * asfloat(v60))); // 6960
                v58 = asuint((asfloat(s29) * asfloat(v58))); // 6964
                v53 = asuint((asfloat(s30) * asfloat(v53))); // 6968
            }
            s16 = s42 & 0x10u; // 696c
            scc = s16 != 0u; // 696c
            scc = s16 != 0x0u; // 6970
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6984
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 6984
                v55 = asuint((asfloat(s16) - asfloat(v59))); // 6990
                v56 = asuint((asfloat(s17) - asfloat(v57))); // 6994
                v61 = asuint((asfloat(s18) - asfloat(v50))); // 6998
                v62 = asuint((asfloat(s20) - asfloat(v60))); // 699c
                v63 = asuint((asfloat(s21) - asfloat(v58))); // 69a0
                v64 = asuint((asfloat(s22) - asfloat(v53))); // 69a4
                v59 = asuint(mad(asfloat(s19), asfloat(v55), asfloat(v59))); // 69a8
                v57 = asuint(mad(asfloat(s19), asfloat(v56), asfloat(v57))); // 69ac
                v50 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v50))); // 69b0
                v60 = asuint(mad(asfloat(s19), asfloat(v62), asfloat(v60))); // 69b4
                v58 = asuint(mad(asfloat(s19), asfloat(v63), asfloat(v58))); // 69b8
                v53 = asuint(mad(asfloat(s19), asfloat(v64), asfloat(v53))); // 69bc
            }
            v55 = asuint(max(0.0001f, (-asfloat(s74)))); // 69c8
            v56 = asuint(max(asfloat(v60), asfloat(v59))); // 69d4
            v57 = asuint(max(asfloat(v58), asfloat(v57))); // 69d8
            v49 = asuint((asfloat(s31) - asfloat(v49))); // 69dc
            v50 = asuint(max(asfloat(v53), asfloat(v50))); // 69e0
            v55 = asuint((1.0f / asfloat(v55))); // 69e4
            v53 = asuint((asfloat(v56) + asfloat(v57))); // 69e8
            v50 = asuint((asfloat(v53) + asfloat(v50))); // 69ec
            v49 = asuint((asfloat(v49) * asfloat(v55))); // 69f0
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 69f8
            v49 = asuint(max(0.0f, asfloat(v49))); // 6a00
            v49 = asuint((asfloat(v50) * asfloat(v49))); // 6a04
            v49 = asuint((asfloat(s16) * asfloat(v49))); // 6a0c
            v49 = asuint((-1.442695f * asfloat(v49))); // 6a10
            v49 = asuint(exp2(asfloat(v49))); // 6a18
            v49 = asuint((1.0f - asfloat(v49))); // 6a1c
            v48 = asuint(max(asfloat(v48), asfloat(v49))); // 6a20
        }
        v48 = asuint(saturate(asfloat(v48))); // 6a38
        v53 = 0x8u & v30; // 6a40
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 6a48
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6a50
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 6a50
        v49 = s24; // 6a5c
        v47 = vcc ? s21 : v47; // 6a60
        v50 = asuint(mad(asfloat(s17), asfloat(v48), asfloat(s16))); // 6a68
        m20 = true; // 6a70
        v48 = vcc ? s25 : v49; // 6a74
        v47 = m12 ? s22 : v47; // 6a7c
        v49 = m12 ? s26 : v48; // 6a84
        v48 = m10 ? s23 : v47; // 6a8c
        v47 = m10 ? s27 : v49; // 6a94
        v49 = asuint((asfloat(v47) * asfloat(v50))); // 6a9c
        v50 = 0x3f800000u; // 6aa0
        if (0x0u == v53)
        {
            v50 = asuint(tex(e_0_760).Load(int3(int2(v7, v54), 0)).x); // 6abc
        }
        v47 = 0x0u; // 6acc
        m20 = true; // 6ad0
        if (0.0f < asfloat(v50))
        {
            v47 = v50; // 6ae8
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 6af0
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6af0
            v7 = asuint((asfloat(s14) + -1.0f)); // 6afc
            v7 = asuint(mad(asfloat(v50), asfloat(v7), 1.0f)); // 6b04
            v48 = asuint((asfloat(v48) * asfloat(v7))); // 6b0c
        }
        vcc = m40; // 6b14
        if (!vcc)
        {
            v7 = asuint((asfloat(s54) + asfloat(s54))); // 7470
            v50 = asuint((asfloat(v97) + asfloat(v97))); // 7478
            v53 = asuint((0.0f + asfloat(v44))); // 747c
            v54 = v43; // 7480
            s20 = 0x3092u; // 7484
            v56 = asuint((asfloat(v52) * asfloat(v7))); // 7488
            v57 = asuint((asfloat(v51) * asfloat(v50))); // 748c
            v55 = asuint((asfloat(v51) * asfloat(v7))); // 7490
            v58 = asuint((asfloat(v52) * asfloat(v50))); // 7494
            v7 = asuint((asfloat(v51) * asfloat(v7) + asfloat(v43))); // 7498
            v50 = asuint((asfloat(v52) * asfloat(v50) + asfloat(v42))); // 74a0
            v56 = asuint(mad((-asfloat(v56)), 0.5f, asfloat(v43))); // 74a8
            v57 = asuint(mad(0.5f, asfloat(v57), asfloat(v42))); // 74b0
            s21 = 0xc00000u; // 74b8
            s22 = 0x18500000u; // 74c0
            s23 = 0x0u; // 74c8
            v54 = asuint(mad(0.25f, asfloat(v55), asfloat(v54))); // 74cc
            v55 = asuint(mad(0.25f, (-asfloat(v58)), asfloat(v42))); // 74d4
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v7), asfloat(v50)), asfloat(v53))); // 74e4
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v56), asfloat(v57)), asfloat(v53))); // 74f0
            v53 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v54), asfloat(v55)), asfloat(v53))); // 74fc
            m12 = !m8; // 750c
            v7 = asuint((asfloat(v7) + asfloat(v50))); // 7514
            v50 = 0x0u; // 7518
            v7 = asuint((asfloat(v7) + asfloat(v53))); // 7520
            v53 = 0x3f800000u; // 7524
            v7 = asuint((0.33333334f * asfloat(v7))); // 7528
            v54 = v53; // 7530
            v55 = v53; // 7534
            vcc = !(0.0001f > asfloat(v7)); // 7538
            m12 = (m12 || vcc); // 7540
            m70 = true; // 7544
            if (m12)
            {
                v54 = asuint((asfloat(v51) * asfloat(v48))); // 754c
                v55 = asuint((asfloat(v52) * asfloat(v48))); // 7550
                v56 = v43; // 755c
                v57 = v42; // 7560
                v50 = asuint((asfloat(s54) * asfloat(v54))); // 7564
                v53 = asuint((asfloat(v97) * asfloat(v55))); // 7568
                v55 = asuint((asfloat(s54) * asfloat(v55))); // 756c
                v54 = asuint((asfloat(v97) * asfloat(v54))); // 7570
                s28 = 0x92u; // 7574
                v58 = asuint((-0.9659258f * asfloat(v50))); // 7578
                v59 = asuint((0.9659258f * asfloat(v53))); // 7580
                v60 = asuint((-0.70710665f * asfloat(v55))); // 7588
                v61 = asuint((-0.70710665f * asfloat(v54))); // 7590
                v62 = asuint((-0.25881916f * asfloat(v50))); // 7598
                v58 = asuint(mad(0.25881907f, asfloat(v55), asfloat(v58))); // 75a0
                v59 = asuint(mad(0.25881907f, asfloat(v54), asfloat(v59))); // 75a8
                v63 = asuint((0.25881916f * asfloat(v53))); // 75b0
                v60 = asuint(mad(0.7071069f, asfloat(v50), asfloat(v60))); // 75b8
                v61 = asuint(mad(-0.7071069f, asfloat(v53), asfloat(v61))); // 75c0
                v56 = asuint(mad(0.044194173f, asfloat(v58), asfloat(v56))); // 75c8
                v58 = v43; // 75d0
                v57 = asuint(mad(0.044194173f, asfloat(v59), asfloat(v57))); // 75d4
                v59 = v42; // 75dc
                s29 = 0xc00000u; // 75e0
                s30 = 0x14000000u; // 75e8
                s31 = 0x0u; // 75ec
                v65 = asuint((-0.9659257f * asfloat(v55))); // 75f0
                v66 = asuint((-0.9659257f * asfloat(v54))); // 75f8
                v58 = asuint(mad(0.095090725f, asfloat(v60), asfloat(v58))); // 7600
                v59 = asuint(mad(0.095090725f, asfloat(v61), asfloat(v59))); // 7608
                v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 7614
                v62 = asuint(mad(0.9659258f, asfloat(v55), asfloat(v62))); // 7620
                v60 = v43; // 7628
                v63 = asuint(mad(0.9659258f, asfloat(v54), asfloat(v63))); // 762c
                v61 = v42; // 7634
                v68 = asuint((0.70710677f * asfloat(v50))); // 7638
                v69 = asuint((-0.70710677f * asfloat(v53))); // 7640
                v60 = asuint(mad(0.157518f, asfloat(v62), asfloat(v60))); // 7648
                v67 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 7650
                v61 = asuint(mad(0.157518f, asfloat(v63), asfloat(v61))); // 765c
                v65 = asuint(mad(-0.25881943f, asfloat(v50), asfloat(v65))); // 7664
                v62 = v43; // 766c
                v66 = asuint(mad(0.25881943f, asfloat(v53), asfloat(v66))); // 7670
                v63 = v42; // 7678
                v71 = asuint((-0.2588195f * asfloat(v55))); // 767c
                v72 = asuint((-0.2588195f * asfloat(v54))); // 7684
                v62 = asuint(mad(0.22963966f, asfloat(v65), asfloat(v62))); // 768c
                v70 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 7694
                v63 = asuint(mad(0.22963966f, asfloat(v66), asfloat(v63))); // 76a0
                v68 = asuint(mad(0.7071068f, asfloat(v55), asfloat(v68))); // 76a8
                v65 = v43; // 76b0
                v69 = asuint(mad(0.7071068f, asfloat(v54), asfloat(v69))); // 76b4
                v66 = v42; // 76bc
                v74 = asuint((-0.25881726f * asfloat(v55))); // 76c0
                v75 = asuint((-0.25881726f * asfloat(v54))); // 76c8
                v65 = asuint(mad(0.31029314f, asfloat(v68), asfloat(v65))); // 76d0
                v73 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 76d8
                v66 = asuint(mad(0.31029314f, asfloat(v69), asfloat(v66))); // 76e4
                v71 = asuint(mad(-0.9659257f, asfloat(v50), asfloat(v71))); // 76ec
                v68 = v43; // 76f4
                v72 = asuint(mad(0.9659257f, asfloat(v53), asfloat(v72))); // 76f8
                v69 = v42; // 7700
                v77 = asuint((-0.70710707f * asfloat(v50))); // 7704
                v78 = asuint((0.70710707f * asfloat(v53))); // 770c
                v68 = asuint(mad(0.3986559f, asfloat(v71), asfloat(v68))); // 7714
                v76 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 771c
                v69 = asuint(mad(0.3986559f, asfloat(v72), asfloat(v69))); // 7728
                v74 = asuint(mad(0.9659263f, asfloat(v50), asfloat(v74))); // 7730
                v71 = v43; // 7738
                v75 = asuint(mad(-0.9659263f, asfloat(v53), asfloat(v75))); // 773c
                v72 = v42; // 7744
                v80 = asuint((-0.96592563f * asfloat(v55))); // 7748
                v81 = asuint((-0.96592563f * asfloat(v54))); // 7750
                v71 = asuint(mad(0.49410588f, asfloat(v74), asfloat(v71))); // 7758
                v79 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v69)), 0.0f).x); // 7760
                v72 = asuint(mad(0.49410588f, asfloat(v75), asfloat(v72))); // 776c
                v77 = asuint(mad(0.70710653f, asfloat(v55), asfloat(v77))); // 7774
                v74 = v43; // 777c
                v78 = asuint(mad(0.70710653f, asfloat(v54), asfloat(v78))); // 7780
                v75 = v42; // 7788
                v83 = asuint((0.258816f * asfloat(v50))); // 778c
                v84 = asuint((-0.258816f * asfloat(v53))); // 7794
                v74 = asuint(mad(0.5961513f, asfloat(v77), asfloat(v74))); // 779c
                v82 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v71), asfloat(v72)), 0.0f).x); // 77a4
                v75 = asuint(mad(0.5961513f, asfloat(v78), asfloat(v75))); // 77b0
                v80 = asuint(mad(0.25881982f, asfloat(v50), asfloat(v80))); // 77b8
                v77 = v43; // 77c0
                v81 = asuint(mad(-0.25881982f, asfloat(v53), asfloat(v81))); // 77c4
                v78 = v42; // 77cc
                v86 = asuint((-0.70710796f * asfloat(v55))); // 77d0
                v87 = asuint((-0.70710796f * asfloat(v54))); // 77d8
                v77 = asuint(mad(0.7043906f, asfloat(v80), asfloat(v77))); // 77e0
                v85 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v74), asfloat(v75)), 0.0f).x); // 77e8
                v78 = asuint(mad(0.7043906f, asfloat(v81), asfloat(v78))); // 77f4
                v83 = asuint(mad(0.96592665f, asfloat(v55), asfloat(v83))); // 77fc
                v80 = v43; // 7804
                v84 = asuint(mad(0.96592665f, asfloat(v54), asfloat(v84))); // 7808
                v81 = v42; // 7810
                v89 = asuint((0.96592575f * asfloat(v50))); // 7814
                v90 = asuint((-0.96592575f * asfloat(v53))); // 781c
                v80 = asuint(mad(0.8184876f, asfloat(v83), asfloat(v80))); // 7824
                v88 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v77), asfloat(v78)), 0.0f).x); // 782c
                v81 = asuint(mad(0.8184876f, asfloat(v84), asfloat(v81))); // 7838
                v86 = asuint(mad(-0.70710564f, asfloat(v50), asfloat(v86))); // 7840
                v83 = v43; // 7848
                v87 = asuint(mad(0.70710564f, asfloat(v53), asfloat(v87))); // 784c
                v84 = v42; // 7854
                v91 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v80), asfloat(v81)), 0.0f).x); // 7858
                v89 = asuint(mad(0.25881922f, asfloat(v55), asfloat(v89))); // 7864
                v83 = asuint(mad(0.9381556f, asfloat(v86), asfloat(v83))); // 786c
                v86 = v43; // 7874
                v84 = asuint(mad(0.9381556f, asfloat(v87), asfloat(v84))); // 7878
                v90 = asuint(mad(0.25881922f, asfloat(v54), asfloat(v90))); // 7880
                v87 = v42; // 7888
                v86 = asuint(mad(1.0631465f, asfloat(v89), asfloat(v86))); // 7894
                v92 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v83), asfloat(v84)), 0.0f).x); // 789c
                v87 = asuint(mad(1.0631465f, asfloat(v90), asfloat(v87))); // 78a8
                v89 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v86), asfloat(v87)), 0.0f).x); // 78b0
                v56 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 78c0
                v57 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 78cc
                v58 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 78d8
                v59 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 78e4
                v60 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 78f0
                v61 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v69)), 0.0f).x); // 78fc
                v62 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v71), asfloat(v72)), 0.0f).x); // 7908
                v63 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v74), asfloat(v75)), 0.0f).x); // 7914
                v65 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v77), asfloat(v78)), 0.0f).x); // 7920
                v66 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v80), asfloat(v81)), 0.0f).x); // 792c
                v68 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v83), asfloat(v84)), 0.0f).x); // 7938
                v69 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v86), asfloat(v87)), 0.0f).x); // 7944
                v71 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f).x); // 7950
                v72 = asuint((asfloat(v45) + asfloat(v45))); // 795c
                v74 = asuint((asfloat(v47) * 0.5f + 0.5f)); // 7960
                v72 = asuint((asfloat(v74) * asfloat(v72))); // 7968
                v72 = asuint((asfloat(v48) * asfloat(v72))); // 796c
                v74 = asuint(mad(0.044194173f, (-asfloat(v72)), asfloat(v44))); // 7970
                v75 = asuint(mad(0.095090725f, (-asfloat(v72)), asfloat(v44))); // 797c
                v77 = asuint(mad(0.157518f, (-asfloat(v72)), asfloat(v44))); // 7988
                v80 = asuint(mad(0.22963966f, (-asfloat(v72)), asfloat(v44))); // 7994
                v84 = asuint(mad(0.31029314f, (-asfloat(v72)), asfloat(v44))); // 79a0
                v87 = asuint(mad(0.3986559f, (-asfloat(v72)), asfloat(v44))); // 79ac
                v93 = asuint(mad(0.49410588f, (-asfloat(v72)), asfloat(v44))); // 79b8
                m44 = (asfloat(v74) > asfloat(v64)); // 79c8
                v78 = m44 ? 0x3f74afb1u : 0x0u; // 79d0
                m42 = (asfloat(v75) > asfloat(v67)); // 79e0
                v83 = asuint((0.0f + asfloat(v78))); // 79e8
                v64 = asuint(mad(asfloat(v64), asfloat(v78), 0.0f)); // 79ec
                v81 = m42 ? 0x3f67a822u : 0x0u; // 79f4
                m40 = (asfloat(v77) > asfloat(v70)); // 7a04
                v83 = asuint((asfloat(v83) + asfloat(v81))); // 7a0c
                v64 = asuint(mad(asfloat(v67), asfloat(v81), asfloat(v64))); // 7a10
                v86 = m40 ? 0x3f57ace6u : 0x0u; // 7a14
                m38 = (asfloat(v80) > asfloat(v73)); // 7a24
                v83 = asuint((asfloat(v83) + asfloat(v86))); // 7a2c
                v64 = asuint(mad(asfloat(v70), asfloat(v86), asfloat(v64))); // 7a30
                v70 = asuint(mad(0.8184876f, (-asfloat(v72)), asfloat(v44))); // 7a34
                v90 = m38 ? 0x3f453656u : 0x0u; // 7a40
                m32 = (asfloat(v84) > asfloat(v76)); // 7a50
                v78 = asuint((asfloat(v83) + asfloat(v90))); // 7a58
                v83 = asuint(mad(0.5961513f, (-asfloat(v72)), asfloat(v44))); // 7a5c
                v64 = asuint(mad(asfloat(v73), asfloat(v90), asfloat(v64))); // 7a68
                v73 = asuint(mad(0.9381556f, (-asfloat(v72)), asfloat(v44))); // 7a6c
                v94 = m32 ? 0x3f3090a1u : 0x0u; // 7a78
                m22 = (asfloat(v87) > asfloat(v79)); // 7a88
                v67 = asuint((asfloat(v78) + asfloat(v94))); // 7a90
                v78 = asuint(mad(0.7043906f, (-asfloat(v72)), asfloat(v44))); // 7a94
                v64 = asuint(mad(asfloat(v76), asfloat(v94), asfloat(v64))); // 7aa0
                v72 = asuint(mad(1.0631465f, (-asfloat(v72)), asfloat(v44))); // 7aa4
                v95 = m22 ? 0x3f19f1b0u : 0x0u; // 7ab0
                m24 = (asfloat(v93) > asfloat(v82)); // 7ac0
                v67 = asuint((asfloat(v67) + asfloat(v95))); // 7ac8
                v64 = asuint(mad(asfloat(v79), asfloat(v95), asfloat(v64))); // 7acc
                v81 = m24 ? 0x3f018247u : 0x0u; // 7ad0
                m26 = (asfloat(v83) > asfloat(v85)); // 7ae0
                v67 = asuint((asfloat(v67) + asfloat(v81))); // 7ae8
                v64 = asuint(mad(asfloat(v82), asfloat(v81), asfloat(v64))); // 7aec
                v82 = asuint((0.0009765625f * asfloat(v7))); // 7af0
                v86 = m26 ? 0x3ecec542u : 0x0u; // 7af8
                v82 = m8 ? 0x3a800000u : v82; // 7b04
                m28 = (asfloat(v78) > asfloat(v88)); // 7b14
                v67 = asuint((asfloat(v67) + asfloat(v86))); // 7b1c
                v64 = asuint(mad(asfloat(v85), asfloat(v86), asfloat(v64))); // 7b20
                v85 = asuint((1.0f / asfloat(v48))); // 7b24
                v90 = m28 ? 0x3e975a1eu : 0x0u; // 7b28
                m30 = (asfloat(v70) > asfloat(v91)); // 7b38
                v67 = asuint((asfloat(v67) + asfloat(v90))); // 7b40
                v76 = m30 ? 0x3e39de64u : 0x0u; // 7b44
                v64 = asuint(mad(asfloat(v88), asfloat(v90), asfloat(v64))); // 7b50
                m34 = (asfloat(v73) > asfloat(v92)); // 7b58
                v67 = asuint((asfloat(v67) + asfloat(v76))); // 7b60
                v64 = asuint(mad(asfloat(v91), asfloat(v76), asfloat(v64))); // 7b64
                v79 = m34 ? 0x3d7d5090u : 0x0u; // 7b68
                m36 = (asfloat(v72) > asfloat(v89)); // 7b78
                v67 = asuint((asfloat(v67) + asfloat(v79))); // 7b80
                v64 = asuint(mad(asfloat(v92), asfloat(v79), asfloat(v64))); // 7b84
                v81 = m36 ? 0xbd8152f0u : 0x0u; // 7b88
                v67 = asuint((asfloat(v67) + asfloat(v81))); // 7b94
                m20 = (asfloat(v74) > asfloat(v56)); // 7b9c
                m18 = (asfloat(v75) > asfloat(v57)); // 7ba8
                v64 = asuint(mad(asfloat(v89), asfloat(v81), asfloat(v64))); // 7bb0
                m16 = (asfloat(v77) > asfloat(v58)); // 7bb8
                v76 = asuint(max(0.00001f, asfloat(v67))); // 7bc0
                v75 = m20 ? 0x3f74afb1u : 0x0u; // 7bc8
                m46 = (asfloat(v93) > asfloat(v62)); // 7bd8
                m14 = (asfloat(v80) > asfloat(v59)); // 7be0
                m12 = (asfloat(v84) > asfloat(v60)); // 7be8
                v74 = asuint((1.0f / asfloat(v76))); // 7bf0
                v77 = asuint((asfloat(v75) * asfloat(v56))); // 7bf4
                v76 = m18 ? 0x3f67a822u : 0x0u; // 7bf8
                v56 = m16 ? 0x3f57ace6u : 0x0u; // 7c04
                vcc = (asfloat(v87) > asfloat(v61)); // 7c10
                v77 = asuint(mad(asfloat(v76), asfloat(v57), asfloat(v77))); // 7c14
                v57 = m46 ? 0x3f018247u : 0x0u; // 7c18
                m46 = (0.0f != asfloat(v67)); // 7c24
                v64 = asuint(mad((-asfloat(v64)), asfloat(v74), asfloat(v44))); // 7c2c
                v74 = asuint((asfloat(v76) + asfloat(v75))); // 7c34
                v75 = m14 ? 0x3f453656u : 0x0u; // 7c38
                v77 = asuint(mad(asfloat(v56), asfloat(v58), asfloat(v77))); // 7c44
                v64 = asuint((asfloat(v49) * asfloat(v64))); // 7c48
                v74 = asuint((asfloat(v74) + asfloat(v56))); // 7c4c
                v77 = asuint(mad(asfloat(v75), asfloat(v59), asfloat(v77))); // 7c50
                v56 = m46 ? v64 : 0x0u; // 7c54
                v64 = m12 ? 0x3f3090a1u : 0x0u; // 7c5c
                v67 = asuint((asfloat(v74) + asfloat(v75))); // 7c68
                m46 = (asfloat(v83) > asfloat(v63)); // 7c70
                v74 = vcc ? 0x3f19f1b0u : 0x0u; // 7c78
                v56 = asuint(saturate((asfloat(v56) * asfloat(v85)))); // 7c84
                v77 = asuint(mad(asfloat(v64), asfloat(v60), asfloat(v77))); // 7c8c
                v67 = asuint((asfloat(v67) + asfloat(v64))); // 7c90
                v58 = m46 ? 0x3ecec542u : 0x0u; // 7c94
                m46 = (asfloat(v78) > asfloat(v65)); // 7ca4
                v56 = asuint(max(0.03125f, asfloat(v56))); // 7cac
                v77 = asuint(mad(asfloat(v74), asfloat(v61), asfloat(v77))); // 7cb4
                v64 = asuint((asfloat(v67) + asfloat(v74))); // 7cb8
                v59 = m46 ? 0x3e975a1eu : 0x0u; // 7cbc
                v67 = asuint((asfloat(v56) * asfloat(v56))); // 7cc8
                m46 = (asfloat(v70) > asfloat(v66)); // 7cd0
                v77 = asuint(mad(asfloat(v57), asfloat(v62), asfloat(v77))); // 7cd8
                v64 = asuint((asfloat(v64) + asfloat(v57))); // 7cdc
                v70 = asuint(min(0.0019531249f, asfloat(v67))); // 7ce0
                v62 = asuint(min(0.009042246f, asfloat(v67))); // 7ce8
                v77 = asuint(mad(asfloat(v58), asfloat(v63), asfloat(v77))); // 7cf0
                v64 = asuint((asfloat(v64) + asfloat(v58))); // 7cf4
                v58 = asuint(min(0.02481192f, asfloat(v67))); // 7cf8
                v70 = asuint(saturate((-0.0009765625f + asfloat(v70)))); // 7d00
                v62 = asuint(saturate((-0.0019531249f + asfloat(v62)))); // 7d0c
                v60 = m46 ? 0x3e39de64u : 0x0u; // 7d18
                v77 = asuint(mad(asfloat(v59), asfloat(v65), asfloat(v77))); // 7d24
                v58 = asuint(saturate((-0.009042246f + asfloat(v58)))); // 7d28
                v63 = m44 ? 0x0u : v70; // 7d34
                v70 = asuint(min(0.052734375f, asfloat(v67))); // 7d3c
                v62 = m42 ? 0x0u : v62; // 7d44
                v64 = asuint((asfloat(v64) + asfloat(v59))); // 7d4c
                v59 = asuint(min(0.096281834f, asfloat(v67))); // 7d50
                v63 = asuint((asfloat(v82) + asfloat(v63))); // 7d58
                v65 = asuint(saturate((-0.02481192f + asfloat(v70)))); // 7d5c
                v58 = m40 ? 0x0u : v58; // 7d68
                m46 = (asfloat(v73) > asfloat(v68)); // 7d74
                v59 = asuint(saturate((-0.052734375f + asfloat(v59)))); // 7d7c
                v62 = asuint((asfloat(v63) + asfloat(v62))); // 7d88
                v63 = asuint((asfloat(v64) + asfloat(v60))); // 7d8c
                v64 = asuint(min(0.15892652f, asfloat(v67))); // 7d90
                v65 = m38 ? 0x0u : v65; // 7d98
                v77 = asuint(mad(asfloat(v60), asfloat(v66), asfloat(v77))); // 7da0
                v58 = asuint((asfloat(v62) + asfloat(v58))); // 7da4
                v60 = asuint(min(0.24414061f, asfloat(v67))); // 7da8
                v62 = asuint(saturate((-0.096281834f + asfloat(v64)))); // 7db0
                v59 = m32 ? 0x0u : v59; // 7dbc
                v61 = m46 ? 0x3d7d5090u : 0x0u; // 7dc4
                v58 = asuint((asfloat(v58) + asfloat(v65))); // 7dd0
                v60 = asuint(saturate((-0.15892652f + asfloat(v60)))); // 7dd4
                m46 = (asfloat(v72) > asfloat(v69)); // 7de4
                v64 = asuint(min(0.35539636f, asfloat(v67))); // 7dec
                v62 = m22 ? 0x0u : v62; // 7df4
                v58 = asuint((asfloat(v58) + asfloat(v59))); // 7dfc
                v59 = asuint(min(0.4961661f, asfloat(v67))); // 7e00
                v57 = m46 ? 0xbd8152f0u : 0x0u; // 7e08
                v77 = asuint(mad(asfloat(v61), asfloat(v68), asfloat(v77))); // 7e14
                v63 = asuint((asfloat(v63) + asfloat(v61))); // 7e18
                v61 = asuint(saturate((-0.24414061f + asfloat(v64)))); // 7e1c
                v58 = asuint((asfloat(v58) + asfloat(v62))); // 7e28
                v60 = m24 ? 0x0u : v60; // 7e2c
                v59 = asuint(saturate((-0.35539636f + asfloat(v59)))); // 7e34
                v62 = asuint((asfloat(v63) + asfloat(v57))); // 7e40
                v63 = asuint(min(0.66992193f, asfloat(v67))); // 7e44
                v61 = m26 ? 0x0u : v61; // 7e4c
                v58 = asuint((asfloat(v58) + asfloat(v60))); // 7e54
                v64 = asuint(min(0.8801359f, asfloat(v67))); // 7e58
                v60 = asuint(max(0.00001f, asfloat(v62))); // 7e60
                v63 = asuint(saturate((-0.4961661f + asfloat(v63)))); // 7e68
                v59 = m28 ? 0x0u : v59; // 7e74
                v58 = asuint((asfloat(v58) + asfloat(v61))); // 7e7c
                v61 = asuint(min(1.1302804f, asfloat(v67))); // 7e80
                v60 = asuint((1.0f / asfloat(v60))); // 7e88
                v64 = asuint(saturate((-0.66992193f + asfloat(v64)))); // 7e8c
                v63 = m30 ? 0x0u : v63; // 7e98
                v58 = asuint((asfloat(v58) + asfloat(v59))); // 7ea0
                v77 = asuint(mad(asfloat(v57), asfloat(v69), asfloat(v77))); // 7ea4
                v57 = asuint(saturate((-0.8801359f + asfloat(v61)))); // 7ea8
                v59 = m34 ? 0x0u : v64; // 7eb4
                v61 = asuint((1.0f / asfloat(v67))); // 7ebc
                v58 = asuint((asfloat(v58) + asfloat(v63))); // 7ec0
                m22 = lg(0.0f, asfloat(v62)); // 7ec4
                v60 = asuint(mad(asfloat(v77), (-asfloat(v60)), asfloat(v44))); // 7ecc
                v57 = m36 ? 0x0u : v57; // 7ed4
                v59 = asuint((asfloat(v58) + asfloat(v59))); // 7edc
                v58 = 0x3f800000u; // 7ee0
                v63 = asuint((asfloat(v60) * asfloat(v49))); // 7ee4
                v57 = asuint((asfloat(v59) + asfloat(v57))); // 7ee8
                v60 = v58; // 7eec
                v59 = m22 ? v63 : 0x0u; // 7ef0
                m22 = true; // 7ef8
                v57 = asuint((asfloat(v57) * asfloat(v61))); // 7efc
                v61 = v58; // 7f00
                if (asfloat(v44) > asfloat(v71))
                {
                    v58 = asuint((0.25f * asfloat(v51))); // 7f18
                    v61 = asuint((asfloat(v51) + asfloat(v51))); // 7f20
                    v60 = asuint((0.5f * asfloat(v52))); // 7f24
                    v51 = asuint((0.5f * asfloat(v51))); // 7f28
                    s35 = 0x0u; // 7f2c
                    v58 = asuint(mad(asfloat(s55), asfloat(v58), asfloat(v42))); // 7f30
                    v63 = asuint(mad(asfloat(s54), asfloat(v61), asfloat(v43))); // 7f38
                    v64 = asuint(mad(asfloat(s55), asfloat(v60), asfloat(v42))); // 7f40
                    v60 = asuint(mad(asfloat(s54), (-asfloat(v52)), asfloat(v43))); // 7f48
                    v52 = asuint((-0.125f * asfloat(v52))); // 7f50
                    s34 = 0x14500000u; // 7f58
                    s33 = 0xc00000u; // 7f60
                    s32 = 0x92u; // 7f68
                    v51 = asuint(mad(asfloat(s54), asfloat(v51), asfloat(v43))); // 7f6c
                    v52 = asuint(mad(asfloat(s55), asfloat(v52), asfloat(v42))); // 7f74
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v60), asfloat(v58)), asfloat(v44)); v60 = asuint(t.x); v61 = asuint(t.y); v62 = asuint(t.z); } // 7f80
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v63), asfloat(v64)), asfloat(v44)); v63 = asuint(t.x); v64 = asuint(t.y); v65 = asuint(t.z); } // 7f8c
                    { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v51), asfloat(v52)), asfloat(v44)); v66 = asuint(t.x); v67 = asuint(t.y); v68 = asuint(t.z); } // 7f98
                    v51 = asuint((asfloat(v60) + asfloat(v63))); // 7fa8
                    v52 = asuint((asfloat(v61) + asfloat(v64))); // 7fac
                    v58 = asuint((asfloat(v62) + asfloat(v65))); // 7fb0
                    v51 = asuint((asfloat(v51) + asfloat(v66))); // 7fb8
                    v52 = asuint((asfloat(v52) + asfloat(v67))); // 7fbc
                    v58 = asuint((asfloat(v58) + asfloat(v68))); // 7fc0
                    v51 = asuint(mad(0.33333334f, asfloat(v51), -1.0f)); // 7fc4
                    v52 = asuint(mad(0.33333334f, asfloat(v52), -1.0f)); // 7fd0
                    v58 = asuint(mad(0.33333334f, asfloat(v58), -1.0f)); // 7fdc
                    v61 = asuint(mad(asfloat(v51), asfloat(v7), 1.0f)); // 7fe8
                    v60 = asuint(mad(asfloat(v52), asfloat(v7), 1.0f)); // 7ff0
                    v58 = asuint(mad(asfloat(v58), asfloat(v7), 1.0f)); // 7ff8
                }
                v51 = asuint((0.8660254f * asfloat(v55))); // 800c
                v52 = asuint((0.8660254f * asfloat(v54))); // 8014
                v64 = v53; // 801c
                v62 = v42; // 8020
                v63 = v43; // 8024
                v51 = asuint(mad(-0.50000006f, asfloat(v50), (-asfloat(v51)))); // 8028
                v52 = asuint(mad(0.50000006f, asfloat(v53), (-asfloat(v52)))); // 8034
                v66 = asuint((0.50000024f * asfloat(v53))); // 8040
                v64 = asuint(mad(-3.3776624e-7f, asfloat(v54), asfloat(v64))); // 8048
                v65 = v42; // 8050
                v67 = asuint((0.50000024f * asfloat(v50))); // 8054
                v63 = asuint(mad(0.125f, asfloat(v51), asfloat(v63))); // 805c
                v62 = asuint(mad(0.125f, asfloat(v52), asfloat(v62))); // 8064
                v68 = v43; // 806c
                v69 = asuint(mad(-3.3776624e-7f, asfloat(v55), (-asfloat(v50)))); // 8070
                s35 = 0x0u; // 807c
                s34 = 0x14000000u; // 8080
                s33 = 0xc00000u; // 8084
                s32 = 0x92u; // 808c
                v70 = asuint((0.5000007f * asfloat(v50))); // 8090
                v68 = asuint(mad(0.26895714f, asfloat(v69), asfloat(v68))); // 8098
                v51 = asuint(mad(0.86602527f, asfloat(v55), (-asfloat(v67)))); // 80a0
                v52 = v43; // 80ac
                v67 = asuint((0.5000007f * asfloat(v53))); // 80b0
                v65 = asuint(mad(0.26895714f, asfloat(v64), asfloat(v65))); // 80b8
                v66 = asuint(mad(0.86602527f, asfloat(v54), asfloat(v66))); // 80c0
                v69 = v42; // 80c8
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v62)), 0.0f); v62 = asuint(t.x); v63 = asuint(t.y); v64 = asuint(t.z); } // 80d0
                v74 = v50; // 80dc
                v52 = asuint(mad(0.44552818f, asfloat(v51), asfloat(v52))); // 80e0
                v70 = asuint(mad(0.86602503f, asfloat(v55), asfloat(v70))); // 80e8
                v72 = v43; // 80f0
                v71 = asuint(mad(0.86602503f, asfloat(v54), (-asfloat(v67)))); // 80f4
                v73 = v42; // 8100
                v69 = asuint(mad(0.44552818f, asfloat(v66), asfloat(v69))); // 8104
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v68), asfloat(v65)), 0.0f); v65 = asuint(t.x); v66 = asuint(t.y); v67 = asuint(t.z); } // 810c
                v74 = asuint(mad(5.9624405e-8f, asfloat(v55), asfloat(v74))); // 8118
                v75 = v43; // 8120
                v51 = asuint((0.866025f * asfloat(v54))); // 8124
                v54 = asuint(mad(5.9624405e-8f, asfloat(v54), (-asfloat(v53)))); // 812c
                v76 = v42; // 8138
                v73 = asuint(mad(0.649519f, asfloat(v71), asfloat(v73))); // 813c
                v72 = asuint(mad(0.649519f, asfloat(v70), asfloat(v72))); // 8144
                v55 = asuint((0.866025f * asfloat(v55))); // 814c
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v69)), 0.0f); v68 = asuint(t.x); v69 = asuint(t.y); v70 = asuint(t.z); } // 8154
                v76 = asuint(mad(0.87764156f, asfloat(v54), asfloat(v76))); // 8160
                v75 = asuint(mad(0.87764156f, asfloat(v74), asfloat(v75))); // 8168
                v53 = asuint(mad(-0.5000008f, asfloat(v53), (-asfloat(v51)))); // 8170
                v77 = v42; // 817c
                v54 = asuint(mad(0.5000008f, asfloat(v50), (-asfloat(v55)))); // 8180
                v71 = v43; // 818c
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v72), asfloat(v73)), 0.0f); v50 = asuint(t.x); v51 = asuint(t.y); v52 = asuint(t.z); } // 8190
                v74 = asuint((1.0f / asfloat(v48))); // 819c
                v77 = asuint(mad(1.1275692f, asfloat(v53), asfloat(v77))); // 81a0
                v7 = asuint((asfloat(v7) * asfloat(v57))); // 81a8
                v71 = asuint(mad(1.1275692f, asfloat(v54), asfloat(v71))); // 81ac
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v75), asfloat(v76)), 0.0f); v53 = asuint(t.x); v54 = asuint(t.y); v55 = asuint(t.z); } // 81b4
                v56 = asuint(saturate((3.0f * asfloat(v56)))); // 81c0
                v7 = m8 ? v7 : v57; // 81cc
                { float4 t = tex(e_0_3e0).SampleLevel(samp_2, float2(asfloat(v71), asfloat(v77)), 0.0f); v71 = asuint(t.x); v72 = asuint(t.y); v73 = asuint(t.z); } // 81d4
                v57 = 0x40400000u; // 81e0
                v59 = asuint(saturate(mul_leg(asfloat(v59), asfloat(v74)))); // 81e8
                v57 = asuint(mad(-2.0f, asfloat(v7), asfloat(v57))); // 81f0
                v59 = asuint(max(0.03125f, asfloat(v59))); // 81f4
                v59 = asuint((asfloat(v59) * asfloat(v59))); // 81fc
                v74 = asuint(min(0.015625f, asfloat(v59))); // 8200
                v75 = asuint(min(0.07233794f, asfloat(v59))); // 8208
                v76 = asuint(min(0.19849536f, asfloat(v59))); // 8210
                v77 = asuint(min(0.42187497f, asfloat(v59))); // 8218
                v74 = asuint(saturate((-0.0009765625f + asfloat(v74)))); // 8220
                v75 = asuint(saturate((-0.015625f + asfloat(v75)))); // 822c
                v76 = asuint(saturate((-0.07233794f + asfloat(v76)))); // 8238
                v77 = asuint(saturate((-0.19849536f + asfloat(v77)))); // 8244
                v64 = asuint((asfloat(v74) * asfloat(v64))); // 8254
                v63 = asuint((asfloat(v74) * asfloat(v63))); // 8258
                v62 = asuint((asfloat(v74) * asfloat(v62))); // 825c
                v64 = m20 ? v64 : v74; // 8260
                v63 = m20 ? v63 : v74; // 8268
                v62 = m20 ? v62 : v74; // 8270
                v65 = asuint((asfloat(v75) * asfloat(v65))); // 827c
                v66 = asuint((asfloat(v75) * asfloat(v66))); // 8280
                v67 = asuint((asfloat(v75) * asfloat(v67))); // 8284
                v64 = asuint(mad(0.0009765625f, asfloat(v58), asfloat(v64))); // 8288
                v74 = asuint(min(0.77025473f, asfloat(v59))); // 8290
                v63 = asuint(mad(0.0009765625f, asfloat(v60), asfloat(v63))); // 8298
                v66 = m18 ? v66 : v75; // 82a0
                v67 = m18 ? v67 : v75; // 82a8
                v65 = m18 ? v65 : v75; // 82b0
                v62 = asuint(mad(0.0009765625f, asfloat(v61), asfloat(v62))); // 82b8
                v68 = asuint((asfloat(v76) * asfloat(v68))); // 82c4
                v70 = asuint((asfloat(v76) * asfloat(v70))); // 82c8
                v69 = asuint((asfloat(v76) * asfloat(v69))); // 82cc
                v60 = asuint(saturate((-0.42187497f + asfloat(v74)))); // 82d0
                v58 = asuint(min(1.2714123f, asfloat(v59))); // 82dc
                v61 = m16 ? v68 : v76; // 82e4
                v50 = asuint((asfloat(v77) * asfloat(v50))); // 82f0
                v51 = asuint((asfloat(v77) * asfloat(v51))); // 82f4
                v52 = asuint((asfloat(v77) * asfloat(v52))); // 82f8
                v68 = m16 ? v69 : v76; // 82fc
                v63 = asuint((asfloat(v63) + asfloat(v66))); // 8304
                v62 = asuint((asfloat(v62) + asfloat(v65))); // 8308
                v69 = m16 ? v70 : v76; // 830c
                v64 = asuint((asfloat(v64) + asfloat(v67))); // 8314
                v58 = asuint(saturate((-0.77025473f + asfloat(v58)))); // 8318
                v55 = asuint((asfloat(v60) * asfloat(v55))); // 8328
                v54 = asuint((asfloat(v60) * asfloat(v54))); // 832c
                v53 = asuint((asfloat(v60) * asfloat(v53))); // 8330
                v61 = asuint((asfloat(v62) + asfloat(v61))); // 8334
                v52 = m14 ? v52 : v77; // 8338
                v64 = asuint((asfloat(v64) + asfloat(v69))); // 8340
                v51 = m14 ? v51 : v77; // 8344
                v63 = asuint((asfloat(v63) + asfloat(v68))); // 834c
                v50 = m14 ? v50 : v77; // 8350
                v62 = asuint((asfloat(v58) * asfloat(v71))); // 835c
                v65 = asuint((asfloat(v58) * asfloat(v72))); // 8360
                v66 = asuint((asfloat(v58) * asfloat(v73))); // 8364
                v53 = m12 ? v53 : v60; // 8368
                v54 = m12 ? v54 : v60; // 8370
                v51 = asuint((asfloat(v63) + asfloat(v51))); // 8378
                v55 = m12 ? v55 : v60; // 837c
                v60 = asuint((asfloat(v61) + asfloat(v50))); // 8384
                v52 = asuint((asfloat(v64) + asfloat(v52))); // 8388
                v50 = asuint((asfloat(v7) * asfloat(v7))); // 838c
                v7 = asuint((1.0f / asfloat(v59))); // 8390
                v51 = asuint((asfloat(v51) + asfloat(v54))); // 8394
                v61 = vcc ? v65 : v58; // 8398
                v59 = vcc ? v66 : v58; // 839c
                v52 = asuint((asfloat(v52) + asfloat(v55))); // 83a0
                v58 = vcc ? v62 : v58; // 83a4
                v53 = asuint((asfloat(v60) + asfloat(v53))); // 83a8
                v54 = asuint((asfloat(v47) * asfloat(v56))); // 83ac
                v55 = asuint(mad(asfloat(v50), asfloat(v57), (-asfloat(v50)))); // 83b0
                v51 = asuint((asfloat(v51) + asfloat(v61))); // 83b8
                v52 = asuint((asfloat(v52) + asfloat(v59))); // 83bc
                v56 = asuint((asfloat(v53) + asfloat(v58))); // 83c0
                v50 = asuint(mad(asfloat(v55), asfloat(v54), asfloat(v50))); // 83c4
                v54 = asuint(mul_leg(asfloat(v51), asfloat(v7))); // 83c8
                v53 = asuint(mul_leg(asfloat(v52), asfloat(v7))); // 83cc
                v55 = asuint(mul_leg(asfloat(v56), asfloat(v7))); // 83d0
            }
            v7 = 0x1u; // 83d8
        }
        else
        {
            vcc = (2.0f > asfloat(v48)); // 6b1c
            m12 = (m10 || vcc); // 6b20
            vcc = m52; // 6b24
            v53 = m12 ? 0x1u : 0x0u; // 6b28
            if (vcc)
            {
                v7 = 0xffffffffu; // 6b34
                m12 = !m12; // 6b38
                m24 = true; // 6b3c
                if (m12)
                {
                    s20 = 0x92u; // 6b4c
                    s21 = 0xc00000u; // 6b50
                    s22 = 0x14000000u; // 6b58
                    s23 = 0x0u; // 6b5c
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f); v53 = asuint(t.x); v54 = asuint(t.y); } // 6b64
                    v7 = asuint((asfloat(v44) - asfloat(v53))); // 6b74
                    v50 = asuint((0.5f * asfloat(v46) + asfloat(v54))); // 6b78
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 6b80
                    vcc = (asfloat(v44) > asfloat(v50)); // 6b84
                    m12 = !(2.0f < asfloat(v7)); // 6b88
                    m12 = (m12 || vcc); // 6b90
                    v7 = m12 ? 0xffffffffu : 0x0u; // 6b94
                }
                vcc = (0xffffffffu == v7); // 6ba0
                v53 = vcc ? 0x1u : 0x0u; // 6ba4
            }
            v7 = asuint((asfloat(s54) + asfloat(s54))); // 6bb4
            v50 = asuint((asfloat(v97) + asfloat(v97))); // 6bbc
            v54 = asuint((0.0f + asfloat(v44))); // 6bc0
            v55 = v43; // 6bc4
            s20 = 0x3092u; // 6bc8
            v57 = asuint((asfloat(v52) * asfloat(v7))); // 6bcc
            v58 = asuint((asfloat(v51) * asfloat(v50))); // 6bd0
            v56 = asuint((asfloat(v51) * asfloat(v7))); // 6bd4
            v59 = asuint((asfloat(v52) * asfloat(v50))); // 6bd8
            v7 = asuint((asfloat(v51) * asfloat(v7) + asfloat(v43))); // 6bdc
            v50 = asuint((asfloat(v52) * asfloat(v50) + asfloat(v42))); // 6be4
            v57 = asuint(mad((-asfloat(v57)), 0.5f, asfloat(v43))); // 6bec
            v58 = asuint(mad(0.5f, asfloat(v58), asfloat(v42))); // 6bf4
            s21 = 0xc00000u; // 6bfc
            s22 = 0x18500000u; // 6c04
            s23 = 0x0u; // 6c0c
            v55 = asuint(mad(0.25f, asfloat(v56), asfloat(v55))); // 6c10
            v56 = asuint(mad(0.25f, (-asfloat(v59)), asfloat(v42))); // 6c18
            m36 = true; // 6c24
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v7), asfloat(v50)), asfloat(v54))); // 6c2c
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v57), asfloat(v58)), asfloat(v54))); // 6c38
            v54 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v55), asfloat(v56)), asfloat(v54))); // 6c44
            v7 = asuint((asfloat(v7) + asfloat(v50))); // 6c54
            v7 = asuint((asfloat(v7) + asfloat(v54))); // 6c5c
            v50 = asuint((0.33333334f * asfloat(v7))); // 6c60
            v7 = 0x0u; // 6c68
            if (0x0u == v53)
            {
                vcc = !(0.0001f > asfloat(v50)); // 6c74
                v53 = 0x0u; // 6c7c
                m12 = !m8; // 6c80
                m12 = (m12 || vcc); // 6c84
                m38 = true; // 6c88
                if (m12)
                {
                    v7 = asuint((asfloat(v51) * asfloat(v48))); // 6c90
                    v51 = asuint((asfloat(v52) * asfloat(v48))); // 6c94
                    v52 = v43; // 6ca0
                    v53 = v42; // 6ca4
                    v54 = asuint((asfloat(s54) * asfloat(v7))); // 6ca8
                    v55 = asuint((asfloat(v97) * asfloat(v51))); // 6cac
                    v7 = asuint((asfloat(v97) * asfloat(v7))); // 6cb0
                    v51 = asuint((asfloat(s54) * asfloat(v51))); // 6cb4
                    s20 = 0x92u; // 6cb8
                    v56 = asuint((-0.9659258f * asfloat(v54))); // 6cbc
                    v57 = asuint((0.9659258f * asfloat(v55))); // 6cc4
                    v59 = asuint((-0.70710665f * asfloat(v7))); // 6ccc
                    v58 = asuint((-0.70710665f * asfloat(v51))); // 6cd4
                    v60 = asuint((-0.25881916f * asfloat(v54))); // 6cdc
                    v56 = asuint(mad(0.25881907f, asfloat(v51), asfloat(v56))); // 6ce4
                    v57 = asuint(mad(0.25881907f, asfloat(v7), asfloat(v57))); // 6cec
                    v61 = asuint((0.25881916f * asfloat(v55))); // 6cf4
                    v58 = asuint(mad(0.7071069f, asfloat(v54), asfloat(v58))); // 6cfc
                    v59 = asuint(mad(-0.7071069f, asfloat(v55), asfloat(v59))); // 6d04
                    v52 = asuint(mad(0.044194173f, asfloat(v56), asfloat(v52))); // 6d0c
                    v56 = v43; // 6d14
                    v53 = asuint(mad(0.044194173f, asfloat(v57), asfloat(v53))); // 6d18
                    v57 = v42; // 6d20
                    s21 = 0xc00000u; // 6d24
                    s22 = 0x14000000u; // 6d2c
                    s23 = 0x0u; // 6d30
                    v62 = asuint((-0.9659257f * asfloat(v7))); // 6d34
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v53)), 0.0f).x); // 6d40
                    v56 = asuint(mad(0.095090725f, asfloat(v58), asfloat(v56))); // 6d4c
                    v57 = asuint(mad(0.095090725f, asfloat(v59), asfloat(v57))); // 6d54
                    v59 = asuint((-0.9659257f * asfloat(v51))); // 6d5c
                    v60 = asuint(mad(0.9659258f, asfloat(v51), asfloat(v60))); // 6d64
                    v53 = v43; // 6d6c
                    v61 = asuint(mad(0.9659258f, asfloat(v7), asfloat(v61))); // 6d70
                    v58 = v42; // 6d78
                    v63 = asuint((-0.70710677f * asfloat(v55))); // 6d7c
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 6d84
                    v53 = asuint(mad(0.157518f, asfloat(v60), asfloat(v53))); // 6d90
                    v59 = asuint(mad(-0.25881943f, asfloat(v54), asfloat(v59))); // 6d98
                    v58 = asuint(mad(0.157518f, asfloat(v61), asfloat(v58))); // 6da0
                    v57 = v43; // 6da8
                    v61 = asuint((0.70710677f * asfloat(v54))); // 6dac
                    v62 = asuint(mad(0.25881943f, asfloat(v55), asfloat(v62))); // 6db4
                    v60 = v42; // 6dbc
                    v64 = asuint((-0.2588195f * asfloat(v7))); // 6dc0
                    v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v58)), 0.0f).x); // 6dc8
                    v57 = asuint(mad(0.22963966f, asfloat(v59), asfloat(v57))); // 6dd4
                    v61 = asuint(mad(0.7071068f, asfloat(v51), asfloat(v61))); // 6ddc
                    v60 = asuint(mad(0.22963966f, asfloat(v62), asfloat(v60))); // 6de4
                    v58 = v43; // 6dec
                    v62 = asuint((-0.2588195f * asfloat(v51))); // 6df0
                    v63 = asuint(mad(0.7071068f, asfloat(v7), asfloat(v63))); // 6df8
                    v59 = v42; // 6e00
                    v65 = asuint((-0.25881726f * asfloat(v7))); // 6e04
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v60)), 0.0f).x); // 6e0c
                    v58 = asuint(mad(0.31029314f, asfloat(v61), asfloat(v58))); // 6e18
                    v62 = asuint(mad(-0.9659257f, asfloat(v54), asfloat(v62))); // 6e20
                    v59 = asuint(mad(0.31029314f, asfloat(v63), asfloat(v59))); // 6e28
                    v60 = v43; // 6e30
                    v63 = asuint((-0.25881726f * asfloat(v51))); // 6e34
                    v64 = asuint(mad(0.9659257f, asfloat(v55), asfloat(v64))); // 6e3c
                    v61 = v42; // 6e44
                    v66 = asuint((0.70710707f * asfloat(v55))); // 6e48
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 6e50
                    v60 = asuint(mad(0.3986559f, asfloat(v62), asfloat(v60))); // 6e5c
                    v63 = asuint(mad(0.9659263f, asfloat(v54), asfloat(v63))); // 6e64
                    v61 = asuint(mad(0.3986559f, asfloat(v64), asfloat(v61))); // 6e6c
                    v59 = v43; // 6e74
                    v64 = asuint((-0.70710707f * asfloat(v54))); // 6e78
                    v65 = asuint(mad(-0.9659263f, asfloat(v55), asfloat(v65))); // 6e80
                    v62 = v42; // 6e88
                    v67 = asuint((-0.96592563f * asfloat(v7))); // 6e8c
                    v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 6e94
                    v59 = asuint(mad(0.49410588f, asfloat(v63), asfloat(v59))); // 6ea0
                    v64 = asuint(mad(0.70710653f, asfloat(v51), asfloat(v64))); // 6ea8
                    v62 = asuint(mad(0.49410588f, asfloat(v65), asfloat(v62))); // 6eb0
                    v61 = v43; // 6eb8
                    v65 = asuint((-0.96592563f * asfloat(v51))); // 6ebc
                    v66 = asuint(mad(0.70710653f, asfloat(v7), asfloat(v66))); // 6ec4
                    v63 = v42; // 6ecc
                    v68 = asuint((-0.258816f * asfloat(v55))); // 6ed0
                    v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v62)), 0.0f).x); // 6ed8
                    v61 = asuint(mad(0.5961513f, asfloat(v64), asfloat(v61))); // 6ee4
                    v65 = asuint(mad(0.25881982f, asfloat(v54), asfloat(v65))); // 6eec
                    v63 = asuint(mad(0.5961513f, asfloat(v66), asfloat(v63))); // 6ef4
                    v62 = v43; // 6efc
                    v66 = asuint((0.258816f * asfloat(v54))); // 6f00
                    v67 = asuint(mad(-0.25881982f, asfloat(v55), asfloat(v67))); // 6f08
                    v64 = v42; // 6f10
                    v69 = asuint((-0.70710796f * asfloat(v7))); // 6f14
                    v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v63)), 0.0f).x); // 6f1c
                    v62 = asuint(mad(0.7043906f, asfloat(v65), asfloat(v62))); // 6f28
                    v66 = asuint(mad(0.96592665f, asfloat(v51), asfloat(v66))); // 6f30
                    v64 = asuint(mad(0.7043906f, asfloat(v67), asfloat(v64))); // 6f38
                    v63 = v43; // 6f40
                    v67 = asuint((-0.70710796f * asfloat(v51))); // 6f44
                    v68 = asuint(mad(0.96592665f, asfloat(v7), asfloat(v68))); // 6f4c
                    v65 = v42; // 6f54
                    v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v64)), 0.0f).x); // 6f58
                    v63 = asuint(mad(0.8184876f, asfloat(v66), asfloat(v63))); // 6f64
                    v67 = asuint(mad(-0.70710564f, asfloat(v54), asfloat(v67))); // 6f6c
                    v64 = v43; // 6f74
                    v54 = asuint((0.96592575f * asfloat(v54))); // 6f78
                    v65 = asuint(mad(0.8184876f, asfloat(v68), asfloat(v65))); // 6f80
                    v69 = asuint(mad(0.70710564f, asfloat(v55), asfloat(v69))); // 6f88
                    v66 = v42; // 6f90
                    v55 = asuint((-0.96592575f * asfloat(v55))); // 6f94
                    v54 = asuint(mad(0.25881922f, asfloat(v51), asfloat(v54))); // 6f9c
                    v63 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v65)), 0.0f).x); // 6fa4
                    v64 = asuint(mad(0.9381556f, asfloat(v67), asfloat(v64))); // 6fb0
                    v66 = asuint(mad(0.9381556f, asfloat(v69), asfloat(v66))); // 6fb8
                    v55 = asuint(mad(0.25881922f, asfloat(v7), asfloat(v55))); // 6fc0
                    v7 = v43; // 6fc8
                    v51 = v42; // 6fcc
                    v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v66)), 0.0f).x); // 6fd0
                    v7 = asuint(mad(1.0631465f, asfloat(v54), asfloat(v7))); // 6fdc
                    v51 = asuint(mad(1.0631465f, asfloat(v55), asfloat(v51))); // 6fe4
                    v54 = asuint((asfloat(v47) * 0.5f + 0.5f)); // 6fec
                    v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v7), asfloat(v51)), 0.0f).x); // 6ff4
                    v51 = asuint((asfloat(v45) + asfloat(v45))); // 7000
                    v51 = asuint((asfloat(v54) * asfloat(v51))); // 7004
                    v51 = asuint((asfloat(v48) * asfloat(v51))); // 7008
                    v54 = asuint(mad(0.044194173f, (-asfloat(v51)), asfloat(v44))); // 700c
                    v55 = asuint(mad(0.095090725f, (-asfloat(v51)), asfloat(v44))); // 7018
                    v65 = asuint(mad(0.22963966f, (-asfloat(v51)), asfloat(v44))); // 7024
                    v67 = asuint(mad(0.31029314f, (-asfloat(v51)), asfloat(v44))); // 7030
                    v68 = asuint(mad(0.3986559f, (-asfloat(v51)), asfloat(v44))); // 703c
                    v69 = asuint(mad(0.49410588f, (-asfloat(v51)), asfloat(v44))); // 7048
                    m22 = (asfloat(v54) > asfloat(v52)); // 7058
                    v54 = asuint(mad(0.157518f, (-asfloat(v51)), asfloat(v44))); // 7060
                    m18 = (asfloat(v55) > asfloat(v56)); // 7070
                    v55 = m22 ? 0x3f74afb1u : 0x0u; // 7078
                    v66 = asuint((0.0f + asfloat(v55))); // 7084
                    v52 = asuint(mad(asfloat(v52), asfloat(v55), 0.0f)); // 7088
                    vcc = (asfloat(v54) > asfloat(v53)); // 7094
                    v54 = m18 ? 0x3f67a822u : 0x0u; // 7098
                    v66 = asuint((asfloat(v66) + asfloat(v54))); // 70a4
                    v52 = asuint(mad(asfloat(v56), asfloat(v54), asfloat(v52))); // 70a8
                    m12 = (asfloat(v65) > asfloat(v57)); // 70b0
                    v65 = vcc ? 0x3f57ace6u : 0x0u; // 70b8
                    v66 = asuint((asfloat(v66) + asfloat(v65))); // 70c4
                    v52 = asuint(mad(asfloat(v53), asfloat(v65), asfloat(v52))); // 70c8
                    m14 = (asfloat(v67) > asfloat(v58)); // 70d0
                    v67 = m12 ? 0x3f453656u : 0x0u; // 70d8
                    v55 = asuint((asfloat(v66) + asfloat(v67))); // 70e4
                    v66 = asuint(mad(0.5961513f, (-asfloat(v51)), asfloat(v44))); // 70e8
                    v52 = asuint(mad(asfloat(v57), asfloat(v67), asfloat(v52))); // 70f4
                    m16 = (asfloat(v68) > asfloat(v60)); // 70fc
                    v68 = m14 ? 0x3f3090a1u : 0x0u; // 7104
                    v57 = asuint(mad(0.9381556f, (-asfloat(v51)), asfloat(v44))); // 7110
                    v54 = asuint((asfloat(v55) + asfloat(v68))); // 711c
                    v55 = asuint(mad(0.7043906f, (-asfloat(v51)), asfloat(v44))); // 7120
                    v52 = asuint(mad(asfloat(v58), asfloat(v68), asfloat(v52))); // 712c
                    m20 = (asfloat(v69) > asfloat(v59)); // 7134
                    v69 = m16 ? 0x3f19f1b0u : 0x0u; // 713c
                    v56 = m20 ? 0x3f018247u : 0x0u; // 7148
                    v53 = asuint((asfloat(v54) + asfloat(v69))); // 7154
                    v54 = asuint(mad(0.8184876f, (-asfloat(v51)), asfloat(v44))); // 7158
                    v52 = asuint(mad(asfloat(v60), asfloat(v69), asfloat(v52))); // 7164
                    m24 = (asfloat(v66) > asfloat(v61)); // 716c
                    v51 = asuint(mad(1.0631465f, (-asfloat(v51)), asfloat(v44))); // 7174
                    v53 = asuint((asfloat(v53) + asfloat(v56))); // 7180
                    v52 = asuint(mad(asfloat(v59), asfloat(v56), asfloat(v52))); // 7184
                    m26 = (asfloat(v55) > asfloat(v62)); // 718c
                    v55 = m24 ? 0x3ecec542u : 0x0u; // 7194
                    v53 = asuint((asfloat(v53) + asfloat(v55))); // 71a0
                    v52 = asuint(mad(asfloat(v61), asfloat(v55), asfloat(v52))); // 71a4
                    m28 = (asfloat(v54) > asfloat(v63)); // 71ac
                    v54 = m26 ? 0x3e975a1eu : 0x0u; // 71b4
                    v53 = asuint((asfloat(v53) + asfloat(v54))); // 71c0
                    m30 = (asfloat(v57) > asfloat(v64)); // 71c8
                    v57 = m28 ? 0x3e39de64u : 0x0u; // 71d0
                    v52 = asuint(mad(asfloat(v62), asfloat(v54), asfloat(v52))); // 71dc
                    v53 = asuint((asfloat(v53) + asfloat(v57))); // 71e0
                    v52 = asuint(mad(asfloat(v63), asfloat(v57), asfloat(v52))); // 71e4
                    m32 = (asfloat(v51) > asfloat(v7)); // 71ec
                    v51 = m30 ? 0x3d7d5090u : 0x0u; // 71f4
                    v56 = m32 ? 0xbd8152f0u : 0x0u; // 7200
                    v53 = asuint((asfloat(v53) + asfloat(v51))); // 720c
                    v52 = asuint(mad(asfloat(v64), asfloat(v51), asfloat(v52))); // 7210
                    v53 = asuint((asfloat(v53) + asfloat(v56))); // 7214
                    v52 = asuint(mad(asfloat(v7), asfloat(v56), asfloat(v52))); // 7218
                    v54 = asuint(max(0.00001f, asfloat(v53))); // 721c
                    m34 = (0.0f != asfloat(v53)); // 7224
                    v53 = asuint((0.0009765625f * asfloat(v50))); // 722c
                    v51 = asuint((1.0f / asfloat(v54))); // 7234
                    v53 = m8 ? 0x3a800000u : v53; // 7238
                    v7 = asuint(mad((-asfloat(v51)), asfloat(v52), asfloat(v44))); // 7244
                    v51 = asuint((1.0f / asfloat(v48))); // 724c
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 7250
                    v7 = m34 ? v7 : 0x0u; // 7254
                    v7 = asuint(saturate((asfloat(v7) * asfloat(v51)))); // 725c
                    v7 = asuint(max(0.03125f, asfloat(v7))); // 7264
                    v51 = asuint((asfloat(v7) * asfloat(v7))); // 726c
                    v7 = asuint(saturate((3.0f * asfloat(v7)))); // 7270
                    v52 = asuint(min(0.0019531249f, asfloat(v51))); // 727c
                    v54 = asuint(min(0.009042246f, asfloat(v51))); // 7284
                    v55 = asuint(min(0.02481192f, asfloat(v51))); // 728c
                    v56 = asuint(min(0.052734375f, asfloat(v51))); // 7294
                    v7 = asuint((asfloat(v47) * asfloat(v7))); // 729c
                    v52 = asuint(saturate((-0.0009765625f + asfloat(v52)))); // 72a0
                    v54 = asuint(saturate((-0.0019531249f + asfloat(v54)))); // 72ac
                    v55 = asuint(saturate((-0.009042246f + asfloat(v55)))); // 72b8
                    v56 = asuint(saturate((-0.02481192f + asfloat(v56)))); // 72c4
                    v52 = m22 ? 0x0u : v52; // 72d0
                    v54 = m18 ? 0x0u : v54; // 72d8
                    v55 = vcc ? 0x0u : v55; // 72e0
                    v56 = m12 ? 0x0u : v56; // 72e8
                    v52 = asuint((asfloat(v53) + asfloat(v52))); // 72f0
                    v53 = asuint(min(0.096281834f, asfloat(v51))); // 72f4
                    v52 = asuint((asfloat(v52) + asfloat(v54))); // 72fc
                    v54 = asuint(min(0.15892652f, asfloat(v51))); // 7300
                    v53 = asuint(saturate((-0.052734375f + asfloat(v53)))); // 7308
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // 7314
                    v55 = asuint(min(0.24414061f, asfloat(v51))); // 7318
                    v54 = asuint(saturate((-0.096281834f + asfloat(v54)))); // 7320
                    v53 = m14 ? 0x0u : v53; // 732c
                    v52 = asuint((asfloat(v52) + asfloat(v56))); // 7334
                    v56 = asuint(min(0.35539636f, asfloat(v51))); // 7338
                    v55 = asuint(saturate((-0.15892652f + asfloat(v55)))); // 7340
                    v54 = m16 ? 0x0u : v54; // 734c
                    v52 = asuint((asfloat(v52) + asfloat(v53))); // 7354
                    v53 = asuint(min(0.4961661f, asfloat(v51))); // 7358
                    v56 = asuint(saturate((-0.24414061f + asfloat(v56)))); // 7360
                    v55 = m20 ? 0x0u : v55; // 736c
                    v52 = asuint((asfloat(v52) + asfloat(v54))); // 7374
                    v54 = asuint(min(0.66992193f, asfloat(v51))); // 7378
                    v53 = asuint(saturate((-0.35539636f + asfloat(v53)))); // 7380
                    v56 = m24 ? 0x0u : v56; // 738c
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // 7394
                    v55 = asuint(min(0.8801359f, asfloat(v51))); // 7398
                    v54 = asuint(saturate((-0.4961661f + asfloat(v54)))); // 73a0
                    v53 = m26 ? 0x0u : v53; // 73ac
                    v52 = asuint((asfloat(v52) + asfloat(v56))); // 73b4
                    v55 = asuint(saturate((-0.66992193f + asfloat(v55)))); // 73b8
                    v56 = asuint(min(1.1302804f, asfloat(v51))); // 73c4
                    v54 = m28 ? 0x0u : v54; // 73cc
                    v51 = asuint((1.0f / asfloat(v51))); // 73d4
                    v52 = asuint((asfloat(v52) + asfloat(v53))); // 73d8
                    v55 = m30 ? 0x0u : v55; // 73dc
                    v53 = asuint(saturate((-0.8801359f + asfloat(v56)))); // 73e4
                    v52 = asuint((asfloat(v52) + asfloat(v54))); // 73f0
                    v53 = m32 ? 0x0u : v53; // 73f4
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // 73fc
                    v52 = asuint((asfloat(v52) + asfloat(v53))); // 7400
                    v51 = asuint((asfloat(v52) * asfloat(v51))); // 7404
                    v50 = asuint((asfloat(v50) * asfloat(v51))); // 7408
                    v50 = m8 ? v50 : v51; // 740c
                    v51 = 0x40400000u; // 7414
                    v53 = asuint((asfloat(v50) * asfloat(v50))); // 741c
                    v51 = asuint(mad(-2.0f, asfloat(v50), asfloat(v51))); // 7420
                    v50 = asuint(mad(asfloat(v53), asfloat(v51), (-asfloat(v53)))); // 7424
                    v53 = asuint(mad(asfloat(v7), asfloat(v50), asfloat(v53))); // 742c
                }
                v7 = 0x1u; // 7434
                v50 = v53; // 7438
            }
            v55 = 0x3f800000u; // 7440
            v54 = v55; // 7444
            v53 = v55; // 7448
        }
        v51 = v50; // 83e4
    }
    // 83f0: whether every lane of the console wave holds the same v50 (a NaN is unlike everything)
    if (g9f)
    {
        float x = asfloat(v50);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[5u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[6u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g9f) scc = wave_words[5u + own * WORDS] != wave_words[6u + own * WORDS];
    if (g9f)
    {
        if (scc)
        {
            v7 = 0x1u ^ v41; // 8400
            v41 = 0x0u; // 8404
            vcc = (2.0f > asfloat(v48)); // 8408
            m10 = (m10 || vcc); // 840c
            vcc = m52; // 8410
            v52 = m10 ? 0x1u : 0x0u; // 8414
            v7 = asuint(tex_array(e_0_5e0).Load(int4(int3(v7, v40, v41), 0)).x); // 8420
            v7 = asuint((asfloat(v7) + asfloat(v96))); // 8430
            v7 = asuint(fract(asfloat(v7))); // 8434
            v7 = asuint((asfloat(v7) + asfloat(v7))); // 8438
            v7 = asuint((3.1415927f * asfloat(v7))); // 843c
            v40 = asuint((0.15915494f * asfloat(v7))); // 8444
            v40 = asuint(trunc(asfloat(v40))); // 8448
            v7 = asuint((asfloat(v7) * 0.15915494f + (-asfloat(v40)))); // 844c
            v40 = asuint(sin_turns(asfloat(v7))); // 8454
            v41 = asuint(cos_turns(asfloat(v7))); // 8458
            if (vcc)
            {
                v7 = 0xffffffffu; // 8460
                m10 = !m10; // 8464
                m24 = true; // 8468
                if (m10)
                {
                    s20 = 0x92u; // 8478
                    s21 = 0xc00000u; // 847c
                    s22 = 0x14000000u; // 8484
                    s23 = 0x0u; // 8488
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f); v51 = asuint(t.x); v52 = asuint(t.y); } // 8490
                    v7 = asuint((asfloat(v44) - asfloat(v51))); // 84a0
                    v46 = asuint((0.5f * asfloat(v46) + asfloat(v52))); // 84a4
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 84ac
                    vcc = (asfloat(v44) > asfloat(v46)); // 84b0
                    m10 = !(2.0f < asfloat(v7)); // 84b4
                    m10 = (m10 || vcc); // 84bc
                    v7 = m10 ? 0xffffffffu : 0x0u; // 84c0
                }
                vcc = (0xffffffffu == v7); // 84cc
                v52 = vcc ? 0x1u : 0x0u; // 84d0
            }
            v7 = asuint((asfloat(s54) + asfloat(s54))); // 84e0
            v46 = asuint((asfloat(v97) + asfloat(v97))); // 84e8
            v51 = asuint((0.0f + asfloat(v44))); // 84ec
            v56 = v43; // 84f0
            s20 = 0x3092u; // 84f4
            v58 = asuint((asfloat(v7) * asfloat(v41))); // 84f8
            v59 = asuint((asfloat(v46) * asfloat(v40))); // 84fc
            v57 = asuint((asfloat(v7) * asfloat(v40))); // 8500
            v60 = asuint((asfloat(v46) * asfloat(v41))); // 8504
            v7 = asuint((asfloat(v7) * asfloat(v40) + asfloat(v43))); // 8508
            v46 = asuint((asfloat(v46) * asfloat(v41) + asfloat(v42))); // 8510
            v58 = asuint(mad((-asfloat(v58)), 0.5f, asfloat(v43))); // 8518
            v59 = asuint(mad(0.5f, asfloat(v59), asfloat(v42))); // 8520
            s21 = 0xc00000u; // 8528
            s22 = 0x18500000u; // 8530
            s23 = 0x0u; // 8538
            v56 = asuint(mad(0.25f, asfloat(v57), asfloat(v56))); // 853c
            v57 = asuint(mad(0.25f, (-asfloat(v60)), asfloat(v42))); // 8544
            m26 = true; // 8550
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v7), asfloat(v46)), asfloat(v51))); // 8558
            v46 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v58), asfloat(v59)), asfloat(v51))); // 8564
            v51 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v56), asfloat(v57)), asfloat(v51))); // 8570
            v7 = asuint((asfloat(v7) + asfloat(v46))); // 8580
            v7 = asuint((asfloat(v7) + asfloat(v51))); // 8588
            v51 = asuint((0.33333334f * asfloat(v7))); // 858c
            v7 = 0x0u; // 8594
            if (0x0u == v52)
            {
                vcc = !(0.0001f > asfloat(v51)); // 85a0
                v46 = 0x0u; // 85a8
                m10 = !m8; // 85ac
                m10 = (m10 || vcc); // 85b0
                m28 = true; // 85b4
                if (m10)
                {
                    v7 = asuint((asfloat(v48) * asfloat(v40))); // 85bc
                    v40 = asuint((asfloat(v48) * asfloat(v41))); // 85c0
                    v41 = v43; // 85cc
                    v56 = v42; // 85d0
                    v46 = asuint((asfloat(s54) * asfloat(v7))); // 85d4
                    v52 = asuint((asfloat(v97) * asfloat(v40))); // 85d8
                    v40 = asuint((asfloat(s54) * asfloat(v40))); // 85dc
                    v7 = asuint((asfloat(v97) * asfloat(v7))); // 85e0
                    s20 = 0x92u; // 85e4
                    v57 = asuint((-0.9238795f * asfloat(v46))); // 85e8
                    v58 = asuint((0.9238795f * asfloat(v52))); // 85f0
                    v60 = asuint((-0.9238795f * asfloat(v40))); // 85f8
                    v61 = asuint((0.92387974f * asfloat(v40))); // 8600
                    s21 = 0xc00000u; // 8608
                    v57 = asuint(mad(0.38268343f, asfloat(v40), asfloat(v57))); // 8610
                    v58 = asuint(mad(0.38268343f, asfloat(v7), asfloat(v58))); // 8618
                    s22 = 0x14000000u; // 8620
                    s23 = 0x0u; // 8624
                    v59 = v43; // 8628
                    v41 = asuint(mad(0.081189886f, asfloat(v57), asfloat(v41))); // 862c
                    v56 = asuint(mad(0.081189886f, asfloat(v58), asfloat(v56))); // 8634
                    v57 = asuint((-0.9238795f * asfloat(v7))); // 863c
                    v58 = v61; // 8644
                    v60 = asuint(mad(0.38268343f, asfloat(v46), asfloat(v60))); // 8648
                    v64 = v43; // 8650
                    v41 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v56)), 0.0f).x); // 8658
                    v56 = asuint((-0.38268298f * asfloat(v52))); // 8664
                    v58 = asuint(mad(0.38268298f, asfloat(v46), asfloat(v58))); // 866c
                    v59 = asuint(mad(0.17469282f, asfloat(v60), asfloat(v59))); // 8674
                    v57 = asuint(mad(-0.38268343f, asfloat(v52), asfloat(v57))); // 867c
                    v60 = v42; // 8684
                    v56 = asuint(mad(0.92387974f, asfloat(v7), asfloat(v56))); // 8688
                    v65 = v42; // 8690
                    v63 = asuint((0.3826839f * asfloat(v7))); // 8694
                    v62 = asuint((0.3826839f * asfloat(v40))); // 869c
                    v60 = asuint(mad(0.17469282f, asfloat(v57), asfloat(v60))); // 86a4
                    v64 = asuint(mad(0.28937906f, asfloat(v58), asfloat(v64))); // 86ac
                    v65 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v65))); // 86b4
                    v56 = asuint((-0.38268384f * asfloat(v40))); // 86bc
                    v66 = asuint(mad(-0.9238793f, asfloat(v46), (-asfloat(v62)))); // 86c4
                    v67 = v43; // 86d0
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v60)), 0.0f).x); // 86d4
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // 86e0
                    v59 = asuint((-0.38268384f * asfloat(v7))); // 86ec
                    v63 = asuint(mad(0.9238793f, asfloat(v52), (-asfloat(v63)))); // 86f4
                    v68 = v42; // 8700
                    v64 = asuint((0.3826839f * asfloat(v52))); // 8704
                    v67 = asuint(mad(0.421875f, asfloat(v66), asfloat(v67))); // 870c
                    v56 = asuint(mad(0.9238794f, asfloat(v46), asfloat(v56))); // 8714
                    v65 = v43; // 871c
                    v68 = asuint(mad(0.421875f, asfloat(v63), asfloat(v68))); // 8720
                    v63 = asuint((-0.3826839f * asfloat(v46))); // 8728
                    v59 = asuint(mad(-0.9238794f, asfloat(v52), asfloat(v59))); // 8730
                    v66 = v42; // 8738
                    v65 = asuint(mad(0.5700449f, asfloat(v56), asfloat(v65))); // 873c
                    v56 = asuint((-0.92387974f * asfloat(v7))); // 8744
                    v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v67), asfloat(v68)), 0.0f).x); // 874c
                    v63 = asuint(mad(0.9238793f, asfloat(v40), asfloat(v63))); // 8758
                    v40 = v43; // 8760
                    v66 = asuint(mad(0.5700449f, asfloat(v59), asfloat(v66))); // 8764
                    v64 = asuint(mad(0.9238793f, asfloat(v7), asfloat(v64))); // 876c
                    v67 = v42; // 8774
                    v59 = asuint(mad(-0.38268295f, asfloat(v46), (-asfloat(v61)))); // 8778
                    v61 = v43; // 8784
                    v40 = asuint(mad(0.7323776f, asfloat(v63), asfloat(v40))); // 8788
                    v56 = asuint(mad(0.38268295f, asfloat(v52), asfloat(v56))); // 8790
                    v67 = asuint(mad(0.7323776f, asfloat(v64), asfloat(v67))); // 8798
                    v63 = v42; // 87a0
                    v52 = asuint((-0.9238793f * asfloat(v52))); // 87a4
                    v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 87ac
                    v62 = asuint(mad(0.9238793f, asfloat(v46), asfloat(v62))); // 87b8
                    v40 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v40), asfloat(v67)), 0.0f).x); // 87c0
                    v61 = asuint(mad(0.90773046f, asfloat(v59), asfloat(v61))); // 87cc
                    v52 = asuint((0.3826839f * asfloat(v7) + asfloat(v52))); // 87d4
                    v63 = asuint(mad(0.90773046f, asfloat(v56), asfloat(v63))); // 87dc
                    v43 = asuint(mad(1.0952f, asfloat(v62), asfloat(v43))); // 87e4
                    v42 = asuint(mad(1.0952f, asfloat(v52), asfloat(v42))); // 87ec
                    v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v63)), 0.0f).x); // 87f4
                    v42 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v42)), 0.0f).x); // 8800
                    v43 = asuint((asfloat(v45) + asfloat(v45))); // 880c
                    v45 = asuint((asfloat(v47) * 0.5f + 0.5f)); // 8810
                    v43 = asuint((asfloat(v45) * asfloat(v43))); // 8818
                    v43 = asuint((asfloat(v48) * asfloat(v43))); // 881c
                    v45 = asuint(mad(0.081189886f, (-asfloat(v43)), asfloat(v44))); // 8820
                    v46 = asuint(mad(0.17469282f, (-asfloat(v43)), asfloat(v44))); // 882c
                    v52 = asuint(mad(0.421875f, (-asfloat(v43)), asfloat(v44))); // 8838
                    v59 = asuint(mad(0.5700449f, (-asfloat(v43)), asfloat(v44))); // 8844
                    v61 = asuint(mad(0.7323776f, (-asfloat(v43)), asfloat(v44))); // 8850
                    v62 = asuint(mad(0.90773046f, (-asfloat(v43)), asfloat(v44))); // 885c
                    m18 = (asfloat(v45) > asfloat(v41)); // 886c
                    v45 = asuint(mad(0.28937906f, (-asfloat(v43)), asfloat(v44))); // 8874
                    v43 = asuint(mad(1.0952f, (-asfloat(v43)), asfloat(v44))); // 8880
                    vcc = (asfloat(v46) > asfloat(v57)); // 8890
                    v46 = m18 ? 0x3f6b3724u : 0x0u; // 8894
                    m16 = (asfloat(v45) > asfloat(v58)); // 88a4
                    v56 = vcc ? 0x3f534755u : 0x0u; // 88ac
                    v45 = asuint((0.0f + asfloat(v46))); // 88b8
                    v41 = asuint(mad(asfloat(v41), asfloat(v46), 0.0f)); // 88bc
                    v45 = asuint((asfloat(v45) + asfloat(v56))); // 88c4
                    v41 = asuint(mad(asfloat(v57), asfloat(v56), asfloat(v41))); // 88c8
                    m10 = (asfloat(v52) > asfloat(v60)); // 88d0
                    v52 = m16 ? 0x3f35eb41u : 0x0u; // 88d8
                    v45 = asuint((asfloat(v45) + asfloat(v52))); // 88e4
                    v41 = asuint(mad(asfloat(v58), asfloat(v52), asfloat(v41))); // 88e8
                    m12 = (asfloat(v59) > asfloat(v64)); // 88f0
                    v59 = m10 ? 0x3f140000u : 0x0u; // 88f8
                    m14 = (asfloat(v61) > asfloat(v40)); // 8908
                    v61 = m12 ? 0x3edc2314u : 0x0u; // 8910
                    v45 = asuint((asfloat(v45) + asfloat(v59))); // 891c
                    v46 = m14 ? 0x3e8905ceu : 0x0u; // 8920
                    v41 = asuint(mad(asfloat(v60), asfloat(v59), asfloat(v41))); // 892c
                    m20 = (asfloat(v62) > asfloat(v7)); // 8934
                    v45 = asuint((asfloat(v45) + asfloat(v61))); // 893c
                    v41 = asuint(mad(asfloat(v64), asfloat(v61), asfloat(v41))); // 8940
                    m22 = (asfloat(v43) > asfloat(v42)); // 8948
                    v43 = m20 ? 0x3dbcf7d0u : 0x0u; // 8950
                    v45 = asuint((asfloat(v45) + asfloat(v46))); // 895c
                    v41 = asuint(mad(asfloat(v40), asfloat(v46), asfloat(v41))); // 8960
                    v52 = m22 ? 0xbdc2f830u : 0x0u; // 8964
                    v45 = asuint((asfloat(v45) + asfloat(v43))); // 8970
                    v41 = asuint(mad(asfloat(v7), asfloat(v43), asfloat(v41))); // 8974
                    v45 = asuint((asfloat(v45) + asfloat(v52))); // 8978
                    v41 = asuint(mad(asfloat(v42), asfloat(v52), asfloat(v41))); // 897c
                    v42 = asuint((0.0009765625f * asfloat(v51))); // 8980
                    v40 = asuint(max(0.00001f, asfloat(v45))); // 8988
                    m24 = (0.0f != asfloat(v45)); // 8990
                    v42 = m8 ? 0x3a800000u : v42; // 8998
                    v7 = asuint((1.0f / asfloat(v40))); // 89a4
                    v40 = asuint((1.0f / asfloat(v48))); // 89a8
                    v7 = asuint(mad((-asfloat(v7)), asfloat(v41), asfloat(v44))); // 89ac
                    v7 = asuint((asfloat(v49) * asfloat(v7))); // 89b4
                    v7 = m24 ? v7 : 0x0u; // 89b8
                    v7 = asuint(saturate((asfloat(v7) * asfloat(v40)))); // 89c0
                    v7 = asuint(max(0.03125f, asfloat(v7))); // 89c8
                    v40 = asuint((asfloat(v7) * asfloat(v7))); // 89d0
                    v7 = asuint(saturate((3.0f * asfloat(v7)))); // 89d4
                    v41 = asuint(min(0.0065917973f, asfloat(v40))); // 89e0
                    v43 = asuint(min(0.030517584f, asfloat(v40))); // 89e8
                    v44 = asuint(min(0.08374024f, asfloat(v40))); // 89f0
                    v45 = asuint(min(0.17797852f, asfloat(v40))); // 89f8
                    v7 = asuint((asfloat(v47) * asfloat(v7))); // 8a00
                    v41 = asuint(saturate((-0.0009765625f + asfloat(v41)))); // 8a04
                    v43 = asuint(saturate((-0.0065917973f + asfloat(v43)))); // 8a10
                    v44 = asuint(saturate((-0.030517584f + asfloat(v44)))); // 8a1c
                    v45 = asuint(saturate((-0.08374024f + asfloat(v45)))); // 8a28
                    v41 = m18 ? 0x0u : v41; // 8a34
                    v43 = vcc ? 0x0u : v43; // 8a3c
                    v44 = m16 ? 0x0u : v44; // 8a44
                    v45 = m10 ? 0x0u : v45; // 8a4c
                    v41 = asuint((asfloat(v42) + asfloat(v41))); // 8a54
                    v42 = asuint(min(0.32495117f, asfloat(v40))); // 8a58
                    v41 = asuint((asfloat(v41) + asfloat(v43))); // 8a60
                    v43 = asuint(min(0.53637695f, asfloat(v40))); // 8a64
                    v42 = asuint(saturate((-0.17797852f + asfloat(v42)))); // 8a6c
                    v41 = asuint((asfloat(v41) + asfloat(v44))); // 8a78
                    v44 = asuint(min(0.8239746f, asfloat(v40))); // 8a7c
                    v43 = asuint(saturate((-0.32495117f + asfloat(v43)))); // 8a84
                    v42 = m12 ? 0x0u : v42; // 8a90
                    v41 = asuint((asfloat(v41) + asfloat(v45))); // 8a98
                    v44 = asuint(saturate((-0.53637695f + asfloat(v44)))); // 8a9c
                    v45 = asuint(min(1.1994629f, asfloat(v40))); // 8aa8
                    v43 = m14 ? 0x0u : v43; // 8ab0
                    v40 = asuint((1.0f / asfloat(v40))); // 8ab8
                    v41 = asuint((asfloat(v41) + asfloat(v42))); // 8abc
                    v44 = m20 ? 0x0u : v44; // 8ac0
                    v42 = asuint(saturate((-0.8239746f + asfloat(v45)))); // 8ac8
                    v41 = asuint((asfloat(v41) + asfloat(v43))); // 8ad4
                    v42 = m22 ? 0x0u : v42; // 8ad8
                    v41 = asuint((asfloat(v41) + asfloat(v44))); // 8ae0
                    v41 = asuint((asfloat(v41) + asfloat(v42))); // 8ae4
                    v40 = asuint((asfloat(v41) * asfloat(v40))); // 8ae8
                    v41 = asuint((asfloat(v51) * asfloat(v40))); // 8aec
                    v40 = m8 ? v41 : v40; // 8af0
                    v41 = 0x40400000u; // 8af8
                    v46 = asuint((asfloat(v40) * asfloat(v40))); // 8b00
                    v41 = asuint(mad(-2.0f, asfloat(v40), asfloat(v41))); // 8b04
                    v40 = asuint(mad(asfloat(v46), asfloat(v41), (-asfloat(v46)))); // 8b08
                    v46 = asuint(mad(asfloat(v7), asfloat(v40), asfloat(v46))); // 8b10
                }
                v7 = 0x1u; // 8b18
                v51 = v46; // 8b1c
            }
        }
        v40 = 0x0u; // 8b24
        v45 = 0x3f800000u; // 8b28
        vcc = m68; // 8b2c
        if (vcc)
        {
            v8 = asuint(min(min(asfloat(v8), asfloat(v22)), asfloat(v36))); // 8b34
            v22 = uint(int(asfloat(s67))); // 8b3c
            v8 = asuint(min(1.0f, asfloat(v8))); // 8b40
            s8 = v22; // 8b44
            v22 = asuint(min(asfloat(v8), asfloat(v37))); // 8b48
            scc = s8 == 0x3u; // 8b4c
            m8 = scc; // 8b50
            v8 = m8 ? v8 : v22; // 8b54
            s8 = 0x41855556u; // 8b5c
            v8 = asuint(mad(asfloat(v8), asfloat(s8), -7.0f)); // 8b64
            v22 = asuint(saturate(asfloat(v8))); // 8b70
            v45 = asuint(saturate((asfloat(v8) + 1.0f))); // 8b78
            v40 = asuint((asfloat(v22) * asfloat(v22))); // 8b80
        }
        v22 = asuint(saturate((asfloat(v50) + asfloat(v40)))); // 8b84
        v41 = asuint(saturate((asfloat(v40) + 1.0f))); // 8b8c
        v42 = asuint(saturate((asfloat(v51) + asfloat(v40)))); // 8b94
        v8 = asuint(saturate((asfloat(v40) + asfloat(v55)))); // 8b9c
        v37 = asuint(saturate((asfloat(v40) + asfloat(v54)))); // 8ba4
        v36 = asuint(saturate((asfloat(v40) + asfloat(v53)))); // 8bac
        v22 = asuint((asfloat(v22) * asfloat(v41))); // 8bb4
        v40 = asuint((asfloat(v41) * asfloat(v42))); // 8bb8
    }
    if (g3f)
    {
        cnd = m2; // 8bc0
        m2 = true; // 8bc0
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8bd4
            v41 = asuint((asfloat(s9) * asfloat(v25))); // 8be0
            v41 = asuint(mad(asfloat(s8), asfloat(v23), asfloat(v41))); // 8be4
            v41 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v41))); // 8be8
            v41 = asuint(saturate((5.0f * asfloat(v41)))); // 8bec
            v42 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 8bf8
            v42 = asuint((asfloat(v41) * asfloat(v42))); // 8c00
            v41 = asuint(saturate(mad((-asfloat(v41)), asfloat(v42), 1.0f))); // 8c04
            v22 = asuint((asfloat(v22) * asfloat(v41))); // 8c0c
            v40 = asuint((asfloat(v40) * asfloat(v41))); // 8c10
        }
        vcc = (0.0001f < asfloat(v22)); // 8c18
        m2 = (0.0001f < asfloat(v40)); // 8c20
        v41 = asuint((asfloat(v11) * asfloat(v22))); // 8c2c
        v42 = asuint((asfloat(v11) * asfloat(v40))); // 8c30
        vcc = (vcc || m2); // 8c34
        v11 = vcc ? v41 : v22; // 8c38
        v22 = vcc ? v42 : v40; // 8c3c
        vcc = (0.0001f < asfloat(v11)); // 8c40
        m2 = (0.0001f < asfloat(v22)); // 8c48
        m2 = (vcc || m2); // 8c54
        m28 = true; // 8c58
        g10t = m2;
    }
    if (g10t)
    {
        v40 = asuint((1.0f - asfloat(v45))); // 8c60
        vcc = !m56; // 8c64
        if (vcc)
        {
            v41 = m64 ? 0x0u : v40; // 8c6c
            scc = s51 == 0x0u; // 8c74
            if (!scc)
            {
                v34 = utex(e_0_6e0).Load(int3(int2(v34, v5), 0)).x; // 9020
                v34 = asuint(float(v34 & 0xffu)); // 9030
                v34 = asuint((0.003921569f * asfloat(v34))); // 9034
                v41 = asuint(saturate(mad(asfloat(v34), asfloat(v34), asfloat(v41)))); // 903c
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 8c88
                v42 = s3 + v5; // 8c94
                v43 = s2 + v34; // 8c98
                m2 = true; // 8c9c
                v42 = asuint(float(v42)); // 8ca0
                v43 = asuint(float(v43)); // 8ca4
                v42 = asuint((0.33333334f * asfloat(v42))); // 8ca8
                v43 = asuint((0.33333334f * asfloat(v43))); // 8cb0
                v44 = asuint(fract(asfloat(v42))); // 8cb8
                vcc = (asfloat(v42) >= (-asfloat(v42))); // 8cbc
                v42 = vcc ? v44 : asuint((-asfloat(v44))); // 8cc4
                v44 = asuint(fract(asfloat(v43))); // 8ccc
                vcc = (asfloat(v43) >= (-asfloat(v43))); // 8cd0
                v42 = asuint((3.0f * asfloat(v42))); // 8cd8
                v43 = vcc ? v44 : asuint((-asfloat(v44))); // 8ce0
                v42 = asuint((3.0f * asfloat(v42))); // 8ce8
                v42 = asuint(mad(3.0f, asfloat(v43), asfloat(v42))); // 8cf0
                v42 = uint(int(asfloat(v42))); // 8cf8
                v42 = s88 + v42; // 8cfc
                v43 = mul_hi(0x38e38e39u, v42); // 8d00
                v43 = v43 >> (0x1u & 31u); // 8d0c
                v43 = (v43 << (0x3u & 31u)) + v43; // 8d10
                v43 = v42 - v43; // 8d18
                v42 = 0x3f666666u; // 8d1c
                if (0x0u != v43)
                {
                    v42 = (v43 << (0x2u & 31u)) + 0x1cu; // 8d28
                    v42 = 0x1cu & v42; // 8d30
                    v42 = (0x18476352u >> (v42 & 31u)) & 0xfu; // 8d34
                    v42 = asuint(float(v42 & 0xffu)); // 8d40
                    v42 = asuint((0.1f * asfloat(v42))); // 8d44
                }
                v42 = asuint((3.1415927f * asfloat(v42))); // 8d50
                v44 = asuint(float(v5)); // 8d58
                v51 = v5 >> (0x1u & 31u); // 8d6c
                v43 = asuint((0.15915494f * asfloat(v42))); // 8d70
                v46 = v44; // 8d74
                v48 = v44; // 8d78
                v43 = asuint(trunc(asfloat(v43))); // 8d7c
                v42 = asuint((asfloat(v42) * 0.15915494f + (-asfloat(v43)))); // 8d80
                v43 = asuint(float(v34)); // 8d88
                v34 = v34 >> (0x1u & 31u); // 8d8c
                v45 = asuint(cos_turns(asfloat(v42))); // 8d90
                v47 = v43; // 8d94
                v42 = asuint(sin_turns(asfloat(v42))); // 8d98
                v46 = asuint((1.05f * asfloat(v45) + asfloat(v46))); // 8d9c
                v49 = asuint(mad(1.05f, (-asfloat(v45)), asfloat(v43))); // 8da4
                v43 = asuint((1.05f * asfloat(v45) + asfloat(v43))); // 8db0
                v47 = asuint((1.05f * asfloat(v42) + asfloat(v47))); // 8db8
                v48 = asuint((1.05f * asfloat(v42) + asfloat(v48))); // 8dc0
                v46 = uint(asfloat(v46)); // 8dc8
                v42 = asuint(mad(1.05f, (-asfloat(v42)), asfloat(v44))); // 8dcc
                v44 = uint(asfloat(v49)); // 8dd8
                v47 = uint(asfloat(v47)); // 8ddc
                v45 = uint(asfloat(v48)); // 8de0
                v46 = v46 >> (0x1u & 31u); // 8de4
                v43 = uint(asfloat(v43)); // 8de8
                v42 = uint(asfloat(v42)); // 8dec
                v47 = v47 >> (0x1u & 31u); // 8df0
                v45 = v45 >> (0x1u & 31u); // 8df4
                v44 = v44 >> (0x1u & 31u); // 8df8
                v43 = v43 >> (0x1u & 31u); // 8dfc
                v42 = v42 >> (0x1u & 31u); // 8e00
                v48 = asuint(tex(e_0_6a0).Load(int3(int2(v47, v46), 0)).x); // 8e08
                v49 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v45), 0)).x); // 8e14
                v50 = asuint(tex(e_0_6a0).Load(int3(int2(v43, v42), 0)).x); // 8e20
                v46 = utex(e_0_6e0).Load(int3(int2(v47, v46), 0)).x; // 8e2c
                v47 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v42), 0)).x); // 8e38
                v45 = utex(e_0_6e0).Load(int3(int2(v44, v45), 0)).x; // 8e44
                v43 = utex(e_0_6e0).Load(int3(int2(v43, v42), 0)).x; // 8e50
                v42 = utex(e_0_6e0).Load(int3(int2(v44, v42), 0)).x; // 8e5c
                v34 = utex(e_0_6e0).Load(int3(int2(v34, v51), 0)).x; // 8e68
                v44 = asuint((1.0f / abs(asfloat(v48)))); // 8e78
                v48 = asuint((1.0f / abs(asfloat(v49)))); // 8e84
                v51 = (v45 >> 13u) & 0x1u; // 8e90
                v45 = asuint(float(v45 & 0xffu)); // 8e98
                v53 = (v43 >> 13u) & 0x1u; // 8ea0
                v44 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 8ea8
                v49 = asuint((1.0f / abs(asfloat(v50)))); // 8eb0
                v51 = asuint(float(v51 & 0xffu)); // 8eb8
                v43 = asuint(float(v43 & 0xffu)); // 8ebc
                v45 = asuint((0.003921569f * asfloat(v45))); // 8ec0
                m2 = (0.075f > abs(asfloat(v44))); // 8ec8
                v44 = asuint((1.0f / abs(asfloat(v47)))); // 8ed4
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v48), 1.0f)); // 8edc
                v47 = asuint(float(v46 & 0xffu)); // 8ee4
                v46 = (v46 >> 13u) & 0x1u; // 8ee8
                v50 = m2 ? 0x3f800000u : 0x0u; // 8ef0
                m2 = (0.075f > abs(asfloat(v48))); // 8ef8
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v49), 1.0f)); // 8f04
                v47 = asuint((0.003921569f * asfloat(v47))); // 8f0c
                v52 = asuint((0.0f + asfloat(v50))); // 8f14
                v39 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 8f18
                v49 = m2 ? 0x3f800000u : 0x0u; // 8f20
                m2 = (0.075f > abs(asfloat(v48))); // 8f28
                v46 = asuint(float(v46 & 0xffu)); // 8f34
                v47 = asuint((asfloat(v47) * asfloat(v47))); // 8f38
                v48 = asuint((asfloat(v52) + asfloat(v49))); // 8f3c
                v44 = m2 ? 0x3f800000u : 0x0u; // 8f40
                m2 = (0.075f > abs(asfloat(v39))); // 8f48
                v52 = (v42 >> 13u) & 0x1u; // 8f58
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 8f60
                v51 = asuint(float(v53 & 0xffu)); // 8f64
                v39 = asuint(float(v42 & 0xffu)); // 8f68
                v42 = asuint((0.003921569f * asfloat(v43))); // 8f6c
                v43 = asuint((asfloat(v45) * asfloat(v45))); // 8f74
                v45 = asuint(mad(asfloat(v50), asfloat(v47), 0.0f)); // 8f78
                v47 = m2 ? 0x3f800000u : 0x0u; // 8f80
                v48 = asuint((asfloat(v48) + asfloat(v44))); // 8f88
                v50 = v34 >> (0xdu & 31u); // 8f90
                v52 = asuint(float(v52 & 0xffu)); // 8f94
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 8f98
                v34 = asuint(float(v34 & 0xffu)); // 8f9c
                v39 = asuint((0.003921569f * asfloat(v39))); // 8fa0
                v45 = asuint(mad(asfloat(v49), asfloat(v43), asfloat(v45))); // 8fa8
                v42 = asuint((asfloat(v42) * asfloat(v42))); // 8fac
                v43 = asuint((asfloat(v48) + asfloat(v47))); // 8fb0
                v48 = 0x1u & v50; // 8fb4
                v46 = asuint((asfloat(v46) + asfloat(v52))); // 8fb8
                v34 = asuint((0.003921569f * asfloat(v34))); // 8fbc
                v45 = asuint(mad(asfloat(v44), asfloat(v42), asfloat(v45))); // 8fc4
                v39 = asuint((asfloat(v39) * asfloat(v39))); // 8fc8
                v42 = asuint((1.0f / asfloat(v43))); // 8fcc
                vcc = (0x1u == v48); // 8fd0
                m2 = (0.0f < asfloat(v46)); // 8fd4
                v34 = asuint((asfloat(v34) * asfloat(v34))); // 8fdc
                v45 = asuint(mad(asfloat(v47), asfloat(v39), asfloat(v45))); // 8fe0
                vcc = (vcc || m2); // 8fe4
                m2 = (0.0f == asfloat(v43)); // 8fe8
                v34 = vcc ? 0x0u : v34; // 8ff0
                v39 = asuint((asfloat(v42) * asfloat(v45))); // 8ff8
                v34 = m2 ? v34 : v39; // 8ffc
                v39 = asuint(saturate((asfloat(v41) + asfloat(v34)))); // 9004
                v41 = vcc ? v34 : v39; // 900c
            }
            v11 = asuint((asfloat(v11) * asfloat(v41))); // 9048
            v22 = asuint((asfloat(v22) * asfloat(v41))); // 904c
        }
        vcc = (0.0001f < asfloat(v11)); // 9050
        m2 = (0.0001f < asfloat(v22)); // 9058
        m2 = (vcc || m2); // 9064
        m30 = true; // 9068
        g11t = m2;
    }
    if (g11t)
    {
        v34 = v30 >> (0x3u & 31u); // 9080
        v39 = asuint(saturate((asfloat(v40) + asfloat(v40)))); // 9084
        v41 = 0x3u & v30; // 908c
        v42 = asuint((asfloat(v9) * asfloat(v23))); // 9090
        v34 = 0x1u & v34; // 9094
        v40 = asuint((1.0f - asfloat(v39))); // 9098
        vcc = (0x1u == v41); // 909c
        v39 = asuint((asfloat(v9) * asfloat(v24))); // 90a0
        m2 = (0.0f == asfloat(v40)); // 90a4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 90b0
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 90b8
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 90c0
        m8 = (0x1u == v34); // 90cc
        v34 = asuint((asfloat(v9) * asfloat(v25))); // 90d4
        m10 = (vcc || m8); // 90d8
        vcc = (m10 && m2); // 90dc
        v28 = asuint(mad(asfloat(s19), asfloat(v42), asfloat(v28))); // 90e4
        v29 = asuint(mad(asfloat(s19), asfloat(v34), asfloat(v29))); // 90e8
        v27 = asuint(mad(asfloat(s19), asfloat(v39), asfloat(v27))); // 90ec
        scc = s20 != 0x0u; // 90f0
        m32 = scc; // 90f4
        m10 = true; // 90f8
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 910c
            v34 = s15; // 9118
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 9130
            v34 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(s17))); // 913c
        }
        v41 = s16; // 9148
        v42 = s18; // 914c
        m10 = true; // 9150
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 9164
            v42 = s15; // 9170
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 9188
            v42 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v42))); // 9194
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 91a8
        m10 = true; // 91b0
        if (vcc)
        {
            v39 = s18; // 91bc
        }
        else
        {
            v39 = asuint(mad(asfloat(v40), asfloat(s17), asfloat(s16))); // 91cc
        }
        m10 = true; // 91d8
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 91f0
            v43 = s15; // 91fc
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 9218
            v43 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v41))); // 9224
        }
        m10 = !m2; // 9230
        cnd = m10; // 9234
        m10 = true; // 9234
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9248
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 9250
            v41 = asuint((asfloat(s17) - asfloat(s16))); // 925c
            v44 = asuint((asfloat(v9) - asfloat(s16))); // 9264
            v45 = asuint((asfloat(s18) - asfloat(v39))); // 9268
            v46 = asuint((asfloat(s19) - asfloat(v43))); // 926c
            v47 = asuint((asfloat(s15) - asfloat(v42))); // 9270
            v41 = asuint((1.0f / asfloat(v41))); // 9274
            v41 = asuint(saturate((asfloat(v44) * asfloat(v41)))); // 9278
            v44 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 9280
            v44 = asuint((asfloat(v41) * asfloat(v44))); // 9288
            v41 = asuint((asfloat(v41) * asfloat(v44))); // 928c
            v39 = asuint(mad(asfloat(v45), asfloat(v41), asfloat(v39))); // 9290
            v43 = asuint(mad(asfloat(v41), asfloat(v46), asfloat(v43))); // 9294
            v42 = asuint(mad(asfloat(v41), asfloat(v47), asfloat(v42))); // 9298
        }
        v41 = 0x3f666666u; // 92a0
        m8 = !m8; // 92a8
        m16 = true; // 92b0
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 92c4
            v41 = s8; // 92d0
        }
        v30 = v30 >> (0x6u & 31u); // 92d8
        v30 = 0x1u & v30; // 92dc
        m8 = (0x1u == v30); // 92e0
        m8 = (m8 || vcc); // 92e8
        m16 = true; // 92ec
        if (m8)
        {
            v26 = asuint((asfloat(v31) * asfloat(v25))); // 92f4
            v30 = 0x3ba3d70au; // 92f8
            v26 = asuint((asfloat(v33) * asfloat(v23) + asfloat(v26))); // 9300
            v30 = asuint((0.005f * asfloat(v38) + asfloat(v30))); // 9304
            v26 = asuint((asfloat(v32) * asfloat(v24) + asfloat(v26))); // 930c
            v26 = asuint((asfloat(v26) * asfloat(v26))); // 9310
            v26 = asuint(saturate(mad((-asfloat(v26)), asfloat(v26), 1.0f))); // 9314
            v26 = asuint((asfloat(v30) * asfloat(v26))); // 931c
            v28 = asuint(mad(asfloat(v33), asfloat(v26), asfloat(v28))); // 9320
            v29 = asuint(mad(asfloat(v31), asfloat(v26), asfloat(v29))); // 9324
            v27 = asuint(mad(asfloat(v32), asfloat(v26), asfloat(v27))); // 9328
        }
        else
        {
            v26 = 0xc20u & v26; // 9334
            m10 = (0x5u != v35); // 933c
            m8 = (0x0u == v26); // 9344
            m0 = (m0 && m8); // 934c
            m0 = (m0 && m10); // 9350
            cnd = m0; // 9354
            m0 = true; // 9354
            if (cnd)
            {
                v26 = asuint((asfloat(v31) * asfloat(v25))); // 9358
                v30 = 0x3ba3d70au; // 935c
                v26 = asuint((asfloat(v33) * asfloat(v23) + asfloat(v26))); // 9364
                v30 = asuint((0.005f * asfloat(v38) + asfloat(v30))); // 9368
                v26 = asuint((asfloat(v32) * asfloat(v24) + asfloat(v26))); // 9370
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 9374
                v26 = asuint(saturate(mad((-asfloat(v26)), asfloat(v26), 1.0f))); // 9378
                v26 = asuint((asfloat(v30) * asfloat(v26))); // 9380
                v28 = asuint(mad(asfloat(v33), asfloat(v26), asfloat(v28))); // 9384
                v29 = asuint(mad(asfloat(v31), asfloat(v26), asfloat(v29))); // 9388
                v27 = asuint(mad(asfloat(v32), asfloat(v26), asfloat(v27))); // 938c
            }
        }
        v26 = 0x3ecccccdu; // 939c
        v26 = vcc ? v26 : 0x40200000u; // 93a4
        v26 = asuint(max(asfloat(v9), asfloat(v26))); // 93ac
        v30 = asuint((asfloat(v43) * asfloat(v26))); // 93b0
        v26 = asuint(sqrt(asfloat(v42))); // 93b4
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 93bc
        cnd = m2; // 93c4
        m2 = true; // 93c4
        if (cnd)
        {
            v31 = 0x3e4ccccdu; // 93cc
            v31 = vcc ? v31 : 0x41000000u; // 93d4
            v32 = asuint(min(asfloat(v31), asfloat(v30))); // 93dc
            v31 = s8; // 93e4
        }
        else
        {
            v31 = asuint(mad(0.65f, asfloat(v40), 1.0f)); // 93f0
            s0 = s8 & 0xffffffefu; // 9400
            scc = s0 != 0u; // 9400
            v32 = s0; // 9408
            m0 = (asfloat(v40) > asfloat(v38)); // 940c
            v30 = asuint(mad(asfloat(v31), asfloat(v30), -8.0f)); // 9414
            v31 = m0 ? v32 : s8; // 941c
            v32 = asuint(mad(asfloat(v40), asfloat(v30), 8.0f)); // 9424
        }
        v33 = asuint((asfloat(s13) * asfloat(v25))); // 9430
        v25 = asuint((asfloat(s12) * asfloat(v32))); // 9434
        v30 = asuint((asfloat(s13) * asfloat(v32))); // 9438
        v32 = asuint((asfloat(s14) * asfloat(v32))); // 943c
        m8 = !vcc; // 9444
        v33 = asuint(mad(asfloat(s12), asfloat(v23), asfloat(v33))); // 9448
        v23 = 0xfffffffdu + v35; // 944c
        v33 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v33))); // 9450
        m0 = (0x1u < v23); // 9454
        v24 = 0x3c4ccccdu; // 945c
        m2 = (asfloat(0x80000000u) > asfloat(v33)); // 9464
        m0 = (m0 && m8); // 9470
        v23 = m2 ? 0x3f800000u : 0x0u; // 9474
        m8 = true; // 947c
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 9490
            v24 = s0; // 949c
        }
        v33 = 0x3f933333u; // 94bc
        v40 = asuint((asfloat(v28) - asfloat(v25))); // 94c4
        v35 = 0x40c00000u; // 94c8
        v30 = asuint((asfloat(v29) - asfloat(v30))); // 94d0
        v32 = asuint((asfloat(v27) - asfloat(v32))); // 94d4
        v25 = vcc ? v33 : 0x3fa00000u; // 94d8
        v45 = m32 ? 0x40000000u : 0x3f800000u; // 94e0
        v33 = vcc ? v35 : 0x42000000u; // 94e8
        v44 = v31 >> (0x2u & 31u); // 94f0
        v46 = v31 >> (0x9u & 31u); // 94f4
        v46 = 0x1u & v46; // 94f8
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9500
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9500
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9500
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9500
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s34 = t.x; s35 = t.y; } // 9508
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // 9510
        v35 = asuint((asfloat(s9) * asfloat(v40))); // 951c
        v42 = asuint((asfloat(s11) * asfloat(v40))); // 9520
        v43 = asuint((asfloat(s8) * asfloat(v40))); // 9524
        v50 = asuint((asfloat(s35) * asfloat(v28))); // 9528
        v28 = asuint((asfloat(s34) * asfloat(v28))); // 952c
        v35 = asuint(mad(asfloat(s13), asfloat(v30), asfloat(v35))); // 9530
        v42 = asuint(mad(asfloat(s15), asfloat(v30), asfloat(v42))); // 9534
        v43 = asuint(mad(asfloat(s12), asfloat(v30), asfloat(v43))); // 9538
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s8 = t.x; s9 = t.y; } // 953c
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s12 = t.x; s13 = t.y; } // 9544
        v35 = asuint(mad(asfloat(s17), asfloat(v32), asfloat(v35))); // 954c
        v42 = asuint(mad(asfloat(s19), asfloat(v32), asfloat(v42))); // 9550
        v43 = asuint(mad(asfloat(s16), asfloat(v32), asfloat(v43))); // 9554
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s0 = t.x; s1 = t.y; } // 9558
        v50 = asuint(mad(asfloat(s33), asfloat(v29), asfloat(v50))); // 9560
        v35 = asuint((asfloat(s21) + asfloat(v35))); // 9564
        v42 = asuint((asfloat(s23) + asfloat(v42))); // 9568
        v28 = asuint(mad(asfloat(s32), asfloat(v29), asfloat(v28))); // 956c
        v47 = asuint((-0.5f * asfloat(v35))); // 9570
        v48 = asuint((1.0f / asfloat(v42))); // 9574
        v49 = asuint((0.5f * asfloat(v42))); // 9578
        v47 = asuint((0.5f * asfloat(v42) + asfloat(v47))); // 957c
        v35 = asuint((1.0f / asfloat(v33))); // 9580
        v33 = asuint((asfloat(s20) + asfloat(v43))); // 9584
        v50 = asuint(mad(asfloat(s9), asfloat(v27), asfloat(v50))); // 958c
        v28 = asuint(mad(asfloat(s8), asfloat(v27), asfloat(v28))); // 9590
        v49 = asuint(mad(0.5f, asfloat(v33), asfloat(v49))); // 9594
        v33 = asuint(mad(asfloat(v47), asfloat(v48), (-asfloat(v4)))); // 9598
        v29 = asuint((asfloat(s1) + asfloat(v50))); // 95a0
        v28 = asuint((asfloat(s0) + asfloat(v28))); // 95a4
        m0 = true; // 95a8
        v43 = asuint(mad(asfloat(v49), asfloat(v48), (-asfloat(v10)))); // 95ac
        v42 = asuint((asfloat(v33) * asfloat(v35))); // 95b4
        v33 = asuint((asfloat(s10) * asfloat(v40))); // 95b8
        v27 = asuint((1.0f / asfloat(v29))); // 95bc
        v29 = 0x1u & v44; // 95c0
        v43 = asuint((asfloat(v43) * asfloat(v35))); // 95c4
        v40 = asuint((asfloat(s13) * asfloat(v42))); // 95c8
        v33 = asuint(mad(asfloat(s14), asfloat(v30), asfloat(v33))); // 95cc
        vcc = (0x1u == v29); // 95d0
        v30 = asuint((asfloat(s12) * asfloat(v43))); // 95d4
        v40 = asuint((asfloat(v40) * asfloat(v40))); // 95d8
        v33 = asuint(mad(asfloat(s18), asfloat(v32), asfloat(v33))); // 95dc
        v32 = asuint((asfloat(v49) * asfloat(v48))); // 95e0
        v49 = asuint((asfloat(v45) * asfloat(v42))); // 95e4
        v40 = asuint(mad(asfloat(v30), asfloat(v30), asfloat(v40))); // 95e8
        v44 = asuint((asfloat(s22) + asfloat(v33))); // 95ec
        v33 = asuint((asfloat(v47) * asfloat(v48))); // 95f0
        v30 = asuint(sqrt(asfloat(v40))); // 95f4
        v40 = asuint((asfloat(v28) * asfloat(v27))); // 95f8
        v28 = vcc ? v39 : v34; // 95fc
        v27 = 0x3f800000u; // 9600
        v29 = asuint(mad(asfloat(v44), asfloat(v48), (-asfloat(v40)))); // 9604
        v44 = asuint((asfloat(v44) * asfloat(v48))); // 960c
        v30 = asuint((1.0f / asfloat(v30))); // 9610
        v39 = asuint((asfloat(v29) * asfloat(v35))); // 9614
        v29 = vcc ? v41 : v26; // 9618
        v41 = asuint((asfloat(v45) * asfloat(v43))); // 961c
        v45 = asuint((asfloat(v45) * asfloat(v39))); // 9620
        v10 = asuint(mad(asfloat(v41), asfloat(v30), asfloat(v10))); // 9624
        v41 = asuint(mad(asfloat(v49), asfloat(v30), asfloat(v4))); // 9628
        v40 = asuint(mad(asfloat(v45), asfloat(v30), asfloat(v40))); // 9630
        v30 = 0xffffffffu; // 9634
        if (0x1u == v46)
        {
            v27 = asuint((asfloat(v44) - asfloat(v40))); // 963c
            v30 = asuint((asfloat(v40) - asfloat(v27))); // 9640
            v27 = asuint(max(abs(asfloat(v27)), asfloat(v30))); // 9644
            v30 = 0x0u; // 964c
        }
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v10))); // 965c
        v45 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v41))); // 9664
        v47 = 0x20u & v31; // 966c
        v46 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v40))); // 9670
        m24 = true; // 9678
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 9680
        s1 = 0xc00000u; // 9688
        s2 = 0x14000000u; // 9690
        s3 = 0x0u; // 9694
        s32 = s0 << 0x5u; // 969c
        s0 = 0x1b6u; // 96a0
        h8 = s32; // 96a4
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v44), asfloat(v45)), 0.0f).x); // 96b0
        vcc = (0.0f > asfloat(v44)); // 96c0
        v45 = 0x7fffffffu & v44; // 96c4
        v44 = vcc ? v26 : v29; // 96cc
        g12t = (0x0u == v47);
        g12f = !((0x0u == v47));
    }
    if (g12t)
    {
        m26 = true; // 96d8
        if (0xffffffffu == v30)
        {
            v32 = asuint((1.0f - asfloat(v45))); // 96ec
            v33 = vcc ? v28 : v34; // 96f0
            v47 = asuint((1.0f - asfloat(v46))); // 96f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 96fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 96fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 96fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 96fc
            m2 = true; // 9704
            v32 = asuint((asfloat(s23) + asfloat(v32))); // 970c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 9710
            v33 = asuint((asfloat(v33) * asfloat(v32))); // 9714
            v32 = 0x3f800000u; // 9718
            if (asfloat(v47) < asfloat(v33))
            {
                m0 = (asfloat(v45) < asfloat(v46)); // 9720
                v32 = m0 ? 0x0u : 0xbf800000u; // 9728
                v32 = asuint(mad(asfloat(v44), asfloat(v32), 1.0f)); // 9730
            }
            else
            {
                m0 = false; // 9720
            }
            m0 = false; // 9750
        }
        else
        {
            v32 = asuint((asfloat(v46) - asfloat(v45))); // 9740
            v33 = asuint((asfloat(v35) * asfloat(v27))); // 9744
            v44 = asuint((1.0f - asfloat(v44))); // 9748
            v32 = asuint(mad(asfloat(v35), asfloat(v27), asfloat(v32))); // 974c
            m0 = (abs(asfloat(v32)) < asfloat(v33)); // 9750
            v32 = m0 ? v44 : 0x3f800000u; // 9758
        }
        h8 = s32; // 9764
        v33 = asuint((asfloat(v43) + asfloat(v10))); // 976c
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 9770
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 9774
        v44 = asuint((asfloat(v25) * asfloat(v42))); // 9778
        s0 = 0x1b6u; // 977c
        s1 = 0xc00000u; // 9780
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v33))); // 9788
        s2 = 0x14000000u; // 9790
        v42 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 9794
        s3 = 0x0u; // 979c
        v40 = asuint((asfloat(v39) + asfloat(v40))); // 97a0
        v45 = asuint((asfloat(v25) * asfloat(v39))); // 97a4
        v39 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 97a8
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 97b4
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 97c0
        m2 = true; // 97c4
        m0 = (0.0f > asfloat(v42)); // 97cc
        v42 = 0x7fffffffu & v42; // 97d4
        v35 = m0 ? v26 : v29; // 97dc
        if (0xffffffffu == v30)
        {
            v46 = asuint((1.0f - asfloat(v42))); // 97f4
            v47 = m0 ? v28 : v34; // 97f8
            v48 = asuint((1.0f - asfloat(v39))); // 9800
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9808
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9808
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9808
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9808
            m8 = true; // 9814
            v46 = asuint((asfloat(s23) + asfloat(v46))); // 9818
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 981c
            v47 = asuint((asfloat(v47) * asfloat(v46))); // 9820
            v46 = 0x3f800000u; // 9824
            if (asfloat(v48) < asfloat(v47))
            {
                m0 = (asfloat(v42) < asfloat(v39)); // 982c
                v39 = m0 ? 0x0u : 0xbf800000u; // 9834
                v46 = asuint(mad(asfloat(v35), asfloat(v39), 1.0f)); // 983c
            }
            else
            {
                m0 = false; // 982c
            }
            m0 = false; // 985c
        }
        else
        {
            v39 = asuint((asfloat(v39) - asfloat(v42))); // 984c
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 9850
            v35 = asuint((1.0f - asfloat(v35))); // 9854
            v39 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v39))); // 9858
            m0 = (abs(asfloat(v39)) < asfloat(v42)); // 985c
            v46 = m0 ? v35 : 0x3f800000u; // 9864
        }
        h8 = s32; // 9870
        v39 = asuint((asfloat(v44) + asfloat(v41))); // 9878
        v44 = asuint((asfloat(v25) * asfloat(v44))); // 987c
        v35 = asuint((asfloat(v43) + asfloat(v33))); // 9880
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 9884
        s0 = 0x1b6u; // 9888
        s1 = 0xc00000u; // 988c
        v41 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v39))); // 9894
        s2 = 0x14000000u; // 989c
        v33 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // 98a0
        s3 = 0x0u; // 98a8
        v40 = asuint((asfloat(v45) + asfloat(v40))); // 98ac
        v45 = asuint((asfloat(v25) * asfloat(v45))); // 98b0
        v43 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v41)), 0.0f).x); // 98b8
        v33 = asuint((asfloat(v32) * asfloat(v46))); // 98c4
        v46 = asuint((asfloat(v25) * asfloat(v10))); // 98c8
        v41 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 98cc
        m2 = true; // 98d4
        m0 = (0.0f > asfloat(v43)); // 98dc
        v32 = 0x7fffffffu & v43; // 98e4
        v10 = m0 ? v26 : v29; // 98ec
        if (0xffffffffu == v30)
        {
            v43 = asuint((1.0f - asfloat(v32))); // 9904
            v47 = m0 ? v28 : v34; // 9908
            v48 = asuint((1.0f - asfloat(v41))); // 9910
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9918
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9918
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9918
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9918
            m8 = true; // 9924
            v43 = asuint((asfloat(s23) + asfloat(v43))); // 9928
            v49 = asuint((asfloat(s23) + asfloat(v48))); // 992c
            v48 = 0x3f800000u; // 9930
            v43 = asuint((asfloat(v47) * asfloat(v43))); // 9934
            if (asfloat(v49) < asfloat(v43))
            {
                m0 = (asfloat(v32) < asfloat(v41)); // 993c
                v32 = m0 ? 0x0u : 0xbf800000u; // 9944
                v48 = asuint(mad(asfloat(v10), asfloat(v32), 1.0f)); // 994c
            }
            else
            {
                m0 = false; // 993c
            }
            m0 = false; // 996c
        }
        else
        {
            v32 = asuint((asfloat(v41) - asfloat(v32))); // 995c
            v41 = asuint((asfloat(v46) * asfloat(v27))); // 9960
            v10 = asuint((1.0f - asfloat(v10))); // 9964
            v32 = asuint((asfloat(v46) * asfloat(v27) + asfloat(v32))); // 9968
            m0 = (abs(asfloat(v32)) < asfloat(v41)); // 996c
            v48 = m0 ? v10 : 0x3f800000u; // 9974
        }
        h8 = s32; // 9980
        v47 = asuint((asfloat(v44) + asfloat(v39))); // 9988
        v41 = asuint((asfloat(v42) + asfloat(v35))); // 998c
        v43 = asuint((asfloat(v25) * asfloat(v42))); // 9990
        v42 = asuint((asfloat(v25) * asfloat(v44))); // 9994
        s0 = 0x1b6u; // 9998
        s1 = 0xc00000u; // 999c
        s2 = 0x14000000u; // 99a4
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v41))); // 99a8
        v32 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v47))); // 99b0
        s3 = 0x0u; // 99b8
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 99bc
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v32)), 0.0f).x); // 99c4
        v32 = asuint((asfloat(v45) + asfloat(v40))); // 99d0
        v10 = asuint((asfloat(v33) * asfloat(v48))); // 99d4
        v40 = asuint((asfloat(v25) * asfloat(v46))); // 99d8
        m2 = true; // 99dc
        v35 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v32))); // 99e0
        m0 = (0.0f > asfloat(v44)); // 99ec
        v45 = 0x7fffffffu & v44; // 99f4
        v33 = m0 ? v26 : v29; // 99fc
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 9a14
            v46 = m0 ? v28 : v34; // 9a18
            v48 = asuint((1.0f - asfloat(v35))); // 9a20
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9a28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9a28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9a28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9a28
            m8 = true; // 9a34
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 9a38
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 9a3c
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 9a40
            v44 = 0x3f800000u; // 9a44
            if (asfloat(v48) < asfloat(v46))
            {
                m0 = (asfloat(v45) < asfloat(v35)); // 9a4c
                v35 = m0 ? 0x0u : 0xbf800000u; // 9a54
                v44 = asuint(mad(asfloat(v33), asfloat(v35), 1.0f)); // 9a5c
            }
            else
            {
                m0 = false; // 9a4c
            }
            m0 = false; // 9a7c
        }
        else
        {
            v35 = asuint((asfloat(v35) - asfloat(v45))); // 9a6c
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 9a70
            v33 = asuint((1.0f - asfloat(v33))); // 9a74
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 9a78
            m0 = (abs(asfloat(v35)) < asfloat(v44)); // 9a7c
            v44 = m0 ? v33 : 0x3f800000u; // 9a84
        }
        h8 = s32; // 9a90
        v35 = asuint((asfloat(v25) * asfloat(v42))); // 9a98
        v42 = asuint((asfloat(v42) + asfloat(v47))); // 9a9c
        v33 = asuint((asfloat(v25) * asfloat(v43))); // 9aa0
        v41 = asuint((asfloat(v43) + asfloat(v41))); // 9aa4
        s3 = 0x0u; // 9aa8
        s2 = 0x14000000u; // 9aac
        v45 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v42))); // 9ab0
        s1 = 0xc00000u; // 9ab8
        v43 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 9ac0
        s0 = 0x1b6u; // 9ac8
        v31 = 0x10u & v31; // 9acc
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 9ad0
        m26 = true; // 9ad4
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v43), asfloat(v45)), 0.0f).x); // 9adc
        m0 = (0x0u == v31); // 9ae8
        v31 = asuint((asfloat(v25) * asfloat(v39))); // 9af0
        v43 = asuint((asfloat(v39) + asfloat(v32))); // 9af4
        v39 = asuint((asfloat(v10) * asfloat(v44))); // 9af8
        v32 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v43))); // 9afc
        m2 = (0.0f > asfloat(v45)); // 9b08
        v45 = 0x7fffffffu & v45; // 9b10
        m8 = (m0 || m2); // 9b18
        v46 = m8 ? 0x3f800000u : 0x0u; // 9b1c
        v46 = asuint((asfloat(v29) * asfloat(v46))); // 9b24
        v10 = m2 ? v26 : v46; // 9b28
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 9b40
            v46 = m2 ? v28 : v34; // 9b44
            v47 = asuint((1.0f - asfloat(v32))); // 9b4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9b54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9b54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9b54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9b54
            m8 = true; // 9b60
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 9b64
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 9b68
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 9b6c
            v44 = 0x3f800000u; // 9b70
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v32)); // 9b78
                v32 = m2 ? 0x0u : 0xbf800000u; // 9b80
                v44 = asuint(mad(asfloat(v32), asfloat(v10), 1.0f)); // 9b88
            }
            else
            {
                m2 = false; // 9b78
            }
            m2 = false; // 9ba8
        }
        else
        {
            v32 = asuint((asfloat(v32) - asfloat(v45))); // 9b98
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 9b9c
            v10 = asuint((1.0f - asfloat(v10))); // 9ba0
            v32 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v32))); // 9ba4
            m2 = (abs(asfloat(v32)) < asfloat(v44)); // 9ba8
            v44 = m2 ? v10 : 0x3f800000u; // 9bb0
        }
        h8 = s32; // 9bbc
        v32 = asuint((asfloat(v25) * asfloat(v35))); // 9bc4
        v42 = asuint((asfloat(v35) + asfloat(v42))); // 9bc8
        v10 = asuint((asfloat(v25) * asfloat(v33))); // 9bcc
        v41 = asuint((asfloat(v33) + asfloat(v41))); // 9bd0
        s19 = 0x0u; // 9bd4
        s18 = 0x14000000u; // 9bd8
        v35 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v42))); // 9bdc
        s17 = 0xc00000u; // 9be4
        v33 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 9bec
        s16 = 0x1b6u; // 9bf4
        v43 = asuint((asfloat(v31) + asfloat(v43))); // 9bf8
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 9bfc
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 9c00
        m26 = true; // 9c04
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v35)), 0.0f).x); // 9c0c
        v33 = asuint((asfloat(v25) * asfloat(v31))); // 9c18
        v31 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 9c1c
        m2 = (0.0f > asfloat(v35)); // 9c28
        m8 = (m0 || m2); // 9c30
        v45 = m8 ? 0x3f800000u : 0x0u; // 9c34
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 9c3c
        v45 = 0x7fffffffu & v35; // 9c40
        v35 = m2 ? v26 : v46; // 9c48
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 9c60
            v46 = m2 ? v28 : v34; // 9c64
            v47 = asuint((1.0f - asfloat(v31))); // 9c6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9c74
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9c74
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9c74
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9c74
            m8 = true; // 9c80
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 9c84
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 9c88
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 9c8c
            v44 = 0x3f800000u; // 9c90
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v31)); // 9c98
                v31 = m2 ? 0x0u : 0xbf800000u; // 9ca0
                v44 = asuint(mad(asfloat(v31), asfloat(v35), 1.0f)); // 9ca8
            }
            else
            {
                m2 = false; // 9c98
            }
            m2 = false; // 9cc8
        }
        else
        {
            v31 = asuint((asfloat(v31) - asfloat(v45))); // 9cb8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 9cbc
            v35 = asuint((1.0f - asfloat(v35))); // 9cc0
            v31 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v31))); // 9cc4
            m2 = (abs(asfloat(v31)) < asfloat(v44)); // 9cc8
            v44 = m2 ? v35 : 0x3f800000u; // 9cd0
        }
        h8 = s32; // 9cdc
        v35 = asuint((asfloat(v25) * asfloat(v32))); // 9ce4
        v32 = asuint((asfloat(v32) + asfloat(v42))); // 9ce8
        v31 = asuint((asfloat(v25) * asfloat(v10))); // 9cec
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 9cf0
        s19 = 0x0u; // 9cf4
        s18 = 0x14000000u; // 9cf8
        v42 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v32))); // 9cfc
        s17 = 0xc00000u; // 9d04
        v10 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v41))); // 9d0c
        s16 = 0x1b6u; // 9d14
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 9d18
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 9d1c
        m26 = true; // 9d20
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 9d28
        v10 = asuint((asfloat(v25) * asfloat(v33))); // 9d34
        v42 = asuint((asfloat(v33) + asfloat(v43))); // 9d38
        v43 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 9d3c
        m2 = (0.0f > asfloat(v45)); // 9d48
        v45 = 0x7fffffffu & v45; // 9d50
        m8 = (m0 || m2); // 9d58
        v46 = m8 ? 0x3f800000u : 0x0u; // 9d5c
        v33 = asuint((asfloat(v29) * asfloat(v46))); // 9d64
        v33 = m2 ? v26 : v33; // 9d68
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 9d80
            v46 = m2 ? v28 : v34; // 9d84
            v47 = asuint((1.0f - asfloat(v43))); // 9d8c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9d94
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9d94
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9d94
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9d94
            m8 = true; // 9da0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 9da4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 9da8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 9dac
            v44 = 0x3f800000u; // 9db0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v43)); // 9db8
                v43 = m2 ? 0x0u : 0xbf800000u; // 9dc0
                v44 = asuint(mad(asfloat(v43), asfloat(v33), 1.0f)); // 9dc8
            }
            else
            {
                m2 = false; // 9db8
            }
            m2 = false; // 9de8
        }
        else
        {
            v43 = asuint((asfloat(v43) - asfloat(v45))); // 9dd8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 9ddc
            v33 = asuint((1.0f - asfloat(v33))); // 9de0
            v43 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v43))); // 9de4
            m2 = (abs(asfloat(v43)) < asfloat(v44)); // 9de8
            v44 = m2 ? v33 : 0x3f800000u; // 9df0
        }
        h8 = s32; // 9dfc
        v43 = asuint((asfloat(v35) + asfloat(v32))); // 9e04
        v33 = asuint((asfloat(v25) * asfloat(v35))); // 9e08
        v32 = asuint((asfloat(v25) * asfloat(v31))); // 9e0c
        v41 = asuint((asfloat(v31) + asfloat(v41))); // 9e10
        s19 = 0x0u; // 9e14
        s18 = 0x14000000u; // 9e18
        v35 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 9e1c
        s17 = 0xc00000u; // 9e24
        v31 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v41))); // 9e2c
        s16 = 0x1b6u; // 9e34
        v42 = asuint((asfloat(v10) + asfloat(v42))); // 9e38
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 9e3c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 9e40
        m26 = true; // 9e44
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v35)), 0.0f).x); // 9e4c
        v31 = asuint((asfloat(v25) * asfloat(v10))); // 9e58
        m2 = (0.0f > asfloat(v45)); // 9e60
        v45 = 0x7fffffffu & v45; // 9e68
        m8 = (m0 || m2); // 9e70
        v35 = m8 ? 0x3f800000u : 0x0u; // 9e74
        v10 = asuint((asfloat(v29) * asfloat(v35))); // 9e7c
        v35 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v42))); // 9e80
        v10 = m2 ? v26 : v10; // 9e88
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 9ea0
            v46 = m2 ? v28 : v34; // 9ea4
            v47 = asuint((1.0f - asfloat(v35))); // 9eac
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9eb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9eb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9eb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9eb4
            m8 = true; // 9ec0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 9ec4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 9ec8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 9ecc
            v44 = 0x3f800000u; // 9ed0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v35)); // 9ed8
                v35 = m2 ? 0x0u : 0xbf800000u; // 9ee0
                v44 = asuint(mad(asfloat(v35), asfloat(v10), 1.0f)); // 9ee8
            }
            else
            {
                m2 = false; // 9ed8
            }
            m2 = false; // 9f08
        }
        else
        {
            v35 = asuint((asfloat(v35) - asfloat(v45))); // 9ef8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 9efc
            v10 = asuint((1.0f - asfloat(v10))); // 9f00
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 9f04
            m2 = (abs(asfloat(v35)) < asfloat(v44)); // 9f08
            v44 = m2 ? v10 : 0x3f800000u; // 9f10
        }
        h8 = s32; // 9f1c
        v35 = asuint((asfloat(v25) * asfloat(v33))); // 9f24
        v43 = asuint((asfloat(v33) + asfloat(v43))); // 9f28
        v10 = asuint((asfloat(v25) * asfloat(v32))); // 9f2c
        v41 = asuint((asfloat(v32) + asfloat(v41))); // 9f30
        s19 = 0x0u; // 9f34
        s18 = 0x14000000u; // 9f38
        v33 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 9f3c
        s17 = 0xc00000u; // 9f44
        v32 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 9f4c
        s16 = 0x1b6u; // 9f54
        v42 = asuint((asfloat(v31) + asfloat(v42))); // 9f58
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 9f5c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 9f60
        m26 = true; // 9f64
        v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v33)), 0.0f).x); // 9f6c
        v32 = asuint((asfloat(v25) * asfloat(v31))); // 9f78
        v31 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v42))); // 9f7c
        m2 = (0.0f > asfloat(v33)); // 9f88
        m8 = (m0 || m2); // 9f90
        v45 = m8 ? 0x3f800000u : 0x0u; // 9f94
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 9f9c
        v45 = 0x7fffffffu & v33; // 9fa0
        v33 = m2 ? v26 : v46; // 9fa8
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 9fc0
            v46 = m2 ? v28 : v34; // 9fc4
            v47 = asuint((1.0f - asfloat(v31))); // 9fcc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9fd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9fd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9fd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9fd4
            m8 = true; // 9fe0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 9fe4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 9fe8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 9fec
            v44 = 0x3f800000u; // 9ff0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v31)); // 9ff8
                v31 = m2 ? 0x0u : 0xbf800000u; // a000
                v44 = asuint(mad(asfloat(v31), asfloat(v33), 1.0f)); // a008
            }
            else
            {
                m2 = false; // 9ff8
            }
            m2 = false; // a028
        }
        else
        {
            v31 = asuint((asfloat(v31) - asfloat(v45))); // a018
            v44 = asuint((asfloat(v40) * asfloat(v27))); // a01c
            v33 = asuint((1.0f - asfloat(v33))); // a020
            v31 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v31))); // a024
            m2 = (abs(asfloat(v31)) < asfloat(v44)); // a028
            v44 = m2 ? v33 : 0x3f800000u; // a030
        }
        h8 = s32; // a03c
        v33 = asuint((asfloat(v25) * asfloat(v35))); // a044
        v43 = asuint((asfloat(v35) + asfloat(v43))); // a048
        v31 = asuint((asfloat(v25) * asfloat(v10))); // a04c
        v41 = asuint((asfloat(v10) + asfloat(v41))); // a050
        s19 = 0x0u; // a054
        s18 = 0x14000000u; // a058
        v35 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // a05c
        s17 = 0xc00000u; // a064
        v10 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v41))); // a06c
        s16 = 0x1b6u; // a074
        v42 = asuint((asfloat(v32) + asfloat(v42))); // a078
        v40 = asuint((asfloat(v25) * asfloat(v40))); // a07c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // a080
        m26 = true; // a084
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v35)), 0.0f).x); // a08c
        v10 = asuint((asfloat(v25) * asfloat(v32))); // a098
        v32 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // a09c
        m2 = (0.0f > asfloat(v35)); // a0a8
        m8 = (m0 || m2); // a0b0
        v45 = m8 ? 0x3f800000u : 0x0u; // a0b4
        v46 = asuint((asfloat(v29) * asfloat(v45))); // a0bc
        v45 = 0x7fffffffu & v35; // a0c0
        v35 = m2 ? v26 : v46; // a0c8
        if (0xffffffffu == v30)
        {
            v44 = asuint((1.0f - asfloat(v45))); // a0e0
            v46 = m2 ? v28 : v34; // a0e4
            v47 = asuint((1.0f - asfloat(v32))); // a0ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a0f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a0f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a0f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a0f4
            m8 = true; // a100
            v44 = asuint((asfloat(s23) + asfloat(v44))); // a104
            v47 = asuint((asfloat(s23) + asfloat(v47))); // a108
            v46 = asuint((asfloat(v46) * asfloat(v44))); // a10c
            v44 = 0x3f800000u; // a110
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v32)); // a118
                v32 = m2 ? 0x0u : 0xbf800000u; // a120
                v44 = asuint(mad(asfloat(v32), asfloat(v35), 1.0f)); // a128
            }
            else
            {
                m2 = false; // a118
            }
            m2 = false; // a148
        }
        else
        {
            v32 = asuint((asfloat(v32) - asfloat(v45))); // a138
            v44 = asuint((asfloat(v40) * asfloat(v27))); // a13c
            v35 = asuint((1.0f - asfloat(v35))); // a140
            v32 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v32))); // a144
            m2 = (abs(asfloat(v32)) < asfloat(v44)); // a148
            v44 = m2 ? v35 : 0x3f800000u; // a150
        }
        h8 = s32; // a15c
        v35 = asuint((asfloat(v25) * asfloat(v33))); // a164
        v43 = asuint((asfloat(v33) + asfloat(v43))); // a168
        v33 = asuint((asfloat(v31) + asfloat(v41))); // a16c
        v32 = asuint((asfloat(v25) * asfloat(v31))); // a170
        s19 = 0x0u; // a174
        s18 = 0x14000000u; // a178
        v41 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // a17c
        s17 = 0xc00000u; // a184
        v31 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v33))); // a18c
        s16 = 0x1b6u; // a194
        v39 = asuint((asfloat(v39) * asfloat(v44))); // a198
        m26 = true; // a19c
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v41)), 0.0f).x); // a1a4
        v31 = asuint((asfloat(v25) * asfloat(v10))); // a1b0
        v41 = asuint((asfloat(v10) + asfloat(v42))); // a1b4
        v10 = asuint((asfloat(v25) * asfloat(v40))); // a1b8
        v42 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v41))); // a1bc
        m2 = (0.0f > asfloat(v45)); // a1c8
        v45 = 0x7fffffffu & v45; // a1d0
        m8 = (m0 || m2); // a1d8
        v46 = m8 ? 0x3f800000u : 0x0u; // a1dc
        v46 = asuint((asfloat(v29) * asfloat(v46))); // a1e4
        v44 = m2 ? v26 : v46; // a1e8
        if (0xffffffffu == v30)
        {
            v40 = asuint((1.0f - asfloat(v45))); // a200
            v46 = m2 ? v28 : v34; // a204
            v47 = asuint((1.0f - asfloat(v42))); // a20c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a214
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a214
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a214
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a214
            m8 = true; // a220
            v40 = asuint((asfloat(s23) + asfloat(v40))); // a224
            v47 = asuint((asfloat(s23) + asfloat(v47))); // a228
            v46 = asuint((asfloat(v46) * asfloat(v40))); // a22c
            v40 = 0x3f800000u; // a230
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v42)); // a238
                v40 = m2 ? 0x0u : 0xbf800000u; // a240
                v40 = asuint(mad(asfloat(v40), asfloat(v44), 1.0f)); // a248
            }
            else
            {
                m2 = false; // a238
            }
            m2 = false; // a268
        }
        else
        {
            v40 = asuint((asfloat(v42) - asfloat(v45))); // a258
            v42 = asuint((asfloat(v10) * asfloat(v27))); // a25c
            v44 = asuint((1.0f - asfloat(v44))); // a260
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // a264
            m2 = (abs(asfloat(v40)) < asfloat(v42)); // a268
            v40 = m2 ? v44 : 0x3f800000u; // a270
        }
        h8 = s32; // a27c
        v42 = asuint((asfloat(v25) * asfloat(v35))); // a284
        v35 = asuint((asfloat(v35) + asfloat(v43))); // a288
        v43 = asuint((asfloat(v25) * asfloat(v32))); // a28c
        v32 = asuint((asfloat(v32) + asfloat(v33))); // a290
        s19 = 0x0u; // a294
        s18 = 0x14000000u; // a298
        v35 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // a29c
        s17 = 0xc00000u; // a2a0
        v32 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v32))); // a2a8
        s16 = 0x1b6u; // a2ac
        m26 = true; // a2b0
        v32 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v35)), 0.0f).x); // a2b8
        v35 = asuint((asfloat(v25) * asfloat(v31))); // a2c4
        v31 = asuint((asfloat(v31) + asfloat(v41))); // a2c8
        v31 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v31))); // a2cc
        m2 = (0.0f > asfloat(v32)); // a2d4
        v32 = 0x7fffffffu & v32; // a2dc
        m0 = (m0 || m2); // a2e4
        v33 = m0 ? 0x3f800000u : 0x0u; // a2e8
        v33 = asuint((asfloat(v29) * asfloat(v33))); // a2f0
        v29 = asuint((asfloat(v39) * asfloat(v40))); // a2f4
        v26 = m2 ? v26 : v33; // a2f8
        if (0xffffffffu == v30)
        {
            v10 = asuint((1.0f - asfloat(v32))); // a310
            v28 = m2 ? v28 : v34; // a314
            v30 = asuint((1.0f - asfloat(v31))); // a31c
            m2 = true; // a320
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a328
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a328
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a328
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a328
            v10 = asuint((asfloat(s23) + asfloat(v10))); // a334
            v30 = asuint((asfloat(s23) + asfloat(v30))); // a338
            v28 = asuint((asfloat(v28) * asfloat(v10))); // a33c
            v10 = 0x3f800000u; // a340
            if (asfloat(v30) < asfloat(v28))
            {
                m0 = (asfloat(v32) < asfloat(v31)); // a348
                v10 = m0 ? 0x0u : 0xbf800000u; // a350
                v10 = asuint(mad(asfloat(v10), asfloat(v26), 1.0f)); // a358
            }
            else
            {
                m0 = false; // a348
            }
            m0 = false; // a37c
        }
        else
        {
            v10 = asuint((asfloat(v25) * asfloat(v10))); // a368
            v25 = asuint((asfloat(v31) - asfloat(v32))); // a36c
            v28 = asuint((asfloat(v10) * asfloat(v27))); // a370
            v25 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v25))); // a374
            v10 = asuint((1.0f - asfloat(v26))); // a378
            m0 = (abs(asfloat(v25)) < asfloat(v28)); // a37c
            v10 = m0 ? v10 : 0x3f800000u; // a384
        }
        v32 = asuint((asfloat(v29) * asfloat(v10))); // a390
    }
    if (g12f)
    {
        m26 = true; // a39c
        if (0xffffffffu == v30)
        {
            v31 = asuint((1.0f - asfloat(v45))); // a3b0
            v47 = vcc ? v28 : v34; // a3b4
            v48 = asuint((1.0f - asfloat(v46))); // a3b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a3c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a3c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a3c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a3c0
            m0 = true; // a3c8
            v31 = asuint((asfloat(s23) + asfloat(v31))); // a3d0
            v48 = asuint((asfloat(s23) + asfloat(v48))); // a3d4
            v47 = asuint((asfloat(v47) * asfloat(v31))); // a3d8
            v31 = 0x3f800000u; // a3dc
            if (asfloat(v48) < asfloat(v47))
            {
                vcc = (asfloat(v45) < asfloat(v46)); // a3e4
                v31 = vcc ? 0x0u : 0xbf800000u; // a3e8
                v31 = asuint(mad(asfloat(v44), asfloat(v31), 1.0f)); // a3f0
            }
            else
            {
                vcc = false; // a3e4
            }
            vcc = false; // a410
        }
        else
        {
            v31 = asuint((asfloat(v46) - asfloat(v45))); // a400
            v45 = asuint((asfloat(v35) * asfloat(v27))); // a404
            v44 = asuint((1.0f - asfloat(v44))); // a408
            v31 = asuint((asfloat(v35) * asfloat(v27) + asfloat(v31))); // a40c
            vcc = (abs(asfloat(v31)) < asfloat(v45)); // a410
            v31 = vcc ? v44 : 0x3f800000u; // a418
        }
        h8 = s32; // a420
        v44 = asuint((asfloat(v43) + asfloat(v10))); // a428
        v43 = asuint((asfloat(v25) * asfloat(v43))); // a42c
        v41 = asuint((asfloat(v42) + asfloat(v41))); // a430
        v46 = asuint((asfloat(v25) * asfloat(v42))); // a434
        s0 = 0x1b6u; // a438
        s1 = 0xc00000u; // a43c
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v44))); // a444
        s2 = 0x14000000u; // a44c
        v42 = asuint(mad(asfloat(v38), asfloat(v46), asfloat(v41))); // a450
        s3 = 0x0u; // a458
        v45 = asuint((asfloat(v39) + asfloat(v40))); // a45c
        v39 = asuint((asfloat(v25) * asfloat(v39))); // a460
        m26 = true; // a464
        v40 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v45))); // a468
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // a474
        v10 = asuint((asfloat(v25) * asfloat(v35))); // a480
        vcc = (0.0f > asfloat(v42)); // a488
        v42 = 0x7fffffffu & v42; // a48c
        v35 = vcc ? v26 : v29; // a494
        if (0xffffffffu == v30)
        {
            v47 = asuint((1.0f - asfloat(v42))); // a4a8
            v48 = vcc ? v28 : v34; // a4ac
            v49 = asuint((1.0f - asfloat(v40))); // a4b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a4b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a4b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a4b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a4b8
            m0 = true; // a4c0
            v47 = asuint((asfloat(s23) + asfloat(v47))); // a4c8
            v49 = asuint((asfloat(s23) + asfloat(v49))); // a4cc
            v48 = asuint((asfloat(v48) * asfloat(v47))); // a4d0
            v47 = 0x3f800000u; // a4d4
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v42) < asfloat(v40)); // a4dc
                v40 = vcc ? 0x0u : 0xbf800000u; // a4e0
                v47 = asuint(mad(asfloat(v35), asfloat(v40), 1.0f)); // a4e8
            }
            else
            {
                vcc = false; // a4dc
            }
            vcc = false; // a508
        }
        else
        {
            v40 = asuint((asfloat(v40) - asfloat(v42))); // a4f8
            v42 = asuint((asfloat(v10) * asfloat(v27))); // a4fc
            v35 = asuint((1.0f - asfloat(v35))); // a500
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // a504
            vcc = (abs(asfloat(v40)) < asfloat(v42)); // a508
            v47 = vcc ? v35 : 0x3f800000u; // a510
        }
        h8 = s32; // a518
        v35 = asuint((asfloat(v43) + asfloat(v44))); // a520
        v42 = asuint((asfloat(v25) * asfloat(v43))); // a524
        v40 = asuint((asfloat(v46) + asfloat(v41))); // a528
        v43 = asuint((asfloat(v25) * asfloat(v46))); // a52c
        s0 = 0x1b6u; // a530
        s1 = 0xc00000u; // a534
        v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // a53c
        s2 = 0x14000000u; // a544
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // a548
        s3 = 0x0u; // a550
        m26 = true; // a554
        v46 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v41), asfloat(v44)), 0.0f).x); // a55c
        v41 = asuint((asfloat(v39) + asfloat(v45))); // a568
        v44 = asuint((asfloat(v25) * asfloat(v39))); // a56c
        v39 = asuint((asfloat(v31) * asfloat(v47))); // a570
        v45 = asuint((asfloat(v25) * asfloat(v10))); // a574
        v31 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // a578
        vcc = (0.0f > asfloat(v46)); // a584
        v46 = 0x7fffffffu & v46; // a588
        v10 = vcc ? v26 : v29; // a590
        if (0xffffffffu == v30)
        {
            v47 = asuint((1.0f - asfloat(v46))); // a5a4
            v48 = vcc ? v28 : v34; // a5a8
            v49 = asuint((1.0f - asfloat(v31))); // a5ac
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a5b4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a5b4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a5b4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a5b4
            m0 = true; // a5bc
            v47 = asuint((asfloat(s23) + asfloat(v47))); // a5c4
            v49 = asuint((asfloat(s23) + asfloat(v49))); // a5c8
            v48 = asuint((asfloat(v48) * asfloat(v47))); // a5cc
            v47 = 0x3f800000u; // a5d0
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v46) < asfloat(v31)); // a5d8
                v31 = vcc ? 0x0u : 0xbf800000u; // a5dc
                v47 = asuint(mad(asfloat(v10), asfloat(v31), 1.0f)); // a5e4
            }
            else
            {
                vcc = false; // a5d8
            }
            vcc = false; // a604
        }
        else
        {
            v31 = asuint((asfloat(v31) - asfloat(v46))); // a5f4
            v46 = asuint((asfloat(v45) * asfloat(v27))); // a5f8
            v10 = asuint((1.0f - asfloat(v10))); // a5fc
            v31 = asuint((asfloat(v45) * asfloat(v27) + asfloat(v31))); // a600
            vcc = (abs(asfloat(v31)) < asfloat(v46)); // a604
            v47 = vcc ? v10 : 0x3f800000u; // a60c
        }
        h8 = s32; // a614
        v46 = asuint((asfloat(v42) + asfloat(v35))); // a61c
        v10 = asuint((asfloat(v25) * asfloat(v42))); // a620
        v40 = asuint((asfloat(v43) + asfloat(v40))); // a624
        v31 = asuint((asfloat(v25) * asfloat(v43))); // a628
        s0 = 0x1b6u; // a62c
        s1 = 0xc00000u; // a630
        v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v46))); // a638
        s2 = 0x14000000u; // a640
        v42 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v40))); // a644
        s3 = 0x0u; // a64c
        v43 = asuint((asfloat(v39) * asfloat(v47))); // a650
        v39 = asuint((asfloat(v25) * asfloat(v45))); // a654
        m26 = true; // a658
        v48 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v42)), 0.0f).x); // a660
        v42 = asuint((asfloat(v44) + asfloat(v41))); // a66c
        v35 = asuint((asfloat(v25) * asfloat(v44))); // a670
        v44 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v42))); // a674
        vcc = (0.0f > asfloat(v48)); // a680
        v47 = 0x7fffffffu & v48; // a684
        v41 = vcc ? v26 : v29; // a68c
        if (0xffffffffu == v30)
        {
            v45 = asuint((1.0f - asfloat(v47))); // a6a0
            v48 = vcc ? v28 : v34; // a6a4
            v49 = asuint((1.0f - asfloat(v44))); // a6a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a6b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a6b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a6b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a6b0
            m0 = true; // a6b8
            v45 = asuint((asfloat(s23) + asfloat(v45))); // a6c0
            v49 = asuint((asfloat(s23) + asfloat(v49))); // a6c4
            v48 = asuint((asfloat(v48) * asfloat(v45))); // a6c8
            v45 = 0x3f800000u; // a6cc
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v47) < asfloat(v44)); // a6d4
                v44 = vcc ? 0x0u : 0xbf800000u; // a6d8
                v45 = asuint(mad(asfloat(v41), asfloat(v44), 1.0f)); // a6e0
            }
            else
            {
                vcc = false; // a6d4
            }
            vcc = false; // a700
        }
        else
        {
            v44 = asuint((asfloat(v44) - asfloat(v47))); // a6f0
            v45 = asuint((asfloat(v39) * asfloat(v27))); // a6f4
            v41 = asuint((1.0f - asfloat(v41))); // a6f8
            v44 = asuint((asfloat(v39) * asfloat(v27) + asfloat(v44))); // a6fc
            vcc = (abs(asfloat(v44)) < asfloat(v45)); // a700
            v45 = vcc ? v41 : 0x3f800000u; // a708
        }
        v41 = asuint((asfloat(v10) + asfloat(v46))); // a718
        v40 = asuint((asfloat(v31) + asfloat(v40))); // a71c
        s0 = 0x1b6u; // a720
        s1 = 0xc00000u; // a724
        s2 = 0x14000000u; // a72c
        v32 = asuint((asfloat(v32) - asfloat(v41))); // a730
        v33 = asuint((asfloat(v33) - asfloat(v40))); // a734
        s3 = 0x0u; // a738
        v32 = asuint(mad(asfloat(v38), asfloat(v32), asfloat(v41))); // a73c
        v33 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v40))); // a744
        v32 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v33)), 0.0f).x); // a750
        vcc = (0.0f > asfloat(v32)); // a760
        v32 = asuint((asfloat(v43) * asfloat(v45))); // a764
    }
    // a768: whether some lane of the console wave has the bit
    if (g12f && vcc) wave_words[7u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g12f) scc = wave_words[7u + own * WORDS] != 0u;
    if (g12f)
    {
        if (scc)
        {
            v33 = asuint((asfloat(v35) + asfloat(v42))); // a770
            s33 = 0x4u; // a774
            [loop] for (;;)
            {
                h8 = s32; // a778
                v44 = asuint((asfloat(v25) * asfloat(v10))); // a780
                v43 = asuint((asfloat(v25) * asfloat(v31))); // a784
                s0 = 0x1b6u; // a788
                s1 = 0xc00000u; // a78c
                s2 = 0x14000000u; // a794
                v10 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // a798
                v31 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // a7a0
                s3 = 0x0u; // a7a8
                m26 = true; // a7ac
                v31 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v31)), 0.0f).x); // a7b4
                v10 = asuint((asfloat(v25) * asfloat(v35))); // a7c0
                v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v33))); // a7c4
                vcc = (0.0f > asfloat(v31)); // a7d0
                v42 = vcc ? 0x3f800000u : 0x0u; // a7d4
                v45 = asuint((asfloat(v29) * asfloat(v42))); // a7dc
                v42 = asuint((asfloat(v25) * asfloat(v39))); // a7e0
                v39 = 0x7fffffffu & v31; // a7e4
                v31 = vcc ? v26 : v45; // a7ec
                if (0xffffffffu == v30)
                {
                    v45 = asuint((1.0f - asfloat(v39))); // a800
                    v46 = vcc ? v28 : v34; // a804
                    v47 = asuint((1.0f - asfloat(v35))); // a808
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a810
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a810
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a810
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a810
                    m0 = true; // a818
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // a820
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // a824
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // a828
                    v45 = 0x3f800000u; // a82c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v39) < asfloat(v35)); // a838
                        v35 = vcc ? 0x0u : 0xbf800000u; // a83c
                        v45 = asuint(mad(asfloat(v35), asfloat(v31), 1.0f)); // a844
                    }
                    else
                    {
                        vcc = false; // a838
                    }
                    vcc = false; // a870
                }
                else
                {
                    v35 = asuint((asfloat(v35) - asfloat(v39))); // a860
                    v39 = asuint((asfloat(v27) * asfloat(v42))); // a864
                    v31 = asuint((1.0f - asfloat(v31))); // a868
                    v35 = asuint((asfloat(v27) * asfloat(v42) + asfloat(v35))); // a86c
                    vcc = (abs(asfloat(v35)) < asfloat(v39)); // a870
                    v45 = vcc ? v31 : 0x3f800000u; // a878
                }
                h8 = s32; // a884
                v31 = asuint((asfloat(v44) + asfloat(v41))); // a88c
                v35 = asuint((asfloat(v43) + asfloat(v40))); // a890
                v40 = asuint((asfloat(v25) * asfloat(v43))); // a894
                v41 = asuint((asfloat(v25) * asfloat(v44))); // a898
                s0 = 0x1b6u; // a89c
                s1 = 0xc00000u; // a8a0
                s2 = 0x14000000u; // a8a8
                v43 = asuint(mad(asfloat(v38), asfloat(v40), asfloat(v35))); // a8ac
                v39 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v31))); // a8b4
                s3 = 0x0u; // a8bc
                v33 = asuint((asfloat(v10) + asfloat(v33))); // a8c0
                m26 = true; // a8c4
                v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v39), asfloat(v43)), 0.0f).x); // a8cc
                v39 = asuint((asfloat(v25) * asfloat(v10))); // a8d8
                v10 = asuint((asfloat(v32) * asfloat(v45))); // a8dc
                v32 = asuint((asfloat(v25) * asfloat(v42))); // a8e0
                vcc = (0.0f > asfloat(v44)); // a8e8
                v45 = 0x7fffffffu & v44; // a8ec
                v43 = vcc ? 0x3f800000u : 0x0u; // a8f4
                v46 = asuint((asfloat(v29) * asfloat(v43))); // a8fc
                v43 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v33))); // a900
                v42 = vcc ? v26 : v46; // a908
                if (0xffffffffu == v30)
                {
                    v44 = asuint((1.0f - asfloat(v45))); // a920
                    v46 = vcc ? v28 : v34; // a924
                    v47 = asuint((1.0f - asfloat(v43))); // a928
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // a930
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a930
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a930
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a930
                    m0 = true; // a938
                    v44 = asuint((asfloat(s23) + asfloat(v44))); // a940
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // a944
                    v46 = asuint((asfloat(v46) * asfloat(v44))); // a948
                    v44 = 0x3f800000u; // a94c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v45) < asfloat(v43)); // a958
                        v43 = vcc ? 0x0u : 0xbf800000u; // a95c
                        v44 = asuint(mad(asfloat(v43), asfloat(v42), 1.0f)); // a964
                    }
                    else
                    {
                        vcc = false; // a958
                    }
                    vcc = false; // a990
                }
                else
                {
                    v43 = asuint((asfloat(v43) - asfloat(v45))); // a980
                    v44 = asuint((asfloat(v27) * asfloat(v32))); // a984
                    v42 = asuint((1.0f - asfloat(v42))); // a988
                    v43 = asuint((asfloat(v27) * asfloat(v32) + asfloat(v43))); // a98c
                    vcc = (abs(asfloat(v43)) < asfloat(v44)); // a990
                    v44 = vcc ? v42 : 0x3f800000u; // a998
                }
                h8 = s32; // a9a4
                v31 = asuint((asfloat(v41) + asfloat(v31))); // a9ac
                v35 = asuint((asfloat(v40) + asfloat(v35))); // a9b0
                v43 = asuint((asfloat(v25) * asfloat(v41))); // a9b4
                v42 = asuint((asfloat(v25) * asfloat(v40))); // a9b8
                s0 = 0x1b6u; // a9bc
                s1 = 0xc00000u; // a9c0
                s2 = 0x14000000u; // a9c8
                v40 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v31))); // a9cc
                v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v35))); // a9d4
                s3 = 0x0u; // a9dc
                s33 = s33 + 0x1u; // a9e0
                m26 = true; // a9e4
                v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v40), asfloat(v41)), 0.0f).x); // a9ec
                v40 = asuint((asfloat(v39) + asfloat(v33))); // a9f8
                v41 = asuint((asfloat(v25) * asfloat(v39))); // a9fc
                v33 = asuint((asfloat(v10) * asfloat(v44))); // aa00
                v39 = asuint((asfloat(v25) * asfloat(v32))); // aa04
                v32 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v40))); // aa08
                vcc = (0.0f > asfloat(v45)); // aa14
                v44 = 0x7fffffffu & v45; // aa18
                v46 = vcc ? 0x3f800000u : 0x0u; // aa20
                v46 = asuint((asfloat(v29) * asfloat(v46))); // aa28
                v10 = vcc ? v26 : v46; // aa2c
                if (0xffffffffu == v30)
                {
                    v45 = asuint((1.0f - asfloat(v44))); // aa40
                    v46 = vcc ? v28 : v34; // aa44
                    v47 = asuint((1.0f - asfloat(v32))); // aa48
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // aa50
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // aa50
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // aa50
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // aa50
                    m0 = true; // aa58
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // aa60
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // aa64
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // aa68
                    v45 = 0x3f800000u; // aa6c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v44) < asfloat(v32)); // aa78
                        v32 = vcc ? 0x0u : 0xbf800000u; // aa7c
                        v45 = asuint(mad(asfloat(v32), asfloat(v10), 1.0f)); // aa84
                    }
                    else
                    {
                        vcc = false; // aa78
                    }
                    vcc = false; // aab0
                }
                else
                {
                    v32 = asuint((asfloat(v32) - asfloat(v44))); // aaa0
                    v44 = asuint((asfloat(v27) * asfloat(v39))); // aaa4
                    v10 = asuint((1.0f - asfloat(v10))); // aaa8
                    v32 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v32))); // aaac
                    vcc = (abs(asfloat(v32)) < asfloat(v44)); // aab0
                    v45 = vcc ? v10 : 0x3f800000u; // aab8
                }
                h8 = s32; // aac4
                v32 = asuint((asfloat(v43) + asfloat(v31))); // aacc
                v44 = asuint((asfloat(v42) + asfloat(v35))); // aad0
                v31 = asuint((asfloat(v25) * asfloat(v42))); // aad4
                v10 = asuint((asfloat(v25) * asfloat(v43))); // aad8
                s0 = 0x1b6u; // aadc
                s1 = 0xc00000u; // aae0
                s2 = 0x14000000u; // aae8
                v42 = asuint(mad(asfloat(v38), asfloat(v31), asfloat(v44))); // aaec
                v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v32))); // aaf4
                s3 = 0x0u; // aafc
                v40 = asuint((asfloat(v41) + asfloat(v40))); // ab00
                v39 = asuint((asfloat(v25) * asfloat(v39))); // ab04
                s33 = s33 + 0x1u; // ab08
                m26 = true; // ab0c
                v43 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v42)), 0.0f).x); // ab14
                v35 = asuint((asfloat(v25) * asfloat(v41))); // ab20
                v41 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v40))); // ab24
                vcc = (0.0f > asfloat(v43)); // ab30
                v43 = 0x7fffffffu & v43; // ab34
                v42 = vcc ? 0x3f800000u : 0x0u; // ab3c
                v46 = asuint((asfloat(v29) * asfloat(v42))); // ab44
                v42 = asuint((asfloat(v33) * asfloat(v45))); // ab48
                v33 = vcc ? v26 : v46; // ab4c
                if (0xffffffffu == v30)
                {
                    v45 = asuint((1.0f - asfloat(v43))); // ab60
                    v46 = vcc ? v28 : v34; // ab64
                    v47 = asuint((1.0f - asfloat(v41))); // ab68
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ab70
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ab70
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ab70
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ab70
                    m0 = true; // ab78
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // ab80
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // ab84
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // ab88
                    v45 = 0x3f800000u; // ab8c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v43) < asfloat(v41)); // ab98
                        v41 = vcc ? 0x0u : 0xbf800000u; // ab9c
                        v45 = asuint(mad(asfloat(v41), asfloat(v33), 1.0f)); // aba4
                    }
                    else
                    {
                        vcc = false; // ab98
                    }
                    vcc = false; // abd0
                }
                else
                {
                    v41 = asuint((asfloat(v41) - asfloat(v43))); // abc0
                    v43 = asuint((asfloat(v27) * asfloat(v39))); // abc4
                    v33 = asuint((1.0f - asfloat(v33))); // abc8
                    v41 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v41))); // abcc
                    vcc = (abs(asfloat(v41)) < asfloat(v43)); // abd0
                    v45 = vcc ? v33 : 0x3f800000u; // abd8
                }
                s0 = s33 + 0x1u; // abe4
                v33 = asuint((asfloat(v35) + asfloat(v40))); // abe8
                v41 = asuint((asfloat(v10) + asfloat(v32))); // abec
                v40 = asuint((asfloat(v31) + asfloat(v44))); // abf0
                v32 = asuint((asfloat(v42) * asfloat(v45))); // abf4
                s33 = s0 + 0x1u; // abf8
                scc = s33 == 0xcu; // abfc
                if (scc) break;
            }
        }
    }
    if (g11t)
    {
        v10 = asuint((-1.0f + asfloat(v32))); // ac08
        v9 = asuint(saturate((asfloat(v9) * asfloat(v24)))); // ac0c
        v10 = asuint(mad(asfloat(v23), asfloat(v10), 1.0f)); // ac14
        v23 = asuint((asfloat(v32) - asfloat(v10))); // ac1c
        v10 = asuint(saturate(mad(asfloat(v9), asfloat(v23), asfloat(v10)))); // ac20
        v11 = asuint((asfloat(v11) * asfloat(v10))); // ac28
        v22 = asuint((asfloat(v22) * asfloat(v10))); // ac2c
    }
    if (g3f)
    {
        v9 = asuint((1.0f - asfloat(v11))); // ac3c
        v10 = asuint((1.0f - asfloat(v22))); // ac40
        v23 = asuint((1.0f - asfloat(v8))); // ac44
        v24 = asuint((1.0f - asfloat(v37))); // ac48
        v25 = asuint((1.0f - asfloat(v36))); // ac4c
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // ac54
        v11 = asuint(mad(asfloat(s0), asfloat(v9), asfloat(v11))); // ac60
        v22 = asuint(mad(asfloat(s0), asfloat(v10), asfloat(v22))); // ac64
        v8 = asuint(mad(asfloat(s0), asfloat(v23), asfloat(v8))); // ac68
        v37 = asuint(mad(asfloat(s0), asfloat(v24), asfloat(v37))); // ac6c
        v36 = asuint(mad(asfloat(s0), asfloat(v25), asfloat(v36))); // ac70
    }
    if (g2f)
    {
        v9 = v37; // ac78
        v10 = v36; // ac7c
    }
    if (g1t)
    {
        v20 = (v20 ^ 0x1u) + s86; // ac8c
        v23 = asuint(tex(e_0_4a0).Load(int3(int2(v1, v0), 0)).x); // aca0
        v24 = asuint(tex(e_0_4a0).Load(int3(int2(v20, v0), 0)).x); // acac
        s0 = buf(e_1_80).Load(b_1_80 + 8u); // acb8
        v23 = asuint((asfloat(v99) - asfloat(v23))); // acc4
        v24 = asuint((asfloat(v99) - asfloat(v24))); // accc
        v23 = asuint((1.0f / asfloat(v23))); // acd0
        v24 = asuint((1.0f / asfloat(v24))); // acd4
        v23 = asuint((asfloat(s0) * asfloat(v23))); // acdc
        v24 = asuint((asfloat(s0) * asfloat(v24))); // ace0
        v25 = asuint(min(asfloat(v24), asfloat(v23))); // ace4
    }
    // ace8: the least and the greatest over the console wave
    if (g1t)
    {
        float lo = asfloat(v25);
        float hi = max(asfloat(v24), asfloat(v23));
        if (!is_nan(lo)) InterlockedMin(wave_words[8u + own * WORDS], order_of(lo));
        if (!is_nan(hi)) InterlockedMax(wave_words[9u + own * WORDS], order_of(hi));
    }
    GroupMemoryBarrierWithGroupSync();
    if (g1t)
    {
        s2 = asuint(of_order(wave_words[8u + own * WORDS]));
        s3 = asuint(of_order(wave_words[9u + own * WORDS]));
    }
    if (g1t)
    {
        v25 = asuint((1.0f / abs(asfloat(s2)))); // ad9c
        v25 = asuint(mad((-abs(asfloat(s3))), asfloat(v25), 1.0f)); // ada4
        m0 = (0.01f > abs(asfloat(v25))); // adac
        v25 = 0xffffffffu; // adb8
        vcc = m0; // adbc
        if (!vcc)
        {
            v23 = asuint((1.0f / abs(asfloat(v23)))); // adc4
            v23 = asuint(mad((-abs(asfloat(v24))), asfloat(v23), 1.0f)); // adcc
            m0 = !(0.01f < abs(asfloat(v23))); // add4
            v25 = m0 ? 0xffffffffu : 0x0u; // ade0
        }
        vcc = (0xffffffffu == v25); // ade8
        v23 = 0x0u; // adec
        m0 = !vcc; // adf0
        m16 = true; // adf4
        if (m0)
        {
            v23 = 0x1u; // ae04
            s0 = buf(e_1_e0).Load(b_1_e0 + 396u); // ae0c
            scc = s0 == 0x0u; // ae18
            if (!scc)
            {
                v23 = 0x0u; // ae38
                s2 = s86 >> 0x4u; // ae4c
                s3 = s87 >> 0x4u; // ae50
                v23 = s2; // ae54
                v24 = s3; // ae58
                v23 = utex(e_1_a0).Load(int3(int2(v23, v24), 0)).x; // ae60
                s2 = v23; // ae70
                s2 = (s2 >> 6u) & 0x1u; // ae74
                v23 = s2; // ae7c
                s0 = v23; // ae84
                scc = s0 != 0x0u; // ae88
                s0 = scc ? 0x1u : 0x0u; // ae8c
                v23 = s0; // ae90
            }
        }
        m60 = true; // ae98
        g13t = (0x0u != v23);
    }
    if (g13t)
    {
        v36 = asuint(float(int(v20))); // aeac
        v16 = asuint((1.0f - asfloat(v16))); // aec0
        v30 = uint(asfloat(v36)); // aec4
        v28 = asuint((0.5f + asfloat(v36))); // aec8
        v16 = asuint((asfloat(s83) + asfloat(v16))); // aecc
        { float4 t = tex(e_0_680).Load(int3(int2(v30, v5), 0)); v22 = asuint(t.x); v23 = asuint(t.y); v24 = asuint(t.z); v25 = asuint(t.w); } // aed4
        v26 = asuint(tex(e_0_3c0).Load(int3(int2(v30, v5), 0)).w); // aefc
        { float4 t = tex(e_0_560).Load(int3(int2(v30, v5), 0)); v41 = asuint(t.x); v42 = asuint(t.z); v43 = asuint(t.w); } // af08
        v29 = asuint(tex(e_0_540).Load(int3(int2(v30, v5), 0)).x); // af18
        { float4 t = tex(e_0_440).Load(int3(int2(v30, v5), 0)); v31 = asuint(t.y); v32 = asuint(t.z); v33 = asuint(t.w); } // af24
        v27 = utex(e_0_320).Load(int3(int2(v30, v5), 0)).y; // af30
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // af54
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // af54
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // af5c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // af5c
        s0 = 0x40b84a12u; // af64
        v16 = asuint((asfloat(s15) * asfloat(v16))); // af70
        v23 = asuint((255.0f * asfloat(v23))); // af78
        v24 = asuint((255.0f * asfloat(v24))); // af80
        v25 = asuint((255.0f * asfloat(v25))); // af88
        v26 = asuint((255.0f * asfloat(v26))); // af94
        v23 = uint(asfloat(v23)); // af9c
        v24 = uint(asfloat(v24)); // afa0
        v23 = (v24 << (0x8u & 31u)) | v23; // afa4
        v24 = uint(asfloat(v25)); // afac
        v24 = (v24 << (0x10u & 31u)) | v23; // afb0
        v23 = 0xfffu & v23; // afb8
        v24 = (v24 >> 12u) & 0xfffu; // afc0
        v23 = asuint(float(v23)); // afc8
        v24 = asuint(float(v24)); // afcc
        v25 = asuint(mad(0.0004884005f, asfloat(v23), -1.0f)); // afd0
        v24 = asuint(mad(0.0004884005f, asfloat(v24), -1.0f)); // afdc
        v23 = asuint((1.0f - abs(asfloat(v25)))); // afe8
        vcc = (0.0f <= asfloat(v24)); // aff0
        v40 = asuint((asfloat(v23) - abs(asfloat(v24)))); // aff4
        v23 = asuint((asfloat(s78) * asfloat(v28))); // affc
        v28 = asuint(saturate((-asfloat(v40)))); // b000
        v34 = asuint(mad(asfloat(v23), 2.0f, -1.0f)); // b008
        v35 = vcc ? asuint((-asfloat(v28))) : v28; // b010
        vcc = (0.0f <= asfloat(v25)); // b018
        v34 = asuint((asfloat(s82) + asfloat(v34))); // b01c
        v44 = asuint((asfloat(v35) + asfloat(v24))); // b020
        v28 = vcc ? asuint((-asfloat(v28))) : v28; // b024
        v24 = asuint((asfloat(s11) * asfloat(v34))); // b02c
        v34 = asuint((255.0f * asfloat(v43))); // b034
        v35 = asuint(mad(asfloat(v41), 2.0f, -1.0f)); // b03c
        v45 = asuint((asfloat(v28) + asfloat(v25))); // b044
        v25 = asuint((asfloat(v44) * asfloat(v44))); // b048
        v12 = asuint(mad(asfloat(s8), asfloat(v24), asfloat(v12))); // b04c
        v14 = asuint(mad(asfloat(s9), asfloat(v24), asfloat(v14))); // b050
        v13 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v13))); // b054
        v24 = asuint(mad(asfloat(v41), asfloat(s0), -2.879521f)); // b058
        v25 = asuint(mad(asfloat(v45), asfloat(v45), asfloat(v25))); // b064
        v12 = asuint(mad(asfloat(s12), asfloat(v16), asfloat(v12))); // b068
        v14 = asuint(mad(asfloat(s13), asfloat(v16), asfloat(v14))); // b06c
        v28 = asuint((255.0f * asfloat(v42))); // b070
        v24 = asuint((asfloat(v24) * abs(asfloat(v35)))); // b078
        v25 = asuint(mad(asfloat(v40), asfloat(v40), asfloat(v25))); // b080
        v39 = asuint((asfloat(s18) * asfloat(v12))); // b084
        v38 = asuint((asfloat(s17) * asfloat(v12))); // b088
        v37 = asuint((asfloat(s16) * asfloat(v12))); // b08c
        v13 = asuint(mad(asfloat(s14), asfloat(v16), asfloat(v13))); // b090
        v43 = asuint(rsqrt(asfloat(v25))); // b094
        v39 = asuint(mad(asfloat(s22), asfloat(v14), asfloat(v39))); // b098
        v38 = asuint(mad(asfloat(s21), asfloat(v14), asfloat(v38))); // b09c
        v37 = asuint(mad(asfloat(s20), asfloat(v14), asfloat(v37))); // b0a0
        v25 = uint(asfloat(v26)); // b0a4
        v26 = uint(asfloat(v34)); // b0a8
        v35 = uint(asfloat(v28)); // b0ac
        v42 = asuint((asfloat(s89) * asfloat(v24))); // b0b0
        v28 = 0x0u; // b0b4
        v34 = 0x1fu & v25; // b0b8
        v39 = asuint(mad(asfloat(s74), asfloat(v13), asfloat(v39))); // b0bc
        v35 = (v26 << (0x8u & 31u)) | v35; // b0c0
        v38 = asuint(mad(asfloat(s73), asfloat(v13), asfloat(v38))); // b0c8
        v37 = asuint(mad(asfloat(s72), asfloat(v13), asfloat(v37))); // b0cc
        v16 = 0x7fffffffu & v29; // b0d4
        v24 = asuint(mul_leg(asfloat(v43), asfloat(v40))); // b0dc
        v25 = asuint(mul_leg(asfloat(v44), asfloat(v43))); // b0e0
        v26 = asuint(mul_leg(asfloat(v45), asfloat(v43))); // b0e4
        m0 = true; // b0e8
        if (0x0u != v34)
        {
            v28 = 0x1u; // b0f4
            m2 = true; // b0f8
            if (0x1u != v34)
            {
                v28 = 0x4u; // b104
                m8 = true; // b108
                if (0x2u != v34)
                {
                    v28 = 0x2u; // b114
                    m10 = true; // b118
                    if (0x3u != v34)
                    {
                        v28 = 0x40u; // b124
                        m12 = true; // b128
                        if (0x4u != v34)
                        {
                            v28 = 0x10u; // b134
                            m14 = true; // b138
                            if (0x5u != v34)
                            {
                                v28 = 0x80u; // b144
                                m16 = true; // b14c
                                if (0x6u != v34)
                                {
                                    v28 = 0x8u; // b158
                                    m18 = true; // b15c
                                    if (0x7u != v34)
                                    {
                                        v28 = 0x1000u; // b168
                                        m20 = true; // b170
                                        if (0x8u != v34)
                                        {
                                            v28 = 0x200u; // b17c
                                            m22 = true; // b184
                                            if (0x9u != v34)
                                            {
                                                v28 = 0x4000u; // b190
                                                m24 = true; // b198
                                                if (0xau != v34)
                                                {
                                                    v28 = 0x8000u; // b1a4
                                                    m26 = true; // b1ac
                                                    if (0xbu != v34)
                                                    {
                                                        v28 = 0x18000u; // b1b8
                                                        m28 = true; // b1c0
                                                        if (0xcu != v34)
                                                        {
                                                            v28 = 0x40000u; // b1cc
                                                            m30 = true; // b1d4
                                                            if (0x1cu != v34)
                                                            {
                                                                v28 = 0x2020u; // b1e0
                                                                m32 = true; // b1e8
                                                                if (0x1du != v34)
                                                                {
                                                                    v28 = 0x5u; // b1f4
                                                                    m34 = true; // b1f8
                                                                    if (0xdu != v34)
                                                                    {
                                                                        v28 = 0x8001u; // b204
                                                                        m36 = true; // b20c
                                                                        if (0xeu != v34)
                                                                        {
                                                                            v28 = 0x18001u; // b218
                                                                            m38 = true; // b220
                                                                            if (0xfu != v34)
                                                                            {
                                                                                v28 = 0x3u; // b22c
                                                                                m40 = true; // b230
                                                                                if (0x10u != v34)
                                                                                {
                                                                                    v28 = 0x1001u; // b23c
                                                                                    m42 = true; // b244
                                                                                    if (0x11u != v34)
                                                                                    {
                                                                                        v28 = 0xcu; // b250
                                                                                        m44 = true; // b254
                                                                                        if (0x12u != v34)
                                                                                        {
                                                                                            v28 = 0x2cu; // b260
                                                                                            m46 = true; // b264
                                                                                            if (0x13u != v34)
                                                                                            {
                                                                                                v28 = 0xau; // b270
                                                                                                m52 = true; // b274
                                                                                                if (0x14u != v34)
                                                                                                {
                                                                                                    v28 = 0x422u; // b280
                                                                                                    m54 = true; // b288
                                                                                                    if (0x15u != v34)
                                                                                                    {
                                                                                                        v28 = 0x622u; // b294
                                                                                                        m62 = true; // b29c
                                                                                                        if (0x16u != v34)
                                                                                                        {
                                                                                                            v28 = 0x240u; // b2a8
                                                                                                            m64 = true; // b2b0
                                                                                                            if (0x17u != v34)
                                                                                                            {
                                                                                                                v28 = 0x8040u; // b2bc
                                                                                                                m66 = true; // b2c4
                                                                                                                if (0x18u != v34)
                                                                                                                {
                                                                                                                    v28 = 0x8200u; // b2cc
                                                                                                                    m68 = true; // b2d4
                                                                                                                    if (0x19u != v34)
                                                                                                                    {
                                                                                                                        vcc = (0x1bu == v34); // b2dc
                                                                                                                        v28 = vcc ? 0x21010u : 0x0u; // b2e0
                                                                                                                        vcc = (0x1au != v34); // b2ec
                                                                                                                        v28 = vcc ? v28 : 0x21000u; // b2f0
                                                                                                                    }
                                                                                                                    else
                                                                                                                    {
                                                                                                                        vcc = false; // b2dc
                                                                                                                        vcc = false; // b2ec
                                                                                                                    }
                                                                                                                }
                                                                                                                else
                                                                                                                {
                                                                                                                    m68 = false; // b2d4
                                                                                                                    vcc = false; // b2dc
                                                                                                                    vcc = false; // b2ec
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
        v29 = asuint(float(int(v30))); // b2fc
        v16 = asuint((asfloat(v99) - asfloat(v16))); // b308
        v45 = v33; // b310
        m24 = true; // b314
        vcc = (asfloat(v29) == asfloat(v98)); // b318
        v16 = asuint((1.0f / asfloat(v16))); // b31c
        v40 = vcc ? 0xffffffffu : 0x1u; // b320
        v43 = v40 + v30; // b328
        vcc = (v40 != v15); // b32c
        v43 = med3_i(v43, 0x0u, s77); // b330
        v15 = vcc ? 0xbf800000u : 0x3f800000u; // b338
        v18 = asuint(tex(e_0_540).Load(int3(int2(v43, v18), 0)).x); // b344
        v43 = med3_i(v30, 0x0u, s77); // b350
        v43 = asuint(tex(e_0_540).Load(int3(int2(v43, v17), 0)).x); // b358
        v17 = asuint((asfloat(v19) + asfloat(v19))); // b36c
        v19 = asuint(((asfloat(v29) + 0.5f) * 2.0f)); // b370
        v29 = asuint((float(int(v40)) * 2.0f)); // b378
        v17 = asuint(mad((-asfloat(v17)), asfloat(s79), 1.0f)); // b380
        v19 = asuint(mad(asfloat(v19), asfloat(s78), -1.0f)); // b388
        v44 = asuint(mad(asfloat(s49), asfloat(v17), asfloat(s50))); // b390
        v21 = asuint((asfloat(v17) - asfloat(v21))); // b398
        v29 = asuint(mad(asfloat(v29), asfloat(s78), asfloat(v19))); // b39c
        v44 = asuint(mad(asfloat(s48), asfloat(v29), asfloat(v44))); // b3a4
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 8u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // b3ac
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 24u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // b3ac
        v46 = asuint(mad(asfloat(s11), asfloat(v17), asfloat(s12))); // b3b8
        v47 = asuint(mad(asfloat(s14), asfloat(v17), asfloat(s15))); // b3c0
        v48 = asuint(mad(asfloat(s11), asfloat(v21), asfloat(s12))); // b3c8
        v16 = asuint(mul_leg(asfloat(s8), asfloat(v16))); // b3d0
        v46 = asuint(mad(asfloat(s10), asfloat(v29), asfloat(v46))); // b3d4
        v47 = asuint(mad(asfloat(s13), asfloat(v29), asfloat(v47))); // b3d8
        v29 = asuint(mad(asfloat(s49), asfloat(v21), asfloat(s50))); // b3dc
        v21 = asuint(mad(asfloat(s14), asfloat(v21), asfloat(s15))); // b3e4
        v48 = asuint(mad(asfloat(s10), asfloat(v19), asfloat(v48))); // b3ec
        v29 = asuint(mad(asfloat(s48), asfloat(v19), asfloat(v29))); // b3f0
        v21 = asuint(mad(asfloat(s13), asfloat(v19), asfloat(v21))); // b3f4
        v19 = asuint((asfloat(v16) * asfloat(v13))); // b3f8
        v17 = asuint((asfloat(v99) - abs(asfloat(v18)))); // b400
        v18 = asuint((asfloat(v16) * asfloat(v14))); // b408
        v17 = asuint((1.0f / asfloat(v17))); // b40c
        v43 = asuint((asfloat(v99) - abs(asfloat(v43)))); // b414
        v43 = asuint((1.0f / asfloat(v43))); // b41c
        v49 = asuint(mul_leg(asfloat(s8), asfloat(v17))); // b420
        v17 = asuint((asfloat(v16) * asfloat(v12))); // b424
        v47 = asuint(mad(asfloat(v47), asfloat(v49), (-asfloat(v18)))); // b428
        v43 = asuint(mul_leg(asfloat(s8), asfloat(v43))); // b430
        v44 = asuint(mad(asfloat(v44), asfloat(v49), (-asfloat(v19)))); // b434
        v46 = asuint(mad(asfloat(v46), asfloat(v49), (-asfloat(v17)))); // b43c
        v29 = asuint(mad(asfloat(v29), asfloat(v43), (-asfloat(v19)))); // b444
        v48 = asuint(mad(asfloat(v48), asfloat(v43), (-asfloat(v17)))); // b44c
        v21 = asuint(mad(asfloat(v21), asfloat(v43), (-asfloat(v18)))); // b454
        v43 = asuint((asfloat(v29) * asfloat(v47))); // b45c
        v43 = asuint(mad(asfloat(v21), asfloat(v44), (-asfloat(v43)))); // b460
        v44 = asuint((asfloat(v48) * asfloat(v44))); // b468
        v21 = asuint((asfloat(v21) * asfloat(v46))); // b46c
        v29 = asuint(mad(asfloat(v29), asfloat(v46), (-asfloat(v44)))); // b470
        v21 = asuint(mad(asfloat(v48), asfloat(v47), (-asfloat(v21)))); // b478
        v44 = asuint((asfloat(v29) * asfloat(v29))); // b480
        v44 = asuint(mad(asfloat(v43), asfloat(v43), asfloat(v44))); // b484
        v44 = asuint(mad(asfloat(v21), asfloat(v21), asfloat(v44))); // b488
        v44 = asuint(rsqrt(asfloat(v44))); // b48c
        v15 = asuint(mul_leg(asfloat(v44), asfloat(v15))); // b490
        v29 = asuint((asfloat(v15) * asfloat(v29))); // b494
        v43 = asuint((asfloat(v15) * asfloat(v43))); // b498
        v44 = asuint((asfloat(v15) * asfloat(v21))); // b49c
        v40 = asuint((asfloat(v29) * asfloat(v29))); // b4a0
        v40 = asuint(mad(asfloat(v43), asfloat(v43), asfloat(v40))); // b4a4
        v40 = asuint(mad(asfloat(v44), asfloat(v44), asfloat(v40))); // b4a8
        v46 = asuint(rsqrt(asfloat(v40))); // b4ac
        v40 = asuint((1.0f - asfloat(v22))); // b4b0
        v22 = 0x80u & v28; // b4b4
        v21 = asuint(mul_leg(asfloat(v29), asfloat(v46))); // b4bc
        v15 = asuint(mul_leg(asfloat(v43), asfloat(v46))); // b4c0
        v29 = asuint(mul_leg(asfloat(v44), asfloat(v46))); // b4c4
        if (0x0u == v22)
        {
            v22 = 0x2400u & v28; // b4d0
            m26 = true; // b4d8
            if (0x0u == v22)
            {
                v22 = 0x5u & v28; // b4e4
                v31 = 0x0u; // b4e8
                m8 = true; // b4ec
                if (0x5u != v22)
                {
                    v22 = 0x8001u & v28; // b4f8
                    v31 = 0x3u & v28; // b500
                    v32 = 0x1001u & v28; // b504
                    m2 = (0x8001u == v22); // b50c
                    vcc = (0x3u == v31); // b518
                    m0 = (0x1001u == v32); // b51c
                    v31 = 0x0u; // b528
                    m2 = (m2 || vcc); // b52c
                    m0 = (m0 || m2); // b530
                    m0 = !m0; // b534
                    m2 = true; // b538
                    if (m0)
                    {
                        v22 = 0xcu & v28; // b540
                        m10 = true; // b544
                        if (0xcu == v22)
                        {
                            v22 = 0x10u | v28; // b54c
                            vcc = (0.0f < asfloat(v33)); // b550
                            v22 = vcc ? v22 : v28; // b554
                        }
                        else
                        {
                            vcc = false; // b550
                            v22 = 0xau & v28; // b560
                            m12 = true; // b564
                            if (0xau == v22)
                            {
                                v22 = 0x10u | v28; // b56c
                                vcc = (0.0f < asfloat(v33)); // b570
                                v22 = vcc ? v22 : v28; // b574
                            }
                            else
                            {
                                vcc = false; // b570
                                v31 = 0x8040u & v28; // b580
                                v22 = 0x0u; // b588
                                m14 = true; // b58c
                                if (0x8040u != v31)
                                {
                                    v22 = 0x1000u & v28; // b59c
                                    m16 = true; // b5a4
                                    if (0x0u == v22)
                                    {
                                        v22 = 0x10u & v28; // b5b0
                                        m18 = true; // b5b4
                                        if (0x0u == v22)
                                        {
                                            v32 = 0x4201u & v28; // b5c0
                                            v22 = 0x0u; // b5c8
                                            v31 = v28; // b5cc
                                            m20 = true; // b5d0
                                            if (0x0u == v32)
                                            {
                                                vcc = (0x0u != v28); // b5d8
                                                m0 = (0.0f < asfloat(v33)); // b5dc
                                                v31 = 0x10u | v28; // b5e4
                                                vcc = (m0 && vcc); // b5e8
                                                v22 = vcc ? v33 : 0x0u; // b5ec
                                                v31 = vcc ? v31 : v28; // b5f0
                                            }
                                            else
                                            {
                                                vcc = false; // b5d8
                                                m0 = false; // b5dc
                                                vcc = false; // b5e8
                                            }
                                        }
                                        else
                                        {
                                            m0 = true; // b600
                                            if (0x1bu == v34)
                                            {
                                                v22 = asuint((255.0f * asfloat(v33))); // b608
                                                v22 = uint(asfloat(v22)); // b610
                                                v22 = (v22 >> 4u) & 0xfu; // b614
                                                v22 = asuint(float(v22 & 0xffu)); // b61c
                                                v45 = asuint((0.06666667f * asfloat(v22))); // b620
                                            }
                                            v22 = v45; // b62c
                                            v31 = v28; // b630
                                        }
                                    }
                                    else
                                    {
                                        v31 = 0x20010u & v28; // b640
                                        v22 = 0x0u; // b648
                                        m0 = true; // b64c
                                        if (0x20010u == v31)
                                        {
                                            v22 = asuint((255.0f * asfloat(v33))); // b658
                                            v22 = uint(asfloat(v22)); // b660
                                            v22 = (v22 >> 4u) & 0xfu; // b664
                                            v22 = asuint(float(v22 & 0xffu)); // b66c
                                            v22 = asuint((0.06666667f * asfloat(v22))); // b670
                                        }
                                        v31 = v28; // b67c
                                    }
                                    v28 = v31; // b684
                                }
                                v45 = v22; // b68c
                                v22 = v28; // b690
                            }
                        }
                        v31 = v45; // b698
                        v28 = v22; // b69c
                    }
                }
            }
            else
            {
                v22 = asuint(float(v5)); // b6c4
                v33 = asuint(float(v30)); // b6c8
                v54 = 0x2000u & v28; // b6cc
                v33 = asuint(mad(asfloat(s76), asfloat(v22), asfloat(v33))); // b6d4
                v22 = uint(asfloat(v33)); // b6d8
                v33 = v22 >> (0x5u & 31u); // b6dc
                v22 = 0x1u << (v22 & 31u); // b6e0
                { float4 t = tex(e_0_480).Load(int3(int2(v30, v5), 0)); v43 = asuint(t.x); v44 = asuint(t.y); v45 = asuint(t.z); v46 = asuint(t.w); } // b6ec
                m16 = true; // b6fc
                v51 = typed(e_0_a0, v33); // b700
                { float4 t = tex(e_0_740).Load(int3(int2(v30, v5), 0)); v47 = asuint(t.x); v48 = asuint(t.y); v49 = asuint(t.z); v50 = asuint(t.w); } // b708
                v33 = asuint((255.0f * asfloat(v43))); // b718
                v43 = asuint((255.0f * asfloat(v44))); // b720
                v44 = asuint((255.0f * asfloat(v45))); // b728
                v22 = v22 & v51; // b734
                v33 = uint(asfloat(v33)); // b738
                v43 = uint(asfloat(v43)); // b73c
                v44 = uint(asfloat(v44)); // b740
                v33 = (v43 << (0x8u & 31u)) | v33; // b744
                v43 = (v44 << (0x10u & 31u)) | v33; // b74c
                v33 = 0xfffu & v33; // b754
                v43 = (v43 >> 12u) & 0xfffu; // b75c
                v33 = asuint(float(v33)); // b764
                v43 = asuint(float(v43)); // b768
                v33 = asuint(mad(0.0004884005f, asfloat(v33), -1.0f)); // b76c
                v43 = asuint(mad(0.0004884005f, asfloat(v43), -1.0f)); // b778
                v44 = asuint((1.0f - abs(asfloat(v33)))); // b784
                vcc = (0.0f <= asfloat(v43)); // b78c
                v52 = asuint((asfloat(v44) - abs(asfloat(v43)))); // b790
                v44 = asuint(saturate((-asfloat(v52)))); // b798
                v45 = vcc ? asuint((-asfloat(v44))) : v44; // b7a0
                vcc = (0.0f <= asfloat(v33)); // b7a8
                v45 = asuint((asfloat(v45) + asfloat(v43))); // b7ac
                v44 = vcc ? asuint((-asfloat(v44))) : v44; // b7b0
                v43 = asuint((asfloat(v45) * asfloat(v45))); // b7b8
                v33 = asuint((asfloat(v44) + asfloat(v33))); // b7bc
                v44 = asuint((1.0f - asfloat(v46))); // b7c0
                v43 = asuint(mad(asfloat(v33), asfloat(v33), asfloat(v43))); // b7c4
                v43 = asuint(mad(asfloat(v52), asfloat(v52), asfloat(v43))); // b7c8
                v53 = asuint(rsqrt(asfloat(v43))); // b7cc
                v43 = asuint(mul_leg(asfloat(v33), asfloat(v53))); // b7d0
                v45 = asuint(mul_leg(asfloat(v45), asfloat(v53))); // b7d4
                v33 = asuint(mul_leg(asfloat(v53), asfloat(v52))); // b7d8
                if (0x0u == v54)
                {
                    v46 = v28 >> (0xau & 31u); // b7e4
                    v51 = 0x0u; // b7e8
                    m18 = true; // b7ec
                    v50 = 0x1u & v46; // b7f4
                    v46 = 0x0u; // b7f8
                    if (0x1u == v50)
                    {
                        v41 = asuint((255.0f * asfloat(v41))); // b804
                        v42 = asuint((255.0f * asfloat(v48))); // b80c
                        v50 = 0x0u; // b814
                        v52 = 0x3f800000u; // b818
                        v57 = v26; // b81c
                        v46 = uint(asfloat(v41)); // b820
                        v41 = asuint((255.0f * asfloat(v47))); // b824
                        v47 = uint(asfloat(v42)); // b82c
                        v58 = v25; // b830
                        v59 = v24; // b834
                        v46 = (v46 >> 6u) & 0x1u; // b838
                        v41 = uint(asfloat(v41)); // b840
                        v42 = v47 << (0x8u & 31u); // b844
                        v51 = v50; // b848
                        v53 = v50; // b84c
                        v48 = v50; // b850
                        v54 = v50; // b854
                        v42 = (v42 & 0x700u) | v41; // b858
                        v41 = 0x8u & v47; // b864
                        v47 = v52; // b868
                        v56 = v52; // b86c
                        v55 = v50; // b870
                        m20 = true; // b874
                        vcc = (0x0u == v41); // b878
                        v41 = vcc ? v49 : 0x0u; // b87c
                        if (0x7ffu != v42)
                        {
                            v57 = v26; // b894
                            v58 = v25; // b898
                            v59 = v24; // b89c
                            m22 = true; // b8a0
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v42 * 32u + 0u)); v54 = t.x; v55 = t.y; v56 = t.z; } // b8a8
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v42 * 32u + 12u)); v50 = t.x; v51 = t.y; v52 = t.z; } // b8b0
                            v47 = asuint((asfloat(v55) * asfloat(v51))); // b8bc
                            v47 = asuint(mad(asfloat(v54), asfloat(v50), asfloat(v47))); // b8c0
                            v47 = asuint(mad(asfloat(v56), asfloat(v52), asfloat(v47))); // b8c4
                            v48 = asuint(mad(asfloat(v51), (-asfloat(v47)), asfloat(v55))); // b8c8
                            v60 = asuint(mad(asfloat(v50), (-asfloat(v47)), asfloat(v54))); // b8d0
                            v61 = asuint(mad(asfloat(v52), (-asfloat(v47)), asfloat(v56))); // b8d8
                            v53 = asuint((asfloat(v48) * asfloat(v48))); // b8e0
                            v53 = asuint(mad(asfloat(v60), asfloat(v60), asfloat(v53))); // b8e4
                            v53 = asuint(mad(asfloat(v61), asfloat(v61), asfloat(v53))); // b8e8
                            v62 = asuint(rsqrt(asfloat(v53))); // b8ec
                            v53 = asuint(mul_leg(asfloat(v48), asfloat(v62))); // b8f0
                            v48 = asuint(mul_leg(asfloat(v61), asfloat(v62))); // b8f4
                            v61 = asuint((asfloat(v52) * asfloat(v54))); // b8f8
                            v47 = asuint(mul_leg(asfloat(v60), asfloat(v62))); // b8fc
                            v60 = asuint((asfloat(v51) * asfloat(v56))); // b900
                            v56 = asuint(mad(asfloat(v50), asfloat(v56), (-asfloat(v61)))); // b904
                            v60 = asuint(mad(asfloat(v52), asfloat(v55), (-asfloat(v60)))); // b90c
                            v55 = asuint((asfloat(v50) * asfloat(v55))); // b914
                            v61 = asuint((asfloat(v56) * asfloat(v56))); // b918
                            v55 = asuint(mad(asfloat(v51), asfloat(v54), (-asfloat(v55)))); // b91c
                            v61 = asuint(mad(asfloat(v60), asfloat(v60), asfloat(v61))); // b924
                            v61 = asuint(mad(asfloat(v55), asfloat(v55), asfloat(v61))); // b928
                            v61 = asuint(rsqrt(asfloat(v61))); // b92c
                            v54 = asuint(mul_leg(asfloat(v60), asfloat(v61))); // b930
                            v56 = asuint(mul_leg(asfloat(v56), asfloat(v61))); // b934
                            v55 = asuint(mul_leg(asfloat(v55), asfloat(v61))); // b938
                            if (1.0f > asfloat(v49))
                            {
                                v49 = asuint((1.0f - asfloat(v49))); // b94c
                                { uint2 t = buf(e_0_840).Load2(b_0_840 + 56u); s28 = t.x; s29 = t.y; } // b954
                                s0 = 0x0u; // b964
                                s1 = 0xc00000u; // b968
                                s2 = 0x18500000u; // b970
                                s3 = 0x0u; // b978
                                v57 = asuint((asfloat(s29) * asfloat(v31))); // b980
                                v58 = asuint((asfloat(s29) * asfloat(v32))); // b984
                                { float4 t = tex(e_0_2c0).SampleLevel(samp_0, float2(asfloat(v57), asfloat(v58)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); } // b988
                                v58 = asuint(mad(asfloat(v58), 2.0f, -1.0f)); // b998
                                v57 = asuint(mad(asfloat(v57), 2.0f, -1.0f)); // b9a0
                                v58 = asuint((asfloat(s28) * asfloat(v58))); // b9a8
                                v57 = asuint((asfloat(s28) * asfloat(v57))); // b9ac
                                v59 = asuint((asfloat(v58) * asfloat(v56))); // b9b0
                                v60 = asuint((asfloat(v58) * asfloat(v54))); // b9b4
                                v58 = asuint((asfloat(v58) * asfloat(v55))); // b9b8
                                v59 = asuint(mad(asfloat(v57), asfloat(v53), asfloat(v59))); // b9bc
                                v60 = asuint(mad(asfloat(v57), asfloat(v47), asfloat(v60))); // b9c0
                                v58 = asuint(mad(asfloat(v57), asfloat(v48), asfloat(v58))); // b9c4
                                v59 = asuint(mad(asfloat(v59), asfloat(v49), asfloat(v25))); // b9c8
                                v57 = asuint(mad(asfloat(v60), asfloat(v49), asfloat(v26))); // b9d0
                                v49 = asuint(mad(asfloat(v58), asfloat(v49), asfloat(v24))); // b9d8
                                v60 = asuint((asfloat(v59) * asfloat(v59))); // b9e0
                                v60 = asuint(mad(asfloat(v57), asfloat(v57), asfloat(v60))); // b9e4
                                v60 = asuint(mad(asfloat(v49), asfloat(v49), asfloat(v60))); // b9e8
                                v60 = asuint(rsqrt(asfloat(v60))); // b9ec
                                v58 = asuint(mul_leg(asfloat(v59), asfloat(v60))); // b9f0
                                v57 = asuint(mul_leg(asfloat(v57), asfloat(v60))); // b9f4
                                v59 = asuint(mul_leg(asfloat(v49), asfloat(v60))); // b9f8
                            }
                        }
                        v45 = asuint((asfloat(v45) - asfloat(v58))); // ba00
                        v43 = asuint((asfloat(v43) - asfloat(v57))); // ba04
                        v33 = asuint((asfloat(v33) - asfloat(v59))); // ba08
                        m0 = (0x7ffu != v42); // ba0c
                        vcc = (0.019607844f < asfloat(v41)); // ba18
                        v58 = asuint(mad(asfloat(v45), asfloat(v44), asfloat(v58))); // ba20
                        v57 = asuint(mad(asfloat(v43), asfloat(v44), asfloat(v57))); // ba24
                        v59 = asuint(mad(asfloat(v33), asfloat(v44), asfloat(v59))); // ba28
                        v42 = 0x1u | v28; // ba2c
                        m0 = (vcc && m0); // ba30
                        v43 = asuint((asfloat(v58) * asfloat(v58))); // ba34
                        v43 = asuint(mad(asfloat(v57), asfloat(v57), asfloat(v43))); // ba38
                        v43 = asuint(mad(asfloat(v59), asfloat(v59), asfloat(v43))); // ba3c
                        v33 = asuint(rsqrt(asfloat(v43))); // ba40
                        v43 = asuint(mul_leg(asfloat(v33), asfloat(v57))); // ba44
                        v45 = asuint(mul_leg(asfloat(v33), asfloat(v58))); // ba48
                        v33 = asuint(mul_leg(asfloat(v33), asfloat(v59))); // ba4c
                        m8 = true; // ba50
                        if (m0)
                        {
                            v32 = asuint(mad(asfloat(v32), 2.0f, -1.0f)); // ba60
                            v31 = asuint(mad(asfloat(v31), 2.0f, -1.0f)); // ba68
                            v40 = asuint((asfloat(v32) * asfloat(v32))); // ba70
                            v42 = asuint((asfloat(v53) * asfloat(v31))); // ba74
                            v47 = asuint((asfloat(v47) * asfloat(v31))); // ba78
                            v40 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v40))); // ba7c
                            v42 = asuint(mad(asfloat(v56), asfloat(v32), asfloat(v42))); // ba80
                            v31 = asuint((asfloat(v48) * asfloat(v31))); // ba84
                            v47 = asuint(mad(asfloat(v54), asfloat(v32), asfloat(v47))); // ba88
                            v40 = asuint(sqrt(asfloat(v40))); // ba8c
                            v48 = asuint((asfloat(v42) * asfloat(v42))); // ba90
                            v31 = asuint(mad(asfloat(v55), asfloat(v32), asfloat(v31))); // ba94
                            s10 = buf(e_0_840).Load(b_0_840 + 64u); // ba9c
                            { uint4 t = buf(e_0_840).Load4(b_0_840 + 80u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // baa4
                            v48 = asuint(mad(asfloat(v47), asfloat(v47), asfloat(v48))); // baac
                            v48 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v48))); // bab0
                            v32 = asuint(saturate((asfloat(s0) * asfloat(v40)))); // bab8
                            v40 = asuint(rsqrt(asfloat(v48))); // bac0
                            v32 = asuint(log2(asfloat(v32))); // bac4
                            v42 = asuint(mad((-asfloat(v42)), asfloat(v40), (-asfloat(v51)))); // bac8
                            v47 = asuint(mad((-asfloat(v47)), asfloat(v40), (-asfloat(v50)))); // bad0
                            v31 = asuint(mad((-asfloat(v31)), asfloat(v40), (-asfloat(v52)))); // bad8
                            v32 = asuint(mul_leg(asfloat(s2), asfloat(v32))); // bae0
                            v48 = asuint((asfloat(s1) * asfloat(v42))); // bae4
                            v51 = asuint(mad(asfloat(s1), asfloat(v42), asfloat(v51))); // bae8
                            v40 = asuint((asfloat(s1) * asfloat(v47))); // baec
                            v50 = asuint(mad(asfloat(s1), asfloat(v47), asfloat(v50))); // baf0
                            v32 = asuint(exp2(asfloat(v32))); // baf4
                            v42 = asuint((asfloat(s1) * asfloat(v31))); // baf8
                            v52 = asuint(mad(asfloat(s1), asfloat(v31), asfloat(v52))); // bafc
                            v51 = asuint(mad((-asfloat(v32)), asfloat(v48), asfloat(v51))); // bb00
                            v50 = asuint(mad((-asfloat(v32)), asfloat(v40), asfloat(v50))); // bb08
                            v52 = asuint(mad((-asfloat(v32)), asfloat(v42), asfloat(v52))); // bb10
                            v42 = 0x805u | v28; // bb18
                            v31 = asuint((asfloat(v51) * asfloat(v51))); // bb20
                            v31 = asuint(mad(asfloat(v50), asfloat(v50), asfloat(v31))); // bb24
                            v31 = asuint(mad(asfloat(v52), asfloat(v52), asfloat(v31))); // bb28
                            v31 = asuint(rsqrt(asfloat(v31))); // bb2c
                            v32 = asuint(mad(asfloat(v51), asfloat(v31), (-asfloat(v25)))); // bb30
                            v40 = asuint(mad(asfloat(v50), asfloat(v31), (-asfloat(v26)))); // bb38
                            v31 = asuint(mad(asfloat(v52), asfloat(v31), (-asfloat(v24)))); // bb40
                            v25 = asuint(mad(asfloat(v32), asfloat(v41), asfloat(v25))); // bb48
                            v26 = asuint(mad(asfloat(v40), asfloat(v41), asfloat(v26))); // bb4c
                            v24 = asuint(mad(asfloat(v31), asfloat(v41), asfloat(v24))); // bb50
                            v40 = s10; // bb54
                            v32 = asuint((asfloat(v25) * asfloat(v25))); // bb58
                            v32 = asuint(mad(asfloat(v26), asfloat(v26), asfloat(v32))); // bb5c
                            v32 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v32))); // bb60
                            v31 = asuint(rsqrt(asfloat(v32))); // bb64
                            v26 = asuint(mul_leg(asfloat(v26), asfloat(v31))); // bb68
                            v25 = asuint(mul_leg(asfloat(v25), asfloat(v31))); // bb6c
                            v24 = asuint(mul_leg(asfloat(v24), asfloat(v31))); // bb70
                        }
                        v28 = v42; // bb78
                        v51 = v44; // bb7c
                        v42 = 0x0u; // bb80
                    }
                    v31 = 0x0u; // bb88
                }
                else
                {
                    v31 = asuint((255.0f * asfloat(v47))); // bb98
                    vcc = (0x0u != v22); // bba0
                    v28 = 0x10u | v28; // bba4
                    v46 = 0x0u; // bba8
                    m0 = true; // bbac
                    v32 = uint(asfloat(v31)); // bbb0
                    v31 = vcc ? v44 : 0x0u; // bbb4
                    v32 = (v32 & 0x80u) | v22; // bbb8
                    if (0x0u != v32)
                    {
                        v32 = asuint((255.0f * asfloat(v41))); // bbc8
                        v32 = uint(asfloat(v32)); // bbd0
                        v46 = (v32 >> 6u) & 0x1u; // bbd4
                    }
                    v51 = 0x0u; // bbe0
                    m0 = true; // bbe4
                    if (vcc)
                    {
                        v32 = asuint((asfloat(v45) - asfloat(v25))); // bbec
                        v41 = asuint((asfloat(v43) - asfloat(v26))); // bbf0
                        v33 = asuint((asfloat(v33) - asfloat(v24))); // bbf4
                        v51 = v44; // bbf8
                        v32 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v25))); // bbfc
                        v41 = asuint(mad(asfloat(v31), asfloat(v41), asfloat(v26))); // bc04
                        v31 = asuint(mad(asfloat(v31), asfloat(v33), asfloat(v24))); // bc0c
                        v42 = asuint((asfloat(v32) * asfloat(v32))); // bc14
                        v42 = asuint(mad(asfloat(v41), asfloat(v41), asfloat(v42))); // bc18
                        v42 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v42))); // bc1c
                        v33 = asuint(rsqrt(asfloat(v42))); // bc20
                        v43 = asuint(mul_leg(asfloat(v33), asfloat(v41))); // bc24
                        v45 = asuint(mul_leg(asfloat(v33), asfloat(v32))); // bc28
                        v33 = asuint(mul_leg(asfloat(v33), asfloat(v31))); // bc2c
                    }
                    v42 = 0x0u; // bc34
                    v31 = v50; // bc38
                }
                v22 = (v28 & 0x400u) | v22; // bc40
                m0 = (0x0u != v46); // bc4c
                vcc = (0x0u != v22); // bc54
                m0 = (vcc && m0); // bc58
                cnd = m0; // bc5c
                m0 = true; // bc5c
                if (cnd)
                {
                    v22 = asuint((asfloat(v45) - asfloat(v25))); // bc64
                    v32 = asuint((asfloat(v43) - asfloat(v26))); // bc68
                    v25 = asuint(mad(asfloat(v51), asfloat(v22), asfloat(v25))); // bc6c
                    v22 = asuint((asfloat(v33) - asfloat(v24))); // bc70
                    v26 = asuint(mad(asfloat(v51), asfloat(v32), asfloat(v26))); // bc74
                    v32 = asuint((asfloat(v25) * asfloat(v25))); // bc78
                    v24 = asuint(mad(asfloat(v51), asfloat(v22), asfloat(v24))); // bc7c
                    v32 = asuint(mad(asfloat(v26), asfloat(v26), asfloat(v32))); // bc80
                    v32 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v32))); // bc84
                    v22 = asuint(rsqrt(asfloat(v32))); // bc88
                    v26 = asuint(mul_leg(asfloat(v22), asfloat(v26))); // bc8c
                    v25 = asuint(mul_leg(asfloat(v22), asfloat(v25))); // bc90
                    v24 = asuint(mul_leg(asfloat(v22), asfloat(v24))); // bc94
                }
            }
            v45 = v31; // bc9c
        }
        v31 = 0x7u & v27; // bca4
        v22 = 0x0u; // bca8
        m62 = true; // bcac
        g14t = (0x7u != v31);
    }
    if (g14t)
    {
        v22 = 0x490u & v28; // bcb8
        m64 = true; // bcc0
        g15t = (0x0u == v22);
        g15f = !((0x0u == v22));
    }
    if (g15t)
    {
        v22 = 0x0u; // bcd4
        m66 = true; // bcd8
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // bce0
        v32 = asuint((asfloat(s1) * asfloat(v25))); // bcec
        v32 = asuint(mad(asfloat(v26), (-asfloat(s0)), (-asfloat(v32)))); // bcf0
        v32 = asuint(mad((-asfloat(v24)), asfloat(s2), asfloat(v32))); // bcf8
        v32 = asuint((0.01f + asfloat(v32))); // bd00
        g16t = (0.0f <= asfloat(v32));
    }
    if (g16t)
    {
        v32 = v28 >> (0x6u & 31u); // bd18
        vcc = (0.0f == asfloat(v40)); // bd1c
        v32 = 0x1u & v32; // bd20
        v22 = asuint(tex(e_0_4a0).Load(int3(int2(v30, v5), 0)).x); // bd28
        s25 = buf(e_1_80).Load(b_1_80 + 8u); // bd54
        s24 = buf(e_1_120).Load(b_1_120 + 280u); // bd5c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // bd64
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // bd64
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // bd64
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // bd64
        m0 = (0x1u == v32); // bd70
        vcc = (vcc && m0); // bd78
        s2 = s24 >> 0x1u; // bd80
        s0 = 0x1u & s2; // bd84
        scc = s0 != 0u; // bd84
        scc = s0 == 0x1u; // bd88
        m68 = scc; // bd8c
        v22 = asuint((asfloat(v99) - asfloat(v22))); // bd94
        v22 = asuint((1.0f / asfloat(v22))); // bd98
        v22 = asuint(mul_leg(asfloat(s25), asfloat(v22))); // bd9c
        v33 = vcc ? v22 : v16; // bda0
        v22 = 0x3f800000u; // bda4
        vcc = !m58; // bda8
        v51 = asuint(mad(asfloat(v33), asfloat(v13), asfloat(s22))); // bdac
        v46 = asuint(mad(asfloat(v33), asfloat(v14), asfloat(s21))); // bdb4
        v50 = asuint(mad(asfloat(v33), asfloat(v12), asfloat(s20))); // bdbc
        if (vcc)
        {
            v49 = 0x0u; // bdd8
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // bde0
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // bde8
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // bde8
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // bdf0
            v22 = asuint((asfloat(s8) * asfloat(v50))); // bdfc
            v40 = asuint((asfloat(s12) * asfloat(v50))); // be00
            v41 = asuint((asfloat(s0) * asfloat(v50))); // be04
            v22 = asuint(mad(asfloat(s9), asfloat(v46), asfloat(v22))); // be08
            v40 = asuint(mad(asfloat(s13), asfloat(v46), asfloat(v40))); // be0c
            v41 = asuint(mad(asfloat(s1), asfloat(v46), asfloat(v41))); // be10
            v22 = asuint(mad(asfloat(s10), asfloat(v51), asfloat(v22))); // be14
            v40 = asuint(mad(asfloat(s14), asfloat(v51), asfloat(v40))); // be18
            v41 = asuint(mad(asfloat(s2), asfloat(v51), asfloat(v41))); // be1c
            v32 = asuint((asfloat(s11) + asfloat(v22))); // be20
            v40 = asuint((asfloat(s15) + asfloat(v40))); // be24
            v22 = asuint((asfloat(s3) + asfloat(v41))); // be28
            v41 = 0x3f800000u; // be2c
            v47 = asuint(mad(asfloat(v32), 2.0f, -1.0f)); // be30
            v48 = asuint(mad(asfloat(v40), 2.0f, -1.0f)); // be38
            m0 = (abs(asfloat(v47)) <= 1.0f); // be44
            m2 = (abs(asfloat(v48)) <= 1.0f); // be4c
            v43 = 0x7fffffffu & v47; // be54
            v44 = 0x7fffffffu & v48; // be5c
            v48 = v49; // be64
            v47 = v49; // be68
            m0 = (m0 && m2); // be6c
            m18 = true; // be70
            if (m0)
            {
                v41 = 0x3f800000u; // be80
                s0 = 0x92u; // be84
                s1 = 0xc00000u; // be88
                s2 = 0x14500000u; // be90
                s3 = 0x0u; // be98
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v32), asfloat(v40)), asfloat(v41)); v47 = asuint(t.x); v48 = asuint(t.y); v49 = asuint(t.z); } // bea0
                v32 = asuint(max(asfloat(v43), asfloat(v44))); // beac
                v32 = asuint((-0.9f + asfloat(v32))); // beb0
                v41 = asuint(saturate((10.0f * asfloat(v32)))); // beb8
            }
            v22 = asuint(mad(asfloat(v48), asfloat(v22), (-asfloat(v47)))); // becc
            v22 = asuint(max(0.0f, asfloat(v22))); // bed4
            v22 = asuint(min(asfloat(v49), asfloat(v22))); // bed8
            v22 = asuint((-1.442695f * asfloat(v22))); // bedc
            v22 = asuint(exp2(asfloat(v22))); // bee4
            v22 = asuint(saturate((asfloat(v22) + asfloat(s17)))); // bee8
            v32 = asuint((asfloat(s16) - asfloat(v22))); // bef0
            v22 = asuint(mad(asfloat(v32), asfloat(v41), asfloat(v22))); // bef4
        }
        v44 = uint(int(asfloat(v36))); // bf00
        v49 = uint(int(asfloat(v6))); // bf04
        v52 = 0x0u; // bf08
        s77 = s24 & 0x2u; // bf14
        scc = s77 != 0u; // bf14
        v40 = 0x3fu & v44; // bf18
        v36 = 0x3fu & v49; // bf1c
        vcc = (0x0u == v31); // bf20
        v38 = asuint((asfloat(v33) * asfloat(v38))); // bf24
        v32 = asuint(tex_array(e_0_5e0).Load(int4(int3(v40, v36, v52), 0)).x); // bf2c
        s8 = s88 & 0x3fu; // bf3c
        scc = s8 != 0u; // bf3c
        v41 = asuint(float(s8 & 0xffu)); // bf40
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s70 = t.x; s71 = t.y; } // bf44
        s0 = buf(e_1_e0).Load(b_1_e0 + 452u); // bf4c
        scc = s0 != 0x0u; // bf58
        m0 = (0.0f < asfloat(v45)); // bf5c
        v45 = v52; // bf64
        m78 = scc; // bf68
        scc = s70 != 0x0u; // bf6c
        m72 = scc; // bf70
        m2 = (vcc && m0); // bf74
        v32 = asuint(mad(0.618034f, asfloat(v41), asfloat(v32))); // bf7c
        v41 = asuint((0.618034f * asfloat(v41))); // bf84
        v32 = asuint(fract(asfloat(v32))); // bf8c
        v43 = asuint(trunc(asfloat(v32))); // bf90
        v47 = asuint((asfloat(v32) - asfloat(v43))); // bf94
        v43 = asuint((asfloat(v33) * asfloat(v37))); // bf98
        v37 = asuint((asfloat(v33) * asfloat(v39))); // bf9c
        v48 = asuint(sin_turns(asfloat(v47))); // bfa0
        v47 = asuint(cos_turns(asfloat(v47))); // bfa4
        cnd = m2; // bfa8
        m2 = true; // bfa8
        if (cnd)
        {
            v35 = buf(e_0_260).Load(at(b_0_260, v35 * 48u + 12u)); // bfc4
            v35 = v35 >> (0x10u & 31u); // bfd0
            v35 = buf(e_0_60).Load(at(b_0_60, v35 * 32u + 24u)); // bfd4
            v39 = 0x300000u & v35; // bfe0
            v52 = (v35 >> 20u) & 0x1u; // bfe8
            vcc = (0x200000u == v39); // bff0
            v45 = vcc ? 0x1u : 0x0u; // bff8
        }
        v39 = 0x0u; // c00c
        m2 = (0x0u != v52); // c010
        v52 = v39; // c018
        v35 = v39; // c01c
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // c024
        scc = s8 != 0x0u; // c030
        g17f = scc;
    }
    if (g17f)
    {
        v14 = asuint((asfloat(v25) * asfloat(v14))); // c040
        vcc = (0x6u != v34); // c044
        v34 = asuint(mad((-asfloat(s75)), asfloat(v32), 0.5f)); // c048
        v12 = asuint(mad(asfloat(v26), (-asfloat(v12)), (-asfloat(v14)))); // c050
        v14 = asuint((min(abs(asfloat(v42)), asfloat(s90)) * 0.5f)); // c058
        v12 = asuint(mad((-asfloat(v24)), asfloat(v13), asfloat(v12))); // c060
        v13 = asuint((asfloat(s89) * -0.5f)); // c068
        v39 = vcc ? v14 : 0x0u; // c070
        vcc = m78; // c074
        v12 = asuint((asfloat(v12) * asfloat(v42))); // c078
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c080
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // c080
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // c088
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c090
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c090
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c090
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c090
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c09c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c09c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c09c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c09c
        v12 = asuint(med3(asfloat(v12), asfloat(v13), asfloat(s90))); // c0a4
        m14 = (0x0u != v45); // c0ac
        v39 = asuint(mad(1.5f, abs(asfloat(v12)), asfloat(v39))); // c0b4
        v45 = s32; // c0c0
        v35 = asuint((0.25f * asfloat(s51))); // c0c4
        v13 = asuint(mad(asfloat(s32), (-asfloat(s50)), asfloat(v34))); // c0d0
        v52 = asuint(mad(asfloat(s8), asfloat(v43), asfloat(s16))); // c0dc
        v53 = asuint(mad(asfloat(s9), asfloat(v38), asfloat(s17))); // c0e4
        v14 = asuint(mad(asfloat(s33), (-asfloat(s50)), asfloat(v34))); // c0ec
        v34 = asuint(mad((-asfloat(s50)), asfloat(s34), asfloat(v34))); // c0f4
        v42 = asuint(mad(asfloat(s10), asfloat(v37), asfloat(s18))); // c0fc
        v12 = asuint(max(abs(asfloat(v52)), abs(asfloat(v53)))); // c104
        if (vcc)
        {
            v54 = asuint((-0.5f + asfloat(v42))); // c110
            v54 = asuint((-0.4f + abs(asfloat(v54)))); // c114
            v54 = asuint(max(0.0f, asfloat(v54))); // c120
            v54 = asuint((5.0000005f * asfloat(v54))); // c124
            v12 = asuint(max(asfloat(v54), asfloat(v12))); // c12c
        }
        v55 = 0x8u; // c130
        m12 = true; // c134
        if (asfloat(v12) < asfloat(v13))
        {
            v13 = 0xffffffffu; // c148
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // c150
            scc = s8 != 0x3f800000u; // c15c
            if (scc)
            {
                v13 = uint(asfloat(s76)); // c164
                v13 = v13 * v49; // c170
                v13 = v13 + v44; // c178
                v54 = v13 >> (0x5u & 31u); // c17c
                v13 = 0x1u << (v13 & 31u); // c180
                v54 = buf(e_0_220).Load(at(b_0_220, v54 * 4u + 0u)); // c18c
                v13 = v13 & v54; // c198
                vcc = (0x0u != v13); // c19c
                v13 = vcc ? 0xffffffffu : 0x0u; // c1a0
            }
            vcc = (0xffffffffu == v13); // c1a8
            v55 = vcc ? 0x9u : 0x8u; // c1ac
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c1b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c1b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c1b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c1b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c1c4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c1c4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // c1c4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // c1c4
        vcc = m78; // c1cc
        v57 = asuint(mad(asfloat(s20), asfloat(v43), asfloat(s28))); // c1d4
        v58 = asuint(mad(asfloat(s21), asfloat(v38), asfloat(s29))); // c1dc
        v54 = asuint(mad(asfloat(s22), asfloat(v37), asfloat(s30))); // c1e4
        v13 = asuint(max(abs(asfloat(v57)), abs(asfloat(v58)))); // c1ec
        if (vcc)
        {
            v56 = asuint((-0.5f + asfloat(v54))); // c1f8
            v56 = asuint((-0.4f + abs(asfloat(v56)))); // c1fc
            v56 = asuint(max(0.0f, asfloat(v56))); // c208
            v56 = asuint((5.0000005f * asfloat(v56))); // c20c
            v13 = asuint(max(asfloat(v56), asfloat(v13))); // c214
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c218
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c218
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c218
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c218
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c224
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // c224
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // c224
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // c224
        v56 = 0x2u | v55; // c22c
        vcc = (asfloat(v13) < asfloat(v14)); // c230
        v61 = vcc ? v56 : v55; // c234
        vcc = m78; // c238
        v59 = asuint(mad(asfloat(s24), asfloat(v43), asfloat(s36))); // c240
        v60 = asuint(mad(asfloat(s25), asfloat(v38), asfloat(s37))); // c248
        v55 = asuint(mad(asfloat(s26), asfloat(v37), asfloat(s38))); // c250
        v14 = asuint(max(abs(asfloat(v59)), abs(asfloat(v60)))); // c258
        if (vcc)
        {
            v56 = asuint((-0.5f + asfloat(v55))); // c264
            v56 = asuint((-0.4f + abs(asfloat(v56)))); // c268
            v56 = asuint(max(0.0f, asfloat(v56))); // c274
            v56 = asuint((5.0000005f * asfloat(v56))); // c278
            v14 = asuint(max(asfloat(v56), asfloat(v14))); // c280
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c284
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c284
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c284
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c284
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // c28c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // c28c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // c28c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // c28c
        v62 = 0x4u | v61; // c294
        vcc = (asfloat(v14) < asfloat(v34)); // c298
        v61 = vcc ? v62 : v61; // c29c
        vcc = m78; // c2a0
        v56 = s46; // c2a8
        v43 = asuint(mad(asfloat(s28), asfloat(v43), asfloat(s44))); // c2ac
        v38 = asuint(mad(asfloat(s29), asfloat(v38), asfloat(s45))); // c2b4
        v56 = asuint(mad(asfloat(s30), asfloat(v37), asfloat(v56))); // c2bc
        v34 = asuint(max(abs(asfloat(v43)), abs(asfloat(v38)))); // c2c0
        if (vcc)
        {
            v37 = asuint((-0.5f + asfloat(v56))); // c2cc
            v37 = asuint((-0.4f + abs(asfloat(v37)))); // c2d0
            v37 = asuint(max(0.0f, asfloat(v37))); // c2dc
            v37 = asuint((5.0000005f * asfloat(v37))); // c2e0
            v34 = asuint(max(asfloat(v37), asfloat(v34))); // c2e8
        }
        v61 = firstbitlow(v61); // c2ec
        s43 = 0x0u; // c308
        vcc = (0x1u == v61); // c30c
        m12 = (0x2u == v61); // c310
        m10 = (0x3u == v61); // c318
        s42 = 0x14500000u; // c320
        s41 = 0xc00000u; // c328
        v37 = vcc ? v58 : v53; // c330
        v52 = vcc ? v57 : v52; // c334
        v53 = asuint(float(int(v61))); // c338
        s40 = 0x92u; // c33c
        v64 = asuint((1.0f / asfloat(s48))); // c340
        v37 = m12 ? v60 : v37; // c344
        v52 = m12 ? v59 : v52; // c34c
        v57 = asuint((0.5f + asfloat(v53))); // c354
        v60 = asuint((-35.0f + asfloat(v33))); // c358
        v53 = asuint((asfloat(v53) + asfloat(v53))); // c360
        v37 = m10 ? v38 : v37; // c364
        v38 = m10 ? v43 : v52; // c36c
        v42 = vcc ? v54 : v42; // c374
        v60 = asuint(saturate((-0.05f * asfloat(v60)))); // c378
        v43 = asuint((asfloat(v57) + asfloat(v37))); // c384
        v37 = asuint((0.5f + asfloat(v38))); // c388
        v55 = m12 ? v55 : v42; // c38c
        v53 = asuint(mad(asfloat(v53), asfloat(v60), 1.0f)); // c394
        v38 = asuint((0.25f * asfloat(v43))); // c39c
        v43 = 0x9u + v61; // c3a4
        v54 = asuint((1.0f / asfloat(v53))); // c3a8
        { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v37), asfloat(v38)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); v59 = asuint(t.z); } // c3b0
        v43 = buf(e_1_e0).Load(at(b_1_e0, v43 * 16u + 8u)); // c3bc
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c3d0
        s32 = buf(e_1_120).Load(b_1_120 + 292u); // c3dc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c3e4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c3e4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c3ec
        v52 = asuint((asfloat(s17) * asfloat(v25))); // c3f4
        v52 = asuint(mad(asfloat(s16), asfloat(v26), asfloat(v52))); // c3f8
        v52 = asuint(mad(asfloat(s18), asfloat(v24), asfloat(v52))); // c3fc
        v62 = s25; // c404
        v63 = s21; // c408
        v62 = vcc ? v62 : s24; // c40c
        v60 = vcc ? v63 : s20; // c410
        v63 = s29; // c414
        v53 = vcc ? v63 : s28; // c418
        m8 = (1.0f == asfloat(v58)); // c420
        m16 = (1.0f == asfloat(v57)); // c428
        v57 = m12 ? s26 : v62; // c430
        v58 = m12 ? s22 : v60; // c438
        v60 = asuint(saturate((asfloat(v52) + 1.0f))); // c440
        m18 = (1.0f == asfloat(v59)); // c448
        m8 = (m16 && m8); // c450
        v59 = m12 ? s30 : v53; // c454
        v42 = m10 ? s23 : v58; // c45c
        v57 = m10 ? s27 : v57; // c464
        v58 = asuint(mul_leg(asfloat(v60), asfloat(v64))); // c46c
        m8 = (m18 && m8); // c470
        v53 = m10 ? v56 : v55; // c474
        m16 = m8; // c47c
        v56 = asuint(mul_leg(asfloat(v54), asfloat(v39))); // c480
        m16 = !m16; // c484
        v54 = m10 ? s31 : v59; // c488
        v57 = asuint(mad(asfloat(v58), asfloat(v57), asfloat(v42))); // c490
        m8 = (0.0f < asfloat(v52)); // c498
    }
    // c4a0: whether some lane of the console wave has the bit
    if (g17f && m16) wave_words[10u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g17f) scc = wave_words[10u + own * WORDS] != 0u;
    if (g17f)
    {
        s18 = scc ? 0x0u : 0x1u; // c4a4
        m16 = (0x0u == v61); // c4a8
        scc = s32 != 0x0u; // c4b0
        v55 = v32; // c4b4
        v39 = v42; // c4b8
        v54 = asuint(min(asfloat(v57), asfloat(v54))); // c4bc
        v53 = asuint(mad((-asfloat(v56)), asfloat(v43), asfloat(v53))); // c4c4
        m42 = (s18 != 0x0u); // c4cc
        m40 = scc; // c4d4
        m14 = (m14 && m8); // c4d8
        m14 = (m16 && m14); // c4dc
        cnd = m14; // c4e0
        m14 = true; // c4e0
        if (cnd)
        {
            v39 = asuint((1.0f - abs(asfloat(v52)))); // c4e4
            v39 = asuint(mad(7.0f, asfloat(v39), 2.0f)); // c4ec
            v55 = asuint((asfloat(v39) + asfloat(v32))); // c4f8
            v39 = asuint((asfloat(v39) * asfloat(v42))); // c4fc
        }
        v39 = asuint((asfloat(v53) - asfloat(v39))); // c514
        v52 = asuint((1.0f - asfloat(v22))); // c518
        v39 = asuint(mad((-asfloat(v54)), asfloat(v55), asfloat(v39))); // c51c
        v52 = asuint(saturate((1.3333334f * asfloat(v52)))); // c524
        s44 = buf(e_0_860).Load(b_0_860 + 1852u); // c534
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // c53c
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c544
        s14 = s44 & 0x3u; // c550
        scc = s14 != 0u; // c550
        v51 = asuint((asfloat(v51) - asfloat(s18))); // c554
        scc = s14 != 0x0u; // c558
        m18 = scc; // c55c
        m14 = (asfloat(s31) > asfloat(v51)); // c560
        m14 = (m14 && m18); // c568
        cnd = m14; // c56c
        m14 = true; // c56c
        if (cnd)
        {
            v53 = s30; // c57c
            v55 = s29; // c580
            v56 = s28; // c584
            s18 = s44 & 0x8u; // c588
            scc = s18 != 0u; // c588
            scc = s18 != 0x0u; // c58c
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // c594
            v54 = s34; // c5a0
            v57 = s33; // c5a4
            v58 = s32; // c5a8
            if (scc)
            {
                v50 = asuint((asfloat(v50) - asfloat(s16))); // c5b0
                v46 = asuint((asfloat(v46) - asfloat(s17))); // c5b4
                s92 = 0x92u; // c5c0
                s93 = 0xc00000u; // c5c4
                s94 = 0x14500000u; // c5cc
                s95 = 0x0u; // c5d4
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c5dc
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c5dc
                v55 = asuint((asfloat(s22) * 0.5f)); // c5e8
                v56 = asuint((asfloat(s23) * 0.5f)); // c5f0
                v57 = asuint(mad(-0.5f, asfloat(s22), asfloat(v50))); // c5f8
                v58 = asuint(mad(-0.5f, asfloat(s23), asfloat(v46))); // c600
                v53 = asuint((1.0f / asfloat(s22))); // c608
                v57 = asuint((asfloat(v57) - asfloat(s20))); // c60c
                v58 = asuint((asfloat(v58) - asfloat(s21))); // c610
                v55 = asuint((1.0f / asfloat(v55))); // c614
                v56 = asuint((1.0f / asfloat(v56))); // c618
                v55 = asuint(saturate(mul_leg(abs(asfloat(v57)), asfloat(v55)))); // c61c
                v54 = asuint((1.0f / asfloat(s23))); // c624
                v56 = asuint(saturate(mul_leg(abs(asfloat(v58)), asfloat(v56)))); // c628
                v57 = asuint((1.0f / asfloat(s18))); // c630
                v61 = asuint(max(asfloat(v55), asfloat(v56))); // c634
                v55 = asuint((asfloat(v50) - asfloat(s20))); // c638
                v56 = asuint((asfloat(v46) - asfloat(s21))); // c63c
                v50 = asuint((asfloat(v50) - asfloat(s16))); // c648
                v58 = asuint((1.0f / asfloat(s19))); // c64c
                v62 = asuint(mul_leg(asfloat(v55), asfloat(v53))); // c650
                v63 = asuint(mad((-asfloat(v56)), asfloat(v54), 1.0f)); // c654
                v46 = asuint((asfloat(v46) - asfloat(s17))); // c65c
                v50 = asuint(mul_leg(asfloat(v50), asfloat(v57))); // c660
                v61 = asuint((-0.8f + asfloat(v61))); // c664
                v46 = asuint(mad((-asfloat(v46)), asfloat(v58), 1.0f)); // c66c
                v61 = asuint(saturate((5.0000005f * asfloat(v61)))); // c674
                v64 = asuint(mad(-2.0f, asfloat(v61), 3.0f)); // c680
                v61 = asuint((asfloat(v61) * asfloat(v61))); // c688
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v62), asfloat(v63)), 0.0f); v53 = asuint(t.x); v54 = asuint(t.y); v55 = asuint(t.z); v56 = asuint(t.w); } // c690
                v61 = asuint((asfloat(v61) * asfloat(v64))); // c6a8
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v46)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); v59 = asuint(t.z); v60 = asuint(t.w); } // c6b0
                v57 = asuint((asfloat(v57) - asfloat(v53))); // c6cc
                v58 = asuint((asfloat(v58) - asfloat(v54))); // c6d0
                v59 = asuint((asfloat(v59) - asfloat(v55))); // c6d4
                v60 = asuint((asfloat(v60) - asfloat(v56))); // c6d8
                v64 = asuint(mad(asfloat(v61), asfloat(v57), asfloat(v53))); // c6dc
                v65 = asuint(mad(asfloat(v61), asfloat(v58), asfloat(v54))); // c6e4
                v66 = asuint(mad(asfloat(v61), asfloat(v59), asfloat(v55))); // c6ec
                v67 = asuint(mad(asfloat(v61), asfloat(v60), asfloat(v56))); // c6f4
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v62), asfloat(v63)), 0.0f); v53 = asuint(t.x); v54 = asuint(t.y); v55 = asuint(t.z); v56 = asuint(t.w); } // c700
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v50), asfloat(v46)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); v59 = asuint(t.z); v60 = asuint(t.w); } // c71c
                v46 = asuint((asfloat(v57) - asfloat(v53))); // c72c
                v50 = asuint((asfloat(v58) - asfloat(v54))); // c730
                v57 = asuint((asfloat(v59) - asfloat(v55))); // c734
                v58 = asuint((asfloat(v60) - asfloat(v56))); // c738
                v46 = asuint(mad(asfloat(v61), asfloat(v46), asfloat(v53))); // c73c
                v50 = asuint(mad(asfloat(v61), asfloat(v50), asfloat(v54))); // c744
                v53 = asuint(mad(asfloat(v61), asfloat(v57), asfloat(v55))); // c74c
                v59 = asuint(mad(asfloat(v61), asfloat(v58), asfloat(v56))); // c754
                v58 = asuint((asfloat(v64) * asfloat(v67))); // c75c
                v57 = asuint((asfloat(v65) * asfloat(v67))); // c760
                v54 = asuint((asfloat(v66) * asfloat(v67))); // c764
                v56 = asuint((asfloat(v46) * asfloat(v59))); // c768
                v55 = asuint((asfloat(v50) * asfloat(v59))); // c76c
                v53 = asuint((asfloat(v53) * asfloat(v59))); // c770
            }
            s16 = s44 & 0x28u; // c774
            scc = s16 != 0u; // c774
            scc = s16 == 0x28u; // c778
            if (scc)
            {
                v58 = asuint((asfloat(s32) * asfloat(v58))); // c780
                v57 = asuint((asfloat(s33) * asfloat(v57))); // c784
                v54 = asuint((asfloat(s34) * asfloat(v54))); // c788
                v56 = asuint((asfloat(s28) * asfloat(v56))); // c78c
                v55 = asuint((asfloat(s29) * asfloat(v55))); // c790
                v53 = asuint((asfloat(s30) * asfloat(v53))); // c794
            }
            s16 = s44 & 0x10u; // c798
            scc = s16 != 0u; // c798
            scc = s16 != 0x0u; // c79c
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c7b0
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c7b0
                v46 = asuint((asfloat(s16) - asfloat(v58))); // c7bc
                v50 = asuint((asfloat(s17) - asfloat(v57))); // c7c0
                v59 = asuint((asfloat(s18) - asfloat(v54))); // c7c4
                v60 = asuint((asfloat(s20) - asfloat(v56))); // c7c8
                v61 = asuint((asfloat(s21) - asfloat(v55))); // c7cc
                v62 = asuint((asfloat(s22) - asfloat(v53))); // c7d0
                v58 = asuint(mad(asfloat(s19), asfloat(v46), asfloat(v58))); // c7d4
                v57 = asuint(mad(asfloat(s19), asfloat(v50), asfloat(v57))); // c7d8
                v54 = asuint(mad(asfloat(s19), asfloat(v59), asfloat(v54))); // c7dc
                v56 = asuint(mad(asfloat(s19), asfloat(v60), asfloat(v56))); // c7e0
                v55 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v55))); // c7e4
                v53 = asuint(mad(asfloat(s19), asfloat(v62), asfloat(v53))); // c7e8
            }
            v46 = asuint(max(0.0001f, (-asfloat(s74)))); // c7f4
            v50 = asuint(max(asfloat(v56), asfloat(v58))); // c800
            v55 = asuint(max(asfloat(v55), asfloat(v57))); // c804
            v53 = asuint(max(asfloat(v53), asfloat(v54))); // c808
            v51 = asuint((asfloat(s31) - asfloat(v51))); // c80c
            v46 = asuint((1.0f / asfloat(v46))); // c810
            v50 = asuint((asfloat(v55) + asfloat(v50))); // c814
            v50 = asuint((asfloat(v50) + asfloat(v53))); // c818
            v46 = asuint(mul_leg(asfloat(v51), asfloat(v46))); // c81c
            v50 = asuint((-1.442695f * asfloat(v50))); // c820
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // c82c
            v46 = asuint(max(0.0f, asfloat(v46))); // c834
            v46 = asuint((asfloat(v50) * asfloat(v46))); // c838
            v46 = asuint((asfloat(s16) * asfloat(v46))); // c840
            v46 = asuint(exp2(asfloat(v46))); // c844
            v46 = asuint((1.0f - asfloat(v46))); // c848
            v52 = asuint(max(asfloat(v52), asfloat(v46))); // c84c
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c85c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c85c
        v46 = asuint(saturate(asfloat(v52))); // c864
        v51 = 0x8u & v27; // c86c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // c874
        v45 = vcc ? s21 : v45; // c87c
        v46 = asuint(mad(asfloat(s17), asfloat(v46), asfloat(s16))); // c884
        m20 = true; // c88c
        v45 = m12 ? s22 : v45; // c890
        v45 = m10 ? s23 : v45; // c898
        v50 = s24; // c8a4
        v50 = vcc ? s25 : v50; // c8a8
        v50 = m12 ? s26 : v50; // c8b0
        v50 = m10 ? s27 : v50; // c8b8
        v46 = asuint((asfloat(v46) * asfloat(v50))); // c8c0
        v50 = 0x3f800000u; // c8c4
        if (0x0u == v51)
        {
            v50 = asuint(tex(e_0_760).Load(int3(int2(v44, v49), 0)).x); // c8e0
        }
        v44 = 0x0u; // c8f0
        m20 = true; // c8f4
        if (0.0f < asfloat(v50))
        {
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c904
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c904
            v44 = asuint((asfloat(s14) + -1.0f)); // c910
            v44 = asuint(mad(asfloat(v44), asfloat(v50), 1.0f)); // c918
            v45 = asuint((asfloat(v44) * asfloat(v45))); // c920
            v44 = v50; // c924
        }
        vcc = m42; // c92c
        if (!vcc)
        {
            v49 = asuint((0.25f * asfloat(v48))); // d024
            v50 = asuint((0.5f * asfloat(v47))); // d02c
            v51 = asuint((asfloat(v48) + asfloat(v48))); // d030
            v53 = asuint((-0.125f * asfloat(v47))); // d034
            v54 = asuint((0.5f * asfloat(v48))); // d03c
            v49 = asuint(mad(asfloat(s51), asfloat(v49), asfloat(v38))); // d040
            v50 = asuint(mad(asfloat(s51), asfloat(v50), asfloat(v38))); // d048
            v51 = asuint(mad(asfloat(s50), asfloat(v51), asfloat(v37))); // d050
            v52 = asuint(mad(asfloat(s50), (-asfloat(v47)), asfloat(v37))); // d058
            s23 = 0x0u; // d060
            s22 = 0x18500000u; // d064
            s21 = 0xc00000u; // d06c
            s20 = 0x3092u; // d074
            v54 = asuint(mad(asfloat(s50), asfloat(v54), asfloat(v37))); // d078
            v53 = asuint(mad(asfloat(s51), asfloat(v53), asfloat(v38))); // d080
            v49 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v52), asfloat(v49)), asfloat(v39))); // d08c
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v50)), asfloat(v39))); // d098
            v51 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v54), asfloat(v53)), asfloat(v39))); // d0a4
            m12 = !m8; // d0b4
            v49 = asuint((asfloat(v50) + asfloat(v49))); // d0bc
            v51 = asuint((asfloat(v49) + asfloat(v51))); // d0c4
            v49 = 0x0u; // d0c8
            v50 = asuint((0.33333334f * asfloat(v51))); // d0cc
            vcc = (0.0001f <= asfloat(v50)); // d0d4
            m12 = (m12 || vcc); // d0dc
            m36 = true; // d0e0
            if (m12)
            {
                v48 = asuint((asfloat(v45) * asfloat(v48))); // d0e8
                v47 = asuint((asfloat(v45) * asfloat(v47))); // d0ec
                v49 = v37; // d0f8
                v52 = v38; // d0fc
                v53 = asuint((asfloat(s50) * asfloat(v48))); // d100
                v54 = asuint((asfloat(v47) * asfloat(v35))); // d104
                v48 = asuint((asfloat(v48) * asfloat(v35))); // d108
                v47 = asuint((asfloat(s50) * asfloat(v47))); // d10c
                s20 = 0x92u; // d110
                v55 = asuint((0.9659258f * asfloat(v53))); // d114
                v56 = asuint((0.9659258f * asfloat(v54))); // d11c
                v58 = asuint((0.70710665f * asfloat(v48))); // d124
                v57 = asuint((0.70710665f * asfloat(v47))); // d12c
                v60 = asuint((0.25881916f * asfloat(v54))); // d134
                v55 = asuint(mad(0.25881907f, asfloat(v47), (-asfloat(v55)))); // d13c
                v56 = asuint(mad(0.25881907f, asfloat(v48), asfloat(v56))); // d148
                v59 = asuint((0.25881916f * asfloat(v53))); // d150
                s21 = 0xc00000u; // d158
                s22 = 0x14000000u; // d160
                v49 = asuint(mad(0.044194173f, asfloat(v55), asfloat(v49))); // d164
                v52 = asuint(mad(0.044194173f, asfloat(v56), asfloat(v52))); // d16c
                v55 = asuint(mad(0.7071069f, asfloat(v53), (-asfloat(v57)))); // d174
                v57 = v37; // d180
                v56 = asuint(mad(-0.7071069f, asfloat(v54), (-asfloat(v58)))); // d184
                v58 = v38; // d190
                s23 = 0x0u; // d194
                v60 = asuint(mad(0.9659258f, asfloat(v48), asfloat(v60))); // d198
                v49 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v49), asfloat(v52)), 0.0f).x); // d1a4
                v57 = asuint(mad(0.095090725f, asfloat(v55), asfloat(v57))); // d1b0
                v58 = asuint(mad(0.095090725f, asfloat(v56), asfloat(v58))); // d1b8
                v56 = v38; // d1c0
                v52 = asuint(mad(0.9659258f, asfloat(v47), (-asfloat(v59)))); // d1c4
                v55 = v37; // d1d0
                v59 = asuint((0.9659257f * asfloat(v47))); // d1d4
                v61 = asuint((0.9659257f * asfloat(v48))); // d1dc
                v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v58)), 0.0f).x); // d1e4
                v56 = asuint(mad(0.157518f, asfloat(v60), asfloat(v56))); // d1f0
                v55 = asuint(mad(0.157518f, asfloat(v52), asfloat(v55))); // d1f8
                v52 = asuint(mad(-0.25881943f, asfloat(v53), (-asfloat(v59)))); // d200
                v59 = v37; // d20c
                v58 = asuint(mad(0.25881943f, asfloat(v54), (-asfloat(v61)))); // d210
                v60 = v38; // d21c
                v61 = asuint((0.70710677f * asfloat(v53))); // d220
                v62 = asuint((0.70710677f * asfloat(v54))); // d228
                v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v55), asfloat(v56)), 0.0f).x); // d230
                v59 = asuint(mad(0.22963966f, asfloat(v52), asfloat(v59))); // d23c
                v60 = asuint(mad(0.22963966f, asfloat(v58), asfloat(v60))); // d244
                v61 = asuint(mad(0.7071068f, asfloat(v47), asfloat(v61))); // d24c
                v56 = v37; // d254
                v52 = asuint(mad(0.7071068f, asfloat(v48), (-asfloat(v62)))); // d258
                v58 = v38; // d264
                v62 = asuint((0.2588195f * asfloat(v47))); // d268
                v63 = asuint((0.2588195f * asfloat(v48))); // d270
                v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v60)), 0.0f).x); // d278
                v56 = asuint(mad(0.31029314f, asfloat(v61), asfloat(v56))); // d284
                v58 = asuint(mad(0.31029314f, asfloat(v52), asfloat(v58))); // d28c
                v52 = asuint(mad(-0.9659257f, asfloat(v53), (-asfloat(v62)))); // d294
                v61 = v37; // d2a0
                v60 = asuint(mad(0.9659257f, asfloat(v54), (-asfloat(v63)))); // d2a4
                v62 = v38; // d2b0
                v63 = asuint((0.25881726f * asfloat(v47))); // d2b4
                v64 = asuint((0.25881726f * asfloat(v48))); // d2bc
                v65 = asuint((0.70710707f * asfloat(v54))); // d2c4
                v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v58)), 0.0f).x); // d2cc
                v61 = asuint(mad(0.3986559f, asfloat(v52), asfloat(v61))); // d2d8
                v62 = asuint(mad(0.3986559f, asfloat(v60), asfloat(v62))); // d2e0
                v52 = asuint(mad(0.9659263f, asfloat(v53), (-asfloat(v63)))); // d2e8
                v60 = v37; // d2f4
                v58 = asuint(mad(-0.9659263f, asfloat(v54), (-asfloat(v64)))); // d2f8
                v63 = v38; // d304
                v64 = asuint((0.70710707f * asfloat(v53))); // d308
                v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // d310
                v60 = asuint(mad(0.49410588f, asfloat(v52), asfloat(v60))); // d31c
                v65 = asuint(mad(0.70710653f, asfloat(v48), asfloat(v65))); // d324
                v63 = asuint(mad(0.49410588f, asfloat(v58), asfloat(v63))); // d32c
                v62 = v38; // d334
                v52 = asuint(mad(0.70710653f, asfloat(v47), (-asfloat(v64)))); // d338
                v58 = v37; // d344
                v64 = asuint((0.96592563f * asfloat(v47))); // d348
                v66 = asuint((0.96592563f * asfloat(v48))); // d350
                v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v63)), 0.0f).x); // d358
                v62 = asuint(mad(0.5961513f, asfloat(v65), asfloat(v62))); // d364
                v58 = asuint(mad(0.5961513f, asfloat(v52), asfloat(v58))); // d36c
                v52 = asuint(mad(0.25881982f, asfloat(v53), (-asfloat(v64)))); // d374
                v64 = v37; // d380
                v63 = asuint(mad(-0.25881982f, asfloat(v54), (-asfloat(v66)))); // d384
                v65 = v38; // d390
                v66 = asuint((0.258816f * asfloat(v53))); // d394
                v67 = asuint((0.258816f * asfloat(v54))); // d39c
                v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v62)), 0.0f).x); // d3a4
                v64 = asuint(mad(0.7043906f, asfloat(v52), asfloat(v64))); // d3b0
                v65 = asuint(mad(0.7043906f, asfloat(v63), asfloat(v65))); // d3b8
                v66 = asuint(mad(0.96592665f, asfloat(v47), asfloat(v66))); // d3c0
                v62 = v37; // d3c8
                v52 = asuint(mad(0.96592665f, asfloat(v48), (-asfloat(v67)))); // d3cc
                v63 = v38; // d3d8
                v67 = asuint((0.70710796f * asfloat(v47))); // d3dc
                v68 = asuint((0.70710796f * asfloat(v48))); // d3e4
                v64 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // d3ec
                v62 = asuint(mad(0.8184876f, asfloat(v66), asfloat(v62))); // d3f8
                v63 = asuint(mad(0.8184876f, asfloat(v52), asfloat(v63))); // d400
                v52 = asuint(mad(-0.70710564f, asfloat(v53), (-asfloat(v67)))); // d408
                v65 = asuint(mad(0.70710564f, asfloat(v54), (-asfloat(v68)))); // d414
                v66 = v37; // d420
                v67 = v38; // d424
                v53 = asuint((0.96592575f * asfloat(v53))); // d428
                v54 = asuint((0.96592575f * asfloat(v54))); // d430
                v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // d438
                v66 = asuint(mad(0.9381556f, asfloat(v52), asfloat(v66))); // d444
                v67 = asuint(mad(0.9381556f, asfloat(v65), asfloat(v67))); // d44c
                v53 = asuint(mad(0.25881922f, asfloat(v47), asfloat(v53))); // d454
                v47 = asuint(mad(0.25881922f, asfloat(v48), (-asfloat(v54)))); // d45c
                v48 = v37; // d468
                v52 = v38; // d46c
                v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // d470
                v63 = v39; // d47c
                v65 = v39; // d480
                v48 = asuint(mad(1.0631465f, asfloat(v53), asfloat(v48))); // d484
                v52 = asuint(mad(1.0631465f, asfloat(v47), asfloat(v52))); // d48c
                v53 = v39; // d494
                v66 = v39; // d498
                v67 = v39; // d49c
                v68 = v39; // d4a0
                v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v52)), 0.0f).x); // d4a4
                v48 = asuint((mad(asfloat(v44), 0.5f, 0.5f) * 2.0f)); // d4b0
                v52 = v39; // d4b8
                v69 = v39; // d4bc
                v70 = v39; // d4c0
                v71 = v39; // d4c4
                v48 = asuint((asfloat(v45) * asfloat(v48))); // d4c8
                v73 = v39; // d4cc
                v51 = asuint((0.00032552084f * asfloat(v51))); // d4d0
                v48 = asuint((asfloat(v48) * asfloat(v42))); // d4d8
                v51 = m8 ? 0x3a800000u : v51; // d4dc
                v52 = asuint(mad(-0.044194173f, asfloat(v48), asfloat(v52))); // d4e8
                v53 = asuint(mad(-0.095090725f, asfloat(v48), asfloat(v53))); // d4f0
                v63 = asuint(mad(-0.157518f, asfloat(v48), asfloat(v63))); // d4f8
                v65 = asuint(mad(-0.22963966f, asfloat(v48), asfloat(v65))); // d500
                v66 = asuint(mad(-0.31029314f, asfloat(v48), asfloat(v66))); // d508
                v67 = asuint(mad(-0.3986559f, asfloat(v48), asfloat(v67))); // d510
                v68 = asuint(mad(-0.49410588f, asfloat(v48), asfloat(v68))); // d518
                v69 = asuint(mad(-0.5961513f, asfloat(v48), asfloat(v69))); // d520
                v70 = asuint(mad(-0.7043906f, asfloat(v48), asfloat(v70))); // d528
                v71 = asuint(mad(-0.9381556f, asfloat(v48), asfloat(v71))); // d530
                v73 = asuint(mad(-1.0631465f, asfloat(v48), asfloat(v73))); // d538
                m20 = (asfloat(v52) > asfloat(v49)); // d544
                v52 = v39; // d54c
                v52 = asuint(mad(-0.8184876f, asfloat(v48), asfloat(v52))); // d550
                m12 = (asfloat(v53) > asfloat(v57)); // d55c
                v53 = m20 ? 0x3f74afb1u : 0x0u; // d564
                v49 = asuint((asfloat(v53) * asfloat(v49))); // d570
                vcc = (asfloat(v63) > asfloat(v55)); // d578
                v63 = m12 ? 0x3f67a822u : 0x0u; // d57c
                v72 = asuint((asfloat(v63) + asfloat(v53))); // d588
                v49 = asuint(mad(asfloat(v63), asfloat(v57), asfloat(v49))); // d58c
                m14 = (asfloat(v65) > asfloat(v59)); // d594
                v65 = vcc ? 0x3f57ace6u : 0x0u; // d59c
                v72 = asuint((asfloat(v72) + asfloat(v65))); // d5a8
                v49 = asuint(mad(asfloat(v65), asfloat(v55), asfloat(v49))); // d5ac
                m16 = (asfloat(v66) > asfloat(v56)); // d5b4
                v66 = m14 ? 0x3f453656u : 0x0u; // d5bc
                v53 = asuint((asfloat(v72) + asfloat(v66))); // d5c8
                v49 = asuint(mad(asfloat(v66), asfloat(v59), asfloat(v49))); // d5cc
                m18 = (asfloat(v67) > asfloat(v61)); // d5d4
                v67 = m16 ? 0x3f3090a1u : 0x0u; // d5dc
                v53 = asuint((asfloat(v53) + asfloat(v67))); // d5e8
                v49 = asuint(mad(asfloat(v67), asfloat(v56), asfloat(v49))); // d5ec
                m22 = (asfloat(v68) > asfloat(v60)); // d5f4
                v68 = m18 ? 0x3f19f1b0u : 0x0u; // d5fc
                v57 = m22 ? 0x3f018247u : 0x0u; // d608
                v53 = asuint((asfloat(v53) + asfloat(v68))); // d614
                v49 = asuint(mad(asfloat(v68), asfloat(v61), asfloat(v49))); // d618
                m24 = (asfloat(v69) > asfloat(v58)); // d620
                v53 = asuint((asfloat(v53) + asfloat(v57))); // d628
                v49 = asuint(mad(asfloat(v57), asfloat(v60), asfloat(v49))); // d62c
                v55 = m24 ? 0x3ecec542u : 0x0u; // d630
                m26 = (asfloat(v70) > asfloat(v64)); // d640
                v53 = asuint((asfloat(v53) + asfloat(v55))); // d648
                v49 = asuint(mad(asfloat(v55), asfloat(v58), asfloat(v49))); // d64c
                m28 = (asfloat(v52) > asfloat(v62)); // d654
                v52 = m26 ? 0x3e975a1eu : 0x0u; // d65c
                v48 = m28 ? 0x3e39de64u : 0x0u; // d668
                v53 = asuint((asfloat(v53) + asfloat(v52))); // d674
                m30 = (asfloat(v71) > asfloat(v54)); // d67c
                v49 = asuint(mad(asfloat(v52), asfloat(v64), asfloat(v49))); // d684
                v53 = asuint((asfloat(v53) + asfloat(v48))); // d688
                v56 = m30 ? 0x3d7d5090u : 0x0u; // d68c
                v49 = asuint(mad(asfloat(v48), asfloat(v62), asfloat(v49))); // d698
                m32 = (asfloat(v73) > asfloat(v47)); // d6a0
                v53 = asuint((asfloat(v53) + asfloat(v56))); // d6a8
                v49 = asuint(mad(asfloat(v56), asfloat(v54), asfloat(v49))); // d6ac
                v57 = m32 ? 0xbd8152f0u : 0x0u; // d6b0
                v52 = asuint((asfloat(v53) + asfloat(v57))); // d6bc
                v49 = asuint(mad(asfloat(v57), asfloat(v47), asfloat(v49))); // d6c0
                v48 = asuint(max(0.00001f, asfloat(v52))); // d6c4
                m34 = lg(0.0f, asfloat(v52)); // d6cc
                v48 = asuint((1.0f / asfloat(v48))); // d6d4
                v47 = asuint(mad(asfloat(v48), (-asfloat(v49)), asfloat(v39))); // d6d8
                v48 = asuint((1.0f / asfloat(v45))); // d6e0
                v47 = asuint((asfloat(v47) * asfloat(v46))); // d6e4
                v47 = m34 ? v47 : 0x0u; // d6e8
                v47 = asuint(saturate(mul_leg(asfloat(v47), asfloat(v48)))); // d6f0
                v47 = asuint(max(0.03125f, asfloat(v47))); // d6f8
                v48 = asuint((asfloat(v47) * asfloat(v47))); // d700
                v47 = asuint(saturate((3.0f * asfloat(v47)))); // d704
                v49 = asuint(min(0.0019531249f, asfloat(v48))); // d710
                v52 = asuint(min(0.009042246f, asfloat(v48))); // d718
                v53 = asuint(min(0.02481192f, asfloat(v48))); // d720
                v54 = asuint(min(0.052734375f, asfloat(v48))); // d728
                v47 = asuint((asfloat(v47) * asfloat(v44))); // d730
                v49 = asuint(saturate((-0.0009765625f + asfloat(v49)))); // d734
                v52 = asuint(saturate((-0.0019531249f + asfloat(v52)))); // d740
                v53 = asuint(saturate((-0.009042246f + asfloat(v53)))); // d74c
                v54 = asuint(saturate((-0.02481192f + asfloat(v54)))); // d758
                v49 = m20 ? 0x0u : v49; // d764
                v52 = m12 ? 0x0u : v52; // d76c
                v53 = vcc ? 0x0u : v53; // d774
                v54 = m14 ? 0x0u : v54; // d77c
                v49 = asuint((asfloat(v49) + asfloat(v51))); // d784
                v51 = asuint(min(0.096281834f, asfloat(v48))); // d788
                v49 = asuint((asfloat(v49) + asfloat(v52))); // d790
                v52 = asuint(min(0.15892652f, asfloat(v48))); // d794
                v51 = asuint(saturate((-0.052734375f + asfloat(v51)))); // d79c
                v49 = asuint((asfloat(v49) + asfloat(v53))); // d7a8
                v53 = asuint(min(0.24414061f, asfloat(v48))); // d7ac
                v52 = asuint(saturate((-0.096281834f + asfloat(v52)))); // d7b4
                v51 = m16 ? 0x0u : v51; // d7c0
                v49 = asuint((asfloat(v49) + asfloat(v54))); // d7c8
                v54 = asuint(min(0.35539636f, asfloat(v48))); // d7cc
                v53 = asuint(saturate((-0.15892652f + asfloat(v53)))); // d7d4
                v52 = m18 ? 0x0u : v52; // d7e0
                v49 = asuint((asfloat(v49) + asfloat(v51))); // d7e8
                v51 = asuint(min(0.4961661f, asfloat(v48))); // d7ec
                v54 = asuint(saturate((-0.24414061f + asfloat(v54)))); // d7f4
                v53 = m22 ? 0x0u : v53; // d800
                v49 = asuint((asfloat(v49) + asfloat(v52))); // d808
                v52 = asuint(min(0.66992193f, asfloat(v48))); // d80c
                v51 = asuint(saturate((-0.35539636f + asfloat(v51)))); // d814
                v54 = m24 ? 0x0u : v54; // d820
                v49 = asuint((asfloat(v49) + asfloat(v53))); // d828
                v53 = asuint(min(0.8801359f, asfloat(v48))); // d82c
                v52 = asuint(saturate((-0.4961661f + asfloat(v52)))); // d834
                v51 = m26 ? 0x0u : v51; // d840
                v49 = asuint((asfloat(v49) + asfloat(v54))); // d848
                v53 = asuint(saturate((-0.66992193f + asfloat(v53)))); // d84c
                v54 = asuint(min(1.1302804f, asfloat(v48))); // d858
                v52 = m28 ? 0x0u : v52; // d860
                v48 = asuint((1.0f / asfloat(v48))); // d868
                v49 = asuint((asfloat(v49) + asfloat(v51))); // d86c
                v53 = m30 ? 0x0u : v53; // d870
                v51 = asuint(saturate((-0.8801359f + asfloat(v54)))); // d878
                v49 = asuint((asfloat(v49) + asfloat(v52))); // d884
                v51 = m32 ? 0x0u : v51; // d888
                v49 = asuint((asfloat(v49) + asfloat(v53))); // d890
                v49 = asuint((asfloat(v49) + asfloat(v51))); // d894
                v48 = asuint(mul_leg(asfloat(v49), asfloat(v48))); // d898
                v49 = asuint((asfloat(v48) * asfloat(v50))); // d89c
                v48 = m8 ? v49 : v48; // d8a0
                v49 = asuint((asfloat(v48) * asfloat(v48))); // d8a8
                v48 = asuint(mad(asfloat(v48), -2.0f, 3.0f)); // d8ac
                v48 = asuint(mad(asfloat(v49), asfloat(v48), (-asfloat(v49)))); // d8b8
                v49 = asuint(mad(asfloat(v47), asfloat(v48), asfloat(v49))); // d8c0
            }
        }
        else
        {
            vcc = (2.0f > asfloat(v45)); // c934
            m12 = (m10 || vcc); // c938
            vcc = m40; // c93c
            v51 = m12 ? 0x1u : 0x0u; // c940
            if (vcc)
            {
                v49 = 0xffffffffu; // c94c
                m12 = !m12; // c950
                m24 = true; // c954
                if (m12)
                {
                    s20 = 0x92u; // c964
                    s21 = 0xc00000u; // c968
                    s22 = 0x14000000u; // c970
                    s23 = 0x0u; // c974
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v37), asfloat(v38)), 0.0f); v49 = asuint(t.x); v50 = asuint(t.y); } // c97c
                    v49 = asuint((asfloat(v39) - asfloat(v49))); // c98c
                    v50 = asuint(mad(0.5f, asfloat(v43), asfloat(v50))); // c990
                    v49 = asuint((asfloat(v49) * asfloat(v46))); // c994
                    vcc = (asfloat(v39) > asfloat(v50)); // c998
                    m12 = !(2.0f < asfloat(v49)); // c99c
                    m12 = (m12 || vcc); // c9a4
                    v49 = m12 ? 0xffffffffu : 0x0u; // c9a8
                }
                vcc = (0xffffffffu == v49); // c9b4
                v51 = vcc ? 0x1u : 0x0u; // c9b8
            }
            v49 = asuint((0.25f * asfloat(v48))); // c9c8
            v50 = asuint((0.5f * asfloat(v47))); // c9d0
            v52 = asuint((asfloat(v48) + asfloat(v48))); // c9d4
            v54 = asuint((-0.125f * asfloat(v47))); // c9d8
            v55 = asuint((0.5f * asfloat(v48))); // c9e0
            v49 = asuint(mad(asfloat(s51), asfloat(v49), asfloat(v38))); // c9e4
            v50 = asuint(mad(asfloat(s51), asfloat(v50), asfloat(v38))); // c9ec
            v52 = asuint(mad(asfloat(s50), asfloat(v52), asfloat(v37))); // c9f4
            v53 = asuint(mad(asfloat(s50), (-asfloat(v47)), asfloat(v37))); // c9fc
            s23 = 0x0u; // ca04
            s22 = 0x18500000u; // ca08
            s21 = 0xc00000u; // ca10
            s20 = 0x3092u; // ca18
            v55 = asuint(mad(asfloat(s50), asfloat(v55), asfloat(v37))); // ca1c
            v54 = asuint(mad(asfloat(s51), asfloat(v54), asfloat(v38))); // ca24
            m28 = true; // ca2c
            v49 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v53), asfloat(v49)), asfloat(v39))); // ca34
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v52), asfloat(v50)), asfloat(v39))); // ca40
            v52 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v55), asfloat(v54)), asfloat(v39))); // ca4c
            v49 = asuint((asfloat(v50) + asfloat(v49))); // ca5c
            v50 = asuint((asfloat(v49) + asfloat(v52))); // ca64
            v49 = asuint((0.33333334f * asfloat(v50))); // ca68
            if (0x0u == v51)
            {
                vcc = (0.0001f <= asfloat(v49)); // ca78
                v51 = 0x0u; // ca80
                m12 = !m8; // ca84
                m12 = (m12 || vcc); // ca88
                m30 = true; // ca8c
                if (m12)
                {
                    v48 = asuint((asfloat(v45) * asfloat(v48))); // ca94
                    v47 = asuint((asfloat(v45) * asfloat(v47))); // ca98
                    v51 = v37; // caa4
                    v52 = v38; // caa8
                    v53 = asuint((asfloat(s50) * asfloat(v48))); // caac
                    v54 = asuint((asfloat(v47) * asfloat(v35))); // cab0
                    v47 = asuint((asfloat(s50) * asfloat(v47))); // cab4
                    v48 = asuint((asfloat(v48) * asfloat(v35))); // cab8
                    s20 = 0x92u; // cabc
                    v55 = asuint((0.9238795f * asfloat(v53))); // cac0
                    v56 = asuint((0.9238795f * asfloat(v54))); // cac8
                    v57 = asuint((0.9238795f * asfloat(v47))); // cad0
                    v58 = asuint((0.9238795f * asfloat(v48))); // cad8
                    v59 = asuint((0.92387974f * asfloat(v47))); // cae0
                    v55 = asuint(mad(0.38268343f, asfloat(v47), (-asfloat(v55)))); // cae8
                    v56 = asuint(mad(0.38268343f, asfloat(v48), asfloat(v56))); // caf4
                    v57 = asuint(mad(0.38268343f, asfloat(v53), (-asfloat(v57)))); // cafc
                    v58 = asuint(mad(-0.38268343f, asfloat(v54), (-asfloat(v58)))); // cb08
                    s21 = 0xc00000u; // cb14
                    v51 = asuint(mad(0.081189886f, asfloat(v55), asfloat(v51))); // cb1c
                    v55 = v37; // cb24
                    v52 = asuint(mad(0.081189886f, asfloat(v56), asfloat(v52))); // cb28
                    v56 = v38; // cb30
                    s22 = 0x14000000u; // cb34
                    s23 = 0x0u; // cb38
                    v55 = asuint(mad(0.17469282f, asfloat(v57), asfloat(v55))); // cb3c
                    v57 = v59; // cb44
                    v56 = asuint(mad(0.17469282f, asfloat(v58), asfloat(v56))); // cb48
                    v58 = asuint((0.38268298f * asfloat(v54))); // cb50
                    v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v52)), 0.0f).x); // cb5c
                    v60 = asuint((0.3826839f * asfloat(v47))); // cb68
                    v57 = asuint(mad(0.38268298f, asfloat(v53), asfloat(v57))); // cb70
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v55), asfloat(v56)), 0.0f).x); // cb78
                    v56 = v37; // cb84
                    v55 = asuint(mad(0.92387974f, asfloat(v48), (-asfloat(v58)))); // cb88
                    v58 = v38; // cb94
                    v62 = asuint((0.3826839f * asfloat(v48))); // cb98
                    v63 = v38; // cba0
                    v56 = asuint(mad(0.28937906f, asfloat(v57), asfloat(v56))); // cba4
                    v57 = v37; // cbac
                    v58 = asuint(mad(0.28937906f, asfloat(v55), asfloat(v58))); // cbb0
                    v55 = asuint(mad(-0.9238793f, asfloat(v53), (-asfloat(v60)))); // cbb8
                    v62 = asuint(mad(0.9238793f, asfloat(v54), (-asfloat(v62)))); // cbc4
                    v64 = asuint((0.38268384f * asfloat(v47))); // cbd0
                    v65 = v37; // cbd8
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v58)), 0.0f).x); // cbdc
                    v57 = asuint(mad(0.421875f, asfloat(v55), asfloat(v57))); // cbe8
                    v55 = asuint((0.38268384f * asfloat(v48))); // cbf0
                    v63 = asuint(mad(0.421875f, asfloat(v62), asfloat(v63))); // cbf8
                    v58 = asuint(mad(0.9238794f, asfloat(v53), (-asfloat(v64)))); // cc00
                    v64 = asuint((0.3826839f * asfloat(v54))); // cc0c
                    v62 = asuint((0.3826839f * asfloat(v53))); // cc14
                    v55 = asuint(mad(-0.9238794f, asfloat(v54), (-asfloat(v55)))); // cc1c
                    v66 = v38; // cc28
                    v65 = asuint(mad(0.5700449f, asfloat(v58), asfloat(v65))); // cc2c
                    v61 = asuint((0.92387974f * asfloat(v48))); // cc34
                    v47 = asuint(mad(0.9238793f, asfloat(v47), (-asfloat(v62)))); // cc3c
                    v62 = v37; // cc48
                    v66 = asuint(mad(0.5700449f, asfloat(v55), asfloat(v66))); // cc4c
                    v64 = asuint(mad(0.9238793f, asfloat(v48), asfloat(v64))); // cc54
                    v67 = v38; // cc5c
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v63)), 0.0f).x); // cc60
                    v62 = asuint(mad(0.7323776f, asfloat(v47), asfloat(v62))); // cc6c
                    v47 = asuint(mad(-0.38268295f, asfloat(v53), (-asfloat(v59)))); // cc74
                    v58 = v37; // cc80
                    v55 = asuint(mad(0.38268295f, asfloat(v54), (-asfloat(v61)))); // cc84
                    v59 = v38; // cc90
                    v67 = asuint(mad(0.7323776f, asfloat(v64), asfloat(v67))); // cc94
                    v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // cc9c
                    v54 = asuint((0.9238793f * asfloat(v54))); // cca8
                    v58 = asuint(mad(0.90773046f, asfloat(v47), asfloat(v58))); // ccb0
                    v59 = asuint(mad(0.90773046f, asfloat(v55), asfloat(v59))); // ccb8
                    v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v67)), 0.0f).x); // ccc0
                    v60 = asuint(mad(0.9238793f, asfloat(v53), asfloat(v60))); // cccc
                    v47 = asuint(mad(0.3826839f, asfloat(v48), (-asfloat(v54)))); // ccd4
                    v48 = v37; // cce0
                    v53 = v38; // cce4
                    v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // cce8
                    v55 = v39; // ccf4
                    v58 = v39; // ccf8
                    v48 = asuint(mad(1.0952f, asfloat(v60), asfloat(v48))); // ccfc
                    v53 = asuint(mad(1.0952f, asfloat(v47), asfloat(v53))); // cd04
                    v59 = v39; // cd0c
                    v60 = v39; // cd10
                    v65 = v39; // cd14
                    v50 = asuint((0.00032552084f * asfloat(v50))); // cd18
                    v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v53)), 0.0f).x); // cd20
                    v48 = asuint((mad(asfloat(v44), 0.5f, 0.5f) * 2.0f)); // cd2c
                    v53 = v39; // cd34
                    v50 = m8 ? 0x3a800000u : v50; // cd38
                    v48 = asuint((asfloat(v45) * asfloat(v48))); // cd44
                    v48 = asuint((asfloat(v48) * asfloat(v42))); // cd48
                    v53 = asuint(mad(-0.081189886f, asfloat(v48), asfloat(v53))); // cd4c
                    v55 = asuint(mad(-0.17469282f, asfloat(v48), asfloat(v55))); // cd54
                    v58 = asuint(mad(-0.28937906f, asfloat(v48), asfloat(v58))); // cd5c
                    v59 = asuint(mad(-0.421875f, asfloat(v48), asfloat(v59))); // cd64
                    v60 = asuint(mad(-0.5700449f, asfloat(v48), asfloat(v60))); // cd6c
                    v65 = asuint(mad(-1.0952f, asfloat(v48), asfloat(v65))); // cd74
                    m14 = (asfloat(v53) > asfloat(v51)); // cd80
                    v53 = v39; // cd88
                    vcc = (asfloat(v55) > asfloat(v52)); // cd90
                    v55 = m14 ? 0x3f6b3724u : 0x0u; // cd94
                    v53 = asuint(mad(-0.7323776f, asfloat(v48), asfloat(v53))); // cda0
                    v63 = vcc ? 0x3f534755u : 0x0u; // cda8
                    v51 = asuint((asfloat(v55) * asfloat(v51))); // cdb4
                    v51 = asuint(mad(asfloat(v63), asfloat(v52), asfloat(v51))); // cdb8
                    m16 = (asfloat(v58) > asfloat(v56)); // cdc0
                    v58 = v39; // cdc8
                    v64 = m16 ? 0x3f35eb41u : 0x0u; // cdcc
                    v58 = asuint(mad(-0.90773046f, asfloat(v48), asfloat(v58))); // cdd8
                    v51 = asuint(mad(asfloat(v64), asfloat(v56), asfloat(v51))); // cde0
                    m12 = (asfloat(v59) > asfloat(v57)); // cde8
                    v59 = asuint((asfloat(v63) + asfloat(v55))); // cdf0
                    v59 = asuint((asfloat(v59) + asfloat(v64))); // cdf4
                    m18 = (asfloat(v60) > asfloat(v61)); // cdfc
                    v60 = m12 ? 0x3f140000u : 0x0u; // ce04
                    m20 = (asfloat(v53) > asfloat(v62)); // ce14
                    v53 = m18 ? 0x3edc2314u : 0x0u; // ce1c
                    v55 = asuint((asfloat(v59) + asfloat(v60))); // ce28
                    v51 = asuint(mad(asfloat(v60), asfloat(v57), asfloat(v51))); // ce2c
                    m22 = (asfloat(v58) > asfloat(v54)); // ce34
                    v48 = m20 ? 0x3e8905ceu : 0x0u; // ce3c
                    v52 = asuint((asfloat(v55) + asfloat(v53))); // ce48
                    v51 = asuint(mad(asfloat(v53), asfloat(v61), asfloat(v51))); // ce4c
                    v55 = m22 ? 0x3dbcf7d0u : 0x0u; // ce50
                    v52 = asuint((asfloat(v52) + asfloat(v48))); // ce5c
                    v51 = asuint(mad(asfloat(v48), asfloat(v62), asfloat(v51))); // ce60
                    m24 = (asfloat(v65) > asfloat(v47)); // ce68
                    v52 = asuint((asfloat(v52) + asfloat(v55))); // ce70
                    v51 = asuint(mad(asfloat(v55), asfloat(v54), asfloat(v51))); // ce74
                    v56 = m24 ? 0xbdc2f830u : 0x0u; // ce78
                    v52 = asuint((asfloat(v52) + asfloat(v56))); // ce84
                    v51 = asuint(mad(asfloat(v56), asfloat(v47), asfloat(v51))); // ce88
                    v48 = asuint(max(0.00001f, asfloat(v52))); // ce8c
                    m26 = lg(0.0f, asfloat(v52)); // ce94
                    v48 = asuint((1.0f / asfloat(v48))); // ce9c
                    v47 = asuint(mad(asfloat(v48), (-asfloat(v51)), asfloat(v39))); // cea0
                    v48 = asuint((1.0f / asfloat(v45))); // cea8
                    v47 = asuint((asfloat(v47) * asfloat(v46))); // ceac
                    v47 = m26 ? v47 : 0x0u; // ceb0
                    v47 = asuint(saturate(mul_leg(asfloat(v47), asfloat(v48)))); // ceb8
                    v47 = asuint(max(0.03125f, asfloat(v47))); // cec0
                    v48 = asuint((asfloat(v47) * asfloat(v47))); // cec8
                    v47 = asuint(saturate((3.0f * asfloat(v47)))); // cecc
                    v51 = asuint(min(0.0065917973f, asfloat(v48))); // ced8
                    v52 = asuint(min(0.030517584f, asfloat(v48))); // cee0
                    v53 = asuint(min(0.08374024f, asfloat(v48))); // cee8
                    v54 = asuint(min(0.17797852f, asfloat(v48))); // cef0
                    v47 = asuint((asfloat(v47) * asfloat(v44))); // cef8
                    v51 = asuint(saturate((-0.0009765625f + asfloat(v51)))); // cefc
                    v52 = asuint(saturate((-0.0065917973f + asfloat(v52)))); // cf08
                    v53 = asuint(saturate((-0.030517584f + asfloat(v53)))); // cf14
                    v54 = asuint(saturate((-0.08374024f + asfloat(v54)))); // cf20
                    v51 = m14 ? 0x0u : v51; // cf2c
                    v52 = vcc ? 0x0u : v52; // cf34
                    v53 = m16 ? 0x0u : v53; // cf3c
                    v54 = m12 ? 0x0u : v54; // cf44
                    v50 = asuint((asfloat(v51) + asfloat(v50))); // cf4c
                    v51 = asuint(min(0.32495117f, asfloat(v48))); // cf50
                    v50 = asuint((asfloat(v50) + asfloat(v52))); // cf58
                    v52 = asuint(min(0.53637695f, asfloat(v48))); // cf5c
                    v51 = asuint(saturate((-0.17797852f + asfloat(v51)))); // cf64
                    v50 = asuint((asfloat(v50) + asfloat(v53))); // cf70
                    v53 = asuint(min(0.8239746f, asfloat(v48))); // cf74
                    v52 = asuint(saturate((-0.32495117f + asfloat(v52)))); // cf7c
                    v51 = m18 ? 0x0u : v51; // cf88
                    v50 = asuint((asfloat(v50) + asfloat(v54))); // cf90
                    v53 = asuint(saturate((-0.53637695f + asfloat(v53)))); // cf94
                    v54 = asuint(min(1.1994629f, asfloat(v48))); // cfa0
                    v52 = m20 ? 0x0u : v52; // cfa8
                    v48 = asuint((1.0f / asfloat(v48))); // cfb0
                    v50 = asuint((asfloat(v50) + asfloat(v51))); // cfb4
                    v53 = m22 ? 0x0u : v53; // cfb8
                    v51 = asuint(saturate((-0.8239746f + asfloat(v54)))); // cfc0
                    v50 = asuint((asfloat(v50) + asfloat(v52))); // cfcc
                    v51 = m24 ? 0x0u : v51; // cfd0
                    v50 = asuint((asfloat(v50) + asfloat(v53))); // cfd8
                    v50 = asuint((asfloat(v50) + asfloat(v51))); // cfdc
                    v48 = asuint(mul_leg(asfloat(v50), asfloat(v48))); // cfe0
                    v49 = asuint((asfloat(v48) * asfloat(v49))); // cfe4
                    v48 = m8 ? v49 : v48; // cfe8
                    v51 = asuint((asfloat(v48) * asfloat(v48))); // cff0
                    v48 = asuint(mad(asfloat(v48), -2.0f, 3.0f)); // cff4
                    v48 = asuint(mad(asfloat(v51), asfloat(v48), (-asfloat(v51)))); // d000
                    v51 = asuint(mad(asfloat(v47), asfloat(v48), asfloat(v51))); // d008
                }
                v49 = v51; // d010
            }
        }
        v47 = v49; // d8cc
    }
    // d8d8: whether every lane of the console wave holds the same v49 (a NaN is unlike everything)
    if (g17f)
    {
        float x = asfloat(v49);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[11u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[12u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g17f) scc = wave_words[11u + own * WORDS] != wave_words[12u + own * WORDS];
    if (g17f)
    {
        if (scc)
        {
            v40 = 0x1u ^ v40; // d8e8
            v47 = 0x0u; // d8ec
            vcc = (2.0f > asfloat(v45)); // d8f0
            m10 = (m10 || vcc); // d8f4
            vcc = m40; // d8f8
            v48 = m10 ? 0x1u : 0x0u; // d8fc
            v36 = asuint(tex_array(e_0_5e0).Load(int4(int3(v40, v36, v47), 0)).x); // d908
            v36 = asuint((asfloat(v36) + asfloat(v41))); // d918
            v36 = asuint(fract(asfloat(v36))); // d91c
            v40 = asuint(trunc(asfloat(v36))); // d920
            v36 = asuint((asfloat(v36) - asfloat(v40))); // d924
            v40 = asuint(sin_turns(asfloat(v36))); // d928
            v41 = asuint(cos_turns(asfloat(v36))); // d92c
            if (vcc)
            {
                v36 = 0xffffffffu; // d934
                m10 = !m10; // d938
                m24 = true; // d93c
                if (m10)
                {
                    s20 = 0x92u; // d94c
                    s21 = 0xc00000u; // d950
                    s22 = 0x14000000u; // d958
                    s23 = 0x0u; // d95c
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v37), asfloat(v38)), 0.0f); v47 = asuint(t.x); v48 = asuint(t.y); } // d964
                    v36 = asuint((asfloat(v39) - asfloat(v47))); // d974
                    v43 = asuint(mad(0.5f, asfloat(v43), asfloat(v48))); // d978
                    v36 = asuint((asfloat(v36) * asfloat(v46))); // d980
                    vcc = (asfloat(v39) > asfloat(v43)); // d984
                    m10 = !(2.0f < asfloat(v36)); // d988
                    m10 = (m10 || vcc); // d990
                    v36 = m10 ? 0xffffffffu : 0x0u; // d994
                }
                vcc = (0xffffffffu == v36); // d9a0
                v48 = vcc ? 0x1u : 0x0u; // d9a4
            }
            v36 = asuint((asfloat(s51) * 0.5f)); // d9b4
            v43 = asuint((asfloat(s50) + asfloat(s50))); // d9bc
            v51 = asuint((-0.125f * asfloat(s51))); // d9c4
            v52 = asuint((asfloat(s50) * 0.5f)); // d9d0
            v47 = asuint(mad(asfloat(v35), asfloat(v40), asfloat(v38))); // d9d8
            v36 = asuint(mad(asfloat(v36), asfloat(v41), asfloat(v38))); // d9e0
            v43 = asuint(mad(asfloat(v43), asfloat(v40), asfloat(v37))); // d9e8
            v50 = asuint(mad(asfloat(v41), (-asfloat(s50)), asfloat(v37))); // d9f0
            s23 = 0x0u; // d9f8
            s22 = 0x18500000u; // d9fc
            s21 = 0xc00000u; // da04
            s20 = 0x3092u; // da0c
            v52 = asuint(mad(asfloat(v52), asfloat(v40), asfloat(v37))); // da10
            v51 = asuint(mad(asfloat(v51), asfloat(v41), asfloat(v38))); // da18
            m26 = true; // da20
            v47 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v50), asfloat(v47)), asfloat(v39))); // da28
            v36 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v43), asfloat(v36)), asfloat(v39))); // da34
            v43 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v52), asfloat(v51)), asfloat(v39))); // da40
            v36 = asuint((asfloat(v36) + asfloat(v47))); // da50
            v36 = asuint((asfloat(v36) + asfloat(v43))); // da58
            v47 = asuint((0.33333334f * asfloat(v36))); // da5c
            if (0x0u == v48)
            {
                vcc = (0.0001f <= asfloat(v47)); // da6c
                v43 = 0x0u; // da74
                m10 = !m8; // da78
                m10 = (m10 || vcc); // da7c
                m28 = true; // da80
                if (m10)
                {
                    v40 = asuint((asfloat(v40) * asfloat(v45))); // da88
                    v41 = asuint((asfloat(v41) * asfloat(v45))); // da8c
                    v43 = v37; // da98
                    v48 = v38; // da9c
                    v50 = asuint((asfloat(s50) * asfloat(v40))); // daa0
                    v40 = asuint((asfloat(v40) * asfloat(v35))); // daa4
                    v51 = asuint((asfloat(s50) * asfloat(v41))); // daa8
                    v35 = asuint((asfloat(v41) * asfloat(v35))); // daac
                    s20 = 0x92u; // dab0
                    v41 = asuint((0.9238795f * asfloat(v50))); // dab4
                    v52 = asuint((0.38268343f * asfloat(v40))); // dabc
                    v53 = asuint((0.9238795f * asfloat(v51))); // dac4
                    v54 = asuint((0.9238795f * asfloat(v40))); // dacc
                    v55 = asuint((0.92387974f * asfloat(v51))); // dad4
                    v41 = asuint(mad(0.38268343f, asfloat(v51), (-asfloat(v41)))); // dadc
                    v52 = asuint(mad(0.9238795f, asfloat(v35), asfloat(v52))); // dae8
                    v53 = asuint(mad(0.38268343f, asfloat(v50), (-asfloat(v53)))); // daf0
                    v54 = asuint(mad(-0.38268343f, asfloat(v35), (-asfloat(v54)))); // dafc
                    s21 = 0xc00000u; // db08
                    v43 = asuint(mad(0.081189886f, asfloat(v41), asfloat(v43))); // db10
                    v41 = v37; // db18
                    v48 = asuint(mad(0.081189886f, asfloat(v52), asfloat(v48))); // db1c
                    v52 = v38; // db24
                    s22 = 0x14000000u; // db28
                    s23 = 0x0u; // db2c
                    v41 = asuint(mad(0.17469282f, asfloat(v53), asfloat(v41))); // db30
                    v53 = v55; // db38
                    v52 = asuint(mad(0.17469282f, asfloat(v54), asfloat(v52))); // db3c
                    v54 = asuint((0.38268298f * asfloat(v35))); // db44
                    v43 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v43), asfloat(v48)), 0.0f).x); // db50
                    v56 = asuint((0.3826839f * asfloat(v51))); // db5c
                    v53 = asuint(mad(0.38268298f, asfloat(v50), asfloat(v53))); // db64
                    v41 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v52)), 0.0f).x); // db6c
                    v52 = v37; // db78
                    v48 = asuint(mad(0.92387974f, asfloat(v40), (-asfloat(v54)))); // db7c
                    v54 = v38; // db88
                    v58 = asuint((0.3826839f * asfloat(v40))); // db8c
                    v59 = v38; // db94
                    v52 = asuint(mad(0.28937906f, asfloat(v53), asfloat(v52))); // db98
                    v53 = v37; // dba0
                    v54 = asuint(mad(0.28937906f, asfloat(v48), asfloat(v54))); // dba4
                    v48 = asuint(mad(-0.9238793f, asfloat(v50), (-asfloat(v56)))); // dbac
                    v58 = asuint(mad(0.9238793f, asfloat(v35), (-asfloat(v58)))); // dbb8
                    v60 = asuint((0.38268384f * asfloat(v51))); // dbc4
                    v61 = v37; // dbcc
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v54)), 0.0f).x); // dbd0
                    v53 = asuint(mad(0.421875f, asfloat(v48), asfloat(v53))); // dbdc
                    v48 = asuint((0.38268384f * asfloat(v40))); // dbe4
                    v59 = asuint(mad(0.421875f, asfloat(v58), asfloat(v59))); // dbec
                    v54 = asuint(mad(0.9238794f, asfloat(v50), (-asfloat(v60)))); // dbf4
                    v60 = asuint((0.9238793f * asfloat(v40))); // dc00
                    v58 = asuint((0.3826839f * asfloat(v50))); // dc08
                    v48 = asuint(mad(-0.9238794f, asfloat(v35), (-asfloat(v48)))); // dc10
                    v62 = v38; // dc1c
                    v61 = asuint(mad(0.5700449f, asfloat(v54), asfloat(v61))); // dc20
                    v57 = asuint((0.92387974f * asfloat(v40))); // dc28
                    v51 = asuint(mad(0.9238793f, asfloat(v51), (-asfloat(v58)))); // dc30
                    v58 = v37; // dc3c
                    v62 = asuint(mad(0.5700449f, asfloat(v48), asfloat(v62))); // dc40
                    v60 = asuint(mad(0.3826839f, asfloat(v35), asfloat(v60))); // dc48
                    v63 = v38; // dc50
                    v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v59)), 0.0f).x); // dc54
                    v58 = asuint(mad(0.7323776f, asfloat(v51), asfloat(v58))); // dc60
                    v48 = asuint(mad(-0.38268295f, asfloat(v50), (-asfloat(v55)))); // dc68
                    v54 = v37; // dc74
                    v51 = asuint(mad(0.38268295f, asfloat(v35), (-asfloat(v57)))); // dc78
                    v55 = v38; // dc84
                    v35 = asuint((0.9238793f * asfloat(v35))); // dc88
                    v63 = asuint(mad(0.7323776f, asfloat(v60), asfloat(v63))); // dc90
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // dc98
                    v56 = asuint(mad(0.9238793f, asfloat(v50), asfloat(v56))); // dca4
                    v54 = asuint(mad(0.90773046f, asfloat(v48), asfloat(v54))); // dcac
                    v55 = asuint(mad(0.90773046f, asfloat(v51), asfloat(v55))); // dcb4
                    v35 = asuint(mad(0.3826839f, asfloat(v40), (-asfloat(v35)))); // dcbc
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v63)), 0.0f).x); // dcc8
                    v37 = asuint(mad(1.0952f, asfloat(v56), asfloat(v37))); // dcd4
                    v48 = v39; // dcdc
                    v40 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // dce0
                    v38 = asuint(mad(1.0952f, asfloat(v35), asfloat(v38))); // dcec
                    v50 = v39; // dcf4
                    v51 = v39; // dcf8
                    v56 = v39; // dcfc
                    v36 = asuint((0.00032552084f * asfloat(v36))); // dd00
                    v35 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v37), asfloat(v38)), 0.0f).x); // dd08
                    v37 = asuint((mad(asfloat(v44), 0.5f, 0.5f) * 2.0f)); // dd14
                    v38 = v39; // dd1c
                    v36 = m8 ? 0x3a800000u : v36; // dd20
                    v37 = asuint((asfloat(v45) * asfloat(v37))); // dd2c
                    v37 = asuint((asfloat(v37) * asfloat(v42))); // dd30
                    v42 = v39; // dd34
                    v38 = asuint(mad(-0.081189886f, asfloat(v37), asfloat(v38))); // dd38
                    v42 = asuint(mad(-0.17469282f, asfloat(v37), asfloat(v42))); // dd40
                    v48 = asuint(mad(-0.28937906f, asfloat(v37), asfloat(v48))); // dd48
                    v50 = asuint(mad(-0.421875f, asfloat(v37), asfloat(v50))); // dd50
                    v51 = asuint(mad(-0.5700449f, asfloat(v37), asfloat(v51))); // dd58
                    v56 = asuint(mad(-1.0952f, asfloat(v37), asfloat(v56))); // dd60
                    m12 = (asfloat(v38) > asfloat(v43)); // dd6c
                    v38 = v39; // dd74
                    vcc = (asfloat(v42) > asfloat(v41)); // dd7c
                    v42 = m12 ? 0x3f6b3724u : 0x0u; // dd80
                    v38 = asuint(mad(-0.7323776f, asfloat(v37), asfloat(v38))); // dd8c
                    v54 = vcc ? 0x3f534755u : 0x0u; // dd94
                    m14 = (asfloat(v48) > asfloat(v52)); // dda4
                    v48 = v39; // ddac
                    v55 = m14 ? 0x3f35eb41u : 0x0u; // ddb0
                    v48 = asuint(mad(-0.90773046f, asfloat(v37), asfloat(v48))); // ddbc
                    m10 = (asfloat(v50) > asfloat(v53)); // ddc8
                    v50 = asuint((asfloat(v54) + asfloat(v42))); // ddd0
                    v42 = asuint((asfloat(v42) * asfloat(v43))); // ddd4
                    v50 = asuint((asfloat(v50) + asfloat(v55))); // ddd8
                    v42 = asuint(mad(asfloat(v54), asfloat(v41), asfloat(v42))); // dddc
                    m16 = (asfloat(v51) > asfloat(v57)); // dde4
                    v51 = m10 ? 0x3f140000u : 0x0u; // ddec
                    v42 = asuint(mad(asfloat(v55), asfloat(v52), asfloat(v42))); // ddf8
                    m18 = (asfloat(v38) > asfloat(v58)); // de00
                    v38 = m16 ? 0x3edc2314u : 0x0u; // de08
                    v43 = asuint((asfloat(v50) + asfloat(v51))); // de14
                    m20 = (asfloat(v48) > asfloat(v40)); // de1c
                    v42 = asuint(mad(asfloat(v51), asfloat(v53), asfloat(v42))); // de24
                    v37 = m18 ? 0x3e8905ceu : 0x0u; // de28
                    v41 = asuint((asfloat(v43) + asfloat(v38))); // de34
                    v43 = m20 ? 0x3dbcf7d0u : 0x0u; // de38
                    m22 = (asfloat(v56) > asfloat(v35)); // de48
                    v42 = asuint(mad(asfloat(v38), asfloat(v57), asfloat(v42))); // de50
                    v41 = asuint((asfloat(v41) + asfloat(v37))); // de54
                    v48 = m22 ? 0xbdc2f830u : 0x0u; // de58
                    v42 = asuint(mad(asfloat(v37), asfloat(v58), asfloat(v42))); // de64
                    v41 = asuint((asfloat(v41) + asfloat(v43))); // de68
                    v42 = asuint(mad(asfloat(v43), asfloat(v40), asfloat(v42))); // de6c
                    v38 = asuint((asfloat(v41) + asfloat(v48))); // de70
                    v42 = asuint(mad(asfloat(v48), asfloat(v35), asfloat(v42))); // de74
                    v35 = asuint((1.0f / asfloat(v45))); // de78
                    v37 = asuint(max(0.00001f, asfloat(v38))); // de7c
                    m24 = lg(0.0f, asfloat(v38)); // de84
                    v37 = asuint((1.0f / asfloat(v37))); // de8c
                    v39 = asuint(mad((-asfloat(v42)), asfloat(v37), asfloat(v39))); // de90
                    v37 = asuint((asfloat(v39) * asfloat(v46))); // de98
                    v37 = m24 ? v37 : 0x0u; // de9c
                    v35 = asuint(saturate(mul_leg(asfloat(v37), asfloat(v35)))); // dea4
                    v35 = asuint(max(0.03125f, asfloat(v35))); // deac
                    v37 = asuint((asfloat(v35) * asfloat(v35))); // deb4
                    v35 = asuint(saturate((3.0f * asfloat(v35)))); // deb8
                    v38 = asuint(min(0.0065917973f, asfloat(v37))); // dec4
                    v39 = asuint(min(0.030517584f, asfloat(v37))); // decc
                    v40 = asuint(min(0.08374024f, asfloat(v37))); // ded4
                    v41 = asuint(min(0.17797852f, asfloat(v37))); // dedc
                    v35 = asuint((asfloat(v35) * asfloat(v44))); // dee4
                    v38 = asuint(saturate((-0.0009765625f + asfloat(v38)))); // dee8
                    v39 = asuint(saturate((-0.0065917973f + asfloat(v39)))); // def4
                    v40 = asuint(saturate((-0.030517584f + asfloat(v40)))); // df00
                    v41 = asuint(saturate((-0.08374024f + asfloat(v41)))); // df0c
                    v38 = m12 ? 0x0u : v38; // df18
                    v39 = vcc ? 0x0u : v39; // df20
                    v40 = m14 ? 0x0u : v40; // df28
                    v41 = m10 ? 0x0u : v41; // df30
                    v36 = asuint((asfloat(v38) + asfloat(v36))); // df38
                    v38 = asuint(min(0.32495117f, asfloat(v37))); // df3c
                    v36 = asuint((asfloat(v36) + asfloat(v39))); // df44
                    v39 = asuint(min(0.53637695f, asfloat(v37))); // df48
                    v38 = asuint(saturate((-0.17797852f + asfloat(v38)))); // df50
                    v36 = asuint((asfloat(v36) + asfloat(v40))); // df5c
                    v40 = asuint(min(0.8239746f, asfloat(v37))); // df60
                    v39 = asuint(saturate((-0.32495117f + asfloat(v39)))); // df68
                    v38 = m16 ? 0x0u : v38; // df74
                    v36 = asuint((asfloat(v36) + asfloat(v41))); // df7c
                    v40 = asuint(saturate((-0.53637695f + asfloat(v40)))); // df80
                    v41 = asuint(min(1.1994629f, asfloat(v37))); // df8c
                    v39 = m18 ? 0x0u : v39; // df94
                    v37 = asuint((1.0f / asfloat(v37))); // df9c
                    v36 = asuint((asfloat(v36) + asfloat(v38))); // dfa0
                    v40 = m20 ? 0x0u : v40; // dfa4
                    v38 = asuint(saturate((-0.8239746f + asfloat(v41)))); // dfac
                    v36 = asuint((asfloat(v36) + asfloat(v39))); // dfb8
                    v38 = m22 ? 0x0u : v38; // dfbc
                    v36 = asuint((asfloat(v36) + asfloat(v40))); // dfc4
                    v36 = asuint((asfloat(v36) + asfloat(v38))); // dfc8
                    v36 = asuint(mul_leg(asfloat(v36), asfloat(v37))); // dfcc
                    v37 = asuint((asfloat(v36) * asfloat(v47))); // dfd0
                    v36 = m8 ? v37 : v36; // dfd4
                    v43 = asuint((asfloat(v36) * asfloat(v36))); // dfdc
                    v36 = asuint(mad(asfloat(v36), -2.0f, 3.0f)); // dfe0
                    v36 = asuint(mad(asfloat(v43), asfloat(v36), (-asfloat(v43)))); // dfec
                    v43 = asuint(mad(asfloat(v35), asfloat(v36), asfloat(v43))); // dff4
                }
                v47 = v43; // dffc
            }
        }
        v35 = 0x3f800000u; // e004
        v36 = 0x0u; // e008
        vcc = m72; // e00c
        if (vcc)
        {
            v12 = asuint(min(min(asfloat(v12), asfloat(v13)), asfloat(v14))); // e014
            v13 = uint(int(asfloat(s71))); // e01c
            v12 = asuint(min(1.0f, asfloat(v12))); // e020
            s8 = v13; // e024
            v13 = asuint(min(asfloat(v12), asfloat(v34))); // e028
            scc = s8 == 0x3u; // e02c
            m8 = scc; // e030
            v12 = m8 ? v12 : v13; // e034
            s8 = 0x41855556u; // e03c
            v13 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -7.0f))); // e044
            v35 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -6.0f))); // e050
            v36 = asuint((asfloat(v13) * asfloat(v13))); // e05c
        }
        v12 = asuint(saturate((asfloat(v36) + asfloat(v49)))); // e060
        v13 = asuint(saturate((asfloat(v36) + 1.0f))); // e068
        v14 = asuint(saturate((asfloat(v36) + asfloat(v47)))); // e070
        v39 = asuint((asfloat(v13) * asfloat(v12))); // e078
        v52 = asuint((asfloat(v14) * asfloat(v13))); // e07c
    }
    if (g16t)
    {
        cnd = m2; // e080
        m2 = true; // e080
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // e094
            v13 = asuint((asfloat(s9) * asfloat(v25))); // e0a0
            v13 = asuint(mad(asfloat(s8), asfloat(v26), asfloat(v13))); // e0a4
            v13 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v13))); // e0a8
            v12 = asuint(saturate((5.0f * asfloat(v13)))); // e0ac
            v13 = asuint(mad(-2.0f, asfloat(v12), 3.0f)); // e0b8
            v12 = asuint((asfloat(v12) * asfloat(v12))); // e0c0
            v14 = asuint(saturate(mad((-asfloat(v12)), asfloat(v13), 1.0f))); // e0c4
            v39 = asuint((asfloat(v14) * asfloat(v39))); // e0cc
            v52 = asuint((asfloat(v14) * asfloat(v52))); // e0d0
        }
        vcc = (0.0001f < asfloat(v39)); // e0d8
        m2 = (0.0001f < asfloat(v52)); // e0e0
        v12 = asuint((asfloat(v39) * asfloat(v22))); // e0ec
        v13 = asuint((asfloat(v52) * asfloat(v22))); // e0f0
        vcc = (vcc || m2); // e0f4
        v13 = vcc ? v13 : v52; // e0f8
        v22 = vcc ? v12 : v39; // e0fc
        m2 = (0.0001f < asfloat(v13)); // e100
        vcc = (0.0001f < asfloat(v22)); // e10c
        m2 = (vcc || m2); // e114
        m28 = true; // e118
        g18t = m2;
    }
    if (g18t)
    {
        v12 = asuint((1.0f - asfloat(v35))); // e120
        vcc = !m56; // e124
        if (vcc)
        {
            v14 = m68 ? 0x0u : v12; // e12c
            scc = s77 == 0x0u; // e134
            if (!scc)
            {
                v30 = utex(e_0_6e0).Load(int3(int2(v30, v5), 0)).x; // e4c4
                v30 = asuint(float(v30 & 0xffu)); // e4d4
                v30 = asuint((0.003921569f * asfloat(v30))); // e4d8
                v14 = asuint(saturate(mad(asfloat(v30), asfloat(v30), asfloat(v14)))); // e4e0
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // e148
                v34 = s2 + v30; // e154
                v35 = s3 + v5; // e158
                m2 = true; // e15c
                v34 = asuint(float(v34)); // e160
                v35 = asuint(float(v35)); // e164
                v34 = asuint((0.33333334f * asfloat(v34))); // e168
                v35 = asuint((0.33333334f * asfloat(v35))); // e170
                v36 = asuint(fract(asfloat(v34))); // e178
                vcc = (asfloat(v34) >= (-asfloat(v34))); // e17c
                v34 = vcc ? v36 : asuint((-asfloat(v36))); // e184
                v36 = asuint(fract(asfloat(v35))); // e18c
                vcc = (asfloat(v35) >= (-asfloat(v35))); // e190
                v34 = asuint((3.0f * asfloat(v34))); // e198
                v35 = vcc ? v36 : asuint((-asfloat(v36))); // e1a0
                v34 = asuint(mad(9.0f, asfloat(v35), asfloat(v34))); // e1a8
                v34 = uint(int(asfloat(v34))); // e1b0
                v34 = s88 + v34; // e1b4
                v35 = mul_hi(0x38e38e39u, v34); // e1b8
                v35 = v35 >> (0x1u & 31u); // e1c4
                v35 = (v35 << (0x3u & 31u)) + v35; // e1c8
                v35 = v34 - v35; // e1d0
                v34 = 0x3f666666u; // e1d4
                if (0x0u != v35)
                {
                    v34 = (v35 << (0x2u & 31u)) + 0x1cu; // e1e0
                    v34 = 0x1cu & v34; // e1e8
                    v34 = (0x18476352u >> (v34 & 31u)) & 0xfu; // e1ec
                    v34 = asuint(float(v34 & 0xffu)); // e1f8
                    v34 = asuint((0.1f * asfloat(v34))); // e1fc
                }
                v35 = asuint((0.5f * asfloat(v34))); // e208
                v36 = asuint(float(v30)); // e20c
                v43 = v5 >> (0x1u & 31u); // e220
                v35 = asuint(trunc(asfloat(v35))); // e224
                v38 = v36; // e228
                v41 = v36; // e22c
                v30 = v30 >> (0x1u & 31u); // e230
                v34 = asuint(mad(asfloat(v34), 0.5f, (-asfloat(v35)))); // e234
                v35 = asuint(float(v5)); // e23c
                v37 = asuint(cos_turns(asfloat(v34))); // e240
                v40 = v35; // e244
                v39 = v35; // e248
                v34 = asuint(sin_turns(asfloat(v34))); // e24c
                v40 = asuint(mad(1.05f, asfloat(v37), asfloat(v40))); // e250
                v38 = asuint(mad(-1.05f, asfloat(v37), asfloat(v38))); // e258
                v36 = asuint(mad(1.05f, asfloat(v37), asfloat(v36))); // e260
                v39 = asuint(mad(1.05f, asfloat(v34), asfloat(v39))); // e268
                v41 = asuint(mad(1.05f, asfloat(v34), asfloat(v41))); // e270
                v35 = asuint(mad(-1.05f, asfloat(v34), asfloat(v35))); // e278
                v34 = uint(asfloat(v38)); // e280
                v38 = uint(asfloat(v40)); // e284
                v37 = uint(asfloat(v39)); // e288
                v39 = uint(asfloat(v41)); // e28c
                v36 = uint(asfloat(v36)); // e290
                v35 = uint(asfloat(v35)); // e294
                v38 = v38 >> (0x1u & 31u); // e298
                v37 = v37 >> (0x1u & 31u); // e29c
                v39 = v39 >> (0x1u & 31u); // e2a0
                v34 = v34 >> (0x1u & 31u); // e2a4
                v35 = v35 >> (0x1u & 31u); // e2a8
                v36 = v36 >> (0x1u & 31u); // e2ac
                v40 = asuint(tex(e_0_6a0).Load(int3(int2(v34, v37), 0)).x); // e2b4
                v41 = asuint(tex(e_0_6a0).Load(int3(int2(v39, v38), 0)).x); // e2c0
                v42 = asuint(tex(e_0_6a0).Load(int3(int2(v36, v35), 0)).x); // e2cc
                v38 = utex(e_0_6e0).Load(int3(int2(v39, v38), 0)).x; // e2d8
                v39 = asuint(tex(e_0_6a0).Load(int3(int2(v34, v35), 0)).x); // e2e4
                v37 = utex(e_0_6e0).Load(int3(int2(v34, v37), 0)).x; // e2f0
                v36 = utex(e_0_6e0).Load(int3(int2(v36, v35), 0)).x; // e2fc
                v34 = utex(e_0_6e0).Load(int3(int2(v34, v35), 0)).x; // e308
                v30 = utex(e_0_6e0).Load(int3(int2(v30, v43), 0)).x; // e314
                v40 = asuint((1.0f / abs(asfloat(v40)))); // e324
                v35 = asuint((1.0f / abs(asfloat(v41)))); // e330
                v43 = (v37 >> 13u) & 0x1u; // e33c
                v44 = (v36 >> 13u) & 0x1u; // e348
                v36 = asuint(float(v36 & 0xffu)); // e350
                v45 = (v34 >> 13u) & 0x1u; // e358
                v41 = asuint((1.0f / abs(asfloat(v42)))); // e360
                v40 = asuint(mad((-abs(asfloat(v33))), asfloat(v40), 1.0f)); // e368
                v42 = asuint(float(v38 & 0xffu)); // e370
                v38 = (v38 >> 13u) & 0x1u; // e374
                v43 = asuint(float(v43 & 0xffu)); // e37c
                v35 = asuint(mad((-abs(asfloat(v33))), asfloat(v35), 1.0f)); // e380
                v39 = asuint((1.0f / abs(asfloat(v39)))); // e388
                m8 = (0.075f > abs(asfloat(v40))); // e390
                v38 = asuint(float(v38 & 0xffu)); // e39c
                v40 = asuint(mad((-abs(asfloat(v33))), asfloat(v41), 1.0f)); // e3a0
                m2 = (0.075f > abs(asfloat(v35))); // e3a8
                v35 = asuint(float(v37 & 0xffu)); // e3b4
                v37 = asuint((0.003921569f * asfloat(v42))); // e3b8
                v41 = m8 ? 0x3f800000u : 0x0u; // e3c0
                v38 = asuint((asfloat(v43) + asfloat(v38))); // e3c8
                v42 = m2 ? 0x3f800000u : 0x0u; // e3cc
                m2 = (0.075f > abs(asfloat(v40))); // e3d4
                v33 = asuint(mad((-abs(asfloat(v33))), asfloat(v39), 1.0f)); // e3e0
                v35 = asuint((0.003921569f * asfloat(v35))); // e3e8
                v37 = asuint((asfloat(v37) * asfloat(v37))); // e3f0
                v39 = asuint((asfloat(v41) + asfloat(v42))); // e3f4
                v40 = m2 ? 0x3f800000u : 0x0u; // e3f8
                m2 = (0.075f > abs(asfloat(v33))); // e400
                v43 = asuint(float(v44 & 0xffu)); // e40c
                v33 = asuint(float(v34 & 0xffu)); // e410
                v34 = asuint((0.003921569f * asfloat(v36))); // e414
                v36 = asuint((asfloat(v37) * asfloat(v42))); // e41c
                v35 = asuint((asfloat(v35) * asfloat(v35))); // e420
                v37 = m2 ? 0x3f800000u : 0x0u; // e424
                v39 = asuint((asfloat(v39) + asfloat(v40))); // e42c
                v42 = v30 >> (0xdu & 31u); // e434
                v44 = asuint(float(v45 & 0xffu)); // e438
                v38 = asuint((asfloat(v38) + asfloat(v43))); // e43c
                v30 = asuint(float(v30 & 0xffu)); // e440
                v33 = asuint((0.003921569f * asfloat(v33))); // e444
                v36 = asuint(mad(asfloat(v35), asfloat(v41), asfloat(v36))); // e44c
                v35 = asuint((asfloat(v39) + asfloat(v37))); // e450
                v34 = asuint((asfloat(v34) * asfloat(v34))); // e454
                v39 = 0x1u & v42; // e458
                v38 = asuint((asfloat(v38) + asfloat(v44))); // e45c
                v30 = asuint((0.003921569f * asfloat(v30))); // e460
                v33 = asuint((asfloat(v33) * asfloat(v33))); // e468
                v36 = asuint(mad(asfloat(v34), asfloat(v40), asfloat(v36))); // e46c
                v41 = asuint((1.0f / asfloat(v35))); // e470
                vcc = (0x1u == v39); // e474
                m2 = (0.0f < asfloat(v38)); // e478
                v30 = asuint((asfloat(v30) * asfloat(v30))); // e480
                v36 = asuint(mad(asfloat(v33), asfloat(v37), asfloat(v36))); // e484
                vcc = (vcc || m2); // e488
                m2 = (0.0f == asfloat(v35)); // e48c
                v30 = vcc ? 0x0u : v30; // e494
                v33 = asuint(mul_leg(asfloat(v36), asfloat(v41))); // e49c
                v30 = m2 ? v30 : v33; // e4a0
                v14 = asuint(saturate((asfloat(v30) + asfloat(v14)))); // e4a8
                v14 = vcc ? v30 : v14; // e4b0
            }
            v22 = asuint((asfloat(v14) * asfloat(v22))); // e4e8
            v13 = asuint((asfloat(v14) * asfloat(v13))); // e4ec
        }
        vcc = (0.0001f < asfloat(v22)); // e4f0
        m2 = (0.0001f < asfloat(v13)); // e4f8
        m2 = (vcc || m2); // e504
        m30 = true; // e508
        g19t = m2;
    }
    if (g19t)
    {
        v14 = v27 >> (0x3u & 31u); // e520
        v30 = 0x3u & v27; // e524
        v13 = asuint(saturate(mad(asfloat(v12), -2.0f, 1.0f))); // e528
        v12 = asuint((asfloat(v26) * asfloat(v16))); // e530
        v14 = 0x1u & v14; // e534
        vcc = (0x1u == v30); // e538
        m2 = (0.0f == asfloat(v13)); // e53c
        v30 = asuint((asfloat(v24) * asfloat(v16))); // e544
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e54c
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // e554
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // e55c
        m8 = (0x1u == v14); // e568
        v14 = asuint((asfloat(v25) * asfloat(v16))); // e570
        m10 = (vcc || m8); // e574
        vcc = (m10 && m2); // e578
        v17 = asuint(mad(asfloat(s19), asfloat(v12), asfloat(v17))); // e580
        v18 = asuint(mad(asfloat(s19), asfloat(v14), asfloat(v18))); // e584
        v19 = asuint(mad(asfloat(s19), asfloat(v30), asfloat(v19))); // e588
        scc = s20 != 0x0u; // e58c
        m32 = scc; // e590
        m10 = true; // e594
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // e5a8
            v12 = s15; // e5b4
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // e5cc
            v12 = asuint(mad(asfloat(s15), asfloat(v13), asfloat(s17))); // e5d8
        }
        v33 = s16; // e5e4
        v14 = s18; // e5e8
        m10 = true; // e5ec
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // e600
            v14 = s15; // e60c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // e624
            v14 = asuint(mad(asfloat(s15), asfloat(v13), asfloat(v14))); // e630
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e644
        m10 = true; // e64c
        if (vcc)
        {
            v30 = s18; // e658
        }
        else
        {
            v30 = asuint(mad(asfloat(s17), asfloat(v13), asfloat(s16))); // e668
        }
        m10 = true; // e674
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // e68c
            v34 = s15; // e698
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // e6b4
            v34 = asuint(mad(asfloat(s15), asfloat(v13), asfloat(v33))); // e6c0
        }
        m10 = !m2; // e6cc
        cnd = m10; // e6d0
        m10 = true; // e6d0
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e6e4
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // e6ec
            v33 = asuint((asfloat(s17) - asfloat(s16))); // e6f8
            v35 = asuint((asfloat(v16) - asfloat(s16))); // e700
            v36 = asuint((asfloat(s18) - asfloat(v30))); // e704
            v37 = asuint((asfloat(s19) - asfloat(v34))); // e708
            v38 = asuint((asfloat(s15) - asfloat(v14))); // e70c
            v33 = asuint((1.0f / asfloat(v33))); // e710
            v33 = asuint(saturate(mul_leg(asfloat(v35), asfloat(v33)))); // e714
            v35 = asuint(mad(-2.0f, asfloat(v33), 3.0f)); // e71c
            v33 = asuint((asfloat(v33) * asfloat(v33))); // e724
            v33 = asuint((asfloat(v33) * asfloat(v35))); // e728
            v30 = asuint(mad(asfloat(v33), asfloat(v36), asfloat(v30))); // e72c
            v34 = asuint(mad(asfloat(v37), asfloat(v33), asfloat(v34))); // e730
            v14 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v14))); // e734
        }
        v33 = 0x3f666666u; // e73c
        m8 = !m8; // e744
        m16 = true; // e74c
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // e760
            v33 = s8; // e76c
        }
        v27 = v27 >> (0x6u & 31u); // e774
        v27 = 0x1u & v27; // e778
        m8 = (0x1u == v27); // e77c
        m8 = (m8 || vcc); // e784
        m16 = true; // e788
        if (m8)
        {
            v27 = asuint((asfloat(v21) * asfloat(v25))); // e790
            s8 = 0x3ba3d70au; // e794
            v35 = asuint(mad(0.005f, asfloat(v32), asfloat(s8))); // e79c
            v27 = asuint(mad(asfloat(v15), asfloat(v26), asfloat(v27))); // e7a8
            v27 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v27))); // e7ac
            v27 = asuint((asfloat(v27) * asfloat(v27))); // e7b0
            v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // e7b4
            v27 = asuint((asfloat(v27) * asfloat(v35))); // e7bc
            v17 = asuint(mad(asfloat(v27), asfloat(v15), asfloat(v17))); // e7c0
            v18 = asuint(mad(asfloat(v27), asfloat(v21), asfloat(v18))); // e7c4
            v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // e7c8
        }
        else
        {
            v27 = 0xc20u & v28; // e7d4
            m10 = (0x5u != v31); // e7dc
            m8 = (0x0u == v27); // e7e4
            m0 = (m0 && m8); // e7ec
            m0 = (m0 && m10); // e7f0
            cnd = m0; // e7f4
            m0 = true; // e7f4
            if (cnd)
            {
                v27 = asuint((asfloat(v21) * asfloat(v25))); // e7f8
                s8 = 0x3ba3d70au; // e7fc
                v28 = asuint(mad(0.005f, asfloat(v32), asfloat(s8))); // e804
                v27 = asuint(mad(asfloat(v15), asfloat(v26), asfloat(v27))); // e810
                v27 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v27))); // e814
                v27 = asuint((asfloat(v27) * asfloat(v27))); // e818
                v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // e81c
                v27 = asuint((asfloat(v27) * asfloat(v28))); // e824
                v17 = asuint(mad(asfloat(v27), asfloat(v15), asfloat(v17))); // e828
                v18 = asuint(mad(asfloat(v27), asfloat(v21), asfloat(v18))); // e82c
                v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // e830
            }
            else
            {
                s8 = 0x3ba3d70au; // e7fc
            }
        }
        v15 = 0x3ecccccdu; // e840
        v15 = vcc ? v15 : 0x40200000u; // e848
        v15 = asuint(max(asfloat(v16), asfloat(v15))); // e850
        v21 = asuint((asfloat(v15) * asfloat(v34))); // e854
        v15 = asuint(sqrt(asfloat(v14))); // e858
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // e860
        cnd = m2; // e868
        m2 = true; // e868
        if (cnd)
        {
            v13 = 0x3e4ccccdu; // e870
            v27 = s8; // e87c
            v14 = vcc ? v13 : 0x41000000u; // e880
            v13 = asuint(min(asfloat(v14), asfloat(v21))); // e888
        }
        else
        {
            v14 = asuint(mad(0.65f, asfloat(v13), 1.0f)); // e894
            s0 = s8 & 0xffffffefu; // e8a4
            scc = s0 != 0u; // e8a4
            v27 = s0; // e8ac
            m0 = (asfloat(v13) > asfloat(v32)); // e8b0
            v14 = asuint(mad(asfloat(v21), asfloat(v14), -8.0f)); // e8b8
            v27 = m0 ? v27 : s8; // e8c0
            v13 = asuint(mad(asfloat(v14), asfloat(v13), 8.0f)); // e8c8
        }
        v14 = asuint((asfloat(s13) * asfloat(v25))); // e8d4
        v21 = asuint((asfloat(s12) * asfloat(v13))); // e8d8
        v25 = asuint((asfloat(s14) * asfloat(v13))); // e8dc
        m8 = !vcc; // e8e4
        v14 = asuint(mad(asfloat(s12), asfloat(v26), asfloat(v14))); // e8e8
        v26 = 0xfffffffdu + v31; // e8ec
        v14 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v14))); // e8f0
        m0 = (0x1u < v26); // e8f4
        v24 = asuint((asfloat(s13) * asfloat(v13))); // e8fc
        m2 = (asfloat(0x80000000u) > asfloat(v14)); // e900
        v14 = 0x3c4ccccdu; // e90c
        m0 = (m0 && m8); // e914
        v13 = m2 ? 0x3f800000u : 0x0u; // e918
        m8 = true; // e920
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // e934
            v14 = s0; // e940
        }
        v21 = asuint((asfloat(v17) - asfloat(v21))); // e960
        v24 = asuint((asfloat(v18) - asfloat(v24))); // e964
        v37 = m32 ? 0x40000000u : 0x3f800000u; // e968
        v25 = asuint((asfloat(v19) - asfloat(v25))); // e970
        v28 = 0x40c00000u; // e974
        v31 = v27 >> (0x2u & 31u); // e97c
        v38 = v27 >> (0x9u & 31u); // e980
        v26 = 0x3f933333u; // e984
        v29 = v4; // e98c
        v28 = vcc ? v28 : 0x42000000u; // e990
        v38 = 0x1u & v38; // e998
        v28 = asuint((1.0f / asfloat(v28))); // e99c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // e9a4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // e9a4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e9a4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // e9a4
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s36 = t.x; s37 = t.y; } // e9ac
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // e9b4
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s34 = t.x; s35 = t.y; } // e9bc
        v34 = asuint((asfloat(s11) * asfloat(v21))); // e9c8
        v35 = asuint((asfloat(s9) * asfloat(v21))); // e9cc
        v36 = asuint((asfloat(s8) * asfloat(v21))); // e9d0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s8 = t.x; s9 = t.y; } // e9d4
        v40 = asuint((asfloat(s37) * asfloat(v17))); // e9dc
        v34 = asuint(mad(asfloat(s15), asfloat(v24), asfloat(v34))); // e9e0
        v35 = asuint(mad(asfloat(s13), asfloat(v24), asfloat(v35))); // e9e4
        v36 = asuint(mad(asfloat(s12), asfloat(v24), asfloat(v36))); // e9e8
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s0 = t.x; s1 = t.y; } // e9ec
        v21 = asuint((asfloat(s10) * asfloat(v21))); // e9f4
        v34 = asuint(mad(asfloat(s19), asfloat(v25), asfloat(v34))); // e9f8
        v35 = asuint(mad(asfloat(s17), asfloat(v25), asfloat(v35))); // e9fc
        v36 = asuint(mad(asfloat(s16), asfloat(v25), asfloat(v36))); // ea00
        v40 = asuint(mad(asfloat(s33), asfloat(v18), asfloat(v40))); // ea04
        v17 = asuint((asfloat(s36) * asfloat(v17))); // ea08
        v34 = asuint((asfloat(s23) + asfloat(v34))); // ea0c
        v35 = asuint(((-asfloat(s21)) - asfloat(v35))); // ea10
        v36 = asuint((asfloat(s20) + asfloat(v36))); // ea18
        v21 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v21))); // ea1c
        v40 = asuint(mad(asfloat(s35), asfloat(v19), asfloat(v40))); // ea20
        v39 = asuint((1.0f / asfloat(v34))); // ea24
        v41 = asuint(((asfloat(v35) + asfloat(v34)) * 0.5f)); // ea28
        v42 = asuint(((asfloat(v36) + asfloat(v34)) * 0.5f)); // ea30
        v17 = asuint(mad(asfloat(s32), asfloat(v18), asfloat(v17))); // ea38
        v21 = asuint(mad(asfloat(s18), asfloat(v25), asfloat(v21))); // ea3c
        v24 = asuint((asfloat(s9) + asfloat(v40))); // ea44
        v17 = asuint(mad(asfloat(s34), asfloat(v19), asfloat(v17))); // ea48
        v21 = asuint((asfloat(s22) + asfloat(v21))); // ea4c
        v34 = asuint(mad(asfloat(v41), asfloat(v39), (-asfloat(v4)))); // ea50
        v18 = asuint(mad(asfloat(v42), asfloat(v39), (-asfloat(v23)))); // ea58
        v25 = asuint((1.0f / asfloat(v24))); // ea60
        v40 = asuint((asfloat(s8) + asfloat(v17))); // ea64
        v36 = asuint(mul_leg(asfloat(v21), asfloat(v39))); // ea68
        v34 = asuint(mul_leg(asfloat(v34), asfloat(v28))); // ea6c
        v35 = asuint(mul_leg(asfloat(v18), asfloat(v28))); // ea70
        v24 = 0x1u & v31; // ea74
        v17 = vcc ? v26 : 0x3fa00000u; // ea78
        v21 = 0xffffffffu; // ea80
        v18 = asuint((asfloat(s1) * asfloat(v34))); // ea84
        v31 = asuint((asfloat(s0) * asfloat(v35))); // ea88
        m0 = (0x1u == v24); // ea90
        v24 = asuint(mad(asfloat(v25), (-asfloat(v40)), asfloat(v36))); // ea98
        v26 = asuint(mul_leg(asfloat(v41), asfloat(v39))); // eaa0
        v18 = asuint((asfloat(v18) * asfloat(v18))); // eaa4
        v19 = m0 ? v30 : v12; // eaa8
        v30 = asuint(mul_leg(asfloat(v24), asfloat(v28))); // eab0
        v24 = m0 ? v33 : v15; // eab4
        v18 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v18))); // eabc
        v31 = asuint(mul_leg(asfloat(v40), asfloat(v25))); // eac0
        v33 = asuint((asfloat(v35) * asfloat(v37))); // eac4
        v40 = asuint((asfloat(v34) * asfloat(v37))); // eac8
        v37 = asuint((asfloat(v30) * asfloat(v37))); // eacc
        v18 = asuint(rsqrt(asfloat(v18))); // ead0
        v25 = asuint(mul_leg(asfloat(v42), asfloat(v39))); // ead4
        m0 = true; // ead8
        v23 = asuint(mad(asfloat(v33), asfloat(v18), asfloat(v23))); // eadc
        v29 = asuint(mad(asfloat(v40), asfloat(v18), asfloat(v29))); // eae0
        v31 = asuint(mad(asfloat(v37), asfloat(v18), asfloat(v31))); // eae4
        v18 = 0x3f800000u; // eae8
        if (0x1u == v38)
        {
            v18 = asuint((asfloat(v36) - asfloat(v31))); // eaf0
            v21 = asuint((asfloat(v31) - asfloat(v18))); // eaf4
            v18 = asuint(max(abs(asfloat(v18)), asfloat(v21))); // eaf8
            v21 = 0x0u; // eb00
        }
        v36 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v23))); // eb10
        v37 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v29))); // eb18
        v38 = 0x20u & v27; // eb20
        v33 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v31))); // eb24
        m24 = true; // eb2c
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // eb34
        s1 = 0xc00000u; // eb3c
        s2 = 0x14000000u; // eb44
        s3 = 0x0u; // eb48
        s32 = s0 << 0x5u; // eb50
        s0 = 0x1b6u; // eb54
        h8 = s32; // eb58
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v36), asfloat(v37)), 0.0f).x); // eb64
        vcc = (0.0f > asfloat(v36)); // eb74
        v36 = 0x7fffffffu & v36; // eb78
        v37 = vcc ? v15 : v24; // eb80
        g20t = (0x0u == v38);
        g20f = !((0x0u == v38));
    }
    if (g20t)
    {
        m26 = true; // eb8c
        if (0xffffffffu == v21)
        {
            v26 = vcc ? v19 : v12; // eba0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // eba8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // eba8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // eba8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // eba8
            m2 = true; // ebb0
            v25 = asuint((asfloat(s23) + 1.0f)); // ebb8
            v38 = asuint((asfloat(v25) - asfloat(v36))); // ebc0
            v39 = asuint((asfloat(v25) - asfloat(v33))); // ebc4
            v25 = 0x3f800000u; // ebc8
            v26 = asuint((asfloat(v26) * asfloat(v38))); // ebcc
            if (asfloat(v39) < asfloat(v26))
            {
                m0 = (asfloat(v36) < asfloat(v33)); // ebd4
                v25 = m0 ? 0x0u : 0xbf800000u; // ebdc
                v25 = asuint(mad(asfloat(v25), asfloat(v37), 1.0f)); // ebe4
            }
            else
            {
                m0 = false; // ebd4
            }
            m0 = false; // ec04
        }
        else
        {
            v33 = asuint(mad(asfloat(v18), asfloat(v28), asfloat(v33))); // ebf4
            v25 = asuint(mul_leg(asfloat(v18), asfloat(v28))); // ebf8
            v26 = asuint((asfloat(v33) - asfloat(v36))); // ebfc
            v33 = asuint((1.0f - asfloat(v37))); // ec00
            m0 = (abs(asfloat(v26)) < asfloat(v25)); // ec04
            v25 = m0 ? v33 : 0x3f800000u; // ec0c
        }
        h8 = s32; // ec18
        v29 = asuint((asfloat(v29) + asfloat(v34))); // ec20
        v26 = asuint((asfloat(v23) + asfloat(v35))); // ec24
        v33 = asuint((asfloat(v35) * asfloat(v17))); // ec28
        v34 = asuint((asfloat(v34) * asfloat(v17))); // ec2c
        s0 = 0x1b6u; // ec30
        s1 = 0xc00000u; // ec34
        s2 = 0x14000000u; // ec3c
        v23 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v26))); // ec40
        v35 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v29))); // ec48
        s3 = 0x0u; // ec50
        v31 = asuint((asfloat(v31) + asfloat(v30))); // ec54
        v36 = asuint((asfloat(v30) * asfloat(v17))); // ec58
        v30 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v31))); // ec5c
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v35)), 0.0f).x); // ec68
        v23 = asuint(mul_leg(asfloat(v28), asfloat(v17))); // ec74
        m2 = true; // ec78
        m0 = (0.0f > asfloat(v35)); // ec80
        v35 = 0x7fffffffu & v35; // ec88
        v28 = m0 ? v15 : v24; // ec90
        if (0xffffffffu == v21)
        {
            v38 = m0 ? v19 : v12; // eca8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ecb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ecb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ecb4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ecb4
            m8 = true; // ecc0
            v37 = asuint((asfloat(s23) + 1.0f)); // ecc4
            v39 = asuint((asfloat(v37) - asfloat(v35))); // eccc
            v40 = asuint((asfloat(v37) - asfloat(v30))); // ecd0
            v37 = 0x3f800000u; // ecd4
            v38 = asuint((asfloat(v38) * asfloat(v39))); // ecd8
            if (asfloat(v40) < asfloat(v38))
            {
                m0 = (asfloat(v35) < asfloat(v30)); // ece0
                v30 = m0 ? 0x0u : 0xbf800000u; // ece8
                v37 = asuint(mad(asfloat(v30), asfloat(v28), 1.0f)); // ecf0
            }
            else
            {
                m0 = false; // ece0
            }
            m0 = false; // ed10
        }
        else
        {
            v30 = asuint(mad(asfloat(v18), asfloat(v23), asfloat(v30))); // ed00
            v37 = asuint((asfloat(v18) * asfloat(v23))); // ed04
            v28 = asuint((1.0f - asfloat(v28))); // ed08
            v30 = asuint((asfloat(v30) - asfloat(v35))); // ed0c
            m0 = (abs(asfloat(v30)) < asfloat(v37)); // ed10
            v37 = m0 ? v28 : 0x3f800000u; // ed18
        }
        h8 = s32; // ed24
        v28 = asuint((asfloat(v26) + asfloat(v33))); // ed2c
        v33 = asuint((asfloat(v33) * asfloat(v17))); // ed30
        v29 = asuint((asfloat(v29) + asfloat(v34))); // ed34
        v35 = asuint((asfloat(v34) * asfloat(v17))); // ed38
        s0 = 0x1b6u; // ed3c
        s1 = 0xc00000u; // ed40
        v26 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v28))); // ed48
        s2 = 0x14000000u; // ed50
        v30 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v29))); // ed54
        s3 = 0x0u; // ed5c
        v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v30)), 0.0f).x); // ed64
        v30 = asuint((asfloat(v31) + asfloat(v36))); // ed70
        v36 = asuint((asfloat(v36) * asfloat(v17))); // ed74
        v26 = asuint((asfloat(v37) * asfloat(v25))); // ed78
        v37 = asuint((asfloat(v23) * asfloat(v17))); // ed7c
        m2 = true; // ed80
        v25 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v30))); // ed84
        m0 = (0.0f > asfloat(v34)); // ed90
        v31 = 0x7fffffffu & v34; // ed98
        v23 = m0 ? v15 : v24; // eda0
        if (0xffffffffu == v21)
        {
            v38 = m0 ? v19 : v12; // edb8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // edc4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // edc4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // edc4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // edc4
            m8 = true; // edd0
            v34 = asuint((asfloat(s23) + 1.0f)); // edd4
            v39 = asuint((asfloat(v34) - asfloat(v31))); // eddc
            v34 = asuint((asfloat(v34) - asfloat(v25))); // ede0
            v38 = asuint((asfloat(v38) * asfloat(v39))); // ede4
            v39 = 0x3f800000u; // ede8
            if (asfloat(v34) < asfloat(v38))
            {
                m0 = (asfloat(v31) < asfloat(v25)); // edf0
                v25 = m0 ? 0x0u : 0xbf800000u; // edf8
                v39 = asuint(mad(asfloat(v25), asfloat(v23), 1.0f)); // ee00
            }
            else
            {
                m0 = false; // edf0
            }
            m0 = false; // ee20
        }
        else
        {
            v25 = asuint(mad(asfloat(v18), asfloat(v37), asfloat(v25))); // ee10
            v34 = asuint((asfloat(v18) * asfloat(v37))); // ee14
            v23 = asuint((1.0f - asfloat(v23))); // ee18
            v25 = asuint((asfloat(v25) - asfloat(v31))); // ee1c
            m0 = (abs(asfloat(v25)) < asfloat(v34)); // ee20
            v39 = m0 ? v23 : 0x3f800000u; // ee28
        }
        h8 = s32; // ee34
        v38 = asuint((asfloat(v29) + asfloat(v35))); // ee3c
        v31 = asuint((asfloat(v28) + asfloat(v33))); // ee40
        v34 = asuint((asfloat(v33) * asfloat(v17))); // ee44
        v33 = asuint((asfloat(v35) * asfloat(v17))); // ee48
        s0 = 0x1b6u; // ee4c
        s1 = 0xc00000u; // ee50
        s2 = 0x14000000u; // ee58
        v23 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v31))); // ee5c
        v25 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v38))); // ee64
        s3 = 0x0u; // ee6c
        v29 = asuint((asfloat(v36) * asfloat(v17))); // ee70
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // ee78
        v25 = asuint((asfloat(v30) + asfloat(v36))); // ee84
        v23 = asuint((asfloat(v26) * asfloat(v39))); // ee88
        v30 = asuint((asfloat(v37) * asfloat(v17))); // ee8c
        m2 = true; // ee90
        v28 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v25))); // ee94
        m0 = (0.0f > asfloat(v35)); // eea0
        v36 = 0x7fffffffu & v35; // eea8
        v26 = m0 ? v15 : v24; // eeb0
        if (0xffffffffu == v21)
        {
            v37 = m0 ? v19 : v12; // eec8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // eed4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // eed4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // eed4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // eed4
            m8 = true; // eee0
            v35 = asuint((asfloat(s23) + 1.0f)); // eee4
            v39 = asuint((asfloat(v35) - asfloat(v36))); // eeec
            v40 = asuint((asfloat(v35) - asfloat(v28))); // eef0
            v35 = 0x3f800000u; // eef4
            v37 = asuint((asfloat(v37) * asfloat(v39))); // eef8
            if (asfloat(v40) < asfloat(v37))
            {
                m0 = (asfloat(v36) < asfloat(v28)); // ef00
                v28 = m0 ? 0x0u : 0xbf800000u; // ef08
                v35 = asuint(mad(asfloat(v28), asfloat(v26), 1.0f)); // ef10
            }
            else
            {
                m0 = false; // ef00
            }
            m0 = false; // ef30
        }
        else
        {
            v28 = asuint(mad(asfloat(v18), asfloat(v30), asfloat(v28))); // ef20
            v35 = asuint((asfloat(v18) * asfloat(v30))); // ef24
            v26 = asuint((1.0f - asfloat(v26))); // ef28
            v28 = asuint((asfloat(v28) - asfloat(v36))); // ef2c
            m0 = (abs(asfloat(v28)) < asfloat(v35)); // ef30
            v35 = m0 ? v26 : 0x3f800000u; // ef38
        }
        h8 = s32; // ef44
        v28 = asuint((asfloat(v33) * asfloat(v17))); // ef4c
        v33 = asuint((asfloat(v38) + asfloat(v33))); // ef50
        v26 = asuint((asfloat(v34) * asfloat(v17))); // ef54
        v31 = asuint((asfloat(v31) + asfloat(v34))); // ef58
        s3 = 0x0u; // ef5c
        s2 = 0x14000000u; // ef60
        v36 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v33))); // ef64
        s1 = 0xc00000u; // ef6c
        v34 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v31))); // ef74
        s0 = 0x1b6u; // ef7c
        v27 = 0x10u & v27; // ef80
        v30 = asuint((asfloat(v30) * asfloat(v17))); // ef84
        m26 = true; // ef88
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v36)), 0.0f).x); // ef90
        m0 = (0x0u == v27); // ef9c
        v27 = asuint((asfloat(v29) * asfloat(v17))); // efa4
        v34 = asuint((asfloat(v25) + asfloat(v29))); // efa8
        v29 = asuint((asfloat(v23) * asfloat(v35))); // efac
        v25 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v34))); // efb0
        m2 = (0.0f > asfloat(v36)); // efbc
        v36 = 0x7fffffffu & v36; // efc4
        m8 = (m0 || m2); // efcc
        v37 = m8 ? 0x3f800000u : 0x0u; // efd0
        v37 = asuint((asfloat(v37) * asfloat(v24))); // efd8
        v23 = m2 ? v15 : v37; // efdc
        if (0xffffffffu == v21)
        {
            v37 = m2 ? v19 : v12; // eff4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f000
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f000
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f000
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f000
            m8 = true; // f00c
            v35 = asuint((asfloat(s23) + 1.0f)); // f010
            v38 = asuint((asfloat(v35) - asfloat(v36))); // f018
            v39 = asuint((asfloat(v35) - asfloat(v25))); // f01c
            v35 = 0x3f800000u; // f020
            v37 = asuint((asfloat(v37) * asfloat(v38))); // f024
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v36) < asfloat(v25)); // f02c
                v25 = m2 ? 0x0u : 0xbf800000u; // f034
                v35 = asuint(mad(asfloat(v23), asfloat(v25), 1.0f)); // f03c
            }
            else
            {
                m2 = false; // f02c
            }
            m2 = false; // f05c
        }
        else
        {
            v25 = asuint(mad(asfloat(v18), asfloat(v30), asfloat(v25))); // f04c
            v35 = asuint((asfloat(v18) * asfloat(v30))); // f050
            v23 = asuint((1.0f - asfloat(v23))); // f054
            v25 = asuint((asfloat(v25) - asfloat(v36))); // f058
            m2 = (abs(asfloat(v25)) < asfloat(v35)); // f05c
            v35 = m2 ? v23 : 0x3f800000u; // f064
        }
        h8 = s32; // f070
        v25 = asuint((asfloat(v28) * asfloat(v17))); // f078
        v33 = asuint((asfloat(v33) + asfloat(v28))); // f07c
        v23 = asuint((asfloat(v26) * asfloat(v17))); // f080
        v31 = asuint((asfloat(v31) + asfloat(v26))); // f084
        s19 = 0x0u; // f088
        s18 = 0x14000000u; // f08c
        v28 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v33))); // f090
        s17 = 0xc00000u; // f098
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v31))); // f0a0
        s16 = 0x1b6u; // f0a8
        v34 = asuint((asfloat(v34) + asfloat(v27))); // f0ac
        v30 = asuint((asfloat(v30) * asfloat(v17))); // f0b0
        m26 = true; // f0b4
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v28)), 0.0f).x); // f0bc
        v26 = asuint((asfloat(v27) * asfloat(v17))); // f0c8
        v27 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v34))); // f0cc
        m2 = (0.0f > asfloat(v36)); // f0d8
        v36 = 0x7fffffffu & v36; // f0e0
        m8 = (m0 || m2); // f0e8
        v28 = m8 ? 0x3f800000u : 0x0u; // f0ec
        v37 = asuint((asfloat(v28) * asfloat(v24))); // f0f4
        v28 = asuint((asfloat(v29) * asfloat(v35))); // f0f8
        v35 = m2 ? v15 : v37; // f0fc
        if (0xffffffffu == v21)
        {
            v37 = m2 ? v19 : v12; // f114
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f120
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f120
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f120
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f120
            m8 = true; // f12c
            v29 = asuint((asfloat(s23) + 1.0f)); // f130
            v38 = asuint((asfloat(v29) - asfloat(v36))); // f138
            v39 = asuint((asfloat(v29) - asfloat(v27))); // f13c
            v29 = 0x3f800000u; // f140
            v37 = asuint((asfloat(v37) * asfloat(v38))); // f144
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v36) < asfloat(v27)); // f14c
                v27 = m2 ? 0x0u : 0xbf800000u; // f154
                v29 = asuint(mad(asfloat(v35), asfloat(v27), 1.0f)); // f15c
            }
            else
            {
                m2 = false; // f14c
            }
            m2 = false; // f17c
        }
        else
        {
            v27 = asuint(mad(asfloat(v18), asfloat(v30), asfloat(v27))); // f16c
            v29 = asuint((asfloat(v18) * asfloat(v30))); // f170
            v35 = asuint((1.0f - asfloat(v35))); // f174
            v27 = asuint((asfloat(v27) - asfloat(v36))); // f178
            m2 = (abs(asfloat(v27)) < asfloat(v29)); // f17c
            v29 = m2 ? v35 : 0x3f800000u; // f184
        }
        h8 = s32; // f190
        v27 = asuint((asfloat(v25) * asfloat(v17))); // f198
        v33 = asuint((asfloat(v33) + asfloat(v25))); // f19c
        v25 = asuint((asfloat(v23) * asfloat(v17))); // f1a0
        v31 = asuint((asfloat(v31) + asfloat(v23))); // f1a4
        s19 = 0x0u; // f1a8
        s18 = 0x14000000u; // f1ac
        v35 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v33))); // f1b0
        s17 = 0xc00000u; // f1b8
        v23 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v31))); // f1c0
        s16 = 0x1b6u; // f1c8
        v34 = asuint((asfloat(v34) + asfloat(v26))); // f1cc
        v30 = asuint((asfloat(v30) * asfloat(v17))); // f1d0
        v29 = asuint((asfloat(v28) * asfloat(v29))); // f1d4
        m26 = true; // f1d8
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v35)), 0.0f).x); // f1e0
        v23 = asuint((asfloat(v26) * asfloat(v17))); // f1ec
        m2 = (0.0f > asfloat(v35)); // f1f4
        v28 = 0x7fffffffu & v35; // f1fc
        m8 = (m0 || m2); // f204
        v36 = m8 ? 0x3f800000u : 0x0u; // f208
        v26 = asuint((asfloat(v36) * asfloat(v24))); // f210
        v36 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v34))); // f214
        v26 = m2 ? v15 : v26; // f21c
        if (0xffffffffu == v21)
        {
            v37 = m2 ? v19 : v12; // f234
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f240
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f240
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f240
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f240
            m8 = true; // f24c
            v35 = asuint((asfloat(s23) + 1.0f)); // f250
            v38 = asuint((asfloat(v35) - asfloat(v28))); // f258
            v39 = asuint((asfloat(v35) - asfloat(v36))); // f25c
            v35 = 0x3f800000u; // f260
            v37 = asuint((asfloat(v37) * asfloat(v38))); // f264
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v28) < asfloat(v36)); // f26c
                v28 = m2 ? 0x0u : 0xbf800000u; // f274
                v35 = asuint(mad(asfloat(v26), asfloat(v28), 1.0f)); // f27c
            }
            else
            {
                m2 = false; // f26c
            }
            m2 = false; // f29c
        }
        else
        {
            v36 = asuint(mad(asfloat(v18), asfloat(v30), asfloat(v36))); // f28c
            v35 = asuint((asfloat(v18) * asfloat(v30))); // f290
            v26 = asuint((1.0f - asfloat(v26))); // f294
            v28 = asuint((asfloat(v36) - asfloat(v28))); // f298
            m2 = (abs(asfloat(v28)) < asfloat(v35)); // f29c
            v35 = m2 ? v26 : 0x3f800000u; // f2a4
        }
        h8 = s32; // f2b0
        v28 = asuint((asfloat(v27) * asfloat(v17))); // f2b8
        v33 = asuint((asfloat(v33) + asfloat(v27))); // f2bc
        v26 = asuint((asfloat(v25) * asfloat(v17))); // f2c0
        v31 = asuint((asfloat(v31) + asfloat(v25))); // f2c4
        s19 = 0x0u; // f2c8
        s18 = 0x14000000u; // f2cc
        v27 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v33))); // f2d0
        s17 = 0xc00000u; // f2d8
        v25 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v31))); // f2e0
        s16 = 0x1b6u; // f2e8
        v34 = asuint((asfloat(v34) + asfloat(v23))); // f2ec
        v30 = asuint((asfloat(v30) * asfloat(v17))); // f2f0
        v29 = asuint((asfloat(v29) * asfloat(v35))); // f2f4
        m26 = true; // f2f8
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v27)), 0.0f).x); // f300
        v25 = asuint((asfloat(v23) * asfloat(v17))); // f30c
        v23 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v34))); // f310
        m2 = (0.0f > asfloat(v27)); // f31c
        m8 = (m0 || m2); // f324
        v36 = m8 ? 0x3f800000u : 0x0u; // f328
        v37 = asuint((asfloat(v36) * asfloat(v24))); // f330
        v36 = 0x7fffffffu & v27; // f334
        v27 = m2 ? v15 : v37; // f33c
        if (0xffffffffu == v21)
        {
            v37 = m2 ? v19 : v12; // f354
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f360
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f360
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f360
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f360
            m8 = true; // f36c
            v35 = asuint((asfloat(s23) + 1.0f)); // f370
            v38 = asuint((asfloat(v35) - asfloat(v36))); // f378
            v39 = asuint((asfloat(v35) - asfloat(v23))); // f37c
            v35 = 0x3f800000u; // f380
            v37 = asuint((asfloat(v37) * asfloat(v38))); // f384
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v36) < asfloat(v23)); // f38c
                v23 = m2 ? 0x0u : 0xbf800000u; // f394
                v35 = asuint(mad(asfloat(v27), asfloat(v23), 1.0f)); // f39c
            }
            else
            {
                m2 = false; // f38c
            }
            m2 = false; // f3bc
        }
        else
        {
            v23 = asuint(mad(asfloat(v18), asfloat(v30), asfloat(v23))); // f3ac
            v35 = asuint((asfloat(v18) * asfloat(v30))); // f3b0
            v27 = asuint((1.0f - asfloat(v27))); // f3b4
            v23 = asuint((asfloat(v23) - asfloat(v36))); // f3b8
            m2 = (abs(asfloat(v23)) < asfloat(v35)); // f3bc
            v35 = m2 ? v27 : 0x3f800000u; // f3c4
        }
        h8 = s32; // f3d0
        v27 = asuint((asfloat(v28) * asfloat(v17))); // f3d8
        v28 = asuint((asfloat(v33) + asfloat(v28))); // f3dc
        v23 = asuint((asfloat(v26) * asfloat(v17))); // f3e0
        v31 = asuint((asfloat(v31) + asfloat(v26))); // f3e4
        s19 = 0x0u; // f3e8
        s18 = 0x14000000u; // f3ec
        v33 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v28))); // f3f0
        s17 = 0xc00000u; // f3f8
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v31))); // f400
        s16 = 0x1b6u; // f408
        v30 = asuint((asfloat(v30) * asfloat(v17))); // f40c
        m26 = true; // f410
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v33)), 0.0f).x); // f418
        v26 = asuint((asfloat(v25) * asfloat(v17))); // f424
        v33 = asuint((asfloat(v34) + asfloat(v25))); // f428
        v25 = asuint((asfloat(v29) * asfloat(v35))); // f42c
        v34 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v33))); // f430
        m2 = (0.0f > asfloat(v36)); // f43c
        v35 = 0x7fffffffu & v36; // f444
        m8 = (m0 || m2); // f44c
        v37 = m8 ? 0x3f800000u : 0x0u; // f450
        v37 = asuint((asfloat(v37) * asfloat(v24))); // f458
        v29 = m2 ? v15 : v37; // f45c
        if (0xffffffffu == v21)
        {
            v37 = m2 ? v19 : v12; // f474
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f480
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f480
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f480
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f480
            m8 = true; // f48c
            v36 = asuint((asfloat(s23) + 1.0f)); // f490
            v38 = asuint((asfloat(v36) - asfloat(v35))); // f498
            v39 = asuint((asfloat(v36) - asfloat(v34))); // f49c
            v36 = 0x3f800000u; // f4a0
            v37 = asuint((asfloat(v37) * asfloat(v38))); // f4a4
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v35) < asfloat(v34)); // f4ac
                v34 = m2 ? 0x0u : 0xbf800000u; // f4b4
                v36 = asuint(mad(asfloat(v29), asfloat(v34), 1.0f)); // f4bc
            }
            else
            {
                m2 = false; // f4ac
            }
            m2 = false; // f4dc
        }
        else
        {
            v34 = asuint(mad(asfloat(v18), asfloat(v30), asfloat(v34))); // f4cc
            v36 = asuint((asfloat(v18) * asfloat(v30))); // f4d0
            v29 = asuint((1.0f - asfloat(v29))); // f4d4
            v34 = asuint((asfloat(v34) - asfloat(v35))); // f4d8
            m2 = (abs(asfloat(v34)) < asfloat(v36)); // f4dc
            v36 = m2 ? v29 : 0x3f800000u; // f4e4
        }
        h8 = s32; // f4f0
        v29 = asuint((asfloat(v27) * asfloat(v17))); // f4f8
        v27 = asuint((asfloat(v28) + asfloat(v27))); // f4fc
        v34 = asuint((asfloat(v31) + asfloat(v23))); // f500
        v28 = asuint((asfloat(v23) * asfloat(v17))); // f504
        s19 = 0x0u; // f508
        s18 = 0x14000000u; // f50c
        v31 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v27))); // f510
        s17 = 0xc00000u; // f518
        v23 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v34))); // f520
        s16 = 0x1b6u; // f528
        v33 = asuint((asfloat(v33) + asfloat(v26))); // f52c
        v35 = asuint((asfloat(v30) * asfloat(v17))); // f530
        m26 = true; // f534
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v31)), 0.0f).x); // f53c
        v23 = asuint((asfloat(v26) * asfloat(v17))); // f548
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v33))); // f54c
        m2 = (0.0f > asfloat(v37)); // f558
        v30 = 0x7fffffffu & v37; // f560
        m8 = (m0 || m2); // f568
        v31 = m8 ? 0x3f800000u : 0x0u; // f56c
        v38 = asuint((asfloat(v31) * asfloat(v24))); // f574
        v31 = asuint((asfloat(v25) * asfloat(v36))); // f578
        v25 = m2 ? v15 : v38; // f57c
        if (0xffffffffu == v21)
        {
            v37 = m2 ? v19 : v12; // f594
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f5a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f5a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f5a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f5a0
            m8 = true; // f5ac
            v36 = asuint((asfloat(s23) + 1.0f)); // f5b0
            v38 = asuint((asfloat(v36) - asfloat(v30))); // f5b8
            v39 = asuint((asfloat(v36) - asfloat(v26))); // f5bc
            v36 = 0x3f800000u; // f5c0
            v37 = asuint((asfloat(v37) * asfloat(v38))); // f5c4
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v30) < asfloat(v26)); // f5cc
                v26 = m2 ? 0x0u : 0xbf800000u; // f5d4
                v36 = asuint(mad(asfloat(v25), asfloat(v26), 1.0f)); // f5dc
            }
            else
            {
                m2 = false; // f5cc
            }
            m2 = false; // f5fc
        }
        else
        {
            v26 = asuint(mad(asfloat(v18), asfloat(v35), asfloat(v26))); // f5ec
            v36 = asuint((asfloat(v18) * asfloat(v35))); // f5f0
            v25 = asuint((1.0f - asfloat(v25))); // f5f4
            v26 = asuint((asfloat(v26) - asfloat(v30))); // f5f8
            m2 = (abs(asfloat(v26)) < asfloat(v36)); // f5fc
            v36 = m2 ? v25 : 0x3f800000u; // f604
        }
        h8 = s32; // f610
        v26 = asuint((asfloat(v27) + asfloat(v29))); // f618
        v25 = asuint((asfloat(v29) * asfloat(v17))); // f61c
        v27 = asuint((asfloat(v28) * asfloat(v17))); // f620
        v29 = asuint((asfloat(v34) + asfloat(v28))); // f624
        s19 = 0x0u; // f628
        s18 = 0x14000000u; // f62c
        v30 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v26))); // f630
        s17 = 0xc00000u; // f638
        v28 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v29))); // f640
        s16 = 0x1b6u; // f648
        v31 = asuint((asfloat(v31) * asfloat(v36))); // f64c
        m26 = true; // f650
        v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v28), asfloat(v30)), 0.0f).x); // f658
        v28 = asuint((asfloat(v23) * asfloat(v17))); // f664
        v30 = asuint((asfloat(v33) + asfloat(v23))); // f668
        v23 = asuint((asfloat(v35) * asfloat(v17))); // f66c
        m2 = (0.0f > asfloat(v34)); // f674
        v35 = 0x7fffffffu & v34; // f67c
        m8 = (m0 || m2); // f684
        v37 = m8 ? 0x3f800000u : 0x0u; // f688
        v33 = asuint((asfloat(v37) * asfloat(v24))); // f690
        v37 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v30))); // f694
        v33 = m2 ? v15 : v33; // f69c
        if (0xffffffffu == v21)
        {
            v36 = m2 ? v19 : v12; // f6b4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f6c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f6c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f6c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f6c0
            m8 = true; // f6cc
            v34 = asuint((asfloat(s23) + 1.0f)); // f6d0
            v38 = asuint((asfloat(v34) - asfloat(v35))); // f6d8
            v39 = asuint((asfloat(v34) - asfloat(v37))); // f6dc
            v34 = 0x3f800000u; // f6e0
            v36 = asuint((asfloat(v36) * asfloat(v38))); // f6e4
            if (asfloat(v39) < asfloat(v36))
            {
                m2 = (asfloat(v35) < asfloat(v37)); // f6ec
                v34 = m2 ? 0x0u : 0xbf800000u; // f6f4
                v34 = asuint(mad(asfloat(v33), asfloat(v34), 1.0f)); // f6fc
            }
            else
            {
                m2 = false; // f6ec
            }
            m2 = false; // f71c
        }
        else
        {
            v37 = asuint(mad(asfloat(v18), asfloat(v23), asfloat(v37))); // f70c
            v34 = asuint((asfloat(v18) * asfloat(v23))); // f710
            v33 = asuint((1.0f - asfloat(v33))); // f714
            v35 = asuint((asfloat(v37) - asfloat(v35))); // f718
            m2 = (abs(asfloat(v35)) < asfloat(v34)); // f71c
            v34 = m2 ? v33 : 0x3f800000u; // f724
        }
        h8 = s32; // f730
        v32 = asuint((asfloat(v17) * asfloat(v32))); // f738
        s16 = 0x1b6u; // f73c
        s17 = 0xc00000u; // f740
        s18 = 0x14000000u; // f748
        s19 = 0x0u; // f74c
        v27 = asuint(mad(asfloat(v32), asfloat(v27), asfloat(v27))); // f750
        v25 = asuint(mad(asfloat(v32), asfloat(v25), asfloat(v25))); // f754
        v28 = asuint(mad(asfloat(v32), asfloat(v28), asfloat(v28))); // f758
        m26 = true; // f75c
        v27 = asuint((asfloat(v27) + asfloat(v29))); // f760
        v25 = asuint((asfloat(v25) + asfloat(v26))); // f764
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v25)), 0.0f).x); // f76c
        m2 = (0.0f > asfloat(v26)); // f77c
        v26 = 0x7fffffffu & v26; // f784
        m0 = (m0 || m2); // f78c
        v25 = m0 ? 0x3f800000u : 0x0u; // f790
        v27 = asuint((asfloat(v25) * asfloat(v24))); // f798
        v24 = asuint((asfloat(v31) * asfloat(v34))); // f79c
        v25 = asuint((asfloat(v28) + asfloat(v30))); // f7a0
        v15 = m2 ? v15 : v27; // f7a4
        if (0xffffffffu == v21)
        {
            v12 = m2 ? v19 : v12; // f7bc
            m2 = true; // f7c4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f7cc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f7cc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f7cc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f7cc
            v23 = asuint((asfloat(s23) + 1.0f)); // f7d8
            v19 = asuint((asfloat(v23) - asfloat(v26))); // f7e0
            v21 = asuint((asfloat(v23) - asfloat(v25))); // f7e4
            v23 = 0x3f800000u; // f7e8
            v19 = asuint((asfloat(v12) * asfloat(v19))); // f7ec
            if (asfloat(v21) < asfloat(v19))
            {
                m0 = (asfloat(v26) < asfloat(v25)); // f7f4
                v12 = m0 ? 0x0u : 0xbf800000u; // f7fc
                v23 = asuint(mad(asfloat(v15), asfloat(v12), 1.0f)); // f804
            }
            else
            {
                m0 = false; // f7f4
            }
            m0 = false; // f828
        }
        else
        {
            v12 = asuint((asfloat(v23) * asfloat(v17))); // f814
            v15 = asuint((1.0f - asfloat(v15))); // f818
            v25 = asuint(mad(asfloat(v18), asfloat(v12), asfloat(v25))); // f81c
            v12 = asuint((asfloat(v18) * asfloat(v12))); // f820
            v17 = asuint((asfloat(v25) - asfloat(v26))); // f824
            m0 = (abs(asfloat(v17)) < asfloat(v12)); // f828
            v23 = m0 ? v15 : 0x3f800000u; // f830
        }
        v23 = asuint((asfloat(v24) * asfloat(v23))); // f83c
    }
    if (g20f)
    {
        m26 = true; // f848
        if (0xffffffffu == v21)
        {
            v38 = vcc ? v19 : v12; // f85c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f864
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f864
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f864
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f864
            m0 = true; // f86c
            v27 = asuint((asfloat(s23) + 1.0f)); // f874
            v39 = asuint((asfloat(v27) - asfloat(v36))); // f87c
            v40 = asuint((asfloat(v27) - asfloat(v33))); // f880
            v27 = 0x3f800000u; // f884
            v38 = asuint((asfloat(v38) * asfloat(v39))); // f888
            if (asfloat(v40) < asfloat(v38))
            {
                vcc = (asfloat(v36) < asfloat(v33)); // f890
                v27 = vcc ? 0x0u : 0xbf800000u; // f894
                v27 = asuint(mad(asfloat(v27), asfloat(v37), 1.0f)); // f89c
            }
            else
            {
                vcc = false; // f890
            }
            vcc = false; // f8bc
        }
        else
        {
            v33 = asuint(mad(asfloat(v18), asfloat(v28), asfloat(v33))); // f8ac
            v27 = asuint((asfloat(v18) * asfloat(v28))); // f8b0
            v33 = asuint((asfloat(v33) - asfloat(v36))); // f8b4
            v36 = asuint((1.0f - asfloat(v37))); // f8b8
            vcc = (abs(asfloat(v33)) < asfloat(v27)); // f8bc
            v27 = vcc ? v36 : 0x3f800000u; // f8c4
        }
        h8 = s32; // f8cc
        v33 = asuint((asfloat(v23) + asfloat(v35))); // f8d4
        v29 = asuint((asfloat(v29) + asfloat(v34))); // f8d8
        v35 = asuint((asfloat(v35) * asfloat(v17))); // f8dc
        v34 = asuint((asfloat(v34) * asfloat(v17))); // f8e0
        s0 = 0x1b6u; // f8e4
        s1 = 0xc00000u; // f8e8
        s2 = 0x14000000u; // f8f0
        v23 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v33))); // f8f4
        v36 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v29))); // f8fc
        s3 = 0x0u; // f904
        v31 = asuint((asfloat(v31) + asfloat(v30))); // f908
        m26 = true; // f90c
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v36)), 0.0f).x); // f914
        v36 = asuint((asfloat(v30) * asfloat(v17))); // f920
        v23 = asuint((asfloat(v28) * asfloat(v17))); // f924
        v30 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v31))); // f928
        vcc = (0.0f > asfloat(v37)); // f934
        v38 = 0x7fffffffu & v37; // f938
        v28 = vcc ? v15 : v24; // f940
        if (0xffffffffu == v21)
        {
            v39 = vcc ? v19 : v12; // f954
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f95c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f95c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f95c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // f95c
            m0 = true; // f964
            v37 = asuint((asfloat(s23) + 1.0f)); // f96c
            v40 = asuint((asfloat(v37) - asfloat(v38))); // f974
            v41 = asuint((asfloat(v37) - asfloat(v30))); // f978
            v37 = 0x3f800000u; // f97c
            v39 = asuint((asfloat(v39) * asfloat(v40))); // f980
            if (asfloat(v41) < asfloat(v39))
            {
                vcc = (asfloat(v38) < asfloat(v30)); // f988
                v30 = vcc ? 0x0u : 0xbf800000u; // f98c
                v37 = asuint(mad(asfloat(v30), asfloat(v28), 1.0f)); // f994
            }
            else
            {
                vcc = false; // f988
            }
            vcc = false; // f9b4
        }
        else
        {
            v30 = asuint(mad(asfloat(v18), asfloat(v23), asfloat(v30))); // f9a4
            v37 = asuint((asfloat(v18) * asfloat(v23))); // f9a8
            v28 = asuint((1.0f - asfloat(v28))); // f9ac
            v30 = asuint((asfloat(v30) - asfloat(v38))); // f9b0
            vcc = (abs(asfloat(v30)) < asfloat(v37)); // f9b4
            v37 = vcc ? v28 : 0x3f800000u; // f9bc
        }
        h8 = s32; // f9c4
        v28 = asuint((asfloat(v33) + asfloat(v35))); // f9cc
        v29 = asuint((asfloat(v29) + asfloat(v34))); // f9d0
        v33 = asuint((asfloat(v35) * asfloat(v17))); // f9d4
        v34 = asuint((asfloat(v34) * asfloat(v17))); // f9d8
        s0 = 0x1b6u; // f9dc
        s1 = 0xc00000u; // f9e0
        s2 = 0x14000000u; // f9e8
        v30 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v28))); // f9ec
        v35 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v29))); // f9f4
        s3 = 0x0u; // f9fc
        v23 = asuint((asfloat(v23) * asfloat(v17))); // fa00
        m26 = true; // fa04
        v38 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v35)), 0.0f).x); // fa0c
        v30 = asuint((asfloat(v31) + asfloat(v36))); // fa18
        v35 = asuint((asfloat(v36) * asfloat(v17))); // fa1c
        v31 = asuint((asfloat(v37) * asfloat(v27))); // fa20
        v36 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v30))); // fa24
        vcc = (0.0f > asfloat(v38)); // fa30
        v37 = 0x7fffffffu & v38; // fa34
        v27 = vcc ? v15 : v24; // fa3c
        if (0xffffffffu == v21)
        {
            v39 = vcc ? v19 : v12; // fa50
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fa58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fa58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fa58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fa58
            m0 = true; // fa60
            v38 = asuint((asfloat(s23) + 1.0f)); // fa68
            v40 = asuint((asfloat(v38) - asfloat(v37))); // fa70
            v41 = asuint((asfloat(v38) - asfloat(v36))); // fa74
            v38 = 0x3f800000u; // fa78
            v39 = asuint((asfloat(v39) * asfloat(v40))); // fa7c
            if (asfloat(v41) < asfloat(v39))
            {
                vcc = (asfloat(v37) < asfloat(v36)); // fa84
                v36 = vcc ? 0x0u : 0xbf800000u; // fa88
                v38 = asuint(mad(asfloat(v36), asfloat(v27), 1.0f)); // fa90
            }
            else
            {
                vcc = false; // fa84
            }
            vcc = false; // fab0
        }
        else
        {
            v36 = asuint(mad(asfloat(v18), asfloat(v23), asfloat(v36))); // faa0
            v38 = asuint((asfloat(v18) * asfloat(v23))); // faa4
            v27 = asuint((1.0f - asfloat(v27))); // faa8
            v36 = asuint((asfloat(v36) - asfloat(v37))); // faac
            vcc = (abs(asfloat(v36)) < asfloat(v38)); // fab0
            v38 = vcc ? v27 : 0x3f800000u; // fab8
        }
        h8 = s32; // fac0
        v36 = asuint((asfloat(v28) + asfloat(v33))); // fac8
        v37 = asuint((asfloat(v29) + asfloat(v34))); // facc
        v27 = asuint((asfloat(v33) * asfloat(v17))); // fad0
        v28 = asuint((asfloat(v34) * asfloat(v17))); // fad4
        s0 = 0x1b6u; // fad8
        s1 = 0xc00000u; // fadc
        s2 = 0x14000000u; // fae4
        v29 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v36))); // fae8
        v33 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v37))); // faf0
        s3 = 0x0u; // faf8
        m26 = true; // fafc
        v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v29), asfloat(v33)), 0.0f).x); // fb04
        v29 = asuint((asfloat(v30) + asfloat(v35))); // fb10
        v30 = asuint((asfloat(v35) * asfloat(v17))); // fb14
        v35 = asuint((asfloat(v31) * asfloat(v38))); // fb18
        v31 = asuint((asfloat(v23) * asfloat(v17))); // fb1c
        v34 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v29))); // fb20
        vcc = (0.0f > asfloat(v33)); // fb2c
        v33 = 0x7fffffffu & v33; // fb30
        v23 = vcc ? v15 : v24; // fb38
        if (0xffffffffu == v21)
        {
            v39 = vcc ? v19 : v12; // fb4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fb54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fb54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fb54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fb54
            m0 = true; // fb5c
            v38 = asuint((asfloat(s23) + 1.0f)); // fb64
            v40 = asuint((asfloat(v38) - asfloat(v33))); // fb6c
            v41 = asuint((asfloat(v38) - asfloat(v34))); // fb70
            v38 = 0x3f800000u; // fb74
            v39 = asuint((asfloat(v39) * asfloat(v40))); // fb78
            if (asfloat(v41) < asfloat(v39))
            {
                vcc = (asfloat(v33) < asfloat(v34)); // fb80
                v33 = vcc ? 0x0u : 0xbf800000u; // fb84
                v38 = asuint(mad(asfloat(v33), asfloat(v23), 1.0f)); // fb8c
            }
            else
            {
                vcc = false; // fb80
            }
            vcc = false; // fbac
        }
        else
        {
            v34 = asuint(mad(asfloat(v18), asfloat(v31), asfloat(v34))); // fb9c
            v38 = asuint((asfloat(v18) * asfloat(v31))); // fba0
            v23 = asuint((1.0f - asfloat(v23))); // fba4
            v33 = asuint((asfloat(v34) - asfloat(v33))); // fba8
            vcc = (abs(asfloat(v33)) < asfloat(v38)); // fbac
            v38 = vcc ? v23 : 0x3f800000u; // fbb4
        }
        v33 = asuint((asfloat(v36) + asfloat(v27))); // fbc4
        v34 = asuint((asfloat(v37) + asfloat(v28))); // fbc8
        s0 = 0x1b6u; // fbcc
        s1 = 0xc00000u; // fbd0
        s2 = 0x14000000u; // fbd8
        v23 = asuint((asfloat(v25) - asfloat(v33))); // fbdc
        v25 = asuint((asfloat(v26) - asfloat(v34))); // fbe0
        s3 = 0x0u; // fbe4
        v23 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v33))); // fbe8
        v25 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v34))); // fbf0
        v23 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // fbfc
        vcc = (0.0f > asfloat(v23)); // fc0c
        v23 = asuint((asfloat(v35) * asfloat(v38))); // fc10
    }
    // fc14: whether some lane of the console wave has the bit
    if (g20f && vcc) wave_words[13u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g20f) scc = wave_words[13u + own * WORDS] != 0u;
    if (g20f)
    {
        if (scc)
        {
            h8 = s32; // fc1c
            v35 = asuint((asfloat(v17) * asfloat(v28))); // fc24
            v36 = asuint((asfloat(v17) * asfloat(v27))); // fc28
            v28 = asuint((asfloat(v29) + asfloat(v30))); // fc2c
            v29 = asuint((asfloat(v17) * asfloat(v30))); // fc30
            m26 = true; // fc34
            v26 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v34))); // fc38
            v25 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v33))); // fc40
            v27 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // fc48
            v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v26)), 0.0f).x); // fc54
            vcc = (0.0f > asfloat(v26)); // fc64
            v30 = 0x7fffffffu & v26; // fc68
            v25 = vcc ? 0x3f800000u : 0x0u; // fc70
            v37 = asuint((asfloat(v25) * asfloat(v24))); // fc78
            v25 = asuint((asfloat(v17) * asfloat(v31))); // fc7c
            v26 = vcc ? v15 : v37; // fc80
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // fc94
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fc9c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fc9c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fc9c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fc9c
                m0 = true; // fca4
                v31 = asuint((asfloat(s23) + 1.0f)); // fcac
                v38 = asuint((asfloat(v31) - asfloat(v30))); // fcb4
                v31 = asuint((asfloat(v31) - asfloat(v27))); // fcb8
                v38 = asuint((asfloat(v37) * asfloat(v38))); // fcbc
                v37 = 0x3f800000u; // fcc0
                if (asfloat(v31) < asfloat(v38))
                {
                    vcc = (asfloat(v30) < asfloat(v27)); // fcc8
                    v27 = vcc ? 0x0u : 0xbf800000u; // fccc
                    v37 = asuint(mad(asfloat(v26), asfloat(v27), 1.0f)); // fcd4
                }
                else
                {
                    vcc = false; // fcc8
                }
                vcc = false; // fcf4
            }
            else
            {
                v27 = asuint(mad(asfloat(v25), asfloat(v18), asfloat(v27))); // fce4
                v31 = asuint((asfloat(v25) * asfloat(v18))); // fce8
                v26 = asuint((1.0f - asfloat(v26))); // fcec
                v27 = asuint((asfloat(v27) - asfloat(v30))); // fcf0
                vcc = (abs(asfloat(v27)) < asfloat(v31)); // fcf4
                v37 = vcc ? v26 : 0x3f800000u; // fcfc
            }
            h8 = s32; // fd04
            v26 = asuint((asfloat(v33) + asfloat(v36))); // fd0c
            v31 = asuint((asfloat(v17) * asfloat(v36))); // fd10
            v27 = asuint((asfloat(v34) + asfloat(v35))); // fd14
            v30 = asuint((asfloat(v17) * asfloat(v35))); // fd18
            s0 = 0x1b6u; // fd1c
            s1 = 0xc00000u; // fd20
            v33 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // fd28
            s2 = 0x14000000u; // fd30
            v34 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // fd34
            s3 = 0x0u; // fd3c
            v28 = asuint((asfloat(v28) + asfloat(v29))); // fd40
            v29 = asuint((asfloat(v17) * asfloat(v29))); // fd44
            v23 = asuint((asfloat(v37) * asfloat(v23))); // fd48
            v25 = asuint((asfloat(v17) * asfloat(v25))); // fd4c
            m26 = true; // fd50
            v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v34)), 0.0f).x); // fd58
            vcc = (0.0f > asfloat(v33)); // fd68
            v36 = 0x7fffffffu & v33; // fd6c
            v34 = vcc ? 0x3f800000u : 0x0u; // fd74
            v35 = asuint((asfloat(v34) * asfloat(v24))); // fd7c
            v34 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // fd80
            v35 = vcc ? v15 : v35; // fd88
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // fd9c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fda4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fda4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fda4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fda4
                m0 = true; // fdac
                v33 = asuint((asfloat(s23) + 1.0f)); // fdb4
                v38 = asuint((asfloat(v33) - asfloat(v36))); // fdbc
                v39 = asuint((asfloat(v33) - asfloat(v34))); // fdc0
                v33 = 0x3f800000u; // fdc4
                v37 = asuint((asfloat(v37) * asfloat(v38))); // fdc8
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v34)); // fdd0
                    v33 = vcc ? 0x0u : 0xbf800000u; // fdd4
                    v33 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // fddc
                }
                else
                {
                    vcc = false; // fdd0
                }
                vcc = false; // fdfc
            }
            else
            {
                v34 = asuint(mad(asfloat(v25), asfloat(v18), asfloat(v34))); // fdec
                v33 = asuint((asfloat(v25) * asfloat(v18))); // fdf0
                v35 = asuint((1.0f - asfloat(v35))); // fdf4
                v34 = asuint((asfloat(v34) - asfloat(v36))); // fdf8
                vcc = (abs(asfloat(v34)) < asfloat(v33)); // fdfc
                v33 = vcc ? v35 : 0x3f800000u; // fe04
            }
            h8 = s32; // fe0c
            v26 = asuint((asfloat(v26) + asfloat(v31))); // fe14
            v27 = asuint((asfloat(v27) + asfloat(v30))); // fe18
            v31 = asuint((asfloat(v17) * asfloat(v31))); // fe1c
            v30 = asuint((asfloat(v17) * asfloat(v30))); // fe20
            s0 = 0x1b6u; // fe24
            s1 = 0xc00000u; // fe28
            s2 = 0x14000000u; // fe30
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // fe34
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // fe3c
            s3 = 0x0u; // fe44
            v28 = asuint((asfloat(v28) + asfloat(v29))); // fe48
            v29 = asuint((asfloat(v17) * asfloat(v29))); // fe4c
            v23 = asuint((asfloat(v33) * asfloat(v23))); // fe50
            v25 = asuint((asfloat(v17) * asfloat(v25))); // fe54
            m26 = true; // fe58
            v36 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // fe5c
            v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // fe68
            vcc = (0.0f > asfloat(v34)); // fe78
            v35 = vcc ? 0x3f800000u : 0x0u; // fe7c
            v37 = asuint((asfloat(v35) * asfloat(v24))); // fe84
            v35 = 0x7fffffffu & v34; // fe88
            v34 = vcc ? v15 : v37; // fe90
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // fea4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // feac
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // feac
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // feac
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // feac
                m0 = true; // feb4
                v33 = asuint((asfloat(s23) + 1.0f)); // febc
                v38 = asuint((asfloat(v33) - asfloat(v35))); // fec4
                v39 = asuint((asfloat(v33) - asfloat(v36))); // fec8
                v33 = 0x3f800000u; // fecc
                v37 = asuint((asfloat(v37) * asfloat(v38))); // fed0
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v35) < asfloat(v36)); // fed8
                    v33 = vcc ? 0x0u : 0xbf800000u; // fedc
                    v33 = asuint(mad(asfloat(v34), asfloat(v33), 1.0f)); // fee4
                }
                else
                {
                    vcc = false; // fed8
                }
                vcc = false; // ff04
            }
            else
            {
                v36 = asuint(mad(asfloat(v25), asfloat(v18), asfloat(v36))); // fef4
                v33 = asuint((asfloat(v25) * asfloat(v18))); // fef8
                v34 = asuint((1.0f - asfloat(v34))); // fefc
                v35 = asuint((asfloat(v36) - asfloat(v35))); // ff00
                vcc = (abs(asfloat(v35)) < asfloat(v33)); // ff04
                v33 = vcc ? v34 : 0x3f800000u; // ff0c
            }
            h8 = s32; // ff14
            v26 = asuint((asfloat(v26) + asfloat(v31))); // ff1c
            v27 = asuint((asfloat(v27) + asfloat(v30))); // ff20
            v31 = asuint((asfloat(v17) * asfloat(v31))); // ff24
            v30 = asuint((asfloat(v17) * asfloat(v30))); // ff28
            s0 = 0x1b6u; // ff2c
            s1 = 0xc00000u; // ff30
            s2 = 0x14000000u; // ff38
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // ff3c
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // ff44
            s3 = 0x0u; // ff4c
            v28 = asuint((asfloat(v28) + asfloat(v29))); // ff50
            v29 = asuint((asfloat(v17) * asfloat(v29))); // ff54
            v23 = asuint((asfloat(v33) * asfloat(v23))); // ff58
            v25 = asuint((asfloat(v17) * asfloat(v25))); // ff5c
            m26 = true; // ff60
            v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // ff68
            vcc = (0.0f > asfloat(v34)); // ff78
            v36 = 0x7fffffffu & v34; // ff7c
            v35 = vcc ? 0x3f800000u : 0x0u; // ff84
            v37 = asuint((asfloat(v35) * asfloat(v24))); // ff8c
            v35 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // ff90
            v34 = vcc ? v15 : v37; // ff98
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // ffac
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ffb4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ffb4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ffb4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ffb4
                m0 = true; // ffbc
                v33 = asuint((asfloat(s23) + 1.0f)); // ffc4
                v38 = asuint((asfloat(v33) - asfloat(v36))); // ffcc
                v39 = asuint((asfloat(v33) - asfloat(v35))); // ffd0
                v33 = 0x3f800000u; // ffd4
                v37 = asuint((asfloat(v37) * asfloat(v38))); // ffd8
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v35)); // ffe0
                    v33 = vcc ? 0x0u : 0xbf800000u; // ffe4
                    v33 = asuint(mad(asfloat(v34), asfloat(v33), 1.0f)); // ffec
                }
                else
                {
                    vcc = false; // ffe0
                }
                vcc = false; // 1000c
            }
            else
            {
                v35 = asuint(mad(asfloat(v25), asfloat(v18), asfloat(v35))); // fffc
                v33 = asuint((asfloat(v25) * asfloat(v18))); // 10000
                v34 = asuint((1.0f - asfloat(v34))); // 10004
                v35 = asuint((asfloat(v35) - asfloat(v36))); // 10008
                vcc = (abs(asfloat(v35)) < asfloat(v33)); // 1000c
                v33 = vcc ? v34 : 0x3f800000u; // 10014
            }
            h8 = s32; // 1001c
            v26 = asuint((asfloat(v26) + asfloat(v31))); // 10024
            v27 = asuint((asfloat(v27) + asfloat(v30))); // 10028
            v31 = asuint((asfloat(v17) * asfloat(v31))); // 1002c
            v30 = asuint((asfloat(v17) * asfloat(v30))); // 10030
            s0 = 0x1b6u; // 10034
            s1 = 0xc00000u; // 10038
            s2 = 0x14000000u; // 10040
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // 10044
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // 1004c
            s3 = 0x0u; // 10054
            v28 = asuint((asfloat(v28) + asfloat(v29))); // 10058
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 1005c
            v23 = asuint((asfloat(v33) * asfloat(v23))); // 10060
            v25 = asuint((asfloat(v17) * asfloat(v25))); // 10064
            m26 = true; // 10068
            v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // 10070
            vcc = (0.0f > asfloat(v35)); // 10080
            v36 = 0x7fffffffu & v35; // 10084
            v34 = vcc ? 0x3f800000u : 0x0u; // 1008c
            v37 = asuint((asfloat(v34) * asfloat(v24))); // 10094
            v34 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // 10098
            v35 = vcc ? v15 : v37; // 100a0
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // 100b4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 100bc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 100bc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 100bc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 100bc
                m0 = true; // 100c4
                v33 = asuint((asfloat(s23) + 1.0f)); // 100cc
                v38 = asuint((asfloat(v33) - asfloat(v36))); // 100d4
                v39 = asuint((asfloat(v33) - asfloat(v34))); // 100d8
                v33 = 0x3f800000u; // 100dc
                v37 = asuint((asfloat(v37) * asfloat(v38))); // 100e0
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v34)); // 100e8
                    v33 = vcc ? 0x0u : 0xbf800000u; // 100ec
                    v33 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // 100f4
                }
                else
                {
                    vcc = false; // 100e8
                }
                vcc = false; // 10114
            }
            else
            {
                v34 = asuint(mad(asfloat(v25), asfloat(v18), asfloat(v34))); // 10104
                v33 = asuint((asfloat(v25) * asfloat(v18))); // 10108
                v35 = asuint((1.0f - asfloat(v35))); // 1010c
                v34 = asuint((asfloat(v34) - asfloat(v36))); // 10110
                vcc = (abs(asfloat(v34)) < asfloat(v33)); // 10114
                v33 = vcc ? v35 : 0x3f800000u; // 1011c
            }
            h8 = s32; // 10124
            v26 = asuint((asfloat(v26) + asfloat(v31))); // 1012c
            v27 = asuint((asfloat(v27) + asfloat(v30))); // 10130
            v31 = asuint((asfloat(v17) * asfloat(v31))); // 10134
            v30 = asuint((asfloat(v17) * asfloat(v30))); // 10138
            s0 = 0x1b6u; // 1013c
            s1 = 0xc00000u; // 10140
            s2 = 0x14000000u; // 10148
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // 1014c
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // 10154
            s3 = 0x0u; // 1015c
            v28 = asuint((asfloat(v28) + asfloat(v29))); // 10160
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 10164
            v23 = asuint((asfloat(v33) * asfloat(v23))); // 10168
            v25 = asuint((asfloat(v17) * asfloat(v25))); // 1016c
            m26 = true; // 10170
            v33 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // 10174
            v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // 10180
            vcc = (0.0f > asfloat(v34)); // 10190
            v36 = 0x7fffffffu & v34; // 10194
            v35 = vcc ? 0x3f800000u : 0x0u; // 1019c
            v35 = asuint((asfloat(v35) * asfloat(v24))); // 101a4
            v35 = vcc ? v15 : v35; // 101a8
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // 101bc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 101c4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 101c4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 101c4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 101c4
                m0 = true; // 101cc
                v34 = asuint((asfloat(s23) + 1.0f)); // 101d4
                v38 = asuint((asfloat(v34) - asfloat(v36))); // 101dc
                v39 = asuint((asfloat(v34) - asfloat(v33))); // 101e0
                v34 = 0x3f800000u; // 101e4
                v37 = asuint((asfloat(v37) * asfloat(v38))); // 101e8
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v33)); // 101f0
                    v33 = vcc ? 0x0u : 0xbf800000u; // 101f4
                    v34 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // 101fc
                }
                else
                {
                    vcc = false; // 101f0
                }
                vcc = false; // 1021c
            }
            else
            {
                v33 = asuint(mad(asfloat(v25), asfloat(v18), asfloat(v33))); // 1020c
                v34 = asuint((asfloat(v25) * asfloat(v18))); // 10210
                v35 = asuint((1.0f - asfloat(v35))); // 10214
                v33 = asuint((asfloat(v33) - asfloat(v36))); // 10218
                vcc = (abs(asfloat(v33)) < asfloat(v34)); // 1021c
                v34 = vcc ? v35 : 0x3f800000u; // 10224
            }
            h8 = s32; // 1022c
            v33 = asuint((asfloat(v26) + asfloat(v31))); // 10234
            v27 = asuint((asfloat(v27) + asfloat(v30))); // 10238
            v31 = asuint((asfloat(v17) * asfloat(v31))); // 1023c
            v30 = asuint((asfloat(v17) * asfloat(v30))); // 10240
            s0 = 0x1b6u; // 10244
            s1 = 0xc00000u; // 10248
            s2 = 0x14000000u; // 10250
            v26 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v33))); // 10254
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // 1025c
            s3 = 0x0u; // 10264
            v28 = asuint((asfloat(v28) + asfloat(v29))); // 10268
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 1026c
            m26 = true; // 10270
            v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v35)), 0.0f).x); // 10278
            vcc = (0.0f > asfloat(v35)); // 10288
            v36 = 0x7fffffffu & v35; // 1028c
            v26 = vcc ? 0x3f800000u : 0x0u; // 10294
            v37 = asuint((asfloat(v26) * asfloat(v24))); // 1029c
            v26 = asuint((asfloat(v34) * asfloat(v23))); // 102a0
            v23 = asuint((asfloat(v17) * asfloat(v25))); // 102a4
            v25 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // 102a8
            v35 = vcc ? v15 : v37; // 102b0
            if (0xffffffffu == v21)
            {
                v37 = vcc ? v19 : v12; // 102c4
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 102cc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 102cc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 102cc
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 102cc
                m0 = true; // 102d4
                v34 = asuint((asfloat(s23) + 1.0f)); // 102dc
                v38 = asuint((asfloat(v34) - asfloat(v36))); // 102e4
                v39 = asuint((asfloat(v34) - asfloat(v25))); // 102e8
                v34 = 0x3f800000u; // 102ec
                v37 = asuint((asfloat(v37) * asfloat(v38))); // 102f0
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v25)); // 102f8
                    v25 = vcc ? 0x0u : 0xbf800000u; // 102fc
                    v34 = asuint(mad(asfloat(v35), asfloat(v25), 1.0f)); // 10304
                }
                else
                {
                    vcc = false; // 102f8
                }
                vcc = false; // 10324
            }
            else
            {
                v25 = asuint(mad(asfloat(v23), asfloat(v18), asfloat(v25))); // 10314
                v34 = asuint((asfloat(v23) * asfloat(v18))); // 10318
                v35 = asuint((1.0f - asfloat(v35))); // 1031c
                v25 = asuint((asfloat(v25) - asfloat(v36))); // 10320
                vcc = (abs(asfloat(v25)) < asfloat(v34)); // 10324
                v34 = vcc ? v35 : 0x3f800000u; // 1032c
            }
            h8 = s32; // 10334
            v25 = asuint((asfloat(v33) + asfloat(v31))); // 1033c
            v27 = asuint((asfloat(v27) + asfloat(v30))); // 10340
            v31 = asuint((asfloat(v17) * asfloat(v31))); // 10344
            v30 = asuint((asfloat(v17) * asfloat(v30))); // 10348
            s0 = 0x1b6u; // 1034c
            s1 = 0xc00000u; // 10350
            s2 = 0x14000000u; // 10358
            v25 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v25))); // 1035c
            v27 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // 10360
            s3 = 0x0u; // 10364
            m26 = true; // 10368
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v27)), 0.0f).x); // 10370
            v25 = asuint((asfloat(v28) + asfloat(v29))); // 1037c
            v28 = asuint((asfloat(v17) * asfloat(v29))); // 10380
            v25 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v25))); // 10384
            vcc = (0.0f > asfloat(v27)); // 1038c
            v30 = vcc ? 0x3f800000u : 0x0u; // 10390
            v29 = asuint((asfloat(v30) * asfloat(v24))); // 10398
            v24 = asuint((asfloat(v34) * asfloat(v26))); // 1039c
            v26 = 0x7fffffffu & v27; // 103a0
            v15 = vcc ? v15 : v29; // 103a8
            if (0xffffffffu == v21)
            {
                v12 = vcc ? v19 : v12; // 103bc
                v19 = 0x3f800000u; // 103c0
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 103c8
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 103c8
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 103c8
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 103c8
                m0 = true; // 103d0
                v23 = asuint((asfloat(s23) + 1.0f)); // 103d8
                v18 = asuint((asfloat(v23) - asfloat(v26))); // 103e0
                v17 = asuint((asfloat(v23) - asfloat(v25))); // 103e4
                v18 = asuint((asfloat(v12) * asfloat(v18))); // 103e8
                if (asfloat(v17) < asfloat(v18))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // 103f0
                    v12 = vcc ? 0x0u : 0xbf800000u; // 103f4
                    v19 = asuint(mad(asfloat(v15), asfloat(v12), 1.0f)); // 103fc
                }
                else
                {
                    vcc = false; // 103f0
                }
                vcc = false; // 10420
            }
            else
            {
                v12 = asuint((asfloat(v17) * asfloat(v23))); // 1040c
                v15 = asuint((1.0f - asfloat(v15))); // 10410
                v25 = asuint(mad(asfloat(v12), asfloat(v18), asfloat(v25))); // 10414
                v12 = asuint((asfloat(v12) * asfloat(v18))); // 10418
                v17 = asuint((asfloat(v25) - asfloat(v26))); // 1041c
                vcc = (abs(asfloat(v17)) < asfloat(v12)); // 10420
                v19 = vcc ? v15 : 0x3f800000u; // 10428
            }
            v23 = asuint((asfloat(v19) * asfloat(v24))); // 10430
        }
    }
    if (g19t)
    {
        v12 = asuint((-1.0f + asfloat(v23))); // 10438
        v12 = asuint(mad(asfloat(v12), asfloat(v13), 1.0f)); // 1043c
        v13 = asuint(saturate((asfloat(v14) * asfloat(v16)))); // 10444
        v14 = asuint((asfloat(v23) - asfloat(v12))); // 1044c
        v12 = asuint(saturate(mad(asfloat(v14), asfloat(v13), asfloat(v12)))); // 10450
        v22 = asuint((asfloat(v12) * asfloat(v22))); // 10458
    }
    if (g16t)
    {
        v12 = asuint((1.0f - asfloat(v22))); // 10468
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 10470
        v22 = asuint(mad(asfloat(s0), asfloat(v12), asfloat(v22))); // 1047c
    }
    if (g15f)
    {
        v32 = v28 >> (0x6u & 31u); // 10494
        vcc = (0.0f == asfloat(v40)); // 10498
        v32 = 0x1u & v32; // 1049c
        v22 = asuint(tex(e_0_4a0).Load(int3(int2(v30, v5), 0)).x); // 104a4
        s25 = buf(e_1_80).Load(b_1_80 + 8u); // 104d0
        s24 = buf(e_1_120).Load(b_1_120 + 280u); // 104d8
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 104e0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 104e0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 104e0
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 104e0
        m0 = (0x1u == v32); // 104ec
        vcc = (vcc && m0); // 104f4
        s2 = s24 >> 0x1u; // 104fc
        s0 = 0x1u & s2; // 10500
        scc = s0 != 0u; // 10500
        scc = s0 == 0x1u; // 10504
        m66 = scc; // 10508
        v22 = asuint((asfloat(v99) - asfloat(v22))); // 10510
        v22 = asuint((1.0f / asfloat(v22))); // 10514
        v22 = asuint(mul_leg(asfloat(s25), asfloat(v22))); // 10518
        v32 = vcc ? v22 : v16; // 1051c
        v22 = 0x3f800000u; // 10520
        vcc = !m58; // 10524
        v50 = asuint(mad(asfloat(v32), asfloat(v13), asfloat(s22))); // 10528
        v44 = asuint(mad(asfloat(v32), asfloat(v14), asfloat(s21))); // 10530
        v49 = asuint(mad(asfloat(v32), asfloat(v12), asfloat(s20))); // 10538
        if (vcc)
        {
            v48 = 0x0u; // 10554
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 1055c
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10564
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10564
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 1056c
            v22 = asuint((asfloat(s8) * asfloat(v49))); // 10578
            v40 = asuint((asfloat(s12) * asfloat(v49))); // 1057c
            v41 = asuint((asfloat(s0) * asfloat(v49))); // 10580
            v22 = asuint(mad(asfloat(s9), asfloat(v44), asfloat(v22))); // 10584
            v40 = asuint(mad(asfloat(s13), asfloat(v44), asfloat(v40))); // 10588
            v41 = asuint(mad(asfloat(s1), asfloat(v44), asfloat(v41))); // 1058c
            v22 = asuint(mad(asfloat(s10), asfloat(v50), asfloat(v22))); // 10590
            v40 = asuint(mad(asfloat(s14), asfloat(v50), asfloat(v40))); // 10594
            v41 = asuint(mad(asfloat(s2), asfloat(v50), asfloat(v41))); // 10598
            v33 = asuint((asfloat(s11) + asfloat(v22))); // 1059c
            v40 = asuint((asfloat(s15) + asfloat(v40))); // 105a0
            v22 = asuint((asfloat(s3) + asfloat(v41))); // 105a4
            v41 = 0x3f800000u; // 105a8
            v46 = asuint(mad(asfloat(v33), 2.0f, -1.0f)); // 105ac
            v47 = asuint(mad(asfloat(v40), 2.0f, -1.0f)); // 105b4
            m0 = (abs(asfloat(v46)) <= 1.0f); // 105c0
            m2 = (abs(asfloat(v47)) <= 1.0f); // 105c8
            v43 = 0x7fffffffu & v46; // 105d0
            v51 = 0x7fffffffu & v47; // 105d8
            v47 = v48; // 105e0
            v46 = v48; // 105e4
            m0 = (m0 && m2); // 105e8
            m18 = true; // 105ec
            if (m0)
            {
                v41 = 0x3f800000u; // 105fc
                s0 = 0x92u; // 10600
                s1 = 0xc00000u; // 10604
                s2 = 0x14500000u; // 1060c
                s3 = 0x0u; // 10614
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v33), asfloat(v40)), asfloat(v41)); v46 = asuint(t.x); v47 = asuint(t.y); v48 = asuint(t.z); } // 1061c
                v33 = asuint(max(asfloat(v43), asfloat(v51))); // 10628
                v33 = asuint((-0.9f + asfloat(v33))); // 1062c
                v41 = asuint(saturate((10.0f * asfloat(v33)))); // 10634
            }
            v22 = asuint(mad(asfloat(v47), asfloat(v22), (-asfloat(v46)))); // 10648
            v22 = asuint(max(0.0f, asfloat(v22))); // 10650
            v22 = asuint(min(asfloat(v48), asfloat(v22))); // 10654
            v22 = asuint((-1.442695f * asfloat(v22))); // 10658
            v22 = asuint(exp2(asfloat(v22))); // 10660
            v22 = asuint(saturate((asfloat(v22) + asfloat(s17)))); // 10664
            v33 = asuint((asfloat(s16) - asfloat(v22))); // 1066c
            v22 = asuint(mad(asfloat(v33), asfloat(v41), asfloat(v22))); // 10670
        }
        v48 = uint(int(asfloat(v36))); // 1067c
        v43 = uint(int(asfloat(v6))); // 10680
        v52 = 0x0u; // 10684
        s72 = s24 & 0x2u; // 10690
        scc = s72 != 0u; // 10690
        v40 = 0x3fu & v48; // 10694
        v36 = 0x3fu & v43; // 10698
        vcc = (0x0u == v31); // 1069c
        v41 = v52; // 106a0
        v38 = asuint((asfloat(v32) * asfloat(v38))); // 106a4
        v51 = asuint((asfloat(v32) * asfloat(v37))); // 106a8
        v6 = asuint(tex_array(e_0_5e0).Load(int4(int3(v40, v36, v52), 0)).x); // 106b0
        s8 = s88 & 0x3fu; // 106c0
        scc = s8 != 0u; // 106c0
        v53 = asuint(float(s8 & 0xffu)); // 106c4
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s58 = t.x; s59 = t.y; } // 106c8
        s2 = buf(e_1_e0).Load(b_1_e0 + 452u); // 106d0
        m0 = (0.0f < asfloat(v45)); // 106dc
        v37 = asuint((0.618034f * asfloat(v53))); // 106e4
        scc = s2 != 0x0u; // 106f0
        m70 = scc; // 106f4
        scc = s58 != 0x0u; // 106f8
        m68 = scc; // 106fc
        m2 = (vcc && m0); // 10700
        v6 = asuint(mad(0.618034f, asfloat(v53), asfloat(v6))); // 10708
        v6 = asuint(fract(asfloat(v6))); // 10710
        v33 = asuint(trunc(asfloat(v6))); // 10714
        v33 = asuint((asfloat(v6) - asfloat(v33))); // 10718
        v46 = asuint(cos_turns(asfloat(v33))); // 1071c
        v47 = asuint(sin_turns(asfloat(v33))); // 10720
        v33 = asuint((asfloat(v32) * asfloat(v39))); // 10724
        cnd = m2; // 10728
        m2 = true; // 10728
        if (cnd)
        {
            v35 = buf(e_0_260).Load(at(b_0_260, v35 * 48u + 12u)); // 10744
            v35 = v35 >> (0x10u & 31u); // 10750
            v35 = buf(e_0_60).Load(at(b_0_60, v35 * 32u + 24u)); // 10754
            v39 = 0x300000u & v35; // 10760
            v52 = (v35 >> 20u) & 0x1u; // 10768
            vcc = (0x200000u == v39); // 10770
            v41 = vcc ? 0x1u : 0x0u; // 10778
        }
        v39 = 0x0u; // 1078c
        m2 = (0x0u != v52); // 10790
        v45 = v39; // 10798
        v35 = v39; // 1079c
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 107a4
        scc = s8 != 0x0u; // 107b0
        g21f = scc;
    }
    if (g21f)
    {
        v14 = asuint((asfloat(v25) * asfloat(v14))); // 107c0
        vcc = (0x6u != v34); // 107c4
        v12 = asuint(mad(asfloat(v26), (-asfloat(v12)), (-asfloat(v14)))); // 107c8
        v14 = asuint((min(abs(asfloat(v42)), asfloat(s90)) * 0.5f)); // 107d0
        v12 = asuint(mad((-asfloat(v24)), asfloat(v13), asfloat(v12))); // 107d8
        v13 = asuint((asfloat(s89) * -0.5f)); // 107e0
        v39 = vcc ? v14 : 0x0u; // 107e8
        vcc = m70; // 107ec
        v12 = asuint((asfloat(v12) * asfloat(v42))); // 107f0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 107f8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 107f8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 10800
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10808
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10808
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10808
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10808
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10814
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10814
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 10814
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 10814
        v12 = asuint(med3(asfloat(v12), asfloat(v13), asfloat(s90))); // 1081c
        m14 = (0x0u != v41); // 10824
        v41 = asuint(mad((-asfloat(s75)), asfloat(v6), 0.5f)); // 1082c
        v39 = asuint(mad(1.5f, abs(asfloat(v12)), asfloat(v39))); // 10834
        v45 = s32; // 10840
        v34 = asuint((0.25f * asfloat(s51))); // 10844
        v13 = asuint(mad(asfloat(s32), (-asfloat(s50)), asfloat(v41))); // 10850
        v35 = asuint(mad(asfloat(s8), asfloat(v51), asfloat(s16))); // 1085c
        v42 = asuint(mad(asfloat(s9), asfloat(v38), asfloat(s17))); // 10864
        v14 = asuint(mad(asfloat(s33), (-asfloat(s50)), asfloat(v41))); // 1086c
        v53 = asuint(mad(asfloat(s34), (-asfloat(s50)), asfloat(v41))); // 10874
        v41 = asuint(mad(asfloat(s10), asfloat(v33), asfloat(s18))); // 1087c
        v12 = asuint(max(abs(asfloat(v35)), abs(asfloat(v42)))); // 10884
        if (vcc)
        {
            v52 = asuint((-0.5f + asfloat(v41))); // 10890
            v52 = asuint((-0.4f + abs(asfloat(v52)))); // 10894
            v52 = asuint(max(0.0f, asfloat(v52))); // 108a0
            v52 = asuint((5.0000005f * asfloat(v52))); // 108a4
            v12 = asuint(max(asfloat(v52), asfloat(v12))); // 108ac
        }
        v54 = 0x8u; // 108b0
        m12 = true; // 108b4
        if (asfloat(v12) < asfloat(v13))
        {
            v13 = 0xffffffffu; // 108c8
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 108d0
            scc = s8 != 0x3f800000u; // 108dc
            if (scc)
            {
                v13 = uint(asfloat(s76)); // 108e4
                v13 = v13 * v43; // 108f0
                v13 = v13 + v48; // 108f8
                v52 = v13 >> (0x5u & 31u); // 108fc
                v13 = 0x1u << (v13 & 31u); // 10900
                v52 = buf(e_0_220).Load(at(b_0_220, v52 * 4u + 0u)); // 1090c
                v13 = v13 & v52; // 10918
                vcc = (0x0u != v13); // 1091c
                v13 = vcc ? 0xffffffffu : 0x0u; // 10920
            }
            vcc = (0xffffffffu == v13); // 10928
            v54 = vcc ? 0x9u : 0x8u; // 1092c
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 10938
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 10938
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 10938
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 10938
        vcc = m70; // 10940
        v56 = asuint(mad(asfloat(s36), asfloat(v51), asfloat(s20))); // 10948
        v57 = asuint(mad(asfloat(s37), asfloat(v38), asfloat(s21))); // 10950
        v52 = asuint(mad(asfloat(s38), asfloat(v33), asfloat(s22))); // 10958
        v13 = asuint(max(abs(asfloat(v56)), abs(asfloat(v57)))); // 10960
        if (vcc)
        {
            v55 = asuint((-0.5f + asfloat(v52))); // 1096c
            v55 = asuint((-0.4f + abs(asfloat(v55)))); // 10970
            v55 = asuint(max(0.0f, asfloat(v55))); // 1097c
            v55 = asuint((5.0000005f * asfloat(v55))); // 10980
            v13 = asuint(max(asfloat(v55), asfloat(v13))); // 10988
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 1098c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 1098c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 1098c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 1098c
        v55 = 0x2u | v54; // 10994
        m8 = (asfloat(v13) < asfloat(v14)); // 10998
        vcc = m70; // 109a0
        v60 = m8 ? v55 : v54; // 109a4
        v58 = asuint(mad(asfloat(s40), asfloat(v51), asfloat(s24))); // 109b0
        v59 = asuint(mad(asfloat(s41), asfloat(v38), asfloat(s25))); // 109b8
        v54 = asuint(mad(asfloat(s42), asfloat(v33), asfloat(s26))); // 109c0
        v14 = asuint(max(abs(asfloat(v58)), abs(asfloat(v59)))); // 109c8
        if (vcc)
        {
            v55 = asuint((-0.5f + asfloat(v54))); // 109d4
            v55 = asuint((-0.4f + abs(asfloat(v55)))); // 109d8
            v55 = asuint(max(0.0f, asfloat(v55))); // 109e4
            v55 = asuint((5.0000005f * asfloat(v55))); // 109e8
            v14 = asuint(max(asfloat(v55), asfloat(v14))); // 109f0
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 109f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 109f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 109f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 109f4
        v55 = s30; // 109fc
        v61 = 0x4u | v60; // 10a00
        vcc = (asfloat(v14) < asfloat(v53)); // 10a04
        v53 = vcc ? v61 : v60; // 10a08
        vcc = m70; // 10a0c
        v51 = asuint(mad(asfloat(s44), asfloat(v51), asfloat(s28))); // 10a14
        v38 = asuint(mad(asfloat(s45), asfloat(v38), asfloat(s29))); // 10a1c
        v55 = asuint(mad(asfloat(s46), asfloat(v33), asfloat(v55))); // 10a24
        v33 = asuint(max(abs(asfloat(v51)), abs(asfloat(v38)))); // 10a28
        if (vcc)
        {
            v60 = asuint((-0.5f + asfloat(v55))); // 10a34
            v60 = asuint((-0.4f + abs(asfloat(v60)))); // 10a38
            v60 = asuint(max(0.0f, asfloat(v60))); // 10a44
            v60 = asuint((5.0000005f * asfloat(v60))); // 10a48
            v33 = asuint(max(asfloat(v60), asfloat(v33))); // 10a50
        }
        v53 = firstbitlow(v53); // 10a54
        s43 = 0x0u; // 10a70
        vcc = (0x1u == v53); // 10a74
        m12 = (0x2u == v53); // 10a78
        m10 = (0x3u == v53); // 10a80
        v60 = asuint(float(int(v53))); // 10a88
        s42 = 0x14500000u; // 10a8c
        v42 = vcc ? v57 : v42; // 10a94
        v35 = vcc ? v56 : v35; // 10a98
        s41 = 0xc00000u; // 10a9c
        v56 = asuint((0.5f + asfloat(v60))); // 10aa4
        s40 = 0x92u; // 10aa8
        v42 = m12 ? v59 : v42; // 10aac
        v35 = m12 ? v58 : v35; // 10ab4
        v59 = asuint((-35.0f + asfloat(v32))); // 10abc
        v60 = asuint((asfloat(v60) + asfloat(v60))); // 10ac4
        v63 = asuint((1.0f / asfloat(s48))); // 10ac8
        v38 = m10 ? v38 : v42; // 10acc
        v35 = m10 ? v51 : v35; // 10ad4
        v42 = 0x9u + v53; // 10adc
        v59 = asuint(saturate((-0.05f * asfloat(v59)))); // 10ae0
        v41 = vcc ? v52 : v41; // 10aec
        v38 = asuint((asfloat(v56) + asfloat(v38))); // 10af0
        v35 = asuint((0.5f + asfloat(v35))); // 10af4
        v42 = buf(e_1_e0).Load(at(b_1_e0, v42 * 16u + 8u)); // 10afc
        v59 = asuint(mad(asfloat(v60), asfloat(v59), 1.0f)); // 10b04
        v54 = m12 ? v54 : v41; // 10b0c
        v38 = asuint((0.25f * asfloat(v38))); // 10b14
        { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v35), asfloat(v38)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); v58 = asuint(t.z); } // 10b1c
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10b34
        s32 = buf(e_1_120).Load(b_1_120 + 292u); // 10b40
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10b48
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 10b48
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 10b50
        v51 = asuint((asfloat(s17) * asfloat(v25))); // 10b58
        v51 = asuint(mad(asfloat(s16), asfloat(v26), asfloat(v51))); // 10b5c
        v51 = asuint(mad(asfloat(s18), asfloat(v24), asfloat(v51))); // 10b60
        v61 = s25; // 10b68
        v62 = s21; // 10b6c
        v61 = vcc ? v61 : s24; // 10b70
        v60 = vcc ? v62 : s20; // 10b74
        v62 = s29; // 10b78
        v52 = vcc ? v62 : s28; // 10b7c
        m8 = (1.0f == asfloat(v57)); // 10b84
        m16 = (1.0f == asfloat(v56)); // 10b8c
        v57 = m12 ? s26 : v61; // 10b94
        v56 = asuint((1.0f / asfloat(v59))); // 10b9c
        v59 = m12 ? s22 : v60; // 10ba0
        v60 = asuint(saturate((asfloat(v51) + 1.0f))); // 10ba8
        m18 = (1.0f == asfloat(v58)); // 10bb0
        m8 = (m16 && m8); // 10bb8
        v58 = m12 ? s30 : v52; // 10bbc
        v41 = m10 ? s23 : v59; // 10bc4
        v57 = m10 ? s27 : v57; // 10bcc
        v59 = asuint(mul_leg(asfloat(v60), asfloat(v63))); // 10bd4
        m8 = (m18 && m8); // 10bd8
        v52 = m10 ? v55 : v54; // 10bdc
        m16 = m8; // 10be4
        v55 = asuint(mul_leg(asfloat(v56), asfloat(v39))); // 10be8
        m16 = !m16; // 10bec
        v56 = m10 ? s31 : v58; // 10bf0
        v57 = asuint(mad(asfloat(v59), asfloat(v57), asfloat(v41))); // 10bf8
        m8 = (0.0f < asfloat(v51)); // 10c00
    }
    // 10c08: whether some lane of the console wave has the bit
    if (g21f && m16) wave_words[14u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g21f) scc = wave_words[14u + own * WORDS] != 0u;
    if (g21f)
    {
        s18 = scc ? 0x0u : 0x1u; // 10c0c
        m16 = (0x0u == v53); // 10c10
        scc = s32 != 0x0u; // 10c18
        v54 = v6; // 10c1c
        v39 = v41; // 10c20
        v53 = asuint(min(asfloat(v57), asfloat(v56))); // 10c24
        v52 = asuint(mad((-asfloat(v55)), asfloat(v42), asfloat(v52))); // 10c28
        m42 = (s18 != 0x0u); // 10c30
        m40 = scc; // 10c38
        m14 = (m14 && m8); // 10c3c
        m14 = (m16 && m14); // 10c40
        cnd = m14; // 10c44
        m14 = true; // 10c44
        if (cnd)
        {
            v39 = asuint((1.0f - abs(asfloat(v51)))); // 10c48
            v39 = asuint(mad(7.0f, asfloat(v39), 2.0f)); // 10c50
            v54 = asuint((asfloat(v39) + asfloat(v6))); // 10c5c
            v39 = asuint((asfloat(v39) * asfloat(v41))); // 10c60
        }
        v39 = asuint((asfloat(v52) - asfloat(v39))); // 10c78
        v51 = asuint((1.0f - asfloat(v22))); // 10c7c
        v39 = asuint(mad((-asfloat(v53)), asfloat(v54), asfloat(v39))); // 10c80
        v51 = asuint(saturate((1.3333334f * asfloat(v51)))); // 10c88
        s44 = buf(e_0_860).Load(b_0_860 + 1852u); // 10c98
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 10ca0
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10ca8
        s14 = s44 & 0x3u; // 10cb4
        scc = s14 != 0u; // 10cb4
        v50 = asuint((asfloat(v50) - asfloat(s18))); // 10cb8
        scc = s14 != 0x0u; // 10cbc
        m18 = scc; // 10cc0
        m14 = (asfloat(s31) > asfloat(v50)); // 10cc4
        m14 = (m14 && m18); // 10ccc
        cnd = m14; // 10cd0
        m14 = true; // 10cd0
        if (cnd)
        {
            v52 = s30; // 10ce0
            v54 = s29; // 10ce4
            v55 = s28; // 10ce8
            s18 = s44 & 0x8u; // 10cec
            scc = s18 != 0u; // 10cec
            scc = s18 != 0x0u; // 10cf0
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 10cf8
            v53 = s34; // 10d04
            v56 = s33; // 10d08
            v57 = s32; // 10d0c
            if (scc)
            {
                v49 = asuint((asfloat(v49) - asfloat(s16))); // 10d14
                v44 = asuint((asfloat(v44) - asfloat(s17))); // 10d18
                s76 = 0x92u; // 10d24
                s77 = 0xc00000u; // 10d28
                s78 = 0x14500000u; // 10d30
                s79 = 0x0u; // 10d38
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10d40
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10d40
                v54 = asuint((asfloat(s22) * 0.5f)); // 10d4c
                v55 = asuint((asfloat(s23) * 0.5f)); // 10d54
                v56 = asuint(mad(-0.5f, asfloat(s22), asfloat(v49))); // 10d5c
                v57 = asuint(mad(-0.5f, asfloat(s23), asfloat(v44))); // 10d64
                v52 = asuint((1.0f / asfloat(s22))); // 10d6c
                v56 = asuint((asfloat(v56) - asfloat(s20))); // 10d70
                v57 = asuint((asfloat(v57) - asfloat(s21))); // 10d74
                v54 = asuint((1.0f / asfloat(v54))); // 10d78
                v55 = asuint((1.0f / asfloat(v55))); // 10d7c
                v54 = asuint(saturate(mul_leg(abs(asfloat(v56)), asfloat(v54)))); // 10d80
                v53 = asuint((1.0f / asfloat(s23))); // 10d88
                v55 = asuint(saturate(mul_leg(abs(asfloat(v57)), asfloat(v55)))); // 10d8c
                v56 = asuint((1.0f / asfloat(s18))); // 10d94
                v60 = asuint(max(asfloat(v54), asfloat(v55))); // 10d98
                v54 = asuint((asfloat(v49) - asfloat(s20))); // 10d9c
                v55 = asuint((asfloat(v44) - asfloat(s21))); // 10da0
                v49 = asuint((asfloat(v49) - asfloat(s16))); // 10dac
                v57 = asuint((1.0f / asfloat(s19))); // 10db0
                v61 = asuint(mul_leg(asfloat(v54), asfloat(v52))); // 10db4
                v62 = asuint(mad((-asfloat(v55)), asfloat(v53), 1.0f)); // 10db8
                v44 = asuint((asfloat(v44) - asfloat(s17))); // 10dc0
                v49 = asuint(mul_leg(asfloat(v49), asfloat(v56))); // 10dc4
                v60 = asuint((-0.8f + asfloat(v60))); // 10dc8
                v44 = asuint(mad((-asfloat(v44)), asfloat(v57), 1.0f)); // 10dd0
                v60 = asuint(saturate((5.0000005f * asfloat(v60)))); // 10dd8
                v63 = asuint(mad(-2.0f, asfloat(v60), 3.0f)); // 10de4
                v60 = asuint((asfloat(v60) * asfloat(v60))); // 10dec
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v61), asfloat(v62)), 0.0f); v52 = asuint(t.x); v53 = asuint(t.y); v54 = asuint(t.z); v55 = asuint(t.w); } // 10df4
                v60 = asuint((asfloat(v60) * asfloat(v63))); // 10e0c
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v49), asfloat(v44)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); v58 = asuint(t.z); v59 = asuint(t.w); } // 10e14
                v56 = asuint((asfloat(v56) - asfloat(v52))); // 10e30
                v57 = asuint((asfloat(v57) - asfloat(v53))); // 10e34
                v58 = asuint((asfloat(v58) - asfloat(v54))); // 10e38
                v59 = asuint((asfloat(v59) - asfloat(v55))); // 10e3c
                v63 = asuint(mad(asfloat(v60), asfloat(v56), asfloat(v52))); // 10e40
                v64 = asuint(mad(asfloat(v60), asfloat(v57), asfloat(v53))); // 10e48
                v65 = asuint(mad(asfloat(v60), asfloat(v58), asfloat(v54))); // 10e50
                v66 = asuint(mad(asfloat(v60), asfloat(v59), asfloat(v55))); // 10e58
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v61), asfloat(v62)), 0.0f); v52 = asuint(t.x); v53 = asuint(t.y); v54 = asuint(t.z); v55 = asuint(t.w); } // 10e64
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v49), asfloat(v44)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); v58 = asuint(t.z); v59 = asuint(t.w); } // 10e80
                v44 = asuint((asfloat(v56) - asfloat(v52))); // 10e90
                v49 = asuint((asfloat(v57) - asfloat(v53))); // 10e94
                v56 = asuint((asfloat(v58) - asfloat(v54))); // 10e98
                v57 = asuint((asfloat(v59) - asfloat(v55))); // 10e9c
                v44 = asuint(mad(asfloat(v60), asfloat(v44), asfloat(v52))); // 10ea0
                v49 = asuint(mad(asfloat(v60), asfloat(v49), asfloat(v53))); // 10ea8
                v52 = asuint(mad(asfloat(v60), asfloat(v56), asfloat(v54))); // 10eb0
                v58 = asuint(mad(asfloat(v60), asfloat(v57), asfloat(v55))); // 10eb8
                v57 = asuint((asfloat(v63) * asfloat(v66))); // 10ec0
                v56 = asuint((asfloat(v64) * asfloat(v66))); // 10ec4
                v53 = asuint((asfloat(v65) * asfloat(v66))); // 10ec8
                v55 = asuint((asfloat(v44) * asfloat(v58))); // 10ecc
                v54 = asuint((asfloat(v49) * asfloat(v58))); // 10ed0
                v52 = asuint((asfloat(v52) * asfloat(v58))); // 10ed4
            }
            s16 = s44 & 0x28u; // 10ed8
            scc = s16 != 0u; // 10ed8
            scc = s16 == 0x28u; // 10edc
            if (scc)
            {
                v57 = asuint((asfloat(s32) * asfloat(v57))); // 10ee4
                v56 = asuint((asfloat(s33) * asfloat(v56))); // 10ee8
                v53 = asuint((asfloat(s34) * asfloat(v53))); // 10eec
                v55 = asuint((asfloat(s28) * asfloat(v55))); // 10ef0
                v54 = asuint((asfloat(s29) * asfloat(v54))); // 10ef4
                v52 = asuint((asfloat(s30) * asfloat(v52))); // 10ef8
            }
            s16 = s44 & 0x10u; // 10efc
            scc = s16 != 0u; // 10efc
            scc = s16 != 0x0u; // 10f00
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10f14
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10f14
                v44 = asuint((asfloat(s16) - asfloat(v57))); // 10f20
                v49 = asuint((asfloat(s17) - asfloat(v56))); // 10f24
                v58 = asuint((asfloat(s18) - asfloat(v53))); // 10f28
                v59 = asuint((asfloat(s20) - asfloat(v55))); // 10f2c
                v60 = asuint((asfloat(s21) - asfloat(v54))); // 10f30
                v61 = asuint((asfloat(s22) - asfloat(v52))); // 10f34
                v57 = asuint(mad(asfloat(s19), asfloat(v44), asfloat(v57))); // 10f38
                v56 = asuint(mad(asfloat(s19), asfloat(v49), asfloat(v56))); // 10f3c
                v53 = asuint(mad(asfloat(s19), asfloat(v58), asfloat(v53))); // 10f40
                v55 = asuint(mad(asfloat(s19), asfloat(v59), asfloat(v55))); // 10f44
                v54 = asuint(mad(asfloat(s19), asfloat(v60), asfloat(v54))); // 10f48
                v52 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v52))); // 10f4c
            }
            v44 = asuint(max(0.0001f, (-asfloat(s74)))); // 10f58
            v49 = asuint(max(asfloat(v55), asfloat(v57))); // 10f64
            v54 = asuint(max(asfloat(v54), asfloat(v56))); // 10f68
            v52 = asuint(max(asfloat(v52), asfloat(v53))); // 10f6c
            v50 = asuint((asfloat(s31) - asfloat(v50))); // 10f70
            v44 = asuint((1.0f / asfloat(v44))); // 10f74
            v49 = asuint((asfloat(v54) + asfloat(v49))); // 10f78
            v49 = asuint((asfloat(v49) + asfloat(v52))); // 10f7c
            v44 = asuint(mul_leg(asfloat(v50), asfloat(v44))); // 10f80
            v49 = asuint((-1.442695f * asfloat(v49))); // 10f84
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 10f90
            v44 = asuint(max(0.0f, asfloat(v44))); // 10f98
            v44 = asuint((asfloat(v49) * asfloat(v44))); // 10f9c
            v44 = asuint((asfloat(s16) * asfloat(v44))); // 10fa4
            v44 = asuint(exp2(asfloat(v44))); // 10fa8
            v44 = asuint((1.0f - asfloat(v44))); // 10fac
            v51 = asuint(max(asfloat(v51), asfloat(v44))); // 10fb0
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10fc0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10fc0
        v44 = asuint(saturate(asfloat(v51))); // 10fc8
        v50 = 0x8u & v27; // 10fd0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 10fd8
        v49 = asuint(mad(asfloat(s17), asfloat(v44), asfloat(s16))); // 10fe0
        v44 = vcc ? s21 : v45; // 10fe8
        m20 = true; // 10ff0
        v44 = m12 ? s22 : v44; // 10ff4
        v44 = m10 ? s23 : v44; // 10ffc
        v45 = s24; // 11008
        v45 = vcc ? s25 : v45; // 1100c
        v45 = m12 ? s26 : v45; // 11014
        v45 = m10 ? s27 : v45; // 1101c
        v45 = asuint((asfloat(v49) * asfloat(v45))); // 11024
        v49 = 0x3f800000u; // 11028
        if (0x0u == v50)
        {
            v49 = asuint(tex(e_0_760).Load(int3(int2(v48, v43), 0)).x); // 11044
        }
        v43 = 0x0u; // 11054
        m20 = true; // 11058
        if (0.0f < asfloat(v49))
        {
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11068
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 11068
            v43 = asuint((asfloat(s14) + -1.0f)); // 11074
            v43 = asuint(mad(asfloat(v43), asfloat(v49), 1.0f)); // 1107c
            v44 = asuint((asfloat(v43) * asfloat(v44))); // 11084
            v43 = v49; // 11088
        }
        vcc = m42; // 11090
        if (!vcc)
        {
            v48 = asuint((0.25f * asfloat(v47))); // 11788
            v49 = asuint((0.5f * asfloat(v46))); // 11790
            v50 = asuint((asfloat(v47) + asfloat(v47))); // 11794
            v52 = asuint((-0.125f * asfloat(v46))); // 11798
            v53 = asuint((0.5f * asfloat(v47))); // 117a0
            v48 = asuint(mad(asfloat(s51), asfloat(v48), asfloat(v38))); // 117a4
            v49 = asuint(mad(asfloat(s51), asfloat(v49), asfloat(v38))); // 117ac
            v50 = asuint(mad(asfloat(s50), asfloat(v50), asfloat(v35))); // 117b4
            v51 = asuint(mad(asfloat(s50), (-asfloat(v46)), asfloat(v35))); // 117bc
            s23 = 0x0u; // 117c4
            s22 = 0x18500000u; // 117c8
            s21 = 0xc00000u; // 117d0
            s20 = 0x3092u; // 117d8
            v53 = asuint(mad(asfloat(s50), asfloat(v53), asfloat(v35))); // 117dc
            v52 = asuint(mad(asfloat(s51), asfloat(v52), asfloat(v38))); // 117e4
            v48 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v48)), asfloat(v39))); // 117f0
            v49 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v50), asfloat(v49)), asfloat(v39))); // 117fc
            v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v53), asfloat(v52)), asfloat(v39))); // 11808
            m12 = !m8; // 11818
            v48 = asuint((asfloat(v49) + asfloat(v48))); // 11820
            v50 = asuint((asfloat(v48) + asfloat(v50))); // 11828
            v48 = 0x0u; // 1182c
            v49 = asuint((0.33333334f * asfloat(v50))); // 11830
            vcc = (0.0001f <= asfloat(v49)); // 11838
            m12 = (m12 || vcc); // 11840
            m36 = true; // 11844
            if (m12)
            {
                v47 = asuint((asfloat(v44) * asfloat(v47))); // 1184c
                v46 = asuint((asfloat(v44) * asfloat(v46))); // 11850
                v48 = v35; // 1185c
                v51 = v38; // 11860
                v52 = asuint((asfloat(s50) * asfloat(v47))); // 11864
                v53 = asuint((asfloat(v46) * asfloat(v34))); // 11868
                v47 = asuint((asfloat(v47) * asfloat(v34))); // 1186c
                v46 = asuint((asfloat(s50) * asfloat(v46))); // 11870
                s20 = 0x92u; // 11874
                v54 = asuint((0.9659258f * asfloat(v52))); // 11878
                v55 = asuint((0.9659258f * asfloat(v53))); // 11880
                v57 = asuint((0.70710665f * asfloat(v47))); // 11888
                v56 = asuint((0.70710665f * asfloat(v46))); // 11890
                v59 = asuint((0.25881916f * asfloat(v53))); // 11898
                v54 = asuint(mad(0.25881907f, asfloat(v46), (-asfloat(v54)))); // 118a0
                v55 = asuint(mad(0.25881907f, asfloat(v47), asfloat(v55))); // 118ac
                v58 = asuint((0.25881916f * asfloat(v52))); // 118b4
                s21 = 0xc00000u; // 118bc
                s22 = 0x14000000u; // 118c4
                v48 = asuint(mad(0.044194173f, asfloat(v54), asfloat(v48))); // 118c8
                v51 = asuint(mad(0.044194173f, asfloat(v55), asfloat(v51))); // 118d0
                v54 = asuint(mad(0.7071069f, asfloat(v52), (-asfloat(v56)))); // 118d8
                v56 = v35; // 118e4
                v55 = asuint(mad(-0.7071069f, asfloat(v53), (-asfloat(v57)))); // 118e8
                v57 = v38; // 118f4
                s23 = 0x0u; // 118f8
                v59 = asuint(mad(0.9659258f, asfloat(v47), asfloat(v59))); // 118fc
                v48 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v48), asfloat(v51)), 0.0f).x); // 11908
                v56 = asuint(mad(0.095090725f, asfloat(v54), asfloat(v56))); // 11914
                v57 = asuint(mad(0.095090725f, asfloat(v55), asfloat(v57))); // 1191c
                v55 = v38; // 11924
                v51 = asuint(mad(0.9659258f, asfloat(v46), (-asfloat(v58)))); // 11928
                v54 = v35; // 11934
                v58 = asuint((0.9659257f * asfloat(v46))); // 11938
                v60 = asuint((0.9659257f * asfloat(v47))); // 11940
                v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v57)), 0.0f).x); // 11948
                v55 = asuint(mad(0.157518f, asfloat(v59), asfloat(v55))); // 11954
                v54 = asuint(mad(0.157518f, asfloat(v51), asfloat(v54))); // 1195c
                v51 = asuint(mad(-0.25881943f, asfloat(v52), (-asfloat(v58)))); // 11964
                v58 = v35; // 11970
                v57 = asuint(mad(0.25881943f, asfloat(v53), (-asfloat(v60)))); // 11974
                v59 = v38; // 11980
                v60 = asuint((0.70710677f * asfloat(v52))); // 11984
                v61 = asuint((0.70710677f * asfloat(v53))); // 1198c
                v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // 11994
                v58 = asuint(mad(0.22963966f, asfloat(v51), asfloat(v58))); // 119a0
                v59 = asuint(mad(0.22963966f, asfloat(v57), asfloat(v59))); // 119a8
                v60 = asuint(mad(0.7071068f, asfloat(v46), asfloat(v60))); // 119b0
                v55 = v35; // 119b8
                v51 = asuint(mad(0.7071068f, asfloat(v47), (-asfloat(v61)))); // 119bc
                v57 = v38; // 119c8
                v61 = asuint((0.2588195f * asfloat(v46))); // 119cc
                v62 = asuint((0.2588195f * asfloat(v47))); // 119d4
                v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v59)), 0.0f).x); // 119dc
                v55 = asuint(mad(0.31029314f, asfloat(v60), asfloat(v55))); // 119e8
                v57 = asuint(mad(0.31029314f, asfloat(v51), asfloat(v57))); // 119f0
                v51 = asuint(mad(-0.9659257f, asfloat(v52), (-asfloat(v61)))); // 119f8
                v60 = v35; // 11a04
                v59 = asuint(mad(0.9659257f, asfloat(v53), (-asfloat(v62)))); // 11a08
                v61 = v38; // 11a14
                v62 = asuint((0.25881726f * asfloat(v46))); // 11a18
                v63 = asuint((0.25881726f * asfloat(v47))); // 11a20
                v64 = asuint((0.70710707f * asfloat(v53))); // 11a28
                v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v55), asfloat(v57)), 0.0f).x); // 11a30
                v60 = asuint(mad(0.3986559f, asfloat(v51), asfloat(v60))); // 11a3c
                v61 = asuint(mad(0.3986559f, asfloat(v59), asfloat(v61))); // 11a44
                v51 = asuint(mad(0.9659263f, asfloat(v52), (-asfloat(v62)))); // 11a4c
                v59 = v35; // 11a58
                v57 = asuint(mad(-0.9659263f, asfloat(v53), (-asfloat(v63)))); // 11a5c
                v62 = v38; // 11a68
                v63 = asuint((0.70710707f * asfloat(v52))); // 11a6c
                v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 11a74
                v59 = asuint(mad(0.49410588f, asfloat(v51), asfloat(v59))); // 11a80
                v64 = asuint(mad(0.70710653f, asfloat(v47), asfloat(v64))); // 11a88
                v62 = asuint(mad(0.49410588f, asfloat(v57), asfloat(v62))); // 11a90
                v61 = v38; // 11a98
                v51 = asuint(mad(0.70710653f, asfloat(v46), (-asfloat(v63)))); // 11a9c
                v57 = v35; // 11aa8
                v63 = asuint((0.96592563f * asfloat(v46))); // 11aac
                v65 = asuint((0.96592563f * asfloat(v47))); // 11ab4
                v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v62)), 0.0f).x); // 11abc
                v61 = asuint(mad(0.5961513f, asfloat(v64), asfloat(v61))); // 11ac8
                v57 = asuint(mad(0.5961513f, asfloat(v51), asfloat(v57))); // 11ad0
                v51 = asuint(mad(0.25881982f, asfloat(v52), (-asfloat(v63)))); // 11ad8
                v63 = v35; // 11ae4
                v62 = asuint(mad(-0.25881982f, asfloat(v53), (-asfloat(v65)))); // 11ae8
                v64 = v38; // 11af4
                v65 = asuint((0.258816f * asfloat(v52))); // 11af8
                v66 = asuint((0.258816f * asfloat(v53))); // 11b00
                v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v61)), 0.0f).x); // 11b08
                v63 = asuint(mad(0.7043906f, asfloat(v51), asfloat(v63))); // 11b14
                v64 = asuint(mad(0.7043906f, asfloat(v62), asfloat(v64))); // 11b1c
                v65 = asuint(mad(0.96592665f, asfloat(v46), asfloat(v65))); // 11b24
                v61 = v35; // 11b2c
                v51 = asuint(mad(0.96592665f, asfloat(v47), (-asfloat(v66)))); // 11b30
                v62 = v38; // 11b3c
                v66 = asuint((0.70710796f * asfloat(v46))); // 11b40
                v67 = asuint((0.70710796f * asfloat(v47))); // 11b48
                v63 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v64)), 0.0f).x); // 11b50
                v61 = asuint(mad(0.8184876f, asfloat(v65), asfloat(v61))); // 11b5c
                v62 = asuint(mad(0.8184876f, asfloat(v51), asfloat(v62))); // 11b64
                v51 = asuint(mad(-0.70710564f, asfloat(v52), (-asfloat(v66)))); // 11b6c
                v64 = asuint(mad(0.70710564f, asfloat(v53), (-asfloat(v67)))); // 11b78
                v65 = v35; // 11b84
                v66 = v38; // 11b88
                v52 = asuint((0.96592575f * asfloat(v52))); // 11b8c
                v53 = asuint((0.96592575f * asfloat(v53))); // 11b94
                v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // 11b9c
                v65 = asuint(mad(0.9381556f, asfloat(v51), asfloat(v65))); // 11ba8
                v66 = asuint(mad(0.9381556f, asfloat(v64), asfloat(v66))); // 11bb0
                v52 = asuint(mad(0.25881922f, asfloat(v46), asfloat(v52))); // 11bb8
                v46 = asuint(mad(0.25881922f, asfloat(v47), (-asfloat(v53)))); // 11bc0
                v47 = v35; // 11bcc
                v51 = v38; // 11bd0
                v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 11bd4
                v62 = v39; // 11be0
                v64 = v39; // 11be4
                v47 = asuint(mad(1.0631465f, asfloat(v52), asfloat(v47))); // 11be8
                v51 = asuint(mad(1.0631465f, asfloat(v46), asfloat(v51))); // 11bf0
                v52 = v39; // 11bf8
                v65 = v39; // 11bfc
                v66 = v39; // 11c00
                v67 = v39; // 11c04
                v46 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v51)), 0.0f).x); // 11c08
                v47 = asuint((mad(asfloat(v43), 0.5f, 0.5f) * 2.0f)); // 11c14
                v51 = v39; // 11c1c
                v68 = v39; // 11c20
                v69 = v39; // 11c24
                v70 = v39; // 11c28
                v47 = asuint((asfloat(v44) * asfloat(v47))); // 11c2c
                v72 = v39; // 11c30
                v50 = asuint((0.00032552084f * asfloat(v50))); // 11c34
                v47 = asuint((asfloat(v47) * asfloat(v41))); // 11c3c
                v50 = m8 ? 0x3a800000u : v50; // 11c40
                v51 = asuint(mad(-0.044194173f, asfloat(v47), asfloat(v51))); // 11c4c
                v52 = asuint(mad(-0.095090725f, asfloat(v47), asfloat(v52))); // 11c54
                v62 = asuint(mad(-0.157518f, asfloat(v47), asfloat(v62))); // 11c5c
                v64 = asuint(mad(-0.22963966f, asfloat(v47), asfloat(v64))); // 11c64
                v65 = asuint(mad(-0.31029314f, asfloat(v47), asfloat(v65))); // 11c6c
                v66 = asuint(mad(-0.3986559f, asfloat(v47), asfloat(v66))); // 11c74
                v67 = asuint(mad(-0.49410588f, asfloat(v47), asfloat(v67))); // 11c7c
                v68 = asuint(mad(-0.5961513f, asfloat(v47), asfloat(v68))); // 11c84
                v69 = asuint(mad(-0.7043906f, asfloat(v47), asfloat(v69))); // 11c8c
                v70 = asuint(mad(-0.9381556f, asfloat(v47), asfloat(v70))); // 11c94
                v72 = asuint(mad(-1.0631465f, asfloat(v47), asfloat(v72))); // 11c9c
                m20 = (asfloat(v51) > asfloat(v48)); // 11ca8
                v51 = v39; // 11cb0
                v51 = asuint(mad(-0.8184876f, asfloat(v47), asfloat(v51))); // 11cb4
                m12 = (asfloat(v52) > asfloat(v56)); // 11cc0
                v52 = m20 ? 0x3f74afb1u : 0x0u; // 11cc8
                v48 = asuint((asfloat(v52) * asfloat(v48))); // 11cd4
                vcc = (asfloat(v62) > asfloat(v54)); // 11cdc
                v62 = m12 ? 0x3f67a822u : 0x0u; // 11ce0
                v71 = asuint((asfloat(v62) + asfloat(v52))); // 11cec
                v48 = asuint(mad(asfloat(v62), asfloat(v56), asfloat(v48))); // 11cf0
                m14 = (asfloat(v64) > asfloat(v58)); // 11cf8
                v64 = vcc ? 0x3f57ace6u : 0x0u; // 11d00
                v71 = asuint((asfloat(v71) + asfloat(v64))); // 11d0c
                v48 = asuint(mad(asfloat(v64), asfloat(v54), asfloat(v48))); // 11d10
                m16 = (asfloat(v65) > asfloat(v55)); // 11d18
                v65 = m14 ? 0x3f453656u : 0x0u; // 11d20
                v52 = asuint((asfloat(v71) + asfloat(v65))); // 11d2c
                v48 = asuint(mad(asfloat(v65), asfloat(v58), asfloat(v48))); // 11d30
                m18 = (asfloat(v66) > asfloat(v60)); // 11d38
                v66 = m16 ? 0x3f3090a1u : 0x0u; // 11d40
                v52 = asuint((asfloat(v52) + asfloat(v66))); // 11d4c
                v48 = asuint(mad(asfloat(v66), asfloat(v55), asfloat(v48))); // 11d50
                m22 = (asfloat(v67) > asfloat(v59)); // 11d58
                v67 = m18 ? 0x3f19f1b0u : 0x0u; // 11d60
                v56 = m22 ? 0x3f018247u : 0x0u; // 11d6c
                v52 = asuint((asfloat(v52) + asfloat(v67))); // 11d78
                v48 = asuint(mad(asfloat(v67), asfloat(v60), asfloat(v48))); // 11d7c
                m24 = (asfloat(v68) > asfloat(v57)); // 11d84
                v52 = asuint((asfloat(v52) + asfloat(v56))); // 11d8c
                v48 = asuint(mad(asfloat(v56), asfloat(v59), asfloat(v48))); // 11d90
                v54 = m24 ? 0x3ecec542u : 0x0u; // 11d94
                m26 = (asfloat(v69) > asfloat(v63)); // 11da4
                v52 = asuint((asfloat(v52) + asfloat(v54))); // 11dac
                v48 = asuint(mad(asfloat(v54), asfloat(v57), asfloat(v48))); // 11db0
                m28 = (asfloat(v51) > asfloat(v61)); // 11db8
                v51 = m26 ? 0x3e975a1eu : 0x0u; // 11dc0
                v47 = m28 ? 0x3e39de64u : 0x0u; // 11dcc
                v52 = asuint((asfloat(v52) + asfloat(v51))); // 11dd8
                m30 = (asfloat(v70) > asfloat(v53)); // 11de0
                v48 = asuint(mad(asfloat(v51), asfloat(v63), asfloat(v48))); // 11de8
                v52 = asuint((asfloat(v52) + asfloat(v47))); // 11dec
                v55 = m30 ? 0x3d7d5090u : 0x0u; // 11df0
                v48 = asuint(mad(asfloat(v47), asfloat(v61), asfloat(v48))); // 11dfc
                m32 = (asfloat(v72) > asfloat(v46)); // 11e04
                v52 = asuint((asfloat(v52) + asfloat(v55))); // 11e0c
                v48 = asuint(mad(asfloat(v55), asfloat(v53), asfloat(v48))); // 11e10
                v56 = m32 ? 0xbd8152f0u : 0x0u; // 11e14
                v51 = asuint((asfloat(v52) + asfloat(v56))); // 11e20
                v48 = asuint(mad(asfloat(v56), asfloat(v46), asfloat(v48))); // 11e24
                v47 = asuint(max(0.00001f, asfloat(v51))); // 11e28
                m34 = lg(0.0f, asfloat(v51)); // 11e30
                v47 = asuint((1.0f / asfloat(v47))); // 11e38
                v46 = asuint(mad(asfloat(v47), (-asfloat(v48)), asfloat(v39))); // 11e3c
                v47 = asuint((1.0f / asfloat(v44))); // 11e44
                v46 = asuint((asfloat(v46) * asfloat(v45))); // 11e48
                v46 = m34 ? v46 : 0x0u; // 11e4c
                v46 = asuint(saturate(mul_leg(asfloat(v46), asfloat(v47)))); // 11e54
                v46 = asuint(max(0.03125f, asfloat(v46))); // 11e5c
                v47 = asuint((asfloat(v46) * asfloat(v46))); // 11e64
                v46 = asuint(saturate((3.0f * asfloat(v46)))); // 11e68
                v48 = asuint(min(0.0019531249f, asfloat(v47))); // 11e74
                v51 = asuint(min(0.009042246f, asfloat(v47))); // 11e7c
                v52 = asuint(min(0.02481192f, asfloat(v47))); // 11e84
                v53 = asuint(min(0.052734375f, asfloat(v47))); // 11e8c
                v46 = asuint((asfloat(v46) * asfloat(v43))); // 11e94
                v48 = asuint(saturate((-0.0009765625f + asfloat(v48)))); // 11e98
                v51 = asuint(saturate((-0.0019531249f + asfloat(v51)))); // 11ea4
                v52 = asuint(saturate((-0.009042246f + asfloat(v52)))); // 11eb0
                v53 = asuint(saturate((-0.02481192f + asfloat(v53)))); // 11ebc
                v48 = m20 ? 0x0u : v48; // 11ec8
                v51 = m12 ? 0x0u : v51; // 11ed0
                v52 = vcc ? 0x0u : v52; // 11ed8
                v53 = m14 ? 0x0u : v53; // 11ee0
                v48 = asuint((asfloat(v48) + asfloat(v50))); // 11ee8
                v50 = asuint(min(0.096281834f, asfloat(v47))); // 11eec
                v48 = asuint((asfloat(v48) + asfloat(v51))); // 11ef4
                v51 = asuint(min(0.15892652f, asfloat(v47))); // 11ef8
                v50 = asuint(saturate((-0.052734375f + asfloat(v50)))); // 11f00
                v48 = asuint((asfloat(v48) + asfloat(v52))); // 11f0c
                v52 = asuint(min(0.24414061f, asfloat(v47))); // 11f10
                v51 = asuint(saturate((-0.096281834f + asfloat(v51)))); // 11f18
                v50 = m16 ? 0x0u : v50; // 11f24
                v48 = asuint((asfloat(v48) + asfloat(v53))); // 11f2c
                v53 = asuint(min(0.35539636f, asfloat(v47))); // 11f30
                v52 = asuint(saturate((-0.15892652f + asfloat(v52)))); // 11f38
                v51 = m18 ? 0x0u : v51; // 11f44
                v48 = asuint((asfloat(v48) + asfloat(v50))); // 11f4c
                v50 = asuint(min(0.4961661f, asfloat(v47))); // 11f50
                v53 = asuint(saturate((-0.24414061f + asfloat(v53)))); // 11f58
                v52 = m22 ? 0x0u : v52; // 11f64
                v48 = asuint((asfloat(v48) + asfloat(v51))); // 11f6c
                v51 = asuint(min(0.66992193f, asfloat(v47))); // 11f70
                v50 = asuint(saturate((-0.35539636f + asfloat(v50)))); // 11f78
                v53 = m24 ? 0x0u : v53; // 11f84
                v48 = asuint((asfloat(v48) + asfloat(v52))); // 11f8c
                v52 = asuint(min(0.8801359f, asfloat(v47))); // 11f90
                v51 = asuint(saturate((-0.4961661f + asfloat(v51)))); // 11f98
                v50 = m26 ? 0x0u : v50; // 11fa4
                v48 = asuint((asfloat(v48) + asfloat(v53))); // 11fac
                v52 = asuint(saturate((-0.66992193f + asfloat(v52)))); // 11fb0
                v53 = asuint(min(1.1302804f, asfloat(v47))); // 11fbc
                v51 = m28 ? 0x0u : v51; // 11fc4
                v47 = asuint((1.0f / asfloat(v47))); // 11fcc
                v48 = asuint((asfloat(v48) + asfloat(v50))); // 11fd0
                v52 = m30 ? 0x0u : v52; // 11fd4
                v50 = asuint(saturate((-0.8801359f + asfloat(v53)))); // 11fdc
                v48 = asuint((asfloat(v48) + asfloat(v51))); // 11fe8
                v50 = m32 ? 0x0u : v50; // 11fec
                v48 = asuint((asfloat(v48) + asfloat(v52))); // 11ff4
                v48 = asuint((asfloat(v48) + asfloat(v50))); // 11ff8
                v47 = asuint(mul_leg(asfloat(v48), asfloat(v47))); // 11ffc
                v48 = asuint((asfloat(v47) * asfloat(v49))); // 12000
                v47 = m8 ? v48 : v47; // 12004
                v48 = asuint((asfloat(v47) * asfloat(v47))); // 1200c
                v47 = asuint(mad(asfloat(v47), -2.0f, 3.0f)); // 12010
                v47 = asuint(mad(asfloat(v48), asfloat(v47), (-asfloat(v48)))); // 1201c
                v48 = asuint(mad(asfloat(v46), asfloat(v47), asfloat(v48))); // 12024
            }
        }
        else
        {
            vcc = (2.0f > asfloat(v44)); // 11098
            m12 = (m10 || vcc); // 1109c
            vcc = m40; // 110a0
            v50 = m12 ? 0x1u : 0x0u; // 110a4
            if (vcc)
            {
                v48 = 0xffffffffu; // 110b0
                m12 = !m12; // 110b4
                m24 = true; // 110b8
                if (m12)
                {
                    s20 = 0x92u; // 110c8
                    s21 = 0xc00000u; // 110cc
                    s22 = 0x14000000u; // 110d4
                    s23 = 0x0u; // 110d8
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v35), asfloat(v38)), 0.0f); v48 = asuint(t.x); v49 = asuint(t.y); } // 110e0
                    v48 = asuint((asfloat(v39) - asfloat(v48))); // 110f0
                    v49 = asuint(mad(0.5f, asfloat(v42), asfloat(v49))); // 110f4
                    v48 = asuint((asfloat(v48) * asfloat(v45))); // 110f8
                    vcc = (asfloat(v39) > asfloat(v49)); // 110fc
                    m12 = !(2.0f < asfloat(v48)); // 11100
                    m12 = (m12 || vcc); // 11108
                    v48 = m12 ? 0xffffffffu : 0x0u; // 1110c
                }
                vcc = (0xffffffffu == v48); // 11118
                v50 = vcc ? 0x1u : 0x0u; // 1111c
            }
            v48 = asuint((0.25f * asfloat(v47))); // 1112c
            v49 = asuint((0.5f * asfloat(v46))); // 11134
            v51 = asuint((asfloat(v47) + asfloat(v47))); // 11138
            v53 = asuint((-0.125f * asfloat(v46))); // 1113c
            v54 = asuint((0.5f * asfloat(v47))); // 11144
            v48 = asuint(mad(asfloat(s51), asfloat(v48), asfloat(v38))); // 11148
            v49 = asuint(mad(asfloat(s51), asfloat(v49), asfloat(v38))); // 11150
            v51 = asuint(mad(asfloat(s50), asfloat(v51), asfloat(v35))); // 11158
            v52 = asuint(mad(asfloat(s50), (-asfloat(v46)), asfloat(v35))); // 11160
            s23 = 0x0u; // 11168
            s22 = 0x18500000u; // 1116c
            s21 = 0xc00000u; // 11174
            s20 = 0x3092u; // 1117c
            v54 = asuint(mad(asfloat(s50), asfloat(v54), asfloat(v35))); // 11180
            v53 = asuint(mad(asfloat(s51), asfloat(v53), asfloat(v38))); // 11188
            m28 = true; // 11190
            v48 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v52), asfloat(v48)), asfloat(v39))); // 11198
            v49 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v49)), asfloat(v39))); // 111a4
            v51 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v54), asfloat(v53)), asfloat(v39))); // 111b0
            v48 = asuint((asfloat(v49) + asfloat(v48))); // 111c0
            v49 = asuint((asfloat(v48) + asfloat(v51))); // 111c8
            v48 = asuint((0.33333334f * asfloat(v49))); // 111cc
            if (0x0u == v50)
            {
                vcc = (0.0001f <= asfloat(v48)); // 111dc
                v50 = 0x0u; // 111e4
                m12 = !m8; // 111e8
                m12 = (m12 || vcc); // 111ec
                m30 = true; // 111f0
                if (m12)
                {
                    v47 = asuint((asfloat(v44) * asfloat(v47))); // 111f8
                    v46 = asuint((asfloat(v44) * asfloat(v46))); // 111fc
                    v50 = v35; // 11208
                    v53 = v38; // 1120c
                    v51 = asuint((asfloat(s50) * asfloat(v47))); // 11210
                    v52 = asuint((asfloat(v46) * asfloat(v34))); // 11214
                    v46 = asuint((asfloat(s50) * asfloat(v46))); // 11218
                    v47 = asuint((asfloat(v47) * asfloat(v34))); // 1121c
                    v57 = v35; // 11220
                    v54 = asuint((0.9238795f * asfloat(v51))); // 11224
                    v55 = asuint((0.9238795f * asfloat(v52))); // 1122c
                    v56 = asuint((0.9238795f * asfloat(v46))); // 11234
                    s20 = 0x92u; // 1123c
                    s21 = 0xc00000u; // 11240
                    v54 = asuint(mad(0.38268343f, asfloat(v46), (-asfloat(v54)))); // 11248
                    v55 = asuint(mad(0.38268343f, asfloat(v47), asfloat(v55))); // 11254
                    s22 = 0x14000000u; // 1125c
                    s23 = 0x0u; // 11260
                    v58 = v38; // 11264
                    v50 = asuint(mad(0.081189886f, asfloat(v54), asfloat(v50))); // 11268
                    v54 = asuint((0.9238795f * asfloat(v47))); // 11270
                    v53 = asuint(mad(0.081189886f, asfloat(v55), asfloat(v53))); // 11278
                    v55 = asuint(mad(0.38268343f, asfloat(v51), (-asfloat(v56)))); // 11280
                    v56 = asuint((0.92387974f * asfloat(v46))); // 1128c
                    v60 = v35; // 11294
                    v54 = asuint(mad(-0.38268343f, asfloat(v52), (-asfloat(v54)))); // 11298
                    v50 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v50), asfloat(v53)), 0.0f).x); // 112a8
                    v53 = v38; // 112b4
                    v57 = asuint(mad(0.17469282f, asfloat(v55), asfloat(v57))); // 112b8
                    v55 = v56; // 112c0
                    v61 = v38; // 112c4
                    v62 = v35; // 112c8
                    v53 = asuint(mad(0.17469282f, asfloat(v54), asfloat(v53))); // 112cc
                    v54 = v35; // 112d4
                    v55 = asuint(mad(0.38268298f, asfloat(v51), asfloat(v55))); // 112d8
                    v63 = v38; // 112e0
                    v64 = v38; // 112e4
                    v56 = asuint(mad(-0.38268295f, asfloat(v51), (-asfloat(v56)))); // 112e8
                    v49 = asuint((0.00032552084f * asfloat(v49))); // 112f4
                    v54 = asuint(mad(0.28937906f, asfloat(v55), asfloat(v54))); // 112fc
                    v55 = asuint((0.38268298f * asfloat(v52))); // 11304
                    v49 = m8 ? 0x3a800000u : v49; // 1130c
                    v55 = asuint(mad(0.92387974f, asfloat(v47), (-asfloat(v55)))); // 11318
                    v58 = asuint(mad(0.28937906f, asfloat(v55), asfloat(v58))); // 11324
                    v55 = asuint((0.3826839f * asfloat(v46))); // 1132c
                    v59 = asuint(mad(-0.9238793f, asfloat(v51), (-asfloat(v55)))); // 11334
                    v55 = asuint(mad(0.9238793f, asfloat(v51), asfloat(v55))); // 11340
                    v60 = asuint(mad(0.421875f, asfloat(v59), asfloat(v60))); // 11348
                    v59 = asuint((0.3826839f * asfloat(v47))); // 11350
                    v59 = asuint(mad(0.9238793f, asfloat(v52), (-asfloat(v59)))); // 11358
                    v61 = asuint(mad(0.421875f, asfloat(v59), asfloat(v61))); // 11364
                    v59 = asuint((0.38268384f * asfloat(v46))); // 1136c
                    v59 = asuint(mad(0.9238794f, asfloat(v51), (-asfloat(v59)))); // 11374
                    v62 = asuint(mad(0.5700449f, asfloat(v59), asfloat(v62))); // 11380
                    v59 = asuint((0.38268384f * asfloat(v47))); // 11388
                    v59 = asuint(mad(-0.9238794f, asfloat(v52), (-asfloat(v59)))); // 11390
                    v63 = asuint(mad(0.5700449f, asfloat(v59), asfloat(v63))); // 1139c
                    v59 = asuint((0.3826839f * asfloat(v51))); // 113a4
                    v51 = asuint((0.9238793f * asfloat(v52))); // 113ac
                    v46 = asuint(mad(0.9238793f, asfloat(v46), (-asfloat(v59)))); // 113b4
                    v59 = v35; // 113c0
                    v59 = asuint(mad(0.7323776f, asfloat(v46), asfloat(v59))); // 113c4
                    v46 = asuint((0.3826839f * asfloat(v52))); // 113cc
                    v46 = asuint(mad(0.9238793f, asfloat(v47), asfloat(v46))); // 113d4
                    v64 = asuint(mad(0.7323776f, asfloat(v46), asfloat(v64))); // 113dc
                    v46 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v53)), 0.0f).x); // 113e4
                    v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v58)), 0.0f).x); // 113f0
                    v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 113fc
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 11408
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v64)), 0.0f).x); // 11414
                    v59 = v35; // 11420
                    v60 = v38; // 11424
                    v61 = v39; // 11428
                    v62 = v39; // 1142c
                    v63 = v39; // 11430
                    v59 = asuint(mad(0.90773046f, asfloat(v56), asfloat(v59))); // 11434
                    v56 = asuint((0.92387974f * asfloat(v47))); // 1143c
                    v47 = asuint(mad(0.3826839f, asfloat(v47), (-asfloat(v51)))); // 11444
                    v51 = v35; // 11450
                    v64 = v39; // 11454
                    v56 = asuint(mad(0.38268295f, asfloat(v52), (-asfloat(v56)))); // 11458
                    v52 = v38; // 11464
                    v51 = asuint(mad(1.0952f, asfloat(v55), asfloat(v51))); // 11468
                    v55 = v39; // 11470
                    v60 = asuint(mad(0.90773046f, asfloat(v56), asfloat(v60))); // 11474
                    v52 = asuint(mad(1.0952f, asfloat(v47), asfloat(v52))); // 1147c
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v60)), 0.0f).x); // 11484
                    v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v52)), 0.0f).x); // 11490
                    v51 = asuint((mad(asfloat(v43), 0.5f, 0.5f) * 2.0f)); // 1149c
                    v52 = v39; // 114a4
                    v59 = v39; // 114a8
                    v60 = v39; // 114ac
                    v51 = asuint((asfloat(v44) * asfloat(v51))); // 114b0
                    v51 = asuint((asfloat(v51) * asfloat(v41))); // 114b4
                    v52 = asuint(mad(-0.081189886f, asfloat(v51), asfloat(v52))); // 114b8
                    v55 = asuint(mad(-0.17469282f, asfloat(v51), asfloat(v55))); // 114c0
                    v59 = asuint(mad(-0.28937906f, asfloat(v51), asfloat(v59))); // 114c8
                    v60 = asuint(mad(-0.421875f, asfloat(v51), asfloat(v60))); // 114d0
                    v61 = asuint(mad(-0.5700449f, asfloat(v51), asfloat(v61))); // 114d8
                    v62 = asuint(mad(-0.7323776f, asfloat(v51), asfloat(v62))); // 114e0
                    v63 = asuint(mad(-0.90773046f, asfloat(v51), asfloat(v63))); // 114e8
                    v64 = asuint(mad(-1.0952f, asfloat(v51), asfloat(v64))); // 114f0
                    m24 = (asfloat(v52) > asfloat(v50)); // 114fc
                    v51 = m24 ? 0x3f6b3724u : 0x0u; // 11504
                    v50 = asuint((asfloat(v51) * asfloat(v50))); // 11510
                    m20 = (asfloat(v55) > asfloat(v46)); // 11518
                    m22 = (asfloat(v59) > asfloat(v53)); // 11524
                    m14 = (asfloat(v60) > asfloat(v54)); // 11530
                    m12 = (asfloat(v61) > asfloat(v57)); // 1153c
                    vcc = (asfloat(v62) > asfloat(v58)); // 11548
                    v52 = m20 ? 0x3f534755u : 0x0u; // 1154c
                    v50 = asuint(mad(asfloat(v52), asfloat(v46), asfloat(v50))); // 11558
                    v46 = asuint((asfloat(v52) + asfloat(v51))); // 1155c
                    v51 = m22 ? 0x3f35eb41u : 0x0u; // 11560
                    v52 = m12 ? 0x3edc2314u : 0x0u; // 1156c
                    v50 = asuint(mad(asfloat(v51), asfloat(v53), asfloat(v50))); // 11578
                    v46 = asuint((asfloat(v46) + asfloat(v51))); // 1157c
                    v51 = m14 ? 0x3f140000u : 0x0u; // 11580
                    v53 = vcc ? 0x3e8905ceu : 0x0u; // 1158c
                    v46 = asuint((asfloat(v46) + asfloat(v51))); // 11598
                    v50 = asuint(mad(asfloat(v51), asfloat(v54), asfloat(v50))); // 1159c
                    m16 = (asfloat(v63) > asfloat(v56)); // 115a4
                    m18 = (asfloat(v64) > asfloat(v47)); // 115b0
                    v46 = asuint((asfloat(v46) + asfloat(v52))); // 115b8
                    v50 = asuint(mad(asfloat(v52), asfloat(v57), asfloat(v50))); // 115bc
                    v51 = m16 ? 0x3dbcf7d0u : 0x0u; // 115c0
                    v54 = m18 ? 0xbdc2f830u : 0x0u; // 115cc
                    v46 = asuint((asfloat(v46) + asfloat(v53))); // 115d8
                    v50 = asuint(mad(asfloat(v53), asfloat(v58), asfloat(v50))); // 115dc
                    v46 = asuint((asfloat(v46) + asfloat(v51))); // 115e0
                    v50 = asuint(mad(asfloat(v51), asfloat(v56), asfloat(v50))); // 115e4
                    v46 = asuint((asfloat(v46) + asfloat(v54))); // 115e8
                    v50 = asuint(mad(asfloat(v54), asfloat(v47), asfloat(v50))); // 115ec
                    v52 = asuint(max(0.00001f, asfloat(v46))); // 115f0
                    m26 = lg(0.0f, asfloat(v46)); // 115f8
                    v51 = asuint((1.0f / asfloat(v52))); // 11600
                    v47 = asuint(mad(asfloat(v51), (-asfloat(v50)), asfloat(v39))); // 11604
                    v50 = asuint((1.0f / asfloat(v44))); // 1160c
                    v47 = asuint((asfloat(v47) * asfloat(v45))); // 11610
                    v46 = m26 ? v47 : 0x0u; // 11614
                    v46 = asuint(saturate(mul_leg(asfloat(v46), asfloat(v50)))); // 1161c
                    v46 = asuint(max(0.03125f, asfloat(v46))); // 11624
                    v47 = asuint((asfloat(v46) * asfloat(v46))); // 1162c
                    v46 = asuint(saturate((3.0f * asfloat(v46)))); // 11630
                    v50 = asuint(min(0.0065917973f, asfloat(v47))); // 1163c
                    v51 = asuint(min(0.030517584f, asfloat(v47))); // 11644
                    v52 = asuint(min(0.08374024f, asfloat(v47))); // 1164c
                    v53 = asuint(min(0.17797852f, asfloat(v47))); // 11654
                    v46 = asuint((asfloat(v46) * asfloat(v43))); // 1165c
                    v50 = asuint(saturate((-0.0009765625f + asfloat(v50)))); // 11660
                    v51 = asuint(saturate((-0.0065917973f + asfloat(v51)))); // 1166c
                    v52 = asuint(saturate((-0.030517584f + asfloat(v52)))); // 11678
                    v53 = asuint(saturate((-0.08374024f + asfloat(v53)))); // 11684
                    v50 = m24 ? 0x0u : v50; // 11690
                    v51 = m20 ? 0x0u : v51; // 11698
                    v52 = m22 ? 0x0u : v52; // 116a0
                    v53 = m14 ? 0x0u : v53; // 116a8
                    v49 = asuint((asfloat(v50) + asfloat(v49))); // 116b0
                    v50 = asuint(min(0.32495117f, asfloat(v47))); // 116b4
                    v49 = asuint((asfloat(v49) + asfloat(v51))); // 116bc
                    v51 = asuint(min(0.53637695f, asfloat(v47))); // 116c0
                    v50 = asuint(saturate((-0.17797852f + asfloat(v50)))); // 116c8
                    v49 = asuint((asfloat(v49) + asfloat(v52))); // 116d4
                    v52 = asuint(min(0.8239746f, asfloat(v47))); // 116d8
                    v51 = asuint(saturate((-0.32495117f + asfloat(v51)))); // 116e0
                    v50 = m12 ? 0x0u : v50; // 116ec
                    v49 = asuint((asfloat(v49) + asfloat(v53))); // 116f4
                    v52 = asuint(saturate((-0.53637695f + asfloat(v52)))); // 116f8
                    v53 = asuint(min(1.1994629f, asfloat(v47))); // 11704
                    v51 = vcc ? 0x0u : v51; // 1170c
                    v47 = asuint((1.0f / asfloat(v47))); // 11714
                    v49 = asuint((asfloat(v49) + asfloat(v50))); // 11718
                    v52 = m16 ? 0x0u : v52; // 1171c
                    v50 = asuint(saturate((-0.8239746f + asfloat(v53)))); // 11724
                    v49 = asuint((asfloat(v49) + asfloat(v51))); // 11730
                    v50 = m18 ? 0x0u : v50; // 11734
                    v49 = asuint((asfloat(v49) + asfloat(v52))); // 1173c
                    v49 = asuint((asfloat(v49) + asfloat(v50))); // 11740
                    v47 = asuint(mul_leg(asfloat(v49), asfloat(v47))); // 11744
                    v48 = asuint((asfloat(v47) * asfloat(v48))); // 11748
                    v47 = m8 ? v48 : v47; // 1174c
                    v50 = asuint((asfloat(v47) * asfloat(v47))); // 11754
                    v47 = asuint(mad(asfloat(v47), -2.0f, 3.0f)); // 11758
                    v47 = asuint(mad(asfloat(v50), asfloat(v47), (-asfloat(v50)))); // 11764
                    v50 = asuint(mad(asfloat(v46), asfloat(v47), asfloat(v50))); // 1176c
                }
                v48 = v50; // 11774
            }
        }
        v46 = v48; // 12034
    }
    // 12040: whether every lane of the console wave holds the same v48 (a NaN is unlike everything)
    if (g21f)
    {
        float x = asfloat(v48);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[15u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[16u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g21f) scc = wave_words[15u + own * WORDS] != wave_words[16u + own * WORDS];
    if (g21f)
    {
        if (scc)
        {
            v40 = 0x1u ^ v40; // 12050
            v46 = 0x0u; // 12054
            vcc = (2.0f > asfloat(v44)); // 12058
            m10 = (m10 || vcc); // 1205c
            vcc = m40; // 12060
            v47 = m10 ? 0x1u : 0x0u; // 12064
            v36 = asuint(tex_array(e_0_5e0).Load(int4(int3(v40, v36, v46), 0)).x); // 12070
            v36 = asuint((asfloat(v36) + asfloat(v37))); // 12080
            v36 = asuint(fract(asfloat(v36))); // 12084
            v37 = asuint(trunc(asfloat(v36))); // 12088
            v36 = asuint((asfloat(v36) - asfloat(v37))); // 1208c
            v37 = asuint(sin_turns(asfloat(v36))); // 12090
            v40 = asuint(cos_turns(asfloat(v36))); // 12094
            if (vcc)
            {
                v36 = 0xffffffffu; // 1209c
                m10 = !m10; // 120a0
                m24 = true; // 120a4
                if (m10)
                {
                    s20 = 0x92u; // 120b4
                    s21 = 0xc00000u; // 120b8
                    s22 = 0x14000000u; // 120c0
                    s23 = 0x0u; // 120c4
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v35), asfloat(v38)), 0.0f); v46 = asuint(t.x); v47 = asuint(t.y); } // 120cc
                    v36 = asuint((asfloat(v39) - asfloat(v46))); // 120dc
                    v42 = asuint(mad(0.5f, asfloat(v42), asfloat(v47))); // 120e0
                    v36 = asuint((asfloat(v36) * asfloat(v45))); // 120e8
                    vcc = (asfloat(v39) > asfloat(v42)); // 120ec
                    m10 = !(2.0f < asfloat(v36)); // 120f0
                    m10 = (m10 || vcc); // 120f8
                    v36 = m10 ? 0xffffffffu : 0x0u; // 120fc
                }
                vcc = (0xffffffffu == v36); // 12108
                v47 = vcc ? 0x1u : 0x0u; // 1210c
            }
            v36 = asuint((asfloat(s51) * 0.5f)); // 1211c
            v42 = asuint((asfloat(s50) + asfloat(s50))); // 12124
            v50 = asuint((-0.125f * asfloat(s51))); // 1212c
            v51 = asuint((asfloat(s50) * 0.5f)); // 12138
            v46 = asuint(mad(asfloat(v34), asfloat(v37), asfloat(v38))); // 12140
            v36 = asuint(mad(asfloat(v36), asfloat(v40), asfloat(v38))); // 12148
            v42 = asuint(mad(asfloat(v42), asfloat(v37), asfloat(v35))); // 12150
            v49 = asuint(mad(asfloat(v40), (-asfloat(s50)), asfloat(v35))); // 12158
            s23 = 0x0u; // 12160
            s22 = 0x18500000u; // 12164
            s21 = 0xc00000u; // 1216c
            s20 = 0x3092u; // 12174
            v51 = asuint(mad(asfloat(v51), asfloat(v37), asfloat(v35))); // 12178
            v50 = asuint(mad(asfloat(v50), asfloat(v40), asfloat(v38))); // 12180
            m26 = true; // 12188
            v46 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v49), asfloat(v46)), asfloat(v39))); // 12190
            v36 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v42), asfloat(v36)), asfloat(v39))); // 1219c
            v42 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v50)), asfloat(v39))); // 121a8
            v36 = asuint((asfloat(v36) + asfloat(v46))); // 121b8
            v36 = asuint((asfloat(v36) + asfloat(v42))); // 121c0
            v46 = asuint((0.33333334f * asfloat(v36))); // 121c4
            if (0x0u == v47)
            {
                vcc = (0.0001f <= asfloat(v46)); // 121d4
                v42 = 0x0u; // 121dc
                m10 = !m8; // 121e0
                m10 = (m10 || vcc); // 121e4
                m28 = true; // 121e8
                if (m10)
                {
                    v37 = asuint((asfloat(v37) * asfloat(v44))); // 121f0
                    v40 = asuint((asfloat(v40) * asfloat(v44))); // 121f4
                    v42 = v35; // 12200
                    v47 = v38; // 12204
                    v49 = asuint((asfloat(s50) * asfloat(v37))); // 12208
                    v37 = asuint((asfloat(v37) * asfloat(v34))); // 1220c
                    v50 = asuint((asfloat(s50) * asfloat(v40))); // 12210
                    v34 = asuint((asfloat(v40) * asfloat(v34))); // 12214
                    s20 = 0x92u; // 12218
                    v40 = asuint((0.9238795f * asfloat(v49))); // 1221c
                    v51 = asuint((0.38268343f * asfloat(v37))); // 12224
                    v52 = asuint((0.9238795f * asfloat(v50))); // 1222c
                    v53 = asuint((0.9238795f * asfloat(v37))); // 12234
                    v54 = asuint((0.92387974f * asfloat(v50))); // 1223c
                    v40 = asuint(mad(0.38268343f, asfloat(v50), (-asfloat(v40)))); // 12244
                    v51 = asuint(mad(0.9238795f, asfloat(v34), asfloat(v51))); // 12250
                    v52 = asuint(mad(0.38268343f, asfloat(v49), (-asfloat(v52)))); // 12258
                    v53 = asuint(mad(-0.38268343f, asfloat(v34), (-asfloat(v53)))); // 12264
                    s21 = 0xc00000u; // 12270
                    v42 = asuint(mad(0.081189886f, asfloat(v40), asfloat(v42))); // 12278
                    v40 = v35; // 12280
                    v47 = asuint(mad(0.081189886f, asfloat(v51), asfloat(v47))); // 12284
                    v51 = v38; // 1228c
                    s22 = 0x14000000u; // 12290
                    s23 = 0x0u; // 12294
                    v40 = asuint(mad(0.17469282f, asfloat(v52), asfloat(v40))); // 12298
                    v52 = v54; // 122a0
                    v51 = asuint(mad(0.17469282f, asfloat(v53), asfloat(v51))); // 122a4
                    v53 = asuint((0.38268298f * asfloat(v34))); // 122ac
                    v42 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v42), asfloat(v47)), 0.0f).x); // 122b8
                    v55 = asuint((0.3826839f * asfloat(v50))); // 122c4
                    v52 = asuint(mad(0.38268298f, asfloat(v49), asfloat(v52))); // 122cc
                    v40 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v40), asfloat(v51)), 0.0f).x); // 122d4
                    v51 = v35; // 122e0
                    v47 = asuint(mad(0.92387974f, asfloat(v37), (-asfloat(v53)))); // 122e4
                    v53 = v38; // 122f0
                    v57 = asuint((0.3826839f * asfloat(v37))); // 122f4
                    v58 = v38; // 122fc
                    v51 = asuint(mad(0.28937906f, asfloat(v52), asfloat(v51))); // 12300
                    v52 = v35; // 12308
                    v53 = asuint(mad(0.28937906f, asfloat(v47), asfloat(v53))); // 1230c
                    v47 = asuint(mad(-0.9238793f, asfloat(v49), (-asfloat(v55)))); // 12314
                    v57 = asuint(mad(0.9238793f, asfloat(v34), (-asfloat(v57)))); // 12320
                    v59 = asuint((0.38268384f * asfloat(v50))); // 1232c
                    v60 = v35; // 12334
                    v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v53)), 0.0f).x); // 12338
                    v52 = asuint(mad(0.421875f, asfloat(v47), asfloat(v52))); // 12344
                    v47 = asuint((0.38268384f * asfloat(v37))); // 1234c
                    v58 = asuint(mad(0.421875f, asfloat(v57), asfloat(v58))); // 12354
                    v53 = asuint(mad(0.9238794f, asfloat(v49), (-asfloat(v59)))); // 1235c
                    v59 = asuint((0.9238793f * asfloat(v37))); // 12368
                    v57 = asuint((0.3826839f * asfloat(v49))); // 12370
                    v47 = asuint(mad(-0.9238794f, asfloat(v34), (-asfloat(v47)))); // 12378
                    v61 = v38; // 12384
                    v60 = asuint(mad(0.5700449f, asfloat(v53), asfloat(v60))); // 12388
                    v56 = asuint((0.92387974f * asfloat(v37))); // 12390
                    v50 = asuint(mad(0.9238793f, asfloat(v50), (-asfloat(v57)))); // 12398
                    v57 = v35; // 123a4
                    v61 = asuint(mad(0.5700449f, asfloat(v47), asfloat(v61))); // 123a8
                    v59 = asuint(mad(0.3826839f, asfloat(v34), asfloat(v59))); // 123b0
                    v62 = v38; // 123b8
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v58)), 0.0f).x); // 123bc
                    v57 = asuint(mad(0.7323776f, asfloat(v50), asfloat(v57))); // 123c8
                    v47 = asuint(mad(-0.38268295f, asfloat(v49), (-asfloat(v54)))); // 123d0
                    v53 = v35; // 123dc
                    v50 = asuint(mad(0.38268295f, asfloat(v34), (-asfloat(v56)))); // 123e0
                    v54 = v38; // 123ec
                    v34 = asuint((0.9238793f * asfloat(v34))); // 123f0
                    v62 = asuint(mad(0.7323776f, asfloat(v59), asfloat(v62))); // 123f8
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // 12400
                    v55 = asuint(mad(0.9238793f, asfloat(v49), asfloat(v55))); // 1240c
                    v53 = asuint(mad(0.90773046f, asfloat(v47), asfloat(v53))); // 12414
                    v54 = asuint(mad(0.90773046f, asfloat(v50), asfloat(v54))); // 1241c
                    v34 = asuint(mad(0.3826839f, asfloat(v37), (-asfloat(v34)))); // 12424
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v62)), 0.0f).x); // 12430
                    v35 = asuint(mad(1.0952f, asfloat(v55), asfloat(v35))); // 1243c
                    v47 = v39; // 12444
                    v37 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v54)), 0.0f).x); // 12448
                    v38 = asuint(mad(1.0952f, asfloat(v34), asfloat(v38))); // 12454
                    v49 = v39; // 1245c
                    v50 = v39; // 12460
                    v55 = v39; // 12464
                    v36 = asuint((0.00032552084f * asfloat(v36))); // 12468
                    v34 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v35), asfloat(v38)), 0.0f).x); // 12470
                    v35 = asuint((mad(asfloat(v43), 0.5f, 0.5f) * 2.0f)); // 1247c
                    v38 = v39; // 12484
                    v36 = m8 ? 0x3a800000u : v36; // 12488
                    v35 = asuint((asfloat(v44) * asfloat(v35))); // 12494
                    v35 = asuint((asfloat(v35) * asfloat(v41))); // 12498
                    v41 = v39; // 1249c
                    v38 = asuint(mad(-0.081189886f, asfloat(v35), asfloat(v38))); // 124a0
                    v41 = asuint(mad(-0.17469282f, asfloat(v35), asfloat(v41))); // 124a8
                    v47 = asuint(mad(-0.28937906f, asfloat(v35), asfloat(v47))); // 124b0
                    v49 = asuint(mad(-0.421875f, asfloat(v35), asfloat(v49))); // 124b8
                    v50 = asuint(mad(-0.5700449f, asfloat(v35), asfloat(v50))); // 124c0
                    v55 = asuint(mad(-1.0952f, asfloat(v35), asfloat(v55))); // 124c8
                    m12 = (asfloat(v38) > asfloat(v42)); // 124d4
                    v38 = v39; // 124dc
                    vcc = (asfloat(v41) > asfloat(v40)); // 124e4
                    v41 = m12 ? 0x3f6b3724u : 0x0u; // 124e8
                    v38 = asuint(mad(-0.7323776f, asfloat(v35), asfloat(v38))); // 124f4
                    v53 = vcc ? 0x3f534755u : 0x0u; // 124fc
                    m14 = (asfloat(v47) > asfloat(v51)); // 1250c
                    v47 = v39; // 12514
                    v54 = m14 ? 0x3f35eb41u : 0x0u; // 12518
                    v47 = asuint(mad(-0.90773046f, asfloat(v35), asfloat(v47))); // 12524
                    m10 = (asfloat(v49) > asfloat(v52)); // 12530
                    v49 = asuint((asfloat(v53) + asfloat(v41))); // 12538
                    v41 = asuint((asfloat(v41) * asfloat(v42))); // 1253c
                    v49 = asuint((asfloat(v49) + asfloat(v54))); // 12540
                    v41 = asuint(mad(asfloat(v53), asfloat(v40), asfloat(v41))); // 12544
                    m16 = (asfloat(v50) > asfloat(v56)); // 1254c
                    v50 = m10 ? 0x3f140000u : 0x0u; // 12554
                    v41 = asuint(mad(asfloat(v54), asfloat(v51), asfloat(v41))); // 12560
                    m18 = (asfloat(v38) > asfloat(v57)); // 12568
                    v38 = m16 ? 0x3edc2314u : 0x0u; // 12570
                    v42 = asuint((asfloat(v49) + asfloat(v50))); // 1257c
                    m20 = (asfloat(v47) > asfloat(v37)); // 12584
                    v41 = asuint(mad(asfloat(v50), asfloat(v52), asfloat(v41))); // 1258c
                    v35 = m18 ? 0x3e8905ceu : 0x0u; // 12590
                    v40 = asuint((asfloat(v42) + asfloat(v38))); // 1259c
                    v42 = m20 ? 0x3dbcf7d0u : 0x0u; // 125a0
                    m22 = (asfloat(v55) > asfloat(v34)); // 125b0
                    v41 = asuint(mad(asfloat(v38), asfloat(v56), asfloat(v41))); // 125b8
                    v40 = asuint((asfloat(v40) + asfloat(v35))); // 125bc
                    v47 = m22 ? 0xbdc2f830u : 0x0u; // 125c0
                    v41 = asuint(mad(asfloat(v35), asfloat(v57), asfloat(v41))); // 125cc
                    v40 = asuint((asfloat(v40) + asfloat(v42))); // 125d0
                    v41 = asuint(mad(asfloat(v42), asfloat(v37), asfloat(v41))); // 125d4
                    v38 = asuint((asfloat(v40) + asfloat(v47))); // 125d8
                    v41 = asuint(mad(asfloat(v47), asfloat(v34), asfloat(v41))); // 125dc
                    v34 = asuint((1.0f / asfloat(v44))); // 125e0
                    v35 = asuint(max(0.00001f, asfloat(v38))); // 125e4
                    m24 = lg(0.0f, asfloat(v38)); // 125ec
                    v35 = asuint((1.0f / asfloat(v35))); // 125f4
                    v39 = asuint(mad((-asfloat(v41)), asfloat(v35), asfloat(v39))); // 125f8
                    v35 = asuint((asfloat(v39) * asfloat(v45))); // 12600
                    v35 = m24 ? v35 : 0x0u; // 12604
                    v34 = asuint(saturate(mul_leg(asfloat(v35), asfloat(v34)))); // 1260c
                    v34 = asuint(max(0.03125f, asfloat(v34))); // 12614
                    v35 = asuint((asfloat(v34) * asfloat(v34))); // 1261c
                    v34 = asuint(saturate((3.0f * asfloat(v34)))); // 12620
                    v37 = asuint(min(0.0065917973f, asfloat(v35))); // 1262c
                    v38 = asuint(min(0.030517584f, asfloat(v35))); // 12634
                    v39 = asuint(min(0.08374024f, asfloat(v35))); // 1263c
                    v40 = asuint(min(0.17797852f, asfloat(v35))); // 12644
                    v34 = asuint((asfloat(v34) * asfloat(v43))); // 1264c
                    v37 = asuint(saturate((-0.0009765625f + asfloat(v37)))); // 12650
                    v38 = asuint(saturate((-0.0065917973f + asfloat(v38)))); // 1265c
                    v39 = asuint(saturate((-0.030517584f + asfloat(v39)))); // 12668
                    v40 = asuint(saturate((-0.08374024f + asfloat(v40)))); // 12674
                    v37 = m12 ? 0x0u : v37; // 12680
                    v38 = vcc ? 0x0u : v38; // 12688
                    v39 = m14 ? 0x0u : v39; // 12690
                    v40 = m10 ? 0x0u : v40; // 12698
                    v36 = asuint((asfloat(v37) + asfloat(v36))); // 126a0
                    v37 = asuint(min(0.32495117f, asfloat(v35))); // 126a4
                    v36 = asuint((asfloat(v36) + asfloat(v38))); // 126ac
                    v38 = asuint(min(0.53637695f, asfloat(v35))); // 126b0
                    v37 = asuint(saturate((-0.17797852f + asfloat(v37)))); // 126b8
                    v36 = asuint((asfloat(v36) + asfloat(v39))); // 126c4
                    v39 = asuint(min(0.8239746f, asfloat(v35))); // 126c8
                    v38 = asuint(saturate((-0.32495117f + asfloat(v38)))); // 126d0
                    v37 = m16 ? 0x0u : v37; // 126dc
                    v36 = asuint((asfloat(v36) + asfloat(v40))); // 126e4
                    v39 = asuint(saturate((-0.53637695f + asfloat(v39)))); // 126e8
                    v40 = asuint(min(1.1994629f, asfloat(v35))); // 126f4
                    v38 = m18 ? 0x0u : v38; // 126fc
                    v35 = asuint((1.0f / asfloat(v35))); // 12704
                    v36 = asuint((asfloat(v36) + asfloat(v37))); // 12708
                    v39 = m20 ? 0x0u : v39; // 1270c
                    v37 = asuint(saturate((-0.8239746f + asfloat(v40)))); // 12714
                    v36 = asuint((asfloat(v36) + asfloat(v38))); // 12720
                    v37 = m22 ? 0x0u : v37; // 12724
                    v36 = asuint((asfloat(v36) + asfloat(v39))); // 1272c
                    v36 = asuint((asfloat(v36) + asfloat(v37))); // 12730
                    v35 = asuint(mul_leg(asfloat(v36), asfloat(v35))); // 12734
                    v36 = asuint((asfloat(v35) * asfloat(v46))); // 12738
                    v35 = m8 ? v36 : v35; // 1273c
                    v42 = asuint((asfloat(v35) * asfloat(v35))); // 12744
                    v35 = asuint(mad(asfloat(v35), -2.0f, 3.0f)); // 12748
                    v35 = asuint(mad(asfloat(v42), asfloat(v35), (-asfloat(v42)))); // 12754
                    v42 = asuint(mad(asfloat(v34), asfloat(v35), asfloat(v42))); // 1275c
                }
                v46 = v42; // 12764
            }
        }
        v35 = 0x3f800000u; // 1276c
        v34 = 0x0u; // 12770
        vcc = m68; // 12774
        if (vcc)
        {
            v12 = asuint(min(min(asfloat(v12), asfloat(v13)), asfloat(v14))); // 1277c
            v13 = uint(int(asfloat(s59))); // 12784
            v12 = asuint(min(1.0f, asfloat(v12))); // 12788
            s8 = v13; // 1278c
            v13 = asuint(min(asfloat(v12), asfloat(v33))); // 12790
            scc = s8 == 0x3u; // 12794
            m8 = scc; // 12798
            v12 = m8 ? v12 : v13; // 1279c
            s8 = 0x41855556u; // 127a4
            v13 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -7.0f))); // 127ac
            v35 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -6.0f))); // 127b8
            v34 = asuint((asfloat(v13) * asfloat(v13))); // 127c4
        }
        v12 = asuint(saturate((asfloat(v34) + asfloat(v48)))); // 127c8
        v13 = asuint(saturate((asfloat(v34) + 1.0f))); // 127d0
        v14 = asuint(saturate((asfloat(v34) + asfloat(v46)))); // 127d8
        v39 = asuint((asfloat(v13) * asfloat(v12))); // 127e0
        v45 = asuint((asfloat(v14) * asfloat(v13))); // 127e4
    }
    if (g15f)
    {
        cnd = m2; // 127e8
        m2 = true; // 127e8
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 127fc
            v13 = asuint((asfloat(s9) * asfloat(v25))); // 12808
            v13 = asuint(mad(asfloat(s8), asfloat(v26), asfloat(v13))); // 1280c
            v13 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v13))); // 12810
            v12 = asuint(saturate((5.0f * asfloat(v13)))); // 12814
            v13 = asuint(mad(-2.0f, asfloat(v12), 3.0f)); // 12820
            v12 = asuint((asfloat(v12) * asfloat(v12))); // 12828
            v12 = asuint(saturate(mad((-asfloat(v12)), asfloat(v13), 1.0f))); // 1282c
            v39 = asuint((asfloat(v12) * asfloat(v39))); // 12834
            v45 = asuint((asfloat(v12) * asfloat(v45))); // 12838
        }
        vcc = (0.0001f < asfloat(v39)); // 12840
        m2 = (0.0001f < asfloat(v45)); // 12848
        v12 = asuint((asfloat(v39) * asfloat(v22))); // 12854
        v14 = asuint((asfloat(v45) * asfloat(v22))); // 12858
        vcc = (vcc || m2); // 1285c
        v13 = vcc ? v14 : v45; // 12860
        v22 = vcc ? v12 : v39; // 12864
        m2 = (0.0001f < asfloat(v13)); // 12868
        vcc = (0.0001f < asfloat(v22)); // 12874
        m2 = (vcc || m2); // 1287c
        m32 = true; // 12880
        g22t = m2;
    }
    if (g22t)
    {
        v12 = asuint((1.0f - asfloat(v35))); // 12888
        vcc = !m56; // 1288c
        if (vcc)
        {
            v14 = m66 ? 0x0u : v12; // 12894
            scc = s72 == 0x0u; // 1289c
            if (!scc)
            {
                v5 = utex(e_0_6e0).Load(int3(int2(v30, v5), 0)).x; // 12c2c
                v5 = asuint(float(v5 & 0xffu)); // 12c3c
                v5 = asuint((0.003921569f * asfloat(v5))); // 12c40
                v14 = asuint(saturate(mad(asfloat(v5), asfloat(v5), asfloat(v14)))); // 12c48
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 128b0
                v33 = s2 + v30; // 128bc
                v34 = s3 + v5; // 128c0
                m2 = true; // 128c4
                v33 = asuint(float(v33)); // 128c8
                v34 = asuint(float(v34)); // 128cc
                v33 = asuint((0.33333334f * asfloat(v33))); // 128d0
                v34 = asuint((0.33333334f * asfloat(v34))); // 128d8
                v35 = asuint(fract(asfloat(v33))); // 128e0
                vcc = (asfloat(v33) >= (-asfloat(v33))); // 128e4
                v33 = vcc ? v35 : asuint((-asfloat(v35))); // 128ec
                v35 = asuint(fract(asfloat(v34))); // 128f4
                vcc = (asfloat(v34) >= (-asfloat(v34))); // 128f8
                v33 = asuint((3.0f * asfloat(v33))); // 12900
                v34 = vcc ? v35 : asuint((-asfloat(v35))); // 12908
                v33 = asuint(mad(9.0f, asfloat(v34), asfloat(v33))); // 12910
                v33 = uint(int(asfloat(v33))); // 12918
                v33 = s88 + v33; // 1291c
                v34 = mul_hi(0x38e38e39u, v33); // 12920
                v34 = v34 >> (0x1u & 31u); // 1292c
                v34 = (v34 << (0x3u & 31u)) + v34; // 12930
                v34 = v33 - v34; // 12938
                v33 = 0x3f666666u; // 1293c
                if (0x0u != v34)
                {
                    v33 = (v34 << (0x2u & 31u)) + 0x1cu; // 12948
                    v33 = 0x1cu & v33; // 12950
                    v33 = (0x18476352u >> (v33 & 31u)) & 0xfu; // 12954
                    v33 = asuint(float(v33 & 0xffu)); // 12960
                    v33 = asuint((0.1f * asfloat(v33))); // 12964
                }
                v34 = asuint((0.5f * asfloat(v33))); // 12970
                v35 = asuint(float(v30)); // 12974
                v30 = v30 >> (0x1u & 31u); // 12988
                v34 = asuint(trunc(asfloat(v34))); // 1298c
                v37 = v35; // 12990
                v40 = v35; // 12994
                v33 = asuint(mad(asfloat(v33), 0.5f, (-asfloat(v34)))); // 12998
                v34 = asuint(float(v5)); // 129a0
                v5 = v5 >> (0x1u & 31u); // 129a4
                v36 = asuint(cos_turns(asfloat(v33))); // 129a8
                v39 = v34; // 129ac
                v38 = v34; // 129b0
                v33 = asuint(sin_turns(asfloat(v33))); // 129b4
                v39 = asuint(mad(1.05f, asfloat(v36), asfloat(v39))); // 129b8
                v37 = asuint(mad(-1.05f, asfloat(v36), asfloat(v37))); // 129c0
                v35 = asuint(mad(1.05f, asfloat(v36), asfloat(v35))); // 129c8
                v38 = asuint(mad(1.05f, asfloat(v33), asfloat(v38))); // 129d0
                v40 = asuint(mad(1.05f, asfloat(v33), asfloat(v40))); // 129d8
                v34 = asuint(mad(-1.05f, asfloat(v33), asfloat(v34))); // 129e0
                v33 = uint(asfloat(v37)); // 129e8
                v37 = uint(asfloat(v39)); // 129ec
                v36 = uint(asfloat(v38)); // 129f0
                v38 = uint(asfloat(v40)); // 129f4
                v35 = uint(asfloat(v35)); // 129f8
                v34 = uint(asfloat(v34)); // 129fc
                v37 = v37 >> (0x1u & 31u); // 12a00
                v36 = v36 >> (0x1u & 31u); // 12a04
                v38 = v38 >> (0x1u & 31u); // 12a08
                v33 = v33 >> (0x1u & 31u); // 12a0c
                v34 = v34 >> (0x1u & 31u); // 12a10
                v35 = v35 >> (0x1u & 31u); // 12a14
                v39 = asuint(tex(e_0_6a0).Load(int3(int2(v33, v36), 0)).x); // 12a1c
                v40 = asuint(tex(e_0_6a0).Load(int3(int2(v38, v37), 0)).x); // 12a28
                v41 = asuint(tex(e_0_6a0).Load(int3(int2(v35, v34), 0)).x); // 12a34
                v37 = utex(e_0_6e0).Load(int3(int2(v38, v37), 0)).x; // 12a40
                v38 = asuint(tex(e_0_6a0).Load(int3(int2(v33, v34), 0)).x); // 12a4c
                v36 = utex(e_0_6e0).Load(int3(int2(v33, v36), 0)).x; // 12a58
                v35 = utex(e_0_6e0).Load(int3(int2(v35, v34), 0)).x; // 12a64
                v33 = utex(e_0_6e0).Load(int3(int2(v33, v34), 0)).x; // 12a70
                v5 = utex(e_0_6e0).Load(int3(int2(v30, v5), 0)).x; // 12a7c
                v34 = asuint((1.0f / abs(asfloat(v39)))); // 12a8c
                v30 = asuint((1.0f / abs(asfloat(v40)))); // 12a98
                v40 = asuint(float(v37 & 0xffu)); // 12aa4
                v37 = (v37 >> 13u) & 0x1u; // 12aa8
                v42 = (v35 >> 13u) & 0x1u; // 12ab4
                v35 = asuint(float(v35 & 0xffu)); // 12abc
                v39 = asuint((1.0f / abs(asfloat(v41)))); // 12ac0
                v34 = asuint(mad((-abs(asfloat(v32))), asfloat(v34), 1.0f)); // 12ac8
                v41 = (v36 >> 13u) & 0x1u; // 12ad0
                v37 = asuint(float(v37 & 0xffu)); // 12ad8
                v43 = (v33 >> 13u) & 0x1u; // 12ae0
                v30 = asuint(mad((-abs(asfloat(v32))), asfloat(v30), 1.0f)); // 12ae8
                v38 = asuint((1.0f / abs(asfloat(v38)))); // 12af0
                m8 = (0.075f > abs(asfloat(v34))); // 12af8
                v34 = asuint((0.003921569f * asfloat(v40))); // 12b04
                v41 = asuint(float(v41 & 0xffu)); // 12b0c
                m2 = (0.075f > abs(asfloat(v30))); // 12b10
                v30 = asuint(float(v36 & 0xffu)); // 12b1c
                v36 = asuint(mad((-abs(asfloat(v32))), asfloat(v39), 1.0f)); // 12b20
                v39 = m8 ? 0x3f800000u : 0x0u; // 12b28
                v34 = asuint((asfloat(v34) * asfloat(v34))); // 12b30
                v40 = m2 ? 0x3f800000u : 0x0u; // 12b34
                v32 = asuint(mad((-abs(asfloat(v32))), asfloat(v38), 1.0f)); // 12b3c
                m2 = (0.075f > abs(asfloat(v36))); // 12b44
                v30 = asuint((0.003921569f * asfloat(v30))); // 12b50
                v37 = asuint((asfloat(v41) + asfloat(v37))); // 12b58
                v36 = asuint((asfloat(v39) + asfloat(v40))); // 12b5c
                v41 = asuint(float(v42 & 0xffu)); // 12b60
                v38 = m2 ? 0x3f800000u : 0x0u; // 12b64
                m2 = (0.075f > abs(asfloat(v32))); // 12b6c
                v32 = asuint(float(v33 & 0xffu)); // 12b78
                v33 = asuint((0.003921569f * asfloat(v35))); // 12b7c
                v34 = asuint((asfloat(v34) * asfloat(v40))); // 12b84
                v30 = asuint((asfloat(v30) * asfloat(v30))); // 12b88
                v35 = m2 ? 0x3f800000u : 0x0u; // 12b8c
                v36 = asuint((asfloat(v36) + asfloat(v38))); // 12b94
                v40 = v5 >> (0xdu & 31u); // 12b9c
                v42 = asuint(float(v43 & 0xffu)); // 12ba0
                v37 = asuint((asfloat(v37) + asfloat(v41))); // 12ba4
                v5 = asuint(float(v5 & 0xffu)); // 12ba8
                v32 = asuint((0.003921569f * asfloat(v32))); // 12bac
                v34 = asuint(mad(asfloat(v30), asfloat(v39), asfloat(v34))); // 12bb4
                v30 = asuint((asfloat(v36) + asfloat(v35))); // 12bb8
                v33 = asuint((asfloat(v33) * asfloat(v33))); // 12bbc
                v36 = 0x1u & v40; // 12bc0
                v37 = asuint((asfloat(v37) + asfloat(v42))); // 12bc4
                v5 = asuint((0.003921569f * asfloat(v5))); // 12bc8
                v32 = asuint((asfloat(v32) * asfloat(v32))); // 12bd0
                v34 = asuint(mad(asfloat(v33), asfloat(v38), asfloat(v34))); // 12bd4
                v39 = asuint((1.0f / asfloat(v30))); // 12bd8
                vcc = (0x1u == v36); // 12bdc
                m2 = (0.0f < asfloat(v37)); // 12be0
                v5 = asuint((asfloat(v5) * asfloat(v5))); // 12be8
                v34 = asuint(mad(asfloat(v32), asfloat(v35), asfloat(v34))); // 12bec
                vcc = (vcc || m2); // 12bf0
                m2 = (0.0f == asfloat(v30)); // 12bf4
                v5 = vcc ? 0x0u : v5; // 12bfc
                v32 = asuint(mul_leg(asfloat(v34), asfloat(v39))); // 12c04
                v5 = m2 ? v5 : v32; // 12c08
                v14 = asuint(saturate((asfloat(v5) + asfloat(v14)))); // 12c10
                v14 = vcc ? v5 : v14; // 12c18
            }
            v22 = asuint((asfloat(v14) * asfloat(v22))); // 12c50
            v13 = asuint((asfloat(v14) * asfloat(v13))); // 12c54
        }
        vcc = (0.0001f < asfloat(v22)); // 12c58
        m2 = (0.0001f < asfloat(v13)); // 12c60
        m2 = (vcc || m2); // 12c6c
        m34 = true; // 12c70
        g23t = m2;
    }
    if (g23t)
    {
        v5 = v27 >> (0x3u & 31u); // 12c88
        v13 = 0x3u & v27; // 12c8c
        v12 = asuint(saturate(mad(asfloat(v12), -2.0f, 1.0f))); // 12c90
        v14 = asuint((asfloat(v26) * asfloat(v16))); // 12c98
        v5 = 0x1u & v5; // 12c9c
        vcc = (0x1u == v13); // 12ca0
        m2 = (0.0f == asfloat(v12)); // 12ca4
        v13 = asuint((asfloat(v24) * asfloat(v16))); // 12cac
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 12cb4
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 12cbc
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 12cc4
        m8 = (0x1u == v5); // 12cd0
        v5 = asuint((asfloat(v25) * asfloat(v16))); // 12cd8
        m10 = (vcc || m8); // 12cdc
        vcc = (m10 && m2); // 12ce0
        v17 = asuint(mad(asfloat(s19), asfloat(v14), asfloat(v17))); // 12ce8
        v18 = asuint(mad(asfloat(s19), asfloat(v5), asfloat(v18))); // 12cec
        v19 = asuint(mad(asfloat(s19), asfloat(v13), asfloat(v19))); // 12cf0
        scc = s20 != 0x0u; // 12cf4
        m28 = scc; // 12cf8
        m10 = true; // 12cfc
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 12d10
            v5 = s15; // 12d1c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 12d34
            v5 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(s17))); // 12d40
        }
        v14 = s16; // 12d4c
        v13 = s18; // 12d50
        m10 = true; // 12d54
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 12d68
            v13 = s15; // 12d74
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 12d8c
            v13 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(v13))); // 12d98
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 12dac
        m10 = true; // 12db4
        if (vcc)
        {
            v30 = s18; // 12dc0
        }
        else
        {
            v30 = asuint(mad(asfloat(s17), asfloat(v12), asfloat(s16))); // 12dd0
        }
        m10 = true; // 12ddc
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 12df4
            v14 = s15; // 12e00
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 12e1c
            v14 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(v14))); // 12e28
        }
        m10 = !m2; // 12e30
        cnd = m10; // 12e34
        m10 = true; // 12e34
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 12e48
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 12e50
            v32 = asuint((asfloat(s17) - asfloat(s16))); // 12e5c
            v33 = asuint((asfloat(v16) - asfloat(s16))); // 12e64
            v34 = asuint((asfloat(s18) - asfloat(v30))); // 12e68
            v35 = asuint((asfloat(s19) - asfloat(v14))); // 12e6c
            v36 = asuint((asfloat(s15) - asfloat(v13))); // 12e70
            v32 = asuint((1.0f / asfloat(v32))); // 12e74
            v32 = asuint(saturate(mul_leg(asfloat(v33), asfloat(v32)))); // 12e78
            v33 = asuint(mad(-2.0f, asfloat(v32), 3.0f)); // 12e80
            v32 = asuint((asfloat(v32) * asfloat(v32))); // 12e88
            v32 = asuint((asfloat(v32) * asfloat(v33))); // 12e8c
            v30 = asuint(mad(asfloat(v32), asfloat(v34), asfloat(v30))); // 12e90
            v14 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v14))); // 12e94
            v13 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v13))); // 12e98
        }
        v32 = 0x3f666666u; // 12ea0
        m8 = !m8; // 12ea8
        m16 = true; // 12eb0
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 12ec4
            v32 = s8; // 12ed0
        }
        v27 = v27 >> (0x6u & 31u); // 12ed8
        v27 = 0x1u & v27; // 12edc
        m8 = (0x1u == v27); // 12ee0
        m8 = (m8 || vcc); // 12ee8
        m16 = true; // 12eec
        if (m8)
        {
            v27 = asuint((asfloat(v21) * asfloat(v25))); // 12ef4
            s8 = 0x3ba3d70au; // 12ef8
            v28 = asuint(mad(0.005f, asfloat(v6), asfloat(s8))); // 12f00
            v27 = asuint(mad(asfloat(v15), asfloat(v26), asfloat(v27))); // 12f0c
            v27 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v27))); // 12f10
            v27 = asuint((asfloat(v27) * asfloat(v27))); // 12f14
            v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // 12f18
            v27 = asuint((asfloat(v27) * asfloat(v28))); // 12f20
            v17 = asuint(mad(asfloat(v27), asfloat(v15), asfloat(v17))); // 12f24
            v18 = asuint(mad(asfloat(v27), asfloat(v21), asfloat(v18))); // 12f28
            v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // 12f2c
        }
        else
        {
            v27 = 0xc20u & v28; // 12f38
            m10 = (0x5u != v31); // 12f40
            m8 = (0x0u == v27); // 12f48
            m0 = (m0 && m8); // 12f50
            m0 = (m0 && m10); // 12f54
            cnd = m0; // 12f58
            m0 = true; // 12f58
            if (cnd)
            {
                v27 = asuint((asfloat(v21) * asfloat(v25))); // 12f5c
                s8 = 0x3ba3d70au; // 12f60
                v28 = asuint(mad(0.005f, asfloat(v6), asfloat(s8))); // 12f68
                v27 = asuint(mad(asfloat(v15), asfloat(v26), asfloat(v27))); // 12f74
                v27 = asuint(mad(asfloat(v29), asfloat(v24), asfloat(v27))); // 12f78
                v27 = asuint((asfloat(v27) * asfloat(v27))); // 12f7c
                v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // 12f80
                v27 = asuint((asfloat(v27) * asfloat(v28))); // 12f88
                v17 = asuint(mad(asfloat(v27), asfloat(v15), asfloat(v17))); // 12f8c
                v18 = asuint(mad(asfloat(v27), asfloat(v21), asfloat(v18))); // 12f90
                v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // 12f94
            }
            else
            {
                s8 = 0x3ba3d70au; // 12f60
            }
        }
        v15 = 0x3ecccccdu; // 12fa4
        v15 = vcc ? v15 : 0x40200000u; // 12fac
        v15 = asuint(max(asfloat(v16), asfloat(v15))); // 12fb4
        v15 = asuint((asfloat(v15) * asfloat(v14))); // 12fb8
        v14 = asuint(sqrt(asfloat(v13))); // 12fbc
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 12fc4
        cnd = m2; // 12fcc
        m2 = true; // 12fcc
        if (cnd)
        {
            v12 = 0x3e4ccccdu; // 12fd4
            v27 = s8; // 12fe0
            v12 = vcc ? v12 : 0x41000000u; // 12fe4
            v12 = asuint(min(asfloat(v12), asfloat(v15))); // 12fec
        }
        else
        {
            v13 = asuint(mad(0.65f, asfloat(v12), 1.0f)); // 12ff8
            s0 = s8 & 0xffffffefu; // 13008
            scc = s0 != 0u; // 13008
            v21 = s0; // 13010
            m0 = (asfloat(v12) > asfloat(v6)); // 13014
            v13 = asuint(mad(asfloat(v15), asfloat(v13), -8.0f)); // 1301c
            v27 = m0 ? v21 : s8; // 13024
            v12 = asuint(mad(asfloat(v13), asfloat(v12), 8.0f)); // 1302c
        }
        v13 = asuint((asfloat(s13) * asfloat(v25))); // 13038
        v25 = 0xfffffffdu + v31; // 1303c
        v15 = asuint((asfloat(s12) * asfloat(v12))); // 13040
        v21 = asuint((asfloat(s13) * asfloat(v12))); // 13044
        m8 = !vcc; // 1304c
        v13 = asuint(mad(asfloat(s12), asfloat(v26), asfloat(v13))); // 13050
        m0 = (0x1u < v25); // 13054
        v13 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v13))); // 1305c
        v24 = asuint((asfloat(s14) * asfloat(v12))); // 13060
        m0 = (m0 && m8); // 13064
        m2 = (asfloat(0x80000000u) > asfloat(v13)); // 13068
        v13 = 0x3c4ccccdu; // 13074
        v12 = m2 ? 0x3f800000u : 0x0u; // 1307c
        m8 = true; // 13084
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 13098
            v13 = s0; // 130a4
        }
        v25 = 0x3f933333u; // 130c4
        v28 = asuint((asfloat(v17) - asfloat(v15))); // 130cc
        v21 = asuint((asfloat(v18) - asfloat(v21))); // 130d0
        v34 = m28 ? 0x40000000u : 0x3f800000u; // 130d4
        v24 = asuint((asfloat(v19) - asfloat(v24))); // 130dc
        v15 = vcc ? v25 : 0x3fa00000u; // 130e0
        v26 = 0x40c00000u; // 130e8
        v29 = v27 >> (0x2u & 31u); // 130f0
        v35 = v27 >> (0x9u & 31u); // 130f4
        v26 = vcc ? v26 : 0x42000000u; // 130f8
        v35 = 0x1u & v35; // 13100
        v26 = asuint((1.0f / asfloat(v26))); // 13104
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1310c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1310c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1310c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1310c
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s36 = t.x; s37 = t.y; } // 13114
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s28 = t.x; s29 = t.y; } // 1311c
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s30 = t.x; s31 = t.y; } // 13124
        v25 = asuint((asfloat(s11) * asfloat(v28))); // 13130
        v31 = asuint((asfloat(s9) * asfloat(v28))); // 13134
        v33 = asuint((asfloat(s8) * asfloat(v28))); // 13138
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s8 = t.x; s9 = t.y; } // 1313c
        v37 = asuint((asfloat(s37) * asfloat(v17))); // 13144
        v25 = asuint(mad(asfloat(s15), asfloat(v21), asfloat(v25))); // 13148
        v31 = asuint(mad(asfloat(s13), asfloat(v21), asfloat(v31))); // 1314c
        v33 = asuint(mad(asfloat(s12), asfloat(v21), asfloat(v33))); // 13150
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s0 = t.x; s1 = t.y; } // 13154
        v39 = asuint((asfloat(s10) * asfloat(v28))); // 1315c
        v25 = asuint(mad(asfloat(s19), asfloat(v24), asfloat(v25))); // 13160
        v31 = asuint(mad(asfloat(s17), asfloat(v24), asfloat(v31))); // 13164
        v33 = asuint(mad(asfloat(s16), asfloat(v24), asfloat(v33))); // 13168
        v37 = asuint(mad(asfloat(s29), asfloat(v18), asfloat(v37))); // 1316c
        v17 = asuint((asfloat(s36) * asfloat(v17))); // 13170
        v25 = asuint((asfloat(s23) + asfloat(v25))); // 13174
        v31 = asuint(((-asfloat(s21)) - asfloat(v31))); // 13178
        v33 = asuint((asfloat(s20) + asfloat(v33))); // 13180
        v39 = asuint(mad(asfloat(s14), asfloat(v21), asfloat(v39))); // 13184
        v37 = asuint(mad(asfloat(s31), asfloat(v19), asfloat(v37))); // 13188
        v36 = asuint((1.0f / asfloat(v25))); // 1318c
        v38 = asuint(((asfloat(v31) + asfloat(v25)) * 0.5f)); // 13190
        v25 = asuint(((asfloat(v33) + asfloat(v25)) * 0.5f)); // 13198
        v17 = asuint(mad(asfloat(s28), asfloat(v18), asfloat(v17))); // 131a0
        v39 = asuint(mad(asfloat(s18), asfloat(v24), asfloat(v39))); // 131a4
        v21 = asuint((asfloat(s9) + asfloat(v37))); // 131ac
        v17 = asuint(mad(asfloat(s30), asfloat(v19), asfloat(v17))); // 131b0
        v19 = asuint((asfloat(s22) + asfloat(v39))); // 131b4
        v28 = asuint(mad(asfloat(v38), asfloat(v36), (-asfloat(v4)))); // 131b8
        v18 = asuint(mad(asfloat(v25), asfloat(v36), (-asfloat(v23)))); // 131c0
        v24 = asuint((1.0f / asfloat(v21))); // 131c8
        v21 = 0x1u & v29; // 131cc
        v33 = asuint(mul_leg(asfloat(v19), asfloat(v36))); // 131d0
        v28 = asuint(mul_leg(asfloat(v28), asfloat(v26))); // 131d4
        v31 = asuint(mul_leg(asfloat(v18), asfloat(v26))); // 131d8
        v17 = asuint((asfloat(s8) + asfloat(v17))); // 131dc
        vcc = (0x1u == v21); // 131e0
        v19 = 0xffffffffu; // 131e4
        v18 = asuint((asfloat(s1) * asfloat(v28))); // 131e8
        v29 = asuint((asfloat(s0) * asfloat(v31))); // 131ec
        v21 = asuint(mad(asfloat(v24), (-asfloat(v17)), asfloat(v33))); // 131f0
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v36))); // 131f8
        m0 = true; // 131fc
        v18 = asuint((asfloat(v18) * asfloat(v18))); // 13200
        v18 = asuint(mad(asfloat(v29), asfloat(v29), asfloat(v18))); // 13204
        v29 = asuint(mul_leg(asfloat(v21), asfloat(v26))); // 13208
        v21 = vcc ? v32 : v14; // 1320c
        v32 = asuint((asfloat(v28) * asfloat(v34))); // 13210
        v37 = asuint(rsqrt(asfloat(v18))); // 13214
        v18 = vcc ? v30 : v5; // 13218
        v30 = asuint(mul_leg(asfloat(v17), asfloat(v24))); // 1321c
        v17 = asuint((asfloat(v31) * asfloat(v34))); // 13220
        v34 = asuint((asfloat(v29) * asfloat(v34))); // 13224
        v24 = asuint(mul_leg(asfloat(v38), asfloat(v36))); // 13228
        v23 = asuint(mad(asfloat(v17), asfloat(v37), asfloat(v23))); // 1322c
        v4 = asuint(mad(asfloat(v32), asfloat(v37), asfloat(v4))); // 13230
        v30 = asuint(mad(asfloat(v34), asfloat(v37), asfloat(v30))); // 13234
        v17 = 0x3f800000u; // 13238
        if (0x1u == v35)
        {
            v17 = asuint((asfloat(v33) - asfloat(v30))); // 13240
            v19 = asuint((asfloat(v30) - asfloat(v17))); // 13244
            v17 = asuint(max(abs(asfloat(v17)), asfloat(v19))); // 13248
            v19 = 0x0u; // 13250
        }
        v33 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v23))); // 13260
        v34 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v4))); // 13268
        v35 = 0x20u & v27; // 13270
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v30))); // 13274
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 13280
        s1 = 0xc00000u; // 13288
        s2 = 0x14000000u; // 13290
        s3 = 0x0u; // 13294
        s0 = s0 << 0x5u; // 1329c
        h24 = s0; // 132a0
        s0 = 0x1b6u; // 132a8
        m6 = true; // 132ac
        v33 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v34)), 0.0f).x); // 132b4
        vcc = (0.0f > asfloat(v33)); // 132c4
        v34 = 0x7fffffffu & v33; // 132c8
        v33 = vcc ? v14 : v21; // 132d0
        g24t = (0x0u == v35);
        g24f = !((0x0u == v35));
    }
    if (g24t)
    {
        m36 = true; // 132dc
        if (0xffffffffu == v19)
        {
            v25 = vcc ? v18 : v5; // 132f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 132f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 132f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 132f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 132f8
            m2 = true; // 13300
            v24 = asuint((asfloat(s23) + 1.0f)); // 13308
            v35 = asuint((asfloat(v24) - asfloat(v34))); // 13310
            v36 = asuint((asfloat(v24) - asfloat(v32))); // 13314
            v24 = 0x3f800000u; // 13318
            v25 = asuint((asfloat(v25) * asfloat(v35))); // 1331c
            if (asfloat(v36) < asfloat(v25))
            {
                m0 = (asfloat(v34) < asfloat(v32)); // 13324
                v24 = m0 ? 0x0u : 0xbf800000u; // 1332c
                v24 = asuint(mad(asfloat(v24), asfloat(v33), 1.0f)); // 13334
            }
            else
            {
                m0 = false; // 13324
            }
            m0 = false; // 13354
        }
        else
        {
            v32 = asuint(mad(asfloat(v17), asfloat(v26), asfloat(v32))); // 13344
            v24 = asuint(mul_leg(asfloat(v17), asfloat(v26))); // 13348
            v25 = asuint((asfloat(v32) - asfloat(v34))); // 1334c
            v32 = asuint((1.0f - asfloat(v33))); // 13350
            m0 = (abs(asfloat(v25)) < asfloat(v24)); // 13354
            v24 = m0 ? v32 : 0x3f800000u; // 1335c
        }
        v23 = asuint((asfloat(v23) + asfloat(v31))); // 13368
        v25 = asuint((asfloat(v4) + asfloat(v28))); // 1336c
        v32 = asuint((asfloat(v28) * asfloat(v15))); // 13370
        v31 = asuint((asfloat(v31) * asfloat(v15))); // 13374
        s0 = 0x1b6u; // 13378
        s1 = 0xc00000u; // 1337c
        s2 = 0x14000000u; // 13384
        v28 = asuint(mad(asfloat(v32), asfloat(v6), asfloat(v25))); // 13388
        v4 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v23))); // 13390
        s3 = 0x0u; // 13398
        v33 = asuint((asfloat(v29) * asfloat(v15))); // 1339c
        v34 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v28)), 0.0f).x); // 133a0
        v28 = asuint((asfloat(v30) + asfloat(v29))); // 133ac
        v4 = asuint(mul_leg(asfloat(v26), asfloat(v15))); // 133b0
        m2 = true; // 133b4
        v30 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v28))); // 133b8
        m0 = (0.0f > asfloat(v34)); // 133c4
        v29 = 0x7fffffffu & v34; // 133cc
        v26 = m0 ? v14 : v21; // 133d4
        if (0xffffffffu == v19)
        {
            v35 = m0 ? v18 : v5; // 133ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 133f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 133f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 133f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 133f8
            m8 = true; // 13404
            v34 = asuint((asfloat(s23) + 1.0f)); // 13408
            v36 = asuint((asfloat(v34) - asfloat(v29))); // 13410
            v37 = asuint((asfloat(v34) - asfloat(v30))); // 13414
            v34 = 0x3f800000u; // 13418
            v35 = asuint((asfloat(v35) * asfloat(v36))); // 1341c
            if (asfloat(v37) < asfloat(v35))
            {
                m0 = (asfloat(v29) < asfloat(v30)); // 13424
                v29 = m0 ? 0x0u : 0xbf800000u; // 1342c
                v34 = asuint(mad(asfloat(v29), asfloat(v26), 1.0f)); // 13434
            }
            else
            {
                m0 = false; // 13424
            }
            m0 = false; // 13454
        }
        else
        {
            v30 = asuint(mad(asfloat(v17), asfloat(v4), asfloat(v30))); // 13444
            v34 = asuint((asfloat(v17) * asfloat(v4))); // 13448
            v26 = asuint((1.0f - asfloat(v26))); // 1344c
            v29 = asuint((asfloat(v30) - asfloat(v29))); // 13450
            m0 = (abs(asfloat(v29)) < asfloat(v34)); // 13454
            v34 = m0 ? v26 : 0x3f800000u; // 1345c
        }
        v23 = asuint((asfloat(v23) + asfloat(v31))); // 13468
        v26 = asuint((asfloat(v25) + asfloat(v32))); // 1346c
        v29 = asuint((asfloat(v31) * asfloat(v15))); // 13470
        v30 = asuint((asfloat(v32) * asfloat(v15))); // 13474
        s0 = 0x1b6u; // 13478
        s1 = 0xc00000u; // 1347c
        s2 = 0x14000000u; // 13484
        v25 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v23))); // 13488
        v31 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v26))); // 13490
        s3 = 0x0u; // 13498
        v28 = asuint((asfloat(v28) + asfloat(v33))); // 1349c
        v32 = asuint((asfloat(v4) * asfloat(v15))); // 134a0
        v35 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v31)), 0.0f).x); // 134a4
        v31 = asuint((asfloat(v33) * asfloat(v15))); // 134b0
        v25 = asuint((asfloat(v34) * asfloat(v24))); // 134b4
        m2 = true; // 134b8
        v24 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v28))); // 134bc
        m0 = (0.0f > asfloat(v35)); // 134c8
        v33 = 0x7fffffffu & v35; // 134d0
        v4 = m0 ? v14 : v21; // 134d8
        if (0xffffffffu == v19)
        {
            v35 = m0 ? v18 : v5; // 134f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 134fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 134fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 134fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 134fc
            m8 = true; // 13508
            v34 = asuint((asfloat(s23) + 1.0f)); // 1350c
            v36 = asuint((asfloat(v34) - asfloat(v33))); // 13514
            v34 = asuint((asfloat(v34) - asfloat(v24))); // 13518
            v36 = asuint((asfloat(v35) * asfloat(v36))); // 1351c
            v35 = 0x3f800000u; // 13520
            if (asfloat(v34) < asfloat(v36))
            {
                m0 = (asfloat(v33) < asfloat(v24)); // 13528
                v24 = m0 ? 0x0u : 0xbf800000u; // 13530
                v35 = asuint(mad(asfloat(v24), asfloat(v4), 1.0f)); // 13538
            }
            else
            {
                m0 = false; // 13528
            }
            m0 = false; // 13558
        }
        else
        {
            v24 = asuint(mad(asfloat(v17), asfloat(v32), asfloat(v24))); // 13548
            v34 = asuint((asfloat(v17) * asfloat(v32))); // 1354c
            v4 = asuint((1.0f - asfloat(v4))); // 13550
            v24 = asuint((asfloat(v24) - asfloat(v33))); // 13554
            m0 = (abs(asfloat(v24)) < asfloat(v34)); // 13558
            v35 = m0 ? v4 : 0x3f800000u; // 13560
        }
        v33 = asuint((asfloat(v23) + asfloat(v29))); // 1356c
        v34 = asuint((asfloat(v26) + asfloat(v30))); // 13570
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 13574
        v30 = asuint((asfloat(v30) * asfloat(v15))); // 13578
        s0 = 0x1b6u; // 1357c
        s1 = 0xc00000u; // 13580
        s2 = 0x14000000u; // 13588
        v4 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v33))); // 1358c
        v23 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v34))); // 13594
        s3 = 0x0u; // 1359c
        v24 = asuint((asfloat(v31) * asfloat(v15))); // 135a0
        v26 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v23)), 0.0f).x); // 135a4
        v23 = asuint((asfloat(v28) + asfloat(v31))); // 135b0
        v4 = asuint((asfloat(v25) * asfloat(v35))); // 135b4
        v25 = asuint((asfloat(v32) * asfloat(v15))); // 135b8
        m2 = true; // 135bc
        v32 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 135c0
        m0 = (0.0f > asfloat(v26)); // 135cc
        v28 = 0x7fffffffu & v26; // 135d4
        v26 = m0 ? v14 : v21; // 135dc
        if (0xffffffffu == v19)
        {
            v35 = m0 ? v18 : v5; // 135f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13600
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13600
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13600
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13600
            m8 = true; // 1360c
            v31 = asuint((asfloat(s23) + 1.0f)); // 13610
            v36 = asuint((asfloat(v31) - asfloat(v28))); // 13618
            v37 = asuint((asfloat(v31) - asfloat(v32))); // 1361c
            v31 = 0x3f800000u; // 13620
            v35 = asuint((asfloat(v35) * asfloat(v36))); // 13624
            if (asfloat(v37) < asfloat(v35))
            {
                m0 = (asfloat(v28) < asfloat(v32)); // 1362c
                v28 = m0 ? 0x0u : 0xbf800000u; // 13634
                v31 = asuint(mad(asfloat(v28), asfloat(v26), 1.0f)); // 1363c
            }
            else
            {
                m0 = false; // 1362c
            }
            m0 = false; // 1365c
        }
        else
        {
            v32 = asuint(mad(asfloat(v17), asfloat(v25), asfloat(v32))); // 1364c
            v31 = asuint((asfloat(v17) * asfloat(v25))); // 13650
            v26 = asuint((1.0f - asfloat(v26))); // 13654
            v28 = asuint((asfloat(v32) - asfloat(v28))); // 13658
            m0 = (abs(asfloat(v28)) < asfloat(v31)); // 1365c
            v31 = m0 ? v26 : 0x3f800000u; // 13664
        }
        v26 = asuint((asfloat(v33) + asfloat(v29))); // 13670
        v28 = asuint((asfloat(v34) + asfloat(v30))); // 13674
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 13678
        v30 = asuint((asfloat(v30) * asfloat(v15))); // 1367c
        s0 = 0x1b6u; // 13680
        s1 = 0xc00000u; // 13684
        s2 = 0x14000000u; // 1368c
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v26))); // 13690
        v33 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v28))); // 13698
        s3 = 0x0u; // 136a0
        v27 = 0x10u & v27; // 136a4
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 136a8
        v24 = asuint((asfloat(v24) * asfloat(v15))); // 136ac
        v33 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v33)), 0.0f).x); // 136b0
        v4 = asuint((asfloat(v4) * asfloat(v31))); // 136bc
        m0 = (0x0u == v27); // 136c0
        v25 = asuint((asfloat(v25) * asfloat(v15))); // 136c8
        v32 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 136cc
        m36 = true; // 136d4
        m2 = (0.0f > asfloat(v33)); // 136dc
        v33 = 0x7fffffffu & v33; // 136e4
        m8 = (m0 || m2); // 136ec
        v27 = m8 ? 0x3f800000u : 0x0u; // 136f0
        v27 = asuint((asfloat(v27) * asfloat(v21))); // 136f8
        v27 = m2 ? v14 : v27; // 136fc
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 13714
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13720
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13720
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13720
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13720
            m8 = true; // 1372c
            v31 = asuint((asfloat(s23) + 1.0f)); // 13730
            v35 = asuint((asfloat(v31) - asfloat(v33))); // 13738
            v36 = asuint((asfloat(v31) - asfloat(v32))); // 1373c
            v31 = 0x3f800000u; // 13740
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 13744
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v33) < asfloat(v32)); // 1374c
                v31 = m2 ? 0x0u : 0xbf800000u; // 13754
                v31 = asuint(mad(asfloat(v27), asfloat(v31), 1.0f)); // 1375c
            }
            else
            {
                m2 = false; // 1374c
            }
            m2 = false; // 1377c
        }
        else
        {
            v32 = asuint(mad(asfloat(v17), asfloat(v25), asfloat(v32))); // 1376c
            v31 = asuint((asfloat(v17) * asfloat(v25))); // 13770
            v27 = asuint((1.0f - asfloat(v27))); // 13774
            v32 = asuint((asfloat(v32) - asfloat(v33))); // 13778
            m2 = (abs(asfloat(v32)) < asfloat(v31)); // 1377c
            v31 = m2 ? v27 : 0x3f800000u; // 13784
        }
        v27 = asuint((asfloat(v28) + asfloat(v30))); // 13790
        v26 = asuint((asfloat(v26) + asfloat(v29))); // 13794
        v28 = asuint((asfloat(v29) * asfloat(v15))); // 13798
        v29 = asuint((asfloat(v30) * asfloat(v15))); // 1379c
        s8 = 0x1b6u; // 137a0
        s9 = 0xc00000u; // 137a4
        s10 = 0x14000000u; // 137ac
        v30 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 137b0
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 137b8
        s11 = 0x0u; // 137c0
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 137c4
        v24 = asuint((asfloat(v24) * asfloat(v15))); // 137c8
        v4 = asuint((asfloat(v4) * asfloat(v31))); // 137cc
        v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v32)), 0.0f).x); // 137d0
        v25 = asuint((asfloat(v25) * asfloat(v15))); // 137dc
        m36 = true; // 137e0
        v31 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 137e4
        m2 = (0.0f > asfloat(v30)); // 137f0
        v33 = 0x7fffffffu & v30; // 137f8
        m8 = (m0 || m2); // 13800
        v32 = m8 ? 0x3f800000u : 0x0u; // 13804
        v32 = asuint((asfloat(v32) * asfloat(v21))); // 1380c
        v32 = m2 ? v14 : v32; // 13810
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 13828
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13834
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13834
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13834
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13834
            m8 = true; // 13840
            v30 = asuint((asfloat(s23) + 1.0f)); // 13844
            v35 = asuint((asfloat(v30) - asfloat(v33))); // 1384c
            v36 = asuint((asfloat(v30) - asfloat(v31))); // 13850
            v30 = 0x3f800000u; // 13854
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 13858
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v33) < asfloat(v31)); // 13860
                v30 = m2 ? 0x0u : 0xbf800000u; // 13868
                v30 = asuint(mad(asfloat(v32), asfloat(v30), 1.0f)); // 13870
            }
            else
            {
                m2 = false; // 13860
            }
            m2 = false; // 13890
        }
        else
        {
            v31 = asuint(mad(asfloat(v17), asfloat(v25), asfloat(v31))); // 13880
            v30 = asuint((asfloat(v17) * asfloat(v25))); // 13884
            v32 = asuint((1.0f - asfloat(v32))); // 13888
            v31 = asuint((asfloat(v31) - asfloat(v33))); // 1388c
            m2 = (abs(asfloat(v31)) < asfloat(v30)); // 13890
            v30 = m2 ? v32 : 0x3f800000u; // 13898
        }
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 138a4
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 138a8
        v28 = asuint((asfloat(v28) * asfloat(v15))); // 138ac
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 138b0
        s8 = 0x1b6u; // 138b4
        s9 = 0xc00000u; // 138b8
        s10 = 0x14000000u; // 138c0
        v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 138c4
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 138cc
        s11 = 0x0u; // 138d4
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 138d8
        v24 = asuint((asfloat(v24) * asfloat(v15))); // 138dc
        v4 = asuint((asfloat(v4) * asfloat(v30))); // 138e0
        v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 138e4
        v25 = asuint((asfloat(v25) * asfloat(v15))); // 138f0
        m36 = true; // 138f4
        m2 = (0.0f > asfloat(v31)); // 138fc
        v33 = 0x7fffffffu & v31; // 13904
        m8 = (m0 || m2); // 1390c
        v32 = m8 ? 0x3f800000u : 0x0u; // 13910
        v34 = asuint((asfloat(v32) * asfloat(v21))); // 13918
        v32 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 1391c
        v31 = m2 ? v14 : v34; // 13924
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 1393c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13948
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13948
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13948
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13948
            m8 = true; // 13954
            v30 = asuint((asfloat(s23) + 1.0f)); // 13958
            v35 = asuint((asfloat(v30) - asfloat(v33))); // 13960
            v36 = asuint((asfloat(v30) - asfloat(v32))); // 13964
            v30 = 0x3f800000u; // 13968
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 1396c
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v33) < asfloat(v32)); // 13974
                v30 = m2 ? 0x0u : 0xbf800000u; // 1397c
                v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 13984
            }
            else
            {
                m2 = false; // 13974
            }
            m2 = false; // 139a4
        }
        else
        {
            v32 = asuint(mad(asfloat(v17), asfloat(v25), asfloat(v32))); // 13994
            v30 = asuint((asfloat(v17) * asfloat(v25))); // 13998
            v31 = asuint((1.0f - asfloat(v31))); // 1399c
            v32 = asuint((asfloat(v32) - asfloat(v33))); // 139a0
            m2 = (abs(asfloat(v32)) < asfloat(v30)); // 139a4
            v30 = m2 ? v31 : 0x3f800000u; // 139ac
        }
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 139b8
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 139bc
        v28 = asuint((asfloat(v28) * asfloat(v15))); // 139c0
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 139c4
        s8 = 0x1b6u; // 139c8
        s9 = 0xc00000u; // 139cc
        s10 = 0x14000000u; // 139d4
        v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 139d8
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 139e0
        s11 = 0x0u; // 139e8
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 139ec
        v24 = asuint((asfloat(v24) * asfloat(v15))); // 139f0
        v4 = asuint((asfloat(v4) * asfloat(v30))); // 139f4
        v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 139f8
        v25 = asuint((asfloat(v25) * asfloat(v15))); // 13a04
        m36 = true; // 13a08
        v33 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 13a0c
        m2 = (0.0f > asfloat(v31)); // 13a18
        m8 = (m0 || m2); // 13a20
        v32 = m8 ? 0x3f800000u : 0x0u; // 13a24
        v34 = asuint((asfloat(v32) * asfloat(v21))); // 13a2c
        v32 = 0x7fffffffu & v31; // 13a30
        v31 = m2 ? v14 : v34; // 13a38
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 13a50
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13a5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13a5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13a5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13a5c
            m8 = true; // 13a68
            v30 = asuint((asfloat(s23) + 1.0f)); // 13a6c
            v35 = asuint((asfloat(v30) - asfloat(v32))); // 13a74
            v36 = asuint((asfloat(v30) - asfloat(v33))); // 13a78
            v30 = 0x3f800000u; // 13a7c
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 13a80
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v32) < asfloat(v33)); // 13a88
                v30 = m2 ? 0x0u : 0xbf800000u; // 13a90
                v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 13a98
            }
            else
            {
                m2 = false; // 13a88
            }
            m2 = false; // 13ab8
        }
        else
        {
            v33 = asuint(mad(asfloat(v17), asfloat(v25), asfloat(v33))); // 13aa8
            v30 = asuint((asfloat(v17) * asfloat(v25))); // 13aac
            v31 = asuint((1.0f - asfloat(v31))); // 13ab0
            v32 = asuint((asfloat(v33) - asfloat(v32))); // 13ab4
            m2 = (abs(asfloat(v32)) < asfloat(v30)); // 13ab8
            v30 = m2 ? v31 : 0x3f800000u; // 13ac0
        }
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 13acc
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 13ad0
        v28 = asuint((asfloat(v28) * asfloat(v15))); // 13ad4
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 13ad8
        s8 = 0x1b6u; // 13adc
        s9 = 0xc00000u; // 13ae0
        s10 = 0x14000000u; // 13ae8
        v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 13aec
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 13af4
        s11 = 0x0u; // 13afc
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 13b00
        v24 = asuint((asfloat(v24) * asfloat(v15))); // 13b04
        v4 = asuint((asfloat(v4) * asfloat(v30))); // 13b08
        v32 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 13b0c
        v25 = asuint((asfloat(v25) * asfloat(v15))); // 13b18
        m36 = true; // 13b1c
        m2 = (0.0f > asfloat(v32)); // 13b24
        v33 = 0x7fffffffu & v32; // 13b2c
        m8 = (m0 || m2); // 13b34
        v31 = m8 ? 0x3f800000u : 0x0u; // 13b38
        v34 = asuint((asfloat(v31) * asfloat(v21))); // 13b40
        v31 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 13b44
        v30 = m2 ? v14 : v34; // 13b4c
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 13b64
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13b70
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13b70
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13b70
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13b70
            m8 = true; // 13b7c
            v32 = asuint((asfloat(s23) + 1.0f)); // 13b80
            v35 = asuint((asfloat(v32) - asfloat(v33))); // 13b88
            v36 = asuint((asfloat(v32) - asfloat(v31))); // 13b8c
            v32 = 0x3f800000u; // 13b90
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 13b94
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v33) < asfloat(v31)); // 13b9c
                v31 = m2 ? 0x0u : 0xbf800000u; // 13ba4
                v32 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 13bac
            }
            else
            {
                m2 = false; // 13b9c
            }
            m2 = false; // 13bcc
        }
        else
        {
            v31 = asuint(mad(asfloat(v17), asfloat(v25), asfloat(v31))); // 13bbc
            v32 = asuint((asfloat(v17) * asfloat(v25))); // 13bc0
            v30 = asuint((1.0f - asfloat(v30))); // 13bc4
            v31 = asuint((asfloat(v31) - asfloat(v33))); // 13bc8
            m2 = (abs(asfloat(v31)) < asfloat(v32)); // 13bcc
            v32 = m2 ? v30 : 0x3f800000u; // 13bd4
        }
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 13be0
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 13be4
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 13be8
        v30 = asuint((asfloat(v28) * asfloat(v15))); // 13bec
        s8 = 0x1b6u; // 13bf0
        s9 = 0xc00000u; // 13bf4
        v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 13bfc
        s10 = 0x14000000u; // 13c04
        v28 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v26))); // 13c08
        s11 = 0x0u; // 13c10
        v4 = asuint((asfloat(v4) * asfloat(v32))); // 13c14
        v32 = asuint((asfloat(v25) * asfloat(v15))); // 13c18
        m36 = true; // 13c1c
        v33 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v28), asfloat(v31)), 0.0f).x); // 13c20
        v28 = asuint((asfloat(v23) + asfloat(v24))); // 13c2c
        v31 = asuint((asfloat(v24) * asfloat(v15))); // 13c30
        v24 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v28))); // 13c34
        m2 = (0.0f > asfloat(v33)); // 13c40
        v25 = 0x7fffffffu & v33; // 13c48
        m8 = (m0 || m2); // 13c50
        v34 = m8 ? 0x3f800000u : 0x0u; // 13c54
        v23 = asuint((asfloat(v34) * asfloat(v21))); // 13c5c
        v23 = m2 ? v14 : v23; // 13c60
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 13c78
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13c84
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13c84
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13c84
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13c84
            m8 = true; // 13c90
            v33 = asuint((asfloat(s23) + 1.0f)); // 13c94
            v35 = asuint((asfloat(v33) - asfloat(v25))); // 13c9c
            v36 = asuint((asfloat(v33) - asfloat(v24))); // 13ca0
            v33 = 0x3f800000u; // 13ca4
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 13ca8
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v25) < asfloat(v24)); // 13cb0
                v24 = m2 ? 0x0u : 0xbf800000u; // 13cb8
                v33 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 13cc0
            }
            else
            {
                m2 = false; // 13cb0
            }
            m2 = false; // 13ce0
        }
        else
        {
            v24 = asuint(mad(asfloat(v17), asfloat(v32), asfloat(v24))); // 13cd0
            v33 = asuint((asfloat(v17) * asfloat(v32))); // 13cd4
            v23 = asuint((1.0f - asfloat(v23))); // 13cd8
            v24 = asuint((asfloat(v24) - asfloat(v25))); // 13cdc
            m2 = (abs(asfloat(v24)) < asfloat(v33)); // 13ce0
            v33 = m2 ? v23 : 0x3f800000u; // 13ce8
        }
        v24 = asuint((asfloat(v26) + asfloat(v30))); // 13cf4
        v23 = asuint((asfloat(v27) + asfloat(v29))); // 13cf8
        v25 = asuint((asfloat(v29) * asfloat(v15))); // 13cfc
        v26 = asuint((asfloat(v30) * asfloat(v15))); // 13d00
        s8 = 0x1b6u; // 13d04
        s9 = 0xc00000u; // 13d08
        s10 = 0x14000000u; // 13d10
        v29 = asuint(mad(asfloat(v25), asfloat(v6), asfloat(v23))); // 13d14
        v27 = asuint(mad(asfloat(v26), asfloat(v6), asfloat(v24))); // 13d1c
        s11 = 0x0u; // 13d24
        v28 = asuint((asfloat(v28) + asfloat(v31))); // 13d28
        m36 = true; // 13d2c
        v34 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v29)), 0.0f).x); // 13d30
        v29 = asuint((asfloat(v31) * asfloat(v15))); // 13d3c
        v30 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v28))); // 13d40
        m2 = (0.0f > asfloat(v34)); // 13d4c
        m8 = (m0 || m2); // 13d54
        v27 = m8 ? 0x3f800000u : 0x0u; // 13d58
        v31 = asuint((asfloat(v27) * asfloat(v21))); // 13d60
        v27 = asuint((asfloat(v4) * asfloat(v33))); // 13d64
        v4 = asuint((asfloat(v32) * asfloat(v15))); // 13d68
        v32 = 0x7fffffffu & v34; // 13d6c
        v31 = m2 ? v14 : v31; // 13d74
        if (0xffffffffu == v19)
        {
            v34 = m2 ? v18 : v5; // 13d8c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13d98
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13d98
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13d98
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13d98
            m8 = true; // 13da4
            v33 = asuint((asfloat(s23) + 1.0f)); // 13da8
            v35 = asuint((asfloat(v33) - asfloat(v32))); // 13db0
            v36 = asuint((asfloat(v33) - asfloat(v30))); // 13db4
            v33 = 0x3f800000u; // 13db8
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 13dbc
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v32) < asfloat(v30)); // 13dc4
                v30 = m2 ? 0x0u : 0xbf800000u; // 13dcc
                v33 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 13dd4
            }
            else
            {
                m2 = false; // 13dc4
            }
            m2 = false; // 13df4
        }
        else
        {
            v30 = asuint(mad(asfloat(v17), asfloat(v4), asfloat(v30))); // 13de4
            v33 = asuint((asfloat(v17) * asfloat(v4))); // 13de8
            v31 = asuint((1.0f - asfloat(v31))); // 13dec
            v30 = asuint((asfloat(v30) - asfloat(v32))); // 13df0
            m2 = (abs(asfloat(v30)) < asfloat(v33)); // 13df4
            v33 = m2 ? v31 : 0x3f800000u; // 13dfc
        }
        v6 = asuint((asfloat(v15) * asfloat(v6))); // 13e08
        s8 = 0x1b6u; // 13e0c
        s9 = 0xc00000u; // 13e10
        s10 = 0x14000000u; // 13e18
        s11 = 0x0u; // 13e1c
        v26 = asuint(mad(asfloat(v6), asfloat(v26), asfloat(v26))); // 13e20
        v25 = asuint(mad(asfloat(v6), asfloat(v25), asfloat(v25))); // 13e24
        v29 = asuint(mad(asfloat(v6), asfloat(v29), asfloat(v29))); // 13e28
        v27 = asuint((asfloat(v27) * asfloat(v33))); // 13e2c
        m36 = true; // 13e30
        v24 = asuint((asfloat(v26) + asfloat(v24))); // 13e34
        v23 = asuint((asfloat(v25) + asfloat(v23))); // 13e38
        v6 = asuint((asfloat(v29) + asfloat(v28))); // 13e3c
        v23 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v23)), 0.0f).x); // 13e40
        m2 = (0.0f > asfloat(v23)); // 13e50
        v23 = 0x7fffffffu & v23; // 13e58
        m0 = (m0 || m2); // 13e60
        v24 = m0 ? 0x3f800000u : 0x0u; // 13e64
        v21 = asuint((asfloat(v24) * asfloat(v21))); // 13e6c
        v14 = m2 ? v14 : v21; // 13e70
        if (0xffffffffu == v19)
        {
            v5 = m2 ? v18 : v5; // 13e88
            m2 = true; // 13e90
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13e98
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13e98
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13e98
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13e98
            v4 = asuint((asfloat(s23) + 1.0f)); // 13ea4
            v18 = asuint((asfloat(v4) - asfloat(v23))); // 13eac
            v19 = asuint((asfloat(v4) - asfloat(v6))); // 13eb0
            v4 = 0x3f800000u; // 13eb4
            v5 = asuint((asfloat(v5) * asfloat(v18))); // 13eb8
            if (asfloat(v19) < asfloat(v5))
            {
                m0 = (asfloat(v23) < asfloat(v6)); // 13ec0
                v4 = m0 ? 0x0u : 0xbf800000u; // 13ec8
                v4 = asuint(mad(asfloat(v14), asfloat(v4), 1.0f)); // 13ed0
            }
            else
            {
                m0 = false; // 13ec0
            }
            m0 = false; // 13ef4
        }
        else
        {
            v4 = asuint((asfloat(v4) * asfloat(v15))); // 13ee0
            v6 = asuint(mad(asfloat(v17), asfloat(v4), asfloat(v6))); // 13ee4
            v4 = asuint((asfloat(v17) * asfloat(v4))); // 13ee8
            v5 = asuint((asfloat(v6) - asfloat(v23))); // 13eec
            v6 = asuint((1.0f - asfloat(v14))); // 13ef0
            m0 = (abs(asfloat(v5)) < asfloat(v4)); // 13ef4
            v4 = m0 ? v6 : 0x3f800000u; // 13efc
        }
        v4 = asuint((asfloat(v27) * asfloat(v4))); // 13f08
    }
    if (g24f)
    {
        m36 = true; // 13f14
        if (0xffffffffu == v19)
        {
            v35 = vcc ? v18 : v5; // 13f28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 13f30
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 13f30
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 13f30
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 13f30
            m0 = true; // 13f38
            v27 = asuint((asfloat(s23) + 1.0f)); // 13f40
            v36 = asuint((asfloat(v27) - asfloat(v34))); // 13f48
            v37 = asuint((asfloat(v27) - asfloat(v32))); // 13f4c
            v27 = 0x3f800000u; // 13f50
            v35 = asuint((asfloat(v35) * asfloat(v36))); // 13f54
            if (asfloat(v37) < asfloat(v35))
            {
                vcc = (asfloat(v34) < asfloat(v32)); // 13f5c
                v27 = vcc ? 0x0u : 0xbf800000u; // 13f60
                v27 = asuint(mad(asfloat(v27), asfloat(v33), 1.0f)); // 13f68
            }
            else
            {
                vcc = false; // 13f5c
            }
            vcc = false; // 13f88
        }
        else
        {
            v32 = asuint(mad(asfloat(v17), asfloat(v26), asfloat(v32))); // 13f78
            v27 = asuint((asfloat(v17) * asfloat(v26))); // 13f7c
            v33 = asuint((1.0f - asfloat(v33))); // 13f80
            v32 = asuint((asfloat(v32) - asfloat(v34))); // 13f84
            vcc = (abs(asfloat(v32)) < asfloat(v27)); // 13f88
            v27 = vcc ? v33 : 0x3f800000u; // 13f90
        }
        v23 = asuint((asfloat(v23) + asfloat(v31))); // 13f98
        v32 = asuint((asfloat(v4) + asfloat(v28))); // 13f9c
        v33 = asuint((asfloat(v28) * asfloat(v15))); // 13fa0
        v31 = asuint((asfloat(v31) * asfloat(v15))); // 13fa4
        s0 = 0x1b6u; // 13fa8
        s1 = 0xc00000u; // 13fac
        s2 = 0x14000000u; // 13fb4
        v28 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v32))); // 13fb8
        v4 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v23))); // 13fc0
        s3 = 0x0u; // 13fc8
        m36 = true; // 13fcc
        v34 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v28)), 0.0f).x); // 13fd0
        v28 = asuint((asfloat(v30) + asfloat(v29))); // 13fdc
        v29 = asuint((asfloat(v29) * asfloat(v15))); // 13fe0
        v4 = asuint((asfloat(v26) * asfloat(v15))); // 13fe4
        v35 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v28))); // 13fe8
        vcc = (0.0f > asfloat(v34)); // 13ff4
        v30 = 0x7fffffffu & v34; // 13ff8
        v26 = vcc ? v14 : v21; // 14000
        if (0xffffffffu == v19)
        {
            v36 = vcc ? v18 : v5; // 14014
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1401c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1401c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1401c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1401c
            m0 = true; // 14024
            v34 = asuint((asfloat(s23) + 1.0f)); // 1402c
            v37 = asuint((asfloat(v34) - asfloat(v30))); // 14034
            v38 = asuint((asfloat(v34) - asfloat(v35))); // 14038
            v34 = 0x3f800000u; // 1403c
            v36 = asuint((asfloat(v36) * asfloat(v37))); // 14040
            if (asfloat(v38) < asfloat(v36))
            {
                vcc = (asfloat(v30) < asfloat(v35)); // 14048
                v30 = vcc ? 0x0u : 0xbf800000u; // 1404c
                v34 = asuint(mad(asfloat(v30), asfloat(v26), 1.0f)); // 14054
            }
            else
            {
                vcc = false; // 14048
            }
            vcc = false; // 14074
        }
        else
        {
            v35 = asuint(mad(asfloat(v17), asfloat(v4), asfloat(v35))); // 14064
            v34 = asuint((asfloat(v17) * asfloat(v4))); // 14068
            v26 = asuint((1.0f - asfloat(v26))); // 1406c
            v30 = asuint((asfloat(v35) - asfloat(v30))); // 14070
            vcc = (abs(asfloat(v30)) < asfloat(v34)); // 14074
            v34 = vcc ? v26 : 0x3f800000u; // 1407c
        }
        v26 = asuint((asfloat(v32) + asfloat(v33))); // 14084
        v32 = asuint((asfloat(v33) * asfloat(v15))); // 14088
        v23 = asuint((asfloat(v23) + asfloat(v31))); // 1408c
        v30 = asuint((asfloat(v31) * asfloat(v15))); // 14090
        s0 = 0x1b6u; // 14094
        s1 = 0xc00000u; // 14098
        v33 = asuint(mad(asfloat(v32), asfloat(v6), asfloat(v26))); // 140a0
        s2 = 0x14000000u; // 140a8
        v31 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v23))); // 140ac
        s3 = 0x0u; // 140b4
        v28 = asuint((asfloat(v28) + asfloat(v29))); // 140b8
        m36 = true; // 140bc
        v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v33)), 0.0f).x); // 140c0
        v33 = asuint((asfloat(v29) * asfloat(v15))); // 140cc
        v29 = asuint((asfloat(v34) * asfloat(v27))); // 140d0
        v34 = asuint((asfloat(v4) * asfloat(v15))); // 140d4
        v27 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v28))); // 140d8
        vcc = (0.0f > asfloat(v31)); // 140e4
        v31 = 0x7fffffffu & v31; // 140e8
        v4 = vcc ? v14 : v21; // 140f0
        if (0xffffffffu == v19)
        {
            v36 = vcc ? v18 : v5; // 14104
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1410c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1410c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1410c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1410c
            m0 = true; // 14114
            v35 = asuint((asfloat(s23) + 1.0f)); // 1411c
            v37 = asuint((asfloat(v35) - asfloat(v31))); // 14124
            v38 = asuint((asfloat(v35) - asfloat(v27))); // 14128
            v35 = 0x3f800000u; // 1412c
            v36 = asuint((asfloat(v36) * asfloat(v37))); // 14130
            if (asfloat(v38) < asfloat(v36))
            {
                vcc = (asfloat(v31) < asfloat(v27)); // 14138
                v27 = vcc ? 0x0u : 0xbf800000u; // 1413c
                v35 = asuint(mad(asfloat(v27), asfloat(v4), 1.0f)); // 14144
            }
            else
            {
                vcc = false; // 14138
            }
            vcc = false; // 14164
        }
        else
        {
            v27 = asuint(mad(asfloat(v17), asfloat(v34), asfloat(v27))); // 14154
            v35 = asuint((asfloat(v17) * asfloat(v34))); // 14158
            v4 = asuint((1.0f - asfloat(v4))); // 1415c
            v27 = asuint((asfloat(v27) - asfloat(v31))); // 14160
            vcc = (abs(asfloat(v27)) < asfloat(v35)); // 14164
            v35 = vcc ? v4 : 0x3f800000u; // 1416c
        }
        v4 = asuint((asfloat(v23) + asfloat(v30))); // 14174
        v31 = asuint((asfloat(v26) + asfloat(v32))); // 14178
        v23 = asuint((asfloat(v30) * asfloat(v15))); // 1417c
        v26 = asuint((asfloat(v32) * asfloat(v15))); // 14180
        s0 = 0x1b6u; // 14184
        s1 = 0xc00000u; // 14188
        s2 = 0x14000000u; // 14190
        v27 = asuint(mad(asfloat(v23), asfloat(v6), asfloat(v4))); // 14194
        v30 = asuint(mad(asfloat(v26), asfloat(v6), asfloat(v31))); // 1419c
        s3 = 0x0u; // 141a4
        v32 = asuint((asfloat(v29) * asfloat(v35))); // 141a8
        v29 = asuint((asfloat(v34) * asfloat(v15))); // 141ac
        m36 = true; // 141b0
        v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v30)), 0.0f).x); // 141b4
        v27 = asuint((asfloat(v28) + asfloat(v33))); // 141c0
        v28 = asuint((asfloat(v33) * asfloat(v15))); // 141c4
        v34 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v27))); // 141c8
        vcc = (0.0f > asfloat(v30)); // 141d4
        v33 = 0x7fffffffu & v30; // 141d8
        v30 = vcc ? v14 : v21; // 141e0
        if (0xffffffffu == v19)
        {
            v36 = vcc ? v18 : v5; // 141f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 141fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 141fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 141fc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 141fc
            m0 = true; // 14204
            v35 = asuint((asfloat(s23) + 1.0f)); // 1420c
            v37 = asuint((asfloat(v35) - asfloat(v33))); // 14214
            v38 = asuint((asfloat(v35) - asfloat(v34))); // 14218
            v35 = 0x3f800000u; // 1421c
            v36 = asuint((asfloat(v36) * asfloat(v37))); // 14220
            if (asfloat(v38) < asfloat(v36))
            {
                vcc = (asfloat(v33) < asfloat(v34)); // 14228
                v33 = vcc ? 0x0u : 0xbf800000u; // 1422c
                v35 = asuint(mad(asfloat(v33), asfloat(v30), 1.0f)); // 14234
            }
            else
            {
                vcc = false; // 14228
            }
            vcc = false; // 14254
        }
        else
        {
            v34 = asuint(mad(asfloat(v17), asfloat(v29), asfloat(v34))); // 14244
            v35 = asuint((asfloat(v17) * asfloat(v29))); // 14248
            v30 = asuint((1.0f - asfloat(v30))); // 1424c
            v33 = asuint((asfloat(v34) - asfloat(v33))); // 14250
            vcc = (abs(asfloat(v33)) < asfloat(v35)); // 14254
            v35 = vcc ? v30 : 0x3f800000u; // 1425c
        }
        v30 = asuint((asfloat(v4) + asfloat(v23))); // 1426c
        v31 = asuint((asfloat(v31) + asfloat(v26))); // 14270
        s0 = 0x1b6u; // 14274
        s1 = 0xc00000u; // 14278
        s2 = 0x14000000u; // 14280
        v4 = asuint((asfloat(v25) - asfloat(v30))); // 14284
        v24 = asuint((asfloat(v24) - asfloat(v31))); // 14288
        s3 = 0x0u; // 1428c
        v4 = asuint(mad(asfloat(v4), asfloat(v6), asfloat(v30))); // 14290
        v24 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v31))); // 14298
        v4 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v24)), 0.0f).x); // 142a4
        vcc = (0.0f > asfloat(v4)); // 142b4
        v4 = asuint((asfloat(v32) * asfloat(v35))); // 142b8
    }
    // 142bc: whether some lane of the console wave has the bit
    if (g24f && vcc) wave_words[17u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g24f) scc = wave_words[17u + own * WORDS] != 0u;
    if (g24f)
    {
        if (scc)
        {
            v33 = asuint((asfloat(v15) * asfloat(v23))); // 142c4
            v32 = asuint((asfloat(v15) * asfloat(v26))); // 142c8
            v26 = asuint((asfloat(v27) + asfloat(v28))); // 142cc
            v27 = asuint((asfloat(v15) * asfloat(v28))); // 142d0
            m36 = true; // 142d4
            v23 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v30))); // 142d8
            v24 = asuint(mad(asfloat(v32), asfloat(v6), asfloat(v31))); // 142e0
            v25 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v24)), 0.0f).x); // 142e8
            v24 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 142f4
            vcc = (0.0f > asfloat(v25)); // 14300
            v28 = 0x7fffffffu & v25; // 14304
            v23 = vcc ? 0x3f800000u : 0x0u; // 1430c
            v34 = asuint((asfloat(v23) * asfloat(v21))); // 14314
            v23 = asuint((asfloat(v15) * asfloat(v29))); // 14318
            v25 = vcc ? v14 : v34; // 1431c
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 14330
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14338
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14338
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14338
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14338
                m0 = true; // 14340
                v29 = asuint((asfloat(s23) + 1.0f)); // 14348
                v35 = asuint((asfloat(v29) - asfloat(v28))); // 14350
                v29 = asuint((asfloat(v29) - asfloat(v24))); // 14354
                v35 = asuint((asfloat(v34) * asfloat(v35))); // 14358
                v34 = 0x3f800000u; // 1435c
                if (asfloat(v29) < asfloat(v35))
                {
                    vcc = (asfloat(v28) < asfloat(v24)); // 14364
                    v24 = vcc ? 0x0u : 0xbf800000u; // 14368
                    v34 = asuint(mad(asfloat(v25), asfloat(v24), 1.0f)); // 14370
                }
                else
                {
                    vcc = false; // 14364
                }
                vcc = false; // 14390
            }
            else
            {
                v24 = asuint(mad(asfloat(v23), asfloat(v17), asfloat(v24))); // 14380
                v29 = asuint((asfloat(v23) * asfloat(v17))); // 14384
                v25 = asuint((1.0f - asfloat(v25))); // 14388
                v24 = asuint((asfloat(v24) - asfloat(v28))); // 1438c
                vcc = (abs(asfloat(v24)) < asfloat(v29)); // 14390
                v34 = vcc ? v25 : 0x3f800000u; // 14398
            }
            v24 = asuint((asfloat(v30) + asfloat(v33))); // 143a0
            v29 = asuint((asfloat(v15) * asfloat(v33))); // 143a4
            v25 = asuint((asfloat(v31) + asfloat(v32))); // 143a8
            v28 = asuint((asfloat(v15) * asfloat(v32))); // 143ac
            s0 = 0x1b6u; // 143b0
            s1 = 0xc00000u; // 143b4
            v30 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 143bc
            s2 = 0x14000000u; // 143c4
            v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 143c8
            s3 = 0x0u; // 143d0
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 143d4
            v27 = asuint((asfloat(v15) * asfloat(v27))); // 143d8
            v4 = asuint((asfloat(v34) * asfloat(v4))); // 143dc
            v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v31)), 0.0f).x); // 143e0
            v23 = asuint((asfloat(v15) * asfloat(v23))); // 143ec
            m36 = true; // 143f0
            v32 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 143f4
            vcc = (0.0f > asfloat(v30)); // 14400
            v33 = 0x7fffffffu & v30; // 14404
            v31 = vcc ? 0x3f800000u : 0x0u; // 1440c
            v31 = asuint((asfloat(v31) * asfloat(v21))); // 14414
            v30 = vcc ? v14 : v31; // 14418
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 1442c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14434
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14434
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14434
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14434
                m0 = true; // 1443c
                v31 = asuint((asfloat(s23) + 1.0f)); // 14444
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 1444c
                v36 = asuint((asfloat(v31) - asfloat(v32))); // 14450
                v31 = 0x3f800000u; // 14454
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 14458
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v32)); // 14460
                    v31 = vcc ? 0x0u : 0xbf800000u; // 14464
                    v31 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 1446c
                }
                else
                {
                    vcc = false; // 14460
                }
                vcc = false; // 1448c
            }
            else
            {
                v32 = asuint(mad(asfloat(v23), asfloat(v17), asfloat(v32))); // 1447c
                v31 = asuint((asfloat(v23) * asfloat(v17))); // 14480
                v30 = asuint((1.0f - asfloat(v30))); // 14484
                v32 = asuint((asfloat(v32) - asfloat(v33))); // 14488
                vcc = (abs(asfloat(v32)) < asfloat(v31)); // 1448c
                v31 = vcc ? v30 : 0x3f800000u; // 14494
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 1449c
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 144a0
            v29 = asuint((asfloat(v15) * asfloat(v29))); // 144a4
            v28 = asuint((asfloat(v15) * asfloat(v28))); // 144a8
            s0 = 0x1b6u; // 144ac
            s1 = 0xc00000u; // 144b0
            s2 = 0x14000000u; // 144b8
            v30 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 144bc
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 144c4
            s3 = 0x0u; // 144cc
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 144d0
            v27 = asuint((asfloat(v15) * asfloat(v27))); // 144d4
            v4 = asuint((asfloat(v31) * asfloat(v4))); // 144d8
            v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v32)), 0.0f).x); // 144dc
            v23 = asuint((asfloat(v15) * asfloat(v23))); // 144e8
            m36 = true; // 144ec
            v31 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 144f0
            vcc = (0.0f > asfloat(v30)); // 144fc
            v33 = 0x7fffffffu & v30; // 14500
            v32 = vcc ? 0x3f800000u : 0x0u; // 14508
            v32 = asuint((asfloat(v32) * asfloat(v21))); // 14510
            v32 = vcc ? v14 : v32; // 14514
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 14528
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14530
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14530
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14530
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14530
                m0 = true; // 14538
                v30 = asuint((asfloat(s23) + 1.0f)); // 14540
                v35 = asuint((asfloat(v30) - asfloat(v33))); // 14548
                v36 = asuint((asfloat(v30) - asfloat(v31))); // 1454c
                v30 = 0x3f800000u; // 14550
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 14554
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v31)); // 1455c
                    v30 = vcc ? 0x0u : 0xbf800000u; // 14560
                    v30 = asuint(mad(asfloat(v32), asfloat(v30), 1.0f)); // 14568
                }
                else
                {
                    vcc = false; // 1455c
                }
                vcc = false; // 14588
            }
            else
            {
                v31 = asuint(mad(asfloat(v23), asfloat(v17), asfloat(v31))); // 14578
                v30 = asuint((asfloat(v23) * asfloat(v17))); // 1457c
                v32 = asuint((1.0f - asfloat(v32))); // 14580
                v31 = asuint((asfloat(v31) - asfloat(v33))); // 14584
                vcc = (abs(asfloat(v31)) < asfloat(v30)); // 14588
                v30 = vcc ? v32 : 0x3f800000u; // 14590
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 14598
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 1459c
            v29 = asuint((asfloat(v15) * asfloat(v29))); // 145a0
            v28 = asuint((asfloat(v15) * asfloat(v28))); // 145a4
            s0 = 0x1b6u; // 145a8
            s1 = 0xc00000u; // 145ac
            s2 = 0x14000000u; // 145b4
            v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 145b8
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 145c0
            s3 = 0x0u; // 145c8
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 145cc
            v27 = asuint((asfloat(v15) * asfloat(v27))); // 145d0
            v4 = asuint((asfloat(v30) * asfloat(v4))); // 145d4
            v32 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 145d8
            v23 = asuint((asfloat(v15) * asfloat(v23))); // 145e4
            m36 = true; // 145e8
            vcc = (0.0f > asfloat(v32)); // 145f0
            v33 = 0x7fffffffu & v32; // 145f4
            v31 = vcc ? 0x3f800000u : 0x0u; // 145fc
            v34 = asuint((asfloat(v31) * asfloat(v21))); // 14604
            v31 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 14608
            v32 = vcc ? v14 : v34; // 14610
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 14624
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1462c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1462c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1462c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1462c
                m0 = true; // 14634
                v30 = asuint((asfloat(s23) + 1.0f)); // 1463c
                v35 = asuint((asfloat(v30) - asfloat(v33))); // 14644
                v36 = asuint((asfloat(v30) - asfloat(v31))); // 14648
                v30 = 0x3f800000u; // 1464c
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 14650
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v31)); // 14658
                    v30 = vcc ? 0x0u : 0xbf800000u; // 1465c
                    v30 = asuint(mad(asfloat(v32), asfloat(v30), 1.0f)); // 14664
                }
                else
                {
                    vcc = false; // 14658
                }
                vcc = false; // 14684
            }
            else
            {
                v31 = asuint(mad(asfloat(v23), asfloat(v17), asfloat(v31))); // 14674
                v30 = asuint((asfloat(v23) * asfloat(v17))); // 14678
                v32 = asuint((1.0f - asfloat(v32))); // 1467c
                v31 = asuint((asfloat(v31) - asfloat(v33))); // 14680
                vcc = (abs(asfloat(v31)) < asfloat(v30)); // 14684
                v30 = vcc ? v32 : 0x3f800000u; // 1468c
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 14694
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 14698
            v29 = asuint((asfloat(v15) * asfloat(v29))); // 1469c
            v28 = asuint((asfloat(v15) * asfloat(v28))); // 146a0
            s0 = 0x1b6u; // 146a4
            s1 = 0xc00000u; // 146a8
            s2 = 0x14000000u; // 146b0
            v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 146b4
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 146bc
            s3 = 0x0u; // 146c4
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 146c8
            v27 = asuint((asfloat(v15) * asfloat(v27))); // 146cc
            v4 = asuint((asfloat(v30) * asfloat(v4))); // 146d0
            v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 146d4
            v23 = asuint((asfloat(v15) * asfloat(v23))); // 146e0
            m36 = true; // 146e4
            v33 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 146e8
            vcc = (0.0f > asfloat(v31)); // 146f4
            v32 = vcc ? 0x3f800000u : 0x0u; // 146f8
            v34 = asuint((asfloat(v32) * asfloat(v21))); // 14700
            v32 = 0x7fffffffu & v31; // 14704
            v31 = vcc ? v14 : v34; // 1470c
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 14720
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14728
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14728
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14728
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14728
                m0 = true; // 14730
                v30 = asuint((asfloat(s23) + 1.0f)); // 14738
                v35 = asuint((asfloat(v30) - asfloat(v32))); // 14740
                v36 = asuint((asfloat(v30) - asfloat(v33))); // 14744
                v30 = 0x3f800000u; // 14748
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 1474c
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v32) < asfloat(v33)); // 14754
                    v30 = vcc ? 0x0u : 0xbf800000u; // 14758
                    v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 14760
                }
                else
                {
                    vcc = false; // 14754
                }
                vcc = false; // 14780
            }
            else
            {
                v33 = asuint(mad(asfloat(v23), asfloat(v17), asfloat(v33))); // 14770
                v30 = asuint((asfloat(v23) * asfloat(v17))); // 14774
                v31 = asuint((1.0f - asfloat(v31))); // 14778
                v32 = asuint((asfloat(v33) - asfloat(v32))); // 1477c
                vcc = (abs(asfloat(v32)) < asfloat(v30)); // 14780
                v30 = vcc ? v31 : 0x3f800000u; // 14788
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 14790
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 14794
            v29 = asuint((asfloat(v15) * asfloat(v29))); // 14798
            v28 = asuint((asfloat(v15) * asfloat(v28))); // 1479c
            s0 = 0x1b6u; // 147a0
            s1 = 0xc00000u; // 147a4
            s2 = 0x14000000u; // 147ac
            v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 147b0
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 147b8
            s3 = 0x0u; // 147c0
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 147c4
            v27 = asuint((asfloat(v15) * asfloat(v27))); // 147c8
            v4 = asuint((asfloat(v30) * asfloat(v4))); // 147cc
            v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 147d0
            v23 = asuint((asfloat(v15) * asfloat(v23))); // 147dc
            m36 = true; // 147e0
            vcc = (0.0f > asfloat(v31)); // 147e8
            v33 = 0x7fffffffu & v31; // 147ec
            v32 = vcc ? 0x3f800000u : 0x0u; // 147f4
            v34 = asuint((asfloat(v32) * asfloat(v21))); // 147fc
            v32 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 14800
            v30 = vcc ? v14 : v34; // 14808
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 1481c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14824
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14824
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14824
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14824
                m0 = true; // 1482c
                v31 = asuint((asfloat(s23) + 1.0f)); // 14834
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 1483c
                v36 = asuint((asfloat(v31) - asfloat(v32))); // 14840
                v31 = 0x3f800000u; // 14844
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 14848
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v32)); // 14850
                    v31 = vcc ? 0x0u : 0xbf800000u; // 14854
                    v31 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 1485c
                }
                else
                {
                    vcc = false; // 14850
                }
                vcc = false; // 1487c
            }
            else
            {
                v32 = asuint(mad(asfloat(v23), asfloat(v17), asfloat(v32))); // 1486c
                v31 = asuint((asfloat(v23) * asfloat(v17))); // 14870
                v30 = asuint((1.0f - asfloat(v30))); // 14874
                v32 = asuint((asfloat(v32) - asfloat(v33))); // 14878
                vcc = (abs(asfloat(v32)) < asfloat(v31)); // 1487c
                v31 = vcc ? v30 : 0x3f800000u; // 14884
            }
            v30 = asuint((asfloat(v24) + asfloat(v29))); // 1488c
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 14890
            v29 = asuint((asfloat(v15) * asfloat(v29))); // 14894
            v28 = asuint((asfloat(v15) * asfloat(v28))); // 14898
            s0 = 0x1b6u; // 1489c
            s1 = 0xc00000u; // 148a0
            s2 = 0x14000000u; // 148a8
            v24 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v30))); // 148ac
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 148b4
            s3 = 0x0u; // 148bc
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 148c0
            v27 = asuint((asfloat(v15) * asfloat(v27))); // 148c4
            m36 = true; // 148c8
            v33 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v32)), 0.0f).x); // 148cc
            v32 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 148d8
            vcc = (0.0f > asfloat(v33)); // 148e4
            v33 = 0x7fffffffu & v33; // 148e8
            v24 = vcc ? 0x3f800000u : 0x0u; // 148f0
            v34 = asuint((asfloat(v24) * asfloat(v21))); // 148f8
            v24 = asuint((asfloat(v31) * asfloat(v4))); // 148fc
            v4 = asuint((asfloat(v15) * asfloat(v23))); // 14900
            v23 = vcc ? v14 : v34; // 14904
            if (0xffffffffu == v19)
            {
                v34 = vcc ? v18 : v5; // 14918
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14920
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14920
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14920
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14920
                m0 = true; // 14928
                v31 = asuint((asfloat(s23) + 1.0f)); // 14930
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 14938
                v36 = asuint((asfloat(v31) - asfloat(v32))); // 1493c
                v31 = 0x3f800000u; // 14940
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 14944
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v32)); // 1494c
                    v31 = vcc ? 0x0u : 0xbf800000u; // 14950
                    v31 = asuint(mad(asfloat(v23), asfloat(v31), 1.0f)); // 14958
                }
                else
                {
                    vcc = false; // 1494c
                }
                vcc = false; // 14978
            }
            else
            {
                v32 = asuint(mad(asfloat(v4), asfloat(v17), asfloat(v32))); // 14968
                v31 = asuint((asfloat(v4) * asfloat(v17))); // 1496c
                v23 = asuint((1.0f - asfloat(v23))); // 14970
                v32 = asuint((asfloat(v32) - asfloat(v33))); // 14974
                vcc = (abs(asfloat(v32)) < asfloat(v31)); // 14978
                v31 = vcc ? v23 : 0x3f800000u; // 14980
            }
            v23 = asuint((asfloat(v30) + asfloat(v29))); // 14988
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 1498c
            v29 = asuint((asfloat(v15) * asfloat(v29))); // 14990
            v28 = asuint((asfloat(v15) * asfloat(v28))); // 14994
            s0 = 0x1b6u; // 14998
            s1 = 0xc00000u; // 1499c
            s2 = 0x14000000u; // 149a4
            v23 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v23))); // 149a8
            v25 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 149ac
            s3 = 0x0u; // 149b0
            v25 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // 149b4
            v23 = asuint((asfloat(v26) + asfloat(v27))); // 149c0
            v26 = asuint((asfloat(v15) * asfloat(v27))); // 149c4
            m24 = true; // 149c8
            v23 = asuint(mad(asfloat(v26), asfloat(v6), asfloat(v23))); // 149cc
            vcc = (0.0f > asfloat(v25)); // 149d4
            v28 = vcc ? 0x3f800000u : 0x0u; // 149d8
            v27 = asuint((asfloat(v28) * asfloat(v21))); // 149e0
            v21 = asuint((asfloat(v31) * asfloat(v24))); // 149e4
            v24 = 0x7fffffffu & v25; // 149e8
            v6 = vcc ? v14 : v27; // 149f0
            if (0xffffffffu == v19)
            {
                v5 = vcc ? v18 : v5; // 14a04
                v4 = 0x3f800000u; // 14a08
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14a10
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14a10
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14a10
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14a10
                m0 = true; // 14a18
                v17 = asuint((asfloat(s23) + 1.0f)); // 14a20
                v14 = asuint((asfloat(v17) - asfloat(v24))); // 14a28
                v15 = asuint((asfloat(v17) - asfloat(v23))); // 14a2c
                v5 = asuint((asfloat(v5) * asfloat(v14))); // 14a30
                if (asfloat(v15) < asfloat(v5))
                {
                    vcc = (asfloat(v24) < asfloat(v23)); // 14a38
                    v4 = vcc ? 0x0u : 0xbf800000u; // 14a3c
                    v4 = asuint(mad(asfloat(v6), asfloat(v4), 1.0f)); // 14a44
                }
                else
                {
                    vcc = false; // 14a38
                }
                vcc = false; // 14a68
            }
            else
            {
                v4 = asuint((asfloat(v15) * asfloat(v4))); // 14a54
                v6 = asuint((1.0f - asfloat(v6))); // 14a58
                v23 = asuint(mad(asfloat(v4), asfloat(v17), asfloat(v23))); // 14a5c
                v4 = asuint((asfloat(v4) * asfloat(v17))); // 14a60
                v5 = asuint((asfloat(v23) - asfloat(v24))); // 14a64
                vcc = (abs(asfloat(v5)) < asfloat(v4)); // 14a68
                v4 = vcc ? v6 : 0x3f800000u; // 14a70
            }
            v4 = asuint((asfloat(v4) * asfloat(v21))); // 14a78
        }
    }
    if (g23t)
    {
        v5 = asuint((-1.0f + asfloat(v4))); // 14a80
        v6 = asuint(saturate((asfloat(v13) * asfloat(v16)))); // 14a84
        v5 = asuint(mad(asfloat(v5), asfloat(v12), 1.0f)); // 14a8c
        v4 = asuint((asfloat(v4) - asfloat(v5))); // 14a94
        v5 = asuint(saturate(mad(asfloat(v4), asfloat(v6), asfloat(v5)))); // 14a98
        v22 = asuint((asfloat(v5) * asfloat(v22))); // 14aa0
    }
    if (g15f)
    {
        v4 = asuint((1.0f - asfloat(v22))); // 14ab0
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 14ab8
        v22 = asuint(mad(asfloat(s0), asfloat(v4), asfloat(v22))); // 14ac4
    }
    if (g1t)
    {
        v4 = asuint(sqrt(asfloat(v11))); // 14adc
        vcc = (0x0u != v7); // 14ae0
        v11 = v8; // 14ae4
        scc = vcc; // 14ae8
        v5 = v4; // 14aec
        v6 = v4; // 14af0
        v7 = v4; // 14af4
        rwtex(e_0_7e0)[uint2(v1, v0)] = float4(asfloat(v4), asfloat(v5), asfloat(v6), asfloat(v7)); // 14afc
        rwtex(e_0_7c0)[uint2(v1, v0)] = float4(asfloat(v8), asfloat(v9), asfloat(v10), asfloat(v11)); // 14b08
        if (scc)
        {
            mark = true; // 14b18
        }
        v4 = asuint(sqrt(asfloat(v22))); // 14bcc
        v5 = v4; // 14bd0
        v6 = v4; // 14bd4
        v7 = v4; // 14bd8
        rwtex(e_0_7e0)[uint2(v20, v0)] = float4(asfloat(v4), asfloat(v5), asfloat(v6), asfloat(v7)); // 14bdc
        rwtex(e_0_7c0)[uint2(v20, v0)] = float4(asfloat(v8), asfloat(v9), asfloat(v10), asfloat(v11)); // 14be8
    }

    // The tile's mark: where some thread of the console wave has it, bit 14 of the tile's word in the list.
    if (WaveActiveAnyTrue(mark) && WaveIsFirstLane())
    {
        uint2 wh = uint2(asfloat(buf(e_1_80).Load2(b_1_80 + 0x44u)));
        uint nx = (wh.x + 15u) >> 4u, ny = (wh.y + 15u) >> 4u;
        InterlockedOr(tile_list(e_0_780)[min((nx * (s87 >> 4u) + (s86 >> 4u)) + ((ny * nx) << 1u), MAX_INDEX)], 0x4000u);
    }
}
