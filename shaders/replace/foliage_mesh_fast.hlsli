// The title's foliage mesh programs with everything that is the same for a plant found once a plant, not at each of
// its vertices:
//   - adc5c689b0552cc2 (rigid) and 89a622617919c92a (skinned), the two of the g-buffer, in adc5c689b0552cc3.mesh.hlsl
//     and 89a622617919c92b.mesh.hlsl
//   - ff2afa5e9a460ff0 (skinned, leaves), 9b330a4c15bc3e97 (skinned, bark) and 93b71ecaee341239 (rigid), the cascades'
//
// The wind field, the bend of a beam, the hashes, the skinning and the meshlet list are foliage_mesh_common.hlsli's word
// for word, and that is the console's code.
//
// The title bends a vertex with: the wind at its plant (field, canopy, fade with distance), then every branch from the
// trunk to its own (for each: one curve and two noise samples, a frame of three axes), then its own place on its own
// branch. The wind depends on the plant alone. The g-buffer's programs do all of it twice, for this frame and the one
// before.
//
// Three steps, a barrier between them: a vertex reads its number and its branch's; lane i finds the wind of the group's
// plant i; the vertices bend with the wind of theirs.
//
// What makes the g-buffer's two fast on a GTX 1650 is their size more than their arithmetic. A shader module there has
// about 48 KB for the outputs and the shared memory of all its mesh groups: (floats a vertex + 1) x 128 x 4 bytes, plus
// what is groupshared. The title's 33 floats and 2 KB of wind let two groups in. So:
//   - what no pixel program of the title reads is not stored (uv.zw, prevPos.z, matBranch: 29 floats are left);
//   - a plant's wind is 32 bytes, as halves: with them a group takes 16 KB, and three fit;
//   - both frames are bent in one pass over the branches (bend_both), which reads and hashes them once.
// In the cascades more than eight groups fit whatever they hold; there the plant's wind is kept as it is. Finding each
// branch once a group as well was tried and is slower: it takes much shared memory.
//
// Macros of the wrappers:
//   FOLIAGE_SHADOW   0 g-buffer (two frames, ten outputs), 1 shadow map (this frame; position, uv, colour)
//   FOLIAGE_SKINNED  0, 1
//   FOLIAGE_FLUTTER  1 leaves, 0 bark (the shadow program without a texture)
//   FOLIAGE_*_OFF    the places of the draw's buffers in its table

#ifndef FOLIAGE_SHADOW
#define FOLIAGE_SHADOW 0
#endif
#ifndef FOLIAGE_FLUTTER
#define FOLIAGE_FLUTTER 1
#endif

// The plants of a group: a full pack of meshlets with three vertices or more has 32 at most (128 vertices a group, and
// a pack is a power of two).
#define PLANTS 32u

#include "user_data.hlsli"

#if FOLIAGE_SHADOW
#define A_BONES      64u
#define A_PROP_TYPE  480u
#define A_WIND       544u
#define A_EMIT       640u
#define A_GLOBAL     1024u
#define A_TIME       1152u
#define A_CANOPY     1536u
#define A_VOLUMES    1760u
#define A_LIST       1856u
#define A_PROP_INFO  1888u
#define A_TURB       2272u
#define A_NOISE      2432u
#define A_GRID       2496u
#define A_TERRAIN    3008u
#define A_GLOB_A     3104u
#define A_MED        3136u
#define A_OVER       3360u
#define A_EMIT_TEX   3680u
#define A_GLOB_B     3744u
#define A_ALT        3776u
// (the frame before is never asked for)
#define A_GRID_PREV  A_GRID
#define A_ALT_PREV   A_ALT
#define A_OVER_PREV  A_OVER
#define A_MED_PREV   A_MED
#define A_EMIT_PREV  A_EMIT
#define B_SKIN       32u
#define B_PROP       64u
#define B_CUR_BONES  192u
#define FRAMES       1u
#else
#define A_BONES      160u
#define A_PROP_TYPE  800u
#define A_WIND       896u
#define A_EMIT       1024u
#define A_GLOBAL     1600u
#define A_TIME       1760u
#define A_EMIT_PREV  1984u
#define A_CANOPY     2368u
#define A_VOLUMES    2656u
#define A_LIST       2752u
#define A_PROP_INFO  2848u
#define A_MED_PREV   3104u
#define A_TURB       3456u
#define A_NOISE      3840u
#define A_GRID       3936u
#define A_ALT_PREV   4000u
#define A_GRID_PREV  4320u
#define A_TERRAIN    4704u
#define A_GLOB_A     4896u
#define A_MED        4960u
#define A_OVER       5312u
#define A_OVER_PREV  5632u
#define A_EMIT_TEX   5792u
#define A_GLOB_B     5856u
#define A_ALT        5888u
#define B_SKIN       32u
#define B_PREV_INST  64u
#define B_PROP       96u
#define B_PREV_BONES 128u
#define B_CUR_BONES  256u
#define FRAMES       2u
#endif

struct MeshVert
{
    float4 pos       : SV_Position;
#if FOLIAGE_SHADOW
    float2 uv        : TEXCOORD0;
    float4 color     : COLOR0;
#else
    float4 uv        : TEXCOORD0;
    float3 worldN    : TEXCOORD1;
    float  instAlpha : COLOR3;
    float3 viewPos   : TEXCOORD11;
    float3 worldT    : TEXCOORD2;
    float3 worldB    : TEXCOORD3;
    float3 worldPos  : TEXCOORD4;
    nointerpolation uint matBranch : TEXCOORD5;
    float4 color1    : COLOR1;
    float4 prevPos   : TEXCOORD6;
#endif
};

ByteAddressBuffer t_tables : register(t252, space1);
ByteAddressBuffer t_shifts : register(t253, space1);
ByteAddressBuffer vb       : register(t3,   space1);
SamplerState      s_static : register(s0,   space0);

static const uint TITLE_VIEW_LIMIT = 606782u;
static const uint HEAP_VIEW_SLOT   = 606783u;
static const uint NULL_VIEW_SLOT   = 999999u;
static const uint SHIFT_MAX_SLOT   = 2097151u;
static const uint RAW_MAX_OFFSET   = 2147483584u;

static const float INV_255    = 0.00392156886f;
static const float INV_127    = 0.00787401572f;
static const float INV_32767  = 3.05185094e-05f;
static const float INV_2PI    = 0.159154937f;
static const float INV_2_24   = 5.96046448e-08f;
static const float INV_2_23   = 1.1920929e-07f;

// Cantilever beam polynomial LUT (8 bending profiles x 4 coefficients):
//   disp(s)  = c2 * s^2 + c4 * s^4
//   slope(s) = (d1 * s + d3 * s^3) / branchLen
static const float kBendC2[8] = {
    0.22187499701976776f, 0.3325999975204468f,  0.3745709955692291f, 0.36481600999832153f,
    0.30000001192092896f, 0.2199999988079071f,  0.11999999731779099f, 0.0f
};
static const float kBendC4[8] = {
    0.7540289759635925f,  0.39892399311065674f, 0.12942799925804138f, 0.024576999247074127f,
    0.0f,                -0.009999999776482582f, -0.019999999552965164f, 0.0f
};
static const float kBendD1[8] = {
    0.4437499940395355f,  0.6651999950408936f,  0.7491419911384583f, 0.7296320199966431f,
    0.6000000238418579f,  0.4399999976158142f,  0.23999999463558197f, 0.0f
};
static const float kBendD3[8] = {
    3.01611590385437f,    1.595695972442627f,   0.5177119970321655f, 0.09830799698829651f,
    0.0f,                -0.03999999910593033f,  0.07999999821186066f, 0.0f
};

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

uint table_slot(uint tab, uint off)
{
    return t_tables.Load(((tab + off) >> 5) << 2);
}

RawBuf open_raw(uint tab, uint off)
{
    int slot = asint(table_slot(tab, off));
    uint idx = (slot < 0) ? HEAP_VIEW_SLOT : asuint(slot);
    uint sh  = (slot < 0) ? (asuint(slot) << 4)
                          : t_shifts.Load(min(asuint(slot), SHIFT_MAX_SLOT) << 2);
    RawBuf r;
    r.buf  = ResourceDescriptorHeap[idx];
    r.base = sh;
    return r;
}

RawBuf open_cbv(uint tab, uint off)
{
    int slot = asint(table_slot(tab, off));
    uint idx = (slot < 0) ? HEAP_VIEW_SLOT : asuint(slot);
    uint sh  = (slot < 0) ? (asuint(slot) << 4) : 0u;
    RawBuf r;
    r.buf  = ResourceDescriptorHeap[idx];
    r.base = sh;
    return r;
}

uint vb_addr(uint desc, uint idx)
{
    return ((desc >> 3) & 60u) * idx + ((desc >> 7) & 33554428u);
}

float3 decode_oct(float2 e)
{
    float z = 1.0f - abs(e.x) - abs(e.y);
    float t = saturate(-z);
    float2 xy = e + select(e >= 0.0f, -t, t);
    return normalize(float3(xy, z));
}

// 24-bit 2D hash used for per-branch wind phase & direction
uint2 pcg2d_24(uint seed)
{
    const uint M = 16777215u;
    const uint K = 12616645u;
    const uint C = 1013904223u;
    uint a = (seed & M) * K + C;
    uint b = (a & M) * K + C;
    a += (b & M) * K;
    b += (a & M) * K;
    a ^= (a >> 12);
    b ^= (b >> 12);
    a += (b & M) * K;
    b += (a & M) * K;
    a = (a ^ (a >> 12)) & M;
    b = (b ^ (b >> 12)) & M;
    return uint2(a, b);
}

// 24-bit 3D Feistel hash used for tree-level & leaf-flutter randomization
uint3 pcg3d_24_feistel(uint3 v)
{
    const uint M = 16777215u;
    v.x += (v.y & M) * (v.z & M);
    v.y += (v.x & M) * (v.z & M);
    v.z += (v.x & M) * (v.y & M);
    v ^= (v >> 12);
    v.x += (v.y & M) * (v.z & M);
    v.y += (v.x & M) * (v.z & M);
    v.z += (v.x & M) * (v.y & M);
    return v & M;
}

uint3 pcg3d_24(uint3 s)
{
    const uint M = 16777215u;
    const uint K = 12616645u;
    const uint C = 1013904223u;
    uint3 v = (s & M) * K + C;
    return pcg3d_24_feistel(v);
}

uint3 pcg3d_tree_seed(uint instSeed)
{
    const uint M = 16777215u;
    const uint K = 12616645u;
    const uint C = 1013904223u;
    uint a0 = (instSeed & M) * K + C;
    uint a1 = (a0 & M) * K + 1289706101u;
    uint3 v;
    v.x = a0;
    v.y = (a0 & M) * K + C;
    v.z = (a1 & M) * K + C;
    return pcg3d_24_feistel(v);
}

