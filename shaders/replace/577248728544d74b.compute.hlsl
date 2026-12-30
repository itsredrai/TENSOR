// CS_ApplyCombinedDeferred: puts the half-size picture of the marched volumes (light and transmittance) over the lit
// scene. Each pixel takes four half-size texels around it, moved by noise, whose depth agrees with its own; if none does,
// up to four of nine neighbours; if none of those does, the froxel volumes. Then the exposures, the skin's or hair's
// share for some materials, and the blend with the scene in place.
//
// The translation (0.33 ms of a frame at 1120 x 624 on a GTX 1650) runs every branch on every lane and passes the
// coordinates of 42 samples between lanes for their derivatives. Here a pixel runs its own branches. The console's two
// copies of the code (pixels outside the mask, and masked pixels the second depth lies behind) are one.
//
// The samples with derivatives read three half-size textures at the nearest texel (a point sampler, also between
// levels): depth, light and transmittance as the ray march writes them, one level each. They are read at level 0.
//
// TENSOR: in a room the light laid on can be held to the light around (`room_air`). With the console's rays gone, what
// the fog scatters there has parts that no wall stops (the glow of the city in gather_classified.hlsli has no shadow and
// asks for no roof). That these are the veil seen in rooms is not proven. The layer says how far the camera is in a room
// (`LARP_ROOM_AIR`, `room_air` in larp-gpu's ambient.rs); without that word the program does what the console's does.
#include "screen_views.hlsli"

// ud[1].x table 0, .y table 1. The layer's, not the console's: .z the share of the hold (upper 16 bits, 65535: whole) and
// its multiple (lower, in 256ths), .w the same with every bit turned. A bind writes zeros where it has nothing to say: nothing
// is held then.
cbuffer UserData : register(b0, space0) { uint4 ud[2]; };

SamplerState linear_clamp : register(s0, space0);
SamplerState point_clamp : register(s1, space0);

