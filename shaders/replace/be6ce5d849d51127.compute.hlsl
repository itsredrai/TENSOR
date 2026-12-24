// be6ce5d849d51127, compute: CS_ShadowRenderTiledCascadesCB, the checkerboard form of 191ecaed66eea3b1 (the note
// there says what the program reads and writes). One group of 8 x 16 threads a tile of 16 x 16 pixels in the title's
// list; a thread has two neighbours in a row, the frame and the row say which of them is the first. It finds the
// shadow of the first. The second gets the same where the depths of the two, or of the whole wave, are within 1 % of
// each other (0x8a34-0x8a78), and its own from the second half of the program (0x8b44-0x11500) where they are not, or
// where they are not and bit 6 of the tile's flags says so (0x8ab0). Both go to both targets (table 0 +0x7e0,
// +0x7c0). A tile with the mark (0x11548) gets bit 14 of its word in the list.
//
// Why by hand. The translation runs the console wave's 64 lanes as host threads and keeps what the console keeps for
// a wave through group memory: 167 barriers and 340 wave operations stand between its instructions, and every thread
// runs every branch some lane takes ("without skips, scalars followed", emit/by_hash/stripped_gone.rs). The result of
// a lane depends on the other lanes at nine places only. Here a thread runs its own lane's branches and nothing else,
// and meets the others at those nine: ten barriers. On a GTX 1650, 2800 tiles (1114 x 632 pixels) of a made-up world
// took 0.50 ms for 3.00, worlds with thrown constants 0.41 to 0.84 for 2.57 to 3.30; in the game the translation took
// 1.06 ms a frame in balanced.
//
// The code. A script made it from the console's listing: each console instruction is one statement with its address,
// in the listing's order. v<n> and s<n> hold the 32 bits of a register, m<n> this lane's bit of the lane mask in
// s[n:n+1], vcc its bit of VCC. EXEC is not a variable: a lane outside EXEC does nothing, so the script followed a
// lane in and out of EXEC through every branch and wrote the paths as nested ifs and two loops. Next to nothing had
// to be written twice for it (4 statements of 10,606). g<n>t and g<n>f are such conditions kept for later: the code
// about one of the nine places stands at the top level of main, where every thread of the group passes, and only the
// lanes that are there on the console take part in what it does.
//
// Where a lane needs its wave (`own`, threads 64 w to 64 w + 63), through wave_words, cleared at the start:
// - 0x2430, 0x6038, 0xac64, 0xeab0: does every lane there hold the first lane's value? v_readfirstlane, v_cmp_eq and
//   a count of the unequal. Here the least and the greatest of the lanes' values as numbers, equal where all are. A
//   NaN, which equals nothing, sets them apart, and -0 counts as +0, as in the compare.
// - 0x47f8, 0x8400, 0xcf94, 0x10d1c: has some lane its bit of VCC (a depth sample below 0)? A lane that has writes 1.
// - 0x8980: the least and the greatest of the pixels' depths over the wave, found on the console with v_readlane in
//   two chains; here InterlockedMin and InterlockedMax of the floats as numbers of the same order.
// - The tile's word (0x00-0xf8), and the flags in the texture of table 1 +0xa0 (0x8af8), which the first lane reads
//   for all: the address is the same in every lane, so each thread reads for itself.
// - 0x11548: the mark, where some lane has it. An atomic OR from each host wave that holds such a lane.
// Nothing here depends on how wide a host wave is.
//
// Arithmetic. As the translation's: tiled_cascades_checkerboard.hlsli has the operations HLSL does otherwise. Sums
// and products are left to the compiler (no `precise`), for the translation leaves them to the driver. v_mad_f32 is
// mad; where another instruction makes the same product it is `a * b + c`, for there the translation has one product
// for both and does not join it with a sum. v_mul_legacy_f32 keeps its test where a factor comes from a reciprocal, a
// root, an exponent or a logarithm; elsewhere it is a plain product, as in the translation.
//
// Compared with the translation on the card, bit by bit, by a program that runs both on the same views: 4096 scenes
// of 250 x 155 pixels under eight seeds (a made-up world with four cascades and its constants, the same with some
// constants thrown, and constants thrown altogether; both phases of the checkerboard, tiles in any order with any
// flags, views in place and in the heap view). No tile's word differs, and no pixel of the first target. In the
// second 0.15 % of 159 million pixels have other bits: the last ones of a float, which dxc and the driver may round
// otherwise. Where such a bit moves a sample of a filter it shows: 354 pixels are more than 1/1024 apart and 46 more
// than 1/255, the furthest 0.03 of a shadow that goes from 0 to 1 (two pixels of a wild world, themselves far above
// 1, 2.5). Of 1536 more scenes under other seeds one stands out: its thrown constants (bytes 104, 120, 152 and 272 of
// table 1 +0x120) put a number below 0 under the square root at 0xfa1c, and two pixels are lit in the translation and
// have no number here, as the note of 922e1d0ee1e19a85 says of its 0xe858. With numbers that have a root that scene is
// alike to the bit. The same constants are under the roots at 0x3444, 0x704c and 0xbbd8; the other roots' numbers are
// sums of squares and the shadow itself.
//
// The scenes reached 1007 of the 1022 outcomes of the code's branches. Those they did not are at 0x9bc and 0x9298
// (material 27, whose flags leave the program before: no input gets there) and at 0xbbc, 0x13d4, 0x18b0, 0x25d4,
// 0x2c50, 0x33e4, 0x9490, 0x9c3c, 0xa118, 0xa6c8, 0xadfc, 0xb3fc and 0xbb74, one way each. For them the file was run
// against the listing on the processor, a console wave of 64 lanes at a time, with thrown memory and a thrown outcome
// for every compare of floats: in 6000 waves every lane wrote the same bits to the same vector registers and targets in
// the same order, and every compare and branch went both ways but four, whose outcome earlier ones settle (0x9c0,
// 0xbc0, 0x929c, 0x9494).

#include "tiled_cascades_checkerboard.hlsli"

// Words of group memory for one console wave (64 threads), twice: what the exchanges below pass.
#define WORDS 14u
groupshared uint wave_words[2u * WORDS];
uint word_start(uint slot)
{
    if (slot == 0u) return 0xffffffffu;
    if (slot == 1u) return 0u;
    if (slot == 2u) return 0u;
    if (slot == 3u) return 0xffffffffu;
    if (slot == 4u) return 0u;
    if (slot == 5u) return 0u;
    if (slot == 6u) return order_of(asfloat(0x7f800000u));
    if (slot == 7u) return order_of(asfloat(0xff800000u));
    if (slot == 8u) return 0xffffffffu;
    if (slot == 9u) return 0u;
    if (slot == 10u) return 0u;
    if (slot == 11u) return 0xffffffffu;
    if (slot == 12u) return 0u;
    if (slot == 13u) return 0u;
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
        v62 = 0u, v63 = 0u, v64 = 0u, v65 = 0u, v66 = 0u, v67 = 0u, v68 = 0u, v69 = 0u, v70 = 0u, v71 = 0u;
    uint s0 = 0u, s1 = 0u, s2 = 0u, s3 = 0u, s7 = 0u, s8 = 0u, s9 = 0u, s10 = 0u, s11 = 0u, s12 = 0u, s13 = 0u, s14 = 0u,
        s15 = 0u, s16 = 0u, s17 = 0u, s18 = 0u, s19 = 0u, s20 = 0u, s21 = 0u, s22 = 0u, s23 = 0u, s24 = 0u, s25 = 0u, s26 = 0u,
        s27 = 0u, s28 = 0u, s29 = 0u, s30 = 0u, s31 = 0u, s32 = 0u, s33 = 0u, s34 = 0u, s35 = 0u, s36 = 0u, s37 = 0u, s38 = 0u,
        s39 = 0u, s40 = 0u, s41 = 0u, s42 = 0u, s43 = 0u, s44 = 0u, s45 = 0u, s46 = 0u, s47 = 0u, s48 = 0u, s49 = 0u, s50 = 0u,
        s51 = 0u, s52 = 0u, s53 = 0u, s54 = 0u, s55 = 0u, s58 = 0u, s59 = 0u, s66 = 0u, s67 = 0u, s68 = 0u, s69 = 0u, s70 = 0u,
        s71 = 0u, s72 = 0u, s73 = 0u, s74 = 0u, s75 = 0u, s76 = 0u, s77 = 0u, s78 = 0u, s79 = 0u, s82 = 0u, s83 = 0u, s84 = 0u,
        s86 = 0u, s87 = 0u, s88 = 0u, s89 = 0u, s90 = 0u, s91 = 0u, s92 = 0u;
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
    v16 = (v1 & 0x1u) | v6; // 13c
    v1 = s86 + v16; // 144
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
        v36 = uint(asfloat(v38)); // 198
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
        { float4 t = tex(e_0_680).Load(int3(int2(v36, v5), 0)); v11 = asuint(t.x); v12 = asuint(t.y); v13 = asuint(t.z); v14 = asuint(t.w); } // 1e8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 0u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 1f4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 16u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 1f4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 200
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 200
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 200
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 200
        v17 = asuint(tex(e_0_3c0).Load(int3(int2(v36, v5), 0)).w); // 208
        { float4 t = tex(e_0_560).Load(int3(int2(v36, v5), 0)); v7 = asuint(t.x); v8 = asuint(t.z); v9 = asuint(t.w); } // 214
        v19 = asuint(tex(e_0_540).Load(int3(int2(v36, v5), 0)).x); // 220
        v4 = asuint((asfloat(s79) * asfloat(v15))); // 22c
        v20 = asuint(mad(asfloat(v10), 2.0f, -1.0f)); // 230
        { float4 t = tex(e_0_440).Load(int3(int2(v36, v5), 0)); v49 = asuint(t.y); v50 = asuint(t.z); v51 = asuint(t.w); } // 238
        v31 = utex(e_0_320).Load(int3(int2(v36, v5), 0)).y; // 244
        v21 = asuint((asfloat(s89) * 0.5f)); // 250
        v18 = asuint((asfloat(v15) * asfloat(s79) + asfloat(v4))); // 258
        m56 = scc; // 260
        s0 = s84 & 0x8u; // 264
        scc = s0 != 0u; // 264
        s90 = v21; // 268
        scc = s0 == 0x0u; // 26c
        m0 = true; // 270
        m58 = scc; // 274
        v15 = asuint((asfloat(s82) + asfloat(v20))); // 27c
        v20 = asuint(mad(asfloat(v4), 2.0f, -1.0f)); // 280
        v23 = asuint((5.759042f * asfloat(s90))); // 288
        v15 = asuint((asfloat(s11) * asfloat(v15))); // 294
        v20 = asuint((asfloat(s83) - asfloat(v20))); // 298
        v21 = asuint((asfloat(s8) * asfloat(v15))); // 29c
        v20 = asuint((asfloat(s15) * asfloat(v20))); // 2a0
        v22 = asuint((asfloat(s9) * asfloat(v15))); // 2a4
        v15 = asuint((asfloat(s10) * asfloat(v15))); // 2a8
        v21 = asuint(mad(asfloat(s12), asfloat(v20), asfloat(v21))); // 2ac
        v22 = asuint(mad(asfloat(s13), asfloat(v20), asfloat(v22))); // 2b0
        v15 = asuint(mad(asfloat(s14), asfloat(v20), asfloat(v15))); // 2b4
        v41 = asuint((asfloat(v21) - asfloat(s16))); // 2b8
        v43 = asuint((asfloat(v22) - asfloat(s17))); // 2bc
        v40 = asuint((asfloat(v15) - asfloat(s18))); // 2c0
        v46 = asuint((asfloat(s40) * asfloat(v41))); // 2c4
        v47 = asuint((asfloat(s41) * asfloat(v41))); // 2c8
        v45 = asuint((asfloat(s42) * asfloat(v41))); // 2cc
        v46 = asuint(mad(asfloat(s44), asfloat(v43), asfloat(v46))); // 2d0
        v47 = asuint(mad(asfloat(s45), asfloat(v43), asfloat(v47))); // 2d4
        v45 = asuint(mad(asfloat(s46), asfloat(v43), asfloat(v45))); // 2d8
        v46 = asuint(mad(asfloat(s72), asfloat(v40), asfloat(v46))); // 2dc
        v47 = asuint(mad(asfloat(s73), asfloat(v40), asfloat(v47))); // 2e0
        v45 = asuint(mad(asfloat(s74), asfloat(v40), asfloat(v45))); // 2e4
        v12 = asuint((255.0f * asfloat(v12))); // 2ec
        v13 = asuint((255.0f * asfloat(v13))); // 2f4
        v17 = asuint((255.0f * asfloat(v17))); // 300
        v8 = asuint((255.0f * asfloat(v8))); // 30c
        v12 = uint(asfloat(v12)); // 314
        v13 = uint(asfloat(v13)); // 318
        v9 = asuint((255.0f * asfloat(v9))); // 31c
        v20 = asuint(mad(asfloat(v7), 2.0f, -1.0f)); // 324
        v8 = uint(asfloat(v8)); // 32c
        v17 = uint(asfloat(v17)); // 330
        v12 = (v13 << (0x8u & 31u)) | v12; // 334
        v13 = asuint((255.0f * asfloat(v14))); // 33c
        v9 = uint(asfloat(v9)); // 344
        v20 = asuint((asfloat(v20) * abs(asfloat(v20)))); // 348
        v44 = 0x1fu & v17; // 350
        v13 = uint(asfloat(v13)); // 354
        v42 = (v9 << (0x8u & 31u)) | v8; // 358
        v48 = asuint((asfloat(v20) * asfloat(v23))); // 360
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
        v23 = vcc ? asuint((-asfloat(v8))) : v8; // 3c0
        vcc = (0.0f <= asfloat(v12)); // 3c8
        v9 = asuint((asfloat(v13) + asfloat(v23))); // 3cc
        v23 = vcc ? asuint((-asfloat(v8))) : v8; // 3d0
        v8 = 0x7fffffffu & v19; // 3dc
        v13 = asuint((0.0f - asfloat(s18))); // 3e4
        v23 = asuint((asfloat(v12) + asfloat(v23))); // 3ec
        v12 = asuint((asfloat(v9) * asfloat(v9))); // 3f0
        v12 = asuint(mad(asfloat(v23), asfloat(v23), asfloat(v12))); // 3f4
        v12 = asuint(mad(asfloat(v14), asfloat(v14), asfloat(v12))); // 3f8
        v12 = asuint(rsqrt(asfloat(v12))); // 3fc
        v24 = asuint((asfloat(v14) * asfloat(v12))); // 400
        v23 = asuint((asfloat(v23) * asfloat(v12))); // 404
        v25 = asuint((asfloat(v9) * asfloat(v12))); // 408
        v14 = asuint((0.0f - asfloat(s16))); // 40c
        v12 = asuint((0.0f - asfloat(s17))); // 414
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
        v9 = asuint((asfloat(s76) + -1.0f)); // 62c
        v15 = asuint(float(int(v5))); // 634
        v21 = asuint((asfloat(s77) + -1.0f)); // 638
        v22 = asuint(float(int(v36))); // 640
        s92 = v9; // 64c
        v52 = v51; // 654
        vcc = (asfloat(v15) == asfloat(v21)); // 658
        v9 = uint(int(asfloat(v21))); // 65c
        m24 = true; // 660
        v19 = uint(int(asfloat(s92))); // 664
        v17 = vcc ? 0xffffffffu : 0x1u; // 668
        vcc = (asfloat(s92) == asfloat(v22)); // 670
        v20 = med3_i(v5, 0x0u, v9); // 674
        s77 = v19; // 67c
        v21 = v17 + v5; // 680
        v30 = vcc ? 0xffffffffu : 0x1u; // 684
        v28 = asuint(float(int(v17))); // 68c
        v19 = med3_i(v21, 0x0u, v9); // 690
        v27 = v30 + v36; // 698
        v21 = med3_i(v36, 0x0u, s77); // 69c
        v29 = asuint(float(int(v30))); // 6a4
        v33 = asuint((asfloat(v28) + asfloat(v28))); // 6a8
        vcc = (v30 != v17); // 6ac
        v9 = med3_i(v27, 0x0u, s77); // 6b0
        v28 = asuint((asfloat(v29) + asfloat(v29))); // 6b8
        v30 = vcc ? 0xbf800000u : 0x3f800000u; // 6bc
        v9 = asuint(tex(e_0_540).Load(int3(int2(v9, v20), 0)).x); // 6c8
        v27 = asuint(tex(e_0_540).Load(int3(int2(v21, v19), 0)).x); // 6d4
        v21 = asuint((0.5f + asfloat(v15))); // 6e8
        v15 = asuint((0.5f + asfloat(v22))); // 6ec
        v22 = asuint((asfloat(s79) * asfloat(v21))); // 6f0
        v15 = asuint((asfloat(s78) * asfloat(v15))); // 6f4
        v22 = asuint(mad(asfloat(v22), -2.0f, 1.0f)); // 6f8
        v15 = asuint(mad(asfloat(v15), 2.0f, -1.0f)); // 700
        v29 = asuint(mad(0.0f, asfloat(s79), asfloat(v22))); // 708
        v34 = asuint(mad((-asfloat(s78)), 0.0f, asfloat(v15))); // 710
        v22 = asuint(mad(asfloat(s79), (-asfloat(v33)), asfloat(v22))); // 718
        v15 = asuint(mad(asfloat(s78), asfloat(v28), asfloat(v15))); // 720
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 8u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 728
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 24u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 728
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 40u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 730
        v32 = asuint((asfloat(s9) + 1.0f)); // 73c
        v28 = asuint((asfloat(s11) * asfloat(v29))); // 744
        v35 = asuint((asfloat(s11) * asfloat(v22))); // 748
        v37 = asuint((asfloat(s14) * asfloat(v22))); // 74c
        v22 = asuint((asfloat(s49) * asfloat(v22))); // 750
        s91 = v32; // 754
        v32 = asuint((asfloat(s14) * asfloat(v29))); // 758
        v29 = asuint((asfloat(s49) * asfloat(v29))); // 75c
        v28 = asuint(mad(asfloat(s10), asfloat(v15), asfloat(v28))); // 760
        v35 = asuint(mad(asfloat(s10), asfloat(v34), asfloat(v35))); // 764
        v8 = asuint((asfloat(s91) - asfloat(v8))); // 768
        v32 = asuint(mad(asfloat(s13), asfloat(v15), asfloat(v32))); // 76c
        v29 = asuint(mad(asfloat(s48), asfloat(v15), asfloat(v29))); // 770
        v37 = asuint(mad(asfloat(s13), asfloat(v34), asfloat(v37))); // 774
        v22 = asuint(mad(asfloat(s48), asfloat(v34), asfloat(v22))); // 778
        v8 = asuint((1.0f / asfloat(v8))); // 77c
        v35 = asuint((asfloat(s12) + asfloat(v35))); // 780
        v34 = asuint((asfloat(s50) + asfloat(v29))); // 784
        v32 = asuint((asfloat(s15) + asfloat(v32))); // 788
        v22 = asuint((asfloat(s50) + asfloat(v22))); // 78c
        v37 = asuint((asfloat(s15) + asfloat(v37))); // 790
        v9 = asuint((asfloat(s91) - abs(asfloat(v9)))); // 798
        v27 = asuint((asfloat(s91) - abs(asfloat(v27)))); // 7a4
        v15 = asuint((1.0f / asfloat(v9))); // 7ac
        v9 = asuint((asfloat(s8) * asfloat(v8))); // 7b0
        v8 = asuint((asfloat(s12) + asfloat(v28))); // 7b4
        v39 = asuint((1.0f / asfloat(v27))); // 7b8
        v28 = asuint(mad(asfloat(v41), asfloat(v9), 0.0f)); // 7bc
        v27 = asuint(mad(asfloat(v40), asfloat(v9), 0.0f)); // 7c4
        v29 = asuint(mad(asfloat(v43), asfloat(v9), 0.0f)); // 7cc
        v15 = asuint((asfloat(s8) * asfloat(v15))); // 7d4
        v39 = asuint((asfloat(s8) * asfloat(v39))); // 7d8
        v34 = asuint(mad(asfloat(v15), asfloat(v34), (-asfloat(v27)))); // 7dc
        v8 = asuint(mad(asfloat(v15), asfloat(v8), (-asfloat(v28)))); // 7e4
        v15 = asuint(mad(asfloat(v15), asfloat(v32), (-asfloat(v29)))); // 7ec
        v35 = asuint(mad(asfloat(v39), asfloat(v35), (-asfloat(v28)))); // 7f4
        v22 = asuint(mad(asfloat(v39), asfloat(v22), (-asfloat(v27)))); // 7fc
        v37 = asuint(mad(asfloat(v39), asfloat(v37), (-asfloat(v29)))); // 804
        v32 = asuint((asfloat(v34) * asfloat(v35))); // 80c
        v39 = asuint((asfloat(v15) * asfloat(v22))); // 810
        v22 = asuint(mad(asfloat(v8), asfloat(v22), (-asfloat(v32)))); // 814
        v8 = asuint((asfloat(v8) * asfloat(v37))); // 81c
        v32 = asuint(mad(asfloat(v34), asfloat(v37), (-asfloat(v39)))); // 820
        v39 = asuint((1.0f - asfloat(v11))); // 828
        v11 = 0x80u & v26; // 82c
        v34 = asuint((asfloat(v22) * asfloat(v22))); // 834
        v8 = asuint(mad(asfloat(v15), asfloat(v35), (-asfloat(v8)))); // 838
        v34 = asuint(mad(asfloat(v32), asfloat(v32), asfloat(v34))); // 840
        v34 = asuint(mad(asfloat(v8), asfloat(v8), asfloat(v34))); // 844
        v15 = asuint(rsqrt(asfloat(v34))); // 848
        v22 = asuint((asfloat(v15) * asfloat(v22))); // 84c
        v32 = asuint((asfloat(v15) * asfloat(v32))); // 850
        v8 = asuint((asfloat(v15) * asfloat(v8))); // 854
        v34 = asuint((asfloat(v30) * asfloat(v22))); // 858
        v15 = asuint((asfloat(v30) * asfloat(v32))); // 85c
        v8 = asuint((asfloat(v30) * asfloat(v8))); // 860
        v22 = asuint((asfloat(v34) * asfloat(v34))); // 864
        v22 = asuint(mad(asfloat(v15), asfloat(v15), asfloat(v22))); // 868
        v22 = asuint(mad(asfloat(v8), asfloat(v8), asfloat(v22))); // 86c
        v30 = asuint(rsqrt(asfloat(v22))); // 870
        v22 = asuint((asfloat(s79) * asfloat(v33))); // 874
        v33 = asuint((asfloat(v30) * asfloat(v34))); // 878
        v35 = asuint((asfloat(v30) * asfloat(v15))); // 87c
        v34 = asuint((asfloat(v30) * asfloat(v8))); // 880
        if (0x0u == v11)
        {
            v8 = 0x2400u & v26; // 88c
            m26 = true; // 894
            if (0x0u == v8)
            {
                v8 = 0x5u & v26; // 8a0
                v7 = 0x0u; // 8a4
                m8 = true; // 8a8
                if (0x5u != v8)
                {
                    v7 = 0x8001u & v26; // 8b4
                    v8 = 0x3u & v26; // 8bc
                    v11 = 0x1001u & v26; // 8c0
                    m2 = (0x8001u == v7); // 8c8
                    vcc = (0x3u == v8); // 8d4
                    m0 = (0x1001u == v11); // 8d8
                    v7 = 0x0u; // 8e4
                    m2 = (m2 || vcc); // 8e8
                    m0 = (m0 || m2); // 8ec
                    m0 = !m0; // 8f0
                    m2 = true; // 8f4
                    if (m0)
                    {
                        v7 = 0xcu & v26; // 8fc
                        m10 = true; // 900
                        if (0xcu == v7)
                        {
                            v7 = 0x10u | v26; // 908
                            vcc = (0.0f < asfloat(v51)); // 90c
                            v8 = vcc ? v7 : v26; // 910
                        }
                        else
                        {
                            vcc = false; // 90c
                            v7 = 0xau & v26; // 91c
                            m12 = true; // 920
                            if (0xau == v7)
                            {
                                v7 = 0x10u | v26; // 928
                                vcc = (0.0f < asfloat(v51)); // 92c
                                v8 = vcc ? v7 : v26; // 930
                            }
                            else
                            {
                                vcc = false; // 92c
                                v8 = 0x8040u & v26; // 93c
                                v7 = 0x0u; // 944
                                m14 = true; // 948
                                if (0x8040u != v8)
                                {
                                    v7 = 0x1000u & v26; // 958
                                    m16 = true; // 960
                                    if (0x0u == v7)
                                    {
                                        v7 = 0x10u & v26; // 96c
                                        m18 = true; // 970
                                        if (0x0u == v7)
                                        {
                                            v11 = 0x4201u & v26; // 97c
                                            v7 = 0x0u; // 984
                                            v8 = v26; // 988
                                            m20 = true; // 98c
                                            if (0x0u == v11)
                                            {
                                                vcc = (0x0u != v26); // 994
                                                m0 = (0.0f < asfloat(v51)); // 998
                                                v8 = 0x10u | v26; // 9a0
                                                vcc = (m0 && vcc); // 9a4
                                                v7 = vcc ? v51 : 0x0u; // 9a8
                                                v8 = vcc ? v8 : v26; // 9ac
                                            }
                                            else
                                            {
                                                vcc = false; // 994
                                                m0 = false; // 998
                                                vcc = false; // 9a4
                                            }
                                        }
                                        else
                                        {
                                            m0 = true; // 9bc
                                            if (0x1bu == v44)
                                            {
                                                v7 = asuint((255.0f * asfloat(v51))); // 9c4
                                                v7 = uint(asfloat(v7)); // 9cc
                                                v7 = (v7 >> 4u) & 0xfu; // 9d0
                                                v7 = asuint(float(v7 & 0xffu)); // 9d8
                                                v52 = asuint((0.06666667f * asfloat(v7))); // 9dc
                                            }
                                            v8 = v26; // 9e8
                                            v7 = v52; // 9ec
                                        }
                                    }
                                    else
                                    {
                                        v8 = 0x20010u & v26; // 9fc
                                        v7 = 0x0u; // a04
                                        m0 = true; // a08
                                        if (0x20010u == v8)
                                        {
                                            v7 = asuint((255.0f * asfloat(v51))); // a14
                                            v7 = uint(asfloat(v7)); // a1c
                                            v7 = (v7 >> 4u) & 0xfu; // a20
                                            v7 = asuint(float(v7 & 0xffu)); // a28
                                            v7 = asuint((0.06666667f * asfloat(v7))); // a2c
                                        }
                                        v8 = v26; // a38
                                    }
                                    v26 = v8; // a40
                                }
                                v8 = v26; // a48
                                v52 = v7; // a4c
                            }
                        }
                        v26 = v8; // a54
                        v7 = v52; // a58
                    }
                }
            }
            else
            {
                v8 = asuint(float(v5)); // a80
                v11 = asuint(float(v36)); // a84
                v11 = asuint(mad(asfloat(s76), asfloat(v8), asfloat(v11))); // a88
                v8 = uint(asfloat(v11)); // a8c
                v11 = v8 >> (0x5u & 31u); // a90
                v8 = 0x1u << (v8 & 31u); // a94
                { float4 t = tex(e_0_480).Load(int3(int2(v36, v5), 0)); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // aa0
                m16 = true; // ab0
                v37 = typed(e_0_a0, v11); // ab4
                { float4 t = tex(e_0_740).Load(int3(int2(v36, v5), 0)); v51 = asuint(t.x); v52 = asuint(t.y); v53 = asuint(t.z); v54 = asuint(t.w); } // abc
                v11 = asuint((255.0f * asfloat(v55))); // acc
                v15 = asuint((255.0f * asfloat(v56))); // ad4
                v30 = asuint((255.0f * asfloat(v57))); // adc
                v57 = 0x2000u & v26; // ae4
                v8 = v8 & v37; // af0
                v11 = uint(asfloat(v11)); // af4
                v15 = uint(asfloat(v15)); // af8
                v30 = uint(asfloat(v30)); // afc
                v11 = (v15 << (0x8u & 31u)) | v11; // b00
                v15 = (v30 << (0x10u & 31u)) | v11; // b08
                v11 = 0xfffu & v11; // b10
                v15 = (v15 >> 12u) & 0xfffu; // b18
                v11 = asuint(float(v11)); // b20
                v15 = asuint(float(v15)); // b24
                v11 = asuint((0.00024420026f * asfloat(v11))); // b28
                v15 = asuint((0.00024420026f * asfloat(v15))); // b30
                v11 = asuint(mad(asfloat(v11), 2.0f, -1.0f)); // b38
                v15 = asuint(mad(asfloat(v15), 2.0f, -1.0f)); // b40
                v30 = asuint((1.0f - abs(asfloat(v11)))); // b48
                vcc = (0.0f <= asfloat(v15)); // b50
                v30 = asuint((asfloat(v30) - abs(asfloat(v15)))); // b54
                v32 = asuint(saturate((-asfloat(v30)))); // b5c
                v55 = vcc ? asuint((-asfloat(v32))) : v32; // b64
                vcc = (0.0f <= asfloat(v11)); // b6c
                v55 = asuint((asfloat(v15) + asfloat(v55))); // b70
                v32 = vcc ? asuint((-asfloat(v32))) : v32; // b74
                v15 = asuint((asfloat(v55) * asfloat(v55))); // b7c
                v11 = asuint((asfloat(v11) + asfloat(v32))); // b80
                v15 = asuint(mad(asfloat(v11), asfloat(v11), asfloat(v15))); // b84
                v15 = asuint(mad(asfloat(v30), asfloat(v30), asfloat(v15))); // b88
                v56 = asuint(rsqrt(asfloat(v15))); // b8c
                v15 = asuint((1.0f - asfloat(v58))); // b90
                v11 = asuint((asfloat(v11) * asfloat(v56))); // b94
                v32 = asuint((asfloat(v55) * asfloat(v56))); // b98
                v30 = asuint((asfloat(v30) * asfloat(v56))); // b9c
                if (0x0u == v57)
                {
                    v37 = v26 >> (0xau & 31u); // ba8
                    v55 = 0x0u; // bac
                    m18 = true; // bb0
                    v54 = 0x1u & v37; // bb8
                    v37 = 0x0u; // bbc
                    if (0x1u == v54)
                    {
                        v7 = asuint((255.0f * asfloat(v7))); // bc8
                        v48 = asuint((255.0f * asfloat(v52))); // bd0
                        v58 = 0x0u; // bd8
                        v60 = 0x3f800000u; // bdc
                        v61 = v24; // be0
                        v37 = uint(asfloat(v7)); // be4
                        v7 = asuint((255.0f * asfloat(v51))); // be8
                        v51 = uint(asfloat(v48)); // bf0
                        v56 = v60; // bf4
                        v55 = v58; // bf8
                        v37 = (v37 >> 6u) & 0x1u; // bfc
                        v7 = uint(asfloat(v7)); // c04
                        v48 = v51 << (0x8u & 31u); // c08
                        v54 = v58; // c0c
                        v59 = v58; // c10
                        v57 = v58; // c14
                        v52 = v60; // c18
                        v48 = (v48 & 0x700u) | v7; // c1c
                        v7 = 0x8u & v51; // c28
                        v51 = v58; // c2c
                        v62 = v25; // c30
                        v63 = v23; // c34
                        m20 = true; // c38
                        vcc = (0x0u == v7); // c3c
                        v7 = vcc ? v53 : 0x0u; // c40
                        if (0x7ffu != v48)
                        {
                            v61 = v24; // c58
                            v62 = v25; // c5c
                            v63 = v23; // c60
                            m22 = true; // c64
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v48 * 32u + 0u)); v58 = t.x; v59 = t.y; v60 = t.z; } // c6c
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v48 * 32u + 12u)); v54 = t.x; v55 = t.y; v56 = t.z; } // c74
                            v51 = asuint((asfloat(v59) * asfloat(v55))); // c80
                            v51 = asuint(mad(asfloat(v58), asfloat(v54), asfloat(v51))); // c84
                            v51 = asuint(mad(asfloat(v60), asfloat(v56), asfloat(v51))); // c88
                            v57 = asuint(mad((-asfloat(v55)), asfloat(v51), asfloat(v59))); // c8c
                            v64 = asuint(mad((-asfloat(v54)), asfloat(v51), asfloat(v58))); // c94
                            v51 = asuint(mad((-asfloat(v56)), asfloat(v51), asfloat(v60))); // c9c
                            v52 = asuint((asfloat(v57) * asfloat(v57))); // ca4
                            v52 = asuint(mad(asfloat(v64), asfloat(v64), asfloat(v52))); // ca8
                            v52 = asuint(mad(asfloat(v51), asfloat(v51), asfloat(v52))); // cac
                            v65 = asuint(rsqrt(asfloat(v52))); // cb0
                            v52 = asuint((asfloat(v64) * asfloat(v65))); // cb4
                            v57 = asuint((asfloat(v57) * asfloat(v65))); // cb8
                            v51 = asuint((asfloat(v51) * asfloat(v65))); // cbc
                            v65 = asuint((asfloat(v58) * asfloat(v56))); // cc0
                            v64 = asuint((asfloat(v60) * asfloat(v55))); // cc4
                            v60 = asuint(mad(asfloat(v60), asfloat(v54), (-asfloat(v65)))); // cc8
                            v64 = asuint(mad(asfloat(v59), asfloat(v56), (-asfloat(v64)))); // cd0
                            v59 = asuint((asfloat(v59) * asfloat(v54))); // cd8
                            v65 = asuint((asfloat(v60) * asfloat(v60))); // cdc
                            v58 = asuint(mad(asfloat(v58), asfloat(v55), (-asfloat(v59)))); // ce0
                            v65 = asuint(mad(asfloat(v64), asfloat(v64), asfloat(v65))); // ce8
                            v65 = asuint(mad(asfloat(v58), asfloat(v58), asfloat(v65))); // cec
                            v65 = asuint(rsqrt(asfloat(v65))); // cf0
                            v59 = asuint((asfloat(v65) * asfloat(v64))); // cf4
                            v60 = asuint((asfloat(v65) * asfloat(v60))); // cf8
                            v58 = asuint((asfloat(v65) * asfloat(v58))); // cfc
                            if (1.0f > asfloat(v53))
                            {
                                v53 = asuint((1.0f - asfloat(v53))); // d10
                                { uint2 t = buf(e_0_840).Load2(b_0_840 + 56u); s28 = t.x; s29 = t.y; } // d18
                                s0 = 0x0u; // d28
                                s1 = 0xc00000u; // d2c
                                s2 = 0x18500000u; // d34
                                s3 = 0x0u; // d3c
                                v61 = asuint((asfloat(s29) * asfloat(v49))); // d44
                                v62 = asuint((asfloat(s29) * asfloat(v50))); // d48
                                { float4 t = tex(e_0_2c0).SampleLevel(samp_0, float2(asfloat(v61), asfloat(v62)), 0.0f); v61 = asuint(t.x); v62 = asuint(t.y); } // d4c
                                v62 = asuint(mad(asfloat(v62), 2.0f, -1.0f)); // d5c
                                v61 = asuint(mad(asfloat(v61), 2.0f, -1.0f)); // d64
                                v62 = asuint((asfloat(s28) * asfloat(v62))); // d6c
                                v61 = asuint((asfloat(s28) * asfloat(v61))); // d70
                                v63 = asuint((asfloat(v60) * asfloat(v62))); // d74
                                v64 = asuint((asfloat(v59) * asfloat(v62))); // d78
                                v62 = asuint((asfloat(v58) * asfloat(v62))); // d7c
                                v63 = asuint(mad(asfloat(v57), asfloat(v61), asfloat(v63))); // d80
                                v64 = asuint(mad(asfloat(v52), asfloat(v61), asfloat(v64))); // d84
                                v62 = asuint(mad(asfloat(v51), asfloat(v61), asfloat(v62))); // d88
                                v65 = asuint(mad(asfloat(v53), asfloat(v63), asfloat(v25))); // d8c
                                v61 = asuint(mad(asfloat(v53), asfloat(v64), asfloat(v23))); // d94
                                v53 = asuint(mad(asfloat(v53), asfloat(v62), asfloat(v24))); // d9c
                                v63 = asuint((asfloat(v65) * asfloat(v65))); // da4
                                v63 = asuint(mad(asfloat(v61), asfloat(v61), asfloat(v63))); // da8
                                v63 = asuint(mad(asfloat(v53), asfloat(v53), asfloat(v63))); // dac
                                v64 = asuint(rsqrt(asfloat(v63))); // db0
                                v63 = asuint((asfloat(v64) * asfloat(v61))); // db4
                                v62 = asuint((asfloat(v64) * asfloat(v65))); // db8
                                v61 = asuint((asfloat(v64) * asfloat(v53))); // dbc
                            }
                        }
                        v32 = asuint((asfloat(v32) - asfloat(v62))); // dc4
                        v11 = asuint((asfloat(v11) - asfloat(v63))); // dc8
                        v30 = asuint((asfloat(v30) - asfloat(v61))); // dcc
                        vcc = (0x7ffu != v48); // dd0
                        m0 = (0.019607844f < asfloat(v7)); // dd8
                        v62 = asuint(mad(asfloat(v15), asfloat(v32), asfloat(v62))); // de4
                        v63 = asuint(mad(asfloat(v15), asfloat(v11), asfloat(v63))); // de8
                        v61 = asuint(mad(asfloat(v15), asfloat(v30), asfloat(v61))); // dec
                        v48 = 0x1u | v26; // df0
                        m0 = (m0 && vcc); // df4
                        v11 = asuint((asfloat(v62) * asfloat(v62))); // df8
                        v11 = asuint(mad(asfloat(v63), asfloat(v63), asfloat(v11))); // dfc
                        v11 = asuint(mad(asfloat(v61), asfloat(v61), asfloat(v11))); // e00
                        v30 = asuint(rsqrt(asfloat(v11))); // e04
                        v11 = asuint((asfloat(v63) * asfloat(v30))); // e08
                        v32 = asuint((asfloat(v62) * asfloat(v30))); // e0c
                        v30 = asuint((asfloat(v61) * asfloat(v30))); // e10
                        m8 = true; // e14
                        if (m0)
                        {
                            v39 = asuint(mad(asfloat(v50), 2.0f, -1.0f)); // e24
                            v48 = asuint(mad(asfloat(v49), 2.0f, -1.0f)); // e2c
                            v49 = asuint((asfloat(v39) * asfloat(v60))); // e34
                            v50 = asuint((asfloat(v39) * asfloat(v39))); // e38
                            v53 = asuint((asfloat(v39) * asfloat(v59))); // e3c
                            v39 = asuint((asfloat(v39) * asfloat(v58))); // e40
                            v49 = asuint(mad(asfloat(v48), asfloat(v57), asfloat(v49))); // e44
                            v50 = asuint(mad(asfloat(v48), asfloat(v48), asfloat(v50))); // e48
                            v53 = asuint(mad(asfloat(v48), asfloat(v52), asfloat(v53))); // e4c
                            v39 = asuint(mad(asfloat(v48), asfloat(v51), asfloat(v39))); // e50
                            v52 = asuint((asfloat(v49) * asfloat(v49))); // e54
                            v50 = asuint(sqrt(asfloat(v50))); // e58
                            s10 = buf(e_0_840).Load(b_0_840 + 64u); // e60
                            { uint4 t = buf(e_0_840).Load4(b_0_840 + 80u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // e68
                            v52 = asuint(mad(asfloat(v53), asfloat(v53), asfloat(v52))); // e70
                            v52 = asuint(mad(asfloat(v39), asfloat(v39), asfloat(v52))); // e74
                            v48 = asuint(saturate((asfloat(v50) * asfloat(s0)))); // e7c
                            v50 = asuint(rsqrt(asfloat(v52))); // e84
                            v48 = asuint(log2(asfloat(v48))); // e88
                            v49 = asuint(mad(asfloat(v49), (-asfloat(v50)), (-asfloat(v55)))); // e8c
                            v51 = asuint(mad(asfloat(v53), (-asfloat(v50)), (-asfloat(v54)))); // e94
                            v39 = asuint(mad(asfloat(v39), (-asfloat(v50)), (-asfloat(v56)))); // e9c
                            v48 = asuint((asfloat(s2) * asfloat(v48))); // ea4
                            v49 = asuint(mad(asfloat(s1), asfloat(v49), asfloat(v55))); // ea8
                            v50 = asuint(mad(asfloat(s1), asfloat(v51), asfloat(v54))); // eb0
                            v39 = asuint(mad(asfloat(s1), asfloat(v39), asfloat(v56))); // eb8
                            v48 = asuint(exp2(asfloat(v48))); // ec0
                            v51 = asuint((asfloat(v55) - asfloat(v49))); // ec4
                            v52 = asuint((asfloat(v54) - asfloat(v50))); // ec8
                            v49 = asuint(mad(asfloat(v51), asfloat(v48), asfloat(v49))); // ecc
                            v51 = asuint((asfloat(v56) - asfloat(v39))); // ed0
                            v50 = asuint(mad(asfloat(v52), asfloat(v48), asfloat(v50))); // ed4
                            v52 = asuint((asfloat(v49) * asfloat(v49))); // ed8
                            v39 = asuint(mad(asfloat(v51), asfloat(v48), asfloat(v39))); // edc
                            v52 = asuint(mad(asfloat(v50), asfloat(v50), asfloat(v52))); // ee0
                            v52 = asuint(mad(asfloat(v39), asfloat(v39), asfloat(v52))); // ee4
                            v48 = asuint(rsqrt(asfloat(v52))); // ee8
                            v49 = asuint(mad(asfloat(v49), asfloat(v48), (-asfloat(v25)))); // eec
                            v50 = asuint(mad(asfloat(v50), asfloat(v48), (-asfloat(v23)))); // ef4
                            v39 = asuint(mad(asfloat(v39), asfloat(v48), (-asfloat(v24)))); // efc
                            v25 = asuint(mad(asfloat(v7), asfloat(v49), asfloat(v25))); // f04
                            v23 = asuint(mad(asfloat(v7), asfloat(v50), asfloat(v23))); // f08
                            v24 = asuint(mad(asfloat(v7), asfloat(v39), asfloat(v24))); // f0c
                            v39 = s10; // f10
                            v48 = asuint((asfloat(v25) * asfloat(v25))); // f14
                            v48 = asuint(mad(asfloat(v23), asfloat(v23), asfloat(v48))); // f18
                            v48 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v48))); // f1c
                            v7 = asuint(rsqrt(asfloat(v48))); // f20
                            v48 = 0x805u | v26; // f24
                            v23 = asuint((asfloat(v7) * asfloat(v23))); // f2c
                            v25 = asuint((asfloat(v7) * asfloat(v25))); // f30
                            v24 = asuint((asfloat(v7) * asfloat(v24))); // f34
                        }
                        v26 = v48; // f3c
                        v55 = v15; // f40
                        v48 = 0x0u; // f44
                    }
                    v7 = 0x0u; // f4c
                }
                else
                {
                    v37 = asuint((255.0f * asfloat(v51))); // f5c
                    vcc = (0x0u != v8); // f64
                    v26 = 0x10u | v26; // f68
                    m0 = true; // f6c
                    v37 = uint(asfloat(v37)); // f70
                    v48 = vcc ? v15 : 0x0u; // f74
                    v49 = (v37 & 0x80u) | v8; // f78
                    v37 = 0x0u; // f84
                    if (0x0u != v49)
                    {
                        v7 = asuint((255.0f * asfloat(v7))); // f8c
                        v7 = uint(asfloat(v7)); // f94
                        v37 = (v7 >> 6u) & 0x1u; // f98
                    }
                    v55 = 0x0u; // fa4
                    m0 = true; // fa8
                    if (vcc)
                    {
                        v7 = asuint((asfloat(v32) - asfloat(v25))); // fb0
                        v11 = asuint((asfloat(v11) - asfloat(v23))); // fb4
                        v30 = asuint((asfloat(v30) - asfloat(v24))); // fb8
                        v55 = v15; // fbc
                        v7 = asuint(mad(asfloat(v7), asfloat(v48), asfloat(v25))); // fc0
                        v11 = asuint(mad(asfloat(v11), asfloat(v48), asfloat(v23))); // fc8
                        v30 = asuint(mad(asfloat(v30), asfloat(v48), asfloat(v24))); // fd0
                        v32 = asuint((asfloat(v7) * asfloat(v7))); // fd8
                        v32 = asuint(mad(asfloat(v11), asfloat(v11), asfloat(v32))); // fdc
                        v32 = asuint(mad(asfloat(v30), asfloat(v30), asfloat(v32))); // fe0
                        v48 = asuint(rsqrt(asfloat(v32))); // fe4
                        v11 = asuint((asfloat(v11) * asfloat(v48))); // fe8
                        v32 = asuint((asfloat(v7) * asfloat(v48))); // fec
                        v30 = asuint((asfloat(v30) * asfloat(v48))); // ff0
                    }
                    v48 = 0x0u; // ff8
                    v7 = v54; // ffc
                }
                v8 = (v26 & 0x400u) | v8; // 1004
                m0 = (0x0u != v37); // 1010
                vcc = (0x0u != v8); // 1018
                m0 = (vcc && m0); // 101c
                cnd = m0; // 1020
                m0 = true; // 1020
                if (cnd)
                {
                    v8 = asuint((asfloat(v32) - asfloat(v25))); // 1028
                    v11 = asuint((asfloat(v11) - asfloat(v23))); // 102c
                    v25 = asuint(mad(asfloat(v8), asfloat(v55), asfloat(v25))); // 1030
                    v8 = asuint((asfloat(v30) - asfloat(v24))); // 1034
                    v23 = asuint(mad(asfloat(v11), asfloat(v55), asfloat(v23))); // 1038
                    v11 = asuint((asfloat(v25) * asfloat(v25))); // 103c
                    v24 = asuint(mad(asfloat(v8), asfloat(v55), asfloat(v24))); // 1040
                    v11 = asuint(mad(asfloat(v23), asfloat(v23), asfloat(v11))); // 1044
                    v11 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v11))); // 1048
                    v8 = asuint(rsqrt(asfloat(v11))); // 104c
                    v23 = asuint((asfloat(v23) * asfloat(v8))); // 1050
                    v25 = asuint((asfloat(v25) * asfloat(v8))); // 1054
                    v24 = asuint((asfloat(v24) * asfloat(v8))); // 1058
                }
            }
            v52 = v7; // 1064
        }
        v37 = 0x7u & v31; // 106c
        m60 = true; // 1070
        g2t = (0x7u == v37);
        g2f = !((0x7u == v37));
    }
    if (g2t)
    {
        v8 = 0x0u; // 1078
        v7 = 0x0u; // 107c
        v9 = v8; // 1080
        v10 = v8; // 1084
        v15 = v8; // 1088
        v11 = v8; // 108c
    }
    if (g2f)
    {
        v7 = 0x490u & v26; // 1098
        m62 = true; // 10a0
        g3t = (0x0u == v7);
        g3f = !((0x0u == v7));
    }
    if (g3t)
    {
        m64 = true; // 10b4
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 10bc
        v8 = asuint((asfloat(s1) * asfloat(v25))); // 10c8
        v7 = asuint(mad(asfloat(v23), (-asfloat(s0)), (-asfloat(v8)))); // 10cc
        v8 = 0x0u; // 10d4
        v7 = asuint(mad(asfloat(s2), (-asfloat(v24)), asfloat(v7))); // 10d8
        v32 = v8; // 10e0
        v30 = v8; // 10e4
        v15 = v8; // 10e8
        v11 = v8; // 10ec
        v49 = asuint((0.01f + asfloat(v7))); // 10f0
        v7 = 0x0u; // 10f8
        g4t = !(0.0f > asfloat(v49));
    }
    if (g4t)
    {
        v7 = v26 >> (0x6u & 31u); // 110c
        vcc = (0.0f == asfloat(v39)); // 1128
        v7 = 0x1u & v7; // 112c
        v11 = 0x3f800000u; // 1130
        m0 = (0x1u == v7); // 1138
        vcc = (vcc && m0); // 1140
        v7 = asuint(tex(e_0_4a0).Load(int3(int2(v36, v5), 0)).x); // 1148
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 1154
        s28 = buf(e_1_120).Load(b_1_120 + 280u); // 115c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1168
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1168
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1168
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1168
        s3 = s28 >> 0x1u; // 1174
        s3 = 0x1u & s3; // 1178
        scc = s3 != 0u; // 1178
        scc = s3 == 0x1u; // 117c
        m66 = scc; // 1180
        v7 = asuint((asfloat(s91) - asfloat(v7))); // 1188
        v7 = asuint((1.0f / asfloat(v7))); // 118c
        v7 = asuint((asfloat(s2) * asfloat(v7))); // 1190
        v39 = vcc ? v7 : v9; // 1194
        vcc = !m58; // 1198
        v7 = asuint(mad(asfloat(v41), asfloat(v39), asfloat(s20))); // 119c
        v8 = asuint(mad(asfloat(v43), asfloat(v39), asfloat(s21))); // 11a4
        v15 = asuint(mad(asfloat(v40), asfloat(v39), asfloat(s22))); // 11ac
        v54 = asuint((0.0f + asfloat(v7))); // 11b4
        v55 = asuint((0.0f + asfloat(v8))); // 11b8
        v56 = asuint((0.0f + asfloat(v15))); // 11bc
        if (vcc)
        {
            v49 = 0x0u; // 11d4
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 11dc
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 11e4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11e4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 11ec
            v7 = asuint((asfloat(s8) * asfloat(v54))); // 11f8
            v11 = asuint((asfloat(s12) * asfloat(v54))); // 11fc
            v15 = asuint((asfloat(s0) * asfloat(v54))); // 1200
            v7 = asuint(mad(asfloat(s9), asfloat(v55), asfloat(v7))); // 1204
            v11 = asuint(mad(asfloat(s13), asfloat(v55), asfloat(v11))); // 1208
            v15 = asuint(mad(asfloat(s1), asfloat(v55), asfloat(v15))); // 120c
            v7 = asuint(mad(asfloat(s10), asfloat(v56), asfloat(v7))); // 1210
            v11 = asuint(mad(asfloat(s14), asfloat(v56), asfloat(v11))); // 1214
            v15 = asuint(mad(asfloat(s2), asfloat(v56), asfloat(v15))); // 1218
            v8 = asuint((asfloat(s11) + asfloat(v7))); // 121c
            v11 = asuint((asfloat(s15) + asfloat(v11))); // 1220
            v7 = asuint((asfloat(s3) + asfloat(v15))); // 1224
            v15 = 0x3f800000u; // 1228
            v50 = asuint(mad(asfloat(v8), 2.0f, -1.0f)); // 122c
            v51 = asuint(mad(asfloat(v11), 2.0f, -1.0f)); // 1234
            m0 = !(abs(asfloat(v50)) > 1.0f); // 1240
            m2 = !(abs(asfloat(v51)) > 1.0f); // 1248
            v30 = 0x7fffffffu & v50; // 1250
            v32 = 0x7fffffffu & v51; // 1258
            v50 = v49; // 1260
            v51 = v49; // 1264
            m0 = (m0 && m2); // 1268
            m18 = true; // 126c
            if (m0)
            {
                v15 = 0x3f800000u; // 127c
                s0 = 0x92u; // 1280
                s1 = 0xc00000u; // 1284
                s2 = 0x14500000u; // 128c
                s3 = 0x0u; // 1294
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v8), asfloat(v11)), asfloat(v15)); v49 = asuint(t.x); v50 = asuint(t.y); v51 = asuint(t.z); } // 129c
                v8 = asuint(max(asfloat(v30), asfloat(v32))); // 12a8
                v8 = asuint((-0.9f + asfloat(v8))); // 12ac
                v15 = asuint(saturate((10.0f * asfloat(v8)))); // 12b4
            }
            v7 = asuint(mad(asfloat(v7), asfloat(v50), (-asfloat(v49)))); // 12c8
            v8 = asuint(max(0.0f, asfloat(v7))); // 12d0
            v7 = asuint(min(asfloat(v51), asfloat(v8))); // 12d4
            v7 = asuint((-1.442695f * asfloat(v7))); // 12d8
            v7 = asuint(exp2(asfloat(v7))); // 12e0
            v11 = asuint(saturate((asfloat(s17) + asfloat(v7)))); // 12e4
            v8 = asuint((asfloat(s16) - asfloat(v11))); // 12ec
            v11 = asuint(mad(asfloat(v15), asfloat(v8), asfloat(v11))); // 12f0
        }
        v7 = uint(int(asfloat(v38))); // 12fc
        v53 = uint(int(asfloat(v6))); // 1300
        v8 = 0x0u; // 1304
        v57 = asuint((asfloat(v47) * asfloat(v39))); // 1310
        v50 = 0x3fu & v7; // 1314
        v49 = 0x3fu & v53; // 1318
        s51 = s28 & 0x2u; // 131c
        scc = s51 != 0u; // 131c
        vcc = (0x0u == v37); // 1320
        v46 = asuint((asfloat(v46) * asfloat(v39))); // 1324
        v15 = asuint(tex_array(e_0_5e0).Load(int4(int3(v50, v49, v8), 0)).x); // 132c
        s8 = s88 & 0x3fu; // 133c
        scc = s8 != 0u; // 133c
        v30 = asuint(float(s8 & 0xffu)); // 1340
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s68 = t.x; s69 = t.y; } // 1344
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s52 = t.x; s53 = t.y; s54 = t.z; s55 = t.w; } // 134c
        s0 = buf(e_1_e0).Load(b_1_e0 + 452u); // 1354
        v51 = asuint((0.25f * asfloat(s55))); // 1360
        scc = s0 != 0x0u; // 136c
        m0 = (0.0f < asfloat(v52)); // 1370
        m84 = scc; // 1378
        scc = s68 != 0x0u; // 137c
        s53 = v51; // 1380
        m70 = scc; // 1384
        m2 = (vcc && m0); // 1388
        v15 = asuint((0.618034f * asfloat(v30) + asfloat(v15))); // 1390
        v30 = asuint((0.618034f * asfloat(v30))); // 1398
        v38 = asuint(fract(asfloat(v15))); // 13a0
        s55 = v30; // 13a4
        v15 = asuint((asfloat(v38) + asfloat(v38))); // 13a8
        v15 = asuint((3.1415927f * asfloat(v15))); // 13ac
        v32 = asuint((0.15915494f * asfloat(v15))); // 13b4
        v32 = asuint(trunc(asfloat(v32))); // 13b8
        v15 = asuint((asfloat(v15) * 0.15915494f + (-asfloat(v32)))); // 13bc
        v32 = asuint((asfloat(v45) * asfloat(v39))); // 13c4
        v47 = asuint(sin_turns(asfloat(v15))); // 13c8
        v51 = asuint(cos_turns(asfloat(v15))); // 13cc
        v15 = v8; // 13d0
        cnd = m2; // 13d4
        m2 = true; // 13d4
        if (cnd)
        {
            v8 = buf(e_0_260).Load(at(b_0_260, v42 * 48u + 12u)); // 13f0
            v8 = v8 >> (0x10u & 31u); // 13fc
            v8 = buf(e_0_60).Load(at(b_0_60, v8 * 32u + 24u)); // 1400
            v30 = 0x300000u & v8; // 140c
            v15 = (v8 >> 20u) & 0x1u; // 1414
            vcc = (0x200000u == v30); // 141c
            v8 = vcc ? 0x1u : 0x0u; // 1424
        }
        m2 = (0x0u != v15); // 1438
        v30 = 0x3f800000u; // 1440
        v42 = 0x0u; // 1444
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 144c
        scc = s8 != 0x0u; // 1458
        g5t = !scc;
        g5f = scc;
    }
    if (g5t)
    {
        v8 = v30; // 2c38
        v32 = v30; // 2c3c
        v15 = v42; // 2c40
        v40 = v42; // 2c44
        v7 = 0x0u; // 2c48
    }
    if (g5f)
    {
        v15 = asuint((asfloat(v25) * asfloat(v43))); // 1468
        v30 = asuint(min(abs(asfloat(v48)), asfloat(s90))); // 146c
        vcc = (0x6u != v44); // 1474
        v15 = asuint(mad(asfloat(v23), (-asfloat(v41)), (-asfloat(v15)))); // 1478
        v30 = asuint((0.5f * asfloat(v30))); // 1480
        v15 = asuint(mad(asfloat(v40), (-asfloat(v24)), asfloat(v15))); // 1484
        v40 = asuint((asfloat(s89) * -0.5f)); // 148c
        v30 = vcc ? v30 : 0x0u; // 1494
        vcc = m84; // 1498
        v15 = asuint((asfloat(v48) * asfloat(v15))); // 149c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 14a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 14a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 14ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 14ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 14b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 14b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 14b8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 14b8
        v15 = asuint(med3(asfloat(v15), asfloat(v40), asfloat(s90))); // 14c0
        v40 = asuint((asfloat(s75) * asfloat(v38))); // 14c8
        m14 = (0x0u != v8); // 14cc
        v41 = asuint(mad(1.5f, abs(asfloat(v15)), asfloat(v30))); // 14d4
        v30 = asuint(mad(asfloat(s54), asfloat(s33), asfloat(v40))); // 14e0
        v44 = asuint(mad(asfloat(s54), asfloat(s34), asfloat(v40))); // 14e8
        v8 = asuint(mad(asfloat(s54), asfloat(s32), asfloat(v40))); // 14f0
        v40 = asuint(mad(asfloat(s8), asfloat(v46), asfloat(s16))); // 14fc
        v42 = asuint(mad(asfloat(s9), asfloat(v57), asfloat(s17))); // 1504
        v45 = s32; // 150c
        v43 = asuint(mad(asfloat(s10), asfloat(v32), asfloat(s18))); // 1510
        v15 = asuint((0.5f - asfloat(v8))); // 1518
        v30 = asuint((0.5f - asfloat(v30))); // 151c
        v44 = asuint((0.5f - asfloat(v44))); // 1520
        v8 = asuint(max(abs(asfloat(v40)), abs(asfloat(v42)))); // 1524
        if (vcc)
        {
            v48 = asuint((-0.5f + asfloat(v43))); // 1530
            v48 = asuint((-0.4f + abs(asfloat(v48)))); // 1534
            v48 = asuint(max(0.0f, asfloat(v48))); // 1540
            v48 = asuint((5.0000005f * asfloat(v48))); // 1544
            v8 = asuint(max(asfloat(v48), asfloat(v8))); // 154c
        }
        v61 = 0x8u; // 1550
        m12 = true; // 1554
        if (asfloat(v8) < asfloat(v15))
        {
            v15 = 0xffffffffu; // 1568
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 1570
            scc = s8 != 0x3f800000u; // 157c
            if (scc)
            {
                v15 = uint(asfloat(s76)); // 1584
                v15 = v15 * v53; // 1590
                v15 = v15 + v7; // 1598
                v48 = v15 >> (0x5u & 31u); // 159c
                v15 = 0x1u << (v15 & 31u); // 15a0
                v48 = buf(e_0_220).Load(at(b_0_220, v48 * 4u + 0u)); // 15ac
                v15 = v15 & v48; // 15b8
                vcc = (0x0u != v15); // 15bc
                v15 = vcc ? 0xffffffffu : 0x0u; // 15c0
            }
            vcc = (0xffffffffu == v15); // 15c8
            v61 = vcc ? 0x9u : 0x8u; // 15cc
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 15d8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 15d8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 15d8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 15d8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 15e4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 15e4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 15e4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 15e4
        vcc = m84; // 15ec
        v48 = asuint(mad(asfloat(v46), asfloat(s20), asfloat(s28))); // 15f4
        v52 = asuint(mad(asfloat(v57), asfloat(s21), asfloat(s29))); // 15fc
        v58 = asuint(mad(asfloat(v32), asfloat(s22), asfloat(s30))); // 1604
        v15 = asuint(max(abs(asfloat(v48)), abs(asfloat(v52)))); // 160c
        if (vcc)
        {
            v59 = asuint((-0.5f + asfloat(v58))); // 1618
            v59 = asuint((-0.4f + abs(asfloat(v59)))); // 161c
            v59 = asuint(max(0.0f, asfloat(v59))); // 1628
            v59 = asuint((5.0000005f * asfloat(v59))); // 162c
            v15 = asuint(max(asfloat(v59), asfloat(v15))); // 1634
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1638
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1638
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1638
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1638
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1644
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 1644
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 1644
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 1644
        v62 = 0x2u | v61; // 164c
        vcc = (asfloat(v15) < asfloat(v30)); // 1650
        v63 = vcc ? v62 : v61; // 1654
        vcc = m84; // 1658
        v59 = asuint(mad(asfloat(v46), asfloat(s24), asfloat(s36))); // 1660
        v60 = asuint(mad(asfloat(v57), asfloat(s25), asfloat(s37))); // 1668
        v61 = asuint(mad(asfloat(v32), asfloat(s26), asfloat(s38))); // 1670
        v30 = asuint(max(abs(asfloat(v59)), abs(asfloat(v60)))); // 1678
        if (vcc)
        {
            v62 = asuint((-0.5f + asfloat(v61))); // 1684
            v62 = asuint((-0.4f + abs(asfloat(v62)))); // 1688
            v62 = asuint(max(0.0f, asfloat(v62))); // 1694
            v62 = asuint((5.0000005f * asfloat(v62))); // 1698
            v30 = asuint(max(asfloat(v62), asfloat(v30))); // 16a0
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 16a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 16a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 16a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 16a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 16ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 16ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 16ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 16ac
        v64 = 0x4u | v63; // 16b4
        m8 = (asfloat(v30) < asfloat(v44)); // 16b8
        vcc = m84; // 16c0
        v44 = m8 ? v64 : v63; // 16c4
        v62 = s46; // 16d0
        v46 = asuint(mad(asfloat(v46), asfloat(s28), asfloat(s44))); // 16d4
        v57 = asuint(mad(asfloat(v57), asfloat(s29), asfloat(s45))); // 16dc
        v62 = asuint(mad(asfloat(s30), asfloat(v32), asfloat(v62))); // 16e4
        v32 = asuint(max(abs(asfloat(v46)), abs(asfloat(v57)))); // 16e8
        if (vcc)
        {
            v63 = asuint((-0.5f + asfloat(v62))); // 16f4
            v63 = asuint((-0.4f + abs(asfloat(v63)))); // 16f8
            v63 = asuint(max(0.0f, asfloat(v63))); // 1704
            v63 = asuint((5.0000005f * asfloat(v63))); // 1708
            v32 = asuint(max(asfloat(v63), asfloat(v32))); // 1710
        }
        v64 = firstbitlow(v44); // 1724
        v65 = asuint((-35.0f + asfloat(v39))); // 1730
        v69 = asuint((1.0f / asfloat(s52))); // 1738
        v44 = 0x9u + v64; // 173c
        m12 = (0x2u == v64); // 1740
        v65 = asuint(saturate((-0.05f * asfloat(v65)))); // 1748
        v68 = asuint(float(int(v64))); // 1754
        vcc = (0x3u == v64); // 1758
        v65 = asuint((asfloat(v65) + asfloat(v65))); // 175c
        v65 = asuint(mad(asfloat(v68), asfloat(v65), 1.0f)); // 1760
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 176c
        v44 = buf(e_1_e0).Load(at(b_1_e0, v44 * 16u + 8u)); // 1774
        s31 = buf(e_1_120).Load(b_1_120 + 292u); // 1780
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1788
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1788
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1790
        m10 = (0x1u == v64); // 179c
        v40 = m10 ? v48 : v40; // 17a4
        v58 = m10 ? v58 : v43; // 17ac
        v42 = m10 ? v52 : v42; // 17b4
        v48 = asuint((1.0f / asfloat(v65))); // 17bc
        v40 = m12 ? v59 : v40; // 17c0
        v58 = m12 ? v61 : v58; // 17c8
        v42 = m12 ? v60 : v42; // 17d0
        v59 = asuint((0.5f + asfloat(v68))); // 17d8
        v63 = asuint((asfloat(s29) * asfloat(v25))); // 17dc
        v61 = vcc ? v46 : v40; // 17e0
        v58 = vcc ? v62 : v58; // 17e4
        v42 = vcc ? v57 : v42; // 17e8
        v66 = s21; // 17f0
        v63 = asuint(mad(asfloat(s28), asfloat(v23), asfloat(v63))); // 17f4
        v67 = s17; // 17f8
        v70 = s25; // 17fc
        v40 = asuint((0.25f * asfloat(v59))); // 1800
        v66 = m10 ? v66 : s20; // 1808
        v63 = asuint(mad(asfloat(s30), asfloat(v24), asfloat(v63))); // 1810
        v67 = m10 ? v67 : s16; // 1814
        v70 = m10 ? v70 : s24; // 181c
        v57 = asuint((asfloat(v41) * asfloat(v48))); // 1824
        v66 = m12 ? s22 : v66; // 1828
        v71 = asuint(saturate((asfloat(v63) + 1.0f))); // 1830
        v67 = m12 ? s18 : v67; // 1838
        v52 = m12 ? s26 : v70; // 1840
        m8 = (0.0f < asfloat(v63)); // 1848
        v65 = vcc ? s23 : v66; // 1850
        v66 = asuint((asfloat(v71) * asfloat(v69))); // 1858
        v43 = vcc ? s19 : v67; // 185c
        v52 = vcc ? s27 : v52; // 1864
        m16 = (0x0u == v64); // 186c
        scc = s31 != 0x0u; // 1874
        v40 = asuint(mad(0.25f, asfloat(v42), asfloat(v40))); // 1878
        v60 = asuint(mad(asfloat(v65), asfloat(v66), asfloat(v43))); // 1880
        v41 = asuint((0.5f + asfloat(v61))); // 1888
        m40 = scc; // 188c
        m14 = (m14 && m8); // 1890
        v46 = asuint(min(asfloat(v60), asfloat(v52))); // 1894
        v52 = v43; // 1898
        m14 = (m16 && m14); // 189c
        v48 = asuint((asfloat(v38) * asfloat(v46))); // 18a0
        v42 = asuint(mad((-asfloat(v57)), asfloat(v44), asfloat(v58))); // 18a8
        cnd = m14; // 18b0
        m14 = true; // 18b0
        if (cnd)
        {
            v52 = asuint((1.0f - abs(asfloat(v63)))); // 18b4
            v52 = asuint(mad(7.0f, asfloat(v52), 2.0f)); // 18bc
            v48 = asuint(mad(asfloat(v46), asfloat(v52), asfloat(v48))); // 18c8
            v52 = asuint((asfloat(v43) * asfloat(v52))); // 18cc
        }
        v46 = asuint((asfloat(v52) + asfloat(v48))); // 18e4
        v48 = asuint((1.0f - asfloat(v11))); // 18e8
        v42 = asuint((asfloat(v42) - asfloat(v46))); // 18ec
        v46 = asuint(saturate((1.3333334f * asfloat(v48)))); // 18f0
        s42 = buf(e_0_860).Load(b_0_860 + 1852u); // 1900
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 1908
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1910
        s14 = s42 & 0x3u; // 191c
        scc = s14 != 0u; // 191c
        v48 = asuint((asfloat(v56) - asfloat(s18))); // 1920
        scc = s14 != 0x0u; // 1924
        m18 = scc; // 1928
        m14 = (asfloat(s31) > asfloat(v48)); // 192c
        m14 = (m14 && m18); // 1934
        cnd = m14; // 1938
        m14 = true; // 1938
        if (cnd)
        {
            v56 = s30; // 1948
            v58 = s29; // 194c
            v60 = s28; // 1950
            s18 = s42 & 0x8u; // 1954
            scc = s18 != 0u; // 1954
            scc = s18 != 0x0u; // 1958
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 1960
            v52 = s34; // 196c
            v57 = s33; // 1970
            v59 = s32; // 1974
            if (scc)
            {
                v52 = asuint((asfloat(v54) - asfloat(s16))); // 197c
                v58 = asuint((asfloat(v55) - asfloat(s17))); // 1980
                s44 = 0x92u; // 198c
                s45 = 0xc00000u; // 1990
                s46 = 0x14500000u; // 1998
                s47 = 0x0u; // 19a0
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 19a8
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 19a8
                v54 = asuint((asfloat(s22) * 0.5f)); // 19b4
                v55 = asuint((asfloat(s23) * 0.5f)); // 19bc
                v56 = asuint((0.5f * asfloat(s22) + asfloat(s20))); // 19c4
                v57 = asuint((0.5f * asfloat(s23) + asfloat(s21))); // 19cc
                v59 = asuint((1.0f / asfloat(s18))); // 19d4
                v56 = asuint((asfloat(v52) - asfloat(v56))); // 19d8
                v57 = asuint((asfloat(v58) - asfloat(v57))); // 19dc
                v54 = asuint((1.0f / asfloat(v54))); // 19e0
                v55 = asuint((1.0f / asfloat(v55))); // 19e4
                v54 = asuint(saturate((abs(asfloat(v56)) * asfloat(v54)))); // 19e8
                v56 = asuint((1.0f / asfloat(s22))); // 19f0
                v55 = asuint(saturate((abs(asfloat(v57)) * asfloat(v55)))); // 19f4
                v62 = asuint(max(asfloat(v54), asfloat(v55))); // 19fc
                v54 = asuint((asfloat(v52) - asfloat(s20))); // 1a00
                v55 = asuint((asfloat(v58) - asfloat(s21))); // 1a04
                v52 = asuint((asfloat(v52) - asfloat(s16))); // 1a08
                v58 = asuint((asfloat(v58) - asfloat(s17))); // 1a0c
                v62 = asuint((-0.8f + asfloat(v62))); // 1a10
                v63 = asuint((asfloat(v54) * asfloat(v56))); // 1a18
                v54 = asuint((1.0f / asfloat(s23))); // 1a1c
                v52 = asuint((asfloat(v52) * asfloat(v59))); // 1a28
                v62 = asuint(saturate((5.0000005f * asfloat(v62)))); // 1a2c
                v59 = asuint((1.0f / asfloat(s19))); // 1a38
                v65 = asuint(mad((-asfloat(v58)), asfloat(v59), 1.0f)); // 1a3c
                v66 = asuint(mad(-2.0f, asfloat(v62), 3.0f)); // 1a44
                v64 = asuint(mad((-asfloat(v55)), asfloat(v54), 1.0f)); // 1a4c
                v66 = asuint((asfloat(v62) * asfloat(v66))); // 1a54
                v62 = asuint((asfloat(v62) * asfloat(v66))); // 1a58
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v63), asfloat(v64)), 0.0f); v54 = asuint(t.x); v55 = asuint(t.y); v56 = asuint(t.z); v57 = asuint(t.w); } // 1a60
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v52), asfloat(v65)), 0.0f); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); v61 = asuint(t.w); } // 1a7c
                v58 = asuint((asfloat(v58) - asfloat(v54))); // 1a98
                v59 = asuint((asfloat(v59) - asfloat(v55))); // 1a9c
                v60 = asuint((asfloat(v60) - asfloat(v56))); // 1aa0
                v61 = asuint((asfloat(v61) - asfloat(v57))); // 1aa4
                v66 = asuint(mad(asfloat(v58), asfloat(v62), asfloat(v54))); // 1aa8
                v67 = asuint(mad(asfloat(v59), asfloat(v62), asfloat(v55))); // 1ab0
                v68 = asuint(mad(asfloat(v60), asfloat(v62), asfloat(v56))); // 1ab8
                v69 = asuint(mad(asfloat(v61), asfloat(v62), asfloat(v57))); // 1ac0
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v63), asfloat(v64)), 0.0f); v54 = asuint(t.x); v55 = asuint(t.y); v56 = asuint(t.z); v57 = asuint(t.w); } // 1acc
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v52), asfloat(v65)), 0.0f); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); v61 = asuint(t.w); } // 1ae8
                v52 = asuint((asfloat(v58) - asfloat(v54))); // 1af8
                v58 = asuint((asfloat(v59) - asfloat(v55))); // 1afc
                v59 = asuint((asfloat(v60) - asfloat(v56))); // 1b00
                v60 = asuint((asfloat(v61) - asfloat(v57))); // 1b04
                v54 = asuint(mad(asfloat(v52), asfloat(v62), asfloat(v54))); // 1b08
                v55 = asuint(mad(asfloat(v58), asfloat(v62), asfloat(v55))); // 1b0c
                v56 = asuint(mad(asfloat(v59), asfloat(v62), asfloat(v56))); // 1b10
                v61 = asuint(mad(asfloat(v60), asfloat(v62), asfloat(v57))); // 1b14
                v59 = asuint((asfloat(v66) * asfloat(v69))); // 1b1c
                v57 = asuint((asfloat(v67) * asfloat(v69))); // 1b20
                v52 = asuint((asfloat(v68) * asfloat(v69))); // 1b24
                v60 = asuint((asfloat(v54) * asfloat(v61))); // 1b28
                v58 = asuint((asfloat(v55) * asfloat(v61))); // 1b2c
                v56 = asuint((asfloat(v56) * asfloat(v61))); // 1b30
            }
            s16 = s42 & 0x28u; // 1b34
            scc = s16 != 0u; // 1b34
            scc = s16 == 0x28u; // 1b38
            if (scc)
            {
                v59 = asuint((asfloat(s32) * asfloat(v59))); // 1b40
                v57 = asuint((asfloat(s33) * asfloat(v57))); // 1b44
                v52 = asuint((asfloat(s34) * asfloat(v52))); // 1b48
                v60 = asuint((asfloat(s28) * asfloat(v60))); // 1b4c
                v58 = asuint((asfloat(s29) * asfloat(v58))); // 1b50
                v56 = asuint((asfloat(s30) * asfloat(v56))); // 1b54
            }
            s16 = s42 & 0x10u; // 1b58
            scc = s16 != 0u; // 1b58
            scc = s16 != 0x0u; // 1b5c
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1b70
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1b70
                v54 = asuint((asfloat(s16) - asfloat(v59))); // 1b7c
                v55 = asuint((asfloat(s17) - asfloat(v57))); // 1b80
                v61 = asuint((asfloat(s18) - asfloat(v52))); // 1b84
                v62 = asuint((asfloat(s20) - asfloat(v60))); // 1b88
                v63 = asuint((asfloat(s21) - asfloat(v58))); // 1b8c
                v64 = asuint((asfloat(s22) - asfloat(v56))); // 1b90
                v59 = asuint(mad(asfloat(s19), asfloat(v54), asfloat(v59))); // 1b94
                v57 = asuint(mad(asfloat(s19), asfloat(v55), asfloat(v57))); // 1b98
                v52 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v52))); // 1b9c
                v60 = asuint(mad(asfloat(s19), asfloat(v62), asfloat(v60))); // 1ba0
                v58 = asuint(mad(asfloat(s19), asfloat(v63), asfloat(v58))); // 1ba4
                v56 = asuint(mad(asfloat(s19), asfloat(v64), asfloat(v56))); // 1ba8
            }
            v54 = asuint(max(0.0001f, (-asfloat(s74)))); // 1bb4
            v55 = asuint(max(asfloat(v60), asfloat(v59))); // 1bc0
            v57 = asuint(max(asfloat(v58), asfloat(v57))); // 1bc4
            v48 = asuint((asfloat(s31) - asfloat(v48))); // 1bc8
            v52 = asuint(max(asfloat(v56), asfloat(v52))); // 1bcc
            v54 = asuint((1.0f / asfloat(v54))); // 1bd0
            v48 = asuint((asfloat(v48) * asfloat(v54))); // 1bd4
            v54 = asuint((asfloat(v55) + asfloat(v57))); // 1bd8
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 1be0
            v48 = asuint(max(0.0f, asfloat(v48))); // 1be8
            v52 = asuint((asfloat(v54) + asfloat(v52))); // 1bec
            v48 = asuint((asfloat(v52) * asfloat(v48))); // 1bf0
            v48 = asuint((asfloat(s16) * asfloat(v48))); // 1bf8
            v48 = asuint((-1.442695f * asfloat(v48))); // 1bfc
            v48 = asuint(exp2(asfloat(v48))); // 1c04
            v48 = asuint((1.0f - asfloat(v48))); // 1c08
            v46 = asuint(max(asfloat(v46), asfloat(v48))); // 1c0c
        }
        v46 = asuint(saturate(asfloat(v46))); // 1c24
        v54 = 0x8u & v31; // 1c2c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 1c34
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1c3c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1c3c
        v48 = s24; // 1c48
        v45 = m10 ? s21 : v45; // 1c4c
        v46 = asuint(mad(asfloat(s17), asfloat(v46), asfloat(s16))); // 1c54
        v48 = m10 ? s25 : v48; // 1c5c
        v45 = m12 ? s22 : v45; // 1c64
        m10 = true; // 1c6c
        v52 = m12 ? s26 : v48; // 1c70
        v48 = vcc ? s23 : v45; // 1c78
        v45 = vcc ? s27 : v52; // 1c80
        v52 = asuint((asfloat(v45) * asfloat(v46))); // 1c88
        v45 = 0x3f800000u; // 1c8c
        if (0x0u == v54)
        {
            v45 = asuint(tex(e_0_760).Load(int3(int2(v7, v53), 0)).x); // 1ca8
        }
        v46 = 0x0u; // 1cb8
        m10 = true; // 1cbc
        if (0.0f < asfloat(v45))
        {
            v46 = v45; // 1cd4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1cdc
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1cdc
            v7 = asuint((asfloat(s14) + -1.0f)); // 1ce8
            v7 = asuint(mad(asfloat(v45), asfloat(v7), 1.0f)); // 1cf0
            v48 = asuint((asfloat(v48) * asfloat(v7))); // 1cf8
        }
        s20 = 0x92u; // 1d08
        s21 = 0xc00000u; // 1d0c
        s22 = 0x14000000u; // 1d14
        s23 = 0x0u; // 1d18
        m10 = (2.0f > asfloat(v48)); // 1d1c
        m26 = (vcc || m10); // 1d24
        vcc = m40; // 1d28
        v54 = m26 ? 0x1u : 0x0u; // 1d2c
        v56 = v54; // 1d34
        v45 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v40)), 0.0f).x); // 1d3c
        if (vcc)
        {
            v7 = 0xffffffffu; // 1d4c
            m10 = !m26; // 1d50
            m24 = true; // 1d54
            if (m10)
            {
                s20 = 0x92u; // 1d64
                s21 = 0xc00000u; // 1d68
                s22 = 0x14000000u; // 1d70
                s23 = 0x0u; // 1d74
                { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v40)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); } // 1d7c
                v7 = asuint((asfloat(v42) - asfloat(v55))); // 1d8c
                v53 = asuint((0.5f * asfloat(v44) + asfloat(v56))); // 1d90
                v7 = asuint((asfloat(v52) * asfloat(v7))); // 1d98
                vcc = (asfloat(v42) > asfloat(v53)); // 1d9c
                m10 = !(2.0f < asfloat(v7)); // 1da0
                m10 = (m10 || vcc); // 1da8
                v7 = m10 ? 0xffffffffu : 0x0u; // 1dac
            }
            vcc = (0xffffffffu == v7); // 1db8
            v56 = vcc ? 0x1u : 0x0u; // 1dbc
        }
        v53 = asuint((asfloat(s54) + asfloat(s54))); // 1dc4
        v71 = asuint((asfloat(s53) + asfloat(s53))); // 1dd4
        v7 = asuint((asfloat(v47) * asfloat(v71))); // 1ddc
        s32 = v53; // 1de0
        v58 = asuint((asfloat(v51) * asfloat(v71))); // 1de4
        v57 = v41; // 1de8
        v55 = asuint((0.0f + asfloat(v42))); // 1dec
        v61 = asuint((asfloat(v51) * asfloat(v71) + asfloat(v40))); // 1df0
        v53 = asuint((asfloat(s32) * asfloat(v51))); // 1df8
        v59 = asuint((asfloat(s32) * asfloat(v47))); // 1dfc
        v60 = asuint((asfloat(v47) * asfloat(s32) + asfloat(v41))); // 1e00
        v7 = asuint(mad(0.5f, asfloat(v7), asfloat(v40))); // 1e08
        s23 = 0x0u; // 1e10
        v53 = asuint(mad((-asfloat(v53)), 0.5f, asfloat(v41))); // 1e14
        s22 = 0x18500000u; // 1e1c
        s21 = 0xc00000u; // 1e24
        s20 = 0x3092u; // 1e2c
        v57 = asuint(mad(0.25f, asfloat(v59), asfloat(v57))); // 1e30
        v58 = asuint(mad(0.25f, (-asfloat(v58)), asfloat(v40))); // 1e38
        v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v53), asfloat(v7)), asfloat(v55))); // 1e48
        v53 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v60), asfloat(v61)), asfloat(v55))); // 1e54
        m28 = true; // 1e60
        v57 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v57), asfloat(v58)), asfloat(v55))); // 1e64
        v7 = asuint((asfloat(v53) + asfloat(v7))); // 1e74
        v53 = asuint((asfloat(v7) + asfloat(v57))); // 1e7c
        v7 = 0x0u; // 1e80
        v53 = asuint((0.33333334f * asfloat(v53))); // 1e84
        if (0x0u == v56)
        {
            vcc = !(0.0001f > asfloat(v53)); // 1e94
            v56 = 0x0u; // 1e9c
            m10 = !m8; // 1ea0
            m10 = (m10 || vcc); // 1ea4
            m30 = true; // 1ea8
            if (m10)
            {
                v7 = asuint((asfloat(v47) * asfloat(v48))); // 1eb0
                v47 = asuint((asfloat(v51) * asfloat(v48))); // 1eb4
                v51 = v41; // 1ec0
                v58 = v40; // 1ec4
                v56 = asuint((asfloat(s54) * asfloat(v7))); // 1ec8
                v57 = asuint((asfloat(s53) * asfloat(v47))); // 1ecc
                v47 = asuint((asfloat(s54) * asfloat(v47))); // 1ed0
                v7 = asuint((asfloat(s53) * asfloat(v7))); // 1ed4
                s20 = 0x92u; // 1ed8
                v59 = asuint((-0.9238795f * asfloat(v56))); // 1edc
                v60 = asuint((0.9238795f * asfloat(v57))); // 1ee4
                v62 = asuint((-0.9238795f * asfloat(v47))); // 1eec
                v63 = asuint((0.92387974f * asfloat(v47))); // 1ef4
                s21 = 0xc00000u; // 1efc
                v59 = asuint(mad(0.38268343f, asfloat(v47), asfloat(v59))); // 1f04
                v60 = asuint(mad(0.38268343f, asfloat(v7), asfloat(v60))); // 1f0c
                s22 = 0x14000000u; // 1f14
                s23 = 0x0u; // 1f18
                v61 = v41; // 1f1c
                v51 = asuint(mad(0.081189886f, asfloat(v59), asfloat(v51))); // 1f20
                v58 = asuint(mad(0.081189886f, asfloat(v60), asfloat(v58))); // 1f28
                v59 = asuint((-0.9238795f * asfloat(v7))); // 1f30
                v60 = v63; // 1f38
                v62 = asuint(mad(0.38268343f, asfloat(v56), asfloat(v62))); // 1f3c
                v66 = v41; // 1f44
                v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v58)), 0.0f).x); // 1f4c
                v58 = asuint((-0.38268298f * asfloat(v57))); // 1f58
                v60 = asuint(mad(0.38268298f, asfloat(v56), asfloat(v60))); // 1f60
                v61 = asuint(mad(0.17469282f, asfloat(v62), asfloat(v61))); // 1f68
                v59 = asuint(mad(-0.38268343f, asfloat(v57), asfloat(v59))); // 1f70
                v62 = v40; // 1f78
                v58 = asuint(mad(0.92387974f, asfloat(v7), asfloat(v58))); // 1f7c
                v67 = v40; // 1f84
                v65 = asuint((0.3826839f * asfloat(v7))); // 1f88
                v64 = asuint((0.3826839f * asfloat(v47))); // 1f90
                v62 = asuint(mad(0.17469282f, asfloat(v59), asfloat(v62))); // 1f98
                v66 = asuint(mad(0.28937906f, asfloat(v60), asfloat(v66))); // 1fa0
                v67 = asuint(mad(0.28937906f, asfloat(v58), asfloat(v67))); // 1fa8
                v58 = asuint((-0.38268384f * asfloat(v47))); // 1fb0
                v68 = asuint(mad(-0.9238793f, asfloat(v56), (-asfloat(v64)))); // 1fb8
                v69 = v41; // 1fc4
                v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // 1fc8
                v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // 1fd4
                v61 = asuint((-0.38268384f * asfloat(v7))); // 1fe0
                v65 = asuint(mad(0.9238793f, asfloat(v57), (-asfloat(v65)))); // 1fe8
                v70 = v40; // 1ff4
                v66 = asuint((0.3826839f * asfloat(v57))); // 1ff8
                v69 = asuint(mad(0.421875f, asfloat(v68), asfloat(v69))); // 2000
                v58 = asuint(mad(0.9238794f, asfloat(v56), asfloat(v58))); // 2008
                v67 = v41; // 2010
                v70 = asuint(mad(0.421875f, asfloat(v65), asfloat(v70))); // 2014
                v65 = asuint((-0.3826839f * asfloat(v56))); // 201c
                v61 = asuint(mad(-0.9238794f, asfloat(v57), asfloat(v61))); // 2024
                v68 = v40; // 202c
                v67 = asuint(mad(0.5700449f, asfloat(v58), asfloat(v67))); // 2030
                v58 = asuint((-0.92387974f * asfloat(v7))); // 2038
                v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v69), asfloat(v70)), 0.0f).x); // 2040
                v65 = asuint(mad(0.9238793f, asfloat(v47), asfloat(v65))); // 204c
                v47 = v41; // 2054
                v68 = asuint(mad(0.5700449f, asfloat(v61), asfloat(v68))); // 2058
                v66 = asuint(mad(0.9238793f, asfloat(v7), asfloat(v66))); // 2060
                v69 = v40; // 2068
                v61 = asuint(mad(-0.38268295f, asfloat(v56), (-asfloat(v63)))); // 206c
                v63 = v41; // 2078
                v47 = asuint(mad(0.7323776f, asfloat(v65), asfloat(v47))); // 207c
                v58 = asuint(mad(0.38268295f, asfloat(v57), asfloat(v58))); // 2084
                v69 = asuint(mad(0.7323776f, asfloat(v66), asfloat(v69))); // 208c
                v65 = v40; // 2094
                v57 = asuint((-0.9238793f * asfloat(v57))); // 2098
                v66 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v67), asfloat(v68)), 0.0f).x); // 20a0
                v64 = asuint(mad(0.9238793f, asfloat(v56), asfloat(v64))); // 20ac
                v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v69)), 0.0f).x); // 20b4
                v63 = asuint(mad(0.90773046f, asfloat(v61), asfloat(v63))); // 20c0
                v65 = asuint(mad(0.90773046f, asfloat(v58), asfloat(v65))); // 20c8
                v57 = asuint((0.3826839f * asfloat(v7) + asfloat(v57))); // 20d0
                v7 = v41; // 20d8
                v56 = v40; // 20dc
                v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v65)), 0.0f).x); // 20e0
                v7 = asuint(mad(1.0952f, asfloat(v64), asfloat(v7))); // 20ec
                v56 = asuint(mad(1.0952f, asfloat(v57), asfloat(v56))); // 20f4
                v57 = asuint((asfloat(v46) * 0.5f + 0.5f)); // 20fc
                v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v7), asfloat(v56)), 0.0f).x); // 2104
                v56 = asuint((asfloat(v43) + asfloat(v43))); // 2110
                v56 = asuint((asfloat(v57) * asfloat(v56))); // 2114
                v56 = asuint((asfloat(v48) * asfloat(v56))); // 2118
                v57 = asuint(mad(0.081189886f, (-asfloat(v56)), asfloat(v42))); // 211c
                v61 = asuint(mad(0.17469282f, (-asfloat(v56)), asfloat(v42))); // 2128
                v63 = asuint(mad(0.421875f, (-asfloat(v56)), asfloat(v42))); // 2134
                v65 = asuint(mad(0.5700449f, (-asfloat(v56)), asfloat(v42))); // 2140
                v67 = asuint(mad(0.7323776f, (-asfloat(v56)), asfloat(v42))); // 214c
                v68 = asuint(mad(0.90773046f, (-asfloat(v56)), asfloat(v42))); // 2158
                m18 = (asfloat(v57) > asfloat(v51)); // 2168
                v57 = asuint(mad(0.28937906f, (-asfloat(v56)), asfloat(v42))); // 2170
                v56 = asuint(mad(1.0952f, (-asfloat(v56)), asfloat(v42))); // 217c
                vcc = (asfloat(v61) > asfloat(v59)); // 218c
                v61 = m18 ? 0x3f6b3724u : 0x0u; // 2190
                m16 = (asfloat(v57) > asfloat(v60)); // 21a0
                v64 = vcc ? 0x3f534755u : 0x0u; // 21a8
                v57 = asuint((0.0f + asfloat(v61))); // 21b4
                v51 = asuint(mad(asfloat(v51), asfloat(v61), 0.0f)); // 21b8
                v57 = asuint((asfloat(v57) + asfloat(v64))); // 21c0
                v51 = asuint(mad(asfloat(v59), asfloat(v64), asfloat(v51))); // 21c4
                m10 = (asfloat(v63) > asfloat(v62)); // 21cc
                v63 = m16 ? 0x3f35eb41u : 0x0u; // 21d4
                v57 = asuint((asfloat(v57) + asfloat(v63))); // 21e0
                v51 = asuint(mad(asfloat(v60), asfloat(v63), asfloat(v51))); // 21e4
                m12 = (asfloat(v65) > asfloat(v66)); // 21ec
                v65 = m10 ? 0x3f140000u : 0x0u; // 21f4
                m14 = (asfloat(v67) > asfloat(v47)); // 2204
                v67 = m12 ? 0x3edc2314u : 0x0u; // 220c
                v57 = asuint((asfloat(v57) + asfloat(v65))); // 2218
                v61 = m14 ? 0x3e8905ceu : 0x0u; // 221c
                v51 = asuint(mad(asfloat(v62), asfloat(v65), asfloat(v51))); // 2228
                m20 = (asfloat(v68) > asfloat(v58)); // 2230
                v57 = asuint((asfloat(v57) + asfloat(v67))); // 2238
                v51 = asuint(mad(asfloat(v66), asfloat(v67), asfloat(v51))); // 223c
                v57 = asuint((asfloat(v57) + asfloat(v61))); // 2240
                m22 = (asfloat(v56) > asfloat(v7)); // 2248
                v56 = m20 ? 0x3dbcf7d0u : 0x0u; // 2250
                v51 = asuint(mad(asfloat(v47), asfloat(v61), asfloat(v51))); // 225c
                v59 = m22 ? 0xbdc2f830u : 0x0u; // 2260
                v57 = asuint((asfloat(v57) + asfloat(v56))); // 226c
                v51 = asuint(mad(asfloat(v58), asfloat(v56), asfloat(v51))); // 2270
                v56 = asuint((0.0009765625f * asfloat(v53))); // 2274
                v57 = asuint((asfloat(v57) + asfloat(v59))); // 227c
                v51 = asuint(mad(asfloat(v7), asfloat(v59), asfloat(v51))); // 2280
                v56 = m8 ? 0x3a800000u : v56; // 2284
                v47 = asuint(max(0.00001f, asfloat(v57))); // 2290
                m24 = (0.0f != asfloat(v57)); // 2298
                v47 = asuint((1.0f / asfloat(v47))); // 22a0
                v7 = asuint(mad((-asfloat(v47)), asfloat(v51), asfloat(v42))); // 22a4
                v47 = asuint((1.0f / asfloat(v48))); // 22ac
                v7 = asuint((asfloat(v52) * asfloat(v7))); // 22b0
                v7 = m24 ? v7 : 0x0u; // 22b4
                v7 = asuint(saturate((asfloat(v7) * asfloat(v47)))); // 22bc
                v7 = asuint(max(0.03125f, asfloat(v7))); // 22c4
                v47 = asuint((asfloat(v7) * asfloat(v7))); // 22cc
                v7 = asuint(saturate((3.0f * asfloat(v7)))); // 22d0
                v51 = asuint(min(0.0065917973f, asfloat(v47))); // 22dc
                v57 = asuint(min(0.030517584f, asfloat(v47))); // 22e4
                v58 = asuint(min(0.08374024f, asfloat(v47))); // 22ec
                v59 = asuint(min(0.17797852f, asfloat(v47))); // 22f4
                v7 = asuint((asfloat(v46) * asfloat(v7))); // 22fc
                v51 = asuint(saturate((-0.0009765625f + asfloat(v51)))); // 2300
                v57 = asuint(saturate((-0.0065917973f + asfloat(v57)))); // 230c
                v58 = asuint(saturate((-0.030517584f + asfloat(v58)))); // 2318
                v59 = asuint(saturate((-0.08374024f + asfloat(v59)))); // 2324
                v51 = m18 ? 0x0u : v51; // 2330
                v57 = vcc ? 0x0u : v57; // 2338
                v58 = m16 ? 0x0u : v58; // 2340
                v59 = m10 ? 0x0u : v59; // 2348
                v51 = asuint((asfloat(v56) + asfloat(v51))); // 2350
                v56 = asuint(min(0.32495117f, asfloat(v47))); // 2354
                v51 = asuint((asfloat(v51) + asfloat(v57))); // 235c
                v57 = asuint(min(0.53637695f, asfloat(v47))); // 2360
                v56 = asuint(saturate((-0.17797852f + asfloat(v56)))); // 2368
                v51 = asuint((asfloat(v51) + asfloat(v58))); // 2374
                v58 = asuint(min(0.8239746f, asfloat(v47))); // 2378
                v57 = asuint(saturate((-0.32495117f + asfloat(v57)))); // 2380
                v56 = m12 ? 0x0u : v56; // 238c
                v51 = asuint((asfloat(v51) + asfloat(v59))); // 2394
                v58 = asuint(saturate((-0.53637695f + asfloat(v58)))); // 2398
                v59 = asuint(min(1.1994629f, asfloat(v47))); // 23a4
                v57 = m14 ? 0x0u : v57; // 23ac
                v47 = asuint((1.0f / asfloat(v47))); // 23b4
                v51 = asuint((asfloat(v51) + asfloat(v56))); // 23b8
                v58 = m20 ? 0x0u : v58; // 23bc
                v56 = asuint(saturate((-0.8239746f + asfloat(v59)))); // 23c4
                v51 = asuint((asfloat(v51) + asfloat(v57))); // 23d0
                v56 = m22 ? 0x0u : v56; // 23d4
                v51 = asuint((asfloat(v51) + asfloat(v58))); // 23dc
                v51 = asuint((asfloat(v51) + asfloat(v56))); // 23e0
                v47 = asuint((asfloat(v51) * asfloat(v47))); // 23e4
                v51 = asuint((asfloat(v53) * asfloat(v47))); // 23e8
                v47 = m8 ? v51 : v47; // 23ec
                v51 = 0x40400000u; // 23f4
                v56 = asuint((asfloat(v47) * asfloat(v47))); // 23fc
                v51 = asuint(mad(-2.0f, asfloat(v47), asfloat(v51))); // 2400
                v47 = asuint(mad(asfloat(v56), asfloat(v51), (-asfloat(v56)))); // 2404
                v56 = asuint(mad(asfloat(v7), asfloat(v47), asfloat(v56))); // 240c
            }
            v7 = 0x1u; // 2414
            v53 = v56; // 2418
        }
        v47 = v53; // 2424
    }
    // 2430: whether every lane of the console wave holds the same v53 (a NaN is unlike everything)
    if (g5f)
    {
        float x = asfloat(v53);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[0u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[1u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g5f) scc = wave_words[0u + own * WORDS] != wave_words[1u + own * WORDS];
    if (g5f)
    {
        if (scc)
        {
            v7 = 0x1u ^ v50; // 2440
            v47 = 0x0u; // 2444
            vcc = m40; // 2448
            v7 = asuint(tex_array(e_0_5e0).Load(int4(int3(v7, v49, v47), 0)).x); // 2450
            v7 = asuint((asfloat(s55) + asfloat(v7))); // 2460
            v7 = asuint(fract(asfloat(v7))); // 2464
            v7 = asuint((asfloat(v7) + asfloat(v7))); // 2468
            v7 = asuint((3.1415927f * asfloat(v7))); // 246c
            v47 = asuint((0.15915494f * asfloat(v7))); // 2474
            v47 = asuint(trunc(asfloat(v47))); // 2478
            v7 = asuint((asfloat(v7) * 0.15915494f + (-asfloat(v47)))); // 247c
            v49 = asuint(sin_turns(asfloat(v7))); // 2484
            v50 = asuint(cos_turns(asfloat(v7))); // 2488
            if (vcc)
            {
                v7 = 0xffffffffu; // 2490
                m10 = !m26; // 2494
                m24 = true; // 2498
                if (m10)
                {
                    s20 = 0x92u; // 24a8
                    s21 = 0xc00000u; // 24ac
                    s22 = 0x14000000u; // 24b4
                    s23 = 0x0u; // 24b8
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v40)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); } // 24c0
                    v7 = asuint((asfloat(v42) - asfloat(v56))); // 24d0
                    v44 = asuint((0.5f * asfloat(v44) + asfloat(v57))); // 24d4
                    v7 = asuint((asfloat(v52) * asfloat(v7))); // 24dc
                    vcc = (asfloat(v42) > asfloat(v44)); // 24e0
                    m10 = !(2.0f < asfloat(v7)); // 24e4
                    m10 = (m10 || vcc); // 24ec
                    v7 = m10 ? 0xffffffffu : 0x0u; // 24f0
                }
                vcc = (0xffffffffu == v7); // 24fc
                v54 = vcc ? 0x1u : 0x0u; // 2500
            }
            v56 = asuint((asfloat(s32) * asfloat(v50))); // 2510
            v57 = asuint((asfloat(v71) * asfloat(v49))); // 2514
            v7 = asuint((asfloat(s32) * asfloat(v49))); // 2518
            v58 = v41; // 251c
            v44 = asuint((asfloat(v71) * asfloat(v50))); // 2520
            v47 = asuint((asfloat(s32) * asfloat(v49) + asfloat(v41))); // 2524
            v51 = asuint((asfloat(v71) * asfloat(v50) + asfloat(v40))); // 252c
            v56 = asuint(mad((-asfloat(v56)), 0.5f, asfloat(v41))); // 2534
            v57 = asuint(mad(0.5f, asfloat(v57), asfloat(v40))); // 253c
            s20 = 0x3092u; // 2544
            s21 = 0xc00000u; // 2548
            s22 = 0x18500000u; // 2550
            s23 = 0x0u; // 2558
            v58 = asuint(mad(0.25f, asfloat(v7), asfloat(v58))); // 255c
            v7 = asuint(mad(0.25f, (-asfloat(v44)), asfloat(v40))); // 2564
            m26 = true; // 2570
            v44 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v47), asfloat(v51)), asfloat(v55))); // 2578
            v47 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v56), asfloat(v57)), asfloat(v55))); // 2584
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v58), asfloat(v7)), asfloat(v55))); // 2590
            v44 = asuint((asfloat(v44) + asfloat(v47))); // 25a0
            v7 = asuint((asfloat(v44) + asfloat(v7))); // 25a8
            v47 = asuint((0.33333334f * asfloat(v7))); // 25ac
            v7 = 0x0u; // 25b4
            if (0x0u == v54)
            {
                vcc = !(0.0001f > asfloat(v47)); // 25c0
                v44 = 0x0u; // 25c8
                m10 = !m8; // 25cc
                m10 = (m10 || vcc); // 25d0
                m28 = true; // 25d4
                if (m10)
                {
                    v7 = asuint((asfloat(v48) * asfloat(v49))); // 25dc
                    v44 = asuint((asfloat(v48) * asfloat(v50))); // 25e0
                    v49 = v41; // 25ec
                    v54 = v40; // 25f0
                    v50 = asuint((asfloat(s54) * asfloat(v7))); // 25f4
                    v51 = asuint((asfloat(s53) * asfloat(v44))); // 25f8
                    v44 = asuint((asfloat(s54) * asfloat(v44))); // 25fc
                    v7 = asuint((asfloat(s53) * asfloat(v7))); // 2600
                    s20 = 0x92u; // 2604
                    v55 = asuint((-0.9238795f * asfloat(v50))); // 2608
                    v56 = asuint((0.9238795f * asfloat(v51))); // 2610
                    v58 = asuint((-0.9238795f * asfloat(v44))); // 2618
                    v59 = asuint((0.92387974f * asfloat(v44))); // 2620
                    s21 = 0xc00000u; // 2628
                    v55 = asuint(mad(0.38268343f, asfloat(v44), asfloat(v55))); // 2630
                    v56 = asuint(mad(0.38268343f, asfloat(v7), asfloat(v56))); // 2638
                    s22 = 0x14000000u; // 2640
                    s23 = 0x0u; // 2644
                    v57 = v41; // 2648
                    v49 = asuint(mad(0.081189886f, asfloat(v55), asfloat(v49))); // 264c
                    v54 = asuint(mad(0.081189886f, asfloat(v56), asfloat(v54))); // 2654
                    v55 = asuint((-0.9238795f * asfloat(v7))); // 265c
                    v56 = v59; // 2664
                    v58 = asuint(mad(0.38268343f, asfloat(v50), asfloat(v58))); // 2668
                    v62 = v41; // 2670
                    v49 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v49), asfloat(v54)), 0.0f).x); // 2678
                    v54 = asuint((-0.38268298f * asfloat(v51))); // 2684
                    v56 = asuint(mad(0.38268298f, asfloat(v50), asfloat(v56))); // 268c
                    v57 = asuint(mad(0.17469282f, asfloat(v58), asfloat(v57))); // 2694
                    v55 = asuint(mad(-0.38268343f, asfloat(v51), asfloat(v55))); // 269c
                    v58 = v40; // 26a4
                    v54 = asuint(mad(0.92387974f, asfloat(v7), asfloat(v54))); // 26a8
                    v63 = v40; // 26b0
                    v61 = asuint((0.3826839f * asfloat(v7))); // 26b4
                    v60 = asuint((0.3826839f * asfloat(v44))); // 26bc
                    v58 = asuint(mad(0.17469282f, asfloat(v55), asfloat(v58))); // 26c4
                    v62 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v62))); // 26cc
                    v63 = asuint(mad(0.28937906f, asfloat(v54), asfloat(v63))); // 26d4
                    v54 = asuint((-0.38268384f * asfloat(v44))); // 26dc
                    v64 = asuint(mad(-0.9238793f, asfloat(v50), (-asfloat(v60)))); // 26e4
                    v65 = v41; // 26f0
                    v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v58)), 0.0f).x); // 26f4
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 2700
                    v57 = asuint((-0.38268384f * asfloat(v7))); // 270c
                    v61 = asuint(mad(0.9238793f, asfloat(v51), (-asfloat(v61)))); // 2714
                    v66 = v40; // 2720
                    v62 = asuint((0.3826839f * asfloat(v51))); // 2724
                    v65 = asuint(mad(0.421875f, asfloat(v64), asfloat(v65))); // 272c
                    v54 = asuint(mad(0.9238794f, asfloat(v50), asfloat(v54))); // 2734
                    v63 = v41; // 273c
                    v66 = asuint(mad(0.421875f, asfloat(v61), asfloat(v66))); // 2740
                    v61 = asuint((-0.3826839f * asfloat(v50))); // 2748
                    v57 = asuint(mad(-0.9238794f, asfloat(v51), asfloat(v57))); // 2750
                    v64 = v40; // 2758
                    v63 = asuint(mad(0.5700449f, asfloat(v54), asfloat(v63))); // 275c
                    v54 = asuint((-0.92387974f * asfloat(v7))); // 2764
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 276c
                    v61 = asuint(mad(0.9238793f, asfloat(v44), asfloat(v61))); // 2778
                    v44 = v41; // 2780
                    v64 = asuint(mad(0.5700449f, asfloat(v57), asfloat(v64))); // 2784
                    v62 = asuint(mad(0.9238793f, asfloat(v7), asfloat(v62))); // 278c
                    v65 = v40; // 2794
                    v57 = asuint(mad(-0.38268295f, asfloat(v50), (-asfloat(v59)))); // 2798
                    v59 = v41; // 27a4
                    v44 = asuint(mad(0.7323776f, asfloat(v61), asfloat(v44))); // 27a8
                    v54 = asuint(mad(0.38268295f, asfloat(v51), asfloat(v54))); // 27b0
                    v65 = asuint(mad(0.7323776f, asfloat(v62), asfloat(v65))); // 27b8
                    v61 = v40; // 27c0
                    v51 = asuint((-0.9238793f * asfloat(v51))); // 27c4
                    v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v64)), 0.0f).x); // 27cc
                    v60 = asuint(mad(0.9238793f, asfloat(v50), asfloat(v60))); // 27d8
                    v44 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v44), asfloat(v65)), 0.0f).x); // 27e0
                    v59 = asuint(mad(0.90773046f, asfloat(v57), asfloat(v59))); // 27ec
                    v61 = asuint(mad(0.90773046f, asfloat(v54), asfloat(v61))); // 27f4
                    v51 = asuint((0.3826839f * asfloat(v7) + asfloat(v51))); // 27fc
                    v7 = v41; // 2804
                    v50 = v40; // 2808
                    v43 = asuint((asfloat(v43) + asfloat(v43))); // 280c
                    v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v61)), 0.0f).x); // 2810
                    v7 = asuint(mad(1.0952f, asfloat(v60), asfloat(v7))); // 281c
                    v50 = asuint(mad(1.0952f, asfloat(v51), asfloat(v50))); // 2824
                    v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v7), asfloat(v50)), 0.0f).x); // 282c
                    v50 = asuint((asfloat(v46) * 0.5f + 0.5f)); // 2838
                    v43 = asuint((asfloat(v50) * asfloat(v43))); // 2840
                    v43 = asuint((asfloat(v48) * asfloat(v43))); // 2844
                    v50 = asuint(mad(0.081189886f, (-asfloat(v43)), asfloat(v42))); // 2848
                    v51 = asuint(mad(0.17469282f, (-asfloat(v43)), asfloat(v42))); // 2854
                    v57 = asuint(mad(0.421875f, (-asfloat(v43)), asfloat(v42))); // 2860
                    v60 = asuint(mad(0.5700449f, (-asfloat(v43)), asfloat(v42))); // 286c
                    v61 = asuint(mad(0.7323776f, (-asfloat(v43)), asfloat(v42))); // 2878
                    v63 = asuint(mad(0.90773046f, (-asfloat(v43)), asfloat(v42))); // 2884
                    m18 = (asfloat(v50) > asfloat(v49)); // 2894
                    v50 = asuint(mad(0.28937906f, (-asfloat(v43)), asfloat(v42))); // 289c
                    v43 = asuint(mad(1.0952f, (-asfloat(v43)), asfloat(v42))); // 28a8
                    vcc = (asfloat(v51) > asfloat(v55)); // 28b8
                    v51 = m18 ? 0x3f6b3724u : 0x0u; // 28bc
                    m16 = (asfloat(v50) > asfloat(v56)); // 28cc
                    v59 = vcc ? 0x3f534755u : 0x0u; // 28d4
                    v50 = asuint((0.0f + asfloat(v51))); // 28e0
                    v49 = asuint(mad(asfloat(v49), asfloat(v51), 0.0f)); // 28e4
                    v50 = asuint((asfloat(v50) + asfloat(v59))); // 28ec
                    v49 = asuint(mad(asfloat(v55), asfloat(v59), asfloat(v49))); // 28f0
                    m10 = (asfloat(v57) > asfloat(v58)); // 28f8
                    v57 = m16 ? 0x3f35eb41u : 0x0u; // 2900
                    v50 = asuint((asfloat(v50) + asfloat(v57))); // 290c
                    v49 = asuint(mad(asfloat(v56), asfloat(v57), asfloat(v49))); // 2910
                    m12 = (asfloat(v60) > asfloat(v62)); // 2918
                    v60 = m10 ? 0x3f140000u : 0x0u; // 2920
                    m14 = (asfloat(v61) > asfloat(v44)); // 2930
                    v61 = m12 ? 0x3edc2314u : 0x0u; // 2938
                    v50 = asuint((asfloat(v50) + asfloat(v60))); // 2944
                    v51 = m14 ? 0x3e8905ceu : 0x0u; // 2948
                    v49 = asuint(mad(asfloat(v58), asfloat(v60), asfloat(v49))); // 2954
                    m20 = (asfloat(v63) > asfloat(v54)); // 295c
                    v50 = asuint((asfloat(v50) + asfloat(v61))); // 2964
                    v49 = asuint(mad(asfloat(v62), asfloat(v61), asfloat(v49))); // 2968
                    v50 = asuint((asfloat(v50) + asfloat(v51))); // 296c
                    m22 = (asfloat(v43) > asfloat(v7)); // 2974
                    v43 = m20 ? 0x3dbcf7d0u : 0x0u; // 297c
                    v49 = asuint(mad(asfloat(v44), asfloat(v51), asfloat(v49))); // 2988
                    v55 = m22 ? 0xbdc2f830u : 0x0u; // 298c
                    v50 = asuint((asfloat(v50) + asfloat(v43))); // 2998
                    v49 = asuint(mad(asfloat(v54), asfloat(v43), asfloat(v49))); // 299c
                    v50 = asuint((asfloat(v50) + asfloat(v55))); // 29a0
                    v49 = asuint(mad(asfloat(v7), asfloat(v55), asfloat(v49))); // 29a4
                    v44 = asuint(max(0.00001f, asfloat(v50))); // 29a8
                    m24 = (0.0f != asfloat(v50)); // 29b0
                    v43 = asuint((1.0f / asfloat(v44))); // 29b8
                    v7 = asuint(mad((-asfloat(v43)), asfloat(v49), asfloat(v42))); // 29bc
                    v43 = asuint((1.0f / asfloat(v48))); // 29c4
                    v48 = asuint((0.0009765625f * asfloat(v47))); // 29c8
                    v7 = asuint((asfloat(v52) * asfloat(v7))); // 29d0
                    v48 = m8 ? 0x3a800000u : v48; // 29d4
                    v7 = m24 ? v7 : 0x0u; // 29e0
                    v7 = asuint(saturate((asfloat(v7) * asfloat(v43)))); // 29e8
                    v7 = asuint(max(0.03125f, asfloat(v7))); // 29f0
                    v43 = asuint((asfloat(v7) * asfloat(v7))); // 29f8
                    v7 = asuint(saturate((3.0f * asfloat(v7)))); // 29fc
                    v44 = asuint(min(0.0065917973f, asfloat(v43))); // 2a08
                    v49 = asuint(min(0.030517584f, asfloat(v43))); // 2a10
                    v50 = asuint(min(0.08374024f, asfloat(v43))); // 2a18
                    v51 = asuint(min(0.17797852f, asfloat(v43))); // 2a20
                    v7 = asuint((asfloat(v46) * asfloat(v7))); // 2a28
                    v44 = asuint(saturate((-0.0009765625f + asfloat(v44)))); // 2a2c
                    v49 = asuint(saturate((-0.0065917973f + asfloat(v49)))); // 2a38
                    v50 = asuint(saturate((-0.030517584f + asfloat(v50)))); // 2a44
                    v51 = asuint(saturate((-0.08374024f + asfloat(v51)))); // 2a50
                    v44 = m18 ? 0x0u : v44; // 2a5c
                    v49 = vcc ? 0x0u : v49; // 2a64
                    v50 = m16 ? 0x0u : v50; // 2a6c
                    v51 = m10 ? 0x0u : v51; // 2a74
                    v44 = asuint((asfloat(v48) + asfloat(v44))); // 2a7c
                    v48 = asuint(min(0.32495117f, asfloat(v43))); // 2a80
                    v44 = asuint((asfloat(v44) + asfloat(v49))); // 2a88
                    v49 = asuint(min(0.53637695f, asfloat(v43))); // 2a8c
                    v48 = asuint(saturate((-0.17797852f + asfloat(v48)))); // 2a94
                    v44 = asuint((asfloat(v44) + asfloat(v50))); // 2aa0
                    v50 = asuint(min(0.8239746f, asfloat(v43))); // 2aa4
                    v49 = asuint(saturate((-0.32495117f + asfloat(v49)))); // 2aac
                    v48 = m12 ? 0x0u : v48; // 2ab8
                    v44 = asuint((asfloat(v44) + asfloat(v51))); // 2ac0
                    v50 = asuint(saturate((-0.53637695f + asfloat(v50)))); // 2ac4
                    v51 = asuint(min(1.1994629f, asfloat(v43))); // 2ad0
                    v49 = m14 ? 0x0u : v49; // 2ad8
                    v43 = asuint((1.0f / asfloat(v43))); // 2ae0
                    v44 = asuint((asfloat(v44) + asfloat(v48))); // 2ae4
                    v50 = m20 ? 0x0u : v50; // 2ae8
                    v48 = asuint(saturate((-0.8239746f + asfloat(v51)))); // 2af0
                    v44 = asuint((asfloat(v44) + asfloat(v49))); // 2afc
                    v48 = m22 ? 0x0u : v48; // 2b00
                    v44 = asuint((asfloat(v44) + asfloat(v50))); // 2b08
                    v44 = asuint((asfloat(v44) + asfloat(v48))); // 2b0c
                    v43 = asuint((asfloat(v44) * asfloat(v43))); // 2b10
                    v44 = asuint((asfloat(v47) * asfloat(v43))); // 2b14
                    v47 = 0x40400000u; // 2b18
                    v43 = m8 ? v44 : v43; // 2b20
                    v44 = asuint((asfloat(v43) * asfloat(v43))); // 2b28
                    v47 = asuint(mad(-2.0f, asfloat(v43), asfloat(v47))); // 2b2c
                    v43 = asuint(mad(asfloat(v44), asfloat(v47), (-asfloat(v44)))); // 2b30
                    v44 = asuint(mad(asfloat(v7), asfloat(v43), asfloat(v44))); // 2b38
                }
                v7 = 0x1u; // 2b40
                v47 = v44; // 2b44
            }
        }
        v50 = 0x3f800000u; // 2b4c
        m20 = true; // 2b50
        v49 = v50; // 2b54
        v48 = v50; // 2b58
        if (asfloat(v45) < asfloat(v42))
        {
            s16 = 0x92u; // 2b6c
            s17 = 0xc00000u; // 2b70
            s18 = 0x14500000u; // 2b78
            s19 = 0x0u; // 2b80
            { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v41), asfloat(v40)), 0.0f); v48 = asuint(t.x); v49 = asuint(t.y); v50 = asuint(t.z); } // 2b88
        }
        v40 = 0x0u; // 2b98
        v42 = 0x3f800000u; // 2b9c
        vcc = m70; // 2ba0
        if (vcc)
        {
            v8 = asuint(min(min(asfloat(v8), asfloat(v15)), asfloat(v30))); // 2ba8
            v15 = uint(int(asfloat(s69))); // 2bb0
            v8 = asuint(min(1.0f, asfloat(v8))); // 2bb4
            s8 = v15; // 2bb8
            v15 = asuint(min(asfloat(v8), asfloat(v32))); // 2bbc
            scc = s8 == 0x3u; // 2bc0
            m8 = scc; // 2bc4
            v8 = m8 ? v8 : v15; // 2bc8
            s8 = 0x41855556u; // 2bd0
            v8 = asuint(mad(asfloat(v8), asfloat(s8), -7.0f)); // 2bd8
            v15 = asuint(saturate(asfloat(v8))); // 2be4
            v42 = asuint(saturate((asfloat(v8) + 1.0f))); // 2bec
            v40 = asuint((asfloat(v15) * asfloat(v15))); // 2bf4
        }
        v15 = asuint(saturate((asfloat(v53) + asfloat(v40)))); // 2bf8
        v41 = asuint(saturate((asfloat(v40) + 1.0f))); // 2c00
        v43 = asuint(saturate((asfloat(v47) + asfloat(v40)))); // 2c08
        v8 = asuint(saturate((asfloat(v40) + asfloat(v48)))); // 2c14
        v32 = asuint(saturate((asfloat(v40) + asfloat(v49)))); // 2c1c
        v30 = asuint(saturate((asfloat(v40) + asfloat(v50)))); // 2c24
        v15 = asuint((asfloat(v15) * asfloat(v41))); // 2c2c
        v40 = asuint((asfloat(v41) * asfloat(v43))); // 2c30
    }
    if (g4t)
    {
        cnd = m2; // 2c50
        m2 = true; // 2c50
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 2c64
            v41 = asuint((asfloat(s9) * asfloat(v25))); // 2c70
            v41 = asuint(mad(asfloat(s8), asfloat(v23), asfloat(v41))); // 2c74
            v41 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v41))); // 2c78
            v41 = asuint(saturate((5.0f * asfloat(v41)))); // 2c7c
            v43 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 2c88
            v43 = asuint((asfloat(v41) * asfloat(v43))); // 2c90
            v41 = asuint(saturate(mad((-asfloat(v41)), asfloat(v43), 1.0f))); // 2c94
            v15 = asuint((asfloat(v15) * asfloat(v41))); // 2c9c
            v40 = asuint((asfloat(v40) * asfloat(v41))); // 2ca0
        }
        vcc = (0.0001f < asfloat(v15)); // 2ca8
        m2 = (0.0001f < asfloat(v40)); // 2cb0
        v41 = asuint((asfloat(v11) * asfloat(v15))); // 2cbc
        v43 = asuint((asfloat(v11) * asfloat(v40))); // 2cc0
        vcc = (vcc || m2); // 2cc4
        v11 = vcc ? v41 : v15; // 2cc8
        v15 = vcc ? v43 : v40; // 2ccc
        vcc = (0.0001f < asfloat(v11)); // 2cd0
        m2 = (0.0001f < asfloat(v15)); // 2cd8
        m2 = (vcc || m2); // 2ce4
        m28 = true; // 2ce8
        g6t = m2;
    }
    if (g6t)
    {
        v40 = asuint((1.0f - asfloat(v42))); // 2cf0
        vcc = !m56; // 2cf4
        if (vcc)
        {
            v41 = m66 ? 0x0u : v40; // 2cfc
            scc = s51 == 0x0u; // 2d04
            if (!scc)
            {
                v36 = utex(e_0_6e0).Load(int3(int2(v36, v5), 0)).x; // 30b0
                v36 = asuint(float(v36 & 0xffu)); // 30c0
                v36 = asuint((0.003921569f * asfloat(v36))); // 30c4
                v41 = asuint(saturate(mad(asfloat(v36), asfloat(v36), asfloat(v41)))); // 30cc
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 2d18
                v42 = s3 + v5; // 2d24
                v43 = s2 + v36; // 2d28
                m2 = true; // 2d2c
                v42 = asuint(float(v42)); // 2d30
                v43 = asuint(float(v43)); // 2d34
                v42 = asuint((0.33333334f * asfloat(v42))); // 2d38
                v43 = asuint((0.33333334f * asfloat(v43))); // 2d40
                v44 = asuint(fract(asfloat(v42))); // 2d48
                vcc = (asfloat(v42) >= (-asfloat(v42))); // 2d4c
                v42 = vcc ? v44 : asuint((-asfloat(v44))); // 2d54
                v44 = asuint(fract(asfloat(v43))); // 2d5c
                vcc = (asfloat(v43) >= (-asfloat(v43))); // 2d60
                v42 = asuint((3.0f * asfloat(v42))); // 2d68
                v43 = vcc ? v44 : asuint((-asfloat(v44))); // 2d70
                v42 = asuint((3.0f * asfloat(v42))); // 2d78
                v42 = asuint(mad(3.0f, asfloat(v43), asfloat(v42))); // 2d80
                v42 = uint(int(asfloat(v42))); // 2d88
                v42 = s88 + v42; // 2d8c
                v43 = mul_hi(0x38e38e39u, v42); // 2d90
                v43 = v43 >> (0x1u & 31u); // 2d9c
                v43 = (v43 << (0x3u & 31u)) + v43; // 2da0
                v43 = v42 - v43; // 2da8
                v42 = 0x3f666666u; // 2dac
                if (0x0u != v43)
                {
                    v42 = (v43 << (0x2u & 31u)) + 0x1cu; // 2db8
                    v42 = 0x1cu & v42; // 2dc0
                    v42 = (0x18476352u >> (v42 & 31u)) & 0xfu; // 2dc4
                    v42 = asuint(float(v42 & 0xffu)); // 2dd0
                    v42 = asuint((0.1f * asfloat(v42))); // 2dd4
                }
                v42 = asuint((3.1415927f * asfloat(v42))); // 2de0
                v44 = asuint(float(v5)); // 2de8
                v51 = v5 >> (0x1u & 31u); // 2dfc
                v43 = asuint((0.15915494f * asfloat(v42))); // 2e00
                v46 = v44; // 2e04
                v48 = v44; // 2e08
                v43 = asuint(trunc(asfloat(v43))); // 2e0c
                v42 = asuint((asfloat(v42) * 0.15915494f + (-asfloat(v43)))); // 2e10
                v43 = asuint(float(v36)); // 2e18
                v36 = v36 >> (0x1u & 31u); // 2e1c
                v45 = asuint(cos_turns(asfloat(v42))); // 2e20
                v47 = v43; // 2e24
                v42 = asuint(sin_turns(asfloat(v42))); // 2e28
                v46 = asuint((1.05f * asfloat(v45) + asfloat(v46))); // 2e2c
                v49 = asuint(mad(1.05f, (-asfloat(v45)), asfloat(v43))); // 2e34
                v43 = asuint((1.05f * asfloat(v45) + asfloat(v43))); // 2e40
                v47 = asuint((1.05f * asfloat(v42) + asfloat(v47))); // 2e48
                v48 = asuint((1.05f * asfloat(v42) + asfloat(v48))); // 2e50
                v46 = uint(asfloat(v46)); // 2e58
                v42 = asuint(mad(1.05f, (-asfloat(v42)), asfloat(v44))); // 2e5c
                v44 = uint(asfloat(v49)); // 2e68
                v47 = uint(asfloat(v47)); // 2e6c
                v45 = uint(asfloat(v48)); // 2e70
                v46 = v46 >> (0x1u & 31u); // 2e74
                v43 = uint(asfloat(v43)); // 2e78
                v42 = uint(asfloat(v42)); // 2e7c
                v47 = v47 >> (0x1u & 31u); // 2e80
                v45 = v45 >> (0x1u & 31u); // 2e84
                v44 = v44 >> (0x1u & 31u); // 2e88
                v43 = v43 >> (0x1u & 31u); // 2e8c
                v42 = v42 >> (0x1u & 31u); // 2e90
                v48 = asuint(tex(e_0_6a0).Load(int3(int2(v47, v46), 0)).x); // 2e98
                v49 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v45), 0)).x); // 2ea4
                v50 = asuint(tex(e_0_6a0).Load(int3(int2(v43, v42), 0)).x); // 2eb0
                v46 = utex(e_0_6e0).Load(int3(int2(v47, v46), 0)).x; // 2ebc
                v47 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v42), 0)).x); // 2ec8
                v45 = utex(e_0_6e0).Load(int3(int2(v44, v45), 0)).x; // 2ed4
                v43 = utex(e_0_6e0).Load(int3(int2(v43, v42), 0)).x; // 2ee0
                v42 = utex(e_0_6e0).Load(int3(int2(v44, v42), 0)).x; // 2eec
                v36 = utex(e_0_6e0).Load(int3(int2(v36, v51), 0)).x; // 2ef8
                v44 = asuint((1.0f / abs(asfloat(v48)))); // 2f08
                v48 = asuint((1.0f / abs(asfloat(v49)))); // 2f14
                v51 = (v45 >> 13u) & 0x1u; // 2f20
                v45 = asuint(float(v45 & 0xffu)); // 2f28
                v53 = (v43 >> 13u) & 0x1u; // 2f30
                v44 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 2f38
                v49 = asuint((1.0f / abs(asfloat(v50)))); // 2f40
                v51 = asuint(float(v51 & 0xffu)); // 2f48
                v43 = asuint(float(v43 & 0xffu)); // 2f4c
                v45 = asuint((0.003921569f * asfloat(v45))); // 2f50
                m2 = (0.075f > abs(asfloat(v44))); // 2f58
                v44 = asuint((1.0f / abs(asfloat(v47)))); // 2f64
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v48), 1.0f)); // 2f6c
                v47 = asuint(float(v46 & 0xffu)); // 2f74
                v46 = (v46 >> 13u) & 0x1u; // 2f78
                v50 = m2 ? 0x3f800000u : 0x0u; // 2f80
                m2 = (0.075f > abs(asfloat(v48))); // 2f88
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v49), 1.0f)); // 2f94
                v47 = asuint((0.003921569f * asfloat(v47))); // 2f9c
                v52 = asuint((0.0f + asfloat(v50))); // 2fa4
                v39 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 2fa8
                v49 = m2 ? 0x3f800000u : 0x0u; // 2fb0
                m2 = (0.075f > abs(asfloat(v48))); // 2fb8
                v46 = asuint(float(v46 & 0xffu)); // 2fc4
                v47 = asuint((asfloat(v47) * asfloat(v47))); // 2fc8
                v48 = asuint((asfloat(v52) + asfloat(v49))); // 2fcc
                v44 = m2 ? 0x3f800000u : 0x0u; // 2fd0
                m2 = (0.075f > abs(asfloat(v39))); // 2fd8
                v52 = (v42 >> 13u) & 0x1u; // 2fe8
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 2ff0
                v51 = asuint(float(v53 & 0xffu)); // 2ff4
                v39 = asuint(float(v42 & 0xffu)); // 2ff8
                v42 = asuint((0.003921569f * asfloat(v43))); // 2ffc
                v43 = asuint((asfloat(v45) * asfloat(v45))); // 3004
                v45 = asuint(mad(asfloat(v50), asfloat(v47), 0.0f)); // 3008
                v47 = m2 ? 0x3f800000u : 0x0u; // 3010
                v48 = asuint((asfloat(v48) + asfloat(v44))); // 3018
                v50 = v36 >> (0xdu & 31u); // 3020
                v52 = asuint(float(v52 & 0xffu)); // 3024
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 3028
                v36 = asuint(float(v36 & 0xffu)); // 302c
                v39 = asuint((0.003921569f * asfloat(v39))); // 3030
                v45 = asuint(mad(asfloat(v49), asfloat(v43), asfloat(v45))); // 3038
                v42 = asuint((asfloat(v42) * asfloat(v42))); // 303c
                v43 = asuint((asfloat(v48) + asfloat(v47))); // 3040
                v48 = 0x1u & v50; // 3044
                v46 = asuint((asfloat(v46) + asfloat(v52))); // 3048
                v36 = asuint((0.003921569f * asfloat(v36))); // 304c
                v45 = asuint(mad(asfloat(v44), asfloat(v42), asfloat(v45))); // 3054
                v39 = asuint((asfloat(v39) * asfloat(v39))); // 3058
                v42 = asuint((1.0f / asfloat(v43))); // 305c
                vcc = (0x1u == v48); // 3060
                m2 = (0.0f < asfloat(v46)); // 3064
                v36 = asuint((asfloat(v36) * asfloat(v36))); // 306c
                v45 = asuint(mad(asfloat(v47), asfloat(v39), asfloat(v45))); // 3070
                vcc = (vcc || m2); // 3074
                m2 = (0.0f == asfloat(v43)); // 3078
                v36 = vcc ? 0x0u : v36; // 3080
                v39 = asuint((asfloat(v42) * asfloat(v45))); // 3088
                v36 = m2 ? v36 : v39; // 308c
                v39 = asuint(saturate((asfloat(v41) + asfloat(v36)))); // 3094
                v41 = vcc ? v36 : v39; // 309c
            }
            v11 = asuint((asfloat(v11) * asfloat(v41))); // 30d8
            v15 = asuint((asfloat(v15) * asfloat(v41))); // 30dc
        }
        vcc = (0.0001f < asfloat(v11)); // 30e0
        m2 = (0.0001f < asfloat(v15)); // 30e8
        m2 = (vcc || m2); // 30f4
        m30 = true; // 30f8
        g7t = m2;
    }
    if (g7t)
    {
        v36 = v31 >> (0x3u & 31u); // 3110
        v39 = asuint(saturate((asfloat(v40) + asfloat(v40)))); // 3114
        v41 = 0x3u & v31; // 311c
        v42 = asuint((asfloat(v9) * asfloat(v23))); // 3120
        v36 = 0x1u & v36; // 3124
        v40 = asuint((1.0f - asfloat(v39))); // 3128
        vcc = (0x1u == v41); // 312c
        v39 = asuint((asfloat(v9) * asfloat(v24))); // 3130
        m2 = (0.0f == asfloat(v40)); // 3134
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3140
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 3148
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3150
        m8 = (0x1u == v36); // 315c
        v36 = asuint((asfloat(v9) * asfloat(v25))); // 3164
        m10 = (vcc || m8); // 3168
        vcc = (m10 && m2); // 316c
        v28 = asuint(mad(asfloat(s19), asfloat(v42), asfloat(v28))); // 3174
        v29 = asuint(mad(asfloat(s19), asfloat(v36), asfloat(v29))); // 3178
        v27 = asuint(mad(asfloat(s19), asfloat(v39), asfloat(v27))); // 317c
        scc = s20 != 0x0u; // 3180
        m32 = scc; // 3184
        m10 = true; // 3188
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 319c
            v36 = s15; // 31a8
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 31c0
            v36 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(s17))); // 31cc
        }
        v41 = s16; // 31d8
        v42 = s18; // 31dc
        m10 = true; // 31e0
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 31f4
            v42 = s15; // 3200
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 3218
            v42 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v42))); // 3224
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3238
        m10 = true; // 3240
        if (vcc)
        {
            v39 = s18; // 324c
        }
        else
        {
            v39 = asuint(mad(asfloat(v40), asfloat(s17), asfloat(s16))); // 325c
        }
        m10 = true; // 3268
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 3280
            v43 = s15; // 328c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 32a8
            v43 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v41))); // 32b4
        }
        m10 = !m2; // 32c0
        cnd = m10; // 32c4
        m10 = true; // 32c4
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 32d8
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 32e0
            v41 = asuint((asfloat(s17) - asfloat(s16))); // 32ec
            v44 = asuint((asfloat(v9) - asfloat(s16))); // 32f4
            v45 = asuint((asfloat(s18) - asfloat(v39))); // 32f8
            v46 = asuint((asfloat(s19) - asfloat(v43))); // 32fc
            v47 = asuint((asfloat(s15) - asfloat(v42))); // 3300
            v41 = asuint((1.0f / asfloat(v41))); // 3304
            v41 = asuint(saturate((asfloat(v44) * asfloat(v41)))); // 3308
            v44 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 3310
            v44 = asuint((asfloat(v41) * asfloat(v44))); // 3318
            v41 = asuint((asfloat(v41) * asfloat(v44))); // 331c
            v42 = asuint(mad(asfloat(v41), asfloat(v47), asfloat(v42))); // 3320
            v43 = asuint(mad(asfloat(v41), asfloat(v46), asfloat(v43))); // 3324
            v39 = asuint(mad(asfloat(v45), asfloat(v41), asfloat(v39))); // 3328
        }
        v41 = 0x3f666666u; // 3330
        m8 = !m8; // 3338
        m16 = true; // 3340
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 3354
            v41 = s8; // 3360
        }
        v31 = v31 >> (0x6u & 31u); // 3368
        v31 = 0x1u & v31; // 336c
        m8 = (0x1u == v31); // 3370
        m8 = (m8 || vcc); // 3378
        m16 = true; // 337c
        if (m8)
        {
            v31 = asuint((asfloat(v33) * asfloat(v25))); // 3384
            v44 = 0x3ba3d70au; // 3388
            v31 = asuint((asfloat(v35) * asfloat(v23) + asfloat(v31))); // 3390
            v44 = asuint((0.005f * asfloat(v38) + asfloat(v44))); // 3394
            v31 = asuint((asfloat(v34) * asfloat(v24) + asfloat(v31))); // 339c
            v31 = asuint((asfloat(v31) * asfloat(v31))); // 33a0
            v31 = asuint(saturate(mad((-asfloat(v31)), asfloat(v31), 1.0f))); // 33a4
            v31 = asuint((asfloat(v44) * asfloat(v31))); // 33ac
            v28 = asuint(mad(asfloat(v35), asfloat(v31), asfloat(v28))); // 33b0
            v29 = asuint(mad(asfloat(v33), asfloat(v31), asfloat(v29))); // 33b4
            v27 = asuint(mad(asfloat(v34), asfloat(v31), asfloat(v27))); // 33b8
        }
        else
        {
            v26 = 0xc20u & v26; // 33c4
            m10 = (0x5u != v37); // 33cc
            m8 = (0x0u == v26); // 33d4
            m0 = (m0 && m8); // 33dc
            m0 = (m0 && m10); // 33e0
            cnd = m0; // 33e4
            m0 = true; // 33e4
            if (cnd)
            {
                v26 = asuint((asfloat(v33) * asfloat(v25))); // 33e8
                v31 = 0x3ba3d70au; // 33ec
                v26 = asuint((asfloat(v35) * asfloat(v23) + asfloat(v26))); // 33f4
                v31 = asuint((0.005f * asfloat(v38) + asfloat(v31))); // 33f8
                v26 = asuint((asfloat(v34) * asfloat(v24) + asfloat(v26))); // 3400
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 3404
                v26 = asuint(saturate(mad((-asfloat(v26)), asfloat(v26), 1.0f))); // 3408
                v26 = asuint((asfloat(v31) * asfloat(v26))); // 3410
                v28 = asuint(mad(asfloat(v35), asfloat(v26), asfloat(v28))); // 3414
                v29 = asuint(mad(asfloat(v33), asfloat(v26), asfloat(v29))); // 3418
                v27 = asuint(mad(asfloat(v34), asfloat(v26), asfloat(v27))); // 341c
            }
        }
        v26 = 0x3ecccccdu; // 342c
        v26 = vcc ? v26 : 0x40200000u; // 3434
        v26 = asuint(max(asfloat(v9), asfloat(v26))); // 343c
        v31 = asuint((asfloat(v43) * asfloat(v26))); // 3440
        v26 = asuint(sqrt(asfloat(v42))); // 3444
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 344c
        cnd = m2; // 3454
        m2 = true; // 3454
        if (cnd)
        {
            v33 = 0x3e4ccccdu; // 345c
            v33 = vcc ? v33 : 0x41000000u; // 3464
            v34 = asuint(min(asfloat(v33), asfloat(v31))); // 346c
            v33 = s8; // 3474
        }
        else
        {
            v33 = asuint(mad(0.65f, asfloat(v40), 1.0f)); // 3480
            s0 = s8 & 0xffffffefu; // 3490
            scc = s0 != 0u; // 3490
            v34 = s0; // 3498
            m0 = (asfloat(v40) > asfloat(v38)); // 349c
            v31 = asuint(mad(asfloat(v33), asfloat(v31), -8.0f)); // 34a4
            v33 = m0 ? v34 : s8; // 34ac
            v34 = asuint(mad(asfloat(v40), asfloat(v31), 8.0f)); // 34b4
        }
        v35 = asuint((asfloat(s13) * asfloat(v25))); // 34c0
        v25 = asuint((asfloat(s12) * asfloat(v34))); // 34c4
        v31 = asuint((asfloat(s13) * asfloat(v34))); // 34c8
        v34 = asuint((asfloat(s14) * asfloat(v34))); // 34cc
        m8 = !vcc; // 34d4
        v35 = asuint(mad(asfloat(s12), asfloat(v23), asfloat(v35))); // 34d8
        v23 = 0xfffffffdu + v37; // 34dc
        v35 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v35))); // 34e0
        m0 = (0x1u < v23); // 34e4
        v24 = 0x3c4ccccdu; // 34ec
        m2 = (asfloat(0x80000000u) > asfloat(v35)); // 34f4
        m0 = (m0 && m8); // 3500
        v23 = m2 ? 0x3f800000u : 0x0u; // 3504
        m8 = true; // 350c
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 3520
            v24 = s0; // 352c
        }
        v35 = 0x3f933333u; // 354c
        v40 = asuint((asfloat(v28) - asfloat(v25))); // 3554
        v37 = 0x40c00000u; // 3558
        v31 = asuint((asfloat(v29) - asfloat(v31))); // 3560
        v34 = asuint((asfloat(v27) - asfloat(v34))); // 3564
        v25 = vcc ? v35 : 0x3fa00000u; // 3568
        v45 = m32 ? 0x40000000u : 0x3f800000u; // 3570
        v35 = vcc ? v37 : 0x42000000u; // 3578
        v44 = v33 >> (0x2u & 31u); // 3580
        v46 = v33 >> (0x9u & 31u); // 3584
        v46 = 0x1u & v46; // 3588
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3590
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3590
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3590
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3590
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s34 = t.x; s35 = t.y; } // 3598
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // 35a0
        v37 = asuint((asfloat(s9) * asfloat(v40))); // 35ac
        v42 = asuint((asfloat(s11) * asfloat(v40))); // 35b0
        v43 = asuint((asfloat(s8) * asfloat(v40))); // 35b4
        v50 = asuint((asfloat(s35) * asfloat(v28))); // 35b8
        v28 = asuint((asfloat(s34) * asfloat(v28))); // 35bc
        v37 = asuint(mad(asfloat(s13), asfloat(v31), asfloat(v37))); // 35c0
        v42 = asuint(mad(asfloat(s15), asfloat(v31), asfloat(v42))); // 35c4
        v43 = asuint(mad(asfloat(s12), asfloat(v31), asfloat(v43))); // 35c8
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s8 = t.x; s9 = t.y; } // 35cc
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s12 = t.x; s13 = t.y; } // 35d4
        v37 = asuint(mad(asfloat(s17), asfloat(v34), asfloat(v37))); // 35dc
        v42 = asuint(mad(asfloat(s19), asfloat(v34), asfloat(v42))); // 35e0
        v43 = asuint(mad(asfloat(s16), asfloat(v34), asfloat(v43))); // 35e4
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s0 = t.x; s1 = t.y; } // 35e8
        v50 = asuint(mad(asfloat(s33), asfloat(v29), asfloat(v50))); // 35f0
        v37 = asuint((asfloat(s21) + asfloat(v37))); // 35f4
        v42 = asuint((asfloat(s23) + asfloat(v42))); // 35f8
        v28 = asuint(mad(asfloat(s32), asfloat(v29), asfloat(v28))); // 35fc
        v47 = asuint((-0.5f * asfloat(v37))); // 3600
        v48 = asuint((1.0f / asfloat(v42))); // 3604
        v49 = asuint((0.5f * asfloat(v42))); // 3608
        v47 = asuint((0.5f * asfloat(v42) + asfloat(v47))); // 360c
        v37 = asuint((1.0f / asfloat(v35))); // 3610
        v35 = asuint((asfloat(s20) + asfloat(v43))); // 3614
        v50 = asuint(mad(asfloat(s9), asfloat(v27), asfloat(v50))); // 361c
        v28 = asuint(mad(asfloat(s8), asfloat(v27), asfloat(v28))); // 3620
        v49 = asuint(mad(0.5f, asfloat(v35), asfloat(v49))); // 3624
        v35 = asuint(mad(asfloat(v47), asfloat(v48), (-asfloat(v4)))); // 3628
        v29 = asuint((asfloat(s1) + asfloat(v50))); // 3630
        v28 = asuint((asfloat(s0) + asfloat(v28))); // 3634
        m0 = true; // 3638
        v43 = asuint(mad(asfloat(v49), asfloat(v48), (-asfloat(v10)))); // 363c
        v42 = asuint((asfloat(v35) * asfloat(v37))); // 3644
        v35 = asuint((asfloat(s10) * asfloat(v40))); // 3648
        v27 = asuint((1.0f / asfloat(v29))); // 364c
        v29 = 0x1u & v44; // 3650
        v43 = asuint((asfloat(v43) * asfloat(v37))); // 3654
        v40 = asuint((asfloat(s13) * asfloat(v42))); // 3658
        v35 = asuint(mad(asfloat(s14), asfloat(v31), asfloat(v35))); // 365c
        vcc = (0x1u == v29); // 3660
        v31 = asuint((asfloat(s12) * asfloat(v43))); // 3664
        v40 = asuint((asfloat(v40) * asfloat(v40))); // 3668
        v35 = asuint(mad(asfloat(s18), asfloat(v34), asfloat(v35))); // 366c
        v34 = asuint((asfloat(v47) * asfloat(v48))); // 3670
        v40 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v40))); // 3674
        v44 = asuint((asfloat(s22) + asfloat(v35))); // 3678
        v35 = asuint((asfloat(v49) * asfloat(v48))); // 367c
        v49 = asuint((asfloat(v45) * asfloat(v42))); // 3680
        v31 = asuint(sqrt(asfloat(v40))); // 3684
        v40 = asuint((asfloat(v28) * asfloat(v27))); // 3688
        v28 = vcc ? v39 : v36; // 368c
        v27 = 0x3f800000u; // 3690
        v29 = asuint(mad(asfloat(v44), asfloat(v48), (-asfloat(v40)))); // 3694
        v44 = asuint((asfloat(v44) * asfloat(v48))); // 369c
        v31 = asuint((1.0f / asfloat(v31))); // 36a0
        v39 = asuint((asfloat(v29) * asfloat(v37))); // 36a4
        v29 = vcc ? v41 : v26; // 36a8
        v41 = asuint((asfloat(v45) * asfloat(v43))); // 36ac
        v45 = asuint((asfloat(v45) * asfloat(v39))); // 36b0
        v10 = asuint(mad(asfloat(v41), asfloat(v31), asfloat(v10))); // 36b4
        v41 = asuint(mad(asfloat(v49), asfloat(v31), asfloat(v4))); // 36b8
        v40 = asuint(mad(asfloat(v45), asfloat(v31), asfloat(v40))); // 36c0
        v31 = 0xffffffffu; // 36c4
        if (0x1u == v46)
        {
            v27 = asuint((asfloat(v44) - asfloat(v40))); // 36cc
            v31 = asuint((asfloat(v40) - asfloat(v27))); // 36d0
            v27 = asuint(max(abs(asfloat(v27)), asfloat(v31))); // 36d4
            v31 = 0x0u; // 36dc
        }
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v10))); // 36ec
        v46 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v41))); // 36f4
        v47 = 0x20u & v33; // 36fc
        v45 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v40))); // 3700
        m24 = true; // 3708
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 3710
        s1 = 0xc00000u; // 3718
        s2 = 0x14000000u; // 3720
        s3 = 0x0u; // 3724
        s32 = s0 << 0x5u; // 372c
        s0 = 0x1b6u; // 3730
        h8 = s32; // 3734
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v44), asfloat(v46)), 0.0f).x); // 3740
        vcc = (0.0f > asfloat(v44)); // 3750
        v46 = 0x7fffffffu & v44; // 3754
        v44 = vcc ? v26 : v29; // 375c
        g8t = (0x0u == v47);
        g8f = !((0x0u == v47));
    }
    if (g8t)
    {
        m26 = true; // 3768
        if (0xffffffffu == v31)
        {
            v34 = asuint((1.0f - asfloat(v46))); // 377c
            v35 = vcc ? v28 : v36; // 3780
            v47 = asuint((1.0f - asfloat(v45))); // 3784
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 378c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 378c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 378c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 378c
            m2 = true; // 3794
            v34 = asuint((asfloat(s23) + asfloat(v34))); // 379c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 37a0
            v35 = asuint((asfloat(v35) * asfloat(v34))); // 37a4
            v34 = 0x3f800000u; // 37a8
            if (asfloat(v47) < asfloat(v35))
            {
                m0 = (asfloat(v46) < asfloat(v45)); // 37b0
                v34 = m0 ? 0x0u : 0xbf800000u; // 37b8
                v34 = asuint(mad(asfloat(v44), asfloat(v34), 1.0f)); // 37c0
            }
            else
            {
                m0 = false; // 37b0
            }
            m0 = false; // 37e0
        }
        else
        {
            v34 = asuint((asfloat(v45) - asfloat(v46))); // 37d0
            v35 = asuint((asfloat(v37) * asfloat(v27))); // 37d4
            v44 = asuint((1.0f - asfloat(v44))); // 37d8
            v34 = asuint(mad(asfloat(v37), asfloat(v27), asfloat(v34))); // 37dc
            m0 = (abs(asfloat(v34)) < asfloat(v35)); // 37e0
            v34 = m0 ? v44 : 0x3f800000u; // 37e8
        }
        h8 = s32; // 37f4
        v35 = asuint((asfloat(v43) + asfloat(v10))); // 37fc
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 3800
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 3804
        v44 = asuint((asfloat(v25) * asfloat(v42))); // 3808
        s0 = 0x1b6u; // 380c
        s1 = 0xc00000u; // 3810
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v35))); // 3818
        s2 = 0x14000000u; // 3820
        v42 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 3824
        s3 = 0x0u; // 382c
        v40 = asuint((asfloat(v39) + asfloat(v40))); // 3830
        v45 = asuint((asfloat(v25) * asfloat(v39))); // 3834
        v39 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 3838
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 3844
        v10 = asuint((asfloat(v25) * asfloat(v37))); // 3850
        m2 = true; // 3854
        m0 = (0.0f > asfloat(v42)); // 385c
        v42 = 0x7fffffffu & v42; // 3864
        v37 = m0 ? v26 : v29; // 386c
        if (0xffffffffu == v31)
        {
            v46 = asuint((1.0f - asfloat(v42))); // 3884
            v47 = m0 ? v28 : v36; // 3888
            v48 = asuint((1.0f - asfloat(v39))); // 3890
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3898
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3898
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3898
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3898
            m8 = true; // 38a4
            v46 = asuint((asfloat(s23) + asfloat(v46))); // 38a8
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 38ac
            v47 = asuint((asfloat(v47) * asfloat(v46))); // 38b0
            v46 = 0x3f800000u; // 38b4
            if (asfloat(v48) < asfloat(v47))
            {
                m0 = (asfloat(v42) < asfloat(v39)); // 38bc
                v39 = m0 ? 0x0u : 0xbf800000u; // 38c4
                v46 = asuint(mad(asfloat(v37), asfloat(v39), 1.0f)); // 38cc
            }
            else
            {
                m0 = false; // 38bc
            }
            m0 = false; // 38ec
        }
        else
        {
            v39 = asuint((asfloat(v39) - asfloat(v42))); // 38dc
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 38e0
            v37 = asuint((1.0f - asfloat(v37))); // 38e4
            v39 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v39))); // 38e8
            m0 = (abs(asfloat(v39)) < asfloat(v42)); // 38ec
            v46 = m0 ? v37 : 0x3f800000u; // 38f4
        }
        h8 = s32; // 3900
        v39 = asuint((asfloat(v44) + asfloat(v41))); // 3908
        v44 = asuint((asfloat(v25) * asfloat(v44))); // 390c
        v37 = asuint((asfloat(v43) + asfloat(v35))); // 3910
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 3914
        s0 = 0x1b6u; // 3918
        s1 = 0xc00000u; // 391c
        v41 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v39))); // 3924
        s2 = 0x14000000u; // 392c
        v35 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 3930
        s3 = 0x0u; // 3938
        v40 = asuint((asfloat(v45) + asfloat(v40))); // 393c
        v45 = asuint((asfloat(v25) * asfloat(v45))); // 3940
        v41 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v41)), 0.0f).x); // 3948
        v35 = asuint((asfloat(v34) * asfloat(v46))); // 3954
        v46 = asuint((asfloat(v25) * asfloat(v10))); // 3958
        v34 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 395c
        m2 = true; // 3964
        m0 = (0.0f > asfloat(v41)); // 396c
        v41 = 0x7fffffffu & v41; // 3974
        v10 = m0 ? v26 : v29; // 397c
        if (0xffffffffu == v31)
        {
            v43 = asuint((1.0f - asfloat(v41))); // 3994
            v47 = m0 ? v28 : v36; // 3998
            v48 = asuint((1.0f - asfloat(v34))); // 39a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 39a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 39a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 39a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 39a8
            m8 = true; // 39b4
            v43 = asuint((asfloat(s23) + asfloat(v43))); // 39b8
            v49 = asuint((asfloat(s23) + asfloat(v48))); // 39bc
            v48 = 0x3f800000u; // 39c0
            v43 = asuint((asfloat(v47) * asfloat(v43))); // 39c4
            if (asfloat(v49) < asfloat(v43))
            {
                m0 = (asfloat(v41) < asfloat(v34)); // 39cc
                v34 = m0 ? 0x0u : 0xbf800000u; // 39d4
                v48 = asuint(mad(asfloat(v10), asfloat(v34), 1.0f)); // 39dc
            }
            else
            {
                m0 = false; // 39cc
            }
            m0 = false; // 39fc
        }
        else
        {
            v34 = asuint((asfloat(v34) - asfloat(v41))); // 39ec
            v41 = asuint((asfloat(v46) * asfloat(v27))); // 39f0
            v10 = asuint((1.0f - asfloat(v10))); // 39f4
            v34 = asuint((asfloat(v46) * asfloat(v27) + asfloat(v34))); // 39f8
            m0 = (abs(asfloat(v34)) < asfloat(v41)); // 39fc
            v48 = m0 ? v10 : 0x3f800000u; // 3a04
        }
        h8 = s32; // 3a10
        v47 = asuint((asfloat(v44) + asfloat(v39))); // 3a18
        v41 = asuint((asfloat(v42) + asfloat(v37))); // 3a1c
        v43 = asuint((asfloat(v25) * asfloat(v42))); // 3a20
        v42 = asuint((asfloat(v25) * asfloat(v44))); // 3a24
        s0 = 0x1b6u; // 3a28
        s1 = 0xc00000u; // 3a2c
        s2 = 0x14000000u; // 3a34
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v41))); // 3a38
        v34 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v47))); // 3a40
        s3 = 0x0u; // 3a48
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 3a4c
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v34)), 0.0f).x); // 3a54
        v34 = asuint((asfloat(v45) + asfloat(v40))); // 3a60
        v10 = asuint((asfloat(v35) * asfloat(v48))); // 3a64
        v40 = asuint((asfloat(v25) * asfloat(v46))); // 3a68
        m2 = true; // 3a6c
        v37 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v34))); // 3a70
        m0 = (0.0f > asfloat(v44)); // 3a7c
        v45 = 0x7fffffffu & v44; // 3a84
        v35 = m0 ? v26 : v29; // 3a8c
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 3aa4
            v46 = m0 ? v28 : v36; // 3aa8
            v48 = asuint((1.0f - asfloat(v37))); // 3ab0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3ab8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3ab8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3ab8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3ab8
            m8 = true; // 3ac4
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 3ac8
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 3acc
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 3ad0
            v44 = 0x3f800000u; // 3ad4
            if (asfloat(v48) < asfloat(v46))
            {
                m0 = (asfloat(v45) < asfloat(v37)); // 3adc
                v37 = m0 ? 0x0u : 0xbf800000u; // 3ae4
                v44 = asuint(mad(asfloat(v35), asfloat(v37), 1.0f)); // 3aec
            }
            else
            {
                m0 = false; // 3adc
            }
            m0 = false; // 3b0c
        }
        else
        {
            v37 = asuint((asfloat(v37) - asfloat(v45))); // 3afc
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 3b00
            v35 = asuint((1.0f - asfloat(v35))); // 3b04
            v37 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v37))); // 3b08
            m0 = (abs(asfloat(v37)) < asfloat(v44)); // 3b0c
            v44 = m0 ? v35 : 0x3f800000u; // 3b14
        }
        h8 = s32; // 3b20
        v37 = asuint((asfloat(v25) * asfloat(v42))); // 3b28
        v42 = asuint((asfloat(v42) + asfloat(v47))); // 3b2c
        v35 = asuint((asfloat(v25) * asfloat(v43))); // 3b30
        v41 = asuint((asfloat(v43) + asfloat(v41))); // 3b34
        s3 = 0x0u; // 3b38
        s2 = 0x14000000u; // 3b3c
        v45 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v42))); // 3b40
        s1 = 0xc00000u; // 3b48
        v43 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v41))); // 3b50
        s0 = 0x1b6u; // 3b58
        v33 = 0x10u & v33; // 3b5c
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 3b60
        m26 = true; // 3b64
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v43), asfloat(v45)), 0.0f).x); // 3b6c
        m0 = (0x0u == v33); // 3b78
        v33 = asuint((asfloat(v25) * asfloat(v39))); // 3b80
        v43 = asuint((asfloat(v39) + asfloat(v34))); // 3b84
        v39 = asuint((asfloat(v10) * asfloat(v44))); // 3b88
        v34 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 3b8c
        m2 = (0.0f > asfloat(v45)); // 3b98
        v45 = 0x7fffffffu & v45; // 3ba0
        m8 = (m0 || m2); // 3ba8
        v46 = m8 ? 0x3f800000u : 0x0u; // 3bac
        v46 = asuint((asfloat(v29) * asfloat(v46))); // 3bb4
        v10 = m2 ? v26 : v46; // 3bb8
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 3bd0
            v46 = m2 ? v28 : v36; // 3bd4
            v47 = asuint((1.0f - asfloat(v34))); // 3bdc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3be4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3be4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3be4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3be4
            m8 = true; // 3bf0
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 3bf4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 3bf8
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 3bfc
            v44 = 0x3f800000u; // 3c00
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v34)); // 3c08
                v34 = m2 ? 0x0u : 0xbf800000u; // 3c10
                v44 = asuint(mad(asfloat(v34), asfloat(v10), 1.0f)); // 3c18
            }
            else
            {
                m2 = false; // 3c08
            }
            m2 = false; // 3c38
        }
        else
        {
            v34 = asuint((asfloat(v34) - asfloat(v45))); // 3c28
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 3c2c
            v10 = asuint((1.0f - asfloat(v10))); // 3c30
            v34 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v34))); // 3c34
            m2 = (abs(asfloat(v34)) < asfloat(v44)); // 3c38
            v44 = m2 ? v10 : 0x3f800000u; // 3c40
        }
        h8 = s32; // 3c4c
        v34 = asuint((asfloat(v25) * asfloat(v37))); // 3c54
        v42 = asuint((asfloat(v37) + asfloat(v42))); // 3c58
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 3c5c
        v41 = asuint((asfloat(v35) + asfloat(v41))); // 3c60
        s19 = 0x0u; // 3c64
        s18 = 0x14000000u; // 3c68
        v37 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v42))); // 3c6c
        s17 = 0xc00000u; // 3c74
        v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 3c7c
        s16 = 0x1b6u; // 3c84
        v43 = asuint((asfloat(v33) + asfloat(v43))); // 3c88
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 3c8c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 3c90
        m26 = true; // 3c94
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v37)), 0.0f).x); // 3c9c
        v35 = asuint((asfloat(v25) * asfloat(v33))); // 3ca8
        v33 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 3cac
        m2 = (0.0f > asfloat(v37)); // 3cb8
        m8 = (m0 || m2); // 3cc0
        v45 = m8 ? 0x3f800000u : 0x0u; // 3cc4
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 3ccc
        v45 = 0x7fffffffu & v37; // 3cd0
        v37 = m2 ? v26 : v46; // 3cd8
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 3cf0
            v46 = m2 ? v28 : v36; // 3cf4
            v47 = asuint((1.0f - asfloat(v33))); // 3cfc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3d04
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3d04
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3d04
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3d04
            m8 = true; // 3d10
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 3d14
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 3d18
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 3d1c
            v44 = 0x3f800000u; // 3d20
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v33)); // 3d28
                v33 = m2 ? 0x0u : 0xbf800000u; // 3d30
                v44 = asuint(mad(asfloat(v33), asfloat(v37), 1.0f)); // 3d38
            }
            else
            {
                m2 = false; // 3d28
            }
            m2 = false; // 3d58
        }
        else
        {
            v33 = asuint((asfloat(v33) - asfloat(v45))); // 3d48
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 3d4c
            v37 = asuint((1.0f - asfloat(v37))); // 3d50
            v33 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v33))); // 3d54
            m2 = (abs(asfloat(v33)) < asfloat(v44)); // 3d58
            v44 = m2 ? v37 : 0x3f800000u; // 3d60
        }
        h8 = s32; // 3d6c
        v37 = asuint((asfloat(v25) * asfloat(v34))); // 3d74
        v34 = asuint((asfloat(v34) + asfloat(v42))); // 3d78
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 3d7c
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 3d80
        s19 = 0x0u; // 3d84
        s18 = 0x14000000u; // 3d88
        v42 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v34))); // 3d8c
        s17 = 0xc00000u; // 3d94
        v10 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 3d9c
        s16 = 0x1b6u; // 3da4
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 3da8
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 3dac
        m26 = true; // 3db0
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 3db8
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 3dc4
        v42 = asuint((asfloat(v35) + asfloat(v43))); // 3dc8
        v43 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 3dcc
        m2 = (0.0f > asfloat(v45)); // 3dd8
        v45 = 0x7fffffffu & v45; // 3de0
        m8 = (m0 || m2); // 3de8
        v46 = m8 ? 0x3f800000u : 0x0u; // 3dec
        v35 = asuint((asfloat(v29) * asfloat(v46))); // 3df4
        v35 = m2 ? v26 : v35; // 3df8
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 3e10
            v46 = m2 ? v28 : v36; // 3e14
            v47 = asuint((1.0f - asfloat(v43))); // 3e1c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3e24
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3e24
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3e24
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3e24
            m8 = true; // 3e30
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 3e34
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 3e38
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 3e3c
            v44 = 0x3f800000u; // 3e40
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v43)); // 3e48
                v43 = m2 ? 0x0u : 0xbf800000u; // 3e50
                v44 = asuint(mad(asfloat(v43), asfloat(v35), 1.0f)); // 3e58
            }
            else
            {
                m2 = false; // 3e48
            }
            m2 = false; // 3e78
        }
        else
        {
            v43 = asuint((asfloat(v43) - asfloat(v45))); // 3e68
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 3e6c
            v35 = asuint((1.0f - asfloat(v35))); // 3e70
            v43 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v43))); // 3e74
            m2 = (abs(asfloat(v43)) < asfloat(v44)); // 3e78
            v44 = m2 ? v35 : 0x3f800000u; // 3e80
        }
        h8 = s32; // 3e8c
        v43 = asuint((asfloat(v37) + asfloat(v34))); // 3e94
        v35 = asuint((asfloat(v25) * asfloat(v37))); // 3e98
        v34 = asuint((asfloat(v25) * asfloat(v33))); // 3e9c
        v41 = asuint((asfloat(v33) + asfloat(v41))); // 3ea0
        s19 = 0x0u; // 3ea4
        s18 = 0x14000000u; // 3ea8
        v37 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 3eac
        s17 = 0xc00000u; // 3eb4
        v33 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v41))); // 3ebc
        s16 = 0x1b6u; // 3ec4
        v42 = asuint((asfloat(v10) + asfloat(v42))); // 3ec8
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 3ecc
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 3ed0
        m26 = true; // 3ed4
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v37)), 0.0f).x); // 3edc
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 3ee8
        m2 = (0.0f > asfloat(v45)); // 3ef0
        v45 = 0x7fffffffu & v45; // 3ef8
        m8 = (m0 || m2); // 3f00
        v37 = m8 ? 0x3f800000u : 0x0u; // 3f04
        v10 = asuint((asfloat(v29) * asfloat(v37))); // 3f0c
        v37 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v42))); // 3f10
        v10 = m2 ? v26 : v10; // 3f18
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 3f30
            v46 = m2 ? v28 : v36; // 3f34
            v47 = asuint((1.0f - asfloat(v37))); // 3f3c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 3f44
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 3f44
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 3f44
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 3f44
            m8 = true; // 3f50
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 3f54
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 3f58
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 3f5c
            v44 = 0x3f800000u; // 3f60
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v37)); // 3f68
                v37 = m2 ? 0x0u : 0xbf800000u; // 3f70
                v44 = asuint(mad(asfloat(v37), asfloat(v10), 1.0f)); // 3f78
            }
            else
            {
                m2 = false; // 3f68
            }
            m2 = false; // 3f98
        }
        else
        {
            v37 = asuint((asfloat(v37) - asfloat(v45))); // 3f88
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 3f8c
            v10 = asuint((1.0f - asfloat(v10))); // 3f90
            v37 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v37))); // 3f94
            m2 = (abs(asfloat(v37)) < asfloat(v44)); // 3f98
            v44 = m2 ? v10 : 0x3f800000u; // 3fa0
        }
        h8 = s32; // 3fac
        v37 = asuint((asfloat(v25) * asfloat(v35))); // 3fb4
        v43 = asuint((asfloat(v35) + asfloat(v43))); // 3fb8
        v10 = asuint((asfloat(v25) * asfloat(v34))); // 3fbc
        v41 = asuint((asfloat(v34) + asfloat(v41))); // 3fc0
        s19 = 0x0u; // 3fc4
        s18 = 0x14000000u; // 3fc8
        v35 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v43))); // 3fcc
        s17 = 0xc00000u; // 3fd4
        v34 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 3fdc
        s16 = 0x1b6u; // 3fe4
        v42 = asuint((asfloat(v33) + asfloat(v42))); // 3fe8
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 3fec
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 3ff0
        m26 = true; // 3ff4
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // 3ffc
        v34 = asuint((asfloat(v25) * asfloat(v33))); // 4008
        m2 = (0.0f > asfloat(v45)); // 4010
        v45 = 0x7fffffffu & v45; // 4018
        m8 = (m0 || m2); // 4020
        v35 = m8 ? 0x3f800000u : 0x0u; // 4024
        v33 = asuint((asfloat(v29) * asfloat(v35))); // 402c
        v35 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v42))); // 4030
        v33 = m2 ? v26 : v33; // 4038
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 4050
            v46 = m2 ? v28 : v36; // 4054
            v47 = asuint((1.0f - asfloat(v35))); // 405c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4064
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4064
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4064
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4064
            m8 = true; // 4070
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 4074
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4078
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 407c
            v44 = 0x3f800000u; // 4080
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v35)); // 4088
                v35 = m2 ? 0x0u : 0xbf800000u; // 4090
                v44 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // 4098
            }
            else
            {
                m2 = false; // 4088
            }
            m2 = false; // 40b8
        }
        else
        {
            v35 = asuint((asfloat(v35) - asfloat(v45))); // 40a8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 40ac
            v33 = asuint((1.0f - asfloat(v33))); // 40b0
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 40b4
            m2 = (abs(asfloat(v35)) < asfloat(v44)); // 40b8
            v44 = m2 ? v33 : 0x3f800000u; // 40c0
        }
        h8 = s32; // 40cc
        v35 = asuint((asfloat(v25) * asfloat(v37))); // 40d4
        v43 = asuint((asfloat(v37) + asfloat(v43))); // 40d8
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 40dc
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 40e0
        s19 = 0x0u; // 40e4
        s18 = 0x14000000u; // 40e8
        v37 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 40ec
        s17 = 0xc00000u; // 40f4
        v10 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 40fc
        s16 = 0x1b6u; // 4104
        v42 = asuint((asfloat(v34) + asfloat(v42))); // 4108
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 410c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 4110
        m26 = true; // 4114
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v37)), 0.0f).x); // 411c
        v10 = asuint((asfloat(v25) * asfloat(v34))); // 4128
        v34 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 412c
        m2 = (0.0f > asfloat(v37)); // 4138
        m8 = (m0 || m2); // 4140
        v45 = m8 ? 0x3f800000u : 0x0u; // 4144
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 414c
        v45 = 0x7fffffffu & v37; // 4150
        v37 = m2 ? v26 : v46; // 4158
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 4170
            v46 = m2 ? v28 : v36; // 4174
            v47 = asuint((1.0f - asfloat(v34))); // 417c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4184
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4184
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4184
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4184
            m8 = true; // 4190
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 4194
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4198
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 419c
            v44 = 0x3f800000u; // 41a0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v34)); // 41a8
                v34 = m2 ? 0x0u : 0xbf800000u; // 41b0
                v44 = asuint(mad(asfloat(v34), asfloat(v37), 1.0f)); // 41b8
            }
            else
            {
                m2 = false; // 41a8
            }
            m2 = false; // 41d8
        }
        else
        {
            v34 = asuint((asfloat(v34) - asfloat(v45))); // 41c8
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 41cc
            v37 = asuint((1.0f - asfloat(v37))); // 41d0
            v34 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v34))); // 41d4
            m2 = (abs(asfloat(v34)) < asfloat(v44)); // 41d8
            v44 = m2 ? v37 : 0x3f800000u; // 41e0
        }
        h8 = s32; // 41ec
        v37 = asuint((asfloat(v25) * asfloat(v35))); // 41f4
        v43 = asuint((asfloat(v35) + asfloat(v43))); // 41f8
        v35 = asuint((asfloat(v33) + asfloat(v41))); // 41fc
        v34 = asuint((asfloat(v25) * asfloat(v33))); // 4200
        s19 = 0x0u; // 4204
        s18 = 0x14000000u; // 4208
        v41 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v43))); // 420c
        s17 = 0xc00000u; // 4214
        v33 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v35))); // 421c
        s16 = 0x1b6u; // 4224
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 4228
        m26 = true; // 422c
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v41)), 0.0f).x); // 4234
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 4240
        v41 = asuint((asfloat(v10) + asfloat(v42))); // 4244
        v10 = asuint((asfloat(v25) * asfloat(v40))); // 4248
        v42 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 424c
        m2 = (0.0f > asfloat(v45)); // 4258
        v45 = 0x7fffffffu & v45; // 4260
        m8 = (m0 || m2); // 4268
        v46 = m8 ? 0x3f800000u : 0x0u; // 426c
        v46 = asuint((asfloat(v29) * asfloat(v46))); // 4274
        v44 = m2 ? v26 : v46; // 4278
        if (0xffffffffu == v31)
        {
            v40 = asuint((1.0f - asfloat(v45))); // 4290
            v46 = m2 ? v28 : v36; // 4294
            v47 = asuint((1.0f - asfloat(v42))); // 429c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 42a4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 42a4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 42a4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 42a4
            m8 = true; // 42b0
            v40 = asuint((asfloat(s23) + asfloat(v40))); // 42b4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 42b8
            v46 = asuint((asfloat(v46) * asfloat(v40))); // 42bc
            v40 = 0x3f800000u; // 42c0
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v42)); // 42c8
                v40 = m2 ? 0x0u : 0xbf800000u; // 42d0
                v40 = asuint(mad(asfloat(v40), asfloat(v44), 1.0f)); // 42d8
            }
            else
            {
                m2 = false; // 42c8
            }
            m2 = false; // 42f8
        }
        else
        {
            v40 = asuint((asfloat(v42) - asfloat(v45))); // 42e8
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 42ec
            v44 = asuint((1.0f - asfloat(v44))); // 42f0
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // 42f4
            m2 = (abs(asfloat(v40)) < asfloat(v42)); // 42f8
            v40 = m2 ? v44 : 0x3f800000u; // 4300
        }
        h8 = s32; // 430c
        v42 = asuint((asfloat(v25) * asfloat(v37))); // 4314
        v37 = asuint((asfloat(v37) + asfloat(v43))); // 4318
        v43 = asuint((asfloat(v25) * asfloat(v34))); // 431c
        v34 = asuint((asfloat(v34) + asfloat(v35))); // 4320
        s19 = 0x0u; // 4324
        s18 = 0x14000000u; // 4328
        v37 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 432c
        s17 = 0xc00000u; // 4330
        v34 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v34))); // 4338
        s16 = 0x1b6u; // 433c
        m26 = true; // 4340
        v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v37)), 0.0f).x); // 4348
        v37 = asuint((asfloat(v25) * asfloat(v33))); // 4354
        v33 = asuint((asfloat(v33) + asfloat(v41))); // 4358
        v33 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v33))); // 435c
        m2 = (0.0f > asfloat(v34)); // 4364
        v34 = 0x7fffffffu & v34; // 436c
        m0 = (m0 || m2); // 4374
        v35 = m0 ? 0x3f800000u : 0x0u; // 4378
        v35 = asuint((asfloat(v29) * asfloat(v35))); // 4380
        v29 = asuint((asfloat(v39) * asfloat(v40))); // 4384
        v26 = m2 ? v26 : v35; // 4388
        if (0xffffffffu == v31)
        {
            v10 = asuint((1.0f - asfloat(v34))); // 43a0
            v28 = m2 ? v28 : v36; // 43a4
            v31 = asuint((1.0f - asfloat(v33))); // 43ac
            m2 = true; // 43b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 43b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 43b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 43b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 43b8
            v10 = asuint((asfloat(s23) + asfloat(v10))); // 43c4
            v31 = asuint((asfloat(s23) + asfloat(v31))); // 43c8
            v28 = asuint((asfloat(v28) * asfloat(v10))); // 43cc
            v10 = 0x3f800000u; // 43d0
            if (asfloat(v31) < asfloat(v28))
            {
                m0 = (asfloat(v34) < asfloat(v33)); // 43d8
                v10 = m0 ? 0x0u : 0xbf800000u; // 43e0
                v10 = asuint(mad(asfloat(v10), asfloat(v26), 1.0f)); // 43e8
            }
            else
            {
                m0 = false; // 43d8
            }
            m0 = false; // 440c
        }
        else
        {
            v10 = asuint((asfloat(v25) * asfloat(v10))); // 43f8
            v25 = asuint((asfloat(v33) - asfloat(v34))); // 43fc
            v28 = asuint((asfloat(v10) * asfloat(v27))); // 4400
            v25 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v25))); // 4404
            v10 = asuint((1.0f - asfloat(v26))); // 4408
            m0 = (abs(asfloat(v25)) < asfloat(v28)); // 440c
            v10 = m0 ? v10 : 0x3f800000u; // 4414
        }
        v34 = asuint((asfloat(v29) * asfloat(v10))); // 4420
    }
    if (g8f)
    {
        m26 = true; // 442c
        if (0xffffffffu == v31)
        {
            v33 = asuint((1.0f - asfloat(v46))); // 4440
            v47 = vcc ? v28 : v36; // 4444
            v48 = asuint((1.0f - asfloat(v45))); // 4448
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4450
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4450
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4450
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4450
            m0 = true; // 4458
            v33 = asuint((asfloat(s23) + asfloat(v33))); // 4460
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 4464
            v47 = asuint((asfloat(v47) * asfloat(v33))); // 4468
            v33 = 0x3f800000u; // 446c
            if (asfloat(v48) < asfloat(v47))
            {
                vcc = (asfloat(v46) < asfloat(v45)); // 4474
                v33 = vcc ? 0x0u : 0xbf800000u; // 4478
                v33 = asuint(mad(asfloat(v44), asfloat(v33), 1.0f)); // 4480
            }
            else
            {
                vcc = false; // 4474
            }
            vcc = false; // 44a0
        }
        else
        {
            v33 = asuint((asfloat(v45) - asfloat(v46))); // 4490
            v45 = asuint((asfloat(v37) * asfloat(v27))); // 4494
            v44 = asuint((1.0f - asfloat(v44))); // 4498
            v33 = asuint((asfloat(v37) * asfloat(v27) + asfloat(v33))); // 449c
            vcc = (abs(asfloat(v33)) < asfloat(v45)); // 44a0
            v33 = vcc ? v44 : 0x3f800000u; // 44a8
        }
        h8 = s32; // 44b0
        v44 = asuint((asfloat(v43) + asfloat(v10))); // 44b8
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 44bc
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 44c0
        v46 = asuint((asfloat(v25) * asfloat(v42))); // 44c4
        s0 = 0x1b6u; // 44c8
        s1 = 0xc00000u; // 44cc
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v44))); // 44d4
        s2 = 0x14000000u; // 44dc
        v42 = asuint(mad(asfloat(v38), asfloat(v46), asfloat(v41))); // 44e0
        s3 = 0x0u; // 44e8
        v45 = asuint((asfloat(v39) + asfloat(v40))); // 44ec
        v39 = asuint((asfloat(v25) * asfloat(v39))); // 44f0
        m26 = true; // 44f4
        v40 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v45))); // 44f8
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 4504
        v10 = asuint((asfloat(v25) * asfloat(v37))); // 4510
        vcc = (0.0f > asfloat(v42)); // 4518
        v42 = 0x7fffffffu & v42; // 451c
        v37 = vcc ? v26 : v29; // 4524
        if (0xffffffffu == v31)
        {
            v47 = asuint((1.0f - asfloat(v42))); // 4538
            v48 = vcc ? v28 : v36; // 453c
            v49 = asuint((1.0f - asfloat(v40))); // 4540
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4548
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4548
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4548
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4548
            m0 = true; // 4550
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4558
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 455c
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 4560
            v47 = 0x3f800000u; // 4564
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v42) < asfloat(v40)); // 456c
                v40 = vcc ? 0x0u : 0xbf800000u; // 4570
                v47 = asuint(mad(asfloat(v37), asfloat(v40), 1.0f)); // 4578
            }
            else
            {
                vcc = false; // 456c
            }
            vcc = false; // 4598
        }
        else
        {
            v40 = asuint((asfloat(v40) - asfloat(v42))); // 4588
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 458c
            v37 = asuint((1.0f - asfloat(v37))); // 4590
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // 4594
            vcc = (abs(asfloat(v40)) < asfloat(v42)); // 4598
            v47 = vcc ? v37 : 0x3f800000u; // 45a0
        }
        h8 = s32; // 45a8
        v37 = asuint((asfloat(v43) + asfloat(v44))); // 45b0
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 45b4
        v40 = asuint((asfloat(v46) + asfloat(v41))); // 45b8
        v43 = asuint((asfloat(v25) * asfloat(v46))); // 45bc
        s0 = 0x1b6u; // 45c0
        s1 = 0xc00000u; // 45c4
        v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 45cc
        s2 = 0x14000000u; // 45d4
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // 45d8
        s3 = 0x0u; // 45e0
        m26 = true; // 45e4
        v46 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v41), asfloat(v44)), 0.0f).x); // 45ec
        v41 = asuint((asfloat(v39) + asfloat(v45))); // 45f8
        v44 = asuint((asfloat(v25) * asfloat(v39))); // 45fc
        v39 = asuint((asfloat(v33) * asfloat(v47))); // 4600
        v45 = asuint((asfloat(v25) * asfloat(v10))); // 4604
        v33 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 4608
        vcc = (0.0f > asfloat(v46)); // 4614
        v46 = 0x7fffffffu & v46; // 4618
        v10 = vcc ? v26 : v29; // 4620
        if (0xffffffffu == v31)
        {
            v47 = asuint((1.0f - asfloat(v46))); // 4634
            v48 = vcc ? v28 : v36; // 4638
            v49 = asuint((1.0f - asfloat(v33))); // 463c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4644
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4644
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4644
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4644
            m0 = true; // 464c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4654
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 4658
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 465c
            v47 = 0x3f800000u; // 4660
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v46) < asfloat(v33)); // 4668
                v33 = vcc ? 0x0u : 0xbf800000u; // 466c
                v47 = asuint(mad(asfloat(v10), asfloat(v33), 1.0f)); // 4674
            }
            else
            {
                vcc = false; // 4668
            }
            vcc = false; // 4694
        }
        else
        {
            v33 = asuint((asfloat(v33) - asfloat(v46))); // 4684
            v46 = asuint((asfloat(v45) * asfloat(v27))); // 4688
            v10 = asuint((1.0f - asfloat(v10))); // 468c
            v33 = asuint((asfloat(v45) * asfloat(v27) + asfloat(v33))); // 4690
            vcc = (abs(asfloat(v33)) < asfloat(v46)); // 4694
            v47 = vcc ? v10 : 0x3f800000u; // 469c
        }
        h8 = s32; // 46a4
        v46 = asuint((asfloat(v42) + asfloat(v37))); // 46ac
        v10 = asuint((asfloat(v25) * asfloat(v42))); // 46b0
        v40 = asuint((asfloat(v43) + asfloat(v40))); // 46b4
        v33 = asuint((asfloat(v25) * asfloat(v43))); // 46b8
        s0 = 0x1b6u; // 46bc
        s1 = 0xc00000u; // 46c0
        v37 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v46))); // 46c8
        s2 = 0x14000000u; // 46d0
        v42 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v40))); // 46d4
        s3 = 0x0u; // 46dc
        v43 = asuint((asfloat(v39) * asfloat(v47))); // 46e0
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 46e4
        m26 = true; // 46e8
        v48 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v37), asfloat(v42)), 0.0f).x); // 46f0
        v42 = asuint((asfloat(v44) + asfloat(v41))); // 46fc
        v37 = asuint((asfloat(v25) * asfloat(v44))); // 4700
        v44 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v42))); // 4704
        vcc = (0.0f > asfloat(v48)); // 4710
        v45 = 0x7fffffffu & v48; // 4714
        v41 = vcc ? v26 : v29; // 471c
        if (0xffffffffu == v31)
        {
            v47 = asuint((1.0f - asfloat(v45))); // 4730
            v48 = vcc ? v28 : v36; // 4734
            v49 = asuint((1.0f - asfloat(v44))); // 4738
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4740
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4740
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4740
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4740
            m0 = true; // 4748
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 4750
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 4754
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 4758
            v47 = 0x3f800000u; // 475c
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v45) < asfloat(v44)); // 4764
                v44 = vcc ? 0x0u : 0xbf800000u; // 4768
                v47 = asuint(mad(asfloat(v41), asfloat(v44), 1.0f)); // 4770
            }
            else
            {
                vcc = false; // 4764
            }
            vcc = false; // 4790
        }
        else
        {
            v44 = asuint((asfloat(v44) - asfloat(v45))); // 4780
            v45 = asuint((asfloat(v39) * asfloat(v27))); // 4784
            v41 = asuint((1.0f - asfloat(v41))); // 4788
            v44 = asuint((asfloat(v39) * asfloat(v27) + asfloat(v44))); // 478c
            vcc = (abs(asfloat(v44)) < asfloat(v45)); // 4790
            v47 = vcc ? v41 : 0x3f800000u; // 4798
        }
        v41 = asuint((asfloat(v10) + asfloat(v46))); // 47a8
        v40 = asuint((asfloat(v33) + asfloat(v40))); // 47ac
        s0 = 0x1b6u; // 47b0
        s1 = 0xc00000u; // 47b4
        s2 = 0x14000000u; // 47bc
        v35 = asuint((asfloat(v35) - asfloat(v41))); // 47c0
        v34 = asuint((asfloat(v34) - asfloat(v40))); // 47c4
        s3 = 0x0u; // 47c8
        v35 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v41))); // 47cc
        v34 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v40))); // 47d4
        v34 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v34)), 0.0f).x); // 47e0
        vcc = (0.0f > asfloat(v34)); // 47f0
        v34 = asuint((asfloat(v43) * asfloat(v47))); // 47f4
    }
    // 47f8: whether some lane of the console wave has the bit
    if (g8f && vcc) wave_words[2u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g8f) scc = wave_words[2u + own * WORDS] != 0u;
    if (g8f)
    {
        if (scc)
        {
            v35 = asuint((asfloat(v37) + asfloat(v42))); // 4800
            s33 = 0x4u; // 4804
            [loop] for (;;)
            {
                h8 = s32; // 4808
                v44 = asuint((asfloat(v25) * asfloat(v10))); // 4810
                v43 = asuint((asfloat(v25) * asfloat(v33))); // 4814
                s0 = 0x1b6u; // 4818
                s1 = 0xc00000u; // 481c
                s2 = 0x14000000u; // 4824
                v10 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 4828
                v33 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // 4830
                s3 = 0x0u; // 4838
                m26 = true; // 483c
                v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v33)), 0.0f).x); // 4844
                v10 = asuint((asfloat(v25) * asfloat(v37))); // 4850
                v37 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v35))); // 4854
                vcc = (0.0f > asfloat(v33)); // 4860
                v42 = vcc ? 0x3f800000u : 0x0u; // 4864
                v45 = asuint((asfloat(v29) * asfloat(v42))); // 486c
                v42 = asuint((asfloat(v25) * asfloat(v39))); // 4870
                v39 = 0x7fffffffu & v33; // 4874
                v33 = vcc ? v26 : v45; // 487c
                if (0xffffffffu == v31)
                {
                    v45 = asuint((1.0f - asfloat(v39))); // 4890
                    v46 = vcc ? v28 : v36; // 4894
                    v47 = asuint((1.0f - asfloat(v37))); // 4898
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 48a0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 48a0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 48a0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 48a0
                    m0 = true; // 48a8
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 48b0
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 48b4
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 48b8
                    v45 = 0x3f800000u; // 48bc
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v39) < asfloat(v37)); // 48c8
                        v37 = vcc ? 0x0u : 0xbf800000u; // 48cc
                        v45 = asuint(mad(asfloat(v37), asfloat(v33), 1.0f)); // 48d4
                    }
                    else
                    {
                        vcc = false; // 48c8
                    }
                    vcc = false; // 4900
                }
                else
                {
                    v37 = asuint((asfloat(v37) - asfloat(v39))); // 48f0
                    v39 = asuint((asfloat(v27) * asfloat(v42))); // 48f4
                    v33 = asuint((1.0f - asfloat(v33))); // 48f8
                    v37 = asuint((asfloat(v27) * asfloat(v42) + asfloat(v37))); // 48fc
                    vcc = (abs(asfloat(v37)) < asfloat(v39)); // 4900
                    v45 = vcc ? v33 : 0x3f800000u; // 4908
                }
                h8 = s32; // 4914
                v33 = asuint((asfloat(v44) + asfloat(v41))); // 491c
                v37 = asuint((asfloat(v43) + asfloat(v40))); // 4920
                v40 = asuint((asfloat(v25) * asfloat(v43))); // 4924
                v41 = asuint((asfloat(v25) * asfloat(v44))); // 4928
                s0 = 0x1b6u; // 492c
                s1 = 0xc00000u; // 4930
                s2 = 0x14000000u; // 4938
                v43 = asuint(mad(asfloat(v38), asfloat(v40), asfloat(v37))); // 493c
                v39 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v33))); // 4944
                s3 = 0x0u; // 494c
                v35 = asuint((asfloat(v10) + asfloat(v35))); // 4950
                m26 = true; // 4954
                v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v39), asfloat(v43)), 0.0f).x); // 495c
                v39 = asuint((asfloat(v25) * asfloat(v10))); // 4968
                v10 = asuint((asfloat(v34) * asfloat(v45))); // 496c
                v34 = asuint((asfloat(v25) * asfloat(v42))); // 4970
                vcc = (0.0f > asfloat(v44)); // 4978
                v45 = 0x7fffffffu & v44; // 497c
                v43 = vcc ? 0x3f800000u : 0x0u; // 4984
                v46 = asuint((asfloat(v29) * asfloat(v43))); // 498c
                v43 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v35))); // 4990
                v42 = vcc ? v26 : v46; // 4998
                if (0xffffffffu == v31)
                {
                    v44 = asuint((1.0f - asfloat(v45))); // 49b0
                    v46 = vcc ? v28 : v36; // 49b4
                    v47 = asuint((1.0f - asfloat(v43))); // 49b8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 49c0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 49c0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 49c0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 49c0
                    m0 = true; // 49c8
                    v44 = asuint((asfloat(s23) + asfloat(v44))); // 49d0
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 49d4
                    v46 = asuint((asfloat(v46) * asfloat(v44))); // 49d8
                    v44 = 0x3f800000u; // 49dc
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v45) < asfloat(v43)); // 49e8
                        v43 = vcc ? 0x0u : 0xbf800000u; // 49ec
                        v44 = asuint(mad(asfloat(v43), asfloat(v42), 1.0f)); // 49f4
                    }
                    else
                    {
                        vcc = false; // 49e8
                    }
                    vcc = false; // 4a20
                }
                else
                {
                    v43 = asuint((asfloat(v43) - asfloat(v45))); // 4a10
                    v44 = asuint((asfloat(v27) * asfloat(v34))); // 4a14
                    v42 = asuint((1.0f - asfloat(v42))); // 4a18
                    v43 = asuint((asfloat(v27) * asfloat(v34) + asfloat(v43))); // 4a1c
                    vcc = (abs(asfloat(v43)) < asfloat(v44)); // 4a20
                    v44 = vcc ? v42 : 0x3f800000u; // 4a28
                }
                h8 = s32; // 4a34
                v33 = asuint((asfloat(v41) + asfloat(v33))); // 4a3c
                v37 = asuint((asfloat(v40) + asfloat(v37))); // 4a40
                v43 = asuint((asfloat(v25) * asfloat(v41))); // 4a44
                v42 = asuint((asfloat(v25) * asfloat(v40))); // 4a48
                s0 = 0x1b6u; // 4a4c
                s1 = 0xc00000u; // 4a50
                s2 = 0x14000000u; // 4a58
                v40 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v33))); // 4a5c
                v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 4a64
                s3 = 0x0u; // 4a6c
                s33 = s33 + 0x1u; // 4a70
                m26 = true; // 4a74
                v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v40), asfloat(v41)), 0.0f).x); // 4a7c
                v40 = asuint((asfloat(v39) + asfloat(v35))); // 4a88
                v41 = asuint((asfloat(v25) * asfloat(v39))); // 4a8c
                v35 = asuint((asfloat(v10) * asfloat(v44))); // 4a90
                v39 = asuint((asfloat(v25) * asfloat(v34))); // 4a94
                v44 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v40))); // 4a98
                vcc = (0.0f > asfloat(v45)); // 4aa4
                v34 = 0x7fffffffu & v45; // 4aa8
                v46 = vcc ? 0x3f800000u : 0x0u; // 4ab0
                v46 = asuint((asfloat(v29) * asfloat(v46))); // 4ab8
                v10 = vcc ? v26 : v46; // 4abc
                if (0xffffffffu == v31)
                {
                    v45 = asuint((1.0f - asfloat(v34))); // 4ad0
                    v46 = vcc ? v28 : v36; // 4ad4
                    v47 = asuint((1.0f - asfloat(v44))); // 4ad8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4ae0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4ae0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4ae0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4ae0
                    m0 = true; // 4ae8
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 4af0
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 4af4
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 4af8
                    v45 = 0x3f800000u; // 4afc
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v34) < asfloat(v44)); // 4b08
                        v34 = vcc ? 0x0u : 0xbf800000u; // 4b0c
                        v45 = asuint(mad(asfloat(v34), asfloat(v10), 1.0f)); // 4b14
                    }
                    else
                    {
                        vcc = false; // 4b08
                    }
                    vcc = false; // 4b40
                }
                else
                {
                    v34 = asuint((asfloat(v44) - asfloat(v34))); // 4b30
                    v44 = asuint((asfloat(v27) * asfloat(v39))); // 4b34
                    v10 = asuint((1.0f - asfloat(v10))); // 4b38
                    v34 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v34))); // 4b3c
                    vcc = (abs(asfloat(v34)) < asfloat(v44)); // 4b40
                    v45 = vcc ? v10 : 0x3f800000u; // 4b48
                }
                h8 = s32; // 4b54
                v34 = asuint((asfloat(v43) + asfloat(v33))); // 4b5c
                v44 = asuint((asfloat(v42) + asfloat(v37))); // 4b60
                v33 = asuint((asfloat(v25) * asfloat(v42))); // 4b64
                v10 = asuint((asfloat(v25) * asfloat(v43))); // 4b68
                s0 = 0x1b6u; // 4b6c
                s1 = 0xc00000u; // 4b70
                s2 = 0x14000000u; // 4b78
                v42 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v44))); // 4b7c
                v37 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v34))); // 4b84
                s3 = 0x0u; // 4b8c
                v40 = asuint((asfloat(v41) + asfloat(v40))); // 4b90
                v39 = asuint((asfloat(v25) * asfloat(v39))); // 4b94
                s33 = s33 + 0x1u; // 4b98
                m26 = true; // 4b9c
                v43 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v37), asfloat(v42)), 0.0f).x); // 4ba4
                v37 = asuint((asfloat(v25) * asfloat(v41))); // 4bb0
                v41 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v40))); // 4bb4
                vcc = (0.0f > asfloat(v43)); // 4bc0
                v43 = 0x7fffffffu & v43; // 4bc4
                v42 = vcc ? 0x3f800000u : 0x0u; // 4bcc
                v46 = asuint((asfloat(v29) * asfloat(v42))); // 4bd4
                v42 = asuint((asfloat(v35) * asfloat(v45))); // 4bd8
                v35 = vcc ? v26 : v46; // 4bdc
                if (0xffffffffu == v31)
                {
                    v45 = asuint((1.0f - asfloat(v43))); // 4bf0
                    v46 = vcc ? v28 : v36; // 4bf4
                    v47 = asuint((1.0f - asfloat(v41))); // 4bf8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4c00
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4c00
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4c00
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4c00
                    m0 = true; // 4c08
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 4c10
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 4c14
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 4c18
                    v45 = 0x3f800000u; // 4c1c
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v43) < asfloat(v41)); // 4c28
                        v41 = vcc ? 0x0u : 0xbf800000u; // 4c2c
                        v45 = asuint(mad(asfloat(v41), asfloat(v35), 1.0f)); // 4c34
                    }
                    else
                    {
                        vcc = false; // 4c28
                    }
                    vcc = false; // 4c60
                }
                else
                {
                    v41 = asuint((asfloat(v41) - asfloat(v43))); // 4c50
                    v43 = asuint((asfloat(v27) * asfloat(v39))); // 4c54
                    v35 = asuint((1.0f - asfloat(v35))); // 4c58
                    v41 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v41))); // 4c5c
                    vcc = (abs(asfloat(v41)) < asfloat(v43)); // 4c60
                    v45 = vcc ? v35 : 0x3f800000u; // 4c68
                }
                s0 = s33 + 0x1u; // 4c74
                v35 = asuint((asfloat(v37) + asfloat(v40))); // 4c78
                v41 = asuint((asfloat(v10) + asfloat(v34))); // 4c7c
                v40 = asuint((asfloat(v33) + asfloat(v44))); // 4c80
                v34 = asuint((asfloat(v42) * asfloat(v45))); // 4c84
                s33 = s0 + 0x1u; // 4c88
                scc = s33 == 0xcu; // 4c8c
                if (scc) break;
            }
        }
    }
    if (g7t)
    {
        v10 = asuint((-1.0f + asfloat(v34))); // 4c98
        v9 = asuint(saturate((asfloat(v9) * asfloat(v24)))); // 4c9c
        v10 = asuint(mad(asfloat(v23), asfloat(v10), 1.0f)); // 4ca4
        v23 = asuint((asfloat(v34) - asfloat(v10))); // 4cac
        v10 = asuint(saturate(mad(asfloat(v9), asfloat(v23), asfloat(v10)))); // 4cb0
        v11 = asuint((asfloat(v11) * asfloat(v10))); // 4cb8
        v15 = asuint((asfloat(v15) * asfloat(v10))); // 4cbc
    }
    if (g4t)
    {
        v9 = asuint((1.0f - asfloat(v11))); // 4ccc
        v10 = asuint((1.0f - asfloat(v15))); // 4cd0
        v23 = asuint((1.0f - asfloat(v8))); // 4cd4
        v24 = asuint((1.0f - asfloat(v32))); // 4cd8
        v25 = asuint((1.0f - asfloat(v30))); // 4cdc
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 4ce4
        v11 = asuint(mad(asfloat(s0), asfloat(v9), asfloat(v11))); // 4cf0
        v15 = asuint(mad(asfloat(s0), asfloat(v10), asfloat(v15))); // 4cf4
        v8 = asuint(mad(asfloat(s0), asfloat(v23), asfloat(v8))); // 4cf8
        v32 = asuint(mad(asfloat(s0), asfloat(v24), asfloat(v32))); // 4cfc
        v30 = asuint(mad(asfloat(s0), asfloat(v25), asfloat(v30))); // 4d00
    }
    if (g3f)
    {
        v7 = v26 >> (0x6u & 31u); // 4d18
        vcc = (0.0f == asfloat(v39)); // 4d34
        v7 = 0x1u & v7; // 4d38
        v11 = 0x3f800000u; // 4d3c
        m0 = (0x1u == v7); // 4d40
        vcc = (vcc && m0); // 4d48
        v7 = asuint(tex(e_0_4a0).Load(int3(int2(v36, v5), 0)).x); // 4d50
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 4d5c
        s28 = buf(e_1_120).Load(b_1_120 + 280u); // 4d64
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4d70
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4d70
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 4d70
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 4d70
        s3 = s28 >> 0x1u; // 4d7c
        s3 = 0x1u & s3; // 4d80
        scc = s3 != 0u; // 4d80
        scc = s3 == 0x1u; // 4d84
        m64 = scc; // 4d88
        v7 = asuint((asfloat(s91) - asfloat(v7))); // 4d90
        v7 = asuint((1.0f / asfloat(v7))); // 4d94
        v7 = asuint((asfloat(s2) * asfloat(v7))); // 4d98
        v39 = vcc ? v7 : v9; // 4d9c
        vcc = !m58; // 4da0
        v7 = asuint(mad(asfloat(v41), asfloat(v39), asfloat(s20))); // 4da4
        v8 = asuint(mad(asfloat(v43), asfloat(v39), asfloat(s21))); // 4dac
        v15 = asuint(mad(asfloat(v40), asfloat(v39), asfloat(s22))); // 4db4
        v54 = asuint((0.0f + asfloat(v7))); // 4dbc
        v55 = asuint((0.0f + asfloat(v8))); // 4dc0
        v56 = asuint((0.0f + asfloat(v15))); // 4dc4
        if (vcc)
        {
            v49 = 0x0u; // 4ddc
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 4de4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 4dec
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 4dec
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 4df4
            v7 = asuint((asfloat(s8) * asfloat(v54))); // 4e00
            v11 = asuint((asfloat(s12) * asfloat(v54))); // 4e04
            v15 = asuint((asfloat(s0) * asfloat(v54))); // 4e08
            v7 = asuint(mad(asfloat(s9), asfloat(v55), asfloat(v7))); // 4e0c
            v11 = asuint(mad(asfloat(s13), asfloat(v55), asfloat(v11))); // 4e10
            v15 = asuint(mad(asfloat(s1), asfloat(v55), asfloat(v15))); // 4e14
            v7 = asuint(mad(asfloat(s10), asfloat(v56), asfloat(v7))); // 4e18
            v11 = asuint(mad(asfloat(s14), asfloat(v56), asfloat(v11))); // 4e1c
            v15 = asuint(mad(asfloat(s2), asfloat(v56), asfloat(v15))); // 4e20
            v8 = asuint((asfloat(s11) + asfloat(v7))); // 4e24
            v11 = asuint((asfloat(s15) + asfloat(v11))); // 4e28
            v7 = asuint((asfloat(s3) + asfloat(v15))); // 4e2c
            v15 = 0x3f800000u; // 4e30
            v50 = asuint(mad(asfloat(v8), 2.0f, -1.0f)); // 4e34
            v51 = asuint(mad(asfloat(v11), 2.0f, -1.0f)); // 4e3c
            m0 = !(abs(asfloat(v50)) > 1.0f); // 4e48
            m2 = !(abs(asfloat(v51)) > 1.0f); // 4e50
            v30 = 0x7fffffffu & v50; // 4e58
            v32 = 0x7fffffffu & v51; // 4e60
            v50 = v49; // 4e68
            v51 = v49; // 4e6c
            m0 = (m0 && m2); // 4e70
            m18 = true; // 4e74
            if (m0)
            {
                v15 = 0x3f800000u; // 4e84
                s0 = 0x92u; // 4e88
                s1 = 0xc00000u; // 4e8c
                s2 = 0x14500000u; // 4e94
                s3 = 0x0u; // 4e9c
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v8), asfloat(v11)), asfloat(v15)); v49 = asuint(t.x); v50 = asuint(t.y); v51 = asuint(t.z); } // 4ea4
                v8 = asuint(max(asfloat(v30), asfloat(v32))); // 4eb0
                v8 = asuint((-0.9f + asfloat(v8))); // 4eb4
                v15 = asuint(saturate((10.0f * asfloat(v8)))); // 4ebc
            }
            v7 = asuint(mad(asfloat(v7), asfloat(v50), (-asfloat(v49)))); // 4ed0
            v8 = asuint(max(0.0f, asfloat(v7))); // 4ed8
            v7 = asuint(min(asfloat(v51), asfloat(v8))); // 4edc
            v7 = asuint((-1.442695f * asfloat(v7))); // 4ee0
            v7 = asuint(exp2(asfloat(v7))); // 4ee8
            v11 = asuint(saturate((asfloat(s17) + asfloat(v7)))); // 4eec
            v8 = asuint((asfloat(s16) - asfloat(v11))); // 4ef4
            v11 = asuint(mad(asfloat(v15), asfloat(v8), asfloat(v11))); // 4ef8
        }
        v7 = uint(int(asfloat(v38))); // 4f04
        v53 = uint(int(asfloat(v6))); // 4f08
        v8 = 0x0u; // 4f0c
        v57 = asuint((asfloat(v47) * asfloat(v39))); // 4f18
        v50 = 0x3fu & v7; // 4f1c
        v49 = 0x3fu & v53; // 4f20
        s51 = s28 & 0x2u; // 4f24
        scc = s51 != 0u; // 4f24
        vcc = (0x0u == v37); // 4f28
        v46 = asuint((asfloat(v46) * asfloat(v39))); // 4f2c
        v15 = asuint(tex_array(e_0_5e0).Load(int4(int3(v50, v49, v8), 0)).x); // 4f34
        s8 = s88 & 0x3fu; // 4f44
        scc = s8 != 0u; // 4f44
        v30 = asuint(float(s8 & 0xffu)); // 4f48
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s66 = t.x; s67 = t.y; } // 4f4c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s52 = t.x; s53 = t.y; s54 = t.z; s55 = t.w; } // 4f54
        s0 = buf(e_1_e0).Load(b_1_e0 + 452u); // 4f5c
        v51 = asuint((0.25f * asfloat(s55))); // 4f68
        scc = s0 != 0x0u; // 4f74
        m0 = (0.0f < asfloat(v52)); // 4f78
        m70 = scc; // 4f80
        scc = s66 != 0x0u; // 4f84
        s53 = v51; // 4f88
        m68 = scc; // 4f8c
        m2 = (vcc && m0); // 4f90
        v15 = asuint((0.618034f * asfloat(v30) + asfloat(v15))); // 4f98
        v30 = asuint((0.618034f * asfloat(v30))); // 4fa0
        v38 = asuint(fract(asfloat(v15))); // 4fa8
        s55 = v30; // 4fac
        v15 = asuint((asfloat(v38) + asfloat(v38))); // 4fb0
        v15 = asuint((3.1415927f * asfloat(v15))); // 4fb4
        v32 = asuint((0.15915494f * asfloat(v15))); // 4fbc
        v32 = asuint(trunc(asfloat(v32))); // 4fc0
        v15 = asuint((asfloat(v15) * 0.15915494f + (-asfloat(v32)))); // 4fc4
        v32 = asuint((asfloat(v45) * asfloat(v39))); // 4fcc
        v47 = asuint(sin_turns(asfloat(v15))); // 4fd0
        v51 = asuint(cos_turns(asfloat(v15))); // 4fd4
        v15 = v8; // 4fd8
        cnd = m2; // 4fdc
        m2 = true; // 4fdc
        if (cnd)
        {
            v8 = buf(e_0_260).Load(at(b_0_260, v42 * 48u + 12u)); // 4ff8
            v8 = v8 >> (0x10u & 31u); // 5004
            v8 = buf(e_0_60).Load(at(b_0_60, v8 * 32u + 24u)); // 5008
            v30 = 0x300000u & v8; // 5014
            v15 = (v8 >> 20u) & 0x1u; // 501c
            vcc = (0x200000u == v30); // 5024
            v8 = vcc ? 0x1u : 0x0u; // 502c
        }
        m2 = (0x0u != v15); // 5040
        v30 = 0x3f800000u; // 5048
        v42 = 0x0u; // 504c
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 5054
        scc = s8 != 0x0u; // 5060
        g9t = !scc;
        g9f = scc;
    }
    if (g9t)
    {
        v8 = v30; // 6840
        v32 = v30; // 6844
        v15 = v42; // 6848
        v40 = v42; // 684c
        v7 = 0x0u; // 6850
    }
    if (g9f)
    {
        v15 = asuint((asfloat(v25) * asfloat(v43))); // 5070
        v30 = asuint(min(abs(asfloat(v48)), asfloat(s90))); // 5074
        vcc = (0x6u != v44); // 507c
        v15 = asuint(mad(asfloat(v23), (-asfloat(v41)), (-asfloat(v15)))); // 5080
        v30 = asuint((0.5f * asfloat(v30))); // 5088
        v15 = asuint(mad(asfloat(v40), (-asfloat(v24)), asfloat(v15))); // 508c
        v40 = asuint((asfloat(s89) * -0.5f)); // 5094
        v30 = vcc ? v30 : 0x0u; // 509c
        vcc = m70; // 50a0
        v15 = asuint((asfloat(v48) * asfloat(v15))); // 50a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 50ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 50ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 50b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 50b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 50b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 50b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 50c0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 50c0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 50c0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 50c0
        v15 = asuint(med3(asfloat(v15), asfloat(v40), asfloat(s90))); // 50c8
        v40 = asuint((asfloat(s75) * asfloat(v38))); // 50d0
        m14 = (0x0u != v8); // 50d4
        v41 = asuint(mad(1.5f, abs(asfloat(v15)), asfloat(v30))); // 50dc
        v30 = asuint(mad(asfloat(s54), asfloat(s33), asfloat(v40))); // 50e8
        v44 = asuint(mad(asfloat(s54), asfloat(s34), asfloat(v40))); // 50f0
        v8 = asuint(mad(asfloat(s54), asfloat(s32), asfloat(v40))); // 50f8
        v40 = asuint(mad(asfloat(s8), asfloat(v46), asfloat(s16))); // 5104
        v42 = asuint(mad(asfloat(s9), asfloat(v57), asfloat(s17))); // 510c
        v45 = s32; // 5114
        v43 = asuint(mad(asfloat(s10), asfloat(v32), asfloat(s18))); // 5118
        v15 = asuint((0.5f - asfloat(v8))); // 5120
        v30 = asuint((0.5f - asfloat(v30))); // 5124
        v44 = asuint((0.5f - asfloat(v44))); // 5128
        v8 = asuint(max(abs(asfloat(v40)), abs(asfloat(v42)))); // 512c
        if (vcc)
        {
            v48 = asuint((-0.5f + asfloat(v43))); // 5138
            v48 = asuint((-0.4f + abs(asfloat(v48)))); // 513c
            v48 = asuint(max(0.0f, asfloat(v48))); // 5148
            v48 = asuint((5.0000005f * asfloat(v48))); // 514c
            v8 = asuint(max(asfloat(v48), asfloat(v8))); // 5154
        }
        v61 = 0x8u; // 5158
        m12 = true; // 515c
        if (asfloat(v8) < asfloat(v15))
        {
            v15 = 0xffffffffu; // 5170
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 5178
            scc = s8 != 0x3f800000u; // 5184
            if (scc)
            {
                v15 = uint(asfloat(s76)); // 518c
                v15 = v15 * v53; // 5198
                v15 = v15 + v7; // 51a0
                v48 = v15 >> (0x5u & 31u); // 51a4
                v15 = 0x1u << (v15 & 31u); // 51a8
                v48 = buf(e_0_220).Load(at(b_0_220, v48 * 4u + 0u)); // 51b4
                v15 = v15 & v48; // 51c0
                vcc = (0x0u != v15); // 51c4
                v15 = vcc ? 0xffffffffu : 0x0u; // 51c8
            }
            vcc = (0xffffffffu == v15); // 51d0
            v61 = vcc ? 0x9u : 0x8u; // 51d4
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 51e0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 51e0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 51e0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 51e0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 51ec
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 51ec
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 51ec
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 51ec
        vcc = m70; // 51f4
        v48 = asuint(mad(asfloat(v46), asfloat(s20), asfloat(s28))); // 51fc
        v52 = asuint(mad(asfloat(v57), asfloat(s21), asfloat(s29))); // 5204
        v58 = asuint(mad(asfloat(v32), asfloat(s22), asfloat(s30))); // 520c
        v15 = asuint(max(abs(asfloat(v48)), abs(asfloat(v52)))); // 5214
        if (vcc)
        {
            v59 = asuint((-0.5f + asfloat(v58))); // 5220
            v59 = asuint((-0.4f + abs(asfloat(v59)))); // 5224
            v59 = asuint(max(0.0f, asfloat(v59))); // 5230
            v59 = asuint((5.0000005f * asfloat(v59))); // 5234
            v15 = asuint(max(asfloat(v59), asfloat(v15))); // 523c
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5240
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5240
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 5240
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 5240
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 524c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 524c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 524c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 524c
        v62 = 0x2u | v61; // 5254
        vcc = (asfloat(v15) < asfloat(v30)); // 5258
        v63 = vcc ? v62 : v61; // 525c
        vcc = m70; // 5260
        v59 = asuint(mad(asfloat(v46), asfloat(s24), asfloat(s36))); // 5268
        v60 = asuint(mad(asfloat(v57), asfloat(s25), asfloat(s37))); // 5270
        v61 = asuint(mad(asfloat(v32), asfloat(s26), asfloat(s38))); // 5278
        v30 = asuint(max(abs(asfloat(v59)), abs(asfloat(v60)))); // 5280
        if (vcc)
        {
            v62 = asuint((-0.5f + asfloat(v61))); // 528c
            v62 = asuint((-0.4f + abs(asfloat(v62)))); // 5290
            v62 = asuint(max(0.0f, asfloat(v62))); // 529c
            v62 = asuint((5.0000005f * asfloat(v62))); // 52a0
            v30 = asuint(max(asfloat(v62), asfloat(v30))); // 52a8
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 52ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 52ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 52ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 52ac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 52b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 52b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 52b4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 52b4
        v64 = 0x4u | v63; // 52bc
        m8 = (asfloat(v30) < asfloat(v44)); // 52c0
        vcc = m70; // 52c8
        v44 = m8 ? v64 : v63; // 52cc
        v62 = s46; // 52d8
        v46 = asuint(mad(asfloat(v46), asfloat(s28), asfloat(s44))); // 52dc
        v57 = asuint(mad(asfloat(v57), asfloat(s29), asfloat(s45))); // 52e4
        v62 = asuint(mad(asfloat(s30), asfloat(v32), asfloat(v62))); // 52ec
        v32 = asuint(max(abs(asfloat(v46)), abs(asfloat(v57)))); // 52f0
        if (vcc)
        {
            v63 = asuint((-0.5f + asfloat(v62))); // 52fc
            v63 = asuint((-0.4f + abs(asfloat(v63)))); // 5300
            v63 = asuint(max(0.0f, asfloat(v63))); // 530c
            v63 = asuint((5.0000005f * asfloat(v63))); // 5310
            v32 = asuint(max(asfloat(v63), asfloat(v32))); // 5318
        }
        v64 = firstbitlow(v44); // 532c
        v65 = asuint((-35.0f + asfloat(v39))); // 5338
        v69 = asuint((1.0f / asfloat(s52))); // 5340
        v44 = 0x9u + v64; // 5344
        m12 = (0x2u == v64); // 5348
        v65 = asuint(saturate((-0.05f * asfloat(v65)))); // 5350
        v68 = asuint(float(int(v64))); // 535c
        vcc = (0x3u == v64); // 5360
        v65 = asuint((asfloat(v65) + asfloat(v65))); // 5364
        v65 = asuint(mad(asfloat(v68), asfloat(v65), 1.0f)); // 5368
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 5374
        v44 = buf(e_1_e0).Load(at(b_1_e0, v44 * 16u + 8u)); // 537c
        s31 = buf(e_1_120).Load(b_1_120 + 292u); // 5388
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5390
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5390
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 5398
        m10 = (0x1u == v64); // 53a4
        v40 = m10 ? v48 : v40; // 53ac
        v58 = m10 ? v58 : v43; // 53b4
        v42 = m10 ? v52 : v42; // 53bc
        v48 = asuint((1.0f / asfloat(v65))); // 53c4
        v40 = m12 ? v59 : v40; // 53c8
        v58 = m12 ? v61 : v58; // 53d0
        v42 = m12 ? v60 : v42; // 53d8
        v59 = asuint((0.5f + asfloat(v68))); // 53e0
        v63 = asuint((asfloat(s29) * asfloat(v25))); // 53e4
        v61 = vcc ? v46 : v40; // 53e8
        v58 = vcc ? v62 : v58; // 53ec
        v42 = vcc ? v57 : v42; // 53f0
        v66 = s21; // 53f8
        v63 = asuint(mad(asfloat(s28), asfloat(v23), asfloat(v63))); // 53fc
        v67 = s17; // 5400
        v70 = s25; // 5404
        v40 = asuint((0.25f * asfloat(v59))); // 5408
        v66 = m10 ? v66 : s20; // 5410
        v63 = asuint(mad(asfloat(s30), asfloat(v24), asfloat(v63))); // 5418
        v67 = m10 ? v67 : s16; // 541c
        v70 = m10 ? v70 : s24; // 5424
        v57 = asuint((asfloat(v41) * asfloat(v48))); // 542c
        v66 = m12 ? s22 : v66; // 5430
        v71 = asuint(saturate((asfloat(v63) + 1.0f))); // 5438
        v67 = m12 ? s18 : v67; // 5440
        v52 = m12 ? s26 : v70; // 5448
        m8 = (0.0f < asfloat(v63)); // 5450
        v65 = vcc ? s23 : v66; // 5458
        v66 = asuint((asfloat(v71) * asfloat(v69))); // 5460
        v43 = vcc ? s19 : v67; // 5464
        v52 = vcc ? s27 : v52; // 546c
        m16 = (0x0u == v64); // 5474
        scc = s31 != 0x0u; // 547c
        v40 = asuint(mad(0.25f, asfloat(v42), asfloat(v40))); // 5480
        v60 = asuint(mad(asfloat(v65), asfloat(v66), asfloat(v43))); // 5488
        v41 = asuint((0.5f + asfloat(v61))); // 5490
        m40 = scc; // 5494
        m14 = (m14 && m8); // 5498
        v46 = asuint(min(asfloat(v60), asfloat(v52))); // 549c
        v52 = v43; // 54a0
        m14 = (m16 && m14); // 54a4
        v48 = asuint((asfloat(v38) * asfloat(v46))); // 54a8
        v42 = asuint(mad((-asfloat(v57)), asfloat(v44), asfloat(v58))); // 54b0
        cnd = m14; // 54b8
        m14 = true; // 54b8
        if (cnd)
        {
            v52 = asuint((1.0f - abs(asfloat(v63)))); // 54bc
            v52 = asuint(mad(7.0f, asfloat(v52), 2.0f)); // 54c4
            v48 = asuint(mad(asfloat(v46), asfloat(v52), asfloat(v48))); // 54d0
            v52 = asuint((asfloat(v43) * asfloat(v52))); // 54d4
        }
        v46 = asuint((asfloat(v52) + asfloat(v48))); // 54ec
        v48 = asuint((1.0f - asfloat(v11))); // 54f0
        v42 = asuint((asfloat(v42) - asfloat(v46))); // 54f4
        v46 = asuint(saturate((1.3333334f * asfloat(v48)))); // 54f8
        s42 = buf(e_0_860).Load(b_0_860 + 1852u); // 5508
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 5510
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5518
        s14 = s42 & 0x3u; // 5524
        scc = s14 != 0u; // 5524
        v48 = asuint((asfloat(v56) - asfloat(s18))); // 5528
        scc = s14 != 0x0u; // 552c
        m18 = scc; // 5530
        m14 = (asfloat(s31) > asfloat(v48)); // 5534
        m14 = (m14 && m18); // 553c
        cnd = m14; // 5540
        m14 = true; // 5540
        if (cnd)
        {
            v56 = s30; // 5550
            v58 = s29; // 5554
            v60 = s28; // 5558
            s18 = s42 & 0x8u; // 555c
            scc = s18 != 0u; // 555c
            scc = s18 != 0x0u; // 5560
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 5568
            v52 = s34; // 5574
            v57 = s33; // 5578
            v59 = s32; // 557c
            if (scc)
            {
                v52 = asuint((asfloat(v54) - asfloat(s16))); // 5584
                v58 = asuint((asfloat(v55) - asfloat(s17))); // 5588
                s44 = 0x92u; // 5594
                s45 = 0xc00000u; // 5598
                s46 = 0x14500000u; // 55a0
                s47 = 0x0u; // 55a8
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 55b0
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 55b0
                v54 = asuint((asfloat(s22) * 0.5f)); // 55bc
                v55 = asuint((asfloat(s23) * 0.5f)); // 55c4
                v56 = asuint((0.5f * asfloat(s22) + asfloat(s20))); // 55cc
                v57 = asuint((0.5f * asfloat(s23) + asfloat(s21))); // 55d4
                v59 = asuint((1.0f / asfloat(s18))); // 55dc
                v56 = asuint((asfloat(v52) - asfloat(v56))); // 55e0
                v57 = asuint((asfloat(v58) - asfloat(v57))); // 55e4
                v54 = asuint((1.0f / asfloat(v54))); // 55e8
                v55 = asuint((1.0f / asfloat(v55))); // 55ec
                v54 = asuint(saturate((abs(asfloat(v56)) * asfloat(v54)))); // 55f0
                v56 = asuint((1.0f / asfloat(s22))); // 55f8
                v55 = asuint(saturate((abs(asfloat(v57)) * asfloat(v55)))); // 55fc
                v62 = asuint(max(asfloat(v54), asfloat(v55))); // 5604
                v54 = asuint((asfloat(v52) - asfloat(s20))); // 5608
                v55 = asuint((asfloat(v58) - asfloat(s21))); // 560c
                v52 = asuint((asfloat(v52) - asfloat(s16))); // 5610
                v58 = asuint((asfloat(v58) - asfloat(s17))); // 5614
                v62 = asuint((-0.8f + asfloat(v62))); // 5618
                v63 = asuint((asfloat(v54) * asfloat(v56))); // 5620
                v54 = asuint((1.0f / asfloat(s23))); // 5624
                v52 = asuint((asfloat(v52) * asfloat(v59))); // 5630
                v62 = asuint(saturate((5.0000005f * asfloat(v62)))); // 5634
                v59 = asuint((1.0f / asfloat(s19))); // 5640
                v65 = asuint(mad((-asfloat(v58)), asfloat(v59), 1.0f)); // 5644
                v66 = asuint(mad(-2.0f, asfloat(v62), 3.0f)); // 564c
                v64 = asuint(mad((-asfloat(v55)), asfloat(v54), 1.0f)); // 5654
                v66 = asuint((asfloat(v62) * asfloat(v66))); // 565c
                v62 = asuint((asfloat(v62) * asfloat(v66))); // 5660
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v63), asfloat(v64)), 0.0f); v54 = asuint(t.x); v55 = asuint(t.y); v56 = asuint(t.z); v57 = asuint(t.w); } // 5668
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v52), asfloat(v65)), 0.0f); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); v61 = asuint(t.w); } // 5684
                v58 = asuint((asfloat(v58) - asfloat(v54))); // 56a0
                v59 = asuint((asfloat(v59) - asfloat(v55))); // 56a4
                v60 = asuint((asfloat(v60) - asfloat(v56))); // 56a8
                v61 = asuint((asfloat(v61) - asfloat(v57))); // 56ac
                v66 = asuint(mad(asfloat(v58), asfloat(v62), asfloat(v54))); // 56b0
                v67 = asuint(mad(asfloat(v59), asfloat(v62), asfloat(v55))); // 56b8
                v68 = asuint(mad(asfloat(v60), asfloat(v62), asfloat(v56))); // 56c0
                v69 = asuint(mad(asfloat(v61), asfloat(v62), asfloat(v57))); // 56c8
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v63), asfloat(v64)), 0.0f); v54 = asuint(t.x); v55 = asuint(t.y); v56 = asuint(t.z); v57 = asuint(t.w); } // 56d4
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v52), asfloat(v65)), 0.0f); v58 = asuint(t.x); v59 = asuint(t.y); v60 = asuint(t.z); v61 = asuint(t.w); } // 56f0
                v52 = asuint((asfloat(v58) - asfloat(v54))); // 5700
                v58 = asuint((asfloat(v59) - asfloat(v55))); // 5704
                v59 = asuint((asfloat(v60) - asfloat(v56))); // 5708
                v60 = asuint((asfloat(v61) - asfloat(v57))); // 570c
                v54 = asuint(mad(asfloat(v52), asfloat(v62), asfloat(v54))); // 5710
                v55 = asuint(mad(asfloat(v58), asfloat(v62), asfloat(v55))); // 5714
                v56 = asuint(mad(asfloat(v59), asfloat(v62), asfloat(v56))); // 5718
                v61 = asuint(mad(asfloat(v60), asfloat(v62), asfloat(v57))); // 571c
                v59 = asuint((asfloat(v66) * asfloat(v69))); // 5724
                v57 = asuint((asfloat(v67) * asfloat(v69))); // 5728
                v52 = asuint((asfloat(v68) * asfloat(v69))); // 572c
                v60 = asuint((asfloat(v54) * asfloat(v61))); // 5730
                v58 = asuint((asfloat(v55) * asfloat(v61))); // 5734
                v56 = asuint((asfloat(v56) * asfloat(v61))); // 5738
            }
            s16 = s42 & 0x28u; // 573c
            scc = s16 != 0u; // 573c
            scc = s16 == 0x28u; // 5740
            if (scc)
            {
                v59 = asuint((asfloat(s32) * asfloat(v59))); // 5748
                v57 = asuint((asfloat(s33) * asfloat(v57))); // 574c
                v52 = asuint((asfloat(s34) * asfloat(v52))); // 5750
                v60 = asuint((asfloat(s28) * asfloat(v60))); // 5754
                v58 = asuint((asfloat(s29) * asfloat(v58))); // 5758
                v56 = asuint((asfloat(s30) * asfloat(v56))); // 575c
            }
            s16 = s42 & 0x10u; // 5760
            scc = s16 != 0u; // 5760
            scc = s16 != 0x0u; // 5764
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5778
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5778
                v54 = asuint((asfloat(s16) - asfloat(v59))); // 5784
                v55 = asuint((asfloat(s17) - asfloat(v57))); // 5788
                v61 = asuint((asfloat(s18) - asfloat(v52))); // 578c
                v62 = asuint((asfloat(s20) - asfloat(v60))); // 5790
                v63 = asuint((asfloat(s21) - asfloat(v58))); // 5794
                v64 = asuint((asfloat(s22) - asfloat(v56))); // 5798
                v59 = asuint(mad(asfloat(s19), asfloat(v54), asfloat(v59))); // 579c
                v57 = asuint(mad(asfloat(s19), asfloat(v55), asfloat(v57))); // 57a0
                v52 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v52))); // 57a4
                v60 = asuint(mad(asfloat(s19), asfloat(v62), asfloat(v60))); // 57a8
                v58 = asuint(mad(asfloat(s19), asfloat(v63), asfloat(v58))); // 57ac
                v56 = asuint(mad(asfloat(s19), asfloat(v64), asfloat(v56))); // 57b0
            }
            v54 = asuint(max(0.0001f, (-asfloat(s74)))); // 57bc
            v55 = asuint(max(asfloat(v60), asfloat(v59))); // 57c8
            v57 = asuint(max(asfloat(v58), asfloat(v57))); // 57cc
            v48 = asuint((asfloat(s31) - asfloat(v48))); // 57d0
            v52 = asuint(max(asfloat(v56), asfloat(v52))); // 57d4
            v54 = asuint((1.0f / asfloat(v54))); // 57d8
            v48 = asuint((asfloat(v48) * asfloat(v54))); // 57dc
            v54 = asuint((asfloat(v55) + asfloat(v57))); // 57e0
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // 57e8
            v48 = asuint(max(0.0f, asfloat(v48))); // 57f0
            v52 = asuint((asfloat(v54) + asfloat(v52))); // 57f4
            v48 = asuint((asfloat(v52) * asfloat(v48))); // 57f8
            v48 = asuint((asfloat(s16) * asfloat(v48))); // 5800
            v48 = asuint((-1.442695f * asfloat(v48))); // 5804
            v48 = asuint(exp2(asfloat(v48))); // 580c
            v48 = asuint((1.0f - asfloat(v48))); // 5810
            v46 = asuint(max(asfloat(v46), asfloat(v48))); // 5814
        }
        v46 = asuint(saturate(asfloat(v46))); // 582c
        v54 = 0x8u & v31; // 5834
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 583c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 5844
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 5844
        v48 = s24; // 5850
        v45 = m10 ? s21 : v45; // 5854
        v46 = asuint(mad(asfloat(s17), asfloat(v46), asfloat(s16))); // 585c
        v48 = m10 ? s25 : v48; // 5864
        v45 = m12 ? s22 : v45; // 586c
        m10 = true; // 5874
        v52 = m12 ? s26 : v48; // 5878
        v48 = vcc ? s23 : v45; // 5880
        v45 = vcc ? s27 : v52; // 5888
        v52 = asuint((asfloat(v45) * asfloat(v46))); // 5890
        v45 = 0x3f800000u; // 5894
        if (0x0u == v54)
        {
            v45 = asuint(tex(e_0_760).Load(int3(int2(v7, v53), 0)).x); // 58b0
        }
        v46 = 0x0u; // 58c0
        m10 = true; // 58c4
        if (0.0f < asfloat(v45))
        {
            v46 = v45; // 58dc
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 58e4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 58e4
            v7 = asuint((asfloat(s14) + -1.0f)); // 58f0
            v7 = asuint(mad(asfloat(v45), asfloat(v7), 1.0f)); // 58f8
            v48 = asuint((asfloat(v48) * asfloat(v7))); // 5900
        }
        s20 = 0x92u; // 5910
        s21 = 0xc00000u; // 5914
        s22 = 0x14000000u; // 591c
        s23 = 0x0u; // 5920
        m10 = (2.0f > asfloat(v48)); // 5924
        m26 = (vcc || m10); // 592c
        vcc = m40; // 5930
        v54 = m26 ? 0x1u : 0x0u; // 5934
        v56 = v54; // 593c
        v45 = asuint(tex(e_0_420).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v40)), 0.0f).x); // 5944
        if (vcc)
        {
            v7 = 0xffffffffu; // 5954
            m10 = !m26; // 5958
            m24 = true; // 595c
            if (m10)
            {
                s20 = 0x92u; // 596c
                s21 = 0xc00000u; // 5970
                s22 = 0x14000000u; // 5978
                s23 = 0x0u; // 597c
                { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v40)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); } // 5984
                v7 = asuint((asfloat(v42) - asfloat(v55))); // 5994
                v53 = asuint((0.5f * asfloat(v44) + asfloat(v56))); // 5998
                v7 = asuint((asfloat(v52) * asfloat(v7))); // 59a0
                vcc = (asfloat(v42) > asfloat(v53)); // 59a4
                m10 = !(2.0f < asfloat(v7)); // 59a8
                m10 = (m10 || vcc); // 59b0
                v7 = m10 ? 0xffffffffu : 0x0u; // 59b4
            }
            vcc = (0xffffffffu == v7); // 59c0
            v56 = vcc ? 0x1u : 0x0u; // 59c4
        }
        v53 = asuint((asfloat(s54) + asfloat(s54))); // 59cc
        v71 = asuint((asfloat(s53) + asfloat(s53))); // 59dc
        v7 = asuint((asfloat(v47) * asfloat(v71))); // 59e4
        s32 = v53; // 59e8
        v58 = asuint((asfloat(v51) * asfloat(v71))); // 59ec
        v57 = v41; // 59f0
        v55 = asuint((0.0f + asfloat(v42))); // 59f4
        v61 = asuint((asfloat(v51) * asfloat(v71) + asfloat(v40))); // 59f8
        v53 = asuint((asfloat(s32) * asfloat(v51))); // 5a00
        v59 = asuint((asfloat(s32) * asfloat(v47))); // 5a04
        v60 = asuint((asfloat(v47) * asfloat(s32) + asfloat(v41))); // 5a08
        v7 = asuint(mad(0.5f, asfloat(v7), asfloat(v40))); // 5a10
        s23 = 0x0u; // 5a18
        v53 = asuint(mad((-asfloat(v53)), 0.5f, asfloat(v41))); // 5a1c
        s22 = 0x18500000u; // 5a24
        s21 = 0xc00000u; // 5a2c
        s20 = 0x3092u; // 5a34
        v57 = asuint(mad(0.25f, asfloat(v59), asfloat(v57))); // 5a38
        v58 = asuint(mad(0.25f, (-asfloat(v58)), asfloat(v40))); // 5a40
        v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v53), asfloat(v7)), asfloat(v55))); // 5a50
        v53 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v60), asfloat(v61)), asfloat(v55))); // 5a5c
        m28 = true; // 5a68
        v57 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v57), asfloat(v58)), asfloat(v55))); // 5a6c
        v7 = asuint((asfloat(v53) + asfloat(v7))); // 5a7c
        v53 = asuint((asfloat(v7) + asfloat(v57))); // 5a84
        v7 = 0x0u; // 5a88
        v53 = asuint((0.33333334f * asfloat(v53))); // 5a8c
        if (0x0u == v56)
        {
            vcc = !(0.0001f > asfloat(v53)); // 5a9c
            v56 = 0x0u; // 5aa4
            m10 = !m8; // 5aa8
            m10 = (m10 || vcc); // 5aac
            m30 = true; // 5ab0
            if (m10)
            {
                v7 = asuint((asfloat(v47) * asfloat(v48))); // 5ab8
                v47 = asuint((asfloat(v51) * asfloat(v48))); // 5abc
                v51 = v41; // 5ac8
                v58 = v40; // 5acc
                v56 = asuint((asfloat(s54) * asfloat(v7))); // 5ad0
                v57 = asuint((asfloat(s53) * asfloat(v47))); // 5ad4
                v47 = asuint((asfloat(s54) * asfloat(v47))); // 5ad8
                v7 = asuint((asfloat(s53) * asfloat(v7))); // 5adc
                s20 = 0x92u; // 5ae0
                v59 = asuint((-0.9238795f * asfloat(v56))); // 5ae4
                v60 = asuint((0.9238795f * asfloat(v57))); // 5aec
                v62 = asuint((-0.9238795f * asfloat(v47))); // 5af4
                v63 = asuint((0.92387974f * asfloat(v47))); // 5afc
                s21 = 0xc00000u; // 5b04
                v59 = asuint(mad(0.38268343f, asfloat(v47), asfloat(v59))); // 5b0c
                v60 = asuint(mad(0.38268343f, asfloat(v7), asfloat(v60))); // 5b14
                s22 = 0x14000000u; // 5b1c
                s23 = 0x0u; // 5b20
                v61 = v41; // 5b24
                v51 = asuint(mad(0.081189886f, asfloat(v59), asfloat(v51))); // 5b28
                v58 = asuint(mad(0.081189886f, asfloat(v60), asfloat(v58))); // 5b30
                v59 = asuint((-0.9238795f * asfloat(v7))); // 5b38
                v60 = v63; // 5b40
                v62 = asuint(mad(0.38268343f, asfloat(v56), asfloat(v62))); // 5b44
                v66 = v41; // 5b4c
                v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v58)), 0.0f).x); // 5b54
                v58 = asuint((-0.38268298f * asfloat(v57))); // 5b60
                v60 = asuint(mad(0.38268298f, asfloat(v56), asfloat(v60))); // 5b68
                v61 = asuint(mad(0.17469282f, asfloat(v62), asfloat(v61))); // 5b70
                v59 = asuint(mad(-0.38268343f, asfloat(v57), asfloat(v59))); // 5b78
                v62 = v40; // 5b80
                v58 = asuint(mad(0.92387974f, asfloat(v7), asfloat(v58))); // 5b84
                v67 = v40; // 5b8c
                v65 = asuint((0.3826839f * asfloat(v7))); // 5b90
                v64 = asuint((0.3826839f * asfloat(v47))); // 5b98
                v62 = asuint(mad(0.17469282f, asfloat(v59), asfloat(v62))); // 5ba0
                v66 = asuint(mad(0.28937906f, asfloat(v60), asfloat(v66))); // 5ba8
                v67 = asuint(mad(0.28937906f, asfloat(v58), asfloat(v67))); // 5bb0
                v58 = asuint((-0.38268384f * asfloat(v47))); // 5bb8
                v68 = asuint(mad(-0.9238793f, asfloat(v56), (-asfloat(v64)))); // 5bc0
                v69 = v41; // 5bcc
                v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // 5bd0
                v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v66), asfloat(v67)), 0.0f).x); // 5bdc
                v61 = asuint((-0.38268384f * asfloat(v7))); // 5be8
                v65 = asuint(mad(0.9238793f, asfloat(v57), (-asfloat(v65)))); // 5bf0
                v70 = v40; // 5bfc
                v66 = asuint((0.3826839f * asfloat(v57))); // 5c00
                v69 = asuint(mad(0.421875f, asfloat(v68), asfloat(v69))); // 5c08
                v58 = asuint(mad(0.9238794f, asfloat(v56), asfloat(v58))); // 5c10
                v67 = v41; // 5c18
                v70 = asuint(mad(0.421875f, asfloat(v65), asfloat(v70))); // 5c1c
                v65 = asuint((-0.3826839f * asfloat(v56))); // 5c24
                v61 = asuint(mad(-0.9238794f, asfloat(v57), asfloat(v61))); // 5c2c
                v68 = v40; // 5c34
                v67 = asuint(mad(0.5700449f, asfloat(v58), asfloat(v67))); // 5c38
                v58 = asuint((-0.92387974f * asfloat(v7))); // 5c40
                v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v69), asfloat(v70)), 0.0f).x); // 5c48
                v65 = asuint(mad(0.9238793f, asfloat(v47), asfloat(v65))); // 5c54
                v47 = v41; // 5c5c
                v68 = asuint(mad(0.5700449f, asfloat(v61), asfloat(v68))); // 5c60
                v66 = asuint(mad(0.9238793f, asfloat(v7), asfloat(v66))); // 5c68
                v69 = v40; // 5c70
                v61 = asuint(mad(-0.38268295f, asfloat(v56), (-asfloat(v63)))); // 5c74
                v63 = v41; // 5c80
                v47 = asuint(mad(0.7323776f, asfloat(v65), asfloat(v47))); // 5c84
                v58 = asuint(mad(0.38268295f, asfloat(v57), asfloat(v58))); // 5c8c
                v69 = asuint(mad(0.7323776f, asfloat(v66), asfloat(v69))); // 5c94
                v65 = v40; // 5c9c
                v57 = asuint((-0.9238793f * asfloat(v57))); // 5ca0
                v66 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v67), asfloat(v68)), 0.0f).x); // 5ca8
                v64 = asuint(mad(0.9238793f, asfloat(v56), asfloat(v64))); // 5cb4
                v47 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v47), asfloat(v69)), 0.0f).x); // 5cbc
                v63 = asuint(mad(0.90773046f, asfloat(v61), asfloat(v63))); // 5cc8
                v65 = asuint(mad(0.90773046f, asfloat(v58), asfloat(v65))); // 5cd0
                v57 = asuint((0.3826839f * asfloat(v7) + asfloat(v57))); // 5cd8
                v7 = v41; // 5ce0
                v56 = v40; // 5ce4
                v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v65)), 0.0f).x); // 5ce8
                v7 = asuint(mad(1.0952f, asfloat(v64), asfloat(v7))); // 5cf4
                v56 = asuint(mad(1.0952f, asfloat(v57), asfloat(v56))); // 5cfc
                v57 = asuint((asfloat(v46) * 0.5f + 0.5f)); // 5d04
                v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v7), asfloat(v56)), 0.0f).x); // 5d0c
                v56 = asuint((asfloat(v43) + asfloat(v43))); // 5d18
                v56 = asuint((asfloat(v57) * asfloat(v56))); // 5d1c
                v56 = asuint((asfloat(v48) * asfloat(v56))); // 5d20
                v57 = asuint(mad(0.081189886f, (-asfloat(v56)), asfloat(v42))); // 5d24
                v61 = asuint(mad(0.17469282f, (-asfloat(v56)), asfloat(v42))); // 5d30
                v63 = asuint(mad(0.421875f, (-asfloat(v56)), asfloat(v42))); // 5d3c
                v65 = asuint(mad(0.5700449f, (-asfloat(v56)), asfloat(v42))); // 5d48
                v67 = asuint(mad(0.7323776f, (-asfloat(v56)), asfloat(v42))); // 5d54
                v68 = asuint(mad(0.90773046f, (-asfloat(v56)), asfloat(v42))); // 5d60
                m18 = (asfloat(v57) > asfloat(v51)); // 5d70
                v57 = asuint(mad(0.28937906f, (-asfloat(v56)), asfloat(v42))); // 5d78
                v56 = asuint(mad(1.0952f, (-asfloat(v56)), asfloat(v42))); // 5d84
                vcc = (asfloat(v61) > asfloat(v59)); // 5d94
                v61 = m18 ? 0x3f6b3724u : 0x0u; // 5d98
                m16 = (asfloat(v57) > asfloat(v60)); // 5da8
                v64 = vcc ? 0x3f534755u : 0x0u; // 5db0
                v57 = asuint((0.0f + asfloat(v61))); // 5dbc
                v51 = asuint(mad(asfloat(v51), asfloat(v61), 0.0f)); // 5dc0
                v57 = asuint((asfloat(v57) + asfloat(v64))); // 5dc8
                v51 = asuint(mad(asfloat(v59), asfloat(v64), asfloat(v51))); // 5dcc
                m10 = (asfloat(v63) > asfloat(v62)); // 5dd4
                v63 = m16 ? 0x3f35eb41u : 0x0u; // 5ddc
                v57 = asuint((asfloat(v57) + asfloat(v63))); // 5de8
                v51 = asuint(mad(asfloat(v60), asfloat(v63), asfloat(v51))); // 5dec
                m12 = (asfloat(v65) > asfloat(v66)); // 5df4
                v65 = m10 ? 0x3f140000u : 0x0u; // 5dfc
                m14 = (asfloat(v67) > asfloat(v47)); // 5e0c
                v67 = m12 ? 0x3edc2314u : 0x0u; // 5e14
                v57 = asuint((asfloat(v57) + asfloat(v65))); // 5e20
                v61 = m14 ? 0x3e8905ceu : 0x0u; // 5e24
                v51 = asuint(mad(asfloat(v62), asfloat(v65), asfloat(v51))); // 5e30
                m20 = (asfloat(v68) > asfloat(v58)); // 5e38
                v57 = asuint((asfloat(v57) + asfloat(v67))); // 5e40
                v51 = asuint(mad(asfloat(v66), asfloat(v67), asfloat(v51))); // 5e44
                v57 = asuint((asfloat(v57) + asfloat(v61))); // 5e48
                m22 = (asfloat(v56) > asfloat(v7)); // 5e50
                v56 = m20 ? 0x3dbcf7d0u : 0x0u; // 5e58
                v51 = asuint(mad(asfloat(v47), asfloat(v61), asfloat(v51))); // 5e64
                v59 = m22 ? 0xbdc2f830u : 0x0u; // 5e68
                v57 = asuint((asfloat(v57) + asfloat(v56))); // 5e74
                v51 = asuint(mad(asfloat(v58), asfloat(v56), asfloat(v51))); // 5e78
                v56 = asuint((0.0009765625f * asfloat(v53))); // 5e7c
                v57 = asuint((asfloat(v57) + asfloat(v59))); // 5e84
                v51 = asuint(mad(asfloat(v7), asfloat(v59), asfloat(v51))); // 5e88
                v56 = m8 ? 0x3a800000u : v56; // 5e8c
                v47 = asuint(max(0.00001f, asfloat(v57))); // 5e98
                m24 = (0.0f != asfloat(v57)); // 5ea0
                v47 = asuint((1.0f / asfloat(v47))); // 5ea8
                v7 = asuint(mad((-asfloat(v47)), asfloat(v51), asfloat(v42))); // 5eac
                v47 = asuint((1.0f / asfloat(v48))); // 5eb4
                v7 = asuint((asfloat(v52) * asfloat(v7))); // 5eb8
                v7 = m24 ? v7 : 0x0u; // 5ebc
                v7 = asuint(saturate((asfloat(v7) * asfloat(v47)))); // 5ec4
                v7 = asuint(max(0.03125f, asfloat(v7))); // 5ecc
                v47 = asuint((asfloat(v7) * asfloat(v7))); // 5ed4
                v7 = asuint(saturate((3.0f * asfloat(v7)))); // 5ed8
                v51 = asuint(min(0.0065917973f, asfloat(v47))); // 5ee4
                v57 = asuint(min(0.030517584f, asfloat(v47))); // 5eec
                v58 = asuint(min(0.08374024f, asfloat(v47))); // 5ef4
                v59 = asuint(min(0.17797852f, asfloat(v47))); // 5efc
                v7 = asuint((asfloat(v46) * asfloat(v7))); // 5f04
                v51 = asuint(saturate((-0.0009765625f + asfloat(v51)))); // 5f08
                v57 = asuint(saturate((-0.0065917973f + asfloat(v57)))); // 5f14
                v58 = asuint(saturate((-0.030517584f + asfloat(v58)))); // 5f20
                v59 = asuint(saturate((-0.08374024f + asfloat(v59)))); // 5f2c
                v51 = m18 ? 0x0u : v51; // 5f38
                v57 = vcc ? 0x0u : v57; // 5f40
                v58 = m16 ? 0x0u : v58; // 5f48
                v59 = m10 ? 0x0u : v59; // 5f50
                v51 = asuint((asfloat(v56) + asfloat(v51))); // 5f58
                v56 = asuint(min(0.32495117f, asfloat(v47))); // 5f5c
                v51 = asuint((asfloat(v51) + asfloat(v57))); // 5f64
                v57 = asuint(min(0.53637695f, asfloat(v47))); // 5f68
                v56 = asuint(saturate((-0.17797852f + asfloat(v56)))); // 5f70
                v51 = asuint((asfloat(v51) + asfloat(v58))); // 5f7c
                v58 = asuint(min(0.8239746f, asfloat(v47))); // 5f80
                v57 = asuint(saturate((-0.32495117f + asfloat(v57)))); // 5f88
                v56 = m12 ? 0x0u : v56; // 5f94
                v51 = asuint((asfloat(v51) + asfloat(v59))); // 5f9c
                v58 = asuint(saturate((-0.53637695f + asfloat(v58)))); // 5fa0
                v59 = asuint(min(1.1994629f, asfloat(v47))); // 5fac
                v57 = m14 ? 0x0u : v57; // 5fb4
                v47 = asuint((1.0f / asfloat(v47))); // 5fbc
                v51 = asuint((asfloat(v51) + asfloat(v56))); // 5fc0
                v58 = m20 ? 0x0u : v58; // 5fc4
                v56 = asuint(saturate((-0.8239746f + asfloat(v59)))); // 5fcc
                v51 = asuint((asfloat(v51) + asfloat(v57))); // 5fd8
                v56 = m22 ? 0x0u : v56; // 5fdc
                v51 = asuint((asfloat(v51) + asfloat(v58))); // 5fe4
                v51 = asuint((asfloat(v51) + asfloat(v56))); // 5fe8
                v47 = asuint((asfloat(v51) * asfloat(v47))); // 5fec
                v51 = asuint((asfloat(v53) * asfloat(v47))); // 5ff0
                v47 = m8 ? v51 : v47; // 5ff4
                v51 = 0x40400000u; // 5ffc
                v56 = asuint((asfloat(v47) * asfloat(v47))); // 6004
                v51 = asuint(mad(-2.0f, asfloat(v47), asfloat(v51))); // 6008
                v47 = asuint(mad(asfloat(v56), asfloat(v51), (-asfloat(v56)))); // 600c
                v56 = asuint(mad(asfloat(v7), asfloat(v47), asfloat(v56))); // 6014
            }
            v7 = 0x1u; // 601c
            v53 = v56; // 6020
        }
        v47 = v53; // 602c
    }
    // 6038: whether every lane of the console wave holds the same v53 (a NaN is unlike everything)
    if (g9f)
    {
        float x = asfloat(v53);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[3u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[4u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g9f) scc = wave_words[3u + own * WORDS] != wave_words[4u + own * WORDS];
    if (g9f)
    {
        if (scc)
        {
            v7 = 0x1u ^ v50; // 6048
            v47 = 0x0u; // 604c
            vcc = m40; // 6050
            v7 = asuint(tex_array(e_0_5e0).Load(int4(int3(v7, v49, v47), 0)).x); // 6058
            v7 = asuint((asfloat(s55) + asfloat(v7))); // 6068
            v7 = asuint(fract(asfloat(v7))); // 606c
            v7 = asuint((asfloat(v7) + asfloat(v7))); // 6070
            v7 = asuint((3.1415927f * asfloat(v7))); // 6074
            v47 = asuint((0.15915494f * asfloat(v7))); // 607c
            v47 = asuint(trunc(asfloat(v47))); // 6080
            v7 = asuint((asfloat(v7) * 0.15915494f + (-asfloat(v47)))); // 6084
            v49 = asuint(sin_turns(asfloat(v7))); // 608c
            v50 = asuint(cos_turns(asfloat(v7))); // 6090
            if (vcc)
            {
                v7 = 0xffffffffu; // 6098
                m10 = !m26; // 609c
                m24 = true; // 60a0
                if (m10)
                {
                    s20 = 0x92u; // 60b0
                    s21 = 0xc00000u; // 60b4
                    s22 = 0x14000000u; // 60bc
                    s23 = 0x0u; // 60c0
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v40)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); } // 60c8
                    v7 = asuint((asfloat(v42) - asfloat(v56))); // 60d8
                    v44 = asuint((0.5f * asfloat(v44) + asfloat(v57))); // 60dc
                    v7 = asuint((asfloat(v52) * asfloat(v7))); // 60e4
                    vcc = (asfloat(v42) > asfloat(v44)); // 60e8
                    m10 = !(2.0f < asfloat(v7)); // 60ec
                    m10 = (m10 || vcc); // 60f4
                    v7 = m10 ? 0xffffffffu : 0x0u; // 60f8
                }
                vcc = (0xffffffffu == v7); // 6104
                v54 = vcc ? 0x1u : 0x0u; // 6108
            }
            v56 = asuint((asfloat(s32) * asfloat(v50))); // 6118
            v57 = asuint((asfloat(v71) * asfloat(v49))); // 611c
            v7 = asuint((asfloat(s32) * asfloat(v49))); // 6120
            v58 = v41; // 6124
            v44 = asuint((asfloat(v71) * asfloat(v50))); // 6128
            v47 = asuint((asfloat(s32) * asfloat(v49) + asfloat(v41))); // 612c
            v51 = asuint((asfloat(v71) * asfloat(v50) + asfloat(v40))); // 6134
            v56 = asuint(mad((-asfloat(v56)), 0.5f, asfloat(v41))); // 613c
            v57 = asuint(mad(0.5f, asfloat(v57), asfloat(v40))); // 6144
            s20 = 0x3092u; // 614c
            s21 = 0xc00000u; // 6150
            s22 = 0x18500000u; // 6158
            s23 = 0x0u; // 6160
            v58 = asuint(mad(0.25f, asfloat(v7), asfloat(v58))); // 6164
            v7 = asuint(mad(0.25f, (-asfloat(v44)), asfloat(v40))); // 616c
            m26 = true; // 6178
            v44 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v47), asfloat(v51)), asfloat(v55))); // 6180
            v47 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v56), asfloat(v57)), asfloat(v55))); // 618c
            v7 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v58), asfloat(v7)), asfloat(v55))); // 6198
            v44 = asuint((asfloat(v44) + asfloat(v47))); // 61a8
            v7 = asuint((asfloat(v44) + asfloat(v7))); // 61b0
            v47 = asuint((0.33333334f * asfloat(v7))); // 61b4
            v7 = 0x0u; // 61bc
            if (0x0u == v54)
            {
                vcc = !(0.0001f > asfloat(v47)); // 61c8
                v44 = 0x0u; // 61d0
                m10 = !m8; // 61d4
                m10 = (m10 || vcc); // 61d8
                m28 = true; // 61dc
                if (m10)
                {
                    v7 = asuint((asfloat(v48) * asfloat(v49))); // 61e4
                    v44 = asuint((asfloat(v48) * asfloat(v50))); // 61e8
                    v49 = v41; // 61f4
                    v54 = v40; // 61f8
                    v50 = asuint((asfloat(s54) * asfloat(v7))); // 61fc
                    v51 = asuint((asfloat(s53) * asfloat(v44))); // 6200
                    v44 = asuint((asfloat(s54) * asfloat(v44))); // 6204
                    v7 = asuint((asfloat(s53) * asfloat(v7))); // 6208
                    s20 = 0x92u; // 620c
                    v55 = asuint((-0.9238795f * asfloat(v50))); // 6210
                    v56 = asuint((0.9238795f * asfloat(v51))); // 6218
                    v58 = asuint((-0.9238795f * asfloat(v44))); // 6220
                    v59 = asuint((0.92387974f * asfloat(v44))); // 6228
                    s21 = 0xc00000u; // 6230
                    v55 = asuint(mad(0.38268343f, asfloat(v44), asfloat(v55))); // 6238
                    v56 = asuint(mad(0.38268343f, asfloat(v7), asfloat(v56))); // 6240
                    s22 = 0x14000000u; // 6248
                    s23 = 0x0u; // 624c
                    v57 = v41; // 6250
                    v49 = asuint(mad(0.081189886f, asfloat(v55), asfloat(v49))); // 6254
                    v54 = asuint(mad(0.081189886f, asfloat(v56), asfloat(v54))); // 625c
                    v55 = asuint((-0.9238795f * asfloat(v7))); // 6264
                    v56 = v59; // 626c
                    v58 = asuint(mad(0.38268343f, asfloat(v50), asfloat(v58))); // 6270
                    v62 = v41; // 6278
                    v49 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v49), asfloat(v54)), 0.0f).x); // 6280
                    v54 = asuint((-0.38268298f * asfloat(v51))); // 628c
                    v56 = asuint(mad(0.38268298f, asfloat(v50), asfloat(v56))); // 6294
                    v57 = asuint(mad(0.17469282f, asfloat(v58), asfloat(v57))); // 629c
                    v55 = asuint(mad(-0.38268343f, asfloat(v51), asfloat(v55))); // 62a4
                    v58 = v40; // 62ac
                    v54 = asuint(mad(0.92387974f, asfloat(v7), asfloat(v54))); // 62b0
                    v63 = v40; // 62b8
                    v61 = asuint((0.3826839f * asfloat(v7))); // 62bc
                    v60 = asuint((0.3826839f * asfloat(v44))); // 62c4
                    v58 = asuint(mad(0.17469282f, asfloat(v55), asfloat(v58))); // 62cc
                    v62 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v62))); // 62d4
                    v63 = asuint(mad(0.28937906f, asfloat(v54), asfloat(v63))); // 62dc
                    v54 = asuint((-0.38268384f * asfloat(v44))); // 62e4
                    v64 = asuint(mad(-0.9238793f, asfloat(v50), (-asfloat(v60)))); // 62ec
                    v65 = v41; // 62f8
                    v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v58)), 0.0f).x); // 62fc
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v62), asfloat(v63)), 0.0f).x); // 6308
                    v57 = asuint((-0.38268384f * asfloat(v7))); // 6314
                    v61 = asuint(mad(0.9238793f, asfloat(v51), (-asfloat(v61)))); // 631c
                    v66 = v40; // 6328
                    v62 = asuint((0.3826839f * asfloat(v51))); // 632c
                    v65 = asuint(mad(0.421875f, asfloat(v64), asfloat(v65))); // 6334
                    v54 = asuint(mad(0.9238794f, asfloat(v50), asfloat(v54))); // 633c
                    v63 = v41; // 6344
                    v66 = asuint(mad(0.421875f, asfloat(v61), asfloat(v66))); // 6348
                    v61 = asuint((-0.3826839f * asfloat(v50))); // 6350
                    v57 = asuint(mad(-0.9238794f, asfloat(v51), asfloat(v57))); // 6358
                    v64 = v40; // 6360
                    v63 = asuint(mad(0.5700449f, asfloat(v54), asfloat(v63))); // 6364
                    v54 = asuint((-0.92387974f * asfloat(v7))); // 636c
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v65), asfloat(v66)), 0.0f).x); // 6374
                    v61 = asuint(mad(0.9238793f, asfloat(v44), asfloat(v61))); // 6380
                    v44 = v41; // 6388
                    v64 = asuint(mad(0.5700449f, asfloat(v57), asfloat(v64))); // 638c
                    v62 = asuint(mad(0.9238793f, asfloat(v7), asfloat(v62))); // 6394
                    v65 = v40; // 639c
                    v57 = asuint(mad(-0.38268295f, asfloat(v50), (-asfloat(v59)))); // 63a0
                    v59 = v41; // 63ac
                    v44 = asuint(mad(0.7323776f, asfloat(v61), asfloat(v44))); // 63b0
                    v54 = asuint(mad(0.38268295f, asfloat(v51), asfloat(v54))); // 63b8
                    v65 = asuint(mad(0.7323776f, asfloat(v62), asfloat(v65))); // 63c0
                    v61 = v40; // 63c8
                    v51 = asuint((-0.9238793f * asfloat(v51))); // 63cc
                    v62 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v64)), 0.0f).x); // 63d4
                    v60 = asuint(mad(0.9238793f, asfloat(v50), asfloat(v60))); // 63e0
                    v44 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v44), asfloat(v65)), 0.0f).x); // 63e8
                    v59 = asuint(mad(0.90773046f, asfloat(v57), asfloat(v59))); // 63f4
                    v61 = asuint(mad(0.90773046f, asfloat(v54), asfloat(v61))); // 63fc
                    v51 = asuint((0.3826839f * asfloat(v7) + asfloat(v51))); // 6404
                    v7 = v41; // 640c
                    v50 = v40; // 6410
                    v43 = asuint((asfloat(v43) + asfloat(v43))); // 6414
                    v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v59), asfloat(v61)), 0.0f).x); // 6418
                    v7 = asuint(mad(1.0952f, asfloat(v60), asfloat(v7))); // 6424
                    v50 = asuint(mad(1.0952f, asfloat(v51), asfloat(v50))); // 642c
                    v7 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v7), asfloat(v50)), 0.0f).x); // 6434
                    v50 = asuint((asfloat(v46) * 0.5f + 0.5f)); // 6440
                    v43 = asuint((asfloat(v50) * asfloat(v43))); // 6448
                    v43 = asuint((asfloat(v48) * asfloat(v43))); // 644c
                    v50 = asuint(mad(0.081189886f, (-asfloat(v43)), asfloat(v42))); // 6450
                    v51 = asuint(mad(0.17469282f, (-asfloat(v43)), asfloat(v42))); // 645c
                    v57 = asuint(mad(0.421875f, (-asfloat(v43)), asfloat(v42))); // 6468
                    v60 = asuint(mad(0.5700449f, (-asfloat(v43)), asfloat(v42))); // 6474
                    v61 = asuint(mad(0.7323776f, (-asfloat(v43)), asfloat(v42))); // 6480
                    v63 = asuint(mad(0.90773046f, (-asfloat(v43)), asfloat(v42))); // 648c
                    m18 = (asfloat(v50) > asfloat(v49)); // 649c
                    v50 = asuint(mad(0.28937906f, (-asfloat(v43)), asfloat(v42))); // 64a4
                    v43 = asuint(mad(1.0952f, (-asfloat(v43)), asfloat(v42))); // 64b0
                    vcc = (asfloat(v51) > asfloat(v55)); // 64c0
                    v51 = m18 ? 0x3f6b3724u : 0x0u; // 64c4
                    m16 = (asfloat(v50) > asfloat(v56)); // 64d4
                    v59 = vcc ? 0x3f534755u : 0x0u; // 64dc
                    v50 = asuint((0.0f + asfloat(v51))); // 64e8
                    v49 = asuint(mad(asfloat(v49), asfloat(v51), 0.0f)); // 64ec
                    v50 = asuint((asfloat(v50) + asfloat(v59))); // 64f4
                    v49 = asuint(mad(asfloat(v55), asfloat(v59), asfloat(v49))); // 64f8
                    m10 = (asfloat(v57) > asfloat(v58)); // 6500
                    v57 = m16 ? 0x3f35eb41u : 0x0u; // 6508
                    v50 = asuint((asfloat(v50) + asfloat(v57))); // 6514
                    v49 = asuint(mad(asfloat(v56), asfloat(v57), asfloat(v49))); // 6518
                    m12 = (asfloat(v60) > asfloat(v62)); // 6520
                    v60 = m10 ? 0x3f140000u : 0x0u; // 6528
                    m14 = (asfloat(v61) > asfloat(v44)); // 6538
                    v61 = m12 ? 0x3edc2314u : 0x0u; // 6540
                    v50 = asuint((asfloat(v50) + asfloat(v60))); // 654c
                    v51 = m14 ? 0x3e8905ceu : 0x0u; // 6550
                    v49 = asuint(mad(asfloat(v58), asfloat(v60), asfloat(v49))); // 655c
                    m20 = (asfloat(v63) > asfloat(v54)); // 6564
                    v50 = asuint((asfloat(v50) + asfloat(v61))); // 656c
                    v49 = asuint(mad(asfloat(v62), asfloat(v61), asfloat(v49))); // 6570
                    v50 = asuint((asfloat(v50) + asfloat(v51))); // 6574
                    m22 = (asfloat(v43) > asfloat(v7)); // 657c
                    v43 = m20 ? 0x3dbcf7d0u : 0x0u; // 6584
                    v49 = asuint(mad(asfloat(v44), asfloat(v51), asfloat(v49))); // 6590
                    v55 = m22 ? 0xbdc2f830u : 0x0u; // 6594
                    v50 = asuint((asfloat(v50) + asfloat(v43))); // 65a0
                    v49 = asuint(mad(asfloat(v54), asfloat(v43), asfloat(v49))); // 65a4
                    v50 = asuint((asfloat(v50) + asfloat(v55))); // 65a8
                    v49 = asuint(mad(asfloat(v7), asfloat(v55), asfloat(v49))); // 65ac
                    v44 = asuint(max(0.00001f, asfloat(v50))); // 65b0
                    m24 = (0.0f != asfloat(v50)); // 65b8
                    v43 = asuint((1.0f / asfloat(v44))); // 65c0
                    v7 = asuint(mad((-asfloat(v43)), asfloat(v49), asfloat(v42))); // 65c4
                    v43 = asuint((1.0f / asfloat(v48))); // 65cc
                    v48 = asuint((0.0009765625f * asfloat(v47))); // 65d0
                    v7 = asuint((asfloat(v52) * asfloat(v7))); // 65d8
                    v48 = m8 ? 0x3a800000u : v48; // 65dc
                    v7 = m24 ? v7 : 0x0u; // 65e8
                    v7 = asuint(saturate((asfloat(v7) * asfloat(v43)))); // 65f0
                    v7 = asuint(max(0.03125f, asfloat(v7))); // 65f8
                    v43 = asuint((asfloat(v7) * asfloat(v7))); // 6600
                    v7 = asuint(saturate((3.0f * asfloat(v7)))); // 6604
                    v44 = asuint(min(0.0065917973f, asfloat(v43))); // 6610
                    v49 = asuint(min(0.030517584f, asfloat(v43))); // 6618
                    v50 = asuint(min(0.08374024f, asfloat(v43))); // 6620
                    v51 = asuint(min(0.17797852f, asfloat(v43))); // 6628
                    v7 = asuint((asfloat(v46) * asfloat(v7))); // 6630
                    v44 = asuint(saturate((-0.0009765625f + asfloat(v44)))); // 6634
                    v49 = asuint(saturate((-0.0065917973f + asfloat(v49)))); // 6640
                    v50 = asuint(saturate((-0.030517584f + asfloat(v50)))); // 664c
                    v51 = asuint(saturate((-0.08374024f + asfloat(v51)))); // 6658
                    v44 = m18 ? 0x0u : v44; // 6664
                    v49 = vcc ? 0x0u : v49; // 666c
                    v50 = m16 ? 0x0u : v50; // 6674
                    v51 = m10 ? 0x0u : v51; // 667c
                    v44 = asuint((asfloat(v48) + asfloat(v44))); // 6684
                    v48 = asuint(min(0.32495117f, asfloat(v43))); // 6688
                    v44 = asuint((asfloat(v44) + asfloat(v49))); // 6690
                    v49 = asuint(min(0.53637695f, asfloat(v43))); // 6694
                    v48 = asuint(saturate((-0.17797852f + asfloat(v48)))); // 669c
                    v44 = asuint((asfloat(v44) + asfloat(v50))); // 66a8
                    v50 = asuint(min(0.8239746f, asfloat(v43))); // 66ac
                    v49 = asuint(saturate((-0.32495117f + asfloat(v49)))); // 66b4
                    v48 = m12 ? 0x0u : v48; // 66c0
                    v44 = asuint((asfloat(v44) + asfloat(v51))); // 66c8
                    v50 = asuint(saturate((-0.53637695f + asfloat(v50)))); // 66cc
                    v51 = asuint(min(1.1994629f, asfloat(v43))); // 66d8
                    v49 = m14 ? 0x0u : v49; // 66e0
                    v43 = asuint((1.0f / asfloat(v43))); // 66e8
                    v44 = asuint((asfloat(v44) + asfloat(v48))); // 66ec
                    v50 = m20 ? 0x0u : v50; // 66f0
                    v48 = asuint(saturate((-0.8239746f + asfloat(v51)))); // 66f8
                    v44 = asuint((asfloat(v44) + asfloat(v49))); // 6704
                    v48 = m22 ? 0x0u : v48; // 6708
                    v44 = asuint((asfloat(v44) + asfloat(v50))); // 6710
                    v44 = asuint((asfloat(v44) + asfloat(v48))); // 6714
                    v43 = asuint((asfloat(v44) * asfloat(v43))); // 6718
                    v44 = asuint((asfloat(v47) * asfloat(v43))); // 671c
                    v47 = 0x40400000u; // 6720
                    v43 = m8 ? v44 : v43; // 6728
                    v44 = asuint((asfloat(v43) * asfloat(v43))); // 6730
                    v47 = asuint(mad(-2.0f, asfloat(v43), asfloat(v47))); // 6734
                    v43 = asuint(mad(asfloat(v44), asfloat(v47), (-asfloat(v44)))); // 6738
                    v44 = asuint(mad(asfloat(v7), asfloat(v43), asfloat(v44))); // 6740
                }
                v7 = 0x1u; // 6748
                v47 = v44; // 674c
            }
        }
        v50 = 0x3f800000u; // 6754
        m20 = true; // 6758
        v49 = v50; // 675c
        v48 = v50; // 6760
        if (asfloat(v45) < asfloat(v42))
        {
            s16 = 0x92u; // 6774
            s17 = 0xc00000u; // 6778
            s18 = 0x14500000u; // 6780
            s19 = 0x0u; // 6788
            { float4 t = tex(e_0_3e0).SampleLevel(samp_1, float2(asfloat(v41), asfloat(v40)), 0.0f); v48 = asuint(t.x); v49 = asuint(t.y); v50 = asuint(t.z); } // 6790
        }
        v40 = 0x0u; // 67a0
        v42 = 0x3f800000u; // 67a4
        vcc = m68; // 67a8
        if (vcc)
        {
            v8 = asuint(min(min(asfloat(v8), asfloat(v15)), asfloat(v30))); // 67b0
            v15 = uint(int(asfloat(s67))); // 67b8
            v8 = asuint(min(1.0f, asfloat(v8))); // 67bc
            s8 = v15; // 67c0
            v15 = asuint(min(asfloat(v8), asfloat(v32))); // 67c4
            scc = s8 == 0x3u; // 67c8
            m8 = scc; // 67cc
            v8 = m8 ? v8 : v15; // 67d0
            s8 = 0x41855556u; // 67d8
            v8 = asuint(mad(asfloat(v8), asfloat(s8), -7.0f)); // 67e0
            v15 = asuint(saturate(asfloat(v8))); // 67ec
            v42 = asuint(saturate((asfloat(v8) + 1.0f))); // 67f4
            v40 = asuint((asfloat(v15) * asfloat(v15))); // 67fc
        }
        v15 = asuint(saturate((asfloat(v53) + asfloat(v40)))); // 6800
        v41 = asuint(saturate((asfloat(v40) + 1.0f))); // 6808
        v43 = asuint(saturate((asfloat(v47) + asfloat(v40)))); // 6810
        v8 = asuint(saturate((asfloat(v40) + asfloat(v48)))); // 681c
        v32 = asuint(saturate((asfloat(v40) + asfloat(v49)))); // 6824
        v30 = asuint(saturate((asfloat(v40) + asfloat(v50)))); // 682c
        v15 = asuint((asfloat(v15) * asfloat(v41))); // 6834
        v40 = asuint((asfloat(v41) * asfloat(v43))); // 6838
    }
    if (g3f)
    {
        cnd = m2; // 6858
        m2 = true; // 6858
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 686c
            v41 = asuint((asfloat(s9) * asfloat(v25))); // 6878
            v41 = asuint(mad(asfloat(s8), asfloat(v23), asfloat(v41))); // 687c
            v41 = asuint(mad(asfloat(s10), asfloat(v24), asfloat(v41))); // 6880
            v41 = asuint(saturate((5.0f * asfloat(v41)))); // 6884
            v43 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 6890
            v43 = asuint((asfloat(v41) * asfloat(v43))); // 6898
            v41 = asuint(saturate(mad((-asfloat(v41)), asfloat(v43), 1.0f))); // 689c
            v15 = asuint((asfloat(v15) * asfloat(v41))); // 68a4
            v40 = asuint((asfloat(v40) * asfloat(v41))); // 68a8
        }
        vcc = (0.0001f < asfloat(v15)); // 68b0
        m2 = (0.0001f < asfloat(v40)); // 68b8
        v41 = asuint((asfloat(v11) * asfloat(v15))); // 68c4
        v43 = asuint((asfloat(v11) * asfloat(v40))); // 68c8
        vcc = (vcc || m2); // 68cc
        v11 = vcc ? v41 : v15; // 68d0
        v15 = vcc ? v43 : v40; // 68d4
        vcc = (0.0001f < asfloat(v11)); // 68d8
        m2 = (0.0001f < asfloat(v15)); // 68e0
        m2 = (vcc || m2); // 68ec
        m28 = true; // 68f0
        g10t = m2;
    }
    if (g10t)
    {
        v40 = asuint((1.0f - asfloat(v42))); // 68f8
        vcc = !m56; // 68fc
        if (vcc)
        {
            v41 = m64 ? 0x0u : v40; // 6904
            scc = s51 == 0x0u; // 690c
            if (!scc)
            {
                v36 = utex(e_0_6e0).Load(int3(int2(v36, v5), 0)).x; // 6cb8
                v36 = asuint(float(v36 & 0xffu)); // 6cc8
                v36 = asuint((0.003921569f * asfloat(v36))); // 6ccc
                v41 = asuint(saturate(mad(asfloat(v36), asfloat(v36), asfloat(v41)))); // 6cd4
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // 6920
                v42 = s3 + v5; // 692c
                v43 = s2 + v36; // 6930
                m2 = true; // 6934
                v42 = asuint(float(v42)); // 6938
                v43 = asuint(float(v43)); // 693c
                v42 = asuint((0.33333334f * asfloat(v42))); // 6940
                v43 = asuint((0.33333334f * asfloat(v43))); // 6948
                v44 = asuint(fract(asfloat(v42))); // 6950
                vcc = (asfloat(v42) >= (-asfloat(v42))); // 6954
                v42 = vcc ? v44 : asuint((-asfloat(v44))); // 695c
                v44 = asuint(fract(asfloat(v43))); // 6964
                vcc = (asfloat(v43) >= (-asfloat(v43))); // 6968
                v42 = asuint((3.0f * asfloat(v42))); // 6970
                v43 = vcc ? v44 : asuint((-asfloat(v44))); // 6978
                v42 = asuint((3.0f * asfloat(v42))); // 6980
                v42 = asuint(mad(3.0f, asfloat(v43), asfloat(v42))); // 6988
                v42 = uint(int(asfloat(v42))); // 6990
                v42 = s88 + v42; // 6994
                v43 = mul_hi(0x38e38e39u, v42); // 6998
                v43 = v43 >> (0x1u & 31u); // 69a4
                v43 = (v43 << (0x3u & 31u)) + v43; // 69a8
                v43 = v42 - v43; // 69b0
                v42 = 0x3f666666u; // 69b4
                if (0x0u != v43)
                {
                    v42 = (v43 << (0x2u & 31u)) + 0x1cu; // 69c0
                    v42 = 0x1cu & v42; // 69c8
                    v42 = (0x18476352u >> (v42 & 31u)) & 0xfu; // 69cc
                    v42 = asuint(float(v42 & 0xffu)); // 69d8
                    v42 = asuint((0.1f * asfloat(v42))); // 69dc
                }
                v42 = asuint((3.1415927f * asfloat(v42))); // 69e8
                v44 = asuint(float(v5)); // 69f0
                v51 = v5 >> (0x1u & 31u); // 6a04
                v43 = asuint((0.15915494f * asfloat(v42))); // 6a08
                v46 = v44; // 6a0c
                v48 = v44; // 6a10
                v43 = asuint(trunc(asfloat(v43))); // 6a14
                v42 = asuint((asfloat(v42) * 0.15915494f + (-asfloat(v43)))); // 6a18
                v43 = asuint(float(v36)); // 6a20
                v36 = v36 >> (0x1u & 31u); // 6a24
                v45 = asuint(cos_turns(asfloat(v42))); // 6a28
                v47 = v43; // 6a2c
                v42 = asuint(sin_turns(asfloat(v42))); // 6a30
                v46 = asuint((1.05f * asfloat(v45) + asfloat(v46))); // 6a34
                v49 = asuint(mad(1.05f, (-asfloat(v45)), asfloat(v43))); // 6a3c
                v43 = asuint((1.05f * asfloat(v45) + asfloat(v43))); // 6a48
                v47 = asuint((1.05f * asfloat(v42) + asfloat(v47))); // 6a50
                v48 = asuint((1.05f * asfloat(v42) + asfloat(v48))); // 6a58
                v46 = uint(asfloat(v46)); // 6a60
                v42 = asuint(mad(1.05f, (-asfloat(v42)), asfloat(v44))); // 6a64
                v44 = uint(asfloat(v49)); // 6a70
                v47 = uint(asfloat(v47)); // 6a74
                v45 = uint(asfloat(v48)); // 6a78
                v46 = v46 >> (0x1u & 31u); // 6a7c
                v43 = uint(asfloat(v43)); // 6a80
                v42 = uint(asfloat(v42)); // 6a84
                v47 = v47 >> (0x1u & 31u); // 6a88
                v45 = v45 >> (0x1u & 31u); // 6a8c
                v44 = v44 >> (0x1u & 31u); // 6a90
                v43 = v43 >> (0x1u & 31u); // 6a94
                v42 = v42 >> (0x1u & 31u); // 6a98
                v48 = asuint(tex(e_0_6a0).Load(int3(int2(v47, v46), 0)).x); // 6aa0
                v49 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v45), 0)).x); // 6aac
                v50 = asuint(tex(e_0_6a0).Load(int3(int2(v43, v42), 0)).x); // 6ab8
                v46 = utex(e_0_6e0).Load(int3(int2(v47, v46), 0)).x; // 6ac4
                v47 = asuint(tex(e_0_6a0).Load(int3(int2(v44, v42), 0)).x); // 6ad0
                v45 = utex(e_0_6e0).Load(int3(int2(v44, v45), 0)).x; // 6adc
                v43 = utex(e_0_6e0).Load(int3(int2(v43, v42), 0)).x; // 6ae8
                v42 = utex(e_0_6e0).Load(int3(int2(v44, v42), 0)).x; // 6af4
                v36 = utex(e_0_6e0).Load(int3(int2(v36, v51), 0)).x; // 6b00
                v44 = asuint((1.0f / abs(asfloat(v48)))); // 6b10
                v48 = asuint((1.0f / abs(asfloat(v49)))); // 6b1c
                v51 = (v45 >> 13u) & 0x1u; // 6b28
                v45 = asuint(float(v45 & 0xffu)); // 6b30
                v53 = (v43 >> 13u) & 0x1u; // 6b38
                v44 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 6b40
                v49 = asuint((1.0f / abs(asfloat(v50)))); // 6b48
                v51 = asuint(float(v51 & 0xffu)); // 6b50
                v43 = asuint(float(v43 & 0xffu)); // 6b54
                v45 = asuint((0.003921569f * asfloat(v45))); // 6b58
                m2 = (0.075f > abs(asfloat(v44))); // 6b60
                v44 = asuint((1.0f / abs(asfloat(v47)))); // 6b6c
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v48), 1.0f)); // 6b74
                v47 = asuint(float(v46 & 0xffu)); // 6b7c
                v46 = (v46 >> 13u) & 0x1u; // 6b80
                v50 = m2 ? 0x3f800000u : 0x0u; // 6b88
                m2 = (0.075f > abs(asfloat(v48))); // 6b90
                v48 = asuint(mad((-abs(asfloat(v39))), asfloat(v49), 1.0f)); // 6b9c
                v47 = asuint((0.003921569f * asfloat(v47))); // 6ba4
                v52 = asuint((0.0f + asfloat(v50))); // 6bac
                v39 = asuint(mad((-abs(asfloat(v39))), asfloat(v44), 1.0f)); // 6bb0
                v49 = m2 ? 0x3f800000u : 0x0u; // 6bb8
                m2 = (0.075f > abs(asfloat(v48))); // 6bc0
                v46 = asuint(float(v46 & 0xffu)); // 6bcc
                v47 = asuint((asfloat(v47) * asfloat(v47))); // 6bd0
                v48 = asuint((asfloat(v52) + asfloat(v49))); // 6bd4
                v44 = m2 ? 0x3f800000u : 0x0u; // 6bd8
                m2 = (0.075f > abs(asfloat(v39))); // 6be0
                v52 = (v42 >> 13u) & 0x1u; // 6bf0
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 6bf8
                v51 = asuint(float(v53 & 0xffu)); // 6bfc
                v39 = asuint(float(v42 & 0xffu)); // 6c00
                v42 = asuint((0.003921569f * asfloat(v43))); // 6c04
                v43 = asuint((asfloat(v45) * asfloat(v45))); // 6c0c
                v45 = asuint(mad(asfloat(v50), asfloat(v47), 0.0f)); // 6c10
                v47 = m2 ? 0x3f800000u : 0x0u; // 6c18
                v48 = asuint((asfloat(v48) + asfloat(v44))); // 6c20
                v50 = v36 >> (0xdu & 31u); // 6c28
                v52 = asuint(float(v52 & 0xffu)); // 6c2c
                v46 = asuint((asfloat(v46) + asfloat(v51))); // 6c30
                v36 = asuint(float(v36 & 0xffu)); // 6c34
                v39 = asuint((0.003921569f * asfloat(v39))); // 6c38
                v45 = asuint(mad(asfloat(v49), asfloat(v43), asfloat(v45))); // 6c40
                v42 = asuint((asfloat(v42) * asfloat(v42))); // 6c44
                v43 = asuint((asfloat(v48) + asfloat(v47))); // 6c48
                v48 = 0x1u & v50; // 6c4c
                v46 = asuint((asfloat(v46) + asfloat(v52))); // 6c50
                v36 = asuint((0.003921569f * asfloat(v36))); // 6c54
                v45 = asuint(mad(asfloat(v44), asfloat(v42), asfloat(v45))); // 6c5c
                v39 = asuint((asfloat(v39) * asfloat(v39))); // 6c60
                v42 = asuint((1.0f / asfloat(v43))); // 6c64
                vcc = (0x1u == v48); // 6c68
                m2 = (0.0f < asfloat(v46)); // 6c6c
                v36 = asuint((asfloat(v36) * asfloat(v36))); // 6c74
                v45 = asuint(mad(asfloat(v47), asfloat(v39), asfloat(v45))); // 6c78
                vcc = (vcc || m2); // 6c7c
                m2 = (0.0f == asfloat(v43)); // 6c80
                v36 = vcc ? 0x0u : v36; // 6c88
                v39 = asuint((asfloat(v42) * asfloat(v45))); // 6c90
                v36 = m2 ? v36 : v39; // 6c94
                v39 = asuint(saturate((asfloat(v41) + asfloat(v36)))); // 6c9c
                v41 = vcc ? v36 : v39; // 6ca4
            }
            v11 = asuint((asfloat(v11) * asfloat(v41))); // 6ce0
            v15 = asuint((asfloat(v15) * asfloat(v41))); // 6ce4
        }
        vcc = (0.0001f < asfloat(v11)); // 6ce8
        m2 = (0.0001f < asfloat(v15)); // 6cf0
        m2 = (vcc || m2); // 6cfc
        m30 = true; // 6d00
        g11t = m2;
    }
    if (g11t)
    {
        v36 = v31 >> (0x3u & 31u); // 6d18
        v39 = asuint(saturate((asfloat(v40) + asfloat(v40)))); // 6d1c
        v41 = 0x3u & v31; // 6d24
        v42 = asuint((asfloat(v9) * asfloat(v23))); // 6d28
        v36 = 0x1u & v36; // 6d2c
        v40 = asuint((1.0f - asfloat(v39))); // 6d30
        vcc = (0x1u == v41); // 6d34
        v39 = asuint((asfloat(v9) * asfloat(v24))); // 6d38
        m2 = (0.0f == asfloat(v40)); // 6d3c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6d48
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // 6d50
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 6d58
        m8 = (0x1u == v36); // 6d64
        v36 = asuint((asfloat(v9) * asfloat(v25))); // 6d6c
        m10 = (vcc || m8); // 6d70
        vcc = (m10 && m2); // 6d74
        v28 = asuint(mad(asfloat(s19), asfloat(v42), asfloat(v28))); // 6d7c
        v29 = asuint(mad(asfloat(s19), asfloat(v36), asfloat(v29))); // 6d80
        v27 = asuint(mad(asfloat(s19), asfloat(v39), asfloat(v27))); // 6d84
        scc = s20 != 0x0u; // 6d88
        m32 = scc; // 6d8c
        m10 = true; // 6d90
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // 6da4
            v36 = s15; // 6db0
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // 6dc8
            v36 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(s17))); // 6dd4
        }
        v41 = s16; // 6de0
        v42 = s18; // 6de4
        m10 = true; // 6de8
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // 6dfc
            v42 = s15; // 6e08
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // 6e20
            v42 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v42))); // 6e2c
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6e40
        m10 = true; // 6e48
        if (vcc)
        {
            v39 = s18; // 6e54
        }
        else
        {
            v39 = asuint(mad(asfloat(v40), asfloat(s17), asfloat(s16))); // 6e64
        }
        m10 = true; // 6e70
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // 6e88
            v43 = s15; // 6e94
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // 6eb0
            v43 = asuint(mad(asfloat(s15), asfloat(v40), asfloat(v41))); // 6ebc
        }
        m10 = !m2; // 6ec8
        cnd = m10; // 6ecc
        m10 = true; // 6ecc
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 6ee0
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // 6ee8
            v41 = asuint((asfloat(s17) - asfloat(s16))); // 6ef4
            v44 = asuint((asfloat(v9) - asfloat(s16))); // 6efc
            v45 = asuint((asfloat(s18) - asfloat(v39))); // 6f00
            v46 = asuint((asfloat(s19) - asfloat(v43))); // 6f04
            v47 = asuint((asfloat(s15) - asfloat(v42))); // 6f08
            v41 = asuint((1.0f / asfloat(v41))); // 6f0c
            v41 = asuint(saturate((asfloat(v44) * asfloat(v41)))); // 6f10
            v44 = asuint(mad(-2.0f, asfloat(v41), 3.0f)); // 6f18
            v44 = asuint((asfloat(v41) * asfloat(v44))); // 6f20
            v41 = asuint((asfloat(v41) * asfloat(v44))); // 6f24
            v42 = asuint(mad(asfloat(v41), asfloat(v47), asfloat(v42))); // 6f28
            v43 = asuint(mad(asfloat(v41), asfloat(v46), asfloat(v43))); // 6f2c
            v39 = asuint(mad(asfloat(v45), asfloat(v41), asfloat(v39))); // 6f30
        }
        v41 = 0x3f666666u; // 6f38
        m8 = !m8; // 6f40
        m16 = true; // 6f48
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // 6f5c
            v41 = s8; // 6f68
        }
        v31 = v31 >> (0x6u & 31u); // 6f70
        v31 = 0x1u & v31; // 6f74
        m8 = (0x1u == v31); // 6f78
        m8 = (m8 || vcc); // 6f80
        m16 = true; // 6f84
        if (m8)
        {
            v26 = asuint((asfloat(v33) * asfloat(v25))); // 6f8c
            v31 = 0x3ba3d70au; // 6f90
            v26 = asuint((asfloat(v35) * asfloat(v23) + asfloat(v26))); // 6f98
            v31 = asuint((0.005f * asfloat(v38) + asfloat(v31))); // 6f9c
            v26 = asuint((asfloat(v34) * asfloat(v24) + asfloat(v26))); // 6fa4
            v26 = asuint((asfloat(v26) * asfloat(v26))); // 6fa8
            v26 = asuint(saturate(mad((-asfloat(v26)), asfloat(v26), 1.0f))); // 6fac
            v26 = asuint((asfloat(v31) * asfloat(v26))); // 6fb4
            v28 = asuint(mad(asfloat(v35), asfloat(v26), asfloat(v28))); // 6fb8
            v29 = asuint(mad(asfloat(v33), asfloat(v26), asfloat(v29))); // 6fbc
            v27 = asuint(mad(asfloat(v34), asfloat(v26), asfloat(v27))); // 6fc0
        }
        else
        {
            v26 = 0xc20u & v26; // 6fcc
            m10 = (0x5u != v37); // 6fd4
            m8 = (0x0u == v26); // 6fdc
            m0 = (m0 && m8); // 6fe4
            m0 = (m0 && m10); // 6fe8
            cnd = m0; // 6fec
            m0 = true; // 6fec
            if (cnd)
            {
                v26 = asuint((asfloat(v33) * asfloat(v25))); // 6ff0
                v31 = 0x3ba3d70au; // 6ff4
                v26 = asuint((asfloat(v35) * asfloat(v23) + asfloat(v26))); // 6ffc
                v31 = asuint((0.005f * asfloat(v38) + asfloat(v31))); // 7000
                v26 = asuint((asfloat(v34) * asfloat(v24) + asfloat(v26))); // 7008
                v26 = asuint((asfloat(v26) * asfloat(v26))); // 700c
                v26 = asuint(saturate(mad((-asfloat(v26)), asfloat(v26), 1.0f))); // 7010
                v26 = asuint((asfloat(v31) * asfloat(v26))); // 7018
                v28 = asuint(mad(asfloat(v35), asfloat(v26), asfloat(v28))); // 701c
                v29 = asuint(mad(asfloat(v33), asfloat(v26), asfloat(v29))); // 7020
                v27 = asuint(mad(asfloat(v34), asfloat(v26), asfloat(v27))); // 7024
            }
        }
        v26 = 0x3ecccccdu; // 7034
        v26 = vcc ? v26 : 0x40200000u; // 703c
        v26 = asuint(max(asfloat(v9), asfloat(v26))); // 7044
        v31 = asuint((asfloat(v43) * asfloat(v26))); // 7048
        v26 = asuint(sqrt(asfloat(v42))); // 704c
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // 7054
        cnd = m2; // 705c
        m2 = true; // 705c
        if (cnd)
        {
            v33 = 0x3e4ccccdu; // 7064
            v33 = vcc ? v33 : 0x41000000u; // 706c
            v34 = asuint(min(asfloat(v33), asfloat(v31))); // 7074
            v33 = s8; // 707c
        }
        else
        {
            v33 = asuint(mad(0.65f, asfloat(v40), 1.0f)); // 7088
            s0 = s8 & 0xffffffefu; // 7098
            scc = s0 != 0u; // 7098
            v34 = s0; // 70a0
            m0 = (asfloat(v40) > asfloat(v38)); // 70a4
            v31 = asuint(mad(asfloat(v33), asfloat(v31), -8.0f)); // 70ac
            v33 = m0 ? v34 : s8; // 70b4
            v34 = asuint(mad(asfloat(v40), asfloat(v31), 8.0f)); // 70bc
        }
        v35 = asuint((asfloat(s13) * asfloat(v25))); // 70c8
        v25 = asuint((asfloat(s12) * asfloat(v34))); // 70cc
        v31 = asuint((asfloat(s13) * asfloat(v34))); // 70d0
        v34 = asuint((asfloat(s14) * asfloat(v34))); // 70d4
        m8 = !vcc; // 70dc
        v35 = asuint(mad(asfloat(s12), asfloat(v23), asfloat(v35))); // 70e0
        v23 = 0xfffffffdu + v37; // 70e4
        v35 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v35))); // 70e8
        m0 = (0x1u < v23); // 70ec
        v24 = 0x3c4ccccdu; // 70f4
        m2 = (asfloat(0x80000000u) > asfloat(v35)); // 70fc
        m0 = (m0 && m8); // 7108
        v23 = m2 ? 0x3f800000u : 0x0u; // 710c
        m8 = true; // 7114
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // 7128
            v24 = s0; // 7134
        }
        v35 = 0x3f933333u; // 7154
        v40 = asuint((asfloat(v28) - asfloat(v25))); // 715c
        v37 = 0x40c00000u; // 7160
        v31 = asuint((asfloat(v29) - asfloat(v31))); // 7168
        v34 = asuint((asfloat(v27) - asfloat(v34))); // 716c
        v25 = vcc ? v35 : 0x3fa00000u; // 7170
        v45 = m32 ? 0x40000000u : 0x3f800000u; // 7178
        v35 = vcc ? v37 : 0x42000000u; // 7180
        v44 = v33 >> (0x2u & 31u); // 7188
        v46 = v33 >> (0x9u & 31u); // 718c
        v46 = 0x1u & v46; // 7190
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7198
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7198
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7198
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7198
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s34 = t.x; s35 = t.y; } // 71a0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // 71a8
        v37 = asuint((asfloat(s9) * asfloat(v40))); // 71b4
        v42 = asuint((asfloat(s11) * asfloat(v40))); // 71b8
        v43 = asuint((asfloat(s8) * asfloat(v40))); // 71bc
        v50 = asuint((asfloat(s35) * asfloat(v28))); // 71c0
        v28 = asuint((asfloat(s34) * asfloat(v28))); // 71c4
        v37 = asuint(mad(asfloat(s13), asfloat(v31), asfloat(v37))); // 71c8
        v42 = asuint(mad(asfloat(s15), asfloat(v31), asfloat(v42))); // 71cc
        v43 = asuint(mad(asfloat(s12), asfloat(v31), asfloat(v43))); // 71d0
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s8 = t.x; s9 = t.y; } // 71d4
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s12 = t.x; s13 = t.y; } // 71dc
        v37 = asuint(mad(asfloat(s17), asfloat(v34), asfloat(v37))); // 71e4
        v42 = asuint(mad(asfloat(s19), asfloat(v34), asfloat(v42))); // 71e8
        v43 = asuint(mad(asfloat(s16), asfloat(v34), asfloat(v43))); // 71ec
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s0 = t.x; s1 = t.y; } // 71f0
        v50 = asuint(mad(asfloat(s33), asfloat(v29), asfloat(v50))); // 71f8
        v37 = asuint((asfloat(s21) + asfloat(v37))); // 71fc
        v42 = asuint((asfloat(s23) + asfloat(v42))); // 7200
        v28 = asuint(mad(asfloat(s32), asfloat(v29), asfloat(v28))); // 7204
        v47 = asuint((-0.5f * asfloat(v37))); // 7208
        v48 = asuint((1.0f / asfloat(v42))); // 720c
        v49 = asuint((0.5f * asfloat(v42))); // 7210
        v47 = asuint((0.5f * asfloat(v42) + asfloat(v47))); // 7214
        v37 = asuint((1.0f / asfloat(v35))); // 7218
        v35 = asuint((asfloat(s20) + asfloat(v43))); // 721c
        v50 = asuint(mad(asfloat(s9), asfloat(v27), asfloat(v50))); // 7224
        v28 = asuint(mad(asfloat(s8), asfloat(v27), asfloat(v28))); // 7228
        v49 = asuint(mad(0.5f, asfloat(v35), asfloat(v49))); // 722c
        v35 = asuint(mad(asfloat(v47), asfloat(v48), (-asfloat(v4)))); // 7230
        v29 = asuint((asfloat(s1) + asfloat(v50))); // 7238
        v28 = asuint((asfloat(s0) + asfloat(v28))); // 723c
        m0 = true; // 7240
        v43 = asuint(mad(asfloat(v49), asfloat(v48), (-asfloat(v10)))); // 7244
        v42 = asuint((asfloat(v35) * asfloat(v37))); // 724c
        v35 = asuint((asfloat(s10) * asfloat(v40))); // 7250
        v27 = asuint((1.0f / asfloat(v29))); // 7254
        v29 = 0x1u & v44; // 7258
        v43 = asuint((asfloat(v43) * asfloat(v37))); // 725c
        v40 = asuint((asfloat(s13) * asfloat(v42))); // 7260
        v35 = asuint(mad(asfloat(s14), asfloat(v31), asfloat(v35))); // 7264
        vcc = (0x1u == v29); // 7268
        v31 = asuint((asfloat(s12) * asfloat(v43))); // 726c
        v40 = asuint((asfloat(v40) * asfloat(v40))); // 7270
        v35 = asuint(mad(asfloat(s18), asfloat(v34), asfloat(v35))); // 7274
        v34 = asuint((asfloat(v49) * asfloat(v48))); // 7278
        v49 = asuint((asfloat(v45) * asfloat(v42))); // 727c
        v40 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v40))); // 7280
        v44 = asuint((asfloat(s22) + asfloat(v35))); // 7284
        v35 = asuint((asfloat(v47) * asfloat(v48))); // 7288
        v31 = asuint(sqrt(asfloat(v40))); // 728c
        v40 = asuint((asfloat(v28) * asfloat(v27))); // 7290
        v28 = vcc ? v39 : v36; // 7294
        v27 = 0x3f800000u; // 7298
        v29 = asuint(mad(asfloat(v44), asfloat(v48), (-asfloat(v40)))); // 729c
        v44 = asuint((asfloat(v44) * asfloat(v48))); // 72a4
        v31 = asuint((1.0f / asfloat(v31))); // 72a8
        v39 = asuint((asfloat(v29) * asfloat(v37))); // 72ac
        v29 = vcc ? v41 : v26; // 72b0
        v41 = asuint((asfloat(v45) * asfloat(v43))); // 72b4
        v45 = asuint((asfloat(v45) * asfloat(v39))); // 72b8
        v10 = asuint(mad(asfloat(v41), asfloat(v31), asfloat(v10))); // 72bc
        v41 = asuint(mad(asfloat(v49), asfloat(v31), asfloat(v4))); // 72c0
        v40 = asuint(mad(asfloat(v45), asfloat(v31), asfloat(v40))); // 72c8
        v31 = 0xffffffffu; // 72cc
        if (0x1u == v46)
        {
            v27 = asuint((asfloat(v44) - asfloat(v40))); // 72d4
            v31 = asuint((asfloat(v40) - asfloat(v27))); // 72d8
            v27 = asuint(max(abs(asfloat(v27)), asfloat(v31))); // 72dc
            v31 = 0x0u; // 72e4
        }
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v10))); // 72f4
        v46 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v41))); // 72fc
        v47 = 0x20u & v33; // 7304
        v45 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v40))); // 7308
        m24 = true; // 7310
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // 7318
        s1 = 0xc00000u; // 7320
        s2 = 0x14000000u; // 7328
        s3 = 0x0u; // 732c
        s32 = s0 << 0x5u; // 7334
        s0 = 0x1b6u; // 7338
        h8 = s32; // 733c
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v44), asfloat(v46)), 0.0f).x); // 7348
        vcc = (0.0f > asfloat(v44)); // 7358
        v46 = 0x7fffffffu & v44; // 735c
        v44 = vcc ? v26 : v29; // 7364
        g12t = (0x0u == v47);
        g12f = !((0x0u == v47));
    }
    if (g12t)
    {
        m26 = true; // 7370
        if (0xffffffffu == v31)
        {
            v34 = asuint((1.0f - asfloat(v46))); // 7384
            v35 = vcc ? v28 : v36; // 7388
            v47 = asuint((1.0f - asfloat(v45))); // 738c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7394
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7394
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7394
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7394
            m2 = true; // 739c
            v34 = asuint((asfloat(s23) + asfloat(v34))); // 73a4
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 73a8
            v35 = asuint((asfloat(v35) * asfloat(v34))); // 73ac
            v34 = 0x3f800000u; // 73b0
            if (asfloat(v47) < asfloat(v35))
            {
                m0 = (asfloat(v46) < asfloat(v45)); // 73b8
                v34 = m0 ? 0x0u : 0xbf800000u; // 73c0
                v34 = asuint(mad(asfloat(v44), asfloat(v34), 1.0f)); // 73c8
            }
            else
            {
                m0 = false; // 73b8
            }
            m0 = false; // 73e8
        }
        else
        {
            v34 = asuint((asfloat(v45) - asfloat(v46))); // 73d8
            v35 = asuint((asfloat(v37) * asfloat(v27))); // 73dc
            v44 = asuint((1.0f - asfloat(v44))); // 73e0
            v34 = asuint(mad(asfloat(v37), asfloat(v27), asfloat(v34))); // 73e4
            m0 = (abs(asfloat(v34)) < asfloat(v35)); // 73e8
            v34 = m0 ? v44 : 0x3f800000u; // 73f0
        }
        h8 = s32; // 73fc
        v35 = asuint((asfloat(v43) + asfloat(v10))); // 7404
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 7408
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 740c
        v44 = asuint((asfloat(v25) * asfloat(v42))); // 7410
        s0 = 0x1b6u; // 7414
        s1 = 0xc00000u; // 7418
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v35))); // 7420
        s2 = 0x14000000u; // 7428
        v42 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 742c
        s3 = 0x0u; // 7434
        v40 = asuint((asfloat(v39) + asfloat(v40))); // 7438
        v45 = asuint((asfloat(v25) * asfloat(v39))); // 743c
        v39 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 7440
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 744c
        v10 = asuint((asfloat(v25) * asfloat(v37))); // 7458
        m2 = true; // 745c
        m0 = (0.0f > asfloat(v42)); // 7464
        v42 = 0x7fffffffu & v42; // 746c
        v37 = m0 ? v26 : v29; // 7474
        if (0xffffffffu == v31)
        {
            v46 = asuint((1.0f - asfloat(v42))); // 748c
            v47 = m0 ? v28 : v36; // 7490
            v48 = asuint((1.0f - asfloat(v39))); // 7498
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 74a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 74a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 74a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 74a0
            m8 = true; // 74ac
            v46 = asuint((asfloat(s23) + asfloat(v46))); // 74b0
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 74b4
            v47 = asuint((asfloat(v47) * asfloat(v46))); // 74b8
            v46 = 0x3f800000u; // 74bc
            if (asfloat(v48) < asfloat(v47))
            {
                m0 = (asfloat(v42) < asfloat(v39)); // 74c4
                v39 = m0 ? 0x0u : 0xbf800000u; // 74cc
                v46 = asuint(mad(asfloat(v37), asfloat(v39), 1.0f)); // 74d4
            }
            else
            {
                m0 = false; // 74c4
            }
            m0 = false; // 74f4
        }
        else
        {
            v39 = asuint((asfloat(v39) - asfloat(v42))); // 74e4
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 74e8
            v37 = asuint((1.0f - asfloat(v37))); // 74ec
            v39 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v39))); // 74f0
            m0 = (abs(asfloat(v39)) < asfloat(v42)); // 74f4
            v46 = m0 ? v37 : 0x3f800000u; // 74fc
        }
        h8 = s32; // 7508
        v39 = asuint((asfloat(v44) + asfloat(v41))); // 7510
        v44 = asuint((asfloat(v25) * asfloat(v44))); // 7514
        v37 = asuint((asfloat(v43) + asfloat(v35))); // 7518
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 751c
        s0 = 0x1b6u; // 7520
        s1 = 0xc00000u; // 7524
        v41 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v39))); // 752c
        s2 = 0x14000000u; // 7534
        v35 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 7538
        s3 = 0x0u; // 7540
        v40 = asuint((asfloat(v45) + asfloat(v40))); // 7544
        v45 = asuint((asfloat(v25) * asfloat(v45))); // 7548
        v41 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v41)), 0.0f).x); // 7550
        v35 = asuint((asfloat(v34) * asfloat(v46))); // 755c
        v46 = asuint((asfloat(v25) * asfloat(v10))); // 7560
        v34 = asuint(mad(asfloat(v38), asfloat(v45), asfloat(v40))); // 7564
        m2 = true; // 756c
        m0 = (0.0f > asfloat(v41)); // 7574
        v41 = 0x7fffffffu & v41; // 757c
        v10 = m0 ? v26 : v29; // 7584
        if (0xffffffffu == v31)
        {
            v43 = asuint((1.0f - asfloat(v41))); // 759c
            v47 = m0 ? v28 : v36; // 75a0
            v48 = asuint((1.0f - asfloat(v34))); // 75a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 75b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 75b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 75b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 75b0
            m8 = true; // 75bc
            v43 = asuint((asfloat(s23) + asfloat(v43))); // 75c0
            v49 = asuint((asfloat(s23) + asfloat(v48))); // 75c4
            v48 = 0x3f800000u; // 75c8
            v43 = asuint((asfloat(v47) * asfloat(v43))); // 75cc
            if (asfloat(v49) < asfloat(v43))
            {
                m0 = (asfloat(v41) < asfloat(v34)); // 75d4
                v34 = m0 ? 0x0u : 0xbf800000u; // 75dc
                v48 = asuint(mad(asfloat(v10), asfloat(v34), 1.0f)); // 75e4
            }
            else
            {
                m0 = false; // 75d4
            }
            m0 = false; // 7604
        }
        else
        {
            v34 = asuint((asfloat(v34) - asfloat(v41))); // 75f4
            v41 = asuint((asfloat(v46) * asfloat(v27))); // 75f8
            v10 = asuint((1.0f - asfloat(v10))); // 75fc
            v34 = asuint((asfloat(v46) * asfloat(v27) + asfloat(v34))); // 7600
            m0 = (abs(asfloat(v34)) < asfloat(v41)); // 7604
            v48 = m0 ? v10 : 0x3f800000u; // 760c
        }
        h8 = s32; // 7618
        v47 = asuint((asfloat(v44) + asfloat(v39))); // 7620
        v41 = asuint((asfloat(v42) + asfloat(v37))); // 7624
        v43 = asuint((asfloat(v25) * asfloat(v42))); // 7628
        v42 = asuint((asfloat(v25) * asfloat(v44))); // 762c
        s0 = 0x1b6u; // 7630
        s1 = 0xc00000u; // 7634
        s2 = 0x14000000u; // 763c
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v41))); // 7640
        v34 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v47))); // 7648
        s3 = 0x0u; // 7650
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 7654
        v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v34)), 0.0f).x); // 765c
        v34 = asuint((asfloat(v45) + asfloat(v40))); // 7668
        v10 = asuint((asfloat(v35) * asfloat(v48))); // 766c
        v40 = asuint((asfloat(v25) * asfloat(v46))); // 7670
        m2 = true; // 7674
        v37 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v34))); // 7678
        m0 = (0.0f > asfloat(v44)); // 7684
        v45 = 0x7fffffffu & v44; // 768c
        v35 = m0 ? v26 : v29; // 7694
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 76ac
            v46 = m0 ? v28 : v36; // 76b0
            v48 = asuint((1.0f - asfloat(v37))); // 76b8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 76c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 76c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 76c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 76c0
            m8 = true; // 76cc
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 76d0
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 76d4
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 76d8
            v44 = 0x3f800000u; // 76dc
            if (asfloat(v48) < asfloat(v46))
            {
                m0 = (asfloat(v45) < asfloat(v37)); // 76e4
                v37 = m0 ? 0x0u : 0xbf800000u; // 76ec
                v44 = asuint(mad(asfloat(v35), asfloat(v37), 1.0f)); // 76f4
            }
            else
            {
                m0 = false; // 76e4
            }
            m0 = false; // 7714
        }
        else
        {
            v37 = asuint((asfloat(v37) - asfloat(v45))); // 7704
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7708
            v35 = asuint((1.0f - asfloat(v35))); // 770c
            v37 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v37))); // 7710
            m0 = (abs(asfloat(v37)) < asfloat(v44)); // 7714
            v44 = m0 ? v35 : 0x3f800000u; // 771c
        }
        h8 = s32; // 7728
        v37 = asuint((asfloat(v25) * asfloat(v42))); // 7730
        v42 = asuint((asfloat(v42) + asfloat(v47))); // 7734
        v35 = asuint((asfloat(v25) * asfloat(v43))); // 7738
        v41 = asuint((asfloat(v43) + asfloat(v41))); // 773c
        s3 = 0x0u; // 7740
        s2 = 0x14000000u; // 7744
        v45 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v42))); // 7748
        s1 = 0xc00000u; // 7750
        v43 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v41))); // 7758
        s0 = 0x1b6u; // 7760
        v33 = 0x10u & v33; // 7764
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 7768
        m26 = true; // 776c
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v43), asfloat(v45)), 0.0f).x); // 7774
        m0 = (0x0u == v33); // 7780
        v33 = asuint((asfloat(v25) * asfloat(v39))); // 7788
        v43 = asuint((asfloat(v39) + asfloat(v34))); // 778c
        v39 = asuint((asfloat(v10) * asfloat(v44))); // 7790
        v34 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v43))); // 7794
        m2 = (0.0f > asfloat(v45)); // 77a0
        v45 = 0x7fffffffu & v45; // 77a8
        m8 = (m0 || m2); // 77b0
        v46 = m8 ? 0x3f800000u : 0x0u; // 77b4
        v46 = asuint((asfloat(v29) * asfloat(v46))); // 77bc
        v10 = m2 ? v26 : v46; // 77c0
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 77d8
            v46 = m2 ? v28 : v36; // 77dc
            v47 = asuint((1.0f - asfloat(v34))); // 77e4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 77ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 77ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 77ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 77ec
            m8 = true; // 77f8
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 77fc
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7800
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 7804
            v44 = 0x3f800000u; // 7808
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v34)); // 7810
                v34 = m2 ? 0x0u : 0xbf800000u; // 7818
                v44 = asuint(mad(asfloat(v34), asfloat(v10), 1.0f)); // 7820
            }
            else
            {
                m2 = false; // 7810
            }
            m2 = false; // 7840
        }
        else
        {
            v34 = asuint((asfloat(v34) - asfloat(v45))); // 7830
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7834
            v10 = asuint((1.0f - asfloat(v10))); // 7838
            v34 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v34))); // 783c
            m2 = (abs(asfloat(v34)) < asfloat(v44)); // 7840
            v44 = m2 ? v10 : 0x3f800000u; // 7848
        }
        h8 = s32; // 7854
        v34 = asuint((asfloat(v25) * asfloat(v37))); // 785c
        v42 = asuint((asfloat(v37) + asfloat(v42))); // 7860
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 7864
        v41 = asuint((asfloat(v35) + asfloat(v41))); // 7868
        s19 = 0x0u; // 786c
        s18 = 0x14000000u; // 7870
        v37 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v42))); // 7874
        s17 = 0xc00000u; // 787c
        v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 7884
        s16 = 0x1b6u; // 788c
        v43 = asuint((asfloat(v33) + asfloat(v43))); // 7890
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 7894
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 7898
        m26 = true; // 789c
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v35), asfloat(v37)), 0.0f).x); // 78a4
        v35 = asuint((asfloat(v25) * asfloat(v33))); // 78b0
        v33 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 78b4
        m2 = (0.0f > asfloat(v37)); // 78c0
        m8 = (m0 || m2); // 78c8
        v45 = m8 ? 0x3f800000u : 0x0u; // 78cc
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 78d4
        v45 = 0x7fffffffu & v37; // 78d8
        v37 = m2 ? v26 : v46; // 78e0
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 78f8
            v46 = m2 ? v28 : v36; // 78fc
            v47 = asuint((1.0f - asfloat(v33))); // 7904
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 790c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 790c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 790c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 790c
            m8 = true; // 7918
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 791c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7920
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 7924
            v44 = 0x3f800000u; // 7928
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v33)); // 7930
                v33 = m2 ? 0x0u : 0xbf800000u; // 7938
                v44 = asuint(mad(asfloat(v33), asfloat(v37), 1.0f)); // 7940
            }
            else
            {
                m2 = false; // 7930
            }
            m2 = false; // 7960
        }
        else
        {
            v33 = asuint((asfloat(v33) - asfloat(v45))); // 7950
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7954
            v37 = asuint((1.0f - asfloat(v37))); // 7958
            v33 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v33))); // 795c
            m2 = (abs(asfloat(v33)) < asfloat(v44)); // 7960
            v44 = m2 ? v37 : 0x3f800000u; // 7968
        }
        h8 = s32; // 7974
        v37 = asuint((asfloat(v25) * asfloat(v34))); // 797c
        v34 = asuint((asfloat(v34) + asfloat(v42))); // 7980
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 7984
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 7988
        s19 = 0x0u; // 798c
        s18 = 0x14000000u; // 7990
        v42 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v34))); // 7994
        s17 = 0xc00000u; // 799c
        v10 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 79a4
        s16 = 0x1b6u; // 79ac
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 79b0
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 79b4
        m26 = true; // 79b8
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 79c0
        v10 = asuint((asfloat(v25) * asfloat(v35))); // 79cc
        v42 = asuint((asfloat(v35) + asfloat(v43))); // 79d0
        v35 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 79d4
        m2 = (0.0f > asfloat(v45)); // 79e0
        v45 = 0x7fffffffu & v45; // 79e8
        m8 = (m0 || m2); // 79f0
        v46 = m8 ? 0x3f800000u : 0x0u; // 79f4
        v43 = asuint((asfloat(v29) * asfloat(v46))); // 79fc
        v43 = m2 ? v26 : v43; // 7a00
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 7a18
            v46 = m2 ? v28 : v36; // 7a1c
            v47 = asuint((1.0f - asfloat(v35))); // 7a24
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7a2c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7a2c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7a2c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7a2c
            m8 = true; // 7a38
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 7a3c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7a40
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 7a44
            v44 = 0x3f800000u; // 7a48
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v35)); // 7a50
                v35 = m2 ? 0x0u : 0xbf800000u; // 7a58
                v44 = asuint(mad(asfloat(v35), asfloat(v43), 1.0f)); // 7a60
            }
            else
            {
                m2 = false; // 7a50
            }
            m2 = false; // 7a80
        }
        else
        {
            v35 = asuint((asfloat(v35) - asfloat(v45))); // 7a70
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7a74
            v43 = asuint((1.0f - asfloat(v43))); // 7a78
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 7a7c
            m2 = (abs(asfloat(v35)) < asfloat(v44)); // 7a80
            v44 = m2 ? v43 : 0x3f800000u; // 7a88
        }
        h8 = s32; // 7a94
        v43 = asuint((asfloat(v37) + asfloat(v34))); // 7a9c
        v35 = asuint((asfloat(v25) * asfloat(v37))); // 7aa0
        v34 = asuint((asfloat(v25) * asfloat(v33))); // 7aa4
        v41 = asuint((asfloat(v33) + asfloat(v41))); // 7aa8
        s19 = 0x0u; // 7aac
        s18 = 0x14000000u; // 7ab0
        v37 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 7ab4
        s17 = 0xc00000u; // 7abc
        v33 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v41))); // 7ac4
        s16 = 0x1b6u; // 7acc
        v42 = asuint((asfloat(v10) + asfloat(v42))); // 7ad0
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 7ad4
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 7ad8
        m26 = true; // 7adc
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v37)), 0.0f).x); // 7ae4
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 7af0
        m2 = (0.0f > asfloat(v45)); // 7af8
        v45 = 0x7fffffffu & v45; // 7b00
        m8 = (m0 || m2); // 7b08
        v37 = m8 ? 0x3f800000u : 0x0u; // 7b0c
        v10 = asuint((asfloat(v29) * asfloat(v37))); // 7b14
        v37 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v42))); // 7b18
        v10 = m2 ? v26 : v10; // 7b20
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 7b38
            v46 = m2 ? v28 : v36; // 7b3c
            v47 = asuint((1.0f - asfloat(v37))); // 7b44
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7b4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7b4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7b4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7b4c
            m8 = true; // 7b58
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 7b5c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7b60
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 7b64
            v44 = 0x3f800000u; // 7b68
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v37)); // 7b70
                v37 = m2 ? 0x0u : 0xbf800000u; // 7b78
                v44 = asuint(mad(asfloat(v37), asfloat(v10), 1.0f)); // 7b80
            }
            else
            {
                m2 = false; // 7b70
            }
            m2 = false; // 7ba0
        }
        else
        {
            v37 = asuint((asfloat(v37) - asfloat(v45))); // 7b90
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7b94
            v10 = asuint((1.0f - asfloat(v10))); // 7b98
            v37 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v37))); // 7b9c
            m2 = (abs(asfloat(v37)) < asfloat(v44)); // 7ba0
            v44 = m2 ? v10 : 0x3f800000u; // 7ba8
        }
        h8 = s32; // 7bb4
        v37 = asuint((asfloat(v25) * asfloat(v35))); // 7bbc
        v43 = asuint((asfloat(v35) + asfloat(v43))); // 7bc0
        v10 = asuint((asfloat(v25) * asfloat(v34))); // 7bc4
        v41 = asuint((asfloat(v34) + asfloat(v41))); // 7bc8
        s19 = 0x0u; // 7bcc
        s18 = 0x14000000u; // 7bd0
        v35 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v43))); // 7bd4
        s17 = 0xc00000u; // 7bdc
        v34 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v41))); // 7be4
        s16 = 0x1b6u; // 7bec
        v42 = asuint((asfloat(v33) + asfloat(v42))); // 7bf0
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 7bf4
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 7bf8
        m26 = true; // 7bfc
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // 7c04
        v34 = asuint((asfloat(v25) * asfloat(v33))); // 7c10
        m2 = (0.0f > asfloat(v45)); // 7c18
        v45 = 0x7fffffffu & v45; // 7c20
        m8 = (m0 || m2); // 7c28
        v35 = m8 ? 0x3f800000u : 0x0u; // 7c2c
        v33 = asuint((asfloat(v29) * asfloat(v35))); // 7c34
        v35 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v42))); // 7c38
        v33 = m2 ? v26 : v33; // 7c40
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 7c58
            v46 = m2 ? v28 : v36; // 7c5c
            v47 = asuint((1.0f - asfloat(v35))); // 7c64
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7c6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7c6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7c6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7c6c
            m8 = true; // 7c78
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 7c7c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7c80
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 7c84
            v44 = 0x3f800000u; // 7c88
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v35)); // 7c90
                v35 = m2 ? 0x0u : 0xbf800000u; // 7c98
                v44 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // 7ca0
            }
            else
            {
                m2 = false; // 7c90
            }
            m2 = false; // 7cc0
        }
        else
        {
            v35 = asuint((asfloat(v35) - asfloat(v45))); // 7cb0
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7cb4
            v33 = asuint((1.0f - asfloat(v33))); // 7cb8
            v35 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v35))); // 7cbc
            m2 = (abs(asfloat(v35)) < asfloat(v44)); // 7cc0
            v44 = m2 ? v33 : 0x3f800000u; // 7cc8
        }
        h8 = s32; // 7cd4
        v35 = asuint((asfloat(v25) * asfloat(v37))); // 7cdc
        v43 = asuint((asfloat(v37) + asfloat(v43))); // 7ce0
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 7ce4
        v41 = asuint((asfloat(v10) + asfloat(v41))); // 7ce8
        s19 = 0x0u; // 7cec
        s18 = 0x14000000u; // 7cf0
        v37 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v43))); // 7cf4
        s17 = 0xc00000u; // 7cfc
        v10 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 7d04
        s16 = 0x1b6u; // 7d0c
        v42 = asuint((asfloat(v34) + asfloat(v42))); // 7d10
        v40 = asuint((asfloat(v25) * asfloat(v40))); // 7d14
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 7d18
        m26 = true; // 7d1c
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v37)), 0.0f).x); // 7d24
        v10 = asuint((asfloat(v25) * asfloat(v34))); // 7d30
        v34 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v42))); // 7d34
        m2 = (0.0f > asfloat(v37)); // 7d40
        m8 = (m0 || m2); // 7d48
        v45 = m8 ? 0x3f800000u : 0x0u; // 7d4c
        v46 = asuint((asfloat(v29) * asfloat(v45))); // 7d54
        v45 = 0x7fffffffu & v37; // 7d58
        v37 = m2 ? v26 : v46; // 7d60
        if (0xffffffffu == v31)
        {
            v44 = asuint((1.0f - asfloat(v45))); // 7d78
            v46 = m2 ? v28 : v36; // 7d7c
            v47 = asuint((1.0f - asfloat(v34))); // 7d84
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7d8c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7d8c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7d8c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7d8c
            m8 = true; // 7d98
            v44 = asuint((asfloat(s23) + asfloat(v44))); // 7d9c
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7da0
            v46 = asuint((asfloat(v46) * asfloat(v44))); // 7da4
            v44 = 0x3f800000u; // 7da8
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v34)); // 7db0
                v34 = m2 ? 0x0u : 0xbf800000u; // 7db8
                v44 = asuint(mad(asfloat(v34), asfloat(v37), 1.0f)); // 7dc0
            }
            else
            {
                m2 = false; // 7db0
            }
            m2 = false; // 7de0
        }
        else
        {
            v34 = asuint((asfloat(v34) - asfloat(v45))); // 7dd0
            v44 = asuint((asfloat(v40) * asfloat(v27))); // 7dd4
            v37 = asuint((1.0f - asfloat(v37))); // 7dd8
            v34 = asuint((asfloat(v40) * asfloat(v27) + asfloat(v34))); // 7ddc
            m2 = (abs(asfloat(v34)) < asfloat(v44)); // 7de0
            v44 = m2 ? v37 : 0x3f800000u; // 7de8
        }
        h8 = s32; // 7df4
        v37 = asuint((asfloat(v25) * asfloat(v35))); // 7dfc
        v43 = asuint((asfloat(v35) + asfloat(v43))); // 7e00
        v35 = asuint((asfloat(v33) + asfloat(v41))); // 7e04
        v34 = asuint((asfloat(v25) * asfloat(v33))); // 7e08
        s19 = 0x0u; // 7e0c
        s18 = 0x14000000u; // 7e10
        v41 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v43))); // 7e14
        s17 = 0xc00000u; // 7e1c
        v33 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v35))); // 7e24
        s16 = 0x1b6u; // 7e2c
        v39 = asuint((asfloat(v39) * asfloat(v44))); // 7e30
        m26 = true; // 7e34
        v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v41)), 0.0f).x); // 7e3c
        v33 = asuint((asfloat(v25) * asfloat(v10))); // 7e48
        v41 = asuint((asfloat(v10) + asfloat(v42))); // 7e4c
        v10 = asuint((asfloat(v25) * asfloat(v40))); // 7e50
        v42 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v41))); // 7e54
        m2 = (0.0f > asfloat(v45)); // 7e60
        v45 = 0x7fffffffu & v45; // 7e68
        m8 = (m0 || m2); // 7e70
        v46 = m8 ? 0x3f800000u : 0x0u; // 7e74
        v46 = asuint((asfloat(v29) * asfloat(v46))); // 7e7c
        v44 = m2 ? v26 : v46; // 7e80
        if (0xffffffffu == v31)
        {
            v40 = asuint((1.0f - asfloat(v45))); // 7e98
            v46 = m2 ? v28 : v36; // 7e9c
            v47 = asuint((1.0f - asfloat(v42))); // 7ea4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7eac
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7eac
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7eac
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7eac
            m8 = true; // 7eb8
            v40 = asuint((asfloat(s23) + asfloat(v40))); // 7ebc
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 7ec0
            v46 = asuint((asfloat(v46) * asfloat(v40))); // 7ec4
            v40 = 0x3f800000u; // 7ec8
            if (asfloat(v47) < asfloat(v46))
            {
                m2 = (asfloat(v45) < asfloat(v42)); // 7ed0
                v40 = m2 ? 0x0u : 0xbf800000u; // 7ed8
                v40 = asuint(mad(asfloat(v40), asfloat(v44), 1.0f)); // 7ee0
            }
            else
            {
                m2 = false; // 7ed0
            }
            m2 = false; // 7f00
        }
        else
        {
            v40 = asuint((asfloat(v42) - asfloat(v45))); // 7ef0
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 7ef4
            v44 = asuint((1.0f - asfloat(v44))); // 7ef8
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // 7efc
            m2 = (abs(asfloat(v40)) < asfloat(v42)); // 7f00
            v40 = m2 ? v44 : 0x3f800000u; // 7f08
        }
        h8 = s32; // 7f14
        v42 = asuint((asfloat(v25) * asfloat(v37))); // 7f1c
        v37 = asuint((asfloat(v37) + asfloat(v43))); // 7f20
        v43 = asuint((asfloat(v25) * asfloat(v34))); // 7f24
        v34 = asuint((asfloat(v34) + asfloat(v35))); // 7f28
        s19 = 0x0u; // 7f2c
        s18 = 0x14000000u; // 7f30
        v37 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 7f34
        s17 = 0xc00000u; // 7f38
        v34 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v34))); // 7f40
        s16 = 0x1b6u; // 7f44
        m26 = true; // 7f48
        v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v37)), 0.0f).x); // 7f50
        v37 = asuint((asfloat(v25) * asfloat(v33))); // 7f5c
        v33 = asuint((asfloat(v33) + asfloat(v41))); // 7f60
        v33 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v33))); // 7f64
        m2 = (0.0f > asfloat(v34)); // 7f6c
        v34 = 0x7fffffffu & v34; // 7f74
        m0 = (m0 || m2); // 7f7c
        v35 = m0 ? 0x3f800000u : 0x0u; // 7f80
        v35 = asuint((asfloat(v29) * asfloat(v35))); // 7f88
        v29 = asuint((asfloat(v39) * asfloat(v40))); // 7f8c
        v26 = m2 ? v26 : v35; // 7f90
        if (0xffffffffu == v31)
        {
            v10 = asuint((1.0f - asfloat(v34))); // 7fa8
            v28 = m2 ? v28 : v36; // 7fac
            v31 = asuint((1.0f - asfloat(v33))); // 7fb4
            m2 = true; // 7fb8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 7fc0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 7fc0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 7fc0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 7fc0
            v10 = asuint((asfloat(s23) + asfloat(v10))); // 7fcc
            v31 = asuint((asfloat(s23) + asfloat(v31))); // 7fd0
            v28 = asuint((asfloat(v28) * asfloat(v10))); // 7fd4
            v10 = 0x3f800000u; // 7fd8
            if (asfloat(v31) < asfloat(v28))
            {
                m0 = (asfloat(v34) < asfloat(v33)); // 7fe0
                v10 = m0 ? 0x0u : 0xbf800000u; // 7fe8
                v10 = asuint(mad(asfloat(v10), asfloat(v26), 1.0f)); // 7ff0
            }
            else
            {
                m0 = false; // 7fe0
            }
            m0 = false; // 8014
        }
        else
        {
            v10 = asuint((asfloat(v25) * asfloat(v10))); // 8000
            v25 = asuint((asfloat(v33) - asfloat(v34))); // 8004
            v28 = asuint((asfloat(v10) * asfloat(v27))); // 8008
            v25 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v25))); // 800c
            v10 = asuint((1.0f - asfloat(v26))); // 8010
            m0 = (abs(asfloat(v25)) < asfloat(v28)); // 8014
            v10 = m0 ? v10 : 0x3f800000u; // 801c
        }
        v34 = asuint((asfloat(v29) * asfloat(v10))); // 8028
    }
    if (g12f)
    {
        m26 = true; // 8034
        if (0xffffffffu == v31)
        {
            v33 = asuint((1.0f - asfloat(v46))); // 8048
            v47 = vcc ? v28 : v36; // 804c
            v48 = asuint((1.0f - asfloat(v45))); // 8050
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8058
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 8058
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8058
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 8058
            m0 = true; // 8060
            v33 = asuint((asfloat(s23) + asfloat(v33))); // 8068
            v48 = asuint((asfloat(s23) + asfloat(v48))); // 806c
            v47 = asuint((asfloat(v47) * asfloat(v33))); // 8070
            v33 = 0x3f800000u; // 8074
            if (asfloat(v48) < asfloat(v47))
            {
                vcc = (asfloat(v46) < asfloat(v45)); // 807c
                v33 = vcc ? 0x0u : 0xbf800000u; // 8080
                v33 = asuint(mad(asfloat(v44), asfloat(v33), 1.0f)); // 8088
            }
            else
            {
                vcc = false; // 807c
            }
            vcc = false; // 80a8
        }
        else
        {
            v33 = asuint((asfloat(v45) - asfloat(v46))); // 8098
            v45 = asuint((asfloat(v37) * asfloat(v27))); // 809c
            v44 = asuint((1.0f - asfloat(v44))); // 80a0
            v33 = asuint((asfloat(v37) * asfloat(v27) + asfloat(v33))); // 80a4
            vcc = (abs(asfloat(v33)) < asfloat(v45)); // 80a8
            v33 = vcc ? v44 : 0x3f800000u; // 80b0
        }
        h8 = s32; // 80b8
        v44 = asuint((asfloat(v43) + asfloat(v10))); // 80c0
        v43 = asuint((asfloat(v25) * asfloat(v43))); // 80c4
        v41 = asuint((asfloat(v42) + asfloat(v41))); // 80c8
        v46 = asuint((asfloat(v25) * asfloat(v42))); // 80cc
        s0 = 0x1b6u; // 80d0
        s1 = 0xc00000u; // 80d4
        v10 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v44))); // 80dc
        s2 = 0x14000000u; // 80e4
        v42 = asuint(mad(asfloat(v38), asfloat(v46), asfloat(v41))); // 80e8
        s3 = 0x0u; // 80f0
        v45 = asuint((asfloat(v39) + asfloat(v40))); // 80f4
        v39 = asuint((asfloat(v25) * asfloat(v39))); // 80f8
        m26 = true; // 80fc
        v40 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v45))); // 8100
        v42 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v42)), 0.0f).x); // 810c
        v10 = asuint((asfloat(v25) * asfloat(v37))); // 8118
        vcc = (0.0f > asfloat(v42)); // 8120
        v42 = 0x7fffffffu & v42; // 8124
        v37 = vcc ? v26 : v29; // 812c
        if (0xffffffffu == v31)
        {
            v47 = asuint((1.0f - asfloat(v42))); // 8140
            v48 = vcc ? v28 : v36; // 8144
            v49 = asuint((1.0f - asfloat(v40))); // 8148
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8150
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 8150
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8150
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 8150
            m0 = true; // 8158
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 8160
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 8164
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 8168
            v47 = 0x3f800000u; // 816c
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v42) < asfloat(v40)); // 8174
                v40 = vcc ? 0x0u : 0xbf800000u; // 8178
                v47 = asuint(mad(asfloat(v37), asfloat(v40), 1.0f)); // 8180
            }
            else
            {
                vcc = false; // 8174
            }
            vcc = false; // 81a0
        }
        else
        {
            v40 = asuint((asfloat(v40) - asfloat(v42))); // 8190
            v42 = asuint((asfloat(v10) * asfloat(v27))); // 8194
            v37 = asuint((1.0f - asfloat(v37))); // 8198
            v40 = asuint((asfloat(v10) * asfloat(v27) + asfloat(v40))); // 819c
            vcc = (abs(asfloat(v40)) < asfloat(v42)); // 81a0
            v47 = vcc ? v37 : 0x3f800000u; // 81a8
        }
        h8 = s32; // 81b0
        v37 = asuint((asfloat(v43) + asfloat(v44))); // 81b8
        v42 = asuint((asfloat(v25) * asfloat(v43))); // 81bc
        v40 = asuint((asfloat(v46) + asfloat(v41))); // 81c0
        v43 = asuint((asfloat(v25) * asfloat(v46))); // 81c4
        s0 = 0x1b6u; // 81c8
        s1 = 0xc00000u; // 81cc
        v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 81d4
        s2 = 0x14000000u; // 81dc
        v44 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // 81e0
        s3 = 0x0u; // 81e8
        m26 = true; // 81ec
        v46 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v41), asfloat(v44)), 0.0f).x); // 81f4
        v41 = asuint((asfloat(v39) + asfloat(v45))); // 8200
        v44 = asuint((asfloat(v25) * asfloat(v39))); // 8204
        v39 = asuint((asfloat(v33) * asfloat(v47))); // 8208
        v45 = asuint((asfloat(v25) * asfloat(v10))); // 820c
        v33 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 8210
        vcc = (0.0f > asfloat(v46)); // 821c
        v46 = 0x7fffffffu & v46; // 8220
        v10 = vcc ? v26 : v29; // 8228
        if (0xffffffffu == v31)
        {
            v47 = asuint((1.0f - asfloat(v46))); // 823c
            v48 = vcc ? v28 : v36; // 8240
            v49 = asuint((1.0f - asfloat(v33))); // 8244
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 824c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 824c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 824c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 824c
            m0 = true; // 8254
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 825c
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 8260
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 8264
            v47 = 0x3f800000u; // 8268
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v46) < asfloat(v33)); // 8270
                v33 = vcc ? 0x0u : 0xbf800000u; // 8274
                v47 = asuint(mad(asfloat(v10), asfloat(v33), 1.0f)); // 827c
            }
            else
            {
                vcc = false; // 8270
            }
            vcc = false; // 829c
        }
        else
        {
            v33 = asuint((asfloat(v33) - asfloat(v46))); // 828c
            v46 = asuint((asfloat(v45) * asfloat(v27))); // 8290
            v10 = asuint((1.0f - asfloat(v10))); // 8294
            v33 = asuint((asfloat(v45) * asfloat(v27) + asfloat(v33))); // 8298
            vcc = (abs(asfloat(v33)) < asfloat(v46)); // 829c
            v47 = vcc ? v10 : 0x3f800000u; // 82a4
        }
        h8 = s32; // 82ac
        v46 = asuint((asfloat(v42) + asfloat(v37))); // 82b4
        v10 = asuint((asfloat(v25) * asfloat(v42))); // 82b8
        v40 = asuint((asfloat(v43) + asfloat(v40))); // 82bc
        v33 = asuint((asfloat(v25) * asfloat(v43))); // 82c0
        s0 = 0x1b6u; // 82c4
        s1 = 0xc00000u; // 82c8
        v37 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v46))); // 82d0
        s2 = 0x14000000u; // 82d8
        v42 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v40))); // 82dc
        s3 = 0x0u; // 82e4
        v43 = asuint((asfloat(v39) * asfloat(v47))); // 82e8
        v39 = asuint((asfloat(v25) * asfloat(v45))); // 82ec
        m26 = true; // 82f0
        v48 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v37), asfloat(v42)), 0.0f).x); // 82f8
        v42 = asuint((asfloat(v44) + asfloat(v41))); // 8304
        v37 = asuint((asfloat(v25) * asfloat(v44))); // 8308
        v44 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v42))); // 830c
        vcc = (0.0f > asfloat(v48)); // 8318
        v45 = 0x7fffffffu & v48; // 831c
        v41 = vcc ? v26 : v29; // 8324
        if (0xffffffffu == v31)
        {
            v47 = asuint((1.0f - asfloat(v45))); // 8338
            v48 = vcc ? v28 : v36; // 833c
            v49 = asuint((1.0f - asfloat(v44))); // 8340
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8348
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 8348
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8348
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 8348
            m0 = true; // 8350
            v47 = asuint((asfloat(s23) + asfloat(v47))); // 8358
            v49 = asuint((asfloat(s23) + asfloat(v49))); // 835c
            v48 = asuint((asfloat(v48) * asfloat(v47))); // 8360
            v47 = 0x3f800000u; // 8364
            if (asfloat(v49) < asfloat(v48))
            {
                vcc = (asfloat(v45) < asfloat(v44)); // 836c
                v44 = vcc ? 0x0u : 0xbf800000u; // 8370
                v47 = asuint(mad(asfloat(v41), asfloat(v44), 1.0f)); // 8378
            }
            else
            {
                vcc = false; // 836c
            }
            vcc = false; // 8398
        }
        else
        {
            v44 = asuint((asfloat(v44) - asfloat(v45))); // 8388
            v45 = asuint((asfloat(v39) * asfloat(v27))); // 838c
            v41 = asuint((1.0f - asfloat(v41))); // 8390
            v44 = asuint((asfloat(v39) * asfloat(v27) + asfloat(v44))); // 8394
            vcc = (abs(asfloat(v44)) < asfloat(v45)); // 8398
            v47 = vcc ? v41 : 0x3f800000u; // 83a0
        }
        v41 = asuint((asfloat(v10) + asfloat(v46))); // 83b0
        v40 = asuint((asfloat(v33) + asfloat(v40))); // 83b4
        s0 = 0x1b6u; // 83b8
        s1 = 0xc00000u; // 83bc
        s2 = 0x14000000u; // 83c4
        v34 = asuint((asfloat(v34) - asfloat(v41))); // 83c8
        v35 = asuint((asfloat(v35) - asfloat(v40))); // 83cc
        s3 = 0x0u; // 83d0
        v34 = asuint(mad(asfloat(v38), asfloat(v34), asfloat(v41))); // 83d4
        v35 = asuint(mad(asfloat(v38), asfloat(v35), asfloat(v40))); // 83dc
        v34 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // 83e8
        vcc = (0.0f > asfloat(v34)); // 83f8
        v34 = asuint((asfloat(v43) * asfloat(v47))); // 83fc
    }
    // 8400: whether some lane of the console wave has the bit
    if (g12f && vcc) wave_words[5u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g12f) scc = wave_words[5u + own * WORDS] != 0u;
    if (g12f)
    {
        if (scc)
        {
            v35 = asuint((asfloat(v37) + asfloat(v42))); // 8408
            s33 = 0x4u; // 840c
            [loop] for (;;)
            {
                h8 = s32; // 8410
                v44 = asuint((asfloat(v25) * asfloat(v10))); // 8418
                v43 = asuint((asfloat(v25) * asfloat(v33))); // 841c
                s0 = 0x1b6u; // 8420
                s1 = 0xc00000u; // 8424
                s2 = 0x14000000u; // 842c
                v10 = asuint(mad(asfloat(v38), asfloat(v44), asfloat(v41))); // 8430
                v33 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v40))); // 8438
                s3 = 0x0u; // 8440
                m26 = true; // 8444
                v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v10), asfloat(v33)), 0.0f).x); // 844c
                v10 = asuint((asfloat(v25) * asfloat(v37))); // 8458
                v37 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v35))); // 845c
                vcc = (0.0f > asfloat(v33)); // 8468
                v42 = vcc ? 0x3f800000u : 0x0u; // 846c
                v45 = asuint((asfloat(v29) * asfloat(v42))); // 8474
                v42 = asuint((asfloat(v25) * asfloat(v39))); // 8478
                v39 = 0x7fffffffu & v33; // 847c
                v33 = vcc ? v26 : v45; // 8484
                if (0xffffffffu == v31)
                {
                    v45 = asuint((1.0f - asfloat(v39))); // 8498
                    v46 = vcc ? v28 : v36; // 849c
                    v47 = asuint((1.0f - asfloat(v37))); // 84a0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 84a8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 84a8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 84a8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 84a8
                    m0 = true; // 84b0
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 84b8
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 84bc
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 84c0
                    v45 = 0x3f800000u; // 84c4
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v39) < asfloat(v37)); // 84d0
                        v37 = vcc ? 0x0u : 0xbf800000u; // 84d4
                        v45 = asuint(mad(asfloat(v37), asfloat(v33), 1.0f)); // 84dc
                    }
                    else
                    {
                        vcc = false; // 84d0
                    }
                    vcc = false; // 8508
                }
                else
                {
                    v37 = asuint((asfloat(v37) - asfloat(v39))); // 84f8
                    v39 = asuint((asfloat(v27) * asfloat(v42))); // 84fc
                    v33 = asuint((1.0f - asfloat(v33))); // 8500
                    v37 = asuint((asfloat(v27) * asfloat(v42) + asfloat(v37))); // 8504
                    vcc = (abs(asfloat(v37)) < asfloat(v39)); // 8508
                    v45 = vcc ? v33 : 0x3f800000u; // 8510
                }
                h8 = s32; // 851c
                v33 = asuint((asfloat(v44) + asfloat(v41))); // 8524
                v37 = asuint((asfloat(v43) + asfloat(v40))); // 8528
                v40 = asuint((asfloat(v25) * asfloat(v43))); // 852c
                v41 = asuint((asfloat(v25) * asfloat(v44))); // 8530
                s0 = 0x1b6u; // 8534
                s1 = 0xc00000u; // 8538
                s2 = 0x14000000u; // 8540
                v43 = asuint(mad(asfloat(v38), asfloat(v40), asfloat(v37))); // 8544
                v39 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v33))); // 854c
                s3 = 0x0u; // 8554
                v35 = asuint((asfloat(v10) + asfloat(v35))); // 8558
                m26 = true; // 855c
                v44 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v39), asfloat(v43)), 0.0f).x); // 8564
                v39 = asuint((asfloat(v25) * asfloat(v10))); // 8570
                v10 = asuint((asfloat(v34) * asfloat(v45))); // 8574
                v34 = asuint((asfloat(v25) * asfloat(v42))); // 8578
                vcc = (0.0f > asfloat(v44)); // 8580
                v45 = 0x7fffffffu & v44; // 8584
                v43 = vcc ? 0x3f800000u : 0x0u; // 858c
                v46 = asuint((asfloat(v29) * asfloat(v43))); // 8594
                v43 = asuint(mad(asfloat(v38), asfloat(v39), asfloat(v35))); // 8598
                v42 = vcc ? v26 : v46; // 85a0
                if (0xffffffffu == v31)
                {
                    v44 = asuint((1.0f - asfloat(v45))); // 85b8
                    v46 = vcc ? v28 : v36; // 85bc
                    v47 = asuint((1.0f - asfloat(v43))); // 85c0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 85c8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 85c8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 85c8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 85c8
                    m0 = true; // 85d0
                    v44 = asuint((asfloat(s23) + asfloat(v44))); // 85d8
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 85dc
                    v46 = asuint((asfloat(v46) * asfloat(v44))); // 85e0
                    v44 = 0x3f800000u; // 85e4
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v45) < asfloat(v43)); // 85f0
                        v43 = vcc ? 0x0u : 0xbf800000u; // 85f4
                        v44 = asuint(mad(asfloat(v43), asfloat(v42), 1.0f)); // 85fc
                    }
                    else
                    {
                        vcc = false; // 85f0
                    }
                    vcc = false; // 8628
                }
                else
                {
                    v43 = asuint((asfloat(v43) - asfloat(v45))); // 8618
                    v44 = asuint((asfloat(v27) * asfloat(v34))); // 861c
                    v42 = asuint((1.0f - asfloat(v42))); // 8620
                    v43 = asuint((asfloat(v27) * asfloat(v34) + asfloat(v43))); // 8624
                    vcc = (abs(asfloat(v43)) < asfloat(v44)); // 8628
                    v44 = vcc ? v42 : 0x3f800000u; // 8630
                }
                h8 = s32; // 863c
                v33 = asuint((asfloat(v41) + asfloat(v33))); // 8644
                v37 = asuint((asfloat(v40) + asfloat(v37))); // 8648
                v43 = asuint((asfloat(v25) * asfloat(v41))); // 864c
                v42 = asuint((asfloat(v25) * asfloat(v40))); // 8650
                s0 = 0x1b6u; // 8654
                s1 = 0xc00000u; // 8658
                s2 = 0x14000000u; // 8660
                v40 = asuint(mad(asfloat(v38), asfloat(v43), asfloat(v33))); // 8664
                v41 = asuint(mad(asfloat(v38), asfloat(v42), asfloat(v37))); // 866c
                s3 = 0x0u; // 8674
                s33 = s33 + 0x1u; // 8678
                m26 = true; // 867c
                v45 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v40), asfloat(v41)), 0.0f).x); // 8684
                v40 = asuint((asfloat(v39) + asfloat(v35))); // 8690
                v41 = asuint((asfloat(v25) * asfloat(v39))); // 8694
                v35 = asuint((asfloat(v10) * asfloat(v44))); // 8698
                v39 = asuint((asfloat(v25) * asfloat(v34))); // 869c
                v44 = asuint(mad(asfloat(v38), asfloat(v41), asfloat(v40))); // 86a0
                vcc = (0.0f > asfloat(v45)); // 86ac
                v34 = 0x7fffffffu & v45; // 86b0
                v46 = vcc ? 0x3f800000u : 0x0u; // 86b8
                v46 = asuint((asfloat(v29) * asfloat(v46))); // 86c0
                v10 = vcc ? v26 : v46; // 86c4
                if (0xffffffffu == v31)
                {
                    v45 = asuint((1.0f - asfloat(v34))); // 86d8
                    v46 = vcc ? v28 : v36; // 86dc
                    v47 = asuint((1.0f - asfloat(v44))); // 86e0
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 86e8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 86e8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 86e8
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 86e8
                    m0 = true; // 86f0
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 86f8
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 86fc
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 8700
                    v45 = 0x3f800000u; // 8704
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v34) < asfloat(v44)); // 8710
                        v34 = vcc ? 0x0u : 0xbf800000u; // 8714
                        v45 = asuint(mad(asfloat(v34), asfloat(v10), 1.0f)); // 871c
                    }
                    else
                    {
                        vcc = false; // 8710
                    }
                    vcc = false; // 8748
                }
                else
                {
                    v34 = asuint((asfloat(v44) - asfloat(v34))); // 8738
                    v44 = asuint((asfloat(v27) * asfloat(v39))); // 873c
                    v10 = asuint((1.0f - asfloat(v10))); // 8740
                    v34 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v34))); // 8744
                    vcc = (abs(asfloat(v34)) < asfloat(v44)); // 8748
                    v45 = vcc ? v10 : 0x3f800000u; // 8750
                }
                h8 = s32; // 875c
                v34 = asuint((asfloat(v43) + asfloat(v33))); // 8764
                v44 = asuint((asfloat(v42) + asfloat(v37))); // 8768
                v33 = asuint((asfloat(v25) * asfloat(v42))); // 876c
                v10 = asuint((asfloat(v25) * asfloat(v43))); // 8770
                s0 = 0x1b6u; // 8774
                s1 = 0xc00000u; // 8778
                s2 = 0x14000000u; // 8780
                v42 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v44))); // 8784
                v37 = asuint(mad(asfloat(v38), asfloat(v10), asfloat(v34))); // 878c
                s3 = 0x0u; // 8794
                v40 = asuint((asfloat(v41) + asfloat(v40))); // 8798
                v39 = asuint((asfloat(v25) * asfloat(v39))); // 879c
                s33 = s33 + 0x1u; // 87a0
                m26 = true; // 87a4
                v43 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v37), asfloat(v42)), 0.0f).x); // 87ac
                v37 = asuint((asfloat(v25) * asfloat(v41))); // 87b8
                v41 = asuint(mad(asfloat(v38), asfloat(v37), asfloat(v40))); // 87bc
                vcc = (0.0f > asfloat(v43)); // 87c8
                v43 = 0x7fffffffu & v43; // 87cc
                v42 = vcc ? 0x3f800000u : 0x0u; // 87d4
                v46 = asuint((asfloat(v29) * asfloat(v42))); // 87dc
                v42 = asuint((asfloat(v35) * asfloat(v45))); // 87e0
                v35 = vcc ? v26 : v46; // 87e4
                if (0xffffffffu == v31)
                {
                    v45 = asuint((1.0f - asfloat(v43))); // 87f8
                    v46 = vcc ? v28 : v36; // 87fc
                    v47 = asuint((1.0f - asfloat(v41))); // 8800
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8808
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 8808
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8808
                    { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 8808
                    m0 = true; // 8810
                    v45 = asuint((asfloat(s23) + asfloat(v45))); // 8818
                    v47 = asuint((asfloat(s23) + asfloat(v47))); // 881c
                    v46 = asuint((asfloat(v46) * asfloat(v45))); // 8820
                    v45 = 0x3f800000u; // 8824
                    if (asfloat(v47) < asfloat(v46))
                    {
                        vcc = (asfloat(v43) < asfloat(v41)); // 8830
                        v41 = vcc ? 0x0u : 0xbf800000u; // 8834
                        v45 = asuint(mad(asfloat(v41), asfloat(v35), 1.0f)); // 883c
                    }
                    else
                    {
                        vcc = false; // 8830
                    }
                    vcc = false; // 8868
                }
                else
                {
                    v41 = asuint((asfloat(v41) - asfloat(v43))); // 8858
                    v43 = asuint((asfloat(v27) * asfloat(v39))); // 885c
                    v35 = asuint((1.0f - asfloat(v35))); // 8860
                    v41 = asuint((asfloat(v27) * asfloat(v39) + asfloat(v41))); // 8864
                    vcc = (abs(asfloat(v41)) < asfloat(v43)); // 8868
                    v45 = vcc ? v35 : 0x3f800000u; // 8870
                }
                s0 = s33 + 0x1u; // 887c
                v35 = asuint((asfloat(v37) + asfloat(v40))); // 8880
                v41 = asuint((asfloat(v10) + asfloat(v34))); // 8884
                v40 = asuint((asfloat(v33) + asfloat(v44))); // 8888
                v34 = asuint((asfloat(v42) * asfloat(v45))); // 888c
                s33 = s0 + 0x1u; // 8890
                scc = s33 == 0xcu; // 8894
                if (scc) break;
            }
        }
    }
    if (g11t)
    {
        v10 = asuint((-1.0f + asfloat(v34))); // 88a0
        v9 = asuint(saturate((asfloat(v9) * asfloat(v24)))); // 88a4
        v10 = asuint(mad(asfloat(v23), asfloat(v10), 1.0f)); // 88ac
        v23 = asuint((asfloat(v34) - asfloat(v10))); // 88b4
        v10 = asuint(saturate(mad(asfloat(v9), asfloat(v23), asfloat(v10)))); // 88b8
        v11 = asuint((asfloat(v11) * asfloat(v10))); // 88c0
        v15 = asuint((asfloat(v15) * asfloat(v10))); // 88c4
    }
    if (g3f)
    {
        v9 = asuint((1.0f - asfloat(v11))); // 88d4
        v10 = asuint((1.0f - asfloat(v15))); // 88d8
        v23 = asuint((1.0f - asfloat(v8))); // 88dc
        v24 = asuint((1.0f - asfloat(v32))); // 88e0
        v25 = asuint((1.0f - asfloat(v30))); // 88e4
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 88ec
        v11 = asuint(mad(asfloat(s0), asfloat(v9), asfloat(v11))); // 88f8
        v15 = asuint(mad(asfloat(s0), asfloat(v10), asfloat(v15))); // 88fc
        v8 = asuint(mad(asfloat(s0), asfloat(v23), asfloat(v8))); // 8900
        v32 = asuint(mad(asfloat(s0), asfloat(v24), asfloat(v32))); // 8904
        v30 = asuint(mad(asfloat(s0), asfloat(v25), asfloat(v30))); // 8908
    }
    if (g2f)
    {
        v9 = v32; // 8910
        v10 = v30; // 8914
    }
    if (g1t)
    {
        v16 = (v16 ^ 0x1u) + s86; // 8924
        v23 = asuint(tex(e_0_4a0).Load(int3(int2(v1, v0), 0)).x); // 8938
        v24 = asuint(tex(e_0_4a0).Load(int3(int2(v16, v0), 0)).x); // 8944
        s0 = buf(e_1_80).Load(b_1_80 + 8u); // 8950
        v23 = asuint((asfloat(s91) - asfloat(v23))); // 895c
        v24 = asuint((asfloat(s91) - asfloat(v24))); // 8964
        v23 = asuint((1.0f / asfloat(v23))); // 8968
        v24 = asuint((1.0f / asfloat(v24))); // 896c
        v23 = asuint((asfloat(s0) * asfloat(v23))); // 8974
        v24 = asuint((asfloat(s0) * asfloat(v24))); // 8978
        v25 = asuint(min(asfloat(v24), asfloat(v23))); // 897c
    }
    // 8980: the least and the greatest over the console wave
    if (g1t)
    {
        float lo = asfloat(v25);
        float hi = max(asfloat(v24), asfloat(v23));
        if (!is_nan(lo)) InterlockedMin(wave_words[6u + own * WORDS], order_of(lo));
        if (!is_nan(hi)) InterlockedMax(wave_words[7u + own * WORDS], order_of(hi));
    }
    GroupMemoryBarrierWithGroupSync();
    if (g1t)
    {
        s2 = asuint(of_order(wave_words[6u + own * WORDS]));
        s3 = asuint(of_order(wave_words[7u + own * WORDS]));
    }
    if (g1t)
    {
        v25 = asuint((1.0f / abs(asfloat(s2)))); // 8a34
        v25 = asuint(mad((-abs(asfloat(s3))), asfloat(v25), 1.0f)); // 8a3c
        m0 = (0.01f > abs(asfloat(v25))); // 8a44
        v25 = 0xffffffffu; // 8a50
        vcc = m0; // 8a54
        if (!vcc)
        {
            v23 = asuint((1.0f / abs(asfloat(v23)))); // 8a5c
            v23 = asuint(mad((-abs(asfloat(v24))), asfloat(v23), 1.0f)); // 8a64
            m0 = !(0.01f < abs(asfloat(v23))); // 8a6c
            v25 = m0 ? 0xffffffffu : 0x0u; // 8a78
        }
        vcc = (0xffffffffu == v25); // 8a80
        v23 = 0x0u; // 8a84
        m0 = !vcc; // 8a88
        m16 = true; // 8a8c
        if (m0)
        {
            v23 = 0x1u; // 8a9c
            s0 = buf(e_1_e0).Load(b_1_e0 + 396u); // 8aa4
            scc = s0 == 0x0u; // 8ab0
            if (!scc)
            {
                v23 = 0x0u; // 8ad0
                s2 = s86 >> 0x4u; // 8ae4
                s3 = s87 >> 0x4u; // 8ae8
                v23 = s2; // 8aec
                v24 = s3; // 8af0
                v23 = utex(e_1_a0).Load(int3(int2(v23, v24), 0)).x; // 8af8
                s2 = v23; // 8b08
                s2 = (s2 >> 6u) & 0x1u; // 8b0c
                v23 = s2; // 8b14
                s0 = v23; // 8b1c
                scc = s0 != 0x0u; // 8b20
                s0 = scc ? 0x1u : 0x0u; // 8b24
                v23 = s0; // 8b28
            }
        }
        m60 = true; // 8b30
        g13t = (0x0u != v23);
    }
    if (g13t)
    {
        v35 = asuint(float(int(v16))); // 8b44
        v18 = asuint((1.0f - asfloat(v18))); // 8b58
        v30 = uint(asfloat(v35)); // 8b5c
        v28 = asuint((0.5f + asfloat(v35))); // 8b60
        v18 = asuint((asfloat(s83) + asfloat(v18))); // 8b64
        { float4 t = tex(e_0_680).Load(int3(int2(v30, v5), 0)); v45 = asuint(t.x); v46 = asuint(t.y); v47 = asuint(t.z); v48 = asuint(t.w); } // 8b6c
        v15 = asuint(tex(e_0_3c0).Load(int3(int2(v30, v5), 0)).w); // 8b94
        { float4 t = tex(e_0_560).Load(int3(int2(v30, v5), 0)); v42 = asuint(t.x); v43 = asuint(t.z); v44 = asuint(t.w); } // 8ba0
        v24 = asuint(tex(e_0_540).Load(int3(int2(v30, v5), 0)).x); // 8bb0
        { float4 t = tex(e_0_440).Load(int3(int2(v30, v5), 0)); v31 = asuint(t.y); v32 = asuint(t.z); v33 = asuint(t.w); } // 8bbc
        v27 = utex(e_0_320).Load(int3(int2(v30, v5), 0)).y; // 8bc8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 8bec
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 8bec
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 8bf4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 8bf4
        s0 = 0x40b84a12u; // 8bfc
        v18 = asuint((asfloat(s15) * asfloat(v18))); // 8c08
        v23 = asuint((255.0f * asfloat(v46))); // 8c10
        v25 = asuint((255.0f * asfloat(v47))); // 8c18
        v26 = asuint((255.0f * asfloat(v48))); // 8c20
        v15 = asuint((255.0f * asfloat(v15))); // 8c2c
        v23 = uint(asfloat(v23)); // 8c34
        v25 = uint(asfloat(v25)); // 8c38
        v38 = asuint((255.0f * asfloat(v44))); // 8c40
        v40 = asuint(mad(asfloat(v42), 2.0f, -1.0f)); // 8c48
        v15 = uint(asfloat(v15)); // 8c50
        v23 = (v25 << (0x8u & 31u)) | v23; // 8c54
        v25 = uint(asfloat(v26)); // 8c5c
        v25 = (v25 << (0x10u & 31u)) | v23; // 8c60
        v23 = 0xfffu & v23; // 8c68
        v25 = (v25 >> 12u) & 0xfffu; // 8c70
        v23 = asuint(float(v23)); // 8c78
        v25 = asuint(float(v25)); // 8c7c
        v26 = asuint(mad(0.0004884005f, asfloat(v23), -1.0f)); // 8c80
        v25 = asuint(mad(0.0004884005f, asfloat(v25), -1.0f)); // 8c8c
        v23 = asuint((1.0f - abs(asfloat(v26)))); // 8c98
        vcc = (0.0f <= asfloat(v25)); // 8ca0
        v29 = asuint((asfloat(v23) - abs(asfloat(v25)))); // 8ca4
        v23 = asuint((asfloat(s78) * asfloat(v28))); // 8cac
        v28 = asuint(saturate((-asfloat(v29)))); // 8cb0
        v34 = asuint(mad(asfloat(v23), 2.0f, -1.0f)); // 8cb8
        v36 = vcc ? asuint((-asfloat(v28))) : v28; // 8cc0
        vcc = (0.0f <= asfloat(v26)); // 8cc8
        v34 = asuint((asfloat(s82) + asfloat(v34))); // 8ccc
        v25 = asuint((asfloat(v36) + asfloat(v25))); // 8cd0
        v28 = vcc ? asuint((-asfloat(v28))) : v28; // 8cd4
        v34 = asuint((asfloat(s11) * asfloat(v34))); // 8cdc
        v41 = asuint((asfloat(v28) + asfloat(v26))); // 8ce0
        v26 = asuint((asfloat(v25) * asfloat(v25))); // 8ce4
        v14 = asuint(mad(asfloat(s8), asfloat(v34), asfloat(v14))); // 8ce8
        v12 = asuint(mad(asfloat(s9), asfloat(v34), asfloat(v12))); // 8cec
        v13 = asuint(mad(asfloat(s10), asfloat(v34), asfloat(v13))); // 8cf0
        v28 = asuint(mad(asfloat(v42), asfloat(s0), -2.879521f)); // 8cf4
        v26 = asuint(mad(asfloat(v41), asfloat(v41), asfloat(v26))); // 8d00
        v14 = asuint(mad(asfloat(s12), asfloat(v18), asfloat(v14))); // 8d04
        v12 = asuint(mad(asfloat(s13), asfloat(v18), asfloat(v12))); // 8d08
        v34 = asuint((255.0f * asfloat(v43))); // 8d0c
        v13 = asuint(mad(asfloat(s14), asfloat(v18), asfloat(v13))); // 8d14
        v26 = asuint(mad(asfloat(v29), asfloat(v29), asfloat(v26))); // 8d18
        v37 = asuint((asfloat(s18) * asfloat(v14))); // 8d1c
        v36 = asuint((asfloat(s17) * asfloat(v14))); // 8d20
        v39 = asuint((asfloat(s16) * asfloat(v14))); // 8d24
        v18 = asuint((asfloat(v28) * abs(asfloat(v40)))); // 8d28
        v43 = asuint(rsqrt(asfloat(v26))); // 8d30
        v37 = asuint(mad(asfloat(s22), asfloat(v12), asfloat(v37))); // 8d34
        v36 = asuint(mad(asfloat(s21), asfloat(v12), asfloat(v36))); // 8d38
        v39 = asuint(mad(asfloat(s20), asfloat(v12), asfloat(v39))); // 8d3c
        v26 = uint(asfloat(v38)); // 8d40
        v38 = uint(asfloat(v34)); // 8d44
        v34 = 0x1fu & v15; // 8d48
        v15 = 0x7fffffffu & v24; // 8d50
        v28 = 0x0u; // 8d58
        v37 = asuint(mad(asfloat(s74), asfloat(v13), asfloat(v37))); // 8d5c
        v38 = (v26 << (0x8u & 31u)) | v38; // 8d60
        v36 = asuint(mad(asfloat(s73), asfloat(v13), asfloat(v36))); // 8d68
        v39 = asuint(mad(asfloat(s72), asfloat(v13), asfloat(v39))); // 8d6c
        v40 = asuint((asfloat(s89) * asfloat(v18))); // 8d70
        v26 = asuint(mul_leg(asfloat(v43), asfloat(v29))); // 8d74
        v25 = asuint(mul_leg(asfloat(v25), asfloat(v43))); // 8d78
        v24 = asuint(mul_leg(asfloat(v41), asfloat(v43))); // 8d7c
        m0 = true; // 8d80
        if (0x0u != v34)
        {
            v28 = 0x1u; // 8d8c
            m2 = true; // 8d90
            if (0x1u != v34)
            {
                v28 = 0x4u; // 8d9c
                m8 = true; // 8da0
                if (0x2u != v34)
                {
                    v28 = 0x2u; // 8dac
                    m10 = true; // 8db0
                    if (0x3u != v34)
                    {
                        v28 = 0x40u; // 8dbc
                        m12 = true; // 8dc0
                        if (0x4u != v34)
                        {
                            v28 = 0x10u; // 8dcc
                            m14 = true; // 8dd0
                            if (0x5u != v34)
                            {
                                v28 = 0x80u; // 8ddc
                                m16 = true; // 8de4
                                if (0x6u != v34)
                                {
                                    v28 = 0x8u; // 8df0
                                    m18 = true; // 8df4
                                    if (0x7u != v34)
                                    {
                                        v28 = 0x1000u; // 8e00
                                        m20 = true; // 8e08
                                        if (0x8u != v34)
                                        {
                                            v28 = 0x200u; // 8e14
                                            m22 = true; // 8e1c
                                            if (0x9u != v34)
                                            {
                                                v28 = 0x4000u; // 8e28
                                                m24 = true; // 8e30
                                                if (0xau != v34)
                                                {
                                                    v28 = 0x8000u; // 8e3c
                                                    m26 = true; // 8e44
                                                    if (0xbu != v34)
                                                    {
                                                        v28 = 0x18000u; // 8e50
                                                        m28 = true; // 8e58
                                                        if (0xcu != v34)
                                                        {
                                                            v28 = 0x40000u; // 8e64
                                                            m30 = true; // 8e6c
                                                            if (0x1cu != v34)
                                                            {
                                                                v28 = 0x2020u; // 8e78
                                                                m32 = true; // 8e80
                                                                if (0x1du != v34)
                                                                {
                                                                    v28 = 0x5u; // 8e8c
                                                                    m34 = true; // 8e90
                                                                    if (0xdu != v34)
                                                                    {
                                                                        v28 = 0x8001u; // 8e9c
                                                                        m36 = true; // 8ea4
                                                                        if (0xeu != v34)
                                                                        {
                                                                            v28 = 0x18001u; // 8eb0
                                                                            m38 = true; // 8eb8
                                                                            if (0xfu != v34)
                                                                            {
                                                                                v28 = 0x3u; // 8ec4
                                                                                m40 = true; // 8ec8
                                                                                if (0x10u != v34)
                                                                                {
                                                                                    v28 = 0x1001u; // 8ed4
                                                                                    m42 = true; // 8edc
                                                                                    if (0x11u != v34)
                                                                                    {
                                                                                        v28 = 0xcu; // 8ee8
                                                                                        m44 = true; // 8eec
                                                                                        if (0x12u != v34)
                                                                                        {
                                                                                            v28 = 0x2cu; // 8ef8
                                                                                            m46 = true; // 8efc
                                                                                            if (0x13u != v34)
                                                                                            {
                                                                                                v28 = 0xau; // 8f08
                                                                                                m52 = true; // 8f0c
                                                                                                if (0x14u != v34)
                                                                                                {
                                                                                                    v28 = 0x422u; // 8f18
                                                                                                    m54 = true; // 8f20
                                                                                                    if (0x15u != v34)
                                                                                                    {
                                                                                                        v28 = 0x622u; // 8f2c
                                                                                                        m62 = true; // 8f34
                                                                                                        if (0x16u != v34)
                                                                                                        {
                                                                                                            v28 = 0x240u; // 8f40
                                                                                                            m64 = true; // 8f48
                                                                                                            if (0x17u != v34)
                                                                                                            {
                                                                                                                v28 = 0x8040u; // 8f54
                                                                                                                m66 = true; // 8f5c
                                                                                                                if (0x18u != v34)
                                                                                                                {
                                                                                                                    v28 = 0x8200u; // 8f64
                                                                                                                    m68 = true; // 8f6c
                                                                                                                    if (0x19u != v34)
                                                                                                                    {
                                                                                                                        vcc = (0x1bu == v34); // 8f74
                                                                                                                        v18 = vcc ? 0x21010u : 0x0u; // 8f78
                                                                                                                        vcc = (0x1au != v34); // 8f84
                                                                                                                        v28 = vcc ? v18 : 0x21000u; // 8f88
                                                                                                                    }
                                                                                                                    else
                                                                                                                    {
                                                                                                                        vcc = false; // 8f74
                                                                                                                        vcc = false; // 8f84
                                                                                                                    }
                                                                                                                }
                                                                                                                else
                                                                                                                {
                                                                                                                    m68 = false; // 8f6c
                                                                                                                    vcc = false; // 8f74
                                                                                                                    vcc = false; // 8f84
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
        v18 = asuint(float(int(v30))); // 8f94
        v15 = asuint((asfloat(s91) - asfloat(v15))); // 8fa0
        v46 = v33; // 8fa8
        m24 = true; // 8fac
        vcc = (asfloat(s92) == asfloat(v18)); // 8fb0
        v18 = asuint(((asfloat(v18) + 0.5f) * 2.0f)); // 8fb4
        v15 = asuint((1.0f / asfloat(v15))); // 8fbc
        v29 = vcc ? 0xffffffffu : 0x1u; // 8fc0
        v18 = asuint(mad(asfloat(v18), asfloat(s78), -1.0f)); // 8fc8
        v41 = v29 + v30; // 8fd0
        vcc = (v29 != v17); // 8fd4
        v41 = med3_i(v41, 0x0u, s77); // 8fd8
        v17 = vcc ? 0xbf800000u : 0x3f800000u; // 8fe0
        v20 = asuint(tex(e_0_540).Load(int3(int2(v41, v20), 0)).x); // 8fec
        v41 = med3_i(v30, 0x0u, s77); // 8ff8
        v41 = asuint(tex(e_0_540).Load(int3(int2(v41, v19), 0)).x); // 9000
        v19 = asuint((asfloat(v21) + asfloat(v21))); // 9014
        v21 = asuint((float(int(v29)) * 2.0f)); // 9018
        v19 = asuint(mad((-asfloat(v19)), asfloat(s79), 1.0f)); // 9020
        v21 = asuint(mad(asfloat(v21), asfloat(s78), asfloat(v18))); // 9028
        v22 = asuint((asfloat(v19) - asfloat(v22))); // 9030
        v43 = asuint(mad(asfloat(s49), asfloat(v19), asfloat(s50))); // 9034
        v48 = asuint(mad(asfloat(s49), asfloat(v22), asfloat(s50))); // 903c
        v43 = asuint(mad(asfloat(s48), asfloat(v21), asfloat(v43))); // 9044
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 8u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 904c
        { uint4 t = buf(e_1_80).Load4(b_1_80 + 24u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 904c
        v48 = asuint(mad(asfloat(s48), asfloat(v18), asfloat(v48))); // 9054
        v49 = asuint(mad(asfloat(s11), asfloat(v22), asfloat(s12))); // 905c
        v22 = asuint(mad(asfloat(s14), asfloat(v22), asfloat(s15))); // 9064
        v44 = asuint(mad(asfloat(s11), asfloat(v19), asfloat(s12))); // 906c
        v47 = asuint(mad(asfloat(s14), asfloat(v19), asfloat(s15))); // 9074
        v49 = asuint(mad(asfloat(s10), asfloat(v18), asfloat(v49))); // 907c
        v22 = asuint(mad(asfloat(s13), asfloat(v18), asfloat(v22))); // 9080
        v44 = asuint(mad(asfloat(s10), asfloat(v21), asfloat(v44))); // 9084
        v47 = asuint(mad(asfloat(s13), asfloat(v21), asfloat(v47))); // 9088
        v18 = asuint((asfloat(s91) - abs(asfloat(v20)))); // 9090
        v19 = asuint((1.0f / asfloat(v18))); // 9098
        v41 = asuint((asfloat(s91) - abs(asfloat(v41)))); // 90a0
        v18 = asuint(mul_leg(asfloat(s8), asfloat(v15))); // 90a8
        v41 = asuint((1.0f / asfloat(v41))); // 90ac
        v21 = asuint((asfloat(v18) * asfloat(v14))); // 90b0
        v20 = asuint((asfloat(v18) * asfloat(v13))); // 90b4
        v15 = asuint(mul_leg(asfloat(s8), asfloat(v19))); // 90b8
        v19 = asuint((asfloat(v18) * asfloat(v12))); // 90bc
        v44 = asuint(mad(asfloat(v44), asfloat(v15), (-asfloat(v21)))); // 90c0
        v41 = asuint(mul_leg(asfloat(s8), asfloat(v41))); // 90c8
        v47 = asuint(mad(asfloat(v47), asfloat(v15), (-asfloat(v19)))); // 90cc
        v15 = asuint(mad(asfloat(v43), asfloat(v15), (-asfloat(v20)))); // 90d4
        v43 = asuint(mad(asfloat(v48), asfloat(v41), (-asfloat(v20)))); // 90dc
        v48 = asuint(mad(asfloat(v49), asfloat(v41), (-asfloat(v21)))); // 90e4
        v22 = asuint(mad(asfloat(v22), asfloat(v41), (-asfloat(v19)))); // 90ec
        v41 = asuint((asfloat(v43) * asfloat(v47))); // 90f4
        v41 = asuint(mad(asfloat(v22), asfloat(v15), (-asfloat(v41)))); // 90f8
        v15 = asuint((asfloat(v48) * asfloat(v15))); // 9100
        v22 = asuint((asfloat(v22) * asfloat(v44))); // 9104
        v15 = asuint(mad(asfloat(v43), asfloat(v44), (-asfloat(v15)))); // 9108
        v22 = asuint(mad(asfloat(v48), asfloat(v47), (-asfloat(v22)))); // 9110
        v44 = 0x80u & v28; // 9118
        v43 = asuint((asfloat(v15) * asfloat(v15))); // 9120
        v43 = asuint(mad(asfloat(v41), asfloat(v41), asfloat(v43))); // 9124
        v43 = asuint(mad(asfloat(v22), asfloat(v22), asfloat(v43))); // 9128
        v43 = asuint(rsqrt(asfloat(v43))); // 912c
        v17 = asuint(mul_leg(asfloat(v43), asfloat(v17))); // 9130
        v15 = asuint((asfloat(v17) * asfloat(v15))); // 9134
        v29 = asuint((asfloat(v17) * asfloat(v41))); // 9138
        v17 = asuint((asfloat(v17) * asfloat(v22))); // 913c
        v41 = asuint((asfloat(v15) * asfloat(v15))); // 9140
        v41 = asuint(mad(asfloat(v29), asfloat(v29), asfloat(v41))); // 9144
        v41 = asuint(mad(asfloat(v17), asfloat(v17), asfloat(v41))); // 9148
        v43 = asuint(rsqrt(asfloat(v41))); // 914c
        v41 = asuint((1.0f - asfloat(v45))); // 9150
        v22 = asuint(mul_leg(asfloat(v29), asfloat(v43))); // 9154
        v29 = asuint(mul_leg(asfloat(v15), asfloat(v43))); // 9158
        v17 = asuint(mul_leg(asfloat(v17), asfloat(v43))); // 915c
        if (0x0u == v44)
        {
            v15 = 0x2400u & v28; // 9168
            m26 = true; // 9170
            if (0x0u == v15)
            {
                v15 = 0x5u & v28; // 917c
                v31 = 0x0u; // 9180
                m8 = true; // 9184
                if (0x5u != v15)
                {
                    v15 = 0x8001u & v28; // 9190
                    v31 = 0x3u & v28; // 9198
                    v32 = 0x1001u & v28; // 919c
                    m2 = (0x8001u == v15); // 91a4
                    vcc = (0x3u == v31); // 91b0
                    m0 = (0x1001u == v32); // 91b4
                    v31 = 0x0u; // 91c0
                    m2 = (m2 || vcc); // 91c4
                    m0 = (m0 || m2); // 91c8
                    m0 = !m0; // 91cc
                    m2 = true; // 91d0
                    if (m0)
                    {
                        v15 = 0xcu & v28; // 91d8
                        m10 = true; // 91dc
                        if (0xcu == v15)
                        {
                            v15 = 0x10u | v28; // 91e4
                            vcc = (0.0f < asfloat(v33)); // 91e8
                            v15 = vcc ? v15 : v28; // 91ec
                        }
                        else
                        {
                            vcc = false; // 91e8
                            v15 = 0xau & v28; // 91f8
                            m12 = true; // 91fc
                            if (0xau == v15)
                            {
                                v15 = 0x10u | v28; // 9204
                                vcc = (0.0f < asfloat(v33)); // 9208
                                v15 = vcc ? v15 : v28; // 920c
                            }
                            else
                            {
                                vcc = false; // 9208
                                v31 = 0x8040u & v28; // 9218
                                v15 = 0x0u; // 9220
                                m14 = true; // 9224
                                if (0x8040u != v31)
                                {
                                    v15 = 0x1000u & v28; // 9234
                                    m16 = true; // 923c
                                    if (0x0u == v15)
                                    {
                                        v15 = 0x10u & v28; // 9248
                                        m18 = true; // 924c
                                        if (0x0u == v15)
                                        {
                                            v32 = 0x4201u & v28; // 9258
                                            v15 = 0x0u; // 9260
                                            v31 = v28; // 9264
                                            m20 = true; // 9268
                                            if (0x0u == v32)
                                            {
                                                vcc = (0x0u != v28); // 9270
                                                m0 = (0.0f < asfloat(v33)); // 9274
                                                v31 = 0x10u | v28; // 927c
                                                vcc = (m0 && vcc); // 9280
                                                v15 = vcc ? v33 : 0x0u; // 9284
                                                v31 = vcc ? v31 : v28; // 9288
                                            }
                                            else
                                            {
                                                vcc = false; // 9270
                                                m0 = false; // 9274
                                                vcc = false; // 9280
                                            }
                                        }
                                        else
                                        {
                                            m0 = true; // 9298
                                            if (0x1bu == v34)
                                            {
                                                v15 = asuint((255.0f * asfloat(v33))); // 92a0
                                                v15 = uint(asfloat(v15)); // 92a8
                                                v15 = (v15 >> 4u) & 0xfu; // 92ac
                                                v15 = asuint(float(v15 & 0xffu)); // 92b4
                                                v46 = asuint((0.06666667f * asfloat(v15))); // 92b8
                                            }
                                            v15 = v46; // 92c4
                                            v31 = v28; // 92c8
                                        }
                                    }
                                    else
                                    {
                                        v31 = 0x20010u & v28; // 92d8
                                        v15 = 0x0u; // 92e0
                                        m0 = true; // 92e4
                                        if (0x20010u == v31)
                                        {
                                            v15 = asuint((255.0f * asfloat(v33))); // 92f0
                                            v15 = uint(asfloat(v15)); // 92f8
                                            v15 = (v15 >> 4u) & 0xfu; // 92fc
                                            v15 = asuint(float(v15 & 0xffu)); // 9304
                                            v15 = asuint((0.06666667f * asfloat(v15))); // 9308
                                        }
                                        v31 = v28; // 9314
                                    }
                                    v28 = v31; // 931c
                                }
                                v46 = v15; // 9324
                                v15 = v28; // 9328
                            }
                        }
                        v31 = v46; // 9330
                        v28 = v15; // 9334
                    }
                }
            }
            else
            {
                v15 = asuint(float(v5)); // 935c
                v33 = asuint(float(v30)); // 9360
                v54 = 0x2000u & v28; // 9364
                v33 = asuint(mad(asfloat(s76), asfloat(v15), asfloat(v33))); // 936c
                v15 = uint(asfloat(v33)); // 9370
                v33 = v15 >> (0x5u & 31u); // 9374
                v15 = 0x1u << (v15 & 31u); // 9378
                { float4 t = tex(e_0_480).Load(int3(int2(v30, v5), 0)); v43 = asuint(t.x); v44 = asuint(t.y); v45 = asuint(t.z); v46 = asuint(t.w); } // 9384
                m16 = true; // 9394
                v51 = typed(e_0_a0, v33); // 9398
                { float4 t = tex(e_0_740).Load(int3(int2(v30, v5), 0)); v47 = asuint(t.x); v48 = asuint(t.y); v49 = asuint(t.z); v50 = asuint(t.w); } // 93a0
                v33 = asuint((255.0f * asfloat(v43))); // 93b0
                v43 = asuint((255.0f * asfloat(v44))); // 93b8
                v44 = asuint((255.0f * asfloat(v45))); // 93c0
                v15 = v15 & v51; // 93cc
                v33 = uint(asfloat(v33)); // 93d0
                v43 = uint(asfloat(v43)); // 93d4
                v44 = uint(asfloat(v44)); // 93d8
                v33 = (v43 << (0x8u & 31u)) | v33; // 93dc
                v43 = (v44 << (0x10u & 31u)) | v33; // 93e4
                v33 = 0xfffu & v33; // 93ec
                v43 = (v43 >> 12u) & 0xfffu; // 93f4
                v33 = asuint(float(v33)); // 93fc
                v43 = asuint(float(v43)); // 9400
                v33 = asuint(mad(0.0004884005f, asfloat(v33), -1.0f)); // 9404
                v43 = asuint(mad(0.0004884005f, asfloat(v43), -1.0f)); // 9410
                v44 = asuint((1.0f - abs(asfloat(v33)))); // 941c
                vcc = (0.0f <= asfloat(v43)); // 9424
                v44 = asuint((asfloat(v44) - abs(asfloat(v43)))); // 9428
                v45 = asuint(saturate((-asfloat(v44)))); // 9430
                v52 = vcc ? asuint((-asfloat(v45))) : v45; // 9438
                vcc = (0.0f <= asfloat(v33)); // 9440
                v52 = asuint((asfloat(v52) + asfloat(v43))); // 9444
                v45 = vcc ? asuint((-asfloat(v45))) : v45; // 9448
                v43 = asuint((asfloat(v52) * asfloat(v52))); // 9450
                v33 = asuint((asfloat(v45) + asfloat(v33))); // 9454
                v43 = asuint(mad(asfloat(v33), asfloat(v33), asfloat(v43))); // 9458
                v43 = asuint(mad(asfloat(v44), asfloat(v44), asfloat(v43))); // 945c
                v53 = asuint(rsqrt(asfloat(v43))); // 9460
                v43 = asuint((1.0f - asfloat(v46))); // 9464
                v33 = asuint(mul_leg(asfloat(v33), asfloat(v53))); // 9468
                v45 = asuint(mul_leg(asfloat(v52), asfloat(v53))); // 946c
                v44 = asuint(mul_leg(asfloat(v53), asfloat(v44))); // 9470
                if (0x0u == v54)
                {
                    v46 = v28 >> (0xau & 31u); // 947c
                    v51 = 0x0u; // 9480
                    m18 = true; // 9484
                    v50 = 0x1u & v46; // 948c
                    v46 = 0x0u; // 9490
                    if (0x1u == v50)
                    {
                        v40 = asuint((255.0f * asfloat(v42))); // 949c
                        v42 = asuint((255.0f * asfloat(v48))); // 94a4
                        v50 = 0x0u; // 94ac
                        v52 = 0x3f800000u; // 94b0
                        v57 = v24; // 94b4
                        v46 = uint(asfloat(v40)); // 94b8
                        v40 = asuint((255.0f * asfloat(v47))); // 94bc
                        v47 = uint(asfloat(v42)); // 94c4
                        v58 = v25; // 94c8
                        v59 = v26; // 94cc
                        v46 = (v46 >> 6u) & 0x1u; // 94d0
                        v40 = uint(asfloat(v40)); // 94d8
                        v42 = v47 << (0x8u & 31u); // 94dc
                        v51 = v50; // 94e0
                        v53 = v50; // 94e4
                        v48 = v50; // 94e8
                        v54 = v50; // 94ec
                        v42 = (v42 & 0x700u) | v40; // 94f0
                        v40 = 0x8u & v47; // 94fc
                        v47 = v52; // 9500
                        v56 = v52; // 9504
                        v55 = v50; // 9508
                        m20 = true; // 950c
                        vcc = (0x0u == v40); // 9510
                        v40 = vcc ? v49 : 0x0u; // 9514
                        if (0x7ffu != v42)
                        {
                            v57 = v24; // 952c
                            v58 = v25; // 9530
                            v59 = v26; // 9534
                            m22 = true; // 9538
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v42 * 32u + 0u)); v54 = t.x; v55 = t.y; v56 = t.z; } // 9540
                            { uint3 t = buf(e_0_1e0).Load3(at(b_0_1e0, v42 * 32u + 12u)); v50 = t.x; v51 = t.y; v52 = t.z; } // 9548
                            v47 = asuint((asfloat(v55) * asfloat(v51))); // 9554
                            v47 = asuint(mad(asfloat(v54), asfloat(v50), asfloat(v47))); // 9558
                            v47 = asuint(mad(asfloat(v56), asfloat(v52), asfloat(v47))); // 955c
                            v48 = asuint(mad(asfloat(v51), (-asfloat(v47)), asfloat(v55))); // 9560
                            v60 = asuint(mad(asfloat(v50), (-asfloat(v47)), asfloat(v54))); // 9568
                            v61 = asuint(mad(asfloat(v52), (-asfloat(v47)), asfloat(v56))); // 9570
                            v53 = asuint((asfloat(v48) * asfloat(v48))); // 9578
                            v53 = asuint(mad(asfloat(v60), asfloat(v60), asfloat(v53))); // 957c
                            v53 = asuint(mad(asfloat(v61), asfloat(v61), asfloat(v53))); // 9580
                            v62 = asuint(rsqrt(asfloat(v53))); // 9584
                            v53 = asuint(mul_leg(asfloat(v48), asfloat(v62))); // 9588
                            v48 = asuint(mul_leg(asfloat(v61), asfloat(v62))); // 958c
                            v61 = asuint((asfloat(v52) * asfloat(v54))); // 9590
                            v47 = asuint(mul_leg(asfloat(v60), asfloat(v62))); // 9594
                            v60 = asuint((asfloat(v51) * asfloat(v56))); // 9598
                            v56 = asuint(mad(asfloat(v50), asfloat(v56), (-asfloat(v61)))); // 959c
                            v60 = asuint(mad(asfloat(v52), asfloat(v55), (-asfloat(v60)))); // 95a4
                            v55 = asuint((asfloat(v50) * asfloat(v55))); // 95ac
                            v61 = asuint((asfloat(v56) * asfloat(v56))); // 95b0
                            v55 = asuint(mad(asfloat(v51), asfloat(v54), (-asfloat(v55)))); // 95b4
                            v61 = asuint(mad(asfloat(v60), asfloat(v60), asfloat(v61))); // 95bc
                            v61 = asuint(mad(asfloat(v55), asfloat(v55), asfloat(v61))); // 95c0
                            v61 = asuint(rsqrt(asfloat(v61))); // 95c4
                            v54 = asuint(mul_leg(asfloat(v60), asfloat(v61))); // 95c8
                            v56 = asuint(mul_leg(asfloat(v56), asfloat(v61))); // 95cc
                            v55 = asuint(mul_leg(asfloat(v55), asfloat(v61))); // 95d0
                            if (1.0f > asfloat(v49))
                            {
                                v49 = asuint((1.0f - asfloat(v49))); // 95e4
                                { uint2 t = buf(e_0_840).Load2(b_0_840 + 56u); s28 = t.x; s29 = t.y; } // 95ec
                                s0 = 0x0u; // 95fc
                                s1 = 0xc00000u; // 9600
                                s2 = 0x18500000u; // 9608
                                s3 = 0x0u; // 9610
                                v57 = asuint((asfloat(s29) * asfloat(v31))); // 9618
                                v58 = asuint((asfloat(s29) * asfloat(v32))); // 961c
                                { float4 t = tex(e_0_2c0).SampleLevel(samp_0, float2(asfloat(v57), asfloat(v58)), 0.0f); v57 = asuint(t.x); v58 = asuint(t.y); } // 9620
                                v58 = asuint(mad(asfloat(v58), 2.0f, -1.0f)); // 9630
                                v57 = asuint(mad(asfloat(v57), 2.0f, -1.0f)); // 9638
                                v58 = asuint((asfloat(s28) * asfloat(v58))); // 9640
                                v57 = asuint((asfloat(s28) * asfloat(v57))); // 9644
                                v59 = asuint((asfloat(v58) * asfloat(v56))); // 9648
                                v60 = asuint((asfloat(v58) * asfloat(v54))); // 964c
                                v58 = asuint((asfloat(v58) * asfloat(v55))); // 9650
                                v59 = asuint(mad(asfloat(v57), asfloat(v53), asfloat(v59))); // 9654
                                v60 = asuint(mad(asfloat(v57), asfloat(v47), asfloat(v60))); // 9658
                                v58 = asuint(mad(asfloat(v57), asfloat(v48), asfloat(v58))); // 965c
                                v59 = asuint(mad(asfloat(v59), asfloat(v49), asfloat(v25))); // 9660
                                v57 = asuint(mad(asfloat(v60), asfloat(v49), asfloat(v24))); // 9668
                                v49 = asuint(mad(asfloat(v58), asfloat(v49), asfloat(v26))); // 9670
                                v60 = asuint((asfloat(v59) * asfloat(v59))); // 9678
                                v60 = asuint(mad(asfloat(v57), asfloat(v57), asfloat(v60))); // 967c
                                v60 = asuint(mad(asfloat(v49), asfloat(v49), asfloat(v60))); // 9680
                                v60 = asuint(rsqrt(asfloat(v60))); // 9684
                                v58 = asuint(mul_leg(asfloat(v59), asfloat(v60))); // 9688
                                v57 = asuint(mul_leg(asfloat(v57), asfloat(v60))); // 968c
                                v59 = asuint(mul_leg(asfloat(v49), asfloat(v60))); // 9690
                            }
                        }
                        v45 = asuint((asfloat(v45) - asfloat(v58))); // 9698
                        v33 = asuint((asfloat(v33) - asfloat(v57))); // 969c
                        v44 = asuint((asfloat(v44) - asfloat(v59))); // 96a0
                        m0 = (0x7ffu != v42); // 96a4
                        vcc = (0.019607844f < asfloat(v40)); // 96b0
                        v58 = asuint(mad(asfloat(v45), asfloat(v43), asfloat(v58))); // 96b8
                        v57 = asuint(mad(asfloat(v33), asfloat(v43), asfloat(v57))); // 96bc
                        v59 = asuint(mad(asfloat(v44), asfloat(v43), asfloat(v59))); // 96c0
                        v42 = 0x1u | v28; // 96c4
                        m0 = (vcc && m0); // 96c8
                        v33 = asuint((asfloat(v58) * asfloat(v58))); // 96cc
                        v33 = asuint(mad(asfloat(v57), asfloat(v57), asfloat(v33))); // 96d0
                        v33 = asuint(mad(asfloat(v59), asfloat(v59), asfloat(v33))); // 96d4
                        v44 = asuint(rsqrt(asfloat(v33))); // 96d8
                        v33 = asuint(mul_leg(asfloat(v44), asfloat(v57))); // 96dc
                        v45 = asuint(mul_leg(asfloat(v44), asfloat(v58))); // 96e0
                        v44 = asuint(mul_leg(asfloat(v44), asfloat(v59))); // 96e4
                        m8 = true; // 96e8
                        if (m0)
                        {
                            v32 = asuint(mad(asfloat(v32), 2.0f, -1.0f)); // 96f8
                            v31 = asuint(mad(asfloat(v31), 2.0f, -1.0f)); // 9700
                            v41 = asuint((asfloat(v32) * asfloat(v32))); // 9708
                            v42 = asuint((asfloat(v53) * asfloat(v31))); // 970c
                            v47 = asuint((asfloat(v47) * asfloat(v31))); // 9710
                            v41 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v41))); // 9714
                            v42 = asuint(mad(asfloat(v56), asfloat(v32), asfloat(v42))); // 9718
                            v31 = asuint((asfloat(v48) * asfloat(v31))); // 971c
                            v47 = asuint(mad(asfloat(v54), asfloat(v32), asfloat(v47))); // 9720
                            v41 = asuint(sqrt(asfloat(v41))); // 9724
                            v48 = asuint((asfloat(v42) * asfloat(v42))); // 9728
                            v31 = asuint(mad(asfloat(v55), asfloat(v32), asfloat(v31))); // 972c
                            s10 = buf(e_0_840).Load(b_0_840 + 64u); // 9734
                            { uint4 t = buf(e_0_840).Load4(b_0_840 + 80u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 973c
                            v48 = asuint(mad(asfloat(v47), asfloat(v47), asfloat(v48))); // 9744
                            v48 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v48))); // 9748
                            v32 = asuint(saturate((asfloat(s0) * asfloat(v41)))); // 9750
                            v41 = asuint(rsqrt(asfloat(v48))); // 9758
                            v32 = asuint(log2(asfloat(v32))); // 975c
                            v42 = asuint(mad((-asfloat(v42)), asfloat(v41), (-asfloat(v51)))); // 9760
                            v47 = asuint(mad((-asfloat(v47)), asfloat(v41), (-asfloat(v50)))); // 9768
                            v31 = asuint(mad((-asfloat(v31)), asfloat(v41), (-asfloat(v52)))); // 9770
                            v32 = asuint(mul_leg(asfloat(s2), asfloat(v32))); // 9778
                            v48 = asuint((asfloat(s1) * asfloat(v42))); // 977c
                            v51 = asuint(mad(asfloat(s1), asfloat(v42), asfloat(v51))); // 9780
                            v41 = asuint((asfloat(s1) * asfloat(v47))); // 9784
                            v50 = asuint(mad(asfloat(s1), asfloat(v47), asfloat(v50))); // 9788
                            v32 = asuint(exp2(asfloat(v32))); // 978c
                            v42 = asuint((asfloat(s1) * asfloat(v31))); // 9790
                            v52 = asuint(mad(asfloat(s1), asfloat(v31), asfloat(v52))); // 9794
                            v51 = asuint(mad((-asfloat(v32)), asfloat(v48), asfloat(v51))); // 9798
                            v50 = asuint(mad((-asfloat(v32)), asfloat(v41), asfloat(v50))); // 97a0
                            v52 = asuint(mad((-asfloat(v32)), asfloat(v42), asfloat(v52))); // 97a8
                            v42 = 0x805u | v28; // 97b0
                            v31 = asuint((asfloat(v51) * asfloat(v51))); // 97b8
                            v31 = asuint(mad(asfloat(v50), asfloat(v50), asfloat(v31))); // 97bc
                            v31 = asuint(mad(asfloat(v52), asfloat(v52), asfloat(v31))); // 97c0
                            v31 = asuint(rsqrt(asfloat(v31))); // 97c4
                            v32 = asuint(mad(asfloat(v51), asfloat(v31), (-asfloat(v25)))); // 97c8
                            v41 = asuint(mad(asfloat(v50), asfloat(v31), (-asfloat(v24)))); // 97d0
                            v31 = asuint(mad(asfloat(v52), asfloat(v31), (-asfloat(v26)))); // 97d8
                            v25 = asuint(mad(asfloat(v32), asfloat(v40), asfloat(v25))); // 97e0
                            v24 = asuint(mad(asfloat(v41), asfloat(v40), asfloat(v24))); // 97e4
                            v26 = asuint(mad(asfloat(v31), asfloat(v40), asfloat(v26))); // 97e8
                            v41 = s10; // 97ec
                            v32 = asuint((asfloat(v25) * asfloat(v25))); // 97f0
                            v32 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v32))); // 97f4
                            v32 = asuint(mad(asfloat(v26), asfloat(v26), asfloat(v32))); // 97f8
                            v31 = asuint(rsqrt(asfloat(v32))); // 97fc
                            v24 = asuint(mul_leg(asfloat(v24), asfloat(v31))); // 9800
                            v25 = asuint(mul_leg(asfloat(v25), asfloat(v31))); // 9804
                            v26 = asuint(mul_leg(asfloat(v26), asfloat(v31))); // 9808
                        }
                        v51 = v43; // 9810
                        v28 = v42; // 9814
                        v40 = 0x0u; // 9818
                    }
                    v31 = 0x0u; // 9820
                }
                else
                {
                    v31 = asuint((255.0f * asfloat(v47))); // 9830
                    vcc = (0x0u != v15); // 9838
                    v28 = 0x10u | v28; // 983c
                    v46 = 0x0u; // 9840
                    m0 = true; // 9844
                    v32 = uint(asfloat(v31)); // 9848
                    v31 = vcc ? v43 : 0x0u; // 984c
                    v32 = (v32 & 0x80u) | v15; // 9850
                    if (0x0u != v32)
                    {
                        v32 = asuint((255.0f * asfloat(v42))); // 9860
                        v32 = uint(asfloat(v32)); // 9868
                        v46 = (v32 >> 6u) & 0x1u; // 986c
                    }
                    v51 = 0x0u; // 9878
                    m0 = true; // 987c
                    if (vcc)
                    {
                        v32 = asuint((asfloat(v45) - asfloat(v25))); // 9884
                        v33 = asuint((asfloat(v33) - asfloat(v24))); // 9888
                        v40 = asuint((asfloat(v44) - asfloat(v26))); // 988c
                        v51 = v43; // 9890
                        v32 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v25))); // 9894
                        v33 = asuint(mad(asfloat(v31), asfloat(v33), asfloat(v24))); // 989c
                        v31 = asuint(mad(asfloat(v31), asfloat(v40), asfloat(v26))); // 98a4
                        v42 = asuint((asfloat(v32) * asfloat(v32))); // 98ac
                        v42 = asuint(mad(asfloat(v33), asfloat(v33), asfloat(v42))); // 98b0
                        v42 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v42))); // 98b4
                        v40 = asuint(rsqrt(asfloat(v42))); // 98b8
                        v33 = asuint(mul_leg(asfloat(v40), asfloat(v33))); // 98bc
                        v45 = asuint(mul_leg(asfloat(v40), asfloat(v32))); // 98c0
                        v44 = asuint(mul_leg(asfloat(v40), asfloat(v31))); // 98c4
                    }
                    v40 = 0x0u; // 98cc
                    v31 = v50; // 98d0
                }
                v15 = (v28 & 0x400u) | v15; // 98d8
                m0 = (0x0u != v46); // 98e4
                vcc = (0x0u != v15); // 98ec
                m0 = (vcc && m0); // 98f0
                cnd = m0; // 98f4
                m0 = true; // 98f4
                if (cnd)
                {
                    v15 = asuint((asfloat(v45) - asfloat(v25))); // 98fc
                    v32 = asuint((asfloat(v33) - asfloat(v24))); // 9900
                    v25 = asuint(mad(asfloat(v51), asfloat(v15), asfloat(v25))); // 9904
                    v15 = asuint((asfloat(v44) - asfloat(v26))); // 9908
                    v24 = asuint(mad(asfloat(v51), asfloat(v32), asfloat(v24))); // 990c
                    v32 = asuint((asfloat(v25) * asfloat(v25))); // 9910
                    v26 = asuint(mad(asfloat(v51), asfloat(v15), asfloat(v26))); // 9914
                    v32 = asuint(mad(asfloat(v24), asfloat(v24), asfloat(v32))); // 9918
                    v32 = asuint(mad(asfloat(v26), asfloat(v26), asfloat(v32))); // 991c
                    v15 = asuint(rsqrt(asfloat(v32))); // 9920
                    v24 = asuint(mul_leg(asfloat(v15), asfloat(v24))); // 9924
                    v25 = asuint(mul_leg(asfloat(v15), asfloat(v25))); // 9928
                    v26 = asuint(mul_leg(asfloat(v15), asfloat(v26))); // 992c
                }
            }
            v46 = v31; // 9934
        }
        v31 = 0x7u & v27; // 993c
        v15 = 0x0u; // 9940
        m62 = true; // 9944
        g14t = (0x7u != v31);
    }
    if (g14t)
    {
        v15 = 0x490u & v28; // 9950
        m64 = true; // 9958
        g15t = (0x0u == v15);
        g15f = !((0x0u == v15));
    }
    if (g15t)
    {
        v15 = 0x0u; // 996c
        m66 = true; // 9970
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 9978
        v32 = asuint((asfloat(s1) * asfloat(v25))); // 9984
        v32 = asuint(mad(asfloat(v24), (-asfloat(s0)), (-asfloat(v32)))); // 9988
        v32 = asuint(mad((-asfloat(v26)), asfloat(s2), asfloat(v32))); // 9990
        v32 = asuint((0.01f + asfloat(v32))); // 9998
        g16t = (0.0f <= asfloat(v32));
    }
    if (g16t)
    {
        v32 = v28 >> (0x6u & 31u); // 99b0
        vcc = (0.0f == asfloat(v41)); // 99cc
        v32 = 0x1u & v32; // 99d0
        v15 = 0x3f800000u; // 99d4
        m0 = (0x1u == v32); // 99dc
        vcc = (vcc && m0); // 99e4
        v32 = asuint(tex(e_0_4a0).Load(int3(int2(v30, v5), 0)).x); // 99ec
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // 99f8
        s28 = buf(e_1_120).Load(b_1_120 + 280u); // 9a00
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9a0c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9a0c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9a0c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9a0c
        s3 = s28 >> 0x1u; // 9a18
        s3 = 0x1u & s3; // 9a1c
        scc = s3 != 0u; // 9a1c
        scc = s3 == 0x1u; // 9a20
        m68 = scc; // 9a24
        v32 = asuint((asfloat(s91) - asfloat(v32))); // 9a2c
        v32 = asuint((1.0f / asfloat(v32))); // 9a30
        v32 = asuint(mul_leg(asfloat(s2), asfloat(v32))); // 9a34
        v33 = vcc ? v32 : v18; // 9a38
        vcc = !m58; // 9a3c
        v45 = asuint(mad(asfloat(v33), asfloat(v14), asfloat(s20))); // 9a40
        v48 = asuint(mad(asfloat(v33), asfloat(v12), asfloat(s21))); // 9a48
        v49 = asuint(mad(asfloat(v33), asfloat(v13), asfloat(s22))); // 9a50
        if (vcc)
        {
            v43 = 0x0u; // 9a6c
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // 9a74
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9a7c
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9a7c
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // 9a84
            v15 = asuint((asfloat(s8) * asfloat(v45))); // 9a90
            v41 = asuint((asfloat(s12) * asfloat(v45))); // 9a94
            v42 = asuint((asfloat(s0) * asfloat(v45))); // 9a98
            v15 = asuint(mad(asfloat(s9), asfloat(v48), asfloat(v15))); // 9a9c
            v41 = asuint(mad(asfloat(s13), asfloat(v48), asfloat(v41))); // 9aa0
            v42 = asuint(mad(asfloat(s1), asfloat(v48), asfloat(v42))); // 9aa4
            v15 = asuint(mad(asfloat(s10), asfloat(v49), asfloat(v15))); // 9aa8
            v41 = asuint(mad(asfloat(s14), asfloat(v49), asfloat(v41))); // 9aac
            v42 = asuint(mad(asfloat(s2), asfloat(v49), asfloat(v42))); // 9ab0
            v32 = asuint((asfloat(s11) + asfloat(v15))); // 9ab4
            v44 = asuint((asfloat(s15) + asfloat(v41))); // 9ab8
            v15 = asuint((asfloat(s3) + asfloat(v42))); // 9abc
            v42 = v43; // 9ac0
            v41 = asuint(mad(asfloat(v32), 2.0f, -1.0f)); // 9ac4
            v47 = asuint(mad(asfloat(v44), 2.0f, -1.0f)); // 9acc
            m0 = (abs(asfloat(v41)) <= 1.0f); // 9ad8
            m2 = (abs(asfloat(v47)) <= 1.0f); // 9ae0
            v50 = 0x7fffffffu & v41; // 9ae8
            v51 = 0x7fffffffu & v47; // 9af0
            v47 = 0x3f800000u; // 9af8
            v41 = v43; // 9afc
            m0 = (m0 && m2); // 9b00
            m18 = true; // 9b04
            if (m0)
            {
                v41 = 0x3f800000u; // 9b14
                s0 = 0x92u; // 9b18
                s1 = 0xc00000u; // 9b1c
                s2 = 0x14500000u; // 9b24
                s3 = 0x0u; // 9b2c
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v32), asfloat(v44)), asfloat(v41)); v41 = asuint(t.x); v42 = asuint(t.y); v43 = asuint(t.z); } // 9b34
                v32 = asuint(max(asfloat(v50), asfloat(v51))); // 9b40
                v32 = asuint((-0.9f + asfloat(v32))); // 9b44
                v47 = asuint(saturate((10.0f * asfloat(v32)))); // 9b4c
            }
            v15 = asuint(mad(asfloat(v42), asfloat(v15), (-asfloat(v41)))); // 9b60
            v15 = asuint(max(0.0f, asfloat(v15))); // 9b68
            v15 = asuint(min(asfloat(v43), asfloat(v15))); // 9b6c
            v15 = asuint((-1.442695f * asfloat(v15))); // 9b70
            v15 = asuint(exp2(asfloat(v15))); // 9b78
            v15 = asuint(saturate((asfloat(v15) + asfloat(s17)))); // 9b7c
            v32 = asuint((asfloat(s16) - asfloat(v15))); // 9b84
            v15 = asuint(mad(asfloat(v32), asfloat(v47), asfloat(v15))); // 9b88
        }
        v42 = uint(int(asfloat(v35))); // 9b94
        v47 = uint(int(asfloat(v6))); // 9b98
        v51 = 0x0u; // 9b9c
        s77 = s28 & 0x2u; // 9ba8
        scc = s77 != 0u; // 9ba8
        v41 = 0x3fu & v42; // 9bac
        v35 = 0x3fu & v47; // 9bb0
        vcc = (0x0u == v31); // 9bb4
        v50 = asuint((asfloat(v33) * asfloat(v39))); // 9bb8
        v39 = asuint((asfloat(v33) * asfloat(v36))); // 9bbc
        v37 = asuint((asfloat(v33) * asfloat(v37))); // 9bc0
        v32 = asuint(tex_array(e_0_5e0).Load(int4(int3(v41, v35, v51), 0)).x); // 9bc8
        s8 = s88 & 0x3fu; // 9bd8
        scc = s8 != 0u; // 9bd8
        v43 = asuint(float(s8 & 0xffu)); // 9bdc
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s70 = t.x; s71 = t.y; } // 9be0
        s0 = buf(e_1_e0).Load(b_1_e0 + 452u); // 9be8
        v67 = asuint((0.618034f * asfloat(v43))); // 9bf0
        scc = s0 != 0x0u; // 9bfc
        m0 = (0.0f < asfloat(v46)); // 9c00
        v46 = v51; // 9c08
        m78 = scc; // 9c0c
        scc = s70 != 0x0u; // 9c10
        m72 = scc; // 9c14
        m2 = (vcc && m0); // 9c18
        v32 = asuint(mad(0.618034f, asfloat(v43), asfloat(v32))); // 9c20
        v32 = asuint(fract(asfloat(v32))); // 9c28
        v44 = asuint(trunc(asfloat(v32))); // 9c2c
        v44 = asuint((asfloat(v32) - asfloat(v44))); // 9c30
        v43 = asuint(sin_turns(asfloat(v44))); // 9c34
        v44 = asuint(cos_turns(asfloat(v44))); // 9c38
        cnd = m2; // 9c3c
        m2 = true; // 9c3c
        if (cnd)
        {
            v36 = buf(e_0_260).Load(at(b_0_260, v38 * 48u + 12u)); // 9c58
            v36 = v36 >> (0x10u & 31u); // 9c64
            v36 = buf(e_0_60).Load(at(b_0_60, v36 * 32u + 24u)); // 9c68
            v38 = 0x300000u & v36; // 9c74
            v51 = (v36 >> 20u) & 0x1u; // 9c7c
            vcc = (0x200000u == v38); // 9c84
            v46 = vcc ? 0x1u : 0x0u; // 9c8c
        }
        v38 = 0x0u; // 9ca0
        m2 = (0x0u != v51); // 9ca4
        v51 = v38; // 9cac
        v36 = v38; // 9cb0
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // 9cb8
        scc = s8 != 0x0u; // 9cc4
        g17f = scc;
    }
    if (g17f)
    {
        v12 = asuint((asfloat(v25) * asfloat(v12))); // 9cd4
        vcc = (0x6u != v34); // 9cd8
        v34 = asuint(mad((-asfloat(s75)), asfloat(v32), 0.5f)); // 9cdc
        v12 = asuint(mad(asfloat(v24), (-asfloat(v14)), (-asfloat(v12)))); // 9ce4
        v14 = asuint((min(abs(asfloat(v40)), asfloat(s90)) * 0.5f)); // 9cec
        v12 = asuint(mad((-asfloat(v26)), asfloat(v13), asfloat(v12))); // 9cf4
        v13 = asuint((asfloat(s89) * -0.5f)); // 9cfc
        v36 = vcc ? v14 : 0x0u; // 9d04
        vcc = m78; // 9d08
        v12 = asuint((asfloat(v12) * asfloat(v40))); // 9d0c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9d14
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 9d14
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // 9d1c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 9d24
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 9d24
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9d24
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9d24
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9d30
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9d30
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 9d30
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9d30
        v14 = asuint(med3(asfloat(v12), asfloat(v13), asfloat(s90))); // 9d38
        m14 = (0x0u != v46); // 9d40
        v36 = asuint(mad(1.5f, abs(asfloat(v14)), asfloat(v36))); // 9d48
        v46 = s32; // 9d54
        v13 = asuint(mad(asfloat(s32), (-asfloat(s50)), asfloat(v34))); // 9d58
        v14 = asuint(mad(asfloat(s33), (-asfloat(s50)), asfloat(v34))); // 9d60
        v51 = asuint(mad(asfloat(s8), asfloat(v50), asfloat(s16))); // 9d6c
        v38 = asuint(mad(asfloat(s9), asfloat(v39), asfloat(s17))); // 9d74
        v34 = asuint(mad((-asfloat(s50)), asfloat(s34), asfloat(v34))); // 9d7c
        v52 = asuint(mad(asfloat(s10), asfloat(v37), asfloat(s18))); // 9d84
        v68 = asuint((0.25f * asfloat(s51))); // 9d8c
        v12 = asuint(max(abs(asfloat(v51)), abs(asfloat(v38)))); // 9d98
        if (vcc)
        {
            v40 = asuint((-0.5f + asfloat(v52))); // 9da4
            v40 = asuint((-0.4f + abs(asfloat(v40)))); // 9da8
            v40 = asuint(max(0.0f, asfloat(v40))); // 9db4
            v40 = asuint((5.0000005f * asfloat(v40))); // 9db8
            v12 = asuint(max(asfloat(v40), asfloat(v12))); // 9dc0
        }
        v40 = 0x8u; // 9dc4
        m12 = true; // 9dc8
        if (asfloat(v12) < asfloat(v13))
        {
            v13 = 0xffffffffu; // 9ddc
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // 9de4
            scc = s8 != 0x3f800000u; // 9df0
            if (scc)
            {
                v13 = uint(asfloat(s76)); // 9df8
                v13 = v13 * v47; // 9e04
                v13 = v13 + v42; // 9e0c
                v40 = v13 >> (0x5u & 31u); // 9e10
                v13 = 0x1u << (v13 & 31u); // 9e14
                v40 = buf(e_0_220).Load(at(b_0_220, v40 * 4u + 0u)); // 9e20
                v13 = v13 & v40; // 9e2c
                vcc = (0x0u != v13); // 9e30
                v13 = vcc ? 0xffffffffu : 0x0u; // 9e34
            }
            vcc = (0xffffffffu == v13); // 9e3c
            v40 = vcc ? 0x9u : 0x8u; // 9e40
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9e4c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9e4c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 9e4c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9e4c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 9e58
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9e58
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 9e58
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 9e58
        vcc = m78; // 9e60
        v55 = asuint(mad(asfloat(s20), asfloat(v50), asfloat(s28))); // 9e68
        v53 = asuint(mad(asfloat(s21), asfloat(v39), asfloat(s29))); // 9e70
        v54 = asuint(mad(asfloat(s22), asfloat(v37), asfloat(s30))); // 9e78
        v13 = asuint(max(abs(asfloat(v55)), abs(asfloat(v53)))); // 9e80
        if (vcc)
        {
            v56 = asuint((-0.5f + asfloat(v54))); // 9e8c
            v56 = asuint((-0.4f + abs(asfloat(v56)))); // 9e90
            v56 = asuint(max(0.0f, asfloat(v56))); // 9e9c
            v56 = asuint((5.0000005f * asfloat(v56))); // 9ea0
            v13 = asuint(max(asfloat(v56), asfloat(v13))); // 9ea8
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9eac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9eac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 9eac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9eac
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9eb8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 9eb8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 9eb8
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 9eb8
        v58 = 0x2u | v40; // 9ec0
        vcc = (asfloat(v13) < asfloat(v14)); // 9ec4
        v40 = vcc ? v58 : v40; // 9ec8
        vcc = m78; // 9ecc
        v57 = asuint(mad(asfloat(s24), asfloat(v50), asfloat(s36))); // 9ed4
        v56 = asuint(mad(asfloat(s25), asfloat(v39), asfloat(s37))); // 9edc
        v58 = asuint(mad(asfloat(s26), asfloat(v37), asfloat(s38))); // 9ee4
        v14 = asuint(max(abs(asfloat(v57)), abs(asfloat(v56)))); // 9eec
        if (vcc)
        {
            v59 = asuint((-0.5f + asfloat(v58))); // 9ef8
            v59 = asuint((-0.4f + abs(asfloat(v59)))); // 9efc
            v59 = asuint(max(0.0f, asfloat(v59))); // 9f08
            v59 = asuint((5.0000005f * asfloat(v59))); // 9f0c
            v14 = asuint(max(asfloat(v59), asfloat(v14))); // 9f14
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 9f18
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 9f18
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // 9f18
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // 9f18
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 9f20
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // 9f20
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // 9f20
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // 9f20
        v60 = 0x4u | v40; // 9f28
        vcc = (asfloat(v14) < asfloat(v34)); // 9f2c
        v40 = vcc ? v60 : v40; // 9f30
        vcc = m78; // 9f34
        v59 = asuint(mad(asfloat(s28), asfloat(v50), asfloat(s44))); // 9f3c
        v50 = s46; // 9f44
        v39 = asuint(mad(asfloat(s29), asfloat(v39), asfloat(s45))); // 9f48
        v50 = asuint(mad(asfloat(s30), asfloat(v37), asfloat(v50))); // 9f50
        v34 = asuint(max(abs(asfloat(v59)), abs(asfloat(v39)))); // 9f54
        if (vcc)
        {
            v37 = asuint((-0.5f + asfloat(v50))); // 9f60
            v37 = asuint((-0.4f + abs(asfloat(v37)))); // 9f64
            v37 = asuint(max(0.0f, asfloat(v37))); // 9f70
            v37 = asuint((5.0000005f * asfloat(v37))); // 9f74
            v34 = asuint(max(asfloat(v37), asfloat(v34))); // 9f7c
        }
        v37 = firstbitlow(v40); // 9f90
        v40 = asuint((-35.0f + asfloat(v33))); // 9f94
        v63 = asuint((1.0f / asfloat(s48))); // 9fa4
        v60 = 0x9u + v37; // 9fa8
        v62 = asuint(saturate((-0.05f * asfloat(v40)))); // 9fac
        m10 = (0x1u == v37); // 9fb8
        m12 = (0x2u == v37); // 9fc0
        v61 = asuint(float(int(v37))); // 9fc8
        vcc = (0x3u == v37); // 9fcc
        v38 = m10 ? v53 : v38; // 9fd0
        v52 = m10 ? v54 : v52; // 9fd8
        v51 = m10 ? v55 : v51; // 9fe0
        v64 = asuint((asfloat(v61) + asfloat(v61))); // 9fe8
        v53 = asuint((0.5f + asfloat(v61))); // 9fec
        v38 = m12 ? v56 : v38; // 9ff0
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // 9ffc
        v40 = buf(e_1_e0).Load(at(b_1_e0, v60 * 16u + 8u)); // a004
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a00c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // a00c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // a018
        s8 = buf(e_1_120).Load(b_1_120 + 292u); // a020
        m16 = (0x0u == v37); // a02c
        v37 = m12 ? v57 : v51; // a034
        v52 = m12 ? v58 : v52; // a03c
        v38 = vcc ? v39 : v38; // a044
        v54 = asuint(mad(asfloat(v64), asfloat(v62), 1.0f)); // a048
        v37 = vcc ? v59 : v37; // a050
        v50 = vcc ? v50 : v52; // a054
        v53 = asuint((asfloat(v53) + asfloat(v38))); // a058
        v54 = asuint((1.0f / asfloat(v54))); // a05c
        v37 = asuint((0.5f + asfloat(v37))); // a060
        v51 = asuint((asfloat(s33) * asfloat(v25))); // a068
        v39 = s25; // a06c
        v52 = s21; // a070
        v55 = s29; // a074
        v51 = asuint(mad(asfloat(s32), asfloat(v24), asfloat(v51))); // a078
        v54 = asuint(mul_leg(asfloat(v54), asfloat(v36))); // a07c
        v39 = m10 ? v39 : s24; // a080
        v52 = m10 ? v52 : s20; // a088
        v55 = m10 ? v55 : s28; // a090
        v51 = asuint(mad(asfloat(s34), asfloat(v26), asfloat(v51))); // a098
        scc = s8 != 0x0u; // a09c
        v39 = m12 ? s26 : v39; // a0a0
        v52 = m12 ? s22 : v52; // a0a8
        v55 = m12 ? s30 : v55; // a0b0
        v56 = asuint(saturate((asfloat(v51) + 1.0f))); // a0b8
        m8 = (0.0f < asfloat(v51)); // a0c0
        v57 = vcc ? s27 : v39; // a0c8
        v38 = vcc ? s23 : v52; // a0d0
        v39 = asuint((0.25f * asfloat(v53))); // a0d8
        v52 = asuint(mul_leg(asfloat(v56), asfloat(v63))); // a0e0
        v53 = vcc ? s31 : v55; // a0e4
        m40 = scc; // a0ec
        v36 = v38; // a0f0
        m14 = (m14 && m8); // a0f4
        v52 = asuint(mad(asfloat(v52), asfloat(v57), asfloat(v38))); // a0f8
        m14 = (m16 && m14); // a100
        v52 = asuint(min(asfloat(v52), asfloat(v53))); // a104
        v53 = v32; // a108
        v50 = asuint(mad((-asfloat(v54)), asfloat(v40), asfloat(v50))); // a110
        cnd = m14; // a118
        m14 = true; // a118
        if (cnd)
        {
            v36 = asuint((1.0f - abs(asfloat(v51)))); // a11c
            v36 = asuint(mad(7.0f, asfloat(v36), 2.0f)); // a124
            v53 = asuint((asfloat(v36) + asfloat(v32))); // a130
            v36 = asuint((asfloat(v36) * asfloat(v38))); // a134
        }
        v36 = asuint((asfloat(v50) - asfloat(v36))); // a14c
        v50 = asuint((1.0f - asfloat(v15))); // a150
        v36 = asuint(mad((-asfloat(v52)), asfloat(v53), asfloat(v36))); // a154
        v50 = asuint(saturate((1.3333334f * asfloat(v50)))); // a15c
        s42 = buf(e_0_860).Load(b_0_860 + 1852u); // a16c
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // a174
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a17c
        s14 = s42 & 0x3u; // a188
        scc = s14 != 0u; // a188
        v49 = asuint((asfloat(v49) - asfloat(s18))); // a18c
        scc = s14 != 0x0u; // a190
        m18 = scc; // a194
        m14 = (asfloat(s31) > asfloat(v49)); // a198
        m14 = (m14 && m18); // a1a0
        cnd = m14; // a1a4
        m14 = true; // a1a4
        if (cnd)
        {
            v51 = s30; // a1b4
            v53 = s29; // a1b8
            v54 = s28; // a1bc
            s18 = s42 & 0x8u; // a1c0
            scc = s18 != 0u; // a1c0
            scc = s18 != 0x0u; // a1c4
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // a1cc
            v52 = s34; // a1d8
            v55 = s33; // a1dc
            v56 = s32; // a1e0
            if (scc)
            {
                v45 = asuint((asfloat(v45) - asfloat(s16))); // a1e8
                v48 = asuint((asfloat(v48) - asfloat(s17))); // a1ec
                s44 = 0x92u; // a1f8
                s45 = 0xc00000u; // a1fc
                s46 = 0x14500000u; // a204
                s47 = 0x0u; // a20c
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a214
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a214
                v53 = asuint((asfloat(s22) * 0.5f)); // a220
                v54 = asuint((asfloat(s23) * 0.5f)); // a228
                v55 = asuint(mad(-0.5f, asfloat(s22), asfloat(v45))); // a230
                v56 = asuint(mad(-0.5f, asfloat(s23), asfloat(v48))); // a238
                v51 = asuint((1.0f / asfloat(s22))); // a240
                v55 = asuint((asfloat(v55) - asfloat(s20))); // a244
                v56 = asuint((asfloat(v56) - asfloat(s21))); // a248
                v53 = asuint((1.0f / asfloat(v53))); // a24c
                v54 = asuint((1.0f / asfloat(v54))); // a250
                v53 = asuint(saturate(mul_leg(abs(asfloat(v55)), asfloat(v53)))); // a254
                v52 = asuint((1.0f / asfloat(s23))); // a25c
                v54 = asuint(saturate(mul_leg(abs(asfloat(v56)), asfloat(v54)))); // a260
                v55 = asuint((1.0f / asfloat(s18))); // a268
                v59 = asuint(max(asfloat(v53), asfloat(v54))); // a26c
                v53 = asuint((asfloat(v45) - asfloat(s20))); // a270
                v54 = asuint((asfloat(v48) - asfloat(s21))); // a274
                v45 = asuint((asfloat(v45) - asfloat(s16))); // a280
                v56 = asuint((1.0f / asfloat(s19))); // a284
                v60 = asuint(mul_leg(asfloat(v53), asfloat(v51))); // a288
                v61 = asuint(mad((-asfloat(v54)), asfloat(v52), 1.0f)); // a28c
                v48 = asuint((asfloat(v48) - asfloat(s17))); // a294
                v45 = asuint(mul_leg(asfloat(v45), asfloat(v55))); // a298
                v59 = asuint((-0.8f + asfloat(v59))); // a29c
                v48 = asuint(mad((-asfloat(v48)), asfloat(v56), 1.0f)); // a2a4
                v59 = asuint(saturate((5.0000005f * asfloat(v59)))); // a2ac
                v62 = asuint(mad(-2.0f, asfloat(v59), 3.0f)); // a2b8
                v59 = asuint((asfloat(v59) * asfloat(v59))); // a2c0
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v60), asfloat(v61)), 0.0f); v51 = asuint(t.x); v52 = asuint(t.y); v53 = asuint(t.z); v54 = asuint(t.w); } // a2c8
                v59 = asuint((asfloat(v59) * asfloat(v62))); // a2e0
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v45), asfloat(v48)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // a2e8
                v55 = asuint((asfloat(v55) - asfloat(v51))); // a304
                v56 = asuint((asfloat(v56) - asfloat(v52))); // a308
                v57 = asuint((asfloat(v57) - asfloat(v53))); // a30c
                v58 = asuint((asfloat(v58) - asfloat(v54))); // a310
                v62 = asuint(mad(asfloat(v59), asfloat(v55), asfloat(v51))); // a314
                v63 = asuint(mad(asfloat(v59), asfloat(v56), asfloat(v52))); // a31c
                v64 = asuint(mad(asfloat(v59), asfloat(v57), asfloat(v53))); // a324
                v65 = asuint(mad(asfloat(v59), asfloat(v58), asfloat(v54))); // a32c
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v60), asfloat(v61)), 0.0f); v51 = asuint(t.x); v52 = asuint(t.y); v53 = asuint(t.z); v54 = asuint(t.w); } // a338
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v45), asfloat(v48)), 0.0f); v55 = asuint(t.x); v56 = asuint(t.y); v57 = asuint(t.z); v58 = asuint(t.w); } // a354
                v45 = asuint((asfloat(v55) - asfloat(v51))); // a364
                v48 = asuint((asfloat(v56) - asfloat(v52))); // a368
                v55 = asuint((asfloat(v57) - asfloat(v53))); // a36c
                v56 = asuint((asfloat(v58) - asfloat(v54))); // a370
                v45 = asuint(mad(asfloat(v59), asfloat(v45), asfloat(v51))); // a374
                v48 = asuint(mad(asfloat(v59), asfloat(v48), asfloat(v52))); // a37c
                v51 = asuint(mad(asfloat(v59), asfloat(v55), asfloat(v53))); // a384
                v57 = asuint(mad(asfloat(v59), asfloat(v56), asfloat(v54))); // a38c
                v56 = asuint((asfloat(v62) * asfloat(v65))); // a394
                v55 = asuint((asfloat(v63) * asfloat(v65))); // a398
                v52 = asuint((asfloat(v64) * asfloat(v65))); // a39c
                v54 = asuint((asfloat(v45) * asfloat(v57))); // a3a0
                v53 = asuint((asfloat(v48) * asfloat(v57))); // a3a4
                v51 = asuint((asfloat(v51) * asfloat(v57))); // a3a8
            }
            s16 = s42 & 0x28u; // a3ac
            scc = s16 != 0u; // a3ac
            scc = s16 == 0x28u; // a3b0
            if (scc)
            {
                v56 = asuint((asfloat(s32) * asfloat(v56))); // a3b8
                v55 = asuint((asfloat(s33) * asfloat(v55))); // a3bc
                v52 = asuint((asfloat(s34) * asfloat(v52))); // a3c0
                v54 = asuint((asfloat(s28) * asfloat(v54))); // a3c4
                v53 = asuint((asfloat(s29) * asfloat(v53))); // a3c8
                v51 = asuint((asfloat(s30) * asfloat(v51))); // a3cc
            }
            s16 = s42 & 0x10u; // a3d0
            scc = s16 != 0u; // a3d0
            scc = s16 != 0x0u; // a3d4
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a3e8
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a3e8
                v45 = asuint((asfloat(s16) - asfloat(v56))); // a3f4
                v48 = asuint((asfloat(s17) - asfloat(v55))); // a3f8
                v57 = asuint((asfloat(s18) - asfloat(v52))); // a3fc
                v58 = asuint((asfloat(s20) - asfloat(v54))); // a400
                v59 = asuint((asfloat(s21) - asfloat(v53))); // a404
                v60 = asuint((asfloat(s22) - asfloat(v51))); // a408
                v56 = asuint(mad(asfloat(s19), asfloat(v45), asfloat(v56))); // a40c
                v55 = asuint(mad(asfloat(s19), asfloat(v48), asfloat(v55))); // a410
                v52 = asuint(mad(asfloat(s19), asfloat(v57), asfloat(v52))); // a414
                v54 = asuint(mad(asfloat(s19), asfloat(v58), asfloat(v54))); // a418
                v53 = asuint(mad(asfloat(s19), asfloat(v59), asfloat(v53))); // a41c
                v51 = asuint(mad(asfloat(s19), asfloat(v60), asfloat(v51))); // a420
            }
            v45 = asuint(max(0.0001f, (-asfloat(s74)))); // a42c
            v48 = asuint(max(asfloat(v54), asfloat(v56))); // a438
            v53 = asuint(max(asfloat(v53), asfloat(v55))); // a43c
            v51 = asuint(max(asfloat(v51), asfloat(v52))); // a440
            v49 = asuint((asfloat(s31) - asfloat(v49))); // a444
            v45 = asuint((1.0f / asfloat(v45))); // a448
            v48 = asuint((asfloat(v53) + asfloat(v48))); // a44c
            v48 = asuint((asfloat(v48) + asfloat(v51))); // a450
            v45 = asuint(mul_leg(asfloat(v49), asfloat(v45))); // a454
            v48 = asuint((-1.442695f * asfloat(v48))); // a458
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // a464
            v45 = asuint(max(0.0f, asfloat(v45))); // a46c
            v45 = asuint((asfloat(v48) * asfloat(v45))); // a470
            v45 = asuint((asfloat(s16) * asfloat(v45))); // a478
            v45 = asuint(exp2(asfloat(v45))); // a47c
            v45 = asuint((1.0f - asfloat(v45))); // a480
            v50 = asuint(max(asfloat(v50), asfloat(v45))); // a484
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a494
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // a494
        v45 = asuint(saturate(asfloat(v50))); // a49c
        v49 = 0x8u & v27; // a4a4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // a4ac
        v48 = asuint(mad(asfloat(s17), asfloat(v45), asfloat(s16))); // a4b4
        v45 = m10 ? s21 : v46; // a4bc
        v45 = m12 ? s22 : v45; // a4c4
        v45 = vcc ? s23 : v45; // a4cc
        v46 = s24; // a4d8
        v46 = m10 ? s25 : v46; // a4dc
        m10 = true; // a4e4
        v46 = m12 ? s26 : v46; // a4e8
        v46 = vcc ? s27 : v46; // a4f0
        v46 = asuint((asfloat(v48) * asfloat(v46))); // a4f8
        v48 = 0x3f800000u; // a4fc
        if (0x0u == v49)
        {
            v48 = asuint(tex(e_0_760).Load(int3(int2(v42, v47), 0)).x); // a518
        }
        v42 = 0x0u; // a528
        m10 = true; // a52c
        if (0.0f < asfloat(v48))
        {
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // a53c
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // a53c
            v42 = asuint((asfloat(s14) + -1.0f)); // a548
            v42 = asuint(mad(asfloat(v42), asfloat(v48), 1.0f)); // a550
            v45 = asuint((asfloat(v42) * asfloat(v45))); // a558
            v42 = v48; // a55c
        }
        m10 = (2.0f > asfloat(v45)); // a564
        m26 = (vcc || m10); // a56c
        vcc = m40; // a570
        v48 = m26 ? 0x1u : 0x0u; // a574
        v50 = v48; // a57c
        if (vcc)
        {
            v47 = 0xffffffffu; // a584
            m10 = !m26; // a588
            m24 = true; // a58c
            if (m10)
            {
                s20 = 0x92u; // a59c
                s21 = 0xc00000u; // a5a0
                s22 = 0x14000000u; // a5a8
                s23 = 0x0u; // a5ac
                { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v37), asfloat(v39)), 0.0f); v49 = asuint(t.x); v50 = asuint(t.y); } // a5b4
                v47 = asuint((asfloat(v36) - asfloat(v49))); // a5c4
                v49 = asuint(mad(0.5f, asfloat(v40), asfloat(v50))); // a5c8
                v47 = asuint((asfloat(v47) * asfloat(v46))); // a5d0
                vcc = (asfloat(v36) > asfloat(v49)); // a5d4
                m10 = !(2.0f < asfloat(v47)); // a5d8
                m10 = (m10 || vcc); // a5e0
                v47 = m10 ? 0xffffffffu : 0x0u; // a5e4
            }
            vcc = (0xffffffffu == v47); // a5f0
            v50 = vcc ? 0x1u : 0x0u; // a5f4
        }
        v47 = asuint((0.25f * asfloat(v43))); // a604
        v49 = asuint((0.5f * asfloat(v44))); // a60c
        v51 = asuint((asfloat(v43) + asfloat(v43))); // a610
        v53 = asuint((-0.125f * asfloat(v44))); // a614
        v54 = asuint((0.5f * asfloat(v43))); // a61c
        v47 = asuint(mad(asfloat(s51), asfloat(v47), asfloat(v39))); // a620
        v49 = asuint(mad(asfloat(s51), asfloat(v49), asfloat(v39))); // a628
        v51 = asuint(mad(asfloat(s50), asfloat(v51), asfloat(v37))); // a630
        v52 = asuint(mad(asfloat(s50), (-asfloat(v44)), asfloat(v37))); // a638
        s23 = 0x0u; // a640
        s22 = 0x18500000u; // a644
        s21 = 0xc00000u; // a64c
        s20 = 0x3092u; // a654
        v54 = asuint(mad(asfloat(s50), asfloat(v54), asfloat(v37))); // a658
        v53 = asuint(mad(asfloat(s51), asfloat(v53), asfloat(v39))); // a660
        m28 = true; // a668
        v47 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v52), asfloat(v47)), asfloat(v36))); // a670
        v49 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v49)), asfloat(v36))); // a67c
        v51 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v54), asfloat(v53)), asfloat(v36))); // a688
        v47 = asuint((asfloat(v49) + asfloat(v47))); // a698
        v49 = asuint((asfloat(v47) + asfloat(v51))); // a6a0
        v47 = asuint((0.33333334f * asfloat(v49))); // a6a4
        if (0x0u == v50)
        {
            vcc = (0.0001f <= asfloat(v47)); // a6b4
            v50 = 0x0u; // a6bc
            m10 = !m8; // a6c0
            m10 = (m10 || vcc); // a6c4
            m30 = true; // a6c8
            if (m10)
            {
                v43 = asuint((asfloat(v45) * asfloat(v43))); // a6d0
                v44 = asuint((asfloat(v45) * asfloat(v44))); // a6d4
                v50 = v37; // a6e0
                v51 = v39; // a6e4
                v52 = asuint((asfloat(s50) * asfloat(v43))); // a6e8
                v53 = asuint((asfloat(v44) * asfloat(v68))); // a6ec
                v44 = asuint((asfloat(s50) * asfloat(v44))); // a6f0
                v43 = asuint((asfloat(v43) * asfloat(v68))); // a6f4
                s20 = 0x92u; // a6f8
                v54 = asuint((0.9238795f * asfloat(v52))); // a6fc
                v55 = asuint((0.9238795f * asfloat(v53))); // a704
                v56 = asuint((0.9238795f * asfloat(v44))); // a70c
                v57 = asuint((0.9238795f * asfloat(v43))); // a714
                v58 = asuint((0.92387974f * asfloat(v44))); // a71c
                v54 = asuint(mad(0.38268343f, asfloat(v44), (-asfloat(v54)))); // a724
                v55 = asuint(mad(0.38268343f, asfloat(v43), asfloat(v55))); // a730
                v56 = asuint(mad(0.38268343f, asfloat(v52), (-asfloat(v56)))); // a738
                v57 = asuint(mad(-0.38268343f, asfloat(v53), (-asfloat(v57)))); // a744
                s21 = 0xc00000u; // a750
                v50 = asuint(mad(0.081189886f, asfloat(v54), asfloat(v50))); // a758
                v54 = v37; // a760
                v51 = asuint(mad(0.081189886f, asfloat(v55), asfloat(v51))); // a764
                v55 = v39; // a76c
                s22 = 0x14000000u; // a770
                s23 = 0x0u; // a774
                v54 = asuint(mad(0.17469282f, asfloat(v56), asfloat(v54))); // a778
                v56 = v58; // a780
                v55 = asuint(mad(0.17469282f, asfloat(v57), asfloat(v55))); // a784
                v57 = asuint((0.38268298f * asfloat(v53))); // a78c
                v50 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v50), asfloat(v51)), 0.0f).x); // a798
                v59 = asuint((0.3826839f * asfloat(v44))); // a7a4
                v56 = asuint(mad(0.38268298f, asfloat(v52), asfloat(v56))); // a7ac
                v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // a7b4
                v55 = v37; // a7c0
                v54 = asuint(mad(0.92387974f, asfloat(v43), (-asfloat(v57)))); // a7c4
                v57 = v39; // a7d0
                v61 = asuint((0.3826839f * asfloat(v43))); // a7d4
                v62 = v39; // a7dc
                v55 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v55))); // a7e0
                v56 = v37; // a7e8
                v57 = asuint(mad(0.28937906f, asfloat(v54), asfloat(v57))); // a7ec
                v54 = asuint(mad(-0.9238793f, asfloat(v52), (-asfloat(v59)))); // a7f4
                v61 = asuint(mad(0.9238793f, asfloat(v53), (-asfloat(v61)))); // a800
                v63 = asuint((0.38268384f * asfloat(v44))); // a80c
                v64 = v37; // a814
                v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v55), asfloat(v57)), 0.0f).x); // a818
                v56 = asuint(mad(0.421875f, asfloat(v54), asfloat(v56))); // a824
                v54 = asuint((0.38268384f * asfloat(v43))); // a82c
                v62 = asuint(mad(0.421875f, asfloat(v61), asfloat(v62))); // a834
                v57 = asuint(mad(0.9238794f, asfloat(v52), (-asfloat(v63)))); // a83c
                v63 = asuint((0.3826839f * asfloat(v53))); // a848
                v61 = asuint((0.3826839f * asfloat(v52))); // a850
                v54 = asuint(mad(-0.9238794f, asfloat(v53), (-asfloat(v54)))); // a858
                v65 = v39; // a864
                v64 = asuint(mad(0.5700449f, asfloat(v57), asfloat(v64))); // a868
                v60 = asuint((0.92387974f * asfloat(v43))); // a870
                v44 = asuint(mad(0.9238793f, asfloat(v44), (-asfloat(v61)))); // a878
                v61 = v37; // a884
                v65 = asuint(mad(0.5700449f, asfloat(v54), asfloat(v65))); // a888
                v63 = asuint(mad(0.9238793f, asfloat(v43), asfloat(v63))); // a890
                v66 = v39; // a898
                v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v56), asfloat(v62)), 0.0f).x); // a89c
                v61 = asuint(mad(0.7323776f, asfloat(v44), asfloat(v61))); // a8a8
                v44 = asuint(mad(-0.38268295f, asfloat(v52), (-asfloat(v58)))); // a8b0
                v57 = v37; // a8bc
                v54 = asuint(mad(0.38268295f, asfloat(v53), (-asfloat(v60)))); // a8c0
                v58 = v39; // a8cc
                v66 = asuint(mad(0.7323776f, asfloat(v63), asfloat(v66))); // a8d0
                v53 = asuint((0.9238793f * asfloat(v53))); // a8d8
                v60 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v64), asfloat(v65)), 0.0f).x); // a8e0
                v57 = asuint(mad(0.90773046f, asfloat(v44), asfloat(v57))); // a8ec
                v58 = asuint(mad(0.90773046f, asfloat(v54), asfloat(v58))); // a8f4
                v61 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v66)), 0.0f).x); // a8fc
                v59 = asuint(mad(0.9238793f, asfloat(v52), asfloat(v59))); // a908
                v44 = v37; // a910
                v43 = asuint(mad(0.3826839f, asfloat(v43), (-asfloat(v53)))); // a914
                v52 = v39; // a920
                v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v58)), 0.0f).x); // a924
                v54 = v36; // a930
                v44 = asuint(mad(1.0952f, asfloat(v59), asfloat(v44))); // a934
                v57 = v36; // a93c
                v52 = asuint(mad(1.0952f, asfloat(v43), asfloat(v52))); // a940
                v58 = v36; // a948
                v59 = v36; // a94c
                v64 = v36; // a950
                v49 = asuint((0.00032552084f * asfloat(v49))); // a954
                v43 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v44), asfloat(v52)), 0.0f).x); // a95c
                v44 = asuint((mad(asfloat(v42), 0.5f, 0.5f) * 2.0f)); // a968
                v52 = v36; // a970
                v49 = m8 ? 0x3a800000u : v49; // a974
                v44 = asuint((asfloat(v45) * asfloat(v44))); // a980
                v44 = asuint((asfloat(v44) * asfloat(v38))); // a984
                v52 = asuint(mad(-0.081189886f, asfloat(v44), asfloat(v52))); // a988
                v54 = asuint(mad(-0.17469282f, asfloat(v44), asfloat(v54))); // a990
                v57 = asuint(mad(-0.28937906f, asfloat(v44), asfloat(v57))); // a998
                v58 = asuint(mad(-0.421875f, asfloat(v44), asfloat(v58))); // a9a0
                v59 = asuint(mad(-0.5700449f, asfloat(v44), asfloat(v59))); // a9a8
                v64 = asuint(mad(-1.0952f, asfloat(v44), asfloat(v64))); // a9b0
                m12 = (asfloat(v52) > asfloat(v50)); // a9bc
                v52 = v36; // a9c4
                vcc = (asfloat(v54) > asfloat(v51)); // a9cc
                v54 = m12 ? 0x3f6b3724u : 0x0u; // a9d0
                v52 = asuint(mad(-0.7323776f, asfloat(v44), asfloat(v52))); // a9dc
                v62 = vcc ? 0x3f534755u : 0x0u; // a9e4
                v50 = asuint((asfloat(v54) * asfloat(v50))); // a9f0
                v50 = asuint(mad(asfloat(v62), asfloat(v51), asfloat(v50))); // a9f4
                m14 = (asfloat(v57) > asfloat(v55)); // a9fc
                v57 = v36; // aa04
                v63 = m14 ? 0x3f35eb41u : 0x0u; // aa08
                v57 = asuint(mad(-0.90773046f, asfloat(v44), asfloat(v57))); // aa14
                v50 = asuint(mad(asfloat(v63), asfloat(v55), asfloat(v50))); // aa1c
                m10 = (asfloat(v58) > asfloat(v56)); // aa24
                v58 = asuint((asfloat(v62) + asfloat(v54))); // aa2c
                v58 = asuint((asfloat(v58) + asfloat(v63))); // aa30
                m16 = (asfloat(v59) > asfloat(v60)); // aa38
                v59 = m10 ? 0x3f140000u : 0x0u; // aa40
                m18 = (asfloat(v52) > asfloat(v61)); // aa50
                v52 = m16 ? 0x3edc2314u : 0x0u; // aa58
                v54 = asuint((asfloat(v58) + asfloat(v59))); // aa64
                v50 = asuint(mad(asfloat(v59), asfloat(v56), asfloat(v50))); // aa68
                m20 = (asfloat(v57) > asfloat(v53)); // aa70
                v44 = m18 ? 0x3e8905ceu : 0x0u; // aa78
                v51 = asuint((asfloat(v54) + asfloat(v52))); // aa84
                v50 = asuint(mad(asfloat(v52), asfloat(v60), asfloat(v50))); // aa88
                v54 = m20 ? 0x3dbcf7d0u : 0x0u; // aa8c
                v51 = asuint((asfloat(v51) + asfloat(v44))); // aa98
                m22 = (asfloat(v64) > asfloat(v43)); // aaa0
                v50 = asuint(mad(asfloat(v44), asfloat(v61), asfloat(v50))); // aaa8
                v51 = asuint((asfloat(v51) + asfloat(v54))); // aaac
                v55 = m22 ? 0xbdc2f830u : 0x0u; // aab0
                v50 = asuint(mad(asfloat(v54), asfloat(v53), asfloat(v50))); // aabc
                v51 = asuint((asfloat(v51) + asfloat(v55))); // aac0
                v50 = asuint(mad(asfloat(v55), asfloat(v43), asfloat(v50))); // aac4
                v44 = asuint(max(0.00001f, asfloat(v51))); // aac8
                m24 = lg(0.0f, asfloat(v51)); // aad0
                v44 = asuint((1.0f / asfloat(v44))); // aad8
                v43 = asuint(mad(asfloat(v44), (-asfloat(v50)), asfloat(v36))); // aadc
                v44 = asuint((1.0f / asfloat(v45))); // aae4
                v43 = asuint((asfloat(v43) * asfloat(v46))); // aae8
                v43 = m24 ? v43 : 0x0u; // aaec
                v43 = asuint(saturate(mul_leg(asfloat(v43), asfloat(v44)))); // aaf4
                v43 = asuint(max(0.03125f, asfloat(v43))); // aafc
                v44 = asuint((asfloat(v43) * asfloat(v43))); // ab04
                v43 = asuint(saturate((3.0f * asfloat(v43)))); // ab08
                v50 = asuint(min(0.0065917973f, asfloat(v44))); // ab14
                v51 = asuint(min(0.030517584f, asfloat(v44))); // ab1c
                v52 = asuint(min(0.08374024f, asfloat(v44))); // ab24
                v53 = asuint(min(0.17797852f, asfloat(v44))); // ab2c
                v43 = asuint((asfloat(v43) * asfloat(v42))); // ab34
                v50 = asuint(saturate((-0.0009765625f + asfloat(v50)))); // ab38
                v51 = asuint(saturate((-0.0065917973f + asfloat(v51)))); // ab44
                v52 = asuint(saturate((-0.030517584f + asfloat(v52)))); // ab50
                v53 = asuint(saturate((-0.08374024f + asfloat(v53)))); // ab5c
                v50 = m12 ? 0x0u : v50; // ab68
                v51 = vcc ? 0x0u : v51; // ab70
                v52 = m14 ? 0x0u : v52; // ab78
                v53 = m10 ? 0x0u : v53; // ab80
                v49 = asuint((asfloat(v50) + asfloat(v49))); // ab88
                v50 = asuint(min(0.32495117f, asfloat(v44))); // ab8c
                v49 = asuint((asfloat(v49) + asfloat(v51))); // ab94
                v51 = asuint(min(0.53637695f, asfloat(v44))); // ab98
                v50 = asuint(saturate((-0.17797852f + asfloat(v50)))); // aba0
                v49 = asuint((asfloat(v49) + asfloat(v52))); // abac
                v52 = asuint(min(0.8239746f, asfloat(v44))); // abb0
                v51 = asuint(saturate((-0.32495117f + asfloat(v51)))); // abb8
                v50 = m16 ? 0x0u : v50; // abc4
                v49 = asuint((asfloat(v49) + asfloat(v53))); // abcc
                v52 = asuint(saturate((-0.53637695f + asfloat(v52)))); // abd0
                v53 = asuint(min(1.1994629f, asfloat(v44))); // abdc
                v51 = m18 ? 0x0u : v51; // abe4
                v44 = asuint((1.0f / asfloat(v44))); // abec
                v49 = asuint((asfloat(v49) + asfloat(v50))); // abf0
                v52 = m20 ? 0x0u : v52; // abf4
                v50 = asuint(saturate((-0.8239746f + asfloat(v53)))); // abfc
                v49 = asuint((asfloat(v49) + asfloat(v51))); // ac08
                v50 = m22 ? 0x0u : v50; // ac0c
                v49 = asuint((asfloat(v49) + asfloat(v52))); // ac14
                v49 = asuint((asfloat(v49) + asfloat(v50))); // ac18
                v44 = asuint(mul_leg(asfloat(v49), asfloat(v44))); // ac1c
                v47 = asuint((asfloat(v44) * asfloat(v47))); // ac20
                v44 = m8 ? v47 : v44; // ac24
                v50 = asuint((asfloat(v44) * asfloat(v44))); // ac2c
                v44 = asuint(mad(asfloat(v44), -2.0f, 3.0f)); // ac30
                v44 = asuint(mad(asfloat(v50), asfloat(v44), (-asfloat(v50)))); // ac3c
                v50 = asuint(mad(asfloat(v43), asfloat(v44), asfloat(v50))); // ac44
            }
            v47 = v50; // ac4c
        }
        v43 = v47; // ac58
    }
    // ac64: whether every lane of the console wave holds the same v47 (a NaN is unlike everything)
    if (g17f)
    {
        float x = asfloat(v47);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[8u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[9u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g17f) scc = wave_words[8u + own * WORDS] != wave_words[9u + own * WORDS];
    if (g17f)
    {
        if (scc)
        {
            v41 = 0x1u ^ v41; // ac74
            v43 = 0x0u; // ac78
            vcc = m40; // ac7c
            v35 = asuint(tex_array(e_0_5e0).Load(int4(int3(v41, v35, v43), 0)).x); // ac84
            v35 = asuint((asfloat(v35) + asfloat(v67))); // ac94
            v35 = asuint(fract(asfloat(v35))); // ac98
            v41 = asuint(trunc(asfloat(v35))); // ac9c
            v35 = asuint((asfloat(v35) - asfloat(v41))); // aca0
            v41 = asuint(sin_turns(asfloat(v35))); // aca4
            v44 = asuint(cos_turns(asfloat(v35))); // aca8
            if (vcc)
            {
                v35 = 0xffffffffu; // acb0
                m10 = !m26; // acb4
                m24 = true; // acb8
                if (m10)
                {
                    s20 = 0x92u; // acc8
                    s21 = 0xc00000u; // accc
                    s22 = 0x14000000u; // acd4
                    s23 = 0x0u; // acd8
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v37), asfloat(v39)), 0.0f); v48 = asuint(t.x); v49 = asuint(t.y); } // ace0
                    v35 = asuint((asfloat(v36) - asfloat(v48))); // acf0
                    v40 = asuint(mad(0.5f, asfloat(v40), asfloat(v49))); // acf4
                    v35 = asuint((asfloat(v35) * asfloat(v46))); // acfc
                    vcc = (asfloat(v36) > asfloat(v40)); // ad00
                    m10 = !(2.0f < asfloat(v35)); // ad04
                    m10 = (m10 || vcc); // ad0c
                    v35 = m10 ? 0xffffffffu : 0x0u; // ad10
                }
                vcc = (0xffffffffu == v35); // ad1c
                v48 = vcc ? 0x1u : 0x0u; // ad20
            }
            v35 = asuint((asfloat(s51) * 0.5f)); // ad30
            v40 = asuint((asfloat(s50) + asfloat(s50))); // ad38
            v50 = asuint((-0.125f * asfloat(s51))); // ad40
            v51 = asuint((asfloat(s50) * 0.5f)); // ad4c
            v43 = asuint(mad(asfloat(v68), asfloat(v41), asfloat(v39))); // ad54
            v35 = asuint(mad(asfloat(v35), asfloat(v44), asfloat(v39))); // ad5c
            v40 = asuint(mad(asfloat(v40), asfloat(v41), asfloat(v37))); // ad64
            v49 = asuint(mad(asfloat(v44), (-asfloat(s50)), asfloat(v37))); // ad6c
            s23 = 0x0u; // ad74
            s22 = 0x18500000u; // ad78
            s21 = 0xc00000u; // ad80
            s20 = 0x3092u; // ad88
            v51 = asuint(mad(asfloat(v51), asfloat(v41), asfloat(v37))); // ad8c
            v50 = asuint(mad(asfloat(v50), asfloat(v44), asfloat(v39))); // ad94
            m26 = true; // ad9c
            v43 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v49), asfloat(v43)), asfloat(v36))); // ada4
            v35 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v40), asfloat(v35)), asfloat(v36))); // adb0
            v40 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v50)), asfloat(v36))); // adbc
            v35 = asuint((asfloat(v35) + asfloat(v43))); // adcc
            v35 = asuint((asfloat(v35) + asfloat(v40))); // add4
            v43 = asuint((0.33333334f * asfloat(v35))); // add8
            if (0x0u == v48)
            {
                vcc = (0.0001f <= asfloat(v43)); // ade8
                v40 = 0x0u; // adf0
                m10 = !m8; // adf4
                m10 = (m10 || vcc); // adf8
                m28 = true; // adfc
                if (m10)
                {
                    v40 = asuint((asfloat(v41) * asfloat(v45))); // ae04
                    v41 = asuint((asfloat(v44) * asfloat(v45))); // ae08
                    v44 = v37; // ae14
                    v48 = v39; // ae18
                    v49 = asuint((asfloat(s50) * asfloat(v40))); // ae1c
                    v40 = asuint((asfloat(v40) * asfloat(v68))); // ae20
                    v50 = asuint((asfloat(s50) * asfloat(v41))); // ae24
                    v41 = asuint((asfloat(v41) * asfloat(v68))); // ae28
                    s20 = 0x92u; // ae2c
                    v51 = asuint((0.9238795f * asfloat(v49))); // ae30
                    v52 = asuint((0.38268343f * asfloat(v40))); // ae38
                    v53 = asuint((0.9238795f * asfloat(v50))); // ae40
                    v54 = asuint((0.9238795f * asfloat(v40))); // ae48
                    v55 = asuint((0.92387974f * asfloat(v50))); // ae50
                    v51 = asuint(mad(0.38268343f, asfloat(v50), (-asfloat(v51)))); // ae58
                    v52 = asuint(mad(0.9238795f, asfloat(v41), asfloat(v52))); // ae64
                    v53 = asuint(mad(0.38268343f, asfloat(v49), (-asfloat(v53)))); // ae6c
                    v54 = asuint(mad(-0.38268343f, asfloat(v41), (-asfloat(v54)))); // ae78
                    s21 = 0xc00000u; // ae84
                    v44 = asuint(mad(0.081189886f, asfloat(v51), asfloat(v44))); // ae8c
                    v51 = v37; // ae94
                    v48 = asuint(mad(0.081189886f, asfloat(v52), asfloat(v48))); // ae98
                    v52 = v39; // aea0
                    s22 = 0x14000000u; // aea4
                    s23 = 0x0u; // aea8
                    v51 = asuint(mad(0.17469282f, asfloat(v53), asfloat(v51))); // aeac
                    v53 = v55; // aeb4
                    v52 = asuint(mad(0.17469282f, asfloat(v54), asfloat(v52))); // aeb8
                    v54 = asuint((0.38268298f * asfloat(v41))); // aec0
                    v44 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v44), asfloat(v48)), 0.0f).x); // aecc
                    v56 = asuint((0.3826839f * asfloat(v50))); // aed8
                    v53 = asuint(mad(0.38268298f, asfloat(v49), asfloat(v53))); // aee0
                    v48 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v52)), 0.0f).x); // aee8
                    v52 = v37; // aef4
                    v51 = asuint(mad(0.92387974f, asfloat(v40), (-asfloat(v54)))); // aef8
                    v54 = v39; // af04
                    v58 = asuint((0.3826839f * asfloat(v40))); // af08
                    v59 = v39; // af10
                    v52 = asuint(mad(0.28937906f, asfloat(v53), asfloat(v52))); // af14
                    v53 = v37; // af1c
                    v54 = asuint(mad(0.28937906f, asfloat(v51), asfloat(v54))); // af20
                    v51 = asuint(mad(-0.9238793f, asfloat(v49), (-asfloat(v56)))); // af28
                    v58 = asuint(mad(0.9238793f, asfloat(v41), (-asfloat(v58)))); // af34
                    v60 = asuint((0.38268384f * asfloat(v50))); // af40
                    v61 = v37; // af48
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v54)), 0.0f).x); // af4c
                    v53 = asuint(mad(0.421875f, asfloat(v51), asfloat(v53))); // af58
                    v51 = asuint((0.38268384f * asfloat(v40))); // af60
                    v59 = asuint(mad(0.421875f, asfloat(v58), asfloat(v59))); // af68
                    v54 = asuint(mad(0.9238794f, asfloat(v49), (-asfloat(v60)))); // af70
                    v60 = asuint((0.9238793f * asfloat(v40))); // af7c
                    v58 = asuint((0.3826839f * asfloat(v49))); // af84
                    v51 = asuint(mad(-0.9238794f, asfloat(v41), (-asfloat(v51)))); // af8c
                    v62 = v39; // af98
                    v61 = asuint(mad(0.5700449f, asfloat(v54), asfloat(v61))); // af9c
                    v57 = asuint((0.92387974f * asfloat(v40))); // afa4
                    v50 = asuint(mad(0.9238793f, asfloat(v50), (-asfloat(v58)))); // afac
                    v58 = v37; // afb8
                    v62 = asuint(mad(0.5700449f, asfloat(v51), asfloat(v62))); // afbc
                    v60 = asuint(mad(0.3826839f, asfloat(v41), asfloat(v60))); // afc4
                    v63 = v39; // afcc
                    v53 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v59)), 0.0f).x); // afd0
                    v58 = asuint(mad(0.7323776f, asfloat(v50), asfloat(v58))); // afdc
                    v50 = asuint(mad(-0.38268295f, asfloat(v49), (-asfloat(v55)))); // afe4
                    v54 = v37; // aff0
                    v51 = asuint(mad(0.38268295f, asfloat(v41), (-asfloat(v57)))); // aff4
                    v55 = v39; // b000
                    v63 = asuint(mad(0.7323776f, asfloat(v60), asfloat(v63))); // b004
                    v41 = asuint((0.9238793f * asfloat(v41))); // b00c
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // b014
                    v56 = asuint(mad(0.9238793f, asfloat(v49), asfloat(v56))); // b020
                    v54 = asuint(mad(0.90773046f, asfloat(v50), asfloat(v54))); // b028
                    v55 = asuint(mad(0.90773046f, asfloat(v51), asfloat(v55))); // b030
                    v40 = asuint(mad(0.3826839f, asfloat(v40), (-asfloat(v41)))); // b038
                    v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v63)), 0.0f).x); // b044
                    v37 = asuint(mad(1.0952f, asfloat(v56), asfloat(v37))); // b050
                    v49 = v36; // b058
                    v41 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v54), asfloat(v55)), 0.0f).x); // b05c
                    v39 = asuint(mad(1.0952f, asfloat(v40), asfloat(v39))); // b068
                    v40 = v36; // b070
                    v50 = v36; // b074
                    v51 = v36; // b078
                    v56 = v36; // b07c
                    v37 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v37), asfloat(v39)), 0.0f).x); // b080
                    v39 = asuint((mad(asfloat(v42), 0.5f, 0.5f) * 2.0f)); // b08c
                    v35 = asuint((0.00032552084f * asfloat(v35))); // b094
                    v39 = asuint((asfloat(v45) * asfloat(v39))); // b09c
                    v35 = m8 ? 0x3a800000u : v35; // b0a0
                    v38 = asuint((asfloat(v39) * asfloat(v38))); // b0ac
                    v39 = v36; // b0b0
                    v40 = asuint(mad(-0.081189886f, asfloat(v38), asfloat(v40))); // b0b4
                    v39 = asuint(mad(-0.17469282f, asfloat(v38), asfloat(v39))); // b0bc
                    v49 = asuint(mad(-0.28937906f, asfloat(v38), asfloat(v49))); // b0c4
                    v50 = asuint(mad(-0.421875f, asfloat(v38), asfloat(v50))); // b0cc
                    v51 = asuint(mad(-0.5700449f, asfloat(v38), asfloat(v51))); // b0d4
                    v56 = asuint(mad(-1.0952f, asfloat(v38), asfloat(v56))); // b0dc
                    m12 = (asfloat(v40) > asfloat(v44)); // b0e8
                    vcc = (asfloat(v39) > asfloat(v48)); // b0f4
                    v39 = v36; // b0f8
                    v40 = m12 ? 0x3f6b3724u : 0x0u; // b0fc
                    v54 = vcc ? 0x3f534755u : 0x0u; // b108
                    v39 = asuint(mad(-0.7323776f, asfloat(v38), asfloat(v39))); // b114
                    m14 = (asfloat(v49) > asfloat(v52)); // b120
                    v49 = v36; // b128
                    v55 = m14 ? 0x3f35eb41u : 0x0u; // b12c
                    v49 = asuint(mad(-0.90773046f, asfloat(v38), asfloat(v49))); // b138
                    m10 = (asfloat(v50) > asfloat(v53)); // b144
                    v50 = asuint((asfloat(v54) + asfloat(v40))); // b14c
                    v40 = asuint((asfloat(v40) * asfloat(v44))); // b150
                    v50 = asuint((asfloat(v50) + asfloat(v55))); // b154
                    v40 = asuint(mad(asfloat(v54), asfloat(v48), asfloat(v40))); // b158
                    m16 = (asfloat(v51) > asfloat(v57)); // b160
                    v51 = m10 ? 0x3f140000u : 0x0u; // b168
                    v40 = asuint(mad(asfloat(v55), asfloat(v52), asfloat(v40))); // b174
                    m18 = (asfloat(v39) > asfloat(v58)); // b17c
                    v39 = m16 ? 0x3edc2314u : 0x0u; // b184
                    v44 = asuint((asfloat(v50) + asfloat(v51))); // b190
                    m20 = (asfloat(v49) > asfloat(v41)); // b198
                    v40 = asuint(mad(asfloat(v51), asfloat(v53), asfloat(v40))); // b1a0
                    v38 = m18 ? 0x3e8905ceu : 0x0u; // b1a4
                    v44 = asuint((asfloat(v44) + asfloat(v39))); // b1b0
                    v48 = m20 ? 0x3dbcf7d0u : 0x0u; // b1b4
                    m22 = (asfloat(v56) > asfloat(v37)); // b1c4
                    v40 = asuint(mad(asfloat(v39), asfloat(v57), asfloat(v40))); // b1cc
                    v44 = asuint((asfloat(v44) + asfloat(v38))); // b1d0
                    v49 = m22 ? 0xbdc2f830u : 0x0u; // b1d4
                    v40 = asuint(mad(asfloat(v38), asfloat(v58), asfloat(v40))); // b1e0
                    v44 = asuint((asfloat(v44) + asfloat(v48))); // b1e4
                    v40 = asuint(mad(asfloat(v48), asfloat(v41), asfloat(v40))); // b1e8
                    v39 = asuint((asfloat(v44) + asfloat(v49))); // b1ec
                    v40 = asuint(mad(asfloat(v49), asfloat(v37), asfloat(v40))); // b1f0
                    v37 = asuint((1.0f / asfloat(v45))); // b1f4
                    v38 = asuint(max(0.00001f, asfloat(v39))); // b1f8
                    m24 = lg(0.0f, asfloat(v39)); // b200
                    v38 = asuint((1.0f / asfloat(v38))); // b208
                    v36 = asuint(mad((-asfloat(v40)), asfloat(v38), asfloat(v36))); // b20c
                    v36 = asuint((asfloat(v36) * asfloat(v46))); // b214
                    v36 = m24 ? v36 : 0x0u; // b218
                    v36 = asuint(saturate(mul_leg(asfloat(v36), asfloat(v37)))); // b220
                    v36 = asuint(max(0.03125f, asfloat(v36))); // b228
                    v37 = asuint((asfloat(v36) * asfloat(v36))); // b230
                    v36 = asuint(saturate((3.0f * asfloat(v36)))); // b234
                    v38 = asuint(min(0.0065917973f, asfloat(v37))); // b240
                    v39 = asuint(min(0.030517584f, asfloat(v37))); // b248
                    v40 = asuint(min(0.08374024f, asfloat(v37))); // b250
                    v41 = asuint(min(0.17797852f, asfloat(v37))); // b258
                    v36 = asuint((asfloat(v36) * asfloat(v42))); // b260
                    v38 = asuint(saturate((-0.0009765625f + asfloat(v38)))); // b264
                    v39 = asuint(saturate((-0.0065917973f + asfloat(v39)))); // b270
                    v40 = asuint(saturate((-0.030517584f + asfloat(v40)))); // b27c
                    v41 = asuint(saturate((-0.08374024f + asfloat(v41)))); // b288
                    v38 = m12 ? 0x0u : v38; // b294
                    v39 = vcc ? 0x0u : v39; // b29c
                    v40 = m14 ? 0x0u : v40; // b2a4
                    v41 = m10 ? 0x0u : v41; // b2ac
                    v35 = asuint((asfloat(v38) + asfloat(v35))); // b2b4
                    v38 = asuint(min(0.32495117f, asfloat(v37))); // b2b8
                    v35 = asuint((asfloat(v35) + asfloat(v39))); // b2c0
                    v39 = asuint(min(0.53637695f, asfloat(v37))); // b2c4
                    v38 = asuint(saturate((-0.17797852f + asfloat(v38)))); // b2cc
                    v35 = asuint((asfloat(v35) + asfloat(v40))); // b2d8
                    v40 = asuint(min(0.8239746f, asfloat(v37))); // b2dc
                    v39 = asuint(saturate((-0.32495117f + asfloat(v39)))); // b2e4
                    v38 = m16 ? 0x0u : v38; // b2f0
                    v35 = asuint((asfloat(v35) + asfloat(v41))); // b2f8
                    v40 = asuint(saturate((-0.53637695f + asfloat(v40)))); // b2fc
                    v41 = asuint(min(1.1994629f, asfloat(v37))); // b308
                    v39 = m18 ? 0x0u : v39; // b310
                    v37 = asuint((1.0f / asfloat(v37))); // b318
                    v35 = asuint((asfloat(v35) + asfloat(v38))); // b31c
                    v40 = m20 ? 0x0u : v40; // b320
                    v38 = asuint(saturate((-0.8239746f + asfloat(v41)))); // b328
                    v35 = asuint((asfloat(v35) + asfloat(v39))); // b334
                    v38 = m22 ? 0x0u : v38; // b338
                    v35 = asuint((asfloat(v35) + asfloat(v40))); // b340
                    v35 = asuint((asfloat(v35) + asfloat(v38))); // b344
                    v35 = asuint(mul_leg(asfloat(v35), asfloat(v37))); // b348
                    v37 = asuint((asfloat(v35) * asfloat(v43))); // b34c
                    v35 = m8 ? v37 : v35; // b350
                    v40 = asuint((asfloat(v35) * asfloat(v35))); // b358
                    v35 = asuint(mad(asfloat(v35), -2.0f, 3.0f)); // b35c
                    v35 = asuint(mad(asfloat(v40), asfloat(v35), (-asfloat(v40)))); // b368
                    v40 = asuint(mad(asfloat(v36), asfloat(v35), asfloat(v40))); // b370
                }
                v43 = v40; // b378
            }
        }
        v36 = 0x3f800000u; // b380
        v35 = 0x0u; // b384
        vcc = m72; // b388
        if (vcc)
        {
            v12 = asuint(min(min(asfloat(v12), asfloat(v13)), asfloat(v14))); // b390
            v13 = uint(int(asfloat(s71))); // b398
            v12 = asuint(min(1.0f, asfloat(v12))); // b39c
            s8 = v13; // b3a0
            v13 = asuint(min(asfloat(v12), asfloat(v34))); // b3a4
            scc = s8 == 0x3u; // b3a8
            m8 = scc; // b3ac
            v12 = m8 ? v12 : v13; // b3b0
            s8 = 0x41855556u; // b3b8
            v13 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -7.0f))); // b3c0
            v36 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -6.0f))); // b3cc
            v35 = asuint((asfloat(v13) * asfloat(v13))); // b3d8
        }
        v12 = asuint(saturate((asfloat(v35) + asfloat(v47)))); // b3dc
        v13 = asuint(saturate((asfloat(v35) + 1.0f))); // b3e4
        v14 = asuint(saturate((asfloat(v35) + asfloat(v43)))); // b3ec
        v38 = asuint((asfloat(v13) * asfloat(v12))); // b3f4
        v51 = asuint((asfloat(v14) * asfloat(v13))); // b3f8
    }
    if (g16t)
    {
        cnd = m2; // b3fc
        m2 = true; // b3fc
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // b410
            v13 = asuint((asfloat(s9) * asfloat(v25))); // b41c
            v13 = asuint(mad(asfloat(s8), asfloat(v24), asfloat(v13))); // b420
            v13 = asuint(mad(asfloat(s10), asfloat(v26), asfloat(v13))); // b424
            v12 = asuint(saturate((5.0f * asfloat(v13)))); // b428
            v13 = asuint(mad(-2.0f, asfloat(v12), 3.0f)); // b434
            v12 = asuint((asfloat(v12) * asfloat(v12))); // b43c
            v12 = asuint(saturate(mad((-asfloat(v12)), asfloat(v13), 1.0f))); // b440
            v38 = asuint((asfloat(v12) * asfloat(v38))); // b448
            v51 = asuint((asfloat(v12) * asfloat(v51))); // b44c
        }
        vcc = (0.0001f < asfloat(v38)); // b454
        m2 = (0.0001f < asfloat(v51)); // b45c
        v12 = asuint((asfloat(v38) * asfloat(v15))); // b468
        v13 = asuint((asfloat(v51) * asfloat(v15))); // b46c
        vcc = (vcc || m2); // b470
        v13 = vcc ? v13 : v51; // b474
        v15 = vcc ? v12 : v38; // b478
        m2 = (0.0001f < asfloat(v13)); // b47c
        vcc = (0.0001f < asfloat(v15)); // b488
        m2 = (vcc || m2); // b490
        m28 = true; // b494
        g18t = m2;
    }
    if (g18t)
    {
        v12 = asuint((1.0f - asfloat(v36))); // b49c
        vcc = !m56; // b4a0
        if (vcc)
        {
            v14 = m68 ? 0x0u : v12; // b4a8
            scc = s77 == 0x0u; // b4b0
            if (!scc)
            {
                v30 = utex(e_0_6e0).Load(int3(int2(v30, v5), 0)).x; // b840
                v30 = asuint(float(v30 & 0xffu)); // b850
                v30 = asuint((0.003921569f * asfloat(v30))); // b854
                v14 = asuint(saturate(mad(asfloat(v30), asfloat(v30), asfloat(v14)))); // b85c
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // b4c4
                v34 = s2 + v30; // b4d0
                v35 = s3 + v5; // b4d4
                m2 = true; // b4d8
                v34 = asuint(float(v34)); // b4dc
                v35 = asuint(float(v35)); // b4e0
                v34 = asuint((0.33333334f * asfloat(v34))); // b4e4
                v35 = asuint((0.33333334f * asfloat(v35))); // b4ec
                v36 = asuint(fract(asfloat(v34))); // b4f4
                vcc = (asfloat(v34) >= (-asfloat(v34))); // b4f8
                v34 = vcc ? v36 : asuint((-asfloat(v36))); // b500
                v36 = asuint(fract(asfloat(v35))); // b508
                vcc = (asfloat(v35) >= (-asfloat(v35))); // b50c
                v34 = asuint((3.0f * asfloat(v34))); // b514
                v35 = vcc ? v36 : asuint((-asfloat(v36))); // b51c
                v34 = asuint(mad(9.0f, asfloat(v35), asfloat(v34))); // b524
                v34 = uint(int(asfloat(v34))); // b52c
                v34 = s88 + v34; // b530
                v35 = mul_hi(0x38e38e39u, v34); // b534
                v35 = v35 >> (0x1u & 31u); // b540
                v35 = (v35 << (0x3u & 31u)) + v35; // b544
                v35 = v34 - v35; // b54c
                v34 = 0x3f666666u; // b550
                if (0x0u != v35)
                {
                    v34 = (v35 << (0x2u & 31u)) + 0x1cu; // b55c
                    v34 = 0x1cu & v34; // b564
                    v34 = (0x18476352u >> (v34 & 31u)) & 0xfu; // b568
                    v34 = asuint(float(v34 & 0xffu)); // b574
                    v34 = asuint((0.1f * asfloat(v34))); // b578
                }
                v35 = asuint((0.5f * asfloat(v34))); // b584
                v36 = asuint(float(v30)); // b588
                v43 = v5 >> (0x1u & 31u); // b59c
                v35 = asuint(trunc(asfloat(v35))); // b5a0
                v38 = v36; // b5a4
                v41 = v36; // b5a8
                v30 = v30 >> (0x1u & 31u); // b5ac
                v34 = asuint(mad(asfloat(v34), 0.5f, (-asfloat(v35)))); // b5b0
                v35 = asuint(float(v5)); // b5b8
                v37 = asuint(cos_turns(asfloat(v34))); // b5bc
                v40 = v35; // b5c0
                v39 = v35; // b5c4
                v34 = asuint(sin_turns(asfloat(v34))); // b5c8
                v40 = asuint(mad(1.05f, asfloat(v37), asfloat(v40))); // b5cc
                v38 = asuint(mad(-1.05f, asfloat(v37), asfloat(v38))); // b5d4
                v36 = asuint(mad(1.05f, asfloat(v37), asfloat(v36))); // b5dc
                v39 = asuint(mad(1.05f, asfloat(v34), asfloat(v39))); // b5e4
                v41 = asuint(mad(1.05f, asfloat(v34), asfloat(v41))); // b5ec
                v35 = asuint(mad(-1.05f, asfloat(v34), asfloat(v35))); // b5f4
                v34 = uint(asfloat(v38)); // b5fc
                v38 = uint(asfloat(v40)); // b600
                v37 = uint(asfloat(v39)); // b604
                v39 = uint(asfloat(v41)); // b608
                v36 = uint(asfloat(v36)); // b60c
                v35 = uint(asfloat(v35)); // b610
                v38 = v38 >> (0x1u & 31u); // b614
                v37 = v37 >> (0x1u & 31u); // b618
                v39 = v39 >> (0x1u & 31u); // b61c
                v34 = v34 >> (0x1u & 31u); // b620
                v35 = v35 >> (0x1u & 31u); // b624
                v36 = v36 >> (0x1u & 31u); // b628
                v40 = asuint(tex(e_0_6a0).Load(int3(int2(v34, v37), 0)).x); // b630
                v41 = asuint(tex(e_0_6a0).Load(int3(int2(v39, v38), 0)).x); // b63c
                v42 = asuint(tex(e_0_6a0).Load(int3(int2(v36, v35), 0)).x); // b648
                v38 = utex(e_0_6e0).Load(int3(int2(v39, v38), 0)).x; // b654
                v39 = asuint(tex(e_0_6a0).Load(int3(int2(v34, v35), 0)).x); // b660
                v37 = utex(e_0_6e0).Load(int3(int2(v34, v37), 0)).x; // b66c
                v36 = utex(e_0_6e0).Load(int3(int2(v36, v35), 0)).x; // b678
                v34 = utex(e_0_6e0).Load(int3(int2(v34, v35), 0)).x; // b684
                v30 = utex(e_0_6e0).Load(int3(int2(v30, v43), 0)).x; // b690
                v40 = asuint((1.0f / abs(asfloat(v40)))); // b6a0
                v35 = asuint((1.0f / abs(asfloat(v41)))); // b6ac
                v43 = (v37 >> 13u) & 0x1u; // b6b8
                v44 = (v36 >> 13u) & 0x1u; // b6c4
                v36 = asuint(float(v36 & 0xffu)); // b6cc
                v45 = (v34 >> 13u) & 0x1u; // b6d4
                v41 = asuint((1.0f / abs(asfloat(v42)))); // b6dc
                v40 = asuint(mad((-abs(asfloat(v33))), asfloat(v40), 1.0f)); // b6e4
                v42 = asuint(float(v38 & 0xffu)); // b6ec
                v38 = (v38 >> 13u) & 0x1u; // b6f0
                v43 = asuint(float(v43 & 0xffu)); // b6f8
                v35 = asuint(mad((-abs(asfloat(v33))), asfloat(v35), 1.0f)); // b6fc
                v39 = asuint((1.0f / abs(asfloat(v39)))); // b704
                m8 = (0.075f > abs(asfloat(v40))); // b70c
                v38 = asuint(float(v38 & 0xffu)); // b718
                v40 = asuint(mad((-abs(asfloat(v33))), asfloat(v41), 1.0f)); // b71c
                m2 = (0.075f > abs(asfloat(v35))); // b724
                v35 = asuint(float(v37 & 0xffu)); // b730
                v37 = asuint((0.003921569f * asfloat(v42))); // b734
                v41 = m8 ? 0x3f800000u : 0x0u; // b73c
                v38 = asuint((asfloat(v43) + asfloat(v38))); // b744
                v42 = m2 ? 0x3f800000u : 0x0u; // b748
                m2 = (0.075f > abs(asfloat(v40))); // b750
                v33 = asuint(mad((-abs(asfloat(v33))), asfloat(v39), 1.0f)); // b75c
                v35 = asuint((0.003921569f * asfloat(v35))); // b764
                v37 = asuint((asfloat(v37) * asfloat(v37))); // b76c
                v39 = asuint((asfloat(v41) + asfloat(v42))); // b770
                v40 = m2 ? 0x3f800000u : 0x0u; // b774
                m2 = (0.075f > abs(asfloat(v33))); // b77c
                v43 = asuint(float(v44 & 0xffu)); // b788
                v33 = asuint(float(v34 & 0xffu)); // b78c
                v34 = asuint((0.003921569f * asfloat(v36))); // b790
                v36 = asuint((asfloat(v37) * asfloat(v42))); // b798
                v35 = asuint((asfloat(v35) * asfloat(v35))); // b79c
                v37 = m2 ? 0x3f800000u : 0x0u; // b7a0
                v39 = asuint((asfloat(v39) + asfloat(v40))); // b7a8
                v42 = v30 >> (0xdu & 31u); // b7b0
                v44 = asuint(float(v45 & 0xffu)); // b7b4
                v38 = asuint((asfloat(v38) + asfloat(v43))); // b7b8
                v30 = asuint(float(v30 & 0xffu)); // b7bc
                v33 = asuint((0.003921569f * asfloat(v33))); // b7c0
                v36 = asuint(mad(asfloat(v35), asfloat(v41), asfloat(v36))); // b7c8
                v35 = asuint((asfloat(v39) + asfloat(v37))); // b7cc
                v34 = asuint((asfloat(v34) * asfloat(v34))); // b7d0
                v39 = 0x1u & v42; // b7d4
                v38 = asuint((asfloat(v38) + asfloat(v44))); // b7d8
                v30 = asuint((0.003921569f * asfloat(v30))); // b7dc
                v33 = asuint((asfloat(v33) * asfloat(v33))); // b7e4
                v36 = asuint(mad(asfloat(v34), asfloat(v40), asfloat(v36))); // b7e8
                v41 = asuint((1.0f / asfloat(v35))); // b7ec
                vcc = (0x1u == v39); // b7f0
                m2 = (0.0f < asfloat(v38)); // b7f4
                v30 = asuint((asfloat(v30) * asfloat(v30))); // b7fc
                v36 = asuint(mad(asfloat(v33), asfloat(v37), asfloat(v36))); // b800
                vcc = (vcc || m2); // b804
                m2 = (0.0f == asfloat(v35)); // b808
                v30 = vcc ? 0x0u : v30; // b810
                v33 = asuint(mul_leg(asfloat(v36), asfloat(v41))); // b818
                v30 = m2 ? v30 : v33; // b81c
                v14 = asuint(saturate((asfloat(v30) + asfloat(v14)))); // b824
                v14 = vcc ? v30 : v14; // b82c
            }
            v15 = asuint((asfloat(v14) * asfloat(v15))); // b868
            v13 = asuint((asfloat(v14) * asfloat(v13))); // b86c
        }
        vcc = (0.0001f < asfloat(v15)); // b870
        m2 = (0.0001f < asfloat(v13)); // b878
        m2 = (vcc || m2); // b884
        m30 = true; // b888
        g19t = m2;
    }
    if (g19t)
    {
        v14 = v27 >> (0x3u & 31u); // b8a0
        v30 = 0x3u & v27; // b8a4
        v13 = asuint(saturate(mad(asfloat(v12), -2.0f, 1.0f))); // b8a8
        v12 = asuint((asfloat(v24) * asfloat(v18))); // b8b0
        v14 = 0x1u & v14; // b8b4
        vcc = (0x1u == v30); // b8b8
        m2 = (0.0f == asfloat(v13)); // b8bc
        v30 = asuint((asfloat(v26) * asfloat(v18))); // b8c4
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // b8cc
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // b8d4
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // b8dc
        m8 = (0x1u == v14); // b8e8
        v14 = asuint((asfloat(v25) * asfloat(v18))); // b8f0
        m10 = (vcc || m8); // b8f4
        vcc = (m10 && m2); // b8f8
        v21 = asuint(mad(asfloat(s19), asfloat(v12), asfloat(v21))); // b900
        v19 = asuint(mad(asfloat(s19), asfloat(v14), asfloat(v19))); // b904
        v20 = asuint(mad(asfloat(s19), asfloat(v30), asfloat(v20))); // b908
        scc = s20 != 0x0u; // b90c
        m32 = scc; // b910
        m10 = true; // b914
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // b928
            v12 = s15; // b934
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // b94c
            v12 = asuint(mad(asfloat(s15), asfloat(v13), asfloat(s17))); // b958
        }
        v33 = s16; // b964
        v14 = s18; // b968
        m10 = true; // b96c
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // b980
            v14 = s15; // b98c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // b9a4
            v14 = asuint(mad(asfloat(s15), asfloat(v13), asfloat(v14))); // b9b0
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // b9c4
        m10 = true; // b9cc
        if (vcc)
        {
            v30 = s18; // b9d8
        }
        else
        {
            v30 = asuint(mad(asfloat(s17), asfloat(v13), asfloat(s16))); // b9e8
        }
        m10 = true; // b9f4
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // ba0c
            v34 = s15; // ba18
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // ba34
            v34 = asuint(mad(asfloat(s15), asfloat(v13), asfloat(v33))); // ba40
        }
        m10 = !m2; // ba4c
        cnd = m10; // ba50
        m10 = true; // ba50
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ba64
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // ba6c
            v33 = asuint((asfloat(s17) - asfloat(s16))); // ba78
            v35 = asuint((asfloat(v18) - asfloat(s16))); // ba80
            v36 = asuint((asfloat(s18) - asfloat(v30))); // ba84
            v37 = asuint((asfloat(s19) - asfloat(v34))); // ba88
            v38 = asuint((asfloat(s15) - asfloat(v14))); // ba8c
            v33 = asuint((1.0f / asfloat(v33))); // ba90
            v33 = asuint(saturate(mul_leg(asfloat(v35), asfloat(v33)))); // ba94
            v35 = asuint((asfloat(v33) * asfloat(v33))); // ba9c
            v33 = asuint(mad(-2.0f, asfloat(v33), 3.0f)); // baa0
            v33 = asuint((asfloat(v35) * asfloat(v33))); // baa8
            v14 = asuint(mad(asfloat(v38), asfloat(v33), asfloat(v14))); // baac
            v34 = asuint(mad(asfloat(v37), asfloat(v33), asfloat(v34))); // bab0
            v30 = asuint(mad(asfloat(v33), asfloat(v36), asfloat(v30))); // bab4
        }
        v33 = 0x3f666666u; // babc
        m8 = !m8; // bac4
        m16 = true; // bacc
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // bae0
            v33 = s8; // baec
        }
        v27 = v27 >> (0x6u & 31u); // baf4
        v27 = 0x1u & v27; // baf8
        m8 = (0x1u == v27); // bafc
        m8 = (m8 || vcc); // bb04
        m16 = true; // bb08
        if (m8)
        {
            v27 = asuint((asfloat(v29) * asfloat(v25))); // bb10
            s8 = 0x3ba3d70au; // bb14
            v35 = asuint(mad(0.005f, asfloat(v32), asfloat(s8))); // bb1c
            v27 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v27))); // bb28
            v27 = asuint(mad(asfloat(v17), asfloat(v26), asfloat(v27))); // bb2c
            v27 = asuint((asfloat(v27) * asfloat(v27))); // bb30
            v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // bb34
            v27 = asuint((asfloat(v27) * asfloat(v35))); // bb3c
            v21 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v21))); // bb40
            v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // bb44
            v20 = asuint(mad(asfloat(v27), asfloat(v17), asfloat(v20))); // bb48
        }
        else
        {
            v27 = 0xc20u & v28; // bb54
            m10 = (0x5u != v31); // bb5c
            m8 = (0x0u == v27); // bb64
            m0 = (m0 && m8); // bb6c
            m0 = (m0 && m10); // bb70
            cnd = m0; // bb74
            m0 = true; // bb74
            if (cnd)
            {
                v27 = asuint((asfloat(v29) * asfloat(v25))); // bb78
                s8 = 0x3ba3d70au; // bb7c
                v28 = asuint(mad(0.005f, asfloat(v32), asfloat(s8))); // bb84
                v27 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v27))); // bb90
                v27 = asuint(mad(asfloat(v17), asfloat(v26), asfloat(v27))); // bb94
                v27 = asuint((asfloat(v27) * asfloat(v27))); // bb98
                v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // bb9c
                v27 = asuint((asfloat(v27) * asfloat(v28))); // bba4
                v21 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v21))); // bba8
                v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // bbac
                v20 = asuint(mad(asfloat(v27), asfloat(v17), asfloat(v20))); // bbb0
            }
            else
            {
                s8 = 0x3ba3d70au; // bb7c
            }
        }
        v17 = 0x3ecccccdu; // bbc0
        v17 = vcc ? v17 : 0x40200000u; // bbc8
        v17 = asuint(max(asfloat(v18), asfloat(v17))); // bbd0
        v22 = asuint((asfloat(v17) * asfloat(v34))); // bbd4
        v17 = asuint(sqrt(asfloat(v14))); // bbd8
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // bbe0
        cnd = m2; // bbe8
        m2 = true; // bbe8
        if (cnd)
        {
            v13 = 0x3e4ccccdu; // bbf0
            v27 = s8; // bbfc
            v13 = vcc ? v13 : 0x41000000u; // bc00
            v13 = asuint(min(asfloat(v13), asfloat(v22))); // bc08
        }
        else
        {
            v14 = asuint(mad(0.65f, asfloat(v13), 1.0f)); // bc14
            s0 = s8 & 0xffffffefu; // bc24
            scc = s0 != 0u; // bc24
            v27 = s0; // bc2c
            m0 = (asfloat(v13) > asfloat(v32)); // bc30
            v14 = asuint(mad(asfloat(v22), asfloat(v14), -8.0f)); // bc38
            v27 = m0 ? v27 : s8; // bc40
            v13 = asuint(mad(asfloat(v14), asfloat(v13), 8.0f)); // bc48
        }
        v14 = asuint((asfloat(s13) * asfloat(v25))); // bc54
        v28 = 0xfffffffdu + v31; // bc58
        v22 = asuint((asfloat(s12) * asfloat(v13))); // bc5c
        v25 = asuint((asfloat(s14) * asfloat(v13))); // bc60
        m8 = !vcc; // bc68
        v14 = asuint(mad(asfloat(s12), asfloat(v24), asfloat(v14))); // bc6c
        m0 = (0x1u < v28); // bc70
        v24 = asuint((asfloat(s13) * asfloat(v13))); // bc78
        v14 = asuint(mad(asfloat(s14), asfloat(v26), asfloat(v14))); // bc7c
        m0 = (m0 && m8); // bc80
        m2 = (asfloat(0x80000000u) > asfloat(v14)); // bc84
        v14 = 0x3c4ccccdu; // bc90
        v13 = m2 ? 0x3f800000u : 0x0u; // bc98
        m8 = true; // bca0
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // bcb4
            v14 = s0; // bcc0
        }
        v22 = asuint((asfloat(v21) - asfloat(v22))); // bce0
        v24 = asuint((asfloat(v19) - asfloat(v24))); // bce4
        v36 = m32 ? 0x40000000u : 0x3f800000u; // bce8
        v25 = asuint((asfloat(v20) - asfloat(v25))); // bcf0
        v28 = 0x40c00000u; // bcf4
        v35 = v27 >> (0x2u & 31u); // bcfc
        v37 = v27 >> (0x9u & 31u); // bd00
        v26 = 0x3f933333u; // bd04
        v29 = v4; // bd0c
        v28 = vcc ? v28 : 0x42000000u; // bd10
        v37 = 0x1u & v37; // bd18
        v28 = asuint((1.0f / asfloat(v28))); // bd1c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // bd24
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // bd24
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // bd24
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // bd24
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s36 = t.x; s37 = t.y; } // bd2c
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s32 = t.x; s33 = t.y; } // bd34
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s34 = t.x; s35 = t.y; } // bd3c
        v31 = asuint((asfloat(s11) * asfloat(v22))); // bd48
        v34 = asuint((asfloat(s9) * asfloat(v22))); // bd4c
        v38 = asuint((asfloat(s8) * asfloat(v22))); // bd50
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s8 = t.x; s9 = t.y; } // bd54
        v40 = asuint((asfloat(s37) * asfloat(v21))); // bd5c
        v31 = asuint(mad(asfloat(s15), asfloat(v24), asfloat(v31))); // bd60
        v34 = asuint(mad(asfloat(s13), asfloat(v24), asfloat(v34))); // bd64
        v38 = asuint(mad(asfloat(s12), asfloat(v24), asfloat(v38))); // bd68
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s0 = t.x; s1 = t.y; } // bd6c
        v22 = asuint((asfloat(s10) * asfloat(v22))); // bd74
        v31 = asuint(mad(asfloat(s19), asfloat(v25), asfloat(v31))); // bd78
        v34 = asuint(mad(asfloat(s17), asfloat(v25), asfloat(v34))); // bd7c
        v38 = asuint(mad(asfloat(s16), asfloat(v25), asfloat(v38))); // bd80
        v40 = asuint(mad(asfloat(s33), asfloat(v19), asfloat(v40))); // bd84
        v21 = asuint((asfloat(s36) * asfloat(v21))); // bd88
        v31 = asuint((asfloat(s23) + asfloat(v31))); // bd8c
        v34 = asuint(((-asfloat(s21)) - asfloat(v34))); // bd90
        v38 = asuint((asfloat(s20) + asfloat(v38))); // bd98
        v22 = asuint(mad(asfloat(s14), asfloat(v24), asfloat(v22))); // bd9c
        v40 = asuint(mad(asfloat(s35), asfloat(v20), asfloat(v40))); // bda0
        v39 = asuint((1.0f / asfloat(v31))); // bda4
        v41 = asuint(((asfloat(v34) + asfloat(v31)) * 0.5f)); // bda8
        v38 = asuint(((asfloat(v38) + asfloat(v31)) * 0.5f)); // bdb0
        v21 = asuint(mad(asfloat(s32), asfloat(v19), asfloat(v21))); // bdb8
        v22 = asuint(mad(asfloat(s18), asfloat(v25), asfloat(v22))); // bdbc
        v24 = asuint((asfloat(s9) + asfloat(v40))); // bdc4
        v21 = asuint(mad(asfloat(s34), asfloat(v20), asfloat(v21))); // bdc8
        v20 = asuint((asfloat(s22) + asfloat(v22))); // bdcc
        v31 = asuint(mad(asfloat(v41), asfloat(v39), (-asfloat(v4)))); // bdd0
        v19 = asuint(mad(asfloat(v38), asfloat(v39), (-asfloat(v23)))); // bdd8
        v25 = asuint((1.0f / asfloat(v24))); // bde0
        v24 = 0x1u & v35; // bde4
        v43 = asuint((asfloat(s8) + asfloat(v21))); // bde8
        v31 = asuint(mul_leg(asfloat(v31), asfloat(v28))); // bdec
        v34 = asuint(mul_leg(asfloat(v19), asfloat(v28))); // bdf0
        v35 = asuint(mul_leg(asfloat(v20), asfloat(v39))); // bdf4
        v22 = 0xffffffffu; // bdf8
        v19 = asuint((asfloat(s1) * asfloat(v31))); // bdfc
        v40 = asuint((asfloat(s0) * asfloat(v34))); // be00
        m0 = (0x1u == v24); // be08
        v20 = asuint(mad(asfloat(v25), (-asfloat(v43)), asfloat(v35))); // be10
        v42 = asuint((asfloat(v19) * asfloat(v19))); // be18
        v19 = vcc ? v26 : 0x3fa00000u; // be1c
        v21 = m0 ? v30 : v12; // be24
        v30 = asuint(mul_leg(asfloat(v20), asfloat(v28))); // be2c
        v24 = m0 ? v33 : v17; // be30
        v42 = asuint(mad(asfloat(v40), asfloat(v40), asfloat(v42))); // be38
        v33 = asuint(mul_leg(asfloat(v43), asfloat(v25))); // be3c
        v20 = asuint((asfloat(v34) * asfloat(v36))); // be40
        v25 = asuint(mul_leg(asfloat(v38), asfloat(v39))); // be44
        v26 = asuint(mul_leg(asfloat(v41), asfloat(v39))); // be48
        v40 = asuint(rsqrt(asfloat(v42))); // be4c
        v42 = asuint((asfloat(v31) * asfloat(v36))); // be50
        v36 = asuint((asfloat(v30) * asfloat(v36))); // be54
        m0 = true; // be58
        v23 = asuint(mad(asfloat(v20), asfloat(v40), asfloat(v23))); // be5c
        v29 = asuint(mad(asfloat(v42), asfloat(v40), asfloat(v29))); // be60
        v33 = asuint(mad(asfloat(v36), asfloat(v40), asfloat(v33))); // be64
        v20 = 0x3f800000u; // be68
        if (0x1u == v37)
        {
            v20 = asuint((asfloat(v35) - asfloat(v33))); // be70
            v22 = asuint((asfloat(v33) - asfloat(v20))); // be74
            v20 = asuint(max(abs(asfloat(v20)), asfloat(v22))); // be78
            v22 = 0x0u; // be80
        }
        v36 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v23))); // be90
        v37 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v29))); // be98
        v38 = 0x20u & v27; // bea0
        v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v33))); // bea4
        m24 = true; // beac
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // beb4
        s1 = 0xc00000u; // bebc
        s2 = 0x14000000u; // bec4
        s3 = 0x0u; // bec8
        s32 = s0 << 0x5u; // bed0
        s0 = 0x1b6u; // bed4
        h8 = s32; // bed8
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v36), asfloat(v37)), 0.0f).x); // bee4
        vcc = (0.0f > asfloat(v36)); // bef4
        v36 = 0x7fffffffu & v36; // bef8
        v37 = vcc ? v17 : v24; // bf00
        g20t = (0x0u == v38);
        g20f = !((0x0u == v38));
    }
    if (g20t)
    {
        m26 = true; // bf0c
        if (0xffffffffu == v22)
        {
            v26 = vcc ? v21 : v12; // bf20
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // bf28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // bf28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // bf28
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // bf28
            m2 = true; // bf30
            v25 = asuint((asfloat(s23) + 1.0f)); // bf38
            v38 = asuint((asfloat(v25) - asfloat(v36))); // bf40
            v39 = asuint((asfloat(v25) - asfloat(v35))); // bf44
            v25 = 0x3f800000u; // bf48
            v26 = asuint((asfloat(v26) * asfloat(v38))); // bf4c
            if (asfloat(v39) < asfloat(v26))
            {
                m0 = (asfloat(v36) < asfloat(v35)); // bf54
                v25 = m0 ? 0x0u : 0xbf800000u; // bf5c
                v25 = asuint(mad(asfloat(v25), asfloat(v37), 1.0f)); // bf64
            }
            else
            {
                m0 = false; // bf54
            }
            m0 = false; // bf84
        }
        else
        {
            v35 = asuint(mad(asfloat(v20), asfloat(v28), asfloat(v35))); // bf74
            v25 = asuint(mul_leg(asfloat(v20), asfloat(v28))); // bf78
            v26 = asuint((asfloat(v35) - asfloat(v36))); // bf7c
            v35 = asuint((1.0f - asfloat(v37))); // bf80
            m0 = (abs(asfloat(v26)) < asfloat(v25)); // bf84
            v25 = m0 ? v35 : 0x3f800000u; // bf8c
        }
        h8 = s32; // bf98
        v26 = asuint((asfloat(v23) + asfloat(v34))); // bfa0
        v34 = asuint((asfloat(v34) * asfloat(v19))); // bfa4
        v29 = asuint((asfloat(v29) + asfloat(v31))); // bfa8
        v35 = asuint((asfloat(v31) * asfloat(v19))); // bfac
        s0 = 0x1b6u; // bfb0
        s1 = 0xc00000u; // bfb4
        v23 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v26))); // bfbc
        s2 = 0x14000000u; // bfc4
        v31 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v29))); // bfc8
        s3 = 0x0u; // bfd0
        v36 = asuint((asfloat(v30) * asfloat(v19))); // bfd4
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v31)), 0.0f).x); // bfdc
        v31 = asuint((asfloat(v33) + asfloat(v30))); // bfe8
        v23 = asuint(mul_leg(asfloat(v28), asfloat(v19))); // bfec
        m2 = true; // bff0
        v33 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v31))); // bff4
        m0 = (0.0f > asfloat(v37)); // c000
        v30 = 0x7fffffffu & v37; // c008
        v28 = m0 ? v17 : v24; // c010
        if (0xffffffffu == v22)
        {
            v38 = m0 ? v21 : v12; // c028
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c034
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c034
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c034
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c034
            m8 = true; // c040
            v37 = asuint((asfloat(s23) + 1.0f)); // c044
            v39 = asuint((asfloat(v37) - asfloat(v30))); // c04c
            v40 = asuint((asfloat(v37) - asfloat(v33))); // c050
            v37 = 0x3f800000u; // c054
            v38 = asuint((asfloat(v38) * asfloat(v39))); // c058
            if (asfloat(v40) < asfloat(v38))
            {
                m0 = (asfloat(v30) < asfloat(v33)); // c060
                v30 = m0 ? 0x0u : 0xbf800000u; // c068
                v37 = asuint(mad(asfloat(v30), asfloat(v28), 1.0f)); // c070
            }
            else
            {
                m0 = false; // c060
            }
            m0 = false; // c090
        }
        else
        {
            v33 = asuint(mad(asfloat(v20), asfloat(v23), asfloat(v33))); // c080
            v37 = asuint((asfloat(v20) * asfloat(v23))); // c084
            v28 = asuint((1.0f - asfloat(v28))); // c088
            v30 = asuint((asfloat(v33) - asfloat(v30))); // c08c
            m0 = (abs(asfloat(v30)) < asfloat(v37)); // c090
            v37 = m0 ? v28 : 0x3f800000u; // c098
        }
        h8 = s32; // c0a4
        v29 = asuint((asfloat(v29) + asfloat(v35))); // c0ac
        v35 = asuint((asfloat(v35) * asfloat(v19))); // c0b0
        v28 = asuint((asfloat(v26) + asfloat(v34))); // c0b4
        v33 = asuint((asfloat(v34) * asfloat(v19))); // c0b8
        s0 = 0x1b6u; // c0bc
        s1 = 0xc00000u; // c0c0
        v30 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v29))); // c0c8
        s2 = 0x14000000u; // c0d0
        v26 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v28))); // c0d4
        s3 = 0x0u; // c0dc
        v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v30)), 0.0f).x); // c0e4
        v30 = asuint((asfloat(v31) + asfloat(v36))); // c0f0
        v36 = asuint((asfloat(v36) * asfloat(v19))); // c0f4
        v26 = asuint((asfloat(v37) * asfloat(v25))); // c0f8
        v37 = asuint((asfloat(v23) * asfloat(v19))); // c0fc
        m2 = true; // c100
        v25 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v30))); // c104
        m0 = (0.0f > asfloat(v34)); // c110
        v31 = 0x7fffffffu & v34; // c118
        v23 = m0 ? v17 : v24; // c120
        if (0xffffffffu == v22)
        {
            v38 = m0 ? v21 : v12; // c138
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c144
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c144
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c144
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c144
            m8 = true; // c150
            v34 = asuint((asfloat(s23) + 1.0f)); // c154
            v39 = asuint((asfloat(v34) - asfloat(v31))); // c15c
            v34 = asuint((asfloat(v34) - asfloat(v25))); // c160
            v38 = asuint((asfloat(v38) * asfloat(v39))); // c164
            v39 = 0x3f800000u; // c168
            if (asfloat(v34) < asfloat(v38))
            {
                m0 = (asfloat(v31) < asfloat(v25)); // c170
                v25 = m0 ? 0x0u : 0xbf800000u; // c178
                v39 = asuint(mad(asfloat(v25), asfloat(v23), 1.0f)); // c180
            }
            else
            {
                m0 = false; // c170
            }
            m0 = false; // c1a0
        }
        else
        {
            v25 = asuint(mad(asfloat(v20), asfloat(v37), asfloat(v25))); // c190
            v34 = asuint((asfloat(v20) * asfloat(v37))); // c194
            v23 = asuint((1.0f - asfloat(v23))); // c198
            v25 = asuint((asfloat(v25) - asfloat(v31))); // c19c
            m0 = (abs(asfloat(v25)) < asfloat(v34)); // c1a0
            v39 = m0 ? v23 : 0x3f800000u; // c1a8
        }
        h8 = s32; // c1b4
        v38 = asuint((asfloat(v29) + asfloat(v35))); // c1bc
        v31 = asuint((asfloat(v28) + asfloat(v33))); // c1c0
        v34 = asuint((asfloat(v33) * asfloat(v19))); // c1c4
        v33 = asuint((asfloat(v35) * asfloat(v19))); // c1c8
        s0 = 0x1b6u; // c1cc
        s1 = 0xc00000u; // c1d0
        s2 = 0x14000000u; // c1d8
        v23 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v31))); // c1dc
        v25 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v38))); // c1e4
        s3 = 0x0u; // c1ec
        v29 = asuint((asfloat(v36) * asfloat(v19))); // c1f0
        v28 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // c1f8
        v25 = asuint((asfloat(v30) + asfloat(v36))); // c204
        v23 = asuint((asfloat(v26) * asfloat(v39))); // c208
        v30 = asuint((asfloat(v37) * asfloat(v19))); // c20c
        m2 = true; // c210
        v26 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v25))); // c214
        m0 = (0.0f > asfloat(v28)); // c220
        v36 = 0x7fffffffu & v28; // c228
        v28 = m0 ? v17 : v24; // c230
        if (0xffffffffu == v22)
        {
            v37 = m0 ? v21 : v12; // c248
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c254
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c254
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c254
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c254
            m8 = true; // c260
            v35 = asuint((asfloat(s23) + 1.0f)); // c264
            v39 = asuint((asfloat(v35) - asfloat(v36))); // c26c
            v40 = asuint((asfloat(v35) - asfloat(v26))); // c270
            v35 = 0x3f800000u; // c274
            v37 = asuint((asfloat(v37) * asfloat(v39))); // c278
            if (asfloat(v40) < asfloat(v37))
            {
                m0 = (asfloat(v36) < asfloat(v26)); // c280
                v26 = m0 ? 0x0u : 0xbf800000u; // c288
                v35 = asuint(mad(asfloat(v26), asfloat(v28), 1.0f)); // c290
            }
            else
            {
                m0 = false; // c280
            }
            m0 = false; // c2b0
        }
        else
        {
            v26 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v26))); // c2a0
            v35 = asuint((asfloat(v20) * asfloat(v30))); // c2a4
            v28 = asuint((1.0f - asfloat(v28))); // c2a8
            v26 = asuint((asfloat(v26) - asfloat(v36))); // c2ac
            m0 = (abs(asfloat(v26)) < asfloat(v35)); // c2b0
            v35 = m0 ? v28 : 0x3f800000u; // c2b8
        }
        h8 = s32; // c2c4
        v28 = asuint((asfloat(v33) * asfloat(v19))); // c2cc
        v33 = asuint((asfloat(v38) + asfloat(v33))); // c2d0
        v26 = asuint((asfloat(v34) * asfloat(v19))); // c2d4
        v31 = asuint((asfloat(v31) + asfloat(v34))); // c2d8
        s3 = 0x0u; // c2dc
        s2 = 0x14000000u; // c2e0
        v36 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v33))); // c2e4
        s1 = 0xc00000u; // c2ec
        v34 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v31))); // c2f4
        s0 = 0x1b6u; // c2fc
        v27 = 0x10u & v27; // c300
        v30 = asuint((asfloat(v30) * asfloat(v19))); // c304
        m26 = true; // c308
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v36)), 0.0f).x); // c310
        m0 = (0x0u == v27); // c31c
        v27 = asuint((asfloat(v29) * asfloat(v19))); // c324
        v34 = asuint((asfloat(v25) + asfloat(v29))); // c328
        v29 = asuint((asfloat(v23) * asfloat(v35))); // c32c
        v25 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v34))); // c330
        m2 = (0.0f > asfloat(v36)); // c33c
        v36 = 0x7fffffffu & v36; // c344
        m8 = (m0 || m2); // c34c
        v37 = m8 ? 0x3f800000u : 0x0u; // c350
        v37 = asuint((asfloat(v37) * asfloat(v24))); // c358
        v23 = m2 ? v17 : v37; // c35c
        if (0xffffffffu == v22)
        {
            v37 = m2 ? v21 : v12; // c374
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c380
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c380
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c380
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c380
            m8 = true; // c38c
            v35 = asuint((asfloat(s23) + 1.0f)); // c390
            v38 = asuint((asfloat(v35) - asfloat(v36))); // c398
            v39 = asuint((asfloat(v35) - asfloat(v25))); // c39c
            v35 = 0x3f800000u; // c3a0
            v37 = asuint((asfloat(v37) * asfloat(v38))); // c3a4
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v36) < asfloat(v25)); // c3ac
                v25 = m2 ? 0x0u : 0xbf800000u; // c3b4
                v35 = asuint(mad(asfloat(v23), asfloat(v25), 1.0f)); // c3bc
            }
            else
            {
                m2 = false; // c3ac
            }
            m2 = false; // c3dc
        }
        else
        {
            v25 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v25))); // c3cc
            v35 = asuint((asfloat(v20) * asfloat(v30))); // c3d0
            v23 = asuint((1.0f - asfloat(v23))); // c3d4
            v25 = asuint((asfloat(v25) - asfloat(v36))); // c3d8
            m2 = (abs(asfloat(v25)) < asfloat(v35)); // c3dc
            v35 = m2 ? v23 : 0x3f800000u; // c3e4
        }
        h8 = s32; // c3f0
        v25 = asuint((asfloat(v28) * asfloat(v19))); // c3f8
        v33 = asuint((asfloat(v33) + asfloat(v28))); // c3fc
        v23 = asuint((asfloat(v26) * asfloat(v19))); // c400
        v31 = asuint((asfloat(v31) + asfloat(v26))); // c404
        s19 = 0x0u; // c408
        s18 = 0x14000000u; // c40c
        v28 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v33))); // c410
        s17 = 0xc00000u; // c418
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v31))); // c420
        s16 = 0x1b6u; // c428
        v34 = asuint((asfloat(v34) + asfloat(v27))); // c42c
        v30 = asuint((asfloat(v30) * asfloat(v19))); // c430
        m26 = true; // c434
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v28)), 0.0f).x); // c43c
        v26 = asuint((asfloat(v27) * asfloat(v19))); // c448
        v36 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v34))); // c44c
        m2 = (0.0f > asfloat(v37)); // c458
        m8 = (m0 || m2); // c460
        v28 = m8 ? 0x3f800000u : 0x0u; // c464
        v27 = asuint((asfloat(v28) * asfloat(v24))); // c46c
        v28 = asuint((asfloat(v29) * asfloat(v35))); // c470
        v35 = 0x7fffffffu & v37; // c474
        v27 = m2 ? v17 : v27; // c47c
        if (0xffffffffu == v22)
        {
            v37 = m2 ? v21 : v12; // c494
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c4a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c4a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c4a0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c4a0
            m8 = true; // c4ac
            v29 = asuint((asfloat(s23) + 1.0f)); // c4b0
            v38 = asuint((asfloat(v29) - asfloat(v35))); // c4b8
            v39 = asuint((asfloat(v29) - asfloat(v36))); // c4bc
            v29 = 0x3f800000u; // c4c0
            v37 = asuint((asfloat(v37) * asfloat(v38))); // c4c4
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v35) < asfloat(v36)); // c4cc
                v29 = m2 ? 0x0u : 0xbf800000u; // c4d4
                v29 = asuint(mad(asfloat(v27), asfloat(v29), 1.0f)); // c4dc
            }
            else
            {
                m2 = false; // c4cc
            }
            m2 = false; // c4fc
        }
        else
        {
            v36 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v36))); // c4ec
            v29 = asuint((asfloat(v20) * asfloat(v30))); // c4f0
            v27 = asuint((1.0f - asfloat(v27))); // c4f4
            v35 = asuint((asfloat(v36) - asfloat(v35))); // c4f8
            m2 = (abs(asfloat(v35)) < asfloat(v29)); // c4fc
            v29 = m2 ? v27 : 0x3f800000u; // c504
        }
        h8 = s32; // c510
        v27 = asuint((asfloat(v25) * asfloat(v19))); // c518
        v33 = asuint((asfloat(v33) + asfloat(v25))); // c51c
        v25 = asuint((asfloat(v23) * asfloat(v19))); // c520
        v31 = asuint((asfloat(v31) + asfloat(v23))); // c524
        s19 = 0x0u; // c528
        s18 = 0x14000000u; // c52c
        v35 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v33))); // c530
        s17 = 0xc00000u; // c538
        v23 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v31))); // c540
        s16 = 0x1b6u; // c548
        v34 = asuint((asfloat(v34) + asfloat(v26))); // c54c
        v30 = asuint((asfloat(v30) * asfloat(v19))); // c550
        v29 = asuint((asfloat(v28) * asfloat(v29))); // c554
        m26 = true; // c558
        v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v35)), 0.0f).x); // c560
        v23 = asuint((asfloat(v26) * asfloat(v19))); // c56c
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v34))); // c570
        m2 = (0.0f > asfloat(v35)); // c57c
        m8 = (m0 || m2); // c584
        v36 = m8 ? 0x3f800000u : 0x0u; // c588
        v37 = asuint((asfloat(v36) * asfloat(v24))); // c590
        v36 = 0x7fffffffu & v35; // c594
        v28 = m2 ? v17 : v37; // c59c
        if (0xffffffffu == v22)
        {
            v37 = m2 ? v21 : v12; // c5b4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c5c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c5c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c5c0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c5c0
            m8 = true; // c5cc
            v35 = asuint((asfloat(s23) + 1.0f)); // c5d0
            v38 = asuint((asfloat(v35) - asfloat(v36))); // c5d8
            v39 = asuint((asfloat(v35) - asfloat(v26))); // c5dc
            v35 = 0x3f800000u; // c5e0
            v37 = asuint((asfloat(v37) * asfloat(v38))); // c5e4
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v36) < asfloat(v26)); // c5ec
                v26 = m2 ? 0x0u : 0xbf800000u; // c5f4
                v35 = asuint(mad(asfloat(v28), asfloat(v26), 1.0f)); // c5fc
            }
            else
            {
                m2 = false; // c5ec
            }
            m2 = false; // c61c
        }
        else
        {
            v26 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v26))); // c60c
            v35 = asuint((asfloat(v20) * asfloat(v30))); // c610
            v28 = asuint((1.0f - asfloat(v28))); // c614
            v26 = asuint((asfloat(v26) - asfloat(v36))); // c618
            m2 = (abs(asfloat(v26)) < asfloat(v35)); // c61c
            v35 = m2 ? v28 : 0x3f800000u; // c624
        }
        h8 = s32; // c630
        v28 = asuint((asfloat(v27) * asfloat(v19))); // c638
        v33 = asuint((asfloat(v33) + asfloat(v27))); // c63c
        v26 = asuint((asfloat(v25) * asfloat(v19))); // c640
        v31 = asuint((asfloat(v31) + asfloat(v25))); // c644
        s19 = 0x0u; // c648
        s18 = 0x14000000u; // c64c
        v27 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v33))); // c650
        s17 = 0xc00000u; // c658
        v25 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v31))); // c660
        s16 = 0x1b6u; // c668
        v34 = asuint((asfloat(v34) + asfloat(v23))); // c66c
        v30 = asuint((asfloat(v30) * asfloat(v19))); // c670
        v29 = asuint((asfloat(v29) * asfloat(v35))); // c674
        m26 = true; // c678
        v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v27)), 0.0f).x); // c680
        v25 = asuint((asfloat(v23) * asfloat(v19))); // c68c
        v23 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v34))); // c690
        m2 = (0.0f > asfloat(v27)); // c69c
        m8 = (m0 || m2); // c6a4
        v36 = m8 ? 0x3f800000u : 0x0u; // c6a8
        v37 = asuint((asfloat(v36) * asfloat(v24))); // c6b0
        v36 = 0x7fffffffu & v27; // c6b4
        v27 = m2 ? v17 : v37; // c6bc
        if (0xffffffffu == v22)
        {
            v37 = m2 ? v21 : v12; // c6d4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c6e0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c6e0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c6e0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c6e0
            m8 = true; // c6ec
            v35 = asuint((asfloat(s23) + 1.0f)); // c6f0
            v38 = asuint((asfloat(v35) - asfloat(v36))); // c6f8
            v39 = asuint((asfloat(v35) - asfloat(v23))); // c6fc
            v35 = 0x3f800000u; // c700
            v37 = asuint((asfloat(v37) * asfloat(v38))); // c704
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v36) < asfloat(v23)); // c70c
                v23 = m2 ? 0x0u : 0xbf800000u; // c714
                v35 = asuint(mad(asfloat(v27), asfloat(v23), 1.0f)); // c71c
            }
            else
            {
                m2 = false; // c70c
            }
            m2 = false; // c73c
        }
        else
        {
            v23 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v23))); // c72c
            v35 = asuint((asfloat(v20) * asfloat(v30))); // c730
            v27 = asuint((1.0f - asfloat(v27))); // c734
            v23 = asuint((asfloat(v23) - asfloat(v36))); // c738
            m2 = (abs(asfloat(v23)) < asfloat(v35)); // c73c
            v35 = m2 ? v27 : 0x3f800000u; // c744
        }
        h8 = s32; // c750
        v27 = asuint((asfloat(v28) * asfloat(v19))); // c758
        v28 = asuint((asfloat(v33) + asfloat(v28))); // c75c
        v23 = asuint((asfloat(v26) * asfloat(v19))); // c760
        v31 = asuint((asfloat(v31) + asfloat(v26))); // c764
        s19 = 0x0u; // c768
        s18 = 0x14000000u; // c76c
        v33 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v28))); // c770
        s17 = 0xc00000u; // c778
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v31))); // c780
        s16 = 0x1b6u; // c788
        v30 = asuint((asfloat(v30) * asfloat(v19))); // c78c
        m26 = true; // c790
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v33)), 0.0f).x); // c798
        v26 = asuint((asfloat(v25) * asfloat(v19))); // c7a4
        v33 = asuint((asfloat(v34) + asfloat(v25))); // c7a8
        v25 = asuint((asfloat(v29) * asfloat(v35))); // c7ac
        v34 = asuint(mad(asfloat(v26), asfloat(v32), asfloat(v33))); // c7b0
        m2 = (0.0f > asfloat(v36)); // c7bc
        v35 = 0x7fffffffu & v36; // c7c4
        m8 = (m0 || m2); // c7cc
        v37 = m8 ? 0x3f800000u : 0x0u; // c7d0
        v37 = asuint((asfloat(v37) * asfloat(v24))); // c7d8
        v29 = m2 ? v17 : v37; // c7dc
        if (0xffffffffu == v22)
        {
            v37 = m2 ? v21 : v12; // c7f4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c800
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c800
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c800
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c800
            m8 = true; // c80c
            v36 = asuint((asfloat(s23) + 1.0f)); // c810
            v38 = asuint((asfloat(v36) - asfloat(v35))); // c818
            v39 = asuint((asfloat(v36) - asfloat(v34))); // c81c
            v36 = 0x3f800000u; // c820
            v37 = asuint((asfloat(v37) * asfloat(v38))); // c824
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v35) < asfloat(v34)); // c82c
                v34 = m2 ? 0x0u : 0xbf800000u; // c834
                v36 = asuint(mad(asfloat(v29), asfloat(v34), 1.0f)); // c83c
            }
            else
            {
                m2 = false; // c82c
            }
            m2 = false; // c85c
        }
        else
        {
            v34 = asuint(mad(asfloat(v20), asfloat(v30), asfloat(v34))); // c84c
            v36 = asuint((asfloat(v20) * asfloat(v30))); // c850
            v29 = asuint((1.0f - asfloat(v29))); // c854
            v34 = asuint((asfloat(v34) - asfloat(v35))); // c858
            m2 = (abs(asfloat(v34)) < asfloat(v36)); // c85c
            v36 = m2 ? v29 : 0x3f800000u; // c864
        }
        h8 = s32; // c870
        v29 = asuint((asfloat(v27) * asfloat(v19))); // c878
        v27 = asuint((asfloat(v28) + asfloat(v27))); // c87c
        v34 = asuint((asfloat(v31) + asfloat(v23))); // c880
        v28 = asuint((asfloat(v23) * asfloat(v19))); // c884
        s19 = 0x0u; // c888
        s18 = 0x14000000u; // c88c
        v31 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v27))); // c890
        s17 = 0xc00000u; // c898
        v23 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v34))); // c8a0
        s16 = 0x1b6u; // c8a8
        v33 = asuint((asfloat(v33) + asfloat(v26))); // c8ac
        v35 = asuint((asfloat(v30) * asfloat(v19))); // c8b0
        m26 = true; // c8b4
        v37 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v31)), 0.0f).x); // c8bc
        v23 = asuint((asfloat(v26) * asfloat(v19))); // c8c8
        v26 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v33))); // c8cc
        m2 = (0.0f > asfloat(v37)); // c8d8
        v30 = 0x7fffffffu & v37; // c8e0
        m8 = (m0 || m2); // c8e8
        v31 = m8 ? 0x3f800000u : 0x0u; // c8ec
        v38 = asuint((asfloat(v31) * asfloat(v24))); // c8f4
        v31 = asuint((asfloat(v25) * asfloat(v36))); // c8f8
        v25 = m2 ? v17 : v38; // c8fc
        if (0xffffffffu == v22)
        {
            v37 = m2 ? v21 : v12; // c914
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // c920
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // c920
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // c920
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // c920
            m8 = true; // c92c
            v36 = asuint((asfloat(s23) + 1.0f)); // c930
            v38 = asuint((asfloat(v36) - asfloat(v30))); // c938
            v39 = asuint((asfloat(v36) - asfloat(v26))); // c93c
            v36 = 0x3f800000u; // c940
            v37 = asuint((asfloat(v37) * asfloat(v38))); // c944
            if (asfloat(v39) < asfloat(v37))
            {
                m2 = (asfloat(v30) < asfloat(v26)); // c94c
                v26 = m2 ? 0x0u : 0xbf800000u; // c954
                v36 = asuint(mad(asfloat(v25), asfloat(v26), 1.0f)); // c95c
            }
            else
            {
                m2 = false; // c94c
            }
            m2 = false; // c97c
        }
        else
        {
            v26 = asuint(mad(asfloat(v20), asfloat(v35), asfloat(v26))); // c96c
            v36 = asuint((asfloat(v20) * asfloat(v35))); // c970
            v25 = asuint((1.0f - asfloat(v25))); // c974
            v26 = asuint((asfloat(v26) - asfloat(v30))); // c978
            m2 = (abs(asfloat(v26)) < asfloat(v36)); // c97c
            v36 = m2 ? v25 : 0x3f800000u; // c984
        }
        h8 = s32; // c990
        v26 = asuint((asfloat(v27) + asfloat(v29))); // c998
        v25 = asuint((asfloat(v29) * asfloat(v19))); // c99c
        v27 = asuint((asfloat(v28) * asfloat(v19))); // c9a0
        v29 = asuint((asfloat(v34) + asfloat(v28))); // c9a4
        s19 = 0x0u; // c9a8
        s18 = 0x14000000u; // c9ac
        v30 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v26))); // c9b0
        s17 = 0xc00000u; // c9b8
        v28 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v29))); // c9c0
        s16 = 0x1b6u; // c9c8
        v31 = asuint((asfloat(v31) * asfloat(v36))); // c9cc
        m26 = true; // c9d0
        v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v28), asfloat(v30)), 0.0f).x); // c9d8
        v28 = asuint((asfloat(v23) * asfloat(v19))); // c9e4
        v30 = asuint((asfloat(v33) + asfloat(v23))); // c9e8
        v23 = asuint((asfloat(v35) * asfloat(v19))); // c9ec
        m2 = (0.0f > asfloat(v34)); // c9f4
        v35 = 0x7fffffffu & v34; // c9fc
        m8 = (m0 || m2); // ca04
        v37 = m8 ? 0x3f800000u : 0x0u; // ca08
        v33 = asuint((asfloat(v37) * asfloat(v24))); // ca10
        v37 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v30))); // ca14
        v33 = m2 ? v17 : v33; // ca1c
        if (0xffffffffu == v22)
        {
            v36 = m2 ? v21 : v12; // ca34
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ca40
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ca40
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ca40
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ca40
            m8 = true; // ca4c
            v34 = asuint((asfloat(s23) + 1.0f)); // ca50
            v38 = asuint((asfloat(v34) - asfloat(v35))); // ca58
            v39 = asuint((asfloat(v34) - asfloat(v37))); // ca5c
            v34 = 0x3f800000u; // ca60
            v36 = asuint((asfloat(v36) * asfloat(v38))); // ca64
            if (asfloat(v39) < asfloat(v36))
            {
                m2 = (asfloat(v35) < asfloat(v37)); // ca6c
                v34 = m2 ? 0x0u : 0xbf800000u; // ca74
                v34 = asuint(mad(asfloat(v33), asfloat(v34), 1.0f)); // ca7c
            }
            else
            {
                m2 = false; // ca6c
            }
            m2 = false; // ca9c
        }
        else
        {
            v37 = asuint(mad(asfloat(v20), asfloat(v23), asfloat(v37))); // ca8c
            v34 = asuint((asfloat(v20) * asfloat(v23))); // ca90
            v33 = asuint((1.0f - asfloat(v33))); // ca94
            v35 = asuint((asfloat(v37) - asfloat(v35))); // ca98
            m2 = (abs(asfloat(v35)) < asfloat(v34)); // ca9c
            v34 = m2 ? v33 : 0x3f800000u; // caa4
        }
        h8 = s32; // cab0
        v32 = asuint((asfloat(v19) * asfloat(v32))); // cab8
        s16 = 0x1b6u; // cabc
        s17 = 0xc00000u; // cac0
        s18 = 0x14000000u; // cac8
        s19 = 0x0u; // cacc
        v27 = asuint(mad(asfloat(v32), asfloat(v27), asfloat(v27))); // cad0
        v25 = asuint(mad(asfloat(v32), asfloat(v25), asfloat(v25))); // cad4
        v28 = asuint(mad(asfloat(v32), asfloat(v28), asfloat(v28))); // cad8
        m26 = true; // cadc
        v27 = asuint((asfloat(v27) + asfloat(v29))); // cae0
        v25 = asuint((asfloat(v25) + asfloat(v26))); // cae4
        v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v25)), 0.0f).x); // caec
        m2 = (0.0f > asfloat(v26)); // cafc
        v26 = 0x7fffffffu & v26; // cb04
        m0 = (m0 || m2); // cb0c
        v25 = m0 ? 0x3f800000u : 0x0u; // cb10
        v27 = asuint((asfloat(v25) * asfloat(v24))); // cb18
        v24 = asuint((asfloat(v31) * asfloat(v34))); // cb1c
        v25 = asuint((asfloat(v28) + asfloat(v30))); // cb20
        v17 = m2 ? v17 : v27; // cb24
        if (0xffffffffu == v22)
        {
            v12 = m2 ? v21 : v12; // cb3c
            m2 = true; // cb44
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // cb4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // cb4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // cb4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // cb4c
            v23 = asuint((asfloat(s23) + 1.0f)); // cb58
            v21 = asuint((asfloat(v23) - asfloat(v26))); // cb60
            v22 = asuint((asfloat(v23) - asfloat(v25))); // cb64
            v23 = 0x3f800000u; // cb68
            v21 = asuint((asfloat(v12) * asfloat(v21))); // cb6c
            if (asfloat(v22) < asfloat(v21))
            {
                m0 = (asfloat(v26) < asfloat(v25)); // cb74
                v12 = m0 ? 0x0u : 0xbf800000u; // cb7c
                v23 = asuint(mad(asfloat(v17), asfloat(v12), 1.0f)); // cb84
            }
            else
            {
                m0 = false; // cb74
            }
            m0 = false; // cba8
        }
        else
        {
            v19 = asuint((asfloat(v23) * asfloat(v19))); // cb94
            v17 = asuint((1.0f - asfloat(v17))); // cb98
            v25 = asuint(mad(asfloat(v20), asfloat(v19), asfloat(v25))); // cb9c
            v12 = asuint((asfloat(v20) * asfloat(v19))); // cba0
            v19 = asuint((asfloat(v25) - asfloat(v26))); // cba4
            m0 = (abs(asfloat(v19)) < asfloat(v12)); // cba8
            v23 = m0 ? v17 : 0x3f800000u; // cbb0
        }
        v23 = asuint((asfloat(v24) * asfloat(v23))); // cbbc
    }
    if (g20f)
    {
        m26 = true; // cbc8
        if (0xffffffffu == v22)
        {
            v38 = vcc ? v21 : v12; // cbdc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // cbe4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // cbe4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // cbe4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // cbe4
            m0 = true; // cbec
            v27 = asuint((asfloat(s23) + 1.0f)); // cbf4
            v39 = asuint((asfloat(v27) - asfloat(v36))); // cbfc
            v40 = asuint((asfloat(v27) - asfloat(v35))); // cc00
            v27 = 0x3f800000u; // cc04
            v38 = asuint((asfloat(v38) * asfloat(v39))); // cc08
            if (asfloat(v40) < asfloat(v38))
            {
                vcc = (asfloat(v36) < asfloat(v35)); // cc10
                v27 = vcc ? 0x0u : 0xbf800000u; // cc14
                v27 = asuint(mad(asfloat(v27), asfloat(v37), 1.0f)); // cc1c
            }
            else
            {
                vcc = false; // cc10
            }
            vcc = false; // cc3c
        }
        else
        {
            v35 = asuint(mad(asfloat(v20), asfloat(v28), asfloat(v35))); // cc2c
            v27 = asuint((asfloat(v20) * asfloat(v28))); // cc30
            v35 = asuint((asfloat(v35) - asfloat(v36))); // cc34
            v36 = asuint((1.0f - asfloat(v37))); // cc38
            vcc = (abs(asfloat(v35)) < asfloat(v27)); // cc3c
            v27 = vcc ? v36 : 0x3f800000u; // cc44
        }
        h8 = s32; // cc4c
        v35 = asuint((asfloat(v23) + asfloat(v34))); // cc54
        v34 = asuint((asfloat(v34) * asfloat(v19))); // cc58
        v29 = asuint((asfloat(v29) + asfloat(v31))); // cc5c
        v36 = asuint((asfloat(v31) * asfloat(v19))); // cc60
        s0 = 0x1b6u; // cc64
        s1 = 0xc00000u; // cc68
        v23 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v35))); // cc70
        s2 = 0x14000000u; // cc78
        v31 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v29))); // cc7c
        s3 = 0x0u; // cc84
        v37 = asuint((asfloat(v30) * asfloat(v19))); // cc88
        m26 = true; // cc8c
        v38 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v31)), 0.0f).x); // cc94
        v31 = asuint((asfloat(v33) + asfloat(v30))); // cca0
        v23 = asuint((asfloat(v28) * asfloat(v19))); // cca4
        v30 = asuint(mad(asfloat(v37), asfloat(v32), asfloat(v31))); // cca8
        vcc = (0.0f > asfloat(v38)); // ccb4
        v33 = 0x7fffffffu & v38; // ccb8
        v28 = vcc ? v17 : v24; // ccc0
        if (0xffffffffu == v22)
        {
            v39 = vcc ? v21 : v12; // ccd4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ccdc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ccdc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ccdc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ccdc
            m0 = true; // cce4
            v38 = asuint((asfloat(s23) + 1.0f)); // ccec
            v40 = asuint((asfloat(v38) - asfloat(v33))); // ccf4
            v41 = asuint((asfloat(v38) - asfloat(v30))); // ccf8
            v38 = 0x3f800000u; // ccfc
            v39 = asuint((asfloat(v39) * asfloat(v40))); // cd00
            if (asfloat(v41) < asfloat(v39))
            {
                vcc = (asfloat(v33) < asfloat(v30)); // cd08
                v30 = vcc ? 0x0u : 0xbf800000u; // cd0c
                v38 = asuint(mad(asfloat(v30), asfloat(v28), 1.0f)); // cd14
            }
            else
            {
                vcc = false; // cd08
            }
            vcc = false; // cd34
        }
        else
        {
            v30 = asuint(mad(asfloat(v20), asfloat(v23), asfloat(v30))); // cd24
            v38 = asuint((asfloat(v20) * asfloat(v23))); // cd28
            v28 = asuint((1.0f - asfloat(v28))); // cd2c
            v30 = asuint((asfloat(v30) - asfloat(v33))); // cd30
            vcc = (abs(asfloat(v30)) < asfloat(v38)); // cd34
            v38 = vcc ? v28 : 0x3f800000u; // cd3c
        }
        h8 = s32; // cd44
        v28 = asuint((asfloat(v35) + asfloat(v34))); // cd4c
        v33 = asuint((asfloat(v34) * asfloat(v19))); // cd50
        v29 = asuint((asfloat(v29) + asfloat(v36))); // cd54
        v34 = asuint((asfloat(v36) * asfloat(v19))); // cd58
        s0 = 0x1b6u; // cd5c
        s1 = 0xc00000u; // cd60
        v30 = asuint(mad(asfloat(v33), asfloat(v32), asfloat(v28))); // cd68
        s2 = 0x14000000u; // cd70
        v35 = asuint(mad(asfloat(v34), asfloat(v32), asfloat(v29))); // cd74
        s3 = 0x0u; // cd7c
        v23 = asuint((asfloat(v23) * asfloat(v19))); // cd80
        m26 = true; // cd84
        v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v35)), 0.0f).x); // cd8c
        v30 = asuint((asfloat(v31) + asfloat(v37))); // cd98
        v35 = asuint((asfloat(v37) * asfloat(v19))); // cd9c
        v31 = asuint((asfloat(v38) * asfloat(v27))); // cda0
        v37 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v30))); // cda4
        vcc = (0.0f > asfloat(v36)); // cdb0
        v36 = 0x7fffffffu & v36; // cdb4
        v27 = vcc ? v17 : v24; // cdbc
        if (0xffffffffu == v22)
        {
            v39 = vcc ? v21 : v12; // cdd0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // cdd8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // cdd8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // cdd8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // cdd8
            m0 = true; // cde0
            v38 = asuint((asfloat(s23) + 1.0f)); // cde8
            v40 = asuint((asfloat(v38) - asfloat(v36))); // cdf0
            v41 = asuint((asfloat(v38) - asfloat(v37))); // cdf4
            v38 = 0x3f800000u; // cdf8
            v39 = asuint((asfloat(v39) * asfloat(v40))); // cdfc
            if (asfloat(v41) < asfloat(v39))
            {
                vcc = (asfloat(v36) < asfloat(v37)); // ce04
                v36 = vcc ? 0x0u : 0xbf800000u; // ce08
                v38 = asuint(mad(asfloat(v36), asfloat(v27), 1.0f)); // ce10
            }
            else
            {
                vcc = false; // ce04
            }
            vcc = false; // ce30
        }
        else
        {
            v37 = asuint(mad(asfloat(v20), asfloat(v23), asfloat(v37))); // ce20
            v38 = asuint((asfloat(v20) * asfloat(v23))); // ce24
            v27 = asuint((1.0f - asfloat(v27))); // ce28
            v36 = asuint((asfloat(v37) - asfloat(v36))); // ce2c
            vcc = (abs(asfloat(v36)) < asfloat(v38)); // ce30
            v38 = vcc ? v27 : 0x3f800000u; // ce38
        }
        h8 = s32; // ce40
        v36 = asuint((asfloat(v28) + asfloat(v33))); // ce48
        v37 = asuint((asfloat(v29) + asfloat(v34))); // ce4c
        v27 = asuint((asfloat(v33) * asfloat(v19))); // ce50
        v28 = asuint((asfloat(v34) * asfloat(v19))); // ce54
        s0 = 0x1b6u; // ce58
        s1 = 0xc00000u; // ce5c
        s2 = 0x14000000u; // ce64
        v29 = asuint(mad(asfloat(v27), asfloat(v32), asfloat(v36))); // ce68
        v33 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v37))); // ce70
        s3 = 0x0u; // ce78
        m26 = true; // ce7c
        v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v29), asfloat(v33)), 0.0f).x); // ce84
        v29 = asuint((asfloat(v30) + asfloat(v35))); // ce90
        v30 = asuint((asfloat(v35) * asfloat(v19))); // ce94
        v35 = asuint((asfloat(v31) * asfloat(v38))); // ce98
        v31 = asuint((asfloat(v23) * asfloat(v19))); // ce9c
        v23 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v29))); // cea0
        vcc = (0.0f > asfloat(v33)); // ceac
        v34 = 0x7fffffffu & v33; // ceb0
        v33 = vcc ? v17 : v24; // ceb8
        if (0xffffffffu == v22)
        {
            v39 = vcc ? v21 : v12; // cecc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ced4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ced4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ced4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ced4
            m0 = true; // cedc
            v38 = asuint((asfloat(s23) + 1.0f)); // cee4
            v40 = asuint((asfloat(v38) - asfloat(v34))); // ceec
            v41 = asuint((asfloat(v38) - asfloat(v23))); // cef0
            v38 = 0x3f800000u; // cef4
            v39 = asuint((asfloat(v39) * asfloat(v40))); // cef8
            if (asfloat(v41) < asfloat(v39))
            {
                vcc = (asfloat(v34) < asfloat(v23)); // cf00
                v23 = vcc ? 0x0u : 0xbf800000u; // cf04
                v38 = asuint(mad(asfloat(v23), asfloat(v33), 1.0f)); // cf0c
            }
            else
            {
                vcc = false; // cf00
            }
            vcc = false; // cf2c
        }
        else
        {
            v23 = asuint(mad(asfloat(v20), asfloat(v31), asfloat(v23))); // cf1c
            v38 = asuint((asfloat(v20) * asfloat(v31))); // cf20
            v33 = asuint((1.0f - asfloat(v33))); // cf24
            v23 = asuint((asfloat(v23) - asfloat(v34))); // cf28
            vcc = (abs(asfloat(v23)) < asfloat(v38)); // cf2c
            v38 = vcc ? v33 : 0x3f800000u; // cf34
        }
        v33 = asuint((asfloat(v36) + asfloat(v27))); // cf44
        v34 = asuint((asfloat(v37) + asfloat(v28))); // cf48
        s0 = 0x1b6u; // cf4c
        s1 = 0xc00000u; // cf50
        s2 = 0x14000000u; // cf58
        v23 = asuint((asfloat(v25) - asfloat(v33))); // cf5c
        v25 = asuint((asfloat(v26) - asfloat(v34))); // cf60
        s3 = 0x0u; // cf64
        v23 = asuint(mad(asfloat(v23), asfloat(v32), asfloat(v33))); // cf68
        v25 = asuint(mad(asfloat(v25), asfloat(v32), asfloat(v34))); // cf70
        v23 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // cf7c
        vcc = (0.0f > asfloat(v23)); // cf8c
        v23 = asuint((asfloat(v35) * asfloat(v38))); // cf90
    }
    // cf94: whether some lane of the console wave has the bit
    if (g20f && vcc) wave_words[10u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g20f) scc = wave_words[10u + own * WORDS] != 0u;
    if (g20f)
    {
        if (scc)
        {
            h8 = s32; // cf9c
            v35 = asuint((asfloat(v19) * asfloat(v28))); // cfa4
            v36 = asuint((asfloat(v19) * asfloat(v27))); // cfa8
            v28 = asuint((asfloat(v29) + asfloat(v30))); // cfac
            v29 = asuint((asfloat(v19) * asfloat(v30))); // cfb0
            m26 = true; // cfb4
            v26 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v34))); // cfb8
            v25 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v33))); // cfc0
            v27 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // cfc8
            v26 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v26)), 0.0f).x); // cfd4
            vcc = (0.0f > asfloat(v26)); // cfe4
            v30 = 0x7fffffffu & v26; // cfe8
            v25 = vcc ? 0x3f800000u : 0x0u; // cff0
            v37 = asuint((asfloat(v25) * asfloat(v24))); // cff8
            v25 = asuint((asfloat(v19) * asfloat(v31))); // cffc
            v26 = vcc ? v17 : v37; // d000
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d014
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d01c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d01c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d01c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d01c
                m0 = true; // d024
                v31 = asuint((asfloat(s23) + 1.0f)); // d02c
                v38 = asuint((asfloat(v31) - asfloat(v30))); // d034
                v31 = asuint((asfloat(v31) - asfloat(v27))); // d038
                v38 = asuint((asfloat(v37) * asfloat(v38))); // d03c
                v37 = 0x3f800000u; // d040
                if (asfloat(v31) < asfloat(v38))
                {
                    vcc = (asfloat(v30) < asfloat(v27)); // d048
                    v27 = vcc ? 0x0u : 0xbf800000u; // d04c
                    v37 = asuint(mad(asfloat(v26), asfloat(v27), 1.0f)); // d054
                }
                else
                {
                    vcc = false; // d048
                }
                vcc = false; // d074
            }
            else
            {
                v27 = asuint(mad(asfloat(v25), asfloat(v20), asfloat(v27))); // d064
                v31 = asuint((asfloat(v25) * asfloat(v20))); // d068
                v26 = asuint((1.0f - asfloat(v26))); // d06c
                v27 = asuint((asfloat(v27) - asfloat(v30))); // d070
                vcc = (abs(asfloat(v27)) < asfloat(v31)); // d074
                v37 = vcc ? v26 : 0x3f800000u; // d07c
            }
            h8 = s32; // d084
            v26 = asuint((asfloat(v33) + asfloat(v36))); // d08c
            v31 = asuint((asfloat(v19) * asfloat(v36))); // d090
            v27 = asuint((asfloat(v34) + asfloat(v35))); // d094
            v30 = asuint((asfloat(v19) * asfloat(v35))); // d098
            s0 = 0x1b6u; // d09c
            s1 = 0xc00000u; // d0a0
            v33 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // d0a8
            s2 = 0x14000000u; // d0b0
            v34 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d0b4
            s3 = 0x0u; // d0bc
            v28 = asuint((asfloat(v28) + asfloat(v29))); // d0c0
            v29 = asuint((asfloat(v19) * asfloat(v29))); // d0c4
            v23 = asuint((asfloat(v37) * asfloat(v23))); // d0c8
            v25 = asuint((asfloat(v19) * asfloat(v25))); // d0cc
            m26 = true; // d0d0
            v33 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v34)), 0.0f).x); // d0d8
            vcc = (0.0f > asfloat(v33)); // d0e8
            v36 = 0x7fffffffu & v33; // d0ec
            v34 = vcc ? 0x3f800000u : 0x0u; // d0f4
            v35 = asuint((asfloat(v34) * asfloat(v24))); // d0fc
            v34 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // d100
            v35 = vcc ? v17 : v35; // d108
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d11c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d124
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d124
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d124
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d124
                m0 = true; // d12c
                v33 = asuint((asfloat(s23) + 1.0f)); // d134
                v38 = asuint((asfloat(v33) - asfloat(v36))); // d13c
                v39 = asuint((asfloat(v33) - asfloat(v34))); // d140
                v33 = 0x3f800000u; // d144
                v37 = asuint((asfloat(v37) * asfloat(v38))); // d148
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v34)); // d150
                    v33 = vcc ? 0x0u : 0xbf800000u; // d154
                    v33 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // d15c
                }
                else
                {
                    vcc = false; // d150
                }
                vcc = false; // d17c
            }
            else
            {
                v34 = asuint(mad(asfloat(v25), asfloat(v20), asfloat(v34))); // d16c
                v33 = asuint((asfloat(v25) * asfloat(v20))); // d170
                v35 = asuint((1.0f - asfloat(v35))); // d174
                v34 = asuint((asfloat(v34) - asfloat(v36))); // d178
                vcc = (abs(asfloat(v34)) < asfloat(v33)); // d17c
                v33 = vcc ? v35 : 0x3f800000u; // d184
            }
            h8 = s32; // d18c
            v26 = asuint((asfloat(v26) + asfloat(v31))); // d194
            v27 = asuint((asfloat(v27) + asfloat(v30))); // d198
            v31 = asuint((asfloat(v19) * asfloat(v31))); // d19c
            v30 = asuint((asfloat(v19) * asfloat(v30))); // d1a0
            s0 = 0x1b6u; // d1a4
            s1 = 0xc00000u; // d1a8
            s2 = 0x14000000u; // d1b0
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // d1b4
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d1bc
            s3 = 0x0u; // d1c4
            v28 = asuint((asfloat(v28) + asfloat(v29))); // d1c8
            v29 = asuint((asfloat(v19) * asfloat(v29))); // d1cc
            v23 = asuint((asfloat(v33) * asfloat(v23))); // d1d0
            v25 = asuint((asfloat(v19) * asfloat(v25))); // d1d4
            m26 = true; // d1d8
            v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // d1e0
            vcc = (0.0f > asfloat(v34)); // d1f0
            v36 = 0x7fffffffu & v34; // d1f4
            v35 = vcc ? 0x3f800000u : 0x0u; // d1fc
            v37 = asuint((asfloat(v35) * asfloat(v24))); // d204
            v35 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // d208
            v34 = vcc ? v17 : v37; // d210
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d224
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d22c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d22c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d22c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d22c
                m0 = true; // d234
                v33 = asuint((asfloat(s23) + 1.0f)); // d23c
                v38 = asuint((asfloat(v33) - asfloat(v36))); // d244
                v39 = asuint((asfloat(v33) - asfloat(v35))); // d248
                v33 = 0x3f800000u; // d24c
                v37 = asuint((asfloat(v37) * asfloat(v38))); // d250
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v35)); // d258
                    v33 = vcc ? 0x0u : 0xbf800000u; // d25c
                    v33 = asuint(mad(asfloat(v34), asfloat(v33), 1.0f)); // d264
                }
                else
                {
                    vcc = false; // d258
                }
                vcc = false; // d284
            }
            else
            {
                v35 = asuint(mad(asfloat(v25), asfloat(v20), asfloat(v35))); // d274
                v33 = asuint((asfloat(v25) * asfloat(v20))); // d278
                v34 = asuint((1.0f - asfloat(v34))); // d27c
                v35 = asuint((asfloat(v35) - asfloat(v36))); // d280
                vcc = (abs(asfloat(v35)) < asfloat(v33)); // d284
                v33 = vcc ? v34 : 0x3f800000u; // d28c
            }
            h8 = s32; // d294
            v26 = asuint((asfloat(v26) + asfloat(v31))); // d29c
            v27 = asuint((asfloat(v27) + asfloat(v30))); // d2a0
            v31 = asuint((asfloat(v19) * asfloat(v31))); // d2a4
            v30 = asuint((asfloat(v19) * asfloat(v30))); // d2a8
            s0 = 0x1b6u; // d2ac
            s1 = 0xc00000u; // d2b0
            s2 = 0x14000000u; // d2b8
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // d2bc
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d2c4
            s3 = 0x0u; // d2cc
            v28 = asuint((asfloat(v28) + asfloat(v29))); // d2d0
            v29 = asuint((asfloat(v19) * asfloat(v29))); // d2d4
            v23 = asuint((asfloat(v33) * asfloat(v23))); // d2d8
            v25 = asuint((asfloat(v19) * asfloat(v25))); // d2dc
            m26 = true; // d2e0
            v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // d2e8
            vcc = (0.0f > asfloat(v35)); // d2f8
            v36 = 0x7fffffffu & v35; // d2fc
            v34 = vcc ? 0x3f800000u : 0x0u; // d304
            v37 = asuint((asfloat(v34) * asfloat(v24))); // d30c
            v34 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // d310
            v35 = vcc ? v17 : v37; // d318
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d32c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d334
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d334
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d334
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d334
                m0 = true; // d33c
                v33 = asuint((asfloat(s23) + 1.0f)); // d344
                v38 = asuint((asfloat(v33) - asfloat(v36))); // d34c
                v39 = asuint((asfloat(v33) - asfloat(v34))); // d350
                v33 = 0x3f800000u; // d354
                v37 = asuint((asfloat(v37) * asfloat(v38))); // d358
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v34)); // d360
                    v33 = vcc ? 0x0u : 0xbf800000u; // d364
                    v33 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // d36c
                }
                else
                {
                    vcc = false; // d360
                }
                vcc = false; // d38c
            }
            else
            {
                v34 = asuint(mad(asfloat(v25), asfloat(v20), asfloat(v34))); // d37c
                v33 = asuint((asfloat(v25) * asfloat(v20))); // d380
                v35 = asuint((1.0f - asfloat(v35))); // d384
                v34 = asuint((asfloat(v34) - asfloat(v36))); // d388
                vcc = (abs(asfloat(v34)) < asfloat(v33)); // d38c
                v33 = vcc ? v35 : 0x3f800000u; // d394
            }
            h8 = s32; // d39c
            v26 = asuint((asfloat(v26) + asfloat(v31))); // d3a4
            v27 = asuint((asfloat(v27) + asfloat(v30))); // d3a8
            v31 = asuint((asfloat(v19) * asfloat(v31))); // d3ac
            v30 = asuint((asfloat(v19) * asfloat(v30))); // d3b0
            s0 = 0x1b6u; // d3b4
            s1 = 0xc00000u; // d3b8
            s2 = 0x14000000u; // d3c0
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // d3c4
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d3cc
            s3 = 0x0u; // d3d4
            v28 = asuint((asfloat(v28) + asfloat(v29))); // d3d8
            v29 = asuint((asfloat(v19) * asfloat(v29))); // d3dc
            v23 = asuint((asfloat(v33) * asfloat(v23))); // d3e0
            v25 = asuint((asfloat(v19) * asfloat(v25))); // d3e4
            m26 = true; // d3e8
            v35 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // d3f0
            vcc = (0.0f > asfloat(v35)); // d400
            v36 = 0x7fffffffu & v35; // d404
            v34 = vcc ? 0x3f800000u : 0x0u; // d40c
            v37 = asuint((asfloat(v34) * asfloat(v24))); // d414
            v34 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // d418
            v35 = vcc ? v17 : v37; // d420
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d434
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d43c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d43c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d43c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d43c
                m0 = true; // d444
                v33 = asuint((asfloat(s23) + 1.0f)); // d44c
                v38 = asuint((asfloat(v33) - asfloat(v36))); // d454
                v39 = asuint((asfloat(v33) - asfloat(v34))); // d458
                v33 = 0x3f800000u; // d45c
                v37 = asuint((asfloat(v37) * asfloat(v38))); // d460
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v34)); // d468
                    v33 = vcc ? 0x0u : 0xbf800000u; // d46c
                    v33 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // d474
                }
                else
                {
                    vcc = false; // d468
                }
                vcc = false; // d494
            }
            else
            {
                v34 = asuint(mad(asfloat(v25), asfloat(v20), asfloat(v34))); // d484
                v33 = asuint((asfloat(v25) * asfloat(v20))); // d488
                v35 = asuint((1.0f - asfloat(v35))); // d48c
                v34 = asuint((asfloat(v34) - asfloat(v36))); // d490
                vcc = (abs(asfloat(v34)) < asfloat(v33)); // d494
                v33 = vcc ? v35 : 0x3f800000u; // d49c
            }
            h8 = s32; // d4a4
            v26 = asuint((asfloat(v26) + asfloat(v31))); // d4ac
            v27 = asuint((asfloat(v27) + asfloat(v30))); // d4b0
            v31 = asuint((asfloat(v19) * asfloat(v31))); // d4b4
            v30 = asuint((asfloat(v19) * asfloat(v30))); // d4b8
            s0 = 0x1b6u; // d4bc
            s1 = 0xc00000u; // d4c0
            s2 = 0x14000000u; // d4c8
            v34 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v26))); // d4cc
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d4d4
            s3 = 0x0u; // d4dc
            v28 = asuint((asfloat(v28) + asfloat(v29))); // d4e0
            v29 = asuint((asfloat(v19) * asfloat(v29))); // d4e4
            v23 = asuint((asfloat(v33) * asfloat(v23))); // d4e8
            v25 = asuint((asfloat(v19) * asfloat(v25))); // d4ec
            m26 = true; // d4f0
            v33 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // d4f4
            v34 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v34), asfloat(v35)), 0.0f).x); // d500
            vcc = (0.0f > asfloat(v34)); // d510
            v36 = 0x7fffffffu & v34; // d514
            v35 = vcc ? 0x3f800000u : 0x0u; // d51c
            v35 = asuint((asfloat(v35) * asfloat(v24))); // d524
            v35 = vcc ? v17 : v35; // d528
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d53c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d544
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d544
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d544
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d544
                m0 = true; // d54c
                v34 = asuint((asfloat(s23) + 1.0f)); // d554
                v38 = asuint((asfloat(v34) - asfloat(v36))); // d55c
                v39 = asuint((asfloat(v34) - asfloat(v33))); // d560
                v34 = 0x3f800000u; // d564
                v37 = asuint((asfloat(v37) * asfloat(v38))); // d568
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v33)); // d570
                    v33 = vcc ? 0x0u : 0xbf800000u; // d574
                    v34 = asuint(mad(asfloat(v35), asfloat(v33), 1.0f)); // d57c
                }
                else
                {
                    vcc = false; // d570
                }
                vcc = false; // d59c
            }
            else
            {
                v33 = asuint(mad(asfloat(v25), asfloat(v20), asfloat(v33))); // d58c
                v34 = asuint((asfloat(v25) * asfloat(v20))); // d590
                v35 = asuint((1.0f - asfloat(v35))); // d594
                v33 = asuint((asfloat(v33) - asfloat(v36))); // d598
                vcc = (abs(asfloat(v33)) < asfloat(v34)); // d59c
                v34 = vcc ? v35 : 0x3f800000u; // d5a4
            }
            h8 = s32; // d5ac
            v33 = asuint((asfloat(v26) + asfloat(v31))); // d5b4
            v27 = asuint((asfloat(v27) + asfloat(v30))); // d5b8
            v31 = asuint((asfloat(v19) * asfloat(v31))); // d5bc
            v30 = asuint((asfloat(v19) * asfloat(v30))); // d5c0
            s0 = 0x1b6u; // d5c4
            s1 = 0xc00000u; // d5c8
            s2 = 0x14000000u; // d5d0
            v26 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v33))); // d5d4
            v35 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d5dc
            s3 = 0x0u; // d5e4
            v28 = asuint((asfloat(v28) + asfloat(v29))); // d5e8
            v29 = asuint((asfloat(v19) * asfloat(v29))); // d5ec
            m26 = true; // d5f0
            v36 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v26), asfloat(v35)), 0.0f).x); // d5f8
            v35 = asuint(mad(asfloat(v29), asfloat(v32), asfloat(v28))); // d604
            vcc = (0.0f > asfloat(v36)); // d610
            v36 = 0x7fffffffu & v36; // d614
            v26 = vcc ? 0x3f800000u : 0x0u; // d61c
            v37 = asuint((asfloat(v26) * asfloat(v24))); // d624
            v26 = asuint((asfloat(v34) * asfloat(v23))); // d628
            v23 = asuint((asfloat(v19) * asfloat(v25))); // d62c
            v25 = vcc ? v17 : v37; // d630
            if (0xffffffffu == v22)
            {
                v37 = vcc ? v21 : v12; // d644
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d64c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d64c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d64c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d64c
                m0 = true; // d654
                v34 = asuint((asfloat(s23) + 1.0f)); // d65c
                v38 = asuint((asfloat(v34) - asfloat(v36))); // d664
                v39 = asuint((asfloat(v34) - asfloat(v35))); // d668
                v34 = 0x3f800000u; // d66c
                v37 = asuint((asfloat(v37) * asfloat(v38))); // d670
                if (asfloat(v39) < asfloat(v37))
                {
                    vcc = (asfloat(v36) < asfloat(v35)); // d678
                    v34 = vcc ? 0x0u : 0xbf800000u; // d67c
                    v34 = asuint(mad(asfloat(v25), asfloat(v34), 1.0f)); // d684
                }
                else
                {
                    vcc = false; // d678
                }
                vcc = false; // d6a4
            }
            else
            {
                v35 = asuint(mad(asfloat(v23), asfloat(v20), asfloat(v35))); // d694
                v34 = asuint((asfloat(v23) * asfloat(v20))); // d698
                v25 = asuint((1.0f - asfloat(v25))); // d69c
                v35 = asuint((asfloat(v35) - asfloat(v36))); // d6a0
                vcc = (abs(asfloat(v35)) < asfloat(v34)); // d6a4
                v34 = vcc ? v25 : 0x3f800000u; // d6ac
            }
            h8 = s32; // d6b4
            v25 = asuint((asfloat(v33) + asfloat(v31))); // d6bc
            v27 = asuint((asfloat(v27) + asfloat(v30))); // d6c0
            v31 = asuint((asfloat(v19) * asfloat(v31))); // d6c4
            v30 = asuint((asfloat(v19) * asfloat(v30))); // d6c8
            s0 = 0x1b6u; // d6cc
            s1 = 0xc00000u; // d6d0
            s2 = 0x14000000u; // d6d8
            v25 = asuint(mad(asfloat(v31), asfloat(v32), asfloat(v25))); // d6dc
            v27 = asuint(mad(asfloat(v30), asfloat(v32), asfloat(v27))); // d6e0
            s3 = 0x0u; // d6e4
            m26 = true; // d6e8
            v27 = asuint(heap_tex(h8).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v27)), 0.0f).x); // d6f0
            v25 = asuint((asfloat(v28) + asfloat(v29))); // d6fc
            v28 = asuint((asfloat(v19) * asfloat(v29))); // d700
            v25 = asuint(mad(asfloat(v28), asfloat(v32), asfloat(v25))); // d704
            vcc = (0.0f > asfloat(v27)); // d70c
            v30 = vcc ? 0x3f800000u : 0x0u; // d710
            v29 = asuint((asfloat(v30) * asfloat(v24))); // d718
            v24 = asuint((asfloat(v34) * asfloat(v26))); // d71c
            v26 = 0x7fffffffu & v27; // d720
            v17 = vcc ? v17 : v29; // d728
            if (0xffffffffu == v22)
            {
                v23 = vcc ? v21 : v12; // d73c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d744
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d744
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d744
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d744
                m0 = true; // d74c
                v19 = asuint((asfloat(s23) + 1.0f)); // d754
                v20 = asuint((asfloat(v19) - asfloat(v26))); // d75c
                v19 = asuint((asfloat(v19) - asfloat(v25))); // d760
                v20 = asuint((asfloat(v23) * asfloat(v20))); // d764
                v23 = 0x3f800000u; // d768
                if (asfloat(v19) < asfloat(v20))
                {
                    vcc = (asfloat(v26) < asfloat(v25)); // d770
                    v12 = vcc ? 0x0u : 0xbf800000u; // d774
                    v23 = asuint(mad(asfloat(v17), asfloat(v12), 1.0f)); // d77c
                }
                else
                {
                    vcc = false; // d770
                }
                vcc = false; // d7a0
            }
            else
            {
                v19 = asuint((asfloat(v19) * asfloat(v23))); // d78c
                v17 = asuint((1.0f - asfloat(v17))); // d790
                v25 = asuint(mad(asfloat(v19), asfloat(v20), asfloat(v25))); // d794
                v12 = asuint((asfloat(v19) * asfloat(v20))); // d798
                v19 = asuint((asfloat(v25) - asfloat(v26))); // d79c
                vcc = (abs(asfloat(v19)) < asfloat(v12)); // d7a0
                v23 = vcc ? v17 : 0x3f800000u; // d7a8
            }
            v23 = asuint((asfloat(v23) * asfloat(v24))); // d7b0
        }
    }
    if (g19t)
    {
        v12 = asuint((-1.0f + asfloat(v23))); // d7b8
        v12 = asuint(mad(asfloat(v12), asfloat(v13), 1.0f)); // d7bc
        v13 = asuint(saturate((asfloat(v14) * asfloat(v18)))); // d7c4
        v14 = asuint((asfloat(v23) - asfloat(v12))); // d7cc
        v12 = asuint(saturate(mad(asfloat(v14), asfloat(v13), asfloat(v12)))); // d7d0
        v15 = asuint((asfloat(v12) * asfloat(v15))); // d7d8
    }
    if (g16t)
    {
        v12 = asuint((1.0f - asfloat(v15))); // d7e8
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // d7f0
        v15 = asuint(mad(asfloat(s0), asfloat(v12), asfloat(v15))); // d7fc
    }
    if (g15f)
    {
        v32 = v28 >> (0x6u & 31u); // d814
        vcc = (0.0f == asfloat(v41)); // d830
        v32 = 0x1u & v32; // d834
        v15 = 0x3f800000u; // d838
        m0 = (0x1u == v32); // d83c
        vcc = (vcc && m0); // d844
        v32 = asuint(tex(e_0_4a0).Load(int3(int2(v30, v5), 0)).x); // d84c
        s2 = buf(e_1_80).Load(b_1_80 + 8u); // d858
        s28 = buf(e_1_120).Load(b_1_120 + 280u); // d860
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d86c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d86c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // d86c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // d86c
        s3 = s28 >> 0x1u; // d878
        s3 = 0x1u & s3; // d87c
        scc = s3 != 0u; // d87c
        scc = s3 == 0x1u; // d880
        m66 = scc; // d884
        v32 = asuint((asfloat(s91) - asfloat(v32))); // d88c
        v32 = asuint((1.0f / asfloat(v32))); // d890
        v32 = asuint(mul_leg(asfloat(s2), asfloat(v32))); // d894
        v32 = vcc ? v32 : v18; // d898
        vcc = !m58; // d89c
        v47 = asuint(mad(asfloat(v32), asfloat(v14), asfloat(s20))); // d8a0
        v49 = asuint(mad(asfloat(v32), asfloat(v12), asfloat(s21))); // d8a8
        v50 = asuint(mad(asfloat(v32), asfloat(v13), asfloat(s22))); // d8b0
        if (vcc)
        {
            v43 = 0x0u; // d8cc
            { uint2 t = buf(e_0_120).Load2(b_0_120 + 580u); s16 = t.x; s17 = t.y; } // d8d4
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 528u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // d8dc
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 544u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // d8dc
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 560u); s0 = t.x; s1 = t.y; s2 = t.z; s3 = t.w; } // d8e4
            v15 = asuint((asfloat(s8) * asfloat(v47))); // d8f0
            v41 = asuint((asfloat(s12) * asfloat(v47))); // d8f4
            v42 = asuint((asfloat(s0) * asfloat(v47))); // d8f8
            v15 = asuint(mad(asfloat(s9), asfloat(v49), asfloat(v15))); // d8fc
            v41 = asuint(mad(asfloat(s13), asfloat(v49), asfloat(v41))); // d900
            v42 = asuint(mad(asfloat(s1), asfloat(v49), asfloat(v42))); // d904
            v15 = asuint(mad(asfloat(s10), asfloat(v50), asfloat(v15))); // d908
            v41 = asuint(mad(asfloat(s14), asfloat(v50), asfloat(v41))); // d90c
            v42 = asuint(mad(asfloat(s2), asfloat(v50), asfloat(v42))); // d910
            v33 = asuint((asfloat(s11) + asfloat(v15))); // d914
            v44 = asuint((asfloat(s15) + asfloat(v41))); // d918
            v15 = asuint((asfloat(s3) + asfloat(v42))); // d91c
            v42 = v43; // d920
            v41 = asuint(mad(asfloat(v33), 2.0f, -1.0f)); // d924
            v45 = asuint(mad(asfloat(v44), 2.0f, -1.0f)); // d92c
            m0 = (abs(asfloat(v41)) <= 1.0f); // d938
            m2 = (abs(asfloat(v45)) <= 1.0f); // d940
            v48 = 0x7fffffffu & v41; // d948
            v51 = 0x7fffffffu & v45; // d950
            v45 = 0x3f800000u; // d958
            v41 = v43; // d95c
            m0 = (m0 && m2); // d960
            m18 = true; // d964
            if (m0)
            {
                v41 = 0x3f800000u; // d974
                s0 = 0x92u; // d978
                s1 = 0xc00000u; // d97c
                s2 = 0x14500000u; // d984
                s3 = 0x0u; // d98c
                { float4 t = tex(e_0_4e0).SampleLevel(samp_1, float2(asfloat(v33), asfloat(v44)), asfloat(v41)); v41 = asuint(t.x); v42 = asuint(t.y); v43 = asuint(t.z); } // d994
                v33 = asuint(max(asfloat(v48), asfloat(v51))); // d9a0
                v33 = asuint((-0.9f + asfloat(v33))); // d9a4
                v45 = asuint(saturate((10.0f * asfloat(v33)))); // d9ac
            }
            v15 = asuint(mad(asfloat(v42), asfloat(v15), (-asfloat(v41)))); // d9c0
            v15 = asuint(max(0.0f, asfloat(v15))); // d9c8
            v15 = asuint(min(asfloat(v43), asfloat(v15))); // d9cc
            v15 = asuint((-1.442695f * asfloat(v15))); // d9d0
            v15 = asuint(exp2(asfloat(v15))); // d9d8
            v15 = asuint(saturate((asfloat(v15) + asfloat(s17)))); // d9dc
            v33 = asuint((asfloat(s16) - asfloat(v15))); // d9e4
            v15 = asuint(mad(asfloat(v33), asfloat(v45), asfloat(v15))); // d9e8
        }
        v48 = uint(int(asfloat(v35))); // d9f4
        v43 = uint(int(asfloat(v6))); // d9f8
        v51 = 0x0u; // d9fc
        s72 = s28 & 0x2u; // da08
        scc = s72 != 0u; // da08
        v41 = 0x3fu & v48; // da0c
        v35 = 0x3fu & v43; // da10
        vcc = (0x0u == v31); // da14
        v52 = v51; // da18
        v42 = asuint((asfloat(v32) * asfloat(v36))); // da1c
        v39 = asuint((asfloat(v32) * asfloat(v39))); // da20
        v6 = asuint(tex_array(e_0_5e0).Load(int4(int3(v41, v35, v51), 0)).x); // da28
        s8 = s88 & 0x3fu; // da38
        scc = s8 != 0u; // da38
        v53 = asuint(float(s8 & 0xffu)); // da3c
        { uint2 t = buf(e_1_e0).Load2(b_1_e0 + 136u); s58 = t.x; s59 = t.y; } // da40
        s2 = buf(e_1_e0).Load(b_1_e0 + 452u); // da48
        m0 = (0.0f < asfloat(v46)); // da54
        v36 = asuint((0.618034f * asfloat(v53))); // da5c
        scc = s2 != 0x0u; // da68
        m70 = scc; // da6c
        scc = s58 != 0x0u; // da70
        m68 = scc; // da74
        m2 = (vcc && m0); // da78
        v6 = asuint(mad(0.618034f, asfloat(v53), asfloat(v6))); // da80
        v6 = asuint(fract(asfloat(v6))); // da88
        v33 = asuint(trunc(asfloat(v6))); // da8c
        v33 = asuint((asfloat(v6) - asfloat(v33))); // da90
        v44 = asuint(cos_turns(asfloat(v33))); // da94
        v45 = asuint(sin_turns(asfloat(v33))); // da98
        v33 = asuint((asfloat(v32) * asfloat(v37))); // da9c
        cnd = m2; // daa0
        m2 = true; // daa0
        if (cnd)
        {
            v37 = buf(e_0_260).Load(at(b_0_260, v38 * 48u + 12u)); // dabc
            v37 = v37 >> (0x10u & 31u); // dac8
            v37 = buf(e_0_60).Load(at(b_0_60, v37 * 32u + 24u)); // dacc
            v38 = 0x300000u & v37; // dad8
            v51 = (v37 >> 20u) & 0x1u; // dae0
            vcc = (0x200000u == v38); // dae8
            v52 = vcc ? 0x1u : 0x0u; // daf0
        }
        v38 = 0x0u; // db04
        m2 = (0x0u != v51); // db08
        v46 = v38; // db10
        v37 = v38; // db14
        s8 = buf(e_1_e0).Load(b_1_e0 + 60u); // db1c
        scc = s8 != 0x0u; // db28
        g21f = scc;
    }
    if (g21f)
    {
        v12 = asuint((asfloat(v25) * asfloat(v12))); // db38
        vcc = (0x6u != v34); // db3c
        v12 = asuint(mad(asfloat(v24), (-asfloat(v14)), (-asfloat(v12)))); // db40
        v12 = asuint(mad((-asfloat(v26)), asfloat(v13), asfloat(v12))); // db48
        v13 = asuint((asfloat(s89) * -0.5f)); // db50
        v12 = asuint((asfloat(v12) * asfloat(v40))); // db58
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // db60
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // db60
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 336u); s48 = t.x; s49 = t.y; s50 = t.z; s51 = t.w; } // db68
        v12 = asuint(med3(asfloat(v12), asfloat(v13), asfloat(s90))); // db70
        v13 = asuint((min(abs(asfloat(v40)), asfloat(s90)) * 0.5f)); // db78
        m14 = (0x0u != v52); // db84
        v37 = vcc ? v13 : 0x0u; // db8c
        vcc = m70; // db90
        v37 = asuint(mad(1.5f, abs(asfloat(v12)), asfloat(v37))); // db94
        v12 = asuint(mad((-asfloat(s75)), asfloat(v6), 0.5f)); // dba0
        v46 = s16; // dba8
        v13 = asuint(mad(asfloat(s16), (-asfloat(s50)), asfloat(v12))); // dbac
        v14 = asuint(mad(asfloat(s17), (-asfloat(s50)), asfloat(v12))); // dbb4
        v52 = asuint(mad(asfloat(s18), (-asfloat(s50)), asfloat(v12))); // dbbc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // dbc4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // dbc4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // dbc4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // dbc4
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 208u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // dbcc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 224u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // dbcc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 240u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // dbcc
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 256u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // dbcc
        v34 = asuint((0.25f * asfloat(s51))); // dbd4
        v51 = asuint(mad(asfloat(s32), asfloat(v39), asfloat(s16))); // dbe4
        v38 = asuint(mad(asfloat(s33), asfloat(v42), asfloat(s17))); // dbec
        v40 = asuint(mad(asfloat(s34), asfloat(v33), asfloat(s18))); // dbf4
        v12 = asuint(max(abs(asfloat(v51)), abs(asfloat(v38)))); // dbfc
        if (vcc)
        {
            v53 = asuint((-0.5f + asfloat(v40))); // dc08
            v53 = asuint((-0.4f + abs(asfloat(v53)))); // dc0c
            v53 = asuint(max(0.0f, asfloat(v53))); // dc18
            v53 = asuint((5.0000005f * asfloat(v53))); // dc1c
            v12 = asuint(max(asfloat(v53), asfloat(v12))); // dc24
        }
        v56 = 0x8u; // dc28
        m12 = true; // dc2c
        if (asfloat(v12) < asfloat(v13))
        {
            v13 = 0xffffffffu; // dc40
            s8 = buf(e_0_140).Load(b_0_140 + 1324u); // dc48
            scc = s8 != 0x3f800000u; // dc54
            if (scc)
            {
                v13 = uint(asfloat(s76)); // dc5c
                v13 = v13 * v43; // dc68
                v13 = v13 + v48; // dc70
                v53 = v13 >> (0x5u & 31u); // dc74
                v13 = 0x1u << (v13 & 31u); // dc78
                v53 = buf(e_0_220).Load(at(b_0_220, v53 * 4u + 0u)); // dc84
                v13 = v13 & v53; // dc90
                vcc = (0x0u != v13); // dc94
                v13 = vcc ? 0xffffffffu : 0x0u; // dc98
            }
            vcc = (0xffffffffu == v13); // dca0
            v56 = vcc ? 0x9u : 0x8u; // dca4
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // dcb0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // dcb0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // dcb0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // dcb0
        vcc = m70; // dcb8
        v54 = asuint(mad(asfloat(s36), asfloat(v39), asfloat(s20))); // dcc0
        v53 = asuint(mad(asfloat(s37), asfloat(v42), asfloat(s21))); // dcc8
        v55 = asuint(mad(asfloat(s38), asfloat(v33), asfloat(s22))); // dcd0
        v13 = asuint(max(abs(asfloat(v54)), abs(asfloat(v53)))); // dcd8
        if (vcc)
        {
            v57 = asuint((-0.5f + asfloat(v55))); // dce4
            v57 = asuint((-0.4f + abs(asfloat(v57)))); // dce8
            v57 = asuint(max(0.0f, asfloat(v57))); // dcf4
            v57 = asuint((5.0000005f * asfloat(v57))); // dcf8
            v13 = asuint(max(asfloat(v57), asfloat(v13))); // dd00
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // dd04
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // dd04
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // dd04
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // dd04
        v57 = 0x2u | v56; // dd0c
        m8 = (asfloat(v13) < asfloat(v14)); // dd10
        vcc = m70; // dd18
        v61 = m8 ? v57 : v56; // dd1c
        v57 = asuint(mad(asfloat(s40), asfloat(v39), asfloat(s24))); // dd28
        v56 = asuint(mad(asfloat(s41), asfloat(v42), asfloat(s25))); // dd30
        v58 = asuint(mad(asfloat(s42), asfloat(v33), asfloat(s26))); // dd38
        v14 = asuint(max(abs(asfloat(v57)), abs(asfloat(v56)))); // dd40
        if (vcc)
        {
            v59 = asuint((-0.5f + asfloat(v58))); // dd4c
            v59 = asuint((-0.4f + abs(asfloat(v59)))); // dd50
            v59 = asuint(max(0.0f, asfloat(v59))); // dd5c
            v59 = asuint((5.0000005f * asfloat(v59))); // dd60
            v14 = asuint(max(asfloat(v59), asfloat(v14))); // dd68
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 144u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // dd6c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 160u); s36 = t.x; s37 = t.y; s38 = t.z; s39 = t.w; } // dd6c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 176u); s40 = t.x; s41 = t.y; s42 = t.z; s43 = t.w; } // dd6c
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 192u); s44 = t.x; s45 = t.y; s46 = t.z; s47 = t.w; } // dd6c
        v59 = s30; // dd74
        v62 = 0x4u | v61; // dd78
        vcc = (asfloat(v14) < asfloat(v52)); // dd7c
        v60 = asuint(mad(asfloat(s44), asfloat(v39), asfloat(s28))); // dd84
        v39 = asuint(mad(asfloat(s45), asfloat(v42), asfloat(s29))); // dd8c
        v42 = vcc ? v62 : v61; // dd94
        v59 = asuint(mad(asfloat(s46), asfloat(v33), asfloat(v59))); // dd98
        vcc = m70; // dd9c
        v33 = asuint(max(abs(asfloat(v60)), abs(asfloat(v39)))); // dda0
        if (vcc)
        {
            v52 = asuint((-0.5f + asfloat(v59))); // ddac
            v52 = asuint((-0.4f + abs(asfloat(v52)))); // ddb0
            v52 = asuint(max(0.0f, asfloat(v52))); // ddbc
            v52 = asuint((5.0000005f * asfloat(v52))); // ddc0
            v33 = asuint(max(asfloat(v52), asfloat(v33))); // ddc8
        }
        v52 = firstbitlow(v42); // dddc
        v42 = asuint((-35.0f + asfloat(v32))); // dde0
        v64 = asuint((1.0f / asfloat(s48))); // ddf0
        v61 = 0x9u + v52; // ddf4
        v63 = asuint(saturate((-0.05f * asfloat(v42)))); // ddf8
        m10 = (0x1u == v52); // de04
        m12 = (0x2u == v52); // de0c
        v62 = asuint(float(int(v52))); // de14
        vcc = (0x3u == v52); // de18
        v38 = m10 ? v53 : v38; // de1c
        v51 = m10 ? v54 : v51; // de24
        v40 = m10 ? v55 : v40; // de2c
        v65 = asuint((asfloat(v62) + asfloat(v62))); // de34
        v53 = asuint((0.5f + asfloat(v62))); // de38
        v38 = m12 ? v56 : v38; // de3c
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // de48
        v42 = buf(e_1_e0).Load(at(b_1_e0, v61 * 16u + 8u)); // de50
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 272u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // de58
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 288u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // de58
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 304u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // de64
        s8 = buf(e_1_120).Load(b_1_120 + 292u); // de6c
        m16 = (0x0u == v52); // de78
        v51 = m12 ? v57 : v51; // de80
        v40 = m12 ? v58 : v40; // de88
        v39 = vcc ? v39 : v38; // de90
        v54 = asuint(mad(asfloat(v65), asfloat(v63), 1.0f)); // de94
        v55 = vcc ? v60 : v51; // de9c
        v51 = vcc ? v59 : v40; // dea0
        v53 = asuint((asfloat(v53) + asfloat(v39))); // dea4
        v54 = asuint((1.0f / asfloat(v54))); // dea8
        v52 = asuint((asfloat(s33) * asfloat(v25))); // deb0
        v40 = s21; // deb4
        v38 = s25; // deb8
        v56 = s29; // debc
        v52 = asuint(mad(asfloat(s32), asfloat(v24), asfloat(v52))); // dec0
        v54 = asuint(mul_leg(asfloat(v54), asfloat(v37))); // dec4
        v40 = m10 ? v40 : s20; // dec8
        v57 = m10 ? v38 : s24; // ded0
        v38 = asuint((0.5f + asfloat(v55))); // ded8
        v52 = asuint(mad(asfloat(s34), asfloat(v26), asfloat(v52))); // dedc
        v55 = m10 ? v56 : s28; // dee0
        v40 = m12 ? s22 : v40; // dee8
        v56 = m12 ? s26 : v57; // def0
        scc = s8 != 0x0u; // def8
        v57 = asuint(saturate((asfloat(v52) + 1.0f))); // defc
        v55 = m12 ? s30 : v55; // df04
        v39 = vcc ? s23 : v40; // df0c
        v56 = vcc ? s27 : v56; // df14
        v40 = asuint((0.25f * asfloat(v53))); // df1c
        v57 = asuint(mul_leg(asfloat(v57), asfloat(v64))); // df24
        v53 = vcc ? s31 : v55; // df28
        m8 = (0.0f < asfloat(v52)); // df30
        v37 = v39; // df38
        m40 = scc; // df3c
        v55 = asuint(mad(asfloat(v57), asfloat(v56), asfloat(v39))); // df40
        m14 = (m14 && m8); // df48
        m14 = (m16 && m14); // df4c
        v53 = asuint(min(asfloat(v55), asfloat(v53))); // df50
        v51 = asuint(mad((-asfloat(v54)), asfloat(v42), asfloat(v51))); // df58
        v54 = v6; // df60
        cnd = m14; // df64
        m14 = true; // df64
        if (cnd)
        {
            v37 = asuint((1.0f - abs(asfloat(v52)))); // df68
            v37 = asuint(mad(7.0f, asfloat(v37), 2.0f)); // df70
            v54 = asuint((asfloat(v37) + asfloat(v6))); // df7c
            v37 = asuint((asfloat(v37) * asfloat(v39))); // df80
        }
        v37 = asuint((asfloat(v51) - asfloat(v37))); // df98
        v51 = asuint((1.0f - asfloat(v15))); // df9c
        v37 = asuint(mad((-asfloat(v53)), asfloat(v54), asfloat(v37))); // dfa0
        v51 = asuint(saturate((1.3333334f * asfloat(v51)))); // dfa8
        s42 = buf(e_0_860).Load(b_0_860 + 1852u); // dfb8
        { uint4 t = buf(e_0_860).Load4(b_0_860 + 1856u); s28 = t.x; s29 = t.y; s30 = t.z; s31 = t.w; } // dfc0
        { uint4 t = buf(e_1_100).Load4(b_1_100 + 192u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // dfc8
        s14 = s42 & 0x3u; // dfd4
        scc = s14 != 0u; // dfd4
        v50 = asuint((asfloat(v50) - asfloat(s18))); // dfd8
        scc = s14 != 0x0u; // dfdc
        m18 = scc; // dfe0
        m14 = (asfloat(s31) > asfloat(v50)); // dfe4
        m14 = (m14 && m18); // dfec
        cnd = m14; // dff0
        m14 = true; // dff0
        if (cnd)
        {
            v52 = s30; // e000
            v54 = s29; // e004
            v55 = s28; // e008
            s18 = s42 & 0x8u; // e00c
            scc = s18 != 0u; // e00c
            scc = s18 != 0x0u; // e010
            { uint4 t = buf(e_0_860).Load4(b_0_860 + 1840u); s32 = t.x; s33 = t.y; s34 = t.z; s35 = t.w; } // e018
            v53 = s34; // e024
            v56 = s33; // e028
            v57 = s32; // e02c
            if (scc)
            {
                v47 = asuint((asfloat(v47) - asfloat(s16))); // e034
                v49 = asuint((asfloat(v49) - asfloat(s17))); // e038
                s44 = 0x92u; // e044
                s45 = 0xc00000u; // e048
                s46 = 0x14500000u; // e050
                s47 = 0x0u; // e058
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 0u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e060
                { uint4 t = buf(e_0_8a0).Load4(b_0_8a0 + 16u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // e060
                v54 = asuint((asfloat(s22) * 0.5f)); // e06c
                v55 = asuint((asfloat(s23) * 0.5f)); // e074
                v56 = asuint(mad(-0.5f, asfloat(s22), asfloat(v47))); // e07c
                v57 = asuint(mad(-0.5f, asfloat(s23), asfloat(v49))); // e084
                v52 = asuint((1.0f / asfloat(s22))); // e08c
                v56 = asuint((asfloat(v56) - asfloat(s20))); // e090
                v57 = asuint((asfloat(v57) - asfloat(s21))); // e094
                v54 = asuint((1.0f / asfloat(v54))); // e098
                v55 = asuint((1.0f / asfloat(v55))); // e09c
                v54 = asuint(saturate(mul_leg(abs(asfloat(v56)), asfloat(v54)))); // e0a0
                v53 = asuint((1.0f / asfloat(s23))); // e0a8
                v55 = asuint(saturate(mul_leg(abs(asfloat(v57)), asfloat(v55)))); // e0ac
                v56 = asuint((1.0f / asfloat(s18))); // e0b4
                v60 = asuint(max(asfloat(v54), asfloat(v55))); // e0b8
                v54 = asuint((asfloat(v47) - asfloat(s20))); // e0bc
                v55 = asuint((asfloat(v49) - asfloat(s21))); // e0c0
                v47 = asuint((asfloat(v47) - asfloat(s16))); // e0cc
                v57 = asuint((1.0f / asfloat(s19))); // e0d0
                v61 = asuint(mul_leg(asfloat(v54), asfloat(v52))); // e0d4
                v62 = asuint(mad((-asfloat(v55)), asfloat(v53), 1.0f)); // e0d8
                v49 = asuint((asfloat(v49) - asfloat(s17))); // e0e0
                v47 = asuint(mul_leg(asfloat(v47), asfloat(v56))); // e0e4
                v60 = asuint((-0.8f + asfloat(v60))); // e0e8
                v49 = asuint(mad((-asfloat(v49)), asfloat(v57), 1.0f)); // e0f0
                v60 = asuint(saturate((5.0000005f * asfloat(v60)))); // e0f8
                v63 = asuint(mad(-2.0f, asfloat(v60), 3.0f)); // e104
                v60 = asuint((asfloat(v60) * asfloat(v60))); // e10c
                { float4 t = tex(e_0_4c0).SampleLevel(samp_1, float2(asfloat(v61), asfloat(v62)), 0.0f); v52 = asuint(t.x); v53 = asuint(t.y); v54 = asuint(t.z); v55 = asuint(t.w); } // e114
                v60 = asuint((asfloat(v60) * asfloat(v63))); // e12c
                { float4 t = tex(e_0_380).SampleLevel(samp_1, float2(asfloat(v47), asfloat(v49)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); v58 = asuint(t.z); v59 = asuint(t.w); } // e134
                v56 = asuint((asfloat(v56) - asfloat(v52))); // e150
                v57 = asuint((asfloat(v57) - asfloat(v53))); // e154
                v58 = asuint((asfloat(v58) - asfloat(v54))); // e158
                v59 = asuint((asfloat(v59) - asfloat(v55))); // e15c
                v63 = asuint(mad(asfloat(v60), asfloat(v56), asfloat(v52))); // e160
                v64 = asuint(mad(asfloat(v60), asfloat(v57), asfloat(v53))); // e168
                v65 = asuint(mad(asfloat(v60), asfloat(v58), asfloat(v54))); // e170
                v66 = asuint(mad(asfloat(v60), asfloat(v59), asfloat(v55))); // e178
                { float4 t = tex(e_0_720).SampleLevel(samp_1, float2(asfloat(v61), asfloat(v62)), 0.0f); v52 = asuint(t.x); v53 = asuint(t.y); v54 = asuint(t.z); v55 = asuint(t.w); } // e184
                { float4 t = tex(e_0_340).SampleLevel(samp_1, float2(asfloat(v47), asfloat(v49)), 0.0f); v56 = asuint(t.x); v57 = asuint(t.y); v58 = asuint(t.z); v59 = asuint(t.w); } // e1a0
                v47 = asuint((asfloat(v56) - asfloat(v52))); // e1b0
                v49 = asuint((asfloat(v57) - asfloat(v53))); // e1b4
                v56 = asuint((asfloat(v58) - asfloat(v54))); // e1b8
                v57 = asuint((asfloat(v59) - asfloat(v55))); // e1bc
                v47 = asuint(mad(asfloat(v60), asfloat(v47), asfloat(v52))); // e1c0
                v49 = asuint(mad(asfloat(v60), asfloat(v49), asfloat(v53))); // e1c8
                v52 = asuint(mad(asfloat(v60), asfloat(v56), asfloat(v54))); // e1d0
                v58 = asuint(mad(asfloat(v60), asfloat(v57), asfloat(v55))); // e1d8
                v57 = asuint((asfloat(v63) * asfloat(v66))); // e1e0
                v56 = asuint((asfloat(v64) * asfloat(v66))); // e1e4
                v53 = asuint((asfloat(v65) * asfloat(v66))); // e1e8
                v55 = asuint((asfloat(v47) * asfloat(v58))); // e1ec
                v54 = asuint((asfloat(v49) * asfloat(v58))); // e1f0
                v52 = asuint((asfloat(v52) * asfloat(v58))); // e1f4
            }
            s16 = s42 & 0x28u; // e1f8
            scc = s16 != 0u; // e1f8
            scc = s16 == 0x28u; // e1fc
            if (scc)
            {
                v57 = asuint((asfloat(s32) * asfloat(v57))); // e204
                v56 = asuint((asfloat(s33) * asfloat(v56))); // e208
                v53 = asuint((asfloat(s34) * asfloat(v53))); // e20c
                v55 = asuint((asfloat(s28) * asfloat(v55))); // e210
                v54 = asuint((asfloat(s29) * asfloat(v54))); // e214
                v52 = asuint((asfloat(s30) * asfloat(v52))); // e218
            }
            s16 = s42 & 0x10u; // e21c
            scc = s16 != 0u; // e21c
            scc = s16 != 0x0u; // e220
            if (scc)
            {
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1792u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e234
                { uint4 t = buf(e_0_860).Load4(b_0_860 + 1808u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // e234
                v47 = asuint((asfloat(s16) - asfloat(v57))); // e240
                v49 = asuint((asfloat(s17) - asfloat(v56))); // e244
                v58 = asuint((asfloat(s18) - asfloat(v53))); // e248
                v59 = asuint((asfloat(s20) - asfloat(v55))); // e24c
                v60 = asuint((asfloat(s21) - asfloat(v54))); // e250
                v61 = asuint((asfloat(s22) - asfloat(v52))); // e254
                v57 = asuint(mad(asfloat(s19), asfloat(v47), asfloat(v57))); // e258
                v56 = asuint(mad(asfloat(s19), asfloat(v49), asfloat(v56))); // e25c
                v53 = asuint(mad(asfloat(s19), asfloat(v58), asfloat(v53))); // e260
                v55 = asuint(mad(asfloat(s19), asfloat(v59), asfloat(v55))); // e264
                v54 = asuint(mad(asfloat(s19), asfloat(v60), asfloat(v54))); // e268
                v52 = asuint(mad(asfloat(s19), asfloat(v61), asfloat(v52))); // e26c
            }
            v47 = asuint(max(0.0001f, (-asfloat(s74)))); // e278
            v49 = asuint(max(asfloat(v55), asfloat(v57))); // e284
            v54 = asuint(max(asfloat(v54), asfloat(v56))); // e288
            v52 = asuint(max(asfloat(v52), asfloat(v53))); // e28c
            v50 = asuint((asfloat(s31) - asfloat(v50))); // e290
            v47 = asuint((1.0f / asfloat(v47))); // e294
            v49 = asuint((asfloat(v54) + asfloat(v49))); // e298
            v49 = asuint((asfloat(v49) + asfloat(v52))); // e29c
            v47 = asuint(mul_leg(asfloat(v50), asfloat(v47))); // e2a0
            v49 = asuint((-1.442695f * asfloat(v49))); // e2a4
            s16 = buf(e_1_e0).Load(b_1_e0 + 76u); // e2b0
            v47 = asuint(max(0.0f, asfloat(v47))); // e2b8
            v47 = asuint((asfloat(v49) * asfloat(v47))); // e2bc
            v47 = asuint((asfloat(s16) * asfloat(v47))); // e2c4
            v47 = asuint(exp2(asfloat(v47))); // e2c8
            v47 = asuint((1.0f - asfloat(v47))); // e2cc
            v51 = asuint(max(asfloat(v51), asfloat(v47))); // e2d0
        }
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e2e0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // e2e0
        v47 = asuint(saturate(asfloat(v51))); // e2e8
        v50 = 0x8u & v27; // e2f0
        { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 112u); s24 = t.x; s25 = t.y; s26 = t.z; s27 = t.w; } // e2f8
        v46 = m10 ? s21 : v46; // e300
        v47 = asuint(mad(asfloat(s17), asfloat(v47), asfloat(s16))); // e308
        v46 = m12 ? s22 : v46; // e310
        v46 = vcc ? s23 : v46; // e318
        v49 = s24; // e324
        v49 = m10 ? s25 : v49; // e328
        m10 = true; // e330
        v49 = m12 ? s26 : v49; // e334
        v49 = vcc ? s27 : v49; // e33c
        v47 = asuint((asfloat(v47) * asfloat(v49))); // e344
        v49 = 0x3f800000u; // e348
        if (0x0u == v50)
        {
            v49 = asuint(tex(e_0_760).Load(int3(int2(v48, v43), 0)).x); // e364
        }
        v43 = 0x0u; // e374
        m10 = true; // e378
        if (0.0f < asfloat(v49))
        {
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 80u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // e388
            { uint4 t = buf(e_1_e0).Load4(b_1_e0 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // e388
            v43 = asuint((asfloat(s14) + -1.0f)); // e394
            v43 = asuint(mad(asfloat(v43), asfloat(v49), 1.0f)); // e39c
            v46 = asuint((asfloat(v43) * asfloat(v46))); // e3a4
            v43 = v49; // e3a8
        }
        m10 = (2.0f > asfloat(v46)); // e3b0
        m26 = (vcc || m10); // e3b8
        vcc = m40; // e3bc
        v49 = m26 ? 0x1u : 0x0u; // e3c0
        v51 = v49; // e3c8
        if (vcc)
        {
            v48 = 0xffffffffu; // e3d0
            m10 = !m26; // e3d4
            m24 = true; // e3d8
            if (m10)
            {
                s20 = 0x92u; // e3e8
                s21 = 0xc00000u; // e3ec
                s22 = 0x14000000u; // e3f4
                s23 = 0x0u; // e3f8
                { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v38), asfloat(v40)), 0.0f); v50 = asuint(t.x); v51 = asuint(t.y); } // e400
                v48 = asuint((asfloat(v37) - asfloat(v50))); // e410
                v50 = asuint(mad(0.5f, asfloat(v42), asfloat(v51))); // e414
                v48 = asuint((asfloat(v48) * asfloat(v47))); // e41c
                vcc = (asfloat(v37) > asfloat(v50)); // e420
                m10 = !(2.0f < asfloat(v48)); // e424
                m10 = (m10 || vcc); // e42c
                v48 = m10 ? 0xffffffffu : 0x0u; // e430
            }
            vcc = (0xffffffffu == v48); // e43c
            v51 = vcc ? 0x1u : 0x0u; // e440
        }
        v48 = asuint((0.25f * asfloat(v45))); // e450
        v50 = asuint((0.5f * asfloat(v44))); // e458
        v52 = asuint((asfloat(v45) + asfloat(v45))); // e45c
        v54 = asuint((-0.125f * asfloat(v44))); // e460
        v55 = asuint((0.5f * asfloat(v45))); // e468
        v48 = asuint(mad(asfloat(s51), asfloat(v48), asfloat(v40))); // e46c
        v50 = asuint(mad(asfloat(s51), asfloat(v50), asfloat(v40))); // e474
        v52 = asuint(mad(asfloat(s50), asfloat(v52), asfloat(v38))); // e47c
        v53 = asuint(mad(asfloat(s50), (-asfloat(v44)), asfloat(v38))); // e484
        s23 = 0x0u; // e48c
        s22 = 0x18500000u; // e490
        s21 = 0xc00000u; // e498
        s20 = 0x3092u; // e4a0
        v55 = asuint(mad(asfloat(s50), asfloat(v55), asfloat(v38))); // e4a4
        v54 = asuint(mad(asfloat(s51), asfloat(v54), asfloat(v40))); // e4ac
        m28 = true; // e4b4
        v48 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v53), asfloat(v48)), asfloat(v37))); // e4bc
        v50 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v52), asfloat(v50)), asfloat(v37))); // e4c8
        v52 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v55), asfloat(v54)), asfloat(v37))); // e4d4
        v48 = asuint((asfloat(v50) + asfloat(v48))); // e4e4
        v50 = asuint((asfloat(v48) + asfloat(v52))); // e4ec
        v48 = asuint((0.33333334f * asfloat(v50))); // e4f0
        if (0x0u == v51)
        {
            vcc = (0.0001f <= asfloat(v48)); // e500
            v51 = 0x0u; // e508
            m10 = !m8; // e50c
            m10 = (m10 || vcc); // e510
            m30 = true; // e514
            if (m10)
            {
                v45 = asuint((asfloat(v46) * asfloat(v45))); // e51c
                v44 = asuint((asfloat(v46) * asfloat(v44))); // e520
                v51 = v38; // e52c
                v54 = v40; // e530
                v52 = asuint((asfloat(s50) * asfloat(v45))); // e534
                v53 = asuint((asfloat(v44) * asfloat(v34))); // e538
                v44 = asuint((asfloat(s50) * asfloat(v44))); // e53c
                v45 = asuint((asfloat(v45) * asfloat(v34))); // e540
                v58 = v38; // e544
                v55 = asuint((0.9238795f * asfloat(v52))); // e548
                v56 = asuint((0.9238795f * asfloat(v53))); // e550
                v57 = asuint((0.9238795f * asfloat(v44))); // e558
                s20 = 0x92u; // e560
                s21 = 0xc00000u; // e564
                v55 = asuint(mad(0.38268343f, asfloat(v44), (-asfloat(v55)))); // e56c
                v56 = asuint(mad(0.38268343f, asfloat(v45), asfloat(v56))); // e578
                s22 = 0x14000000u; // e580
                s23 = 0x0u; // e584
                v59 = v40; // e588
                v51 = asuint(mad(0.081189886f, asfloat(v55), asfloat(v51))); // e58c
                v55 = asuint((0.9238795f * asfloat(v45))); // e594
                v54 = asuint(mad(0.081189886f, asfloat(v56), asfloat(v54))); // e59c
                v56 = asuint(mad(0.38268343f, asfloat(v52), (-asfloat(v57)))); // e5a4
                v57 = asuint((0.92387974f * asfloat(v44))); // e5b0
                v61 = v38; // e5b8
                v55 = asuint(mad(-0.38268343f, asfloat(v53), (-asfloat(v55)))); // e5bc
                v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v54)), 0.0f).x); // e5cc
                v54 = v40; // e5d8
                v58 = asuint(mad(0.17469282f, asfloat(v56), asfloat(v58))); // e5dc
                v56 = v57; // e5e4
                v62 = v40; // e5e8
                v63 = v38; // e5ec
                v54 = asuint(mad(0.17469282f, asfloat(v55), asfloat(v54))); // e5f0
                v55 = v38; // e5f8
                v56 = asuint(mad(0.38268298f, asfloat(v52), asfloat(v56))); // e5fc
                v64 = v40; // e604
                v65 = v40; // e608
                v57 = asuint(mad(-0.38268295f, asfloat(v52), (-asfloat(v57)))); // e60c
                v50 = asuint((0.00032552084f * asfloat(v50))); // e618
                v55 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v55))); // e620
                v56 = asuint((0.38268298f * asfloat(v53))); // e628
                v50 = m8 ? 0x3a800000u : v50; // e630
                v56 = asuint(mad(0.92387974f, asfloat(v45), (-asfloat(v56)))); // e63c
                v59 = asuint(mad(0.28937906f, asfloat(v56), asfloat(v59))); // e648
                v56 = asuint((0.3826839f * asfloat(v44))); // e650
                v60 = asuint(mad(-0.9238793f, asfloat(v52), (-asfloat(v56)))); // e658
                v56 = asuint(mad(0.9238793f, asfloat(v52), asfloat(v56))); // e664
                v61 = asuint(mad(0.421875f, asfloat(v60), asfloat(v61))); // e66c
                v60 = asuint((0.3826839f * asfloat(v45))); // e674
                v60 = asuint(mad(0.9238793f, asfloat(v53), (-asfloat(v60)))); // e67c
                v62 = asuint(mad(0.421875f, asfloat(v60), asfloat(v62))); // e688
                v60 = asuint((0.38268384f * asfloat(v44))); // e690
                v60 = asuint(mad(0.9238794f, asfloat(v52), (-asfloat(v60)))); // e698
                v63 = asuint(mad(0.5700449f, asfloat(v60), asfloat(v63))); // e6a4
                v60 = asuint((0.38268384f * asfloat(v45))); // e6ac
                v60 = asuint(mad(-0.9238794f, asfloat(v53), (-asfloat(v60)))); // e6b4
                v64 = asuint(mad(0.5700449f, asfloat(v60), asfloat(v64))); // e6c0
                v60 = asuint((0.3826839f * asfloat(v52))); // e6c8
                v52 = asuint((0.9238793f * asfloat(v53))); // e6d0
                v44 = asuint(mad(0.9238793f, asfloat(v44), (-asfloat(v60)))); // e6d8
                v60 = v38; // e6e4
                v60 = asuint(mad(0.7323776f, asfloat(v44), asfloat(v60))); // e6e8
                v44 = asuint((0.3826839f * asfloat(v53))); // e6f0
                v44 = asuint(mad(0.9238793f, asfloat(v45), asfloat(v44))); // e6f8
                v65 = asuint(mad(0.7323776f, asfloat(v44), asfloat(v65))); // e700
                v44 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v58), asfloat(v54)), 0.0f).x); // e708
                v54 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v55), asfloat(v59)), 0.0f).x); // e714
                v55 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v61), asfloat(v62)), 0.0f).x); // e720
                v58 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v63), asfloat(v64)), 0.0f).x); // e72c
                v59 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v65)), 0.0f).x); // e738
                v60 = v38; // e744
                v61 = v40; // e748
                v62 = v37; // e74c
                v63 = v37; // e750
                v64 = v37; // e754
                v60 = asuint(mad(0.90773046f, asfloat(v57), asfloat(v60))); // e758
                v57 = asuint((0.92387974f * asfloat(v45))); // e760
                v45 = asuint(mad(0.3826839f, asfloat(v45), (-asfloat(v52)))); // e768
                v52 = v38; // e774
                v65 = v37; // e778
                v57 = asuint(mad(0.38268295f, asfloat(v53), (-asfloat(v57)))); // e77c
                v53 = v40; // e788
                v52 = asuint(mad(1.0952f, asfloat(v56), asfloat(v52))); // e78c
                v56 = v37; // e794
                v61 = asuint(mad(0.90773046f, asfloat(v57), asfloat(v61))); // e798
                v53 = asuint(mad(1.0952f, asfloat(v45), asfloat(v53))); // e7a0
                v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // e7a8
                v45 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v53)), 0.0f).x); // e7b4
                v52 = asuint((mad(asfloat(v43), 0.5f, 0.5f) * 2.0f)); // e7c0
                v53 = v37; // e7c8
                v60 = v37; // e7cc
                v61 = v37; // e7d0
                v52 = asuint((asfloat(v46) * asfloat(v52))); // e7d4
                v52 = asuint((asfloat(v52) * asfloat(v39))); // e7d8
                v53 = asuint(mad(-0.081189886f, asfloat(v52), asfloat(v53))); // e7dc
                v56 = asuint(mad(-0.17469282f, asfloat(v52), asfloat(v56))); // e7e4
                v60 = asuint(mad(-0.28937906f, asfloat(v52), asfloat(v60))); // e7ec
                v61 = asuint(mad(-0.421875f, asfloat(v52), asfloat(v61))); // e7f4
                v62 = asuint(mad(-0.5700449f, asfloat(v52), asfloat(v62))); // e7fc
                v63 = asuint(mad(-0.7323776f, asfloat(v52), asfloat(v63))); // e804
                v64 = asuint(mad(-0.90773046f, asfloat(v52), asfloat(v64))); // e80c
                v65 = asuint(mad(-1.0952f, asfloat(v52), asfloat(v65))); // e814
                m22 = (asfloat(v53) > asfloat(v51)); // e820
                v52 = m22 ? 0x3f6b3724u : 0x0u; // e828
                v51 = asuint((asfloat(v52) * asfloat(v51))); // e834
                m18 = (asfloat(v56) > asfloat(v44)); // e83c
                m20 = (asfloat(v60) > asfloat(v54)); // e848
                m12 = (asfloat(v61) > asfloat(v55)); // e854
                m10 = (asfloat(v62) > asfloat(v58)); // e860
                vcc = (asfloat(v63) > asfloat(v59)); // e86c
                v53 = m18 ? 0x3f534755u : 0x0u; // e870
                v51 = asuint(mad(asfloat(v53), asfloat(v44), asfloat(v51))); // e87c
                v44 = asuint((asfloat(v53) + asfloat(v52))); // e880
                v52 = m20 ? 0x3f35eb41u : 0x0u; // e884
                v53 = m10 ? 0x3edc2314u : 0x0u; // e890
                v51 = asuint(mad(asfloat(v52), asfloat(v54), asfloat(v51))); // e89c
                v44 = asuint((asfloat(v44) + asfloat(v52))); // e8a0
                v52 = m12 ? 0x3f140000u : 0x0u; // e8a4
                v54 = vcc ? 0x3e8905ceu : 0x0u; // e8b0
                v44 = asuint((asfloat(v44) + asfloat(v52))); // e8bc
                v51 = asuint(mad(asfloat(v52), asfloat(v55), asfloat(v51))); // e8c0
                m14 = (asfloat(v64) > asfloat(v57)); // e8c8
                m16 = (asfloat(v65) > asfloat(v45)); // e8d4
                v44 = asuint((asfloat(v44) + asfloat(v53))); // e8dc
                v51 = asuint(mad(asfloat(v53), asfloat(v58), asfloat(v51))); // e8e0
                v52 = m14 ? 0x3dbcf7d0u : 0x0u; // e8e4
                v55 = m16 ? 0xbdc2f830u : 0x0u; // e8f0
                v44 = asuint((asfloat(v44) + asfloat(v54))); // e8fc
                v51 = asuint(mad(asfloat(v54), asfloat(v59), asfloat(v51))); // e900
                v44 = asuint((asfloat(v44) + asfloat(v52))); // e904
                v51 = asuint(mad(asfloat(v52), asfloat(v57), asfloat(v51))); // e908
                v44 = asuint((asfloat(v44) + asfloat(v55))); // e90c
                v51 = asuint(mad(asfloat(v55), asfloat(v45), asfloat(v51))); // e910
                v53 = asuint(max(0.00001f, asfloat(v44))); // e914
                m24 = lg(0.0f, asfloat(v44)); // e91c
                v52 = asuint((1.0f / asfloat(v53))); // e924
                v45 = asuint(mad(asfloat(v52), (-asfloat(v51)), asfloat(v37))); // e928
                v51 = asuint((1.0f / asfloat(v46))); // e930
                v45 = asuint((asfloat(v45) * asfloat(v47))); // e934
                v44 = m24 ? v45 : 0x0u; // e938
                v44 = asuint(saturate(mul_leg(asfloat(v44), asfloat(v51)))); // e940
                v44 = asuint(max(0.03125f, asfloat(v44))); // e948
                v45 = asuint((asfloat(v44) * asfloat(v44))); // e950
                v44 = asuint(saturate((3.0f * asfloat(v44)))); // e954
                v51 = asuint(min(0.0065917973f, asfloat(v45))); // e960
                v52 = asuint(min(0.030517584f, asfloat(v45))); // e968
                v53 = asuint(min(0.08374024f, asfloat(v45))); // e970
                v54 = asuint(min(0.17797852f, asfloat(v45))); // e978
                v44 = asuint((asfloat(v44) * asfloat(v43))); // e980
                v51 = asuint(saturate((-0.0009765625f + asfloat(v51)))); // e984
                v52 = asuint(saturate((-0.0065917973f + asfloat(v52)))); // e990
                v53 = asuint(saturate((-0.030517584f + asfloat(v53)))); // e99c
                v54 = asuint(saturate((-0.08374024f + asfloat(v54)))); // e9a8
                v51 = m22 ? 0x0u : v51; // e9b4
                v52 = m18 ? 0x0u : v52; // e9bc
                v53 = m20 ? 0x0u : v53; // e9c4
                v54 = m12 ? 0x0u : v54; // e9cc
                v50 = asuint((asfloat(v51) + asfloat(v50))); // e9d4
                v51 = asuint(min(0.32495117f, asfloat(v45))); // e9d8
                v50 = asuint((asfloat(v50) + asfloat(v52))); // e9e0
                v52 = asuint(min(0.53637695f, asfloat(v45))); // e9e4
                v51 = asuint(saturate((-0.17797852f + asfloat(v51)))); // e9ec
                v50 = asuint((asfloat(v50) + asfloat(v53))); // e9f8
                v53 = asuint(min(0.8239746f, asfloat(v45))); // e9fc
                v52 = asuint(saturate((-0.32495117f + asfloat(v52)))); // ea04
                v51 = m10 ? 0x0u : v51; // ea10
                v50 = asuint((asfloat(v50) + asfloat(v54))); // ea18
                v53 = asuint(saturate((-0.53637695f + asfloat(v53)))); // ea1c
                v54 = asuint(min(1.1994629f, asfloat(v45))); // ea28
                v52 = vcc ? 0x0u : v52; // ea30
                v45 = asuint((1.0f / asfloat(v45))); // ea38
                v50 = asuint((asfloat(v50) + asfloat(v51))); // ea3c
                v53 = m14 ? 0x0u : v53; // ea40
                v51 = asuint(saturate((-0.8239746f + asfloat(v54)))); // ea48
                v50 = asuint((asfloat(v50) + asfloat(v52))); // ea54
                v51 = m16 ? 0x0u : v51; // ea58
                v50 = asuint((asfloat(v50) + asfloat(v53))); // ea60
                v50 = asuint((asfloat(v50) + asfloat(v51))); // ea64
                v45 = asuint(mul_leg(asfloat(v50), asfloat(v45))); // ea68
                v48 = asuint((asfloat(v45) * asfloat(v48))); // ea6c
                v45 = m8 ? v48 : v45; // ea70
                v51 = asuint((asfloat(v45) * asfloat(v45))); // ea78
                v45 = asuint(mad(asfloat(v45), -2.0f, 3.0f)); // ea7c
                v45 = asuint(mad(asfloat(v51), asfloat(v45), (-asfloat(v51)))); // ea88
                v51 = asuint(mad(asfloat(v44), asfloat(v45), asfloat(v51))); // ea90
            }
            v48 = v51; // ea98
        }
        v44 = v48; // eaa4
    }
    // eab0: whether every lane of the console wave holds the same v48 (a NaN is unlike everything)
    if (g21f)
    {
        float x = asfloat(v48);
        bool odd = (asuint(x) & 0x7fffffffu) > 0x7f800000u;
        uint k = x == 0.0f ? 0u : asuint(x);
        InterlockedMin(wave_words[11u + own * WORDS], odd ? 0u : k);
        InterlockedMax(wave_words[12u + own * WORDS], odd ? 0xffffffffu : k);
    }
    GroupMemoryBarrierWithGroupSync();
    if (g21f) scc = wave_words[11u + own * WORDS] != wave_words[12u + own * WORDS];
    if (g21f)
    {
        if (scc)
        {
            v41 = 0x1u ^ v41; // eac0
            v44 = 0x0u; // eac4
            vcc = m40; // eac8
            v35 = asuint(tex_array(e_0_5e0).Load(int4(int3(v41, v35, v44), 0)).x); // ead0
            v35 = asuint((asfloat(v35) + asfloat(v36))); // eae0
            v35 = asuint(fract(asfloat(v35))); // eae4
            v36 = asuint(trunc(asfloat(v35))); // eae8
            v35 = asuint((asfloat(v35) - asfloat(v36))); // eaec
            v36 = asuint(sin_turns(asfloat(v35))); // eaf0
            v41 = asuint(cos_turns(asfloat(v35))); // eaf4
            if (vcc)
            {
                v35 = 0xffffffffu; // eafc
                m10 = !m26; // eb00
                m24 = true; // eb04
                if (m10)
                {
                    s20 = 0x92u; // eb14
                    s21 = 0xc00000u; // eb18
                    s22 = 0x14000000u; // eb20
                    s23 = 0x0u; // eb24
                    { float4 t = tex(e_0_520).SampleLevel(samp_2, float2(asfloat(v38), asfloat(v40)), 0.0f); v44 = asuint(t.x); v45 = asuint(t.y); } // eb2c
                    v35 = asuint((asfloat(v37) - asfloat(v44))); // eb3c
                    v42 = asuint(mad(0.5f, asfloat(v42), asfloat(v45))); // eb40
                    v35 = asuint((asfloat(v35) * asfloat(v47))); // eb48
                    vcc = (asfloat(v37) > asfloat(v42)); // eb4c
                    m10 = !(2.0f < asfloat(v35)); // eb50
                    m10 = (m10 || vcc); // eb58
                    v35 = m10 ? 0xffffffffu : 0x0u; // eb5c
                }
                vcc = (0xffffffffu == v35); // eb68
                v49 = vcc ? 0x1u : 0x0u; // eb6c
            }
            v35 = asuint((asfloat(s51) * 0.5f)); // eb7c
            v42 = asuint((asfloat(s50) + asfloat(s50))); // eb84
            v50 = asuint((-0.125f * asfloat(s51))); // eb8c
            v51 = asuint((asfloat(s50) * 0.5f)); // eb98
            v44 = asuint(mad(asfloat(v34), asfloat(v36), asfloat(v40))); // eba0
            v35 = asuint(mad(asfloat(v35), asfloat(v41), asfloat(v40))); // eba8
            v42 = asuint(mad(asfloat(v42), asfloat(v36), asfloat(v38))); // ebb0
            v45 = asuint(mad(asfloat(v41), (-asfloat(s50)), asfloat(v38))); // ebb8
            s23 = 0x0u; // ebc0
            s22 = 0x18500000u; // ebc4
            s21 = 0xc00000u; // ebcc
            s20 = 0x3092u; // ebd4
            v51 = asuint(mad(asfloat(v51), asfloat(v36), asfloat(v38))); // ebd8
            v50 = asuint(mad(asfloat(v50), asfloat(v41), asfloat(v40))); // ebe0
            m26 = true; // ebe8
            v44 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v45), asfloat(v44)), asfloat(v37))); // ebf0
            v35 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v42), asfloat(v35)), asfloat(v37))); // ebfc
            v42 = asuint(tex(e_0_360).SampleCmpLevelZero(samp_3, float2(asfloat(v51), asfloat(v50)), asfloat(v37))); // ec08
            v35 = asuint((asfloat(v35) + asfloat(v44))); // ec18
            v35 = asuint((asfloat(v35) + asfloat(v42))); // ec20
            v44 = asuint((0.33333334f * asfloat(v35))); // ec24
            if (0x0u == v49)
            {
                vcc = (0.0001f <= asfloat(v44)); // ec34
                v42 = 0x0u; // ec3c
                m10 = !m8; // ec40
                m10 = (m10 || vcc); // ec44
                m28 = true; // ec48
                if (m10)
                {
                    v36 = asuint((asfloat(v36) * asfloat(v46))); // ec50
                    v41 = asuint((asfloat(v41) * asfloat(v46))); // ec54
                    v42 = v38; // ec60
                    v45 = v40; // ec64
                    v49 = asuint((asfloat(s50) * asfloat(v36))); // ec68
                    v36 = asuint((asfloat(v36) * asfloat(v34))); // ec6c
                    v50 = asuint((asfloat(s50) * asfloat(v41))); // ec70
                    v34 = asuint((asfloat(v41) * asfloat(v34))); // ec74
                    s20 = 0x92u; // ec78
                    v41 = asuint((0.9238795f * asfloat(v49))); // ec7c
                    v51 = asuint((0.38268343f * asfloat(v36))); // ec84
                    v52 = asuint((0.9238795f * asfloat(v50))); // ec8c
                    v53 = asuint((0.9238795f * asfloat(v36))); // ec94
                    v54 = asuint((0.92387974f * asfloat(v50))); // ec9c
                    v41 = asuint(mad(0.38268343f, asfloat(v50), (-asfloat(v41)))); // eca4
                    v51 = asuint(mad(0.9238795f, asfloat(v34), asfloat(v51))); // ecb0
                    v52 = asuint(mad(0.38268343f, asfloat(v49), (-asfloat(v52)))); // ecb8
                    v53 = asuint(mad(-0.38268343f, asfloat(v34), (-asfloat(v53)))); // ecc4
                    s21 = 0xc00000u; // ecd0
                    v42 = asuint(mad(0.081189886f, asfloat(v41), asfloat(v42))); // ecd8
                    v41 = v38; // ece0
                    v45 = asuint(mad(0.081189886f, asfloat(v51), asfloat(v45))); // ece4
                    v51 = v40; // ecec
                    s22 = 0x14000000u; // ecf0
                    s23 = 0x0u; // ecf4
                    v41 = asuint(mad(0.17469282f, asfloat(v52), asfloat(v41))); // ecf8
                    v52 = v54; // ed00
                    v51 = asuint(mad(0.17469282f, asfloat(v53), asfloat(v51))); // ed04
                    v53 = asuint((0.38268298f * asfloat(v34))); // ed0c
                    v42 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v42), asfloat(v45)), 0.0f).x); // ed18
                    v55 = asuint((0.3826839f * asfloat(v50))); // ed24
                    v52 = asuint(mad(0.38268298f, asfloat(v49), asfloat(v52))); // ed2c
                    v41 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v41), asfloat(v51)), 0.0f).x); // ed34
                    v51 = v38; // ed40
                    v45 = asuint(mad(0.92387974f, asfloat(v36), (-asfloat(v53)))); // ed44
                    v53 = v40; // ed50
                    v57 = asuint((0.3826839f * asfloat(v36))); // ed54
                    v58 = v40; // ed5c
                    v51 = asuint(mad(0.28937906f, asfloat(v52), asfloat(v51))); // ed60
                    v52 = v38; // ed68
                    v53 = asuint(mad(0.28937906f, asfloat(v45), asfloat(v53))); // ed6c
                    v45 = asuint(mad(-0.9238793f, asfloat(v49), (-asfloat(v55)))); // ed74
                    v57 = asuint(mad(0.9238793f, asfloat(v34), (-asfloat(v57)))); // ed80
                    v59 = asuint((0.38268384f * asfloat(v50))); // ed8c
                    v60 = v38; // ed94
                    v51 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v51), asfloat(v53)), 0.0f).x); // ed98
                    v52 = asuint(mad(0.421875f, asfloat(v45), asfloat(v52))); // eda4
                    v45 = asuint((0.38268384f * asfloat(v36))); // edac
                    v58 = asuint(mad(0.421875f, asfloat(v57), asfloat(v58))); // edb4
                    v53 = asuint(mad(0.9238794f, asfloat(v49), (-asfloat(v59)))); // edbc
                    v59 = asuint((0.9238793f * asfloat(v36))); // edc8
                    v57 = asuint((0.3826839f * asfloat(v49))); // edd0
                    v45 = asuint(mad(-0.9238794f, asfloat(v34), (-asfloat(v45)))); // edd8
                    v61 = v40; // ede4
                    v60 = asuint(mad(0.5700449f, asfloat(v53), asfloat(v60))); // ede8
                    v56 = asuint((0.92387974f * asfloat(v36))); // edf0
                    v50 = asuint(mad(0.9238793f, asfloat(v50), (-asfloat(v57)))); // edf8
                    v57 = v38; // ee04
                    v61 = asuint(mad(0.5700449f, asfloat(v45), asfloat(v61))); // ee08
                    v59 = asuint(mad(0.3826839f, asfloat(v34), asfloat(v59))); // ee10
                    v62 = v40; // ee18
                    v52 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v52), asfloat(v58)), 0.0f).x); // ee1c
                    v57 = asuint(mad(0.7323776f, asfloat(v50), asfloat(v57))); // ee28
                    v45 = asuint(mad(-0.38268295f, asfloat(v49), (-asfloat(v54)))); // ee30
                    v53 = v38; // ee3c
                    v50 = asuint(mad(0.38268295f, asfloat(v34), (-asfloat(v56)))); // ee40
                    v54 = v40; // ee4c
                    v34 = asuint((0.9238793f * asfloat(v34))); // ee50
                    v62 = asuint(mad(0.7323776f, asfloat(v59), asfloat(v62))); // ee58
                    v56 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v60), asfloat(v61)), 0.0f).x); // ee60
                    v55 = asuint(mad(0.9238793f, asfloat(v49), asfloat(v55))); // ee6c
                    v53 = asuint(mad(0.90773046f, asfloat(v45), asfloat(v53))); // ee74
                    v54 = asuint(mad(0.90773046f, asfloat(v50), asfloat(v54))); // ee7c
                    v34 = asuint(mad(0.3826839f, asfloat(v36), (-asfloat(v34)))); // ee84
                    v57 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v57), asfloat(v62)), 0.0f).x); // ee90
                    v38 = asuint(mad(1.0952f, asfloat(v55), asfloat(v38))); // ee9c
                    v45 = v37; // eea4
                    v36 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v53), asfloat(v54)), 0.0f).x); // eea8
                    v40 = asuint(mad(1.0952f, asfloat(v34), asfloat(v40))); // eeb4
                    v49 = v37; // eebc
                    v50 = v37; // eec0
                    v55 = v37; // eec4
                    v35 = asuint((0.00032552084f * asfloat(v35))); // eec8
                    v34 = asuint(tex(e_0_360).SampleLevel(samp_2, float2(asfloat(v38), asfloat(v40)), 0.0f).x); // eed0
                    v38 = asuint((mad(asfloat(v43), 0.5f, 0.5f) * 2.0f)); // eedc
                    v40 = v37; // eee4
                    v35 = m8 ? 0x3a800000u : v35; // eee8
                    v38 = asuint((asfloat(v46) * asfloat(v38))); // eef4
                    v38 = asuint((asfloat(v38) * asfloat(v39))); // eef8
                    v39 = v37; // eefc
                    v40 = asuint(mad(-0.081189886f, asfloat(v38), asfloat(v40))); // ef00
                    v39 = asuint(mad(-0.17469282f, asfloat(v38), asfloat(v39))); // ef08
                    v45 = asuint(mad(-0.28937906f, asfloat(v38), asfloat(v45))); // ef10
                    v49 = asuint(mad(-0.421875f, asfloat(v38), asfloat(v49))); // ef18
                    v50 = asuint(mad(-0.5700449f, asfloat(v38), asfloat(v50))); // ef20
                    v55 = asuint(mad(-1.0952f, asfloat(v38), asfloat(v55))); // ef28
                    m12 = (asfloat(v40) > asfloat(v42)); // ef34
                    vcc = (asfloat(v39) > asfloat(v41)); // ef40
                    v39 = v37; // ef44
                    v40 = m12 ? 0x3f6b3724u : 0x0u; // ef48
                    v53 = vcc ? 0x3f534755u : 0x0u; // ef54
                    v39 = asuint(mad(-0.7323776f, asfloat(v38), asfloat(v39))); // ef60
                    m14 = (asfloat(v45) > asfloat(v51)); // ef6c
                    v45 = v37; // ef74
                    v54 = m14 ? 0x3f35eb41u : 0x0u; // ef78
                    v45 = asuint(mad(-0.90773046f, asfloat(v38), asfloat(v45))); // ef84
                    m10 = (asfloat(v49) > asfloat(v52)); // ef90
                    v49 = asuint((asfloat(v53) + asfloat(v40))); // ef98
                    v40 = asuint((asfloat(v40) * asfloat(v42))); // ef9c
                    v49 = asuint((asfloat(v49) + asfloat(v54))); // efa0
                    v40 = asuint(mad(asfloat(v53), asfloat(v41), asfloat(v40))); // efa4
                    m16 = (asfloat(v50) > asfloat(v56)); // efac
                    v50 = m10 ? 0x3f140000u : 0x0u; // efb4
                    v40 = asuint(mad(asfloat(v54), asfloat(v51), asfloat(v40))); // efc0
                    m18 = (asfloat(v39) > asfloat(v57)); // efc8
                    v39 = m16 ? 0x3edc2314u : 0x0u; // efd0
                    v42 = asuint((asfloat(v49) + asfloat(v50))); // efdc
                    m20 = (asfloat(v45) > asfloat(v36)); // efe4
                    v40 = asuint(mad(asfloat(v50), asfloat(v52), asfloat(v40))); // efec
                    v38 = m18 ? 0x3e8905ceu : 0x0u; // eff0
                    v41 = asuint((asfloat(v42) + asfloat(v39))); // effc
                    v42 = m20 ? 0x3dbcf7d0u : 0x0u; // f000
                    m22 = (asfloat(v55) > asfloat(v34)); // f010
                    v40 = asuint(mad(asfloat(v39), asfloat(v56), asfloat(v40))); // f018
                    v41 = asuint((asfloat(v41) + asfloat(v38))); // f01c
                    v45 = m22 ? 0xbdc2f830u : 0x0u; // f020
                    v40 = asuint(mad(asfloat(v38), asfloat(v57), asfloat(v40))); // f02c
                    v41 = asuint((asfloat(v41) + asfloat(v42))); // f030
                    v40 = asuint(mad(asfloat(v42), asfloat(v36), asfloat(v40))); // f034
                    v39 = asuint((asfloat(v41) + asfloat(v45))); // f038
                    v40 = asuint(mad(asfloat(v45), asfloat(v34), asfloat(v40))); // f03c
                    v34 = asuint((1.0f / asfloat(v46))); // f040
                    v38 = asuint(max(0.00001f, asfloat(v39))); // f044
                    m24 = lg(0.0f, asfloat(v39)); // f04c
                    v36 = asuint((1.0f / asfloat(v38))); // f054
                    v37 = asuint(mad((-asfloat(v40)), asfloat(v36), asfloat(v37))); // f058
                    v36 = asuint((asfloat(v37) * asfloat(v47))); // f060
                    v36 = m24 ? v36 : 0x0u; // f064
                    v34 = asuint(saturate(mul_leg(asfloat(v36), asfloat(v34)))); // f06c
                    v34 = asuint(max(0.03125f, asfloat(v34))); // f074
                    v36 = asuint((asfloat(v34) * asfloat(v34))); // f07c
                    v34 = asuint(saturate((3.0f * asfloat(v34)))); // f080
                    v37 = asuint(min(0.0065917973f, asfloat(v36))); // f08c
                    v38 = asuint(min(0.030517584f, asfloat(v36))); // f094
                    v39 = asuint(min(0.08374024f, asfloat(v36))); // f09c
                    v40 = asuint(min(0.17797852f, asfloat(v36))); // f0a4
                    v34 = asuint((asfloat(v34) * asfloat(v43))); // f0ac
                    v37 = asuint(saturate((-0.0009765625f + asfloat(v37)))); // f0b0
                    v38 = asuint(saturate((-0.0065917973f + asfloat(v38)))); // f0bc
                    v39 = asuint(saturate((-0.030517584f + asfloat(v39)))); // f0c8
                    v40 = asuint(saturate((-0.08374024f + asfloat(v40)))); // f0d4
                    v37 = m12 ? 0x0u : v37; // f0e0
                    v38 = vcc ? 0x0u : v38; // f0e8
                    v39 = m14 ? 0x0u : v39; // f0f0
                    v40 = m10 ? 0x0u : v40; // f0f8
                    v35 = asuint((asfloat(v37) + asfloat(v35))); // f100
                    v37 = asuint(min(0.32495117f, asfloat(v36))); // f104
                    v35 = asuint((asfloat(v35) + asfloat(v38))); // f10c
                    v38 = asuint(min(0.53637695f, asfloat(v36))); // f110
                    v37 = asuint(saturate((-0.17797852f + asfloat(v37)))); // f118
                    v35 = asuint((asfloat(v35) + asfloat(v39))); // f124
                    v39 = asuint(min(0.8239746f, asfloat(v36))); // f128
                    v38 = asuint(saturate((-0.32495117f + asfloat(v38)))); // f130
                    v37 = m16 ? 0x0u : v37; // f13c
                    v35 = asuint((asfloat(v35) + asfloat(v40))); // f144
                    v39 = asuint(saturate((-0.53637695f + asfloat(v39)))); // f148
                    v40 = asuint(min(1.1994629f, asfloat(v36))); // f154
                    v38 = m18 ? 0x0u : v38; // f15c
                    v36 = asuint((1.0f / asfloat(v36))); // f164
                    v35 = asuint((asfloat(v35) + asfloat(v37))); // f168
                    v39 = m20 ? 0x0u : v39; // f16c
                    v37 = asuint(saturate((-0.8239746f + asfloat(v40)))); // f174
                    v35 = asuint((asfloat(v35) + asfloat(v38))); // f180
                    v37 = m22 ? 0x0u : v37; // f184
                    v35 = asuint((asfloat(v35) + asfloat(v39))); // f18c
                    v35 = asuint((asfloat(v35) + asfloat(v37))); // f190
                    v35 = asuint(mul_leg(asfloat(v35), asfloat(v36))); // f194
                    v36 = asuint((asfloat(v35) * asfloat(v44))); // f198
                    v35 = m8 ? v36 : v35; // f19c
                    v42 = asuint((asfloat(v35) * asfloat(v35))); // f1a4
                    v35 = asuint(mad(asfloat(v35), -2.0f, 3.0f)); // f1a8
                    v35 = asuint(mad(asfloat(v42), asfloat(v35), (-asfloat(v42)))); // f1b4
                    v42 = asuint(mad(asfloat(v34), asfloat(v35), asfloat(v42))); // f1bc
                }
                v44 = v42; // f1c4
            }
        }
        v37 = 0x3f800000u; // f1cc
        v34 = 0x0u; // f1d0
        vcc = m68; // f1d4
        if (vcc)
        {
            v12 = asuint(min(min(asfloat(v12), asfloat(v13)), asfloat(v14))); // f1dc
            v13 = uint(int(asfloat(s59))); // f1e4
            v12 = asuint(min(1.0f, asfloat(v12))); // f1e8
            s8 = v13; // f1ec
            v13 = asuint(min(asfloat(v12), asfloat(v33))); // f1f0
            scc = s8 == 0x3u; // f1f4
            m8 = scc; // f1f8
            v12 = m8 ? v12 : v13; // f1fc
            s8 = 0x41855556u; // f204
            v13 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -7.0f))); // f20c
            v37 = asuint(saturate(mad(asfloat(v12), asfloat(s8), -6.0f))); // f218
            v34 = asuint((asfloat(v13) * asfloat(v13))); // f224
        }
        v12 = asuint(saturate((asfloat(v34) + asfloat(v48)))); // f228
        v13 = asuint(saturate((asfloat(v34) + 1.0f))); // f230
        v14 = asuint(saturate((asfloat(v34) + asfloat(v44)))); // f238
        v38 = asuint((asfloat(v13) * asfloat(v12))); // f240
        v46 = asuint((asfloat(v14) * asfloat(v13))); // f244
    }
    if (g15f)
    {
        cnd = m2; // f248
        m2 = true; // f248
        if (cnd)
        {
            { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // f25c
            v13 = asuint((asfloat(s9) * asfloat(v25))); // f268
            v13 = asuint(mad(asfloat(s8), asfloat(v24), asfloat(v13))); // f26c
            v13 = asuint(mad(asfloat(s10), asfloat(v26), asfloat(v13))); // f270
            v12 = asuint(saturate((5.0f * asfloat(v13)))); // f274
            v13 = asuint(mad(-2.0f, asfloat(v12), 3.0f)); // f280
            v12 = asuint((asfloat(v12) * asfloat(v12))); // f288
            v12 = asuint(saturate(mad((-asfloat(v12)), asfloat(v13), 1.0f))); // f28c
            v38 = asuint((asfloat(v12) * asfloat(v38))); // f294
            v46 = asuint((asfloat(v12) * asfloat(v46))); // f298
        }
        vcc = (0.0001f < asfloat(v38)); // f2a0
        m2 = (0.0001f < asfloat(v46)); // f2a8
        v12 = asuint((asfloat(v38) * asfloat(v15))); // f2b4
        v13 = asuint((asfloat(v46) * asfloat(v15))); // f2b8
        vcc = (vcc || m2); // f2bc
        v13 = vcc ? v13 : v46; // f2c0
        v15 = vcc ? v12 : v38; // f2c4
        m2 = (0.0001f < asfloat(v13)); // f2c8
        vcc = (0.0001f < asfloat(v15)); // f2d4
        m2 = (vcc || m2); // f2dc
        m32 = true; // f2e0
        g22t = m2;
    }
    if (g22t)
    {
        v12 = asuint((1.0f - asfloat(v37))); // f2e8
        vcc = !m56; // f2ec
        if (vcc)
        {
            v14 = m66 ? 0x0u : v12; // f2f4
            scc = s72 == 0x0u; // f2fc
            if (!scc)
            {
                v5 = utex(e_0_6e0).Load(int3(int2(v30, v5), 0)).x; // f68c
                v5 = asuint(float(v5 & 0xffu)); // f69c
                v5 = asuint((0.003921569f * asfloat(v5))); // f6a0
                v14 = asuint(saturate(mad(asfloat(v5), asfloat(v5), asfloat(v14)))); // f6a8
            }
            else
            {
                { uint2 t = buf(e_0_140).Load2(b_0_140 + 1532u); s2 = t.x; s3 = t.y; } // f310
                v33 = s2 + v30; // f31c
                v34 = s3 + v5; // f320
                m2 = true; // f324
                v33 = asuint(float(v33)); // f328
                v34 = asuint(float(v34)); // f32c
                v33 = asuint((0.33333334f * asfloat(v33))); // f330
                v34 = asuint((0.33333334f * asfloat(v34))); // f338
                v35 = asuint(fract(asfloat(v33))); // f340
                vcc = (asfloat(v33) >= (-asfloat(v33))); // f344
                v33 = vcc ? v35 : asuint((-asfloat(v35))); // f34c
                v35 = asuint(fract(asfloat(v34))); // f354
                vcc = (asfloat(v34) >= (-asfloat(v34))); // f358
                v33 = asuint((3.0f * asfloat(v33))); // f360
                v34 = vcc ? v35 : asuint((-asfloat(v35))); // f368
                v33 = asuint(mad(9.0f, asfloat(v34), asfloat(v33))); // f370
                v33 = uint(int(asfloat(v33))); // f378
                v33 = s88 + v33; // f37c
                v34 = mul_hi(0x38e38e39u, v33); // f380
                v34 = v34 >> (0x1u & 31u); // f38c
                v34 = (v34 << (0x3u & 31u)) + v34; // f390
                v34 = v33 - v34; // f398
                v33 = 0x3f666666u; // f39c
                if (0x0u != v34)
                {
                    v33 = (v34 << (0x2u & 31u)) + 0x1cu; // f3a8
                    v33 = 0x1cu & v33; // f3b0
                    v33 = (0x18476352u >> (v33 & 31u)) & 0xfu; // f3b4
                    v33 = asuint(float(v33 & 0xffu)); // f3c0
                    v33 = asuint((0.1f * asfloat(v33))); // f3c4
                }
                v34 = asuint((0.5f * asfloat(v33))); // f3d0
                v35 = asuint(float(v30)); // f3d4
                v30 = v30 >> (0x1u & 31u); // f3e8
                v34 = asuint(trunc(asfloat(v34))); // f3ec
                v37 = v35; // f3f0
                v40 = v35; // f3f4
                v33 = asuint(mad(asfloat(v33), 0.5f, (-asfloat(v34)))); // f3f8
                v34 = asuint(float(v5)); // f400
                v5 = v5 >> (0x1u & 31u); // f404
                v36 = asuint(cos_turns(asfloat(v33))); // f408
                v39 = v34; // f40c
                v38 = v34; // f410
                v33 = asuint(sin_turns(asfloat(v33))); // f414
                v39 = asuint(mad(1.05f, asfloat(v36), asfloat(v39))); // f418
                v37 = asuint(mad(-1.05f, asfloat(v36), asfloat(v37))); // f420
                v35 = asuint(mad(1.05f, asfloat(v36), asfloat(v35))); // f428
                v38 = asuint(mad(1.05f, asfloat(v33), asfloat(v38))); // f430
                v40 = asuint(mad(1.05f, asfloat(v33), asfloat(v40))); // f438
                v34 = asuint(mad(-1.05f, asfloat(v33), asfloat(v34))); // f440
                v33 = uint(asfloat(v37)); // f448
                v37 = uint(asfloat(v39)); // f44c
                v36 = uint(asfloat(v38)); // f450
                v38 = uint(asfloat(v40)); // f454
                v35 = uint(asfloat(v35)); // f458
                v34 = uint(asfloat(v34)); // f45c
                v37 = v37 >> (0x1u & 31u); // f460
                v36 = v36 >> (0x1u & 31u); // f464
                v38 = v38 >> (0x1u & 31u); // f468
                v33 = v33 >> (0x1u & 31u); // f46c
                v34 = v34 >> (0x1u & 31u); // f470
                v35 = v35 >> (0x1u & 31u); // f474
                v39 = asuint(tex(e_0_6a0).Load(int3(int2(v33, v36), 0)).x); // f47c
                v40 = asuint(tex(e_0_6a0).Load(int3(int2(v38, v37), 0)).x); // f488
                v41 = asuint(tex(e_0_6a0).Load(int3(int2(v35, v34), 0)).x); // f494
                v37 = utex(e_0_6e0).Load(int3(int2(v38, v37), 0)).x; // f4a0
                v38 = asuint(tex(e_0_6a0).Load(int3(int2(v33, v34), 0)).x); // f4ac
                v36 = utex(e_0_6e0).Load(int3(int2(v33, v36), 0)).x; // f4b8
                v35 = utex(e_0_6e0).Load(int3(int2(v35, v34), 0)).x; // f4c4
                v33 = utex(e_0_6e0).Load(int3(int2(v33, v34), 0)).x; // f4d0
                v5 = utex(e_0_6e0).Load(int3(int2(v30, v5), 0)).x; // f4dc
                v34 = asuint((1.0f / abs(asfloat(v39)))); // f4ec
                v30 = asuint((1.0f / abs(asfloat(v40)))); // f4f8
                v40 = asuint(float(v37 & 0xffu)); // f504
                v37 = (v37 >> 13u) & 0x1u; // f508
                v42 = (v35 >> 13u) & 0x1u; // f514
                v35 = asuint(float(v35 & 0xffu)); // f51c
                v39 = asuint((1.0f / abs(asfloat(v41)))); // f520
                v34 = asuint(mad((-abs(asfloat(v32))), asfloat(v34), 1.0f)); // f528
                v41 = (v36 >> 13u) & 0x1u; // f530
                v37 = asuint(float(v37 & 0xffu)); // f538
                v43 = (v33 >> 13u) & 0x1u; // f540
                v30 = asuint(mad((-abs(asfloat(v32))), asfloat(v30), 1.0f)); // f548
                v38 = asuint((1.0f / abs(asfloat(v38)))); // f550
                m8 = (0.075f > abs(asfloat(v34))); // f558
                v34 = asuint((0.003921569f * asfloat(v40))); // f564
                v41 = asuint(float(v41 & 0xffu)); // f56c
                m2 = (0.075f > abs(asfloat(v30))); // f570
                v30 = asuint(float(v36 & 0xffu)); // f57c
                v36 = asuint(mad((-abs(asfloat(v32))), asfloat(v39), 1.0f)); // f580
                v39 = m8 ? 0x3f800000u : 0x0u; // f588
                v34 = asuint((asfloat(v34) * asfloat(v34))); // f590
                v40 = m2 ? 0x3f800000u : 0x0u; // f594
                v32 = asuint(mad((-abs(asfloat(v32))), asfloat(v38), 1.0f)); // f59c
                m2 = (0.075f > abs(asfloat(v36))); // f5a4
                v30 = asuint((0.003921569f * asfloat(v30))); // f5b0
                v37 = asuint((asfloat(v41) + asfloat(v37))); // f5b8
                v36 = asuint((asfloat(v39) + asfloat(v40))); // f5bc
                v41 = asuint(float(v42 & 0xffu)); // f5c0
                v38 = m2 ? 0x3f800000u : 0x0u; // f5c4
                m2 = (0.075f > abs(asfloat(v32))); // f5cc
                v32 = asuint(float(v33 & 0xffu)); // f5d8
                v33 = asuint((0.003921569f * asfloat(v35))); // f5dc
                v34 = asuint((asfloat(v34) * asfloat(v40))); // f5e4
                v30 = asuint((asfloat(v30) * asfloat(v30))); // f5e8
                v35 = m2 ? 0x3f800000u : 0x0u; // f5ec
                v36 = asuint((asfloat(v36) + asfloat(v38))); // f5f4
                v40 = v5 >> (0xdu & 31u); // f5fc
                v42 = asuint(float(v43 & 0xffu)); // f600
                v37 = asuint((asfloat(v37) + asfloat(v41))); // f604
                v5 = asuint(float(v5 & 0xffu)); // f608
                v32 = asuint((0.003921569f * asfloat(v32))); // f60c
                v34 = asuint(mad(asfloat(v30), asfloat(v39), asfloat(v34))); // f614
                v30 = asuint((asfloat(v36) + asfloat(v35))); // f618
                v33 = asuint((asfloat(v33) * asfloat(v33))); // f61c
                v36 = 0x1u & v40; // f620
                v37 = asuint((asfloat(v37) + asfloat(v42))); // f624
                v5 = asuint((0.003921569f * asfloat(v5))); // f628
                v32 = asuint((asfloat(v32) * asfloat(v32))); // f630
                v34 = asuint(mad(asfloat(v33), asfloat(v38), asfloat(v34))); // f634
                v39 = asuint((1.0f / asfloat(v30))); // f638
                vcc = (0x1u == v36); // f63c
                m2 = (0.0f < asfloat(v37)); // f640
                v5 = asuint((asfloat(v5) * asfloat(v5))); // f648
                v34 = asuint(mad(asfloat(v32), asfloat(v35), asfloat(v34))); // f64c
                vcc = (vcc || m2); // f650
                m2 = (0.0f == asfloat(v30)); // f654
                v5 = vcc ? 0x0u : v5; // f65c
                v32 = asuint(mul_leg(asfloat(v34), asfloat(v39))); // f664
                v5 = m2 ? v5 : v32; // f668
                v14 = asuint(saturate((asfloat(v5) + asfloat(v14)))); // f670
                v14 = vcc ? v5 : v14; // f678
            }
            v15 = asuint((asfloat(v14) * asfloat(v15))); // f6b0
            v13 = asuint((asfloat(v14) * asfloat(v13))); // f6b4
        }
        vcc = (0.0001f < asfloat(v15)); // f6b8
        m2 = (0.0001f < asfloat(v13)); // f6c0
        m2 = (vcc || m2); // f6cc
        m34 = true; // f6d0
        g23t = m2;
    }
    if (g23t)
    {
        v5 = v27 >> (0x3u & 31u); // f6e8
        v13 = 0x3u & v27; // f6ec
        v12 = asuint(saturate(mad(asfloat(v12), -2.0f, 1.0f))); // f6f0
        v14 = asuint((asfloat(v24) * asfloat(v18))); // f6f8
        v5 = 0x1u & v5; // f6fc
        vcc = (0x1u == v13); // f700
        m2 = (0.0f == asfloat(v12)); // f704
        v13 = asuint((asfloat(v26) * asfloat(v18))); // f70c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 96u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f714
        s20 = buf(e_1_120).Load(b_1_120 + 296u); // f71c
        { uint4 t = buf(e_1_0).Load4(b_1_0 + 272u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // f724
        m8 = (0x1u == v5); // f730
        v5 = asuint((asfloat(v25) * asfloat(v18))); // f738
        m10 = (vcc || m8); // f73c
        vcc = (m10 && m2); // f740
        v21 = asuint(mad(asfloat(s19), asfloat(v14), asfloat(v21))); // f748
        v19 = asuint(mad(asfloat(s19), asfloat(v5), asfloat(v19))); // f74c
        v20 = asuint(mad(asfloat(s19), asfloat(v13), asfloat(v20))); // f750
        scc = s20 != 0x0u; // f754
        m28 = scc; // f758
        m10 = true; // f75c
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 184u); // f770
            v5 = s15; // f77c
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 116u); // f794
            v5 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(s17))); // f7a0
        }
        v14 = s16; // f7ac
        v13 = s18; // f7b0
        m10 = true; // f7b4
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 152u); // f7c8
            v13 = s15; // f7d4
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 120u); // f7ec
            v13 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(v13))); // f7f8
        }
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 240u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f80c
        m10 = true; // f814
        if (vcc)
        {
            v30 = s18; // f820
        }
        else
        {
            v30 = asuint(mad(asfloat(s17), asfloat(v12), asfloat(s16))); // f830
        }
        m10 = true; // f83c
        if (vcc)
        {
            s15 = buf(e_1_120).Load(b_1_120 + 180u); // f854
            v14 = s15; // f860
        }
        else
        {
            s15 = buf(e_1_120).Load(b_1_120 + 112u); // f87c
            v14 = asuint(mad(asfloat(s15), asfloat(v12), asfloat(v14))); // f888
        }
        m10 = !m2; // f890
        cnd = m10; // f894
        m10 = true; // f894
        if (cnd)
        {
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 256u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // f8a8
            s15 = buf(e_1_120).Load(b_1_120 + 272u); // f8b0
            v32 = asuint((asfloat(s17) - asfloat(s16))); // f8bc
            v33 = asuint((asfloat(v18) - asfloat(s16))); // f8c4
            v34 = asuint((asfloat(s18) - asfloat(v30))); // f8c8
            v35 = asuint((asfloat(s19) - asfloat(v14))); // f8cc
            v36 = asuint((asfloat(s15) - asfloat(v13))); // f8d0
            v32 = asuint((1.0f / asfloat(v32))); // f8d4
            v32 = asuint(saturate(mul_leg(asfloat(v33), asfloat(v32)))); // f8d8
            v33 = asuint((asfloat(v32) * asfloat(v32))); // f8e0
            v32 = asuint(mad(-2.0f, asfloat(v32), 3.0f)); // f8e4
            v32 = asuint((asfloat(v33) * asfloat(v32))); // f8ec
            v13 = asuint(mad(asfloat(v36), asfloat(v32), asfloat(v13))); // f8f0
            v14 = asuint(mad(asfloat(v35), asfloat(v32), asfloat(v14))); // f8f4
            v30 = asuint(mad(asfloat(v32), asfloat(v34), asfloat(v30))); // f8f8
        }
        v32 = 0x3f666666u; // f900
        m8 = !m8; // f908
        m16 = true; // f910
        if (m8)
        {
            s8 = buf(e_1_120).Load(b_1_120 + 276u); // f924
            v32 = s8; // f930
        }
        v27 = v27 >> (0x6u & 31u); // f938
        v27 = 0x1u & v27; // f93c
        m8 = (0x1u == v27); // f940
        m8 = (m8 || vcc); // f948
        m16 = true; // f94c
        if (m8)
        {
            v27 = asuint((asfloat(v29) * asfloat(v25))); // f954
            s8 = 0x3ba3d70au; // f958
            v28 = asuint(mad(0.005f, asfloat(v6), asfloat(s8))); // f960
            v27 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v27))); // f96c
            v27 = asuint(mad(asfloat(v17), asfloat(v26), asfloat(v27))); // f970
            v27 = asuint((asfloat(v27) * asfloat(v27))); // f974
            v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // f978
            v27 = asuint((asfloat(v27) * asfloat(v28))); // f980
            v21 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v21))); // f984
            v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // f988
            v20 = asuint(mad(asfloat(v27), asfloat(v17), asfloat(v20))); // f98c
        }
        else
        {
            v27 = 0xc20u & v28; // f998
            m10 = (0x5u != v31); // f9a0
            m8 = (0x0u == v27); // f9a8
            m0 = (m0 && m8); // f9b0
            m0 = (m0 && m10); // f9b4
            cnd = m0; // f9b8
            m0 = true; // f9b8
            if (cnd)
            {
                v27 = asuint((asfloat(v29) * asfloat(v25))); // f9bc
                s8 = 0x3ba3d70au; // f9c0
                v28 = asuint(mad(0.005f, asfloat(v6), asfloat(s8))); // f9c8
                v27 = asuint(mad(asfloat(v22), asfloat(v24), asfloat(v27))); // f9d4
                v27 = asuint(mad(asfloat(v17), asfloat(v26), asfloat(v27))); // f9d8
                v27 = asuint((asfloat(v27) * asfloat(v27))); // f9dc
                v27 = asuint(saturate(mad((-asfloat(v27)), asfloat(v27), 1.0f))); // f9e0
                v27 = asuint((asfloat(v27) * asfloat(v28))); // f9e8
                v21 = asuint(mad(asfloat(v27), asfloat(v22), asfloat(v21))); // f9ec
                v19 = asuint(mad(asfloat(v27), asfloat(v29), asfloat(v19))); // f9f0
                v20 = asuint(mad(asfloat(v27), asfloat(v17), asfloat(v20))); // f9f4
            }
            else
            {
                s8 = 0x3ba3d70au; // f9c0
            }
        }
        v17 = 0x3ecccccdu; // fa04
        v17 = vcc ? v17 : 0x40200000u; // fa0c
        v17 = asuint(max(asfloat(v18), asfloat(v17))); // fa14
        v17 = asuint((asfloat(v17) * asfloat(v14))); // fa18
        v14 = asuint(sqrt(asfloat(v13))); // fa1c
        s8 = buf(e_1_120).Load(b_1_120 + 252u); // fa24
        cnd = m2; // fa2c
        m2 = true; // fa2c
        if (cnd)
        {
            v12 = 0x3e4ccccdu; // fa34
            v27 = s8; // fa40
            v12 = vcc ? v12 : 0x41000000u; // fa44
            v12 = asuint(min(asfloat(v12), asfloat(v17))); // fa4c
        }
        else
        {
            v13 = asuint(mad(0.65f, asfloat(v12), 1.0f)); // fa58
            s0 = s8 & 0xffffffefu; // fa68
            scc = s0 != 0u; // fa68
            v22 = s0; // fa70
            m0 = (asfloat(v12) > asfloat(v6)); // fa74
            v13 = asuint(mad(asfloat(v17), asfloat(v13), -8.0f)); // fa7c
            v27 = m0 ? v22 : s8; // fa84
            v12 = asuint(mad(asfloat(v13), asfloat(v12), 8.0f)); // fa8c
        }
        v13 = asuint((asfloat(s13) * asfloat(v25))); // fa98
        v25 = 0xfffffffdu + v31; // fa9c
        v17 = asuint((asfloat(s12) * asfloat(v12))); // faa0
        v22 = asuint((asfloat(s13) * asfloat(v12))); // faa4
        m8 = !vcc; // faac
        v13 = asuint(mad(asfloat(s12), asfloat(v24), asfloat(v13))); // fab0
        m0 = (0x1u < v25); // fab4
        v24 = asuint((asfloat(s14) * asfloat(v12))); // fabc
        v13 = asuint(mad(asfloat(s14), asfloat(v26), asfloat(v13))); // fac0
        m0 = (m0 && m8); // fac4
        m2 = (asfloat(0x80000000u) > asfloat(v13)); // fac8
        v13 = 0x3c4ccccdu; // fad4
        v12 = m2 ? 0x3f800000u : 0x0u; // fadc
        m8 = true; // fae4
        if (m0)
        {
            s0 = buf(e_1_120).Load(b_1_120 + 156u); // faf8
            v13 = s0; // fb04
        }
        v25 = 0x3f933333u; // fb24
        v28 = asuint((asfloat(v21) - asfloat(v17))); // fb2c
        v22 = asuint((asfloat(v19) - asfloat(v22))); // fb30
        v34 = m28 ? 0x40000000u : 0x3f800000u; // fb34
        v24 = asuint((asfloat(v20) - asfloat(v24))); // fb3c
        v17 = vcc ? v25 : 0x3fa00000u; // fb40
        v26 = 0x40c00000u; // fb48
        v31 = v27 >> (0x2u & 31u); // fb50
        v35 = v27 >> (0x9u & 31u); // fb54
        v26 = vcc ? v26 : 0x42000000u; // fb58
        v35 = 0x1u & v35; // fb60
        v26 = asuint((1.0f / asfloat(v26))); // fb64
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 496u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fb6c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 512u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fb6c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 528u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fb6c
        { uint4 t = buf(e_1_120).Load4(b_1_120 + 544u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fb6c
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 360u); s36 = t.x; s37 = t.y; } // fb74
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 376u); s28 = t.x; s29 = t.y; } // fb7c
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 392u); s30 = t.x; s31 = t.y; } // fb84
        v25 = asuint((asfloat(s11) * asfloat(v28))); // fb90
        v29 = asuint((asfloat(s9) * asfloat(v28))); // fb94
        v33 = asuint((asfloat(s8) * asfloat(v28))); // fb98
        { uint2 t = buf(e_1_100).Load2(b_1_100 + 408u); s8 = t.x; s9 = t.y; } // fb9c
        v37 = asuint((asfloat(s37) * asfloat(v21))); // fba4
        v25 = asuint(mad(asfloat(s15), asfloat(v22), asfloat(v25))); // fba8
        v29 = asuint(mad(asfloat(s13), asfloat(v22), asfloat(v29))); // fbac
        v33 = asuint(mad(asfloat(s12), asfloat(v22), asfloat(v33))); // fbb0
        { uint2 t = buf(e_1_80).Load2(b_1_80 + 68u); s0 = t.x; s1 = t.y; } // fbb4
        v39 = asuint((asfloat(s10) * asfloat(v28))); // fbbc
        v25 = asuint(mad(asfloat(s19), asfloat(v24), asfloat(v25))); // fbc0
        v29 = asuint(mad(asfloat(s17), asfloat(v24), asfloat(v29))); // fbc4
        v33 = asuint(mad(asfloat(s16), asfloat(v24), asfloat(v33))); // fbc8
        v37 = asuint(mad(asfloat(s29), asfloat(v19), asfloat(v37))); // fbcc
        v21 = asuint((asfloat(s36) * asfloat(v21))); // fbd0
        v25 = asuint((asfloat(s23) + asfloat(v25))); // fbd4
        v29 = asuint(((-asfloat(s21)) - asfloat(v29))); // fbd8
        v33 = asuint((asfloat(s20) + asfloat(v33))); // fbe0
        v39 = asuint(mad(asfloat(s14), asfloat(v22), asfloat(v39))); // fbe4
        v37 = asuint(mad(asfloat(s31), asfloat(v20), asfloat(v37))); // fbe8
        v36 = asuint((1.0f / asfloat(v25))); // fbec
        v38 = asuint(((asfloat(v29) + asfloat(v25)) * 0.5f)); // fbf0
        v25 = asuint(((asfloat(v33) + asfloat(v25)) * 0.5f)); // fbf8
        v21 = asuint(mad(asfloat(s28), asfloat(v19), asfloat(v21))); // fc00
        v39 = asuint(mad(asfloat(s18), asfloat(v24), asfloat(v39))); // fc04
        v22 = asuint((asfloat(s9) + asfloat(v37))); // fc0c
        v21 = asuint(mad(asfloat(s30), asfloat(v20), asfloat(v21))); // fc10
        v20 = asuint((asfloat(s22) + asfloat(v39))); // fc14
        v28 = asuint(mad(asfloat(v38), asfloat(v36), (-asfloat(v4)))); // fc18
        v19 = asuint(mad(asfloat(v25), asfloat(v36), (-asfloat(v23)))); // fc20
        v24 = asuint((1.0f / asfloat(v22))); // fc28
        v22 = 0x1u & v31; // fc2c
        v37 = asuint((asfloat(s8) + asfloat(v21))); // fc30
        v29 = asuint(mul_leg(asfloat(v28), asfloat(v26))); // fc34
        v28 = asuint(mul_leg(asfloat(v19), asfloat(v26))); // fc38
        v33 = asuint(mul_leg(asfloat(v20), asfloat(v36))); // fc3c
        vcc = (0x1u == v22); // fc40
        v21 = 0xffffffffu; // fc44
        v19 = asuint((asfloat(s1) * asfloat(v29))); // fc48
        v31 = asuint((asfloat(s0) * asfloat(v28))); // fc4c
        v22 = asuint(mad(asfloat(v24), (-asfloat(v37)), asfloat(v33))); // fc50
        v20 = vcc ? v30 : v5; // fc58
        m0 = true; // fc5c
        v19 = asuint((asfloat(v19) * asfloat(v19))); // fc60
        v30 = asuint(mul_leg(asfloat(v22), asfloat(v26))); // fc64
        v22 = vcc ? v32 : v14; // fc68
        v32 = asuint((asfloat(v28) * asfloat(v34))); // fc6c
        v19 = asuint(mad(asfloat(v31), asfloat(v31), asfloat(v19))); // fc70
        v31 = asuint(mul_leg(asfloat(v37), asfloat(v24))); // fc74
        v37 = asuint((asfloat(v29) * asfloat(v34))); // fc78
        v34 = asuint((asfloat(v30) * asfloat(v34))); // fc7c
        v24 = asuint(mul_leg(asfloat(v25), asfloat(v36))); // fc80
        v19 = asuint(rsqrt(asfloat(v19))); // fc84
        v25 = asuint(mul_leg(asfloat(v38), asfloat(v36))); // fc88
        v23 = asuint(mad(asfloat(v32), asfloat(v19), asfloat(v23))); // fc8c
        v4 = asuint(mad(asfloat(v37), asfloat(v19), asfloat(v4))); // fc90
        v31 = asuint(mad(asfloat(v34), asfloat(v19), asfloat(v31))); // fc94
        v19 = 0x3f800000u; // fc98
        if (0x1u == v35)
        {
            v19 = asuint((asfloat(v33) - asfloat(v31))); // fca0
            v21 = asuint((asfloat(v31) - asfloat(v19))); // fca4
            v19 = asuint(max(abs(asfloat(v19)), asfloat(v21))); // fca8
            v21 = 0x0u; // fcb0
        }
        v33 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v23))); // fcc0
        v34 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v4))); // fcc8
        v35 = 0x20u & v27; // fcd0
        v32 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v31))); // fcd4
        s0 = buf(e_0_880).Load(b_0_880 + 536u); // fce0
        s1 = 0xc00000u; // fce8
        s2 = 0x14000000u; // fcf0
        s3 = 0x0u; // fcf4
        s0 = s0 << 0x5u; // fcfc
        h24 = s0; // fd00
        s0 = 0x1b6u; // fd08
        m6 = true; // fd0c
        v33 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v33), asfloat(v34)), 0.0f).x); // fd14
        vcc = (0.0f > asfloat(v33)); // fd24
        v33 = 0x7fffffffu & v33; // fd28
        v34 = vcc ? v14 : v22; // fd30
        g24t = (0x0u == v35);
        g24f = !((0x0u == v35));
    }
    if (g24t)
    {
        m36 = true; // fd3c
        if (0xffffffffu == v21)
        {
            v25 = vcc ? v20 : v5; // fd50
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fd58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fd58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fd58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fd58
            m2 = true; // fd60
            v24 = asuint((asfloat(s23) + 1.0f)); // fd68
            v35 = asuint((asfloat(v24) - asfloat(v33))); // fd70
            v36 = asuint((asfloat(v24) - asfloat(v32))); // fd74
            v24 = 0x3f800000u; // fd78
            v25 = asuint((asfloat(v25) * asfloat(v35))); // fd7c
            if (asfloat(v36) < asfloat(v25))
            {
                m0 = (asfloat(v33) < asfloat(v32)); // fd84
                v24 = m0 ? 0x0u : 0xbf800000u; // fd8c
                v24 = asuint(mad(asfloat(v24), asfloat(v34), 1.0f)); // fd94
            }
            else
            {
                m0 = false; // fd84
            }
            m0 = false; // fdb4
        }
        else
        {
            v32 = asuint(mad(asfloat(v19), asfloat(v26), asfloat(v32))); // fda4
            v24 = asuint(mul_leg(asfloat(v19), asfloat(v26))); // fda8
            v25 = asuint((asfloat(v32) - asfloat(v33))); // fdac
            v32 = asuint((1.0f - asfloat(v34))); // fdb0
            m0 = (abs(asfloat(v25)) < asfloat(v24)); // fdb4
            v24 = m0 ? v32 : 0x3f800000u; // fdbc
        }
        v23 = asuint((asfloat(v23) + asfloat(v28))); // fdc8
        v25 = asuint((asfloat(v4) + asfloat(v29))); // fdcc
        v32 = asuint((asfloat(v28) * asfloat(v17))); // fdd0
        v33 = asuint((asfloat(v29) * asfloat(v17))); // fdd4
        s0 = 0x1b6u; // fdd8
        s1 = 0xc00000u; // fddc
        s2 = 0x14000000u; // fde4
        v4 = asuint(mad(asfloat(v32), asfloat(v6), asfloat(v23))); // fde8
        v28 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v25))); // fdf0
        s3 = 0x0u; // fdf8
        v34 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v28)), 0.0f).x); // fdfc
        v28 = asuint((asfloat(v31) + asfloat(v30))); // fe08
        v31 = asuint((asfloat(v30) * asfloat(v17))); // fe0c
        v4 = asuint(mul_leg(asfloat(v26), asfloat(v17))); // fe10
        m2 = true; // fe14
        v29 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v28))); // fe18
        m0 = (0.0f > asfloat(v34)); // fe24
        v30 = 0x7fffffffu & v34; // fe2c
        v26 = m0 ? v14 : v22; // fe34
        if (0xffffffffu == v21)
        {
            v35 = m0 ? v20 : v5; // fe4c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // fe58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // fe58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // fe58
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // fe58
            m8 = true; // fe64
            v34 = asuint((asfloat(s23) + 1.0f)); // fe68
            v36 = asuint((asfloat(v34) - asfloat(v30))); // fe70
            v37 = asuint((asfloat(v34) - asfloat(v29))); // fe74
            v34 = 0x3f800000u; // fe78
            v35 = asuint((asfloat(v35) * asfloat(v36))); // fe7c
            if (asfloat(v37) < asfloat(v35))
            {
                m0 = (asfloat(v30) < asfloat(v29)); // fe84
                v29 = m0 ? 0x0u : 0xbf800000u; // fe8c
                v34 = asuint(mad(asfloat(v29), asfloat(v26), 1.0f)); // fe94
            }
            else
            {
                m0 = false; // fe84
            }
            m0 = false; // feb4
        }
        else
        {
            v29 = asuint(mad(asfloat(v19), asfloat(v4), asfloat(v29))); // fea4
            v34 = asuint((asfloat(v19) * asfloat(v4))); // fea8
            v26 = asuint((1.0f - asfloat(v26))); // feac
            v29 = asuint((asfloat(v29) - asfloat(v30))); // feb0
            m0 = (abs(asfloat(v29)) < asfloat(v34)); // feb4
            v34 = m0 ? v26 : 0x3f800000u; // febc
        }
        v23 = asuint((asfloat(v23) + asfloat(v32))); // fec8
        v26 = asuint((asfloat(v25) + asfloat(v33))); // fecc
        v29 = asuint((asfloat(v32) * asfloat(v17))); // fed0
        v30 = asuint((asfloat(v33) * asfloat(v17))); // fed4
        s0 = 0x1b6u; // fed8
        s1 = 0xc00000u; // fedc
        s2 = 0x14000000u; // fee4
        v25 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v23))); // fee8
        v32 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v26))); // fef0
        s3 = 0x0u; // fef8
        v28 = asuint((asfloat(v28) + asfloat(v31))); // fefc
        v31 = asuint((asfloat(v31) * asfloat(v17))); // ff00
        v35 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v25), asfloat(v32)), 0.0f).x); // ff04
        v25 = asuint((asfloat(v34) * asfloat(v24))); // ff10
        v32 = asuint((asfloat(v4) * asfloat(v17))); // ff14
        v33 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v28))); // ff18
        m2 = true; // ff20
        m0 = (0.0f > asfloat(v35)); // ff28
        v24 = 0x7fffffffu & v35; // ff30
        v4 = m0 ? v14 : v22; // ff38
        if (0xffffffffu == v21)
        {
            v35 = m0 ? v20 : v5; // ff50
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // ff5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // ff5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // ff5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // ff5c
            m8 = true; // ff68
            v34 = asuint((asfloat(s23) + 1.0f)); // ff6c
            v36 = asuint((asfloat(v34) - asfloat(v24))); // ff74
            v34 = asuint((asfloat(v34) - asfloat(v33))); // ff78
            v36 = asuint((asfloat(v35) * asfloat(v36))); // ff7c
            v35 = 0x3f800000u; // ff80
            if (asfloat(v34) < asfloat(v36))
            {
                m0 = (asfloat(v24) < asfloat(v33)); // ff88
                v24 = m0 ? 0x0u : 0xbf800000u; // ff90
                v35 = asuint(mad(asfloat(v24), asfloat(v4), 1.0f)); // ff98
            }
            else
            {
                m0 = false; // ff88
            }
            m0 = false; // ffb8
        }
        else
        {
            v33 = asuint(mad(asfloat(v19), asfloat(v32), asfloat(v33))); // ffa8
            v34 = asuint((asfloat(v19) * asfloat(v32))); // ffac
            v4 = asuint((1.0f - asfloat(v4))); // ffb0
            v24 = asuint((asfloat(v33) - asfloat(v24))); // ffb4
            m0 = (abs(asfloat(v24)) < asfloat(v34)); // ffb8
            v35 = m0 ? v4 : 0x3f800000u; // ffc0
        }
        v33 = asuint((asfloat(v23) + asfloat(v29))); // ffcc
        v34 = asuint((asfloat(v26) + asfloat(v30))); // ffd0
        v29 = asuint((asfloat(v29) * asfloat(v17))); // ffd4
        v30 = asuint((asfloat(v30) * asfloat(v17))); // ffd8
        s0 = 0x1b6u; // ffdc
        s1 = 0xc00000u; // ffe0
        s2 = 0x14000000u; // ffe8
        v4 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v33))); // ffec
        v23 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v34))); // fff4
        s3 = 0x0u; // fffc
        v24 = asuint((asfloat(v31) * asfloat(v17))); // 10000
        v26 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v23)), 0.0f).x); // 10004
        v23 = asuint((asfloat(v28) + asfloat(v31))); // 10010
        v4 = asuint((asfloat(v25) * asfloat(v35))); // 10014
        v25 = asuint((asfloat(v32) * asfloat(v17))); // 10018
        m2 = true; // 1001c
        v28 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 10020
        m0 = (0.0f > asfloat(v26)); // 1002c
        v32 = 0x7fffffffu & v26; // 10034
        v26 = m0 ? v14 : v22; // 1003c
        if (0xffffffffu == v21)
        {
            v35 = m0 ? v20 : v5; // 10054
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10060
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10060
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10060
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10060
            m8 = true; // 1006c
            v31 = asuint((asfloat(s23) + 1.0f)); // 10070
            v36 = asuint((asfloat(v31) - asfloat(v32))); // 10078
            v37 = asuint((asfloat(v31) - asfloat(v28))); // 1007c
            v31 = 0x3f800000u; // 10080
            v35 = asuint((asfloat(v35) * asfloat(v36))); // 10084
            if (asfloat(v37) < asfloat(v35))
            {
                m0 = (asfloat(v32) < asfloat(v28)); // 1008c
                v28 = m0 ? 0x0u : 0xbf800000u; // 10094
                v31 = asuint(mad(asfloat(v28), asfloat(v26), 1.0f)); // 1009c
            }
            else
            {
                m0 = false; // 1008c
            }
            m0 = false; // 100bc
        }
        else
        {
            v28 = asuint(mad(asfloat(v19), asfloat(v25), asfloat(v28))); // 100ac
            v31 = asuint((asfloat(v19) * asfloat(v25))); // 100b0
            v26 = asuint((1.0f - asfloat(v26))); // 100b4
            v28 = asuint((asfloat(v28) - asfloat(v32))); // 100b8
            m0 = (abs(asfloat(v28)) < asfloat(v31)); // 100bc
            v31 = m0 ? v26 : 0x3f800000u; // 100c4
        }
        v26 = asuint((asfloat(v33) + asfloat(v29))); // 100d0
        v28 = asuint((asfloat(v34) + asfloat(v30))); // 100d4
        v29 = asuint((asfloat(v29) * asfloat(v17))); // 100d8
        v30 = asuint((asfloat(v30) * asfloat(v17))); // 100dc
        s0 = 0x1b6u; // 100e0
        s1 = 0xc00000u; // 100e4
        s2 = 0x14000000u; // 100ec
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v26))); // 100f0
        v33 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v28))); // 100f8
        s3 = 0x0u; // 10100
        v27 = 0x10u & v27; // 10104
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 10108
        v24 = asuint((asfloat(v24) * asfloat(v17))); // 1010c
        v32 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v32), asfloat(v33)), 0.0f).x); // 10110
        v4 = asuint((asfloat(v4) * asfloat(v31))); // 1011c
        m0 = (0x0u == v27); // 10120
        v25 = asuint((asfloat(v25) * asfloat(v17))); // 10128
        v33 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 1012c
        m36 = true; // 10134
        m2 = (0.0f > asfloat(v32)); // 1013c
        v32 = 0x7fffffffu & v32; // 10144
        m8 = (m0 || m2); // 1014c
        v27 = m8 ? 0x3f800000u : 0x0u; // 10150
        v27 = asuint((asfloat(v27) * asfloat(v22))); // 10158
        v27 = m2 ? v14 : v27; // 1015c
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 10174
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10180
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10180
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10180
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10180
            m8 = true; // 1018c
            v31 = asuint((asfloat(s23) + 1.0f)); // 10190
            v35 = asuint((asfloat(v31) - asfloat(v32))); // 10198
            v36 = asuint((asfloat(v31) - asfloat(v33))); // 1019c
            v31 = 0x3f800000u; // 101a0
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 101a4
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v32) < asfloat(v33)); // 101ac
                v31 = m2 ? 0x0u : 0xbf800000u; // 101b4
                v31 = asuint(mad(asfloat(v27), asfloat(v31), 1.0f)); // 101bc
            }
            else
            {
                m2 = false; // 101ac
            }
            m2 = false; // 101dc
        }
        else
        {
            v33 = asuint(mad(asfloat(v19), asfloat(v25), asfloat(v33))); // 101cc
            v31 = asuint((asfloat(v19) * asfloat(v25))); // 101d0
            v27 = asuint((1.0f - asfloat(v27))); // 101d4
            v32 = asuint((asfloat(v33) - asfloat(v32))); // 101d8
            m2 = (abs(asfloat(v32)) < asfloat(v31)); // 101dc
            v31 = m2 ? v27 : 0x3f800000u; // 101e4
        }
        v27 = asuint((asfloat(v28) + asfloat(v30))); // 101f0
        v26 = asuint((asfloat(v26) + asfloat(v29))); // 101f4
        v28 = asuint((asfloat(v29) * asfloat(v17))); // 101f8
        v29 = asuint((asfloat(v30) * asfloat(v17))); // 101fc
        s8 = 0x1b6u; // 10200
        s9 = 0xc00000u; // 10204
        s10 = 0x14000000u; // 1020c
        v30 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 10210
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 10218
        s11 = 0x0u; // 10220
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 10224
        v24 = asuint((asfloat(v24) * asfloat(v17))); // 10228
        v4 = asuint((asfloat(v4) * asfloat(v31))); // 1022c
        v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v32)), 0.0f).x); // 10230
        v25 = asuint((asfloat(v25) * asfloat(v17))); // 1023c
        m36 = true; // 10240
        v33 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 10244
        m2 = (0.0f > asfloat(v30)); // 10250
        m8 = (m0 || m2); // 10258
        v32 = m8 ? 0x3f800000u : 0x0u; // 1025c
        v34 = asuint((asfloat(v32) * asfloat(v22))); // 10264
        v32 = 0x7fffffffu & v30; // 10268
        v31 = m2 ? v14 : v34; // 10270
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 10288
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10294
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10294
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10294
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10294
            m8 = true; // 102a0
            v30 = asuint((asfloat(s23) + 1.0f)); // 102a4
            v35 = asuint((asfloat(v30) - asfloat(v32))); // 102ac
            v36 = asuint((asfloat(v30) - asfloat(v33))); // 102b0
            v30 = 0x3f800000u; // 102b4
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 102b8
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v32) < asfloat(v33)); // 102c0
                v30 = m2 ? 0x0u : 0xbf800000u; // 102c8
                v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 102d0
            }
            else
            {
                m2 = false; // 102c0
            }
            m2 = false; // 102f0
        }
        else
        {
            v33 = asuint(mad(asfloat(v19), asfloat(v25), asfloat(v33))); // 102e0
            v30 = asuint((asfloat(v19) * asfloat(v25))); // 102e4
            v31 = asuint((1.0f - asfloat(v31))); // 102e8
            v32 = asuint((asfloat(v33) - asfloat(v32))); // 102ec
            m2 = (abs(asfloat(v32)) < asfloat(v30)); // 102f0
            v30 = m2 ? v31 : 0x3f800000u; // 102f8
        }
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 10304
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 10308
        v28 = asuint((asfloat(v28) * asfloat(v17))); // 1030c
        v29 = asuint((asfloat(v29) * asfloat(v17))); // 10310
        s8 = 0x1b6u; // 10314
        s9 = 0xc00000u; // 10318
        s10 = 0x14000000u; // 10320
        v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 10324
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 1032c
        s11 = 0x0u; // 10334
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 10338
        v24 = asuint((asfloat(v24) * asfloat(v17))); // 1033c
        v4 = asuint((asfloat(v4) * asfloat(v30))); // 10340
        v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 10344
        v25 = asuint((asfloat(v25) * asfloat(v17))); // 10350
        m36 = true; // 10354
        v33 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 10358
        m2 = (0.0f > asfloat(v31)); // 10364
        m8 = (m0 || m2); // 1036c
        v32 = m8 ? 0x3f800000u : 0x0u; // 10370
        v34 = asuint((asfloat(v32) * asfloat(v22))); // 10378
        v32 = 0x7fffffffu & v31; // 1037c
        v31 = m2 ? v14 : v34; // 10384
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 1039c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 103a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 103a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 103a8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 103a8
            m8 = true; // 103b4
            v30 = asuint((asfloat(s23) + 1.0f)); // 103b8
            v35 = asuint((asfloat(v30) - asfloat(v32))); // 103c0
            v36 = asuint((asfloat(v30) - asfloat(v33))); // 103c4
            v30 = 0x3f800000u; // 103c8
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 103cc
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v32) < asfloat(v33)); // 103d4
                v30 = m2 ? 0x0u : 0xbf800000u; // 103dc
                v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 103e4
            }
            else
            {
                m2 = false; // 103d4
            }
            m2 = false; // 10404
        }
        else
        {
            v33 = asuint(mad(asfloat(v19), asfloat(v25), asfloat(v33))); // 103f4
            v30 = asuint((asfloat(v19) * asfloat(v25))); // 103f8
            v31 = asuint((1.0f - asfloat(v31))); // 103fc
            v32 = asuint((asfloat(v33) - asfloat(v32))); // 10400
            m2 = (abs(asfloat(v32)) < asfloat(v30)); // 10404
            v30 = m2 ? v31 : 0x3f800000u; // 1040c
        }
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 10418
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 1041c
        v28 = asuint((asfloat(v28) * asfloat(v17))); // 10420
        v29 = asuint((asfloat(v29) * asfloat(v17))); // 10424
        s8 = 0x1b6u; // 10428
        s9 = 0xc00000u; // 1042c
        s10 = 0x14000000u; // 10434
        v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 10438
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 10440
        s11 = 0x0u; // 10448
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 1044c
        v24 = asuint((asfloat(v24) * asfloat(v17))); // 10450
        v4 = asuint((asfloat(v4) * asfloat(v30))); // 10454
        v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 10458
        v25 = asuint((asfloat(v25) * asfloat(v17))); // 10464
        m36 = true; // 10468
        m2 = (0.0f > asfloat(v31)); // 10470
        v33 = 0x7fffffffu & v31; // 10478
        m8 = (m0 || m2); // 10480
        v32 = m8 ? 0x3f800000u : 0x0u; // 10484
        v34 = asuint((asfloat(v32) * asfloat(v22))); // 1048c
        v32 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 10490
        v31 = m2 ? v14 : v34; // 10498
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 104b0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 104bc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 104bc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 104bc
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 104bc
            m8 = true; // 104c8
            v30 = asuint((asfloat(s23) + 1.0f)); // 104cc
            v35 = asuint((asfloat(v30) - asfloat(v33))); // 104d4
            v36 = asuint((asfloat(v30) - asfloat(v32))); // 104d8
            v30 = 0x3f800000u; // 104dc
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 104e0
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v33) < asfloat(v32)); // 104e8
                v30 = m2 ? 0x0u : 0xbf800000u; // 104f0
                v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 104f8
            }
            else
            {
                m2 = false; // 104e8
            }
            m2 = false; // 10518
        }
        else
        {
            v32 = asuint(mad(asfloat(v19), asfloat(v25), asfloat(v32))); // 10508
            v30 = asuint((asfloat(v19) * asfloat(v25))); // 1050c
            v31 = asuint((1.0f - asfloat(v31))); // 10510
            v32 = asuint((asfloat(v32) - asfloat(v33))); // 10514
            m2 = (abs(asfloat(v32)) < asfloat(v30)); // 10518
            v30 = m2 ? v31 : 0x3f800000u; // 10520
        }
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 1052c
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 10530
        v28 = asuint((asfloat(v28) * asfloat(v17))); // 10534
        v29 = asuint((asfloat(v29) * asfloat(v17))); // 10538
        s8 = 0x1b6u; // 1053c
        s9 = 0xc00000u; // 10540
        s10 = 0x14000000u; // 10548
        v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v26))); // 1054c
        v32 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 10554
        s11 = 0x0u; // 1055c
        v23 = asuint((asfloat(v23) + asfloat(v24))); // 10560
        v24 = asuint((asfloat(v24) * asfloat(v17))); // 10564
        v4 = asuint((asfloat(v4) * asfloat(v30))); // 10568
        v32 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 1056c
        v25 = asuint((asfloat(v25) * asfloat(v17))); // 10578
        m36 = true; // 1057c
        m2 = (0.0f > asfloat(v32)); // 10584
        v33 = 0x7fffffffu & v32; // 1058c
        m8 = (m0 || m2); // 10594
        v31 = m8 ? 0x3f800000u : 0x0u; // 10598
        v34 = asuint((asfloat(v31) * asfloat(v22))); // 105a0
        v31 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v23))); // 105a4
        v30 = m2 ? v14 : v34; // 105ac
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 105c4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 105d0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 105d0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 105d0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 105d0
            m8 = true; // 105dc
            v32 = asuint((asfloat(s23) + 1.0f)); // 105e0
            v35 = asuint((asfloat(v32) - asfloat(v33))); // 105e8
            v36 = asuint((asfloat(v32) - asfloat(v31))); // 105ec
            v32 = 0x3f800000u; // 105f0
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 105f4
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v33) < asfloat(v31)); // 105fc
                v31 = m2 ? 0x0u : 0xbf800000u; // 10604
                v32 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 1060c
            }
            else
            {
                m2 = false; // 105fc
            }
            m2 = false; // 1062c
        }
        else
        {
            v31 = asuint(mad(asfloat(v19), asfloat(v25), asfloat(v31))); // 1061c
            v32 = asuint((asfloat(v19) * asfloat(v25))); // 10620
            v30 = asuint((1.0f - asfloat(v30))); // 10624
            v31 = asuint((asfloat(v31) - asfloat(v33))); // 10628
            m2 = (abs(asfloat(v31)) < asfloat(v32)); // 1062c
            v32 = m2 ? v30 : 0x3f800000u; // 10634
        }
        v27 = asuint((asfloat(v27) + asfloat(v29))); // 10640
        v29 = asuint((asfloat(v29) * asfloat(v17))); // 10644
        v26 = asuint((asfloat(v26) + asfloat(v28))); // 10648
        v30 = asuint((asfloat(v28) * asfloat(v17))); // 1064c
        s8 = 0x1b6u; // 10650
        s9 = 0xc00000u; // 10654
        v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v27))); // 1065c
        s10 = 0x14000000u; // 10664
        v28 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v26))); // 10668
        s11 = 0x0u; // 10670
        v4 = asuint((asfloat(v4) * asfloat(v32))); // 10674
        v32 = asuint((asfloat(v25) * asfloat(v17))); // 10678
        m36 = true; // 1067c
        v33 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v28), asfloat(v31)), 0.0f).x); // 10680
        v28 = asuint((asfloat(v23) + asfloat(v24))); // 1068c
        v31 = asuint((asfloat(v24) * asfloat(v17))); // 10690
        v25 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v28))); // 10694
        m2 = (0.0f > asfloat(v33)); // 106a0
        v24 = 0x7fffffffu & v33; // 106a8
        m8 = (m0 || m2); // 106b0
        v34 = m8 ? 0x3f800000u : 0x0u; // 106b4
        v23 = asuint((asfloat(v34) * asfloat(v22))); // 106bc
        v23 = m2 ? v14 : v23; // 106c0
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 106d8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 106e4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 106e4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 106e4
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 106e4
            m8 = true; // 106f0
            v33 = asuint((asfloat(s23) + 1.0f)); // 106f4
            v35 = asuint((asfloat(v33) - asfloat(v24))); // 106fc
            v36 = asuint((asfloat(v33) - asfloat(v25))); // 10700
            v33 = 0x3f800000u; // 10704
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 10708
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v24) < asfloat(v25)); // 10710
                v24 = m2 ? 0x0u : 0xbf800000u; // 10718
                v33 = asuint(mad(asfloat(v23), asfloat(v24), 1.0f)); // 10720
            }
            else
            {
                m2 = false; // 10710
            }
            m2 = false; // 10740
        }
        else
        {
            v25 = asuint(mad(asfloat(v19), asfloat(v32), asfloat(v25))); // 10730
            v33 = asuint((asfloat(v19) * asfloat(v32))); // 10734
            v23 = asuint((1.0f - asfloat(v23))); // 10738
            v24 = asuint((asfloat(v25) - asfloat(v24))); // 1073c
            m2 = (abs(asfloat(v24)) < asfloat(v33)); // 10740
            v33 = m2 ? v23 : 0x3f800000u; // 10748
        }
        v24 = asuint((asfloat(v26) + asfloat(v30))); // 10754
        v23 = asuint((asfloat(v27) + asfloat(v29))); // 10758
        v25 = asuint((asfloat(v29) * asfloat(v17))); // 1075c
        v26 = asuint((asfloat(v30) * asfloat(v17))); // 10760
        s8 = 0x1b6u; // 10764
        s9 = 0xc00000u; // 10768
        s10 = 0x14000000u; // 10770
        v29 = asuint(mad(asfloat(v25), asfloat(v6), asfloat(v23))); // 10774
        v27 = asuint(mad(asfloat(v26), asfloat(v6), asfloat(v24))); // 1077c
        s11 = 0x0u; // 10784
        v28 = asuint((asfloat(v28) + asfloat(v31))); // 10788
        m36 = true; // 1078c
        v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v29)), 0.0f).x); // 10790
        v29 = asuint((asfloat(v31) * asfloat(v17))); // 1079c
        v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v28))); // 107a0
        m2 = (0.0f > asfloat(v30)); // 107ac
        m8 = (m0 || m2); // 107b4
        v27 = m8 ? 0x3f800000u : 0x0u; // 107b8
        v34 = asuint((asfloat(v27) * asfloat(v22))); // 107c0
        v27 = asuint((asfloat(v4) * asfloat(v33))); // 107c4
        v4 = asuint((asfloat(v32) * asfloat(v17))); // 107c8
        v32 = 0x7fffffffu & v30; // 107cc
        v30 = m2 ? v14 : v34; // 107d4
        if (0xffffffffu == v21)
        {
            v34 = m2 ? v20 : v5; // 107ec
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 107f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 107f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 107f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 107f8
            m8 = true; // 10804
            v33 = asuint((asfloat(s23) + 1.0f)); // 10808
            v35 = asuint((asfloat(v33) - asfloat(v32))); // 10810
            v36 = asuint((asfloat(v33) - asfloat(v31))); // 10814
            v33 = 0x3f800000u; // 10818
            v34 = asuint((asfloat(v34) * asfloat(v35))); // 1081c
            if (asfloat(v36) < asfloat(v34))
            {
                m2 = (asfloat(v32) < asfloat(v31)); // 10824
                v31 = m2 ? 0x0u : 0xbf800000u; // 1082c
                v33 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 10834
            }
            else
            {
                m2 = false; // 10824
            }
            m2 = false; // 10854
        }
        else
        {
            v31 = asuint(mad(asfloat(v19), asfloat(v4), asfloat(v31))); // 10844
            v33 = asuint((asfloat(v19) * asfloat(v4))); // 10848
            v30 = asuint((1.0f - asfloat(v30))); // 1084c
            v31 = asuint((asfloat(v31) - asfloat(v32))); // 10850
            m2 = (abs(asfloat(v31)) < asfloat(v33)); // 10854
            v33 = m2 ? v30 : 0x3f800000u; // 1085c
        }
        v6 = asuint((asfloat(v17) * asfloat(v6))); // 10868
        s8 = 0x1b6u; // 1086c
        s9 = 0xc00000u; // 10870
        s10 = 0x14000000u; // 10878
        s11 = 0x0u; // 1087c
        v26 = asuint(mad(asfloat(v6), asfloat(v26), asfloat(v26))); // 10880
        v25 = asuint(mad(asfloat(v6), asfloat(v25), asfloat(v25))); // 10884
        v29 = asuint(mad(asfloat(v6), asfloat(v29), asfloat(v29))); // 10888
        v27 = asuint((asfloat(v27) * asfloat(v33))); // 1088c
        m36 = true; // 10890
        v24 = asuint((asfloat(v26) + asfloat(v24))); // 10894
        v23 = asuint((asfloat(v25) + asfloat(v23))); // 10898
        v6 = asuint((asfloat(v29) + asfloat(v28))); // 1089c
        v23 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v23)), 0.0f).x); // 108a0
        m2 = (0.0f > asfloat(v23)); // 108b0
        v23 = 0x7fffffffu & v23; // 108b8
        m0 = (m0 || m2); // 108c0
        v24 = m0 ? 0x3f800000u : 0x0u; // 108c4
        v22 = asuint((asfloat(v24) * asfloat(v22))); // 108cc
        v14 = m2 ? v14 : v22; // 108d0
        if (0xffffffffu == v21)
        {
            v5 = m2 ? v20 : v5; // 108e8
            m2 = true; // 108f0
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 108f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 108f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 108f8
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 108f8
            v4 = asuint((asfloat(s23) + 1.0f)); // 10904
            v20 = asuint((asfloat(v4) - asfloat(v23))); // 1090c
            v22 = asuint((asfloat(v4) - asfloat(v6))); // 10910
            v4 = 0x3f800000u; // 10914
            v5 = asuint((asfloat(v5) * asfloat(v20))); // 10918
            if (asfloat(v22) < asfloat(v5))
            {
                m0 = (asfloat(v23) < asfloat(v6)); // 10920
                v4 = m0 ? 0x0u : 0xbf800000u; // 10928
                v4 = asuint(mad(asfloat(v14), asfloat(v4), 1.0f)); // 10930
            }
            else
            {
                m0 = false; // 10920
            }
            m0 = false; // 10954
        }
        else
        {
            v4 = asuint((asfloat(v4) * asfloat(v17))); // 10940
            v6 = asuint(mad(asfloat(v19), asfloat(v4), asfloat(v6))); // 10944
            v4 = asuint((asfloat(v19) * asfloat(v4))); // 10948
            v5 = asuint((asfloat(v6) - asfloat(v23))); // 1094c
            v6 = asuint((1.0f - asfloat(v14))); // 10950
            m0 = (abs(asfloat(v5)) < asfloat(v4)); // 10954
            v4 = m0 ? v6 : 0x3f800000u; // 1095c
        }
        v4 = asuint((asfloat(v27) * asfloat(v4))); // 10968
    }
    if (g24f)
    {
        m36 = true; // 10974
        if (0xffffffffu == v21)
        {
            v35 = vcc ? v20 : v5; // 10988
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10990
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10990
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10990
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10990
            m0 = true; // 10998
            v27 = asuint((asfloat(s23) + 1.0f)); // 109a0
            v36 = asuint((asfloat(v27) - asfloat(v33))); // 109a8
            v37 = asuint((asfloat(v27) - asfloat(v32))); // 109ac
            v27 = 0x3f800000u; // 109b0
            v35 = asuint((asfloat(v35) * asfloat(v36))); // 109b4
            if (asfloat(v37) < asfloat(v35))
            {
                vcc = (asfloat(v33) < asfloat(v32)); // 109bc
                v27 = vcc ? 0x0u : 0xbf800000u; // 109c0
                v27 = asuint(mad(asfloat(v27), asfloat(v34), 1.0f)); // 109c8
            }
            else
            {
                vcc = false; // 109bc
            }
            vcc = false; // 109e8
        }
        else
        {
            v32 = asuint(mad(asfloat(v19), asfloat(v26), asfloat(v32))); // 109d8
            v27 = asuint((asfloat(v19) * asfloat(v26))); // 109dc
            v32 = asuint((asfloat(v32) - asfloat(v33))); // 109e0
            v33 = asuint((1.0f - asfloat(v34))); // 109e4
            vcc = (abs(asfloat(v32)) < asfloat(v27)); // 109e8
            v27 = vcc ? v33 : 0x3f800000u; // 109f0
        }
        v32 = asuint((asfloat(v4) + asfloat(v29))); // 109f8
        v23 = asuint((asfloat(v23) + asfloat(v28))); // 109fc
        v33 = asuint((asfloat(v28) * asfloat(v17))); // 10a00
        v29 = asuint((asfloat(v29) * asfloat(v17))); // 10a04
        s0 = 0x1b6u; // 10a08
        s1 = 0xc00000u; // 10a0c
        s2 = 0x14000000u; // 10a14
        v4 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v23))); // 10a18
        v28 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v32))); // 10a20
        s3 = 0x0u; // 10a28
        m36 = true; // 10a2c
        v34 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v28)), 0.0f).x); // 10a30
        v28 = asuint((asfloat(v31) + asfloat(v30))); // 10a3c
        v31 = asuint((asfloat(v30) * asfloat(v17))); // 10a40
        v4 = asuint((asfloat(v26) * asfloat(v17))); // 10a44
        v26 = asuint(mad(asfloat(v31), asfloat(v6), asfloat(v28))); // 10a48
        vcc = (0.0f > asfloat(v34)); // 10a54
        v35 = 0x7fffffffu & v34; // 10a58
        v30 = vcc ? v14 : v22; // 10a60
        if (0xffffffffu == v21)
        {
            v36 = vcc ? v20 : v5; // 10a74
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10a7c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10a7c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10a7c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10a7c
            m0 = true; // 10a84
            v34 = asuint((asfloat(s23) + 1.0f)); // 10a8c
            v37 = asuint((asfloat(v34) - asfloat(v35))); // 10a94
            v38 = asuint((asfloat(v34) - asfloat(v26))); // 10a98
            v34 = 0x3f800000u; // 10a9c
            v36 = asuint((asfloat(v36) * asfloat(v37))); // 10aa0
            if (asfloat(v38) < asfloat(v36))
            {
                vcc = (asfloat(v35) < asfloat(v26)); // 10aa8
                v26 = vcc ? 0x0u : 0xbf800000u; // 10aac
                v34 = asuint(mad(asfloat(v26), asfloat(v30), 1.0f)); // 10ab4
            }
            else
            {
                vcc = false; // 10aa8
            }
            vcc = false; // 10ad4
        }
        else
        {
            v26 = asuint(mad(asfloat(v19), asfloat(v4), asfloat(v26))); // 10ac4
            v34 = asuint((asfloat(v19) * asfloat(v4))); // 10ac8
            v30 = asuint((1.0f - asfloat(v30))); // 10acc
            v26 = asuint((asfloat(v26) - asfloat(v35))); // 10ad0
            vcc = (abs(asfloat(v26)) < asfloat(v34)); // 10ad4
            v34 = vcc ? v30 : 0x3f800000u; // 10adc
        }
        v26 = asuint((asfloat(v32) + asfloat(v29))); // 10ae4
        v23 = asuint((asfloat(v23) + asfloat(v33))); // 10ae8
        v30 = asuint((asfloat(v33) * asfloat(v17))); // 10aec
        v32 = asuint((asfloat(v29) * asfloat(v17))); // 10af0
        s0 = 0x1b6u; // 10af4
        s1 = 0xc00000u; // 10af8
        s2 = 0x14000000u; // 10b00
        v29 = asuint(mad(asfloat(v30), asfloat(v6), asfloat(v23))); // 10b04
        v33 = asuint(mad(asfloat(v32), asfloat(v6), asfloat(v26))); // 10b0c
        s3 = 0x0u; // 10b14
        v28 = asuint((asfloat(v28) + asfloat(v31))); // 10b18
        m36 = true; // 10b1c
        v35 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v29), asfloat(v33)), 0.0f).x); // 10b20
        v33 = asuint((asfloat(v31) * asfloat(v17))); // 10b2c
        v29 = asuint((asfloat(v34) * asfloat(v27))); // 10b30
        v34 = asuint((asfloat(v4) * asfloat(v17))); // 10b34
        v31 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v28))); // 10b38
        vcc = (0.0f > asfloat(v35)); // 10b44
        v27 = 0x7fffffffu & v35; // 10b48
        v4 = vcc ? v14 : v22; // 10b50
        if (0xffffffffu == v21)
        {
            v36 = vcc ? v20 : v5; // 10b64
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10b6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10b6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10b6c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10b6c
            m0 = true; // 10b74
            v35 = asuint((asfloat(s23) + 1.0f)); // 10b7c
            v37 = asuint((asfloat(v35) - asfloat(v27))); // 10b84
            v38 = asuint((asfloat(v35) - asfloat(v31))); // 10b88
            v35 = 0x3f800000u; // 10b8c
            v36 = asuint((asfloat(v36) * asfloat(v37))); // 10b90
            if (asfloat(v38) < asfloat(v36))
            {
                vcc = (asfloat(v27) < asfloat(v31)); // 10b98
                v27 = vcc ? 0x0u : 0xbf800000u; // 10b9c
                v35 = asuint(mad(asfloat(v27), asfloat(v4), 1.0f)); // 10ba4
            }
            else
            {
                vcc = false; // 10b98
            }
            vcc = false; // 10bc4
        }
        else
        {
            v31 = asuint(mad(asfloat(v19), asfloat(v34), asfloat(v31))); // 10bb4
            v35 = asuint((asfloat(v19) * asfloat(v34))); // 10bb8
            v4 = asuint((1.0f - asfloat(v4))); // 10bbc
            v27 = asuint((asfloat(v31) - asfloat(v27))); // 10bc0
            vcc = (abs(asfloat(v27)) < asfloat(v35)); // 10bc4
            v35 = vcc ? v4 : 0x3f800000u; // 10bcc
        }
        v4 = asuint((asfloat(v23) + asfloat(v30))); // 10bd4
        v31 = asuint((asfloat(v26) + asfloat(v32))); // 10bd8
        v23 = asuint((asfloat(v30) * asfloat(v17))); // 10bdc
        v26 = asuint((asfloat(v32) * asfloat(v17))); // 10be0
        s0 = 0x1b6u; // 10be4
        s1 = 0xc00000u; // 10be8
        s2 = 0x14000000u; // 10bf0
        v27 = asuint(mad(asfloat(v23), asfloat(v6), asfloat(v4))); // 10bf4
        v30 = asuint(mad(asfloat(v26), asfloat(v6), asfloat(v31))); // 10bfc
        s3 = 0x0u; // 10c04
        v32 = asuint((asfloat(v29) * asfloat(v35))); // 10c08
        v29 = asuint((asfloat(v34) * asfloat(v17))); // 10c0c
        m36 = true; // 10c10
        v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v27), asfloat(v30)), 0.0f).x); // 10c14
        v27 = asuint((asfloat(v28) + asfloat(v33))); // 10c20
        v28 = asuint((asfloat(v33) * asfloat(v17))); // 10c24
        v33 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v27))); // 10c28
        vcc = (0.0f > asfloat(v30)); // 10c34
        v34 = 0x7fffffffu & v30; // 10c38
        v30 = vcc ? v14 : v22; // 10c40
        if (0xffffffffu == v21)
        {
            v36 = vcc ? v20 : v5; // 10c54
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10c5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10c5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10c5c
            { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10c5c
            m0 = true; // 10c64
            v35 = asuint((asfloat(s23) + 1.0f)); // 10c6c
            v37 = asuint((asfloat(v35) - asfloat(v34))); // 10c74
            v38 = asuint((asfloat(v35) - asfloat(v33))); // 10c78
            v35 = 0x3f800000u; // 10c7c
            v36 = asuint((asfloat(v36) * asfloat(v37))); // 10c80
            if (asfloat(v38) < asfloat(v36))
            {
                vcc = (asfloat(v34) < asfloat(v33)); // 10c88
                v33 = vcc ? 0x0u : 0xbf800000u; // 10c8c
                v35 = asuint(mad(asfloat(v33), asfloat(v30), 1.0f)); // 10c94
            }
            else
            {
                vcc = false; // 10c88
            }
            vcc = false; // 10cb4
        }
        else
        {
            v33 = asuint(mad(asfloat(v19), asfloat(v29), asfloat(v33))); // 10ca4
            v35 = asuint((asfloat(v19) * asfloat(v29))); // 10ca8
            v30 = asuint((1.0f - asfloat(v30))); // 10cac
            v33 = asuint((asfloat(v33) - asfloat(v34))); // 10cb0
            vcc = (abs(asfloat(v33)) < asfloat(v35)); // 10cb4
            v35 = vcc ? v30 : 0x3f800000u; // 10cbc
        }
        v30 = asuint((asfloat(v4) + asfloat(v23))); // 10ccc
        v31 = asuint((asfloat(v31) + asfloat(v26))); // 10cd0
        s0 = 0x1b6u; // 10cd4
        s1 = 0xc00000u; // 10cd8
        s2 = 0x14000000u; // 10ce0
        v4 = asuint((asfloat(v24) - asfloat(v30))); // 10ce4
        v24 = asuint((asfloat(v25) - asfloat(v31))); // 10ce8
        s3 = 0x0u; // 10cec
        v4 = asuint(mad(asfloat(v4), asfloat(v6), asfloat(v30))); // 10cf0
        v24 = asuint(mad(asfloat(v24), asfloat(v6), asfloat(v31))); // 10cf8
        v4 = asuint(tex(e_0_540).SampleLevel(samp_4, float2(asfloat(v4), asfloat(v24)), 0.0f).x); // 10d04
        vcc = (0.0f > asfloat(v4)); // 10d14
        v4 = asuint((asfloat(v32) * asfloat(v35))); // 10d18
    }
    // 10d1c: whether some lane of the console wave has the bit
    if (g24f && vcc) wave_words[13u + own * WORDS] = 1u;
    GroupMemoryBarrierWithGroupSync();
    if (g24f) scc = wave_words[13u + own * WORDS] != 0u;
    if (g24f)
    {
        if (scc)
        {
            v33 = asuint((asfloat(v17) * asfloat(v23))); // 10d24
            v32 = asuint((asfloat(v17) * asfloat(v26))); // 10d28
            v26 = asuint((asfloat(v27) + asfloat(v28))); // 10d2c
            v27 = asuint((asfloat(v17) * asfloat(v28))); // 10d30
            m36 = true; // 10d34
            v23 = asuint(mad(asfloat(v33), asfloat(v6), asfloat(v30))); // 10d38
            v24 = asuint(mad(asfloat(v32), asfloat(v6), asfloat(v31))); // 10d40
            v28 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 10d48
            v24 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v24)), 0.0f).x); // 10d50
            vcc = (0.0f > asfloat(v24)); // 10d60
            v25 = 0x7fffffffu & v24; // 10d64
            v23 = vcc ? 0x3f800000u : 0x0u; // 10d6c
            v34 = asuint((asfloat(v23) * asfloat(v22))); // 10d74
            v23 = asuint((asfloat(v17) * asfloat(v29))); // 10d78
            v24 = vcc ? v14 : v34; // 10d7c
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 10d90
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10d98
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10d98
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10d98
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10d98
                m0 = true; // 10da0
                v29 = asuint((asfloat(s23) + 1.0f)); // 10da8
                v35 = asuint((asfloat(v29) - asfloat(v25))); // 10db0
                v29 = asuint((asfloat(v29) - asfloat(v28))); // 10db4
                v35 = asuint((asfloat(v34) * asfloat(v35))); // 10db8
                v34 = 0x3f800000u; // 10dbc
                if (asfloat(v29) < asfloat(v35))
                {
                    vcc = (asfloat(v25) < asfloat(v28)); // 10dc4
                    v25 = vcc ? 0x0u : 0xbf800000u; // 10dc8
                    v34 = asuint(mad(asfloat(v24), asfloat(v25), 1.0f)); // 10dd0
                }
                else
                {
                    vcc = false; // 10dc4
                }
                vcc = false; // 10df0
            }
            else
            {
                v28 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v28))); // 10de0
                v29 = asuint((asfloat(v23) * asfloat(v19))); // 10de4
                v24 = asuint((1.0f - asfloat(v24))); // 10de8
                v25 = asuint((asfloat(v28) - asfloat(v25))); // 10dec
                vcc = (abs(asfloat(v25)) < asfloat(v29)); // 10df0
                v34 = vcc ? v24 : 0x3f800000u; // 10df8
            }
            v24 = asuint((asfloat(v30) + asfloat(v33))); // 10e00
            v29 = asuint((asfloat(v17) * asfloat(v33))); // 10e04
            v25 = asuint((asfloat(v31) + asfloat(v32))); // 10e08
            v28 = asuint((asfloat(v17) * asfloat(v32))); // 10e0c
            s0 = 0x1b6u; // 10e10
            s1 = 0xc00000u; // 10e14
            v30 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 10e1c
            s2 = 0x14000000u; // 10e24
            v31 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 10e28
            s3 = 0x0u; // 10e30
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 10e34
            v27 = asuint((asfloat(v17) * asfloat(v27))); // 10e38
            v4 = asuint((asfloat(v34) * asfloat(v4))); // 10e3c
            v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v31)), 0.0f).x); // 10e40
            v23 = asuint((asfloat(v17) * asfloat(v23))); // 10e4c
            m36 = true; // 10e50
            v33 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 10e54
            vcc = (0.0f > asfloat(v30)); // 10e60
            v32 = 0x7fffffffu & v30; // 10e64
            v31 = vcc ? 0x3f800000u : 0x0u; // 10e6c
            v31 = asuint((asfloat(v31) * asfloat(v22))); // 10e74
            v31 = vcc ? v14 : v31; // 10e78
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 10e8c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10e94
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10e94
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10e94
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10e94
                m0 = true; // 10e9c
                v30 = asuint((asfloat(s23) + 1.0f)); // 10ea4
                v35 = asuint((asfloat(v30) - asfloat(v32))); // 10eac
                v36 = asuint((asfloat(v30) - asfloat(v33))); // 10eb0
                v30 = 0x3f800000u; // 10eb4
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 10eb8
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v32) < asfloat(v33)); // 10ec0
                    v30 = vcc ? 0x0u : 0xbf800000u; // 10ec4
                    v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 10ecc
                }
                else
                {
                    vcc = false; // 10ec0
                }
                vcc = false; // 10eec
            }
            else
            {
                v33 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v33))); // 10edc
                v30 = asuint((asfloat(v23) * asfloat(v19))); // 10ee0
                v31 = asuint((1.0f - asfloat(v31))); // 10ee4
                v32 = asuint((asfloat(v33) - asfloat(v32))); // 10ee8
                vcc = (abs(asfloat(v32)) < asfloat(v30)); // 10eec
                v30 = vcc ? v31 : 0x3f800000u; // 10ef4
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 10efc
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 10f00
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 10f04
            v28 = asuint((asfloat(v17) * asfloat(v28))); // 10f08
            s0 = 0x1b6u; // 10f0c
            s1 = 0xc00000u; // 10f10
            s2 = 0x14000000u; // 10f18
            v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 10f1c
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 10f24
            s3 = 0x0u; // 10f2c
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 10f30
            v27 = asuint((asfloat(v17) * asfloat(v27))); // 10f34
            v4 = asuint((asfloat(v30) * asfloat(v4))); // 10f38
            v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 10f3c
            v23 = asuint((asfloat(v17) * asfloat(v23))); // 10f48
            m36 = true; // 10f4c
            v33 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 10f50
            vcc = (0.0f > asfloat(v31)); // 10f5c
            v32 = vcc ? 0x3f800000u : 0x0u; // 10f60
            v34 = asuint((asfloat(v32) * asfloat(v22))); // 10f68
            v32 = 0x7fffffffu & v31; // 10f6c
            v31 = vcc ? v14 : v34; // 10f74
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 10f88
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 10f90
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 10f90
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 10f90
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 10f90
                m0 = true; // 10f98
                v30 = asuint((asfloat(s23) + 1.0f)); // 10fa0
                v35 = asuint((asfloat(v30) - asfloat(v32))); // 10fa8
                v36 = asuint((asfloat(v30) - asfloat(v33))); // 10fac
                v30 = 0x3f800000u; // 10fb0
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 10fb4
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v32) < asfloat(v33)); // 10fbc
                    v30 = vcc ? 0x0u : 0xbf800000u; // 10fc0
                    v30 = asuint(mad(asfloat(v31), asfloat(v30), 1.0f)); // 10fc8
                }
                else
                {
                    vcc = false; // 10fbc
                }
                vcc = false; // 10fe8
            }
            else
            {
                v33 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v33))); // 10fd8
                v30 = asuint((asfloat(v23) * asfloat(v19))); // 10fdc
                v31 = asuint((1.0f - asfloat(v31))); // 10fe0
                v32 = asuint((asfloat(v33) - asfloat(v32))); // 10fe4
                vcc = (abs(asfloat(v32)) < asfloat(v30)); // 10fe8
                v30 = vcc ? v31 : 0x3f800000u; // 10ff0
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 10ff8
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 10ffc
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 11000
            v28 = asuint((asfloat(v17) * asfloat(v28))); // 11004
            s0 = 0x1b6u; // 11008
            s1 = 0xc00000u; // 1100c
            s2 = 0x14000000u; // 11014
            v31 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 11018
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 11020
            s3 = 0x0u; // 11028
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 1102c
            v27 = asuint((asfloat(v17) * asfloat(v27))); // 11030
            v4 = asuint((asfloat(v30) * asfloat(v4))); // 11034
            v31 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v31), asfloat(v32)), 0.0f).x); // 11038
            v23 = asuint((asfloat(v17) * asfloat(v23))); // 11044
            m36 = true; // 11048
            vcc = (0.0f > asfloat(v31)); // 11050
            v33 = 0x7fffffffu & v31; // 11054
            v32 = vcc ? 0x3f800000u : 0x0u; // 1105c
            v34 = asuint((asfloat(v32) * asfloat(v22))); // 11064
            v32 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 11068
            v30 = vcc ? v14 : v34; // 11070
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 11084
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 1108c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 1108c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 1108c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 1108c
                m0 = true; // 11094
                v31 = asuint((asfloat(s23) + 1.0f)); // 1109c
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 110a4
                v36 = asuint((asfloat(v31) - asfloat(v32))); // 110a8
                v31 = 0x3f800000u; // 110ac
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 110b0
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v32)); // 110b8
                    v31 = vcc ? 0x0u : 0xbf800000u; // 110bc
                    v31 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 110c4
                }
                else
                {
                    vcc = false; // 110b8
                }
                vcc = false; // 110e4
            }
            else
            {
                v32 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v32))); // 110d4
                v31 = asuint((asfloat(v23) * asfloat(v19))); // 110d8
                v30 = asuint((1.0f - asfloat(v30))); // 110dc
                v32 = asuint((asfloat(v32) - asfloat(v33))); // 110e0
                vcc = (abs(asfloat(v32)) < asfloat(v31)); // 110e4
                v31 = vcc ? v30 : 0x3f800000u; // 110ec
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 110f4
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 110f8
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 110fc
            v28 = asuint((asfloat(v17) * asfloat(v28))); // 11100
            s0 = 0x1b6u; // 11104
            s1 = 0xc00000u; // 11108
            s2 = 0x14000000u; // 11110
            v30 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 11114
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 1111c
            s3 = 0x0u; // 11124
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 11128
            v27 = asuint((asfloat(v17) * asfloat(v27))); // 1112c
            v4 = asuint((asfloat(v31) * asfloat(v4))); // 11130
            v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v32)), 0.0f).x); // 11134
            v23 = asuint((asfloat(v17) * asfloat(v23))); // 11140
            m36 = true; // 11144
            vcc = (0.0f > asfloat(v30)); // 1114c
            v33 = 0x7fffffffu & v30; // 11150
            v32 = vcc ? 0x3f800000u : 0x0u; // 11158
            v34 = asuint((asfloat(v32) * asfloat(v22))); // 11160
            v32 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 11164
            v30 = vcc ? v14 : v34; // 1116c
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 11180
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 11188
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11188
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 11188
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 11188
                m0 = true; // 11190
                v31 = asuint((asfloat(s23) + 1.0f)); // 11198
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 111a0
                v36 = asuint((asfloat(v31) - asfloat(v32))); // 111a4
                v31 = 0x3f800000u; // 111a8
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 111ac
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v32)); // 111b4
                    v31 = vcc ? 0x0u : 0xbf800000u; // 111b8
                    v31 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 111c0
                }
                else
                {
                    vcc = false; // 111b4
                }
                vcc = false; // 111e0
            }
            else
            {
                v32 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v32))); // 111d0
                v31 = asuint((asfloat(v23) * asfloat(v19))); // 111d4
                v30 = asuint((1.0f - asfloat(v30))); // 111d8
                v32 = asuint((asfloat(v32) - asfloat(v33))); // 111dc
                vcc = (abs(asfloat(v32)) < asfloat(v31)); // 111e0
                v31 = vcc ? v30 : 0x3f800000u; // 111e8
            }
            v24 = asuint((asfloat(v24) + asfloat(v29))); // 111f0
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 111f4
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 111f8
            v28 = asuint((asfloat(v17) * asfloat(v28))); // 111fc
            s0 = 0x1b6u; // 11200
            s1 = 0xc00000u; // 11204
            s2 = 0x14000000u; // 1120c
            v30 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v24))); // 11210
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 11218
            s3 = 0x0u; // 11220
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 11224
            v27 = asuint((asfloat(v17) * asfloat(v27))); // 11228
            v4 = asuint((asfloat(v31) * asfloat(v4))); // 1122c
            v30 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v30), asfloat(v32)), 0.0f).x); // 11230
            v23 = asuint((asfloat(v17) * asfloat(v23))); // 1123c
            m36 = true; // 11240
            vcc = (0.0f > asfloat(v30)); // 11248
            v33 = 0x7fffffffu & v30; // 1124c
            v32 = vcc ? 0x3f800000u : 0x0u; // 11254
            v34 = asuint((asfloat(v32) * asfloat(v22))); // 1125c
            v32 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 11260
            v30 = vcc ? v14 : v34; // 11268
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 1127c
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 11284
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11284
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 11284
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 11284
                m0 = true; // 1128c
                v31 = asuint((asfloat(s23) + 1.0f)); // 11294
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 1129c
                v36 = asuint((asfloat(v31) - asfloat(v32))); // 112a0
                v31 = 0x3f800000u; // 112a4
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 112a8
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v32)); // 112b0
                    v31 = vcc ? 0x0u : 0xbf800000u; // 112b4
                    v31 = asuint(mad(asfloat(v30), asfloat(v31), 1.0f)); // 112bc
                }
                else
                {
                    vcc = false; // 112b0
                }
                vcc = false; // 112dc
            }
            else
            {
                v32 = asuint(mad(asfloat(v23), asfloat(v19), asfloat(v32))); // 112cc
                v31 = asuint((asfloat(v23) * asfloat(v19))); // 112d0
                v30 = asuint((1.0f - asfloat(v30))); // 112d4
                v32 = asuint((asfloat(v32) - asfloat(v33))); // 112d8
                vcc = (abs(asfloat(v32)) < asfloat(v31)); // 112dc
                v31 = vcc ? v30 : 0x3f800000u; // 112e4
            }
            v30 = asuint((asfloat(v24) + asfloat(v29))); // 112ec
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 112f0
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 112f4
            v28 = asuint((asfloat(v17) * asfloat(v28))); // 112f8
            s0 = 0x1b6u; // 112fc
            s1 = 0xc00000u; // 11300
            s2 = 0x14000000u; // 11308
            v24 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v30))); // 1130c
            v32 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 11314
            s3 = 0x0u; // 1131c
            v26 = asuint((asfloat(v26) + asfloat(v27))); // 11320
            v27 = asuint((asfloat(v17) * asfloat(v27))); // 11324
            m36 = true; // 11328
            v32 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v24), asfloat(v32)), 0.0f).x); // 1132c
            vcc = (0.0f > asfloat(v32)); // 1133c
            v33 = 0x7fffffffu & v32; // 11340
            v24 = vcc ? 0x3f800000u : 0x0u; // 11348
            v34 = asuint((asfloat(v24) * asfloat(v22))); // 11350
            v24 = asuint((asfloat(v31) * asfloat(v4))); // 11354
            v4 = asuint((asfloat(v17) * asfloat(v23))); // 11358
            v23 = asuint(mad(asfloat(v27), asfloat(v6), asfloat(v26))); // 1135c
            v32 = vcc ? v14 : v34; // 11364
            if (0xffffffffu == v21)
            {
                v34 = vcc ? v20 : v5; // 11378
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 11380
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11380
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 11380
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 11380
                m0 = true; // 11388
                v31 = asuint((asfloat(s23) + 1.0f)); // 11390
                v35 = asuint((asfloat(v31) - asfloat(v33))); // 11398
                v36 = asuint((asfloat(v31) - asfloat(v23))); // 1139c
                v31 = 0x3f800000u; // 113a0
                v34 = asuint((asfloat(v34) * asfloat(v35))); // 113a4
                if (asfloat(v36) < asfloat(v34))
                {
                    vcc = (asfloat(v33) < asfloat(v23)); // 113ac
                    v23 = vcc ? 0x0u : 0xbf800000u; // 113b0
                    v31 = asuint(mad(asfloat(v32), asfloat(v23), 1.0f)); // 113b8
                }
                else
                {
                    vcc = false; // 113ac
                }
                vcc = false; // 113d8
            }
            else
            {
                v23 = asuint(mad(asfloat(v4), asfloat(v19), asfloat(v23))); // 113c8
                v31 = asuint((asfloat(v4) * asfloat(v19))); // 113cc
                v32 = asuint((1.0f - asfloat(v32))); // 113d0
                v23 = asuint((asfloat(v23) - asfloat(v33))); // 113d4
                vcc = (abs(asfloat(v23)) < asfloat(v31)); // 113d8
                v31 = vcc ? v32 : 0x3f800000u; // 113e0
            }
            v23 = asuint((asfloat(v30) + asfloat(v29))); // 113e8
            v25 = asuint((asfloat(v25) + asfloat(v28))); // 113ec
            v29 = asuint((asfloat(v17) * asfloat(v29))); // 113f0
            v28 = asuint((asfloat(v17) * asfloat(v28))); // 113f4
            s0 = 0x1b6u; // 113f8
            s1 = 0xc00000u; // 113fc
            s2 = 0x14000000u; // 11404
            v23 = asuint(mad(asfloat(v29), asfloat(v6), asfloat(v23))); // 11408
            v25 = asuint(mad(asfloat(v28), asfloat(v6), asfloat(v25))); // 1140c
            s3 = 0x0u; // 11410
            v25 = asuint(heap_tex(h24).SampleLevel(samp_4, float2(asfloat(v23), asfloat(v25)), 0.0f).x); // 11414
            v23 = asuint((asfloat(v26) + asfloat(v27))); // 11420
            v26 = asuint((asfloat(v17) * asfloat(v27))); // 11424
            m24 = true; // 11428
            v23 = asuint(mad(asfloat(v26), asfloat(v6), asfloat(v23))); // 1142c
            vcc = (0.0f > asfloat(v25)); // 11434
            v28 = vcc ? 0x3f800000u : 0x0u; // 11438
            v27 = asuint((asfloat(v28) * asfloat(v22))); // 11440
            v22 = asuint((asfloat(v31) * asfloat(v24))); // 11444
            v24 = 0x7fffffffu & v25; // 11448
            v6 = vcc ? v14 : v27; // 11450
            if (0xffffffffu == v21)
            {
                v5 = vcc ? v20 : v5; // 11464
                v4 = 0x3f800000u; // 11468
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 0u); s8 = t.x; s9 = t.y; s10 = t.z; s11 = t.w; } // 11470
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 16u); s12 = t.x; s13 = t.y; s14 = t.z; s15 = t.w; } // 11470
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 32u); s16 = t.x; s17 = t.y; s18 = t.z; s19 = t.w; } // 11470
                { uint4 t = buf(e_1_120).Load4(b_1_120 + 48u); s20 = t.x; s21 = t.y; s22 = t.z; s23 = t.w; } // 11470
                m0 = true; // 11478
                v17 = asuint((asfloat(s23) + 1.0f)); // 11480
                v14 = asuint((asfloat(v17) - asfloat(v24))); // 11488
                v19 = asuint((asfloat(v17) - asfloat(v23))); // 1148c
                v5 = asuint((asfloat(v5) * asfloat(v14))); // 11490
                if (asfloat(v19) < asfloat(v5))
                {
                    vcc = (asfloat(v24) < asfloat(v23)); // 11498
                    v4 = vcc ? 0x0u : 0xbf800000u; // 1149c
                    v4 = asuint(mad(asfloat(v6), asfloat(v4), 1.0f)); // 114a4
                }
                else
                {
                    vcc = false; // 11498
                }
                vcc = false; // 114c8
            }
            else
            {
                v4 = asuint((asfloat(v17) * asfloat(v4))); // 114b4
                v6 = asuint((1.0f - asfloat(v6))); // 114b8
                v23 = asuint(mad(asfloat(v4), asfloat(v19), asfloat(v23))); // 114bc
                v4 = asuint((asfloat(v4) * asfloat(v19))); // 114c0
                v5 = asuint((asfloat(v23) - asfloat(v24))); // 114c4
                vcc = (abs(asfloat(v5)) < asfloat(v4)); // 114c8
                v4 = vcc ? v6 : 0x3f800000u; // 114d0
            }
            v4 = asuint((asfloat(v4) * asfloat(v22))); // 114d8
        }
    }
    if (g23t)
    {
        v5 = asuint((-1.0f + asfloat(v4))); // 114e0
        v6 = asuint(saturate((asfloat(v13) * asfloat(v18)))); // 114e4
        v5 = asuint(mad(asfloat(v5), asfloat(v12), 1.0f)); // 114ec
        v4 = asuint((asfloat(v4) - asfloat(v5))); // 114f4
        v5 = asuint(saturate(mad(asfloat(v4), asfloat(v6), asfloat(v5)))); // 114f8
        v15 = asuint((asfloat(v5) * asfloat(v15))); // 11500
    }
    if (g15f)
    {
        v4 = asuint((1.0f - asfloat(v15))); // 11510
        s0 = buf(e_1_120).Load(b_1_120 + 88u); // 11518
        v15 = asuint(mad(asfloat(s0), asfloat(v4), asfloat(v15))); // 11524
    }
    if (g1t)
    {
        v4 = asuint(sqrt(asfloat(v11))); // 1153c
        vcc = (0x0u != v7); // 11540
        v11 = v8; // 11544
        scc = vcc; // 11548
        v5 = v4; // 1154c
        v6 = v4; // 11550
        v7 = v4; // 11554
        rwtex(e_0_7e0)[uint2(v1, v0)] = float4(asfloat(v4), asfloat(v5), asfloat(v6), asfloat(v7)); // 1155c
        rwtex(e_0_7c0)[uint2(v1, v0)] = float4(asfloat(v8), asfloat(v9), asfloat(v10), asfloat(v11)); // 11568
        if (scc)
        {
            mark = true; // 11578
        }
        v4 = asuint(sqrt(asfloat(v15))); // 1162c
        v5 = v4; // 11630
        v6 = v4; // 11634
        v7 = v4; // 11638
        rwtex(e_0_7e0)[uint2(v16, v0)] = float4(asfloat(v4), asfloat(v5), asfloat(v6), asfloat(v7)); // 1163c
        rwtex(e_0_7c0)[uint2(v16, v0)] = float4(asfloat(v8), asfloat(v9), asfloat(v10), asfloat(v11)); // 11648
    }

    // The tile's mark: where some thread of the console wave has it, bit 14 of the tile's word in the list.
    if (WaveActiveAnyTrue(mark) && WaveIsFirstLane())
    {
        uint2 wh = uint2(asfloat(buf(e_1_80).Load2(b_1_80 + 0x44u)));
        uint nx = (wh.x + 15u) >> 4u, ny = (wh.y + 15u) >> 4u;
        InterlockedOr(tile_list(e_0_780)[min((nx * (s87 >> 4u) + (s86 >> 4u)) + ((ny * nx) << 1u), MAX_INDEX)], 0x4000u);
    }
}
