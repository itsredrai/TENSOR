// 00167d58cc5a78d7, compute: CS_CopyLatestWindFieldForRenderingWithSmooth_c7e8e0cb, every other frame. For each cell of the wind
// field (groups of 4 x 4 x 4 cells) it writes how sheltered the cell is (the highest level, bits 8 to 11 of the field's flags,
// among the 27 cells around it), makes the wind that blows there (volumes, gusts from a list of 60-byte records, the ground,
// winds of the place from a list of 144-byte records) and leads the field shown before towards it, no faster than allowed.
//
// What this does otherwise than the translation:
//   - A record's words are loaded once a wave, a row a lane, and handed round. The translation asks for them in every lane, and in
//     a loop the driver does not see that all lanes ask for the same. Therefore all lanes of a wave go through the lists together:
//     what a lane has no use for is dropped at the end (`inside`, `open`).
//   - The 27 cells around each of a wave's 32 are 144 cells: they are loaded once and their maximum is made in steps from lane to
//     lane (highest_around). The console does that twice, the second time around the cell of the flags' own field where this one
//     lies: those are the wave's cells moved by the same whole steps, often by none, and then it is the same maximum.
//   - Where the field shown before has nothing, the console makes the wind a second time, step for step as before. Here it is
//     the first one. (Were that wind infinite or no number in one direction, the console would write no number in all three;
//     here it is written as it is. Finite fields never gave one.)
//
// The rest is the translation, statement by statement: a script turned its branches into nested ones and put a value that is
// used once into its use. A name v123 is the value %123 of the translation's text; it says nothing more, but the two can be laid
// side by side. The results are the translation's but for last bits (the compilers may join and order sums as they like in both).
//
// Interface: the translation's (a part of it). User data b0 space0, 8 dwords (4: table 0, 5: table 1).

#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);

uint ubfe(uint width, uint from, uint v) { return (v >> from) & ((1u << width) - 1u); }
uint4 sizes_of(Texture2D<float4> t) { uint w, h, levels; t.GetDimensions(0u, w, h, levels); return uint4(w, h, 0u, levels); }
uint4 sizes_of(Texture3D<float4> t) { uint w, h, d, levels; t.GetDimensions(0u, w, h, d, levels); return uint4(w, h, d, levels); }

// a cell's level: bits 8 to 11, 0 outside the field
uint level_of(Texture3D<uint4> cells, uint3 dims, int3 at) { return all(uint3(at) < dims) ? cells.Load(int4(at, 0)).x >> 8u & 15u : 0u; }

// the highest level among the 27 cells around one, each lane on its own
uint highest_around_cell(Texture3D<uint4> cells, uint3 dims, int3 at)
{
    uint level = 0u;
    for (int k = 0; k < 27; k++) level = max(level, level_of(cells, dims, at + int3(k % 3, k / 3 % 3, k / 9) - 1));
    return level;
}

// the same for the 4 x 4 x 2 cells of a wave from `first` on, all lanes together; `mine` is the lane's own among them. The cells
// around them are 24 rows of 6: a lane loads a row and leaves the maximum of three neighbours for each of the wave's four
// columns; then the maxima of three rows along y and of three along z are taken from lane to lane. Level v is written as v bits,
// so that a maximum is an `or` and two of them fit a word.
uint highest_around(Texture3D<uint4> cells, uint3 dims, int3 first, uint3 mine)
{
    const uint lane = WaveGetLaneIndex();
    uint2 rows = 0u;
    if (lane < 24u)
    {
        const int3 at = first + int3(-1, int(lane % 6u) - 1, int(lane / 6u) - 1);
        uint bits[6];
        [unroll] for (int k = 0; k < 6; k++) bits[k] = (1u << level_of(cells, dims, at + int3(k, 0, 0))) - 1u;
        const uint b12 = bits[1] | bits[2], b34 = bits[3] | bits[4];
        rows = uint2(bits[0] | b12 | (b12 | bits[3]) << 16u, bits[2] | b34 | (b34 | bits[5]) << 16u);
    }
    const uint row = (lane >> 2u & 3u) * 6u + (lane & 3u); // of the first 16 lanes: four layers of four
    rows = WaveReadLaneAt(rows, min(row, 21u)) | WaveReadLaneAt(rows, min(row + 1u, 22u)) | WaveReadLaneAt(rows, min(row + 2u, 23u));
    const uint of_mine = mine.z * 4u + mine.y;
    rows = WaveReadLaneAt(rows, of_mine) | WaveReadLaneAt(rows, of_mine + 4u) | WaveReadLaneAt(rows, of_mine + 8u);
    const uint two = (mine.x & 2u) != 0u ? rows.y : rows.x, bits_here = (mine.x & 1u) != 0u ? two >> 16u : two & 0xffffu;
    return bits_here == 0u ? 0u : firstbithigh(bits_here) + 1u;
}

