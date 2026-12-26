// CS_TemporalResolve2_Opaque_FrameStatistics: the traced reflections resolved over time. A pixel's own colour, or the
// weighted mean of 5 x 5 half-size pixels, is mixed with last frame's at the place the reflection was seen: of three
// places (the reflected point behind a bent mirror, the pixel's own motion, the ray's end) the one that fits its line of
// sight best. Beside the colour a word with the kind of surface, an age and a spread is kept, and the 8 x 8 blocks go to a
// list with a bit that says whether any pixel in them needs more work.
//
// The translation (0.12 to 0.17 ms of a frame at 1120 x 624 on a GTX 1650) fills the window in a loop, passes the four
// pixels' normals and positions between lanes one component at a time, and writes the choice of the place out three times.
// Here a pixel is a thread with branches of its own, and what neighbours need goes through group memory at one barrier.
// As on the console the small pictures must be exactly half the size: else the 5 x 5 leaves the 8 x 8 window.
//
// With JUMPS_WAIT 1 (71883e40620a567b, loaded in its place where the card traces no rays) one thing is not the console's: far
// paint believes a jump of its reflection only once it has lasted (`LATE`). There what a ray does not find on the screen it
// finds in the scene; here it gets an estimate, brighter or darker than the road.
#ifndef JUMPS_WAIT
#define JUMPS_WAIT 0
#endif
#include "screen_views.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[3]; }; // ud[1].x table 0, .y table 1; ud[2].z this dispatch's first group

Texture2D<uint4> utex(uint e) { Texture2D<uint4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }

#define LATE 0.9f // of the past, for the three frames in which a jump is not believed
#define LATE_FROM 9.0f // metres: the own car, whose mirror is looked at, stays as it was
#define LATE_LEAST 0.02f // of the brightest

groupshared float win_y[64], win_co[64], win_cg[64], win_x_at[64], win_y_at[64]; // by columns: column * 8 + row
groupshared float3 quad_n[64], quad_p[64];
groupshared uint quad_ok[64];
groupshared uint changed;

float luminance(float3 v) { return mad(0.072099999f, v.z, mad(0.21250001f, v.x, 0.71539998f * v.y)); }
float med3(float a, float b, float c) { return max(min(a, b), min(max(a, b), c)); }
float to_half(float v) { return f16tof32(f32tof16(v) & 0xffffu); } // without the mask the driver drops the two steps
float3 mul_leg3(float a, float3 b) { return select(or(a == 0.0f, b == 0.0f), 0.0f, a * b); } // 0 times infinity is 0 here
bool lit(float3 v) { return any(abs(v) > 0.0f); } // a NaN is not

// brightness mapped to 0..1, then Y, Co, Cg
float3 to_ycc(float3 v, float scale, float shown)
{
    const float3 s = mul_leg3(scale, v);
    const float both = mul_leg(scale, v.z + v.x), apart = mul_leg(scale, (v.x - v.z) * 0.5f);
    const float k = 1.0f / mad(luminance(s), shown, 1.0f);
    const float g = mul_leg(s.y, k), r = 0.25f * mul_leg(s.x, k);
    return float3(mad(0.25f, mul_leg(k, both), 0.5f * g), mul_leg(apart, k), mad(-0.25f, mul_leg(s.z, k), mad(g, 0.5f, -r)));
}

// three bytes hold a normal's octahedron as two numbers of 12 bits; `z` and `r`: before the length, and one over it
float3 normal_of(float3 bytes, out float z, out float r)
{
    const uint3 q = uint3(bytes * 255.0f);
    const uint w = q.x | q.y << 8u | q.z << 16u;
    const float2 e = mad(0.00048840052f, float2(w & 0xfffu, (w >> 12u) & 0xfffu), -1.0f);
    z = (1.0f - abs(e.x)) - abs(e.y);
    const float t = saturate(-z), x = (0.0f <= e.x ? -t : t) + e.x, y = (0.0f <= e.y ? -t : t) + e.y;
    r = rsqrt(mad(z, z, mad(x, x, y * y)));
    return float3(x * r, y * r, r * z);
}

struct Last { Texture2D<float4> depth, normal; float3 cx, cy, cz; float2 texel; };