// Compute cantilever beam bend offset (and optionally update deformed basis frame)
float3 eval_cantilever_disp(
    float3 u,
    float3 v,
    float3 ax,
    float  s,
    uint   prof,
    float  branchLen,
    float  fU,
    float  fV,
    out float slU_out,
    out float slV_out)
{
    float s2 = s * s;
    float s4 = s2 * s2;
    float dispPoly  = mad(kBendC4[prof], s4, kBendC2[prof] * s2);
    float slopePoly = mad(kBendD3[prof], s2, kBendD1[prof]) * s / max(1e-4f, branchLen);

    float dU  = dispPoly * fU;
    float dV  = dispPoly * fV;
    float slU = slopePoly * fU;
    float slV = slopePoly * fV;
    slU_out = slU;
    slV_out = slV;

    float lenU2   = mad(slU, slU, 1.0f);
    float invLenU = rsqrt(lenU2);
    float shU     = (abs(slU) > 0.001f) ? ((dU / slU) * (sqrt(lenU2) - 1.0f)) : 0.0f;
    float3 dispU  = (dU * u - shU * ax) * invLenU;

    float lenV2   = mad(slV, slV, 1.0f);
    float invLenV = rsqrt(lenV2);
    float shV     = (abs(slV) > 0.001f) ? ((dV / slV) * (sqrt(lenV2) - 1.0f)) : 0.0f;
    float3 dispV  = (dV * v - shV * ax) * invLenV;

    return dispU + dispV;
}

// Sample the 5-stage world wind field at `samplePos` (relative to camWorldOffset)
float3 eval_wind_field(
    float3 samplePos,
    bool   usePrevWind,
    uint   tabA,
    RawBuf windBuf,
    RawBuf volBuf,
    SamplerState samp64,
    SamplerState samp66,
    float  cbC_64_z,
    uint   propModeBit,
    bool   propWindNonZero)
{
    uint wbBase = windBuf.base + (usePrevWind ? 680u : 0u);

    float wbScale    = asfloat(windBuf.buf.Load(wbBase + 92u)) * cbC_64_z;
    uint  windFlags  = windBuf.buf.Load(wbBase + 140u);
    bool  useAltGrid = ((windFlags >> 2) & 1u) != 0u;
    bool  useTurb    = ((windFlags >> 1) & 1u) != 0u;
    bool  forceOv    = (propModeBit == 1u) && propWindNonZero;

    float3 w = float3(0.0f, 0.0f, 0.0f);
    float  ovBlend  = 0.0f;
    float  coverage = 0.0f;

    // Stage 1: Primary or Alt local 3D wind grid
    if (!forceOv)
    {
        if (!useAltGrid)
        {
            float3 gOrig = asfloat(windBuf.buf.Load3(wbBase + 296u));
            float3 gInv  = asfloat(windBuf.buf.Load3(wbBase + 332u));
            float  gS    = asfloat(windBuf.buf.Load(wbBase + 348u));
            float3 uvw   = (samplePos - gOrig) * gInv * gS;
            float3 d     = abs(uvw - 0.5f);
            if (d.x <= 0.5f && d.y <= 0.5f && d.z <= 0.5f)
            {
                coverage = saturate(-5.0f * (max(max(d.x, d.y), d.z) - 0.5f));
                Texture3D<float4> gridTex = ResourceDescriptorHeap[table_slot(tabA, usePrevWind ? A_GRID_PREV : A_GRID)];
                w = gridTex.SampleLevel(samp64, uvw, 0.0f).xyz;
                if (useTurb && (wbScale > 0.0f))
                {
                    Texture3D<float4> turbTex = ResourceDescriptorHeap[table_slot(tabA, A_TURB)];
                    float dens = turbTex.SampleLevel(samp64, uvw, 0.0f).x;
                    float p96  = asfloat(windBuf.buf.Load(wbBase + 96u));
                    float p372 = asfloat(windBuf.buf.Load(wbBase + 372u));
                    float k    = clamp((2.0f - p96) - length(w) / p372, 0.001f, 1.0f);
                    ovBlend    = saturate((1.0f - exp2(log2(1.0f - dens) / k)) * wbScale);
                }
            }
        }
        else
        {
            float3 gOrig = asfloat(windBuf.buf.Load3(wbBase + 488u));
            float3 gInv  = asfloat(windBuf.buf.Load3(wbBase + 524u));
            float  gS    = asfloat(windBuf.buf.Load(wbBase + 540u));
            float3 uvw   = (samplePos - gOrig) * gInv * gS;
            float3 d     = abs(uvw - 0.5f);
            if (d.x <= 0.5f && d.y <= 0.5f && d.z <= 0.5f)
            {
                coverage = saturate(-10.0f * (max(max(d.x, d.y), d.z) - 0.5f));
                Texture3D<float4> altTex = ResourceDescriptorHeap[table_slot(tabA, usePrevWind ? A_ALT_PREV : A_ALT)];
                float4 s = altTex.SampleLevel(samp64, uvw, 0.0f);
                w = s.xyz;
                ovBlend = saturate(s.w * wbScale);
            }
        }
    }

    // Stage 2: High-detail overlay 3D wind grid
    if ((ovBlend > 0.0f) || forceOv)
    {
        float  ovScale = asfloat(windBuf.buf.Load(wbBase + 292u));
        float3 ovOrig  = asfloat(windBuf.buf.Load3(wbBase + 584u));
        float3 ovInv   = asfloat(windBuf.buf.Load3(wbBase + 620u));
        float  ovS     = asfloat(windBuf.buf.Load(wbBase + 636u));
        float3 ovUvw   = (samplePos - ovOrig) * ovInv * ovS;
        Texture3D<float4> ovTex = ResourceDescriptorHeap[table_slot(tabA, usePrevWind ? A_OVER_PREV : A_OVER)];
        float3 wOv = ovTex.SampleLevel(samp64, ovUvw, 0.0f).xyz * ovScale;
        w = forceOv ? wOv : lerp(w, wOv, ovBlend);
        coverage = 1.0f;
    }

    // Stage 3: Medium-range 3D wind fallback
    if ((coverage < 1.0f) && !forceOv)
    {
        float3 mOrig = asfloat(windBuf.buf.Load3(wbBase + 392u));
        float3 mInv  = asfloat(windBuf.buf.Load3(wbBase + 428u));
        float  mS    = asfloat(windBuf.buf.Load(wbBase + 444u));
        float3 mUvw  = (samplePos - mOrig) * mS * mInv;
        float3 d     = abs(mUvw - 0.5f);
        if (d.x <= 0.5f && d.y <= 0.5f && d.z <= 0.5f)
        {
            Texture3D<float4> medTex = ResourceDescriptorHeap[table_slot(tabA, usePrevWind ? A_MED_PREV : A_MED)];
            float3 wMed     = medTex.SampleLevel(samp64, mUvw, 0.0f).xyz;
            float4 baseWind = asfloat(windBuf.buf.Load4(wbBase + 160u));
            float2 hMinMax  = asfloat(windBuf.buf.Load2(wbBase + 176u));
            float  medMix   = asfloat(windBuf.buf.Load(wbBase + 288u));
            float3 baseVec  = baseWind.xyz * lerp(hMinMax.x, hMinMax.y, saturate(baseWind.w * samplePos.z));
            float3 wMedAdj  = baseVec + medMix * (wMed - baseVec);
            w        = lerp(wMedAdj, w, coverage);
            coverage = saturate(-10.0f * (max(max(d.x, d.y), d.z) - 0.5f));
        }
    }

    // Stages 4 & 5: Global 2D gusts, terrain deflection, and local wind volumes
    if ((ovBlend == 0.0f) && !forceOv)
    {
        // Stage 4: Global 2D gust emitters
        if ((coverage < 1.0f) || !useAltGrid)
        {
            float4 g0 = asfloat(windBuf.buf.Load4(wbBase + 184u));
            float4 g1 = asfloat(windBuf.buf.Load4(wbBase + 200u));
            float2 ampYZ = asfloat(windBuf.buf.Load2(wbBase + 216u));
            uint   numEmitters = windBuf.buf.Load(wbBase + 284u);

            float2 uvB = (samplePos.xy - g1.xy) * g1.z;
            Texture2D<float4> globTexB = ResourceDescriptorHeap[table_slot(tabA, A_GLOB_B)];
            float3 gustAmp = globTexB.SampleLevel(samp66, uvB, 0.0f).xyz * float3(g1.w, ampYZ.x, ampYZ.y);

            if (numEmitters != 0u)
            {
                float2 uvA = (samplePos.xy - g0.xy) * g0.z;
                Texture2D<float4> globTexA = ResourceDescriptorHeap[table_slot(tabA, A_GLOB_A)];
                float3 disp = globTexA.SampleLevel(samp66, uvA, 0.0f).xyz;
                float2 dispOff = mad(disp.xy, 2.0f, -1.0f) * g0.w;

                // Loop-invariant normalized displacement * global amplitude (hoisted out of loop)
                float  d2 = dot(disp, disp);
                float3 scaledDisp = (d2 > 0.001f) ? (gustAmp * (disp * rsqrt(d2))) : float3(0.0f, 0.0f, 0.0f);

                RawBuf emBuf = open_raw(tabA, usePrevWind ? A_EMIT_PREV : A_EMIT);
                Texture2D<float4> emTex = ResourceDescriptorHeap[table_slot(tabA, A_EMIT_TEX)];

                float3 maxGust   = float3(0.0f, 0.0f, 0.0f);
                float3 maxAbsDir = float3(0.0f, 0.0f, 0.0f);
                uint emCount = min(numEmitters, 256u);

                [loop]
                for (uint i = 0u; i < emCount; ++i)
                {
                    uint eOff = i * 60u;
                    float4 e0 = asfloat(emBuf.buf.Load4(safe_addr(emBuf.base, eOff)));
                    float4 e1 = asfloat(emBuf.buf.Load4(safe_addr(emBuf.base, eOff + 16u)));
                    float4 e2 = asfloat(emBuf.buf.Load4(safe_addr(emBuf.base, eOff + 32u)));
                    float2 e3 = asfloat(emBuf.buf.Load2(safe_addr(emBuf.base, eOff + 52u)));

                    float3 rel = float3(samplePos.xy - e0.xy + dispOff, samplePos.z - e0.z);
                    float  u_u = dot(e2.yzw, rel);
                    float  u_v = -dot(float3(e0.w, e1.x, e1.y), rel);
                    float3 gs  = emTex.SampleLevel(samp66, float2(u_u, u_v) * e3.x, 0.0f).xyz;

                    maxGust = max(maxGust, (e3.y * scaledDisp) * gs);
                    float3 emDir = float3(e1.z, e1.w, e2.x);
                    maxAbsDir = select(abs(emDir) > abs(maxAbsDir), emDir, maxAbsDir);
                }

                w += (maxGust.x + maxGust.y + maxGust.z) * maxAbsDir;
            }
        }

        // Stage 5: Terrain normal deflection + local wind volumes
        if (coverage < 1.0f)
        {
            Texture2D<float4> terrainTex = ResourceDescriptorHeap[table_slot(tabA, A_TERRAIN)];
            uint tw, th;
            terrainTex.GetDimensions(tw, th);

            float3 tOrig  = asfloat(windBuf.buf.Load3(wbBase + 236u));
            float4 tScale = asfloat(windBuf.buf.Load4(wbBase + 256u));
            float2 tCell  = asfloat(windBuf.buf.Load2(wbBase + 272u));
            float2 uvT    = float2((samplePos.x - tOrig.x) * tScale.y,
                                   mad(-(samplePos.y - tOrig.y), tScale.z, 1.0f));
            float4 g = terrainTex.GatherRed(s_static, uvT);
            float2 f = frac(mad(float2(tw, th), uvT, -0.5f));

            float hTop  = lerp(g.w, g.z, f.x);
            float hBot  = lerp(g.x, g.y, f.x);
            float terrZ = mad(tScale.x, lerp(hTop, hBot, f.y), tOrig.z);

            float dHdY = lerp(g.x - g.w, g.y - g.z, f.x) * tCell.y;
            float dHdX = lerp(g.z - g.w, g.y - g.x, f.y) * tCell.y;
            float cY2  = 2.0f * tCell.x;
            float cX2  = 2.0f * tScale.w;
            float3 terrN = normalize(float3(cY2 * dHdX, -cX2 * dHdY, -(cY2 * cX2)));

            float4 bw      = asfloat(windBuf.buf.Load4(wbBase + 160u));
            float2 hMM     = asfloat(windBuf.buf.Load2(wbBase + 176u));
            float3 ambWind = bw.xyz * lerp(hMM.x, hMM.y, saturate(bw.w * samplePos.z));

            uint numVols  = windBuf.buf.Load(wbBase + 0u);
            uint volStart = usePrevWind ? numVols : 0u;
            uint volEnd   = usePrevWind ? (numVols << 1) : numVols;
            float3 volWind = float3(0.0f, 0.0f, 0.0f);

            if (volStart < volEnd)
            {
                float hAbove = samplePos.z - terrZ;
                uint volSteps = min(volEnd - volStart, 256u);

                [loop]
                for (uint k = 0u; k < volSteps; ++k)
                {
                    uint vOff = (volStart + k) * 144u;
                    float3 vOrig    = asfloat(volBuf.buf.Load3(safe_addr(volBuf.base, vOff)));
                    float2 vInvXY   = asfloat(volBuf.buf.Load2(safe_addr(volBuf.base, vOff + 24u)));
                    float4 vScl     = asfloat(volBuf.buf.Load4(safe_addr(volBuf.base, vOff + 36u)));
                    float3 vRange   = asfloat(volBuf.buf.Load3(safe_addr(volBuf.base, vOff + 52u)));
                    float3 vTexMin  = asfloat(volBuf.buf.Load3(safe_addr(volBuf.base, vOff + 64u)));
                    float3 vTexInv  = asfloat(volBuf.buf.Load3(safe_addr(volBuf.base, vOff + 80u)));
                    float3 vOutMin  = asfloat(volBuf.buf.Load3(safe_addr(volBuf.base, vOff + 96u)));
                    float3 vOutRng  = asfloat(volBuf.buf.Load3(safe_addr(volBuf.base, vOff + 112u)));
                    uint4  vHdr     = volBuf.buf.Load4(safe_addr(volBuf.base, vOff + 128u));

                    float  vWeight  = asfloat(vHdr.x);
                    float  vMipScl  = asfloat(vHdr.y);
                    uint   normMode = vHdr.z;
                    uint   vTexSlot = vHdr.w & 0x07ffffffu;

                    float3 rel = samplePos - vOrig;
                    float2 vUV = float2(rel.x * vInvXY.x, mad(-rel.y, vInvXY.y, 1.0f));
                    Texture2D<float4> vTex = ResourceDescriptorHeap[vTexSlot];
                    float3 vRaw = vTex.SampleLevel(samp64, vUV, rel.z * vMipScl).xyz;
                    float3 vDir = mad(saturate((vRaw - vTexMin) * vTexInv), vOutRng, vOutMin);

                    if (normMode == 1u)
                    {
                        float l2 = dot(vDir.xy, vDir.xy);
                        vDir.xy = (l2 > 1e-4f) ? (vDir.xy * rsqrt(l2)) : float2(0.0f, 0.0f);
                    }
                    else if (normMode == 2u)
                    {
                        float l2 = dot(vDir, vDir);
                        vDir = (l2 > 1e-4f) ? (vDir * rsqrt(l2)) : float3(0.0f, 0.0f, 0.0f);
                    }

                    float tTop = saturate((hAbove - vRange.y) * vRange.z);
                    float tBot = saturate((vScl.w - hAbove) * vRange.x);
                    float wAct = (tTop < 1.0f) ? vWeight : 0.0f;
                    float xyS  = (tTop > 0.0f) ? (vScl.y * tTop) : (vScl.x * tBot);
                    float zV   = (vScl.z * vDir.z) * (1.0f - max(tTop, tBot));
                    volWind += wAct * float3(xyS * vDir.xy, zV);
                }
            }

            float3 rawW = ambWind + volWind;
            float3 proj = rawW - dot(rawW, terrN) * terrN;
            float  p2   = dot(proj, proj);
            float3 defl = (p2 > 0.001f) ? (proj * (rsqrt(p2) * length(rawW))) : float3(0.0f, 0.0f, 0.0f);

            float3 tBlend   = asfloat(windBuf.buf.Load3(wbBase + 224u));
            float  tFactor  = tBlend.z * saturate((tBlend.x + (terrZ - samplePos.z)) * tBlend.y);
            float3 terrWind = lerp(rawW, defl, tFactor);
            w = lerp(terrWind, w, coverage);
        }
    }

    return w;
}

