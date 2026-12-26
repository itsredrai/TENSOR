// d4f7cbbbf181e452, pixel: the road and other ground of up to four layers (drawn with da22b2adfd4f76d3), into the surface's
// pictures.
//
// The translation itself turned into HLSL (bindings restored). What costs in it on a small card are the layers' own
// pictures, two a layer, colour and relief: they are large, streamed, and often lie in the PC's memory, where the card
// reads them over the bus; without them the program takes a fifth. So a layer that cannot be seen is not read:
// - LAYER_LEAST: a layer with less than this share of the layers' weight in all four pixels of a quad is left out, and the
//   others take its share. (The title leaves one out at a weight of nought only; its blend by height leaves many of a
//   hundredth and less.) By quads, for the reads take their slopes from the neighbours: decided for each pixel alone,
//   twenty to fifty times as many pixels differ.
// Besides, the same picture for less: the tint, the relief over all, the weathering and the wet pictures are read only
// where their constants let them through; the wind's ripples and its volumes only where sand lies; records through their
// views, in fours; a product "nought if one side is" is a plain one where neither side can be endless.
// - LAYER_ROUND 1: a layer is read once over the round of a pixel's longer side, not along it. The ground's grain is
//   softer (its contrast 6 to 9 % less). Off.
// The marks and the wet of the road, the feedback of the terrain's pictures and the depth test ahead of the program are as
// they were.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData; row 2 and 3 are read through the zero in ud[4].y
// - t252, t253 space1: the lists of views, the views' shifts (the constants in the heap's memory are read through their view)
// - s0: static sampler
// - ISG1, OSG1: as below; it writes the terrain's feedback, so the test of depth is asked for ahead of it
#define LAYER_LEAST 0.01
#define LAYER_ROUND 0

struct In
{
    noperspective float4 pos : SV_Position; linear float4 clipd : SV_ClipDistance;
    float4 c0 : COLOR0; float4 c1 : COLOR1; float4 c2 : COLOR2; float c3 : COLOR3; float2 t1 : TEXCOORD1; float t15 : TEXCOORD15;
    float4 t0 : TEXCOORD0; float3 t2 : TEXCOORD2; float t16 : TEXCOORD16; float3 t3 : TEXCOORD3; float3 t4 : TEXCOORD4; float3 t5 : TEXCOORD5;
    float3 t6 : TEXCOORD6; float3 t7 : TEXCOORD7; float3 t8 : TEXCOORD8; float2 t10 : TEXCOORD10; float4 t14 : TEXCOORD14;
};
struct Out { float4 o0 : SV_Target0; float4 o1 : SV_Target1; float4 o2 : SV_Target2; float4 o3 : SV_Target3; float2 o4 : SV_Target4; };

cbuffer UserData : register(b0, space0) { uint4 ud[5]; };
ByteAddressBuffer t252 : register(t252, space1); ByteAddressBuffer t253 : register(t253, space1);
SamplerState s0 : register(s0, space0);
struct Rows4 { uint4 r[4096]; };
struct CB { uint slot; uint4 operator[](uint i) { ConstantBuffer<Rows4> c = ResourceDescriptorHeap[slot]; return c.r[i]; } };
CB H_CB(uint i) { CB c; c.slot = i; return c; }
Texture2D<float4> H_2D(uint i) { Texture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
Texture2D<float4> H_2Dn(uint i) { Texture2D<float4> t = ResourceDescriptorHeap[NonUniformResourceIndex(i)]; return t; }
Texture2D<uint4> H_2Du(uint i) { Texture2D<uint4> t = ResourceDescriptorHeap[i]; return t; }
RWTexture2D<float4> H_RW(uint i) { RWTexture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
Texture2DArray<float4> H_2DA(uint i) { Texture2DArray<float4> t = ResourceDescriptorHeap[i]; return t; }
SamplerState H_Smp(uint i) { SamplerState s = SamplerDescriptorHeap[i]; return s; }
ByteAddressBuffer H_Raw(uint i) { ByteAddressBuffer t = ResourceDescriptorHeap[i]; return t; }
uint4 dims(Texture2D<float4> t, uint m) { uint4 d = 0; t.GetDimensions(m, d.x, d.y, d.w); return d; }
uint4 Uload1(ByteAddressBuffer b, uint o) { return uint4(b.Load(o), 0, 0, 0); }
uint4 Uload2(ByteAddressBuffer b, uint o) { return uint4(b.Load2(o), 0, 0); }
uint4 Uload3(ByteAddressBuffer b, uint o) { return uint4(b.Load3(o), 0); }
float4 Fload1(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load(o), 0, 0, 0)); }
float4 Fload2(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load2(o), 0, 0)); }
float4 Fload3(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load3(o), 0)); }
float4 Fload4(ByteAddressBuffer b, uint o) { return asfloat(b.Load4(o)); }
uint ubfe(uint w, uint o, uint v) { return (v >> o) & ((1u << w) - 1u); }
uint2 umul64(uint a, uint b) { uint64_t p = uint64_t(a) * uint64_t(b); return uint2(uint(p >> 32), uint(p)); }
#define MATERIAL(n) H_CB(min(v292, 0xf423fu))[v293 + n]
Texture2D<float4> picture(float at) { return H_2D(min(asuint(at) & 0x7ffffffu, 0x9423eu)); }

// A layer's colour or its relief.
float4 layer_read(Texture2D<float4> t, float2 uv)
{
#if LAYER_ROUND
    float2 a = ddx(uv), b = ddy(uv);
    a = dot(a, a) < dot(b, b) ? b : a;
    float2 across = float2(-a.y, a.x);
    return t.SampleGrad(H_Smp(75u), uv, a, dot(across, b) < 0.0 ? -across : across);
#else
    return t.Sample(H_Smp(75u), uv);
#endif
}

