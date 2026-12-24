// CS_ComputeLuminanceBilateralGrid: a column of the exposure's bilateral grid for each 64 x 64 pixels of the picture, 32
// bins over the range of log2 of the luminance: the weight of the pixels in the bin, and the sum of their log2 luminance.
//
// The console gives each of 64 lanes a histogram of its own in group memory (32 bins; two 16-bit sums a dword: the
// pixel's place in the range above, its weight below, both times 512) and 64 pixels, 8 apart; then 32 lanes add up the
// 64 histograms, a bin a lane. The translation (0.37 ms on a GTX 1650 at 1920 x 1080) does so with the console's memory
// layout, lane * 32 + bin, and two barriers around each of the 64 pixels. Neighbouring pixels mostly fall into the same
// bin, so the 32 lanes of a host wave then address the same bank of group memory and are served one after another.
//
// Here a bin's 64 dwords lie together, each bin's turned by one more than the last's (`cell`): lanes that write the same
// bin, and the 32 lanes that add the bins up, each address a bank of their own. No barrier stands in the loop (a lane
// writes its own histogram only), and a lane has the samples of two pixels under way at once. The sums stay atomic: with
// plain loads and stores this driver lost some of the four additions a lane makes in one round.
//
// Written for a run without the dark screen edges (`dark_edges` off): it follows the translation without the screen
// gradient in front of the luminance. Its name is no program's: `shader_replace::without_edges` gives it to
// fd46520032208bed in such a run, and with the gradient on the translation runs. It adds in the translation's order: the histogram of the pixel (x, y) of an 8 x 8 block is the (x + 8 y)th.
#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; }; // ud[1].x table 0, .y table 1

SamplerState linear_clamp : register(s0, space0);

static const uint LANES = 64u, BINS = 32u, AT_ONCE = 2u;
groupshared uint hist[BINS * LANES];
uint cell(uint bin, uint lane) { return bin * LANES + ((lane + bin) & (LANES - 1u)); }

[numthreads(64, 1, 1)]
void main(uint3 gid : SV_GroupID, uint lane : SV_GroupIndex)
{
    const uint t0 = ud[1].x, t1 = ud[1].y;
    const Texture2D<float4> scene = tex(list_word(t1, 32u)), bloom = tex(list_word(t1, 64u));
    const float2 limits = tex(list_word(t1, 0u)).Load(int3(4, 0, 0)).yz; // the least and the greatest luminance
    const uint e_exposure = list_word(t0, 128u);
    const float exposure = asfloat(raw_view(e_exposure).Load(raw_base(e_exposure)));

    const uint e = list_word(t1, 128u), cb = cbv_base(e);
    const ByteAddressBuffer c = raw_view(e);
    const float2 mix = asfloat(c.Load2(cb));               // of the bloom: always, and by the vignette
    const float4 middle_scale = asfloat(c.Load4(cb + 16u)); // of the vignette
    const float strength = asfloat(c.Load(cb + 44u));
    const float4 turn = asfloat(c.Load4(cb + 48u));
    const float inner = asfloat(c.Load(cb + 64u)), slope = asfloat(c.Load(cb + 76u));
    const float4 sizes = asfloat(c.Load4(cb + 240u));
    const float2 texel = sizes.xy;
    const uint2 size = asuint(sizes.zw);
    const bool mixed = asuint(mix.x) != 0u, vignette = asuint(strength) != 0u;

    const float log_min = log2(1e-8f + limits.x);
    const float range = max(1e-8f, log2(1e-8f + limits.y) - log_min);

    for (uint b = 0u; b < BINS; b++) hist[cell(b, lane)] = 0u;

    const uint2 first = gid.xy * 64u + uint2(lane & 7u, lane >> 3u);
    [loop] for (uint k = 0u; k < 64u; k += AT_ONCE)
    {
        float3 colour[AT_ONCE];
        bool inside[AT_ONCE];
        uint i;
        [unroll] for (i = 0u; i < AT_ONCE; i++)
        {
            const uint n = k + i;
            const uint2 p = first + uint2(n & 7u, n >> 3u) * 8u;
            const float2 centre = 0.5f + float2(p), uv = texel * centre;
            inside[i] = size.x > p.x && size.y > p.y;
            colour[i] = 0.0f;
            if (inside[i]) colour[i] = scene.SampleLevel(linear_clamp, uv, 0.0f).rgb;
            if (inside[i] && mixed)
            {
                float v = 0.0f;
                if (vignette)
                {
                    const float dy = mad(texel.y, centre.y, -middle_scale.y), dx = uv.x - middle_scale.x;
                    const float a = middle_scale.w * mad(turn.w, dy, turn.z * dx);
                    const float d = middle_scale.z * mad(turn.y, dy, turn.x * dx);
                    const float w = max(0.0f, slope * mad(d, d, mad(a, a, -inner)));
                    v = 1.0f > w ? 1.0f - exp2(-10.0f * w) : (0.0f < w - 1.0f ? exp2(10.0f * (w - 2.0f)) : 0.0f) + 0.99804997f;
                    v = strength * v;
                }
                const float3 glow = bloom.SampleLevel(linear_clamp, uv, 0.0f).rgb;
                colour[i] = mad(glow - colour[i], saturate(mad(saturate(v), mix.y, mix.x)), colour[i]);
            }
        }
        [unroll] for (i = 0u; i < AT_ONCE; i++)
        {
            if (!inside[i]) continue;
            const float3 q = exposure * colour[i];
            const float lum = min(max(limits.x, mad(0.0721f, q.b, mad(0.2125f, q.r, 0.7154f * q.g))), limits.y);
            const float place = mul_leg(1.0f / range, log2(1e-8f + lum) - log_min); // in the range, 0 to 1
            const float at = 31.0f * saturate(place), part = fract(at), rest = 1.0f - part;
            const uint bin = min(31u, uint(at)), next = min(31u, bin + 1u);
            const float sum = 512.0f * place;
            InterlockedAdd(hist[cell(bin, lane)], uint(sum * rest) << 16u | (uint(512.0f * rest) & 0xffffu));
            InterlockedAdd(hist[cell(next, lane)], uint(sum * part) << 16u | (uint(512.0f * part) & 0xffffu));
        }
    }
    GroupMemoryBarrierWithGroupSync();
    if (lane >= BINS) return;

    precise float per_range = 1.0f / range;
    precise float back = 1.0f / per_range;
    float weight = 0.0f, logs = 0.0f;
    [loop] for (uint h = 0u; h < LANES; h++)
    {
        const uint v = hist[cell(lane, h)];
        const float n = float(v & 0xffffu);
        precise float low = mul_leg(0.001953125f * n, log_min);
        weight = mad(0.001953125f, n, weight);
        logs = mad(mad(low, per_range, 0.001953125f * float(v >> 16u)), back, logs);
    }
    RWTexture3D<float4> grid = ResourceDescriptorHeap[min(list_word(t1, 96u), NULL_SLOT)];
    grid[uint3(gid.xy, lane)] = float4(logs, weight, logs, logs);
}
