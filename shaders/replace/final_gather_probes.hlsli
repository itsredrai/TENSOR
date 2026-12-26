// What the two final gathers of the screen probes share (2dc364df5d3278b8 and 940c2635dc1312f4): the search for a pixel's
// probes, and the light of those it kept. The includer has raw_off(), reconstruct_ray() and decode_norm8x3().
//
// On a TU117 these programs pay for raw loads whose address differs from lane to lane, and little for arithmetic (all
// savings of arithmetic together gave 2 %; 16 bytes of a probe's harmonics read instead of the 56 gave 8 %). Hence:
// - the probes in the first layer of the four cells around the pixel are read together, before the search walks over them;
// - the search is one loop over probes, not a loop over layers inside a loop over cells: a lane whose cell has one layer
//   goes on to its next cell while another lane is still at the layers of its own;
// - with HARMONICS_ONCE_A_WAVE 1 the 56 bytes of a probe's harmonics are read by one lane and handed to all that want them.
// The arithmetic, its order, and so the random choice of the probes are those of the programs before.
//
// With HELD_LIGHT 1 (2dc364df5d3278b9 and 940c2635dc1312f5, loaded in place of the two with `LARP_HELD_LIGHT` where no ray
// finds anything) the light of the probes is not read up to HELD_TO away: there the layer's estimate of the diffuse light
// holds it to the estimate's own luma and then takes the greater of the two (`raise` in crates/larp-gpu/src/ambient.rs), so
// that all it could add was its tint. Farther off it is read: shaded towers showed the sky's blue in it (3 to 4 of 255).
// The probe drawn stays everywhere, for the reflections, the marks of the pixel and the half-size light.
#ifndef HELD_LIGHT
#define HELD_LIGHT 0
#endif
#ifndef HELD_TO
#define HELD_TO 60.0f
#endif
#if HELD_LIGHT
#define LIGHT_READ(linearZ) ((linearZ) > HELD_TO)
#define LIGHT_SHARE(linearZ) saturate(((linearZ) - HELD_TO) * 0.05f) // all of it from 20 behind HELD_TO on: no line on a wall
#else
#define LIGHT_READ(linearZ) true
#define LIGHT_SHARE(linearZ) 1.0f
#endif
#ifndef SLOTS_KEPT
#define SLOTS_KEPT(linearZ) LIGHT_READ(linearZ) // whether the four probes are noted: who reads their light needs them
#endif

#ifndef LARP_FINAL_GATHER_PROBES_INCLUDED
#define LARP_FINAL_GATHER_PROBES_INCLUDED

struct Picked
{
    int4   idx;    // the four probes kept, from x on; -1 where none
    float4 weight; // of idx; 0 where none
    uint4  place;  // of idx: column | row << 10 | layer << 20
    float  sum;    // of the weights of all probes met; 0: none fits
    int    one;    // the probe drawn by weight; if none fits the best of those met, -1 if none was met
};

float hash24_to_unit(uint seed)
{
    uint h = seed & 16777215u;
    h = h * 12616645u + 1013904223u;
    h ^= (h >> 12u);
    h = (h & 16777215u) * 12616645u + 1289706101u;
    h ^= (h >> 12u);
    h = (h & 16777215u) * 12616645u + 1640531513u;
    h = (h & 16777215u) ^ (h >> 12u);
    return (float)h * 5.96046448e-08f;
}

