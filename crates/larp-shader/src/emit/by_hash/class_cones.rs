// The entries of `by_hash::CLASS_CONES`: data only, read by the code there (which says what
// an entry means); not part of the translator's identity (`crate::sources`): each
// program's cache key takes what applies to it (`crate::emit::rules_for`).
//
// The tiled lighting of the screen, one program a class of material. The one test of each stands at its very
// end, in the shade under the bent normals: the reciprocal of the difference of two constants of the frame
// (`v_rcp_f32` 0x4b70 in 1cd9bc634417a981) is asked whether it is an infinity (`v_cmp_class_f32 .., 0x204`
// 0x4bac) and then loses its sign (`v_cndmask_b32` 0x4bd4). The SHEEN programs ask the same of another
// reciprocal (0x9a0 in 78a7a69c077ecfdc). None of the 640 to 990 legacy products of a program leads to either:
// they shade the pixel. In TL_PS_PBR_MATERIAL_HAIR (e5a6ec7657990b89), the same lighting without that shade
// and so without a test, they have been plain ones all along.
// On a GTX 1650 the three take 16 to 29 in 100 less time on a made-up street at 1120x624, every pixel the same bits.
&[
    0x1cd9_bc63_4417_a981, // TL_PS_PBR_MATERIAL_STANDARD
    0x48e7_4d16_cbfa_45e3, // TL_PS_NoDir_PBR_MATERIAL_STANDARD
    0x78a7_a69c_077e_cfdc, // TL_PS_PBR_MATERIAL_SHEEN
    // Compute programs of a frame of the town whose translation holds 30 such products and more (no simulation
    // that reads back what it wrote, no skinning). Not ptfx_CS_lightAtlas_NonLocalLights (cabb87599722e59a): with
    // these products plain it takes 7 to 12 in 100 more time on a GTX 1650.
    0xec40_c284_fa47_807f, // CS_Accumulate_2ccbe91f
    0xa64f_464c_720e_baed, // CS_CloudMultiScatteringCache_TimeSliced_bc6ea203
    0x8e9f_a5ed_e09d_77c5, // CS_CompositeSimDataIntoOutputTexture0101_7fda90fe
    0xf64b_ac83_df2e_a939, // CS_CompositeSimDataIntoOutputTexture0110_7fda90fe
    0x2f03_a2df_1050_3cef, // CS_DepthProcessingHBO_59d77dff
    0x44a9_625f_0176_9f33, // CS_DummyResolve_21a3730e
    0xa9c4_3aa1_a29e_7b32, // CS_DummyResolve_bfd1648e
    0xcd5a_af9c_a7c2_d8ee, // CS_Emit_Static_Box_76708c80
    0x06cf_47db_d768_27cd, // CS_Emit_Static_Sphere_76708c80
    0x9c15_f00b_c280_65f6, // CS_GatherRaymarchedLocalLightsClassified0_0f05597d
    0x4a88_a973_2b2f_30c4, // CS_GatherRaymarchedLocalLightsClassified10_0f05597d
    0x2d1a_812e_23c2_b70f, // CS_GatherRaymarchedLocalLightsClassified11_0f05597d
    0x782e_8e19_cfa2_1ce1, // CS_GatherRaymarchedLocalLightsClassified12_0f05597d
    0x0679_6b9a_23b4_a7b1, // CS_GatherRaymarchedLocalLightsClassified13_0f05597d
    0xa998_3f75_e1e9_74a1, // CS_GatherRaymarchedLocalLightsClassified14_0f05597d
    0x4c9c_d93d_98b9_347f, // CS_GatherRaymarchedLocalLightsClassified15_0f05597d
    0xd193_4235_b4c1_a802, // CS_GatherRaymarchedLocalLightsClassified17_0f05597d
    0xb461_7349_31c9_23ed, // CS_GatherRaymarchedLocalLightsClassified18_0f05597d
    0x5b91_9f37_8a79_b1a1, // CS_GatherRaymarchedLocalLightsClassified19_0f05597d
    0xdafa_edf3_b3cf_3c09, // CS_GatherRaymarchedLocalLightsClassified1_0f05597d
    0x7a07_1f90_6f98_311b, // CS_GatherRaymarchedLocalLightsClassified20_0f05597d
    0x5429_17a7_b1af_4dcd, // CS_GatherRaymarchedLocalLightsClassified21_0f05597d
    0x5e19_7ce9_5da2_d6ad, // CS_GatherRaymarchedLocalLightsClassified22_0f05597d
    0xe510_f34f_4e2a_badb, // CS_GatherRaymarchedLocalLightsClassified23_0f05597d
    0xe71c_92f2_a86c_8760, // CS_GatherRaymarchedLocalLightsClassified24_0f05597d
    0xfb25_1bdc_3c45_0bd3, // CS_GatherRaymarchedLocalLightsClassified25_0f05597d
    0xb90a_d53e_a8b0_86b0, // CS_GatherRaymarchedLocalLightsClassified26_0f05597d
    0xc5c4_a7e3_1b5a_a399, // CS_GatherRaymarchedLocalLightsClassified27_0f05597d
    0x13f1_8b27_1bfd_aca6, // CS_GatherRaymarchedLocalLightsClassified28_0f05597d
    0x4fed_4bf6_248d_bea2, // CS_GatherRaymarchedLocalLightsClassified29_0f05597d
    0xab8b_d5a9_904b_af76, // CS_GatherRaymarchedLocalLightsClassified2_0f05597d
    0x1ac5_f634_86c4_698b, // CS_GatherRaymarchedLocalLightsClassified30_0f05597d
    0x9523_3550_c259_a69e, // CS_GatherRaymarchedLocalLightsClassified31_0f05597d
    0x20ab_5ea4_4cad_8dca, // CS_GatherRaymarchedLocalLightsClassified3_0f05597d
    0x7398_df71_d31f_c190, // CS_GatherRaymarchedLocalLightsClassified4_0f05597d
    0x4c97_c2ac_777e_bc3c, // CS_GatherRaymarchedLocalLightsClassified5_0f05597d
    0x0d6e_8ac9_3cce_a91b, // CS_GatherRaymarchedLocalLightsClassified6_0f05597d
    0x962a_7cfc_5520_cf4f, // CS_GatherRaymarchedLocalLightsClassified7_0f05597d
    0x2dc1_a067_9103_6e46, // CS_GatherRaymarchedLocalLightsClassified8_0f05597d
    0x8d08_99ce_5fcf_72a7, // CS_GatherRaymarchedLocalLightsClassified9_0f05597d
    0xce30_cb33_0ef3_4306, // CS_Gather_Classified_10_255b235d
    0x919b_afe0_17d5_9512, // CS_Gather_Classified_11_255b235d
    0xb493_9788_e50c_1ed7, // CS_Gather_Classified_12_255b235d
    0x9c66_37ef_8c1f_1d96, // CS_Gather_Classified_13_255b235d
    0xb307_7d23_eaff_71b8, // CS_Gather_Classified_14_255b235d
    0x037b_a4fa_5aec_bf89, // CS_Gather_Classified_15_255b235d
    0x8a7b_6807_6089_f7a8, // CS_Gather_Classified_17_255b235d
    0x87df_9971_1607_dd60, // CS_Gather_Classified_19_255b235d
    0x85f8_e9ab_a7fd_e2a6, // CS_Gather_Classified_20_255b235d
    0xdb18_772f_ff8e_2c62, // CS_Gather_Classified_21_255b235d
    0x481d_8caa_494c_661c, // CS_Gather_Classified_22_255b235d
    0xa764_02b7_1586_13cf, // CS_Gather_Classified_23_255b235d
    0xdd1a_1a81_67ae_636e, // CS_Gather_Classified_24_255b235d
    0x26cf_79a8_14c4_a7c8, // CS_Gather_Classified_25_255b235d
    0xe500_8781_a83e_9e6d, // CS_Gather_Classified_26_255b235d
    0x5d31_643f_fcd8_4085, // CS_Gather_Classified_27_255b235d
    0xc331_4946_6b53_52ed, // CS_Gather_Classified_28_255b235d
    0x756f_a3f4_e4b4_e935, // CS_Gather_Classified_29_255b235d
    0xede5_9e0c_382b_d4d9, // CS_Gather_Classified_30_255b235d
    0x0a4e_ca09_cad1_51c0, // CS_Gather_Classified_31_255b235d
    0x915e_d81e_a580_a276, // CS_Gather_Classified_3_255b235d
    0x2862_e80a_e0bf_bd1f, // CS_Gather_Classified_5_255b235d
    0xdf3a_ef23_e6df_0b24, // CS_Gather_Classified_6_255b235d
    0x90f6_6a7c_e8cd_6085, // CS_Gather_Classified_7_255b235d
    0x0184_869d_6e47_e5fa, // CS_Gather_Classified_8_255b235d
    0xbba9_0b2f_0ff2_eada, // CS_Gather_Classified_9_255b235d
    0xa3d1_a26a_d0c8_c2cd, // CS_GeneratePrecisionVolume_d875b50a
    0x5a51_983c_7d66_607b, // CS_IrradianceCache_ShadeVerify_eb726d0c
    0xba8d_7e91_86d1_3c60, // CS_Primary_ShadeVerify_3ee50cd0
    0x2fe0_7814_6e70_45ff, // CS_Primary_Shade_e186f854
    0x6336_cb37_69fc_53d7, // CS_RainMap_1a1fbf57
    0x06bb_6e72_8c7c_99bf, // CS_RayMiss_de6b91a6
    0xd997_8c76_c746_d809, // CS_ReconstructRaymarchClassifiedFull_2d384eab
    0x982f_3ccc_d5c0_4294, // CS_ReconstructRaymarchClassifiedNoAlpha_2d384eab
    0x130d_3d04_172e_5456, // CS_ResolveScreenSpace_ed816b5d
    0x1c81_6562_6a58_1de4, // CS_ResolveToGBufferTiled_0_4de2e9e0
    0x0ccc_1487_7cbe_c21e, // CS_ResolveToGBufferTiled_1_4de2e9e0
    0xa83a_0864_ccef_9b67, // CS_ResolveToGBufferTiled_2_4de2e9e0
    0x7383_50c1_a01b_713a, // CS_ResolveToGBufferTiled_3_4de2e9e0
    0xd240_837d_597c_e9d1, // CS_ResolveToGBufferTiled_4_4de2e9e0
    0xf7fe_cc64_e2b9_8ed5, // CS_ResolveToGBufferTiled_5_4de2e9e0
    0x0c03_80d9_ec64_8626, // CS_ResolveToGBufferTiled_6_4de2e9e0
    0x54bc_c847_8432_ba15, // CS_ResolveToGBufferTiled_7_4de2e9e0
    0xb48d_48f8_304e_5bd3, // CS_ScreenProbe_RayMiss_80a88544
    0x39f0_e9ae_b156_a61c, // CS_ScreenProbes_ActivateRays_d60186e6
    0x6bb4_93a3_9685_ddcc, // CS_ScreenProbes_Inject_19876d57
    0x8cb2_7ccf_2d50_c606, // CS_ScreenProbes_RadianceSpatialFilter_bd3e0c64
    0x1171_43a2_78e9_a631, // CS_ScreenSpaceBentConesCheckerboard_d66945e6
    0xb80c_d30e_37e3_fa05, // CS_ShadeAlpha_68a7b5b7
    0x9938_c251_a313_fe28, // CS_SkyRadianceCache_6349d88b
    0xcf7a_9d32_8289_d2a8, // CS_SkyRadianceCache_Camera_Gather_8421f5b6
    0x6338_1c32_50b2_87fa, // CS_SpatialFilter_Std_be0b86ce
    0xff6f_df23_ce0b_9048, // CS_SpatialFilter_be0b86ce
    0x23d5_07cb_b6a2_2e86, // ColorDownsampleInitCS_76a3ce48
    0x585e_cfc8_622d_ffca, // ptfx_CS_FarScatter_NoCloudLights_fd4d66b0
]