Texture2D<uint4> utex(uint e) { Texture2D<uint4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture3D<float4> tex3(uint e) { Texture3D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2DArray<float4> tex_array(uint e) { Texture2DArray<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }

// mul_leg of four: a half-size depth of infinity has the share 0 and agrees, as on the console; inf * 0 would not.
float4 mul_leg4(float4 a, float4 b) { return select(or(a == 0.0f, b == 0.0f), 0.0f, a * b); }

// The fog's light at a pixel `far_off` away, held to what fog as thick as this can scatter in the light around: `times` x
// that light x what the fog hides (1 - T). The light around is the volume of the probes that particles and the march take
// (table 0, 0x9e0; its depth from the grid's 0x400 and 0x3f4, as gather_classified.hlsli has them), which ambient.rs
// has held to the room's light near the eye and to that of the surfaces seen farther off, so the haze behind a window
// keeps the light of the street. Past the volume, and where it holds nothing, the light stays.
float3 room_air(float3 light, float3 through, float2 uv, float far_off, uint t0)
{
#ifdef ROOM_AIR_TRIAL // for LARP_SHADER_AB without the layer's word: held everywhere, to so many times the light
    const float share = 1.0f, times = ROOM_AIR_TRIAL;
#else
    if (ud[1].z == 0u || ud[1].w != ~ud[1].z) return light;
    const float share = float(ud[1].z >> 16u) / 65535.0f, times = float(ud[1].z & 0xffffu) / 256.0f;
#endif
    const uint e_grid = list_word(t0, 0x100u), b_grid = raw_base(e_grid);
    const float2 g = asfloat(raw_view(e_grid).Load2(b_grid + 0x400u));
    const uint slices = max(1u, raw_view(e_grid).Load(b_grid + 0x3f4u));
    const float t = g.x * log2(mad(g.y, far_off, 1.0f));
    if (!(t < 1.0f)) return light;
    const float3 weigh = float3(0.2126f, 0.7152f, 0.0722f);
    const float around = dot(tex3(list_word(t0, 0x9e0u)).SampleLevel(linear_clamp, float3(uv, max(0.0f, t - 1.0f / float(slices))), 0.0f).rgb, weigh);
    const float has = dot(light, weigh), most = times * around * saturate(1.0f - dot(through, weigh));
    if (!(around > 0.0f) || !(has > most)) return light;
    return light * lerp(1.0f, most / has, share);
}

static const float2 NEAR[9] = { float2(-1, 1), float2(1, 1), float2(1, -1), float2(-1, -1), float2(-1, 0), float2(0, 1), float2(1, 0), float2(0, -1), float2(0, 0) };

[numthreads(8, 8, 1)]
void main(uint2 p : SV_DispatchThreadID)
{
    const uint t0 = ud[1].x, t1 = ud[1].y;
    const uint e_view = list_word(t1, 0x0u), e_mask = list_word(t0, 0x120u), e_frame = list_word(t0, 0xca0u);
    const ByteAddressBuffer view = raw_view(e_view), mask = raw_view(e_mask), frame = raw_view(e_frame);
    const uint b_view = raw_base(e_view), b_mask = raw_base(e_mask), b_frame = cbv_base(e_frame);

    const float2 uv = asfloat(view.Load2(b_view + 0x4cu)) * (float2(p) + 0.5f);
    const uint2 mask_size = mask.Load2(b_mask + 0x384u);
    const int3 mask_at = int3(min(mask_size + 0xffffffffu, uint2(p.x, p.y >> 4u)), 0);
    const uint bit = 1u << (p.y & 15u);
    const uint masked = utex(list_word(t0, 0x8e0u)).Load(mask_at).x & bit;
    const float2 to_linear = asfloat(frame.Load2(b_frame + 0x1a8u));
    const float depth = tex(list_word(t1, 0x20u)).Load(int3(p, 0)).x;
    const float lin = to_linear.x * (1.0f / ((to_linear.y + 1.0f) - depth));
    const bool sky = 0.0f >= depth;

    float3 light = 0.0f, through = 1.0f;
    bool covered = masked == 0u;
    if (!covered)
    {
        const float2 to_linear2 = asfloat(view.Load2(b_view + 0x8u));
        const float depth2 = tex(list_word(t1, 0xa0u)).Load(int3(p, 0)).x;
        covered = !(to_linear2.x * (1.0f / ((to_linear2.y + 1.0f) - depth2)) > lin);
    }
    if (covered)
    {
        const Texture2D<float4> half_through = tex(list_word(t1, 0x60u)), half_depth = tex(list_word(t1, 0x80u));

        // how far the taps go: less where the volume is thin or near
        const float4 gathered = half_through.GatherAlpha(linear_clamp, uv);
        const Texture2DArray<float4> noise = tex_array(list_word(t0, 0x960u));
        const uint2 cell = p & 63u;
        const float2 n = float2(noise.Load(int4(cell, 0, 0)).x, noise.Load(int4(cell.yx, 0, 0)).x);
        const float phase = float(mask.Load(b_mask + 0x5f0u) & 15u);
        const float2 spread = asfloat(frame.Load2(b_frame + 0x4f0u));
        const float3 far = asfloat(frame.Load3(b_frame + 0x500u));
        const float4 g = mad(3.0f, gathered, 1.0f);
        const float open = min(3.0f, max(max(max(g.x, g.y), g.z), g.w) - 1.0f);
        const float wide = mad(far.x - spread.y, saturate(mad(lin, far.y, far.z)), spread.y - spread.x);
        const float reach = mad(wide, mad(-0.33333334f, open, 1.0f), spread.x);
        const float2 texel = asfloat(frame.Load2(b_frame + 0x1b0u));
        const float2 turned = float2(fract(mad(0.61803401f, phase, n.x)), fract(mad(0.61803401f, phase, n.y)));
        precise const float2 away = texel * (turned * reach); // in this order, as the console: a tap must not change its texel

        // the depth to compare with: for the sky, where the pixel's ray meets the sphere the volumes lie in
        float ref = lin;
        if (sky)
        {
            const uint e_sky = list_word(t1, 0xe0u);
            const float height = asfloat(raw_view(e_sky).Load(cbv_base(e_sky) + 0xc8u));
            const float radius = asfloat(frame.Load(b_frame + 0x91cu));
            const float3 row0 = asfloat(view.Load3(b_view + 0x10u)), row1 = asfloat(view.Load3(b_view + 0x1cu)), row2 = asfloat(view.Load3(b_view + 0x28u));
            const float sy = mad(uv.y, -2.0f, 1.0f), sx = mad(uv.x, 2.0f, -1.0f);
            const float up = ((radius + 1.0f) + max(height, 0.0f)) - height, twice = radius + radius;
            const float c = mad(up, up, -(radius * radius));
            const float dx = mad(row0.x, sx, mad(sy, row0.y, row0.z)), dz = mad(row2.x, sx, mad(sy, row2.y, row2.z)), dy = mad(row1.x, sx, mad(sy, row1.y, row1.z));
            const float b = mad(up, dz, up * dz);
            const float a = mad(dz, dz, mad(dx, dx, dy * dy));
            const float root = mad(b, b, (-4.0f * a) * c);
            float first = -1.0f, second = -1.0f;
            if ((a < 0.0f || a > 0.0f) && 0.0f <= root)
            {
                const float s = sqrt(root), over = 1.0f / (a + a);
                first = (-b - s) * over;
                second = (s - b) * over;
            }
            ref = (0.0f > first && 0.0f > second) ? twice : min(min(twice, first), second);
        }

        // the four taps
        const float2 lo = mad(float2(-0.5f, -0.5f), away, uv), hi = mad(float2(0.5f, 0.5f), away, uv);
        const float2 taps[4] = { float2(lo.x, hi.y), hi, float2(hi.x, lo.y), lo };
        const float4 d = float4(half_depth.SampleLevel(point_clamp, taps[0], 0.0f).x, half_depth.SampleLevel(point_clamp, taps[1], 0.0f).x,
            half_depth.SampleLevel(point_clamp, taps[2], 0.0f).x, half_depth.SampleLevel(point_clamp, taps[3], 0.0f).x);
        const float limit = asfloat(view.Load(b_view + 0x38u));
        float4 off = abs(d - ref);
        if (limit < ref) off = select(limit >= d, off, 0.0f);
        const bool4 agrees = 0.25f > mul_leg4(off, 1.0f / max(0.0000099999997f, d));

        const Texture2D<float4> half_light = tex(list_word(t1, 0x40u));
        const uint e_exposure = list_word(t0, 0xc0u), b_exposure = raw_base(e_exposure);
        const float2 exposure = asfloat(raw_view(e_exposure).Load2(b_exposure));
        float count = 0.0f;
        float3 sum_light = 0.0f, sum_through = 0.0f;
        if (any(agrees))
        {
            [unroll] for (uint i = 0u; i < 4u; i++)
                if (agrees[i])
                {
                    count = 1.0f + count;
                    sum_light = half_light.SampleLevel(point_clamp, taps[i], 0.0f).rgb + sum_light;
                    sum_through = half_through.SampleLevel(point_clamp, taps[i], 0.0f).rgb + sum_through;
                }
        }
        else
        {
            [loop] for (uint i = 0u; i < 9u; i++)
            {
                const float2 at = mad(texel, NEAR[i], uv);
                const float e = half_depth.SampleLevel(point_clamp, at, 0.0f).x;
                if (!(0.25f > mul_leg(abs(e - ref), 1.0f / max(0.0000099999997f, e)))) continue;
                count = 1.0f + count;
                sum_light = half_light.SampleLevel(point_clamp, at, 0.0f).rgb + sum_light;
                sum_through = half_through.SampleLevel(point_clamp, at, 0.0f).rgb + sum_through;
                if (count == 4.0f) break;
            }
        }
        if (0.0f < count)
        {
            const float per = 1.0f / count;
            light = sum_light * per;
            through = sum_through * per;
        }
        else
        {
            const uint e_froxels = list_word(t0, 0x100u), b_froxels = raw_base(e_froxels);
            const float range = asfloat(raw_view(e_froxels).Load(b_froxels + 0x240u));
            const float2 slices = asfloat(raw_view(e_froxels).Load2(b_froxels + 0x250u));
            const float slice = slices.x * log2(mad(saturate(mul_leg(ref, 1.0f / range)), slices.y, 1.0f));
            light = exposure.y * tex3(list_word(t0, 0x9c0u)).SampleLevel(point_clamp, float3(uv, slice), 0.0f).rgb;
            through = tex3(list_word(t0, 0x4c0u)).SampleLevel(point_clamp, float3(uv, slice), 0.0f).rgb;
        }
        light = exposure.y * (exposure.x * light);
        light = room_air(light, through, uv, ref, t0);

        // some materials show less of the volume in front of them
        const float4 less = asfloat(frame.Load4(b_frame + 0xb80u));
        if (!sky && less.x > 0.0f)
        {
            const float2 packed = tex(list_word(t0, 0x8a0u)).Load(int3(p, 0)).zw;
            const uint material = (uint(255.0f * packed.y) << 8u) | uint(255.0f * packed.x);
            if (material != 0xffffu)
            {
                const uint e_materials = list_word(t0, 0x200u), e_kinds = list_word(t0, 0x20u);
                const uint kind = raw_view(e_materials).Load(raw_base(e_materials) + material * 48u + 12u) >> 16u;
                if ((raw_view(e_kinds).Load(raw_base(e_kinds) + kind * 32u + 4u) & 0x8004u) == 4u)
                {
                    const bool other = (utex(list_word(t0, 0x2e0u)).Load(mask_at).x & bit) != 0u;
                    if (other == (masked != 0u))
                    {
                        const float part = mad(less.y - 1.0f, saturate((lin - less.z) * (1.0f / max(0.000099999997f, less.w - less.z))), 1.0f);
                        light *= mad(-part, less.x, 1.0f);
                        through = mad(less.x * part, 1.0f - through, through);
                    }
                }
            }
        }
    }

    RWTexture2D<float4> scene = ResourceDescriptorHeap[min(list_word(t1, 0xc0u), NULL_SLOT)];
    const float4 under = scene[p];
    const float luma = mad(0.072099999f, light.b, mad(0.21250001f, light.r, 0.71539998f * light.g));
    scene[p] = float4(mad(under.rgb, through, light), mad(under.a, max(max(through.r, through.g), through.b), luma));
}