[WaveSize(32)]
[numthreads(4, 4, 4)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID, uint index : SV_GroupIndex)
{
    float v904;
    float v884;
    float v905;
    float v898;
    float v902;
    float v903;
    float v1417;
    float v1418;
    float v1419;
    uint4 v3 = ud[1u];
    uint v6 = (v3.y >> 5u) << 2u;
    uint v13 = (v3.x >> 5u) << 2u;
    uint v15 = table_lists.Load(v13);
    uint v16 = v15;
    bool v17 = int(v16) < int(0u);
    ByteAddressBuffer h21 = ResourceDescriptorHeap[min(select(v17, HEAP_VIEW_SLOT, v16), NULL_SLOT)];
    uint v24 = view_shifts.Load((min(v16, 2097151u) << 2u));
    uint4 v25 = uint4(table_lists.Load2((v6 + 4u)), 0, 0);
    Texture3D<uint4> h29 = ResourceDescriptorHeap[min(v25.x, NULL_SLOT)];
    uint v37 = (group.y << 2u) + thread.y;
    Texture3D<float4> h41 = ResourceDescriptorHeap[min(v25.y, NULL_SLOT)];
    uint4 v42 = sizes_of(h41);
    uint v47 = v42.x - 1u;
    uint v49 = v42.z - 1u;
    uint v53 = ubfe(14u, 2u, v47) | ((v42.y - 1u) << 14u);
    uint v55 = 2684358572u | ((v42.w - 1u) << 16u);
    uint v57 = (group.z << 2u) + thread.z;
    uint v58 = 4294967295u + v37;
    uint v60 = (group.x << 2u) + thread.x;
    uint v61 = 1u + v37;
    uint v62 = 4294967295u + v57;
    uint v63 = 1u + v57;
    uint3 dims = h21.Load3(320u + select(v17, (v16 << 4u), v24));
    int3 first = int3(group * 4u) + int3(0, 0, int(WaveReadLaneFirst(index) >> 5u) * 2);
    uint3 mine = uint3(thread.xy, thread.z & 1u);
    uint level = highest_around(h29, dims, first, mine);
    precise float v376 = asfloat(0x3d888889u) * float(level); // precise: joined with the sum below it would give less than 0 at the highest level
    uint v387 = ubfe(4u, 12u, v55);
    uint v389 = (ubfe(16u, 14u, v53) + 1u) >> v387;
    uint v390 = ((((v47 & 3u) | (v53 << 2u)) & 65535u) + 1u) >> v387;
    uint v391 = (v49 & 65535u) + 1u;
    uint v396 = table_lists.Load((v6 + 20u));
    RWTexture3D<float4> h400 = ResourceDescriptorHeap[min(v396, NULL_SLOT)];
    h400[uint3(v60,v37,v57)] = float4(v376,v376,v376,v376);
    const bool inside = (v391 > v57) & (v389 > v37) & (v390 > v60);
    if (WaveActiveAnyTrue(inside)) {
        uint v406 = table_lists.Load((v13 + 44u));
        Texture3D<float4> h410 = ResourceDescriptorHeap[min(v406, NULL_SLOT)];
        float v416 = 1.0 / float(v389);
        float v417 = 1.0 / float(v390);
        float v419 = 1.0 / float(v391);
        float v420 = 0.5 + float(v60);
        float v421 = 0.5 + float(v37);
        uint v424 = select(v17, (v16 << 4u), v24);
        float4 v426 = float4(asfloat(h21.Load3((296u + v424))), 0);
        float v430 = 0.5 + float(v57);
        float4 v432 = float4(asfloat(h21.Load3((332u + v424))), 0);
        float v437 = asfloat(h21.Load((348u + v424)));
        float v438 = v437;
        uint v454 = table_lists.Load(v6);
        uint v455 = v454;
        bool v456 = int(v455) < int(0u);
        ByteAddressBuffer h461 = ResourceDescriptorHeap[min(select(v456, HEAP_VIEW_SLOT, v455), NULL_SLOT)];
        uint v464 = view_shifts.Load((min(v455, 2097151u) << 2u));
        uint v466 = select(v456, (v455 << 4u), v464);
        float4 v468 = float4(asfloat(h461.Load3((144u + v466))), 0);
        float v475 = asfloat(h461.Load(v466));
        float v476 = v475;
        float4 v478 = float4(asfloat(h461.Load3((120u + v466))), 0);
        float v483 = asfloat(h461.Load((168u + v466)));
        float v484 = v483;
        float v491 = mad((float(asuint(v468.y)) * select(((v421 == 0.0) | (v416 == 0.0)), 0.0, (v421 * v416))), v484, v478.y);
        float v492 = mad((float(asuint(v468.x)) * select(((v420 == 0.0) | (v417 == 0.0)), 0.0, (v420 * v417))), v484, v478.x);
        float v493 = mad((float(asuint(v468.z)) * select(((v430 == 0.0) | (v419 == 0.0)), 0.0, (v430 * v419))), v484, v478.z);
        float v494 = v491 - v426.y;
        float v495 = v492 - v426.x;
        float v496 = v493 - v426.z;
        float4 v498 = float4(asfloat(h21.Load4((96u + v424))));
        float v499 = v498.x;
        float v500 = v498.y;
        float v501 = v498.z;
        float v502 = v498.w;
        float4 v504 = float4(asfloat(h21.Load4((112u + v424))));
        float v505 = v504.x;
        float v506 = v504.y;
        float v507 = v504.z;
        float v508 = v504.w;
        float v509 = v432.y * v494;
        float v510 = v432.x * v495;
        float v511 = v432.z * v496;
        float v512 = mad(v509, v438, -0.5);
        float v514 = mad(v510, v438, -0.5);
        float v516 = mad(v511, v438, -0.5);
        float v518 = v438 * v511;
        float v519 = v438 * v509;
        float v526 = v438 * v510;
        uint v527 = 2147483647u & asuint(v516);
        uint v528 = 2147483647u & asuint(v512);
        uint v529 = 2147483647u & asuint(v514);
        bool v532 = select(((abs(v516) <= 0.5) & (abs(v514) <= 0.5)), (!(abs(v512) <= 0.5)), true);
        float v550;
        float v551;
        float v552;
        float v553;
        if (v532) {
            v550 = 0.0;
            v551 = 0.0;
            v552 = 0.0;
            v553 = 0.0;
        } else {
            float4 v544 = h410.SampleLevel(s0, float3(v526,v519,v518), 0.0);
            v550 = (saturate((-5.0 * (-0.5 + max(max(asfloat(v529), asfloat(v528)), asfloat(v527))))));
            v551 = v544.x;
            v552 = v544.y;
            v553 = v544.z;
        }
        uint v555 = table_lists.Load((v13 + 68u));
        Texture3D<float4> h559 = ResourceDescriptorHeap[min(v555, NULL_SLOT)];
        float v659;
        float v660;
        float v661;
        float v662;
        if (1.0 > v550) {
            float4 v564 = float4(asfloat(h21.Load3((392u + v424))), 0);
            float4 v569 = float4(asfloat(h21.Load3((428u + v424))), 0);
            float v570 = v569.x;
            float v571 = v569.y;
            float v572 = v569.z;
            float v574 = asfloat(h21.Load((444u + v424)));
            float v575 = v574;
            float v579 = v575 * (v492 - v564.x);
            float v580 = v575 * (v491 - v564.y);
            float v581 = v575 * (v493 - v564.z);
            float v582 = v570 * v579;
            float v583 = mad(v579, v570, -0.5);
            float v585 = mad(v580, v571, -0.5);
            float v587 = mad(v581, v572, -0.5);
            float v589 = v571 * v580;
            float v590 = v572 * v581;
            uint v597 = 2147483647u & asuint(v583);
            uint v598 = 2147483647u & asuint(v585);
            uint v599 = 2147483647u & asuint(v587);
            if ((select(((abs(v587) <= 0.5) & (abs(v585) <= 0.5)), (!(abs(v583) <= 0.5)), true))) {
                v659 = v550;
                v660 = v551;
                v661 = v552;
                v662 = v553;
            } else {
                float4 v612 = h559.SampleLevel(s0, float3(v582,v589,v590), 0.0);
                float4 v617 = float4(asfloat(h21.Load4((160u + v424))));
                float v618 = v617.x;
                float v619 = v617.y;
                float v620 = v617.z;
                float4 v623 = float4(asfloat(h21.Load2((176u + v424))), 0, 0);
                float v624 = v623.x;
                float v627 = asfloat(h21.Load((288u + v424)));
                float v628 = v627;
                float v632 = mad((v623.y - v624), saturate((v617.w * v493)), v624);
                float v634 = -v632;
                float v640 = mad(v634, v620, v612.z);
                float v641 = mad(v634, v619, v612.y);
                float v642 = mad(v634, v618, v612.x);
                v659 = (saturate((-10.0 * (-0.5 + max(max(asfloat(v597), asfloat(v598)), asfloat(v599))))));
                v660 = mad(mad((-v642), v628, mad(v634, v618, v551)), v550, mad(v628, v642, (v618 * v632)));
                v661 = mad(mad((-v641), v628, mad(v634, v619, v552)), v550, mad(v628, v641, (v619 * v632)));
                v662 = mad(mad((-v640), v628, mad(v634, v620, v553)), v550, mad(v628, v640, (v620 * v632)));
            }
        } else {
            v659 = v550;
            v660 = v551;
            v661 = v552;
            v662 = v553;
        }
        uint v664 = table_lists.Load((v13 + 4u));
        uint v665 = v664;
        bool v666 = int(v665) < int(0u);
        ByteAddressBuffer h670 = ResourceDescriptorHeap[min(select(v666, HEAP_VIEW_SLOT, v665), NULL_SLOT)];
        uint v673 = view_shifts.Load((min(v665, 2097151u) << 2u));
        uint4 v675 = uint4(table_lists.Load2((v13 + 80u)), 0, 0);
        Texture2D<float4> h679 = ResourceDescriptorHeap[min(v675.x, NULL_SLOT)];
        float4 v681 = float4(asfloat(h21.Load4((184u + v424))));
        float v684 = v681.z;
        float v685 = v681.w;
        float4 v687 = float4(asfloat(h21.Load4((200u + v424))));
        float v690 = v687.z;
        Texture2D<float4> h701 = ResourceDescriptorHeap[min(v675.y, NULL_SLOT)];
        float4 v704 = h701.SampleLevel(s1, float2((v690 * (v492 - v687.x)),(v690 * (v491 - v687.y))), 0.0);
        float4 v711 = float4(asfloat(h21.Load3((216u + v424))), 0);
        float v714 = v711.z;
        float4 v716 = float4(asfloat(h21.Load2((280u + v424))), 0, 0);
        float v717 = v716.x;
        uint v719 = asuint(v716.y);
        uint v721 = table_lists.Load((v13 + 64u));
        Texture2D<float4> h725 = ResourceDescriptorHeap[min(v721, NULL_SLOT)];
        float4 v726 = h725.SampleLevel(s1, float2((v684 * (v492 - v681.x)),(v684 * (v491 - v681.y))), 0.0);
        float v727 = v726.x;
        float v728 = v726.y;
        float v729 = v726.z;
        bool v730 = v719 == 0u;
        float v731 = v711.y * v704.z;
        float v732 = v711.x * v704.y;
        float v733 = v687.w * v704.x;
        float v912;
        float v913;
        float v914;
        float v915;
        float v916;
        float v917;
        if (v730) {
            v912 = 0.0;
            v913 = 0.0;
            v914 = 0.0;
            v915 = 0.0;
            v916 = 0.0;
            v917 = 0.0;
        } else {
            float v739 = mad(v729, v729, mad(v727, v727, (v728 * v728)));
            bool v740 = asfloat(0x3a83126fu) < v739;
            float v741 = v685 * mad(v728, 2.0, -1.0);
            float v742 = v685 * mad(v727, 2.0, -1.0);
            uint v745 = select(v666, (v665 << 4u), v673);
            float v746 = rsqrt(v739);
            bool v749 = select(v740, v746, 0.0) == 0.0;
            float v753 = select(v740, select((v749 | (v727 == 0.0)), 0.0, (v746 * v727)), 0.0);
            float v758 = select(v740, select((v749 | (v728 == 0.0)), 0.0, (v746 * v728)), 0.0);
            float v763 = select(v740, select((v749 | (v729 == 0.0)), 0.0, (v746 * v729)), 0.0);
            bool v764 = v763 == 0.0;
            uint v766;
            uint v767;
            float v768;
            float v769;
            float v770;
            float v771;
            float v772;
            float v773;
            v766 = 0u;
            v767 = 0u;
            v768 = 0.0;
            v769 = 0.0;
            v770 = 0.0;
            v771 = 0.0;
            v772 = 0.0;
            v773 = 0.0;
            for (;;) {
                // the record's 4 rows: one a lane, then handed round
                uint4 row = 0u;
                if (WaveGetLaneIndex() < 4u) row = h670.Load4(v767 * 60u + v745 + min(WaveGetLaneIndex() * 16u, 44u));
                uint4 p0 = WaveReadLaneAt(row, 0u);
                uint4 p1 = WaveReadLaneAt(row, 1u);
                uint4 p2 = WaveReadLaneAt(row, 2u);
                uint4 p3 = WaveReadLaneAt(row, 3u);
                float v778 = asfloat(p0.x);
                float v784 = asfloat(p0.y);
                float v790 = asfloat(p0.z);
                float v796 = asfloat(p0.w);
                float v802 = asfloat(p2.y);
                float v808 = asfloat(p2.z);
                float v814 = asfloat(p3.x);
                float v820 = asfloat(p1.x);
                float v826 = asfloat(p1.y);
                float v832 = asfloat(p1.z);
                float v833 = v832;
                float v840 = asfloat(p3.z);
                float v841 = v840;
                float v846 = asfloat(p3.w);
                float v847 = v846;
                float v848 = v493 - v790;
                float v849 = (v491 - v784) + v741;
                float v850 = (v492 - v778) + v742;
                float v860 = v841 * (mad((-v826), v848, (-mad(v796, v850, (v820 * v849)))));
                float4 v861 = h679.SampleLevel(s1, float2((v841 * mad(v814, v848, mad(v802, v850, (v808 * v849)))),v860), 0.0);
                float v869 = asfloat(p1.w);
                float v870 = v869;
                float v875 = asfloat(p2.x);
                float v876 = v875;
                uint v883 = v767 + 1u;
                v884 = select((abs(v833) > abs(v769)), v833, v769);
                float v887 = (v847 * v731) * v861.z;
                v898 = select((abs(v870) > abs(v771)), v870, v771);
                v902 = max(v772, (((v847 * v733) * v861.x) * v753));
                v903 = max(v773, (((v847 * v732) * v861.y) * v758));
                v904 = max(v768, select(((v887 == 0.0) | v764), 0.0, (v887 * v763)));
                v905 = select((abs(v876) > abs(v770)), v876, v770);
                uint v906 = v766 + 1u;
                if ((v883 >= v719) | (v906 >= 4096u)) {
                    break;
                } else {
                    v766 = v906;
                    v767 = v883;
                    v768 = v904;
                    v769 = v884;
                    v770 = v905;
                    v771 = v898;
                    v772 = v902;
                    v773 = v903;
                    continue;
                }
            }
            v912 = v904;
            v913 = v884;
            v914 = v905;
            v915 = v898;
            v916 = v902;
            v917 = v903;
        }
        float v919 = (v917 + v916) + v912;
        float v920 = v919 * v915;
        float v921 = v919 * v913;
        float v922 = v919 * v914;
        float v926 = sqrt(mad(v922, v922, mad(v921, v921, (v920 * v920))));
        float v1009;
        float v1010;
        float v1011;
        if (0.0 < v926) {
            float v930 = asfloat(0x3dcccccdu) * v491;
            float v932 = asfloat(h21.Load((8u + v424)));
            float v934 = asfloat(0x3dcccccdu) * v492;
            float v935 = 1.0 / v926;
            float v937 = frac(abs(v930));
            float v939 = select((v937 >= 1.0), asfloat(0x3f7fffffu), v937);
            float v943 = frac(abs(v934));
            float v945 = select((v943 >= 1.0), asfloat(0x3f7fffffu), v943);
            bool v952 = v935 == 0.0;
            float v954 = select(((v920 == 0.0) | v952), 0.0, (v920 * v935));
            float v958 = select(((v921 == 0.0) | v952), 0.0, (v921 * v935));
            float v968 = mad(v958, v958, (v954 * v954));
            float v969 = rsqrt(v968);
            bool v971 = v969 == 0.0;
            float v979 = v958 * v926;
            float v980 = v954 * v926;
            float v981 = mad((10.0 * select((v930 >= (-v930)), v939, (-v939))), select((v971 | (v954 == 0.0)), 0.0, (v969 * v954)), v932);
            float v982 = mad((10.0 * select((v934 >= (-v934)), v945, (-v945))), select((v971 | (v958 == 0.0)), 0.0, (v969 * v958)), v981);
            float v986 = mad(v982, asfloat(0x3e22f983u), (-trunc((asfloat(0x3e22f983u) * v982))));
            float v991 = mad(0.5, (sin(((v986 - round(v986)) * asfloat(0x40c90fdbu)))), select(((v922 == 0.0) | v952), 0.0, (v922 * v935)));
            float v993 = rsqrt(mad(v991, v991, v968));
            bool v995 = v993 == 0.0;
            v1009 = (select((v995 | (v926 == 0.0)), 0.0, (v993 * v926)) * v991);
            v1010 = select(((v980 == 0.0) | v995), 0.0, (v980 * v993));
            v1011 = select(((v979 == 0.0) | v995), 0.0, (v979 * v993));
        } else {
            v1009 = v922;
            v1010 = v920;
            v1011 = v921;
        }
        uint v1013 = table_lists.Load((v13 + 24u));
        uint v1014 = v1013;
        bool v1015 = int(v1014) < int(0u);
        ByteAddressBuffer h1019 = ResourceDescriptorHeap[min(select(v1015, HEAP_VIEW_SLOT, v1014), NULL_SLOT)];
        uint v1022 = view_shifts.Load((min(v1014, 2097151u) << 2u));
        uint v1024 = table_lists.Load((v13 + 60u));
        Texture2D<float4> h1028 = ResourceDescriptorHeap[min(v1024, NULL_SLOT)];
        uint4 v1029 = sizes_of(h1028);
        uint v1033 = v1029.x - 1u;
        uint v1038 = ubfe(14u, 2u, v1033) | ((v1029.y - 1u) << 14u);
        uint v1040 = 2415923116u | ((v1029.w - 1u) << 16u);
        float v1041 = v1011 + v660;
        float v1042 = v1010 + v661;
        float v1043 = v1009 + v662;
        float v1504;
        float v1505;
        float v1506;
        const bool open = 1.0 > v659;
        if (WaveActiveAnyTrue(open)) {
            float v1047 = asfloat(h21.Load(v424));
            uint v1049 = asuint(v1047);
            float4 v1051 = float4(asfloat(h21.Load3((236u + v424))), 0);
            float4 v1056 = float4(asfloat(h21.Load4((256u + v424))));
            float v1060 = v1056.w;
            float4 v1062 = float4(asfloat(h21.Load2((272u + v424))), 0, 0);
            float v1063 = v1062.x;
            float v1064 = v1062.y;
            float v1070 = mad((-(v491 - v1051.y)), v1056.z, 1.0);
            float v1071 = v1056.y * (v492 - v1051.x);
            uint v1074 = ubfe(4u, 12u, v1040);
            float4 v1077 = h1028.GatherRed(s2, float2(v1071,v1070));
            float v1078 = v1077.x;
            float v1079 = v1077.y;
            float v1080 = v1077.z;
            float v1081 = v1077.w;
            float v1091 = frac((mad((float(int((((((v1033 & 3u) | (v1038 << 2u)) & 65535u) + 1u) >> v1074)))), v1071, -0.5)));
            float v1093 = select((v1091 >= 1.0), asfloat(0x3f7fffffu), v1091);
            float v1096 = frac((mad((float(int(((ubfe(16u, 14u, v1038) + 1u) >> v1074)))), v1070, -0.5)));
            float v1098 = select((v1096 >= 1.0), asfloat(0x3f7fffffu), v1096);
            float v1100 = v1078 - v1081;
            float v1101 = v1080 - v1081;
            float v1112 = v1063 + v1063;
            float v1114 = (v1060 * -2.0) * (mad((v1064 * ((v1079 - v1080) - v1100)), v1093, (v1064 * v1100)));
            float v1118 = mad(v1101, v1093, v1081);
            float v1119 = v1112 * (mad((mad(v1064, v1079, mad((-v1064), v1101, (-(v1064 * v1078))))), v1098, (v1064 * v1101)));
            float v1121 = v1112 * (v1060 + v1060);
            float v1126 = mad(v1056.x, (mad((mad((v1079 - v1078), v1093, v1078) - v1118), v1098, v1118)), v1051.z);
            float v1127 = rsqrt(mad(v1121, v1121, mad(v1119, v1119, (v1114 * v1114))));
            float v1128 = -v1121;
            bool v1130 = v1127 == 0.0;
            float v1133 = select((v1130 | (v1128 == 0.0)), 0.0, (v1127 * v1128));
            float v1137 = select(((v1114 == 0.0) | v1130), 0.0, (v1114 * v1127));
            float v1141 = select(((v1119 == 0.0) | v1130), 0.0, (v1119 * v1127));
            float v1426;
            float v1427;
            float v1428;
            if (v1049 == 0u) {
                v1426 = 0.0;
                v1427 = 0.0;
                v1428 = 0.0;
            } else {
                float v1143 = v493 - v1126;
                float v1144 = v1126 - v493;
                uint v1147 = select(v1015, (v1014 << 4u), v1022);
                uint v1151;
                uint v1152;
                float v1153;
                float v1154;
                float v1155;
                v1151 = 0u;
                v1152 = 0u;
                v1153 = 0.0;
                v1154 = 0.0;
                v1155 = 0.0;
                for (;;) {
                    // the record's 9 rows: one a lane, then handed round
                    uint4 row = 0u;
                    if (WaveGetLaneIndex() < 9u) row = h1019.Load4(v1152 * 144u + v1147 + WaveGetLaneIndex() * 16u);
                    uint4 r0 = WaveReadLaneAt(row, 0u);
                    uint4 r1 = WaveReadLaneAt(row, 1u);
                    uint4 r2 = WaveReadLaneAt(row, 2u);
                    uint4 r3 = WaveReadLaneAt(row, 3u);
                    uint4 r4 = WaveReadLaneAt(row, 4u);
                    uint4 r5 = WaveReadLaneAt(row, 5u);
                    uint4 r6 = WaveReadLaneAt(row, 6u);
                    uint4 r7 = WaveReadLaneAt(row, 7u);
                    uint4 r8 = WaveReadLaneAt(row, 8u);
                    float v1162 = asfloat(r8.x);
                    float v1163 = v1162;
                    float v1168 = asfloat(r8.y);
                    float v1174 = asfloat(r8.z);
                    uint v1176 = asuint(v1174);
                    float v1181 = asfloat(r8.w);
                    float v1187 = asfloat(r0.x);
                    float v1193 = asfloat(r0.y);
                    float v1199 = asfloat(r0.z);
                    float v1205 = asfloat(r1.z);
                    float v1211 = asfloat(r1.w);
                    float v1217 = asfloat(r4.x);
                    float v1223 = asfloat(r4.y);
                    float v1229 = asfloat(r4.z);
                    float v1238 = v1168 * (v493 - v1199);
                    Texture2D<float4> h1242 = ResourceDescriptorHeap[min((asuint(v1181) & 134217727u), 606782u)];
                    float4 v1243 = h1242.SampleLevel(s0, float2((v1205 * (v492 - v1187)),mad((-(v491 - v1193)), v1211, 1.0)), v1238);
                    float v1250 = asfloat(r5.x);
                    float v1256 = asfloat(r5.y);
                    float v1262 = asfloat(r5.z);
                    float v1268 = asfloat(r6.x);
                    float v1274 = asfloat(r6.y);
                    float v1280 = asfloat(r6.z);
                    float v1285 = asfloat(r7.x);
                    float v1291 = asfloat(r7.y);
                    float v1297 = asfloat(r7.z);
                    float v1304 = asfloat(r2.y);
                    float v1305 = v1304;
                    float v1310 = asfloat(r2.z);
                    float v1311 = v1310;
                    float v1316 = asfloat(r2.w);
                    float v1317 = v1316;
                    float v1322 = asfloat(r3.x);
                    float v1323 = v1322;
                    float v1327 = asfloat(r3.y);
                    float v1328 = v1327;
                    float v1333 = asfloat(r3.z);
                    float v1334 = v1333;
                    float v1339 = asfloat(r3.w);
                    float v1340 = v1339;
                    float v1351 = mad(saturate(((v1243.x - v1217) * v1250)), v1285, v1268);
                    float v1352 = mad(saturate(((v1243.z - v1229) * v1262)), v1297, v1280);
                    float v1353 = mad(saturate(((v1243.y - v1223) * v1256)), v1291, v1274);
                    float v1393;
                    float v1394;
                    float v1395;
                    if (v1176 != 1u) {
                        if (v1176 != 2u) {
                            v1393 = v1353;
                            v1394 = v1351;
                            v1395 = v1352;
                        } else {
                            float v1374 = mad(v1352, v1352, mad(v1351, v1351, (v1353 * v1353)));
                            float v1377 = select((asfloat(0x38d1b717u) < v1374), rsqrt(v1374), 0.0);
                            bool v1379 = v1377 == 0.0;
                            v1393 = select((v1379 | (v1353 == 0.0)), 0.0, (v1377 * v1353));
                            v1394 = select((v1379 | (v1351 == 0.0)), 0.0, (v1377 * v1351));
                            v1395 = select((v1379 | (v1352 == 0.0)), 0.0, (v1377 * v1352));
                        }
                    } else {
                        float v1356 = mad(v1351, v1351, (v1353 * v1353));
                        float v1359 = select((asfloat(0x38d1b717u) < v1356), rsqrt(v1356), 0.0);
                        bool v1361 = v1359 == 0.0;
                        v1393 = select((v1361 | (v1353 == 0.0)), 0.0, (v1359 * v1353));
                        v1394 = select((v1361 | (v1351 == 0.0)), 0.0, (v1359 * v1351));
                        v1395 = v1352;
                    }
                    uint v1399 = v1152 + 1u;
                    float v1401 = saturate(((v1143 - v1334) * v1340));
                    float v1403 = saturate(((v1323 + v1144) * v1328));
                    float v1412 = v1163 * select((1.0 > v1401), 1.0, 0.0);
                    float v1414 = select((0.0 < v1401), (v1311 * v1401), (v1305 * v1403));
                    v1417 = mad(((v1317 * v1395) * (1.0 - max(v1401, v1403))), v1412, v1153);
                    v1418 = mad((v1414 * v1394), v1412, v1154);
                    v1419 = mad((v1414 * v1393), v1412, v1155);
                    uint v1420 = v1151 + 1u;
                    if ((v1399 == v1049) | (v1420 >= 4096u)) {
                        break;
                    } else {
                        v1151 = v1420;
                        v1152 = v1399;
                        v1153 = v1417;
                        v1154 = v1418;
                        v1155 = v1419;
                        continue;
                    }
                }
                v1426 = v1417;
                v1427 = v1418;
                v1428 = v1419;
            }
            float4 v1430 = float4(asfloat(h21.Load4((160u + v424))));
            float4 v1436 = float4(asfloat(h21.Load2((176u + v424))), 0, 0);
            float v1437 = v1436.x;
            float v1442 = mad((v1436.y - v1437), saturate((v1430.w * v493)), v1437);
            float v1443 = mad(v1430.y, v1442, v1428);
            float v1444 = mad(v1430.x, v1442, v1427);
            float v1445 = mad(v1430.z, v1442, v1426);
            float v1449 = -mad(v1133, v1445, mad(v1141, v1444, (v1137 * v1443)));
            float v1450 = mad(v1137, v1449, v1443);
            float v1451 = mad(v1141, v1449, v1444);
            float v1452 = mad(v1133, v1449, v1445);
            float v1455 = mad(v1452, v1452, mad(v1451, v1451, (v1450 * v1450)));
            bool v1456 = asfloat(0x3a83126fu) < v1455;
            float v1458 = rsqrt(v1455);
            bool v1463 = select(v1456, v1458, 0.0) == 0.0;
            float v1471 = sqrt(mad(v1445, v1445, mad(v1443, v1443, (v1444 * v1444))));
            float4 v1483 = float4(asfloat(h21.Load2((228u + v424))), 0, 0);
            float v1493 = v1483.y * (saturate(((v714 + (v1126 - v493)) * v1483.x)));
            float v1494 = mad(v1493, ((select(v1456, (select((v1463 | (v1452 == 0.0)), 0.0, (v1458 * v1452)) * v1471), 0.0)) - v1445), v1445);
            float v1495 = mad(v1493, ((select(v1456, (select((v1463 | (v1450 == 0.0)), 0.0, (v1458 * v1450)) * v1471), 0.0)) - v1443), v1443);
            float v1496 = mad(v1493, ((select(v1456, (select((v1463 | (v1451 == 0.0)), 0.0, (v1458 * v1451)) * v1471), 0.0)) - v1444), v1444);
            v1504 = select(open, mad((v1042 - v1495), v659, v1495), v1042);
            v1505 = select(open, mad((v1043 - v1494), v659, v1494), v1043);
            v1506 = select(open, mad((v1041 - v1496), v659, v1496), v1041);
        } else {
            v1504 = v1042;
            v1505 = v1043;
            v1506 = v1041;
        }
        float v1507 = v717 * v1504;
        float v1508 = v717 * v1506;
        float v1513 = v717 * v1505;
        uint v1518 = uint(int(floor((v438 * v495))));
        uint v1519 = uint(int(floor((v438 * v494))));
        uint v1520 = uint(int(floor((v438 * v496))));
        float v1522 = sqrt(mad(v1513, v1513, mad(v1508, v1508, (v1507 * v1507))));
        uint v1543;
        if ((int(4294967295u) < int(((v1519 | v1518) | v1520)))) {
            float4 v1529 = float4(asfloat(h21.Load3((320u + v424))), 0);
            v1543 = (select(((asuint(v1529.z) > v1520) & ((asuint(v1529.y) > v1519) & (asuint(v1529.x) > v1518))), 4294967295u, 0u));
        } else {
            v1543 = 0u;
        }
        // the same around the cell of the field where this one lies: as a rule the wave's cells moved by the same whole steps
        int3 moved = int3(v1518, v1519, v1520) - int3(v60, v37, v57);
        uint level_there = level;
        if (WaveActiveAllEqual(moved.x) && WaveActiveAllEqual(moved.y) && WaveActiveAllEqual(moved.z)) {
            if (any(moved != 0)) level_there = highest_around(h29, dims, first + moved, mine);
        } else {
            level_there = highest_around_cell(h29, dims, int3(v1518, v1519, v1520));
        }
        precise float v1833 = 4294967295u == v1543 ? asfloat(0x3d888889u) * float(level_there) : 0.0;
        float v1835 = asfloat(h461.Load((196u + v466)));
        float4 v1838 = float4(asfloat(h461.Load3((216u + v466))), 0);
        float4 v1845 = float4(asfloat(h461.Load3((252u + v466))), 0);
        float v1846 = v1845.x;
        float v1847 = v1845.y;
        float v1848 = v1845.z;
        float v1850 = asfloat(h461.Load((268u + v466)));
        float v1851 = v1850;
        float v1860 = log2((1.0 - v1833));
        float v1861 = 1.0 / (min(max(mad((-v1522), (1.0 / v1835), (2.0 - v499)), asfloat(0x3a83126fu)), 1.0));
        float v1862 = v1851 * (v492 - v1838.x);
        float v1863 = v1851 * (v491 - v1838.y);
        float v1870 = v1851 * (v493 - v1838.z);
        bool v1873 = abs(mad(v1862, v1846, -0.5)) <= 0.5;
        float v1874 = v1847 * v1863;
        float v1876 = mad(v1870, v1848, -0.5);
        uint v1877 = asuint(v1876);
        bool v1879 = abs(mad(v1863, v1847, -0.5)) <= 0.5;
        float v1880 = v1846 * v1862;
        float v1881 = v1848 * v1870;
        bool v1883 = abs(v1876) <= 0.5;
        float v1884 = 1.0 - (exp2(select(((v1860 == 0.0) | (v1861 == 0.0)), 0.0, (v1860 * v1861))));
        bool v1887 = select((v1883 & v1879), (!v1873), true);
        float v1898;
        float v1899;
        float v1900;
        float v1901;
        if (v1887) {
            v1898 = v727;
            v1899 = v728;
            v1900 = v729;
            v1901 = v733;
        } else {
            float4 v1891 = h41.SampleLevel(s0, float3(v1880,v1874,v1881), 0.0);
            v1898 = v1891.x;
            v1899 = v1891.y;
            v1900 = v1891.z;
            v1901 = v1891.w;
        }
        float v2801;
        float v2802;
        float v2803;
        float v2804;
        float v2805;
        uint v2806;
        float v2807;
        float v2808;
        uint v2809;
        if (v1883 & (v1879 & v1873)) {
            v2801 = v1898;
            v2802 = v1899;
            v2803 = v1900;
            v2804 = v1901;
            v2805 = v519;
            v2806 = v528;
            v2807 = v1881;
            v2808 = v1874;
            v2809 = v1877;
        } else {
            // the console makes the wind of this frame a second time here, step for step
            v2801 = v1508;
            v2802 = v1507;
            v2803 = v1513;
            v2804 = v1884;
            v2805 = 0.0;
            v2806 = 0u;
            v2807 = 0.0;
            v2808 = 0.0;
            v2809 = 0u;
        }
        float v2810 = v1508 - v2801;
        float v2811 = v1507 - v2802;
        float v2812 = v1513 - v2803;
        bool v2813 = 0.0 == v2810;
        bool v2814 = 0.0 == v2811;
        bool v2815 = 0.0 == v2812;
        float v3175;
        float v3176;
        float v3177;
        if (v2815 & (v2814 & v2813)) {
            v3175 = v1508;
            v3176 = v1507;
            v3177 = v1513;
        } else {
            float v2824 = mad(v2803, v2803, mad(v2802, v2802, (v2801 * v2801)));
            float v2825 = rsqrt(mad(v2812, v2812, mad(v2811, v2811, (v2810 * v2810))));
            float v2826 = sqrt(v2824);
            bool v2829 = v2825 == 0.0;
            float v2831 = select(((v2810 == 0.0) | v2829), 0.0, (v2810 * v2825));
            float v2835 = select(((v2811 == 0.0) | v2829), 0.0, (v2811 * v2825));
            float v2839 = select(((v2812 == 0.0) | v2829), 0.0, (v2812 * v2825));
            bool v2840 = 0.0 == v2826;
            bool v2843 = select((v2815 & v2814), (!v2813), true);
            bool v2844 = v2840 & v2843;
            float v2845 = 1.0 / v1522;
            uint v2847 = select(v2844, 0u, v2809);
            float v2848 = v1513 * v2845;
            bool v2849 = v1513 == 0.0;
            bool v2850 = select(v2844, v2845, v2807) == 0.0;
            float v2853 = select(v2844, select((v2849 | v2850), 0.0, v2848), v2824);
            float v2855 = v1508 * v2845;
            bool v2856 = v1508 == 0.0;
            float v2859 = select(v2844, select((v2856 | v2850), 0.0, v2855), v2825);
            float v2860 = v1507 * v2845;
            bool v2861 = v1507 == 0.0;
            float v2864 = select(v2844, select((v2861 | v2850), 0.0, v2860), v2805);
            uint v2865 = select(v2844, asuint(v2853), v2806);
            float v2866 = select(v2844, v2859, v2808);
            float v2867 = select(v2844, v2864, v2807);
            float v2907;
            float v2908;
            float v2909;
            uint v2910;
            float v2911;
            float v2912;
            uint v2913;
            if (v2840) {
                v2907 = v2853;
                v2908 = v2864;
                v2909 = v2859;
                v2910 = v2865;
                v2911 = v2867;
                v2912 = v2866;
                v2913 = v2847;
            } else {
                float v2869 = 1.0 / v2826;
                bool v2872 = v2869 == 0.0;
                float v2874 = select(((v2803 == 0.0) | v2872), 0.0, (v2803 * v2869));
                uint v2875 = asuint(v2874);
                float v2879 = select(((v2802 == 0.0) | v2872), 0.0, (v2802 * v2869));
                float v2883 = select(((v2801 == 0.0) | v2872), 0.0, (v2801 * v2869));
                if ((!((0.0 < v1522) | (0.0 > v1522)))) {
                    v2907 = v2874;
                    v2908 = v2879;
                    v2909 = v2883;
                    v2910 = v2875;
                    v2911 = v2879;
                    v2912 = v2883;
                    v2913 = 0u;
                } else {
                    float v2890 = asfloat(h21.Load((140u + v424)));
                    bool v2893 = v2845 == 0.0;
                    v2907 = v2874;
                    v2908 = v2879;
                    v2909 = v2883;
                    v2910 = asuint(select((v2849 | v2893), 0.0, v2848));
                    v2911 = select((v2861 | v2893), 0.0, v2860);
                    v2912 = select((v2856 | v2893), 0.0, v2855);
                    v2913 = (select((ubfe(1u, 3u, asuint(v2890)) == 1u), 4294967295u, 0u));
                }
            }
            float v3048;
            float v3049;
            if (!(4294967295u == v2913)) {
                v3048 = 0.0;
                v3049 = 0.0;
            } else {
                float4 v2918 = float4(asfloat(h461.Load3((24u + v466))), 0);
                float v2923 = asfloat(h461.Load((76u + v466)));
                float v2924 = v2923;
                uint v2934 = uint(int(floor((v2924 * (v492 - v2918.x)))));
                uint v2935 = uint(int(floor((v2924 * (v491 - v2918.y)))));
                uint v2936 = uint(int(floor((v2924 * (v493 - v2918.z)))));
                uint v2959;
                if ((!(int(4294967295u) < int(((v2935 | v2934) | v2936))))) {
                    v2959 = 0u;
                } else {
                    float4 v2943 = float4(asfloat(h461.Load3((48u + v466))), 0);
                    v2959 = select(((asuint(v2943.z) > v2936) & ((asuint(v2943.y) > v2935) & ((asuint(v2943.x) > v2934) & v2843))), 4294967295u, 0u);
                }
                if (!(4294967295u == v2959)) {
                    v3048 = 0.0;
                    v3049 = 0.0;
                } else {
                    uint v2964 = table_lists.Load((v6 + 12u));
                    Texture3D<float4> h2968 = ResourceDescriptorHeap[min(v2964, NULL_SLOT)];
                    float4 v2969 = h2968.Load(int4(v2934,v2935,v2936, 0u));
                    float v2970 = v2969.x;
                    float v2971 = v2969.y;
                    float v2972 = v2969.z;
                    float v2973 = v2971 - v2802;
                    float v2974 = v2970 - v2801;
                    float v2975 = v2972 - v2803;
                    float v2979 = sqrt(mad(v2975, v2975, mad(v2974, v2974, (v2973 * v2973))));
                    if ((!((0.0 < v2979) | (0.0 > v2979)))) {
                        v3048 = 0.0;
                        v3049 = 0.0;
                    } else {
                        float4 v2987 = float4(asfloat(h21.Load2((128u + v424))), 0, 0);
                        float v2990 = 1.0 / v2979;
                        bool v2995 = v2990 == 0.0;
                        float v3007 = v2835 * select(((v2973 == 0.0) | v2995), 0.0, (v2973 * v2990));
                        float v3008 = 1.0 / v2987.x;
                        float v3009 = mad(v2831, select(((v2974 == 0.0) | v2995), 0.0, (v2974 * v2990)), v3007);
                        float v3010 = mad(v2839, select(((v2975 == 0.0) | v2995), 0.0, (v2975 * v2990)), v3009);
                        float v3011 = abs(v3010);
                        float v3015 = sqrt((1.0 - v3011));
                        float v3016 = mad(v3011, mad(v3011, asfloat(0xbc996e30u), asfloat(0x3d981627u)), asfloat(0xbe593484u));
                        float v3018 = mad(v3011, v3016, asfloat(0x3fc90da4u));
                        float v3019 = 1.0 / (asfloat(0x40490fdbu) - v2987.y);
                        float v3027 = -(select(((!(0.0 <= v3010)) & v2843), mad((-v3015), v3018, asfloat(0x40490fdbu)), (v3015 * v3018)));
                        float v3036 = -(abs((mad(-2.0, v2826, ((sqrt(mad(v2972, v2972, mad(v2970, v2970, (v2971 * v2971))))) + v1522)))));
                        v3048 = (saturate((select(((v3036 == 0.0) | (v3008 == 0.0)), 0.0, (v3036 * v3008)) + 1.0)));
                        v3049 = (saturate((select(((v3027 == 0.0) | (v3019 == 0.0)), 0.0, (v3027 * v3019)) + 1.0)));
                    }
                }
            }
            float v3053 = v500 * v476;
            float v3055 = v501 * v476;
            float v3057 = 1.0 / (v508 * v476);
            float v3058 = v505 * v476;
            float v3059 = asfloat(v2910);
            float v3061 = v506 * v476;
            float v3062 = mad(v2812, v3059, mad(v2810, v2912, (v2811 * v2911)));
            float v3065 = min((max(mad(v2907, v3059, mad(v2909, v2912, (v2908 * v2911))), -1.0)), 1.0);
            float v3072 = abs(v3065);
            float v3078 = sqrt((1.0 - v3072));
            float v3079 = mad(mad(mad(v3072, asfloat(0xbb8edf71u), asfloat(0x3c9f7a3du)), v3072, asfloat(0xbd38da84u)), v3072, asfloat(0x3db42b3cu));
            float v3081 = mad(mad(v3079, v3072, asfloat(0xbe5bae85u)), v3072, asfloat(0x3fc90fdbu));
            float v3086 = v1522 - v2826;
            float v3088 = select(((0.0 < v3065) & v2843), (v3081 * v3078), mad((-v3081), v3078, asfloat(0x40490fdbu)));
            float v3089 = 1.0 / v3088;
            float v3091 = 1.0 / abs(v3086);
            bool v3094 = v3089 == 0.0;
            bool v3105 = v3091 == 0.0;
            float v3108 = saturate(select(((v3053 == 0.0) | v3105), 0.0, (v3053 * v3091)));
            float v3113 = saturate(select(((v3058 == 0.0) | v3105), 0.0, (v3058 * v3091)));
            float v3114 = min((saturate(select(((v3055 == 0.0) | v3094), 0.0, (v3055 * v3089)))), v3108);
            float v3116 = (min((saturate(select(((v3061 == 0.0) | v3094), 0.0, (v3061 * v3089)))), v3113)) - v3114;
            float v3120 = mad(saturate((v3048 + v3049)), -0.5, 1.0);
            float v3121 = (mad(v3116, (saturate(select(((v3062 == 0.0) | (v3057 == 0.0)), 0.0, (v3062 * v3057)))), v3114)) * v3120;
            float v3166;
            float v3167;
            float v3168;
            if (((v2909 == v2912) & ((v2908 == v2911) & (v2907 == v3059)))) {
                v3166 = v2907;
                v3167 = v2908;
                v3168 = v2909;
            } else {
                float v3125 = -v3065;
                float v3126 = mad(v3125, v2908, v2911);
                float v3127 = mad(v3125, v2909, v2912);
                float v3128 = v3121 * v3088;
                float v3129 = mad(v3125, v2907, v3059);
                float v3136 = mad(v3128, asfloat(0x3e22f983u), (-trunc((asfloat(0x3e22f983u) * v3128))));
                float v3140 = (v3136 - round(v3136)) * asfloat(0x40c90fdbu);
                float v3141 = sin(v3140);
                float v3143 = cos(v3140);
                float v3144 = v3141 * v3129;
                float v3145 = 1.0 / (max(asfloat(0x38d1b717u), (sqrt(mad(v3129, v3129, mad(v3127, v3127, (v3126 * v3126)))))));
                float v3146 = v3141 * v3126;
                float v3147 = v3141 * v3127;
                bool v3150 = v3145 == 0.0;
                v3166 = (mad(v3143, v2907, select(((v3144 == 0.0) | v3150), 0.0, (v3144 * v3145))));
                v3167 = (mad(v3143, v2908, select(((v3146 == 0.0) | v3150), 0.0, (v3146 * v3145))));
                v3168 = (mad(v3143, v2909, select(((v3147 == 0.0) | v3150), 0.0, (v3147 * v3145))));
            }
            float v3169 = mad(v3121, v3086, v2826);
            v3175 = v3168 * v3169;
            v3176 = v3167 * v3169;
            v3177 = v3166 * v3169;
        }
        float v3180 = v1884 - v2804;
        float v3181 = -(v476 * v502);
        uint v3188 = table_lists.Load((v6 + 16u));
        RWTexture3D<float4> h3192 = ResourceDescriptorHeap[min(v3188, NULL_SLOT)];
        if (inside) h3192[uint3(v60,v37,v57)] = float4(v3175,v3176,v3177,(max(min(v3180, v3181), min(max(v3180, v3181), (v507 * v476))) + v2804));
    }
}
