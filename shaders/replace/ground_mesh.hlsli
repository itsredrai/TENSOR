// The title's two mesh programs of the ground cover (grass, ferns, small plants), each plant one instance of a small
// model on a patch of ground:
//   - a6a6702e5c2a8ba9: plants the wind bends;
//   - df4b2c7798c14c90 (GROUND_PUSHED 1): the same, and they flutter, give way to what walks through them (two lists of
//     shapes a kind of plant) and lie flat where the ground's mask says so.
// What they compute is the console's: the wind field, the hashes, the frames and the pushes are the translations'
// statements, one by one. The wind is found at every vertex's own place, as there: it is not the plant's.
//
// What is different is how often and in what order. The translations go through the wind field once for this frame and
// once for the one before, and hash, load and sample everything twice, one after another. Here:
//   - both frames go through every step together, so what a step waits for (its words of the wind block, its textures)
//     is waited for once. How long a group stays on the card is what costs: 25 floats a vertex, all of them inputs of the
//     pixel programs, let three groups in at a time on a GTX 1650, whatever they do. (Two fewer would let a fourth in and
//     save another fifth, measured; that takes other pixel programs);
//   - what the frames share is found once: the hashes, the noise's direction, the plant, the ground's normal;
//   - what does not wait for the wind (the noise, the gusts' picture, the ground under the vertex) is asked for before it;
//   - a pack's counts come from its first meshlet, read by every lane: no shared memory and no barrier;
//   - the divisions are the card's own.
// Time of a group on that card, against the translation's: 0.61 where the wind is a grid and nothing else, 0.78 with four
// gusts and two volumes of wind, 0.84 with eight and three (a6a6702e); 0.64, 0.76 and 0.80 (df4b2c77). Two gusts or two
// volumes at a time was slower. The wind once a plant is not to be had here: the title takes it at every vertex's place.
//
// Values may differ from the translation's in their last bits. Not where a bit decides (what the hashes are made of):
// there every step is `precise`. NVIDIA's driver reorders the translation's own sums, so one plant in some hundreds still
// sways from another point of the noise than with it; in the translation the frame before could then miss this one's.
//
// Root constants are read at rows the driver does not know (user_data.hlsli). The first replacement of a6a6702e named
// its rows, and could take other draws' tables: the likely cause of the plants that exploded (issue #16).

#ifndef GROUND_PUSHED
#define GROUND_PUSHED 0
#endif

#include "user_data.hlsli"
#include "view_heap_layout.hlsli"

// The draw's own table: the places of its buffers after the four the programs share.
#if GROUND_PUSHED
#define B_PIVOTS 0u
#define B_META   1u
#define B_WORLD  2u
#define B_MASK   3u
#define B_CURVE  4u
#define B_CAMERA 5u
#else
#define B_META   0u
#define B_WORLD  1u
#define B_MASK   2u
#define B_CURVE  3u
#define B_CAMERA 4u
#endif

struct MeshVert
{
    float  clipDist : SV_ClipDistance0;
    float4 pos      : SV_Position;
    nointerpolation uint4 tc0 : TEXCOORD0;
    float4 tc1      : TEXCOORD1;
    float4 tc2      : TEXCOORD2;
    float2 tc4      : TEXCOORD4;
    float2 tc5      : TEXCOORD5;
    float3 tc6      : TEXCOORD6;
    float  tc7      : TEXCOORD7;
};

ByteAddressBuffer t_tables : register(t252, space1);
ByteAddressBuffer t_shifts : register(t253, space1);
ByteAddressBuffer vb       : register(t3,   space1);
SamplerState      s_static : register(s0,   space0);

static const uint SHIFT_MAX_SLOT = 2097151u;
static const uint RAW_MAX_OFFSET = 2147483584u;

static const float INV_255   = 0.00392156886f;
static const float INV_32767 = 3.05185094e-05f;
static const float INV_65535 = 1.52590219e-05f;
static const float INV_2PI   = 0.159154937f;
static const float INV_2_24  = 5.96046448e-08f;
static const float INV_2_23  = 1.1920929e-07f;

struct RawBuf
{
    ByteAddressBuffer buf;
    uint base;
};

uint safe_addr(uint base, uint off)
{
    uint sum = off + base;
    return min(max(off, sum), RAW_MAX_OFFSET);
}

RawBuf open_raw(uint slot)
{
    bool heap = asint(slot) < 0;
    uint shift = t_shifts.Load(min(slot, SHIFT_MAX_SLOT) << 2);
    RawBuf r;
    r.buf  = ResourceDescriptorHeap[heap ? HEAP_VIEW_SLOT : slot];
    r.base = heap ? (slot << 4) : shift;
    return r;
}

RawBuf open_cbv(uint slot)
{
    bool heap = asint(slot) < 0;
    RawBuf r;
    r.buf  = ResourceDescriptorHeap[heap ? HEAP_VIEW_SLOT : slot];
    r.base = heap ? (slot << 4) : 0u;
    return r;
}

uint vb_addr(uint desc, uint idx)
{
    return ((desc >> 3) & 60u) * idx + ((desc >> 7) & 33554428u);
}

uint pack_f16x2(float lo, float hi)
{
    return (f32tof16(lo) & 65535u) | (f32tof16(hi) << 16);
}

// The console's product: nothing times anything is nothing, infinity too.
float  mul0(float a, float b)  { return (a == 0.0f | b == 0.0f) ? 0.0f : a * b; }
float2 mul0(float2 a, float b) { return float2(mul0(a.x, b), mul0(a.y, b)); }

// Its direction too: that of nothing is nothing. (normalize gives no number there, and a plant with one is not drawn.) Air
// that stands still, a wind block of zeros and a ground without cells come to it.
float3 unit0(float3 v)
{
    float l2 = dot(v, v);
    return v * (l2 > 0.0f ? rsqrt(l2) : 0.0f);
}

float3 decode_oct(float2 e)
{
    float z = 1.0f - abs(e.x) - abs(e.y);
    float t = saturate(-z);
    float2 xy = e + select(e >= 0.0f, -t, t);
    return normalize(float3(xy, z));
}

uint3 pcg3d_24(uint3 s)
{
    const uint M = 16777215u;
    uint3 v = (s & M) * 12616645u + 1013904223u;
    v.x += (v.y & M) * (v.z & M);
    v.y += (v.x & M) * (v.z & M);
    v.z += (v.x & M) * (v.y & M);
    v ^= (v >> 12);
    v.x += (v.y & M) * (v.z & M);
    v.y += (v.x & M) * (v.z & M);
    v.z += (v.x & M) * (v.y & M);
    return v & M;
}

uint4 pcg4d_24(uint4 s)
{
    const uint M = 16777215u;
    uint4 v = (s & M) * 12616645u + 1013904223u;
    v.x += (v.y & M) * (v.w & M);
    v.y += (v.x & M) * (v.z & M);
    v.z += (v.x & M) * (v.y & M);
    v.w += (v.y & M) * (v.z & M);
    v ^= (v >> 12);
    v.x += (v.y & M) * (v.w & M);
    v.y += (v.x & M) * (v.z & M);
    v.z += (v.x & M) * (v.y & M);
    v.w += (v.y & M) * (v.z & M);
    return v & M;
}

// Where in the noise something begins, and the way it goes through it with time.
void noise_track(float3 place, uint seed, out float2 start, out float2 way)
{
    uint4 h1 = pcg4d_24(uint4(asuint(place), seed));
    uint4 h2 = pcg4d_24(h1);
    start = float2(h1.xy) * INV_2_24;
    way   = normalize(mad(float2(h2.xy), INV_2_23, -1.0f));
}

float3 terrain_normal(uint slot, float2 uv, SamplerState samp)
{
    Texture2D<float4> tex = ResourceDescriptorHeap[NonUniformResourceIndex(min(slot & 0x07ffffffu, TITLE_LIMIT))];
    float2 xy = mad(tex.SampleLevel(samp, uv, 0.0f).xy, 2.0f, -1.0f);
    return float3(xy, sqrt(max(1e-4f, 1.0f - xy.y * xy.y - xy.x * xy.x)));
}

