// 627936a28dc0045d, compute: CS_AdvectStep_54e861d9, the wind field's step. For each cell of the field (groups of 4 x 4 x 4
// cells) the wind that blows there undisturbed is made (its speed grows with the height, the slope of the ground turns it, and
// a list of winds of the place adds to it: records of 144 bytes with a texture each), then the field of the step before is
// taken along with itself, stirred where it turns, and led back to the undisturbed wind at the rim and with time.
//
// Where the time goes: on a GTX 1650 four fifths of a record's 36 us (in a field of 64 x 64 x 32 cells) are the loads of its
// 28 words. The console loads them once a wave; the host loads them in every lane, and does not see in a loop that all lanes
// ask for the same. Here nine lanes load a row each and hand it round: a record then takes 7 us.
//
// The rest is the translation, statement by statement: a script turned its branches into nested ones and put a value that is
// used once into its use. A name v123 is the value %123 of the translation's text; it says nothing more, but the two can be
// laid side by side. The results are the translation's but for last bits, and these come from compiling the text anew: the plain
// conversion of the translation differs in the same values. Written as half floats the field was the same after 200 steps.
//
// Interface: the translation's (a part of it). User data b0 space0, 8 dwords (4: table 0, 5: table 1).

#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);

uint ubfe(uint width, uint from, uint v) { return (v >> from) & ((1u << width) - 1u); }
uint4 sizes_of(Texture2D<float4> t) { uint w, h, levels; t.GetDimensions(0u, w, h, levels); return uint4(w, h, 0u, levels); }

