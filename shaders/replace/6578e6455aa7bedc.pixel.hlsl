// 6578e6455aa7bedc, pixel: the weathering of a tile's surfaces (drawn with 78e920c1ec40a35d, one square a tile): it reads the
// surface's pictures and writes them back wet, worn or covered. 983a4ff5b7f5e8b6 is its sister.
//
// The translation itself turned into HLSL (bindings restored), with one change, marked at `layer_may`: the layer that
// covers what lies flat (tiled_weathering.hlsli) looks at its constants and its noise before it reads the depths round
// the pixel. What it cannot reach by them it does not touch in the translation either, so the pictures are the same.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData: ud[2].x = table A, ud[2].y = table B; row 2 is read again through ud[2].z
// - t252, t253, t246 space1: the lists of views, the views' shifts, the constants in the heap's memory
// - s0-s3: static samplers, s2 compares
// - SV_Position (noperspective, xy used); no targets: it writes the pictures at B 0x160 to 0x200
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerComparisonState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);

#include "tiled_weathering.hlsli"

void main(noperspective float4 pos : SV_Position)
{
  float p144 = 0, p145 = 0, p146 = 0, p147 = 0, p148 = 0, p149 = 0, p150 = 0, p151 = 0, p152 = 0, p153 = 0;
  float p154 = 0, p155 = 0, p156 = 0, p157 = 0, p158 = 0, p159 = 0, p160 = 0, p478 = 0, p479 = 0, p480 = 0;
  float p482 = 0, p483 = 0, p504 = 0, p505 = 0, p506 = 0, p566 = 0, p567 = 0, p568 = 0, p569 = 0, p699 = 0;
  float p700 = 0, p701 = 0, p747 = 0, p748 = 0, p749 = 0, p795 = 0, p796 = 0, p797 = 0, p843 = 0, p844 = 0;
  float p845 = 0, p890 = 0, p891 = 0, p892 = 0, p894 = 0, p898 = 0, p899 = 0, p900 = 0, p1050 = 0, p1051 = 0;
  float p1052 = 0, p1054 = 0, p1126 = 0, p1133 = 0, p1142 = 0, p1143 = 0, p1144 = 0, p1180 = 0, p1181 = 0, p1182 = 0;
  float p1183 = 0, p1352 = 0, p1483 = 0, p1484 = 0, p1526 = 0, p1538 = 0, p1539 = 0, p1574 = 0, p1575 = 0, p1576 = 0;
  float p1577 = 0, p1578 = 0, p1579 = 0, p1580 = 0, p1581 = 0, p1953 = 0, p1954 = 0, p1955 = 0, p1957 = 0, p1960 = 0;
  float p1961 = 0, p1962 = 0, p1967 = 0, p1968 = 0, p1969 = 0, p1973 = 0, p1974 = 0, p1975 = 0, p1978 = 0, p1979 = 0;
  float p1980 = 0, p2093 = 0, p2094 = 0, p2095 = 0, p2102 = 0, p2103 = 0, p2104 = 0, p2312 = 0, p2313 = 0, p2314 = 0;
  float p2315 = 0, p2316 = 0, p2317 = 0, p2342 = 0, p2343 = 0, p2344 = 0, p2370 = 0, p2371 = 0, p2372 = 0, p2373 = 0;
  float p2374 = 0, p2375 = 0, p2376 = 0, p2377 = 0, p2378 = 0, p2403 = 0, p2404 = 0, p2405 = 0, p2494 = 0, p2495 = 0;
  float p2496 = 0, p2497 = 0, p2498 = 0, p2499 = 0, p2500 = 0, p2501 = 0, p2502 = 0, p2503 = 0, p2504 = 0, p2505 = 0;
  float p2506 = 0, p2507 = 0, p2508 = 0, p2509 = 0, p2686 = 0, p2687 = 0, p2688 = 0, p2689 = 0, p2690 = 0, p2691 = 0;
  float p2692 = 0, p2745 = 0, p2746 = 0, p2747 = 0, p2748 = 0, p2749 = 0, p2750 = 0, p2751 = 0, p2755 = 0, p2757 = 0;
  float p2758 = 0, p2759 = 0, p2760 = 0, p2898 = 0, p3167 = 0, p3169 = 0, p3170 = 0, p3287 = 0, p3289 = 0, p3290 = 0;
  float p3294 = 0, p3295 = 0, p3296 = 0, p3300 = 0, p3302 = 0, p3303 = 0, p3307 = 0, p3309 = 0, p3310 = 0, p3311 = 0;
  float p3458 = 0, p3459 = 0, p3460 = 0, p3461 = 0, p3462 = 0, p3464 = 0, p3465 = 0, p3467 = 0, p3469 = 0, p3472 = 0;
  float p3473 = 0, p3474 = 0, p3475 = 0, p3476 = 0, p3478 = 0, p3479 = 0, p3481 = 0, p3483 = 0, p3647 = 0, p3649 = 0;
  float p3650 = 0, p3651 = 0, p3656 = 0, p3658 = 0, p3659 = 0, p3660 = 0, p3737 = 0, p3739 = 0, p3740 = 0, p3856 = 0;
  float p3858 = 0, p3859 = 0, p3860 = 0, p3865 = 0, p3867 = 0, p3868 = 0, p3869 = 0, p3954 = 0, p3956 = 0, p3957 = 0;
  float p4074 = 0, p4075 = 0, p4076 = 0, p4081 = 0, p4083 = 0, p4084 = 0, p4085 = 0, p4162 = 0, p4164 = 0, p4165 = 0;
  float p4282 = 0, p4283 = 0, p4284 = 0, p4289 = 0, p4291 = 0, p4292 = 0, p4293 = 0, p4355 = 0, p4360 = 0, p4520 = 0;
  float p4526 = 0, p4532 = 0, p4673 = 0, p4674 = 0, p4675 = 0, p4676 = 0, p4677 = 0, p4680 = 0, p4681 = 0, p4682 = 0;
  float p4683 = 0, p4684 = 0, p4687 = 0, p4691 = 0, p4692 = 0, p4693 = 0, p4694 = 0, p4696 = 0, p4697 = 0, p4703 = 0;
  float p4704 = 0, p4706 = 0, p4707 = 0, p4709 = 0, p4710 = 0, p4715 = 0, p4716 = 0, p4718 = 0, p4719 = 0, p4721 = 0;
  float p4722 = 0, p4871 = 0, p4875 = 0, p4882 = 0, p4888 = 0, p4977 = 0, p4978 = 0, p4979 = 0, p4984 = 0, p4985 = 0;
  float p4986 = 0;
  uint p360 = 0, p481 = 0, p507 = 0, p508 = 0, p509 = 0, p510 = 0, p511 = 0, p895 = 0, p896 = 0, p897 = 0;
  uint p1053 = 0, p1124 = 0, p1125 = 0, p1130 = 0, p1131 = 0, p1132 = 0, p1141 = 0, p1353 = 0, p1354 = 0, p1355 = 0;
  uint p1361 = 0, p1362 = 0, p1363 = 0, p1364 = 0, p1366 = 0, p1367 = 0, p1368 = 0, p1369 = 0, p1383 = 0, p1384 = 0;
  uint p1385 = 0, p1386 = 0, p1388 = 0, p1389 = 0, p1390 = 0, p1391 = 0, p1397 = 0, p1398 = 0, p1399 = 0, p1400 = 0;
  uint p1478 = 0, p1479 = 0, p1480 = 0, p1481 = 0, p1482 = 0, p1524 = 0, p1525 = 0, p1533 = 0, p1534 = 0, p1535 = 0;
  uint p1536 = 0, p1537 = 0, p1956 = 0, p1963 = 0, p1964 = 0, p1965 = 0, p1966 = 0, p1971 = 0, p1972 = 0, p1976 = 0;
  uint p1977 = 0, p2042 = 0, p2043 = 0, p2044 = 0, p2045 = 0, p2083 = 0, p2091 = 0, p2092 = 0, p2096 = 0, p2097 = 0;
  uint p2100 = 0, p2101 = 0, p2105 = 0, p2106 = 0, p2752 = 0, p2753 = 0, p2754 = 0, p2756 = 0, p2761 = 0, p2762 = 0;
  uint p2763 = 0, p2899 = 0, p2900 = 0, p2901 = 0, p3096 = 0, p3165 = 0, p3166 = 0, p3168 = 0, p3286 = 0, p3288 = 0;
  uint p3291 = 0, p3292 = 0, p3293 = 0, p3299 = 0, p3301 = 0, p3304 = 0, p3305 = 0, p3306 = 0, p3308 = 0, p3463 = 0;
  uint p3466 = 0, p3468 = 0, p3477 = 0, p3480 = 0, p3482 = 0, p3645 = 0, p3646 = 0, p3648 = 0, p3654 = 0, p3655 = 0;
  uint p3657 = 0, p3735 = 0, p3736 = 0, p3738 = 0, p3854 = 0, p3855 = 0, p3857 = 0, p3863 = 0, p3864 = 0, p3866 = 0;
  uint p3952 = 0, p3953 = 0, p3955 = 0, p4071 = 0, p4072 = 0, p4073 = 0, p4079 = 0, p4080 = 0, p4082 = 0, p4160 = 0;
  uint p4161 = 0, p4163 = 0, p4279 = 0, p4280 = 0, p4281 = 0, p4287 = 0, p4288 = 0, p4290 = 0, p4353 = 0, p4354 = 0;
  uint p4358 = 0, p4359 = 0, p4361 = 0, p4521 = 0, p4524 = 0, p4525 = 0, p4527 = 0, p4530 = 0, p4531 = 0, p4533 = 0;
  uint p4672 = 0, p4685 = 0, p4686 = 0, p4688 = 0, p4695 = 0, p4698 = 0, p4699 = 0, p4702 = 0, p4705 = 0, p4708 = 0;
  uint p4711 = 0, p4714 = 0, p4717 = 0, p4720 = 0, p4723 = 0, p4872 = 0, p4876 = 0, p4877 = 0, p4880 = 0, p4881 = 0;
  uint p4883 = 0, p4884 = 0, p4887 = 0, p4889 = 0, p4890 = 0, p4891 = 0, p4903 = 0, p4975 = 0, p4976 = 0, p4980 = 0;
  uint p4982 = 0, p4983 = 0, p4987 = 0;
  uint4 v7 = ud[2u];
  uint4 v10 = ud[(2u + v7.z)];
  uint v12 = (uint)pos.x;
  uint v13 = (uint)pos.y;
  float v14 = (float)v13;
  float v16 = (float)v12;
  float v17 = (0.5 + v14);
  float v18 = (0.5 + v16);
  uint v21 = ((v10.y >> 5u) << 2u);
  float4 v30 = G_load(min(Uload1(t252, (v21 + 44u)).x, 0xf423fu), uint2(v12, v13));
  uint4 v36 = Uload3(t252, (v21 + 16u));
  float4 v41 = H_2D(min(v36.x, 0xf423fu)).Load(uint3(v12, v13, 0u));
  float4 v48 = H_2D(min(v36.z, 0xf423fu)).Load(uint3(v12, v13, 0u));
  uint v52 = ((v10.x >> 5u) << 2u);
  bool v56 = ((int)Uload1(t252, (v52 + 96u)).x < (int)0u);
  uint v58 = (Uload1(t252, (v52 + 96u)).x << 4u);
  uint v68 = (v56 ? v58 : Uload1(t253, (min(Uload1(t252, (v52 + 96u)).x, 0x1fffffu) << 2u)).x);
  uint v72 = (Uload1(t252, (v21 + 4u)).x << 4u);
  if (((int)(Uload1(t252, (v52 + 96u)).x & Uload1(t252, (v21 + 4u)).x) < (int)0u))
  {
    float4 v116 = Fload2(t246, (min(v58, 0xae00000u) + 1208u));
    uint v119 = min(v72, 0xae00000u);
    float4 v121 = Fload4(t246, (v119 + 8u));
    float4 v127 = Fload4(t246, (v119 + 24u));
    float4 v133 = Fload3(t246, (v119 + 40u));
    float4 v138 = Fload4(t246, (v119 + 68u));
    p144 = v116.x;
    p145 = v116.y;
    p146 = v133.x;
    p147 = v133.y;
    p148 = v133.z;
    p149 = v138.x;
    p150 = v138.y;
    p151 = v138.z;
    p152 = v138.w;
    p153 = v121.x;
    p154 = v121.y;
    p155 = v121.z;
    p156 = v121.w;
    p157 = v127.x;
    p158 = v127.y;
    p159 = v127.z;
    p160 = v127.w;
  }
  else
  {
    bool v77 = ((int)Uload1(t252, (v21 + 4u)).x < (int)0u);
    uint v86 = (v77 ? v72 : Uload1(t253, (min(Uload1(t252, (v21 + 4u)).x, 0x1fffffu) << 2u)).x);
    float4 v91 = Fload2(H_Raw(min((v56 ? 0x9423fu : Uload1(t252, (v52 + 96u)).x), 0xf423fu)), (1208u + v68));
    float4 v94 = Fload3(H_Raw(min((v77 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (40u + v86));
    float4 v98 = Fload4(H_Raw(min((v77 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (68u + v86));
    float4 v103 = Fload4(H_Raw(min((v77 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (8u + v86));
    float4 v108 = Fload4(H_Raw(min((v77 ? 0x9423fu : Uload1(t252, (v21 + 4u)).x), 0xf423fu)), (24u + v86));
    p144 = v91.x;
    p145 = v91.y;
    p146 = v94.x;
    p147 = v94.y;
    p148 = v94.z;
    p149 = v98.x;
    p150 = v98.y;
    p151 = v98.z;
    p152 = v98.w;
    p153 = v103.x;
    p154 = v103.y;
    p155 = v103.z;
    p156 = v103.w;
    p157 = v108.x;
    p158 = v108.y;
    p159 = v108.z;
    p160 = v108.w;
  }
  bool v166 = ((int)Uload1(t252, (v21 + 72u)).x < (int)0u);
  uint v171 = (Uload1(t252, (v21 + 72u)).x + 1u);
  uint v178 = (v166 ? (((Uload1(t252, (v21 + 72u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v171, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v171 : 0xf423eu));
  uint4 v184 = H_CB(min(v178, 0xf423fu))[((v166 ? (Uload1(t252, (v21 + 72u)).x & 2047u) : 0u) + 12u)];
  float v189 = (p152 * v17);
  float v191 = (p154 + 1.0);
  float v192 = mad(v189, (-2.0), 1.0);
  float v193 = mad((p151 * v18), 2.0, (-1.0));
  float v200 = (p160 + mad(p158, v193, (p159 * v192)));
  float v201 = (p157 + mad(p155, v193, (p156 * v192)));
  float v202 = (p148 + mad(p146, v193, (p147 * v192)));
  float v207 = (-rsqrt(mad(v202, v202, mad(v201, v201, (v200 * v200)))));
  float v208 = (v201 * v207);
  float v209 = (v200 * v207);
  float v210 = (v202 * v207);
  uint v212 = (3u & asuint(v41.y));
  uint v213 = (7u & asuint(v41.y));
  float4 v220 = Fload4(H_Raw(min((v56 ? 0x9423fu : Uload1(t252, (v52 + 96u)).x), 0xf423fu)), ((1080u + (112u & (asuint(v41.y) << 4u))) + v68));
  float v226 = (p153 * (1.0 / (v191 - v48.x)));
  float v229 = (v201 * v226);
  float v231 = (v200 * v226);
  float v232 = (v202 * v226);
  float v235 = (v229 + (-asfloat(v184.x)));
  float v238 = (v231 + (-asfloat(v184.y)));
  float v241 = (v232 + (-asfloat(v184.z)));
  float v249 = (!(0.04045 >= v30.x) ? exp2((2.4 * log2((0.94786733 * (0.055 + v30.x))))) : (0.07739938 * v30.x));
  float v257 = (!(0.04045 >= v30.y) ? exp2((2.4 * log2((0.94786733 * (0.055 + v30.y))))) : (0.07739938 * v30.y));
  float v265 = (!(0.04045 >= v30.z) ? exp2((2.4 * log2((0.94786733 * (0.055 + v30.z))))) : (0.07739938 * v30.z));
  uint v267 = (uint)(255.0 * v30.w);
  uint v268 = (31u & v267);
  uint v269 = ubfe(1u, 7u, v267);
  if ((0u != v268))
  {
    if ((1u != v268))
    {
      if ((2u != v268))
      {
        if ((3u != v268))
        {
          if ((4u != v268))
          {
            if ((5u != v268))
            {
              if ((6u != v268))
              {
                if ((7u != v268))
                {
                  if ((8u != v268))
                  {
                    if ((9u != v268))
                    {
                      if ((10u != v268))
                      {
                        if ((11u != v268))
                        {
                          if ((12u != v268))
                          {
                            if ((28u != v268))
                            {
                              if ((29u != v268))
                              {
                                if ((13u != v268))
                                {
                                  if ((14u != v268))
                                  {
                                    if ((15u != v268))
                                    {
                                      if ((16u != v268))
                                      {
                                        if ((17u != v268))
                                        {
                                          if ((18u != v268))
                                          {
                                            if ((19u != v268))
                                            {
                                              if ((20u != v268))
                                              {
                                                if ((21u != v268))
                                                {
                                                  if ((22u != v268))
                                                  {
                                                    if ((23u != v268))
                                                    {
                                                      uint v357 = (((26u != v268) && ((25u != v268) && (24u != v268))) ? (((27u == v268) && ((25u != v268) && (24u != v268))) ? 0x21010u : 0u) : 0x21000u);
                                                      p360 = (((25u != v268) && (24u != v268)) ? v357 : ((24u != v268) ? 33280u : 32832u));
                                                    }
                                                    else
                                                    {
                                                      p360 = 576u;
                                                    }
                                                  }
                                                  else
                                                  {
                                                    p360 = 1570u;
                                                  }
                                                }
                                                else
                                                {
                                                  p360 = 1058u;
                                                }
                                              }
                                              else
                                              {
                                                p360 = 10u;
                                              }
                                            }
                                            else
                                            {
                                              p360 = 44u;
                                            }
                                          }
                                          else
                                          {
                                            p360 = 12u;
                                          }
                                        }
                                        else
                                        {
                                          p360 = 4097u;
                                        }
                                      }
                                      else
                                      {
                                        p360 = 3u;
                                      }
                                    }
                                    else
                                    {
                                      p360 = 0x18001u;
                                    }
                                  }
                                  else
                                  {
                                    p360 = 32769u;
                                  }
                                }
                                else
                                {
                                  p360 = 5u;
                                }
                              }
                              else
                              {
                                p360 = 8224u;
                              }
                            }
                            else
                            {
                              p360 = 0x40000u;
                            }
                          }
                          else
                          {
                            p360 = 0x18000u;
                          }
                        }
                        else
                        {
                          p360 = 32768u;
                        }
                      }
                      else
                      {
                        p360 = 16384u;
                      }
                    }
                    else
                    {
                      p360 = 512u;
                    }
                  }
                  else
                  {
                    p360 = 4096u;
                  }
                }
                else
                {
                  p360 = 8u;
                }
              }
              else
              {
                p360 = 128u;
              }
            }
            else
            {
              p360 = 16u;
            }
          }
          else
          {
            p360 = 64u;
          }
        }
        else
        {
          p360 = 2u;
        }
      }
      else
      {
        p360 = 4u;
      }
    }
    else
    {
      p360 = 1u;
    }
  }
  else
  {
    p360 = 0u;
  }
  float v364 = ((v220.w * (v220.x - v249)) + v249);
  float v367 = ((v220.w * (v220.y - v257)) + v257);
  float4 v375 = G_load(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13));
  float4 v386 = H_2D(min(Uload1(t252, (v21 + 12u)).x, 0xf423fu)).Load(uint3(v12, v13, 0u));
  uint v398 = (((uint)(255.0 * v375.z) << 8u) | (uint)(255.0 * v375.y));
  float v408 = mad((0.00024420026 * (float)(4095u & v398)), 2.0, (-1.0));
  float v409 = mad((0.00024420026 * (float)ubfe(12u, 12u, (((uint)(255.0 * v375.w) << 16u) | v398))), 2.0, (-1.0));
  float v415 = ((1.0 - abs(v408)) - abs(v409));
  float v417 = ((v220.w * (v220.z - v265)) + v265);
  float v420 = saturate((-v415));
  float v424 = (v409 + ((0.0 <= v409) ? (-v420) : v420));
  float v428 = (v408 + ((0.0 <= v408) ? (-v420) : v420));
  uint v430 = ((0.0 < v220.w) ? 1u : 0u);
  float v434 = rsqrt(mad(v415, v415, mad(v428, v428, (v424 * v424))));
  float v435 = (1.0 - v386.w);
  float v436 = (v428 * v434);
  float v437 = (v424 * v434);
  float v438 = (v415 * v434);
  bool v441 = ((0u == (136u & asuint(v41.y))) && ((1u != v212) && (3u != v213)));
  if ((((0.007843138 < v386.x) || v441) ? false : !(p144 > 0.0)))
  {
    p478 = 0.0;
    p479 = 0.0;
    p480 = 0.0;
    p481 = 0u;
    p482 = 0.0;
    p483 = 0.0;
  }
  else
  {
    float4 v452 = G_load(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13));
    float v461 = ((v452.x * v452.x) * mad((-v452.x), v452.x, 2.0));
    bool v465 = ((44u != (44u & p360)) && ((0.007843138 < v386.x) || (v441 || (p144 > 0.0))));
    p478 = v461;
    p479 = v452.y;
    p480 = v452.z;
    p481 = asuint(v452.w);
    p482 = (v465 ? ((v452.y * v452.y) * mad((-v452.y), v452.y, 2.0)) : v461);
    p483 = (v465 ? ((v452.z * v452.z) * mad((-v452.z), v452.z, 2.0)) : v461);
  }
  if ((p144 > 0.0))
  {
    float v487 = saturate((v364 + p478));
    float v489 = saturate((1.0 - p144));
    float v491 = saturate((v367 + p482));
    float v493 = saturate((v417 + p483));
    p504 = (p144 * v487);
    p505 = (p144 * v491);
    p506 = (p144 * v493);
    p507 = 1u;
    p508 = asuint((v489 * v487));
    p509 = asuint((v489 * v493));
    p510 = asuint((v489 * v491));
    p511 = 1u;
  }
  else
  {
    p504 = p478;
    p505 = p482;
    p506 = p483;
    p507 = 0u;
    p508 = asuint(v364);
    p509 = asuint(v417);
    p510 = asuint(v367);
    p511 = v430;
  }
  float4 v520 = G_load(min(Uload1(t252, (v21 + 56u)).x, 0xf423fu), uint2(v12, v13));
  bool v528 = ((int)Uload1(t252, (v52 + 88u)).x < (int)0u);
  uint v530 = (Uload1(t252, (v52 + 88u)).x << 4u);
  uint v538 = (v528 ? v530 : Uload1(t253, (min(Uload1(t252, (v52 + 88u)).x, 0x1fffffu) << 2u)).x);
  if (((int)(Uload1(t252, (v52 + 88u)).x & Uload1(t252, (v52 + 96u)).x) < (int)0u))
  {
    uint v553 = min(v530, 0xae00000u);
    float4 v555 = Fload1(t246, (v553 + 376u));
    float4 v558 = Fload1(t246, (v553 + 504u));
    float4 v562 = Fload2(t246, (min(v58, 0xae00000u) + 304u));
    p566 = v558.x;
    p567 = v562.x;
    p568 = v562.y;
    p569 = v555.x;
  }
  else
  {
    float4 v545 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (504u + v538));
    float4 v547 = Fload2(H_Raw(min((v56 ? 0x9423fu : Uload1(t252, (v52 + 96u)).x), 0xf423fu)), (304u + v68));
    float4 v550 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (376u + v538));
    p566 = v545.x;
    p567 = v547.x;
    p568 = v547.y;
    p569 = v550.x;
  }
  float v576 = (p568 * (-0.5));
  float v578 = f16tof32((asuint(p569) & 65535u));
  float v579 = (0.50392157 - f16tof32((asuint(p566) >> 16u)));
  float v583 = max(min(0.0, v576), min(max(0.0, v576), (p568 * 0.5)));
  float v584 = (1.0 - v578);
  float v585 = (1.0 / (p567 * 0.5));
  float v587 = (1.0 / ((-0.02) + v579));
  float v602 = saturate(((-0.02) * asfloat((isinf(v587) ? (0x7fffffffu & asuint(v587)) : asuint(v587)))));
  float v604 = saturate((v602 * mad(saturate((1.25 * (((-max((-v583), 0.0)) * v585) + 1.0))), v584, v578)));
  float v605 = (1.0 - v520.w);
  float v606 = mad(v520.x, 2.0, (-1.0));
  float v607 = mad(v520.y, 2.0, (-1.0));
  float v608 = mad(v520.z, 2.0, (-1.0));
  bool v610 = ((0.0 < v605) && (0u == (1024u & p360)));
  float v611 = (1.0 - v605);
  float v612 = mad(v437, v611, v607);
  float v613 = mad(v436, v611, v606);
  float v614 = mad(v438, v611, v608);
  float v618 = rsqrt(mad(v614, v614, mad(v613, v613, (v612 * v612))));
  float v620 = (v610 ? (v613 * v618) : v436);
  float v622 = (v610 ? (v612 * v618) : v437);
  float v624 = (v610 ? (v614 * v618) : v438);
  uint v625 = (1u & p360);
  uint v627 = ((0.007843138 < v386.x) ? 1u : v269);
  uint v629 = ((0.007843138 < v386.x) ? 9u : ((0.0 < (3.0 * v386.y)) ? 3u : v268));
  bool v637 = (((1u == v625) && v610) && ((32768u != (p360 & (((1u == v625) && v610) ? 0x18000u : 1u))) && ((1.0 > v435) && ((1u == v625) && v610))));
  uint v638 = (v637 ? (uint)(-1) : 0u);
  if (v637)
  {
    float4 v648 = G_load(min(Uload1(t252, (v21 + 48u)).x, 0xf423fu), uint2(v12, v13));
    if ((5u == (5u & p360)))
    {
      float v659 = mad(v648.z, 2.0, (-1.0));
      float v660 = mad(v648.w, 2.0, (-1.0));
      float v664 = (0.5 * (v659 + v660));
      float v665 = (0.5 * (v659 - v660));
      float v669 = ((0.0 <= v438) ? 1.0 : (-1.0));
      float v672 = ((1.0 - abs(v664)) - abs(v665));
      float v674 = (1.0 / (v438 + v669));
      float v675 = (v436 * v669);
      float v678 = rsqrt(mad(v672, v672, mad(v664, v664, (v665 * v665))));
      float v679 = (v437 * v674);
      float v682 = (v436 * v679);
      float v685 = (v665 * v678);
      float v687 = (v664 * v678);
      float v691 = (v672 * v678);
      p699 = mad(v436, v691, mad(v687, (((v436 * v675) * v674) + (-1.0)), (v685 * v682)));
      p700 = mad(v437, v691, mad(v687, (v669 * v682), (v685 * mad(v437, v679, (-v669)))));
      p701 = mad(v438, v691, mad(v675, v687, (v437 * v685)));
    }
    else
    {
      p699 = 0.0;
      p700 = 0.0;
      p701 = 0.0;
    }
    if ((5u == (5u & p360)))
    {
      p890 = p699;
      p891 = p700;
      p892 = p701;
    }
    else
    {
      if ((0x10001u == (0x10001u & p360)))
      {
        float v707 = mad(v648.z, 2.0, (-1.0));
        float v708 = mad(v648.w, 2.0, (-1.0));
        float v712 = (0.5 * (v707 + v708));
        float v713 = (0.5 * (v707 - v708));
        float v717 = ((0.0 <= v438) ? 1.0 : (-1.0));
        float v720 = ((1.0 - abs(v712)) - abs(v713));
        float v722 = (1.0 / (v438 + v717));
        float v723 = (v436 * v717);
        float v726 = rsqrt(mad(v720, v720, mad(v712, v712, (v713 * v713))));
        float v727 = (v437 * v722);
        float v730 = (v436 * v727);
        float v733 = (v713 * v726);
        float v735 = (v712 * v726);
        float v739 = (v720 * v726);
        p747 = mad(v436, v739, mad(v735, (((v436 * v723) * v722) + (-1.0)), (v733 * v730)));
        p748 = mad(v437, v739, mad(v735, (v717 * v730), (v733 * mad(v437, v727, (-v717)))));
        p749 = mad(v438, v739, mad(v723, v735, (v437 * v733)));
      }
      else
      {
        p747 = p699;
        p748 = p700;
        p749 = p701;
      }
      if ((0x10001u == (0x10001u & p360)))
      {
        p890 = p747;
        p891 = p748;
        p892 = p749;
      }
      else
      {
        if ((3u == (3u & p360)))
        {
          float v755 = mad(v648.z, 2.0, (-1.0));
          float v756 = mad(v648.w, 2.0, (-1.0));
          float v760 = (0.5 * (v755 + v756));
          float v761 = (0.5 * (v755 - v756));
          float v765 = ((0.0 <= v438) ? 1.0 : (-1.0));
          float v768 = ((1.0 - abs(v760)) - abs(v761));
          float v770 = (1.0 / (v438 + v765));
          float v771 = (v436 * v765);
          float v774 = rsqrt(mad(v768, v768, mad(v760, v760, (v761 * v761))));
          float v775 = (v437 * v770);
          float v778 = (v436 * v775);
          float v781 = (v761 * v774);
          float v783 = (v760 * v774);
          float v787 = (v768 * v774);
          p795 = mad(v436, v787, mad(v783, (((v436 * v771) * v770) + (-1.0)), (v781 * v778)));
          p796 = mad(v437, v787, mad(v783, (v765 * v778), (v781 * mad(v437, v775, (-v765)))));
          p797 = mad(v438, v787, mad(v771, v783, (v437 * v781)));
        }
        else
        {
          p795 = p747;
          p796 = p748;
          p797 = p749;
        }
        if ((3u == (3u & p360)))
        {
          p890 = p795;
          p891 = p796;
          p892 = p797;
        }
        else
        {
          if ((4097u == (4097u & p360)))
          {
            float v803 = mad(v648.z, 2.0, (-1.0));
            float v804 = mad(v648.w, 2.0, (-1.0));
            float v808 = (0.5 * (v803 + v804));
            float v809 = (0.5 * (v803 - v804));
            float v813 = ((0.0 <= v438) ? 1.0 : (-1.0));
            float v816 = ((1.0 - abs(v808)) - abs(v809));
            float v818 = (1.0 / (v438 + v813));
            float v819 = (v436 * v813);
            float v822 = rsqrt(mad(v816, v816, mad(v808, v808, (v809 * v809))));
            float v823 = (v437 * v818);
            float v826 = (v436 * v823);
            float v829 = (v809 * v822);
            float v831 = (v808 * v822);
            float v835 = (v816 * v822);
            p843 = mad(v436, v835, mad(v831, (((v436 * v819) * v818) + (-1.0)), (v829 * v826)));
            p844 = mad(v437, v835, mad(v831, (v813 * v826), (v829 * mad(v437, v823, (-v813)))));
            p845 = mad(v438, v835, mad(v819, v831, (v437 * v829)));
          }
          else
          {
            p843 = p795;
            p844 = p796;
            p845 = p797;
          }
          if ((4097u == (4097u & p360)))
          {
            p890 = p843;
            p891 = p844;
            p892 = p845;
          }
          else
          {
            uint v854 = (((uint)(255.0 * v648.z) << 8u) | (uint)(255.0 * v648.y));
            float v863 = mad((0.00024420026 * (float)(4095u & v854)), 2.0, (-1.0));
            float v864 = mad((0.00024420026 * (float)ubfe(12u, 12u, (((uint)(255.0 * v648.w) << 16u) | v854))), 2.0, (-1.0));
            float v869 = ((1.0 - abs(v863)) - abs(v864));
            float v871 = saturate((-v869));
            float v875 = (v864 + ((0.0 <= v864) ? (-v871) : v871));
            float v878 = (v863 + ((0.0 <= v863) ? (-v871) : v871));
            float v881 = rsqrt(mad(v869, v869, mad(v878, v878, (v875 * v875))));
            p890 = (v878 * v881);
            p891 = (v875 * v881);
            p892 = (v869 * v881);
          }
        }
      }
    }
    p894 = v648.y;
    p895 = asuint(v648.z);
    p896 = asuint(v648.w);
    p897 = asuint(v648.x);
    p898 = p890;
    p899 = p891;
    p900 = p892;
  }
  else
  {
    p894 = 0.0;
    p895 = 0u;
    p896 = 0u;
    p897 = 0u;
    p898 = 0.0;
    p899 = 0.0;
    p900 = 0.0;
  }
  float v901 = mad(v611, p899, v607);
  float v902 = mad(v611, p898, v606);
  float v903 = (v637 ? v902 : v606);
  float v904 = mad(v611, p900, v608);
  float v908 = rsqrt(mad(v904, v904, mad(v902, v902, (v901 * v901))));
  float v910 = (v637 ? (v902 * v908) : p898);
  float v912 = (v637 ? (v901 * v908) : p899);
  float v914 = (v637 ? (v904 * v908) : p900);
  if ((p145 > 0.0))
  {
    float v922 = saturate(mad(v624, v210, mad(v620, v208, (v622 * v209))));
    float v926 = (1.0 - v922);
    float4 v928 = Fload1(H_Raw(min((v56 ? 0x9423fu : Uload1(t252, (v52 + 96u)).x), 0xf423fu)), (1216u + v68));
    float4 v932 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (324u + v538));
    float v935 = sqrt(max(0.0, mad((-0.82644624), mad((-v922), v922, 1.0), 1.0)));
    float v938 = mad(2.25, saturate((1.0 - v375.x)), (2.25 * v928.x));
    float v939 = (v926 * v926);
    float v941 = (1.0 - v935);
    float v942 = (v939 * v939);
    float v944 = (0.33333334 * (v938 * v935));
    float v945 = (v941 * v941);
    float4 v958 = H_2D(min(Uload1(t252, (v52 + 540u)).x, 0xf423fu)).SampleLevel(s0, float2(v944, 0.0), 0.0);
    float4 v962 = H_2D(min(Uload1(t252, (v52 + 540u)).x, 0xf423fu)).SampleLevel(s0, float2(v944, 1.0), 0.0);
    float v967 = mad(0.002267575, mad((-v926), v942, 1.0), (v926 * v942));
    float v968 = (v941 * (v945 * v945));
    float v969 = (1.0 - v967);
    float v970 = mad((1.0 - p504), v968, p504);
    float v971 = mad((1.0 - p505), v968, p505);
    float v973 = (v969 * v969);
    float v977 = mad((1.0 - p506), v968, p506);
    float v984 = sqrt((v967 * v970));
    float v989 = ((v970 * v973) * (1.0 / mad((-v967), v970, 1.0)));
    float v992 = sqrt((v967 * v971));
    float v993 = (v984 * (v989 + (-v969)));
    float v995 = ((v971 * v973) * (1.0 / mad((-v967), v971, 1.0)));
    float v999 = sqrt((v967 * v977));
    float v1000 = (v992 * (v995 + (-v969)));
    float v1001 = ((v977 * v973) * (1.0 / mad((-v967), v977, 1.0)));
    float v1004 = (v999 * (v1001 + (-v969)));
    float v1005 = mad(v958.x, 2.0, (-1.0));
    float v1006 = mad(v958.y, 2.0, (-1.0));
    float v1007 = mad(v962.x, 2.0, (-1.0));
    float v1008 = mad(v958.z, 2.0, (-1.0));
    float v1009 = mad(v962.y, 2.0, (-1.0));
    float v1012 = mad(v962.z, 2.0, (-1.0));
    float v1017 = saturate(((0.33333334 * v938) * (1.0 / v932.x)));
    float v1021 = mad((v984 * v993), (v1007 + v1007), mad(v993, (v1005 + v1005), (v989 + v967)));
    float v1026 = mad((v992 * v1000), (v1009 + v1009), mad(v1000, (v1006 + v1006), (v995 + v967)));
    float v1031 = mad((v999 * v1004), (v1012 + v1012), mad(v1004, (v1008 + v1008), (v1001 + v967)));
    float v1042 = (p145 * (v1017 * (v1017 * mad((-2.0), v1017, 3.0))));
    p1050 = mad((saturate(mad((-0.4706338), v1031, mad((-0.9000405), v1026, (2.3706744 * v1021)))) - p504), v1042, p504);
    p1051 = mad((saturate(mad(0.0885814, v1031, mad(1.4253036, v1026, ((-0.513885) * v1021)))) - p505), v1042, p505);
    p1052 = mad((saturate(mad(1.0093968, v1031, mad((-0.0146949), v1026, (0.0052982 * v1021)))) - p506), v1042, p506);
    p1053 = 1u;
    p1054 = v1042;
  }
  else
  {
    p1050 = p504;
    p1051 = p505;
    p1052 = p506;
    p1053 = p507;
    p1054 = v903;
  }
  bool v1057 = (((0u == (136u & asuint(v41.y))) && (1u != v212)) ? !(3u != v213) : true);
  if (v1057)
  {
    p1141 = p360;
    p1142 = 0.0;
    p1143 = 0.0;
    p1144 = 0.0;
  }
  else
  {
    uint v1059 = (0x10002u & p360);
    uint v1064 = (uint)(255.0 * asfloat(p481));
    float v1066 = (float)(15u & v1064);
    float v1067 = (((0u != v1059) && (1u == v625)) ? v1066 : v605);
    uint v1069 = (((0u != v1059) && (1u == v625)) ? 0u : v1059);
    uint v1072 = asuint((((0u != v1059) && (1u == v625)) ? (0.06666667 * v1066) : p1054));
    if (((0u != v1059) && (1u == v625)))
    {
      p1130 = p360;
      p1131 = v1069;
      p1132 = v1072;
      p1133 = 0.0;
    }
    else
    {
      if (!(0u == v625))
      {
        p1130 = p360;
        p1131 = 0u;
        p1132 = p481;
        p1133 = 0.0;
      }
      else
      {
        uint v1077 = (0x21010u & p360);
        bool v1080 = ((0u != v1059) ? !(1u == v625) : true);
        uint v1087 = asuint((((0x21010u == v1077) && v1080) ? (0.06666667 * (float)ubfe(4u, 4u, v1064)) : asfloat(v1077)));
        if ((0x21010u == v1077))
        {
          p1124 = p360;
          p1125 = v1087;
          p1126 = 0.0;
        }
        else
        {
          if (((32832u == (32832u & p360)) || (0u != (29184u & p360))))
          {
            p1124 = p360;
            p1125 = 0u;
            p1126 = 0.0;
          }
          else
          {
            if (!(0u == (144u & p360)))
            {
              p1124 = p360;
              p1125 = p481;
              p1126 = 0.0;
            }
            else
            {
              float v1103 = mad(asfloat(p481), 2.0, (-1.0));
              uint v1108 = (((0u == p360) && v1080) ? 0u : p360);
              uint v1116 = asuint((((0u == p360) ? false : v1080) ? max(0.0, asfloat(p481)) : asfloat((((0u == p360) && v1080) ? 0u : p481))));
              float v1117 = (((0u == p360) ? false : v1080) ? 0.0 : (((0u == p360) && v1080) ? mad(saturate((10.0 * v1067)), (-v1103), v1103) : 0.0));
              uint v1119 = (((0.0 < asfloat(p481)) && ((0u == p360) ? false : v1080)) ? (((0u == p360) ? false : v1080) ? (16u | v1108) : asuint(v1067)) : v1108);
              p1124 = v1119;
              p1125 = v1116;
              p1126 = v1117;
            }
          }
        }
        p1130 = p1124;
        p1131 = p1125;
        p1132 = 0u;
        p1133 = p1126;
      }
    }
    float v1134 = (1.0 - v435);
    p1141 = p1130;
    p1142 = (v1134 * asfloat(p1131));
    p1143 = p1133;
    p1144 = (v1134 * asfloat(p1132));
  }
  float v1149 = mad((v912 - v622), p1144, v622);
  float v1151 = mad((v910 - v620), p1144, v620);
  float v1153 = mad((v914 - v624), p1144, v624);
  float v1156 = rsqrt(mad(v1153, v1153, mad(v1151, v1151, (v1149 * v1149))));
  float v1157 = (v1151 * v1156);
  float v1158 = (v1149 * v1156);
  float v1159 = (v1153 * v1156);
  if (!(0.02 < v604))
  {
    p2100 = p508;
    p2101 = p509;
    p2102 = v1157;
    p2103 = v1158;
    p2104 = v1159;
    p2105 = p510;
    p2106 = 0u;
  }
  else
  {
    float v1163 = ((-0.04) + max(max(p1050, p1051), p1052));
    if (v528)
    {
      float4 v1174 = Fload4(t246, (min(v530, 0xae00000u) + 432u));
      p1180 = v1174.x;
      p1181 = v1174.y;
      p1182 = v1174.z;
      p1183 = v1174.w;
    }
    else
    {
      float4 v1166 = Fload4(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (432u + v538));
      p1180 = v1166.x;
      p1181 = v1166.y;
      p1182 = v1166.z;
      p1183 = v1166.w;
    }
    float v1187 = (1.0 / (p1180 - p1181));
    float v1196 = saturate((((1.0 - v375.x) - p1181) * asfloat((isinf(v1187) ? (0x7fffffffu & asuint(v1187)) : asuint(v1187)))));
    float v1200 = (1.0 / mad(0.04, f16tof32((asuint(p1182) & 65535u)), (-0.04)));
    float v1209 = ((1.0 - saturate((v1163 * asfloat((isinf(v1200) ? (0x7fffffffu & asuint(v1200)) : asuint(v1200)))))) * v1196);
    float v1219 = (((2u > ((uint)(-3) + v213)) && (1u == ubfe(1u, 4u, p1141))) ? mad(saturate((p1142 + p1142)), (-v1209), v1209) : v1209);
    if ((2u != v213))
    {
      float v1233 = ((1u == ubfe(1u, 3u, p1141)) ? 1.0 : (((0u != (9216u & p1141)) || ((1u == (1u & p1141)) && (0.0 < p1144))) ? 0.0 : v1219));
      float v1235 = saturate((p1143 + v1233));
      float4 v1239 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (380u + v538));
      float v1244 = f16tof32((asuint(v1239.x) >> 16u));
      float v1247 = mad((-v1244), v1244, mad(v232, v232, mad(v229, v229, (v231 * v231))));
      float v1248 = f16tof32(asuint(v1239.x));
      float v1251 = (1.0 / mad(v1248, v1248, (-(v1244 * v1244))));
      float v1257 = (-asfloat((isinf(v1251) ? (0x7fffffffu & asuint(v1251)) : asuint(v1251))));
      float v1269 = mad((-max(0.0, (v583 * (-saturate(((((v1257 == 0.0) || (v1247 == 0.0)) ? 0.0 : (v1257 * v1247)) + 1.0)))))), v585, 1.0);
      uint v1270 = (8u & p1141);
      float v1274 = saturate(((v1269 == 0.0) ? 0.0 : (1.25 * v1269)));
      float v1278 = saturate((mad(v584, v1274, v578) * v602));
      if ((1u == v212))
      {
        uint v1282 = (128u & p1141);
        if ((0u == v1282))
        {
          uint v1286 = (1024u & p1141);
          if ((0u == v1286))
          {
            uint v1290 = (8192u & p1141);
            if ((0u == v1290))
            {
              uint v1294 = (44u & p1141);
              float v1297 = saturate((1.428571 * v602));
              float v1301 = mad(mad(v1297, 0.36, (-0.9)), v1297, 1.5);
              uint v1303 = asuint(((44u == v1294) ? v1301 : asfloat(v1286)));
              uint v1307 = asuint(((44u == v1294) ? ((v1301 * v1297) * v579) : asfloat(v1294)));
              if ((44u == v1294))
              {
                p1361 = v1307;
                p1362 = v1303;
                p1363 = asuint(v18);
                p1364 = asuint(p157);
              }
              else
              {
                float v1310 = saturate(((1u == ubfe(1u, 3u, p1141)) ? v1278 : v602));
                float v1312 = mad(mad(v1310, 0.07, 0.06), v1310, 0.27);
                float v1314 = (v1312 * v1310);
                if ((0u == v1270))
                {
                  float4 v1319 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (424u + v538));
                  float4 v1323 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (448u + v538));
                  float v1330 = (-f16tof32(asuint(v1323.x)));
                  float v1332 = (v1314 + v1330);
                  float v1333 = mad((v1319.y - v1319.x), v1235, v1319.x);
                  float v1335 = (1.0 / (f16tof32((asuint(v1323.x) >> 16u)) + v1330));
                  uint v1337 = (0x7fffffffu & asuint(v1335));
                  uint v1339 = (isinf(v1335) ? v1337 : asuint(v1335));
                  float v1349 = (v579 * saturate((saturate((((asfloat(v1339) == 0.0) || (v1332 == 0.0)) ? 0.0 : (asfloat(v1339) * v1332))) * v1333)));
                  p1352 = max(0.0, v1349);
                  p1353 = asuint(v1333);
                  p1354 = v1339;
                  p1355 = v1337;
                }
                else
                {
                  p1352 = v1314;
                  p1353 = asuint(v1312);
                  p1354 = asuint(v18);
                  p1355 = asuint(p157);
                }
                p1361 = asuint(((0u == v1270) ? p1352 : (v579 * p1352)));
                p1362 = p1353;
                p1363 = p1354;
                p1364 = p1355;
              }
              p1366 = p1361;
              p1367 = p1362;
              p1368 = p1363;
              p1369 = p1364;
            }
            else
            {
              p1366 = v1290;
              p1367 = v1286;
              p1368 = asuint(v18);
              p1369 = asuint(p157);
            }
            float v1371 = saturate((1.428571 * v602));
            float v1375 = mad(mad(v1371, 0.36, (-0.9)), v1371, 1.5);
            p1383 = asuint(((0u == v1290) ? asfloat(p1366) : ((v1375 * v1371) * v579)));
            p1384 = asuint(((0u == v1290) ? asfloat(p1367) : v1375));
            p1385 = p1368;
            p1386 = p1369;
          }
          else
          {
            p1383 = 0u;
            p1384 = v1286;
            p1385 = asuint(v18);
            p1386 = asuint(p157);
          }
          p1388 = p1383;
          p1389 = p1384;
          p1390 = p1385;
          p1391 = p1386;
        }
        else
        {
          p1388 = v1282;
          p1389 = asuint(v14);
          p1390 = asuint(v18);
          p1391 = asuint(p157);
        }
        p1397 = asuint(((0u == v1282) ? asfloat(p1388) : (v579 * v602)));
        p1398 = p1389;
        p1399 = p1390;
        p1400 = p1391;
      }
      else
      {
        p1397 = asuint(v1274);
        p1398 = asuint(v14);
        p1399 = asuint(v18);
        p1400 = asuint(p157);
      }
      if ((1u == v212))
      {
        p2091 = p508;
        p2092 = p509;
        p2093 = v1157;
        p2094 = v1158;
        p2095 = v1159;
        p2096 = p510;
        p2097 = p1397;
      }
      else
      {
        float4 v1403 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (476u + v538));
        float v1407 = f16tof32((asuint(v1403.x) >> 16u));
        if ((v1235 < v1407))
        {
          uint v1412 = (72u & asuint(v41.y));
          if (((0u != v1412) ? false : !(2u > ((uint)(-3) + v213))))
          {
            p1533 = v1412;
            p1534 = p1398;
            p1535 = p1399;
            p1536 = p1400;
            p1537 = asuint(p148);
            p1538 = p160;
            p1539 = v16;
          }
          else
          {
            uint v1417 = (9344u & p1141);
            if (!(0u == v1417))
            {
              p1478 = v1417;
              p1479 = p509;
              p1480 = p510;
              p1481 = p508;
              p1482 = asuint(p148);
              p1483 = p160;
              p1484 = v16;
            }
            else
            {
              float v1426 = f16tof32((asuint(p1182) >> 16u));
              float v1431 = mad(0.0721, asfloat(p509), mad(0.2125, asfloat(p508), ((asfloat(p510) == 0.0) ? 0.0 : (0.7154 * asfloat(p510)))));
              float4 v1433 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (416u + v538));
              float v1439 = (-f16tof32(asuint(p1183)));
              float v1444 = (v1278 + v1439);
              float v1445 = (1.0 / (f16tof32((asuint(p1183) >> 16u)) + v1439));
              float v1448 = mad(mad(v1431, (v1433.x - v1433.y), (v1433.y + (-v1426))), v1235, (v1426 + (-1.0)));
              uint v1449 = (0x7fffffffu & asuint(v1445));
              float v1452 = asfloat((isinf(v1445) ? v1449 : asuint(v1445)));
              float v1459 = mad(saturate((((v1452 == 0.0) || (v1444 == 0.0)) ? 0.0 : (v1452 * v1444))), v1448, 1.0);
              p1478 = asuint(v1459);
              p1479 = asuint((((v1459 == 0.0) || (asfloat(p509) == 0.0)) ? 0.0 : (v1459 * asfloat(p509))));
              p1480 = asuint((((v1459 == 0.0) || (asfloat(p510) == 0.0)) ? 0.0 : (v1459 * asfloat(p510))));
              p1481 = asuint((((v1459 == 0.0) || (asfloat(p508) == 0.0)) ? 0.0 : (v1459 * asfloat(p508))));
              p1482 = v1449;
              p1483 = v1448;
              p1484 = v1444;
            }
            if (!(0u == v1270))
            {
              p1524 = p1478;
              p1525 = p1482;
              p1526 = p1483;
            }
            else
            {
              float4 v1489 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (424u + v538));
              float4 v1493 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (448u + v538));
              float v1500 = (-f16tof32(asuint(v1493.x)));
              float v1503 = (1.0 / (f16tof32((asuint(v1493.x) >> 16u)) + v1500));
              float v1508 = (v1278 + v1500);
              float v1509 = asfloat((isinf(v1503) ? (0x7fffffffu & asuint(v1503)) : asuint(v1503)));
              float v1515 = saturate((((v1509 == 0.0) || (v1508 == 0.0)) ? 0.0 : (v1509 * v1508)));
              p1524 = asuint(max(0.0, (v579 * saturate((v1515 * mad((v1489.y - v1489.x), v1235, v1489.x))))));
              p1525 = asuint(v1515);
              p1526 = v1508;
            }
            p1533 = asuint(((0u == v1270) ? asfloat(p1524) : (v579 * v604)));
            p1534 = p1479;
            p1535 = p1480;
            p1536 = p1481;
            p1537 = p1525;
            p1538 = p1526;
            p1539 = p1484;
          }
          if (((0u != v1412) || (2u > ((uint)(-3) + v213))))
          {
            p1960 = v1157;
            p1961 = v1158;
            p1962 = v1159;
            p1963 = p1533;
            p1964 = p1534;
            p1965 = p1535;
            p1966 = p1536;
            p1967 = v579;
            p1968 = v1278;
            p1969 = v1235;
          }
          else
          {
            if (v528)
            {
              uint v1558 = min(v530, 0xae00000u);
              float4 v1560 = Fload4(t246, (v1558 + 148u));
              float4 v1566 = Fload2(t246, (v1558 + 164u));
              float4 v1570 = Fload2(t246, (v1558 + 480u));
              p1574 = v1570.x;
              p1575 = v1570.y;
              p1576 = v1560.x;
              p1577 = v1560.y;
              p1578 = v1560.z;
              p1579 = v1560.w;
              p1580 = v1566.x;
              p1581 = v1566.y;
            }
            else
            {
              float4 v1546 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (480u + v538));
              float4 v1549 = Fload4(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (148u + v538));
              float4 v1554 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (164u + v538));
              p1574 = v1546.x;
              p1575 = v1546.y;
              p1576 = v1549.x;
              p1577 = v1549.y;
              p1578 = v1549.z;
              p1579 = v1549.w;
              p1580 = v1554.x;
              p1581 = v1554.y;
            }
            float v1586 = f16tof32((asuint(p1574) & 65535u));
            float v1587 = f16tof32((asuint(p1575) >> 16u));
            float4 v1598 = H_2D(min(Uload1(t252, (v52 + 596u)).x, 0xf423fu)).SampleLevel(s1, float2(mad(v235, v1586, v1587), mad(v238, v1586, v1587)), 0.0);
            float v1603 = mad(v238, p1577, p1580);
            float v1605 = saturate(mad(v241, p1578, p1581));
            float4 v1614 = H_2D(min(Uload1(t252, (v52 + 572u)).x, 0xf423fu)).SampleCmpLevelZero(s2, float2(mad(v235, p1576, p1579), v1603), v1605);
            float v1616 = (v1598.x * v1614.x);
            if ((0.0 != v1616))
            {
              float v1629 = ((v1616 * saturate((4.9999995 * ((-0.4) + abs(v1159))))) * (1.0 - saturate((0.1 * ((-10.0) + v226)))));
              float4 v1631 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (496u + v538));
              float v1635 = f16tof32((asuint(v1631.x) & 65535u));
              if ((0.0 < (v1629 * ((v1629 < mad((-0.95), (!(0.0 <= v1635) ? v602 : v1635), 1.0)) ? 0.0 : 1.0))))
              {
                float v1656 = mad((1.0 - v189), 2.0, (-1.0));
                float v1657 = mad(((1.5 + p1539) * 2.0), p151, (-1.0));
                float v1658 = mad((asfloat(p1535) + asfloat(p1535)), p151, (-1.0));
                float v1659 = mad(mad((-p152), (1.5 + asfloat(p1534)), 1.0), 2.0, (-1.0));
                float4 v1663 = H_2D(min(v36.z, 0xf423fu)).Load(uint3((1u + v12), v13, 0u));
                float4 v1665 = H_2D(min(v36.z, 0xf423fu)).Load(uint3(v12, (1u + v13), 0u));
                float v1680 = (1.0 / (v191 - v1663.x));
                float v1681 = (1.0 / (v191 - v1665.x));
                float v1686 = (((p153 == 0.0) || (v1680 == 0.0)) ? 0.0 : (p153 * v1680));
                float v1690 = (((p153 == 0.0) || (v1681 == 0.0)) ? 0.0 : (p153 * v1681));
                float v1692 = mad(v1686, mad(p158, v1657, mad(p159, v1656, p1538)), (-v231));
                float v1694 = mad(v1686, mad(p155, v1657, mad(p156, v1656, asfloat(p1536))), (-v229));
                float v1696 = mad(v1686, mad(p146, v1657, mad(p147, v1656, asfloat(p1537))), (-v232));
                float v1697 = mad(v1598.z, 2.0, (-1.0));
                float v1698 = mad(v1690, mad(p158, v1658, mad(p159, v1659, p1538)), (-v231));
                float v1699 = mad(v1690, mad(p155, v1658, mad(p156, v1659, asfloat(p1536))), (-v229));
                float v1701 = mad(v1690, mad(p146, v1658, mad(p147, v1659, asfloat(p1537))), (-v232));
                float v1702 = mad(v1598.y, 2.0, (-1.0));
                float v1708 = f16tof32((asuint(p1575) & 65535u));
                float v1709 = f16tof32(asuint(p1575));
                float v1717 = rsqrt(mad(v1696, v1696, mad(v1694, v1694, (v1692 * v1692))));
                float v1718 = rsqrt(mad(v1701, v1701, mad(v1699, v1699, (v1698 * v1698))));
                float v1723 = (((v1717 == 0.0) || (v1696 == 0.0)) ? 0.0 : (v1717 * v1696));
                float v1727 = (((v1717 == 0.0) || (v1694 == 0.0)) ? 0.0 : (v1717 * v1694));
                float v1731 = (((v1717 == 0.0) || (v1692 == 0.0)) ? 0.0 : (v1717 * v1692));
                float v1736 = (((v1718 == 0.0) || (v1699 == 0.0)) ? 0.0 : (v1718 * v1699));
                float v1740 = (((v1718 == 0.0) || (v1701 == 0.0)) ? 0.0 : (v1718 * v1701));
                float v1744 = (((v1718 == 0.0) || (v1698 == 0.0)) ? 0.0 : (v1718 * v1698));
                float v1756 = mad(v1740, v1727, (-(((v1736 == 0.0) || (v1723 == 0.0)) ? 0.0 : (v1736 * v1723))));
                float v1763 = mad(v1744, v1723, (-(((v1740 == 0.0) || (v1731 == 0.0)) ? 0.0 : (v1740 * v1731))));
                float v1766 = mad(v1736, v1731, (-(((v1744 == 0.0) || (v1727 == 0.0)) ? 0.0 : (v1744 * v1727))));
                float v1769 = rsqrt(mad(v1766, v1766, mad(v1763, v1763, (v1756 * v1756))));
                float v1774 = (((v1756 == 0.0) || (v1769 == 0.0)) ? 0.0 : (v1756 * v1769));
                float v1778 = (((v1763 == 0.0) || (v1769 == 0.0)) ? 0.0 : (v1763 * v1769));
                float v1782 = (((v1766 == 0.0) || (v1769 == 0.0)) ? 0.0 : (v1766 * v1769));
                float v1786 = rsqrt(mad(v1782, v1782, mad(v1778, v1778, (v1774 * v1774))));
                float v1791 = (((v1782 == 0.0) || (v1786 == 0.0)) ? 0.0 : (v1782 * v1786));
                float v1795 = (((v1774 == 0.0) || (v1786 == 0.0)) ? 0.0 : (v1774 * v1786));
                float v1799 = (((v1778 == 0.0) || (v1786 == 0.0)) ? 0.0 : (v1778 * v1786));
                float v1807 = ((0.0 <= v1791) ? 1.0 : (-1.0));
                float v1813 = (((v1807 == 0.0) || (v1799 == 0.0)) ? 0.0 : (v1807 * v1799));
                float v1815 = (1.0 / mad(v1782, v1786, v1807));
                float v1816 = rsqrt(mad(v1791, v1791, mad(v1799, v1799, (v1795 * v1795))));
                float v1821 = (((v1795 == 0.0) || (v1815 == 0.0)) ? 0.0 : (v1795 * v1815));
                float v1825 = sqrt(max(0.0001, mad((-v1702), v1702, mad((-v1697), v1697, 1.0))));
                float v1829 = (((v1821 == 0.0) || (v1799 == 0.0)) ? 0.0 : (v1821 * v1799));
                float v1831 = mad(v1821, v1795, (-v1807));
                float v1832 = mad((((v1815 == 0.0) || (v1799 == 0.0)) ? 0.0 : (v1815 * v1799)), v1813, (-1.0));
                float v1843 = (((v1807 == 0.0) || (v1829 == 0.0)) ? 0.0 : (v1807 * v1829));
                float v1850 = rsqrt(mad(v1795, v1795, mad(v1829, v1829, (v1831 * v1831))));
                float v1851 = rsqrt(mad(v1813, v1813, mad(v1832, v1832, (v1843 * v1843))));
                float v1856 = (((v1850 == 0.0) || (v1831 == 0.0)) ? 0.0 : (v1850 * v1831));
                float v1859 = (((v1850 == 0.0) || (v1829 == 0.0)) ? 0.0 : (v1850 * v1829));
                float v1862 = (((v1850 == 0.0) || (v1795 == 0.0)) ? 0.0 : (v1850 * v1795));
                float v1868 = (((1.0 < v1708) || (1.0 > v1708)) ? (v1709 * v1697) : v1697);
                float v1886 = (((1.0 < v1708) || (1.0 > v1708)) ? (v1709 * v1702) : v1702);
                float v1887 = mad((((v1851 == 0.0) || (v1843 == 0.0)) ? 0.0 : (v1851 * v1843)), v1886, (((v1856 == 0.0) || (v1868 == 0.0)) ? 0.0 : (v1856 * v1868)));
                float v1892 = mad((((v1832 == 0.0) || (v1851 == 0.0)) ? 0.0 : (v1832 * v1851)), v1886, (((v1859 == 0.0) || (v1868 == 0.0)) ? 0.0 : (v1859 * v1868)));
                float v1897 = mad((((v1816 == 0.0) || (v1795 == 0.0)) ? 0.0 : (v1816 * v1795)), v1825, v1887);
                float v1898 = mad((((v1851 == 0.0) || (v1813 == 0.0)) ? 0.0 : (v1851 * v1813)), v1886, (((v1862 == 0.0) || (v1868 == 0.0)) ? 0.0 : (v1862 * v1868)));
                float v1899 = mad((((v1816 == 0.0) || (v1799 == 0.0)) ? 0.0 : (v1816 * v1799)), v1825, v1892);
                float v1901 = mad((((v1816 == 0.0) || (v1791 == 0.0)) ? 0.0 : (v1816 * v1791)), v1825, v1898);
                float v1904 = rsqrt(mad(v1901, v1901, mad(v1899, v1899, (v1897 * v1897))));
                float v1909 = (((v1897 == 0.0) || (v1904 == 0.0)) ? 0.0 : (v1897 * v1904));
                float v1913 = (((v1899 == 0.0) || (v1904 == 0.0)) ? 0.0 : (v1899 * v1904));
                float v1917 = (((v1901 == 0.0) || (v1904 == 0.0)) ? 0.0 : (v1901 * v1904));
                float v1921 = rsqrt(mad(v1917, v1917, mad(v1913, v1913, (v1909 * v1909))));
                float v1926 = (((v1921 == 0.0) || (v1909 == 0.0)) ? 0.0 : (v1921 * v1909));
                float v1930 = (((v1921 == 0.0) || (v1913 == 0.0)) ? 0.0 : (v1921 * v1913));
                float v1934 = (((v1921 == 0.0) || (v1917 == 0.0)) ? 0.0 : (v1921 * v1917));
                float v1938 = rsqrt(mad(v1934, v1934, mad(v1930, v1930, (v1926 * v1926))));
                p1953 = (((v1938 == 0.0) || (v1930 == 0.0)) ? 0.0 : (v1938 * v1930));
                p1954 = (((v1938 == 0.0) || (v1926 == 0.0)) ? 0.0 : (v1938 * v1926));
                p1955 = (((v1938 == 0.0) || (v1934 == 0.0)) ? 0.0 : (v1938 * v1934));
                p1956 = 0x3f000000u;
                p1957 = v1635;
              }
              else
              {
                p1953 = v1157;
                p1954 = v1158;
                p1955 = v1159;
                p1956 = 0u;
                p1957 = v1635;
              }
            }
            else
            {
              p1953 = v1157;
              p1954 = v1158;
              p1955 = v1159;
              p1956 = 0u;
              p1957 = v1603;
            }
            p1960 = p1953;
            p1961 = p1954;
            p1962 = p1955;
            p1963 = p1956;
            p1964 = p509;
            p1965 = p510;
            p1966 = p508;
            p1967 = v1598.z;
            p1968 = p1957;
            p1969 = v1605;
          }
          p1971 = p1966;
          p1972 = p1964;
          p1973 = p1960;
          p1974 = p1961;
          p1975 = p1962;
          p1976 = p1965;
          p1977 = p1963;
          p1978 = p1967;
          p1979 = p1968;
          p1980 = p1969;
        }
        else
        {
          p1971 = p508;
          p1972 = p509;
          p1973 = v1157;
          p1974 = v1158;
          p1975 = v1159;
          p1976 = p510;
          p1977 = asuint(v1407);
          p1978 = v579;
          p1979 = v1278;
          p1980 = v1235;
        }
        if ((v1235 < v1407))
        {
          p2091 = p1971;
          p2092 = p1972;
          p2093 = p1973;
          p2094 = p1974;
          p2095 = p1975;
          p2096 = p1976;
          p2097 = p1977;
        }
        else
        {
          uint v1982 = (9344u & p1141);
          if ((0u == v1982))
          {
            float v1991 = f16tof32((asuint(p1182) >> 16u));
            float v1996 = mad(0.0721, asfloat(p1972), mad(0.2125, asfloat(p1971), ((asfloat(p1976) == 0.0) ? 0.0 : (0.7154 * asfloat(p1976)))));
            float4 v1998 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (416u + v538));
            float v2004 = (-f16tof32(asuint(p1183)));
            float v2009 = (p1979 + v2004);
            float v2010 = (1.0 / (f16tof32((asuint(p1183) >> 16u)) + v2004));
            float v2017 = asfloat((isinf(v2010) ? (0x7fffffffu & asuint(v2010)) : asuint(v2010)));
            float v2024 = mad(saturate((((v2017 == 0.0) || (v2009 == 0.0)) ? 0.0 : (v2017 * v2009))), mad(mad(v1996, (v1998.x - v1998.y), (v1998.y + (-v1991))), p1980, (v1991 + (-1.0))), 1.0);
            p2042 = asuint((((v2024 == 0.0) || (asfloat(p1971) == 0.0)) ? 0.0 : (v2024 * asfloat(p1971))));
            p2043 = asuint((((v2024 == 0.0) || (asfloat(p1972) == 0.0)) ? 0.0 : (v2024 * asfloat(p1972))));
            p2044 = asuint((((v2024 == 0.0) || (asfloat(p1976) == 0.0)) ? 0.0 : (v2024 * asfloat(p1976))));
            p2045 = asuint(v2024);
          }
          else
          {
            p2042 = p1971;
            p2043 = p1972;
            p2044 = p1976;
            p2045 = v1982;
          }
          if ((0u == v1270))
          {
            float4 v2050 = Fload2(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (424u + v538));
            float4 v2054 = Fload1(H_Raw(min((v528 ? 0x9423fu : Uload1(t252, (v52 + 88u)).x), 0xf423fu)), (448u + v538));
            float v2061 = (-f16tof32(asuint(v2054.x)));
            float v2064 = (1.0 / (f16tof32((asuint(v2054.x) >> 16u)) + v2061));
            float v2069 = (p1979 + v2061);
            float v2070 = asfloat((isinf(v2064) ? (0x7fffffffu & asuint(v2064)) : asuint(v2064)));
            float v2077 = (saturate((((v2070 == 0.0) || (v2069 == 0.0)) ? 0.0 : (v2070 * v2069))) * mad((v2050.y - v2050.x), p1980, v2050.x));
            p2083 = asuint(max(0.0, (p1978 * saturate(v2077))));
          }
          else
          {
            p2083 = p2045;
          }
          p2091 = p2042;
          p2092 = p2043;
          p2093 = p1973;
          p2094 = p1974;
          p2095 = p1975;
          p2096 = p2044;
          p2097 = asuint(((0u == v1270) ? asfloat(p2083) : (p1978 * v604)));
        }
      }
    }
    else
    {
      p2091 = p508;
      p2092 = p509;
      p2093 = v1157;
      p2094 = v1158;
      p2095 = v1159;
      p2096 = p510;
      p2097 = 0u;
    }
    p2100 = p2091;
    p2101 = p2092;
    p2102 = p2093;
    p2103 = p2094;
    p2104 = p2095;
    p2105 = p2096;
    p2106 = p2097;
  }
  uint v2109 = (((0u != p511) || (0.02 < v604)) ? 1u : 0u);
  if (v1057)
  {
    p2745 = v435;
    p2746 = p1050;
    p2747 = p1051;
    p2748 = p1052;
    p2749 = v604;
    p2750 = v375.x;
    p2751 = p1142;
    p2752 = p2100;
    p2753 = p2101;
    p2754 = p2105;
    p2755 = v209;
    p2756 = p2106;
    p2757 = v235;
    p2758 = v622;
    p2759 = v620;
    p2760 = v624;
    p2761 = v629;
    p2762 = 0u;
    p2763 = v2109;
  }
  else
  {
    bool v2121 = (((0u != (((4u != v213) || !(0.0 < p1142)) ? (v629 | v213) : 0u)) || (2u == v213)) ? ((4u != v213) || !(0.0 < p1142)) : ((0u == v627) && ((4u != v213) || !(0.0 < p1142))));
    bool v2122 = (((4u != v213) || !(0.0 < p1142)) && v2121);
    float v2123 = (v2122 ? asfloat(0x7fc00000u) : 0.0);
    // The layer's constants and its noise first: they say for most pixels that the layer cannot reach them, and then its
    // nine depths, the plane through them and the blend are left out.
    Layer layer = (Layer)0;
    bool shows = (v2122);
    if (shows)
    {
      uint wind = Uload1(t252, (v52 + 64u)).x;
      bool in_heap = ((int)wind < (int)0u);
      shows = layer_may(H_Raw(min((v56 ? 0x9423fu : Uload1(t252, (v52 + 96u)).x), 0xf423fu)), v68, H_Raw(min((in_heap ? 0x9423fu : wind), 0xf423fu)),
        in_heap ? (wind << 4u) : t253.Load(min(wind, 0x1fffffu) << 2u), min(Uload1(t252, (v52 + 548u)).x, 0xf423fu),
        float3(v235, v238, v241), saturate(mad(v624, v210, mad(v620, v208, (v622 * v209)))), (-0.08) + max(max(p1050, p1051), p1052), mad(0.0721, asfloat(p2101), mad(0.2125, asfloat(p2100), ((asfloat(p2105) == 0.0) ? 0.0 : (0.7154 * asfloat(p2105))))), layer);
    }
    if (shows)
    {
      float v2127 = (p149 + (-1.0));
      float v2128 = (p150 + (-1.0));
      float v2129 = (float)(int)v13;
      float v2130 = (float)(int)((uint)(-2) + v12);
      float v2131 = (float)(int)v12;
      float v2141 = (float)(int)(2u + v13);
      uint v2142 = (uint)max(min(v2129, 0.0), min(max(v2129, 0.0), v2128));
      float4 v2150 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v2130, 0.0), min(max(v2130, 0.0), v2127)), v2142, 0u));
      float4 v2153 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3(v12, v13, 0u));
      float v2155 = (float)(int)((uint)(-1) + v12);
      float4 v2161 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v2155, 0.0), min(max(v2155, 0.0), v2127)), v2142, 0u));
      float v2164 = (float)(int)(1u + v12);
      float4 v2170 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v2164, 0.0), min(max(v2164, 0.0), v2127)), v2142, 0u));
      float v2173 = (float)(int)(2u + v12);
      uint v2183 = (uint)max(min(v2131, 0.0), min(max(v2131, 0.0), v2127));
      float4 v2184 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3((uint)max(min(v2173, 0.0), min(max(v2173, 0.0), v2127)), v2142, 0u));
      float v2187 = (float)(int)((uint)(-2) + v13);
      float4 v2193 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3(v2183, (uint)max(min(v2187, 0.0), min(max(v2187, 0.0), v2128)), 0u));
      float v2196 = (float)(int)((uint)(-1) + v13);
      float4 v2202 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3(v2183, (uint)max(min(v2196, 0.0), min(max(v2196, 0.0), v2128)), 0u));
      float v2205 = (float)(int)(1u + v13);
      float4 v2216 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3(v2183, (uint)max(min(v2205, 0.0), min(max(v2205, 0.0), v2128)), 0u));
      float4 v2218 = H_2D(min(Uload1(t252, (v52 + 440u)).x, 0xf423fu)).Load(uint3(v2183, (uint)max(min(v2141, 0.0), min(max(v2141, 0.0), v2128)), 0u));
      uint v2240 = (0x7fffffffu & asuint((((v2193.x * v2202.x) * (1.0 / mad(v2193.x, 2.0, (-v2202.x)))) + (-v2153.x))));
      uint v2250 = (0x7fffffffu & asuint((((v2216.x * v2218.x) * (1.0 / mad(v2218.x, 2.0, (-v2216.x)))) + (-v2153.x))));
      float v2254 = mad(mad((v2129 + 0.5), (-2.0), 0.0), p152, 1.0);
      float v2255 = (1.0 / (v191 - v2153.x));
      float v2256 = mad(((v2131 + 0.5) * 2.0), p151, (-1.0));
      float v2257 = (p156 * v2254);
      float v2258 = (p159 * v2254);
      float v2259 = (p147 * v2254);
      float v2260 = (p155 * v2256);
      float v2267 = (((p153 == 0.0) || (v2255 == 0.0)) ? 0.0 : (p153 * v2255));
      float v2268 = (p157 + mad(p155, v2256, v2257));
      float v2269 = (p160 + mad(p158, v2256, v2258));
      float v2270 = (p158 * v2256);
      float v2271 = (p146 * v2256);
      float v2277 = (((v2267 == 0.0) || (v2268 == 0.0)) ? 0.0 : (v2267 * v2268));
      float v2281 = (((v2267 == 0.0) || (v2269 == 0.0)) ? 0.0 : (v2267 * v2269));
      float v2282 = (p148 + mad(p146, v2256, v2259));
      float v2286 = (((v2267 == 0.0) || (v2282 == 0.0)) ? 0.0 : (v2267 * v2282));
      bool v2289 = (abs((((v2150.x * v2161.x) * (1.0 / mad(v2150.x, 2.0, (-v2161.x)))) + (-v2153.x))) < abs((((v2170.x * v2184.x) * (1.0 / mad(v2184.x, 2.0, (-v2170.x)))) + (-v2153.x))));
      if (v2289)
      {
        float v2295 = (1.0 / (v191 - v2161.x));
        float v2296 = mad(((v2155 + 0.5) * 2.0), p151, (-1.0));
        float v2297 = mad(p146, v2296, v2259);
        float v2299 = mad(p155, v2296, v2257);
        float v2300 = mad(p158, v2296, v2258);
        float v2307 = (-(((p153 == 0.0) || (v2295 == 0.0)) ? 0.0 : (p153 * v2295)));
        p2312 = mad((p157 + v2299), v2307, v2277);
        p2313 = mad((p160 + v2300), v2307, v2281);
        p2314 = mad((p148 + v2297), v2307, v2286);
        p2315 = v2299;
        p2316 = v2300;
        p2317 = v2297;
      }
      else
      {
        p2312 = v2164;
        p2313 = v2155;
        p2314 = v2170.x;
        p2315 = v2257;
        p2316 = v2258;
        p2317 = v2259;
      }
      if (v2289)
      {
        p2342 = p2312;
        p2343 = p2313;
        p2344 = p2314;
      }
      else
      {
        float v2322 = (1.0 / (v191 - p2314));
        float v2323 = mad(((p2312 + 0.5) * 2.0), p151, (-1.0));
        float v2331 = (((p153 == 0.0) || (v2322 == 0.0)) ? 0.0 : (p153 * v2322));
        p2342 = mad(v2331, (p157 + mad(p155, v2323, p2315)), (-v2277));
        p2343 = mad(v2331, (p160 + mad(p158, v2323, p2316)), (-v2281));
        p2344 = mad(v2331, (p148 + mad(p146, v2323, p2317)), (-v2286));
      }
      if ((asfloat(v2240) < asfloat(v2250)))
      {
        float v2353 = (1.0 / (v191 - v2202.x));
        float v2354 = mad(((-2.0) * (0.5 + v2196)), p152, 1.0);
        float v2355 = mad(p147, v2354, v2271);
        float v2356 = mad(p159, v2354, v2270);
        float v2357 = mad(p156, v2354, v2260);
        float v2361 = (((p153 == 0.0) || (v2353 == 0.0)) ? 0.0 : (p153 * v2353));
        float v2362 = (p148 + v2355);
        float v2364 = (p157 + v2357);
        p2370 = mad((-v2361), v2364, v2277);
        p2371 = v2361;
        p2372 = mad((-v2361), v2362, v2286);
        p2373 = mad((-v2361), (p160 + v2356), v2281);
        p2374 = v2364;
        p2375 = v2362;
        p2376 = v2356;
        p2377 = v2357;
        p2378 = v2355;
      }
      else
      {
        p2370 = v2277;
        p2371 = v191;
        p2372 = v2286;
        p2373 = v2281;
        p2374 = v2205;
        p2375 = v2216.x;
        p2376 = v2270;
        p2377 = v2260;
        p2378 = v2271;
      }
      if ((asfloat(v2240) < asfloat(v2250)))
      {
        p2403 = p2370;
        p2404 = p2372;
        p2405 = p2373;
      }
      else
      {
        float v2383 = (1.0 / (p2371 - p2375));
        float v2384 = mad(((-2.0) * (0.5 + p2374)), p152, 1.0);
        float v2391 = (((p153 == 0.0) || (v2383 == 0.0)) ? 0.0 : (p153 * v2383));
        p2403 = mad(v2391, (p157 + mad(p156, v2384, p2377)), (-p2370));
        p2404 = mad(v2391, (p148 + mad(p147, v2384, p2378)), (-p2372));
        p2405 = mad(v2391, (p160 + mad(p159, v2384, p2376)), (-p2373));
      }
      float v2414 = ((-0.08) + max(max(p1050, p1051), p1052));
      float v2416 = mad(0.0721, asfloat(p2101), mad(0.2125, asfloat(p2100), ((asfloat(p2105) == 0.0) ? 0.0 : (0.7154 * asfloat(p2105)))));
      p2494 = layer.a.x;
      p2495 = layer.a.y;
      p2496 = layer.a.w;
      p2497 = layer.b.x;
      p2498 = layer.b.y;
      p2499 = layer.up;
      p2500 = layer.k.x;
      p2501 = layer.k.y;
      p2502 = layer.k.z;
      p2503 = layer.k.w;
      p2504 = layer.q.x;
      p2505 = layer.q.y;
      p2506 = layer.q.z;
      p2507 = layer.q.w;
      p2508 = layer.o.x;
      p2509 = layer.o.y;
      float v2517 = mad((p2498 - p2497), saturate((((p2496 == 0.0) || (v241 == 0.0)) ? 0.0 : (p2496 * v241))), p2497);
      float v2523 = mad((-(p2499 * (p2495 * v2517))), p2507, v238);
      float v2525 = mad((-(p2499 * (p2494 * v2517))), p2507, v235);
      float v2541 = mad(p2404, p2343, (-(((p2405 == 0.0) || (p2344 == 0.0)) ? 0.0 : (p2405 * p2344))));
      float4 v2550 = layer.noise;
      float v2558 = mad(p2403, p2344, (-(((p2404 == 0.0) || (p2342 == 0.0)) ? 0.0 : (p2404 * p2342))));
      float v2566 = mad(p2405, p2342, (-(((p2403 == 0.0) || (p2343 == 0.0)) ? 0.0 : (p2403 * p2343))));
      float v2569 = (1.0 / (p2506 - p2505));
      float v2572 = rsqrt(mad(v2566, v2566, mad(v2541, v2541, (v2558 * v2558))));
      float v2581 = (((v2572 == 0.0) || (v2541 == 0.0)) ? 0.0 : (v2572 * v2541));
      float v2585 = (((v2572 == 0.0) || (v2558 == 0.0)) ? 0.0 : (v2572 * v2558));
      float v2589 = (((v2566 == 0.0) || (v2572 == 0.0)) ? 0.0 : (v2566 * v2572));
      float v2590 = (v2416 - p2505);
      float v2595 = asfloat((isinf(v2569) ? (0x7fffffffu & asuint(v2569)) : asuint(v2569)));
      float v2606 = (mad((p2504 + (-1.0)), saturate((((v2595 == 0.0) || (v2590 == 0.0)) ? 0.0 : (v2595 * v2590))), 1.0) * mad((1.0 - p2503), saturate((2.7027028 * v2414)), p2503));
      float v2607 = rsqrt(mad(v2589, v2589, mad(v2585, v2585, (v2581 * v2581))));
      float v2619 = (((v2607 == 0.0) || ((-v2589) == 0.0)) ? 0.0 : (v2607 * (-v2589)));
      float v2624 = (((v2607 == 0.0) || ((-v2585) == 0.0)) ? 0.0 : (v2607 * (-v2585)));
      float v2636 = (((v2607 == 0.0) || ((-v2581) == 0.0)) ? 0.0 : (v2607 * (-v2581)));
      float v2644 = saturate((((p2502 * saturate(mad(p2509, mad(v2550.x, 2.0, (-1.0)), v2606))) * saturate(v2619)) * p2500));
      float v2646 = saturate(mad(v2619, v210, mad(v2636, v208, (((v2624 == 0.0) || (v209 == 0.0)) ? 0.0 : (v2624 * v209)))));
      bool v2650 = (saturate(mad(v624, v210, mad(v620, v208, (((v622 == 0.0) || (v209 == 0.0)) ? 0.0 : (v622 * v209))))) <= saturate((p2501 * v2644)));
      if ((v2650 ? !(v2646 <= v2644) : true))
      {
        p2686 = v2619;
        p2687 = v209;
        p2688 = v2550.x;
        p2689 = 0.0;
        p2690 = 0.0;
        p2691 = 0.0;
        p2692 = 0.0;
      }
      else
      {
        float v2655 = (v209 - v2624);
        float4 v2661 = Fload1(H_Raw(min((v56 ? 0x9423fu : Uload1(t252, (v52 + 96u)).x), 0xf423fu)), (1724u + v68));
        float v2663 = (v2661.x * (v2550.x * v2550.x));
        float v2664 = mad(v2663, v2655, v2624);
        float v2665 = mad(v2663, (v208 - v2636), v2636);
        float v2666 = mad(v2663, (v210 - v2619), v2619);
        float v2670 = rsqrt(mad(v2666, v2666, mad(v2665, v2665, (v2664 * v2664))));
        p2686 = v2666;
        p2687 = v2655;
        p2688 = v2663;
        p2689 = ((v2644 < v2646) ? 0.0 : 1.0);
        p2690 = (((v2665 == 0.0) || (v2670 == 0.0)) ? 0.0 : (v2665 * v2670));
        p2691 = (((v2666 == 0.0) || (v2670 == 0.0)) ? 0.0 : (v2666 * v2670));
        p2692 = (((v2664 == 0.0) || (v2670 == 0.0)) ? 0.0 : (v2664 * v2670));
      }
      if ((0.0 < p2689))
      {
        float v2701 = mad(p2689, (p2692 - v622), v622);
        float v2703 = mad(p2689, (p2690 - v620), v620);
        float v2704 = (1.0 - p1051);
        float v2705 = (1.0 - p1052);
        float v2707 = mad(p2689, (p2691 - v624), v624);
        float v2710 = mad((-p2689), asfloat(p2106), asfloat(p2106));
        float v2720 = rsqrt(mad(v2707, v2707, mad(v2703, v2703, (v2701 * v2701))));
        p2745 = mad(p2689, v386.w, v435);
        p2746 = mad(p2689, (1.0 - p1050), p1050);
        p2747 = mad(p2689, v2704, p1051);
        p2748 = mad(p2689, v2705, p1052);
        p2749 = v2710;
        p2750 = mad(p2689, (1.0 - v375.x), v375.x);
        p2751 = v2720;
        p2752 = asuint(mad((-p2689), asfloat(p2100), asfloat(p2100)));
        p2753 = asuint(mad((-p2689), asfloat(p2101), asfloat(p2101)));
        p2754 = asuint(mad((-p2689), asfloat(p2105), asfloat(p2105)));
        p2755 = v2704;
        p2756 = asuint(v2710);
        p2757 = v2705;
        p2758 = (((v2720 == 0.0) || (v2701 == 0.0)) ? 0.0 : (v2720 * v2701));
        p2759 = (((v2720 == 0.0) || (v2703 == 0.0)) ? 0.0 : (v2720 * v2703));
        p2760 = (((v2720 == 0.0) || (v2707 == 0.0)) ? 0.0 : (v2720 * v2707));
        p2761 = (((1u == ubfe(1u, 12u, p1141)) || (1.0 <= p2689)) ? 0u : v629);
        p2762 = 1u;
        p2763 = 1u;
      }
      else
      {
        p2745 = v435;
        p2746 = p1050;
        p2747 = p1051;
        p2748 = p1052;
        p2749 = v604;
        p2750 = v375.x;
        p2751 = p2686;
        p2752 = p2100;
        p2753 = p2101;
        p2754 = p2105;
        p2755 = p2687;
        p2756 = p2106;
        p2757 = p2688;
        p2758 = v622;
        p2759 = v620;
        p2760 = v624;
        p2761 = v629;
        p2762 = 0u;
        p2763 = v2109;
      }
    }
    else
    {
      p2745 = v435;
      p2746 = p1050;
      p2747 = p1051;
      p2748 = p1052;
      p2749 = v604;
      p2750 = v375.x;
      p2751 = v2123;
      p2752 = p2100;
      p2753 = p2101;
      p2754 = p2105;
      p2755 = v209;
      p2756 = p2106;
      p2757 = v235;
      p2758 = v622;
      p2759 = v620;
      p2760 = v624;
      p2761 = v629;
      p2762 = 0u;
      p2763 = v2109;
    }
  }
  if ((((0u != p2763) || (0.0 < (3.0 * v386.y))) ? false : !(0.007843138 < v386.x)))
  {
  }
  else
  {
    bool v2772 = ((0u != p2763) || ((0.0 < (3.0 * v386.y)) || (0.007843138 < v386.x)));
    bool v2773 = ((0.0031308 < asfloat(p2752)) && v2772);
    float v2774 = log2(asfloat(p2752));
    float v2779 = (v2773 ? exp2(((v2774 == 0.0) ? 0.0 : (0.41666666 * v2774))) : v386.w);
    float v2786 = (((0.0031308 < asfloat(p2752)) ? false : v2772) ? ((asfloat(p2752) == 0.0) ? 0.0 : (12.92 * asfloat(p2752))) : (v2773 ? mad(v2779, 1.055, (-0.055)) : p2757));
    float v2790 = log2(asfloat(p2754));
    float v2796 = (((0.0031308 < asfloat(p2754)) && v2772) ? mad(exp2(((v2790 == 0.0) ? 0.0 : (0.41666666 * v2790))), 1.055, (-0.055)) : v2779);
    float v2801 = (((0.0031308 < asfloat(p2754)) ? false : v2772) ? ((asfloat(p2754) == 0.0) ? 0.0 : (12.92 * asfloat(p2754))) : v2796);
    float v2805 = log2(asfloat(p2753));
    float v2811 = (((0.0031308 < asfloat(p2753)) && v2772) ? mad(exp2(((v2805 == 0.0) ? 0.0 : (0.41666666 * v2805))), 1.055, (-0.055)) : p2751);
    float v2816 = (((0.0031308 < asfloat(p2753)) ? false : v2772) ? ((asfloat(p2753) == 0.0) ? 0.0 : (12.92 * asfloat(p2753))) : v2811);
    G_store(min(Uload1(t252, (v21 + 44u)).x, 0xf423fu), uint2(v12, v13), float4(v2786, v2801, v2816, (0.003921569 * (float)(((96u & v267) | (((0u != v627) && v2772) ? 128u : 0u)) | p2761))));
  }
  bool v2829 = (((0u != p2762) || v610) ? false : !(0.007843138 < v386.x));
  if ((v637 ? false : v2829))
  {
    p4903 = p481;
  }
  else
  {
    float v2837 = (1.0 / ((abs(p2758) + abs(p2759)) + abs(p2760)));
    float v2849 = saturate((((p2760 == 0.0) || ((-v2837) == 0.0)) ? 0.0 : (p2760 * (-v2837))));
    bool v2856 = ((0u != p2762) || (v610 || (0.007843138 < v386.x)));
    float v2860 = (((0.0 <= (((p2759 == 0.0) || (v2837 == 0.0)) ? 0.0 : (p2759 * v2837))) && (v637 || v2856)) ? v2849 : (-v2849));
    float v2864 = (((0.0 <= (((p2758 == 0.0) || (v2837 == 0.0)) ? 0.0 : (p2758 * v2837))) && (v637 || v2856)) ? v2849 : (-v2849));
    uint v2868 = (uint)mad(2047.5, mad(p2759, v2837, v2860), 2047.5);
    float v2871 = (float)(v2868 & 255u);
    uint v2873 = (((uint)mad(2047.5, mad(p2758, v2837, v2864), 2047.5) << 12u) | v2868);
    float v2874 = (0.003921569 * v2871);
    float v2876 = (float)ubfe(8u, 8u, v2873);
    float v2878 = (float)ubfe(8u, 16u, v2873);
    float v2879 = (0.003921569 * v2876);
    float v2880 = (0.003921569 * v2878);
    if (v637)
    {
      p2898 = p894;
      p2899 = p895;
      p2900 = p896;
      p2901 = p897;
    }
    else
    {
      float4 v2888 = G_load(min(Uload1(t252, (v21 + 48u)).x, 0xf423fu), uint2(v12, v13));
      p2898 = v2888.y;
      p2899 = asuint(v2888.z);
      p2900 = asuint(v2888.w);
      p2901 = asuint(v2888.x);
    }
    uint v2906 = (((uint)v2876 << 8u) | (uint)v2871);
    float v2913 = mad(0.0004884005, (float)(4095u & v2906), (-1.0));
    float v2914 = mad(0.0004884005, (float)ubfe(12u, 12u, (((uint)v2878 << 16u) | v2906)), (-1.0));
    float v2920 = ((1.0 - abs(v2913)) - abs(v2914));
    float v2922 = saturate((-v2920));
    float v2928 = ((((0.0 <= v2913) && (v637 || v2856)) ? (-v2922) : v2922) + v2913);
    float v2929 = ((((0.0 <= v2914) && (v637 || v2856)) ? (-v2922) : v2922) + v2914);
    float v2933 = rsqrt(mad(v2920, v2920, mad(v2928, v2928, (v2929 * v2929))));
    float v2939 = (((v2928 == 0.0) || (v2933 == 0.0)) ? 0.0 : (v2928 * v2933));
    float v2943 = (((v2929 == 0.0) || (v2933 == 0.0)) ? 0.0 : (v2929 * v2933));
    float v2947 = (((v2933 == 0.0) || (v2920 == 0.0)) ? 0.0 : (v2933 * v2920));
    uint v2948 = (5u & p1141);
    if (!(5u == v2948))
    {
      p3299 = p2899;
      p3300 = v2943;
      p3301 = p2900;
      p3302 = v437;
      p3303 = v436;
      p3304 = p2901;
      p3305 = v2948;
      p3306 = asuint(v2933);
      p3307 = p2755;
      p3308 = v638;
      p3309 = v910;
      p3310 = v912;
      p3311 = v914;
    }
    else
    {
      if (v2829)
      {
        p3096 = p2901;
      }
      else
      {
        float v2959 = (((0.0 <= v2947) && v2856) ? 1.0 : (-1.0));
        float v2961 = (((0.0 <= v438) && v2856) ? 1.0 : (-1.0));
        uint v2963 = (uint)mad(asfloat(p2901), 3.9843748, 0.003921569);
        float v2964 = (1.0 / (v2959 + v2947));
        float v2967 = (1.0 / (v2961 + v438));
        float v2974 = (((v2964 == 0.0) || (v2943 == 0.0)) ? 0.0 : (v2964 * v2943));
        float v2981 = (((v2967 == 0.0) || (v437 == 0.0)) ? 0.0 : (v2967 * v437));
        float v2986 = (((v2974 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v2974 * v2939));
        float v2988 = mad(v2974, v2943, (-v2959));
        float v2989 = (0.70710677 * saturate((4.047619 * mad((-0.2509804), (float)v2963, asfloat(p2901)))));
        float v2996 = (((v2981 == 0.0) || (v436 == 0.0)) ? 0.0 : (v2981 * v436));
        float v3001 = (((v2986 == 0.0) || (v2959 == 0.0)) ? 0.0 : (v2986 * v2959));
        float v3006 = (((v2959 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v2959 * v2939));
        float v3007 = sqrt(mad((-v2989), v2989, 1.0));
        float v3009 = (((1u == (1u & v2963)) && v2856) ? v3007 : v2989);
        float v3010 = (v3009 * v2961);
        float v3015 = (((v2961 == 0.0) || (v436 == 0.0)) ? 0.0 : (v2961 * v436));
        float v3021 = (((1u == (1u & v2963)) && v2856) ? v2989 : v3007);
        float v3022 = mad(mad(v2981, v437, (-v2961)), v3021, (((v3010 == 0.0) || (v2996 == 0.0)) ? 0.0 : (v3010 * v2996)));
        float v3039 = mad((((v3015 == 0.0) || (v436 == 0.0)) ? 0.0 : (v3015 * v436)), v2967, (-1.0));
        float v3040 = mad(v3021, v437, (((v3009 == 0.0) || (v3015 == 0.0)) ? 0.0 : (v3009 * v3015)));
        float v3045 = mad(v2996, v3021, (((v3039 == 0.0) || (v3009 == 0.0)) ? 0.0 : (v3039 * v3009)));
        float v3051 = mad(v3040, v2943, mad(v3045, v2986, (((v3022 == 0.0) || (v2988 == 0.0)) ? 0.0 : (v3022 * v2988))));
        float v3056 = mad(v3045, mad((((v3006 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3006 * v2939)), v2964, (-1.0)), (((v3022 == 0.0) || (v3001 == 0.0)) ? 0.0 : (v3022 * v3001)));
        float v3059 = mad(v3040, v3006, v3056);
        float v3071 = (0.015873017 * (float)(int)(uint)(int)(63.0 * min(max(((v3051 == 0.0) ? 0.0 : (1.4142135 * v3051)), (-1.0)), 1.0)));
        float v3074 = (0.015873017 * (float)(int)(uint)(int)(63.0 * min(max(((v3059 == 0.0) ? 0.0 : (1.4142135 * v3059)), (-1.0)), 1.0)));
        bool v3077 = ((0.0 > (v3074 * v3071)) && v2856);
        float v3082 = abs(v3071);
        float v3083 = abs(v3074);
        uint v3090 = ((((v3082 < v3083) ? ((0.0 > (v3074 * v3071)) ? false : v2856) : v3077) ? 1u : 0u) | (((1u == ubfe(1u, 1u, v2963)) && v2856) ? (v3077 ? 0u : 2u) : (v3077 ? 2u : 0u)));
        p3096 = asuint(mad(0.2509804, (float)v3090, (0.24705882 * min(v3082, v3083))));
      }
      float v3099 = (((0.0 <= v2947) && (v637 || v2856)) ? 1.0 : (-1.0));
      float v3105 = (((v3099 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3099 * v2939));
      float v3107 = (1.0 / (v3099 + v2947));
      float v3116 = (((v3107 == 0.0) || (v2943 == 0.0)) ? 0.0 : (v3107 * v2943));
      float v3117 = mad((((v3105 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3105 * v2939)), v3107, (-1.0));
      float v3121 = (((v3116 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3116 * v2939));
      float v3124 = mad(v3116, v2943, (-v3099));
      float v3128 = (((v3121 == 0.0) || (v3099 == 0.0)) ? 0.0 : (v3121 * v3099));
      if (!v637)
      {
        p3165 = asuint(v3105);
        p3166 = asuint(v3121);
        p3167 = v3117;
        p3168 = v638;
        p3169 = v3124;
        p3170 = v3128;
      }
      else
      {
        float v3146 = mad(v914, v3105, mad(v910, v3117, (((v912 == 0.0) || (v3128 == 0.0)) ? 0.0 : (v912 * v3128))));
        float v3148 = mad(v914, v2947, mad(v910, v2939, (((v912 == 0.0) || (v2943 == 0.0)) ? 0.0 : (v912 * v2943))));
        float v3149 = mad(v914, v2943, mad(v910, v3121, (((v912 == 0.0) || (v3124 == 0.0)) ? 0.0 : (v912 * v3124))));
        float v3155 = ((v3146 - v3149) * 0.5);
        float v3158 = (1.0 / ((abs(v3146) + v3148) + abs(v3149)));
        p3165 = asuint(mad(v3155, v3158, 0.5));
        p3166 = asuint(mad(((v3149 + v3146) * 0.5), v3158, 0.5));
        p3167 = v3155;
        p3168 = asuint(v3146);
        p3169 = v3149;
        p3170 = v3148;
      }
      if (v637)
      {
        p3286 = p2899;
        p3287 = v2943;
        p3288 = p2900;
        p3289 = v437;
        p3290 = v436;
        p3291 = p3165;
        p3292 = p3166;
        p3293 = p3168;
        p3294 = v910;
        p3295 = v912;
        p3296 = v914;
      }
      else
      {
        float v3173 = mad(asfloat(p2899), 2.0, (-1.0));
        float v3175 = mad(asfloat(p2900), 2.0, (-1.0));
        float v3178 = ((v3175 + v3173) * 0.5);
        float v3180 = ((v3173 - v3175) * 0.5);
        float v3185 = (((0.0 <= v438) && v2856) ? 1.0 : (-1.0));
        float v3191 = (((v3185 == 0.0) || (v436 == 0.0)) ? 0.0 : (v3185 * v436));
        float v3193 = ((1.0 - abs(v3178)) - abs(v3180));
        float v3195 = (1.0 / (v3185 + v438));
        float v3201 = rsqrt(mad(v3193, v3193, mad(v3178, v3178, (v3180 * v3180))));
        float v3206 = (((v3195 == 0.0) || (v437 == 0.0)) ? 0.0 : (v3195 * v437));
        float v3207 = mad((((v3191 == 0.0) || (v436 == 0.0)) ? 0.0 : (v3191 * v436)), v3195, (-1.0));
        float v3213 = (((v3206 == 0.0) || (v436 == 0.0)) ? 0.0 : (v3206 * v436));
        float v3218 = (((v3201 == 0.0) || (v3193 == 0.0)) ? 0.0 : (v3201 * v3193));
        float v3222 = (((v3201 == 0.0) || (v3178 == 0.0)) ? 0.0 : (v3201 * v3178));
        float v3226 = (((v3201 == 0.0) || (v3180 == 0.0)) ? 0.0 : (v3201 * v3180));
        float v3245 = mad((((v3222 == 0.0) || (v3185 == 0.0)) ? 0.0 : (v3222 * v3185)), v3213, mad(mad(v3206, v437, (-v3185)), v3226, (((v3218 == 0.0) || (v437 == 0.0)) ? 0.0 : (v3218 * v437))));
        float v3246 = mad(v3207, v3222, mad(v3213, v3226, (((v3218 == 0.0) || (v436 == 0.0)) ? 0.0 : (v3218 * v436))));
        float v3247 = mad(v3218, v438, mad(v3222, v3191, (((v3226 == 0.0) || (v437 == 0.0)) ? 0.0 : (v3226 * v437))));
        float v3265 = mad(v3247, asfloat(p3165), mad(v3246, p3167, (((v3245 == 0.0) || (p3170 == 0.0)) ? 0.0 : (v3245 * p3170))));
        float v3266 = mad(v3247, v2947, mad(v3246, v2939, (((v3245 == 0.0) || (v2943 == 0.0)) ? 0.0 : (v3245 * v2943))));
        float v3268 = mad(v3247, v2943, mad(v3246, asfloat(p3166), (((v3245 == 0.0) || (p3169 == 0.0)) ? 0.0 : (v3245 * p3169))));
        float v3273 = ((v3268 + v3265) * 0.5);
        float v3275 = ((v3265 - v3268) * 0.5);
        float v3279 = (1.0 / ((abs(v3265) + v3266) + abs(v3268)));
        p3286 = asuint(v3275);
        p3287 = v3279;
        p3288 = asuint(v3268);
        p3289 = v3273;
        p3290 = v3246;
        p3291 = asuint(mad(v3275, v3279, 0.5));
        p3292 = asuint(mad(v3273, v3279, 0.5));
        p3293 = asuint(v3266);
        p3294 = v3207;
        p3295 = v3213;
        p3296 = v3191;
      }
      p3299 = p3286;
      p3300 = p3287;
      p3301 = p3288;
      p3302 = p3289;
      p3303 = p3290;
      p3304 = p3096;
      p3305 = p3291;
      p3306 = p3292;
      p3307 = p3167;
      p3308 = p3293;
      p3309 = p3294;
      p3310 = p3295;
      p3311 = p3296;
    }
    if ((5u == v2948))
    {
      p4887 = p481;
      p4888 = p2898;
      p4889 = p3304;
      p4890 = p3305;
      p4891 = p3306;
    }
    else
    {
      if (!(12u == (12u & p1141)))
      {
        p3472 = p2898;
        p3473 = p3300;
        p3474 = p3302;
        p3475 = p3303;
        p3476 = v438;
        p3477 = p3304;
        p3478 = v2939;
        p3479 = v2947;
        p3480 = p3306;
        p3481 = p3307;
        p3482 = p3308;
        p3483 = p3309;
      }
      else
      {
        if (v2829)
        {
          p3458 = p2898;
          p3459 = p3300;
          p3460 = p3302;
          p3461 = p3303;
          p3462 = v438;
          p3463 = p3304;
          p3464 = v2939;
          p3465 = v2947;
          p3466 = p3306;
          p3467 = p3307;
          p3468 = p3308;
          p3469 = p3309;
        }
        else
        {
          float v3320 = (0.70710677 * asfloat(p3304));
          uint v3326 = (uint)mad(p2898, 1.9921874, 0.003921569);
          float v3327 = (((0.0 <= v438) && v2856) ? 1.0 : (-1.0));
          float v3331 = sqrt(mad((-v3320), v3320, 1.0));
          float v3337 = (((v3327 == 0.0) || (p3303 == 0.0)) ? 0.0 : (v3327 * p3303));
          float v3338 = (((0.0 <= v2947) && v2856) ? 1.0 : (-1.0));
          float v3340 = (1.0 / (v3327 + v438));
          float v3346 = (1.0 / (v3338 + v2947));
          float v3352 = (((v3338 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3338 * v2939));
          float v3357 = (((v3340 == 0.0) || (p3302 == 0.0)) ? 0.0 : (v3340 * p3302));
          float v3358 = mad((((v3337 == 0.0) || (p3303 == 0.0)) ? 0.0 : (v3337 * p3303)), v3340, (-1.0));
          float v3359 = (((1u == (1u & v3326)) && v2856) ? v3331 : v3320);
          float v3360 = (v3359 * v3327);
          float v3366 = (((v3346 == 0.0) || (p3300 == 0.0)) ? 0.0 : (v3346 * p3300));
          float v3370 = (((v3357 == 0.0) || (p3303 == 0.0)) ? 0.0 : (v3357 * p3303));
          float v3385 = (((v3366 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3366 * v2939));
          float v3391 = mad(v3366, p3300, (-v3338));
          float v3392 = (((1u == (1u & v3326)) && v2856) ? v3320 : v3331);
          float v3393 = mad(v3370, v3392, (((v3358 == 0.0) || (v3359 == 0.0)) ? 0.0 : (v3358 * v3359)));
          float v3394 = mad(mad(v3357, p3302, (-v3327)), v3392, (((v3360 == 0.0) || (v3370 == 0.0)) ? 0.0 : (v3360 * v3370)));
          float v3398 = (((v3385 == 0.0) || (v3338 == 0.0)) ? 0.0 : (v3385 * v3338));
          float v3412 = mad(v3392, p3302, (((v3359 == 0.0) || (v3337 == 0.0)) ? 0.0 : (v3359 * v3337)));
          float v3414 = mad(v3393, mad((((v3352 == 0.0) || (v2939 == 0.0)) ? 0.0 : (v3352 * v2939)), v3346, (-1.0)), (((v3394 == 0.0) || (v3398 == 0.0)) ? 0.0 : (v3394 * v3398)));
          float v3416 = mad(v3412, p3300, mad(v3393, v3385, (((v3394 == 0.0) || (v3391 == 0.0)) ? 0.0 : (v3394 * v3391))));
          float v3417 = mad(v3412, v3352, v3414);
          float v3431 = mad(saturate((2.007874 * mad((-0.5019608), (float)v3326, p2898))), 2.0, (-1.0));
          float v3438 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v3416 == 0.0) ? 0.0 : (1.4142135 * v3416)), (-1.0)), 1.0)));
          float v3439 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v3417 == 0.0) ? 0.0 : (1.4142135 * v3417)), (-1.0)), 1.0)));
          float v3440 = (v3439 * v3438);
          float v3441 = abs(v3438);
          float v3442 = abs(v3439);
          float v3453 = (((0.0 > v3440) ? ((v3441 < v3442) ? false : v2856) : ((v3441 < v3442) && v2856)) ? 1.0 : 0.0);
          p3458 = mad(0.5019608, v3453, mad(0.24901961, (((0.0 > v3440) && v2856) ? (-v3431) : v3431), 0.24901961));
          p3459 = v3438;
          p3460 = v3439;
          p3461 = v3440;
          p3462 = v3393;
          p3463 = asuint(min(v3441, v3442));
          p3464 = v3453;
          p3465 = v3412;
          p3466 = v3326;
          p3467 = v3352;
          p3468 = (((0.0 <= v2947) && v2856) ? 0x3f800000u : 0xbf800000u);
          p3469 = v3385;
        }
        p3472 = p3458;
        p3473 = p3459;
        p3474 = p3460;
        p3475 = p3461;
        p3476 = p3462;
        p3477 = p3463;
        p3478 = p3464;
        p3479 = p3465;
        p3480 = p3466;
        p3481 = p3467;
        p3482 = p3468;
        p3483 = p3469;
      }
      if ((12u == (12u & p1141)))
      {
        p4880 = p481;
        p4881 = p3299;
        p4882 = p3472;
        p4883 = p3301;
        p4884 = p3477;
      }
      else
      {
        uint v3485 = (4u & p1141);
        if (!(0u == v3485))
        {
          p4714 = p3299;
          p4715 = p3472;
          p4716 = p3473;
          p4717 = p3301;
          p4718 = p3475;
          p4719 = p3476;
          p4720 = p3477;
          p4721 = p3478;
          p4722 = p3479;
          p4723 = v3485;
        }
        else
        {
          uint v3489 = (32832u & p1141);
          if (!(32832u == v3489))
          {
            p3654 = v3489;
            p3655 = p3480;
            p3656 = p3481;
            p3657 = p3482;
            p3658 = p3483;
            p3659 = p3310;
            p3660 = p3311;
          }
          else
          {
            if (v2829)
            {
              p3645 = p481;
              p3646 = p3480;
              p3647 = p3481;
              p3648 = p3482;
              p3649 = p3483;
              p3650 = p3310;
              p3651 = p3311;
            }
            else
            {
              float v3499 = (((0.0 <= p3479) && v2856) ? 1.0 : (-1.0));
              uint v3501 = (uint)mad(asfloat(p481), 7.9687495, 0.003921569);
              float v3502 = (1.0 / (v3499 + p3479));
              float v3511 = (((v3502 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v3502 * p3473));
              float v3519 = (((v3511 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3511 * p3478));
              float v3521 = mad(v3511, p3473, (-v3499));
              float v3528 = (((v3519 == 0.0) || (v3499 == 0.0)) ? 0.0 : (v3519 * v3499));
              float v3531 = (((v3499 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3499 * p3478));
              float v3532 = (0.70710677 * saturate((8.225806 * mad((-0.1254902), (float)v3501, asfloat(p481)))));
              float v3535 = sqrt(mad((-v3532), v3532, 1.0));
              float v3539 = (((1u == (1u & v3501)) && v2856) ? v3532 : v3535);
              float v3541 = (((1u == ubfe(1u, 1u, v3501)) && v2856) ? (-v3539) : v3539);
              float v3543 = (((1u == (1u & v3501)) && v2856) ? v3535 : v3532);
              float v3545 = (((1u == ubfe(1u, 2u, v3501)) && v2856) ? (-v3543) : v3543);
              float v3547 = (((0.0 <= p3476) && v2856) ? 1.0 : (-1.0));
              float v3553 = (((v3547 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3547 * p3475));
              float v3554 = (1.0 / (v3547 + p3476));
              float v3563 = mad(v3541, p3474, (((v3545 == 0.0) || (v3553 == 0.0)) ? 0.0 : (v3545 * v3553)));
              float v3568 = (((v3554 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v3554 * p3474));
              float v3569 = mad((((v3553 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3553 * p3475)), v3554, (-1.0));
              float v3572 = (v3545 * v3547);
              float v3576 = (((v3568 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3568 * p3475));
              float v3586 = mad(v3576, v3541, (((v3569 == 0.0) || (v3545 == 0.0)) ? 0.0 : (v3569 * v3545)));
              float v3587 = mad(mad(v3568, p3474, (-v3547)), v3541, (((v3572 == 0.0) || (v3576 == 0.0)) ? 0.0 : (v3572 * v3576)));
              float v3603 = mad(v3563, p3473, mad(v3586, v3519, (((v3587 == 0.0) || (v3521 == 0.0)) ? 0.0 : (v3587 * v3521))));
              float v3604 = mad(v3586, mad((((v3531 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3531 * p3478)), v3502, (-1.0)), (((v3587 == 0.0) || (v3528 == 0.0)) ? 0.0 : (v3587 * v3528)));
              float v3608 = mad(v3563, v3531, v3604);
              float v3621 = (0.032258064 * (float)(int)(uint)(int)(31.0 * min(max(((v3603 == 0.0) ? 0.0 : (1.4142135 * v3603)), (-1.0)), 1.0)));
              float v3624 = (0.032258064 * (float)(int)(uint)(int)(31.0 * min(max(((v3608 == 0.0) ? 0.0 : (1.4142135 * v3608)), (-1.0)), 1.0)));
              uint v3626 = (((0.0 > v3621) && v2856) ? 2u : 0u);
              float v3627 = abs(v3621);
              float v3628 = abs(v3624);
              float v3639 = (float)((v3626 | (((v3627 < v3628) && v2856) ? 1u : 0u)) | (((0.0 > v3624) && v2856) ? 4u : 0u));
              p3645 = asuint(mad(0.1254902, v3639, (0.12156863 * min(v3627, v3628))));
              p3646 = asuint(v3639);
              p3647 = v3621;
              p3648 = v3626;
              p3649 = v3541;
              p3650 = v3563;
              p3651 = v3554;
            }
            p3654 = p3645;
            p3655 = p3646;
            p3656 = p3647;
            p3657 = p3648;
            p3658 = p3649;
            p3659 = p3650;
            p3660 = p3651;
          }
          if ((32832u == v3489))
          {
            p4702 = p3299;
            p4703 = p3472;
            p4704 = p3473;
            p4705 = p3301;
            p4706 = p3475;
            p4707 = p3476;
            p4708 = p3477;
            p4709 = p3478;
            p4710 = p3479;
            p4711 = p3654;
          }
          else
          {
            uint v3662 = (0x10001u & p1141);
            if (!(0x10001u == v3662))
            {
              p3863 = v3662;
              p3864 = p3655;
              p3865 = p3656;
              p3866 = p3657;
              p3867 = p3658;
              p3868 = p3659;
              p3869 = p3660;
            }
            else
            {
              float v3668 = (((0.0 <= p3479) && (v637 || v2856)) ? 1.0 : (-1.0));
              float v3674 = (((v3668 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3668 * p3478));
              float v3676 = (1.0 / (v3668 + p3479));
              float v3685 = (((v3676 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v3676 * p3473));
              float v3686 = mad((((v3674 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3674 * p3478)), v3676, (-1.0));
              float v3690 = (((v3685 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3685 * p3478));
              float v3693 = mad(v3685, p3473, (-v3668));
              float v3697 = (((v3690 == 0.0) || (v3668 == 0.0)) ? 0.0 : (v3690 * v3668));
              if (!((uint)(-1) == p3657))
              {
                p3735 = asuint(v3674);
                p3736 = asuint(v3690);
                p3737 = v3686;
                p3738 = p3657;
                p3739 = v3693;
                p3740 = v3697;
              }
              else
              {
                float v3716 = mad(p3660, v3674, mad(p3658, v3686, (((p3659 == 0.0) || (v3697 == 0.0)) ? 0.0 : (p3659 * v3697))));
                float v3718 = mad(p3660, p3479, mad(p3658, p3478, (((p3659 == 0.0) || (p3473 == 0.0)) ? 0.0 : (p3659 * p3473))));
                float v3719 = mad(p3660, p3473, mad(p3658, v3690, (((p3659 == 0.0) || (v3693 == 0.0)) ? 0.0 : (p3659 * v3693))));
                float v3723 = ((v3716 - v3719) * 0.5);
                float v3726 = (1.0 / ((abs(v3716) + v3718) + abs(v3719)));
                p3735 = asuint(mad(((v3719 + v3716) * 0.5), v3726, 0.5));
                p3736 = asuint(mad(v3723, v3726, 0.5));
                p3737 = v3723;
                p3738 = asuint(v3716);
                p3739 = v3719;
                p3740 = v3718;
              }
              if (((uint)(-1) == p3657))
              {
                p3854 = p3735;
                p3855 = p3736;
                p3856 = p3737;
                p3857 = p3738;
                p3858 = p3658;
                p3859 = p3659;
                p3860 = p3660;
              }
              else
              {
                float v3743 = mad(asfloat(p3299), 2.0, (-1.0));
                float v3745 = mad(asfloat(p3301), 2.0, (-1.0));
                float v3748 = ((v3745 + v3743) * 0.5);
                float v3750 = ((v3743 - v3745) * 0.5);
                float v3755 = (((0.0 <= p3476) && (v637 || v2856)) ? 1.0 : (-1.0));
                float v3761 = (((v3755 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3755 * p3475));
                float v3763 = ((1.0 - abs(v3748)) - abs(v3750));
                float v3765 = (1.0 / (v3755 + p3476));
                float v3771 = rsqrt(mad(v3763, v3763, mad(v3748, v3748, (v3750 * v3750))));
                float v3776 = (((v3765 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v3765 * p3474));
                float v3777 = mad((((v3761 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3761 * p3475)), v3765, (-1.0));
                float v3783 = (((v3776 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3776 * p3475));
                float v3788 = (((v3771 == 0.0) || (v3763 == 0.0)) ? 0.0 : (v3771 * v3763));
                float v3792 = (((v3771 == 0.0) || (v3748 == 0.0)) ? 0.0 : (v3771 * v3748));
                float v3796 = (((v3771 == 0.0) || (v3750 == 0.0)) ? 0.0 : (v3771 * v3750));
                float v3807 = (((v3792 == 0.0) || (v3755 == 0.0)) ? 0.0 : (v3792 * v3755));
                float v3814 = mad(v3807, v3783, mad(mad(v3776, p3474, (-v3755)), v3796, (((v3788 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v3788 * p3474))));
                float v3816 = mad(v3777, v3792, mad(v3783, v3796, (((v3788 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3788 * p3475))));
                float v3829 = mad(v3788, p3476, mad(v3792, v3761, (((v3796 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v3796 * p3474))));
                float v3835 = mad(v3829, asfloat(p3735), mad(v3816, p3737, (((v3814 == 0.0) || (p3740 == 0.0)) ? 0.0 : (v3814 * p3740))));
                float v3838 = mad(v3829, p3473, mad(v3816, asfloat(p3736), (((v3814 == 0.0) || (p3739 == 0.0)) ? 0.0 : (v3814 * p3739))));
                float v3840 = (abs(v3835) + mad(v3829, p3479, mad(v3816, p3478, (((v3814 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v3814 * p3473)))));
                float v3842 = ((v3835 - v3838) * 0.5);
                float v3845 = (1.0 / (v3840 + abs(v3838)));
                p3854 = asuint(mad(((v3838 + v3835) * 0.5), v3845, 0.5));
                p3855 = asuint(mad(v3842, v3845, 0.5));
                p3856 = v3842;
                p3857 = asuint(v3835);
                p3858 = v3814;
                p3859 = v3807;
                p3860 = v3777;
              }
              p3863 = p3854;
              p3864 = p3855;
              p3865 = p3856;
              p3866 = p3857;
              p3867 = p3858;
              p3868 = p3859;
              p3869 = p3860;
            }
            if ((0x10001u == v3662))
            {
              p4691 = p3472;
              p4692 = p3473;
              p4693 = p3475;
              p4694 = p3476;
              p4695 = p3477;
              p4696 = p3478;
              p4697 = p3479;
              p4698 = p3863;
              p4699 = p3864;
            }
            else
            {
              uint v3871 = (32768u & p1141);
              if (!(0u == v3871))
              {
                p4530 = v3871;
                p4531 = p3864;
                p4532 = p3865;
                p4533 = p3866;
              }
              else
              {
                uint v3875 = (128u & p1141);
                if (!(0u == v3875))
                {
                  p4358 = v3875;
                  p4359 = p3864;
                  p4360 = p3865;
                  p4361 = p3866;
                }
                else
                {
                  uint v3879 = (3u & p1141);
                  if (!(3u == v3879))
                  {
                    p4079 = v3879;
                    p4080 = p3864;
                    p4081 = p3865;
                    p4082 = p3866;
                    p4083 = p3867;
                    p4084 = p3868;
                    p4085 = p3869;
                  }
                  else
                  {
                    float v3885 = (((0.0 <= p3479) && (v637 || v2856)) ? 1.0 : (-1.0));
                    float v3891 = (((v3885 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3885 * p3478));
                    float v3893 = (1.0 / (v3885 + p3479));
                    float v3902 = (((v3893 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v3893 * p3473));
                    float v3903 = mad((((v3891 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3891 * p3478)), v3893, (-1.0));
                    float v3907 = (((v3902 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v3902 * p3478));
                    float v3910 = mad(v3902, p3473, (-v3885));
                    float v3914 = (((v3907 == 0.0) || (v3885 == 0.0)) ? 0.0 : (v3907 * v3885));
                    if (!((uint)(-1) == p3866))
                    {
                      p3952 = asuint(v3891);
                      p3953 = asuint(v3907);
                      p3954 = v3903;
                      p3955 = p3866;
                      p3956 = v3910;
                      p3957 = v3914;
                    }
                    else
                    {
                      float v3933 = mad(p3869, v3891, mad(p3867, v3903, (((p3868 == 0.0) || (v3914 == 0.0)) ? 0.0 : (p3868 * v3914))));
                      float v3935 = mad(p3869, p3479, mad(p3867, p3478, (((p3868 == 0.0) || (p3473 == 0.0)) ? 0.0 : (p3868 * p3473))));
                      float v3936 = mad(p3869, p3473, mad(p3867, v3907, (((p3868 == 0.0) || (v3910 == 0.0)) ? 0.0 : (p3868 * v3910))));
                      float v3940 = ((v3933 - v3936) * 0.5);
                      float v3943 = (1.0 / ((abs(v3933) + v3935) + abs(v3936)));
                      p3952 = asuint(mad(((v3936 + v3933) * 0.5), v3943, 0.5));
                      p3953 = asuint(mad(v3940, v3943, 0.5));
                      p3954 = v3940;
                      p3955 = asuint(v3933);
                      p3956 = v3936;
                      p3957 = v3935;
                    }
                    if (((uint)(-1) == p3866))
                    {
                      p4071 = p3952;
                      p4072 = p3953;
                      p4073 = p3955;
                      p4074 = p3867;
                      p4075 = p3868;
                      p4076 = p3869;
                    }
                    else
                    {
                      float v3960 = mad(asfloat(p3299), 2.0, (-1.0));
                      float v3962 = mad(asfloat(p3301), 2.0, (-1.0));
                      float v3965 = ((v3962 + v3960) * 0.5);
                      float v3967 = ((v3960 - v3962) * 0.5);
                      float v3972 = (((0.0 <= p3476) && (v637 || v2856)) ? 1.0 : (-1.0));
                      float v3978 = (((v3972 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3972 * p3475));
                      float v3980 = ((1.0 - abs(v3965)) - abs(v3967));
                      float v3982 = (1.0 / (v3972 + p3476));
                      float v3988 = rsqrt(mad(v3980, v3980, mad(v3965, v3965, (v3967 * v3967))));
                      float v3993 = (((v3982 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v3982 * p3474));
                      float v3994 = mad((((v3978 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3978 * p3475)), v3982, (-1.0));
                      float v4000 = (((v3993 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v3993 * p3475));
                      float v4005 = (((v3988 == 0.0) || (v3980 == 0.0)) ? 0.0 : (v3988 * v3980));
                      float v4009 = (((v3988 == 0.0) || (v3965 == 0.0)) ? 0.0 : (v3988 * v3965));
                      float v4013 = (((v3988 == 0.0) || (v3967 == 0.0)) ? 0.0 : (v3988 * v3967));
                      float v4024 = (((v4009 == 0.0) || (v3972 == 0.0)) ? 0.0 : (v4009 * v3972));
                      float v4031 = mad(v4024, v4000, mad(mad(v3993, p3474, (-v3972)), v4013, (((v4005 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4005 * p3474))));
                      float v4033 = mad(v3994, v4009, mad(v4000, v4013, (((v4005 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4005 * p3475))));
                      float v4046 = mad(v4005, p3476, mad(v4009, v3978, (((v4013 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4013 * p3474))));
                      float v4052 = mad(v4046, asfloat(p3952), mad(v4033, p3954, (((v4031 == 0.0) || (p3957 == 0.0)) ? 0.0 : (v4031 * p3957))));
                      float v4055 = mad(v4046, p3473, mad(v4033, asfloat(p3953), (((v4031 == 0.0) || (p3956 == 0.0)) ? 0.0 : (v4031 * p3956))));
                      float v4057 = (abs(v4052) + mad(v4046, p3479, mad(v4033, p3478, (((v4031 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v4031 * p3473)))));
                      float v4062 = (1.0 / (v4057 + abs(v4055)));
                      p4071 = asuint(mad(((v4055 + v4052) * 0.5), v4062, 0.5));
                      p4072 = asuint(mad(((v4052 - v4055) * 0.5), v4062, 0.5));
                      p4073 = asuint(v4052);
                      p4074 = v4031;
                      p4075 = v4024;
                      p4076 = v3994;
                    }
                    p4079 = p4071;
                    p4080 = p4072;
                    p4081 = p3472;
                    p4082 = p4073;
                    p4083 = p4074;
                    p4084 = p4075;
                    p4085 = p4076;
                  }
                  if ((3u == v3879))
                  {
                    p4353 = p4079;
                    p4354 = p4080;
                    p4355 = p4081;
                  }
                  else
                  {
                    uint v4087 = (4097u & p1141);
                    if (!(4097u == v4087))
                    {
                      p4287 = v4087;
                      p4288 = p4080;
                      p4289 = p4081;
                      p4290 = p4082;
                      p4291 = p4083;
                      p4292 = p4084;
                      p4293 = p4085;
                    }
                    else
                    {
                      float v4093 = (((0.0 <= p3479) && (v637 || v2856)) ? 1.0 : (-1.0));
                      float v4099 = (((v4093 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4093 * p3478));
                      float v4101 = (1.0 / (v4093 + p3479));
                      float v4110 = (((v4101 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v4101 * p3473));
                      float v4111 = mad((((v4099 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4099 * p3478)), v4101, (-1.0));
                      float v4115 = (((v4110 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4110 * p3478));
                      float v4118 = mad(v4110, p3473, (-v4093));
                      float v4122 = (((v4115 == 0.0) || (v4093 == 0.0)) ? 0.0 : (v4115 * v4093));
                      if (!((uint)(-1) == p4082))
                      {
                        p4160 = asuint(v4099);
                        p4161 = asuint(v4115);
                        p4162 = v4111;
                        p4163 = p4082;
                        p4164 = v4118;
                        p4165 = v4122;
                      }
                      else
                      {
                        float v4141 = mad(p4085, v4099, mad(p4083, v4111, (((p4084 == 0.0) || (v4122 == 0.0)) ? 0.0 : (p4084 * v4122))));
                        float v4143 = mad(p4085, p3479, mad(p4083, p3478, (((p4084 == 0.0) || (p3473 == 0.0)) ? 0.0 : (p4084 * p3473))));
                        float v4144 = mad(p4085, p3473, mad(p4083, v4115, (((p4084 == 0.0) || (v4118 == 0.0)) ? 0.0 : (p4084 * v4118))));
                        float v4148 = ((v4141 - v4144) * 0.5);
                        float v4151 = (1.0 / ((abs(v4141) + v4143) + abs(v4144)));
                        p4160 = asuint(mad(((v4144 + v4141) * 0.5), v4151, 0.5));
                        p4161 = asuint(mad(v4148, v4151, 0.5));
                        p4162 = v4148;
                        p4163 = asuint(v4141);
                        p4164 = v4144;
                        p4165 = v4143;
                      }
                      if (((uint)(-1) == p4082))
                      {
                        p4279 = p4160;
                        p4280 = p4161;
                        p4281 = p4163;
                        p4282 = p4083;
                        p4283 = p4084;
                        p4284 = p4085;
                      }
                      else
                      {
                        float v4168 = mad(asfloat(p3299), 2.0, (-1.0));
                        float v4170 = mad(asfloat(p3301), 2.0, (-1.0));
                        float v4173 = ((v4170 + v4168) * 0.5);
                        float v4175 = ((v4168 - v4170) * 0.5);
                        float v4180 = (((0.0 <= p3476) && (v637 || v2856)) ? 1.0 : (-1.0));
                        float v4186 = (((v4180 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4180 * p3475));
                        float v4188 = ((1.0 - abs(v4173)) - abs(v4175));
                        float v4190 = (1.0 / (v4180 + p3476));
                        float v4196 = rsqrt(mad(v4188, v4188, mad(v4173, v4173, (v4175 * v4175))));
                        float v4201 = (((v4190 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4190 * p3474));
                        float v4202 = mad((((v4186 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4186 * p3475)), v4190, (-1.0));
                        float v4208 = (((v4201 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4201 * p3475));
                        float v4213 = (((v4196 == 0.0) || (v4188 == 0.0)) ? 0.0 : (v4196 * v4188));
                        float v4217 = (((v4196 == 0.0) || (v4173 == 0.0)) ? 0.0 : (v4196 * v4173));
                        float v4221 = (((v4196 == 0.0) || (v4175 == 0.0)) ? 0.0 : (v4196 * v4175));
                        float v4232 = (((v4217 == 0.0) || (v4180 == 0.0)) ? 0.0 : (v4217 * v4180));
                        float v4239 = mad(v4232, v4208, mad(mad(v4201, p3474, (-v4180)), v4221, (((v4213 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4213 * p3474))));
                        float v4241 = mad(v4202, v4217, mad(v4208, v4221, (((v4213 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4213 * p3475))));
                        float v4254 = mad(v4213, p3476, mad(v4217, v4186, (((v4221 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4221 * p3474))));
                        float v4260 = mad(v4254, asfloat(p4160), mad(v4241, p4162, (((v4239 == 0.0) || (p4165 == 0.0)) ? 0.0 : (v4239 * p4165))));
                        float v4263 = mad(v4254, p3473, mad(v4241, asfloat(p4161), (((v4239 == 0.0) || (p4164 == 0.0)) ? 0.0 : (v4239 * p4164))));
                        float v4265 = (abs(v4260) + mad(v4254, p3479, mad(v4241, p3478, (((v4239 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v4239 * p3473)))));
                        float v4270 = (1.0 / (v4265 + abs(v4263)));
                        p4279 = asuint(mad(((v4263 + v4260) * 0.5), v4270, 0.5));
                        p4280 = asuint(mad(((v4260 - v4263) * 0.5), v4270, 0.5));
                        p4281 = asuint(v4260);
                        p4282 = v4239;
                        p4283 = v4232;
                        p4284 = v4202;
                      }
                      p4287 = p4279;
                      p4288 = p4280;
                      p4289 = p3472;
                      p4290 = p4281;
                      p4291 = p4282;
                      p4292 = p4283;
                      p4293 = p4284;
                    }
                    if ((4097u == v4087))
                    {
                      p4353 = p4287;
                      p4354 = p4288;
                      p4355 = p4289;
                    }
                    else
                    {
                      if (((0u == (1u & p1141)) || !((uint)(-1) == p4290)))
                      {
                        p4353 = p3299;
                        p4354 = p3301;
                        p4355 = p3472;
                      }
                      else
                      {
                        float v4306 = (1.0 / ((abs(p4292) + abs(p4291)) + abs(p4293)));
                        float v4318 = saturate((((p4293 == 0.0) || ((-v4306) == 0.0)) ? 0.0 : (p4293 * (-v4306))));
                        float v4326 = (((0.0 <= (((p4291 == 0.0) || (v4306 == 0.0)) ? 0.0 : (p4291 * v4306))) && (v637 || v2856)) ? v4318 : (-v4318));
                        float v4330 = (((0.0 <= (((p4292 == 0.0) || (v4306 == 0.0)) ? 0.0 : (p4292 * v4306))) && (v637 || v2856)) ? v4318 : (-v4318));
                        uint v4334 = (uint)mad(2047.5, mad(p4291, v4306, v4326), 2047.5);
                        uint v4337 = (((uint)mad(2047.5, mad(p4292, v4306, v4330), 2047.5) << 12u) | v4334);
                        p4353 = asuint((0.003921569 * (float)ubfe(8u, 8u, v4337)));
                        p4354 = asuint((0.003921569 * (float)ubfe(8u, 16u, v4337)));
                        p4355 = (0.003921569 * (float)(v4334 & 255u));
                      }
                    }
                  }
                  p4358 = p4353;
                  p4359 = p4354;
                  p4360 = p4355;
                  p4361 = p3477;
                }
                if ((0u == v3875))
                {
                  p4524 = p4358;
                  p4525 = p4359;
                  p4526 = p4360;
                  p4527 = p4361;
                }
                else
                {
                  if (v2829)
                  {
                    p4520 = p3472;
                    p4521 = p3477;
                  }
                  else
                  {
                    float v4366 = (0.70710677 * asfloat(p3477));
                    uint v4368 = (uint)(255.0 * p3472);
                    float v4373 = sqrt(saturate(mad((-v4366), v4366, 1.0)));
                    float v4374 = (((0.0 <= p3476) && v2856) ? 1.0 : (-1.0));
                    float v4381 = (((v4374 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4374 * p3475));
                    float v4382 = (1.0 / (v4374 + p3476));
                    bool v4386 = ((1u == ubfe(1u, 4u, v4368)) && v2856);
                    float v4392 = (((v4382 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4382 * p3474));
                    float v4395 = (v4386 ? v4373 : v4366);
                    float v4397 = (((1u == ubfe(1u, 5u, v4368)) && v2856) ? (-v4395) : v4395);
                    float v4405 = (((v4392 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4392 * p3475));
                    float v4407 = (v4386 ? v4366 : v4373);
                    float v4409 = (((1u == ubfe(1u, 6u, v4368)) && v2856) ? (-v4407) : v4407);
                    float v4411 = (v4397 * v4374);
                    float v4413 = mad((((v4381 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4381 * p3475)), v4382, (-1.0));
                    float v4428 = mad(mad(v4392, p3474, (-v4374)), v4409, (((v4411 == 0.0) || (v4405 == 0.0)) ? 0.0 : (v4411 * v4405)));
                    float v4430 = mad(v4405, v4409, (((v4413 == 0.0) || (v4397 == 0.0)) ? 0.0 : (v4413 * v4397)));
                    float v4431 = mad(v4409, p3474, (((v4397 == 0.0) || (v4381 == 0.0)) ? 0.0 : (v4397 * v4381)));
                    float v4433 = (((0.0 <= p3479) && v2856) ? 1.0 : (-1.0));
                    float v4439 = (((v4433 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4433 * p3478));
                    float v4441 = (1.0 / (v4433 + p3479));
                    float v4447 = rsqrt(mad(v4431, v4431, mad(v4430, v4430, (v4428 * v4428))));
                    float v4452 = (((v4441 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v4441 * p3473));
                    float v4457 = (((v4452 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4452 * p3478));
                    float v4459 = mad(v4452, p3473, (-v4433));
                    float v4464 = (((v4428 == 0.0) || (v4447 == 0.0)) ? 0.0 : (v4428 * v4447));
                    float v4468 = (((v4457 == 0.0) || (v4433 == 0.0)) ? 0.0 : (v4457 * v4433));
                    float v4472 = (((v4430 == 0.0) || (v4447 == 0.0)) ? 0.0 : (v4430 * v4447));
                    float v4476 = (((v4431 == 0.0) || (v4447 == 0.0)) ? 0.0 : (v4431 * v4447));
                    float v4489 = mad(v4472, mad((((v4439 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4439 * p3478)), v4441, (-1.0)), (((v4464 == 0.0) || (v4468 == 0.0)) ? 0.0 : (v4464 * v4468)));
                    float v4491 = mad(v4476, p3473, mad(v4472, v4457, (((v4464 == 0.0) || (v4459 == 0.0)) ? 0.0 : (v4464 * v4459))));
                    float v4492 = mad(v4476, v4439, v4489);
                    float v4496 = abs(v4491);
                    float v4497 = abs(v4492);
                    uint v4509 = (((((0.0 > v4492) && v2856) ? 2u : 0u) | (((0.0 > v4491) && v2856) ? 4u : 0u)) | (((v4496 < v4497) && v2856) ? 1u : 0u));
                    float v4514 = (float)(((v4509 << 4u) | (128u & v4368)) | (uint)mad(15.0, saturate((0.06666667 * (float)(15u & v4368))), 0.5));
                    p4520 = (0.003921569 * v4514);
                    p4521 = asuint((1.4142135 * min(v4496, v4497)));
                  }
                  p4524 = p3299;
                  p4525 = p3301;
                  p4526 = p4520;
                  p4527 = p4521;
                }
                p4530 = p4524;
                p4531 = p4525;
                p4532 = p4526;
                p4533 = p4527;
              }
              if ((0u == v3871))
              {
                p4680 = p3473;
                p4681 = p3475;
                p4682 = p3476;
                p4683 = p3478;
                p4684 = p3479;
                p4685 = p4530;
                p4686 = p4531;
                p4687 = p4532;
                p4688 = p4533;
              }
              else
              {
                if (v2829)
                {
                  p4672 = p3299;
                  p4673 = p3473;
                  p4674 = p3475;
                  p4675 = p3476;
                  p4676 = p3478;
                  p4677 = p3479;
                }
                else
                {
                  float v4540 = ((asfloat(p3299) == 0.0) ? 0.0 : (0.70710677 * asfloat(p3299)));
                  uint v4542 = (uint)(255.0 * p3472);
                  float v4548 = (((0.0 <= p3476) && v2856) ? 1.0 : (-1.0));
                  float v4551 = sqrt(mad((-v4540), v4540, 1.0));
                  float v4554 = (((0.0 <= p3479) && v2856) ? 1.0 : (-1.0));
                  float v4556 = (1.0 / (v4548 + p3476));
                  float v4562 = (((v4548 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4548 * p3475));
                  float v4568 = (((v4554 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4554 * p3478));
                  float v4570 = (1.0 / (v4554 + p3479));
                  float v4580 = (((v4556 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4556 * p3474));
                  float v4582 = (((1u == (1u & v4542)) && v2856) ? v4551 : v4540);
                  float v4584 = (((1u == ubfe(1u, 2u, v4542)) && v2856) ? (-v4582) : v4582);
                  float v4586 = (((1u == (1u & v4542)) && v2856) ? v4540 : v4551);
                  float v4588 = (((1u == ubfe(1u, 1u, v4542)) && v2856) ? (-v4586) : v4586);
                  float v4589 = mad((((v4562 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4562 * p3475)), v4556, (-1.0));
                  float v4593 = (((v4580 == 0.0) || (p3475 == 0.0)) ? 0.0 : (v4580 * p3475));
                  float v4597 = (((v4584 == 0.0) || (v4548 == 0.0)) ? 0.0 : (v4584 * v4548));
                  float v4602 = (((v4570 == 0.0) || (p3473 == 0.0)) ? 0.0 : (v4570 * p3473));
                  float v4617 = (((v4602 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4602 * p3478));
                  float v4623 = mad(v4602, p3473, (-v4554));
                  float v4624 = mad(v4593, v4588, (((v4589 == 0.0) || (v4584 == 0.0)) ? 0.0 : (v4589 * v4584)));
                  float v4625 = mad(mad(v4580, p3474, (-v4548)), v4588, (((v4597 == 0.0) || (v4593 == 0.0)) ? 0.0 : (v4597 * v4593)));
                  float v4629 = (((v4617 == 0.0) || (v4554 == 0.0)) ? 0.0 : (v4617 * v4554));
                  float v4630 = mad((((v4568 == 0.0) || (p3478 == 0.0)) ? 0.0 : (v4568 * p3478)), v4570, (-1.0));
                  float v4643 = mad(v4588, p3474, (((v4584 == 0.0) || (v4562 == 0.0)) ? 0.0 : (v4584 * v4562)));
                  float v4646 = mad(v4643, p3473, mad(v4624, v4617, (((v4625 == 0.0) || (v4623 == 0.0)) ? 0.0 : (v4625 * v4623))));
                  float v4647 = mad(v4643, v4568, mad(v4624, v4630, (((v4625 == 0.0) || (v4629 == 0.0)) ? 0.0 : (v4625 * v4629))));
                  float v4665 = (0.003921569 * abs((float)(int)(uint)(int)(255.0 * min(max(((v4646 == 0.0) ? 0.0 : (1.4142135 * v4646)), (-1.0)), 1.0))));
                  float v4667 = (0.003921569 * abs((float)(int)(uint)(int)(255.0 * min(max(((v4647 == 0.0) ? 0.0 : (1.4142135 * v4647)), (-1.0)), 1.0))));
                  p4672 = asuint(min(v4665, v4667));
                  p4673 = v4667;
                  p4674 = v4646;
                  p4675 = v4624;
                  p4676 = v4630;
                  p4677 = v4643;
                }
                p4680 = p4673;
                p4681 = p4674;
                p4682 = p4675;
                p4683 = p4676;
                p4684 = p4677;
                p4685 = p4672;
                p4686 = p3301;
                p4687 = p3472;
                p4688 = p3477;
              }
              p4691 = p4687;
              p4692 = p4680;
              p4693 = p4681;
              p4694 = p4682;
              p4695 = p4688;
              p4696 = p4683;
              p4697 = p4684;
              p4698 = p4685;
              p4699 = p4686;
            }
            p4702 = p4698;
            p4703 = p4691;
            p4704 = p4692;
            p4705 = p4699;
            p4706 = p4693;
            p4707 = p4694;
            p4708 = p4695;
            p4709 = p4696;
            p4710 = p4697;
            p4711 = p481;
          }
          p4714 = p4702;
          p4715 = p4703;
          p4716 = p4704;
          p4717 = p4705;
          p4718 = p4706;
          p4719 = p4707;
          p4720 = p4708;
          p4721 = p4709;
          p4722 = p4710;
          p4723 = p4711;
        }
        if ((0u == v3485))
        {
          p4875 = p4715;
          p4876 = p4720;
          p4877 = p4723;
        }
        else
        {
          if (v2829)
          {
            p4871 = p4715;
            p4872 = p4720;
          }
          else
          {
            float v4730 = ((asfloat(p4720) == 0.0) ? 0.0 : (0.70710677 * asfloat(p4720)));
            uint v4736 = (uint)mad(p4715, 1.9921874, 0.003921569);
            float v4737 = (((0.0 <= p4719) && v2856) ? 1.0 : (-1.0));
            float v4740 = sqrt(mad((-v4730), v4730, 1.0));
            float v4746 = (((v4737 == 0.0) || (p4718 == 0.0)) ? 0.0 : (v4737 * p4718));
            float v4747 = (((0.0 <= p4722) && v2856) ? 1.0 : (-1.0));
            float v4749 = (1.0 / (v4737 + p4719));
            float v4755 = (1.0 / (v4747 + p4722));
            float v4761 = (((v4747 == 0.0) || (p4721 == 0.0)) ? 0.0 : (v4747 * p4721));
            float v4766 = (((v4749 == 0.0) || (p3474 == 0.0)) ? 0.0 : (v4749 * p3474));
            float v4767 = mad((((v4746 == 0.0) || (p4718 == 0.0)) ? 0.0 : (v4746 * p4718)), v4749, (-1.0));
            float v4768 = (((1u == (1u & v4736)) && v2856) ? v4740 : v4730);
            float v4772 = (((v4768 == 0.0) || (v4737 == 0.0)) ? 0.0 : (v4768 * v4737));
            float v4777 = (((v4755 == 0.0) || (p4716 == 0.0)) ? 0.0 : (v4755 * p4716));
            float v4781 = (((v4766 == 0.0) || (p4718 == 0.0)) ? 0.0 : (v4766 * p4718));
            float v4796 = (((v4777 == 0.0) || (p4721 == 0.0)) ? 0.0 : (v4777 * p4721));
            float v4802 = mad(v4777, p4716, (-v4747));
            float v4803 = (((1u == (1u & v4736)) && v2856) ? v4730 : v4740);
            float v4804 = mad(v4781, v4803, (((v4767 == 0.0) || (v4768 == 0.0)) ? 0.0 : (v4767 * v4768)));
            float v4805 = mad(mad(v4766, p3474, (-v4737)), v4803, (((v4772 == 0.0) || (v4781 == 0.0)) ? 0.0 : (v4772 * v4781)));
            float v4809 = (((v4796 == 0.0) || (v4747 == 0.0)) ? 0.0 : (v4796 * v4747));
            float v4823 = mad(v4803, p3474, (((v4768 == 0.0) || (v4746 == 0.0)) ? 0.0 : (v4768 * v4746)));
            float v4825 = mad(v4804, mad((((v4761 == 0.0) || (p4721 == 0.0)) ? 0.0 : (v4761 * p4721)), v4755, (-1.0)), (((v4805 == 0.0) || (v4809 == 0.0)) ? 0.0 : (v4805 * v4809)));
            float v4827 = mad(v4823, p4716, mad(v4804, v4796, (((v4805 == 0.0) || (v4802 == 0.0)) ? 0.0 : (v4805 * v4802))));
            float v4828 = mad(v4823, v4761, v4825);
            float v4829 = mad((-0.5019608), (float)v4736, p4715);
            float v4844 = mad(saturate(((v4829 == 0.0) ? 0.0 : (2.007874 * v4829))), 2.0, (-1.0));
            float v4851 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v4827 == 0.0) ? 0.0 : (1.4142135 * v4827)), (-1.0)), 1.0)));
            float v4852 = (0.007874016 * (float)(int)(uint)(int)(127.0 * min(max(((v4828 == 0.0) ? 0.0 : (1.4142135 * v4828)), (-1.0)), 1.0)));
            float v4854 = abs(v4851);
            float v4855 = abs(v4852);
            float v4868 = mad(0.5019608, (((0.0 > (v4852 * v4851)) ? ((v4854 < v4855) ? false : v2856) : ((v4854 < v4855) && v2856)) ? 1.0 : 0.0), mad(0.24901961, (((0.0 > (v4852 * v4851)) && v2856) ? (-v4844) : v4844), 0.24901961));
            p4871 = v4868;
            p4872 = asuint(min(v4854, v4855));
          }
          p4875 = p4871;
          p4876 = p4872;
          p4877 = p481;
        }
        p4880 = p4877;
        p4881 = p4714;
        p4882 = p4875;
        p4883 = p4717;
        p4884 = p4876;
      }
      p4887 = p4880;
      p4888 = p4882;
      p4889 = p4884;
      p4890 = p4883;
      p4891 = p4881;
    }
    G_store(min(Uload1(t252, (v21 + 48u)).x, 0xf423fu), uint2(v12, v13), float4(asfloat(p4889), p4888, asfloat(p4891), asfloat(p4890)));
    G_store(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13), float4(p2750, v2874, v2879, v2880));
    p4903 = p4887;
  }
  if ((v637 || ((0u != p2762) || (v610 || (0.007843138 < v386.x)))))
  {
  }
  else
  {
    if (!((1u == ubfe(1u, 13u, p1141)) && (0.02 < p2749)))
    {
    }
    else
    {
      float4 v4914 = G_load(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13));
      G_store(min(Uload1(t252, (v21 + 64u)).x, 0xf423fu), uint2(v12, v13), float4(p2750, v4914.y, v4914.z, v4914.w));
    }
  }
  if ((0.0 < (3.0 * v386.y)))
  {
    G_store(min(Uload1(t252, (v21 + 48u)).x, 0xf423fu), uint2(v12, v13), float4(1.0, v386.y, 0.22500002, 0.0));
  }
  else
  {
  }
  uint v4931 = (9344u & p1141);
  if ((0u == (p1053 | p2762)))
  {
    if (((0u == v4931) ? !(0.007843138 < v386.x) : true))
    {
      p4975 = p1141;
      p4976 = v4931;
      p4977 = p2746;
      p4978 = p479;
      p4979 = p480;
      p4980 = p4903;
    }
    else
    {
      uint v4939 = (44u & p1141);
      float v4941 = (1.0 - sqrt((1.0 - p2746)));
      float v4943 = sqrt(v4941);
      if ((44u == v4939))
      {
        G_store(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13), float4(v4943, p479, p480, asfloat(p4903)));
      }
      else
      {
      }
      if ((44u == v4939))
      {
        p4975 = v4939;
        p4976 = asuint(v4941);
        p4977 = v4943;
        p4978 = p479;
        p4979 = p480;
        p4980 = p4903;
      }
      else
      {
        float v4960 = (1.0 - sqrt((1.0 - p2747)));
        float v4962 = (1.0 - sqrt((1.0 - p2748)));
        float v4964 = sqrt(v4960);
        float v4965 = sqrt(v4962);
        G_store(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13), float4(v4943, v4964, v4965, v386.x));
        p4975 = asuint(v4960);
        p4976 = asuint(v4962);
        p4977 = v4943;
        p4978 = v4964;
        p4979 = v4965;
        p4980 = asuint(v386.x);
      }
    }
    p4982 = p4975;
    p4983 = p4976;
    p4984 = p4977;
    p4985 = p4978;
    p4986 = p4979;
    p4987 = p4980;
  }
  else
  {
    p4982 = p1141;
    p4983 = v4931;
    p4984 = p2746;
    p4985 = p479;
    p4986 = p480;
    p4987 = p4903;
  }
  if ((0u == (p1053 | p2762)))
  {
  }
  else
  {
    if ((0u == p4983))
    {
      float v4996 = sqrt((1.0 - sqrt((1.0 - p4984))));
      if ((44u == (44u & p4982)))
      {
        G_store(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13), float4(v4996, p4985, p4986, asfloat(p4987)));
      }
      else
      {
      }
      if ((44u == (44u & p4982)))
      {
      }
      else
      {
        G_store(min(Uload1(t252, (v21 + 60u)).x, 0xf423fu), uint2(v12, v13), float4(v4996, sqrt((1.0 - sqrt((1.0 - p2747)))), sqrt((1.0 - sqrt((1.0 - p2748)))), asfloat(((0.007843138 < v386.x) ? asuint(v386.x) : p4987))));
      }
    }
    else
    {
    }
  }
  float4 v5035 = G_load(min(Uload1(t252, (v21 + 52u)).x, 0xf423fu), uint2(v12, v13));
  G_store(min(Uload1(t252, (v21 + 52u)).x, 0xf423fu), uint2(v12, v13), float4(v5035.x, p2745, v5035.z, v5035.w));
  if (((0.02 < p2749) ? false : !(0.0 < v605)))
  {
  }
  else
  {
    float v5049 = (1.0 / ((abs(p2103) + abs(p2102)) + abs(p2104)));
    float v5061 = saturate((((p2104 == 0.0) || ((-v5049) == 0.0)) ? 0.0 : (p2104 * (-v5049))));
    float v5073 = mad(2047.5, mad(p2102, v5049, ((0.0 <= (((p2102 == 0.0) || (v5049 == 0.0)) ? 0.0 : (p2102 * v5049))) ? v5061 : (-v5061))), 2047.5);
    uint v5075 = (uint)v5073;
    float v5076 = mad(2047.5, mad(p2103, v5049, ((0.0 <= (((p2103 == 0.0) || (v5049 == 0.0)) ? 0.0 : (p2103 * v5049))) ? v5061 : (-v5061))), 2047.5);
    uint v5079 = (((uint)v5076 << 12u) | v5075);
    G_store(min(Uload1(t252, (v21 + 56u)).x, 0xf423fu), uint2(v12, v13), float4((0.003921569 * (float)(v5075 & 255u)), (0.003921569 * (float)ubfe(8u, 8u, v5079)), (0.003921569 * (float)ubfe(8u, 16u, v5079)), ((0.0 < p2749) ? (1.0 - asfloat(p2756)) : 1.0)));
  }
}