// The slots of the global table the wind field reads.
struct WindSlots
{
    uint grid[2], alt[2], over[2], medium[2], emitters[2];
    uint turbulence, gustA, gustB, emitterTex, terrain, volumes;
};

// A box of the wind block (origin, 1 / size, scale) at `at`: where in it p is, 0..1 a side.
float3 box_place(RawBuf block, uint at, float3 p)
{
    float3 origin = asfloat(block.buf.Load3(at));
    float3 inv    = asfloat(block.buf.Load3(at + 36u));
    float  scale  = asfloat(block.buf.Load(at + 52u));
    return (p - origin) * inv * scale;
}

// How far outside the box's middle half a place is, less a half: negative inside the box.
float box_out(float3 uvw)
{
    float3 d = abs(uvw - 0.5f);
    return max(max(d.x, d.y), d.z) - 0.5f;
}

bool box_has(float3 uvw)
{
    float3 d = abs(uvw - 0.5f);
    return d.x <= 0.5f & d.y <= 0.5f & d.z <= 0.5f;
}

// The wind at p in this frame (0) and the one before (1): the local grid with its turbulence, the middle grid where
// that ends, the gusts, and near the ground what the terrain and the wind's volumes do to it. The wind block has the
// two frames 680 bytes apart.
void wind_field(float3 p, RawBuf block, WindSlots t, float turbulenceScale, SamplerState clamp64, SamplerState wrap66,
                out float3 windCur, out float3 windPrev)
{
    uint   at[2] = { block.base, block.base + 680u };
    uint4  some[2] = { block.buf.Load4(at[0] + 280u), block.buf.Load4(at[1] + 280u) }; // (strength), emitters, 288, 292
    uint   flags[2];
    float  scale[2];
    float3 w[2];
    float  over[2], cover[2];
    float3 uvw[2];
    bool   inside[2], turb[2];

    [unroll] for (uint a = 0u; a < 2u; ++a)
    {
        flags[a]  = block.buf.Load(at[a] + 140u);
        scale[a]  = asfloat(block.buf.Load(at[a] + 92u)) * turbulenceScale;
        uvw[a]    = box_place(block, at[a] + ((flags[a] & 4u) != 0u ? 488u : 296u), p);
        inside[a] = box_has(uvw[a]);
        turb[a]   = inside[a] & ((flags[a] & 6u) == 2u) & (scale[a] > 0.0f);
        w[a]      = float3(0.0f, 0.0f, 0.0f);
        over[a]   = 0.0f;
        cover[a]  = 0.0f;
    }

    [branch] if (inside[0] | inside[1])
    {
        [unroll] for (uint f = 0u; f < 2u; ++f)
        {
            bool alt = (flags[f] & 4u) != 0u;
            Texture3D<float4> grid = ResourceDescriptorHeap[alt ? t.alt[f] : t.grid[f]];
            float4 s = grid.SampleLevel(clamp64, uvw[f], 0.0f);
            w[f]     = select(inside[f], s.xyz, float3(0.0f, 0.0f, 0.0f));
            cover[f] = inside[f] ? saturate((alt ? -10.0f : -5.0f) * box_out(uvw[f])) : 0.0f;
            over[f]  = (inside[f] & alt) ? saturate(s.w * scale[f]) : 0.0f;
        }
        [branch] if (turb[0] | turb[1])
        {
            Texture3D<float4> turbulence = ResourceDescriptorHeap[t.turbulence];
            [unroll] for (uint g = 0u; g < 2u; ++g)
            {
                float dens = turbulence.SampleLevel(clamp64, uvw[g], 0.0f).x;
                float k    = clamp((2.0f - asfloat(block.buf.Load(at[g] + 96u)))
                                   - length(w[g]) / asfloat(block.buf.Load(at[g] + 372u)), 0.001f, 1.0f);
                float o    = saturate((1.0f - exp2(log2(1.0f - dens) / k)) * scale[g]);
                over[g]    = turb[g] ? o : over[g];
            }
        }
    }

    [branch] if (over[0] > 0.0f | over[1] > 0.0f)
    {
        [unroll] for (uint f = 0u; f < 2u; ++f)
        {
            Texture3D<float4> overlay = ResourceDescriptorHeap[t.over[f]];
            float3 s = overlay.SampleLevel(clamp64, box_place(block, at[f] + 584u, p), 0.0f).xyz * asfloat(some[f].w);
            bool   on = over[f] > 0.0f;
            w[f]      = select(on, lerp(w[f], s, over[f]), w[f]);
            cover[f]  = on ? 1.0f : cover[f];
        }
    }

    // The wind there is without grids: a direction, stronger with height.
    float3 ambient[2];
    [unroll] for (uint b = 0u; b < 2u; ++b)
    {
        float4 dir = asfloat(block.buf.Load4(at[b] + 160u));
        float2 lo  = asfloat(block.buf.Load2(at[b] + 176u));
        ambient[b] = dir.xyz * lerp(lo.x, lo.y, saturate(dir.w * p.z));
    }

    [branch] if (cover[0] < 1.0f | cover[1] < 1.0f)
    {
        [unroll] for (uint f = 0u; f < 2u; ++f)
        {
            float3 place = box_place(block, at[f] + 392u, p);
            bool   on    = (cover[f] < 1.0f) & box_has(place);
            Texture3D<float4> medium = ResourceDescriptorHeap[t.medium[f]];
            float3 s   = medium.SampleLevel(clamp64, place, 0.0f).xyz;
            float3 far = ambient[f] + asfloat(some[f].z) * (s - ambient[f]);
            w[f]       = select(on, lerp(far, w[f], cover[f]), w[f]);
            cover[f]   = on ? saturate(-10.0f * box_out(place)) : cover[f];
        }
    }

    bool open[2] = { over[0] == 0.0f, over[1] == 0.0f };
    [branch] if (open[0] | open[1])
    {
        // The ground under the vertex is asked for before the gusts are gone through.
        bool   low[2] = { open[0] & (cover[0] < 1.0f), open[1] & (cover[1] < 1.0f) };
        float4 corner[2] = { float4(0.0f, 0.0f, 0.0f, 0.0f), float4(0.0f, 0.0f, 0.0f, 0.0f) };
        float2 cellAt[2] = { float2(0.0f, 0.0f), float2(0.0f, 0.0f) };
        [branch] if (low[0] | low[1])
        {
            Texture2D<float4> terrain = ResourceDescriptorHeap[t.terrain];
            uint tw, th;
            terrain.GetDimensions(tw, th);
            [unroll] for (uint f = 0u; f < 2u; ++f)
            {
                float2 origin = asfloat(block.buf.Load2(at[f] + 236u));
                float2 inv    = asfloat(block.buf.Load2(at[f] + 260u));
                float2 uv     = float2((p.x - origin.x) * inv.x, mad(-(p.y - origin.y), inv.y, 1.0f));
                corner[f]     = terrain.GatherRed(s_static, uv);
                cellAt[f]     = frac(mad(float2(tw, th), uv, -0.5f));
            }
        }

        uint count[2] = { open[0] ? min(some[0].y, 256u) : 0u, open[1] ? min(some[1].y, 256u) : 0u };
        uint most = max(count[0], count[1]);
        [branch] if (most != 0u)
        {
            Texture2D<float4> gustA = ResourceDescriptorHeap[t.gustA];
            Texture2D<float4> gustB = ResourceDescriptorHeap[t.gustB];
            Texture2D<float4> shape = ResourceDescriptorHeap[t.emitterTex];
            RawBuf em[2]     = { open_raw(t.emitters[0]), open_raw(t.emitters[1]) };
            float3 power[2];
            float2 shove[2];
            float3 gust[2]   = { float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f) };
            float3 along[2]  = { float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f) };
            [unroll] for (uint f = 0u; f < 2u; ++f)
            {
                float4 g0  = asfloat(block.buf.Load4(at[f] + 184u));
                float4 g1  = asfloat(block.buf.Load4(at[f] + 200u));
                float2 amp = asfloat(block.buf.Load2(at[f] + 216u));
                float3 strength = gustB.SampleLevel(wrap66, (p.xy - g1.xy) * g1.z, 0.0f).xyz * float3(g1.w, amp);
                float3 d   = gustA.SampleLevel(wrap66, (p.xy - g0.xy) * g0.z, 0.0f).xyz;
                float  d2  = dot(d, d);
                shove[f]   = mad(d.xy, 2.0f, -1.0f) * g0.w;
                power[f]   = strength * (d * (d2 > 0.001f ? rsqrt(d2) : 0.0f));
            }
            // (The frame with fewer emitters meets its last one again, which changes nothing: the greatest are kept.)
            uint start[2] = { min(em[0].base, RAW_MAX_OFFSET - 15360u), min(em[1].base, RAW_MAX_OFFSET - 15360u) };
            uint last[2]  = { max(count[0], 1u) - 1u, max(count[1], 1u) - 1u };
            [loop] for (uint i = 0u; i < most; ++i)
            {
                [unroll] for (uint f = 0u; f < 2u; ++f)
                {
                    uint   e  = min(i, last[f]) * 60u + start[f];
                    float4 e0 = asfloat(em[f].buf.Load4(e));
                    float4 e1 = asfloat(em[f].buf.Load4(e + 16u));
                    float4 e2 = asfloat(em[f].buf.Load4(e + 32u));
                    float2 e3 = asfloat(em[f].buf.Load2(e + 52u));
                    float3 rel = float3(p.xy - e0.xy + shove[f], p.z - e0.z);
                    float2 uv  = float2(dot(e2.yzw, rel), -dot(float3(e0.w, e1.xy), rel)) * e3.x;
                    float3 dir = float3(e1.zw, e2.x);
                    gust[f]  = max(gust[f], (e3.y * power[f]) * shape.SampleLevel(wrap66, uv, 0.0f).xyz);
                    along[f] = select(abs(dir) > abs(along[f]), dir, along[f]);
                }
            }
            [unroll] for (uint h = 0u; h < 2u; ++h)
                w[h] = count[h] != 0u ? w[h] + (gust[h].x + gust[h].y + gust[h].z) * along[h] : w[h];
        }

        [branch] if (low[0] | low[1])
        {
            RawBuf vols = open_raw(t.volumes);
            float3 normal[2], free[2];
            float  ground[2];
            uint   first[2], held[2], steps[2];
            [unroll] for (uint f = 0u; f < 2u; ++f)
            {
                float  bottom = asfloat(block.buf.Load(at[f] + 244u));
                float  size   = asfloat(block.buf.Load(at[f] + 256u));
                float3 cell   = asfloat(block.buf.Load3(at[f] + 268u));
                float4 g      = corner[f];
                float2 s      = cellAt[f];
                ground[f]     = mad(size, lerp(lerp(g.w, g.z, s.x), lerp(g.x, g.y, s.x), s.y), bottom);
                float dy      = lerp(g.x - g.w, g.y - g.z, s.x) * cell.z;
                float dx      = lerp(g.z - g.w, g.y - g.x, s.y) * cell.z;
                float cy      = 2.0f * cell.y;
                float cx      = 2.0f * cell.x;
                normal[f]     = unit0(float3(cy * dx, -cx * dy, -(cy * cx)));
                uint n        = block.buf.Load(at[f]);
                first[f]      = f * n;
                held[f]       = min(n, 256u);
                steps[f]      = low[f] ? held[f] : 0u;
                free[f]       = float3(0.0f, 0.0f, 0.0f);
            }
            uint most_ = max(steps[0], steps[1]);
            uint start = min(vols.base, RAW_MAX_OFFSET - 147456u);
            // (The frame with fewer volumes meets the other's, which counts for nothing: after its own there may be anything.
            // All vertices meet the same one, also those that need it for one frame only: the texture's slot comes from it.)
            [loop] for (uint k = 0u; k < most_; ++k)
            {
                [unroll] for (uint f = 0u; f < 2u; ++f)
                {
                    uint   v      = ((k < held[f] ? first[f] : first[1u - f]) + k) * 144u + start;
                    float3 origin = asfloat(vols.buf.Load3(v));
                    float2 inv    = asfloat(vols.buf.Load2(v + 24u));
                    float4 amount = asfloat(vols.buf.Load4(v + 36u));
                    float3 range  = asfloat(vols.buf.Load3(v + 52u));
                    float3 lo     = asfloat(vols.buf.Load3(v + 64u));
                    float3 loInv  = asfloat(vols.buf.Load3(v + 80u));
                    float3 outLo  = asfloat(vols.buf.Load3(v + 96u));
                    float3 outBy  = asfloat(vols.buf.Load3(v + 112u));
                    uint4  last   = vols.buf.Load4(v + 128u);
                    float3 rel    = p - origin;
                    Texture2D<float4> tex = ResourceDescriptorHeap[min(last.w & 0x07ffffffu, TITLE_LIMIT)];
                    float3 s = tex.SampleLevel(clamp64, float2(rel.x * inv.x, mad(-rel.y, inv.y, 1.0f)),
                                               rel.z * asfloat(last.y)).xyz;
                    float3 d = mad(saturate((s - lo) * loInv), outBy, outLo);
                    float  l2 = dot(d.xy, d.xy) + (last.z == 2u ? d.z * d.z : 0.0f);
                    float  by = (last.z == 1u | last.z == 2u) ? (l2 > 1e-4f ? rsqrt(l2) : 0.0f) : 1.0f;
                    d = float3(d.xy * by, last.z == 2u ? d.z * by : d.z);
                    float above  = p.z - ground[f];
                    float top    = saturate((above - range.y) * range.z);
                    float bottom = saturate((amount.w - above) * range.x);
                    float weight = (top < 1.0f & k < steps[f]) ? asfloat(last.x) : 0.0f;
                    float side   = top > 0.0f ? amount.y * top : amount.x * bottom;
                    free[f] += weight * float3(side * d.xy, (amount.z * d.z) * (1.0f - max(top, bottom)));
                }
            }
            [unroll] for (uint h = 0u; h < 2u; ++h)
            {
                float3 raw   = ambient[h] + free[h];
                float3 slope = raw - dot(raw, normal[h]) * normal[h];
                float  l2    = dot(slope, slope);
                float3 bent  = slope * ((l2 > 0.001f ? rsqrt(l2) : 0.0f) * length(raw));
                float3 blend = asfloat(block.buf.Load3(at[h] + 224u));
                float  by    = blend.z * saturate((blend.x + (ground[h] - p.z)) * blend.y);
                w[h]         = select(low[h], lerp(lerp(raw, bent, by), w[h], cover[h]), w[h]);
            }
        }
    }
    windCur  = w[0];
    windPrev = w[1];
}