#if FOLIAGE_SKINNED
void blend_bone_matrix(
    RawBuf boneBuf,
    uint   boneBase,
    uint4  bi,
    float4 bw,
    out float4 r0,
    out float4 r1,
    out float4 r2)
{
    uint b0 = (boneBase + bi.x) * 48u;
    r0 = asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b0)))       * bw.x;
    r1 = asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b0 + 16u))) * bw.x;
    r2 = asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b0 + 32u))) * bw.x;

    if (bw.y != 0.0f)
    {
        uint b1 = (boneBase + bi.y) * 48u;
        r0 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b1))),       bw.y, r0);
        r1 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b1 + 16u))), bw.y, r1);
        r2 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b1 + 32u))), bw.y, r2);

        if (bw.z != 0.0f)
        {
            uint b2 = (boneBase + bi.z) * 48u;
            r0 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b2))),       bw.z, r0);
            r1 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b2 + 16u))), bw.z, r1);
            r2 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b2 + 32u))), bw.z, r2);

            if (bw.w != 0.0f)
            {
                uint b3 = (boneBase + bi.w) * 48u;
                r0 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b3))),       bw.w, r0);
                r1 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b3 + 16u))), bw.w, r1);
                r2 = mad(asfloat(boneBuf.buf.Load4(safe_addr(boneBuf.base, b3 + 32u))), bw.w, r2);
            }
        }
    }
}
#endif

// TENSOR: the four below are the title's steps as they stood in main, functions so that the wind of a whole plant
// (plant_wind) takes the same ones as its vertices.

// The instance slot and the meshlet that the group's meshlet number meshletSlot draws, from the draw's list where it
// has one; totalPacked: the meshlets the draw has in packs.
void resolve_meshlet(
    uint tabA,
    uint packedCmd,
    uint packShift,
    uint meshletCount,
    uint meshletSlot,
    out uint instSlot,
    out uint subMeshlet,
    out uint totalPacked)
{
    totalPacked = 0u;

#if !FOLIAGE_SKINNED
    int indirectEntry = -1;
    if ((packedCmd & 0x10000000u) != 0u)
    {
        uint typedSlot = 0u;
        uint typedIdx  = 0u;
        bool validTyped = true;

        if ((packedCmd & 0x08000000u) != 0u)
        {
            RawBuf listBuf = open_raw(tabA, A_LIST);
            uint listWord  = listBuf.buf.Load(safe_addr(listBuf.base, (packedCmd << 2) & 0x1ffffffcu));
            uint clampSlot = meshletSlot;
            if (packShift != 0u)
            {
                totalPacked = listWord >> 15;
                clampSlot   = min(totalPacked - 1u, meshletSlot);
            }
            uint baseIdx = listWord & 32767u;
            if (baseIdx == 32767u)
            {
                validTyped = false;
            }
            else
            {
                RawBuf globalCfg = open_raw(tabA, A_GLOBAL);
                typedSlot = globalCfg.buf.Load(globalCfg.base + 2040u) & 0x07ffffffu;
                typedIdx  = (baseIdx << 4) + clampSlot;
            }
        }
        else
        {
            typedSlot = packedCmd & 1023u;
            typedIdx  = ((packedCmd >> 6) & 0x1ffff0u) + meshletSlot;
        }

        if (validTyped)
        {
            Buffer<float4> typedBuf = ResourceDescriptorHeap[typedSlot];
            indirectEntry = asint(typedBuf.Load(min(typedIdx, 134217727u)).x);
        }
    }

    bool listed    = (indirectEntry >= 0);
    uint plainInst = meshletSlot / max(meshletCount, 1u);
    subMeshlet = listed ? (asuint(indirectEntry) & 65535u) : (meshletSlot - plainInst * meshletCount);
    instSlot   = listed ? (asuint(indirectEntry) >> 16) : plainInst;
#else
    instSlot   = meshletSlot / meshletCount;
    subMeshlet = meshletSlot % meshletCount;
    if (((packedCmd & 0x08000000u) != 0u) && (packShift != 0u))
    {
        RawBuf listBuf = open_raw(tabA, A_LIST);
        uint listWord  = listBuf.buf.Load(safe_addr(listBuf.base, (packedCmd << 2) & 0x1ffffffcu));
        totalPacked = listWord >> 15;
    }
#endif
}

// An instance's place (the last column of its rows) from the camera's, both split into cells of 32 units.
float3 instance_pos(float4 r0, float4 r1, float4 r2, float3 camOrigin, float2 camSector)
{
    float2 sec = trunc(float2(r0.w, r1.w) * 0.03125f);
    return float3(
        mad(32.0f, sec.x - camSector.x, mad(-32.0f, sec.x, r0.w - camOrigin.x)),
        mad(32.0f, sec.y - camSector.y, mad(-32.0f, sec.y, r1.w - camOrigin.y)),
        r2.w - camOrigin.z
    );
}

// Whether an instance takes no wind: its prop, the instance itself (a byte of its last dword) or its prop's type
// says so.
bool wind_off(RawBuf propTypeBuf, uint ptBase, uint useInstSeed, bool propWindNonZero, uint cExtra)
{
    float instWindFactor = float((cExtra >> 16) & 255u) * INV_255;
    bool  off            = (useInstSeed != 0u) ? (propWindNonZero || (instWindFactor != 0.0f)) : propWindNonZero;
    if (!off)
    {
        uint ptFlag = propTypeBuf.buf.Load(safe_addr(propTypeBuf.base, ptBase + 72u));
        off = ((ptFlag & 1u) != 0u);
    }
    return off;
}

// What reaches a plant at fPos of the wind: shelter, less under a canopy, and windFade, 1 near the camera and 0
// where only the trunk's bend is left.
void canopy_and_fade(
    float3 fPos,
    float3 camWorldOff,
    RawBuf canopyBuf,
    float2 canopyOrig,
    float  windFadeDist,
    float  propFadeInvRange,
    float3 camDistOrig,
    Texture1D<float4> windCurve1D,
    SamplerState samp65,
    out float shelter,
    out float windFade)
{
    float2 canopyTile = (fPos.xy - camWorldOff.xy - canopyOrig) * 1.953125e-03f;
    float  canopyMask = 0.0f;
    if (canopyTile.x >= 0.0f && canopyTile.y >= 0.0f && canopyTile.x < 2.0f && canopyTile.y < 2.0f)
    {
        uint tx = uint(canopyTile.x);
        uint ty = uint(canopyTile.y);
        uint tileSlot = canopyBuf.buf.Load(safe_addr(canopyBuf.base, 8u + (((ty << 1) + tx) << 2))) & 0x07ffffffu;
        Texture2D<float4> tileTex = ResourceDescriptorHeap[NonUniformResourceIndex(tileSlot)];
        float2 tuv = float2(frac(canopyTile.x), 1.0f - frac(canopyTile.y));
        canopyMask = tileTex.SampleLevel(samp65, tuv, 0.0f).y;
    }
    shelter = 1.0f - canopyMask;

    windFade = 1.0f;
    if (windFadeDist > 0.0f)
    {
        float camDist = length(fPos - camDistOrig);
        float fadeT   = saturate(mad(-(camDist - windFadeDist), propFadeInvRange, 1.0f));
        windFade = 1.0f - windCurve1D.SampleLevel(samp65, fadeT, 0.0f).z;
    }
}

