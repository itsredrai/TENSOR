// TENSOR: pixel program 7bdefdfde461f6e3 (PS_DeferredTextured: walls of buildings, with rooms behind their windows) for its
// pipelines with mesh program 792314eae4f7da77: the translation itself as HLSL, on inputs opened from 23 components
// (`house_points.hlsli`, which says what that gives up), with the rooms found and read in fewer steps.
// `LARP_MESH_PAIRS=0` leaves the pair out.
#include "translated.hlsli"
#define HOUSE_POINTS_READ
#include "house_points.hlsli"
SamplerState s0 : register(s0, space0);

// The title's inputs, as the code below reads them.
struct In
{
    float4 pos;
    float4 color0, color1, color2, color3;
    float4 t0;
    float3 t1;
    float t9;
    float2 t2;
    bool front;
    float3 t3, t4, t5, t6, t7, t8, t22, t23;
    float4 t19;
};
struct Out
{
    float4 o0 : SV_Target0;
    float4 o1 : SV_Target1;
    float4 o2 : SV_Target2;
    float4 o3 : SV_Target3;
    float2 o4 : SV_Target4;
    float4 o5 : SV_Target5;
};

// A reciprocal, but never the infinite one: nought times it is nought then, as the console
// has it, without a question at each product.
float finite(float x)
{
    return clamp(x, -1e30f, 1e30f);
}

// Where a direction (or a derivative of one) lies on the cube face of its greatest part: along the face, down it, and that
// part.
float3 on_face(float3 d)
{
    const float3 m = abs(d);
    if (m.z >= m.x && m.z >= m.y)
        return float3(d.z < 0.0 ? -d.x : d.x, -d.y, d.z);
    if (m.y >= m.x)
        return float3(d.x, d.y < 0.0 ? -d.z : d.z, d.y);
    return float3(d.x < 0.0 ? d.z : -d.z, -d.y, d.x);
}

// How much of a face a pixel covers along `d`, the derivatives' places on their faces given: times the face's
// size, its texels.
float footprint(float3 d, float3 across, float3 down)
{
    const float3 at = on_face(d);
    const float m = abs(at.z), k = 0.5 / (m * m);
    return max(length(m * across.xy - at.xy * across.z), length(m * down.xy - at.xy * down.z)) * k;
}

float room_lod(float texels, float bias, bool deep)
{
    return deep ? max(log2(texels), bias) : log2(texels);
}

// Two directions read from both maps.
void room_pair(uint first, uint second, float3 a, float3 b, float3 across, float3 down, float size1, float size2, float bias,
               out float3 one_a, out float3 two_a, out float3 one_b, out float3 two_b)
{
    const float sa = footprint(a, across, down), sb = footprint(b, across, down);
    one_a = H_Cube(first).SampleLevel(H_Smp(67u), a, max(log2(sa * size1), bias)).xyz;
    one_b = H_Cube(first).SampleLevel(H_Smp(67u), b, max(log2(sb * size1), bias)).xyz;
    two_a = H_Cube(second).SampleLevel(H_Smp(67u), a, max(log2(sa * size2), bias)).xyz;
    two_b = H_Cube(second).SampleLevel(H_Smp(67u), b, max(log2(sb * size2), bias)).xyz;
}

In inputs(Point p, float3 bary, bool front)
{
    Whole w = open(p, bary);
    In i = (In)0;
    i.pos = p.pos;
    i.color0 = w.color0;
    i.color1.xy = w.color1;
    i.color2.xyz = w.color2;
    i.color3 = w.color3;
    i.t0 = w.t0;
    i.t1.xy = w.t1;
    i.t9 = w.t9;
    i.t2 = w.t2;
    i.front = front;
    i.t3 = w.t3;
    i.t4 = w.t4;
    i.t5 = w.t5;
    i.t6 = w.t6;
    i.t7 = w.t7;
    i.t8 = w.t8;
    i.t22 = w.t22;
    i.t23 = w.t23;
    i.t19.xyw = w.t19;
    return i;
}