#if GROUND_PUSHED
// What the pushes need to know of a vertex.
struct Stalk
{
    float3 up;     // the plant's own up: its tilt
    float3 root;   // where it stands
    float3 at;     // the place the shapes are measured from: the vertex's, or its blade's root
    float3 foot;   // the vertex's place, flat on the ground through the root
    float  along;  // how far along the plant's axis the vertex is
    float  low;    // 1 for a plant under 0.1 high, 0 over 0.3
    float  tall;   // 0 for a plant under 0.25 high, 1 over 0.6
    float  weight; // how much the shapes that push take the vertex along
    bool   blades; // each blade is measured on its own
    float  press;  // how much of a press a plant of its height takes: none under 0.1, 0.99 over 0.3
    float  give;   // the most a shape that comes twice may do
    bool   second; // shapes of the second kind count
};

// Entry i of a list of a kind of plant: bytes after its count.
uint list_entry(RawBuf type, uint list, uint i)
{
    uint word = type.buf.Load(safe_addr(type.base, list + 4u + (i & ~3u)));
    return ((word >> ((i & 3u) << 3)) & 255u) * 60u;
}

// A direction without its part along `up`: the last is what is taken away downwards, already with its sign.
float3 on_ground(float2 dir, float3 up)
{
    float p = up.x * dir.x + up.y * dir.y;
    return float3(dir.x - p * up.x, dir.y - p * up.y, up.z * p);
}