// The wind at one plant in one frame, all that its branches and vertices ask of it.
struct PlantFrame
{
    float3 dir;        // the wind's direction in the prop's space, 0 in calm air
    float  speed;
    float  shelter;    // 1 in the open, less under a canopy
    float  fade;       // 1 near the camera, 0 where only the trunk's bend is left
    float  flutter;    // how much of the leaves' second noise
    float2 trunk;      // the wind's pull and the sway of the trunk's bend, along its two axes
};

struct Plant
{
    uint       meta;       // instance number, alpha
    uint       state;      // PLANT_CULLED, PLANT_WIND
    uint3      seed;
    PlantFrame at[FRAMES]; // this frame, the one before
};

#define PLANT_CULLED 1u
#define PLANT_WIND   2u

// One branch in one frame: what the branches before it move it by, its two axes bent by them (the third is their
// cross product), and the wind's pull and its sway along the two.
struct BranchFrame
{
    float3 delta;
    float3 u;
    float3 v;
    float2 pull;
};

#if !FOLIAGE_SHADOW
// A plant's wind for both frames in 32 bytes (pack_plant).
struct PlantWords { uint w[4 * FRAMES]; };
groupshared PlantWords gs_plant[PLANTS];
#else
groupshared uint2  gs_meshCounts;
groupshared Plant  gs_plant[PLANTS];
#endif

float3 to_prop(float3 w, float3 r0, float3 r1, float3 r2, float3 invRS)
{
    return float3(dot(r0, w), dot(r1, w), dot(r2, w)) * invRS;
}

// The plant of instance slot instSlot: its wind sampled where the title samples it for each vertex (0.8 of the trunk
// with each frame's own field; the trunk's end, always this frame's field, where the wind has begun to fade).
Plant find_plant(uint instSlot, uint tabA, uint tabB, uint tabC, RawBuf propBuf)
{
    Plant p = (Plant)0;

    RawBuf instMetaBuf = open_raw(tabB, FOLIAGE_INST_META_OFF);
    p.meta             = instMetaBuf.buf.Load(safe_addr(instMetaBuf.base, instSlot * 4u));
    uint   instId      = p.meta & 65535u;
    RawBuf cullMaskBuf = open_raw(tabB, FOLIAGE_CULL_MASK_OFF);
    uint   cullWord    = cullMaskBuf.buf.Load(cullMaskBuf.base + ((instId >> 5) << 2));
    if ((cullWord & (1u << (instId & 31u))) != 0u)
    {
        p.state = PLANT_CULLED;
        return p;
    }

    uint   instByteOff = instId << 6;
    RawBuf curInstBuf  = open_raw(tabB, FOLIAGE_CUR_INST_OFF);
    uint   cExtra      = curInstBuf.buf.Load(min(curInstBuf.base + instByteOff + 60u, RAW_MAX_OFFSET));

    uint   useInstSeed     = propBuf.buf.Load(propBuf.base + 36u);
    bool   propWindNonZero = (asfloat(propBuf.buf.Load(propBuf.base)) != 0.0f);
    uint   propId          = propBuf.buf.Load(propBuf.base + 20u);
    RawBuf propInfoBuf     = open_raw(tabA, A_PROP_INFO);
    uint   propTypeIdx     = propInfoBuf.buf.Load(safe_addr(propInfoBuf.base, propId * 48u + 36u)) & 65535u;
    RawBuf propTypeBuf     = open_raw(tabA, A_PROP_TYPE);
    uint   ptBase          = propTypeIdx * 76u;
    if (wind_off(propTypeBuf, ptBase, useInstSeed, propWindNonZero, cExtra))
        return p;
    p.state = PLANT_WIND;

    // The plant's place and its axes, this frame's and the one before.
    RawBuf camCb       = open_cbv(tabB, FOLIAGE_CAM_CBV_OFF);
    uint4  camGridRaw  = camCb.buf.Load4(camCb.base + 208u);
    float3 camOrigin   = asfloat(camGridRaw.xyz);
    float2 camSector   = float2(float(int(camGridRaw.w << 16) >> 16), float(int(camGridRaw.w) >> 16));
    float3 camWorldOff = asfloat(camCb.buf.Load3(camCb.base + 192u));

    float4 rows[FRAMES * 3u];
    float3 place[FRAMES];
    rows[0]  = asfloat(curInstBuf.buf.Load4(min(curInstBuf.base + instByteOff,       RAW_MAX_OFFSET)));
    rows[1]  = asfloat(curInstBuf.buf.Load4(min(curInstBuf.base + instByteOff + 16u, RAW_MAX_OFFSET)));
    rows[2]  = asfloat(curInstBuf.buf.Load4(min(curInstBuf.base + instByteOff + 32u, RAW_MAX_OFFSET)));
    place[0] = instance_pos(rows[0], rows[1], rows[2], camOrigin, camSector);
#if !FOLIAGE_SHADOW
    RawBuf prevInstBuf = open_raw(tabB, B_PREV_INST);
    rows[3]  = asfloat(prevInstBuf.buf.Load4(min(prevInstBuf.base + instByteOff,       RAW_MAX_OFFSET)));
    rows[4]  = asfloat(prevInstBuf.buf.Load4(min(prevInstBuf.base + instByteOff + 16u, RAW_MAX_OFFSET)));
    rows[5]  = asfloat(prevInstBuf.buf.Load4(min(prevInstBuf.base + instByteOff + 32u, RAW_MAX_OFFSET)));
    place[1] = instance_pos(rows[3], rows[4], rows[5], camOrigin, camSector);
    bool samePos  = (place[1].x == place[0].x) && (place[1].y == place[0].y) && (place[1].z == place[0].z);
    bool samePose = samePos && (rows[5].x == rows[2].x) && (rows[5].y == rows[2].y) && (rows[5].z == rows[2].z);
#endif

    // The plant's seed.
    uint instSeed;
    if (useInstSeed != 0u)
    {
        instSeed = asuint(float(cExtra >> 24) * INV_255);
    }
    else
    {
        uint2 pf = propBuf.buf.Load2(propBuf.base + 40u);
        if ((pf.x & 1u) == 1u)
        {
            instSeed = pf.y;
        }
        else
        {
            uint hx = asuint(int(rows[0].w * 10.0f)) * 0x915f77f5u;
            uint hy = asuint(int(rows[1].w * 10.0f)) * 0x915f77f5u + 1013904223u;
            uint hz = asuint(int(rows[2].w * 10.0f)) * 0x915f77f5u + 1013904223u;
            uint ha = hy * hz + hx + 1013904223u;
            uint hb = ha * hz + hy;
            uint hc = ha * hb + hz;
            instSeed = (ha ^ (ha >> 16)) + (hb ^ (hb >> 16)) * (hc ^ (hc >> 16));
        }
    }
    p.seed = pcg3d_tree_seed(instSeed);
    float2 treeVf   = float2(p.seed.xy);
    uint   seedZ    = asuint(float(p.seed.z) * INV_2_24);

    SamplerState samp64 = SamplerDescriptorHeap[64];
    SamplerState samp65 = SamplerDescriptorHeap[65];
    SamplerState samp66 = SamplerDescriptorHeap[66];
    SamplerState samp67 = SamplerDescriptorHeap[67];

    // The canopy over it, and how far its wind has faded with the distance.
    RawBuf globalCfg        = open_raw(tabA, A_GLOBAL);
    float  propFadeStart    = asfloat(propTypeBuf.buf.Load(safe_addr(propTypeBuf.base, ptBase + 52u)));
    float  propFadeInvRange = asfloat(propTypeBuf.buf.Load(safe_addr(propTypeBuf.base, ptBase + 60u)));
    float  windFadeDist     = asfloat(globalCfg.buf.Load(globalCfg.base + 2032u)) * propFadeStart;
    RawBuf jitterBuf        = open_raw(tabB, FOLIAGE_JITTER_OFF);
    float3 camDistOrig      = (windFadeDist > 0.0f) ? asfloat(jitterBuf.buf.Load3(jitterBuf.base + 84u)) : float3(0.0f, 0.0f, 0.0f);
    RawBuf canopyBuf        = open_raw(tabA, A_CANOPY);
    float2 canopyOrig       = asfloat(canopyBuf.buf.Load2(canopyBuf.base));
    Texture1D<float4> windCurve1D = ResourceDescriptorHeap[table_slot(tabB, FOLIAGE_WIND_CURVE_OFF)];
    Texture2D<float4> noiseTex    = ResourceDescriptorHeap[table_slot(tabA, A_NOISE)];
    canopy_and_fade(place[0], camWorldOff, canopyBuf, canopyOrig, windFadeDist, propFadeInvRange, camDistOrig,
                    windCurve1D, samp65, p.at[0].shelter, p.at[0].fade);
#if !FOLIAGE_SHADOW
    p.at[1].shelter = p.at[0].shelter;
    p.at[1].fade    = p.at[0].fade;
    if (!samePos)
        canopy_and_fade(place[1], camWorldOff, canopyBuf, canopyOrig, windFadeDist, propFadeInvRange, camDistOrig,
                        windCurve1D, samp65, p.at[1].shelter, p.at[1].fade);
#endif

    // The trunk is the last node of the prop's tree.
    RawBuf propTreeBuf = open_raw(tabB, 0u);
    uint   treeDim;
    propTreeBuf.buf.GetDimensions(treeDim);
    uint   lastNodeIdx = (max(treeDim, propTreeBuf.base) - propTreeBuf.base) / 80u - 1u;
    uint   lastNodeOff = lastNodeIdx * 80u;
    float  trunkLen    = f16tof32(propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, lastNodeOff)) >> 16);

    RawBuf cbC         = open_cbv(tabC, 0u);
    float  cbC_64_z    = asfloat(cbC.buf.Load(cbC.base + 72u));
    float2 cbC_80      = asfloat(cbC.buf.Load2(cbC.base + 80u));
    uint   propModeBit = propBuf.buf.Load(propBuf.base + 40u) & 1u;
    RawBuf windBuf     = open_raw(tabA, A_WIND);
    RawBuf volBuf      = open_raw(tabA, A_VOLUMES);
    RawBuf timeBuf     = open_raw(tabA, A_TIME);
    float  curTimeO2Pi = asfloat(timeBuf.buf.Load(timeBuf.base + 1544u)) * INV_2PI;

    // One loop, so the field's code is in the program once: the field at 0.8 of the trunk, each frame's own, unless
    // the wind has faded out there (nothing takes it then); and at the trunk's end where it has begun to fade.
    float3 field[FRAMES * 2u];
    field[0] = 0.0f;
    field[1] = 0.0f;
#if !FOLIAGE_SHADOW
    field[2] = 0.0f;
    field[3] = 0.0f;
#endif
    [loop]
    for (uint i = 0u; i < FRAMES * 2u; ++i)
    {
        uint  f      = i >> 1;
        bool  top    = ((i & 1u) != 0u);
        float fade   = p.at[f].fade;
        bool  needed = top ? (fade < 1.0f) : (fade != 0.0f);
#if !FOLIAGE_SHADOW
        needed = needed && !(top && (f != 0u) && samePose);
#endif
        if (!needed)
            continue;
        float3 at = mad(top ? trunkLen : (trunkLen * 0.8f), rows[f * 3u + 2u].xyz, place[f]) - camWorldOff;
        field[i]  = eval_wind_field(at, (f != 0u) && !top, tabA, windBuf, volBuf, samp64, samp66, cbC_64_z, propModeBit, propWindNonZero);
    }