// how far `at` in the last frame lies from the line on which the reflection was seen
float miss(int2 at, float3 seen, Last last)
{
    float z, r;
    const float3 n = normal_of(last.normal.Load(int3(at, 0)).xyz, z, r);
    const float d = abs(last.depth.Load(int3(at, 0)).x);
    const float sx = mad((float(at.x) + 0.5f) * 2.0f, last.texel.x, -1.0f), sy = mad(-((float(at.y) + 0.5f) * 2.0f), last.texel.y, 1.0f);
    const float3 q = mad(last.cx, sx, mad(last.cy, sy, last.cz));
    const float k = rsqrt(mad(q.z, q.z, mad(q.x, q.x, q.y * q.y)));
    const float turn = mad(k * q.z, n.z, mad(k * q.x, n.x, (k * q.y) * n.y)) * 2.0f;
    const float3 e = mad(k, q, -(turn * n)), t = mad(d, -q, seen);
    const float far2 = mad(t.z, t.z, mad(t.x, t.x, t.y * t.y));
    return abs(mad(-sqrt(far2), mad(e.z, t.z, mad(e.x, t.x, e.y * t.y)), far2));
}

struct Clip { float4 c0, c1, c2, c3; };
int2 pixel_of(float3 v, Clip m, float2 size)
{
    const float3 c = m.c3.xyw + mad(m.c2.xyw, v.z, mad(m.c1.xyw, v.y, mul_leg3(v.x, m.c0.xyw)));
    const float k = 1.0f / c.z;
    return int2(round(float2(mad(size.x, mad(mul_leg(c.x, k), 0.5f, 0.5f), -0.5f), mad(mad(mul_leg(c.y, k), -0.5f, 0.5f), size.y, -0.5f))));
}
bool inside(int2 at, float2 size) { return all(at > -1) && size.x > float(at.x) && size.y > float(at.y); }

