// f64bac83df2ea939, compute: CS_CompositeSimDataIntoOutputTexture0110_c7e8e0cb, once a frame. For each cell of a square map
// (64 cells a group, counted along the rows) inside of areas given as lists of boxes and of triangles it adds up how high the
// water stands (the map near the player and the one of the whole world, the waves the current carries along) and how much finer
// waves add to that; it writes only what they add. A second map gets zeros.
//
// What this does otherwise than the translation:
//   - The areas come first. The console adds up the water's height for every cell and then writes the height less the same height
//     where no area is; here that is a zero at once. (Were the height itself not finite there, the console would write NaN.)
//   - The lists of boxes and triangles are loaded once a wave, a record (or a side of one) a lane, and handed round. The
//     translation asks for every word in every lane, and in a loop the driver does not see that all lanes ask for the same.
//     Therefore all lanes of a wave go through the lists together; the cells beyond the map's end write nothing.
//   - The current's two maps are looked up once (4 samples each for a cubic filter). The console does it again, at the same
//     places, where there is a current, because only there it needs their red channel.
//   - The second map: the console writes 0 and the old green, reads the 0 back and writes it into all four channels.
//   - The row and the column come from the machine's division; the console spells one out, with the same (exact) result.
//
// The rest is the translation, statement by statement: a script turned its branches into nested ones and put a value that is
// used once into its use. A name v123 is the value %123 of the translation's text; it says nothing more, but the two can be laid
// side by side. The results are the translation's but for last bits (the compilers may join and order sums as they like in both).
//
// Interface: the translation's (a part of it). User data b0 space0, 8 dwords (4: table 0, 5: table 1, 6: the first group).

#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);
SamplerState s4 : register(s4, space0);

uint ubfe(uint width, uint from, uint v) { return (v >> from) & ((1u << width) - 1u); }

// `found`, or whether (x, y) lies in one of the boxes (records of 16 bytes: least x and y, greatest x and y); at most 4096 are looked at.
// A lane loads a box, 32 a wave, and every lane tries them all, until every lane of the wave has found one. All lanes of the
// wave have to come here.
void look_in_boxes(uint list, uint count, float x, float y, inout bool found)
{
    const ByteAddressBuffer boxes = raw_view(list);
    const uint base = raw_base(list), all = min(count, 4096u);
    for (uint first = 0u; first < all && !WaveActiveAllTrue(found); first += 32u)
    {
        const uint mine = first + WaveGetLaneIndex(), here = min(all - first, 32u);
        float4 loaded = 0.0f;
        if (mine < all) loaded = asfloat(boxes.Load4(base + mine * 16u));
        for (uint k = 0u; k < here; k++)
        {
            const float4 box = WaveReadLaneAt(loaded, k);
            found = found | ((box.w >= y) & (box.y <= y) & (box.z >= x) & (box.x <= x));
        }
    }
}