// Lays the vertex along `flat` by `by`, over the ground through the root.
float3 lay(float3 pos, Stalk s, float3 flat, float by, float raise, float3 rest)
{
    float h     = (pos.z - s.root.z) * s.up.z + ((pos.x - s.root.x) * s.up.x + (pos.y - s.root.y) * s.up.y);
    float inv   = rsqrt(flat.z * flat.z + (flat.x * flat.x + flat.y * flat.y));
    float less  = saturate(1.33333337f * by) * -0.5f + 1.0f;
    float z     = s.up.z * -h + pos.z;
    float floor_ = min(s.root.z, z);
    float2 xy   = (mul0(flat.xy * s.along, inv) * less - h * s.up.xy) * by + rest.xy;
    float  up   = ((z - floor_) * s.low + (-(s.along * flat.z) * inv + ((raise - pos.z) + floor_))) * by + rest.z;
    return float3(xy, up);
}

// The two lists of shapes of the plant's kind, in this frame (0) and the one before (1): those that move a vertex one
// after another, and those of which the strongest lays it down.
void pushed(inout float3 pos[2], Stalk s, RawBuf type, uint kind, RawBuf shapes[2], float velocity, float2 fallback)
{
    uint press[2] = { kind + 20u, kind + 60u };
    uint push[2]  = { kind, kind + 40u };
    int4 n = int4(asint(type.buf.Load(safe_addr(type.base, press[0]))), asint(type.buf.Load(safe_addr(type.base, press[1]))),
                  asint(type.buf.Load(safe_addr(type.base, push[0]))), asint(type.buf.Load(safe_addr(type.base, push[1]))));
    int4  count = clamp(n, 0, 256);
    float dist[2] = { 0.150000006f, 0.150000006f };
    float most[2] = { 0.0f, 0.0f };
    float2 way[2] = { float2(1.0f, 1.0f), float2(1.0f, 1.0f) };
    bool  turn[2] = { false, false };

    float level = dot(s.foot, s.up);
    int presses = max(count.x, count.y);
    [loop] for (int i = 0; i < presses; ++i)
    {
        [unroll] for (uint f = 0u; f < 2u; ++f)
        {
            uint   e  = list_entry(type, press[f], uint(i));
            float4 r0 = asfloat(shapes[f].buf.Load4(safe_addr(shapes[f].base, e)));
            float4 r1 = asfloat(shapes[f].buf.Load4(safe_addr(shapes[f].base, e + 16u)));
            float4 r2 = asfloat(shapes[f].buf.Load4(safe_addr(shapes[f].base, e + 44u)));
            uint   flags = asuint(r2.w);
            bool   on = i < (f == 0u ? count.x : count.y)
                      && ((flags & 2u) == 0u || (s.second && -0.200000003f <= dot(r0.xyz, s.up) - level));
            float2 d    = r0.xy - s.at.xy;
            bool   under = r0.z <= s.at.z;
            float  dz   = under ? 0.0f : r0.z - s.at.z;
            float  d2   = d.x * d.x + d.y * d.y;
            float  len  = r1.y - ((flags & 8u) == 0u ? 0.100000001f * (1.0f - s.tall) : 0.0f);
            float  inv  = rsqrt(d2);
            float  k    = saturate(len * rcp(r1.z) - 1.0f);
            float  mid  = -(k * -0.5f + 0.75f) * r1.z + len;
            float2 axis = float2(r0.w, r1.x);
            float  run  = -r0.x * axis.x + (-r0.y * axis.y + (axis.x * s.at.x + axis.y * s.at.y));
            float  held = abs(run) > abs(mid) ? (run == 0.0f ? 0.0f : (run < 0.0f ? -abs(mid) : abs(mid))) : run;
            float3 c    = float3(-held * axis + (s.at.xy - r0.xy), under ? 0.0f : s.at.z - r0.z);
            float  far  = sqrt(c.x * c.x + (c.y * c.y + c.z * c.z));
            float  one  = rcp(far);
            float  fall = rcp(s.blades ? r2.y : r2.x);
            float  out_ = -(abs(axis.x * mul0(c.x, one) + axis.y * mul0(c.y, one)) * (-0.25f + -0.5f * k) + 1.0f) * r1.z + far;
            float  part = 0.0f < far ? 1.0f - saturate(mul0(out_, fall)) : 1.0f;
            float  str  = r1.w * part;
            str = (flags & 4u) == 0u ? str : (r1.w * str) * s.give;
            bool   take = on & !(most[f] > str);
            dist[f] = take ? sqrt(dz * dz + d2) : dist[f];
            way[f]  = select(bool2(take, take), mul0(d, inv), way[f]);
            turn[f] = take ? (flags & 1u) != 0u : turn[f];
            most[f] = on ? max(most[f], str) : most[f];
        }
    }

    int pushes = max(count.z, count.w);
    [loop] for (int j = 0; j < pushes; ++j)
    {
        [unroll] for (uint f = 0u; f < 2u; ++f)
        {
            uint   e  = list_entry(type, push[f], uint(j));
            float4 r0 = asfloat(shapes[f].buf.Load4(safe_addr(shapes[f].base, e)));
            float4 r1 = asfloat(shapes[f].buf.Load4(safe_addr(shapes[f].base, e + 16u)));
            float2 v  = asfloat(shapes[f].buf.Load2(safe_addr(shapes[f].base, e + 32u)));
            float2 r3 = asfloat(shapes[f].buf.Load2(safe_addr(shapes[f].base, e + 52u)));
            uint   flags = asuint(r3.y);
            bool   on   = j < (f == 0u ? count.z : count.w) && ((flags & 2u) == 0u || s.second);
            float2 d    = r0.xy - s.at.xy;
            float  d2   = d.x * d.x + d.y * d.y;
            float2 to   = mul0(d, rsqrt(d2));
            float  wide = (flags & 8u) == 0u ? 1.0f : s.tall * 0.5f + 1.0f;
            float  rad  = r1.z * wide;
            float  len  = r1.y * wide;
            float2 go   = to * -velocity + v;
            float  c    = r0.w * to.x + r1.x * to.y;
            float  near = saturate(-sqrt(d2) * rcp((c * c) * (len - rad) + rad) + 1.0f);
            float2 u    = mul0(go, rsqrt(go.x * go.x + go.y * go.y));
            float  str  = (mul0(near, s.weight) * abs(r1.w)) * saturate(mul0(-(r0.z - s.at.z), rcp(r3.x)) + 1.0f);
            float3 flat = on_ground(r1.w < 0.0f ? -u : u, s.up);
            float  less = saturate(1.33333337f * str) * -0.5f + 1.0f;
            float  by   = saturate((flags & 4u) == 0u ? str : (r1.w * str) * s.give);
            float  inv  = rsqrt(flat.z * flat.z + (flat.x * flat.x + flat.y * flat.y));
            float2 xy   = mul0(s.along, inv) * flat.xy * less + (s.foot.xy - pos[f].xy);
            float  z    = -(s.along * flat.z) * inv + ((0.0500000007f + s.foot.z) - pos[f].z);
            bool   move = on && 0.0f < str;
            pos[f]      = select(bool3(move, move, move), by * float3(xy, z) + pos[f], pos[f]);
        }
    }

    [unroll] for (uint g = 0u; g < 2u; ++g)
    {
        float  by   = s.press * most[g];
        float2 dir  = (turn[g] & !s.blades) ? -way[g] : fallback;
        float3 rest = float3(pos[g].xy, (pos[g].z - 1.0f) + saturate(6.66666651f * dist[g]));
        float3 down = lay(pos[g], s, on_ground(dir, s.up), by, s.low * -0.00999999978f + 0.0299999993f, rest);
        bool   on   = 0.0f < by;
        pos[g]      = select(bool3(on, on, on), down, pos[g]);
    }
}
#endif

