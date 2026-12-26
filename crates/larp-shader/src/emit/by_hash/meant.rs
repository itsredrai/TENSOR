// The entries of `by_hash::MEANT`: data only, read by the code there (which says what an entry means); not part of the
// translator's identity (`crate::sources`): the plan stands whole in the list a pair's two translations are made and
// kept by (`crate::emit::ReadOutput::meant`), and no other translation knows of it.
//
// 23 components of a vertex let four groups run at a time, 31 let three, 47 let two. What the plans take for granted:
// the title makes TEXCOORD6 (and 8) as the cross product of TEXCOORD5 (and 7) and 4, brought to length 1, one way round
// or the other; its colours were bytes in the vertex buffer and its texture coordinates 16 bits of a scale of the
// model's, of which the upper 24 bits of the float lose half a step at the most; TEXCOORD10 is a place in the model,
// good to a millimetre as halves, for ramps and dirt; of COLOR3 a far car's pixel program reads the lower half alone, but
// for the one with a livery.
{
    // 36 components.
    const FAR_CARS: &str = "unit T4 15; unit T5 15; cross T6 T5 T4; sign T5.w; half T6.w T3.x T3.y T3.z T10.x T10.y T10.z; \
        byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low C3.x 16";
    // 36 as well, but with a livery the whole of COLOR3 is read.
    const FAR_CARS_WITH_LIVERY: &str = "unit T4 15; unit T5 15; cross T6 T5 T4; sign T5.w; \
        half T6.w T3.x T3.y T3.z T10.x T10.y T10.z; byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; top T1.x T1.y T2.z T2.w 24";
    // 38: whole ones, many at once.
    const WHOLE_FAR_CARS: &str = "unit T4 15; unit T5 15; cross T6 T5 T4; sign T5.w; one T23.z; \
        half T6.w T3.x T3.y T3.z T10.x T10.y T10.z; byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low C3.x 16; \
        top T1.x T1.y T2.z T2.w 24";
    // 37. TEXCOORD22 is how much a dent bends a car here: nothing stays nothing.
    const FAR_CARS_WITH_DENTS: &str = "unit T4 15; unit T5 15; cross T6 T5 T4; sign T5.w; half T6.w T3.x T3.y T3.z T10.x T10.y T10.z; \
        half T22.w; byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low C3.x 16; top T1.x T1.y T2.z T2.w 24";
    // 45.
    // (The sign of TEXCOORD13.y picks how drops and dirt are laid on, however small it is: 10 bits, as many as the title's
    // vertices have, make it nothing on a level bonnet. These fill much of the picture: what the pixel program does for it
    // counts as much as the groups.)
    const NEAR_CARS: &str = "late; unit T4 15; unit T5 15; unit T7 15; unit T13 13; across T6 T5 T4; across T8 T7 T4; sign T5.w; \
        half T6.w T3.x T3.y T3.z T10.x T10.y T10.z; byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; \
        top T0.x T0.y T0.z T0.w T1.x T1.y T2.z T2.w 24";
    // 46: TEXCOORD22 more, from 0 to 1, and with it the last bit is taken of what four groups have room for. So the
    // directions have 14 bits (1/11,000, and 1/3,900 at the worst: still finer than the title's halves), TEXCOORD13 the 12
    // that tell the least step of the title's 10 from nothing, and TEXCOORD6.w, by how much a picture is turned, 13.
    const NEAR_CARS_WITH_DENTS: &str = "late; unit T4 14; unit T5 14; unit T7 14; unit T13 12; across T6 T5 T4; across T8 T7 T4; \
        sign T5.w; from T6.w 13; from T22.w 12; half T3.x T3.y T3.z T10.x T10.y T10.z; \
        byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; top T0.x T0.y T0.z T0.w T1.x T1.y T2.z T2.w 24";
    // 52 with one set of coordinates and TEXCOORD18 more: three groups, all coordinates whole.
    // (COLOR1.w is compared with a number of 255ths, and may be just that: it stays the half it is.)
    const NEAR_CARS_OF_FIVE_SETS: &str = "late; unit T4 15; unit T5 15; unit T7 15; unit T13 13; across T6 T5 T4; \
        across T8 T7 T4; sign T5.w; half T6.w T3.x T3.y T3.z T10.x T10.y T10.z T18.x T18.y T18.z C1.w; \
        byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low T21.z 16";
    // 53.
    const NEAR_CARS_OF_FIVE_SETS_WITH_DENTS: &str = "late; unit T4 15; unit T5 15; unit T7 15; unit T13 13; across T6 T5 T4; \
        across T8 T7 T4; sign T5.w; half T6.w T3.x T3.y T3.z T10.x T10.y T10.z T18.x T18.y T18.z C1.w T22.z; \
        byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low T21.z 16";
    // 50: three groups.
    const WHOLE_NEAR_CARS: &str = "unit T4 15; unit T5 15; unit T7 15; unit T12 15; cross T6 T5 T4; cross T8 T7 T4; sign T5.w; \
        one T23.z; half T6.w T3.x T3.y T3.z T10.x T10.y T10.z; byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low C3.x 16";
    // Their wheels. 51 components: three groups. (Their normal is not of length 1.)
    const WHOLE_NEAR_WHEELS: &str = "half T4.x T4.y T4.z; unit T5 15; unit T7 15; unit T12 15; cross T6 T5 T4; \
        cross T8 T7 T4; sign T5.w; half T6.w T3.x T3.y T3.z T10.x T10.y T10.z C1.w; \
        byte C0.x C0.y C0.z C0.w C1.x C1.y C1.z; low C3.x 16";
    // 40 without a second layer: three groups.
    const WHOLE_NEAR_WHEELS_PLAIN: &str = "half T4.x T4.y T4.z; unit T5 15; unit T12 15; cross T6 T5 T4; sign T5.w; \
        half T6.w T3.x T3.y T3.z T10.x T10.y T10.z C1.w; byte C1.x C1.y C1.z; low C3.x 16";
    // Things of the street in two layers of paint. 35 components. COLOR0 and 2 are colours: halves do.
    const STREET: &str = "unit T4 15; unit T5 15; unit T7 15; cross T6 T5 T4; cross T8 T7 T4; \
        half C0.x C0.y C0.z C2.x C2.y C2.z; byte C0.w C1.x C1.y";
    // Bodies and clothes of people. 44 components: three groups, with nothing lost.
    const PEOPLE: &str = "unit T1 15; unit T5 15; sign T5.w; \
        half T1.w T2.x T2.y T2.z T2.w T3.w T4.x T4.y T4.z T7.x T7.y T9.x T9.y T9.z T15.x T15.y T15.z T15.w; \
        from T11.x T11.y 14; from T11.z 3; low C0.x 3";
    // The same handed on whole, 49 components: three groups instead of one. Halves is what the others have as halves.
    // (TEXCOORD6 is of length 1 here only as far as TEXCOORD1 and 5 are square to each other, as they are made to be.
    // TEXCOORD19 is square to TEXCOORD1 and 13, but its length is its own.)
    const PEOPLE_IN_FULL: &str = "unit T1 15; unit T5 15; unit T13 15; cross T6 T5 T1; half T1.w T3.w T4.x T4.y T4.z T7.w T8.w \
        T12.x T12.y T12.z T18.z T18.w T19.x T19.y T19.z; low C0.x 3; \
        top T0.x T0.y T0.z T0.w T2.x T2.y T2.z T2.w T11.x T11.y T11.z T11.w T17.x T17.y T17.z T17.w T18.x T18.y 24";
    &[
        // Bodies and clothes of people.
        (0x093c_6454_6c55_554e, 0x818a_9a0e_c6a5_3abb, PEOPLE_IN_FULL),
        // Skin of people. 29 components, and what would let four groups run.
        (0x0979_c518_9155_cf3f, 0x9716_fb5c_1969_92bd, "unit T1 15; unit T5 15; sign T5.w; \
            half T2.x T2.y T2.z T2.w T3.w T4.x T4.y T4.z T7.x T7.y T15.z T15.w"),
        // Far cars, one bone a vertex, and with a livery.
        (0x0a2e_a81c_a59d_6510, 0x19ac_d330_dacc_8f32, FAR_CARS),
        (0x0a2e_a81c_a59d_6510, 0x4b3d_2c8f_7a15_e7a1, FAR_CARS_WITH_LIVERY),
        // Things of the street that stand still. 35 components.
        (0x0d9d_1c59_733d_6340, 0xc944_3dc5_23f5_1e29, "unit T4 15; unit T5 15; unit T7 15; cross T6 T5 T4; cross T8 T7 T4; \
            half T10.w; byte C0.w C1.x C1.y C1.w T1.z"),
        // Near cars and the player's, up to four bones, and in a plainer paint.
        (0x18bb_b989_c875_c8fb, 0x11f0_5e25_425b_af60, NEAR_CARS),
        (0x18bb_b989_c875_c8fb, 0x2af1_5279_e972_b948, NEAR_CARS),
        // Whole far cars with dents, many at once.
        (0x1a01_749b_ed2f_ad4c, 0x3bdb_7917_05ef_14e0, WHOLE_FAR_CARS),
        // Far cars, up to four bones, and with a livery.
        (0x29f7_805f_fefc_2e63, 0x19ac_d330_dacc_8f32, FAR_CARS),
        (0x29f7_805f_fefc_2e63, 0x4b3d_2c8f_7a15_e7a1, FAR_CARS_WITH_LIVERY),
        // Wheels of whole near cars with dents, many at once.
        (0x2b99_09d1_7b2f_919a, 0x2fda_f6ae_28f1_4b0a, WHOLE_NEAR_WHEELS),
        // Cables. 21 components, and their direction in one word lets four groups run.
        (0x38ad_582f_523f_d7cf, 0xd42a_2d8a_9d2c_954a, "unit T2 15"),
        // Panes of houses that can break. 35 components.
        (0x3b40_8d7e_675f_ddc5, 0xc5d4_ff74_b695_d1f2, "sign T4.w; half T1.x T1.y T1.z T1.w T4.x T4.y T4.z T14.x T14.y T14.z \
            T21.x T21.y T21.z T23.x T23.y T23.z; byte C0.y C0.w T7.x T7.y T7.z; low C2.x 2; low C2.y 16; \
            top T0.z T0.w T9.x T9.y T9.z T9.w T17.x T17.y 24"),
        // Things of the street with a third layer. 50 components: three groups instead of one, the coordinates whole.
        (0x3e69_92c0_64c7_2c10, 0xee41_ebc3_eb3f_bbdc, "unit T4 15; unit T5 15; unit T7 15; unit T22 15; cross T6 T5 T4; \
            cross T8 T7 T4; cross T23 T22 T4; half T10.w C0.x C0.y C0.z C2.x C2.y C2.z; \
            byte C0.w C1.x C3.x C3.y C3.z C3.w T1.z"),
        // Bodies and clothes of people.
        (0x41b1_fbed_3ee9_b8ff, 0xb36c_288f_ccc7_67b0, PEOPLE),
        (0x4ee6_e34d_8e00_8c63, 0xa0f0_a3c9_7bd2_074d, PEOPLE),
        // Far cars with dents, one bone a vertex.
        (0x5114_3b3b_48a0_06c2, 0x5a85_914b_4dbf_77fa, FAR_CARS_WITH_DENTS),
        // Things of the street that move, by bones.
        (0x5cde_73a5_84c9_955a, 0x3711_fdad_4565_38a1, STREET),
        // Near cars with a set of coordinates more.
        (0x6329_20c7_9f26_d5cc, 0x34e0_f553_1559_039d, NEAR_CARS_OF_FIVE_SETS),
        (0x6329_20c7_9f26_d5cc, 0xc762_a22d_cea5_7436, NEAR_CARS_OF_FIVE_SETS),
        // Near cars and the player's with dents, one bone a vertex: in both paints, and what has holes.
        (0x674e_860f_9713_b8ce, 0x3b8e_20bf_bc47_af72, NEAR_CARS_WITH_DENTS),
        (0x674e_860f_9713_b8ce, 0x74d0_1663_4e50_b80e, NEAR_CARS_WITH_DENTS),
        (0x674e_860f_9713_b8ce, 0xfb93_cb23_cbe5_8dc0, NEAR_CARS_WITH_DENTS),
        // Things of the street that move. 37 components.
        (0x8321_0228_2628_1144, 0x659f_d970_66be_a4fc, "unit T4 15; unit T5 15; unit T7 15; cross T6 T5 T4; cross T8 T7 T4; \
            half T10.w C0.x C0.y C0.z C2.x C2.y C2.z; byte C0.w C1.x C1.y T1.z"),
        // Whole far cars, many at once.
        (0x867e_5203_05f7_03b2, 0x166f_b96b_4a45_84e0, WHOLE_FAR_CARS),
        (0x867e_5203_05f7_03b2, 0x8866_d7d1_9733_564c, WHOLE_FAR_CARS),
        // Panes of houses one looks through. 24 components: halves two in a word let four groups run.
        (0x8883_8524_63c3_c70d, 0x9ff3_db5a_b860_9686, "half T1.x T1.y T1.z T1.w T4.x T4.y T4.z T7.x T7.y T7.z"),
        // Panes of houses. 31 components, and what would let four groups run.
        (0x8c8f_0165_ddd5_199d, 0x4cde_9067_81d9_b043, "sign T4.w; half T1.x T1.y T1.z T1.w T4.x T4.y T4.z T14.x T14.y T14.z \
            T21.x T21.y T21.z; byte C0.y C0.w T7.x T7.y T7.z; low C2.y 16; top T0.z T0.w T9.x T9.y T9.z T9.w T17.x T17.y 24"),
        // Near cars with dents that have a set of coordinates more.
        (0x95a2_80f6_2e6f_eedf, 0x3225_bca2_7ebe_64b1, NEAR_CARS_OF_FIVE_SETS_WITH_DENTS),
        (0x95a2_80f6_2e6f_eedf, 0x7c2d_9eb8_721c_4c92, NEAR_CARS_OF_FIVE_SETS_WITH_DENTS),
        // Whole near cars with dents, many at once, in both paints.
        (0x99da_f52a_34e3_b6a4, 0x345d_cf88_8279_7846, WHOLE_NEAR_CARS),
        (0x99da_f52a_34e3_b6a4, 0x4479_187a_f47f_2660, WHOLE_NEAR_CARS),
        // Far cars with dents, up to four bones.
        (0xafa8_b72f_7a6e_0236, 0x5a85_914b_4dbf_77fa, FAR_CARS_WITH_DENTS),
        // Whole near cars, many at once, in both paints.
        (0xb683_7618_1e9c_8b2f, 0xb3d0_5023_ed08_e15e, WHOLE_NEAR_CARS),
        (0xb683_7618_1e9c_8b2f, 0xd202_8210_9da0_cc14, WHOLE_NEAR_CARS),
        // Their wheels.
        (0xba98_65c7_1b8d_1947, 0xa6e1_5c9b_7799_fbf5, WHOLE_NEAR_WHEELS),
        // Far people, many at once. 43 components: three groups, with nothing lost.
        (0xc3ba_22ec_6fc5_dd4a, 0xf23a_c518_7c49_056a, "unit T1 15; unit T4 15; unit T20 15; unit T24 15; sign T4.w; \
            half T22.x T22.y T22.z; from T24.w 3; low C2.x 3"),
        // Parts of houses, many at once. 33 components.
        (0xc7ed_e3ef_60c9_fa72, 0x3f1c_61d9_54b4_6f31, "sign T4.w; half T1.x T1.y T1.z T1.w T3.x T3.y T3.z T4.x T4.y T4.z \
            T14.x T14.y T14.z T21.x T21.y T21.z; byte C0.w T7.x T7.y T7.z; low C2.y 16; \
            top T0.z T0.w T9.x T9.y T9.z T9.w T17.x T17.y 24"),
        // Near cars and the player's with dents, up to four bones.
        (0xdbbc_6ccc_5696_3935, 0x3b8e_20bf_bc47_af72, NEAR_CARS_WITH_DENTS),
        (0xdbbc_6ccc_5696_3935, 0x74d0_1663_4e50_b80e, NEAR_CARS_WITH_DENTS),
        (0xdbbc_6ccc_5696_3935, 0xfb93_cb23_cbe5_8dc0, NEAR_CARS_WITH_DENTS),
        // Whole near cars, many at once, without a second layer.
        (0xe59d_263e_a2af_2987, 0xc100_f3c6_9964_8196, WHOLE_NEAR_WHEELS_PLAIN),
        (0xe70d_cdec_3cdc_b398, 0x2445_3153_db03_0f99, WHOLE_NEAR_WHEELS_PLAIN),
        // Things of the street that move.
        (0xea2e_adde_5509_0b27, 0x3711_fdad_4565_38a1, STREET),
        // Bodies and clothes of people.
        (0xef54_0905_3e14_aa82, 0x06d8_cea6_aafd_5613, PEOPLE_IN_FULL),
        (0xef54_0905_3e14_aa82, 0x94d2_8115_1ca5_8b4f, PEOPLE_IN_FULL),
        // Parts of houses that move or can break. 41 components: three groups, with nothing lost.
        (0xf698_acc9_d4fa_6bba, 0x9a32_6171_ff14_4fc9, "sign T4.w; half T1.x T1.y T1.z T1.w T4.x T4.y T4.z T14.x T14.y T14.z \
            T21.x T21.y T21.z; byte C0.w T7.x T7.y T7.z; low C2.x 2; low C2.y 16"),
        // Near cars and the player's, one bone a vertex, and in a plainer paint.
        (0xfd08_d25a_8c75_5b78, 0x11f0_5e25_425b_af60, NEAR_CARS),
        (0xfd08_d25a_8c75_5b78, 0x2af1_5279_e972_b948, NEAR_CARS),
    ]
}