#if !FOLIAGE_SHADOW
    if (samePose)
        field[3] = field[1];
#endif

    // What the plant's vertices ask of the field: the wind in the prop's space, the weight of the flutter, and the
    // pull and sway of the trunk.
    [loop]
    for (uint f = 0u; f < FRAMES; ++f)
    {
        float3 r0 = rows[f * 3u].xyz;
        float3 r1 = rows[f * 3u + 1u].xyz;
        float3 r2 = rows[f * 3u + 2u].xyz;
        float3 rLenSq = float3(dot(r0, r0), dot(r1, r1), dot(r2, r2));
        float3 invRS  = select(rLenSq > 0.0f, rsqrt(rLenSq), 0.0f);

        float  windStr = asfloat(windBuf.buf.Load(windBuf.base + ((f != 0u) ? 680u : 0u) + 280u));
        float3 ws1     = field[f * 2u] * windStr;
        float3 localW  = to_prop(ws1, r0, r1, r2, invRS);
        float  wLenSq  = dot(localW, localW);
        float  wLen    = sqrt(wLenSq);
        p.at[f].dir    = (wLen > 1e-4f) ? (localW * rsqrt(wLenSq)) : float3(0.0f, 0.0f, 0.0f);
        p.at[f].speed  = wLen;

        float fade = p.at[f].fade;
#if FOLIAGE_FLUTTER
        if (fade != 0.0f)
        {
            float lfCurveT  = saturate((length(ws1) - cbC_80.x) / (cbC_80.y - cbC_80.x));
            p.at[f].flutter = saturate(windCurve1D.SampleLevel(samp65, lfCurveT, 0.0f).y * fade);
        }
#endif
        if (fade < 1.0f)
        {
            float  windStr2 = asfloat(windBuf.buf.Load(windBuf.base + 280u));
            float3 localW2  = to_prop(field[f * 2u + 1u] * windStr2, r0, r1, r2, invRS);
            float  w2LenSq  = dot(localW2, localW2);
            float  w2Len    = sqrt(w2LenSq);
            float3 w2Dir    = (w2Len > 1e-4f) ? (localW2 * rsqrt(w2LenSq)) : float3(0.0f, 0.0f, 0.0f);

            uint4  tP12 = propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, lastNodeOff + 12u));
            float4 tP28 = asfloat(propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, lastNodeOff + 28u)));
            float3 tAxV = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, lastNodeOff + 44u)));

            float tAmp   = f16tof32(tP12.x >> 16);
            float tWMin  = f16tof32(tP12.y & 65535u);
            float tWMax  = f16tof32(tP12.y >> 16);
            float tFreq0 = f16tof32(tP12.z & 65535u) * 0.01f;
            float tFreq1 = f16tof32(tP12.z >> 16) * 0.01f;
            float tOMin  = f16tof32(tP12.w & 65535u);
            float tOMax  = f16tof32(tP12.w >> 16);

            float tRatio  = saturate((w2Len - tWMin) / (tWMax - tWMin));
            float tStr    = tAmp * tRatio;
            float tOscAmp = lerp(tOMin, tOMax, tStr);

            uint2 th1 = pcg2d_24(seedZ + lastNodeIdx);
            uint2 th2 = pcg2d_24(th1.x);

            float2 tUvBase = (float2(th1) + treeVf) * INV_2_24;
            float2 tDir    = normalize(mad(float2(th2), INV_2_23, -1.0f));
            float2 tn0 = mad(noiseTex.SampleLevel(samp67, mad(tDir, tFreq0 * curTimeO2Pi, tUvBase), 0.0f).xy, 2.0f, -1.0f);
            float2 tn1 = mad(noiseTex.SampleLevel(samp67, mad(tDir, tFreq1 * curTimeO2Pi, tUvBase), 0.0f).xy, 2.0f, -1.0f);
            float2 tNOsc = lerp(tn0, tn1, tStr) * tOscAmp;

            float tGain = tStr * tP28.x;
            p.at[f].trunk = float2(mad(dot(tP28.yzw, w2Dir), tGain, tNOsc.x), mad(dot(tAxV, w2Dir), tGain, tNOsc.y));
        }
    }
    return p;
}

#if !FOLIAGE_SHADOW
uint two(float a, float b) { return f32tof16(a) | (f32tof16(b) << 16); }

// The wind's vector for its direction and speed, and the fade, which is 0 to 1, below 0 for a plant without wind (-2) or
// not drawn (-1).
PlantWords pack_plant(Plant p)
{
    PlantWords o;
    [unroll]
    for (uint f = 0u; f < FRAMES; ++f)
    {
        float3 w = p.at[f].dir * p.at[f].speed;
        float  fade = (p.state == PLANT_CULLED) ? -1.0f : (p.state == PLANT_WIND) ? p.at[f].fade : -2.0f;
        o.w[f * 4u]      = two(w.x, w.y);
        o.w[f * 4u + 1u] = two(w.z, p.at[f].shelter);
        o.w[f * 4u + 2u] = two(fade, p.at[f].flutter);
        o.w[f * 4u + 3u] = two(p.at[f].trunk.x, p.at[f].trunk.y);
    }
    return o;
}

PlantFrame unpack_frame(PlantWords o, uint f)
{
    PlantFrame p;
    uint4  q = uint4(o.w[f * 4u], o.w[f * 4u + 1u], o.w[f * 4u + 2u], o.w[f * 4u + 3u]);
    float4 a = f16tof32(q & 65535u), b = f16tof32(q >> 16);
    float3 w = float3(a.x, b.x, a.y);
    float  wLenSq = dot(w, w);
    p.speed   = sqrt(wLenSq);
    p.dir     = (p.speed > 1e-4f) ? (w * rsqrt(wLenSq)) : float3(0.0f, 0.0f, 0.0f);
    p.shelter = b.y;
    p.fade    = a.z;
    p.flutter = b.z;
    p.trunk   = float2(a.w, b.w);
    return p;
}

// The plant's seed, as find_plant has it: each vertex finds it again, there is no room to share it.
uint3 plant_seed(RawBuf propBuf, uint useInstSeed, uint cExtra, float3 place)
{
    uint instSeed;
    if (useInstSeed != 0u)
    {
        instSeed = asuint(float(cExtra >> 24) * INV_255);
    }
    else
    {
        uint2 pf = propBuf.buf.Load2(propBuf.base + 40u);
        if ((pf.x & 1u) == 1u)
        {
            instSeed = pf.y;
        }
        else
        {
            uint hx = asuint(int(place.x * 10.0f)) * 0x915f77f5u;
            uint hy = asuint(int(place.y * 10.0f)) * 0x915f77f5u + 1013904223u;
            uint hz = asuint(int(place.z * 10.0f)) * 0x915f77f5u + 1013904223u;
            uint ha = hy * hz + hx + 1013904223u;
            uint hb = ha * hz + hy;
            uint hc = ha * hb + hz;
            instSeed = (ha ^ (ha >> 16)) + (hb ^ (hb >> 16)) * (hc ^ (hc >> 16));
        }
    }
    return pcg3d_tree_seed(instSeed);
}

// bend_branch for all frames at once.
struct BranchFrames { BranchFrame at[FRAMES]; };
BranchFrames bend_both(PlantFrame w[FRAMES], uint3 seed, uint branchIdx, float2 timesO2Pi, RawBuf propTreeBuf,
                       Texture1D<float4> windCurve1D, Texture2D<float4> noiseTex, SamplerState samp65, SamplerState samp67)
{
    float2 treeVf  = float2(seed.xy);
    uint   runSeed = asuint(float(seed.z) * INV_2_24);
    uint   bOff    = branchIdx * 80u;
    uint4  b0      = propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, bOff));
    uint   depth   = b0.x & 255u;
    uint2  ancPack = b0.yz;
    uint   curPack = ancPack.x;
    float  ownAttach = f16tof32(b0.w & 65535u);

    float3 delta[FRAMES], frameU[FRAMES], frameV[FRAMES], frameA[FRAMES];
    uint f;
    [unroll] for (f = 0u; f < FRAMES; ++f) { delta[f] = 0.0f; frameU[f] = float3(1.0f, 0.0f, 0.0f); frameV[f] = float3(0.0f, 1.0f, 0.0f); frameA[f] = float3(0.0f, 0.0f, 1.0f); }

    BranchFrames o = (BranchFrames)0;
    [loop]
    for (uint ai = 0u; ai <= depth; ++ai)
    {
        bool own  = (ai == depth);
        uint aIdx = own ? branchIdx : (curPack & 255u);
        uint aOff = aIdx * 80u;

        uint   aHdr = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, aOff));
        uint4  aP12 = propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, aOff + 12u));
        float4 aP28 = asfloat(propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, aOff + 28u)));
        float3 aAxV = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, aOff + 44u)));

        float attachS = ownAttach;
        if (ai + 1u < depth)
        {
            curPack = ((ai + 1u) == 4u) ? ancPack.y : (curPack >> 8);
            uint nextIdx = curPack & 255u;
            uint nextW12 = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, nextIdx * 80u + 12u));
            attachS = f16tof32(nextW12 & 65535u);
        }

        float aLen   = f16tof32(aHdr >> 16);
        uint  aProf  = (aHdr >> 8) & 7u;
        float aAmp0  = f16tof32(aP12.x >> 16);
        float aWMin  = f16tof32(aP12.y & 65535u);
        float aWMax  = f16tof32(aP12.y >> 16);
        float aFreq0 = f16tof32(aP12.z & 65535u) * 0.01f;
        float aFreq1 = f16tof32(aP12.z >> 16) * 0.01f;
        float aOMin  = f16tof32(aP12.w & 65535u);
        float aOMax  = f16tof32(aP12.w >> 16);
        float3 aAxU  = aP28.yzw;

        uint2 h1 = pcg2d_24(runSeed + aIdx);
        uint2 h2 = pcg2d_24(h1.x);
        runSeed  = h2.x;
        float2 uvBase = (float2(h1) + treeVf) * INV_2_24;
        float2 dir    = normalize(mad(float2(h2), INV_2_23, -1.0f));

        [unroll]
        for (f = 0u; f < FRAMES; ++f)
        {
            float time   = (f != 0u) ? timesO2Pi.y : timesO2Pi.x;
            float curveT = saturate((w[f].speed - aWMin) / (aWMax - aWMin));
            float curveR = windCurve1D.SampleLevel(samp65, curveT, 0.0f).x;
            float wStr   = aAmp0 * w[f].fade * curveR;
            float oscAmp = lerp(aOMin, aOMax, wStr);
            float2 n0 = mad(noiseTex.SampleLevel(samp67, mad(dir, aFreq0 * time, uvBase), 0.0f).xy, 2.0f, -1.0f);
            float2 n1 = mad(noiseTex.SampleLevel(samp67, mad(dir, aFreq1 * time, uvBase), 0.0f).xy, 2.0f, -1.0f);
            float2 nOsc = lerp(n0, n1, wStr) * oscAmp;

            float3 u  = frameU[f] * aAxU.x + frameV[f] * aAxU.y + frameA[f] * aAxU.z;
            float3 v  = frameU[f] * aAxV.x + frameV[f] * aAxV.y + frameA[f] * aAxV.z;
            float gain = wStr * aP28.x;
            float fU   = mad(dot(u, w[f].dir), gain, nOsc.x);
            float fV   = mad(dot(v, w[f].dir), gain, nOsc.y);
            if (own)
            {
                o.at[f].delta = delta[f];
                o.at[f].u     = u;
                o.at[f].v     = v;
                o.at[f].pull  = float2(fU, fV);
            }
            else
            {
                float3 ax = cross(u, v);
                float slU, slV;
                float3 stepD = eval_cantilever_disp(u, v, ax, attachS, aProf, aLen, fU, fV, slU, slV);
                delta[f] += stepD * ((ai == 0u) ? w[f].shelter : 1.0f);
                frameU[f] = normalize(u - slU * ax);
                frameV[f] = normalize(v - slV * ax);
                frameA[f] = normalize(ax + slU * u + slV * v);
            }
        }
    }
    return o;
}
#endif