[numthreads(128, 1, 1)]
[outputtopology("triangle")]
void main(
    uint  tid     : SV_GroupIndex,
    uint3 groupId : SV_GroupID,
    out vertices MeshVert verts[128],
    out indices  uint3    tris[128])
{
    uint3 tables = user_row(2u).xyz;
    uint  cmd    = user_row(3u).y;
    uint  tabA   = (tables.x >> 5) << 2;
    uint  tabB   = (tables.y >> 5) << 2;

    uint4 b0 = t_tables.Load4(tabB + 4u);      // prop, plants, meshlets, jitter
    uint4 b1 = t_tables.Load4(tabB + 20u);
    uint2 b2 = t_tables.Load2(tabB + 36u);
    uint  mine[6] = { b1.x, b1.y, b1.z, b1.w, b2.x, b2.y };

    // ---- the meshlet, or the pack of them --------------------------------------------------------------------------
    RawBuf ml    = open_raw(b0.z);
    uint4  head  = ml.buf.Load4(ml.base);
    uint   count = head.x & 131071u;
    uint   shift = cmd >> 29;
    uint   base_ = groupId.x << shift;
    uint   slot  = base_;
    uint   subV  = 0u;
    uint   subP  = 0u;
    uint   packed = 1u;
    uint   firstDesc = 0u;
    [branch] if (shift != 0u)
    {
        subV = tid / ((head.w & 127u) + 1u);
        subP = tid / (((head.w >> 7) & 127u) + 1u);
        slot = base_ + subV;
        uint total = 0u;
        if ((cmd & 0x08000000u) != 0u)
        {
            RawBuf list = open_raw(t_tables.Load(tabA + 344u));
            total = list.buf.Load(min(list.base + ((cmd << 2) & 0x1ffffffcu), RAW_MAX_OFFSET)) >> 15;
        }
        packed    = min(base_ + (1u << shift), total) - base_;
        firstDesc = (base_ % count) << 4;
    }
    uint  plantSlot = slot / count;
    uint  meshlet   = slot - plantSlot * count;
    uint2 desc      = ml.buf.Load2(safe_addr(ml.base, 12u + (meshlet << 4)));
    uint  corners   = (desc.x & 127u) + 1u;
    uint  triangles = ((desc.x >> 7) & 127u) + 1u;
    uint  outV      = corners;
    uint  outP      = triangles;
    [branch] if (shift != 0u)
    {
        uint first = ml.buf.Load(safe_addr(ml.base, 12u + firstDesc));
        outV = packed * ((first & 127u) + 1u);
        outP = packed * (((first >> 7) & 127u) + 1u);
    }
    bool invalid = (outV == 0u) | (outP == 0u) | (outV > 128u) | (outP > 128u);
    SetMeshOutputCounts(invalid ? 0u : outV, invalid ? 0u : outP);
    if (invalid)
        return;

    uint primBase = ((head.x << 4) & 0x1ffff0u) | 12u;
    if (tid < outP)
    {
        uint  at   = tid - subP * triangles + ((desc.y >> 16) | ((desc.x << 1) & 65536u));
        uint  word = ml.buf.Load(safe_addr(ml.base, primBase + (at << 2)));
        uint3 tri  = uint3(word & 127u, (word >> 7) & 127u, (word >> 14) & 127u) + subP * corners;
        tris[tid]  = (tid < packed * triangles && all(tri < outV)) ? tri : uint3(0u, 0u, 0u);
    }
    if (tid >= outV)
        return;
    if (tid >= packed * corners)
    {
        verts[tid] = (MeshVert)0;
        return;
    }

    // ---- what the draw has, asked for at once ----------------------------------------------------------------------
    uint4 vbDesc  = vb.Load4(0u);
    uint  vbDesc1 = vb.Load(48u);
    uint4 posMin  = vb.Load4(96u);
    float4 posBy  = asfloat(vb.Load4(112u));

    uint2 a28  = t_tables.Load2(tabA + 112u);   // 896 wind block, 928 patches
    uint  a8   = t_tables.Load(tabA + 32u);     // 256 turns
    uint  a55  = t_tables.Load(tabA + 220u);    // 1760 time
    uint  a60  = t_tables.Load(tabA + 240u);    // 1920 kinds
    uint  a79  = t_tables.Load(tabA + 316u);    // 2528 ground
    uint  a89  = t_tables.Load(tabA + 356u);    // 2848 props
    uint4 a120 = t_tables.Load4(tabA + 480u);   // 3840 noise, 3936 grid
    uint4 a124 = t_tables.Load4(tabA + 496u);   // 4000 alt before, 4064 gusts
    uint4 a152 = t_tables.Load4(tabA + 608u);   // 4896 gust A, 4960 medium
    uint4 a181 = t_tables.Load4(tabA + 724u);   // 5792 emitters' shape, 5856 gust B, 5888 alt
    WindSlots slots;
    slots.grid[0] = a120.w;                           slots.grid[1] = t_tables.Load(tabA + 540u);
    slots.alt[0]  = a181.w;                           slots.alt[1]  = a124.y;
    slots.over[0] = t_tables.Load(tabA + 664u);     slots.over[1] = t_tables.Load(tabA + 704u);
    slots.medium[0] = a152.w;                         slots.medium[1] = t_tables.Load(tabA + 388u);
    slots.emitters[0] = t_tables.Load(tabA + 128u); slots.emitters[1] = t_tables.Load(tabA + 248u);
    slots.turbulence = t_tables.Load(tabA + 432u);
    slots.gustA   = a152.y;
    slots.gustB   = a181.z;
    slots.emitterTex = a181.x;
    slots.terrain = t_tables.Load(tabA + 588u);
    slots.volumes = t_tables.Load(tabA + 332u);

    RawBuf meta   = open_raw(mine[B_META]);
    RawBuf plants = open_raw(b0.y);
    RawBuf prop   = open_raw(b0.x);
    RawBuf props  = open_raw(a89);
    RawBuf kinds  = open_raw(a60);
    RawBuf patches = open_raw(a28.y);
    RawBuf turns  = open_raw(a8);
    RawBuf ground = open_raw(a79);
    RawBuf world  = open_raw(mine[B_WORLD]);
    RawBuf camera = open_cbv(mine[B_CAMERA]);
    RawBuf block  = open_raw(a28.x);
    RawBuf cb     = open_cbv(t_tables.Load((tables.z >> 5) << 2));
    RawBuf time   = open_raw(a55);

    uint   groundFlags = ground.buf.Load(ground.base);
    float4 g128 = asfloat(ground.buf.Load4(ground.base + 128u));
    float  g144 = asfloat(ground.buf.Load(ground.base + 144u));
    float4 g204 = asfloat(ground.buf.Load4(ground.base + 204u));
    float4 c112 = asfloat(cb.buf.Load4(cb.base + 112u));
    float4 c128 = asfloat(cb.buf.Load4(cb.base + 128u));
    float4 c144 = asfloat(cb.buf.Load4(cb.base + 144u));
    float4 c160 = asfloat(cb.buf.Load4(cb.base + 160u));
    float2 when = asfloat(time.buf.Load2(time.base + 1544u)) * INV_2PI;
    bool   windOn = asuint(c112.w) != 0u;

    // ---- the vertex ------------------------------------------------------------------------------------------------
    uint at2  = primBase + (head.y << 2)
              + ((tid - subV * corners + ((desc.y & 65535u) | ((desc.x << 2) & 65536u))) << 1);
    uint pair = ml.buf.Load(min(ml.base + (at2 & 0x7ffffffcu), RAW_MAX_OFFSET));
    uint v    = (at2 & 2u) != 0u ? pair >> 16 : pair & 65535u;

    uint2 p      = vb.Load2(vb_addr(vbDesc.x, v));
    uint  nt     = vb.Load(vb_addr(vbDesc.z, v));
    uint  col1   = vb.Load(vb_addr(vbDesc1, v));
    // The colour is one word or four, the uv one or two. Where it is one it is loaded again for the others, and no word
    // after it: the buffer is an address with no end, and past its last vertex there may be no memory.
    bool  bytes  = (vbDesc.y & 15u) == 6u;
    bool  whole  = (vbDesc.w & 15u) == 2u;
    uint  cAt    = vb_addr(vbDesc.y, v);
    uint  uvAt   = vb_addr(vbDesc.w, v);
    uint  next   = bytes ? 0u : 4u;
    uint4 colour = uint4(vb.Load(cAt), vb.Load(cAt + next), vb.Load(cAt + 2u * next), vb.Load(cAt + 3u * next));
    uint2 uvRaw  = uint2(vb.Load(uvAt), vb.Load(uvAt + (whole ? 4u : 0u)));

    float3 q = float3(mad(float(p.x >> 8), posBy.x, asfloat(posMin.x)),
                      mad(float((p.x & 255u) | ((p.y & 65535u) << 8)), posBy.y, asfloat(posMin.y)),
                      mad(float(p.y >> 16), posBy.z, asfloat(posMin.z)));
    float3 local = select(bool3(posMin.w == 0u, posMin.w == 0u, posMin.w == 0u), q.zyx,
                          select(bool3(posMin.w == 1u, posMin.w == 1u, posMin.w == 1u), q.yzx, q));

    float3 localN, localT;
    if (asint(nt) < 0)
    {
        localN = decode_oct(mad(float2(nt & 1023u, (nt >> 10) & 1023u), 0.00195503421f, -1.0f));
        float sa, ca;
        sincos(mad(float((nt >> 20) & 1023u), 0.00614192151f, -3.14159274f), sa, ca);
        float s = localN.z >= 0.0f ? 1.0f : -1.0f;
        float a = rcp(s + localN.z);
        float b = localN.x * localN.y * a;
        localT = float3(mad(s * localN.x * localN.x * a - 1.0f, ca, -b * sa),
                        mad(s * b, ca, -(localN.y * localN.y * a - s) * sa),
                        mad(s * localN.x, ca, -localN.y * sa));
    }
    else
    {
        localN = decode_oct(mad(float2(nt & 255u, (nt >> 8) & 255u), 0.00784313772f, -1.0f));
        localT = decode_oct(mad(float2((nt >> 16) & 127u, (nt >> 23) & 127u), 0.0157480314f, -1.0f));
    }

    float4 colour0 = select(bool4(bytes, bytes, bytes, bytes),
                            float4(colour.x & 255u, (colour.x >> 8) & 255u, (colour.x >> 16) & 255u, colour.x >> 24) * INV_255,
                            asfloat(colour));
    float3 colour1 = float3(col1 & 255u, (col1 >> 8) & 255u, (col1 >> 16) & 255u) * INV_255;
    int2   s16   = int2(int(uvRaw.x << 16) >> 16, int(uvRaw.x) >> 16);
    float2 uv    = select(bool2(whole, whole), asfloat(uvRaw), max(float2(s16) * INV_32767, -1.0f) * posBy.w);

    // ---- the plant -------------------------------------------------------------------------------------------------
    uint  propAt   = prop.buf.Load(prop.base + 20u) * 48u;
    uint  patchAt  = (props.buf.Load(safe_addr(props.base, propAt + 8u)) >> 16) << 6;
    uint  kindAt   = (props.buf.Load(safe_addr(props.base, propAt + 24u)) >> 16) * 912u;
    uint4 kind     = kinds.buf.Load4(min(kinds.base + kindAt + 124u, RAW_MAX_OFFSET));
    float4 patch0  = asfloat(patches.buf.Load4(min(patches.base + patchAt, RAW_MAX_OFFSET)));
    float4 patch1  = asfloat(patches.buf.Load4(min(patches.base + patchAt + 16u, RAW_MAX_OFFSET)));
    float  patch2  = asfloat(patches.buf.Load(min(patches.base + patchAt + 32u, RAW_MAX_OFFSET)));
    uint  plant    = meta.buf.Load(safe_addr(meta.base, plantSlot << 2));
    uint4 raw      = plants.buf.Load4(min(plants.base + ((plant & 65535u) << 4), RAW_MAX_OFFSET));
    uint  turnAt   = (((raw.w >> 8) & 255u) % 72u) * 48u;
    float3 m0 = asfloat(turns.buf.Load3(safe_addr(turns.base, turnAt)));
    float3 m1 = asfloat(turns.buf.Load3(safe_addr(turns.base, turnAt + 16u)));
    float3 m2 = asfloat(turns.buf.Load3(safe_addr(turns.base, turnAt + 32u)));

    float2 tilt  = mad(float2((raw.y >> 16) & 255u, raw.y >> 24), 0.00784313772f, -1.0f);
    float3 tint  = float3(raw.z & 255u, (raw.z >> 8) & 255u, (raw.z >> 16) & 255u) * INV_255;
    float  scale = max(0.0f, mad(float(raw.z >> 24) * INV_255, patch2 - patch1.w, patch1.w));
    precise float3 root = mad(float3(raw.x & 65535u, raw.x >> 16, raw.y & 65535u) * INV_65535, float3(patch0.w, patch1.xy), patch0.xyz);
    float  wide  = kind.x == 0u ? scale : 1.0f;
    float  along = local.z * scale;
    float2 flat2 = local.xy * wide;

    // Its axes: the turn, then the tilt about the horizontal axis square to it.
    float  tz2   = max(1e-4f, 1.0f - tilt.y * tilt.y - tilt.x * tilt.x);
    float  tz    = sqrt(tz2);
    float  len2  = dot(tilt, tilt);
    float2 ax    = float2(-tilt.y, tilt.x) * rsqrt(len2);
    float2 lean  = ax * sqrt(len2);
    float  rest  = 1.0f - tz;
    bool   leans = tz < 1.0f;
    float  both  = ax.x * rest * ax.y;
    float3 row0  = select(leans.xxx, float3(mad(ax.x * ax.x, rest, tz), both, lean.y), float3(1.0f, 0.0f, 0.0f));
    float3 row1  = select(leans.xxx, float3(both, mad(ax.y * ax.y, rest, tz), -lean.x), float3(0.0f, 1.0f, 0.0f));
    float3 row2  = select(leans.xxx, float3(-lean.y, lean.x, tz), float3(0.0f, 0.0f, 1.0f));
    float3 X = float3(dot(m0, row0), dot(m0, row1), dot(m0, row2));
    float3 Y = float3(dot(m1, row0), dot(m1, row1), dot(m1, row2));
    // The place of the plant's tip a unit up is what its sway is hashed from, bit by bit: every step rounds as the title's.
    // (Left to the driver, one plant in fifty swayed from another point of the noise.)
    precise float3 Z   = mad(m2.z, float3(row0.z, row1.z, row2.z), mad(m2.y, float3(row0.y, row1.y, row2.y), float3(row0.x, row1.x, row2.x) * m2.x));
    precise float3 tip = Z + root;

    float3 off   = flat2.x * X + flat2.y * Y;
    float3 place = float3(off.xy + root.xy, mad(along, Z.z, off.z) + root.z);

    SamplerState clamp64 = SamplerDescriptorHeap[64];
    SamplerState clamp65 = SamplerDescriptorHeap[65];
    SamplerState wrap66  = SamplerDescriptorHeap[66];
    SamplerState wrap67  = SamplerDescriptorHeap[67];

#if GROUND_PUSHED
    float4 c192 = asfloat(cb.buf.Load4(cb.base + 192u));
    bool   blades = asuint(c192.x) != 0u;
    float3 from = place;
    [branch] if (blades)
    {
        Buffer<float4> pivots = ResourceDescriptorHeap[mine[B_PIVOTS]];
        float2 pivot = wide * pivots.Load(int(min(uint(int(255.0f * colour0.w + 0.5f)), 134217727u))).xy;
        from = float3(pivot.y * Y.xy + (pivot.x * X.xy + root.xy), (pivot.y * Y.z + (pivot.x * X.z + along * Z.z)) + root.z);
    }
#else
    float3 from = place;
#endif

    // ---- what the wind moves the plant with, but for its strength: asked for before the wind is known --------------
    bool   other  = (groundFlags & 2u) != 0u;
    float  weight = other ? colour1.z : colour0.z;
    uint   seed   = asuint(other ? colour0.w : colour0.y);
    bool   gusts  = (groundFlags & 4u) == 0u;
    float4 g220   = asfloat(ground.buf.Load4(ground.base + 220u));
    float3 calm[2] = { asfloat(block.buf.Load3(block.base + 160u)), asfloat(block.buf.Load3(block.base + 840u)) };
    Texture1D<float4> curve = ResourceDescriptorHeap[mine[B_CURVE]];
    Texture2D<float4> noise = ResourceDescriptorHeap[a120.x];
    float2 swing[2] = { float2(0.0f, 0.0f), float2(0.0f, 0.0f) };
    float3 blast[2] = { float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f) };
