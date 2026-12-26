#ifndef LARP_TILED_WEATHERING_INCLUDED
#define LARP_TILED_WEATHERING_INCLUDED

// TENSOR: what the two programs of the tiles' weathering share (6578e6455aa7bedc, 983a4ff5b7f5e8b6): their bindings, their
// reads by the translation's rules, and the test that says early where the layer on them cannot show.

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };
ByteAddressBuffer t252 : register(t252, space1);
ByteAddressBuffer t253 : register(t253, space1);
ByteAddressBuffer t246 : register(t246, space1);

struct Rows4 { uint4 r[4096]; };
struct CB { uint slot; uint4 operator[](uint i) { ConstantBuffer<Rows4> c = ResourceDescriptorHeap[slot]; return c.r[i]; } };
CB H_CB(uint i) { CB c; c.slot = i; return c; }
Texture2D<float4> H_2D(uint i) { Texture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
Texture2DArray<float4> H_2DA(uint i) { Texture2DArray<float4> t = ResourceDescriptorHeap[i]; return t; }
ByteAddressBuffer H_Raw(uint i) { ByteAddressBuffer t = ResourceDescriptorHeap[i]; return t; }
float4 G_load(uint i, uint2 at) { RWTexture2D<float4> t = ResourceDescriptorHeap[i]; return t.Load(at); }
void G_store(uint i, uint2 at, float4 v) { RWTexture2D<float4> t = ResourceDescriptorHeap[i]; t[at] = v; }
uint4 Uload1(ByteAddressBuffer b, uint o) { return uint4(b.Load(o), 0, 0, 0); }
uint4 Uload3(ByteAddressBuffer b, uint o) { return uint4(b.Load3(o), 0); }
float4 Fload1(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load(o), 0, 0, 0)); }
float4 Fload2(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load2(o), 0, 0)); }
float4 Fload3(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load3(o), 0)); }
float4 Fload4(ByteAddressBuffer b, uint o) { return asfloat(b.Load4(o)); }
uint ubfe(uint w, uint o, uint v) { return (v >> o) & ((1u << w) - 1u); }

// What decides whether the layer shows on a pixel, read before its neighbours: its constants and its noise.
struct Layer { float4 a, k, q; float2 b, o; float up, noise; };
float or_zero(float a, float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }
// `facing`: how much the pixel faces the camera. False where the layer cannot reach it whatever its neighbours say:
// the layer's amount is that of its constants and noise times a factor of at most 1, and shows from there on.
bool layer_may(ByteAddressBuffer rows, uint at, ByteAddressBuffer wind, uint wind_at, uint noise_map, float3 place, float facing, float f0, float lum, out Layer l)
{
    l = (Layer)0;
    l.k = asfloat(rows.Load4(at + 1684u));
    l.q = asfloat(rows.Load4(at + 1700u));
    l.o = asfloat(rows.Load2(at + 1716u));
    float t = 1.0f / (l.q.z - l.q.y);
    t = isinf(t) ? abs(t) : t;
    float base = mad(l.q.x - 1.0f, saturate(or_zero(t, lum - l.q.y)), 1.0f) * mad(1.0f - l.k.w, saturate(2.7027028f * f0), l.k.w);
    float most = saturate(l.k.y * saturate(l.k.z * saturate(base + abs(l.o.y)) * l.k.x));
    if (facing > most * 1.0001f + 1e-6f) return false;
    l.a = asfloat(wind.Load4(wind_at + 160u));
    l.b = asfloat(wind.Load2(wind_at + 176u));
    l.up = asfloat(rows.Load(at + 1544u));
    float along = mad(l.b.y - l.b.x, saturate(or_zero(l.a.w, place.z)), l.b.x);
    float2 xy = float2(mad(-(l.up * (l.a.x * along)), l.q.w, place.x), mad(-(l.up * (l.a.y * along)), l.q.w, place.y));
    l.noise = H_2DA(noise_map).SampleLevel(s3, float3(or_zero(l.o.x, xy.x), or_zero(l.o.x, xy.y), 0.0f), 0.0f).x;
    most = saturate(l.k.y * saturate(l.k.z * saturate(mad(l.o.y, mad(l.noise, 2.0f, -1.0f), base)) * l.k.x));
    return !(facing > most * 1.0001f + 1e-6f);
}

#endif
