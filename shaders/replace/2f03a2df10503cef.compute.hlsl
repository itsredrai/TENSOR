// 2f03a2df10503cef, compute: CS_DepthProcessingHBO. One group is a block of 8 x 8 texels at half size: nearest and
// farthest depth of each texel, the depth the later passes read, the cells of the light grid the block touches, and for the
// whole block its range of depths and the kinds of surface in it.
//
// The translation numbers its waves with an atomic and a barrier and passes nine words of the block from one half to the
// other one at a time, two barriers each. Here a lane is its thread's index (as in 2561af9577c47289), the nine words are
// gathered with the card's own wave operations and the two halves meet once.
cbuffer ud : register(b0, space0) { uint4 ud_v[2]; }
ByteAddressBuffer tables : register(t252, space1);
ByteAddressBuffer shifts : register(t253, space1);
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
groupshared uint halves[18]; // what the two waves of a group found: 9 words each

// The console's multiplication in which zero times anything is zero.
float mul0(float a, float b) { precise float m = a * b; return select(or(a == 0.0f, b == 0.0f), 0.0f, m); }

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 gid : SV_GroupID, uint t : SV_GroupIndex)
{
    bool v459;
    uint4 v3 = ud_v[1u];
    uint v6 = ((v3.y >> 5u) << 2u);
    uint v11 = ((v3.x >> 5u) << 2u);
    uint v14 = gid.x;
    uint v15 = gid.y;

    uint v24 = (t & 7u);
    uint v26 = t;
    uint v27 = ((v26 >> 3u) & 7u);
    uint v29 = ((v14 << 3u) + v24);
    uint v31 = ((v15 << 3u) + v27);
    uint v32 = (v29 << 1u);
    uint v33 = (v31 << 1u);
    uint v34 = (1u | v32);
    uint v35 = (1u | v33);
    uint v39 = tables.Load((v6 + 48u));
    bool v41 = (int(v39) < 0);
    ByteAddressBuffer h47 = ResourceDescriptorHeap[min(select(v41, 606783u, v39), 999999u)];
    float4 v48 = asfloat(h47.Load4(select(v41, (v39 << 4u), 0u)));
    float v53 = (v48.x * float(v34));
    float v54 = (v48.y * float(v35));
    float v55 = (v48.w + 1.0f);
    uint v57 = tables.Load((v11 + 440u));
    Texture2D<float4> h61 = ResourceDescriptorHeap[min(v57, 999999u)];
    float4 v64 = h61.GatherRed(s0, float2(v53, v54));
    uint v66 = asuint(v64.x);
    uint v71 = tables.Load((v11 + 216u));
    Texture2D<float4> h75 = ResourceDescriptorHeap[min(v71, 999999u)];
    float4 v76 = h75.GatherGreen(s0, float2(v53, v54));
    uint v78 = asuint(v76.x);
    uint v80 = asuint(v76.y);
    uint v82 = asuint(v76.z);
    uint v84 = asuint(v76.w);
    uint v86 = tables.Load((v11 + 292u));
    Texture2D<float4> h90 = ResourceDescriptorHeap[min(v86, 999999u)];
    float4 v91 = h90.GatherAlpha(s0, float2(v53, v54));
    uint v97 = tables.Load((v11 + 500u));
    Texture2D<float4> h101 = ResourceDescriptorHeap[min(v97, 999999u)];
    float4 v102 = h101.GatherRed(s0, float2(v53, v54));
    float v107 = (v55 - v64.w);
    float v108 = (v55 - v64.z);
    float v109 = (v55 - v64.y);
    float v110 = (v55 - v64.x);
    float v112 = (1.0f / v107);
    uint v113 = (3u & v78);
    uint v114 = (7u & v78);
    float v116 = (1.0f / v109);
    float v119 = (1.0f / v108);
    bool v121 = (v48.z == 0.0f);
    float v124 = mul0(v48.z, v112);
    float v125 = (1.0f / v110);
    float v129 = mul0(v48.z, v116);
    float v133 = mul0(v48.z, v119);
    uint v134 = (31u & uint((255.0f * v91.x)));
    float v138 = mul0(v48.z, v125);
    uint v159;
    if (or((2u == v114), (0u == v113)))
    {
        v159 = 0xffffffffu;
    }
    else
    {
        bool v145 = (1u == v113);
        v159 = select(or(and(v145, and((1u < select(v145, (v134 - 21u), 0u)), and((29u != v134), v145))), and((0u == v134), v145)), 0xffffffffu, 0u);
    }
    uint v161 = tables.Load((v11 + 96u));
    bool v163 = (int(v161) < 0);
    ByteAddressBuffer h167 = ResourceDescriptorHeap[min(select(v163, 606783u, v161), 999999u)];
    uint v170 = shifts.Load((min(v161, 0x1fffffu) << 2u));
    bool v171 = (0.0f < v64.x);
    float v193;
    float v194;
    uint v195;
    if (select((0xffffffffu == v159), !or(v171, (0.0f > v64.x)), true))
    {
        v193 = v138;
        v194 = 0.0f;
        v195 = 0u;
    }
    else
    {
        float v182 = asfloat(h167.Load((308u + select(v163, (v161 << 4u), v170))));
        float v184 = mad(v102.x, 2.0f, -1.0f);
        float v187 = ((2.879521f * abs(v184)) * v184);
        v193 = mad((-v187), v182, v138);
        v194 = (v182 * v187);
        v195 = 1u;
    }
    uint v197 = (3u & v80);
    uint v198 = (7u & v80);
    uint v202 = (31u & uint((255.0f * v91.y)));
    uint v220;
    if (select((2u != v198), !(0u != v197), true))
    {
        v220 = 0xffffffffu;
    }
    else
    {
        bool v206 = (1u == v197);
        v220 = select(or(and(v206, and((1u < select(v206, (v202 - 21u), 0u)), and((29u != v202), v206))), and((0u == v202), v206)), 0xffffffffu, 0u);
    }
    bool v221 = (0.0f < v64.y);
    float v243;
    float v244;
    uint v245;
    if (select((0xffffffffu == v220), !or(v221, (0.0f > v64.y)), true))
    {
        v243 = v129;
        v244 = 0.0f;
        v245 = 0u;
    }
    else
    {
        float v232 = asfloat(h167.Load((308u + select(v163, (v161 << 4u), v170))));
        float v234 = mad(v102.y, 2.0f, -1.0f);
        float v237 = ((2.879521f * abs(v234)) * v234);
        v243 = mad((-v237), v232, v129);
        v244 = (v232 * v237);
        v245 = 1u;
    }
    uint v247 = (3u & v82);
    uint v248 = (7u & v82);
    uint v252 = (31u & uint((255.0f * v91.z)));
    uint v269;
    if (or((2u == v248), (0u == v247)))
    {
        v269 = 0xffffffffu;
    }
    else
    {
        bool v255 = (1u == v247);
        v269 = select(or(and(v255, and((1u < select(v255, (v252 - 21u), 0u)), and((29u != v252), v255))), and((0u == v252), v255)), 0xffffffffu, 0u);
    }
    bool v270 = (0.0f < v64.z);
    float v292;
    float v293;
    uint v294;
    if (select((0xffffffffu == v269), !or(v270, (0.0f > v64.z)), true))
    {
        v292 = v133;
        v293 = 0.0f;
        v294 = 0u;
    }
    else
    {
        float v281 = asfloat(h167.Load((308u + select(v163, (v161 << 4u), v170))));
        float v283 = mad(v102.z, 2.0f, -1.0f);
        float v286 = ((2.879521f * abs(v283)) * v283);
        v292 = mad((-v286), v281, v133);
        v293 = (v281 * v286);
        v294 = 1u;
    }
    uint v296 = (3u & v84);
    uint v297 = (7u & v84);
    uint v301 = (31u & uint((255.0f * v91.w)));
    uint v318;
    if (or((2u == v297), (0u == v296)))
    {
        v318 = 0xffffffffu;
    }
    else
    {
        bool v304 = (1u == v296);
        v318 = select(or(and(v304, and((1u < select(v304, (v301 - 21u), 0u)), and((29u != v301), v304))), and((0u == v301), v304)), 0xffffffffu, 0u);
    }
    bool v319 = (0.0f < v64.w);
    bool v321 = or(v319, (0.0f > v64.w));
    float v341;
    float v342;
    uint v343;
    if (select((0xffffffffu == v318), !v321, true))
    {
        v341 = v124;
        v342 = 0.0f;
        v343 = 0u;
    }
    else
    {
        float v330 = asfloat(h167.Load((308u + select(v163, (v161 << 4u), v170))));
        float v332 = mad(v102.w, 2.0f, -1.0f);
        float v335 = ((2.879521f * abs(v332)) * v332);
        v341 = mad((-v335), v330, v124);
        v342 = (v330 * v335);
        v343 = 1u;
    }
    uint v344 = tables.Load(v6);
    bool v346 = (int(v344) < 0);
    ByteAddressBuffer h351 = ResourceDescriptorHeap[min(select(v346, 606783u, v344), 999999u)];
    uint v354 = shifts.Load((min(v344, 0x1fffffu) << 2u));
    uint v356 = select(v346, (v344 << 4u), v354);
    float4 v358 = asfloat(h351.Load4((16u + v356)));
    float4 v364 = asfloat(h351.Load4((32u + v356)));
    float v370 = asfloat(h351.Load((48u + v356)));
    float v372 = mad(v54, -2.0f, 1.0f);
    float v373 = mad(v53, 2.0f, -1.0f);
    float v378 = min(v193, min(min(v243, v292), v341));
    uint v379 = asuint(v378);
    float v380 = max(v193, max(max(v243, v292), v341));
    uint v381 = asuint(v380);
    float v385 = mad(v358.x, v373, mad(v372, v358.y, v358.z));
    float v386 = mad(v358.w, v373, mad(v372, v364.x, v364.y));
    float v387 = mad(v364.z, v373, mad(v372, v364.w, v370));
    uint v390 = tables.Load((v11 + 88u));
    bool v392 = (int(v390) < 0);
    ByteAddressBuffer h397 = ResourceDescriptorHeap[min(select(v392, 606783u, v390), 999999u)];
    uint v400 = shifts.Load((min(v390, 0x1fffffu) << 2u));
    uint v402 = select(v392, (v390 << 4u), v400);
    float4 v404 = asfloat(h397.Load4((1200u + v402)));
    float v410 = asfloat(h397.Load((1292u + v402)));
    float v417 = rsqrt(mad(v387, v387, mad(v385, v385, (v386 * v386))));
    float v418 = select((0u == (1u & (v31 ^ v29))), v380, v378);
    float v419 = (v385 * v418);
    float v421 = (v386 * v418);
    float v423 = (v387 * v418);
    bool v426 = (v417 == 0.0f);
    float v428 = mul0(v385, v417);
    float v431 = mul0(v386, v417);
    float v434 = mul0(v387, v417);
    uint v435 = (v27 << 3u);
    uint v437 = tables.Load((v6 + 36u));
    RWTexture2D<float4> h441 = ResourceDescriptorHeap[min(v437, 999999u)];
    h441[uint2(v29, v31)] = float4(v380, v380, v380, v380);
    uint v445 = (1836u + v402);
    uint v447;
    uint v448;
    float v449;
    float v450;
    float v451;
    v447 = 0u;
    v448 = 0u;
    v449 = mad(v404.w, v419, v404.x);
    v450 = mad(v404.w, v421, v404.y);
    v451 = mad(v410, v423, v404.z);
    [loop] for (;;)
    {
        bool v453 = (abs(v449) > 1.0f);
        bool v455 = (abs(v450) > 1.0f);
        bool v457 = (abs(v451) > 1.0f);
        v459 = or(v457, or(v455, v453));
        uint v472;
        if (select(or(v457, v455), false, !v453))
        {
            v472 = 0u;
        }
        else
        {
            float v464 = asfloat(h397.Load(v445));
            v472 = select(((asuint(v464) - 1u) > v448), 0xffffffffu, 0u);
        }
        if (!(0xffffffffu == v472))
        {
            break;
        }
        uint v1638 = (v448 + 1u);
        uint v1639 = (v1638 << 4u);
        uint v1640 = (v1639 + 1200u);
        uint v1641 = (v1639 + 1292u);
        float v1645 = asfloat(h397.Load(min(max(v1640, (v1640 + v402)), 0x7fffffc0u)));
        uint v1647 = (v1639 + 1204u);
        float v1651 = asfloat(h397.Load(min(max(v1647, (v1647 + v402)), 0x7fffffc0u)));
        uint v1653 = (v1639 + 1208u);
        float v1657 = asfloat(h397.Load(min(max(v1653, (v1653 + v402)), 0x7fffffc0u)));
        uint v1659 = (v1639 + 1212u);
        float v1663 = asfloat(h397.Load(min(max(v1659, (v1659 + v402)), 0x7fffffc0u)));
        float v1668 = asfloat(h397.Load(min(max(v1641, (v1641 + v402)), 0x7fffffc0u)));
        uint v1673 = (v447 + 1u);
        if ((v1673 < 4096u))
        {
            v447 = v1673;
            v448 = v1638;
            v449 = mad(v1663, v419, v1645);
            v450 = mad(v1663, v421, v1651);
            v451 = mad(v1668, v423, v1657);
            continue;
        }
        return;
    }
    if (!v459)
    {
        uint v477 = tables.Load((v11 + 676u));
        RWBuffer<float4> h481 = ResourceDescriptorHeap[min(v477, 999999u)];
        float2 v483 = asfloat(h397.Load2((1032u + v402)));
        uint v485 = asuint(v483.x);
        uint v487 = asuint(v483.y);
        float v489 = mad(v451, 0.5f, 0.5f);
        float v490 = mad(v450, 0.5f, 0.5f);
        float v491 = mad(v449, 0.5f, 0.5f);
        float v493 = float(v485);
        float v494 = float(v487);
        float v499 = mad((-v494), v489, 0.5f);
        float v501 = (-v493);
        float v502 = mad(v501, v490, 0.5f);
        uint v504 = uint(int(mad(v494, v489, -0.5f)));
        uint v505 = uint(int(mad(v493, v490, -0.5f)));
        float v506 = mad(v501, v491, 0.5f);
        uint v507 = uint(int(mad(v493, v491, -0.5f)));
        uint v508 = (1u + v504);
        uint v509 = (1u + v505);
        uint v510 = (((v485 * uint(float(v448))) * v485) * v487);
        float v515 = (v502 + float(int(v505)));
        float v516 = (v499 + float(int(v504)));
        uint v517 = (v504 + v510);
        uint v518 = (v508 + v510);
        float v519 = (v499 + float(int(v508)));
        float v520 = (v502 + float(int(v509)));
        bool v521 = (v485 <= v505);
        bool v522 = (v487 <= v504);
        bool v523 = or(v522, v521);
        float v524 = (v515 * v515);
        bool v525 = (v515 == 0.0f);
        bool v526 = (v516 == 0.0f);
        float v527 = (-v431);
        bool v528 = (v527 == 0.0f);
        float v529 = (-v428);
        float v530 = (-v434);
        uint v531 = (v487 * v505);
        uint v532 = (v517 + v531);
        bool v533 = (v487 <= v508);
        bool v534 = (v519 == 0.0f);
        uint v535 = (v518 + v531);
        bool v536 = (v485 <= v509);
        float v537 = (v520 * v520);
        bool v538 = (v520 == 0.0f);
        uint v539 = (v487 * v509);
        uint v540 = (v517 + v539);
        uint v541 = (v518 + v539);
        uint v543;
        v543 = 0u;
        [loop] for (;;)
        {
            uint v545 = ((v543 >> 2u) + v507);
            bool v546 = (v485 <= v545);
            if (!or(v546, v523))
            {
                if ((-1 < int(((v504 | v545) | v505))))
                {
                    float v555 = (v506 + float(int(v545)));
                    float v558 = rsqrt(mad(v516, v516, mad(v555, v555, v524)));
                    bool v560 = (v558 == 0.0f);
                    float v562 = mul0(v558, v515);
                    if ((0.0f < saturate(mad(mul0(v558, v516), v530, mad(v529, mul0(v558, v555), mul0(v527, v562))))))
                    {
                        h481[min((v532 + ((v487 * v545) * v485)), 0x7ffffffu)] = float4(3e-45f, 3e-45f, 3e-45f, 3e-45f);
                    }
                }
            }
            if (!or(v533, or(v546, v521)))
            {
                if ((-1 < int(((v508 | v545) | v505))))
                {
                    float v595 = (v506 + float(int(v545)));
                    float v598 = rsqrt(mad(v519, v519, mad(v595, v595, v524)));
                    bool v600 = (v598 == 0.0f);
                    float v602 = mul0(v598, v515);
                    if ((0.0f < saturate(mad(mul0(v598, v519), v530, mad(v529, mul0(v598, v595), mul0(v527, v602))))))
                    {
                        h481[min((v535 + ((v487 * v545) * v485)), 0x7ffffffu)] = float4(3e-45f, 3e-45f, 3e-45f, 3e-45f);
                    }
                }
            }
            if (!or(v536, or(v546, v522)))
            {
                if ((-1 < int(((v504 | v545) | v509))))
                {
                    float v635 = (v506 + float(int(v545)));
                    float v638 = rsqrt(mad(v516, v516, mad(v635, v635, v537)));
                    bool v640 = (v638 == 0.0f);
                    float v642 = mul0(v638, v520);
                    if ((0.0f < saturate(mad(mul0(v638, v516), v530, mad(v529, mul0(v638, v635), mul0(v527, v642))))))
                    {
                        h481[min((v540 + ((v487 * v545) * v485)), 0x7ffffffu)] = float4(3e-45f, 3e-45f, 3e-45f, 3e-45f);
                    }
                }
            }
            if (!or(v536, or(v533, v546)))
            {
                if ((-1 < int(((v508 | v545) | v509))))
                {
                    float v675 = (v506 + float(int(v545)));
                    float v678 = rsqrt(mad(v519, v519, mad(v675, v675, v537)));
                    bool v680 = (v678 == 0.0f);
                    float v682 = mul0(v678, v520);
                    if ((0.0f < saturate(mad(mul0(v678, v519), v530, mad(v529, mul0(v678, v675), mul0(v527, v682))))))
                    {
                        h481[min((v541 + ((v487 * v545) * v485)), 0x7ffffffu)] = float4(3e-45f, 3e-45f, 3e-45f, 3e-45f);
                    }
                }
            }
            uint v706 = (v543 + 4u);
            if ((v706 == 8u))
            {
                break;
            }
            v543 = v706;
            continue;
        }
    }
    uint v712 = tables.Load((v6 + 40u));
    RWTexture2D<float4> h716 = ResourceDescriptorHeap[min(v712, 999999u)];
    bool v717 = (7u == v114);
    bool v719 = (7u == v198);
    bool v720 = (7u == v248);
    bool v721 = (1u == v197);
    bool v723 = (3u == v248);
    bool v724 = (1u == v113);
    bool v725 = (3u == v114);
    bool v726 = (3u == v198);
    bool v729 = (1u == v247);
    bool v744 = (7u == v297);
    uint v746 = (((((v78 >> 1u) & 4u) | select(v717, 2u, 0u)) | select(v724, 1u, 0u)) | select(v725, 8u, 0u));
    uint v748 = (((((v80 >> 1u) & 4u) | select(v719, 2u, 0u)) | select(v721, 1u, 0u)) | select(v726, 8u, 0u));
    bool v749 = (3u == v297);
    bool v750 = (1u == v296);
    uint v752 = (((((v82 >> 1u) & 4u) | select(v720, 2u, 0u)) | select(v729, 1u, 0u)) | select(v723, 8u, 0u));
    uint v765 = (((((v84 >> 1u) & 4u) | select(v744, 2u, 0u)) | select(v750, 1u, 0u)) | select(v749, 8u, 0u));
    uint v771 = (((v748 | v746) | v752) | v765);
    uint v781 = (((select(v719, 45u, v748) & select(v717, 45u, v746)) & select(v720, 45u, v752)) & select(v744, 45u, v765));
    uint v787 = (0xffffffffu + v34);
    bool v791 = or((6u == v134), and((5u == v134), v725));
    bool v792 = (0u == v195);
    uint v798;
    if (v792)
    {
        float v796 = (v64.x * select(v791, -1.0f, 1.0f));
        h716[uint2(v787, v35)] = float4(v796, v796, v796, v796);
        v798 = v66;
    }
    else
    {
        v798 = v752;
    }
    uint v815;
    if (v792)
    {
        v815 = v798;
    }
    else
    {
        float v805 = mad((1.0f / mad(v194, (-v110), v48.z)), (-(v48.z * v110)), v55);
        float v807 = select(v791, -1.0f, 1.0f);
        float v812 = mul0(v805, v807);
        h716[uint2(v787, v35)] = float4(v812, v812, v812, v812);
        v815 = asuint(v805);
    }
    float v819 = min(10000000.0f, asfloat(v815));
    bool v821 = or((6u == v202), and((5u == v202), v726));
    bool v822 = (0u == v245);
    float v828;
    float v829;
    if (v822)
    {
        float v826 = (v64.y * select(v821, -1.0f, 1.0f));
        h716[uint2(v34, v35)] = float4(v826, v826, v826, v826);
        v828 = v64.y;
        v829 = v826;
    }
    else
    {
        v828 = v109;
        v829 = v244;
    }
    float v845;
    if (v822)
    {
        v845 = v828;
    }
    else
    {
        float v836 = mad((1.0f / mad(v829, (-v828), v48.z)), (-(v48.z * v828)), v55);
        float v837 = select(v821, -1.0f, 1.0f);
        float v842 = mul0(v836, v837);
        h716[uint2(v34, v35)] = float4(v842, v842, v842, v842);
        v845 = v836;
    }
    float v848 = min(v819, v845);
    uint v849 = (0xffffffffu + v35);
    float v852 = select(or((6u == v252), and((5u == v252), v723)), -1.0f, 1.0f);
    bool v853 = (0u == v294);
    float v858;
    float v859;
    if (v853)
    {
        float v856 = (v64.z * v852);
        h716[uint2(v34, v849)] = float4(v856, v856, v856, v856);
        v858 = v64.z;
        v859 = v856;
    }
    else
    {
        v858 = v108;
        v859 = v852;
    }
    float v874;
    if (v853)
    {
        v874 = v858;
    }
    else
    {
        float v866 = mad((1.0f / mad(v293, (-v858), v48.z)), (-(v48.z * v858)), v55);
        float v871 = mul0(v866, v859);
        h716[uint2(v34, v849)] = float4(v871, v871, v871, v871);
        v874 = v866;
    }
    float v877 = min(v848, v874);
    bool v879 = or((6u == v301), and((5u == v301), v749));
    bool v880 = (0u == v343);
    float v886;
    if (v880)
    {
        float v884 = (v64.w * select(v879, -1.0f, 1.0f));
        h716[uint2(v787, v849)] = float4(v884, v884, v884, v884);
        v886 = v64.w;
    }
    else
    {
        v886 = v55;
    }
    float v902;
    if (v880)
    {
        v902 = v886;
    }
    else
    {
        float v893 = mad((-(v48.z * v107)), (1.0f / mad((-v107), v342, v48.z)), v886);
        float v894 = select(v879, -1.0f, 1.0f);
        float v899 = mul0(v893, v894);
        h716[uint2(v787, v849)] = float4(v899, v899, v899, v899);
        v902 = v893;
    }
    uint v903 = (v27 | v24);
    float v904 = min(v877, v902);
    uint v905 = asuint(v904);
    uint v906 = (v24 << 1u);
    uint v907 = (v27 >> 1u);
    bool v909 = (0u == (1u & v903));
    uint v912 = tables.Load((v6 + 12u));
    RWTexture2D<float4> h916 = ResourceDescriptorHeap[min(v912, 999999u)];
    h916[uint2(v29, v31)] = float4(v904, v904, v904, v904);
    float v932 = min(v904, WaveReadLaneAt(v904, WaveGetLaneIndex() ^ 1u));
    v932 = min(v932, WaveReadLaneAt(v932, WaveGetLaneIndex() ^ 8u));
    if (v909)
    {
        uint v934 = tables.Load((v6 + 20u));
        RWTexture2D<float4> h938 = ResourceDescriptorHeap[min(v934, 999999u)];
        h938[uint2((v29 >> 1u), (v31 >> 1u))] = float4(v932, v932, v932, v932);
    }
    bool v940 = (0.0f == v64.y);
    bool v941 = (0.0f == v64.z);
    bool v942 = (0.0f == v64.w);
    bool v943 = (0.0f == v64.x);
    float v952 = max(select(v943, 0.0f, v193), max(max(select(v940, 0.0f, v243), select(v941, 0.0f, v292)), select(v942, 0.0f, v341)));
    uint v957 = (((14u & v32) << 8u) | (14u & v33));
    uint v958 = (v957 | (f32tof16(v341) << 16u));
    uint v963 = ((v957 | (f32tof16(v292) << 16u)) | 256u);
    uint v969 = ((v957 | (f32tof16(v243) << 16u)) | 257u);
    uint v974 = ((v957 | (f32tof16(v193) << 16u)) | 1u);
    uint v978 = min(min(min(select(v943, 0xffffffffu, v974), select(v940, 0xffffffffu, v969)), select(v941, 0xffffffffu, v963)), select(v321, v958, 0xffffffffu));

    bool v1000 = select(and(v943, and(v942, v941)), !v940, true);
    uint v1001 = max(max(max(select(v943, 0u, v974), select(v940, 0u, v969)), select(v941, 0u, v963)), select(v942, 0u, v958));
    bool v1131 = (0.0f >= v64.x);
    bool v1132 = (0.0f >= v64.y);
    bool v1133 = (0.0f >= v64.z);
    bool v1134 = (0.0f >= v64.w);
    uint v1613;
    uint v1614;
    if (and(v1134, and(v1133, and(v1132, v1131))))
    {
        v1613 = 0u;
        v1614 = v78;
    }
    else
    {
        float4 v1140 = h101.GatherGreen(s0, float2(v53, v54));
        uint v1210;
        if (!(0u == (72u & v78)))
        {
            v1210 = 0u;
        }
        else
        {
            uint v1149 = tables.Load((v6 + 44u));
            bool v1151 = (int(v1149) < 0);
            ByteAddressBuffer h1157 = ResourceDescriptorHeap[min(select(v1151, 606783u, v1149), 999999u)];
            float2 v1159 = asfloat(h1157.Load2((select(v1151, (v1149 << 4u), 0u) + 192u)));
            float3 v1163 = asfloat(h397.Load3((524u + v402)));
            uint v1165 = asuint(v1163.x);
            uint v1167 = asuint(v1163.y);
            uint v1182 = tables.Load((v6 + 4u));
            Texture2D<float4> h1186 = ResourceDescriptorHeap[min(v1182, 999999u)];
            float4 v1189 = h1186.SampleLevel(s1, float2(mad(f16tof32((v1165 >> 16u)), (v419 - v1159.x), f16tof32((v1167 >> 16u))), mad(f16tof32(v1165), (v421 - v1159.y), f16tof32(v1167))), 0.0f);
            float v1194 = saturate((1.1111112f * (-0.1f + v1189.y)));
            bool v1201 = select(and(v1134, and(v1133, v1132)), !v1131, true);
            v1210 = select(and((((asuint(v1163.z) >> 12u) & 1u) == 1u), v1201), select(and((4u == v114), v1201), asuint((v1194 * v1189.z)), asuint(v1194)), 0u);
        }
        float v1283;
        uint v1284;
        float v1285;
        uint v1286;
        if (!v171)
        {
            v1283 = 0.0f;
            v1284 = v78;
            v1285 = 0.0f;
            v1286 = 0u;
        }
        else
        {
            float v1214 = asfloat(h397.Load((504u + v402)));
            float v1217 = saturate(v1140.x);
            float v1223 = (1.0f / (0.48392156f + (-f16tof32((asuint(v1214) >> 16u)))));
            uint v1224 = asuint(v1223);
            bool v1230 = select(and(v1134, and(v1133, v1132)), !v1131, true);
            float v1233 = (-0.02f + v1217);
            float v1235 = asfloat(select(and(isinf(v1223), v1230), (0x7fffffffu & v1224), v1224));
            bool v1237 = (v1235 == 0.0f);
            float v1241 = saturate(mul0(v1235, v1233));
            bool v1248 = and((0u == (8u & v78)), select((0u == (64u & v78)), v1230, and((67u == (71u & v78)), v1230)));
            float v1259 = min(max(mad((-saturate(((-10.0f * v1217) + 1.0f))), max(saturate((-v1140.x)), asfloat(v1210)), v1217), -1.0f), 1.0f);
            float v1260 = select(v1248, v1259, v1140.x);
            float v1263 = select(v1248, (-0.02f + saturate(v1260)), v1241);
            float v1269 = select(v1248, saturate(mul0(v1235, v1263)), v1241);
            float v1273 = (-0.02f + saturate((-v1260)));
            v1283 = v1269;
            v1284 = asuint(v1273);
            v1285 = saturate((1.0204082f * v1273));
            v1286 = select(and((0.001f < abs((v1241 - v1269))), v1230), 1u, 0u);
        }
        bool v1293 = and(v724, select((2u > select(v724, (v134 - 21u), v1284)), v724, and((29u == v134), v724)));
        uint v1294 = select(v1293, 16u, 0u);
        bool v1303 = select(and(v1134, and(v1133, v1132)), !v1131, true);
        uint v1310 = (select(and((0.02f < select(v1293, 0.0f, v1283)), v1303), 1u, 0u) | select(and((0u != v134), v1303), (32u | v1294), v1294));
        uint v1314 = select(select((0.02f < select(v1293, 0.0f, v1285)), v1303, and((0u != v1286), v1303)), (4u | v1310), v1310);
        float v1383;
        uint v1384;
        float v1385;
        uint v1386;
        if (!v221)
        {
            v1383 = 0.0f;
            v1384 = v80;
            v1385 = 0.0f;
            v1386 = 0u;
        }
        else
        {
            float v1318 = asfloat(h397.Load((504u + v402)));
            float v1321 = saturate(v1140.y);
            float v1327 = (1.0f / (0.48392156f + (-f16tof32((asuint(v1318) >> 16u)))));
            uint v1328 = asuint(v1327);
            float v1329 = (-0.02f + v1321);
            float v1337 = asfloat(select(and(isinf(v1327), v1303), (0x7fffffffu & v1328), v1328));
            bool v1339 = (v1337 == 0.0f);
            float v1343 = saturate(mul0(v1337, v1329));
            bool v1348 = and((0u == (8u & v80)), select((0u == (64u & v80)), v1303, and((67u == (71u & v80)), v1303)));
            float v1359 = min(max(mad((-saturate(((-10.0f * v1321) + 1.0f))), max(saturate((-v1140.y)), asfloat(v1210)), v1321), -1.0f), 1.0f);
            float v1360 = select(v1348, v1359, v1140.y);
            float v1363 = select(v1348, (-0.02f + saturate(v1360)), v1343);
            float v1369 = select(v1348, saturate(mul0(v1337, v1363)), v1343);
            float v1373 = (-0.02f + saturate((-v1360)));
            v1383 = saturate((1.0204082f * v1373));
            v1384 = asuint(v1373);
            v1385 = v1369;
            v1386 = select(and((0.001f < abs((v1343 - v1369))), v1303), 1u, 0u);
        }
        bool v1395 = and(v721, select((2u > select(v721, (v202 - 21u), v1384)), v721, and((29u == v202), v721)));
        uint v1396 = select(v1395, select(v721, (16u | v1314), v1384), v1314);
        uint v1408 = (select(and((0.02f < select(v1395, 0.0f, v1385)), v1303), 1u, 0u) | select(and((0u != v202), v1303), (32u | v1396), v1396));
        uint v1412 = select(select((0.02f < select(v1395, 0.0f, v1383)), v1303, and((0u != v1386), v1303)), (4u | v1408), v1408);
        float v1481;
        float v1482;
        uint v1483;
        uint v1484;
        if (!v270)
        {
            v1481 = 0.0f;
            v1482 = 0.0f;
            v1483 = v82;
            v1484 = 0u;
        }
        else
        {
            float v1416 = asfloat(h397.Load((504u + v402)));
            float v1419 = saturate(v1140.z);
            float v1425 = (1.0f / (0.48392156f + (-f16tof32((asuint(v1416) >> 16u)))));
            uint v1426 = asuint(v1425);
            float v1431 = (-0.02f + v1419);
            float v1433 = asfloat(select(and(isinf(v1425), v1303), (0x7fffffffu & v1426), v1426));
            bool v1435 = (v1433 == 0.0f);
            float v1439 = saturate(mul0(v1433, v1431));
            bool v1446 = and((0u == (8u & v82)), select((0u == (64u & v82)), v1303, and((67u == (71u & v82)), v1303)));
            float v1457 = min(max(mad((-saturate(((-10.0f * v1419) + 1.0f))), max(saturate((-v1140.z)), asfloat(v1210)), v1419), -1.0f), 1.0f);
            float v1458 = select(v1446, v1457, v1140.z);
            float v1461 = select(v1446, (-0.02f + saturate(v1458)), v1439);
            float v1467 = select(v1446, saturate(mul0(v1433, v1461)), v1439);
            float v1471 = (-0.02f + saturate((-v1458)));
            v1481 = v1467;
            v1482 = saturate((1.0204082f * v1471));
            v1483 = asuint(v1471);
            v1484 = select(and((0.001f < abs((v1439 - v1467))), v1303), 1u, 0u);
        }
        bool v1493 = and(v729, select((2u > select(v729, (v252 - 21u), v1483)), v729, and((29u == v252), v729)));
        uint v1494 = select(v1493, select(v729, (16u | v1412), v1483), v1412);
        uint v1506 = (select(and((0.02f < select(v1493, 0.0f, v1481)), v1303), 1u, 0u) | select(and((0u != v252), v1303), (32u | v1494), v1494));
        uint v1510 = select(select((0.02f < select(v1493, 0.0f, v1482)), v1303, and((0u != v1484), v1303)), (4u | v1506), v1506);
        uint v1580;
        uint v1581;
        uint v1582;
        float v1583;
        if (!v319)
        {
            v1580 = v1210;
            v1581 = 0u;
            v1582 = 0u;
            v1583 = 0.0f;
        }
        else
        {
            float v1514 = asfloat(h397.Load((504u + v402)));
            float v1517 = saturate(v1140.w);
            float v1523 = (1.0f / (0.48392156f + (-f16tof32((asuint(v1514) >> 16u)))));
            uint v1524 = asuint(v1523);
            float v1529 = (-0.02f + v1517);
            float v1531 = asfloat(select(and(isinf(v1523), v1303), (0x7fffffffu & v1524), v1524));
            bool v1533 = (v1531 == 0.0f);
            float v1537 = saturate(mul0(v1531, v1529));
            bool v1544 = and((0u == (8u & v84)), select((0u == (64u & v84)), v1303, and((67u == (71u & v84)), v1303)));
            float v1547 = asfloat(v1210);
            float v1556 = select(v1544, min(max(mad((-saturate(((-10.0f * v1517) + 1.0f))), max(saturate((-v1140.w)), v1547), v1517), -1.0f), 1.0f), v1140.w);
            float v1559 = select(v1544, (-0.02f + saturate(v1556)), v1547);
            float v1565 = select(v1544, saturate(mul0(v1531, v1559)), v1537);
            float v1570 = (-0.02f + saturate((-v1556)));
            v1580 = asuint(v1570);
            v1581 = asuint(v1565);
            v1582 = select(and((0.001f < abs((v1537 - v1565))), v1303), 1u, 0u);
            v1583 = saturate((1.0204082f * v1570));
        }
        bool v1592 = and(v750, select((2u > select(v750, (v301 - 21u), v1580)), v750, and((29u == v301), v750)));
        uint v1593 = select(v1592, select(v750, (16u | v1510), v1580), v1510);
        uint v1594 = select(v1592, 0u, v1581);
        uint v1606 = (select(and((0.02f < asfloat(v1594)), v1303), 1u, 0u) | select(and((0u != v301), v1303), (32u | v1593), v1593));
        v1613 = select(select((0.02f < select(v1592, 0.0f, v1583)), v1303, and((0u != v1582), v1303)), (4u | v1606), v1606);
        v1614 = v1594;
    }
    // the nine words of each wave, and one meeting of the two
    {
        const uint any_kind = WaveActiveBitOr(v771), all_kinds = WaveActiveBitAnd(v781), some = WaveActiveAnyTrue(v1000) ? 1u : 0u, first = WaveActiveMin(v978), last = WaveActiveMax(v1001), found = WaveActiveBitOr(v1613);
        const float least = WaveActiveMin(v378), most = WaveActiveMax(v380), most_drawn = WaveActiveMax(v952);
        if ((t & 31u) == 0u)
        {
            const uint h = (t >> 5u) * 9u;
            halves[h] = any_kind;
            halves[h + 1u] = all_kinds;
            halves[h + 2u] = asuint(least);
            halves[h + 3u] = asuint(most);
            halves[h + 4u] = asuint(most_drawn);
            halves[h + 5u] = some;
            halves[h + 6u] = first;
            halves[h + 7u] = last;
            halves[h + 8u] = found;
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (t == 0u)
    {
        const uint kinds = halves[1] & halves[10];
        uint v1095 = select((kinds & 32u) != 0u, 2u, kinds & 15u);
        float v1098 = asfloat(h351.Load((56u + v356)));
        uint v1103 = tables.Load((v6 + 8u));
        RWTexture2D<float4> h1107 = ResourceDescriptorHeap[min(v1103, 999999u)];
        h1107[uint2(v14, v15)] = float4(min(asfloat(halves[2]), asfloat(halves[11])), max(asfloat(halves[3]), asfloat(halves[12])), 0.0f, 0.0f);
        float v1109 = select((halves[5] | halves[14]) != 0u, max(asfloat(halves[4]), asfloat(halves[13])), v1098);
        uint v1111 = tables.Load((v6 + 28u));
        RWTexture2D<float4> h1115 = ResourceDescriptorHeap[min(v1111, 999999u)];
        h1115[uint2(v14, v15)] = float4(v1109, v1109, v1109, v1109);
        float v1116 = asfloat(((max(halves[7], halves[16]) & 65535u) | (min(halves[6], halves[15]) << 16u)));
        uint v1118 = tables.Load((v6 + 32u));
        RWTexture2D<float4> h1122 = ResourceDescriptorHeap[min(v1118, 999999u)];
        h1122[uint2(v14, v15)] = float4(v1116, v1116, v1116, v1116);
        float v1123 = asfloat((v1095 | ((halves[0] | halves[9]) << 4u)));
        uint v1125 = tables.Load((v6 + 16u));
        RWTexture2D<float4> h1129 = ResourceDescriptorHeap[min(v1125, 999999u)];
        h1129[uint2(v14, v15)] = float4(v1123, v1123, v1123, v1123);
        uint v1630 = tables.Load((v6 + 24u));
        RWTexture2D<uint> h1634 = ResourceDescriptorHeap[min(v1630, 999999u)];
        InterlockedOr(h1634[uint2(((v29 >> 4u) & 0x7ffffffu), ((v31 >> 4u) & 0x7ffffffu))], halves[8] | halves[17]);
    }
}