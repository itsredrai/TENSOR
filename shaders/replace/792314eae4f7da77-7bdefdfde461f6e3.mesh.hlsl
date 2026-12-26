// TENSOR: mesh program 792314eae4f7da77 (walls of buildings, with rooms behind their windows) for its pipelines with
// pixel program 7bdefdfde461f6e3: the translation itself as HLSL, operation for operation, with the vertices handed over
// in 23 components for 58 (`house_points.hlsli`, which says what that gives up). The two files belong together; the
// program keeps its translation with every other pixel program. `LARP_MESH_PAIRS=0` leaves the pair out.
#include "translated.hlsli"
#include "house_points.hlsli"
ByteAddressBuffer t3 : register(t3, space1);

[outputtopology("triangle")] [numthreads(128, 1, 1)]
void main(uint lane : SV_GroupIndex, uint3 group : SV_GroupID, out vertices Point points[128], out indices uint3 tris[128])
{
  uint against = 0u;
  uint p130 = 0, p363 = 0, p1353 = 0, p1363 = 0, p1428 = 0;
  precise float p1388 = 0, p1389 = 0, p1390 = 0, p1391 = 0;
  float p131 = 0, p247 = 0, p248 = 0, p249 = 0, p280 = 0, p281 = 0, p282 = 0, p283 = 0, p364 = 0, p396 = 0, p397 = 0,
      p426 = 0, p427 = 0, p459 = 0, p460 = 0, p549 = 0, p550 = 0, p551 = 0, p552 = 0, p553 = 0, p554 = 0, p630 = 0,
      p631 = 0, p632 = 0, p633 = 0, p634 = 0, p635 = 0, p954 = 0, p955 = 0, p956 = 0, p957 = 0, p958 = 0, p959 = 0,
      p960 = 0, p961 = 0, p962 = 0, p963 = 0, p964 = 0, p965 = 0, p966 = 0, p967 = 0, p968 = 0, p969 = 0, p970 = 0,
      p971 = 0, p972 = 0, p973 = 0, p974 = 0, p975 = 0, p976 = 0, p977 = 0, p978 = 0, p979 = 0, p980 = 0, p981 = 0,
      p982 = 0, p983 = 0, p984 = 0, p985 = 0, p986 = 0, p987 = 0, p988 = 0, p989 = 0, p990 = 0, p991 = 0, p992 = 0,
      p993 = 0, p994 = 0, p995 = 0, p996 = 0, p997 = 0, p998 = 0, p999 = 0, p1000 = 0, p1001 = 0, p1002 = 0,
      p1003 = 0, p1004 = 0, p1005 = 0, p1006 = 0, p1007 = 0, p1008 = 0, p1009 = 0, p1010 = 0, p1011 = 0, p1012 = 0,
      p1013 = 0, p1014 = 0, p1015 = 0, p1016 = 0, p1017 = 0, p1349 = 0, p1350 = 0, p1351 = 0, p1352 = 0, p1354 = 0,
      p1355 = 0, p1356 = 0, p1357 = 0, p1358 = 0, p1359 = 0, p1360 = 0, p1361 = 0, p1362 = 0, p1364 = 0, p1365 = 0,
      p1366 = 0, p1367 = 0, p1368 = 0, p1369 = 0, p1370 = 0, p1371 = 0, p1372 = 0, p1373 = 0, p1374 = 0, p1375 = 0,
      p1376 = 0, p1377 = 0, p1378 = 0, p1379 = 0, p1380 = 0, p1381 = 0, p1382 = 0, p1383 = 0, p1384 = 0, p1385 = 0,
      p1386 = 0, p1387 = 0, p1392 = 0, p1393 = 0, p1394 = 0, p1395 = 0, p1396 = 0, p1397 = 0, p1398 = 0, p1399 = 0,
      p1400 = 0, p1401 = 0, p1402 = 0, p1403 = 0, p1404 = 0, p1405 = 0, p1406 = 0;
  // 0
  uint v3 = lane;
  uint v4 = group.x;
  uint v5 = (v4 << 7u);
  uint4 v8 = ud[4u];
  uint4 v11 = ud[(2u + v8.y)];
  uint v15 = (v4 & 0x1ffffffu);
  uint4 v17 = ud[(3u + v8.y)];
  uint v19 = (v17.z + 4u);
  uint v21 = ((ubfe(4u, 6u, v3) << 6u) + (v3 & 63u));
  uint v24 = ((v11.x >> 5u) << 2u);
  bool v30 = ((int)Uload1(t252, (v24 + 344u)).x < (int)0u);
  uint v42 = (v30 ? (Uload1(t252, (v24 + 344u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v24 + 344u)).x, 0x1fffffu) << 2u)).x);
  float4 v46 = Fload1(H_Raw(min((v30 ? 0x9423fu : Uload1(t252, (v24 + 344u)).x), 0xf423fu)), min(max(v19, (v19 + v42)), 0x7fffffc0u));
  uint v50 = ((v11.y >> 5u) << 2u);
  bool v54 = ((int)Uload1(t252, (v50 + 4u)).x < (int)0u);
  uint v64 = (v54 ? (Uload1(t252, (v50 + 4u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v50 + 4u)).x, 0x1fffffu) << 2u)).x);
  float4 v66 = Fload1(H_Raw(min((v54 ? 0x9423fu : Uload1(t252, (v50 + 4u)).x), 0xf423fu)), (20u + v64));
  uint v69 = (asuint(v66.x) * 48u);
  bool v73 = ((int)Uload1(t252, (v24 + 356u)).x < (int)0u);
  uint v83 = (v73 ? (Uload1(t252, (v24 + 356u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v24 + 356u)).x, 0x1fffffu) << 2u)).x);
  float4 v87 = Fload1(H_Raw(min((v73 ? 0x9423fu : Uload1(t252, (v24 + 356u)).x), 0xf423fu)), min(max(v69, (v69 + v83)), 0x7fffffc0u));
  if (((v17.y & 0x10000000u) == 0u))
  {
    // 108
    bool v112 = ((int)Uload1(t252, (v50 + 8u)).x < (int)0u);
    uint v122 = (v112 ? (Uload1(t252, (v50 + 8u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v50 + 8u)).x, 0x1fffffu) << 2u)).x);
    float4 v123 = Fload1(H_Raw(min((v112 ? 0x9423fu : Uload1(t252, (v50 + 8u)).x), 0xf423fu)), v122);
    p130 = (((asuint(v123.x) & 0x1ffffu) > v15) ? v15 : 0u);
    p131 = 0.0;
  }
  else
  {
    // 96
    float4 v103 = H_Buf((v17.y & 1023u)).Load((((v17.y >> 6u) & 0x1ffff0u) + v15));
    uint v106 = WaveReadLaneFirst(asuint(v103.x));
    p130 = (v106 & 65535u);
    p131 = v103.x;
  }
  // 129
  bool v136 = ((int)Uload1(t252, (v50 + 8u)).x < (int)0u);
  uint v146 = (v136 ? (Uload1(t252, (v50 + 8u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v50 + 8u)).x, 0x1fffffu) << 2u)).x);
  float4 v147 = Fload2(H_Raw(min((v136 ? 0x9423fu : Uload1(t252, (v50 + 8u)).x), 0xf423fu)), v146);
  float4 v155 = Fload2(H_Raw(min((v136 ? 0x9423fu : Uload1(t252, (v50 + 8u)).x), 0xf423fu)), min((((p130 << 4u) | 12u) + v146), 0x7fffffc0u));
  uint v160 = (asuint(v87.x) & 65535u);
  uint v165 = ubfe(7u, 7u, asuint(v155.x));
  uint v166 = (asuint(v155.y) >> 16u);
  uint v167 = ((asuint(v155.x) & 127u) + 1u);
  uint v168 = ((asuint(v155.x) << 1u) & 0x10000u);
  uint v169 = (((asuint(v147.x) << 4u) & 0x1ffff0u) | 12u);
  if ((v167 > v21))
  {
    // 172
    float4 v177 = Fload4(t3, 0u);
    float4 v187 = Fload4(t3, 96u);
    float4 v193 = Fload4(t3, 112u);
    uint v202 = ((v21 << 1u) + ((((((asuint(v155.x) << 2u) & 0x10000u) | (asuint(v155.y) & 65535u)) << 1u) + v169) + (asuint(v147.y) << 2u)));
    float4 v206 = Fload1(H_Raw(min((v136 ? 0x9423fu : Uload1(t252, (v50 + 8u)).x), 0xf423fu)), min(((0x7ffffffcu & v202) + v146), 0x7fffffc0u));
    uint v218 = ((1u == ubfe(1u, 1u, v202)) ? (asuint(v206.x) >> 16u) : (65535u & asuint(v206.x)));
    float4 v220 = Fload2(t3, (((asuint(v177.x) >> 3u) & 60u) * v218 + ((asuint(v177.x) >> 7u) & 0x1fffffcu)));
    float v236 = mad((float)(asuint(v220.y) >> 16u), v193.z, v187.z);
    float v238 = mad((float)(asuint(v220.x) >> 8u), v193.x, v187.x);
    float v239 = mad((float)(((asuint(v220.x) & 255u) | ((asuint(v220.y) & 255u) << 8u)) | (ubfe(8u, 8u, asuint(v220.y)) << 16u)), v193.y, v187.y);
    if ((asuint(v187.w) == 0u))
    {
      // 245
      p247 = v238;
      p248 = v239;
      p249 = v236;
    }
    else
    {
      // 240
      p247 = ((asuint(v187.w) == 1u) ? v238 : v236);
      p248 = ((asuint(v187.w) == 1u) ? v236 : v239);
      p249 = ((asuint(v187.w) == 1u) ? v239 : v238);
    }
    // 246
    uint v254 = (((asuint(v177.y) >> 3u) & 60u) * v218 + ((asuint(v177.y) >> 7u) & 0x1fffffcu));
    if (((asuint(v177.y) & 15u) != 6u))
    {
      // 273
      float4 v274 = Fload4(t3, v254);
      p280 = v274.x;
      p281 = v274.y;
      p282 = v274.z;
      p283 = v274.w;
    }
    else
    {
      // 257
      float4 v258 = Fload1(t3, v254);
      p280 = ((float)(asuint(v258.x) & 255u) * 0.003921569);
      p281 = ((float)ubfe(8u, 8u, asuint(v258.x)) * 0.003921569);
      p282 = ((float)ubfe(8u, 16u, asuint(v258.x)) * 0.003921569);
      p283 = ((float)(asuint(v258.x) >> 24u) * 0.003921569);
    }
    // 279
    float4 v284 = Fload4(t3, 44u);
    float4 v302 = Fload1(t3, (((asuint(v284.y) >> 3u) & 60u) * v218 + ((asuint(v284.y) >> 7u) & 0x1fffffcu)));
    float v307 = ((float)(asuint(v302.x) & 255u) * 0.003921569);
    float v310 = ((float)ubfe(8u, 8u, asuint(v302.x)) * 0.003921569);
    float v313 = ((float)ubfe(8u, 16u, asuint(v302.x)) * 0.003921569);
    float v316 = ((float)(asuint(v302.x) >> 24u) * 0.003921569);
    float4 v322 = Fload1(t3, (((asuint(v284.z) >> 3u) & 60u) * v218 + ((asuint(v284.z) >> 7u) & 0x1fffffcu)));
    float v327 = ((float)(asuint(v322.x) & 255u) * 0.003921569);
    float v330 = ((float)ubfe(8u, 8u, asuint(v322.x)) * 0.003921569);
    float v333 = ((float)ubfe(8u, 16u, asuint(v322.x)) * 0.003921569);
    float v336 = ((float)(asuint(v322.x) >> 24u) * 0.003921569);
    uint v337 = (((asuint(v177.w) >> 3u) & 60u) * v218 + ((asuint(v177.w) >> 7u) & 0x1fffffcu));
    if (((asuint(v177.w) & 15u) != 2u))
    {
      // 345
      float4 v346 = Fload1(t3, v337);
      p363 = asuint((v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v346.x) & 65535u)) * 0.00003051851), (-1.0))));
      p364 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v346.x) >> 16u)) * 0.00003051851), (-1.0)));
    }
    else
    {
      // 340
      float4 v341 = Fload2(t3, v337);
      p363 = asuint(v341.x);
      p364 = v341.y;
    }
    // 362
    float4 v365 = Fload1(t3, 16u);
    uint v373 = (((asuint(v365.x) >> 3u) & 60u) * v218 + ((asuint(v365.x) >> 7u) & 0x1fffffcu));
    if (((asuint(v365.x) & 15u) != 2u))
    {
      // 379
      float4 v380 = Fload1(t3, v373);
      p396 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v380.x) & 65535u)) * 0.00003051851), (-1.0)));
      p397 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v380.x) >> 16u)) * 0.00003051851), (-1.0)));
    }
    else
    {
      // 375
      float4 v376 = Fload2(t3, v373);
      p396 = v376.x;
      p397 = v376.y;
    }
    // 395
    uint v402 = (((asuint(v284.w) >> 3u) & 60u) * v218 + ((asuint(v284.w) >> 7u) & 0x1fffffcu));
    if (((asuint(v284.w) & 15u) != 2u))
    {
      // 409
      float4 v410 = Fload1(t3, v402);
      p426 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v410.x) & 65535u)) * 0.00003051851), (-1.0)));
      p427 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v410.x) >> 16u)) * 0.00003051851), (-1.0)));
    }
    else
    {
      // 405
      float4 v406 = Fload2(t3, v402);
      p426 = v406.x;
      p427 = v406.y;
    }
    // 425
    float4 v428 = Fload1(t3, 60u);
    uint v436 = (((asuint(v428.x) >> 3u) & 60u) * v218 + ((asuint(v428.x) >> 7u) & 0x1fffffcu));
    if (((asuint(v428.x) & 15u) != 2u))
    {
      // 442
      float4 v443 = Fload1(t3, v436);
      p459 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v443.x) & 65535u)) * 0.00003051851), (-1.0)));
      p460 = (v193.w * max(((float)(int)ibfe(16u, 0u, (asuint(v443.x) >> 16u)) * 0.00003051851), (-1.0)));
    }
    else
    {
      // 438
      float4 v439 = Fload2(t3, v436);
      p459 = v439.x;
      p460 = v439.y;
    }
    // 458
    float4 v466 = Fload1(t3, (((asuint(v177.z) >> 3u) & 60u) * v218 + ((asuint(v177.z) >> 7u) & 0x1fffffcu)));
    if (((int)0u > (int)asuint(v466.x)))
    {
      // 471
      float v478 = mad(0.0019550342, (float)(1023u & asuint(v466.x)), (-1.0));
      float v479 = mad(0.0019550342, (float)ubfe(10u, 10u, asuint(v466.x)), (-1.0));
      float v480 = mad((float)ubfe(10u, 20u, asuint(v466.x)), 0.0061419215, (-3.1415927));
      float v486 = ((1.0 - abs(v478)) - abs(v479));
      float v489 = saturate((-v486));
      float v493 = (((0.0 <= v479) ? (-v489) : v489) + v479);
      float v495 = (((0.0 <= v478) ? (-v489) : v489) + v478);
      float v499 = rsqrt(mad(v486, v486, mad(v495, v495, (v493 * v493))));
      float v504 = (((v499 == 0.0) || (v486 == 0.0)) ? 0.0 : (v499 * v486));
      float v506 = ((0.0 <= v504) ? 1.0 : (-1.0));
      float v508 = (1.0 / mad(v499, v486, v506));
      float v512 = (((v493 == 0.0) || (v499 == 0.0)) ? 0.0 : (v493 * v499));
      float v514 = mad(v480, 0.15915494, (-trunc((0.15915494 * v480))));
      float v518 = (((v495 == 0.0) || (v499 == 0.0)) ? 0.0 : (v495 * v499));
      float v521 = ((v514 - round(v514)) * 6.2831855);
      float v522 = sin(v521);
      float v523 = (v506 * v518);
      float v528 = (((v512 == 0.0) || (v508 == 0.0)) ? 0.0 : (v512 * v508));
      float v533 = cos(v521);
      float v534 = (v528 * v518);
      p549 = v504;
      p550 = v512;
      p551 = mad(v523, v533, (-(v512 * v522)));
      p552 = v518;
      p553 = mad((v506 * v534), v533, (-(mad(v528, v512, (-v506)) * v522)));
      p554 = mad(mad((((v508 == 0.0) || (v518 == 0.0)) ? 0.0 : (v508 * v518)), v523, (-1.0)), v533, (-(v534 * v522)));
    }
    else
    {
      // 470
      p549 = 0.0;
      p550 = 0.0;
      p551 = 0.0;
      p552 = 0.0;
      p553 = 0.0;
      p554 = 0.0;
    }
    // 548
    if (((int)0u > (int)asuint(v466.x)))
    {
      // 628
      p630 = p549;
      p631 = p550;
      p632 = p551;
      p633 = p552;
      p634 = p553;
      p635 = p554;
    }
    else
    {
      // 555
      float v563 = mad(0.007843138, (float)(asuint(v466.x) & 255u), (-1.0));
      float v565 = mad(0.007843138, (float)ubfe(8u, 8u, asuint(v466.x)), (-1.0));
      float v566 = mad(0.015748031, (float)ubfe(7u, 16u, asuint(v466.x)), (-1.0));
      float v569 = mad(0.015748031, (float)ubfe(7u, 23u, asuint(v466.x)), (-1.0));
      float v574 = ((1.0 - abs(v563)) - abs(v565));
      float v576 = ((1.0 - abs(v566)) - abs(v569));
      float v578 = saturate((-v574));
      float v580 = saturate((-v576));
      float v584 = (((0.0 <= v565) ? (-v578) : v578) + v565);
      float v588 = (((0.0 <= v569) ? (-v580) : v580) + v569);
      float v592 = (((0.0 <= v563) ? (-v578) : v578) + v563);
      float v595 = (((0.0 <= v566) ? (-v580) : v580) + v566);
      float v599 = rsqrt(mad(v574, v574, mad(v592, v592, (v584 * v584))));
      float v601 = rsqrt(mad(v576, v576, mad(v595, v595, (v588 * v588))));
      p630 = (((v599 == 0.0) || (v574 == 0.0)) ? 0.0 : (v599 * v574));
      p631 = (((v584 == 0.0) || (v599 == 0.0)) ? 0.0 : (v584 * v599));
      p632 = (((v601 == 0.0) || (v576 == 0.0)) ? 0.0 : (v601 * v576));
      p633 = (((v592 == 0.0) || (v599 == 0.0)) ? 0.0 : (v592 * v599));
      p634 = (((v588 == 0.0) || (v601 == 0.0)) ? 0.0 : (v588 * v601));
      p635 = (((v595 == 0.0) || (v601 == 0.0)) ? 0.0 : (v595 * v601));
    }
    // 629
    uint4 v640 = dims(H_1D(min((asuint(v46.x) & 0x7ffffffu), 0x9423eu)), 0u);
    uint v643 = (v640.x - 1u);
    uint v645 = ubfe(14u, 2u, v643);
    uint v647 = (0x80000facu | ((v640.w - 1u) << 16u));
    float4 v648 = Fload1(t3, 72u);
    float4 v656 = Fload1(t3, (((asuint(v284.x) >> 3u) & 60u) * v218 + ((asuint(v284.x) >> 7u) & 0x1fffffcu)));
    float v661 = ((float)(asuint(v656.x) & 1023u) * 0.0009775171);
    float v664 = ((float)ubfe(10u, 10u, asuint(v656.x)) * 0.0009775171);
    float v667 = ((float)ubfe(10u, 20u, asuint(v656.x)) * 0.0009775171);
    float v670 = ((float)(asuint(v656.x) >> 30u) * 0.33333334);
    uint v671 = (v160 << 3u);
    float v672 = mad(255.0, p282, 0.5);
    float v673 = mad(255.0, v316, 0.5);
    uint v674 = (v643 & 3u);
    uint v679 = ubfe(1u, 30u, asuint(v466.x));
    uint v680 = (((asuint(v648.x) >> 3u) & 60u) * v218 + ((asuint(v648.x) >> 7u) & 0x1fffffcu));
    uint v685 = (Uload1(t252, ((v11.z >> 5u) << 2u)).x << 4u);
    uint v689 = (Uload1(t252, (v24 + 292u)).x << 4u);
    uint4 v691 = Uload3(t252, (v50 + 12u));
    uint v693 = (v691.y << 4u);
    uint v695 = (v691.z << 4u);
    uint v697 = (v691.x << 4u);
    bool v702 = ((int)((((Uload1(t252, ((v11.z >> 5u) << 2u)).x & Uload1(t252, (v24 + 292u)).x) & v691.y) & v691.z) & v691.x) < (int)0u);
    if (v702)
    {
      // 847
      float4 v849 = Fload1(t246, min(v685, 0xae00000u));
      float4 v853 = Fload1(t246, min((v689 + v671), 0xae00000u));
      uint v855 = min(v693, 0xae00000u);
      float4 v856 = Fload3(t246, v855);
      float4 v861 = Fload3(t246, (v855 + 16u));
      float4 v866 = Fload3(t246, (v855 + 32u));
      float4 v871 = Fload3(t246, (v855 + 48u));
      float4 v876 = Fload4(t246, (v855 + 64u));
      float4 v882 = Fload4(t246, (v855 + 80u));
      float4 v888 = Fload4(t246, (v855 + 96u));
      float4 v894 = Fload4(t246, (v855 + 112u));
      uint v899 = min(v695, 0xae00000u);
      float4 v901 = Fload4(t246, (v899 + 352u));
      float4 v907 = Fload4(t246, (v899 + 368u));
      float4 v913 = Fload4(t246, (v899 + 384u));
      float4 v919 = Fload4(t246, (v899 + 400u));
      float4 v925 = Fload4(t246, (v899 + 416u));
      float4 v931 = Fload4(t246, (v899 + 432u));
      float4 v937 = Fload4(t246, (v899 + 448u));
      float4 v943 = Fload4(t246, (v899 + 464u));
      float4 v950 = Fload2(t246, (min(v697, 0xae00000u) + 68u));
      p954 = v849.x;
      p955 = v853.x;
      p956 = v856.x;
      p957 = v856.y;
      p958 = v856.z;
      p959 = v861.x;
      p960 = v861.y;
      p961 = v861.z;
      p962 = v866.x;
      p963 = v866.y;
      p964 = v866.z;
      p965 = v871.x;
      p966 = v871.y;
      p967 = v871.z;
      p968 = v876.x;
      p969 = v876.y;
      p970 = v876.z;
      p971 = v876.w;
      p972 = v882.x;
      p973 = v882.y;
      p974 = v882.z;
      p975 = v882.w;
      p976 = v888.x;
      p977 = v888.y;
      p978 = v888.z;
      p979 = v888.w;
      p980 = v894.x;
      p981 = v894.y;
      p982 = v894.z;
      p983 = v894.w;
      p984 = v925.x;
      p985 = v925.y;
      p986 = v925.z;
      p987 = v925.w;
      p988 = v931.x;
      p989 = v931.y;
      p990 = v931.z;
      p991 = v931.w;
      p992 = v937.x;
      p993 = v937.y;
      p994 = v937.z;
      p995 = v937.w;
      p996 = v943.x;
      p997 = v943.y;
      p998 = v943.z;
      p999 = v943.w;
      p1000 = v901.x;
      p1001 = v901.y;
      p1002 = v901.z;
      p1003 = v901.w;
      p1004 = v907.x;
      p1005 = v907.y;
      p1006 = v907.z;
      p1007 = v907.w;
      p1008 = v913.x;
      p1009 = v913.y;
      p1010 = v913.z;
      p1011 = v913.w;
      p1012 = v919.x;
      p1013 = v919.y;
      p1014 = v919.z;
      p1015 = v919.w;
      p1016 = v950.x;
      p1017 = v950.y;
    }
    else
    {
      // 703
      bool v704 = ((int)Uload1(t252, ((v11.z >> 5u) << 2u)).x < (int)0u);
      bool v710 = ((int)Uload1(t252, (v24 + 292u)).x < (int)0u);
      uint v721 = min((v671 + (v710 ? v689 : Uload1(t253, (min(Uload1(t252, (v24 + 292u)).x, 0x1fffffu) << 2u)).x)), 0x7fffffc0u);
      uint v731 = (((int)v691.y < (int)0u) ? v693 : Uload1(t253, (min(v691.y, 0x1fffffu) << 2u)).x);
      uint v741 = (((int)v691.z < (int)0u) ? v695 : 0u);
      float4 v764 = Fload1(H_Raw(min((v704 ? 0x9423fu : Uload1(t252, ((v11.z >> 5u) << 2u)).x), 0xf423fu)), (v704 ? v685 : 0u));
      float4 v766 = Fload1(H_Raw(min((v710 ? 0x9423fu : Uload1(t252, (v24 + 292u)).x), 0xf423fu)), v721);
      float4 v768 = Fload3(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), v731);
      float4 v772 = Fload3(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (16u + v731));
      float4 v776 = Fload3(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (32u + v731));
      float4 v780 = Fload3(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (48u + v731));
      float4 v784 = Fload4(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (64u + v731));
      float4 v789 = Fload4(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (80u + v731));
      float4 v794 = Fload4(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (96u + v731));
      float4 v799 = Fload4(H_Raw(min((((int)v691.y < (int)0u) ? 0x9423fu : v691.y), 0xf423fu)), (112u + v731));
      float4 v804 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 416u));
      float4 v809 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 432u));
      float4 v814 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 448u));
      float4 v819 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 464u));
      float4 v824 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 352u));
      float4 v829 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 368u));
      float4 v834 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 384u));
      float4 v839 = Fload4(H_Raw(min((((int)v691.z < (int)0u) ? 0x9423fu : v691.z), 0xf423fu)), (v741 + 400u));
      float4 v844 = Fload2(H_Raw(min((((int)v691.x < (int)0u) ? 0x9423fu : v691.x), 0xf423fu)), (68u + (((int)v691.x < (int)0u) ? v697 : Uload1(t253, (min(v691.x, 0x1fffffu) << 2u)).x)));
      p954 = v764.x;
      p955 = v766.x;
      p956 = v768.x;
      p957 = v768.y;
      p958 = v768.z;
      p959 = v772.x;
      p960 = v772.y;
      p961 = v772.z;
      p962 = v776.x;
      p963 = v776.y;
      p964 = v776.z;
      p965 = v780.x;
      p966 = v780.y;
      p967 = v780.z;
      p968 = v784.x;
      p969 = v784.y;
      p970 = v784.z;
      p971 = v784.w;
      p972 = v789.x;
      p973 = v789.y;
      p974 = v789.z;
      p975 = v789.w;
      p976 = v794.x;
      p977 = v794.y;
      p978 = v794.z;
      p979 = v794.w;
      p980 = v799.x;
      p981 = v799.y;
      p982 = v799.z;
      p983 = v799.w;
      p984 = v804.x;
      p985 = v804.y;
      p986 = v804.z;
      p987 = v804.w;
      p988 = v809.x;
      p989 = v809.y;
      p990 = v809.z;
      p991 = v809.w;
      p992 = v814.x;
      p993 = v814.y;
      p994 = v814.z;
      p995 = v814.w;
      p996 = v819.x;
      p997 = v819.y;
      p998 = v819.z;
      p999 = v819.w;
      p1000 = v824.x;
      p1001 = v824.y;
      p1002 = v824.z;
      p1003 = v824.w;
      p1004 = v829.x;
      p1005 = v829.y;
      p1006 = v829.z;
      p1007 = v829.w;
      p1008 = v834.x;
      p1009 = v834.y;
      p1010 = v834.z;
      p1011 = v834.w;
      p1012 = v839.x;
      p1013 = v839.y;
      p1014 = v839.z;
      p1015 = v839.w;
      p1016 = v844.x;
      p1017 = v844.y;
    }
    // 953
    float4 v1020 = Fload1(t3, v680);
    uint v1035 = ubfe(4u, 12u, v647);
    uint v1036 = ((v674 | (v645 << 2u)) + 1u);
    uint v1037 = (v1035 | 0x30000u);
    uint v1039 = (v1037 >> 16u);
    uint v1046 = ((v1036 >> (v1037 & 31u)) & ((v1039 >= 32u) ? (uint)(-1) : ((1u << v1039) - 1u)));
    uint v1049 = (256u >> (v1046 & 31u));
    uint v1053 = ((v1036 >> v1035) >> ((8u - v1046) & 31u));
    uint v1055 = ((uint)(-1) + v1053);
    float v1067 = (float)(uint)((p955 < 0.0) ? p954 : p955);
    float v1071 = mad(p962, p630, mad(p959, p631, (p956 * p633)));
    uint v1073 = (uint)v1067;
    float v1074 = mad(p963, p630, mad(p960, p631, (p957 * p633)));
    float v1075 = mad(p964, p630, mad(p961, p631, (p958 * p633)));
    uint v1077 = (uint)(1.0 + v1067);
    float v1079 = mad(p963, p632, mad(p960, p634, (p957 * p635)));
    float v1082 = mad(p962, p632, mad(p959, p634, (p956 * p635)));
    float v1087 = mad(p964, p632, mad(p961, p634, (p958 * p635)));
    float v1096 = rsqrt(mad(v1075, v1075, mad(v1071, v1071, (v1074 * v1074))));
    float4 v1102 = H_1D(min((asuint(v46.x) & 0x7ffffffu), 0x9423eu)).Load(uint2(((((v1073 >= v1053) ? v1055 : v1073) * v1049) + (uint)v672), 0u));
    float v1106 = rsqrt(mad(v1087, v1087, mad(v1082, v1082, (v1079 * v1079))));
    float4 v1109 = H_1D(min((asuint(v46.x) & 0x7ffffffu), 0x9423eu)).Load(uint2(((((v1077 >= v1053) ? v1055 : v1077) * v1049) + (uint)v673), 0u));
    float v1117 = (((v1096 == 0.0) || (v1071 == 0.0)) ? 0.0 : (v1096 * v1071));
    float v1121 = (((v1096 == 0.0) || (v1075 == 0.0)) ? 0.0 : (v1096 * v1075));
    float v1125 = (((v1096 == 0.0) || (v1074 == 0.0)) ? 0.0 : (v1096 * v1074));
    float v1133 = (((v1106 == 0.0) || (v1082 == 0.0)) ? 0.0 : (v1106 * v1082));
    float v1137 = (((v1106 == 0.0) || (v1087 == 0.0)) ? 0.0 : (v1106 * v1087));
    float v1141 = (((v1106 == 0.0) || (v1079 == 0.0)) ? 0.0 : (v1106 * v1079));
    float v1148 = (p980 + mad(p976, p247, mad(p972, p248, (p968 * p249))));
    float v1156 = ((1u == v679) ? (-1.0) : 1.0);
    float v1157 = (mad(v1137, v1117, (-(v1133 * v1121))) * v1156);
    float v1160 = (mad(v1141, v1121, (-(v1137 * v1125))) * v1156);
    precise float v1161 = (p965 + mad(p962, p247, mad(p959, p248, (p956 * p249))));
    float v1164 = (mad(v1133, v1125, (-(v1141 * v1117))) * v1156);
    precise float v1167 = (p966 + mad(p963, p247, mad(p960, p248, (p957 * p249))));
    float v1170 = (p981 + mad(p977, p247, mad(p973, p248, (p969 * p249))));
    float v1180 = (p982 + mad(p978, p247, mad(p974, p248, (p970 * p249))));
    float v1181 = rsqrt(mad(v1164, v1164, mad(v1160, v1160, (v1157 * v1157))));
    precise float v1186 = (p967 + mad(p964, p247, mad(p961, p248, (p958 * p249))));
    float v1195 = (p983 + mad(p979, p247, mad(p975, p248, (p971 * p249))));
    float v1225 = ((-0.5) * mad(p997, v1195, mad(p993, v1180, mad(p989, v1170, (p985 * v1148)))));
    float v1229 = mad(v661, 2.0, (-1.0));
    float v1230 = mad(v664, 2.0, (-1.0));
    float v1231 = mad(v667, 2.0, (-1.0));
    float v1232 = mad(v670, 2.0, (-1.0));
    float v1239 = mad(p963, v1231, mad(p960, v1230, (p957 * v1229)));
    float v1240 = mad(p962, v1231, mad(p959, v1230, (p956 * v1229)));
    float v1241 = mad(p964, v1231, mad(p961, v1230, (p958 * v1229)));
    float v1242 = mad(((float)(asuint(v1020.x) & 1023u) * 0.0009775171), 2.0, (-1.0));
    float v1243 = mad(((float)ubfe(10u, 10u, asuint(v1020.x)) * 0.0009775171), 2.0, (-1.0));
    float v1245 = mad(((float)ubfe(10u, 20u, asuint(v1020.x)) * 0.0009775171), 2.0, (-1.0));
    float v1246 = mad(((float)(asuint(v1020.x) >> 30u) * 0.33333334), 2.0, (-1.0));
    float v1255 = mad(p963, v1245, mad(p960, v1243, (p957 * v1242)));
    float v1256 = mad(p962, v1245, mad(p959, v1243, (p956 * v1242)));
    float v1257 = rsqrt(mad(v1241, v1241, mad(v1240, v1240, (v1239 * v1239))));
    float v1258 = mad(p964, v1245, mad(p961, v1243, (p958 * v1242)));
    float v1265 = (((v1257 == 0.0) || (v1240 == 0.0)) ? 0.0 : (v1257 * v1240));
    float v1269 = (((v1257 == 0.0) || (v1241 == 0.0)) ? 0.0 : (v1257 * v1241));
    float v1272 = rsqrt(mad(v1258, v1258, mad(v1256, v1256, (v1255 * v1255))));
    float v1276 = (((v1257 == 0.0) || (v1239 == 0.0)) ? 0.0 : (v1257 * v1239));
    float v1280 = (mad(v1269, v1117, (-(v1265 * v1121))) * v1232);
    float v1286 = (((v1272 == 0.0) || (v1256 == 0.0)) ? 0.0 : (v1272 * v1256));
    float v1292 = (((v1272 == 0.0) || (v1258 == 0.0)) ? 0.0 : (v1272 * v1258));
    float v1296 = (mad(v1276, v1121, (-(v1269 * v1125))) * v1232);
    float v1297 = (mad(v1265, v1125, (-(v1276 * v1117))) * v1232);
    float v1303 = rsqrt(mad(v1297, v1297, mad(v1296, v1296, (v1280 * v1280))));
    float v1307 = (((v1272 == 0.0) || (v1255 == 0.0)) ? 0.0 : (v1272 * v1255));
    float v1308 = (mad(v1292, v1117, (-(v1286 * v1121))) * v1246);
    float v1321 = (mad(v1307, v1121, (-(v1292 * v1125))) * v1246);
    float v1325 = (mad(v1286, v1125, (-(v1307 * v1117))) * v1246);
    float v1329 = rsqrt(mad(v1325, v1325, mad(v1321, v1321, (v1308 * v1308))));
    against = (v1156 < 0.0 ? 1u : 0u) | (v1232 < 0.0 ? 2u : 0u) | (v1246 < 0.0 ? 4u : 0u);
    p1349 = v327;
    p1350 = v330;
    p1351 = v333;
    p1352 = v336;
    p1353 = p363;
    p1354 = p364;
    p1355 = p396;
    p1356 = p397;
    p1357 = p426;
    p1358 = p427;
    p1359 = v313;
    p1360 = sqrt(mad(p958, p958, mad(p957, p957, (p956 * p956))));
    p1361 = p459;
    p1362 = p460;
    p1363 = asuint(v1225);
    p1364 = p281;
    p1365 = (((v1296 == 0.0) || (v1303 == 0.0)) ? 0.0 : (v1296 * v1303));
    p1366 = (((v1280 == 0.0) || (v1303 == 0.0)) ? 0.0 : (v1280 * v1303));
    p1367 = (((v1297 == 0.0) || (v1303 == 0.0)) ? 0.0 : (v1297 * v1303));
    p1368 = (p1016 * (mad(v1195, p996, mad(p992, v1180, mad(p988, v1170, (p984 * v1148)))) * 0.5));
    p1369 = (p1017 * v1225);
    p1370 = mad(p998, v1195, mad(p994, v1180, mad(p990, v1170, (p986 * v1148))));
    p1371 = mad(p999, v1195, mad(p995, v1180, mad(p991, v1170, (p987 * v1148))));
    p1372 = v1102.x;
    p1373 = v1102.y;
    p1374 = v1102.z;
    p1375 = p283;
    p1376 = v1117;
    p1377 = v1125;
    p1378 = v1121;
    p1379 = v1109.x;
    p1380 = v1109.y;
    p1381 = v1109.z;
    p1382 = v1133;
    p1383 = v1141;
    p1384 = v1137;
    p1385 = v1161;
    p1386 = v1167;
    p1387 = v1186;
    p1388 = (p1012 + mad(p1008, v1186, mad(p1004, v1167, (p1000 * v1161))));
    p1389 = (p1013 + mad(p1009, v1186, mad(p1005, v1167, (p1001 * v1161))));
    p1390 = (p1014 + mad(p1010, v1186, mad(p1006, v1167, (p1002 * v1161))));
    p1391 = (p1015 + mad(p1011, v1186, mad(p1007, v1167, (p1003 * v1161))));
    p1392 = (((v1160 == 0.0) || (v1181 == 0.0)) ? 0.0 : (v1160 * v1181));
    p1393 = (((v1157 == 0.0) || (v1181 == 0.0)) ? 0.0 : (v1157 * v1181));
    p1394 = (((v1164 == 0.0) || (v1181 == 0.0)) ? 0.0 : (v1164 * v1181));
    p1395 = v1265;
    p1396 = v1276;
    p1397 = v1269;
    p1398 = v1286;
    p1399 = v1307;
    p1400 = v1292;
    p1401 = v307;
    p1402 = v310;
    p1403 = p280;
    p1404 = (((v1321 == 0.0) || (v1329 == 0.0)) ? 0.0 : (v1321 * v1329));
    p1405 = (((v1308 == 0.0) || (v1329 == 0.0)) ? 0.0 : (v1308 * v1329));
    p1406 = (((v1325 == 0.0) || (v1329 == 0.0)) ? 0.0 : (v1325 * v1329));
  }
  else
  {
    // 171
    p1349 = p131;
    p1350 = 0.0;
    p1351 = 0.0;
    p1352 = 0.0;
    p1353 = v5;
    p1354 = 0.0;
    p1355 = 0.0;
    p1356 = 0.0;
    p1357 = 0.0;
    p1358 = 0.0;
    p1359 = 0.0;
    p1360 = 0.0;
    p1361 = 0.0;
    p1362 = 0.0;
    p1363 = 0u;
    p1364 = 0.0;
    p1365 = 0.0;
    p1366 = 0.0;
    p1367 = 0.0;
    p1368 = 0.0;
    p1369 = 0.0;
    p1370 = 0.0;
    p1371 = 0.0;
    p1372 = 0.0;
    p1373 = 0.0;
    p1374 = 0.0;
    p1375 = 0.0;
    p1376 = 0.0;
    p1377 = 0.0;
    p1378 = 0.0;
    p1379 = 0.0;
    p1380 = 0.0;
    p1381 = 0.0;
    p1382 = 0.0;
    p1383 = 0.0;
    p1384 = 0.0;
    p1385 = 0.0;
    p1386 = 0.0;
    p1387 = 0.0;
    p1388 = 0.0;
    p1389 = 0.0;
    p1390 = 0.0;
    p1391 = 0.0;
    p1392 = 0.0;
    p1393 = 0.0;
    p1394 = 0.0;
    p1395 = 0.0;
    p1396 = 0.0;
    p1397 = 0.0;
    p1398 = 0.0;
    p1399 = 0.0;
    p1400 = 0.0;
    p1401 = 0.0;
    p1402 = 0.0;
    p1403 = 0.0;
    p1404 = 0.0;
    p1405 = 0.0;
    p1406 = 0.0;
  }
  // 1348
  uint v1407 = (v165 + 1u);
  uint v1408 = (v168 | v166);
  if ((v1407 > v21))
  {
    // 1411
    float4 v1417 = Fload1(H_Raw(min((v136 ? 0x9423fu : Uload1(t252, (v50 + 8u)).x), 0xf423fu)), min(((((v1408 + v21) << 2u) + v169) + v146), 0x7fffffc0u));
    p1428 = (((127u & asuint(v1417.x)) | (0x1fc00u & (asuint(v1417.x) << 3u))) | (0x7f00000u & (asuint(v1417.x) << 6u)));
  }
  else
  {
    // 1410
    p1428 = p1363;
  }
  // 1427
  bool v1435 = ((128u < v1407) || ((128u < v167) || ((v1407 == 0u) || (v167 == 0u))));
  uint v1436 = (v1435 ? 1u : v167);
  uint v1437 = (v1435 ? 1u : v1407);
  uint v1440 = ((v1437 < 128u) ? v1437 : 128u);
  SetMeshOutputCounts(v1436, v1440);
  if ((v3 < v1440))
  {
    // 1442
    tris[v3] = uint3(0u, 0u, 0u);
  }
  // 1443
  if ((0u == v21))
  {
    // 1445
    if (v1435)
    {
      // 1447
      if ((v3 < v1440))
      {
        // 1449
        tris[v3] = uint3(0u, 0u, 0u);
      }
      else
      {
        // 1448
      }
    }
    else
    {
      // 1446
    }
  }
  else
  {
    // 1444
  }
  // 1450
  if (((v1407 > v21) ? v1435 : true))
  {
    // 1483
  }
  else
  {
    // 1452
    uint v1461 = (((v167 <= (1023u & p1428)) || ((v167 <= ubfe(10u, 20u, p1428)) || (v167 <= ubfe(10u, 10u, p1428)))) ? 0x80000000u : p1428);
    if ((v3 < v1440))
    {
      // 1463
      uint v1465 = (v1461 & 1023u);
      uint v1468 = ubfe(10u, 10u, v1461);
      uint v1471 = ubfe(10u, 20u, v1461);
      bool v1479 = ((((((int)v1461 < (int)0u) || (v1465 >= 128u)) || (v1468 >= 128u)) || (v1471 >= 128u)) || (((v1465 >= v1436) || (v1468 >= v1436)) || (v1471 >= v1436)));
      tris[v3] = uint3((v1479 ? 0u : v1465), (v1479 ? 0u : v1468), (v1479 ? 0u : v1471));
    }
    else
    {
      // 1462
    }
  }
  if (v167 > v21 && !v1435 && v3 < v1436)
  {
    Whole a = (Whole)0; float4 at = float4(p1388, p1389, p1390, p1391);
    a.color0 = float4(p1372, p1373, p1374, p1375); a.color1 = float2(p1401, p1402); a.color2 = float3(p1379, p1380, p1381); a.color3 = float4(p1349, p1350, p1351, p1352);
    a.t0 = float4(asfloat(p1353), p1354, p1355, p1356); a.t1 = float2(p1357, p1358); a.t9 = p1360; a.t2 = float2(p1361, p1362); a.t3 = float3(p1385, p1386, p1387); a.t19 = float3(p1368, p1369, p1371);
    a.t4 = float3(p1376, p1377, p1378); a.t5 = float3(p1382, p1383, p1384); a.t7 = float3(p1395, p1396, p1397); a.t22 = float3(p1398, p1399, p1400);
    points[v3] = shut(at, a, against);
  }
}