// One branch in one frame, from the trunk down to it: the title's steps for each of a vertex's branches.
BranchFrame bend_branch(
    PlantFrame w,
    uint3  seed,
    uint   branchIdx,
    float  frameTimeO2Pi,
    RawBuf propTreeBuf,
    Texture1D<float4> windCurve1D,
    Texture2D<float4> noiseTex,
    SamplerState samp65,
    SamplerState samp67)
{
    float2 treeVf  = float2(seed.xy);
    uint   runSeed = asuint(float(seed.z) * INV_2_24);
    uint   bOff    = branchIdx * 80u;
    uint   bHdr    = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, bOff));
    uint   depth   = bHdr & 255u;

    float3 delta  = float3(0.0f, 0.0f, 0.0f);
    float3 frameU = float3(1.0f, 0.0f, 0.0f);
    float3 frameV = float3(0.0f, 1.0f, 0.0f);
    float3 frameA = float3(0.0f, 0.0f, 1.0f);

    uint2 ancPack   = propTreeBuf.buf.Load2(safe_addr(propTreeBuf.base, bOff + 4u));
    uint  curPack   = ancPack.x;
    float ownAttach = f16tof32(propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, bOff + 12u)) & 65535u);

    BranchFrame b = (BranchFrame)0;

    // Its ancestors, then (the last turn) the branch itself, whose bend each vertex takes at its own place.
    [loop]
    for (uint ai = 0u; ai <= depth; ++ai)
    {
        bool own  = (ai == depth);
        uint aIdx = own ? branchIdx : (curPack & 255u);
        uint aOff = aIdx * 80u;

        uint   aHdr = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, aOff));
        uint4  aP12 = propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, aOff + 12u));
        float4 aP28 = asfloat(propTreeBuf.buf.Load4(safe_addr(propTreeBuf.base, aOff + 28u)));
        float3 aAxV = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, aOff + 44u)));

        float attachS = ownAttach;
        if (ai + 1u < depth)
        {
            curPack = ((ai + 1u) == 4u) ? ancPack.y : (curPack >> 8);
            uint nextIdx = curPack & 255u;
            uint nextW12 = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, nextIdx * 80u + 12u));
            attachS = f16tof32(nextW12 & 65535u);
        }

        float aLen   = f16tof32(aHdr >> 16);
        uint  aProf  = (aHdr >> 8) & 7u;
        float aAmp   = f16tof32(aP12.x >> 16) * w.fade;
        float aWMin  = f16tof32(aP12.y & 65535u);
        float aWMax  = f16tof32(aP12.y >> 16);
        float aFreq0 = f16tof32(aP12.z & 65535u) * 0.01f;
        float aFreq1 = f16tof32(aP12.z >> 16) * 0.01f;
        float aOMin  = f16tof32(aP12.w & 65535u);
        float aOMax  = f16tof32(aP12.w >> 16);

        float curveT = saturate((w.speed - aWMin) / (aWMax - aWMin));
        float curveR = windCurve1D.SampleLevel(samp65, curveT, 0.0f).x;
        float wStr   = aAmp * curveR;
        float oscAmp = lerp(aOMin, aOMax, wStr);

        uint2 h1 = pcg2d_24(runSeed + aIdx);
        uint2 h2 = pcg2d_24(h1.x);
        runSeed  = h2.x;

        float2 uvBase = (float2(h1) + treeVf) * INV_2_24;
        float2 dir    = normalize(mad(float2(h2), INV_2_23, -1.0f));
        float2 n0 = mad(noiseTex.SampleLevel(samp67, mad(dir, aFreq0 * frameTimeO2Pi, uvBase), 0.0f).xy, 2.0f, -1.0f);
        float2 n1 = mad(noiseTex.SampleLevel(samp67, mad(dir, aFreq1 * frameTimeO2Pi, uvBase), 0.0f).xy, 2.0f, -1.0f);
        float2 nOsc = lerp(n0, n1, wStr) * oscAmp;

        float3 aAxU = aP28.yzw;
        float3 u  = frameU * aAxU.x + frameV * aAxU.y + frameA * aAxU.z;
        float3 v  = frameU * aAxV.x + frameV * aAxV.y + frameA * aAxV.z;

        float gain = wStr * aP28.x;
        float fU   = mad(dot(u, w.dir), gain, nOsc.x);
        float fV   = mad(dot(v, w.dir), gain, nOsc.y);

        if (own)
        {
            b.delta = delta;
            b.u     = u;
            b.v     = v;
            b.pull  = float2(fU, fV);
        }
        else
        {
            float3 ax = cross(u, v);
            float slU, slV;
            float3 stepD = eval_cantilever_disp(u, v, ax, attachS, aProf, aLen, fU, fV, slU, slV);
            delta += stepD * ((ai == 0u) ? w.shelter : 1.0f);

            frameU = normalize(u - slU * ax);
            frameV = normalize(v - slV * ax);
            frameA = normalize(ax + slU * u + slV * v);
        }
    }
    return b;
}

