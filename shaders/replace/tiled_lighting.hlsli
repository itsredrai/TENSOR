#ifndef LARP_TILED_LIGHTING_INCLUDED
#define LARP_TILED_LIGHTING_INCLUDED

// TENSOR: what the pixel programs that light the screen's tiles have in common (drawn with 25ebc92075b62822 and its
// three twins, one program a kind of material). Each reads a pixel of the G-buffer and adds the sun, a second soft
// shadow, the lights of the pixel's cell of 8x8, what falls in from everywhere and the reflection.
//
// Where the time goes on a GeForce, and what is done about it here:
// - Every read of a buffer goes through the texture units. The translation reads the lists of views, the lights'
//   records and most constants a dword at a time; here they come in fours, and constants that lie in the title's heap
//   come as rows of a constant buffer (constant_rows.hlsli).
// - The title walks the lights of a whole wave together, because its scalar registers need that. Here each pixel walks
//   its own cell's lights, in the same order, so the sums are the same.
// - A light whose reach ends before the pixel gives nothing. It is left before its masks, shadow and pictures are read.
//
// Interface: b0 space0 user data (row 2 is read through a zero the host keeps in row 3, README "Other(266)"),
// t252 and t253 space1 the lists of views and the views' shifts, s0 to s4 the static samplers.

cbuffer UserData : register(b0, space0) { uint4 ud[4]; };
ByteAddressBuffer t_tables : register(t252, space1);
ByteAddressBuffer t_shifts : register(t253, space1);
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);
SamplerState s4 : register(s4, space0);

#include "view_heap_layout.hlsli"
#include "constant_rows.hlsli"

static const float PI_INV = 0.31830987f;
static const float3 GRAY = float3(0.2125f, 0.7154f, 0.0721f);

// ---------------------------------------------------------------------------------------------------
// Views. A word of a list is a slot of the view heap, or, with its top bit set, a place in the title's heap in
// steps of 16 bytes. The lists' words are read in fours: the names below say which one a view is.

Texture2D<float4> tex(uint w) { Texture2D<float4> r = ResourceDescriptorHeap[min(w, NULL_SLOT)]; return r; }
Texture2D<uint4> utex(uint w) { Texture2D<uint4> r = ResourceDescriptorHeap[min(w, NULL_SLOT)]; return r; }

struct Bytes { uint slot; uint base; };
Bytes open_bytes(uint w)
{
    Bytes b;
    if (int(w) < 0) { b.slot = min(HEAP_VIEW_SLOT, NULL_SLOT); b.base = w << 4u; }
    else { b.slot = min(w, NULL_SLOT); b.base = t_shifts.Load(min(w, 2097151u) << 2u); }
    return b;
}
uint byte1(Bytes b, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[b.slot]; return r.Load(b.base + off); }
uint2 byte2(Bytes b, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[b.slot]; return r.Load2(b.base + off); }
uint4 byte4(Bytes b, uint off) { ByteAddressBuffer r = ResourceDescriptorHeap[b.slot]; return r.Load4(b.base + off); }

// Rows of 16 bytes of a small record all pixels read alike.
struct Small { uint word; uint base; };
Small open_small(uint w)
{
    Small s;
    s.word = w;
    s.base = 0u;
    if (int(w) >= 0) s.base = t_shifts.Load(min(w, 2097151u) << 2u);
    return s;
}
float4 row_of(Small s, uint row)
{
    float4 v;
    [branch] if (int(s.word) < 0)
    {
        ConstantBuffer<Rows> b = ResourceDescriptorHeap[WINDOWS_AT + ((s.word & 0x0fffffffu) >> 11u)];
        v = b.r[(s.word & 2047u) + row];
    }
    else
    {
        ByteAddressBuffer r = ResourceDescriptorHeap[min(s.word, NULL_SLOT)];
        v = asfloat(r.Load4(s.base + row * 16u));
    }
    return v;
}
// A constant view (its raw view has no shift; a slot's twin shows it as rows).
struct Consts { uint slot; uint row; };
Consts open_consts(uint w)
{
    Consts c;
    if (int(w) < 0) { c.slot = WINDOWS_AT + ((w & 0x0fffffffu) >> 11u); c.row = w & 2047u; }
    else { c.slot = t_shifts.Load(min(w + 1u, 2097151u) << 2u) == TWIN_MARK ? w + 1u : WINDOW_NULL; c.row = 0u; }
    return c;
}
float4 row_of(Consts c, uint row) { ConstantBuffer<Rows> b = ResourceDescriptorHeap[min(c.slot, NULL_SLOT)]; return b.r[c.row + row]; }

// ---------------------------------------------------------------------------------------------------

