// 545138fdb1d94e1b, compute: CS_MultipleScattering. One group is one texel of the 32 x 32 table of light that has been
// scattered more than once: 64 threads each follow one direction (8 around, 8 up and down) through the air in 20 or 6
// steps, then the group adds them up in pairs.
//
// The sun stands in the plane x = 0 of this table, so a direction and its mirror in x bring the same light as long as the
// planet's centre has x = 0 (it always had; the constant is asked, and all 64 are followed otherwise). The first 32
// threads follow one side and write for both; the sums are taken in the title's order, so the table is the same to the bit.
cbuffer ud : register(b0, space0) { uint4 ud_v[2]; }
ByteAddressBuffer tables : register(t252, space1);
SamplerState s0 : register(s0, space0);
groupshared uint lds[384];

// The console's multiplication in which zero times anything is zero.
float mul0(float a, float b) { precise float m = a * b; return select(or(a == 0.0f, b == 0.0f), 0.0f, m); }

[numthreads(1, 1, 64)]
void main(uint3 gid : SV_GroupID, uint3 tid : SV_GroupThreadID)
{
    precise float v512;
    precise float v516;
    precise float v513;
    precise float v515;
    precise float v517;
    precise float v514;
    uint v1 = gid.x;
    uint v2 = gid.y;
    uint v3 = gid.z;
    uint v4 = tid.z;
    uint4 v7 = ud_v[1u];
    precise float v13 = (0.5f + float(v1));
    precise float v15 = (0.5f + float(v2));
    uint v23 = tables.Load((((v7.x >> 5u) << 2u) + 68u));
    bool v25 = (int(v23) < 0);
    uint v28 = select(v25, (v23 << 4u), 0u);
    ByteAddressBuffer h31 = ResourceDescriptorHeap[min(select(v25, 606783u, v23), 999999u)];
    float4 v33 = asfloat(h31.Load4((v28 + 32u)));
    // With the planet's centre at x = 0 the light that comes from a direction and from its mirror in x is the same: the
    // first 32 threads take the directions of one side and write for both.
    const uint thread = ((v3 << 6u) + v4);
    const bool half_sphere = v33.y == 0.0f && v3 == 0u;
    const uint ring = thread >> 3u;
    const uint v11 = half_sphere ? ((ring < 2u ? ring : ring + 4u) << 3u) + (thread & 7u) : thread, mirrored = ((3u - (v11 >> 3u)) & 7u) * 8u + (v11 & 7u);
    const bool works = !half_sphere || thread < 32u;
    float v39 = asfloat(h31.Load((v28 + 80u)));
    precise float v41 = mad(0.06451613f, v13, -1.032258f);
    bool v42 = (v41 > 0.0f);
    precise float v47 = saturate(mad((-v41), v41, 1.0f));
    precise float v48 = (v41 * v41);
    precise float v49 = sqrt(v47);
    precise float v53 = mad(((-0.01f + v39) - v33.x), saturate(mad(0.032258064f, v15, -0.006129032f)), v33.x);
    precise float v56 = (0.5f + float((v11 >> 3u)));
    precise float v61 = ((0.5f + float(v11)) - float((0xfffffff8u & v11)));
    precise float v63 = mad(0.125f, v56, (-trunc((0.125f * v56))));
    precise float v67 = ((v63 - round(v63)) * 6.2831855f);
    precise float v72 = mad(0.0625f, v61, (-trunc((0.0625f * v61))));
    precise float v75 = ((v72 - round(v72)) * 6.2831855f);
    precise float v76 = cos(v75);
    precise float v77 = sin(v75);
    precise float v78 = (cos(v67) * v77);
    precise float v79 = (sin(v67) * v77);
    precise float v81 = sqrt((v53 * v53));
    precise float v100;
    precise float v101;
    if ((v81 > (0.05f + v33.x)))
    {
        v100 = v53;
        v101 = v81;
    }
    else
    {
        precise float v84 = (v81 - v33.x);
        precise float v85 = (1.0f / v81);
        precise float v96 = (v33.x + max(min(v84, 0.05f), min(max(v84, 0.05f), (v39 - v33.x))));
        v100 = (v96 * mul0(v53, v85));
        v101 = v96;
    }
    precise float v104 = (v100 - v33.w);
    precise float v108 = (-v33.y);
    precise float v111 = mad(v104, v104, mad(v33.z, v33.z, (v33.y * v33.y)));
    precise float v112 = mad(v76, v76, mad(v78, v78, (v79 * v79)));
    precise float v113 = (v33.x * v33.x);
    precise float v115 = (mad(v104, v76, mad(v108, v78, (-(v33.z * v79)))) * 2.0f);
    precise float v118 = (4.0f * v112);
    precise float v121 = (v115 * v115);
    precise float v123 = mad(v115, v115, (-(v118 * mad(v33.x, (-v33.x), v111))));
    bool v125 = !(0.0f == v112);
    bool v126 = select((0.0f > v123), false, v125);
    precise float v127 = (v112 + v112);
    precise float v130 = select(v126, sqrt(v123), v123);
    precise float v131 = (1.0f / select(v126, v127, -1.0f));
    precise float v133 = (-v115);
    precise float v134 = (v133 - v130);
    precise float v135 = (v130 - v115);
    bool v138 = (select(v126, v131, -1.0f) == 0.0f);
    precise float v141 = select(v126, select(or((v134 == 0.0f), v138), 0.0f, (v134 * v131)), -1.0f);
    precise float v146 = select(v126, select(or((v135 == 0.0f), v138), 0.0f, (v135 * v131)), -1.0f);
    bool v147 = (0.0f > v141);
    bool v148 = (0.0f > v146);
    precise float v164;
    if (and(v148, v147))
    {
        v164 = -1.0f;
    }
    else
    {
        bool v154 = !v147;
        v164 = select(select(v148, false, v154), max(0.0f, min(v141, v146)), select(and(v148, v154), max(0.0f, v141), select(select(v148, false, v147), max(0.0f, v146), -1.0f)));
    }
    precise float v167 = (v39 * v39);
    precise float v169 = mad((-v118), mad((-v39), v39, v111), v121);
    bool v171 = select((0.0f > v169), false, v125);
    precise float v174 = select(v171, sqrt(v169), -1.0f);
    precise float v175 = (1.0f / select(v171, v127, v101));
    precise float v177 = (v133 - v174);
    precise float v178 = (v174 - v115);
    bool v181 = (select(v171, v175, v101) == 0.0f);
    precise float v184 = select(v171, select(or((v177 == 0.0f), v181), 0.0f, (v177 * v175)), -1.0f);
    precise float v189 = select(v171, select(or((v178 == 0.0f), v181), 0.0f, (v178 * v175)), -1.0f);
    bool v190 = (0.0f > v184);
    bool v191 = (0.0f > v189);
    precise float v207;
    if (and(v191, v190))
    {
        v207 = -1.0f;
    }
    else
    {
        bool v197 = !v190;
        v207 = select(select(v191, false, v197), max(0.0f, min(v184, v189)), select(and(v191, v197), max(0.0f, v184), select(select(v191, false, v190), max(0.0f, v189), -1.0f)));
    }
    precise float v214 = min(1000000.0f, select((0.0f < v164), select((0.0f < v207), min(v207, v164), 0.0f), max(0.0f, v207)));
    uint v547;
    uint v548;
    uint v549;
    uint v550;
    uint v551;
    uint v552;
    if (works && (0.0f < v214))
    {
        float4 v219 = asfloat(h31.Load4((v28 + 48u)));
        float4 v225 = asfloat(h31.Load4((v28 + 64u)));
        float3 v231 = asfloat(h31.Load3((v28 + 96u)));
        float4 v236 = asfloat(h31.Load4((v28 + 112u)));
        precise float v242 = (v47 + v48);
        precise float v243 = max(0.0f, (v167 - v113));
        precise float v244 = (4.0f * v242);
        precise float v247 = rsqrt(v243);
        precise float v248 = sqrt(v243);
        precise float v249 = (v231.x + v225.y);
        precise float v250 = (v231.y + v225.z);
        precise float v251 = (v231.z + v225.w);
        float4 v253 = asfloat(h31.Load4((v28 + 128u)));
        precise float v258 = (1.0f / (v242 + v242));
        precise float v259 = select(v42, 20.0f, 6.0f);
        precise float v260 = (1.0f / v259);
        precise float v262 = (1.0f / (-v219.x));
        precise float v264 = (1.0f / (-v225.x));
        bool v265 = (v260 == 0.0f);
        precise float v266 = (-v33.z);
        bool v267 = (v247 == 0.0f);
        uint v271 = tables.Load((((v7.y >> 5u) << 2u) + 4u));
        Texture2D<float4> h275 = ResourceDescriptorHeap[min(v271, 999999u)];
        bool v278 = (v262 == 0.0f);
        bool v279 = (v264 == 0.0f);
        bool v280 = (v219.z == 0.0f);
        bool v281 = (v219.y == 0.0f);
        bool v282 = (v219.w == 0.0f);
        bool v283 = !(0.0f == v242);
        bool v284 = (v258 == 0.0f);
        uint v286;
        precise float v287;
        precise float v288;
        precise float v289;
        precise float v290;
        precise float v291;
        precise float v292;
        precise float v293;
        precise float v294;
        precise float v295;
        precise float v296;
        precise float v297;
        v286 = 0u;
        v287 = 0.0f;
        v288 = 0.0f;
        v289 = 1.0f;
        v290 = 0.0f;
        v291 = 0.0f;
        v292 = 0.0f;
        v293 = 0.0f;
        v294 = 0.0f;
        v295 = 0.0f;
        v296 = 1.0f;
        v297 = 1.0f;
        [loop] for (;;)
        {
            precise float v298 = (0.5f + v294);
            precise float v302 = mul0(v298, v260);
            precise float v303 = (v302 * v214);
            precise float v306 = (v303 * v79);
            precise float v307 = (v303 * v78);
            precise float v308 = mad(v303, v76, v100);
            precise float v309 = mad(v303, v79, v266);
            precise float v310 = (-1.442695f * mad(v302, v214, (-v293)));
            precise float v314 = mad(v308, v308, mad(v307, v307, (v306 * v306)));
            precise float v315 = rsqrt(v314);
            bool v318 = (v315 == 0.0f);
            precise float v325 = (v308 - v33.w);
            precise float v327 = sqrt(v314);
            precise float v329 = mad(v49, mul0(v306, v315), (v41 * mul0(v308, v315)));
            precise float v332 = (mad(v309, v49, (v41 * v325)) * 2.0f);
            precise float v336 = sqrt(max(0.0f, (v314 - v113)));
            precise float v337 = (v39 - v327);
            precise float v343 = (1.0f / ((v248 - v337) + v336));
            precise float v348 = (v327 - v33.x);
            precise float v351 = (max(0.0f, mad((-v329), v327, sqrt(mad(v314, mad(v329, v329, -1.0f), v167)))) - v337);
            float4 v358 = h275.SampleLevel(s0, float2(mul0(v351, v343), mul0(v336, v247)), 0.0f);
            precise float v362 = (1.442695f * v348);
            bool v364 = (v362 == 0.0f);
            precise float v371 = exp2(mul0(v362, v262));
            precise float v372 = exp2(mul0(v362, v264));
            precise float v373 = mad(v303, v78, v108);
            bool v375 = (v371 == 0.0f);
            precise float v377 = mul0(v219.z, v371);
            precise float v381 = mul0(v219.y, v371);
            precise float v384 = mul0(v219.w, v371);
            precise float v386 = saturate(select((v236.x > v348), mad(v236.z, v348, v236.y), mad(v253.x, v348, v236.w)));
            precise float v390 = mad(v225.w, v372, v384);
            precise float v392 = mad(v253.z, v386, mad(v250, v372, v377));
            precise float v394 = mad(v253.y, v386, mad(v249, v372, v381));
            precise float v395 = mad(v253.w, v386, mad(v251, v372, v384));
            precise float v401 = mad(v332, v332, (-(v244 * (mad(v325, v325, mad(v373, v373, (v309 * v309))) - v113))));
            precise float v402 = exp2((v310 * v394));
            precise float v404 = exp2((v310 * v392));
            precise float v405 = mad(v225.y, v372, v381);
            precise float v406 = mad(v225.z, v372, v377);
            precise float v407 = exp2((v310 * v395));
            bool v408 = select((0.0f > v401), false, v283);
            precise float v410 = select(v408, sqrt(v401), -1.0f);
            precise float v412 = ((-v332) - v410);
            precise float v413 = (v410 - v332);
            precise float v418 = select(v408, mul0(v412, v258), -1.0f);
            precise float v423 = select(v408, mul0(v413, v258), -1.0f);
            bool v424 = (0.0f > v418);
            bool v425 = (0.0f > v423);
            precise float v441;
            if (and(v425, v424))
            {
                v441 = -1.0f;
            }
            else
            {
                bool v431 = !v424;
                v441 = select(select(v425, false, v431), max(0.0f, min(v418, v423)), select(and(v425, v431), max(0.0f, v418), select(select(v425, false, v424), max(0.0f, v423), -1.0f)));
            }
            precise float v446 = mad(v405, (-v402), v405);
            precise float v448 = ((0.07957747f * v406) * v358.y);
            precise float v449 = ((0.07957747f * v390) * v358.z);
            precise float v450 = (1.0f / v395);
            precise float v451 = ((0.07957747f * v405) * v358.x);
            precise float v453 = mad((-v407), v390, v390);
            precise float v454 = select((0.0f < v441), 0.0f, 1.0f);
            precise float v455 = (v448 * v454);
            precise float v456 = (v449 * v454);
            precise float v457 = (1.0f / v394);
            precise float v458 = (v451 * v454);
            precise float v460 = mad((-v404), v406, v406);
            bool v463 = (v404 == 0.0f);
            bool v468 = (v407 == 0.0f);
            precise float v471 = (1.0f / v392);
            bool v474 = (v402 == 0.0f);
            precise float v477 = (1.0f + v294);
            precise float v479 = mad(v448, v454, (-mul0(v455, v404)));
            precise float v481 = mad(v449, v454, (-mul0(v456, v407)));
            bool v484 = (v457 == 0.0f);
            precise float v488 = mad(v451, v454, (-mul0(v458, v402)));
            bool v491 = (v450 == 0.0f);
            bool v501 = (v471 == 0.0f);
            v512 = mad(mul0(v446, v457), v297, v290);
            v513 = mad(mul0(v453, v450), v289, v287);
            v514 = mad(mul0(v481, v450), v289, v291);
            v515 = mad(mul0(v488, v457), v297, v295);
            v516 = mad(mul0(v460, v471), v296, v288);
            v517 = mad(mul0(v479, v471), v296, v292);
            uint v530 = (v286 + 1u);
            if (or((v477 >= v259), (v530 >= 4096u)))
            {
                break;
            }
            v286 = v530;
            v287 = v513;
            v288 = v516;
            v289 = mul0(v407, v289);
            v290 = v512;
            v291 = v514;
            v292 = v517;
            v293 = v303;
            v294 = v477;
            v295 = v515;
            v296 = mul0(v404, v296);
            v297 = mul0(v402, v297);
            continue;
        }
        v547 = asuint((0.19634955f * v514));
        v548 = asuint((0.19634955f * v517));
        v549 = asuint((0.19634955f * v515));
        v550 = asuint((0.19634955f * v512));
        v551 = asuint((0.19634955f * v516));
        v552 = asuint((0.19634955f * v513));
    }
    else
    {
        v547 = 0u;
        v548 = 0u;
        v549 = 0u;
        v550 = 0u;
        v551 = 0u;
        v552 = 0u;
    }
    if (works)
    {
        uint v555 = v11 * 12u;
        lds[((v555 + 768u) >> 2u)] = v550;
        lds[((v555 + 772u) >> 2u)] = v551;
        lds[(v555 >> 2u)] = v549;
        lds[((v555 + 4u) >> 2u)] = v548;
        lds[((v555 + 8u) >> 2u)] = v547;
        lds[((v555 + 776u) >> 2u)] = v552;
    }
    if (works && half_sphere)
    {
        uint v555 = mirrored * 12u;
        lds[((v555 + 768u) >> 2u)] = v550;
        lds[((v555 + 772u) >> 2u)] = v551;
        lds[(v555 >> 2u)] = v549;
        lds[((v555 + 4u) >> 2u)] = v548;
        lds[((v555 + 8u) >> 2u)] = v547;
        lds[((v555 + 776u) >> 2u)] = v552;
    }
    const uint v555 = thread * 12u;
    AllMemoryBarrierWithGroupSync();
    if ((32u > thread))
    {
        uint v579 = lds[((v555 + 1152u) >> 2u)];
        uint v583 = lds[((v555 + 1156u) >> 2u)];
        uint v584 = lds[(v555 >> 2u)];
        uint v585 = lds[((v555 + 4u) >> 2u)];
        uint v589 = lds[((v555 + 384u) >> 2u)];
        uint v593 = lds[((v555 + 388u) >> 2u)];
        uint v594 = lds[((v555 + 776u) >> 2u)];
        uint v598 = lds[((v555 + 1160u) >> 2u)];
        uint v599 = lds[((v555 + 768u) >> 2u)];
        uint v600 = lds[((v555 + 772u) >> 2u)];
        uint v601 = lds[((v555 + 8u) >> 2u)];
        uint v605 = lds[((v555 + 392u) >> 2u)];
        lds[((v555 + 768u) >> 2u)] = asuint((asfloat(v599) + asfloat(v579)));
        lds[((v555 + 772u) >> 2u)] = asuint((asfloat(v600) + asfloat(v583)));
        lds[((v555 + 776u) >> 2u)] = asuint((asfloat(v594) + asfloat(v598)));
        lds[(v555 >> 2u)] = asuint((asfloat(v584) + asfloat(v589)));
        lds[((v555 + 4u) >> 2u)] = asuint((asfloat(v585) + asfloat(v593)));
        lds[((v555 + 8u) >> 2u)] = asuint((asfloat(v601) + asfloat(v605)));
    }
    AllMemoryBarrierWithGroupSync();
    if ((16u > thread))
    {
        uint v634 = lds[((v555 + 8u) >> 2u)];
        uint v635 = lds[((v555 + 768u) >> 2u)];
        uint v636 = lds[((v555 + 772u) >> 2u)];
        uint v640 = lds[((v555 + 192u) >> 2u)];
        uint v644 = lds[((v555 + 196u) >> 2u)];
        uint v648 = lds[((v555 + 960u) >> 2u)];
        uint v652 = lds[((v555 + 964u) >> 2u)];
        uint v653 = lds[((v555 + 776u) >> 2u)];
        uint v654 = lds[(v555 >> 2u)];
        uint v655 = lds[((v555 + 4u) >> 2u)];
        lds[((v555 + 768u) >> 2u)] = asuint((asfloat(v635) + asfloat(v648)));
        lds[((v555 + 772u) >> 2u)] = asuint((asfloat(v636) + asfloat(v652)));
        uint v675 = lds[((v555 + 200u) >> 2u)];
        uint v679 = lds[((v555 + 968u) >> 2u)];
        lds[(v555 >> 2u)] = asuint((asfloat(v654) + asfloat(v640)));
        lds[((v555 + 4u) >> 2u)] = asuint((asfloat(v655) + asfloat(v644)));
        lds[((v555 + 8u) >> 2u)] = asuint((asfloat(v634) + asfloat(v675)));
        lds[((v555 + 776u) >> 2u)] = asuint((asfloat(v653) + asfloat(v679)));
    }
    AllMemoryBarrierWithGroupSync();
    if ((8u > thread))
    {
        uint v692 = lds[((v555 + 8u) >> 2u)];
        uint v693 = lds[((v555 + 768u) >> 2u)];
        uint v694 = lds[((v555 + 772u) >> 2u)];
        uint v698 = lds[((v555 + 96u) >> 2u)];
        uint v702 = lds[((v555 + 100u) >> 2u)];
        uint v706 = lds[((v555 + 864u) >> 2u)];
        uint v710 = lds[((v555 + 868u) >> 2u)];
        uint v711 = lds[((v555 + 776u) >> 2u)];
        uint v712 = lds[(v555 >> 2u)];
        uint v713 = lds[((v555 + 4u) >> 2u)];
        lds[((v555 + 768u) >> 2u)] = asuint((asfloat(v693) + asfloat(v706)));
        lds[((v555 + 772u) >> 2u)] = asuint((asfloat(v694) + asfloat(v710)));
        uint v733 = lds[((v555 + 104u) >> 2u)];
        uint v737 = lds[((v555 + 872u) >> 2u)];
        lds[(v555 >> 2u)] = asuint((asfloat(v712) + asfloat(v698)));
        lds[((v555 + 4u) >> 2u)] = asuint((asfloat(v713) + asfloat(v702)));
        lds[((v555 + 8u) >> 2u)] = asuint((asfloat(v692) + asfloat(v733)));
        lds[((v555 + 776u) >> 2u)] = asuint((asfloat(v711) + asfloat(v737)));
    }
    AllMemoryBarrierWithGroupSync();
    if ((4u > thread))
    {
        uint v750 = lds[((v555 + 8u) >> 2u)];
        uint v751 = lds[((v555 + 768u) >> 2u)];
        uint v752 = lds[((v555 + 772u) >> 2u)];
        uint v756 = lds[((v555 + 48u) >> 2u)];
        uint v760 = lds[((v555 + 52u) >> 2u)];
        uint v764 = lds[((v555 + 816u) >> 2u)];
        uint v768 = lds[((v555 + 820u) >> 2u)];
        uint v769 = lds[((v555 + 776u) >> 2u)];
        uint v770 = lds[(v555 >> 2u)];
        uint v771 = lds[((v555 + 4u) >> 2u)];
        lds[((v555 + 768u) >> 2u)] = asuint((asfloat(v751) + asfloat(v764)));
        lds[((v555 + 772u) >> 2u)] = asuint((asfloat(v752) + asfloat(v768)));
        uint v791 = lds[((v555 + 56u) >> 2u)];
        uint v795 = lds[((v555 + 824u) >> 2u)];
        lds[(v555 >> 2u)] = asuint((asfloat(v770) + asfloat(v756)));
        lds[((v555 + 4u) >> 2u)] = asuint((asfloat(v771) + asfloat(v760)));
        lds[((v555 + 8u) >> 2u)] = asuint((asfloat(v750) + asfloat(v791)));
        lds[((v555 + 776u) >> 2u)] = asuint((asfloat(v769) + asfloat(v795)));
    }
    AllMemoryBarrierWithGroupSync();
    if ((2u > thread))
    {
        uint v808 = lds[((v555 + 8u) >> 2u)];
        uint v809 = lds[((v555 + 768u) >> 2u)];
        uint v810 = lds[((v555 + 772u) >> 2u)];
        uint v814 = lds[((v555 + 24u) >> 2u)];
        uint v818 = lds[((v555 + 28u) >> 2u)];
        uint v822 = lds[((v555 + 792u) >> 2u)];
        uint v826 = lds[((v555 + 796u) >> 2u)];
        uint v827 = lds[((v555 + 776u) >> 2u)];
        uint v828 = lds[(v555 >> 2u)];
        uint v829 = lds[((v555 + 4u) >> 2u)];
        lds[((v555 + 768u) >> 2u)] = asuint((asfloat(v809) + asfloat(v822)));
        lds[((v555 + 772u) >> 2u)] = asuint((asfloat(v810) + asfloat(v826)));
        uint v849 = lds[((v555 + 32u) >> 2u)];
        uint v853 = lds[((v555 + 800u) >> 2u)];
        lds[(v555 >> 2u)] = asuint((asfloat(v828) + asfloat(v814)));
        lds[((v555 + 4u) >> 2u)] = asuint((asfloat(v829) + asfloat(v818)));
        lds[((v555 + 8u) >> 2u)] = asuint((asfloat(v808) + asfloat(v849)));
        lds[((v555 + 776u) >> 2u)] = asuint((asfloat(v827) + asfloat(v853)));
    }
    AllMemoryBarrierWithGroupSync();
    uint v915;
    if ((0u == thread))
    {
        uint v867 = lds[192u];
        uint v869 = lds[193u];
        uint v871 = lds[194u];
        uint v873 = lds[195u];
        uint v875 = lds[196u];
        uint v877 = lds[197u];
        uint v879 = lds[0u];
        uint v881 = lds[1u];
        uint v883 = lds[2u];
        uint v885 = lds[3u];
        uint v887 = lds[4u];
        uint v889 = lds[5u];
        lds[192u] = asuint((asfloat(v867) + asfloat(v873)));
        lds[193u] = asuint((asfloat(v869) + asfloat(v875)));
        lds[0u] = asuint((asfloat(v879) + asfloat(v885)));
        lds[1u] = asuint((asfloat(v881) + asfloat(v887)));
        lds[2u] = asuint((asfloat(v883) + asfloat(v889)));
        lds[194u] = asuint((asfloat(v871) + asfloat(v877)));
        v915 = 0xffffffffu;
    }
    else
    {
        v915 = 0u;
    }
    AllMemoryBarrierWithGroupSync();
    if ((0xffffffffu == v915))
    {
        float v920 = asfloat(h31.Load((v28 + 208u)));
        uint v923 = lds[0u];
        uint v925 = lds[1u];
        uint v927 = lds[192u];
        uint v929 = lds[193u];
        uint v931 = lds[2u];
        uint v933 = lds[194u];
        precise float v936 = (0.07957747f * asfloat(v923));
        precise float v944 = (0.07957747f * asfloat(v925));
        precise float v946 = (0.07957747f * asfloat(v931));
        precise float v947 = (1.0f / mad(-0.07957747f, asfloat(v929), 1.0f));
        uint v948 = uint(v15);
        precise float v949 = (1.0f / mad(-0.07957747f, asfloat(v927), 1.0f));
        uint v950 = uint(v13);
        precise float v951 = (1.0f / mad(-0.07957747f, asfloat(v933), 1.0f));
        precise float v956 = mul0(v944, v947);
        uint v957 = asuint(v956);
        precise float v962 = mul0(v936, v949);
        uint v963 = asuint(v962);
        precise float v968 = mul0(v946, v951);
        uint v969 = asuint(v968);
        uint v1014;
        uint v1015;
        uint v1016;
        uint v1017;
        uint v1018;
        if ((v920 == 0.0f))
        {
            uint v1011 = tables.Load((((v7.y >> 5u) << 2u) + 12u));
            v1014 = v963;
            v1015 = v957;
            v1016 = v969;
            v1017 = 0x3f800000u;
            v1018 = v1011;
        }
        else
        {
            precise float v972 = min(max(v962, 0.0f), 65408.0f);
            precise float v974 = min(max(v956, 0.0f), 65408.0f);
            precise float v976 = min(max(v968, 0.0f), 65408.0f);
            uint v981 = WaveReadLaneFirst(asuint(max(max(max(0.000015258789f, v972), v974), v976)));
            uint v983 = ((v981 + 0x7804000u) & 0x7f800000u);
            precise float v984 = asfloat(v983);
            uint v992 = WaveReadLaneFirst(asuint((v984 + v976)));
            uint v993 = WaveReadLaneFirst(asuint((v984 + v974)));
            uint v994 = WaveReadLaneFirst(asuint((v984 + v972)));
            uint v1001 = ((((v992 << 18u) | ((v983 << 4u) + 0x10000000u)) | (v993 << 9u)) | (v994 & 511u));
            uint v1005 = tables.Load((((v7.y >> 5u) << 2u) + 8u));
            v1014 = v1001;
            v1015 = v1001;
            v1016 = v1001;
            v1017 = v1001;
            v1018 = v1005;
        }
        RWTexture2D<float4> h1025 = ResourceDescriptorHeap[min(v1018, 999999u)];
        h1025[uint2(v950, v948)] = float4(asfloat(v1014), asfloat(v1015), asfloat(v1016), asfloat(v1017));
    }
}