#if GROUND_PUSHED
    float3 shake[4] = { float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f) };
    float2 c64 = asfloat(cb.buf.Load2(cb.base + 64u));
    float4 c80 = asfloat(cb.buf.Load4(cb.base + 80u));
    float4 c96 = asfloat(cb.buf.Load4(cb.base + 96u));
    bool   shakes = asuint(c64.y) != 0u;
    [branch] if (shakes)
    {
        float2 start, way;
        noise_track(root, seed, start, way);
        float2 freq = 0.01f * c80.zw;
        [unroll] for (uint n = 0u; n < 4u; ++n)
        {
            float2 t = c112.z * (freq * colour0.x) + freq * when[n >> 1];
            shake[n] = noise.SampleLevel(wrap67, mad(way, (n & 1u) != 0u ? t.y : t.x, start), 0.0f).xyz;
        }
    }
#endif
    [branch] if (windOn)
    {
        float2 start, way;
        noise_track(tip, seed, start, way);
        float2 freq = 0.01f * c128.zw;
        [unroll] for (uint n = 0u; n < 2u; ++n)
        {
            float2 t = c144.z * (freq * (1.0f - weight)) + freq * when[n];
            swing[n] = float2(noise.SampleLevel(wrap67, mad(way, t.x, start), 0.0f).z,
                              noise.SampleLevel(wrap67, mad(way, t.y, start), 0.0f).z);
        }
        [branch] if (gusts)
        {
            Texture2D<float4> gust = ResourceDescriptorHeap[a124.w];
            [unroll] for (uint m = 0u; m < 2u; ++m)
                blast[m] = gust.SampleLevel(wrap66, mad(g220.y, root.xy, -(calm[m].xy * (g220.z * when[m]))), 0.0f).xyz;
        }
    }

    // ---- the ground's mask: where plants are taken away or lie flat ------------------------------------------------
    float  inv    = rcp(g128.x);
    float2 rel    = mul0(from.xy - g128.yz, rcp(g128.x * 0.5f));
    float  border = mad(10.0f, inv, -1.0f);
    float  edge   = rcp(inv == 0.0f ? 0.0f : 10.0f * inv);
    float2 fade2  = saturate(mul0(-(border + abs(rel)), edge) + 1.0f);
    float  fade   = min(fade2.x, fade2.y);
    bool   gone   = false;