Picked pick_probes(ByteAddressBuffer probes, uint base, int maxLayers, uint gridW, uint gridH, float2 gridPos,
    float3 N, float negPlaneD, float linearZ, float invLinearZ, uint noiseBits, float4 cam8, float4 cam24, float3 cam40, float4 cam68)
{
    Picked p;
    p.idx = -1; p.weight = 0.0f; p.place = 0u; p.sum = 0.0f; p.one = -1;
    if (maxLayers <= 0)
    {
        return p;
    }

    const int    maxX = (int)gridW - 1, maxY = (int)gridH - 1;
    const uint   stride = gridW * gridH;
    const float2 gridSizeF = float2((float)gridW, (float)gridH);
    const float  invSafeZ = 1.0f / max(9.99999975e-06f, linearZ);
    const int    layerCap = min(maxLayers, 4096);

    // The four cells around the pixel, in the order A A, B A (rows first), A B, B B.
    const int2 cell = int2(gridPos - 0.5f);
    const uint colA = (uint)clamp(cell.x, 0, maxX), colB = (uint)clamp(cell.x + 1, 0, maxX);
    const uint rowA = (uint)clamp(cell.y, 0, maxY), rowB = (uint)clamp(cell.y + 1, 0, maxY);
    const uint3 ahead0 = probes.Load3(base + (rowA * gridW + colA) * 12u);
    const uint3 ahead1 = probes.Load3(base + (rowB * gridW + colA) * 12u);
    const uint3 ahead2 = probes.Load3(base + (rowA * gridW + colB) * 12u);
    const uint3 ahead3 = probes.Load3(base + (rowB * gridW + colB) * 12u);

    int   bestIdx = -1, drawn = -1, layer = 0;
    float best = 0.0f;
    uint  pass = 0u, col = colA, row = rowA;
    [loop]
    for (;;)
    {
        const uint probe = (uint)layer * stride + row * gridW + col;
        uint3 raw = (pass & 2u) != 0u ? ((pass & 1u) != 0u ? ahead3 : ahead2) : ((pass & 1u) != 0u ? ahead1 : ahead0);
        [branch]
        if ((layer != 0) | (pass >= 4u))
        {
            raw = probes.Load3(base + probe * 12u);
        }

        const float pZ = asfloat(raw.y);
        bool deeper = false;
        if (!(pZ < 0.0f))
        {
            deeper = ((raw.x & 0x80000000u) != 0u) & (layer + 1 < layerCap);

            const float2 pUV  = (float2(raw.x & 8191u, (raw.x >> 13u) & 8191u) + 0.5f) * cam68.zw;
            const float2 pNdc = float2(mad(pUV.x, 2.0f, -1.0f), mad(pUV.y, -2.0f, 1.0f));
            const float3 pPos = reconstruct_ray(pNdc, cam8, cam24, cam40) * pZ;
            const float3 pN   = decode_norm8x3(raw.z);

            const float2 dGrid    = mad(gridSizeF, pUV, -gridPos);
            const float  wSpatial = exp2(-2.88539004f * dot(dGrid, dGrid));
            const float  ndot     = max(0.0f, dot(pN, N));
            const float  pPlaneD  = abs(dot(pPos, N) + negPlaneD) * invLinearZ;
            const float  wPlane   = exp2(-500000.0f * (pPlaneD * pPlaneD));
            const float  absDz    = abs(pZ - linearZ);
            const float  wDepth   = saturate(mad(-1.33333337f, absDz * invSafeZ, 1.0f));
            const float  w        = ((ndot * ndot) * wSpatial) * wPlane * wDepth;

            const float score = max(0.5f, ndot) / (absDz + 1.0f);
            if (score > best)
            {
                best = score;
                bestIdx = (int)probe;
            }

            if (w > 0.0f)
            {
                p.sum += w;
                const float u = hash24_to_unit(probe + noiseBits);
                if (u < (w / p.sum))
                {
                    drawn = (int)probe;
                }

                uint  minSlot = 0u;
                float minW    = p.weight.x;
                if (p.weight.y < minW) { minSlot = 1u; minW = p.weight.y; }
                if (p.weight.z < minW) { minSlot = 2u; minW = p.weight.z; }
                if (p.weight.w < minW) { minSlot = 3u; minW = p.weight.w; }
                if (SLOTS_KEPT(linearZ) && exp2(log2(u) / w) > minW)
                {
                    p.idx    = select(uint4(0u, 1u, 2u, 3u) == minSlot, (int)probe, p.idx);
                    p.weight = select(uint4(0u, 1u, 2u, 3u) == minSlot, w, p.weight);
                    p.place  = select(uint4(0u, 1u, 2u, 3u) == minSlot, col | row << 10u | (uint)layer << 20u, p.place);
                }
            }
        }

        if (deeper)
        {
            ++layer;
            continue;
        }
        // The next cell: after the four, only if nothing was found, the two nearest neighbours of the cell the place is in.
        ++pass;
        layer = 0;
        col = (pass & 2u) != 0u ? colB : colA;
        row = (pass & 1u) != 0u ? rowB : rowA;
        [branch]
        if (pass >= 4u)
        {
            if ((pass == 6u) | (p.sum != 0.0f))
            {
                break;
            }
            const int2   own  = int2(gridPos);
            const float2 rest = (0.5f - gridPos) + floor(gridPos);
            const int    stepX = select(rest.x < 0.0f, -1, select(rest.x > 0.0f, 1, 0));
            const int    stepY = select(rest.y < 0.0f, -1, select(rest.y > 0.0f, 1, 0));
            col = (uint)clamp(own.x + (pass == 4u ? stepX : 0), 0, maxX);
            row = (uint)clamp(own.y + (pass == 4u ? 0 : stepY), 0, maxY);
        }
    }
    p.one = select(drawn != -1, drawn, bestIdx);
    return p;
}

struct SHBasis
{
    float b0, b1, b2, b3, b4, b5, b6, b7, b8;
};

// A probe's harmonics as they lie: nine terms of three colours in half floats.
struct SHWords
{
    uint4 u0, u1, u2;
    uint2 u3;
};

SHWords load_probe_sh(ByteAddressBuffer shBuf, uint at)
{
    SHWords s;
    s.u0 = shBuf.Load4(at);
    s.u1 = shBuf.Load4(at + 16u);
    s.u2 = shBuf.Load4(at + 32u);
    s.u3 = shBuf.Load2(at + 48u);
    return s;
}