float sq(float x) { return x * x; }
float pow5(float x) { float s = x * x; return s * s * x; }
float smooth(float x) { return x * x * (3.0f - 2.0f * x); }
float half_lo(uint w) { return f16tof32(w & 0xffffu); }
float half_hi(uint w) { return f16tof32(w >> 16u); }
float byte_of(uint w, uint at) { return float((w >> at) & 255u) * (1.0f / 255.0f); }
float gray(float3 c) { return dot(c, GRAY); }
// 0 where the length is infinite: the console's product of 0 and anything is 0.
float times_or_zero(float a, float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }

// ---------------------------------------------------------------------------------------------------
// The specular and diffuse terms every light shares.

struct Surface
{
    float3 pos;       // from the camera
    float3 n, v, r;   // normal, from the camera to the pixel, its reflection
    float rough, alpha, vis_v, gloss;  // roughness; its square; the view's part of the visibility; how sharp mirror pictures are
    float nov, nov5;
    float3 albedo;    // over pi
    float3 f0;
    float f90;
    float gray_mix;   // how gray the light on it turns
};

float view_vis(float nov, float a2) { return sqrt(nov * nov * (1.0f - a2) + a2); }
float gloss_of(float rough) { return saturate((rough - 0.08f) * 1.0869565f); }
float alpha_of(float rough) { return max(0.001f, rough * rough); }

// How much a rough surface gives back that one bounce between its facets loses.
float multi_bounce(float a, float nol)
{
    float r = -1.4594f * a * (((0.73343f * a - 2.61748f) * a + 2.77203f) * a - 0.20276f) * nol;
    return 1.0f / (r * ((((4.51786f * nol - 13.70343f) * nol + 15.88844f) * nol - 9.11368f) * nol + 3.09507f) + 1.0f) - 1.0f;
}
float rough_diffuse(float a, float nov5, float nol5, float loh)
{
    float f = 2.0f * loh * loh * a, h = 0.5f * a - 1.0f;
    return PI_INV * (1.0f - 0.33774835f * a) * (((f - 1.0f) * nov5 * nol5 + nol5 + nov5) * f + (nol5 * h + 1.0f) * (nov5 * h + 1.0f));
}
float facets(float a, float noh) { float t = noh * a; return PI_INV * sq(a / (t * t + (1.0f - noh * noh))); }

// ---------------------------------------------------------------------------------------------------
// The lights of a cell.

struct LightViews
{
    uint grid;                    // 3-D: x, y, then the first and last word of 32 lights and the words' bits
    Bytes records, colors;
    uint caps, soft;              // words of the lists: how far a spot's cap reaches; the light a sphere gives by angle and size
    uint tile_shadows, tile_index, tile_pixels;
    float2 packing;               // cells a row of that atlas; 1 in the second where it has 4 bits a pixel
    float gloss_range;            // two halves: how a spot's picture sharpens
    float2 masks;                 // the pixel's two masks a light can ask for
    bool plain, body;             // no wetness mask in this frame; the pixel is of the kind some lights leave out or light alone
    float wetness;
    float3 absorb;
};

struct Lit { float3 spec, diff, back; };

struct LightHit
{
    float dist2;
    float3 ld, ls;                 // to the light for the diffuse term, to its nearest point for the mirror
    float spec, diff, gate, near;  // strengths; near: one over the distance to the nearest point
    float round; float3 lt;        // for thin things: the light that goes through, the way to the point nearest to the view's own ray
    float far; uint number;        // the distance over its reach, squared; its shadow's number
    float3 cookie, pic_spec, pic_diff;
};

float acos_neg(float x)
{
    float t = abs(x);
    float p = ((((-0.0043601324f * t + 0.019467467f) * t - 0.045130268f) * t + 0.08797309f) * t - 0.21453293f) * t + 1.5707964f;
    p *= sqrt(1.0f - t);
    return x < 0.0f ? p : 3.1415927f - p;
}
// x: by a sphere of a size; y: what of it goes round and through thin things.
float2 soft_light(uint view, float nol, float size)
{
    float q = sqrt(abs(nol));
    return tex(view).SampleLevel(s0, float2((nol < 0.0f ? -q : q) * 0.5f + 0.5f, sqrt(saturate(rsqrt(size) * 0.01010101f - 0.01010101f))), 0.0f).xy;
}
float3 cube(uint slot, SamplerState s, float3 d, float lod)
{
    TextureCube<float4> t = ResourceDescriptorHeap[NonUniformResourceIndex(min(slot, TITLE_LIMIT))];
    return t.SampleLevel(s, d, lod).xyz;
}
float3 flat(uint slot, SamplerState s, float2 uv, float lod)
{
    Texture2D<float4> t = ResourceDescriptorHeap[NonUniformResourceIndex(min(slot, TITLE_LIMIT))];
    return t.SampleLevel(s, uv, lod).xyz;
}

#endif
