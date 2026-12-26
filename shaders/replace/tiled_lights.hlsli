#ifndef LARP_TILED_LIGHTS_INCLUDED
#define LARP_TILED_LIGHTS_INCLUDED

// TENSOR: one light of a cell, for the programs of tiled_lighting.hlsli. A light's record is 512 bytes:
// 0x00 place, reach (half); 0x10 colour's number, picture's sharpest level, direction (3 halves), kind and marks,
// cone; 0x20 tangent, size of its picture, radius and length (halves); 0x30 cookie, fade, planes' number;
// 0x40 cookie's tint, cone's edge, own diffuse, picture and least roughness; 0x50 picture's focus, shadow's number,
// strength, cap; 0x60 how much of the shadow counts; 0x70 pictures' placing; 0xa0 planes that cut it, 32 bytes each.

#define KIND_SPHERE 0u
#define KIND_SPOT 1u
#define KIND_TUBE 2u
#define KIND_SHEET 3u

// The light's shadow at the pixel, from the atlas of the cells' shadows: a cell of 8x8 pixels holds one value for all
// (below 256) or the number of its pixels in the atlas, at 8 bits a pixel, or 4 bits with pairs in a byte.
float tile_shadow(LightViews lv, uint number, uint2 px)
{
    int2 at = int2(byte2(open_bytes(lv.tile_shadows), number << 3u) + px) / 8;
    uint one = utex(lv.tile_index).Load(int3(at, 0)).x;
    bool halves = (asuint(lv.packing.y) & 1u) != 0u;
    if (one <= 255u) return float(one) * (1.0f / (halves ? 15.0f : 255.0f));
    uint per_row = asuint(lv.packing.x), n = one - 256u, row = n / per_row, col = n - row * per_row;
    uint2 p = halves ? uint2(((px.x >> 1u) & 3u) + 4u * col, row * 8u + (px.y & 7u)) : uint2((px.x & 7u) + 8u * col, row * 8u + (px.y & 7u));
    uint v = utex(lv.tile_pixels).Load(int3(p, 0)).x;
    return halves ? float((px.x & 1u) != 0u ? (v >> 4u) & 15u : v & 15u) * (1.0f / 15.0f) : float(v) * (1.0f / 255.0f);
}

// What a light's marks leave of it at this pixel, 0 for nothing.
float light_mask(LightViews lv, uint marks, uint rec, float3 to)
{
    bool only = (marks & 0x20000u) != 0u, never = (marks & 0x4000000u) != 0u;
    if ((only && !lv.body) || (never && (only || lv.body))) return 0.0f;
    float m = 1.0f;
    if (!lv.plain) m = (marks & 0x800000u) != 0u ? 1.0f - lv.wetness : (marks & 0x400000u) != 0u ? lv.wetness : 1.0f;
    if ((marks & 0x100000u) != 0u) m *= lv.masks.x;
    if ((marks & 0x200000u) != 0u) m *= lv.masks.y;
    if ((marks & 0x1000000u) != 0u)
    {
        uint n = byte1(lv.records, rec + 0x3cu) >> 24u;
        float open = 1.0f;
        [loop] for (uint i = 0u; i < min(n, 128u); i++)
        {
            float4 plane = asfloat(byte4(lv.records, rec + 0xa0u + 32u * i));
            open *= sq(saturate(plane.w - dot(to, plane.xyz)));
        }
        m *= (marks & 0x8000000u) != 0u ? 1.0f - open : open;
    }
    return m;
}