[numthreads(128, 1, 1)]
[outputtopology("triangle")]
void main(
    uint  tid     : SV_GroupIndex,
    uint3 groupId : SV_GroupID,
    out vertices MeshVert verts[128],
    out indices  uint3    tris[128])
{
    uint tabA      = user_row(2u).x;
    uint tabB      = user_row(2u).y;
    uint tabC      = user_row(2u).z;
    uint packedCmd = user_row(3u).y;

    uint gid       = groupId.x;
    uint packShift = packedCmd >> 29;

    RawBuf propBuf    = open_raw(tabB, B_PROP);
    RawBuf meshletBuf = open_raw(tabB, FOLIAGE_MESHLET_OFF);

    uint meshletHdr0  = meshletBuf.buf.Load(meshletBuf.base);
    uint meshletCount = meshletHdr0 & 131071u;

    uint baseMeshlet = gid;
    uint meshletSlot = gid;
    uint subV = 0u;
    uint subP = 0u;

    if (packShift != 0u)
    {
        baseMeshlet = gid << packShift;
        uint packWord = meshletBuf.buf.Load(meshletBuf.base + 12u);
        uint packV = (packWord & 127u) + 1u;
        uint packP = ((packWord >> 7) & 127u) + 1u;
        subV = tid / packV;
        subP = tid / packP;
        meshletSlot = baseMeshlet + subV;
    }

    uint totalPacked;
    uint subMeshlet;
    uint instSlot;
    resolve_meshlet(tabA, packedCmd, packShift, meshletCount, meshletSlot, instSlot, subMeshlet, totalPacked);

    uint  idxByteBase = meshletBuf.buf.Load(meshletBuf.base + 4u);
    uint2 mDesc       = meshletBuf.buf.Load2(safe_addr(meshletBuf.base, 12u + (subMeshlet << 4)));
    uint  mVertCount  = (mDesc.x & 127u) + 1u;
    uint  mPrimCount  = ((mDesc.x >> 7) & 127u) + 1u;
    uint  vertListIdx = (mDesc.y & 65535u) | ((mDesc.x << 2) & 65536u);
    uint  primListIdx = (mDesc.y >> 16) | ((mDesc.x << 1) & 65536u);

    uint primSectionBase = ((meshletHdr0 << 4) & 0x1ffff0u) | 12u;
    uint vertSectionBase = primSectionBase + (idxByteBase << 2);
    uint vertStreamOff   = vertSectionBase + (vertListIdx << 1);

    uint totalVerts   = mVertCount;
    uint totalPrims   = mPrimCount;
    uint localV       = tid;
    uint localP       = tid;
    uint primVertBase = 0u;
    uint packCount    = 1u;

    if (packShift != 0u)
    {
        packCount    = min(baseMeshlet + (1u << packShift), totalPacked) - baseMeshlet;
        totalVerts   = packCount * mVertCount;
        totalPrims   = packCount * mPrimCount;
        localV       = tid - subV * mVertCount;
        localP       = tid - subP * mPrimCount;
        primVertBase = subP * mVertCount;
    }

    // The vertex's number and the number of its branch.
    bool   mine      = (tid < totalVerts);
    uint   vbIdx     = 0u;
    uint   branchIdx = 0u;
    float4 vtxCol    = float4(0.0f, 0.0f, 0.0f, 0.0f);
    uint4  vbDesc0   = vb.Load4(0u);
    if (mine)
    {
        uint vByteOff = vertStreamOff + (localV << 1);
        uint vIdxWord = meshletBuf.buf.Load(min(meshletBuf.base + (vByteOff & 0x7ffffffcu), RAW_MAX_OFFSET));
        vbIdx         = ((vByteOff & 2u) != 0u) ? (vIdxWord >> 16) : (vIdxWord & 65535u);

        uint colAddr = vb_addr(vbDesc0.y, vbIdx);
        if ((vbDesc0.y & 15u) == 6u)
        {
            uint c = vb.Load(colAddr);
            vtxCol = float4(c & 255u, (c >> 8) & 255u, (c >> 16) & 255u, c >> 24) * INV_255;
        }
        else
        {
            vtxCol = asfloat(vb.Load4(colAddr));
        }
        branchIdx = uint(mad(255.0f, vtxCol.x, 0.5f));
    }
#if !FOLIAGE_SHADOW
    // The counts of the group's first meshlet, as its first lane has them.
    uint outV = totalVerts;
    uint outP = totalPrims;
    if (packShift != 0u)
    {
        uint s0, m0, t0;
        resolve_meshlet(tabA, packedCmd, packShift, meshletCount, baseMeshlet, s0, m0, t0);
        uint d0 = meshletBuf.buf.Load(safe_addr(meshletBuf.base, 12u + (m0 << 4)));
        uint n0 = min(baseMeshlet + (1u << packShift), t0) - baseMeshlet;
        outV = n0 * ((d0 & 127u) + 1u);
        outP = n0 * (((d0 >> 7) & 127u) + 1u);
    }
#else
    if (tid == 0u)
    {
        gs_meshCounts = uint2(totalVerts, totalPrims);
    }
    GroupMemoryBarrierWithGroupSync();

    uint outV    = gs_meshCounts.x;
    uint outP    = gs_meshCounts.y;
#endif
    bool invalid = (outV == 0u) || (outP == 0u) || (outV > 128u) || (outP > 128u);
    uint finalV  = invalid ? 0u : outV;
    uint finalP  = invalid ? 0u : outP;
    SetMeshOutputCounts(finalV, finalP);
    if (invalid)
        return;

    if (tid < outP)
    {
        uint3 tri = uint3(0u, 0u, 0u);
        if (tid < totalPrims)
        {
            uint triWord = meshletBuf.buf.Load(safe_addr(meshletBuf.base, primSectionBase + ((localP + primListIdx) << 2)));
            uint3 idx = uint3(triWord & 127u, (triWord >> 7) & 127u, (triWord >> 14) & 127u) + primVertBase;
            if (idx.x < outV && idx.y < outV && idx.z < outV)
                tri = idx;
        }
        tris[tid] = tri;
    }

    // The plants.
    if (tid < min(packCount, PLANTS))
    {
        uint plantSlot = instSlot;
        if (packShift != 0u)
        {
            uint plantMeshlet;
            uint plantPacked;
            resolve_meshlet(tabA, packedCmd, packShift, meshletCount, baseMeshlet + tid, plantSlot, plantMeshlet, plantPacked);
        }
#if !FOLIAGE_SHADOW
        gs_plant[tid] = pack_plant(find_plant(plantSlot, tabA, tabB, tabC, propBuf));
#else
        gs_plant[tid] = find_plant(plantSlot, tabA, tabB, tabC, propBuf);
#endif
    }
    GroupMemoryBarrierWithGroupSync();

    RawBuf propTreeBuf = open_raw(tabB, 0u);
    RawBuf timeBuf     = open_raw(tabA, A_TIME);
    float2 frameTimesO2Pi = asfloat(timeBuf.buf.Load2(timeBuf.base + 1544u)) * INV_2PI;
    Texture2D<float4> noiseTex = ResourceDescriptorHeap[table_slot(tabA, A_NOISE)];
    SamplerState      samp67   = SamplerDescriptorHeap[67];

    Texture1D<float4> windCurve1D = ResourceDescriptorHeap[table_slot(tabB, FOLIAGE_WIND_CURVE_OFF)];
    SamplerState      samp65      = SamplerDescriptorHeap[65];

    // The vertices.
    if (tid >= outV)
        return;
    uint plant = min(subV, PLANTS - 1u);
#if !FOLIAGE_SHADOW
    RawBuf instMetaBuf = open_raw(tabB, FOLIAGE_INST_META_OFF);
    uint   meta        = instMetaBuf.buf.Load(safe_addr(instMetaBuf.base, instSlot * 4u));
    PlantWords words   = gs_plant[plant];
    PlantFrame wind[FRAMES];
    [unroll]
    for (uint wf = 0u; wf < FRAMES; ++wf)
        wind[wf] = unpack_frame(words, wf);
    uint state = (wind[0].fade == -1.0f) ? PLANT_CULLED : (wind[0].fade >= 0.0f) ? PLANT_WIND : 0u;
#else
    uint meta  = gs_plant[plant].meta;
    uint state = gs_plant[plant].state;
    PlantFrame wind[FRAMES];
    [unroll]
    for (uint wf = 0u; wf < FRAMES; ++wf)
        wind[wf] = gs_plant[plant].at[wf];
#endif
    if (!mine || (state == PLANT_CULLED))
    {
        MeshVert z = (MeshVert)0;
        z.pos.w = mine ? 1.0f : 0.0f;
#if FOLIAGE_SHADOW
        verts[tid].pos = z.pos;
        verts[tid].uv = 0.0f;
#if FOLIAGE_FLUTTER
        verts[tid].color.w = 0.0f;
#endif
#else
        verts[tid].pos        = z.pos;
        verts[tid].uv.xy      = 0.0f;
        verts[tid].worldN     = 0.0f;
        verts[tid].instAlpha  = 0.0f;
        verts[tid].viewPos    = 0.0f;
        verts[tid].worldT     = 0.0f;
        verts[tid].worldB     = 0.0f;
        verts[tid].worldPos   = 0.0f;
        verts[tid].color1     = 0.0f;
        verts[tid].prevPos.xyw = 0.0f;
#endif
        return;
    }
    uint  instId    = meta & 65535u;
    float instAlpha = float((meta >> 16) & 255u) * INV_255;

    // Decode vertex position (24/24/16 packed with axis swizzle)
    uint4  posMinAndSwz = vb.Load4(96u);
    float4 posSclAndUv  = asfloat(vb.Load4(112u));
    float3 posMin       = asfloat(posMinAndSwz.xyz);
    uint   posSwz       = posMinAndSwz.w;
    float3 posScale     = posSclAndUv.xyz;
    float  uvScale      = posSclAndUv.w;

    uint2 pRaw = vb.Load2(vb_addr(vbDesc0.x, vbIdx));
    float p0   = mad(float(pRaw.x >> 8), posScale.x, posMin.x);
    float p1   = mad(float((pRaw.x & 255u) | ((pRaw.y & 65535u) << 8)), posScale.y, posMin.y);
    float p2   = mad(float(pRaw.y >> 16), posScale.z, posMin.z);

    float3 rawLocalPos = (posSwz == 0u) ? float3(p2, p1, p0)
                       : (posSwz == 1u) ? float3(p1, p2, p0)
                                        : float3(p0, p1, p2);

#if FOLIAGE_FLUTTER
    // Decode local normal, tangent, and bitangent sign
    uint ntWord = vb.Load(vb_addr(vbDesc0.z, vbIdx));
    float3 rawLocalN;
    float3 rawLocalT;
    if (asint(ntWord) < 0)
    {
        rawLocalN = decode_oct(mad(float2(ntWord & 1023u, (ntWord >> 10) & 1023u), 0.00195503421f, -1.0f));
        float ang = mad(float((ntWord >> 20) & 1023u), 0.00614192151f, -3.14159274f);
        float sa, ca;
        sincos(ang, sa, ca);
        float s = (rawLocalN.z >= 0.0f) ? 1.0f : -1.0f;
        float a = rcp(s + rawLocalN.z);
        float b = rawLocalN.x * rawLocalN.y * a;
        rawLocalT = float3(
            mad(s * rawLocalN.x * rawLocalN.x * a - 1.0f, ca, -b * sa),
            mad(s * b, ca, -(rawLocalN.y * rawLocalN.y * a - s) * sa),
            mad(s * rawLocalN.x, ca, -rawLocalN.y * sa)
        );
    }
    else
    {
        rawLocalN = decode_oct(mad(float2(ntWord & 255u, (ntWord >> 8) & 255u), 0.00784313772f, -1.0f));
        rawLocalT = decode_oct(mad(float2((ntWord >> 16) & 127u, (ntWord >> 23) & 127u), 0.0157480314f, -1.0f));
    }
    float bitanSign = (((ntWord >> 30) & 1u) != 0u) ? -1.0f : 1.0f;
#endif

#if !FOLIAGE_SHADOW
    uint  alphaDesc = vb.Load(48u);
    float vtxAlpha  = float(vb.Load(vb_addr(alphaDesc, vbIdx)) >> 24) * INV_255;
#endif

    uint   uvAddr = vb_addr(vbDesc0.w, vbIdx);
    float2 uv;
    if ((vbDesc0.w & 15u) == 2u)
    {
        uv = asfloat(vb.Load2(uvAddr));
    }
    else
    {
        uint p = vb.Load(uvAddr);
        int2 s16 = int2(int(p << 16) >> 16, int(p) >> 16);
        uv = max(float2(s16) * INV_32767, -1.0f) * uvScale;
    }

    // 4-bone linear blend skinning (skinned variants only)
    float3 localPos[FRAMES];
    localPos[0] = rawLocalPos;
#if !FOLIAGE_SHADOW
    localPos[1] = rawLocalPos;
#endif
#if FOLIAGE_FLUTTER
    float3 curLocalN = rawLocalN;
    float3 curLocalT = rawLocalT;
#endif

#if FOLIAGE_SKINNED
    {
        uint wDesc = vb.Load(24u);
        uint iDesc = vb.Load(32u);
        uint wRaw  = vb.Load(vb_addr(wDesc, vbIdx));
        float4 bw  = float4(wRaw & 255u, (wRaw >> 8) & 255u, (wRaw >> 16) & 255u, wRaw >> 24) * INV_255;

        uint4 bi;
        if ((iDesc & 15u) == 5u)
        {
            uint iRaw = vb.Load(vb_addr(iDesc, vbIdx));
            bi = uint4(iRaw & 255u, (iRaw >> 8) & 255u, (iRaw >> 16) & 255u, iRaw >> 24);
        }
        else
        {
            bi = vb.Load4(vb_addr(iDesc, vbIdx));
        }
        bi &= 4095u;

        RawBuf skinDefBuf = open_raw(tabB, B_SKIN);
        uint2  defBoneOff = skinDefBuf.buf.Load2(skinDefBuf.base + 48u);

        RawBuf curBoneOffBuf  = open_raw(tabB, B_CUR_BONES);
        int    curOffRaw      = asint(curBoneOffBuf.buf.Load(min(curBoneOffBuf.base + (instId << 2), RAW_MAX_OFFSET)));
        uint   curBoneBase    = (curOffRaw == -1) ? defBoneOff.x : asuint(curOffRaw);

        RawBuf boneBuf = open_raw(tabA, A_BONES);

        float4 cr0, cr1, cr2;
        blend_bone_matrix(boneBuf, curBoneBase, bi, bw, cr0, cr1, cr2);
        localPos[0] = float3(dot(cr0.xyz, rawLocalPos) + cr0.w,
                             dot(cr1.xyz, rawLocalPos) + cr1.w,
                             dot(cr2.xyz, rawLocalPos) + cr2.w);
#if FOLIAGE_FLUTTER
        curLocalN   = float3(dot(cr0.xyz, rawLocalN), dot(cr1.xyz, rawLocalN), dot(cr2.xyz, rawLocalN));
        curLocalT   = float3(dot(cr0.xyz, rawLocalT), dot(cr1.xyz, rawLocalT), dot(cr2.xyz, rawLocalT));
#if !FOLIAGE_SHADOW
        curLocalN   = normalize(curLocalN);     // (the title's shadow program does without)
        curLocalT   = normalize(curLocalT);
#endif
#endif

#if !FOLIAGE_SHADOW
        RawBuf prevBoneOffBuf = open_raw(tabB, B_PREV_BONES);
        int    prevOffRaw     = asint(prevBoneOffBuf.buf.Load(min(prevBoneOffBuf.base + (instId << 2), RAW_MAX_OFFSET)));
        uint   prevBoneBase   = (prevOffRaw == -1) ? defBoneOff.y : asuint(prevOffRaw);
        float4 pr0, pr1, pr2;
        blend_bone_matrix(boneBuf, prevBoneBase, bi, bw, pr0, pr1, pr2);
        localPos[1] = float3(dot(pr0.xyz, rawLocalPos) + pr0.w,
                             dot(pr1.xyz, rawLocalPos) + pr1.w,
                             dot(pr2.xyz, rawLocalPos) + pr2.w);
#endif
    }
#endif

    [branch]
    if (state == PLANT_WIND)
    {
        uint   bOff  = branchIdx * 80u;
        uint   bHdr  = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, bOff));
        float3 bOrig = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, bOff + 56u)));
        float3 bAxW  = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, bOff + 68u)));
        float  bLen  = f16tof32(bHdr >> 16);
        uint   bProf = (bHdr >> 8) & 7u;
        uint   depth = bHdr & 255u;

#if !FOLIAGE_SHADOW
        RawBuf seedInstBuf = open_raw(tabB, FOLIAGE_CUR_INST_OFF);
        uint   seedOff     = instId << 6;
        float3 seedPlace   = float3(asfloat(seedInstBuf.buf.Load(min(seedInstBuf.base + seedOff + 12u, RAW_MAX_OFFSET))),
                                    asfloat(seedInstBuf.buf.Load(min(seedInstBuf.base + seedOff + 28u, RAW_MAX_OFFSET))),
                                    asfloat(seedInstBuf.buf.Load(min(seedInstBuf.base + seedOff + 44u, RAW_MAX_OFFSET))));
        uint3  seed        = plant_seed(propBuf, propBuf.buf.Load(propBuf.base + 36u),
                                        seedInstBuf.buf.Load(min(seedInstBuf.base + seedOff + 60u, RAW_MAX_OFFSET)), seedPlace);