#if GROUND_PUSHED
    float2 press  = float2(1.0f, 1.0f);
    float  pressed = 0.0f;
    bool   anyWay = false;
#endif
    [branch] if (0.0f < fade)
    {
        Texture2D<float4> mask = ResourceDescriptorHeap[mine[B_MASK]];
        float4 m = mask.SampleLevel(wrap66, float2(mad(0.5f, rel.x, g128.w + 0.5f), mad(-0.5f, rel.y, 0.5f - g144)), 0.0f);
#if GROUND_PUSHED
        gone = m.x == 1.0f & m.y == 1.0f & m.z == 1.0f & m.w == 0.0f;
        bool  told = m.x != 0.0f | m.y != 0.0f | m.w != 0.0f;
        float2 way = m.xy;
        if (!told)
        {
            float2 h = mad(float2(pcg3d_24(asuint(root)).xy), INV_2_23, -1.0f);
            way = normalize(h);
        }
        pressed = saturate(asfloat(kind.z) * scale >= m.w ? 8.0f * m.z : 0.0f) * fade;
        press   = pressed != 0.0f ? way * 2.0f - 1.0f : float2(1.0f, 1.0f);
        anyWay  = !told && m.z == 1.0f;
#else
        gone = !(m.w != 0.0f || ((m.x != 0.0f || m.y != 0.0f) && (m.x != 1.0f || m.y != 1.0f || m.z != 1.0f)));
#endif
    }

    float3 w0 = asfloat(world.buf.Load3(world.base));
    float3 w1 = asfloat(world.buf.Load3(world.base + 16u));
    float3 w2 = asfloat(world.buf.Load3(world.base + 32u));
    float3 w3 = asfloat(world.buf.Load3(world.base + 48u));

    // ---- the ground's own normal, from the first of the kind's tiles the vertex is over ----------------------------
    float3 slope = float3(0.0f, 0.0f, 1.0f);
    int    tiles = min(asint(kind.w), 256);
    [loop] for (int t = 0; t < tiles; ++t)
    {
        uint4  tile = kinds.buf.Load4(safe_addr(kinds.base, kindAt + 140u + (uint(t) << 4)));
        float2 on   = mad(-512.0f, float2(asint(tile.x), asint(tile.y)), place.xy);
        float2 in01 = float2(1.953125e-03f * on.x, mad(-1.953125e-03f, on.y, 1.0f));
        if ((tile.z | tile.w) != 0u && all(saturate(in01) == in01))
        {
            float2 at = float2(mad(0.00194549561f, on.x, 1.953125e-03f), mad(-0.00194549561f, on.y, 0.998046875f));
            float3 nA = float3(0.0f, 0.0f, 1.0f), nB = float3(0.0f, 0.0f, 1.0f);
            if (tile.z != 0u) nA = terrain_normal(tile.z, at, clamp65);
            if (tile.w != 0u) nB = terrain_normal(tile.w, at, clamp65);
            nA.y = -nA.y;
            float by = tile.z == 0u ? 1.0f : 0.0f;
            [branch] if (tile.z != 0u & tile.w != 0u)
            {
                float2 far = asfloat(ground.buf.Load2(ground.base + 164u));   // from, over
                float3 r   = place.x * w0 + place.y * w1 + place.z * w2 + w3;
                float3 e   = r.x * asfloat(camera.buf.Load3(camera.base)) + r.y * asfloat(camera.buf.Load3(camera.base + 16u))
                           + r.z * asfloat(camera.buf.Load3(camera.base + 32u)) + asfloat(camera.buf.Load3(camera.base + 48u));
                by = far.y <= 0.0f ? 0.0f : saturate((length(e) - far.x) * rcp(far.y));
            }
            slope = by * (nB - nA) + nA;
            slope = select((tile.z == 0u).xxx, nB, slope);
            break;
        }
    }
    float3 up = normalize(float3(mad(c160.z, slope.x, Z.x), mad(c160.z, slope.y, Z.y), Z.z));
    float3 F1 = cross(up, X);
    float3 F0 = cross(F1, up);

    // ---- the wind, in both frames ----------------------------------------------------------------------------------
    float3 wind[2];
    float  len[2];
    wind_field(place, block, slots, c160.x, clamp64, wrap66, wind[0], wind[1]);
    [unroll] for (uint f = 0u; f < 2u; ++f)
    {
        float3 s  = wind[f] * asfloat(block.buf.Load(block.base + f * 680u + 280u));
        float  l2 = dot(s, s);
        len[f]    = sqrt(l2);
        wind[f]   = s * (0.001f < l2 ? rsqrt(l2) : 0.0f);
    }

    // How much each strength does, all four looked up at once.
    float2 much[2];
    [unroll] for (uint c = 0u; c < 2u; ++c)
    {
        much[c].x = curve.SampleLevel(clamp65, saturate((len[c] - c128.x) * rcp(c128.y - c128.x)), 0.0f).x;
#if GROUND_PUSHED
        much[c].y = curve.SampleLevel(clamp65, saturate((len[c] - c80.x) * rcp(c80.y - c80.x)), 0.0f).y;
#else
        much[c].y = 0.0f;
#endif
    }

    float3 axis[2] = { Z, Z };
#if GROUND_PUSHED
    float3 flutter[2] = { float3(0.0f, 0.0f, 0.0f), float3(0.0f, 0.0f, 0.0f) };
    [branch] if (shakes)
    {
        float  least = 0.01f * colour0.x;
        float3 from0 = float3(c96.z, c112.x, c96.x);
        float3 more  = float3(c96.w, c112.y, c96.y) - from0;
        [unroll] for (uint g = 0u; g < 2u; ++g)
        {
            float3 n0 = shake[2u * g];
            float3 e  = much[g].y * ((shake[2u * g + 1u] - n0) * 2.0f) + (n0 * 2.0f - 1.0f);
            float3 a  = (least * (much[g].y * more + from0)) * e;
            flutter[g] = a.z * Z + (a.x * X + a.y * Y);
        }
    }