// The light `rec` at the pixel. False where it gives nothing; `ls` and the strengths are 0 then.
bool light_at(LightViews lv, Surface s, uint2 px, uint rec, float a, float rough, float gloss, uint4 r0, uint4 r1, uint4 r4, out LightHit h, out float own, out float3 color)
{
    h = (LightHit)0;
    own = 0.0f;
    color = 0.0f;
    uint kind = r1.z >> 30u;
    float3 to = asfloat(r0.xyz) - s.pos;
    float d2 = dot(to, to), reach = half_lo(r0.w);
    // Beyond its reach: a tube is reached from its nearest point, below.
    if (kind != KIND_TUBE && reach * d2 >= 1.0f) return false;
    float m = light_mask(lv, r1.z, rec, to);
    if (m == 0.0f) return false;

    uint4 r5 = byte4(lv.records, rec + 0x50u);
    uint2 r6 = byte2(lv.records, rec + 0x60u);
    uint number = r5.y & 511u;
    float shade = number == 511u ? 1.0f : tile_shadow(lv, number, px);
    m *= (shade - 1.0f) * byte_of(r6.x, 24u) + 1.0f;
    if (m == 0.0f) return false;

    uint4 r2 = byte4(lv.records, rec + 0x20u);
    uint4 r3 = byte4(lv.records, rec + 0x30u);
    uint4 r7 = byte4(lv.records, rec + 0x70u);
    float3 f = normalize(float3(half_lo(r1.y), half_hi(r1.y), half_lo(r1.z)));
    float3 t = normalize(float3(half_lo(r2.x), half_hi(r2.x), half_lo(r2.y)));
    float3 b = cross(f, t);
    float di = rsqrt(d2);
    float3 l = to * di;
    float radius = half_lo(r2.w), len = half_hi(r2.w), rr = radius * radius;
    float nol = dot(s.n, l), fto = dot(f, to), strength = asfloat(r5.z);
    uint cookie = r3.x & 0xffffffu, pic = r4.w & 0xffffffu;
    float sharp = float((r1.x >> 18u) & 15u);
    float g = gloss;
    if (kind == KIND_SPOT)
    {
        float q = sqrt(gloss);
        g = lerp(q, gloss, saturate(half_lo(asuint(lv.gloss_range)) + radius * half_hi(asuint(lv.gloss_range))));
    }
    float lod = sharp * g;
    float fade = half_lo(r3.w), fade_at = asfloat(r3.z);
    float2 pic_mul = float2(half_lo(r7.y), half_hi(r7.y)), pic_add = float2(half_lo(r7.z), half_hi(r7.z));
    h.cookie = 1.0f;
    h.pic_spec = 1.0f;
    h.pic_diff = 1.0f;
    h.dist2 = d2;
    h.ld = l;

    [branch] if (kind == KIND_SPOT)
    {
        float set = byte_of(r4.x, 24u);
        float3 to2 = asfloat(r0.xyz) + f * set - s.pos;
        float dd = dot(to2, to2), ft2 = dot(f, to2), size = rr / (rr + dd);
        float cap = asfloat(byte1(open_bytes(lv.caps), (rec >> 9u) << 3u));
        float cone = saturate(saturate(-dot(f, l)) * half_lo(r1.w) + half_hi(r1.w));
        float edge = saturate(max(0.0f, -fto - half_hi(r5.w)) * half_lo(r5.w));
        float wide = saturate(((half_lo(r4.y) - half_hi(r4.y)) * smooth(edge) + half_hi(r4.y)) * length(f * fto - to));
        float cc = cone * cone;
        float i = sq(saturate(1.0f - sq(reach * d2))) * (-fto <= cap ? m : 0.0f) * saturate(fade * d2 + fade_at) * cone;
        i *= cc * cc * (3.0f - 2.0f * cc) + (cone - cc);
        i *= 1.0f - smooth(wide);
        h.gate = strength * size * i;
        if (!(h.gate > 0.0f)) return false;
        h.diff = h.gate * soft_light(lv.soft, nol, size).x;
        h.round = h.gate * soft_light(lv.soft, nol, size).y;
        float3 d = s.r - f * (0.001f + saturate(dot(s.r, f)));
        float3 c = d * (ft2 / dot(f, d)) - to2;
        float3 q = c * saturate(times_or_zero(radius, rsqrt(dot(c, c)))) + to2;
        h.near = rsqrt(0.000001f + dot(q, q));
        h.ls = q * h.near;
        h.spec = h.near * h.near * i;
        h.ld = to2 * rsqrt(dd);
#ifdef TILED_THROUGH
        d = s.v - f * (0.001f + saturate(1.1f * dot(s.v, f) + 0.2f));
        c = d * (ft2 / dot(f, d)) - to2;
        q = c * saturate(times_or_zero(radius, rsqrt(dot(c, c)))) + to2;
        h.lt = dot(q, q) > 0.0001f ? normalize(q) : l;
#endif
        if (cookie != 0u)
        {
            float k = half_lo(r2.z) / (half_hi(r2.z) * dot(f, l));
            h.cookie = flat(cookie, s3, float2(0.5f * half_lo(r7.x) * dot(b, l) * k + 0.5f, 0.5f - 0.5f * half_hi(r7.x) * dot(t, l) * k), 0.0f);
        }
        if (pic != 0u)
        {
            float past = -fto - set, k = 1.0f / (1.0f + past);
            h.pic_diff = flat(pic, s1, float2(-dot(to2, b) * pic_mul.x * k + pic_add.x, dot(to2, t) * pic_mul.y * k + pic_add.y), sharp * saturate(past * half_lo(r5.x)));
            h.pic_spec = flat(pic, s1, float2(dot(b, c) * pic_mul.x + pic_add.x, pic_add.y - dot(t, c) * pic_mul.y), lod);
        }
    }
    else if (kind == KIND_SHEET)
    {
        if (!(fto < 0.0f)) return false;
        float at = -dot(t, to), ab = -dot(b, to);
        float3 e1 = t * (at < 0.0f ? radius : -radius) - b * ab - to, e2 = b * (ab < 0.0f ? len : -len) - t * at - to;
        float c1 = dot(t, e1) * rsqrt(dot(e1, e1)), c2 = dot(b, e2) * rsqrt(dot(e2, e2));
        float s1_ = saturate((at < 0.0f ? c1 : -c1) * half_lo(r1.w) + half_hi(r1.w)), s2_ = saturate((ab < 0.0f ? c2 : -c2) * half_lo(r2.z) + half_hi(r2.z));
        float i = saturate(fade * d2 + fade_at) * m * (3.0f - 2.0f * s1_) * (3.0f - 2.0f * s2_) * sq(saturate(1.0f - sq(reach * d2)) * s1_ * s2_);
        if (!(strength * i > 0.0f)) return false;
        float3 ht = t * radius, hb = b * len;
        float3 na = normalize(to - ht - hb), nb = normalize(to + ht + hb), nc = normalize(to + ht - hb), nd = normalize(to - ht + hb);
        float3 xcb = normalize(cross(nc, nb)), xbd = normalize(cross(nb, nd)), xda = normalize(cross(nd, na)), xac = normalize(cross(na, nc));
        float solid = acos_neg(dot(xac, xcb)) + acos_neg(dot(xcb, xbd)) + acos_neg(dot(xbd, xda)) + acos_neg(dot(xda, xac)) - 6.2831855f;
        h.gate = strength * i * max(0.0f, solid);
        if (!(h.gate > 0.0f)) return false;
        h.diff = 0.039788734f * h.gate * (4.0f * saturate(nol) + saturate(dot(s.n, na)) + saturate(dot(s.n, nb)) + saturate(dot(s.n, nc)) + saturate(dot(s.n, nd)));
        float3 d = s.r - f * (0.001f + saturate(dot(s.r, f)));
        float3 c = d * (fto / dot(f, d)) - to;
        float ct = dot(t, c), cb = dot(b, c);
        float3 q = t * clamp(ct, -radius, radius) + b * clamp(cb, -len, len) + to;
        h.near = rsqrt(0.000001f + dot(q, q));
        h.ls = q * h.near;
        h.spec = h.near * h.near * i * saturate(-dot(f, h.ls));
        h.round = 0.07957747f * h.gate * (saturate(-dot(s.n, na)) + saturate(-dot(s.n, nb)) + saturate(-dot(s.n, nc)) + saturate(-dot(s.n, nd)));
#ifdef TILED_THROUGH
        float3 dv = s.v - f * (0.001f + saturate(1.1f * dot(s.v, f) + 0.2f)), cv = dv * (fto / dot(f, dv)) - to;
        h.lt = normalize(t * clamp(dot(t, cv), -radius, radius) + b * clamp(dot(b, cv), -len, len) + to);
#endif
        float k = 1.0f / (1.0f - fto);
        float2 near_far = float2(half_lo(r5.x), half_hi(r5.x));
        if (cookie != 0u)
            h.cookie = flat(cookie, s0, float2(half_lo(r7.x) * near_far.y * ab * 0.5f * k + 0.5f, 0.5f - half_hi(r7.x) * near_far.x * at * 0.5f * k), 0.0f);
        if (pic != 0u)
        {
            h.pic_diff = flat(pic, s1, float2(pic_mul.x * ab * k + pic_add.x, pic_add.y - pic_mul.y * at * k), sharp * saturate(-0.5f * fto * (near_far.x + near_far.y)));
            h.pic_spec = flat(pic, s1, float2(cb * pic_mul.x + pic_add.x, pic_add.y - ct * pic_mul.y), lod);
        }
    }
    else
    {
        // A sphere, or a tube: a sphere drawn along the light's axis.
        float3 c = to;      // to the nearest point of the light
        float3 z = to;      // to the point nearest to the mirrored ray
        float3 way = l;     // the way the pictures are looked up in
        float3 mir = s.r;
        float cc = d2, tiny = 0.0f, ci = di;
        [branch] if (kind == KIND_TUBE)
        {
            float3 axis = f * len, start = to - f * (0.5f * len);
            c = start + axis * saturate(-dot(axis, start) / dot(axis, axis));
            cc = dot(c, c);
            if (reach * cc >= 1.0f) return false;
            ci = rsqrt(cc);
            h.ld = c * ci;
            mir = lerp(s.r, h.ld, a * a);
            float am = dot(axis, mir);
            z = start + axis * saturate((am * dot(mir, start) - dot(axis, start)) / (len * len - am * am));
            way = lerp(c, to, byte_of(r3.x, 24u));
            tiny = 0.0001f;
        }
        float size = rr / cc;
        float i = sq(saturate(1.0f - sq(reach * cc))) * m * saturate(fade * cc + fade_at);
        h.gate = strength * size * i;
        if (!(h.gate > 0.0f)) return false;
        h.dist2 = cc;
        h.diff = h.gate * soft_light(lv.soft, dot(s.n, h.ld), size).x;
        h.round = h.gate * soft_light(lv.soft, dot(s.n, h.ld), size).y;
        float3 w = mir * dot(z, mir) - z;
        w *= saturate(times_or_zero(radius, rsqrt(tiny + dot(w, w))));
        float3 q = z + w;
        h.near = rsqrt(tiny + dot(q, q));
        h.ls = q * h.near;
        h.spec = h.near * h.near * i;
#ifdef TILED_THROUGH
        if (kind == KIND_TUBE)
        {
            float3 axis = f * len, start = to - f * (0.5f * len);
            float am = dot(axis, s.v);
            z = start + axis * saturate((am * dot(s.v, start) - dot(axis, start)) / (len * len - am * am));
        }
        float3 wv = s.v * dot(z, s.v) - z;
        h.lt = normalize(z + wv * saturate(times_or_zero(radius, rsqrt(dot(wv, wv)))));
#endif
        float3 look = float3(dot(b, way), -dot(t, way), dot(f, way));
        if (cookie != 0u) h.cookie = cube(cookie, s0, look, 0.0f);
        if (pic != 0u)
        {
            h.pic_diff = cube(pic, s2, look, 40.0f * radius);
            float3 d = kind == KIND_TUBE ? (q - w * rough) * h.near : lerp(h.ls, l, rough);
            float dz = dot(d, z);
            float3 x = d * (dz - sqrt(dz * dz + (rr - dot(z, z)))) - to;
            h.pic_spec = cube(pic, s2, float3(-dot(b, x), dot(t, x), -dot(f, x)), lod);
        }
    }

    float4 col = asfloat(byte4(lv.colors, (r1.x & 511u) << 4u));
    color = col.rgb * col.w;
    own = f16tof32((r4.z << 5u) & 32736u);
    if (cookie != 0u)
    {
        float3 p = h.cookie;
        uint tint = r4.x & 0xffffffu;
        if (tint != 0u) p = saturate(float3(byte_of(tint, 0u), byte_of(tint, 8u), byte_of(tint, 16u)) + (1.0f - p.y)) * p.x;
        p = lerp(p, 1.0f, saturate(half_lo(r3.y) * h.dist2 + asfloat(r6.y)));
        own *= (p.x + p.y + p.z) * 0.33333334f;
        color *= p;
    }
    if ((r1.z & 0x40000u) != 0u)
    {
        float up = max(-l.z, 0.0f);
        color *= exp2(lv.absorb * sqrt(d2)) * (up * up * up);
    }
    own *= col.w * h.diff;
    h.round *= byte_of(r3.w, 16u);
    h.far = h.dist2 * reach;
    h.number = (r1.x >> 9u) & 511u;
    h.pic_diff = pic != 0u ? lerp(1.0f, h.pic_diff, byte_of(r5.y, 9u)) : 1.0f;
    return true;
}

// The light's record's first parts, and how rough the light wants the surface at least.
void light_heads(LightViews lv, uint rec, out uint4 r0, out uint4 r1, out uint4 r4)
{
    r0 = byte4(lv.records, rec);
    r1 = byte4(lv.records, rec + 0x10u);
    r4 = byte4(lv.records, rec + 0x40u);
}

#endif
