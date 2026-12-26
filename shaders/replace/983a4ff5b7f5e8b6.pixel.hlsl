// 983a4ff5b7f5e8b6, pixel: the weathering of a tile's surfaces (drawn with 82461328423747a6, one square a tile): it reads the
// surface's pictures and writes them back wet, worn or covered. 6578e6455aa7bedc is its sister.
//
// The translation itself turned into HLSL (bindings restored), with one change, marked at `layer_may`: the layer that
// covers what lies flat (tiled_weathering.hlsli) looks at its constants and its noise before it reads the depths round
// the pixel. What it cannot reach by them it does not touch in the translation either, so the pictures are the same.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData: ud[2].x = table A, ud[2].y = table B; row 2 is read again through ud[2].z
// - t252, t253, t246 space1: the lists of views, the views' shifts, the constants in the heap's memory
// - s0-s3: static samplers, s1 compares
// - SV_Position (noperspective, xy used); no targets: it writes the pictures at B 0x160 to 0x200
SamplerState s0 : register(s0, space0);
SamplerComparisonState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);

#include "tiled_weathering.hlsli"

void main(noperspective float4 pos : SV_Position)
{
  float p129 = 0, p130 = 0, p131 = 0, p132 = 0, p133 = 0, p134 = 0, p135 = 0, p136 = 0, p137 = 0, p138 = 0;
  float p139 = 0, p140 = 0, p141 = 0, p142 = 0, p143 = 0, p144 = 0, p145 = 0, p463 = 0, p464 = 0, p465 = 0;
  float p466 = 0, p468 = 0, p489 = 0, p490 = 0, p491 = 0, p538 = 0, p539 = 0, p540 = 0, p541 = 0, p712 = 0;
  float p713 = 0, p714 = 0, p781 = 0, p789 = 0, p823 = 0, p824 = 0, p825 = 0, p826 = 0, p999 = 0, p1129 = 0;
  float p1130 = 0, p1170 = 0, p1171 = 0, p1182 = 0, p1183 = 0, p1218 = 0, p1219 = 0, p1220 = 0, p1221 = 0, p1222 = 0;
  float p1223 = 0, p1224 = 0, p1225 = 0, p1596 = 0, p1597 = 0, p1598 = 0, p1602 = 0, p1603 = 0, p1604 = 0, p1609 = 0;
  float p1610 = 0, p1612 = 0, p1613 = 0, p1614 = 0, p1619 = 0, p1620 = 0, p1739 = 0, p1740 = 0, p1741 = 0, p1748 = 0;
  float p1749 = 0, p1750 = 0, p1960 = 0, p1961 = 0, p1962 = 0, p1963 = 0, p1964 = 0, p1965 = 0, p1990 = 0, p1991 = 0;
  float p1992 = 0, p2018 = 0, p2019 = 0, p2020 = 0, p2021 = 0, p2022 = 0, p2023 = 0, p2024 = 0, p2025 = 0, p2026 = 0;
  float p2051 = 0, p2052 = 0, p2053 = 0, p2139 = 0, p2140 = 0, p2141 = 0, p2142 = 0, p2143 = 0, p2144 = 0, p2145 = 0;
  float p2146 = 0, p2147 = 0, p2148 = 0, p2149 = 0, p2150 = 0, p2151 = 0, p2152 = 0, p2153 = 0, p2154 = 0, p2335 = 0;
  float p2336 = 0, p2337 = 0, p2338 = 0, p2390 = 0, p2391 = 0, p2392 = 0, p2393 = 0, p2394 = 0, p2401 = 0, p2404 = 0;
  float p2405 = 0, p2406 = 0, p2470 = 0, p2471 = 0, p2474 = 0, p2475 = 0, p2802 = 0, p2803 = 0, p2804 = 0, p2808 = 0;
  float p2958 = 0, p2959 = 0, p2960 = 0, p2964 = 0, p3122 = 0, p3269 = 0, p3571 = 0, p3726 = 0, p3731 = 0, p3869 = 0;
  float p3870 = 0, p3871 = 0, p3875 = 0, p3881 = 0, p3882 = 0, p3883 = 0, p3887 = 0, p3893 = 0, p3894 = 0, p3896 = 0;
  float p3900 = 0, p4041 = 0, p4050 = 0, p4054 = 0, p4087 = 0;
  uint p359 = 0, p467 = 0, p492 = 0, p493 = 0, p494 = 0, p495 = 0, p496 = 0, p715 = 0, p779 = 0, p780 = 0;
  uint p786 = 0, p787 = 0, p788 = 0, p1000 = 0, p1001 = 0, p1002 = 0, p1008 = 0, p1009 = 0, p1010 = 0, p1011 = 0;
  uint p1013 = 0, p1014 = 0, p1015 = 0, p1016 = 0, p1030 = 0, p1031 = 0, p1032 = 0, p1033 = 0, p1035 = 0, p1036 = 0;
  uint p1037 = 0, p1038 = 0, p1044 = 0, p1045 = 0, p1046 = 0, p1047 = 0, p1125 = 0, p1126 = 0, p1127 = 0, p1128 = 0;
  uint p1169 = 0, p1178 = 0, p1179 = 0, p1180 = 0, p1181 = 0, p1599 = 0, p1605 = 0, p1606 = 0, p1607 = 0, p1608 = 0;
  uint p1615 = 0, p1616 = 0, p1617 = 0, p1618 = 0, p1682 = 0, p1683 = 0, p1684 = 0, p1685 = 0, p1727 = 0, p1742 = 0;
  uint p1743 = 0, p1744 = 0, p1745 = 0, p1751 = 0, p1752 = 0, p1753 = 0, p1754 = 0, p2395 = 0, p2396 = 0, p2397 = 0;
  uint p2398 = 0, p2399 = 0, p2400 = 0, p2402 = 0, p2403 = 0, p2469 = 0, p2473 = 0, p2801 = 0, p2805 = 0, p2806 = 0;
  uint p2807 = 0, p2809 = 0, p2810 = 0, p2811 = 0, p2957 = 0, p2961 = 0, p2962 = 0, p2963 = 0, p2965 = 0, p2966 = 0;
  uint p2967 = 0, p3121 = 0, p3123 = 0, p3124 = 0, p3125 = 0, p3268 = 0, p3270 = 0, p3271 = 0, p3422 = 0, p3423 = 0;
  uint p3567 = 0, p3568 = 0, p3570 = 0, p3572 = 0, p3573 = 0, p3725 = 0, p3727 = 0, p3728 = 0, p3730 = 0, p3732 = 0;
  uint p3733 = 0, p3868 = 0, p3872 = 0, p3873 = 0, p3874 = 0, p3876 = 0, p3877 = 0, p3880 = 0, p3884 = 0, p3885 = 0;
  uint p3886 = 0, p3888 = 0, p3889 = 0, p3890 = 0, p3892 = 0, p3895 = 0, p3897 = 0, p3898 = 0, p3899 = 0, p3901 = 0;
  uint p3902 = 0, p4040 = 0, p4042 = 0, p4043 = 0, p4046 = 0, p4047 = 0, p4048 = 0, p4049 = 0, p4053 = 0, p4055 = 0;
  uint p4056 = 0, p4057 = 0, p4063 = 0;
  uint4 v7 = ud[2u];
  uint4 v10 = ud[(2u + v7.z)];
  uint v12 = (uint)pos.x;
  uint v13 = (uint)pos.y;
  float v14 = (float)v12;
  float v16 = (float)v13;
  float v18 = (0.5 + v14);
  float v19 = (0.5 + v16);
  uint v21 = ((v10.y >> 5u) << 2u);
  float4 v30 = G_load(min(Uload1(t252, (v21 + 44u)).x, 0xf423fu), uint2(v12, v13));
  uint v38 = (Uload1(t252, (v21 + 4u)).x << 4u);
  uint v43 = ((v10.x >> 5u) << 2u);
  bool v47 = ((int)Uload1(t252, (v43 + 96u)).x < (int)0u);
  uint v49 = (Uload1(t252, (v43 + 96u)).x << 4u);
  uint v57 = (v47 ? v49 : Uload1(t253, (min(Uload1(t252, (v43 + 96u)).x, 0x1fffffu) << 2u)).x);
  if (((int)(Uload1(t252, (v21 + 4u)).x & Uload1(t252, (v43 + 96u)).x) < (int)0u))
  {
    uint v99 = min(v38, 0xae00000u);
    float4 v101 = Fload4(t246, (v99 + 8u));
    float4 v107 = Fload4(t246, (v99 + 24u));
    float4 v113 = Fload3(t246, (v99 + 40u));
    float4 v118 = Fload4(t246, (v99 + 68u));
    float4 v125 = Fload2(t246, (min(v49, 0xae00000u) + 1208u));
    p129 = v113.x;
    p130 = v113.y;
    p131 = v113.z;
    p132 = v118.x;
    p133 = v118.y;
    p134 = v118.z;
    p135 = v118.w;
    p136 = v101.x;
    p137 = v101.y;
    p138 = v101.z;
    p139 = v101.w;
    p140 = v107.x;
    p141 = v107.y;
    p142 = v107.z;
    p143 = v107.w;
    p144 = v125.x;
    p145 = v125.y;
  }
  else
  {
    bool v61 = ((int)Uload1(t252, (v21 + 4u)).x < (int)0u);
    uint v70 = (v61 ? v38 : Uload1(t253, (min(Uload1(t252, (v21 + 4u)).x, 0x1fffffu) << 2u)).x);
    float4 v76 = Fload3(H_Raw(min((v61 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (40u + v70));
    float4 v80 = Fload4(H_Raw(min((v61 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (68u + v70));
    float4 v85 = Fload4(H_Raw(min((v61 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (8u + v70));
    float4 v90 = Fload4(H_Raw(min((v61 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (24u + v70));
    float4 v95 = Fload2(H_Raw(min((v47 ? 0x9423fu : Uload1(t252, (v43 + 96u)).x), 0xf423fu)), (1208u + v57));
    p129 = v76.x;
    p130 = v76.y;
    p131 = v76.z;
    p132 = v80.x;
    p133 = v80.y;
    p134 = v80.z;
    p135 = v80.w;
    p136 = v85.x;
    p137 = v85.y;
    p138 = v85.z;
    p139 = v85.w;
    p140 = v90.x;
    p141 = v90.y;
    p142 = v90.z;
    p143 = v90.w;
    p144 = v95.x;
    p145 = v95.y;
  }
  uint4 v148 = Uload3(t252, (v21 + 16u));
  float4 v153 = H_2D(min(v148.x, 0xf423fu)).Load(uint3(v12, v13, 0u));
  float4 v160 = H_2D(min(v148.z, 0xf423fu)).Load(uint3(v12, v13, 0u));
  bool v165 = ((int)Uload1(t252, (v21 + 72u)).x < (int)0u);
  uint v170 = (Uload1(t252, (v21 + 72u)).x + 1u);
  uint v177 = (v165 ? (((Uload1(t252, (v21 + 72u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v170, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v170 : 0xf423eu));
  uint4 v183 = H_CB(min(v177, 0xf423fu))[((v165 ? (Uload1(t252, (v21 + 72u)).x & 2047u) : 0u) + 12u)];
  float v187 = (p135 * v19);
  float v189 = (p137 + 1.0);
  float v190 = mad(v187, (-2.0), 1.0);
  float v191 = mad((p134 * v18), 2.0, (-1.0));
  float v198 = (p143 + mad(p141, v191, (p142 * v190)));
  float v199 = (p140 + mad(p138, v191, (p139 * v190)));
  float v200 = (p131 + mad(p129, v191, (p130 * v190)));
  float v205 = (-rsqrt(mad(v200, v200, mad(v199, v199, (v198 * v198)))));
  float v206 = (v199 * v205);
  float v207 = (v198 * v205);
  float v208 = (v200 * v205);
  uint v210 = (3u & asuint(v153.y));
  uint v211 = (7u & asuint(v153.y));
  float4 v218 = Fload4(H_Raw(min((v47 ? 0x9423fu : Uload1(t252, (v43 + 96u)).x), 0xf423fu)), ((1080u + (112u & (asuint(v153.y) << 4u))) + v57));
  float v223 = (p136 * (1.0 / (v189 - v160.x)));
  float v228 = (v200 * v223);
  float v229 = (v228 + (-asfloat(v183.z)));
  float v231 = (v199 * v223);
  float v232 = (v198 * v223);
  float v235 = (v231 + (-asfloat(v183.x)));
  float v238 = (v232 + (-asfloat(v183.y)));
  float v248 = (!(0.04045 >= v30.x) ? exp2((2.4 * log2((0.94786733 * (0.055 + v30.x))))) : (0.07739938 * v30.x));
  float v256 = (!(0.04045 >= v30.y) ? exp2((2.4 * log2((0.94786733 * (0.055 + v30.y))))) : (0.07739938 * v30.y));
  float v264 = (!(0.04045 >= v30.z) ? exp2((2.4 * log2((0.94786733 * (0.055 + v30.z))))) : (0.07739938 * v30.z));
  uint v266 = (uint)(255.0 * v30.w);
  uint v267 = (31u & v266);
  uint v268 = ubfe(1u, 7u, v266);
  if ((0u != v267))
  {
    if ((1u != v267))
    {
      if ((2u != v267))
      {
        if ((3u != v267))
        {
          if ((4u != v267))
          {
            if ((5u != v267))
            {
              if ((6u != v267))
              {
                if ((7u != v267))
                {
                  if ((8u != v267))
                  {
                    if ((9u != v267))
                    {
                      if ((10u != v267))
                      {
                        if ((11u != v267))
                        {
                          if ((12u != v267))
                          {
                            if ((28u != v267))
                            {
                              if ((29u != v267))
                              {
                                if ((13u != v267))
                                {
                                  if ((14u != v267))
                                  {
                                    if ((15u != v267))
                                    {
                                      if ((16u != v267))
                                      {
                                        if ((17u != v267))
                                        {
                                          if ((18u != v267))
                                          {
                                            if ((19u != v267))
                                            {
                                              if ((20u != v267))
                                              {
                                                if ((21u != v267))
                                                {
                                                  if ((22u != v267))
                                                  {
                                                    if ((23u != v267))
                                                    {
                                                      uint v356 = (((26u != v267) && ((25u != v267) && (24u != v267))) ? (((27u == v267) && ((25u != v267) && (24u != v267))) ? 0x21010u : 0u) : 0x21000u);
                                                      p359 = (((25u != v267) && (24u != v267)) ? v356 : ((24u != v267) ? 33280u : 32832u));
                                                    }
                                                    else
                                                    {
                                                      p359 = 576u;
                                                    }
                                                  }
                                                  else
                                                  {
                                                    p359 = 1570u;
                                                  }
                                                }
                                                else
                                                {
                                                  p359 = 1058u;
                                                }
                                              }
                                              else
                                              {
                                                p359 = 10u;
                                              }
                                            }
                                            else
                                            {
                                              p359 = 44u;
                                            }
                                          }
                                          else
                                          {
                                            p359 = 12u;
                                          }
                                        }
                                        else
                                        {
                                          p359 = 4097u;
                                        }
                                      }
                                      else
                                      {
                                        p359 = 3u;
                                      }
                                    }
                                    else
                                    {
                                      p359 = 0x18001u;
                                    }
                                  }
                                  else
                                  {
                                    p359 = 32769u;
                                  }
                                }
                                else
                                {
                                  p359 = 5u;
                                }
                              }
                              else
                              {
                                p359 = 8224u;
                              }
                            }
                            else
                            {
                              p359 = 0x40000u;
                            }
                          }
                          else
                          {
                            p359 = 0x18000u;
                          }
                        }
                        else
                        {
                          p359 = 32768u;
                        }
                      }
                      else
                      {
                        p359 = 16384u;
                      }
                    }
                    else
                    {
                      p359 = 512u;
                    }
                  }
                  else
                  {
                    p359 = 4096u;
                  }
                }
                else
                {
                  p359 = 8u;
                }
              }
              else
              {
                p359 = 128u;
              }
            }
            else
            {
              p359 = 16u;
            }
          }
          else
          {
            p359 = 64u;
          }
        }
        else
        {
          p359 = 2u;
        }
      }
      else
      {
        p359 = 4u;
      }
    }
    else
    {
      p359 = 1u;
    }
  }
  else
  {
    p359 = 0u;
  }
  float v363 = ((v218.w * (v218.x - v248)) + v248);
  uint v366 = ((0.0 < v218.w) ? 1u : 0u);
  float v368 = ((v218.w * (v218.y - v256)) + v256);
  float v372 = ((v218.w * (v218.z - v264)) + v264);
  float4 v380 = G_load(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13));
  uint v392 = (((uint)(255.0 * v380.z) << 8u) | (uint)(255.0 * v380.y));
  float v400 = mad((0.00024420026 * (float)(4095u & v392)), 2.0, (-1.0));
  float v404 = mad((0.00024420026 * (float)ubfe(12u, 12u, (((uint)(255.0 * v380.w) << 16u) | v392))), 2.0, (-1.0));
  float v407 = ((1.0 - abs(v400)) - abs(v404));
  float v409 = saturate((-v407));
  float v413 = (v400 + ((0.0 <= v400) ? (-v409) : v409));
  float v415 = (v404 + ((0.0 <= v404) ? (-v409) : v409));
  float v419 = rsqrt(mad(v407, v407, mad(v413, v413, (v415 * v415))));
  float v420 = (v413 * v419);
  float v421 = (v415 * v419);
  float v423 = (v407 * v419);
  bool v426 = (((0u == (136u & asuint(v153.y))) && (1u != v210)) ? !(3u != v211) : true);
  if (((p144 > 0.0) ? false : v426))
  {
    p463 = 0.0;
    p464 = 0.0;
    p465 = 0.0;
    p466 = 0.0;
    p467 = 0u;
    p468 = 0.0;
  }
  else
  {
    float4 v436 = G_load(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13));
    float v445 = ((v436.x * v436.x) * mad((-v436.x), v436.x, 2.0));
    bool v450 = ((44u != (44u & p359)) && ((p144 > 0.0) || ((0u == (136u & asuint(v153.y))) && ((1u != v210) && (3u != v211)))));
    p463 = (v450 ? ((v436.z * v436.z) * mad((-v436.z), v436.z, 2.0)) : v445);
    p464 = v436.y;
    p465 = v436.z;
    p466 = (v450 ? ((v436.y * v436.y) * mad((-v436.y), v436.y, 2.0)) : v445);
    p467 = asuint(v436.w);
    p468 = v445;
  }
  if ((p144 > 0.0))
  {
    float v472 = saturate((v363 + p468));
    float v474 = saturate((1.0 - p144));
    float v476 = saturate((v368 + p466));
    float v478 = saturate((v372 + p463));
    p489 = (p144 * v478);
    p490 = (p144 * v476);
    p491 = (p144 * v472);
    p492 = 1u;
    p493 = asuint((v474 * v478));
    p494 = asuint((v474 * v476));
    p495 = asuint((v474 * v472));
    p496 = 1u;
  }
  else
  {
    p489 = p463;
    p490 = p466;
    p491 = p468;
    p492 = 0u;
    p493 = asuint(v372);
    p494 = asuint(v368);
    p495 = asuint(v363);
    p496 = v366;
  }
  bool v500 = ((int)Uload1(t252, (v43 + 88u)).x < (int)0u);
  uint v502 = (Uload1(t252, (v43 + 88u)).x << 4u);
  uint v510 = (v500 ? v502 : Uload1(t253, (min(Uload1(t252, (v43 + 88u)).x, 0x1fffffu) << 2u)).x);
  if (((int)(Uload1(t252, (v43 + 88u)).x & Uload1(t252, (v43 + 96u)).x) < (int)0u))
  {
    uint v525 = min(v502, 0xae00000u);
    float4 v527 = Fload1(t246, (v525 + 376u));
    float4 v530 = Fload1(t246, (v525 + 504u));
    float4 v534 = Fload2(t246, (min(v49, 0xae00000u) + 304u));
    p538 = v527.x;
    p539 = v530.x;
    p540 = v534.x;
    p541 = v534.y;
  }
  else
  {
    float4 v517 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (376u + v510));
    float4 v519 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (504u + v510));
    float4 v521 = Fload2(H_Raw(min((v47 ? 0x9423fu : Uload1(t252, (v43 + 96u)).x), 0xf423fu)), (304u + v57));
    p538 = v517.x;
    p539 = v519.x;
    p540 = v521.x;
    p541 = v521.y;
  }
  float v545 = f16tof32((asuint(p538) & 65535u));
  float v548 = (1.0 - v545);
  float v549 = (0.50392157 - f16tof32((asuint(p539) >> 16u)));
  float v551 = (1.0 / ((-0.02) + v549));
  float v554 = (p541 * (-0.5));
  float v559 = max(min(0.0, v554), min(max(0.0, v554), (p541 * 0.5)));
  float v560 = (1.0 / (p540 * 0.5));
  float v571 = saturate(((-0.02) * asfloat((isinf(v551) ? (0x7fffffffu & asuint(v551)) : asuint(v551)))));
  float v576 = saturate((v571 * mad(saturate((1.25 * (((-max((-v559), 0.0)) * v560) + 1.0))), v548, v545)));
  if ((p145 > 0.0))
  {
    float v584 = saturate(mad(v423, v208, mad(v420, v206, (v421 * v207))));
    float v587 = (1.0 - v584);
    float4 v589 = Fload1(H_Raw(min((v47 ? 0x9423fu : Uload1(t252, (v43 + 96u)).x), 0xf423fu)), (1216u + v57));
    float v593 = sqrt(max(0.0, mad((-0.82644624), mad((-v584), v584, 1.0), 1.0)));
    float v595 = mad(2.25, saturate((1.0 - v380.x)), (2.25 * v589.x));
    float v597 = (0.33333334 * (v595 * v593));
    float4 v606 = H_2D(min(Uload1(t252, (v43 + 540u)).x, 0xf423fu)).SampleLevel(s0, float2(v597, 0.0), 0.0);
    float v610 = mad(v606.y, 2.0, (-1.0));
    float v611 = mad(v606.x, 2.0, (-1.0));
    float v612 = mad(v606.z, 2.0, (-1.0));
    float4 v613 = H_2D(min(Uload1(t252, (v43 + 540u)).x, 0xf423fu)).SampleLevel(s0, float2(v597, 1.0), 0.0);
    float v617 = (v587 * v587);
    float4 v620 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (324u + v510));
    float v622 = (v617 * v617);
    float v626 = mad(0.002267575, mad((-v587), v622, 1.0), (v587 * v622));
    float v627 = (1.0 - v593);
    float v628 = (1.0 - v626);
    float v629 = (v627 * v627);
    float v630 = (v628 * v628);
    float v632 = (v627 * (v629 * v629));
    float v634 = mad((1.0 - p491), v632, p491);
    float v640 = sqrt((v626 * v634));
    float v641 = ((v634 * v630) * (1.0 / mad((-v626), v634, 1.0)));
    float v645 = (v640 * (v641 + (-v628)));
    float v648 = mad(v613.x, 2.0, (-1.0));
    float v649 = mad(v613.y, 2.0, (-1.0));
    float v650 = mad(v613.z, 2.0, (-1.0));
    float v654 = mad((v640 * v645), (v648 + v648), mad(v645, (v611 + v611), (v641 + v626)));
    float v656 = mad((1.0 - p490), v632, p490);
    float v661 = sqrt((v626 * v656));
    float v662 = ((v656 * v630) * (1.0 / mad((-v626), v656, 1.0)));
    float v666 = (v661 * (v662 + (-v628)));
    float v669 = mad((v661 * v666), (v649 + v649), mad(v666, (v610 + v610), (v662 + v626)));
    float v671 = mad((1.0 - p489), v632, p489);
    float v676 = sqrt((v626 * v671));
    float v677 = ((v671 * v630) * (1.0 / mad((-v626), v671, 1.0)));
    float v682 = (v676 * (v677 + (-v628)));
    float v685 = saturate(((0.33333334 * v595) * (1.0 / v620.x)));
    float v690 = mad((v676 * v682), (v650 + v650), mad(v682, (v612 + v612), (v677 + v626)));
    float v704 = (p145 * (v685 * (v685 * mad((-2.0), v685, 3.0))));
    p712 = mad((saturate(mad(1.0093968, v690, mad((-0.0146949), v669, (0.0052982 * v654)))) - p489), v704, p489);
    p713 = mad((saturate(mad(0.0885814, v690, mad(1.4253036, v669, ((-0.513885) * v654)))) - p490), v704, p490);
    p714 = mad((saturate(mad((-0.4706338), v690, mad((-0.9000405), v669, (2.3706744 * v654)))) - p491), v704, p491);
    p715 = 1u;
  }
  else
  {
    p712 = p489;
    p713 = p490;
    p714 = p491;
    p715 = p492;
  }
  if (v426)
  {
    p786 = p359;
    p787 = 0u;
    p788 = 0u;
    p789 = 0.0;
  }
  else
  {
    uint v717 = (1u & p359);
    bool v721 = ((0u != (0x10002u & p359)) && (1u == v717));
    uint v725 = (uint)(255.0 * asfloat(p467));
    float v727 = (float)(15u & v725);
    uint v729 = asuint((v721 ? v727 : asfloat(v717)));
    uint v732 = asuint((v721 ? (0.06666667 * v727) : 0.0));
    if (v721)
    {
      p786 = p359;
      p787 = 0u;
      p788 = v732;
      p789 = 0.0;
    }
    else
    {
      if (!(0u == v729))
      {
        p786 = p359;
        p787 = 0u;
        p788 = p467;
        p789 = 0.0;
      }
      else
      {
        bool v740 = ((0u != (0x10002u & p359)) ? !(1u == v717) : true);
        uint v746 = asuint((((0x21010u == (0x21010u & p359)) && v740) ? (0.06666667 * (float)ubfe(4u, 4u, v725)) : 0.0));
        if ((0x21010u == (0x21010u & p359)))
        {
          p779 = p359;
          p780 = v746;
          p781 = 0.0;
        }
        else
        {
          uint v749 = (32832u & p359);
          if (((32832u == v749) || (0u != (29184u & p359))))
          {
            p779 = p359;
            p780 = 0u;
            p781 = 0.0;
          }
          else
          {
            if (!(0u == (144u & p359)))
            {
              p779 = p359;
              p780 = p467;
              p781 = 0.0;
            }
            else
            {
              uint v763 = (((0u == p359) && v740) ? 0u : p359);
              uint v771 = asuint((((0u == p359) ? false : v740) ? max(0.0, asfloat(p467)) : asfloat((((0u == p359) && v740) ? 0u : p467))));
              uint v774 = (((0.0 < asfloat(p467)) && ((0u == p359) ? false : v740)) ? (((0u == p359) ? false : v740) ? (16u | v763) : v749) : v763);
              p779 = v774;
              p780 = v771;
              p781 = (((0u == p359) ? false : v740) ? 0.0 : (((0u == p359) && v740) ? mad(asfloat(p467), 2.0, (-1.0)) : 0.0));
            }
          }
        }
        p786 = p779;
        p787 = p780;
        p788 = 0u;
        p789 = p781;
      }
    }
  }
  float v792 = mad((-v421), asfloat(p788), v421);
  float v794 = mad((-v420), asfloat(p788), v420);
  float v796 = mad((-v423), asfloat(p788), v423);
  float v802 = rsqrt(mad(v796, v796, mad(v794, v794, (v792 * v792))));
  float v803 = (v794 * v802);
  float v804 = (v792 * v802);
  float v805 = (v796 * v802);
  if (!(0.02 < v576))
  {
    p1748 = v803;
    p1749 = v804;
    p1750 = v805;
    p1751 = p493;
    p1752 = p494;
    p1753 = p495;
    p1754 = 0u;
  }
  else
  {
    if (v500)
    {
      float4 v817 = Fload4(t246, (min(v502, 0xae00000u) + 432u));
      p823 = v817.x;
      p824 = v817.y;
      p825 = v817.z;
      p826 = v817.w;
    }
    else
    {
      float4 v809 = Fload4(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (432u + v510));
      p823 = v809.x;
      p824 = v809.y;
      p825 = v809.z;
      p826 = v809.w;
    }
    float v837 = (1.0 / mad(0.04, f16tof32((asuint(p825) & 65535u)), (-0.04)));
    float v839 = (1.0 / (p823 - p824));
    float v848 = (((-0.04) + max(max(p714, p713), p712)) * asfloat((isinf(v837) ? (0x7fffffffu & asuint(v837)) : asuint(v837))));
    float v859 = ((1.0 - saturate(v848)) * saturate((((1.0 - v380.x) - p824) * asfloat((isinf(v839) ? (0x7fffffffu & asuint(v839)) : asuint(v839))))));
    float v866 = (((2u > ((uint)(-3) + v211)) && (1u == ubfe(1u, 4u, p786))) ? mad(saturate((asfloat(p787) + asfloat(p787))), (-v859), v859) : v859);
    if ((2u != v211))
    {
      float4 v873 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (380u + v510));
      uint v876 = (8u & p786);
      float v886 = f16tof32((asuint(v873.x) >> 16u));
      float v888 = ((1u == ubfe(1u, 3u, p786)) ? 1.0 : (((0u != (9216u & p786)) || ((1u == (1u & p786)) && (0.0 < asfloat(p788)))) ? 0.0 : v866));
      float v889 = f16tof32(asuint(v873.x));
      float v893 = saturate((p789 + v888));
      float v895 = (1.0 / mad(v889, v889, (-(v886 * v886))));
      float v902 = mad((-v886), v886, mad(v228, v228, mad(v231, v231, (v232 * v232))));
      float v905 = (-asfloat((isinf(v895) ? (0x7fffffffu & asuint(v895)) : asuint(v895))));
      float v917 = mad((-max(0.0, (v559 * (-saturate(((((v905 == 0.0) || (v902 == 0.0)) ? 0.0 : (v905 * v902)) + 1.0)))))), v560, 1.0);
      float v921 = saturate(((v917 == 0.0) ? 0.0 : (1.25 * v917)));
      float v925 = saturate((mad(v548, v921, v545) * v571));
      if ((1u == v210))
      {
        uint v929 = (128u & p786);
        if ((0u == v929))
        {
          uint v933 = (1024u & p786);
          if ((0u == v933))
          {
            uint v937 = (8192u & p786);
            if ((0u == v937))
            {
              uint v941 = (44u & p786);
              float v944 = saturate((1.428571 * v571));
              float v948 = mad(mad(v944, 0.36, (-0.9)), v944, 1.5);
              uint v950 = asuint(((44u == v941) ? v948 : asfloat(v933)));
              uint v954 = asuint(((44u == v941) ? ((v948 * v944) * v549) : asfloat(v941)));
              if ((44u == v941))
              {
                p1008 = v954;
                p1009 = v950;
                p1010 = asuint(v14);
                p1011 = asuint(v16);
              }
              else
              {
                float v957 = saturate(((1u == ubfe(1u, 3u, p786)) ? v925 : v571));
                float v959 = mad(mad(v957, 0.07, 0.06), v957, 0.27);
                float v961 = (v959 * v957);
                if ((0u == v876))
                {
                  float4 v966 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (424u + v510));
                  float4 v970 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (448u + v510));
                  float v977 = (-f16tof32(asuint(v970.x)));
                  float v979 = (v961 + v977);
                  float v980 = mad((v966.y - v966.x), v893, v966.x);
                  float v982 = (1.0 / (f16tof32((asuint(v970.x) >> 16u)) + v977));
                  uint v984 = (0x7fffffffu & asuint(v982));
                  uint v986 = (isinf(v982) ? v984 : asuint(v982));
                  float v996 = (v549 * saturate((saturate((((asfloat(v986) == 0.0) || (v979 == 0.0)) ? 0.0 : (asfloat(v986) * v979))) * v980)));
                  p999 = max(0.0, v996);
                  p1000 = asuint(v980);
                  p1001 = v986;
                  p1002 = v984;
                }
                else
                {
                  p999 = v961;
                  p1000 = asuint(v959);
                  p1001 = asuint(v14);
                  p1002 = asuint(v16);
                }
                p1008 = asuint(((0u == v876) ? p999 : (v549 * p999)));
                p1009 = p1000;
                p1010 = p1001;
                p1011 = p1002;
              }
              p1013 = p1008;
              p1014 = p1009;
              p1015 = p1010;
              p1016 = p1011;
            }
            else
            {
              p1013 = v937;
              p1014 = v933;
              p1015 = asuint(v14);
              p1016 = asuint(v16);
            }
            float v1018 = saturate((1.428571 * v571));
            float v1022 = mad(mad(v1018, 0.36, (-0.9)), v1018, 1.5);
            p1030 = asuint(((0u == v937) ? asfloat(p1013) : ((v1022 * v1018) * v549)));
            p1031 = asuint(((0u == v937) ? asfloat(p1014) : v1022));
            p1032 = p1015;
            p1033 = p1016;
          }
          else
          {
            p1030 = 0u;
            p1031 = v933;
            p1032 = asuint(v14);
            p1033 = asuint(v16);
          }
          p1035 = p1030;
          p1036 = p1031;
          p1037 = p1032;
          p1038 = p1033;
        }
        else
        {
          p1035 = v929;
          p1036 = asuint(p131);
          p1037 = asuint(v14);
          p1038 = asuint(v16);
        }
        p1044 = asuint(((0u == v929) ? asfloat(p1035) : (v549 * v571)));
        p1045 = p1036;
        p1046 = p1037;
        p1047 = p1038;
      }
      else
      {
        p1044 = asuint(v921);
        p1045 = asuint(p131);
        p1046 = asuint(v14);
        p1047 = asuint(v16);
      }
      if ((1u == v210))
      {
        p1739 = v803;
        p1740 = v804;
        p1741 = v805;
        p1742 = p493;
        p1743 = p494;
        p1744 = p495;
        p1745 = p1044;
      }
      else
      {
        float4 v1050 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (476u + v510));
        float v1054 = f16tof32((asuint(v1050.x) >> 16u));
        if ((v893 < v1054))
        {
          uint v1059 = (72u & asuint(v153.y));
          if (((0u != v1059) ? false : !(2u > ((uint)(-3) + v211))))
          {
            p1178 = v1059;
            p1179 = p1045;
            p1180 = p1046;
            p1181 = p1047;
            p1182 = v187;
            p1183 = v232;
          }
          else
          {
            uint v1064 = (9344u & p786);
            if (!(0u == v1064))
            {
              p1125 = v1064;
              p1126 = p493;
              p1127 = p494;
              p1128 = p495;
              p1129 = v187;
              p1130 = v232;
            }
            else
            {
              float4 v1069 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (416u + v510));
              float v1077 = f16tof32((asuint(p825) >> 16u));
              float v1082 = mad(0.0721, asfloat(p493), mad(0.2125, asfloat(p495), ((asfloat(p494) == 0.0) ? 0.0 : (0.7154 * asfloat(p494)))));
              float v1087 = (-f16tof32(asuint(p826)));
              float v1091 = (v925 + v1087);
              float v1092 = (1.0 / (f16tof32((asuint(p826) >> 16u)) + v1087));
              float v1094 = mad(v1082, (v1069.x - v1069.y), (v1069.y + (-v1077)));
              float v1099 = asfloat((isinf(v1092) ? (0x7fffffffu & asuint(v1092)) : asuint(v1092)));
              float v1106 = mad(saturate((((v1099 == 0.0) || (v1091 == 0.0)) ? 0.0 : (v1099 * v1091))), mad(v1094, v893, (v1077 + (-1.0))), 1.0);
              p1125 = asuint(v1106);
              p1126 = asuint((((v1106 == 0.0) || (asfloat(p493) == 0.0)) ? 0.0 : (v1106 * asfloat(p493))));
              p1127 = asuint((((v1106 == 0.0) || (asfloat(p494) == 0.0)) ? 0.0 : (v1106 * asfloat(p494))));
              p1128 = asuint((((v1106 == 0.0) || (asfloat(p495) == 0.0)) ? 0.0 : (v1106 * asfloat(p495))));
              p1129 = v1094;
              p1130 = v1091;
            }
            if (!(0u == v876))
            {
              p1169 = p1125;
              p1170 = p1129;
              p1171 = p1130;
            }
            else
            {
              float4 v1135 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (424u + v510));
              float4 v1139 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (448u + v510));
              float v1146 = (-f16tof32(asuint(v1139.x)));
              float v1149 = (1.0 / (f16tof32((asuint(v1139.x) >> 16u)) + v1146));
              float v1154 = (v925 + v1146);
              float v1155 = asfloat((isinf(v1149) ? (0x7fffffffu & asuint(v1149)) : asuint(v1149)));
              float v1161 = saturate((((v1155 == 0.0) || (v1154 == 0.0)) ? 0.0 : (v1155 * v1154)));
              p1169 = asuint(max(0.0, (v549 * saturate((v1161 * mad((v1135.y - v1135.x), v893, v1135.x))))));
              p1170 = v1161;
              p1171 = v1154;
            }
            p1178 = asuint(((0u == v876) ? asfloat(p1169) : (v549 * v576)));
            p1179 = p1126;
            p1180 = p1127;
            p1181 = p1128;
            p1182 = p1170;
            p1183 = p1171;
          }
          if (((0u != v1059) || (2u > ((uint)(-3) + v211))))
          {
            p1602 = v803;
            p1603 = v804;
            p1604 = v805;
            p1605 = p1178;
            p1606 = p1179;
            p1607 = p1180;
            p1608 = p1181;
            p1609 = v549;
            p1610 = v925;
          }
          else
          {
            if (v500)
            {
              uint v1202 = min(v502, 0xae00000u);
              float4 v1204 = Fload4(t246, (v1202 + 148u));
              float4 v1210 = Fload2(t246, (v1202 + 164u));
              float4 v1214 = Fload2(t246, (v1202 + 480u));
              p1218 = v1214.x;
              p1219 = v1214.y;
              p1220 = v1204.x;
              p1221 = v1204.y;
              p1222 = v1204.z;
              p1223 = v1204.w;
              p1224 = v1210.x;
              p1225 = v1210.y;
            }
            else
            {
              float4 v1190 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (480u + v510));
              float4 v1193 = Fload4(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (148u + v510));
              float4 v1198 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (164u + v510));
              p1218 = v1190.x;
              p1219 = v1190.y;
              p1220 = v1193.x;
              p1221 = v1193.y;
              p1222 = v1193.z;
              p1223 = v1193.w;
              p1224 = v1198.x;
              p1225 = v1198.y;
            }
            float v1230 = f16tof32((asuint(p1218) & 65535u));
            float v1231 = f16tof32((asuint(p1219) >> 16u));
            float v1233 = mad(v238, p1221, p1224);
            float4 v1246 = H_2D(min(Uload1(t252, (v43 + 572u)).x, 0xf423fu)).SampleCmpLevelZero(s1, float2(mad(v235, p1220, p1223), v1233), saturate(mad(v229, p1222, p1225)));
            float4 v1256 = H_2D(min(Uload1(t252, (v43 + 596u)).x, 0xf423fu)).SampleLevel(s2, float2(mad(v235, v1230, v1231), mad(v238, v1230, v1231)), 0.0);
            float v1260 = (v1256.x * v1246.x);
            if ((0.0 != v1260))
            {
              float4 v1265 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (496u + v510));
              float v1277 = ((v1260 * saturate((4.9999995 * ((-0.4) + abs(v805))))) * (1.0 - saturate((0.1 * ((-10.0) + v223)))));
              float v1279 = f16tof32((asuint(v1265.x) & 65535u));
              if ((0.0 < (v1277 * ((v1277 < mad((-0.95), (!(0.0 <= v1279) ? v571 : v1279), 1.0)) ? 0.0 : 1.0))))
              {
                float v1300 = mad((1.0 - p1182), 2.0, (-1.0));
                float v1301 = mad(((1.5 + asfloat(p1180)) * 2.0), p134, (-1.0));
                float v1302 = mad((v18 + v18), p134, (-1.0));
                float v1303 = mad(mad((-p135), (1.5 + asfloat(p1181)), 1.0), 2.0, (-1.0));
                float4 v1307 = H_2D(min(v148.z, 0xf423fu)).Load(uint3((1u + v12), v13, 0u));
                float4 v1309 = H_2D(min(v148.z, 0xf423fu)).Load(uint3(v12, (1u + v13), 0u));
                float v1323 = (1.0 / (v189 - v1307.x));
                float v1324 = (1.0 / (v189 - v1309.x));
                float v1329 = (((p136 == 0.0) || (v1323 == 0.0)) ? 0.0 : (p136 * v1323));
                float v1333 = (((p136 == 0.0) || (v1324 == 0.0)) ? 0.0 : (p136 * v1324));
                float v1335 = mad(v1329, mad(p141, v1301, mad(p142, v1300, p143)), (-p1183));
                float v1337 = mad(v1329, mad(p138, v1301, mad(p139, v1300, p140)), (-v231));
                float v1339 = mad(v1329, mad(p129, v1301, mad(p130, v1300, asfloat(p1179))), (-v228));
                float v1340 = mad(v1333, mad(p141, v1302, mad(p142, v1303, p143)), (-p1183));
                float v1341 = mad(v1333, mad(p138, v1302, mad(p139, v1303, p140)), (-v231));
                float v1343 = mad(v1333, mad(p129, v1302, mad(p130, v1303, asfloat(p1179))), (-v228));
                float v1344 = mad(v1256.z, 2.0, (-1.0));
                float v1346 = mad(v1256.y, 2.0, (-1.0));
                float v1351 = f16tof32(asuint(p1219));
                float v1357 = rsqrt(mad(v1339, v1339, mad(v1337, v1337, (v1335 * v1335))));
                float v1359 = rsqrt(mad(v1343, v1343, mad(v1341, v1341, (v1340 * v1340))));
                float v1361 = f16tof32((asuint(p1219) & 65535u));
                float v1366 = (((v1357 == 0.0) || (v1339 == 0.0)) ? 0.0 : (v1357 * v1339));
                float v1370 = (((v1357 == 0.0) || (v1337 == 0.0)) ? 0.0 : (v1357 * v1337));
                float v1374 = (((v1357 == 0.0) || (v1335 == 0.0)) ? 0.0 : (v1357 * v1335));
                float v1379 = (((v1359 == 0.0) || (v1341 == 0.0)) ? 0.0 : (v1359 * v1341));
                float v1383 = (((v1359 == 0.0) || (v1343 == 0.0)) ? 0.0 : (v1359 * v1343));
                float v1387 = (((v1359 == 0.0) || (v1340 == 0.0)) ? 0.0 : (v1359 * v1340));
                float v1399 = mad(v1383, v1370, (-(((v1379 == 0.0) || (v1366 == 0.0)) ? 0.0 : (v1379 * v1366))));
                float v1406 = mad(v1387, v1366, (-(((v1383 == 0.0) || (v1374 == 0.0)) ? 0.0 : (v1383 * v1374))));
                float v1409 = mad(v1379, v1374, (-(((v1387 == 0.0) || (v1370 == 0.0)) ? 0.0 : (v1387 * v1370))));
                float v1412 = rsqrt(mad(v1409, v1409, mad(v1406, v1406, (v1399 * v1399))));
                float v1417 = (((v1399 == 0.0) || (v1412 == 0.0)) ? 0.0 : (v1399 * v1412));
                float v1421 = (((v1406 == 0.0) || (v1412 == 0.0)) ? 0.0 : (v1406 * v1412));
                float v1425 = (((v1409 == 0.0) || (v1412 == 0.0)) ? 0.0 : (v1409 * v1412));
                float v1429 = rsqrt(mad(v1425, v1425, mad(v1421, v1421, (v1417 * v1417))));
                float v1434 = (((v1425 == 0.0) || (v1429 == 0.0)) ? 0.0 : (v1425 * v1429));
                float v1438 = (((v1417 == 0.0) || (v1429 == 0.0)) ? 0.0 : (v1417 * v1429));
                float v1442 = (((v1421 == 0.0) || (v1429 == 0.0)) ? 0.0 : (v1421 * v1429));
                float v1450 = ((0.0 <= v1434) ? 1.0 : (-1.0));
                float v1456 = (((v1450 == 0.0) || (v1442 == 0.0)) ? 0.0 : (v1450 * v1442));
                float v1458 = (1.0 / mad(v1425, v1429, v1450));
                float v1459 = rsqrt(mad(v1434, v1434, mad(v1442, v1442, (v1438 * v1438))));
                float v1464 = (((v1438 == 0.0) || (v1458 == 0.0)) ? 0.0 : (v1438 * v1458));
                float v1468 = sqrt(max(0.0001, mad((-v1346), v1346, mad((-v1344), v1344, 1.0))));
                float v1472 = (((v1464 == 0.0) || (v1442 == 0.0)) ? 0.0 : (v1464 * v1442));
                float v1474 = mad(v1464, v1438, (-v1450));
                float v1475 = mad((((v1458 == 0.0) || (v1442 == 0.0)) ? 0.0 : (v1458 * v1442)), v1456, (-1.0));
                float v1486 = (((v1450 == 0.0) || (v1472 == 0.0)) ? 0.0 : (v1450 * v1472));
                float v1493 = rsqrt(mad(v1438, v1438, mad(v1472, v1472, (v1474 * v1474))));
                float v1494 = rsqrt(mad(v1456, v1456, mad(v1475, v1475, (v1486 * v1486))));
                float v1499 = (((v1493 == 0.0) || (v1474 == 0.0)) ? 0.0 : (v1493 * v1474));
                float v1502 = (((v1493 == 0.0) || (v1472 == 0.0)) ? 0.0 : (v1493 * v1472));
                float v1505 = (((v1493 == 0.0) || (v1438 == 0.0)) ? 0.0 : (v1493 * v1438));
                float v1511 = (((1.0 < v1361) || (1.0 > v1361)) ? (v1351 * v1344) : v1344);
                float v1529 = (((1.0 < v1361) || (1.0 > v1361)) ? (v1351 * v1346) : v1346);
                float v1530 = mad((((v1494 == 0.0) || (v1486 == 0.0)) ? 0.0 : (v1494 * v1486)), v1529, (((v1499 == 0.0) || (v1511 == 0.0)) ? 0.0 : (v1499 * v1511)));
                float v1535 = mad((((v1475 == 0.0) || (v1494 == 0.0)) ? 0.0 : (v1475 * v1494)), v1529, (((v1502 == 0.0) || (v1511 == 0.0)) ? 0.0 : (v1502 * v1511)));
                float v1540 = mad((((v1459 == 0.0) || (v1438 == 0.0)) ? 0.0 : (v1459 * v1438)), v1468, v1530);
                float v1541 = mad((((v1494 == 0.0) || (v1456 == 0.0)) ? 0.0 : (v1494 * v1456)), v1529, (((v1505 == 0.0) || (v1511 == 0.0)) ? 0.0 : (v1505 * v1511)));
                float v1542 = mad((((v1459 == 0.0) || (v1442 == 0.0)) ? 0.0 : (v1459 * v1442)), v1468, v1535);
                float v1544 = mad((((v1459 == 0.0) || (v1434 == 0.0)) ? 0.0 : (v1459 * v1434)), v1468, v1541);
                float v1547 = rsqrt(mad(v1544, v1544, mad(v1542, v1542, (v1540 * v1540))));
                float v1552 = (((v1540 == 0.0) || (v1547 == 0.0)) ? 0.0 : (v1540 * v1547));
                float v1556 = (((v1542 == 0.0) || (v1547 == 0.0)) ? 0.0 : (v1542 * v1547));
                float v1560 = (((v1544 == 0.0) || (v1547 == 0.0)) ? 0.0 : (v1544 * v1547));
                float v1564 = rsqrt(mad(v1560, v1560, mad(v1556, v1556, (v1552 * v1552))));
                float v1569 = (((v1564 == 0.0) || (v1552 == 0.0)) ? 0.0 : (v1564 * v1552));
                float v1573 = (((v1564 == 0.0) || (v1556 == 0.0)) ? 0.0 : (v1564 * v1556));
                float v1577 = (((v1564 == 0.0) || (v1560 == 0.0)) ? 0.0 : (v1564 * v1560));
                float v1581 = rsqrt(mad(v1577, v1577, mad(v1573, v1573, (v1569 * v1569))));
                p1596 = (((v1581 == 0.0) || (v1573 == 0.0)) ? 0.0 : (v1581 * v1573));
                p1597 = (((v1581 == 0.0) || (v1569 == 0.0)) ? 0.0 : (v1581 * v1569));
                p1598 = (((v1581 == 0.0) || (v1577 == 0.0)) ? 0.0 : (v1581 * v1577));
                p1599 = 0x3f000000u;
              }
              else
              {
                p1596 = v803;
                p1597 = v804;
                p1598 = v805;
                p1599 = 0u;
              }
            }
            else
            {
              p1596 = v803;
              p1597 = v804;
              p1598 = v805;
              p1599 = 0u;
            }
            p1602 = p1596;
            p1603 = p1597;
            p1604 = p1598;
            p1605 = p1599;
            p1606 = p493;
            p1607 = p494;
            p1608 = p495;
            p1609 = v1233;
            p1610 = v1256.x;
          }
          p1612 = p1602;
          p1613 = p1603;
          p1614 = p1604;
          p1615 = p1606;
          p1616 = p1607;
          p1617 = p1608;
          p1618 = p1605;
          p1619 = p1609;
          p1620 = p1610;
        }
        else
        {
          p1612 = v803;
          p1613 = v804;
          p1614 = v805;
          p1615 = p493;
          p1616 = p494;
          p1617 = p495;
          p1618 = asuint(v1054);
          p1619 = v549;
          p1620 = v925;
        }
        if ((v893 < v1054))
        {
          p1739 = p1612;
          p1740 = p1613;
          p1741 = p1614;
          p1742 = p1615;
          p1743 = p1616;
          p1744 = p1617;
          p1745 = p1618;
        }
        else
        {
          uint v1622 = (9344u & p786);
          if ((0u == v1622))
          {
            float4 v1627 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (416u + v510));
            float v1635 = f16tof32((asuint(p825) >> 16u));
            float v1640 = mad(0.0721, asfloat(p1615), mad(0.2125, asfloat(p1617), ((asfloat(p1616) == 0.0) ? 0.0 : (0.7154 * asfloat(p1616)))));
            float v1645 = (-f16tof32(asuint(p826)));
            float v1649 = (p1620 + v1645);
            float v1650 = (1.0 / (f16tof32((asuint(p826) >> 16u)) + v1645));
            float v1657 = asfloat((isinf(v1650) ? (0x7fffffffu & asuint(v1650)) : asuint(v1650)));
            float v1664 = mad(saturate((((v1657 == 0.0) || (v1649 == 0.0)) ? 0.0 : (v1657 * v1649))), mad(mad(v1640, (v1627.x - v1627.y), (v1627.y + (-v1635))), v893, (v1635 + (-1.0))), 1.0);
            p1682 = asuint((((v1664 == 0.0) || (asfloat(p1615) == 0.0)) ? 0.0 : (v1664 * asfloat(p1615))));
            p1683 = asuint((((v1664 == 0.0) || (asfloat(p1616) == 0.0)) ? 0.0 : (v1664 * asfloat(p1616))));
            p1684 = asuint((((v1664 == 0.0) || (asfloat(p1617) == 0.0)) ? 0.0 : (v1664 * asfloat(p1617))));
            p1685 = asuint(v1664);
          }
          else
          {
            p1682 = p1615;
            p1683 = p1616;
            p1684 = p1617;
            p1685 = v1622;
          }
          if ((0u == v876))
          {
            float4 v1690 = Fload2(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (424u + v510));
            float4 v1694 = Fload1(H_Raw(min((v500 ? 0x9423fu : Uload1(t252, (v43 + 88u)).x), 0xf423fu)), (448u + v510));
            float v1701 = (-f16tof32(asuint(v1694.x)));
            float v1704 = (1.0 / (f16tof32((asuint(v1694.x) >> 16u)) + v1701));
            float v1709 = (p1620 + v1701);
            float v1710 = asfloat((isinf(v1704) ? (0x7fffffffu & asuint(v1704)) : asuint(v1704)));
            float v1717 = (saturate((((v1710 == 0.0) || (v1709 == 0.0)) ? 0.0 : (v1710 * v1709))) * mad((v1690.y - v1690.x), v893, v1690.x));
            float v1718 = saturate(v1717);
            p1727 = asuint(max(0.0, (((p1619 == 0.0) || (v1718 == 0.0)) ? 0.0 : (p1619 * v1718))));
          }
          else
          {
            p1727 = p1685;
          }
          p1739 = p1612;
          p1740 = p1613;
          p1741 = p1614;
          p1742 = p1682;
          p1743 = p1683;
          p1744 = p1684;
          p1745 = asuint(((0u == v876) ? asfloat(p1727) : (((p1619 == 0.0) || (v576 == 0.0)) ? 0.0 : (p1619 * v576))));
        }
      }
    }
    else
    {
      p1739 = v803;
      p1740 = v804;
      p1741 = v805;
      p1742 = p493;
      p1743 = p494;
      p1744 = p495;
      p1745 = 0u;
    }
    p1748 = p1739;
    p1749 = p1740;
    p1750 = p1741;
    p1751 = p1742;
    p1752 = p1743;
    p1753 = p1744;
    p1754 = p1745;
  }
  uint v1757 = (((0u != p496) || (0.02 < v576)) ? 1u : 0u);
  if (v426)
  {
    p2390 = p712;
    p2391 = v576;
    p2392 = v380.x;
    p2393 = p713;
    p2394 = p714;
    p2395 = v267;
    p2396 = p1751;
    p2397 = p1752;
    p2398 = p1753;
    p2399 = p1754;
    p2400 = v211;
    p2401 = 0.0;
    p2402 = 0u;
    p2403 = v1757;
    p2404 = v420;
    p2405 = v421;
    p2406 = v423;
  }
  else
  {
    bool v1764 = (!(0.0 < asfloat(p787)) || (4u != v211));
    uint v1766 = (v1764 ? (v267 | v211) : v211);
    // The layer's constants and its noise first: they say for most pixels that the layer cannot reach them, and then its
    // nine depths, the plane through them and the blend are left out.
    Layer layer = (Layer)0;
    bool shows = (v1764 && (((0u != v1766) || (0u == v268)) ? v1764 : ((2u == v211) && v1764)));
    if (shows)
    {
      uint wind = Uload1(t252, (v43 + 64u)).x;
      bool in_heap = ((int)wind < (int)0u);
      shows = layer_may(H_Raw(min((v47 ? 0x9423fu : Uload1(t252, (v43 + 96u)).x), 0xf423fu)), v57, H_Raw(min((in_heap ? 0x9423fu : wind), 0xf423fu)),
        in_heap ? (wind << 4u) : t253.Load(min(wind, 0x1fffffu) << 2u), min(Uload1(t252, (v43 + 548u)).x, 0xf423fu),
        float3(v235, v238, v229), saturate(mad(v423, v208, mad(v420, v206, (v421 * v207)))), (-0.08) + max(max(p714, p713), p712), mad(0.0721, asfloat(p1751), mad(0.2125, asfloat(p1753), ((asfloat(p1752) == 0.0) ? 0.0 : (0.7154 * asfloat(p1752))))), layer);
    }
    if (shows)
    {
      float v1775 = (p132 + (-1.0));
      float v1776 = (p133 + (-1.0));
      float v1777 = (float)(int)v13;
      float v1778 = (float)(int)((uint)(-2) + v12);
      float v1779 = (float)(int)v12;
      float v1789 = (float)(int)(2u + v13);
      uint v1790 = (uint)max(min(v1777, 0.0), min(max(v1777, 0.0), v1776));
      float4 v1798 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v1778, 0.0), min(max(v1778, 0.0), v1775)), v1790, 0u));
      float4 v1801 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3(v12, v13, 0u));
      float v1803 = (float)(int)((uint)(-1) + v12);
      float4 v1809 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v1803, 0.0), min(max(v1803, 0.0), v1775)), v1790, 0u));
      float v1812 = (float)(int)(1u + v12);
      float4 v1818 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v1812, 0.0), min(max(v1812, 0.0), v1775)), v1790, 0u));
      float v1821 = (float)(int)(2u + v12);
      uint v1831 = (uint)max(min(v1779, 0.0), min(max(v1779, 0.0), v1775));
      float4 v1832 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v1821, 0.0), min(max(v1821, 0.0), v1775)), v1790, 0u));
      float v1835 = (float)(int)((uint)(-2) + v13);
      float4 v1841 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3(v1831, (uint)max(min(v1835, 0.0), min(max(v1835, 0.0), v1776)), 0u));
      float v1844 = (float)(int)((uint)(-1) + v13);
      float4 v1850 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3(v1831, (uint)max(min(v1844, 0.0), min(max(v1844, 0.0), v1776)), 0u));
      float v1853 = (float)(int)(1u + v13);
      float4 v1864 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3(v1831, (uint)max(min(v1853, 0.0), min(max(v1853, 0.0), v1776)), 0u));
      float4 v1866 = H_2D(min(Uload1(t252, (v43 + 440u)).x, 0xf423fu)).Load(uint3(v1831, (uint)max(min(v1789, 0.0), min(max(v1789, 0.0), v1776)), 0u));
      uint v1888 = (0x7fffffffu & asuint((((v1841.x * v1850.x) * (1.0 / mad(v1841.x, 2.0, (-v1850.x)))) + (-v1801.x))));
      uint v1898 = (0x7fffffffu & asuint((((v1864.x * v1866.x) * (1.0 / mad(v1866.x, 2.0, (-v1864.x)))) + (-v1801.x))));
      float v1902 = mad(mad((v1777 + 0.5), (-2.0), 0.0), p135, 1.0);
      float v1903 = (1.0 / (v189 - v1801.x));
      float v1904 = mad(((v1779 + 0.5) * 2.0), p134, (-1.0));
      float v1905 = (p139 * v1902);
      float v1906 = (p142 * v1902);
      float v1907 = (p130 * v1902);
      float v1908 = (p138 * v1904);
      float v1910 = (p141 * v1904);
      float v1915 = (((p136 == 0.0) || (v1903 == 0.0)) ? 0.0 : (p136 * v1903));
      float v1916 = (p140 + mad(p138, v1904, v1905));
      float v1922 = (((v1915 == 0.0) || (v1916 == 0.0)) ? 0.0 : (v1915 * v1916));
      float v1923 = (p143 + mad(p141, v1904, v1906));
      float v1924 = (p129 * v1904);
      float v1929 = (((v1915 == 0.0) || (v1923 == 0.0)) ? 0.0 : (v1915 * v1923));
      float v1930 = (p131 + mad(p129, v1904, v1907));
      float v1934 = (((v1915 == 0.0) || (v1930 == 0.0)) ? 0.0 : (v1915 * v1930));
      bool v1937 = (abs((((v1798.x * v1809.x) * (1.0 / mad(v1798.x, 2.0, (-v1809.x)))) + (-v1801.x))) < abs((((v1818.x * v1832.x) * (1.0 / mad(v1832.x, 2.0, (-v1818.x)))) + (-v1801.x))));
      if (v1937)
      {
        float v1943 = (1.0 / (v189 - v1809.x));
        float v1944 = mad(((v1803 + 0.5) * 2.0), p134, (-1.0));
        float v1945 = mad(p129, v1944, v1907);
        float v1947 = mad(p138, v1944, v1905);
        float v1948 = mad(p141, v1944, v1906);
        float v1955 = (-(((p136 == 0.0) || (v1943 == 0.0)) ? 0.0 : (p136 * v1943)));
        p1960 = mad((p140 + v1947), v1955, v1922);
        p1961 = mad((p143 + v1948), v1955, v1929);
        p1962 = mad((p131 + v1945), v1955, v1934);
        p1963 = v1947;
        p1964 = v1948;
        p1965 = v1945;
      }
      else
      {
        p1960 = v1812;
        p1961 = v1803;
        p1962 = v1818.x;
        p1963 = v1905;
        p1964 = v1906;
        p1965 = v1907;
      }
      if (v1937)
      {
        p1990 = p1960;
        p1991 = p1961;
        p1992 = p1962;
      }
      else
      {
        float v1970 = (1.0 / (v189 - p1962));
        float v1971 = mad(((p1960 + 0.5) * 2.0), p134, (-1.0));
        float v1979 = (((p136 == 0.0) || (v1970 == 0.0)) ? 0.0 : (p136 * v1970));
        p1990 = mad(v1979, (p140 + mad(p138, v1971, p1963)), (-v1922));
        p1991 = mad(v1979, (p143 + mad(p141, v1971, p1964)), (-v1929));
        p1992 = mad(v1979, (p131 + mad(p129, v1971, p1965)), (-v1934));
      }
      if ((asfloat(v1888) < asfloat(v1898)))
      {
        float v2001 = (1.0 / (v189 - v1850.x));
        float v2002 = mad(((-2.0) * (0.5 + v1844)), p135, 1.0);
        float v2003 = mad(p130, v2002, v1924);
        float v2004 = mad(p142, v2002, v1910);
        float v2005 = mad(p139, v2002, v1908);
        float v2009 = (((p136 == 0.0) || (v2001 == 0.0)) ? 0.0 : (p136 * v2001));
        float v2010 = (p131 + v2003);
        float v2012 = (p140 + v2005);
        p2018 = v2009;
        p2019 = mad((-v2009), v2012, v1922);
        p2020 = mad((-v2009), v2010, v1934);
        p2021 = mad((-v2009), (p143 + v2004), v1929);
        p2022 = v2012;
        p2023 = v2010;
        p2024 = v2003;
        p2025 = v2004;
        p2026 = v2005;
      }
      else
      {
        p2018 = v189;
        p2019 = v1922;
        p2020 = v1934;
        p2021 = v1929;
        p2022 = v1853;
        p2023 = v1864.x;
        p2024 = v1924;
        p2025 = v1910;
        p2026 = v1908;
      }
      if ((asfloat(v1888) < asfloat(v1898)))
      {
        p2051 = p2019;
        p2052 = p2020;
        p2053 = p2021;
      }
      else
      {
        float v2031 = (1.0 / (p2018 - p2023));
        float v2032 = mad(((-2.0) * (0.5 + p2022)), p135, 1.0);
        float v2039 = (((p136 == 0.0) || (v2031 == 0.0)) ? 0.0 : (p136 * v2031));
        p2051 = mad(v2039, (p140 + mad(p139, v2032, p2026)), (-p2019));
        p2052 = mad(v2039, (p131 + mad(p130, v2032, p2024)), (-p2020));
        p2053 = mad(v2039, (p143 + mad(p142, v2032, p2025)), (-p2021));
      }
      float v2061 = mad(0.0721, asfloat(p1751), mad(0.2125, asfloat(p1753), ((asfloat(p1752) == 0.0) ? 0.0 : (0.7154 * asfloat(p1752)))));
      p2139 = layer.a.x;
      p2140 = layer.a.y;
      p2141 = layer.a.w;
      p2142 = layer.b.x;
      p2143 = layer.b.y;
      p2144 = layer.up;
      p2145 = layer.k.x;
      p2146 = layer.k.y;
      p2147 = layer.k.z;
      p2148 = layer.k.w;
      p2149 = layer.q.x;
      p2150 = layer.q.y;
      p2151 = layer.q.z;
      p2152 = layer.q.w;
      p2153 = layer.o.x;
      p2154 = layer.o.y;
      float v2162 = mad((p2143 - p2142), saturate((((p2141 == 0.0) || (v229 == 0.0)) ? 0.0 : (p2141 * v229))), p2142);
      float v2168 = mad((-(p2144 * (p2140 * v2162))), p2152, v238);
      float v2170 = mad((-(p2144 * (p2139 * v2162))), p2152, v235);
      float v2186 = mad(p2052, p1991, (-(((p2053 == 0.0) || (p1992 == 0.0)) ? 0.0 : (p2053 * p1992))));
      float4 v2195 = layer.noise;
      float v2203 = mad(p2051, p1992, (-(((p2052 == 0.0) || (p1990 == 0.0)) ? 0.0 : (p2052 * p1990))));
      float v2211 = mad(p2053, p1990, (-(((p2051 == 0.0) || (p1991 == 0.0)) ? 0.0 : (p2051 * p1991))));
      float v2214 = (1.0 / (p2151 - p2150));
      float v2217 = rsqrt(mad(v2211, v2211, mad(v2186, v2186, (v2203 * v2203))));
      float v2226 = (((v2217 == 0.0) || (v2186 == 0.0)) ? 0.0 : (v2217 * v2186));
      float v2232 = (((v2217 == 0.0) || (v2203 == 0.0)) ? 0.0 : (v2217 * v2203));
      float v2236 = (((v2211 == 0.0) || (v2217 == 0.0)) ? 0.0 : (v2211 * v2217));
      float v2237 = (v2061 - p2150);
      float v2241 = asfloat((isinf(v2214) ? (0x7fffffffu & asuint(v2214)) : asuint(v2214)));
      float v2258 = rsqrt(mad(v2236, v2236, mad(v2232, v2232, (v2226 * v2226))));
      float v2261 = (mad((p2149 + (-1.0)), saturate((((v2241 == 0.0) || (v2237 == 0.0)) ? 0.0 : (v2241 * v2237))), 1.0) * mad((1.0 - p2148), saturate((2.7027028 * ((-0.08) + max(max(p714, p713), p712)))), p2148));
      float v2269 = (((v2258 == 0.0) || ((-v2236) == 0.0)) ? 0.0 : (v2258 * (-v2236)));
      float v2278 = (((v2258 == 0.0) || ((-v2232) == 0.0)) ? 0.0 : (v2258 * (-v2232)));
      float v2284 = (((v2258 == 0.0) || ((-v2226) == 0.0)) ? 0.0 : (v2258 * (-v2226)));
      float v2292 = saturate((((p2147 * saturate(mad(p2154, mad(v2195.x, 2.0, (-1.0)), v2261))) * saturate(v2269)) * p2145));
      float v2294 = saturate(mad(v2269, v208, mad(v2284, v206, (((v2278 == 0.0) || (v207 == 0.0)) ? 0.0 : (v2278 * v207)))));
      bool v2299 = (saturate(mad(v423, v208, mad(v420, v206, (((v421 == 0.0) || (v207 == 0.0)) ? 0.0 : (v421 * v207))))) <= saturate((p2146 * v2292)));
      if ((v2299 ? !(v2294 <= v2292) : true))
      {
        p2335 = 0.0;
        p2336 = 0.0;
        p2337 = 0.0;
        p2338 = 0.0;
      }
      else
      {
        float4 v2310 = Fload1(H_Raw(min((v47 ? 0x9423fu : Uload1(t252, (v43 + 96u)).x), 0xf423fu)), (1724u + v57));
        float v2312 = (v2310.x * (v2195.x * v2195.x));
        float v2313 = mad(v2312, (v207 - v2278), v2278);
        float v2314 = mad(v2312, (v206 - v2284), v2284);
        float v2315 = mad(v2312, (v208 - v2269), v2269);
        float v2319 = rsqrt(mad(v2315, v2315, mad(v2314, v2314, (v2313 * v2313))));
        p2335 = ((v2292 < v2294) ? 0.0 : 1.0);
        p2336 = (((v2314 == 0.0) || (v2319 == 0.0)) ? 0.0 : (v2314 * v2319));
        p2337 = (((v2315 == 0.0) || (v2319 == 0.0)) ? 0.0 : (v2315 * v2319));
        p2338 = (((v2313 == 0.0) || (v2319 == 0.0)) ? 0.0 : (v2313 * v2319));
      }
      if ((0.0 < p2335))
      {
        float v2347 = mad(p2335, (p2338 - v421), v421);
        float v2348 = mad(p2335, (p2336 - v420), v420);
        float v2349 = mad(p2335, (p2337 - v423), v423);
        float v2352 = mad((-p2335), asfloat(p1754), asfloat(p1754));
        float v2374 = rsqrt(mad(v2349, v2349, mad(v2348, v2348, (v2347 * v2347))));
        p2390 = mad(p2335, (1.0 - p712), p712);
        p2391 = v2352;
        p2392 = mad(p2335, (1.0 - v380.x), v380.x);
        p2393 = mad(p2335, (1.0 - p713), p713);
        p2394 = mad(p2335, (1.0 - p714), p714);
        p2395 = (((1u == ubfe(1u, 12u, p786)) || (1.0 <= p2335)) ? 0u : v267);
        p2396 = asuint(mad((-p2335), asfloat(p1751), asfloat(p1751)));
        p2397 = asuint(mad((-p2335), asfloat(p1752), asfloat(p1752)));
        p2398 = asuint(mad((-p2335), asfloat(p1753), asfloat(p1753)));
        p2399 = asuint(v2352);
        p2400 = asuint(v2294);
        p2401 = p2335;
        p2402 = 1u;
        p2403 = 1u;
        p2404 = (((v2374 == 0.0) || (v2348 == 0.0)) ? 0.0 : (v2374 * v2348));
        p2405 = (((v2374 == 0.0) || (v2347 == 0.0)) ? 0.0 : (v2374 * v2347));
        p2406 = (((v2374 == 0.0) || (v2349 == 0.0)) ? 0.0 : (v2374 * v2349));
      }
      else
      {
        p2390 = p712;
        p2391 = v576;
        p2392 = v380.x;
        p2393 = p713;
        p2394 = p714;
        p2395 = v267;
        p2396 = p1751;
        p2397 = p1752;
        p2398 = p1753;
        p2399 = p1754;
        p2400 = asuint(v2294);
        p2401 = 0.0;
        p2402 = 0u;
        p2403 = v1757;
        p2404 = v420;
        p2405 = v421;
        p2406 = v423;
      }
    }
    else
    {
      p2390 = p712;
      p2391 = v576;
      p2392 = v380.x;
      p2393 = p713;
      p2394 = p714;
      p2395 = v267;
      p2396 = p1751;
      p2397 = p1752;
      p2398 = p1753;
      p2399 = p1754;
      p2400 = v1766;
      p2401 = 0.0;
      p2402 = 0u;
      p2403 = v1757;
      p2404 = v420;
      p2405 = v421;
      p2406 = v423;
    }
  }
  if ((0u != p2403))
  {
    float v2412 = log2(asfloat(p2398));
    float v2421 = ((0.0031308 < asfloat(p2398)) ? mad(exp2(((v2412 == 0.0) ? 0.0 : (0.41666666 * v2412))), 1.055, (-0.055)) : ((asfloat(p2398) == 0.0) ? 0.0 : (12.92 * asfloat(p2398))));
    float v2424 = log2(asfloat(p2397));
    float v2433 = ((0.0031308 < asfloat(p2397)) ? mad(exp2(((v2424 == 0.0) ? 0.0 : (0.41666666 * v2424))), 1.055, (-0.055)) : ((asfloat(p2397) == 0.0) ? 0.0 : (12.92 * asfloat(p2397))));
    float v2436 = log2(asfloat(p2396));
    float v2445 = ((0.0031308 < asfloat(p2396)) ? mad(exp2(((v2436 == 0.0) ? 0.0 : (0.41666666 * v2436))), 1.055, (-0.055)) : ((asfloat(p2396) == 0.0) ? 0.0 : (12.92 * asfloat(p2396))));
    G_store(min(Uload1(t252, (v21 + 44u)).x, 0xf423fu), uint2(v12, v13), float4(v2421, v2433, v2445, (0.003921569 * (float)(((96u & v266) | (v268 << 7u)) | p2395))));
  }
  else
  {
  }
  if ((0u == p2402))
  {
    uint v2457 = ubfe(1u, 13u, p786);
    if (((1u == v2457) ? !(0.02 < p2391) : true))
    {
      p2469 = v2457;
      p2470 = v423;
      p2471 = v420;
    }
    else
    {
      float4 v2462 = G_load(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13));
      G_store(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13), float4(p2392, v2462.y, v2462.z, v2462.w));
      p2469 = asuint(v2462.y);
      p2470 = v2462.z;
      p2471 = v2462.w;
    }
    p2473 = p2469;
    p2474 = p2470;
    p2475 = p2471;
  }
  else
  {
    p2473 = asuint(v421);
    p2474 = v423;
    p2475 = v420;
  }
  if ((0u == p2402))
  {
    p4063 = p467;
  }
  else
  {
    uint v2480 = (5u & p786);
    float v2483 = (1.0 / ((abs(p2405) + abs(p2404)) + abs(p2406)));
    float4 v2490 = G_load(min(Uload1(t252, (v21 + 48u)).x, 0xf423fu), uint2(v12, v13));
    float v2509 = saturate((((p2406 == 0.0) || ((-v2483) == 0.0)) ? 0.0 : (p2406 * (-v2483))));
    float v2521 = mad(2047.5, mad(p2404, v2483, ((0.0 <= (((p2404 == 0.0) || (v2483 == 0.0)) ? 0.0 : (p2404 * v2483))) ? v2509 : (-v2509))), 2047.5);
    float v2522 = mad(2047.5, mad(p2405, v2483, ((0.0 <= (((p2405 == 0.0) || (v2483 == 0.0)) ? 0.0 : (p2405 * v2483))) ? v2509 : (-v2509))), 2047.5);
    uint v2523 = (uint)v2521;
    uint v2526 = (((uint)v2522 << 12u) | v2523);
    float v2528 = (float)(v2523 & 255u);
    float v2530 = (float)ubfe(8u, 8u, v2526);
    float v2533 = (float)ubfe(8u, 16u, v2526);
    float v2534 = (0.003921569 * v2528);
    uint v2537 = (((uint)v2530 << 8u) | (uint)v2528);
    float v2545 = mad(0.0004884005, (float)(4095u & v2537), (-1.0));
    float v2546 = mad(0.0004884005, (float)ubfe(12u, 12u, (((uint)v2533 << 16u) | v2537)), (-1.0));
    float v2551 = ((1.0 - abs(v2545)) - abs(v2546));
    float v2554 = saturate((-v2551));
    float v2558 = (((0.0 <= v2546) ? (-v2554) : v2554) + v2546);
    float v2560 = (((0.0 <= v2545) ? (-v2554) : v2554) + v2545);
    float v2564 = rsqrt(mad(v2551, v2551, mad(v2560, v2560, (v2558 * v2558))));
    float v2565 = (0.003921569 * v2530);
    float v2566 = (0.003921569 * v2533);
    float v2571 = (((v2560 == 0.0) || (v2564 == 0.0)) ? 0.0 : (v2560 * v2564));
    float v2576 = (((v2558 == 0.0) || (v2564 == 0.0)) ? 0.0 : (v2558 * v2564));
    float v2580 = (((v2564 == 0.0) || (v2551 == 0.0)) ? 0.0 : (v2564 * v2551));
    if ((5u == v2480))
    {
      float v2587 = mad(v2490.z, 2.0, (-1.0));
      float v2588 = mad(v2490.w, 2.0, (-1.0));
      uint v2589 = (uint)mad(3.9843748, v2490.x, 0.003921569);
      float v2591 = ((v2587 + v2588) * 0.5);
      float v2595 = ((v2587 - v2588) * 0.5);
      float v2601 = ((0.0 <= p2474) ? 1.0 : (-1.0));
      float v2608 = (((v2601 == 0.0) || (p2475 == 0.0)) ? 0.0 : (v2601 * p2475));
      float v2609 = (0.70710677 * saturate((4.047619 * mad((-0.2509804), (float)v2589, v2490.x))));
      float v2610 = (1.0 / (v2601 + p2474));
      float v2611 = ((0.0 <= v2580) ? 1.0 : (-1.0));
      float v2617 = (((v2571 == 0.0) || (v2611 == 0.0)) ? 0.0 : (v2571 * v2611));
      float v2626 = (1.0 / (v2611 + v2580));
      float v2637 = (((v2610 == 0.0) || (asfloat(p2473) == 0.0)) ? 0.0 : (v2610 * asfloat(p2473)));
      float v2638 = sqrt(mad((-v2609), v2609, 1.0));
      float v2639 = mad((((v2608 == 0.0) || (p2475 == 0.0)) ? 0.0 : (v2608 * p2475)), v2610, (-1.0));
      float v2641 = ((1.0 - abs(v2591)) - abs(v2595));
      float v2645 = (((v2637 == 0.0) || (p2475 == 0.0)) ? 0.0 : (v2637 * p2475));
      float v2650 = (((v2626 == 0.0) || (v2576 == 0.0)) ? 0.0 : (v2626 * v2576));
      float v2652 = mad(v2637, asfloat(p2473), (-v2601));
      float v2653 = mad((((v2617 == 0.0) || (v2571 == 0.0)) ? 0.0 : (v2617 * v2571)), v2626, (-1.0));
      float v2658 = (((v2650 == 0.0) || (v2571 == 0.0)) ? 0.0 : (v2650 * v2571));
      float v2660 = mad(v2650, v2576, (-v2611));
      float v2661 = rsqrt(mad(v2641, v2641, mad(v2591, v2591, (v2595 * v2595))));
      float v2662 = ((1u == (1u & v2589)) ? v2638 : v2609);
      float v2663 = (v2662 * v2601);
      float v2668 = (((v2658 == 0.0) || (v2611 == 0.0)) ? 0.0 : (v2658 * v2611));
      float v2685 = (((v2661 == 0.0) || (v2641 == 0.0)) ? 0.0 : (v2661 * v2641));
      float v2686 = ((1u == (1u & v2589)) ? v2609 : v2638);
      float v2687 = mad(v2652, v2686, (((v2663 == 0.0) || (v2645 == 0.0)) ? 0.0 : (v2663 * v2645)));
      float v2688 = mad(v2645, v2686, (((v2639 == 0.0) || (v2662 == 0.0)) ? 0.0 : (v2639 * v2662)));
      float v2689 = mad(v2686, asfloat(p2473), (((v2662 == 0.0) || (v2608 == 0.0)) ? 0.0 : (v2662 * v2608)));
      float v2693 = (((v2661 == 0.0) || (v2591 == 0.0)) ? 0.0 : (v2661 * v2591));
      float v2697 = (((v2661 == 0.0) || (v2595 == 0.0)) ? 0.0 : (v2661 * v2595));
      float v2726 = mad(v2689, v2576, mad(v2688, v2658, (((v2687 == 0.0) || (v2660 == 0.0)) ? 0.0 : (v2687 * v2660))));
      float v2727 = mad(v2689, v2617, mad(v2688, v2653, (((v2687 == 0.0) || (v2668 == 0.0)) ? 0.0 : (v2687 * v2668))));
      float v2729 = mad((((v2693 == 0.0) || (v2601 == 0.0)) ? 0.0 : (v2693 * v2601)), v2645, mad(v2652, v2697, (((v2685 == 0.0) || (asfloat(p2473) == 0.0)) ? 0.0 : (v2685 * asfloat(p2473)))));
      float v2730 = mad(v2639, v2693, mad(v2645, v2697, (((v2685 == 0.0) || (p2475 == 0.0)) ? 0.0 : (v2685 * p2475))));
      float v2737 = mad(v2685, p2474, mad(v2693, v2608, (((v2697 == 0.0) || (asfloat(p2473) == 0.0)) ? 0.0 : (v2697 * asfloat(p2473)))));
      float v2753 = mad(v2737, v2617, mad(v2730, v2653, (((v2729 == 0.0) || (v2668 == 0.0)) ? 0.0 : (v2729 * v2668))));
      float v2762 = (0.015873017 * (float)(int)(uint)(int)(63.0 * min(max(((v2726 == 0.0) ? 0.0 : (1.4142135 * v2726)), (-1.0)), 1.0)));
      float v2763 = (0.015873017 * (float)(int)(uint)(int)(63.0 * min(max(((v2727 == 0.0) ? 0.0 : (1.4142135 * v2727)), (-1.0)), 1.0)));
      float v2766 = abs(v2762);
      float v2767 = abs(v2763);
      float v2769 = mad(v2737, v2576, mad(v2730, v2658, (((v2729 == 0.0) || (v2660 == 0.0)) ? 0.0 : (v2729 * v2660))));
      float v2772 = (abs(v2753) + mad(v2737, v2580, mad(v2730, v2571, (((v2729 == 0.0) || (v2576 == 0.0)) ? 0.0 : (v2729 * v2576)))));
      uint v2780 = ((0.0 > (v2763 * v2762)) ? 2u : 0u);
      uint v2784 = (((0.0 > (v2763 * v2762)) ? !(v2766 < v2767) : (v2766 < v2767)) ? 1u : 0u);
      float v2785 = (1.0 / (v2772 + abs(v2769)));
      float v2789 = ((v2769 + v2753) * 0.5);
      float v2791 = (float)(v2784 | ((1u == ubfe(1u, 1u, v2589)) ? ((0.0 > (v2763 * v2762)) ? 0u : 2u) : v2780));
      float v2793 = ((v2753 - v2769) * 0.5);
      p2801 = asuint(v2785);
      p2802 = v2791;
      p2803 = v2793;
      p2804 = v2789;
      p2805 = v2780;
      p2806 = v2784;
      p2807 = asuint(mad(0.2509804, v2791, (0.24705882 * min(v2766, v2767))));
      p2808 = v2763;
      p2809 = asuint(mad(v2789, v2785, 0.5));
      p2810 = asuint(mad(v2793, v2785, 0.5));
      p2811 = asuint(v2769);
    }
    else
    {
      p2801 = p2473;
      p2802 = p2474;
      p2803 = p2475;
      p2804 = v2576;
      p2805 = asuint(v2571);
      p2806 = asuint(v2580);
      p2807 = asuint(v2551);
      p2808 = v2564;
      p2809 = v2480;
      p2810 = p2400;
      p2811 = p2403;
    }
    if ((5u == v2480))
    {
      p4053 = p467;
      p4054 = v2490.y;
      p4055 = p2807;
      p4056 = p2809;
      p4057 = p2810;
    }
    else
    {
      uint v2813 = (12u & p786);
      if ((12u == v2813))
      {
        float v2818 = (0.70710677 * v2490.x);
        uint v2824 = (uint)mad(v2490.y, 1.9921874, 0.003921569);
        float v2825 = ((0.0 <= p2802) ? 1.0 : (-1.0));
        float v2828 = sqrt(mad((-v2818), v2818, 1.0));
        float v2834 = (((v2825 == 0.0) || (p2803 == 0.0)) ? 0.0 : (v2825 * p2803));
        float v2835 = ((0.0 <= asfloat(p2806)) ? 1.0 : (-1.0));
        float v2837 = (1.0 / (v2825 + p2802));
        float v2843 = (1.0 / (v2835 + asfloat(p2806)));
        float v2849 = (((asfloat(p2805) == 0.0) || (v2835 == 0.0)) ? 0.0 : (asfloat(p2805) * v2835));
        float v2856 = (((v2837 == 0.0) || (asfloat(p2801) == 0.0)) ? 0.0 : (v2837 * asfloat(p2801)));
        float v2857 = mad((((v2834 == 0.0) || (p2803 == 0.0)) ? 0.0 : (v2834 * p2803)), v2837, (-1.0));
        float v2858 = ((1u == (1u & v2824)) ? v2828 : v2818);
        float v2859 = (v2858 * v2825);
        float v2865 = (((v2843 == 0.0) || (p2804 == 0.0)) ? 0.0 : (v2843 * p2804));
        float v2869 = (((v2856 == 0.0) || (p2803 == 0.0)) ? 0.0 : (v2856 * p2803));
        float v2884 = (((v2865 == 0.0) || (asfloat(p2805) == 0.0)) ? 0.0 : (v2865 * asfloat(p2805)));
        float v2890 = mad(v2865, p2804, (-v2835));
        float v2891 = ((1u == (1u & v2824)) ? v2818 : v2828);
        float v2892 = mad(v2869, v2891, (((v2857 == 0.0) || (v2858 == 0.0)) ? 0.0 : (v2857 * v2858)));
        float v2893 = mad(mad(v2856, asfloat(p2801), (-v2825)), v2891, (((v2859 == 0.0) || (v2869 == 0.0)) ? 0.0 : (v2859 * v2869)));
        float v2897 = (((v2884 == 0.0) || (v2835 == 0.0)) ? 0.0 : (v2884 * v2835));
        float v2898 = mad((((v2849 == 0.0) || (asfloat(p2805) == 0.0)) ? 0.0 : (v2849 * asfloat(p2805))), v2843, (-1.0));
        float v2912 = mad(v2891, asfloat(p2801), (((v2858 == 0.0) || (v2834 == 0.0)) ? 0.0 : (v2858 * v2834)));
        float v2916 = mad(v2912, p2804, mad(v2892, v2884, (((v2893 == 0.0) || (v2890 == 0.0)) ? 0.0 : (v2893 * v2890))));
        float v2917 = mad(v2912, v2849, mad(v2892, v2898, (((v2893 == 0.0) || (v2897 == 0.0)) ? 0.0 : (v2893 * v2897))));
        float v2936 = mad(saturate((2.007874 * mad((-0.5019608), (float)v2824, v2490.y))), 2.0, (-1.0));
        float v2939 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v2916 == 0.0) ? 0.0 : (1.4142135 * v2916)), (-1.0)), 1.0)));
        float v2941 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v2917 == 0.0) ? 0.0 : (1.4142135 * v2917)), (-1.0)), 1.0)));
        float v2942 = (v2941 * v2939);
        float v2943 = abs(v2939);
        float v2944 = abs(v2941);
        float v2954 = (((0.0 > v2942) ? !(v2943 < v2944) : (v2943 < v2944)) ? 1.0 : 0.0);
        p2957 = asuint(v2939);
        p2958 = v2941;
        p2959 = v2954;
        p2960 = v2942;
        p2961 = asuint(v2898);
        p2962 = asuint(v2912);
        p2963 = asuint(min(v2943, v2944));
        p2964 = mad(0.5019608, v2954, mad(0.24901961, ((0.0 > v2942) ? (-v2936) : v2936), 0.24901961));
        p2965 = v2824;
        p2966 = asuint(v2849);
        p2967 = ((0.0 <= asfloat(p2806)) ? 0x3f800000u : 0xbf800000u);
      }
      else
      {
        p2957 = p2801;
        p2958 = p2802;
        p2959 = p2803;
        p2960 = p2804;
        p2961 = p2805;
        p2962 = p2806;
        p2963 = v2813;
        p2964 = p2808;
        p2965 = p2809;
        p2966 = p2810;
        p2967 = p2811;
      }
      if ((12u == v2813))
      {
        p4046 = p467;
        p4047 = asuint(v2490.z);
        p4048 = asuint(v2490.w);
        p4049 = p2963;
        p4050 = p2964;
      }
      else
      {
        uint v2969 = (4u & p786);
        if ((0u == v2969))
        {
          uint v2973 = (32832u & p786);
          if ((32832u == v2973))
          {
            float v2982 = ((0.0 <= asfloat(p2962)) ? 1.0 : (-1.0));
            uint v2984 = (uint)mad(asfloat(p467), 7.9687495, 0.003921569);
            float v2985 = (1.0 / (v2982 + asfloat(p2962)));
            float v2994 = (((v2985 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v2985 * p2960));
            float v3003 = (((v2994 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v2994 * asfloat(p2961)));
            float v3005 = mad(v2994, p2960, (-v2982));
            float v3012 = (((v3003 == 0.0) || (v2982 == 0.0)) ? 0.0 : (v3003 * v2982));
            float v3015 = (((asfloat(p2961) == 0.0) || (v2982 == 0.0)) ? 0.0 : (asfloat(p2961) * v2982));
            float v3016 = (0.70710677 * saturate((8.225806 * mad((-0.1254902), (float)v2984, asfloat(p467)))));
            float v3019 = sqrt(mad((-v3016), v3016, 1.0));
            float v3021 = ((1u == (1u & v2984)) ? v3016 : v3019);
            float v3023 = ((1u == ubfe(1u, 1u, v2984)) ? (-v3021) : v3021);
            float v3024 = ((1u == (1u & v2984)) ? v3019 : v3016);
            float v3026 = ((1u == ubfe(1u, 2u, v2984)) ? (-v3024) : v3024);
            float v3027 = ((0.0 <= p2958) ? 1.0 : (-1.0));
            float v3033 = (((v3027 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3027 * p2959));
            float v3034 = (1.0 / (v3027 + p2958));
            float v3044 = mad(v3023, asfloat(p2957), (((v3026 == 0.0) || (v3033 == 0.0)) ? 0.0 : (v3026 * v3033)));
            float v3049 = (((v3034 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3034 * asfloat(p2957)));
            float v3050 = mad((((v3033 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3033 * p2959)), v3034, (-1.0));
            float v3053 = (v3026 * v3027);
            float v3057 = (((v3049 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3049 * p2959));
            float v3067 = mad(v3057, v3023, (((v3050 == 0.0) || (v3026 == 0.0)) ? 0.0 : (v3050 * v3026)));
            float v3068 = mad(mad(v3049, asfloat(p2957), (-v3027)), v3023, (((v3053 == 0.0) || (v3057 == 0.0)) ? 0.0 : (v3053 * v3057)));
            float v3084 = mad(v3044, p2960, mad(v3067, v3003, (((v3068 == 0.0) || (v3005 == 0.0)) ? 0.0 : (v3068 * v3005))));
            float v3085 = mad(v3067, mad((((v3015 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3015 * asfloat(p2961))), v2985, (-1.0)), (((v3068 == 0.0) || (v3012 == 0.0)) ? 0.0 : (v3068 * v3012)));
            float v3089 = mad(v3044, v3015, v3085);
            float v3102 = (0.032258064 * (float)(int)(uint)(int)(31.0 * min(max(((v3084 == 0.0) ? 0.0 : (1.4142135 * v3084)), (-1.0)), 1.0)));
            float v3105 = (0.032258064 * (float)(int)(uint)(int)(31.0 * min(max(((v3089 == 0.0) ? 0.0 : (1.4142135 * v3089)), (-1.0)), 1.0)));
            float v3107 = abs(v3102);
            float v3108 = abs(v3105);
            float v3118 = mad(0.1254902, (float)((((0.0 > v3102) ? 2u : 0u) | ((v3107 < v3108) ? 1u : 0u)) | ((0.0 > v3105) ? 4u : 0u)), (0.12156863 * min(v3107, v3108)));
            p3121 = asuint(v2490.x);
            p3122 = v2490.y;
            p3123 = asuint(v2490.z);
            p3124 = asuint(v2490.w);
            p3125 = asuint(v3118);
          }
          else
          {
            p3121 = v2973;
            p3122 = p2964;
            p3123 = p2965;
            p3124 = p2966;
            p3125 = p2967;
          }
          if ((32832u == v2973))
          {
            p3880 = p2957;
            p3881 = p2958;
            p3882 = p2959;
            p3883 = p2960;
            p3884 = p2961;
            p3885 = p2962;
            p3886 = p3121;
            p3887 = p3122;
            p3888 = p3123;
            p3889 = p3124;
            p3890 = p3125;
          }
          else
          {
            uint v3127 = (0x10001u & p786);
            if ((0x10001u == v3127))
            {
              float v3131 = mad(v2490.z, 2.0, (-1.0));
              float v3132 = mad(v2490.w, 2.0, (-1.0));
              float v3135 = ((v3131 + v3132) * 0.5);
              float v3137 = ((v3131 - v3132) * 0.5);
              float v3142 = ((1.0 - abs(v3135)) - abs(v3137));
              float v3145 = rsqrt(mad(v3142, v3142, mad(v3135, v3135, (v3137 * v3137))));
              float v3150 = (((v3145 == 0.0) || (v3142 == 0.0)) ? 0.0 : (v3145 * v3142));
              float v3154 = (((v3145 == 0.0) || (v3135 == 0.0)) ? 0.0 : (v3145 * v3135));
              float v3158 = (((v3145 == 0.0) || (v3137 == 0.0)) ? 0.0 : (v3145 * v3137));
              float v3167 = ((0.0 <= p2958) ? 1.0 : (-1.0));
              float v3173 = (((v3167 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3167 * p2959));
              float v3174 = (1.0 / (v3167 + p2958));
              float v3182 = (((v3174 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3174 * asfloat(p2957)));
              float v3191 = (((v3182 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3182 * p2959));
              float v3202 = mad(mad(v3182, asfloat(p2957), (-v3167)), v3158, (((v3150 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3150 * asfloat(p2957))));
              float v3203 = mad(v3150, p2958, mad(v3154, v3173, (((v3158 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3158 * asfloat(p2957)))));
              float v3205 = mad((((v3154 == 0.0) || (v3167 == 0.0)) ? 0.0 : (v3154 * v3167)), v3191, v3202);
              float v3206 = mad(mad((((v3173 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3173 * p2959)), v3174, (-1.0)), v3154, mad(v3191, v3158, (((v3150 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3150 * p2959))));
              float v3207 = ((0.0 <= asfloat(p2962)) ? 1.0 : (-1.0));
              float v3214 = (((asfloat(p2961) == 0.0) || (v3207 == 0.0)) ? 0.0 : (asfloat(p2961) * v3207));
              float v3215 = (1.0 / (v3207 + asfloat(p2962)));
              float v3224 = (((v3215 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3215 * p2960));
              float v3229 = (((v3224 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3224 * asfloat(p2961)));
              float v3233 = (((v3229 == 0.0) || (v3207 == 0.0)) ? 0.0 : (v3229 * v3207));
              float v3235 = mad(v3224, p2960, (-v3207));
              float v3245 = mad(v3206, mad((((v3214 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3214 * asfloat(p2961))), v3215, (-1.0)), (((v3205 == 0.0) || (v3233 == 0.0)) ? 0.0 : (v3205 * v3233)));
              float v3250 = mad(v3203, v3214, v3245);
              float v3252 = mad(v3203, p2960, mad(v3206, v3229, (((v3205 == 0.0) || (v3235 == 0.0)) ? 0.0 : (v3205 * v3235))));
              float v3253 = mad(v3203, asfloat(p2962), mad(v3206, asfloat(p2961), (((v3205 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3205 * p2960))));
              float v3262 = (1.0 / ((abs(v3250) + v3253) + abs(v3252)));
              p3268 = asuint(v2490.x);
              p3269 = v2490.y;
              p3270 = asuint(mad(((v3252 + v3250) * 0.5), v3262, 0.5));
              p3271 = asuint(mad(((v3250 - v3252) * 0.5), v3262, 0.5));
            }
            else
            {
              p3268 = v3127;
              p3269 = p3122;
              p3270 = p3123;
              p3271 = p3124;
            }
            if ((0x10001u == v3127))
            {
              p3868 = p2957;
              p3869 = p2958;
              p3870 = p2959;
              p3871 = p2960;
              p3872 = p2961;
              p3873 = p2962;
              p3874 = p3268;
              p3875 = p3269;
              p3876 = p3270;
              p3877 = p3271;
            }
            else
            {
              uint v3273 = (32768u & p786);
              if ((0u == v3273))
              {
                uint v3277 = (128u & p786);
                if ((0u == v3277))
                {
                  if ((3u == (3u & p786)))
                  {
                    float v3285 = mad(v2490.z, 2.0, (-1.0));
                    float v3286 = mad(v2490.w, 2.0, (-1.0));
                    float v3289 = ((v3285 + v3286) * 0.5);
                    float v3291 = ((v3285 - v3286) * 0.5);
                    float v3297 = ((0.0 <= p2958) ? 1.0 : (-1.0));
                    float v3303 = (((v3297 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3297 * p2959));
                    float v3305 = ((1.0 - abs(v3289)) - abs(v3291));
                    float v3307 = (1.0 / (v3297 + p2958));
                    float v3308 = ((0.0 <= asfloat(p2962)) ? 1.0 : (-1.0));
                    float v3315 = (((asfloat(p2961) == 0.0) || (v3308 == 0.0)) ? 0.0 : (asfloat(p2961) * v3308));
                    float v3321 = (1.0 / (v3308 + asfloat(p2962)));
                    float v3331 = (((v3307 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3307 * asfloat(p2957)));
                    float v3332 = rsqrt(mad(v3305, v3305, mad(v3289, v3289, (v3291 * v3291))));
                    float v3340 = (((v3321 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3321 * p2960));
                    float v3344 = (((v3331 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3331 * p2959));
                    float v3349 = (((v3332 == 0.0) || (v3305 == 0.0)) ? 0.0 : (v3332 * v3305));
                    float v3353 = (((v3332 == 0.0) || (v3289 == 0.0)) ? 0.0 : (v3332 * v3289));
                    float v3357 = (((v3332 == 0.0) || (v3291 == 0.0)) ? 0.0 : (v3332 * v3291));
                    float v3361 = (((v3340 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3340 * asfloat(p2961)));
                    float v3376 = (((v3361 == 0.0) || (v3308 == 0.0)) ? 0.0 : (v3361 * v3308));
                    float v3377 = mad(mad(v3331, asfloat(p2957), (-v3297)), v3357, (((v3349 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3349 * asfloat(p2957))));
                    float v3384 = mad((((v3353 == 0.0) || (v3297 == 0.0)) ? 0.0 : (v3353 * v3297)), v3344, v3377);
                    float v3387 = mad(v3340, p2960, (-v3308));
                    float v3388 = mad(mad((((v3303 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3303 * p2959)), v3307, (-1.0)), v3353, mad(v3344, v3357, (((v3349 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3349 * p2959))));
                    float v3397 = mad(v3349, p2958, mad(v3353, v3303, (((v3357 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3357 * asfloat(p2957)))));
                    float v3402 = mad(v3388, mad((((v3315 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3315 * asfloat(p2961))), v3321, (-1.0)), (((v3384 == 0.0) || (v3376 == 0.0)) ? 0.0 : (v3384 * v3376)));
                    float v3405 = mad(v3397, v3315, v3402);
                    float v3406 = mad(v3397, asfloat(p2962), mad(v3388, asfloat(p2961), (((v3384 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3384 * p2960))));
                    float v3407 = mad(v3397, p2960, mad(v3388, v3361, (((v3384 == 0.0) || (v3387 == 0.0)) ? 0.0 : (v3384 * v3387))));
                    float v3416 = (1.0 / ((abs(v3405) + v3406) + abs(v3407)));
                    p3422 = asuint(mad(((v3407 + v3405) * 0.5), v3416, 0.5));
                    p3423 = asuint(mad(((v3405 - v3407) * 0.5), v3416, 0.5));
                  }
                  else
                  {
                    p3422 = p3270;
                    p3423 = p3271;
                  }
                  if ((3u == (3u & p786)))
                  {
                    p3567 = p3422;
                    p3568 = p3423;
                  }
                  else
                  {
                    if ((4097u == (4097u & p786)))
                    {
                      float v3429 = mad(v2490.z, 2.0, (-1.0));
                      float v3430 = mad(v2490.w, 2.0, (-1.0));
                      float v3433 = ((v3429 + v3430) * 0.5);
                      float v3435 = ((v3429 - v3430) * 0.5);
                      float v3441 = ((0.0 <= p2958) ? 1.0 : (-1.0));
                      float v3447 = (((v3441 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3441 * p2959));
                      float v3449 = ((1.0 - abs(v3433)) - abs(v3435));
                      float v3451 = (1.0 / (v3441 + p2958));
                      float v3452 = ((0.0 <= asfloat(p2962)) ? 1.0 : (-1.0));
                      float v3459 = (((asfloat(p2961) == 0.0) || (v3452 == 0.0)) ? 0.0 : (asfloat(p2961) * v3452));
                      float v3465 = (1.0 / (v3452 + asfloat(p2962)));
                      float v3475 = (((v3451 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3451 * asfloat(p2957)));
                      float v3476 = rsqrt(mad(v3449, v3449, mad(v3433, v3433, (v3435 * v3435))));
                      float v3484 = (((v3465 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3465 * p2960));
                      float v3488 = (((v3475 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3475 * p2959));
                      float v3493 = (((v3476 == 0.0) || (v3449 == 0.0)) ? 0.0 : (v3476 * v3449));
                      float v3497 = (((v3476 == 0.0) || (v3433 == 0.0)) ? 0.0 : (v3476 * v3433));
                      float v3501 = (((v3476 == 0.0) || (v3435 == 0.0)) ? 0.0 : (v3476 * v3435));
                      float v3505 = (((v3484 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3484 * asfloat(p2961)));
                      float v3520 = (((v3505 == 0.0) || (v3452 == 0.0)) ? 0.0 : (v3505 * v3452));
                      float v3521 = mad(mad(v3475, asfloat(p2957), (-v3441)), v3501, (((v3493 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3493 * asfloat(p2957))));
                      float v3528 = mad((((v3497 == 0.0) || (v3441 == 0.0)) ? 0.0 : (v3497 * v3441)), v3488, v3521);
                      float v3531 = mad(v3484, p2960, (-v3452));
                      float v3532 = mad(mad((((v3447 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3447 * p2959)), v3451, (-1.0)), v3497, mad(v3488, v3501, (((v3493 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3493 * p2959))));
                      float v3541 = mad(v3493, p2958, mad(v3497, v3447, (((v3501 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3501 * asfloat(p2957)))));
                      float v3546 = mad(v3532, mad((((v3459 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3459 * asfloat(p2961))), v3465, (-1.0)), (((v3528 == 0.0) || (v3520 == 0.0)) ? 0.0 : (v3528 * v3520)));
                      float v3549 = mad(v3541, v3459, v3546);
                      float v3550 = mad(v3541, asfloat(p2962), mad(v3532, asfloat(p2961), (((v3528 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3528 * p2960))));
                      float v3551 = mad(v3541, p2960, mad(v3532, v3505, (((v3528 == 0.0) || (v3531 == 0.0)) ? 0.0 : (v3528 * v3531))));
                      float v3560 = (1.0 / ((abs(v3549) + v3550) + abs(v3551)));
                      p3567 = asuint(mad(((v3551 + v3549) * 0.5), v3560, 0.5));
                      p3568 = asuint(mad(((v3549 - v3551) * 0.5), v3560, 0.5));
                    }
                    else
                    {
                      p3567 = asuint(v2490.z);
                      p3568 = asuint(v2490.w);
                    }
                  }
                  p3570 = asuint(v2490.x);
                  p3571 = v2490.y;
                  p3572 = p3567;
                  p3573 = p3568;
                }
                else
                {
                  p3570 = v3277;
                  p3571 = p3269;
                  p3572 = p3270;
                  p3573 = p3271;
                }
                if ((0u == v3277))
                {
                  p3725 = p3570;
                  p3726 = p3571;
                  p3727 = p3572;
                  p3728 = p3573;
                }
                else
                {
                  float v3576 = (0.70710677 * v2490.x);
                  uint v3577 = (uint)(255.0 * v2490.y);
                  float v3581 = sqrt(saturate(mad((-v3576), v3576, 1.0)));
                  float v3594 = ((1u == ubfe(1u, 4u, v3577)) ? v3581 : v3576);
                  float v3596 = ((1u == ubfe(1u, 5u, v3577)) ? (-v3594) : v3594);
                  float v3598 = ((1u == ubfe(1u, 4u, v3577)) ? v3576 : v3581);
                  float v3600 = ((1u == ubfe(1u, 6u, v3577)) ? (-v3598) : v3598);
                  float v3604 = ((0.0 <= p2958) ? 1.0 : (-1.0));
                  float v3610 = (((v3604 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3604 * p2959));
                  float v3611 = (1.0 / (v3604 + p2958));
                  float v3621 = (((v3611 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3611 * asfloat(p2957)));
                  float v3622 = mad((((v3610 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3610 * p2959)), v3611, (-1.0));
                  float v3626 = (((v3621 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3621 * p2959));
                  float v3629 = (v3596 * v3604);
                  float v3643 = mad(v3626, v3600, (((v3622 == 0.0) || (v3596 == 0.0)) ? 0.0 : (v3622 * v3596)));
                  float v3644 = mad(v3600, asfloat(p2957), (((v3596 == 0.0) || (v3610 == 0.0)) ? 0.0 : (v3596 * v3610)));
                  float v3645 = mad(mad(v3621, asfloat(p2957), (-v3604)), v3600, (((v3629 == 0.0) || (v3626 == 0.0)) ? 0.0 : (v3629 * v3626)));
                  float v3649 = rsqrt(mad(v3644, v3644, mad(v3643, v3643, (v3645 * v3645))));
                  float v3654 = (((v3643 == 0.0) || (v3649 == 0.0)) ? 0.0 : (v3643 * v3649));
                  float v3658 = (((v3645 == 0.0) || (v3649 == 0.0)) ? 0.0 : (v3645 * v3649));
                  float v3662 = (((v3644 == 0.0) || (v3649 == 0.0)) ? 0.0 : (v3644 * v3649));
                  float v3663 = ((0.0 <= asfloat(p2962)) ? 1.0 : (-1.0));
                  float v3670 = (((asfloat(p2961) == 0.0) || (v3663 == 0.0)) ? 0.0 : (asfloat(p2961) * v3663));
                  float v3671 = (1.0 / (v3663 + asfloat(p2962)));
                  float v3680 = (((v3671 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3671 * p2960));
                  float v3685 = (((v3680 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3680 * asfloat(p2961)));
                  float v3689 = (((v3685 == 0.0) || (v3663 == 0.0)) ? 0.0 : (v3685 * v3663));
                  float v3691 = mad(v3680, p2960, (-v3663));
                  float v3702 = mad(v3654, mad((((v3670 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3670 * asfloat(p2961))), v3671, (-1.0)), (((v3658 == 0.0) || (v3689 == 0.0)) ? 0.0 : (v3658 * v3689)));
                  float v3703 = mad(v3662, p2960, mad(v3654, v3685, (((v3658 == 0.0) || (v3691 == 0.0)) ? 0.0 : (v3658 * v3691))));
                  float v3704 = mad(v3662, v3670, v3702);
                  float v3706 = abs(v3703);
                  float v3707 = abs(v3704);
                  uint v3719 = ((((((0.0 > v3704) ? 2u : 0u) | ((0.0 > v3703) ? 4u : 0u)) | ((v3706 < v3707) ? 1u : 0u)) << 4u) | (128u & v3577));
                  p3725 = asuint((1.4142135 * min(v3706, v3707)));
                  p3726 = (0.003921569 * (float)(v3719 | (uint)mad(15.0, saturate((0.06666667 * (float)(15u & v3577))), 0.5)));
                  p3727 = asuint(v2490.z);
                  p3728 = asuint(v2490.w);
                }
                p3730 = p3725;
                p3731 = p3726;
                p3732 = p3727;
                p3733 = p3728;
              }
              else
              {
                p3730 = v3273;
                p3731 = p3269;
                p3732 = p3270;
                p3733 = p3271;
              }
              if ((0u == v3273))
              {
                p3868 = p2957;
                p3869 = p2958;
                p3870 = p2959;
                p3871 = p2960;
                p3872 = p2961;
                p3873 = p2962;
                p3874 = p3730;
                p3875 = p3731;
                p3876 = p3732;
                p3877 = p3733;
              }
              else
              {
                uint v3736 = (uint)(255.0 * v2490.y);
                float v3743 = (0.70710677 * v2490.z);
                float v3746 = sqrt(mad((-v3743), v3743, 1.0));
                float v3748 = ((1u == (1u & v3736)) ? v3743 : v3746);
                float v3750 = ((1u == ubfe(1u, 1u, v3736)) ? (-v3748) : v3748);
                float v3751 = ((1u == (1u & v3736)) ? v3746 : v3743);
                float v3753 = ((1u == ubfe(1u, 2u, v3736)) ? (-v3751) : v3751);
                float v3756 = ((0.0 <= p2958) ? 1.0 : (-1.0));
                float v3762 = (((v3756 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3756 * p2959));
                float v3763 = (1.0 / (v3756 + p2958));
                float v3769 = (((v3763 == 0.0) || (asfloat(p2957) == 0.0)) ? 0.0 : (v3763 * asfloat(p2957)));
                float v3773 = (((v3769 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3769 * p2959));
                float v3778 = mad((((v3762 == 0.0) || (p2959 == 0.0)) ? 0.0 : (v3762 * p2959)), v3763, (-1.0));
                float v3781 = (v3753 * v3756);
                float v3795 = mad(v3773, v3750, (((v3778 == 0.0) || (v3753 == 0.0)) ? 0.0 : (v3778 * v3753)));
                float v3796 = mad(v3750, asfloat(p2957), (((v3753 == 0.0) || (v3762 == 0.0)) ? 0.0 : (v3753 * v3762)));
                float v3797 = mad(mad(v3769, asfloat(p2957), (-v3756)), v3750, (((v3781 == 0.0) || (v3773 == 0.0)) ? 0.0 : (v3781 * v3773)));
                float v3798 = ((0.0 <= asfloat(p2962)) ? 1.0 : (-1.0));
                float v3805 = (((asfloat(p2961) == 0.0) || (v3798 == 0.0)) ? 0.0 : (asfloat(p2961) * v3798));
                float v3806 = (1.0 / (v3798 + asfloat(p2962)));
                float v3811 = (((v3806 == 0.0) || (p2960 == 0.0)) ? 0.0 : (v3806 * p2960));
                float v3816 = (((v3811 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3811 * asfloat(p2961)));
                float v3821 = mad((((v3805 == 0.0) || (asfloat(p2961) == 0.0)) ? 0.0 : (v3805 * asfloat(p2961))), v3806, (-1.0));
                float v3825 = (((v3816 == 0.0) || (v3798 == 0.0)) ? 0.0 : (v3816 * v3798));
                float v3828 = mad(v3811, p2960, (-v3798));
                float v3835 = mad(v3796, p2960, mad(v3795, v3816, (((v3797 == 0.0) || (v3828 == 0.0)) ? 0.0 : (v3797 * v3828))));
                float v3846 = mad(v3796, v3805, mad(v3795, v3821, (((v3797 == 0.0) || (v3825 == 0.0)) ? 0.0 : (v3797 * v3825))));
                float v3857 = (0.003921569 * abs((float)(int)(uint)(int)(255.0 * min(max(((v3835 == 0.0) ? 0.0 : (1.4142135 * v3835)), (-1.0)), 1.0))));
                float v3862 = (0.003921569 * abs((float)(int)(uint)(int)(255.0 * min(max(((v3846 == 0.0) ? 0.0 : (1.4142135 * v3846)), (-1.0)), 1.0))));
                p3868 = asuint(v3857);
                p3869 = v3862;
                p3870 = v3821;
                p3871 = v3846;
                p3872 = asuint(v3825);
                p3873 = asuint(v3811);
                p3874 = asuint(v2490.x);
                p3875 = v2490.y;
                p3876 = asuint(min(v3857, v3862));
                p3877 = asuint(v2490.w);
              }
            }
            p3880 = p3868;
            p3881 = p3869;
            p3882 = p3870;
            p3883 = p3871;
            p3884 = p3872;
            p3885 = p3873;
            p3886 = p3874;
            p3887 = p3875;
            p3888 = p3876;
            p3889 = p3877;
            p3890 = p467;
          }
          p3892 = p3880;
          p3893 = p3881;
          p3894 = p3882;
          p3895 = p3890;
          p3896 = p3883;
          p3897 = p3884;
          p3898 = p3885;
          p3899 = p3886;
          p3900 = p3887;
          p3901 = p3888;
          p3902 = p3889;
        }
        else
        {
          p3892 = p2957;
          p3893 = p2958;
          p3894 = p2959;
          p3895 = p467;
          p3896 = p2960;
          p3897 = p2961;
          p3898 = p2962;
          p3899 = v2969;
          p3900 = p2964;
          p3901 = p2965;
          p3902 = p2966;
        }
        if ((0u == v2969))
        {
          p4040 = p3899;
          p4041 = p3900;
          p4042 = p3901;
          p4043 = p3902;
        }
        else
        {
          float v3907 = (0.70710677 * v2490.x);
          float v3909 = ((0.0 <= asfloat(p3898)) ? 1.0 : (-1.0));
          float v3911 = ((0.0 <= p3893) ? 1.0 : (-1.0));
          uint v3913 = (uint)mad(v2490.y, 1.9921874, 0.003921569);
          float v3914 = (1.0 / (v3909 + asfloat(p3898)));
          float v3917 = (1.0 / (v3911 + p3893));
          float v3926 = (((v3914 == 0.0) || (p3896 == 0.0)) ? 0.0 : (v3914 * p3896));
          float v3929 = sqrt(mad((-v3907), v3907, 1.0));
          float v3935 = (((v3917 == 0.0) || (asfloat(p3892) == 0.0)) ? 0.0 : (v3917 * asfloat(p3892)));
          float v3941 = (((v3926 == 0.0) || (asfloat(p3897) == 0.0)) ? 0.0 : (v3926 * asfloat(p3897)));
          float v3942 = mad(saturate((2.007874 * mad((-0.5019608), (float)v3913, v2490.y))), 2.0, (-1.0));
          float v3949 = (((v3935 == 0.0) || (p3894 == 0.0)) ? 0.0 : (v3935 * p3894));
          float v3954 = (((v3941 == 0.0) || (v3909 == 0.0)) ? 0.0 : (v3941 * v3909));
          float v3955 = ((1u == (1u & v3913)) ? v3929 : v3907);
          float v3956 = (v3955 * v3911);
          float v3961 = (((v3911 == 0.0) || (p3894 == 0.0)) ? 0.0 : (v3911 * p3894));
          float v3967 = ((1u == (1u & v3913)) ? v3907 : v3929);
          float v3968 = mad(mad(v3935, asfloat(p3892), (-v3911)), v3967, (((v3956 == 0.0) || (v3949 == 0.0)) ? 0.0 : (v3956 * v3949)));
          float v3978 = mad(v3967, asfloat(p3892), (((v3955 == 0.0) || (v3961 == 0.0)) ? 0.0 : (v3955 * v3961)));
          float v3984 = (((asfloat(p3897) == 0.0) || (v3909 == 0.0)) ? 0.0 : (asfloat(p3897) * v3909));
          float v3985 = mad((((v3961 == 0.0) || (p3894 == 0.0)) ? 0.0 : (v3961 * p3894)), v3917, (-1.0));
          float v3987 = mad(v3926, p3896, (-v3909));
          float v4000 = mad(v3949, v3967, (((v3985 == 0.0) || (v3955 == 0.0)) ? 0.0 : (v3985 * v3955)));
          float v4003 = mad(v4000, mad((((v3984 == 0.0) || (asfloat(p3897) == 0.0)) ? 0.0 : (v3984 * asfloat(p3897))), v3914, (-1.0)), (((v3968 == 0.0) || (v3954 == 0.0)) ? 0.0 : (v3968 * v3954)));
          float v4004 = mad(v3978, p3896, mad(v4000, v3941, (((v3968 == 0.0) || (v3987 == 0.0)) ? 0.0 : (v3968 * v3987))));
          float v4005 = mad(v3978, v3984, v4003);
          float v4022 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v4004 == 0.0) ? 0.0 : (1.4142135 * v4004)), (-1.0)), 1.0)));
          float v4023 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v4005 == 0.0) ? 0.0 : (1.4142135 * v4005)), (-1.0)), 1.0)));
          float v4025 = abs(v4022);
          float v4026 = abs(v4023);
          float v4037 = mad(0.5019608, (((v4025 < v4026) ? !(0.0 > (v4023 * v4022)) : (0.0 > (v4023 * v4022))) ? 1.0 : 0.0), mad(0.24901961, ((0.0 > (v4023 * v4022)) ? (-v3942) : v3942), 0.24901961));
          p4040 = asuint(min(v4025, v4026));
          p4041 = v4037;
          p4042 = asuint(v2490.z);
          p4043 = asuint(v2490.w);
        }
        p4046 = p3895;
        p4047 = p4042;
        p4048 = p4043;
        p4049 = p4040;
        p4050 = p4041;
      }
      p4053 = p4046;
      p4054 = p4050;
      p4055 = p4049;
      p4056 = p4047;
      p4057 = p4048;
    }
    G_store(min(Uload1(t252, (v21 + 48u)).x, 0xf423fu), uint2(v12, v13), float4(asfloat(p4055), p4054, asfloat(p4056), asfloat(p4057)));
    G_store(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13), float4(p2392, v2534, v2565, v2566));
    p4063 = p4053;
  }
  if (((0u == (9344u & p786)) ? !(0u != (p715 | p2402)) : true))
  {
  }
  else
  {
    float v4075 = sqrt((1.0 - sqrt((1.0 - p2394))));
    if ((44u == (44u & p786)))
    {
      G_store(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13), float4(v4075, p464, p465, asfloat(p4063)));
      p4087 = p465;
    }
    else
    {
      p4087 = p2393;
    }
    if ((44u == (44u & p786)))
    {
    }
    else
    {
      G_store(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13), float4(v4075, sqrt((1.0 - sqrt((1.0 - p4087)))), sqrt((1.0 - sqrt((1.0 - p2390)))), asfloat(p4063)));
    }
  }
  float4 v4113 = G_load(min(Uload1(t252, (v21 + 52u)).x, 0xf423fu), uint2(v12, v13));
  G_store(min(Uload1(t252, (v21 + 52u)).x, 0xf423fu), uint2(v12, v13), float4(v4113.x, p2401, v4113.z, v4113.w));
  if ((0.02 < p2391))
  {
    float v4125 = (1.0 / ((abs(p1749) + abs(p1748)) + abs(p1750)));
    float v4141 = saturate((((p1750 == 0.0) || ((-v4125) == 0.0)) ? 0.0 : (p1750 * (-v4125))));
    float v4150 = mad(2047.5, mad(p1748, v4125, ((0.0 <= (((p1748 == 0.0) || (v4125 == 0.0)) ? 0.0 : (p1748 * v4125))) ? v4141 : (-v4141))), 2047.5);
    float v4151 = mad(2047.5, mad(p1749, v4125, ((0.0 <= (((p1749 == 0.0) || (v4125 == 0.0)) ? 0.0 : (p1749 * v4125))) ? v4141 : (-v4141))), 2047.5);
    uint v4152 = (uint)v4150;
    uint v4155 = (((uint)v4151 << 12u) | v4152);
    G_store(min(Uload1(t252, (v21 + 56u)).x, 0xf423fu), uint2(v12, v13), float4((0.003921569 * (float)(v4152 & 255u)), (0.003921569 * (float)ubfe(8u, 8u, v4155)), (0.003921569 * (float)ubfe(8u, 16u, v4155)), ((0.0 < p2391) ? (1.0 - asfloat(p2399)) : 1.0)));
  }
  else
  {
  }
}