float3 eval_probe_sh(SHWords s, SHBasis b)
{
    float3 r0 = float3(f16tof32(s.u0.x),        f16tof32(s.u0.x >> 16u), f16tof32(s.u0.y));
    float3 r1 = float3(f16tof32(s.u0.y >> 16u), f16tof32(s.u0.w >> 16u), f16tof32(s.u1.y >> 16u));
    float3 r2 = float3(f16tof32(s.u0.z),        f16tof32(s.u0.z >> 16u), f16tof32(s.u0.w));
    float3 r3 = float3(f16tof32(s.u1.x),        f16tof32(s.u1.x >> 16u), f16tof32(s.u1.y));
    float3 r4 = float3(f16tof32(s.u1.z),        f16tof32(s.u1.z >> 16u), f16tof32(s.u1.w));
    float3 r5 = float3(f16tof32(s.u2.x),        f16tof32(s.u2.x >> 16u), f16tof32(s.u2.y));
    float3 r6 = float3(f16tof32(s.u2.z),        f16tof32(s.u2.z >> 16u), f16tof32(s.u2.w));
    float3 r7 = float3(f16tof32(s.u1.w >> 16u), f16tof32(s.u2.y >> 16u), f16tof32(s.u2.w >> 16u));
    float3 r8 = float3(f16tof32(s.u3.x),        f16tof32(s.u3.x >> 16u), f16tof32(s.u3.y));

    float3 acc = r0 * b.b0;
    acc = mad(r1, b.b1, acc);
    acc = mad(r2, b.b2, acc);
    acc = mad(r3, b.b3, acc);
    acc = mad(r4, b.b4, acc);
    acc = mad(r5, b.b5, acc);
    acc = mad(r6, b.b6, acc);
    acc = mad(r7, b.b7, acc);
    acc = mad(r8, b.b8, acc);
    return max(0.0f, acc);
}

// The light of the probes kept by weight, each brought down by a root above 1; of p.one where none was kept.
float3 probes_light(ByteAddressBuffer shBuf, uint base, Picked p, SHBasis b, uint gridW, uint gridH)
{
    const bool4 kept  = p.weight > 0.0f;
    const bool  alone = !any(kept);
    float3 sum = 0.0f;
    float  all = 0.0f;

#if HARMONICS_ONCE_A_WAVE
    // The pixels of a wave keep the probes of a few cells. The window of 4 x 4 cells and 2 layers from the least column and
    // row on has 32 places, one a lane: the lane of that number reads the probe if anybody wants it. Whoever wants another,
    // and everybody in a wave with lanes gone, reads for himself.
    const uint4 col = p.place & 1023u, row = (p.place >> 10u) & 1023u, layer = p.place >> 20u;
    const uint4 colWant = select(kept, col, 1023u), rowWant = select(kept, row, 1023u);
    const uint  col0 = WaveActiveMin(min(min(colWant.x, colWant.y), min(colWant.z, colWant.w)));
    const uint  row0 = WaveActiveMin(min(min(rowWant.x, rowWant.y), min(rowWant.z, rowWant.w)));
    const uint4 dx = col - col0, dy = row - row0;
    const bool4 near = kept & (dx < 4u) & (dy < 4u) & (layer < 2u);
    const uint4 lane = (dx + 4u * dy + 16u * layer) & 31u;
    const uint4 bits = select(near, 1u << lane, 0u);
    const uint  want = WaveActiveBitOr(bits.x | bits.y | bits.z | bits.w), me = WaveGetLaneIndex();
    const bool  full = (WaveActiveCountBits(true) == 32u) & (max(gridW, gridH) <= 1024u);
    SHWords mine = (SHWords)0;
    [branch]
    if (full & (((want >> me) & 1u) != 0u))
    {
        const uint probe = (me >> 4u) * (gridW * gridH) + (row0 + ((me >> 2u) & 3u)) * gridW + col0 + (me & 3u);
        mine = load_probe_sh(shBuf, base + probe * 56u);
    }
#endif

    [loop]
    for (uint k = 0u; k < 4u; ++k)
    {
        const bool wanted = kept[k] | (alone & (k == 0u));
#if HARMONICS_ONCE_A_WAVE
        [branch]
        if (!WaveActiveAnyTrue(wanted)) // the slots fill from the first on
        {
            break;
        }
        SHWords words = (SHWords)0;
        [branch]
        if (full)
        {
            const uint from = lane[k];
            words.u0 = WaveReadLaneAt(mine.u0, from);
            words.u1 = WaveReadLaneAt(mine.u1, from);
            words.u2 = WaveReadLaneAt(mine.u2, from);
            words.u3 = WaveReadLaneAt(mine.u3, from);
        }
        [branch]
        if (wanted & !(near[k] & full))
        {
            words = load_probe_sh(shBuf, raw_off(base, asuint(alone ? p.one : p.idx[k]) * 56u));
        }
#endif
        [branch]
        if (wanted)
        {
#if !HARMONICS_ONCE_A_WAVE
            const SHWords words = load_probe_sh(shBuf, raw_off(base, asuint(alone ? p.one : p.idx[k]) * 56u));
#endif
            const float3 rgb = eval_probe_sh(words, b);
            if (alone)
            {
                sum = rgb;
            }
            else
            {
                sum = mad(select(rgb > 1.0f, sqrt(rgb), rgb), p.weight[k], sum);
                all += p.weight[k];
            }
        }
    }
    if (alone)
    {
        return sum;
    }
    sum /= all;
    return select(sum > 1.0f, sum * sum, sum);
}

#endif