Out main(Point p_, float3 bary_ : SV_Barycentrics, bool front_ : SV_IsFrontFace)
{
  In i = inputs(p_, bary_, front_);
  Out o;
  float p180 = 0, p181 = 0, p182 = 0, p183 = 0, p184 = 0, p185 = 0, p186 = 0, p187 = 0, p188 = 0, p189 = 0, p190 = 0,
      p191 = 0, p192 = 0, p193 = 0, p194 = 0, p195 = 0, p506 = 0, p682 = 0, p683 = 0, p839 = 0, p840 = 0, p841 = 0,
      p863 = 0, p864 = 0, p865 = 0, p1173 = 0, p1174 = 0, p1324 = 0, p1325 = 0, p1326 = 0, p1348 = 0, p1349 = 0,
      p1350 = 0, p1430 = 0, p1431 = 0, p1432 = 0, p1433 = 0, p1434 = 0, p1435 = 0, p1436 = 0, p1437 = 0, p1438 = 0,
      p1439 = 0, p1440 = 0, p1441 = 0, p1442 = 0, p1679 = 0, p1680 = 0, p1681 = 0, p1682 = 0, p1683 = 0, p1684 = 0,
      p1781 = 0, p1825 = 0, p1988 = 0, p2087 = 0, p2459 = 0, p2460 = 0, p2461 = 0, p2462 = 0, p2463 = 0, p2464 = 0,
      p2465 = 0, p2466 = 0, p2615 = 0, p2640 = 0, p2657 = 0, p2844 = 0, p2859 = 0, p3189 = 0, p3190 = 0, p3223 = 0,
      p3224 = 0, p3242 = 0, p3243 = 0, p3244 = 0, p3245 = 0, p3766 = 0, p3767 = 0, p3768 = 0, p3769 = 0, p3770 = 0,
      p3771 = 0, p3772 = 0, p3968 = 0, p3969 = 0, p3970 = 0, p3971 = 0, p3972 = 0, p3973 = 0, p3974 = 0, p3989 = 0,
      p3990 = 0, p3991 = 0, p3993 = 0, p3994 = 0, p3995 = 0, p4304 = 0, p4305 = 0, p4306 = 0, p4307 = 0, p4308 = 0,
      p4309 = 0, p4310 = 0, p4506 = 0, p4507 = 0, p4508 = 0, p4509 = 0, p4510 = 0, p4511 = 0, p4512 = 0, p4527 = 0,
      p4528 = 0, p4529 = 0, p4531 = 0, p4532 = 0, p4533 = 0, p4630 = 0, p4631 = 0, p4751 = 0, p4752 = 0, p4753 = 0,
      p4764 = 0, p4765 = 0, p4766 = 0, p4819 = 0, p4820 = 0, p4821 = 0, p4822 = 0, p4824 = 0, p4825 = 0, p4826 = 0,
      p4827 = 0, p4828 = 0, p4909 = 0, p4910 = 0, p4911 = 0, p4912 = 0, p4914 = 0, p4915 = 0, p4916 = 0, p4917 = 0,
      p4987 = 0, p5040 = 0, p5041 = 0, p5042 = 0, p5064 = 0, p5065 = 0, p5066 = 0, p5067 = 0, p5068 = 0, p5069 = 0,
      p5070 = 0, p5071 = 0, p5072 = 0, p5128 = 0, p5129 = 0, p5130 = 0, p5131 = 0, p5132 = 0, p5133 = 0, p5134 = 0,
      p5157 = 0, p5269 = 0, p5270 = 0, p5271 = 0, p5272 = 0, p5273 = 0, p5274 = 0, p5375 = 0, p5376 = 0, p5377 = 0,
      p5546 = 0, p5547 = 0, p5548 = 0, p5549 = 0, p5550 = 0, p5551 = 0, p5552 = 0, p5590 = 0, p5591 = 0, p5592 = 0,
      p5593 = 0, p5594 = 0, p5595 = 0, p5596 = 0, p5632 = 0, p5633 = 0, p5634 = 0, p5635 = 0, p5636 = 0, p5637 = 0,
      p5638 = 0, p5675 = 0, p5676 = 0, p5677 = 0, p5678 = 0, p5679 = 0, p5680 = 0, p5681 = 0, p5701 = 0, p5702 = 0,
      p5703 = 0, p5704 = 0, p5705 = 0, p5706 = 0, p5707 = 0, p5729 = 0, p5730 = 0, p5731 = 0, p5732 = 0, p5733 = 0,
      p5734 = 0, p5735 = 0, p5755 = 0, p5756 = 0, p5757 = 0, p5758 = 0, p5759 = 0, p5760 = 0, p5761 = 0, p5788 = 0,
      p5789 = 0, p5790 = 0, p5791 = 0, p5792 = 0, p5793 = 0, p5794 = 0, p5833 = 0, p5863 = 0, p5864 = 0, p6097 = 0,
      p6232 = 0, p6233 = 0, p6234 = 0, p6235 = 0;
  uint p414 = 0, p619 = 0, p731 = 0, p1113 = 0, p1216 = 0, p1746 = 0, p1757 = 0, p1798 = 0, p1906 = 0, p1949 = 0,
      p1953 = 0, p2008 = 0, p2012 = 0, p2021 = 0, p2458 = 0, p2547 = 0, p2718 = 0, p2719 = 0, p2755 = 0, p2941 = 0,
      p2942 = 0, p2943 = 0, p2970 = 0, p2993 = 0, p3328 = 0, p3334 = 0, p4602 = 0, p4661 = 0, p4823 = 0, p4906 = 0,
      p4907 = 0, p4908 = 0, p4913 = 0, p4969 = 0, p6045 = 0, p6236 = 0;
  bool p6046 = false;
  // 0
  uint4 v8 = ud[4u];
  uint4 v11 = ud[(2u + v8.y)];
  uint4 v14 = ud[(3u + v8.y)];
  uint v18 = ((v11.x >> 5u) << 2u);
  uint v24 = (Uload1(t252, (v18 + 344u)).x << 4u);
  uint v28 = ((v11.y >> 5u) << 2u);
  uint v32 = (Uload1(t252, (v28 + 4u)).x << 4u);
  if (((int)((Uload1(t252, (v18 + 344u)).x & Uload1(t252, (v28 + 4u)).x) & (v14.z ^ (uint)(-1))) < (int)0u))
  {
    // 150
    uint v152 = min((v24 + v14.z), 0xae00000u);
    float4 v153 = Fload4(t246, v152);
    float4 v158 = Fload4(t246, (v152 + 16u));
    float4 v164 = Fload4(t246, (v152 + 32u));
    float4 v170 = Fload4(t246, (v152 + 48u));
    float4 v177 = Fload1(t246, (min(v32, 0xae00000u) + 20u));
    p180 = v153.x;
    p181 = v153.z;
    p182 = v164.z;
    p183 = v170.w;
    p184 = v153.w;
    p185 = v164.x;
    p186 = v164.y;
    p187 = v158.x;
    p188 = v158.y;
    p189 = v158.z;
    p190 = v158.w;
    p191 = v164.w;
    p192 = v170.x;
    p193 = v170.y;
    p194 = v170.z;
    p195 = v177.x;
  }
  else
  {
    // 37
    uint v38 = (v14.z + 16u);
    uint v39 = (v14.z + 20u);
    uint v40 = (v14.z + 24u);
    uint v41 = (v14.z + 28u);
    uint v42 = (v14.z + 32u);
    uint v43 = (v14.z + 36u);
    uint v44 = (v14.z + 40u);
    uint v45 = (v14.z + 44u);
    uint v46 = (v14.z + 48u);
    uint v47 = (v14.z + 52u);
    uint v48 = (v14.z + 56u);
    uint v49 = (v14.z + 12u);
    bool v50 = ((int)Uload1(t252, (v18 + 344u)).x < (int)0u);
    uint v59 = (v50 ? v24 : Uload1(t253, (min(Uload1(t252, (v18 + 344u)).x, 0x1fffffu) << 2u)).x);
    uint v63 = (v14.z + 8u);
    uint v64 = (v14.z + 60u);
    bool v107 = ((int)Uload1(t252, (v28 + 4u)).x < (int)0u);
    float4 v118 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v14.z, (v14.z + v59)), 0x7fffffc0u));
    float4 v120 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v63, (v63 + v59)), 0x7fffffc0u));
    float4 v122 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v44, (v44 + v59)), 0x7fffffc0u));
    float4 v124 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v64, (v64 + v59)), 0x7fffffc0u));
    float4 v126 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v49, (v49 + v59)), 0x7fffffc0u));
    float4 v128 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v42, (v42 + v59)), 0x7fffffc0u));
    float4 v130 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v43, (v43 + v59)), 0x7fffffc0u));
    float4 v132 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v38, (v38 + v59)), 0x7fffffc0u));
    float4 v134 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v39, (v39 + v59)), 0x7fffffc0u));
    float4 v136 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v40, (v40 + v59)), 0x7fffffc0u));
    float4 v138 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v41, (v41 + v59)), 0x7fffffc0u));
    float4 v140 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v45, (v45 + v59)), 0x7fffffc0u));
    float4 v142 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v46, (v46 + v59)), 0x7fffffc0u));
    float4 v144 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v47, (v47 + v59)), 0x7fffffc0u));
    float4 v146 = Fload1(H_Raw(min((v50 ? 0x9423fu : Uload1(t252, (v18 + 344u)).x), 0xf423fu)), min(max(v48, (v48 + v59)), 0x7fffffc0u));
    float4 v148 = Fload1(H_Raw(min((v107 ? 0x9423fu : Uload1(t252, (v28 + 4u)).x), 0xf423fu)), (20u + (v107 ? v32 : Uload1(t253, (min(Uload1(t252, (v28 + 4u)).x, 0x1fffffu) << 2u)).x)));
    p180 = v118.x;
    p181 = v120.x;
    p182 = v122.x;
    p183 = v124.x;
    p184 = v126.x;
    p185 = v128.x;
    p186 = v130.x;
    p187 = v132.x;
    p188 = v134.x;
    p189 = v136.x;
    p190 = v138.x;
    p191 = v140.x;
    p192 = v142.x;
    p193 = v144.x;
    p194 = v146.x;
    p195 = v148.x;
  }
  // 179
  bool v216 = ((int)Uload1(t252, ((v11.z >> 5u) << 2u)).x < (int)0u);
  uint v221 = (Uload1(t252, ((v11.z >> 5u) << 2u)).x + 1u);
  uint v228 = (v216 ? (((Uload1(t252, ((v11.z >> 5u) << 2u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v221, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v221 : 0xf423eu));
  uint v229 = (v216 ? (Uload1(t252, ((v11.z >> 5u) << 2u)).x & 2047u) : 0u);
  uint4 v234 = H_CB(min(v228, 0xf423fu))[(v229 + 14u)];
  uint4 v237 = H_CB(min(v228, 0xf423fu))[(v229 + 5u)];
  uint4 v246 = H_CB(min(v228, 0xf423fu))[(v229 + 16u)];
  uint4 v250 = H_CB(min(v228, 0xf423fu))[v229];
  uint4 v254 = H_CB(min(v228, 0xf423fu))[(v229 + 1u)];
  uint v272 = ((asuint(p195) * 48u) | 12u);
  bool v277 = ((int)Uload1(t252, (v18 + 356u)).x < (int)0u);
  uint v287 = (v277 ? (Uload1(t252, (v18 + 356u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 356u)).x, 0x1fffffu) << 2u)).x);
  float4 v291 = Fload1(H_Raw(min((v277 ? 0x9423fu : Uload1(t252, (v18 + 356u)).x), 0xf423fu)), min(max(v272, (v272 + v287)), 0x7fffffc0u));
  uint4 v297 = H_CB(min(v228, 0xf423fu))[(v229 + 2u)];
  uint4 v300 = H_CB(min(v228, 0xf423fu))[(v229 + 3u)];
  uint4 v306 = H_CB(min(v228, 0xf423fu))[(v229 + 4u)];
  uint4 v313 = H_CB(min(v228, 0xf423fu))[(v229 + 9u)];
  float v319 = ((v254.w == 0x3f800000u) ? i.t0.x : i.t0.z);
  float v320 = ((v254.w == 0x3f800000u) ? i.t0.y : i.t0.w);
  float v322 = (asfloat(v300.w) + (-1.0));
  uint4 v324 = H_CB(min(v228, 0xf423fu))[(v229 + 7u)];
  uint4 v330 = H_CB(min(v228, 0xf423fu))[(v229 + 8u)];
  uint4 v336 = H_CB(min(v228, 0xf423fu))[(v229 + 6u)];
  float v346 = (asfloat(v237.z) * ((v237.y == 0x3f800000u) ? i.t0.x : i.t0.z));
  float v351 = mad((-asfloat(v237.w)), (1.0 - ((v237.y == 0x3f800000u) ? i.t0.y : i.t0.w)), 1.0);
  float v354 = (asfloat(v324.y) + (-1.0));
  uint v355 = ((asuint(v291.x) >> 16u) << 5u);
  if ((v313.y != 0x3f800000u))
  {
    // 412
    p414 = v330.z;
  }
  else
  {
    // 386
    bool v390 = ((int)Uload1(t252, (v18 + 56u)).x < (int)0u);
    uint v400 = (v390 ? (Uload1(t252, (v18 + 56u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 56u)).x, 0x1fffffu) << 2u)).x);
    float4 v403 = Fload1(H_Raw(min((v390 ? 0x9423fu : Uload1(t252, (v18 + 56u)).x), 0xf423fu)), min((v355 + v400), 0x7fffffc0u));
    float v408 = (0.003921569 * (float)(asuint(v403.x) >> 24u));
    p414 = ((1.0 > v408) ? asuint(v408) : v330.z);
  }
  // 413
  bool v418 = ((asfloat(v246.x) < 0.0) || (asfloat(v246.x) > 0.0));
  float4 v427 = H_2D(min((asuint(p183) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(((v324.z == 0x3f800000u) ? i.t0.x : i.t0.z), ((v324.z == 0x3f800000u) ? i.t0.y : i.t0.w)));
  float v435 = (1.0 / max(0.001, (asfloat(v313.x) * asfloat(v313.x))));
  bool v443 = ((int)Uload1(t252, (v18 + 56u)).x < (int)0u);
  uint v453 = (v443 ? (Uload1(t252, (v18 + 56u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 56u)).x, 0x1fffffu) << 2u)).x);
  float4 v456 = Fload1(H_Raw(min((v443 ? 0x9423fu : Uload1(t252, (v18 + 56u)).x), 0xf423fu)), min((v355 + v453), 0x7fffffc0u));
  float v466 = mad(asfloat(p414), v427.z, mad(asfloat(v330.w), v427.w, mad(asfloat(v330.x), v427.x, (asfloat(v330.y) * v427.y))));
  float v471 = saturate(mad((((asfloat(v324.w) < 0.0) || (asfloat(v324.w) > 0.0)) ? (1.0 - v466) : v466), i.color1.x, i.color1.x));
  float v473 = (float)(asuint(v456.x) >> 24u);
  float v482 = (1.0 / max(0.01, mad((1.0 - v435), v471, v435)));
  float v490 = ((1.0 > mad(0.003921569, v473, asfloat(v313.y))) ? (0.003921569 * v473) : min(asfloat(v313.z), (0.011764707 * v473)));
  float v493 = saturate(mad(saturate((v471 * v482)), v490, asfloat(v313.w)));
  if (v418)
  {
    // 504
    p506 = v493;
  }
  else
  {
    // 500
    float4 v501 = H_2D(min((asuint(p188) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(v346, v351));
    p506 = (v501.w * v493);
  }
  // 505
  float v509 = (p506 - i.color1.y);
  float4 v514 = H_2D(min((asuint(p186) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v319, v320));
  float4 v523 = H_2D(min((asuint(p180) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(v319, v320));
  float4 v532 = H_2D(min((asuint(p185) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(v319, v320));
  float4 v539 = H_2D(min((asuint(p193) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v319, v320));
  uint4 v543 = H_CB(min(v228, 0xf423fu))[(v229 + 32u)];
  uint4 v548 = H_CB(min(v228, 0xf423fu))[(v229 + 33u)];
  uint4 v551 = H_CB(min(v228, 0xf423fu))[(v229 + 37u)];
  uint4 v556 = H_CB(min(v228, 0xf423fu))[(v229 + 38u)];
  float v558 = max(0.0, v509);
  float v560 = (1.0 - v514.w);
  float v564 = (-asfloat(v234.w));
  float v565 = mad(v564, v560, 1.0);
  float v568 = saturate((saturate((v560 - asfloat(v234.w))) + asfloat(v300.z)));
  if ((asfloat(v250.w) == 0.0))
  {
    // 617
    p619 = v250.z;
  }
  else
  {
    // 569
    float v571 = (1.0 - asfloat(v250.z));
    bool v575 = ((int)Uload1(t252, (v18 + 200u)).x < (int)0u);
    uint v585 = (v575 ? (Uload1(t252, (v18 + 200u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 200u)).x, 0x1fffffu) << 2u)).x);
    float4 v587 = Fload2(H_Raw(min((v575 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (988u + v585));
    float v591 = finite(1.0 / (-v587.x));
    float v592 = (v539.y - v587.x);
    float v593 = finite(1.0 / v587.y);
    float v599 = saturate((v592 * v591));
    float v604 = saturate((v592 * v593));
    float v615 = mad((-max(((v599 * v599) * mad((-2.0), v599, 3.0)), ((v604 * v604) * mad(v604, (-2.0), 3.0)))), (asfloat(v250.w) * v571), mad(asfloat(v250.w), v571, asfloat(v250.z)));
    p619 = asuint(v615);
  }
  // 618
  float v621 = (i.color2.x - i.color0.x);
  float v622 = (i.color2.y - i.color0.y);
  float v624 = (asfloat(v254.z) * v565);
  float v625 = (i.color2.z - i.color0.z);
  uint4 v630 = H_CB(min(v228, 0xf423fu))[(v229 + 34u)];
  float v634 = ((0.1 > v322) ? 0.0 : 1.0);
  float v635 = mad(v634, v621, i.color0.x);
  float v636 = mad(v634, v622, i.color0.y);
  float v637 = mad(v634, v625, i.color0.z);
  float v647 = saturate(mad(asfloat(v254.x), (1.0 - v523.w), v539.y));
  float v650 = ((v514.y == 0.0) ? 0.0 : (16.0 * v514.y));
  float v651 = mad(v624, mad(v523.y, v636, (-v523.y)), v523.y);
  float v652 = mad(v624, mad(v523.x, v635, (-v523.x)), v523.x);
  float v653 = mad(v624, mad(v523.z, v637, (-v523.z)), v523.z);
  if ((v548.w == 0u))
  {
    // 680
    p682 = v320;
    p683 = v319;
  }
  else
  {
    // 655
    float v662 = mad(0.0027777776, asfloat(v548.w), (-trunc(((asfloat(v548.w) == 0.0) ? 0.0 : (0.0027777776 * asfloat(v548.w))))));
    float v665 = ((v662 - round(v662)) * 6.2831855);
    float v666 = sin(v665);
    float v667 = cos(v665);
    p682 = mad(v667, v320, (v666 * v319));
    p683 = mad(v667, v319, (-(v666 * v320)));
  }
  // 681
  bool v688 = ((24.0 == asfloat(v543.w)) && (24.0 == asfloat(v543.z)));
  if (v688)
  {
    // 861
    p863 = 0.0;
    p864 = 0.0;
    p865 = 0.5;
  }
  else
  {
    // 695
    float v700 = (asfloat(v543.z) * i.t9);
    float v704 = (asfloat(v543.w) * i.t9);
    float v711 = mad(((asfloat(v548.x) < 0.0) ? 0.0 : 1.0), (asfloat(v548.x) - v514.x), v514.x);
    if ((asfloat(v548.y) >= 0.0))
    {
      // 729
      p731 = v548.y;
    }
    else
    {
      // 712
      uint v714 = ((uint)v650 << 1u);
      uint4 v716 = H_CB(min(v228, 0xf423fu))[(v229 + 36u)];
      p731 = asuint((float)(((ubfe(2u, v714, v716.y) << 2u) | ubfe(2u, v714, v716.x)) | (ubfe(2u, v714, v716.z) << 4u)));
    }
    // 730
    float v738 = (v704 * p682);
    float v744 = (v700 * p683);
    float v746 = round(trunc(asfloat(p731)));
    if ((asfloat(v548.z) == 0.0))
    {
      // 833
      float4 v834 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3(v744, v738, v746));
      p839 = v834.x;
      p840 = v834.y;
      p841 = v834.z;
    }
    else
    {
      // 749
      uint v756 = QuadReadLaneAt(asuint(v744), 2u);
      uint v757 = QuadReadLaneAt(asuint(v738), 1u);
      float4 v764 = H_2DA(min(Uload1(t252, (v18 + 632u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float3(((v744 == 0.0) ? 0.0 : (0.02 * v744)), ((v738 == 0.0) ? 0.0 : (0.02 * v738)), 0.0), 0.0);
      uint v766 = QuadReadLaneAt(asuint(v744), 0u);
      uint v767 = QuadReadLaneAt(asuint(v744), 1u);
      float v770 = (asfloat(v756) - asfloat(v766));
      float v772 = (asfloat(v767) - asfloat(v766));
      uint v773 = QuadReadLaneAt(asuint(v738), 0u);
      uint v774 = QuadReadLaneAt(asuint(v738), 2u);
      float v777 = (asfloat(v757) - asfloat(v773));
      float v779 = (asfloat(v774) - asfloat(v773));
      float v782 = ((v764.x == 0.0) ? 0.0 : (8.0 * v764.x));
      float v783 = frac(v782);
      float v786 = floor(v782);
      float v790 = (1.0 + v786);
      float v793 = mad(0.4774648, v786, (-trunc(((v786 == 0.0) ? 0.0 : (0.4774648 * v786)))));
      float v800 = sin(((v793 - round(v793)) * 6.2831855));
      float v803 = mad(0.4774648, v790, (-trunc(((v790 == 0.0) ? 0.0 : (0.4774648 * v790)))));
      float v807 = sin(((v803 - round(v803)) * 6.2831855));
      float4 v810 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(75u), float3((v800 + v744), (v800 + v738), v746), float2(v772, v777), float2(v770, v779));
      float4 v816 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(75u), float3((v807 + v744), (v807 + v738), v746), float2(v772, v777), float2(v770, v779));
      float v827 = mad((-0.1), (((((v810.x + v810.z) + v810.y) - v816.z) - v816.x) - v816.y), ((v783 >= 1.0) ? 0.99999994 : v783));
      float v828 = saturate(v827);
      p839 = mad((v816.x - v810.x), v828, v810.x);
      p840 = mad((v816.y - v810.y), v828, v810.y);
      p841 = mad((v816.z - v810.z), v828, v810.z);
    }
    // 838
    float v842 = mad(p839, 2.0, (-1.0));
    float v849 = (asfloat(v543.y) * v711);
    float v850 = mad(p840, 2.0, (-1.0));
    p863 = (v849 * v842);
    p864 = (v849 * v850);
    p865 = mad(((-0.5) + p841), v711, 0.5);
  }
  // 862
  float v866 = (v514.z + v514.z);
  float v876 = mad(v532.y, 2.0, (-1.0));
  float v877 = ((-0.49411765) + v514.z);
  float v878 = mad((1.0 - v514.z), (-2.0), 0.0);
  float v880 = mad(v532.x, 2.0, (-1.0));
  float v881 = ((-0.5) + v532.y);
  float v882 = ((-0.5) + v532.x);
  float v883 = ((0.5 > v514.z) ? 0.0 : 1.0);
  float v886 = saturate(mad(p865, 2.0, (-1.0)));
  uint4 v888 = H_CB(min(v228, 0xf423fu))[(v229 + 35u)];
  float v894 = mad(asfloat(v888.w), mad(mad(v878, (1.0 - p865), mad((-v866), p865, 1.0)), v883, mad(v866, p865, (-v514.z))), v877);
  float v898 = (0.49411765 + asfloat(v300.x));
  float v902 = mad(asfloat(v297.w), v894, v898);
  bool v907 = ((asfloat(v254.y) < 1.0) || (asfloat(v254.y) > 1.0));
  float v910 = finite(rsqrt(mad(i.t3.z, i.t3.z, mad(i.t3.x, i.t3.x, (i.t3.y * i.t3.y)))));
  float v914 = mad(((v886 == 0.0) ? 0.0 : (0.5 * v886)), asfloat(v630.z), mad(asfloat(v630.y), saturate(mad(p865, (-2.0), 1.0)), v647));
  float v915 = saturate(v914);
  float v920 = (i.t3.y * v910);
  float v924 = (i.t3.x * v910);
  float v928 = (i.t3.z * v910);
  float v930 = mad(v915, (asfloat(v300.y) + 1.0), (-v915));
  float v939 = (2.0 + mad(v880, (-p863), (-(v876 * p864))));
  float v940 = mad(v881, v939, p864);
  float v941 = mad(v882, v939, p863);
  float v956 = sqrt(max(0.0001, mad((-v941), v941, mad((-v940), v940, 1.0))));
  float v957 = (v907 ? (asfloat(v254.y) * v940) : v940);
  float v958 = ((v254.w == 0x3f800000u) ? i.t6.y : i.t8.y);
  float v964 = ((v254.w == 0x3f800000u) ? i.t6.x : i.t8.x);
  float v969 = ((v254.w == 0x3f800000u) ? i.t6.z : i.t8.z);
  float v974 = (v907 ? (asfloat(v254.y) * v941) : v941);
  float v975 = ((v254.w == 0x3f800000u) ? i.t5.y : i.t7.y);
  float v977 = ((v254.w == 0x3f800000u) ? i.t5.x : i.t7.x);
  float v979 = ((v254.w == 0x3f800000u) ? i.t5.z : i.t7.z);
  float v981 = mad(v956, i.t4.y, mad(v974, v975, (v957 * v958)));
  float v982 = mad(v956, i.t4.x, mad(v974, v977, (v957 * v964)));
  float v983 = mad(v956, i.t4.z, mad(v974, v979, (v957 * v969)));
  float v987 = finite(rsqrt(mad(v983, v983, mad(v982, v982, (v981 * v981)))));
  float v992 = (v981 * v987);
  float v997 = (v982 * v987);
  float v1010 = (v983 * v987);
  float v1015 = saturate((1.0 - mad((-v1010), v928, mad(v997, (-v924), (-(v992 * v920))))));
  float v1016 = (v1015 * v1015);
  float v1017 = (v1016 * v1016);
  float v1024 = mad((v1017 * v1017), (v1016 * v930), v915);
  float4 v1025 = H_2D(min((asuint(p188) & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(75u), float2(v346, v351), 0.0);
  float4 v1027 = H_2D(min((asuint(p188) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(v346, v351));
  float4 v1036 = H_2D(min((asuint(p194) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(v346, v351));
  float4 v1043 = H_2D(min((asuint(p181) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v346, v351));
  float4 v1050 = H_2D(min((asuint(p189) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v346, v351));
  float v1055 = (1.0 - v1025.w);
  float v1056 = (1.0 - v1050.w);
  float v1059 = mad(v564, v1056, 1.0);
  float v1062 = saturate((saturate((v1056 - asfloat(v234.w))) + asfloat(v324.x)));
  if ((asfloat(v306.y) == 0.0))
  {
    // 1111
    p1113 = v306.x;
  }
  else
  {
    // 1063
    bool v1067 = ((int)Uload1(t252, (v18 + 200u)).x < (int)0u);
    uint v1077 = (v1067 ? (Uload1(t252, (v18 + 200u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 200u)).x, 0x1fffffu) << 2u)).x);
    float4 v1079 = Fload2(H_Raw(min((v1067 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (988u + v1077));
    float v1083 = (1.0 - asfloat(v306.x));
    float v1085 = finite(1.0 / (-v1079.x));
    float v1086 = (v1043.y - v1079.x);
    float v1087 = finite(1.0 / v1079.y);
    float v1093 = saturate((v1086 * v1085));
    float v1098 = saturate((v1086 * v1087));
    float v1109 = mad((-max(((v1093 * v1093) * mad((-2.0), v1093, 3.0)), ((v1098 * v1098) * mad(v1098, (-2.0), 3.0)))), (asfloat(v306.y) * v1083), mad(asfloat(v306.y), v1083, asfloat(v306.x)));
    p1113 = asuint(v1109);
  }
  // 1112
  float v1115 = (1.0 - v1027.w);
  float v1117 = (asfloat(v237.x) * v1059);
  float v1118 = ((0.1 > v354) ? 0.0 : 1.0);
  uint4 v1132 = H_CB(min(v228, 0xf423fu))[(v229 + 39u)];
  float v1136 = mad(v1117, mad(v1027.x, mad(v1118, v621, i.color0.x), (-v1027.x)), v1027.x);
  float v1137 = mad(v1117, mad(v1027.y, mad(v1118, v622, i.color0.y), (-v1027.y)), v1027.y);
  float v1140 = saturate(mad(asfloat(v306.z), v1115, v1043.y));
  float v1141 = mad(v1117, mad(v1027.z, mad(v1118, v625, i.color0.z), (-v1027.z)), v1027.z);
  float v1144 = ((v1050.y == 0.0) ? 0.0 : (16.0 * v1050.y));
  if ((v556.w == 0u))
  {
    // 1171
    p1173 = v346;
    p1174 = v351;
  }
  else
  {
    // 1146
    float v1153 = mad(0.0027777776, asfloat(v556.w), (-trunc(((asfloat(v556.w) == 0.0) ? 0.0 : (0.0027777776 * asfloat(v556.w))))));
    float v1156 = ((v1153 - round(v1153)) * 6.2831855);
    float v1157 = sin(v1156);
    float v1158 = cos(v1156);
    p1173 = mad(v1158, v346, (-(v1157 * v351)));
    p1174 = mad(v1158, v351, (v1157 * v346));
  }
  // 1172
  if (((24.0 == asfloat(v551.w)) && (24.0 == asfloat(v551.z))))
  {
    // 1346
    p1348 = 0.5;
    p1349 = 0.0;
    p1350 = 0.0;
  }
  else
  {
    // 1180
    float v1185 = (asfloat(v551.z) * i.t9);
    float v1189 = (asfloat(v551.w) * i.t9);
    float v1196 = mad(((asfloat(v556.x) < 0.0) ? 0.0 : 1.0), (asfloat(v556.x) - v1050.x), v1050.x);
    if ((asfloat(v556.y) >= 0.0))
    {
      // 1214
      p1216 = v556.y;
    }
    else
    {
      // 1197
      uint v1199 = ((uint)v1144 << 1u);
      uint4 v1201 = H_CB(min(v228, 0xf423fu))[(v229 + 41u)];
      uint v1213 = asuint((float)(((ubfe(2u, v1199, v1201.y) << 2u) | ubfe(2u, v1199, v1201.x)) | (ubfe(2u, v1199, v1201.z) << 4u)));
      p1216 = v1213;
    }
    // 1215
    float v1223 = (v1185 * p1173);
    float v1229 = (v1189 * p1174);
    float v1231 = round(trunc(asfloat(p1216)));
    if ((asfloat(v556.z) == 0.0))
    {
      // 1318
      float4 v1319 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3(v1223, v1229, v1231));
      p1324 = v1319.x;
      p1325 = v1319.y;
      p1326 = v1319.z;
    }
    else
    {
      // 1234
      uint v1241 = QuadReadLaneAt(asuint(v1223), 2u);
      uint v1242 = QuadReadLaneAt(asuint(v1229), 1u);
      float4 v1249 = H_2DA(min(Uload1(t252, (v18 + 632u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float3(((v1223 == 0.0) ? 0.0 : (0.02 * v1223)), ((v1229 == 0.0) ? 0.0 : (0.02 * v1229)), 0.0), 0.0);
      uint v1251 = QuadReadLaneAt(asuint(v1223), 0u);
      uint v1252 = QuadReadLaneAt(asuint(v1223), 1u);
      float v1255 = (asfloat(v1241) - asfloat(v1251));
      float v1257 = (asfloat(v1252) - asfloat(v1251));
      uint v1258 = QuadReadLaneAt(asuint(v1229), 0u);
      uint v1259 = QuadReadLaneAt(asuint(v1229), 2u);
      float v1262 = (asfloat(v1242) - asfloat(v1258));
      float v1264 = (asfloat(v1259) - asfloat(v1258));
      float v1267 = ((v1249.x == 0.0) ? 0.0 : (8.0 * v1249.x));
      float v1268 = frac(v1267);
      float v1271 = floor(v1267);
      float v1275 = (1.0 + v1271);
      float v1278 = mad(0.4774648, v1271, (-trunc(((v1271 == 0.0) ? 0.0 : (0.4774648 * v1271)))));
      float v1285 = sin(((v1278 - round(v1278)) * 6.2831855));
      float v1288 = mad(0.4774648, v1275, (-trunc(((v1275 == 0.0) ? 0.0 : (0.4774648 * v1275)))));
      float v1292 = sin(((v1288 - round(v1288)) * 6.2831855));
      float4 v1295 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(75u), float3((v1285 + v1223), (v1285 + v1229), v1231), float2(v1257, v1262), float2(v1255, v1264));
      float4 v1301 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(75u), float3((v1292 + v1223), (v1292 + v1229), v1231), float2(v1257, v1262), float2(v1255, v1264));
      float v1313 = mad((-0.1), (((((v1295.x + v1295.z) + v1295.y) - v1301.z) - v1301.x) - v1301.y), ((v1268 >= 1.0) ? 0.99999994 : v1268));
      float v1314 = saturate(v1313);
      p1324 = mad((v1301.x - v1295.x), v1314, v1295.x);
      p1325 = mad((v1301.y - v1295.y), v1314, v1295.y);
      p1326 = mad((v1301.z - v1295.z), v1314, v1295.z);
    }
    // 1323
    float v1327 = mad(p1324, 2.0, (-1.0));
    float v1333 = (asfloat(v551.y) * v1196);
    float v1335 = mad(p1325, 2.0, (-1.0));
    p1348 = mad(((-0.5) + p1326), v1196, 0.5);
    p1349 = (v1333 * v1335);
    p1350 = (v1333 * v1327);
  }
  // 1347
  float v1351 = mad(v1036.y, 2.0, (-1.0));
  float v1363 = (2.0 + mad(mad(v1036.x, 2.0, (-1.0)), (-p1350), (-(v1351 * p1349))));
  float v1364 = mad(((-0.5) + v1036.y), v1363, p1349);
  float v1365 = mad(((-0.5) + v1036.x), v1363, p1350);
  bool v1369 = ((asfloat(v306.w) < 1.0) || (asfloat(v306.w) > 1.0));
  bool v1373 = ((int)Uload1(t252, (v28 + 12u)).x < (int)0u);
  uint v1375 = (Uload1(t252, (v28 + 12u)).x << 4u);
  uint v1383 = (v1373 ? v1375 : Uload1(t253, (min(Uload1(t252, (v28 + 12u)).x, 0x1fffffu) << 2u)).x);
  if (v1373)
  {
    // 1406
    uint v1407 = min(v1375, 0xae00000u);
    float4 v1409 = Fload4(t246, (v1407 + 16u));
    float4 v1415 = Fload4(t246, (v1407 + 32u));
    float4 v1421 = Fload1(t246, (v1407 + 48u));
    float4 v1424 = Fload4(t246, (v1407 + 68u));
    p1430 = v1415.z;
    p1431 = v1415.w;
    p1432 = v1415.x;
    p1433 = v1415.y;
    p1434 = v1421.x;
    p1435 = v1424.x;
    p1436 = v1424.y;
    p1437 = v1424.z;
    p1438 = v1424.w;
    p1439 = v1409.x;
    p1440 = v1409.y;
    p1441 = v1409.z;
    p1442 = v1409.w;
  }
  else
  {
    // 1384
    float4 v1389 = Fload4(H_Raw(min((v1373 ? 0x9423fu : Uload1(t252, (v28 + 12u)).x), 0xf423fu)), (v1383 + 32u));
    float4 v1394 = Fload1(H_Raw(min((v1373 ? 0x9423fu : Uload1(t252, (v28 + 12u)).x), 0xf423fu)), (48u + v1383));
    float4 v1396 = Fload4(H_Raw(min((v1373 ? 0x9423fu : Uload1(t252, (v28 + 12u)).x), 0xf423fu)), (68u + v1383));
    float4 v1401 = Fload4(H_Raw(min((v1373 ? 0x9423fu : Uload1(t252, (v28 + 12u)).x), 0xf423fu)), (16u + v1383));
    p1430 = v1389.z;
    p1431 = v1389.w;
    p1432 = v1389.x;
    p1433 = v1389.y;
    p1434 = v1394.x;
    p1435 = v1396.x;
    p1436 = v1396.y;
    p1437 = v1396.z;
    p1438 = v1396.w;
    p1439 = v1401.x;
    p1440 = v1401.y;
    p1441 = v1401.z;
    p1442 = v1401.w;
  }
  // 1429
  float v1457 = (v1369 ? (asfloat(v306.w) * v1364) : v1364);
  float v1458 = ((v237.y == 0x3f800000u) ? i.t6.y : i.t8.y);
  float v1466 = sqrt(max(0.0001, mad((-v1365), v1365, mad((-v1364), v1364, 1.0))));
  float v1467 = (v1369 ? (asfloat(v306.w) * v1365) : v1365);
  float v1469 = mad(v1467, ((v237.y == 0x3f800000u) ? i.t5.y : i.t7.y), (v1457 * v1458));
  float v1470 = ((v237.y == 0x3f800000u) ? i.t6.x : i.t8.x);
  float v1475 = ((v237.y == 0x3f800000u) ? i.t6.z : i.t8.z);
  float v1482 = mad(v1467, ((v237.y == 0x3f800000u) ? i.t5.x : i.t7.x), (v1457 * v1470));
  float v1484 = mad(v1467, ((v237.y == 0x3f800000u) ? i.t5.z : i.t7.z), (v1457 * v1475));
  uint4 v1486 = H_CB(min(v228, 0xf423fu))[(v229 + 24u)];
  float v1491 = mad(v1466, i.t4.y, v1469);
  uint4 v1493 = H_CB(min(v228, 0xf423fu))[(v229 + 40u)];
  float v1495 = mad(v1466, i.t4.x, v1482);
  float v1496 = mad(v1466, i.t4.z, v1484);
  float v1508 = finite(rsqrt(mad(v1496, v1496, mad(v1495, v1495, (v1491 * v1491)))));
  float v1513 = (v1491 * v1508);
  float v1517 = (v1495 * v1508);
  float v1521 = (v1496 * v1508);
  float v1524 = (v1050.z + v1050.z);
  float v1539 = mad((0.5 * saturate(mad(p1348, 2.0, (-1.0)))), asfloat(v1132.z), mad(asfloat(v1132.y), saturate(mad(p1348, (-2.0), 1.0)), v1140));
  float v1540 = saturate(v1539);
  float v1545 = mad((i.pos.y + i.pos.y), p1438, (-1.0));
  float v1550 = (1.0 - mad((-v928), v1521, mad((-v924), v1517, ((-v920) * v1513))));
  float v1551 = saturate(v1550);
  float v1552 = (v1551 * v1551);
  float v1554 = mad(mad(mad((1.0 - v1050.z), (-2.0), 0.0), (1.0 - p1348), mad((-v1524), p1348, 1.0)), ((0.5 > v1050.z) ? 0.0 : 1.0), mad(v1524, p1348, (-v1050.z)));
  float v1555 = mad((i.pos.x + i.pos.x), p1437, (-1.0));
  float v1571 = (v1552 * v1552);
  float v1584 = (asfloat(v336.y) * mad(asfloat(v1493.w), v1554, ((-0.49411765) + v1050.z)));
  float v1585 = (p1434 + mad(v1555, p1430, (-(p1431 * v1545))));
  float v1586 = (p1433 + mad(v1555, p1442, (-(p1432 * v1545))));
  float v1587 = (p1441 + mad(v1555, p1439, (-(p1440 * v1545))));
  float v1588 = mad((v1571 * v1571), (v1552 * mad(v1540, (asfloat(v336.w) + 1.0), (-v1540))), v1540);
  if (((asfloat(v1486.w) < 1.0) || (asfloat(v1486.w) > 1.0)))
  {
    // 1677
    p1679 = i.t3.z;
    p1680 = i.t3.x;
    p1681 = i.t3.y;
    p1682 = v1585;
    p1683 = v1586;
    p1684 = v1587;
  }
  else
  {
    // 1589
    float v1596 = mad(v928, v1521, mad(v924, v1517, (v920 * v1513)));
    uint4 v1600 = H_CB(min(v228, 0xf423fu))[(v229 + 23u)];
    float v1603 = finite(1.0 / asfloat(v1600.w));
    float v1607 = mad((-(v1603 * v1603)), mad((-v1596), v1596, 1.0), 1.0);
    float v1610 = mad(v1596, v1603, sqrt(v1607));
    float v1629 = ((0.0 <= v1607) ? mad(v1603, v920, (-(v1610 * v1513))) : 0.0);
    float v1630 = ((0.0 <= v1607) ? mad(v1603, v924, (-(v1610 * v1517))) : 0.0);
    float v1631 = ((0.0 <= v1607) ? mad(v1603, v928, (-(v1610 * v1521))) : 0.0);
    float v1638 = mad(v1631, i.t4.z, mad(v1630, i.t4.x, (v1629 * i.t4.y)));
    float v1642 = mad((-(asfloat(v1600.w) * asfloat(v1600.w))), mad((-v1638), v1638, 1.0), 1.0);
    float v1645 = mad(asfloat(v1600.w), v1638, sqrt(v1642));
    float v1653 = ((0.0 <= v1642) ? mad(v1630, asfloat(v1600.w), (-(v1645 * i.t4.x))) : 0.0);
    float v1665 = ((0.0 <= v1642) ? mad(v1629, asfloat(v1600.w), (-(v1645 * i.t4.y))) : 0.0);
    float v1666 = ((0.0 <= v1642) ? mad(v1631, asfloat(v1600.w), (-(v1645 * i.t4.z))) : 0.0);
    float v1669 = mad(v1666, v1666, mad(v1653, v1653, (v1665 * v1665)));
    p1679 = (i.t3.z + i.t3.z);
    p1680 = (i.t3.x + i.t3.x);
    p1681 = (i.t3.y + i.t3.y);
    p1682 = (((0.0 < v1669) || (0.0 > v1669)) ? v1666 : v1631);
    p1683 = (((0.0 < v1669) || (0.0 > v1669)) ? v1665 : v1629);
    p1684 = (((0.0 < v1669) || (0.0 > v1669)) ? v1653 : v1630);
  }
  // 1678
  bool v1694 = ((int)Uload1(t252, (v28 + 20u)).x < (int)0u);
  uint v1699 = (Uload1(t252, (v28 + 20u)).x + 1u);
  uint v1706 = (v1694 ? (((Uload1(t252, (v28 + 20u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v1699, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v1699 : 0xf423eu));
  uint v1707 = (v1694 ? (Uload1(t252, (v28 + 20u)).x & 2047u) : 0u);
  uint4 v1712 = H_CB(min(v1706, 0xf423fu))[(v1707 + 12u)];
  uint4 v1717 = H_CB(min(v228, 0xf423fu))[(v229 + 22u)];
  uint4 v1827 = H_CB(min(v228, 0xf423fu))[(v229 + 18u)];
  uint4 v1833 = H_CB(min(v228, 0xf423fu))[(v229 + 19u)];
  uint4 v1839 = H_CB(min(v228, 0xf423fu))[(v229 + 20u)];
  uint4 v1845 = H_CB(min(v228, 0xf423fu))[(v229 + 21u)];
  uint v2042 = 0;
  float v2503 = 0;
  float v2530 = 0;
  float v2531 = 0;
  float v2536 = 0;
  float v2537 = 0;
  bool v3247 = false;
  float v3249 = 0;
  float v3289 = 0;
  float v3290 = 0;
  float v3291 = 0;
  {
    float v1685 = (20.0 * i.color3.w);
    float v1687 = ((i.color3.w == 0.0) ? 0.0 : v1685);
    uint v1725 = (uint)(int)((0.025 > mad((-0.05), trunc(v1685), i.color3.w)) ? floor(v1687) : ceil(v1687));
    float v1727 = (p1679 - asfloat(v1712.z));
    float v1729 = round(asfloat(v1717.w));
    float v1731 = (p1681 - asfloat(v1712.y));
    float v1733 = (p1680 - asfloat(v1712.x));
    if (((1.0 < v1729) || (1.0 > v1729)))
    {
      // 1741
      uint4 v1743 = H_CB(min(v228, 0xf423fu))[(v229 + 21u)];
      p1746 = v1743.y;
    }
    else
    {
      // 1738
      p1746 = asuint((1.0 - i.t2.y));
    }
    // 1745
    uint v1750 = asuint(((i.color3.y == 0.0) ? 0.0 : (5.0 * i.color3.y)));
    if ((1.0 == v1729))
    {
      // 1755
      p1757 = v1750;
    }
    else
    {
      // 1751
      uint4 v1753 = H_CB(min(v228, 0xf423fu))[(v229 + 21u)];
      p1757 = v1753.x;
    }
    // 1756
    float v1764 = (asfloat(p1757) * asfloat(p1746));
    if ((1.0 == v1729))
    {
      // 1771
      p1781 = (float)(int)(1u + (uint)((int)(uint)(int)round(((i.color3.x == 0.0) ? 0.0 : (255.0 * i.color3.x))) >> 2u));
    }
    else
    {
      // 1765
      p1781 = (1.0 + round(((i.color3.x == 0.0) ? 0.0 : (31.875 * i.color3.x))));
    }
    // 1780
    float v1783 = (float)(int)v1725;
    float v1784 = (float)(int)(uint)(int)p1781;
    float v1789 = (v1764 * v1784);
    if ((1.0 == v1729))
    {
      // 1794
      p1798 = asuint((1.0 - i.t2.y));
    }
    else
    {
      // 1790
      uint4 v1792 = H_CB(min(v228, 0xf423fu))[(v229 + 21u)];
      p1798 = v1792.y;
    }
    // 1797
    float v1804 = (asfloat(p1798) * v1783);
    if ((1.0 == v1729))
    {
      // 1817
      float v1818 = (1.0 - i.t2.y);
      p1825 = (v1818 * i.t2.x);
    }
    else
    {
      // 1805
      uint4 v1807 = H_CB(min(v228, 0xf423fu))[(v229 + 21u)];
      p1825 = (asfloat(v1807.z) * asfloat(v1807.y));
    }
    // 1824
    float v1854 = (v1789 * i.t4.x);
    float v1858 = (v1789 * i.t4.y);
    float v1862 = (v1789 * i.t4.z);
    float v1867 = (v1804 * i.t22.x);
    float v1871 = (v1804 * i.t22.y);
    float v1875 = (v1804 * i.t22.z);
    float v1876 = (0.5 - i.t1.x);
    float v1877 = ((-0.5) + i.t1.y);
    float v1879 = round(asfloat(v1839.w));
    float v1884 = (v1879 * p1825);
    float v1890 = (v1884 * (-i.t23.x));
    float v1895 = (v1884 * (-i.t23.y));
    float v1900 = (v1884 * (-i.t23.z));
    if ((1.0 == v1729))
    {
      // 1902
      p1906 = asuint((1.0 - i.t2.y));
    }
    else
    {
      // 1901
      p1906 = v1845.y;
    }
    // 1905
    float v1912 = (asfloat(p1906) * v1877);
    float v1913 = (v1783 * v1876);
    float v1916 = (((v1783 == 0.0) || (v1876 == 0.0)) ? 0.0 : v1913);
    float v1921 = (v1912 * i.t23.x);
    float v1925 = (v1912 * i.t23.y);
    float v1929 = (v1912 * i.t23.z);
    float v1933 = (v1916 * asfloat(p1906));
    float v1937 = (v1933 * i.t22.x);
    float v1940 = (v1933 * i.t22.y);
    float v1943 = (v1933 * i.t22.z);
    if ((1.0 == v1729))
    {
      // 1945
      p1949 = asuint((1.0 - i.t2.y));
    }
    else
    {
      // 1944
      p1949 = v1845.y;
    }
    // 1948
    if ((1.0 == v1729))
    {
      // 1951
      p1953 = v1750;
    }
    else
    {
      // 1950
      p1953 = v1845.x;
    }
    // 1952
    float v1961 = ((asfloat(p1949) * asfloat(p1953)) * 0.5);
    float v1965 = (v1961 * i.t4.x);
    float v1968 = (v1961 * i.t4.y);
    float v1971 = (v1961 * i.t4.z);
    if ((1.0 == v1729))
    {
      // 1978
      p1988 = (float)(int)(1u + (uint)((int)(uint)(int)round(((i.color3.x == 0.0) ? 0.0 : (255.0 * i.color3.x))) >> 2u));
    }
    else
    {
      // 1972
      p1988 = (1.0 + round(((i.color3.x == 0.0) ? 0.0 : (31.875 * i.color3.x))));
    }
    // 1987
    float v1993 = (float)(int)(uint)(int)p1988;
    float v1998 = mad((-v1965), v1993, ((v1733 - v1921) + v1937));
    float v2000 = mad((-v1968), v1993, ((v1731 - v1925) + v1940));
    float v2002 = mad((-v1971), v1993, ((v1727 - v1929) + v1943));
    if ((1.0 == v1729))
    {
      // 2004
      p2008 = asuint((1.0 - i.t2.y));
    }
    else
    {
      // 2003
      p2008 = v1845.y;
    }
    // 2007
    if ((1.0 == v1729))
    {
      // 2010
      p2012 = v1750;
    }
    else
    {
      // 2009
      p2012 = v1845.x;
    }
    // 2011
    float v2015 = (asfloat(p2012) * asfloat(p2008));
    if ((1.0 == v1729))
    {
      // 2017
      p2021 = asuint((1.0 - i.t2.y));
    }
    else
    {
      // 2016
      p2021 = v1845.y;
    }
    // 2020
    float v2024 = (asfloat(p2021) * v1877);
    float v2025 = (1.0 - i.t2.y);
    float v2030 = (v1913 * asfloat(p2021));
    float v2033 = finite(rsqrt(mad(p1682, p1682, mad(p1684, p1684, (p1683 * p1683)))));
    v2042 = ((1.0 == v1729) ? asuint(v2025) : v1845.y);
    uint v2043 = ((1.0 == v1729) ? v1750 : v1845.x);
    float v2044 = (-(asfloat(v1845.w) * v2015));
    float v2052 = (v2033 * p1684);
    float v2056 = (v2033 * p1683);
    float v2060 = (v2033 * p1682);
    float v2061 = (v1731 + mad(v2044, i.t4.y, mad(v2030, i.t22.y, (-(v2024 * i.t23.y)))));
    float v2062 = (v1727 + mad(v2044, i.t4.z, mad(v2030, i.t22.z, (-(v2024 * i.t23.z)))));
    float v2063 = (v1733 + mad(v2044, i.t4.x, mad(v2030, i.t22.x, (-(v2024 * i.t23.x)))));
    float v2066 = (asfloat(v2043) * asfloat(v2042));
    float v2070 = (((asfloat(v2043) == 0.0) || (asfloat(v2042) == 0.0)) ? 0.0 : v2066);
    if ((1.0 == v1729))
    {
      // 2077
      p2087 = (float)(int)(1u + (uint)((int)(uint)(int)round(((i.color3.x == 0.0) ? 0.0 : (255.0 * i.color3.x))) >> 2u));
    }
    else
    {
      // 2071
      p2087 = (1.0 + round(((i.color3.x == 0.0) ? 0.0 : (31.875 * i.color3.x))));
    }
    // 2086
    float v2089 = (float)(int)(uint)(int)p2087;
    float v2090 = (asfloat(v2042) * v1783);
    float v2093 = (v2025 * i.t2.x);
    float v2103 = finite(1.0 / (((asfloat(v2042) == 0.0) || (v1783 == 0.0)) ? 0.0 : v2090));
    float v2104 = finite(1.0 / (v2070 * v2089));
    float v2107 = (asfloat(v1845.y) * asfloat(v1845.z));
    float v2115 = (i.t22.x * v2103);
    float v2118 = (i.t22.y * v2103);
    float v2121 = (i.t22.z * v2103);
    float v2123 = ((-v1998) - asfloat(v1712.x));
    float v2127 = (v2104 * i.t4.x);
    float v2130 = (v2104 * i.t4.z);
    float v2133 = (v2104 * i.t4.y);
    float v2134 = ((1.0 == v1729) ? (((v2025 == 0.0) || (i.t2.x == 0.0)) ? 0.0 : v2093) : (((asfloat(v1845.y) == 0.0) || (asfloat(v1845.z) == 0.0)) ? 0.0 : v2107));
    float v2140 = ((-v2002) - asfloat(v1712.z));
    float v2151 = finite(1.0 / (v1879 * v2134));
    float v2158 = mad(v2127, v2052, mad(v2133, v2056, (v2130 * v2060)));
    float v2162 = (v2151 * (-i.t23.x));
    float v2165 = (v2151 * (-i.t23.y));
    float v2168 = (v2151 * (-i.t23.z));
    float v2170 = ((-v2000) - asfloat(v1712.y));
    float v2173 = mad(v2130, v2140, mad(v2133, v2170, (v2127 * v2123)));
    float v2178 = mad(v2115, v2123, mad(v2118, v2170, (v2121 * v2140)));
    float v2185 = mad(v2162, v2123, mad(v2165, v2170, (v2168 * v2140)));
    float v2192 = mad(v2168, v2060, mad(v2165, v2056, (v2162 * v2052)));
    float v2193 = mad(v2121, v2060, mad(v2118, v2056, (v2115 * v2052)));
    float v2197 = finite(rsqrt(mad(v2192, v2192, mad(v2158, v2158, (v2193 * v2193)))));
    float v2202 = (v2197 * v2158);
    float v2206 = (v2193 * v2197);
    float v2210 = (v2192 * v2197);
    float v2212 = finite(1.0 / v2202);
    // Through the room's box, half a unit about its middle: into it at `near`, out of it at `far`, both along the ray.
    const float3 at = float3(v2173, v2178, v2185), along = float3(v2202, v2206, v2210);
    const float3 low = (-0.5 - at) / along, high = (0.5 - at) / along, in_ = min(low, high), out_ = max(low, high);
    const float near = max(max(in_.x, in_.y), in_.z), far = min(min(out_.x, out_.y), out_.z);
    if (near < far)
    {
      const float3 enter = at + near * along, leave = at + far * along;
      // (The wall it leaves by: 0 and 1 across the first direction, 2 and 3 the third, 4 and 5 the second.)
      p2458 = out_.y == far ? (v2206 > 0.0 ? 4u : 5u) : out_.z == far ? (v2210 > 0.0 ? 2u : 3u) : (v2202 > 0.0 ? 1u : 0u);
      const float3 base = float3(v1998, v2000, v2002);
      const float3 first_ = float3(v1854, v1858, v1862);
      const float3 second_ = float3(v1867, v1871, v1875);
      const float3 third_ = float3(v1890, v1895, v1900);
      const float3 enters = base + enter.x * first_ + enter.y * second_ + enter.z * third_;
      const float3 leaves = base + leave.x * first_ + leave.y * second_ + leave.z * third_;
      const float3 eye = float3(asfloat(v1712.x), asfloat(v1712.y), asfloat(v1712.z));
      p2461 = enters.x; p2462 = enters.y; p2459 = enters.z;
      p2463 = leaves.x; p2464 = leaves.y; p2460 = leaves.z;
      p2465 = length(eye + enters);
      p2466 = length(eye + leaves);
    }
    else
    {
      p2458 = 6u;
      p2459 = p2460 = p2461 = p2462 = p2463 = p2464 = p2465 = p2466 = 0.0;
    }
    // 2457
    float v2471 = (-asfloat(v1712.z));
    float v2472 = (v2471 - v2062);
    float v2473 = (p2463 - v1998);
    float v2477 = (p2464 - v2000);
    float v2478 = (p2460 - v2002);
    float v2479 = (-asfloat(v1712.y));
    float v2480 = (v2479 - v2061);
    float v2482 = ((-asfloat(v1712.x)) - v2063);
    float v2496 = mad(v2471, v2130, mad((-v2063), v2127, mad((-v2061), v2133, (-(v2062 * v2130)))));
    v2503 = (p2466 - p2465);
    float v2506 = mad(v2478, i.t22.z, mad(v2477, i.t22.y, (v2473 * i.t22.x)));
    float v2507 = mad(v2478, i.t4.z, mad(v2477, i.t4.y, (v2473 * i.t4.x)));
    float v2509 = mad(v2127, asfloat(v1712.x), (-mad(v2479, v2133, v2496)));
    float v2511 = mad((-v2473), i.t23.x, mad((-v2477), i.t23.y, (-(i.t23.z * v2478))));
    uint v2512 = (uint)(int)round(asfloat(v1839.z));
    float v2516 = (v2509 * v2212);
    v2530 = mad(v2115, v2482, mad(v2118, v2480, mad(v2121, v2472, (v2206 * v2516))));
    v2531 = mad(v2162, v2482, mad(v2165, v2480, mad(v2168, v2472, (v2210 * v2516))));
    v2536 = (0.5 + v2530);
    v2537 = (0.5 - v2531);
    if (((int)v2512 < (int)1u))
    {
      // 2542
      p2547 = imax(1u, ((v2512 + v1725) + (uint)(-1)));
    }
    else
    {
      // 2540
      p2547 = (v1725 * v2512);
    }
    // 2546
    float v2548 = (float)(int)p2547;
    float v2550 = ((0u != p2547) ? v2548 : 1.0);
    float v2552 = finite(1.0 / v2550);
    uint v2553 = (uint)(int)v1879;
    float v2556 = (v2090 * 0.5);
    float v2561 = (v2556 * v2552);
    bool v2562 = (0.0 == mad((-2.0), trunc((0.5 * v2550)), v2550));
    if (v2562)
    {
      // 2564
      float v2565 = (v2561 + v2561);
      uint v2569 = asuint((1.0 / v2565));
      uint v2571 = ((asuint(v2565) & 0x7fffffu) | 0x800000u);
      float v2585 = ((float)(int)(v2571 * ((v2569 & 0x7fffffu) | 0x800000u)) * ((asfloat((v2569 & 0x7fffffffu)) * asfloat((asuint(v2565) & 0x7f800000u))) * 1.1920929e-7));
      uint v2588 = (v2569 - (uint)(int)round(v2585));
      uint v2592 = ((v2571 * ((v2588 & 0x7fffffu) | 0x800000u)) << 1u);
      uint v2600 = (((ubfe(8u, 23u, asuint(v2565)) - 1u) <= 250u) ? ((v2588 - (((int)v2592 > (int)v2571) ? 1u : 0u)) + (((int)v2592 < (int)(0u - v2571)) ? 1u : 0u)) : v2569);
      float v2605 = mad((-trunc((v2506 * asfloat(v2600)))), v2565, v2506);
      float v2612 = ((0.0 > v2506) ? mad(v2605, asfloat(v2600), 1.0) : (v2605 * asfloat(v2600)));
      p2615 = mad(v2612, 2.0, (-1.0));
    }
    else
    {
      // 2563
      p2615 = v2561;
    }
    // 2614
    if (v2562)
    {
      // 2638
      p2640 = p2615;
    }
    else
    {
      // 2616
      float v2617 = finite(1.0 / p2615);
      float v2622 = (v2506 * v2617);
      uint v2634 = (((-1.0) > v2622) ? (uint)(int)ceil(((v2622 + (-1.0)) * 0.5)) : ((1.0 < v2622) ? (uint)(int)floor(((v2622 + 1.0) * 0.5)) : 0u));
      p2640 = (v2622 - (float)(int)(v2634 << 1u));
    }
    // 2639
    float v2644 = ((4u != p2458) ? ((5u != p2458) ? p2640 : (-1.0)) : 1.0);
    if ((1.0 == v1729))
    {
      // 2649
      p2657 = (float)(int)(1u + (uint)((int)(uint)(int)round((255.0 * i.color3.x)) >> 2u));
    }
    else
    {
      // 2645
      p2657 = (1.0 + round((31.875 * i.color3.x)));
    }
    // 2656
    uint v2658 = (uint)(int)p2657;
    float v2661 = ((0u != v2658) ? (float)(int)v2658 : 1.0);
    bool v2665 = (0.0 == mad((-2.0), trunc((0.5 * v2661)), v2661));
    if (v2665)
    {
      // 2667
      uint v2671 = asuint((1.0 / v2066));
      uint v2673 = ((asuint(v2066) & 0x7fffffu) | 0x800000u);
      float v2687 = ((float)(int)(v2673 * ((v2671 & 0x7fffffu) | 0x800000u)) * ((asfloat((v2671 & 0x7fffffffu)) * asfloat((asuint(v2066) & 0x7f800000u))) * 1.1920929e-7));
      uint v2690 = (v2671 - (uint)(int)round(v2687));
      uint v2694 = ((v2673 * ((v2690 & 0x7fffffu) | 0x800000u)) << 1u);
      uint v2702 = (((ubfe(8u, 23u, asuint(v2066)) - 1u) <= 250u) ? ((v2690 - (((int)v2694 > (int)v2673) ? 1u : 0u)) + (((int)v2694 < (int)(0u - v2673)) ? 1u : 0u)) : v2671);
      float v2707 = mad((-trunc((v2507 * asfloat(v2702)))), v2066, v2507);
      float v2714 = ((0.0 > v2507) ? mad(v2707, asfloat(v2702), 1.0) : (v2707 * asfloat(v2702)));
      p2718 = asuint(mad(v2714, 2.0, (-1.0)));
      p2719 = v2702;
    }
    else
    {
      // 2666
      p2718 = v2043;
      p2719 = v2042;
    }
    // 2717
    if (v2665)
    {
      // 2753
      p2755 = p2718;
    }
    else
    {
      // 2720
      float v2724 = ((asfloat(p2719) == 0.0) ? 0.0 : (0.5 * asfloat(p2719)));
      float v2731 = finite(1.0 / (v2724 * asfloat(p2718)));
      float v2736 = (v2507 * v2731);
      uint v2748 = (((-1.0) > v2736) ? (uint)(int)ceil(((v2736 + (-1.0)) * 0.5)) : ((1.0 < v2736) ? (uint)(int)floor(((v2736 + 1.0) * 0.5)) : 0u));
      p2755 = asuint((v2736 - (float)(int)(v2748 << 1u)));
    }
    // 2754
    float v2756 = (float)(int)v2553;
    float v2760 = ((0u != v2553) ? v2756 : 1.0);
    uint v2764 = ((1u != p2458) ? ((0u != p2458) ? p2755 : 0xbf800000u) : 0x3f800000u);
    float v2765 = mad((-2.0), trunc((0.5 * v2760)), v2760);
    if (((0.0 < v2765) || (0.0 > v2765)))
    {
      // 2819
      float v2822 = finite(1.0 / (0.5 * ((1.0 == v1729) ? v2093 : v2107)));
      float v2827 = (v2511 * v2822);
      uint v2839 = (((-1.0) > v2827) ? (uint)(int)ceil(((v2827 + (-1.0)) * 0.5)) : ((1.0 < v2827) ? (uint)(int)floor(((v2827 + 1.0) * 0.5)) : 0u));
      p2844 = (v2827 - (float)(int)(v2839 << 1u));
    }
    else
    {
      // 2769
      float v2770 = ((1.0 == v1729) ? v2093 : v2107);
      uint v2773 = asuint((1.0 / v2770));
      uint v2775 = ((asuint(v2770) & 0x7fffffu) | 0x800000u);
      float v2789 = ((float)(int)(v2775 * ((v2773 & 0x7fffffu) | 0x800000u)) * ((asfloat((v2773 & 0x7fffffffu)) * asfloat((asuint(v2770) & 0x7f800000u))) * 1.1920929e-7));
      uint v2792 = (v2773 - (uint)(int)round(v2789));
      uint v2796 = ((v2775 * ((v2792 & 0x7fffffu) | 0x800000u)) << 1u);
      uint v2804 = (((ubfe(8u, 23u, asuint(v2770)) - 1u) <= 250u) ? ((v2792 - (((int)v2796 > (int)v2775) ? 1u : 0u)) + (((int)v2796 < (int)(0u - v2775)) ? 1u : 0u)) : v2773);
      float v2810 = mad((-trunc((v2511 * asfloat(v2804)))), v2770, v2511);
      float v2817 = ((0.0 > v2511) ? mad(v2810, asfloat(v2804), 1.0) : (v2810 * asfloat(v2804)));
      p2844 = mad(v2817, 2.0, (-1.0));
    }
    // 2843
    float v2848 = ((3u != p2458) ? ((2u != p2458) ? p2844 : 1.0) : (-1.0));
    if ((1.0 == v1729))
    {
      // 2852
      p2859 = (float)(3u & (uint)(int)round((255.0 * i.color3.x)));
    }
    else
    {
      // 2849
      p2859 = round((3.0 * i.color3.y));
    }
    // 2858
    uint v2860 = (uint)(int)p2859;
    float v2865 = (v2548 * v2536);
    float v2870 = (v2756 * v2537);
    float v2871 = (float)(int)v2860;
    float v2872 = frac(v2865);
    float v2874 = ((v2872 >= 1.0) ? 0.99999994 : v2872);
    float v2878 = mad(0.25, v2871, (-trunc((0.25 * v2871))));
    float v2881 = ((v2878 - round(v2878)) * 6.2831855);
    float v2882 = sin(v2881);
    float v2884 = frac(v2870);
    float v2887 = (((v2884 >= 1.0) ? 0.99999994 : v2884) * 0.5);
    float v2888 = cos(v2881);
    uint v2895 = (uint)(int)round((255.0 * i.color3.z));
    float v2909 = mad(v2888, asfloat(v2764), (-(v2882 * v2644)));
    float v2911 = mad(v2882, asfloat(v2764), (v2888 * v2644));
    float v2914 = mad(v2888, v2507, (-(v2882 * v2506)));
    float v2915 = mad(v2882, v2507, (v2888 * v2506));
    if ((255u != v2895))
    {
      // 2918
      uint v2922 = (imul64(0x88888889u, v2895).x + v2895);
      uint v2929 = (uint)(int)floor((((int)151u > (int)v2895) ? (float)(int)((uint)((int)v2922 >> 3u) + (v2922 >> 31u)) : 9.0));
      uint v2931 = (v2929 + (v2929 >> 31u));
      p2941 = 0u;
      p2942 = (uint)(int)(1.0 + (float)(int)(uint)((int)v2931 >> 1u));
      p2943 = ((1u == (v2929 - ((uint)(-2) & v2931))) ? 1u : 0u);
    }
    else
    {
      // 2917
      p2941 = (uint)(-1);
      p2942 = 0u;
      p2943 = 0u;
    }
    // 2940
    if ((asfloat(v1486.w) == 1.0))
    {
      // 2945
      if (((asfloat(v1486.y) < 1.0) || (asfloat(v1486.y) > 1.0)))
      {
        // 2968
        p2970 = v1486.x;
      }
      else
      {
        // 2950
        bool v2953 = ((1.0 >= v1027.w) && (0.15686 <= v1027.w));
        float v2954 = ((-0.15686) + v1027.w);
        float v2955 = ((0.15686 <= v1027.w) ? 1.0 : 0.0);
        float v2960 = log2((v2953 ? ((v2954 == 0.0) ? 0.0 : (1.1860427 * v2954)) : v2955));
        p2970 = asuint((v2953 ? saturate(exp2(((v2960 == 0.0) ? 0.0 : (0.45 * v2960)))) : v2955));
      }
      // 2969
      if (((asfloat(v1486.z) < 1.0) || (asfloat(v1486.z) > 1.0)))
      {
        // 2991
        p2993 = p2970;
      }
      else
      {
        // 2975
        float v2979 = log2(v1024);
        float v2986 = (((1.0 >= v1024) && (0.0 <= v1024)) ? saturate(exp2(((v2979 == 0.0) ? 0.0 : (0.45 * v2979)))) : ((0.0 <= v1024) ? 1.0 : 0.0));
        p2993 = asuint(saturate((v2986 + asfloat(p2970))));
      }
      // 2992
      float v3006 = trunc(((p2462 == 0.0) ? 0.0 : (0.03125 * p2462)));
      float v3007 = trunc(((p2464 == 0.0) ? 0.0 : (0.03125 * p2464)));
      float v3008 = trunc(((p2463 == 0.0) ? 0.0 : (0.03125 * p2463)));
      float v3009 = trunc(((p2461 == 0.0) ? 0.0 : (0.03125 * p2461)));
      uint4 v3015 = H_CB(min(v1706, 0xf423fu))[(v1707 + 13u)];
      uint4 v3021 = H_CB(min(v228, 0xf423fu))[(v229 + 25u)];
      uint4 v3024 = H_CB(min(v1706, 0xf423fu))[(v1707 + 10u)];
      float v3030 = (float)(int)ibfe(16u, 16u, v3015.w);
      float v3039 = (float)(int)ibfe(16u, 0u, v3015.w);
      float4 v3043 = Fload1(H_Raw(min((v1373 ? 0x9423fu : Uload1(t252, (v28 + 12u)).x), 0xf423fu)), v1383);
      float v3045 = mad(32.0, (v3007 - v3030), (mad((-32.0), v3007, p2464) - asfloat(v3015.y)));
      float v3046 = mad(32.0, (v3006 - v3030), (mad((-32.0), v3006, p2462) - asfloat(v3015.y)));
      float v3072 = mad((-mad(32.0, (v3009 - v3039), (mad((-32.0), v3009, p2461) - asfloat(v3015.x)))), asfloat(v3024.x), (-(asfloat(v3024.y) * v3046)));
      float v3075 = mad((-mad(32.0, (v3008 - v3039), (mad((-32.0), v3008, p2463) - asfloat(v3015.x)))), asfloat(v3024.x), (-(asfloat(v3024.y) * v3045)));
      float v3077 = finite(1.0 / asfloat(v3021.y));
      float v3080 = mad((-i.t3.z), asfloat(v3024.z), mad((-i.t3.x), asfloat(v3024.x), (-(asfloat(v3024.y) * i.t3.y))));
      float v3084 = mad((-(p2459 - asfloat(v3015.z))), asfloat(v3024.z), v3072);
      float v3090 = ((asfloat(p2993) == 0.0) ? 0.0 : (0.03141593 * asfloat(p2993)));
      float v3101 = (((asfloat(p2970) == 0.0) || (v3077 == 0.0)) ? 0.0 : (asfloat(p2970) * v3077));
      float v3106 = (((p1435 == 0.0) || (v3090 == 0.0)) ? 0.0 : (p1435 * v3090));
      float v3107 = max(0.0, (mad((-p1679), asfloat(v3024.z), mad((-p1680), asfloat(v3024.x), (-(asfloat(v3024.y) * p1681)))) - v3080));
      float v3108 = finite(1.0 / ((v3043.x == 0.0) ? 0.0 : (128.0 * v3043.x)));
      float v3109 = max(0.0, (mad((-(p2460 - asfloat(v3015.z))), asfloat(v3024.z), v3075) - v3084));
      float v3112 = ((v3101 == 0.0) ? 0.0 : (0.03141593 * v3101));
      float v3113 = max(3.5, v3080);
      float v3123 = (((p1435 == 0.0) || (v3112 == 0.0)) ? 0.0 : (p1435 * v3112));
      float v3124 = max(3.5, v3084);
      float v3125 = max((0.33333334 * v3107), (v3107 * v3107));
      float v3130 = (v3113 * v3108);
      float v3131 = max(((v3109 == 0.0) ? 0.0 : (0.33333334 * v3109)), (v3109 * v3109));
      float v3132 = mad(asfloat(p2970), v3077, (-0.8));
      float v3136 = (v3124 * v3108);
      float v3141 = (((v3123 == 0.0) || (v3125 == 0.0)) ? 0.0 : (v3123 * v3125));
      float v3146 = (((v3106 == 0.0) || (v3131 == 0.0)) ? 0.0 : (v3106 * v3131));
      float v3147 = ((-0.8) + asfloat(p2993));
      float v3157 = (v3101 * v3101);
      float v3163 = (asfloat(p2993) * asfloat(p2993));
      float v3179 = mad(saturate(((v3147 == 0.0) ? 0.0 : (9.999998 * v3147))), mad((-asfloat(p2993)), asfloat(p2993), asfloat(p2993)), v3163);
      float v3182 = mad(10.0, mad(saturate(((v3132 == 0.0) ? 0.0 : (9.999998 * v3132))), mad((-v3101), v3101, v3101), v3157), log2((((v3141 == 0.0) || (v3130 == 0.0)) ? 0.0 : (v3141 * v3130))));
      float v3185 = min(mad(10.0, v3179, log2((((v3146 == 0.0) || (v3136 == 0.0)) ? 0.0 : (v3146 * v3136)))), ((v3163 == 0.0) ? 0.0 : (10.0 * v3163)));
      p3189 = max(0.0, min(v3182, ((v3157 == 0.0) ? 0.0 : (10.0 * v3157))));
      p3190 = max(0.0, v3185);
    }
    else
    {
      // 2944
      p3189 = 0.0;
      p3190 = 0.0;
    }
    // 3188
    float v3197 = (mad((float)(1u ^ p2943), v2874, ((float)p2943 * (1.0 - v2874))) * 0.5);
    float v3198 = ddx_fine(v2865);
    float v3199 = QuadReadLaneAt(v3198, 0u);
    float v3200 = ddx_fine(v2870);
    float v3201 = QuadReadLaneAt(v3200, 0u);
    float v3202 = ddy_fine(v2865);
    float v3203 = QuadReadLaneAt(v3202, 0u);
    float v3204 = ddy_fine(v2870);
    float v3205 = QuadReadLaneAt(v3204, 0u);
    float v3208 = ((2u == p2942) ? (0.5 + v3197) : v3197);
    if ((2u == p2942))
    {
      // 3221
      p3223 = v3208;
      p3224 = v2887;
    }
    else
    {
      // 3209
      float v3211 = (0.5 + v2887);
      float v3212 = ((3u == p2942) ? v3211 : v2887);
      bool v3216 = (((int)3u < (int)p2942) && !(3u == p2942));
      p3223 = ((3u == p2942) ? v3208 : (v3216 ? (0.5 + v3208) : v3208));
      p3224 = ((3u == p2942) ? v3212 : (v3216 ? v3211 : v3212));
    }
    // 3222
    if ((asfloat(v1486.w) == 1.0))
    {
      // 3235
      float4 v3236 = H_2D(min((asuint(p190) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(67u), float2(p3223, p3224), float2(v3199, v3201), float2(v3203, v3205), int2(0, 0), p3190);
      p3242 = v3236.x;
      p3243 = v3236.y;
      p3244 = v3236.z;
      p3245 = v3236.w;
    }
    else
    {
      // 3229
      float4 v3230 = H_2D(min((asuint(p190) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(67u), float2(p3223, p3224), float2(v3199, v3201), float2(v3203, v3205));
      p3242 = v3230.x;
      p3243 = v3230.y;
      p3244 = v3230.z;
      p3245 = v3230.w;
    }
    // 3241
    v3247 = !((abs(v2531) < 0.5) && (abs(v2530) < 0.5));
    v3249 = ((v3247 || ((uint)(-1) == p2941)) ? 0.0 : p3245);
    uint v3256 = (uint)5.0;
    float v3266 = ((v3256 == 5u) ? (-0.99) : (((v3256 == 4u) || ((v3256 == 3u) || (v3256 == 2u))) ? 0.99 : ((v3256 == 1u) ? (-1.0) : 1.0)));
    float v3275 = ((v3256 == 5u) ? (-1.0) : ((v3256 == 4u) ? 1.0 : ((v3256 == 3u) ? (-0.99) : (((v3256 == 2u) || (v3256 == 1u)) ? 0.99 : (-0.99)))));
    float4 v3276 = H_Cube(min((asuint(p187) & 0x7ffffffu), 0x9423eu)).SampleLevel(s0, float3(v3266, (((v3256 == 5u) || (v3256 == 4u)) ? (-0.99) : ((v3256 == 3u) ? (-1.0) : ((v3256 == 2u) ? 1.0 : (-0.99)))), v3275), 0.0);
    v3289 = ((v3247 || ((uint)(-1) == p2941)) ? 0.0 : p3242);
    v3290 = ((v3247 || ((uint)(-1) == p2941)) ? 0.0 : p3243);
    v3291 = ((v3247 || ((uint)(-1) == p2941)) ? 0.0 : p3244);
    bool v3293 = ((0.01 > abs(((-0.4335) + v3276.z))) && ((0.01 > abs(((-0.4335) + v3276.y))) && (0.01 > abs(((-0.4335) + v3276.x)))));
    if (v3293)
    {
      // 3332
      p3334 = 0u;
    }
    else
    {
      // 3294
      bool v3305 = ((0.01 > abs(((-0.20898) + v3276.z))) && ((0.01 > abs(((-0.20898) + v3276.y))) && (0.01 > abs(((-0.20898) + v3276.x)))));
      if (v3305)
      {
        // 3326
        p3328 = (uint)(-1);
      }
      else
      {
        // 3306
        bool v3317 = ((0.01 > abs(((-0.03) + v3276.z))) && ((0.01 > abs(((-0.03) + v3276.y))) && (0.01 > abs(((-0.03) + v3276.x)))));
        if (v3317)
        {
          // 3325
          p3328 = (uint)(-2);
        }
        else
        {
          // 3318
          p3328 = (((0.01 > v3276.z) && ((0.01 > v3276.y) && (0.01 > v3276.x))) ? (uint)(-3) : 0u);
        }
      }
      // 3327
      uint v3329 = WaveReadLaneFirst(p3328);
      bool v3330 = IsHelperLane();
      p3334 = (v3330 ? p3328 : v3329);
    }
    // 3333
    // Both cube maps of the room are read along the same directions; what a pixel covers of a face is the same for both but
    // for their sizes. (Derivatives take the face by their own greatest part, as the console's instructions do.)
    const float3 dir = float3(v2909, v2911, v2848);
    const float3 across = float3(ddx_coarse(v2914), ddx_coarse(v2915), ddx_coarse(v2511)), down = float3(ddy_coarse(v2914), ddy_coarse(v2915), ddy_coarse(v2511));
    const float3 ga = on_face(across), gd = on_face(down);
    const bool deep = asfloat(v1486.w) == 1.0;
    const float bias = (float)(int)p3334 + p3190;
    const uint first = min((asuint(p191) & 0x7ffffffu), 0x9423eu), second = min((asuint(p187) & 0x7ffffffu), 0x9423eu);
    uint2 size; H_Cube(first).GetDimensions(size.x, size.y); const float size1 = (float)size.x;
    H_Cube(second).GetDimensions(size.x, size.y); const float size2 = (float)size.x;
    float spread = footprint(dir, ga, gd);
    float3 one = H_Cube(first).SampleLevel(H_Smp(67u), dir, room_lod(spread * size1, bias, deep)).xyz;
    float3 two = H_Cube(second).SampleLevel(H_Smp(67u), dir, room_lod(spread * size2, bias, deep)).xyz;
    if (deep && abs(v2848) == 1.0)
    {
      const uint odd = 1u & p2547, even = 1u ^ odd, turned = 0xfffffffdu & v2860;
      const float blur = saturate(0.1 * bias), edge = mad(blur, (-0.09000003), 0.99), inner = mad(blur, (-0.18000007), 0.98);
      const float whole = (float)(int)(uint)(int)mad(((float)odd * 2.0), floor((0.5 * v2548)), (float)(int)((p2547 - 1u) & (0u - even)));
      const float reach = (mad(0.5, (float)even, whole) * asfloat(v2042)) * 0.5, fall = 1.0 / (edge - inner);
      float3 one_b = one, two_b = two; float mix_ = 0.0;
      if (abs(v2915) < reach && abs(v2911) > edge && turned == 0u)
      {
        const float back = mad((abs(v2911) - edge), (-2.0), abs(v2911)), y = sign(v2911) * back;
        room_pair(first, second, float3(v2909, y, v2848), float3(v2909, -y, v2848), ga, gd, size1, size2, bias, one, two, one_b, two_b);
        mix_ = saturate(1.0 - fall * (back - inner));
      }
      if (abs(v2914) < reach && abs(v2909) > edge && turned == 1u)
      {
        const float back = mad((abs(v2909) - edge), (-2.0), abs(v2909)), x = sign(v2909) * back;
        room_pair(first, second, float3(x, v2911, v2848), float3(-x, v2911, v2848), ga, gd, size1, size2, bias, one, two, one_b, two_b);
        mix_ = saturate(1.0 - fall * (back - inner));
      }
      one = lerp(one, (one_b + one) * 0.5, mix_);
      two = lerp(two, (two_b + two) * 0.5, mix_);
    }
    p3993 = one.x;
    p3994 = one.y;
    p3995 = one.z;
    p4531 = two.x;
    p4532 = two.y;
    p4533 = two.z;
    // 4530
  }
  if ((0.0 != (((asfloat(v246.y) != 0.0) || !v418) ? v1027.w : v523.w)))
  {
    // 4541
    if (((asfloat(v1486.y) != 1.0) || !(asfloat(v1486.w) == 1.0)))
    {
      // 4817
      p4819 = v997;
      p4820 = v992;
      p4821 = v1010;
      p4822 = v523.w;
      p4823 = p619;
      p4824 = v653;
      p4825 = v651;
      p4826 = v652;
      p4827 = v902;
      p4828 = p865;
    }
    else
    {
      // 4546
      float4 v4547 = H_2D(min((asuint(p180) & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(75u), float2(v319, v320), p3189);
      if ((asfloat(v250.w) == 0.0))
      {
        // 4600
        p4602 = v250.z;
      }
      else
      {
        // 4552
        float v4554 = (1.0 - asfloat(v250.z));
        bool v4558 = ((int)Uload1(t252, (v18 + 200u)).x < (int)0u);
        uint v4568 = (v4558 ? (Uload1(t252, (v18 + 200u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 200u)).x, 0x1fffffu) << 2u)).x);
        float4 v4570 = Fload2(H_Raw(min((v4558 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (988u + v4568));
        float v4574 = finite(1.0 / (-v4570.x));
        float v4575 = (v539.y - v4570.x);
        float v4576 = finite(1.0 / v4570.y);
        float v4582 = saturate((v4575 * v4574));
        float v4587 = saturate((v4575 * v4576));
        float v4598 = mad((-max(((v4582 * v4582) * mad((-2.0), v4582, 3.0)), ((v4587 * v4587) * mad(v4587, (-2.0), 3.0)))), (asfloat(v250.w) * v4554), mad(asfloat(v250.w), v4554, asfloat(v250.z)));
        p4602 = asuint(v4598);
      }
      // 4601
      float v4609 = mad(v624, mad(v4547.z, v637, (-v4547.z)), v4547.z);
      float v4610 = mad(v624, mad(v4547.x, v635, (-v4547.x)), v4547.x);
      float v4611 = mad(v624, mad(v4547.y, v636, (-v4547.y)), v4547.y);
      if ((v548.w == 0u))
      {
        // 4628
        p4630 = v320;
        p4631 = v319;
      }
      else
      {
        // 4612
        float v4617 = mad(0.0027777776, asfloat(v548.w), (-trunc((0.0027777776 * asfloat(v548.w)))));
        float v4620 = ((v4617 - round(v4617)) * 6.2831855);
        float v4621 = sin(v4620);
        float v4622 = cos(v4620);
        p4630 = mad(v4622, v320, (v4621 * v319));
        p4631 = mad(v4622, v319, (-(v4621 * v320)));
      }
      // 4629
      if (v688)
      {
        // 4762
        p4764 = 0.0;
        p4765 = 0.0;
        p4766 = 0.5;
      }
      else
      {
        // 4632
        float v4633 = (asfloat(v543.z) * i.t9);
        float v4634 = (asfloat(v543.w) * i.t9);
        float v4641 = mad(((asfloat(v548.x) < 0.0) ? 0.0 : 1.0), (asfloat(v548.x) - v514.x), v514.x);
        if ((asfloat(v548.y) >= 0.0))
        {
          // 4659
          p4661 = v548.y;
        }
        else
        {
          // 4642
          uint v4644 = ((uint)v650 << 1u);
          uint4 v4646 = H_CB(min(v228, 0xf423fu))[(v229 + 36u)];
          uint v4658 = asuint((float)(((ubfe(2u, v4644, v4646.y) << 2u) | ubfe(2u, v4644, v4646.x)) | (ubfe(2u, v4644, v4646.z) << 4u)));
          p4661 = v4658;
        }
        // 4660
        float v4664 = (v4633 * p4631);
        float v4666 = (v4634 * p4630);
        float v4668 = round(trunc(asfloat(p4661)));
        if ((asfloat(v548.z) == 0.0))
        {
          // 4745
          float4 v4746 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3(v4664, v4666, v4668));
          p4751 = v4746.x;
          p4752 = v4746.y;
          p4753 = v4746.z;
        }
        else
        {
          // 4671
          uint v4674 = QuadReadLaneAt(asuint(v4664), 2u);
          uint v4675 = QuadReadLaneAt(asuint(v4666), 0u);
          uint v4676 = QuadReadLaneAt(asuint(v4666), 1u);
          float4 v4683 = H_2DA(min(Uload1(t252, (v18 + 632u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float3((0.02 * v4664), (0.02 * v4666), 0.0), 0.0);
          uint v4685 = QuadReadLaneAt(asuint(v4664), 0u);
          uint v4686 = QuadReadLaneAt(asuint(v4664), 1u);
          float v4689 = (asfloat(v4676) - asfloat(v4675));
          float v4692 = (asfloat(v4686) - asfloat(v4685));
          float v4694 = (asfloat(v4674) - asfloat(v4685));
          uint v4695 = QuadReadLaneAt(asuint(v4666), 2u);
          float v4697 = (asfloat(v4695) - asfloat(v4675));
          float v4698 = (8.0 * v4683.x);
          float v4699 = frac(v4698);
          float v4702 = floor(v4698);
          float v4704 = (1.0 + v4702);
          float v4707 = mad(0.4774648, v4702, (-trunc((0.4774648 * v4702))));
          float v4712 = sin(((v4707 - round(v4707)) * 6.2831855));
          float v4715 = mad(0.4774648, v4704, (-trunc((0.4774648 * v4704))));
          float v4719 = sin(((v4715 - round(v4715)) * 6.2831855));
          float4 v4722 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(75u), float3((v4712 + v4664), (v4712 + v4666), v4668), float2(v4692, v4689), float2(v4694, v4697));
          float4 v4728 = H_2DA(min((asuint(p184) & 0x7ffffffu), 0x9423eu)).SampleGrad(H_Smp(75u), float3((v4719 + v4664), (v4719 + v4666), v4668), float2(v4692, v4689), float2(v4694, v4697));
          float v4739 = mad((-0.1), (((((v4722.x + v4722.z) + v4722.y) - v4728.z) - v4728.x) - v4728.y), ((v4699 >= 1.0) ? 0.99999994 : v4699));
          float v4740 = saturate(v4739);
          p4751 = mad((v4728.x - v4722.x), v4740, v4722.x);
          p4752 = mad((v4728.y - v4722.y), v4740, v4722.y);
          p4753 = mad((v4728.z - v4722.z), v4740, v4722.z);
        }
        // 4750
        float v4757 = (asfloat(v543.y) * v4641);
        p4764 = (v4757 * mad(p4752, 2.0, (-1.0)));
        p4765 = (v4757 * mad(p4751, 2.0, (-1.0)));
        p4766 = mad(((-0.5) + p4753), v4641, 0.5);
      }
      // 4763
      float v4771 = (2.0 + mad(v880, (-p4765), (-(v876 * p4764))));
      float v4772 = mad(v881, v4771, p4764);
      float v4773 = mad(v882, v4771, p4765);
      float v4781 = (v907 ? (asfloat(v254.y) * v4772) : v4772);
      float v4784 = sqrt(max(0.0001, mad((-v4773), v4773, mad((-v4772), v4772, 1.0))));
      float v4785 = (v907 ? (asfloat(v254.y) * v4773) : v4773);
      float v4792 = mad(v4784, i.t4.y, mad(v4785, v975, (v4781 * v958)));
      float v4793 = mad(v4784, i.t4.x, mad(v4785, v977, (v4781 * v964)));
      float v4794 = mad(v4784, i.t4.z, mad(v4785, v979, (v4781 * v969)));
      float v4801 = mad(asfloat(v888.w), mad(mad(v878, (1.0 - p4766), mad((-v866), p4766, 1.0)), v883, mad(v866, p4766, (-v514.z))), v877);
      float v4802 = finite(rsqrt(mad(v4794, v4794, mad(v4793, v4793, (v4792 * v4792)))));
      p4819 = (v4793 * v4802);
      p4820 = (v4792 * v4802);
      p4821 = (v4794 * v4802);
      p4822 = v4547.w;
      p4823 = p4602;
      p4824 = v4609;
      p4825 = v4611;
      p4826 = v4610;
      p4827 = mad(asfloat(v297.w), v4801, v898);
      p4828 = p4766;
    }
    // 4818
    float v4846 = ((i.color1.y < p506) ? v509 : v558);
    float v4847 = mad((v1517 - p4819), v4846, p4819);
    float v4851 = mad((v1513 - p4820), v4846, p4820);
    uint4 v4854 = H_CB(min(v228, 0xf423fu))[(v229 + 23u)];
    float v4856 = mad((v1521 - p4821), v4846, p4821);
    float v4859 = mad(saturate(p4828), 2.0, (-1.0));
    uint v4864 = (uint)(int)asfloat(v4854.x);
    float v4869 = mad((float)(int)(1u - v4864), p506, (((0.0 < p506) || (0.0 > p506)) ? (float)(int)v4864 : 0.0));
    float v4880 = mad(mad(mad(saturate(p1348), 2.0, (-1.0)), asfloat(v1132.x), (-(asfloat(v630.x) * v4859))), p506, mad(v4859, asfloat(v630.x), 1.0));
    float v4888 = finite(rsqrt(mad(v4856, v4856, mad(v4847, v4847, (v4851 * v4851)))));
    p4906 = asuint((v4888 * v4847));
    p4907 = asuint((v4888 * v4851));
    p4908 = asuint((v4888 * v4856));
    p4909 = p4822;
    p4910 = v1588;
    p4911 = mad((v1062 - v568), p506, v568);
    p4912 = mad((v1043.x - v539.x), p506, v539.x);
    p4913 = asuint(mad((asfloat(p1113) - asfloat(p4823)), p506, asfloat(p4823)));
    p4914 = (v4880 * mad(v4869, (v1141 - p4824), p4824));
    p4915 = (v4880 * mad(v4869, (v1137 - p4825), p4825));
    p4916 = (v4880 * mad(v4869, (v1136 - p4826), p4826));
    p4917 = mad((((0.49411765 + asfloat(v336.z)) + v1584) - p4827), ((0.98 < v1027.w) ? 1.0 : 0.0), p4827);
  }
  else
  {
    // 4540
    p4906 = asuint(v997);
    p4907 = asuint(v992);
    p4908 = asuint(v1010);
    p4909 = v523.w;
    p4910 = v1024;
    p4911 = v568;
    p4912 = v539.x;
    p4913 = p619;
    p4914 = v653;
    p4915 = v651;
    p4916 = v652;
    p4917 = v902;
  }
  // 4905
  uint4 v4920 = H_CB(min(v228, 0xf423fu))[(v229 + 12u)];
  uint4 v4925 = H_CB(min(v228, 0xf423fu))[(v229 + 13u)];
  float4 v4940 = H_2D(min((asuint(p192) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(v319, v320));
  float4 v4950 = H_2D(min((asuint(p182) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float2(mad(asfloat(v4920.z), i.t0.z, asfloat(v4925.x)), (asfloat(v4925.y) + mad((-asfloat(v4920.w)), (1.0 - i.t0.w), 1.0))));
  float v4955 = (0.003921569 * (float)ubfe(8u, 16u, asuint(v456.x)));
  float v4959 = (asfloat(v246.z) * v4940.z);
  float v4960 = (asfloat(v246.z) * v4940.y);
  float v4961 = (asfloat(v246.z) * v4940.x);
  float v4962 = (v4950.w * i.color0.w);
  if ((1.0 > v4955))
  {
    // 4967
    p4969 = asuint(v4955);
  }
  else
  {
    // 4963
    uint4 v4965 = H_CB(min(v228, 0xf423fu))[(v229 + 10u)];
    p4969 = v4965.y;
  }
  // 4968
  uint4 v4971 = H_CB(min(v228, 0xf423fu))[(v229 + 10u)];
  if ((asfloat(v4971.z) == 0.0))
  {
    // 4983
    p4987 = (asfloat(p4969) * v4962);
  }
  else
  {
    // 4976
    p4987 = saturate((asfloat(v4971.w) * (((-1.0) + v4962) + asfloat(p4969))));
  }
  // 4986
  if (((0.0 < p4987) || (0.0 > p4987)))
  {
    // 4992
    float v4993 = (1.0 - p4987);
    uint4 v4995 = H_CB(min(v228, 0xf423fu))[(v229 + 11u)];
    float v5003 = (asfloat(v4995.y) * p4987);
    if ((asfloat(v4995.x) == 0.0))
    {
      // 5038
      p5040 = v4950.x;
      p5041 = v4950.y;
      p5042 = v4950.z;
    }
    else
    {
      // 5004
      float v5011 = mad(0.0721, p4914, mad(0.2125, p4916, (0.7154 * p4915)));
      float v5015 = mad((v5011 - p4916), v5003, p4916);
      float v5016 = mad((v5011 - p4915), v5003, p4915);
      float v5017 = mad((v5011 - p4914), v5003, p4914);
      p5040 = ((0.5 > v4950.x) ? (v4950.x * (v5015 + v5015)) : mad(mad((1.0 - v4950.x), (-2.0), 0.0), (1.0 - v5015), 1.0));
      p5041 = ((0.5 > v4950.y) ? (v4950.y * (v5016 + v5016)) : mad(mad((1.0 - v4950.y), (-2.0), 0.0), (1.0 - v5016), 1.0));
      p5042 = ((0.5 > v4950.z) ? (v4950.z * (v5017 + v5017)) : mad(mad((1.0 - v4950.z), (-2.0), 0.0), (1.0 - v5017), 1.0));
    }
    // 5039
    p5064 = saturate(mad(asfloat(v4995.z), p4987, p4910));
    p5065 = (mad((-asfloat(v4995.w)), p4987, 1.0) * p4911);
    p5066 = saturate(mad((-asfloat(v4920.y)), p4987, p4912));
    p5067 = (v4993 * v4960);
    p5068 = (v4993 * v4959);
    p5069 = mad((p5042 - p4914), v5003, p4914);
    p5070 = mad((p5041 - p4915), v5003, p4915);
    p5071 = mad((p5040 - p4916), v5003, p4916);
    p5072 = (v4993 * v4961);
  }
  else
  {
    // 4991
    p5064 = p4910;
    p5065 = p4911;
    p5066 = p4912;
    p5067 = v4960;
    p5068 = v4959;
    p5069 = p4914;
    p5070 = p4915;
    p5071 = p4916;
    p5072 = v4961;
  }
  // 5063
  bool v5076 = ((int)Uload1(t252, (v18 + 220u)).x < (int)0u);
  uint v5078 = (Uload1(t252, (v18 + 220u)).x << 4u);
  uint v5086 = (v5076 ? v5078 : Uload1(t253, (min(Uload1(t252, (v18 + 220u)).x, 0x1fffffu) << 2u)).x);
  if (((int)(Uload1(t252, (v18 + 220u)).x & Uload1(t252, (v28 + 4u)).x) < (int)0u))
  {
    // 5112
    uint v5113 = min(v5078, 0xae00000u);
    float4 v5115 = Fload4(t246, (v5113 + 304u));
    float4 v5121 = Fload2(t246, (v5113 + 320u));
    float4 v5125 = Fload1(t246, min(v32, 0xae00000u));
    p5128 = v5115.x;
    p5129 = v5115.y;
    p5130 = v5115.z;
    p5131 = v5115.w;
    p5132 = v5121.x;
    p5133 = v5121.y;
    p5134 = v5125.x;
  }
  else
  {
    // 5089
    bool v5090 = ((int)Uload1(t252, (v28 + 4u)).x < (int)0u);
    float4 v5102 = Fload4(H_Raw(min((v5076 ? 0x9423fu : Uload1(t252, (v18 + 220u)).x), 0xf423fu)), (304u + v5086));
    float4 v5107 = Fload2(H_Raw(min((v5076 ? 0x9423fu : Uload1(t252, (v18 + 220u)).x), 0xf423fu)), (320u + v5086));
    float4 v5110 = Fload1(H_Raw(min((v5090 ? 0x9423fu : Uload1(t252, (v28 + 4u)).x), 0xf423fu)), (v5090 ? v32 : Uload1(t253, (min(Uload1(t252, (v28 + 4u)).x, 0x1fffffu) << 2u)).x));
    p5128 = v5102.x;
    p5129 = v5102.y;
    p5130 = v5102.z;
    p5131 = v5102.w;
    p5132 = v5107.x;
    p5133 = v5107.y;
    p5134 = v5110.x;
  }
  // 5127
  float v5136 = (i.pos.w - p5130);
  float v5138 = finite(1.0 / (p5131 - p5130));
  float v5144 = (1.0 - sqrt(abs(p5132)));
  float v5146 = asfloat((isinf(v5138) ? (0x7fffffffu & asuint(v5138)) : asuint(v5138)));
  float v5152 = saturate((v5146 * v5136));
  if ((p5132 > 0.0))
  {
    // 5154
    p5157 = (1.0 / v5144);
  }
  else
  {
    // 5153
    p5157 = v5144;
  }
  // 5156
  float v5158 = (p5133 - v5152);
  float v5163 = (((v5158 == 0.0) || (p5157 == 0.0)) ? 0.0 : (v5158 * p5157));
  float v5167 = ((p5133 > v5152) ? (p5133 * v5152) : v5152);
  float v5169 = ((p5133 > v5152) ? (1.0 / (v5163 + v5152)) : v5163);
  float v5174 = (((v5167 == 0.0) || (v5169 == 0.0)) ? 0.0 : (v5167 * v5169));
  float v5177 = ((-1.0) + ((p5133 > v5152) ? v5174 : v5152));
  float v5179 = (1.0 - p5133);
  float v5187 = ((p5133 > v5152) ? v5174 : mad((((v5179 == 0.0) || (v5177 == 0.0)) ? 0.0 : (v5179 * v5177)), (1.0 / ((1.000001 - v5152) - v5163)), 1.0));
  float v5189 = saturate((1.0 - p5066));
  float v5192 = saturate(mad(0.04, asfloat(p4913), 0.04));
  float v5195 = (i.t3.x - asfloat(v1712.x));
  float v5196 = (i.t3.y - asfloat(v1712.y));
  float v5197 = mad(v5189, p5070, (-1.0));
  float v5198 = mad(v5189, p5069, (-1.0));
  float v5199 = mad((p5129 - p5128), saturate(v5187), p5128);
  float v5200 = (v5189 * p5070);
  float v5201 = (p5070 - v5192);
  float v5202 = (1.0 - p5134);
  float v5203 = mad(v5189, p5071, (-1.0));
  bool v5207 = ((int)Uload1(t252, (v18 + 200u)).x < (int)0u);
  uint v5209 = (Uload1(t252, (v18 + 200u)).x << 4u);
  uint v5217 = (v5207 ? v5209 : Uload1(t253, (min(Uload1(t252, (v18 + 200u)).x, 0x1fffffu) << 2u)).x);
  if (((int)(Uload1(t252, (v18 + 200u)).x & Uload1(t252, (v28 + 4u)).x) < (int)0u))
  {
    // 5249
    uint v5250 = min(v5209, 0xae00000u);
    float4 v5252 = Fload1(t246, (v5250 + 232u));
    float4 v5255 = Fload1(t246, (v5250 + 352u));
    float4 v5258 = Fload1(t246, (v5250 + 504u));
    float4 v5261 = Fload4(t246, (v5250 + 536u));
    float4 v5266 = Fload1(t246, (min(v32, 0xae00000u) + 12u));
    p5269 = v5252.x;
    p5270 = v5255.x;
    p5271 = v5258.x;
    p5272 = v5261.x;
    p5273 = v5261.w;
    p5274 = v5266.x;
  }
  else
  {
    // 5220
    bool v5221 = ((int)Uload1(t252, (v28 + 4u)).x < (int)0u);
    float4 v5237 = Fload1(H_Raw(min((v5207 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (232u + v5217));
    float4 v5239 = Fload1(H_Raw(min((v5207 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (352u + v5217));
    float4 v5241 = Fload1(H_Raw(min((v5207 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (504u + v5217));
    float4 v5243 = Fload1(H_Raw(min((v5207 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (536u + v5217));
    float4 v5245 = Fload1(H_Raw(min((v5207 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (548u + v5217));
    float4 v5247 = Fload1(H_Raw(min((v5221 ? 0x9423fu : Uload1(t252, (v28 + 4u)).x), 0xf423fu)), (12u + (v5221 ? v32 : Uload1(t253, (min(Uload1(t252, (v28 + 4u)).x, 0x1fffffu) << 2u)).x)));
    p5269 = v5237.x;
    p5270 = v5239.x;
    p5271 = v5241.x;
    p5272 = v5243.x;
    p5273 = v5245.x;
    p5274 = v5247.x;
  }
  // 5268
  float v5280 = (v5201 * p5066);
  float v5281 = (v5189 * p5071);
  float v5285 = (v5189 * p5069);
  float v5287 = (v5199 * ((-0.49411765) + p4917));
  float v5288 = ((p5071 - v5192) * p5066);
  float v5295 = (mad(asfloat(v1827.w), v5197, 1.0) * p5067);
  float v5297 = (mad(asfloat(v1827.w), v5198, 1.0) * p5068);
  float v5301 = (0.50392157 + (-f16tof32((asuint(p5271) >> 16u))));
  float v5306 = f16tof32((asuint(p5273) & 65535u));
  float4 v5316 = H_2D(min(Uload1(t252, (v18 + 392u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2(mad(p5272, v5195, 0.5), mad(p5272, v5196, 0.5)), 0.0);
  float v5318 = ((p5069 - v5192) * p5066);
  float v5321 = (0.003921569 * (float)(asuint(p5274) & 255u));
  float v5323 = (mad(asfloat(v1827.w), v5203, 1.0) * p5072);
  bool v5324 = (ubfe(1u, 11u, asuint(p5274)) == 1u);
  float v5327 = (-asfloat(v1827.w));
  float v5328 = mad(v5327, v5281, 1.0);
  float v5329 = mad(v5327, v5200, 1.0);
  float v5330 = mad((-v928), i.t4.z, mad((-v924), i.t4.x, ((-v920) * i.t4.y)));
  float v5331 = mad(v5327, v5285, 1.0);
  float v5334 = max(0.17364, v5330);
  float v5340 = ((max(min(v5316.x, v5306), min(max(v5316.x, v5306), f16tof32((asuint(p5273) >> 16u)))) * v5202) * saturate((1.5384616 * (i.t4.z - p5269))));
  float v5343 = max((v5340 * v5301), (v5324 ? 0.0 : (v5321 * v5301)));
  float v5350 = min(max(mad((-saturate((((-10.0) * v5343) + 1.0))), max(p5270, (v5324 ? v5321 : 0.0)), v5343), (-1.0)), 1.0);
  if ((asfloat(v1717.x) <= 0.0))
  {
    // 5373
    p5375 = v5323;
    p5376 = v5295;
    p5377 = v5297;
  }
  else
  {
    // 5351
    float v5353 = log2(saturate(v5330));
    float v5359 = exp2((((asfloat(v1717.x) == 0.0) || (v5353 == 0.0)) ? 0.0 : (asfloat(v1717.x) * v5353)));
    p5375 = (((v5359 == 0.0) || (v5323 == 0.0)) ? 0.0 : (v5359 * v5323));
    p5376 = (((v5359 == 0.0) || (v5295 == 0.0)) ? 0.0 : (v5359 * v5295));
    p5377 = (((v5359 == 0.0) || (v5297 == 0.0)) ? 0.0 : (v5359 * v5297));
  }
  // 5374
  float v5384 = max(0.0001, abs(mad(i.t4.z, v928, mad(i.t4.x, v924, (i.t4.y * v920)))));
  float v5392 = (asfloat(v1833.y) * p5065);
  float v5394 = max(0.0, mad(asfloat(v1833.z), p5065, asfloat(v1833.x)));
  float v5405 = finite(1.0 / asfloat(v1717.y));
  float v5408 = ((asfloat(v1839.x) > 0.0) ? (1.0 / v5384) : v5384);
  float v5409 = ((asfloat(v1839.y) < 0.0) ? v5394 : mad((v5394 - asfloat(v1839.y)), i.color0.w, asfloat(v1839.y)));
  float v5420 = mad(abs(asfloat(v1839.x)), (min(asfloat(v1833.w), (((v5408 == 0.0) || (v5409 == 0.0)) ? 0.0 : (v5408 * v5409))) - v5409), v5409);
  float v5423 = max(0.0, v5420);
  float v5430 = exp2(((((-1.442695) * asfloat(v1827.x)) * v5328) * v5423));
  float v5431 = asfloat((isinf(v5405) ? (0x7fffffffu & asuint(v5405)) : asuint(v5405)));
  float v5437 = saturate((v5431 * v3249));
  float v5438 = exp2(((((-1.442695) * asfloat(v1827.y)) * v5329) * v5423));
  float v5439 = exp2(((((-1.442695) * asfloat(v1827.z)) * v5331) * v5423));
  float v5444 = ((asfloat(v1717.y) < v3249) ? mad(exp2((22.9598 * v3249)), 0.00001156223, 0.9661614) : 1.0);
  float v5446 = finite(1.0 / asfloat(v1717.z));
  float v5448 = (1.0 - v5437);
  float v5453 = (v5444 * v5437);
  float v5454 = (v5437 * v3289);
  float v5455 = (v5437 * v3290);
  float v5456 = (v5437 * v3291);
  float4 v5464 = Fload1(H_Raw(min((v5207 ? 0x9423fu : Uload1(t252, (v18 + 200u)).x), 0xf423fu)), (996u + v5217));
  uint4 v5467 = H_CB(min(v228, 0xf423fu))[(v229 + 23u)];
  float v5471 = asfloat((isinf(v5446) ? (0x7fffffffu & asuint(v5446)) : asuint(v5446)));
  float v5479 = saturate((((-v5471) * v2503) + 1.0));
  float v5480 = (-(asfloat(v1845.w) * asfloat(v2042)));
  float v5487 = saturate(((v5480 * v5471) + 1.0));
  float v5490 = ((-0.025) + v5464.x);
  float v5496 = (asfloat(v5467.y) * v5453);
  float v5497 = mad((v5487 * v5487), v5490, 0.025);
  float v5498 = mad((v5479 * v5479), v5490, 0.025);
  float v5499 = mad(v5448, p3993, v5496);
  float v5500 = mad(v5448, p3994, v5496);
  float v5501 = mad(v5448, p3995, v5496);
  float v5502 = (v5454 * v5497);
  float v5503 = (v5455 * v5497);
  float v5504 = (v5456 * v5497);
  float v5505 = ((v5448 * p4531) * v5498);
  float v5506 = ((v5448 * p4532) * v5498);
  float v5507 = ((v5448 * p4533) * v5498);
  float v5508 = mad(v5448, p4531, v5454);
  float v5509 = mad(v5448, p4532, v5455);
  float v5510 = mad(v5448, p4533, v5456);
  if (((0.0 < p4909) ? v3247 : true))
  {
    // 5786
    p5788 = v5508;
    p5789 = v5509;
    p5790 = v5510;
    p5791 = v5499;
    p5792 = v5500;
    p5793 = v5501;
    p5794 = v5448;
  }
  else
  {
    // 5512
    if (((0.1 > v2536) ? !(0.1 > v2537) : true))
    {
      // 5544
      p5546 = v5508;
      p5547 = v5509;
      p5548 = v5510;
      p5549 = v5499;
      p5550 = v5500;
      p5551 = v5501;
      p5552 = v5448;
    }
    else
    {
      // 5517
      float v5518 = mad((-10.0), v2536, 1.0);
      float v5522 = mad((-10.0), v2537, 1.0);
      float v5523 = mad((p3993 - v5499), v5518, v5499);
      float v5524 = mad((p3994 - v5500), v5518, v5500);
      float v5527 = mad((p3995 - v5501), v5518, v5501);
      float v5530 = mad((p4531 - v5508), v5518, v5508);
      float v5531 = mad((p4532 - v5509), v5518, v5509);
      float v5533 = mad((p4533 - v5510), v5518, v5510);
      float v5534 = (p3995 - v5527);
      p5546 = mad((p4531 - v5530), v5522, v5530);
      p5547 = mad((p4532 - v5531), v5522, v5531);
      p5548 = mad((p4533 - v5533), v5522, v5533);
      p5549 = mad((p3993 - v5523), v5522, v5523);
      p5550 = mad((p3994 - v5524), v5522, v5524);
      p5551 = mad(v5534, v5522, v5527);
      p5552 = v5534;
    }
    // 5545
    if (((0.1 > v2536) && (0.1 > v2537)))
    {
      // 5785
      p5788 = p5546;
      p5789 = p5547;
      p5790 = p5548;
      p5791 = p5549;
      p5792 = p5550;
      p5793 = p5551;
      p5794 = p5552;
    }
    else
    {
      // 5554
      if (((0.9 < v2536) ? !(0.9 < v2537) : true))
      {
        // 5588
        p5590 = p5546;
        p5591 = p5547;
        p5592 = p5548;
        p5593 = p5549;
        p5594 = p5550;
        p5595 = p5551;
        p5596 = p5552;
      }
      else
      {
        // 5559
        float v5565 = mad((-10.0), (0.5 - v2530), 1.0);
        float v5569 = mad((-10.0), (0.5 + v2531), 1.0);
        float v5570 = mad((p3993 - p5549), v5565, p5549);
        float v5571 = mad((p3994 - p5550), v5565, p5550);
        float v5572 = mad((p3995 - p5551), v5565, p5551);
        float v5573 = mad((p4531 - p5546), v5565, p5546);
        float v5574 = mad((p4533 - p5548), v5565, p5548);
        float v5576 = mad((p4532 - p5547), v5565, p5547);
        float v5577 = (p3994 - v5571);
        p5590 = mad((p4531 - v5573), v5569, v5573);
        p5591 = mad((p4532 - v5576), v5569, v5576);
        p5592 = mad((p4533 - v5574), v5569, v5574);
        p5593 = mad((p3993 - v5570), v5569, v5570);
        p5594 = mad(v5577, v5569, v5571);
        p5595 = mad((p3995 - v5572), v5569, v5572);
        p5596 = v5577;
      }
      // 5589
      if (((0.9 < v2536) && (0.9 < v2537)))
      {
        // 5784
        p5788 = p5590;
        p5789 = p5591;
        p5790 = p5592;
        p5791 = p5593;
        p5792 = p5594;
        p5793 = p5595;
        p5794 = p5596;
      }
      else
      {
        // 5598
        if (((0.9 < v2536) ? ((0.9 < v2537) || ((0.1 > v2536) || !(0.1 > v2537))) : true))
        {
          // 5630
          p5632 = p5590;
          p5633 = p5591;
          p5634 = p5592;
          p5635 = p5593;
          p5636 = p5594;
          p5637 = p5595;
          p5638 = p5596;
        }
        else
        {
          // 5602
          float v5608 = mad((-10.0), (0.5 - v2530), 1.0);
          float v5611 = mad((-10.0), v2537, 1.0);
          float v5612 = mad((p3993 - p5593), v5608, p5593);
          float v5613 = mad((p3994 - p5594), v5608, p5594);
          float v5614 = mad((p3995 - p5595), v5608, p5595);
          float v5615 = mad((p4531 - p5590), v5608, p5590);
          float v5616 = mad((p4532 - p5591), v5608, p5591);
          float v5617 = mad((p4533 - p5592), v5608, p5592);
          float v5624 = (p4533 - v5617);
          p5632 = mad((p4531 - v5615), v5611, v5615);
          p5633 = mad((p4532 - v5616), v5611, v5616);
          p5634 = mad(v5624, v5611, v5617);
          p5635 = mad((p3993 - v5612), v5611, v5612);
          p5636 = mad((p3994 - v5613), v5611, v5613);
          p5637 = mad((p3995 - v5614), v5611, v5614);
          p5638 = v5624;
        }
        // 5631
        if (((0.9 < v2536) && ((0.9 < v2537) || (0.1 > v2537))))
        {
          // 5783
          p5788 = p5632;
          p5789 = p5633;
          p5790 = p5634;
          p5791 = p5635;
          p5792 = p5636;
          p5793 = p5637;
          p5794 = p5638;
        }
        else
        {
          // 5641
          if (((0.9 < v2536) || (((0.9 < v2537) && (0.1 > v2536)) ? (0.1 > v2537) : true)))
          {
            // 5673
            p5675 = p5632;
            p5676 = p5633;
            p5677 = p5634;
            p5678 = p5635;
            p5679 = p5636;
            p5680 = p5637;
            p5681 = p5638;
          }
          else
          {
            // 5645
            float v5646 = mad((-10.0), v2536, 1.0);
            float v5651 = mad((p3993 - p5635), v5646, p5635);
            float v5652 = mad((p3994 - p5636), v5646, p5636);
            float v5655 = mad((p3995 - p5637), v5646, p5637);
            float v5657 = mad((-10.0), (0.5 + v2531), 1.0);
            float v5658 = mad((p4531 - p5632), v5646, p5632);
            float v5659 = mad((p4532 - p5633), v5646, p5633);
            float v5661 = mad((p4533 - p5634), v5646, p5634);
            float v5663 = (p3995 - v5655);
            p5675 = mad((p4531 - v5658), v5657, v5658);
            p5676 = mad((p4532 - v5659), v5657, v5659);
            p5677 = mad((p4533 - v5661), v5657, v5661);
            p5678 = mad((p3993 - v5651), v5657, v5651);
            p5679 = mad((p3994 - v5652), v5657, v5652);
            p5680 = mad(v5663, v5657, v5655);
            p5681 = v5663;
          }
          // 5674
          if (((0.9 < v2536) ? ((0.9 < v2537) || (0.1 > v2537)) : ((0.9 < v2537) && (0.1 > v2536))))
          {
            // 5782
            p5788 = p5675;
            p5789 = p5676;
            p5790 = p5677;
            p5791 = p5678;
            p5792 = p5679;
            p5793 = p5680;
            p5794 = p5681;
          }
          else
          {
            // 5683
            if (((0.9 < v2536) || ((0.1 > v2536) || !(0.1 > v2537))))
            {
              // 5699
              p5701 = p5675;
              p5702 = p5676;
              p5703 = p5677;
              p5704 = p5678;
              p5705 = p5679;
              p5706 = p5680;
              p5707 = p5681;
            }
            else
            {
              // 5685
              float v5686 = mad((-10.0), v2537, 1.0);
              p5701 = mad((p4531 - p5675), v5686, p5675);
              p5702 = mad((p4532 - p5676), v5686, p5676);
              p5703 = mad((p4533 - p5677), v5686, p5677);
              p5704 = mad((p3993 - p5678), v5686, p5678);
              p5705 = mad((p3994 - p5679), v5686, p5679);
              p5706 = mad((p3995 - p5680), v5686, p5680);
              p5707 = v5686;
            }
            // 5700
            if (((0.1 > v2537) || ((0.9 < v2536) ? (0.9 < v2537) : ((0.9 < v2537) && (0.1 > v2536)))))
            {
              // 5781
              p5788 = p5701;
              p5789 = p5702;
              p5790 = p5703;
              p5791 = p5704;
              p5792 = p5705;
              p5793 = p5706;
              p5794 = p5707;
            }
            else
            {
              // 5710
              if (((0.9 < v2537) || !(0.1 > v2536)))
              {
                // 5727
                p5729 = p5701;
                p5730 = p5702;
                p5731 = p5703;
                p5732 = p5704;
                p5733 = p5705;
                p5734 = p5706;
                p5735 = p5707;
              }
              else
              {
                // 5713
                float v5714 = mad((-10.0), v2536, 1.0);
                p5729 = mad((p4531 - p5701), v5714, p5701);
                p5730 = mad((p4532 - p5702), v5714, p5702);
                p5731 = mad((p4533 - p5703), v5714, p5703);
                p5732 = mad((p3993 - p5704), v5714, p5704);
                p5733 = mad((p3994 - p5705), v5714, p5705);
                p5734 = mad((p3995 - p5706), v5714, p5706);
                p5735 = v5714;
              }
              // 5728
              if ((0.1 > v2536))
              {
                // 5780
                p5788 = p5729;
                p5789 = p5730;
                p5790 = p5731;
                p5791 = p5732;
                p5792 = p5733;
                p5793 = p5734;
                p5794 = p5735;
              }
              else
              {
                // 5736
                if (((0.9 < v2536) || !(0.9 < v2537)))
                {
                  // 5753
                  p5755 = p5729;
                  p5756 = p5730;
                  p5757 = p5731;
                  p5758 = p5732;
                  p5759 = p5733;
                  p5760 = p5734;
                  p5761 = p5735;
                }
                else
                {
                  // 5738
                  float v5744 = mad((-10.0), (0.5 + v2531), 1.0);
                  p5755 = mad((p4531 - p5729), v5744, p5729);
                  p5756 = mad((p4532 - p5730), v5744, p5730);
                  p5757 = mad((p4533 - p5731), v5744, p5731);
                  p5758 = mad((p3993 - p5732), v5744, p5732);
                  p5759 = mad((p3994 - p5733), v5744, p5733);
                  p5760 = mad((p3995 - p5734), v5744, p5734);
                  p5761 = v5744;
                }
                // 5754
                if ((0.9 < v2537))
                {
                  // 5779
                  p5788 = p5755;
                  p5789 = p5756;
                  p5790 = p5757;
                  p5791 = p5758;
                  p5792 = p5759;
                  p5793 = p5760;
                  p5794 = p5761;
                }
                else
                {
                  // 5762
                  if ((0.9 < v2536))
                  {
                    // 5764
                    float v5770 = mad((-10.0), (0.5 - v2530), 1.0);
                    p5788 = mad((p4531 - p5755), v5770, p5755);
                    p5789 = mad((p4532 - p5756), v5770, p5756);
                    p5790 = mad((p4533 - p5757), v5770, p5757);
                    p5791 = mad((p3993 - p5758), v5770, p5758);
                    p5792 = mad((p3994 - p5759), v5770, p5759);
                    p5793 = mad((p3995 - p5760), v5770, p5760);
                    p5794 = v5770;
                  }
                  else
                  {
                    // 5763
                    p5788 = p5755;
                    p5789 = p5756;
                    p5790 = p5757;
                    p5791 = p5758;
                    p5792 = p5759;
                    p5793 = p5760;
                    p5794 = p5761;
                  }
                }
              }
            }
          }
        }
      }
    }
  }
  // 5787
  bool v5802 = ((0.15686275 > p4909) ? !(0.0 < p4909) : true);
  float v5806 = (v5802 ? 1.0 : (((0.15686275 > p4909) && (0.0 < p4909)) ? mad((-0.9), saturate((6.375 * p4909)), 1.0) : p5794));
  float v5807 = (((0.15686275 < p4909) && v5802) ? ((-0.15686275) + p4909) : v5806);
  float v5813 = (((0.15686275 < p4909) && v5802) ? mad(saturate(((v5807 == 0.0) ? 0.0 : (1.1860465 * v5807))), (-0.1), 0.1) : v5806);
  float v5818 = saturate((1.0 - p4909));
  if (((0.05 < p4909) ? !(asfloat(v1486.z) == 1.0) : true))
  {
    // 5831
    p5833 = 1.0;
  }
  else
  {
    // 5821
    uint4 v5823 = H_CB(min(v228, 0xf423fu))[(v229 + 25u)];
    p5833 = (asfloat(v5823.z) * v5813);
  }
  // 5832
  float v5839 = ((0.02 <= v1055) ? v5818 : 0.0);
  float v5841 = saturate((1.2438895 * ((-0.19607) + p4909)));
  float v5846 = (((0.09803922 < p4909) && (0.1764706 > p4909)) ? (0.4 + v5841) : v5841);
  if (((asfloat(v1486.w) != 1.0) || (asfloat(v1486.y) != 1.0)))
  {
    // 5861
    p5863 = v5846;
    p5864 = v5839;
  }
  else
  {
    // 5848
    float v5849 = ((-0.15686275) + v1027.w);
    float v5852 = saturate(((v5849 * (-1.1860465)) + 1.0));
    p5863 = mad((saturate((1.1860465 * v5849)) - v5846), p506, v5846);
    p5864 = (saturate(((v5852 * v5852) * v5852)) * v5839);
  }
  // 5862
  float v5869 = (((v5430 == 0.0) || (p5375 == 0.0)) ? 0.0 : (v5430 * p5375));
  float v5875 = (((v5438 == 0.0) || (p5376 == 0.0)) ? 0.0 : (v5438 * p5376));
  float v5880 = (((v5869 == 0.0) || (p5791 == 0.0)) ? 0.0 : (v5869 * p5791));
  float v5885 = (((v5439 == 0.0) || (p5377 == 0.0)) ? 0.0 : (v5439 * p5377));
  uint v5887 = QuadReadAcrossX(0u);
  float v5892 = (((v5880 == 0.0) || (p5833 == 0.0)) ? 0.0 : (v5880 * p5833));
  float v5893 = mad(p5863, (v5281 - p5788), p5788);
  float v5899 = (((v5875 == 0.0) || (p5792 == 0.0)) ? 0.0 : (v5875 * p5792));
  float v5904 = (((v5885 == 0.0) || (p5793 == 0.0)) ? 0.0 : (v5885 * p5793));
  float4 v5909 = Fload1(H_Raw(min((v5076 ? 0x9423fu : Uload1(t252, (v18 + 220u)).x), 0xf423fu)), (1520u + v5086));
  float v5916 = (((v5892 == 0.0) || (p5864 == 0.0)) ? 0.0 : (v5892 * p5864));
  float v5919 = mad(p5863, (v5200 - p5789), p5789);
  float v5923 = (((v5899 == 0.0) || (p5833 == 0.0)) ? 0.0 : (v5899 * p5833));
  float v5928 = (((v5904 == 0.0) || (p5833 == 0.0)) ? 0.0 : (v5904 * p5833));
  float v5932 = (((v5923 == 0.0) || (p5864 == 0.0)) ? 0.0 : (v5923 * p5864));
  float v5941 = (((v5932 == 0.0) || (v5919 == 0.0)) ? 0.0 : (v5932 * v5919));
  float v5945 = (float)((asuint(v5909.x) + 19u) & 63u);
  float v5947 = mad(p5863, (v5285 - p5790), p5790);
  float v5952 = (((v5928 == 0.0) || (p5864 == 0.0)) ? 0.0 : (v5928 * p5864));
  uint v5955 = QuadReadAcrossY(v5887);
  float v5965 = (((v5916 == 0.0) || (v5893 == 0.0)) ? 0.0 : (v5916 * v5893));
  float v5969 = finite(1.0 / i.t19.w);
  float v5974 = (((v5952 == 0.0) || (v5947 == 0.0)) ? 0.0 : (v5952 * v5947));
  float v5978 = mad(mad((v5430 * v5430), mad(p5864, ((v5505 - v5281) + v5502), v5281), (-v5281)), v1115, v5281);
  float v5979 = mad(mad((v5438 * v5438), mad(p5864, ((v5506 - v5200) + v5503), v5200), (-v5200)), v1115, v5200);
  float v5980 = mad(mad((v5439 * v5439), mad(p5864, ((v5507 - v5285) + v5504), v5285), (-v5285)), v1115, v5285);
  float v5981 = frac(mad(0.06711056, mad(5.588238, v5945, i.pos.x), (0.00583715 * mad(5.588238, v5945, i.pos.y))));
  float v5989 = (i.t19.x * v5969);
  float v5993 = (i.t19.y * v5969);
  float v5995 = (p1435 * 0.5);
  float v5996 = (p1436 * 0.5);
  float v5997 = frac((52.982918 * ((v5981 >= 1.0) ? 0.99999994 : v5981)));
  float v5999 = ((v5997 >= 1.0) ? 0.99999994 : v5997);
  if ((v5887 != (0u - v5955)))
  {
    // 6036
    p6045 = ((0.0 < v5392) ? 1u : 0u);
    p6046 = ((0.0 < v5974) || ((0.0 < v5941) || (0.0 < v5965)));
  }
  else
  {
    // 6000
    uint v6001 = QuadReadAcrossX(asuint(v5965));
    uint v6002 = QuadReadAcrossX(asuint(v5941));
    uint v6003 = QuadReadAcrossX(asuint(v5974));
    uint v6004 = QuadReadAcrossX(asuint(v5392));
    float v6006 = (asfloat(v6001) + v5965);
    float v6009 = (asfloat(v6002) + v5941);
    float v6012 = (asfloat(v6003) + v5974);
    float v6015 = (asfloat(v6004) + v5392);
    uint v6017 = QuadReadAcrossY(asuint(v6006));
    uint v6018 = QuadReadAcrossY(asuint(v6009));
    uint v6019 = QuadReadAcrossY(asuint(v6012));
    uint v6024 = QuadReadAcrossY(asuint(v6015));
    p6045 = ((0.0 < (v6015 + asfloat(v6024))) ? 1u : 0u);
    p6046 = ((0.0 < (asfloat(v6019) + v6012)) || ((0.0 < (asfloat(v6018) + v6009)) || (0.0 < (asfloat(v6017) + v6006))));
  }
  // 6044
  uint4 v6048 = H_CB(min(v228, 0xf423fu))[(v229 + 15u)];
  if ((asfloat(v6048.z) <= 0.0))
  {
    // 6095
    p6097 = p5064;
  }
  else
  {
    // 6052
    uint v6053 = QuadReadLaneAt(p4907, 0u);
    uint v6054 = QuadReadLaneAt(p4907, 1u);
    uint v6055 = QuadReadLaneAt(p4907, 2u);
    uint v6056 = QuadReadLaneAt(p4906, 0u);
    uint v6057 = QuadReadLaneAt(p4906, 1u);
    uint v6058 = QuadReadLaneAt(p4906, 2u);
    uint v6059 = QuadReadLaneAt(p4908, 0u);
    uint v6060 = QuadReadLaneAt(p4908, 1u);
    uint v6061 = QuadReadLaneAt(p4908, 2u);
    float v6064 = (asfloat(v6054) - asfloat(v6053));
    float v6066 = (asfloat(v6055) - asfloat(v6053));
    float4 v6068 = Fload1(H_Raw(min((v5076 ? 0x9423fu : Uload1(t252, (v18 + 220u)).x), 0xf423fu)), (1568u + v5086));
    float v6072 = (asfloat(v6057) - asfloat(v6056));
    float v6075 = (asfloat(v6058) - asfloat(v6056));
    float v6079 = (asfloat(v6060) - asfloat(v6059));
    float v6081 = (asfloat(v6061) - asfloat(v6059));
    float v6086 = (mad(v6081, v6081, mad(v6075, v6075, (v6066 * v6066))) + mad(v6079, v6079, mad(v6072, v6072, (v6064 * v6064))));
    p6097 = saturate((sqrt(min(0.18, (((asfloat(v6048.z) * 0.15915494) * v6086) * (v6068.x + 1.0)))) + p5064));
  }
  // 6096
  float v6103 = (1.0 - p6097);
  float v6107 = finite(1.0 / ((abs(asfloat(p4907)) + abs(asfloat(p4906))) + abs(asfloat(p4908))));
  float v6123 = saturate((asfloat(p4908) * (-v6107)));
  float v6130 = mad(asfloat(p4906), v6107, ((0.0 <= (asfloat(p4906) * v6107)) ? v6123 : (-v6123)));
  float v6131 = mad(asfloat(p4907), v6107, ((0.0 <= (asfloat(p4907) * v6107)) ? v6123 : (-v6123)));
  uint v6132 = ((0u != p6045) ? 5u : 0u);
  float v6133 = ((0u != p6045) ? v5392 : 0.0);
  uint v6136 = (uint)mad(2047.5, v6130, 2047.5);
  uint v6139 = (((uint)mad(2047.5, v6131, 2047.5) << 12u) | v6136);
  float v6146 = (0.003921569 * (float)(v6136 & 255u));
  float v6147 = (0.003921569 * (float)ubfe(8u, 8u, v6139));
  float v6148 = (0.003921569 * (float)ubfe(8u, 16u, v6139));
  if (p6046)
  {
    // 6150
    bool v6154 = ((int)Uload1(t252, (v18 + 164u)).x < (int)0u);
    uint v6164 = (v6154 ? (Uload1(t252, (v18 + 164u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v18 + 164u)).x, 0x1fffffu) << 2u)).x);
    float4 v6166 = Fload1(H_Raw(min((v6154 ? 0x9423fu : Uload1(t252, (v18 + 164u)).x), 0xf423fu)), (4u + v6164));
    float v6172 = (((v6166.x == 0.0) || (v5965 == 0.0)) ? 0.0 : (v6166.x * v5965));
    float v6176 = (((v6166.x == 0.0) || (v5941 == 0.0)) ? 0.0 : (v6166.x * v5941));
    float v6180 = (((v6166.x == 0.0) || (v5974 == 0.0)) ? 0.0 : (v6166.x * v5974));
    float v6187 = max(min(v6172, 0.0), min(max(min(65000.0, v6172), 0.0), 65408.0));
    float v6191 = max(min(v6176, 0.0), min(max(min(65000.0, v6176), 0.0), 65408.0));
    float v6195 = max(min(v6180, 0.0), min(max(min(65000.0, v6180), 0.0), 65408.0));
    uint v6201 = (0x7f800000u & (0x7804000u + asuint(max(max(max(0.000015258789, v6187), v6191), v6195))));
    uint v6215 = (((asuint((asfloat(v6201) + v6195)) << 18u) | ((v6201 << 4u) + 0x10000000u)) | (asuint((asfloat(v6201) + v6191)) << 9u));
    uint v6218 = (((510u & asuint((asfloat(v6201) + v6187))) | (0xfffbfc00u & v6215)) | 1u);
    p6232 = (0.003921569 * (float)ubfe(8u, 16u, v6218));
    p6233 = (0.003921569 * (float)ubfe(8u, 8u, v6218));
    p6234 = (0.003921569 * (float)(v6218 >> 24u));
    p6235 = (0.003921569 * (float)(v6218 & 255u));
    p6236 = 4u;
  }
  else
  {
    // 6149
    p6232 = 0.0;
    p6233 = 0.0;
    p6234 = 0.0;
    p6235 = 0.0;
    p6236 = v6132;
  }
  // 6231
  float v6238 = (1.0 - v5192);
  float v6245 = mad(v5999, 0.007843138, (-0.003921569));
  float v6246 = finite(1.0 / (p5129 * (2.879521 * v5334)));
  float v6263 = (v5287 * v6246);
  o.o0.x = v5978;
  o.o0.y = v5979;
  o.o0.z = v5980;
  o.o0.w = (0.003921569 * (float)p6236);
  o.o1.x = v6103;
  o.o1.y = v6146;
  o.o1.z = v6147;
  o.o1.w = v6148;
  float v6284 = (saturate(mad(asfloat(((0x80000000u & asuint(v6263)) | (0x7fffffffu & asuint(sqrt(abs(v6263)))))), 0.5, 0.5)) + v6245);
  o.o2.x = sqrt((1.0 - sqrt((v6238 - v5288))));
  o.o2.y = sqrt((1.0 - sqrt((v6238 - v5280))));
  o.o2.z = sqrt((1.0 - sqrt((v6238 - v5318))));
  o.o2.w = ((0u != p6236) ? v6133 : 0.5);
  o.o3.x = saturate(v6284);
  o.o3.y = saturate((v6245 + v5350));
  o.o3.z = (0.003921569 * (float)(asuint(p195) & 255u));
  o.o3.w = (0.003921569 * (float)ubfe(8u, 8u, asuint(p195)));
  o.o4.x = ((v5989 - i.pos.x) + v5995);
  o.o4.y = ((v5993 - i.pos.y) + v5996);
  o.o5.x = p6235;
  o.o5.y = p6233;
  o.o5.z = p6232;
  o.o5.w = p6234;
  return o;
}