#endif
    [branch] if (windOn)
    {
        float  stiff = mul0((c144.w + 1.0f) * weight, rcp(c144.w + weight));
        float3 g236  = asfloat(ground.buf.Load3(ground.base + 236u));
        float  high  = saturate((local.z - asfloat(kind.y)) * rcp(asfloat(kind.z) - asfloat(kind.y)));
        [unroll] for (uint g = 0u; g < 2u; ++g)
        {
            float  amp = lerp(c144.x * swing[g].x, c144.y * swing[g].y, much[g].x) * stiff;
            float3 dir = wind[g];
            [branch] if (gusts)
            {
                float3 s = blast[g];
                float  sn, cs;
                sincos(when[g], sn, cs);
                float  value = lerp(s.x, lerp(s.y, s.z, mad(sn, 0.5f, 0.5f)), mad(cs, 0.5f, 0.5f));
                float  least = mad(g220.x, c128.y - c128.x, c128.x);
                float  part  = mul0(value * saturate((len[g] - least) * rcp(c128.y - least)),
                                    exp2(mul0(mad(g236.x, value, 1.0f), log2(high))));
                dir = unit0(lerp(calm[g], dir, g236.y));
                amp = lerp(g220.w * part, amp, g236.z);
            }
#if GROUND_PUSHED
            amp *= 0.850000024f >= pressed ? 1.0f : 0.0f;
#endif
            axis[g] = mad(amp, dir, Z);
        }
    }

    float3 pos[2];
    [unroll] for (uint h = 0u; h < 2u; ++h)
    {
        pos[h] = mad(along, normalize(axis[h]), off) + root;
#if GROUND_PUSHED
        pos[h] += flutter[h];
#endif
    }

#if GROUND_PUSHED
    float height = asfloat(kind.z) * scale;
    Stalk s;
    s.up     = float3(tilt, tz);
    s.root   = root;
    s.at     = from;
    float3 arm = along * Z + off;
    s.foot   = arm - dot(s.up, arm) * s.up + root;
    s.along  = along;
    s.low    = saturate((height - 0.100000001f) * -4.99999952f + 1.0f);
    s.tall   = saturate(2.85714269f * (height - 0.25f));
    s.weight = colour1.z;
    s.blades = blades;
    s.press  = 0.99000001f * saturate(4.99999952f * (height - 0.100000001f));
    s.give   = max(0.200000003f, min(1.0f, 1.0f - c192.y));
    s.second = asfloat(cb.buf.Load(cb.base + 252u)) != 0.0f;
    [branch] if (1.0f > s.low)
    {
        float2 fallback = localN.xy;
        if (blades)
        {
            // A direction made of the blade's number. (The sines are blown up: every step rounds as the title's.)
            float  g = colour1.y;
            precise float2 a = float2(mad(1298.9801f, g, -7823.30029f * g), mad(78.2330017f, g, -(12.9898005f * g)));
            precise float2 b = mad(a, INV_2PI, -trunc(a * INV_2PI));
            precise float2 c = (b - round(b)) * 6.28318548f;
            precise float2 r = frac(43758.5469f * sin(c));
            fallback = 0.5f - select(r >= 1.0f, 0.99999994f, r);
        }
        RawBuf shapes[2] = { open_raw(t_tables.Load(tabA + 172u)), open_raw(t_tables.Load(tabA + 160u)) };
        pushed(pos, s, kinds, kindAt, shapes, asfloat(ground.buf.Load(ground.base + 148u)), fallback);
    }
    float flatten = (c64.x * pressed) * saturate(colour1.z == 0.0f ? 0.0f : 2.0999999f * colour1.z);
    [branch] if (!gone && flatten != 0.0f)
    {
        float3 dir   = on_ground(press, s.up);
        float  raise = anyWay ? 0.0f : s.low * -0.00999999978f + 0.0299999993f;
        pos[0] = lay(pos[0], s, dir, flatten, raise, pos[0]);
        pos[1] = lay(pos[1], s, dir, flatten, raise, pos[1]);
    }
#endif
    if (gone) pos[0].z = -5001.0f;

    // ---- what the pixels get ---------------------------------------------------------------------------------------
    float3 worldN = normalize(localN.x * F0 + localN.y * F1 + localN.z * up);
    float3 worldT = normalize(localT.x * F0 + localT.y * F1 + localT.z * up);

    float3 lay_ = normalize(float3(tilt + c160.z * slope.xy, tz));
    float  one  = rcp(abs(lay_.x) + abs(lay_.y) + abs(lay_.z));
    float  wrap = saturate(-lay_.z * one);
    float2 oct  = mad(mad(lay_.xy, one, select(lay_.xy >= 0.0f, wrap, -wrap)), 0.5f, 0.5f);
    float3 dye  = mad(tint * tint - 1.0f, colour1.x, 1.0f);

    float  blown = (c160.w * g204.w) * saturate((len[0] - g204.x) * rcp(g204.y - g204.x));
#if GROUND_PUSHED
    [branch] if ((groundFlags & 8u) != 0u)
    {
        float3 fl  = flutter[0];
        float  i   = rsqrt(fl.z * fl.z + (fl.x * fl.x + fl.y * fl.y));
        float  deg = 0.00277777761f * (90.0f - g204.z);
        deg -= trunc(deg);
        float  most = max(0.001f, abs(cos((deg - round(deg)) * 6.28318548f)));
        blown *= saturate(abs(dot(float3(mul0(fl.xy, i), mul0(fl.z, i)), axis[0])) * rcp(most));
    }
#else
    blown = (groundFlags & 8u) != 0u ? 0.0f : blown;
#endif

    float3 b0_ = asfloat(world.buf.Load3(world.base + 64u));
    float3 b1_ = asfloat(world.buf.Load3(world.base + 80u));
    float3 b2_ = asfloat(world.buf.Load3(world.base + 96u));
    float3 b3_ = asfloat(world.buf.Load3(world.base + 112u));
    float3 now    = pos[0].x * w0 + pos[0].y * w1 + pos[0].z * w2 + w3;
    float3 before = pos[1].x * b0_ + pos[1].y * b1_ + pos[1].z * b2_ + b3_;
    float4 clip = now.x * asfloat(camera.buf.Load4(camera.base + 352u)) + now.y * asfloat(camera.buf.Load4(camera.base + 368u))
                + now.z * asfloat(camera.buf.Load4(camera.base + 384u)) + asfloat(camera.buf.Load4(camera.base + 400u));
    float4 clipB = before.x * asfloat(camera.buf.Load4(camera.base + 416u)) + before.y * asfloat(camera.buf.Load4(camera.base + 432u))
                 + before.z * asfloat(camera.buf.Load4(camera.base + 448u)) + asfloat(camera.buf.Load4(camera.base + 464u));
    RawBuf jitter = open_raw(b0.w);
    float2 motion = asfloat(jitter.buf.Load2(jitter.base + 68u));

    // The title rounds these eight to halves. (NVIDIA's driver leaves the round trip out: they stay as they are, at most
    // half a step of a half from it.)
    float4 tc1 = f16tof32(f32tof16(float4(worldN, blown)));
    float4 tc2 = f16tof32(f32tof16(float4(worldT, c160.y * (slope.z - 0.5f))));

    verts[tid].clipDist = pos[0].z < -5000.0f ? -1.0f : 0.0f;
    verts[tid].pos = clip;
    verts[tid].tc0 = uint4(pack_f16x2(dye.x, dye.y), pack_f16x2(dye.z, float((plant >> 16) & 255u) * INV_255),
                           pack_f16x2(oct.x, oct.y), ((nt >> 30) & 1u) != 0u ? 0xbc000000u : 0x3c000000u);
    verts[tid].tc1 = tc1;
    verts[tid].tc2 = tc2;
    verts[tid].tc4 = float2(clipB.x * 0.5f * motion.x, clipB.y * -0.5f * motion.y);
    verts[tid].tc5 = uv;
    verts[tid].tc6 = pos[0];
    verts[tid].tc7 = clipB.w;
}