float inv_len(float x) { return rsqrt(max(x, 1e-36)); }
float mul_test(float a, float b) { return a == 0.0 ? 0.0 : a * b; }
float mul_zero(float a, float b) { return a == 0.0 || b == 0.0 ? 0.0 : a * b; }
uint quad_or(uint a) { a |= QuadReadAcrossX(a); return a | QuadReadAcrossY(a); }
bool quad_any(bool b) { return quad_or(b ? 1u : 0u) != 0u; }
[earlydepthstencil] Out main(In i)
{
  Out o;
  float p206 = 0, p207 = 0, p208 = 0, p209 = 0, p210 = 0, p211 = 0, p212 = 0, p213 = 0, p214 = 0, p215 = 0, p216 = 0,
      p217 = 0, p218 = 0, p219 = 0, p220 = 0, p221 = 0, p222 = 0, p223 = 0, p224 = 0, p225 = 0, p572 = 0, p573 = 0,
      p574 = 0, p575 = 0, p721 = 0, p722 = 0, p723 = 0, p1146 = 0, p1147 = 0, p1148 = 0, p1167 = 0, p1168 = 0, p1169 = 0,
      p1250 = 0, p1251 = 0, p1252 = 0, p1267 = 0, p1268 = 0, p1269 = 0, p1350 = 0, p1351 = 0, p1352 = 0, p1367 = 0,
      p1368 = 0, p1369 = 0, p1450 = 0, p1451 = 0, p1452 = 0, p1467 = 0, p1468 = 0, p1469 = 0, p1757 = 0, p1758 = 0,
      p1759 = 0, p1774 = 0, p1775 = 0, p1776 = 0, p1868 = 0, p1869 = 0, p1882 = 0, p1883 = 0, p1937 = 0, p1938 = 0,
      p1939 = 0, p1940 = 0, p1941 = 0, p1942 = 0, p1943 = 0, p1944 = 0, p1945 = 0, p2024 = 0, p2025 = 0, p2026 = 0,
      p2041 = 0, p2042 = 0, p2043 = 0, p2125 = 0, p2126 = 0, p2139 = 0, p2140 = 0, p2179 = 0, p2180 = 0, p2181 = 0,
      p2182 = 0, p2183 = 0, p2184 = 0, p2185 = 0, p2186 = 0, p2187 = 0, p2266 = 0, p2267 = 0, p2268 = 0, p2283 = 0,
      p2284 = 0, p2285 = 0, p2367 = 0, p2368 = 0, p2381 = 0, p2382 = 0, p2421 = 0, p2422 = 0, p2423 = 0, p2424 = 0,
      p2425 = 0, p2426 = 0, p2427 = 0, p2428 = 0, p2429 = 0, p2508 = 0, p2509 = 0, p2510 = 0, p2525 = 0, p2526 = 0,
      p2527 = 0, p2609 = 0, p2610 = 0, p2623 = 0, p2624 = 0, p2663 = 0, p2664 = 0, p2665 = 0, p2666 = 0, p2667 = 0,
      p2668 = 0, p2669 = 0, p2670 = 0, p2671 = 0, p2677 = 0, p2678 = 0, p2679 = 0, p2680 = 0, p2681 = 0, p2682 = 0,
      p2683 = 0, p2684 = 0, p2685 = 0, p2686 = 0, p2802 = 0, p2836 = 0, p2914 = 0, p2915 = 0, p2954 = 0, p3044 = 0,
      p3046 = 0, p3047 = 0, p3048 = 0, p3049 = 0, p3050 = 0, p3052 = 0, p3058 = 0, p3060 = 0, p3061 = 0, p3062 = 0,
      p3063 = 0, p3064 = 0, p3066 = 0, p3170 = 0, p3171 = 0, p3173 = 0, p3174 = 0, p3175 = 0, p3176 = 0, p3177 = 0,
      p3278 = 0, p3279 = 0, p3280 = 0, p3281 = 0, p3282 = 0, p3283 = 0, p3285 = 0, p3313 = 0, p3314 = 0, p3315 = 0,
      p3316 = 0, p3317 = 0, p3318 = 0, p3320 = 0, p3904 = 0, p3905 = 0, p3906 = 0, p3907 = 0, p3908 = 0, p3909 = 0,
      p3910 = 0, p4051 = 0, p4052 = 0, p4053 = 0, p4054 = 0, p4055 = 0, p4056 = 0, p4057 = 0, p4198 = 0, p4199 = 0,
      p4200 = 0, p4201 = 0, p4202 = 0, p4203 = 0, p4204 = 0, p4346 = 0, p4347 = 0, p4348 = 0, p4349 = 0, p4350 = 0,
      p4351 = 0, p4352 = 0, p4469 = 0, p4470 = 0, p4471 = 0, p4472 = 0, p4473 = 0, p4474 = 0, p4475 = 0, p4476 = 0,
      p4477 = 0, p4478 = 0, p4479 = 0, p5322 = 0, p5323 = 0, p5324 = 0, p5325 = 0, p5333 = 0, p5334 = 0, p5654 = 0,
      p5655 = 0, p5656 = 0, p5695 = 0, p5696 = 0, p5697 = 0, p5753 = 0, p5754 = 0, p5755 = 0, p5890 = 0, p5891 = 0,
      p5892 = 0, p5893 = 0, p5894 = 0, p5896 = 0, p5897 = 0, p6029 = 0, p6071 = 0, p6072 = 0, p6073 = 0, p6074 = 0,
      p6075 = 0, p6076 = 0, p6077 = 0, p6078 = 0, p6079 = 0, p6080 = 0, p6081 = 0, p6234 = 0, p6235 = 0, p6236 = 0,
      p6275 = 0, p6276 = 0, p6277 = 0, p6333 = 0, p6334 = 0, p6335 = 0, p6473 = 0, p6474 = 0, p6475 = 0, p6476 = 0,
      p6477 = 0, p6479 = 0, p6480 = 0, p6612 = 0, p6633 = 0, p6634 = 0, p6635 = 0, p6636 = 0, p6637 = 0, p6638 = 0,
      p6639 = 0, p6640 = 0, p6641 = 0, p6642 = 0, p6643 = 0, p6795 = 0, p6796 = 0, p6797 = 0, p6836 = 0, p6837 = 0,
      p6838 = 0, p6894 = 0, p6895 = 0, p6896 = 0, p7032 = 0, p7033 = 0, p7034 = 0, p7035 = 0, p7036 = 0, p7038 = 0,
      p7039 = 0, p7171 = 0, p7192 = 0, p7193 = 0, p7194 = 0, p7195 = 0, p7196 = 0, p7197 = 0, p7198 = 0, p7199 = 0,
      p7200 = 0, p7201 = 0, p7202 = 0, p7354 = 0, p7355 = 0, p7356 = 0, p7395 = 0, p7396 = 0, p7397 = 0, p7453 = 0,
      p7454 = 0, p7455 = 0, p7591 = 0, p7592 = 0, p7593 = 0, p7594 = 0, p7595 = 0, p7597 = 0, p7598 = 0, p7730 = 0,
      p7751 = 0, p7752 = 0, p7753 = 0, p7754 = 0, p7755 = 0, p7756 = 0, p7757 = 0, p7758 = 0, p7759 = 0, p7760 = 0,
      p7761 = 0, p7861 = 0, p7862 = 0, p7919 = 0, p7920 = 0, p7921 = 0, p7922 = 0, p7923 = 0, p7924 = 0, p8032 = 0,
      p8292 = 0, p8293 = 0, p8294 = 0, p8295 = 0, p8296 = 0, p8297 = 0, p8298 = 0, p8299 = 0, p8300 = 0, p8301 = 0,
      p8302 = 0, p8303 = 0, p8304 = 0, p8305 = 0, p8306 = 0, p8307 = 0, p8308 = 0, p8309 = 0, p8310 = 0, p8311 = 0,
      p8312 = 0, p8313 = 0, p8314 = 0, p8315 = 0, p8316 = 0, p8317 = 0, p8576 = 0, p8577 = 0, p8578 = 0, p8810 = 0,
      p8811 = 0, p8812 = 0, p8813 = 0, p8814 = 0, p8815 = 0, p8816 = 0, p8817 = 0, p8818 = 0, p8819 = 0, p8820 = 0,
      p8821 = 0, p8822 = 0, p8823 = 0, p8824 = 0, p8825 = 0, p8826 = 0, p8827 = 0, p8828 = 0, p8829 = 0, p8830 = 0,
      p8831 = 0, p8832 = 0, p8833 = 0, p8834 = 0, p8835 = 0, p8836 = 0, p8837 = 0, p8927 = 0, p8928 = 0, p8929 = 0,
      v8986 = 0, v8987 = 0, v8988 = 0, p8995 = 0, p8996 = 0, p8997 = 0, p9112 = 0, p9113 = 0, p9114 = 0, p9115 = 0,
      p9116 = 0, p9117 = 0, p9118 = 0, p9119 = 0, p9120 = 0, p9121 = 0, p9122 = 0, p9298 = 0, p9360 = 0, p9361 = 0,
      p9362 = 0, p9363 = 0, v9443 = 0, v9454 = 0, v9455 = 0, v9491 = 0, v9495 = 0, p9503 = 0, p9504 = 0, p9505 = 0,
      p9506 = 0, p9625 = 0, p9627 = 0, p9628 = 0, p9629 = 0, p9660 = 0, p9661 = 0, p9662 = 0, p9663 = 0, p9861 = 0,
      p9862 = 0, p9863 = 0, p9919 = 0, p9920 = 0, p9921 = 0, p9922 = 0, p9923 = 0, p9924 = 0, p9925 = 0, p9926 = 0,
      p9927 = 0, p9968 = 0, p10023 = 0, p10024 = 0, p10025 = 0, p10026 = 0, p10027 = 0, p10028 = 0, p10029 = 0,
      p10030 = 0, p10031 = 0, p10032 = 0, p10033 = 0, p10034 = 0, p10179 = 0, p10181 = 0, p10182 = 0, p10274 = 0,
      p10275 = 0, p10276 = 0, p10277 = 0, p10278 = 0, p10279 = 0, p10280 = 0, p10281 = 0, p10282 = 0, p10283 = 0,
      p10284 = 0, p10285 = 0;
  uint p426 = 0, p2803 = 0, p2804 = 0, p2805 = 0, p2806 = 0, p2835 = 0, p2837 = 0, p2838 = 0, p2839 = 0, p2955 = 0,
      p3045 = 0, p3051 = 0, p3053 = 0, p3059 = 0, p3065 = 0, p3067 = 0, p3172 = 0, p3178 = 0, p3284 = 0, p3286 = 0,
      p3319 = 0, p3321 = 0, p4664 = 0, p5343 = 0, p5344 = 0, p5567 = 0, p5895 = 0, p6147 = 0, p6478 = 0, p6708 = 0,
      p7037 = 0, p7271 = 0, p7596 = 0, p7871 = 0, p7872 = 0, p8152 = 0, p8574 = 0, p8575 = 0, p9435 = 0, p9436 = 0,
      p9626 = 0, p10454 = 0, p10552 = 0, p10553 = 0;
  bool p10455 = false;
  uint4 v8 = ud[4u];
  uint4 v11 = ud[(2u + v8.y)];
  uint4 v14 = ud[(3u + v8.y)];
  uint v24 = ((v11.x >> 5u) << 2u);
  uint v30 = (Uload1(t252, (v24 + 344u)).x << 4u);
  uint v34 = ((v11.y >> 5u) << 2u);
  bool v38 = ((int)Uload1(t252, (v34 + 4u)).x < (int)0u);
  uint v40 = (Uload1(t252, (v34 + 4u)).x << 4u);
  uint v48 = (v38 ? v40 : Uload1(t253, (min(Uload1(t252, (v34 + 4u)).x, 0x1fffffu) << 2u)).x);
  bool v57 = ((int)Uload1(t252, (v24 + 344u)).x < (int)0u);
  uint v66 = (v57 ? v30 : Uload1(t253, (min(Uload1(t252, (v24 + 344u)).x, 0x1fffffu) << 2u)).x);
  float4 v166 = Fload3(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), (48u + v48));
  float4 g154 = Fload4(H_Raw(min((v57 ? 0x9423fu : Uload1(t252, (v24 + 344u)).x), 0xf423fu)), ((v66 + v14.z) + 0u));
  float4 g142 = Fload4(H_Raw(min((v57 ? 0x9423fu : Uload1(t252, (v24 + 344u)).x), 0xf423fu)), ((v66 + v14.z) + 16u));
  float4 g152 = Fload4(H_Raw(min((v57 ? 0x9423fu : Uload1(t252, (v24 + 344u)).x), 0xf423fu)), ((v66 + v14.z) + 32u));
  float4 g144 = Fload4(H_Raw(min((v57 ? 0x9423fu : Uload1(t252, (v24 + 344u)).x), 0xf423fu)), ((v66 + v14.z) + 48u));
  float4 g158 = Fload1(H_Raw(min((v57 ? 0x9423fu : Uload1(t252, (v24 + 344u)).x), 0xf423fu)), ((v66 + v14.z) + 64u));
  p206 = g154.y;
  p207 = g152.z;
  p210 = g152.w;
  p211 = g142.x;
  p212 = g144.x;
  p213 = g142.y;
  p214 = g144.y;
  p215 = g142.z;
  p216 = g152.x;
  p217 = g154.x;
  p218 = g144.z;
  p219 = g158.x;
  p220 = g142.w;
  p221 = g152.y;
  p222 = g144.w;
  p223 = v166.x;
  p224 = v166.y;
  p225 = v166.z;
  bool v252 = ((int)Uload1(t252, (v34 + 32u)).x < (int)0u);
  uint v257 = (Uload1(t252, (v34 + 32u)).x + 1u);
  uint v264 = (v252 ? (((Uload1(t252, (v34 + 32u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v257, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v257 : 0xf423eu));
  uint4 v270 = H_CB(min(v264, 0xf423fu))[((v252 ? (Uload1(t252, (v34 + 32u)).x & 2047u) : 0u) + 12u)];
  uint v276 = ((v11.z >> 5u) << 2u);
  bool v280 = ((int)Uload1(t252, (v276 + 4u)).x < (int)0u);
  uint v285 = (Uload1(t252, (v276 + 4u)).x + 1u);
  uint v292 = (v280 ? (((Uload1(t252, (v276 + 4u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v285, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v285 : 0xf423eu));
  uint v293 = (v280 ? (Uload1(t252, (v276 + 4u)).x & 2047u) : 0u);
  uint4 v297 = H_CB(min(v292, 0xf423fu))[v293];
  uint4 v303 = MATERIAL(1u);
  uint4 v309 = MATERIAL(2u);
  uint4 v315 = MATERIAL(3u);
  float v321 = (i.t3.z - asfloat(v270.z));
  float v324 = mad(asfloat(v297.y), i.t0.y, asfloat(v297.w));
  float v327 = mad(asfloat(v303.x), i.t0.z, asfloat(v303.z));
  float v330 = mad(asfloat(v303.y), i.t0.w, asfloat(v303.w));
  uint4 v332 = MATERIAL(9u);
  float v335 = (v321 - p225);
  float v337 = (i.t3.x - asfloat(v270.x));
  float v339 = (i.t3.y - asfloat(v270.y));
  float v342 = (0.001953125 * v335);
  float v345 = mad(asfloat(v297.x), i.t0.x, asfloat(v297.z));
  uint4 v347 = MATERIAL(7u);
  float v358 = (v337 - p223);
  float v359 = (v339 - p224);
  float v362 = (0.001953125 * v358);
  float v363 = mad((-0.001953125), v359, 1.0);
  if ((v347.y != 0x3f800000u))
  {
    p426 = 67u;
  }
  else
  {
    p426 = 64u;
  }
  float4 v433 = 0.0;
  if (quad_any(i.c1.w != 1.0))
  {
    p208 = g154.z;
    float v372 = ((asfloat(v347.x) == 1.0) ? i.t0.x : ((asfloat(v347.x) == 2.0) ? i.t0.z : i.t1.x));
    float v373 = ((asfloat(v347.x) == 1.0) ? i.t0.y : ((asfloat(v347.x) == 2.0) ? i.t0.w : i.t1.y));
    v433 = picture(p208).Sample(H_Smp(p426), float2(v372, v373));
  }
  bool v442 = ((int)Uload1(t252, (v34 + 40u)).x < (int)0u);
  uint v447 = (Uload1(t252, (v34 + 40u)).x + 1u);
  uint v454 = (v442 ? (((Uload1(t252, (v34 + 40u)).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v447, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v447 : 0xf423eu));
  uint v455 = (v442 ? (Uload1(t252, (v34 + 40u)).x & 2047u) : 0u);
  uint4 v460 = H_CB(min(v454, 0xf423fu))[(v455 + 1u)];
  float v469 = ((v460.z != 0u) ? 1.0 : 0.0);
  float v474 = (asfloat(v315.y) * v469);
  float v479 = (asfloat(v315.x) * v469);
  float v484 = (asfloat(v315.w) * v469);
  float v489 = (asfloat(v315.z) * v469);
  float v491 = (((v460.z != 0u) && (0.0 < i.c3)) ? 1.0 : 0.0);
  float v496 = (v491 * i.c3);
  float v502 = mad((i.c1.y - v433.y), i.c1.w, v433.y);
  float v503 = mad((i.c1.x - v433.x), i.c1.w, v433.x);
  float v505 = saturate((((1.0 - v433.x) - v433.y) - v433.z));
  float v506 = saturate(v502);
  float v507 = mad((i.c1.z - v433.z), i.c1.w, v433.z);
  float v515 = mad((saturate((((1.0 - i.c1.x) - i.c1.y) - i.c1.z)) - v505), i.c1.w, v505);
  float v519 = mad(saturate(v515), v484, mad(saturate(v503), v479, (v506 * v474)));
  bool v521 = (0.01 < mad(saturate(v507), v489, v519));
  bool v524 = (v521 ? false : ((v460.z != 0u) ? !(0.0 < i.c3) : true));
  if (v524)
  {
    p4469 = 0.0;
    p4470 = 0.0;
    p4471 = 0.0;
    p4472 = 0.0;
    p4473 = 0.0;
    p4474 = 0.0;
    p4475 = 0.0;
    p4476 = 0.0;
    p4477 = 0.0;
    p4478 = 0.0;
    p4479 = 0.0;
  }
  else
  {
    float v540 = (8.0 * v362);
    float v547 = mad(i.t4.z, i.t4.z, mad(i.t4.x, i.t4.x, (i.t4.y * i.t4.y)));
    float v548 = mad(i.t5.z, i.t5.z, mad(i.t5.x, i.t5.x, (i.t5.y * i.t5.y)));
    uint v550 = (((uint)(int)(8.0 * v363) << 3u) + (uint)(int)v540);
    float v551 = inv_len(mad(i.t2.z, i.t2.z, mad(i.t2.x, i.t2.x, (i.t2.y * i.t2.y))));
    float4 v555 = Fload2(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), (320u + v48));
    float4 v558 = Fload3(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), (340u + v48));
    p572 = v555.x;
    p573 = v555.y;
    p574 = v558.x;
    p575 = v558.z;
    float v578 = inv_len(v547);
    float v581 = inv_len(v548);
    float v586 = (v551 * i.t2.z);
    float v591 = (v551 * i.t2.x);
    float v596 = (v551 * i.t2.y);
    float v601 = (v578 * i.t4.x);
    float v605 = (v578 * i.t4.y);
    float v609 = (v578 * i.t4.z);
    uint v610 = (0x7fffffffu & asuint(v586));
    float v615 = (v581 * i.t5.x);
    float v619 = (v581 * i.t5.y);
    float v623 = (v581 * i.t5.z);
    float v625 = (0.7 - abs(v586));
    if (!(0.0 < v625))
    {
      p2677 = 0.0;
      p2678 = 0.0;
      p2679 = 0.0;
      p2680 = 0.0;
      p2681 = 0.0;
      p2682 = 1.0;
      p2683 = 0.0;
      p2684 = 0.0;
      p2685 = 0.0;
      p2686 = 0.0;
    }
    else
    {
      float v638 = log2(abs(v591));
      float v640 = (0.3 + asfloat(v610));
      float v641 = log2(asfloat(v610));
      float v643 = log2(abs(v596));
      float v650 = exp2((12.0 * v638));
      float v654 = exp2((12.0 * v641));
      float v655 = exp2((12.0 * v643));
      float v660 = (v650 * v625);
      float v665 = (v654 * v640);
      float v670 = (v655 * v625);
      float v672 = (1.0 / mad((v655 + v650), v625, v665));
      float v677 = (v660 * v672);
      float v681 = (v670 * v672);
      float v685 = (v665 * v672);
      bool v687 = (v521 || ((v460.z != 0u) && (0.0 < i.c3)));
      uint v697 = (((((0.25 <= v681) && v687) ? 1u : 0u) + (((0.25 <= v677) && v687) ? 1u : 0u)) + (((0.25 <= v685) && v687) ? 1u : 0u));
      if (!(1u == v697))
      {
        p721 = v685;
        p722 = v681;
        p723 = v677;
      }
      else
      {
        float v703 = max(0.0, max(max(v677, v681), v685));
        p721 = (((v703 == v677) ? v687 : ((v703 == v681) && v687)) ? 0.0 : (((v703 == v685) && v687) ? 1.0 : v685));
        p722 = (((v703 == v677) && v687) ? 0.0 : (((v703 == v681) && v687) ? 1.0 : (((v703 == v685) && v687) ? 0.0 : v681)));
        p723 = (((v703 == v677) && v687) ? 1.0 : (((v703 == v681) ? v687 : ((v703 == v685) && v687)) ? 0.0 : v677));
      }
      float v724 = ((-0.00024414063) + v362);
      float v725 = ((-0.00024414063) + v363);
      float v726 = (0.00024414063 + v362);
      float v727 = (0.00024414063 + v363);
      float4 v730 = picture(p573).SampleLevel(s0, float2(v724, v725), 1.0);
      float4 v735 = picture(p573).SampleLevel(s0, float2(v726, v725), 1.0);
      float4 v740 = picture(p572).SampleLevel(s0, float2(v726, v725), 0.0);
      float4 v744 = picture(p573).SampleLevel(s0, float2(v726, v727), 1.0);
      float4 v749 = picture(p572).SampleLevel(s0, float2(v726, v727), 0.0);
      float4 v753 = picture(p573).SampleLevel(s0, float2(v724, v727), 1.0);
      float4 v758 = picture(p572).SampleLevel(s0, float2(v724, v727), 0.0);
      float4 v762 = picture(p572).SampleLevel(s0, float2(v724, v725), 0.0);
      uint v779 = (uint)(255.0 * v730.x);
      uint v783 = (uint)(255.0 * v735.x);
      uint v802 = (uint)(255.0 * v730.z);
      uint v806 = (uint)(255.0 * v730.y);
      uint v807 = (uint)(255.0 * v735.y);
      float v825 = (v740.x - v762.x);
      uint v826 = (uint)(255.0 * v735.z);
      float v831 = (v740.z - v762.z);
      float v832 = (v740.y - v762.y);
      uint v833 = (uint)(255.0 * v753.x);
      float v840 = saturate((((1.0 - v758.y) - v758.x) - v758.z));
      float v841 = (((v806 == v807) && v687) ? 1.0 : 0.0);
      float v848 = (v758.y - v762.y);
      float v849 = (((v802 == v826) && v687) ? 1.0 : 0.0);
      float v852 = (v758.x - v762.x);
      float v853 = (((v779 == v783) && v687) ? 1.0 : 0.0);
      float v856 = (float)v779;
      uint v858 = (uint)(255.0 * v753.y);
      float v862 = (v758.z - v762.z);
      float v863 = (((v779 == v833) && v687) ? 1.0 : 0.0);
      float v870 = (float)v806;
      float v879 = (v853 * v825);
      uint v882 = (uint)(255.0 * v753.z);
      uint v884 = (uint)(255.0 * v744.x);
      float v886 = (((v806 == v858) && v687) ? 1.0 : 0.0);
      uint v893 = (uint)(255.0 * v735.w);
      uint v894 = (uint)(255.0 * v753.w);
      float v902 = (v841 * v832);
      float v903 = (float)v802;
      float v911 = (((v802 == v882) && v687) ? 1.0 : 0.0);
      float v917 = frac(mad(2048.0, v362, (-0.5)));
      float v919 = ((v917 >= 1.0) ? 0.99999994 : v917);
      float v929 = (v849 * v831);
      float v931 = (float)v882;
      float v933 = (float)v833;
      float v936 = saturate((((1.0 - v762.y) - v762.x) - v762.z));
      float v939 = (saturate((((1.0 - v740.y) - v740.x) - v740.z)) - v936);
      float v940 = (((v833 == v884) && v687) ? 1.0 : 0.0);
      uint v942 = (uint)(255.0 * v744.y);
      float v951 = (float)v858;
      float v960 = (((v858 == v942) && v687) ? 1.0 : 0.0);
      uint v963 = (uint)(255.0 * v744.z);
      uint v964 = (v779 << 7u);
      bool v968 = ((int)Uload1(t252, (v34 + 28u)).x < (int)0u);
      uint v975 = (v968 ? (Uload1(t252, (v34 + 28u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 28u)).x, 0x1fffffu) << 2u)).x);
      float4 v982 = Fload4(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v964, (v964 + v975)), 0x7fffffc0u));
      uint v987 = (v964 + 120u);
      float4 v991 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v987, (v987 + v975)), 0x7fffffc0u));
      uint v997 = (v964 + 16u);
      float4 v1001 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v997, (v997 + v975)), 0x7fffffc0u));
      float v1005 = (((v882 == v963) && v687) ? 1.0 : 0.0);
      uint v1012 = (uint)(255.0 * v730.w);
      uint v1013 = (uint)(255.0 * v744.w);
      uint v1019 = (v964 + 32u);
      float4 v1023 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1019, (v1019 + v975)), 0x7fffffc0u));
      uint v1025 = (v964 + 36u);
      float4 v1029 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1025, (v1025 + v975)), 0x7fffffc0u));
      uint v1031 = (v964 + 40u);
      float4 v1035 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1031, (v1031 + v975)), 0x7fffffc0u));
      float v1040 = (float)v894;
      float v1047 = (((v894 == v1013) && v687) ? 1.0 : 0.0);
      float v1049 = (((v1012 == v893) && v687) ? 1.0 : 0.0);
      float v1057 = (v840 - v936);
      float v1059 = (float)v1012;
      float v1065 = (((v1012 == v894) && v687) ? 1.0 : 0.0);
      float v1071 = frac(mad(2048.0, v363, (-0.5)));
      float v1073 = ((v1071 >= 1.0) ? 0.99999994 : v1071);
      float v1081 = (v1049 * v939);
      float v1092 = ((((uint)mad(v853, ((float)v783 - v856), v856) == (uint)mad(v940, ((float)v884 - v933), v933)) && v687) ? 1.0 : 0.0);
      float v1093 = mad(v1092, mad(v940, (v749.x - v758.x), (v758.x - mad(v853, v825, v762.x))), mad(v853, v825, (-(v863 * v852))));
      float v1095 = ((((uint)mad(v849, ((float)v826 - v903), v903) == (uint)mad(v1005, ((float)v963 - v931), v931)) && v687) ? 1.0 : 0.0);
      float v1096 = mad(v1095, mad(v1005, (v749.z - v758.z), (v758.z - mad(v849, v831, v762.z))), mad(v849, v831, (-(v911 * v862))));
      float v1101 = ((((uint)mad(v841, ((float)v807 - v870), v870) == (uint)mad(v960, ((float)v942 - v951), v951)) && v687) ? 1.0 : 0.0);
      float v1102 = mad(v1101, mad(v960, (v749.y - v758.y), (v758.y - mad(v841, v832, v762.y))), mad(v841, v832, (-(v886 * v848))));
      float v1104 = ((((uint)mad(v1049, ((float)v893 - v1059), v1059) == (uint)mad(v1047, ((float)v1013 - v1040), v1040)) && v687) ? 1.0 : 0.0);
      float v1105 = mad(v1104, mad(v1047, (saturate((((1.0 - v749.y) - v749.x) - v749.z)) - v840), (v840 - mad(v1049, v939, v936))), mad(v1049, v939, (-(v1065 * v1057))));
      float v1106 = mad(mad(v1093, v919, mad(v863, v852, (-(v919 * v879)))), v1073, mad(v919, v879, v762.x));
      float v1108 = mad(mad(v1096, v919, mad(v911, v862, (-(v919 * v929)))), v1073, mad(v919, v929, v762.z));
      float v1110 = mad(mad(v1102, v919, mad(v886, v848, (-(v919 * v902)))), v1073, mad(v919, v902, v762.y));
      float v1111 = mad(mad(v1105, v919, mad(v1065, v1057, (-(v919 * v1081)))), v1073, mad(v919, v1081, v936));
      float v1116 = mad((((1.0 == v1001.x) && v687) ? v982.x : 64.0), v362, (((1.0 == v1001.x) && v687) ? v982.z : 0.0));
      float v1117 = (((1.0 == v1001.x) && v687) ? v982.y : 64.0);
      float v1118 = (((1.0 == v1001.x) && v687) ? v982.w : 0.0);
      float v1119 = mad(v1117, v342, v1118);
      if (!((0.0 < p723) || (0.0 > p723)))
      {
        p1146 = 0.0;
        p1147 = 0.0;
        p1148 = 0.0;
      }
      else
      {
        float4 v1127 = H_2Dn(min((asuint(v991.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1117, v363, v1118), v1119));
        p1146 = (v1127.z * p723);
        p1147 = (v1127.w * p723);
        p1148 = (v1127.y * p723);
      }
      if (!((0.0 < p722) || (0.0 > p722)))
      {
        p1167 = p1146;
        p1168 = p1147;
        p1169 = p1148;
      }
      else
      {
        float4 v1158 = H_2Dn(min((asuint(v991.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1116, v1119));
        p1167 = mad(v1158.z, p722, p1146);
        p1168 = mad(v1158.w, p722, p1147);
        p1169 = mad(v1158.y, p722, p1148);
      }
      float v1170 = (p1167 - v1029.x);
      float v1176 = max(0.01, (v1170 * v1023.x));
      uint v1177 = (v806 << 7u);
      uint v1178 = (v1177 + 16u);
      float4 v1182 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1178, (v1178 + v975)), 0x7fffffc0u));
      float4 v1187 = Fload4(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1177, (v1177 + v975)), 0x7fffffc0u));
      uint v1192 = (v1177 + 120u);
      float4 v1196 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1192, (v1192 + v975)), 0x7fffffc0u));
      uint v1199 = (v1177 + 32u);
      float4 v1203 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1199, (v1199 + v975)), 0x7fffffc0u));
      uint v1205 = (v1177 + 36u);
      float4 v1209 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1205, (v1205 + v975)), 0x7fffffc0u));
      uint v1211 = (v1177 + 40u);
      float4 v1215 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1211, (v1211 + v975)), 0x7fffffc0u));
      float v1221 = mad((((1.0 == v1182.x) && v687) ? v1187.x : 64.0), v362, (((1.0 == v1182.x) && v687) ? v1187.z : 0.0));
      float v1222 = (((1.0 == v1182.x) && v687) ? v1187.y : 64.0);
      float v1223 = (((1.0 == v1182.x) && v687) ? v1187.w : 0.0);
      float v1224 = mad(v1222, v342, v1223);
      if (!((0.0 < p723) || (0.0 > p723)))
      {
        p1250 = 0.0;
        p1251 = 0.0;
        p1252 = 0.0;
      }
      else
      {
        float4 v1231 = H_2Dn(min((asuint(v1196.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1222, v363, v1223), v1224));
        p1250 = (v1231.z * p723);
        p1251 = (v1231.w * p723);
        p1252 = (v1231.y * p723);
      }
      if (!((0.0 < p722) || (0.0 > p722)))
      {
        p1267 = p1250;
        p1268 = p1251;
        p1269 = p1252;
      }
      else
      {
        float4 v1258 = H_2Dn(min((asuint(v1196.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1221, v1224));
        p1267 = mad(v1258.z, p722, p1250);
        p1268 = mad(v1258.w, p722, p1251);
        p1269 = mad(v1258.y, p722, p1252);
      }
      float v1270 = (p1267 - v1209.x);
      uint v1276 = (v802 << 7u);
      uint v1277 = (v1276 + 16u);
      float4 v1281 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1277, (v1277 + v975)), 0x7fffffc0u));
      float4 v1286 = Fload4(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1276, (v1276 + v975)), 0x7fffffc0u));
      uint v1291 = (v1276 + 120u);
      float4 v1295 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1291, (v1291 + v975)), 0x7fffffc0u));
      uint v1298 = (v1276 + 32u);
      float4 v1302 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1298, (v1298 + v975)), 0x7fffffc0u));
      uint v1304 = (v1276 + 36u);
      float4 v1308 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1304, (v1304 + v975)), 0x7fffffc0u));
      uint v1310 = (v1276 + 40u);
      float4 v1314 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1310, (v1310 + v975)), 0x7fffffc0u));
      float v1318 = max(0.01, (v1270 * v1203.x));
      float v1319 = (((1.0 == v1281.x) && v687) ? v1286.y : 64.0);
      float v1320 = (((1.0 == v1281.x) && v687) ? v1286.w : 0.0);
      float v1321 = mad(v1319, v342, v1320);
      float v1324 = mad((((1.0 == v1281.x) && v687) ? v1286.x : 64.0), v362, (((1.0 == v1281.x) && v687) ? v1286.z : 0.0));
      if (!((0.0 < p723) || (0.0 > p723)))
      {
        p1350 = 0.0;
        p1351 = 0.0;
        p1352 = 0.0;
      }
      else
      {
        float4 v1331 = H_2Dn(min((asuint(v1295.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1319, v363, v1320), v1321));
        p1350 = (v1331.z * p723);
        p1351 = (v1331.w * p723);
        p1352 = (v1331.y * p723);
      }
      if (!((0.0 < p722) || (0.0 > p722)))
      {
        p1367 = p1350;
        p1368 = p1351;
        p1369 = p1352;
      }
      else
      {
        float4 v1358 = H_2Dn(min((asuint(v1295.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1324, v1321));
        p1367 = mad(v1358.z, p722, p1350);
        p1368 = mad(v1358.w, p722, p1351);
        p1369 = mad(v1358.y, p722, p1352);
      }
      float v1370 = (p1367 - v1308.x);
      float v1376 = max(0.01, (v1370 * v1302.x));
      uint v1377 = (v1012 << 7u);
      uint v1378 = (v1377 + 16u);
      float4 v1382 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1378, (v1378 + v975)), 0x7fffffc0u));
      float4 v1387 = Fload4(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1377, (v1377 + v975)), 0x7fffffc0u));
      uint v1392 = (v1377 + 120u);
      float4 v1396 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1392, (v1392 + v975)), 0x7fffffc0u));
      uint v1399 = (v1377 + 32u);
      float4 v1403 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1399, (v1399 + v975)), 0x7fffffc0u));
      uint v1405 = (v1377 + 36u);
      float4 v1409 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1405, (v1405 + v975)), 0x7fffffc0u));
      uint v1411 = (v1377 + 40u);
      float4 v1415 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1411, (v1411 + v975)), 0x7fffffc0u));
      float v1421 = mad((((1.0 == v1382.x) && v687) ? v1387.x : 64.0), v362, (((1.0 == v1382.x) && v687) ? v1387.z : 0.0));
      float v1422 = (((1.0 == v1382.x) && v687) ? v1387.y : 64.0);
      float v1423 = (((1.0 == v1382.x) && v687) ? v1387.w : 0.0);
      float v1424 = mad(v1422, v342, v1423);
      if (!((0.0 < p723) || (0.0 > p723)))
      {
        p1450 = 0.0;
        p1451 = 0.0;
        p1452 = 0.0;
      }
      else
      {
        float4 v1431 = H_2Dn(min((asuint(v1396.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1422, v363, v1423), v1424));
        p1450 = (v1431.z * p723);
        p1451 = (v1431.w * p723);
        p1452 = (v1431.y * p723);
      }
      if (!((0.0 < p722) || (0.0 > p722)))
      {
        p1467 = p1450;
        p1468 = p1451;
        p1469 = p1452;
      }
      else
      {
        float4 v1458 = H_2Dn(min((asuint(v1396.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1421, v1424));
        p1467 = mad(v1458.z, p722, p1450);
        p1468 = mad(v1458.w, p722, p1451);
        p1469 = mad(v1458.y, p722, p1452);
      }
      float v1470 = (p1467 - v1409.x);
      float v1476 = saturate((v1176 * v1106));
      float v1482 = saturate((v1318 * v1110));
      float v1488 = saturate((v1376 * v1108));
      float v1489 = ((-0.2) + v1035.x);
      float v1490 = ((-0.2) + v1215.x);
      float v1491 = ((-0.2) + v1314.x);
      float v1492 = ((-0.2) + v1415.x);
      float4 v1502 = Fload2(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), (332u + v48));
      float v1511 = mad((-19.0), saturate((1.754386 * v1489)), 20.0);
      float v1512 = mad((-19.0), saturate((1.754386 * v1490)), 20.0);
      float4 v1517 = H_2D(min((asuint(v1502.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(64u), float2(mad(0.984375, v362, 0.0078125), mad(0.984375, v363, 0.0078125)));
      float4 v1525 = H_2D(min((asuint(v1502.y) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(64u), float2(mad(0.9921875, v362, 0.00390625), mad(0.9921875, v363, 0.00390625)));
      float v1534 = max(0.01, (v1470 * v1403.x));
      float v1540 = saturate((v1534 * v1111));
      float v1544 = (1.0 / max(1e-30, max(max(max(v1476, v1482), v1488), v1540)));
      float v1570 = log2((v1476 * v1544));
      float v1571 = mad((-19.0), saturate((1.754386 * v1491)), 20.0);
      float v1572 = mad((-19.0), saturate((1.754386 * v1492)), 20.0);
      float v1573 = log2((v1482 * v1544));
      float v1574 = log2((v1488 * v1544));
      float v1580 = log2((v1540 * v1544));
      float v1599 = ((-0.001) + exp2((v1511 * v1570)));
      float v1601 = ((-0.001) + exp2((v1512 * v1573)));
      float v1602 = ((-0.001) + exp2((v1571 * v1574)));
      float v1604 = ((-0.001) + exp2((v1572 * v1580)));
      float v1607 = (1.0 / ((v1599 + v1601) + (v1602 + v1604)));
      float v1613 = saturate((v1599 * v1607));
      float v1618 = saturate((v1601 * v1607));
      float v1623 = saturate((v1602 * v1607));
      float v1628 = saturate((v1604 * v1607));
      float v1631 = (0.055 + v1517.x);
      float v1636 = log2((((0.04045 < v1517.x) && v687) ? (0.94786733 * v1631) : v1604));
      float v1640 = (((0.04045 < v1517.x) && v687) ? (2.4 * v1636) : v1604);
      float v1645 = (((0.04045 < v1517.x) ? false : v687) ? (0.07739938 * v1517.x) : (((0.04045 < v1517.x) && v687) ? exp2(v1640) : v1415.x));
      float v1648 = (0.055 + v1517.y);
      float v1653 = log2((((0.04045 < v1517.y) && v687) ? (0.94786733 * v1648) : v1640));
      float v1657 = (((0.04045 < v1517.y) && v687) ? (2.4 * v1653) : v1640);
      float v1662 = (((0.04045 < v1517.y) ? false : v687) ? (0.07739938 * v1517.y) : (((0.04045 < v1517.y) && v687) ? exp2(v1657) : v1403.x));
      float v1665 = (0.055 + v1517.z);
      float v1670 = log2((((0.04045 < v1517.z) && v687) ? (0.94786733 * v1665) : v1657));
      float v1678 = (((0.04045 < v1517.z) ? false : v687) ? (0.07739938 * v1517.z) : (((0.04045 < v1517.z) && v687) ? exp2((2.4 * v1670)) : v1376));
      if (!(0.0 < v1613))
      {
        p1937 = 0.0;
        p1938 = 0.0;
        p1939 = 0.0;
        p1940 = 0.0;
        p1941 = 0.0;
        p1942 = 0.0;
        p1943 = 0.0;
        p1944 = 0.0;
        p1945 = 0.0;
      }
      else
      {
        uint v1682 = (v964 + 52u);
        float4 v1686 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1682, (v1682 + v975)), 0x7fffffc0u));
        uint v1688 = (v964 + 112u);
        float4 v1692 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1688, (v1688 + v975)), 0x7fffffc0u));
        uint v1695 = (v964 + 20u);
        float4 v1699 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1695, (v1695 + v975)), 0x7fffffc0u));
        uint v1701 = (v964 + 24u);
        float4 v1705 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1701, (v1701 + v975)), 0x7fffffc0u));
        uint v1707 = (v964 + 28u);
        float4 v1711 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1707, (v1707 + v975)), 0x7fffffc0u));
        uint v1713 = (v964 + 44u);
        float4 v1717 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1713, (v1713 + v975)), 0x7fffffc0u));
        uint v1719 = (v964 + 48u);
        float4 v1723 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1719, (v1719 + v975)), 0x7fffffc0u));
        uint v1725 = (v964 + 116u);
        float4 v1729 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1725, (v1725 + v975)), 0x7fffffc0u));
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p1757 = 0.0;
          p1758 = 0.0;
          p1759 = 0.0;
        }
        else
        {
          float4 v1738 = H_2Dn(min((asuint(v1692.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1117, v363, v1118), v1119));
          p1757 = (v1738.z * p723);
          p1758 = (v1738.y * p723);
          p1759 = (v1738.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p1774 = p1757;
          p1775 = p1758;
          p1776 = p1759;
        }
        else
        {
          float4 v1765 = H_2Dn(min((asuint(v1692.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1116, v1119));
          p1774 = mad(v1765.z, p722, p1757);
          p1775 = mad(v1765.y, p722, p1758);
          p1776 = mad(v1765.x, p722, p1759);
        }
        float v1797 = (((0.0 < v1699.x) && v687) ? (1.0 - p1168) : p1168);
        float v1802 = (v1699.x * p1168);
        float v1803 = mad(0.0721, p1774, mad(0.2125, p1776, (0.7154 * p1775)));
        float v1808 = (v1723.x * v1797);
        float v1815 = mad(mad((v1686.x * v1662), v1803, (-p1775)), v1808, p1775);
        float v1816 = mad(mad((v1686.x * v1645), v1803, (-p1776)), v1808, p1776);
        float v1817 = mad(mad((v1686.x * v1678), v1803, (-p1774)), v1808, p1774);
        float v1825 = mad(0.0721, v1817, mad(0.2125, v1816, (0.7154 * v1815)));
        float v1832 = mad(mad((v1705.x * v1525.x), v1825, (-v1816)), v1802, v1816);
        float v1833 = mad(mad((v1705.x * v1525.y), v1825, (-v1815)), v1802, v1815);
        float v1834 = mad(mad((v1705.x * v1525.z), v1825, (-v1817)), v1802, v1817);
        float v1839 = (v1832 * v1613);
        float v1843 = (v1833 * v1613);
        float v1847 = (v1834 * v1613);
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p1868 = 0.0;
          p1869 = 0.0;
        }
        else
        {
          float4 v1854 = H_2Dn(min((asuint(v1729.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1117, v363, v1118), v1119));
          p1868 = (v1854.y * p723);
          p1869 = (v1854.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p1882 = p1868;
          p1883 = p1869;
        }
        else
        {
          float4 v1875 = H_2Dn(min((asuint(v1729.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1116, v1119));
          p1882 = mad(v1875.y, p722, p1868);
          p1883 = mad(v1875.x, p722, p1869);
        }
        float v1884 = mad(p1882, 2.0, (-1.0));
        float v1885 = mad(p1883, 2.0, (-1.0));
        bool v1902 = (((1.0 < v1711.x) || (1.0 > v1711.x)) && v687);
        float v1905 = (v1613 * p1168);
        float v1908 = mad((v1902 ? (v1885 * v1711.x) : v1885), 0.5, 0.5);
        float v1910 = mad((v1902 ? (v1884 * v1711.x) : v1884), 0.5, 0.5);
        p1937 = (v1905 * v1717.x);
        p1938 = v1847;
        p1939 = v1843;
        p1940 = v1839;
        p1941 = (v1613 * p1169);
        p1942 = (v1908 * v1613);
        p1943 = (v1910 * v1613);
        p1944 = (v1613 * p1167);
        p1945 = (mad(sqrt(max(0.0001, mad((-v1885), v1885, mad((-v1884), v1884, 1.0)))), 0.5, 0.5) * v1613);
      }
      if (!(0.0 < v1618))
      {
        p2179 = p1937;
        p2180 = p1938;
        p2181 = p1939;
        p2182 = p1940;
        p2183 = p1941;
        p2184 = p1942;
        p2185 = p1943;
        p2186 = p1944;
        p2187 = p1945;
      }
      else
      {
        uint v1949 = (v1177 + 52u);
        float4 v1953 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1949, (v1949 + v975)), 0x7fffffc0u));
        uint v1955 = (v1177 + 112u);
        float4 v1959 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1955, (v1955 + v975)), 0x7fffffc0u));
        uint v1962 = (v1177 + 20u);
        float4 v1966 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1962, (v1962 + v975)), 0x7fffffc0u));
        uint v1968 = (v1177 + 24u);
        float4 v1972 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1968, (v1968 + v975)), 0x7fffffc0u));
        uint v1974 = (v1177 + 28u);
        float4 v1978 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1974, (v1974 + v975)), 0x7fffffc0u));
        uint v1980 = (v1177 + 44u);
        float4 v1984 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1980, (v1980 + v975)), 0x7fffffc0u));
        uint v1986 = (v1177 + 48u);
        float4 v1990 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1986, (v1986 + v975)), 0x7fffffc0u));
        uint v1992 = (v1177 + 116u);
        float4 v1996 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v1992, (v1992 + v975)), 0x7fffffc0u));
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p2024 = 0.0;
          p2025 = 0.0;
          p2026 = 0.0;
        }
        else
        {
          float4 v2005 = H_2Dn(min((asuint(v1959.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1222, v363, v1223), v1224));
          p2024 = (v2005.z * p723);
          p2025 = (v2005.y * p723);
          p2026 = (v2005.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p2041 = p2024;
          p2042 = p2025;
          p2043 = p2026;
        }
        else
        {
          float4 v2032 = H_2Dn(min((asuint(v1959.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1221, v1224));
          p2041 = mad(v2032.z, p722, p2024);
          p2042 = mad(v2032.y, p722, p2025);
          p2043 = mad(v2032.x, p722, p2026);
        }
        float v2064 = (((0.0 < v1966.x) && v687) ? (1.0 - p1268) : p1268);
        float v2069 = (v1966.x * p1268);
        float v2070 = mad(0.0721, p2041, mad(0.2125, p2043, (0.7154 * p2042)));
        float v2075 = (v1990.x * v2064);
        float v2082 = mad(mad((v1953.x * v1662), v2070, (-p2042)), v2075, p2042);
        float v2083 = mad(mad((v1953.x * v1645), v2070, (-p2043)), v2075, p2043);
        float v2084 = mad(mad((v1953.x * v1678), v2070, (-p2041)), v2075, p2041);
        float v2092 = mad(0.0721, v2084, mad(0.2125, v2083, (0.7154 * v2082)));
        float v2102 = mad(mad(mad((v1972.x * v1525.x), v2092, (-v2083)), v2069, v2083), v1618, p1940);
        float v2103 = mad(mad(mad((v1972.x * v1525.y), v2092, (-v2082)), v2069, v2082), v1618, p1939);
        float v2104 = mad(mad(mad((v1972.x * v1525.z), v2092, (-v2084)), v2069, v2084), v1618, p1938);
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p2125 = 0.0;
          p2126 = 0.0;
        }
        else
        {
          float4 v2111 = H_2Dn(min((asuint(v1996.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1222, v363, v1223), v1224));
          p2125 = (v2111.y * p723);
          p2126 = (v2111.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p2139 = p2125;
          p2140 = p2126;
        }
        else
        {
          float4 v2132 = H_2Dn(min((asuint(v1996.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1221, v1224));
          p2139 = mad(v2132.y, p722, p2125);
          p2140 = mad(v2132.x, p722, p2126);
        }
        float v2141 = mad(p2139, 2.0, (-1.0));
        float v2142 = mad(p2140, 2.0, (-1.0));
        bool v2166 = (((1.0 < v1978.x) || (1.0 > v1978.x)) && v687);
        float v2173 = mad(mad((v2166 ? (v2141 * v1978.x) : v2141), 0.5, 0.5), v1618, p1943);
        float v2174 = mad(mad((v2166 ? (v2142 * v1978.x) : v2142), 0.5, 0.5), v1618, p1942);
        p2179 = mad((v1618 * p1268), v1984.x, p1937);
        p2180 = v2104;
        p2181 = v2103;
        p2182 = v2102;
        p2183 = mad(v1618, p1269, p1941);
        p2184 = v2174;
        p2185 = v2173;
        p2186 = mad(v1618, p1267, p1944);
        p2187 = mad(mad(sqrt(max(0.0001, mad((-v2142), v2142, mad((-v2141), v2141, 1.0)))), 0.5, 0.5), v1618, p1945);
      }
      if (!(0.0 < v1623))
      {
        p2421 = p2179;
        p2422 = p2180;
        p2423 = p2181;
        p2424 = p2182;
        p2425 = p2183;
        p2426 = p2184;
        p2427 = p2185;
        p2428 = p2186;
        p2429 = p2187;
      }
      else
      {
        uint v2191 = (v1276 + 52u);
        float4 v2195 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2191, (v2191 + v975)), 0x7fffffc0u));
        uint v2197 = (v1276 + 112u);
        float4 v2201 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2197, (v2197 + v975)), 0x7fffffc0u));
        uint v2204 = (v1276 + 20u);
        float4 v2208 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2204, (v2204 + v975)), 0x7fffffc0u));
        uint v2210 = (v1276 + 24u);
        float4 v2214 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2210, (v2210 + v975)), 0x7fffffc0u));
        uint v2216 = (v1276 + 28u);
        float4 v2220 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2216, (v2216 + v975)), 0x7fffffc0u));
        uint v2222 = (v1276 + 44u);
        float4 v2226 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2222, (v2222 + v975)), 0x7fffffc0u));
        uint v2228 = (v1276 + 48u);
        float4 v2232 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2228, (v2228 + v975)), 0x7fffffc0u));
        uint v2234 = (v1276 + 116u);
        float4 v2238 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2234, (v2234 + v975)), 0x7fffffc0u));
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p2266 = 0.0;
          p2267 = 0.0;
          p2268 = 0.0;
        }
        else
        {
          float4 v2247 = H_2Dn(min((asuint(v2201.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1319, v363, v1320), v1321));
          p2266 = (v2247.z * p723);
          p2267 = (v2247.y * p723);
          p2268 = (v2247.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p2283 = p2266;
          p2284 = p2267;
          p2285 = p2268;
        }
        else
        {
          float4 v2274 = H_2Dn(min((asuint(v2201.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1324, v1321));
          p2283 = mad(v2274.z, p722, p2266);
          p2284 = mad(v2274.y, p722, p2267);
          p2285 = mad(v2274.x, p722, p2268);
        }
        float v2306 = (((0.0 < v2208.x) && v687) ? (1.0 - p1368) : p1368);
        float v2311 = (v2208.x * p1368);
        float v2312 = mad(0.0721, p2283, mad(0.2125, p2285, (0.7154 * p2284)));
        float v2317 = (v2232.x * v2306);
        float v2324 = mad(mad((v2195.x * v1662), v2312, (-p2284)), v2317, p2284);
        float v2325 = mad(mad((v2195.x * v1645), v2312, (-p2285)), v2317, p2285);
        float v2326 = mad(mad((v2195.x * v1678), v2312, (-p2283)), v2317, p2283);
        float v2334 = mad(0.0721, v2326, mad(0.2125, v2325, (0.7154 * v2324)));
        float v2344 = mad(mad(mad((v2214.x * v1525.x), v2334, (-v2325)), v2311, v2325), v1623, p2182);
        float v2345 = mad(mad(mad((v2214.x * v1525.y), v2334, (-v2324)), v2311, v2324), v1623, p2181);
        float v2346 = mad(mad(mad((v2214.x * v1525.z), v2334, (-v2326)), v2311, v2326), v1623, p2180);
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p2367 = 0.0;
          p2368 = 0.0;
        }
        else
        {
          float4 v2353 = H_2Dn(min((asuint(v2238.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1319, v363, v1320), v1321));
          p2367 = (v2353.y * p723);
          p2368 = (v2353.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p2381 = p2367;
          p2382 = p2368;
        }
        else
        {
          float4 v2374 = H_2Dn(min((asuint(v2238.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1324, v1321));
          p2381 = mad(v2374.y, p722, p2367);
          p2382 = mad(v2374.x, p722, p2368);
        }
        float v2383 = mad(p2381, 2.0, (-1.0));
        float v2384 = mad(p2382, 2.0, (-1.0));
        bool v2408 = (((1.0 < v2220.x) || (1.0 > v2220.x)) && v687);
        float v2415 = mad(mad((v2408 ? (v2383 * v2220.x) : v2383), 0.5, 0.5), v1623, p2185);
        float v2416 = mad(mad((v2408 ? (v2384 * v2220.x) : v2384), 0.5, 0.5), v1623, p2184);
        p2421 = mad((v1623 * p1368), v2226.x, p2179);
        p2422 = v2346;
        p2423 = v2345;
        p2424 = v2344;
        p2425 = mad(v1623, p1369, p2183);
        p2426 = v2416;
        p2427 = v2415;
        p2428 = mad(v1623, p1367, p2186);
        p2429 = mad(mad(sqrt(max(0.0001, mad((-v2384), v2384, mad((-v2383), v2383, 1.0)))), 0.5, 0.5), v1623, p2187);
      }
      if (!(0.0 < v1628))
      {
        p2663 = p2421;
        p2664 = p2422;
        p2665 = p2423;
        p2666 = p2424;
        p2667 = p2425;
        p2668 = p2426;
        p2669 = p2427;
        p2670 = p2428;
        p2671 = p2429;
      }
      else
      {
        uint v2433 = (v1377 + 52u);
        float4 v2437 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2433, (v2433 + v975)), 0x7fffffc0u));
        uint v2439 = (v1377 + 112u);
        float4 v2443 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2439, (v2439 + v975)), 0x7fffffc0u));
        uint v2446 = (v1377 + 20u);
        float4 v2450 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2446, (v2446 + v975)), 0x7fffffc0u));
        uint v2452 = (v1377 + 24u);
        float4 v2456 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2452, (v2452 + v975)), 0x7fffffc0u));
        uint v2458 = (v1377 + 28u);
        float4 v2462 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2458, (v2458 + v975)), 0x7fffffc0u));
        uint v2464 = (v1377 + 44u);
        float4 v2468 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2464, (v2464 + v975)), 0x7fffffc0u));
        uint v2470 = (v1377 + 48u);
        float4 v2474 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2470, (v2470 + v975)), 0x7fffffc0u));
        uint v2476 = (v1377 + 116u);
        float4 v2480 = Fload1(H_Raw(min((v968 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v2476, (v2476 + v975)), 0x7fffffc0u));
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p2508 = 0.0;
          p2509 = 0.0;
          p2510 = 0.0;
        }
        else
        {
          float4 v2489 = H_2Dn(min((asuint(v2443.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1422, v363, v1423), v1424));
          p2508 = (v2489.z * p723);
          p2509 = (v2489.y * p723);
          p2510 = (v2489.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p2525 = p2508;
          p2526 = p2509;
          p2527 = p2510;
        }
        else
        {
          float4 v2516 = H_2Dn(min((asuint(v2443.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1421, v1424));
          p2525 = mad(v2516.z, p722, p2508);
          p2526 = mad(v2516.y, p722, p2509);
          p2527 = mad(v2516.x, p722, p2510);
        }
        float v2548 = (((0.0 < v2450.x) && v687) ? (1.0 - p1468) : p1468);
        float v2553 = (v2450.x * p1468);
        float v2554 = mad(0.0721, p2525, mad(0.2125, p2527, (0.7154 * p2526)));
        float v2559 = (v2474.x * v2548);
        float v2566 = mad(mad((v2437.x * v1662), v2554, (-p2526)), v2559, p2526);
        float v2567 = mad(mad((v2437.x * v1645), v2554, (-p2527)), v2559, p2527);
        float v2568 = mad(mad((v2437.x * v1678), v2554, (-p2525)), v2559, p2525);
        float v2576 = mad(0.0721, v2568, mad(0.2125, v2567, (0.7154 * v2566)));
        float v2586 = mad(mad(mad((v2456.x * v1525.x), v2576, (-v2567)), v2553, v2567), v1628, p2424);
        float v2587 = mad(mad(mad((v2456.x * v1525.y), v2576, (-v2566)), v2553, v2566), v1628, p2423);
        float v2588 = mad(mad(mad((v2456.x * v1525.z), v2576, (-v2568)), v2553, v2568), v1628, p2422);
        if (!((0.0 < p723) || (0.0 > p723)))
        {
          p2609 = 0.0;
          p2610 = 0.0;
        }
        else
        {
          float4 v2595 = H_2Dn(min((asuint(v2480.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(mad(v1422, v363, v1423), v1424));
          p2609 = (v2595.y * p723);
          p2610 = (v2595.x * p723);
        }
        if (!((0.0 < p722) || (0.0 > p722)))
        {
          p2623 = p2609;
          p2624 = p2610;
        }
        else
        {
          float4 v2616 = H_2Dn(min((asuint(v2480.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(67u), float2(v1421, v1424));
          p2623 = mad(v2616.y, p722, p2609);
          p2624 = mad(v2616.x, p722, p2610);
        }
        float v2625 = mad(p2623, 2.0, (-1.0));
        float v2626 = mad(p2624, 2.0, (-1.0));
        bool v2645 = (((1.0 < v2462.x) || (1.0 > v2462.x)) && v687);
        float v2657 = mad(mad((v2645 ? (v2625 * v2462.x) : v2625), 0.5, 0.5), v1628, p2427);
        float v2658 = mad(mad((v2645 ? (v2626 * v2462.x) : v2626), 0.5, 0.5), v1628, p2426);
        p2663 = mad((v1628 * p1468), v2468.x, p2421);
        p2664 = v2588;
        p2665 = v2587;
        p2666 = v2586;
        p2667 = mad(v1628, p1469, p2425);
        p2668 = v2658;
        p2669 = v2657;
        p2670 = mad(v1628, p1467, p2428);
        p2671 = mad(mad(sqrt(max(0.0001, mad((-v2626), v2626, mad((-v2625), v2625, 1.0)))), 0.5, 0.5), v1628, p2429);
      }
      p2677 = p2663;
      p2678 = p2664;
      p2679 = p2665;
      p2680 = p2666;
      p2681 = p2667;
      p2682 = p721;
      p2683 = (p2671 + p721);
      p2684 = mad(0.5, p721, p2668);
      p2685 = mad(0.5, p721, p2669);
      p2686 = p2670;
    }
    float v2687 = mad((-0.015625), v359, 1.0);
    float v2689 = (0.015625 * v358);
    float v2690 = frac(v2687);
    float v2692 = ((v2690 >= 1.0) ? 0.99999994 : v2690);
    uint v2694 = (v550 << 2u);
    bool v2698 = ((int)Uload1(t252, (v34 + 16u)).x < (int)0u);
    uint v2705 = (v2698 ? (Uload1(t252, (v34 + 16u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 16u)).x, 0x1fffffu) << 2u)).x);
    float4 v2712 = Fload1(H_Raw(min((v2698 ? 0x9423fu : Uload1(t252, (v34 + 16u)).x), 0xf423fu)), min(max(v2694, (v2694 + v2705)), 0x7fffffc0u));
    uint v2715 = (asuint(v2712.x) & 255u);
    float v2718 = (float)(int)(v2715 << 8u);
    uint v2724 = asuint((v2718 * v2687));
    uint v2729 = asuint((v2718 * v2689));
    uint v2730 = QuadReadLaneAt(v2724, 0u);
    uint v2731 = QuadReadLaneAt(v2724, 1u);
    uint v2732 = QuadReadLaneAt(v2724, 2u);
    uint v2733 = QuadReadLaneAt(v2729, 0u);
    uint v2734 = QuadReadLaneAt(v2729, 2u);
    uint v2735 = QuadReadLaneAt(v2729, 1u);
    float v2738 = (asfloat(v2731) - asfloat(v2730));
    float v2740 = (asfloat(v2732) - asfloat(v2730));
    float v2743 = (asfloat(v2734) - asfloat(v2733));
    float v2745 = (asfloat(v2735) - asfloat(v2733));
    float v2748 = mad(v2745, v2745, (v2738 * v2738));
    float v2749 = mad(v2743, v2743, (v2740 * v2740));
    float v2753 = log2(max(v2748, v2749));
    float v2761 = max(0.0, mad(0.5, v2753, (asfloat(v460.y) - min(2.0, ((v2753 - log2(min(v2748, v2749))) * 0.5)))));
    float v2763 = ((-8.0) + log2(v2718));
    uint v2765 = ubfe(12u, 8u, asuint(v2712.x));
    float v2766 = (float)(int)(uint)(int)v2761;
    float v2768 = mad(0.015625, v358, (-floor(v2689)));
    uint v2769 = (asuint(v2712.x) >> 20u);
    float v2771 = (1.0 + v2766);
    float v2773 = saturate((v2761 - v2766));
    if (((v2766 >= v2763) || (v2715 == 255u)))
    {
      p2802 = v2748;
      p2803 = v2734;
      p2804 = 15u;
      p2805 = 15u;
      p2806 = 15u;
    }
    else
    {
      uint v2776 = (uint)v2766;
      uint v2777 = (31u & v2776);
      float v2783 = (float)(int)(v2715 >> v2777);
      uint4 v2784 = H_CB(min(v454, 0xf423fu))[v455];
      uint v2788 = (uint)(int)mad(v2783, v2768, (float)(int)(v2769 >> v2777));
      float4 v2794 = H_2D(min((v2784.w & 0x7ffffffu), 0x9423eu)).Load(uint3(v2788, (uint)(int)mad(v2783, v2692, (float)(int)(v2765 >> v2777)), v2776));
      p2802 = v2794.x;
      p2803 = v2788;
      p2804 = ubfe(6u, 4u, asuint(v2794.x));
      p2805 = (15u & asuint(v2794.x));
      p2806 = ubfe(6u, 10u, asuint(v2794.x));
    }
    if (((v2771 >= v2763) || (v2715 == 255u)))
    {
      p2835 = asuint(v2763);
      p2836 = p2802;
      p2837 = 15u;
      p2838 = 15u;
      p2839 = 15u;
    }
    else
    {
      uint v2810 = (uint)v2771;
      uint v2811 = (31u & v2810);
      float v2817 = (float)(int)(v2715 >> v2811);
      uint4 v2818 = H_CB(min(v454, 0xf423fu))[v455];
      uint4 v2828 = H_2Du(min((v2818.w & 0x7ffffffu), 0x9423eu)).Load(uint3((uint)(int)mad(v2817, v2768, (float)(int)(v2769 >> v2811)), (uint)(int)mad(v2817, v2692, (float)(int)(v2765 >> v2811)), v2810));
      p2835 = v2810;
      p2836 = v2817;
      p2837 = ubfe(6u, 4u, v2828.x);
      p2838 = ubfe(6u, 10u, v2828.x);
      p2839 = (15u & v2828.x);
    }
    bool v2842 = (v521 || ((v460.z != 0u) && (0.0 < i.c3)));
    float v2848 = (((15u != p2805) && v2842) ? 1.0 : 0.0);
    float v2849 = ((((15u != p2839) && v2842) ? 1.0 : 0.0) - v2848);
    float v2850 = mad(v2849, v2773, v2848);
    if (((15u == p2839) ? false : !(15u == p2805)))
    {
      p3044 = v586;
      p3045 = asuint(v591);
      p3046 = v615;
      p3047 = v619;
      p3048 = v605;
      p3049 = v2849;
      p3050 = v540;
      p3051 = p2835;
      p3052 = p2836;
      p3053 = p2803;
    }
    else
    {
      float v2856 = (1.0 - v363);
      float4 v2865 = Fload1(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), (360u + v48));
      uint v2870 = min(asuint(v2865.x), (((uint)(-4) & ((uint)(8.0 * v2856) << 1u)) + ((uint)v540 >> 1u)));
      uint v2872 = (v2870 << 2u);
      uint v2873 = (64u + v2872);
      float4 v2877 = Fload1(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), min(max(v2873, (v2873 + v48)), 0x7fffffc0u));
      uint v2880 = (128u + v2872);
      float4 v2884 = Fload1(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), min(max(v2880, (v2880 + v48)), 0x7fffffc0u));
      uint v2887 = (192u + v2872);
      float4 v2891 = Fload1(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), min(max(v2887, (v2887 + v48)), 0x7fffffc0u));
      uint v2894 = (256u + v2872);
      float4 v2898 = Fload1(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), min(max(v2894, (v2894 + v48)), 0x7fffffc0u));
      if ((asuint(v2865.x) == 0u))
      {
        p2914 = v362;
        p2915 = v363;
      }
      else
      {
        p2914 = mad(v362, 4.0, (-floor((4.0 * v362))));
        p2915 = mad(v363, 4.0, (-floor((4.0 * v363))));
      }
      float4 v2920 = H_2Dn(min((asuint(v2877.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(78u), float2(p2914, p2915));
      float4 v2929 = H_2Dn(min((asuint(v2884.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(78u), float2(p2914, p2915));
      float4 v2937 = H_2Dn(min((asuint(v2891.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(78u), float2(p2914, p2915));
      if (!(0u != asuint(v2898.x)))
      {
        p2954 = v2929.z;
        p2955 = asuint(v2937.z);
      }
      else
      {
        float4 v2950 = H_2Dn(min((asuint(v2898.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(78u), float2(p2914, p2915));
        p2954 = v2950.y;
        p2955 = asuint(v2937.x);
      }
      float v2959 = mad(v2929.y, 2.0, (-1.0));
      float v2960 = mad(v2929.x, 2.0, (-1.0));
      float v2971 = inv_len(mad(v609, v609, mad(v601, v601, (v605 * v605))));
      float v2973 = inv_len(mad(v623, v623, mad(v615, v615, (v619 * v619))));
      float v2974 = inv_len(mad(v586, v586, mad(v591, v591, (v596 * v596))));
      float v2979 = (v2971 * v605);
      float v2992 = (v2973 * v619);
      float v2998 = sqrt(max(0.0001, mad((-v2960), v2960, mad((-v2959), v2959, 1.0))));
      float v3011 = (v2974 * v596);
      float v3020 = mad(v2960, (v2971 * v601), (v2959 * v2979));
      float v3029 = mad(v2960, (v2973 * v615), (v2959 * v2992));
      float v3031 = mad(v2960, (v2974 * v591), (v2959 * v3011));
      p3044 = (1.0 - v2937.y);
      p3045 = (((15u == p2839) ? ((15u == p2805) ? false : v2842) : ((15u == p2805) && v2842)) ? 1u : 0u);
      p3046 = mad(mad(v2998, (v2974 * v586), v3031), 0.5, 0.5);
      p3047 = mad(mad(v2998, (v2973 * v623), v3029), 0.5, 0.5);
      p3048 = mad(mad(v2998, (v2971 * v609), v3020), 0.5, 0.5);
      p3049 = v2920.x;
      p3050 = v2920.y;
      p3051 = asuint(v2920.z);
      p3052 = p2954;
      p3053 = p2955;
    }
    if (((15u == p2839) || (15u == p2805)))
    {
      p3058 = p3044;
      p3059 = p3045;
      p3060 = p3046;
      p3061 = p3047;
      p3062 = p3048;
      p3063 = p3049;
      p3064 = p3050;
      p3065 = p3051;
      p3066 = p3052;
      p3067 = p3053;
    }
    else
    {
      p3058 = 0.0;
      p3059 = 1u;
      p3060 = 0.0;
      p3061 = 0.0;
      p3062 = 0.0;
      p3063 = 0.0;
      p3064 = 0.0;
      p3065 = 0u;
      p3066 = 0.0;
      p3067 = 0u;
    }
    if (!(0u != p3059))
    {
      p3313 = p3058;
      p3314 = p3060;
      p3315 = p3061;
      p3316 = p3062;
      p3317 = p3063;
      p3318 = p3064;
      p3319 = p3065;
      p3320 = p3066;
      p3321 = p3067;
    }
    else
    {
      if ((15u == p2805))
      {
        p3170 = p3063;
        p3171 = p3064;
        p3172 = p3065;
        p3173 = p3060;
        p3174 = p3062;
        p3175 = p3061;
        p3176 = p3066;
        p3177 = p3058;
        p3178 = p3067;
      }
      else
      {
        float v3075 = (float)(v2715 >> p2805);
        uint4 v3089 = H_CB(min(v454, 0xf423fu))[v455];
        float v3099 = mad(0.969697, mad(v3075, v2768, (-(float)(int)(uint)(int)mul_test(v2768, v3075))), (0.015151516 + (float)p2806));
        float v3100 = mad(0.969697, mad(v3075, v2692, (-(float)(int)(uint)(int)mul_test(v2692, v3075))), (0.015151516 + (float)p2804));
        uint4 v3105 = dims(H_2D(min((v3089.x & 0x7ffffffu), 0x9423eu)), 0u);
        uint v3109 = (v3105.x - 1u);
        uint v3114 = (ubfe(14u, 2u, v3109) | ((v3105.y - 1u) << 14u));
        uint v3121 = ubfe(4u, 12u, (0x90000facu | ((v3105.w - 1u) << 16u)));
        float v3129 = (1.0 / (float)((ubfe(16u, 14u, v3114) + 1u) >> v3121));
        float v3130 = (1.0 / (float)(((((v3109 & 3u) | (v3114 << 2u)) & 65535u) + 1u) >> v3121));
        float v3133 = (264.0 * v3129);
        float v3136 = (264.0 * v3130);
        float v3141 = mul_test(v3133, v3100);
        float v3146 = mul_test(v3136, v3099);
        float4 v3147 = H_2D(min((v3089.x & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(78u), float2(v3146, v3141), v2766);
        float4 v3156 = H_2D(min((v3089.y & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(78u), float2(v3146, v3141), v2766);
        float4 v3164 = H_2D(min((v3089.z & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(78u), float2(v3146, v3141), v2766);
        p3170 = v3147.x;
        p3171 = v3147.y;
        p3172 = asuint(v3147.z);
        p3173 = 1.0;
        p3174 = v3156.x;
        p3175 = v3156.y;
        p3176 = v3156.z;
        p3177 = v3164.y;
        p3178 = asuint(v3164.z);
      }
      if ((15u == p2839))
      {
        p3278 = p3058;
        p3279 = p3060;
        p3280 = p3061;
        p3281 = p3062;
        p3282 = p3063;
        p3283 = p3064;
        p3284 = p3065;
        p3285 = p3066;
        p3286 = p3067;
      }
      else
      {
        float v3183 = (float)(v2715 >> p2839);
        uint4 v3197 = H_CB(min(v454, 0xf423fu))[v455];
        float v3207 = mad(0.969697, mad(v3183, v2768, (-(float)(int)(uint)(int)mul_test(v2768, v3183))), (0.015151516 + (float)p2838));
        float v3208 = mad(0.969697, mad(v3183, v2692, (-(float)(int)(uint)(int)mul_test(v2692, v3183))), (0.015151516 + (float)p2837));
        uint4 v3213 = dims(H_2D(min((v3197.x & 0x7ffffffu), 0x9423eu)), 0u);
        uint v3217 = (v3213.x - 1u);
        uint v3222 = (ubfe(14u, 2u, v3217) | ((v3213.y - 1u) << 14u));
        uint v3229 = ubfe(4u, 12u, (0x90000facu | ((v3213.w - 1u) << 16u)));
        float v3237 = (1.0 / (float)((ubfe(16u, 14u, v3222) + 1u) >> v3229));
        float v3238 = (1.0 / (float)(((((v3217 & 3u) | (v3222 << 2u)) & 65535u) + 1u) >> v3229));
        float v3241 = (264.0 * v3237);
        float v3244 = (264.0 * v3238);
        float v3249 = mul_test(v3241, v3208);
        float v3254 = mul_test(v3244, v3207);
        float4 v3259 = H_2D(min((v3197.z & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(78u), float2(v3254, v3249), v2771);
        float4 v3267 = H_2D(min((v3197.y & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(78u), float2(v3254, v3249), v2771);
        float4 v3271 = H_2D(min((v3197.x & 0x7ffffffu), 0x9423eu)).SampleLevel(H_Smp(78u), float2(v3254, v3249), v2771);
        p3278 = v3259.y;
        p3279 = 1.0;
        p3280 = v3267.y;
        p3281 = v3267.x;
        p3282 = v3271.x;
        p3283 = v3271.y;
        p3284 = asuint(v3271.z);
        p3285 = v3267.z;
        p3286 = asuint(v3259.z);
      }
      p3313 = mad((p3278 - p3177), v2773, p3177);
      p3314 = mad((p3279 - p3173), v2773, p3173);
      p3315 = mad((p3280 - p3175), v2773, p3175);
      p3316 = mad((p3281 - p3174), v2773, p3174);
      p3317 = mad((p3282 - p3170), v2773, p3170);
      p3318 = mad((p3283 - p3171), v2773, p3171);
      p3319 = asuint(mad((asfloat(p3284) - asfloat(p3172)), v2773, asfloat(p3172)));
      p3320 = mad((p3285 - p3176), v2773, p3176);
      p3321 = asuint(mad((asfloat(p3286) - asfloat(p3178)), v2773, asfloat(p3178)));
    }
    float v3322 = ((-0.00024414063) + v363);
    float v3323 = ((-0.00024414063) + v362);
    float v3324 = (0.00024414063 + v362);
    float v3325 = (0.00024414063 + v363);
    float v3329 = mad(p3320, p2682, p2677);
    float v3332 = mad(p3313, p2682, p2681);
    float v3333 = mad((p3316 - p2684), p2682, p2684);
    float v3334 = mad((p3315 - p2685), p2682, p2685);
    float v3336 = mad(asfloat(p3319), p2682, p2678);
    float4 v3339 = picture(p573).SampleLevel(s0, float2(v3323, v3322), 1.0);
    float4 v3344 = picture(p573).SampleLevel(s0, float2(v3323, v3325), 1.0);
    float4 v3349 = picture(p573).SampleLevel(s0, float2(v3324, v3325), 1.0);
    float4 v3354 = picture(p573).SampleLevel(s0, float2(v3324, v3322), 1.0);
    float v3359 = mad(p3318, p2682, p2679);
    float v3360 = mad(p3317, p2682, p2680);
    float4 v3361 = picture(p572).SampleLevel(s0, float2(v3324, v3325), 0.0);
    float4 v3365 = picture(p572).SampleLevel(s0, float2(v3323, v3325), 0.0);
    float4 v3369 = picture(p572).SampleLevel(s0, float2(v3323, v3322), 0.0);
    uint v3388 = (uint)(255.0 * v3339.y);
    uint v3389 = (uint)(255.0 * v3339.x);
    uint v3393 = (uint)(255.0 * v3354.y);
    float4 v3408 = picture(p572).SampleLevel(s0, float2(v3324, v3322), 0.0);
    uint v3412 = (uint)(255.0 * v3344.y);
    uint v3413 = (uint)(255.0 * v3349.y);
    uint v3417 = (uint)(255.0 * v3339.w);
    uint v3421 = (uint)(255.0 * v3344.x);
    uint v3423 = (uint)(255.0 * v3349.x);
    uint v3424 = (uint)(255.0 * v3354.x);
    float v3425 = (float)v3388;
    float v3429 = (float)v3412;
    uint v3442 = (uint)(255.0 * v3344.w);
    uint v3443 = (uint)(255.0 * v3349.w);
    uint v3446 = (uint)(255.0 * v3354.w);
    float v3449 = (float)v3389;
    float v3451 = (float)v3421;
    float v3453 = (((v3388 == v3393) && v2842) ? 1.0 : 0.0);
    uint v3458 = (uint)(255.0 * v3344.z);
    uint v3459 = (uint)(255.0 * v3349.z);
    float v3465 = (((v3412 == v3413) && v2842) ? 1.0 : 0.0);
    uint v3467 = (uint)(255.0 * v3339.z);
    uint v3468 = (uint)(255.0 * v3354.z);
    float v3469 = (float)v3417;
    float v3471 = (float)v3442;
    float v3481 = (v3365.y - v3369.y);
    float v3482 = (((v3389 == v3424) && v2842) ? 1.0 : 0.0);
    float v3489 = (float)v3467;
    float v3491 = (float)v3458;
    float v3492 = (((v3421 == v3423) && v2842) ? 1.0 : 0.0);
    float v3495 = (((v3417 == v3446) && v2842) ? 1.0 : 0.0);
    float v3498 = saturate((((1.0 - v3369.y) - v3369.x) - v3369.z));
    float v3505 = frac(mad(2048.0, v362, (-0.5)));
    float v3507 = ((v3505 >= 1.0) ? 0.99999994 : v3505);
    float v3508 = (v3365.x - v3369.x);
    float v3512 = (((v3442 == v3443) && v2842) ? 1.0 : 0.0);
    float v3516 = (((v3388 == v3412) && v2842) ? 1.0 : 0.0);
    float v3522 = (((v3467 == v3468) && v2842) ? 1.0 : 0.0);
    float v3525 = (((v3458 == v3459) && v2842) ? 1.0 : 0.0);
    float v3528 = (((v3389 == v3421) && v2842) ? 1.0 : 0.0);
    bool v3536 = (((uint)mad(v3453, ((float)v3393 - v3425), v3425) == (uint)mad(v3465, ((float)v3413 - v3429), v3429)) && v2842);
    bool v3544 = (((uint)mad(v3482, ((float)v3424 - v3449), v3449) == (uint)mad(v3492, ((float)v3423 - v3451), v3451)) && v2842);
    bool v3549 = (((uint)mad(v3495, ((float)v3446 - v3469), v3469) == (uint)mad(v3512, ((float)v3443 - v3471), v3471)) && v2842);
    float v3551 = saturate((((1.0 - v3365.y) - v3365.x) - v3365.z));
    float v3554 = (v3408.y - v3369.y);
    float v3556 = (v3408.x - v3369.x);
    float v3562 = (v3453 * v3554);
    float v3578 = (v3482 * v3556);
    float v3589 = (v3365.z - v3369.z);
    float v3592 = mad((v3536 ? 1.0 : 0.0), mad(v3465, (v3361.y - v3365.y), (v3365.y - mad(v3453, v3554, v3369.y))), mad(v3453, v3554, (-(v3516 * v3481))));
    float v3596 = frac(mad(2048.0, v363, (-0.5)));
    float v3598 = ((v3596 >= 1.0) ? 0.99999994 : v3596);
    float v3600 = mad((v3544 ? 1.0 : 0.0), mad(v3492, (v3361.x - v3365.x), (v3365.x - mad(v3482, v3556, v3369.x))), mad(v3482, v3556, (-(v3528 * v3508))));
    uint v3603 = (v3388 << 7u);
    uint v3604 = (v3603 + 80u);
    bool v3608 = ((int)Uload1(t252, (v34 + 28u)).x < (int)0u);
    uint v3615 = (v3608 ? (Uload1(t252, (v34 + 28u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 28u)).x, 0x1fffffu) << 2u)).x);
    float4 v3622 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3604, (v3604 + v3615)), 0x7fffffc0u));
    float v3624 = (saturate((((1.0 - v3408.y) - v3408.x) - v3408.z)) - v3498);
    float v3625 = (v3408.z - v3369.z);
    float v3627 = (((v3467 == v3458) && v2842) ? 1.0 : 0.0);
    float v3634 = mad(mad(v3592, v3507, mad(v3516, v3481, (-(v3507 * v3562)))), v3598, mad(v3507, v3562, v3369.y));
    uint v3635 = (v3389 << 7u);
    uint v3636 = (v3635 + 60u);
    float4 v3640 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3636, (v3636 + v3615)), 0x7fffffc0u));
    uint v3642 = (v3635 + 80u);
    float4 v3646 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3642, (v3642 + v3615)), 0x7fffffc0u));
    float v3649 = (v3551 - v3498);
    float v3655 = (v3522 * v3625);
    uint v3658 = (v3417 << 7u);
    uint v3659 = (v3658 + 60u);
    float4 v3663 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3659, (v3659 + v3615)), 0x7fffffc0u));
    uint v3665 = (v3467 << 7u);
    uint v3666 = (v3665 + 80u);
    float4 v3670 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3666, (v3666 + v3615)), 0x7fffffc0u));
    uint v3672 = (v3658 + 80u);
    float4 v3676 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3672, (v3672 + v3615)), 0x7fffffc0u));
    float v3679 = (((v3417 == v3442) && v2842) ? 1.0 : 0.0);
    float v3689 = (v3495 * v3624);
    uint v3691 = (v3665 + 60u);
    float4 v3695 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3691, (v3691 + v3615)), 0x7fffffc0u));
    float v3711 = mad((v3549 ? 1.0 : 0.0), mad(v3512, (saturate((((1.0 - v3361.y) - v3361.x) - v3361.z)) - v3551), (v3551 - mad(v3495, v3624, v3498))), mad(v3495, v3624, (-(v3679 * v3649))));
    bool v3712 = (((uint)mad(v3522, ((float)v3468 - v3489), v3489) == (uint)mad(v3525, ((float)v3459 - v3491), v3491)) && v2842);
    float v3718 = mad(mad(v3600, v3507, mad(v3528, v3508, (-(v3507 * v3578)))), v3598, mad(v3507, v3578, v3369.x));
    float v3720 = mad((v3712 ? 1.0 : 0.0), mad(v3525, (v3361.z - v3365.z), (v3365.z - mad(v3522, v3625, v3369.z))), mad(v3522, v3625, (-(v3627 * v3589))));
    uint v3721 = (v3603 + 60u);
    float4 v3725 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3721, (v3721 + v3615)), 0x7fffffc0u));
    float v3731 = mad(mad(v3711, v3507, mad(v3679, v3649, (-(v3507 * v3689)))), v3598, mad(v3507, v3689, v3498));
    float v3732 = mad(mad(v3720, v3507, mad(v3627, v3589, (-(v3507 * v3655)))), v3598, mad(v3507, v3655, v3369.z));
    float v3738 = round(v3640.x);
    float v3741 = mad(v3670.x, v3732, mad(v3676.x, v3731, mad(v3646.x, v3718, (v3622.x * v3634))));
    float v3742 = round(v3695.x);
    float v3747 = saturate((((-0.2) * ((-10.0) + i.pos.w)) + 1.0));
    float v3749 = mad((p3314 - p2683), p2682, p2683);
    float v3750 = round(v3663.x);
    float v3751 = round(v3725.x);
    float v3752 = max(0.01, saturate(mad(v3741, mad(asfloat(p3321), p2682, ((-0.49411765) + p2686)), 0.49411765)));
    if (!(0.0 < v3747))
    {
      p4346 = v3336;
      p4347 = v3359;
      p4348 = v3360;
      p4349 = v3332;
      p4350 = v3749;
      p4351 = v3333;
      p4352 = v3334;
    }
    else
    {
      uint v3756 = (v3635 + 64u);
      float4 v3760 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3756, (v3756 + v3615)), 0x7fffffc0u));
      float4 v3766 = Fload1(H_Raw(min((v38 ? 0x9423fu : Uload1(t252, (v34 + 4u)).x), 0xf423fu)), (356u + v48));
      float v3770 = saturate((v3747 * v3760.x));
      float v3772 = saturate((v3747 * v3760.y));
      float v3773 = (v3772 + v3770);
      if (!((0.0 < v3773) || (0.0 > v3773)))
      {
        p3904 = v3336;
        p3905 = v3359;
        p3906 = v3360;
        p3907 = v3332;
        p3908 = v3749;
        p3909 = v3333;
        p3910 = v3334;
      }
      else
      {
        float v3784 = mad(v3334, 2.0, (-1.0));
        float v3785 = mad(v3333, 2.0, (-1.0));
        float v3791 = (saturate((max(1.0, v3760.y) * v3747)) * v3718);
        bool v3798 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
        uint v3808 = (v3798 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
        float4 v3809 = Fload3(H_Raw(min((v3798 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v3808);
        float4 v3816 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3635, (v3635 + v3615)), 0x7fffffc0u));
        uint v3821 = (v3635 + 16u);
        float4 v3825 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3821, (v3821 + v3615)), 0x7fffffc0u));
        float v3831 = sqrt(mad(v3809.z, v3809.z, mad(v3809.y, v3809.y, (v3809.x * v3809.x))));
        float v3840 = (mad((((1.0 == v3825.x) && v2842) ? v3816.x : 64.0), v362, (((1.0 == v3825.x) && v2842) ? v3816.z : 0.0)) * v3760.z);
        float v3841 = (mad((((1.0 == v3825.x) && v2842) ? v3816.y : 64.0), v363, (((1.0 == v3825.x) && v2842) ? v3816.w : 0.0)) * v3760.w);
        float4 v3844 = H_2DA(min((asuint(v3766.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v3840 * v3831), (v3841 * v3831), v3738));
        float v3849 = mad(v3844.x, 2.0, (-1.0));
        float v3850 = (v3791 * mad(v3844.y, 2.0, (-1.0)));
        float v3851 = (v3791 * v3849);
        float v3853 = mad((-(v3770 * v3718)), v3849, 1.0);
        float v3856 = mad(v3850, v3772, v3784);
        float v3857 = mad(v3851, v3772, v3785);
        float v3886 = (mad(((-1.0) + sqrt(max(0.0001, mad((-v3851), v3851, mad((-v3850), v3850, 1.0))))), v3772, 1.0) * sqrt(max(0.0001, mad((-v3785), v3785, mad((-v3784), v3784, 1.0)))));
        float v3891 = inv_len(mad(v3886, v3886, mad(v3857, v3857, (v3856 * v3856))));
        float v3893 = mad((-mad(mad(((-0.5) + v3844.z), v3718, 0.5), 2.0, (-1.0))), v3770, 1.0);
        p3904 = (v3853 * v3336);
        p3905 = (v3853 * v3359);
        p3906 = (v3853 * v3360);
        p3907 = (v3893 * v3332);
        p3908 = mad((0.5 * v3886), v3891, 0.5);
        p3909 = mad((0.5 * v3857), v3891, 0.5);
        p3910 = mad((0.5 * v3856), v3891, 0.5);
      }
      uint v3911 = (v3603 + 64u);
      float4 v3915 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3911, (v3911 + v3615)), 0x7fffffc0u));
      float v3921 = saturate((v3747 * v3915.x));
      float v3923 = saturate((v3747 * v3915.y));
      float v3924 = (v3923 + v3921);
      if (!((0.0 < v3924) || (0.0 > v3924)))
      {
        p4051 = p3904;
        p4052 = p3905;
        p4053 = p3906;
        p4054 = p3907;
        p4055 = p3908;
        p4056 = p3909;
        p4057 = p3910;
      }
      else
      {
        float v3931 = mad(p3909, 2.0, (-1.0));
        float v3934 = mad(p3910, 2.0, (-1.0));
        float v3936 = (saturate((max(1.0, v3915.y) * v3747)) * v3634);
        bool v3944 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
        uint v3954 = (v3944 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
        float4 v3955 = Fload3(H_Raw(min((v3944 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v3954);
        float4 v3962 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3603, (v3603 + v3615)), 0x7fffffc0u));
        uint v3967 = (v3603 + 16u);
        float4 v3971 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3967, (v3967 + v3615)), 0x7fffffc0u));
        float v3978 = sqrt(mad(v3955.z, v3955.z, mad(v3955.y, v3955.y, (v3955.x * v3955.x))));
        float v3987 = (mad((((1.0 == v3971.x) && v2842) ? v3962.x : 64.0), v362, (((1.0 == v3971.x) && v2842) ? v3962.z : 0.0)) * v3915.z);
        float v3988 = (mad((((1.0 == v3971.x) && v2842) ? v3962.y : 64.0), v363, (((1.0 == v3971.x) && v2842) ? v3962.w : 0.0)) * v3915.w);
        float4 v3991 = H_2DA(min((asuint(v3766.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v3987 * v3978), (v3988 * v3978), v3751));
        float v3996 = mad(v3991.x, 2.0, (-1.0));
        float v3997 = (v3936 * mad(v3991.y, 2.0, (-1.0)));
        float v3998 = (v3936 * v3996);
        float v4000 = mad((-(v3921 * v3634)), v3996, 1.0);
        float v4003 = mad(v3997, v3923, v3934);
        float v4004 = mad(v3998, v3923, v3931);
        float v4033 = (mad(((-1.0) + sqrt(max(0.0001, mad((-v3998), v3998, mad((-v3997), v3997, 1.0))))), v3923, 1.0) * sqrt(max(0.0001, mad((-v3931), v3931, mad((-v3934), v3934, 1.0)))));
        float v4038 = inv_len(mad(v4033, v4033, mad(v4004, v4004, (v4003 * v4003))));
        float v4040 = mad((-mad(mad(((-0.5) + v3991.z), v3634, 0.5), 2.0, (-1.0))), v3921, 1.0);
        p4051 = (v4000 * p3904);
        p4052 = (v4000 * p3905);
        p4053 = (v4000 * p3906);
        p4054 = (v4040 * p3907);
        p4055 = mad((0.5 * v4033), v4038, 0.5);
        p4056 = mad((0.5 * v4004), v4038, 0.5);
        p4057 = mad((0.5 * v4003), v4038, 0.5);
      }
      uint v4058 = (v3665 + 64u);
      float4 v4062 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v4058, (v4058 + v3615)), 0x7fffffc0u));
      float v4068 = saturate((v3747 * v4062.x));
      float v4070 = saturate((v3747 * v4062.y));
      float v4071 = (v4070 + v4068);
      if (!((0.0 < v4071) || (0.0 > v4071)))
      {
        p4198 = p4051;
        p4199 = p4052;
        p4200 = p4053;
        p4201 = p4054;
        p4202 = p4055;
        p4203 = p4056;
        p4204 = p4057;
      }
      else
      {
        float v4078 = mad(p4057, 2.0, (-1.0));
        float v4081 = mad(p4056, 2.0, (-1.0));
        float v4085 = (saturate((max(1.0, v4062.y) * v3747)) * v3732);
        bool v4091 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
        uint v4101 = (v4091 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
        float4 v4102 = Fload3(H_Raw(min((v4091 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v4101);
        float4 v4109 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3665, (v3665 + v3615)), 0x7fffffc0u));
        uint v4114 = (v3665 + 16u);
        float4 v4118 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v4114, (v4114 + v3615)), 0x7fffffc0u));
        float v4125 = sqrt(mad(v4102.z, v4102.z, mad(v4102.y, v4102.y, (v4102.x * v4102.x))));
        float v4134 = (mad((((1.0 == v4118.x) && v2842) ? v4109.x : 64.0), v362, (((1.0 == v4118.x) && v2842) ? v4109.z : 0.0)) * v4062.z);
        float v4135 = (mad((((1.0 == v4118.x) && v2842) ? v4109.y : 64.0), v363, (((1.0 == v4118.x) && v2842) ? v4109.w : 0.0)) * v4062.w);
        float4 v4138 = H_2DA(min((asuint(v3766.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v4134 * v4125), (v4135 * v4125), v3742));
        float v4143 = mad(v4138.x, 2.0, (-1.0));
        float v4144 = (v4085 * mad(v4138.y, 2.0, (-1.0)));
        float v4145 = (v4085 * v4143);
        float v4147 = mad((-(v4068 * v3732)), v4143, 1.0);
        float v4150 = mad(v4144, v4070, v4078);
        float v4151 = mad(v4145, v4070, v4081);
        float v4177 = (mad(((-1.0) + sqrt(max(0.0001, mad((-v4145), v4145, mad((-v4144), v4144, 1.0))))), v4070, 1.0) * sqrt(max(0.0001, mad((-v4081), v4081, mad((-v4078), v4078, 1.0)))));
        float v4182 = inv_len(mad(v4177, v4177, mad(v4151, v4151, (v4150 * v4150))));
        float v4187 = mad((-mad(mad(((-0.5) + v4138.z), v3732, 0.5), 2.0, (-1.0))), v4068, 1.0);
        p4198 = (v4147 * p4051);
        p4199 = (v4147 * p4052);
        p4200 = (v4147 * p4053);
        p4201 = (v4187 * p4054);
        p4202 = mad((0.5 * v4177), v4182, 0.5);
        p4203 = mad((0.5 * v4151), v4182, 0.5);
        p4204 = mad((0.5 * v4150), v4182, 0.5);
      }
      uint v4205 = (v3658 + 64u);
      float4 v4209 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v4205, (v4205 + v3615)), 0x7fffffc0u));
      float v4215 = saturate((v3747 * v4209.x));
      float v4217 = saturate((v3747 * v4209.y));
      float v4218 = (v4217 + v4215);
      if (!((0.0 < v4218) || (0.0 > v4218)))
      {
        p4346 = p4198;
        p4347 = p4199;
        p4348 = p4200;
        p4349 = p4201;
        p4350 = p4202;
        p4351 = p4203;
        p4352 = p4204;
      }
      else
      {
        float v4225 = mad(p4204, 2.0, (-1.0));
        float v4226 = mad(p4203, 2.0, (-1.0));
        float v4232 = (saturate((max(1.0, v4209.y) * v3747)) * v3731);
        bool v4239 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
        uint v4249 = (v4239 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
        float4 v4250 = Fload3(H_Raw(min((v4239 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v4249);
        float4 v4257 = Fload4(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v3658, (v3658 + v3615)), 0x7fffffc0u));
        uint v4262 = (v3658 + 16u);
        float4 v4266 = Fload1(H_Raw(min((v3608 ? 0x9423fu : Uload1(t252, (v34 + 28u)).x), 0xf423fu)), min(max(v4262, (v4262 + v3615)), 0x7fffffc0u));
        float v4272 = sqrt(mad(v4250.z, v4250.z, mad(v4250.y, v4250.y, (v4250.x * v4250.x))));
        float v4281 = (mad((((1.0 == v4266.x) && v2842) ? v4257.x : 64.0), v362, (((1.0 == v4266.x) && v2842) ? v4257.z : 0.0)) * v4209.z);
        float v4282 = (mad((((1.0 == v4266.x) && v2842) ? v4257.y : 64.0), v363, (((1.0 == v4266.x) && v2842) ? v4257.w : 0.0)) * v4209.w);
        float4 v4285 = H_2DA(min((asuint(v3766.x) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v4281 * v4272), (v4282 * v4272), v3750));
        float v4290 = mad(v4285.x, 2.0, (-1.0));
        float v4291 = (v4232 * mad(v4285.y, 2.0, (-1.0)));
        float v4292 = (v4232 * v4290);
        float v4294 = mad((-(v4215 * v3731)), v4290, 1.0);
        float v4297 = mad(v4291, v4217, v4225);
        float v4298 = mad(v4292, v4217, v4226);
        float v4324 = (mad(((-1.0) + sqrt(max(0.0001, mad((-v4292), v4292, mad((-v4291), v4291, 1.0))))), v4217, 1.0) * sqrt(max(0.0001, mad((-v4226), v4226, mad((-v4225), v4225, 1.0)))));
        float v4332 = inv_len(mad(v4324, v4324, mad(v4298, v4298, (v4297 * v4297))));
        float v4334 = mad((-mad(mad(((-0.5) + v4285.z), v3731, 0.5), 2.0, (-1.0))), v4215, 1.0);
        p4346 = (v4294 * p4198);
        p4347 = (v4294 * p4199);
        p4348 = (v4294 * p4200);
        p4349 = (v4334 * p4201);
        p4350 = mad((0.5 * v4324), v4332, 0.5);
        p4351 = mad((0.5 * v4298), v4332, 0.5);
        p4352 = mad((0.5 * v4297), v4332, 0.5);
      }
    }
    float v4355 = mad(p4351, 2.0, (-1.0));
    float v4357 = (p4350 + p4350);
    float4 v4362 = picture(p574).SampleLevel(H_Smp(64u), float2(mad(0.99609375, v362, 0.001953125), mad(0.99609375, v363, 0.001953125)), 2.0);
    float4 v4372 = picture(p575).Sample(H_Smp(64u), float2(mad(0.9921875, v362, 0.00390625), mad(0.9921875, v363, 0.00390625)));
    float v4374 = mad(p4352, 2.0, (-1.0));
    float v4375 = mad(v4362.y, (-2.0), 1.0);
    float v4376 = mad(v4362.x, (-2.0), 1.0);
    float v4378 = (v4375 * v2850);
    float v4380 = mad(mad(v4362.z, 2.0, (-1.0)), v2850, (1.0 - v2850));
    float v4381 = (1.0 / v4357);
    float v4388 = mad(v4357, v4380, mad(v4355, (v4376 * v2850), mul_test(v4374, v4378)));
    float v4392 = mul_test(v4374, v4388);
    float v4396 = mul_test(v4355, v4388);
    float v4407 = mad((-v4375), v2850, mul_test(v4381, v4392));
    float v4409 = mad((-v4376), v2850, mul_test(v4381, v4396));
    float v4410 = (v4388 - v4380);
    float v4414 = inv_len(mad(v4410, v4410, mad(v4409, v4409, (v4407 * v4407))));
    float v4419 = mul_test(v4414, v4407);
    float v4423 = mul_test(v4414, v4409);
    float v4442 = sqrt(max(0.0001, mad((-v4423), v4423, mad((-v4419), v4419, 1.0))));
    float v4443 = mad(v4442, i.t2.y, mad(v4423, i.t4.y, mul_test(i.t5.y, v4419)));
    float v4444 = mad(v4442, i.t2.x, mad(v4423, i.t4.x, mul_test(i.t5.x, v4419)));
    float v4445 = mad(v4442, i.t2.z, mad(v4423, i.t4.z, mul_test(i.t5.z, v4419)));
    float v4449 = inv_len(mad(v4445, v4445, mad(v4444, v4444, (v4443 * v4443))));
    p4469 = v3329;
    p4470 = p4346;
    p4471 = p4347;
    p4472 = p4348;
    p4473 = p4349;
    p4474 = v4372.x;
    p4475 = v3752;
    p4476 = mul_test(v4449, v4445);
    p4477 = mul_test(v4449, v4444);
    p4478 = mul_test(v4449, v4443);
    p4479 = (v3752 * v491);
  }
  if (v524)
  {
  }
  else
  {
    uint v4485 = (uint)i.pos.x;
    uint v4488 = ((((uint)(int)(8.0 * v363) << 3u) + (uint)(int)(8.0 * v362)) << 2u);
    uint4 v4490 = Uload2(t252, (v34 + 16u));
    uint v4501 = max(v4488, (v4488 + (((int)v4490.x < (int)0u) ? (v4490.x << 4u) : Uload1(t253, (min(v4490.x, 0x1fffffu) << 2u)).x)));
    float4 v4506 = Fload1(H_Raw(min((((int)v4490.x < (int)0u) ? 0x9423fu : v4490.x), 0xf423fu)), min(v4501, 0x7fffffc0u));
    float4 v4522 = Fload2(H_Raw(min((((int)v4490.y < (int)0u) ? 0x9423fu : v4490.y), 0xf423fu)), (68u + (((int)v4490.y < (int)0u) ? (v4490.y << 4u) : Uload1(t253, (min(v4490.y, 0x1fffffu) << 2u)).x)));
    float v4525 = (0.015625 * v358);
    float v4526 = mad((-0.015625), v359, 1.0);
    float v4527 = (0.004166667 * v4522.x);
    float v4530 = (0.0074074073 * v4522.y);
    float v4533 = frac(v4526);
    uint v4536 = (uint)v4527;
    float v4542 = (1.0 / (float)v4536);
    uint v4546 = (uint)(4294966800.0 * v4542);
    uint v4554 = (v4485 - (umul64(v4485, (v4546 + umul64(v4546, ((0u - v4536) * v4546)).x)).x * v4536));
    bool v4557 = (v521 || ((v460.z != 0u) && (0.0 < i.c3)));
    uint v4559 = (((v4536 <= v4554) && v4557) ? (v4554 - v4536) : v4554);
    uint v4560 = (asuint(v4506.x) & 255u);
    float v4564 = (float)(int)(v4560 << 8u);
    uint v4566 = asuint((v4564 * v4526));
    uint v4568 = asuint((v4564 * v4525));
    uint v4570 = QuadReadLaneAt(v4566, 0u);
    uint v4571 = QuadReadLaneAt(v4566, 2u);
    uint v4572 = QuadReadLaneAt(v4566, 1u);
    uint v4573 = QuadReadLaneAt(v4568, 0u);
    uint v4574 = QuadReadLaneAt(v4568, 2u);
    uint v4575 = QuadReadLaneAt(v4568, 1u);
    float v4578 = (asfloat(v4571) - asfloat(v4570));
    float v4580 = (asfloat(v4572) - asfloat(v4570));
    float v4583 = (asfloat(v4574) - asfloat(v4573));
    float v4585 = (asfloat(v4575) - asfloat(v4573));
    float v4589 = mad(v4583, v4583, (v4578 * v4578));
    float v4590 = mad(v4585, v4585, (v4580 * v4580));
    float v4595 = log2(max(v4590, v4589));
    float v4604 = (float)(int)(uint)(int)max(0.0, mad(0.5, v4595, (asfloat(v460.y) - min(2.0, ((v4595 - log2(min(v4590, v4589))) * 0.5)))));
    uint v4605 = (uint)v4604;
    uint v4606 = (31u & v4605);
    float v4612 = (float)(int)(v4560 >> v4606);
    uint v4618 = (uint)(int)mad(v4612, ((v4533 >= 1.0) ? 0.99999994 : v4533), (float)(int)(ubfe(12u, 8u, asuint(v4506.x)) >> v4606));
    float v4620 = (float)(int)(uint)(int)mad(v4612, mad(0.015625, v358, (-floor(v4525))), (float)(int)((asuint(v4506.x) >> 20u) >> v4606));
    uint v4626 = (((v4604 < ((-8.0) + log2(v4564))) && ((v4560 != 255u) && v4557)) ? v4605 : 15u);
    uint v4627 = (uint)v4620;
    uint v4628 = (uint)(float)(int)v4618;
    if (!((uint)(0.0020833334 * v4522.x) == (((v4536 <= v4559) && v4557) ? (v4559 - v4536) : v4559)))
    {
      p4664 = 0u;
    }
    else
    {
      uint v4632 = (uint)v4530;
      uint v4633 = (uint)i.pos.y;
      float v4636 = (1.0 / (float)v4632);
      uint v4640 = (uint)(4294966800.0 * v4636);
      uint v4648 = (v4633 - (umul64(v4633, (v4640 + umul64(v4640, ((0u - v4632) * v4640)).x)).x * v4632));
      uint v4652 = (((v4632 <= v4648) && v4557) ? (v4648 - v4632) : v4648);
      uint v4661 = ((((uint)(0.0037037036 * v4522.y) == (((v4632 <= v4652) && v4557) ? (v4652 - v4632) : v4652)) && v4557) ? (uint)(-1) : 0u);
      p4664 = v4661;
    }
    if ((((uint)(-1) == p4664) ? !(15u != v4626) : true))
    {
    }
    else
    {
      uint v4672 = asuint((1.0 / v4530));
      uint v4674 = ((asuint(v4530) & 0x7fffffu) | 0x800000u);
      float v4688 = ((float)(int)(v4674 * ((v4672 & 0x7fffffu) | 0x800000u)) * ((asfloat((v4672 & 0x7fffffffu)) * asfloat((asuint(v4530) & 0x7f800000u))) * 1.1920929e-7));
      uint v4691 = (v4672 - (uint)(int)round(v4688));
      uint v4695 = ((v4674 * ((v4691 & 0x7fffffu) | 0x800000u)) << 1u);
      uint v4703 = (((ubfe(8u, 23u, asuint(v4530)) - 1u) <= 250u) ? ((v4691 - (((int)v4695 > (int)v4674) ? 1u : 0u)) + (((int)v4695 < (int)(0u - v4674)) ? 1u : 0u)) : v4672);
      uint v4709 = asuint((1.0 / v4527));
      uint v4711 = ((asuint(v4527) & 0x7fffffu) | 0x800000u);
      float v4725 = ((float)(int)(v4711 * ((v4709 & 0x7fffffu) | 0x800000u)) * ((asfloat((v4709 & 0x7fffffffu)) * asfloat((asuint(v4527) & 0x7f800000u))) * 1.1920929e-7));
      uint v4728 = (v4709 - (uint)(int)round(v4725));
      uint v4732 = ((v4711 * ((v4728 & 0x7fffffu) | 0x800000u)) << 1u);
      uint v4740 = (((ubfe(8u, 23u, asuint(v4527)) - 1u) <= 250u) ? ((v4728 - (((int)v4732 > (int)v4711) ? 1u : 0u)) + (((int)v4732 < (int)(0u - v4711)) ? 1u : 0u)) : v4709);
      float v4757 = asfloat((1u + (((0xfff00u & (v4628 << 8u)) | (v4627 << 20u)) | (255u & v4626))));
      H_RW(min((v460.x & 0x7ffffffu), 0x9423eu))[uint2((uint)mul_test(i.pos.x, asfloat(v4740)), (uint)mul_test(i.pos.y, asfloat(v4703)))] = v4757;
    }
  }
  float v4767 = saturate(mad((-5.0), ((-0.8) + v496), 1.0));
  float4 v4782 = picture(p211).Sample(H_Smp(67u), float2(((asfloat(v309.x) == 1.0) ? v345 : v327), ((asfloat(v309.x) == 1.0) ? v324 : v330)));
  float4 v4790 = picture(p217).Sample(H_Smp(67u), float2(((asfloat(v309.y) == 1.0) ? v345 : v327), ((asfloat(v309.y) == 1.0) ? v324 : v330)));
  float4 v4798 = picture(p213).Sample(H_Smp(67u), float2(((asfloat(v309.z) == 1.0) ? v345 : v327), ((asfloat(v309.z) == 1.0) ? v324 : v330)));
  float4 v4807 = picture(p206).Sample(H_Smp(67u), float2(((asfloat(v309.w) == 1.0) ? v345 : v327), ((asfloat(v309.w) == 1.0) ? v324 : v330)));
  bool v4862 = ((int)Uload1(t252, (v34 + 8u)).x < (int)0u);
  uint v4864 = (Uload1(t252, (v34 + 8u)).x << 4u);
  uint v4872 = (v4862 ? v4864 : Uload1(t253, (min(Uload1(t252, (v34 + 8u)).x, 0x1fffffu) << 2u)).x);
  float4 v4873 = Fload1(H_Raw(min((v4862 ? 0x9423fu : Uload1(t252, (v34 + 8u)).x), 0xf423fu)), v4872);
  float v4881 = (1.0 - v4873.x);
  float4 v4820 = 0.0;
  if (v4881 != 0.0)
  {
    p209 = g154.w;
    v4820 = picture(p209).SampleLevel(H_Smp(64u), float2(v362, v363), 0.0);
  }
  float v4822 = inv_len(mad(i.t7.z, i.t7.z, mad(i.t7.x, i.t7.x, (i.t7.y * i.t7.y))));
  uint4 v4824 = MATERIAL(16u);
  uint4 v4830 = MATERIAL(17u);
  uint4 v4836 = MATERIAL(12u);
  uint4 v4842 = MATERIAL(13u);
  uint4 v4848 = MATERIAL(14u);
  uint4 v4854 = MATERIAL(15u);
  float v4875 = inv_len(mad(i.t6.z, i.t6.z, mad(i.t6.x, i.t6.x, (i.t6.y * i.t6.y))));
  float v4880 = (v4875 * i.t6.y);
  float v4883 = (v4782.z - asfloat(v4824.x));
  float v4885 = (v4790.z - asfloat(v4824.y));
  float v4887 = (v4798.z - asfloat(v4824.z));
  float v4911 = (v4807.z - asfloat(v4824.w));
  float v4912 = max(0.01, (asfloat(v4854.x) * v4883));
  float v4913 = max(0.01, (asfloat(v4854.y) * v4885));
  float v4914 = max(0.01, (asfloat(v4854.z) * v4887));
  float v4926 = (v4912 * v503);
  float v4931 = (v4913 * v502);
  float v4936 = (v4914 * v507);
  float v4941 = (p4479 * v496);
  float v4942 = max(0.01, (asfloat(v4854.w) * v4911));
  float v4948 = saturate((v4926 * v4767));
  float v4953 = saturate((v4931 * v4767));
  float v4958 = saturate((v4936 * v4767));
  float v4960 = ((-0.2) + asfloat(v4830.z));
  float v4965 = (v4942 * v515);
  float v4967 = ((-0.2) + asfloat(v4830.w));
  float v4969 = ((-0.2) + asfloat(v4830.x));
  float v4973 = ((-0.2) + asfloat(v4830.y));
  float v4978 = saturate((v4965 * v4767));
  float v4997 = mad((-19.0), saturate((1.754386 * v4967)), 20.0);
  float v4998 = mad((-19.0), saturate((1.754386 * v4969)), 20.0);
  float v4999 = mad((-19.0), saturate((1.754386 * v4960)), 20.0);
  float v5000 = mad((-19.0), saturate((1.754386 * v4973)), 20.0);
  float v5001 = (1.0 / max(1e-30, max(max(max(max(v4948, v4953), v4958), v4978), v4941)));
  float v5003 = (0.02 * asfloat(v4848.w));
  float v5027 = log2((v4953 * v5001));
  float v5028 = log2((v4958 * v5001));
  float v5029 = log2((v4978 * v5001));
  float v5036 = log2((v4948 * v5001));
  float v5048 = log2((v4941 * v5001));
  float v5065 = ((-0.001) + exp2((v4999 * v5028)));
  float v5068 = ((-0.001) + exp2((v4998 * v5036)));
  float v5070 = ((-0.001) + exp2((v5000 * v5027)));
  float v5071 = ((-0.001) + exp2((v4997 * v5029)));
  float v5073 = inv_len(mad(i.t2.z, i.t2.z, mad(i.t2.x, i.t2.x, (i.t2.y * i.t2.y))));
  float v5075 = ((-0.001) + exp2((10.0 * v5048)));
  float v5078 = inv_len(mad(i.t4.z, i.t4.z, mad(i.t4.x, i.t4.x, (i.t4.y * i.t4.y))));
  float v5084 = (0.02 * asfloat(v4848.x));
  float v5090 = (v5073 * i.t2.z);
  float v5095 = (v5073 * i.t2.y);
  float v5096 = (1.0 / (v5075 + ((v5068 + v5070) + (v5065 + v5071))));
  float v5098 = (0.02 * asfloat(v4848.y));
  float v5104 = (v5073 * i.t2.x);
  float v5105 = inv_len(mad(i.t5.z, i.t5.z, mad(i.t5.x, i.t5.x, (i.t5.y * i.t5.y))));
  float v5111 = saturate((v5070 * v5096));
  float v5116 = saturate((v5068 * v5096));
  float v5121 = saturate((v5071 * v5096));
  float v5126 = saturate((v5065 * v5096));
  float v5127 = inv_len(mad(i.t8.z, i.t8.z, mad(i.t8.x, i.t8.x, (i.t8.y * i.t8.y))));
  float v5142 = inv_len(mad(i.t8.z, i.t8.z, mad(i.t10.x, i.t10.x, (i.t10.y * i.t10.y))));
  float v5148 = mad((asfloat(v4848.x) * (0.02 * v5116)), (asfloat(v4842.x) + ((-1.0) + v4782.z)), ((asfloat(v4848.y) * (0.02 * v5111)) * (asfloat(v4842.y) + ((-1.0) + v4790.z))));
  float v5149 = (0.02 * asfloat(v4848.z));
  float v5156 = (v5105 * i.t5.y);
  float v5162 = (v5105 * i.t5.z);
  float v5163 = (mad((-v4881), v4820.x, 1.0) * i.t15);
  float v5169 = mad((asfloat(v4848.z) * (0.02 * v5126)), (asfloat(v4842.z) + ((-1.0) + v4798.z)), mad((asfloat(v4848.w) * (0.02 * v5121)), (asfloat(v4842.w) + ((-1.0) + v4807.z)), v5148));
  float v5170 = (1.0 - i.c2.x);
  float v5174 = (v5105 * i.t5.x);
  float v5179 = (v5078 * i.t4.z);
  float v5183 = (v5078 * i.t4.y);
  float v5187 = (v5078 * i.t4.x);
  float v5191 = (v5127 * i.t8.y);
  float v5195 = (v5127 * i.t8.x);
  float v5200 = (v5142 * i.t10.y);
  float v5205 = (v4822 * i.t7.y);
  float v5209 = (v4875 * i.t6.x);
  float v5210 = min((-1.0), (v5127 * i.t8.z));
  float v5211 = (mad(v5126, v5149, mad(v5121, v5003, mad(v5116, v5084, (v5111 * v5098)))) * v5163);
  float v5215 = (v5142 * i.t10.x);
  float v5219 = (v4822 * i.t7.z);
  float v5223 = (v4822 * i.t7.x);
  float v5227 = (v4875 * i.t6.z);
  float v5232 = (v4881 * v4820.x);
  float v5237 = saturate((v5075 * v5096));
  float v5238 = (v5169 * v5170);
  if ((0.0 < v5211))
  {
    float v5249 = (1.0 / v5210);
    float v5250 = mad(v5121, (asfloat(v4842.w) * v5003), mad(v5116, (asfloat(v4842.x) * v5084), (v5111 * (asfloat(v4842.y) * v5098))));
    float v5256 = (v5195 * v5249);
    float v5260 = (v5215 * v5249);
    float v5264 = (v5191 * v5249);
    float v5268 = (v5200 * v5249);
    float v5269 = (mad(v5126, (asfloat(v4842.z) * v5149), v5250) * v5163);
    float v5270 = mad(v5268, v5269, v330);
    float v5271 = mad(v5264, v5269, v324);
    float v5272 = mad(v5260, v5269, v327);
    float v5273 = mad(v5256, v5269, v345);
    float4 v5276 = picture(p211).Sample(H_Smp(67u), float2(((asfloat(v309.x) == 1.0) ? v5273 : v5272), ((asfloat(v309.x) == 1.0) ? v5271 : v5270)));
    float4 v5280 = picture(p217).Sample(H_Smp(67u), float2(((asfloat(v309.y) == 1.0) ? v5273 : v5272), ((asfloat(v309.y) == 1.0) ? v5271 : v5270)));
    float4 v5284 = picture(p213).Sample(H_Smp(67u), float2(((asfloat(v309.z) == 1.0) ? v5273 : v5272), ((asfloat(v309.z) == 1.0) ? v5271 : v5270)));
    float4 v5288 = picture(p206).Sample(H_Smp(67u), float2(((asfloat(v309.w) == 1.0) ? v5273 : v5272), ((asfloat(v309.w) == 1.0) ? v5271 : v5270)));
    float v5292 = (0.7 * v5211);
    float v5312 = (1.0 - mad(v5288.z, v5121, mad(v5284.z, v5126, mad(v5280.z, v5111, (v5276.z * v5116)))));
    p5322 = mad((-(v5292 * v5256)), v5312, v5273);
    p5323 = mad((-(v5292 * v5264)), v5312, v5271);
    p5324 = mad((-(v5292 * v5260)), v5312, v5272);
    p5325 = mad((-(v5292 * v5268)), v5312, v5270);
  }
  else
  {
    p5322 = v345;
    p5323 = v324;
    p5324 = v327;
    p5325 = v330;
  }
  if ((asfloat(v347.w) <= 0.0))
  {
    p5343 = min((asuint(p219) & 0x7ffffffu), 0x9423eu);
    p5344 = 67u;
  }
  else
  {
    p5343 = min((asuint(p219) & 0x7ffffffu), 0x9423eu);
    p5344 = 64u;
  }
  uint4 kT20 = MATERIAL(20u); 
  uint4 kT24 = MATERIAL(24u);
  float4 v5349 = 0.0;
  if (any((kT20 & 0x7fffffffu) != 0u) || (kT24.z & 0x7fffffffu) != 0u)
  {
    float v379 = ((asfloat(v347.z) == 1.0) ? i.t0.x : ((asfloat(v347.z) == 2.0) ? i.t0.z : i.t1.x));
    float v380 = ((asfloat(v347.z) == 1.0) ? i.t0.y : ((asfloat(v347.z) == 2.0) ? i.t0.w : i.t1.y));
    if ((asfloat(v347.w) <= 1.0))
    {
      p5333 = v380;
      p5334 = v379;
    }
    else
    {
      p5333 = mad(0.9921875, v380, 0.00390625);
      p5334 = mad(0.9921875, v379, 0.00390625);
    }
    v5349 = H_2D(p5343).Sample(H_Smp(p5344), float2(p5334, p5333));
  }
  float v5357 = log2(((0.04045 < i.c0.x) ? (0.94786733 * (0.055 + i.c0.x)) : i.c0.x));
  float v5365 = ((0.04045 < i.c0.x) ? exp2((2.4 * v5357)) : (0.07739938 * i.c0.x));
  float v5370 = log2(((0.04045 < i.c0.y) ? (0.94786733 * (0.055 + i.c0.y)) : i.c0.y));
  float v5378 = ((0.04045 < i.c0.y) ? exp2((2.4 * v5370)) : (0.07739938 * i.c0.y));
  float v5383 = log2(((0.04045 < i.c0.z) ? (0.94786733 * (0.055 + i.c0.z)) : i.c0.z));
  float v5391 = ((0.04045 < i.c0.z) ? exp2((2.4 * v5383)) : (0.07739938 * i.c0.z));
  float v5392 = (1.0 - v479);
  float v5394 = (1.0 - v489);
  float w5399 = (v5116 * v5392);
  float w5406 = (v5126 * v5394);
  float v5409 = mad(i.t3.z, i.t3.z, mad(i.t3.x, i.t3.x, (i.t3.y * i.t3.y)));
  float v5410 = (1.0 - v474);
  float v5411 = (1.0 - v484);
  float v5413 = inv_len(v5409);
  float v5416 = saturate((((-0.2) * ((-10.0) + i.pos.w)) + 1.0));
  uint4 v5418 = MATERIAL(32u);
  uint4 v5424 = MATERIAL(33u);
  uint4 v5430 = MATERIAL(34u);
  uint4 v5436 = MATERIAL(35u);
  uint4 v5442 = MATERIAL(36u);
  float w5452 = (v5111 * v5410);
  float w5457 = (v5121 * v5411);
  float wAll = (w5399 + w5406) + (w5452 + w5457), wOff = LAYER_LEAST * wAll;
  float4 wM = float4(w5399, w5406, w5452, w5457); uint4 wU = uint4(wM >= wOff);
  float4 wN = select((wU | QuadReadAcrossX(wU) | QuadReadAcrossY(wU) | QuadReadAcrossDiagonal(wU)) != 0u, wM, 0.0);
  float v5399 = wN.x, v5406 = wN.y, v5452 = wN.z, v5457 = wN.w;
  float wK = wAll / max(1e-30, (v5399 + v5406) + (v5452 + v5457)); v5399 *= wK; v5406 *= wK; v5452 *= wK; v5457 *= wK;
  float v5460 = saturate((mad(v5126, v489, mad(v5121, v484, mad(v5116, v479, (v5111 * v474)))) + v5237));
  float v5465 = (i.t3.x * v5413);
  float v5469 = (i.t3.y * v5413);
  float v5473 = (i.t3.z * v5413);
  float v5476 = round(asfloat(v5418.x));
  float v5479 = saturate((asfloat(v5424.x) * v5416));
  float v5482 = saturate((asfloat(v5430.x) * v5416));
  float v5485 = saturate((asfloat(v5436.x) * v5416));
  float v5488 = saturate((asfloat(v5442.x) * v5416));
  float v5491 = saturate((asfloat(v5424.y) * v5416));
  float v5494 = saturate((asfloat(v5430.y) * v5416));
  float v5497 = saturate((asfloat(v5436.y) * v5416));
  float v5500 = saturate((asfloat(v5442.y) * v5416));
  if (((1.0 > v5460) ? !(0.0 < v5399) : true))
  {
    p6071 = 0.0;
    p6072 = 0.0;
    p6073 = 0.0;
    p6074 = 0.0;
    p6075 = 0.0;
    p6076 = 0.0;
    p6077 = 0.0;
    p6078 = 0.0;
    p6079 = 0.0;
    p6080 = 0.0;
    p6081 = 0.0;
  }
  else
  {
    float v5508 = ((asfloat(v309.x) == 1.0) ? p5323 : p5325);
    float v5509 = ((asfloat(v309.x) == 1.0) ? p5322 : p5324);
    uint4 v5511 = MATERIAL(22u);
    float4 v5513 = picture(p211).Sample(H_Smp(67u), float2(v5509, v5508));
    uint4 v5518 = MATERIAL(20u);
    uint4 v5521 = MATERIAL(23u);
    uint4 v5524 = MATERIAL(25u);
    uint4 v5528 = MATERIAL(31u);
    uint4 v5531 = MATERIAL(30u);
    uint4 v5534 = MATERIAL(18u);
    uint4 v5537 = MATERIAL(19u);
    uint4 v5540 = MATERIAL(11u);
    uint4 v5543 = MATERIAL(10u);
    uint4 v5546 = MATERIAL(6u);
    uint4 v5549 = MATERIAL(26u);
    if ((asfloat(v5524.z) == 0.0))
    {
      p5567 = v5521.x;
    }
    else
    {
      float v5563 = saturate(((((asfloat(v5518.x) > 0.0) && (asfloat(v5534.x) == 0.0)) ? (1.0 - v5513.w) : v5513.w) * asfloat(v5521.x)));
      p5567 = asuint(v5563);
    }
    float v5581 = (asfloat(v5511.x) * v5365);
    float v5585 = (asfloat(v5511.x) * v5378);
    uint v5586 = (((asfloat(v5524.y) < 0.0) || (asfloat(v5524.y) > 0.0)) ? asuint(saturate((v5513.w * asfloat(v5518.x)))) : v5518.x);
    float v5590 = (asfloat(v5511.x) * v5391);
    uint4 v5592 = MATERIAL(24u);
    float4 v5599 = layer_read(picture(p218), float2(v5509, v5508));
    bool v5610 = ((asfloat(v5592.x) < 0.0) || (asfloat(v5592.x) > 0.0));
    if (((asfloat(v5592.y) < 0.0) || (asfloat(v5592.y) > 0.0)))
    {
      float v5678 = mad(0.0721, v5599.z, mad(0.2125, v5599.x, (0.7154 * v5599.y)));
      float v5691 = mad(mad((-v5581), v5678, saturate((v5599.x * v5365))), i.c2.z, mad(v5581, v5678, (-v5599.x)));
      float v5692 = mad(mad((-v5585), v5678, saturate((v5599.y * v5378))), i.c2.z, mad(v5585, v5678, (-v5599.y)));
      float v5693 = mad(mad((-v5590), v5678, saturate((v5599.z * v5391))), i.c2.z, mad(v5590, v5678, (-v5599.z)));
      p5695 = v5691;
      p5696 = v5692;
      p5697 = v5693;
    }
    else
    {
      uint4 v5613 = MATERIAL(21u);
      if ((asfloat(v5613.x) == 1.0))
      {
        p5654 = saturate((v5581 * v5599.x));
        p5655 = saturate((v5590 * v5599.z));
        p5656 = saturate((v5585 * v5599.y));
      }
      else
      {
        float v5620 = mad(0.0721, v5599.z, mad(0.2125, v5599.x, (0.7154 * v5599.y)));
        p5654 = (v5581 * v5620);
        p5655 = (v5590 * v5620);
        p5656 = (v5585 * v5620);
      }
      p5695 = (p5654 - v5599.x);
      p5696 = (p5656 - v5599.y);
      p5697 = (p5655 - v5599.z);
    }
    float v5699 = mad(p5695, asfloat(p5567), v5599.x);
    float v5700 = mad(p5696, asfloat(p5567), v5599.y);
    float v5701 = mad(p5697, asfloat(p5567), v5599.z);
    float v5705 = (asfloat(v5537.x) * v5349.x);
    float v5706 = (asfloat(v5537.x) * v5349.y);
    float v5707 = (asfloat(v5537.x) * v5349.z);
    if ((asfloat(v5534.x) == 1.0))
    {
      float v5731 = (v5610 ? v5699 : v5599.x);
      float v5738 = (v5610 ? v5700 : v5599.y);
      float v5745 = (v5610 ? v5701 : v5599.z);
      p5753 = saturate((v5707 * v5745));
      p5754 = saturate((v5706 * v5738));
      p5755 = saturate((v5705 * v5731));
    }
    else
    {
      float v5709 = (v5610 ? v5700 : v5599.y);
      float v5716 = mad(0.0721, (v5610 ? v5701 : v5599.z), mad(0.2125, (v5610 ? v5699 : v5599.x), (0.7154 * v5709)));
      p5753 = (v5707 * v5716);
      p5754 = (v5706 * v5716);
      p5755 = (v5705 * v5716);
    }
    float v5756 = (v5610 ? v5699 : v5599.x);
    float v5758 = (v5610 ? v5700 : v5599.y);
    float v5760 = (v5610 ? v5701 : v5599.z);
    float v5764 = mad((p5755 - v5756), asfloat(v5586), v5756);
    float v5765 = mad((p5754 - v5758), asfloat(v5586), v5758);
    float v5766 = mad((p5753 - v5760), asfloat(v5586), v5760);
    float v5771 = mad((v5699 - v5764), i.c0.w, v5764);
    float v5772 = mad((v5700 - v5765), i.c0.w, v5765);
    float v5773 = mad((v5701 - v5766), i.c0.w, v5766);
    if ((0.0 < (v5491 + v5479)))
    {
      bool v5779 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
      uint v5789 = (v5779 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
      float4 v5790 = Fload3(H_Raw(min((v5779 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v5789);
      float v5800 = (asfloat(v5424.w) * v5508);
      float v5806 = (asfloat(v5424.z) * v5509);
      float v5809 = sqrt(mad(v5790.z, v5790.z, mad(v5790.y, v5790.y, (v5790.x * v5790.x))));
      float4 v5819 = H_2DA(min((asuint(p215) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v5806 * v5809), (v5800 * v5809), v5476));
      bool v5825 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v5830 = (Uload1(t252, v276).x + 1u);
      uint v5837 = (v5825 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v5830, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v5830 : 0xf423eu));
      uint v5838 = (v5825 ? (Uload1(t252, v276).x & 2047u) : 0u);
      uint4 v5842 = H_CB(min(v5837, 0xf423fu))[v5838];
      uint4 v5847 = H_CB(min(v5837, 0xf423fu))[(v5838 + 1u)];
      float v5850 = (max(1.0, v5491) * v5399);
      float v5854 = mad(((-0.5) + v5819.z), v5399, 0.5);
      float v5856 = saturate(v5854);
      float v5868 = mad(mad(v5856, 2.0, (-1.0)), asfloat(v5842.x), 1.0);
      float v5870 = mad((0.5 * saturate(mad(v5854, 2.0, (-1.0)))), asfloat(v5842.z), mad(asfloat(v5842.y), saturate(mad(v5854, (-2.0), 1.0)), v5513.y));
      p5890 = saturate(v5870);
      p5891 = (v5868 * v5773);
      p5892 = (v5868 * v5772);
      p5893 = (v5868 * v5771);
      p5894 = v5854;
      p5895 = asuint(mad(mad(v5856, (-2.0), 1.0), asfloat(v5847.y), asfloat(v5531.x)));
      p5896 = (v5850 * mad(v5819.y, 2.0, (-1.0)));
      p5897 = (v5850 * mad(v5819.x, 2.0, (-1.0)));
    }
    else
    {
      p5890 = v5513.y;
      p5891 = v5773;
      p5892 = v5772;
      p5893 = v5771;
      p5894 = 0.0;
      p5895 = v5531.x;
      p5896 = 0.0;
      p5897 = 0.0;
    }
    float4 v5908 = layer_read(picture(p222), float2(v5509, v5508));
    float v5916 = (asfloat(v5546.x) * mad(v5908.y, 2.0, (-1.0)));
    float v5917 = (asfloat(v5546.x) * mad(v5908.x, 2.0, (-1.0)));
    float v5920 = mad(p5896, v5491, v5916);
    float v5923 = mad(p5897, v5491, v5917);
    float v5928 = (mad(((-1.0) + sqrt(max(0.0001, mad((-p5897), p5897, mad((-p5896), p5896, 1.0))))), v5491, 1.0) * sqrt(max(0.0001, mad((-v5917), v5917, mad((-v5916), v5916, 1.0)))));
    float v5930 = inv_len(mad(v5928, v5928, mad(v5923, v5923, (v5920 * v5920))));
    float v5935 = (v5930 * v5920);
    float v5939 = (v5930 * v5923);
    float v5940 = ((asfloat(v309.x) == 1.0) ? v5156 : v5205);
    float v5946 = ((asfloat(v309.x) == 1.0) ? v5174 : v5223);
    float v5954 = (v5928 * v5930);
    float v5956 = mad(v5939, ((asfloat(v309.x) == 1.0) ? v5183 : v4880), (v5935 * v5940));
    float v5957 = ((asfloat(v309.x) == 1.0) ? v5162 : v5219);
    float v5963 = mad(v5939, ((asfloat(v309.x) == 1.0) ? v5187 : v5209), (v5935 * v5946));
    float v5966 = mad(v5954, v5095, v5956);
    float v5968 = mad(v5939, ((asfloat(v309.x) == 1.0) ? v5179 : v5227), (v5935 * v5957));
    float v5969 = mad(v5954, v5104, v5963);
    float v5978 = mad(v5954, v5090, v5968);
    float v5982 = mad((-v5473), v5978, mad((-v5465), v5969, ((-v5469) * v5966)));
    float v5984 = saturate((1.0 - v5982));
    float v5985 = (v5984 * v5984);
    float v5986 = (v5985 * v5985);
    float v5989 = mad((v5986 * v5986), (v5985 * mad(p5890, (asfloat(v5549.x) + 1.0), (-p5890))), p5890);
    if ((0.0 < (v5491 + v5479)))
    {
      float v5992 = (v5513.z + v5513.z);
      float v6003 = mad(mad(mad((1.0 - v5513.z), (-2.0), 0.0), (1.0 - p5894), mad((-v5992), p5894, 1.0)), ((0.5 > v5513.z) ? 0.0 : 1.0), mad(v5992, p5894, (-v5513.z)));
      bool v6006 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v6011 = (Uload1(t252, v276).x + 1u);
      uint v6018 = (v6006 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v6011, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v6011 : 0xf423eu));
      uint4 v6024 = H_CB(min(v6018, 0xf423fu))[((v6006 ? (Uload1(t252, v276).x & 2047u) : 0u) + 1u)];
      p6029 = mad(asfloat(v6024.z), v6003, v5513.z);
    }
    else
    {
      p6029 = v5513.z;
    }
    p6071 = (p5893 * v5399);
    p6072 = (p5891 * v5399);
    p6073 = (p5892 * v5399);
    p6074 = (v5989 * v5399);
    p6075 = (asfloat(v5528.x) * v5399);
    p6076 = (v5513.w * v5399);
    p6077 = (asfloat(p5895) * v5399);
    p6078 = (mad(asfloat(v5543.x), ((-0.49411765) + p6029), (0.49411765 + asfloat(v5540.x))) * v5399);
    p6079 = (v5978 * v5399);
    p6080 = (v5969 * v5399);
    p6081 = (v5966 * v5399);
  }
  float v6084 = round(asfloat(v5418.y));
  if (((0.0 < v5452) ? !(1.0 > v5460) : true))
  {
    p6633 = p6071;
    p6634 = p6072;
    p6635 = p6073;
    p6636 = p6074;
    p6637 = p6075;
    p6638 = p6076;
    p6639 = p6077;
    p6640 = p6078;
    p6641 = p6079;
    p6642 = p6080;
    p6643 = p6081;
  }
  else
  {
    float v6088 = ((asfloat(v309.y) == 1.0) ? p5323 : p5325);
    float v6089 = ((asfloat(v309.y) == 1.0) ? p5322 : p5324);
    uint4 v6091 = MATERIAL(22u);
    float4 v6093 = picture(p217).Sample(H_Smp(67u), float2(v6089, v6088));
    uint4 v6098 = MATERIAL(20u);
    uint4 v6101 = MATERIAL(23u);
    uint4 v6104 = MATERIAL(25u);
    uint4 v6108 = MATERIAL(31u);
    uint4 v6111 = MATERIAL(30u);
    uint4 v6114 = MATERIAL(18u);
    uint4 v6117 = MATERIAL(19u);
    uint4 v6120 = MATERIAL(11u);
    uint4 v6123 = MATERIAL(10u);
    uint4 v6126 = MATERIAL(6u);
    uint4 v6129 = MATERIAL(26u);
    if ((asfloat(v6104.z) == 0.0))
    {
      p6147 = v6101.y;
    }
    else
    {
      float v6143 = saturate(((((asfloat(v6098.y) > 0.0) && (asfloat(v6114.y) == 0.0)) ? (1.0 - v6093.w) : v6093.w) * asfloat(v6101.y)));
      p6147 = asuint(v6143);
    }
    float v6161 = (asfloat(v6091.y) * v5365);
    float v6165 = (asfloat(v6091.y) * v5378);
    uint v6166 = (((asfloat(v6104.y) < 0.0) || (asfloat(v6104.y) > 0.0)) ? asuint(saturate((v6093.w * asfloat(v6098.y)))) : v6098.y);
    float v6170 = (asfloat(v6091.y) * v5391);
    uint4 v6172 = MATERIAL(24u);
    float4 v6179 = layer_read(picture(p212), float2(v6089, v6088));
    bool v6190 = ((asfloat(v6172.x) < 0.0) || (asfloat(v6172.x) > 0.0));
    if (((asfloat(v6172.y) < 0.0) || (asfloat(v6172.y) > 0.0)))
    {
      float v6258 = mad(0.0721, v6179.z, mad(0.2125, v6179.x, (0.7154 * v6179.y)));
      float v6271 = mad(mad((-v6161), v6258, saturate((v6179.x * v5365))), i.c2.z, mad(v6161, v6258, (-v6179.x)));
      float v6272 = mad(mad((-v6165), v6258, saturate((v6179.y * v5378))), i.c2.z, mad(v6165, v6258, (-v6179.y)));
      float v6273 = mad(mad((-v6170), v6258, saturate((v6179.z * v5391))), i.c2.z, mad(v6170, v6258, (-v6179.z)));
      p6275 = v6271;
      p6276 = v6272;
      p6277 = v6273;
    }
    else
    {
      uint4 v6193 = MATERIAL(21u);
      if ((asfloat(v6193.y) == 1.0))
      {
        p6234 = saturate((v6161 * v6179.x));
        p6235 = saturate((v6170 * v6179.z));
        p6236 = saturate((v6165 * v6179.y));
      }
      else
      {
        float v6200 = mad(0.0721, v6179.z, mad(0.2125, v6179.x, (0.7154 * v6179.y)));
        p6234 = (v6161 * v6200);
        p6235 = (v6170 * v6200);
        p6236 = (v6165 * v6200);
      }
      p6275 = (p6234 - v6179.x);
      p6276 = (p6236 - v6179.y);
      p6277 = (p6235 - v6179.z);
    }
    float v6279 = mad(p6275, asfloat(p6147), v6179.x);
    float v6280 = mad(p6276, asfloat(p6147), v6179.y);
    float v6281 = mad(p6277, asfloat(p6147), v6179.z);
    float v6285 = (asfloat(v6117.y) * v5349.x);
    float v6286 = (asfloat(v6117.y) * v5349.y);
    float v6287 = (asfloat(v6117.y) * v5349.z);
    if ((asfloat(v6114.y) == 1.0))
    {
      float v6311 = (v6190 ? v6279 : v6179.x);
      float v6318 = (v6190 ? v6280 : v6179.y);
      float v6325 = (v6190 ? v6281 : v6179.z);
      p6333 = saturate((v6287 * v6325));
      p6334 = saturate((v6286 * v6318));
      p6335 = saturate((v6285 * v6311));
    }
    else
    {
      float v6289 = (v6190 ? v6280 : v6179.y);
      float v6296 = mad(0.0721, (v6190 ? v6281 : v6179.z), mad(0.2125, (v6190 ? v6279 : v6179.x), (0.7154 * v6289)));
      p6333 = (v6287 * v6296);
      p6334 = (v6286 * v6296);
      p6335 = (v6285 * v6296);
    }
    float v6336 = (v6190 ? v6279 : v6179.x);
    float v6338 = (v6190 ? v6280 : v6179.y);
    float v6340 = (v6190 ? v6281 : v6179.z);
    float v6344 = mad((p6335 - v6336), asfloat(v6166), v6336);
    float v6345 = mad((p6334 - v6338), asfloat(v6166), v6338);
    float v6346 = mad((p6333 - v6340), asfloat(v6166), v6340);
    float v6351 = mad((v6279 - v6344), i.c0.w, v6344);
    float v6352 = mad((v6280 - v6345), i.c0.w, v6345);
    float v6353 = mad((v6281 - v6346), i.c0.w, v6346);
    if ((0.0 < (v5494 + v5482)))
    {
      bool v6359 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
      uint v6369 = (v6359 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
      float4 v6370 = Fload3(H_Raw(min((v6359 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v6369);
      bool v6376 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v6381 = (Uload1(t252, v276).x + 1u);
      uint v6388 = (v6376 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v6381, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v6381 : 0xf423eu));
      uint v6389 = (v6376 ? (Uload1(t252, v276).x & 2047u) : 0u);
      uint4 v6394 = H_CB(min(v6388, 0xf423fu))[(v6389 + 3u)];
      float v6402 = (asfloat(v5430.w) * v6088);
      float v6408 = (asfloat(v5430.z) * v6089);
      float v6411 = sqrt(mad(v6370.z, v6370.z, mad(v6370.y, v6370.y, (v6370.x * v6370.x))));
      float4 v6421 = H_2DA(min((asuint(p215) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v6408 * v6411), (v6402 * v6411), v6084));
      uint4 v6426 = H_CB(min(v6388, 0xf423fu))[(v6389 + 1u)];
      uint4 v6429 = H_CB(min(v6388, 0xf423fu))[(v6389 + 2u)];
      float v6435 = mad(((-0.5) + v6421.z), v5452, 0.5);
      float v6437 = saturate(v6435);
      float v6442 = (max(1.0, v5494) * v5452);
      float v6450 = mad(mad(v6437, 2.0, (-1.0)), asfloat(v6426.w), 1.0);
      float v6457 = mad((0.5 * saturate(mad(v6435, 2.0, (-1.0)))), asfloat(v6429.y), mad(asfloat(v6429.x), saturate(mad(v6435, (-2.0), 1.0)), v6093.y));
      p6473 = saturate(v6457);
      p6474 = (v6450 * v6353);
      p6475 = (v6450 * v6352);
      p6476 = (v6450 * v6351);
      p6477 = v6435;
      p6478 = asuint(mad(mad(v6437, (-2.0), 1.0), asfloat(v6394.x), asfloat(v6111.y)));
      p6479 = (v6442 * mad(v6421.y, 2.0, (-1.0)));
      p6480 = (v6442 * mad(v6421.x, 2.0, (-1.0)));
    }
    else
    {
      p6473 = v6093.y;
      p6474 = v6353;
      p6475 = v6352;
      p6476 = v6351;
      p6477 = 0.0;
      p6478 = v6111.y;
      p6479 = 0.0;
      p6480 = 0.0;
    }
    float4 v6491 = layer_read(picture(p207), float2(v6089, v6088));
    float v6498 = (asfloat(v6126.y) * mad(v6491.y, 2.0, (-1.0)));
    float v6499 = (asfloat(v6126.y) * mad(v6491.x, 2.0, (-1.0)));
    float v6502 = mad(p6479, v5494, v6498);
    float v6505 = mad(p6480, v5494, v6499);
    float v6511 = (mad(((-1.0) + sqrt(max(0.0001, mad((-p6480), p6480, mad((-p6479), p6479, 1.0))))), v5494, 1.0) * sqrt(max(0.0001, mad((-v6499), v6499, mad((-v6498), v6498, 1.0)))));
    float v6513 = inv_len(mad(v6511, v6511, mad(v6505, v6505, (v6502 * v6502))));
    float v6518 = (v6513 * v6502);
    float v6522 = (v6513 * v6505);
    float v6523 = ((asfloat(v309.y) == 1.0) ? v5156 : v5205);
    float v6532 = (v6511 * v6513);
    float v6533 = ((asfloat(v309.y) == 1.0) ? v5174 : v5223);
    float v6538 = ((asfloat(v309.y) == 1.0) ? v5162 : v5219);
    float v6544 = mad(v6522, ((asfloat(v309.y) == 1.0) ? v5183 : v4880), (v6518 * v6523));
    float v6546 = mad(v6522, ((asfloat(v309.y) == 1.0) ? v5187 : v5209), (v6518 * v6533));
    float v6548 = mad(v6522, ((asfloat(v309.y) == 1.0) ? v5179 : v5227), (v6518 * v6538));
    float v6551 = mad(v6532, v5095, v6544);
    float v6552 = mad(v6532, v5104, v6546);
    float v6553 = mad(v6532, v5090, v6548);
    float v6565 = mad((-v5473), v6553, mad((-v5465), v6552, ((-v5469) * v6551)));
    float v6567 = saturate((1.0 - v6565));
    float v6568 = (v6567 * v6567);
    float v6569 = (v6568 * v6568);
    float v6572 = mad((v6569 * v6569), (v6568 * mad(p6473, (asfloat(v6129.y) + 1.0), (-p6473))), p6473);
    if ((0.0 < (v5494 + v5482)))
    {
      float v6575 = (v6093.z + v6093.z);
      float v6586 = mad(mad(mad((1.0 - v6093.z), (-2.0), 0.0), (1.0 - p6477), mad((-v6575), p6477, 1.0)), ((0.5 > v6093.z) ? 0.0 : 1.0), mad(v6575, p6477, (-v6093.z)));
      bool v6589 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v6594 = (Uload1(t252, v276).x + 1u);
      uint v6601 = (v6589 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v6594, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v6594 : 0xf423eu));
      uint4 v6607 = H_CB(min(v6601, 0xf423fu))[((v6589 ? (Uload1(t252, v276).x & 2047u) : 0u) + 3u)];
      p6612 = mad(asfloat(v6607.y), v6586, v6093.z);
    }
    else
    {
      p6612 = v6093.z;
    }
    p6633 = mad(p6476, v5452, p6071);
    p6634 = mad(p6474, v5452, p6072);
    p6635 = mad(p6475, v5452, p6073);
    p6636 = mad(v6572, v5452, p6074);
    p6637 = mad(asfloat(v6108.y), v5452, p6075);
    p6638 = mad(v6093.w, v5452, p6076);
    p6639 = mad(asfloat(p6478), v5452, p6077);
    p6640 = mad(mad(asfloat(v6123.y), ((-0.49411765) + p6612), (0.49411765 + asfloat(v6120.y))), v5452, p6078);
    p6641 = mad(v6553, v5452, p6079);
    p6642 = mad(v6552, v5452, p6080);
    p6643 = mad(v6551, v5452, p6081);
  }
  float v6646 = round(asfloat(v5418.z));
  if (((0.0 < v5406) ? !(1.0 > v5460) : true))
  {
    p7192 = p6633;
    p7193 = p6634;
    p7194 = p6635;
    p7195 = p6636;
    p7196 = p6637;
    p7197 = p6638;
    p7198 = p6639;
    p7199 = p6640;
    p7200 = p6641;
    p7201 = p6642;
    p7202 = p6643;
  }
  else
  {
    float v6649 = ((asfloat(v309.z) == 1.0) ? p5323 : p5325);
    float v6650 = ((asfloat(v309.z) == 1.0) ? p5322 : p5324);
    uint4 v6652 = MATERIAL(22u);
    float4 v6654 = picture(p213).Sample(H_Smp(67u), float2(v6650, v6649));
    uint4 v6659 = MATERIAL(20u);
    uint4 v6662 = MATERIAL(23u);
    uint4 v6665 = MATERIAL(25u);
    uint4 v6669 = MATERIAL(31u);
    uint4 v6672 = MATERIAL(30u);
    uint4 v6675 = MATERIAL(18u);
    uint4 v6678 = MATERIAL(19u);
    uint4 v6681 = MATERIAL(11u);
    uint4 v6684 = MATERIAL(10u);
    uint4 v6687 = MATERIAL(6u);
    uint4 v6690 = MATERIAL(26u);
    if ((asfloat(v6665.z) == 0.0))
    {
      p6708 = v6662.z;
    }
    else
    {
      float v6704 = saturate(((((asfloat(v6659.z) > 0.0) && (asfloat(v6675.z) == 0.0)) ? (1.0 - v6654.w) : v6654.w) * asfloat(v6662.z)));
      p6708 = asuint(v6704);
    }
    float v6722 = (asfloat(v6652.z) * v5365);
    float v6726 = (asfloat(v6652.z) * v5378);
    uint v6727 = (((asfloat(v6665.y) < 0.0) || (asfloat(v6665.y) > 0.0)) ? asuint(saturate((v6654.w * asfloat(v6659.z)))) : v6659.z);
    float v6731 = (asfloat(v6652.z) * v5391);
    uint4 v6733 = MATERIAL(24u);
    float4 v6740 = layer_read(picture(p221), float2(v6650, v6649));
    bool v6751 = ((asfloat(v6733.x) < 0.0) || (asfloat(v6733.x) > 0.0));
    if (((asfloat(v6733.y) < 0.0) || (asfloat(v6733.y) > 0.0)))
    {
      float v6819 = mad(0.0721, v6740.z, mad(0.2125, v6740.x, (0.7154 * v6740.y)));
      float v6832 = mad(mad((-v6722), v6819, saturate((v6740.x * v5365))), i.c2.z, mad(v6722, v6819, (-v6740.x)));
      float v6833 = mad(mad((-v6726), v6819, saturate((v6740.y * v5378))), i.c2.z, mad(v6726, v6819, (-v6740.y)));
      float v6834 = mad(mad((-v6731), v6819, saturate((v6740.z * v5391))), i.c2.z, mad(v6731, v6819, (-v6740.z)));
      p6836 = v6832;
      p6837 = v6833;
      p6838 = v6834;
    }
    else
    {
      uint4 v6754 = MATERIAL(21u);
      if ((asfloat(v6754.z) == 1.0))
      {
        p6795 = saturate((v6722 * v6740.x));
        p6796 = saturate((v6731 * v6740.z));
        p6797 = saturate((v6726 * v6740.y));
      }
      else
      {
        float v6761 = mad(0.0721, v6740.z, mad(0.2125, v6740.x, (0.7154 * v6740.y)));
        p6795 = (v6722 * v6761);
        p6796 = (v6731 * v6761);
        p6797 = (v6726 * v6761);
      }
      p6836 = (p6795 - v6740.x);
      p6837 = (p6797 - v6740.y);
      p6838 = (p6796 - v6740.z);
    }
    float v6840 = mad(p6836, asfloat(p6708), v6740.x);
    float v6841 = mad(p6837, asfloat(p6708), v6740.y);
    float v6842 = mad(p6838, asfloat(p6708), v6740.z);
    float v6846 = (asfloat(v6678.z) * v5349.x);
    float v6847 = (asfloat(v6678.z) * v5349.y);
    float v6848 = (asfloat(v6678.z) * v5349.z);
    if ((asfloat(v6675.z) == 1.0))
    {
      float v6872 = (v6751 ? v6840 : v6740.x);
      float v6879 = (v6751 ? v6841 : v6740.y);
      float v6886 = (v6751 ? v6842 : v6740.z);
      p6894 = saturate((v6848 * v6886));
      p6895 = saturate((v6847 * v6879));
      p6896 = saturate((v6846 * v6872));
    }
    else
    {
      float v6850 = (v6751 ? v6841 : v6740.y);
      float v6857 = mad(0.0721, (v6751 ? v6842 : v6740.z), mad(0.2125, (v6751 ? v6840 : v6740.x), (0.7154 * v6850)));
      p6894 = (v6848 * v6857);
      p6895 = (v6847 * v6857);
      p6896 = (v6846 * v6857);
    }
    float v6897 = (v6751 ? v6840 : v6740.x);
    float v6899 = (v6751 ? v6841 : v6740.y);
    float v6901 = (v6751 ? v6842 : v6740.z);
    float v6905 = mad((p6896 - v6897), asfloat(v6727), v6897);
    float v6906 = mad((p6895 - v6899), asfloat(v6727), v6899);
    float v6907 = mad((p6894 - v6901), asfloat(v6727), v6901);
    float v6912 = mad((v6840 - v6905), i.c0.w, v6905);
    float v6913 = mad((v6841 - v6906), i.c0.w, v6906);
    float v6914 = mad((v6842 - v6907), i.c0.w, v6907);
    if ((0.0 < (v5497 + v5485)))
    {
      bool v6920 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
      uint v6930 = (v6920 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
      float4 v6931 = Fload3(H_Raw(min((v6920 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v6930);
      bool v6937 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v6942 = (Uload1(t252, v276).x + 1u);
      uint v6949 = (v6937 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v6942, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v6942 : 0xf423eu));
      uint v6950 = (v6937 ? (Uload1(t252, v276).x & 2047u) : 0u);
      uint4 v6955 = H_CB(min(v6949, 0xf423fu))[(v6950 + 3u)];
      float v6964 = (asfloat(v5436.w) * v6649);
      float v6970 = (asfloat(v5436.z) * v6650);
      float v6973 = sqrt(mad(v6931.z, v6931.z, mad(v6931.y, v6931.y, (v6931.x * v6931.x))));
      float4 v6983 = H_2DA(min((asuint(p215) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v6970 * v6973), (v6964 * v6973), v6646));
      uint4 v6988 = H_CB(min(v6949, 0xf423fu))[(v6950 + 4u)];
      float v6994 = mad(((-0.5) + v6983.z), v5406, 0.5);
      float v6996 = saturate(v6994);
      float v7001 = (max(1.0, v5497) * v5406);
      float v7009 = mad(mad(v6996, 2.0, (-1.0)), asfloat(v6955.z), 1.0);
      float v7016 = mad((0.5 * saturate(mad(v6994, 2.0, (-1.0)))), asfloat(v6988.x), mad(asfloat(v6955.w), saturate(mad(v6994, (-2.0), 1.0)), v6654.y));
      p7032 = saturate(v7016);
      p7033 = (v7009 * v6914);
      p7034 = (v7009 * v6913);
      p7035 = (v7009 * v6912);
      p7036 = v6994;
      p7037 = asuint(mad(mad(v6996, (-2.0), 1.0), asfloat(v6988.w), asfloat(v6672.z)));
      p7038 = (v7001 * mad(v6983.y, 2.0, (-1.0)));
      p7039 = (v7001 * mad(v6983.x, 2.0, (-1.0)));
    }
    else
    {
      p7032 = v6654.y;
      p7033 = v6914;
      p7034 = v6913;
      p7035 = v6912;
      p7036 = 0.0;
      p7037 = v6672.z;
      p7038 = 0.0;
      p7039 = 0.0;
    }
    float4 v7050 = layer_read(picture(p210), float2(v6650, v6649));
    float v7057 = (asfloat(v6687.z) * mad(v7050.y, 2.0, (-1.0)));
    float v7058 = (asfloat(v6687.z) * mad(v7050.x, 2.0, (-1.0)));
    float v7061 = mad(p7038, v5497, v7057);
    float v7064 = mad(p7039, v5497, v7058);
    float v7070 = (mad(((-1.0) + sqrt(max(0.0001, mad((-p7039), p7039, mad((-p7038), p7038, 1.0))))), v5497, 1.0) * sqrt(max(0.0001, mad((-v7058), v7058, mad((-v7057), v7057, 1.0)))));
    float v7072 = inv_len(mad(v7070, v7070, mad(v7064, v7064, (v7061 * v7061))));
    float v7077 = (v7072 * v7061);
    float v7081 = (v7072 * v7064);
    float v7082 = ((asfloat(v309.z) == 1.0) ? v5156 : v5205);
    float v7091 = (v7070 * v7072);
    float v7092 = ((asfloat(v309.z) == 1.0) ? v5174 : v5223);
    float v7097 = ((asfloat(v309.z) == 1.0) ? v5162 : v5219);
    float v7103 = mad(v7081, ((asfloat(v309.z) == 1.0) ? v5183 : v4880), (v7077 * v7082));
    float v7105 = mad(v7081, ((asfloat(v309.z) == 1.0) ? v5187 : v5209), (v7077 * v7092));
    float v7107 = mad(v7081, ((asfloat(v309.z) == 1.0) ? v5179 : v5227), (v7077 * v7097));
    float v7110 = mad(v7091, v5095, v7103);
    float v7111 = mad(v7091, v5104, v7105);
    float v7112 = mad(v7091, v5090, v7107);
    float v7124 = mad((-v5473), v7112, mad((-v5465), v7111, ((-v5469) * v7110)));
    float v7126 = saturate((1.0 - v7124));
    float v7127 = (v7126 * v7126);
    float v7128 = (v7127 * v7127);
    float v7131 = mad((v7128 * v7128), (v7127 * mad(p7032, (asfloat(v6690.z) + 1.0), (-p7032))), p7032);
    if ((0.0 < (v5497 + v5485)))
    {
      float v7134 = (v6654.z + v6654.z);
      float v7145 = mad(mad(mad((1.0 - v6654.z), (-2.0), 0.0), (1.0 - p7036), mad((-v7134), p7036, 1.0)), ((0.5 > v6654.z) ? 0.0 : 1.0), mad(v7134, p7036, (-v6654.z)));
      bool v7148 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v7153 = (Uload1(t252, v276).x + 1u);
      uint v7160 = (v7148 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v7153, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v7153 : 0xf423eu));
      uint4 v7166 = H_CB(min(v7160, 0xf423fu))[((v7148 ? (Uload1(t252, v276).x & 2047u) : 0u) + 5u)];
      p7171 = mad(asfloat(v7166.x), v7145, v6654.z);
    }
    else
    {
      p7171 = v6654.z;
    }
    p7192 = mad(p7035, v5406, p6633);
    p7193 = mad(p7033, v5406, p6634);
    p7194 = mad(p7034, v5406, p6635);
    p7195 = mad(v7131, v5406, p6636);
    p7196 = mad(asfloat(v6669.z), v5406, p6637);
    p7197 = mad(v6654.w, v5406, p6638);
    p7198 = mad(asfloat(p7037), v5406, p6639);
    p7199 = mad(mad(asfloat(v6684.z), ((-0.49411765) + p7171), (0.49411765 + asfloat(v6681.z))), v5406, p6640);
    p7200 = mad(v7112, v5406, p6641);
    p7201 = mad(v7111, v5406, p6642);
    p7202 = mad(v7110, v5406, p6643);
  }
  float v7205 = round(asfloat(v5418.w));
  if (((0.0 < v5457) ? !(1.0 > v5460) : true))
  {
    p7751 = p7192;
    p7752 = p7193;
    p7753 = p7194;
    p7754 = p7195;
    p7755 = p7196;
    p7756 = p7197;
    p7757 = p7198;
    p7758 = p7199;
    p7759 = p7200;
    p7760 = p7201;
    p7761 = p7202;
  }
  else
  {
    float v7208 = ((asfloat(v309.w) == 1.0) ? p5323 : p5325);
    float v7209 = ((asfloat(v309.w) == 1.0) ? p5322 : p5324);
    uint4 v7211 = MATERIAL(25u);
    uint4 v7215 = MATERIAL(22u);
    float4 v7217 = picture(p206).Sample(H_Smp(67u), float2(v7209, v7208));
    uint4 v7222 = MATERIAL(20u);
    uint4 v7225 = MATERIAL(23u);
    uint4 v7228 = MATERIAL(24u);
    uint4 v7232 = MATERIAL(18u);
    uint4 v7235 = MATERIAL(19u);
    uint4 v7238 = MATERIAL(11u);
    uint4 v7241 = MATERIAL(10u);
    uint4 v7244 = MATERIAL(6u);
    uint4 v7247 = MATERIAL(26u);
    uint4 v7250 = MATERIAL(30u);
    uint4 v7253 = MATERIAL(31u);
    if ((asfloat(v7211.z) == 0.0))
    {
      p7271 = v7225.w;
    }
    else
    {
      float v7267 = saturate(((((asfloat(v7222.w) > 0.0) && (asfloat(v7232.w) == 0.0)) ? (1.0 - v7217.w) : v7217.w) * asfloat(v7225.w)));
      p7271 = asuint(v7267);
    }
    bool v7287 = ((asfloat(v7228.x) < 0.0) || (asfloat(v7228.x) > 0.0));
    float v7293 = (asfloat(v7215.w) * v5365);
    float v7297 = (asfloat(v7215.w) * v5378);
    uint v7298 = (((asfloat(v7211.y) < 0.0) || (asfloat(v7211.y) > 0.0)) ? asuint(saturate((v7217.w * asfloat(v7222.w)))) : v7222.w);
    float v7302 = (asfloat(v7215.w) * v5391);
    float4 v7307 = layer_read(picture(p214), float2(v7209, v7208));
    if (((asfloat(v7228.y) < 0.0) || (asfloat(v7228.y) > 0.0)))
    {
      float v7378 = mad(0.0721, v7307.z, mad(0.2125, v7307.x, (0.7154 * v7307.y)));
      float v7391 = mad(mad((-v7293), v7378, saturate((v7307.x * v5365))), i.c2.z, mad(v7293, v7378, (-v7307.x)));
      float v7392 = mad(mad((-v7297), v7378, saturate((v7307.y * v5378))), i.c2.z, mad(v7297, v7378, (-v7307.y)));
      float v7393 = mad(mad((-v7302), v7378, saturate((v7307.z * v5391))), i.c2.z, mad(v7302, v7378, (-v7307.z)));
      p7395 = v7391;
      p7396 = v7392;
      p7397 = v7393;
    }
    else
    {
      uint4 v7313 = MATERIAL(21u);
      if ((asfloat(v7313.w) == 1.0))
      {
        p7354 = saturate((v7293 * v7307.x));
        p7355 = saturate((v7297 * v7307.y));
        p7356 = saturate((v7302 * v7307.z));
      }
      else
      {
        float v7320 = mad(0.0721, v7307.z, mad(0.2125, v7307.x, (0.7154 * v7307.y)));
        p7354 = (v7293 * v7320);
        p7355 = (v7297 * v7320);
        p7356 = (v7302 * v7320);
      }
      p7395 = (p7354 - v7307.x);
      p7396 = (p7355 - v7307.y);
      p7397 = (p7356 - v7307.z);
    }
    float v7399 = mad(p7396, asfloat(p7271), v7307.y);
    float v7400 = mad(p7395, asfloat(p7271), v7307.x);
    float v7401 = mad(p7397, asfloat(p7271), v7307.z);
    float v7405 = (asfloat(v7235.w) * v5349.z);
    float v7406 = (asfloat(v7235.w) * v5349.x);
    float v7407 = (asfloat(v7235.w) * v5349.y);
    if ((asfloat(v7232.w) == 1.0))
    {
      float v7431 = (v7287 ? v7400 : v7307.x);
      float v7438 = (v7287 ? v7399 : v7307.y);
      float v7445 = (v7287 ? v7401 : v7307.z);
      p7453 = saturate((v7405 * v7445));
      p7454 = saturate((v7407 * v7438));
      p7455 = saturate((v7406 * v7431));
    }
    else
    {
      float v7409 = (v7287 ? v7399 : v7307.y);
      float v7416 = mad(0.0721, (v7287 ? v7401 : v7307.z), mad(0.2125, (v7287 ? v7400 : v7307.x), (0.7154 * v7409)));
      p7453 = (v7405 * v7416);
      p7454 = (v7407 * v7416);
      p7455 = (v7406 * v7416);
    }
    float v7456 = (v7287 ? v7401 : v7307.z);
    float v7458 = (v7287 ? v7400 : v7307.x);
    float v7460 = (v7287 ? v7399 : v7307.y);
    float v7464 = mad((p7453 - v7456), asfloat(v7298), v7456);
    float v7465 = mad((p7455 - v7458), asfloat(v7298), v7458);
    float v7466 = mad((p7454 - v7460), asfloat(v7298), v7460);
    float v7471 = mad((v7401 - v7464), i.c0.w, v7464);
    float v7472 = mad((v7400 - v7465), i.c0.w, v7465);
    float v7473 = mad((v7399 - v7466), i.c0.w, v7466);
    if ((0.0 < (v5500 + v5488)))
    {
      float v7481 = (asfloat(v5442.z) * v7209);
      float v7487 = (asfloat(v5442.w) * v7208);
      float v7489 = (max(1.0, v5500) * v5457);
      bool v7493 = ((int)Uload1(t252, (v34 + 24u)).x < (int)0u);
      uint v7503 = (v7493 ? (Uload1(t252, (v34 + 24u)).x << 4u) : Uload1(t253, (min(Uload1(t252, (v34 + 24u)).x, 0x1fffffu) << 2u)).x);
      float4 v7504 = Fload3(H_Raw(min((v7493 ? 0x9423fu : Uload1(t252, (v34 + 24u)).x), 0xf423fu)), v7503);
      bool v7510 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v7515 = (Uload1(t252, v276).x + 1u);
      uint v7522 = (v7510 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v7515, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v7515 : 0xf423eu));
      uint v7523 = (v7510 ? (Uload1(t252, v276).x & 2047u) : 0u);
      uint4 v7528 = H_CB(min(v7522, 0xf423fu))[(v7523 + 5u)];
      uint4 v7533 = H_CB(min(v7522, 0xf423fu))[(v7523 + 6u)];
      float v7538 = sqrt(mad(v7504.z, v7504.z, mad(v7504.y, v7504.y, (v7504.x * v7504.x))));
      float4 v7548 = H_2DA(min((asuint(p215) & 0x7ffffffu), 0x9423eu)).Sample(H_Smp(75u), float3((v7481 * v7538), (v7487 * v7538), v7205));
      float v7555 = mad(((-0.5) + v7548.z), v5457, 0.5);
      float v7556 = saturate(v7555);
      float v7568 = mad(mad(v7556, 2.0, (-1.0)), asfloat(v7528.y), 1.0);
      float v7571 = mad((0.5 * saturate(mad(v7555, 2.0, (-1.0)))), asfloat(v7528.w), mad(asfloat(v7528.z), saturate(mad(v7555, (-2.0), 1.0)), v7217.y));
      p7591 = (v7568 * v7471);
      p7592 = saturate(v7571);
      p7593 = (v7568 * v7473);
      p7594 = (v7568 * v7472);
      p7595 = v7555;
      p7596 = asuint(mad(mad(v7556, (-2.0), 1.0), asfloat(v7533.z), asfloat(v7250.w)));
      p7597 = (v7489 * mad(v7548.x, 2.0, (-1.0)));
      p7598 = (v7489 * mad(v7548.y, 2.0, (-1.0)));
    }
    else
    {
      p7591 = v7471;
      p7592 = v7217.y;
      p7593 = v7473;
      p7594 = v7472;
      p7595 = 0.0;
      p7596 = v7250.w;
      p7597 = 0.0;
      p7598 = 0.0;
    }
    float4 v7609 = layer_read(picture(p220), float2(v7209, v7208));
    float v7617 = (asfloat(v7244.w) * mad(v7609.y, 2.0, (-1.0)));
    float v7618 = (asfloat(v7244.w) * mad(v7609.x, 2.0, (-1.0)));
    float v7621 = mad(p7598, v5500, v7617);
    float v7624 = mad(p7597, v5500, v7618);
    float v7629 = (mad(((-1.0) + sqrt(max(0.0001, mad((-p7597), p7597, mad((-p7598), p7598, 1.0))))), v5500, 1.0) * sqrt(max(0.0001, mad((-v7618), v7618, mad((-v7617), v7617, 1.0)))));
    float v7631 = inv_len(mad(v7629, v7629, mad(v7624, v7624, (v7621 * v7621))));
    float v7636 = (v7631 * v7621);
    float v7640 = (v7631 * v7624);
    float v7641 = ((asfloat(v309.w) == 1.0) ? v5156 : v5205);
    float v7650 = (v7629 * v7631);
    float v7651 = ((asfloat(v309.w) == 1.0) ? v5174 : v5223);
    float v7656 = ((asfloat(v309.w) == 1.0) ? v5162 : v5219);
    float v7662 = mad(v7640, ((asfloat(v309.w) == 1.0) ? v5183 : v4880), (v7636 * v7641));
    float v7664 = mad(v7640, ((asfloat(v309.w) == 1.0) ? v5187 : v5209), (v7636 * v7651));
    float v7666 = mad(v7640, ((asfloat(v309.w) == 1.0) ? v5179 : v5227), (v7636 * v7656));
    float v7669 = mad(v7650, v5095, v7662);
    float v7670 = mad(v7650, v5104, v7664);
    float v7671 = mad(v7650, v5090, v7666);
    float v7683 = mad((-v5473), v7671, mad((-v5465), v7670, ((-v5469) * v7669)));
    float v7685 = saturate((1.0 - v7683));
    float v7686 = (v7685 * v7685);
    float v7687 = (v7686 * v7686);
    float v7690 = mad((v7687 * v7687), (v7686 * mad(p7592, (asfloat(v7247.w) + 1.0), (-p7592))), p7592);
    if ((0.0 < (v5500 + v5488)))
    {
      float v7693 = (v7217.z + v7217.z);
      float v7704 = mad(mad(mad((1.0 - v7217.z), (-2.0), 0.0), (1.0 - p7595), mad((-v7693), p7595, 1.0)), ((0.5 > v7217.z) ? 0.0 : 1.0), mad(v7693, p7595, (-v7217.z)));
      bool v7707 = ((int)Uload1(t252, v276).x < (int)0u);
      uint v7712 = (Uload1(t252, v276).x + 1u);
      uint v7719 = (v7707 ? (((Uload1(t252, v276).x & 0xfffffffu) >> 11u) + 0xf223fu) : ((Uload1(t253, (min(v7712, 0x1fffffu) << 2u)).x == 0xc0b75107u) ? v7712 : 0xf423eu));
      uint4 v7725 = H_CB(min(v7719, 0xf423fu))[((v7707 ? (Uload1(t252, v276).x & 2047u) : 0u) + 6u)];
      p7730 = mad(asfloat(v7725.w), v7704, v7217.z);
    }
    else
    {
      p7730 = v7217.z;
    }
    p7751 = mad(p7594, v5457, p7192);
    p7752 = mad(p7591, v5457, p7193);
    p7753 = mad(p7593, v5457, p7194);
    p7754 = mad(v7690, v5457, p7195);
    p7755 = mad(asfloat(v7253.w), v5457, p7196);
    p7756 = mad(v7217.w, v5457, p7197);
    p7757 = mad(asfloat(p7596), v5457, p7198);
    p7758 = mad(mad(asfloat(v7241.w), ((-0.49411765) + p7730), (0.49411765 + asfloat(v7238.w))), v5457, p7199);
    p7759 = mad(v7671, v5457, p7200);
    p7760 = mad(v7670, v5457, p7201);
    p7761 = mad(v7669, v5457, p7202);
  }
  float v7764 = mad(v5460, p4476, p7759);
  float v7766 = mad(v5460, p4478, p7761);
  float v7767 = mad(v5460, p4471, p7753);
  float v7768 = mad(v5460, p4475, p7758);
  float v7770 = mad(v5460, p4477, p7760);
  uint4 v7773 = MATERIAL(24u);
  uint4 v7777 = MATERIAL(25u);
  uint4 v7780 = MATERIAL(20u);
  float v7792 = mad(v5460, p4472, p7751);
  float v7793 = mad(v5460, p4470, p7752);
  float v7797 = ((asfloat(v332.x) == 2.0) ? v5205 : v5156);
  float v7802 = ((asfloat(v332.x) == 2.0) ? v4880 : v5183);
  float v7811 = ((asfloat(v332.x) == 2.0) ? v5223 : v5174);
  float v7813 = ((asfloat(v332.x) == 2.0) ? v5209 : v5187);
  float v7817 = mad(asfloat(v4836.z), v5406, mad(asfloat(v4836.w), v5457, mad(asfloat(v4836.x), v5399, (asfloat(v4836.y) * v5452))));
  float v7826 = ((asfloat(v332.x) == 2.0) ? v5227 : v5179);
  float v7827 = mad(v7764, v7826, mad(v7770, v7813, mul_test(v7802, v7766)));
  float v7828 = ((asfloat(v332.x) == 2.0) ? v5219 : v5162);
  float v7829 = mad(v7764, v7828, mad(v7770, v7811, mul_test(v7797, v7766)));
  float v7832 = mad(v7764, v5090, mad(v7770, v5104, mul_test(v5095, v7766)));
  float v7841 = mad(0.2125, ((asfloat(v7777.x) > 0.0) ? (1.0 - v5349.x) : v5349.x), (0.7154 * ((asfloat(v7777.x) > 0.0) ? (1.0 - v5349.y) : v5349.y)));
  float v7847 = mad(asfloat(v7780.z), v5406, mad(asfloat(v7780.w), v5457, mad(asfloat(v7780.x), v5399, (asfloat(v7780.y) * v5452))));
  float v7850 = (((1.0 - v5460) * (1.0 - i.c2.y)) * v7817);
  float v7853 = ((asfloat(v7773.z) * (p7756 * (1.0 - i.c0.w))) * (asfloat(v7773.w) + mad(0.0721, ((asfloat(v7777.x) > 0.0) ? (1.0 - v5349.z) : v5349.z), v7841)));
  float v7855 = saturate(mad(v7853, v7847, mad(v5460, p4473, p7754)));
  if ((asfloat(v332.y) <= 0.0))
  {
    p7871 = min((asuint(p216) & 0x7ffffffu), 0x9423eu);
    p7872 = 67u;
  }
  else
  {
    p7871 = min((asuint(p216) & 0x7ffffffu), 0x9423eu);
    p7872 = 64u;
  }
  float4 v7877 = float4(0.5, 0.5, 0.0, 0.0);
  if (quad_any(v7850 > 0.0001))
  {
    uint4 v353 = MATERIAL(8u);
    float v384 = ((asfloat(v332.x) == 1.0) ? i.t0.x : ((asfloat(v332.x) == 2.0) ? i.t0.z : i.t1.x));
    float v385 = ((asfloat(v332.x) == 1.0) ? i.t0.y : ((asfloat(v332.x) == 2.0) ? i.t0.w : i.t1.y));
    float v7837 = mad(asfloat(v353.y), v385, asfloat(v353.w));
    float v7845 = mad(asfloat(v353.x), v384, asfloat(v353.z));
    if ((asfloat(v332.y) <= 1.0))
    {
      p7861 = v7837;
      p7862 = v7845;
    }
    else
    {
      p7861 = mad(0.99609375, v7837, 0.001953125);
      p7862 = mad(0.99609375, v7845, 0.001953125);
    }
    v7877 = H_2D(p7871).Sample(H_Smp(p7872), float2(p7862, p7861));
  }
  float v7880 = max(0.0001, v7850);
  bool v7884 = ((int)Uload1(t252, (v24 + 220u)).x < (int)0u);
  uint v7886 = (Uload1(t252, (v24 + 220u)).x << 4u);
  uint v7894 = (v7884 ? v7886 : Uload1(t253, (min(Uload1(t252, (v24 + 220u)).x, 0x1fffffu) << 2u)).x);
  float4 v7898 = Fload4(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (304u + v7894));
  float4 v7903 = Fload2(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (320u + v7894));
  p7919 = v7898.x;
  p7920 = v7898.y;
  p7921 = v7898.z;
  p7922 = v7898.w;
  p7923 = v7903.x;
  p7924 = v7903.y;
  uint4 v7926 = MATERIAL(5u);
  float v7933 = (mad(v7877.y, 2.0, (-1.0)) * v7880);
  float v7934 = (mad(v7877.x, 2.0, (-1.0)) * v7880);
  float v7949 = (1.0 + sqrt(max(0.0001, mad((-v7934), v7934, mad((-v7933), v7933, 1.0)))));
  float v7950 = mad(v7949, v7832, mad(v7934, (-v7827), (-mul_test(v7933, v7829))));
  float v7951 = (1.0 / v7949);
  float v7960 = mad(mul_test(v7933, v7950), v7951, v7829);
  float v7961 = mad(mul_test(v7934, v7950), v7951, v7827);
  float v7962 = (v7950 - v7832);
  float v7965 = (1.0 / (p7922 - p7921));
  float v7971 = inv_len(mad(v7962, v7962, mad(v7961, v7961, (v7960 * v7960))));
  float v7976 = mul_test(v7971, v7960);
  float v7980 = mul_test(v7971, v7961);
  float v7995 = (i.pos.w - p7921);
  float v8000 = mul_test(v7971, v7962);
  float v8007 = saturate(mad(asfloat(v7926.w), 0.04, 0.04));
  float v8010 = saturate(mad(asfloat(v7926.z), 0.04, 0.04));
  float v8013 = saturate(mad(asfloat(v7926.y), 0.04, 0.04));
  float v8016 = saturate(mad(asfloat(v7926.x), 0.04, 0.04));
  float v8017 = asfloat((isinf(v7965) ? (0x7fffffffu & asuint(v7965)) : asuint(v7965)));
  float v8023 = saturate((v8017 * v7995));
  float v8024 = mad(v8000, v5090, mad(v7980, v7826, mul_test(v7828, v7976)));
  float v8025 = mad(v8000, v5095, mad(v7980, v7802, mul_test(v7797, v7976)));
  float v8026 = mad(v8000, v5104, mad(v7980, v7813, mul_test(v7811, v7976)));
  float v8027 = (1.0 - sqrt(abs(p7923)));
  if ((p7923 > 0.0))
  {
    p8032 = (1.0 / v8027);
  }
  else
  {
    p8032 = v8027;
  }
  float v8033 = (p7924 - v8023);
  float v8038 = mul_test(v8033, p8032);
  float v8042 = ((p7924 > v8023) ? (p7924 * v8023) : v8023);
  float v8044 = ((p7924 > v8023) ? (1.0 / (v8038 + v8023)) : v8038);
  float v8049 = mul_test(v8042, v8044);
  float v8052 = ((-1.0) + ((p7924 > v8023) ? v8049 : v8023));
  float v8054 = (1.0 - p7924);
  float v8062 = ((p7924 > v8023) ? v8049 : mad(mul_test(v8054, v8052), (1.0 / ((1.000001 - v8023) - v8038)), 1.0));
  uint v8063 = QuadReadAcrossX(asuint(v5452));
  float v8065 = (p7920 - p7919);
  uint v8066 = QuadReadAcrossX(asuint(v5399));
  float v8073 = (asfloat(v8063) + v5452);
  uint v8075 = QuadReadAcrossX(asuint(v5406));
  float v8078 = (asfloat(v8066) + v5399);
  uint v8082 = QuadReadAcrossY(asuint(v8073));
  uint v8083 = QuadReadAcrossX(asuint(v5457));
  float v8085 = (asfloat(v8075) + v5406);
  uint v8087 = QuadReadAcrossY(asuint(v8078));
  float v8092 = mad((-v5473), v5090, mad((-v5465), v5104, ((-v5469) * v5095)));
  uint v8093 = QuadReadAcrossY(asuint(v8085));
  float v8097 = (asfloat(v8083) + v5457);
  float v8099 = (0.25 * (asfloat(v8082) + v8073));
  float v8101 = ((-0.49411765) + v7768);
  float v8102 = (0.25 * (asfloat(v8087) + v8078));
  uint v8103 = QuadReadAcrossY(asuint(v8097));
  float v8111 = (1.0 / max(0.17364, v8092));
  float v8112 = (0.25 * (asfloat(v8093) + v8085));
  float v8119 = (mad(v8065, saturate(v8062), p7919) * v8101);
  float v8120 = (0.25 * (asfloat(v8103) + v8097));
  float v8121 = mad(0.04, v5460, mad(v8010, v5406, mad(v8007, v5457, mad(v8016, v5399, (v8013 * v5452)))));
  float v8122 = ((v8099 > v8102) ? v8099 : v8102);
  float v8123 = max(v8112, v8122);
  float v8124 = mad(p7756, p7757, mul_test(v5460, p4469));
  float v8129 = (v8119 * v8111);
  if ((max(v8120, v8123) > v5460))
  {
    uint v8137 = ((v8112 > v8122) ? 2u : ((v8099 > v8102) ? 1u : 0u));
    uint4 v8140 = MATERIAL(27u);
    p8152 = (uint)asfloat(((v8120 > v8123) ? v8140.w : ((2u == v8137) ? v8140.z : ((1u == v8137) ? v8140.y : v8140.x))));
  }
  else
  {
    p8152 = 0u;
  }
  uint4 v8159 = dims(H_2D(min(Uload1(t252, (v24 + 588u)).x, 0xf423fu)), 0u);
  uint v8163 = (v8159.x - 1u);
  uint v8168 = (ubfe(14u, 2u, v8163) | ((v8159.y - 1u) << 14u));
  uint v8170 = (0x90000facu | ((v8159.w - 1u) << 16u));
  float v8174 = mul_test(i.t3.x, v8124);
  float v8177 = mul_test(i.t3.y, v8124);
  float v8180 = mul_test(i.t3.z, v8124);
  float v8184 = (p7755 * v5170);
  uint v8188 = (Uload1(t252, (v24 + 112u)).x << 4u);
  bool v8192 = ((int)Uload1(t252, (v24 + 112u)).x < (int)0u);
  uint v8201 = (v8192 ? v8188 : Uload1(t253, (min(Uload1(t252, (v24 + 112u)).x, 0x1fffffu) << 2u)).x);
  float4 v8210 = Fload4(H_Raw(min((v8192 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), (256u + v8201));
  float4 v8219 = Fload3(H_Raw(min((v8192 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), (236u + v8201));
  float4 v8226 = Fload4(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1852u + v7894));
  float4 v8231 = Fload2(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1900u + v7894));
  float4 v8234 = Fload3(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1956u + v7894));
  float4 v8238 = Fload1(H_Raw(min((v8192 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), v8201);
  p8292 = v8210.x;
  p8293 = v8210.y;
  p8294 = v8210.z;
  p8299 = v8219.x;
  p8300 = v8219.y;
  p8301 = v8219.z;
  p8304 = v8226.x;
  p8305 = v8226.y;
  p8308 = v8231.x;
  p8309 = v8231.y;
  p8310 = v8234.x;
  p8311 = v8234.y;
  p8312 = v8234.z;
  p8313 = v8238.x;
  float v8321 = (v337 - p8299);
  float v8329 = (p8293 * v8321);
  float v8331 = mad((-(v339 - p8300)), p8294, 1.0);
  float v8332 = sqrt(v5409);
  float4 v8336 = H_2D(min(Uload1(t252, (v24 + 588u)).x, 0xf423fu)).GatherRed(s0, float2(v8329, v8331));
  uint v8346 = ubfe(4u, 12u, v8170);
  float v8391 = saturate(mad(p8310, v8332, p8311));
  float v8409 = mul_test(v8391, v8174);
  float v8413 = mul_test(v8391, v8177);
  float v8417 = mul_test(v8391, v8180);
  float v8418 = (1.0 / (p8309 + 1.0));
  float v8433 = frac(mad((float)(int)(((((v8163 & 3u) | (v8168 << 2u)) & 65535u) + 1u) >> v8346), v8329, (-0.5)));
  float v8435 = ((v8433 >= 1.0) ? 0.99999994 : v8433);
  float v8436 = (p8309 + v5232);
  float v8438 = mad((-mul_test(v5413, v8409)), p8312, v8026);
  float v8440 = mad((-mul_test(v5413, v8413)), p8312, v8025);
  float v8441 = frac(mad((float)(int)((ubfe(16u, 14u, v8168) + 1u) >> v8346), v8331, (-0.5)));
  float v8443 = ((v8441 >= 1.0) ? 0.99999994 : v8441);
  float v8445 = mad((-mul_test(v5413, v8417)), p8312, v8024);
  float v8455 = saturate(mad(v8332, p8304, p8305));
  float v8461 = inv_len(mad(v8445, v8445, mad(v8438, v8438, (v8440 * v8440))));
  float v8466 = mul_test(v8461, v8438);
  float v8470 = mul_test(v8461, v8445);
  float v8473 = (v8336.z - v8336.w);
  float v8491 = mad(v8473, v8435, v8336.w);
  float v8517 = asfloat((isinf(v8418) ? (0x7fffffffu & asuint(v8418)) : asuint(v8418)));
  float v8523 = saturate((v8517 * v8436));
  float v8548 = mul_test(v8461, v8440);
  float v8549 = mad(p8292, mad((mad((v8336.y - v8336.x), v8435, v8336.x) - v8491), v8443, v8491), p8301);
  if ((asuint(p8313) == 0u))
  {
    p8995 = 0.0;
    p8996 = 0.0;
    p8997 = 0.0;
  }
  else
  {
    float v8567 = (v321 - v8549);
    float v8568 = (v8549 - v321);
    uint v8572 = (Uload1(t252, (v24 + 332u)).x << 4u);
    p8574 = 0u;
    p8575 = 0u;
    p8576 = 0.0;
    p8577 = 0.0;
    p8578 = 0.0;
    [loop] for (;;)
    {
      uint v8579 = (p8575 * 144u);
      bool v8584 = ((int)Uload1(t252, (v24 + 332u)).x < (int)0u);
      uint v8593 = (v8584 ? v8572 : Uload1(t253, (min(Uload1(t252, (v24 + 332u)).x, 0x1fffffu) << 2u)).x);
      float4 g8713 = Fload3(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 0u));
      float4 g8719 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 24u));
      float4 g8755 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 40u));
      float4 g8749 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 56u));
      float4 g8727 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 72u));
      float4 g8733 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 88u));
      float4 g8745 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 104u));
      float4 g8739 = Fload4(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 120u));
      float4 g8709 = Fload2(H_Raw(min((v8584 ? 0x9423fu : Uload1(t252, (v24 + 332u)).x), 0xf423fu)), ((v8593 + v8579) + 136u));
      p8810 = g8739.z;
      p8811 = g8739.w;
      p8812 = g8709.x;
      p8813 = g8709.y;
      p8814 = g8713.x;
      p8815 = g8713.y;
      p8816 = g8713.z;
      p8817 = g8719.x;
      p8818 = g8719.y;
      p8819 = g8749.z;
      p8820 = g8749.w;
      p8821 = g8727.x;
      p8822 = g8727.z;
      p8823 = g8727.w;
      p8824 = g8733.x;
      p8825 = g8745.z;
      p8826 = g8745.w;
      p8827 = g8739.x;
      p8828 = g8733.z;
      p8829 = g8733.w;
      p8830 = g8745.x;
      p8831 = g8755.w;
      p8832 = g8749.x;
      p8833 = g8749.y;
      p8834 = g8719.w;
      p8835 = g8755.x;
      p8836 = g8755.y;
      p8837 = g8755.z;
      float v8841 = (v321 - p8816);
      float v8842 = (v337 - p8814);
      float4 v8859 = picture(p8813).SampleLevel(H_Smp(64u), float2((p8817 * v8842), mad((-(v339 - p8815)), p8818, 1.0)), (p8811 * v8841));
      float v8864 = (v8859.x - p8819);
      float v8865 = (v8859.z - p8821);
      float v8866 = (v8859.y - p8820);
      float v8885 = mad(saturate((v8866 * p8823)), p8826, p8829);
      float v8886 = mad(saturate((v8865 * p8824)), p8827, p8830);
      float v8887 = mad(saturate((v8864 * p8822)), p8825, p8828);
      if ((asuint(p8812) != 1u))
      {
        if ((asuint(p8812) != 2u))
        {
          p8927 = v8885;
          p8928 = v8887;
          p8929 = v8886;
        }
        else
        {
          float v8908 = mad(v8886, v8886, mad(v8887, v8887, (v8885 * v8885)));
          float v8911 = ((0.0001 < v8908) ? inv_len(v8908) : 0.0);
          p8927 = (v8911 * v8885);
          p8928 = (v8911 * v8887);
          p8929 = (v8911 * v8886);
        }
      }
      else
      {
        float v8890 = mad(v8887, v8887, (v8885 * v8885));
        float v8893 = ((0.0001 < v8890) ? inv_len(v8890) : 0.0);
        p8927 = (v8893 * v8885);
        p8928 = (v8893 * v8887);
        p8929 = v8886;
      }
      float v8930 = (v8567 - p8832);
      float v8931 = (p8837 + v8568);
      float v8936 = (p8836 * p8929);
      uint v8937 = (p8575 + 1u);
      float v8943 = saturate((v8930 * p8833));
      float v8949 = saturate((v8931 * p8831));
      float v8964 = (1.0 - max(v8943, v8949));
      float v8965 = ((1.0 > v8943) ? 1.0 : 0.0);
      float v8970 = (p8810 * v8965);
      float v8976 = ((0.0 < v8943) ? (p8835 * v8943) : (p8834 * v8949));
      v8986 = mad((v8936 * v8964), v8970, p8576);
      v8987 = mad((v8976 * p8928), v8970, p8578);
      v8988 = mad((v8976 * p8927), v8970, p8577);
      uint v8989 = (p8574 + 1u);
      if (((v8937 == asuint(p8313)) || (v8989 >= 128u)))
      {
        break;
      }
      else
      {
        p8574 = v8989;
        p8575 = v8937;
        p8576 = v8986;
        p8577 = v8988;
        p8578 = v8987;
        continue;
      }
    }
    p8995 = v8986;
    p8996 = v8988;
    p8997 = v8987;
  }
  float v9046 = (4.0 * v8523);
  float v9056 = saturate(v9046);
  float4 v9081 = Fload4(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1868u + v7894));
  float4 v9086 = Fload4(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1884u + v7894));
  p9115 = v9081.x;
  p9116 = v9081.y;
  p9117 = v9081.z;
  p9118 = v9081.w;
  p9119 = v9086.x;
  p9120 = v9086.y;
  p9121 = v9086.z;
  p9122 = v9086.w;
  float v9154 = mad((p9116 - p9115), v9056, p9115);
  float4 v9163 = float4(0.5, 0.5, 0.0, 0.0);
  if (v8455 > 0.0 && v8124 > 0.0)
  {
    float4 v8215 = Fload3(H_Raw(min((v8192 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), (272u + v8201));
    float4 v8223 = Fload2(H_Raw(min((v8192 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), (176u + v8201));
    float4 v8240 = Fload4(H_Raw(min((v8192 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), (160u + v8201));
    p8295 = v8210.w;
    p8296 = v8215.x;
    p8297 = v8215.y;
    p8298 = v8215.z;
    p8302 = v8223.x;
    p8303 = v8223.y;
    p8306 = v8226.z;
    p8307 = v8226.w;
    p8314 = v8240.x;
    p8315 = v8240.y;
    p8316 = v8240.z;
    p8317 = v8240.w;
    float v8320 = ((p8295 == 0.0) ? 0.0 : (p8295 * (-2.0)));
    float v8323 = (p8296 + p8296);
    float v8324 = (p8295 + p8295);
    uint v8387 = asuint((1.0 / p8307));
    float v8404 = (p8306 * v8332);
    float v8420 = mad((p8303 - p8302), saturate((p8317 * v321)), p8302);
    float v8459 = (1.0 + floor(mul_test(v8404, asfloat(v8387))));
    float v8472 = (v8336.x - v8336.w);
    float v8479 = ((v8336.y - v8336.z) - v8472);
    float v8497 = mad(p8297, v8336.y, mad((-p8297), v8473, (-(p8297 * v8336.x))));
    float v8499 = mad((p8297 * v8479), v8435, (p8297 * v8472));
    float v8504 = (v8323 * v8324);
    float v8505 = mad(v8497, v8443, (p8297 * v8473));
    float v8511 = (p8316 * v8420);
    float v8516 = (v8320 * v8499);
    float v8527 = (v8323 * v8505);
    float v8532 = (p8314 * v8420);
    float v8537 = (p8315 * v8420);
    float v8543 = mul_test(p8307, v8459);
    float v8551 = inv_len(mad(v8504, v8504, mad(v8527, v8527, (v8516 * v8516))));
    float v8556 = (v8527 * v8551);
    float v8560 = (v8516 * v8551);
    float v8565 = (v8551 * (-v8504));
    float v8998 = (p8996 + v8537);
    float v8999 = (p8997 + v8532);
    float v9000 = (p8995 + v8511);
    float v9008 = (-mad(v8565, v9000, mad(v8556, v8999, (v8560 * v8998))));
    float v9009 = mad(v8560, v9008, v8998);
    float v9010 = mad(v8556, v9008, v8999);
    float v9011 = mad(v8565, v9008, v9000);
    float v9014 = mad(v9011, v9011, mad(v9010, v9010, (v9009 * v9009)));
    float v9018 = ((0.001 < v9014) ? inv_len(v9014) : 0.0);
    float v9026 = (v9018 * v9010);
    float v9030 = (v9018 * v9009);
    float v9031 = sqrt(((0.001 < v9014) ? mad(v9000, v9000, mad(v8998, v8998, (v8999 * v8999))) : 0.0));
    bool v9035 = (((0.001 < v9014) ? v9031 : 0.0) == 0.0);
    float v9047 = (v8549 - v321);
    float v9048 = (((0.001 < v9014) ? (((v9026 == 0.0) || v9035) ? 0.0 : (v9026 * v9031)) : 0.0) - v8999);
    float v9049 = (((0.001 < v9014) ? (((v9030 == 0.0) || v9035) ? 0.0 : (v9030 * v9031)) : 0.0) - v8998);
    float v9052 = (0.25 * p8298);
    float v9053 = floor(v9046);
    float v9054 = (1.0 / v8543);
    float v9060 = max(0.1, (0.25 * v9053));
    bool v9064 = ((int)Uload1(t252, (v24 + 112u)).x < (int)0u);
    float4 v9077 = Fload3(H_Raw(min((v9064 ? 0x9423fu : Uload1(t252, (v24 + 112u)).x), 0xf423fu)), (224u + (v9064 ? v8188 : Uload1(t253, (min(Uload1(t252, (v24 + 112u)).x, 0x1fffffu) << 2u)).x)));
    p9112 = v9077.x;
    p9113 = v9077.y;
    p9114 = v9077.z;
    float v9127 = (v9052 * v9060);
    float v9128 = (p9112 + v9047);
    float v9134 = saturate((v9128 * p9113));
    float v9139 = (p9114 * v9134);
    float v9142 = mad(v9127, mad(v9139, v9049, v8998), v339);
    float v9143 = mad(v9127, mad(v9139, v9048, v8999), v337);
    v9163 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2(mul_test(v9143, v9054), mul_test(v9142, v9054)), 0.0);
  }
  float v9167 = ((0.0 >= v5473) ? 1.0 : (-1.0));
  float v9173 = ((-v5465) * v9167);
  float v9174 = (p9117 + v9154);
  float v9175 = (1.0 / (v9167 - v5473));
  float v9183 = ((-v5469) * v9175);
  float v9188 = ((-v5465) * v9183);
  float v9207 = saturate((v9154 * v9163.z));
  float v9208 = (p9121 * mad(v9163.x, 2.0, (-1.0)));
  float v9209 = (p9121 * mad(v9163.y, 2.0, (-1.0)));
  float v9212 = mad(mad(v9183, (-v5469), (-v9167)), v9209, mad((v9188 * v9167), v9208, (-v5469)));
  float v9215 = mad(v9209, v9188, mad(v9208, mad(((-v5465) * v9173), v9175, (-1.0)), (-v5465)));
  float v9217 = (1.0 / (saturate((v9174 * v9163.z)) - v9207));
  float v9219 = mad((-v5469), v9209, mad(v9208, v9173, (-v5473)));
  float v9224 = inv_len(mad(v9219, v9219, mad(v9215, v9215, (v9212 * v9212))));
  float v9225 = (v8124 - v9207);
  float v9227 = asfloat((isinf(v9217) ? (0x7fffffffu & asuint(v9217)) : asuint(v9217)));
  float v9233 = saturate((v9227 * v9225));
  float v9240 = (1.0 / p9120);
  float v9242 = mad(mad(v9212, v9224, (-v8548)), v9233, v8548);
  float v9243 = mad(mad(v9215, v9224, (-v8466)), v9233, v8466);
  float v9244 = mad(mad(v9219, v9224, (-v8470)), v9233, v8470);
  float v9251 = asfloat((isinf(v9240) ? (0x7fffffffu & asuint(v9240)) : asuint(v9240)));
  float v9257 = inv_len(mad(v9244, v9244, mad(v9243, v9243, (v9242 * v9242))));
  float v9258 = (saturate((v9251 * v8523)) * v8455);
  float v9262 = mad(v9258, mad(v9242, v9257, (-v8548)), v8548);
  float v9264 = mad(v9258, mad(v9243, v9257, (-v8466)), v8466);
  float v9266 = mad(v9258, mad(v9244, v9257, (-v8470)), v8470);
  float v9273 = inv_len(mad(v9266, v9266, mad(v9264, v9264, (v9262 * v9262))));
  float v9274 = (v8332 - p7921);
  float v9279 = saturate((v8017 * v9274));
  float v9280 = (mad((p9119 - p9118), saturate((1.3333334 * ((-0.25) + v8523))), p9118) * v9233);
  float v9285 = mul_test(v9273, v9264);
  float v9289 = mul_test(v9273, v9262);
  float v9293 = mul_test(v9273, v9266);
  if ((p7923 > 0.0))
  {
    p9298 = (1.0 / v8027);
  }
  else
  {
    p9298 = v8027;
  }
  float v9299 = (p7924 - v9279);
  float v9304 = mul_test(v9299, p9298);
  float v9308 = ((p7924 > v9279) ? (p7924 * v9279) : v9299);
  float v9310 = ((p7924 > v9279) ? (1.0 / (v9304 + v9279)) : v9304);
  float v9317 = ((-1.0) + v9279);
  float v9325 = ((p7924 > v9279) ? mul_test(v9308, v9310) : mad((v8054 * v9317), (1.0 / ((1.000001 - v9279) - v9304)), 1.0));
  float v9331 = saturate((v8184 + v8184));
  float v9338 = saturate((((-10.0) * v8523) + 1.0));
  float v9339 = (mad(v9163.z, 2.0, (-1.0)) * v8455);
  float v9341 = mad((-v5473), v9293, mad((-v5465), v9285, mul_test((-v5469), v9289)));
  float v9342 = (mad(v8065, saturate(v9325), p7919) * (v8101 + v9280));
  float v9343 = max(0.17364, v9341);
  float4 v9346 = Fload4(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1912u + v7894));
  p9360 = v9346.x;
  p9361 = v9346.y;
  p9362 = v9346.z;
  p9363 = v9346.w;
  float v9367 = mad(mad(v9342, (1.0 / v9343), (-v8129)), v8455, v8129);
  float v9371 = (v9339 * v9233);
  float v9374 = saturate(mad(p9122, v9371, v8124));
  float v9377 = saturate(mad(p8308, v9371, v7855));
  float v9378 = (p9362 * ((saturate(mad(p9360, v8332, p9361)) * v9331) * v9338));
  if (((0.0 < v9378) ? !(0.0 < v9374) : true))
  {
    p9625 = v9367;
    p9626 = asuint(v9374);
    p9627 = v9293;
    p9628 = v9289;
    p9629 = v9285;
  }
  else
  {
    uint v9387 = (0xc083c5u * (asuint(i.t3.y) & 0xffffffu) + 0x3c6ef35fu);
    uint v9389 = (0xc083c5u * (asuint(i.t3.z) & 0xffffffu) + 0x3c6ef35fu);
    float4 v9391 = Fload1(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1520u + v7894));
    uint v9396 = (0x3c6ef35fu + ((asuint(v9391.x) & 0xffffffu) * 0xc083c5u));
    uint v9399 = ((v9387 & 0xffffffu) * (v9396 & 0xffffffu) + (0xc083c5u * (asuint(i.t3.x) & 0xffffffu) + 0x3c6ef35fu));
    uint v9400 = (v9399 & 0xffffffu);
    uint v9402 = (v9400 * (v9389 & 0xffffffu) + v9387);
    uint v9404 = (v9402 & 0xffffffu);
    uint v9409 = (v9404 * ((v9400 * v9404 + v9389) & 0xffffffu) + v9396);
    uint v9417 = (0xffffffu & ((((v9402 >> 12u) ^ v9402) & 0xffffffu) * (((v9409 >> 12u) ^ v9409) & 0xffffffu) + ((v9399 >> 12u) ^ v9399)));
    float v9418 = (float)v9417;
    float v9421 = (5.9604645e-8 * v9418);
    float v9422 = (p9363 * v8184);
    uint v9423 = (uint)(int)mad(6.0, v8184, 2.0);
    if (((int)0u < (int)v9423))
    {
      float v9429 = (1.0 / (float)(int)v9423);
      float v9430 = (1.0 / max(0.001, (-v5473)));
      p9435 = 0u;
      p9436 = v9423;
      bool ended = false;
      [loop] for (;;)
      {
        uint v9437 = ((uint)(-1) + p9436);
        float v9439 = ((float)(int)v9437 + v9421);
        v9443 = (v9439 * v9429);
        float v9447 = (v9443 * v9422);
        float v9448 = (v9443 * v9443);
        float v9452 = (v9447 * v9430);
        float v9453 = (v9448 * v9448);
        v9454 = mad(v9452, (-v5465), i.t3.x);
        v9455 = mad(v9452, (-v5469), i.t3.y);
        float v9458 = (0.04 * v9453);
        float v9459 = (v9454 - asfloat(v270.x));
        float v9460 = (v9455 - asfloat(v270.y));
        float4 v9467 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2((0.5 * v9459), (0.5 * v9460)), 0.0);
        float4 v9477 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2((mad(v9458, ((-0.5) + v9467.x), v9459) * 2.0), (mad(v9458, ((-0.5) + v9467.y), v9460) * 2.0)), 0.0);
        float v9479 = (1.0 / mad(v9453, (-0.5), 1.0));
        float v9484 = mad((-0.5), v9453, v9477.z);
        float v9485 = asfloat((isinf(v9479) ? (0x7fffffffu & asuint(v9479)) : asuint(v9479)));
        v9491 = saturate((v9485 * v9484));
        if ((0.5 < v9491))
        {
          break;
        }
        else
        {
          v9495 = (((int)2u > (int)p9436) ? (-1.0) : v9443);
          if (((int)2u > (int)p9436))
          {
            p9503 = v9495; p9504 = v9491; p9505 = v9455; p9506 = v9454; ended = true; break;
          }
          else
          {
            uint v9497 = (p9435 + 1u);
            if ((v9497 < 128u))
            {
              p9435 = v9497;
              p9436 = v9437;
              continue;
            }
            else
            {
              p9503 = v9495; p9504 = v9491; p9505 = v9455; p9506 = v9454; ended = true; break;
            }
          }
        }
      }
      // EXITS 9501 9500
      if (!ended) { p9503 = v9443; p9504 = v9491; p9505 = v9455; p9506 = v9454; }
    }
    else
    {
      p9503 = (-1.0);
      p9504 = 0.0;
      p9505 = 0.0;
      p9506 = 0.0;
    }
    if ((0.0 <= p9503))
    {
      float v9511 = (p9505 - asfloat(v270.y));
      float v9512 = (v9422 * v9378);
      float v9513 = ((0.0005 + p9505) - asfloat(v270.y));
      float v9515 = (p9506 - asfloat(v270.x));
      float v9527 = ((0.0005 + p9506) - asfloat(v270.x));
      float4 v9535 = Fload1(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1928u + v7894));
      float4 v9537 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2((0.5 * v9515), (0.5 * v9513)), 0.0);
      float4 v9540 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2((0.5 * v9527), (0.5 * v9511)), 0.0);
      float v9543 = (p9503 * p9503);
      float v9544 = (v9543 * v9543);
      float v9547 = (0.04 * v9544);
      float4 v9558 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2((mad(v9547, ((-0.5) + v9537.x), v9515) * 2.0), (mad(v9547, ((-0.5) + v9537.y), v9513) * 2.0)), 0.0);
      float4 v9563 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2((mad(v9547, ((-0.5) + v9540.x), v9527) * 2.0), (mad(v9547, ((-0.5) + v9540.y), v9511) * 2.0)), 0.0);
      float v9565 = (1.0 / mad(v9544, (-0.5), 1.0));
      float v9570 = mad((-0.5), v9544, v9558.z);
      float v9571 = asfloat((isinf(v9565) ? (0x7fffffffu & asuint(v9565)) : asuint(v9565)));
      float v9578 = mad((-0.5), v9544, v9563.z);
      float v9586 = (v9535.x * (p9504 - saturate((v9571 * v9570))));
      float v9587 = (v9535.x * (p9504 - saturate((v9571 * v9578))));
      float v9590 = mad(v9587, v9587, (v9586 * v9586));
      float v9593 = (1.0 - sqrt(v9590));
      float v9596 = inv_len(mad(v9593, v9593, v9590));
      float v9597 = mad((v9586 * v9378), v9596, v9289);
      float v9598 = mad((v9587 * v9378), v9596, v9285);
      float v9599 = mad((v9593 * v9378), v9596, v9293);
      float v9609 = inv_len(mad(v9599, v9599, mad(v9598, v9598, (v9597 * v9597))));
      p9625 = mad(mad((v9512 * p9503), v8111, (-v9367)), v9378, v9367);
      p9626 = asuint(mad(v9378, (0.1 - v9374), v9374));
      p9627 = mul_test(v9609, v9599);
      p9628 = mul_test(v9609, v9597);
      p9629 = mul_test(v9609, v9598);
    }
    else
    {
      p9625 = v9367;
      p9626 = asuint(v9374);
      p9627 = v9293;
      p9628 = v9289;
      p9629 = v9285;
    }
  }
  float4 v9631 = Fload2(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1932u + v7894));
  float v9635 = saturate(mad(v8332, v9631.x, v9631.y));
  if (((0.0 < v9635) || (0.0 > v9635)))
  {
    float v9641 = (v337 + v321);
    float v9642 = (v339 + v321);
    float4 v9646 = Fload4(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1940u + v7894));
    p9660 = v9646.x;
    p9661 = v9646.y;
    p9662 = v9646.z;
    p9663 = v9646.w;
    uint v9697 = asuint((1.0 / p9661));
    float v9699 = (p9660 * v8332);
    float v9708 = (1.0 / (p9660 * (1.0 + floor(mul_test(v9699, asfloat(v9697))))));
    float4 v9718 = H_2D(min(Uload1(t252, (v24 + 548u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2(mul_test(v9641, v9708), mul_test(v9642, v9708)), 0.0);
    float v9722 = ((0.0 <= p9627) ? 1.0 : (-1.0));
    float v9728 = mul_zero(v9722, p9629);
    float v9729 = (1.0 / (v9722 + p9627));
    float v9738 = mul_test(v9729, p9628);
    float v9739 = mad(mul_zero(v9728, p9629), v9729, (-1.0));
    float v9743 = mul_zero(v9738, p9629);
    float v9745 = mad(v9738, p9628, (-v9722));
    float v9756 = mul_zero(v9743, v9722);
    float v9763 = mad(p9628, (-v5473), mad(v9745, (-v5469), mul_test((-v5465), v9743)));
    float v9764 = mad(v9728, (-v5473), mad(v9756, (-v5469), mul_test((-v5465), v9739)));
    float v9765 = mad(p9627, (-v5473), mad(p9628, (-v5469), mul_test((-v5465), p9629)));
    float v9769 = inv_len(mad(v9765, v9765, mad(v9764, v9764, (v9763 * v9763))));
    float v9774 = mul_test(v9769, v9763);
    float v9782 = mul_test(v9769, v9765);
    float v9785 = (v9718.y - trunc(v9718.y));
    float v9788 = ((v9785 - round(v9785)) * 6.2831855);
    float v9789 = sin(v9788);
    float v9790 = cos(v9788);
    float v9796 = mad(v9790, mul_test(v9769, v9764), mul_test(v9789, v9774));
    float v9797 = (v9796 * v9796);
    float v9799 = (1.0 / max(1e-30, mad(v9782, v9782, v9797)));
    float v9807 = mad(mad((-v9797), v9799, 1.0), v9718.x, mul_zero(v9797, v9799));
    float v9809 = (asfloat(p9626) - p9662);
    float v9811 = sqrt(v9807);
    float v9812 = sqrt((1.0 - v9807));
    float v9813 = (v9812 * v9790);
    float v9814 = (v9812 * v9789);
    float v9828 = (1.0 / (-p9662));
    float v9832 = mad(v9811, p9628, mad(v9814, v9745, mul_zero(v9813, v9756)));
    float v9833 = mad(v9811, p9629, mad(v9814, v9743, mul_zero(v9813, v9739)));
    float v9834 = mad(v9811, p9627, mad(v9814, p9628, mul_zero(v9813, v9728)));
    float v9841 = asfloat((isinf(v9828) ? (0x7fffffffu & asuint(v9828)) : asuint(v9828)));
    float v9848 = inv_len(mad(v9834, v9834, mad(v9833, v9833, (v9832 * v9832))));
    float v9850 = (p9663 * ((v9718.z * v9635) * saturate((v9841 * v9809))));
    p9861 = mad(mad(v9848, v9834, (-p9627)), v9850, p9627);
    p9862 = mad(mad(v9848, v9832, (-p9628)), v9850, p9628);
    p9863 = mad(mad(v9848, v9833, (-p9629)), v9850, p9629);
  }
  else
  {
    p9861 = p9627;
    p9862 = p9628;
    p9863 = p9629;
  }
  float v9868 = (0.5 * v5238);
  float v9869 = max(v5090, p9861);
  float v9870 = mad(mad((-saturate((50.0 * v5238))), v5170, 1.0), 0.6, 0.4);
  bool v9874 = ((int)Uload1(t252, (v24 + 200u)).x < (int)0u);
  uint v9876 = (Uload1(t252, (v24 + 200u)).x << 4u);
  uint v9884 = (v9874 ? v9876 : Uload1(t253, (min(Uload1(t252, (v24 + 200u)).x, 0x1fffffu) << 2u)).x);
  float4 v9891 = Fload4(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (384u + v9884));
  float4 v9896 = Fload4(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (400u + v9884));
  p9920 = v9891.x;
  p9925 = v9896.y;
  p9926 = v9896.z;
  p9927 = v9896.w;
  uint4 v9929 = MATERIAL(29u);
  uint4 v9942 = Uload3(t252, (v24 + 524u));
  bool v9975 = ((v4873.x < 0.0) || (v4873.x > 0.0));
  float4 v9947 = 0.0;
  if (!v9975)
  {
    p9921 = v9891.y;
    p9922 = v9891.z;
    p9923 = v9891.w;
    p9924 = v9896.x;
    v9947 = H_2D(min(v9942.x, 0xf423fu)).SampleLevel(H_Smp(64u), float2(mad(p9921, v337, p9923), mad(p9922, v339, p9924)), 0.0);
  }
  float4 v9953 = 0.0;
  if (!v9975 && v9947.x > 0.0)
  {
    float4 v9889 = Fload1(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (800u + v9884));
    p9919 = v9889.x;
    v9953 = H_2D(min(v9942.z, 0xf423fu)).SampleLevel(H_Smp(66u), float2((asfloat(v9929.z) * (p9919 * v337)), (asfloat(v9929.z) * (p9919 * v339))), 0.0);
  }
  float v9957 = mad(v5460, (p4474 - i.c2.w), i.c2.w);
  float v9961 = mad(p9927, mad(v9953.x, 2.0, (-1.0)), mad((p9926 - p9925), v9947.x, p9925));
  if ((v9929.y != 4785u))
  {
    p9968 = 0.0;
  }
  else
  {
    p9968 = saturate((8.0 * ((-0.125) + v9957)));
  }
  float v9971 = saturate((20.0 * v9947.x));
  float v9972 = (0.5 - v9868);
  float v9976 = max(0.0, mad(p9968, 2.0, (-1.0)));
  float v9978 = (asfloat(v9929.x) * v9957);
  float4 v9984 = Fload2(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (500u + v9884));
  float4 v9987 = Fload4(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (536u + v9884));
  float4 v9992 = Fload4(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (764u + v9884));
  float4 v9997 = Fload2(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (780u + v9884));
  p10023 = v9984.x;
  p10024 = v9984.y;
  p10026 = v9987.y;
  p10027 = v9987.z;
  p10028 = v9987.w;
  p10029 = v9992.x;
  p10030 = v9992.y;
  p10031 = v9992.z;
  p10032 = v9992.w;
  p10033 = v9997.x;
  p10034 = v9997.y;
  float v10042 = (p9861 + (-f16tof32((asuint(p10023) >> 16u))));
  float v10048 = f16tof32((asuint(p10027) & 65535u));
  float4 v10056 = 0.0;
  if (!v9975)
  {
    p10025 = v9987.x;
    v10056 = H_2D(min(Uload1(t252, (v24 + 392u)).x, 0xf423fu)).SampleLevel(H_Smp(66u), float2(mad(p10025, v337, 0.5), mad(p10025, v339, 0.5)), 0.0);
  }
  float v10059 = (1.0 / (1.0 - p10026));
  float v10063 = (v9869 - p10029);
  float v10064 = (v9869 - p10030);
  float v10067 = f16tof32((asuint(p10028) & 65535u));
  float v10068 = (1.0 / (1.0 - p10030));
  float v10077 = (1.0 / (1.0 - p10029));
  float v10080 = saturate((p10034 * v9972));
  float v10082 = f16tof32((asuint(p10024) >> 16u));
  float v10084 = (0.50392157 + (-v10082));
  float v10092 = asfloat((isinf(v10068) ? (0x7fffffffu & asuint(v10068)) : asuint(v10068)));
  float v10099 = asfloat((isinf(v10077) ? (0x7fffffffu & asuint(v10077)) : asuint(v10077)));
  float v10107 = max(saturate((v10099 * v10063)), (v10080 * saturate((v10092 * v10064))));
  float v10116 = (max(min(v10056.y, v10048), min(max(v10056.y, v10048), f16tof32((asuint(p10027) >> 16u)))) - p10026);
  float v10117 = (saturate((5.0 * v10042)) * max(min(v10056.x, v10067), min(max(v10056.x, v10067), f16tof32((asuint(p10028) >> 16u)))));
  float v10118 = asfloat((isinf(v10059) ? (0x7fffffffu & asuint(v10059)) : asuint(v10059)));
  float v10124 = saturate((v10118 * v10116));
  float v10125 = (v10117 * v10084);
  float v10135 = (mad(mad((-v10124), v10124, sqrt(v10124)), p9968, (v10124 * v10124)) * saturate((mad(p9920, (v9976 * v10124), v9961) * v9971)));
  float v10136 = (v10135 * v10107);
  if ((4785u == v9929.y))
  {
    float v10142 = (asfloat(v9929.x) * saturate((1.3333334 * ((-0.25) + v9957))));
    if ((0.125 >= v9957))
    {
      float v10147 = saturate((8.0 * v9957));
      float4 v10150 = Fload1(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (860u + v9884));
      float v10154 = f16tof32((asuint(v10150.x) >> 16u));
      float v10158 = (((-1.0) + v10147) + f16tof32(asuint(v10150.x)));
      float4 v10159 = H_2D(min(v9942.z, 0xf423fu)).SampleLevel(H_Smp(66u), float2((v10154 * v337), (v10154 * v339)), 0.0);
      float v10163 = (1.0 / f16tof32((asuint(v10150.x) & 65535u)));
      float v10168 = asfloat((isinf(v10163) ? (0x7fffffffu & asuint(v10163)) : asuint(v10163)));
      float v10177 = max(v10147, saturate(mad(v10159.x, saturate((v10168 * v10158)), v10147)));
      p10179 = v10177;
    }
    else
    {
      p10179 = 1.0;
    }
    p10181 = p10179;
    p10182 = v10142;
  }
  else
  {
    p10181 = 1.0;
    p10182 = v9978;
  }
  float v10186 = (v5090 - p10033);
  float v10187 = (1.0 / (1.0 - p10033));
  float v10190 = (v5095 - p9862);
  float v10191 = (v5104 - p9863);
  float v10193 = saturate(((p10031 + saturate(mad(v5090, 64.0, (-63.0)))) * p10032));
  float v10194 = (v5090 - p9861);
  uint v10195 = (0x7fffffffu & asuint(v10187));
  uint v10200 = (Uload1(t252, (v34 + 20u)).x << 4u);
  uint v10203 = (((Uload1(t252, (v24 + 200u)).x & Uload1(t252, (v34 + 8u)).x) & Uload1(t252, (v34 + 20u)).x) & Uload1(t252, (v24 + 220u)).x);
  bool v10211 = ((int)Uload1(t252, (v34 + 20u)).x < (int)0u);
  float4 v10223 = Fload4(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (v9884 + 824u));
  float4 v10228 = Fload1(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (840u + v9884));
  float4 v10230 = Fload2(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (852u + v9884));
  float4 v10233 = Fload1(H_Raw(min((v9874 ? 0x9423fu : Uload1(t252, (v24 + 200u)).x), 0xf423fu)), (352u + v9884));
  float4 v10235 = Fload1(H_Raw(min((v4862 ? 0x9423fu : Uload1(t252, (v34 + 8u)).x), 0xf423fu)), (12u + v4872));
  float4 v10237 = Fload2(H_Raw(min((v10211 ? 0x9423fu : Uload1(t252, (v34 + 20u)).x), 0xf423fu)), (68u + (v10211 ? v10200 : Uload1(t253, (min(Uload1(t252, (v34 + 20u)).x, 0x1fffffu) << 2u)).x)));
  float4 v10240 = Fload1(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1520u + v7894));
  p10274 = v10223.w;
  p10275 = v10223.x;
  p10276 = v10223.y;
  p10277 = v10223.z;
  p10278 = v10228.x;
  p10279 = v10230.x;
  p10280 = v10230.y;
  p10281 = v10233.x;
  p10282 = v10235.x;
  p10283 = v10237.x;
  p10284 = v10237.y;
  p10285 = v10240.x;
  float v10290 = asfloat((isinf(v10187) ? v10195 : asuint(v10187)));
  float v10299 = (1.0 / p10278);
  float v10303 = (-f16tof32(asuint(p10280)));
  float v10305 = (p10182 - p10277);
  float v10306 = (p10182 - p10276);
  float v10307 = (1.0 / p10274);
  float v10308 = (1.0 / (f16tof32((asuint(p10280) >> 16u)) + v10303));
  float v10318 = f16tof32(asuint(p10279));
  float v10327 = (saturate((v10305 * v10299)) + v10303);
  float v10332 = mad((f16tof32((asuint(p10279) >> 16u)) + (-v10318)), saturate((v10306 * v10307)), v10318);
  float v10335 = saturate(max(f16tof32((asuint(p10279) & 65535u)), v10332));
  float v10336 = asfloat((isinf(v10308) ? (0x7fffffffu & asuint(v10308)) : asuint(v10308)));
  float v10343 = (v10084 * v10335);
  uint v10344 = QuadReadAcrossX(0u);
  float v10346 = saturate((p10275 * saturate((v10336 * v10327))));
  float v10353 = (max(v10193, (v10080 * saturate((v10290 * v10186)))) * mad(mad(v10335, (-v10084), v10346), v10346, v10343));
  float v10360 = min(p10181, max((v9975 ? 0.0 : v10136), v10353));
  float v10362 = (0.003921569 * (float)(asuint(p10282) & 255u));
  float v10363 = (float)((asuint(p10285) + 19u) & 63u);
  bool v10364 = (ubfe(1u, 11u, asuint(p10282)) == 1u);
  float v10373 = saturate(((mad(v10360, v9870, (-0.50392157)) + v10082) * 2.0));
  float v10377 = mad(v10373, v10190, p9862);
  float v10378 = mad(v10373, v10191, p9863);
  float v10379 = mad(v10373, v10194, p9861);
  float v10382 = max(saturate(max(saturate((max((v9975 ? 0.0 : v10125), v10343) * p10181)), (v10360 * v9870))), (v10364 ? 0.0 : (v10362 * v10084)));
  float v10388 = (1.0 / i.t14.w);
  uint v10392 = QuadReadAcrossY(v10344);
  float v10393 = frac(mad(0.06711056, mad(5.588238, v10363, i.pos.x), (0.00583715 * mad(5.588238, v10363, i.pos.y))));
  float v10401 = inv_len(mad(v10379, v10379, mad(v10378, v10378, (v10377 * v10377))));
  float v10406 = (i.t14.x * v10388);
  float v10410 = (i.t14.y * v10388);
  float v10412 = (p10283 * 0.5);
  float v10413 = (p10284 * 0.5);
  float v10415 = min(max(mad((-saturate((((-10.0) * v10382) + 1.0))), max(p10281, (v10364 ? v10362 : 0.0)), v10382), (-1.0)), 1.0);
  float v10416 = frac((52.982918 * ((v10393 >= 1.0) ? 0.99999994 : v10393)));
  float v10418 = ((v10416 >= 1.0) ? 0.99999994 : v10416);
  float v10423 = mul_test(v10401, v10378);
  float v10427 = mul_test(v10401, v10377);
  float v10431 = mul_test(v10401, v10379);
  if ((v10344 != (0u - v10392)))
  {
    p10454 = ((0.0 < asfloat(p9626)) ? 1u : 0u);
    p10455 = (0u != p8152);
  }
  else
  {
    uint v10433 = QuadReadAcrossX(p9626);
    uint v10434 = QuadReadAcrossX(p8152);
    float v10437 = (asfloat(v10433) + asfloat(p9626));
    uint v10439 = (v10434 + p8152);
    uint v10440 = QuadReadAcrossY(asuint(v10437));
    uint v10441 = QuadReadAcrossY(v10439);
    p10454 = ((0.0 < (v10437 + asfloat(v10440))) ? 1u : 0u);
    p10455 = (v10439 != (0u - v10441));
  }
  float v10461 = (1.0 / ((abs(v10427) + abs(v10423)) + abs(v10431)));
  float v10462 = ddx_fine(v10427);
  float v10463 = QuadReadLaneAt(v10462, 0u);
  float v10464 = ddy_fine(v10427);
  float v10465 = QuadReadLaneAt(v10464, 0u);
  float4 v10467 = Fload1(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1568u + v7894));
  float v10469 = ddx_fine(v10423);
  float v10470 = QuadReadLaneAt(v10469, 0u);
  float v10472 = ddy_fine(v10423);
  float v10473 = QuadReadLaneAt(v10472, 0u);
  float v10475 = ddx_fine(v10431);
  float v10476 = QuadReadLaneAt(v10475, 0u);
  float v10477 = ddy_fine(v10431);
  float v10478 = QuadReadLaneAt(v10477, 0u);
  float v10486 = saturate((v10431 * (-v10461)));
  float v10500 = (mad(v10478, v10478, mad(v10473, v10473, (v10465 * v10465))) + mad(v10476, v10476, mad(v10470, v10470, (v10463 * v10463))));
  float v10506 = mad(v10423, v10461, ((0.0 <= mul_test(v10461, v10423)) ? v10486 : (-v10486)));
  float v10510 = mad(v10427, v10461, ((0.0 <= mul_test(v10461, v10427)) ? v10486 : (-v10486)));
  uint v10512 = ((0u != p10454) ? 5u : 0u);
  uint v10515 = (uint)mad(2047.5, v10506, 2047.5);
  uint v10519 = (((uint)mad(2047.5, v10510, 2047.5) << 12u) | v10515);
  float v10527 = (0.003921569 * (float)(v10515 & 255u));
  float v10528 = (0.003921569 * (float)ubfe(8u, 8u, v10519));
  float v10529 = (0.003921569 * (float)ubfe(8u, 16u, v10519));
  float v10531 = saturate((1.0 - (sqrt(min(0.18, ((0.15915494 * v10500) * (v10467.x + 1.0)))) + v9377)));
  uint v10532 = ((0u != p10454) ? p9626 : 0u);
  if (p10455)
  {
    float v10544 = (float)((((uint)(15.0 * saturate(mad(0.13333334, v10418, ((-0.06666667) + asfloat(p9626))))) << 4u) | p8152) & 255u);
    p10552 = ((0u != p10454) ? 27u : 26u);
    p10553 = asuint(((0u != p10454) ? (0.003921569 * v10544) : (0.003921569 * (float)p8152)));
  }
  else
  {
    p10552 = v10512;
    p10553 = v10532;
  }
  float4 v10561 = Fload2(H_Raw(min((v7884 ? 0x9423fu : Uload1(t252, (v24 + 220u)).x), 0xf423fu)), (1728u + v7894));
  float v10565 = (max(max(v7792, v7767), v7793) - v10561.x);
  float v10566 = mad(v10418, 0.007843138, (-0.003921569));
  float v10567 = (1.0 / (v10561.y - v10561.x));
  float v10572 = (1.0 / (2.879521 * p7920));
  float v10574 = asfloat((isinf(v10567) ? (0x7fffffffu & asuint(v10567)) : asuint(v10567)));
  float v10589 = mul_zero(p9625, v10572);
  o.o0.x = v7792;
  o.o0.y = v7767;
  o.o0.z = v7793;
  o.o0.w = (0.003921569 * (float)p10552);
  o.o1.x = v10531;
  o.o1.y = v10527;
  o.o1.z = v10528;
  o.o1.w = v10529;
  float v10600 = sqrt((1.0 - sqrt(mad((-saturate((v10574 * v10565))), v8121, 1.0))));
  float v10606 = saturate(mad(asfloat(((0x80000000u & asuint(v10589)) | (0x7fffffffu & asuint(sqrt(abs(v10589)))))), 0.5, 0.5));
  o.o2.x = v10600;
  o.o2.y = v10600;
  o.o2.z = v10600;
  o.o2.w = asfloat(((0u != p10552) ? p10553 : 0x3f000000u));
  o.o3.x = saturate((v10606 + v10566));
  o.o3.y = saturate((v10566 + v10415));
  o.o3.z = 1.0;
  o.o3.w = 1.0;
  o.o4.x = ((v10406 - i.pos.x) + v10412);
  o.o4.y = ((v10410 - i.pos.y) + v10413);
  return o;
}
