// b48d48f8304e5bd3, compute: CS_ScreenProbe_RayMiss, the light of the screen probes' rays that hit nothing: the primary
// cache's where the place lies within its cascades, else the sky's with its air and fog, and the distance kept for it.
//
// TENSOR: for the runs whose primary cache keeps the depth 0 in every texel (the neutral gather,
// `crate::shader_replace::primary_gather_neutral_enabled`), and for those alone: `PROBE_MISS` there. A stored depth of 0 is
// nearer than every place that asks, so a cell's light has no weight and both lookups (each eight cells: a depth gather,
// a light and a depth sample) give 0. The exception is the title's own: a probe with bit 26 of its first dword and
// without bit 28 gives its first lookup a least visibility of 0.001 and divides it away again. Such a probe asks as ever.
//
// The text is the translation's, turned into HLSL by machine (its numbers are the names); by hand, at `floor_on` and
// `share_on`: the first lookup, its walk of the cascades and the eight cells its rooms are found from are left to the
// probes with that floor, the second lookup is out, and the walks its share is found from are left to the probes that
// have one (bit 29). Everything after them is as it was.
cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
ByteAddressBuffer t252 : register(t252, space1);
ByteAddressBuffer t253 : register(t253, space1);
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);
SamplerState s4 : register(s4, space0);
SamplerComparisonState s5 : register(s5, space0);
Texture1D<float4> H_1D(uint i) { Texture1D<float4> t = ResourceDescriptorHeap[i]; return t; }
Texture2D<float4> H_2D(uint i) { Texture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
Texture3D<uint4> H_3Du(uint i) { Texture3D<uint4> t = ResourceDescriptorHeap[i]; return t; }
Texture2DArray<float4> H_2DA(uint i) { Texture2DArray<float4> t = ResourceDescriptorHeap[i]; return t; }
TextureCube<float4> H_Cube(uint i) { TextureCube<float4> t = ResourceDescriptorHeap[i]; return t; }
Buffer<float4> H_Buf(uint i) { Buffer<float4> t = ResourceDescriptorHeap[i]; return t; }
RWBuffer<float4> H_RWBuf(uint i) { RWBuffer<float4> t = ResourceDescriptorHeap[i]; return t; }
ByteAddressBuffer H_Raw(uint i) { ByteAddressBuffer t = ResourceDescriptorHeap[i]; return t; }
uint4 dims(Texture1D<float4> t, uint m) { uint4 d = 0; t.GetDimensions(m, d.x, d.w); return d; }
uint4 Uload1(ByteAddressBuffer b, uint o) { return uint4(b.Load(o), 0, 0, 0); }
uint4 Uload2(ByteAddressBuffer b, uint o) { return uint4(b.Load2(o), 0, 0); }
uint4 Uload3(ByteAddressBuffer b, uint o) { return uint4(b.Load3(o), 0); }
float4 Fload1(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load(o), 0, 0, 0)); }
float4 Fload2(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load2(o), 0, 0)); }
float4 Fload3(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load3(o), 0)); }
float4 Fload4(ByteAddressBuffer b, uint o) { return asfloat(b.Load4(o)); }
uint ubfe(uint w, uint o, uint v) { return (v >> o) & ((1u << w) - 1u); }
uint ibfe(uint w, uint o, uint v) { return uint(int(v << (32u - w - o)) >> (32u - w)); }
float times(float a, float b) { precise float p = a * b; return select(or(a == 0.0f, b == 0.0f), 0.0f, p); }
uint2 umul64(uint a, uint b) { uint64_t p = uint64_t(a) * uint64_t(b); return uint2(uint(p >> 32), uint(p)); }

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID)
{
  uint p76 = 0, p77 = 0, p78 = 0, p469 = 0, p480 = 0, p481 = 0, p482 = 0, p510 = 0, p558 = 0, p559 = 0, p581 = 0, p641 = 0, p642 = 0, p673 = 0, p674 = 0, p706 = 0, p707 = 0, p737 = 0, p738 = 0, p770 = 0, p771 = 0, p801 = 0, p802 = 0, p833 = 0, p834 = 0, p864 = 0, p865 = 0, p874 = 0, p875 = 0, p897 = 0, p1058 = 0, p1059 = 0, p1060 = 0, p1061 = 0, p1062 = 0, v1072 = 0, v1073 = 0, v1074 = 0, p1087 = 0, p1191 = 0, p1469 = 0, p1494 = 0, p1560 = 0, p1561 = 0, p1562 = 0, p1563 = 0, p1564 = 0, v1574 = 0, v1575 = 0, v1576 = 0, p1645 = 0, p1909 = 0, p1934 = 0, p2001 = 0, p2193 = 0, p2194 = 0, p2197 = 0, p2198 = 0, p2593 = 0, p2594 = 0, p2874 = 0, p3330 = 0, p3352 = 0, p3353 = 0, p4313 = 0, p4335 = 0, p4349 = 0, p5389 = 0, p5411 = 0, p5412 = 0, p5413 = 0, p5443 = 0, p5462 = 0, p5465 = 0, p5471 = 0, p5475 = 0, p5902 = 0, p5903 = 0, p6963 = 0, p7574 = 0, p7941 = 0, p7942 = 0, p7943 = 0, p8214 = 0, p8224 = 0, p8225 = 0, p8318 = 0, p8319 = 0, p8350 = 0, p8351 = 0, p8370 = 0, p8371 = 0, p8390 = 0, p8391 = 0, p8858 = 0, p8883 = 0, p8945 = 0, p8946 = 0, p8948 = 0, p8949 = 0, p8950 = 0, p8955 = 0, p8956 = 0, p8958 = 0, p8959 = 0, p8960 = 0, p9177 = 0, p9178 = 0, p9199 = 0, p9203 = 0, p9204 = 0, p9206 = 0, p9207 = 0, p9250 = 0, p9251 = 0, p9252 = 0, p9253 = 0, p9254 = 0, p9255 = 0, p9304 = 0, p9305 = 0, p9331 = 0, p9332 = 0, p9333 = 0, p9344 = 0, p9345 = 0, p9375 = 0, p9376 = 0, p9377 = 0, p9394 = 0, p9395 = 0, p9424 = 0, p9425 = 0, p9522 = 0, p9523 = 0, v9537 = 0, p9545 = 0, v9557 = 0;
  float p560 = 0, p561 = 0, p562 = 0, p876 = 0, p877 = 0, p878 = 0, p1008 = 0, p1192 = 0, p1193 = 0, p1194 = 0, p1195 = 0, p1196 = 0, p1490 = 0, p1491 = 0, p1492 = 0, p1493 = 0, p1509 = 0, p1510 = 0, p1511 = 0, p1512 = 0, p1513 = 0, p1518 = 0, p1519 = 0, p1520 = 0, p1521 = 0, p1522 = 0, p1646 = 0, p1647 = 0, p1648 = 0, p1649 = 0, p1650 = 0, p1930 = 0, p1931 = 0, p1932 = 0, p1933 = 0, p1949 = 0, p1950 = 0, p1951 = 0, p1952 = 0, p1953 = 0, p1958 = 0, p1959 = 0, p1960 = 0, p1961 = 0, p1962 = 0, p1988 = 0, p1989 = 0, p1990 = 0, p1991 = 0, p1992 = 0, p2195 = 0, p2199 = 0, p2468 = 0, p2469 = 0, p2470 = 0, p2475 = 0, p2476 = 0, p2477 = 0, p2562 = 0, p2563 = 0, p2564 = 0, p2595 = 0, p2873 = 0, p3114 = 0, p3115 = 0, p3116 = 0, p3117 = 0, p3118 = 0, p3119 = 0, p3120 = 0, p3121 = 0, p3223 = 0, p3331 = 0, p3332 = 0, p3333 = 0, p3334 = 0, p3335 = 0, p3336 = 0, p3337 = 0, p3338 = 0, p3339 = 0, p3340 = 0, p3341 = 0, p3342 = 0, p3343 = 0, p3354 = 0, p3355 = 0, p3356 = 0, p3357 = 0, p3358 = 0, p3359 = 0, p3360 = 0, p3361 = 0, p3362 = 0, p3363 = 0, p3364 = 0, p3365 = 0, p3366 = 0, p3539 = 0, p3540 = 0, p3541 = 0, p3590 = 0, p3591 = 0, p3592 = 0, p3593 = 0, p3594 = 0, p3595 = 0, p3596 = 0, p3597 = 0, p3598 = 0, p3599 = 0, p3600 = 0, p3601 = 0, v3604 = 0, v3605 = 0, v3606 = 0, v3608 = 0, v3609 = 0, v3610 = 0, v3613 = 0, p3620 = 0, p3621 = 0, p3622 = 0, p3623 = 0, p3624 = 0, p3625 = 0, p3626 = 0, p3627 = 0, p3628 = 0, p3629 = 0, p3630 = 0, p3631 = 0, p3632 = 0, p3639 = 0, p3640 = 0, p3641 = 0, p3642 = 0, p3643 = 0, p3644 = 0, p3645 = 0, p3646 = 0, p3647 = 0, p3648 = 0, p3649 = 0, p3650 = 0, p3651 = 0, p3742 = 0, p3743 = 0, p3744 = 0, p3745 = 0, p3966 = 0, p3967 = 0, p3968 = 0, p4165 = 0, p4166 = 0, p4167 = 0, p4168 = 0, p4169 = 0, p4170 = 0, p4171 = 0, p4172 = 0, p4245 = 0, p4314 = 0, p4315 = 0, p4316 = 0, p4317 = 0, p4318 = 0, p4319 = 0, p4320 = 0, p4321 = 0, p4322 = 0, p4323 = 0, p4324 = 0, p4325 = 0, p4326 = 0, p4336 = 0, p4337 = 0, p4338 = 0, p4339 = 0, p4340 = 0, p4341 = 0, p4342 = 0, p4343 = 0, p4344 = 0, p4345 = 0, p4346 = 0, p4347 = 0, p4348 = 0, p4516 = 0, p4517 = 0, p4518 = 0, p4564 = 0, p4565 = 0, p4566 = 0, p4567 = 0, p4568 = 0, p4569 = 0, p4570 = 0, p4571 = 0, p4572 = 0, p4573 = 0, p4574 = 0, p4575 = 0, v4578 = 0, v4579 = 0, v4580 = 0, v4582 = 0, v4583 = 0, v4584 = 0, v4587 = 0, p4594 = 0, p4595 = 0, p4596 = 0, p4597 = 0, p4598 = 0, p4599 = 0, p4600 = 0, p4601 = 0, p4602 = 0, p4603 = 0, p4604 = 0, p4605 = 0, p4606 = 0, p4613 = 0, p4614 = 0, p4615 = 0, p4616 = 0, p4617 = 0, p4618 = 0, p4619 = 0, p4620 = 0, p4621 = 0, p4622 = 0, p4623 = 0, p4624 = 0, p4625 = 0, p4704 = 0, p4705 = 0, p4706 = 0, p4707 = 0, p4928 = 0, p4929 = 0, p4930 = 0, p4997 = 0, p4998 = 0, p4999 = 0, p5000 = 0, p5001 = 0, p5002 = 0, p5025 = 0, p5026 = 0, p5027 = 0, p5028 = 0, p5029 = 0, p5030 = 0, p5056 = 0, p5057 = 0, p5058 = 0, p5239 = 0, p5240 = 0, p5241 = 0, p5242 = 0, p5243 = 0, p5244 = 0, p5256 = 0, p5257 = 0, p5258 = 0, p5259 = 0, p5260 = 0, p5261 = 0, p5290 = 0, p5291 = 0, p5292 = 0, p5293 = 0, p5294 = 0, p5295 = 0, p5444 = 0, p5445 = 0, p5446 = 0, p5472 = 0, p5473 = 0, p5474 = 0, p5847 = 0, p5904 = 0, v5948 = 0, p5956 = 0, p5967 = 0, p5985 = 0, p6730 = 0, p6261 = 0, p6262 = 0, p6732 = 0, p6751 = 0, p6752 = 0, p6753 = 0, p6754 = 0, p6766 = 0, p6767 = 0, p6768 = 0, p6777 = 0, p6778 = 0, p6779 = 0, p6784 = 0, p6785 = 0, p6786 = 0, p7143 = 0, p7144 = 0, p7145 = 0, p7146 = 0, p6861 = 0, p6862 = 0, p6863 = 0, p6864 = 0, p7079 = 0, p7159 = 0, p7160 = 0, p7575 = 0, p7576 = 0, p7577 = 0, p7578 = 0, p7614 = 0, p7615 = 0, p7616 = 0, p7617 = 0, p7618 = 0, p7619 = 0, p7755 = 0, p7756 = 0, p7757 = 0, p7758 = 0, p7759 = 0, p7760 = 0, p7935 = 0, p7936 = 0, p7937 = 0, p7938 = 0, p7939 = 0, p7940 = 0, p7944 = 0, p8215 = 0, p8216 = 0, p8217 = 0, p8226 = 0, p8227 = 0, p8320 = 0, p8321 = 0, p8348 = 0, p8349 = 0, p8352 = 0, p8369 = 0, p8372 = 0, p8373 = 0, p8386 = 0, p8387 = 0, p8388 = 0, p8389 = 0, p8785 = 0, p8786 = 0, p8809 = 0, p8810 = 0, p8811 = 0, p8820 = 0, p8821 = 0, p8844 = 0, p8845 = 0, p8846 = 0, p8859 = 0, p8884 = 0, p8942 = 0, p8943 = 0, p8944 = 0, p8947 = 0, p8952 = 0, p8953 = 0, p8954 = 0, p8957 = 0, p9107 = 0, p9108 = 0, p9109 = 0, p9110 = 0, p9111 = 0, p9112 = 0, p9174 = 0, p9175 = 0, p9176 = 0, p9179 = 0, p9180 = 0, p9181 = 0, p9200 = 0, p9201 = 0, p9202 = 0, p9205 = 0, p9247 = 0, p9248 = 0, p9249 = 0, p9483 = 0, p9645 = 0, p9646 = 0, p9647 = 0, p9650 = 0, p9651 = 0, p9652 = 0;
  uint4 v3 = ud[1u];
  uint v6 = ((v3.y >> 5u) << 2u);
  uint v12 = group.x;
  uint v13 = group.y;
  uint v14 = WaveGetLaneIndex();
  uint v16 = ((v12 << 5u) + v14);
  bool v20 = ((int)Uload1(t252, (v6 + 68u)).x < (int)0u);
  float4 v28 = Fload4(H_Raw(min(select(v20, 0x9423fu, Uload1(t252, (v6 + 68u)).x), 0xf423fu)), (select(v20, (Uload1(t252, (v6 + 68u)).x << 4u), 0u) + 64u));
  uint4 v35 = Uload3(t252, (v6 + 24u));
  float4 v41 = H_Buf(min(v35.z, 0xf423fu)).Load(min(((asuint(v28.w) * v3.z) + v13), 0x7ffffffu));
  uint v48 = min(asuint(v41.x), 0x7ffffffu);
  float4 v49 = H_Buf(min(v35.x, 0xf423fu)).Load(v48);
  if ((asuint(v49.x) > v16))
  {
    uint4 v56 = Uload2(t252, (v6 + 40u));
    float4 v61 = H_Buf(min(v56.x, 0xf423fu)).Load(v48);
    float4 v70 = H_Buf(min(v56.y, 0xf423fu)).Load(min((asuint(v61.x) + v16), 0x7ffffffu));
    p76 = (asuint(v70.x) >> 16u);
    p77 = (65535u & asuint(v70.x));
    p78 = (uint)(-1);
  }
  else
  {
    p76 = 0u;
    p77 = 0u;
    p78 = 0u;
  }
  if (((uint)(-1) == p78))
  {
    uint v83 = ((v3.x >> 5u) << 2u);
    bool v87 = ((int)Uload1(t252, (v83 + 196u)).x < (int)0u);
    uint4 v91 = Uload1(t253, (min(Uload1(t252, (v83 + 196u)).x, 0x1fffffu) << 2u));
    uint v96 = ((p77 << 7u) + p76);
    float4 v103 = H_Buf(min(Uload1(t252, (v83 + 28u)).x, 0xf423fu)).Load(v96);
    bool v110 = ((int)Uload1(t252, (v6 + 48u)).x < (int)0u);
    uint v117 = select(v110, (Uload1(t252, (v6 + 48u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v6 + 48u)).x, 0x1fffffu) << 2u)).x);
    float4 v123 = Fload3(H_Raw(min(select(v110, 0x9423fu, Uload1(t252, (v6 + 48u)).x), 0xf423fu)), min(((p77 * 12u) + v117), 0x7fffffc0u));
    bool v132 = ((int)Uload1(t252, (v6 + 36u)).x < (int)0u);
    uint v142 = select(v132, (Uload1(t252, (v6 + 36u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v6 + 36u)).x, 0x1fffffu) << 2u)).x);
    float4 v144 = Fload2(H_Raw(min(select(v132, 0x9423fu, Uload1(t252, (v6 + 36u)).x), 0xf423fu)), (76u + v142));
    float4 v148 = Fload4(H_Raw(min(select(v132, 0x9423fu, Uload1(t252, (v6 + 36u)).x), 0xf423fu)), (v142 + 32u));
    float4 v152 = Fload1(H_Raw(min(select(v132, 0x9423fu, Uload1(t252, (v6 + 36u)).x), 0xf423fu)), (48u + v142));
    uint v157 = (8191u & asuint(v123.x));
    float v165 = mad(0.007843138f, (float)(asuint(v123.z) & 255u), (-1.0f));
    float v166 = mad(0.007843138f, (float)ubfe(8u, 16u, asuint(v123.z)), (-1.0f));
    float v168 = mad(0.00024417043f, (float)(8191u & asuint(v103.x)), (-1.0f));
    uint v171 = (asuint(v123.x) >> 26u);
    // By hand: the flags are v171. A least visibility for the first lookup, and a share found by the place.
    bool floor_on = (v171 & 5u) == 1u;
    bool share_on = (v171 & 8u) != 0u;
    bool need_at = floor_on | share_on;
    float v172 = mad(0.00024417043f, (float)ubfe(13u, 13u, asuint(v103.x)), (-1.0f));
    float v176 = mad((v144.x + v144.x), (0.5f + (float)v157), (-1.0f));
    uint v177 = ubfe(13u, 13u, asuint(v123.x));
    float v181 = ((1.0f - abs(v168)) - abs(v172));
    float v184 = (1.0f - abs(v181));
    float v187 = mad((-(v144.y + v144.y)), (0.5f + (float)v177), 1.0f);
    float4 v191 = Fload4(H_Raw(min(select(v132, 0x9423fu, Uload1(t252, (v6 + 36u)).x), 0xf423fu)), (16u + v142));
    float v198 = (mad(v148.z, v176, mad(v187, v148.w, v152.x)) * v123.y);
    float v205 = (mad(v191.x, v176, mad(v187, v191.y, v191.z)) * v123.y);
    float v206 = (mad(v191.w, v176, mad(v187, v148.x, v148.y)) * v123.y);
    float v207 = mad(0.007843138f, (float)ubfe(8u, 8u, asuint(v123.z)), (-1.0f));
    float v211 = rsqrt(mad(v166, v166, mad(v165, v165, (v207 * v207))));
    float v216 = times(v211, v165);
    float v220 = times(v211, v207);
    float v224 = times(v166, v211);
    float v233 = select(((0.0f < v184) | (0.0f > v184)), (asfloat((0x7fffffffu & asuint(v172))) - asfloat((0x7fffffffu & asuint(v168)))), v166);
    float v234 = mad(v233, select(((0.0f < v184) | (0.0f > v184)), (1.0f / v184), 0.0f), 1.0f);
    float v238 = select(((0.0f < v184) | (0.0f > v184)), select((v234 == 0.0f), 0.0f, (0.7853982f * v234)), 0.0f);
    uint v249 = (2u & v171);
    float v251 = mad(v238, 0.15915494f, (-trunc(select((v238 == 0.0f), 0.0f, (0.15915494f * v238)))));
    float v252 = mad((-v184), v184, 1.0f);
    float v256 = ((v251 - round(v251)) * 6.2831855f);
    float v257 = cos(v256);
    float v260 = (sqrt(mad((-v184), v184, 2.0f)) * v184);
    float4 v267 = H_2D(min(Uload1(t252, (v83 + 380u)).x, 0xf423fu)).Load(uint3(v157, v177, 0u));
    float v270 = sin(v256);
    float v275 = select((0.0f > v181), (-abs(v252)), asfloat((0x7fffffffu & asuint(v252))));
    float v284 = select((0.0f > v168), (-abs(v257)), asfloat((0x7fffffffu & asuint(v257))));
    float v288 = (v284 * v260);
    float v293 = select((0.0f > v172), (-abs(v270)), asfloat((0x7fffffffu & asuint(v270))));
    bool v294 = (1u == ubfe(1u, 26u, asuint(v123.x)));
    uint v295 = select((1u == ubfe(1u, 2u, v171)), 8191u, 0u);
    float v296 = (v293 * v260);
    uint v303 = (((uint)(255.0f * v267.w) << 8u) | (uint)(255.0f * v267.z));
    if ((65535u != v303))
    {
      uint v308 = ((v303 * 48u) + 12u);
      float4 v315 = Fload1(H_Raw(min(select(v87, 0x9423fu, Uload1(t252, (v83 + 196u)).x), 0xf423fu)), min(max(v308, (v308 + select(v87, (Uload1(t252, (v83 + 196u)).x << 4u), v91.x))), 0x7fffffc0u));
      uint v319 = ((asuint(v315.x) >> 16u) << 5u);
      bool v324 = ((int)Uload1(t252, (v83 + 32u)).x < (int)0u);
      uint v331 = select(v324, (Uload1(t252, (v83 + 32u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 32u)).x, 0x1fffffu) << 2u)).x);
      float4 v337 = Fload1(H_Raw(min(select(v324, 0x9423fu, Uload1(t252, (v83 + 32u)).x), 0xf423fu)), min(((v319 + 8u) + v331), 0x7fffffc0u));
      uint v340 = (asuint(v337.x) >> 21u);
      uint v342 = (asuint(v337.x) >> 8u);
      uint v343 = select((2047u == v340), v342, v340);
      if (2047u == v340)
      {
        p469 = v343;
      }
      else
      {
        float v347 = mad(v198, v198, mad(v205, v205, (v206 * v206)));
        uint v349 = (v343 * 20u);
        bool v354 = ((int)Uload1(t252, (v83 + 164u)).x < (int)0u);
        uint v361 = select(v354, (Uload1(t252, (v83 + 164u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 164u)).x, 0x1fffffu) << 2u)).x);
        float4 v367 = Fload1(H_Raw(min(select(v354, 0x9423fu, Uload1(t252, (v83 + 164u)).x), 0xf423fu)), min(((v349 + 16u) + v361), 0x7fffffc0u));
        float4 v372 = Fload4(H_Raw(min(select(v354, 0x9423fu, Uload1(t252, (v83 + 164u)).x), 0xf423fu)), min((v349 + v361), 0x7fffffc0u));
        float v378 = rsqrt(v347);
        float v381 = (0.05f * saturate((0.03125f * sqrt(v347))));
        float v405 = (v372.y - mad(v381, (-times(v378, v206)), v206));
        float v406 = (v372.x - mad(v381, (-times(v378, v205)), v205));
        float v407 = (v372.z - mad(v381, (-times(v378, v198)), v198));
        float v408 = mad(0.000030518044f, (float)(asuint(v367.x) & 65535u), (-1.0f));
        float v409 = mad(0.000030518044f, (float)(asuint(v367.x) >> 16u), (-1.0f));
        float v416 = ((1.0f - abs(v408)) - abs(v409));
        float v419 = saturate((-v416));
        float v423 = (select((0.0f <= v409), (-v419), v419) + v409);
        float v426 = (select((0.0f <= v408), (-v419), v419) + v408);
        float v429 = rsqrt(mad(v416, v416, mad(v426, v426, (v423 * v423))));
        float v430 = rsqrt(mad(v407, v407, mad(v406, v406, (v405 * v405))));
        float v435 = times(v423, v429);
        float v444 = times(v405, v430);
        float v462 = mad(times(v406, v430), times(v426, v429), times(v444, v435));
        float v463 = mad(times(v407, v430), times(v429, v416), v462);
        if ((0.0f <= v463))
        {
          p469 = v342;
        }
        else
        {
          p469 = asuint(v372.w);
        }
      }
      float4 v473 = Fload1(H_Raw(min(select(v324, 0x9423fu, Uload1(t252, (v83 + 32u)).x), 0xf423fu)), min(((v319 + 24u) + v331), 0x7fffffc0u));
      p480 = ubfe(1u, 18u, asuint(v473.x));
      p481 = ubfe(1u, 23u, asuint(v473.x));
      p482 = (8191u & p469);
    }
    else
    {
      p480 = 0u;
      p481 = 0u;
      p482 = v295;
    }
    float4 v492 = H_Buf(min(Uload1(t252, (v6 + 16u)).x, 0xf423fu)).Load((3u * v96));
    float4 v495 = H_Buf(min(Uload1(t252, (v6 + 16u)).x, 0xf423fu)).Load((v96 * 3u + 2u));
    bool v501 = (0u == (0x10000000u & asuint(v495.x)));
    if (v501)
    {
      p510 = select(((1u == ubfe(1u, 4u, v171)) & (0u != p480)), 1u, 0u);
    }
    else
    {
      p510 = p480;
    }
    uint v513 = select((0u != select(v501, p510, 1u)), 8189u, p482);
    bool v517 = ((int)Uload1(t252, (v6 + 72u)).x < (int)0u);
    uint v520 = select(v517, (Uload1(t252, (v6 + 72u)).x << 4u), 0u);
    float4 v525 = Fload1(H_Raw(min(select(v517, 0x9423fu, Uload1(t252, (v6 + 72u)).x), 0xf423fu)), (v520 + 160u));
    bool v530 = ((int)Uload1(t252, (v83 + 112u)).x < (int)0u);
    uint v540 = select(v530, (Uload1(t252, (v83 + 112u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 112u)).x, 0x1fffffu) << 2u)).x);
    float4 v542 = Fload4(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1200u + v540));
    float4 v548 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1292u + v540));
    float v550 = mad(v525.x, v296, v206);
    float v551 = mad(v525.x, v288, v205);
    float v552 = mad(v525.x, v275, v198);
    uint v556 = (1836u + v540);
    p558 = 0u;
    p559 = 0u;
    p560 = mad(v542.w, v550, v542.y);
    p561 = mad(v548.x, v552, v542.z);
    p562 = mad(v542.w, v551, v542.x);
    [loop] for (;;) // 557
    {
      if (select(((abs(p561) > 1.0f) | (abs(p560) > 1.0f)), false, !(abs(p562) > 1.0f)))
      {
        p581 = 0u;
      }
      else
      {
        float4 v573 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v556);
        p581 = select(((asuint(v573.x) + (uint)(-1)) > p559), (uint)(-1), 0u);
      }
      bool g_582 = floor_on & ((uint)(-1) == p581);
      if (g_582)
      {
        uint v9834 = (p559 + 1u);
        uint v9835 = (v9834 << 4u);
        uint v9836 = (v9835 + 1200u);
        uint v9837 = (v9835 + 1292u);
        float4 v9841 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9836, (v9836 + v540)), 0x7fffffc0u));
        uint v9843 = (v9835 + 1204u);
        float4 v9847 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9843, (v9843 + v540)), 0x7fffffc0u));
        uint v9849 = (v9835 + 1208u);
        float4 v9853 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9849, (v9849 + v540)), 0x7fffffc0u));
        uint v9855 = (v9835 + 1212u);
        float4 v9859 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9855, (v9855 + v540)), 0x7fffffc0u));
        float4 v9864 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9837, (v9837 + v540)), 0x7fffffc0u));
        p558 = (p558 + 1u);
        p559 = v9834;
        p560 = mad(v9859.x, v550, v9847.x);
        p561 = mad(v9864.x, v552, v9853.x);
        p562 = mad(v9859.x, v551, v9841.x);
        continue;
      }
      else
      {
        break;
      }
    }
    float4 v591 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1032u + v540));
    float v601 = (float)asuint(v591.x);
    float v604 = (float)asuint(v591.y);
    uint v609 = (uint)(int)mad(v601, mad(p562, 0.5f, 0.5f), (-0.5f));
    uint v610 = (uint)(int)mad(v601, mad(p560, 0.5f, 0.5f), (-0.5f));
    uint v611 = (uint)(int)mad(v604, mad(p561, 0.5f, 0.5f), (-0.5f));
    uint v612 = (v610 | v609);
    uint v613 = (((asuint(v591.x) * (uint)(int)(float)p559) * asuint(v591.x)) * asuint(v591.y));
    if (((int)(uint)(-1) < (int)(v612 | v611)))
    {
      bool g_622 = !floor_on | ((asuint(v591.y) <= v611) | ((asuint(v591.x) <= v610) | (asuint(v591.x) <= v609)));
      if (g_622)
      {
        p641 = (uint)(-1);
        p642 = 0u;
      }
      else
      {
        float4 v631 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v611 + v613) + (asuint(v591.y) * v610)) + ((asuint(v591.y) * v609) * asuint(v591.x))), 0x7ffffffu));
        uint v635 = ubfe(12u, 17u, asuint(v631.x));
        bool v636 = (0u == (0x20000000u & asuint(v631.x)));
        p641 = select(v636, v635, (uint)(-1));
        p642 = select(v636, v635, 0u);
      }
    }
    else
    {
      p641 = (uint)(-1);
      p642 = 0u;
    }
    uint v643 = (1u + v611);
    if (((int)(uint)(-1) < (int)(v612 | v643)))
    {
      bool g_652 = !floor_on | ((asuint(v591.y) <= v643) | ((asuint(v591.x) <= v610) | (asuint(v591.x) <= v609)));
      if (g_652)
      {
        p673 = p641;
        p674 = p642;
      }
      else
      {
        float4 v661 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v643 + v613) + (asuint(v591.y) * v610)) + ((asuint(v591.y) * v609) * asuint(v591.x))), 0x7ffffffu));
        bool v665 = (0u == (0x20000000u & asuint(v661.x)));
        uint v666 = ubfe(12u, 17u, asuint(v661.x));
        p673 = select(v665, min(p641, v666), p641);
        p674 = select(v665, max(p642, v666), p642);
      }
    }
    else
    {
      p673 = p641;
      p674 = p642;
    }
    uint v675 = (1u + v610);
    uint v676 = (v675 | v609);
    if (((int)(uint)(-1) < (int)(v676 | v611)))
    {
      bool g_685 = !floor_on | ((asuint(v591.y) <= v611) | ((asuint(v591.x) <= v675) | (asuint(v591.x) <= v609)));
      if (g_685)
      {
        p706 = p673;
        p707 = p674;
      }
      else
      {
        float4 v694 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v611 + v613) + (asuint(v591.y) * v675)) + ((asuint(v591.y) * v609) * asuint(v591.x))), 0x7ffffffu));
        bool v698 = (0u == (0x20000000u & asuint(v694.x)));
        uint v699 = ubfe(12u, 17u, asuint(v694.x));
        p706 = select(v698, min(p673, v699), p673);
        p707 = select(v698, max(p674, v699), p674);
      }
    }
    else
    {
      p706 = p673;
      p707 = p674;
    }
    if (((int)(uint)(-1) < (int)(v676 | v643)))
    {
      bool g_716 = !floor_on | ((asuint(v591.y) <= v643) | ((asuint(v591.x) <= v675) | (asuint(v591.x) <= v609)));
      if (g_716)
      {
        p737 = p706;
        p738 = p707;
      }
      else
      {
        float4 v725 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v643 + v613) + (asuint(v591.y) * v675)) + ((asuint(v591.y) * v609) * asuint(v591.x))), 0x7ffffffu));
        bool v729 = (0u == (0x20000000u & asuint(v725.x)));
        uint v730 = ubfe(12u, 17u, asuint(v725.x));
        p737 = select(v729, min(p706, v730), p706);
        p738 = select(v729, max(p707, v730), p707);
      }
    }
    else
    {
      p737 = p706;
      p738 = p707;
    }
    uint v739 = (1u + v609);
    uint v740 = (v610 | v739);
    if (((int)(uint)(-1) < (int)(v740 | v611)))
    {
      bool g_749 = !floor_on | ((asuint(v591.y) <= v611) | ((asuint(v591.x) <= v610) | (asuint(v591.x) <= v739)));
      if (g_749)
      {
        p770 = p737;
        p771 = p738;
      }
      else
      {
        float4 v758 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v611 + v613) + (asuint(v591.y) * v610)) + ((asuint(v591.y) * v739) * asuint(v591.x))), 0x7ffffffu));
        bool v762 = (0u == (0x20000000u & asuint(v758.x)));
        uint v763 = ubfe(12u, 17u, asuint(v758.x));
        p770 = select(v762, min(p737, v763), p737);
        p771 = select(v762, max(p738, v763), p738);
      }
    }
    else
    {
      p770 = p737;
      p771 = p738;
    }
    if (((int)(uint)(-1) < (int)(v740 | v643)))
    {
      bool g_780 = !floor_on | ((asuint(v591.y) <= v643) | ((asuint(v591.x) <= v610) | (asuint(v591.x) <= v739)));
      if (g_780)
      {
        p801 = p770;
        p802 = p771;
      }
      else
      {
        float4 v789 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v643 + v613) + (asuint(v591.y) * v610)) + ((asuint(v591.y) * v739) * asuint(v591.x))), 0x7ffffffu));
        bool v793 = (0u == (0x20000000u & asuint(v789.x)));
        uint v794 = ubfe(12u, 17u, asuint(v789.x));
        p801 = select(v793, min(p770, v794), p770);
        p802 = select(v793, max(p771, v794), p771);
      }
    }
    else
    {
      p801 = p770;
      p802 = p771;
    }
    uint v803 = (v675 | v739);
    if (((int)(uint)(-1) < (int)(v803 | v611)))
    {
      bool g_812 = !floor_on | ((asuint(v591.y) <= v611) | ((asuint(v591.x) <= v675) | (asuint(v591.x) <= v739)));
      if (g_812)
      {
        p833 = p801;
        p834 = p802;
      }
      else
      {
        float4 v821 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v611 + v613) + (asuint(v591.y) * v675)) + ((asuint(v591.y) * v739) * asuint(v591.x))), 0x7ffffffu));
        bool v825 = (0u == (0x20000000u & asuint(v821.x)));
        uint v826 = ubfe(12u, 17u, asuint(v821.x));
        p833 = select(v825, min(p801, v826), p801);
        p834 = select(v825, max(p802, v826), p802);
      }
    }
    else
    {
      p833 = p801;
      p834 = p802;
    }
    if (((int)(uint)(-1) < (int)(v803 | v643)))
    {
      bool g_843 = !floor_on | ((asuint(v591.y) <= v643) | ((asuint(v591.x) <= v675) | (asuint(v591.x) <= v739)));
      if (g_843)
      {
        p864 = p833;
        p865 = p834;
      }
      else
      {
        float4 v852 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min((((v643 + v613) + (asuint(v591.y) * v675)) + ((asuint(v591.y) * v739) * asuint(v591.x))), 0x7ffffffu));
        bool v856 = (0u == (0x20000000u & asuint(v852.x)));
        uint v857 = ubfe(12u, 17u, asuint(v852.x));
        p864 = select(v856, min(p833, v857), p833);
        p865 = select(v856, max(p834, v857), p834);
      }
    }
    else
    {
      p864 = p833;
      p865 = p834;
    }
    float v866 = mad(v542.w, v206, v542.y);
    float v868 = mad(v542.w, v205, v542.x);
    float v870 = mad(v548.x, v198, v542.z);
    uint v872 = select((1u == ubfe(1u, 2u, v171)), p864, p865);
    p874 = 0u;
    p875 = 0u;
    p876 = v870;
    p877 = v866;
    p878 = v868;
    [loop] for (;;) // 873
    {
      if (select(((abs(p876) > 1.0f) | (abs(p878) > 1.0f)), false, !(abs(p877) > 1.0f)))
      {
        p897 = 0u;
      }
      else
      {
        float4 v889 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v556);
        p897 = select(((asuint(v889.x) + (uint)(-1)) > p875), (uint)(-1), 0u);
      }
      bool g_898 = need_at & ((uint)(-1) == p897);
      if (g_898)
      {
        uint v9796 = (p875 + 1u);
        uint v9797 = (v9796 << 4u);
        uint v9798 = (v9797 + 1200u);
        uint v9799 = (v9797 + 1292u);
        float4 v9803 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9798, (v9798 + v540)), 0x7fffffc0u));
        uint v9805 = (v9797 + 1204u);
        float4 v9809 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9805, (v9805 + v540)), 0x7fffffc0u));
        uint v9811 = (v9797 + 1208u);
        float4 v9815 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9811, (v9811 + v540)), 0x7fffffc0u));
        uint v9817 = (v9797 + 1212u);
        float4 v9821 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9817, (v9817 + v540)), 0x7fffffc0u));
        float4 v9826 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9799, (v9799 + v540)), 0x7fffffc0u));
        p874 = (p874 + 1u);
        p875 = v9796;
        p876 = mad(v9826.x, v198, v9815.x);
        p877 = mad(v9821.x, v206, v9809.x);
        p878 = mad(v9821.x, v205, v9803.x);
        continue;
      }
      else
      {
        break;
      }
    }
    bool v903 = ((int)Uload1(t252, (v6 + 64u)).x < (int)0u);
    bool v911 = ((int)Uload1(t252, (v83 + 492u)).x < (int)0u);
    float4 v918 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (2028u + v540));
    float v921 = (1.0f / v601);
    uint v926 = select(((1u == ubfe(1u, 15u, asuint(v492.x))) | ((0u != p481) & (v294 & (119u < p76)))), v872, v513);
    uint v928 = (1052u + ((uint)(float)p875 << 4u));
    float4 v932 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v928, (v928 + v540)), 0x7fffffc0u));
    float v935 = (v932.x * v288);
    float v937 = (v932.x * v296);
    float v939 = (v932.x * v275);
    float v945 = times(v935, v921);
    float v949 = times(v937, v921);
    float v953 = times(v939, v921);
    if (select((asuint(v918.x) != 0u), (1u == ubfe(1u, 1u, v171)), true))
    {
      p1008 = 1.0f;
    }
    else
    {
      float4 v959 = Fload3(H_Raw(min(select(v903, 0x9423fu, Uload1(t252, (v6 + 64u)).x), 0xf423fu)), (select(v903, (Uload1(t252, (v6 + 64u)).x << 4u), 0u) + 192u));
      uint v964 = select(v911, (Uload1(t252, (v83 + 492u)).x << 4u), 0u);
      float4 v966 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v964 + 528u));
      float4 v970 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v964 + 544u));
      float4 v976 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v964 + 2864u));
      float v983 = ((1.0f / v976.x) * 2.0f);
      float4 v991 = H_2D(min((asuint(v918.x) & 0x7ffffffu), 0x9423eu)).SampleLevel(s0, float2(mad(v966.x, (v205 - v959.x), v970.x), mad((-(v206 - v959.y)), v966.y, (1.0f - v970.y))), 0.0f);
      float v998 = (v976.x + ((v198 - v959.z) - v991.x));
      float v999 = asfloat(select(isinf(v983), (asuint(v983) & 0x7fffffffu), asuint(v983)));
      p1008 = saturate(times(v999, v998));
    }
    float v1009 = abs(v288);
    float v1010 = abs(v296);
    float v1012 = min(v1009, v1010);
    float v1013 = abs(v275);
    float v1017 = select((1u == ubfe(1u, 2u, v171)), 1.0f, 0.0f);
    float v1018 = (1.0f - v1017);
    float v1020 = select((v294 & (119u < p76)), (-v220), v220);
    float v1021 = sqrt((1.0f - v1013));
    uint v1022 = (0x7fffffffu & asuint(v288));
    float v1023 = (0.001f * v1018);
    float v1024 = (1.0f / (5.421011e-20f + max(v1009, v1010)));
    float v1029 = times(v1012, v1024);
    float v1034 = mad(mad(mad(mad(v1029, (-0.025139097f), 0.041903883f), v1029, 0.08817707f), v1029, (-0.24733374f)), v1029, 0.0061572017f);
    float v1035 = mad(v1034, v1029, 0.63622653f);
    float v1040 = select((v1009 < v1010), mad((-v1035), v1029, 0.99999595f), mad(v1035, v1029, 0.0000040675855f));
    float v1042 = mad(v1021, (-v1040), v1021);
    uint v1051 = asuint(times(v1040, v1021));
    uint v1054 = (0x7fffffffu & asuint(v296));
    float v1056 = mad(asfloat((select((0.0f > v275), asuint(mad((-v1040), v1021, 1.0f)), asuint(v1042)) ^ (0x80000000u & asuint(v288)))), 0.5f, 0.5f);
    p1058 = 0u;
    p1059 = 0u;
    p1060 = asuint(v866);
    p1061 = asuint(v868);
    p1062 = asuint(v870);
    [loop] for (;;) // 1057
    {
      v1072 = (0x7fffffffu & p1061);
      v1073 = (0x7fffffffu & p1060);
      v1074 = (0x7fffffffu & p1062);
      if (select(((abs(asfloat(p1062)) > 1.0f) | (abs(asfloat(p1060)) > 1.0f)), false, !(abs(asfloat(p1061)) > 1.0f)))
      {
        p1087 = 0u;
      }
      else
      {
        float4 v1079 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v556);
        p1087 = select(((asuint(v1079.x) + (uint)(-1)) > p1059), (uint)(-1), 0u);
      }
      bool g_1088 = floor_on & ((uint)(-1) == p1087);
      if (g_1088)
      {
        uint v9755 = (p1059 + 1u);
        uint v9756 = (v9755 << 4u);
        uint v9757 = (v9756 + 1200u);
        uint v9758 = (v9756 + 1292u);
        float4 v9762 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9757, (v9757 + v540)), 0x7fffffc0u));
        uint v9764 = (v9756 + 1204u);
        float4 v9768 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9764, (v9764 + v540)), 0x7fffffc0u));
        uint v9770 = (v9756 + 1208u);
        float4 v9774 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9770, (v9770 + v540)), 0x7fffffc0u));
        uint v9776 = (v9756 + 1212u);
        float4 v9780 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9776, (v9776 + v540)), 0x7fffffc0u));
        float4 v9785 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9758, (v9758 + v540)), 0x7fffffc0u));
        p1058 = (p1058 + 1u);
        p1059 = v9755;
        p1060 = asuint(mad(v9780.x, v206, v9768.x));
        p1061 = asuint(mad(v9780.x, v205, v9762.x));
        p1062 = asuint(mad(v9785.x, v198, v9774.x));
        continue;
      }
      else
      {
        break;
      }
    }
    bool v1094 = ((int)Uload1(t252, (v83 + 92u)).x < (int)0u);
    uint4 v1101 = Uload1(t253, (min(Uload1(t252, (v83 + 92u)).x, 0x1fffffu) << 2u));
    float4 v1109 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v556);
    float v1116 = mad(asfloat((select((0.0f > v275), asuint((1.0f - v1042)), v1051) ^ (0x80000000u & asuint(v296)))), 0.5f, 0.5f);
    uint v1118 = (asuint(v1109.x) + (uint)(-1));
    uint v1119 = (uint)(float)p1059;
    float v1126 = select((v1118 == v1119), max(max(asfloat(v1072), asfloat(v1073)), asfloat(v1074)), 0.0f);
    bool g_1127 = floor_on & (1.0f > v1126);
    if (g_1127)
    {
      float v1134 = select((v294 & (119u < p76)), (-v216), v216);
      float v1135 = mad(v601, mad(asfloat(p1060), 0.5f, 0.5f), (-0.5f));
      float v1136 = mad(v604, mad(asfloat(p1062), 0.5f, 0.5f), (-0.5f));
      float v1137 = mad(v601, mad(asfloat(p1061), 0.5f, 0.5f), (-0.5f));
      float v1139 = select((v294 & (119u < p76)), (-v224), v224);
      float v1140 = frac(v1135);
      float v1142 = select((v1140 >= 1.0f), 0.99999994f, v1140);
      float v1143 = frac(v1136);
      float v1145 = select((v1143 >= 1.0f), 0.99999994f, v1143);
      float v1146 = frac(v1137);
      float v1148 = select((v1146 >= 1.0f), 0.99999994f, v1146);
      float v1152 = (1.0f - v1142);
      float v1153 = (1.0f - v1148);
      float v1154 = (1.0f - v1145);
      uint v1155 = (uint)(int)floor(v1137);
      uint v1156 = (uint)(int)floor(v1135);
      uint v1157 = (uint)(int)floor(v1136);
      uint v1158 = (1420u + v540);
      uint v1161 = (((asuint(v591.x) * v1119) * asuint(v591.x)) * asuint(v591.y));
      uint v1162 = (v1119 << 4u);
      float v1164 = ((-v206) - v949);
      uint v1165 = (1040u + v1162);
      uint v1168 = min(max(v1165, (v1165 + v540)), 0x7fffffc0u);
      uint v1169 = (1132u + v1162);
      uint v1172 = min(max(v1169, (v1169 + v540)), 0x7fffffc0u);
      float v1174 = ((-v205) - v945);
      float v1176 = ((-v198) - v953);
      uint v1177 = (1384u + v540);
      uint v1178 = (1360u + v540);
      uint v1179 = (1416u + v540);
      float v1185 = select(v294, v1023, 0.0f);
      bool v1189 = ((8190u != v513) & !(8191u == v513));
      p1191 = 0u;
      p1192 = 0.0f;
      p1193 = 0.0f;
      p1194 = 0.0f;
      p1195 = 0.0f;
      p1196 = 0.0f;
      [loop] for (;;) // 1190
      {
        uint v1197 = (p1191 >> 2u);
        uint v1199 = ubfe(1u, 1u, p1191);
        uint v1201 = (p1191 & 1u);
        uint v1203 = (v1197 + v1155);
        uint v1204 = (v1199 + v1156);
        uint v1205 = (v1201 + v1157);
        if (((int)(uint)(-1) < (int)((v1205 | v1203) | v1204)))
        {
          float4 v1211 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v1158);
          bool v1220 = (((int)asuint(v1211.y) <= (int)v1205) | (((int)asuint(v1211.x) <= (int)v1204) | ((int)asuint(v1211.x) <= (int)v1203)));
          if (v1220)
          {
            p1509 = p1192;
            p1510 = p1193;
            p1511 = p1194;
            p1512 = p1195;
            p1513 = p1196;
          }
          else
          {
            float4 v1229 = H_Buf(min(Uload1(t252, (v83 + 200u)).x, 0xf423fu)).Load(min(((((asuint(v591.y) * v1204) + v1205) + ((asuint(v591.y) * v1203) * asuint(v591.x))) + v1161), 0x7ffffffu));
            uint v1232 = (asuint(v1229.x) >> 29u);
            if (((1u == ubfe(1u, 29u, asuint(v1229.x))) | ((uint)(-1) == asuint(v1229.x))))
            {
              p1490 = 0.0f;
              p1491 = 0.0f;
              p1492 = 0.0f;
              p1493 = 0.0f;
              p1494 = 0u;
            }
            else
            {
              float v1241 = (0.5f + (float)v1204);
              float v1242 = (1.0f / v604);
              float v1243 = (0.5f + (float)v1203);
              float v1244 = (0.5f + (float)v1205);
              float4 v1261 = Fload4(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v1168);
              float4 v1266 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v1172);
              float4 v1273 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
              float v1276 = mad(v1261.w, mad(times(v1241, v921), 2.0f, (-1.0f)), v1261.y);
              float v1277 = mad(v1261.w, mad(times(v1243, v921), 2.0f, (-1.0f)), v1261.x);
              float v1278 = mad(v1266.x, mad(times(v1244, v1242), 2.0f, (-1.0f)), v1261.z);
              float v1279 = (v1164 + v1276);
              float v1280 = (v1276 - v206);
              float v1281 = (v1174 + v1277);
              float v1282 = (v1277 - v205);
              float v1283 = (v1176 + v1278);
              float v1285 = (v1278 - v198);
              float v1287 = mad(v1283, v1283, mad(v1281, v1281, (v1279 * v1279)));
              float v1288 = rsqrt(v1287);
              float v1289 = sqrt(v1287);
              float v1295 = times(v1279, (-v1288));
              float v1300 = times(v1281, (-v1288));
              float v1306 = times(v1283, v1288);
              float v1307 = abs(v1300);
              float v1308 = abs(v1295);
              float v1310 = min(v1307, v1308);
              float v1315 = (1.0f / (5.421011e-20f + max(v1307, v1308)));
              float v1320 = times(v1310, v1315);
              float4 v1322 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v1177);
              float4 v1325 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v1178);
              float4 v1328 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), v1179);
              float v1333 = mad(mad(mad(mad(v1320, (-0.025139097f), 0.041903883f), v1320, 0.08817707f), v1320, (-0.24733374f)), v1320, 0.0061572017f);
              float v1336 = mad(v1333, v1320, 0.63622653f);
              float v1337 = sqrt((1.0f - abs(v1306)));
              uint v1338 = (asuint(v1328.x) + 2u);
              float v1339 = (float)asuint(v1328.x);
              float v1347 = select((v1307 < v1308), mad((-v1336), v1320, 0.99999595f), mad(v1336, v1320, 0.0000040675855f));
              float v1349 = mad(v1337, (-v1347), v1337);
              uint v1363 = select((0.0f < v1306), asuint((1.0f - v1349)), asuint(times(v1347, v1337)));
              float v1368 = (float)(1u + (v1338 * ubfe(10u, 7u, asuint(v1229.x))));
              float v1369 = asfloat((select((0.0f < v1306), asuint(mad((-v1347), v1337, 1.0f)), asuint(v1349)) ^ (0x80000000u & asuint(v1300))));
              float v1370 = mad(v1369, 0.5f, 0.5f);
              float v1371 = (float)(1u + (v1338 * (127u & asuint(v1229.x))));
              float v1373 = mad(asfloat((v1363 ^ (0x80000000u & asuint(v1295)))), 0.5f, 0.5f);
              float v1378 = (v1325.y * mad(v1339, v1116, v1368));
              float v1379 = (v1325.x * mad(v1339, v1056, v1371));
              float4 v1382 = H_2D(min(Uload1(t252, (v83 + 228u)).x, 0xf423fu)).GatherRed(s1, float2((v1325.x * mad(v1339, v1370, v1371)), (v1325.y * mad(v1339, v1373, v1368))));
              float4 v1391 = H_2D(min((asuint(v1322.x) & 0x7ffffffu), 0x9423eu)).SampleLevel(s2, float2(v1379, v1378), 0.0f);
              float4 v1395 = H_2D(min(Uload1(t252, (v83 + 228u)).x, 0xf423fu)).SampleLevel(s2, float2(v1379, v1378), 0.0f);
              float v1400 = rsqrt(mad(v1285, v1285, mad(v1282, v1282, (v1280 * v1280))));
              float v1405 = times(v1400, v1280);
              float v1414 = mad(times(v1400, v1282), v1134, times(v1405, v1020));
              float v1424 = frac(mad(v1370, v1339, (-0.5f)));
              float v1426 = select((v1424 >= 1.0f), 0.99999994f, v1424);
              float v1429 = select((max(0.0f, v1382.w) >= v1289), 1.0f, 0.0f);
              float v1433 = select((max(0.0f, v1382.x) >= v1289), 1.0f, 0.0f);
              float v1435 = mad((select((max(0.0f, v1382.z) >= v1289), 1.0f, 0.0f) - v1429), v1426, v1429);
              float v1436 = frac(mad(v1373, v1339, (-0.5f)));
              uint v1444 = select((0u == (4u & v1232)), ubfe(12u, 17u, asuint(v1229.x)), 8189u);
              float v1447 = (v1273.x * v1391.x);
              float v1448 = mad((mad(v1426, (select((max(0.0f, v1382.y) >= v1289), 1.0f, 0.0f) - v1433), v1433) - v1435), select((v1436 >= 1.0f), 0.99999994f, v1436), v1435);
              float v1450 = (v1273.x * v1391.z);
              float v1451 = max(0.0f, v1395.x);
              float v1453 = (v1273.x * v1391.y);
              float v1454 = (max(v1448, v1185) * max(0.0f, mad(times(v1400, v1285), v1139, v1414)));
              if (8191u == v513)
              {
                float v1466 = select(select((8189u != v1444), !(0u != v1444), true), (v1454 * v1018), select(((8189u != v1444) & (0u != v1444)), (v1454 * v1017), asfloat(v1444)));
                p1469 = asuint(v1466);
              }
              else
              {
                p1469 = v1444;
              }
              bool v1473 = select((p1469 == v926), v1189, ((p1469 == v513) & v1189));
              uint v1480 = select((8191u == v513), select(v1189, select(v1473, 0x3f800000u, 0u), p1469), asuint(select(v1189, (v1454 * select(v1473, 1.0f, 0.0f)), v1454)));
              p1490 = v1447;
              p1491 = v1453;
              p1492 = v1450;
              p1493 = v1451;
              p1494 = select((0.2f > asfloat(v1480)), asuint(((24.999998f * (asfloat(v1480) * asfloat(v1480))) * asfloat(v1480))), v1480);
            }
            float v1499 = ((select((v1201 != 0u), v1145, v1154) * select((v1197 != 0u), v1148, v1153)) * select((v1199 != 0u), v1142, v1152));
            float v1501 = (v1499 * asfloat(p1494));
            p1509 = mad(v1501, p1493, p1192);
            p1510 = mad(v1501, p1492, p1193);
            p1511 = mad(v1501, p1491, p1194);
            p1512 = mad(v1501, p1490, p1195);
            p1513 = mad(v1499, asfloat(p1494), p1196);
          }
        }
        else
        {
          p1509 = p1192;
          p1510 = p1193;
          p1511 = p1194;
          p1512 = p1195;
          p1513 = p1196;
        }
        uint v1514 = (p1191 + 1u);
        if (v1514 == 8u)
        {
          break;
        }
        else
        {
          p1191 = v1514;
          p1192 = p1509;
          p1193 = p1510;
          p1194 = p1511;
          p1195 = p1512;
          p1196 = p1513;
          continue;
        }
      }
      p1518 = p1509;
      p1519 = p1510;
      p1520 = p1511;
      p1521 = p1512;
      p1522 = p1513;
    }
    else
    {
      p1518 = 0.0f;
      p1519 = 0.0f;
      p1520 = 0.0f;
      p1521 = 0.0f;
      p1522 = 0.0f;
    }
    float v1524 = (1.0f / p1522);
    bool v1527 = (select((0.0f < p1522), v1524, v1020) == 0.0f);
    float v1531 = select((0.0f < p1522), select((v1527 | (p1521 == 0.0f)), 0.0f, (v1524 * p1521)), p1521);
    float v1536 = select((0.0f < p1522), select((v1527 | (p1520 == 0.0f)), 0.0f, (v1524 * p1520)), p1520);
    float v1541 = select((0.0f < p1522), select((v1527 | (p1519 == 0.0f)), 0.0f, (v1524 * p1519)), p1519);
    float v1546 = select((0.0f < p1522), select((v1527 | (p1518 == 0.0f)), 0.0f, (v1524 * p1518)), p1518);
    if ((0.0f == p1522))
    {
      float v1550 = mad(1.7320508f, v945, v205);
      float v1551 = mad(1.7320508f, v949, v206);
      float v1552 = mad(1.7320508f, v953, v198);
      p1560 = 0u;
      p1561 = 0u;
      p1562 = asuint(mad(v548.x, v1552, v542.z));
      p1563 = asuint(mad(v542.w, v1550, v542.x));
      p1564 = asuint(mad(v542.w, v1551, v542.y));
      [loop] for (;;) // 1559
      {
        v1574 = (0x7fffffffu & p1563);
        v1575 = (0x7fffffffu & p1564);
        v1576 = (0x7fffffffu & p1562);
        bool v1581 = select((v1118 <= p1561), false, select(((abs(asfloat(p1562)) <= 1.0f) & (abs(asfloat(p1564)) <= 1.0f)), !(abs(asfloat(p1563)) <= 1.0f), true));
        bool g_1581 = share_on & v1581;
        if (g_1581)
        {
          uint v9714 = (p1561 + 1u);
          uint v9715 = (v9714 << 4u);
          uint v9716 = (v9715 + 1200u);
          uint v9717 = (v9715 + 1292u);
          float4 v9721 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9716, (v9716 + v540)), 0x7fffffc0u));
          uint v9723 = (v9715 + 1204u);
          float4 v9727 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9723, (v9723 + v540)), 0x7fffffc0u));
          uint v9729 = (v9715 + 1208u);
          float4 v9733 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9729, (v9729 + v540)), 0x7fffffc0u));
          uint v9735 = (v9715 + 1212u);
          float4 v9739 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9735, (v9735 + v540)), 0x7fffffc0u));
          float4 v9744 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), min(max(v9717, (v9717 + v540)), 0x7fffffc0u));
          p1560 = (p1560 + 1u);
          p1561 = v9714;
          p1562 = asuint(mad(v9744.x, v1552, v9733.x));
          p1563 = asuint(mad(v9739.x, v1550, v9721.x));
          p1564 = asuint(mad(v9739.x, v1551, v9727.x));
          continue;
        }
        else
        {
          break;
        }
      }
      uint v1589 = (uint)(float)p1561;
      float v1591 = select((v1118 == v1589), max(max(asfloat(v1574), asfloat(v1575)), asfloat(v1576)), 0.0f);
      p1958 = 0.0f;
      p1959 = 0.0f;
      p1960 = 0.0f;
      p1961 = 0.0f;
      p1962 = 0.0f;
      float v1964 = (1.0f / p1962);
      bool v1967 = (select((0.0f < p1962), v1964, v216) == 0.0f);
      p1988 = select((0.0f < p1962), select((v1967 | (p1958 == 0.0f)), 0.0f, (v1964 * p1958)), p1958);
      p1989 = select((0.0f < p1962), select((v1967 | (p1959 == 0.0f)), 0.0f, (v1964 * p1959)), p1959);
      p1990 = select((0.0f < p1962), select((v1967 | (p1960 == 0.0f)), 0.0f, (v1964 * p1960)), p1960);
      p1991 = select((0.0f < p1962), select((v1967 | (p1961 == 0.0f)), 0.0f, (v1964 * p1961)), p1961);
      p1992 = v1591;
    }
    else
    {
      p1988 = v1546;
      p1989 = v1541;
      p1990 = v1536;
      p1991 = v1531;
      p1992 = v1126;
    }
    if ((v525.x < 0.0f))
    {
      p2001 = 0x3f800000u;
    }
    else
    {
      p2001 = asuint(saturate((19.999996f * ((-0.95f) + p1992))));
    }
    uint v2004 = select((1u == ubfe(1u, 3u, v171)), p2001, 0x3f800000u);
    if ((0.0f < asfloat(v2004)))
    {
      bool v2012 = ((int)Uload1(t252, (v83 + 124u)).x < (int)0u);
      uint4 v2019 = Uload1(t253, (min(Uload1(t252, (v83 + 124u)).x, 0x1fffffu) << 2u));
      float4 v2041 = Fload3(H_Raw(min(select(v903, 0x9423fu, Uload1(t252, (v6 + 64u)).x), 0xf423fu)), (select(v903, (Uload1(t252, (v6 + 64u)).x << 4u), 0u) + 192u));
      uint v2046 = select(v911, (Uload1(t252, (v83 + 492u)).x << 4u), 0u);
      float4 v2048 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2320u));
      float4 v2052 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1820u + v540));
      float4 v2055 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 992u));
      float v2059 = (v198 - v2041.z);
      float v2060 = (v206 - v2041.y);
      float v2061 = (v205 - v2041.x);
      float v2062 = (v2048.z + v2059);
      float v2063 = (v2062 * v2062);
      if ((0.0f > v275))
      {
        float v2067 = (1.0f / (-v275));
        float v2068 = max(0.0f, v2059);
        float v2073 = times(v2068, v2067);
        uint v2077 = select(v2012, (Uload1(t252, (v83 + 124u)).x << 4u), v2019.x);
        float4 v2079 = Fload4(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (v2077 + 1760u));
        float4 v2082 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1776u + v2077));
        float4 v2089 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (600u + v540));
        float4 v2096 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
        float4 v2101 = H_2D(min(Uload1(t252, (v83 + 220u)).x, 0xf423fu)).SampleLevel(s3, float2(mad(v2079.x, mad(v2073, v288, v2061), v2079.w), mad(v2079.y, mad(v2073, v296, v2060), v2082.x)), 0.0f);
        float v2105 = (v2060 - v2089.y);
        float v2106 = (v2061 - v2089.x);
        float v2114 = (v2096.x * v2101.x);
        float v2116 = (v2096.x * v2101.y);
        float v2118 = (v2096.x * v2101.z);
        if ((0.0f < saturate((((sqrt(mad(v2106, v2106, mad(v2105, v2105, v2063))) - v2048.z) - v2055.x) * v2055.z))))
        {
          bool v2124 = ((v1013 >= v1009) & (v1013 >= v1010));
          float v2135 = (1.0f / abs((select(v2124, v275, select((v1010 >= v1009), v296, v288)) * 2.0f)));
          float v2147 = select(v2124, select((v275 < 0.0f), 5.0f, 4.0f), select((v1010 >= v1009), select((v296 < 0.0f), 3.0f, 2.0f), select((v288 < 0.0f), 1.0f, 0.0f)));
          float v2148 = (select(v2124, select((v275 < 0.0f), (-v288), v288), select((v1010 >= v1009), v288, select((v288 < 0.0f), v275, (-v275)))) * v2135);
          float v2152 = mad((v2148 + 1.5f), 2.0f, (-3.0f));
          float v2153 = mad(((select(v2124, (-v296), select((v1010 >= v1009), select((v296 < 0.0f), (-v275), v275), (-v296))) * v2135) + 1.5f), 2.0f, (-3.0f));
          uint v2156 = (uint)v2147;
          float v2166 = select((v2156 == 5u), (-v2152), select(((v2156 == 4u) | ((v2156 == 3u) | (v2156 == 2u))), v2152, select((v2156 == 1u), (-1.0f), 1.0f)));
          float v2170 = select(((v2156 == 5u) | (v2156 == 4u)), (-v2153), select((v2156 == 3u), (-1.0f), select((v2156 == 2u), 1.0f, (-v2153))));
          float v2174 = select((v2156 == 4u), 1.0f, select((v2156 == 3u), (-v2153), select((v2156 == 2u), v2153, select((v2156 == 1u), v2152, (-v2152)))));
          float v2175 = select((v2156 == 5u), (-1.0f), v2174);
          float4 v2176 = H_Cube(min(Uload1(t252, (v83 + 392u)).x, 0xf423fu)).SampleLevel(s3, float3(v2166, v2170, v2175), 0.0f);
          float4 v2180 = H_Cube(min(Uload1(t252, (v83 + 436u)).x, 0xf423fu)).SampleLevel(s3, float3(v2166, v2170, v2175), 0.0f);
          p2193 = asuint(mad(v2180.x, v2114, (v2096.x * v2176.x)));
          p2194 = asuint(mad(v2180.y, v2116, (v2096.x * v2176.y)));
          p2195 = mad(v2180.z, v2118, (v2096.x * v2176.z));
        }
        else
        {
          p2193 = asuint(v2114);
          p2194 = asuint(v2116);
          p2195 = v2118;
        }
        p2197 = p2193;
        p2198 = p2194;
        p2199 = p2195;
      }
      else
      {
        p2197 = v513;
        p2198 = asuint(v601);
        p2199 = v604;
      }
      if ((0.0f > v275))
      {
        p2593 = p2197;
        p2594 = p2198;
        p2595 = p2199;
      }
      else
      {
        float4 v2214 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (600u + v540));
        float v2217 = (v2060 - v2214.y);
        float v2218 = (v2061 - v2214.x);
        float v2227 = sqrt(mad(v198, v198, mad(v206, v206, (v205 * v205))));
        float v2234 = select((0.0f >= saturate((((sqrt(mad(v2218, v2218, mad(v2217, v2217, v2063))) - v2048.z) - v2055.x) * v2055.z))), saturate((0.02f * ((-100.0f) + v2227))), 0.0f);
        if ((0.0f < v2234))
        {
          float4 v2239 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2768u));
          float4 v2243 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2784u));
          float v2245 = (float)asuint(v2239.w);
          float v2247 = (1.0f / v2245);
          float v2249 = (1.0f + (v2247 * 0.5f));
          float v2254 = times(v2243.x, v2249);
          if (((abs(v206) > v2254) | (abs(v205) > v2254)))
          {
            p2468 = 0.0f;
            p2469 = 0.0f;
            p2470 = 0.0f;
          }
          else
          {
            uint v2263 = ((asuint(v2245) & 0x7fffffu) | 0x800000u);
            float v2277 = ((float)(int)(v2263 * ((asuint(v2247) & 0x7fffffu) | 0x800000u)) * ((asfloat((asuint(v2247) & 0x7fffffffu)) * asfloat((asuint(v2245) & 0x7f800000u))) * 1.1920929e-7f));
            uint v2280 = (asuint(v2247) - (uint)(int)round(v2277));
            uint v2284 = ((v2263 * ((v2280 & 0x7fffffu) | 0x800000u)) << 1u);
            uint v2292 = select(((ubfe(8u, 23u, asuint(v2245)) - 1u) <= 250u), ((v2280 - select(((int)v2284 > (int)v2263), 1u, 0u)) + select(((int)v2284 < (int)(0u - v2263)), 1u, 0u)), asuint(v2247));
            float v2297 = (0.5f * v260);
            float v2299 = (1.0f / v2243.x);
            uint v2307 = (uint)select((asfloat(v2292) == 0.0f), 0.0f, (4294966800.0f * asfloat(v2292)));
            float v2310 = mad(v2245, mad(v2061, v2299, 1.0f), (-0.5f));
            float v2311 = mad(v2245, mad(v2060, v2299, 1.0f), (-0.5f));
            float v2312 = (1.0f / ((asfloat(v1022) + v275) + asfloat(v1054)));
            uint v2315 = (uint)(int)v2310;
            uint v2318 = (uint)(int)v2311;
            uint v2319 = (v2307 + umul64(v2307, ((0u - asuint(v2239.w)) * v2307)).x);
            float v2320 = frac(v2310);
            float v2322 = select((v2320 >= 1.0f), 0.99999994f, v2320);
            uint v2325 = (1u + v2315);
            uint v2328 = (1u + v2318);
            float v2329 = frac(v2311);
            float v2331 = select((v2329 >= 1.0f), 0.99999994f, v2329);
            float v2332 = mad((v2297 * (v293 + v284)), v2312, 0.5f);
            float v2335 = mad((v2297 * (v284 - v293)), v2312, 0.5f);
            float v2339 = (1.0f - v2322);
            float v2340 = (1.0f - v2331);
            float4 v2343 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2832u));
            float v2347 = (v2339 * v2331);
            float v2348 = (v2340 * v2339);
            uint v2349 = (v2315 - (umul64(v2315, v2319).x * asuint(v2239.w)));
            float v2351 = (v2340 * v2322);
            uint v2352 = (v2318 - (umul64(v2318, v2319).x * asuint(v2239.w)));
            uint v2353 = (v2325 - (umul64(v2325, v2319).x * asuint(v2239.w)));
            uint v2357 = (v2328 - (umul64(v2328, v2319).x * asuint(v2239.w)));
            uint v2360 = select((asuint(v2239.w) <= v2349), (v2349 - asuint(v2239.w)), v2349);
            uint v2363 = select((asuint(v2239.w) <= v2352), (v2352 - asuint(v2239.w)), v2352);
            float v2364 = (float)asuint(v2343.x);
            uint v2366 = select((asuint(v2239.w) <= v2353), (v2353 - asuint(v2239.w)), v2353);
            float v2371 = ((-0.5f) + v2364);
            float v2378 = times(v2364, v2332);
            float v2384 = times(v2364, v2335);
            uint v2385 = select((asuint(v2239.w) <= v2357), (v2357 - asuint(v2239.w)), v2357);
            float v2391 = max(min(v2378, 0.5f), min(max(v2378, 0.5f), v2371));
            float v2395 = max(min(v2384, 0.5f), min(max(v2384, 0.5f), v2371));
            float v2399 = (1.0f / (float)(asuint(v2343.x) * asuint(v2239.w)));
            float v2402 = mad(v2364, (float)(int)select((asuint(v2239.w) <= v2360), (v2360 - asuint(v2239.w)), v2360), v2391);
            float v2403 = mad(v2364, (float)(int)select((asuint(v2239.w) <= v2363), (v2363 - asuint(v2239.w)), v2363), v2395);
            float v2410 = times(v2402, v2399);
            float v2414 = times(v2403, v2399);
            float v2416 = mad(v2364, (float)(int)select((asuint(v2239.w) <= v2366), (v2366 - asuint(v2239.w)), v2366), v2391);
            float4 v2421 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
            float v2423 = (v2331 * v2322);
            float4 v2426 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v2410, v2414), 0.0f);
            float v2430 = mad(v2364, (float)(int)select((asuint(v2239.w) <= v2385), (v2385 - asuint(v2239.w)), v2385), v2395);
            float v2434 = times(v2416, v2399);
            float v2438 = times(v2430, v2399);
            float4 v2439 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v2434, v2414), 0.0f);
            float4 v2443 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v2410, v2438), 0.0f);
            float4 v2447 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v2434, v2438), 0.0f);
            p2468 = (v2421.x * mad(v2447.y, v2423, mad(v2443.y, v2347, mad(v2439.y, v2351, (v2426.y * v2348)))));
            p2469 = (v2421.x * mad(v2447.x, v2423, mad(v2443.x, v2347, mad(v2439.x, v2351, (v2426.x * v2348)))));
            p2470 = (v2421.x * mad(v2447.z, v2423, mad(v2443.z, v2347, mad(v2439.z, v2351, (v2426.z * v2348)))));
          }
          p2475 = (p2470 * v2234);
          p2476 = (p2468 * v2234);
          p2477 = (p2469 * v2234);
        }
        else
        {
          p2475 = 0.0f;
          p2476 = 0.0f;
          p2477 = 0.0f;
        }
        float v2483 = select(((0.0f == p2475) & ((0.0f == p2476) & (0.0f == p2477))), 0.0f, v2234);
        if ((1.0f > v2483))
        {
          bool v2489 = ((v1013 >= v1009) & (v1013 >= v1010));
          float v2511 = select(v2489, select((v275 < 0.0f), 5.0f, 4.0f), select((v1010 >= v1009), select((v296 < 0.0f), 3.0f, 2.0f), select((v288 < 0.0f), 1.0f, 0.0f)));
          float v2513 = (1.0f / abs((select(v2489, v275, select((v1010 >= v1009), v296, v288)) * 2.0f)));
          float v2514 = (1.0f - v2483);
          float v2515 = (select(v2489, select((v275 < 0.0f), (-v288), v288), select((v1010 >= v1009), v288, select((v288 < 0.0f), v275, (-v275)))) * v2513);
          float4 v2523 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
          float v2527 = mad((v2515 + 1.5f), 2.0f, (-3.0f));
          float v2528 = mad(((select(v2489, (-v296), select((v1010 >= v1009), select((v296 < 0.0f), (-v275), v275), (-v296))) * v2513) + 1.5f), 2.0f, (-3.0f));
          uint v2531 = (uint)v2511;
          float v2541 = select((v2531 == 5u), (-v2527), select(((v2531 == 4u) | ((v2531 == 3u) | (v2531 == 2u))), v2527, select((v2531 == 1u), (-1.0f), 1.0f)));
          float v2549 = select((v2531 == 4u), 1.0f, select((v2531 == 3u), (-v2528), select((v2531 == 2u), v2528, select((v2531 == 1u), v2527, (-v2527)))));
          float4 v2551 = H_Cube(min(Uload1(t252, (v83 + 468u)).x, 0xf423fu)).SampleLevel(s3, float3(v2541, select(((v2531 == 5u) | (v2531 == 4u)), (-v2528), select((v2531 == 3u), (-1.0f), select((v2531 == 2u), 1.0f, (-v2528)))), select((v2531 == 5u), (-1.0f), v2549)), 0.0f);
          p2562 = mad(v2523.x, (v2551.z * v2514), p2475);
          p2563 = mad(v2523.x, (v2551.y * v2514), p2476);
          p2564 = mad(v2523.x, (v2551.x * v2514), p2477);
        }
        else
        {
          p2562 = p2475;
          p2563 = p2476;
          p2564 = p2477;
        }
        float4 v2567 = Fload3(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1824u + v540));
        float v2570 = (1.0f / v2567.x);
        float v2575 = asfloat(select(isinf(v2570), (asuint(v2570) & 0x7fffffffu), asuint(v2570)));
        float v2582 = mad(saturate(times(v2575, v2227)), (1.0f - v2052.x), v2052.x);
        p2593 = asuint((v2567.z * (v2582 * p2564)));
        p2594 = asuint((v2567.z * (v2582 * p2563)));
        p2595 = (v2567.z * (v2582 * p2562));
      }
      bool v2599 = ((int)Uload1(t252, (v6 + 60u)).x < (int)0u);
      bool v2619 = ((int)Uload1(t252, (v83 + 144u)).x < (int)0u);
      uint4 v2626 = Uload1(t253, (min(Uload1(t252, (v83 + 144u)).x, 0x1fffffu) << 2u));
      float v2628 = (1.0f / v275);
      float v2629 = (v2048.w + v2048.w);
      float4 v2636 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1856u));
      float4 v2642 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2928u));
      float v2648 = ((v2041.z + v2636.w) - v198);
      float v2649 = select(((0.0f < v275) | (0.0f > v275)), v2628, 0.0f);
      float v2660 = (saturate((v2642.y + (v2642.x * v2629))) * saturate(mad(sqrt(mad(v198, v198, mad(v205, v205, (v206 * v206)))), v2642.z, v2642.w)));
      float v2661 = max(0.0001f, times(v2648, v2649));
      if (((0.0f < v2660) | (0.0f > v2660)))
      {
        if (select((0u == v249), (1u == ubfe(1u, 1u, v171)), ((0.0f > v275) & (1u == ubfe(1u, 1u, v171)))))
        {
          p5025 = 1.0f;
          p5026 = 0.0f;
          p5027 = 1.0f;
          p5028 = 1.0f;
          p5029 = 0.0f;
          p5030 = 0.0f;
        }
        else
        {
          bool v2672 = select(((0u == v249) | (0.0f > v275)), false, (1u == ubfe(1u, 1u, v171)));
          float v2675 = select(v2672, mad(v2661, v275, v198), v198);
          float v2677 = select(v2672, mad(v2661, v296, v206), v206);
          float v2679 = select(v2672, mad(v2661, v288, v205), v205);
          float v2682 = select((1u == ubfe(1u, 1u, v171)), select(v2672, v2629, 1.0f), select((0.0f > v275), v2661, v2629));
          float v2684 = (v2055.x + v2048.z);
          float v2687 = mad(v275, v275, mad(v288, v288, (v296 * v296)));
          float v2688 = (4.0f * v2687);
          float4 v2691 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (600u + v540));
          float v2694 = (v2060 - v2691.y);
          float v2695 = (v2061 - v2691.x);
          float v2698 = mad(v2695, v2695, mad(v2694, v2694, v2063));
          float v2703 = (mad(v2062, v275, mad(v2695, v288, (v2694 * v296))) * 2.0f);
          float v2706 = mad(v2703, v2703, (-(v2688 * (v2698 - (v2684 * v2684)))));
          bool v2712 = select(((0u == v249) | (0.0f > v275)), !(1u == ubfe(1u, 1u, v171)), true);
          bool v2714 = select((0.0f > v2706), false, select((0.0f == v2687), false, v2712));
          float v2716 = select(v2714, sqrt(v2706), (-1.0f));
          float v2717 = (v2687 + v2687);
          float v2719 = (1.0f / select(v2714, v2717, (-1.0f)));
          float v2722 = ((-v2703) - v2716);
          float v2723 = (v2716 - v2703);
          float v2729 = select(v2714, select(((v2722 == 0.0f) | (select(v2714, v2719, v2706) == 0.0f)), 0.0f, (v2722 * v2719)), (-1.0f));
          float v2734 = select(v2714, select(((v2723 == 0.0f) | (select(v2714, v2719, v2706) == 0.0f)), 0.0f, (v2723 * v2719)), (-1.0f));
          bool v2735 = (0.0f < saturate((((sqrt(v2698) - v2048.z) - v2055.x) * v2055.z)));
          float v2737 = min(v2729, v2734);
          float v2747 = min(select((v2735 & v2712), v2682, select(select(v2735, false, v2712), max(v2729, select((v2735 & v2712), 0.0f, v2734)), v2734)), v2682);
          float v2748 = select((v2735 & v2712), min(select(((0.0f > v2737) & (v2735 & v2712)), v2629, v2737), v2682), 0.0f);
          if (!(v2748 < v2747))
          {
            p5025 = 1.0f;
            p5026 = 0.0f;
            p5027 = 1.0f;
            p5028 = 1.0f;
            p5029 = 0.0f;
            p5030 = 0.0f;
          }
          else
          {
            float v2752 = (v2677 - v2041.y);
            float v2753 = (v2679 - v2041.x);
            float v2754 = (v2675 - v2041.z);
            float v2755 = (v2055.y + v2048.z);
            float v2756 = (v2752 - v2691.y);
            float v2757 = (v2753 - v2691.x);
            float v2758 = (v2048.z + v2754);
            float v2766 = (mad(v2758, v275, mad(v2757, v288, (v2756 * v296))) * 2.0f);
            float v2770 = mad(v2766, v2766, (-(v2688 * (mad(v2758, v2758, mad(v2757, v2757, (v2756 * v2756))) - (v2755 * v2755)))));
            bool v2772 = select((0.0f > v2770), false, select((0.0f == v2687), false, v2712));
            float v2774 = select(v2772, sqrt(v2770), (-1.0f));
            float v2776 = (1.0f / select(v2772, v2717, (-1.0f)));
            float v2779 = ((-v2766) - v2774);
            float v2780 = (v2774 - v2766);
            float v2786 = select(v2772, select(((v2779 == 0.0f) | (select(v2772, v2776, v2770) == 0.0f)), 0.0f, (v2779 * v2776)), (-1.0f));
            float v2791 = select(v2772, select(((v2780 == 0.0f) | (select(v2772, v2776, v2770) == 0.0f)), 0.0f, (v2780 * v2776)), (-1.0f));
            bool v2795 = ((int)Uload1(t252, (v83 + 476u)).x < (int)0u);
            uint v2798 = select(v2795, (Uload1(t252, (v83 + 476u)).x << 4u), 0u);
            float4 v2803 = Fload4(H_Raw(min(select(v2795, 0x9423fu, Uload1(t252, (v83 + 476u)).x), 0xf423fu)), (v2798 + 32u));
            float v2809 = mad(0.001f, v2752, (-v2803.z));
            float v2813 = mad(0.001f, v2753, (-v2803.y));
            float v2816 = (v2803.x + mad(0.001f, v2754, (-v2803.w)));
            float v2821 = (mad(v2816, v275, mad(v2813, v288, (v2809 * v296))) * 2.0f);
            float v2826 = mad(v2821, v2821, (-(v2688 * (mad(v2816, v2816, mad(v2813, v2813, (v2809 * v2809))) - (v2803.x * v2803.x)))));
            bool v2828 = select((0.0f > v2826), false, select((0.0f == v2687), false, v2712));
            float v2830 = select(v2828, sqrt(v2826), (-1.0f));
            float v2832 = (1.0f / select(v2828, v2717, (-1.0f)));
            float v2835 = ((-v2821) - v2830);
            float v2836 = (v2830 - v2821);
            float v2842 = select(v2828, select(((v2835 == 0.0f) | (select(v2828, v2832, v2826) == 0.0f)), 0.0f, (v2835 * v2832)), (-1.0f));
            float v2848 = select(v2828, select(((v2836 == 0.0f) | (select(v2828, v2832, v2826) == 0.0f)), 0.0f, (v2836 * v2832)), (-1.0f));
            float v2851 = select((v2842 == 0.0f), 0.0f, (1000.0f * v2842));
            float v2854 = select((v2848 == 0.0f), 0.0f, (1000.0f * v2848));
            if (select((0.0f < v2854), !(0.0f < v2851), true))
            {
              p2873 = v2854;
              p2874 = asuint(v2842);
            }
            else
            {
              float4 v2861 = Fload1(H_Raw(min(select(v132, 0x9423fu, Uload1(t252, (v6 + 36u)).x), 0xf423fu)), (56u + v142));
              p2873 = select(((v2861.x < v2747) & v2712), min(min(v2747, v2851), v2854), v2854);
              p2874 = select(select((v2861.x < v2747), false, v2712), 1u, select(((v2861.x < v2747) & v2712), 0u, asuint(v2842)));
            }
            bool v2885 = ((0u != select(select(((0.0f < v2854) & (0.0f < v2851)), false, v2712), 1u, p2874)) & v2712);
            float v2894 = select(v2885, select(select((0.0f < v2786), v2885, ((0.0f < v2791) & v2885)), min(v2747, select(v2885, max(v2786, v2791), p2873)), 0.0f), p2873);
            float v2895 = rsqrt(v2687);
            float4 v2897 = Fload3(H_Raw(min(select(v2795, 0x9423fu, Uload1(t252, (v83 + 476u)).x), 0xf423fu)), (v2798 + 224u));
            float4 v2902 = Fload4(H_Raw(min(select(v2795, 0x9423fu, Uload1(t252, (v83 + 476u)).x), 0xf423fu)), (v2798 + 176u));
            float4 v2907 = Fload2(H_Raw(min(select(v2795, 0x9423fu, Uload1(t252, (v83 + 476u)).x), 0xf423fu)), (v2798 + 192u));
            float v2912 = times(v2895, v296);
            float4 v2920 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2048u));
            float4 v2923 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1168u));
            float v2927 = min(v2920.z, v2894);
            float v2933 = mad(v2923.x, times(v2895, v288), times(v2923.y, v2912));
            float v2936 = min(max(mad(v2923.z, times(v2895, v275), v2933), (-1.0f)), 1.0f);
            float v2937 = (v2927 - v2748);
            float v2942 = (1.0f / max(1.0f, round((0.005f * v2937))));
            float v2949 = min(max(0.000001f, times(v2937, v2942)), max(0.01f, v2937));
            float v2951 = min(mad(0.5f, v2949, v2748), v2927);
            float v2952 = mad(v2951, v296, v2752);
            float v2953 = mad(v2951, v288, v2753);
            float v2954 = mad(v2951, v275, v2754);
            float v2955 = (v2952 - v2691.y);
            float v2956 = (v2953 - v2691.x);
            float v2957 = (v2048.z + v2954);
            float v2961 = sqrt(mad(v2957, v2957, mad(v2956, v2956, (v2955 * v2955))));
            float v2963 = saturate((v2897.x * v2748));
            float v2965 = (v2961 - v2048.z);
            float v2966 = (v2902.w * (v2902.z - v2963));
            float v2971 = (v2902.z * v2963);
            float v2972 = (1.0f / select(((v2902.z > v2963) & v2712), (v2966 + v2963), v2966));
            float v2979 = select(((v2902.z > v2963) & v2712), times(v2971, v2972), v2963);
            float v2982 = (1.0f - v2902.z);
            float v2983 = ((-1.0f) + v2979);
            float v2991 = mad(times(v2982, v2983), (1.0f / ((1.000001f - v2979) - select(((v2902.z > v2963) & v2712), v2972, v2966))), 1.0f);
            float v3000 = (v2902.y + (-1.0f));
            float v3001 = exp2((log2(saturate((0.00025f * v2965))) * 0.5f));
            uint v3005 = select(v2012, (Uload1(t252, (v83 + 124u)).x << 4u), v2019.x);
            float4 v3007 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1756u + v3005));
            float4 v3017 = H_2D(min(Uload1(t252, (v83 + 272u)).x, 0xf423fu)).SampleLevel(s3, float2(v3001, 0.375f), 0.0f);
            float4 v3021 = H_2D(min(Uload1(t252, (v83 + 272u)).x, 0xf423fu)).SampleLevel(s3, float2(v3001, 0.125f), 0.0f);
            float4 v3025 = H_2D(min(Uload1(t252, (v83 + 272u)).x, 0xf423fu)).SampleLevel(s3, float2(v3001, 0.625f), 0.0f);
            float4 v3031 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1152u));
            float v3034 = (v2907.y - v2907.x);
            float v3036 = (mad(v3034, saturate(mad(v2961, v2897.y, v2897.z)), v2907.x) * mad(v3000, saturate(select(select((v2902.z > v2963), false, v2712), v2991, v2979)), 1.0f));
            float v3037 = (v3017.z * v3036);
            float v3038 = (v3017.y * v3036);
            float v3039 = (v3017.x * v3036);
            float v3040 = (v3021.z * v3036);
            float v3041 = (v3025.y * v3036);
            float v3043 = max(max(v3039, v3038), v3037);
            float v3044 = (v3025.z * v3036);
            float v3045 = (v3025.x * v3036);
            float v3046 = (v3021.y * v3036);
            float v3047 = (v3021.x * v3036);
            float v3048 = (v3031.x * v3043);
            if (!(v3007.x > v2954))
            {
              p3114 = v3045;
              p3115 = v3044;
              p3116 = v3041;
              p3117 = 0.0f;
              p3118 = 0.0f;
              p3119 = 1.0f;
              p3120 = 0.0f;
              p3121 = 0.0f;
            }
            else
            {
              float4 v3053 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 528u));
              float4 v3057 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 544u));
              float4 v3065 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2672u));
              float4 v3068 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2864u));
              float4 v3072 = H_2D(min(Uload1(t252, (v83 + 248u)).x, 0xf423fu)).SampleLevel(s0, float2(mad(v3053.x, v2953, v3057.x), mad((-v3053.y), v2952, (1.0f - v3057.y))), 0.0f);
              float v3077 = (1.0f / (1e-7f + v3065.w));
              float v3078 = (v3072.x - v2954);
              float v3086 = (saturate(times(v3078, v3077)) * v3072.z);
              float v3089 = select(((v2954 < (v3072.y - v3068.x)) & v2712), 0.0f, 1.0f);
              if (!(0.0f < v3086))
              {
                p3114 = v3045;
                p3115 = v3044;
                p3116 = v3041;
                p3117 = 0.0f;
                p3118 = 0.0f;
                p3119 = v3089;
                p3120 = 0.0f;
                p3121 = 0.0f;
              }
              else
              {
                float4 v3094 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 816u));
                float4 v3099 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 912u));
                float v3103 = (v3094.x * v3086);
                float v3104 = (v3094.y * v3086);
                float v3105 = (v3094.z * v3086);
                p3114 = mad(v3099.x, v3086, v3045);
                p3115 = mad(v3099.z, v3086, v3044);
                p3116 = mad(v3099.y, v3086, v3041);
                p3117 = v3103;
                p3118 = v3104;
                p3119 = v3089;
                p3120 = v3105;
                p3121 = max(max(v3103, v3104), v3105);
              }
            }
            float v3122 = (1.0f / v2055.x);
            float v3130 = saturate((times((-v2965), v3122) + 1.0f));
            float4 v3132 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 800u));
            float4 v3137 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2112u));
            float4 v3141 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1008u));
            uint v3143 = (v2046 + 1056u);
            float4 v3144 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), v3143);
            uint v3148 = (v2046 + 1072u);
            float4 v3149 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), v3148);
            float4 v3154 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 896u));
            float4 v3170 = H_2D(min(Uload1(t252, (v83 + 268u)).x, 0xf423fu)).SampleLevel(s4, float2(mad(mad(v3137.z, v3130, v2953), v3141.x, 0.5f), mad(mad(v3137.w, v3130, v2952), v3141.x, 0.5f)), 0.0f);
            float v3177 = saturate((((-(v2965 - v3144.x)) * v3144.y) + 1.0f));
            float v3181 = saturate((((-(v2965 - v3149.x)) * v3149.y) + 1.0f));
            float v3187 = mad(v3149.z, ((v3181 * v3181) * v3181), (v3144.z * ((v3177 * v3177) * v3177)));
            float v3191 = mad(v3132.x, v3187, p3117);
            float v3192 = mad(v3132.y, v3187, p3118);
            float v3193 = mad(v3132.z, v3187, p3120);
            float v3194 = mad(v3154.x, v3187, p3114);
            float v3197 = mad(v3154.y, v3187, p3116);
            float v3198 = mad(v3154.z, v3187, p3115);
            float v3199 = (max(max((v3132.x * v3187), (v3132.y * v3187)), (v3132.z * v3187)) + p3121);
            if (!((0.0f < v3170.x) | (0.0f > v3170.x)))
            {
              p3223 = 0.0f;
            }
            else
            {
              float4 v3209 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2096u));
              float4 v3212 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2704u));
              float v3220 = (v3212.w * (saturate((((-20.0f) * (saturate(((v2965 - v2055.x) * v2055.z)) - ((-0.05f) + v3209.w))) + 1.0f)) * v3170.x));
              p3223 = v3220;
            }
            float v3236 = (v2041.x + v2953);
            float v3237 = (v2041.y + v2952);
            float v3238 = (v2041.z + v2954);
            bool v3242 = ((int)Uload1(t252, (v83 + 484u)).x < (int)0u);
            uint v3245 = select(v3242, (Uload1(t252, (v83 + 484u)).x << 4u), 0u);
            float4 v3250 = Fload2(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), (v3245 + 23072u));
            float4 v3254 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 832u));
            float4 v3259 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 928u));
            float v3264 = (1.0f / (v3250.y * 0.5f));
            float v3268 = mad(v3254.x, p3223, v3191);
            float v3269 = mad(v3254.y, p3223, v3192);
            float v3270 = mad(v3254.z, p3223, v3193);
            float v3271 = mad(v3259.x, p3223, v3194);
            float v3274 = mad(v3259.y, p3223, v3197);
            float v3288 = (v3199 + max(max((v3254.x * p3223), (v3254.y * p3223)), (v3254.z * p3223)));
            float v3289 = mad(v3259.z, p3223, v3198);
            float v3291 = saturate(mad(times(v3237, v3264), 0.5f, 0.5f));
            float v3293 = saturate(mad(times(v3236, v3264), 0.5f, 0.5f));
            float v3295 = saturate(mad(times(v3238, v3264), 0.5f, 0.5f));
            float v3296 = (v3288 + v3043);
            float v3297 = mad(v3031.y, v3288, v3048);
            if (select(((0.0f < v3295) & (0.0f < v3293)), !(0.0f < v3291), true))
            {
              p3639 = v3271;
              p3640 = v3289;
              p3641 = v3274;
              p3642 = v3037;
              p3643 = v3038;
              p3644 = v3039;
              p3645 = v3268;
              p3646 = v3269;
              p3647 = v3270;
              p3648 = v3297;
              p3649 = v3296;
              p3650 = 0.0f;
              p3651 = v3296;
            }
            else
            {
              if (select(((1.0f > v3295) & (1.0f > v3291)), !(1.0f > v3293), true))
              {
                p3639 = v3271;
                p3640 = v3289;
                p3641 = v3274;
                p3642 = v3037;
                p3643 = v3038;
                p3644 = v3039;
                p3645 = v3268;
                p3646 = v3269;
                p3647 = v3270;
                p3648 = v3297;
                p3649 = v3296;
                p3650 = 0.0f;
                p3651 = v3296;
              }
              else
              {
                float v3315 = (v3250.x + (-1.0f));
                uint v3326 = (uint)min(v3315, (float)(uint)(v3250.x * v3293));
                uint v3327 = (uint)min(v3315, (float)(uint)(v3250.x * v3291));
                uint v3328 = (uint)(min(v3315, (float)(uint)(v3250.x * v3295)) * 2.0f);
                p3330 = 0u;
                p3331 = v3271;
                p3332 = v3289;
                p3333 = v3274;
                p3334 = v3037;
                p3335 = v3038;
                p3336 = v3039;
                p3337 = v3268;
                p3338 = v3269;
                p3339 = v3270;
                p3340 = v3297;
                p3341 = v3296;
                p3342 = 0.0f;
                p3343 = v3296;
                [loop] for (;;) // 3329
                {
                  uint4 v3345 = H_3Du(min(Uload1(t252, (v83 + 336u)).x, 0xf423fu)).Load(uint4(v3326, v3327, (p3330 + v3328), 0u));
                  uint v3347 = WaveActiveBitOr(v3345.x);
                  if (v3347 == 0u)
                  {
                    p3620 = p3331;
                    p3621 = p3332;
                    p3622 = p3333;
                    p3623 = p3334;
                    p3624 = p3335;
                    p3625 = p3336;
                    p3626 = p3337;
                    p3627 = p3338;
                    p3628 = p3339;
                    p3629 = p3340;
                    p3630 = p3341;
                    p3631 = p3342;
                    p3632 = p3343;
                  }
                  else
                  {
                    uint v3350 = (p3330 << 5u);
                    p3352 = 0u;
                    p3353 = v3347;
                    p3354 = p3331;
                    p3355 = p3332;
                    p3356 = p3333;
                    p3357 = p3334;
                    p3358 = p3335;
                    p3359 = p3336;
                    p3360 = p3337;
                    p3361 = p3338;
                    p3362 = p3339;
                    p3363 = p3340;
                    p3364 = p3341;
                    p3365 = p3342;
                    p3366 = p3343;
                    [loop] for (;;) // 3351
                    {
                      uint v3367 = firstbitlow(p3353);
                      uint v3368 = (v3367 + v3350);
                      uint v3370 = (v3368 * 9u);
                      float4 v3373 = H_Buf(min(Uload1(t252, (v83 + 72u)).x, 0xf423fu)).Load(min(((v3368 << 1u) | 1u), 0x7ffffffu));
                      uint v3381 = ((v3370 + 1443u) << 4u);
                      float4 v3385 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + v3381), 0x7fffffc0u));
                      float4 v3390 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3381 + 4u)), 0x7fffffc0u));
                      float4 v3395 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3381 + 8u)), 0x7fffffc0u));
                      float4 v3400 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3381 + 28u)), 0x7fffffc0u));
                      uint v3403 = ((v3370 + 1448u) << 4u);
                      float4 v3406 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + v3403), 0x7fffffc0u));
                      float4 v3411 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 4u)), 0x7fffffc0u));
                      float4 v3416 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 8u)), 0x7fffffc0u));
                      float4 v3421 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 16u)), 0x7fffffc0u));
                      float4 v3426 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 20u)), 0x7fffffc0u));
                      float4 v3431 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 24u)), 0x7fffffc0u));
                      float4 v3436 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 32u)), 0x7fffffc0u));
                      float4 v3441 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 36u)), 0x7fffffc0u));
                      float4 v3446 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 40u)), 0x7fffffc0u));
                      float4 v3451 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 48u)), 0x7fffffc0u));
                      float4 v3456 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 52u)), 0x7fffffc0u));
                      float4 v3461 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 56u)), 0x7fffffc0u));
                      float4 v3466 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v3403 + 60u)), 0x7fffffc0u));
                      float v3468 = (v3236 - v3385.x);
                      float v3469 = (v3237 - v3390.x);
                      float v3470 = (v3238 - v3395.x);
                      float v3480 = select(((v3461.x < 0.0f) | (v3461.x > 0.0f)), v3461.x, 0.0001f);
                      float v3482 = mad(v3446.x, v3470, mad(v3431.x, v3469, (v3416.x * v3468)));
                      float v3483 = mad(v3441.x, v3470, mad(v3426.x, v3469, (v3411.x * v3468)));
                      float v3487 = mad(v3436.x, v3470, mad(v3421.x, v3469, (v3406.x * v3468)));
                      float v3489 = mad((-v3461.x), v3483, mad(v3456.x, v3482, 1.0f));
                      float v3494 = (1.0f / (v3480 + v3480));
                      float v3495 = (sqrt(mad(v3480, (4.0f * v3483), (v3489 * v3489))) - v3489);
                      float v3500 = times(v3495, v3494);
                      float v3503 = (1.0f / mad(v3500, v3461.x, 1.0f));
                      float v3508 = times(v3482, v3503);
                      uint v3510 = (1u << (v3367 & 31u));
                      float v3512 = (1.0f / mad(v3451.x, v3508, mad(v3500, v3466.x, 1.0f)));
                      float v3517 = times(v3487, v3512);
                      uint v3518 = WaveReadLaneFirst(asuint(v3373.z));
                      uint v3519 = WaveReadLaneFirst(asuint(v3373.y));
                      uint v3520 = WaveReadLaneFirst(asuint(v3373.x));
                      if ((ubfe(1u, 2u, asuint(v3400.x)) != 1u))
                      {
                        float v3537 = select((1.0f > sqrt(mad(v3517, v3517, mad(v3508, v3508, (v3500 * v3500))))), 1.0f, 0.0f);
                        p3539 = v3537;
                        p3540 = v3537;
                        p3541 = v3537;
                      }
                      else
                      {
                        p3539 = select((abs(v3508) < 1.0f), 1.0f, 0.0f);
                        p3540 = select((abs(v3500) < 1.0f), 1.0f, 0.0f);
                        p3541 = select((abs(v3517) < 1.0f), 1.0f, 0.0f);
                      }
                      float4 v3550 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (((v3370 + 1447u) << 4u) | 12u)), 0x7fffffc0u));
                      float v3555 = (float)ubfe(5u, 8u, asuint(v3400.x));
                      float v3558 = ((float)(asuint(v3550.x) & 255u) * (((0.003921569f * p3541) * p3540) * p3539));
                      uint v3559 = (v3510 ^ p3353);
                      float v3562 = (asfloat(v3518) * v3558);
                      float v3564 = (asfloat(v3519) * v3558);
                      float v3566 = (asfloat(v3520) * v3558);
                      if (((asuint(v3400.x) & 3u) == 0u))
                      {
                        p3590 = p3357;
                        p3591 = p3358;
                        p3592 = p3359;
                        p3593 = p3360;
                        p3594 = p3361;
                        p3595 = p3362;
                        p3596 = v3562;
                        p3597 = v3564;
                        p3598 = v3566;
                        p3599 = 0.0f;
                        p3600 = 0.0f;
                        p3601 = 0.0f;
                      }
                      else
                      {
                        float v3568 = (1.0f - v3558);
                        p3590 = (v3568 * p3357);
                        p3591 = (v3568 * p3358);
                        p3592 = (v3568 * p3359);
                        p3593 = mad((-v3558), p3360, p3360);
                        p3594 = mad((-v3558), p3361, p3361);
                        p3595 = mad((-v3558), p3362, p3362);
                        p3596 = ((v3562 - p3355) * v3558);
                        p3597 = ((v3564 - p3356) * v3558);
                        p3598 = ((v3566 - p3354) * v3558);
                        p3599 = ((0.0f - p3364) * v3558);
                        p3600 = ((0.0f - p3366) * v3558);
                        p3601 = ((0.0f - p3363) * v3558);
                      }
                      v3604 = (p3366 + p3600);
                      v3605 = (p3363 + p3601);
                      v3606 = (p3355 + p3596);
                      v3608 = (p3356 + p3597);
                      v3609 = (p3354 + p3598);
                      v3610 = (p3599 + p3364);
                      v3613 = mad(mad(v3555, (0.032258064f * ((-1.0f) + p3365)), (1.0f - p3365)), v3558, p3365);
                      uint v3614 = (p3352 + 1u);
                      if (((p3353 == v3510) | (v3614 >= 4096u)))
                      {
                        break;
                      }
                      else
                      {
                        p3352 = v3614;
                        p3353 = v3559;
                        p3354 = v3609;
                        p3355 = v3606;
                        p3356 = v3608;
                        p3357 = p3590;
                        p3358 = p3591;
                        p3359 = p3592;
                        p3360 = p3593;
                        p3361 = p3594;
                        p3362 = p3595;
                        p3363 = v3605;
                        p3364 = v3610;
                        p3365 = v3613;
                        p3366 = v3604;
                        continue;
                      }
                    }
                    p3620 = v3609;
                    p3621 = v3606;
                    p3622 = v3608;
                    p3623 = p3590;
                    p3624 = p3591;
                    p3625 = p3592;
                    p3626 = p3593;
                    p3627 = p3594;
                    p3628 = p3595;
                    p3629 = v3605;
                    p3630 = v3610;
                    p3631 = v3613;
                    p3632 = v3604;
                  }
                  uint v3633 = (p3330 + 1u);
                  if (v3633 == 2u)
                  {
                    break;
                  }
                  else
                  {
                    p3330 = v3633;
                    p3331 = p3620;
                    p3332 = p3621;
                    p3333 = p3622;
                    p3334 = p3623;
                    p3335 = p3624;
                    p3336 = p3625;
                    p3337 = p3626;
                    p3338 = p3627;
                    p3339 = p3628;
                    p3340 = p3629;
                    p3341 = p3630;
                    p3342 = p3631;
                    p3343 = p3632;
                    continue;
                  }
                }
                p3639 = p3620;
                p3640 = p3621;
                p3641 = p3622;
                p3642 = p3623;
                p3643 = p3624;
                p3644 = p3625;
                p3645 = p3626;
                p3646 = p3627;
                p3647 = p3628;
                p3648 = p3629;
                p3649 = p3630;
                p3650 = p3631;
                p3651 = p3632;
              }
            }
            if (!(0.0f == p3650))
            {
              p3966 = 0.0f;
              p3967 = 0.0f;
              p3968 = 0.0f;
            }
            else
            {
              float v3667 = (1.0f / p3649);
              float v3677 = times(v3667, p3651);
              uint v3679 = select(v2599, (Uload1(t252, (v6 + 60u)).x << 4u), 0u);
              float4 v3681 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v3679 + 528u));
              float4 v3687 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v3679 + 544u));
              float4 v3693 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v3679 + 560u));
              float v3708 = select(((0.0f < p3649) & v2712), times(v3667, p3648), p3648);
              float v3709 = (v3681.w + mad(v3681.z, v3238, mad(v3681.y, v3237, (v3681.x * v3236))));
              float v3710 = (v3687.w + mad(v3687.z, v3238, mad(v3687.y, v3237, (v3687.x * v3236))));
              float v3711 = (v3693.w + mad(v3693.z, v3238, mad(v3693.y, v3237, (v3693.x * v3236))));
              float v3712 = mad(v3709, 2.0f, (-1.0f));
              float v3714 = mad(v3710, 2.0f, (-1.0f));
              uint v3720 = (0x7fffffffu & asuint(v3712));
              uint v3721 = (0x7fffffffu & asuint(v3714));
              bool v3723 = select((abs(v3714) > 1.0f), v2712, ((abs(v3712) > 1.0f) & v2712));
              float v3724 = select(v3723, 0.0f, v3677);
              float v3725 = select(v3723, 1.0f, v3709);
              float v3726 = select(v3723, 0.0f, v3710);
              float v3727 = select(v3723, 0.0f, v3712);
              if (((abs(v3714) > 1.0f) | (abs(v3712) > 1.0f)))
              {
                p3742 = v3725;
                p3743 = v3724;
                p3744 = v3726;
                p3745 = v3727;
              }
              else
              {
                float4 v3730 = H_2D(min(Uload1(t252, (v83 + 356u)).x, 0xf423fu)).SampleLevel(s3, float2(v3725, v3726), 1.0f);
                p3742 = saturate((10.0f * ((-0.9f) + max(asfloat(v3720), asfloat(v3721)))));
                p3743 = v3730.x;
                p3744 = v3730.y;
                p3745 = v3730.z;
              }
              float v3747 = log2((0.000125f * v2954));
              float4 v3751 = Fload3(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1996u + v540));
              float v3755 = mad(v3751.z, v3236, v3751.x);
              float v3756 = mad(v3751.z, v3237, v3751.y);
              float4 v3757 = H_2DA(min(Uload1(t252, (v83 + 264u)).x, 0xf423fu)).SampleLevel(s3, float3(v3755, v3756, 0.0f), 0.0f);
              float4 v3761 = H_2DA(min(Uload1(t252, (v83 + 276u)).x, 0xf423fu)).SampleLevel(s3, float3(v3755, v3756, 0.0f), 0.0f);
              float4 v3771 = H_1D(min(Uload1(t252, (v83 + 440u)).x, 0xf423fu)).SampleLevel(s3, float1(exp2(select((v3747 == 0.0f), 0.0f, (0.25f * v3747)))), 0.0f);
              float4 v3778 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2144u));
              float4 v3781 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2368u));
              float4 v3785 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2592u));
              float4 v3788 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2576u));
              float4 v3793 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v3679 + 48u));
              float v3798 = saturate((v3778.w * v2954));
              float4 v3801 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1088u));
              float4 v3805 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1104u));
              float4 v3813 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
              float v3815 = (v3785.w * p3644);
              float v3818 = saturate((mad(v3781.z, max(max(p3645, p3646), p3647), (-1.0f)) * select((isinf((-2.0f)) & v2712), 2.0f, (-2.0f))));
              float v3819 = (v3785.w * p3643);
              float v3820 = (v3785.w * p3642);
              float v3825 = times(v3818, v3708);
              float v3832 = saturate((exp2(((-1.442695f) * min(p3745, max(0.0f, mad(p3744, v3711, (-p3743)))))) + v3801.y));
              float4 v3837 = Fload1(H_Raw(min(select(v2619, 0x9423fu, Uload1(t252, (v83 + 144u)).x), 0xf423fu)), (240u + select(v2619, (Uload1(t252, (v83 + 144u)).x << 4u), v2626.x)));
              float v3840 = mad((-v3825), v3825, 1.0f);
              float v3841 = log2(mad((-(v2936 + v2936)), v3825, mad(v3825, v3825, 1.0f)));
              float4 v3844 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1224u + v3005));
              float v3846 = mad((v3801.z - v3832), p3742, v3832);
              float v3850 = (v3846 * p3119);
              float v3855 = saturate((1.3333334f * ((-0.25f) + v3846)));
              float v3856 = (v3047 * v3855);
              float v3857 = (v3046 * v3855);
              float v3858 = (v3040 * v3855);
              float v3859 = (1.0f / exp2(select((v3841 == 0.0f), 0.0f, (1.5f * v3841))));
              float v3876 = times(v3840, v3859);
              float v3879 = select((v3876 == 0.0f), 0.0f, (0.07957747f * v3876));
              float v3897 = mad((v3813.x * (0.88622755f * (v3757.y - v3761.y))), v3798, (v3813.x * (0.88622755f * v3761.y)));
              float v3898 = mad((v3813.x * (0.88622755f * (v3757.z - v3761.z))), v3798, (v3813.x * (0.88622755f * v3761.z)));
              float v3899 = mad((v3813.x * (0.88622755f * (v3757.x - v3761.x))), v3798, (v3813.x * (0.88622755f * v3761.x)));
              float v3903 = (v3788.z * p3119);
              float v3904 = select(((0.0f < p3649) & v2712), v3677, 1.0f);
              float v3909 = times(v3898, v3904);
              float v3913 = times(v3897, v3904);
              float v3917 = times(v3899, v3904);
              float v3925 = times(v3917, v3903);
              float v3929 = times(v3913, v3903);
              float v3933 = times(v3909, v3903);
              float v3956 = mad(mad((v3837.x * ((v3805.y * v3850) * v3771.y)), v3879, v3929), p3646, times(v3819, v3929));
              float v3957 = mad(mad((v3837.x * ((v3805.x * v3850) * v3771.x)), v3879, v3925), p3645, times(v3815, v3925));
              float v3959 = mad(mad((v3837.x * ((v3805.z * v3850) * v3771.z)), v3879, v3933), p3647, times(v3820, v3933));
              float v3960 = select((((asuint(v3793.w) == 0u) & v2712) & ((0.0f < p3649) & v2712)), v3677, 1.0f);
              p3966 = mad((max(min(v3858, 0.0f), min(max(v3858, 0.0f), v3844.x)) * p3119), v3960, v3959);
              p3967 = mad((max(min(v3857, 0.0f), min(max(v3857, 0.0f), v3844.x)) * p3119), v3960, v3956);
              p3968 = mad((max(min(v3856, 0.0f), min(max(v3856, 0.0f), v3844.x)) * p3119), v3960, v3957);
            }
            float v3969 = ((-1.442695f) * v2949);
            float v3977 = exp2((v3969 * p3639));
            float v3978 = exp2((v3969 * p3641));
            float v3979 = exp2((v3969 * p3640));
            float v3980 = (1.0f / max(0.000001f, p3641));
            float v3981 = (1.0f - v3978);
            float v3982 = (1.0f / max(0.000001f, p3640));
            float v3983 = (1.0f - v3977);
            float v3984 = (1.0f - v3979);
            float v3989 = times(v3981, p3967);
            float v3990 = (1.0f / max(0.000001f, p3639));
            float v3995 = times(v3983, p3968);
            float v4000 = times(v3984, p3966);
            float v4001 = ((-200.0f) + (v2747 - v2748));
            float v4006 = times(v4000, v3982);
            float v4011 = times(v3995, v3990);
            float v4016 = times(v3989, v3980);
            if (!(0.0f < v4001))
            {
              p4997 = v3979;
              p4998 = v3978;
              p4999 = v3977;
              p5000 = v4016;
              p5001 = v4006;
              p5002 = v4011;
            }
            else
            {
              float v4020 = (200.0f + v2748);
              float v4023 = min(v4001, max(0.01f, (v2927 - v4020)));
              float v4025 = min(mad(0.5f, v4023, v4020), v2927);
              float v4026 = mad(v4025, v296, v2752);
              float v4027 = mad(v4025, v288, v2753);
              float v4028 = mad(v4025, v275, v2754);
              float v4029 = (v4026 - v2691.y);
              float v4030 = (v4027 - v2691.x);
              float v4031 = (v2048.z + v4028);
              float v4035 = sqrt(mad(v4031, v4031, mad(v4030, v4030, (v4029 * v4029))));
              float v4037 = saturate((v2897.x * v4020));
              float v4039 = (v4035 - v2048.z);
              float v4040 = (v2902.w * (v2902.z - v4037));
              float v4045 = (v2902.z * v4037);
              float v4046 = (1.0f / select(((v2902.z > v4037) & v2712), (v4040 + v4037), v4040));
              float v4053 = select(((v2902.z > v4037) & v2712), times(v4045, v4046), v4037);
              float v4056 = ((-1.0f) + v4053);
              float v4063 = mad(times(v2982, v4056), (1.0f / ((1.000001f - v4053) - select(((v2902.z > v4037) & v2712), v4046, v4040))), 1.0f);
              float v4072 = exp2((log2(saturate((0.00025f * v4039))) * 0.5f));
              float4 v4073 = H_2D(min(Uload1(t252, (v83 + 272u)).x, 0xf423fu)).SampleLevel(s3, float2(v4072, 0.375f), 0.0f);
              float4 v4077 = H_2D(min(Uload1(t252, (v83 + 272u)).x, 0xf423fu)).SampleLevel(s3, float2(v4072, 0.125f), 0.0f);
              float4 v4081 = H_2D(min(Uload1(t252, (v83 + 272u)).x, 0xf423fu)).SampleLevel(s3, float2(v4072, 0.625f), 0.0f);
              float v4087 = (mad(v3034, saturate(mad(v4035, v2897.y, v2897.z)), v2907.x) * mad(v3000, saturate(select(select((v2902.z > v4037), false, v2712), v4063, v4053)), 1.0f));
              float v4088 = (v4073.z * v4087);
              float v4089 = (v4073.y * v4087);
              float v4090 = (v4073.x * v4087);
              float v4091 = (v4081.z * v4087);
              float v4093 = max(max(v4090, v4089), v4088);
              float v4094 = (v4081.y * v4087);
              float v4095 = (v4081.x * v4087);
              float v4096 = (v4077.z * v4087);
              float v4097 = (v4077.y * v4087);
              float v4098 = (v4077.x * v4087);
              float v4099 = (v3031.x * v4093);
              if (!(v3007.x > v4028))
              {
                p4165 = v4091;
                p4166 = v4094;
                p4167 = v4095;
                p4168 = 0.0f;
                p4169 = 0.0f;
                p4170 = 0.0f;
                p4171 = 1.0f;
                p4172 = 0.0f;
              }
              else
              {
                float4 v4104 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 528u));
                float4 v4108 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 544u));
                float4 v4116 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2672u));
                float4 v4119 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2864u));
                float4 v4123 = H_2D(min(Uload1(t252, (v83 + 248u)).x, 0xf423fu)).SampleLevel(s0, float2(mad(v4104.x, v4027, v4108.x), mad((-v4104.y), v4026, (1.0f - v4108.y))), 0.0f);
                float v4128 = (1.0f / (1e-7f + v4116.w));
                float v4129 = (v4123.x - v4028);
                float v4138 = (saturate(times(v4129, v4128)) * v4123.z);
                float v4140 = select(((v4028 < (v4123.y - v4119.x)) & v2712), 0.0f, 1.0f);
                if (!(0.0f < v4138))
                {
                  p4165 = v4091;
                  p4166 = v4094;
                  p4167 = v4095;
                  p4168 = 0.0f;
                  p4169 = 0.0f;
                  p4170 = 0.0f;
                  p4171 = v4140;
                  p4172 = 0.0f;
                }
                else
                {
                  float4 v4145 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 816u));
                  float4 v4150 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 912u));
                  float v4154 = (v4145.x * v4138);
                  float v4155 = (v4145.y * v4138);
                  float v4156 = (v4145.z * v4138);
                  p4165 = mad(v4150.z, v4138, v4091);
                  p4166 = mad(v4150.y, v4138, v4094);
                  p4167 = mad(v4150.x, v4138, v4095);
                  p4168 = v4154;
                  p4169 = v4155;
                  p4170 = v4156;
                  p4171 = v4140;
                  p4172 = max(max(v4154, v4155), v4156);
                }
              }
              float v4179 = saturate((times((-v4039), v3122) + 1.0f));
              float4 v4184 = H_2D(min(Uload1(t252, (v83 + 268u)).x, 0xf423fu)).SampleLevel(s4, float2(mad(mad(v3137.z, v4179, v4027), v3141.x, 0.5f), mad(mad(v3137.w, v4179, v4026), v3141.x, 0.5f)), 0.0f);
              float4 v4186 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), v3143);
              float4 v4190 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), v3148);
              float v4199 = saturate((((-(v4039 - v4186.x)) * v4186.y) + 1.0f));
              float v4203 = saturate((((-(v4039 - v4190.x)) * v4190.y) + 1.0f));
              float v4209 = mad(v4190.z, ((v4203 * v4203) * v4203), (v4186.z * ((v4199 * v4199) * v4199)));
              float v4213 = mad(v3132.x, v4209, p4168);
              float v4214 = mad(v3132.y, v4209, p4169);
              float v4215 = mad(v3132.z, v4209, p4170);
              float v4216 = mad(v3154.x, v4209, p4167);
              float v4219 = mad(v3154.y, v4209, p4166);
              float v4220 = mad(v3154.z, v4209, p4165);
              float v4221 = (max(max((v3132.x * v4209), (v3132.y * v4209)), (v3132.z * v4209)) + p4172);
              if (!((0.0f < v4184.x) | (0.0f > v4184.x)))
              {
                p4245 = 0.0f;
              }
              else
              {
                float4 v4231 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2096u));
                float4 v4234 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2704u));
                float v4242 = (v4234.w * (saturate((((-20.0f) * (saturate(((v4039 - v2055.x) * v2055.z)) - ((-0.05f) + v4231.w))) + 1.0f)) * v4184.x));
                p4245 = v4242;
              }
              float v4249 = (v2041.x + v4027);
              float v4250 = (v2041.y + v4026);
              float v4251 = (v2041.z + v4028);
              float v4252 = mad(v3259.z, p4245, v4220);
              float v4255 = mad(v3259.y, p4245, v4219);
              float v4268 = (v4221 + max(max((v3254.x * p4245), (v3254.y * p4245)), (v3254.z * p4245)));
              float v4269 = mad(v3259.x, p4245, v4216);
              float v4271 = saturate(mad(times(v4250, v3264), 0.5f, 0.5f));
              float v4273 = saturate(mad(times(v4249, v3264), 0.5f, 0.5f));
              float v4275 = saturate(mad(times(v4251, v3264), 0.5f, 0.5f));
              float v4276 = (v4268 + v4093);
              float v4280 = mad(v3254.z, p4245, v4215);
              float v4281 = mad(v3254.y, p4245, v4214);
              float v4282 = mad(v3254.x, p4245, v4213);
              float v4283 = mad(v3031.y, v4268, v4099);
              if (select(((0.0f < v4275) & (0.0f < v4273)), !(0.0f < v4271), true))
              {
                p4613 = v4252;
                p4614 = v4255;
                p4615 = v4269;
                p4616 = v4282;
                p4617 = v4281;
                p4618 = v4280;
                p4619 = v4088;
                p4620 = v4089;
                p4621 = v4090;
                p4622 = v4283;
                p4623 = v4276;
                p4624 = v4276;
                p4625 = 0.0f;
              }
              else
              {
                if (select(((1.0f > v4275) & (1.0f > v4271)), !(1.0f > v4273), true))
                {
                  p4613 = v4252;
                  p4614 = v4255;
                  p4615 = v4269;
                  p4616 = v4282;
                  p4617 = v4281;
                  p4618 = v4280;
                  p4619 = v4088;
                  p4620 = v4089;
                  p4621 = v4090;
                  p4622 = v4283;
                  p4623 = v4276;
                  p4624 = v4276;
                  p4625 = 0.0f;
                }
                else
                {
                  float v4298 = (v3250.x + (-1.0f));
                  uint v4309 = (uint)min(v4298, (float)(uint)(v3250.x * v4273));
                  uint v4310 = (uint)min(v4298, (float)(uint)(v3250.x * v4271));
                  uint v4311 = (uint)(min(v4298, (float)(uint)(v3250.x * v4275)) * 2.0f);
                  p4313 = 0u;
                  p4314 = v4252;
                  p4315 = v4255;
                  p4316 = v4269;
                  p4317 = v4282;
                  p4318 = v4281;
                  p4319 = v4280;
                  p4320 = v4088;
                  p4321 = v4089;
                  p4322 = v4090;
                  p4323 = v4283;
                  p4324 = v4276;
                  p4325 = v4276;
                  p4326 = 0.0f;
                  [loop] for (;;) // 4312
                  {
                    uint4 v4328 = H_3Du(min(Uload1(t252, (v83 + 336u)).x, 0xf423fu)).Load(uint4(v4309, v4310, (p4313 + v4311), 0u));
                    uint v4330 = WaveActiveBitOr(v4328.x);
                    if (v4330 == 0u)
                    {
                      p4594 = p4314;
                      p4595 = p4315;
                      p4596 = p4316;
                      p4597 = p4317;
                      p4598 = p4318;
                      p4599 = p4319;
                      p4600 = p4320;
                      p4601 = p4321;
                      p4602 = p4322;
                      p4603 = p4323;
                      p4604 = p4324;
                      p4605 = p4325;
                      p4606 = p4326;
                    }
                    else
                    {
                      uint v4333 = (p4313 << 5u);
                      p4335 = 0u;
                      p4336 = p4314;
                      p4337 = p4315;
                      p4338 = p4316;
                      p4339 = p4317;
                      p4340 = p4318;
                      p4341 = p4319;
                      p4342 = p4320;
                      p4343 = p4321;
                      p4344 = p4322;
                      p4345 = p4323;
                      p4346 = p4324;
                      p4347 = p4325;
                      p4348 = p4326;
                      p4349 = v4330;
                      [loop] for (;;) // 4334
                      {
                        uint v4350 = firstbitlow(p4349);
                        uint v4351 = (v4350 + v4333);
                        uint v4354 = (v4351 * 9u);
                        uint v4356 = (1u << (v4350 & 31u));
                        float4 v4358 = H_Buf(min(Uload1(t252, (v83 + 72u)).x, 0xf423fu)).Load(min(((v4351 << 1u) | 1u), 0x7ffffffu));
                        uint v4363 = ((v4354 + 1443u) << 4u);
                        float4 v4366 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + v4363), 0x7fffffc0u));
                        float4 v4371 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4363 + 4u)), 0x7fffffc0u));
                        float4 v4376 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4363 + 8u)), 0x7fffffc0u));
                        float4 v4381 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4363 + 28u)), 0x7fffffc0u));
                        uint v4385 = ((v4354 + 1448u) << 4u);
                        float4 v4388 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + v4385), 0x7fffffc0u));
                        float4 v4393 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 4u)), 0x7fffffc0u));
                        float4 v4398 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 8u)), 0x7fffffc0u));
                        float4 v4403 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 16u)), 0x7fffffc0u));
                        float4 v4408 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 20u)), 0x7fffffc0u));
                        float4 v4413 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 24u)), 0x7fffffc0u));
                        float4 v4418 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 32u)), 0x7fffffc0u));
                        float4 v4423 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 36u)), 0x7fffffc0u));
                        float4 v4428 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 40u)), 0x7fffffc0u));
                        float4 v4433 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 48u)), 0x7fffffc0u));
                        float4 v4438 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 52u)), 0x7fffffc0u));
                        float4 v4443 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 56u)), 0x7fffffc0u));
                        float4 v4448 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (v4385 + 60u)), 0x7fffffc0u));
                        float v4450 = (v4249 - v4366.x);
                        float v4451 = (v4250 - v4371.x);
                        float v4452 = (v4251 - v4376.x);
                        float v4462 = mad(v4428.x, v4452, mad(v4413.x, v4451, (v4398.x * v4450)));
                        float v4463 = mad(v4423.x, v4452, mad(v4408.x, v4451, (v4393.x * v4450)));
                        float v4464 = select(((v4443.x < 0.0f) | (v4443.x > 0.0f)), v4443.x, 0.0001f);
                        float v4469 = mad(v4418.x, v4452, mad(v4403.x, v4451, (v4388.x * v4450)));
                        float v4471 = mad((-v4443.x), v4463, mad(v4438.x, v4462, 1.0f));
                        float v4476 = (1.0f / (v4464 + v4464));
                        float v4477 = (sqrt(mad(v4464, (4.0f * v4463), (v4471 * v4471))) - v4471);
                        float v4482 = times(v4477, v4476);
                        float v4485 = (1.0f / mad(v4482, v4443.x, 1.0f));
                        float v4490 = times(v4462, v4485);
                        float v4492 = (1.0f / mad(v4433.x, v4490, mad(v4482, v4448.x, 1.0f)));
                        float v4497 = times(v4469, v4492);
                        if ((ubfe(1u, 2u, asuint(v4381.x)) != 1u))
                        {
                          float v4514 = select((1.0f > sqrt(mad(v4497, v4497, mad(v4490, v4490, (v4482 * v4482))))), 1.0f, 0.0f);
                          p4516 = v4514;
                          p4517 = v4514;
                          p4518 = v4514;
                        }
                        else
                        {
                          p4516 = select((abs(v4490) < 1.0f), 1.0f, 0.0f);
                          p4517 = select((abs(v4482) < 1.0f), 1.0f, 0.0f);
                          p4518 = select((abs(v4497) < 1.0f), 1.0f, 0.0f);
                        }
                        float4 v4527 = Fload1(H_Raw(min(select(v3242, 0x9423fu, Uload1(t252, (v83 + 484u)).x), 0xf423fu)), min((v3245 + (((v4354 + 1447u) << 4u) | 12u)), 0x7fffffc0u));
                        float v4531 = (float)ubfe(5u, 8u, asuint(v4381.x));
                        uint v4535 = (v4356 ^ p4349);
                        float v4537 = ((float)(asuint(v4527.x) & 255u) * (((0.003921569f * p4518) * p4517) * p4516));
                        float v4538 = (v4358.x * v4537);
                        float v4539 = (v4358.y * v4537);
                        float v4540 = (v4358.z * v4537);
                        if (((asuint(v4381.x) & 3u) == 0u))
                        {
                          p4564 = p4339;
                          p4565 = p4340;
                          p4566 = p4341;
                          p4567 = p4342;
                          p4568 = p4343;
                          p4569 = p4344;
                          p4570 = v4538;
                          p4571 = v4539;
                          p4572 = v4540;
                          p4573 = 0.0f;
                          p4574 = 0.0f;
                          p4575 = 0.0f;
                        }
                        else
                        {
                          float v4542 = (1.0f - v4537);
                          p4564 = mad((-v4537), p4339, p4339);
                          p4565 = mad((-v4537), p4340, p4340);
                          p4566 = mad((-v4537), p4341, p4341);
                          p4567 = (v4542 * p4342);
                          p4568 = (v4542 * p4343);
                          p4569 = (v4542 * p4344);
                          p4570 = ((v4538 - p4338) * v4537);
                          p4571 = ((v4539 - p4337) * v4537);
                          p4572 = ((v4540 - p4336) * v4537);
                          p4573 = ((0.0f - p4346) * v4537);
                          p4574 = ((0.0f - p4347) * v4537);
                          p4575 = ((0.0f - p4345) * v4537);
                        }
                        v4578 = (p4347 + p4574);
                        v4579 = (p4345 + p4575);
                        v4580 = (p4336 + p4572);
                        v4582 = (p4337 + p4571);
                        v4583 = (p4338 + p4570);
                        v4584 = (p4573 + p4346);
                        v4587 = mad(mad(v4531, (0.032258064f * ((-1.0f) + p4348)), (1.0f - p4348)), v4537, p4348);
                        if (p4349 == v4356)
                        {
                          break;
                        }
                        else
                        {
                          p4335 = (p4335 + 1u);
                          p4336 = v4580;
                          p4337 = v4582;
                          p4338 = v4583;
                          p4339 = p4564;
                          p4340 = p4565;
                          p4341 = p4566;
                          p4342 = p4567;
                          p4343 = p4568;
                          p4344 = p4569;
                          p4345 = v4579;
                          p4346 = v4584;
                          p4347 = v4578;
                          p4348 = v4587;
                          p4349 = v4535;
                          continue;
                        }
                      }
                      p4594 = v4580;
                      p4595 = v4582;
                      p4596 = v4583;
                      p4597 = p4564;
                      p4598 = p4565;
                      p4599 = p4566;
                      p4600 = p4567;
                      p4601 = p4568;
                      p4602 = p4569;
                      p4603 = v4579;
                      p4604 = v4584;
                      p4605 = v4578;
                      p4606 = v4587;
                    }
                    uint v4607 = (p4313 + 1u);
                    if (v4607 == 2u)
                    {
                      break;
                    }
                    else
                    {
                      p4313 = v4607;
                      p4314 = p4594;
                      p4315 = p4595;
                      p4316 = p4596;
                      p4317 = p4597;
                      p4318 = p4598;
                      p4319 = p4599;
                      p4320 = p4600;
                      p4321 = p4601;
                      p4322 = p4602;
                      p4323 = p4603;
                      p4324 = p4604;
                      p4325 = p4605;
                      p4326 = p4606;
                      continue;
                    }
                  }
                  p4613 = p4594;
                  p4614 = p4595;
                  p4615 = p4596;
                  p4616 = p4597;
                  p4617 = p4598;
                  p4618 = p4599;
                  p4619 = p4600;
                  p4620 = p4601;
                  p4621 = p4602;
                  p4622 = p4603;
                  p4623 = p4604;
                  p4624 = p4605;
                  p4625 = p4606;
                }
              }
              if (!(0.0f == p4625))
              {
                p4928 = 0.0f;
                p4929 = 0.0f;
                p4930 = 0.0f;
              }
              else
              {
                float v4629 = (1.0f / p4623);
                float v4635 = times(v4629, p4624);
                uint v4637 = select(v2599, (Uload1(t252, (v6 + 60u)).x << 4u), 0u);
                float4 v4639 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v4637 + 528u));
                float4 v4645 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v4637 + 544u));
                float4 v4651 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v4637 + 560u));
                float v4665 = (v4639.w + mad(v4639.z, v4251, mad(v4639.y, v4250, (v4639.x * v4249))));
                float v4666 = (v4645.w + mad(v4645.z, v4251, mad(v4645.y, v4250, (v4645.x * v4249))));
                float v4670 = times(v4629, p4622);
                float v4671 = mad(v4665, 2.0f, (-1.0f));
                float v4673 = mad(v4666, 2.0f, (-1.0f));
                float v4676 = select(((0.0f < p4623) & v2712), v4670, p4622);
                float v4677 = (v4651.w + mad(v4651.z, v4251, mad(v4651.y, v4250, (v4651.x * v4249))));
                uint v4682 = (0x7fffffffu & asuint(v4671));
                uint v4683 = (0x7fffffffu & asuint(v4673));
                bool v4685 = select((abs(v4673) > 1.0f), v2712, ((abs(v4671) > 1.0f) & v2712));
                float v4686 = select(v4685, 0.0f, v4666);
                float v4687 = select(v4685, 1.0f, v4665);
                float v4688 = select(v4685, 0.0f, v4670);
                float v4689 = select(v4685, 0.0f, v4671);
                if (((abs(v4673) > 1.0f) | (abs(v4671) > 1.0f)))
                {
                  p4704 = v4687;
                  p4705 = v4686;
                  p4706 = v4688;
                  p4707 = v4689;
                }
                else
                {
                  float4 v4692 = H_2D(min(Uload1(t252, (v83 + 356u)).x, 0xf423fu)).SampleLevel(s3, float2(v4687, v4686), 1.0f);
                  p4704 = saturate((10.0f * ((-0.9f) + max(asfloat(v4682), asfloat(v4683)))));
                  p4705 = v4692.x;
                  p4706 = v4692.y;
                  p4707 = v4692.z;
                }
                float v4711 = log2((0.000125f * v4028));
                float4 v4722 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2144u));
                float4 v4725 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2368u));
                float4 v4728 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2576u));
                float4 v4731 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2592u));
                float4 v4734 = Fload3(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1996u + v540));
                float4 v4741 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1088u));
                float4 v4745 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1104u));
                float4 v4753 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
                float4 v4756 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v4637 + 48u));
                float4 v4759 = H_1D(min(Uload1(t252, (v83 + 440u)).x, 0xf423fu)).SampleLevel(s3, float1(exp2(select((v4711 == 0.0f), 0.0f, (0.25f * v4711)))), 0.0f);
                float v4765 = saturate((v4722.w * v4028));
                float v4768 = (v4728.z * p4171);
                float v4769 = mad(v4734.z, v4249, v4734.x);
                float v4770 = mad(v4734.z, v4250, v4734.y);
                float v4773 = saturate((mad(v4725.z, max(max(p4616, p4617), p4618), (-1.0f)) * select((isinf((-2.0f)) & v2712), 2.0f, (-2.0f))));
                float v4774 = (v4731.w * p4621);
                float v4775 = (v4731.w * p4620);
                float4 v4777 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1224u + v3005));
                float4 v4779 = H_2DA(min(Uload1(t252, (v83 + 276u)).x, 0xf423fu)).SampleLevel(s3, float3(v4769, v4770, 0.0f), 0.0f);
                float4 v4783 = H_2DA(min(Uload1(t252, (v83 + 264u)).x, 0xf423fu)).SampleLevel(s3, float3(v4769, v4770, 0.0f), 0.0f);
                float v4791 = times(v4773, v4676);
                float v4793 = saturate((exp2(((-1.442695f) * min(p4707, max(0.0f, mad(p4706, v4677, (-p4705)))))) + v4741.y));
                float4 v4798 = Fload1(H_Raw(min(select(v2619, 0x9423fu, Uload1(t252, (v83 + 144u)).x), 0xf423fu)), (240u + select(v2619, (Uload1(t252, (v83 + 144u)).x << 4u), v2626.x)));
                float v4801 = (v4731.w * p4619);
                float v4805 = mad((-v4791), v4791, 1.0f);
                float v4808 = mad((v4741.z - v4793), p4704, v4793);
                float v4811 = log2(mad((-(v2936 + v2936)), v4791, mad(v4791, v4791, 1.0f)));
                float v4812 = (v4808 * p4171);
                float v4816 = saturate((1.3333334f * ((-0.25f) + v4808)));
                float v4822 = (v4098 * v4816);
                float v4823 = (v4097 * v4816);
                float v4824 = (v4096 * v4816);
                float v4841 = (1.0f / exp2(select((v4811 == 0.0f), 0.0f, (1.5f * v4811))));
                float v4846 = times(v4805, v4841);
                float v4849 = select((v4846 == 0.0f), 0.0f, (0.07957747f * v4846));
                float v4866 = mad((v4753.x * (0.88622755f * (v4783.x - v4779.x))), v4765, (v4753.x * (0.88622755f * v4779.x)));
                float v4867 = mad((v4753.x * (0.88622755f * (v4783.y - v4779.y))), v4765, (v4753.x * (0.88622755f * v4779.y)));
                float v4869 = mad((v4753.x * (0.88622755f * (v4783.z - v4779.z))), v4765, (v4753.x * (0.88622755f * v4779.z)));
                float v4871 = select(((0.0f < p4623) & v2712), v4635, 1.0f);
                float v4876 = times(v4866, v4871);
                float v4880 = times(v4867, v4871);
                float v4885 = times(v4869, v4871);
                float v4891 = times(v4876, v4768);
                float v4895 = times(v4880, v4768);
                float v4900 = times(v4885, v4768);
                float v4919 = mad(mad((v4798.x * ((v4745.x * v4812) * v4759.x)), v4849, v4891), p4616, times(v4774, v4891));
                float v4920 = mad(mad((v4798.x * ((v4745.y * v4812) * v4759.y)), v4849, v4895), p4617, times(v4775, v4895));
                float v4921 = mad(mad((v4798.x * ((v4745.z * v4812) * v4759.z)), v4849, v4900), p4618, times(v4801, v4900));
                float v4922 = select((((asuint(v4756.w) == 0u) & v2712) & ((0.0f < p4623) & v2712)), v4635, 1.0f);
                p4928 = mad((max(min(v4824, 0.0f), min(max(v4824, 0.0f), v4777.x)) * p4171), v4922, v4921);
                p4929 = mad((max(min(v4823, 0.0f), min(max(v4823, 0.0f), v4777.x)) * p4171), v4922, v4920);
                p4930 = mad((max(min(v4822, 0.0f), min(max(v4822, 0.0f), v4777.x)) * p4171), v4922, v4919);
              }
              float v4931 = ((-1.442695f) * v4023);
              float v4938 = (1.0f / max(0.000001f, p4615));
              float v4939 = exp2((v4931 * p4615));
              float v4940 = exp2((v4931 * p4614));
              float v4941 = exp2((v4931 * p4613));
              float v4942 = (1.0f - v4939);
              float v4943 = (1.0f - v4940);
              float v4944 = (1.0f / max(0.000001f, p4614));
              float v4949 = times(v4942, p4930);
              float v4950 = (1.0f - v4941);
              float v4951 = (1.0f / max(0.000001f, p4613));
              float v4956 = times(v4943, p4929);
              float v4966 = times(v4950, p4928);
              p4997 = times(v4941, v3979);
              p4998 = times(v4940, v3978);
              p4999 = times(v4939, v3977);
              p5000 = mad(times(v4956, v4944), v3978, v4016);
              p5001 = mad(times(v4966, v4951), v3979, v4006);
              p5002 = mad(times(v4949, v4938), v3977, v4011);
            }
            p5025 = mad(((-1.0f) + p4997), v2660, 1.0f);
            p5026 = times(p5001, v2660);
            p5027 = mad(((-1.0f) + p4999), v2660, 1.0f);
            p5028 = mad(((-1.0f) + p4998), v2660, 1.0f);
            p5029 = times(p5002, v2660);
            p5030 = times(p5000, v2660);
          }
        }
      }
      else
      {
        p5025 = 1.0f;
        p5026 = 0.0f;
        p5027 = 1.0f;
        p5028 = 1.0f;
        p5029 = 0.0f;
        p5030 = 0.0f;
      }
      if ((10000.0f <= v2629))
      {
        p5056 = p5025;
        p5057 = p5027;
        p5058 = p5028;
      }
      else
      {
        float4 v5034 = Fload2(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2576u));
        float v5040 = max(0.05f, saturate((v5034.y + (v5034.x * v2629))));
        p5056 = times(v5040, p5025);
        p5057 = times(v5040, p5027);
        p5058 = times(v5040, p5028);
      }
      bool v5061 = ((int)Uload1(t252, v6).x < (int)0u);
      uint4 v5068 = Uload1(t253, (min(Uload1(t252, v6).x, 0x1fffffu) << 2u));
      if (select((0.0f > v275), false, !(1u == ubfe(1u, 1u, v171))))
      {
        p7614 = 0.0f;
        p7615 = 1.0f;
        p7616 = 1.0f;
        p7617 = 1.0f;
        p7618 = 0.0f;
        p7619 = 0.0f;
      }
      else
      {
        float v5075 = select((1u == ubfe(1u, 1u, v171)), select(((0.0f < v275) & (1u == ubfe(1u, 1u, v171))), min(v2629, v2661), v2629), 1.0f);
        bool v5076 = ((0.0f > v275) & !(1u == ubfe(1u, 1u, v171)));
        float v5079 = select(v5076, max(0.0001f, (v2629 - v2661)), 0.0f);
        float v5081 = select(v5076, select((0.0f > v275), v5079, 0.0f), v5075);
        float v5083 = select(v5076, select((0.0f > v275), v2661, 0.0f), v5079);
        float v5084 = mad(v5083, v275, v2059);
        float v5085 = mad(v5083, v296, v2060);
        float v5086 = mad(v5083, v288, v2061);
        float4 v5088 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1840u));
        if (((asuint(v5088.w) & 8u) == 0u))
        {
          p5239 = v5088.y;
          p5240 = v5088.z;
          p5241 = v2636.x;
          p5242 = v2636.y;
          p5243 = v2636.z;
          p5244 = v5088.x;
        }
        else
        {
          bool v5100 = ((int)Uload1(t252, (v83 + 500u)).x < (int)0u);
          uint v5103 = select(v5100, (Uload1(t252, (v83 + 500u)).x << 4u), 0u);
          float4 v5107 = Fload4(H_Raw(min(select(v5100, 0x9423fu, Uload1(t252, (v83 + 500u)).x), 0xf423fu)), v5103);
          float4 v5113 = Fload4(H_Raw(min(select(v5100, 0x9423fu, Uload1(t252, (v83 + 500u)).x), 0xf423fu)), (v5103 + 16u));
          float v5118 = (1.0f / v5113.z);
          float v5119 = (v5086 - v5113.x);
          float v5121 = (v5086 - v5107.x);
          float v5124 = (1.0f / v5107.z);
          float v5129 = times(v5119, v5118);
          float v5132 = mad((-(v5085 - v5113.y)), (1.0f / v5113.w), 1.0f);
          float v5137 = times(v5121, v5124);
          float v5139 = mad((-(v5085 - v5107.y)), (1.0f / v5107.w), 1.0f);
          float4 v5148 = H_2D(min(Uload1(t252, (v83 + 352u)).x, 0xf423fu)).SampleLevel(s3, float2(v5129, v5132), 0.0f);
          float4 v5159 = H_2D(min(Uload1(t252, (v83 + 252u)).x, 0xf423fu)).SampleLevel(s3, float2(v5137, v5139), 0.0f);
          float4 v5170 = H_2D(min(Uload1(t252, (v83 + 448u)).x, 0xf423fu)).SampleLevel(s3, float2(v5129, v5132), 0.0f);
          float4 v5181 = H_2D(min(Uload1(t252, (v83 + 236u)).x, 0xf423fu)).SampleLevel(s3, float2(v5137, v5139), 0.0f);
          float v5186 = (v5113.z * 0.5f);
          float v5187 = (v5113.w * 0.5f);
          float v5188 = (1.0f / v5186);
          float v5190 = (1.0f / v5187);
          float v5194 = abs(((v5086 - v5186) - v5113.x));
          float v5201 = abs(((v5085 - v5187) - v5113.y));
          float v5208 = max(saturate(times(v5194, v5188)), saturate(times(v5201, v5190)));
          float v5211 = saturate((5.0000005f * ((-0.8f) + v5208)));
          float v5214 = ((v5211 * v5211) * mad((-2.0f), v5211, 3.0f));
          float v5225 = mad(v5214, (v5159.w - v5148.w), v5148.w);
          float v5229 = mad(v5214, (v5181.w - v5170.w), v5170.w);
          p5239 = (mad(v5214, (v5159.y - v5148.y), v5148.y) * v5225);
          p5240 = (mad(v5214, (v5159.z - v5148.z), v5148.z) * v5225);
          p5241 = (mad(v5214, (v5181.x - v5170.x), v5170.x) * v5229);
          p5242 = (mad(v5214, (v5181.y - v5170.y), v5170.y) * v5229);
          p5243 = (mad(v5214, (v5181.z - v5170.z), v5170.z) * v5229);
          p5244 = (mad(v5214, (v5159.x - v5148.x), v5148.x) * v5225);
        }
        if (((asuint(v5088.w) & 40u) != 40u))
        {
          p5256 = p5239;
          p5257 = p5240;
          p5258 = p5241;
          p5259 = p5242;
          p5260 = p5243;
          p5261 = p5244;
        }
        else
        {
          p5256 = (v5088.y * p5239);
          p5257 = (v5088.z * p5240);
          p5258 = (v2636.x * p5241);
          p5259 = (v2636.y * p5242);
          p5260 = (v2636.z * p5243);
          p5261 = (v5088.x * p5244);
        }
        if (((asuint(v5088.w) & 16u) == 0u))
        {
          p5290 = p5256;
          p5291 = p5257;
          p5292 = p5258;
          p5293 = p5259;
          p5294 = p5260;
          p5295 = p5261;
        }
        else
        {
          float4 v5266 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1792u));
          float4 v5272 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1808u));
          p5290 = mad(v5266.w, (v5266.y - p5256), p5256);
          p5291 = mad(v5266.w, (v5266.z - p5257), p5257);
          p5292 = mad(v5266.w, (v5272.x - p5258), p5258);
          p5293 = mad(v5266.w, (v5272.y - p5259), p5259);
          p5294 = mad(v5266.w, (v5272.z - p5260), p5260);
          p5295 = mad(v5266.w, (v5266.x - p5261), p5261);
        }
        float v5296 = max(p5293, p5290);
        float v5297 = max(p5292, p5295);
        float v5298 = max(p5294, p5291);
        float v5299 = (v2041.x + v5086);
        float v5300 = (v2041.y + v5085);
        float v5301 = (v2041.z + v5084);
        if ((1u == ubfe(1u, 1u, v171)))
        {
          float4 v5305 = Fload3(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1756u + v540));
          float4 v5310 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1792u + v540));
          float v5312 = (v5299 - v5305.x);
          float v5314 = (v5300 - v5305.y);
          float v5316 = (v5301 - v5305.z);
          float v5325 = max(max(asfloat((0x7fffffffu & asuint(v5312))), asfloat((0x7fffffffu & asuint(v5314)))), asfloat((0x7fffffffu & asuint(v5316))));
          float v5331 = sqrt(mad(v5301, v5301, mad(v5299, v5299, (v5300 * v5300))));
          uint v5332 = (uint)log2((v5310.x * v5325));
          if ((6u > v5332))
          {
            float4 v5340 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1784u + v540));
            float4 v5344 = Fload1(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1772u + v540));
            float v5348 = (1.0f / ((0.03125f * v5340.x) * (float)(1u << (v5332 & 31u))));
            float v5354 = (float)(int)asuint(v5344.x);
            float v5364 = mad(times(v5312, v5348), 0.5f, 0.5f);
            float v5365 = mad(times(v5314, v5348), 0.5f, 0.5f);
            float v5366 = mad(times(v5316, v5348), 0.5f, 0.5f);
            uint v5383 = (((asuint(v5344.x) * v5332) + (uint)times(v5354, v5364)) * asuint(v5344.x));
            uint v5387 = (((v5383 + (uint)times(v5354, v5365)) * asuint(v5344.x)) + (uint)times(v5354, v5366));
            p5389 = v5387;
          }
          else
          {
            p5389 = (uint)(-1);
          }
          uint v5398 = select(((uint)(-1) != p5389), (p5389 << 3u), (uint)(-1));
          if (((uint)(-1) != p5389))
          {
            float4 v5402 = H_Buf(min(Uload1(t252, (v83 + 176u)).x, 0xf423fu)).Load(min(v5398, 0x7ffffffu));
            p5411 = ((uint)(-256) & asuint(v5402.x));
            p5412 = (255u & asuint(v5402.x));
            p5413 = select((0u != ((uint)(-129) & asuint(v5402.x))), 1u, 0u);
          }
          else
          {
            p5411 = 0u;
            p5412 = 0u;
            p5413 = 0u;
          }
          if ((0u != p5413))
          {
            bool v5421 = ((int)Uload1(t252, (v83 + 136u)).x < (int)0u);
            uint4 v5428 = Uload1(t253, (min(Uload1(t252, (v83 + 136u)).x, 0x1fffffu) << 2u));
            bool v5431 = ((int)Uload1(t252, (v83 + 148u)).x < (int)0u);
            uint4 v5438 = Uload1(t253, (min(Uload1(t252, (v83 + 148u)).x, 0x1fffffu) << 2u));
            float v5440 = max(0.0001f, (0.000005f * v5331));
            float v5441 = (0.025f * v5331);
            p5443 = 0u;
            p5444 = 0.0f;
            p5445 = 0.0f;
            p5446 = 0.0f;
            [loop] for (;;) // 5442
            {
              if (p5443 == 0u)
              {
                p5465 = p5411;
              }
              else
              {
                if ((0u != ((1u << ((p5443 + (uint)(-1)) & 31u)) & p5412)))
                {
                  float4 v5458 = H_Buf(min(Uload1(t252, (v83 + 176u)).x, 0xf423fu)).Load(min((p5443 + v5398), 0x7ffffffu));
                  p5462 = asuint(v5458.x);
                }
                else
                {
                  p5462 = 0u;
                }
                p5465 = p5462;
              }
              uint v5466 = WaveActiveBitOr(p5465);
              if (v5466 == 0u)
              {
                p6777 = p5444;
                p6778 = p5445;
                p6779 = p5446;
              }
              else
              {
                uint v5469 = (p5443 << 5u);
                p5471 = 0u;
                p5472 = p5444;
                p5473 = p5445;
                p5474 = p5446;
                p5475 = v5466;
                [loop] for (;;) // 5470
                {
                  uint v5476 = WaveReadLaneFirst(p5475);
                  uint v5477 = firstbitlow(v5476);
                  uint v5479 = (1u << (v5477 & 31u));
                  if ((0u != (v5479 & p5465)))
                  {
                    uint v5486 = (((v5469 + v5477) + (uint)(-8)) << 9u);
                    uint v5487 = (v5486 | 32u);
                    uint v5490 = select(v5421, (Uload1(t252, (v83 + 136u)).x << 4u), v5428.x);
                    uint v5493 = min(max(v5486, (v5486 + v5490)), 0x7fffffc0u);
                    float4 v5494 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5493);
                    uint v5496 = (v5486 + 4u);
                    uint v5499 = min(max(v5496, (v5496 + v5490)), 0x7fffffc0u);
                    float4 v5500 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5499);
                    uint v5502 = (v5486 + 8u);
                    uint v5505 = min(max(v5502, (v5502 + v5490)), 0x7fffffc0u);
                    float4 v5506 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5505);
                    uint v5508 = (v5486 + 12u);
                    uint v5511 = min(max(v5508, (v5508 + v5490)), 0x7fffffc0u);
                    uint v5512 = (v5486 + 16u);
                    uint v5515 = min(max(v5512, (v5512 + v5490)), 0x7fffffc0u);
                    uint v5516 = (v5486 + 20u);
                    float4 v5520 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5516, (v5516 + v5490)), 0x7fffffc0u));
                    uint v5523 = (v5486 + 24u);
                    uint v5526 = min(max(v5523, (v5523 + v5490)), 0x7fffffc0u);
                    float4 v5527 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5526);
                    uint v5530 = (v5486 + 28u);
                    uint v5533 = min(max(v5530, (v5530 + v5490)), 0x7fffffc0u);
                    float4 v5537 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5487, (v5487 + v5490)), 0x7fffffc0u));
                    uint v5540 = (v5487 + 4u);
                    float4 v5544 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5540, (v5540 + v5490)), 0x7fffffc0u));
                    uint v5547 = (v5487 + 8u);
                    float4 v5551 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5547, (v5547 + v5490)), 0x7fffffc0u));
                    uint v5554 = (v5487 + 12u);
                    float4 v5558 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5554, (v5554 + v5490)), 0x7fffffc0u));
                    float v5562 = f16tof32((asuint(v5520.x) & 65535u));
                    float v5564 = f16tof32((asuint(v5520.x) >> 16u));
                    float v5567 = f16tof32((asuint(v5527.x) & 65535u));
                    float v5568 = f16tof32((asuint(v5537.x) >> 16u));
                    float v5570 = f16tof32((asuint(v5537.x) & 65535u));
                    float v5573 = f16tof32((asuint(v5544.x) & 65535u));
                    float v5581 = (v5500.x - v5300);
                    float v5583 = (v5494.x - v5299);
                    float v5584 = rsqrt(mad(v5567, v5567, mad(v5564, v5564, (v5562 * v5562))));
                    float v5587 = f16tof32((asuint(v5558.x) & 65535u));
                    float v5588 = f16tof32((asuint(v5558.x) >> 16u));
                    float v5590 = rsqrt(mad(v5573, v5573, mad(v5568, v5568, (v5570 * v5570))));
                    float v5591 = (v5506.x - v5301);
                    float v5596 = times(v5562, v5584);
                    float v5600 = times(v5564, v5584);
                    float v5604 = times(v5567, v5584);
                    float v5605 = mad(v5591, v5591, mad(v5583, v5583, (v5581 * v5581)));
                    float v5610 = times(v5573, v5590);
                    float v5611 = rsqrt(v5605);
                    float v5615 = times(v5570, v5590);
                    float v5619 = times(v5568, v5590);
                    float v5638 = (times(v5600, v5610) - times(v5604, v5619));
                    float v5639 = (times(v5604, v5615) - times(v5596, v5610));
                    float v5644 = times(v5611, v5583);
                    float v5648 = times(v5611, v5581);
                    float v5652 = times(v5611, v5591);
                    float v5659 = (times(v5596, v5619) - times(v5600, v5615));
                    if (((asuint(v5527.x) & 0x20000u) != 0u))
                    {
                      p5985 = 0.0f;
                    }
                    else
                    {
                      uint v5661 = (v5486 + 192u);
                      float4 v5665 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5661, (v5661 + v5490)), 0x7fffffc0u));
                      uint v5667 = (v5486 + 196u);
                      float4 v5671 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5667, (v5667 + v5490)), 0x7fffffc0u));
                      uint v5673 = (v5486 + 200u);
                      float4 v5677 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5673, (v5673 + v5490)), 0x7fffffc0u));
                      uint v5679 = (v5486 + 204u);
                      float4 v5683 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5679, (v5679 + v5490)), 0x7fffffc0u));
                      uint v5685 = (v5486 + 224u);
                      float4 v5689 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5685, (v5685 + v5490)), 0x7fffffc0u));
                      uint v5691 = (v5486 + 228u);
                      float4 v5695 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5691, (v5691 + v5490)), 0x7fffffc0u));
                      uint v5697 = (v5486 + 232u);
                      float4 v5701 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5697, (v5697 + v5490)), 0x7fffffc0u));
                      uint v5703 = (v5486 + 236u);
                      float4 v5707 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5703, (v5703 + v5490)), 0x7fffffc0u));
                      uint v5709 = (v5486 + 256u);
                      float4 v5713 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5709, (v5709 + v5490)), 0x7fffffc0u));
                      uint v5715 = (v5486 + 260u);
                      float4 v5719 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5715, (v5715 + v5490)), 0x7fffffc0u));
                      uint v5721 = (v5486 + 264u);
                      float4 v5725 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5721, (v5721 + v5490)), 0x7fffffc0u));
                      uint v5727 = (v5486 + 268u);
                      float4 v5731 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5727, (v5727 + v5490)), 0x7fffffc0u));
                      uint v5733 = (v5486 + 288u);
                      float4 v5737 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5733, (v5733 + v5490)), 0x7fffffc0u));
                      uint v5739 = (v5486 + 292u);
                      float4 v5743 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5739, (v5739 + v5490)), 0x7fffffc0u));
                      uint v5745 = (v5486 + 296u);
                      float4 v5749 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5745, (v5745 + v5490)), 0x7fffffc0u));
                      uint v5751 = (v5486 + 300u);
                      float4 v5755 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5751, (v5751 + v5490)), 0x7fffffc0u));
                      uint v5757 = (v5486 + 320u);
                      float4 v5761 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5757, (v5757 + v5490)), 0x7fffffc0u));
                      uint v5763 = (v5486 + 324u);
                      float4 v5767 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5763, (v5763 + v5490)), 0x7fffffc0u));
                      uint v5769 = (v5486 + 328u);
                      float4 v5773 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5769, (v5769 + v5490)), 0x7fffffc0u));
                      uint v5775 = (v5486 + 332u);
                      float4 v5779 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5775, (v5775 + v5490)), 0x7fffffc0u));
                      uint v5781 = (v5486 + 352u);
                      float4 v5785 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5781, (v5781 + v5490)), 0x7fffffc0u));
                      uint v5787 = (v5486 + 356u);
                      float4 v5791 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5787, (v5787 + v5490)), 0x7fffffc0u));
                      uint v5793 = (v5486 + 360u);
                      float4 v5797 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5793, (v5793 + v5490)), 0x7fffffc0u));
                      uint v5799 = (v5486 + 364u);
                      float4 v5803 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5799, (v5799 + v5490)), 0x7fffffc0u));
                      uint v5805 = (v5486 + 384u);
                      float4 v5809 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5805, (v5805 + v5490)), 0x7fffffc0u));
                      uint v5811 = (v5486 + 388u);
                      float4 v5815 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5811, (v5811 + v5490)), 0x7fffffc0u));
                      uint v5817 = (v5486 + 392u);
                      float4 v5821 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5817, (v5817 + v5490)), 0x7fffffc0u));
                      uint v5823 = (v5486 + 396u);
                      float4 v5827 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5823, (v5823 + v5490)), 0x7fffffc0u));
                      float4 v5833 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1804u + select(v2012, (Uload1(t252, (v83 + 124u)).x << 4u), v2019.x)));
                      if (((asuint(v5833.x) & 0x200000u) == 0u))
                      {
                        p5847 = 1.0f;
                      }
                      else
                      {
                        p5847 = select((((asuint(v5527.x) & 0x800000u) == 0u) & (ubfe(1u, 22u, asuint(v5527.x)) == 1u)), 0.0f, 1.0f);
                      }
                      float v5850 = select(((asuint(v5527.x) & 0x100000u) == 0u), p5847, 0.0f);
                      if (((asuint(v5527.x) & 0x1000000u) == 0u))
                      {
                        p5967 = v5850;
                      }
                      else
                      {
                        uint v5854 = (v5486 + 60u);
                        float4 v5858 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5854, (v5854 + v5490)), 0x7fffffc0u));
                        if ((asuint(v5858.x) < 0x1000000u))
                        {
                          p5956 = 1.0f;
                        }
                        else
                        {
                          uint v5863 = (v5486 + 160u);
                          uint v5864 = (asuint(v5858.x) >> 24u);
                          float4 v5869 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5863, (v5863 + v5490)), 0x7fffffc0u));
                          uint v5871 = (v5486 + 164u);
                          float4 v5875 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5871, (v5871 + v5490)), 0x7fffffc0u));
                          uint v5877 = (v5486 + 168u);
                          float4 v5881 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5877, (v5877 + v5490)), 0x7fffffc0u));
                          uint v5883 = (v5486 + 172u);
                          float4 v5887 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5883, (v5883 + v5490)), 0x7fffffc0u));
                          float v5896 = saturate((mad((-v5881.x), v5591, mad(v5869.x, (-v5583), (-(v5875.x * v5581)))) + v5887.x));
                          float v5897 = (v5896 * v5896);
                          if ((v5864 < 2u))
                          {
                            p5956 = v5897;
                          }
                          else
                          {
                            p5902 = 0u;
                            p5903 = 1u;
                            p5904 = v5897;
                            [loop] for (;;) // 5901
                            {
                              float v5915 = select((p5903 == 4u), v5737.x, select((p5903 == 3u), v5713.x, select((p5903 == 2u), v5689.x, select((p5903 == 1u), v5665.x, v5869.x))));
                              float v5924 = select((p5903 == 4u), v5743.x, select((p5903 == 3u), v5719.x, select((p5903 == 2u), v5695.x, select((p5903 == 1u), v5671.x, v5875.x))));
                              float v5931 = mad((-v5583), select((p5903 == 7u), v5809.x, select((p5903 == 6u), v5785.x, select((p5903 == 5u), v5761.x, v5915))), ((-v5581) * select((p5903 == 7u), v5815.x, select((p5903 == 6u), v5791.x, select((p5903 == 5u), v5767.x, v5924)))));
                              float v5932 = select((p5903 == 4u), v5749.x, select((p5903 == 3u), v5725.x, select((p5903 == 2u), v5701.x, select((p5903 == 1u), v5677.x, v5881.x))));
                              float v5936 = mad((-v5591), select((p5903 == 7u), v5821.x, select((p5903 == 6u), v5797.x, select((p5903 == 5u), v5773.x, v5932))), v5931);
                              float v5939 = select((p5903 == 4u), v5755.x, select((p5903 == 3u), v5731.x, select((p5903 == 2u), v5707.x, select((p5903 == 1u), v5683.x, v5887.x))));
                              uint v5943 = (p5903 + 1u);
                              float v5945 = saturate((v5936 + select((p5903 == 7u), v5827.x, select((p5903 == 6u), v5803.x, select((p5903 == 5u), v5779.x, v5939)))));
                              v5948 = ((v5945 * v5945) * p5904);
                              uint v5949 = (p5902 + 1u);
                              if (((v5943 >= v5864) | (v5949 >= 4096u)))
                              {
                                break;
                              }
                              else
                              {
                                p5902 = v5949;
                                p5903 = v5943;
                                p5904 = v5948;
                                continue;
                              }
                            }
                            p5956 = v5948;
                          }
                        }
                        float4 v5958 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5526);
                        p5967 = (v5850 * select((ubfe(1u, 27u, asuint(v5958.x)) == 1u), (1.0f - p5956), p5956));
                      }
                      float4 v5968 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5515);
                      float v5971 = (1.0f / v5440);
                      float v5982 = ((f16tof32((32736u & (asuint(v5968.x) >> 17u))) * p5967) * saturate(times(v5587, v5971)));
                      p5985 = v5982;
                    }
                    float4 v5986 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5526);
                    uint v5989 = (asuint(v5986.x) >> 30u);
                    if (((0.0f < p5985) | (0.0f > p5985)))
                    {
                      uint v5996 = (v5486 + 56u);
                      float v6000 = (v5587 * v5587);
                      float v6002 = mad(v5604, v5591, mad(v5596, v5583, times(v5600, v5581)));
                      float4 v6006 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v5996, (v5996 + v5490)), 0x7fffffc0u));
                      uint v6008 = (v5486 + 60u);
                      float4 v6012 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v6008, (v6008 + v5490)), 0x7fffffc0u));
                      uint v6015 = (v5486 + 88u);
                      float4 v6019 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v6015, (v6015 + v5490)), 0x7fffffc0u));
                      uint v6021 = (v5486 + 92u);
                      float4 v6025 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v6021, (v6021 + v5490)), 0x7fffffc0u));
                      float4 v6029 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5511);
                      float v6033 = f16tof32((asuint(v6012.x) & 65535u));
                      float v6035 = f16tof32((asuint(v6029.x) & 65535u));
                      if ((v5989 != 1u))
                      {
                        if ((v5989 != 0u))
                        {
                          if ((v5989 != 2u))
                          {
                            if ((0.0f > v6002))
                            {
                              float v6285 = (v6035 * v5605);
                              float v6295 = mad((-v5591), v5610, mad((-v5583), v5615, (-times(v5619, v5581))));
                              float v6296 = mad((-v5591), v5659, mad((-v5583), v5638, (-times(v5639, v5581))));
                              float4 v6297 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5533);
                              float v6311 = times(v5587, v5619);
                              float v6314 = (-select((0.0f <= v6295), v5587, (0.0f - v5587)));
                              float v6315 = mad(v6314, v5619, mad((-v6296), v5639, (-v5581)));
                              float v6316 = mad(v6314, v5615, mad((-v6296), v5638, (-v5583)));
                              float v6317 = mad(v6314, v5610, mad((-v6296), v5659, (-v5591)));
                              float v6330 = rsqrt(mad(v6317, v6317, mad(v6316, v6316, (v6315 * v6315))));
                              float v6335 = times(v6330, v6315);
                              float v6350 = mad(v5615, times(v6330, v6316), times(v5619, v6335));
                              float v6351 = mad(v5610, times(v6330, v6317), v6350);
                              float v6356 = mad(select((0.0f <= v6295), (-v6351), v6351), f16tof32((asuint(v6297.x) & 65535u)), f16tof32((asuint(v6297.x) >> 16u)));
                              float v6357 = saturate(v6356);
                              float v6360 = times(v5587, v5615);
                              float v6367 = times(v5588, v5638);
                              float v6369 = (-select((0.0f <= v6296), v5588, (0.0f - v5588)));
                              float v6370 = mad(v6369, v5639, mad((-v6295), v5619, (-v5581)));
                              float v6371 = mad(v6369, v5638, mad((-v6295), v5615, (-v5583)));
                              float v6372 = mad(v6369, v5659, mad((-v6295), v5610, (-v5591)));
                              float v6378 = rsqrt(mad(v6372, v6372, mad(v6371, v6371, (v6370 * v6370))));
                              float v6383 = times(v6378, v6370);
                              float v6397 = mad(v5638, times(v6378, v6371), times(v5639, v6383));
                              float v6399 = mad(v5659, times(v6378, v6372), v6397);
                              float v6400 = ((v5583 - v6360) - v6367);
                              float v6403 = mad(select((0.0f <= v6296), (-v6399), v6399), f16tof32((asuint(v5551.x) & 65535u)), f16tof32((asuint(v5551.x) >> 16u)));
                              float v6404 = saturate(v6403);
                              float v6407 = times(v5587, v5610);
                              float v6408 = (v6360 - v6367);
                              float v6412 = times(v5588, v5639);
                              float v6413 = ((v5581 - v6311) - v6412);
                              float v6417 = times(v5588, v5659);
                              float v6418 = (v6367 + (v6360 + v5583));
                              float v6420 = (v6407 - v6417);
                              float v6422 = (v6311 - v6412);
                              float v6423 = (v6412 + (v6311 + v5581));
                              float v6425 = (v6420 + v5591);
                              float v6426 = (v5591 - v6420);
                              float v6428 = ((v5591 - v6407) - v6417);
                              float v6429 = (v6422 + v5581);
                              float v6431 = (v6408 + v5583);
                              float v6432 = (v6417 + (v6407 + v5591));
                              float v6433 = (v5581 - v6422);
                              float v6434 = (v5583 - v6408);
                              float v6437 = rsqrt(mad(v6428, v6428, mad(v6400, v6400, (v6413 * v6413))));
                              float v6438 = ((((v6019.x * p5985) * saturate(mad(v5605, v6033, v6006.x))) * mad((-2.0f), v6357, 3.0f)) * mad(v6404, (-2.0f), 3.0f));
                              float v6443 = times(v6437, v6400);
                              float v6447 = times(v6437, v6413);
                              float v6451 = times(v6437, v6428);
                              float v6455 = rsqrt(mad(v6425, v6425, mad(v6431, v6431, (v6429 * v6429))));
                              float v6460 = times(v6455, v6431);
                              float v6464 = times(v6455, v6425);
                              float v6468 = times(v6455, v6429);
                              float v6482 = mad(v6468, v6443, (-times(v6460, v6447)));
                              float v6484 = mad(v6460, v6451, (-times(v6464, v6443)));
                              float v6487 = rsqrt(mad(v6432, v6432, mad(v6418, v6418, (v6423 * v6423))));
                              float v6492 = times(v6487, v6432);
                              float v6496 = times(v6487, v6418);
                              float v6500 = times(v6487, v6423);
                              float v6508 = rsqrt(mad(v6426, v6426, mad(v6434, v6434, (v6433 * v6433))));
                              float v6513 = times(v6508, v6434);
                              float v6517 = times(v6508, v6433);
                              float v6521 = times(v6508, v6426);
                              float v6528 = mad(v6464, v6447, (-times(v6468, v6451)));
                              float v6531 = rsqrt(mad(v6482, v6482, mad(v6528, v6528, (v6484 * v6484))));
                              float v6536 = times(v6531, v6528);
                              float v6540 = times(v6531, v6484);
                              float v6544 = times(v6531, v6482);
                              float v6550 = mad(v6496, v6464, (-times(v6492, v6460)));
                              float v6557 = mad(v6492, v6468, (-times(v6500, v6464)));
                              float v6562 = mad(v6500, v6460, (-times(v6496, v6468)));
                              float v6566 = rsqrt(mad(v6562, v6562, mad(v6557, v6557, (v6550 * v6550))));
                              float v6571 = times(v6566, v6557);
                              float v6575 = times(v6566, v6550);
                              float v6579 = times(v6566, v6562);
                              float v6585 = mad(v6513, v6492, (-times(v6521, v6496)));
                              float v6587 = mad(v6521, v6500, (-times(v6517, v6492)));
                              float v6593 = mad(v6517, v6496, (-times(v6513, v6500)));
                              float v6597 = rsqrt(mad(v6593, v6593, mad(v6587, v6587, (v6585 * v6585))));
                              float v6602 = times(v6597, v6587);
                              float v6606 = times(v6597, v6585);
                              float v6610 = times(v6597, v6593);
                              float v6615 = mad(v6517, v6451, (-times(v6521, v6447)));
                              float v6623 = mad(v6521, v6443, (-times(v6513, v6451)));
                              float v6625 = mad(v6513, v6447, (-times(v6517, v6443)));
                              float v6629 = rsqrt(mad(v6625, v6625, mad(v6615, v6615, (v6623 * v6623))));
                              float v6634 = times(v6629, v6615);
                              float v6638 = times(v6629, v6623);
                              float v6642 = times(v6629, v6625);
                              float v6649 = mad(v6544, v6579, mad(v6536, v6571, times(v6540, v6575)));
                              float v6650 = abs(v6649);
                              float v6655 = sqrt((1.0f - v6650));
                              float v6657 = mad(mad(mad(mad((-0.0043601324f), v6650, 0.019467467f), v6650, (-0.045130268f)), v6650, 0.08797309f), v6650, (-0.21453293f));
                              float v6658 = mad(v6657, v6650, 1.5707964f);
                              float v6667 = mad(v6579, v6610, mad(v6571, v6602, times(v6575, v6606)));
                              float v6668 = abs(v6667);
                              float v6673 = sqrt((1.0f - v6668));
                              float v6675 = mad(mad(mad(mad((-0.0043601324f), v6668, 0.019467467f), v6668, (-0.045130268f)), v6668, 0.08797309f), v6668, (-0.21453293f));
                              float v6676 = mad(v6675, v6668, 1.5707964f);
                              float v6689 = mad(v6610, v6642, mad(v6602, v6634, times(v6606, v6638)));
                              float v6690 = mad(v6642, v6544, mad(v6634, v6536, times(v6638, v6540)));
                              float v6691 = abs(v6689);
                              float v6694 = abs(v6690);
                              float v6699 = sqrt((1.0f - v6691));
                              float v6702 = sqrt((1.0f - v6694));
                              float v6704 = mad(mad(mad(mad((-0.0043601324f), v6691, 0.019467467f), v6691, (-0.045130268f)), v6691, 0.08797309f), v6691, (-0.21453293f));
                              float v6705 = mad(mad(mad(mad((-0.0043601324f), v6694, 0.019467467f), v6694, (-0.045130268f)), v6694, 0.08797309f), v6694, (-0.21453293f));
                              float v6706 = mad(v6704, v6691, 1.5707964f);
                              float v6707 = mad(v6705, v6694, 1.5707964f);
                              float v6718 = (((-6.2831855f) + select((0.0f > v6649), (v6658 * v6655), mad((-v6658), v6655, 3.1415927f))) + select((0.0f > v6667), (v6676 * v6673), mad((-v6676), v6673, 3.1415927f)));
                              float v6722 = ((v6718 + select((0.0f > v6689), (v6706 * v6699), mad((-v6706), v6699, 3.1415927f))) + select((0.0f > v6690), (v6707 * v6702), mad((-v6707), v6702, 3.1415927f)));
                              float v6725 = ((saturate(mad((-v6285), v6285, 1.0f)) * v6357) * v6404);
                              p6730 = ((v6438 * (v6725 * v6725)) * max(0.0f, v6722));
                            }
                            else
                            {
                              p6730 = 0.0f;
                            }
                            p6732 = p6730;
                          }
                          else
                          {
                            float4 v6181 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5493);
                            float4 v6183 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5499);
                            float4 v6185 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5505);
                            float v6187 = (0.5f * v5588);
                            float v6191 = times(v5596, v5588);
                            float v6194 = times(v5600, v5588);
                            float v6197 = times(v5604, v5588);
                            float v6211 = (v6183.x - times(v5600, v6187));
                            float v6212 = (v6181.x - times(v5596, v6187));
                            float v6213 = (v6185.x - times(v5604, v6187));
                            float v6214 = (1.0f / mad(v6197, v6197, mad(v6194, v6194, (v6191 * v6191))));
                            float v6215 = (v5300 - v6211);
                            float v6227 = mad(v6197, (v5301 - v6213), mad(v6191, (v5299 - v6212), times(v6194, v6215)));
                            float v6233 = saturate(times(v6227, v6214));
                            float v6234 = mad(v6194, v6233, (v6211 - v5300));
                            float v6235 = mad(v6191, v6233, (v6212 - v5299));
                            float v6236 = mad(v6197, v6233, (v6213 - v5301));
                            float v6239 = mad(v6236, v6236, mad(v6235, v6235, (v6234 * v6234)));
                            float v6244 = times(v6035, v6239);
                            float v6250 = saturate(mad((-v6244), v6244, 1.0f));
                            float v6251 = (1.0f / (v6239 + v5441));
                            p6261 = (((v6250 * v6250) * p5985) * saturate(mad(v6033, v6239, v6006.x)));
                            p6262 = times(v6000, v6251);
                            float v6267 = times(v6019.x, p6262);
                            p6732 = times(v6267, p6261);
                          }
                        }
                        else
                        {
                          float v6162 = (v6035 * v5605);
                          float v6168 = saturate(mad((-v6162), v6162, 1.0f));
                          float v6169 = (1.0f / (v5605 + v5441));
                          p6261 = (((v6168 * v6168) * p5985) * saturate(mad(v5605, v6033, v6006.x)));
                          p6262 = times(v6000, v6169);
                          float v6267 = times(v6019.x, p6262);
                          p6732 = times(v6267, p6261);
                        }
                      }
                      else
                      {
                        uint v6037 = (v5486 + 64u);
                        float v6038 = (v6035 * v5605);
                        float v6040 = mad(v5600, v6002, (-v5581));
                        float v6052 = mad(v5596, v6002, (-v5583));
                        float v6055 = mad(v5604, v6002, (-v5591));
                        float v6061 = saturate(mad((-v6038), v6038, 1.0f));
                        float v6065 = saturate(mad((-v5604), v5652, mad(v5596, (-v5644), (-times(v5600, v5648)))));
                        float4 v6071 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v6037, (v6037 + v5490)), 0x7fffffc0u));
                        uint v6074 = (v5486 + 68u);
                        float4 v6078 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), min(max(v6074, (v6074 + v5490)), 0x7fffffc0u));
                        float v6085 = saturate((max(0.0f, ((-v6002) - f16tof32((asuint(v6025.x) >> 16u)))) * f16tof32((asuint(v6025.x) & 65535u))));
                        float4 v6089 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5533);
                        float v6092 = (0.003921569f * (float)(asuint(v6071.x) >> 24u));
                        float v6097 = (times(v5600, v6092) + v5581);
                        float v6100 = f16tof32((asuint(v6078.x) >> 16u));
                        float v6108 = (times(v5596, v6092) + v5583);
                        float v6112 = (times(v5604, v6092) + v5591);
                        float v6123 = saturate(mad(v6065, f16tof32((asuint(v6089.x) & 65535u)), f16tof32((asuint(v6089.x) >> 16u))));
                        float v6127 = (v6123 * v6123);
                        float v6132 = (1.0f / ((v6000 + v5441) + mad(v6112, v6112, mad(v6108, v6108, (v6097 * v6097)))));
                        float v6135 = (mad(((f16tof32((asuint(v6078.x) & 65535u)) - v6100) * (v6085 * v6085)), mad(v6085, (-2.0f), 3.0f), v6100) * sqrt(mad(v6055, v6055, mad(v6052, v6052, (v6040 * v6040)))));
                        float v6136 = saturate(v6135);
                        float v6145 = times(v6000, v6132);
                        float v6146 = (((((v6061 * v6061) * p5985) * saturate(mad(v5605, v6033, v6006.x))) * v6123) * mad((v6127 * v6127), mad((-v6123), v6123, mad((-v6123), v6123, 3.0f)), mad(v6123, (-v6123), v6123)));
                        float v6153 = times(v6019.x, v6145);
                        float v6154 = (v6146 * mad((-(v6136 * v6136)), mad(v6136, (-2.0f), 3.0f), 1.0f));
                        p6732 = times(v6153, v6154);
                      }
                      float4 v6733 = Fload1(H_Raw(min(select(v5421, 0x9423fu, Uload1(t252, (v83 + 136u)).x), 0xf423fu)), v5515);
                      float4 v6742 = Fload4(H_Raw(min(select(v5431, 0x9423fu, Uload1(t252, (v83 + 148u)).x), 0xf423fu)), (((asuint(v6733.x) & 511u) << 4u) + select(v5431, (Uload1(t252, (v83 + 148u)).x << 4u), v5438.x)));
                      p6751 = p6732;
                      p6752 = (v6742.z * v6742.w);
                      p6753 = (v6742.y * v6742.w);
                      p6754 = (v6742.x * v6742.w);
                    }
                    else
                    {
                      p6751 = 0.0f;
                      p6752 = 0.0f;
                      p6753 = 0.0f;
                      p6754 = 0.0f;
                    }
                    float v6758 = select((p6751 == 0.0f), 0.0f, (0.07957747f * p6751));
                    p6766 = select((0.0f < p6751), mad(v6758, p6752, p5472), p5472);
                    p6767 = select((0.0f < p6751), mad(v6758, p6753, p5473), p5473);
                    p6768 = select((0.0f < p6751), mad(v6758, p6754, p5474), p5474);
                  }
                  else
                  {
                    p6766 = p5472;
                    p6767 = p5473;
                    p6768 = p5474;
                  }
                  uint v6769 = (v5479 ^ v5476);
                  if (v5476 == v5479)
                  {
                    break;
                  }
                  else
                  {
                    p5471 = (p5471 + 1u);
                    p5472 = p6766;
                    p5473 = p6767;
                    p5474 = p6768;
                    p5475 = v6769;
                    continue;
                  }
                }
                p6777 = p6766;
                p6778 = p6767;
                p6779 = p6768;
              }
              uint v6780 = (p5443 + 1u);
              if (v6780 == 8u)
              {
                break;
              }
              else
              {
                p5443 = v6780;
                p5444 = p6777;
                p5445 = p6778;
                p5446 = p6779;
                continue;
              }
            }
            p6784 = p6777;
            p6785 = p6778;
            p6786 = p6779;
          }
          else
          {
            p6784 = 0.0f;
            p6785 = 0.0f;
            p6786 = 0.0f;
          }
        }
        else
        {
          p6784 = 0.0f;
          p6785 = 0.0f;
          p6786 = 0.0f;
        }
        float4 v6788 = Fload3(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 1872u));
        uint v6793 = select(v2599, (Uload1(t252, (v6 + 60u)).x << 4u), 0u);
        float4 v6795 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 48u));
        float4 v6799 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 560u));
        if ((asuint(v6795.w) == 0u))
        {
          float4 v7090 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 528u));
          float4 v7096 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 544u));
          float v7104 = (v6799.w + mad(v6799.z, v5084, mad(v6799.y, v5085, (v6799.x * v5086))));
          float4 v7108 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (580u + v540));
          float v7115 = (v7090.w + mad(v7090.z, v5084, mad(v7090.y, v5085, (v7090.x * v5086))));
          float v7116 = (v7096.w + mad(v7096.z, v5084, mad(v7096.y, v5085, (v7096.x * v5086))));
          float v7117 = mad(v7115, 2.0f, (-1.0f));
          float v7119 = mad(v7116, 2.0f, (-1.0f));
          uint v7125 = (0x7fffffffu & asuint(v7117));
          uint v7126 = (0x7fffffffu & asuint(v7119));
          if (((abs(v7119) > 1.0f) | (abs(v7117) > 1.0f)))
          {
            p7143 = 1.0f;
            p7144 = 0.0f;
            p7145 = 0.0f;
            p7146 = 0.0f;
          }
          else
          {
            float4 v7137 = H_2D(min(Uload1(t252, (v83 + 356u)).x, 0xf423fu)).SampleLevel(s3, float2(v7115, v7116), 1.0f);
            p7143 = saturate((10.0f * ((-0.9f) + max(asfloat(v7125), asfloat(v7126)))));
            p7144 = v7137.x;
            p7145 = v7137.y;
            p7146 = v7137.z;
          }
          float v7154 = saturate((exp2(((-1.442695f) * min(p7146, max(0.0f, mad(p7145, v7104, (-p7144)))))) + v7108.y));
          p7159 = (0.0f - v275);
          p7160 = mad((v7108.x - v7154), p7143, v7154);
        }
        else
        {
          float4 v6807 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 528u));
          float4 v6813 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 544u));
          float v6821 = (v6799.w + mad(v6799.z, v5301, mad(v6799.y, v5300, (v6799.x * v5299))));
          float4 v6825 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (580u + v540));
          float v6832 = (v6807.w + mad(v6807.z, v5301, mad(v6807.y, v5300, (v6807.x * v5299))));
          float v6833 = (v6813.w + mad(v6813.z, v5301, mad(v6813.y, v5300, (v6813.x * v5299))));
          float v6834 = (0.0f - v275);
          float v6835 = mad(v6832, 2.0f, (-1.0f));
          float v6837 = mad(v6833, 2.0f, (-1.0f));
          uint v6843 = (0x7fffffffu & asuint(v6835));
          uint v6844 = (0x7fffffffu & asuint(v6837));
          if (((abs(v6837) > 1.0f) | (abs(v6835) > 1.0f)))
          {
            p6861 = 0.0f;
            p6862 = 0.0f;
            p6863 = 0.0f;
            p6864 = 1.0f;
          }
          else
          {
            float4 v6849 = H_2D(min(Uload1(t252, (v83 + 356u)).x, 0xf423fu)).SampleLevel(s3, float2(v6832, v6833), 1.0f);
            p6861 = v6849.x;
            p6862 = v6849.y;
            p6863 = v6849.z;
            p6864 = saturate((10.0f * ((-0.9f) + max(asfloat(v6843), asfloat(v6844)))));
          }
          float4 v6870 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), v6793);
          float4 v6875 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 16u));
          float4 v6881 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 32u));
          float4 v6886 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 144u));
          float4 v6891 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 160u));
          float4 v6896 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 176u));
          float4 v6901 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 192u));
          float v6906 = saturate((exp2(((-1.442695f) * min(p6863, max(0.0f, mad(p6862, v6821, (-p6861)))))) + v6825.y));
          float4 v6908 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 368u));
          float v6912 = mad((v6825.x - v6906), p6864, v6906);
          float4 v6919 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 208u));
          float4 v6924 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 224u));
          float4 v6929 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 240u));
          float4 v6934 = Fload3(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 256u));
          float v6938 = mad(v6881.z, v5301, mad(v6875.z, v5300, (v6870.z * v5299)));
          float v6940 = mad(v6881.y, v5301, mad(v6875.y, v5300, (v6870.y * v5299)));
          float v6941 = mad(v6881.x, v5301, mad(v6875.x, v5300, (v6870.x * v5299)));
          float v6942 = (0.5f - (v6908.z * 0.5f));
          float v6943 = mad(v6886.y, v6940, v6919.y);
          float v6944 = mad(v6886.x, v6941, v6919.x);
          float v6945 = mad(v6886.z, v6938, v6919.z);
          float v6948 = max(abs(v6944), abs(v6943));
          if (!(v6942 > v6948))
          {
            p6963 = 8u;
          }
          else
          {
            float4 v6956 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1324u + select(v2012, (Uload1(t252, (v83 + 124u)).x << 4u), v2019.x)));
            p6963 = select((asuint(v6956.x) == 0x3f800000u), 9u, 8u);
          }
          float v6965 = mad(v6891.y, v6940, v6924.y);
          float v6966 = mad(v6891.x, v6941, v6924.x);
          float v6967 = mad(v6896.y, v6940, v6929.y);
          float v6968 = mad(v6896.x, v6941, v6929.x);
          float4 v6973 = Fload3(H_Raw(min(select(v5061, 0x9423fu, Uload1(t252, v6).x), 0xf423fu)), (272u + select(v5061, (Uload1(t252, v6).x << 4u), v5068.x)));
          float4 v6978 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 272u));
          float4 v6984 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 288u));
          float v6991 = max(abs(v6966), abs(v6965));
          float4 v6993 = Fload4(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 304u));
          float4 v6999 = Fload1(H_Raw(min(select(v2599, 0x9423fu, Uload1(t252, (v6 + 60u)).x), 0xf423fu)), (v6793 + 336u));
          float v7005 = mad(v6901.y, v6940, v6934.y);
          uint v7006 = select((v6942 > v6991), (2u | p6963), p6963);
          float v7009 = max(abs(v6968), abs(v6967));
          float v7019 = (1.0f / v6999.x);
          uint v7020 = firstbitlow(select((v6942 > v7009), (4u | v7006), v7006));
          float v7023 = min(1.0f, min(min(v6948, v6991), v7009));
          float v7027 = saturate((mad(v6973.z, v6834, mad((-v288), v6973.x, ((-v296) * v6973.y))) + 1.0f));
          float v7041 = select((3u == v7020), v6978.w, select((2u == v7020), v6978.z, select((1u == v7020), v6978.y, v6978.x)));
          float v7048 = select((3u == v7020), mad(v6901.z, v6938, v6934.z), select((2u == v7020), mad(v6896.z, v6938, v6929.z), select((1u == v7020), mad(v6891.z, v6938, v6924.z), v6945)));
          float v7049 = mad(v6901.x, v6941, v6934.x);
          float v7053 = mad(times(v7027, v7019), select((3u == v7020), v6984.w, select((2u == v7020), v6984.z, select((1u == v7020), v6984.y, v6984.x))), v7041);
          float v7057 = ((0.5f + (float)(int)v7020) + select((3u == v7020), v7005, select((2u == v7020), v6967, select((1u == v7020), v6965, v6943))));
          float v7061 = mad((-0.25f), min(v7053, select((3u == v7020), v6993.w, select((2u == v7020), v6993.z, select((1u == v7020), v6993.y, v6993.x)))), (v7048 - v7041));
          float4 v7070 = H_2D(min(Uload1(t252, (v83 + 240u)).x, 0xf423fu)).SampleCmpLevelZero(s5, float2((0.5f + select((3u == v7020), v7049, select((2u == v7020), v6968, select((1u == v7020), v6966, v6944)))), (0.25f * v7057)), v7061).xxxx;
          if ((3.0f == v6795.w))
          {
            p7079 = v7023;
          }
          else
          {
            p7079 = min(v7023, max(abs(v7049), abs(v7005)));
          }
          float v7081 = saturate(mad(p7079, 16.666668f, (-7.0f)));
          p7159 = v6834;
          p7160 = ((saturate(mad(v7081, v7081, 1.0f)) * saturate(mad(v7081, v7081, v7070.x))) * v6912);
        }
        float v7163 = log2(((-0.000125f) * v2041.z));
        float v7165 = (v6788.x * 0.5f);
        float v7166 = (v6788.y * 0.5f);
        float v7171 = rsqrt(mad(v275, v275, mad(v288, v288, (v296 * v296))));
        float v7172 = min(150.0f, v5081);
        float4 v7174 = Fload3(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (236u + v540));
        float v7178 = (v6788.z * v6788.z);
        float4 v7184 = Fload1(H_Raw(min(select(v2619, 0x9423fu, Uload1(t252, (v83 + 144u)).x), 0xf423fu)), (84u + select(v2619, (Uload1(t252, (v83 + 144u)).x << 4u), v2626.x)));
        float4 v7190 = Fload3(H_Raw(min(select(v5061, 0x9423fu, Uload1(t252, v6).x), 0xf423fu)), (300u + select(v5061, (Uload1(t252, v6).x << 4u), v5068.x)));
        float v7194 = (v6788.x * v6788.x);
        float v7195 = (v6788.y * v6788.y);
        float v7199 = times(v7171, v296);
        float v7206 = (1.0f / v5297);
        float v7207 = (1.0f - v7178);
        float v7210 = (1.0f - v7194);
        float v7211 = (1.0f / v5296);
        float v7212 = ((-1.442695f) * v5296);
        float4 v7220 = H_1D(min(Uload1(t252, (v83 + 440u)).x, 0xf423fu)).SampleLevel(s3, float1(exp2(select((v7163 == 0.0f), 0.0f, (0.25f * v7163)))), 0.0f);
        float v7224 = (1.0f - v7195);
        float v7225 = (v6788.z * 0.5f);
        float v7229 = mad(v7174.x, times(v7171, v288), times(v7174.y, v7199));
        float v7230 = (v7166 * 0.5f);
        float v7231 = (v7225 * v7225);
        float v7232 = (v7166 * v7166);
        float v7233 = (v7230 * v7230);
        float v7234 = (1.0f - v7231);
        float v7235 = (v7165 * v7165);
        float v7236 = (v7165 * 0.5f);
        float v7237 = (1.0f - v7233);
        float v7238 = ((-1.442695f) * v5298);
        float v7243 = times(p5295, v7206);
        float v7244 = exp2((v7212 * v7172));
        float v7246 = (1.0f - v7232);
        float v7248 = (1.0f - v7235);
        float v7251 = (v7236 * v7236);
        float v7252 = (1.0f - v7251);
        float v7256 = mad(mad(v7174.z, times(v7171, v275), v7229), (-2.0f), 0.0f);
        float v7263 = (1.0f / max(0.0001f, v7174.z));
        float v7268 = log2(mad(v7256, v6788.x, (1.0f + v7194)));
        float v7270 = (0.5f * v7225);
        float v7271 = (v7270 * v7270);
        float v7273 = log2(mad(v7256, v6788.y, (1.0f + v7195)));
        float v7274 = max(0.0f, (v2636.w - v5084));
        float v7276 = ((-1.442695f) * v5297);
        float v7278 = log2(mad(v7256, v6788.z, (1.0f + v7178)));
        float v7289 = times(v7274, v7263);
        float v7291 = exp2((v7238 * v7172));
        float v7294 = mad(p7159, v7263, 1.0f);
        float v7299 = log2(mad(v7256, v7166, (1.0f + v7232)));
        float v7304 = (1.0f - v7271);
        float v7306 = log2(mad(v7256, v7165, (1.0f + v7235)));
        float v7312 = log2(mad(v7256, v7225, (1.0f + v7231)));
        float v7316 = log2(mad(v7230, v7256, (1.0f + v7233)));
        float v7317 = log2(mad(v7236, v7256, (1.0f + v7251)));
        float v7321 = log2(mad(v7256, v7270, (1.0f + v7271)));
        float v7325 = (1.0f / v5298);
        float v7331 = times(v7294, v7172);
        float v7345 = (1.0f / v7294);
        float v7364 = (1.0f - exp2(times(v7238, v7331)));
        float v7365 = exp2(times(v7238, v7289));
        float v7372 = times(v7365, v7364);
        float v7373 = (1.0f / exp2(select((v7268 == 0.0f), 0.0f, (1.5f * v7268))));
        float v7379 = saturate(times(v7372, v7345));
        float v7380 = (1.0f / exp2(select((v7273 == 0.0f), 0.0f, (1.5f * v7273))));
        float v7381 = (1.0f - exp2(times(v7276, v7331)));
        float v7382 = (1.0f / exp2(select((v7278 == 0.0f), 0.0f, (1.5f * v7278))));
        float v7387 = times(v7210, v7373);
        float v7388 = exp2(times(v7276, v7289));
        float v7393 = times(v7224, v7380);
        float v7397 = (1.0f / exp2(select((v7306 == 0.0f), 0.0f, (1.5f * v7306))));
        float v7402 = times(v7207, v7382);
        float v7406 = (1.0f / exp2(select((v7299 == 0.0f), 0.0f, (1.5f * v7299))));
        float v7411 = times(v7388, v7381);
        float v7415 = (1.0f / exp2(select((v7312 == 0.0f), 0.0f, (1.5f * v7312))));
        float v7425 = saturate(times(v7411, v7345));
        float v7432 = mad(0.039788734f, times(v7248, v7397), select((v7387 == 0.0f), 0.0f, (0.07957747f * v7387)));
        float v7433 = (1.0f / exp2(select((v7316 == 0.0f), 0.0f, (1.5f * v7316))));
        float v7439 = mad(0.039788734f, times(v7246, v7406), select((v7393 == 0.0f), 0.0f, (0.07957747f * v7393)));
        float v7440 = (1.0f / exp2(select((v7321 == 0.0f), 0.0f, (1.5f * v7321))));
        float v7441 = (1.0f - exp2(times(v7212, v7331)));
        float v7442 = mad(0.039788734f, times(v7234, v7415), select((v7402 == 0.0f), 0.0f, (0.07957747f * v7402)));
        float v7443 = (1.0f / exp2(select((v7317 == 0.0f), 0.0f, (1.5f * v7317))));
        float v7449 = exp2(times(v7212, v7289));
        float v7455 = mad(0.019894367f, times(v7237, v7433), v7439);
        float v7461 = exp2((v7276 * v7172));
        float v7462 = mad(0.019894367f, times(v7304, v7440), v7442);
        float v7467 = times(v7449, v7441);
        float v7468 = mad(0.019894367f, times(v7252, v7443), v7432);
        float v7473 = saturate(times(v7467, v7345));
        float v7476 = (v7220.x * (v7184.x * (v7190.x * p7160)));
        float v7477 = (v7220.z * (v7184.x * (v7190.z * p7160)));
        float v7478 = (v7220.y * (v7184.x * (v7190.y * p7160)));
        float v7487 = times(v7476, v7468);
        float v7492 = times(v7477, v7462);
        float v7497 = times(v7478, v7455);
        float v7517 = times(p5290, v7211);
        float v7518 = mad(saturate((1.0f - v7461)), p6786, times(v7487, v7425));
        float v7523 = times(p5291, v7325);
        float v7524 = mad(saturate((1.0f - v7244)), p6785, times(v7497, v7473));
        float v7525 = mad(saturate((1.0f - v7291)), p6784, times(v7492, v7379));
        float v7530 = times(v7518, v7243);
        float v7535 = times(v7524, v7517);
        float v7540 = times(v7525, v7523);
        if (((0u == v249) | ((0.0f > v275) | !(1u == ubfe(1u, 1u, v171)))))
        {
          p7574 = v249;
          p7575 = v7517;
          p7576 = v7291;
          p7577 = v7244;
          p7578 = v7461;
        }
        else
        {
          float v7546 = mad((-1.3225f), mad((-p7159), p7159, 1.0f), 1.0f);
          float v7551 = mad((-1.15f), v275, (mad(1.15f, p7159, sqrt(v7546)) * (-1.0f)));
          float v7554 = select((0.0f <= v7546), v7551, 0.0f);
          float v7558 = select(((0.0f < v7554) | (0.0f > v7554)), 1.0f, 0.0f);
          p7574 = select((0.0f <= v7546), asuint(v7551), 0u);
          p7575 = v7558;
          p7576 = times(v7558, v7291);
          p7577 = times(v7558, v7244);
          p7578 = times(v7558, v7461);
        }
        float v7579 = select((1u == ubfe(1u, 1u, v171)), (-1.0f), 1.0f);
        float v7584 = (1.0f - select(v5076, max(0.0001f, (v7579 * p7159)), asfloat(p7574)));
        float v7586 = select(v5076, (v7584 * v7584), p7575);
        float v7587 = (v7586 * v7586);
        float v7594 = mad(select(v5076, times(v7587, v7584), asfloat(p7574)), (-0.98f), 0.98f);
        p7614 = select(v5076, select(((select(v5076, v7594, v7579) == 0.0f) | (v7530 == 0.0f)), 0.0f, (v7594 * v7530)), v7530);
        p7615 = p7576;
        p7616 = p7577;
        p7617 = p7578;
        p7618 = select(v5076, select(((select(v5076, v7594, v7579) == 0.0f) | (v7535 == 0.0f)), 0.0f, (v7594 * v7535)), v7535);
        p7619 = select(v5076, select(((select(v5076, v7594, v7579) == 0.0f) | (v7540 == 0.0f)), 0.0f, (v7594 * v7540)), v7540);
      }
      float v7620 = mad(p7617, p5029, p7614);
      float v7630 = times(p7616, p5058);
      float v7635 = times(p7615, p5056);
      float v7636 = select((1u == ubfe(1u, 1u, v171)), v7620, mad(p7614, p5057, p5029));
      float v7637 = select((1u == ubfe(1u, 1u, v171)), mad(p7616, p5030, p7618), mad(p7618, p5058, p5030));
      float v7638 = select((1u == ubfe(1u, 1u, v171)), mad(p7615, p5026, p7619), mad(p7619, p5056, p5026));
      float v7643 = times(p7617, p5057);
      if ((0.0f > v275))
      {
        float4 v7647 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (600u + v540));
        float v7650 = (v2060 - v7647.y);
        float v7651 = (v2061 - v7647.x);
        if ((0.0f < saturate((((sqrt(mad(v7651, v7651, mad(v7650, v7650, v2063))) - v2048.z) - v2055.x) * v2055.z))))
        {
          bool v7664 = ((v1013 >= v1009) & (v1013 >= v1010));
          float v7683 = (1.0f / abs((select(v7664, v275, select((v1010 >= v1009), v296, v288)) * 2.0f)));
          float v7688 = select(v7664, select((v275 < 0.0f), 5.0f, 4.0f), select((v1010 >= v1009), select((v296 < 0.0f), 3.0f, 2.0f), select((v288 < 0.0f), 1.0f, 0.0f)));
          float v7689 = (select(v7664, select((v275 < 0.0f), (-v288), v288), select((v1010 >= v1009), v288, select((v288 < 0.0f), v275, (-v275)))) * v7683);
          float4 v7697 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
          float v7701 = mad((v7689 + 1.5f), 2.0f, (-3.0f));
          float v7702 = mad(((select(v7664, (-v296), select((v1010 >= v1009), select((v296 < 0.0f), (-v275), v275), (-v296))) * v7683) + 1.5f), 2.0f, (-3.0f));
          uint v7705 = (uint)v7688;
          float v7715 = select((v7705 == 5u), (-v7701), select(((v7705 == 4u) | ((v7705 == 3u) | (v7705 == 2u))), v7701, select((v7705 == 1u), (-1.0f), 1.0f)));
          float v7719 = select(((v7705 == 5u) | (v7705 == 4u)), (-v7702), select((v7705 == 3u), (-1.0f), select((v7705 == 2u), 1.0f, (-v7702))));
          float v7723 = select((v7705 == 4u), 1.0f, select((v7705 == 3u), (-v7702), select((v7705 == 2u), v7702, select((v7705 == 1u), v7701, (-v7701)))));
          float v7724 = select((v7705 == 5u), (-1.0f), v7723);
          float4 v7725 = H_Cube(min(Uload1(t252, (v83 + 392u)).x, 0xf423fu)).SampleLevel(s3, float3(v7715, v7719, v7724), 0.0f);
          float4 v7729 = H_Cube(min(Uload1(t252, (v83 + 436u)).x, 0xf423fu)).SampleLevel(s3, float3(v7715, v7719, v7724), 0.0f);
          p7755 = mad(v7729.z, v7638, (v7697.x * v7725.z));
          p7756 = times(v7729.y, v7630);
          p7757 = times(v7729.z, v7635);
          p7758 = times(v7729.x, v7643);
          p7759 = mad(v7729.x, v7636, (v7697.x * v7725.x));
          p7760 = mad(v7729.y, v7637, (v7697.x * v7725.y));
        }
        else
        {
          p7755 = v7638;
          p7756 = v7630;
          p7757 = v7635;
          p7758 = v7643;
          p7759 = v7636;
          p7760 = v7637;
        }
      }
      else
      {
        p7755 = v7638;
        p7756 = v7630;
        p7757 = v7635;
        p7758 = v7643;
        p7759 = v7636;
        p7760 = v7637;
      }
      float v7761 = mad(p7757, p2595, p7755);
      float v7763 = mad(p7758, asfloat(p2593), p7759);
      float v7765 = mad(p7756, asfloat(p2594), p7760);
      float4 v7770 = Fload3(H_Raw(min(select(v5061, 0x9423fu, Uload1(t252, v6).x), 0xf423fu)), (328u + select(v5061, (Uload1(t252, v6).x << 4u), v5068.x)));
      float v7776 = (v7770.z + (-1.0f));
      float v7777 = mad((v7770.y + (-1.0f)), v1017, 1.0f);
      float v7778 = mad((v7770.x + (-1.0f)), v1017, 1.0f);
      float v7779 = mad(v7776, v1017, 1.0f);
      float v7784 = times(v7777, v7765);
      float v7789 = times(v7778, v7763);
      float v7794 = times(v7779, v7761);
      if (select((0.0f > v275), (1u == ubfe(1u, 1u, v171)), true))
      {
        p8369 = v7794;
        p8370 = p2593;
        p8371 = p2594;
        p8372 = v7784;
        p8373 = v7789;
      }
      else
      {
        float v7797 = (10000.0f - v2041.z);
        float v7799 = (10000.0f - v2041.x);
        float v7800 = (10000.0f - v2041.y);
        float v7801 = (v2048.z + v7797);
        float v7802 = (v7801 * v7801);
        if ((0.0f < v275))
        {
          float v7806 = max(0.0f, v7797);
          float v7811 = times(v7806, v2628);
          uint v7815 = select(v2012, (Uload1(t252, (v83 + 124u)).x << 4u), v2019.x);
          float4 v7817 = Fload4(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (v7815 + 1760u));
          float4 v7820 = Fload1(H_Raw(min(select(v2012, 0x9423fu, Uload1(t252, (v83 + 124u)).x), 0xf423fu)), (1776u + v7815));
          float4 v7827 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (600u + v540));
          float4 v7834 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
          float4 v7839 = H_2D(min(Uload1(t252, (v83 + 220u)).x, 0xf423fu)).SampleLevel(s3, float2(mad(v7817.x, mad(v7811, v288, v7799), v7817.w), mad(v7817.y, mad(v7811, v296, v7800), v7820.x)), 0.0f);
          float v7843 = (v7799 - v7827.x);
          float v7844 = (v7800 - v7827.y);
          float v7845 = (v7844 * v7844);
          float v7847 = mad(v7843, v7843, v7845);
          float v7854 = saturate((v2055.z * ((sqrt((v7802 + v7847)) - v2048.z) - v2055.x)));
          float v7857 = (v7834.x * v7839.x);
          float v7858 = (v7834.x * v7839.y);
          float v7859 = (v7834.x * v7839.z);
          if ((0.0f >= v7854))
          {
            p7935 = v288;
            p7936 = v296;
            p7937 = v7858;
            p7938 = v7839.y;
            p7939 = v7839.z;
            p7940 = v7859;
            p7941 = asuint(v7854);
            p7942 = asuint(v7845);
            p7943 = asuint(v7847);
            p7944 = v7857;
          }
          else
          {
            bool v7864 = ((v1013 >= v1009) & (v1013 >= v1010));
            float v7873 = select(v7864, (-v296), select((v1010 >= v1009), select((v296 < 0.0f), v275, (-v275)), (-v296)));
            float v7876 = (1.0f / abs((select(v7864, (-v275), select((v1010 >= v1009), v296, v288)) * 2.0f)));
            float v7889 = select(v7864, select(((-v275) < 0.0f), 5.0f, 4.0f), select((v1010 >= v1009), select((v296 < 0.0f), 3.0f, 2.0f), select((v288 < 0.0f), 1.0f, 0.0f)));
            float v7890 = (select(v7864, select(((-v275) < 0.0f), (-v288), v288), select((v1010 >= v1009), v288, select((v288 < 0.0f), (-v275), v275))) * v7876);
            float v7894 = mad((v7890 + 1.5f), 2.0f, (-3.0f));
            float v7895 = mad(((v7873 * v7876) + 1.5f), 2.0f, (-3.0f));
            uint v7898 = (uint)v7889;
            float v7908 = select((v7898 == 5u), (-v7894), select(((v7898 == 4u) | ((v7898 == 3u) | (v7898 == 2u))), v7894, select((v7898 == 1u), (-1.0f), 1.0f)));
            float v7912 = select(((v7898 == 5u) | (v7898 == 4u)), (-v7895), select((v7898 == 3u), (-1.0f), select((v7898 == 2u), 1.0f, (-v7895))));
            float v7916 = select((v7898 == 4u), 1.0f, select((v7898 == 3u), (-v7895), select((v7898 == 2u), v7895, select((v7898 == 1u), v7894, (-v7894)))));
            float v7917 = select((v7898 == 5u), (-1.0f), v7916);
            float4 v7918 = H_Cube(min(Uload1(t252, (v83 + 392u)).x, 0xf423fu)).SampleLevel(s3, float3(v7908, v7912, v7917), 0.0f);
            float4 v7922 = H_Cube(min(Uload1(t252, (v83 + 436u)).x, 0xf423fu)).SampleLevel(s3, float3(v7908, v7912, v7917), 0.0f);
            float v7929 = mad(v7922.x, v7857, (v7834.x * v7918.x));
            float v7930 = mad(v7922.y, v7858, (v7834.x * v7918.y));
            float v7931 = mad(v7922.z, v7859, (v7834.x * v7918.z));
            p7935 = v7929;
            p7936 = v7930;
            p7937 = v7930;
            p7938 = v7839.y;
            p7939 = v7839.z;
            p7940 = v7931;
            p7941 = asuint(v7876);
            p7942 = asuint(v7873);
            p7943 = asuint(v7931);
            p7944 = v7929;
          }
        }
        else
        {
          p7935 = v288;
          p7936 = v296;
          p7937 = v284;
          p7938 = v260;
          p7939 = v293;
          p7940 = v7620;
          p7941 = v1054;
          p7942 = v1022;
          p7943 = asuint(v7797);
          p7944 = v7776;
        }
        if ((0.0f < v275))
        {
          p8348 = p7937;
          p8349 = p7940;
          p8350 = p2593;
          p8351 = p7943;
          p8352 = p7944;
        }
        else
        {
          float4 v7947 = Fload2(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (600u + v540));
          float v7950 = (v7799 - v7947.x);
          float v7951 = (v7800 - v7947.y);
          bool v7960 = (0.0f < saturate((v2055.z * ((sqrt((v7802 + mad(v7951, v7951, (v7950 * v7950)))) - v2048.z) - v2055.x))));
          float v7961 = select(v7960, 0.0f, 1.0f);
          if ((0.0f >= v7961))
          {
            p8224 = p2593;
            p8225 = 0u;
            p8226 = 0.0f;
            p8227 = 0.0f;
          }
          else
          {
            float4 v7965 = Fload4(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2768u));
            float4 v7969 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2784u));
            float v7971 = (float)asuint(v7965.w);
            float v7973 = (1.0f / v7971);
            float v7975 = (1.0f + (v7973 * 0.5f));
            if ((10000.0f > times(v7969.x, v7975)))
            {
              p8214 = p2593;
              p8215 = 0.0f;
              p8216 = 0.0f;
              p8217 = 0.0f;
            }
            else
            {
              float v7983 = (1.0f / v7969.x);
              float v7988 = (0.5f * p7938);
              uint v7991 = ((asuint(v7971) & 0x7fffffu) | 0x800000u);
              float v8005 = ((float)(int)(v7991 * ((asuint(v7973) & 0x7fffffu) | 0x800000u)) * ((asfloat((asuint(v7973) & 0x7fffffffu)) * asfloat((asuint(v7971) & 0x7f800000u))) * 1.1920929e-7f));
              uint v8008 = (asuint(v7973) - (uint)(int)round(v8005));
              uint v8012 = ((v7991 * ((v8008 & 0x7fffffu) | 0x800000u)) << 1u);
              uint v8020 = select(((ubfe(8u, 23u, asuint(v7971)) - 1u) <= 250u), ((v8008 - select(((int)v8012 > (int)v7991), 1u, 0u)) + select(((int)v8012 < (int)(0u - v7991)), 1u, 0u)), asuint(v7973));
              float v8035 = (1.0f / (((-v275) + asfloat(p7942)) + asfloat(p7941)));
              float v8037 = (1.0f + times(v7799, v7983));
              float v8041 = (1.0f + times(v7800, v7983));
              float v8052 = mad((v7988 * (p7937 - p7939)), v8035, 0.5f);
              float v8053 = mad((v7988 * (p7939 + p7937)), v8035, 0.5f);
              float v8054 = ((-0.5f) + times(v8037, v7971));
              uint v8055 = (uint)select((asfloat(v8020) == 0.0f), 0.0f, (4294966800.0f * asfloat(v8020)));
              float v8056 = ((-0.5f) + times(v8041, v7971));
              uint v8057 = (uint)(int)v8054;
              uint v8059 = (uint)(int)v8056;
              uint v8062 = (v8055 + umul64(v8055, ((0u - asuint(v7965.w)) * v8055)).x);
              uint v8066 = (v8057 - (umul64(v8057, v8062).x * asuint(v7965.w)));
              uint v8071 = select((asuint(v7965.w) <= v8066), (v8066 - asuint(v7965.w)), v8066);
              uint v8076 = (v8059 - (umul64(v8059, v8062).x * asuint(v7965.w)));
              float4 v8081 = Fload1(H_Raw(min(select(v911, 0x9423fu, Uload1(t252, (v83 + 492u)).x), 0xf423fu)), (v2046 + 2832u));
              uint v8084 = select((asuint(v7965.w) <= v8076), (v8076 - asuint(v7965.w)), v8076);
              uint v8088 = (v8057 + 1u);
              uint v8093 = (v8088 - (umul64(v8088, v8062).x * asuint(v7965.w)));
              uint v8096 = select((asuint(v7965.w) <= v8093), (v8093 - asuint(v7965.w)), v8093);
              float v8099 = (float)asuint(v8081.x);
              uint v8101 = (v8059 + 1u);
              float v8107 = ((-0.5f) + v8099);
              uint v8108 = (v8101 - (umul64(v8101, v8062).x * asuint(v7965.w)));
              float v8113 = times(v8099, v8053);
              float v8119 = times(v8099, v8052);
              uint v8120 = select((asuint(v7965.w) <= v8108), (v8108 - asuint(v7965.w)), v8108);
              float v8127 = max(min(v8119, 0.5f), min(max(v8119, 0.5f), v8107));
              float v8131 = (1.0f / (float)(asuint(v8081.x) * asuint(v7965.w)));
              float v8135 = max(min(v8113, 0.5f), min(max(v8113, 0.5f), v8107));
              float v8138 = (((float)(int)select((asuint(v7965.w) <= v8084), (v8084 - asuint(v7965.w)), v8084) * v8099) + v8127);
              float v8139 = (((float)(int)select((asuint(v7965.w) <= v8071), (v8071 - asuint(v7965.w)), v8071) * v8099) + v8135);
              float v8140 = frac(v8056);
              float v8142 = select((v8140 >= 1.0f), 0.99999994f, v8140);
              float v8148 = times(v8138, v8131);
              float v8149 = (((float)(int)select((asuint(v7965.w) <= v8096), (v8096 - asuint(v7965.w)), v8096) * v8099) + v8135);
              float v8153 = times(v8139, v8131);
              float v8154 = (((float)(int)select((asuint(v7965.w) <= v8120), (v8120 - asuint(v7965.w)), v8120) * v8099) + v8127);
              float v8155 = (1.0f - v8142);
              float v8159 = times(v8149, v8131);
              float4 v8162 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v8153, v8148), 0.0f);
              float4 v8170 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
              float4 v8172 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v8159, v8148), 0.0f);
              float v8180 = times(v8154, v8131);
              float v8181 = frac(v8054);
              float v8183 = select((v8181 >= 1.0f), 0.99999994f, v8181);
              float4 v8184 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v8153, v8180), 0.0f);
              float4 v8188 = H_2D(min(Uload1(t252, (v83 + 360u)).x, 0xf423fu)).SampleLevel(s3, float2(v8159, v8180), 0.0f);
              float v8192 = (1.0f - v8183);
              float v8193 = (v8183 * v8155);
              float v8194 = (v8192 * v8155);
              float v8195 = (v8142 * v8192);
              float v8196 = (v8183 * v8142);
              p8214 = asuint(v8172.y);
              p8215 = (v8170.x * mad(v8196, v8188.z, mad(v8195, v8184.z, mad(v8193, v8172.z, (v8194 * v8162.z)))));
              p8216 = (v8170.x * mad(v8196, v8188.x, mad(v8195, v8184.x, mad(v8193, v8172.x, (v8194 * v8162.x)))));
              p8217 = (v8170.x * mad(v8196, v8188.y, mad(v8195, v8184.y, mad(v8193, v8172.y, (v8194 * v8162.y)))));
            }
            p8224 = p8214;
            p8225 = asuint((v7961 * p8215));
            p8226 = (v7961 * p8217);
            p8227 = (v7961 * p8216);
          }
          float v8235 = select((((0.0f == asfloat(p8225)) & ((0.0f == p8226) & (0.0f == p8227))) | v7960), 0.0f, 1.0f);
          if ((1.0f > v8235))
          {
            float v8240 = abs(p7935);
            float v8241 = abs(p7936);
            bool v8244 = ((v1013 >= v8240) & (v1013 >= v8241));
            float v8255 = (1.0f / abs((select(v8244, (-v275), select((v8241 >= v8240), p7936, p7935)) * 2.0f)));
            float v8262 = select(v8244, select(((-v275) < 0.0f), (-p7935), p7935), select((v8241 >= v8240), p7935, select((p7935 < 0.0f), (-v275), v275)));
            float v8271 = select(v8244, select(((-v275) < 0.0f), 5.0f, 4.0f), select((v8241 >= v8240), select((p7936 < 0.0f), 3.0f, 2.0f), select((p7935 < 0.0f), 1.0f, 0.0f)));
            float v8272 = (1.0f - v8235);
            float4 v8277 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (8u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
            float v8281 = mad(((v8262 * v8255) + 1.5f), 2.0f, (-3.0f));
            float v8282 = mad(((select(v8244, (-p7936), select((v8241 >= v8240), select((p7936 < 0.0f), v275, (-v275)), (-p7936))) * v8255) + 1.5f), 2.0f, (-3.0f));
            uint v8285 = (uint)v8271;
            float v8295 = select((v8285 == 5u), (-v8281), select(((v8285 == 4u) | ((v8285 == 3u) | (v8285 == 2u))), v8281, select((v8285 == 1u), (-1.0f), 1.0f)));
            float v8303 = select((v8285 == 4u), 1.0f, select((v8285 == 3u), (-v8282), select((v8285 == 2u), v8282, select((v8285 == 1u), v8281, (-v8281)))));
            float4 v8305 = H_Cube(min(Uload1(t252, (v83 + 468u)).x, 0xf423fu)).SampleLevel(s3, float3(v8295, select(((v8285 == 5u) | (v8285 == 4u)), (-v8282), select((v8285 == 3u), (-1.0f), select((v8285 == 2u), 1.0f, (-v8282)))), select((v8285 == 5u), (-1.0f), v8303)), 0.0f);
            p8318 = asuint(v8305.z);
            p8319 = asuint(mad(v8277.x, (v8305.z * v8272), asfloat(p8225)));
            p8320 = mad(v8277.x, (v8305.y * v8272), p8226);
            p8321 = mad(v8277.x, (v8305.x * v8272), p8227);
          }
          else
          {
            p8318 = p8224;
            p8319 = p8225;
            p8320 = p8226;
            p8321 = p8227;
          }
          float4 v8324 = Fload3(H_Raw(min(select(v530, 0x9423fu, Uload1(t252, (v83 + 112u)).x), 0xf423fu)), (1824u + v540));
          float v8327 = (1.0f / v8324.x);
          float v8332 = asfloat(select(isinf(v8327), (asuint(v8327) & 0x7fffffffu), asuint(v8327)));
          float v8338 = (v2052.x + ((1.0f - v2052.x) * saturate(select((v8332 == 0.0f), 0.0f, (17320.508f * v8332)))));
          p8348 = (v8324.z * (v8338 * p8320));
          p8349 = (v8324.z * (v8338 * asfloat(p8319)));
          p8350 = p8318;
          p8351 = p8319;
          p8352 = (v8324.z * (v8338 * p8321));
        }
        float v8358 = (1.0f - min(max((-v275), 0.0001f), 1.0f));
        float v8359 = (v8358 * v8358);
        float v8363 = mad(((v8359 * v8359) * v8358), 0.98f, 0.02f);
        p8369 = mad(v8363, (p8349 - v7794), v7794);
        p8370 = p8350;
        p8371 = p8351;
        p8372 = mad(v8363, (p8348 - v7784), v7784);
        p8373 = mad(v8363, (p8352 - v7789), v7789);
      }
      p8386 = mad(asfloat(v2004), (1000.0f - p1988), p1988);
      p8387 = mad(mad(p8369, p1008, (-p1989)), asfloat(v2004), p1989);
      p8388 = mad(mad(p8372, p1008, (-p1990)), asfloat(v2004), p1990);
      p8389 = mad(mad(p8373, p1008, (-p1991)), asfloat(v2004), p1991);
      p8390 = p8370;
      p8391 = p8371;
    }
    else
    {
      p8386 = p1988;
      p8387 = p1989;
      p8388 = p1990;
      p8389 = p1991;
      p8390 = v513;
      p8391 = asuint(v601);
    }
    float4 v8393 = Fload2(H_Raw(min(select(v517, 0x9423fu, Uload1(t252, (v6 + 72u)).x), 0xf423fu)), (v520 + 320u));
    if (((asuint(v8393.y) & 2u) == 0u))
    {
      p9650 = p8387;
      p9651 = p8388;
      p9652 = p8389;
    }
    else
    {
      float4 v8405 = H_Buf(min(Uload1(t252, (v6 + 4u)).x, 0xf423fu)).Load(v96);
      if ((1u == ubfe(1u, 14u, asuint(v8405.x))))
      {
        uint v8412 = (16383u & asuint(v8405.x));
        uint v8413 = (v8412 * 116u);
        bool v8418 = ((int)Uload1(t252, (v83 + 76u)).x < (int)0u);
        uint v8425 = select(v8418, (Uload1(t252, (v83 + 76u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 76u)).x, 0x1fffffu) << 2u)).x);
        float4 v8431 = Fload2(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 12u) + v8425), 0x7fffffc0u));
        float4 v8436 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min((v8413 + v8425), 0x7fffffc0u));
        uint v8442 = min((asuint(v8431.x) & 0x7ffffffu), 0x9423eu);
        float4 v8448 = Fload2(H_Raw(v8442 /*nonuniform*/), Uload1(t253, (v8442 << 2u)).x);
        uint v8456 = (((asuint(v8448.x) << 4u) & 0x1ffff0u) | 12u);
        float4 v8460 = Fload1(H_Raw(v8442 /*nonuniform*/), ((v8456 + (0x3fffcu & (asuint(v8405.x) >> 13u))) + Uload1(t253, (v8442 << 2u)).x));
        float4 v8467 = Fload2(H_Raw(v8442 /*nonuniform*/), ((12u + (32752u & (asuint(v8460.x) >> 17u))) + Uload1(t253, (v8442 << 2u)).x));
        uint v8480 = ((v8456 + (asuint(v8448.y) << 2u)) + ((((asuint(v8467.x) << 2u) & 0x10000u) | (65535u & asuint(v8467.y))) << 1u));
        uint v8482 = (v8480 + (254u & (asuint(v8460.x) << 1u)));
        float4 v8486 = Fload1(H_Raw(v8442 /*nonuniform*/), min(((0x7ffffffcu & v8482) + Uload1(t253, (v8442 << 2u)).x), 0x7fffffc0u));
        uint v8494 = (v8480 + (254u & (asuint(v8460.x) >> 6u)));
        uint v8496 = select((1u == ubfe(1u, 1u, v8482)), (asuint(v8486.x) >> 16u), (65535u & asuint(v8486.x)));
        float4 v8500 = Fload1(H_Raw(v8442 /*nonuniform*/), min(((0x7ffffffcu & v8494) + Uload1(t253, (v8442 << 2u)).x), 0x7fffffc0u));
        uint v8508 = (v8480 + (254u & (asuint(v8460.x) >> 13u)));
        uint v8511 = select((1u == ubfe(1u, 1u, v8494)), (asuint(v8500.x) >> 16u), (65535u & asuint(v8500.x)));
        float4 v8514 = Fload1(H_Raw(v8442 /*nonuniform*/), min(((0x7ffffffcu & v8508) + Uload1(t253, (v8442 << 2u)).x), 0x7fffffc0u));
        uint v8520 = (asuint(v8431.y) << 5u);
        uint v8523 = select((1u == ubfe(1u, 1u, v8508)), (asuint(v8514.x) >> 16u), (65535u & asuint(v8514.x)));
        bool v8524 = (0u == (0x10000u & asuint(v8436.x)));
        if (v8524)
        {
          float4 v8530 = Fload3(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 68u) + v8425), 0x7fffffc0u));
          uint v8535 = min((asuint(v8431.y) & 0x7ffffffu), 0x9423eu);
          float4 v8542 = Fload1(H_Raw(v8535 /*nonuniform*/), (48u + Uload1(t253, (v8535 << 2u)).x));
          uint v8547 = (60u & (asuint(v8542.x) >> 3u));
          uint v8548 = (0x1fffffcu & (asuint(v8542.x) >> 7u));
          float4 v8551 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v8547 * v8496 + v8548) + Uload1(t253, (v8535 << 2u)).x));
          float4 v8558 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v8547 * v8511 + v8548) + Uload1(t253, (v8535 << 2u)).x));
          float v8564 = ((float)(asuint(v8558.x) & 255u) + (float)(asuint(v8551.x) & 255u));
          float4 v8566 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v8547 * v8523 + v8548) + Uload1(t253, (v8535 << 2u)).x));
          float v8570 = (float)(asuint(v8566.x) & 255u);
          uint v8571 = (16384u & asuint(v8436.x));
          float v8572 = (v8564 + v8570);
          if (0u == v8571)
          {
            if ((1u == ubfe(1u, 15u, asuint(v8436.x))))
            {
              float4 v8582 = Fload3(H_Raw(v8535 /*nonuniform*/), (4u + Uload1(t253, (v8535 << 2u)).x));
              uint v8589 = (60u & (asuint(v8582.x) >> 3u));
              uint v8590 = (0x1fffffcu & (asuint(v8582.x) >> 7u));
              float4 v8593 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v8589 * v8496 + v8590) + Uload1(t253, (v8535 << 2u)).x));
              float4 v8600 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v8589 * v8511 + v8590) + Uload1(t253, (v8535 << 2u)).x));
              float4 v8608 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v8589 * v8523 + v8590) + Uload1(t253, (v8535 << 2u)).x));
              float4 v8614 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 56u) + v8425), 0x7fffffc0u));
              float v8619 = mad(0.0052287583f, v8572, (-0.5f));
              float v8621 = (((float)ubfe(8u, 8u, asuint(v8600.x)) + (float)ubfe(8u, 8u, asuint(v8593.x))) + (float)ubfe(8u, 8u, asuint(v8608.x)));
              uint v8624 = (uint)max(0.0f, v8619);
              uint v8629 = (60u & (asuint(v8582.z) >> 3u));
              uint v8634 = min(3u, (1u + v8624));
              uint v8635 = (0x1fffffcu & (asuint(v8582.z) >> 7u));
              float v8636 = (v8619 - (float)v8624);
              uint v8639 = (1936u + (asuint(v8614.x) + (((uint)(0.08235294f * v8621) << 4u) | 12u)));
              bool v8643 = ((int)Uload1(t252, (v83 + 52u)).x < (int)0u);
              uint v8650 = select(v8643, (Uload1(t252, (v83 + 52u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 52u)).x, 0x1fffffu) << 2u)).x);
              float4 v8657 = Fload1(H_Raw(min(select(v8643, 0x9423fu, Uload1(t252, (v83 + 52u)).x), 0xf423fu)), min(max(v8639, (v8639 + v8650)), 0x7fffffc0u));
              bool v8663 = ((int)Uload1(t252, (v83 + 24u)).x < (int)0u);
              uint v8670 = select(v8663, (Uload1(t252, (v83 + 24u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 24u)).x, 0x1fffffu) << 2u)).x);
              float4 v8677 = Fload4(H_Raw(min(select(v8663, 0x9423fu, Uload1(t252, (v83 + 24u)).x), 0xf423fu)), min(max(asuint(v8657.x), (asuint(v8657.x) + v8670)), 0x7fffffc0u));
              uint v8686 = (16u + asuint(v8657.x));
              float4 v8690 = Fload4(H_Raw(min(select(v8663, 0x9423fu, Uload1(t252, (v83 + 24u)).x), 0xf423fu)), min(max(v8686, (v8686 + v8670)), 0x7fffffc0u));
              uint v8699 = (32u + asuint(v8657.x));
              float4 v8703 = Fload4(H_Raw(min(select(v8663, 0x9423fu, Uload1(t252, (v83 + 24u)).x), 0xf423fu)), min(max(v8699, (v8699 + v8670)), 0x7fffffc0u));
              uint v8708 = (48u + asuint(v8657.x));
              float4 v8712 = Fload1(H_Raw(min(select(v8663, 0x9423fu, Uload1(t252, (v83 + 24u)).x), 0xf423fu)), min(max(v8708, (v8708 + v8670)), 0x7fffffc0u));
              uint v8714 = (80u + asuint(v8657.x));
              float4 v8718 = Fload4(H_Raw(min(select(v8663, 0x9423fu, Uload1(t252, (v83 + 24u)).x), 0xf423fu)), min(max(v8714, (v8714 + v8670)), 0x7fffffc0u));
              uint v8736 = select((3u == v8624), asuint(v8677.w), select((2u == v8624), asuint(v8677.z), select((1u == v8624), asuint(v8677.y), asuint(v8677.x))));
              uint v8737 = select((3u == v8634), asuint(v8677.w), select((2u == v8634), asuint(v8677.z), select((1u == v8634), asuint(v8677.y), asuint(v8677.x))));
              uint v8738 = select((3u == v8624), asuint(v8690.w), select((2u == v8624), asuint(v8690.z), select((1u == v8624), asuint(v8690.y), asuint(v8690.x))));
              uint v8739 = select((3u == v8634), asuint(v8690.w), select((2u == v8634), asuint(v8690.z), select((1u == v8634), asuint(v8690.y), asuint(v8690.x))));
              float v8741 = (float)(v8736 & 255u);
              float v8743 = (float)ubfe(8u, 8u, v8736);
              float v8745 = (float)ubfe(8u, 16u, v8736);
              float v8751 = (float)ubfe(8u, 16u, v8737);
              float v8753 = (float)(v8738 & 255u);
              float v8757 = (float)ubfe(8u, 8u, v8738);
              float v8763 = (float)ubfe(8u, 16u, v8738);
              float v8764 = ((float)ubfe(8u, 8u, v8737) - v8743);
              float v8765 = ((float)(v8737 & 255u) - v8741);
              float v8769 = ((float)ubfe(8u, 16u, v8739) - v8763);
              float v8770 = mad(v8765, v8636, v8741);
              float v8771 = mad(v8764, v8636, v8743);
              float v8772 = mad((v8751 - v8745), v8636, v8745);
              float v8773 = mad(((float)(v8739 & 255u) - v8753), v8636, v8753);
              float v8774 = mad(((float)ubfe(8u, 8u, v8739) - v8757), v8636, v8757);
              float v8776 = mad(v8769, v8636, v8763);
              uint v8777 = (v8629 * v8496 + v8635);
              if ((2u == (15u & asuint(v8582.z))))
              {
                float4 v8781 = Fload2(H_Raw(v8535 /*nonuniform*/), (v8777 + Uload1(t253, (v8535 << 2u)).x));
                p8785 = v8781.x;
                p8786 = v8781.y;
              }
              else
              {
                p8785 = v8765;
                p8786 = v8764;
              }
              if ((2u == (15u & asuint(v8582.z))))
              {
                p8809 = p8785;
                p8810 = p8786;
                p8811 = v8690.w;
              }
              else
              {
                float4 v8789 = Fload1(H_Raw(v8535 /*nonuniform*/), (124u + Uload1(t253, (v8535 << 2u)).x));
                float4 v8792 = Fload1(H_Raw(v8535 /*nonuniform*/), (v8777 + Uload1(t253, (v8535 << 2u)).x));
                float v8799 = max(((float)(int)ibfe(16u, 0u, (asuint(v8792.x) & 65535u)) * 0.00003051851f), (-1.0f));
                p8809 = (v8799 * v8789.x);
                p8810 = (max(((float)(int)ibfe(16u, 0u, (asuint(v8792.x) >> 16u)) * 0.00003051851f), (-1.0f)) * v8789.x);
                p8811 = v8799;
              }
              uint v8812 = (v8629 * v8511 + v8635);
              if ((2u == (15u & asuint(v8582.z))))
              {
                float4 v8816 = Fload2(H_Raw(v8535 /*nonuniform*/), (v8812 + Uload1(t253, (v8535 << 2u)).x));
                p8820 = v8816.x;
                p8821 = v8816.y;
              }
              else
              {
                p8820 = v8751;
                p8821 = v8769;
              }
              if ((2u == (15u & asuint(v8582.z))))
              {
                p8844 = p8820;
                p8845 = p8821;
                p8846 = p8811;
              }
              else
              {
                float4 v8824 = Fload1(H_Raw(v8535 /*nonuniform*/), (124u + Uload1(t253, (v8535 << 2u)).x));
                float4 v8827 = Fload1(H_Raw(v8535 /*nonuniform*/), (v8812 + Uload1(t253, (v8535 << 2u)).x));
                p8844 = (max(((float)(int)ibfe(16u, 0u, (asuint(v8827.x) & 65535u)) * 0.00003051851f), (-1.0f)) * v8824.x);
                p8845 = (max(((float)(int)ibfe(16u, 0u, (asuint(v8827.x) >> 16u)) * 0.00003051851f), (-1.0f)) * v8824.x);
                p8846 = v8824.x;
              }
              float v8847 = (p8844 + p8809);
              float v8848 = (p8845 + p8810);
              uint v8849 = (v8629 * v8523 + v8635);
              if ((2u == (15u & asuint(v8582.z))))
              {
                float4 v8853 = Fload2(H_Raw(v8535 /*nonuniform*/), (v8849 + Uload1(t253, (v8535 << 2u)).x));
                p8858 = asuint(v8853.x);
                p8859 = v8853.y;
              }
              else
              {
                p8858 = v8812;
                p8859 = p8846;
              }
              if ((2u == (15u & asuint(v8582.z))))
              {
                p8883 = p8858;
                p8884 = p8859;
              }
              else
              {
                float4 v8862 = Fload1(H_Raw(v8535 /*nonuniform*/), (124u + Uload1(t253, (v8535 << 2u)).x));
                float4 v8865 = Fload1(H_Raw(v8535 /*nonuniform*/), (v8849 + Uload1(t253, (v8535 << 2u)).x));
                p8883 = asuint((max(((float)(int)ibfe(16u, 0u, (asuint(v8865.x) & 65535u)) * 0.00003051851f), (-1.0f)) * v8862.x));
                p8884 = (max(((float)(int)ibfe(16u, 0u, (asuint(v8865.x) >> 16u)) * 0.00003051851f), (-1.0f)) * v8862.x);
              }
              float4 v8888 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 52u) + v8425), 0x7fffffc0u));
              float4 v8902 = H_2D(min((asuint(v8888.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).SampleLevel(s1, float2((0.33333334f * (v8847 + asfloat(p8883))), (0.33333334f * (v8848 + p8884))), 0.0f);
              float v8931 = ((0.003921569f * v8703.z) * v8776);
              p8942 = (v8712.x * v8530.x);
              p8943 = (v8931 * mad((-v8902.z), v8703.w, 1.0f));
              p8944 = (((0.003921569f * v8718.z) * v8772) * mad(((-1.0f) + v8902.z), v8718.w, 1.0f));
              p8945 = asuint((((0.003921569f * v8703.y) * v8774) * mad((-v8902.y), v8703.w, 1.0f)));
              p8946 = asuint((((0.003921569f * v8718.x) * v8770) * mad(((-1.0f) + v8902.x), v8718.w, 1.0f)));
              p8947 = (((0.003921569f * v8718.y) * v8771) * mad(((-1.0f) + v8902.y), v8718.w, 1.0f));
              p8948 = asuint((((0.003921569f * v8703.x) * v8773) * mad((-v8902.x), v8703.w, 1.0f)));
              p8949 = asuint(v8931);
              p8950 = asuint(v8774);
            }
            else
            {
              p8942 = 0.0f;
              p8943 = 1.0f;
              p8944 = 1.0f;
              p8945 = 0x3f800000u;
              p8946 = 0x3f800000u;
              p8947 = 1.0f;
              p8948 = 0x3f800000u;
              p8949 = asuint(v8572);
              p8950 = asuint(v8566.x);
            }
            p8952 = p8942;
            p8953 = p8943;
            p8954 = p8944;
            p8955 = p8945;
            p8956 = p8946;
            p8957 = p8947;
            p8958 = p8948;
            p8959 = p8949;
            p8960 = p8950;
          }
          else
          {
            p8952 = v8530.y;
            p8953 = v8530.z;
            p8954 = v8570;
            p8955 = v8571;
            p8956 = asuint(v8551.x);
            p8957 = v8564;
            p8958 = asuint(v8558.x);
            p8959 = asuint(v8572);
            p8960 = asuint(v8566.x);
          }
          if (0u == v8571)
          {
            p9199 = v8496;
            p9200 = p8952;
            p9201 = p8953;
            p9202 = p8954;
            p9203 = p8955;
            p9204 = p8956;
            p9205 = p8957;
            p9206 = p8958;
            p9207 = p8959;
          }
          else
          {
            float4 v8965 = Fload2(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 60u) + v8425), 0x7fffffc0u));
            float4 v8973 = Fload2(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 92u) + v8425), 0x7fffffc0u));
            uint v8978 = (asuint(v8965.x) * 48u);
            uint v8979 = (v8978 + 36u);
            uint v8982 = select(v87, (Uload1(t252, (v83 + 196u)).x << 4u), v91.x);
            float4 v8986 = Fload1(H_Raw(min(select(v87, 0x9423fu, Uload1(t252, (v83 + 196u)).x), 0xf423fu)), min(max(v8979, (v8979 + v8982)), 0x7fffffc0u));
            uint v8989 = (v8978 + 44u);
            float4 v8993 = Fload1(H_Raw(min(select(v87, 0x9423fu, Uload1(t252, (v83 + 196u)).x), 0xf423fu)), min(max(v8989, (v8989 + v8982)), 0x7fffffc0u));
            uint v8997 = ((asuint(v8986.x) >> 16u) * 1580u);
            bool v9002 = ((int)Uload1(t252, (v83 + 172u)).x < (int)0u);
            uint v9009 = select(v9002, (Uload1(t252, (v83 + 172u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 172u)).x, 0x1fffffu) << 2u)).x);
            float4 v9015 = Fload1(H_Raw(min(select(v9002, 0x9423fu, Uload1(t252, (v83 + 172u)).x), 0xf423fu)), min(((v8997 + 924u) + v9009), 0x7fffffc0u));
            float4 v9019 = Fload1(H_Raw(v8535 /*nonuniform*/), (52u + Uload1(t253, (v8535 << 2u)).x));
            uint v9024 = (60u & (asuint(v9019.x) >> 3u));
            uint v9025 = (0x1fffffcu & (asuint(v9019.x) >> 7u));
            float4 v9028 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v9024 * v8496 + v9025) + Uload1(t253, (v8535 << 2u)).x));
            float4 v9035 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v9024 * v8511 + v9025) + Uload1(t253, (v8535 << 2u)).x));
            float4 v9043 = Fload1(H_Raw(v8535 /*nonuniform*/), ((v9024 * v8523 + v9025) + Uload1(t253, (v8535 << 2u)).x));
            bool v9051 = ((int)Uload1(t252, (v83 + 16u)).x < (int)0u);
            uint v9058 = select(v9051, (Uload1(t252, (v83 + 16u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 16u)).x, 0x1fffffu) << 2u)).x);
            float4 v9064 = Fload1(H_Raw(min(select(v9051, 0x9423fu, Uload1(t252, (v83 + 16u)).x), 0xf423fu)), min((((asuint(v8993.x) >> 16u) << 3u) + v9058), 0x7fffffc0u));
            float v9069 = (0.33333334f * (((float)(asuint(v9035.x) >> 24u) + (float)(asuint(v9028.x) >> 24u)) + (float)(asuint(v9043.x) >> 24u)));
            uint v9070 = (uint)v9069;
            if ((0.0f <= v9064.x))
            {
              float4 v9077 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(((v8413 + 108u) + v8425), 0x7fffffc0u));
              float v9087 = mad(0.0013071896f, asfloat(p8959), v9064.x);
              float v9089 = (((float)ubfe(8u, 8u, p8958) + (float)ubfe(8u, 8u, p8956)) + (float)ubfe(8u, 8u, p8960));
              float4 v9097 = H_2D(min((asuint(v9077.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).SampleLevel(s3, float2(v9087, mad(v9089, 0.0003267974f, 0.125f)), 0.0f);
              float4 v9102 = H_2D(min((asuint(v9077.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).SampleLevel(s3, float2(v9087, mad(v9089, 0.0003267974f, 0.625f)), 0.0f);
              p9107 = v9097.x;
              p9108 = v9097.y;
              p9109 = v9097.z;
              p9110 = v9102.x;
              p9111 = v9102.y;
              p9112 = v9102.z;
            }
            else
            {
              p9107 = 1.0f;
              p9108 = 1.0f;
              p9109 = 1.0f;
              p9110 = 1.0f;
              p9111 = 1.0f;
              p9112 = 1.0f;
            }
            uint v9115 = (((v9070 + asuint(v9015.x)) * 100u) + 96u);
            bool v9119 = ((int)Uload1(t252, (v83 + 188u)).x < (int)0u);
            uint v9126 = select(v9119, (Uload1(t252, (v83 + 188u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 188u)).x, 0x1fffffu) << 2u)).x);
            float4 v9133 = Fload1(H_Raw(min(select(v9119, 0x9423fu, Uload1(t252, (v83 + 188u)).x), 0xf423fu)), min(max(v9115, (v9115 + v9126)), 0x7fffffc0u));
            uint v9136 = ubfe(1u, 16u, asuint(v8965.y));
            if (((0u == asuint(v9133.x)) | (1u == v9136)))
            {
              p9174 = p9107;
              p9175 = p9108;
              p9176 = p9109;
              p9177 = v9136;
              p9178 = p8959;
              p9179 = p9110;
              p9180 = p9111;
              p9181 = p9112;
            }
            else
            {
              float4 v9144 = Fload1(H_Raw(min(select(v9002, 0x9423fu, Uload1(t252, (v83 + 172u)).x), 0xf423fu)), min(((v8997 + 32u) + v9009), 0x7fffffc0u));
              float v9148 = (float)(asuint(v9133.x) & 255u);
              float v9150 = (float)ubfe(8u, 8u, asuint(v9133.x));
              float v9152 = (float)ubfe(8u, 16u, asuint(v9133.x));
              float v9154 = (float)(asuint(v9133.x) >> 24u);
              float v9161 = (0.003921569f * v9154);
              float v9166 = mad(v9144.x, mad((-0.003921569f), v9150, p9111), (0.003921569f * v9150));
              p9174 = mad(v9144.x, mad((-0.003921569f), v9154, p9107), v9161);
              p9175 = mad(v9144.x, mad((-0.003921569f), v9154, p9108), v9161);
              p9176 = mad(v9144.x, mad((-0.003921569f), v9154, p9109), v9161);
              p9177 = asuint(v9144.x);
              p9178 = asuint(v9166);
              p9179 = mad(v9144.x, mad((-0.003921569f), v9148, p9110), (0.003921569f * v9148));
              p9180 = v9166;
              p9181 = mad(v9144.x, mad((-0.003921569f), v9152, p9112), (0.003921569f * v9152));
            }
            p9199 = p9177;
            p9200 = f16tof32((asuint(v8965.y) & 65535u));
            p9201 = (p9181 * p8953);
            p9202 = (f16tof32(asuint(v8973.y)) * p9176);
            p9203 = asuint((p9180 * p8952));
            p9204 = asuint((f16tof32(asuint(v8973.x)) * p9174));
            p9205 = (f16tof32((asuint(v8973.x) >> 16u)) * p9175);
            p9206 = asuint((p9179 * v8530.x));
            p9207 = p9178;
          }
          float v9210 = (asfloat(p9206) + asfloat(p9204));
          float v9218 = select((v9210 == 0.0f), 0.0f, ((-1.442695f) * v9210));
          float v9226 = exp2((((-1.442695f) * p9200) * (p9201 + p9202)));
          float v9227 = exp2(times(v9218, p9200));
          float v9229 = exp2((((-1.442695f) * (asfloat(p9203) + p9205)) * p9200));
          p9247 = times(v9226, p8387);
          p9248 = times(v9229, p8388);
          p9249 = times(v9227, p8389);
          p9250 = asuint(v9227);
          p9251 = asuint(v9229);
          p9252 = p9199;
          p9253 = p9204;
          p9254 = p9207;
          p9255 = p8960;
        }
        else
        {
          p9247 = p8387;
          p9248 = p8388;
          p9249 = p8389;
          p9250 = v8412;
          p9251 = v8520;
          p9252 = v8496;
          p9253 = v2004;
          p9254 = p8390;
          p9255 = p8391;
        }
        if (v8524)
        {
          p9645 = p9247;
          p9646 = p9248;
          p9647 = p9249;
        }
        else
        {
          uint v9257 = (p9250 * 116u);
          uint v9258 = (v9257 + 108u);
          float4 v9262 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(max(v9258, (v9258 + v8425)), 0x7fffffc0u));
          uint v9265 = (asuint(v9262.x) * 48u);
          float4 v9272 = Fload1(H_Raw(min(select(v87, 0x9423fu, Uload1(t252, (v83 + 196u)).x), 0xf423fu)), min(max(v9265, (v9265 + select(v87, (Uload1(t252, (v83 + 196u)).x << 4u), v91.x))), 0x7fffffc0u));
          uint v9275 = (65535u & asuint(v9272.x));
          uint v9277 = min((p9251 >> 5u), 0x9423eu);
          float4 v9284 = Fload1(H_Raw(v9277 /*nonuniform*/), (12u + Uload1(t253, (v9277 << 2u)).x));
          uint v9288 = (asuint(v9284.x) >> 7u);
          uint v9289 = (15u & asuint(v9284.x));
          uint v9290 = (60u & (asuint(v9284.x) >> 3u));
          uint v9291 = (0x1fffffcu & v9288);
          uint v9293 = (p9252 & 0xffffffu);
          uint v9294 = (v9290 * v9293 + v9291);
          if (2u == v9289)
          {
            float4 v9298 = Fload2(H_Raw(v9277 /*nonuniform*/), (v9294 + Uload1(t253, (v9277 << 2u)).x));
            p9304 = asuint(v9298.x);
            p9305 = asuint(v9298.y);
          }
          else
          {
            p9304 = v9288;
            p9305 = v9289;
          }
          if (2u == v9289)
          {
            p9331 = p9304;
            p9332 = p9305;
            p9333 = p9253;
          }
          else
          {
            float4 v9308 = Fload1(H_Raw(v9277 /*nonuniform*/), (124u + Uload1(t253, (v9277 << 2u)).x));
            float4 v9311 = Fload1(H_Raw(v9277 /*nonuniform*/), (v9294 + Uload1(t253, (v9277 << 2u)).x));
            float v9318 = max(((float)(int)ibfe(16u, 0u, (asuint(v9311.x) & 65535u)) * 0.00003051851f), (-1.0f));
            p9331 = asuint((v9318 * v9308.x));
            p9332 = asuint((max(((float)(int)ibfe(16u, 0u, (asuint(v9311.x) >> 16u)) * 0.00003051851f), (-1.0f)) * v9308.x));
            p9333 = asuint(v9318);
          }
          uint v9334 = (v9290 * v8511 + v9291);
          if (2u == v9289)
          {
            float4 v9338 = Fload2(H_Raw(v9277 /*nonuniform*/), (v9334 + Uload1(t253, (v9277 << 2u)).x));
            p9344 = asuint(v9338.x);
            p9345 = asuint(v9338.y);
          }
          else
          {
            p9344 = p9254;
            p9345 = p9255;
          }
          if (2u == v9289)
          {
            p9375 = p9333;
            p9376 = p9344;
            p9377 = p9345;
          }
          else
          {
            float4 v9348 = Fload1(H_Raw(v9277 /*nonuniform*/), (124u + Uload1(t253, (v9277 << 2u)).x));
            float4 v9352 = Fload1(H_Raw(v9277 /*nonuniform*/), (v9334 + Uload1(t253, (v9277 << 2u)).x));
            float v9364 = max(((float)(int)ibfe(16u, 0u, (asuint(v9352.x) >> 16u)) * 0.00003051851f), (-1.0f));
            p9375 = asuint(v9348.x);
            p9376 = asuint((max(((float)(int)ibfe(16u, 0u, (asuint(v9352.x) & 65535u)) * 0.00003051851f), (-1.0f)) * v9348.x));
            p9377 = asuint(times(v9364, v9348.x));
          }
          float v9380 = (asfloat(p9376) + asfloat(p9331));
          float v9383 = (asfloat(p9377) + asfloat(p9332));
          uint v9384 = (v9290 * v8523 + v9291);
          if (2u == v9289)
          {
            float4 v9388 = Fload2(H_Raw(v9277 /*nonuniform*/), (v9384 + Uload1(t253, (v9277 << 2u)).x));
            p9394 = asuint(v9388.x);
            p9395 = asuint(v9388.y);
          }
          else
          {
            p9394 = v9334;
            p9395 = p9375;
          }
          if (2u == v9289)
          {
            p9424 = p9394;
            p9425 = p9395;
          }
          else
          {
            float4 v9398 = Fload1(H_Raw(v9277 /*nonuniform*/), (124u + Uload1(t253, (v9277 << 2u)).x));
            float4 v9401 = Fload1(H_Raw(v9277 /*nonuniform*/), (v9384 + Uload1(t253, (v9277 << 2u)).x));
            float v9413 = max(((float)(int)ibfe(16u, 0u, (asuint(v9401.x) >> 16u)) * 0.00003051851f), (-1.0f));
            p9424 = asuint((max(((float)(int)ibfe(16u, 0u, (asuint(v9401.x) & 65535u)) * 0.00003051851f), (-1.0f)) * v9398.x));
            p9425 = asuint(times(v9413, v9398.x));
          }
          uint v9426 = (v9257 + 52u);
          float4 v9430 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(max(v9426, (v9426 + v8425)), 0x7fffffc0u));
          float v9436 = (v9383 + asfloat(p9425));
          float4 v9447 = H_2D(min((asuint(v9430.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).SampleLevel(s1, float2((0.33333334f * (v9380 + asfloat(p9424))), select((v9436 == 0.0f), 0.0f, (0.33333334f * v9436))), 0.0f);
          bool v9455 = ((int)Uload1(t252, (v83 + 156u)).x < (int)0u);
          uint v9462 = select(v9455, (Uload1(t252, (v83 + 156u)).x << 4u), Uload1(t253, (min(Uload1(t252, (v83 + 156u)).x, 0x1fffffu) << 2u)).x);
          float4 v9468 = Fload1(H_Raw(min(select(v9455, 0x9423fu, Uload1(t252, (v83 + 156u)).x), 0xf423fu)), min(((v9275 << 3u) + v9462), 0x7fffffc0u));
          if ((0.0f > v9468.x))
          {
            uint v9473 = (v9257 + 112u);
            float4 v9477 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(max(v9473, (v9473 + v8425)), 0x7fffffc0u));
            p9483 = f16tof32((asuint(v9477.x) & 65535u));
          }
          else
          {
            p9483 = v9468.x;
          }
          float4 v9485 = Fload1(H_Raw(v9277 /*nonuniform*/), (4u + Uload1(t253, (v9277 << 2u)).x));
          uint v9490 = (60u & (asuint(v9485.x) >> 3u));
          uint v9491 = (0x1fffffcu & (asuint(v9485.x) >> 7u));
          float4 v9494 = Fload1(H_Raw(v9277 /*nonuniform*/), ((v9490 * v9293 + v9491) + Uload1(t253, (v9277 << 2u)).x));
          float v9498 = (float)ubfe(8u, 16u, asuint(v9494.x));
          float4 v9501 = Fload1(H_Raw(v9277 /*nonuniform*/), ((v9490 * v8511 + v9491) + Uload1(t253, (v9277 << 2u)).x));
          float v9505 = (float)ubfe(8u, 16u, asuint(v9501.x));
          uint v9506 = (v9490 * v8523 + v9491);
          float4 v9508 = Fload1(H_Raw(v9277 /*nonuniform*/), (v9506 + Uload1(t253, (v9277 << 2u)).x));
          uint v9511 = (v9257 + 60u);
          float4 v9515 = Fload1(H_Raw(min(select(v8418, 0x9423fu, Uload1(t252, (v83 + 76u)).x), 0xf423fu)), min(max(v9511, (v9511 + v8425)), 0x7fffffc0u));
          float v9519 = (float)ubfe(8u, 16u, asuint(v9508.x));
          uint v9520 = (asuint(v9515.x) << 5u);
          p9522 = 0u;
          p9523 = v9506;
          [loop] for (;;) // 9521
          {
            uint v9524 = WaveReadLaneFirst(v9520);
            uint v9532 = (dims(H_1D(min((v9524 >> 5u), 0x9423eu)), 0u).x - 1u);
            v9537 = select((v9524 == v9520), ((v9532 & 3u) | (ubfe(14u, 2u, v9532) << 2u)), p9523);
            uint v9538 = (p9522 + 1u);
            if (((v9524 == v9520) | (v9538 >= 4096u)))
            {
              break;
            }
            else
            {
              p9522 = v9538;
              p9523 = v9537;
              continue;
            }
          }
          uint v9543 = (1u + (v9537 & 65535u));
          p9545 = 0u;
          [loop] for (;;) // 9544
          {
            uint v9546 = WaveReadLaneFirst(v9520);
            v9557 = ubfe(4u, 12u, (0x80000facu | ((dims(H_1D(min((v9546 >> 5u), 0x9423eu)), 0u).w - 1u) << 16u)));
            uint v9558 = (p9545 + 1u);
            if (((v9546 == v9520) | (v9558 >= 4096u)))
            {
              break;
            }
            else
            {
              p9545 = v9558;
              continue;
            }
          }
          uint v9562 = ubfe(3u, v9557, v9543);
          uint v9564 = (uint)p9483;
          uint v9570 = ((v9543 >> v9557) >> ((8u - v9562) & 31u));
          uint v9574 = (select((v9564 >= v9570), ((uint)(-1) + v9570), v9564) * (256u >> v9562));
          float4 v9580 = H_1D(min((asuint(v9515.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).Load(uint2((v9574 + (uint)(0.5f + v9498)), 0u));
          float4 v9587 = H_1D(min((asuint(v9515.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).Load(uint2((v9574 + (uint)(0.5f + v9505)), 0u));
          float4 v9597 = H_1D(min((asuint(v9515.x) & 0x7ffffffu), 0x9423eu) /*nonuniform*/).Load(uint2((v9574 + (uint)(0.5f + v9519)), 0u));
          float v9603 = select((p9249 == 0.0f), 0.0f, (0.33333334f * p9249));
          float v9606 = select((p9248 == 0.0f), 0.0f, (0.33333334f * p9248));
          float v9609 = select((p9247 == 0.0f), 0.0f, (0.33333334f * p9247));
          float v9610 = ((v9587.x + v9580.x) + v9597.x);
          float v9611 = ((v9587.y + v9580.y) + v9597.y);
          float v9616 = times(v9603, v9447.x);
          float v9621 = times(v9606, v9447.y);
          float v9622 = ((v9587.z + v9580.z) + v9597.z);
          float v9627 = times(v9609, v9447.z);
          p9645 = times(v9627, v9622);
          p9646 = times(v9621, v9611);
          p9647 = times(v9616, v9610);
        }
      }
      else
      {
        p9645 = p8387;
        p9646 = p8388;
        p9647 = p8389;
      }
      p9650 = p9645;
      p9651 = p9646;
      p9652 = p9647;
    }
    float4 v9657 = Fload1(H_Raw(min(select(v1094, 0x9423fu, Uload1(t252, (v83 + 92u)).x), 0xf423fu)), (4u + select(v1094, (Uload1(t252, (v83 + 92u)).x << 4u), v1101.x)));
    float v9673 = min(max(times(v9657.x, p9652), 0.0f), 65408.0f);
    float v9675 = min(max(times(v9657.x, p9651), 0.0f), 65408.0f);
    float v9677 = min(max(times(v9657.x, p9650), 0.0f), 65408.0f);
    uint v9683 = (0x7f800000u & (0x7804000u + asuint(max(max(max(0.000015258789f, v9673), v9675), v9677))));
    uint v9697 = (((asuint((asfloat(v9683) + v9677)) << 18u) | ((v9683 << 4u) + 0x10000000u)) | (asuint((asfloat(v9683) + v9675)) << 9u));
    float v9705 = asfloat((v9697 | (511u & asuint((asfloat(v9683) + v9673)))));
    H_RWBuf(min(Uload1(t252, (v6 + 56u)).x, 0xf423fu))[v96] = v9705.xxxx;
    H_RWBuf(min(Uload1(t252, (v6 + 52u)).x, 0xf423fu))[v96] = p8386.xxxx;
  }
}