[WaveSize(32)]
[numthreads(4, 4, 4)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID)
{
    float v569;
    float v571;
    float v570;
    uint4 v3 = ud[1u];
    uint v6 = (v3.y >> 5u) << 2u;
    uint v13 = (v3.x >> 5u) << 2u;
    uint v14 = table_lists.Load(v13);
    uint v15 = v14;
    bool v16 = int(v15) < int(0u);
    ByteAddressBuffer h20 = ResourceDescriptorHeap[min(select(v16, HEAP_VIEW_SLOT, v15), NULL_SLOT)];
    uint v23 = view_shifts.Load((min(v15, 2097151u) << 2u));
    uint v31 = (group.x << 2u) + thread.x;
    uint v33 = (group.z << 2u) + thread.z;
    uint v35 = (group.y << 2u) + thread.y;
    float v39 = 0.5 + float(int(v31));
    float v40 = 0.5 + float(int(v33));
    float v41 = 0.5 + float(int(v35));
    uint v42 = table_lists.Load(v6);
    uint v43 = v42;
    bool v44 = int(v43) < int(0u);
    ByteAddressBuffer h49 = ResourceDescriptorHeap[min(select(v44, HEAP_VIEW_SLOT, v43), NULL_SLOT)];
    uint v52 = view_shifts.Load((min(v43, 2097151u) << 2u));
    uint v54 = select(v44, (v43 << 4u), v52);
    float4 v56 = float4(asfloat(h49.Load3((120u + v54))), 0);
    float4 v61 = float4(asfloat(h49.Load4((144u + v54))));
    float v68 = v61.w;
    float4 v70 = float4(asfloat(h49.Load4((160u + v54))));
    float v71 = v70.x;
    float v72 = v70.y;
    float v73 = v70.z;
    float v74 = v70.w;
    float4 v75 = float4(asfloat(h49.Load4(v54)));
    float v76 = v75.x;
    float v79 = v75.w;
    float4 v81 = float4(asfloat(h49.Load2((16u + v54))), 0, 0);
    float v82 = v81.x;
    float v83 = v81.y;
    float v85 = asfloat(h49.Load((184u + v54)));
    float v86 = v85;
    float4 v94 = float4(asfloat(h49.Load3((216u + v54))), 0);
    float v98 = mad(v73, v39, v56.x);
    float v107 = mad(v73, v41, v56.y);
    float v109 = v86 * (mad(v41, (1.0 / float((asuint(v61.y) + 4294967295u))), v82));
    float v110 = v86 * (mad(v39, (1.0 / float((asuint(v61.x) + 4294967295u))), v79));
    float v111 = mad(v73, v40, v56.z);
    uint v113 = table_lists.Load((v6 + 20u));
    Texture3D<float4> h117 = ResourceDescriptorHeap[min(v113, NULL_SLOT)];
    float4 v120 = h117.SampleLevel(s0, float3(v110,v109,(v86 * (mad(v40, (1.0 / float((asuint(v61.z) + 4294967295u))), v83)))), 0.0);
    float v121 = v120.x;
    float4 v123 = float4(asfloat(h49.Load4((240u + v54))));
    uint v125 = asuint(v123.x);
    uint v127 = asuint(v123.y);
    uint v129 = asuint(v123.z);
    float v130 = v123.w;
    float4 v132 = float4(asfloat(h49.Load4((256u + v54))));
    float v133 = v132.x;
    float v134 = v132.y;
    float v135 = v132.z;
    float v136 = v132.w;
    uint v146 = uint(int(floor((v136 * (v107 - v94.y)))));
    uint v147 = uint(int(floor((v136 * (v98 - v94.x)))));
    uint v148 = uint(int(floor((v136 * (v111 - v94.z)))));
    float v638;
    float v639;
    float v640;
    if (((1u & asuint(v75.y)) == 1u)) {
        v638 = 0.0;
        v639 = 0.0;
        v640 = 0.0;
    } else {
        uint v151 = table_lists.Load((v13 + 60u));
        Texture2D<float4> h155 = ResourceDescriptorHeap[min(v151, NULL_SLOT)];
        uint4 v156 = sizes_of(h155);
        uint v160 = v156.x - 1u;
        uint v165 = ubfe(14u, 2u, v160) | ((v156.y - 1u) << 14u);
        uint v170 = select(v16, (v15 << 4u), v23);
        float4 v172 = float4(asfloat(h20.Load2((176u + v170))), 0, 0);
        float v173 = v172.x;
        float4 v176 = float4(asfloat(h20.Load3((236u + v170))), 0);
        float4 v181 = float4(asfloat(h20.Load4((256u + v170))));
        float v185 = v181.w;
        float4 v187 = float4(asfloat(h20.Load2((272u + v170))), 0, 0);
        float v188 = v187.x;
        float v189 = v187.y;
        float v190 = asfloat(h20.Load(v170));
        uint v192 = asuint(v190);
        float4 v194 = float4(asfloat(h20.Load4((160u + v170))));
        uint v204 = ubfe(4u, 12u, (2415923116u | ((v156.w - 1u) << 16u)));
        float v206 = v181.y * (v98 - v176.x);
        float v208 = mad((-(v107 - v176.y)), v181.z, 1.0);
        float4 v215 = h155.GatherRed(s1, float2(v206,v208));
        float v216 = v215.x;
        float v217 = v215.y;
        float v218 = v215.z;
        float v219 = v215.w;
        float v223 = v188 + v188;
        float v232 = frac((mad((float(int((((((v160 & 3u) | (v165 << 2u)) & 65535u) + 1u) >> v204)))), v206, -0.5)));
        float v234 = select((v232 >= 1.0), asfloat(0x3f7fffffu), v232);
        float v235 = frac((mad((float(int(((ubfe(16u, 14u, v165) + 1u) >> v204)))), v208, -0.5)));
        float v237 = select((v235 >= 1.0), asfloat(0x3f7fffffu), v235);
        float v238 = mad((v172.y - v173), saturate((v194.w * v111)), v173);
        float v239 = v223 * (v185 + v185);
        float v241 = v216 - v219;
        float v242 = v218 - v219;
        float v250 = mad(v242, v234, v219);
        float v252 = v194.x * v238;
        float v258 = v194.z * v238;
        float v259 = (v185 * -2.0) * (mad((v189 * ((v217 - v218) - v241)), v234, (v189 * v241)));
        float v260 = v223 * (mad((mad(v189, v217, mad((-v189), v242, (-(v189 * v216))))), v237, (v189 * v242)));
        float v265 = mad(v181.x, (mad((mad((v217 - v216), v234, v216) - v250), v237, v250)), v176.z);
        float v267 = rsqrt(mad(v239, v239, mad(v260, v260, (v259 * v259))));
        float v268 = v194.y * v238;
        bool v271 = v267 == 0.0;
        float v273 = select(((v259 == 0.0) | v271), 0.0, (v259 * v267));
        float v277 = select(((v260 == 0.0) | v271), 0.0, (v260 * v267));
        float v278 = -v239;
        float v282 = select((v271 | (v278 == 0.0)), 0.0, (v267 * v278));
        float v578;
        float v579;
        float v580;
        if (v192 == 0u) {
            v578 = 0.0;
            v579 = 0.0;
            v580 = 0.0;
        } else {
            float v284 = v111 - v265;
            float v285 = v265 - v111;
            uint v287 = table_lists.Load((v13 + 24u));
            uint v288 = v287;
            bool v289 = int(v288) < int(0u);
            ByteAddressBuffer h294 = ResourceDescriptorHeap[min(select(v289, HEAP_VIEW_SLOT, v288), NULL_SLOT)];
            uint v297 = view_shifts.Load((min(v288, 2097151u) << 2u));
            uint v299 = select(v289, (v288 << 4u), v297);
            uint v303;
            uint v304;
            float v305;
            float v306;
            float v307;
            v303 = 0u;
            v304 = 0u;
            v305 = 0.0;
            v306 = 0.0;
            v307 = 0.0;
            for (;;) {
                // the record's nine rows: one a lane, then handed round
                uint4 row = 0u;
                if (WaveGetLaneIndex() < 9u) row = h294.Load4(v304 * 144u + v299 + WaveGetLaneIndex() * 16u);
                uint4 r0 = WaveReadLaneAt(row, 0u);
                uint4 r1 = WaveReadLaneAt(row, 1u);
                uint4 r2 = WaveReadLaneAt(row, 2u);
                uint4 r3 = WaveReadLaneAt(row, 3u);
                uint4 r4 = WaveReadLaneAt(row, 4u);
                uint4 r5 = WaveReadLaneAt(row, 5u);
                uint4 r6 = WaveReadLaneAt(row, 6u);
                uint4 r7 = WaveReadLaneAt(row, 7u);
                uint4 r8 = WaveReadLaneAt(row, 8u);
                float v314 = asfloat(r8.x);
                float v315 = v314;
                float v320 = asfloat(r8.y);
                float v326 = asfloat(r8.z);
                uint v328 = asuint(v326);
                float v333 = asfloat(r8.w);
                float v339 = asfloat(r0.x);
                float v345 = asfloat(r0.y);
                float v351 = asfloat(r0.z);
                float v357 = asfloat(r1.z);
                float v363 = asfloat(r1.w);
                Texture2D<float4> h375 = ResourceDescriptorHeap[min((asuint(v333) & 134217727u), 606782u)];
                float4 v376 = h375.SampleLevel(s2, float2((v357 * (v98 - v339)),mad((-(v107 - v345)), v363, 1.0)), (v320 * (v111 - v351)));
                float v384 = asfloat(r4.x);
                float v390 = asfloat(r4.y);
                float v396 = asfloat(r4.z);
                float v402 = asfloat(r5.x);
                float v408 = asfloat(r5.y);
                float v414 = asfloat(r5.z);
                float v420 = asfloat(r6.x);
                float v426 = asfloat(r6.y);
                float v432 = asfloat(r6.z);
                float v437 = asfloat(r7.x);
                float v443 = asfloat(r7.y);
                float v449 = asfloat(r7.z);
                float v456 = asfloat(r2.y);
                float v457 = v456;
                float v462 = asfloat(r2.z);
                float v463 = v462;
                float v468 = asfloat(r2.w);
                float v469 = v468;
                float v474 = asfloat(r3.x);
                float v475 = v474;
                float v479 = asfloat(r3.y);
                float v480 = v479;
                float v485 = asfloat(r3.z);
                float v486 = v485;
                float v491 = asfloat(r3.w);
                float v492 = v491;
                float v503 = mad(saturate(((v376.x - v384) * v402)), v437, v420);
                float v504 = mad(saturate(((v376.z - v396) * v414)), v449, v432);
                float v505 = mad(saturate(((v376.y - v390) * v408)), v443, v426);
                float v545;
                float v546;
                float v547;
                if (v328 != 1u) {
                    if (v328 != 2u) {
                        v545 = v505;
                        v546 = v503;
                        v547 = v504;
                    } else {
                        float v526 = mad(v504, v504, mad(v503, v503, (v505 * v505)));
                        float v529 = select((asfloat(0x38d1b717u) < v526), rsqrt(v526), 0.0);
                        bool v531 = v529 == 0.0;
                        v545 = select((v531 | (v505 == 0.0)), 0.0, (v529 * v505));
                        v546 = select((v531 | (v503 == 0.0)), 0.0, (v529 * v503));
                        v547 = select((v531 | (v504 == 0.0)), 0.0, (v529 * v504));
                    }
                } else {
                    float v508 = mad(v503, v503, (v505 * v505));
                    float v511 = select((asfloat(0x38d1b717u) < v508), rsqrt(v508), 0.0);
                    bool v513 = v511 == 0.0;
                    v545 = select((v513 | (v505 == 0.0)), 0.0, (v511 * v505));
                    v546 = select((v513 | (v503 == 0.0)), 0.0, (v511 * v503));
                    v547 = v504;
                }
                uint v551 = v304 + 1u;
                float v553 = saturate(((v284 - v486) * v492));
                float v555 = saturate(((v475 + v285) * v480));
                float v564 = v315 * select((1.0 > v553), 1.0, 0.0);
                float v566 = select((0.0 < v553), (v463 * v553), (v457 * v555));
                v569 = mad(((v469 * v547) * (1.0 - max(v553, v555))), v564, v305);
                v570 = mad((v566 * v546), v564, v307);
                v571 = mad((v566 * v545), v564, v306);
                uint v572 = v303 + 1u;
                if ((v551 == v192) | (v572 >= 4096u)) {
                    break;
                } else {
                    v303 = v572;
                    v304 = v551;
                    v305 = v569;
                    v306 = v571;
                    v307 = v570;
                    continue;
                }
            }
            v578 = v569;
            v579 = v571;
            v580 = v570;
        }
        float v581 = v579 + v268;
        float v582 = v580 + v252;
        float v583 = v578 + v258;
        float v587 = -mad(v282, v583, mad(v277, v582, (v273 * v581)));
        float v588 = mad(v273, v587, v581);
        float v589 = mad(v277, v587, v582);
        float v590 = mad(v282, v587, v583);
        float v593 = mad(v590, v590, mad(v589, v589, (v588 * v588)));
        bool v594 = asfloat(0x3a83126fu) < v593;
        float v596 = rsqrt(v593);
        bool v601 = select(v594, v596, 0.0) == 0.0;
        float v613 = sqrt(mad(v583, v583, mad(v581, v581, (v582 * v582))));
        float4 v621 = float4(asfloat(h20.Load3((224u + v170))), 0);
        float v632 = v621.z * (saturate(((v621.x + (v265 - v111)) * v621.y)));
        v638 = (mad(v632, ((select(v594, (select((v601 | (v589 == 0.0)), 0.0, (v596 * v589)) * v613), 0.0)) - v582), v582));
        v639 = (mad(v632, ((select(v594, (select((v601 | (v588 == 0.0)), 0.0, (v596 * v588)) * v613), 0.0)) - v581), v581));
        v640 = (mad(v632, ((select(v594, (select((v601 | (v590 == 0.0)), 0.0, (v596 * v590)) * v613), 0.0)) - v583), v583));
    }
    uint v641 = v6 + 12u;
    uint4 v642 = uint4(table_lists.Load2(v641), 0, 0);
    Texture3D<float4> h646 = ResourceDescriptorHeap[min(v642.x, NULL_SLOT)];
    Texture3D<float4> h650 = ResourceDescriptorHeap[min(v642.y, NULL_SLOT)];
    uint v660 = v146 | v147;
    float v662 = mad(v41, (1.0 / float((v127 + 4294967295u))), v82);
    float v663 = mad(v40, (1.0 / float((v129 + 4294967295u))), v83);
    float4 v664 = h117.SampleLevel(s0, float3((mad(v39, (1.0 / float((v125 + 4294967295u))), v79)),v662,v663), 0.0);
    float v665 = v664.x;
    uint v668 = select(v16, (v15 << 4u), v23);
    float v670 = asfloat(h20.Load((280u + v668)));
    float v671 = v670;
    float v673 = v671 * v640;
    float v674 = v671 * v639;
    float v675 = v665 * v665;
    float v676 = v675 * v675;
    float v677 = v671 * v638;
    float v678 = v676 * v676;
    uint v713;
    float v714;
    float v715;
    float v716;
    float v717;
    if ((int(4294967295u) < int((v660 | v148)))) {
        if (((v129 <= v148) | ((v125 <= v147) | (v127 <= v146)))) {
            v713 = 0u;
            v714 = v677;
            v715 = v674;
            v716 = v673;
            v717 = 0.0;
        } else {
            float4 v688 = h646.Load(int4(v147,v146,v148, 0u));
            float v689 = v688.x;
            float v690 = v688.y;
            float v691 = v688.z;
            float4 v692 = h650.Load(int4(v147,v146,v148, 0u));
            float v693 = v692.x;
            float v695 = asfloat(h49.Load((308u + v54)));
            if (((asuint(v695) & 1073741824u) == 0u)) {
                v713 = 0u;
                v714 = v689;
                v715 = v690;
                v716 = v691;
                v717 = v693;
            } else {
                uint v702 = table_lists.Load((v6 + 8u));
                Texture3D<float4> h706 = ResourceDescriptorHeap[min(v702, NULL_SLOT)];
                float4 v707 = h706.Load(int4(v147,v146,v148, 0u));
                v713 = asuint(v707.x);
                v714 = v689;
                v715 = v690;
                v716 = v691;
                v717 = v693;
            }
        }
    } else {
        v713 = 0u;
        v714 = v677;
        v715 = v674;
        v716 = v673;
        v717 = 0.0;
    }
    uint v718 = 4294967295u + v147;
    float v737;
    float v738;
    float v739;
    if ((int(4294967295u) < int(((v718 | v146) | v148)))) {
        if (((v129 <= v148) | ((v125 <= v718) | (v127 <= v146)))) {
            v737 = v674;
            v738 = v673;
            v739 = v717;
        } else {
            float4 v730 = h646.Load(int4(v718,v146,v148, 0u));
            float4 v733 = h650.Load(int4(v718,v146,v148, 0u));
            v737 = v730.y;
            v738 = v730.z;
            v739 = v733.x;
        }
    } else {
        v737 = v674;
        v738 = v673;
        v739 = v717;
    }
    uint v740 = 1u + v147;
    float v759;
    float v760;
    float v761;
    if ((int(4294967295u) < int(((v740 | v146) | v148)))) {
        if (((v129 <= v148) | ((v125 <= v740) | (v127 <= v146)))) {
            v759 = v674;
            v760 = v673;
            v761 = v717;
        } else {
            float4 v752 = h646.Load(int4(v740,v146,v148, 0u));
            float4 v755 = h650.Load(int4(v740,v146,v148, 0u));
            v759 = v752.y;
            v760 = v752.z;
            v761 = v755.x;
        }
    } else {
        v759 = v674;
        v760 = v673;
        v761 = v717;
    }
    uint v762 = 1u + v148;
    float v780;
    float v781;
    float v782;
    if ((int(4294967295u) < int((v660 | v762)))) {
        if (((v129 <= v762) | ((v125 <= v147) | (v127 <= v146)))) {
            v780 = v677;
            v781 = v674;
            v782 = v717;
        } else {
            float4 v773 = h646.Load(int4(v147,v146,v762, 0u));
            float4 v776 = h650.Load(int4(v147,v146,v762, 0u));
            v780 = v773.x;
            v781 = v773.y;
            v782 = v776.x;
        }
    } else {
        v780 = v677;
        v781 = v674;
        v782 = v717;
    }
    uint v783 = 4294967295u + v148;
    float v801;
    float v802;
    float v803;
    if ((int(4294967295u) < int((v660 | v783)))) {
        if (((v129 <= v783) | ((v125 <= v147) | (v127 <= v146)))) {
            v801 = v677;
            v802 = v674;
            v803 = v717;
        } else {
            float4 v794 = h646.Load(int4(v147,v146,v783, 0u));
            float4 v797 = h650.Load(int4(v147,v146,v783, 0u));
            v801 = v794.x;
            v802 = v794.y;
            v803 = v797.x;
        }
    } else {
        v801 = v677;
        v802 = v674;
        v803 = v717;
    }
    uint v804 = 1u + v146;
    float v823;
    float v824;
    float v825;
    if ((int(4294967295u) < int(((v804 | v147) | v148)))) {
        if (((v129 <= v148) | ((v125 <= v147) | (v127 <= v804)))) {
            v823 = v677;
            v824 = v673;
            v825 = v717;
        } else {
            float4 v816 = h646.Load(int4(v147,v804,v148, 0u));
            float4 v819 = h650.Load(int4(v147,v804,v148, 0u));
            v823 = v816.x;
            v824 = v816.z;
            v825 = v819.x;
        }
    } else {
        v823 = v677;
        v824 = v673;
        v825 = v717;
    }
    uint v826 = 4294967295u + v146;
    float v845;
    float v846;
    float v847;
    if ((int(4294967295u) < int(((v826 | v147) | v148)))) {
        if (((v129 <= v148) | ((v125 <= v147) | (v127 <= v826)))) {
            v845 = v717;
            v846 = v677;
            v847 = v673;
        } else {
            float4 v838 = h646.Load(int4(v147,v826,v148, 0u));
            float4 v841 = h650.Load(int4(v147,v826,v148, 0u));
            v845 = v841.x;
            v846 = v838.x;
            v847 = v838.z;
        }
    } else {
        v845 = v717;
        v846 = v677;
        v847 = v673;
    }
    float v848 = v74 * 0.5;
    float v851 = v848 * (v825 - v845);
    float v853 = v848 * (v761 - v739);
    float v855 = v848 * (v782 - v803);
    float v857 = mad(v855, v855, mad(v853, v853, (v851 * v851)));
    bool v858 = asfloat(0x3a83126fu) < v857;
    float v859 = rsqrt(v857);
    bool v862 = select(v858, v859, 0.0) == 0.0;
    float v866 = select(v858, select((v862 | (v853 == 0.0)), 0.0, (v859 * v853)), 0.0);
    float v871 = select(v858, select((v862 | (v851 == 0.0)), 0.0, (v859 * v851)), 0.0);
    float v876 = select(v858, select((v862 | (v855 == 0.0)), 0.0, (v859 * v855)), 0.0);
    float4 v878 = float4(asfloat(h49.Load4((200u + v54))));
    float4 v885 = float4(asfloat(h20.Load4((8u + v668))));
    float v889 = v885.w;
    float v898 = mad((0.5 + float(int(v147))), v135, (-(v76 * v714)));
    float4 v900 = float4(asfloat(h20.Load3((24u + v668))), 0);
    float v901 = v900.x;
    float v903 = v900.z;
    float v906 = v111 - v889;
    float v910 = mad((0.5 + float(int(v146))), v135, (-(v76 * v715)));
    float v913 = mad((0.5 + float(int(v148))), v135, (-(v76 * v716)));
    float v916 = v136 * v134;
    float v918 = v136 * v130;
    float v919 = v136 * v133;
    uint v929 = table_lists.Load(v641);
    Texture3D<float4> h933 = ResourceDescriptorHeap[min(v929, NULL_SLOT)];
    float4 v936 = h933.SampleLevel(s2, float3((v918 * v898),(v919 * v910),(v916 * v913)), 0.0);
    float v937 = v936.x;
    float v938 = v936.y;
    float v939 = v936.z;
    float v940 = v936.w;
    float v942 = 1.0 / (v72 * 0.5);
    float v945 = mad(v72, 0.5, -0.5) + abs(mad(v916, v913, -0.5));
    float v951 = 1.0 / (v68 * 0.5);
    float v954 = mad(v68, 0.5, (abs(mad(v918, v898, -0.5)) + -0.5));
    float v961 = 1.0 / (v71 * 0.5);
    float v964 = mad(v71, 0.5, (abs(mad(v919, v910, -0.5)) + -0.5));
    float v985 = (1.0 / v73) * 0.5;
    float v987 = asfloat(0x3e124925u) * float(ubfe(3u, 12u, v713));
    float v989 = (v848 * (((v738 - v760) + v780) - v801)) * v985;
    float v990 = (v848 * (((v802 - v781) + v824) - v847)) * v985;
    float v991 = max(select(((v954 == 0.0) | (v951 == 0.0)), 0.0, (v954 * v951)), select(((v964 == 0.0) | (v961 == 0.0)), 0.0, (v964 * v961)));
    float v993 = saturate((max(v991, select(((v945 == 0.0) | (v942 == 0.0)), 0.0, (v945 * v942)))));
    float v1001 = (v848 * (((v759 - v737) - v823) + v846)) * v985;
    float v1017 = 1.0 / v885.y;
    float v1024 = v885.x + (-f16tof32((v713 >> 16u)));
    float v1026 = 1.0 / (v885.z - v889);
    float v1036 = saturate(select(((v1024 == 0.0) | (v1017 == 0.0)), 0.0, (v1024 * v1017)));
    float v1051 = mad((v900.y - v901), (saturate(select(((v906 == 0.0) | (v1026 == 0.0)), 0.0, (v906 * v1026)))), v901);
    float v1052 = sqrt(mad(v1001, v1001, mad(v990, v990, (v989 * v989))));
    float v1053 = v73 * (v878.x * v76);
    float v1057 = exp2((v76 * (asfloat(0xbfb8aa3bu) * v878.y)));
    float v1061 = exp2((v76 * (asfloat(0xbfb8aa3bu) * (saturate((1.0 - (-0.5 + (sqrt(mad(v673, v673, mad(v677, v677, (v674 * v674))))))))))));
    float v1062 = saturate(v1061);
    float v1072 = mad(v993, (v677 - v937), (mad(v1053, (mad(v1001, v871, (-select(((v989 == 0.0) | (v876 == 0.0)), 0.0, (v989 * v876))))), v937)));
    float v1073 = mad(v993, (v674 - v938), (mad(v1053, mad(v990, v876, (-(v1001 * v866))), v938)));
    float v1074 = mad(v993, (v673 - v939), (mad(v1053, mad(v989, v866, (-(v990 * v871))), v939)));
    float v1077 = mad((mad((-(((v987 * select((1u == ubfe(1u, 4u, v713)), 1.0, 0.0)) * v1036) * v1051)), v903, 1.0)), v1072, (-v677));
    float v1079 = mad((mad((-(((v987 * select((1u == ubfe(1u, 5u, v713)), 1.0, 0.0)) * v1036) * v1051)), v903, 1.0)), v1073, (-v674));
    float v1082 = mad(v76, (v878.z * v121), mad(v993, (v678 - v940), v940));
    float v1085 = mad(v1062, (mad((mad((-((v987 * select((1u == ubfe(1u, 6u, v713)), 1.0, 0.0)) * v1036)), v903, 1.0)), v1074, (-v673))), v673);
    float v1090 = select(((v1057 == 0.0) | (v1082 == 0.0)), 0.0, (v1057 * v1082));
    uint v1092 = table_lists.Load((v6 + 28u));
    RWTexture3D<float4> h1096 = ResourceDescriptorHeap[min(v1092, NULL_SLOT)];
    h1096[uint3(v31,v35,v33)] = float4(v1052,v1052,v1052,v1052);
    uint v1098 = table_lists.Load((v6 + 24u));
    RWTexture3D<float4> h1102 = ResourceDescriptorHeap[min(v1098, NULL_SLOT)];
    h1102[uint3(v31,v35,v33)] = float4(mad(v1062, v1077, v677),mad(v1062, v1079, v674),v1085,v1090);
    if (!((asuint(v878.w) & 1073741824u) == 0u)) {
        float v1104 = asfloat(v713);
        uint v1106 = table_lists.Load((v6 + 32u));
        RWTexture3D<float4> h1110 = ResourceDescriptorHeap[min(v1106, NULL_SLOT)];
        h1110[uint3(v31,v35,v33)] = float4(v1104,v1104,v1104,v1104);
    }
}