// the same for the triangles (records of 36 bytes: for each side what x, y and 1 are multiplied with; inside, no sum has a
// sign). Three lanes load a triangle, a side each, ten triangles a wave.
void look_in_triangles(uint list, uint count, float x, float y, inout bool found)
{
    const ByteAddressBuffer triangles = raw_view(list);
    const uint base = raw_base(list), all = min(count, 4096u);
    for (uint first = 0u; first < all && !WaveActiveAllTrue(found); first += 10u)
    {
        const uint lane = WaveGetLaneIndex(), here = min(all - first, 10u);
        float3 loaded = 0.0f;
        if (lane < here * 3u) loaded = asfloat(triangles.Load3(base + first * 36u + lane * 12u));
        for (uint k = 0u; k < here; k++)
        {
            const float3 a = WaveReadLaneAt(loaded, k * 3u), b = WaveReadLaneAt(loaded, k * 3u + 1u), c = WaveReadLaneAt(loaded, k * 3u + 2u);
            const uint signs = asuint(mad(a.x, x, mad(y, a.y, a.z))) | asuint(mad(b.x, x, mad(y, b.y, b.z))) | asuint(mad(c.x, x, mad(y, c.y, c.z)));
            found = found | (int(signs) >= 0);
        }
    }
}

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID)
{
    uint4 v3 = ud[1u];
    uint v6 = (v3.y >> 5u) << 2u;
    uint v9 = v3.x;
    uint v15 = ((group.x + v3.z) << 6u) + thread.x;
    uint v17 = table_lists.Load((v6 + 76u));
    uint v18 = v17;
    bool v19 = int(v18) < int(0u);
    uint v22 = select(v19, (v18 << 4u), 0u);
    ByteAddressBuffer h25 = ResourceDescriptorHeap[min(select(v19, HEAP_VIEW_SLOT, v18), NULL_SLOT)];
    float4 v26 = float4(asfloat(h25.Load4(v22)));
    uint v28 = asuint(v26.z);
    const bool inside = v28 * v28 > v15;
    if (WaveActiveAnyTrue(inside)) {
        float v41 = v26.w;
        uint v81 = v15 / v28;
        uint v82 = v15 % v28;
        float v85 = mad(v41, float(v81), v26.y);
        float v86 = mad(v41, float(v82), v26.x);
        float4 v2109 = float4(asfloat(h25.Load2((v22 + 96u))), 0, 0);
        uint v2111 = asuint(v2109.x);
        uint v2113 = asuint(v2109.y);
        bool found = !inside;
        look_in_boxes(table_lists.Load(v6 + 4u), v2111, v86, v85, found);
        look_in_triangles(table_lists.Load(v6), v2113, v86, v85, found);
        float v3317 = 0.0;
        float v3318 = 0.0;
        if (found && inside) {
            uint v36 = (v9 >> 5u) << 2u;
            uint v54 = table_lists.Load((v36 + 48u));
            uint v55 = v54;
            bool v56 = int(v55) < int(0u);
            uint v59 = select(v56, (v55 << 4u), 0u);
            ByteAddressBuffer h62 = ResourceDescriptorHeap[min(select(v56, HEAP_VIEW_SLOT, v55), NULL_SLOT)];
            float4 v64 = float4(asfloat(h62.Load4((v59 + 432u))));
            float v74 = 1.0 / v64.x;
            float v77 = 1.0 / v64.y;
            float v87 = v85 - v64.w;
            float v88 = v86 - v64.z;
            float v93 = select(((v87 == 0.0) | (v77 == 0.0)), 0.0, (v87 * v77));
            float v98 = select(((v88 == 0.0) | (v74 == 0.0)), 0.0, (v88 * v74));
            float v105 = asfloat(0xbf4ccccdu) + (saturate(max(abs(mad(v98, 2.0, -1.0)), abs(mad(v93, 2.0, -1.0)))));
            float v109 = saturate(select((v105 == 0.0), 0.0, (asfloat(0x40a00001u) * v105)));
            float v110 = mad(-2.0, v109, 3.0);
            float v111 = v109 * v109;
            float v116 = select(((v111 == 0.0) | (v110 == 0.0)), 0.0, (v111 * v110));
            float v138;
            if (1.0 > v116) {
                uint v122 = table_lists.Load((v36 + 28u));
                Texture2D<float4> h126 = ResourceDescriptorHeap[min(v122, NULL_SLOT)];
                float4 v129 = h126.SampleLevel(s0, float2(v98,(1.0 - v93)), 0.0);
                float v130 = v129.x;
                float v131 = 1.0 - v116;
                v138 = select(((v130 == 0.0) | (v131 == 0.0)), 0.0, (v130 * v131));
            } else {
                v138 = 0.0;
            }
            float v171;
            if (0.0 < v116) {
                float4 v143 = float4(asfloat(h62.Load4((v59 + 448u))));
                float v148 = 1.0 / v143.x;
                float v149 = v86 - v143.z;
                float v158 = mad((-(v85 - v143.w)), (1.0 / v143.y), 1.0);
                uint v160 = table_lists.Load((v36 + 40u));
                Texture2D<float4> h164 = ResourceDescriptorHeap[min(v160, NULL_SLOT)];
                float4 v167 = h164.SampleLevel(s0, float2(select(((v149 == 0.0) | (v148 == 0.0)), 0.0, (v149 * v148)),v158), 0.0);
                v171 = mad(v167.x, v116, v138);
            } else {
                v171 = v138;
            }
            uint v173 = table_lists.Load((v36 + 16u));
            Texture2D<float4> h177 = ResourceDescriptorHeap[min(v173, NULL_SLOT)];
            float4 v179 = float4(asfloat(h62.Load4((v59 + 400u))));
            float4 v185 = float4(asfloat(h62.Load4((v59 + 416u))));
            float v186 = v185.x;
            float v187 = v185.y;
            float v188 = v185.z;
            float v189 = v185.w;
            float v191 = saturate(mad(v86, v179.x, v179.z));
            float v193 = saturate(mad(v85, v179.y, v179.w));
            uint4 v199 = uint4(table_lists.Load2((v36 + 4u)), 0, 0);
            Texture2D<float4> h203 = ResourceDescriptorHeap[min(v199.y, NULL_SLOT)];
            float4 v206 = h203.SampleLevel(s1, float2(v191,v193), 0.0);
            float v208 = min(mad(v186, v191, -0.5), (v186 + -1.0));
            float v209 = min(mad(v187, v193, -0.5), (v187 + -1.0));
            float v212 = frac(v208);
            float v214 = select((v212 >= 1.0), asfloat(0x3f7fffffu), v212);
            float v215 = 0.5 + floor(v208);
            float v216 = 0.5 + floor(v209);
            float v221 = select(((v188 == 0.0) | (v215 == 0.0)), 0.0, (v188 * v215));
            float v226 = select(((v189 == 0.0) | (v216 == 0.0)), 0.0, (v189 * v216));
            Texture2D<float4> h230 = ResourceDescriptorHeap[min(v199.x, NULL_SLOT)];
            float4 v233 = h230.GatherRed(s2, float2(v221,v226));
            float v234 = v233.x;
            float v237 = v233.w;
            float4 v238 = h230.GatherGreen(s2, float2(v221,v226));
            float v239 = v238.x;
            float v242 = v238.w;
            float v247 = mad((v233.z - v237), v214, v237);
            uint v249 = table_lists.Load((v36 + 36u));
            Texture2D<float4> h253 = ResourceDescriptorHeap[min(v249, NULL_SLOT)];
            float4 v254 = h253.SampleLevel(s2, float2(v191,v193), 0.0);
            float v257 = v254.z;
            float v258 = v254.w;
            float4 v260 = float4(asfloat(h62.Load4((v59 + 496u))));
            float v261 = v260.x;
            float v262 = v260.y;
            float4 v266 = float4(asfloat(h62.Load4((v59 + 512u))));
            float v267 = v266.x;
            float v268 = v266.y;
            float v269 = v266.z;
            float v270 = v266.w;
            float v272 = mad((v238.z - v242), v214, v242);
            float v275 = 1.0 / v267;
            float v276 = v86 - v260.z;
            float v277 = v85 - v260.w;
            float v278 = 1.0 / v268;
            float v283 = select(((v276 == 0.0) | (v275 == 0.0)), 0.0, (v276 * v275));
            float v288 = select(((v277 == 0.0) | (v278 == 0.0)), 0.0, (v277 * v278));
            float v295 = asfloat(0xbf4ccccdu) + (saturate(max(abs(mad(v283, 2.0, -1.0)), abs(mad(v288, 2.0, -1.0)))));
            float v299 = saturate(select((v295 == 0.0), 0.0, (asfloat(0x40a00001u) * v295)));
            float v300 = mad(v299, -2.0, 3.0);
            float v301 = v299 * v299;
            float v302 = frac(v209);
            float v304 = select((v302 >= 1.0), asfloat(0x3f7fffffu), v302);
            float v309 = select(((v301 == 0.0) | (v300 == 0.0)), 0.0, (v301 * v300));
            float v312 = select((v171 == 0.0), 0.0, (1600.0 * v171));
            float v314 = mad((mad((v233.y - v234), v214, v234) - v247), v304, v247);
            bool v315 = 1.0 > v309;
            float v316 = mad(v206.x, 1600.0, -800.0);
            float v317 = mad((mad((v238.y - v239), v214, v239) - v272), v304, v272);
            float v318 = mad(v254.x, 2.0, -1.0);
            float v319 = mad(v254.y, 2.0, -1.0);
            float v500;
            float v501;
            float v502;
            float v972;
            if (v315) {
                float v324 = select((v283 == 0.0), 0.0, (0.5 * v283));
                float v328 = mad(((1.0 - v288) * 0.5), v268, -0.5);
                float v329 = floor(mad(v324, v267, -0.5));
                float v330 = frac(v328);
                float v332 = select((v330 >= 1.0), asfloat(0x3f7fffffu), v330);
                float v333 = floor(v328);
                float v335 = v332 * v332;
                float v338 = mad(v267, v324, (-0.5 - v329));
                float v339 = 1.0 - v332;
                float v344 = select(((v335 == 0.0) | (v332 == 0.0)), 0.0, (v335 * v332));
                float v346 = 1.0 - v338;
                float v347 = v339 * v339;
                float v348 = v338 * v338;
                float v349 = mad(3.0, v344, mad(-6.0, v335, 4.0));
                float v353 = v346 * v346;
                float v363 = select(((v348 == 0.0) | (v338 == 0.0)), 0.0, (v348 * v338));
                float v370 = mad(asfloat(0xbe2aaaabu), select(((v347 == 0.0) | (v339 == 0.0)), 0.0, (v347 * v339)), 1.0);
                float v372 = mad(3.0, v363, mad(-6.0, v348, 4.0));
                float v374 = mad(asfloat(0xbe2aaaabu), select(((v353 == 0.0) | (v346 == 0.0)), 0.0, (v353 * v346)), 1.0);
                float v378 = mad(asfloat(0xbe2aaaabu), v349, v370);
                float v379 = mad(v347, v339, v349);
                float v383 = mad(asfloat(0xbe2aaaabu), v372, v374);
                float v384 = mad(v353, v346, v372);
                float v388 = select((v379 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v379));
                float v394 = select((v384 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v384));
                float v395 = v275 * 2.0;
                float v397 = mad(select((v344 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v344)), (1.0 / v378), (1.5 + v333));
                float v399 = v278 * 2.0;
                float v400 = mad(select((v349 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v349)), (1.0 / v388), (-0.5 + v333));
                float v401 = mad(select((v372 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v372)), (1.0 / v394), (-0.5 + v329));
                bool v404 = v399 == 0.0;
                float v406 = select(((v400 == 0.0) | v404), 0.0, (v400 * v399));
                bool v409 = v395 == 0.0;
                float v411 = select(((v401 == 0.0) | v409), 0.0, (v401 * v395));
                float v415 = select(((v397 == 0.0) | v404), 0.0, (v397 * v399));
                float4 v417 = h177.SampleLevel(s2, float2(v411,v406), 0.0);
                float v418 = v417.y;
                float v419 = v417.z;
                float v420 = v417.w;
                float4 v421 = h177.SampleLevel(s2, float2(v411,v415), 0.0);
                float v422 = v421.y;
                float v423 = v421.z;
                float v424 = v421.w;
                float v425 = mad(select((v363 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v363)), (1.0 / v383), (1.5 + v329));
                float v429 = select(((v425 == 0.0) | v409), 0.0, (v425 * v395));
                float4 v430 = h177.SampleLevel(s2, float2(v429,v406), 0.0);
                bool v436 = v394 == 0.0;
                float4 v447 = h177.SampleLevel(s2, float2(v429,v415), 0.0);
                float v463 = mad(v430.y, v383, select(((v418 == 0.0) | v436), 0.0, (v418 * v394)));
                float v464 = mad(v430.z, v383, select(((v419 == 0.0) | v436), 0.0, (v419 * v394)));
                float v465 = mad(v430.w, v383, select(((v420 == 0.0) | v436), 0.0, (v420 * v394)));
                bool v468 = v388 == 0.0;
                float v479 = mad(v447.y, v383, select(((v422 == 0.0) | v436), 0.0, (v422 * v394)));
                float v480 = mad(v447.z, v383, select(((v423 == 0.0) | v436), 0.0, (v423 * v394)));
                float v481 = mad(v447.w, v383, select(((v424 == 0.0) | v436), 0.0, (v424 * v394)));
                float v482 = 1.0 - v309;
                float v483 = mad(v479, v378, select(((v463 == 0.0) | v468), 0.0, (v463 * v388)));
                float v484 = mad(v480, v378, select(((v464 == 0.0) | v468), 0.0, (v464 * v388)));
                float v485 = mad(v481, v378, select(((v465 == 0.0) | v468), 0.0, (v465 * v388)));
                bool v488 = v482 == 0.0;
                float v906 = mad(v430.x, v383, select(((v417.x == 0.0) | v436), 0.0, (v417.x * v394)));
                float v943 = mad(v447.x, v383, select(((v421.x == 0.0) | v436), 0.0, (v421.x * v394)));
                float v947 = mad(v943, v378, select(((v906 == 0.0) | v468), 0.0, (v906 * v388)));
                v972 = select(((v947 == 0.0) | v488), 0.0, (v947 * v482));
                v500 = select(((v483 == 0.0) | v488), 0.0, (v483 * v482));
                v501 = select(((v484 == 0.0) | v488), 0.0, (v484 * v482));
                v502 = select(((v485 == 0.0) | v488), 0.0, (v485 * v482));
            } else {
                v500 = 0.0;
                v501 = 0.0;
                v502 = 0.0;
                v972 = 0.0;
            }
            uint v504 = table_lists.Load((v36 + 12u));
            Texture2D<float4> h508 = ResourceDescriptorHeap[min(v504, NULL_SLOT)];
            bool v509 = 0.0 < v309;
            float v690;
            float v691;
            float v692;
            float v1172;
            if (v509) {
                float4 v513 = float4(asfloat(h62.Load4((v59 + 480u))));
                float v516 = 1.0 / v261;
                float v518 = v86 - v513.z;
                float v527 = mad(v269, select(((v518 == 0.0) | (v516 == 0.0)), 0.0, (v518 * v516)), -0.5);
                float v528 = mad(v270, mad((-(v85 - v513.w)), (1.0 / v262), 1.0), -0.5);
                float v529 = frac(v527);
                float v531 = select((v529 >= 1.0), asfloat(0x3f7fffffu), v529);
                float v532 = frac(v528);
                float v534 = select((v532 >= 1.0), asfloat(0x3f7fffffu), v532);
                float v535 = floor(v527);
                float v536 = floor(v528);
                float v537 = 1.0 - v531;
                float v538 = 1.0 - v534;
                float v539 = v531 * v531;
                float v540 = v534 * v534;
                float v542 = v537 * v537;
                float v543 = v538 * v538;
                float v548 = select(((v539 == 0.0) | (v531 == 0.0)), 0.0, (v539 * v531));
                float v554 = select(((v540 == 0.0) | (v534 == 0.0)), 0.0, (v540 * v534));
                float v566 = mad(3.0, v548, mad(-6.0, v539, 4.0));
                float v568 = mad(3.0, v554, mad(-6.0, v540, 4.0));
                float v569 = mad(asfloat(0xbe2aaaabu), select(((v542 == 0.0) | (v537 == 0.0)), 0.0, (v542 * v537)), 1.0);
                float v570 = mad(asfloat(0xbe2aaaabu), select(((v543 == 0.0) | (v538 == 0.0)), 0.0, (v543 * v538)), 1.0);
                float v578 = mad(asfloat(0xbe2aaaabu), v566, v569);
                float v579 = mad(v542, v537, v566);
                float v580 = mad(asfloat(0xbe2aaaabu), v568, v570);
                float v581 = mad(v543, v538, v568);
                float v583 = 1.0 / v269;
                float v586 = select((v579 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v579));
                float v592 = select((v581 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v581));
                float v599 = mad(select((v554 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v554)), (1.0 / v580), (1.5 + v536));
                float v600 = 1.0 / v270;
                float v601 = mad(select((v566 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v566)), (1.0 / v586), (-0.5 + v535));
                float v603 = mad(select((v568 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v568)), (1.0 / v592), (-0.5 + v536));
                bool v606 = v583 == 0.0;
                float v608 = select(((v601 == 0.0) | v606), 0.0, (v601 * v583));
                bool v611 = v600 == 0.0;
                float v613 = select(((v599 == 0.0) | v611), 0.0, (v599 * v600));
                float v617 = select(((v603 == 0.0) | v611), 0.0, (v603 * v600));
                float v618 = mad(select((v548 == 0.0), 0.0, (asfloat(0x3e2aaaabu) * v548)), (1.0 / v578), (1.5 + v535));
                float4 v619 = h508.SampleLevel(s2, float2(v608,v617), 0.0);
                float v620 = v619.y;
                float v621 = v619.z;
                float v622 = v619.w;
                float v626 = select(((v618 == 0.0) | v606), 0.0, (v618 * v583));
                float4 v627 = h508.SampleLevel(s2, float2(v608,v613), 0.0);
                float v628 = v627.y;
                float v629 = v627.z;
                float v630 = v627.w;
                float4 v631 = h508.SampleLevel(s2, float2(v626,v617), 0.0);
                float4 v635 = h508.SampleLevel(s2, float2(v626,v613), 0.0);
                bool v641 = v586 == 0.0;
                float v664 = mad(v631.y, v578, select(((v620 == 0.0) | v641), 0.0, (v620 * v586)));
                float v665 = mad(v631.z, v578, select(((v621 == 0.0) | v641), 0.0, (v621 * v586)));
                float v666 = mad(v631.w, v578, select(((v622 == 0.0) | v641), 0.0, (v622 * v586)));
                bool v671 = v592 == 0.0;
                float v673 = select(((v664 == 0.0) | v671), 0.0, (v664 * v592));
                float v677 = select(((v665 == 0.0) | v671), 0.0, (v665 * v592));
                float v682 = select(((v666 == 0.0) | v671), 0.0, (v666 * v592));
                float v1120 = mad(v631.x, v578, select(((v619.x == 0.0) | v641), 0.0, (v619.x * v586)));
                float v1157 = mad(v635.x, v578, select(((v627.x == 0.0) | v641), 0.0, (v627.x * v586)));
                v1172 = mad((mad(v1157, v580, select(((v1120 == 0.0) | v671), 0.0, (v1120 * v592)))), v309, v972);
                v690 = (mad((mad((mad(v635.y, v578, select(((v628 == 0.0) | v641), 0.0, (v628 * v586)))), v580, v673)), v309, v500));
                v691 = (mad((mad((mad(v635.z, v578, select(((v629 == 0.0) | v641), 0.0, (v629 * v586)))), v580, v677)), v309, v501));
                v692 = (mad((mad((mad(v635.w, v578, select(((v630 == 0.0) | v641), 0.0, (v630 * v586)))), v580, v682)), v309, v502));
            } else {
                v690 = v500;
                v691 = v501;
                v692 = v502;
                v1172 = v972;
            }
            float v693 = mad(v690, 2.0, -1.0);
            float4 v695 = float4(asfloat(h62.Load4((v59 + 480u))));
            float v697 = v695.z;
            float v698 = v695.w;
            float v699 = mad(v692, 2.0, -1.0);
            bool v703 = v691 == 0.0;
            uint v706 = uint((select(v703, 0.0, (255.0 * v691))));
            uint v708 = v706 >> 6u;
            float v709 = asfloat(0xbe20a0a1u) + sqrt(mad(v699, v699, (v693 * v693)));
            bool v710 = 3u == v708;
            float v714 = saturate(select((v709 == 0.0), 0.0, (asfloat(0x3f97d05fu) * v709)));
            float v715 = select((v695.y == 0.0), 1.0, 0.0);
            bool v717 = v715 == 0.0;
            float v720 = select((v717 | (v714 == 0.0)), 0.0, (v715 * v714));
            uint v721 = asuint(v720);
            float4 v733 = float4(asfloat(h62.Load4((v59 + 560u))));
            float v734 = v733.x;
            float v735 = v733.y;
            float v736 = v733.z;
            float v737 = v733.w;
            float v742 = frac(select(v703, 0.0, select(v710, (7.96875 * v691), (3.984375 * v691))));
            bool v745 = 0u == (select(v710, ubfe(1u, 5u, v706), select(((0u == v708) & (!v710)), 1u, 0u)));
            float v746 = select(v710, v737, select((2u == v708), v736, select((1u == v708), v735, v734)));
            float v747 = mad(select((v742 >= 1.0), asfloat(0x3f7fffffu), v742), 60.0, -5.0);
            float v755;
            if (v745) {
                float4 v751 = float4(asfloat(h62.Load3((v59 + 528u))), 0);
                v755 = v751.z + v747;
            } else {
                v755 = v747;
            }
            float v760 = select(((v755 == 0.0) | (v746 == 0.0)), 0.0, (v755 * v746));
            bool v761 = asfloat(0x424e995eu) >= v760;
            uint v762 = select(v761, v721, 0u);
            float v763 = select(v761, v720, 0.0);
            float v2107;
            if (0.0 < v763) {
                float v1170 = v691;
                float v1171 = v692;
                float v1173 = v690;
                float v1174 = mad(v1173, 2.0, -1.0);
                float v1175 = mad(v1171, 2.0, -1.0);
                bool v1179 = v1170 == 0.0;
                uint v1182 = uint((select(v1179, 0.0, (255.0 * v1170))));
                float v1183 = asfloat(0xbe20a0a1u) + sqrt(mad(v1175, v1175, (v1174 * v1174)));
                uint v1184 = v1182 >> 6u;
                float v1188 = saturate(select((v1183 == 0.0), 0.0, (asfloat(0x3f97d05fu) * v1183)));
                bool v1189 = 3u == v1184;
                uint v1203 = select(v1189, ubfe(1u, 5u, v1182), select(((0u == v1184) & (!v1189)), 1u, 0u));
                bool v1204 = 1u == v1184;
                float v1205 = frac(select(v1179, 0.0, select(v1189, (7.96875 * v1170), (3.984375 * v1170))));
                float4 v1209 = float4(asfloat(h62.Load3((v59 + 528u))), 0);
                bool v1212 = 2u == v1184;
                float v1214 = mad(select((v1205 >= 1.0), asfloat(0x3f7fffffu), v1205), 60.0, -5.0);
                float4 v1216 = float4(asfloat(h62.Load4((v59 + 544u))));
                float v1223 = select(v1189, v737, select(v1212, v736, select(v1204, v735, v734)));
                uint v1224 = ubfe(8u, (v1184 << 3u), asuint(v1209.y));
                bool v1226 = 0u == v1203;
                float v1228 = select(v1189, v1216.w, select(v1212, v1216.z, select(v1204, v1216.y, v1216.x)));
                float v1231 = select(v1226, (v1209.z + v1214), v1214);
                bool v1234 = v1223 == 0.0;
                float v1236 = select(((v1231 == 0.0) | v1234), 0.0, (v1231 * v1223));
                float v1238 = select((asfloat(0x424e995eu) >= v1236), select((v717 | (v1188 == 0.0)), 0.0, (v715 * v1188)), 0.0);
                float v2074;
                float v2075;
                if (0.0 < v1238) {
                    bool v1243 = v1172 == 0.0;
                    float v1244 = select(v1243, 0.0, (asfloat(0x40a3d70au) * v1172));
                    float v1246 = select(v1243, 0.0, (asfloat(0x43e56042u) * v1172));
                    float v1247 = floor(v1244);
                    float v1248 = floor(v1246);
                    float v1249 = frac(v1244);
                    float v1251 = select((v1249 >= 1.0), asfloat(0x3f7fffffu), v1249);
                    float v1252 = frac(v1246);
                    float v1254 = select((v1252 >= 1.0), asfloat(0x3f7fffffu), v1252);
                    float v1255 = 1.0 + v1247;
                    float v1256 = 1.0 + v1248;
                    float v1263 = mad(-2.0, v1251, 3.0);
                    float v1270 = frac(select((v1247 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1247)));
                    float v1272 = select((v1270 >= 1.0), asfloat(0x3f7fffffu), v1270);
                    float v1273 = frac(select((v1248 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1248)));
                    float v1275 = select((v1273 >= 1.0), asfloat(0x3f7fffffu), v1273);
                    float v1276 = frac(select((v1255 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1255)));
                    float v1278 = select((v1276 >= 1.0), asfloat(0x3f7fffffu), v1276);
                    float v1279 = frac(select((v1256 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1256)));
                    float v1281 = select((v1279 >= 1.0), asfloat(0x3f7fffffu), v1279);
                    float v1282 = asfloat(0x4215c28fu) + v1272;
                    float v1283 = asfloat(0x4215c28fu) + v1275;
                    float v1284 = asfloat(0x4215c28fu) + v1278;
                    float v1289 = select(((v1282 == 0.0) | (v1272 == 0.0)), 0.0, (v1282 * v1272));
                    float v1290 = asfloat(0x4215c28fu) + v1281;
                    float v1295 = select(((v1283 == 0.0) | (v1275 == 0.0)), 0.0, (v1283 * v1275));
                    float v1300 = select(((v1284 == 0.0) | (v1278 == 0.0)), 0.0, (v1284 * v1278));
                    float v1301 = v1251 * v1251;
                    float v1307 = select(((v1290 == 0.0) | (v1281 == 0.0)), 0.0, (v1290 * v1281));
                    float v1319 = v1254 * v1254;
                    float v1320 = frac(mad(v1289, v1289, (v1289 * v1289)));
                    float v1322 = select((v1320 >= 1.0), asfloat(0x3f7fffffu), v1320);
                    float v1324 = mad(v1254, -2.0, 3.0);
                    float v1325 = frac(mad(v1300, v1300, (v1300 * v1300)));
                    float v1328 = frac(mad(v1295, v1295, (v1295 * v1295)));
                    float v1330 = select((v1328 >= 1.0), asfloat(0x3f7fffffu), v1328);
                    float v1332 = select(v1243, 0.0, (512.0 * v1172));
                    float v1333 = frac(mad(v1307, v1307, (v1307 * v1307)));
                    float v1341 = select((v1325 >= 1.0), asfloat(0x3f7fffffu), v1325) - v1322;
                    float v1342 = select((v1333 >= 1.0), asfloat(0x3f7fffffu), v1333) - v1330;
                    float v1347 = select((v1236 == 0.0), 0.0, (asfloat(0x3dcccccdu) * v1236));
                    float v1348 = mad(-2.0, (mad(select(((v1301 == 0.0) | (v1263 == 0.0)), 0.0, (v1301 * v1263)), v1341, v1322)), v1228);
                    bool v1349 = 1.0 > v1347;
                    float v1350 = mad(asfloat(0xbd4ccccdu), (mad(select(((v1319 == 0.0) | (v1324 == 0.0)), 0.0, (v1319 * v1324)), v1342, v1330)), v1348);
                    float v1351 = frac(v1350);
                    float v1353 = select((v1351 >= 1.0), asfloat(0x3f7fffffu), v1351);
                    bool v1354 = 1.0 <= v1347;
                    float v1355 = mad(asfloat(0x3e19999au), v1236, -0.5);
                    float v1357 = log2(select(v1354, v1355, v1347));
                    bool v1365 = 0u != v1203;
                    uint v1366 = firstbitlow(v1224);
                    uint v1367 = uint((floor(v1350)));
                    uint v1369 = 1u & v1367;
                    uint v1370 = uint(((floor(((select(v1354, (exp2(select((v1357 == 0.0), 0.0, (asfloat(0x3f2aaaabu) * v1357)))), v1347)) + v1353)))));
                    uint v1373 = (4294967294u & (v1369 + v1370)) - v1369;
                    uint v1374 = v1373 + v1367;
                    float v1377 = float(v1373) - v1353;
                    float v1378 = float((2047u & v1374));
                    float v1382 = frac(select((v1378 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1378)));
                    float v1384 = select((v1382 >= 1.0), asfloat(0x3f7fffffu), v1382);
                    float v1385 = asfloat(0x4215c28fu) + v1384;
                    float v1390 = select(((v1385 == 0.0) | (v1384 == 0.0)), 0.0, (v1385 * v1384));
                    float v1393 = frac(mad(v1390, v1390, (v1390 * v1390)));
                    float v1395 = select((v1393 >= 1.0), asfloat(0x3f7fffffu), v1393);
                    uint v1399 = uint((select((v1395 == 0.0), 0.0, (4.0 * v1395))));
                    float v1404 = select(v1189, 0.5, select(v1365, 2.5, 4.5));
                    uint v1406 = select((0u == ((1u << (v1399 & 31u)) & v1224)), v1366, v1399);
                    float v1413 = floor(v1332);
                    float v1414 = frac(v1332);
                    float v1416 = select((v1414 >= 1.0), asfloat(0x3f7fffffu), v1414);
                    float v1417 = mad(-0.125, (select((2u != v1406), v1404, 6.5) + select((0.5 < v1395), 1.0, 0.0)), 1.0);
                    float v1418 = 1.0 + v1413;
                    uint v1423 = table_lists.Load((v36 + 24u));
                    Texture2D<float4> h1427 = ResourceDescriptorHeap[min(v1423, NULL_SLOT)];
                    float4 v1430 = h1427.SampleLevel(s3, float2(mad(2.0, v1172, v1395),v1417), 0.0);
                    float v1432 = v1430.w;
                    float v1436 = frac(select((v1413 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1413)));
                    float v1438 = select((v1436 >= 1.0), asfloat(0x3f7fffffu), v1436);
                    float v1439 = frac(select((v1418 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1418)));
                    float v1441 = select((v1439 >= 1.0), asfloat(0x3f7fffffu), v1439);
                    float v1442 = asfloat(0x4215c28fu) + v1438;
                    float v1443 = asfloat(0x4215c28fu) + v1441;
                    float v1448 = select(((v1442 == 0.0) | (v1438 == 0.0)), 0.0, (v1442 * v1438));
                    float v1453 = select(((v1443 == 0.0) | (v1441 == 0.0)), 0.0, (v1443 * v1441));
                    float v1457 = mad(-2.0, v1416, 3.0);
                    float v1458 = v1416 * v1416;
                    float v1460 = frac(mad(v1448, v1448, (v1448 * v1448)));
                    float v1462 = select((v1460 >= 1.0), asfloat(0x3f7fffffu), v1460);
                    float v1468 = frac(mad(v1453, v1453, (v1453 * v1453)));
                    float v1471 = select((v1468 >= 1.0), asfloat(0x3f7fffffu), v1468) - v1462;
                    float v1473 = mad(select(((v1458 == 0.0) | (v1457 == 0.0)), 0.0, (v1458 * v1457)), v1471, v1462);
                    float v1474 = mad(saturate(v1377), 0.5, 0.5);
                    float v1475 = v1172 + v1172;
                    float v1478 = select((v1473 == 0.0), 0.0, (asfloat(0x3d4ccccdu) * v1473));
                    float v1479 = mad(asfloat(0x3d4ccccdu), v1473, v1430.x);
                    float v1480 = mad(v1479, v1474, v1377);
                    float v1485 = select(((v1479 == 0.0) | (v1474 == 0.0)), 0.0, (v1479 * v1474));
                    float v1486 = max(0.0, v1480);
                    float v1487 = 1.0 + v1486;
                    float v1489 = log2(v1487);
                    float v1495 = mad(asfloat(0x3f2aaaabu), (-1.0 + exp2(select((v1489 == 0.0), 0.0, (1.5 * v1489)))), 1.0);
                    float v1498 = log2(v1486);
                    float v1504 = mad(asfloat(0x3f2aaaabu), (-1.0 + exp2(select((v1498 == 0.0), 0.0, (1.5 * v1498)))), 1.0);
                    float v1505 = select((1.0 <= v1486), v1504, v1486);
                    float v1506 = 1.0 - v1432;
                    float v1507 = select(v1226, v1473, v1506);
                    float v1510 = v1507 * v1507;
                    float v1514 = mad(select((v1510 == 0.0), 0.0, (asfloat(0x3e99999au) * v1510)), saturate((1.0 - v1505)), v1505);
                    float v1515 = select(v1226, v1505, v1514);
                    float v1518 = saturate((-v1480));
                    float4 v1521 = float4(asfloat(h62.Load4((v59 + 592u))));
                    float v1522 = v1521.x;
                    float v1523 = v1521.y;
                    float v1524 = v1521.z;
                    float v1525 = v1521.w;
                    float4 v1527 = float4(asfloat(h62.Load4((v59 + 608u))));
                    float v1528 = v1527.x;
                    float v1529 = v1527.y;
                    float v1530 = v1527.z;
                    float v1531 = v1527.w;
                    float v1532 = 1.0 / (1.0 - v1485);
                    float v1538 = select(((v1518 == 0.0) | (v1532 == 0.0)), 0.0, (v1518 * v1532));
                    float v1544 = v1347 - v1515;
                    float v1545 = (asfloat(0x404a8efcu) - float(v1374)) + (mad(v1485, (-mad((-v1538), v1538, 1.0)), v1350));
                    float v1546 = 1.0 / (select((1.0 <= v1487), v1495, v1487) - v1515);
                    float v1547 = float(int(v1406));
                    float v1550 = select((v1545 == 0.0), 0.0, (asfloat(0x3e75dc15u) * v1545));
                    uint v1551 = uint(int(v1547));
                    float v1552 = saturate(v1550);
                    float v1557 = select(((v1544 == 0.0) | (v1546 == 0.0)), 0.0, (v1544 * v1546));
                    bool v1560 = (v1550 < v1552) | (v1550 > v1552);
                    float v1561 = select(v1560, 0.0, v1432);
                    float v1587;
                    if (v1560) {
                        v1587 = v1561;
                    } else {
                        float v1569 = v1550 - (select((3u == v1551), v1531, select((2u == v1551), v1530, select((1u == v1551), v1529, v1528))));
                        float v1574 = mad((saturate(select((v1569 == 0.0), 0.0, (asfloat(0x42055556u) * v1569)))), v1506, v1432);
                        float v1575 = saturate(v1557);
                        v1587 = (select(((v1557 < v1575) | (v1557 > v1575)), 0.0, select(((v1574 == 0.0) | (v1238 == 0.0)), 0.0, (v1574 * v1238))));
                    }
                    bool v1588 = 1u == v1551;
                    float4 v1590 = float4(asfloat(h62.Load4((v59 + 624u))));
                    float v1591 = v1590.x;
                    float v1592 = v1590.y;
                    float v1593 = v1590.z;
                    float v1594 = v1590.w;
                    bool v1595 = 2u == v1551;
                    bool v1596 = 3u == v1551;
                    float v1600 = saturate((v1545 + v1545));
                    float v1601 = 1.0 - v1557;
                    float v1608 = select(((v1600 == 0.0) | (v1587 == 0.0)), 0.0, (v1600 * v1587));
                    float v1611 = select(v1596, v1531, select(v1595, v1530, select(v1588, v1529, v1528)));
                    float v1612 = select(v1596, v1525, select(v1595, v1524, select(v1588, v1523, v1522)));
                    float v1614 = v1550 - v1612;
                    float v1615 = 1.0 / (v1611 - v1612);
                    uint v1616 = asuint(v1615);
                    float v1621 = select(v1596, v1594, select(v1595, v1593, select(v1588, v1592, v1591)));
                    float v1623 = asfloat(select(isinf(v1615), (2147483647u & v1616), v1616));
                    float v1630 = asfloat(0x3c75c28fu) + v1621;
                    float v1632 = v1550 - v1611;
                    float v1633 = 1.0 / (v1630 - v1611);
                    uint v1634 = asuint(v1633);
                    float v1639 = -asfloat(select(isinf(v1633), (2147483647u & v1634), v1634));
                    float v1648 = 1.0 / (asfloat(0x3f7c28f6u) - v1621);
                    uint v1649 = asuint(v1648);
                    float v1653 = v1550 - v1630;
                    float v1655 = asfloat(select(isinf(v1648), (2147483647u & v1649), v1649));
                    bool v1658 = v1653 == 0.0;
                    float v1662 = -v1655;
                    float v1668 = saturate((select(((v1662 == 0.0) | v1658), 0.0, (v1662 * v1653)) + 1.0));
                    float v1674 = select(v1226, min(v1550, v1630), v1550);
                    float v1678 = select((v1674 == 0.0), 0.0, (asfloat(0x3e4ccccdu) * v1674));
                    float v1679 = mad(mad((-v1601), v1601, 1.0), 0.984375, 0.01171875);
                    float v1680 = max(v1678, mad(v1674, asfloat(0x3f99999au), asfloat(0xbe4ccccdu)));
                    uint v1682 = table_lists.Load((v36 + 32u));
                    Texture2DArray<float4> h1686 = ResourceDescriptorHeap[min(v1682, NULL_SLOT)];
                    float4 v1687 = h1686.SampleLevel(s2, float3(v1680,v1679,v1547), 0.0);
                    uint v1691 = table_lists.Load((v36 + 44u));
                    Texture2DArray<float4> h1695 = ResourceDescriptorHeap[min(v1691, NULL_SLOT)];
                    float4 v1696 = h1695.SampleLevel(s2, float3(v1680,v1679,v1547), 0.0);
                    float v1697 = v1696.w;
                    float v1698 = mad(-0.5, (saturate(select(((v1623 == 0.0) | (v1614 == 0.0)), 0.0, (v1623 * v1614)))), asfloat(0x3f4ccccdu));
                    float v1699 = mad(asfloat(0x3dccccceu), (saturate(select(((v1655 == 0.0) | v1658), 0.0, (v1655 * v1653)))), asfloat(0x3e4ccccdu));
                    float v1703 = select(((v1699 == 0.0) | v1234), 0.0, (v1699 * v1223));
                    float v1705 = mad((-v1699), v1223, v1698);
                    float v1707 = 1.0 / (mad(v1705, (saturate((select(((v1639 == 0.0) | (v1632 == 0.0)), 0.0, (v1639 * v1632)) + 1.0))), v1703));
                    uint v1708 = asuint(v1707);
                    float v1709 = saturate(v1601);
                    float v1713 = 1.0 - v1687.w;
                    float v1714 = select(v1226, select(((v1668 == 0.0) | (v1608 == 0.0)), 0.0, (v1668 * v1608)), v1608);
                    bool v1717 = v1714 == 0.0;
                    float v1719 = select(((v1697 == 0.0) | v1717), 0.0, (v1697 * v1714));
                    float v1721 = -asfloat(select(isinf(v1707), (2147483647u & v1708), v1708));
                    float v1728 = saturate((select(((v1721 == 0.0) | (v1713 == 0.0)), 0.0, (v1721 * v1713)) + 1.0));
                    float v1729 = select(v1365, 1.0, 0.0);
                    float v1730 = select(v1189, asfloat(0x3e19999au), asfloat(0x3d4ccccdu));
                    float v1735 = select(((v1729 == 0.0) | (v1730 == 0.0)), 0.0, (v1729 * v1730));
                    bool v1739 = v1735 == 0.0;
                    float v1741 = select((v1739 | v1717), 0.0, (v1735 * v1714));
                    float v1746 = select(((v1741 == 0.0) | (v1728 == 0.0)), 0.0, (v1741 * v1728));
                    float v1752 = -select(((v1746 == 0.0) | (v1709 == 0.0)), 0.0, (v1746 * v1709));
                    float v1753 = mad(select(v1717, 0.0, (asfloat(0x3fd9999au) * v1714)), v1687.z, v1752);
                    float v1754 = 1.0 / v1223;
                    bool v1757 = v1754 == 0.0;
                    float v1760 = mad(v1746, v1709, select(((v1753 == 0.0) | v1757), 0.0, (v1753 * v1754)));
                    float v1762 = log2(select(v1349, v1347, v1355));
                    uint v1769 = 1u + v1369;
                    uint v1771 = uint(((floor(((select(v1349, v1347, (exp2(select((v1762 == 0.0), 0.0, (asfloat(0x3f2aaaabu) * v1762)))))) + v1353)))));
                    uint v1774 = (4294967294u & (v1769 + v1771)) - v1769;
                    uint v1775 = v1774 + v1367;
                    float v1777 = float((2047u & v1775));
                    float v1781 = frac(select((v1777 == 0.0), 0.0, (asfloat(0x40490fdbu) * v1777)));
                    float v1783 = select((v1781 >= 1.0), asfloat(0x3f7fffffu), v1781);
                    float v1784 = asfloat(0x4215c28fu) + v1783;
                    float v1789 = select(((v1784 == 0.0) | (v1783 == 0.0)), 0.0, (v1784 * v1783));
                    float v1792 = frac(mad(v1789, v1789, (v1789 * v1789)));
                    float v1794 = select((v1792 >= 1.0), asfloat(0x3f7fffffu), v1792);
                    uint v1798 = uint((select((v1794 == 0.0), 0.0, (4.0 * v1794))));
                    uint v1803 = select((0u == ((1u << (v1798 & 31u)) & v1224)), v1366, v1798);
                    float v1810 = mad(-0.125, (select((2u != v1803), v1404, 6.5) + select((0.5 < v1794), 1.0, 0.0)), 1.0);
                    float4 v1811 = h1427.SampleLevel(s3, float2((v1794 + v1475),v1810), 0.0);
                    float v1813 = v1811.w;
                    float v1815 = float(v1774) - v1353;
                    float v1817 = mad(saturate(v1815), 0.5, 0.5);
                    float v1818 = v1478 + v1811.x;
                    float v1819 = mad(v1818, v1817, v1815);
                    float v1824 = select(((v1818 == 0.0) | (v1817 == 0.0)), 0.0, (v1818 * v1817));
                    float v1825 = max(0.0, v1819);
                    float v1826 = 1.0 + v1825;
                    float v1828 = log2(v1826);
                    float v1834 = mad(asfloat(0x3f2aaaabu), (-1.0 + exp2(select((v1828 == 0.0), 0.0, (1.5 * v1828)))), 1.0);
                    float v1837 = log2(v1825);
                    float v1843 = mad(asfloat(0x3f2aaaabu), (-1.0 + exp2(select((v1837 == 0.0), 0.0, (1.5 * v1837)))), 1.0);
                    float v1844 = select((1.0 <= v1825), v1843, v1825);
                    float v1845 = 1.0 - v1813;
                    float v1846 = select(v1226, v1478, v1845);
                    float v1849 = v1846 * v1846;
                    float v1853 = mad(select((v1849 == 0.0), 0.0, (asfloat(0x3e99999au) * v1849)), saturate((1.0 - v1844)), v1844);
                    float v1854 = select(v1226, v1844, v1853);
                    float v1857 = saturate((-v1819));
                    float v1859 = v1347 - v1854;
                    float v1860 = float(int(v1803));
                    float v1861 = 1.0 / (1.0 - v1824);
                    float v1866 = select(((v1857 == 0.0) | (v1861 == 0.0)), 0.0, (v1857 * v1861));
                    float v1873 = 1.0 / (select((1.0 <= v1826), v1834, v1826) - v1854);
                    float v1874 = (asfloat(0x404a8efcu) - float(v1775)) + (mad((-mad((-v1866), v1866, 1.0)), v1824, v1350));
                    float v1877 = select((v1874 == 0.0), 0.0, (asfloat(0x3e75dc15u) * v1874));
                    float v1882 = select(((v1859 == 0.0) | (v1873 == 0.0)), 0.0, (v1859 * v1873));
                    uint v1883 = uint(int(v1860));
                    float v1884 = saturate(v1877);
                    bool v1887 = (v1877 < v1884) | (v1877 > v1884);
                    float v1888 = select(v1887, 0.0, v1238);
                    float v1914;
                    if (v1887) {
                        v1914 = v1888;
                    } else {
                        float v1896 = v1877 - (select((3u == v1883), v1531, select((2u == v1883), v1530, select((1u == v1883), v1529, v1528))));
                        float v1901 = mad((saturate(select((v1896 == 0.0), 0.0, (asfloat(0x42055556u) * v1896)))), v1845, v1813);
                        float v1902 = saturate(v1882);
                        v1914 = (select(((v1882 < v1902) | (v1882 > v1902)), 0.0, select(((v1901 == 0.0) | (v1888 == 0.0)), 0.0, (v1901 * v1888))));
                    }
                    bool v1915 = 1u == v1883;
                    bool v1916 = 2u == v1883;
                    bool v1917 = 3u == v1883;
                    float v1918 = 1.0 - v1882;
                    float v1925 = saturate((v1874 + v1874));
                    float v1926 = saturate(v1918);
                    float v1928 = select(v1917, v1594, select(v1916, v1593, select(v1915, v1592, v1591)));
                    float v1933 = select(((v1925 == 0.0) | (v1914 == 0.0)), 0.0, (v1925 * v1914));
                    float v1934 = select(v1917, v1531, select(v1916, v1530, select(v1915, v1529, v1528)));
                    float v1935 = asfloat(0x3c75c28fu) + v1928;
                    float v1938 = 1.0 / (asfloat(0x3f7c28f6u) - v1928);
                    uint v1939 = asuint(v1938);
                    float v1941 = v1877 - v1935;
                    float v1942 = 1.0 / (v1935 - v1934);
                    uint v1943 = asuint(v1942);
                    float v1944 = select(v1226, min(v1877, v1935), v1877);
                    float v1948 = select((v1944 == 0.0), 0.0, (asfloat(0x3e4ccccdu) * v1944));
                    float v1950 = mad(mad((-v1918), v1918, 1.0), 0.984375, 0.01171875);
                    float v1951 = max(v1948, mad(v1944, asfloat(0x3f99999au), asfloat(0xbe4ccccdu)));
                    float4 v1952 = h1686.SampleLevel(s2, float3(v1951,v1950,v1860), 0.0);
                    float4 v1955 = h1695.SampleLevel(s2, float3(v1951,v1950,v1860), 0.0);
                    float v1961 = select(v1917, v1525, select(v1916, v1524, select(v1915, v1523, v1522)));
                    float v1962 = asfloat(select(isinf(v1938), (2147483647u & v1939), v1939));
                    float v1963 = -v1962;
                    bool v1966 = v1941 == 0.0;
                    float v1970 = saturate((select(((v1963 == 0.0) | v1966), 0.0, (v1963 * v1941)) + 1.0));
                    float v1972 = v1877 - v1961;
                    float v1973 = v1877 - v1934;
                    float v1979 = 1.0 / (v1934 - v1961);
                    uint v1980 = asuint(v1979);
                    float v1988 = asfloat(select(isinf(v1979), (2147483647u & v1980), v1980));
                    float v2001 = mad(-0.5, (saturate(select(((v1988 == 0.0) | (v1972 == 0.0)), 0.0, (v1988 * v1972)))), asfloat(0x3f4ccccdu));
                    float v2002 = mad(asfloat(0x3dccccceu), (saturate(select(((v1962 == 0.0) | v1966), 0.0, (v1962 * v1941)))), asfloat(0x3e4ccccdu));
                    float v2004 = -asfloat(select(isinf(v1942), (2147483647u & v1943), v1943));
                    float v2013 = mad((-v2002), v1223, v2001);
                    float v2017 = select(((v2002 == 0.0) | v1234), 0.0, (v2002 * v1223));
                    float v2019 = 1.0 / (mad(v2013, (saturate((select(((v2004 == 0.0) | (v1973 == 0.0)), 0.0, (v2004 * v1973)) + 1.0))), v2017));
                    uint v2020 = asuint(v2019);
                    float v2025 = 1.0 - v1952.w;
                    float v2026 = select(v1226, select(((v1970 == 0.0) | (v1933 == 0.0)), 0.0, (v1970 * v1933)), v1933);
                    bool v2028 = v2026 == 0.0;
                    float v2030 = select((v1739 | v2028), 0.0, (v1735 * v2026));
                    float v2032 = -asfloat(select(isinf(v2019), (2147483647u & v2020), v2020));
                    float v2039 = saturate((select(((v2032 == 0.0) | (v2025 == 0.0)), 0.0, (v2032 * v2025)) + 1.0));
                    float v2044 = select(((v2030 == 0.0) | (v2039 == 0.0)), 0.0, (v2030 * v2039));
                    float v2055 = -select(((v2044 == 0.0) | (v1926 == 0.0)), 0.0, (v2044 * v1926));
                    float v2056 = mad(select(v2028, 0.0, (asfloat(0x3fd9999au) * v2026)), v1952.z, v2055);
                    float v2061 = select((v1550 > v1621), mad((-v1955.w), v2026, 1.0), 1.0);
                    float v2067 = mad(v2044, v1926, select(((v2056 == 0.0) | v1757), 0.0, (v2056 * v1754)));
                    v2074 = (mad(select((v1877 > v1928), (1.0 - v1719), 1.0), v2067, select(((v2061 == 0.0) | (v1760 == 0.0)), 0.0, (v2061 * v1760))));
                    v2075 = max(max(v1728, v2039), select((10.0 < v1236), 1.0, 0.0));
                } else {
                    v2074 = 0.0;
                    v2075 = 0.0;
                }
                float v2104;
                if (v745) {
                    v2104 = 0.0;
                } else {
                    float v2077 = -5.0 + v760;
                    float v2081 = asfloat(0xc447fe14u) + v312;
                    float v2087 = saturate((select(((-v2077) == 0.0), 0.0, (asfloat(0xbe124925u) * v2077)) + 1.0));
                    float v2088 = mad(asfloat(0x3e052000u), saturate((-9.0 + v760)), (asfloat(0xc4480666u) + v312));
                    float v2096 = min(0.0, (mad(mad(mad((-v2087), v2087, 1.0), (v316 - v2081), (v2081 - v2088)), v2075, (v2088 - v316))));
                    v2104 = select(((v2096 == 0.0) | (v763 == 0.0)), 0.0, (v2096 * v763));
                }
                v2107 = v2104 + v2074;
            } else {
                v2107 = 0.0;
            }
            float4 v2284 = float4(asfloat(h25.Load3((v22 + 16u))), 0);
            float v2287 = v2284.y;
            uint v2289 = asuint(v2284.z);
            float4 v2290 = h230.GatherBlue(s2, float2(v221,v226));
            float v2291 = v2290.x;
            float v2294 = v2290.w;
            float4 v2296 = float4(asfloat(h25.Load3((v22 + 32u))), 0);
            float v2299 = v2296.y;
            uint v2301 = asuint(v2296.z);
            float v2302 = saturate(v317);
            float4 v2304 = float4(asfloat(h62.Load4((v59 + 32u))));
            float4 v2308 = float4(asfloat(h62.Load3((v59 + 48u))), 0);
            float v2309 = v2308.x;
            float v2311 = v2308.z;
            float4 v2313 = float4(asfloat(h25.Load2((v22 + 64u))), 0, 0);
            uint v2317 = asuint(v2313.y);
            float4 v2319 = float4(asfloat(h62.Load3((v59 + 16u))), 0);
            float v2320 = v2319.x;
            float v2321 = v2319.y;
            float v2322 = v2319.z;
            uint v2327 = uint(int(select((v2302 == 0.0), 0.0, (15.0 * v2302))));
            float v2331 = float(asuint(v2284.x));
            uint v2332 = 5u + v2327;
            float v2338 = mad(v2308.y, (v257 - v258), v258);
            float v2351 = 1.0 / select(((v2287 == 0.0) | (v2331 == 0.0)), 0.0, (v2287 * v2331));
            float v2352 = mad(v2338, -0.5, 1.0);
            float v2356 = saturate((mad(15.0, v317, (-float(int(v2327))))));
            uint v2357 = v2332 << 4u;
            float v2360 = asfloat(h62.Load(min((v59 + v2357), 2147483584u)));
            float v2361 = v2360;
            float v2365 = asfloat(h62.Load(min((v59 + (v2357 + 4u)), 2147483584u)));
            float v2366 = v2365;
            uint v2367 = (v2332 + uint((int(15u) > int(v2327)))) << 4u;
            float v2370 = asfloat(h62.Load(min((v59 + v2367), 2147483584u)));
            float v2375 = asfloat(h62.Load(min((v59 + (v2367 + 4u)), 2147483584u)));
            float v2378 = mad(v2311, asfloat(0x3e22f983u), (-(trunc(select((v2311 == 0.0), 0.0, (v2311 * asfloat(0x3e22f983u)))))));
            bool v2380 = v86 == 0.0;
            bool v2381 = v2351 == 0.0;
            float v2383 = select((v2380 | v2381), 0.0, (v86 * v2351));
            float v2386 = (v2378 - round(v2378)) * asfloat(0x40c90fdbu);
            float v2387 = sin(v2386);
            float v2391 = select(((v85 == 0.0) | v2381), 0.0, (v85 * v2351));
            float v2398 = 1.0 - v2338;
            float v2400 = 1.0 / max(asfloat(0x38d1b717u), v2320);
            float v2401 = float(asuint(v2296.x));
            float v2411 = saturate((1.0 - (mad(v319, cos(v2386), (-select(((v318 == 0.0) | (v2387 == 0.0)), 0.0, (v318 * v2387)))))));
            float v2413 = 1.0 / select(((v2299 == 0.0) | (v2401 == 0.0)), 0.0, (v2299 * v2401));
            float v2415 = mad(v2304.z, v2411, v2304.w);
            float v2416 = max(0.0, (((800.0 - v312) + v316) + min(0.0, v2107)));
            float v2417 = 1.0 / max(asfloat(0x38d1b717u), v2321);
            float v2421 = max(min(v2415, v2309), min(max(v2415, v2309), 1.0));
            float v2423 = 1.0 / max(asfloat(0x38d1b717u), v2322);
            float v2429 = frac(((0.5 - v2291) + v2290.y));
            float v2432 = frac(((0.5 - v2294) + v2290.z));
            float v2438 = mad((-0.5 + select((v2432 >= 1.0), asfloat(0x3f7fffffu), v2432)), v214, v2294);
            float v2440 = frac(((mad((-0.5 + select((v2429 >= 1.0), asfloat(0x3f7fffffu), v2429)), v214, (0.5 + v2291))) - v2438));
            float v2445 = mad((-0.5 + select((v2440 >= 1.0), asfloat(0x3f7fffffu), v2440)), v304, v2438);
            float v2447 = mad((v2375 - v2366), v2356, v2366);
            float v2451 = mad((v2370 - v2361), v2356, v2361);
            float v2456 = select(((v2322 == 0.0) | (v2447 == 0.0)), 0.0, (v2322 * v2447));
            float v2457 = floor(select((v2445 == 0.0), 0.0, (-8.0 * v2445)));
            float v2462 = select(((v2321 == 0.0) | (v2451 == 0.0)), 0.0, (v2321 * v2451));
            bool v2465 = v2421 == 0.0;
            float v2467 = select(((v2456 == 0.0) | v2465), 0.0, (v2456 * v2421));
            float v2471 = select(((v2462 == 0.0) | v2465), 0.0, (v2462 * v2421));
            bool v2473 = v2457 == 0.0;
            float v2477 = mad(0.125, v2457, (-trunc(select(v2473, 0.0, (0.125 * v2457)))));
            float v2482 = (v2477 - round(v2477)) * asfloat(0x40c90fdbu);
            float v2483 = cos(v2482);
            float v2484 = mad(asfloat(0xc0c90fdbu), v2445, select(v2473, 0.0, (asfloat(0xbf490fdbu) * v2457)));
            float v2485 = sin(v2482);
            bool v2491 = v2383 == 0.0;
            bool v2492 = v2483 == 0.0;
            bool v2497 = v2485 == 0.0;
            float v2501 = saturate((mad(5.0, (-0.5 + (saturate(select((v2484 == 0.0), 0.0, (asfloat(0x3fa2f983u) * v2484))))), 0.5)));
            float v2502 = v2483 - v2485;
            float v2505 = mad(v2391, v2483, (-select((v2491 | v2497), 0.0, (v2383 * v2485))));
            float v2508 = select((v2502 == 0.0), 0.0, (asfloat(0x3f3504f3u) * v2502));
            float v2509 = v2485 + v2483;
            bool v2511 = v2508 == 0.0;
            float v2516 = select((v2509 == 0.0), 0.0, (asfloat(0x3f3504f3u) * v2509));
            uint v2518 = table_lists.Load((v6 + 52u));
            Texture2D<float4> h2522 = ResourceDescriptorHeap[min(v2518, NULL_SLOT)];
            float4 v2525 = h2522.SampleLevel(s4, float2(mad(v2391, v2485, select((v2491 | v2492), 0.0, (v2383 * v2483))),v2505), 0.0);
            float v2526 = v2525.x;
            float v2527 = v2525.y;
            bool v2529 = v2516 == 0.0;
            float v2534 = mad(v2391, v2508, (-select((v2491 | v2529), 0.0, (v2383 * v2516))));
            float4 v2535 = h2522.SampleLevel(s4, float2(mad(v2391, v2516, select((v2491 | v2511), 0.0, (v2383 * v2508))),v2534), 0.0);
            float v2536 = v2535.x;
            float v2537 = v2535.y;
            float v2544 = max(0.0, (min(v2416, select(((v2467 == 0.0) | (v2398 == 0.0)), 0.0, (v2467 * v2398)))));
            float v2546 = mad((-v2467), v2398, v2416);
            float v2557 = saturate(select(((v2544 == 0.0) | (v2423 == 0.0)), 0.0, (v2544 * v2423)));
            float v2561 = max(min(v2546, 0.0), (min(max(v2546, 0.0), select(((v2471 == 0.0) | (v2352 == 0.0)), 0.0, (v2471 * v2352)))));
            float v2563 = mad((-v2471), v2352, v2546);
            float v2569 = saturate(select(((v2561 == 0.0) | (v2417 == 0.0)), 0.0, (v2561 * v2417)));
            float v2573 = max(min(v2563, 0.0), (min(max(v2563, 0.0), select(((v2320 == 0.0) | (v314 == 0.0)), 0.0, (v2320 * v314)))));
            float v2576 = select((v2569 == 0.0), 0.0, (asfloat(0x3f28f5c3u) * v2569));
            float v2582 = saturate(select(((v2573 == 0.0) | (v2400 == 0.0)), 0.0, (v2573 * v2400)));
            bool v2584 = v2582 == 0.0;
            float v2585 = select(v2584, 0.0, (asfloat(0x3f28f5c3u) * v2582));
            float v2590 = mad(v2483, v2527, select(((v2526 == 0.0) | v2497), 0.0, (v2526 * v2485)));
            float v2596 = mad(v2526, v2483, (-select((v2497 | (v2527 == 0.0)), 0.0, (v2485 * v2527))));
            float v2607 = mad(((mad(v2536, v2508, (-select((v2529 | (v2537 == 0.0)), 0.0, (v2516 * v2537))))) - v2596), v2501, v2596);
            float v2609 = mad(v2585, v2607, v86);
            float v2610 = mad(v2585, (mad(mad(v2508, v2537, mad(v2536, v2516, (-v2590))), v2501, v2590)), v85);
            bool v2613 = v2413 == 0.0;
            float v2615 = select(((v2609 == 0.0) | v2613), 0.0, (v2609 * v2413));
            float v2619 = select(((v2610 == 0.0) | v2613), 0.0, (v2610 * v2413));
            uint v2621 = table_lists.Load((v6 + 24u));
            Texture2D<float4> h2625 = ResourceDescriptorHeap[min(v2621, NULL_SLOT)];
            float4 v2626 = h2625.SampleLevel(s4, float2(v2615,v2619), 0.0);
            float v2629 = mad(v2576, v2626.x, v2609);
            float v2630 = mad(v2576, v2626.y, v2610);
            float v2972;
            if (asuint(v2313.x) == 0u) {
                v2972 = v2107;
            } else {
                float v2689;
                if (select((v2289 != 0u), (!(0.0 < v2582)), true)) {
                    v2689 = 0.0;
                } else {
                    float v2643 = mad(v85, v2485, select((v2492 | v2380), 0.0, (v2483 * v86)));
                    float v2645 = mad(v85, v2483, (-select((v2380 | v2497), 0.0, (v86 * v2485))));
                    float v2653 = select(((v2645 == 0.0) | v2381), 0.0, (v2645 * v2351));
                    uint v2655 = table_lists.Load((v6 + 8u));
                    Texture2D<float4> h2659 = ResourceDescriptorHeap[min(v2655, NULL_SLOT)];
                    float4 v2660 = h2659.SampleLevel(s4, float2(select(((v2643 == 0.0) | v2381), 0.0, (v2643 * v2351)),v2653), 0.0);
                    float v2661 = v2660.x;
                    float v2668 = mad(v85, v2516, select((v2511 | v2380), 0.0, (v2508 * v86)));
                    float v2670 = mad(v85, v2508, (-select((v2380 | v2529), 0.0, (v86 * v2516))));
                    float v2678 = select(((v2670 == 0.0) | v2381), 0.0, (v2670 * v2351));
                    float4 v2679 = h2659.SampleLevel(s4, float2(select(((v2668 == 0.0) | v2381), 0.0, (v2668 * v2351)),v2678), 0.0);
                    float v2682 = mad((v2679.x - v2661), v2501, v2661);
                    v2689 = select(((v2682 == 0.0) | v2584), 0.0, (v2682 * v2582));
                }
                float v2703;
                if (v2301 == 0u) {
                    v2703 = v2689;
                } else {
                    uint v2693 = table_lists.Load((v6 + 36u));
                    Texture2D<float4> h2697 = ResourceDescriptorHeap[min(v2693, NULL_SLOT)];
                    float4 v2698 = h2697.SampleLevel(s4, float2(v2615,v2619), 0.0);
                    v2703 = mad(v2698.x, v2569, v2689);
                }
                float4 v2705 = float4(asfloat(h25.Load3((v22 + 48u))), 0);
                uint v2707 = asuint(v2705.x);
                float v2708 = v2705.y;
                float v2968;
                if (asuint(v2705.z) == 0u) {
                    v2968 = v2703;
                } else {
                    uint v2714 = table_lists.Load((v6 + 60u));
                    Texture2D<float4> h2718 = ResourceDescriptorHeap[min(v2714, NULL_SLOT)];
                    bool v2720 = v2630 == 0.0;
                    float v2723 = select(v2720, 0.0, (asfloat(0x3e088889u) * v2630));
                    float v2724 = mad(asfloat(0x3dec7b91u), v2629, select(v2720, 0.0, (asfloat(0xbd888889u) * v2630)));
                    float v2725 = frac(v2723);
                    float v2727 = select((v2725 >= 1.0), asfloat(0x3f7fffffu), v2725);
                    float v2728 = floor(v2723);
                    float v2729 = frac(v2724);
                    float v2731 = select((v2729 >= 1.0), asfloat(0x3f7fffffu), v2729);
                    float v2732 = floor(v2724);
                    float v2734 = (1.0 - v2731) - v2727;
                    float v2736 = select((asfloat(0x80000000u) < v2734), 0.0, 1.0);
                    float v2737 = mad(v2736, -2.0, 1.0);
                    float v2742 = select(((v2734 == 0.0) | (v2737 == 0.0)), 0.0, (v2734 * v2737));
                    float v2743 = mad(v2737, v2727, v2736);
                    float v2744 = mad(v2737, v2731, v2736);
                    float v2745 = log2(v2742);
                    float v2746 = log2(v2743);
                    float v2747 = log2(v2744);
                    float v2754 = exp2(select((v2745 == 0.0), 0.0, (37.5 * v2745)));
                    float v2758 = exp2(select((v2746 == 0.0), 0.0, (37.5 * v2746)));
                    float v2763 = select(((v2754 == 0.0) | (v2742 == 0.0)), 0.0, (v2754 * v2742));
                    float v2764 = exp2(select((v2747 == 0.0), 0.0, (37.5 * v2747)));
                    float v2772 = select(((v2743 == 0.0) | (v2758 == 0.0)), 0.0, (v2743 * v2758));
                    float v2774 = float(int(uint(int(v2736))));
                    float v2776 = float(int(uint(int((1.0 - v2736)))));
                    float v2781 = select(((v2744 == 0.0) | (v2764 == 0.0)), 0.0, (v2744 * v2764));
                    float v2784 = 1.0 / mad(v2744, v2764, mad(v2743, v2758, v2763));
                    uint v2787 = uint(int((v2728 + v2774)));
                    uint v2788 = uint(int((v2732 + v2774)));
                    bool v2791 = v2784 == 0.0;
                    float v2793 = select(((v2763 == 0.0) | v2791), 0.0, (v2763 * v2784));
                    float v2797 = select(((v2772 == 0.0) | v2791), 0.0, (v2772 * v2784));
                    float v2801 = select(((v2781 == 0.0) | v2791), 0.0, (v2781 * v2784));
                    uint v2802 = uint(int((v2732 + v2776)));
                    uint v2803 = uint(int((v2728 + v2776)));
                    bool v2806 = v2557 == 0.0;
                    float v2808 = select(((v2793 == 0.0) | v2806), 0.0, (v2793 * v2557));
                    float v2812 = select(((v2797 == 0.0) | v2806), 0.0, (v2797 * v2557));
                    float v2816 = select(((v2801 == 0.0) | v2806), 0.0, (v2801 * v2557));
                    float v2868;
                    if (asfloat(0x3dcccccdu) < v2808) {
                        uint v2823 = uint(int(12616645u) * int((v2787 & 16777215u)) + int(1013904223u));
                        uint v2824 = v2823 & 16777215u;
                        uint v2825 = uint(int(12616645u) * int(v2824) + int(uint(int(12616645u) * int((v2788 & 16777215u)) + int(1013904223u))));
                        uint v2827 = uint(int(12616645u) * int((v2825 & 16777215u)) + int(v2823));
                        float v2831 = float(v2707);
                        uint v2832 = (v2827 >> 12u) ^ v2827;
                        uint v2839 = uint(int(12616645u) * int((v2832 & 16777215u)) + int(((v2825 >> 12u) ^ v2825)));
                        float v2840 = 1.0 / select(((v2708 == 0.0) | (v2831 == 0.0)), 0.0, (v2708 * v2831));
                        uint v2841 = v2839 & 16777215u;
                        uint v2842 = uint(int(12616645u) * int(v2841) + int(v2832));
                        bool v2849 = v2840 == 0.0;
                        float v2856 = float((v2841 ^ (v2839 >> 12u)));
                        float v2857 = float(((16777215u & v2842) ^ (v2842 >> 12u)));
                        float v2858 = mad(asfloat(0x33800000u), v2856, select(((v2629 == 0.0) | v2849), 0.0, (v2629 * v2840)));
                        float v2859 = mad(asfloat(0x33800000u), v2857, select((v2720 | v2849), 0.0, (v2630 * v2840)));
                        float4 v2860 = h2718.SampleLevel(s4, float2(v2858,v2859), 0.0);
                        float v2861 = v2860.x;
                        v2868 = select(((v2861 == 0.0) | (v2808 == 0.0)), 0.0, (v2861 * v2808));
                    } else {
                        v2868 = 0.0;
                    }
                    float v2916;
                    if (asfloat(0x3dcccccdu) < v2812) {
                        uint v2875 = uint(int(12616645u) * int((v2803 & 16777215u)) + int(1013904223u));
                        uint v2876 = v2875 & 16777215u;
                        uint v2877 = uint(int(12616645u) * int(v2876) + int(uint(int(12616645u) * int((v2788 & 16777215u)) + int(1013904223u))));
                        uint v2879 = uint(int(12616645u) * int((v2877 & 16777215u)) + int(v2875));
                        float v2883 = float(v2707);
                        uint v2884 = (v2879 >> 12u) ^ v2879;
                        uint v2891 = uint(int(12616645u) * int((v2884 & 16777215u)) + int(((v2877 >> 12u) ^ v2877)));
                        float v2892 = 1.0 / select(((v2708 == 0.0) | (v2883 == 0.0)), 0.0, (v2708 * v2883));
                        uint v2893 = v2891 & 16777215u;
                        uint v2894 = uint(int(12616645u) * int(v2893) + int(v2884));
                        bool v2901 = v2892 == 0.0;
                        float v2908 = float((v2893 ^ (v2891 >> 12u)));
                        float v2909 = float(((16777215u & v2894) ^ (v2894 >> 12u)));
                        float v2910 = mad(asfloat(0x33800000u), v2908, select(((v2629 == 0.0) | v2901), 0.0, (v2629 * v2892)));
                        float v2911 = mad(asfloat(0x33800000u), v2909, select((v2720 | v2901), 0.0, (v2630 * v2892)));
                        float4 v2912 = h2718.SampleLevel(s4, float2(v2910,v2911), 0.0);
                        v2916 = mad(v2912.x, v2812, v2868);
                    } else {
                        v2916 = v2868;
                    }
                    float v2964;
                    if (asfloat(0x3dcccccdu) < v2816) {
                        uint v2923 = uint(int(12616645u) * int((v2787 & 16777215u)) + int(1013904223u));
                        uint v2924 = v2923 & 16777215u;
                        uint v2925 = uint(int(12616645u) * int(v2924) + int(uint(int(12616645u) * int((v2802 & 16777215u)) + int(1013904223u))));
                        uint v2927 = uint(int(12616645u) * int((v2925 & 16777215u)) + int(v2923));
                        float v2931 = float(v2707);
                        uint v2932 = (v2927 >> 12u) ^ v2927;
                        uint v2939 = uint(int(12616645u) * int((v2932 & 16777215u)) + int(((v2925 >> 12u) ^ v2925)));
                        float v2940 = 1.0 / select(((v2708 == 0.0) | (v2931 == 0.0)), 0.0, (v2708 * v2931));
                        uint v2941 = v2939 & 16777215u;
                        uint v2942 = uint(int(12616645u) * int(v2941) + int(v2932));
                        bool v2949 = v2940 == 0.0;
                        float v2956 = float((v2941 ^ (v2939 >> 12u)));
                        float v2957 = float(((16777215u & v2942) ^ (v2942 >> 12u)));
                        float v2958 = mad(asfloat(0x33800000u), v2956, select(((v2629 == 0.0) | v2949), 0.0, (v2629 * v2940)));
                        float v2959 = mad(asfloat(0x33800000u), v2957, select((v2720 | v2949), 0.0, (v2630 * v2940)));
                        float4 v2960 = h2718.SampleLevel(s4, float2(v2958,v2959), 0.0);
                        v2964 = mad(v2960.x, v2816, v2916);
                    } else {
                        v2964 = v2916;
                    }
                    v2968 = mad(v2964, v2557, v2703);
                }
                v2972 = v2968 + v2107;
            }
            float v3315;
            if (v2317 == 0u) {
                v3315 = v2107;
            } else {
                float v3032;
                if (select((v2289 != 0u), (!(0.0 < v2582)), true)) {
                    v3032 = 0.0;
                } else {
                    float v2983 = mad(v85, v2485, select((v2492 | v2380), 0.0, (v2483 * v86)));
                    float v2988 = mad(v85, v2483, (-select((v2380 | v2497), 0.0, (v86 * v2485))));
                    float v3002 = select(((v2988 == 0.0) | v2381), 0.0, (v2988 * v2351));
                    float v3003 = mad(v85, v2516, select((v2511 | v2380), 0.0, (v2508 * v86)));
                    float v3005 = mad(v85, v2508, (-select((v2380 | v2529), 0.0, (v86 * v2516))));
                    uint v3007 = table_lists.Load((v6 + 32u));
                    Texture2D<float4> h3011 = ResourceDescriptorHeap[min(v3007, NULL_SLOT)];
                    float4 v3012 = h3011.SampleLevel(s4, float2(select(((v2983 == 0.0) | v2381), 0.0, (v2983 * v2351)),v3002), 0.0);
                    float v3013 = v3012.x;
                    float v3021 = select(((v3005 == 0.0) | v2381), 0.0, (v3005 * v2351));
                    float4 v3022 = h3011.SampleLevel(s4, float2(select(((v3003 == 0.0) | v2381), 0.0, (v3003 * v2351)),v3021), 0.0);
                    float v3025 = mad((v3022.x - v3013), v2501, v3013);
                    v3032 = select(((v3025 == 0.0) | v2584), 0.0, (v3025 * v2582));
                }
                float v3046;
                if (v2301 == 0u) {
                    v3046 = v3032;
                } else {
                    uint v3036 = table_lists.Load((v6 + 20u));
                    Texture2D<float4> h3040 = ResourceDescriptorHeap[min(v3036, NULL_SLOT)];
                    float4 v3041 = h3040.SampleLevel(s4, float2(v2615,v2619), 0.0);
                    v3046 = mad(v3041.x, v2569, v3032);
                }
                float4 v3048 = float4(asfloat(h25.Load3((v22 + 48u))), 0);
                uint v3050 = asuint(v3048.x);
                float v3051 = v3048.y;
                float v3311;
                if (asuint(v3048.z) == 0u) {
                    v3311 = v3046;
                } else {
                    uint v3057 = table_lists.Load((v6 + 40u));
                    Texture2D<float4> h3061 = ResourceDescriptorHeap[min(v3057, NULL_SLOT)];
                    bool v3063 = v2630 == 0.0;
                    float v3066 = select(v3063, 0.0, (asfloat(0x3e088889u) * v2630));
                    float v3067 = mad(asfloat(0x3dec7b91u), v2629, select(v3063, 0.0, (asfloat(0xbd888889u) * v2630)));
                    float v3068 = frac(v3066);
                    float v3070 = select((v3068 >= 1.0), asfloat(0x3f7fffffu), v3068);
                    float v3071 = floor(v3066);
                    float v3072 = frac(v3067);
                    float v3074 = select((v3072 >= 1.0), asfloat(0x3f7fffffu), v3072);
                    float v3075 = floor(v3067);
                    float v3077 = (1.0 - v3074) - v3070;
                    float v3079 = select((asfloat(0x80000000u) < v3077), 0.0, 1.0);
                    float v3080 = mad(v3079, -2.0, 1.0);
                    float v3085 = select(((v3077 == 0.0) | (v3080 == 0.0)), 0.0, (v3077 * v3080));
                    float v3086 = mad(v3080, v3070, v3079);
                    float v3087 = mad(v3080, v3074, v3079);
                    float v3088 = log2(v3085);
                    float v3089 = log2(v3086);
                    float v3090 = log2(v3087);
                    float v3097 = exp2(select((v3088 == 0.0), 0.0, (37.5 * v3088)));
                    float v3101 = exp2(select((v3089 == 0.0), 0.0, (37.5 * v3089)));
                    float v3106 = select(((v3097 == 0.0) | (v3085 == 0.0)), 0.0, (v3097 * v3085));
                    float v3107 = exp2(select((v3090 == 0.0), 0.0, (37.5 * v3090)));
                    float v3115 = select(((v3086 == 0.0) | (v3101 == 0.0)), 0.0, (v3086 * v3101));
                    float v3117 = float(int(uint(int(v3079))));
                    float v3119 = float(int(uint(int((1.0 - v3079)))));
                    float v3124 = select(((v3087 == 0.0) | (v3107 == 0.0)), 0.0, (v3087 * v3107));
                    float v3127 = 1.0 / mad(v3087, v3107, mad(v3086, v3101, v3106));
                    uint v3130 = uint(int((v3075 + v3117)));
                    uint v3131 = uint(int((v3071 + v3117)));
                    bool v3134 = v3127 == 0.0;
                    float v3136 = select(((v3106 == 0.0) | v3134), 0.0, (v3106 * v3127));
                    float v3140 = select(((v3115 == 0.0) | v3134), 0.0, (v3115 * v3127));
                    float v3144 = select(((v3124 == 0.0) | v3134), 0.0, (v3124 * v3127));
                    uint v3145 = uint(int((v3075 + v3119)));
                    uint v3146 = uint(int((v3071 + v3119)));
                    bool v3149 = v2557 == 0.0;
                    float v3151 = select(((v3136 == 0.0) | v3149), 0.0, (v3136 * v2557));
                    float v3155 = select(((v3140 == 0.0) | v3149), 0.0, (v3140 * v2557));
                    float v3159 = select(((v3144 == 0.0) | v3149), 0.0, (v3144 * v2557));
                    float v3211;
                    if (asfloat(0x3dcccccdu) < v3151) {
                        float v3163 = float(v3050);
                        uint v3167 = uint(int(12616645u) * int((v3131 & 16777215u)) + int(1013904223u));
                        uint v3168 = v3167 & 16777215u;
                        uint v3169 = uint(int(12616645u) * int(v3168) + int(uint(int(12616645u) * int((v3130 & 16777215u)) + int(1013904223u))));
                        uint v3171 = uint(int(12616645u) * int((v3169 & 16777215u)) + int(v3167));
                        uint v3175 = (v3171 >> 12u) ^ v3171;
                        uint v3182 = uint(int(12616645u) * int((v3175 & 16777215u)) + int(((v3169 >> 12u) ^ v3169)));
                        float v3183 = 1.0 / select(((v3051 == 0.0) | (v3163 == 0.0)), 0.0, (v3051 * v3163));
                        uint v3184 = v3182 & 16777215u;
                        uint v3185 = uint(int(12616645u) * int(v3184) + int(v3175));
                        bool v3192 = v3183 == 0.0;
                        float v3196 = float((v3184 ^ (v3182 >> 12u)));
                        float v3200 = float(((16777215u & v3185) ^ (v3185 >> 12u)));
                        float v3201 = mad(asfloat(0x33800000u), v3196, select(((v2629 == 0.0) | v3192), 0.0, (v2629 * v3183)));
                        float v3202 = mad(asfloat(0x33800000u), v3200, select((v3063 | v3192), 0.0, (v2630 * v3183)));
                        float4 v3203 = h3061.SampleLevel(s4, float2(v3201,v3202), 0.0);
                        float v3204 = v3203.x;
                        v3211 = select(((v3204 == 0.0) | (v3151 == 0.0)), 0.0, (v3204 * v3151));
                    } else {
                        v3211 = 0.0;
                    }
                    float v3259;
                    if (asfloat(0x3dcccccdu) < v3155) {
                        uint v3218 = uint(int(12616645u) * int((v3146 & 16777215u)) + int(1013904223u));
                        uint v3219 = v3218 & 16777215u;
                        uint v3220 = uint(int(12616645u) * int(v3219) + int(uint(int(12616645u) * int((v3130 & 16777215u)) + int(1013904223u))));
                        uint v3222 = uint(int(12616645u) * int((v3220 & 16777215u)) + int(v3218));
                        float v3226 = float(v3050);
                        uint v3227 = (v3222 >> 12u) ^ v3222;
                        uint v3234 = uint(int(12616645u) * int((v3227 & 16777215u)) + int(((v3220 >> 12u) ^ v3220)));
                        float v3235 = 1.0 / select(((v3051 == 0.0) | (v3226 == 0.0)), 0.0, (v3051 * v3226));
                        uint v3236 = v3234 & 16777215u;
                        uint v3237 = uint(int(12616645u) * int(v3236) + int(v3227));
                        bool v3244 = v3235 == 0.0;
                        float v3248 = float((v3236 ^ (v3234 >> 12u)));
                        float v3252 = float(((16777215u & v3237) ^ (v3237 >> 12u)));
                        float v3253 = mad(asfloat(0x33800000u), v3248, select(((v2629 == 0.0) | v3244), 0.0, (v2629 * v3235)));
                        float v3254 = mad(asfloat(0x33800000u), v3252, select((v3063 | v3244), 0.0, (v2630 * v3235)));
                        float4 v3255 = h3061.SampleLevel(s4, float2(v3253,v3254), 0.0);
                        v3259 = mad(v3255.x, v3155, v3211);
                    } else {
                        v3259 = v3211;
                    }
                    float v3307;
                    if (asfloat(0x3dcccccdu) < v3159) {
                        uint v3266 = uint(int(12616645u) * int((v3131 & 16777215u)) + int(1013904223u));
                        uint v3267 = v3266 & 16777215u;
                        uint v3268 = uint(int(12616645u) * int(v3267) + int(uint(int(12616645u) * int((v3145 & 16777215u)) + int(1013904223u))));
                        uint v3270 = uint(int(12616645u) * int((v3268 & 16777215u)) + int(v3266));
                        float v3274 = float(v3050);
                        uint v3275 = (v3270 >> 12u) ^ v3270;
                        uint v3282 = uint(int(12616645u) * int((v3275 & 16777215u)) + int(((v3268 >> 12u) ^ v3268)));
                        float v3283 = 1.0 / select(((v3051 == 0.0) | (v3274 == 0.0)), 0.0, (v3051 * v3274));
                        uint v3284 = v3282 & 16777215u;
                        uint v3285 = uint(int(12616645u) * int(v3284) + int(v3275));
                        bool v3292 = v3283 == 0.0;
                        float v3299 = float((v3284 ^ (v3282 >> 12u)));
                        float v3300 = float(((16777215u & v3285) ^ (v3285 >> 12u)));
                        float v3301 = mad(asfloat(0x33800000u), v3299, select(((v2629 == 0.0) | v3292), 0.0, (v2629 * v3283)));
                        float v3302 = mad(asfloat(0x33800000u), v3300, select((v3063 | v3292), 0.0, (v2630 * v3283)));
                        float4 v3303 = h3061.SampleLevel(s4, float2(v3301,v3302), 0.0);
                        v3307 = mad(v3303.x, v3159, v3259);
                    } else {
                        v3307 = v3259;
                    }
                    v3311 = mad(v3307, v2557, v3046);
                }
                v3315 = v3311 + v2107;
            }
            v3317 = v3315;
            v3318 = v2972;
        }
        uint v3320 = table_lists.Load((v6 + 68u));
        RWTexture2D<float4> h3324 = ResourceDescriptorHeap[min(v3320, NULL_SLOT)];
        float4 v3328 = float4(asfloat(h25.Load4((v22 + 112u))));
        float v3329 = v3328.w;
        float v3333 = 1.0 / v3329;
        float v3334 = v3317 - v3318;
        if (inside) h3324[uint2(v82,v81)] = float4(0.0, 0.0, 0.0, 0.0);
        float v3340 = select((v3329 > 0.0), select(((v3334 == 0.0) | (v3333 == 0.0)), 0.0, (v3334 * v3333)), 0.0);
        uint v3342 = table_lists.Load((v6 + 72u));
        RWTexture2D<float4> h3346 = ResourceDescriptorHeap[min(v3342, NULL_SLOT)];
        if (inside) h3346[uint2(v82,v81)] = float4(v3340,v3340,v3340,v3340);
    }
}