#else
        uint3  seed     = gs_plant[plant].seed;
#endif
#if !FOLIAGE_SHADOW
        BranchFrames both = (BranchFrames)0;
        [branch]
        if (wind[0].fade != 0.0f || wind[FRAMES - 1u].fade != 0.0f)
            both = bend_both(wind, seed, branchIdx, frameTimesO2Pi, propTreeBuf, windCurve1D, noiseTex, samp65, samp67);
#endif
#if FOLIAGE_FLUTTER
        float2 treeHash = float2(seed.xy) * INV_2_24;
        uint3  lfH1     = pcg3d_24(uint3(asuint(treeHash.x), asuint(treeHash.y), asuint(vtxCol.y)));
        uint3  lfH2     = pcg3d_24(lfH1);
        float2 lfUvBase = float2(lfH1.xy) * INV_2_24;
        float2 lfDir    = normalize(mad(float2(lfH2.xy), INV_2_23, -1.0f));
        float3 localB   = cross(curLocalT, curLocalN) * bitanSign;
        RawBuf cbC      = open_cbv(tabC, 0u);
        float2 cbC_88   = asfloat(cbC.buf.Load2(cbC.base + 88u));
        float4 cbC_96   = asfloat(cbC.buf.Load4(cbC.base + 96u));
        float3 cbC_112  = asfloat(cbC.buf.Load3(cbC.base + 112u));
#endif

#if !FOLIAGE_SHADOW
        [unroll]
#else
        [loop]
#endif
        for (uint f = 0u; f < FRAMES; ++f)
        {
            float  shelter = wind[f].shelter;
            float  fade    = wind[f].fade;
            float3 at      = localPos[f];
            float3 delta   = float3(0.0f, 0.0f, 0.0f);

            // Its place on its branch.
            if (fade != 0.0f)
            {
#if !FOLIAGE_SHADOW
                BranchFrame b = both.at[f];
#else
                BranchFrame b = bend_branch(wind[f], seed, branchIdx, (f != 0u) ? frameTimesO2Pi.y : frameTimesO2Pi.x,
                                            propTreeBuf, windCurve1D, noiseTex, samp65, samp67);
#endif
                float  ownS = saturate(dot(at - bOrig, bAxW));
                float  slU, slV;
                float3 ownD = eval_cantilever_disp(b.u, b.v, cross(b.u, b.v), ownS, bProf, bLen, b.pull.x, b.pull.y, slU, slV);
                delta = b.delta + ownD * ((depth == 0u) ? shelter : 1.0f);
            }

            // Its place on the trunk, which is all that is left of the wind far away.
            if (fade < 1.0f)
            {
                uint treeDim;
                propTreeBuf.buf.GetDimensions(treeDim);
                uint   lastNodeOff = ((max(treeDim, propTreeBuf.base) - propTreeBuf.base) / 80u - 1u) * 80u;
                uint   trunkHdr    = propTreeBuf.buf.Load(safe_addr(propTreeBuf.base, lastNodeOff));
                float3 tU    = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, lastNodeOff + 32u)));
                float3 tV    = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, lastNodeOff + 44u)));
                float3 tOrig = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, lastNodeOff + 56u)));
                float3 tAxW  = asfloat(propTreeBuf.buf.Load3(safe_addr(propTreeBuf.base, lastNodeOff + 68u)));
                float2 pull  = wind[f].trunk;
                float  tS    = saturate(dot(at - tOrig, tAxW));
                float  slU2, slV2;
                float3 trunkD = eval_cantilever_disp(tU, tV, cross(tU, tV), tS, (trunkHdr >> 8) & 7u, f16tof32(trunkHdr >> 16),
                                                     pull.x, pull.y, slU2, slV2);
                delta = lerp(trunkD, delta, fade);
            }

#if FOLIAGE_FLUTTER
            // High-frequency leaf flutter along (localT, localB, localN); vtxCol.z is its strength, 0 at bark.
            if (vtxCol.z != 0.0f)
            {
                float lfTime   = mad(cbC_112.z, vtxCol.z, (f != 0u) ? frameTimesO2Pi.y : frameTimesO2Pi.x);
                float flutterW = wind[f].flutter;

                float3 ln0 = mad(noiseTex.SampleLevel(samp67, mad(lfDir, (0.01f * cbC_88.x) * lfTime, lfUvBase), 0.0f).xyz, 2.0f, -1.0f);
                float3 ln1 = ln0;
                if (flutterW != 0.0f)
                    ln1 = mad(noiseTex.SampleLevel(samp67, mad(lfDir, (0.01f * cbC_88.y) * lfTime, lfUvBase), 0.0f).xyz, 2.0f, -1.0f);

                float3 lnMix = lerp(ln0, ln1, flutterW) * (0.01f * vtxCol.z);
                float  fT = lnMix.x * lerp(cbC_96.x, cbC_96.y, flutterW);
                float  fB = lnMix.y * lerp(cbC_96.z, cbC_96.w, flutterW);
                float  fN = lnMix.z * lerp(cbC_112.x, cbC_112.y, flutterW);
                delta += fB * localB + fT * curLocalT + fN * curLocalN;
            }
#endif
            localPos[f] = at + delta;
        }
    }

    // The instance's rows and the camera's.
    RawBuf camCb      = open_cbv(tabB, FOLIAGE_CAM_CBV_OFF);
    uint4  camGridRaw = camCb.buf.Load4(camCb.base + 208u);
    float3 camOrigin  = asfloat(camGridRaw.xyz);
    float2 camSector  = float2(float(int(camGridRaw.w << 16) >> 16), float(int(camGridRaw.w) >> 16));

    uint   instByteOff = instId << 6;
    RawBuf curInstBuf  = open_raw(tabB, FOLIAGE_CUR_INST_OFF);
    float4 cR0 = asfloat(curInstBuf.buf.Load4(min(curInstBuf.base + instByteOff,       RAW_MAX_OFFSET)));
    float4 cR1 = asfloat(curInstBuf.buf.Load4(min(curInstBuf.base + instByteOff + 16u, RAW_MAX_OFFSET)));
    float4 cR2 = asfloat(curInstBuf.buf.Load4(min(curInstBuf.base + instByteOff + 32u, RAW_MAX_OFFSET)));
    float3 curInstPos  = instance_pos(cR0, cR1, cR2, camOrigin, camSector);
    float3 curWorldPos = localPos[0].x * cR0.xyz + localPos[0].y * cR1.xyz + localPos[0].z * cR2.xyz + curInstPos;

    float4 vp0 = asfloat(camCb.buf.Load4(camCb.base + 352u));
    float4 vp1 = asfloat(camCb.buf.Load4(camCb.base + 368u));
    float4 vp2 = asfloat(camCb.buf.Load4(camCb.base + 384u));
    float4 vp3 = asfloat(camCb.buf.Load4(camCb.base + 400u));

    MeshVert o;
    o.pos = curWorldPos.x * vp0 + curWorldPos.y * vp1 + curWorldPos.z * vp2 + vp3;
#if FOLIAGE_SHADOW
    o.uv  = uv;
#if FOLIAGE_FLUTTER
    o.color = float4(vtxCol.xyz, instAlpha);
#else
    o.color = vtxCol;
#endif
#else
    uint2 cR3w = curInstBuf.buf.Load2(min(curInstBuf.base + instByteOff + 52u, RAW_MAX_OFFSET));
    uint  cTintRaw = cR3w.x;
    RawBuf prevInstBuf = open_raw(tabB, B_PREV_INST);
    float4 pR0 = asfloat(prevInstBuf.buf.Load4(min(prevInstBuf.base + instByteOff,       RAW_MAX_OFFSET)));
    float4 pR1 = asfloat(prevInstBuf.buf.Load4(min(prevInstBuf.base + instByteOff + 16u, RAW_MAX_OFFSET)));
    float4 pR2 = asfloat(prevInstBuf.buf.Load4(min(prevInstBuf.base + instByteOff + 32u, RAW_MAX_OFFSET)));
    float3 prevInstPos  = instance_pos(pR0, pR1, pR2, camOrigin, camSector);
    float3 prevWorldPos = localPos[1].x * pR0.xyz + localPos[1].y * pR1.xyz + localPos[1].z * pR2.xyz + prevInstPos;

    float3 instTint = float3(cTintRaw & 255u, (cTintRaw >> 8) & 255u, (cTintRaw >> 16) & 255u) * INV_255;
    float  tintA    = ((cTintRaw >> 31) != 0u) ? (float((cTintRaw >> 24) & 127u) * INV_127) : 1.0f;

    float3 worldN = curLocalN.x * cR0.xyz + curLocalN.y * cR1.xyz + curLocalN.z * cR2.xyz;
    float3 worldT = curLocalT.x * cR0.xyz + curLocalT.y * cR1.xyz + curLocalT.z * cR2.xyz;
    float3 worldB = cross(worldT, worldN) * bitanSign;

    float3 vR0 = asfloat(camCb.buf.Load3(camCb.base));
    float3 vR1 = asfloat(camCb.buf.Load3(camCb.base + 16u));
    float3 vR2 = asfloat(camCb.buf.Load3(camCb.base + 32u));
    float3 vR3 = asfloat(camCb.buf.Load3(camCb.base + 48u));
    float3 viewPos = curWorldPos.x * vR0 + curWorldPos.y * vR1 + curWorldPos.z * vR2 + vR3;

    float4 pvp0 = asfloat(camCb.buf.Load4(camCb.base + 416u));
    float4 pvp1 = asfloat(camCb.buf.Load4(camCb.base + 432u));
    float4 pvp2 = asfloat(camCb.buf.Load4(camCb.base + 448u));
    float4 pvp3 = asfloat(camCb.buf.Load4(camCb.base + 464u));
    float4 prevClip = prevWorldPos.x * pvp0 + prevWorldPos.y * pvp1 + prevWorldPos.z * pvp2 + pvp3;

    RawBuf jitterBuf   = open_raw(tabB, FOLIAGE_JITTER_OFF);
    float2 jitterScale = asfloat(jitterBuf.buf.Load2(jitterBuf.base + 68u));

    o.uv        = float4(uv.x, uv.y, 1.0f, 1.0f);
    o.worldN    = worldN;
    o.instAlpha = instAlpha;
    o.viewPos   = viewPos;
    o.worldT    = worldT;
    o.worldB    = worldB;
    o.worldPos  = curWorldPos;
    o.matBranch = instId | ((branchIdx << 16) & 0x00ff0000u);
    o.color1    = float4(instTint, tintA * vtxAlpha);
    o.prevPos   = float4(prevClip.x * 0.5f * jitterScale.x,
                         prevClip.y * -0.5f * jitterScale.y,
                         prevClip.z,
                         prevClip.w);
#endif
#if FOLIAGE_SHADOW
    verts[tid].pos = o.pos;
    verts[tid].uv = o.uv;
#if FOLIAGE_FLUTTER
    verts[tid].color.w = o.color.w;
#endif
#else
    verts[tid].pos        = o.pos;
    verts[tid].uv.xy      = o.uv.xy;
    verts[tid].worldN     = o.worldN;
    verts[tid].instAlpha  = o.instAlpha;
    verts[tid].viewPos    = o.viewPos;
    verts[tid].worldT     = o.worldT;
    verts[tid].worldB     = o.worldB;
    verts[tid].worldPos   = o.worldPos;
    verts[tid].color1     = o.color1;
    verts[tid].prevPos.xyw = o.prevPos.xyw;
#endif
}