[numthreads(64, 1, 1)]
void main(uint3 gid : SV_GroupID, uint i : SV_GroupIndex)
{
    const uint t0 = ud[1].x, t1 = ud[1].y, group = gid.x + ud[2].z;
    const uint e_frame = list_word(t0, 0x1020u), b = cbv_base(e_frame), e_view = list_word(t1, 0x20u), v = raw_base(e_view);
    const uint e_scale = list_word(t0, 0x2c0u), b_scale = raw_base(e_scale);
    const ByteAddressBuffer frame = raw_view(e_frame), view = raw_view(e_view);
    const Texture2D<float4> depths = tex(list_word(t0, 0xbc0u)), colours = tex(list_word(t1, 0x1a0u));

    // threads go by fours of 2 x 2 pixels
    const Buffer<float4> tiles = ResourceDescriptorHeap[min(list_word(t1, 0x0u), NULL_SLOT)];
    const uint tile = asuint(tiles.Load(min(group >> 2u, 134217727u)).x);
    const int2 p = int2(((i >> 2u) & 3u) * 2u + ((group << 3u) & 8u) + (i & 1u) + (tile & 0xffffu),
        (i >> 4u) * 2u + ((group << 2u) & 8u) + ((i >> 1u) & 1u) + (tile >> 16u));
    const float4 size = asfloat(frame.Load4(b + 0x30u));
    const float2 small = asfloat(frame.Load2(b));
    const float2 uv = size.zw * (float2(p) + 0.5f);
    const int2 half_p = int2(small * uv);
    const float shown = asfloat(frame.Load(b + 0x90u)) * tex(list_word(t0, 0xac0u)).Load(int3(0, 0, 0)).x;
    const float2 scale = asfloat(raw_view(e_scale).Load2(b_scale));

    // one of the 8 x 8 half-size pixels around the block
    const uint ratio = uint(round(size.x * (1.0f / small.x)));
    const int2 corner = int2(uint2(p & ~7) / ratio) - 2;
    {
        const int2 cell = int2(i & 7u, i >> 3u);
        int2 at = int2(clamp(float2(cell + corner), 0.0f, small - 1.0f));
        const uint chosen = asuint(tex(list_word(t1, 0xc0u)).Load(int3(at, 0)).x);
        at *= int(ratio);
        float3 c = 0.0f;
        if (chosen == 0xffffffffu)
        {
            if (abs(depths.Load(int3(at, 0)).x) > 0.0f) c = colours.Load(int3(at, 0)).xyz;
        }
        else
        {
            at += int2((chosen >> 24u) & 1u, (chosen >> 25u) & 1u);
            c = colours.Load(int3(at, 0)).xyz;
        }
        const float3 y = to_ycc(c, scale.x, shown);
        const uint k = cell.x * 8u + cell.y;
        win_y[k] = y.x;
        win_co[k] = y.y;
        win_cg[k] = y.z;
        win_x_at[k] = to_half(float(uint(at.x)));
        win_y_at[k] = to_half(float(uint(at.y)));
    }

    // the pixel's own surface
    const uint stencil = utex(list_word(t1, 0xe0u)).Load(int3(p, 0)).y;
    const bool skipped = ((stencil >> 2u) & 1u) == 1u, stored = stencil != 0u && !skipped;
    const bool valid = stored && !(int(size.x) <= p.x || int(size.y) <= p.y);
    const float2 to_linear = asfloat(view.Load2(v + 0x8u));
    const float lin = to_linear.x * (1.0f / ((to_linear.y + 1.0f) - depths.Load(int3(p, 0)).x));
    const float4 surface = tex(list_word(t1, 0x160u)).Load(int3(p, 0));
    float z_raw, over;
    const float3 n = normal_of(surface.xyz, z_raw, over);
    const float3 rx = asfloat(view.Load3(v + 0x10u)), ry = asfloat(view.Load3(v + 0x1cu)), rz = asfloat(view.Load3(v + 0x28u));
    const float su = mad(uv.x, 2.0f, -1.0f), sv = mad(1.0f - uv.y, 2.0f, -1.0f);
    const float3 ray = float3(mad(rx.x, su, mad(sv, rx.y, rx.z)), mad(ry.x, su, mad(sv, ry.y, ry.z)), mad(rz.x, su, mad(sv, rz.y, rz.z)));
    const float3 pos = mul_leg3(lin, ray);
    quad_n[i] = n;
    quad_p[i] = pos;
    quad_ok[i] = valid ? 1u : 0u;
    if (i == 0u) changed = 0u;
    GroupMemoryBarrierWithGroupSync();

    if (i == 0u || valid)
    {
        const uint e_cam = list_word(t1, 0x260u), b_cam = cbv_base(e_cam);
        const ByteAddressBuffer cam = raw_view(e_cam);
        const float4 reflected = tex(list_word(t1, 0x40u)).Load(int3(half_p, 0));
        const float3 motion = reflected.yzw;
        const float hit = abs(reflected.x);
        const float3 cam_z = asfloat(cam.Load3(b_cam + 0xa0u));
        const float before = mad(cam_z.z, motion.z, mad(cam_z.x, motion.x, cam_z.y * motion.y));

        // which of the 2 x 2 pixels was traced this frame
        const uint2 even = uint2(p) & ~1u, seed = frame.Load2(b + 0x200u);
        uint a = even.y * 0x19660du + 0x3c6ef35fu;
        uint c = (a + even.x) * 0x19660du + 0x3c6ef35fu;
        a = c * 0x19660du + a;
        a ^= a >> 16u;
        c = ((c >> 16u) ^ c) + a * 0x19660du;
        a = c * 0x19660du + a;
        c = ((c >> 16u) ^ c) + seed.x;
        a = ((a >> 16u) ^ a) + seed.y;
        const int2 rel = half_p - corner;
        float3 own = 0.0f;
        if ((uint(p.x) == ((c & 1u) | even.x) && uint(p.y) == ((a & 1u) | even.y)) || size.x == small.x)
        {
            const uint k = rel.x * 8 + rel.y;
            own = float3(win_y[k], win_co[k], win_cg[k]);
        }

        // mean and spread of the 5 x 5 around it, by distance in whole pixels; the sum of weights in half floats, as the console's
        float3 sum = 0.0f, sum2 = 0.0f;
        uint weight_bits = 0u; // a half float
        const float2 here = float2(to_half(float(p.x)), to_half(float(p.y)));
        [loop] for (int dx = -2; dx < 3; dx++)
        {
            [loop] for (int dy = -2; dy < 3; dy++)
            {
                const uint k = (rel.x + dx) * 8 + rel.y + dy;
                const float3 y = float3(win_y[k], win_co[k], win_cg[k]);
                if (lit(y))
                {
                    const float ex = win_x_at[k] - here.x, ey = win_y_at[k] - here.y;
                    const float w = 1.0f / mad(mad(ex, ex, ey * ey), 5.0f, 1.0f);
                    sum = mad(w, y, sum);
                    sum2 = mad(y * y, w, sum2);
                    weight_bits = f32tof16(w + f16tof32(weight_bits & 0xffffu)) & 0xffffu;
                }
            }
        }
        const float weight = f16tof32(weight_bits), per = 1.0f / weight;
        const float3 mean = float3(mul_leg(per, sum.x), mul_leg(per, sum.y), mul_leg(per, sum.z));
        const float3 spread = sqrt(abs(mad(per, sum2, -(mean * mean)))); // NaN where the whole window is black
        const bool traced = lit(own);
        const float3 now = 0.0f < weight && !traced ? mean : own;
        const uint kind = utex(list_word(t0, 0x700u)).Load(int3(p, 0)).y & 7u;

        // how much the surface bends over the 2 x 2 pixels
        float bend = 0.0f;
        if (quad_ok[i ^ 1u] != 0u && quad_ok[i ^ 2u] != 0u && quad_ok[i ^ 3u] != 0u)
        {
            [unroll] for (uint q = 1u; q < 4u; q++)
            {
                const float3 dn = n - quad_n[i ^ q], dp = pos - quad_p[i ^ q];
                const float turned = sqrt(mad(dn.z, dn.z, mad(dn.y, dn.y, dn.x * dn.x)));
                const float moved = 1.0f / max(0.00019999999f, sqrt(mad(dp.z, dp.z, mad(dp.y, dp.y, dp.x * dp.x))));
                bend = q == 1u ? turned * moved : mad(turned, moved, bend);
            }
            bend *= 0.33333334f;
        }

        // the reflected point as a mirror of that bend shows it, last frame
        const float side = 0.0f <= n.z ? 1.0f : -1.0f, inv = 1.0f / mad(over, z_raw, side);
        const float3 tangent = float3(mad(n.x * inv, n.x * side, -1.0f), ((n.y * inv) * n.x) * side, n.x * side);
        const float3 cross_t = float3((n.y * inv) * n.x, (n.y * inv) * n.y - side, n.y);
        const float toward = mad(motion.z, n.z, mad(motion.x, n.x, motion.y * n.y)) * 2.0f;
        const float3 mirrored = mad(n, -toward, motion);
        const float len = rsqrt(mad(ray.z, ray.z, mad(ray.x, ray.x, ray.y * ray.y)));
        const float turn = mad(len * ray.z, n.z, mad(len * ray.x, n.x, (len * ray.y) * n.y)) * 2.0f;
        const float3 out_dir = mad(len, ray, -(turn * n)), way = mul_leg3(hit, out_dir);
        const float3 seen = mad(out_dir, hit, asfloat(frame.Load3(b + 0x1e0u)) + (pos - motion));
        const float up = mad(n.z, way.z, mad(n.y, way.y, mul_leg(way.x, n.x)));
        const float k = 1.0f / mad(bend + bend, up, 1.0f);
        const float on_t = mul_leg(k, mad(tangent.z, way.z, mad(tangent.y, way.y, mul_leg(way.x, tangent.x))));
        const float on_c = mul_leg(k, mad(cross_t.z, way.z, mad(cross_t.y, way.y, mul_leg(way.x, cross_t.x))));
        const float3 image = mad(-mul_leg(up, k), n, mad(on_c, cross_t, mul_leg3(on_t, tangent)));
        Clip clip;
        clip.c0 = asfloat(cam.Load4(b_cam + 0x1a0u));
        clip.c1 = asfloat(cam.Load4(b_cam + 0x1b0u));
        clip.c2 = asfloat(cam.Load4(b_cam + 0x1c0u));
        clip.c3 = asfloat(cam.Load4(b_cam + 0x1d0u));

        // of three places the one nearest to the line of sight; a negative row says that it is not the first
        Last last;
        last.depth = tex(list_word(t1, 0x120u));
        last.normal = tex(list_word(t1, 0x140u));
        last.cx = float3(asfloat(frame.Load(b + 0x1b0u)), asfloat(frame.Load(b + 0x1c0u)), asfloat(frame.Load(b + 0x1d0u)));
        last.cy = float3(asfloat(frame.Load(b + 0x1b4u)), asfloat(frame.Load(b + 0x1c4u)), asfloat(frame.Load(b + 0x1d4u)));
        last.cz = float3(asfloat(frame.Load(b + 0x1b8u)), asfloat(frame.Load(b + 0x1c8u)), asfloat(frame.Load(b + 0x1d8u)));
        last.texel = size.zw;
        float best = 3.40282347e+38f;
        int2 place = -1;
        int2 at = pixel_of((image + pos) - mirrored, clip, size.xy);
        if (inside(at, size.xy))
        {
            best = miss(at, seen, last);
            place = at;
        }
        const float2 velocity = tex(list_word(t0, 0x840u)).Load(int3(p, 0)).xy;
        at = int2(round(mad(mad(asfloat(view.Load2(v + 0x4cu)), velocity, uv), size.xy, -0.5f)));
        if (inside(at, size.xy))
        {
            const float m = miss(at, seen, last);
            if (m < best) place = int2(at.x, -at.y);
            best = min(m, best);
        }
        at = pixel_of(mul_leg3(hit + lin, ray), clip, size.xy);
        if (inside(at, size.xy))
        {
            const float m = miss(at, seen, last);
            if (m < best) place = int2(at.x, -at.y);
            best = min(m, best);
        }
        at = max(place, -place);

        // is last frame's pixel there the same surface, and how much is its colour to be trusted
        float3 old = 0.0f;
        bool accepted = false, behind = false;
        float trust = 1.0f;
        uint word = 0u;
        if (place.x != -1)
        {
            old = tex(list_word(t1, 0x100u)).Load(int3(at, 0)).xyz;
            if (lit(old))
            {
                const uint e_old = list_word(t0, 0x440u);
                const float d = last.depth.Load(int3(at, 0)).x;
                word = utex(list_word(t1, 0xa0u)).Load(int3(at, 0)).x;
                old = to_ycc(old, asfloat(raw_view(e_old).Load(raw_base(e_old))), shown);
                const float gap = min(abs(abs(d) - lin), abs(asfloat(frame.Load(b + 0x304u)) + ((-lin - before) + abs(d))));
                behind = 0.0f > d;
                accepted = kind == ((word >> 13u) & 7u) && gap < 0.15000001f * max(0.0000099999997f, lin);
                if (place.y > -1)
                {
                    const float4 other = last.normal.Load(int3(at, 0));
                    float oz, or_;
                    const float3 on = normal_of(other.xyz, oz, or_);
                    const float same = mad(n.z, on.z, mad(n.x, on.x, n.y * on.y));
                    const float t = saturate(-50.0f * (abs(surface.w - other.w) - 0.02f)) * saturate(100.0001f * (same - 0.99000001f));
                    trust = to_half(t);
                    if (hit < 10000.0f || hit > 10000.0f)
                        trust = to_half(mad(to_half(saturate(((best - 0.050000001f) + saturate(5.0f * surface.w)) * 1.0526316f)), 1.0f - t, t));
                }
            }
        }

        uint waited = 0u;
        float3 result = mean;
        float wide = mul_leg(shown, spread.x);
        int age = 1;
        if (accepted && frame.Load(b + 0x274u) != 0u)
        {
            const int cap = min(int(frame.Load(b + 0x80u)), 31);
            const uint told = (word >> 10u) & 7u;
            const int before_age = behind || told == 0u ? cap : int(told);
            const float was = behind ? 0.0f : float(word & 127u) * 0.0078740157f;
            age = min(cap, before_age + 1);
            const float one = mad(trust, 1.0f, 1.0f), two = mad(trust, 2.0f, 2.0f);
            const float outlier = mad(-one, spread.x, abs(old.x - mean.x));
            wide = mad(0.89999998f, was - wide, wide);
            const float keep = saturate(mul_leg(-outlier, 1.0f / mul_leg(two - one, spread.x)) + 1.0f);
            const int frames = min(cap, int(1u << (uint(age - 1) & 31u)));
            const float most = traced ? 1.0f - 1.0f / float(frames) : 0.98000002f;
            // The rays of an even panel all go the same way: from one frame to the next they find something else, or nothing, all
            // at once, and then hardly anything of the past was left: far cars flashed for a frame or two.
            const bool jumps = JUMPS_WAIT && lin > LATE_FROM && 0.0f < outlier && shown * abs(old.x - mean.x) > LATE_LEAST;
            waited = (word >> 7u) & 3u;
            const bool held = jumps && waited < 3u;
            waited = jumps ? min(waited + 1u, 3u) : 0u;
            const float share = max(held ? LATE : 0.25f, mul_leg(keep, most));
            if (frame.Load(b + 0xa0u) != 0u && !held)
            {
                const float2 widths = asfloat(frame.Load2(b + 0x88u));
                const float ey = mad(float(at.y) + 0.5f, size.w, -uv.y), ex = mad(size.z, float(at.x) + 0.5f, -uv.x);
                const float s = mad(widths.y - widths.x, saturate(wide + wide), widths.x);
                const float close = saturate(mul_leg(50.0f, -sqrt(mad(ex, ex, ey * ey))) + 1.0f);
                const float3 hi = mad(s, spread, mean), lo = mad(-s, spread, mean);
                const float3 cut = float3(med3(old.x, lo.x, hi.x), med3(old.y, lo.y, hi.y), med3(old.z, lo.z, hi.z));
                old = mad(old - cut, mul_leg(close, keep), cut);
            }
            result = mad(old - now, share, now);
        }
        else wide = max(asfloat(frame.Load(b + 0x194u)), max(max(wide, 0.40000001f), asfloat(frame.Load(b + 0x284u))));

        if (stored)
        {
            float3 rgb = float3((result.y + result.x) - result.z, result.z + result.x, (result.x - result.y) - result.z);
            const float back = 1.0f / mad(-luminance(rgb), shown, 1.0f);
            rgb = mul_leg3(scale.y, mul_leg3(back, rgb));
            float4 value = float4(rgb, 0.0f);
            const bool packed = frame.Load(b + 0x2a0u) != 0u;
            if (packed) // three mantissas of 9 bits with one exponent
            {
                const float3 t = min(max(rgb, 0.0f), 65408.0f);
                const uint e = (asuint(max(max(max(0.000015258789f, t.x), t.y), t.z)) + 0x7804000u) & 0x7f800000u;
                const uint3 bits = asuint(asfloat(e) + t);
                value = asfloat(bits.z << 18u | ((e << 4u) + 0x10000000u) | bits.y << 9u | (bits.x & 511u)).xxxx;
            }
            RWTexture2D<float4> out_colour = ResourceDescriptorHeap[min(list_word(t1, packed ? 0x240u : 0x200u), NULL_SLOT)];
            out_colour[uint2(p)] = value;
            RWTexture2D<float4> out_word = ResourceDescriptorHeap[min(list_word(t1, 0x220u), NULL_SLOT)];
            out_word[uint2(p)] = asfloat(min(7u, uint(age)) << 10u | kind << 13u | waited << 7u | uint(127.0f * saturate(wide))).xxxx;
        }
        if (!skipped && asfloat(frame.Load(b + 0x284u)) < mul_leg(saturate(200.0f * (surface.w - 0.0099999998f)), wide)) changed = 1u;
    }
    GroupMemoryBarrierWithGroupSync();

    if (i == 0u && !(frame.Load(b + 0x288u) != 0u && changed == 0u))
    {
        const uint e_count = list_word(t1, 0x1c0u);
        RWByteAddressBuffer count = ResourceDescriptorHeap[min(e_count, NULL_SLOT)];
        uint at;
        count.InterlockedAdd(raw_base(e_count), 1u, at);
        RWBuffer<float4> list = ResourceDescriptorHeap[min(list_word(t1, 0x1e0u), NULL_SLOT)];
        list[min(at, 134217727u)] = asfloat(changed << 24u | (uint(0.125f * size.x) * (uint(p.y) >> 3u) + (uint(p.x) >> 3u))).xxxx;
    }
}
